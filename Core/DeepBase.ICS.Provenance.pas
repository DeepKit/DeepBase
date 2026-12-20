{ ============================================================================
  DeepBase.ICS.Provenance - Epistemic Provenance, N/H/T & Rule Review State

  Version: 1.0 (DEEPBASE-ICS-W3.5, Delphi 13.1 Win64 / Cross-Platform RTL)
  Description: Pure RTL epistemic tracking orthogonal to TEhaiSource:
               - Four-state TIcsEpistemicState locking behavioral execution
               - Neutral N/H/T suppression disclosure counter
               - Deterministic rule review lifecycle transitions
  ============================================================================ }

unit DeepBase.ICS.Provenance;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  DeepBase.EHAI.Types;

type
  /// <summary>
  /// Epistemic confirmation state, explicitly orthogonal to TEhaiSource.
  /// </summary>
  TIcsEpistemicState = (
    iesHumanConfirmed,
    iesAIProposed,
    iesDerived,
    iesUnresolved
  );

  TIcsParentLookupFunc = TFunc<string, string, Boolean>;

  TIcsProvenanceTag = record
    State: TIcsEpistemicState;
    SpecId: string;
    SpecDigest: string;
    ConfirmedBy: string;
    ParentSpecId: string;
    ParentSpecDigest: string;
    ConfirmedAtUtc: TEhaiUtc;
    class function HumanConfirmed(const ASpecId, ASpecDigest,
      AConfirmedBy: string;
      const AConfirmedAtUtc: TEhaiUtc): TIcsProvenanceTag; static;
    class function AIProposed(const ASpecId,
      ASpecDigest: string): TIcsProvenanceTag; static;
    class function Derived(const ASpecId, ASpecDigest, AParentSpecId,
      AParentSpecDigest: string): TIcsProvenanceTag; static;
    class function Unresolved(
      const ASpecId: string = ''): TIcsProvenanceTag; static;
    function CanAuthorizeBehavioralExecution(
      const AParentLookup: TIcsParentLookupFunc): Boolean;
  end;

  TIcsSuppressionCounter = record
    SuppressedN: Int64;
    HighRiskH: Int64;
    TotalT: Int64;
    procedure Reset;
    procedure RecordEvent(ASuppressed, AHighRisk: Boolean);
    function FormatDisclosureLine: string;
  end;

  TIcsRuleReviewState = (
    rrsActive,
    rrsNeedsReview,
    rrsStaleCandidate
  );

  TIcsRuleReviewEvent = (
    rreHumanOverride,
    rreContextDrift,
    rreFalsePositiveVeto,
    rreHumanReconfirmed,
    rreRetired
  );

function AdvanceRuleReviewState(ACurrent: TIcsRuleReviewState;
  AEvent: TIcsRuleReviewEvent): TIcsRuleReviewState;

implementation

{ TIcsProvenanceTag }

class function TIcsProvenanceTag.HumanConfirmed(const ASpecId, ASpecDigest,
  AConfirmedBy: string; const AConfirmedAtUtc: TEhaiUtc): TIcsProvenanceTag;
begin
  Result := Default(TIcsProvenanceTag);
  Result.State := iesHumanConfirmed;
  Result.SpecId := Trim(ASpecId);
  Result.SpecDigest := Trim(ASpecDigest);
  Result.ConfirmedBy := Trim(AConfirmedBy);
  Result.ConfirmedAtUtc := AConfirmedAtUtc;
end;

class function TIcsProvenanceTag.AIProposed(const ASpecId,
  ASpecDigest: string): TIcsProvenanceTag;
begin
  Result := Default(TIcsProvenanceTag);
  Result.State := iesAIProposed;
  Result.SpecId := Trim(ASpecId);
  Result.SpecDigest := Trim(ASpecDigest);
  Result.ConfirmedAtUtc := TEhaiUtc.Unset;
end;

class function TIcsProvenanceTag.Derived(const ASpecId, ASpecDigest,
  AParentSpecId, AParentSpecDigest: string): TIcsProvenanceTag;
begin
  Result := Default(TIcsProvenanceTag);
  Result.State := iesDerived;
  Result.SpecId := Trim(ASpecId);
  Result.SpecDigest := Trim(ASpecDigest);
  Result.ParentSpecId := Trim(AParentSpecId);
  Result.ParentSpecDigest := Trim(AParentSpecDigest);
  Result.ConfirmedAtUtc := TEhaiUtc.Unset;
end;

class function TIcsProvenanceTag.Unresolved(
  const ASpecId: string): TIcsProvenanceTag;
begin
  Result := Default(TIcsProvenanceTag);
  Result.State := iesUnresolved;
  Result.SpecId := Trim(ASpecId);
  Result.ConfirmedAtUtc := TEhaiUtc.Unset;
end;

function TIcsProvenanceTag.CanAuthorizeBehavioralExecution(
  const AParentLookup: TIcsParentLookupFunc): Boolean;
begin
  case State of
    iesHumanConfirmed:
      Result := (Trim(SpecId) <> '') and
                (Trim(SpecDigest) <> '') and
                (Trim(ConfirmedBy) <> '');

    iesDerived:
      begin
        if (Trim(SpecId) = '') or (Trim(SpecDigest) = '') or
           (Trim(ParentSpecId) = '') or (Trim(ParentSpecDigest) = '') or
           (not Assigned(AParentLookup)) then
          Exit(False);
        try
          Result := AParentLookup(Trim(ParentSpecId), Trim(ParentSpecDigest));
        except
          Result := False;
        end;
      end;

    iesAIProposed,
    iesUnresolved:
      Result := False;
  else
    Result := False;
  end;
end;

{ TIcsSuppressionCounter }

procedure TIcsSuppressionCounter.Reset;
begin
  SuppressedN := 0;
  HighRiskH := 0;
  TotalT := 0;
end;

procedure TIcsSuppressionCounter.RecordEvent(ASuppressed, AHighRisk: Boolean);
begin
  Inc(TotalT);
  if ASuppressed then
    Inc(SuppressedN);
  if AHighRisk then
    Inc(HighRiskH);
end;

function TIcsSuppressionCounter.FormatDisclosureLine: string;
begin
  Result := Format('已按规则静默 N=%d | 高敏拦截 H=%d | 累计 T=%d',
    [SuppressedN, HighRiskH, TotalT]);
end;

function AdvanceRuleReviewState(ACurrent: TIcsRuleReviewState;
  AEvent: TIcsRuleReviewEvent): TIcsRuleReviewState;
begin
  case ACurrent of
    rrsActive:
      case AEvent of
        rreHumanOverride,
        rreContextDrift:      Result := rrsNeedsReview;
        rreFalsePositiveVeto,
        rreRetired:           Result := rrsStaleCandidate;
        rreHumanReconfirmed:  Result := rrsActive;
      else
        Result := rrsNeedsReview;
      end;

    rrsNeedsReview:
      case AEvent of
        rreHumanReconfirmed:  Result := rrsActive;
        rreFalsePositiveVeto,
        rreRetired:           Result := rrsStaleCandidate;
        rreHumanOverride,
        rreContextDrift:      Result := rrsNeedsReview;
      else
        Result := rrsNeedsReview;
      end;

    rrsStaleCandidate:
      case AEvent of
        rreHumanReconfirmed:  Result := rrsActive;
      else
        Result := rrsStaleCandidate;
      end;
  else
    Result := rrsStaleCandidate;
  end;
end;

end.
