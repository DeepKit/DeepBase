unit DeepBase.Browser.ControlledAction;

{ ============================================================================
  DeepBase.Browser.ControlledAction - W6 Controlled Web Action Coordinator

  Description: Fuses DA-004 WebSnapshot/DomEpoch/RefActionEngine with ICS
               TIcsPreviewEnvFrame + TIcsOutboxBufferStateMachine (write-before-
               dispatch journal) + Recovery OutcomeUnknown fence + ProfileLock.
               Strictly enforces zero blind retry on OutcomeUnknown states and
               human reconciliation before resuming blocked automation.
               Zero VCL/FMX/LLM dependencies.
  ============================================================================ }

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  DeepBase.EHAI.Types,
  DeepBase.ICS.Contracts,
  DeepBase.Desktop.Actor.Types,
  DeepBase.Desktop.Actor.WebSnapshot,
  DeepBase.Desktop.Actor.Bridge.Cdp,
  DeepBase.Browser.Types,
  DeepBase.Browser.ProfileLock,
  DeepBase.Browser.WebView2Loader;

type
  TBrowserControlledActionStage = (
    bcasIdle,
    bcasPreviewed,
    bcasCommitted,
    bcasFailedDeterministic,
    bcasBlocked,
    bcasOutcomeUnknown,
    bcasReconciledByHuman
  );

  TBrowserControlledActionPlan = record
    ActionId: string;
    SessionId: TBrowserSessionId;
    TargetRefId: string;
    ActionKind: TWebDomActionKind;
    TextValue: string;
    OptionText: string;
    OptionIndex: Integer;
    CallerRiskHint: TGuiRiskLevel;
    Snapshot: TWebDomCompactSnapshot;
    TargetRef: TWebDomRefEntry;
    PreviewFrame: TIcsPreviewEnvFrame;
    HandoffState: TWebDomHandoffState;
    HasResumeAnchor: Boolean;
    ResumeAnchor: TIcsResumeAnchor;
    ReadyForHumanCommit: Boolean;
    BlockReason: string;
  end;

  TBrowserControlledActionReceipt = record
    ActionId: string;
    Stage: TBrowserControlledActionStage;
    GateVerdict: TGuiGateVerdict;
    DispatchOutcome: TWebDomDispatchOutcome;
    HandoffState: TWebDomHandoffState;
    BlindRetryForbidden: Boolean;
    BeforeEpoch: TWebDomEpoch;
    AfterEpoch: TWebDomEpoch;
    Message: string;
    ReadbackValue: string;
    HasResumeAnchor: Boolean;
    ResumeAnchor: TIcsResumeAnchor;
  end;

  TBrowserControlledActionCoordinator = class
  private
    FSessionId: TBrowserSessionId;
    FProfileDir: string;
    FExecutor: IWebDomSnapshotExecutor;
    FRefEngine: TWebDomRefActionEngine;
    FTrackedLatches: TObject;
    FLatchStoreIntf: IWebDomCommitLatchStore;
    FJournal: IIcsBufferJournal;
    FOutbox: TIcsOutboxBufferStateMachine;
    FRecovery: IBrowserRecovery;
    FLastHandoff: TWebDomHandoffState;
    function BuildResumeAnchorFromSnapshot(const ASnapshot: TWebDomCompactSnapshot;
      const AActionId, ARefId: string; AHandoff: TWebDomHandoffState;
      const ASummary: string): TIcsResumeAnchor;
    function ExecuteCommittedInternal(var APlan: TBrowserControlledActionPlan;
      const AHumanAction: TEhaiInteractionAction;
      AHasGrant: Boolean; const AGrant: TWebDomCommitGrant;
      AHasAuthority: Boolean; const AAuthority: TEhaiAuthorityBasis;
      out AReceipt: TBrowserControlledActionReceipt): Boolean;
    procedure NotifyRecoveryOutcomeUnknown(const AReason: string);
  public
    constructor Create(const ASessionId: TBrowserSessionId;
      const AExecutor: IWebDomSnapshotExecutor;
      const AJournal: IIcsBufferJournal = nil;
      const ARecovery: IBrowserRecovery = nil;
      const AProfileDir: string = '');
    class function CreateFromSession(const ASession: IBrowserSession;
      const AJournal: IIcsBufferJournal = nil;
      const ARecovery: IBrowserRecovery = nil;
      const AProfileDir: string = ''): TBrowserControlledActionCoordinator; static;
    destructor Destroy; override;

    function PreparePreview(const AActionId, ARefId: string;
      AActionKind: TWebDomActionKind; const ATextValue: string = '';
      ACallerRisk: TGuiRiskLevel = grlRead;
      AIncludeOffscreenHint: Boolean = False): TBrowserControlledActionPlan;

    function TryCommit(var APlan: TBrowserControlledActionPlan;
      const AHumanAction: TEhaiInteractionAction;
      out AReceipt: TBrowserControlledActionReceipt): Boolean; overload;
    function TryCommit(var APlan: TBrowserControlledActionPlan;
      const AHumanAction: TEhaiInteractionAction;
      const AGrant: TWebDomCommitGrant;
      const AAuthority: TEhaiAuthorityBasis;
      out AReceipt: TBrowserControlledActionReceipt): Boolean; overload;

    function NotifyProcessCrash(AFailedKind: TWebView2ProcessFailedKind;
      const AReason: string): Integer;
    function ReconcileOutcomeInternal(const AActionId, AActorLabel: string;
      AConfirmedCommitted: Boolean; const AEvidenceNote: string;
      out AError: string): Boolean;
    function AcknowledgeReconciledOutcome(const AActionId, AHumanActor: string;
      AConfirmedCommitted: Boolean; const AEvidenceNote: string;
      out AError: string): Boolean; overload;
    function AcknowledgeReconciledOutcome(const AActionId: string;
      const AHumanAction: TEhaiInteractionAction;
      AConfirmedCommitted: Boolean; const AEvidenceNote: string;
      out AError: string): Boolean; overload;

    function ComputeLedger: TIcsBatchOutcomeLedger;
    function HasUncertainOutcomes: Boolean;
    function CanBlindRetryAll: Boolean;
    function IsProfileSafeToReopen: Boolean;

    property SessionId: TBrowserSessionId read FSessionId;
    property ProfileDir: string read FProfileDir;
    property RefEngine: TWebDomRefActionEngine read FRefEngine;
    property Outbox: TIcsOutboxBufferStateMachine read FOutbox;
    property Journal: IIcsBufferJournal read FJournal;
    property Recovery: IBrowserRecovery read FRecovery;
    property LastHandoff: TWebDomHandoffState read FLastHandoff;
  end;

implementation

uses
  System.SyncObjs,
  System.Generics.Collections;

type
  TTrackedWebDomLatchStore = class(TInterfacedObject, IWebDomCommitLatchStore)
  private
    FInner: IWebDomCommitLatchStore;
    FLock: TCriticalSection;
    FActiveActionId: string;
    FActionDigests: TObjectDictionary<string, TList<string>>;
  public
    constructor Create(const AInner: IWebDomCommitLatchStore);
    destructor Destroy; override;
    procedure BeginAction(const AActionId: string);
    procedure EndAction;
    procedure ReconcileAction(const AActionId: string; AConfirmedCommitted: Boolean);
    function PeekLatchStatus(const ALatchDigestHex: string;
      const ANowUtc: TEhaiUtc): TWebDomLatchStatus;
    function TryAcquireCommitLatch(const ALatchDigestHex: string;
      const ANowUtc: TEhaiUtc; ATtlSec: Integer;
      out AExistingStatus: TWebDomLatchStatus;
      out AIsSaturated: Boolean): Boolean;
    procedure FinalizeCommitLatch(const ALatchDigestHex: string;
      AOutcome: TWebDomDispatchOutcome; const ANowUtc: TEhaiUtc);
    procedure ReleaseAbortedLatch(const ALatchDigestHex: string);
    function EntryCount: Integer;
    function UncertainCount: Integer;
  end;

{ TTrackedWebDomLatchStore }

constructor TTrackedWebDomLatchStore.Create(const AInner: IWebDomCommitLatchStore);
begin
  inherited Create;
  if AInner <> nil then
    FInner := AInner
  else
    FInner := TMemoryWebDomCommitLatchStore.Create;
  FLock := TCriticalSection.Create;
  FActionDigests := TObjectDictionary<string, TList<string>>.Create([doOwnsValues]);
end;

destructor TTrackedWebDomLatchStore.Destroy;
begin
  FreeAndNil(FActionDigests);
  FreeAndNil(FLock);
  FInner := nil;
  inherited Destroy;
end;

procedure TTrackedWebDomLatchStore.BeginAction(const AActionId: string);
begin
  FLock.Enter;
  try
    FActiveActionId := Trim(AActionId);
  finally
    FLock.Leave;
  end;
end;

procedure TTrackedWebDomLatchStore.EndAction;
begin
  FLock.Enter;
  try
    FActiveActionId := '';
  finally
    FLock.Leave;
  end;
end;

procedure TTrackedWebDomLatchStore.ReconcileAction(
  const AActionId: string; AConfirmedCommitted: Boolean);
var
  LKey: string;
  LList: TList<string>;
  LDigests: TArray<string>;
  LDigest: string;
  LNow: TEhaiUtc;
begin
  LKey := Trim(AActionId);
  if LKey = '' then
    Exit;
  LDigests := nil;
  FLock.Enter;
  try
    if FActionDigests.TryGetValue(LKey, LList) then
    begin
      LDigests := LList.ToArray;
      FActionDigests.Remove(LKey);
    end;
  finally
    FLock.Leave;
  end;
  LNow := TEhaiUtc.CaptureSystemUtcNow;
  for LDigest in LDigests do
  begin
    if AConfirmedCommitted then
      FInner.FinalizeCommitLatch(LDigest, wddoDispatchedConfirmed, LNow)
    else
      FInner.ReleaseAbortedLatch(LDigest);
  end;
end;

function TTrackedWebDomLatchStore.PeekLatchStatus(const ALatchDigestHex: string;
  const ANowUtc: TEhaiUtc): TWebDomLatchStatus;
begin
  Result := FInner.PeekLatchStatus(ALatchDigestHex, ANowUtc);
end;

function TTrackedWebDomLatchStore.TryAcquireCommitLatch(
  const ALatchDigestHex: string; const ANowUtc: TEhaiUtc; ATtlSec: Integer;
  out AExistingStatus: TWebDomLatchStatus; out AIsSaturated: Boolean): Boolean;
var
  LList: TList<string>;
begin
  Result := FInner.TryAcquireCommitLatch(ALatchDigestHex, ANowUtc, ATtlSec,
    AExistingStatus, AIsSaturated);
  if not Result then
    Exit;
  FLock.Enter;
  try
    if FActiveActionId <> '' then
    begin
      if not FActionDigests.TryGetValue(FActiveActionId, LList) then
      begin
        LList := TList<string>.Create;
        FActionDigests.Add(FActiveActionId, LList);
      end;
      LList.Add(ALatchDigestHex);
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TTrackedWebDomLatchStore.FinalizeCommitLatch(
  const ALatchDigestHex: string; AOutcome: TWebDomDispatchOutcome;
  const ANowUtc: TEhaiUtc);
begin
  FInner.FinalizeCommitLatch(ALatchDigestHex, AOutcome, ANowUtc);
end;

procedure TTrackedWebDomLatchStore.ReleaseAbortedLatch(
  const ALatchDigestHex: string);
begin
  FInner.ReleaseAbortedLatch(ALatchDigestHex);
end;

function TTrackedWebDomLatchStore.EntryCount: Integer;
begin
  Result := FInner.EntryCount;
end;

function TTrackedWebDomLatchStore.UncertainCount: Integer;
begin
  Result := FInner.UncertainCount;
end;

{ TBrowserControlledActionCoordinator }

constructor TBrowserControlledActionCoordinator.Create(
  const ASessionId: TBrowserSessionId;
  const AExecutor: IWebDomSnapshotExecutor;
  const AJournal: IIcsBufferJournal;
  const ARecovery: IBrowserRecovery;
  const AProfileDir: string);
var
  LSafety: IBrowserRecoverySafety;
  LTracked: TTrackedWebDomLatchStore;
begin
  inherited Create;
  FSessionId := Trim(ASessionId);
  FProfileDir := Trim(AProfileDir);
  FExecutor := AExecutor;
  FRecovery := ARecovery;
  FLastHandoff := wdhsNone;
  LTracked := TTrackedWebDomLatchStore.Create(nil);
  FTrackedLatches := LTracked;
  FLatchStoreIntf := LTracked;
  FRefEngine := TWebDomRefActionEngine.Create(FExecutor, FLatchStoreIntf);
  if AJournal <> nil then
    FJournal := AJournal
  else
    FJournal := TIcsMemoryBufferJournal.Create;
  FOutbox := TIcsOutboxBufferStateMachine.CreateWithJournal(FJournal, True);
  if (FProfileDir <> '') and (FRecovery <> nil) and
     Supports(FRecovery, IBrowserRecoverySafety, LSafety) then
    LSafety.RegisterProfileDir(FSessionId, FProfileDir);
end;

class function TBrowserControlledActionCoordinator.CreateFromSession(
  const ASession: IBrowserSession;
  const AJournal: IIcsBufferJournal;
  const ARecovery: IBrowserRecovery;
  const AProfileDir: string): TBrowserControlledActionCoordinator;
var
  LExecutor: IWebDomSnapshotExecutor;
  LSessId: TBrowserSessionId;
begin
  if ASession = nil then
    raise EBrowserError.Create('Cannot create controlled action coordinator without session');
  LSessId := ASession.GetSessionId;
  LExecutor := TCdpWebDomExecutor.CreateFromSession(ASession);
  Result := TBrowserControlledActionCoordinator.Create(
    LSessId, LExecutor, AJournal, ARecovery, AProfileDir);
end;

destructor TBrowserControlledActionCoordinator.Destroy;
begin
  FreeAndNil(FOutbox);
  FreeAndNil(FRefEngine);
  FTrackedLatches := nil;
  FLatchStoreIntf := nil;
  FJournal := nil;
  FExecutor := nil;
  FRecovery := nil;
  inherited Destroy;
end;

function TBrowserControlledActionCoordinator.BuildResumeAnchorFromSnapshot(
  const ASnapshot: TWebDomCompactSnapshot; const AActionId, ARefId: string;
  AHandoff: TWebDomHandoffState; const ASummary: string): TIcsResumeAnchor;
var
  LUtc: TEhaiUtc;
  LTarget: string;
begin
  LUtc := ASnapshot.Epoch.CapturedAtUtc;
  if not LUtc.IsSet then
    LUtc := TEhaiUtc.CaptureSystemUtcNow;
  LTarget := Trim(ASnapshot.OriginAndPath);
  if LTarget = '' then
    LTarget := Trim(ASnapshot.WindowTargetId);
  Result := TIcsResumeAnchor.Create(
    FSessionId + ':' + Trim(AActionId),
    LTarget,
    ASummary,
    Format('handoff=%s;ref=%s', [WebDomHandoffStateToStr(AHandoff), Trim(ARefId)]),
    iasWorkspaceInternal,
    LUtc);
end;

procedure TBrowserControlledActionCoordinator.NotifyRecoveryOutcomeUnknown(
  const AReason: string);
var
  LSafety: IBrowserRecoverySafety;
begin
  if (FRecovery <> nil) and Supports(FRecovery, IBrowserRecoverySafety, LSafety) then
    LSafety.MarkOutcomeUnknown(FSessionId, AReason);
end;

function TBrowserControlledActionCoordinator.PreparePreview(
  const AActionId, ARefId: string; AActionKind: TWebDomActionKind;
  const ATextValue: string; ACallerRisk: TGuiRiskLevel;
  AIncludeOffscreenHint: Boolean): TBrowserControlledActionPlan;
var
  LSnap: TWebDomCompactSnapshot;
  LRef: TWebDomRefEntry;
  LBinding: TEhaiContextBinding;
  LStamp: TEhaiRevisionStamp;
  LErr: string;
begin
  Result := Default(TBrowserControlledActionPlan);
  Result.ActionId := Trim(AActionId);
  Result.SessionId := FSessionId;
  Result.TargetRefId := Trim(ARefId);
  Result.ActionKind := AActionKind;
  Result.TextValue := ATextValue;
  Result.CallerRiskHint := ACallerRisk;
  Result.OptionIndex := -1;

  if Result.ActionId = '' then
  begin
    Result.BlockReason := 'EMPTY_ACTION_ID';
    Exit;
  end;
  if FExecutor = nil then
  begin
    Result.BlockReason := 'NO_SNAPSHOT_EXECUTOR';
    Exit;
  end;

  if not FRefEngine.CaptureSnapshot(AIncludeOffscreenHint, LSnap, LErr) then
  begin
    Result.BlockReason := 'SNAPSHOT_FAILED: ' + LErr;
    Exit;
  end;

  Result.Snapshot := LSnap;
  Result.HandoffState := LSnap.HandoffState;
  FLastHandoff := LSnap.HandoffState;

  if LSnap.HandoffState <> wdhsNone then
  begin
    Result.ReadyForHumanCommit := False;
    Result.BlockReason := 'HANDOFF_REQUIRED: ' + WebDomHandoffStateToStr(LSnap.HandoffState);
    Result.HasResumeAnchor := True;
    Result.ResumeAnchor := BuildResumeAnchorFromSnapshot(
      LSnap, Result.ActionId, Result.TargetRefId, LSnap.HandoffState,
      Result.BlockReason);
    Exit;
  end;

  if not LSnap.TryFindRef(Result.TargetRefId, LRef) then
  begin
    Result.ReadyForHumanCommit := False;
    Result.BlockReason := 'TARGET_REF_NOT_FOUND: ' + Result.TargetRefId;
    Exit;
  end;

  Result.TargetRef := LRef;
  LStamp := LSnap.Epoch.ToEhaiRevisionStamp;
  LBinding := TEhaiContextBinding.CreateVersioned(
    'webdom',
    Result.ActionId,
    LSnap.WindowTargetId,
    LRef.RefId,
    LSnap.OriginAndPath,
    'browser.w6',
    LStamp.InputRevision,
    LSnap.Epoch.SessionGen);
  Result.PreviewFrame := TIcsPreviewEnvFrame.CreateExploratory(
    LBinding,
    Format('Browser %s -> %s', [WebDomActionKindToStr(AActionKind), LRef.RefId]),
    Format('origin=%s label=%s', [LSnap.OriginAndPath, LRef.LabelText]),
    'Exploratory dry-run only; no DOM side effect until explicit human commit',
    'ref=' + LRef.RefId);
  Result.ReadyForHumanCommit := True;
end;

function TBrowserControlledActionCoordinator.TryCommit(
  var APlan: TBrowserControlledActionPlan;
  const AHumanAction: TEhaiInteractionAction;
  out AReceipt: TBrowserControlledActionReceipt): Boolean;
var
  LEmptyGrant: TWebDomCommitGrant;
  LEmptyAuth: TEhaiAuthorityBasis;
begin
  LEmptyGrant := Default(TWebDomCommitGrant);
  LEmptyAuth := Default(TEhaiAuthorityBasis);
  Result := ExecuteCommittedInternal(
    APlan, AHumanAction, False, LEmptyGrant, False, LEmptyAuth, AReceipt);
end;

function TBrowserControlledActionCoordinator.TryCommit(
  var APlan: TBrowserControlledActionPlan;
  const AHumanAction: TEhaiInteractionAction;
  const AGrant: TWebDomCommitGrant;
  const AAuthority: TEhaiAuthorityBasis;
  out AReceipt: TBrowserControlledActionReceipt): Boolean;
begin
  Result := ExecuteCommittedInternal(
    APlan, AHumanAction, True, AGrant, True, AAuthority, AReceipt);
end;

function TBrowserControlledActionCoordinator.ExecuteCommittedInternal(
  var APlan: TBrowserControlledActionPlan;
  const AHumanAction: TEhaiInteractionAction;
  AHasGrant: Boolean; const AGrant: TWebDomCommitGrant;
  AHasAuthority: Boolean; const AAuthority: TEhaiAuthorityBasis;
  out AReceipt: TBrowserControlledActionReceipt): Boolean;
var
  LReject: string;
  LErr: string;
  LDue: TArray<TIcsBufferedItem>;
  LReq: TWebDomRefActionRequest;
  LRefReceipt: TWebDomRefActionReceipt;
  LNowTick: UInt64;
  LSafety: IBrowserRecoverySafety;
  LLedger: TIcsBatchOutcomeLedger;
begin
  AReceipt := Default(TBrowserControlledActionReceipt);
  AReceipt.ActionId := APlan.ActionId;
  AReceipt.BeforeEpoch := APlan.Snapshot.Epoch;
  AReceipt.GateVerdict := gvHumanConfirmRequired;
  AReceipt.DispatchOutcome := wddoNotDispatched;
  AReceipt.HandoffState := APlan.HandoffState;

  // Hard gate 1: never blind-retry while any OutcomeUnknown/dispatching entry or recovery fence exists.
  LLedger := FOutbox.ComputeLedger;
  if (LLedger.OutcomeUnknownCount > 0) or (LLedger.DispatchingCount > 0) or
     (FRefEngine.LatchStore.UncertainCount > 0) or
     ((FRecovery <> nil) and Supports(FRecovery, IBrowserRecoverySafety, LSafety) and
      LSafety.HasOutcomeUnknown(FSessionId)) then
  begin
    AReceipt.Stage := bcasOutcomeUnknown;
    AReceipt.GateVerdict := gvCommitUncertain;
    AReceipt.BlindRetryForbidden := True;
    AReceipt.Message := 'OUTCOME_UNKNOWN_BLIND_RETRY_FORBIDDEN';
    Exit(False);
  end;

  // Hard gate 2: preview must be valid and explicitly promoted by esHuman.
  if not APlan.ReadyForHumanCommit then
  begin
    AReceipt.Stage := bcasBlocked;
    AReceipt.Message := APlan.BlockReason;
    AReceipt.HasResumeAnchor := APlan.HasResumeAnchor;
    AReceipt.ResumeAnchor := APlan.ResumeAnchor;
    Exit(False);
  end;

  if not APlan.PreviewFrame.TryCommitByHuman(AHumanAction, LReject) then
  begin
    AReceipt.Stage := bcasBlocked;
    AReceipt.Message := LReject;
    Exit(False);
  end;

  // Hard gate 3: journal write-before-dispatch (fail-closed if journal fails).
  LNowTick := TThread.GetTickCount64;
  if not FOutbox.TryEnqueue(
    APlan.ActionId,
    Format('%s %s', [WebDomActionKindToStr(APlan.ActionKind), APlan.TargetRefId]),
    APlan.Snapshot.OriginAndPath,
    LNowTick,
    0,
    LErr) then
  begin
    AReceipt.Stage := bcasBlocked;
    AReceipt.Message := 'JOURNAL_WRITE_FAILED: ' + LErr;
    Exit(False);
  end;

  LDue := FOutbox.PopDueForDispatch(LNowTick);
  if Length(LDue) = 0 then
  begin
    FOutbox.MarkFailedDeterministic(APlan.ActionId, 'DISPATCH_QUEUE_EMPTY', LErr);
    AReceipt.Stage := bcasFailedDeterministic;
    AReceipt.Message := 'DISPATCH_QUEUE_EMPTY';
    Exit(False);
  end;

  LReq := Default(TWebDomRefActionRequest);
  LReq.ActionId := APlan.ActionId;
  LReq.RefId := APlan.TargetRefId;
  LReq.ActionKind := APlan.ActionKind;
  LReq.TextValue := APlan.TextValue;
  LReq.OptionText := APlan.OptionText;
  LReq.OptionIndex := APlan.OptionIndex;
  LReq.ExpectedEpoch := APlan.Snapshot.Epoch;
  LReq.ExpectedAnchorFingerprint := APlan.TargetRef.AnchorFingerprint;
  LReq.ExpectedFrameDocumentToken := APlan.TargetRef.FrameDocumentToken;
  LReq.CallerRiskHint := APlan.CallerRiskHint;
  LReq.HasGrant := AHasGrant;
  if AHasGrant then
    LReq.Grant := AGrant;
  LReq.HasAuthorityBasis := AHasAuthority;
  if AHasAuthority then
    LReq.AuthorityBasis := AAuthority;

  try
    if FTrackedLatches <> nil then
      TTrackedWebDomLatchStore(FTrackedLatches).BeginAction(APlan.ActionId);
    try
      LRefReceipt := FRefEngine.Execute(LReq);
    finally
      if FTrackedLatches <> nil then
        TTrackedWebDomLatchStore(FTrackedLatches).EndAction;
    end;
  except
    on E: Exception do
    begin
      FOutbox.MarkOutcomeUnknown(APlan.ActionId, 'DISPATCH_EXCEPTION: ' + E.Message, LErr);
      NotifyRecoveryOutcomeUnknown(APlan.ActionId + ': ' + E.Message);
      AReceipt.Stage := bcasOutcomeUnknown;
      AReceipt.DispatchOutcome := wddoDispatchedOutcomeUncertain;
      AReceipt.BlindRetryForbidden := True;
      AReceipt.Message := 'DISPATCH_EXCEPTION_OUTCOME_UNKNOWN: ' + E.Message;
      AReceipt.HasResumeAnchor := True;
      AReceipt.ResumeAnchor := BuildResumeAnchorFromSnapshot(
        APlan.Snapshot, APlan.ActionId, APlan.TargetRefId, wdhsDetectionUncertain,
        AReceipt.Message);
      Exit(False);
    end;
  end;

  AReceipt.GateVerdict := LRefReceipt.Verdict;
  AReceipt.DispatchOutcome := LRefReceipt.DispatchOutcome;
  AReceipt.HandoffState := LRefReceipt.HandoffState;
  AReceipt.AfterEpoch := LRefReceipt.AfterEpoch;
  AReceipt.Message := LRefReceipt.Message;
  AReceipt.ReadbackValue := LRefReceipt.ReadbackValue;
  AReceipt.HasResumeAnchor := LRefReceipt.HasResumeAnchor;
  AReceipt.ResumeAnchor := LRefReceipt.ResumeAnchor;
  FLastHandoff := LRefReceipt.HandoffState;

  case LRefReceipt.DispatchOutcome of
    wddoDispatchedConfirmed:
      if LRefReceipt.Verdict = gvOk then
      begin
        FOutbox.MarkDispatchedCommitted(APlan.ActionId, LErr);
        AReceipt.Stage := bcasCommitted;
        Result := True;
      end
      else
      begin
        FOutbox.MarkOutcomeUnknown(APlan.ActionId,
          'CONFIRMED_DISPATCH_NON_OK: ' + LRefReceipt.Message, LErr);
        NotifyRecoveryOutcomeUnknown(APlan.ActionId + ': ' + LRefReceipt.Message);
        AReceipt.Stage := bcasOutcomeUnknown;
        AReceipt.BlindRetryForbidden := True;
        Result := False;
      end;

    wddoDispatchedOutcomeUncertain:
      begin
        FOutbox.MarkOutcomeUnknown(APlan.ActionId, LRefReceipt.Message, LErr);
        NotifyRecoveryOutcomeUnknown(APlan.ActionId + ': ' + LRefReceipt.Message);
        AReceipt.Stage := bcasOutcomeUnknown;
        AReceipt.BlindRetryForbidden := True;
        if not AReceipt.HasResumeAnchor then
        begin
          AReceipt.HasResumeAnchor := True;
          AReceipt.ResumeAnchor := BuildResumeAnchorFromSnapshot(
            APlan.Snapshot, APlan.ActionId, APlan.TargetRefId,
            LRefReceipt.HandoffState, LRefReceipt.Message);
        end;
        Result := False;
      end;
  else
    begin
      FOutbox.MarkFailedDeterministic(APlan.ActionId, LRefReceipt.Message, LErr);
      if LRefReceipt.Verdict in [gvHumanConfirmRequired, gvHumanHandoffRequired,
         gvCommitGrantInvalid, gvCommitDuplicateBlocked, gvCircuitOpen, gvCommitUncertain] then
        AReceipt.Stage := bcasBlocked
      else
        AReceipt.Stage := bcasFailedDeterministic;
      Result := False;
    end;
  end;
end;

function TBrowserControlledActionCoordinator.NotifyProcessCrash(
  AFailedKind: TWebView2ProcessFailedKind; const AReason: string): Integer;
var
  LErr: string;
  LDetail: string;
begin
  Result := FOutbox.RecoverUnconfirmedAsUnknown(LErr);
  LDetail := Format('%s: %s', [WebView2ProcessFailedKindToStr(AFailedKind), Trim(AReason)]);
  if Result > 0 then
    NotifyRecoveryOutcomeUnknown(LDetail);
  if FRecovery <> nil then
    FRecovery.UpdateHealthStatus(FSessionId, bhsCrashed);
end;

function IsForbiddenAutomationActor(const AActor: string): Boolean;
const
  CPrefixes: array[0..18] of string = (
    'ai', 'bot', 'system', 'auto', 'agent', 'automation', 'esai', 'essystem',
    'llm', 'gpt', 'assistant', 'model', 'claude', 'gemini', 'copilot',
    'script', 'cron', 'worker', 'daemon'
  );
var
  LNorm: string;
  LTok: string;
begin
  LNorm := LowerCase(Trim(AActor));
  for LTok in CPrefixes do
  begin
    if (LNorm = LTok) or
       (Pos(LTok + ':', LNorm) = 1) or
       (Pos(LTok + '-', LNorm) = 1) or
       (Pos(LTok + '_', LNorm) = 1) then
      Exit(True);
  end;
  Result := False;
end;

function TBrowserControlledActionCoordinator.ReconcileOutcomeInternal(
  const AActionId, AActorLabel: string; AConfirmedCommitted: Boolean;
  const AEvidenceNote: string; out AError: string): Boolean;
var
  LItem: TIcsBufferedItem;
  LSafety: IBrowserRecoverySafety;
begin
  AError := '';
  if Trim(AEvidenceNote) = '' then
  begin
    AError := 'EVIDENCE_NOTE_REQUIRED';
    Exit(False);
  end;
  if not FOutbox.TryGetItem(Trim(AActionId), LItem) then
  begin
    AError := 'ACTION_NOT_FOUND';
    Exit(False);
  end;
  if LItem.State <> ibisOutcomeUnknown then
  begin
    AError := 'ACTION_NOT_OUTCOME_UNKNOWN';
    Exit(False);
  end;

  if AConfirmedCommitted then
    Result := FOutbox.MarkDispatchedCommitted(Trim(AActionId), AError)
  else
    Result := FOutbox.MarkFailedDeterministic(Trim(AActionId),
      Format('reconciled_by=%s note=%s', [Trim(AActorLabel), Trim(AEvidenceNote)]),
      AError);

  if Result and (FTrackedLatches <> nil) then
    TTrackedWebDomLatchStore(FTrackedLatches).ReconcileAction(
      Trim(AActionId), AConfirmedCommitted);

  if Result and (FOutbox.ComputeLedger.OutcomeUnknownCount = 0) and
     (FRefEngine.LatchStore.UncertainCount = 0) and
     (FRecovery <> nil) and Supports(FRecovery, IBrowserRecoverySafety, LSafety) then
    LSafety.ClearOutcomeUnknown(FSessionId);
end;

function TBrowserControlledActionCoordinator.AcknowledgeReconciledOutcome(
  const AActionId, AHumanActor: string; AConfirmedCommitted: Boolean;
  const AEvidenceNote: string; out AError: string): Boolean;
begin
  AError := '';
  if Trim(AHumanActor) = '' then
  begin
    AError := 'HUMAN_ACTOR_REQUIRED';
    Exit(False);
  end;
  if IsForbiddenAutomationActor(AHumanActor) then
  begin
    AError := 'ES_HUMAN_PROVENANCE_REQUIRED';
    Exit(False);
  end;
  Result := ReconcileOutcomeInternal(
    AActionId, AHumanActor, AConfirmedCommitted, AEvidenceNote, AError);
end;

function TBrowserControlledActionCoordinator.AcknowledgeReconciledOutcome(
  const AActionId: string; const AHumanAction: TEhaiInteractionAction;
  AConfirmedCommitted: Boolean; const AEvidenceNote: string;
  out AError: string): Boolean;
var
  LActor: string;
begin
  AError := '';
  if AHumanAction.Source <> esHuman then
  begin
    AError := 'ES_HUMAN_PROVENANCE_REQUIRED';
    Exit(False);
  end;
  if AHumanAction.MetaAction <> emaChoose then
  begin
    AError := 'EXPLICIT_HUMAN_CHOOSE_REQUIRED';
    Exit(False);
  end;
  if AHumanAction.Profile in [eipInform, eipProvide] then
  begin
    AError := 'COMMITTING_PROFILE_REQUIRED';
    Exit(False);
  end;
  if (AHumanAction.Key < 1) or (AHumanAction.Key > 7) then
  begin
    AError := 'EXPLICIT_CANDIDATE_KEY_REQUIRED';
    Exit(False);
  end;
  LActor := Trim(AHumanAction.Text);
  if (LActor = '') or IsForbiddenAutomationActor(LActor) then
  begin
    AError := 'ES_HUMAN_PROVENANCE_REQUIRED';
    Exit(False);
  end;
  if not AHumanAction.TimestampUtc.IsSet then
  begin
    AError := 'HUMAN_TIMESTAMP_REQUIRED';
    Exit(False);
  end;
  if (not AHumanAction.Context.IsValid) or
     (not SameText(Trim(AHumanAction.Context.ContextTitle), Trim(AActionId))) then
  begin
    AError := 'ACTION_CONTEXT_MISMATCH';
    Exit(False);
  end;
  Result := ReconcileOutcomeInternal(
    AActionId, LActor, AConfirmedCommitted, AEvidenceNote, AError);
end;

function TBrowserControlledActionCoordinator.ComputeLedger: TIcsBatchOutcomeLedger;
begin
  Result := FOutbox.ComputeLedger;
end;

function TBrowserControlledActionCoordinator.HasUncertainOutcomes: Boolean;
begin
  Result := (FOutbox.ComputeLedger.OutcomeUnknownCount > 0) or
            (FRefEngine.LatchStore.UncertainCount > 0);
end;

function TBrowserControlledActionCoordinator.CanBlindRetryAll: Boolean;
begin
  Result := FOutbox.ComputeLedger.CanBlindRetryAll;
end;

function TBrowserControlledActionCoordinator.IsProfileSafeToReopen: Boolean;
begin
  if FProfileDir = '' then
    Exit(True);
  Result := IsWebViewProfileReleased(FProfileDir);
end;

end.
