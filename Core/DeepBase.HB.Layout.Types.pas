{ ============================================================================
  DeepBase.HB.Layout.Types - Core Layout Presets and Clamping Types
  
  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Framework-agnostic layout presets, min/max clamping, fold states,
               multi-monitor / DPI isolation keys, and 8-DIP stepping logic
               for US-04 (Splitters and Layout Presets).
  Thread Safety: Main thread / safe record value types.
  ============================================================================ }

unit DeepBase.HB.Layout.Types;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  System.Generics.Collections,
  System.JSON;

type
  /// <summary>
  /// Orientation for splitters and layout dividers.
  /// </summary>
  THbLayoutOrientation = (
    loHorizontal, // Horizontal divider (resizes heights above/below)
    loVertical    // Vertical divider (resizes widths left/right)
  );

  /// <summary>
  /// Single named layout preset with proportional ratio and boundaries.
  /// </summary>
  THbLayoutPreset = record
    PresetId: string;
    Name: string;
    Ratio: Double;          // Primary pane ratio: 0.0 .. 1.0
    MinPixels: Integer;     // Minimum pixels for target pane (DIP scaled)
    MaxPixels: Integer;     // Maximum pixels for target pane (DIP scaled)
    IsCollapsed: Boolean;   // True if pane is folded/collapsed
    class function Create(const APresetId, AName: string; ARatio: Double;
      AMinPixels: Integer = 28; AMaxPixels: Integer = 0; AIsCollapsed: Boolean = False): THbLayoutPreset; static;
  end;

  /// <summary>
  /// Multi-monitor / DPI layout isolation descriptor.
  /// Used as a unique dimension key to prevent DPI pollution across screens.
  /// </summary>
  THbLayoutContextKey = record
    AppId: string;
    UserId: string;
    SurfaceId: string;
    MonitorHash: string;
    DPI: Integer;
    class function Create(const AAppId, AUserId, ASurfaceId, AMonitorHash: string; ADPI: Integer): THbLayoutContextKey; static;
    function ToString: string;
  end;

  /// <summary>
  /// Manager for layout presets, bounds clamping, and keyboard step math.
  /// </summary>
  THbLayoutPresetManager = class
  private
    FOrientation: THbLayoutOrientation;
    FPresets: TList<THbLayoutPreset>;
    FActivePresetIndex: Integer;
    FCurrentRatio: Double;
    FMinSectionDIP: Double;
    FStepDIP: Double;
    FLastUncollapsedRatio: Double;
    FIsCollapsed: Boolean;
    function GetActivePreset: THbLayoutPreset;
  public
    constructor Create(AOrientation: THbLayoutOrientation = loVertical);
    destructor Destroy; override;

    // Presets Management
    procedure AddPreset(const APreset: THbLayoutPreset);
    procedure ClearPresets;
    function PresetCount: Integer;
    function GetPreset(AIndex: Integer): THbLayoutPreset;
    procedure SetActivePresetIndex(AIndex: Integer);

    // Geometry & Math
    function ClampSize(ASize, AMinPixels, AMaxPixels, ATotalAvailable: Integer): Integer;
    function CalculateSizeFromRatio(ATotalAvailable: Integer): Integer;
    function CalculateRatioFromSize(ASize, ATotalAvailable: Integer): Double;
    function StepSize(ACurrentSize: Integer; AStepCount: Integer; APPIScale: Double; ATotalAvailable: Integer): Integer;
    procedure ToggleCollapse;
    procedure ResetToDefault;

    // Serialization for State Persistence (US-05)
    function ExportStateJSON: string;
    procedure ImportStateJSON(const AJSON: string);

    property Orientation: THbLayoutOrientation read FOrientation write FOrientation;
    property ActivePresetIndex: Integer read FActivePresetIndex write SetActivePresetIndex;
    property ActivePreset: THbLayoutPreset read GetActivePreset;
    property CurrentRatio: Double read FCurrentRatio write FCurrentRatio;
    property MinSectionDIP: Double read FMinSectionDIP write FMinSectionDIP;
    property StepDIP: Double read FStepDIP write FStepDIP;
    property IsCollapsed: Boolean read FIsCollapsed write FIsCollapsed;
  end;

implementation

{ THbLayoutPreset }

class function THbLayoutPreset.Create(const APresetId, AName: string; ARatio: Double;
  AMinPixels: Integer; AMaxPixels: Integer; AIsCollapsed: Boolean): THbLayoutPreset;
begin
  Result.PresetId := APresetId;
  Result.Name := AName;
  Result.Ratio := EnsureRange(ARatio, 0.0, 1.0);
  Result.MinPixels := Max(0, AMinPixels);
  Result.MaxPixels := Max(0, AMaxPixels);
  Result.IsCollapsed := AIsCollapsed;
end;

{ THbLayoutContextKey }

class function THbLayoutContextKey.Create(const AAppId, AUserId, ASurfaceId,
  AMonitorHash: string; ADPI: Integer): THbLayoutContextKey;
begin
  Result.AppId := AAppId;
  Result.UserId := AUserId;
  Result.SurfaceId := ASurfaceId;
  Result.MonitorHash := AMonitorHash;
  Result.DPI := ADPI;
end;

function THbLayoutContextKey.ToString: string;
begin
  Result := Format('%s:%s:%s:%s:%d', [AppId, UserId, SurfaceId, MonitorHash, DPI]);
end;

{ THbLayoutPresetManager }

constructor THbLayoutPresetManager.Create(AOrientation: THbLayoutOrientation);
begin
  inherited Create;
  FOrientation := AOrientation;
  FPresets := TList<THbLayoutPreset>.Create;
  FActivePresetIndex := -1;
  FCurrentRatio := 0.5;
  FMinSectionDIP := 28.0; // 28 DIP minimal section requirement
  FStepDIP := 8.0;        // 8 DIP keyboard step requirement
  FLastUncollapsedRatio := 0.5;
  FIsCollapsed := False;
end;

destructor THbLayoutPresetManager.Destroy;
begin
  FPresets.Free;
  inherited Destroy;
end;

procedure THbLayoutPresetManager.AddPreset(const APreset: THbLayoutPreset);
begin
  FPresets.Add(APreset);
  if FActivePresetIndex < 0 then
    SetActivePresetIndex(0);
end;

procedure THbLayoutPresetManager.ClearPresets;
begin
  FPresets.Clear;
  FActivePresetIndex := -1;
end;

function THbLayoutPresetManager.PresetCount: Integer;
begin
  Result := FPresets.Count;
end;

function THbLayoutPresetManager.GetPreset(AIndex: Integer): THbLayoutPreset;
begin
  if (AIndex >= 0) and (AIndex < FPresets.Count) then
    Result := FPresets[AIndex]
  else
    Result := Default(THbLayoutPreset);
end;

procedure THbLayoutPresetManager.SetActivePresetIndex(AIndex: Integer);
begin
  if (AIndex >= 0) and (AIndex < FPresets.Count) then
  begin
    FActivePresetIndex := AIndex;
    var P := FPresets[AIndex];
    FCurrentRatio := P.Ratio;
    FIsCollapsed := P.IsCollapsed;
    if not FIsCollapsed then
      FLastUncollapsedRatio := FCurrentRatio;
  end;
end;

function THbLayoutPresetManager.GetActivePreset: THbLayoutPreset;
begin
  Result := GetPreset(FActivePresetIndex);
end;

function THbLayoutPresetManager.ClampSize(ASize, AMinPixels, AMaxPixels, ATotalAvailable: Integer): Integer;
var
  EffMin, EffMax: Integer;
begin
  EffMin := Max(0, AMinPixels);
  if AMaxPixels > 0 then
    EffMax := Min(ATotalAvailable, AMaxPixels)
  else
    EffMax := ATotalAvailable;

  if EffMax < EffMin then
    EffMax := EffMin;

  Result := EnsureRange(ASize, EffMin, EffMax);
end;

function THbLayoutPresetManager.CalculateSizeFromRatio(ATotalAvailable: Integer): Integer;
begin
  if FIsCollapsed then
    Exit(0);
  Result := Round(ATotalAvailable * FCurrentRatio);
end;

function THbLayoutPresetManager.CalculateRatioFromSize(ASize, ATotalAvailable: Integer): Double;
begin
  if ATotalAvailable <= 0 then
    Exit(0.5);
  Result := EnsureRange(ASize / ATotalAvailable, 0.0, 1.0);
end;

function THbLayoutPresetManager.StepSize(ACurrentSize: Integer; AStepCount: Integer;
  APPIScale: Double; ATotalAvailable: Integer): Integer;
var
  StepPx: Integer;
  NewSize: Integer;
  MinPx: Integer;
begin
  if APPIScale <= 0 then
    APPIScale := 1.0;
  StepPx := Round(FStepDIP * APPIScale);
  if StepPx < 1 then
    StepPx := 1;
  MinPx := Round(FMinSectionDIP * APPIScale);

  NewSize := ACurrentSize + (AStepCount * StepPx);
  Result := ClampSize(NewSize, MinPx, ATotalAvailable - MinPx, ATotalAvailable);
  FCurrentRatio := CalculateRatioFromSize(Result, ATotalAvailable);
  FIsCollapsed := False;
  FLastUncollapsedRatio := FCurrentRatio;
end;

procedure THbLayoutPresetManager.ToggleCollapse;
begin
  if FIsCollapsed then
  begin
    FIsCollapsed := False;
    FCurrentRatio := FLastUncollapsedRatio;
  end
  else
  begin
    FLastUncollapsedRatio := FCurrentRatio;
    FIsCollapsed := True;
    FCurrentRatio := 0.0;
  end;
end;

procedure THbLayoutPresetManager.ResetToDefault;
begin
  if (FActivePresetIndex >= 0) and (FActivePresetIndex < FPresets.Count) then
    SetActivePresetIndex(FActivePresetIndex)
  else
  begin
    FCurrentRatio := 0.5;
    FIsCollapsed := False;
    FLastUncollapsedRatio := 0.5;
  end;
end;

function THbLayoutPresetManager.ExportStateJSON: string;
var
  J: TJSONObject;
begin
  J := TJSONObject.Create;
  try
    J.AddPair('active_preset_index', TJSONNumber.Create(FActivePresetIndex));
    J.AddPair('current_ratio', TJSONNumber.Create(FCurrentRatio));
    J.AddPair('last_uncollapsed_ratio', TJSONNumber.Create(FLastUncollapsedRatio));
    J.AddPair('is_collapsed', TJSONBool.Create(FIsCollapsed));
    Result := J.ToJSON;
  finally
    J.Free;
  end;
end;

procedure THbLayoutPresetManager.ImportStateJSON(const AJSON: string);
var
  V: TJSONValue;
  J: TJSONObject;
  Val: TJSONValue;
begin
  if AJSON = '' then
    Exit;
  V := TJSONObject.ParseJSONValue(AJSON);
  if V is TJSONObject then
  begin
    J := TJSONObject(V);
    try
      Val := J.GetValue('active_preset_index');
      if Val is TJSONNumber then
        FActivePresetIndex := TJSONNumber(Val).AsInt;

      Val := J.GetValue('current_ratio');
      if Val is TJSONNumber then
        FCurrentRatio := TJSONNumber(Val).AsDouble;

      Val := J.GetValue('last_uncollapsed_ratio');
      if Val is TJSONNumber then
        FLastUncollapsedRatio := TJSONNumber(Val).AsDouble;

      Val := J.GetValue('is_collapsed');
      if Val is TJSONBool then
        FIsCollapsed := TJSONBool(Val).AsBoolean;
    finally
      J.Free;
    end;
  end;
end;

end.
