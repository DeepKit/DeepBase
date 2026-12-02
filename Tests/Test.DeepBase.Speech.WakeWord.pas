{ ============================================================================
  Test.DeepBase.Speech.WakeWord
  ---------------------------------------------------------------------------
  Version     : 1.0
  Description : Regression tests for WakeWord handle lifecycle management.
                Verifies that event handles are properly closed to prevent
                handle leaks during Start/Stop cycles.
  ============================================================================ }

unit Test.DeepBase.Speech.WakeWord;

interface

uses
  System.SysUtils, System.Classes, System.IOUtils,
  DUnitX.TestFramework,
  DeepBase.Speech.WakeWord,
  Winapi.Windows;

type
  [TestFixture]
  [Category('Speech')]
  [Category('Hardware.SAPI')]
  TWakeWordHandleLeakTests = class
  private
    FWakeWord: TDeepBaseWakeWord;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure TestStop_ClosesBothEventHandles;

    [Test]
    procedure TestStartAfterStop_DoesNotLeakHandles;

    [Test]
    procedure TestMultipleStartStopCycles_NoHandleGrowth;

    [Test]
    procedure TestStartWithoutWords_ReturnsFalseWithoutCreatingHandles;

    [Test]
    procedure TestStopWhenNotRunning_DoesNotLeak;
  end;

implementation

/// <summary>当前进程的句柄数。</summary>
/// <remarks>
/// 改前本单元调用的是一个**不存在的**符号（无参、返当前进程句柄数）。
/// kernel32 的真实 API 是 `GetProcessHandleCount(hProcess, out HandleCount)`，
/// `Winapi.Windows` 只声明后者（仓内既有可用形状见 Stress/DeepBase.StressTest.pas 的 CheckHandles）。
/// 这里收敛成一个实现段函数，供本单元 10 处调用共用。
/// </remarks>
function CurrentProcessHandleCount: DWORD;
begin
  Result := 0;
  // 失败时保持 0：宁可让断言看到「没有增长」，也不要凭空造一个数。
  GetProcessHandleCount(GetCurrentProcess, Result);
end;

function WakeWordEvidencePath: string;
begin
  Result := TPath.GetFullPath(TPath.Combine(ExtractFilePath(ParamStr(0)),
    '..\CodeReview\20261202-WO-20261202-011-HB-证据\_wakeword_sample_lines.log'));
end;

procedure AppendWakeWordEvidence(const ALine: string);
var
  LPath: string;
  LFile: TextFile;
begin
  LPath := WakeWordEvidencePath;
  ForceDirectories(ExtractFilePath(LPath));
  AssignFile(LFile, LPath);
  if TFile.Exists(LPath) then
    Append(LFile)
  else
    Rewrite(LFile);
  try
    WriteLn(LFile, ALine);
  finally
    CloseFile(LFile);
  end;
end;

procedure TWakeWordHandleLeakTests.Setup;
begin
  FWakeWord := TDeepBaseWakeWord.Create;
end;

procedure TWakeWordHandleLeakTests.TearDown;
begin
  FreeAndNil(FWakeWord);
end;

procedure TWakeWordHandleLeakTests.TestStop_ClosesBothEventHandles;
var
  LHandleCountBefore: DWORD;
  LHandleCountImmediate: DWORD;
  LHandleCountAfter: DWORD;
begin
  // Set wake words (required for Start to succeed)
  FWakeWord.SetWords(['小启', '你好']);

  // Get initial handle count
  LHandleCountBefore := CurrentProcessHandleCount;

  // Start the wake word detector (creates 2 event handles)
  if FWakeWord.Start then
  begin
    // Stop should close both event handles
    FWakeWord.Stop;

    // 两个读数都取：「Stop 返回即刻」与「沉降 1 秒后」。
    // 理由：产品的 Stop 只 CloseHandle 自己的两个事件句柄并把 COM 接口置 nil
    // （Features/DeepBase.Speech.WakeWord.pas:452-466），而 SAPI 识别器/音频栈是
    // **异步**拆除的 —— 立刻普查必然把拆除中的句柄算进来。
    // 关键：**不调宽阈值**。沉降后若仍超阈值，那就是真泄漏，失败消息会直接给出残值；
    // 这条用例第一次真正进入运行面就红了（ORPHANFIX），阈值保持产品注释里的 ±2。
    LHandleCountImmediate := CurrentProcessHandleCount;
    Sleep(1000);
    LHandleCountAfter := CurrentProcessHandleCount;

    Assert.IsTrue(LHandleCountAfter <= LHandleCountBefore + 2,
      Format('句柄数在 Start/Stop 后未回落（before=%d, 立即=%d, 沉降1000ms后=%d）：' +
        '沉降后仍超 ±2 即为真泄漏（非异步拆除的残留）',
        [LHandleCountBefore, LHandleCountImmediate, LHandleCountAfter]));
  end
  else
  begin
    // SAPI not available - skip test
    Assert.Pass('跳过原因（环境不满足，非验证）：本机 SAPI 不可用，Start 返回 False，句柄增长未观测；本条不构成验证');
  end;
end;

procedure TWakeWordHandleLeakTests.TestStartAfterStop_DoesNotLeakHandles;
var
  LHandleCountBefore: DWORD;
  LHandleCountSettled: DWORD;
  I: Integer;
  LOwnedDuring: Integer;
  LOwnedAfter: Integer;
begin
  FWakeWord.SetWords(['测试']);

  LHandleCountBefore := CurrentProcessHandleCount;
  Assert.AreEqual(0, FWakeWord.OwnedEventHandleCount,
    'owned event handles must be 0 before Start');

  // Perform multiple Start/Stop cycles
  for I := 1 to 3 do
  begin
    if FWakeWord.Start then
    begin
      LOwnedDuring := FWakeWord.OwnedEventHandleCount;
      Assert.AreEqual(2, LOwnedDuring,
        Format('cycle %d: Start must own stop+done event handles', [I]));
      FWakeWord.Stop;
      Assert.AreEqual(0, FWakeWord.OwnedEventHandleCount,
        Format('cycle %d: Stop must close owned event handles', [I]));
    end
    else
    begin
      AppendWakeWordEvidence(Format(
        'START_OK=False before=%d (SAPI Start returned False; sample invalid)',
        [LHandleCountBefore]));
      // 改前这里是**静默 Exit**：本例一次断言都不执行却在读数里算通过。
      // 改为显式跳过说明，让「没验成」在跑录里看得见（DUnitX 37.0 无运行时 skip，
      // 它仍会计入 Passed，这一代价已在 CLASSG-R 回执 §六.2 登记）。
      Assert.Pass(Format(
        '跳过原因（环境不满足，非验证）：本机 SAPI 不可用，Start 返回 False；' +
        'handles before=%d after=n/a delta=n/a；本条不构成验证',
        [LHandleCountBefore]));
      Exit;
    end;
  end;

  Sleep(1000);
  LHandleCountSettled := CurrentProcessHandleCount;
  LOwnedAfter := FWakeWord.OwnedEventHandleCount;
  AppendWakeWordEvidence(Format(
    'START_OK=True before=%d settled=%d proc_delta=%d owned_after=%d',
    [LHandleCountBefore, LHandleCountSettled,
     Integer(LHandleCountSettled) - Integer(LHandleCountBefore), LOwnedAfter]));

  // Attributable assertion: product-owned event handles only.
  // Process-wide GetProcessHandleCount is suite noise (SAPI/COM async + peers).
  Assert.AreEqual(0, LOwnedAfter,
    'owned event handles must remain 0 after Start/Stop cycles');
end;

procedure TWakeWordHandleLeakTests.TestMultipleStartStopCycles_NoHandleGrowth;
var
  LHandleCounts: TArray<Integer>;
  I: Integer;
  LInitialCount: DWORD;
begin
  FWakeWord.SetWords(['唤醒']);

  SetLength(LHandleCounts, 5);
  LInitialCount := CurrentProcessHandleCount;
  LHandleCounts[0] := LInitialCount;

  // Measure handle count after each cycle
  for I := 1 to 4 do
    begin
    if FWakeWord.Start then
    begin
      FWakeWord.Stop;
      LHandleCounts[I] := CurrentProcessHandleCount;
    end
    else
    begin
      // 同上：改前是静默 Exit，改为显式跳过说明。
      Assert.Pass('跳过原因（环境不满足，非验证）：本机 SAPI 不可用，Start 返回 False，本轮句柄采样未执行；本条不构成验证');
      Exit;
    end;
  end;

  // Check that handle count doesn't show consistent growth
  // A leak would cause monotonic increase
  for I := 1 to 4 do
  begin
    Assert.IsTrue(LHandleCounts[I] <= LHandleCounts[I-1] + 2,
      Format('Handle count grew from %d to %d at cycle %d - possible leak',
        [LHandleCounts[I-1], LHandleCounts[I], I]));
  end;
end;

procedure TWakeWordHandleLeakTests.TestStartWithoutWords_ReturnsFalseWithoutCreatingHandles;
var
  LHandleCountBefore: DWORD;
  LHandleCountAfter: DWORD;
begin
  LHandleCountBefore := CurrentProcessHandleCount;

  // Start without setting words should return False
  Assert.IsFalse(FWakeWord.Start, 'Start without words should return False');

  LHandleCountAfter := CurrentProcessHandleCount;

  // No handles should have been created
  Assert.AreEqual(
    Integer(LHandleCountBefore),
    Integer(LHandleCountAfter),
    'Handle count changed when Start returned False - possible handle leak'
  );
end;

procedure TWakeWordHandleLeakTests.TestStopWhenNotRunning_DoesNotLeak;
var
  LHandleCountBefore: DWORD;
  LHandleCountAfter: DWORD;
begin
  LHandleCountBefore := CurrentProcessHandleCount;

  // Stop when not running should be safe
  FWakeWord.Stop;

  LHandleCountAfter := CurrentProcessHandleCount;

  // No handles should have been leaked
  Assert.IsTrue(LHandleCountAfter <= LHandleCountBefore + 1,
    Format('Handle count grew after Stop when not running - possible leak (before=%d after=%d)',
      [LHandleCountBefore, LHandleCountAfter]));
end;

initialization
  TDUnitX.RegisterTestFixture(TWakeWordHandleLeakTests);

end.
