{ ============================================================================
  Test.RunnerEmission — WO-20261212-030 GB4 脚本级自测（3 例）

  只读反向观测 Scripts\DeepBase.TestRun.Emission.psm1 的纯逻辑，不启动真实
  runner、不持跑锁、不写 TestResults，因此不与并行跑测争用：
    Case 1  SILENT-TERMINATION / TRUNCATED-XML 两个自检判定必须显式二元定性，
            有 TIMEOUT: / REFUSED 残片与产品真实失败计数时不得误判 SILENT；
    Case 2  归档名与 run_id 同源（同一轮重号追加的唯一性）与 manifest 行禁
            已解析绝对路径（工单 §3.5-2）；
    Case 3  跑锁获取、持锁者身份（PID/branch/HEAD/run_id）、跨 run 误删拒绝
            （LOCK-NOT-OWNED，不得删他人锁）。
  WO-20261213-039 WP-A/B/C 追加：
    Case4  WP-C 失败用例提取：Get-TestRunFailedCaseNames 对含 Failure 的 stub
            XML 恰提取 1 条全名，干净 XML 与缺失文件均为 0 不抛错（[FAILED-CASE] 源）；
    Case5  WP-B run_id ASCII：非 CI 模式段为 NONCI 且整串逐字符 <= 127；
    （原 Case6「$plan 跑蓝图」系越界自加用例：WO-030/WO-039 均无 runner 重构要求，
     已于 20261213 删除，WP-A 实指 build_packages_win64.ps1 三方合并，不涉及本单元。）
  本单元自身不 import 任何生产代码路径，仅以子进程方式调用 Windows PowerShell
  5.1（run_tests.ps1 同一引擎），因此需要完整仓库工作树存在。
============================================================================ }

unit Test.RunnerEmission;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  Winapi.Windows,
  DUnitX.TestFramework,
  Test.DeepBase.TestPaths;

type
  [TestFixture]
  TTestRunnerEmission = class
  private
    FWorkDir: string;
    function RepoPath(const ARelativePath: string): string;
    function RunPowerShell(const AScript, AExtraArgs: string): string;
    function MarkerValue(const AOutput, AKey: string): string;
    function WriteStubXml(const AName, AXml: string): string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Case1_SilentTruncatedVerdicts_AreExplicitAndBinary;

    [Test]
    procedure Case2_RunIdArchiveNameAndManifestPaths_AreConsistent;

    [Test]
    procedure Case3_LockHolderIdentityAndCrossRunRemoval_AreGuarded;

    [Test]
    procedure Case4_FailedCaseNames_ExtractedFromStubXml;

    [Test]
    procedure Case5_NonCiRunId_IsPureAscii;
  end;

implementation

const
  cProbeTimeoutMs = 300000;

  // 4 个合法 test-case：结尾完整闭合，前提是 Test-TestRunXmlTruncated = False。
  cStubCompleteXml =
    '<?xml version="1.0" encoding="UTF-8"?>' + sLineBreak +
    '<test-results xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"' +
    ' invalid="0" skipped="0" failures="0" errors="0" total="4" name="DeepBaseTests"' + sLineBreak +
    '  date="2026-12-12" time="09:14:04">' + sLineBreak +
    '  <test-suite name="TTestRunnerEmission" tests="4" assertions="4" failures="0" errors="0" skipped="0" duration="0.001" time="0.001">' + sLineBreak +
    '    <results>' + sLineBreak +
    '      <test-case name="Case1.SilentVerdicts" assertions="1" time="0.001" success="true" result="Success" />' + sLineBreak +
    '      <test-case name="Case1.TimeoutNotSilent" assertions="1" time="0.001" success="false" result="Failure" />' + sLineBreak +
    '      <test-case name="Case2.ManifestRejectsRooted" assertions="1" time="0.001" success="true" result="Success" />' + sLineBreak +
    '      <test-case name="Case3.LockNotOwned" assertions="1" time="0.001" success="true" result="Success" />' + sLineBreak +
    '    </results>' + sLineBreak +
    '  </test-suite>' + sLineBreak +
    '</test-results>' + sLineBreak;

  // 同一份内容截去尾 17 字符（</test-results> + 换行，缺闭合根标签）：必须判 XML-TRUNCATED。
  cStubTruncatedXmlLenDelta = 17;

function TTestRunnerEmission.RepoPath(const ARelativePath: string): string;
begin
  Result := TTestPaths.RepoPath(ARelativePath.Replace('/', '\'));
end;

procedure TTestRunnerEmission.Setup;
begin
  FWorkDir := TPath.Combine(TPath.GetTempPath,
    Format('DB_GB4_%s_%s', [FormatDateTime('yymmddhhnnsszzz', Now), TGUID.NewGuid.ToString('N')]));
  ForceDirectories(FWorkDir);
end;

procedure TTestRunnerEmission.TearDown;
begin
  try
    if TDirectory.Exists(FWorkDir) then
      TDirectory.Delete(FWorkDir, True);
  except
    // 临时目录清理失败不得掩盖测试结论。
  end;
end;

function TTestRunnerEmission.WriteStubXml(const AName, AXml: string): string;
var
  Path: string;
begin
  Path := TPath.Combine(FWorkDir, AName);
  TFile.WriteAllText(Path, AXml, TEncoding.UTF8);
  Result := Path;
end;

function TTestRunnerEmission.RunPowerShell(const AScript, AExtraArgs: string): string;
var
  ScriptFile, OutFile, Cmd: string;
  SI: TStartupInfo;
  PI: TProcessInformation;
  ExitCode: DWORD;
  hProcess: THandle;
begin
  ScriptFile := TPath.Combine(FWorkDir, 'probe.ps1');
  TFile.WriteAllText(ScriptFile, AScript, TEncoding.UTF8);
  OutFile := TPath.Combine(FWorkDir, 'probe-output.txt');
  if TFile.Exists(OutFile) then
    TFile.Delete(OutFile);

  Cmd := Format('cmd.exe /c powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%s" "%s" "%s" > "%s" 2>&1',
    [ScriptFile, FWorkDir, AExtraArgs, OutFile]);

  FillChar(SI, SizeOf(SI), 0);
  SI.cb := SizeOf(SI);
  SI.dwFlags := STARTF_USESHOWWINDOW;
  SI.wShowWindow := SW_HIDE;

  if not CreateProcessW(nil, PWideChar(Cmd), nil, nil, False, CREATE_NO_WINDOW, nil, nil, SI, PI) then
    raise Exception.CreateFmt('CreateProcess failed err=%d: %s', [GetLastError, Cmd]);

  hProcess := PI.hProcess;
  try
    if WaitForSingleObject(hProcess, cProbeTimeoutMs) <> WAIT_OBJECT_0 then
      raise Exception.CreateFmt('PowerShell probe timed out after %dms: %s', [cProbeTimeoutMs, ScriptFile]);
    if not GetExitCodeProcess(hProcess, ExitCode) then
      ExitCode := 0;
  finally
    CloseHandle(PI.hThread);
    CloseHandle(hProcess);
  end;

  Assert.IsTrue(TFile.Exists(OutFile), 'PowerShell probe produced no output file: ' + Cmd);
  Result := TFile.ReadAllText(OutFile, TEncoding.UTF8);
  Assert.IsTrue(Result.Contains('GB4|'),
    'PowerShell probe produced no GB4| marker lines (module/probe failure):' + sLineBreak + Result);
  Assert.AreEqual(0, Integer(ExitCode), Format('PowerShell probe exit code %d, output:' + sLineBreak + '%s',
    [Integer(ExitCode), Result]));
end;

function TTestRunnerEmission.MarkerValue(const AOutput, AKey: string): string;
var
  Lines: TArray<string>;
  I: Integer;
  Line, Prefix: string;
begin
  Prefix := 'GB4|' + AKey + '|';
  Lines := AOutput.Split([#13, #10], TStringSplitOptions.ExcludeEmpty);
  for I := 0 to High(Lines) do
  begin
    Line := Lines[I].Trim;
    if Line.StartsWith(Prefix, True) then
      Exit(Copy(Line, Length(Prefix) + 1, MaxInt).Trim);
  end;
  raise Exception.CreateFmt('marker GB4|%s| absent from probe output:' + sLineBreak + '%s', [AKey, AOutput]);
end;

procedure TTestRunnerEmission.Case1_SilentTruncatedVerdicts_AreExplicitAndBinary;
const
  cScript =
    '$ErrorActionPreference = "Stop"' + sLineBreak +
    'Import-Module "<MODULE>" -Force' + sLineBreak +
    '$clean = Test-TestRunXmlTruncated -Path "<CLEAN>" -MinimumCaseCount 4' + sLineBreak +
    '$trunc = Test-TestRunXmlTruncated -Path "<TRUNC>" -MinimumCaseCount 4' + sLineBreak +
    'Write-Output ("GB4|CLEAN_TRUNCATED|" + $clean)' + sLineBreak +
    'Write-Output ("GB4|TRUNCATED|" + $trunc)' + sLineBreak +
    'Write-Output ("GB4|SILENT_EXIT0_0TESTS|" + ((Get-TestRunSelfCheckVerdicts -ExitCode 0 -TestsFound 0 -MinimumTests 1) -join ";"))' + sLineBreak +
    'Write-Output ("GB4|SILENT_EXIT1_NOFAILS|" + ((Get-TestRunSelfCheckVerdicts -ExitCode 1 -TestsFound 9 -ProductFailures 0 -MinimumTests 1) -join ";"))' + sLineBreak +
    'Write-Output ("GB4|NOTSILENT_TIMEOUT|" + ((Get-TestRunSelfCheckVerdicts -ExitCode 1 -TestsFound 9 -ProductFailures 0 -MinimumTests 1 -HasTimeout $true) -join ";"))' + sLineBreak +
    'Write-Output ("GB4|NOTSILENT_PRODUCTFAIL|" + ((Get-TestRunSelfCheckVerdicts -ExitCode 1 -TestsFound 9 -ProductFailures 3 -MinimumTests 1) -join ";"))' + sLineBreak +
    'Write-Output ("GB4|REFUSED_TRUNCATED|" + ((Get-TestRunSelfCheckVerdicts -ExitCode 0 -TestsFound 9 -MinimumTests 1 -HasConcurrentRefusal $true -XmlTruncated $true) -join ";"))' + sLineBreak +
    'Write-Output ("GB4|EMPTY_VERDICTS|" + ((Get-TestRunSelfCheckVerdicts -ExitCode 0 -TestsFound 120 -MinimumTests 1) -join ";"))';
var
  Clean, Trunc: string;
  Script, Output: string;
begin
  Clean := WriteStubXml('stub-complete-results.xml', cStubCompleteXml);
  // 同源内容去掉结尾闭合标签：必须在 Test-TestRunXmlTruncated 下显式判定为截断。
  Trunc := WriteStubXml('stub-truncated-results.xml',
    Copy(cStubCompleteXml, 1, Length(cStubCompleteXml) - cStubTruncatedXmlLenDelta));

  Script := cScript.Replace('<MODULE>', RepoPath('Scripts\DeepBase.TestRun.Emission.psm1'))
    .Replace('<CLEAN>', Clean).Replace('<TRUNC>', Trunc);
  Output := RunPowerShell(Script, '');

  // Test-TestRunXmlTruncated 的返回语义：$true = 判为截断，$false = 完整。
  // 合法完整 XML ⇒ 必须回 $false（不得误判 XML-TRUNCATED）。
  Assert.AreEqual('False', MarkerValue(Output, 'CLEAN_TRUNCATED'),
    'complete DUnitX XML must not be judged truncated (XML-TRUNCATED false positive)');
  // 缺 </test-results> ⇒ 必须回 $true（判截断）。
  Assert.AreEqual('True', MarkerValue(Output, 'TRUNCATED'),
    'XML missing its closing root tag must be judged XML-TRUNCATED');

  // 退出码非 0 且无产品失败统计、且无 TIMEOUT/REFUSED 残片 ⇒ SILENT-TERMINATION。
  Assert.AreEqual('SILENT-TERMINATION', MarkerValue(Output, 'SILENT_EXIT0_0TESTS'),
    'exit 0 with zero tests and no TIMEOUT/REFUSED residue must be silent termination');
  Assert.AreEqual('SILENT-TERMINATION', MarkerValue(Output, 'SILENT_EXIT1_NOFAILS'),
    'non-zero exit without product failure counts must be silent termination');

  // 有 TIMEOUT: 残片或有产品失败 ⇒ 判定集内不得出现 SILENT-TERMINATION
  //（不得断言"判定集为空"：产品失败本身仍是 PRODUCT-FAILURE 判定，工单 §3.5-4）。
  Assert.AreEqual('', MarkerValue(Output, 'NOTSILENT_TIMEOUT'),
    'TIMEOUT: residue must suppress the SILENT-TERMINATION verdict');
  Assert.IsFalse(MarkerValue(Output, 'NOTSILENT_PRODUCTFAIL').Contains('SILENT-TERMINATION'),
    'real product failure counts must suppress the SILENT-TERMINATION verdict');
  Assert.IsTrue(MarkerValue(Output, 'NOTSILENT_PRODUCTFAIL').Contains('PRODUCT-FAILURE'),
    'real product failure counts must still be attributed as PRODUCT-FAILURE (§3.5-4)');

  // 判定顺序：拒绝 → 截断（工单 §3.5-4）。
  Assert.AreEqual('CONCURRENT-RUN-REFUSED;XML-TRUNCATED', MarkerValue(Output, 'REFUSED_TRUNCATED'),
    'verdict order must be CONCURRENT-RUN-REFUSED then XML-TRUNCATED');
  // 正常轮次：无环境/归因失败判定。
  Assert.AreEqual('', MarkerValue(Output, 'EMPTY_VERDICTS'),
    'a healthy run must emit no self-check verdict');
end;

procedure TTestRunnerEmission.Case2_RunIdArchiveNameAndManifestPaths_AreConsistent;
const
  cScript =
    '$ErrorActionPreference = "Stop"' + sLineBreak +
    'Import-Module "<MODULE>" -Force' + sLineBreak +
    '$stamp = [datetime]"2026-12-12T05:33:50Z"' + sLineBreak +
    '$ci = New-TestRunId -CI -Stamp $stamp -StampKind Utc' + sLineBreak +
    'Write-Output ("GB4|RUN_ID_CI|" + $ci)' + sLineBreak +
    'Write-Output ("GB4|RUN_ID_DUP_FIRST|" + (Set-TestRunIdUnique -RunId $ci -ExistingRunIds @($ci)))' + sLineBreak +
    // 注意：数组字面量写 @($ci, ($ci + "-r2")) 而非 @($ci, $ci + "-r2") ——
    // 后者在 PowerShell 里 `+ "-r2"` 被解析成一元正号，得到 3 个元素且缺 -r2，
    // 会让去重集合漏掉已占用的 -r2，run_id 升级断言失败（GB4 自测陷阱，勿回退）。
    'Write-Output ("GB4|RUN_ID_DUP_SECOND|" + (Set-TestRunIdUnique -RunId $ci -ExistingRunIds @($ci, ($ci + "-r2"))))' + sLineBreak +
    'Write-Output ("GB4|XML_NAME_CI|" + (Get-TestRunXmlFileName -RunId $ci -Suite "Unit"))' + sLineBreak +
    '$entry = @{ run_id = $ci; script = "Scripts/run_tests.ps1"; xml = "TestResults/" + (Get-TestRunXmlFileName -RunId $ci -Suite "Unit"); log = "CodeReview/03/GB1/1.txt"; verdict = @(); runner_exit = 0; tests = 120 }' + sLineBreak +
    'Write-Output ("GB4|MANIFEST_OK|" + (ConvertTo-TestRunManifestLine -Entry $entry))' + sLineBreak +
    '$bad = @{ run_id = $ci; script = "Scripts/run_tests.ps1"; xml = [System.IO.Path]::GetFullPath((Join-Path "TestResults" (Get-TestRunXmlFileName -RunId $ci -Suite "Unit"))); verdict = @(); runner_exit = 0; tests = 120 }' + sLineBreak +
    'try { $null = ConvertTo-TestRunManifestLine -Entry $bad; Write-Output "GB4|MANIFEST_ROOTED_THROWN|False" } catch { Write-Output "GB4|MANIFEST_ROOTED_THROWN|True" }';
var
  Script, Output: string;
begin
  Script := cScript.Replace('<MODULE>', RepoPath('Scripts\DeepBase.TestRun.Emission.psm1'));
  Output := RunPowerShell(Script, '');

  // run_id 与归档名同源，两种口径都带秒（避免同分钟斜杠型连续跑不可归因）。
  Assert.AreEqual('20261212-133350-CI', MarkerValue(Output, 'RUN_ID_CI'),
    'run_id must be yyyyMMdd-HHmmss-<mode> in UTC+8 (§3.5-1)');
  // 落盘即视为唯一：追加前不重号。
  Assert.AreEqual('20261212-133350-CI-r2', MarkerValue(Output, 'RUN_ID_DUP_FIRST'));
  Assert.AreEqual('20261212-133350-CI-r3', MarkerValue(Output, 'RUN_ID_DUP_SECOND'),
    'a run_id whose -r2 suffix is taken must escalate to -r3 (append-before-uniqueness)');

  // 归档 XML 名与 run_id 同源。
  Assert.AreEqual('UnitTestResults-20261212-133350-CI.xml', MarkerValue(Output, 'XML_NAME_CI'));

  // 合法相对路径 ⇒ 通过，且 run_id 行内可见（可归因）。
  Assert.IsTrue(MarkerValue(Output, 'MANIFEST_OK').Contains('"run_id":"20261212-133350-CI"'),
    'manifest line must carry run_id (§3.5-2)');
  // 已解析绝对路径 ⇒ 显式拒绝，不得静默写入。
  Assert.AreEqual('True', MarkerValue(Output, 'MANIFEST_ROOTED_THROWN'),
    'manifest emission must reject rooted paths (§3.5-2)');
end;

procedure TTestRunnerEmission.Case3_LockHolderIdentityAndCrossRunRemoval_AreGuarded;
const
  cScript =
    '$ErrorActionPreference = "Stop"' + sLineBreak +
    'Import-Module "<MODULE>" -Force' + sLineBreak +
    '$w = $args[0]' + sLineBreak +
    '$first = Initialize-TestRunLock -WitnessDir $w -RunId "WO20261212-030-GB4-case3a" -Branch "wo/20261212-030-gb1" -Head "deadbeefdeadbeefdeadbeefdeadbeefdeadbeef"' + sLineBreak +
    'Write-Output ("GB4|ACQUIRED|" + $first.Acquired)' + sLineBreak +
    'Write-Output ("GB4|HOLDER_RUNID|" + $first.Holder.run_id)' + sLineBreak +
    'Write-Output ("GB4|HOLDER_BRANCH|" + $first.Holder.branch)' + sLineBreak +
    'Write-Output ("GB4|HOLDER_HEAD|" + $first.Holder.head)' + sLineBreak +
    'Write-Output ("GB4|HOLDER_PID_NONZERO|" + [bool]($first.Holder.pid -gt 0))' + sLineBreak +
    '$second = Initialize-TestRunLock -WitnessDir $w -RunId "WO20261212-030-GB4-case3b" -Branch "x" -Head "y"' + sLineBreak +
    'Write-Output ("GB4|SECOND_ACQUIRED|" + $second.Acquired)' + sLineBreak +
    'Write-Output ("GB4|SECOND_HOLDER_RUNID|" + $second.Holder.run_id)' + sLineBreak +
    '$lock = Join-Path $w "run-tests.lock"' + sLineBreak +
    'Remove-TestRunLock -LockPath $lock -RunId "intruder-run-id" | Out-Null' + sLineBreak +
    'Write-Output ("GB4|LOCK_SURVIVED_INTRUDER|" + (Test-Path -LiteralPath $lock))' + sLineBreak +
    'Remove-TestRunLock -LockPath $lock -RunId $first.Holder.run_id -Pid $PID | Out-Null' + sLineBreak +
    'Write-Output ("GB4|LOCK_RELEASED_BY_OWNER|" + (-not (Test-Path -LiteralPath $lock)))';
var
  Script, Output: string;
begin
  Script := cScript.Replace('<MODULE>', RepoPath('Scripts\DeepBase.TestRun.Emission.psm1'));
  Output := RunPowerShell(Script, '');

  Assert.AreEqual('True', MarkerValue(Output, 'ACQUIRED'), 'a fresh lock must be acquired');
  Assert.AreEqual('WO20261212-030-GB4-case3a', MarkerValue(Output, 'HOLDER_RUNID'));
  Assert.AreEqual('wo/20261212-030-gb1', MarkerValue(Output, 'HOLDER_BRANCH'));
  Assert.AreEqual('deadbeefdeadbeefdeadbeefdeadbeefdeadbeef', MarkerValue(Output, 'HOLDER_HEAD'));
  Assert.AreEqual('True', MarkerValue(Output, 'HOLDER_PID_NONZERO'));

  // 开跑前持锁检查：第二次必须拒绝，并报持锁者身份。
  Assert.AreEqual('False', MarkerValue(Output, 'SECOND_ACQUIRED'),
    'a second run while the lock is held must be refused (concurrency guard)');
  Assert.AreEqual('WO20261212-030-GB4-case3a', MarkerValue(Output, 'SECOND_HOLDER_RUNID'),
    'refusal must report the live lock holder identity');

  // 不得删他人锁：run_id 不匹配 ⇒ 拒删且锁仍在。
  Assert.AreEqual('True', MarkerValue(Output, 'LOCK_SURVIVED_INTRUDER'),
    'a run must never remove a lock held by another run_id (PROCESS-NESTED safety)');
  // 持锁者本人释放 ⇒ 锁移除。
  Assert.AreEqual('True', MarkerValue(Output, 'LOCK_RELEASED_BY_OWNER'));
end;

procedure TTestRunnerEmission.Case4_FailedCaseNames_ExtractedFromStubXml;
const
  cStubCleanXml =
    '<?xml version="1.0" encoding="UTF-8"?>' + sLineBreak +
    '<test-results name="DeepBaseTests" total="2" errors="0" failures="0">' + sLineBreak +
    '  <test-case name="Clean.One" result="Success" time="0"/>' + sLineBreak +
    '  <test-case name="Clean.Two" result="Success" time="0"/>' + sLineBreak +
    '</test-results>' + sLineBreak;
  cScript =
    '$ErrorActionPreference = "Stop"' + sLineBreak +
    'Import-Module "<MODULE>" -Force' + sLineBreak +
    '$names = @(Get-TestRunFailedCaseNames -Path "<STUB>")' + sLineBreak +
    'Write-Output ("GB4|FAILED_COUNT|" + $names.Count)' + sLineBreak +
    'Write-Output ("GB4|FAILED_FIRST|" + $(if ($names.Count -gt 0) { $names[0] } else { "" }))' + sLineBreak +
    'Write-Output ("GB4|CLEAN_COUNT|" + @(Get-TestRunFailedCaseNames -Path "<CLEAN>").Count)' + sLineBreak +
    'Write-Output ("GB4|MISSING_COUNT|" + @(Get-TestRunFailedCaseNames -Path "<MISSING>").Count)';
var
  Script, Output: string;
begin
  Script := cScript.Replace('<MODULE>', RepoPath('Scripts\DeepBase.TestRun.Emission.psm1'))
    .Replace('<STUB>', WriteStubXml('stub-with-failure-results.xml', cStubCompleteXml))
    .Replace('<CLEAN>', WriteStubXml('stub-clean-results.xml', cStubCleanXml))
    .Replace('<MISSING>', TPath.Combine(FWorkDir, 'no-such-file.xml'));
  Output := RunPowerShell(Script, '');

  Assert.AreEqual('1', MarkerValue(Output, 'FAILED_COUNT'),
    'stub with one Failure case must yield exactly one [FAILED-CASE] name (WP-C)');
  Assert.AreEqual('Case1.TimeoutNotSilent', MarkerValue(Output, 'FAILED_FIRST'),
    'extraction must carry the full test-case name verbatim (WP-C)');
  Assert.AreEqual('0', MarkerValue(Output, 'CLEAN_COUNT'),
    'all-Success XML must yield zero failed names (WP-C)');
  Assert.AreEqual('0', MarkerValue(Output, 'MISSING_COUNT'),
    'missing XML must yield zero names without throwing (WP-C)');
end;

procedure TTestRunnerEmission.Case5_NonCiRunId_IsPureAscii;
const
  cScript =
    '$ErrorActionPreference = "Stop"' + sLineBreak +
    'Import-Module "<MODULE>" -Force' + sLineBreak +
    '$stamp = [datetime]"2026-12-12T05:33:50Z"' + sLineBreak +
    '$id = New-TestRunId -CI:$false -Stamp $stamp -StampKind Utc' + sLineBreak +
    'Write-Output ("GB4|RUN_ID_NONCI|" + $id)' + sLineBreak +
    'Write-Output ("GB4|NONCI_ASCII|" + [bool](($id.ToCharArray() | Where-Object { [int]$_ -gt 127 }).Count -eq 0))' + sLineBreak +
    'Write-Output ("GB4|NONCI_MODE_SEGMENT|" + ($id -split "-")[-1])';
var
  Script, Output: string;
begin
  Script := cScript.Replace('<MODULE>', RepoPath('Scripts\DeepBase.TestRun.Emission.psm1'));
  Output := RunPowerShell(Script, '');

  Assert.AreEqual('20261212-133350-NONCI', MarkerValue(Output, 'RUN_ID_NONCI'),
    'non-CI run_id must use the ASCII NONCI mode segment (WP-B)');
  Assert.AreEqual('True', MarkerValue(Output, 'NONCI_ASCII'),
    'non-CI run_id must be pure ASCII end to end (WP-B)');
  Assert.AreEqual('NONCI', MarkerValue(Output, 'NONCI_MODE_SEGMENT'),
    'mode segment of a non-CI run_id must be NONCI (WP-B)');
end;

end.
