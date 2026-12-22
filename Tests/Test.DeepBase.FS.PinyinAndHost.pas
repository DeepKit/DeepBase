unit Test.DeepBase.FS.PinyinAndHost;

{ ============================================================================
  Test.DeepBase.FS.PinyinAndHost - L1-WP8B Pinyin & SCM Host Unit Tests
  ============================================================================ }

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.SyncObjs,
  System.Generics.Collections,
  Winapi.Windows,
  DeepBase.Text.Pinyin,
  DeepBase.WinService.Host;

type
  [TestFixture]
  TTestDeepBaseFsPinyinAndHost = class
  public
    [Test] procedure Test_Pinyin_HanziPolyphonesAndInitials;
    [Test] procedure Test_Pinyin_Over64CharsAndTokens;
    [Test] procedure Test_Pinyin_ScratchZeroHotHeapAllocations;
    [Test] procedure Test_Pinyin_NamePoolCjkOnlyAndPolyphoneMatch;
    [Test] procedure Test_WinServiceHost_ArgParsingExplicitOnly;
    [Test] procedure Test_WinServiceHost_StartStopHeartbeatsAndFailure;
  end;

implementation

const
  CErrorFailedScmConnect = 1063;

type
  TFakeScmBackend = class(TInterfacedObject, IDbWinServiceScmBackend)
  public
    Lock: TCriticalSection;
    Reports: TList<TDbWinServiceStatusRecord>;
    CtrlHandler: TDbServiceCtrlCallback;
    FailRegister: Boolean;
    constructor Create;
    destructor Destroy; override;
    function RegisterStatus(const ServiceName: string;
      const OnControl: TDbServiceCtrlCallback; out Handle: THandle;
      out LastError: DWORD): Boolean;
    function ReportStatus(Handle: THandle;
      const Status: TDbWinServiceStatusRecord): Boolean;
    function CountState(AState: DWORD): Integer;
    function MaxCheckPointForState(AState: DWORD): DWORD;
  end;

constructor TFakeScmBackend.Create;
begin
  inherited Create;
  Lock := TCriticalSection.Create;
  Reports := TList<TDbWinServiceStatusRecord>.Create;
end;

destructor TFakeScmBackend.Destroy;
begin
  Reports.Free;
  Lock.Free;
  inherited Destroy;
end;

function TFakeScmBackend.RegisterStatus(const ServiceName: string;
  const OnControl: TDbServiceCtrlCallback; out Handle: THandle;
  out LastError: DWORD): Boolean;
begin
  if FailRegister then
  begin
    Handle := 0;
    LastError := CErrorFailedScmConnect;
    Result := False;
  end
  else
  begin
    CtrlHandler := OnControl;
    Handle := THandle($1234);
    LastError := ERROR_SUCCESS;
    Result := True;
  end;
end;

function TFakeScmBackend.ReportStatus(Handle: THandle;
  const Status: TDbWinServiceStatusRecord): Boolean;
begin
  Lock.Acquire;
  try
    Reports.Add(Status);
  finally
    Lock.Release;
  end;
  Result := True;
end;

function TFakeScmBackend.CountState(AState: DWORD): Integer;
var
  R: TDbWinServiceStatusRecord;
begin
  Result := 0;
  Lock.Acquire;
  try
    for R in Reports do
      if R.CurrentState = AState then
        Inc(Result);
  finally
    Lock.Release;
  end;
end;

function TFakeScmBackend.MaxCheckPointForState(AState: DWORD): DWORD;
var
  R: TDbWinServiceStatusRecord;
begin
  Result := 0;
  Lock.Acquire;
  try
    for R in Reports do
      if (R.CurrentState = AState) and (R.CheckPoint > Result) then
        Result := R.CheckPoint;
  finally
    Lock.Release;
  end;
end;

function TotalAllocatedBytes: UInt64;
var
  LState: TMemoryManagerState;
  I: Integer;
begin
  {$WARN SYMBOL_PLATFORM OFF}
  GetMemoryManagerState(LState);
  {$WARN SYMBOL_PLATFORM ON}
  Result := LState.TotalAllocatedMediumBlockSize + LState.TotalAllocatedLargeBlockSize;
  for I := Low(LState.SmallBlockTypeStates) to High(LState.SmallBlockTypeStates) do
    Inc(Result, UInt64(LState.SmallBlockTypeStates[I].AllocatedBlockCount) *
      UInt64(LState.SmallBlockTypeStates[I].UseableBlockSize));
end;

procedure TTestDeepBaseFsPinyinAndHost.Test_Pinyin_HanziPolyphonesAndInitials;
var
  LCompiled: TDbPinyinCompiled;
  LKind: TDbPinyinMatchKind;
  LIndices: TArray<Integer>;
  LInit: string;
begin
  EnsurePinyinReady;
  // U+91CD (zhong/chong) + U+5E86 (qing)
  LInit := GetPinyinInitials(Char($91CD) + Char($5E86));
  Assert.AreEqual('zq', LInit);

  // Polyphone reading #2: chong + qing
  LCompiled := CompilePinyinText(Char($91CD) + Char($5E86) + '_doc.txt');
  Assert.IsTrue(LCompiled.HasHanzi);
  Assert.IsTrue(MatchPinyinTokens('chongqing', LCompiled, LKind, LIndices));
  Assert.IsTrue(LKind in [pmkFullPrefix, pmkFullExact]);
  Assert.IsTrue(MatchPinyinTokens('zhongqing', LCompiled, LKind, LIndices));
  Assert.IsTrue(MatchPinyinTokens('cq', LCompiled, LKind, LIndices));
  Assert.IsTrue(MatchPinyinTokens('zq', LCompiled, LKind, LIndices));
end;

procedure TTestDeepBaseFsPinyinAndHost.Test_Pinyin_Over64CharsAndTokens;
var
  LName, LQuery: string;
  LCompiled: TDbPinyinCompiled;
  LScratch: TDbPinyinScratch;
  LKind: TDbPinyinMatchKind;
begin
  // 80 ASCII prefix chars + Hanzi tail (> 64 tokens & > 64-char query).
  LName := StringOfChar('a', 80) + Char($4E2D) + Char($6587) + 'Doc';
  LQuery := StringOfChar('a', 80) + 'zhongwen';
  LCompiled := CompilePinyinText(LName);
  LScratch := Default(TDbPinyinScratch);
  Assert.IsTrue(MatchPinyinTokensScratch(LQuery, LCompiled, LScratch, LKind),
    'Must support > 64 chars and > 64 tokens without hard cap');
  Assert.AreEqual(pmkFullPrefix, LKind);
end;

procedure TTestDeepBaseFsPinyinAndHost.Test_Pinyin_ScratchZeroHotHeapAllocations;
var
  LCompiled: TDbPinyinCompiled;
  LScratch: TDbPinyinScratch;
  LKind: TDbPinyinMatchKind;
  LBefore, LAfter: UInt64;
  I: Integer;
begin
  // U+5FAE U+4FE1 = weixin
  LCompiled := CompilePinyinText(Char($5FAE) + Char($4FE1) + '_report_2026');
  LScratch := Default(TDbPinyinScratch);
  // Warm up scratch buffer once.
  Assert.IsTrue(MatchPinyinTokensScratch('weixin', LCompiled, LScratch, LKind));
  LBefore := TotalAllocatedBytes;
  for I := 1 to 200 do
    Assert.IsTrue(MatchPinyinTokensScratch('weixin', LCompiled, LScratch, LKind));
  LAfter := TotalAllocatedBytes;
  Assert.AreEqual(LBefore, LAfter, 'Hot pinyin query with reused scratch must allocate 0 bytes');
end;

procedure TTestDeepBaseFsPinyinAndHost.Test_Pinyin_NamePoolCjkOnlyAndPolyphoneMatch;
var
  LPool: TDbPinyinNamePool;
  LScratch: TDbPinyinScratch;
  LKind: TDbPinyinMatchKind;
begin
  LPool := TDbPinyinNamePool.Create;
  try
    // Pure ASCII name MUST NOT be indexed in CJK-only pool.
    Assert.IsFalse(LPool.AddName(1, 'readme.md'));
    Assert.IsFalse(LPool.HasEntry(1));
    Assert.AreEqual(0, LPool.EntryCount);

    // U+94F6 U+884C (yin hang / xing) + U+8D26 U+5355 (zhang dan / shan)
    Assert.IsTrue(LPool.AddName(2, Char($94F6) + Char($884C) + Char($8D26) + Char($5355) + '.pdf'));
    Assert.IsTrue(LPool.HasEntry(2));
    Assert.AreEqual(1, LPool.EntryCount);

    LScratch := Default(TDbPinyinScratch);
    Assert.IsTrue(LPool.MatchNameId(2, 'yhzd', LScratch, LKind));
    Assert.IsTrue(LPool.MatchNameId(2, 'yinhang', LScratch, LKind));
    Assert.IsTrue(LPool.MatchNameId(2, 'yinxing', LScratch, LKind));
    Assert.IsTrue(LPool.InitialsMatchPrefix(2, 'yhz'));
    Assert.IsFalse(LPool.InitialsMatchPrefix(2, 'abc'));
    Assert.IsFalse(LPool.MatchNameId(2, 'notfound', LScratch, LKind));
  finally
    LPool.Free;
  end;
end;

procedure TTestDeepBaseFsPinyinAndHost.Test_WinServiceHost_ArgParsingExplicitOnly;
var
  R: TDbWinServiceArgs;
begin
  // Empty args must fail (no implicit console fallback or parent-process guess).
  R := ParseWinServiceArgs([]);
  Assert.AreEqual(wscInvalid, R.Command);

  R := ParseWinServiceArgs(['--service']);
  Assert.AreEqual(wscService, R.Command);

  R := ParseWinServiceArgs(['--console', '--pipe-name', '\\.\pipe\custom', '--data-dir', 'C:\d']);
  Assert.AreEqual(wscConsole, R.Command);
  Assert.AreEqual('\\.\pipe\custom', R.PipeName);
  Assert.AreEqual('C:\d', R.DataDir);

  R := ParseWinServiceArgs(['--uninstall', '--purge-data']);
  Assert.AreEqual(wscUninstall, R.Command);
  Assert.IsTrue(R.PurgeData);

  // Conflicting modes rejected.
  R := ParseWinServiceArgs(['--service', '--console']);
  Assert.AreEqual(wscInvalid, R.Command);

  // Missing option value rejected.
  R := ParseWinServiceArgs(['--console', '--pipe-name']);
  Assert.AreEqual(wscInvalid, R.Command);
end;

procedure TTestDeepBaseFsPinyinAndHost.Test_WinServiceHost_StartStopHeartbeatsAndFailure;
var
  LFake: TFakeScmBackend;
  LHost: TDbWinServiceHost;
  LExit: DWORD;
  LOk: Boolean;
begin
  // 1. Register failure path.
  LFake := TFakeScmBackend.Create;
  LFake.FailRegister := True;
  LHost := TDbWinServiceHost.Create('DeepBaseFsIndexSvc', LFake, 20, 5000);
  try
    LOk := LHost.ExecuteServiceMain(
      function(AStop: THandle; const AOnReady: TProc): DWORD
      begin
        Result := 0;
      end, LExit);
    Assert.IsFalse(LOk);
    Assert.AreEqual(DWORD(CErrorFailedScmConnect), LExit);
  finally
    LHost.Free;
  end;

  // 2. Heartbeat increments dwCheckPoint in START_PENDING & STOP_PENDING,
  //    StopEvent cancels work cleanly, transitions to STOPPED with 0 error.
  LFake := TFakeScmBackend.Create;
  LHost := TDbWinServiceHost.Create('DeepBaseFsIndexSvc', LFake, 20, 5000);
  try
    LOk := LHost.ExecuteServiceMain(
      function(AStop: THandle; const AOnReady: TProc): DWORD
      begin
        Sleep(90);
        AOnReady();
        // Trigger STOP control on fake SCM handler.
        LFake.CtrlHandler(DB_SVC_CONTROL_STOP);
        Assert.AreEqual(DWORD(WAIT_OBJECT_0), WaitForSingleObject(AStop, 1000));
        Sleep(90);
        Result := 0;
      end, LExit);
    Assert.IsTrue(LOk);
    Assert.AreEqual(DWORD(0), LExit);
    Assert.IsTrue(LFake.MaxCheckPointForState(DB_SVC_START_PENDING) >= 1,
      'START_PENDING must increment dwCheckPoint heartbeat');
    Assert.IsTrue(LFake.MaxCheckPointForState(DB_SVC_STOP_PENDING) >= 1,
      'STOP_PENDING must increment dwCheckPoint heartbeat');
    Assert.IsTrue(LFake.CountState(DB_SVC_RUNNING) = 1);
    Assert.AreEqual(DWORD(DB_SVC_STOPPED), LHost.CurrentState);
  finally
    LHost.Free;
  end;
end;

end.
