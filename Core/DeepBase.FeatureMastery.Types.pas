{ ============================================================================
  DeepBase.FeatureMastery.Types - Feature-Scoped Mastery Engine Contracts

  Description: Domain-agnostic feature mastery level, descriptor, and record
               contracts. Mastery is bound strictly to individual FeatureIDs
               (never global user roles) and stays invisible in UI by default.
  ============================================================================ }

unit DeepBase.FeatureMastery.Types;

interface

uses
  System.SysUtils, System.Math;

const
  C_FEATURE_MASTERY_CONFIG_CATEGORY = 'FeatureMastery';
  C_FEATURE_MASTERY_KEY_PREFIX = 'FeatureMastery.';
  C_FEATURE_MASTERY_DEFAULT_PROFICIENT_AT = 5;
  C_FEATURE_MASTERY_DEFAULT_EXPERT_AT = 12;
  C_FEATURE_MASTERY_DEFAULT_EXPLORE_WEIGHT = 100;

type
  EFeatureMasteryException = class(Exception);

  /// <summary>
  /// Feature-scoped proficiency level (0..3). Invisible background state by default.
  /// </summary>
  TFeatureMasteryLevel = (
    fmlNew = 0,
    fmlBeginner = 1,
    fmlProficient = 2,
    fmlExpert = 3
  );

  /// <summary>
  /// Persisted mastery state for a single FeatureID in DB1 (ConfigDB).
  /// </summary>
  TFeatureMasteryRecord = record
    FeatureID: string;
    Level: TFeatureMasteryLevel;
    UseCount: Integer;
    GuideCompletedCount: Integer;
    PromptDismissed: Boolean;
    LastUsedUtc: string;
    ExplorePriority: Integer;
    class function CreateDefault(const AFeatureID: string;
      AExplorePriority: Integer = C_FEATURE_MASTERY_DEFAULT_EXPLORE_WEIGHT): TFeatureMasteryRecord; static;
  end;

  /// <summary>
  /// Feature registration descriptor for mastery thresholds, discovery weight, and search.
  /// </summary>
  TFeatureMasteryDescriptor = record
    FeatureID: string;
    DisplayName: string;
    Keywords: TArray<string>;
    ContextTags: TArray<string>;
    PromoteToProficientAt: Integer;
    PromoteToExpertAt: Integer;
    ExploreWeight: Integer;
    class function Create(const AFeatureID, ADisplayName: string;
      const AKeywords: TArray<string> = nil;
      const AContextTags: TArray<string> = nil;
      APromoteToProficientAt: Integer = C_FEATURE_MASTERY_DEFAULT_PROFICIENT_AT;
      APromoteToExpertAt: Integer = C_FEATURE_MASTERY_DEFAULT_EXPERT_AT;
      AExploreWeight: Integer = C_FEATURE_MASTERY_DEFAULT_EXPLORE_WEIGHT): TFeatureMasteryDescriptor; static;
  end;

function FeatureMasteryLevelToInt(ALevel: TFeatureMasteryLevel): Integer;
function IntToFeatureMasteryLevel(AValue: Integer): TFeatureMasteryLevel;

implementation

{ TFeatureMasteryRecord }

class function TFeatureMasteryRecord.CreateDefault(const AFeatureID: string;
  AExplorePriority: Integer): TFeatureMasteryRecord;
begin
  Result := Default(TFeatureMasteryRecord);
  Result.FeatureID := Trim(AFeatureID);
  Result.Level := fmlNew;
  Result.UseCount := 0;
  Result.GuideCompletedCount := 0;
  Result.PromptDismissed := False;
  Result.LastUsedUtc := '';
  Result.ExplorePriority := AExplorePriority;
end;

{ TFeatureMasteryDescriptor }

class function TFeatureMasteryDescriptor.Create(const AFeatureID, ADisplayName: string;
  const AKeywords, AContextTags: TArray<string>;
  APromoteToProficientAt, APromoteToExpertAt, AExploreWeight: Integer): TFeatureMasteryDescriptor;
begin
  Result := Default(TFeatureMasteryDescriptor);
  Result.FeatureID := Trim(AFeatureID);
  Result.DisplayName := Trim(ADisplayName);
  Result.Keywords := Copy(AKeywords);
  Result.ContextTags := Copy(AContextTags);
  if APromoteToProficientAt <= 0 then
    Result.PromoteToProficientAt := C_FEATURE_MASTERY_DEFAULT_PROFICIENT_AT
  else
    Result.PromoteToProficientAt := APromoteToProficientAt;
  if APromoteToExpertAt < Result.PromoteToProficientAt then
    Result.PromoteToExpertAt := Max(Result.PromoteToProficientAt, C_FEATURE_MASTERY_DEFAULT_EXPERT_AT)
  else
    Result.PromoteToExpertAt := APromoteToExpertAt;
  Result.ExploreWeight := AExploreWeight;
end;

function FeatureMasteryLevelToInt(ALevel: TFeatureMasteryLevel): Integer;
begin
  Result := Ord(ALevel);
end;

function IntToFeatureMasteryLevel(AValue: Integer): TFeatureMasteryLevel;
begin
  case AValue of
    0: Result := fmlNew;
    1: Result := fmlBeginner;
    2: Result := fmlProficient;
    3: Result := fmlExpert;
  else
    if AValue < 0 then
      Result := fmlNew
    else
      Result := fmlExpert;
  end;
end;

end.
