{ ============================================================================
  DeepBase.ICS.Contracts - Intent Co-Shaping Minimal Contract State Machines

  Version: 1.0 (DEEPBASE-ICS-HB-V1, Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Pure RTL state machines for the Shared ICS Engine:
               - TIcsPreviewEnvFrame: Exploratory / Staged dry-run barrier
               - TIcsResumeAnchor + TIcsPresentationGuard: Live privacy observer
               - TIcsFlowShieldAccumulator: Deterministic counter & 0-AI clamp
               - TIcsOutboxBufferStateMachine + IIcsBufferJournal: Fail-Closed
                 persistence, zero-side-effect buffer cancel, 4-state conservation
  ============================================================================ }

unit DeepBase.ICS.Contracts;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.Generics.Collections,
  DeepBase.EHAI.Types;

type
  /// <summary>
  /// Sensitivity classification for cross-session resume anchors (RT15 / RT-Z04b).
  /// </summary>
  TIcsAnchorSensitivity = (
    iasPublicNeutral,
    iasWorkspaceInternal,
    iasConfidentialPii
  );

  /// <summary>
  /// Cross-session resume anchor preserving target metadata and presentation redaction.
  /// </summary>
  TIcsResumeAnchor = record
    AnchorId: string;
    TargetLabel: string;
    LastStepSummary: string;
    ConfidentialDetail: string;
    Sensitivity: TIcsAnchorSensitivity;
    SavedAtUtc: TEhaiUtc;
    class function Create(const AAnchorId, ATargetLabel, ALastStepSummary,
      AConfidentialDetail: string; ASensitivity: TIcsAnchorSensitivity;
      const ASavedAtUtc: TEhaiUtc): TIcsResumeAnchor; static;
    function FormatVisibleText(APresentationModeActive: Boolean): string;
    function IsRedactedInPresentationMode: Boolean;
  end;

  TIcsPresentationModeChangedProc = reference to procedure(AActive: Boolean);

  /// <summary>
  /// Live screen-share / presentation privacy guard notifying mounted UI observers
  /// immediately whenever presentation mode toggles on or off (RT-Z04b).
  /// </summary>
  TIcsPresentationGuard = class
  private type
    TObserverItem = record
      Id: Integer;
      Callback: TIcsPresentationModeChangedProc;
    end;
  private
    FLock: TCriticalSection;
    FPresentationMode: Boolean;
    FNextId: Integer;
    FObservers: TList<TObserverItem>;
  public
    constructor Create(AInitialActive: Boolean = False);
    destructor Destroy; override;

    function Subscribe(const ACallback: TIcsPresentationModeChangedProc): Integer;
    procedure Unsubscribe(ASubscriptionId: Integer);
    procedure SetPresentationMode(AActive: Boolean);
    function IsPresentationMode: Boolean;
  end;

  /// <summary>
  /// Non-committing exploratory preview / dry-run envelope preventing canonical
  /// truth mutation prior to explicit human commitment (RT13 / RT14).
  /// </summary>
  TIcsPreviewEnvFrame = record
    ContextBinding: TEhaiContextBinding;
    Stage: TEhaiExecutionStage;
    PreviewTitle: string;
    DiffSummary: string;
    ReversibleHint: string;
    StagedPayloadTag: string;
    IsCommittedToCanonical: Boolean;
    Discarded: Boolean;
    class function CreateExploratory(const AContext: TEhaiContextBinding;
      const APreviewTitle, ADiffSummary, AReversibleHint: string;
      const AStagedPayloadTag: string = ''): TIcsPreviewEnvFrame; static;
    function CanMutateCanonicalTruth: Boolean;
    function TryCommitByHuman(const AAction: TEhaiInteractionAction;
      out ARejectReason: string): Boolean;
    procedure DiscardPreview;
  end;

  /// <summary>
  /// Deterministic flow-shield accumulator (RT09 / RT16).
  /// Silent when zero in assist/co-shaping mode; factual 0-AI banner in PureTool mode.
  /// </summary>
  TIcsFlowShieldAccumulator = record
    AssistanceMode: TUserAssistanceMode;
    FilteredNoiseCount: Integer;
    DeferredLowPriorityCount: Integer;
    AutoStagedDraftCount: Integer;
    class function Create(
      AMode: TUserAssistanceMode = uamFullCoShaping): TIcsFlowShieldAccumulator; static;
    procedure Reset;
    procedure SetAssistanceMode(AMode: TUserAssistanceMode);
    procedure RecordFilteredNoise(ACount: Integer = 1);
    procedure RecordDeferredItem(ACount: Integer = 1);
    procedure RecordAutoStagedDraft(ACount: Integer = 1);
    function TotalProtectedCount: Integer;
    function BuildNeutralStatusText: string;
  end;

  /// <summary>
  /// Pure RTL attention signal states governing non-critical prompt deferral (W2-04).
  /// </summary>
  TIcsAttentionState = (
    iasFocusedActive,
    iasIdleQuiet,
    iasImeComposing,
    iasEditorTyping,
    iasUnfocusedAway
  );

  TIcsAttentionSignal = record
    State: TIcsAttentionState;
    IsWindowFocused: Boolean;
    IsImeComposing: Boolean;
    IdleDurationMs: UInt64;
    LastInputTickMs: UInt64;
    PresentationMode: Boolean;
    class function Create(AIsWindowFocused, AIsImeComposing: Boolean;
      ALastInputTickMs, ANowTickMs: UInt64; APresentationMode: Boolean = False;
      AIdleThresholdMs: UInt64 = 1500): TIcsAttentionSignal; static;
  end;

  TIcsAttentionPolicy = record
    IdleDeferGraceMs: UInt64;
    DeferDuringPresentation: Boolean;
    class function DefaultPolicy: TIcsAttentionPolicy; static;
    function ShouldDeferNonCriticalPrompt(const ASignal: TIcsAttentionSignal;
      APosture: TEhaiInvolvementPosture = ipAmbientCue): Boolean;
  end;

  /// <summary>
  /// Lifecycle states for buffered external actions (RT17 / RT18 / W2-02).
  /// </summary>
  TIcsBufferItemState = (
    ibisQueuedInBuffer,
    ibisDispatching,
    ibisCancelledInBuffer,
    ibisDispatchedCommitted,
    ibisOutcomeUnknown,
    ibisFailedDeterministic
  );

  TIcsBufferItemStates = set of TIcsBufferItemState;

  TIcsBufferedItem = record
    ItemId: string;
    Summary: string;
    TargetScope: string;
    EnqueuedTickMs: UInt64;
    DeadlineTickMs: UInt64;
    State: TIcsBufferItemState;
    ErrorReason: string;
    function RemainingMs(ANowTickMs: UInt64): UInt64;
    function IsWithinCancelWindow(ANowTickMs: UInt64): Boolean;
  end;

  /// <summary>
  /// Mandatory persistent journal backing TIcsOutboxBufferStateMachine (RT-Z05a).
  /// Enqueue is Fail-Closed if TryAppendQueued returns False or throws.
  /// </summary>
  IIcsBufferJournal = interface
    ['{B4D17E23-9A5C-4E18-8C72-3F6A1D9E4B11}']
    function TryAppendQueued(const AItem: TIcsBufferedItem; out AError: string): Boolean;
    function TryUpdateState(const AItemId: string; ANewState: TIcsBufferItemState;
      const AReason: string; out AError: string): Boolean;
    function LoadAll: TArray<TIcsBufferedItem>;
  end;

  /// <summary>
  /// Reference in-memory journal supporting deterministic failure injection and
  /// subclass persistence hooks for testing and disk durability.
  /// </summary>
  TIcsMemoryBufferJournal = class(TInterfacedObject, IIcsBufferJournal)
  protected
    FLock: TCriticalSection;
    FItems: TList<TIcsBufferedItem>;
    FSimulateWriteFailure: Boolean;
    FSimulatedError: string;
    function IndexOfItemLocked(const AItemId: string): Integer;
    function PersistJournalLocked(out AError: string): Boolean; virtual;
  public
    constructor Create;
    destructor Destroy; override;
    function TryAppendQueued(const AItem: TIcsBufferedItem; out AError: string): Boolean;
    function TryUpdateState(const AItemId: string; ANewState: TIcsBufferItemState;
      const AReason: string; out AError: string): Boolean;
    function LoadAll: TArray<TIcsBufferedItem>;
    property SimulateWriteFailure: Boolean read FSimulateWriteFailure write FSimulateWriteFailure;
    property SimulatedError: string read FSimulatedError write FSimulatedError;
  end;

  /// <summary>
  /// Disk-backed durable journal persisting outbox transitions atomically via temp+replace.
  /// </summary>
  TIcsFileBufferJournal = class(TIcsMemoryBufferJournal)
  private
    FFilePath: string;
    procedure LoadFromDiskLocked;
  protected
    function PersistJournalLocked(out AError: string): Boolean; override;
  public
    constructor Create(const AFilePath: string);
    property FilePath: string read FFilePath;
  end;

  /// <summary>
  /// Strictly conserved batch outcome accounting (RT18 / RT-Z05b):
  /// TotalCount = Succeeded + Cancelled + FailedDeterministic + OutcomeUnknown.
  /// Blind "Retry All" is forbidden whenever OutcomeUnknownCount > 0.
  /// </summary>
  TIcsBatchOutcomeLedger = record
    TotalCount: Integer;
    QueuedCount: Integer;
    DispatchingCount: Integer;
    SucceededCount: Integer;
    CancelledCount: Integer;
    FailedDeterministicCount: Integer;
    OutcomeUnknownCount: Integer;
    IsConserved: Boolean;
    CanBlindRetryAll: Boolean;
    function FinishedTotal: Integer;
    function BuildHonestSummary: string;
  end;

  /// <summary>
  /// Journal-backed outbox buffer state machine enforcing write-before-queue,
  /// zero-side-effect buffer cancel, and fail-closed unknown outcome isolation.
  /// </summary>
  TIcsOutboxBufferStateMachine = class
  private
    FLock: TCriticalSection;
    FJournal: IIcsBufferJournal;
    FItems: TDictionary<string, TIcsBufferedItem>;
    FOrder: TList<string>;
    function TryTransitionLocked(const AItemId: string; ANewState: TIcsBufferItemState;
      const AReason: string; out AError: string): Boolean;
    function TryTransitionChecked(const AItemId: string; AAllowedFrom: TIcsBufferItemStates;
      ANewState: TIcsBufferItemState; const AReason: string; out AError: string): Boolean;
  public
    constructor Create(const AJournal: IIcsBufferJournal);
    constructor CreateWithJournal(const AJournal: IIcsBufferJournal;
      AReloadExisting: Boolean = True);
    destructor Destroy; override;

    function TryEnqueue(const AItemId, ASummary, ATargetScope: string;
      ANowTickMs, ABufferWindowMs: UInt64; out AError: string): Boolean;
    function TryCancelInBuffer(const AItemId: string; ANowTickMs: UInt64;
      out AError: string): Boolean;
    function PopDueForDispatch(ANowTickMs: UInt64): TArray<TIcsBufferedItem>;
    function MarkDispatchedCommitted(const AItemId: string; out AError: string): Boolean;
    function MarkFailedDeterministic(const AItemId, AReason: string;
      out AError: string): Boolean;
    function MarkOutcomeUnknown(const AItemId, AReason: string;
      out AError: string): Boolean;
    function RecoverUnconfirmedAsUnknown(out AError: string): Integer;
    function TryGetItem(const AItemId: string; out AItem: TIcsBufferedItem): Boolean;
    function GetQueuedItemsSnapshot: TArray<TIcsBufferedItem>;
    function GetAllItemsSnapshot: TArray<TIcsBufferedItem>;
    function QueuedCount: Integer;
    function ComputeLedger: TIcsBatchOutcomeLedger;
  end;

function IcsBufferItemStateToStr(AState: TIcsBufferItemState): string;
function TryStrToIcsBufferItemState(const AStr: string; out AState: TIcsBufferItemState): Boolean;

implementation

uses
  System.IOUtils,
  System.JSON;

function IcsBufferItemStateToStr(AState: TIcsBufferItemState): string;
begin
  case AState of
    ibisQueuedInBuffer:      Result := 'QueuedInBuffer';
    ibisDispatching:         Result := 'Dispatching';
    ibisCancelledInBuffer:   Result := 'CancelledInBuffer';
    ibisDispatchedCommitted: Result := 'DispatchedCommitted';
    ibisOutcomeUnknown:      Result := 'OutcomeUnknown';
    ibisFailedDeterministic: Result := 'FailedDeterministic';
  else
    Result := 'Unknown';
  end;
end;

function TryStrToIcsBufferItemState(const AStr: string;
  out AState: TIcsBufferItemState): Boolean;
var
  S: string;
begin
  S := Trim(AStr);
  for var St := Low(TIcsBufferItemState) to High(TIcsBufferItemState) do
    if SameText(IcsBufferItemStateToStr(St), S) then
    begin
      AState := St;
      Exit(True);
    end;
  Result := False;
end;

{ TIcsAttentionSignal & TIcsAttentionPolicy }

class function TIcsAttentionSignal.Create(AIsWindowFocused, AIsImeComposing: Boolean;
  ALastInputTickMs, ANowTickMs: UInt64; APresentationMode: Boolean;
  AIdleThresholdMs: UInt64): TIcsAttentionSignal;
begin
  Result := Default(TIcsAttentionSignal);
  Result.IsWindowFocused := AIsWindowFocused;
  Result.IsImeComposing := AIsImeComposing;
  Result.LastInputTickMs := ALastInputTickMs;
  Result.PresentationMode := APresentationMode;
  Result.IdleDurationMs := ANowTickMs - ALastInputTickMs;
  if not AIsWindowFocused then
    Result.State := iasUnfocusedAway
  else if AIsImeComposing then
    Result.State := iasImeComposing
  else if Result.IdleDurationMs < AIdleThresholdMs then
    Result.State := iasEditorTyping
  else
    Result.State := iasIdleQuiet;
end;

class function TIcsAttentionPolicy.DefaultPolicy: TIcsAttentionPolicy;
begin
  Result.IdleDeferGraceMs := 1500;
  Result.DeferDuringPresentation := True;
end;

function TIcsAttentionPolicy.ShouldDeferNonCriticalPrompt(
  const ASignal: TIcsAttentionSignal; APosture: TEhaiInvolvementPosture): Boolean;
begin
  if APosture in [ipMandatoryGateAsk, ipSilentDirect] then
    Exit(False);
  if ASignal.IsImeComposing or (ASignal.State in [iasImeComposing, iasEditorTyping, iasUnfocusedAway]) then
    Exit(True);
  if not ASignal.IsWindowFocused then
    Exit(True);
  if DeferDuringPresentation and ASignal.PresentationMode then
    Exit(True);
  Result := ASignal.IdleDurationMs < IdleDeferGraceMs;
end;

{ TIcsResumeAnchor }

class function TIcsResumeAnchor.Create(const AAnchorId, ATargetLabel,
  ALastStepSummary, AConfidentialDetail: string;
  ASensitivity: TIcsAnchorSensitivity;
  const ASavedAtUtc: TEhaiUtc): TIcsResumeAnchor;
begin
  Result.AnchorId := Trim(AAnchorId);
  Result.TargetLabel := Trim(ATargetLabel);
  Result.LastStepSummary := Trim(ALastStepSummary);
  Result.ConfidentialDetail := AConfidentialDetail;
  Result.Sensitivity := ASensitivity;
  Result.SavedAtUtc := ASavedAtUtc;
end;

function TIcsResumeAnchor.IsRedactedInPresentationMode: Boolean;
begin
  Result := Sensitivity = iasConfidentialPii;
end;

function TIcsResumeAnchor.FormatVisibleText(
  APresentationModeActive: Boolean): string;
begin
  if APresentationModeActive and (Sensitivity = iasConfidentialPii) then
    Exit('已保护的工作锚点（隐私详情已折叠）');

  if APresentationModeActive and (Sensitivity = iasWorkspaceInternal) then
    Exit(TargetLabel);

  if Trim(ConfidentialDetail) <> '' then
    Result := TargetLabel + ' · ' + LastStepSummary + '（' + ConfidentialDetail + '）'
  else if Trim(LastStepSummary) <> '' then
    Result := TargetLabel + ' · ' + LastStepSummary
  else
    Result := TargetLabel;
end;

{ TIcsPresentationGuard }

constructor TIcsPresentationGuard.Create(AInitialActive: Boolean);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FPresentationMode := AInitialActive;
  FNextId := 0;
  FObservers := TList<TObserverItem>.Create;
end;

destructor TIcsPresentationGuard.Destroy;
begin
  FObservers.Free; FLock.Free;
  inherited Destroy;
end;

function TIcsPresentationGuard.Subscribe(
  const ACallback: TIcsPresentationModeChangedProc): Integer;
var
  Item: TObserverItem;
begin
  if not Assigned(ACallback) then
    Exit(0);
  FLock.Enter;
  try
    Inc(FNextId);
    Item.Id := FNextId;
    Item.Callback := ACallback;
    FObservers.Add(Item);
    Result := Item.Id;
  finally
    FLock.Leave;
  end;
end;

procedure TIcsPresentationGuard.Unsubscribe(ASubscriptionId: Integer);
var
  I: Integer;
begin
  if ASubscriptionId <= 0 then
    Exit;
  FLock.Enter;
  try
    for I := FObservers.Count - 1 downto 0 do
      if FObservers[I].Id = ASubscriptionId then
      begin
        FObservers.Delete(I);
        Break;
      end;
  finally
    FLock.Leave;
  end;
end;

procedure TIcsPresentationGuard.SetPresentationMode(AActive: Boolean);
var
  Snapshot: TArray<TIcsPresentationModeChangedProc>;
  I: Integer;
begin
  Snapshot := nil;
  FLock.Enter;
  try
    if FPresentationMode = AActive then
      Exit;
    FPresentationMode := AActive;
    SetLength(Snapshot, FObservers.Count);
    for I := 0 to FObservers.Count - 1 do
      Snapshot[I] := FObservers[I].Callback;
  finally
    FLock.Leave;
  end;

  for I := 0 to High(Snapshot) do
    if Assigned(Snapshot[I]) then
      Snapshot[I](AActive);
end;

function TIcsPresentationGuard.IsPresentationMode: Boolean;
begin
  FLock.Enter;
  try Result := FPresentationMode; finally FLock.Leave; end;
end;

{ TIcsPreviewEnvFrame }

class function TIcsPreviewEnvFrame.CreateExploratory(
  const AContext: TEhaiContextBinding; const APreviewTitle, ADiffSummary,
  AReversibleHint, AStagedPayloadTag: string): TIcsPreviewEnvFrame;
begin
  Result := Default(TIcsPreviewEnvFrame);
  Result.ContextBinding := AContext;
  Result.Stage := eesExploratory;
  Result.PreviewTitle := APreviewTitle;
  Result.DiffSummary := ADiffSummary;
  Result.ReversibleHint := AReversibleHint;
  Result.StagedPayloadTag := AStagedPayloadTag;
  Result.IsCommittedToCanonical := False;
  Result.Discarded := False;
end;

function TIcsPreviewEnvFrame.CanMutateCanonicalTruth: Boolean;
begin
  Result := (not Discarded) and IsCommittedToCanonical and
            (Stage in [eesReversibleCommit, eesIrreversibleBoundary]);
end;

function TIcsPreviewEnvFrame.TryCommitByHuman(
  const AAction: TEhaiInteractionAction; out ARejectReason: string): Boolean;
  function Reject(const Msg: string): Boolean;
  begin
    ARejectReason := Msg;
    Result := False;
  end;
begin
  ARejectReason := '';
  if Discarded then
    Exit(Reject('Preview frame has already been discarded.'));
  if AAction.Source <> esHuman then
    Exit(Reject('Only explicit esHuman actions may promote an exploratory preview.'));
  if AAction.MetaAction <> emaChoose then
    Exit(Reject('Regenerate/Reframe/Exit actions cannot commit a preview.'));
  if EhaiCheckContextDrift(ContextBinding, AAction.Context) then
    Exit(Reject('Context revision drift detected; exploratory preview cannot commit onto stale target.'));
  if AAction.Profile in [eipInform, eipProvide] then
    Exit(Reject('Inform/Provide profiles remain non-committing.'));
  Stage := eesReversibleCommit;
  IsCommittedToCanonical := True;
  Result := True;
end;

procedure TIcsPreviewEnvFrame.DiscardPreview;
begin
  Discarded := True;
  IsCommittedToCanonical := False;
  Stage := eesExploratory;
end;

{ TIcsFlowShieldAccumulator }

class function TIcsFlowShieldAccumulator.Create(
  AMode: TUserAssistanceMode): TIcsFlowShieldAccumulator;
begin
  Result := Default(TIcsFlowShieldAccumulator);
  Result.AssistanceMode := AMode;
end;

procedure TIcsFlowShieldAccumulator.Reset;
begin
  FilteredNoiseCount := 0;
  DeferredLowPriorityCount := 0;
  AutoStagedDraftCount := 0;
end;

procedure TIcsFlowShieldAccumulator.SetAssistanceMode(AMode: TUserAssistanceMode);
begin
  AssistanceMode := AMode;
  if AMode = uamPureTool then
    Reset
  else if AMode = uamDeterministicAssist then
    AutoStagedDraftCount := 0;
end;

procedure TIcsFlowShieldAccumulator.RecordFilteredNoise(ACount: Integer);
begin
  if (AssistanceMode = uamPureTool) or (ACount <= 0) then
    Exit;
  Inc(FilteredNoiseCount, ACount);
end;

procedure TIcsFlowShieldAccumulator.RecordDeferredItem(ACount: Integer);
begin
  if (AssistanceMode = uamPureTool) or (ACount <= 0) then
    Exit;
  Inc(DeferredLowPriorityCount, ACount);
end;

procedure TIcsFlowShieldAccumulator.RecordAutoStagedDraft(ACount: Integer);
begin
  if (AssistanceMode <> uamFullCoShaping) or (ACount <= 0) then
    Exit;
  Inc(AutoStagedDraftCount, ACount);
end;

function TIcsFlowShieldAccumulator.TotalProtectedCount: Integer;
begin
  Result := FilteredNoiseCount + DeferredLowPriorityCount + AutoStagedDraftCount;
end;

function TIcsFlowShieldAccumulator.BuildNeutralStatusText: string;
var
  Parts: TList<string>;
begin
  if AssistanceMode = uamPureTool then
    Exit('纯工具直控 · 0 AI');

  if TotalProtectedCount = 0 then
    Exit('');

  Parts := TList<string>.Create;
  try
    if FilteredNoiseCount > 0 then
      Parts.Add(Format('已静默归档 %d 项低优', [FilteredNoiseCount]));
    if DeferredLowPriorityCount > 0 then
      Parts.Add(Format('延后 %d 项非紧急', [DeferredLowPriorityCount]));
    if AutoStagedDraftCount > 0 then
      Parts.Add(Format('暂存 %d 份草稿', [AutoStagedDraftCount]));
    Result := string.Join(' · ', Parts.ToArray);
  finally
    Parts.Free;
  end;
end;

{ TIcsBufferedItem }

function TIcsBufferedItem.RemainingMs(ANowTickMs: UInt64): UInt64;
var
  WindowSpan, Elapsed: UInt64;
begin
  if State <> ibisQueuedInBuffer then
    Exit(0);
  if DeadlineTickMs <= EnqueuedTickMs then
    Exit(0);
  WindowSpan := DeadlineTickMs - EnqueuedTickMs;
  Elapsed := ANowTickMs - EnqueuedTickMs;
  if Elapsed >= WindowSpan then
    Result := 0
  else
    Result := WindowSpan - Elapsed;
end;

function TIcsBufferedItem.IsWithinCancelWindow(ANowTickMs: UInt64): Boolean;
begin
  Result := (State = ibisQueuedInBuffer) and (RemainingMs(ANowTickMs) > 0);
end;

{ TIcsMemoryBufferJournal }

constructor TIcsMemoryBufferJournal.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FItems := TList<TIcsBufferedItem>.Create;
  FSimulateWriteFailure := False;
  FSimulatedError := 'Simulated journal I/O failure';
end;

destructor TIcsMemoryBufferJournal.Destroy;
begin
  FItems.Free;
  FLock.Free;
  inherited Destroy;
end;

function TIcsMemoryBufferJournal.IndexOfItemLocked(const AItemId: string): Integer;
var
  I: Integer;
begin
  for I := 0 to FItems.Count - 1 do
    if SameText(FItems[I].ItemId, AItemId) then
      Exit(I);
  Result := -1;
end;

function TIcsMemoryBufferJournal.PersistJournalLocked(out AError: string): Boolean;
begin
  AError := '';
  Result := True;
end;

function TIcsMemoryBufferJournal.TryAppendQueued(const AItem: TIcsBufferedItem;
  out AError: string): Boolean;
begin
  AError := '';
  FLock.Enter;
  try
    if FSimulateWriteFailure then
    begin
      if Trim(FSimulatedError) <> '' then AError := FSimulatedError else AError := 'Journal write rejected';
      Exit(False);
    end;
    if Trim(AItem.ItemId) = '' then
      AError := 'Buffered item id cannot be empty'
    else if IndexOfItemLocked(AItem.ItemId) >= 0 then
      AError := 'Duplicate buffered item id: ' + AItem.ItemId
    else
    begin
      FItems.Add(AItem);
      Result := PersistJournalLocked(AError);
      if not Result then
        FItems.Delete(FItems.Count - 1);
      Exit;
    end;
    Result := False;
  finally
    FLock.Leave;
  end;
end;

function TIcsMemoryBufferJournal.TryUpdateState(const AItemId: string;
  ANewState: TIcsBufferItemState; const AReason: string;
  out AError: string): Boolean;
var
  Idx: Integer;
  PrevItem, NextItem: TIcsBufferedItem;
begin
  AError := '';
  FLock.Enter;
  try
    if FSimulateWriteFailure then
    begin
      if Trim(FSimulatedError) <> '' then AError := FSimulatedError else AError := 'Journal update rejected';
      Exit(False);
    end;
    Idx := IndexOfItemLocked(AItemId);
    if Idx < 0 then
    begin
      AError := 'Journal item not found: ' + AItemId;
      Exit(False);
    end;
    PrevItem := FItems[Idx];
    NextItem := PrevItem;
    NextItem.State := ANewState;
    if AReason <> '' then
      NextItem.ErrorReason := AReason;
    FItems[Idx] := NextItem;
    Result := PersistJournalLocked(AError);
    if not Result then
      FItems[Idx] := PrevItem;
  finally
    FLock.Leave;
  end;
end;

function TIcsMemoryBufferJournal.LoadAll: TArray<TIcsBufferedItem>;
begin
  FLock.Enter;
  try Result := FItems.ToArray; finally FLock.Leave; end;
end;

{ TIcsFileBufferJournal }

constructor TIcsFileBufferJournal.Create(const AFilePath: string);
var
  DirPath: string;
begin
  inherited Create;
  FFilePath := Trim(AFilePath);
  if FFilePath = '' then
    raise EArgumentException.Create('TIcsFileBufferJournal requires a non-empty FilePath.');
  DirPath := TPath.GetDirectoryName(FFilePath);
  if (DirPath <> '') and (not TDirectory.Exists(DirPath)) then
    TDirectory.CreateDirectory(DirPath);
  LoadFromDiskLocked;
end;

procedure TIcsFileBufferJournal.LoadFromDiskLocked;
var
  RawBytes: TBytes;
  RootVal, ArrVal: TJSONValue;
  ItemObj: TJSONObject;
  Arr: TJSONArray;
  I: Integer;
  Item: TIcsBufferedItem;
begin
  FItems.Clear;
  if not TFile.Exists(FFilePath) then Exit;
  RawBytes := TFile.ReadAllBytes(FFilePath);
  if Length(RawBytes) = 0 then Exit;
  RootVal := TJSONObject.ParseJSONValue(RawBytes, 0, True);
  if not (RootVal is TJSONObject) then
  begin
    RootVal.Free;
    raise EInOutError.Create('Corrupt outbox file journal JSON root: ' + FFilePath);
  end;
  try
    ArrVal := TJSONObject(RootVal).GetValue('items');
    if not (ArrVal is TJSONArray) then Exit;
    Arr := TJSONArray(ArrVal);
    for I := 0 to Arr.Count - 1 do
    begin
      if not (Arr.Items[I] is TJSONObject) then Continue;
      ItemObj := TJSONObject(Arr.Items[I]);
      Item := Default(TIcsBufferedItem);
      Item.ItemId := ItemObj.GetValue<string>('item_id', '');
      Item.Summary := ItemObj.GetValue<string>('summary', '');
      Item.TargetScope := ItemObj.GetValue<string>('target_scope', '');
      Item.EnqueuedTickMs := StrToUInt64Def(ItemObj.GetValue<string>('enqueued_tick_ms', '0'), 0);
      Item.DeadlineTickMs := StrToUInt64Def(ItemObj.GetValue<string>('deadline_tick_ms', '0'), 0);
      if not TryStrToIcsBufferItemState(ItemObj.GetValue<string>('state', ''), Item.State) then
        Item.State := ibisOutcomeUnknown;
      Item.ErrorReason := ItemObj.GetValue<string>('error_reason', '');
      if Trim(Item.ItemId) <> '' then FItems.Add(Item);
    end;
  finally
    RootVal.Free;
  end;
end;

function TIcsFileBufferJournal.PersistJournalLocked(out AError: string): Boolean;
var
  RootObj, ItemObj: TJSONObject;
  Arr: TJSONArray;
  I: Integer;
  Item: TIcsBufferedItem;
  Payload: TBytes; TempPath, BackupPath: string; Stream: TFileStream;
begin
  AError := '';
  RootObj := TJSONObject.Create;
  try
    RootObj.AddPair('schema', 'ics.outbox.journal.v1');
    Arr := TJSONArray.Create;
    for I := 0 to FItems.Count - 1 do
    begin
      Item := FItems[I];
      ItemObj := TJSONObject.Create;
      ItemObj.AddPair('item_id', Item.ItemId).AddPair('summary', Item.Summary)
        .AddPair('target_scope', Item.TargetScope)
        .AddPair('enqueued_tick_ms', UIntToStr(Item.EnqueuedTickMs))
        .AddPair('deadline_tick_ms', UIntToStr(Item.DeadlineTickMs))
        .AddPair('state', IcsBufferItemStateToStr(Item.State))
        .AddPair('error_reason', Item.ErrorReason);
      Arr.AddElement(ItemObj);
    end;
    RootObj.AddPair('items', Arr);
    Payload := TEncoding.UTF8.GetBytes(RootObj.ToJSON);
  finally
    RootObj.Free;
  end;

  TempPath := FFilePath + '.tmp';
  try
    Stream := TFileStream.Create(TempPath, fmCreate or fmShareExclusive);
    try
      if Length(Payload) > 0 then
        Stream.WriteBuffer(Payload[0], Length(Payload));
    finally
      Stream.Free;
    end;
    BackupPath := FFilePath + '.bak';
    if TFile.Exists(FFilePath) then
    begin
      TFile.Replace(TempPath, FFilePath, BackupPath);
      if TFile.Exists(BackupPath) then try TFile.Delete(BackupPath); except end;
    end
    else TFile.Move(TempPath, FFilePath);
    Result := True;
  except
    on E: Exception do
    begin
      if TFile.Exists(TempPath) then
        try TFile.Delete(TempPath); except end;
      AError := E.ClassName + ': ' + E.Message;
      Result := False;
    end;
  end;
end;

{ TIcsBatchOutcomeLedger }

function TIcsBatchOutcomeLedger.FinishedTotal: Integer;
begin
  Result := SucceededCount + CancelledCount +
            FailedDeterministicCount + OutcomeUnknownCount;
end;

function TIcsBatchOutcomeLedger.BuildHonestSummary: string;
begin
  Result := Format('总数 %d | 成功 %d · 已撤回 %d · 确定失败 %d · 状态未明 %d',
    [TotalCount, SucceededCount, CancelledCount,
     FailedDeterministicCount, OutcomeUnknownCount]);
  if OutcomeUnknownCount > 0 then
    Result := Result + '（存在未确认项：禁止全量盲目重试）';
end;

{ TIcsOutboxBufferStateMachine }

constructor TIcsOutboxBufferStateMachine.Create(const AJournal: IIcsBufferJournal);
begin
  CreateWithJournal(AJournal, True);
end;

constructor TIcsOutboxBufferStateMachine.CreateWithJournal(
  const AJournal: IIcsBufferJournal; AReloadExisting: Boolean);
var
  LAll: TArray<TIcsBufferedItem>;
  I: Integer;
  LErr: string;
begin
  inherited Create;
  if AJournal = nil then
    raise EArgumentNilException.Create('TIcsOutboxBufferStateMachine requires a non-nil IIcsBufferJournal.');
  FLock := TCriticalSection.Create;
  FJournal := AJournal;
  FItems := TDictionary<string, TIcsBufferedItem>.Create;
  FOrder := TList<string>.Create;
  if AReloadExisting then
  begin
    LAll := FJournal.LoadAll;
    for I := 0 to High(LAll) do
      if not FItems.ContainsKey(LAll[I].ItemId) then
      begin
        FItems.Add(LAll[I].ItemId, LAll[I]);
        FOrder.Add(LAll[I].ItemId);
      end;
    if RecoverUnconfirmedAsUnknown(LErr) < 0 then
      raise EInOutError.Create('Outbox crash recovery failed: ' + LErr);
  end;
end;

destructor TIcsOutboxBufferStateMachine.Destroy;
begin
  FOrder.Free; FItems.Free; FLock.Free;
  inherited Destroy;
end;

function TIcsOutboxBufferStateMachine.TryTransitionLocked(const AItemId: string;
  ANewState: TIcsBufferItemState; const AReason: string;
  out AError: string): Boolean;
var
  Item: TIcsBufferedItem;
begin
  AError := '';
  if not FItems.TryGetValue(AItemId, Item) then
  begin
    AError := 'Item not found in buffer: ' + AItemId;
    Exit(False);
  end;
  try
    if not FJournal.TryUpdateState(AItemId, ANewState, AReason, AError) then
      Exit(False);
  except
    on E: Exception do
    begin
      AError := E.ClassName + ': ' + E.Message;
      Exit(False);
    end;
  end;
  Item.State := ANewState;
  if AReason <> '' then
    Item.ErrorReason := AReason;
  FItems.AddOrSetValue(AItemId, Item);
  Result := True;
end;

function TIcsOutboxBufferStateMachine.TryEnqueue(const AItemId, ASummary,
  ATargetScope: string; ANowTickMs, ABufferWindowMs: UInt64;
  out AError: string): Boolean;
var
  Item: TIcsBufferedItem;
  LCleanId: string;
begin
  AError := '';
  LCleanId := Trim(AItemId);
  if LCleanId = '' then
  begin
    AError := 'ItemId cannot be empty.';
    Exit(False);
  end;
  Item := Default(TIcsBufferedItem);
  Item.ItemId := LCleanId;
  Item.Summary := ASummary;
  Item.TargetScope := Trim(ATargetScope);
  Item.EnqueuedTickMs := ANowTickMs;
  Item.DeadlineTickMs := ANowTickMs + ABufferWindowMs;
  Item.State := ibisQueuedInBuffer;
  FLock.Enter;
  try
    if FItems.ContainsKey(LCleanId) then
    begin
      AError := 'Duplicate ItemId: ' + LCleanId;
      Exit(False);
    end;
    try
      if not FJournal.TryAppendQueued(Item, AError) then
        Exit(False);
    except
      on E: Exception do
      begin
        AError := E.ClassName + ': ' + E.Message;
        Exit(False);
      end;
    end;
    FItems.Add(LCleanId, Item);
    FOrder.Add(LCleanId);
    Result := True;
  finally
    FLock.Leave;
  end;
end;

function TIcsOutboxBufferStateMachine.TryCancelInBuffer(const AItemId: string;
  ANowTickMs: UInt64; out AError: string): Boolean;
var
  Item: TIcsBufferedItem;
begin
  AError := '';
  FLock.Enter;
  try
    if not FItems.TryGetValue(Trim(AItemId), Item) then
      AError := 'Item not found in buffer.'
    else if Item.State <> ibisQueuedInBuffer then
      AError := 'Item is no longer queued in buffer (' + IcsBufferItemStateToStr(Item.State) + ').'
    else if not Item.IsWithinCancelWindow(ANowTickMs) then
      AError := 'Buffer cancellation window has already elapsed.'
    else
      Exit(TryTransitionLocked(Item.ItemId, ibisCancelledInBuffer,
        'Cancelled inside reversible buffer window', AError));
    Result := False;
  finally
    FLock.Leave;
  end;
end;

function TIcsOutboxBufferStateMachine.PopDueForDispatch(
  ANowTickMs: UInt64): TArray<TIcsBufferedItem>;
var
  I: Integer;
  Item: TIcsBufferedItem;
  DueList: TList<TIcsBufferedItem>;
  LErr: string;
begin
  DueList := TList<TIcsBufferedItem>.Create;
  try
    FLock.Enter;
    try
      for I := 0 to FOrder.Count - 1 do
      begin
        if FItems.TryGetValue(FOrder[I], Item) and
           (Item.State = ibisQueuedInBuffer) and
           (not Item.IsWithinCancelWindow(ANowTickMs)) then
        begin
          // Atomically transition Queued -> Dispatching in journal before returning (W2-02)
          if TryTransitionLocked(Item.ItemId, ibisDispatching, 'Popped for dispatch', LErr) and
             FItems.TryGetValue(Item.ItemId, Item) then
            DueList.Add(Item);
        end;
      end;
    finally
      FLock.Leave;
    end;
    Result := DueList.ToArray;
  finally
    DueList.Free;
  end;
end;

function TIcsOutboxBufferStateMachine.TryTransitionChecked(const AItemId: string;
  AAllowedFrom: TIcsBufferItemStates; ANewState: TIcsBufferItemState;
  const AReason: string; out AError: string): Boolean;
var
  Item: TIcsBufferedItem;
begin
  FLock.Enter;
  try
    if not FItems.TryGetValue(Trim(AItemId), Item) then
      AError := 'Item not found in buffer: ' + AItemId
    else if not (Item.State in AAllowedFrom) then
      AError := 'Cannot mark ' + IcsBufferItemStateToStr(ANewState) + ' from ' + IcsBufferItemStateToStr(Item.State)
    else
      Exit(TryTransitionLocked(Item.ItemId, ANewState, AReason, AError));
    Result := False;
  finally
    FLock.Leave;
  end;
end;

function TIcsOutboxBufferStateMachine.MarkDispatchedCommitted(
  const AItemId: string; out AError: string): Boolean;
begin
  Result := TryTransitionChecked(AItemId,
    [ibisQueuedInBuffer, ibisDispatching, ibisOutcomeUnknown],
    ibisDispatchedCommitted, '', AError);
end;

function TIcsOutboxBufferStateMachine.MarkFailedDeterministic(const AItemId,
  AReason: string; out AError: string): Boolean;
begin
  Result := TryTransitionChecked(AItemId,
    [ibisQueuedInBuffer, ibisDispatching, ibisOutcomeUnknown],
    ibisFailedDeterministic, AReason, AError);
end;

function TIcsOutboxBufferStateMachine.MarkOutcomeUnknown(const AItemId,
  AReason: string; out AError: string): Boolean;
begin
  Result := TryTransitionChecked(AItemId,
    [ibisQueuedInBuffer, ibisDispatching],
    ibisOutcomeUnknown, AReason, AError);
end;

function TIcsOutboxBufferStateMachine.RecoverUnconfirmedAsUnknown(
  out AError: string): Integer;
var
  I: Integer;
  Item: TIcsBufferedItem;
begin
  AError := '';
  Result := 0;
  FLock.Enter;
  try
    for I := 0 to FOrder.Count - 1 do
    begin
      if FItems.TryGetValue(FOrder[I], Item) and (Item.State = ibisDispatching) then
      begin
        if not TryTransitionLocked(Item.ItemId, ibisOutcomeUnknown,
          'Recovered after unconfirmed interruption; dispatch outcome unknown', AError) then
          Exit(-1);
        Inc(Result);
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

function TIcsOutboxBufferStateMachine.TryGetItem(const AItemId: string;
  out AItem: TIcsBufferedItem): Boolean;
begin
  FLock.Enter;
  try
    Result := FItems.TryGetValue(Trim(AItemId), AItem);
    if not Result then AItem := Default(TIcsBufferedItem);
  finally FLock.Leave; end;
end;

function TIcsOutboxBufferStateMachine.GetQueuedItemsSnapshot: TArray<TIcsBufferedItem>;
var
  I: Integer;
  Item: TIcsBufferedItem;
  List: TList<TIcsBufferedItem>;
begin
  List := TList<TIcsBufferedItem>.Create;
  try
    FLock.Enter;
    try
      for I := 0 to FOrder.Count - 1 do
        if FItems.TryGetValue(FOrder[I], Item) and (Item.State = ibisQueuedInBuffer) then
          List.Add(Item);
    finally FLock.Leave; end;
    Result := List.ToArray;
  finally List.Free; end;
end;

function TIcsOutboxBufferStateMachine.GetAllItemsSnapshot: TArray<TIcsBufferedItem>;
var
  I: Integer;
  Item: TIcsBufferedItem;
begin
  FLock.Enter;
  try
    SetLength(Result, FOrder.Count);
    for I := 0 to FOrder.Count - 1 do
      if FItems.TryGetValue(FOrder[I], Item) then Result[I] := Item;
  finally FLock.Leave; end;
end;

function TIcsOutboxBufferStateMachine.QueuedCount: Integer;
var
  LPair: TPair<string, TIcsBufferedItem>;
begin
  Result := 0;
  FLock.Enter;
  try
    for LPair in FItems do
      if LPair.Value.State = ibisQueuedInBuffer then Inc(Result);
  finally FLock.Leave; end;
end;

function TIcsOutboxBufferStateMachine.ComputeLedger: TIcsBatchOutcomeLedger;
var
  LPair: TPair<string, TIcsBufferedItem>;
  Finished: Integer;
begin
  Result := Default(TIcsBatchOutcomeLedger);
  FLock.Enter;
  try
    for LPair in FItems do
      case LPair.Value.State of
        ibisQueuedInBuffer:      Inc(Result.QueuedCount);
        ibisDispatching:         Inc(Result.DispatchingCount);
        ibisDispatchedCommitted: Inc(Result.SucceededCount);
        ibisCancelledInBuffer:   Inc(Result.CancelledCount);
        ibisFailedDeterministic: Inc(Result.FailedDeterministicCount);
        ibisOutcomeUnknown:      Inc(Result.OutcomeUnknownCount);
      end;
  finally FLock.Leave; end;

  Finished := Result.FinishedTotal;
  Result.TotalCount := Finished;
  Result.IsConserved := (Result.SucceededCount >= 0) and (Result.CancelledCount >= 0) and
    (Result.FailedDeterministicCount >= 0) and (Result.OutcomeUnknownCount >= 0) and
    (Result.TotalCount = Finished);
  // RT18 & RT-Z05b: Never permit blind "Retry All" when any item has OutcomeUnknown or Dispatching
  Result.CanBlindRetryAll := Result.IsConserved and (Result.FailedDeterministicCount > 0) and
    (Result.OutcomeUnknownCount = 0) and (Result.DispatchingCount = 0);
end;

end.
