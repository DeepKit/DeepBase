{ ============================================================================
  HB.JudgeProbe.Fixtures - shared test fixtures for HB.JudgeProbe

  R4-H structural split: the probe program passed the 2000-line review
  threshold. Fixtures (mutable provider, reference domain gate, observation
  builder) live here so the probe keeps only assertions and orchestration.
  This unit is TEST-ONLY: it is never referenced by production code.

  R4-G: TProbeReferenceDomainGate is the ONLY concrete domain-gate policy in
  the repository outside products. Core keeps the IDbJudgeDomainGate
  interface and the non-domain current-applicability service.
  ============================================================================ }

unit HB.JudgeProbe.Fixtures;

interface

uses
  System.SysUtils,
  DeepBase.EHAI.Types,
  DeepBase.Judge.Types,
  DeepBase.Judge.Provider,
  DeepBase.Judge.Service,
  DeepBase.Judge.Orchestration;

type
  /// Provider fixture that can mutate what it receives, swap itself out
  /// mid-flight and run a body inside Cancel / its own final release.
  /// TInterfacedObject keeps the object alive while a local interface
  /// reference exists, so the release ordering is deterministic in a test.
  TProbeR2Provider = class(TInterfacedObject, IDbJudgeProvider)
  public
    MutateInput: Boolean;
    OnSubmitHook: TProc<TDbJudgeRequest>;
    /// R4-D: runs INSIDE Cancel, i.e. inside the very external call whose lock
    /// discipline is under test. A cross-thread service read issued from here
    /// is blocked exactly while the service holds its lock across the call.
    CancelBody: TProc;
    /// R4-D: runs INSIDE the destructor, i.e. inside the final release whose
    /// lock discipline is under test.
    ReleaseBody: TProc;
    CancelCount: Integer;
    destructor Destroy; override;
    function GetProviderId: string;
    function GetModelId: string;
    function GetModelVersion: string;
    function Submit(const ARequest: TDbJudgeRequest): TDbJudgeRawResult;
    procedure Cancel(const ARequestId: string);
  end;

  /// R4-G / R3-D: the reference domain gate is a TEST FIXTURE, not Core. Core
  /// keeps only the IDbJudgeDomainGate interface and the non-domain
  /// current-applicability service; the concrete authorization policy belongs
  /// to the product. This fixture reproduces the fail-closed reference
  /// behaviour so the probe can assert the lifecycle half deterministically,
  /// and it is the only place in the repository that evaluates authority
  /// coverage.
  TProbeReferenceDomainGate = class(TInterfacedObject, IDbJudgeDomainGate)
  public
    function AuthorizeAdoption(const AObservation: TDbJudgeObservation;
      const AService: TDbJudgeService; const AAuthority: TEhaiAuthorityBasis;
      const AScope: string; AAmount: Double = 0.0): TDbJudgeAuthorizationResult;
  end;

/// Builds a fresh, non-stale observation with an arbitrary verbatim payload.
function R2Obs(const AId: string; const ARequest: TDbJudgeRequest;
  const ATag, APayload: string): TDbJudgeObservation;

implementation

destructor TProbeR2Provider.Destroy;
begin
  // R4-D: the release callback is the interval the assertion must span.
  if Assigned(ReleaseBody) then
    ReleaseBody;
  inherited;
end;

function TProbeR2Provider.GetProviderId: string;
begin Result := 'probe-r2'; end;
function TProbeR2Provider.GetModelId: string;
begin Result := 'offline'; end;
function TProbeR2Provider.GetModelVersion: string;
begin Result := '1'; end;

function TProbeR2Provider.Submit(const ARequest: TDbJudgeRequest): TDbJudgeRawResult;
begin
  if Assigned(OnSubmitHook) then
    OnSubmitHook(ARequest);
  if MutateInput and (Length(ARequest.Options) > 0) then
    ARequest.Options[0].OptionLabel := 'Changed-by-provider';
  Result := TDbJudgeRawResult.CreateOk('probe-r2', 'offline', '1',
    'choice', '{"answer":"approve"}', 'application/json');
end;

procedure TProbeR2Provider.Cancel(const ARequestId: string);
begin
  Inc(CancelCount);
  // R4-D: the cancel callback is the interval the assertion must span.
  if Assigned(CancelBody) then
    CancelBody;
end;

function TProbeReferenceDomainGate.AuthorizeAdoption(
  const AObservation: TDbJudgeObservation; const AService: TDbJudgeService;
  const AAuthority: TEhaiAuthorityBasis; const AScope: string;
  AAmount: Double): TDbJudgeAuthorizationResult;
var
  LWhy: string;
begin
  // 1. A stale or superseded answer can never be adopted, whatever its
  //    declared score was: freshness is a lifecycle invariant, not a score.
  if AObservation.Stale then
    Exit(TDbJudgeAuthorizationResult.Create(aoRejected,
      Format('observation-stale:%s', [AObservation.StaleReason]),
      AAuthority.Kind, False));

  // 2. R3-A / R4-B: current applicability is decided by the service that
  //    PRODUCED the observation, and that service must be named by the caller.
  //    No global fallback, no nil skip.
  if not Assigned(AService) then
    Exit(TDbJudgeAuthorizationResult.Create(aoHumanConfirmationRequired,
      'producing-service-not-consultable', AAuthority.Kind, True));

  if not AService.IsCurrentAdoptable(AObservation, LWhy) then
    Exit(TDbJudgeAuthorizationResult.Create(aoRejected,
      Format('observation-not-adoptable:%s', [LWhy]),
      AAuthority.Kind, False));

  // 3. A transport-level result carries no judgement claim at all.
  if not AObservation.Result.IsOk then
    Exit(TDbJudgeAuthorizationResult.Create(aoRejected,
      Format('observation-not-ok:%s',
        [DbJudgeStatusCodeToStr(AObservation.Result.Status)]),
      AAuthority.Kind, False));

  // 4. No authority basis: escalate, never silently pass or silently reject.
  if AAuthority.AuthorityHolder = '' then
    Exit(TDbJudgeAuthorizationResult.Create(aoHumanConfirmationRequired,
      'no-authority-basis', AAuthority.Kind, True));

  // 5/6. Expiry and scope use the frozen fail-closed basis semantics. This is
  //      the PRODUCT-side policy, kept here only so the probe can prove the
  //      reference behaviour end to end.
  if not AAuthority.IsValidAt(Now) then
    Exit(TDbJudgeAuthorizationResult.Create(aoRejected,
      'authority-expired-or-invalid', AAuthority.Kind, False));

  if not AAuthority.Covers(AScope, AAmount) then
    Exit(TDbJudgeAuthorizationResult.Create(aoRejected,
      'authority-not-covering-scope-or-amount', AAuthority.Kind, False));

  // 7. Valid existing coverage: accepted as-is, no mechanical re-signature.
  Result := TDbJudgeAuthorizationResult.Create(aoAuthorized,
    'authority-valid-no-re-sign-required', AAuthority.Kind, False);
end;

function R2Obs(const AId: string; const ARequest: TDbJudgeRequest;
  const ATag, APayload: string): TDbJudgeObservation;
begin
  Result := TDbJudgeObservation.Create(AId, ARequest,
    TDbJudgeRawResult.CreateOk('p', 'm', '1', ATag, APayload, 'application/json'), 1);
end;

end.
