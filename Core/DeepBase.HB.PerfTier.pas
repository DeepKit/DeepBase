{ ============================================================================
  DeepBase.HB.PerfTier - Frame-Rate Driven Visual Performance Degradation Tier
  
  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Framework-agnostic performance degradation engine.
               Samples frame intervals via a sliding window, evaluates
               performance tiers with hysteresis (delayed upgrade, instant downgrade),
               and governs Acrylic blur, multi-pass shadow, and motion animations.
  ============================================================================ }

unit DeepBase.HB.PerfTier;

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.Diagnostics;

type
  /// <summary>
  /// Visual performance degradation tiers:
  /// - pfFull: Frame rate >= 50 fps (frame interval <= 20ms). Full acrylic blur,
  ///   multi-pass soft shadows, smooth micro-transitions and sweep animations.
  /// - pfReduced: Frame rate between 25 and 50 fps (frame interval <= 40ms).
  ///   Drops acrylic blur and multi-pass shadows (switches to solid color),
  ///   preserves essential opacity fades.
  /// - pfStatic: Frame rate < 25 fps (frame interval > 40ms).
  ///   Disables all animation timers, immediate opacity jump, zero blur/shadow.
  /// </summary>
  THbPerfTierLevel = (pfFull, pfReduced, pfStatic);

  THbPerfTier = class
  public const
    WINDOW_SIZE = 10;
    UPGRADE_REQUIRED_STREAKS = 3;
    THRESHOLD_FULL_MS = 20.0;    // >= 50 fps
    THRESHOLD_REDUCED_MS = 40.0; // >= 25 fps
    IDLE_GAP_RESET_MS = 250.0;   // Ignore idle gaps between separate animations
  private
    class var FLock: TCriticalSection;
    class var FCurrentTier: THbPerfTierLevel;
    class var FManualOverride: Boolean;
    class var FManualTier: THbPerfTierLevel;
    class var FSamples: array[0..WINDOW_SIZE - 1] of Double;
    class var FSampleIndex: Integer;
    class var FSampleCount: Integer;
    class var FUpgradeStreak: Integer;
    class var FStopwatch: TStopwatch;

    class procedure EvaluateWindow(AWindowComplete: Boolean); static;
  public
    class constructor Create;
    class destructor Destroy;

    class procedure Reset; static;
    class procedure RecordFrameInterval(AIntervalMs: Double); static;
    class procedure RecordTick; static;

    class procedure SetManualOverride(ALevel: THbPerfTierLevel; AEnable: Boolean = True); static;
    class function Current: THbPerfTierLevel; static;
    class function CanAnimate: Boolean; static;
    class function CanBlur: Boolean; static;
    class function CanMultiShadow: Boolean; static;
    class function ShadowPassCount: Integer; static;
    class function AverageIntervalMs: Double; static;
    class function SampleCount: Integer; static;
  end;

implementation

{ THbPerfTier }

class constructor THbPerfTier.Create;
begin
  FLock := TCriticalSection.Create;
  FStopwatch := TStopwatch.Create;
  Reset;
end;

class destructor THbPerfTier.Destroy;
begin
  FLock.Free;
end;

class procedure THbPerfTier.Reset;
var
  I: Integer;
begin
  FLock.Enter;
  try
    FCurrentTier := pfFull;
    FManualOverride := False;
    FManualTier := pfFull;
    FSampleIndex := 0;
    FSampleCount := 0;
    FUpgradeStreak := 0;
    for I := 0 to WINDOW_SIZE - 1 do
      FSamples[I] := 0.0;
    FStopwatch.Reset;
  finally
    FLock.Leave;
  end;
end;

class procedure THbPerfTier.EvaluateWindow(AWindowComplete: Boolean);
var
  I: Integer;
  Sum, Avg: Double;
  TargetTier: THbPerfTierLevel;
begin
  if FManualOverride then
    Exit;

  // Fail-closed: only evaluate when sliding window is full
  if FSampleCount < WINDOW_SIZE then
    Exit;

  Sum := 0.0;
  for I := 0 to WINDOW_SIZE - 1 do
    Sum := Sum + FSamples[I];
  Avg := Sum / WINDOW_SIZE;

  if Avg <= THRESHOLD_FULL_MS then
    TargetTier := pfFull
  else if Avg <= THRESHOLD_REDUCED_MS then
    TargetTier := pfReduced
  else
    TargetTier := pfStatic;

  // Hysteresis & Instant Downgrade:
  // TargetTier > FCurrentTier: frame rate dropped (downgrade) -> instant switch!
  // TargetTier < FCurrentTier: frame rate recovered (upgrade) -> requires UPGRADE_REQUIRED_STREAKS consecutive full windows!
  if TargetTier > FCurrentTier then
  begin
    FCurrentTier := TargetTier;
    FUpgradeStreak := 0;
  end
  else if (TargetTier < FCurrentTier) and AWindowComplete then
  begin
    Inc(FUpgradeStreak);
    if FUpgradeStreak >= UPGRADE_REQUIRED_STREAKS then
    begin
      FCurrentTier := TargetTier;
      FUpgradeStreak := 0;
    end;
  end
  else if TargetTier = FCurrentTier then
  begin
    FUpgradeStreak := 0;
  end;
end;

class procedure THbPerfTier.RecordFrameInterval(AIntervalMs: Double);
var
  WindowComplete: Boolean;
begin
  if AIntervalMs < 0.0 then
    Exit;

  FLock.Enter;
  try
    FSamples[FSampleIndex] := AIntervalMs;
    FSampleIndex := (FSampleIndex + 1) mod WINDOW_SIZE;
    if FSampleCount < WINDOW_SIZE then
      Inc(FSampleCount);
    WindowComplete := (FSampleIndex = 0) and (FSampleCount = WINDOW_SIZE);

    EvaluateWindow(WindowComplete);
  finally
    FLock.Leave;
  end;
end;

class procedure THbPerfTier.RecordTick;
var
  ElapsedMs: Double;
begin
  FLock.Enter;
  try
    if not FStopwatch.IsRunning then
    begin
      FStopwatch.Start;
      Exit;
    end;

    ElapsedMs := FStopwatch.Elapsed.TotalMilliseconds;
    FStopwatch.Reset;
    FStopwatch.Start;
    if ElapsedMs > IDLE_GAP_RESET_MS then
      Exit;
    RecordFrameInterval(ElapsedMs);
  finally
    FLock.Leave;
  end;
end;

class procedure THbPerfTier.SetManualOverride(ALevel: THbPerfTierLevel; AEnable: Boolean);
begin
  FLock.Enter;
  try
    FManualOverride := AEnable;
    FManualTier := ALevel;
  finally
    FLock.Leave;
  end;
end;

class function THbPerfTier.Current: THbPerfTierLevel;
begin
  FLock.Enter;
  try
    if FManualOverride then
      Result := FManualTier
    else
      Result := FCurrentTier;
  finally
    FLock.Leave;
  end;
end;

class function THbPerfTier.CanAnimate: Boolean;
begin
  Result := (Current <> pfStatic);
end;

class function THbPerfTier.CanBlur: Boolean;
begin
  Result := (Current = pfFull);
end;

class function THbPerfTier.CanMultiShadow: Boolean;
begin
  Result := (Current = pfFull);
end;

class function THbPerfTier.ShadowPassCount: Integer;
begin
  if Current = pfFull then
    Result := 3
  else
    Result := 0;
end;

class function THbPerfTier.AverageIntervalMs: Double;
var
  I: Integer;
  Sum: Double;
begin
  FLock.Enter;
  try
    if FSampleCount = 0 then
      Exit(0.0);
    Sum := 0.0;
    for I := 0 to FSampleCount - 1 do
      Sum := Sum + FSamples[I];
    Result := Sum / FSampleCount;
  finally
    FLock.Leave;
  end;
end;

class function THbPerfTier.SampleCount: Integer;
begin
  FLock.Enter;
  try
    Result := FSampleCount;
  finally
    FLock.Leave;
  end;
end;

end.
