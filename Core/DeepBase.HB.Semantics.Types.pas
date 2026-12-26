{ ============================================================================
  DeepBase.HB.Semantics.Types - Pure-RTL HB Semantic Supplement & Gate Contract

  Description: Zero-DB1, zero-VCL, zero-FMX, zero-Winapi pure RTL supplement
               aligned with D1=A (reusing EHAI, ICS.Provenance, ICS.Dependency,
               and Gate.Verdict as single sources of truth):
               - THbContentKind, THbActionRole, THbRiskLevel, THbConfirmRequirement
               - THbVerificationStatus (alias to TIcsVerifyResult)
               - THbEpistemicProvenance (Assumptions, SupersedesId, EvidenceRef)
               - THbValidityGuard (SessionId, BaseRevision, ObservableHash,
                 RequestGen, ExpiresAtUtc) -> fail-closed TGateVerdict
               - THbCommitmentRequest / THbCommitmentSubmission /
                 EvaluateCommitmentGate -> fail-closed TGateVerdict
  ============================================================================ }

unit DeepBase.HB.Semantics.Types;

interface

uses
  System.SysUtils,
  DeepBase.EHAI.Types,
  DeepBase.ICS.Contracts,
  DeepBase.ICS.Provenance,
  DeepBase.ICS.Dependency,
  DeepBase.Gate.Verdict;

type
  /// <summary>
  /// Semantic classification of content presented in HB surfaces.
  /// Ordinal 0 (hckUnspecified) indicates unclassified content.
  /// </summary>
  THbContentKind = (
    hckUnspecified,
    hckFact,
    hckDraft,
    hckSuggestion,
    hckHypothesis,
    hckWarning,
    hckDecisionRecord
  );

  /// <summary>
  /// Orthogonal role classification for commands and actions.
  /// Ordinal 0 (harStandardTool) preserves backward compatibility with
  /// Default(THbCommandItem).
  /// </summary>
  THbActionRole = (
    harStandardTool,
    harNavigation,
    harReadOnly,
    harSafetyGate,
    harAiAssist,
    harCommit,
    harDestructive
  );

  /// <summary>
  /// Fail-closed action risk level. Ordinal 0 (hrlUnspecified) cannot pass
  /// commitment gate evaluation.
  /// </summary>
  THbRiskLevel = (
    hrlUnspecified,
    hrlLow,
    hrlMedium,
    hrlHigh,
    hrlCritical
  );

  /// <summary>
  /// Required confirmation strength. Callers cannot downgrade below the floor
  /// implied by THbRiskLevel.
  /// </summary>
  THbConfirmRequirement = (
    hcrUnset,
    hcrNone,
    hcrSingleClick,
    hcrExplicitConfirm,
    hcrReasonRequired,
    hcrStrongReasonRequired
  );

  /// <summary>
  /// SSOT alias reusing DeepBase.ICS.Dependency.TIcsVerifyResult (vrTrue,
  /// vrFalse, vrUnknown) rather than defining a parallel verification enum.
  /// </summary>
  THbVerificationStatus = DeepBase.ICS.Dependency.TIcsVerifyResult;

  /// <summary>
  /// Epistemic provenance metadata extending existing EHAI source and ICS
  /// epistemic state with assumptions, supersession chain, and evidence link.
  /// </summary>
  THbEpistemicProvenance = record
    Source: TEhaiSource;
    EpistemicState: TIcsEpistemicState;
    Verification: THbVerificationStatus;
    ContentKind: THbContentKind;
    Assumptions: TArray<string>;
    SupersedesId: string;
    EvidenceRef: string;
    RecordedAtUtc: TEhaiUtc;
    class function CreateHumanFact(const AEvidenceRef: string;
      const ARecordedAtUtc: TEhaiUtc;
      const ASupersedesId: string = ''): THbEpistemicProvenance; static;
    class function CreateAiSuggestion(const AAssumptions: array of string;
      const AEvidenceRef: string; const ARecordedAtUtc: TEhaiUtc;
      const ASupersedesId: string = ''): THbEpistemicProvenance; static;
    class function CreateHypothesis(const AAssumptions: array of string;
      const AEvidenceRef: string; const ARecordedAtUtc: TEhaiUtc;
      const ASupersedesId: string = ''): THbEpistemicProvenance; static;
    function HasAssumptions: Boolean;
    function IsHumanConfirmed: Boolean;
    function CloneAssumptions: TArray<string>;
  end;

  /// <summary>
  /// Context freshness and observable snapshot guard evaluated fail-closed
  /// before executing user-confirmed commitments.
  /// </summary>
  THbValidityGuard = record
    SessionId: string;
    BaseRevision: Int64;
    ObservableHash: string;
    RequestGen: Int64;
    ExpiresAtUtc: TEhaiUtc;
    class function Create(const ASessionId: string; ABaseRevision: Int64;
      const AObservableHash: string; ARequestGen: Int64;
      const AExpiresAtUtc: TEhaiUtc): THbValidityGuard; static;
    function IsWellFormed: Boolean;
    function ValidateAgainst(const ACurrentSessionId: string;
      ACurrentRevision: Int64; const ACurrentObservableHash: string;
      AMinRequestGen: Int64; const ANowUtc: TEhaiUtc): TGateVerdict;
  end;

  /// <summary>
  /// Request envelope consumed by THbRiskConfirmBar and THbCommitmentGateDialog.
  /// </summary>
  THbCommitmentRequest = record
    ActionId: string;
    Title: string;
    Summary: string;
    BoundaryNotice: string;
    RiskLevel: THbRiskLevel;
    ConfirmRequirement: THbConfirmRequirement;
    Validity: THbValidityGuard;
    MinReasonLength: Integer;
    ConfirmButtonCaption: string;
    CancelButtonCaption: string;
    class function Create(const AActionId, ATitle, ASummary: string;
      ARiskLevel: THbRiskLevel; AConfirmRequirement: THbConfirmRequirement;
      const AValidity: THbValidityGuard;
      const ABoundaryNotice: string = '';
      AMinReasonLength: Integer = 0): THbCommitmentRequest; static;
  end;

  /// <summary>
  /// Caller submission snapshot evaluated against THbCommitmentRequest.
  /// </summary>
  THbCommitmentSubmission = record
    UserConfirmed: Boolean;
    TriggeredByBareHotkey: Boolean;
    ReasonText: string;
    CurrentSessionId: string;
    CurrentRevision: Int64;
    CurrentObservableHash: string;
    MinRequestGen: Int64;
    EvaluatedAtUtc: TEhaiUtc;
  end;

  /// <summary>
  /// Semantic information density level shared across HB widgets and hosts.
  /// </summary>
  THbDetailLevel = (
    hdlCompact,
    hdlStandard,
    hdlDetailed
  );

  /// <summary>
  /// Policy governing when background work may interrupt user attention.
  /// </summary>
  THbInterruptPolicy = (
    hipNever,
    hipSilentCue,
    hipSoftBanner,
    hipRequireAck
  );

  /// <summary>
  /// Logical focus-return contract across native VCL and hosted WebView2 surfaces.
  /// </summary>
  THbFocusAnchor = record
    AnchorId: string;
    LogicalSurfaceId: string;
    RestoreOnEscape: Boolean;
    ReturnPriority: Integer;
    CapturedAtUtc: TEhaiUtc;
    class function Create(const AAnchorId, ALogicalSurfaceId: string;
      ARestoreOnEscape: Boolean; const ACapturedAtUtc: TEhaiUtc;
      AReturnPriority: Integer = 0): THbFocusAnchor; static;
    function IsValid: Boolean;
    function ShouldReturnOnEscape: Boolean;
  end;

  /// <summary>
  /// Pure data-layer resume reference interoperating with SSOT TIcsResumeAnchor.
  /// </summary>
  THbResumeRef = record
    AnchorId: string;
    TargetLabel: string;
    StepSummary: string;
    CursorToken: string;
    PolicyDigest: string;
    Sensitivity: TIcsAnchorSensitivity;
    SavedAtUtc: TEhaiUtc;
    class function Create(const AAnchorId, ATargetLabel, AStepSummary,
      ACursorToken, APolicyDigest: string; ASensitivity: TIcsAnchorSensitivity;
      const ASavedAtUtc: TEhaiUtc): THbResumeRef; static;
    class function FromResumeAnchor(const AAnchor: TIcsResumeAnchor;
      const ACursorToken: string = '';
      const APolicyDigest: string = ''): THbResumeRef; static;
    function ToResumeAnchor(const AConfidentialDetail: string = ''): TIcsResumeAnchor;
    function IsEmpty: Boolean;
    function FormatSummary(APresentationMode: Boolean): string;
  end;

  /// <summary>
  /// Unified progress value supporting determinate 0..100 and indeterminate (-1).
  /// </summary>
  THbProgressValue = record
    Percent: Integer;
    StageLabel: string;
    CompletedUnits: Int64;
    TotalUnits: Int64;
    class function Indeterminate(const AStageLabel: string = ''): THbProgressValue; static;
    class function Determinate(APercent: Integer;
      const AStageLabel: string = ''): THbProgressValue; static;
    class function FromRatio(ACompleted, ATotal: Int64;
      const AStageLabel: string = ''): THbProgressValue; static;
    function IsIndeterminate: Boolean;
    function NormalizedPercent: Integer;
    function FormatLabel: string;
  end;

function HbEffectiveConfirmRequirement(ARisk: THbRiskLevel;
  ADeclared: THbConfirmRequirement): THbConfirmRequirement;
function HbRequiresReason(ARisk: THbRiskLevel;
  ADeclared: THbConfirmRequirement): Boolean;
function HbForbidsBareHotkey(ARisk: THbRiskLevel;
  ADeclared: THbConfirmRequirement): Boolean;
function HbRiskLevelToLabel(ARisk: THbRiskLevel): string;
function HbContentKindToLabel(AKind: THbContentKind): string;
function HbDetailLevelToLabel(ALevel: THbDetailLevel): string;
function HbInterruptPolicyAllowsPrompt(APolicy: THbInterruptPolicy): Boolean;
function EvaluateCommitmentGate(const ARequest: THbCommitmentRequest;
  const ASubmission: THbCommitmentSubmission): TGateVerdict;

implementation

function CopyStringArray(const AValues: array of string): TArray<string>;
var
  I: Integer;
begin
  SetLength(Result, Length(AValues));
  for I := 0 to High(AValues) do
    Result[I] := AValues[I];
end;

function RiskFloorRequirement(ARisk: THbRiskLevel;
  ADeclared: THbConfirmRequirement): THbConfirmRequirement;
begin
  case ARisk of
    hrlLow:
      if ADeclared = hcrUnset then
        Result := hcrSingleClick
      else
        Result := hcrNone;
    hrlMedium:
      Result := hcrExplicitConfirm;
    hrlHigh:
      Result := hcrReasonRequired;
    hrlCritical:
      Result := hcrStrongReasonRequired;
  else
    // Fail-closed floor for unspecified risk levels.
    Result := hcrStrongReasonRequired;
  end;
end;

function HbEffectiveConfirmRequirement(ARisk: THbRiskLevel;
  ADeclared: THbConfirmRequirement): THbConfirmRequirement;
var
  LFloor: THbConfirmRequirement;
begin
  LFloor := RiskFloorRequirement(ARisk, ADeclared);
  if Ord(ADeclared) > Ord(LFloor) then
    Result := ADeclared
  else
    Result := LFloor;
end;

function HbRequiresReason(ARisk: THbRiskLevel;
  ADeclared: THbConfirmRequirement): Boolean;
begin
  Result := (ARisk in [hrlUnspecified, hrlHigh, hrlCritical]) or
    (Ord(HbEffectiveConfirmRequirement(ARisk, ADeclared)) >= Ord(hcrReasonRequired));
end;

function HbForbidsBareHotkey(ARisk: THbRiskLevel;
  ADeclared: THbConfirmRequirement): Boolean;
begin
  Result := (ARisk in [hrlUnspecified, hrlHigh, hrlCritical]) or
    (Ord(HbEffectiveConfirmRequirement(ARisk, ADeclared)) >= Ord(hcrReasonRequired));
end;

function HbRiskLevelToLabel(ARisk: THbRiskLevel): string;
begin
  case ARisk of
    hrlLow:      Result := '低风险';
    hrlMedium:   Result := '中风险';
    hrlHigh:     Result := '高风险';
    hrlCritical: Result := '危级';
  else
    Result := '未分级';
  end;
end;

function HbContentKindToLabel(AKind: THbContentKind): string;
begin
  case AKind of
    hckFact:           Result := '事实';
    hckDraft:          Result := '草稿';
    hckSuggestion:     Result := '建议';
    hckHypothesis:     Result := '假设';
    hckWarning:        Result := '警示';
    hckDecisionRecord: Result := '裁决记录';
  else
    Result := '未分类';
  end;
end;

{ THbEpistemicProvenance }

class function THbEpistemicProvenance.CreateHumanFact(
  const AEvidenceRef: string; const ARecordedAtUtc: TEhaiUtc;
  const ASupersedesId: string): THbEpistemicProvenance;
begin
  Result := Default(THbEpistemicProvenance);
  Result.Source := esHuman;
  Result.EpistemicState := iesHumanConfirmed;
  Result.Verification := vrTrue;
  Result.ContentKind := hckFact;
  Result.SupersedesId := Trim(ASupersedesId);
  Result.EvidenceRef := Trim(AEvidenceRef);
  Result.RecordedAtUtc := ARecordedAtUtc;
end;

class function THbEpistemicProvenance.CreateAiSuggestion(
  const AAssumptions: array of string; const AEvidenceRef: string;
  const ARecordedAtUtc: TEhaiUtc;
  const ASupersedesId: string): THbEpistemicProvenance;
begin
  Result := Default(THbEpistemicProvenance);
  Result.Source := esAI;
  Result.EpistemicState := iesAIProposed;
  Result.Verification := vrUnknown;
  Result.ContentKind := hckSuggestion;
  Result.Assumptions := CopyStringArray(AAssumptions);
  Result.SupersedesId := Trim(ASupersedesId);
  Result.EvidenceRef := Trim(AEvidenceRef);
  Result.RecordedAtUtc := ARecordedAtUtc;
end;

class function THbEpistemicProvenance.CreateHypothesis(
  const AAssumptions: array of string; const AEvidenceRef: string;
  const ARecordedAtUtc: TEhaiUtc;
  const ASupersedesId: string): THbEpistemicProvenance;
begin
  Result := Default(THbEpistemicProvenance);
  Result.Source := esInferred;
  Result.EpistemicState := iesUnresolved;
  Result.Verification := vrUnknown;
  Result.ContentKind := hckHypothesis;
  Result.Assumptions := CopyStringArray(AAssumptions);
  Result.SupersedesId := Trim(ASupersedesId);
  Result.EvidenceRef := Trim(AEvidenceRef);
  Result.RecordedAtUtc := ARecordedAtUtc;
end;

function THbEpistemicProvenance.HasAssumptions: Boolean;
begin
  Result := Length(Assumptions) > 0;
end;

function THbEpistemicProvenance.IsHumanConfirmed: Boolean;
begin
  Result := (Source = esHuman) and (EpistemicState = iesHumanConfirmed);
end;

function THbEpistemicProvenance.CloneAssumptions: TArray<string>;
begin
  Result := Copy(Assumptions);
end;

{ THbValidityGuard }

class function THbValidityGuard.Create(const ASessionId: string;
  ABaseRevision: Int64; const AObservableHash: string; ARequestGen: Int64;
  const AExpiresAtUtc: TEhaiUtc): THbValidityGuard;
begin
  Result.SessionId := Trim(ASessionId);
  Result.BaseRevision := ABaseRevision;
  Result.ObservableHash := Trim(AObservableHash);
  Result.RequestGen := ARequestGen;
  Result.ExpiresAtUtc := AExpiresAtUtc;
end;

function THbValidityGuard.IsWellFormed: Boolean;
begin
  Result := (Trim(SessionId) <> '') and
            (BaseRevision >= 0) and
            (Trim(ObservableHash) <> '') and
            (RequestGen > 0) and
            ExpiresAtUtc.IsSet;
end;

function THbValidityGuard.ValidateAgainst(const ACurrentSessionId: string;
  ACurrentRevision: Int64; const ACurrentObservableHash: string;
  AMinRequestGen: Int64; const ANowUtc: TEhaiUtc): TGateVerdict;
var
  LGuardSession, LCurSession: string;
  LGuardHash, LCurHash: string;
begin
  Result := Default(TGateVerdict);
  LGuardSession := Trim(SessionId);
  LCurSession := Trim(ACurrentSessionId);
  if (LGuardSession = '') or (LCurSession = '') or (LGuardSession <> LCurSession) then
  begin
    Result := TGateVerdict.Rejected('VALIDITY_SESSION_MISMATCH');
    Exit;
  end;

  if (BaseRevision < 0) or (BaseRevision <> ACurrentRevision) then
  begin
    Result := TGateVerdict.Rejected('VALIDITY_REVISION_STALE');
    Exit;
  end;

  LGuardHash := Trim(ObservableHash);
  LCurHash := Trim(ACurrentObservableHash);
  if (LGuardHash = '') or (LCurHash = '') or (not SameText(LGuardHash, LCurHash)) then
  begin
    Result := TGateVerdict.Rejected('VALIDITY_OBSERVABLE_HASH_MISMATCH');
    Exit;
  end;

  if (RequestGen <= 0) or (RequestGen < AMinRequestGen) then
  begin
    Result := TGateVerdict.Rejected('VALIDITY_REQUEST_GEN_STALE');
    Exit;
  end;

  if (not ExpiresAtUtc.IsSet) or (not ANowUtc.IsSet) then
  begin
    Result := TGateVerdict.Rejected('VALIDITY_EXPIRY_UNSET');
    Exit;
  end;

  if ANowUtc.CompareTo(ExpiresAtUtc) > 0 then
  begin
    Result := TGateVerdict.Rejected('VALIDITY_EXPIRED');
    Exit;
  end;

  Result := TGateVerdict.Approved('VALIDITY_OK');
end;

{ THbCommitmentRequest }

class function THbCommitmentRequest.Create(const AActionId, ATitle,
  ASummary: string; ARiskLevel: THbRiskLevel;
  AConfirmRequirement: THbConfirmRequirement;
  const AValidity: THbValidityGuard; const ABoundaryNotice: string;
  AMinReasonLength: Integer): THbCommitmentRequest;
begin
  Result := Default(THbCommitmentRequest);
  Result.ActionId := Trim(AActionId);
  Result.Title := ATitle;
  Result.Summary := ASummary;
  Result.BoundaryNotice := ABoundaryNotice;
  Result.RiskLevel := ARiskLevel;
  Result.ConfirmRequirement := AConfirmRequirement;
  Result.Validity := AValidity;
  if AMinReasonLength > 0 then
    Result.MinReasonLength := AMinReasonLength
  else if HbRequiresReason(ARiskLevel, AConfirmRequirement) then
    Result.MinReasonLength := 1
  else
    Result.MinReasonLength := 0;
end;

function EvaluateCommitmentGate(const ARequest: THbCommitmentRequest;
  const ASubmission: THbCommitmentSubmission): TGateVerdict;
var
  LMinLen: Integer;
  LValidityVerdict: TGateVerdict;
begin
  Result := Default(TGateVerdict);

  if not ASubmission.UserConfirmed then
  begin
    Result := TGateVerdict.Rejected('COMMITMENT_CANCELLED');
    Exit;
  end;

  if Trim(ARequest.ActionId) = '' then
  begin
    Result := TGateVerdict.Rejected('COMMITMENT_ACTION_ID_EMPTY');
    Exit;
  end;

  if ARequest.RiskLevel = hrlUnspecified then
  begin
    Result := TGateVerdict.Rejected('COMMITMENT_RISK_UNSPECIFIED');
    Exit;
  end;

  if HbForbidsBareHotkey(ARequest.RiskLevel, ARequest.ConfirmRequirement) and
     ASubmission.TriggeredByBareHotkey then
  begin
    Result := TGateVerdict.Rejected('COMMITMENT_BARE_HOTKEY_FORBIDDEN');
    Exit;
  end;

  if HbRequiresReason(ARequest.RiskLevel, ARequest.ConfirmRequirement) then
  begin
    LMinLen := ARequest.MinReasonLength;
    if LMinLen < 1 then
      LMinLen := 1;
    if Length(Trim(ASubmission.ReasonText)) < LMinLen then
    begin
      Result := TGateVerdict.Rejected('COMMITMENT_REASON_REQUIRED');
      Exit;
    end;
  end;

  LValidityVerdict := ARequest.Validity.ValidateAgainst(
    ASubmission.CurrentSessionId,
    ASubmission.CurrentRevision,
    ASubmission.CurrentObservableHash,
    ASubmission.MinRequestGen,
    ASubmission.EvaluatedAtUtc);
  if not LValidityVerdict.IsApproved then
  begin
    Result := LValidityVerdict;
    Exit;
  end;

  Result := TGateVerdict.Approved('COMMITMENT_APPROVED');
end;

function HbDetailLevelToLabel(ALevel: THbDetailLevel): string;
begin
  case ALevel of
    hdlCompact:  Result := '简洁';
    hdlStandard: Result := '标准';
    hdlDetailed: Result := '详尽';
  else
    Result := '标准';
  end;
end;

function HbInterruptPolicyAllowsPrompt(APolicy: THbInterruptPolicy): Boolean;
begin
  Result := APolicy in [hipSoftBanner, hipRequireAck];
end;

{ THbFocusAnchor }

class function THbFocusAnchor.Create(const AAnchorId, ALogicalSurfaceId: string;
  ARestoreOnEscape: Boolean; const ACapturedAtUtc: TEhaiUtc;
  AReturnPriority: Integer): THbFocusAnchor;
begin
  Result := Default(THbFocusAnchor);
  Result.AnchorId := Trim(AAnchorId);
  Result.LogicalSurfaceId := Trim(ALogicalSurfaceId);
  Result.RestoreOnEscape := ARestoreOnEscape;
  Result.ReturnPriority := AReturnPriority;
  Result.CapturedAtUtc := ACapturedAtUtc;
end;

function THbFocusAnchor.IsValid: Boolean;
begin
  Result := (Trim(AnchorId) <> '') and (Trim(LogicalSurfaceId) <> '');
end;

function THbFocusAnchor.ShouldReturnOnEscape: Boolean;
begin
  Result := IsValid and RestoreOnEscape;
end;

{ THbResumeRef }

class function THbResumeRef.Create(const AAnchorId, ATargetLabel, AStepSummary,
  ACursorToken, APolicyDigest: string; ASensitivity: TIcsAnchorSensitivity;
  const ASavedAtUtc: TEhaiUtc): THbResumeRef;
begin
  Result := Default(THbResumeRef);
  Result.AnchorId := Trim(AAnchorId);
  Result.TargetLabel := Trim(ATargetLabel);
  Result.StepSummary := AStepSummary;
  Result.CursorToken := Trim(ACursorToken);
  Result.PolicyDigest := Trim(APolicyDigest);
  Result.Sensitivity := ASensitivity;
  Result.SavedAtUtc := ASavedAtUtc;
end;

class function THbResumeRef.FromResumeAnchor(const AAnchor: TIcsResumeAnchor;
  const ACursorToken, APolicyDigest: string): THbResumeRef;
begin
  Result := THbResumeRef.Create(AAnchor.AnchorId, AAnchor.TargetLabel,
    AAnchor.LastStepSummary, ACursorToken, APolicyDigest,
    AAnchor.Sensitivity, AAnchor.SavedAtUtc);
end;

function THbResumeRef.ToResumeAnchor(
  const AConfidentialDetail: string): TIcsResumeAnchor;
begin
  Result := TIcsResumeAnchor.Create(AnchorId, TargetLabel, StepSummary,
    AConfidentialDetail, Sensitivity, SavedAtUtc);
end;

function THbResumeRef.IsEmpty: Boolean;
begin
  Result := (Trim(AnchorId) = '') and (Trim(TargetLabel) = '') and
            (Trim(CursorToken) = '');
end;

function THbResumeRef.FormatSummary(APresentationMode: Boolean): string;
var
  LAnchor: TIcsResumeAnchor;
begin
  LAnchor := ToResumeAnchor('');
  Result := LAnchor.FormatVisibleText(APresentationMode);
end;

{ THbProgressValue }

class function THbProgressValue.Indeterminate(
  const AStageLabel: string): THbProgressValue;
begin
  Result := Default(THbProgressValue);
  Result.Percent := -1;
  Result.StageLabel := AStageLabel;
  Result.CompletedUnits := 0;
  Result.TotalUnits := 0;
end;

class function THbProgressValue.Determinate(APercent: Integer;
  const AStageLabel: string): THbProgressValue;
begin
  Result := Default(THbProgressValue);
  if APercent < 0 then
    Result.Percent := -1
  else if APercent > 100 then
    Result.Percent := 100
  else
    Result.Percent := APercent;
  Result.StageLabel := AStageLabel;
  Result.CompletedUnits := 0;
  Result.TotalUnits := 0;
end;

class function THbProgressValue.FromRatio(ACompleted, ATotal: Int64;
  const AStageLabel: string): THbProgressValue;
var
  LPct: Integer;
begin
  Result := Default(THbProgressValue);
  Result.StageLabel := AStageLabel;
  Result.CompletedUnits := ACompleted;
  Result.TotalUnits := ATotal;
  if ATotal <= 0 then
  begin
    Result.Percent := -1;
    Exit;
  end;
  if ACompleted <= 0 then
    LPct := 0
  else if ACompleted >= ATotal then
    LPct := 100
  else
    LPct := Integer((ACompleted * 100) div ATotal);
  Result.Percent := LPct;
end;

function THbProgressValue.IsIndeterminate: Boolean;
begin
  Result := Percent < 0;
end;

function THbProgressValue.NormalizedPercent: Integer;
begin
  if Percent < 0 then
    Result := -1
  else if Percent > 100 then
    Result := 100
  else
    Result := Percent;
end;

function THbProgressValue.FormatLabel: string;
var
  LPct: Integer;
  LLabel: string;
begin
  LPct := NormalizedPercent;
  LLabel := Trim(StageLabel);
  if LPct < 0 then
  begin
    if LLabel <> '' then
      Result := LLabel + '（进行中）'
    else
      Result := '进行中';
  end
  else if LLabel <> '' then
    Result := Format('%s（%d%%）', [LLabel, LPct])
  else
    Result := Format('%d%%', [LPct]);
end;

end.
