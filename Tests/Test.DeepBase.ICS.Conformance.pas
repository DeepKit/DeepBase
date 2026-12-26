{ ============================================================================
  Test.DeepBase.ICS.Conformance - Pure RTL Conformance Suite (RT01..RT24, RT-Z01..Z07)

  Version: 1.0 (DEEPBASE-ICS-HB-V1, Delphi 13.1 Win64)
  Description: Zero-VCL, zero-FMX, zero-DB verification suite shared by:
               1) Pure console CLI runner Tests/Test.DeepBase.ICS.Conformance.dpr
               2) Hyper-V DUnitX suite Tests/Test.DeepBase.VCL.HB.IcsWidgets.pas
  ============================================================================ }

unit Test.DeepBase.ICS.Conformance;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Types,
  System.Classes,
  System.IOUtils,
  System.DateUtils,
  System.Generics.Collections,
  DeepBase.EHAI.Types,
  DeepBase.Gate.Verdict,
  DeepBase.ICS.Dependency,
  DeepBase.ICS.Provenance,
  DeepBase.ICS.Protection,
  DeepBase.HB.Semantics.Types,
  DeepBase.HB.DiffBasket.Types,
  DeepBase.HB.MorphShell.Types,
  DeepBase.HB.Choice.Types,
  DeepBase.HB.DataState.Types,
  DeepBase.HB.Gate.Types,
  DeepBase.HB.Selection.Types,
  DeepBase.HB.CommandPalette.Types,
  DeepBase.HB.Command.Router,
  DeepBase.HB.GuidedFlow.Types,
  DeepBase.HB.StatusStrip.Types,
  DeepBase.HB.Reconcile,
  DeepBase.ICS.Contracts,
  DeepBase.ICS.Baton;

type
  TIcsLogLineProc = reference to procedure(const ALine: string);

function RunAllIcsConformanceChecks(out ATotal, AFailed: Integer;
  out AFailureReport: string;
  const ALogProc: TIcsLogLineProc = nil): Boolean;

implementation

type
  TFailStopProvider = class(TInterfacedObject, IHbCommandProvider)
  private
    FName: string;
    FOutcome: THbCommandRouteOutcome;
    FRaiseError: Boolean;
  public
    CallCount: Integer;
    constructor Create(const AName: string; AOutcome: THbCommandRouteOutcome;
      ARaiseError: Boolean = False);
    function GetProviderName: string;
    function QueryCommands(const AKeyword: string): TArray<THbCommandItem>;
    function TryExecuteCommand(const ACommandID, APayload: string;
      out AReceipt: THbCommandReceipt): Boolean;
  end;

{ TFailStopProvider }

constructor TFailStopProvider.Create(const AName: string;
  AOutcome: THbCommandRouteOutcome; ARaiseError: Boolean);
begin
  inherited Create;
  FName := AName;
  FOutcome := AOutcome;
  FRaiseError := ARaiseError;
  CallCount := 0;
end;

function TFailStopProvider.GetProviderName: string;
begin
  Result := FName;
end;

function TFailStopProvider.QueryCommands(const AKeyword: string): TArray<THbCommandItem>;
begin
  SetLength(Result, 0);
end;

function TFailStopProvider.TryExecuteCommand(const ACommandID, APayload: string;
  out AReceipt: THbCommandReceipt): Boolean;
begin
  Inc(CallCount);
  if FRaiseError then
    raise Exception.Create('Simulated provider transport fault');
  if FOutcome = croExecuted then
  begin
    AReceipt := THbCommandReceipt.Ok(ACommandID, eesReversibleCommit, 'ok-by-' + FName);
    Result := True;
  end
  else
  begin
    AReceipt := THbCommandReceipt.Rejected(ACommandID, FOutcome, 'rejected-by-' + FName);
    Result := False;
  end;
end;

function RunAllIcsConformanceChecks(out ATotal, AFailed: Integer;
  out AFailureReport: string; const ALogProc: TIcsLogLineProc): Boolean;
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

  procedure VerifyReconcileSuite;
  var
    GuardIntf: IHbReconcileGuard<string>; LeaseA, LeaseB: IHbLockLease;
    Verdict: THbReconcileVerdict; Frame: THbStampedFrame<string>;
    Frames, DummyFrames: TArray<THbStampedFrame<string>>;
    Anchor: THbPrimaryAnchorLock; Delta: TRect;
  begin
    // RT01 & RT02 & RT-Z03b & RT04 & RT05 & RT06 & RT-Z01a & RT-Z01b & RT-Z02 & RT-Z03a
    GuardIntf := THbReconcileGuard<string>.Create(600);

    // RT-Z01b: Fresh guard has no active locks; non-composing state executes immediately
    Verdict := GuardIntf.SubmitFrame(hrcLiveObservation,
      THbReconcileWatermark.Create(1, 1), 'live-r1', 100);
    Check('RT-Z01b',
      (Verdict = hrvAppliedImmediate) and
      (GuardIntf.ActiveLockFlags(100) = []) and
      GuardIntf.TryGetCommitted(hrcLiveObservation, Frame) and
      (Frame.Payload = 'live-r1'),
      'Idle guard commits live frame immediately with no false IME lock');

    // RT01 & RT-Z01a: Multi-source leases; focus loss on editorA leaves editorB intact
    LeaseA := GuardIntf.AcquireLock('editorA', hlfImeComposing);
    LeaseB := GuardIntf.AcquireLock('editorB', hlfImeComposing);
    Verdict := GuardIntf.SubmitFrame(hrcLiveObservation,
      THbReconcileWatermark.Create(2, 1), 'live-r2', 200);
    Check('RT01',
      (Verdict = hrvDeferredBuffered) and
      (hlfImeComposing in GuardIntf.ActiveLockFlags(200)) and
      GuardIntf.TryGetCommitted(hrcLiveObservation, Frame) and
      (Frame.Payload = 'live-r1'),
      'Active IME lock defers live observation commit without touching visible r1');

    GuardIntf.ReleaseSourceLocks('editorA');
    Check('RT-Z01a-Part1',
      (hlfImeComposing in GuardIntf.ActiveLockFlags(210)) and
      (not LeaseA.IsActive) and LeaseB.IsActive,
      'Releasing editorA on focus loss keeps editorB active lease intact');

    LeaseB.ReleaseLease;
    Check('RT-Z01a-Part2',
      (GuardIntf.ActiveLockFlags(220) = []) and GuardIntf.CanFlush(220),
      'Releasing final active source lease unlocks pending flush');

    // RT02 & RT-Z03b: Exploratory preview isolated from live channel
    Verdict := GuardIntf.SubmitFrame(hrcExploratoryPreview,
      THbReconcileWatermark.Create(2, 1), 'preview-r2', 225);
    Check('RT02_RT-Z03b',
      (Verdict = hrvAppliedImmediate) and
      GuardIntf.TryGetCommitted(hrcExploratoryPreview, Frame) and
      (Frame.Payload = 'preview-r2') and
      GuardIntf.TryGetCommitted(hrcLiveObservation, Frame) and
      (Frame.Payload = 'live-r1') and
      GuardIntf.TryGetPending(hrcLiveObservation, Frame) and
      (Frame.Payload = 'live-r2'),
      'Exploratory preview commits to preview channel without mutating live observation');

    // RT04 & RT05: Flush pending r2 cleanly
    Check('RT05-Begin',
      GuardIntf.TryBeginFlush(230, Frames) and (Length(Frames) = 1) and
      GuardIntf.IsFlushInFlight and
      (not GuardIntf.TryBeginFlush(230, DummyFrames)),
      'Single-in-flight flush blocks concurrent BeginFlush');
    GuardIntf.CommitFlush(Frames);
    Check('RT05-Commit',
      (not GuardIntf.IsFlushInFlight) and
      GuardIntf.TryGetCommitted(hrcLiveObservation, Frame) and
      (Frame.Payload = 'live-r2'),
      'CommitFlush advances live channel to r2');

    // RT03 & RT-Z03a: Dispatched Attempt 2 rejects late error from Attempt 1
    GuardIntf.NotifyDispatchedAttempt(10, 2);
    Verdict := GuardIntf.SubmitFrame(hrcLiveObservation,
      THbReconcileWatermark.Create(10, 1), 'late-err-attempt1', 300, True, 'ERR_TIMEOUT');
    Check('RT03_RT-Z03a',
      (Verdict = hrvDroppedStaleWatermark) and
      GuardIntf.TryGetCommitted(hrcLiveObservation, Frame) and
      (not Frame.IsErrorFrame) and (Frame.Payload = 'live-r2'),
      'Late async failure from (Rev=10, Attempt=1) after Attempt 2 is silently dropped');

    // RT04: Coalescing multiple updates under lock keeps only latest revision
    LeaseA := GuardIntf.AcquireLock('scroll', hlfScrollDragging);
    GuardIntf.SubmitFrame(hrcLiveObservation, THbReconcileWatermark.Create(11, 1), 'live-r11', 310);
    GuardIntf.SubmitFrame(hrcLiveObservation, THbReconcileWatermark.Create(12, 1), 'live-r12', 320);
    GuardIntf.SubmitFrame(hrcLiveObservation, THbReconcileWatermark.Create(13, 1), 'live-r13', 330);
    Check('RT04',
      GuardIntf.TryGetPending(hrcLiveObservation, Frame) and (Frame.Payload = 'live-r13'),
      'Multiple deferred updates coalesce latest-wins to r13');
    LeaseA.ReleaseLease;
    if GuardIntf.TryBeginFlush(340, Frames) then
      GuardIntf.CommitFlush(Frames);

    // RT-Z02: 64-bit unsigned tick wraparound across $FFFFFFFFFFFFFF00 -> $0000000000000040
    GuardIntf.NotifyEditorDirty(UInt64($FFFFFFFFFFFFFF00));
    Check('RT-Z02-WrappedLock',
      hlfEditorDirtyWindow in GuardIntf.ActiveLockFlags(UInt64($0000000000000040)),
      '64-bit wraparound delta (320ms < 600ms) keeps dirty quiet-window lock active');
    Check('RT-Z02-WrappedUnlock',
      not (hlfEditorDirtyWindow in GuardIntf.ActiveLockFlags(UInt64($0000000000000200))),
      '64-bit wraparound delta (768ms >= 600ms) releases dirty quiet-window lock');

    // RT06: Dispose safety
    GuardIntf.Dispose;
    Verdict := GuardIntf.SubmitFrame(hrcLiveObservation,
      THbReconcileWatermark.Create(99, 1), 'after-dispose', 999);
    Check('RT06',
      GuardIntf.IsDisposed and (Verdict = hrvRejectedDisposed),
      'Disposed reconcile guard safely rejects late worker callback');

    // RT08: Primary action anchor zero-shift lock
    Anchor := THbPrimaryAnchorLock.Create;
    try
      Anchor.LockSlot('cta.primary', Rect(100, 40, 260, 76));
      Check('RT08-ZeroShift',
        Anchor.VerifyZeroShift('cta.primary', Rect(100, 40, 260, 76), Delta) and
        (Delta.Left = 0) and (Delta.Top = 0) and (Delta.Right = 0) and (Delta.Bottom = 0),
        'Primary CTA anchor BoundsRect remains (0,0,0,0) delta under sibling cue');
      Check('RT08-DetectShift',
        (not Anchor.VerifyZeroShift('cta.primary', Rect(102, 40, 262, 76), Delta)) and
        (Delta.Left = 2),
        'Primary CTA anchor lock detects horizontal shift +2px');
    finally
      Anchor.Free;
    end;
  end;

  procedure VerifyEhaiAndIcsContracts;
  var
    B1, B2, BTargetSwitch: TEhaiContextBinding;
    UtcNow, UtcPast, UtcFuture: TEhaiUtc;
    BasisWild, BasisActive, BasisExpired: TEhaiAuthorityBasis;
    Space: TEhaiCandidateSpace; ChoiceItem: THbChoiceItem;
    ChoiceAct: THbChoiceAction; EhaiAct, RejectAct: TEhaiInteractionAction;
    Preview: TIcsPreviewEnvFrame; RejectReason, Err: string;
    Anchor: TIcsResumeAnchor; Guard: TIcsPresentationGuard;
    ObservedActive, Raised: Boolean; ObserverCalls, SubId: Integer;
    Shield: TIcsFlowShieldAccumulator; Journal: TIcsMemoryBufferJournal;
    JournalIntf: IIcsBufferJournal; Outbox: TIcsOutboxBufferStateMachine;
    Popped: TArray<TIcsBufferedItem>; Ledger: TIcsBatchOutcomeLedger;
    Finding: THbFinding; Stats: THbGateSummaryStats; DS, BadDS: THbDataState;
  begin
    UtcNow := TEhaiUtc.FromUnixMs(1766040000000);
    UtcPast := UtcNow.AddSeconds(-3600);
    UtcFuture := UtcNow.AddSeconds(3600);

    // RT07: Split TEhaiTargetIdentity vs TEhaiRevisionStamp
    B1 := TEhaiContextBinding.CreateVersioned('ctx-1', 'Draft', 'S1',
      'obj:msg-1', 'scope-A', 'user', 'r5', 1, UtcNow);
    B2 := TEhaiContextBinding.CreateVersioned('ctx-1', 'Draft renamed', 'S2',
      'obj:msg-1', 'scope-A', 'user', 'r6', 1, UtcFuture);
    BTargetSwitch := TEhaiContextBinding.CreateVersioned('ctx-1', 'Draft', 'S1',
      'obj:msg-2', 'scope-A', 'user', 'r5', 1, UtcNow);

    Check('RT07',
      (not EhaiCheckTargetSwitch(B1, B2)) and
      EhaiCheckContextDrift(B1, B2) and
      EhaiCheckTargetSwitch(B1, BTargetSwitch) and
      (not EhaiIsCandidateRejectStillApplicable(B1.RevisionStamp, B2.RevisionStamp)) and
      EhaiIsCandidateRejectStillApplicable(B1.RevisionStamp, B1.RevisionStamp),
      'Revision bump preserves TargetIdentity while invalidating old RevisionStamp & CandidateReject');

    // RT09: PureTool 0-AI clamp & FlowShield
    Check('RT09',
      EhaiIsPureToolMode(uamPureTool) and
      (not EhaiAllowsExternalAI(uamPureTool)) and
      (not EhaiAllowsExternalAI(uamDeterministicAssist)) and
      EhaiAllowsExternalAI(uamFullCoShaping) and
      (EhaiClampPostureForMode(uamPureTool, ipInlineCoShape, False) = ipSilentDirect) and
      (EhaiClampPostureForMode(uamPureTool, ipInlineCoShape, True) = ipMandatoryGateAsk),
      'uamPureTool disables external AI and clamps non-mandatory prompts to SilentDirect');

    // RT10: CandidateSpace SetNoReliableCandidates resets stale items
    Space := TEhaiCandidateSpace.CreateBounded(['Option A', 'Option B'], 1);
    Space.SetNoReliableCandidates('Insufficient factual evidence');
    Check('RT10',
      (Space.Count = 0) and (Space.RecommendedKey = -1) and
      Space.HasNoReliableCandidates,
      'SetNoReliableCandidates clears stale options and RecommendedKey');

    // RT11 & RT-Z04a: THbFinding mandatory id, Fail-Closed waiver, blind spot headline
    Raised := False;
    try
      Finding := THbFinding.Create('', 'R01', seWarning, 'T', 'R');
    except
      on EArgumentException do Raised := True;
    end;
    Finding := THbFinding.Create('f-01', 'R01', seWarning, 'Warn title', 'Reason',
      'Fix hint', 'claim:c1', hwpForbidden);
    Stats := Default(THbGateSummaryStats);
    Stats.DataState := THbDataState.CreateHasData(THbQualifiedCount.Exact(1), 'gate');
    Stats.TotalCount := 1;
    Stats.WarningCount := 1;
    Stats.UnverifiedBlindSpotCount := 2;
    Check('RT11_RT-Z04a',
      Raised and (not Finding.CanWaive) and (not Stats.IsAllPassed) and
      Stats.HasBlockingErrors and (Pos('未检盲区 2', Stats.BuildHonestHeadline) > 0),
      'Empty FindingId throws; hwpForbidden blocks waiver; blind spots stay blocking');

    // RT12: RequestLifecycle & VerifiedEmpty guard
    DS := THbDataState.CreateCancelled('source:wx', THbQualifiedCount.Exact(5), 'user cancel');
    Raised := False;
    try
      BadDS := THbDataState.CreateVerifiedEmpty('source:wx', 'SQL COUNT=0').WithLifecycle(hrlCancelled);
    except
      on EHbInvalidDataStateException do Raised := True;
    end;
    Check('RT12',
      (DS.Lifecycle = hrlCancelled) and DS.IsStale and Raised and
      (BadDS.Kind <> dskHasData),
      'Cancelled state preserves stale count and rejects VerifiedEmpty impersonation');

    // RT13 & RT14: Preview staging dry-run cannot mutate truth until explicit human commit
    Preview := TIcsPreviewEnvFrame.CreateExploratory(B1, 'Rename batch preview',
      '2 items staged', 'Undo available within 30s', 'stage-1');
    Check('RT13-Initial',
      (Preview.Stage = eesExploratory) and (not Preview.CanMutateCanonicalTruth),
      'New exploratory preview starts non-committing');

    RejectAct := TEhaiInteractionAction.CreateCandidate(1, 'Auto AI commit',
      eipAuthorize, B1, 0, esAI);
    Check('RT13-RejectAI',
      (not Preview.TryCommitByHuman(RejectAct, RejectReason)) and
      (not Preview.CanMutateCanonicalTruth),
      'AI source action rejected from committing exploratory preview');

    RejectAct := TEhaiInteractionAction.CreateCandidate(1, 'Stale human commit',
      eipAuthorize, B2, 0, esHuman);
    Check('RT14-RejectDrift',
      (not Preview.TryCommitByHuman(RejectAct, RejectReason)) and
      (not Preview.CanMutateCanonicalTruth),
      'Drifted revision human commit rejected');

    EhaiAct := TEhaiInteractionAction.CreateCandidate(1, 'Confirm apply',
      eipAuthorize, B1, 0, esHuman);
    Check('RT14-CommitHuman',
      Preview.TryCommitByHuman(EhaiAct, RejectReason) and
      Preview.CanMutateCanonicalTruth and
      (Preview.Stage = eesReversibleCommit),
      'Matching revision explicit human authorize promotes preview cleanly');

    Preview.DiscardPreview;
    Check('RT14-Discard',
      Preview.Discarded and (not Preview.CanMutateCanonicalTruth),
      'DiscardPreview revokes canonical mutation capability');

    // RT15 & RT-Z04b: Live Presentation Guard triggers immediate redaction callback
    Anchor := TIcsResumeAnchor.Create('anc-1', 'Customer ZhangSan', 'Step 2 draft',
      'Phone 13800138000 / Deal ¥99,000', iasConfidentialPii, UtcNow);
    Guard := TIcsPresentationGuard.Create(False);
    try
      ObservedActive := False;
      ObserverCalls := 0;
      SubId := Guard.Subscribe(
        procedure(AActive: Boolean)
        begin
          ObservedActive := AActive;
          Inc(ObserverCalls);
        end);
      Check('RT15-Normal',
        (Pos('13800138000', Anchor.FormatVisibleText(Guard.IsPresentationMode)) > 0),
        'Non-presentation mode displays full anchor summary');
      Guard.SetPresentationMode(True);
      Check('RT-Z04b',
        ObservedActive and (ObserverCalls = 1) and
        (Pos('13800138000', Anchor.FormatVisibleText(Guard.IsPresentationMode)) = 0) and
        (Pos('已保护', Anchor.FormatVisibleText(Guard.IsPresentationMode)) > 0),
        'Live presentation toggle synchronously notifies mounted observer and redacts PII');
      Guard.Unsubscribe(SubId);
    finally
      Guard.Free;
    end;

    // RT16: FlowShield silence when zero & neutral PureTool text
    Shield := TIcsFlowShieldAccumulator.Create(uamFullCoShaping);
    Check('RT16-Silent', Shield.BuildNeutralStatusText = '',
      'FlowShield stays silent when zero events occurred');
    Shield.RecordFilteredNoise(3);
    Shield.RecordAutoStagedDraft(1);
    Check('RT16-Factual',
      (Pos('3', Shield.BuildNeutralStatusText) > 0) and
      (Pos('1', Shield.BuildNeutralStatusText) > 0),
      'FlowShield renders factual counters when non-zero');
    Shield.SetAssistanceMode(uamPureTool);
    Shield.RecordAutoStagedDraft(5);
    Check('RT09-FlowShieldClamp',
      (Shield.AutoStagedDraftCount = 0) and
      (Shield.BuildNeutralStatusText = '纯工具直控 · 0 AI'),
      'PureTool mode zeroes AI counters and renders deterministic 0-AI status');

    // RT17, RT18, RT-Z05a, RT-Z05b: Journal-first outbox & 4-state conservation
    Journal := TIcsMemoryBufferJournal.Create;
    JournalIntf := Journal;
    Outbox := TIcsOutboxBufferStateMachine.Create(JournalIntf);
    try
      Journal.SimulateWriteFailure := True;
      Check('RT-Z05a',
        (not Outbox.TryEnqueue('job-fail-io', 'Test', 'scope-a', 1000, 5000, Err)) and
        (Outbox.QueuedCount = 0),
        'Journal write failure refuses in-memory enqueue (Fail-Closed)');

      Journal.SimulateWriteFailure := False;
      Check('RT17-EnqueueAndCancel',
        Outbox.TryEnqueue('job-1', 'Send memo 1', 'scope-a', 1000, 5000, Err) and
        Outbox.TryCancelInBuffer('job-1', 2000, Err) and
        (Outbox.QueuedCount = 0) and
        (Length(Outbox.PopDueForDispatch(99999)) = 0),
        'In-buffer cancellation completes cleanly with zero due dispatch');

      Outbox.TryEnqueue('job-2', 'Send memo 2', 'scope-a', 1000, 500, Err);
      Popped := Outbox.PopDueForDispatch(2000);
      Check('RT17-DuePop', (Length(Popped) = 1) and (Popped[0].ItemId = 'job-2'),
        'Item past deadline pops for dispatch');
      Outbox.MarkDispatchedCommitted('job-2', Err);

      Outbox.TryEnqueue('job-3', 'Send memo 3', 'scope-a', 1000, 500, Err);
      Outbox.MarkFailedDeterministic('job-3', 'SMTP 550 Rejected', Err);

      Outbox.TryEnqueue('job-4', 'Send memo 4', 'scope-a', 1000, 500, Err);
      Outbox.MarkOutcomeUnknown('job-4', 'Socket reset after write', Err);

      Ledger := Outbox.ComputeLedger;
      Check('RT18_RT-Z05b-UnknownForbidsRetry',
        Ledger.IsConserved and
        (Ledger.TotalCount = 4) and
        (Ledger.SucceededCount = 1) and
        (Ledger.CancelledCount = 1) and
        (Ledger.FailedDeterministicCount = 1) and
        (Ledger.OutcomeUnknownCount = 1) and
        (not Ledger.CanBlindRetryAll),
        '4-state ledger conserved (4=1+1+1+1) and OutcomeUnknown blocks blind RetryAll');

      // Also verify case when OutcomeUnknown=0 and FailedDeterministic=1 -> CanRetry allowed
      Outbox.MarkFailedDeterministic('job-4', 'Confirmed non-delivered after reconcile', Err);
      Ledger := Outbox.ComputeLedger;
      Check('RT18-NoUnknownAllowsRetry',
        Ledger.IsConserved and (Ledger.OutcomeUnknownCount = 0) and Ledger.CanBlindRetryAll,
        'Ledger permits retry once unknown item resolves cleanly to deterministic failure');
    finally
      Outbox.Free;
    end;

    // RT20: Fail-Closed AuthorityBasis (wildcard '*' rejected, UTC bounds enforced)
    BasisWild := TEhaiAuthorityBasis.CreateStanding('admin', '*', 'p', 100.0, UtcFuture);
    BasisActive := TEhaiAuthorityBasis.CreateStandingWindow('admin', 'contact_1',
      'p', 100.0, UtcPast, UtcFuture);
    BasisExpired := TEhaiAuthorityBasis.CreateStanding('admin', 'contact_1',
      'p', 100.0, UtcPast);
    Check('RT20',
      (not TEhaiAuthorityBasis.ScopeCoversTarget('*', 'contact_1')) and
      (not TEhaiAuthorityBasis.ScopeCoversTarget('all', 'contact_1')) and
      (not BasisWild.CoversAt('contact_1', 10.0, UtcNow)) and
      BasisActive.CoversAt('contact_1', 50.0, UtcNow) and
      (not BasisExpired.CoversAt('contact_1', 50.0, UtcNow)),
      'AuthorityBasis rejects bare wildcard * and enforces UTC NotBefore..ExpiresAt');

    // RT24: Choice ConsequenceHint & UTC bridge
    ChoiceItem := THbChoiceItem.Create(1, 'Archive locally', 'Safe', True, True,
      42, False, eokNone, esHuman, 'Moves draft to local archive; 0 external calls');
    ChoiceAct := THbChoiceAction.Create(cakCandidate, ChoiceItem.Key, ChoiceItem.Text,
      ChoiceItem.Payload, cisKeyboard);
    ChoiceAct.ConsequenceHint := ChoiceItem.ConsequenceHint;
    EhaiAct := HbChoiceActionToEhai(ChoiceAct, eipJudge, B1, UtcNow);
    Check('RT24',
      (ChoiceItem.ConsequenceHint <> '') and
      EhaiAct.TimestampUtc.SameUtc(UtcNow) and
      (EhaiAct.Key = 1),
      'ChoiceItem ConsequenceHint and explicit TEhaiUtc preserved across bridge');
  end;

  procedure VerifyBatonSecuritySuite;
  var
    Baton, Consumed: TIcsIntentBatonV1; NonceStore: IIcsNonceStore;
    UtcNow, UtcExp: TEhaiUtc; Json, Err, RejectReason, BigStr: string;
  begin
    NonceStore := TIcsMemoryNonceStore.Create;
    UtcNow := TEhaiUtc.FromUnixMs(1766040000000);
    UtcExp := UtcNow.AddSeconds(120);

    Baton := TIcsIntentBatonV1.Create('aswish', 'deeprw', 'nonce-101',
      UtcNow, UtcExp, ibvOpenGateReview, 'claim:c12#anchor3', 'corr-7');
    SetLength(Baton.SourceClaims, 1);
    Baton.SourceClaims[0] := TIcsBatonClaim.Create('summary', 'Clause mismatch');

    Check('RT19-SerializeConsume',
      Baton.ToJson(Json, Err) and
      TIcsIntentBatonV1.TryConsumeFromJson(Json, 'deeprw', UtcNow, NonceStore, Consumed, RejectReason) and
      (Consumed.SourceAnchor = 'claim:c12#anchor3') and
      (Consumed.SuggestedVerb = ibvOpenGateReview) and
      (Length(Consumed.SourceClaims) = 1),
      'Valid ics.baton.v1 roundtrips with read-only anchor and untrusted claims');

    // RT-Z06: Replay rejection
    Check('RT-Z06-Replay',
      (not TIcsIntentBatonV1.TryConsumeFromJson(Json, 'deeprw', UtcNow, NonceStore, Consumed, RejectReason)) and
      (RejectReason = 'NONCE_REPLAYED'),
      'Second consume of same Nonce fails closed with NONCE_REPLAYED');

    // RT-Z06: Forbidden privilege key injection
    Check('RT-Z06-AuthorityKey',
      (not TIcsIntentBatonV1.TryConsumeFromJson(
        '{"schema":"ics.baton.v1","source_app_id":"a","target_app_id":"deeprw",' +
        '"nonce":"n2","issued_at_unix_ms":1766040000000,"expires_at_unix_ms":1766040120000,' +
        '"suggested_verb":"open_gate_review","source_anchor":"claim:c1",' +
        '"authority_basis":{"kind":"standing"}}',
        'deeprw', UtcNow, NonceStore, Consumed, RejectReason)) and
      (Pos('FORBIDDEN_AUTHORITY_KEY', RejectReason) = 1),
      'Baton carrying authority_basis key is hard-rejected');

    // RT-Z06: Unsafe anchors (.exe, shell:, path traversal, UNC)
    Check('RT-Z06-UnsafeAnchor',
      (not TIcsIntentBatonV1.IsSafeReadOnlyAnchor('file:///C:/Windows/System32/cmd.exe', Err)) and
      (not TIcsIntentBatonV1.IsSafeReadOnlyAnchor('shell:calc.exe', Err)) and
      (not TIcsIntentBatonV1.IsSafeReadOnlyAnchor('doc:../../etc/passwd', Err)) and
      (not TIcsIntentBatonV1.IsSafeReadOnlyAnchor('\\server\share\run.bat', Err)),
      'Unsafe file/shell/traversal/UNC anchors blocked');

    // RT-Z06: Oversized >16KB payload
    BigStr := StringOfChar('a', ICS_BATON_MAX_BYTES + 64);
    Check('RT-Z06-Oversize',
      (not TIcsIntentBatonV1.TryConsumeFromJson('{"schema":"ics.baton.v1","pad":"' + BigStr + '"}',
        'deeprw', UtcNow, NonceStore, Consumed, RejectReason)) and
      (RejectReason = 'PAYLOAD_TOO_LARGE'),
      'Baton > 16KB rejected fail-closed');

    // RT-Z06: Expired TTL
    Check('RT-Z06-Expired',
      (not TIcsIntentBatonV1.TryConsumeFromJson(
        '{"schema":"ics.baton.v1","source_app_id":"a","target_app_id":"deeprw",' +
        '"nonce":"n-exp","issued_at_unix_ms":1766040000000,"expires_at_unix_ms":1766040060000,' +
        '"suggested_verb":"inspect_anchor","source_anchor":"msg:100"}',
        'deeprw', UtcNow.AddSeconds(120), NonceStore, Consumed, RejectReason)) and
      (RejectReason = 'BATON_EXPIRED'),
      'Expired baton rejected fail-closed');
  end;

  procedure VerifyShellRouterGuidedSelectionStatus;
  var
    Router: THbCommandRouter;
    ProvDisabled, ProvThrow, ProvOk: TFailStopProvider;
    ProvDisabledIntf, ProvThrowIntf, ProvOkIntf: IHbCommandProvider;
    Receipt: THbCommandReceipt; Store: IHbGuidedSessionStore;
    SessState, LoadedState: THbGuidedSessionState; SelMgr: THbSelectionManager;
    Snap: IHbExecutionScopeSnapshot; SelRec: THbExecutionReceipt;
    StatusItemNormal, StatusItemFeedback: THbStatusStripItem; UtcNow: TEhaiUtc;
  begin
    UtcNow := TEhaiUtc.FromUnixMs(1766040000000);

    // RT21: CommandRouter Fail-Closed stopping on croDisabled / exception (no fallthrough)
    Router := THbCommandRouter.Create(False);
    try
      ProvDisabled := TFailStopProvider.Create('p1', croDisabled, False);
      ProvDisabledIntf := ProvDisabled;
      ProvOk := TFailStopProvider.Create('p2', croExecuted, False);
      ProvOkIntf := ProvOk;
      Router.RegisterProvider(ProvDisabledIntf);
      Router.RegisterProvider(ProvOkIntf);
      Check('RT21-StopOnDisabled',
        (not Router.TryExecuteCommand('cmd.test', '', Receipt)) and
        (Receipt.Outcome = croDisabled) and
        (not Receipt.Accepted) and
        (ProvDisabled.CallCount = 1) and (ProvOk.CallCount = 0),
        'Provider croDisabled stops chain fail-closed without falling through to p2');

      Router.UnregisterProvider(ProvDisabledIntf);
      ProvThrow := TFailStopProvider.Create('p-throw', croExecuted, True);
      ProvThrowIntf := ProvThrow;
      Router.RegisterProvider(ProvThrowIntf);
      // Put throwing provider first
      Router.UnregisterProvider(ProvOkIntf);
      Router.RegisterProvider(ProvOkIntf);
      Check('RT21-StopOnException',
        (not Router.TryExecuteCommand('cmd.test', '', Receipt)) and
        (Receipt.Outcome = croFailed) and
        (not Receipt.Accepted) and
        (ProvOk.CallCount = 0),
        'Throwing provider stops chain with croFailed without silent fallthrough');
    finally
      Router.Free;
    end;

    // RT22: THbGuidedSessionStore isolated in-memory storage when Config=nil
    Store := THbGuidedSessionStore.Create(nil, False);
    SessState := Default(THbGuidedSessionState);
    SessState.SessionKey := 'sess-rt22';
    SessState.FeatureId := 'feat.demo';
    SessState.FlowId := 'flow.demo';
    SessState.CurrentNodeId := 'step_2';
    Store.SaveSession(SessState);
    if Store.SessionExists('sess-rt22') and
       Store.LoadSession('sess-rt22', LoadedState) and
       (LoadedState.CurrentNodeId = 'step_2') then
    begin
      Store.ResetSession('sess-rt22');
      Check('RT22', not Store.SessionExists('sess-rt22'),
        'GuidedSessionStore with Config=nil isolates save/load/reset purely in memory');
    end
    else
      Check('RT22', False, 'GuidedSessionStore failed isolated save/load');

    // RT23: Selection receipt explicit ProcessedCount (never fabricated Count div 2)
    SelMgr := THbSelectionManager.Create('scope-rt23');
    try
      SelMgr.SetChecked(THbScopeKey.Create('scope-rt23', 'ds', 'obj-1'), True);
      SelMgr.SetChecked(THbScopeKey.Create('scope-rt23', 'ds', 'obj-2'), True);
      SelMgr.SetChecked(THbScopeKey.Create('scope-rt23', 'ds', 'obj-3'), True);
      Snap := SelMgr.CreateExecutionSnapshot('batch-rt23', UtcNow);
      SelRec := SelMgr.CreateReceipt(Snap, ersPartialSuccess, '2 of 3 applied', 2, UtcNow, 'undo-23');
      Check('RT23',
        (SelRec.TotalCount = 3) and (SelRec.ProcessedCount = 2) and
        SelRec.TimestampUtc.SameUtc(UtcNow),
        'Selection partial receipt preserves explicit ProcessedCount=2 and TEhaiUtc');
    finally
      SelMgr.Free;
    end;

    // RT-Z07: StatusStrip CreateFeedbackAction requires bound handler
    StatusItemNormal := THbStatusStripItem.Create('st.info', 'Ready', ssLeft, sikText);
    StatusItemFeedback := THbStatusStripItem.CreateFeedbackAction('st.feedback', '问题反馈');
    Check('RT-Z07-Contract',
      (not StatusItemNormal.RequiresBoundHandler) and
      StatusItemFeedback.RequiresBoundHandler,
      'CreateFeedbackAction marks RequiresBoundHandler=True for StatusStrip anti-placebo guard');
  end;

  procedure VerifyW2BoundarySuite;
  var
    TmpDir, JPath, NPath, Err, Json, JsonUnsigned, Rsn: string;
    FJ1, FJ2: TIcsFileBufferJournal; M1, M2, M: TIcsOutboxBufferStateMachine;
    MJ: TIcsMemoryBufferJournal; Popped: TArray<TIcsBufferedItem>;
    Item: TIcsBufferedItem; L: TIcsBatchOutcomeLedger; Th: TThread;
    I, Applied, Rejected: Integer; SigTyping, SigIdle, SigPres: TIcsAttentionSignal;
    Pol: TIcsAttentionPolicy; G: IHbReconcileGuard<string>;
    LockCtrl: IHbReconcileLockController; Lease: IHbLockLease;
    RStaleEpoch, RStaleRev, RConflict, ROk, RDef, RCancel, RecOut: THbRemoteReceipt<string>;
    Recs: TArray<THbRemoteReceipt<string>>; V: THbReceiptVerdict;
    UtcNow, UtcExp: TEhaiUtc; FNS1, FNS2: IIcsNonceStore;
    Baton, Consumed: TIcsIntentBatonV1; Shield: TIcsFlowShieldAccumulator;
  begin
    Shield := TIcsFlowShieldAccumulator.Create(uamPureTool);
    Check('W2-01', (Shield.BuildNeutralStatusText = '纯工具直控 · 0 AI') and
      (not EhaiAllowsExternalAI(uamPureTool)), 'Pure-RTL core invariants compile & run with 0 AI/UI/DB deps');

    MJ := TIcsMemoryBufferJournal.Create;
    M := TIcsOutboxBufferStateMachine.CreateWithJournal(MJ, False);
    try
      M.TryEnqueue('r-disp', 'Dispatch lock', 'scope-a', 1000, 500, Err);
      Popped := M.PopDueForDispatch(2000);
      for I := 0 to 19 do M.TryEnqueue('race-' + IntToStr(I), 'Race', 'scope-a', 1000, 500, Err);
      Th := TThread.CreateAnonymousThread(procedure var K: Integer; E2: string;
        begin for K := 0 to 19 do M.TryCancelInBuffer('race-' + IntToStr(K), 1200, E2); end);
      Th.FreeOnTerminate := False; Th.Start;
      M.PopDueForDispatch(2000); M.PopDueForDispatch(2000);
      Th.WaitFor; Th.Free;
      L := M.ComputeLedger;
      Check('W2-02', (Length(Popped) = 1) and (Popped[0].State = ibisDispatching) and
        (not M.TryCancelInBuffer('r-disp', 1200, Err)) and L.IsConserved and
        (L.QueuedCount = 0) and (L.TotalCount + L.DispatchingCount = 21),
        'Dispatching transition blocks cancel & multi-thread cancel/dispatch preserves conservation');
    finally M.Free; end;

    TmpDir := TPath.Combine(TPath.GetTempPath, 'db_w2_' + FormatDateTime('yyyymmddhhnnsszzz', Now));
    TDirectory.CreateDirectory(TmpDir);
    try
      JPath := TPath.Combine(TmpDir, 'outbox.json'); NPath := TPath.Combine(TmpDir, 'nonces.json');
      FJ1 := TIcsFileBufferJournal.Create(JPath);
      M1 := TIcsOutboxBufferStateMachine.CreateWithJournal(FJ1, True);
      try M1.TryEnqueue('j-crash', 'Crash test', 'scope-a', 1000, 500, Err); Popped := M1.PopDueForDispatch(2000);
      finally M1.Free; end;
      FJ2 := TIcsFileBufferJournal.Create(JPath);
      M2 := TIcsOutboxBufferStateMachine.CreateWithJournal(FJ2, True);
      try
        L := M2.ComputeLedger;
        Check('W2-03', (Length(Popped) = 1) and M2.TryGetItem('j-crash', Item) and
          (Item.State = ibisOutcomeUnknown) and (L.OutcomeUnknownCount = 1) and
          (not L.CanBlindRetryAll) and (Length(M2.PopDueForDispatch(999999)) = 0),
          'File journal crash recovery marks unconfirmed Dispatching -> OutcomeUnknown with 0 auto-retry');
      finally M2.Free; end;

      Pol := TIcsAttentionPolicy.DefaultPolicy;
      SigTyping := TIcsAttentionSignal.Create(True, True, 1000, 1100, False);
      SigIdle := TIcsAttentionSignal.Create(True, False, 1000, 3000, False);
      SigPres := TIcsAttentionSignal.Create(True, False, 1000, 3000, True);
      Check('W2-04', Pol.ShouldDeferNonCriticalPrompt(SigTyping, ipAmbientCue) and
        (not Pol.ShouldDeferNonCriticalPrompt(SigTyping, ipMandatoryGateAsk)) and
        (not Pol.ShouldDeferNonCriticalPrompt(SigIdle, ipAmbientCue)) and
        Pol.ShouldDeferNonCriticalPrompt(SigPres, ipAmbientCue),
        'AttentionSignal defers non-critical prompts during IME/typing/presentation & allows idle/mandatory');

      G := THbReconcileGuard<string>.Create(600);
      G.AdvanceLocalEntityState('e1', 2, 5, 'v5');
      RStaleEpoch := THbRemoteReceipt<string>.Create(THbConcurrencyStamp.Create('e1', 1, 99), hrcLiveObservation, 'old');
      RStaleRev := THbRemoteReceipt<string>.Create(THbConcurrencyStamp.Create('e1', 2, 4), hrcLiveObservation, 'old');
      RConflict := THbRemoteReceipt<string>.Create(THbConcurrencyStamp.Create('e1', 2, 6, 4), hrcLiveObservation, 'c');
      Check('W2-05', (G.SubmitRemoteReceipt(RStaleEpoch, 100) = rvStaleDropped) and
        (G.SubmitRemoteReceipt(RStaleRev, 100) = rvStaleDropped) and
        (G.SubmitRemoteReceipt(RConflict, 100) = rvConflictRejected) and
        G.TryGetEntityCommitted('e1', RecOut) and (RecOut.Payload = 'v5'),
        'Reconcile drops stale Epoch/Revision and rejects ExpectedRevision mismatch');

      ROk := THbRemoteReceipt<string>.Create(THbConcurrencyStamp.Create('e1', 2, 6, 5), hrcLiveObservation, 'v6');
      RDef := THbRemoteReceipt<string>.Create(THbConcurrencyStamp.Create('e1', 2, 7, 6), hrcLiveObservation, 'r7');
      V := G.SubmitRemoteReceipt(ROk, 100);
      Lease := G.AcquireLock('ui', hlfImeComposing);
      Check('W2-06', (V = rvApplied) and G.TryGetEntityCommitted('e1', RecOut) and
        (RecOut.Payload = 'v6') and (G.SubmitRemoteReceipt(RDef, 150) = rvDeferredLocked),
        'Valid ExpectedRevision applies cleanly and IME lock defers newer receipt');

      Lease.ReleaseLease;
      G.TryBeginReceiptFlush(200, Recs);
      G.AdvanceLocalEntityState('e1', 2, 7, 'human-v7');
      G.CommitReceiptFlush(Recs, Applied, Rejected);
      RCancel := THbRemoteReceipt<string>.Create(THbConcurrencyStamp.Create('e1', 2, 8), hrcLiveObservation, '', 210, True);
      Check('W2-07', (Applied = 0) and (Rejected = 1) and
        G.TryGetEntityCommitted('e1', RecOut) and (RecOut.Payload = 'human-v7') and
        (G.SubmitRemoteReceipt(RCancel, 210) = rvCancelled),
        'Flush re-validation rejects superseded receipt and epoch cancel returns rvCancelled');

      UtcNow := TEhaiUtc.FromUnixMs(1766040000000); UtcExp := UtcNow.AddSeconds(120);
      FNS1 := TIcsFileNonceStore.Create(NPath);
      Baton := TIcsIntentBatonV1.Create('aswish', 'deeprw', 'n-w2-ok', UtcNow, UtcExp,
        ibvStageDraft, 'claim:c9', 'c-w2', 'workspace:drafts');
      Baton.ToJson(JsonUnsigned, Err);
      Check('W2-08', Baton.ToSignedJson('k-secret', Json, Err) and
        TIcsIntentBatonV1.TryConsumeVerifiedFromJson(Json, 'deeprw', 'aswish',
          'workspace:drafts', 'k-secret', UtcNow, FNS1, Consumed, Rsn) and
        (Consumed.TargetScope = 'workspace:drafts'),
        'Signed scoped baton validates issuer/receiver/scope/HMAC and persists nonce');

      Check('W2-09',
        (not TIcsIntentBatonV1.TryConsumeVerifiedFromJson(Json, 'deeprw', 'aswish', 'workspace:drafts', 'k-secret', UtcExp.AddSeconds(5), FNS1, Consumed, Rsn)) and (Rsn = 'BATON_EXPIRED') and
        (not TIcsIntentBatonV1.TryConsumeVerifiedFromJson(JsonUnsigned, 'deeprw', 'aswish', 'workspace:drafts', 'k-secret', UtcNow, FNS1, Consumed, Rsn)) and (Rsn = 'MISSING_SIGNATURE') and
        (not TIcsIntentBatonV1.TryConsumeVerifiedFromJson(Json, 'deeprw', 'aswish', 'workspace:drafts', 'k-wrong', UtcNow, FNS1, Consumed, Rsn)) and (Rsn = 'INVALID_SIGNATURE') and
        (not TIcsIntentBatonV1.TryConsumeVerifiedFromJson(StringReplace(Json, 'claim:c9', 'claim:c0', []), 'deeprw', 'aswish', 'workspace:drafts', 'k-secret', UtcNow, FNS1, Consumed, Rsn)) and (Rsn = 'INVALID_SIGNATURE'),
        'Baton rejects expired TTL, missing signature, wrong key, and tampered payload');

      FNS2 := TIcsFileNonceStore.Create(NPath);
      Check('W2-10',
        (not TIcsIntentBatonV1.TryConsumeVerifiedFromJson(Json, 'deeprw', 'other', 'workspace:drafts', 'k-secret', UtcNow, FNS2, Consumed, Rsn)) and (Rsn = 'ISSUER_MISMATCH') and
        (not TIcsIntentBatonV1.TryConsumeVerifiedFromJson(Json, 'other', 'aswish', 'workspace:drafts', 'k-secret', UtcNow, FNS2, Consumed, Rsn)) and (Rsn = 'TARGET_APP_MISMATCH') and
        (not TIcsIntentBatonV1.TryConsumeVerifiedFromJson(Json, 'deeprw', 'aswish', 'workspace:other', 'k-secret', UtcNow, FNS2, Consumed, Rsn)) and (Rsn = 'TARGET_SCOPE_MISMATCH') and
        (not TIcsIntentBatonV1.TryConsumeVerifiedFromJson(Json, 'deeprw', 'aswish', 'workspace:drafts', 'k-secret', UtcNow, FNS2, Consumed, Rsn)) and (Rsn = 'NONCE_REPLAYED'),
        'Baton rejects issuer/receiver/scope mismatch and TIcsFileNonceStore blocks cross-restart replay');

      LockCtrl := G; Lease := LockCtrl.AcquireLock('binder', hlfImeComposing);
      G.SubmitRemoteReceipt(THbRemoteReceipt<string>.Create(THbConcurrencyStamp.Create('e1', 3, 1), hrcLiveObservation, 'b1'), 250);
      Applied := Ord(LockCtrl.CanFlush(260));
      LockCtrl.ReleaseSourceLocks('binder');
      Check('W2-11', (Applied = 0) and (not Lease.IsActive) and LockCtrl.HasAnyPending and LockCtrl.CanFlush(300) and (not LockCtrl.IsDisposed),
        'IHbReconcileLockController RTL contract bound cleanly for VCL widgets & binder');
      Check('W2-12', UtcNow.IsSet and (not G.IsDisposed) and (not TIcsIntentBatonV1.IsSafeTargetScope('*', Rsn)),
        'End-to-end W2 boundary preserves pure RTL isolation & fail-closed wildcard rejection');
    finally
      if TDirectory.Exists(TmpDir) then TDirectory.Delete(TmpDir, True);
    end;
  end;

  procedure VerifySemanticsP0PureRtlSuite;
  var
    LNow: TEhaiUtc;
    LGuard: THbValidityGuard;
    LReq: THbCommitmentRequest;
    LSub: THbCommitmentSubmission;
    LRouter: THbCommandRouter;
    LRec: THbCommandReceipt;
    LItems: TArray<THbCommandItem>;
    LAiRan, LToolRan: Boolean;
    LIdx: Integer;
    LFoundAiDisabled: Boolean;
  begin
    LNow := TEhaiUtc.FromUnixMs(1766600000000);
    LGuard := THbValidityGuard.Create('cli-s1', 4, 'cli-hash', 2, LNow.AddSeconds(30));
    LReq := THbCommitmentRequest.Create('cli.act', 'Commit', 'Summary',
      hrlHigh, hcrNone, LGuard, 'Boundary', 2);
    LSub := Default(THbCommitmentSubmission);
    LSub.UserConfirmed := True;
    LSub.TriggeredByBareHotkey := True;
    LSub.ReasonText := 'valid reason';
    LSub.CurrentSessionId := 'cli-s1';
    LSub.CurrentRevision := 4;
    LSub.CurrentObservableHash := 'cli-hash';
    LSub.MinRequestGen := 2;
    LSub.EvaluatedAtUtc := LNow;
    Check('P0-01', (not Default(TGateVerdict).IsApproved) and
      (not EvaluateCommitmentGate(LReq, LSub).IsApproved),
      'Zero verdict and high-risk bare hotkey fail closed in pure RTL');

    LSub.TriggeredByBareHotkey := False;
    LSub.CurrentObservableHash := 'stale';
    Check('P0-02', not EvaluateCommitmentGate(LReq, LSub).IsApproved,
      'Stale ObservableHash fails closed in EvaluateCommitmentGate');

    LSub.CurrentObservableHash := 'cli-hash';
    Check('P0-03', EvaluateCommitmentGate(LReq, LSub).IsApproved,
      'Valid reason + explicit confirm + fresh ObservableHash approves');

    LAiRan := False;
    LToolRan := False;
    LRouter := THbCommandRouter.Create(False);
    try
      LRouter.RegisterCommand('ai.cmd', 'AI Cmd', 'AI', 'Ctrl+Alt+Z', cpApplication, '',
        nil, procedure begin LAiRan := True; end, True, False, nil, True, harAiAssist);
      LRouter.RegisterCommand('tool.cmd', 'Tool Cmd', 'Tool', 'Ctrl+T', cpApplication, '',
        nil, procedure begin LToolRan := True; end, True, False, nil, False, harStandardTool);
      LRouter.PureToolMode := True;
      LItems := LRouter.QuerySearchableCommands('', '');
      LFoundAiDisabled := False;
      for LIdx := 0 to High(LItems) do
        if LItems[LIdx].CommandID = 'ai.cmd' then
          LFoundAiDisabled := (not LItems[LIdx].Enabled) and
            (LItems[LIdx].DisabledReason = HB_PURE_TOOL_DISABLED_REASON);
      Check('P0-04', LFoundAiDisabled and
        (not LRouter.TryExecuteCommand('ai.cmd', '', LRec)) and
        (LRec.Outcome = croDisabled) and
        LRouter.TryExecuteCommand('tool.cmd', '', LRec) and
        (not LAiRan) and LToolRan,
        'PureToolMode disables and blocks AI commands while keeping tools active');
    finally
      LRouter.Free;
    end;
  end;

  procedure VerifySemanticsP1PureRtlSuite;
  var
    LBasket: THbDiffReviewBasketModel;
    LNow: TEhaiUtc;
    LGuard: THbValidityGuard;
    LPend: THbPendingEditGuard;
    LFlush: THbPendingEditFlushResult;
    LMorph: THbMorphShellModel;
    LFlushedTarget: string;
  begin
    LNow := TEhaiUtc.FromUnixMs(1766600000000);
    LGuard := THbValidityGuard.Create('cli-p1', 1, 'h-p1', 1, LNow.AddSeconds(60));
    LBasket := THbDiffReviewBasketModel.Create;
    try
      LBasket.AddOrUpdateItem(THbDiffBasketItem.Create('p1-prot', 'k', 'Protected',
        'old', 'new', 'r', dbProtectedConfirmed, TIcsProtectionMark.PinnedBaselineHard, LGuard));
      Check('P1-01', (not LBasket.TrySetDisposition('p1-prot', ddAccept, '').IsApproved) and
        LBasket.TrySetDisposition('p1-prot', ddAccept, 'human-ok').IsApproved,
        'DiffBasket requires explicit reason for protected baseline');
    finally
      LBasket.Free;
    end;

    LFlushedTarget := '';
    LPend := THbPendingEditGuard.Create(400, 'cli.edit',
      procedure(const ATargetId, AText: string; AReason: THbPendingEditFlushReason;
        out AAccepted: Boolean)
      begin
        LFlushedTarget := ATargetId + ':' + AText;
        AAccepted := True;
      end);
    try
      LPend.NotifyTextChanged('n1', 'draft', 100);
      LPend.SetImeComposing(True);
      Check('P1-02', (not LPend.TryFlushIfIdle(800, LFlush)) and
        LPend.SwitchTarget('n2', 900, LFlush) and (LFlushedTarget = 'n1:draft'),
        'PendingEditGuard pauses during IME and flushes OriginalTargetId on switch');
    finally
      LPend.Free;
    end;

    LMorph := THbMorphShellModel.Create('cli-shell', nil);
    try
      LMorph.PinTool('t1');
      LMorph.SaveToConfig;
      LMorph.UnpinTool('t1');
      Check('P1-03', LMorph.LoadFromConfig and (Length(LMorph.GetPinnedToolIds) = 1),
        'MorphShellModel works in pure memory without global DB1 when Config=nil');
    finally
      LMorph.Free;
    end;

    LBasket := THbDiffReviewBasketModel.Create;
    try
      LBasket.AddOrUpdateItem(THbDiffBasketItem.Create('p1-malformed', 'k2', 'Malformed',
        'old', 'new', 'r', dbModified, TIcsProtectionMark.Generated, Default(THbValidityGuard)));
      Check('P1-04', (LBasket.ValidateFreshness('cli-p1', 1, 'h-p1', 1, LNow) = 1) and
        (not LBasket.TrySetDisposition('p1-malformed', ddAccept, '').IsApproved),
        'Malformed THbValidityGuard fails closed in ValidateFreshness');
    finally
      LBasket.Free;
    end;

    var LAllowSwitch: Boolean := False;
    var LFinalTarget: string := '';
    LPend := THbPendingEditGuard.Create(400, 'cli.switch',
      procedure(const ATargetId, AText: string; AReason: THbPendingEditFlushReason;
        out AAccepted: Boolean)
      begin
        AAccepted := LAllowSwitch;
        if LAllowSwitch then
          LFinalTarget := ATargetId + ':' + AText;
      end);
    try
      LPend.NotifyTextChanged('n1', 'keep', 100);
      var LRejOk: Boolean := (not LPend.SwitchTarget('n2', 200, LFlush)) and
        (LPend.OriginalTargetId = 'n1') and LPend.HasDirty;
      LAllowSwitch := True;
      var LFlushOk: Boolean := LPend.FlushNow(300, LFlush) and (LFinalTarget = 'n1:keep');
      var LCleanOk: Boolean := LPend.SwitchTarget('n3', 600, LFlush) and
        (not LFlush.Flushed) and (LPend.ReconcileController.ActiveLockFlags(600) = []);
      Check('P1-05', LRejOk and LFlushOk and LCleanOk,
        'SwitchTarget preserves OriginalTargetId on rejected flush and avoids fake dirty lock');
    finally
      LPend.Free;
    end;
  end;

  procedure VerifySemanticsP2PureRtlSuite;
  var
    LNow: TEhaiUtc;
    LFocus: THbFocusAnchor;
    LRef: THbResumeRef;
    LAnchor: TIcsResumeAnchor;
    LProg: THbProgressValue;
  begin
    LNow := TEhaiUtc.FromUnixMs(1766700000000);
    LFocus := THbFocusAnchor.Create('f1', 'panel.editor', True, LNow, 5);
    Check('P2-01',
      (HbDetailLevelToLabel(hdlCompact) = '简洁') and
      (not HbInterruptPolicyAllowsPrompt(hipSilentCue)) and
      HbInterruptPolicyAllowsPrompt(hipSoftBanner) and
      LFocus.ShouldReturnOnEscape and
      (not Default(THbFocusAnchor).IsValid),
      'P2 DetailLevel, InterruptPolicy, and FocusAnchor contracts');

    LRef := THbResumeRef.Create('r2', '项目A', '步骤二', 'tok-9', 'dig-1',
      iasConfidentialPii, LNow);
    LAnchor := LRef.ToResumeAnchor('绝密备注');
    LProg := THbProgressValue.FromRatio(1, 0, '统计');
    Check('P2-02',
      (THbResumeRef.FromResumeAnchor(LAnchor, 'tok-9', 'dig-1').CursorToken = 'tok-9') and
      (Pos('绝密备注', LRef.FormatSummary(True)) = 0) and
      LProg.IsIndeterminate and (LProg.NormalizedPercent = -1) and
      (THbProgressValue.Determinate(150, '完成').NormalizedPercent = 100),
      'P2 ResumeRef interop/redaction and ProgressValue (-1/0..100)');
  end;

begin
  ATotal := 0;
  AFailed := 0;
  AFailureReport := '';
  FailureList := TList<string>.Create;
  try
    VerifyReconcileSuite;
    VerifyEhaiAndIcsContracts;
    VerifyBatonSecuritySuite;
    VerifyShellRouterGuidedSelectionStatus;
    VerifyW2BoundarySuite;
    VerifySemanticsP0PureRtlSuite;
    VerifySemanticsP1PureRtlSuite;
    VerifySemanticsP2PureRtlSuite;
    AFailureReport := string.Join(sLineBreak, FailureList.ToArray);
    Result := (ATotal > 0) and (AFailed = 0);
  finally
    FailureList.Free;
  end;
end;

end.
