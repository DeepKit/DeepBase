{ ============================================================================
  DeepBase.HB.FourSelf.Metrics - Four-Self Delivery Quality Metric Runtime

  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Pure mathematical and statistical functions to calculate
               Four-Self delivery metrics from TTouchEvidence sequences:
               - Self-Marketing (SM): Discovery Rate, Exit Rate, Self Transition
               - Self-Onboarding (SO): Completion Rate, Drop-off Rate, Self-Resolution
               - Self-Growth (SG): Learning Gain (LG) across dual-trial interactions
               - Low-Service (LS): Support Deflection Rate (SDR >= 80%), Unresolved Rate
               - Zero PII Assertion / Local-first compliance validation
  ============================================================================ }

unit DeepBase.HB.FourSelf.Metrics;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  System.Generics.Collections,
  System.RegularExpressions,
  DeepBase.HB.Touchpoint.Types;

type
  /// <summary>
  /// Aggregated Four-Self Metrics calculated from a sequence of touchpoint evidences.
  /// </summary>
  TFourSelfMetrics = record
    TotalEvidences: Integer;
    // --- Self-Marketing (SM): 价值显影 ---
    DiscoveryCount: Integer;
    DiscoveryRate: Double;
    TouchpointExitCount: Integer;
    TouchpointExitRate: Double;
    SelfTransitionCount: Integer;
    SelfTransitionRate: Double;

    // --- Self-Onboarding (SO): 自承接 ---
    SuccessCount: Integer;
    CompletionRate: Double;
    DropOffCount: Integer;
    DropOffRate: Double;
    SelfResolutionCount: Integer;
    SelfResolutionRate: Double;

    // --- Self-Growth (SG): 自成长 ---
    FirstDwellTimeAvgMs: Double;
    SecondDwellTimeAvgMs: Double;
    LearningGainMs: Double;
    LearningGainRatio: Double;
    HasPositiveLearningGain: Boolean;

    // --- Low-Service (LS): 低客服 ---
    ExceptionCount: Integer;
    DeflectedCount: Integer;
    SupportDeflectionRate: Double;
    UnresolvedWithoutSupportCount: Integer;
    UnresolvedWithoutSupportRate: Double;
    IsLowServiceQualified: Boolean;
  end;

/// <summary>
/// Calculates Four-Self delivery metrics from a touchpoint evidence sequence.
/// Pure function: strictly deterministic, zero external state, zero side effects.
/// </summary>
function CalculateFourSelfMetrics(const AEvidences: TArray<TTouchEvidence>): TFourSelfMetrics;

/// <summary>
/// Detects presence of Personally Identifiable Information (phone numbers, ID cards, emails).
/// </summary>
function ContainsPII(const AText: string): Boolean;

/// <summary>
/// Asserts that all fields of all evidences contain ZERO PII (Local-First ironclad rule).
/// </summary>
function AssertZeroPII(const AEvidences: TArray<TTouchEvidence>): Boolean;

/// <summary>
/// Masks sensitive information with asterisks if any PII pattern is found.
/// </summary>
function MaskPII(const AText: string): string;

implementation

const
  REGEX_PHONE = '(?:(?:\+86)|(?:86))?1[3-9]\d{9}\b';
  REGEX_IDCARD = '\b\d{17}[\dXx]\b';
  REGEX_EMAIL = '\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b';

function ContainsPII(const AText: string): Boolean;
begin
  if AText = '' then
    Exit(False);
  Result := TRegEx.IsMatch(AText, REGEX_PHONE) or
            TRegEx.IsMatch(AText, REGEX_IDCARD) or
            TRegEx.IsMatch(AText, REGEX_EMAIL);
end;

function MaskPII(const AText: string): string;
var
  Match: TMatch;
  Phone: string;
begin
  Result := AText;
  if Result = '' then
    Exit;
  // 1. Phone number masking (138****5678)
  Match := TRegEx.Match(Result, '1[3-9]\d{9}');
  while Match.Success do
  begin
    Phone := Match.Value;
    Result := Result.Replace(Phone, Copy(Phone, 1, 3) + '****' + Copy(Phone, 8, 4));
    Match := Match.NextMatch;
  end;
  // 2. Email masking (t***@domain.com)
  Match := TRegEx.Match(Result, REGEX_EMAIL);
  while Match.Success do
  begin
    Result := Result.Replace(Match.Value,
      Copy(Match.Value, 1, 1) + '***' + Copy(Match.Value, Pos('@', Match.Value), MaxInt));
    Match := Match.NextMatch;
  end;
  // 3. ID card masking (1101**********2345)
  Match := TRegEx.Match(Result, REGEX_IDCARD);
  while Match.Success do
  begin
    Result := Result.Replace(Match.Value,
      Copy(Match.Value, 1, 4) + '**********' + Copy(Match.Value, 15, 4));
    Match := Match.NextMatch;
  end;
end;

function AssertZeroPII(const AEvidences: TArray<TTouchEvidence>): Boolean;
var
  I: Integer;
begin
  Result := True;
  for I := 0 to High(AEvidences) do
  begin
    if ContainsPII(AEvidences[I].TouchpointId) or
       ContainsPII(AEvidences[I].SurfaceId) or
       ContainsPII(AEvidences[I].BeforeState) or
       ContainsPII(AEvidences[I].AfterState) or
       ContainsPII(AEvidences[I].ActionType) or
       ContainsPII(AEvidences[I].ExitPosition) then
      Exit(False);
  end;
end;

function CalculateFourSelfMetrics(const AEvidences: TArray<TTouchEvidence>): TFourSelfMetrics;
var
  I, N, Half: Integer;
  Ev: TTouchEvidence;
  TpOccurrences: TDictionary<string, TList<Cardinal>>;
  List: TList<Cardinal>;
  FirstDwellSum, SecondDwellSum: Double;
  FirstDwellCount, SecondDwellCount: Integer;
  TpPair: TPair<string, TList<Cardinal>>;
begin
  FillChar(Result, SizeOf(Result), 0);
  N := Length(AEvidences);
  Result.TotalEvidences := N;
  if N = 0 then
    Exit;

  TpOccurrences := TDictionary<string, TList<Cardinal>>.Create;
  try
    for I := 0 to N - 1 do
    begin
      Ev := AEvidences[I];

      // Track dwell times by TouchpointId for Learning Gain
      if not TpOccurrences.TryGetValue(Ev.TouchpointId, List) then
      begin
        List := TList<Cardinal>.Create;
        TpOccurrences.Add(Ev.TouchpointId, List);
      end;
      List.Add(Ev.DwellTimeMs);

      // --- Self-Marketing (SM) ---
      // Voluntary self-discovery: successful, no forced prompt, no error
      if Ev.Success and (not Ev.ExitPosition.StartsWith('Force')) and (Ev.ErrorCode = 0) then
        Inc(Result.DiscoveryCount);

      // Touchpoint exit / refusal
      if (not Ev.Success) or
         Ev.ActionType.Contains('Cancel') or
         Ev.ExitPosition.Contains('Cancel') or
         Ev.ExitPosition.Contains('Exit') or
         Ev.ExitPosition.Contains('Reject') then
        Inc(Result.TouchpointExitCount);

      // Self transition: progressive state movement
      if Ev.Success and (Ev.AfterState <> '') and (Ev.AfterState <> Ev.BeforeState) then
        Inc(Result.SelfTransitionCount);

      // --- Self-Onboarding (SO) ---
      if Ev.Success then
        Inc(Result.SuccessCount)
      else
        Inc(Result.DropOffCount);

      // --- Low-Service (LS) ---
      if (not Ev.Success) or (Ev.ErrorCode <> 0) or
         Ev.BeforeState.Contains('Error') or Ev.BeforeState.Contains('Exception') or
         Ev.SupportDeflected then
      begin
        Inc(Result.ExceptionCount);
        if Ev.Success then
          Inc(Result.SelfResolutionCount);
        if Ev.SupportDeflected and Ev.Success then
          Inc(Result.DeflectedCount);
        if (not Ev.Success) and (not Ev.SupportDeflected) then
          Inc(Result.UnresolvedWithoutSupportCount);
      end;
    end;

    // Calculate SM ratios
    Result.DiscoveryRate := Result.DiscoveryCount / N;
    Result.TouchpointExitRate := Result.TouchpointExitCount / N;
    Result.SelfTransitionRate := Result.SelfTransitionCount / N;

    // Calculate SO ratios
    Result.CompletionRate := Result.SuccessCount / N;
    Result.DropOffRate := Result.DropOffCount / N;
    if Result.ExceptionCount > 0 then
      Result.SelfResolutionRate := Result.SelfResolutionCount / Result.ExceptionCount
    else
      Result.SelfResolutionRate := 1.0;

    // Calculate LS ratios
    if Result.ExceptionCount > 0 then
    begin
      Result.SupportDeflectionRate := Result.DeflectedCount / Result.ExceptionCount;
      Result.UnresolvedWithoutSupportRate := Result.UnresolvedWithoutSupportCount / Result.ExceptionCount;
    end
    else
    begin
      Result.SupportDeflectionRate := 1.0;
      Result.UnresolvedWithoutSupportRate := 0.0;
    end;
    Result.IsLowServiceQualified := (Result.SupportDeflectionRate >= 0.80) and
                                    (Result.UnresolvedWithoutSupportRate <= 0.20);

    // --- Calculate Self-Growth (SG) Learning Gain ---
    FirstDwellSum := 0;
    SecondDwellSum := 0;
    FirstDwellCount := 0;
    SecondDwellCount := 0;

    for TpPair in TpOccurrences do
    begin
      List := TpPair.Value;
      if List.Count >= 2 then
      begin
        FirstDwellSum := FirstDwellSum + List[0];
        Inc(FirstDwellCount);
        SecondDwellSum := SecondDwellSum + List[1];
        Inc(SecondDwellCount);
      end;
    end;

    // If no individual touchpoint had >= 2 visits, fall back to first-half vs second-half split
    if (FirstDwellCount = 0) and (N >= 2) then
    begin
      Half := N div 2;
      for I := 0 to Half - 1 do
      begin
        FirstDwellSum := FirstDwellSum + AEvidences[I].DwellTimeMs;
        Inc(FirstDwellCount);
      end;
      for I := Half to N - 1 do
      begin
        SecondDwellSum := SecondDwellSum + AEvidences[I].DwellTimeMs;
        Inc(SecondDwellCount);
      end;
    end;

    if FirstDwellCount > 0 then
      Result.FirstDwellTimeAvgMs := FirstDwellSum / FirstDwellCount
    else
      Result.FirstDwellTimeAvgMs := 0;

    if SecondDwellCount > 0 then
      Result.SecondDwellTimeAvgMs := SecondDwellSum / SecondDwellCount
    else
      Result.SecondDwellTimeAvgMs := 0;

    Result.LearningGainMs := Result.FirstDwellTimeAvgMs - Result.SecondDwellTimeAvgMs;
    if Result.FirstDwellTimeAvgMs > 0 then
      Result.LearningGainRatio := Result.LearningGainMs / Result.FirstDwellTimeAvgMs
    else
      Result.LearningGainRatio := 0.0;

    Result.HasPositiveLearningGain := (Result.LearningGainMs > 0);

  finally
    for TpPair in TpOccurrences do
      TpPair.Value.Free;
    TpOccurrences.Free;
  end;
end;

end.
