{ ============================================================================
  DeepBase.Judge.Orchestration - Non-visual common orchestration for judging

  Scope discipline (WO-20261018-HB-JUDGE-001 WP0 contract / R-04):
  Transport-and-lifecycle orchestration only. This unit does NOT define
  decision primitives, does not interpret probability or scores, does not
  resolve contradictions, and does NOT decide domain authorization: it
  surfaces evidence to humans and delegates the domain decision to the
  product-side IDbJudgeDomainGate.

  Covered (work order WP1): precondition/material precheck, dependency
  ordering, contradiction surfacing, bounded convergence with J-5
  traceability, and human-path emission. Not covered: visual presentation,
  provider protocols, silent retries, forced options.

  No VCL/FMX dependency: Core layer, console-compilable.
  ============================================================================ }

unit DeepBase.Judge.Orchestration;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  DeepBase.EHAI.Types,
  DeepBase.Judge.Types,
  // R4-A: the public IDbJudgeDomainGate.AuthorizeAdoption signature names
  // TDbJudgeService, so the dependency belongs in the INTERFACE uses clause.
  // Keeping it only in the implementation clause made the public contract
  // uncompilable (E2003 Undeclared identifier at the interface declaration).
  DeepBase.Judge.Service;

{ ------------------------------------------------------------------ }
{ Material precheck (deterministic)                                  }
{ ------------------------------------------------------------------ }

type
  TDbJudgeMaterialCheck = record
    Missing: TArray<string>;    // sorted, deduplicated
    Resolved: TArray<string>;   // sorted, deduplicated
    Blocking: Boolean;
    Reason: string;
    class function Create(const AMissing, AResolved: TArray<string>;
      ABlocking: Boolean; const AReason: string): TDbJudgeMaterialCheck; static;
  end;

  TDbJudgeMaterialPrecheck = class
    /// Deterministic: both inputs are sorted and deduplicated before the
    /// comparison, so the same inputs always yield the same report.
    class function Run(const ARequired, AAvailable: TArray<string>): TDbJudgeMaterialCheck; static;
  end;

{ ------------------------------------------------------------------ }
{ Dependency ordering (deterministic topological plan)               }
{ ------------------------------------------------------------------ }

  TDbJudgePlanNode = record
    NodeId: string;
    Title: string;
    DependsOn: TArray<string>;
    RequiredMaterials: TArray<string>;
    class function Create(const ANodeId, ATitle: string;
      const ADependsOn, ARequiredMaterials: TArray<string>): TDbJudgePlanNode; static;
  end;

  TDbJudgePlanStep = record
    NodeId: string;
    Title: string;
    Order: Integer;                    // deterministic 1..N
    MissingMaterials: TArray<string>;  // sorted; empty = ready
    Blocked: Boolean;
    BlockedReason: string;             // '' = not blocked; 'missing-materials:<n>'
                                       // or 'upstream-blocked:<dep-node>' (R1-05)
  end;

  TDbJudgePlan = record
    Steps: TArray<TDbJudgePlanStep>;
    CycleNodes: TArray<string>;        // sorted; non-empty = cyclic input
    UnresolvedDeps: TArray<string>;    // sorted; deps naming unknown nodes
    class function Create: TDbJudgePlan; static;
    function IsOrderable: Boolean;
    function FirstBlocked(out AStep: TDbJudgePlanStep): Boolean;
  end;

  TDbJudgePlanner = class
    /// Kahn's algorithm with a lexicographic tie-break, so the emitted order
    /// is a pure function of the node set (no clock, no pointer order).
    /// Empty or duplicate node ids are rejected as malformed input.
    /// Identity rule (R2-E / BUG-486): EVERY structure - node dictionary,
    /// ready set, dependency index and duplicate detection - uses the SAME
    /// case-sensitive ordinal comparison. A case-insensitive ready set used
    /// to collapse 'A' and 'a' into one slot, so an independent branch was
    /// silently dropped and misreported as a cycle.
    class function BuildPlan(const ANodes: TArray<TDbJudgePlanNode>;
      const AAvailableMaterials: TArray<string>): TDbJudgePlan; static;
  end;

{ ------------------------------------------------------------------ }
{ Contradiction surfacing (no auto-resolve, no probability math)      }
{ ------------------------------------------------------------------ }

  /// Comparison contract (R1-04 / BUG-477 / R2-C), explicit and testable:
  /// - Grouping identity = question id + question version + criteria
  ///   version + object ref + version token + snapshot id + context
  ///   binding. Answers to a different question, criteria, input version,
  ///   snapshot or context are NOT compared at all.
  ///   Identity is a STRUCTURED tuple (R2-C E04/E05): every field is
  ///   length-prefixed and escaped before joining, so neither case-only
  ///   differences nor delimiter characters inside a value can collide two
  ///   distinct identities into one comparison key.
  /// - Three comparison outcomes are kept strictly separate (R2-C E01/E02):
  ///   * ContentContradiction  - same verbatim tag, opposite comparable
  ///     conclusion. Established by an explicit, provider-supplied
  ///     comparison contract (TDbJudgePayloadComparer): Core never parses
  ///     JSON, so layout, key order, whitespace or a changed probability
  ///     can NOT by itself prove opposite conclusions. When no comparer is
  ///     supplied the answer is 'unknown / not comparable', never a
  ///     fabricated contradiction.
  ///   * ProtocolDivergence    - different declared primitive tags for the
  ///     same pinned input. Surfaced as a protocol/label divergence only:
  ///     a different tag alone proves nothing about the answer content.
  ///   * ComparableConclusions - the same comparable conclusion observed
  ///     twice: not a finding.
  /// Core never resolves either flagged case: both escalate to a human.
  /// Outcome of comparing two verbatim payloads that share one
  /// primitive tag (R2-C). Core supplies no default implementation: without a
  /// comparer the comparison result is 'unknown', which is never promoted to
  /// a contradiction.
  TDbJudgePayloadComparison = (
    pcSameConclusion,      // comparable and equal conclusions
    pcOppositeConclusion,  // comparable and genuinely opposite conclusions
    pcNotComparable,       // layout/format difference only: no claim either way
    pcUnknown              // no comparison contract available: no claim either way
  );

  /// Product-supplied comparison contract for one primitive tag. The product
  /// owns the semantics of "approve vs reject"; Core only routes the verbatim
  /// payloads in and records the classified outcome. Never parses scores.
  TDbJudgePayloadComparer = reference to function(const ATag, APayloadA,
    APayloadB: string): TDbJudgePayloadComparison;

  TDbJudgeContradictionGroup = record
    GroupId: string;                 // question + versions + pinned object + context
    ObservationIds: TArray<string>;  // fresh, ok observations in this group
    PrimitiveTags: TArray<string>;   // distinct verbatim provider-declared tags, sorted
    DistinctPayloads: TArray<string>; // distinct verbatim payloads, sorted
    SameInputPinned: Boolean;        // every member input resolvable
    ContentContradiction: Boolean;   // comparable OPPOSITE conclusions (needs comparer)
    PrimitiveTagDivergence: Boolean; // more than one distinct tag
    NotComparableCount: Integer;     // pairs whose difference is layout-only
    UnknownComparisonCount: Integer; // pairs with no comparison contract
  end;

  TDbJudgeContradictionReport = record
    Groups: TArray<TDbJudgeContradictionGroup>;
    ContentContradictionCount: Integer;
    PrimitiveTagDivergenceCount: Integer;
    NotComparableCount: Integer;
    UnknownComparisonCount: Integer;
    HumanDecisionRequired: Boolean;
    class function Create: TDbJudgeContradictionReport; static;
    function GroupCount: Integer;
  end;

  TDbJudgeContradictionDetector = class
    /// Surfaces verbatim disagreement inside one pinned input group per the
    /// explicit comparison contract above. Core never resolves it and never
    /// multiplies or compares scores. Without AComparer no pair can be
    /// classified as a content contradiction: the detector reports the
    /// layout-only and unclassified pairs instead of asserting a fight.
    class function Detect(const AObservations: TArray<TDbJudgeObservation>;
      AComparer: TDbJudgePayloadComparer = nil): TDbJudgeContradictionReport; static;
  end;

{ ------------------------------------------------------------------ }
{ Bounded convergence with J-5 traceability                          }
{ ------------------------------------------------------------------ }

  TDbConvergenceInfo = record
    RuleId: string;
    RuleVersion: string;
    InputCount: Integer;
    OutputCount: Integer;
    RetainedObservationIds: TArray<string>;   // parallel to candidate keys 1..N
    DiscardedObservationIds: TArray<string>;  // every non-retained id, exposed
    ExcludedStaleCount: Integer;              // stale observations among discarded
    BoundApplied: Integer;                    // effective <= 7 candidate bound
    class function Create(const ARuleId, ARuleVersion: string;
      AInputCount, AOutputCount, AExcludedStaleCount, ABoundApplied: Integer;
      const ARetained, ADiscarded: TArray<string>): TDbConvergenceInfo; static;
    function IsTraceable: Boolean;
    function Summary: string;
  end;

  TDbConvergenceResult = record
    Space: TEhaiCandidateSpace;
    Info: TDbConvergenceInfo;
    function HasCandidates: Boolean;
  end;

  TDbJudgeConvergence = class
    /// Bounded materialization, NOT a ranking: fresh jsOk observations are
    /// taken in deterministic order (RecordedAtUtc, then ObservationId) up to
    /// the declared bound (clamped to the frozen <= 7 candidate-space guard).
    /// Candidate text is the verbatim provider payload; Core sets no
    /// recommendation, no score, and passes no strong-typed result through
    /// the NativeInt payload slot.
    class function Converge(const AObservations: TArray<TDbJudgeObservation>;
      const ARuleId, ARuleVersion: string; AMaxCandidates: Integer = 7): TDbConvergenceResult; static;
  end;

{ ------------------------------------------------------------------ }
{ Human-path emission                                                }
{ ------------------------------------------------------------------ }

  TDbJudgeHumanPathKind = (
    hpMaterialMissing,        // deterministic material precheck blocked
    hpContradiction,          // surfaced tag disagreement, needs human rule
    hpNoReliableCandidates,   // provider set converged to nothing
    hpTransportFailure,       // transport-level failure, no judgement claim
    hpCancelledOrSuperseded,  // cancelled / superseded before completion
    hpAuthorizationRequired   // no valid authority basis for adoption
  );

  TDbJudgeHumanPath = record
    Kind: TDbJudgeHumanPathKind;
    Message: string;
    EvidenceRefs: TArray<string>;   // observation ids / material refs
    NodeId: string;                 // originating plan node, '' = none
    class function Create(AKind: TDbJudgeHumanPathKind; const AMessage: string;
      const AEvidenceRefs: TArray<string>; const ANodeId: string = ''): TDbJudgeHumanPath; static;
  end;

  TDbJudgeHumanPathReport = record
    Paths: TArray<TDbJudgeHumanPath>;
    class function Create: TDbJudgeHumanPathReport; static;
    procedure Add(const APath: TDbJudgeHumanPath);
    function Count: Integer;
    function RequiresHuman: Boolean;
    function KindsText: string;
  end;

  TDbJudgeHumanPaths = class
    class function FromMaterialCheck(const ACheck: TDbJudgeMaterialCheck;
      const ANodeId: string): TDbJudgeHumanPath; static;
    /// Emits one escalation per claim kind: content contradiction and
    /// primitive-tag divergence are separate human paths with their own
    /// evidence ids (R1-04). Neither is auto-resolved.
    class function FromContradictions(const AReport: TDbJudgeContradictionReport): TDbJudgeHumanPathReport; static;
    class function FromConvergence(const AResult: TDbConvergenceResult): TDbJudgeHumanPath; static;
    class function FromObservation(const AObs: TDbJudgeObservation): TDbJudgeHumanPathReport; static;
  end;

function DbJudgeHumanPathKindToStr(AKind: TDbJudgeHumanPathKind): string;

{ ------------------------------------------------------------------ }
{ Product-side domain gate (V-7 authorization boundary)              }
{ ------------------------------------------------------------------ }

type
  TDbJudgeAuthorizationOutcome = (
    aoAuthorized,                 // may be adopted under this authority
    aoRejected,                   // must not be adopted; reason carried
    aoHumanConfirmationRequired   // blocked pending an explicit human decision
  );

  TDbJudgeAuthorizationResult = record
    Outcome: TDbJudgeAuthorizationOutcome;
    Reason: string;
    AuthorityKind: TEhaiAuthorityBasisKind;   // echoed verbatim from the basis
    RequiresHumanConfirmation: Boolean;
    class function Create(AOutcome: TDbJudgeAuthorizationOutcome;
      const AReason: string; AAuthorityKind: TEhaiAuthorityBasisKind;
      ARequiresHumanConfirmation: Boolean): TDbJudgeAuthorizationResult; static;
    function Passes: Boolean;      // only aoAuthorized passes the gate
    function OutcomeText: string;
  end;

  IDbJudgeDomainGate = interface
    ['{8C3F6B52-4D7E-4F0A-B1C2-3D4E5F6A7B8C}']
    /// Decides whether one observation may be adopted. Implemented by the
    /// product: Core contains no domain permission rules of its own.
    ///
    /// R3-A: AService is the service instance that PRODUCED the observation.
    /// Current applicability is a property of that service's live registry, so
    /// the caller must name it explicitly. There is deliberately no "latest
    /// created service" fallback and no nil skip: a gate that cannot consult
    /// the producing service must fail closed or escalate to a human, never
    /// borrow another registry to approve a cached copy.
    function AuthorizeAdoption(const AObservation: TDbJudgeObservation;
      const AService: TDbJudgeService; const AAuthority: TEhaiAuthorityBasis;
      const AScope: string; AAmount: Double = 0.0): TDbJudgeAuthorizationResult;
  end;

  /// Outcome of consulting the producing service for current applicability
  /// (R3-A). Distinct from the authorization outcome: this is a lifecycle
  /// fact about the observation, not a domain permission.
  TDbJudgeApplicability = (
    jaCurrent,        // the producing service still links this observation
    jaNotCurrent,     // linked, but superseded / cancelled / drifted
    jaNotConsultable  // the producing service is nil or otherwise unavailable
  );

  // R4-G / R3-D: Core keeps ONLY the domain-gate INTERFACE plus the
  // non-domain current-applicability service. The concrete reference
  // authorization policy lived here before and produced aoAuthorized from
  // Covers / IsValidAt, i.e. a public Core unit was deciding domain
  // authorization. It now lives in the test fixture
  // (Tests/Probes/HB-JudgeProbe/HB.JudgeProbe.dpr, TProbeReferenceDomainGate)
  // and in the product's own gate, never in Core.

implementation

function DbJudgeHumanPathKindToStr(AKind: TDbJudgeHumanPathKind): string;
begin
  case AKind of
    hpMaterialMissing:       Result := 'material-missing';
    hpContradiction:         Result := 'contradiction';
    hpNoReliableCandidates:  Result := 'no-reliable-candidates';
    hpTransportFailure:      Result := 'transport-failure';
    hpCancelledOrSuperseded: Result := 'cancelled-or-superseded';
    hpAuthorizationRequired: Result := 'authorization-required';
  else
    Result := 'unknown';
  end;
end;

{ Deterministic helpers }

procedure SortStrings(var A: TArray<string>);
var
  I, J: Integer;
  LTmp: string;
begin
  // Insertion sort, case-sensitive ordinal (CompareStr): identical inputs
  // always produce identical ordering.
  for I := 1 to High(A) do
  begin
    LTmp := A[I];
    J := I - 1;
    while (J >= 0) and (CompareStr(A[J], LTmp) > 0) do
    begin
      A[J + 1] := A[J];
      Dec(J);
    end;
    A[J + 1] := LTmp;
  end;
end;

function DedupSorted(var A: TArray<string>): TArray<string>;
var
  I, LCount: Integer;
begin
  SortStrings(A);
  LCount := 0;
  for I := 0 to High(A) do
    if (I = 0) or (A[I] <> A[I - 1]) then
    begin
      A[LCount] := A[I];
      Inc(LCount);
    end;
  SetLength(A, LCount);
  Result := A;
end;

function ContainsStr(const A: TArray<string>; const AValue: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to High(A) do
    if A[I] = AValue then
      Exit(True);
end;

{ TDbJudgeMaterialCheck }

class function TDbJudgeMaterialCheck.Create(const AMissing, AResolved: TArray<string>;
  ABlocking: Boolean; const AReason: string): TDbJudgeMaterialCheck;
begin
  Result.Missing := AMissing;
  Result.Resolved := AResolved;
  Result.Blocking := ABlocking;
  Result.Reason := AReason;
end;

{ TDbJudgeMaterialPrecheck }

class function TDbJudgeMaterialPrecheck.Run(const ARequired,
  AAvailable: TArray<string>): TDbJudgeMaterialCheck;
var
  LReq, LAvail: TArray<string>;
  LMissing, LResolved: TArray<string>;
  LMissCount, LResCount: Integer;
  I: Integer;
begin
  LReq := Copy(ARequired, 0, Length(ARequired));
  LAvail := Copy(AAvailable, 0, Length(AAvailable));
  DedupSorted(LReq);
  DedupSorted(LAvail);

  // Compact both outputs in one pass; both stay sorted because LReq is.
  SetLength(LMissing, Length(LReq));
  SetLength(LResolved, Length(LReq));
  LMissCount := 0;
  LResCount := 0;
  for I := 0 to High(LReq) do
    if ContainsStr(LAvail, LReq[I]) then
    begin
      LResolved[LResCount] := LReq[I];
      Inc(LResCount);
    end
    else
    begin
      LMissing[LMissCount] := LReq[I];
      Inc(LMissCount);
    end;
  SetLength(LMissing, LMissCount);
  SetLength(LResolved, LResCount);

  if Length(LMissing) = 0 then
    Result := TDbJudgeMaterialCheck.Create(LMissing, LResolved, False,
      'all-materials-resolvable')
  else
    Result := TDbJudgeMaterialCheck.Create(LMissing, LResolved, True,
      Format('missing-materials:%d', [Length(LMissing)]));
end;

{ TDbJudgePlanNode }

class function TDbJudgePlanNode.Create(const ANodeId, ATitle: string;
  const ADependsOn, ARequiredMaterials: TArray<string>): TDbJudgePlanNode;
begin
  Result.NodeId := ANodeId;
  Result.Title := ATitle;
  Result.DependsOn := Copy(ADependsOn, 0, Length(ADependsOn));
  Result.RequiredMaterials := Copy(ARequiredMaterials, 0, Length(ARequiredMaterials));
end;

{ TDbJudgePlan }

class function TDbJudgePlan.Create: TDbJudgePlan;
begin
  Result.Steps := nil;
  Result.CycleNodes := nil;
  Result.UnresolvedDeps := nil;
end;

function TDbJudgePlan.IsOrderable: Boolean;
begin
  Result := (Length(CycleNodes) = 0) and (Length(UnresolvedDeps) = 0);
end;

function TDbJudgePlan.FirstBlocked(out AStep: TDbJudgePlanStep): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to High(Steps) do
    if Steps[I].Blocked then
    begin
      AStep := Steps[I];
      Exit(True);
    end;
end;

{ TDbJudgePlanner }

class function TDbJudgePlanner.BuildPlan(const ANodes: TArray<TDbJudgePlanNode>;
  const AAvailableMaterials: TArray<string>): TDbJudgePlan;
var
  LNodes: TDictionary<string, TDbJudgePlanNode>;
  LEmitted: TDictionary<string, Boolean>;     // id -> emitted
  LStepsById: TDictionary<string, TDbJudgePlanStep>;
  LDependents: TDictionary<string, TStringList>;
  LPendingCount: TDictionary<string, Integer>;
  LUnresolved: TArray<string>;
  LReady: TStringList;
  LId: string;
  LDep: string;
  LNode: TDbJudgePlanNode;
  LOrder: Integer;
  LStep: TDbJudgePlanStep;
  LCheck: TDbJudgeMaterialCheck;
  LDepList: TStringList;
  I: Integer;
begin
  LNodes := TDictionary<string, TDbJudgePlanNode>.Create;
  LEmitted := TDictionary<string, Boolean>.Create;
  LStepsById := TDictionary<string, TDbJudgePlanStep>.Create;
  LPendingCount := TDictionary<string, Integer>.Create;
  LDependents := TDictionary<string, TStringList>.Create;
  try
    // Validate and index (malformed input is a programming error, not a
    // runtime judgement: fail loudly instead of guessing an order).
    for I := 0 to High(ANodes) do
    begin
      if ANodes[I].NodeId = '' then
        raise EArgumentException.Create('TDbJudgePlanner: empty node id');
      if LNodes.ContainsKey(ANodes[I].NodeId) then
        raise EArgumentException.Create(Format('TDbJudgePlanner: duplicate node id %s',
          [ANodes[I].NodeId]));
      LNodes.Add(ANodes[I].NodeId, ANodes[I]);
    end;

    // Collect deps naming unknown nodes.
    SetLength(LUnresolved, 0);
    for I := 0 to High(ANodes) do
      for LDep in ANodes[I].DependsOn do
        if not LNodes.ContainsKey(LDep) then
        begin
          SetLength(LUnresolved, Length(LUnresolved) + 1);
          LUnresolved[High(LUnresolved)] := LDep;
        end;
    DedupSorted(LUnresolved);

    // Indegree bookkeeping plus reverse edges.
    for LId in LNodes.Keys do
    begin
      LPendingCount.AddOrSetValue(LId, 0);
      LDependents.Add(LId, TStringList.Create);
    end;
    for I := 0 to High(ANodes) do
    begin
      LId := ANodes[I].NodeId;
      for LDep in ANodes[I].DependsOn do
        if LNodes.ContainsKey(LDep) then
        begin
          LPendingCount.AddOrSetValue(LId, LPendingCount[LId] + 1);
          LDependents[LDep].Add(LId);
        end;
    end;

    // Kahn with lexicographic tie-break.
    // R2-E: CaseSensitive := True on the ready set. TStringList.Sorted uses a
    // case-insensitive comparison unless told otherwise, which made 'A' and
    // 'a' the same ready slot and silently dropped an independent branch.
    Result := TDbJudgePlan.Create;
    LReady := TStringList.Create;
    try
      LReady.Sorted := True;
      LReady.Duplicates := dupIgnore;
      LReady.CaseSensitive := True;
      for LId in LNodes.Keys do
        if LPendingCount[LId] = 0 then
          LReady.Add(LId);

      LOrder := 0;
      while LReady.Count > 0 do
      begin
        LId := LReady[0];
        LReady.Delete(0);
        if LEmitted.ContainsKey(LId) then
          Continue;
        LEmitted.Add(LId, True);
        Inc(LOrder);

        LNode := LNodes[LId];
        // Missing materials are computed against the declared available set,
        // not merely echoed: a step whose materials are all present is ready.
        LCheck := TDbJudgeMaterialPrecheck.Run(LNode.RequiredMaterials,
          AAvailableMaterials);
        LStep.NodeId := LId;
        LStep.Title := LNode.Title;
        LStep.Order := LOrder;
        LStep.Blocked := LCheck.Blocking;
        LStep.MissingMaterials := LCheck.Missing;
        LStep.BlockedReason := '';
        if LCheck.Blocking then
          LStep.BlockedReason := Format('missing-materials:%d', [Length(LCheck.Missing)])
        // R1-05: a step whose upstream dependency is blocked must not look
        // ready. Kahn emits in topological order, so every known dependency
        // has already been emitted here; the reason names the dependency.
        else
          for LDep in LNode.DependsOn do
            if LStepsById.ContainsKey(LDep) and LStepsById[LDep].Blocked then
            begin
              LStep.Blocked := True;
              LStep.BlockedReason := 'upstream-blocked:' + LDep;
              Break;
            end;

        SetLength(Result.Steps, Length(Result.Steps) + 1);
        Result.Steps[High(Result.Steps)] := LStep;
        LStepsById.Add(LId, LStep);

        LDepList := LDependents[LId];
        for I := 0 to LDepList.Count - 1 do
        begin
          LPendingCount.AddOrSetValue(LDepList[I], LPendingCount[LDepList[I]] - 1);
          if LPendingCount[LDepList[I]] = 0 then
            LReady.Add(LDepList[I]);
        end;
      end;
    finally
      LReady.Free;
    end;

    // Anything not emitted is part of a cycle.
    for LId in LNodes.Keys do
      if not LEmitted.ContainsKey(LId) then
      begin
        SetLength(Result.CycleNodes, Length(Result.CycleNodes) + 1);
        Result.CycleNodes[High(Result.CycleNodes)] := LId;
      end;
    DedupSorted(Result.CycleNodes);
    Result.UnresolvedDeps := LUnresolved;
  finally
    for LDepList in LDependents.Values do
      LDepList.Free;
    LDependents.Free;
    LPendingCount.Free;
    LStepsById.Free;
    LEmitted.Free;
    LNodes.Free;
  end;
end;

{ TDbJudgeContradictionReport }

class function TDbJudgeContradictionReport.Create: TDbJudgeContradictionReport;
begin
  Result.Groups := nil;
  Result.ContentContradictionCount := 0;
  Result.PrimitiveTagDivergenceCount := 0;
  Result.NotComparableCount := 0;
  Result.UnknownComparisonCount := 0;
  Result.HumanDecisionRequired := False;
end;

function TDbJudgeContradictionReport.GroupCount: Integer;
begin
  Result := Length(Groups);
end;

{ TDbJudgeContradictionDetector }

/// R2-C E05: length-prefixed, escaped join. A raw delimiter join makes
/// ('account|scope','human') and ('account','scope|human') the same key, so two
/// unrelated contexts were compared against each other. Prefixing each part
/// with its byte length makes the encoding injective.
///
/// R3-B J03: the OPTION SET is part of the comparison identity. Two runs that
/// use the same option ids with swapped meanings ('A'=approve vs 'A'=reject)
/// are NOT comparing the same thing, so their payloads must never be placed in
/// one group. The option list is emitted as ordered (id,label) pairs, which is
/// the only meaning Core can see without interpreting the payload.
function BuildGroupKey(const ARequest: TDbJudgeRequest): string;
var
  LFields: TArray<string>;
  LOptions: string;
  I: Integer;
begin
  LOptions := '';
  for I := 0 to High(ARequest.Options) do
    LOptions := LOptions + Format('%d:%s|%d:%s,',
      [Length(ARequest.Options[I].OptionId), ARequest.Options[I].OptionId,
       Length(ARequest.Options[I].OptionLabel), ARequest.Options[I].OptionLabel]);

  LFields := [
    ARequest.Question.QuestionId,
    ARequest.Question.QuestionVersion,
    ARequest.Question.CriteriaVersion,
    ARequest.Input.ObjectRef,
    ARequest.Input.VersionToken,
    ARequest.Input.SnapshotId,
    ARequest.Context.ContextId,
    ARequest.Context.ContextTitle,
    ARequest.Context.StepInfo,
    ARequest.Context.ObservableObjectRef,
    ARequest.Context.ScopeBoundary,
    ARequest.Context.AuthorityHolder,
    LOptions];
  Result := '';
  for I := 0 to High(LFields) do
    Result := Result + Format('%d:%s', [Length(LFields[I]),
      StringReplace(LFields[I], ':', '::', [rfReplaceAll])]);
end;

class function TDbJudgeContradictionDetector.Detect(
  const AObservations: TArray<TDbJudgeObservation>;
  AComparer: TDbJudgePayloadComparer): TDbJudgeContradictionReport;
var
  LGroups: TDictionary<string, TList<TDbJudgeObservation>>;
  LKeys: TStringList;
  LKey: string;
  LList: TList<TDbJudgeObservation>;
  LGroup: TDbJudgeContradictionGroup;
  LTag: string;
  LObs: TDbJudgeObservation;
  LPinned: Boolean;
  LTags, LPayloads: TStringList;
  LCmp: TDbJudgePayloadComparison;
  I, J: Integer;
begin
  Result := TDbJudgeContradictionReport.Create;
  LGroups := TDictionary<string, TList<TDbJudgeObservation>>.Create;
  LKeys := TStringList.Create;
  try
    // R4-F: the group dictionary is case-SENSITIVE (ordinal hashing), so the
    // key list must be too. A case-insensitive TStringList.Sorted silently
    // collapsed 'Q' and 'q' into one slot and dropped a whole group's evidence.
    LKeys.Sorted := True;
    LKeys.Duplicates := dupIgnore;
    LKeys.CaseSensitive := True;

    // Only fresh, ok observations carry a content claim worth comparing.
    // Grouping identity includes question/criteria versions, snapshot id and
    // the context binding, so answers asked under different versions or
    // contexts are never compared against each other (R1-04).
    for I := 0 to High(AObservations) do
      if not AObservations[I].Stale and AObservations[I].Result.IsOk then
      begin
        LObs := AObservations[I];
        LKey := BuildGroupKey(LObs.Request);
        if not LGroups.ContainsKey(LKey) then
        begin
          LGroups.Add(LKey, TList<TDbJudgeObservation>.Create);
          LKeys.Add(LKey);
        end;
        LGroups[LKey].Add(LObs);
      end;

    for LKey in LKeys do
    begin
      LList := LGroups[LKey];
      if LList.Count < 2 then
        Continue;   // a single answer cannot contradict itself

      LTags := TStringList.Create;
      LPayloads := TStringList.Create;
      try
        LTags.Sorted := True;      LTags.Duplicates := dupIgnore;    LTags.CaseSensitive := True;
        LPayloads.Sorted := True;  LPayloads.Duplicates := dupIgnore; LPayloads.CaseSensitive := True;

        LPinned := True;
        SetLength(LGroup.ObservationIds, LList.Count);
        for I := 0 to LList.Count - 1 do
        begin
          LGroup.ObservationIds[I] := LList[I].ObservationId;
          if not LList[I].Request.Input.IsResolvable then
            LPinned := False;
          LTag := LList[I].Result.PrimitiveTag;
          if LTag <> '' then
          begin
            LTags.Add(LTag);
            LPayloads.Add(LList[I].Result.RawPayload);
          end;
        end;

        LGroup.GroupId := LKey;
        LGroup.ObservationIds := Copy(LGroup.ObservationIds, 0, Length(LGroup.ObservationIds));
        LGroup.PrimitiveTags := LTags.ToStringArray;
        LGroup.DistinctPayloads := LPayloads.ToStringArray;
        LGroup.SameInputPinned := LPinned;
        LGroup.ContentContradiction := False;
        LGroup.NotComparableCount := 0;
        LGroup.UnknownComparisonCount := 0;

        // R2-C: a verbatim payload difference is NOT a contradiction. Every
        // pair sharing one tag is routed through the product-supplied
        // comparer; without a comparer nothing is classified as opposing.
        for I := 0 to LList.Count - 1 do
          for J := I + 1 to LList.Count - 1 do
            if LList[I].Result.PrimitiveTag = LList[J].Result.PrimitiveTag then
            begin
              if LList[I].Result.RawPayload = LList[J].Result.RawPayload then
                Continue;   // identical verbatim payload: same conclusion
              if not Assigned(AComparer) then
                Inc(LGroup.UnknownComparisonCount)
              else
              begin
                LCmp := AComparer(LList[I].Result.PrimitiveTag,
                  LList[I].Result.RawPayload, LList[J].Result.RawPayload);
                case LCmp of
                  pcOppositeConclusion: LGroup.ContentContradiction := True;
                  pcNotComparable:      Inc(LGroup.NotComparableCount);
                  pcUnknown:            Inc(LGroup.UnknownComparisonCount);
                end;
              end;
            end;

        LGroup.PrimitiveTagDivergence := LTags.Count > 1;

        // Only groups that actually carry a disagreement are surfaced; a
        // group of agreeing answers is not a finding.
        if LGroup.ContentContradiction or LGroup.PrimitiveTagDivergence then
        begin
          SetLength(Result.Groups, Length(Result.Groups) + 1);
          Result.Groups[High(Result.Groups)] := LGroup;

          if LGroup.ContentContradiction then
            Inc(Result.ContentContradictionCount);
          if LGroup.PrimitiveTagDivergence then
            Inc(Result.PrimitiveTagDivergenceCount);
        end;

        Inc(Result.NotComparableCount, LGroup.NotComparableCount);
        Inc(Result.UnknownComparisonCount, LGroup.UnknownComparisonCount);
      finally
        LPayloads.Free;
        LTags.Free;
      end;
    end;

    Result.HumanDecisionRequired :=
      (Result.ContentContradictionCount > 0) or (Result.PrimitiveTagDivergenceCount > 0);
  finally
    for LList in LGroups.Values do
      LList.Free;
    LGroups.Free;
    LKeys.Free;
  end;
end;

{ TDbConvergenceInfo }

class function TDbConvergenceInfo.Create(const ARuleId, ARuleVersion: string;
  AInputCount, AOutputCount, AExcludedStaleCount, ABoundApplied: Integer;
  const ARetained, ADiscarded: TArray<string>): TDbConvergenceInfo;
begin
  Result.RuleId := ARuleId;
  Result.RuleVersion := ARuleVersion;
  Result.InputCount := AInputCount;
  Result.OutputCount := AOutputCount;
  Result.ExcludedStaleCount := AExcludedStaleCount;
  Result.BoundApplied := ABoundApplied;
  Result.RetainedObservationIds := Copy(ARetained, 0, Length(ARetained));
  Result.DiscardedObservationIds := Copy(ADiscarded, 0, Length(ADiscarded));
end;

function TDbConvergenceInfo.IsTraceable: Boolean;
begin
  Result := (OutputCount = Length(RetainedObservationIds)) and
            (OutputCount + Length(DiscardedObservationIds) = InputCount) and
            (BoundApplied >= 1) and (BoundApplied <= 7);
end;

function TDbConvergenceInfo.Summary: string;
begin
  Result := Format('rule=%s@%s in=%d out=%d discarded=%d stale-excluded=%d bound=%d',
    [RuleId, RuleVersion, InputCount, OutputCount,
     Length(DiscardedObservationIds), ExcludedStaleCount, BoundApplied]);
end;

{ TDbConvergenceResult }

function TDbConvergenceResult.HasCandidates: Boolean;
begin
  Result := Info.OutputCount > 0;
end;

{ TDbJudgeConvergence }

class function TDbJudgeConvergence.Converge(const AObservations: TArray<TDbJudgeObservation>;
  const ARuleId, ARuleVersion: string; AMaxCandidates: Integer = 7): TDbConvergenceResult;
var
  LBound: Integer;
  LKeep: TArray<TDbJudgeObservation>;
  LKeepCount, LDiscardedCount, LExcludedStale: Integer;
  I, J: Integer;
  LDiscarded: TArray<string>;
  LRetained: TArray<string>;
  LObs: TDbJudgeObservation;
begin
  if AMaxCandidates > 7 then
    LBound := 7                 // frozen candidate-space guard (Key > 7 is dropped)
  else if AMaxCandidates < 1 then
    LBound := 1
  else
    LBound := AMaxCandidates;

  // Deterministic eligible set: fresh jsOk observations only.
  LKeepCount := 0;
  LDiscardedCount := 0;
  LExcludedStale := 0;
  SetLength(LKeep, Length(AObservations));
  SetLength(LDiscarded, Length(AObservations));
  for I := 0 to High(AObservations) do
  begin
    LObs := AObservations[I];
    if (not LObs.Stale) and LObs.Result.IsOk then
    begin
      LKeep[LKeepCount] := LObs;
      Inc(LKeepCount);
    end
    else
    begin
      LDiscarded[LDiscardedCount] := LObs.ObservationId;
      Inc(LDiscardedCount);
      if LObs.Stale then
        Inc(LExcludedStale);
    end;
  end;

  // Stable order: RecordedAtUtc, then ObservationId. No score is read.
  for I := 1 to LKeepCount - 1 do
  begin
    LObs := LKeep[I];
    J := I - 1;
    while (J >= 0) and
      ((LKeep[J].RecordedAtUtc > LObs.RecordedAtUtc) or
       ((LKeep[J].RecordedAtUtc = LObs.RecordedAtUtc) and
        (CompareStr(LKeep[J].ObservationId, LObs.ObservationId) > 0))) do
    begin
      LKeep[J + 1] := LKeep[J];
      Dec(J);
    end;
    LKeep[J + 1] := LObs;
  end;

  // Overflow beyond the bound stays auditable (id + count), not silently lost.
  if LKeepCount > LBound then
  begin
    for I := LBound to LKeepCount - 1 do
    begin
      LDiscarded[LDiscardedCount] := LKeep[I].ObservationId;
      Inc(LDiscardedCount);
    end;
    LKeepCount := LBound;
  end;

  SetLength(LKeep, LKeepCount);
  SetLength(LDiscarded, LDiscardedCount);
  SetLength(LRetained, LKeepCount);
  for I := 0 to LKeepCount - 1 do
    LRetained[I] := LKeep[I].ObservationId;

  if LKeepCount = 0 then
  begin
    // No reliable candidates: the frozen EHAI state is reused, never a
    // fabricated filler option.
    Result.Space := TEhaiCandidateSpace.CreateEmpty;
    Result.Space.SetNoReliableCandidates('no reliable candidates from provider set');
  end
  else
  begin
    Result.Space := TEhaiCandidateSpace.CreateEmpty;
    for I := 0 to LKeepCount - 1 do
    begin
      LObs := LKeep[I];
      Result.Space.AddOption(I + 1, LObs.Result.RawPayload,
        Format('observation:%s provider:%s model:%s@%s tag:%s',
          [LObs.ObservationId, LObs.Result.ProviderId, LObs.Result.ModelId,
           LObs.Result.ModelVersion, LObs.Result.PrimitiveTag]),
        False,  // Core never marks a recommendation: choosing is the human's act
        0);     // no strong-typed result is passed through the NativeInt slot
    end;
  end;

  Result.Info := TDbConvergenceInfo.Create(ARuleId, ARuleVersion,
    Length(AObservations), LKeepCount, LExcludedStale, LBound, LRetained, LDiscarded);
end;

{ TDbJudgeHumanPath }

class function TDbJudgeHumanPath.Create(AKind: TDbJudgeHumanPathKind;
  const AMessage: string; const AEvidenceRefs: TArray<string>;
  const ANodeId: string): TDbJudgeHumanPath;
begin
  Result.Kind := AKind;
  Result.Message := AMessage;
  Result.EvidenceRefs := Copy(AEvidenceRefs, 0, Length(AEvidenceRefs));
  Result.NodeId := ANodeId;
end;

{ TDbJudgeHumanPathReport }

class function TDbJudgeHumanPathReport.Create: TDbJudgeHumanPathReport;
begin
  Result.Paths := nil;
end;

procedure TDbJudgeHumanPathReport.Add(const APath: TDbJudgeHumanPath);
begin
  SetLength(Paths, Length(Paths) + 1);
  Paths[High(Paths)] := APath;
end;

function TDbJudgeHumanPathReport.Count: Integer;
begin
  Result := Length(Paths);
end;

function TDbJudgeHumanPathReport.RequiresHuman: Boolean;
begin
  Result := Length(Paths) > 0;
end;

function TDbJudgeHumanPathReport.KindsText: string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(Paths) do
  begin
    if I > 0 then
      Result := Result + ',';
    Result := Result + DbJudgeHumanPathKindToStr(Paths[I].Kind);
  end;
end;

{ TDbJudgeHumanPaths }

/// Observation ids of every group carrying a content contradiction.
/// R4-F: the boolean parameter version is gone. Selecting divergence groups by
/// "ContentContradiction = False" silently dropped the ids of a mixed group
/// that carries BOTH flags; each path now has its own single-purpose
/// collector, and the unused branch is deleted rather than left as dead code.
function CollectContentGroupIds(
  const AReport: TDbJudgeContradictionReport): TArray<string>;
var
  I, J: Integer;
begin
  SetLength(Result, 0);
  for I := 0 to High(AReport.Groups) do
    if AReport.Groups[I].ContentContradiction then
      for J := 0 to High(AReport.Groups[I].ObservationIds) do
      begin
        SetLength(Result, Length(Result) + 1);
        Result[High(Result)] := AReport.Groups[I].ObservationIds[J];
      end;
end;

/// Observation ids of every group carrying a primitive-tag divergence.
function CollectDivergenceGroupIds(
  const AReport: TDbJudgeContradictionReport): TArray<string>;
var
  I, J: Integer;
begin
  SetLength(Result, 0);
  for I := 0 to High(AReport.Groups) do
    if AReport.Groups[I].PrimitiveTagDivergence then
      for J := 0 to High(AReport.Groups[I].ObservationIds) do
      begin
        SetLength(Result, Length(Result) + 1);
        Result[High(Result)] := AReport.Groups[I].ObservationIds[J];
      end;
end;

class function TDbJudgeHumanPaths.FromMaterialCheck(const ACheck: TDbJudgeMaterialCheck;
  const ANodeId: string): TDbJudgeHumanPath;
begin
  Result := TDbJudgeHumanPath.Create(hpMaterialMissing,
    Format('blocked: %s (%s)', [ANodeId, ACheck.Reason]),
    ACheck.Missing, ANodeId);
end;

class function TDbJudgeHumanPaths.FromContradictions(
  const AReport: TDbJudgeContradictionReport): TDbJudgeHumanPathReport;
begin
  // Two clearly separated escalations (R1-04): a content contradiction
  // (same primitive tag, different verbatim answer) and a primitive-tag
  // divergence (different declared tags) are NOT the same claim. Neither is
  // auto-resolved; each names its own evidence ids.
  Result := TDbJudgeHumanPathReport.Create;
  if AReport.ContentContradictionCount > 0 then
    Result.Add(TDbJudgeHumanPath.Create(hpContradiction,
      Format('content contradiction on %d group(s): same primitive tag, different verbatim payload; human decision required',
        [AReport.ContentContradictionCount]),
      CollectContentGroupIds(AReport)));
  if AReport.PrimitiveTagDivergenceCount > 0 then
    Result.Add(TDbJudgeHumanPath.Create(hpContradiction,
      Format('primitive-tag divergence on %d group(s): declared tags differ; content NOT asserted contradictory; human decision required',
        [AReport.PrimitiveTagDivergenceCount]),
      // R4-F: test the divergence's OWN flag. Selecting on
      // "ContentContradiction = False" dropped the evidence of a mixed group
      // that carries BOTH flags, so the escalation named nothing at all.
      CollectDivergenceGroupIds(AReport)));
end;

class function TDbJudgeHumanPaths.FromConvergence(
  const AResult: TDbConvergenceResult): TDbJudgeHumanPath;
begin
  Result := TDbJudgeHumanPath.Create(hpNoReliableCandidates,
    Format('no reliable candidates (%s)', [AResult.Info.Summary]),
    AResult.Info.DiscardedObservationIds);
end;

class function TDbJudgeHumanPaths.FromObservation(
  const AObs: TDbJudgeObservation): TDbJudgeHumanPathReport;
var
  LRef: TArray<string>;
  LReqId: string;
begin
  Result := TDbJudgeHumanPathReport.Create;
  LReqId := AObs.Request.RequestId;

  if AObs.Stale then
  begin
    SetLength(LRef, 1);
    LRef[0] := AObs.ObservationId;
    Result.Add(TDbJudgeHumanPath.Create(hpCancelledOrSuperseded,
      Format('late answer isolated (%s); current state preserved', [AObs.StaleReason]),
      LRef));
    Exit;
  end;

  if AObs.Result.Status = jsCancelled then
  begin
    // R1-06: a cancel is a lifecycle outcome, not an infrastructure fault.
    // Routing it to hpTransportFailure would push the user into failure
    // recovery for an action they (or a supersede) took deliberately.
    SetLength(LRef, 2);
    LRef[0] := AObs.ObservationId;
    LRef[1] := LReqId;
    Result.Add(TDbJudgeHumanPath.Create(hpCancelledOrSuperseded,
      Format('provider cancelled before completion (reason: %s); no failure recovery required',
        [AObs.Result.ProviderReasonCode]),
      LRef));
    Exit;
  end;

  if AObs.Result.Status <> jsOk then
  begin
    SetLength(LRef, 2);
    LRef[0] := AObs.ObservationId;
    LRef[1] := LReqId;
    Result.Add(TDbJudgeHumanPath.Create(hpTransportFailure,
      Format('transport status %s (provider reason: %s); no judgement claim recorded',
        [DbJudgeStatusCodeToStr(AObs.Result.Status), AObs.Result.ProviderReasonCode]),
      LRef));
    Exit;
  end;

  // jsOk and fresh: the observation is adoptable content; whether it may be
  // adopted still depends on the domain gate, not on this emission.
end;

{ TDbJudgeAuthorizationResult }

class function TDbJudgeAuthorizationResult.Create(
  AOutcome: TDbJudgeAuthorizationOutcome; const AReason: string;
  AAuthorityKind: TEhaiAuthorityBasisKind;
  ARequiresHumanConfirmation: Boolean): TDbJudgeAuthorizationResult;
begin
  Result.Outcome := AOutcome;
  Result.Reason := AReason;
  Result.AuthorityKind := AAuthorityKind;
  Result.RequiresHumanConfirmation := ARequiresHumanConfirmation;
end;

function TDbJudgeAuthorizationResult.Passes: Boolean;
begin
  Result := Outcome = aoAuthorized;
end;

function TDbJudgeAuthorizationResult.OutcomeText: string;
begin
  case Outcome of
    aoAuthorized:                Result := 'authorized';
    aoRejected:                  Result := 'rejected';
    aoHumanConfirmationRequired: Result := 'human-confirmation-required';
  else
    Result := 'unknown';
  end;
end;
end.
