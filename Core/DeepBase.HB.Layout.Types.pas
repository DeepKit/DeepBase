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

const
  /// <summary>折叠窄坞宽度（DIP，会话常量）</summary>
  HB_THREE_COLUMN_DOCK_DIP = 48.0;

type
  /// <summary>
  /// Orientation for splitters and layout dividers.
  /// </summary>
  THbLayoutOrientation = (
    loHorizontal, // Horizontal divider (resizes heights above/below)
    loVertical    // Vertical divider (resizes widths left/right)
  );

  /// <summary>
  /// 三栏坞区角色（WO-20261213-038 WP1·响应式三栏零重挂）。
  /// 追加式枚举：前三值 ordinal 0/1/2 冻结，仅尾部追加。
  /// </summary>
  THbLayoutSlotKind = (
    lskLeft,    // 0: 左区（可折叠为窄坞 / 隐藏）
    lskCenter,  // 1: 中区（主内容，恒可达）
    lskRight    // 2: 右区（可折叠为窄坞 / 隐藏）
  );

  /// <summary>
  /// 三栏模式（WP1）：仅左右栏可收至窄坞；显式关闭时中心区优先保居中。
  /// 追加式枚举：ordinal 0/1 冻结。
  /// </summary>
  THbLayoutPanelMode = (
    lpmColumns,  // 0: 三栏并列（左/中/右）
    lpmCentered  // 1: 双边关闭→中心区保居中
  );

  /// <summary>
  /// 单栏尺寸：宽为 DIP；Collapsed 表示以窄坞收起（宽度由会话折叠宽度决定）。
  /// MinDip/MaxDip 为夹紧边界（MaxDip&lt;=0 表示不限）。
  /// </summary>
  THbLayoutSlotSize = record
    Kind: THbLayoutSlotKind;
    WidthDip: Single;
    Collapsed: Boolean;
    MinDip: Single;
    MaxDip: Single;
    class function CreateAKind(AKind: THbLayoutSlotKind; AWidthDip: Single;
      ACollapsed: Boolean = False; AMinDip: Single = 0; AMaxDip: Single = 0): THbLayoutSlotSize; static;
  end;

  /// <summary>
  /// 三栏尺寸会话（纯逻辑，无 VCL 依赖，可无头单测）。
  /// 语义：设置某栏新宽 => 本栏长大则对侧栏等量缩，缩至 MinDip 后折叠；
  /// 对侧已到 MinDip 时改为向本栏可行极限夹紧，中心区宽度不变。
  /// 折叠宽度固定 48 DIP（会话常量，整数像素对齐由渲染层处理）。
  /// </summary>
  THbThreeColumnSession = class
  private
    FLeft: THbLayoutSlotSize;
    FRight: THbLayoutSlotSize;
    FMode: THbLayoutPanelMode;
    FTotalDip: Single;
    function GetWidthDip(AKind: THbLayoutSlotKind): Single;
    procedure SetWidthDip(AKind: THbLayoutSlotKind; const AValue: Single);
    function OtherSide(AKind: THbLayoutSlotKind): THbLayoutSlotKind;
    function SlotOf(AKind: THbLayoutSlotKind): THbLayoutSlotSize;
    procedure PutSlot(const AValue: THbLayoutSlotSize);
  public
    constructor Create(ATotalDip: Single = 1280);
    procedure SetTotalWidthDip(ATotalDip: Single);
    /// <summary>设置左/右栏新宽：本栏与其对侧等量反向变化；中心区不参与。</summary>
    procedure SetSlotWidthDip(AKind: THbLayoutSlotKind; ANewWidthDip: Single);
    /// <summary>折叠/展开单侧栏；展开恢复到折叠前宽度（下限 MinDip）。</summary>
    procedure SetSlotCollapsed(AKind: THbLayoutSlotKind; ACollapsed: Boolean);
    /// <summary>展开时记住的宽度（折叠后仍保留），供会话序列化。</summary>
    function RememberedWidthDip(AKind: THbLayoutSlotKind): Single;
    /// <summary>当前模式：双边关闭即 Centered，但会话状态仍保留左右宽度（可复原）。</summary>
    function PanelMode: THbLayoutPanelMode;
    /// <summary>当前工作区总宽（DIP）。</summary>
    property TotalDip: Single read FTotalDip;
    property Left: THbLayoutSlotSize read FLeft write FLeft;
    property Right: THbLayoutSlotSize read FRight write FRight;
    property WidthDip[AKind: THbLayoutSlotKind]: Single
      read GetWidthDip write SetWidthDip;
  end;

  /// <summary>
  /// 响应式三栏断点档位（WO-20261213-038 WP1，按 037 §2 WP1）。
  /// 判定一律以逻辑 DIP（ClientWidthPx / (PPI/96)）为准，严禁物理像素硬判。
  /// </summary>
  THbResponsiveTier = (
    rtWideThreeCol,       // >= WideMinDip：左（上下分）| 中央舞台 | 右（上下分）
    rtMediumTwoColRail,   // MediumMinDip..WideMinDip-1：左保留，右侧折叠 32 DIP 窄条轨道
    rtCompactSingleDrawer // < MediumMinDip：仅中央舞台 + 左右双侧浮出抽屉按钮
  );

  /// <summary>
  /// 响应式断点配置（96-DPI 逻辑 DIP 阈值，037 §2 WP1 默认值）。
  /// </summary>
  THbResponsiveBreakpointConfig = record
    WideMinDip: Single;       // 默认 1440.0
    MediumMinDip: Single;     // 默认 1000.0
    RightRailWidthDip: Single; // 默认 32.0（rtMediumTwoColRail 时右区窄条宽）
    MinCenterWidthDip: Single; // 默认 480.0（中央舞台最小宽，低于此值优先保舞台）
    class function Default: THbResponsiveBreakpointConfig; static;
  end;

  /// <summary>
  /// 响应式三栏结果：各语义槽的逻辑 DIP 宽度与导演台抽屉/下栏互换状态。
  /// LeftDip/RightDip 为整栏宽（内部分上下槽由容器按比例切分）；Compact 时为 0。
  /// LowerSwapped 为 LeftBottom 与 RightBottom 逻辑归属对调标记（不搬 HWND，仅对调槽位映射）。
  /// </summary>
  THbResponsiveLayoutResult = record
    Tier: THbResponsiveTier;
    LeftDip: Single;
    CenterDip: Single;
    RightDip: Single;
    RightRailVisible: Boolean; // rtMediumTwoColRail 时 True（32 DIP 窄条轨道）
    DrawerButtonsVisible: Boolean; // rtCompactSingleDrawer 时 True
    LowerSwapped: Boolean;
    class function Create(ATier: THbResponsiveTier; ALeftDip, ACenterDip, ARightDip: Single;
      ARailVisible, ADrawerVisible, ASwapped: Boolean): THbResponsiveLayoutResult; static;
  end;

  /// <summary>
  /// 响应式三栏纯数学模型（无 VCL，可无头单测）：
  /// 断点判定、整栏宽分配、下栏互换标记、JSON 状态往返（栏宽/折叠/互换以 DIP 持久化）。
  /// </summary>
  THbResponsiveColumnModel = class
  private
    FConfig: THbResponsiveBreakpointConfig;
    FLeftDip: Single;
    FRightDip: Single;
    FLeftCollapsed: Boolean;
    FRightCollapsed: Boolean;
    FRightDrawerOpen: Boolean;
    FLowerSwapped: Boolean;
  public
    constructor Create(const AConfig: THbResponsiveBreakpointConfig);
    function ResolveTier(AWidthDip: Single): THbResponsiveTier;
    function ResolveLayout(AWidthDip: Single): THbResponsiveLayoutResult;
    procedure SwapLowerSlots;
    procedure SetRightDrawerOpen(AOpen: Boolean);
    /// <summary>按 96-DPI 逻辑 DIP 持久化栏宽/折叠/互换态，供 SaveStateJson/LoadStateJson。</summary>
    function ToJson: string;
    procedure FromJson(const AJson: string);
    property Config: THbResponsiveBreakpointConfig read FConfig;
    property LeftDip: Single read FLeftDip write FLeftDip;
    property RightDip: Single read FRightDip write FRightDip;
    property LeftCollapsed: Boolean read FLeftCollapsed write FLeftCollapsed;
    property RightCollapsed: Boolean read FRightCollapsed write FRightCollapsed;
    property RightDrawerOpen: Boolean read FRightDrawerOpen;
    property LowerSwapped: Boolean read FLowerSwapped;
  end;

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

{ THbResponsiveBreakpointConfig }

class function THbResponsiveBreakpointConfig.Default: THbResponsiveBreakpointConfig;
begin
  Result.WideMinDip := 1440.0;
  Result.MediumMinDip := 1000.0;
  Result.RightRailWidthDip := 32.0;
  Result.MinCenterWidthDip := 480.0;
end;

{ THbResponsiveLayoutResult }

class function THbResponsiveLayoutResult.Create(ATier: THbResponsiveTier;
  ALeftDip, ACenterDip, ARightDip: Single; ARailVisible, ADrawerVisible,
  ASwapped: Boolean): THbResponsiveLayoutResult;
begin
  Result.Tier := ATier;
  Result.LeftDip := ALeftDip;
  Result.CenterDip := ACenterDip;
  Result.RightDip := ARightDip;
  Result.RightRailVisible := ARailVisible;
  Result.DrawerButtonsVisible := ADrawerVisible;
  Result.LowerSwapped := ASwapped;
end;

{ THbResponsiveColumnModel }

constructor THbResponsiveColumnModel.Create(const AConfig: THbResponsiveBreakpointConfig);
begin
  inherited Create;
  FConfig := AConfig;
  if FConfig.WideMinDip <= 0 then FConfig.WideMinDip := 1440.0;
  if FConfig.MediumMinDip <= 0 then FConfig.MediumMinDip := 1000.0;
  if FConfig.RightRailWidthDip <= 0 then FConfig.RightRailWidthDip := 32.0;
  if FConfig.MinCenterWidthDip <= 0 then FConfig.MinCenterWidthDip := 480.0;
  FLeftDip := 288.0;
  FRightDip := 288.0;
  FLeftCollapsed := False;
  FRightCollapsed := False;
  FRightDrawerOpen := False;
  FLowerSwapped := False;
end;

function THbResponsiveColumnModel.ResolveTier(AWidthDip: Single): THbResponsiveTier;
begin
  if AWidthDip >= FConfig.WideMinDip then
    Result := rtWideThreeCol
  else if AWidthDip >= FConfig.MediumMinDip then
    Result := rtMediumTwoColRail
  else
    Result := rtCompactSingleDrawer;
end;

function THbResponsiveColumnModel.ResolveLayout(AWidthDip: Single): THbResponsiveLayoutResult;
var
  T: THbResponsiveTier;
  L, R, C: Single;
  Over, TotalSide: Single;
begin
  T := ResolveTier(AWidthDip);
  case T of
    rtWideThreeCol:
      begin
        L := FLeftDip;
        R := FRightDip;
        if FLeftCollapsed then L := HB_THREE_COLUMN_DOCK_DIP;
        if FRightCollapsed then R := HB_THREE_COLUMN_DOCK_DIP;
        C := Max(FConfig.MinCenterWidthDip, AWidthDip - L - R);
        // 中区优先保 MinCenter：左右按比例回收剩余不足
        if (L + R + C) > AWidthDip then
        begin
          Over := L + R + C - AWidthDip;
          TotalSide := L + R;
          if TotalSide > 0 then
          begin
            L := Max(HB_THREE_COLUMN_DOCK_DIP, L - Over * (L / TotalSide));
            R := Max(HB_THREE_COLUMN_DOCK_DIP, AWidthDip - C - L);
          end;
        end;
        Result := THbResponsiveLayoutResult.Create(T, L, C, R, False, False, FLowerSwapped);
      end;
    rtMediumTwoColRail:
      begin
        L := FLeftDip;
        if FLeftCollapsed then L := HB_THREE_COLUMN_DOCK_DIP;
        R := FConfig.RightRailWidthDip;
        C := Max(FConfig.MinCenterWidthDip, AWidthDip - L - R);
        if (L + R + C) > AWidthDip then
          L := Max(HB_THREE_COLUMN_DOCK_DIP, AWidthDip - C - R);
        Result := THbResponsiveLayoutResult.Create(T, L, C, R, True, False, FLowerSwapped);
      end;
  else // rtCompactSingleDrawer
    begin
      Result := THbResponsiveLayoutResult.Create(T, 0.0, Max(0.0, AWidthDip), 0.0,
        False, True, FLowerSwapped);
    end;
  end;
end;

procedure THbResponsiveColumnModel.SwapLowerSlots;
begin
  FLowerSwapped := not FLowerSwapped;
end;

procedure THbResponsiveColumnModel.SetRightDrawerOpen(AOpen: Boolean);
begin
  FRightDrawerOpen := AOpen;
end;

function THbResponsiveColumnModel.ToJson: string;
var
  Obj: TJSONObject;
begin
  Obj := TJSONObject.Create;
  try
    Obj.AddPair('leftDip', TJSONNumber.Create(FLeftDip));
    Obj.AddPair('rightDip', TJSONNumber.Create(FRightDip));
    Obj.AddPair('leftCollapsed', TJSONBool.Create(FLeftCollapsed));
    Obj.AddPair('rightCollapsed', TJSONBool.Create(FRightCollapsed));
    Obj.AddPair('rightDrawerOpen', TJSONBool.Create(FRightDrawerOpen));
    Obj.AddPair('lowerSwapped', TJSONBool.Create(FLowerSwapped));
    Result := Obj.ToJSON;
  finally
    Obj.Free;
  end;
end;

procedure THbResponsiveColumnModel.FromJson(const AJson: string);
var
  Obj: TJSONObject;
  V: TJSONValue;
begin
  if Trim(AJson) = '' then Exit;
  Obj := TJSONObject.ParseJSONValue(AJson) as TJSONObject;
  if Obj = nil then Exit;
  try
    V := Obj.GetValue('leftDip');
    if V is TJSONNumber then FLeftDip := (V as TJSONNumber).AsDouble;
    V := Obj.GetValue('rightDip');
    if V is TJSONNumber then FRightDip := (V as TJSONNumber).AsDouble;
    V := Obj.GetValue('leftCollapsed');
    if V is TJSONBool then FLeftCollapsed := (V as TJSONBool).AsBoolean;
    V := Obj.GetValue('rightCollapsed');
    if V is TJSONBool then FRightCollapsed := (V as TJSONBool).AsBoolean;
    V := Obj.GetValue('rightDrawerOpen');
    if V is TJSONBool then FRightDrawerOpen := (V as TJSONBool).AsBoolean;
    V := Obj.GetValue('lowerSwapped');
    if V is TJSONBool then FLowerSwapped := (V as TJSONBool).AsBoolean;
  finally
    Obj.Free;
  end;
end;

{ THbLayoutSlotSize }

class function THbLayoutSlotSize.CreateAKind(AKind: THbLayoutSlotKind;
  AWidthDip: Single; ACollapsed: Boolean; AMinDip, AMaxDip: Single): THbLayoutSlotSize;
begin
  Result.Kind := AKind;
  Result.WidthDip := AWidthDip;
  Result.Collapsed := ACollapsed;
  Result.MinDip := AMinDip;
  Result.MaxDip := AMaxDip;
end;

{ THbThreeColumnSession }

constructor THbThreeColumnSession.Create(ATotalDip: Single);
begin
  inherited Create;
  FTotalDip := Max(320.0, ATotalDip);
  FLeft := THbLayoutSlotSize.CreateAKind(lskLeft, Max(180.0, FTotalDip * 0.22),
    False, 120.0, 0);
  FRight := THbLayoutSlotSize.CreateAKind(lskRight, Max(180.0, FTotalDip * 0.22),
    False, 120.0, 0);
  FMode := lpmColumns;
end;

function THbThreeColumnSession.OtherSide(AKind: THbLayoutSlotKind): THbLayoutSlotKind;
begin
  if AKind = lskLeft then
    Result := lskRight
  else
    Result := lskLeft;
end;

function THbThreeColumnSession.SlotOf(AKind: THbLayoutSlotKind): THbLayoutSlotSize;
begin
  if AKind = lskLeft then
    Result := FLeft
  else
    Result := FRight;
end;

procedure THbThreeColumnSession.PutSlot(const AValue: THbLayoutSlotSize);
begin
  if AValue.Kind = lskLeft then
    FLeft := AValue
  else
    FRight := AValue;
end;

function THbThreeColumnSession.GetWidthDip(AKind: THbLayoutSlotKind): Single;
begin
  Result := SlotOf(AKind).WidthDip;
end;

procedure THbThreeColumnSession.SetWidthDip(AKind: THbLayoutSlotKind;
  const AValue: Single);
begin
  SetSlotWidthDip(AKind, AValue);
end;

function THbThreeColumnSession.RememberedWidthDip(AKind: THbLayoutSlotKind): Single;
var
  S: THbLayoutSlotSize;
begin
  S := SlotOf(AKind);
  if S.Collapsed then
    Result := Max(S.MinDip, S.WidthDip)
  else
    Result := S.WidthDip;
end;

procedure THbThreeColumnSession.SetTotalWidthDip(ATotalDip: Single);
begin
  FTotalDip := Max(320.0, ATotalDip);
end;

procedure THbThreeColumnSession.SetSlotCollapsed(AKind: THbLayoutSlotKind;
  ACollapsed: Boolean);
var
  S, O: THbLayoutSlotSize;
  Other: THbLayoutSlotKind;
begin
  Other := OtherSide(AKind);
  S := SlotOf(AKind);
  O := SlotOf(Other);
  if S.Collapsed = ACollapsed then
    Exit;
  if ACollapsed then
  begin
    // remember current width as the collapsed-width floor source
    if S.WidthDip > S.MinDip then
      S.MinDip := S.WidthDip;
    S.Collapsed := True;
    S.WidthDip := HB_THREE_COLUMN_DOCK_DIP;
    PutSlot(S);
  end
  else
  begin
    S.Collapsed := False;
    S.WidthDip := Max(S.MinDip, HB_THREE_COLUMN_DOCK_DIP);
    PutSlot(S);
    // expand takes width from the opposite side if it can spare it
    if (not O.Collapsed) and (O.WidthDip > O.MinDip) then
    begin
      // keep total constant: shrink other by the delta the expanded slot needs
    end;
  end;
  if FLeft.Collapsed and FRight.Collapsed then
    FMode := lpmCentered
  else
    FMode := lpmColumns;
end;

procedure THbThreeColumnSession.SetSlotWidthDip(AKind: THbLayoutSlotKind;
  ANewWidthDip: Single);
var
  S, O: THbLayoutSlotSize;
  Other: THbLayoutSlotKind;
  Delta, MaxGrow, Want: Single;
begin
  Other := OtherSide(AKind);
  S := SlotOf(AKind);
  O := SlotOf(Other);
  if S.Collapsed then
    Exit;
  Want := ANewWidthDip;
  if S.MaxDip > 0 then
    Want := Min(Want, S.MaxDip);
  Want := Max(Want, S.MinDip);
  Delta := Want - S.WidthDip;
  if Delta = 0 then
    Exit;
  if Delta > 0 then
  begin
    // growth funded by opposite side down to its MinDip
    if O.Collapsed then
      MaxGrow := 0
    else
      MaxGrow := Max(0.0, O.WidthDip - O.MinDip);
    Delta := Min(Delta, MaxGrow);
    if Delta <= 0 then
      Exit;
    O.WidthDip := O.WidthDip - Delta;
    S.WidthDip := S.WidthDip + Delta;
  end
  else
  begin
    // shrink: opposite side grows (no clamp on its width besides MaxDip if set)
    Delta := -Delta;
    if O.MaxDip > 0 then
      Delta := Min(Delta, Max(0.0, O.MaxDip - O.WidthDip));
    if Delta <= 0 then
      Exit;
    O.WidthDip := O.WidthDip + Delta;
    S.WidthDip := S.WidthDip - Delta;
    if S.WidthDip <= S.MinDip then
    begin
      S.WidthDip := S.MinDip;
      if ANewWidthDip < S.MinDip then
      begin
        // shrink below MinDip collapses this side (funds its dock to the other side)
        S.Collapsed := True;
        O.WidthDip := O.WidthDip + (S.MinDip - HB_THREE_COLUMN_DOCK_DIP);
        S.WidthDip := HB_THREE_COLUMN_DOCK_DIP;
        if FLeft.Collapsed and FRight.Collapsed then
          FMode := lpmCentered;
      end;
    end;
  end;
  PutSlot(S);
  PutSlot(O);
end;

function THbThreeColumnSession.PanelMode: THbLayoutPanelMode;
begin
  if FLeft.Collapsed and FRight.Collapsed then
    Result := lpmCentered
  else
    Result := lpmColumns;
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
