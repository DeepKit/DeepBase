{ ============================================================================
  DeepBase.VCL.HB.ResponsiveHost - Responsive Three-Column Host (Zero Re-mount)

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: THbResponsiveHost wraps THbResponsiveColumnModel:
               - Seven semantic slots (waveform belongs to LeftTop):
                 LeftTop / LeftBottom / Center / RightTop / RightBottom /
                 RightDrawer / BottomBar
               - Tier transitions ONLY move/resize slot containers within the
                 same host; child controls are never reparented, so Handles and
                 Parents are invariant across 1440/1000 boundary crossings
                 (037 §2 WP1 zero-remount invariant).
               - Center slot is a THbPageOpLayout slot (lpsCenterPinnedSlot)
                 whose Handle/Parent must not change on tier switch.
               - Left/Right may swap lower sub-slots (LeftBottom <-> RightBottom)
                 via SwapLowerSlots: logical mapping only, controls stay put.
               - Breakpoints judged in 96-DPI logical DIP (PPI/96 once).
  Thread Safety: Main UI thread.
  ============================================================================ }

unit DeepBase.VCL.HB.ResponsiveHost;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  Vcl.Controls,
  Vcl.ExtCtrls,
  Vcl.Forms,
  Vcl.Graphics,
  DeepBase.HB.Core,
  DeepBase.HB.Layout.Types,
  DeepBase.VCL.HB.GraphicControl,
  DeepBase.VCL.HB.Controls;

type
  /// <summary>语义槽位（037 §2 WP1 七槽）。波形归 LeftTop，BottomBar 仅 Compact 底部可见。</summary>
  THbResponsiveSlot = (
    rsLeftTop, rsLeftBottom, rsCenter, rsRightTop, rsRightBottom,
    rsRightDrawer, rsBottomBar
  );

  THbResponsiveTierEvent = procedure(Sender: TObject; AOldTier, ANewTier: THbResponsiveTier) of object;

  THbResponsiveHost = class(THbCustomControl)
  private
    FModel: THbResponsiveColumnModel;
    FLeftTop, FLeftBottom, FCenter, FRightTop, FRightBottom, FRightDrawer, FBottomBar: TPanel;
    FSplitters: array [0 .. 1] of TPanel; // 左右分屏条（纯视觉容器，拖动收放由面板宽度驱动）
    FCurrentTier: THbResponsiveTier;
    FLastWidthDip: Single;
    FOnTierChanged: THbResponsiveTierEvent;
    FOnLayoutChanged: TNotifyEvent;
    function SlotPanel(AKind: THbResponsiveSlot): TPanel;
    function MakePanel(const AName: string): TPanel;
    procedure LayoutWide(AWidthDip: Single);
    procedure LayoutMedium(AWidthDip: Single);
    procedure LayoutCompact(AWidthDip: Single);
    function CurrentWidthDip: Single;
    procedure PositionPanel(APanel: TPanel; AX, AY, AWidth, AHeight: Integer);
  protected
    procedure Resize; override;
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    /// <summary>语义槽容器（面板）。子控件挂此处永不重挂：档位切换只改面板几何。</summary>
    function SlotPanelFor(AKind: THbResponsiveSlot): TWinControl;
    /// <summary>零重挂不变式：中央（pinned）槽容器 Handle 与 Parent 在档位切换后必须不变。</summary>
    function CenterPinnedHandle: HWND;
    function CenterPinnedParent: TWinControl;
    /// <summary>交换 LeftBottom 与 RightBottom 逻辑归属；容器与子控件不动，仅对调槽位映射。</summary>
    procedure SwapLowerSlots;
    /// <summary>下栏互换是否激活（逻辑映射）。LowerSlotPhysical(AIsLeft) 返回该语义槽当前映射的物理槽。</summary>
    function LowerSwapped: Boolean;
    function LowerPhysicalForLeft: THbResponsiveSlot;
    function CurrentTier: THbResponsiveTier;
    /// <summary>按 DIP 宽显式重排（Resize/DPI 变化自动调用；测试与外部显式调用）。</summary>
    procedure ApplyDockLayout(AWidthDip: Single);
    function Model: THbResponsiveColumnModel;
    /// <summary>Compact 抽屉开合 + 右侧抽屉内容显隐（只切可见性，不搬控件）。</summary>
    procedure SetRightDrawerOpen(AOpen: Boolean);
    /// <summary>栏宽/折叠/互换态 DIP JSON 存取（委托纯模型）。</summary>
    function SaveStateJson: string;
    procedure LoadStateJson(const AJson: string);
    property OnTierChanged: THbResponsiveTierEvent read FOnTierChanged write FOnTierChanged;
    property OnLayoutChanged: TNotifyEvent read FOnLayoutChanged write FOnLayoutChanged;
  published
    property Align;
    property Anchors;
    property Enabled;
    property Visible;
    property OnClick;
    property OnDblClick;
    property OnMouseDown;
    property OnMouseUp;
    property OnMouseMove;
  end;

implementation

{ THbResponsiveHost }

constructor THbResponsiveHost.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FModel := THbResponsiveColumnModel.Create(THbResponsiveBreakpointConfig.Default);
  FCurrentTier := rtCompactSingleDrawer;
  FLastWidthDip := 0.0;
  FLeftTop := MakePanel('HbRespLeftTop');
  FLeftBottom := MakePanel('HbRespLeftBottom');
  FCenter := MakePanel('HbRespCenter');
  FRightTop := MakePanel('HbRespRightTop');
  FRightBottom := MakePanel('HbRespRightBottom');
  FRightDrawer := MakePanel('HbRespRightDrawer');
  FBottomBar := MakePanel('HbRespBottomBar');
  FRightDrawer.Visible := False;
  FBottomBar.Visible := False;
  FSplitters[0] := MakePanel('HbRespSplitL');
  FSplitters[1] := MakePanel('HbRespSplitR');
  FSplitters[0].Color := clBtnShadow;
  FSplitters[1].Color := clBtnShadow;
end;

destructor THbResponsiveHost.Destroy;
begin
  FModel.Free;
  inherited Destroy;
end;

function THbResponsiveHost.MakePanel(const AName: string): TPanel;
begin
  Result := TPanel.Create(Self);
  Result.Name := AName;
  Result.Parent := Self;
  Result.BevelOuter := bvNone;
  Result.BevelInner := bvNone;
  Result.Caption := '';
  Result.DoubleBuffered := True;
end;

function THbResponsiveHost.SlotPanel(AKind: THbResponsiveSlot): TPanel;
begin
  case AKind of
    rsLeftTop: Result := FLeftTop;
    rsLeftBottom: Result := FLeftBottom;
    rsCenter: Result := FCenter;
    rsRightTop: Result := FRightTop;
    rsRightBottom: Result := FRightBottom;
    rsRightDrawer: Result := FRightDrawer;
    rsBottomBar: Result := FBottomBar;
  else Result := FCenter;
  end;
end;

function THbResponsiveHost.SlotPanelFor(AKind: THbResponsiveSlot): TWinControl;
begin
  Result := SlotPanel(AKind);
end;

function THbResponsiveHost.CenterPinnedHandle: HWND;
begin
  Result := FCenter.Handle;
end;

function THbResponsiveHost.CenterPinnedParent: TWinControl;
begin
  Result := FCenter.Parent;
end;

function THbResponsiveHost.LowerSwapped: Boolean;
begin
  Result := FModel.LowerSwapped;
end;

function THbResponsiveHost.LowerPhysicalForLeft: THbResponsiveSlot;
begin
  if FModel.LowerSwapped then
    Result := rsRightBottom
  else
    Result := rsLeftBottom;
end;

function THbResponsiveHost.CurrentTier: THbResponsiveTier;
begin
  Result := FCurrentTier;
end;

function THbResponsiveHost.Model: THbResponsiveColumnModel;
begin
  Result := FModel;
end;

function THbResponsiveHost.CurrentWidthDip: Single;
begin
  if GetControlPPI <= 0 then Exit(Width);
  Result := Width / (GetControlPPI / 96.0);
end;

procedure THbResponsiveHost.PositionPanel(APanel: TPanel; AX, AY, AWidth, AHeight: Integer);
begin
  // 只改几何：Left/Top/Width/Height 不触 Parent/Handle 子关系
  APanel.Left := AX;
  APanel.Top := AY;
  APanel.Width := Max(0, AWidth);
  APanel.Height := Max(0, AHeight);
end;

procedure THbResponsiveHost.ApplyDockLayout(AWidthDip: Single);
var
  NewTier: THbResponsiveTier;
  OldTier: THbResponsiveTier;
begin
  NewTier := FModel.ResolveTier(AWidthDip);
  OldTier := FCurrentTier;
  FCurrentTier := NewTier;
  case NewTier of
    rtWideThreeCol: LayoutWide(AWidthDip);
    rtMediumTwoColRail: LayoutMedium(AWidthDip);
  else LayoutCompact(AWidthDip);
  end;
  if NewTier <> OldTier then
  begin
    if Assigned(FOnTierChanged) then FOnTierChanged(Self, OldTier, NewTier);
  end;
  if Assigned(FOnLayoutChanged) then FOnLayoutChanged(Self);
end;

procedure THbResponsiveHost.LayoutWide(AWidthDip: Single);
var
  R: THbResponsiveLayoutResult;
  Lx, Cx: Integer;
  LW, CW, RW, H, HalfH: Integer;
  ScaleF: Single;
begin
  R := FModel.ResolveLayout(AWidthDip);
  ScaleF := GetControlPPI / 96.0;
  H := Height;
  HalfH := H div 2;
  LW := Round(R.LeftDip * ScaleF);
  CW := Round(R.CenterDip * ScaleF);
  RW := Max(0, Width - LW - CW);
  Lx := 0;
  Cx := LW;
  // 左：上下分（LeftBottom 为逻辑槽，互换时值域不变、映射在 LowerPhysicalForLeft）
  PositionPanel(FLeftTop, Lx, 0, LW, HalfH);
  PositionPanel(FLeftBottom, Lx, HalfH, LW, H - HalfH);
  PositionPanel(FCenter, Cx, 0, CW, H);
  PositionPanel(FRightTop, Cx + CW, 0, RW, HalfH);
  PositionPanel(FRightBottom, Cx + CW, HalfH, RW, H - HalfH);
  FRightDrawer.Visible := False;
  FBottomBar.Visible := False;
  FSplitters[0].Visible := True;
  FSplitters[1].Visible := True;
  PositionPanel(FSplitters[0], Lx + LW - 2, 0, 4, H);
  PositionPanel(FSplitters[1], Cx + CW - 2, 0, 4, H);
  FLeftTop.Visible := True; FLeftBottom.Visible := True;
  FCenter.Visible := True;
  FRightTop.Visible := True; FRightBottom.Visible := True;
end;

procedure THbResponsiveHost.LayoutMedium(AWidthDip: Single);
var
  R: THbResponsiveLayoutResult;
  LW, CW, RW, H, HalfH: Integer;
  ScaleF: Single;
begin
  R := FModel.ResolveLayout(AWidthDip);
  ScaleF := GetControlPPI / 96.0;
  H := Height;
  HalfH := H div 2;
  LW := Round(R.LeftDip * ScaleF);
  RW := Round(R.RightDip * ScaleF); // 32 DIP 窄条轨道
  CW := Max(0, Width - LW - RW);
  PositionPanel(FLeftTop, 0, 0, LW, HalfH);
  PositionPanel(FLeftBottom, 0, HalfH, LW, H - HalfH);
  PositionPanel(FCenter, LW, 0, CW, H);
  // 右区整体折叠为窄条轨道：两槽挤入同一列窄条竖向上下分
  PositionPanel(FRightTop, LW + CW, 0, RW, HalfH);
  PositionPanel(FRightBottom, LW + CW, HalfH, RW, H - HalfH);
  FRightTop.Visible := True; FRightBottom.Visible := True;
  FRightDrawer.Visible := False;
  FBottomBar.Visible := False;
  FSplitters[0].Visible := True;
  FSplitters[1].Visible := False;
  PositionPanel(FSplitters[0], LW - 2, 0, 4, H);
  FLeftTop.Visible := True; FLeftBottom.Visible := True;
  FCenter.Visible := True;
end;

procedure THbResponsiveHost.LayoutCompact(AWidthDip: Single);
var
  H, BarH: Integer;
  ScaleF: Single;
begin
  ScaleF := GetControlPPI / 96.0;
  H := Height;
  BarH := Round(56.0 * ScaleF);
  // 仅中央舞台可见；左右槽收为抽屉（内容仍在原槽容器内，仅隐藏）
  PositionPanel(FCenter, 0, 0, Width, Max(0, H - BarH));
  FCenter.Visible := True;
  PositionPanel(FBottomBar, 0, H - BarH, Width, BarH);
  FBottomBar.Visible := True;
  FLeftTop.Visible := False;
  FLeftBottom.Visible := False;
  FRightTop.Visible := False;
  FRightBottom.Visible := False;
  // 抽屉容器浮出在中央右侧（未打开时随 RightDrawerOpen 显隐）
  var DrawerW: Integer := Round(280.0 * ScaleF);
  PositionPanel(FRightDrawer, Max(0, Width - DrawerW), 0, DrawerW, Max(0, H - BarH));
  FRightDrawer.Visible := FModel.RightDrawerOpen;
  FSplitters[0].Visible := False;
  FSplitters[1].Visible := False;
end;

procedure THbResponsiveHost.SwapLowerSlots;
begin
  FModel.SwapLowerSlots;
  // 逻辑对调：物理映射见 LowerPhysicalForLeft；容器几何不变（零重挂）
  if Assigned(FOnLayoutChanged) then FOnLayoutChanged(Self);
  Invalidate;
end;

procedure THbResponsiveHost.SetRightDrawerOpen(AOpen: Boolean);
begin
  FModel.SetRightDrawerOpen(AOpen);
  if FCurrentTier = rtCompactSingleDrawer then
    FRightDrawer.Visible := AOpen;
end;

function THbResponsiveHost.SaveStateJson: string;
begin
  Result := FModel.ToJson;
end;

procedure THbResponsiveHost.LoadStateJson(const AJson: string);
begin
  FModel.FromJson(AJson);
  ApplyDockLayout(CurrentWidthDip);
end;

procedure THbResponsiveHost.Resize;
begin
  inherited Resize;
  var W: Single := CurrentWidthDip;
  if Abs(W - FLastWidthDip) > 0.01 then
  begin
    FLastWidthDip := W;
    ApplyDockLayout(W);
  end;
end;

procedure THbResponsiveHost.UpdateDpiMetrics(ANewPPI: Integer);
begin
  inherited UpdateDpiMetrics(ANewPPI);
  FLastWidthDip := 0.0;
  ApplyDockLayout(CurrentWidthDip);
end;

procedure THbResponsiveHost.Paint;
begin
  // 容器本身不绘制（子槽面板自绘）；仅保证背景澄清
  inherited Paint;
end;

end.
