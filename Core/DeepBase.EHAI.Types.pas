{ ============================================================================
  DeepBase.EHAI.Types - Delphi Semantic Implementation for EHAI Language Common Layer

  Version: 1.1 (DEEPBASE-ICS-HB-V1, Delphi 13.1 on Win64 / Cross-Platform RTL)
  Specification: EHAI + ICS Unified Realization Baseline v1.0
  Description: Delphi semantic binding for EHAI + ICS cross-language contract:
               - Strong TEhaiUtc type (UnixMs + HasValue; zero implicit local Now)
               - Split TEhaiTargetIdentity (stable object) vs TEhaiRevisionStamp (drift-pinned)
               - TEhaiExecutionStage & 3-state TUserAssistanceMode & TEhaiInvolvementPosture
               - CandidateSpace & ConsequenceHint (bounded <= 7, truthful NoReliable reset)
               - Fail-closed TEhaiAuthorityBasis (NotBeforeUtc..ExpiresAtUtc, zero wildcard '*')
               - Pure semantic helpers (EhaiCheckContextDrift, EhaiCheckTargetSwitch,
                 EhaiIsCandidateRejectStillApplicable, EhaiClampPostureForMode)
  ============================================================================ }

unit DeepBase.EHAI.Types;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections;

type
  /// <summary>
  /// Human Involvement Profiles (L4 §3 / L3 §3.2).
  /// Five equal semantic roles, orthogonally combinable.
  /// </summary>
  TEhaiInvolvementProfile = (
    eipInform,     // 1. Inform: Unidirectional notice, disclosure, status presentation
    eipProvide,    // 2. Provide: Supplement facts, preferences, constraints, parameters
    eipJudge,      // 3. Judge: Sovereign valuation, ranking, trade-off, selection
    eipAuthorize,  // 4. Authorize: Explicit permission crossing boundary of control & liability
    eipAct         // 5. Act: Physical / real-world human action execution
  );

  /// <summary>
  /// Semantic source / Epistemic qualification origin (L4 §6, L6 §2.2, Contract §4).
  /// Decouples cognitive source from physical hardware input device.
  /// </summary>
  TEhaiSource = (
    esHuman,       // Human-stated direct input or sovereign commitment
    esAI,          // AI / Model-derived interpretation or recommendation
    esInferred,    // Machine heuristic or probabilistic inference
    esRule,        // Deterministic rule-derived logic
    esTool,        // Environment / tool probe observation
    esSystem       // System infrastructure / orchestration event
  );

  /// <summary>
  /// Standard Choice Grammar Meta Actions (L4 §5, Contract §2).
  /// </summary>
  TEhaiMetaAction = (
    emaChoose,      // 1..7 Pointer citation grammar; formal semantics determined by Profile+Context
    emaRegenerate,  // 8 Non-committing candidate regeneration within current frame (8 != Judgment)
    emaReframe,     // 9 Frame escape / custom expression / human override (9 != Reject)
    emaExit         // 0 Non-committing exit / navigation back (0 != Reject, 0 != Consent)
  );

  /// <summary>
  /// Frame Rejection & Override Tri-State Classification (Contract §1 SRC-05/SRC-06, §2.4/§2.5).
  /// Explicitly distinguishes the semantic nature of human override.
  /// </summary>
  TEhaiOverrideKind = (
    eokNone,                    // No override (normal candidate selection or control action)
    eokCandidateReject,         // Sub-kind 1: Candidate Rejection (reject current candidate set, request new options within same frame)
    eokAlternativeExpression,   // Sub-kind 2: Alternative Expression (provide custom value/parameter/text within same frame)
    eokFrameRejection           // Sub-kind 3: Frame Rejection (reject problem framing, refute premise, reframe goal)
  );

  /// <summary>
  /// Inform Profile Semantic States (L4 §3.1).
  /// Four independent semantic states: Available != Presented != Acknowledged != Agreed.
  /// </summary>
  TEhaiInformState = (
    eisAvailable,     // Information available in notification/inbox
    eisPresented,     // Information presented in active user viewport
    eisAcknowledged,  // Explicit human acknowledgement receipt (Acknowledged != Agreed)
    eisAgreed         // Explicit human agreement/endorsement (beyond pure inform)
  );

  /// <summary>
  /// Semantic Effect Classification (L6 §2.2, Contract §3).
  /// </summary>
  TEhaiSemanticEffectKind = (
    eseInformOnly,      // Presentation / receipt only
    eseDataProvided,    // Data / parameter bound
    eseJudgmentMade,    // Value judgment / choice recorded
    eseAuthorized,      // Scope / action permission granted
    eseActionReported   // Human action attestation recorded
  );

  /// <summary>
  /// Authority Basis Kind (Contract §3.2, L3 §10.4).
  /// Compatible with: Need Authorization != Need Repeated Manual Authorization.
  /// </summary>
  TEhaiAuthorityBasisKind = (
    eabExplicitConfirmation,  // Explicit human review click / confirmation
    eabPriorAuthorization,    // Pre-approved batch or scoped permission
    eabStandingAuthorization, // Ongoing standing policy authorization
    eabRuleDerivedAuthority   // Deterministic regulatory / organizational rule authority
  );

  /// <summary>
  /// Decision Cardinality Parameter (L4 §5.5, Contract §2.2).
  /// </summary>
  TEhaiCardinality = (
    ecSingle,    // Single-choice selection
    ecMultiple   // Multi-choice selection
  );

  /// <summary>
  /// Execution commitment stage separating exploratory previews and staged
  /// drafts (e.g. clipboard preparation) from reversible and irreversible commits.
  /// </summary>
  TEhaiExecutionStage = (
    eesExploratory,          // Non-committing preview / multi-env dry-run
    eesStaged,               // Prepared artifact / clipboard stage awaiting human act
    eesReversibleCommit,     // Committed with local reversible undo token / buffer window
    eesIrreversibleBoundary  // External side-effect / authority boundary crossed
  );

  /// <summary>
  /// Three-state user assistance mode governing AI autonomy and pure-tool clamping (RT09).
  /// </summary>
  TUserAssistanceMode = (
    uamPureTool,             // Pure deterministic tool: 0 external AI, 0 stat auto-throttle
    uamDeterministicAssist,  // Deterministic rules + local heuristics only, 0 external AI
    uamFullCoShaping         // Full intent co-shaping allowed within ICS gate bounds
  );

  /// <summary>
  /// Semantic involvement posture determining interruption and UI surface weight.
  /// </summary>
  TEhaiInvolvementPosture = (
    ipSilentDirect,          // Execute or apply directly with zero conversational prompt
    ipAmbientCue,            // Quiet inline status cue / pill without blocking focus
    ipInlineCoShape,         // Single-focus inline question or assumption switch chip
    ipBoundedChoice,         // Bounded <= 7 choice deck with ConsequenceHint
    ipMandatoryGateAsk       // Blocking human confirmation / authority boundary gate
  );

  /// <summary>
  /// Strong-typed UTC timestamp in Unix epoch milliseconds.
  /// Prevents implicit local TDateTime (Now) assignments across module boundaries.
  /// </summary>
  TEhaiUtc = record
    UnixMs: Int64;
    HasValue: Boolean;
    class function Unset: TEhaiUtc; static;
    class function FromUnixMs(AUnixMs: Int64): TEhaiUtc; static;
    class function FromUtcDateTime(const AUtcDateTime: TDateTime): TEhaiUtc; static;
    class function CaptureSystemUtcNow: TEhaiUtc; static;
    function IsSet: Boolean;
    function ToUtcDateTime: TDateTime;
    function CompareTo(const AOther: TEhaiUtc): Integer;
    function SameUtc(const AOther: TEhaiUtc): Boolean;
    function AddSeconds(ASeconds: Int64): TEhaiUtc;
    function AddDays(ADays: Double): TEhaiUtc;
  end;

  /// <summary>
  /// Stable object-level target identity WITHOUT InputRevision.
  /// Revision bumps (e.g. r5 -> r6) keep the same target identity while invalidating revisions.
  /// </summary>
  TEhaiTargetIdentity = record
    ContextId: string;
    ObservableObjectRef: string;
    ScopeBoundary: string;
    SessionGen: Int64;
    class function Create(const AContextId, AObjectRef, AScope: string;
      ASessionGen: Int64 = 0): TEhaiTargetIdentity; static;
    function IsValid: Boolean;
    function SameTarget(const AOther: TEhaiTargetIdentity): Boolean;
  end;

  /// <summary>
  /// Revision-pinned stamp binding TEhaiTargetIdentity with an exact InputRevision.
  /// </summary>
  TEhaiRevisionStamp = record
    Target: TEhaiTargetIdentity;
    InputRevision: string;
    class function Create(const ATarget: TEhaiTargetIdentity;
      const AInputRevision: string): TEhaiRevisionStamp; overload; static;
    class function Create(const AContextId, AObjectRef, AScope,
      AInputRevision: string; ASessionGen: Int64 = 0): TEhaiRevisionStamp; overload; static;
    function IsValid: Boolean;
    function SameTarget(const AOther: TEhaiRevisionStamp): Boolean;
    function SameRevision(const AOther: TEhaiRevisionStamp): Boolean;
  end;

  /// <summary>
  /// Fail-Closed Authority Basis Envelope with explicit UTC validity window.
  /// </summary>
  TEhaiAuthorityBasis = record
    Kind: TEhaiAuthorityBasisKind;
    AuthorityHolder: string;
    ScopeBoundary: string;
    CeilingAmount: Double;
    ConditionExpr: string;
    EstablishedAtUtc: TEhaiUtc;
    NotBeforeUtc: TEhaiUtc;
    ExpiresAtUtc: TEhaiUtc;
    class function CreateExplicit(const AHolder, AScope: string): TEhaiAuthorityBasis; overload; static;
    class function CreateExplicit(const AHolder, AScope: string;
      const AEstablishedAtUtc: TEhaiUtc): TEhaiAuthorityBasis; overload; static;
    class function CreateStanding(const AHolder, AScope, ACondition: string;
      ACeiling: Double = 0.0): TEhaiAuthorityBasis; overload; static;
    class function CreateStanding(const AHolder, AScope, ACondition: string;
      ACeiling: Double; const AExpiresAtUtc: TEhaiUtc): TEhaiAuthorityBasis; overload; static;
    class function CreateStandingWindow(const AHolder, AScope, ACondition: string;
      ACeiling: Double; const ANotBeforeUtc, AExpiresAtUtc: TEhaiUtc): TEhaiAuthorityBasis; static;
    class function CreateRuleDerived(const ARuleId, AScope: string): TEhaiAuthorityBasis; overload; static;
    class function CreateRuleDerived(const ARuleId, AScope: string;
      const AEstablishedAtUtc: TEhaiUtc): TEhaiAuthorityBasis; overload; static;
    class function ScopeCoversTarget(const AAuthorizedScope, ATargetScope: string): Boolean; static;
    function IsValidAt(const AEvalUtc: TEhaiUtc): Boolean;
    function CoversAt(const AScope: string; AAmount: Double;
      const AEvalUtc: TEhaiUtc): Boolean; overload;
    function CoversAt(const AScope: string; AAmount: Double;
      const AEvalUtc: TEhaiUtc; AConditionSatisfied: Boolean): Boolean; overload;
  end;

  /// <summary>
  /// Decision Context Binding Envelope (L4 §6, Contract §1 SRC-10, §4.3).
  /// Recoverable + Traceable + Context-Bound. IsEqual compares Target + InputRevision only.
  /// </summary>
  TEhaiContextBinding = record
    ContextId: string;
    ContextTitle: string;
    StepInfo: string;
    ObservableObjectRef: string;
    ScopeBoundary: string;
    AuthorityHolder: string;
    CreatedAtUtc: TEhaiUtc;
    InputRevision: string;
    SessionGen: Int64;
    class function Create(const AContextId, ATitle, AStepInfo, AObjectRef,
      AScope, AAuthority: string): TEhaiContextBinding; overload; static;
    class function Create(const AContextId, ATitle, AStepInfo, AObjectRef,
      AScope, AAuthority: string; const ACreatedAtUtc: TEhaiUtc): TEhaiContextBinding; overload; static;
    class function CreateVersioned(const AContextId, ATitle, AStepInfo, AObjectRef,
      AScope, AAuthority, AInputRevision: string;
      ASessionGen: Int64 = 0): TEhaiContextBinding; overload; static;
    class function CreateVersioned(const AContextId, ATitle, AStepInfo, AObjectRef,
      AScope, AAuthority, AInputRevision: string; ASessionGen: Int64;
      const ACreatedAtUtc: TEhaiUtc): TEhaiContextBinding; overload; static;
    function WithCreatedAtUtc(const ACreatedAtUtc: TEhaiUtc): TEhaiContextBinding;
    function TargetIdentity: TEhaiTargetIdentity;
    function RevisionStamp: TEhaiRevisionStamp;
    function IsValid: Boolean;
    function SameTarget(const Other: TEhaiContextBinding): Boolean;
    function IsEqual(const Other: TEhaiContextBinding): Boolean;
  end;

  /// <summary>
  /// Single Candidate Item within CandidateSpace (Contract §2.1, SRC-01, SRC-02).
  /// Carries 1:1 ConsequenceHint differentiating outcome tradeoffs without coercion.
  /// </summary>
  TEhaiCandidate = record
    Key: Integer;                // 1..7 (or 8, 9, 0 for controls)
    Text: string;                // Candidate title / summary
    Description: string;         // Secondary details
    ConsequenceHint: string;     // Concrete outcome difference hint
    IsRecommended: Boolean;      // Priority recommendation marker (Recommended != Best)
    Enabled: Boolean;
    Payload: NativeInt;          // Application domain context handle
    class function Create(AKey: Integer; const AText: string;
      const ADesc: string = ''; AIsRecommended: Boolean = False;
      AEnabled: Boolean = True; APayload: NativeInt = 0;
      const AConsequenceHint: string = ''): TEhaiCandidate; static;
  end;

  /// <summary>
  /// Headless Bounded Candidate Space (Contract §2.1, SRC-01).
  /// Bounded <= 7 candidate options.
  /// </summary>
  TEhaiCandidateSpace = record
  private
    FItems: TArray<TEhaiCandidate>;
    FRecommendedKey: Integer;
    FHasNoReliableCandidates: Boolean;
    FNoReliableMessage: string;
    FCardinality: TEhaiCardinality;
  public
    class function CreateEmpty(ACardinality: TEhaiCardinality = ecSingle): TEhaiCandidateSpace; static;
    class function CreateBounded(const AOptions: array of string;
      ARecommendedKey: Integer = 1; ACardinality: TEhaiCardinality = ecSingle): TEhaiCandidateSpace; static;
    class function CreateUnbiasedBounded(const AOptions: array of string;
      ACardinality: TEhaiCardinality = ecSingle): TEhaiCandidateSpace; static;
    procedure AddOption(AKey: Integer; const AText: string;
      const ADesc: string = ''; AIsRecommended: Boolean = False;
      APayload: NativeInt = 0; const AConsequenceHint: string = '');
    procedure SetNoReliableCandidates(const AMessage: string);
    procedure Clear;
    function Count: Integer;
    function GetItem(Index: Integer): TEhaiCandidate;
    function FindByKey(AKey: Integer; out ACandidate: TEhaiCandidate): Boolean;
    property Items[Index: Integer]: TEhaiCandidate read GetItem; default;
    property RecommendedKey: Integer read FRecommendedKey;
    property HasNoReliableCandidates: Boolean read FHasNoReliableCandidates;
    property NoReliableMessage: string read FNoReliableMessage;
    property Cardinality: TEhaiCardinality read FCardinality write FCardinality;
  end;

  /// <summary>
  /// Unified EHAI Interaction Action Payload (Contract §2, §3, §4).
  /// Carries explicit semantic intent, profile, source, override kind, and context binding.
  /// </summary>
  TEhaiInteractionAction = record
    MetaAction: TEhaiMetaAction;
    Key: Integer;                // 0..9 (or -1 for non-keyed actions)
    SelectedKeys: TArray<Integer>; // For multi-choice selections
    Text: string;                // Option title or custom entered free text
    Profile: TEhaiInvolvementProfile;
    Source: TEhaiSource;
    OverrideKind: TEhaiOverrideKind;
    Context: TEhaiContextBinding;
    AuthorityBasis: TEhaiAuthorityBasis;
    Payload: NativeInt;          // Application domain context handle
    TimestampUtc: TEhaiUtc;

    class function CreateCandidate(AKey: Integer; const AText: string;
      AProfile: TEhaiInvolvementProfile; const AContext: TEhaiContextBinding;
      APayload: NativeInt = 0; ASource: TEhaiSource = esHuman): TEhaiInteractionAction; static;

    class function CreateMultiCandidate(const ASelectedKeys: array of Integer;
      AProfile: TEhaiInvolvementProfile; const AContext: TEhaiContextBinding;
      APayload: NativeInt = 0; ASource: TEhaiSource = esHuman): TEhaiInteractionAction; static;

    class function CreateRegenerate(const AProfile: TEhaiInvolvementProfile;
      const AContext: TEhaiContextBinding; APayload: NativeInt = 0;
      ASource: TEhaiSource = esHuman): TEhaiInteractionAction; static;

    class function CreateOverride(AOverrideKind: TEhaiOverrideKind;
      const AText: string; const AProfile: TEhaiInvolvementProfile;
      const AContext: TEhaiContextBinding; APayload: NativeInt = 0;
      ASource: TEhaiSource = esHuman): TEhaiInteractionAction; static;

    class function CreateExit(const AProfile: TEhaiInvolvementProfile;
      const AContext: TEhaiContextBinding; APayload: NativeInt = 0;
      ASource: TEhaiSource = esHuman): TEhaiInteractionAction; static;

    function WithTimestampUtc(const AUtc: TEhaiUtc): TEhaiInteractionAction;
  end;

  /// <summary>
  /// Provenance and Lineage Trace Record (Contract §1 SRC-10, §4.3, L6 §2.1).
  /// </summary>
  TEhaiTraceRecord = record
    TraceId: string;
    Source: TEhaiSource;
    ActorIdentity: string;
    Action: TEhaiInteractionAction;
    SemanticEffect: TEhaiSemanticEffectKind;
    ExecutionStage: TEhaiExecutionStage;
    IsCommitted: Boolean;
    RecordedAtUtc: TEhaiUtc;
    class function Create(const ATraceId, AActor: string;
      const AAction: TEhaiInteractionAction; AEffect: TEhaiSemanticEffectKind;
      AIsCommitted: Boolean): TEhaiTraceRecord; overload; static;
    class function Create(const ATraceId, AActor: string;
      const AAction: TEhaiInteractionAction; AEffect: TEhaiSemanticEffectKind;
      AIsCommitted: Boolean; const ARecordedAtUtc: TEhaiUtc;
      AStage: TEhaiExecutionStage = eesExploratory): TEhaiTraceRecord; overload; static;
  end;

  /// <summary>
  /// Context-bound entity contract interface.
  /// </summary>
  IEhaiContextBound = interface
    ['{8A3F1B2C-9E4D-4F5A-8B6C-7D8E9F0A1B2C}']
    function GetContextBinding: TEhaiContextBinding;
  end;

  /// <summary>
  /// Source and provenance traceable entity contract interface.
  /// </summary>
  IEhaiSourceTraceable = interface
    ['{9B4E2C3D-0F5E-4A6B-9C7D-8E9F0A1B2C3D}']
    function GetSource: TEhaiSource;
    function GetActorIdentity: string;
  end;

  /// <summary>
  /// Universal EHAI Interaction Contract Interface.
  /// </summary>
  IEhaiInteractionContract = interface
    ['{AC5F3D4E-1A6F-4B7C-AD8E-9F0A1B2C3D4E}']
    function ProcessAction(const AAction: TEhaiInteractionAction;
      out ATrace: TEhaiTraceRecord): Boolean;
    function ValidateCommitment(const AAction: TEhaiInteractionAction;
      const AAuthority: TEhaiAuthorityBasis): Boolean;
  end;

// Utility functions
function EhaiKeyToMetaAction(AKey: Integer): TEhaiMetaAction;
function EhaiMetaActionToKey(AAction: TEhaiMetaAction): Integer;
function EhaiOverrideKindToStr(AKind: TEhaiOverrideKind): string;
function EhaiProfileToStr(AProfile: TEhaiInvolvementProfile): string;
function EhaiSourceToStr(ASource: TEhaiSource): string;
function EhaiExecutionStageToStr(AStage: TEhaiExecutionStage): string;
function EhaiAssistanceModeToStr(AMode: TUserAssistanceMode): string;
function EhaiPostureToStr(APosture: TEhaiInvolvementPosture): string;
function EhaiCheckContextDrift(const AInitialBinding, ACurrentBinding: TEhaiContextBinding): Boolean;
function EhaiCheckTargetSwitch(const AInitialBinding, ACurrentBinding: TEhaiContextBinding): Boolean;
function EhaiIsCandidateRejectStillApplicable(const ARejectStamp, ACurrentStamp: TEhaiRevisionStamp): Boolean;
function EhaiIsPureToolMode(AMode: TUserAssistanceMode): Boolean;
function EhaiAllowsExternalAI(AMode: TUserAssistanceMode): Boolean;
function EhaiClampPostureForMode(AMode: TUserAssistanceMode;
  ARequested: TEhaiInvolvementPosture; ARequiresMandatoryGate: Boolean = False): TEhaiInvolvementPosture;

type
  THbUiTranslateFunc = reference to function(const AKey, ADefaultZh: string): string;

procedure SetHbUiLanguageCode(const ALangCode: string);
function GetHbUiLanguageCode: string;
procedure SetHbUiTranslator(const ATranslator: THbUiTranslateFunc);
function HbUiTr(const AKey, ADefaultZh: string): string;

implementation

uses
  System.DateUtils,
  DeepBase.HB.UiLocale;

function ContainsLineBreak(const S: string): Boolean;
begin
  Result := (Pos(#10, S) > 0) or (Pos(#13, S) > 0);
end;

{ TEhaiUtc }

class function TEhaiUtc.Unset: TEhaiUtc;
begin
  Result.UnixMs := 0;
  Result.HasValue := False;
end;

class function TEhaiUtc.FromUnixMs(AUnixMs: Int64): TEhaiUtc;
begin
  Result.UnixMs := AUnixMs;
  Result.HasValue := True;
end;

class function TEhaiUtc.FromUtcDateTime(const AUtcDateTime: TDateTime): TEhaiUtc;
begin
  if AUtcDateTime <= 0.0 then
    Exit(Unset);
  Result.UnixMs := Round((AUtcDateTime - UnixDateDelta) * MSecsPerDay);
  Result.HasValue := True;
end;

class function TEhaiUtc.CaptureSystemUtcNow: TEhaiUtc;
begin
  Result := FromUtcDateTime(TTimeZone.Local.ToUniversalTime(Now));
end;

function TEhaiUtc.IsSet: Boolean;
begin
  Result := HasValue;
end;

function TEhaiUtc.ToUtcDateTime: TDateTime;
begin
  if not HasValue then
    Exit(0.0);
  Result := (UnixMs / MSecsPerDay) + UnixDateDelta;
end;

function TEhaiUtc.CompareTo(const AOther: TEhaiUtc): Integer;
begin
  if (not HasValue) and (not AOther.HasValue) then
    Exit(0);
  if not HasValue then
    Exit(-1);
  if not AOther.HasValue then
    Exit(1);
  if UnixMs < AOther.UnixMs then
    Result := -1
  else if UnixMs > AOther.UnixMs then
    Result := 1
  else
    Result := 0;
end;

function TEhaiUtc.SameUtc(const AOther: TEhaiUtc): Boolean;
begin
  Result := CompareTo(AOther) = 0;
end;

function TEhaiUtc.AddSeconds(ASeconds: Int64): TEhaiUtc;
begin
  if not HasValue then
    Exit(Unset);
  Result.UnixMs := UnixMs + (ASeconds * 1000);
  Result.HasValue := True;
end;

function TEhaiUtc.AddDays(ADays: Double): TEhaiUtc;
begin
  if not HasValue then
    Exit(Unset);
  Result.UnixMs := UnixMs + Round(ADays * MSecsPerDay);
  Result.HasValue := True;
end;

{ TEhaiTargetIdentity }

class function TEhaiTargetIdentity.Create(const AContextId, AObjectRef,
  AScope: string; ASessionGen: Int64): TEhaiTargetIdentity;
begin
  Result.ContextId := Trim(AContextId);
  Result.ObservableObjectRef := Trim(AObjectRef);
  Result.ScopeBoundary := Trim(AScope);
  Result.SessionGen := ASessionGen;
end;

function TEhaiTargetIdentity.IsValid: Boolean;
begin
  Result := (Trim(ContextId) <> '') and
            (Trim(ObservableObjectRef) <> '') and
            (Trim(ScopeBoundary) <> '') and
            (SessionGen >= 0) and
            (not ContainsLineBreak(ContextId)) and
            (not ContainsLineBreak(ObservableObjectRef)) and
            (not ContainsLineBreak(ScopeBoundary));
end;

function TEhaiTargetIdentity.SameTarget(const AOther: TEhaiTargetIdentity): Boolean;
begin
  if (not IsValid) or (not AOther.IsValid) then
    Exit(False);
  Result := (Trim(ContextId) = Trim(AOther.ContextId)) and
            (Trim(ObservableObjectRef) = Trim(AOther.ObservableObjectRef)) and
            (Trim(ScopeBoundary) = Trim(AOther.ScopeBoundary)) and
            (SessionGen = AOther.SessionGen);
end;

{ TEhaiRevisionStamp }

class function TEhaiRevisionStamp.Create(const ATarget: TEhaiTargetIdentity;
  const AInputRevision: string): TEhaiRevisionStamp;
begin
  Result.Target := ATarget;
  Result.InputRevision := Trim(AInputRevision);
end;

class function TEhaiRevisionStamp.Create(const AContextId, AObjectRef, AScope,
  AInputRevision: string; ASessionGen: Int64): TEhaiRevisionStamp;
begin
  Result.Target := TEhaiTargetIdentity.Create(AContextId, AObjectRef, AScope, ASessionGen);
  Result.InputRevision := Trim(AInputRevision);
end;

function TEhaiRevisionStamp.IsValid: Boolean;
begin
  Result := Target.IsValid and (not ContainsLineBreak(InputRevision));
end;

function TEhaiRevisionStamp.SameTarget(const AOther: TEhaiRevisionStamp): Boolean;
begin
  Result := Target.SameTarget(AOther.Target);
end;

function TEhaiRevisionStamp.SameRevision(const AOther: TEhaiRevisionStamp): Boolean;
begin
  if (not IsValid) or (not AOther.IsValid) then
    Exit(False);
  Result := SameTarget(AOther) and (Trim(InputRevision) = Trim(AOther.InputRevision));
end;

{ TEhaiAuthorityBasis }

class function TEhaiAuthorityBasis.CreateExplicit(const AHolder,
  AScope: string): TEhaiAuthorityBasis;
begin
  Result := CreateExplicit(AHolder, AScope, TEhaiUtc.Unset);
end;

class function TEhaiAuthorityBasis.CreateExplicit(const AHolder, AScope: string;
  const AEstablishedAtUtc: TEhaiUtc): TEhaiAuthorityBasis;
begin
  Result := Default(TEhaiAuthorityBasis);
  Result.Kind := eabExplicitConfirmation;
  Result.AuthorityHolder := AHolder;
  Result.ScopeBoundary := AScope;
  Result.CeilingAmount := 0.0;
  Result.ConditionExpr := '';
  Result.EstablishedAtUtc := AEstablishedAtUtc;
  Result.NotBeforeUtc := TEhaiUtc.Unset;
  Result.ExpiresAtUtc := TEhaiUtc.Unset;
end;

class function TEhaiAuthorityBasis.CreateStanding(const AHolder, AScope,
  ACondition: string; ACeiling: Double): TEhaiAuthorityBasis;
begin
  Result := CreateStandingWindow(AHolder, AScope, ACondition, ACeiling,
    TEhaiUtc.Unset, TEhaiUtc.Unset);
end;

class function TEhaiAuthorityBasis.CreateStanding(const AHolder, AScope,
  ACondition: string; ACeiling: Double;
  const AExpiresAtUtc: TEhaiUtc): TEhaiAuthorityBasis;
begin
  Result := CreateStandingWindow(AHolder, AScope, ACondition, ACeiling,
    TEhaiUtc.Unset, AExpiresAtUtc);
end;

class function TEhaiAuthorityBasis.CreateStandingWindow(const AHolder, AScope,
  ACondition: string; ACeiling: Double;
  const ANotBeforeUtc, AExpiresAtUtc: TEhaiUtc): TEhaiAuthorityBasis;
begin
  Result := Default(TEhaiAuthorityBasis);
  Result.Kind := eabStandingAuthorization;
  Result.AuthorityHolder := AHolder;
  Result.ScopeBoundary := AScope;
  Result.CeilingAmount := ACeiling;
  Result.ConditionExpr := ACondition;
  Result.EstablishedAtUtc := ANotBeforeUtc;
  Result.NotBeforeUtc := ANotBeforeUtc;
  Result.ExpiresAtUtc := AExpiresAtUtc;
end;

class function TEhaiAuthorityBasis.CreateRuleDerived(const ARuleId,
  AScope: string): TEhaiAuthorityBasis;
begin
  Result := CreateRuleDerived(ARuleId, AScope, TEhaiUtc.Unset);
end;

class function TEhaiAuthorityBasis.CreateRuleDerived(const ARuleId,
  AScope: string; const AEstablishedAtUtc: TEhaiUtc): TEhaiAuthorityBasis;
begin
  Result := Default(TEhaiAuthorityBasis);
  Result.Kind := eabRuleDerivedAuthority;
  Result.AuthorityHolder := ARuleId;
  Result.ScopeBoundary := AScope;
  Result.CeilingAmount := 0.0;
  Result.ConditionExpr := '';
  Result.EstablishedAtUtc := AEstablishedAtUtc;
  Result.NotBeforeUtc := TEhaiUtc.Unset;
  Result.ExpiresAtUtc := TEhaiUtc.Unset;
end;

function SplitScopeTokens(const ARawScope: string): TArray<string>;
var
  I, StartIdx, Count: Integer;
  Token: string;
begin
  SetLength(Result, 0);
  Count := 0;
  StartIdx := 1;
  for I := 1 to Length(ARawScope) + 1 do
  begin
    if (I > Length(ARawScope)) or CharInSet(ARawScope[I], [',', ';']) then
    begin
      Token := Trim(Copy(ARawScope, StartIdx, I - StartIdx));
      if Token <> '' then
      begin
        SetLength(Result, Count + 1);
        Result[Count] := Token;
        Inc(Count);
      end;
      StartIdx := I + 1;
    end;
  end;
end;

function SingleScopeTokenCovers(const AAuthToken, ATargetToken: string): Boolean;
var
  Prefix: string;
  AuthLen: Integer;
begin
  if (AAuthToken = '') or (ATargetToken = '') then
    Exit(False);
  // Fail-closed: bare wildcards or global aliases never authorize targets
  if (AAuthToken = '*') or SameText(AAuthToken, 'all') or SameText(AAuthToken, '*.*') then
    Exit(False);
  if (ATargetToken = '*') or (Pos('*', ATargetToken) > 0) then
    Exit(False);
  if SameText(AAuthToken, ATargetToken) then
    Exit(True);

  AuthLen := Length(AAuthToken);
  if (AuthLen > 2) and (AAuthToken[AuthLen] = '*') and
     CharInSet(AAuthToken[AuthLen - 1], ['.', '/', '\', ':']) then
  begin
    Prefix := Copy(AAuthToken, 1, AuthLen - 1);
    if Pos('*', Prefix) > 0 then
      Exit(False);
    Result := (Length(ATargetToken) > Length(Prefix)) and
              SameText(Copy(ATargetToken, 1, Length(Prefix)), Prefix);
    Exit;
  end;

  Result := False;
end;

class function TEhaiAuthorityBasis.ScopeCoversTarget(const AAuthorizedScope,
  ATargetScope: string): Boolean;
var
  AuthTokens, TargetTokens: TArray<string>;
  I, J: NativeInt;
  ItemCovered: Boolean;
begin
  // Fail-closed: Empty authorized or target scope never matches
  AuthTokens := SplitScopeTokens(AAuthorizedScope);
  TargetTokens := SplitScopeTokens(ATargetScope);
  if (Length(AuthTokens) = 0) or (Length(TargetTokens) = 0) then
    Exit(False);

  for I := 0 to High(TargetTokens) do
  begin
    ItemCovered := False;
    for J := 0 to High(AuthTokens) do
      if SingleScopeTokenCovers(AuthTokens[J], TargetTokens[I]) then
      begin
        ItemCovered := True;
        Break;
      end;
    if not ItemCovered then
      Exit(False);
  end;

  Result := True;
end;

function TEhaiAuthorityBasis.IsValidAt(const AEvalUtc: TEhaiUtc): Boolean;
begin
  if not AEvalUtc.IsSet then
    Exit(False);
  if (Trim(AuthorityHolder) = '') or (Trim(ScopeBoundary) = '') or (CeilingAmount < 0.0) then
    Exit(False);
  if NotBeforeUtc.IsSet and ExpiresAtUtc.IsSet and
     (NotBeforeUtc.UnixMs > ExpiresAtUtc.UnixMs) then
    Exit(False);
  if NotBeforeUtc.IsSet and (AEvalUtc.UnixMs < NotBeforeUtc.UnixMs) then
    Exit(False);
  if ExpiresAtUtc.IsSet and (AEvalUtc.UnixMs > ExpiresAtUtc.UnixMs) then
    Exit(False);
  Result := True;
end;

function TEhaiAuthorityBasis.CoversAt(const AScope: string; AAmount: Double;
  const AEvalUtc: TEhaiUtc): Boolean;
begin
  Result := CoversAt(AScope, AAmount, AEvalUtc, True);
end;

function TEhaiAuthorityBasis.CoversAt(const AScope: string; AAmount: Double;
  const AEvalUtc: TEhaiUtc; AConditionSatisfied: Boolean): Boolean;
begin
  if (AAmount < 0.0) or (not IsValidAt(AEvalUtc)) then
    Exit(False);

  if (Trim(ConditionExpr) <> '') and (not AConditionSatisfied) then
    Exit(False);

  if not ScopeCoversTarget(ScopeBoundary, AScope) then
    Exit(False);

  // CeilingAmount = 0.0 means no ceiling amount constraint
  if (CeilingAmount > 0.0) and (AAmount > CeilingAmount) then
    Exit(False);

  Result := True;
end;

{ TEhaiContextBinding }

class function TEhaiContextBinding.Create(const AContextId, ATitle, AStepInfo,
  AObjectRef, AScope, AAuthority: string): TEhaiContextBinding;
begin
  Result := CreateVersioned(AContextId, ATitle, AStepInfo, AObjectRef,
    AScope, AAuthority, '', 0, TEhaiUtc.Unset);
end;

class function TEhaiContextBinding.Create(const AContextId, ATitle, AStepInfo,
  AObjectRef, AScope, AAuthority: string;
  const ACreatedAtUtc: TEhaiUtc): TEhaiContextBinding;
begin
  Result := CreateVersioned(AContextId, ATitle, AStepInfo, AObjectRef,
    AScope, AAuthority, '', 0, ACreatedAtUtc);
end;

class function TEhaiContextBinding.CreateVersioned(const AContextId, ATitle,
  AStepInfo, AObjectRef, AScope, AAuthority, AInputRevision: string;
  ASessionGen: Int64): TEhaiContextBinding;
begin
  Result := CreateVersioned(AContextId, ATitle, AStepInfo, AObjectRef,
    AScope, AAuthority, AInputRevision, ASessionGen, TEhaiUtc.Unset);
end;

class function TEhaiContextBinding.CreateVersioned(const AContextId, ATitle,
  AStepInfo, AObjectRef, AScope, AAuthority, AInputRevision: string;
  ASessionGen: Int64; const ACreatedAtUtc: TEhaiUtc): TEhaiContextBinding;
begin
  Result.ContextId := Trim(AContextId);
  Result.ContextTitle := ATitle;
  Result.StepInfo := AStepInfo;
  Result.ObservableObjectRef := Trim(AObjectRef);
  Result.ScopeBoundary := Trim(AScope);
  Result.AuthorityHolder := AAuthority;
  Result.CreatedAtUtc := ACreatedAtUtc;
  Result.InputRevision := Trim(AInputRevision);
  Result.SessionGen := ASessionGen;
end;

function TEhaiContextBinding.WithCreatedAtUtc(
  const ACreatedAtUtc: TEhaiUtc): TEhaiContextBinding;
begin
  Result := Self;
  Result.CreatedAtUtc := ACreatedAtUtc;
end;

function TEhaiContextBinding.TargetIdentity: TEhaiTargetIdentity;
begin
  Result := TEhaiTargetIdentity.Create(ContextId, ObservableObjectRef,
    ScopeBoundary, SessionGen);
end;

function TEhaiContextBinding.RevisionStamp: TEhaiRevisionStamp;
begin
  Result := TEhaiRevisionStamp.Create(TargetIdentity, InputRevision);
end;

function TEhaiContextBinding.IsValid: Boolean;
begin
  Result := RevisionStamp.IsValid;
end;

function TEhaiContextBinding.SameTarget(const Other: TEhaiContextBinding): Boolean;
begin
  Result := TargetIdentity.SameTarget(Other.TargetIdentity);
end;

function TEhaiContextBinding.IsEqual(const Other: TEhaiContextBinding): Boolean;
begin
  // Strictly ignore presentation fields (ContextTitle, StepInfo, AuthorityHolder, CreatedAtUtc)
  Result := RevisionStamp.SameRevision(Other.RevisionStamp);
end;

{ TEhaiCandidate }

class function TEhaiCandidate.Create(AKey: Integer; const AText, ADesc: string;
  AIsRecommended, AEnabled: Boolean; APayload: NativeInt;
  const AConsequenceHint: string): TEhaiCandidate;
begin
  Result.Key := AKey;
  Result.Text := AText;
  Result.Description := ADesc;
  Result.ConsequenceHint := AConsequenceHint;
  Result.IsRecommended := AIsRecommended;
  Result.Enabled := AEnabled;
  Result.Payload := APayload;
end;

{ TEhaiCandidateSpace }

class function TEhaiCandidateSpace.CreateEmpty(ACardinality: TEhaiCardinality): TEhaiCandidateSpace;
begin
  SetLength(Result.FItems, 0);
  Result.FRecommendedKey := -1;
  Result.FHasNoReliableCandidates := False;
  Result.FNoReliableMessage := '';
  Result.FCardinality := ACardinality;
end;

class function TEhaiCandidateSpace.CreateBounded(const AOptions: array of string;
  ARecommendedKey: Integer; ACardinality: TEhaiCardinality): TEhaiCandidateSpace;
var
  I, Key: Integer;
begin
  Result := CreateEmpty(ACardinality);
  if ARecommendedKey = 0 then
    Result.FRecommendedKey := 0;
  for I := 0 to High(AOptions) do
  begin
    Key := I + 1;
    // Bounded <= 7 valid contextual candidates
    if Key <= 7 then
      Result.AddOption(Key, AOptions[I], '', Key = ARecommendedKey);
  end;
end;

class function TEhaiCandidateSpace.CreateUnbiasedBounded(
  const AOptions: array of string;
  ACardinality: TEhaiCardinality): TEhaiCandidateSpace;
begin
  Result := CreateBounded(AOptions, 0, ACardinality);
end;

procedure TEhaiCandidateSpace.AddOption(AKey: Integer; const AText, ADesc: string;
  AIsRecommended: Boolean; APayload: NativeInt; const AConsequenceHint: string);
var
  Idx: Integer;
begin
  if (AKey < 1) or (AKey > 7) then
    Exit; // Enforce candidate space bound 1..7

  Idx := Length(FItems);
  SetLength(FItems, Idx + 1);
  FItems[Idx] := TEhaiCandidate.Create(AKey, AText, ADesc, AIsRecommended, True,
    APayload, AConsequenceHint);
  if AIsRecommended then
    FRecommendedKey := AKey;
  FHasNoReliableCandidates := False;
end;

procedure TEhaiCandidateSpace.SetNoReliableCandidates(const AMessage: string);
begin
  // Truthful abstention resets stale items & recommended marker
  SetLength(FItems, 0);
  FRecommendedKey := -1;
  FHasNoReliableCandidates := True;
  FNoReliableMessage := AMessage;
end;

procedure TEhaiCandidateSpace.Clear;
begin
  SetLength(FItems, 0);
  FRecommendedKey := -1;
  FHasNoReliableCandidates := False;
  FNoReliableMessage := '';
end;

function TEhaiCandidateSpace.Count: Integer;
begin
  Result := Length(FItems);
end;

function TEhaiCandidateSpace.GetItem(Index: Integer): TEhaiCandidate;
begin
  if (Index >= 0) and (Index < Length(FItems)) then
    Result := FItems[Index]
  else
    FillChar(Result, SizeOf(Result), 0);
end;

function TEhaiCandidateSpace.FindByKey(AKey: Integer; out ACandidate: TEhaiCandidate): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to High(FItems) do
    if FItems[I].Key = AKey then
    begin
      ACandidate := FItems[I];
      Exit(True);
    end;
end;

function InitEhaiAction(AMeta: TEhaiMetaAction; AKey: Integer;
  const AText: string; AProfile: TEhaiInvolvementProfile;
  const AContext: TEhaiContextBinding; APayload: NativeInt; ASource: TEhaiSource;
  AOverride: TEhaiOverrideKind = eokNone): TEhaiInteractionAction;
begin
  Result := Default(TEhaiInteractionAction);
  Result.MetaAction := AMeta;
  Result.Key := AKey;
  Result.Text := AText;
  Result.Profile := AProfile;
  Result.Source := ASource;
  Result.OverrideKind := AOverride;
  Result.Context := AContext;
  Result.Payload := APayload;
  Result.TimestampUtc := TEhaiUtc.Unset;
end;

{ TEhaiInteractionAction }

class function TEhaiInteractionAction.CreateCandidate(AKey: Integer;
  const AText: string; AProfile: TEhaiInvolvementProfile;
  const AContext: TEhaiContextBinding; APayload: NativeInt;
  ASource: TEhaiSource): TEhaiInteractionAction;
begin
  Result := InitEhaiAction(emaChoose, AKey, AText, AProfile, AContext, APayload, ASource);
  SetLength(Result.SelectedKeys, 1);
  Result.SelectedKeys[0] := AKey;
end;

class function TEhaiInteractionAction.CreateMultiCandidate(
  const ASelectedKeys: array of Integer; AProfile: TEhaiInvolvementProfile;
  const AContext: TEhaiContextBinding; APayload: NativeInt;
  ASource: TEhaiSource): TEhaiInteractionAction;
var
  I: Integer;
begin
  Result := InitEhaiAction(emaChoose, -1, '', AProfile, AContext, APayload, ASource);
  SetLength(Result.SelectedKeys, Length(ASelectedKeys));
  for I := 0 to High(ASelectedKeys) do
    Result.SelectedKeys[I] := ASelectedKeys[I];
end;

class function TEhaiInteractionAction.CreateRegenerate(
  const AProfile: TEhaiInvolvementProfile;
  const AContext: TEhaiContextBinding; APayload: NativeInt;
  ASource: TEhaiSource): TEhaiInteractionAction;
begin
  Result := InitEhaiAction(emaRegenerate, 8, 'Regenerate', AProfile, AContext, APayload, ASource);
end;

class function TEhaiInteractionAction.CreateOverride(
  AOverrideKind: TEhaiOverrideKind; const AText: string;
  const AProfile: TEhaiInvolvementProfile;
  const AContext: TEhaiContextBinding; APayload: NativeInt;
  ASource: TEhaiSource): TEhaiInteractionAction;
begin
  Result := InitEhaiAction(emaReframe, 9, AText, AProfile, AContext, APayload, ASource, AOverrideKind);
end;

class function TEhaiInteractionAction.CreateExit(
  const AProfile: TEhaiInvolvementProfile;
  const AContext: TEhaiContextBinding; APayload: NativeInt;
  ASource: TEhaiSource): TEhaiInteractionAction;
begin
  Result := InitEhaiAction(emaExit, 0, 'Exit', AProfile, AContext, APayload, ASource);
end;

function TEhaiInteractionAction.WithTimestampUtc(
  const AUtc: TEhaiUtc): TEhaiInteractionAction;
begin
  Result := Self;
  Result.TimestampUtc := AUtc;
end;

{ TEhaiTraceRecord }

class function TEhaiTraceRecord.Create(const ATraceId, AActor: string;
  const AAction: TEhaiInteractionAction; AEffect: TEhaiSemanticEffectKind;
  AIsCommitted: Boolean): TEhaiTraceRecord;
begin
  Result := Create(ATraceId, AActor, AAction, AEffect, AIsCommitted,
    AAction.TimestampUtc, eesExploratory);
end;

class function TEhaiTraceRecord.Create(const ATraceId, AActor: string;
  const AAction: TEhaiInteractionAction; AEffect: TEhaiSemanticEffectKind;
  AIsCommitted: Boolean; const ARecordedAtUtc: TEhaiUtc;
  AStage: TEhaiExecutionStage): TEhaiTraceRecord;
begin
  Result.TraceId := ATraceId;
  Result.Source := AAction.Source;
  Result.ActorIdentity := AActor;
  Result.Action := AAction;
  Result.SemanticEffect := AEffect;
  Result.ExecutionStage := AStage;
  Result.IsCommitted := AIsCommitted;
  Result.RecordedAtUtc := ARecordedAtUtc;
end;

{ Utility functions }

function EhaiKeyToMetaAction(AKey: Integer): TEhaiMetaAction;
begin
  case AKey of
    8: Result := emaRegenerate;
    9: Result := emaReframe;
    0: Result := emaExit;
  else
    Result := emaChoose;
  end;
end;

function EhaiMetaActionToKey(AAction: TEhaiMetaAction): Integer;
begin
  case AAction of
    emaRegenerate: Result := 8;
    emaReframe:    Result := 9;
    emaExit:       Result := 0;
  else
    Result := 1;
  end;
end;

function EhaiOverrideKindToStr(AKind: TEhaiOverrideKind): string;
begin
  case AKind of
    eokCandidateReject:         Result := 'CandidateReject';
    eokAlternativeExpression:   Result := 'AlternativeExpression';
    eokFrameRejection:          Result := 'FrameRejection';
  else
    Result := 'None';
  end;
end;

function EhaiProfileToStr(AProfile: TEhaiInvolvementProfile): string;
begin
  case AProfile of
    eipInform:    Result := 'Inform';
    eipProvide:   Result := 'Provide';
    eipJudge:     Result := 'Judge';
    eipAuthorize: Result := 'Authorize';
    eipAct:       Result := 'Act';
  end;
end;

function EhaiSourceToStr(ASource: TEhaiSource): string;
begin
  case ASource of
    esHuman:    Result := 'Human';
    esAI:       Result := 'AI';
    esInferred: Result := 'Inferred';
    esRule:     Result := 'Rule';
    esTool:     Result := 'Tool';
    esSystem:   Result := 'System';
  end;
end;

function EhaiExecutionStageToStr(AStage: TEhaiExecutionStage): string;
begin
  case AStage of
    eesExploratory:          Result := 'Exploratory';
    eesStaged:               Result := 'Staged';
    eesReversibleCommit:     Result := 'ReversibleCommit';
    eesIrreversibleBoundary: Result := 'IrreversibleBoundary';
  end;
end;

function EhaiAssistanceModeToStr(AMode: TUserAssistanceMode): string;
begin
  case AMode of
    uamPureTool:            Result := 'PureTool';
    uamDeterministicAssist: Result := 'DeterministicAssist';
    uamFullCoShaping:       Result := 'FullCoShaping';
  end;
end;

function EhaiPostureToStr(APosture: TEhaiInvolvementPosture): string;
begin
  case APosture of
    ipSilentDirect:     Result := 'SilentDirect';
    ipAmbientCue:       Result := 'AmbientCue';
    ipInlineCoShape:    Result := 'InlineCoShape';
    ipBoundedChoice:    Result := 'BoundedChoice';
    ipMandatoryGateAsk: Result := 'MandatoryGateAsk';
  end;
end;

function EhaiCheckContextDrift(const AInitialBinding,
  ACurrentBinding: TEhaiContextBinding): Boolean;
begin
  Result := (not AInitialBinding.IsValid) or
            (not ACurrentBinding.IsValid) or
            (not AInitialBinding.IsEqual(ACurrentBinding));
end;

function EhaiCheckTargetSwitch(const AInitialBinding,
  ACurrentBinding: TEhaiContextBinding): Boolean;
begin
  Result := (not AInitialBinding.IsValid) or
            (not ACurrentBinding.IsValid) or
            (not AInitialBinding.SameTarget(ACurrentBinding));
end;

function EhaiIsCandidateRejectStillApplicable(const ARejectStamp,
  ACurrentStamp: TEhaiRevisionStamp): Boolean;
begin
  // RT-Z03b: Rejecting an option applies ONLY to the exact same target & revision
  Result := ARejectStamp.IsValid and ACurrentStamp.IsValid and
            ARejectStamp.SameRevision(ACurrentStamp);
end;

function EhaiIsPureToolMode(AMode: TUserAssistanceMode): Boolean;
begin
  Result := AMode = uamPureTool;
end;

function EhaiAllowsExternalAI(AMode: TUserAssistanceMode): Boolean;
begin
  Result := AMode = uamFullCoShaping;
end;

function EhaiClampPostureForMode(AMode: TUserAssistanceMode;
  ARequested: TEhaiInvolvementPosture;
  ARequiresMandatoryGate: Boolean): TEhaiInvolvementPosture;
begin
  if AMode = uamPureTool then
  begin
    if ARequiresMandatoryGate or (ARequested = ipMandatoryGateAsk) then
      Exit(ipMandatoryGateAsk);
    Exit(ipSilentDirect);
  end;
  if ARequiresMandatoryGate then
    Exit(ipMandatoryGateAsk);
  Result := ARequested;
end;

var
  GHbUiLangCode: string = '';
  GHbUiTranslator: THbUiTranslateFunc = nil;

function NormalizeHbUiLang(const ALangCode: string): string;
var
  S: string;
begin
  S := Trim(StringReplace(ALangCode, '_', '-', [rfReplaceAll]));
  if (S = '') or SameText(S, 'auto') or SameText(S, 'zh') or SameText(S, 'zh-CN') or SameText(S, 'zh-Hans') then
    Exit('zh-CN');
  if SameText(S, 'zh-TW') or SameText(S, 'zh-HK') or SameText(S, 'zh-MO') or SameText(S, 'zh-Hant') then
    Exit('zh-TW');
  if SameText(S, 'en') or SameText(S, 'en-US') or (Pos('en-', LowerCase(S)) = 1) then Exit('en-US');
  if SameText(S, 'ja') or SameText(S, 'ja-JP') or (Pos('ja-', LowerCase(S)) = 1) then Exit('ja-JP');
  if SameText(S, 'ko') or SameText(S, 'ko-KR') or (Pos('ko-', LowerCase(S)) = 1) then Exit('ko-KR');
  if SameText(S, 'de') or SameText(S, 'de-DE') or (Pos('de-', LowerCase(S)) = 1) then Exit('de-DE');
  if SameText(S, 'fr') or SameText(S, 'fr-FR') or (Pos('fr-', LowerCase(S)) = 1) then Exit('fr-FR');
  if SameText(S, 'es') or SameText(S, 'es-ES') or (Pos('es-', LowerCase(S)) = 1) then Exit('es-ES');
  if SameText(S, 'it') or SameText(S, 'it-IT') or (Pos('it-', LowerCase(S)) = 1) then Exit('it-IT');
  if SameText(S, 'pt') or SameText(S, 'pt-BR') or (Pos('pt-', LowerCase(S)) = 1) then Exit('pt-BR');
  if SameText(S, 'ru') or SameText(S, 'ru-RU') or (Pos('ru-', LowerCase(S)) = 1) then Exit('ru-RU');
  if SameText(S, 'nl') or SameText(S, 'nl-NL') or (Pos('nl-', LowerCase(S)) = 1) then Exit('nl-NL');
  if SameText(S, 'pl') or SameText(S, 'pl-PL') or (Pos('pl-', LowerCase(S)) = 1) then Exit('pl-PL');
  if SameText(S, 'ar') or SameText(S, 'ar-SA') or (Pos('ar-', LowerCase(S)) = 1) then Exit('ar-SA');
  if SameText(S, 'th') or SameText(S, 'th-TH') or (Pos('th-', LowerCase(S)) = 1) then Exit('th-TH');
  if SameText(S, 'vi') or SameText(S, 'vi-VN') or (Pos('vi-', LowerCase(S)) = 1) then Exit('vi-VN');
  Result := 'en-US';
end;

procedure SetHbUiLanguageCode(const ALangCode: string);
begin
  GHbUiLangCode := Trim(ALangCode);
end;

function GetHbUiLanguageCode: string;
begin
  Result := GHbUiLangCode;
end;

procedure SetHbUiTranslator(const ATranslator: THbUiTranslateFunc);
begin
  GHbUiTranslator := ATranslator;
end;

function HbUiTr(const AKey, ADefaultZh: string): string;
var
  LLang, LCustom: string;
begin
  LLang := NormalizeHbUiLang(GHbUiLangCode);
  if Assigned(GHbUiTranslator) then
  begin
    LCustom := GHbUiTranslator(AKey, ADefaultZh);
    if (LCustom <> '') and (LCustom <> AKey) and
       ((LLang = 'zh-CN') or (LCustom <> ADefaultZh)) then
      Exit(LCustom);
  end;
  if LLang = 'zh-CN' then
    Exit(ADefaultZh);
  Result := LookupHbUiBuiltin(LLang, AKey, ADefaultZh);
end;

end.
