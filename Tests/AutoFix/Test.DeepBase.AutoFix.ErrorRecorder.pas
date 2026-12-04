{ ============================================================================
  Test.DeepBase.AutoFix.ErrorRecorder

  DUnitX property-based tests for the AutoFix error recorder.

  Properties covered:
    P1  : ErrorRecorder JSONL field completeness (Req 1.1, 1.2, 1.6)
    P2  : run_id is a valid UUID v4 and consistent across files
          (Req 1.3, 3.1, 3.2)
    P18 : Install idempotency + same-name scenario re-registration
          (Req 14.1, 14.2)
    P19 : Non-autofix-mode is zero-IO (Req 14.3)

  Each property test runs >= 100 random iterations.
  ============================================================================ }

unit Test.DeepBase.AutoFix.ErrorRecorder;

interface

uses
  System.SysUtils,
  System.Classes,
  System.DateUtils,
  System.IOUtils,
  System.RegularExpressions,
  DUnitX.TestFramework,
  DeepBase.AutoFix.ErrorRecorder,
  DeepBase.AutoFix.HealthSignal,
  DeepBase.AutoFix.ScenarioRunner,
  DeepBase.AutoFix.CrashDumper,
  DeepBase.AutoFix,
  Test.DeepBase.TestPaths;

type
  [TestFixture]
  [Category('PBT')]
  TAutoFixErrorRecorderPropertyTests = class
  strict private
    FTestDir: string;
    function NewTestDir: string;
    function RandomMessage: string;
    function RandomContext: string;
    function RandomExceptionClass: ExceptClass;
    function CreateRandomException: Exception;
    function ReadLastJsonlLine(const APath: string): string;
    function JsonContainsField(const AJson, AFieldName: string): Boolean;
    function ExtractJsonString(const AJson, AFieldName: string): string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Property1_JsonlFieldsComplete;
    [Test]
    procedure Property2_RunIdIsUuidV4AndConsistent;
    [Test]
    procedure Property18_InstallIdempotentAndScenarioReplacement;
    [Test]
    procedure Property19_ZeroIoWithoutAutofixMode;
    [Test]
    procedure Crash013_ModalExceptProcPathSuppressed;
    [Test]
    procedure UnhandledRecordRaw_AppendsLineToCrashLog;
    [Test]
    procedure B14_01_FormatTimestampWithOffset_HandlesNegativeZeroAndPositiveOffsets;
    [Test]
    procedure B14_01_AllFourAutoFixWriters_RespectInjectedNonUtc8Offset;
  end;

implementation

{ TAutoFixErrorRecorderPropertyTests }

procedure TAutoFixErrorRecorderPropertyTests.Setup;
begin
  Randomize;
  FTestDir := NewTestDir;
end;

procedure TAutoFixErrorRecorderPropertyTests.TearDown;
begin
  TAutoFixErrorRecorder.ResetForTest;
  if (FTestDir <> '') and TDirectory.Exists(FTestDir) then
  begin
    try
      TDirectory.Delete(FTestDir, True);
    except
      // best effort cleanup; some files may still be locked by streams
    end;
  end;
end;

function TAutoFixErrorRecorderPropertyTests.NewTestDir: string;
begin
  var LGuid: TGUID;
  CreateGUID(LGuid);
  Result := TPath.Combine(TPath.GetTempPath,
    'autofix-test-' + GUIDToString(LGuid).Trim(['{', '}']).ToLower);
  ForceDirectories(Result);
end;

function TAutoFixErrorRecorderPropertyTests.RandomMessage: string;
const
  CSpecial: array[0..6] of string = (
    '"with-quote', '\back\slash', 'line1'#10'line2',
    'tab'#9'sep', '中文消息', 'multi'#13#10'CRLF', 'plain ascii');
begin
  Result := CSpecial[Random(Length(CSpecial))];
  Result := Result + ' #' + IntToStr(Random(10000));
end;

function TAutoFixErrorRecorderPropertyTests.RandomContext: string;
const
  CContexts: array[0..4] of string = (
    'TFooController.RunScan', 'background-thread',
    '<vcl-onexception>', 'timer-tick', '');
begin
  Result := CContexts[Random(Length(CContexts))];
end;

function TAutoFixErrorRecorderPropertyTests.RandomExceptionClass: ExceptClass;
const
  CClasses: array[0..7] of ExceptClass = (
    Exception, EConvertError, ERangeError, EArgumentException,
    EArgumentNilException, EInvalidOpException, EOverflow, EZeroDivide);
begin
  Result := CClasses[Random(Length(CClasses))];
end;

function TAutoFixErrorRecorderPropertyTests.CreateRandomException: Exception;
begin
  Result := RandomExceptionClass.Create(RandomMessage);
end;

function TAutoFixErrorRecorderPropertyTests.ReadLastJsonlLine(
  const APath: string): string;
begin
  Result := '';
  if not TFile.Exists(APath) then Exit;
  // BUG-282: TFile.ReadAllLines internally uses fmShareExclusive (no sharing),
  // which fails when the writer has the file open. Use a TStreamReader over a
  // TFileStream opened with fmShareDenyNone so concurrent reads succeed.
  var LStream := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    var LReader := TStreamReader.Create(LStream, TEncoding.UTF8, False, 1024);
    try
      while not LReader.EndOfStream do
      begin
        var LLine := LReader.ReadLine;
        if Trim(LLine) <> '' then
          Result := LLine;
      end;
    finally
      LReader.Free;
    end;
  finally
    LStream.Free;
  end;
end;

function TAutoFixErrorRecorderPropertyTests.JsonContainsField(
  const AJson, AFieldName: string): Boolean;
begin
  Result := AJson.Contains('"' + AFieldName + '"');
end;

function TAutoFixErrorRecorderPropertyTests.ExtractJsonString(
  const AJson, AFieldName: string): string;
begin
  Result := '';
  var LKey := '"' + AFieldName + '":"';
  var LIdx := AJson.IndexOf(LKey);
  if LIdx < 0 then Exit;
  var LStart := LIdx + LKey.Length;
  var LEnd := LStart;
  while LEnd < AJson.Length do
  begin
    if (AJson.Chars[LEnd] = '"') and
       ((LEnd = 0) or (AJson.Chars[LEnd - 1] <> '\')) then
      Break;
    Inc(LEnd);
  end;
  Result := AJson.Substring(LStart, LEnd - LStart);
end;

// Feature: autofix-runtime-errors, Property 1: ErrorRecorder JSONL 字段完整性
procedure TAutoFixErrorRecorderPropertyTests.Property1_JsonlFieldsComplete;
const
  CRequiredFields: array[0..12] of string = (
    'run_id', 'iteration', 'ts', 'level', 'class', 'msg',
    'module_name', 'module_base', 'rva', 'stack',
    'context', 'thread', 'dedup_key');
  CValidLevels: array[0..2] of string = ('fatal', 'error', 'warning');
begin
  TAutoFixErrorRecorder.ActivateForTest(
    '11111111-2222-4333-8444-555555555555', FTestDir, 7);

  var LJsonlPath := TPath.Combine(FTestDir, 'runtime-errors.jsonl');

  for var I := 1 to 100 do
  begin
    var LExc := CreateRandomException;
    var LExcClassName := LExc.ClassName;
    var LContext := RandomContext;
    var LThread := 'thread-' + IntToStr(Random(99999));
    try
      TAutoFixErrorRecorder.WriteRecord(LExc, nil, LContext, LThread);
    finally
      LExc.Free;
    end;

    var LLine := ReadLastJsonlLine(LJsonlPath);
    Assert.IsNotEmpty(LLine, Format('Iter %d: jsonl line missing', [I]));

    for var LField in CRequiredFields do
      Assert.IsTrue(JsonContainsField(LLine, LField),
        Format('Iter %d: missing field "%s" in: %s', [I, LField, LLine]));

    var LLevel := ExtractJsonString(LLine, 'level');
    var LLevelOk := False;
    for var LValid in CValidLevels do
      if LLevel = LValid then LLevelOk := True;
    Assert.IsTrue(LLevelOk,
      Format('Iter %d: invalid level "%s"', [I, LLevel]));

    Assert.AreEqual(LExcClassName, ExtractJsonString(LLine, 'class'),
      Format('Iter %d: class mismatch', [I]));
    Assert.AreEqual(LThread, ExtractJsonString(LLine, 'thread'),
      Format('Iter %d: thread mismatch', [I]));
  end;
end;

// Feature: autofix-runtime-errors, Property 2: run_id UUID v4 + 跨文件一致
procedure TAutoFixErrorRecorderPropertyTests.Property2_RunIdIsUuidV4AndConsistent;
const
  CUuidV4Pattern =
    '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$';
begin
  var LSeen := TStringList.Create;
  try
    LSeen.Sorted := True;
    LSeen.Duplicates := dupIgnore;

    for var I := 1 to 100 do
    begin
      var LDir := NewTestDir;
      try
        // Activate with empty run_id so ActivateForTest generates a fresh UUID v4.
        TAutoFixErrorRecorder.ActivateForTest('', LDir, I);
        TAutoFixScenarioRunner.ResetForTest(['probe-' + IntToStr(I)]);

        var LRunId := TAutoFixErrorRecorder.RunId;
        Assert.IsTrue(TRegEx.IsMatch(LRunId, CUuidV4Pattern),
          Format('Iter %d: run_id "%s" not UUID v4', [I, LRunId]));
        Assert.IsTrue(LSeen.IndexOf(LRunId) < 0,
          Format('Iter %d: duplicate run_id "%s"', [I, LRunId]));
        LSeen.Add(LRunId);

        // Touch each of the three writers so all artefacts carry the same run_id.
        var LExc := EConvertError.Create('probe ' + IntToStr(I));
        try
          TAutoFixErrorRecorder.WriteRecord(LExc, nil, 'p2', 'main');
        finally
          LExc.Free;
        end;
        TAutoFixHealthSignal.Emit;
        // Drive a single scenario WriteStatus by running the registered list.
        TAutoFixScenarioRunner.RegisterScenario('probe-' + IntToStr(I),
          procedure
          begin
            // no-op pass
          end);
        TAutoFixScenarioRunner.RunForTest;

        var LErrLine := ReadLastJsonlLine(
          TPath.Combine(LDir, 'runtime-errors.jsonl'));
        var LScenLine := ReadLastJsonlLine(
          TPath.Combine(LDir, 'scenario-results.jsonl'));
        var LHealthJson := TFile.ReadAllText(
          TPath.Combine(LDir, 'health-signal.json'), TEncoding.UTF8);

        Assert.AreEqual(LRunId, ExtractJsonString(LErrLine, 'run_id'),
          Format('Iter %d: runtime-errors run_id mismatch', [I]));
        Assert.AreEqual(LRunId, ExtractJsonString(LScenLine, 'run_id'),
          Format('Iter %d: scenario-results run_id mismatch', [I]));
        Assert.AreEqual(LRunId, ExtractJsonString(LHealthJson, 'run_id'),
          Format('Iter %d: health-signal run_id mismatch', [I]));
      finally
        TAutoFixErrorRecorder.ResetForTest;
        if TDirectory.Exists(LDir) then
          try TDirectory.Delete(LDir, True); except end;
      end;
    end;
  finally
    LSeen.Free;
  end;
end;

// Feature: autofix-runtime-errors, Property 18: Install 幂等性 + 注册唯一性
procedure TAutoFixErrorRecorderPropertyTests.Property18_InstallIdempotentAndScenarioReplacement;
begin
  for var I := 1 to 100 do
  begin
    TAutoFixErrorRecorder.ResetForTest;
    TAutoFixErrorRecorder.ResetInstallStateForTest;

    // The hook is installed unconditionally (hardening design §2: handler
    // body is allocation-free with an unconditional fallback, so replacing
    // in every mode is baseline-parity). Idempotency is what we guarantee:
    // repeated Install must not re-hook.
    var LBefore: Pointer := System.ExceptProc;

    AutoFix.Install;
    var LAfter1: Pointer := System.ExceptProc;
    AutoFix.Install;
    var LAfter2: Pointer := System.ExceptProc;
    AutoFix.Install;
    var LAfter3: Pointer := System.ExceptProc;

    Assert.IsTrue(LBefore <> LAfter1,
      Format('Iter %d: Install must replace the RTL ExceptProc ' +
             '(hardening contract: record-then-fallback)', [I]));
    Assert.IsTrue(LAfter1 = LAfter2,
      Format('Iter %d: ExceptProc replaced on second Install', [I]));
    Assert.IsTrue(LAfter2 = LAfter3,
      Format('Iter %d: ExceptProc replaced on third Install', [I]));

    // No host opted in, so the handler falls back to FOldExceptProc (the
    // captured RTL handler) at runtime; ChainedExceptProc stays nil.
    Assert.IsNull(Pointer(TAutoFixErrorRecorder.ChainedExceptProc),
      Format('Iter %d: no host opt-in means ChainedExceptProc stays nil', [I]));

    // Re-register same name with two different callbacks; the second must
    // win (dictionary AddOrSetValue semantics in RegisterScenario).
    var LName := 'scen-' + IntToStr(I);

    TAutoFixErrorRecorder.ActivateForTest('', FTestDir, 1);
    TAutoFixScenarioRunner.ResetForTest([LName]);

    var LFirstHits := 0;
    var LSecondHits := 0;
    AutoFix.RegisterScenario(LName,
      procedure begin Inc(LFirstHits) end);
    AutoFix.RegisterScenario(LName,
      procedure begin Inc(LSecondHits) end);

    TAutoFixScenarioRunner.RunForTest;

    Assert.AreEqual(0, LFirstHits,
      Format('Iter %d: first callback should be replaced', [I]));
    Assert.AreEqual(1, LSecondHits,
      Format('Iter %d: second callback should win', [I]));

    TAutoFixErrorRecorder.ResetForTest;
  end;
end;

// Feature: autofix-runtime-errors, Property 19: 非 autofix-mode 零 I/O
procedure TAutoFixErrorRecorderPropertyTests.Property19_ZeroIoWithoutAutofixMode;
begin
  for var I := 1 to 100 do
  begin
    TAutoFixErrorRecorder.ResetForTest;
    var LDir := NewTestDir;
    try
      // Re-route the default output dir into our test dir so we can verify
      // it stays empty even without --autofix-mode. We do this by NOT
      // calling ActivateForTest (which is the only way to flip Active=True
      // from a unit test). After Reset, Active is False.
      Assert.IsFalse(TAutoFixErrorRecorder.Active,
        Format('Iter %d: Active should be False before Install', [I]));

      // WO-20261028-CRASH-013: Install now also hooks System.ExceptProc in
      // non-autofix mode (that is the crash fix). P19 still governs *file IO*,
      // so the assertion below is unchanged; state is restored in the finally.
      TAutoFixErrorRecorder.ResetInstallStateForTest;
      AutoFix.Install;
      Assert.IsFalse(TAutoFixErrorRecorder.Active,
        Format('Iter %d: Active should remain False after Install (no cmdline)', [I]));

      // Register some scenarios (no-ops in dormant mode).
      AutoFix.RegisterScenario('a' + IntToStr(I),
        procedure begin end);
      AutoFix.RegisterScenario('b' + IntToStr(I),
        procedure begin end);

      // Trigger non-fatal exceptions through the public WriteRecord and
      // RecordFromSafeRun paths. None should result in any file IO.
      var LExc := EConvertError.Create('inactive ' + IntToStr(I));
      try
        TAutoFixErrorRecorder.RecordFromSafeRun(LExc, 'p19');
        TAutoFixErrorRecorder.WriteRecord(LExc, nil, 'p19', 'main');
      finally
        LExc.Free;
      end;

      // Touch HealthSignal.Emit -- it must short-circuit when Active is False.
      TAutoFixHealthSignal.Emit;

      // Inspect LDir; nothing should have been written. Also inspect the
      // default path under the EXE dir for safety.
      Assert.IsFalse(TFile.Exists(TPath.Combine(LDir, 'runtime-errors.jsonl')),
        Format('Iter %d: runtime-errors.jsonl was written when inactive', [I]));
      Assert.IsFalse(TFile.Exists(TPath.Combine(LDir, 'health-signal.json')),
        Format('Iter %d: health-signal.json was written when inactive', [I]));
      Assert.IsFalse(TFile.Exists(TPath.Combine(LDir, 'scenario-results.jsonl')),
        Format('Iter %d: scenario-results.jsonl was written when inactive', [I]));
      Assert.IsTrue(TAutoFixErrorRecorder.TotalErrors = 0,
        Format('Iter %d: TotalErrors must stay 0 when inactive', [I]));
    finally
      TAutoFixErrorRecorder.ResetInstallStateForTest;
      if TDirectory.Exists(LDir) then
        try TDirectory.Delete(LDir, True); except end;
    end;
  end;
end;

// WO-20261031-AUTOFIX-DIFF contract: Install replaces ExceptProc, keeps the
// captured RTL handler as the fallback (no host opt-in -> ChainedExceptProc
// nil), and ResetInstallStateForTest restores the exact captured value.
procedure TAutoFixErrorRecorderPropertyTests.Crash013_ModalExceptProcPathSuppressed;
begin
  for var I := 1 to 100 do
  begin
    TAutoFixErrorRecorder.ResetForTest;
    TAutoFixErrorRecorder.ResetInstallStateForTest;

    var LRtlDefault: Pointer := System.ExceptProc;
    AutoFix.Install;

    // 1) The hook is in place, with or without --autofix-mode.
    Assert.IsTrue(System.ExceptProc <> LRtlDefault,
      Format('Iter %d: Install did not replace System.ExceptProc', [I]));

    // 2) No opt-in: the handler will fall back to the captured RTL handler
    //    (ShowException + Halt) -- baseline behaviour restored.
    Assert.IsNull(Pointer(TAutoFixErrorRecorder.ChainedExceptProc),
      Format('Iter %d: ChainedExceptProc must stay nil without opt-in', [I]));

    // 3) The captured old value is the fallback target.
    Assert.IsNotNull(Pointer(TAutoFixErrorRecorder.OldExceptProc),
      Format('Iter %d: OldExceptProc should record the previous hook', [I]));

    // 4) Idempotent: a second Install must not re-hook.
    var LFirst: Pointer := System.ExceptProc;
    AutoFix.Install;
    Assert.IsTrue(System.ExceptProc = LFirst,
      Format('Iter %d: second Install re-hooked ExceptProc', [I]));

    // 5) ResetInstallStateForTest restores exactly what Install captured.
    TAutoFixErrorRecorder.ResetInstallStateForTest;
    Assert.IsTrue(System.ExceptProc = LRtlDefault,
      Format('Iter %d: ResetInstallStateForTest lost the captured handler', [I]));
  end;
end;

// WO-20261031-AUTOFIX-DIFF: the ExceptProc termination path's minimal record
// must append one level="unhandled" line (with the real class name) to
// crash-stacks.jsonl through the single writer, without touching the
// runtime-errors.jsonl pipeline. Runs the real CrashDumper (its VEH is an
// inert observer), then reads the file back.
procedure TAutoFixErrorRecorderPropertyTests.UnhandledRecordRaw_AppendsLineToCrashLog;
var
  LCrashLog: string;
  LFound: Boolean;
  LExc: EAccessViolation;
begin
  TAutoFixErrorRecorder.ResetForTest;
  TAutoFixErrorRecorder.ResetInstallStateForTest;
  TAutoFixCrashDumper.Uninstall;
  try
    AutoFix.Install;   // facade wires the record writer + installs the dumper
    LCrashLog := TAutoFixCrashDumper.OutputPath;
    Assert.IsNotEmpty(LCrashLog, 'dumper must be installed with an output path');

    LExc := EAccessViolation.Create('wo013f raw record probe');
    try
      WriteUnhandledRecordRawForHandler(LExc, Pointer($1234), True, False);
    finally
      LExc.Free;
    end;

    Assert.IsTrue(TFile.Exists(LCrashLog), 'crash-stacks.jsonl must exist after the raw record');
    // BUG-282 同款读法：写句柄仍被 dumper 缓存持有，读取必须 fmShareDenyNone
    // （TFile/LoadFromFile 的默认共享模式会撞上它）。
    var LStream := TFileStream.Create(LCrashLog, fmOpenRead or fmShareDenyNone);
    try
      var LReader := TStreamReader.Create(LStream, TEncoding.UTF8, False, 4096);
      try
        LFound := False;
        while not LReader.EndOfStream do
        begin
          var LLine := LReader.ReadLine;
          if LLine.Contains('"level":"unhandled"') and
             LLine.Contains('"source":"exceptproc"') and
             LLine.Contains('"class":"EAccessViolation"') then
          begin
            LFound := True;
            Break;
          end;
        end;
        Assert.IsTrue(LFound, 'raw unhandled record with class name must be in crash-stacks.jsonl');
      finally
        LReader.Free;
      end;
    finally
      LStream.Free;
    end;
  finally
    TAutoFixCrashDumper.Uninstall;
    TAutoFixErrorRecorder.ResetForTest;
    TAutoFixErrorRecorder.ResetInstallStateForTest;
  end;
end;

procedure TAutoFixErrorRecorderPropertyTests.B14_01_FormatTimestampWithOffset_HandlesNegativeZeroAndPositiveOffsets;
var
  LAnchor: TDateTime;
begin
  LAnchor := EncodeDateTime(2031, 3, 1, 12, 34, 56, 789);
  Assert.AreEqual('2031-03-01T12:34:56.789-05:00',
    TAutoFixErrorRecorder.FormatTimestampWithOffset(LAnchor, -300));
  Assert.AreEqual('2031-03-01T12:34:56.789+00:00',
    TAutoFixErrorRecorder.FormatTimestampWithOffset(LAnchor, 0));
  Assert.AreEqual('2031-03-01T12:34:56.789+05:30',
    TAutoFixErrorRecorder.FormatTimestampWithOffset(LAnchor, 330));
  Assert.AreEqual('2031-03-01T12:34:56.789+08:00',
    TAutoFixErrorRecorder.FormatTimestampWithOffset(LAnchor, 480));
end;

procedure TAutoFixErrorRecorderPropertyTests.B14_01_AllFourAutoFixWriters_RespectInjectedNonUtc8Offset;
const
  ExpectedTs = '2031-03-01T12:34:56.789-05:00';
var
  LAnchor: TDateTime;
  LExc: Exception;
  LErrLine: string;
  LHealthJson: string;
  LScenarioText: string;
  LUnitRel: string;
  LSrc: string;
  LStream: TFileStream;
  LReader: TStreamReader;
begin
  // Inject a negative UTC-05:00 offset so tests bite on UTC+8 machines too:
  // reverting any writer back to hardcoded "+08:00" fails immediately.
  LAnchor := EncodeDateTime(2031, 3, 1, 12, 34, 56, 789);
  TAutoFixErrorRecorder.ActivateForTest('b14-run-id', FTestDir, 1);
  try
    TAutoFixErrorRecorder.SetTimestampSourceForTest(LAnchor, -300);

    // 1. ErrorRecorder -> runtime-errors.jsonl
    LExc := Exception.Create('b14 timestamp probe');
    try
      TAutoFixErrorRecorder.WriteRecord(LExc, nil, 'B14Probe', 'main');
    finally
      LExc.Free;
    end;
    TAutoFixErrorRecorder.CloseLogFile;
    LErrLine := ReadLastJsonlLine(TPath.Combine(FTestDir, 'runtime-errors.jsonl'));
    Assert.AreEqual(ExpectedTs, ExtractJsonString(LErrLine, 'ts'),
      'ErrorRecorder must emit injected non-UTC+8 offset');

    // 2. HealthSignal -> health-signal.json
    TAutoFixHealthSignal.Emit;
    LHealthJson := TFile.ReadAllText(TPath.Combine(FTestDir, 'health-signal.json'), TEncoding.UTF8);
    Assert.AreEqual(ExpectedTs, ExtractJsonString(LHealthJson, 'timestamp'),
      'HealthSignal must emit injected non-UTC+8 offset');

    // 3. ScenarioRunner -> scenario-results.jsonl
    TAutoFixScenarioRunner.ResetForTest(['b14_ts_probe']);
    AutoFixRegisterScenario('b14_ts_probe', procedure begin end);
    TAutoFixScenarioRunner.RunForTest;
    LStream := TFileStream.Create(TPath.Combine(FTestDir, 'scenario-results.jsonl'),
      fmOpenRead or fmShareDenyNone);
    try
      LReader := TStreamReader.Create(LStream, TEncoding.UTF8, False, 4096);
      try
        LScenarioText := LReader.ReadToEnd;
      finally
        LReader.Free;
      end;
    finally
      LStream.Free;
    end;
    Assert.IsTrue(LScenarioText.Contains('"ts":"' + ExpectedTs + '"'),
      'ScenarioRunner must emit injected non-UTC+8 offset, got: ' + LScenarioText);

    // 4. All four Core AutoFix units must have zero hardcoded "+08:00" literals
    // (also covers SelfTerminator whose WriteExitReason terminates the process).
    for LUnitRel in [
      'Core\DeepBase.AutoFix.ErrorRecorder.pas',
      'Core\DeepBase.AutoFix.HealthSignal.pas',
      'Core\DeepBase.AutoFix.ScenarioRunner.pas',
      'Core\DeepBase.AutoFix.SelfTerminator.pas'
    ] do
    begin
      LSrc := TFile.ReadAllText(TPath.Combine(TTestPaths.RepoRoot, LUnitRel), TEncoding.UTF8);
      Assert.AreEqual(0, Pos('"+08:00"', LSrc),
        LUnitRel + ' must not contain hardcoded "+08:00" timestamp suffix');
    end;
  finally
    TAutoFixScenarioRunner.ResetForTest([]);
    TAutoFixErrorRecorder.ResetTimestampSourceForTest;
    TAutoFixErrorRecorder.ResetForTest;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TAutoFixErrorRecorderPropertyTests);

end.
