{ ============================================================================
  DeepBase.Judge.Service - Request lifecycle for provider judging results

  Responsibilities (WP1): correlate requests to observations, cancel and
  retry generations, and isolate stale responses so that a late answer can
  never overwrite the current result after the judged object was revised,
  the account/scope switched, or the request was cancelled.

  Two freshness notions are deliberately separated (R1-01 / BUG-474):
  - recorded freshness (Observation.Stale): set once at completion time from
    the state visible then; kept for audit, never overwritten.
  - current adoptability (JudgeCurrentLink): re-checked on every read against
    the live generation / input identity / context. Only an observation that
    passes BOTH may be returned by LatestFresh, so a later cancel, account or
    version switch, or a newer generation immediately hides an old answer.
    Audit stays fully recoverable through ObservationsSnapshot.

  Lock discipline (R1-07 / BUG-480): external calls (provider Submit/Cancel)
  never run while FLock is held. A provider that calls back into the service
  (or waits for the calling thread) cannot deadlock. Submit blocks ONLY its
  own caller while the answer is awaited; other threads stay responsive.

  Timeout responsibility: TimeoutMs is carried verbatim in the request and
  enforced by the provider adapter (the transport owner). The service does
  not abort a synchronous provider call and does not add a second timeout.

  Registry lifecycle: the audit ring (FObservations) is bounded; the
  generation / registration / cancelled sets are kept to the same lifetime -
  an entry survives only while its request id still has observations inside
  the ring or a submit in flight.

  Authorization is NOT decided here: the service only records observations
  (machine inform). The product-side domain gate (IDbJudgeDomainGate) decides
  what may happen, per HB planning §1 and C-1/C-2.
  ============================================================================ }

unit DeepBase.Judge.Service;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.SyncObjs,
  DeepBase.EHAI.Types,
  DeepBase.Judge.Types,
  DeepBase.Judge.Provider;

type
  TDbJudgeService = class
  private
    FProvider: IDbJudgeProvider;
    FLock: TCriticalSection;
    FGenerations: TDictionary<string, Integer>;
    FRegistered: TDictionary<string, TDbJudgeRequest>;
    FCancelled: TStringList;
    FObservations: TList<TDbJudgeObservation>;
    FInFlight: TDictionary<string, Integer>;
    /// Keyed by request id AND generation: two submissions that share a
    /// request id (retry / parallel overlap) each own their own cancel handle.
    /// A completed generation removes ONLY its own entry, so a later
    /// RegisterProvider cannot make a finished submit look like the owner of a
    /// still-running one (R3-C / J06).
    ///
    /// R4-C / S03: the composite key is LENGTH-PREFIXED, not delimiter-joined.
    /// Splitting on the first '#' mis-parsed a request id that legitimately
    /// contains '#' ('request#part'): the wrong entry was deleted and the real
    /// owner was missed. Encoding the request id length in front makes the
    /// split unambiguous for ANY id, so registration, eviction and cancel all
    /// resolve the same entry.
    FInFlightProviders: TDictionary<string, IDbJudgeProvider>;
    /// R4-B / S02: monotonically increasing per-service submission counter.
    /// The per-request-id generation number is REUSABLE - after eviction it
    /// restarts at 1 - so it cannot identify "this very submission". A cached
    /// observation from an evicted generation used to look current again once
    /// the same id was retried, because (id, generation) collided. The submit
    /// sequence never repeats inside a service instance, so an old copy can
    /// never match a newer registration.
    FSubmitSeq: Integer;
    /// Live submit sequence per request id (R4-B). Same lifetime as
    /// FRegistered: present only while that id owns observations in the bounded
    /// ring or has a submit in flight, so the map cannot outgrow the ring.
    FSubmitSeqById: TDictionary<string, Integer>;
    /// R4-B / S01: this service instance's own identity, stamped onto every
    /// observation it produces. A cached copy handed to a DIFFERENT service
    /// (same request id / input / generation) used to satisfy that service's
    /// own registry check and look current. The producing instance id makes
    /// such a borrow fail closed.
    FServiceInstanceId: Integer;
    FMaxObservations: Integer;
    FObsSeq: Integer;
    function NextObservationId: string;
    function CurrentGeneration(const ARequestId: string): Integer;
    procedure BumpGeneration(const ARequestId: string);
    procedure IncInFlight(const ARequestId: string);
    procedure DecInFlight(const ARequestId: string);
    procedure TrimRegistry;
    function JudgeStale(const ARequest: TDbJudgeRequest; AGeneration: Integer;
      out AReason: string): Boolean;
    function JudgeCurrentLink(const AObservation: TDbJudgeObservation;
      out AReason: string): Boolean;
  public
    constructor Create(AMaxObservations: Integer = 1024);
    destructor Destroy; override;

    procedure RegisterProvider(const AProvider: IDbJudgeProvider);
    function GetProvider: IDbJudgeProvider;

    /// Refresh the registered snapshot for an in-flight request (object
    /// revision, version bump, account/scope switch) WITHOUT bumping the
    /// generation: late answers are isolated by version/drift comparison.
    procedure UpdateContext(const ARequestId: string;
      const AContext: TEhaiContextBinding; const AInput: TDbJudgeInputRef);

    /// Explicit cancel: bumps the generation so in-flight answers become
    /// stale, and forwards a best-effort hint to the provider. The provider
    /// call happens outside the service lock (R1-07).
    procedure Cancel(const ARequestId: string);

    /// Submit through the registered provider and record the observation.
    /// A request without a provider yields a jsTransportError observation
    /// (no judgement claim) rather than raising.
    function Submit(const ARequest: TDbJudgeRequest): TDbJudgeObservation;

    /// Latest CURRENTLY ADOPTABLE observation for a request id: fresh at
    /// recording time AND still linked to the live generation, input
    /// identity and context. A stale, superseded, cancelled or context-
    /// drifted answer is never returned, however fresh it once looked.
    /// Whether the returned observation carries adoptable content is still
    /// Result.IsOk plus the domain gate - freshness is a lifecycle fact.
    /// The audit trail stays complete through ObservationsSnapshot.
    function LatestFresh(const ARequestId: string;
      out AObservation: TDbJudgeObservation): Boolean; overload;
    function LatestFresh(const ARequestId: string;
      out AObservation: TDbJudgeObservation; out AReason: string): Boolean; overload;

    /// Verifies whether a given observation is still the CURRENTLY ADOPTABLE
    /// one, using the same live link rules as LatestFresh plus the explicit
    /// cancel mark (R2-A / BUG-483). A caller holding a cached copy - e.g. a
    /// product-side domain gate reached through an exported reference - must
    /// consult this before acting on it: the recorded Stale flag alone cannot
    /// prove the observation is still current.
    function IsCurrentAdoptable(const AObservation: TDbJudgeObservation;
      out AReason: string): Boolean;

    /// Full audit trail including stale observations (bounded ring). Every
    /// returned record is a deep copy: mutating an export cannot rewrite
    /// service history (R1-03).
    function ObservationsSnapshot: TArray<TDbJudgeObservation>;

    /// Historical counts (recorded flags), for audit accounting. For
    /// adoptability use LatestFresh.
    function FreshCount(const ARequestId: string): Integer;
    function StaleCount(const ARequestId: string): Integer;
    function WasCancelled(const ARequestId: string): Boolean;
  end;

implementation

var
  /// R4-B / S01 + R5-C: process-wide instance counter. Constructors may run on
  /// several threads (the 32k-instance sample showed no collision, but that is
  /// a sample, not a proof), so the read-modify-write is serialized by an
  /// interlocked increment rather than a plain Inc. The counter is a pure
  /// identity source: the value is only ever compared for equality, never
  /// ordered, so wraparound cannot make two live instances share an id.
  GServiceInstanceCounter: Integer = 0;

{ ------------------------------------------------------------------ }
{ In-flight key encoding (R4-C / S03)                                  }
{ ------------------------------------------------------------------ }

/// Length-prefixed composite key for one in-flight generation.
///
/// R4-C / S03: the previous encoding joined request id and generation with
/// '#' and later split on the FIRST '#'. A request id that legitimately
/// contains '#' ('request#part') therefore decoded to the wrong request id:
/// TrimRegistry deleted an unrelated live entry and Cancel routed to the wrong
/// owner (audit reading owner=0 / unrelated=1). Prefixing the id with its
/// character length makes the split a pure function of the prefix, so any id
/// round-trips exactly.
function EncodeInFlightKey(const ARequestId: string; AGeneration: Integer): string;
begin
  Result := Format('%d:%s#%d', [Length(ARequestId), ARequestId, AGeneration]);
end;

/// Inverse of EncodeInFlightKey. Returns False for a malformed key instead of
/// guessing, so a bad entry is reported rather than silently mis-routed.
function TryDecodeInFlightKey(const AKey: string; out ARequestId: string;
  out AGeneration: Integer): Boolean;
var
  LSep, LLen: Integer;
begin
  ARequestId := '';
  AGeneration := 0;
  Result := False;
  LSep := Pos(':', AKey);
  if LSep <= 1 then
    Exit;
  if not TryStrToInt(Copy(AKey, 1, LSep - 1), LLen) or (LLen < 0) then
    Exit;
  // The id occupies exactly LLen characters right after the length prefix.
  if Length(AKey) < LSep + LLen + 1 then
    Exit;
  if AKey[LSep + LLen + 1] <> '#' then
    Exit;
  ARequestId := Copy(AKey, LSep + 1, LLen);
  Result := TryStrToInt(Copy(AKey, LSep + LLen + 2, MaxInt), AGeneration);
end;

{ TDbJudgeService }

constructor TDbJudgeService.Create(AMaxObservations: Integer);
begin
  inherited Create;
  FProvider := nil;
  FLock := TCriticalSection.Create;
  FGenerations := TDictionary<string, Integer>.Create;
  FRegistered := TDictionary<string, TDbJudgeRequest>.Create;
  // R5-C / T02b: the cancel mark must use the SAME request-identity rule as
  // the registration and in-flight dictionaries. TStringList defaults to a
  // case-INSENSITIVE comparison, so cancelling 'CASE' also marked 'case' as
  // cancelled and a legitimate current answer was refused. Explicit ordinal
  // comparison makes one rule everywhere.
  FCancelled := TStringList.Create;
  FCancelled.CaseSensitive := True;
  FObservations := TList<TDbJudgeObservation>.Create;
  FInFlight := TDictionary<string, Integer>.Create;
  FInFlightProviders := TDictionary<string, IDbJudgeProvider>.Create;
  FSubmitSeqById := TDictionary<string, Integer>.Create;
  FSubmitSeq := 0;
  // R4-B / S01 + R5-C: a process-wide counter hands every instance a distinct
  // id, so an observation produced by one service can never be validated
  // against another service's registry. Interlocked so concurrent
  // construction cannot hand the same id to two instances.
  FServiceInstanceId := TInterlocked.Increment(GServiceInstanceCounter);
  FMaxObservations := AMaxObservations;
  FObsSeq := 0;
end;

destructor TDbJudgeService.Destroy;
begin
  FInFlightProviders.Free;
  FSubmitSeqById.Free;
  FInFlight.Free;
  FObservations.Free;
  FCancelled.Free;
  FRegistered.Free;
  FGenerations.Free;
  FLock.Free;
  inherited;
end;

procedure TDbJudgeService.RegisterProvider(const AProvider: IDbJudgeProvider);
var
  LOldProvider: IDbJudgeProvider;
begin
  // R2-D / E12: the replaced provider's final release runs AFTER the service
  // lock is dropped. Releasing it inside the lock let a destructor callback
  // (provider finalization touching this service) block another thread that
  // was reading the service.
  LOldProvider := nil;
  FLock.Enter;
  try
    LOldProvider := FProvider;
    FProvider := AProvider;
  finally
    FLock.Leave;
  end;
  LOldProvider := nil;
end;

function TDbJudgeService.GetProvider: IDbJudgeProvider;
begin
  FLock.Enter;
  try
    Result := FProvider;
  finally
    FLock.Leave;
  end;
end;

function TDbJudgeService.NextObservationId: string;
begin
  // Caller holds the lock: concurrent submits must not collide on the id.
  Inc(FObsSeq);
  Result := Format('obs-%d-%s', [FObsSeq,
    FormatDateTime('yyyymmddhhnnsszzz', DbJudgeUtcNow)]);
end;

function TDbJudgeService.CurrentGeneration(const ARequestId: string): Integer;
begin
  if not FGenerations.TryGetValue(ARequestId, Result) then
    Result := 0;
end;

procedure TDbJudgeService.BumpGeneration(const ARequestId: string);
begin
  FGenerations.AddOrSetValue(ARequestId, CurrentGeneration(ARequestId) + 1);
end;

procedure TDbJudgeService.IncInFlight(const ARequestId: string);
var LValue: Integer;
begin
  if FInFlight.TryGetValue(ARequestId, LValue) then
    FInFlight[ARequestId] := LValue + 1
  else
    FInFlight.Add(ARequestId, 1);
end;

procedure TDbJudgeService.DecInFlight(const ARequestId: string);
var LValue: Integer;
begin
  if FInFlight.TryGetValue(ARequestId, LValue) then
    FInFlight[ARequestId] := LValue - 1;
end;

procedure TDbJudgeService.TrimRegistry;
// Caller holds the lock. Registry entries (generation / registration /
// cancelled) survive only while the request id still owns observations inside
// the bounded audit ring or has a submit in flight; otherwise they are
// dropped, so the lifecycle sets cannot outgrow the ring.
var
  LKeep: TDictionary<string, Boolean>;
  LIds: TArray<string>;
  LId: string;
  LDecodedId: string;
  LDecodedGen: Integer;
  I: Integer;
begin
  LKeep := TDictionary<string, Boolean>.Create;
  try
    for I := 0 to FObservations.Count - 1 do
      LKeep.AddOrSetValue(FObservations[I].Request.RequestId, True);
    for LId in FInFlight.Keys do
      if FInFlight[LId] > 0 then
        LKeep.AddOrSetValue(LId, True);

    LIds := FRegistered.Keys.ToArray;
    for LId in LIds do
      if not LKeep.ContainsKey(LId) then
        FRegistered.Remove(LId);

    // R4-B: the live submit sequence shares FRegistered's lifetime exactly, so
    // it is dropped by the same rule and cannot outgrow the ring either.
    LIds := FSubmitSeqById.Keys.ToArray;
    for LId in LIds do
      if not LKeep.ContainsKey(LId) then
        FSubmitSeqById.Remove(LId);

    LIds := FGenerations.Keys.ToArray;
    for LId in LIds do
      if not LKeep.ContainsKey(LId) then
        FGenerations.Remove(LId);

    LIds := FCancelled.ToStringArray;
    for LId in LIds do
      if not LKeep.ContainsKey(LId) then
        FCancelled.Delete(FCancelled.IndexOf(LId));

    // R2-D / E13: the cancel mark is the only lifecycle set an outside caller
    // can grow without ever submitting, so it must be bounded by the same
    // declared limit as the audit ring instead of growing without limit.
    while FCancelled.Count > FMaxObservations do
      FCancelled.Delete(0);

    LIds := FInFlight.Keys.ToArray;
    for LId in LIds do
      if FInFlight[LId] <= 0 then
        FInFlight.Remove(LId);

    // R3-C: the composite key is '<requestId>#<generation>'. A generation is
    // still live only while FInFlight still counts that request id; the
    // per-generation entry is dropped together with its own completion, so a
    // later provider swap cannot steal the ownership of a running submit.
    LIds := FInFlightProviders.Keys.ToArray;
    for LId in LIds do
      if TryDecodeInFlightKey(LId, LDecodedId, LDecodedGen) then
      begin
        // A generation stays live only while its request id still has an
        // in-flight submit. A malformed key is dropped, never guessed at.
        if not FInFlight.ContainsKey(LDecodedId) then
          FInFlightProviders.Remove(LId);
      end
      else
        FInFlightProviders.Remove(LId);
  finally
    LKeep.Free;
  end;
end;

procedure TDbJudgeService.UpdateContext(const ARequestId: string;
  const AContext: TEhaiContextBinding; const AInput: TDbJudgeInputRef);
var LReq: TDbJudgeRequest;
begin
  FLock.Enter;
  try
    if FRegistered.TryGetValue(ARequestId, LReq) then
    begin
      LReq.Context := AContext;
      LReq.Input := AInput;
      FRegistered.AddOrSetValue(ARequestId, LReq);
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TDbJudgeService.Cancel(const ARequestId: string);
var
  LTargets: TList<IDbJudgeProvider>;
  LKey, LDecodedId: string;
  LDecodedGen: Integer;
  ITarget: IDbJudgeProvider;
begin
  // R3-C: Cancel(RequestId) covers the generations that are STILL RUNNING for
  // that id. A generation whose submit already completed has no cancel handle
  // left, so a provider registered afterwards (P3) must never be treated as
  // the owner of a finished submit. Every still-live generation gets its own
  // cancel; the default provider is only a fallback when no live generation
  // exists at all.
  LTargets := TList<IDbJudgeProvider>.Create;
  try
    FLock.Enter;
    try
      BumpGeneration(ARequestId);
      if FCancelled.IndexOf(ARequestId) < 0 then
        FCancelled.Add(ARequestId);
      while FCancelled.Count > FMaxObservations do
        FCancelled.Delete(0);
      TrimRegistry;

      // Collect the live handles under the lock (deduplicated: the same
      // provider may own several live generations of this request id).
      // R4-C / S03: decode the key structurally. Splitting on the first '#'
      // routed 'request#part' to the wrong owner.
      for LKey in FInFlightProviders.Keys do
        if TryDecodeInFlightKey(LKey, LDecodedId, LDecodedGen) and
           (LDecodedId = ARequestId) then
          if not LTargets.Contains(FInFlightProviders[LKey]) then
            LTargets.Add(FInFlightProviders[LKey]);

      if LTargets.Count = 0 then
        LTargets.Add(FProvider);   // no live generation: capture under the lock
    finally
      FLock.Leave;
    end;

    // R1-07: external calls run WITHOUT the service lock, so a provider that
    // re-enters the service (or waits for this thread) cannot deadlock.
    for ITarget in LTargets do
      if Assigned(ITarget) then
        ITarget.Cancel(ARequestId);
  finally
    LTargets.Free;
  end;
end;

function TDbJudgeService.JudgeStale(const ARequest: TDbJudgeRequest;
  AGeneration: Integer; out AReason: string): Boolean;
var LCurrent: TDbJudgeRequest;
begin
  // Caller holds the lock. Recorded freshness = what was true at completion.
  AReason := '';
  Result := False;

  // An input that cannot be pinned (neither version token nor snapshot) can
  // never be re-checked: the answer is not recoverable as current (R1-02).
  if not ARequest.Input.IsResolvable then
  begin
    Result := True;
    AReason := 'input-unresolvable';
    Exit;
  end;

  if CurrentGeneration(ARequest.RequestId) <> AGeneration then
  begin
    Result := True;
    AReason := 'generation-superseded';
    Exit;
  end;

  if FRegistered.TryGetValue(ARequest.RequestId, LCurrent) then
  begin
    // Snapshot-aware identity: a snapshot-only change invalidates too (R1-02).
    if not ARequest.Input.IsSameVersion(LCurrent.Input) then
    begin
      Result := True;
      AReason := 'input-version-changed';
      Exit;
    end;
    if EhaiCheckContextDrift(ARequest.Context, LCurrent.Context) then
    begin
      Result := True;
      AReason := 'context-drift';
      Exit;
    end;
  end;
end;

function TDbJudgeService.JudgeCurrentLink(const AObservation: TDbJudgeObservation;
  out AReason: string): Boolean;
var
  LCurrent: TDbJudgeRequest;
  LLiveSeq: Integer;
begin
  // Caller holds the lock. Current adoptability = what is true RIGHT NOW.
  // Distinct from the recorded Stale flag: an observation that looked fresh
  // when it completed stops being adoptable the moment its generation,
  // input identity or context moves on (R1-01). Audit is untouched.
  AReason := '';
  Result := False;

  if AObservation.Stale then
  begin
    AReason := 'recorded-stale:' + AObservation.StaleReason;
    Exit;
  end;

  // R4-B / S01: this observation must have been produced by THIS service.
  // Two services can legitimately hold the same request id, input and even the
  // same (restarted) generation number; only the producing instance makes the
  // current-applicability question answerable.
  if AObservation.ServiceInstanceId <> FServiceInstanceId then
  begin
    AReason := 'foreign-service-observation';
    Exit;
  end;

  if not FRegistered.TryGetValue(AObservation.Request.RequestId, LCurrent) then
  begin
    AReason := 'current-registration-missing';
    Exit;
  end;

  // R4-B / S02: match the submission IDENTITY, not just the (id, generation)
  // pair. The per-id generation restarts at 1 after its registry entries were
  // evicted, so a cached copy from the evicted generation would otherwise
  // satisfy the generation check against a fresh retry of the same id and look
  // current again. The submit sequence never repeats inside one service.
  if not FSubmitSeqById.TryGetValue(AObservation.Request.RequestId, LLiveSeq) then
  begin
    AReason := 'current-submit-sequence-missing';
    Exit;
  end;
  if AObservation.SubmitSequence <> LLiveSeq then
  begin
    AReason := 'submit-superseded';
    Exit;
  end;

  if AObservation.Generation <> CurrentGeneration(AObservation.Request.RequestId) then
  begin
    AReason := 'generation-superseded';
    Exit;
  end;

  if not LCurrent.Input.IsResolvable then
  begin
    AReason := 'input-unresolvable';
    Exit;
  end;

  if not AObservation.Request.Input.IsSameVersion(LCurrent.Input) then
  begin
    AReason := 'input-version-changed';
    Exit;
  end;

  if EhaiCheckContextDrift(AObservation.Request.Context, LCurrent.Context) then
  begin
    AReason := 'context-drift';
    Exit;
  end;

  Result := True;
end;

function TDbJudgeService.Submit(const ARequest: TDbJudgeRequest): TDbJudgeObservation;
var
  LReq: TDbJudgeRequest;
  LGeneration, LSubmitSeq: Integer;
  LResult: TDbJudgeRawResult;
  LProviderRef: IDbJudgeProvider;
  LId: string;
  LStale: Boolean;
  LReason: string;
begin
  if not ARequest.IsValid then
    raise EArgumentException.Create('TDbJudgeService.Submit: invalid request');

  // R1-03 boundary IN: the caller's array can no longer rewrite history.
  LReq := CloneJudgeRequest(ARequest);

  FLock.Enter;
  try
    IncInFlight(LReq.RequestId);
    LProviderRef := FProvider;
    BumpGeneration(LReq.RequestId);
    LGeneration := CurrentGeneration(LReq.RequestId);
    // R4-B / S02: the non-reusable identity of THIS submission. The per-id
    // generation restarts after eviction, so it alone cannot tell an old
    // cached copy from a fresh retry of the same id.
    Inc(FSubmitSeq);
    LSubmitSeq := FSubmitSeq;
    // R3-C: the cancel handle is keyed by request id AND generation, so two
    // submissions sharing a request id each keep their own owner and a
    // completion removes only its own entry.
    if Assigned(LProviderRef) then
      FInFlightProviders.AddOrSetValue(
        EncodeInFlightKey(LReq.RequestId, LGeneration), LProviderRef);
    // R2-B / E06: the registered snapshot owns its own copy. Sharing the
    // caller's Options array let a provider mutate (or a caller later mutate)
    // rewrite what the service believes was asked.
    FRegistered.AddOrSetValue(LReq.RequestId, CloneJudgeRequest(LReq));
    // R4-B: the live registration remembers which submit sequence it belongs
    // to, so a cached observation from an evicted generation cannot match a
    // later retry that happens to reuse the same (id, generation) pair.
    FSubmitSeqById.AddOrSetValue(LReq.RequestId, LSubmitSeq);
  finally
    FLock.Leave;
  end;

  if Assigned(LProviderRef) then
  begin
    // A provider crash is a transport-level failure, never a lost lifecycle:
    // it is recorded as an observation so the caller can act and the audit
    // trail stays complete. The call itself runs outside the service lock.
    try
      // R2-B / E06: the provider receives an independent copy too, so a
      // provider that mutates its argument cannot rewrite the registered
      // input, the original audit record or the caller's own array.
      LResult := LProviderRef.Submit(CloneJudgeRequest(LReq));
    except
      on E: Exception do
        LResult := TDbJudgeRawResult.CreateFailure(jsTransportError,
          LProviderRef.GetProviderId, LProviderRef.GetModelId,
          LProviderRef.GetModelVersion,
          Format('provider-exception:%s:%s', [E.ClassName, E.Message]));
    end;
  end
  else
    LResult := TDbJudgeRawResult.CreateFailure(jsTransportError, '', '', '',
      'no-provider-registered');

  // R3-C: drop only THIS generation's cancel handle. Another generation of
  // the same request id may still be running and must keep its owner.
  FLock.Enter;
  try
    FInFlightProviders.Remove(EncodeInFlightKey(LReq.RequestId, LGeneration));
  finally
    FLock.Leave;
  end;

  FLock.Enter;
  try
    // Observation ids are issued under the lock: concurrent submits cannot
    // collide (audit identity stays unique).
    LId := NextObservationId;
    Result := TDbJudgeObservation.Create(LId, CloneJudgeRequest(LReq),
      LResult, LGeneration, LSubmitSeq, FServiceInstanceId);
    LStale := JudgeStale(LReq, LGeneration, LReason);
    if LStale then
    begin
      Result.Stale := True;
      Result.StaleReason := LReason;
    end;
    FObservations.Add(Result);
    while FObservations.Count > FMaxObservations do
      FObservations.Delete(0);
    DecInFlight(LReq.RequestId);
    TrimRegistry;
  finally
    FLock.Leave;
  end;

  // R1-03 boundary OUT: the returned record is a copy; the caller cannot
  // rewrite the stored history through it.
  Result := CloneJudgeObservation(Result);
end;

function TDbJudgeService.LatestFresh(const ARequestId: string;
  out AObservation: TDbJudgeObservation): Boolean;
var LReason: string;
begin
  Result := LatestFresh(ARequestId, AObservation, LReason);
end;

function TDbJudgeService.LatestFresh(const ARequestId: string;
  out AObservation: TDbJudgeObservation; out AReason: string): Boolean;
var
  I: Integer;
  LWhy: string;
begin
  Result := False;
  AReason := '';
  FLock.Enter;
  try
    for I := FObservations.Count - 1 downto 0 do
      if FObservations[I].Request.RequestId = ARequestId then
      begin
        if JudgeCurrentLink(FObservations[I], LWhy) then
        begin
          AObservation := CloneJudgeObservation(FObservations[I]);
          Exit(True);
        end
        else
          AReason := LWhy;   // remember why the newest candidate was refused
      end;
  finally
    FLock.Leave;
  end;
end;

function TDbJudgeService.ObservationsSnapshot: TArray<TDbJudgeObservation>;
var
  I: Integer;
begin
  FLock.Enter;
  try
    SetLength(Result, FObservations.Count);
    for I := 0 to FObservations.Count - 1 do
      Result[I] := CloneJudgeObservation(FObservations[I]);   // R1-03 boundary OUT
  finally
    FLock.Leave;
  end;
end;

function TDbJudgeService.FreshCount(const ARequestId: string): Integer;
var I: Integer;
begin
  Result := 0;
  FLock.Enter;
  try
    for I := 0 to FObservations.Count - 1 do
      if (FObservations[I].Request.RequestId = ARequestId) and not FObservations[I].Stale then
        Inc(Result);
  finally
    FLock.Leave;
  end;
end;

function TDbJudgeService.StaleCount(const ARequestId: string): Integer;
var I: Integer;
begin
  Result := 0;
  FLock.Enter;
  try
    for I := 0 to FObservations.Count - 1 do
      if (FObservations[I].Request.RequestId = ARequestId) and FObservations[I].Stale then
        Inc(Result);
  finally
    FLock.Leave;
  end;
end;

function TDbJudgeService.WasCancelled(const ARequestId: string): Boolean;
begin
  FLock.Enter;
  try
    Result := FCancelled.IndexOf(ARequestId) >= 0;
  finally
    FLock.Leave;
  end;
end;

function TDbJudgeService.IsCurrentAdoptable(const AObservation: TDbJudgeObservation;
  out AReason: string): Boolean;
begin
  // R2-A / BUG-483: current adoptability, not the recorded flag. An
  // observation completed BEFORE a cancel keeps Stale = False, so a caller
  // holding a cached copy would otherwise treat a cancelled answer as the
  // current one. The explicit cancel mark is checked here in addition to the
  // live link rules used by LatestFresh.
  AReason := '';
  FLock.Enter;
  try
    if AObservation.Stale then
    begin
      AReason := 'recorded-stale:' + AObservation.StaleReason;
      Exit(False);
    end;
    if FCancelled.IndexOf(AObservation.Request.RequestId) >= 0 then
    begin
      AReason := 'cancelled';
      Exit(False);
    end;
    Result := JudgeCurrentLink(AObservation, AReason);
  finally
    FLock.Leave;
  end;
end;

end.
