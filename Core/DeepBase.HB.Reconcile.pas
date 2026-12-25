{ ============================================================================
  DeepBase.HB.Reconcile - Input-Lock & Three-Channel Monotonic Reconcile Guard

  Version: 1.0 (DEEPBASE-ICS-HB-V1, Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Pure RTL asynchronous UI/model reconciliation guard:
               - Keyed RAII IHbLockLease per (SourceId, THbLockFlag)
               - 64-bit unsigned tick math (immune to GetTickCount 49.7-day wrap)
               - 3 isolated channels (LiveObservation / ExploratoryPreview / SignalPulse)
               - Strict lexicographical (Revision, Attempt) + DispatchedAttempt watermarks
               - Single-in-flight flush serialization & safe Dispose teardown
               - Primary action anchor zero-shift lock (BoundsRect delta = 0)
  ============================================================================ }

unit DeepBase.HB.Reconcile;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Types,
  System.Classes,
  System.Math,
  System.SyncObjs,
  System.Generics.Collections,
  DeepBase.EHAI.Types;

type
  /// <summary>
  /// Input and inspection locks that defer non-urgent observation commits into
  /// pending channel slots until the user finishes active composition or dragging.
  /// </summary>
  THbLockFlag = (
    hlfImeComposing,
    hlfEditorDirtyWindow,
    hlfPointerSelecting,
    hlfScrollDragging,
    hlfPopupModalOpen,
    hlfUserHoverInspection
  );

  THbLockFlags = set of THbLockFlag;

  /// <summary>
  /// Three isolated reconciliation channels so exploratory previews never mutate
  /// live observation truth.
  /// </summary>
  THbReconcileChannel = (
    hrcLiveObservation,
    hrcExploratoryPreview,
    hrcSignalPulse
  );

  /// <summary>
  /// Verdict returned synchronously when submitting a stamped frame.
  /// </summary>
  THbReconcileVerdict = (
    hrvAppliedImmediate,
    hrvDeferredBuffered,
    hrvDroppedStaleWatermark,
    hrvRejectedDisposed,
    hrvRejectedInFlight
  );

  /// <summary>
  /// Monotonic lexicographical watermark: Revision first, Attempt second.
  /// </summary>
  THbReconcileWatermark = record
    Revision: Int64;
    Attempt: Int64;
    class function Create(ARevision, AAttempt: Int64): THbReconcileWatermark; static;
    function CompareTo(const AOther: THbReconcileWatermark): Integer;
    function IsNewerThan(const AOther: THbReconcileWatermark): Boolean;
    function IsAtLeast(const AOther: THbReconcileWatermark): Boolean;
  end;

  /// <summary>
  /// Optimistic concurrency stamp tracking (EntityId, Epoch, Revision, ExpectedRevision) (W2-05).
  /// </summary>
  THbConcurrencyStamp = record
    EntityId: string;
    Epoch: Int64;
    Revision: Int64;
    ExpectedRevision: Int64; // -1 = unspecified; >= 0 requires exact match against current entity revision
    class function Create(const AEntityId: string; AEpoch, ARevision: Int64;
      AExpectedRevision: Int64 = -1): THbConcurrencyStamp; static;
    function IsValid: Boolean;
  end;

  /// <summary>
  /// Verdict returned by TryValidateReceipt / SubmitRemoteReceipt (W2-05..W2-07).
  /// </summary>
  THbReceiptVerdict = (
    rvApplied,
    rvDeferredLocked,
    rvStaleDropped,
    rvConflictRejected,
    rvCancelled,
    rvDisposed
  );

  /// <summary>
  /// Stamped remote receipt or diff bound to an optimistic concurrency stamp.
  /// </summary>
  THbRemoteReceipt<T> = record
    Stamp: THbConcurrencyStamp;
    Channel: THbReconcileChannel;
    Payload: T;
    ProducedAtTickMs: UInt64;
    IsCancelled: Boolean;
    HasValue: Boolean;
    class function Create(const AStamp: THbConcurrencyStamp;
      AChannel: THbReconcileChannel; const APayload: T;
      AProducedAtTickMs: UInt64 = 0;
      AIsCancelled: Boolean = False): THbRemoteReceipt<T>; static;
  end;

  /// <summary>
  /// Stamped frame carrying payload or error outcome across async worker seams.
  /// </summary>
  THbStampedFrame<T> = record
    Channel: THbReconcileChannel;
    Watermark: THbReconcileWatermark;
    Payload: T;
    ProducedAtTickMs: UInt64;
    IsErrorFrame: Boolean;
    ErrorCode: string;
    HasValue: Boolean;
    class function Create(AChannel: THbReconcileChannel;
      const AWatermark: THbReconcileWatermark; const APayload: T;
      AProducedAtTickMs: UInt64; AIsErrorFrame: Boolean = False;
      const AErrorCode: string = ''): THbStampedFrame<T>; static;
  end;

  /// <summary>
  /// RAII lock lease keyed by (LeaseId, SourceId, Flag).
  /// Dropping the last interface reference automatically releases the lease.
  /// </summary>
  IHbLockLease = interface
    ['{5A8C2D41-7E19-4B3C-9A62-1D4F8E3B7C90}']
    function GetLeaseId: Int64;
    function GetSourceId: string;
    function GetFlag: THbLockFlag;
    function IsActive: Boolean;
    procedure ReleaseLease;
  end;

  /// <summary>
  /// Non-generic control surface allowing VCL/FMX binders (IME, WebView2,
  /// focus handlers) to drive any typed THbReconcileGuard<T> uniformly.
  /// </summary>
  IHbReconcileLockController = interface
    ['{8B1D6F22-3C7A-49E0-B41D-2E8C5A9F1B03}']
    function AcquireLock(const ASourceId: string; AFlag: THbLockFlag): IHbLockLease;
    procedure ReleaseSourceLocks(const ASourceId: string);
    procedure NotifyEditorDirty(ANowTickMs: UInt64);
    function ActiveLockFlags(ANowTickMs: UInt64): THbLockFlags;
    function CanFlush(ANowTickMs: UInt64): Boolean;
    function HasPending(AChannel: THbReconcileChannel): Boolean;
    function HasAnyPending: Boolean;
    function IsDisposed: Boolean;
    procedure Dispose;
  end;

  /// <summary>
  /// Generic three-channel monotonic reconciliation guard interface.
  /// </summary>
  IHbReconcileGuard<T> = interface(IHbReconcileLockController)
    function GetQuietWindowMs: UInt64;
    procedure SetQuietWindowMs(AValue: UInt64);
    procedure NotifyDispatchedAttempt(ARevision, AAttempt: Int64);
    function SubmitFrame(AChannel: THbReconcileChannel;
      const AWatermark: THbReconcileWatermark; const APayload: T;
      ANowTickMs: UInt64; AIsError: Boolean = False;
      const AErrorCode: string = ''): THbReconcileVerdict;
    function TryGetCommitted(AChannel: THbReconcileChannel;
      out AFrame: THbStampedFrame<T>): Boolean;
    function TryGetPending(AChannel: THbReconcileChannel;
      out AFrame: THbStampedFrame<T>): Boolean;
    function TryBeginFlush(ANowTickMs: UInt64;
      out AFrames: TArray<THbStampedFrame<T>>): Boolean;
    procedure CommitFlush(const AFlushedFrames: TArray<THbStampedFrame<T>>);
    procedure AbortFlush(const AFlushedFrames: TArray<THbStampedFrame<T>>);
    function IsFlushInFlight: Boolean;
    function TryValidateReceipt(const AReceipt: THbRemoteReceipt<T>;
      out AVerdict: THbReceiptVerdict): Boolean;
    function SubmitRemoteReceipt(const AReceipt: THbRemoteReceipt<T>;
      ANowTickMs: UInt64): THbReceiptVerdict;
    procedure AdvanceLocalEntityState(const AEntityId: string;
      AEpoch, ARevision: Int64; const APayload: T);
    procedure CancelEntityEpoch(const AEntityId: string; AEpoch: Int64);
    function TryBeginReceiptFlush(ANowTickMs: UInt64;
      out AReceipts: TArray<THbRemoteReceipt<T>>): Boolean;
    procedure CommitReceiptFlush(const AReceipts: TArray<THbRemoteReceipt<T>>;
      out AAppliedCount, ARejectedCount: Integer);
    procedure AbortReceiptFlush(const AReceipts: TArray<THbRemoteReceipt<T>>);
    function TryGetEntityCommitted(const AEntityId: string;
      out AReceipt: THbRemoteReceipt<T>): Boolean;
    function TryGetEntityPending(const AEntityId: string;
      out AReceipt: THbRemoteReceipt<T>): Boolean;
    property QuietWindowMs: UInt64 read GetQuietWindowMs write SetQuietWindowMs;
  end;

  /// <summary>
  /// Internal sink avoiding reference cycles between IHbLockLease and Guard.
  /// </summary>
  IHbLockRegistrySink = interface
    ['{C294A71E-8B3F-4F21-9D5E-6A12C4E8B701}']
    function IsLeaseStillActive(ALeaseId: Int64): Boolean;
    procedure ReleaseLeaseById(ALeaseId: Int64);
  end;

function CreateHbReconcileLockLease(ALeaseId: Int64; const ASourceId: string;
  AFlag: THbLockFlag; const ASink: IHbLockRegistrySink): IHbLockLease;

type

  THbReconcileGuard<T> = class(TInterfacedObject, IHbReconcileLockController, IHbReconcileGuard<T>, IHbLockRegistrySink)
  private type
    TLeaseEntry = record
      LeaseId: Int64;
      SourceId: string;
      Flag: THbLockFlag;
    end;
    TEntityState = record
      Epoch: Int64;
      Revision: Int64;
      CancelledEpoch: Int64;
      HasCommitted: Boolean;
      HasPending: Boolean;
      CommittedReceipt: THbRemoteReceipt<T>;
      PendingReceipt: THbRemoteReceipt<T>;
    end;
  private
    FLock: TCriticalSection;
    FDisposed: Boolean;
    FQuietWindowMs: UInt64;
    FHasEditTick: Boolean;
    FLastEditTickMs: UInt64;
    FFlushInFlight: Boolean;
    FNextLeaseId: Int64;
    FLeases: TDictionary<Int64, TLeaseEntry>;
    FEntities: TDictionary<string, TEntityState>;
    FHasMinValidWatermark: Boolean;
    FMinValidWatermark: THbReconcileWatermark;
    FHasLatestWatermark: array[THbReconcileChannel] of Boolean;
    FLatestWatermark: array[THbReconcileChannel] of THbReconcileWatermark;
    FPending: array[THbReconcileChannel] of THbStampedFrame<T>;
    FCommitted: array[THbReconcileChannel] of THbStampedFrame<T>;

    function ComputeActiveLockFlagsLocked(ANowTickMs: UInt64): THbLockFlags;
    function HasAnyPendingLocked: Boolean;
    function IsFrameNewerThanMinLocked(const AWatermark: THbReconcileWatermark;
      AChannel: THbReconcileChannel): Boolean;
    function GetEntityStateLocked(const AEntityId: string; out AKey: string): TEntityState;
    procedure CancelEntityEpochLocked(const AEntityId: string; AEpoch: Int64);
    function ValidateReceiptLocked(const AReceipt: THbRemoteReceipt<T>;
      out AKey: string; out AState: TEntityState;
      out AVerdict: THbReceiptVerdict): Boolean;
    procedure FinishFrameFlush(const AFrames: TArray<THbStampedFrame<T>>; ACommit: Boolean);
    procedure FinishReceiptFlush(const AReceipts: TArray<THbRemoteReceipt<T>>;
      ACommit: Boolean; out AAppliedCount, ARejectedCount: Integer);
  protected
    // IHbLockRegistrySink
    function IsLeaseStillActive(ALeaseId: Int64): Boolean;
    procedure ReleaseLeaseById(ALeaseId: Int64);
  public
    constructor Create(AQuietWindowMs: UInt64 = 600);
    destructor Destroy; override;

    // IHbReconcileLockController
    function AcquireLock(const ASourceId: string; AFlag: THbLockFlag): IHbLockLease;
    procedure ReleaseSourceLocks(const ASourceId: string);
    procedure NotifyEditorDirty(ANowTickMs: UInt64);
    function ActiveLockFlags(ANowTickMs: UInt64): THbLockFlags;
    function CanFlush(ANowTickMs: UInt64): Boolean;
    function HasPending(AChannel: THbReconcileChannel): Boolean;
    function HasAnyPending: Boolean;
    function IsDisposed: Boolean;
    procedure Dispose;

    // IHbReconcileGuard<T>
    function GetQuietWindowMs: UInt64;
    procedure SetQuietWindowMs(AValue: UInt64);
    procedure NotifyDispatchedAttempt(ARevision, AAttempt: Int64);
    function SubmitFrame(AChannel: THbReconcileChannel;
      const AWatermark: THbReconcileWatermark; const APayload: T;
      ANowTickMs: UInt64; AIsError: Boolean = False;
      const AErrorCode: string = ''): THbReconcileVerdict;
    function TryGetCommitted(AChannel: THbReconcileChannel;
      out AFrame: THbStampedFrame<T>): Boolean;
    function TryGetPending(AChannel: THbReconcileChannel;
      out AFrame: THbStampedFrame<T>): Boolean;
    function TryBeginFlush(ANowTickMs: UInt64;
      out AFrames: TArray<THbStampedFrame<T>>): Boolean;
    procedure CommitFlush(const AFlushedFrames: TArray<THbStampedFrame<T>>);
    procedure AbortFlush(const AFlushedFrames: TArray<THbStampedFrame<T>>);
    function IsFlushInFlight: Boolean;
    function TryValidateReceipt(const AReceipt: THbRemoteReceipt<T>;
      out AVerdict: THbReceiptVerdict): Boolean;
    function SubmitRemoteReceipt(const AReceipt: THbRemoteReceipt<T>;
      ANowTickMs: UInt64): THbReceiptVerdict;
    procedure AdvanceLocalEntityState(const AEntityId: string;
      AEpoch, ARevision: Int64; const APayload: T);
    procedure CancelEntityEpoch(const AEntityId: string; AEpoch: Int64);
    function TryBeginReceiptFlush(ANowTickMs: UInt64;
      out AReceipts: TArray<THbRemoteReceipt<T>>): Boolean;
    procedure CommitReceiptFlush(const AReceipts: TArray<THbRemoteReceipt<T>>;
      out AAppliedCount, ARejectedCount: Integer);
    procedure AbortReceiptFlush(const AReceipts: TArray<THbRemoteReceipt<T>>);
    function TryGetEntityCommitted(const AEntityId: string;
      out AReceipt: THbRemoteReceipt<T>): Boolean;
    function TryGetEntityPending(const AEntityId: string;
      out AReceipt: THbRemoteReceipt<T>): Boolean;

    property QuietWindowMs: UInt64 read GetQuietWindowMs write SetQuietWindowMs;
  end;

  /// <summary>
  /// Primary CTA / anchor geometry lock guaranteeing BoundsRect delta = (0,0,0,0)
  /// across ambient cues or sibling status updates (RT08).
  /// </summary>
  THbPrimaryAnchorLock = class
  private
    FLock: TCriticalSection;
    FSlots: TDictionary<string, TRect>;
  public
    constructor Create;
    destructor Destroy; override;

    procedure LockSlot(const ASlotId: string; const ABounds: TRect);
    function IsSlotLocked(const ASlotId: string): Boolean;
    function TryGetLockedBounds(const ASlotId: string; out ABounds: TRect): Boolean;
    function VerifyZeroShift(const ASlotId: string; const ACurrentBounds: TRect;
      out ADelta: TRect): Boolean;
    procedure UnlockSlot(const ASlotId: string);
    procedure Clear;
  end;

  /// <summary>
  /// Reason a buffered pending edit was flushed to its target node.
  /// </summary>
  THbPendingEditFlushReason = (
    pefrIdleDebounce,
    pefrTargetSwitch,
    pefrExplicitFlush
  );

  THbPendingEditFlushResult = record
    Flushed: Boolean;
    TargetId: string;
    FlushedText: string;
    Reason: THbPendingEditFlushReason;
  end;

  THbPendingEditFlushProc = reference to procedure(const ATargetId, AText: string;
    AReason: THbPendingEditFlushReason; out AAccepted: Boolean);

  /// <summary>
  /// Thin adapter built over THbReconcileGuard&lt;string&gt; (zero duplicate lock
  /// wheel): enforces 400ms default idle debounce, IME composition pause, and
  /// flush-before-switch to OriginalTargetId so rapid node switches never
  /// contaminate the newly focused node.
  /// </summary>
  THbPendingEditGuard = class
  private
    FGuard: IHbReconcileGuard<string>;
    FImeLease: IHbLockLease;
    FSourceId: string;
    FOriginalTargetId: string;
    FPendingText: string;
    FHasDirty: Boolean;
    FIsImeComposing: Boolean;
    FOnFlush: THbPendingEditFlushProc;
    function GetDebounceMs: UInt64;
    procedure SetDebounceMs(Value: UInt64);
    function GetController: IHbReconcileLockController;
    function DoFlush(AReason: THbPendingEditFlushReason;
      out AFlush: THbPendingEditFlushResult): Boolean;
  public
    constructor Create(ADebounceMs: UInt64 = 400;
      const ASourceId: string = 'pending.edit';
      const AOnFlush: THbPendingEditFlushProc = nil);
    destructor Destroy; override;

    procedure SetImeComposing(AComposing: Boolean);
    procedure NotifyTextChanged(const ATargetId, AText: string;
      ANowTickMs: UInt64); overload;
    procedure NotifyTextChanged(const ATargetId, AText: string;
      ANowTickMs: UInt64; out APreFlush: THbPendingEditFlushResult); overload;
    function SwitchTarget(const ANewTargetId: string; ANowTickMs: UInt64;
      out AFlush: THbPendingEditFlushResult): Boolean;
    function TryFlushIfIdle(ANowTickMs: UInt64;
      out AFlush: THbPendingEditFlushResult): Boolean;
    function FlushNow(ANowTickMs: UInt64;
      out AFlush: THbPendingEditFlushResult;
      AForceDuringIme: Boolean = False): Boolean;

    property OriginalTargetId: string read FOriginalTargetId;
    property PendingText: string read FPendingText;
    property HasDirty: Boolean read FHasDirty;
    property IsImeComposing: Boolean read FIsImeComposing;
    property DebounceMs: UInt64 read GetDebounceMs write SetDebounceMs;
    property ReconcileController: IHbReconcileLockController read GetController;
    property OnFlush: THbPendingEditFlushProc read FOnFlush write FOnFlush;
  end;

implementation

type
  THbLockLease = class(TInterfacedObject, IHbLockLease)
  private
    FLeaseId: Int64;
    FSourceId: string;
    FFlag: THbLockFlag;
    FSink: IHbLockRegistrySink;
  public
    constructor Create(ALeaseId: Int64; const ASourceId: string; AFlag: THbLockFlag;
      const ASink: IHbLockRegistrySink);
    destructor Destroy; override;
    function GetLeaseId: Int64;
    function GetSourceId: string;
    function GetFlag: THbLockFlag;
    function IsActive: Boolean;
    procedure ReleaseLease;
  end;

function CreateHbReconcileLockLease(ALeaseId: Int64; const ASourceId: string;
  AFlag: THbLockFlag; const ASink: IHbLockRegistrySink): IHbLockLease;
begin
  Result := THbLockLease.Create(ALeaseId, ASourceId, AFlag, ASink);
end;

{ THbLockLease }

constructor THbLockLease.Create(ALeaseId: Int64; const ASourceId: string;
  AFlag: THbLockFlag; const ASink: IHbLockRegistrySink);
begin
  inherited Create;
  FLeaseId := ALeaseId;
  FSourceId := ASourceId;
  FFlag := AFlag;
  FSink := ASink;
end;

destructor THbLockLease.Destroy;
begin
  ReleaseLease;
  inherited Destroy;
end;

function THbLockLease.GetLeaseId: Int64; begin Result := FLeaseId; end;
function THbLockLease.GetSourceId: string; begin Result := FSourceId; end;
function THbLockLease.GetFlag: THbLockFlag; begin Result := FFlag; end;
function THbLockLease.IsActive: Boolean; begin Result := (FSink <> nil) and FSink.IsLeaseStillActive(FLeaseId); end;

procedure THbLockLease.ReleaseLease;
var
  LSink: IHbLockRegistrySink;
begin
  LSink := FSink;
  FSink := nil;
  if LSink <> nil then
    LSink.ReleaseLeaseById(FLeaseId);
end;

{ THbConcurrencyStamp }

class function THbConcurrencyStamp.Create(const AEntityId: string;
  AEpoch, ARevision, AExpectedRevision: Int64): THbConcurrencyStamp;
begin
  Result.EntityId := Trim(AEntityId);
  Result.Epoch := AEpoch;
  Result.Revision := ARevision;
  Result.ExpectedRevision := AExpectedRevision;
end;

function THbConcurrencyStamp.IsValid: Boolean;
begin
  Result := (Trim(EntityId) <> '') and (Epoch >= 0) and (Revision >= 0);
end;

{ THbRemoteReceipt<T> }

class function THbRemoteReceipt<T>.Create(const AStamp: THbConcurrencyStamp;
  AChannel: THbReconcileChannel; const APayload: T;
  AProducedAtTickMs: UInt64; AIsCancelled: Boolean): THbRemoteReceipt<T>;
begin
  Result := Default(THbRemoteReceipt<T>);
  Result.Stamp := AStamp;
  Result.Channel := AChannel;
  Result.Payload := APayload;
  Result.ProducedAtTickMs := AProducedAtTickMs;
  Result.IsCancelled := AIsCancelled;
  Result.HasValue := True;
end;

{ THbReconcileWatermark }

class function THbReconcileWatermark.Create(ARevision,
  AAttempt: Int64): THbReconcileWatermark;
begin
  Result.Revision := ARevision;
  Result.Attempt := AAttempt;
end;

function THbReconcileWatermark.CompareTo(
  const AOther: THbReconcileWatermark): Integer;
begin
  if Revision < AOther.Revision then
    Exit(-1);
  if Revision > AOther.Revision then
    Exit(1);
  if Attempt < AOther.Attempt then
    Exit(-1);
  if Attempt > AOther.Attempt then
    Exit(1);
  Result := 0;
end;

function THbReconcileWatermark.IsNewerThan(
  const AOther: THbReconcileWatermark): Boolean;
begin
  Result := CompareTo(AOther) > 0;
end;

function THbReconcileWatermark.IsAtLeast(
  const AOther: THbReconcileWatermark): Boolean;
begin
  Result := CompareTo(AOther) >= 0;
end;

{ THbStampedFrame<T> }

class function THbStampedFrame<T>.Create(AChannel: THbReconcileChannel;
  const AWatermark: THbReconcileWatermark; const APayload: T;
  AProducedAtTickMs: UInt64; AIsErrorFrame: Boolean;
  const AErrorCode: string): THbStampedFrame<T>;
begin
  Result := Default(THbStampedFrame<T>);
  Result.Channel := AChannel;
  Result.Watermark := AWatermark;
  Result.Payload := APayload;
  Result.ProducedAtTickMs := AProducedAtTickMs;
  Result.IsErrorFrame := AIsErrorFrame;
  Result.ErrorCode := AErrorCode;
  Result.HasValue := True;
end;

{ THbReconcileGuard<T> }

constructor THbReconcileGuard<T>.Create(AQuietWindowMs: UInt64);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FLeases := TDictionary<Int64, TLeaseEntry>.Create;
  FEntities := TDictionary<string, TEntityState>.Create;
  FQuietWindowMs := AQuietWindowMs;
  FDisposed := False;
  FHasEditTick := False;
  FLastEditTickMs := 0;
  FFlushInFlight := False;
  FNextLeaseId := 0;
  FHasMinValidWatermark := False;
end;

destructor THbReconcileGuard<T>.Destroy;
begin
  Dispose;
  FEntities.Free;
  FLeases.Free;
  FLock.Free;
  inherited Destroy;
end;

function THbReconcileGuard<T>.ComputeActiveLockFlagsLocked(
  ANowTickMs: UInt64): THbLockFlags;
var
  LPair: TPair<Int64, TLeaseEntry>;
  LElapsed: UInt64;
begin
  Result := [];
  for LPair in FLeases do
    Include(Result, LPair.Value.Flag);

  if FHasEditTick and (FQuietWindowMs > 0) then
  begin
    // Unsigned UInt64 delta prevents negative wrap across 49.7-day rollover
    LElapsed := ANowTickMs - FLastEditTickMs;
    if LElapsed < FQuietWindowMs then
      Include(Result, hlfEditorDirtyWindow);
  end;
end;

function THbReconcileGuard<T>.HasAnyPendingLocked: Boolean;
var
  Ch: THbReconcileChannel;
  LPair: TPair<string, TEntityState>;
begin
  for Ch := Low(THbReconcileChannel) to High(THbReconcileChannel) do
    if FPending[Ch].HasValue then
      Exit(True);
  for LPair in FEntities do
    if LPair.Value.HasPending then
      Exit(True);
  Result := False;
end;

function THbReconcileGuard<T>.GetEntityStateLocked(const AEntityId: string;
  out AKey: string): TEntityState;
begin
  AKey := LowerCase(Trim(AEntityId));
  if not FEntities.TryGetValue(AKey, Result) then
  begin
    Result := Default(TEntityState);
    Result.Epoch := -1;
    Result.CancelledEpoch := -1;
  end;
end;

procedure THbReconcileGuard<T>.CancelEntityEpochLocked(const AEntityId: string; AEpoch: Int64);
var
  Key: string;
  St: TEntityState;
begin
  St := GetEntityStateLocked(AEntityId, Key);
  St.CancelledEpoch := Max(St.CancelledEpoch, AEpoch);
  if St.HasPending and (St.PendingReceipt.Stamp.Epoch <= AEpoch) then
  begin
    St.HasPending := False;
    St.PendingReceipt := Default(THbRemoteReceipt<T>);
  end;
  FEntities.AddOrSetValue(Key, St);
end;

function THbReconcileGuard<T>.ValidateReceiptLocked(
  const AReceipt: THbRemoteReceipt<T>; out AKey: string;
  out AState: TEntityState; out AVerdict: THbReceiptVerdict): Boolean;
var CurRev: Int64;
begin
  AKey := ''; AState := Default(TEntityState);
  if FDisposed then begin AVerdict := rvDisposed; Exit(False); end;
  if not AReceipt.Stamp.IsValid then begin AVerdict := rvConflictRejected; Exit(False); end;
  AState := GetEntityStateLocked(AReceipt.Stamp.EntityId, AKey);
  if AReceipt.IsCancelled or (AState.CancelledEpoch >= AReceipt.Stamp.Epoch) then
    begin AVerdict := rvCancelled; Exit(False); end;
  if AState.HasCommitted and ((AReceipt.Stamp.Epoch < AState.Epoch) or
     ((AReceipt.Stamp.Epoch = AState.Epoch) and (AReceipt.Stamp.Revision <= AState.Revision))) then
    begin AVerdict := rvStaleDropped; Exit(False); end;
  if AState.HasPending and ((AReceipt.Stamp.Epoch < AState.PendingReceipt.Stamp.Epoch) or
     ((AReceipt.Stamp.Epoch = AState.PendingReceipt.Stamp.Epoch) and
      (AReceipt.Stamp.Revision <= AState.PendingReceipt.Stamp.Revision))) then
    begin AVerdict := rvStaleDropped; Exit(False); end;
  if AReceipt.Stamp.ExpectedRevision >= 0 then
  begin
    if AState.HasCommitted then CurRev := AState.Revision else CurRev := 0;
    if AReceipt.Stamp.ExpectedRevision <> CurRev then
      begin AVerdict := rvConflictRejected; Exit(False); end;
  end;
  AVerdict := rvApplied;
  Result := True;
end;

function THbReconcileGuard<T>.IsFrameNewerThanMinLocked(
  const AWatermark: THbReconcileWatermark;
  AChannel: THbReconcileChannel): Boolean;
begin
  if FHasMinValidWatermark and (AWatermark.CompareTo(FMinValidWatermark) < 0) then
    Exit(False);
  if FHasLatestWatermark[AChannel] and
     (AWatermark.CompareTo(FLatestWatermark[AChannel]) <= 0) then
    Exit(False);
  Result := True;
end;

function THbReconcileGuard<T>.IsLeaseStillActive(ALeaseId: Int64): Boolean;
begin
  FLock.Enter;
  try Result := (not FDisposed) and FLeases.ContainsKey(ALeaseId); finally FLock.Leave; end;
end;

procedure THbReconcileGuard<T>.ReleaseLeaseById(ALeaseId: Int64);
begin
  FLock.Enter;
  try FLeases.Remove(ALeaseId); finally FLock.Leave; end;
end;

function THbReconcileGuard<T>.AcquireLock(const ASourceId: string;
  AFlag: THbLockFlag): IHbLockLease;
var
  LEntry: TLeaseEntry;
  LCleanSource: string;
begin
  LCleanSource := Trim(ASourceId);
  if LCleanSource = '' then
    LCleanSource := 'anonymous';

  FLock.Enter;
  try
    if FDisposed then
      Exit(nil);
    Inc(FNextLeaseId);
    LEntry.LeaseId := FNextLeaseId;
    LEntry.SourceId := LCleanSource;
    LEntry.Flag := AFlag;
    FLeases.Add(LEntry.LeaseId, LEntry);
    Result := CreateHbReconcileLockLease(LEntry.LeaseId, LCleanSource, AFlag, Self);
  finally
    FLock.Leave;
  end;
end;

procedure THbReconcileGuard<T>.ReleaseSourceLocks(const ASourceId: string);
var
  LCleanSource: string;
  LToRemove: TList<Int64>;
  LPair: TPair<Int64, TLeaseEntry>;
  I: Integer;
begin
  LCleanSource := Trim(ASourceId);
  if LCleanSource = '' then
    Exit;

  FLock.Enter;
  try
    LToRemove := TList<Int64>.Create;
    try
      for LPair in FLeases do
        if SameText(LPair.Value.SourceId, LCleanSource) then
          LToRemove.Add(LPair.Key);
      for I := 0 to LToRemove.Count - 1 do
        FLeases.Remove(LToRemove[I]);
    finally
      LToRemove.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure THbReconcileGuard<T>.NotifyEditorDirty(ANowTickMs: UInt64);
begin
  FLock.Enter;
  try
    if not FDisposed then begin FHasEditTick := True; FLastEditTickMs := ANowTickMs; end;
  finally FLock.Leave; end;
end;

function THbReconcileGuard<T>.ActiveLockFlags(ANowTickMs: UInt64): THbLockFlags;
begin
  FLock.Enter;
  try
    if FDisposed then Result := [] else Result := ComputeActiveLockFlagsLocked(ANowTickMs);
  finally FLock.Leave; end;
end;

function THbReconcileGuard<T>.CanFlush(ANowTickMs: UInt64): Boolean;
begin
  FLock.Enter;
  try
    Result := (not FDisposed) and (not FFlushInFlight) and
      (ComputeActiveLockFlagsLocked(ANowTickMs) = []) and HasAnyPendingLocked;
  finally FLock.Leave; end;
end;

function THbReconcileGuard<T>.HasPending(AChannel: THbReconcileChannel): Boolean;
begin
  FLock.Enter;
  try Result := (not FDisposed) and FPending[AChannel].HasValue; finally FLock.Leave; end;
end;

function THbReconcileGuard<T>.HasAnyPending: Boolean;
begin
  FLock.Enter;
  try Result := (not FDisposed) and HasAnyPendingLocked; finally FLock.Leave; end;
end;

function THbReconcileGuard<T>.IsDisposed: Boolean;
begin
  FLock.Enter;
  try Result := FDisposed; finally FLock.Leave; end;
end;

procedure THbReconcileGuard<T>.Dispose;
var
  Ch: THbReconcileChannel;
  Keys: TArray<string>;
  K: string;
  St: TEntityState;
begin
  FLock.Enter;
  try
    if FDisposed then
      Exit;
    FDisposed := True;
    FLeases.Clear;
    FFlushInFlight := False;
    for Ch := Low(THbReconcileChannel) to High(THbReconcileChannel) do
      FPending[Ch] := Default(THbStampedFrame<T>);
    Keys := FEntities.Keys.ToArray;
    for K in Keys do
      if FEntities.TryGetValue(K, St) and St.HasPending then
      begin
        St.HasPending := False;
        St.PendingReceipt := Default(THbRemoteReceipt<T>);
        FEntities.AddOrSetValue(K, St);
      end;
  finally
    FLock.Leave;
  end;
end;

function THbReconcileGuard<T>.GetQuietWindowMs: UInt64;
begin
  FLock.Enter;
  try Result := FQuietWindowMs; finally FLock.Leave; end;
end;

procedure THbReconcileGuard<T>.SetQuietWindowMs(AValue: UInt64);
begin
  FLock.Enter;
  try FQuietWindowMs := AValue; finally FLock.Leave; end;
end;

procedure THbReconcileGuard<T>.NotifyDispatchedAttempt(ARevision, AAttempt: Int64);
var
  W: THbReconcileWatermark;
begin
  W := THbReconcileWatermark.Create(ARevision, AAttempt);
  FLock.Enter;
  try
    if FDisposed then
      Exit;
    if (not FHasMinValidWatermark) or W.IsNewerThan(FMinValidWatermark) then
    begin
      FMinValidWatermark := W;
      FHasMinValidWatermark := True;
    end;
  finally
    FLock.Leave;
  end;
end;

function THbReconcileGuard<T>.SubmitFrame(AChannel: THbReconcileChannel;
  const AWatermark: THbReconcileWatermark; const APayload: T;
  ANowTickMs: UInt64; AIsError: Boolean;
  const AErrorCode: string): THbReconcileVerdict;
var
  LFrame: THbStampedFrame<T>;
begin
  FLock.Enter;
  try
    if FDisposed then
      Exit(hrvRejectedDisposed);

    if not IsFrameNewerThanMinLocked(AWatermark, AChannel) then
      Exit(hrvDroppedStaleWatermark);

    FLatestWatermark[AChannel] := AWatermark;
    FHasLatestWatermark[AChannel] := True;

    LFrame := THbStampedFrame<T>.Create(
      AChannel, AWatermark, APayload, ANowTickMs, AIsError, AErrorCode);

    // Defer into channel-local latest-wins slot while any input lock or in-flight flush holds
    if (ComputeActiveLockFlagsLocked(ANowTickMs) <> []) or FFlushInFlight then
    begin
      FPending[AChannel] := LFrame;
      Exit(hrvDeferredBuffered);
    end;

    FPending[AChannel] := Default(THbStampedFrame<T>);
    FCommitted[AChannel] := LFrame;
    Result := hrvAppliedImmediate;
  finally
    FLock.Leave;
  end;
end;

function THbReconcileGuard<T>.TryGetCommitted(AChannel: THbReconcileChannel;
  out AFrame: THbStampedFrame<T>): Boolean;
begin
  FLock.Enter;
  try
    Result := FCommitted[AChannel].HasValue;
    if Result then AFrame := FCommitted[AChannel] else AFrame := Default(THbStampedFrame<T>);
  finally FLock.Leave; end;
end;

function THbReconcileGuard<T>.TryGetPending(AChannel: THbReconcileChannel;
  out AFrame: THbStampedFrame<T>): Boolean;
begin
  FLock.Enter;
  try
    Result := (not FDisposed) and FPending[AChannel].HasValue;
    if Result then AFrame := FPending[AChannel] else AFrame := Default(THbStampedFrame<T>);
  finally FLock.Leave; end;
end;

function THbReconcileGuard<T>.TryBeginFlush(ANowTickMs: UInt64;
  out AFrames: TArray<THbStampedFrame<T>>): Boolean;
var
  Ch: THbReconcileChannel;
  LCount: Integer;
begin
  SetLength(AFrames, 0);
  FLock.Enter;
  try
    if FDisposed or FFlushInFlight or
       (ComputeActiveLockFlagsLocked(ANowTickMs) <> []) then
      Exit(False);

    LCount := 0;
    for Ch := Low(THbReconcileChannel) to High(THbReconcileChannel) do
      if FPending[Ch].HasValue then
        Inc(LCount);

    if LCount = 0 then
      Exit(False);

    SetLength(AFrames, LCount);
    LCount := 0;
    for Ch := Low(THbReconcileChannel) to High(THbReconcileChannel) do
    begin
      if FPending[Ch].HasValue then
      begin
        AFrames[LCount] := FPending[Ch];
        FPending[Ch] := Default(THbStampedFrame<T>);
        Inc(LCount);
      end;
    end;

    FFlushInFlight := True;
    Result := True;
  finally
    FLock.Leave;
  end;
end;

procedure THbReconcileGuard<T>.FinishFrameFlush(
  const AFrames: TArray<THbStampedFrame<T>>; ACommit: Boolean);
var
  I: Integer;
  F: THbStampedFrame<T>;
begin
  FLock.Enter;
  try
    FFlushInFlight := False;
    if FDisposed then Exit;
    for I := 0 to High(AFrames) do
    begin
      F := AFrames[I];
      if not F.HasValue then Continue;
      if ACommit and ((not FCommitted[F.Channel].HasValue) or
         F.Watermark.IsAtLeast(FCommitted[F.Channel].Watermark)) then
        FCommitted[F.Channel] := F
      else if (not ACommit) and ((not FPending[F.Channel].HasValue) or
         F.Watermark.IsNewerThan(FPending[F.Channel].Watermark)) then
        FPending[F.Channel] := F;
    end;
  finally FLock.Leave; end;
end;

procedure THbReconcileGuard<T>.CommitFlush(const AFlushedFrames: TArray<THbStampedFrame<T>>);
begin
  FinishFrameFlush(AFlushedFrames, True);
end;

procedure THbReconcileGuard<T>.AbortFlush(const AFlushedFrames: TArray<THbStampedFrame<T>>);
begin
  FinishFrameFlush(AFlushedFrames, False);
end;

function THbReconcileGuard<T>.IsFlushInFlight: Boolean;
begin
  FLock.Enter;
  try Result := FFlushInFlight; finally FLock.Leave; end;
end;

function THbReconcileGuard<T>.TryValidateReceipt(
  const AReceipt: THbRemoteReceipt<T>; out AVerdict: THbReceiptVerdict): Boolean;
var
  Key: string;
  St: TEntityState;
begin
  FLock.Enter;
  try Result := ValidateReceiptLocked(AReceipt, Key, St, AVerdict); finally FLock.Leave; end;
end;

function THbReconcileGuard<T>.SubmitRemoteReceipt(
  const AReceipt: THbRemoteReceipt<T>; ANowTickMs: UInt64): THbReceiptVerdict;
var
  Key: string;
  St: TEntityState;
begin
  FLock.Enter;
  try
    if FDisposed then Exit(rvDisposed);
    if not AReceipt.Stamp.IsValid then Exit(rvConflictRejected);
    if AReceipt.IsCancelled then
    begin
      CancelEntityEpochLocked(AReceipt.Stamp.EntityId, AReceipt.Stamp.Epoch);
      Exit(rvCancelled);
    end;
    if not ValidateReceiptLocked(AReceipt, Key, St, Result) then
      Exit;
    if (AReceipt.Channel = hrcLiveObservation) and
       ((ComputeActiveLockFlagsLocked(ANowTickMs) <> []) or FFlushInFlight) then
    begin
      St.PendingReceipt := AReceipt;
      St.HasPending := True;
      FEntities.AddOrSetValue(Key, St);
      Exit(rvDeferredLocked);
    end;
    if AReceipt.Channel = hrcLiveObservation then
    begin
      St.CommittedReceipt := AReceipt;
      St.HasCommitted := True;
      St.Epoch := AReceipt.Stamp.Epoch;
      St.Revision := AReceipt.Stamp.Revision;
      St.HasPending := False;
      St.PendingReceipt := Default(THbRemoteReceipt<T>);
      FEntities.AddOrSetValue(Key, St);
    end;
    Result := rvApplied;
  finally
    FLock.Leave;
  end;
end;

procedure THbReconcileGuard<T>.AdvanceLocalEntityState(const AEntityId: string;
  AEpoch, ARevision: Int64; const APayload: T);
var
  Key: string;
  St: TEntityState;
begin
  if Trim(AEntityId) = '' then Exit;
  FLock.Enter;
  try
    if FDisposed then Exit;
    St := GetEntityStateLocked(AEntityId, Key);
    St.Epoch := AEpoch;
    St.Revision := ARevision;
    St.HasCommitted := True;
    St.CommittedReceipt := THbRemoteReceipt<T>.Create(
      THbConcurrencyStamp.Create(AEntityId, AEpoch, ARevision, ARevision),
      hrcLiveObservation, APayload, 0, False);
    FEntities.AddOrSetValue(Key, St);
  finally
    FLock.Leave;
  end;
end;

procedure THbReconcileGuard<T>.CancelEntityEpoch(const AEntityId: string; AEpoch: Int64);
begin
  if Trim(AEntityId) = '' then Exit;
  FLock.Enter;
  try
    CancelEntityEpochLocked(AEntityId, AEpoch);
  finally FLock.Leave; end;
end;

function THbReconcileGuard<T>.TryBeginReceiptFlush(ANowTickMs: UInt64;
  out AReceipts: TArray<THbRemoteReceipt<T>>): Boolean;
var
  List: TList<THbRemoteReceipt<T>>;
  Keys: TArray<string>;
  K: string;
  St: TEntityState;
begin
  SetLength(AReceipts, 0);
  List := TList<THbRemoteReceipt<T>>.Create;
  try
    FLock.Enter;
    try
      if FDisposed or FFlushInFlight or (ComputeActiveLockFlagsLocked(ANowTickMs) <> []) then
        Exit(False);
      Keys := FEntities.Keys.ToArray;
      for K in Keys do
        if FEntities.TryGetValue(K, St) and St.HasPending then
        begin
          List.Add(St.PendingReceipt);
          St.HasPending := False;
          St.PendingReceipt := Default(THbRemoteReceipt<T>);
          FEntities.AddOrSetValue(K, St);
        end;
      if List.Count = 0 then Exit(False);
      FFlushInFlight := True;
      AReceipts := List.ToArray;
      Result := True;
    finally
      FLock.Leave;
    end;
  finally
    List.Free;
  end;
end;

procedure THbReconcileGuard<T>.FinishReceiptFlush(
  const AReceipts: TArray<THbRemoteReceipt<T>>; ACommit: Boolean;
  out AAppliedCount, ARejectedCount: Integer);
var
  I: Integer;
  R: THbRemoteReceipt<T>;
  Key: string;
  St: TEntityState;
  Verdict: THbReceiptVerdict;
begin
  AAppliedCount := 0;
  ARejectedCount := 0;
  FLock.Enter;
  try
    FFlushInFlight := False;
    if FDisposed then
    begin
      ARejectedCount := Length(AReceipts);
      Exit;
    end;
    for I := 0 to High(AReceipts) do
    begin
      R := AReceipts[I];
      if not R.HasValue then Continue;
      if ValidateReceiptLocked(R, Key, St, Verdict) then
      begin
        if ACommit then
        begin
          St.CommittedReceipt := R;
          St.HasCommitted := True;
          St.Epoch := R.Stamp.Epoch;
          St.Revision := R.Stamp.Revision;
        end
        else
        begin
          St.PendingReceipt := R;
          St.HasPending := True;
        end;
        FEntities.AddOrSetValue(Key, St);
        Inc(AAppliedCount);
      end
      else
        Inc(ARejectedCount);
    end;
  finally
    FLock.Leave;
  end;
end;

procedure THbReconcileGuard<T>.CommitReceiptFlush(
  const AReceipts: TArray<THbRemoteReceipt<T>>; out AAppliedCount, ARejectedCount: Integer);
begin
  FinishReceiptFlush(AReceipts, True, AAppliedCount, ARejectedCount);
end;

procedure THbReconcileGuard<T>.AbortReceiptFlush(
  const AReceipts: TArray<THbRemoteReceipt<T>>);
var
  LDummyApplied, LDummyRejected: Integer;
begin
  FinishReceiptFlush(AReceipts, False, LDummyApplied, LDummyRejected);
end;

function THbReconcileGuard<T>.TryGetEntityCommitted(const AEntityId: string;
  out AReceipt: THbRemoteReceipt<T>): Boolean;
var
  Key: string;
  St: TEntityState;
begin
  FLock.Enter;
  try
    St := GetEntityStateLocked(AEntityId, Key);
    Result := St.HasCommitted;
    if Result then AReceipt := St.CommittedReceipt else AReceipt := Default(THbRemoteReceipt<T>);
  finally FLock.Leave; end;
end;

function THbReconcileGuard<T>.TryGetEntityPending(const AEntityId: string;
  out AReceipt: THbRemoteReceipt<T>): Boolean;
var
  Key: string;
  St: TEntityState;
begin
  FLock.Enter;
  try
    St := GetEntityStateLocked(AEntityId, Key);
    Result := (not FDisposed) and St.HasPending;
    if Result then AReceipt := St.PendingReceipt else AReceipt := Default(THbRemoteReceipt<T>);
  finally FLock.Leave; end;
end;

{ THbPrimaryAnchorLock }

constructor THbPrimaryAnchorLock.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FSlots := TDictionary<string, TRect>.Create;
end;

destructor THbPrimaryAnchorLock.Destroy;
begin
  FSlots.Free; FLock.Free;
  inherited Destroy;
end;

procedure THbPrimaryAnchorLock.LockSlot(const ASlotId: string; const ABounds: TRect);
var
  LKey: string;
begin
  LKey := Trim(ASlotId);
  if LKey = '' then
    raise EArgumentException.Create('THbPrimaryAnchorLock.LockSlot: SlotId cannot be empty.');
  FLock.Enter;
  try FSlots.AddOrSetValue(LKey, ABounds); finally FLock.Leave; end;
end;

function THbPrimaryAnchorLock.IsSlotLocked(const ASlotId: string): Boolean;
begin
  FLock.Enter;
  try Result := FSlots.ContainsKey(Trim(ASlotId)); finally FLock.Leave; end;
end;

function THbPrimaryAnchorLock.TryGetLockedBounds(const ASlotId: string;
  out ABounds: TRect): Boolean;
begin
  FLock.Enter;
  try Result := FSlots.TryGetValue(Trim(ASlotId), ABounds); finally FLock.Leave; end;
end;

function THbPrimaryAnchorLock.VerifyZeroShift(const ASlotId: string;
  const ACurrentBounds: TRect; out ADelta: TRect): Boolean;
var
  LLocked: TRect;
begin
  ADelta := Rect(0, 0, 0, 0);
  FLock.Enter;
  try
    if not FSlots.TryGetValue(Trim(ASlotId), LLocked) then Exit(False);
    ADelta := Rect(ACurrentBounds.Left - LLocked.Left, ACurrentBounds.Top - LLocked.Top,
      ACurrentBounds.Right - LLocked.Right, ACurrentBounds.Bottom - LLocked.Bottom);
    Result := (ADelta.Left = 0) and (ADelta.Top = 0) and (ADelta.Right = 0) and (ADelta.Bottom = 0);
  finally FLock.Leave; end;
end;

procedure THbPrimaryAnchorLock.UnlockSlot(const ASlotId: string);
begin
  FLock.Enter;
  try FSlots.Remove(Trim(ASlotId)); finally FLock.Leave; end;
end;

procedure THbPrimaryAnchorLock.Clear;
begin
  FLock.Enter;
  try FSlots.Clear; finally FLock.Leave; end;
end;

{ THbPendingEditGuard }

constructor THbPendingEditGuard.Create(ADebounceMs: UInt64;
  const ASourceId: string; const AOnFlush: THbPendingEditFlushProc);
begin
  inherited Create;
  FGuard := THbReconcileGuard<string>.Create(ADebounceMs);
  FSourceId := Trim(ASourceId);
  if FSourceId = '' then
    FSourceId := 'pending.edit';
  FOnFlush := AOnFlush;
  FHasDirty := False;
  FIsImeComposing := False;
end;

destructor THbPendingEditGuard.Destroy;
begin
  if Assigned(FImeLease) then
  begin
    FImeLease.ReleaseLease;
    FImeLease := nil;
  end;
  if Assigned(FGuard) then
    FGuard.Dispose;
  FGuard := nil;
  inherited Destroy;
end;

function THbPendingEditGuard.GetDebounceMs: UInt64;
begin
  Result := FGuard.QuietWindowMs;
end;

procedure THbPendingEditGuard.SetDebounceMs(Value: UInt64);
begin
  FGuard.QuietWindowMs := Value;
end;

function THbPendingEditGuard.GetController: IHbReconcileLockController;
begin
  Result := FGuard;
end;

procedure THbPendingEditGuard.SetImeComposing(AComposing: Boolean);
begin
  FIsImeComposing := AComposing;
  if AComposing then
  begin
    if (FImeLease = nil) or (not FImeLease.IsActive) then
      FImeLease := FGuard.AcquireLock(FSourceId, hlfImeComposing);
  end
  else if FImeLease <> nil then
  begin
    FImeLease.ReleaseLease;
    FImeLease := nil;
  end;
end;

function THbPendingEditGuard.DoFlush(AReason: THbPendingEditFlushReason;
  out AFlush: THbPendingEditFlushResult): Boolean;
var
  LAccepted: Boolean;
begin
  AFlush := Default(THbPendingEditFlushResult);
  if (not FHasDirty) or (Trim(FOriginalTargetId) = '') then
    Exit(False);

  LAccepted := True;
  if Assigned(FOnFlush) then
    FOnFlush(FOriginalTargetId, FPendingText, AReason, LAccepted);

  if not LAccepted then
    Exit(False);

  AFlush.Flushed := True;
  AFlush.TargetId := FOriginalTargetId;
  AFlush.FlushedText := FPendingText;
  AFlush.Reason := AReason;
  FHasDirty := False;
  FPendingText := '';
  Result := True;
end;

procedure THbPendingEditGuard.NotifyTextChanged(const ATargetId, AText: string;
  ANowTickMs: UInt64);
var
  LDummy: THbPendingEditFlushResult;
begin
  NotifyTextChanged(ATargetId, AText, ANowTickMs, LDummy);
end;

procedure THbPendingEditGuard.NotifyTextChanged(const ATargetId, AText: string;
  ANowTickMs: UInt64; out APreFlush: THbPendingEditFlushResult);
var
  LCleanTarget: string;
begin
  APreFlush := Default(THbPendingEditFlushResult);
  LCleanTarget := Trim(ATargetId);
  if FHasDirty and (not SameText(FOriginalTargetId, LCleanTarget)) then
    DoFlush(pefrTargetSwitch, APreFlush);

  FOriginalTargetId := LCleanTarget;
  FPendingText := AText;
  FHasDirty := True;
  FGuard.NotifyEditorDirty(ANowTickMs);
end;

function THbPendingEditGuard.SwitchTarget(const ANewTargetId: string;
  ANowTickMs: UInt64; out AFlush: THbPendingEditFlushResult): Boolean;
var
  LCleanTarget: string;
begin
  AFlush := Default(THbPendingEditFlushResult);
  LCleanTarget := Trim(ANewTargetId);
  if FHasDirty and (not SameText(FOriginalTargetId, LCleanTarget)) then
  begin
    // Fail-closed: if flushing the old target is rejected, keep pending text bound
    // to FOriginalTargetId so a later flush can never contaminate ANewTargetId.
    if not DoFlush(pefrTargetSwitch, AFlush) then
      Exit(False);
    FOriginalTargetId := LCleanTarget;
    Exit(True);
  end;
  FOriginalTargetId := LCleanTarget;
  Result := True;
end;

function THbPendingEditGuard.TryFlushIfIdle(ANowTickMs: UInt64;
  out AFlush: THbPendingEditFlushResult): Boolean;
begin
  AFlush := Default(THbPendingEditFlushResult);
  if not FHasDirty then
    Exit(False);
  if FGuard.ActiveLockFlags(ANowTickMs) <> [] then
    Exit(False);
  Result := DoFlush(pefrIdleDebounce, AFlush);
end;

function THbPendingEditGuard.FlushNow(ANowTickMs: UInt64;
  out AFlush: THbPendingEditFlushResult; AForceDuringIme: Boolean): Boolean;
begin
  AFlush := Default(THbPendingEditFlushResult);
  if not FHasDirty then
    Exit(False);
  if FIsImeComposing and (not AForceDuringIme) then
    Exit(False);
  Result := DoFlush(pefrExplicitFlush, AFlush);
end;

end.
