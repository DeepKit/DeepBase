{ ============================================================================
  DeepBase.ICS.Kit - Pure RTL Contracts for the ICS Four-Piece VCL Suite

  Description: Framework-agnostic pure-RTL records and state machines (NO
               TIcsWorkspace god container, NO cross-product profile store):
               1. Honest offline / no-Key connectivity banner (05docs/15 §3.1)
               2. Three-anchored action guard & 600ms grace (05docs/16 §2.3)
               3. Multi-scenario zero-side-effect preview, blind-spot headline
                  & L1/L2 inline tweak handles (05docs/16 §4.1-§4.3)
               4. Q-* traffic-light cluster deck (<=3 yellow, pinned red)
               5. One-line N/H/T suppression rule disclosure (05docs/17 §3.3)
               6. Stateless Tier-S / A / B / X capability matrix (05docs/17 §1.3)
  ============================================================================ }

unit DeepBase.ICS.Kit;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  System.Generics.Collections,
  DeepBase.EHAI.Types,
  DeepBase.HB.DataState.Types,
  DeepBase.ICS.Contracts,
  DeepBase.ICS.Provenance;

const
  ICS_MAX_VISIBLE_YELLOW_CARDS = 3;
  ICS_MAX_YELLOW_CANDIDATES = 3;
  ICS_DEFAULT_HOVER_GRACE_MS = 600;

type
  { 1. Offline / No-Key Honest Connectivity Banner }
  TIcsConnectivityState = (
    icsOnlineReady,
    icsNoApiKey,
    icsOffline
  );

  TIcsHonestConnectivityBanner = record
    State: TIcsConnectivityState;
    DeterministicCapabilitySummary: string;
    AiAccelerationNote: string;
    class function Build(AState: TIcsConnectivityState;
      const ADeterministicScope, AAiScope: string): TIcsHonestConnectivityBanner; static;
    function FormatBannerText: string;
    function IsNoticeVisible: Boolean;
  end;

  { 2. Three-Anchored Action Bar Guard (RT08) }
  TIcsAnchoredActionGuard = record
    PrimaryActionId: string;
    PrimaryCaption: string;
    PrimaryStage: TEhaiExecutionStage;
    IsSafeToExecute: Boolean;
    PendingDecisionCount: Integer;
    BlockReason: string;
    HoverGraceMs: UInt64;
    LastPointerMoveTickMs: UInt64;
    IsPointerOverAction: Boolean;
    HasDeferredLayoutUpdate: Boolean;
    IsBound: Boolean;
    class function Create(const AActionId, ACaption: string;
      AStage: TEhaiExecutionStage;
      AHoverGraceMs: UInt64 = ICS_DEFAULT_HOVER_GRACE_MS): TIcsAnchoredActionGuard; static;
    procedure RecordPointerState(AOverAction: Boolean; ANowTickMs: UInt64);
    function CanApplyLayoutNow(ANowTickMs: UInt64): Boolean;
    function TryRebindPrimaryAction(const AActionId, ACaption: string;
      AStage: TEhaiExecutionStage; ANowTickMs: UInt64;
      out ARejectReason: string; AHumanConfirmed: Boolean = False): Boolean;
    procedure UpdateAsyncSafety(AIsSafe: Boolean; APendingCount: Integer;
      const ABlockReason: string; ANowTickMs: UInt64);
    function EffectiveButtonCaption: string;
    function EffectiveStatusNote: string;
    function ConsumeDeferredLayoutIfAllowed(ANowTickMs: UInt64): Boolean;
  end;

  { 3. Multi-Scenario Zero-Side-Effect Preview, Blind-Spot & L1/L2 Tweaks }
  TIcsScenarioOutcomeKind = (
    sokConsistent,
    sokFlipped,
    sokBlocked,
    sokUnknown
  );

  TIcsPreviewScenario = record
    ScenarioId: string;
    ScenarioLabel: string;
    ConclusionText: string;
    OutcomeKind: TIcsScenarioOutcomeKind;
    FlipConditionText: string;
    EvidenceSource: TEhaiSource;
    CoverageKind: THbDataStateKind;
    class function Create(const AScenarioId, AScenarioLabel, AConclusion: string;
      AOutcome: TIcsScenarioOutcomeKind; ASource: TEhaiSource;
      ACoverage: THbDataStateKind = dskHasData;
      const AFlipCondition: string = ''): TIcsPreviewScenario; static;
    function IsAiDerived: Boolean;
    function SourceBadgeText: string;
  end;

  TIcsBlindSpotDisclosure = record
    MainConclusion: string;
    UnverifiedScope: string;
    ConditionCaveat: string;
    class function Create(const AMainConclusion, AConditionCaveat,
      AUnverifiedScope: string): TIcsBlindSpotDisclosure; static;
    function HasDisclosure: Boolean;
    function BuildMandatoryHeadline: string;
  end;

  TIcsTweakScope = (
    itsL1Instance,
    itsL2TaskLocal,
    itsL3RuleLevel
  );

  TIcsInlineTweakSpec = record
    TweakId: string;
    LabelText: string;
    UnitSuffix: string;
    Value: Double;
    OriginalValue: Double;
    MinValue: Double;
    MaxValue: Double;
    StepValue: Double;
    Scope: TIcsTweakScope;
    StretchTargetCount: Integer;
    class function Create(const ATweakId, ALabel, AUnit: string;
      AInitial, AMin, AMax, AStep: Double;
      AStretchTargetCount: Integer = 0): TIcsInlineTweakSpec; static;
    function ClampValue(AVal: Double): Double;
    function FormatDisplay: string;
  end;

  TIcsTweakStretchProposal = record
    Active: Boolean;
    TweakId: string;
    AffectedAdditionalCount: Integer;
    StretchLabel: string;
    UndoAvailable: Boolean;
  end;

  TIcsPurePreviewEvaluator = reference to function(
    const AScenarios: TArray<TIcsPreviewScenario>;
    const ATweaks: TArray<TIcsInlineTweakSpec>): TArray<TIcsPreviewScenario>;

  TIcsMultiScenarioPreviewModel = record
    Scenarios: TArray<TIcsPreviewScenario>;
    Tweaks: TArray<TIcsInlineTweakSpec>;
    BlindSpot: TIcsBlindSpotDisclosure;
    EvaluationCount: Integer;
    LastStretch: TIcsTweakStretchProposal;
    LastTweakIndex: Integer;
    LastTweakPrevValue: Double;
    class function Create(const AScenarios: TArray<TIcsPreviewScenario>;
      const ATweaks: TArray<TIcsInlineTweakSpec>;
      const ABlindSpot: TIcsBlindSpotDisclosure): TIcsMultiScenarioPreviewModel; static;
    function FindTweakIndex(const ATweakId: string): Integer;
    function ApplyInlineTweakL1(const ATweakId: string; ADelta: Double;
      const AEvaluator: TIcsPurePreviewEvaluator): Boolean;
    function UndoLastTweak(const AEvaluator: TIcsPurePreviewEvaluator): Boolean;
    function ConfirmStretchToL2(const ATweakId: string;
      AUserConfirmed: Boolean): Boolean;
    function CloneTweaks: TArray<TIcsInlineTweakSpec>;
    function CloneScenarios: TArray<TIcsPreviewScenario>;
  end;

  { 4. Q-* Traffic-Light Cluster Deck (RT20, RT21, RT23) }
  TIcsQualityLight = (
    iqlGreenPass,
    iqlYellowWaiting,
    iqlRedHardFail
  );

  TIcsYellowDecision = (
    iydPending,
    iydAcceptCandidate,
    iydKeepOriginal,
    iydMarkIntentional
  );

  TIcsClusterCard = record
    ClusterId: string;
    RuleId: string;
    Light: TIcsQualityLight;
    Title: string;
    EvidenceSummary: string;
    OccurrenceCount: Integer;
    RemainingPendingCount: Integer;
    Candidates: TArray<string>;
    WaiverAllowed: Boolean;
    WaiverSignature: string;
    SelectedCandidateIdx: Integer;
    Decision: TIcsYellowDecision;
    DecisionScope: TIcsTweakScope;
    HonestEliminatedNote: string;
    class function CreateRed(const AClusterId, ARuleId, ATitle, AEvidence: string;
      AOccurrenceCount: Integer = 1;
      AWaiverAllowed: Boolean = False): TIcsClusterCard; static;
    class function CreateYellow(const AClusterId, ARuleId, ATitle, AEvidence: string;
      AOccurrenceCount: Integer; const ACandidates: TArray<string>;
      const AEliminatedNote: string = ''): TIcsClusterCard; static;
    class function CreateGreen(const AClusterId, ARuleId, ATitle: string;
      AOccurrenceCount: Integer = 1): TIcsClusterCard; static;
    function CanWaive: Boolean;
    function HasZeroCandidates: Boolean;
  end;

  TIcsTrafficLightDeckState = record
    Cards: TArray<TIcsClusterCard>;
    procedure Clear;
    procedure AddCard(const ACard: TIcsClusterCard);
    function FindIndex(const AClusterId: string): Integer;
    function RedCount: Integer;
    function PendingRedCount: Integer;
    function TotalYellowPendingClusters: Integer;
    function QueuedYellowCount: Integer;
    function GreenAutoSealedCount: Integer;
    function GetOrderedRedCards: TArray<TIcsClusterCard>;
    function GetVisibleYellowCards: TArray<TIcsClusterCard>;
    function TryBatchIgnoreRed: Boolean;
    function TryWaiveRed(const AClusterId, AExplicitSignature: string;
      out ARejectReason: string): Boolean;
    function TryDecideYellow(const AClusterId: string; ADecision: TIcsYellowDecision;
      ACandidateIdx: Integer; out ARejectReason: string): Boolean;
    function TryStretchYellowToL2(const AClusterId: string; AUserConfirmed: Boolean;
      out ARejectReason: string): Boolean;
  end;

  { 5. One-Line N/H/T Suppression Rule Disclosure (05docs/17 §3.3, RT-Z10) }
  TIcsSuppressionRuleDisclosure = record
    RuleId: string;
    RuleName: string;
    ScopeId: string;
    FoldedCountN: Int64;
    CumulativeHitCountH: Int64;
    LastHitLabelT: string;
    IsActive: Boolean;
    class function Create(const ARuleId, ARuleName, AScopeId: string;
      AFoldedN, ATotalHitsH: Int64; const ALastHitT: string;
      AActive: Boolean = True): TIcsSuppressionRuleDisclosure; static;
    procedure SyncFromCounter(const ACounter: TIcsSuppressionCounter;
      const ALastHitT: string);
    procedure DisableImmediately;
    function FormatOneLineDisclosure: string;
  end;

  { 6. Stateless Tier-S / A / B / X Capability Matrix (05docs/17 §1.3) }
  TIcsTierLevel = (
    itlTierS,
    itlTierA,
    itlTierB,
    itlTierX
  );

  TIcsTierCapability = (
    itcAnchoredActionBar,
    itcPureToolToggle,
    itcOfflineHonestBanner,
    itcMultiScenarioPreview,
    itcInlineTweakHandle,
    itcTrafficLightDeck,
    itcSuppressionRuleBar,
    itcBufferLedger,
    itcFlowShield,
    itcResumeStrip,
    itcIntentBaton
  );

  TIcsTierCapabilities = set of TIcsTierCapability;

  TIcsTierProfile = record
    Tier: TIcsTierLevel;
    DisplayName: string;
    Capabilities: TIcsTierCapabilities;
    ExemptNotes: string;
    class function ForTier(ATier: TIcsTierLevel;
      AHasExternalOutbox: Boolean = False): TIcsTierProfile; static;
    function Has(ACap: TIcsTierCapability): Boolean;
  end;

implementation

function StageCommitmentRank(AStage: TEhaiExecutionStage): Integer;
begin
  case AStage of
    eesExploratory:          Result := 0;
    eesStaged:               Result := 1;
    eesReversibleCommit:     Result := 2;
    eesIrreversibleBoundary: Result := 3;
  else
    Result := 3;
  end;
end;

function FormatCountOrUnavailable(AVal: Int64): string;
begin
  if AVal < 0 then
    Result := '计数不可用'
  else
    Result := IntToStr(AVal);
end;

{ TIcsHonestConnectivityBanner }

class function TIcsHonestConnectivityBanner.Build(AState: TIcsConnectivityState;
  const ADeterministicScope, AAiScope: string): TIcsHonestConnectivityBanner;
begin
  Result.State := AState;
  Result.DeterministicCapabilitySummary := Trim(ADeterministicScope);
  Result.AiAccelerationNote := Trim(AAiScope);
end;

function TIcsHonestConnectivityBanner.IsNoticeVisible: Boolean;
begin
  Result := State <> icsOnlineReady;
end;

function TIcsHonestConnectivityBanner.FormatBannerText: string;
var
  Det, Ai: string;
begin
  Det := DeterministicCapabilitySummary;
  if Det = '' then Det := HbUiTr('hb.ics.det_default', '本地确定性预演、核对与导出');
  Ai := AiAccelerationNote;
  if Ai = '' then Ai := HbUiTr('hb.ics.ai_default', 'AI 候选起草与智能归簇');
  case State of
    icsNoApiKey:
      Result := Format(HbUiTr('hb.ics.no_key_fmt', '未配置 AI Key：仍可离线使用 %s；AI 仅加速 %s'), [Det, Ai]);
    icsOffline:
      Result := Format(HbUiTr('hb.ics.offline_fmt', '当前离线：仅使用本地 %s；联网后可加速 %s'), [Det, Ai]);
  else
    Result := '';
  end;
end;

{ TIcsAnchoredActionGuard }

class function TIcsAnchoredActionGuard.Create(const AActionId, ACaption: string;
  AStage: TEhaiExecutionStage; AHoverGraceMs: UInt64): TIcsAnchoredActionGuard;
begin
  Result := Default(TIcsAnchoredActionGuard);
  Result.PrimaryActionId := Trim(AActionId);
  Result.PrimaryCaption := ACaption;
  Result.PrimaryStage := AStage;
  Result.IsSafeToExecute := True;
  Result.HoverGraceMs := AHoverGraceMs;
  Result.IsBound := Result.PrimaryActionId <> '';
end;

procedure TIcsAnchoredActionGuard.RecordPointerState(AOverAction: Boolean;
  ANowTickMs: UInt64);
begin
  IsPointerOverAction := AOverAction;
  LastPointerMoveTickMs := ANowTickMs;
end;

function TIcsAnchoredActionGuard.CanApplyLayoutNow(ANowTickMs: UInt64): Boolean;
begin
  if IsPointerOverAction then
    Exit(False);
  // Fail closed on backwards/non-monotonic tick clock while a pointer timestamp is active.
  if (LastPointerMoveTickMs > 0) and
     ((ANowTickMs < LastPointerMoveTickMs) or
      ((ANowTickMs - LastPointerMoveTickMs) < HoverGraceMs)) then
    Exit(False);
  Result := True;
end;

function TIcsAnchoredActionGuard.TryRebindPrimaryAction(const AActionId,
  ACaption: string; AStage: TEhaiExecutionStage; ANowTickMs: UInt64;
  out ARejectReason: string; AHumanConfirmed: Boolean): Boolean;
var
  Escalating: Boolean;
  CleanId: string;
begin
  ARejectReason := '';
  CleanId := Trim(AActionId);
  if CleanId = '' then
  begin
    ARejectReason := 'EMPTY_ACTION_ID_REJECTED';
    Exit(False);
  end;
  if not CanApplyLayoutNow(ANowTickMs) then
  begin
    HasDeferredLayoutUpdate := True;
    ARejectReason := 'ANTI_MISCLICK_GRACE_ACTIVE';
    Exit(False);
  end;
  Escalating := StageCommitmentRank(AStage) > StageCommitmentRank(PrimaryStage);
  if (not AHumanConfirmed) and IsBound and Escalating and
     (StageCommitmentRank(AStage) >= StageCommitmentRank(eesReversibleCommit)) then
  begin
    ARejectReason := 'SILENT_COMMITMENT_ESCALATION_BLOCKED';
    Exit(False);
  end;
  if (not AHumanConfirmed) and IsBound and
     (not SameText(PrimaryActionId, CleanId)) and
     (PrimaryCaption <> '') and (PrimaryCaption <> ACaption) and Escalating then
  begin
    ARejectReason := 'SILENT_COMMITMENT_ESCALATION_BLOCKED';
    Exit(False);
  end;
  PrimaryActionId := CleanId;
  PrimaryCaption := ACaption;
  PrimaryStage := AStage;
  IsBound := True;
  Result := True;
end;

procedure TIcsAnchoredActionGuard.UpdateAsyncSafety(AIsSafe: Boolean;
  APendingCount: Integer; const ABlockReason: string; ANowTickMs: UInt64);
begin
  // Semantic anchor: NEVER mutates PrimaryActionId, PrimaryCaption, or PrimaryStage.
  IsSafeToExecute := AIsSafe and (APendingCount <= 0);
  PendingDecisionCount := Max(0, APendingCount);
  BlockReason := Trim(ABlockReason);
  if not CanApplyLayoutNow(ANowTickMs) then
    HasDeferredLayoutUpdate := True;
end;

function TIcsAnchoredActionGuard.EffectiveButtonCaption: string;
begin
  Result := PrimaryCaption;
end;

function TIcsAnchoredActionGuard.EffectiveStatusNote: string;
begin
  if IsSafeToExecute then
    Exit('');
  if PendingDecisionCount > 0 then
    Result := Format('先确认 %d 处待决项', [PendingDecisionCount])
  else if BlockReason <> '' then
    Result := BlockReason
  else
    Result := '当前存在阻断条件，暂不可执行';
end;

function TIcsAnchoredActionGuard.ConsumeDeferredLayoutIfAllowed(
  ANowTickMs: UInt64): Boolean;
begin
  if HasDeferredLayoutUpdate and CanApplyLayoutNow(ANowTickMs) then
  begin
    HasDeferredLayoutUpdate := False;
    Exit(True);
  end;
  Result := False;
end;

{ TIcsPreviewScenario }

class function TIcsPreviewScenario.Create(const AScenarioId, AScenarioLabel,
  AConclusion: string; AOutcome: TIcsScenarioOutcomeKind; ASource: TEhaiSource;
  ACoverage: THbDataStateKind; const AFlipCondition: string): TIcsPreviewScenario;
begin
  Result := Default(TIcsPreviewScenario);
  Result.ScenarioId := Trim(AScenarioId);
  Result.ScenarioLabel := AScenarioLabel;
  Result.ConclusionText := AConclusion;
  Result.OutcomeKind := AOutcome;
  Result.EvidenceSource := ASource;
  Result.CoverageKind := ACoverage;
  Result.FlipConditionText := Trim(AFlipCondition);
end;

function TIcsPreviewScenario.IsAiDerived: Boolean;
begin
  Result := EvidenceSource in [esAI, esInferred];
end;

function TIcsPreviewScenario.SourceBadgeText: string;
begin
  case EvidenceSource of
    esHuman:    Result := '人工';
    esRule:     Result := '规则推算';
    esTool:     Result := '直接观察';
    esAI:       Result := 'AI 候选';
    esInferred: Result := '概率推断';
  else
    Result := '系统';
  end;
end;

{ TIcsBlindSpotDisclosure }

class function TIcsBlindSpotDisclosure.Create(const AMainConclusion,
  AConditionCaveat, AUnverifiedScope: string): TIcsBlindSpotDisclosure;
begin
  Result.MainConclusion := Trim(AMainConclusion);
  Result.ConditionCaveat := Trim(AConditionCaveat);
  Result.UnverifiedScope := Trim(AUnverifiedScope);
end;

function TIcsBlindSpotDisclosure.HasDisclosure: Boolean;
begin
  Result := (ConditionCaveat <> '') or (UnverifiedScope <> '');
end;

function TIcsBlindSpotDisclosure.BuildMandatoryHeadline: string;
begin
  Result := MainConclusion;
  if ConditionCaveat <> '' then
  begin
    if Result <> '' then Result := Result + '，' + ConditionCaveat
    else Result := ConditionCaveat;
  end;
  if UnverifiedScope <> '' then
  begin
    if Result <> '' then Result := Result + '；未检查：' + UnverifiedScope
    else Result := '未检查：' + UnverifiedScope;
  end;
end;

{ TIcsInlineTweakSpec }

class function TIcsInlineTweakSpec.Create(const ATweakId, ALabel, AUnit: string;
  AInitial, AMin, AMax, AStep: Double;
  AStretchTargetCount: Integer): TIcsInlineTweakSpec;
begin
  Result := Default(TIcsInlineTweakSpec);
  Result.TweakId := Trim(ATweakId);
  Result.LabelText := ALabel;
  Result.UnitSuffix := AUnit;
  Result.MinValue := Min(AMin, AMax);
  Result.MaxValue := Max(AMin, AMax);
  Result.StepValue := Max(0.0001, Abs(AStep));
  Result.Value := Result.ClampValue(AInitial);
  Result.OriginalValue := Result.Value;
  Result.Scope := itsL1Instance; // Strictly L1 default (05docs/16 §4.3)
  Result.StretchTargetCount := Max(0, AStretchTargetCount);
end;

function TIcsInlineTweakSpec.ClampValue(AVal: Double): Double;
begin
  Result := EnsureRange(AVal, MinValue, MaxValue);
end;

function TIcsInlineTweakSpec.FormatDisplay: string;
begin
  if Frac(Value) = 0.0 then
    Result := Format('%.0f%s', [Value, UnitSuffix])
  else
    Result := Format('%.2f%s', [Value, UnitSuffix]);
end;

{ TIcsMultiScenarioPreviewModel }

class function TIcsMultiScenarioPreviewModel.Create(
  const AScenarios: TArray<TIcsPreviewScenario>;
  const ATweaks: TArray<TIcsInlineTweakSpec>;
  const ABlindSpot: TIcsBlindSpotDisclosure): TIcsMultiScenarioPreviewModel;
begin
  Result := Default(TIcsMultiScenarioPreviewModel);
  Result.Scenarios := Copy(AScenarios);
  Result.Tweaks := Copy(ATweaks);
  Result.BlindSpot := ABlindSpot;
  Result.LastTweakIndex := -1;
end;

function TIcsMultiScenarioPreviewModel.FindTweakIndex(
  const ATweakId: string): Integer;
var
  I: Integer;
begin
  for I := 0 to High(Tweaks) do
    if SameText(Tweaks[I].TweakId, Trim(ATweakId)) then
      Exit(I);
  Result := -1;
end;

function TIcsMultiScenarioPreviewModel.CloneTweaks: TArray<TIcsInlineTweakSpec>;
begin
  Result := Copy(Tweaks);
end;

function TIcsMultiScenarioPreviewModel.CloneScenarios: TArray<TIcsPreviewScenario>;
begin
  Result := Copy(Scenarios);
end;

function TIcsMultiScenarioPreviewModel.ApplyInlineTweakL1(
  const ATweakId: string; ADelta: Double;
  const AEvaluator: TIcsPurePreviewEvaluator): Boolean;
var
  Idx: Integer;
  NextVal: Double;
  NextScenarios: TArray<TIcsPreviewScenario>;
begin
  Idx := FindTweakIndex(ATweakId);
  if Idx < 0 then Exit(False);
  LastTweakIndex := Idx;
  LastTweakPrevValue := Tweaks[Idx].Value;
  NextVal := Tweaks[Idx].ClampValue(Tweaks[Idx].Value + ADelta);
  Tweaks[Idx].Value := NextVal;
  Tweaks[Idx].Scope := itsL1Instance; // Never silently lift beyond L1 instance
  Inc(EvaluationCount);
  if Assigned(AEvaluator) then
  begin
    NextScenarios := AEvaluator(CloneScenarios, CloneTweaks);
    if NextScenarios <> nil then
      Scenarios := Copy(NextScenarios);
  end;
  LastStretch.Active := Tweaks[Idx].StretchTargetCount > 0;
  LastStretch.TweakId := Tweaks[Idx].TweakId;
  LastStretch.AffectedAdditionalCount := Tweaks[Idx].StretchTargetCount;
  LastStretch.UndoAvailable := True;
  if LastStretch.Active then
    LastStretch.StretchLabel := Format('已仅改本次 · 扩展至其余 %d 项',
      [LastStretch.AffectedAdditionalCount])
  else
    LastStretch.StretchLabel := '已仅改本次实例';
  Result := True;
end;

function TIcsMultiScenarioPreviewModel.UndoLastTweak(
  const AEvaluator: TIcsPurePreviewEvaluator): Boolean;
var
  NextScenarios: TArray<TIcsPreviewScenario>;
begin
  if (LastTweakIndex < 0) or (LastTweakIndex > High(Tweaks)) or
     (not LastStretch.UndoAvailable) then
    Exit(False);
  Tweaks[LastTweakIndex].Value := LastTweakPrevValue;
  Tweaks[LastTweakIndex].Scope := itsL1Instance;
  LastStretch.Active := False;
  LastStretch.UndoAvailable := False;
  Inc(EvaluationCount);
  if Assigned(AEvaluator) then
  begin
    NextScenarios := AEvaluator(CloneScenarios, CloneTweaks);
    if NextScenarios <> nil then
      Scenarios := Copy(NextScenarios);
  end;
  Result := True;
end;

function TIcsMultiScenarioPreviewModel.ConfirmStretchToL2(
  const ATweakId: string; AUserConfirmed: Boolean): Boolean;
var
  Idx: Integer;
begin
  if not AUserConfirmed then Exit(False);
  Idx := FindTweakIndex(ATweakId);
  if Idx < 0 then Exit(False);
  // Bounded escalation: L1 -> L2 task-local ONLY, never implicit global L3
  if Tweaks[Idx].Scope = itsL1Instance then
    Tweaks[Idx].Scope := itsL2TaskLocal;
  LastStretch.Active := False;
  Result := True;
end;

{ TIcsClusterCard }

class function TIcsClusterCard.CreateRed(const AClusterId, ARuleId, ATitle,
  AEvidence: string; AOccurrenceCount: Integer;
  AWaiverAllowed: Boolean): TIcsClusterCard;
begin
  Result := Default(TIcsClusterCard);
  Result.ClusterId := Trim(AClusterId);
  Result.RuleId := Trim(ARuleId);
  Result.Light := iqlRedHardFail;
  Result.Title := ATitle;
  Result.EvidenceSummary := AEvidence;
  Result.OccurrenceCount := Max(1, AOccurrenceCount);
  Result.RemainingPendingCount := Result.OccurrenceCount;
  Result.WaiverAllowed := AWaiverAllowed;
  Result.SelectedCandidateIdx := -1;
  Result.Decision := iydPending;
  Result.DecisionScope := itsL1Instance;
end;

class function TIcsClusterCard.CreateYellow(const AClusterId, ARuleId, ATitle,
  AEvidence: string; AOccurrenceCount: Integer; const ACandidates: TArray<string>;
  const AEliminatedNote: string): TIcsClusterCard;
var
  KeepLen, I: Integer;
begin
  Result := Default(TIcsClusterCard);
  Result.ClusterId := Trim(AClusterId);
  Result.RuleId := Trim(ARuleId);
  Result.Light := iqlYellowWaiting;
  Result.Title := ATitle;
  Result.EvidenceSummary := AEvidence;
  Result.OccurrenceCount := Max(1, AOccurrenceCount);
  Result.RemainingPendingCount := Result.OccurrenceCount;
  KeepLen := Min(Length(ACandidates), ICS_MAX_YELLOW_CANDIDATES);
  SetLength(Result.Candidates, KeepLen);
  for I := 0 to KeepLen - 1 do
    Result.Candidates[I] := ACandidates[I];
  Result.SelectedCandidateIdx := -1;
  Result.Decision := iydPending;
  Result.DecisionScope := itsL1Instance;
  Result.HonestEliminatedNote := Trim(AEliminatedNote);
  if (KeepLen = 0) and (Result.HonestEliminatedNote = '') then
    Result.HonestEliminatedNote := '未取得达标候选方案，原内容未改，问题仍未决';
end;

class function TIcsClusterCard.CreateGreen(const AClusterId, ARuleId,
  ATitle: string; AOccurrenceCount: Integer): TIcsClusterCard;
begin
  Result := Default(TIcsClusterCard);
  Result.ClusterId := Trim(AClusterId);
  Result.RuleId := Trim(ARuleId);
  Result.Light := iqlGreenPass;
  Result.Title := ATitle;
  Result.OccurrenceCount := Max(1, AOccurrenceCount);
  Result.RemainingPendingCount := 0;
  Result.SelectedCandidateIdx := -1;
  Result.Decision := iydPending;
  Result.DecisionScope := itsL1Instance;
end;

function TIcsClusterCard.CanWaive: Boolean;
begin
  Result := (Light <> iqlRedHardFail) or WaiverAllowed;
end;

function TIcsClusterCard.HasZeroCandidates: Boolean;
begin
  Result := (Light = iqlYellowWaiting) and (Length(Candidates) = 0);
end;

{ TIcsTrafficLightDeckState }

procedure TIcsTrafficLightDeckState.Clear;
begin
  SetLength(Cards, 0);
end;

procedure TIcsTrafficLightDeckState.AddCard(const ACard: TIcsClusterCard);
var
  N: Integer;
begin
  if Trim(ACard.ClusterId) = '' then
    raise EArgumentException.Create('TIcsClusterCard requires non-empty ClusterId.');
  N := Length(Cards);
  SetLength(Cards, N + 1);
  Cards[N] := ACard;
end;

function TIcsTrafficLightDeckState.FindIndex(const AClusterId: string): Integer;
var
  I: Integer;
begin
  for I := 0 to High(Cards) do
    if SameText(Cards[I].ClusterId, Trim(AClusterId)) then
      Exit(I);
  Result := -1;
end;

function TIcsTrafficLightDeckState.RedCount: Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(Cards) do
    if Cards[I].Light = iqlRedHardFail then
      Inc(Result);
end;

function TIcsTrafficLightDeckState.PendingRedCount: Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(Cards) do
    if (Cards[I].Light = iqlRedHardFail) and (Trim(Cards[I].WaiverSignature) = '') then
      Inc(Result);
end;

function TIcsTrafficLightDeckState.TotalYellowPendingClusters: Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(Cards) do
    if (Cards[I].Light = iqlYellowWaiting) and (Cards[I].RemainingPendingCount > 0) then
      Inc(Result);
end;

function TIcsTrafficLightDeckState.QueuedYellowCount: Integer;
begin
  Result := Max(0, TotalYellowPendingClusters - ICS_MAX_VISIBLE_YELLOW_CARDS);
end;

function TIcsTrafficLightDeckState.GreenAutoSealedCount: Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(Cards) do
    if Cards[I].Light = iqlGreenPass then
      Inc(Result, Cards[I].OccurrenceCount);
end;

function TIcsTrafficLightDeckState.GetOrderedRedCards: TArray<TIcsClusterCard>;
var
  I, Cnt: Integer;
begin
  Cnt := 0;
  SetLength(Result, Length(Cards));
  for I := 0 to High(Cards) do
    if Cards[I].Light = iqlRedHardFail then
    begin
      Result[Cnt] := Cards[I];
      Inc(Cnt);
    end;
  SetLength(Result, Cnt);
end;

function TIcsTrafficLightDeckState.GetVisibleYellowCards: TArray<TIcsClusterCard>;
var
  I, Cnt: Integer;
begin
  Cnt := 0;
  SetLength(Result, ICS_MAX_VISIBLE_YELLOW_CARDS);
  for I := 0 to High(Cards) do
    if (Cards[I].Light = iqlYellowWaiting) and (Cards[I].RemainingPendingCount > 0) then
    begin
      Result[Cnt] := Cards[I];
      Inc(Cnt);
      if Cnt >= ICS_MAX_VISIBLE_YELLOW_CARDS then
        Break;
    end;
  SetLength(Result, Cnt);
end;

function TIcsTrafficLightDeckState.TryBatchIgnoreRed: Boolean;
begin
  // Hard invariant (RT23): batch ignore of red hard-fail cards is forbidden.
  Result := False;
end;

function TIcsTrafficLightDeckState.TryWaiveRed(const AClusterId,
  AExplicitSignature: string; out ARejectReason: string): Boolean;
var
  Idx: Integer;
begin
  Idx := FindIndex(AClusterId);
  if Idx < 0 then
  begin
    ARejectReason := 'CARD_NOT_FOUND';
    Exit(False);
  end;
  if Cards[Idx].Light <> iqlRedHardFail then
  begin
    ARejectReason := 'NOT_RED_CARD';
    Exit(False);
  end;
  if not Cards[Idx].WaiverAllowed then
  begin
    ARejectReason := 'WAIVER_FORBIDDEN_HARD_GATE';
    Exit(False);
  end;
  if Trim(AExplicitSignature) = '' then
  begin
    ARejectReason := 'SIGNATURE_REQUIRED';
    Exit(False);
  end;
  Cards[Idx].WaiverSignature := Trim(AExplicitSignature);
  Cards[Idx].RemainingPendingCount := 0;
  ARejectReason := '';
  Result := True;
end;

function TIcsTrafficLightDeckState.TryDecideYellow(const AClusterId: string;
  ADecision: TIcsYellowDecision; ACandidateIdx: Integer;
  out ARejectReason: string): Boolean;
var
  Idx: Integer;
  WasPending: Boolean;
begin
  ARejectReason := '';
  Idx := FindIndex(AClusterId);
  if Idx < 0 then
  begin
    ARejectReason := 'CARD_NOT_FOUND';
    Exit(False);
  end;
  if Cards[Idx].Light <> iqlYellowWaiting then
  begin
    ARejectReason := 'NOT_YELLOW_CARD';
    Exit(False);
  end;
  if ADecision = iydPending then
  begin
    ARejectReason := 'INVALID_DECISION';
    Exit(False);
  end;
  if ADecision = iydAcceptCandidate then
  begin
    if Length(Cards[Idx].Candidates) = 0 then
    begin
      ARejectReason := 'NO_QUALIFIED_CANDIDATES';
      Exit(False);
    end;
    if (ACandidateIdx < 0) or (ACandidateIdx >= Length(Cards[Idx].Candidates)) then
    begin
      ARejectReason := 'INVALID_CANDIDATE_INDEX';
      Exit(False);
    end;
    Cards[Idx].SelectedCandidateIdx := ACandidateIdx;
  end
  else
    Cards[Idx].SelectedCandidateIdx := -1;

  WasPending := Cards[Idx].Decision = iydPending;
  Cards[Idx].Decision := ADecision;
  Cards[Idx].DecisionScope := itsL1Instance; // Strictly L1 on first click (RT20)
  // Idempotent: re-deciding the same cluster card must not burn another pending item.
  if WasPending and (Cards[Idx].RemainingPendingCount > 0) then
    Dec(Cards[Idx].RemainingPendingCount);
  Result := True;
end;

function TIcsTrafficLightDeckState.TryStretchYellowToL2(const AClusterId: string;
  AUserConfirmed: Boolean; out ARejectReason: string): Boolean;
var
  Idx: Integer;
begin
  if not AUserConfirmed then
  begin
    ARejectReason := 'CONFIRMATION_REQUIRED';
    Exit(False);
  end;
  Idx := FindIndex(AClusterId);
  if Idx < 0 then
  begin
    ARejectReason := 'CARD_NOT_FOUND';
    Exit(False);
  end;
  if Cards[Idx].Light <> iqlYellowWaiting then
  begin
    ARejectReason := 'NOT_YELLOW_CARD';
    Exit(False);
  end;
  if Cards[Idx].Decision = iydPending then
  begin
    ARejectReason := 'DECISION_REQUIRED_BEFORE_STRETCH';
    Exit(False);
  end;
  Cards[Idx].DecisionScope := itsL2TaskLocal;
  Cards[Idx].RemainingPendingCount := 0;
  ARejectReason := '';
  Result := True;
end;

{ TIcsSuppressionRuleDisclosure }

class function TIcsSuppressionRuleDisclosure.Create(const ARuleId, ARuleName,
  AScopeId: string; AFoldedN, ATotalHitsH: Int64; const ALastHitT: string;
  AActive: Boolean): TIcsSuppressionRuleDisclosure;
begin
  Result.RuleId := Trim(ARuleId);
  Result.RuleName := Trim(ARuleName);
  Result.ScopeId := Trim(AScopeId);
  Result.FoldedCountN := AFoldedN;
  Result.CumulativeHitCountH := ATotalHitsH;
  Result.LastHitLabelT := Trim(ALastHitT);
  Result.IsActive := AActive;
end;

procedure TIcsSuppressionRuleDisclosure.SyncFromCounter(
  const ACounter: TIcsSuppressionCounter; const ALastHitT: string);
begin
  FoldedCountN := ACounter.SuppressedN;
  CumulativeHitCountH := ACounter.TotalT;
  LastHitLabelT := Trim(ALastHitT);
end;

procedure TIcsSuppressionRuleDisclosure.DisableImmediately;
begin
  IsActive := False;
end;

function TIcsSuppressionRuleDisclosure.FormatOneLineDisclosure: string;
var
  LastLbl: string;
begin
  if not IsActive then
  begin
    if (Trim(RuleId) = '') or SameText(Trim(RuleId), 'none') then
      Exit('当前无生效折叠规则');
    Exit(Format('已停用规则「%s」：所有同类提示已恢复显示', [RuleName]));
  end;
  LastLbl := LastHitLabelT;
  if LastLbl = '' then LastLbl := '计数不可用';
  Result := Format('已按「%s」折叠 %s 条：本范围累计命中 %s 次，最近命中 %s',
    [RuleName, FormatCountOrUnavailable(FoldedCountN),
     FormatCountOrUnavailable(CumulativeHitCountH), LastLbl]);
end;

{ TIcsTierProfile }

class function TIcsTierProfile.ForTier(ATier: TIcsTierLevel;
  AHasExternalOutbox: Boolean): TIcsTierProfile;
begin
  Result := Default(TIcsTierProfile);
  Result.Tier := ATier;
  case ATier of
    itlTierS:
      begin
        Result.DisplayName := 'Tier-S 极简瞬时级';
        Result.Capabilities := [itcAnchoredActionBar, itcPureToolToggle,
          itcOfflineHonestBanner];
        Result.ExemptNotes := '豁免心流护盾、复温、跨器信封、残局缓冲与红绿灯簇';
      end;
    itlTierA:
      begin
        Result.DisplayName := 'Tier-A 常驻守夜级';
        Result.Capabilities := [itcAnchoredActionBar, itcPureToolToggle,
          itcOfflineHonestBanner, itcMultiScenarioPreview, itcInlineTweakHandle,
          itcTrafficLightDeck, itcSuppressionRuleBar, itcBufferLedger,
          itcFlowShield];
        Result.ExemptNotes := '豁免创作靶心归己校准与多 POV 标本库';
      end;
    itlTierB:
      begin
        Result.DisplayName := 'Tier-B 深度创作与论证级';
        Result.Capabilities := [itcAnchoredActionBar, itcPureToolToggle,
          itcOfflineHonestBanner, itcMultiScenarioPreview, itcInlineTweakHandle,
          itcTrafficLightDeck, itcSuppressionRuleBar, itcFlowShield,
          itcResumeStrip];
        if AHasExternalOutbox then
          Include(Result.Capabilities, itcBufferLedger);
        Result.ExemptNotes := '无外部实时投递副作用时豁免外部发送缓冲队列';
      end;
    itlTierX:
      begin
        Result.DisplayName := 'Tier-X 跨器接力枢纽级';
        Result.Capabilities := [itcAnchoredActionBar, itcPureToolToggle,
          itcOfflineHonestBanner, itcMultiScenarioPreview, itcIntentBaton];
        Result.ExemptNotes := '单次无状态传递豁免长周期复盘账本';
      end;
  end;
end;

function TIcsTierProfile.Has(ACap: TIcsTierCapability): Boolean;
begin
  Result := ACap in Capabilities;
end;

end.
