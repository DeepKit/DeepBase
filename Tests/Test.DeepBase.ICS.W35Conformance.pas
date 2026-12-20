{ ============================================================================
  Test.DeepBase.ICS.W35Conformance - 16 Deterministic & Mutation Tests (W3.5)

  Version: 1.0 (DEEPBASE-ICS-W3.5, Delphi 13.1 Win64 Pure RTL)
  Description: Verifies the 6 narrow pure-RTL ICS contract units:
               OutputFrame, Protection, Dependency, DispatchAuth,
               Provenance, EventRecord. Zero VCL/FMX/FireDAC dependencies.
  ============================================================================ }

unit Test.DeepBase.ICS.W35Conformance;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils;

type
  TIcsW35LogProc = reference to procedure(const ALine: string);

function RunAllW35ConformanceChecks(out ATotal, AFailed: Integer;
  out AFailureReport: string; const ALogProc: TIcsW35LogProc = nil): Boolean;

implementation

uses
  System.Classes,
  System.SyncObjs,
  System.IOUtils,
  System.Generics.Collections,
  DeepBase.EHAI.Types,
  DeepBase.ICS.OutputFrame,
  DeepBase.ICS.Protection,
  DeepBase.ICS.Dependency,
  DeepBase.ICS.DispatchAuth,
  DeepBase.ICS.Provenance,
  DeepBase.ICS.EventRecord;

type
  TWorkerProcThread = class(TThread)
  private
    FProc: TProc;
  protected
    procedure Execute; override;
  public
    constructor Create(const AProc: TProc);
  end;

constructor TWorkerProcThread.Create(const AProc: TProc);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FProc := AProc;
end;

procedure TWorkerProcThread.Execute;
begin
  if Assigned(FProc) then
    FProc();
end;

function FindRepoRoot: string;
var
  Dir, Parent: string;
  Attempt: Integer;
begin
  for Attempt := 0 to 1 do
  begin
    if Attempt = 0 then
      Dir := ExcludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)))
    else
      Dir := ExcludeTrailingPathDelimiter(GetCurrentDir);
    while Dir <> '' do
    begin
      if TFile.Exists(TPath.Combine(Dir, 'DeepBaseCore.dpk')) and
         TDirectory.Exists(TPath.Combine(Dir, 'Core')) then
        Exit(Dir);
      Parent := ExcludeTrailingPathDelimiter(TPath.GetDirectoryName(Dir));
      if (Parent = '') or SameText(Parent, Dir) then
        Break;
      Dir := Parent;
    end;
  end;
  Result := '';
end;

function ExtractUsesUnits(const APasText: string): TArray<string>;
var
  List: TList<string>;
  Lower, Token: string;
  PosIdx, SemiIdx, EndIdx: Integer;
  Parts: TArray<string>;
  Clean: string;
  InCommentBrace, InCommentParen, InString: Boolean;

  function StripCommentsAndDirectives(const Src: string): string;
  var
    SB: TStringBuilder;
    K, Len: Integer;
  begin
    SB := TStringBuilder.Create(Length(Src));
    try
      K := 1;
      Len := Length(Src);
      InCommentBrace := False;
      InCommentParen := False;
      InString := False;
      while K <= Len do
      begin
        if InCommentBrace then
        begin
          if Src[K] = '}' then InCommentBrace := False;
          Inc(K);
        end
        else if InCommentParen then
        begin
          if (Src[K] = '*') and (K < Len) and (Src[K + 1] = ')') then
            begin InCommentParen := False; Inc(K, 2); end
          else Inc(K);
        end
        else if InString then
        begin
          if Src[K] = '''' then InString := False;
          Inc(K);
        end
        else if (Src[K] = '/') and (K < Len) and (Src[K + 1] = '/') then
        begin
          while (K <= Len) and (Src[K] <> #10) do Inc(K);
        end
        else if Src[K] = '{' then
        begin
          InCommentBrace := True; Inc(K);
        end
        else if (Src[K] = '(') and (K < Len) and (Src[K + 1] = '*') then
        begin
          InCommentParen := True; Inc(K, 2);
        end
        else if Src[K] = '''' then
        begin
          InString := True; Inc(K);
        end
        else
        begin
          SB.Append(Src[K]);
          Inc(K);
        end;
      end;
      Result := SB.ToString;
    finally
      SB.Free;
    end;
  end;

  procedure ScanUsesAfter(const CleanSrc, LowerSrc: string; StartPos: Integer);
  var
    Idx: Integer;
  begin
    PosIdx := StartPos;
    while PosIdx <= Length(LowerSrc) do
    begin
      PosIdx := Pos('uses', LowerSrc, PosIdx);
      if PosIdx = 0 then Break;
      if ((PosIdx = 1) or (not CharInSet(LowerSrc[PosIdx - 1], ['a'..'z', '0'..'9', '_']))) and
         ((PosIdx + 4 > Length(LowerSrc)) or (not CharInSet(LowerSrc[PosIdx + 4], ['a'..'z', '0'..'9', '_']))) then
      begin
        SemiIdx := Pos(';', CleanSrc, PosIdx + 4);
        if SemiIdx > 0 then
        begin
          Token := Copy(CleanSrc, PosIdx + 4, SemiIdx - (PosIdx + 4));
          Parts := Token.Split([',', #13, #10, #9, ' '], TStringSplitOptions.ExcludeEmpty);
          for Idx := 0 to High(Parts) do
          begin
            Clean := Trim(Parts[Idx]);
            if (Clean <> '') and (not SameText(Clean, 'in')) and (Pos('.', Clean) >= 0) then
              List.Add(Clean);
          end;
          PosIdx := SemiIdx + 1;
          Continue;
        end;
      end;
      Inc(PosIdx, 4);
    end;
  end;

var
  Stripped: string;
begin
  List := TList<string>.Create;
  try
    Stripped := StripCommentsAndDirectives(APasText);
    Lower := LowerCase(Stripped);
    EndIdx := Length(Lower);
    if EndIdx > 0 then
      ScanUsesAfter(Stripped, Lower, 1);
    Result := List.ToArray;
  finally
    List.Free;
  end;
end;

function RunAllW35ConformanceChecks(out ATotal, AFailed: Integer;
  out AFailureReport: string; const ALogProc: TIcsW35LogProc): Boolean;
const
  W35_UNITS: array[0..5] of string = (
    'DeepBase.ICS.OutputFrame',
    'DeepBase.ICS.Protection',
    'DeepBase.ICS.Dependency',
    'DeepBase.ICS.DispatchAuth',
    'DeepBase.ICS.Provenance',
    'DeepBase.ICS.EventRecord'
  );
  FROZEN_UNITS: array[0..2] of string = (
    'Core\DeepBase.EHAI.Types.pas',
    'Core\DeepBase.ICS.Contracts.pas',
    'Core\DeepBase.HB.Reconcile.pas'
  );
var
  FailureList: TList<string>;

  procedure Check(const AId: string; APassed: Boolean; const ADetail: string);
  var
    Line: string;
  begin
    Inc(ATotal);
    if APassed then
      Line := Format('[PASS] %s | %s', [AId, ADetail])
    else
    begin
      Inc(AFailed);
      Line := Format('[FAIL] %s | %s', [AId, ADetail]);
      FailureList.Add(Line);
    end;
    if Assigned(ALogProc) then
      ALogProc(Line);
  end;

  procedure RunOutputFrameTests;
  const
    RACE_CHUNKS = 40;
  var
    Owner: IIcsOutputFrameOwner;
    RawOwner: TIcsSerializedFrameOwner;
    Target: TEhaiTargetIdentity;
    Rev1, Rev2: TEhaiRevisionStamp;
    Id1, Id2: TIcsOutputFrameId;
    Snap1, Snap2, AxisFrame: TIcsOutputFrame;
    Res1, Res2, ResOld, ResTimeout: TIcsFreezeResult;
    StartEvt, ReadyEvt, ReleaseEvt: TEvent;
    AppendThread, StopThread, HolderThread: TWorkerProcThread;
    Accepted: array[0..RACE_CHUNKS - 1] of Boolean;
    I: Integer;
    RaceOk, AllAcceptedPresent, AllRejectedAbsent, TimeoutOk: Boolean;
    Tok: string;
  begin
    Target := TEhaiTargetIdentity.Create('ctx-w35', 'doc-1', 'ws:main', 1);
    Rev1 := TEhaiRevisionStamp.Create(Target, 'r1');
    Rev2 := TEhaiRevisionStamp.Create(Target, 'r2');

    // W35-01: OutputRev increments & old-stream chunk rejection
    Owner := TIcsSerializedFrameOwner.Create(500);
    Id1 := Owner.BeginNewStream(Target, Rev1);
    Id2 := Owner.BeginNewStream(Target, Rev2);
    Check('W35-01',
      Id2.IsNewerRevForTarget(Id1) and (UInt64(Id2.OutputRev) = UInt64(Id1.OutputRev) + 1) and
      (not Owner.TryAppendChunk(Id1, 'stale')) and
      Owner.TryAppendChunk(Id2, 'fresh') and
      (Owner.StopAndFreeze(Id1, Snap1) = frStaleRevision) and
      Owner.TryGetSnapshot(Id2, Snap2) and (Snap2.Text = 'fresh'),
      'OutputRev increments monotonically and rejects stale-stream chunks/freeze');

    // W35-02: Stop & Freeze exact sequence (Chunk A -> Stop -> late Chunk A)
    Owner := TIcsSerializedFrameOwner.Create(500);
    Id1 := Owner.BeginNewStream(Target, Rev1);
    Owner.TryAppendChunk(Id1, 'A');
    Res1 := Owner.StopAndFreeze(Id1, Snap1);
    RaceOk := Owner.TryAppendChunk(Id1, 'LATE');
    Res2 := Owner.StopAndFreeze(Id1, Snap2);
    ResOld := Owner.StopAndFreeze(Id2, AxisFrame);
    Check('W35-02',
      (Res1 = frFrozen) and Snap1.Frozen and (Snap1.Text = 'A') and
      (not RaceOk) and (Res2 = frAlreadyFrozen) and (Snap2.Text = 'A') and
      (not Owner.MarkStreamCompleteness(Id1, ocComplete)) and
      (ResOld = frStaleRevision),
      'StopAndFreeze locks frame at Chunk A, blocks late chunks & repeat stop returns frozen snapshot');

    // W35-03: Multi-thread barrier race between TryAppendChunk and StopAndFreeze
    Owner := TIcsSerializedFrameOwner.Create(2000);
    Id1 := Owner.BeginNewStream(Target, Rev1);
    FillChar(Accepted, SizeOf(Accepted), 0);
    StartEvt := TEvent.Create(nil, True, False, '');
    Snap1 := Default(TIcsOutputFrame);
    Res1 := frInvalidState;
    AppendThread := TWorkerProcThread.Create(
      procedure
      var K: Integer;
      begin
        StartEvt.WaitFor(5000);
        for K := 0 to RACE_CHUNKS - 1 do
        begin
          Accepted[K] := Owner.TryAppendChunk(Id1, Format('[#%d]', [K]));
          if (K mod 4) = 0 then TThread.Yield;
        end;
      end);
    StopThread := TWorkerProcThread.Create(
      procedure
      begin
        StartEvt.WaitFor(5000);
        TThread.Sleep(0);
        Res1 := Owner.StopAndFreeze(Id1, Snap1);
      end);
    try
      AppendThread.Start;
      StopThread.Start;
      StartEvt.SetEvent;
      AppendThread.WaitFor;
      StopThread.WaitFor;
    finally
      StopThread.Free;
      AppendThread.Free;
      StartEvt.Free;
    end;
    AllAcceptedPresent := True;
    AllRejectedAbsent := True;
    for I := 0 to RACE_CHUNKS - 1 do
    begin
      Tok := Format('[#%d]', [I]);
      if Accepted[I] then
        AllAcceptedPresent := AllAcceptedPresent and (Pos(Tok, Snap1.Text) > 0)
      else
        AllRejectedAbsent := AllRejectedAbsent and (Pos(Tok, Snap1.Text) = 0);
    end;
    Check('W35-03',
      (Res1 = frFrozen) and Snap1.Frozen and AllAcceptedPresent and AllRejectedAbsent and
      (not Owner.TryAppendChunk(Id1, '[AFTER]')),
      'Barrier race linearized: accepted chunks all in frozen snapshot, rejected chunks all absent');

    // W35-04: 4-axis non-conflation
    AxisFrame := Default(TIcsOutputFrame);
    AxisFrame.Id := Id1;
    AxisFrame.Frozen := True;
    AxisFrame.Completeness := ocTruncated;
    AxisFrame.Accepted := oaAccepted;
    AxisFrame.Executable := True;
    RaceOk := not AxisFrame.CanExecute;
    AxisFrame.Completeness := ocPartial;
    RaceOk := RaceOk and (not AxisFrame.CanExecute);
    AxisFrame.Completeness := ocComplete;
    AxisFrame.Accepted := oaNotReviewed;
    RaceOk := RaceOk and (not AxisFrame.CanExecute);
    AxisFrame.Accepted := oaAccepted;
    AxisFrame.Executable := False;
    RaceOk := RaceOk and (not AxisFrame.CanExecute);
    AxisFrame.Executable := True;
    AxisFrame.Frozen := False;
    RaceOk := RaceOk and (not AxisFrame.CanExecute);
    AxisFrame.Frozen := True;
    RaceOk := RaceOk and AxisFrame.CanExecute;
    Check('W35-04', RaceOk,
      'Four axes (Frozen, Completeness, Accepted, Executable) remain strictly orthogonal');

    // W35-05: Lease timeout returns frLeaseTimeout (no deadlock)
    RawOwner := TIcsSerializedFrameOwner.Create(60);
    Owner := RawOwner;
    Id1 := Owner.BeginNewStream(Target, Rev1);
    ReadyEvt := TEvent.Create(nil, True, False, '');
    ReleaseEvt := TEvent.Create(nil, True, False, '');
    HolderThread := TWorkerProcThread.Create(
      procedure
      begin
        if RawOwner.TryHoldExclusiveLease(1000) then
        try
          ReadyEvt.SetEvent;
          ReleaseEvt.WaitFor(5000);
        finally
          RawOwner.ReleaseExclusiveLease;
        end;
      end);
    try
      HolderThread.Start;
      ReadyEvt.WaitFor(2000);
      ResTimeout := Owner.StopAndFreeze(Id1, Snap1);
      TimeoutOk := (ResTimeout = frLeaseTimeout) and (not Owner.TryAppendChunk(Id1, 'blocked'));
      ReleaseEvt.SetEvent;
      HolderThread.WaitFor;
    finally
      HolderThread.Free;
      ReleaseEvt.Free;
      ReadyEvt.Free;
    end;
    Check('W35-05', TimeoutOk and (Owner.StopAndFreeze(Id1, Snap1) = frFrozen),
      'Contended StopAndFreeze returns frLeaseTimeout without deadlock and succeeds once released');
  end;

  procedure RunProtectionAndDependencyTests;
  var
    NowUtc: TEhaiUtc;
    FakeGuid, ValidGuid: TGUID;
    Mark: TIcsProtectionMark;
    Reason: string;
    Grant: TIcsProtectionGrant;
    AcceptVerifier, RejectVerifier: TIcsGrantVerifierFunc;
    EvalBlock, EvalDemote, EvalPass: TIcsDependencyEvaluation;
  begin
    NowUtc := TEhaiUtc.FromUnixMs(1766040000000);
    FakeGuid := TGUID.Create('{11111111-2222-4333-8444-555555555555}');
    ValidGuid := TGUID.Create('{AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE}');
    Grant.GrantId := ValidGuid;
    Grant.GrantedScopeId := 'ws:pinned';
    Grant.OverrideReason := 'Approved baseline migration';
    Grant.ExpiresAtUtc := NowUtc.AddSeconds(60);

    AcceptVerifier :=
      function(const AGrantId: TGUID; const ATargetScope: string;
        const AEvalUtc: TEhaiUtc): Boolean
      begin
        Result := IsEqualGUID(AGrantId, Grant.GrantId) and
                  Grant.IsWellFormedAt(ATargetScope, AEvalUtc);
      end;
    RejectVerifier :=
      function(const AGrantId: TGUID; const ATargetScope: string;
        const AEvalUtc: TEhaiUtc): Boolean
      begin
        Result := False;
      end;

    // W35-06: 3-level protection matrix + forged GrantId fails closed
    Check('W35-06',
      EhaiCanMutateProtectedZone(TIcsProtectionMark.Generated, esAI, 'ws:gen', NowUtc, nil, Reason) and
      EhaiCanMutateProtectedZone(TIcsProtectionMark.HumanTouchedSoft, esHuman, 'ws:soft', NowUtc, nil, Reason) and
      (not EhaiCanMutateProtectedZone(TIcsProtectionMark.Create(plHumanTouchedSoft, FakeGuid, 'ai'), esAI, 'ws:soft', NowUtc, nil, Reason)) and
      (not EhaiCanMutateProtectedZone(TIcsProtectionMark.Create(plPinnedBaselineHard, FakeGuid, 'forged'), esAI, 'ws:pinned', NowUtc, nil, Reason)) and
      (not EhaiCanMutateProtectedZone(TIcsProtectionMark.Create(plPinnedBaselineHard, FakeGuid, 'forged'), esAI, 'ws:pinned', NowUtc, RejectVerifier, Reason)) and
      (not EhaiCanMutateProtectedZone(TIcsProtectionMark.Create(plPinnedBaselineHard, ValidGuid, 'expired'), esAI, 'ws:pinned', NowUtc.AddSeconds(120), AcceptVerifier, Reason)) and
      EhaiCanMutateProtectedZone(TIcsProtectionMark.Create(plPinnedBaselineHard, ValidGuid, 'ok'), esAI, 'ws:pinned', NowUtc, AcceptVerifier, Reason) and
      (not EhaiCanMutateProtectedZone(TIcsProtectionMark.PinnedBaselineHard(''), esHuman, 'ws:pinned', NowUtc, nil, Reason)) and
      EhaiCanMutateProtectedZone(TIcsProtectionMark.PinnedBaselineHard('human emergency override'), esHuman, 'ws:pinned', NowUtc, nil, Reason),
      '3-level protection fails closed on forged GrantId without AVerifier=True and respects human override rules');

    // W35-07: EvaluateDependencySlices vrUnknown critical hard-block vs evidence soft-demote
    EvalBlock := EvaluateDependencySlices([
      TIcsDependencySlice.Create('auth-sig', dcExecutionCritical, vrUnknown, 'timeout'),
      TIcsDependencySlice.Create('hint-doc', dcCandidateEvidence, vrTrue)
    ]);
    EvalDemote := EvaluateDependencySlices([
      TIcsDependencySlice.Create('auth-sig', dcExecutionCritical, vrTrue),
      TIcsDependencySlice.Create('alt-cite', dcCandidateEvidence, vrUnknown, 'cache miss'),
      TIcsDependencySlice.Create('stale-note', dcCandidateEvidence, vrFalse, 'outdated')
    ]);
    EvalPass := EvaluateDependencySlices([
      TIcsDependencySlice.Create('auth-sig', dcExecutionCritical, vrTrue),
      TIcsDependencySlice.Create('hint-doc', dcCandidateEvidence, vrTrue)
    ]);
    Check('W35-07',
      (EvalBlock.Verdict = dgvHardBlocked) and (Length(EvalBlock.BlockingIds) = 1) and (EvalBlock.BlockingIds[0] = 'auth-sig') and
      (EvalDemote.Verdict = dgvProceedWithSoftDemote) and (Length(EvalDemote.BlockingIds) = 0) and (Length(EvalDemote.DemotedReasons) = 2) and
      (EvalPass.Verdict = dgvProceed) and (Length(EvalPass.BlockingIds) = 0),
      '3-valued dependency gate hard-blocks critical vrUnknown and soft-demotes evidence vrUnknown/vrFalse');
    Mark := TIcsProtectionMark.Generated;
    if Mark.Level <> plGeneratedZone then Check('W35-06-SANITY', False, 'unreachable');
  end;

  procedure RunDispatchAuthTests;
  var
    ScopeA, ScopeB, ScopeCol1, ScopeCol2: TIcsAuthorizationScope;
    Auth, AuthReload: IIcsDispatchAuthority;
    StampA, StampB, StaleStamp: TIcsAuthStamp;
    TmpDir, JournalFile, Err: string;
    R1, R2, R3, ROutcome: TIcsDispatchCasResult;
    ExecCount, WinnerCount, AlreadyCount: Integer;
    ReadyEvt, ReleaseEvt, StartEvt: TEvent;
    T1, T2: TWorkerProcThread;
    HasOutcome: Boolean;
  begin
    // W35-08: Reject wildcards, empty fields, and prevent delimiter collisions
    ScopeCol1 := TIcsAuthorizationScope.Create('a|b', 'c', 'p', 'l');
    ScopeCol2 := TIcsAuthorizationScope.Create('a', 'b|c', 'p', 'l');
    Check('W35-08',
      (not TIcsAuthorizationScope.Create('', 's', 'p', 'l').IsValid) and
      (not TIcsAuthorizationScope.Create('u', 'ws:*', 'p', 'l').IsValid) and
      (not TIcsAuthorizationScope.Create('u', 's', ' ', 'l').IsValid) and
      ScopeCol1.IsValid and ScopeCol2.IsValid and
      (ScopeCol1.CanonicalKey <> ScopeCol2.CanonicalKey),
      'TIcsAuthorizationScope rejects empty/wildcard fields and prevents length-prefix delimiter collision');

    // W35-09: AuthRev TOCTOU concurrent bump fails dispatch
    Auth := TIcsAtomicDispatchAuthority.Create;
    ScopeA := TIcsAuthorizationScope.Create('alice', 'ws:a', 'write', 'lease-1');
    StampA := Auth.SeedOrGrantScope(ScopeA, 1);
    StaleStamp := StampA;
    ExecCount := 0;
    ReadyEvt := TEvent.Create(nil, True, False, '');
    ReleaseEvt := TEvent.Create(nil, True, False, '');
    T1 := TWorkerProcThread.Create(
      procedure
      begin
        ReadyEvt.SetEvent;
        ReleaseEvt.WaitFor(5000);
        R1 := Auth.TryDispatchOnce(ScopeA, StaleStamp, 'op-toctou',
          procedure begin TInterlocked.Increment(ExecCount); end);
      end);
    try
      T1.Start;
      ReadyEvt.WaitFor(2000);
      Auth.BumpAuthRev(ScopeA);
      ReleaseEvt.SetEvent;
      T1.WaitFor;
    finally
      T1.Free;
      ReleaseEvt.Free;
      ReadyEvt.Free;
    end;
    Check('W35-09', (R1 = dcrStaleAuthRev) and (ExecCount = 0),
      'Concurrent AuthRev bump rejects stale CAS dispatch with dcrStaleAuthRev and 0 executions');

    // W35-10: LeaseVersion & FencingEpoch isolation across distinct tuples
    ScopeB := TIcsAuthorizationScope.Create('alice', 'ws:a', 'write', 'lease-2');
    StampA := Auth.SeedOrGrantScope(ScopeA, 2);
    StampB := Auth.SeedOrGrantScope(ScopeB, 5);
    Auth.RevokeLease(ScopeA);
    ExecCount := 0;
    R1 := Auth.TryDispatchOnce(ScopeA, StampA, 'op-iso-a',
      procedure begin TInterlocked.Increment(ExecCount); end);
    R2 := Auth.TryDispatchOnce(ScopeB,
      TIcsAuthStamp.Create(StampB.AuthRev, StampB.LeaseVersion + 1, StampB.FencingEpoch),
      'op-iso-lv', procedure begin TInterlocked.Increment(ExecCount); end);
    R3 := Auth.TryDispatchOnce(ScopeB, StampB, 'op-iso-b',
      procedure begin TInterlocked.Increment(ExecCount); end);
    Check('W35-10', (R1 = dcrDenied) and (R2 = dcrStaleLeaseVersion) and (R3 = dcrCommitted) and (ExecCount = 1),
      'Revoking lease-1 and checking stale LeaseVersion isolates lease-2 cleanly');

    // W35-11: OperationId concurrent idempotency (at-most-once)
    ExecCount := 0;
    WinnerCount := 0;
    AlreadyCount := 0;
    StartEvt := TEvent.Create(nil, True, False, '');
    T1 := TWorkerProcThread.Create(
      procedure
      var LR: TIcsDispatchCasResult;
      begin
        StartEvt.WaitFor(5000);
        LR := Auth.TryDispatchOnce(ScopeB, StampB, 'op-idem-1',
          procedure begin TInterlocked.Increment(ExecCount); Sleep(10); end);
        if LR = dcrCommitted then TInterlocked.Increment(WinnerCount)
        else if LR = dcrAlreadyDispatched then TInterlocked.Increment(AlreadyCount);
      end);
    T2 := TWorkerProcThread.Create(
      procedure
      var LR: TIcsDispatchCasResult;
      begin
        StartEvt.WaitFor(5000);
        LR := Auth.TryDispatchOnce(ScopeB, StampB, 'op-idem-1',
          procedure begin TInterlocked.Increment(ExecCount); Sleep(10); end);
        if LR = dcrCommitted then TInterlocked.Increment(WinnerCount)
        else if LR = dcrAlreadyDispatched then TInterlocked.Increment(AlreadyCount);
      end);
    try
      T1.Start;
      T2.Start;
      StartEvt.SetEvent;
      T1.WaitFor;
      T2.WaitFor;
    finally
      T2.Free;
      T1.Free;
      StartEvt.Free;
    end;
    Check('W35-11', (ExecCount = 1) and (WinnerCount = 1) and (AlreadyCount = 1),
      'Concurrent duplicate OperationId executes effect exactly once; rival gets dcrAlreadyDispatched');

    // W35-12: AEffect exception persisted as dcrUnknown, survives reload & corrupt journal fails closed
    TmpDir := TPath.Combine(TPath.GetTempPath, 'db_w35_' + TGUID.NewGuid.ToString);
    TDirectory.CreateDirectory(TmpDir);
    try
      JournalFile := TPath.Combine(TmpDir, 'dispatch.journal.json');
      Auth := TIcsAtomicDispatchAuthority.Create(JournalFile);
      StampA := Auth.SeedOrGrantScope(ScopeA, 1);
      ExecCount := 0;
      R1 := Auth.TryDispatchOnce(ScopeA, StampA, 'op-boom',
        procedure
        begin
          Inc(ExecCount);
          raise EInvalidOpException.Create('simulated downstream ambiguity');
        end);
      AuthReload := TIcsAtomicDispatchAuthority.Create(JournalFile);
      HasOutcome := AuthReload.GetOperationOutcome('op-boom', ROutcome);
      R2 := AuthReload.TryDispatchOnce(ScopeA, StampA, 'op-boom',
        procedure begin Inc(ExecCount); end);
      TFile.WriteAllText(JournalFile, '{corrupt', TEncoding.UTF8);
      R3 := dcrCommitted;
      if not AuthReload.ReloadFromJournal(Err) then
        R3 := AuthReload.TryDispatchOnce(ScopeA, StampA, 'op-after-corrupt',
          procedure begin Inc(ExecCount); end);
      Check('W35-12',
        (R1 = dcrUnknown) and HasOutcome and (ROutcome = dcrUnknown) and
        (R2 = dcrAlreadyDispatched) and (R3 = dcrDenied) and (ExecCount = 1),
        'Exception persists as dcrUnknown across journal reload, never auto-retries & corrupt journal fails closed');
    finally
      if TDirectory.Exists(TmpDir) then TDirectory.Delete(TmpDir, True);
    end;
  end;

  procedure RunProvenanceAndEventRecordTests;
  var
    NowUtc, RolledUtc: TEhaiUtc;
    TagHuman, TagAI, TagUnres, TagDerived: TIcsProvenanceTag;
    Counter: TIcsSuppressionCounter;
    ParentLookup: TIcsParentLookupFunc;
    OptNone, OptZero: TIcsOptionalInt64;
    MStart, MEnd, MDomainB: TIcsMonotonicMark;
    LatOk, LatBad: TIcsOptionalInt64;
    Ev1, Ev2: TIcsEventRecordV1;
    FrameId: TIcsOutputFrameId;
    Target: TEhaiTargetIdentity;
  begin
    // W35-13: 4-state epistemic lock + N/H/T disclosure + rule review transitions
    NowUtc := TEhaiUtc.FromUnixMs(1766040000000);
    TagHuman := TIcsProvenanceTag.HumanConfirmed('spec-1', 'sha:aaa', 'alice', NowUtc);
    TagAI := TIcsProvenanceTag.AIProposed('spec-2', 'sha:bbb');
    TagUnres := TIcsProvenanceTag.Unresolved('spec-3');
    TagDerived := TIcsProvenanceTag.Derived('spec-4', 'sha:ccc', 'spec-1', 'sha:aaa');
    ParentLookup :=
      function(AParentId, AParentDigest: string): Boolean
      begin
        Result := (AParentId = 'spec-1') and (AParentDigest = 'sha:aaa');
      end;
    Counter.Reset;
    Counter.RecordEvent(True, False);
    Counter.RecordEvent(False, True);
    Counter.RecordEvent(False, False);
    Check('W35-13',
      TagHuman.CanAuthorizeBehavioralExecution(nil) and
      (not TagAI.CanAuthorizeBehavioralExecution(ParentLookup)) and
      (not TagUnres.CanAuthorizeBehavioralExecution(ParentLookup)) and
      (not TagDerived.CanAuthorizeBehavioralExecution(nil)) and
      TagDerived.CanAuthorizeBehavioralExecution(ParentLookup) and
      (not TIcsProvenanceTag.Derived('spec-5', 'sha:ddd', 'spec-1', 'sha:wrong').CanAuthorizeBehavioralExecution(ParentLookup)) and
      (Counter.FormatDisclosureLine = '已按规则静默 N=1 | 高敏拦截 H=1 | 累计 T=3') and
      (AdvanceRuleReviewState(rrsActive, rreHumanOverride) = rrsNeedsReview) and
      (AdvanceRuleReviewState(rrsActive, rreFalsePositiveVeto) = rrsStaleCandidate) and
      (AdvanceRuleReviewState(rrsNeedsReview, rreHumanReconfirmed) = rrsActive),
      'Provenance locks AI/Unresolved, verifies Derived parent digest, formats N/H/T and transitions rule review state');

    // W35-14: TIcsOptionalInt64 none vs 0 + Monotonic UTC rollback immunity + cross-domain rejection
    OptNone := TIcsOptionalInt64.None;
    OptZero := TIcsOptionalInt64.Some(0);
    MStart := TIcsMonotonicMark.Create(1000, 'boot-A');
    MEnd := TIcsMonotonicMark.Create(1450, 'boot-A');
    MDomainB := TIcsMonotonicMark.Create(1600, 'boot-B');
    Target := TEhaiTargetIdentity.Create('c', 'o', 's', 1);
    FrameId := TIcsOutputFrameId.Create(Target, TEhaiRevisionStamp.Create(Target, 'r1'), 1);
    RolledUtc := NowUtc.AddSeconds(-3600);
    Ev1 := TIcsEventRecordV1.Create('e1', NowUtc, 10, FrameId, TagHuman,
      TIcsRegretSnapshot.Create(irpPreCommit, OptZero, OptNone));
    Ev2 := TIcsEventRecordV1.Create('e2', RolledUtc, 11, FrameId, TagHuman,
      TIcsRegretSnapshot.Create(irpPostDispatchOutcomeUnknown, OptNone, OptZero));
    Check('W35-14',
      (not OptNone.HasValue) and (not OptNone.IsZero) and OptZero.IsZero and (not OptNone.SameAs(OptZero)) and
      TryComputeRecoveryLatency(MStart, MEnd, LatOk) and LatOk.HasValue and (LatOk.Value = 450) and
      (not TryComputeRecoveryLatency(MStart, MDomainB, LatBad)) and (not LatBad.HasValue) and
      (not TryComputeRecoveryLatency(MEnd, MStart, LatBad)) and
      (Ev1.CompareOrder(Ev2) < 0) and (Ev1.AuditUtc.CompareTo(Ev2.AuditUtc) > 0),
      'OptionalInt64 distinguishes unrecorded vs 0; MonotonicMark ignores UTC rollback and rejects cross-domain');
  end;

  procedure RunIntegrityAndDagTests;
  var
    Root, FullPath, Text, UnitName, Dep, LowerDep: string;
    Raw: TBytes;
    FrozenOk, BomOk, DagOk, ForbiddenOk, LocOk: Boolean;
    I, J, K: Integer;
    UsesList: TArray<string>;
    Adj: TDictionary<string, TList<string>>;
    State: TDictionary<string, Integer>; // 0=unvisited, 1=visiting, 2=done

    function HasCycle(const ANode: string): Boolean;
    var
      Nbr: string;
      NbrList: TList<string>;
    begin
      if State[ANode] = 1 then Exit(True);
      if State[ANode] = 2 then Exit(False);
      State[ANode] := 1;
      if Adj.TryGetValue(ANode, NbrList) then
        for Nbr in NbrList do
          if HasCycle(Nbr) then Exit(True);
      State[ANode] := 2;
      Result := False;
    end;
  begin
    Root := FindRepoRoot;
    if Root = '' then
    begin
      Check('W35-15', False, 'Could not locate repository root containing DeepBaseCore.dpk');
      Check('W35-16', False, 'Could not locate repository root containing DeepBaseCore.dpk');
      Exit;
    end;

    // W35-15: 3 frozen units have zero reverse references to any W3.5 narrow unit
    FrozenOk := True;
    for I := Low(FROZEN_UNITS) to High(FROZEN_UNITS) do
    begin
      FullPath := TPath.Combine(Root, FROZEN_UNITS[I]);
      if not TFile.Exists(FullPath) then
      begin
        FrozenOk := False;
        Continue;
      end;
      Text := TFile.ReadAllText(FullPath, TEncoding.UTF8);
      for J := Low(W35_UNITS) to High(W35_UNITS) do
        if Pos(LowerCase(W35_UNITS[J]), LowerCase(Text)) > 0 then
          FrozenOk := False;
    end;
    Check('W35-15', FrozenOk,
      'Frozen units (EHAI.Types, ICS.Contracts, HB.Reconcile) contain zero reverse references to W3.5 units');

    // W35-16: UTF-8 BOM + acyclic DAG + <=380 LOC + zero VCL/FMX/FireDAC
    BomOk := True;
    DagOk := True;
    ForbiddenOk := True;
    LocOk := True;
    Adj := TObjectDictionary<string, TList<string>>.Create([doOwnsValues]);
    State := TDictionary<string, Integer>.Create;
    try
      for I := Low(W35_UNITS) to High(W35_UNITS) do
      begin
        UnitName := W35_UNITS[I];
        Adj.Add(LowerCase(UnitName), TList<string>.Create);
        State.Add(LowerCase(UnitName), 0);
        FullPath := TPath.Combine(Root, 'Core\' + UnitName + '.pas');
        Raw := TFile.ReadAllBytes(FullPath);
        if (Length(Raw) < 3) or (Raw[0] <> $EF) or (Raw[1] <> $BB) or (Raw[2] <> $BF) then
          BomOk := False;
        Text := TEncoding.UTF8.GetString(Raw, 3, Length(Raw) - 3);
        if Length(Text.TrimRight([#13, #10]).Split([#10])) > 380 then
          LocOk := False;
        UsesList := ExtractUsesUnits(Text);
        for K := 0 to High(UsesList) do
        begin
          Dep := UsesList[K];
          LowerDep := LowerCase(Dep);
          if LowerDep.StartsWith('vcl.') or LowerDep.StartsWith('fmx.') or
             LowerDep.StartsWith('firedac.') or
             ((LowerDep = 'winapi.windows') and (not SameText(UnitName, 'DeepBase.ICS.DispatchAuth'))) then
            ForbiddenOk := False;
          for J := Low(W35_UNITS) to High(W35_UNITS) do
            if SameText(Dep, W35_UNITS[J]) then
              Adj[LowerCase(UnitName)].Add(LowerCase(W35_UNITS[J]));
        end;
      end;
      for I := Low(W35_UNITS) to High(W35_UNITS) do
        if HasCycle(LowerCase(W35_UNITS[I])) then
          DagOk := False;
    finally
      State.Free;
      Adj.Free;
    end;
    Check('W35-16', BomOk and DagOk and ForbiddenOk and LocOk,
      Format('6 new units hygiene: BOM=%s AcyclicDAG=%s PureRTL=%s LOC<=380=%s',
        [BoolToStr(BomOk, True), BoolToStr(DagOk, True),
         BoolToStr(ForbiddenOk, True), BoolToStr(LocOk, True)]));
  end;

begin
  ATotal := 0;
  AFailed := 0;
  AFailureReport := '';
  FailureList := TList<string>.Create;
  try
    RunOutputFrameTests;
    RunProtectionAndDependencyTests;
    RunDispatchAuthTests;
    RunProvenanceAndEventRecordTests;
    RunIntegrityAndDagTests;
    AFailureReport := string.Join(sLineBreak, FailureList.ToArray);
    Result := (ATotal > 0) and (AFailed = 0);
  finally
    FailureList.Free;
  end;
end;

end.
