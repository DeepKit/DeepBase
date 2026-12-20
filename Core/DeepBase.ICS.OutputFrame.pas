{ ============================================================================
  DeepBase.ICS.OutputFrame - OutputRev & Atomic Stop-and-Freeze Contract

  Version: 1.0 (DEEPBASE-ICS-W3.5, Delphi 13.1 Win64 / Cross-Platform RTL)
  Description: Pure RTL narrow contract for streaming output frames:
               - Monotonic TIcsOutputRev per owner instance
               - Four orthogonal axes: Frozen, Completeness, Accepted, Executable
               - Single atomic StopAndFreeze linearization point with TMonitor
                 lease timeout guard (returns frLeaseTimeout instead of deadlock)
  ============================================================================ }

unit DeepBase.ICS.OutputFrame;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  DeepBase.EHAI.Types;

type
  TIcsOutputRev = type UInt64;

  TIcsOutputCompleteness = (
    ocUnknown,
    ocPartial,
    ocComplete,
    ocTruncated
  );

  TIcsOutputAcceptance = (
    oaNotReviewed,
    oaAccepted,
    oaRejected
  );

  TIcsOutputFrameId = record
    Target: TEhaiTargetIdentity;
    InputRevision: TEhaiRevisionStamp;
    OutputRev: TIcsOutputRev;
    class function Create(const ATarget: TEhaiTargetIdentity;
      const AInputRev: TEhaiRevisionStamp;
      AOutputRev: TIcsOutputRev): TIcsOutputFrameId; static;
    function IsValid: Boolean;
    function SameFrame(const AOther: TIcsOutputFrameId): Boolean;
    function IsNewerRevForTarget(const AOther: TIcsOutputFrameId): Boolean;
  end;

  /// <summary>
  /// Output frame snapshot carrying four orthogonal state axes:
  /// Frozen, Completeness, Accepted, and Executable. None implies another.
  /// </summary>
  TIcsOutputFrame = record
    Id: TIcsOutputFrameId;
    Text: string;
    Completeness: TIcsOutputCompleteness;
    Accepted: TIcsOutputAcceptance;
    Frozen: Boolean;
    Executable: Boolean;
    function CanExecute: Boolean;
    function CloneSnapshot: TIcsOutputFrame;
  end;

  TIcsFreezeResult = (
    frFrozen,
    frAlreadyFrozen,
    frStaleRevision,
    frLeaseTimeout,
    frInvalidState
  );

  IIcsOutputFrameOwner = interface
    ['{7AAE8454-FD1A-444F-A15C-49462D6059BD}']
    function BeginNewStream(const ATarget: TEhaiTargetIdentity;
      const AInputRev: TEhaiRevisionStamp): TIcsOutputFrameId;
    function TryAppendChunk(const AId: TIcsOutputFrameId;
      const AChunk: string): Boolean;
    function MarkStreamCompleteness(const AId: TIcsOutputFrameId;
      ACompleteness: TIcsOutputCompleteness): Boolean;
    function SetAcceptance(const AId: TIcsOutputFrameId;
      AAcceptance: TIcsOutputAcceptance): Boolean;
    function SetExecutable(const AId: TIcsOutputFrameId;
      AExecutable: Boolean): Boolean;
    function StopAndFreeze(const AId: TIcsOutputFrameId;
      out AFrame: TIcsOutputFrame): TIcsFreezeResult;
    function TryGetSnapshot(const AId: TIcsOutputFrameId;
      out AFrame: TIcsOutputFrame): Boolean;
  end;

  /// <summary>
  /// Serialized frame owner using TMonitor timed acquisition so contended
  /// stop/freeze calls surface frLeaseTimeout instead of deadlocking.
  /// </summary>
  TIcsSerializedFrameOwner = class(TInterfacedObject, IIcsOutputFrameOwner)
  private
    FLock: TObject;
    FAcquireTimeoutMs: Cardinal;
    FNextOutputRev: TIcsOutputRev;
    FHasActive: Boolean;
    FActiveFrame: TIcsOutputFrame;
    function TryEnterLock: Boolean;
    procedure LeaveLock;
  public
    constructor Create(AAcquireTimeoutMs: Cardinal = 2000);
    destructor Destroy; override;
    function BeginNewStream(const ATarget: TEhaiTargetIdentity;
      const AInputRev: TEhaiRevisionStamp): TIcsOutputFrameId;
    function TryAppendChunk(const AId: TIcsOutputFrameId;
      const AChunk: string): Boolean;
    function MarkStreamCompleteness(const AId: TIcsOutputFrameId;
      ACompleteness: TIcsOutputCompleteness): Boolean;
    function SetAcceptance(const AId: TIcsOutputFrameId;
      AAcceptance: TIcsOutputAcceptance): Boolean;
    function SetExecutable(const AId: TIcsOutputFrameId;
      AExecutable: Boolean): Boolean;
    function StopAndFreeze(const AId: TIcsOutputFrameId;
      out AFrame: TIcsOutputFrame): TIcsFreezeResult;
    function TryGetSnapshot(const AId: TIcsOutputFrameId;
      out AFrame: TIcsOutputFrame): Boolean;
    /// <summary>
    /// Acquires/releases the internal monitor for deterministic contention tests.
    /// Must be paired on the same thread.
    /// </summary>
    function TryHoldExclusiveLease(ATimeoutMs: Cardinal): Boolean;
    procedure ReleaseExclusiveLease;
    property AcquireTimeoutMs: Cardinal read FAcquireTimeoutMs;
  end;

implementation

uses
  System.SyncObjs;

{ TIcsOutputFrameId }

class function TIcsOutputFrameId.Create(const ATarget: TEhaiTargetIdentity;
  const AInputRev: TEhaiRevisionStamp;
  AOutputRev: TIcsOutputRev): TIcsOutputFrameId;
begin
  Result.Target := ATarget;
  Result.InputRevision := AInputRev;
  Result.OutputRev := AOutputRev;
end;

function TIcsOutputFrameId.IsValid: Boolean;
begin
  Result := Target.IsValid and
            InputRevision.IsValid and
            InputRevision.Target.SameTarget(Target) and
            (UInt64(OutputRev) > 0);
end;

function TIcsOutputFrameId.SameFrame(const AOther: TIcsOutputFrameId): Boolean;
begin
  if (not IsValid) or (not AOther.IsValid) then
    Exit(False);
  Result := Target.SameTarget(AOther.Target) and
            InputRevision.SameRevision(AOther.InputRevision) and
            (UInt64(OutputRev) = UInt64(AOther.OutputRev));
end;

function TIcsOutputFrameId.IsNewerRevForTarget(
  const AOther: TIcsOutputFrameId): Boolean;
begin
  if (not IsValid) or (not AOther.IsValid) then
    Exit(False);
  Result := Target.SameTarget(AOther.Target) and
            (UInt64(OutputRev) > UInt64(AOther.OutputRev));
end;

{ TIcsOutputFrame }

function TIcsOutputFrame.CanExecute: Boolean;
begin
  // Require all four orthogonal axes explicitly: Frozen, ocComplete, oaAccepted, Executable.
  Result := Frozen and
            (Completeness = ocComplete) and
            (Accepted = oaAccepted) and
            Executable;
end;

function TIcsOutputFrame.CloneSnapshot: TIcsOutputFrame;
begin
  Result := Self;
  UniqueString(Result.Text);
end;

{ TIcsSerializedFrameOwner }

constructor TIcsSerializedFrameOwner.Create(AAcquireTimeoutMs: Cardinal);
begin
  inherited Create;
  FLock := TObject.Create;
  FAcquireTimeoutMs := AAcquireTimeoutMs;
  FNextOutputRev := 0;
  FHasActive := False;
  FActiveFrame := Default(TIcsOutputFrame);
end;

destructor TIcsSerializedFrameOwner.Destroy;
begin
  FLock.Free;
  inherited Destroy;
end;

function TIcsSerializedFrameOwner.TryEnterLock: Boolean;
begin
  Result := TMonitor.Enter(FLock, FAcquireTimeoutMs);
end;

procedure TIcsSerializedFrameOwner.LeaveLock;
begin
  TMonitor.Exit(FLock);
end;

function TIcsSerializedFrameOwner.BeginNewStream(
  const ATarget: TEhaiTargetIdentity;
  const AInputRev: TEhaiRevisionStamp): TIcsOutputFrameId;
var
  NextRev: UInt64;
begin
  if (not ATarget.IsValid) or (not AInputRev.IsValid) or
     (not AInputRev.Target.SameTarget(ATarget)) then
    raise EArgumentException.Create('BeginNewStream requires valid matching Target and InputRevision.');
  if not TryEnterLock then
    raise EInvalidOpException.Create('BeginNewStream timed out acquiring frame owner lock.');
  try
    NextRev := UInt64(FNextOutputRev) + 1;
    FNextOutputRev := TIcsOutputRev(NextRev);
    Result := TIcsOutputFrameId.Create(ATarget, AInputRev, FNextOutputRev);
    FActiveFrame := Default(TIcsOutputFrame);
    FActiveFrame.Id := Result;
    FActiveFrame.Text := '';
    FActiveFrame.Completeness := ocUnknown;
    FActiveFrame.Accepted := oaNotReviewed;
    FActiveFrame.Frozen := False;
    FActiveFrame.Executable := False;
    FHasActive := True;
  finally
    LeaveLock;
  end;
end;

function TIcsSerializedFrameOwner.TryAppendChunk(const AId: TIcsOutputFrameId;
  const AChunk: string): Boolean;
var
  LocalCopy: string;
begin
  if not AId.IsValid then
    Exit(False);
  LocalCopy := AChunk;
  UniqueString(LocalCopy);
  if not TryEnterLock then
    Exit(False);
  try
    if (not FHasActive) or FActiveFrame.Frozen or
       (not FActiveFrame.Id.SameFrame(AId)) then
      Exit(False);
    FActiveFrame.Text := FActiveFrame.Text + LocalCopy;
    UniqueString(FActiveFrame.Text);
    Result := True;
  finally
    LeaveLock;
  end;
end;

function TIcsSerializedFrameOwner.MarkStreamCompleteness(
  const AId: TIcsOutputFrameId; ACompleteness: TIcsOutputCompleteness): Boolean;
begin
  if not AId.IsValid then
    Exit(False);
  if not TryEnterLock then
    Exit(False);
  try
    if (not FHasActive) or FActiveFrame.Frozen or
       (not FActiveFrame.Id.SameFrame(AId)) then
      Exit(False);
    FActiveFrame.Completeness := ACompleteness;
    Result := True;
  finally
    LeaveLock;
  end;
end;

function TIcsSerializedFrameOwner.SetAcceptance(const AId: TIcsOutputFrameId;
  AAcceptance: TIcsOutputAcceptance): Boolean;
begin
  if not AId.IsValid then
    Exit(False);
  if not TryEnterLock then
    Exit(False);
  try
    if (not FHasActive) or FActiveFrame.Frozen or
       (not FActiveFrame.Id.SameFrame(AId)) then
      Exit(False);
    FActiveFrame.Accepted := AAcceptance;
    Result := True;
  finally
    LeaveLock;
  end;
end;

function TIcsSerializedFrameOwner.SetExecutable(const AId: TIcsOutputFrameId;
  AExecutable: Boolean): Boolean;
begin
  if not AId.IsValid then
    Exit(False);
  if not TryEnterLock then
    Exit(False);
  try
    if (not FHasActive) or FActiveFrame.Frozen or
       (not FActiveFrame.Id.SameFrame(AId)) then
      Exit(False);
    FActiveFrame.Executable := AExecutable;
    Result := True;
  finally
    LeaveLock;
  end;
end;

function TIcsSerializedFrameOwner.StopAndFreeze(const AId: TIcsOutputFrameId;
  out AFrame: TIcsOutputFrame): TIcsFreezeResult;
begin
  AFrame := Default(TIcsOutputFrame);
  if not AId.IsValid then
    Exit(frInvalidState);
  if not TryEnterLock then
    Exit(frLeaseTimeout);
  try
    if not FHasActive then
      Exit(frInvalidState);
    if not FActiveFrame.Id.SameFrame(AId) then
      Exit(frStaleRevision);
    if FActiveFrame.Frozen then
    begin
      AFrame := FActiveFrame.CloneSnapshot;
      Exit(frAlreadyFrozen);
    end;
    FActiveFrame.Frozen := True;
    AFrame := FActiveFrame.CloneSnapshot;
    Result := frFrozen;
  finally
    LeaveLock;
  end;
end;

function TIcsSerializedFrameOwner.TryGetSnapshot(const AId: TIcsOutputFrameId;
  out AFrame: TIcsOutputFrame): Boolean;
begin
  AFrame := Default(TIcsOutputFrame);
  if not AId.IsValid then
    Exit(False);
  if not TryEnterLock then
    Exit(False);
  try
    if (not FHasActive) or (not FActiveFrame.Id.SameFrame(AId)) then
      Exit(False);
    AFrame := FActiveFrame.CloneSnapshot;
    Result := True;
  finally
    LeaveLock;
  end;
end;

function TIcsSerializedFrameOwner.TryHoldExclusiveLease(
  ATimeoutMs: Cardinal): Boolean;
begin
  Result := TMonitor.Enter(FLock, ATimeoutMs);
end;

procedure TIcsSerializedFrameOwner.ReleaseExclusiveLease;
begin
  TMonitor.Exit(FLock);
end;

end.
