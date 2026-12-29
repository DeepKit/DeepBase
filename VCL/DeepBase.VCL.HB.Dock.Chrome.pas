{ ============================================================================
  DeepBase.VCL.HB.Dock.Chrome - Dock Alive Token, Guide Overlay, Split
  Container, Staging Host, Multi-Monitor Guard, Window Proportion Helper, and
  Pure Hit-Test / Chrome Render Helpers.

  Belongs to: DeepBaseVCL (sibling unit of DeepBase.VCL.HB.Dock).
  Extracted verbatim to keep DeepBase.VCL.HB.Dock.pas below 2,000 lines.
  ============================================================================ }

unit DeepBase.VCL.HB.Dock.Chrome;

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.Dock.Types,
  DeepBase.HB.Dock.Model,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Splitter,
  DeepBase.VCL.HB.PageControl;

type
  IHbDockAliveToken = interface
    ['{8F41C9B2-7A10-4D3E-91B5-3E2D8C1090F1}']
    function IsAlive: Boolean;
    procedure MarkDead;
  end;

  THbDockAliveToken = class(TInterfacedObject, IHbDockAliveToken)
  private
    FAlive: Boolean;
  public
    constructor Create;
    function IsAlive: Boolean;
    procedure MarkDead;
  end;

  THbDockComputeZoneRectFunc = function(AZone: THbDockGuideZone): TRect of object;
  THbDockSplitRatioChangedEvent = procedure(const ASplitNodeId: string; ANewRatio: Single) of object;

  /// <summary>
  /// Layered, click-through transparent compass overlay painted above docked content
  /// when ActiveGuideZone <> dgzNone.
  /// </summary>
  THbDockGuideOverlay = class(TCustomForm)
  private
    FSiteCtrl: TWinControl;
    FSitePpi: Integer;
    FComputeZoneRect: THbDockComputeZoneRectFunc;
    FActiveZone: THbDockGuideZone;
    procedure SetActiveZone(Value: THbDockGuideZone);
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure CreateWnd; override;
    procedure Paint; override;
    procedure WMEraseBkgnd(var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
    procedure WMMouseActivate(var Message: TWMMouseActivate); message WM_MOUSEACTIVATE;
  public
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    procedure SyncToSite(ASiteCtrl: TWinControl; APpi: Integer; AZone: THbDockGuideZone;
      AComputeZoneRect: THbDockComputeZoneRectFunc);
    property ActiveZone: THbDockGuideZone read FActiveZone write SetActiveZone;
  end;

  /// <summary>
  /// Internal split container coupling THbDockSplitNode ratio with THbSplitter.
  /// Inherits THbCustomControl so layout wrappers never expose native Win95 panels.
  /// </summary>
  THbDockSplitContainer = class(THbCustomControl)
  private
    FOnRatioChanged: THbDockSplitRatioChangedEvent;
    FSplitNodeId: string;
    FOrientation: THbDockSplitOrientation;
    FRatio: Single;
    FPaneFirst: THbCustomControl;
    FPaneSecond: THbCustomControl;
    FSplitter: THbSplitter;
    FApplyingRatio: Boolean;
    procedure ApplyRatioBounds;
    procedure HandleSplitterResized(Sender: TObject);
  protected
    procedure Resize; override;
    procedure Render; override;
  public
    constructor CreateSplit(AOwner: TComponent; AOnRatioChanged: THbDockSplitRatioChangedEvent;
      const ASplitNodeId: string; AOrientation: THbDockSplitOrientation; ARatio: Single);
    property PaneFirst: THbCustomControl read FPaneFirst;
    property PaneSecond: THbCustomControl read FPaneSecond;
  end;

  /// <summary>
  /// THbDockStagingHost: DockSite 内部的隐藏中转宿主。
  /// </summary>
  THbDockStagingHost = class(THbCustomControl);

  /// <summary>
  /// VCL Multi-Monitor & Per-Monitor v2 visibility guard wrapping Core THbMonitorGuardMath.
  /// </summary>
  THbMonitorGuard = class
  public
    class function GetAllMonitorWorkareas: TArray<THbMonitorWorkareaInfo>;
    class function EnsureWindowVisible(AForm: TCustomForm;
      AMinVisibleTitlePx: Integer = 32): Boolean;
    class function CapturePlacement(AForm: TCustomForm): THbMonitorPlacement;
    class function RestorePlacement(AForm: TCustomForm;
      const APlacement: THbMonitorPlacement; AMaxWorkareaRatio: Single = 0.92): Boolean;
  end;

  /// <summary>
  /// THbWindowProportionHelper: Multi-monitor consistent window sizing helper.
  /// </summary>
  THbWindowProportionHelper = class
  public
    class procedure ApplyProportions(AForm: TCustomForm; const AProp: THbWindowProportion);
    class procedure RescueOffScreenWindow(AForm: TCustomForm);
  end;

function HbDockNextGeneratedInstanceId: string;
function HbDockHitTestGuideZone(AWidth, AHeight: Integer; const AClientPt: TPoint;
  const AAllowedAreas, ATargetAllowedAreas: THbDockPositions): THbDockGuideZone;
function HbDockComputeGuideZoneRect(AWidth, AHeight: Integer; AZone: THbDockGuideZone): TRect;
function HbDockFindTabBarAt(ASiteCtrl: TWinControl; const AClientPt: TPoint;
  out ABarPt: TPoint): THbPageControl;
procedure HbDockSetTabStripDrop(ASiteCtrl: TWinControl; ABar: THbPageControl;
  AInsertIndex: Integer);
function HbDockDockedPositionOfInstance(AModel: THbDockLayoutModel;
  const AInstanceId: string): THbDockPosition;
procedure HbDockPaintSiteSurface(ACanvas: TCanvas; const AClientRect: TRect;
  const ATokens: THbTokens);
procedure HbDockComputePanelHeaderRects(AWidth, APpi: Integer;
  AHeaderHeightDip: Single; AHideHeader, ACloseable, AFloatable: Boolean;
  out AHeaderHeightPx: Integer; out ACloseBtnRect, AFloatBtnRect: TRect);
procedure HbDockPaintPanelChrome(ACanvas: TCanvas; const AClientRect: TRect;
  const ATokens: THbTokens; APpi, AHeaderHeightPx, AHoveredBtn, APressedBtn: Integer;
  ACloseable, AFloatable: Boolean; const ACloseBtnRect, AFloatBtnRect: TRect;
  const ATitle: string);

implementation

var
  GNextPanelSeq: Int64 = 0;

function HbDockNextGeneratedInstanceId: string;
begin
  Inc(GNextPanelSeq);
  Result := Format('hb_panel_%d', [GNextPanelSeq]);
end;

{ THbDockAliveToken }

constructor THbDockAliveToken.Create;
begin
  inherited Create;
  FAlive := True;
end;

function THbDockAliveToken.IsAlive: Boolean;
begin
  Result := FAlive;
end;

procedure THbDockAliveToken.MarkDead;
begin
  FAlive := False;
end;

{ THbDockGuideOverlay }

constructor THbDockGuideOverlay.CreateNew(AOwner: TComponent; Dummy: Integer);
begin
  inherited CreateNew(AOwner, Dummy);
  BorderStyle := bsNone;
  Position := poDesigned;
  FormStyle := fsNormal;
  DoubleBuffered := True;
  FSitePpi := 96;
  FActiveZone := dgzNone;
end;

procedure THbDockGuideOverlay.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.Style := (Params.Style and not WS_CAPTION and not WS_THICKFRAME) or WS_POPUP;
  Params.ExStyle := Params.ExStyle or WS_EX_TOOLWINDOW or WS_EX_NOACTIVATE or
    WS_EX_LAYERED or WS_EX_TRANSPARENT;
end;

procedure THbDockGuideOverlay.CreateWnd;
begin
  inherited CreateWnd;
  if HandleAllocated then
    SetLayeredWindowAttributes(Handle, 0, 210, LWA_ALPHA);
end;

procedure THbDockGuideOverlay.WMEraseBkgnd(var Message: TWMEraseBkgnd);
begin
  Message.Result := 1;
end;

procedure THbDockGuideOverlay.WMMouseActivate(var Message: TWMMouseActivate);
begin
  Message.Result := MA_NOACTIVATE;
end;

procedure THbDockGuideOverlay.SetActiveZone(Value: THbDockGuideZone);
begin
  if FActiveZone <> Value then
  begin
    FActiveZone := Value;
    if Visible then
      Invalidate;
  end;
end;

procedure THbDockGuideOverlay.SyncToSite(ASiteCtrl: TWinControl; APpi: Integer;
  AZone: THbDockGuideZone; AComputeZoneRect: THbDockComputeZoneRectFunc);
var
  OriginPt: TPoint;
  ExStyle: NativeInt;
begin
  FSiteCtrl := ASiteCtrl;
  FSitePpi := Max(96, APpi);
  FComputeZoneRect := AComputeZoneRect;
  FActiveZone := AZone;
  if (ASiteCtrl = nil) or (not ASiteCtrl.HandleAllocated) or (not ASiteCtrl.Showing) or (AZone = dgzNone) then
  begin
    if HandleAllocated then
      ShowWindow(Handle, SW_HIDE);
    Visible := False;
    Exit;
  end;

  HandleNeeded;
  OriginPt := ASiteCtrl.ClientToScreen(Point(0, 0));
  SetBounds(OriginPt.X, OriginPt.Y, Max(60, ASiteCtrl.Width), Max(60, ASiteCtrl.Height));

  ExStyle := GetWindowLongPtr(Handle, GWL_EXSTYLE);
  SetWindowLongPtr(Handle, GWL_EXSTYLE,
    ExStyle or NativeInt(WS_EX_NOACTIVATE or WS_EX_LAYERED or WS_EX_TRANSPARENT));
  SetLayeredWindowAttributes(Handle, 0, 210, LWA_ALPHA);

  Visible := True;
  ShowWindow(Handle, SW_SHOWNOACTIVATE);
  SetWindowPos(Handle, HWND_TOP, OriginPt.X, OriginPt.Y, Width, Height,
    SWP_NOACTIVATE or SWP_SHOWWINDOW);
  Invalidate;
end;

procedure THbDockGuideOverlay.Paint;
var
  Tok: THbTokens;
  Scope: THbPaintScope;
  ZoneR: TRect;
  PreviewR, BadgeR: TGPRectF;
  Path: TGPGraphicsPath;
  Brush: TGPSolidBrush;
  Pen: TGPPen;
  Scale: Single;
  Ppi: Integer;
begin
  Tok := THbTheme.Tokens;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := AlphaColorToColor(Tok.Surface);
  Canvas.FillRect(ClientRect);

  if (FSiteCtrl = nil) or (not Assigned(FComputeZoneRect)) or (FActiveZone = dgzNone) then
    Exit;

  Ppi := Max(96, FSitePpi);
  Scale := Ppi / 96.0;
  ZoneR := FComputeZoneRect(FActiveZone);

  Scope := THbPaintScope.BeginPaint(Canvas, ClientRect);
  try
    PreviewR := MakeRect(ZoneR.Left + 2.0, ZoneR.Top + 2.0,
      Max(8.0, ZoneR.Width - 4.0), Max(8.0, ZoneR.Height - 4.0));
    Path := HbCreateRoundRectPath(PreviewR, Tok.RadiusM * Scale);
    try
      Brush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tok.Primary, 72));
      Scope.Graphics.FillPath(Brush, Path);
      Pen := THbGdiPlusScratchpad.Pen(ColorToARGB(Tok.Primary, 220), Max(1.5, 2.0 * Scale));
      Scope.Graphics.DrawPath(Pen, Path);
    finally
      Path.Free;
    end;

    BadgeR := MakeRect((ClientWidth - 44.0 * Scale) * 0.5, (ClientHeight - 44.0 * Scale) * 0.5,
      44.0 * Scale, 44.0 * Scale);
    Path := HbCreateRoundRectPath(BadgeR, 10.0 * Scale);
    try
      Brush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tok.SurfaceAlt, 230));
      Scope.Graphics.FillPath(Brush, Path);
      Pen := THbGdiPlusScratchpad.Pen(ColorToARGB(Tok.Primary, 200), 1.5);
      Scope.Graphics.DrawPath(Pen, Path);
    finally
      Path.Free;
    end;
  finally
    Scope.EndPaint;
  end;
end;

{ THbDockSplitContainer }

constructor THbDockSplitContainer.CreateSplit(AOwner: TComponent;
  AOnRatioChanged: THbDockSplitRatioChangedEvent; const ASplitNodeId: string;
  AOrientation: THbDockSplitOrientation; ARatio: Single);
begin
  inherited Create(AOwner);
  FOnRatioChanged := AOnRatioChanged;
  FSplitNodeId := ASplitNodeId;
  FOrientation := AOrientation;
  FRatio := EnsureRange(ARatio, 0.05, 0.95);
  FApplyingRatio := False;
  Align := alClient;

  FPaneFirst := THbCustomControl.Create(Self);
  FPaneFirst.Parent := Self;

  FSplitter := THbSplitter.Create(Self);
  FSplitter.Parent := Self;
  FSplitter.TargetControl := FPaneFirst;
  FSplitter.OnResized := HandleSplitterResized;

  FPaneSecond := THbCustomControl.Create(Self);
  FPaneSecond.Parent := Self;
  FPaneSecond.Align := alClient;

  if FOrientation = dsoVertical then
  begin
    FPaneFirst.Align := alLeft;
    FSplitter.Align := alLeft;
  end
  else
  begin
    FPaneFirst.Align := alTop;
    FSplitter.Align := alTop;
  end;

  ApplyRatioBounds;
end;

procedure THbDockSplitContainer.ApplyRatioBounds;
var
  Avail, MinSec: Integer;
begin
  if FApplyingRatio then
    Exit;
  FApplyingRatio := True;
  try
    MinSec := Max(28, ScalePixels(28.0));
    if FOrientation = dsoVertical then
    begin
      Avail := Width - FSplitter.Width;
      if Avail > MinSec * 2 then
        FPaneFirst.Width := EnsureRange(Round(Avail * FRatio), MinSec, Avail - MinSec)
      else
        FPaneFirst.Width := Max(28, Width div 2);
    end
    else
    begin
      Avail := Height - FSplitter.Height;
      if Avail > MinSec * 2 then
        FPaneFirst.Height := EnsureRange(Round(Avail * FRatio), MinSec, Avail - MinSec)
      else
        FPaneFirst.Height := Max(28, Height div 2);
    end;
  finally
    FApplyingRatio := False;
  end;
end;

procedure THbDockSplitContainer.HandleSplitterResized(Sender: TObject);
var
  Avail: Integer;
  NewRatio: Single;
begin
  if FApplyingRatio then
    Exit;
  if FOrientation = dsoVertical then
  begin
    Avail := Max(1, Width - FSplitter.Width);
    NewRatio := FPaneFirst.Width / Avail;
  end
  else
  begin
    Avail := Max(1, Height - FSplitter.Height);
    NewRatio := FPaneFirst.Height / Avail;
  end;
  FRatio := EnsureRange(NewRatio, 0.05, 0.95);
  if Assigned(FOnRatioChanged) then
    FOnRatioChanged(FSplitNodeId, FRatio);
end;

procedure THbDockSplitContainer.Resize;
begin
  inherited Resize;
  ApplyRatioBounds;
end;

procedure THbDockSplitContainer.Render;
var
  Tok: THbTokens;
begin
  Tok := GetTokens;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := AlphaColorToColor(Tok.Surface);
  Canvas.FillRect(ClientRect);
end;

{ THbWindowProportionHelper }

class procedure THbWindowProportionHelper.ApplyProportions(AForm: TCustomForm;
  const AProp: THbWindowProportion);
var
  Mon: TMonitor;
  WorkW, WorkH: Integer;
  TargetW, TargetH: Integer;
begin
  if not Assigned(AForm) then
    Exit;

  Mon := Screen.MonitorFromWindow(AForm.Handle);
  if not Assigned(Mon) then
    Mon := Screen.PrimaryMonitor;

  WorkW := Mon.WorkareaRect.Width;
  WorkH := Mon.WorkareaRect.Height;

  TargetW := Round(WorkW * AProp.WidthRatio);
  TargetH := Round(WorkH * AProp.HeightRatio);

  if AProp.MinWidthPx > 0 then
    TargetW := Max(TargetW, AProp.MinWidthPx);
  if AProp.MinHeightPx > 0 then
    TargetH := Max(TargetH, AProp.MinHeightPx);

  if AProp.LockAspectRatio and (AProp.AspectRatio > 0.01) then
  begin
    if TargetW / TargetH > AProp.AspectRatio then
      TargetW := Round(TargetH * AProp.AspectRatio)
    else
      TargetH := Round(TargetW / AProp.AspectRatio);
  end;

  AForm.SetBounds(
    Mon.WorkareaRect.Left + (WorkW - TargetW) div 2,
    Mon.WorkareaRect.Top + (WorkH - TargetH) div 2,
    TargetW,
    TargetH
  );
end;

class procedure THbWindowProportionHelper.RescueOffScreenWindow(AForm: TCustomForm);
begin
  THbMonitorGuard.EnsureWindowVisible(AForm, 32);
end;

{ THbMonitorGuard }

class function THbMonitorGuard.GetAllMonitorWorkareas: TArray<THbMonitorWorkareaInfo>;
var
  I, MonDpi: Integer;
  Mon: TMonitor;
begin
  if (Screen = nil) or (Screen.MonitorCount <= 0) then
    Exit(nil);
  SetLength(Result, Screen.MonitorCount);
  for I := 0 to Screen.MonitorCount - 1 do
  begin
    Mon := Screen.Monitors[I];
    Result[I].MonitorId := Format('MON_%d', [Mon.MonitorNum]);
    Result[I].BoundsRect := Mon.BoundsRect;
    Result[I].WorkareaRect := Mon.WorkareaRect;
    MonDpi := Mon.PixelsPerInch;
    if MonDpi <= 0 then
      MonDpi := 96;
    Result[I].DPI := MonDpi;
    Result[I].IsPrimary := Mon.Primary;
  end;
end;

class function THbMonitorGuard.EnsureWindowVisible(AForm: TCustomForm;
  AMinVisibleTitlePx: Integer): Boolean;
var
  Mons: TArray<THbMonitorWorkareaInfo>;
  CurRect, TargetRect: TRect;
  Idx: Integer;
begin
  if AForm = nil then
    Exit(False);
  Mons := GetAllMonitorWorkareas;
  if Length(Mons) = 0 then
    Exit(False);
  if AForm.HandleAllocated and GetWindowRect(AForm.Handle, CurRect) then
  begin
  end
  else
    CurRect := AForm.BoundsRect;

  if THbMonitorGuardMath.IsTitleBarSufficientlyVisible(CurRect, Mons, AMinVisibleTitlePx) then
  begin
    Idx := THbMonitorGuardMath.SelectTargetMonitor(CurRect, Mons, '');
    TargetRect := THbMonitorGuardMath.ClampWindowToWorkarea(
      CurRect, Mons[Idx].WorkareaRect, Mons[Idx].DPI, AMinVisibleTitlePx, 0.92, 48.0, False);
    if TargetRect <> CurRect then
    begin
      AForm.SetBounds(TargetRect.Left, TargetRect.Top, TargetRect.Width, TargetRect.Height);
      Exit(True);
    end;
    Exit(False);
  end;

  Idx := THbMonitorGuardMath.SelectTargetMonitor(CurRect, Mons, '');
  TargetRect := THbMonitorGuardMath.ClampWindowToWorkarea(
    CurRect, Mons[Idx].WorkareaRect, Mons[Idx].DPI, AMinVisibleTitlePx, 0.92, 48.0, False);
  AForm.SetBounds(TargetRect.Left, TargetRect.Top, TargetRect.Width, TargetRect.Height);
  Result := True;
end;

class function THbMonitorGuard.CapturePlacement(AForm: TCustomForm): THbMonitorPlacement;
var
  Mons: TArray<THbMonitorWorkareaInfo>;
  CurRect: TRect;
  Idx: Integer;
begin
  Result := THbMonitorPlacement.DefaultPlacement;
  if AForm = nil then
    Exit;
  Mons := GetAllMonitorWorkareas;
  if Length(Mons) = 0 then
    Exit;
  if AForm.HandleAllocated and GetWindowRect(AForm.Handle, CurRect) then
  begin
  end
  else
    CurRect := AForm.BoundsRect;
  Idx := THbMonitorGuardMath.SelectTargetMonitor(CurRect, Mons, '');
  Result := THbMonitorGuardMath.CaptureRelativePlacement(CurRect, Mons[Idx]);
end;

class function THbMonitorGuard.RestorePlacement(AForm: TCustomForm;
  const APlacement: THbMonitorPlacement; AMaxWorkareaRatio: Single): Boolean;
var
  Mons: TArray<THbMonitorWorkareaInfo>;
  Resolved: TRect;
begin
  if AForm = nil then
    Exit(False);
  Mons := GetAllMonitorWorkareas;
  if Length(Mons) = 0 then
    Exit(False);
  Resolved := THbMonitorGuardMath.ResolveRelativePlacement(APlacement, Mons, AMaxWorkareaRatio);
  AForm.SetBounds(Resolved.Left, Resolved.Top, Resolved.Width, Resolved.Height);
  Result := True;
end;

{ Pure Dock Chrome / Hit-Test Helpers }

function HbDockHitTestGuideZone(AWidth, AHeight: Integer; const AClientPt: TPoint;
  const AAllowedAreas, ATargetAllowedAreas: THbDockPositions): THbDockGuideZone;
var
  W, H, EdgeMarginX, EdgeMarginY: Integer;
begin
  W := Max(1, AWidth);
  H := Max(1, AHeight);
  EdgeMarginX := Max(28, Round(W * 0.22));
  EdgeMarginY := Max(28, Round(H * 0.22));

  if not PtInRect(Rect(0, 0, W, H), AClientPt) then
    Exit(dgzNone);

  if (AClientPt.X <= EdgeMarginX) and (dpLeft in AAllowedAreas) and (dpLeft in ATargetAllowedAreas) then
    Exit(dgzLeft);
  if (AClientPt.X >= W - EdgeMarginX) and (dpRight in AAllowedAreas) and (dpRight in ATargetAllowedAreas) then
    Exit(dgzRight);
  if (AClientPt.Y <= EdgeMarginY) and (dpTop in AAllowedAreas) and (dpTop in ATargetAllowedAreas) then
    Exit(dgzTop);
  if (AClientPt.Y >= H - EdgeMarginY) and (dpBottom in AAllowedAreas) and (dpBottom in ATargetAllowedAreas) then
    Exit(dgzBottom);
  if (dpCenterTab in AAllowedAreas) and (dpCenterTab in ATargetAllowedAreas) then
    Exit(dgzCenterTab);

  Result := dgzNone;
end;

function HbDockComputeGuideZoneRect(AWidth, AHeight: Integer; AZone: THbDockGuideZone): TRect;
var
  W, H, SplitW, SplitH: Integer;
begin
  W := Max(60, AWidth);
  H := Max(60, AHeight);
  SplitW := Max(36, Round(W * 0.35));
  SplitH := Max(36, Round(H * 0.35));

  case AZone of
    dgzLeft:      Result := Rect(0, 0, SplitW, H);
    dgzRight:     Result := Rect(W - SplitW, 0, W, H);
    dgzTop:       Result := Rect(0, 0, W, SplitH);
    dgzBottom:    Result := Rect(0, H - SplitH, W, H);
    dgzCenterTab: Result := Rect(8, 8, W - 8, H - 8);
  else
    Result := TRect.Empty;
  end;
end;

function HbDockFindTabBarAt(ASiteCtrl: TWinControl; const AClientPt: TPoint;
  out ABarPt: TPoint): THbPageControl;

  function FindIn(ARoot: TWinControl): THbPageControl;
  var
    I: Integer;
    C: TControl;
    Origin, LocalPt: TPoint;
  begin
    Result := nil;
    for I := 0 to ARoot.ControlCount - 1 do
    begin
      C := ARoot.Controls[I];
      if (not C.Visible) or (not (C is TWinControl)) then
        Continue;
      if C is THbPageControl then
      begin
        Origin := ASiteCtrl.ScreenToClient(THbPageControl(C).ClientToScreen(Point(0, 0)));
        LocalPt := Point(AClientPt.X - Origin.X, AClientPt.Y - Origin.Y);
        if PtInRect(THbPageControl(C).TabStripRect, LocalPt) then
          Exit(THbPageControl(C));
      end
      else
      begin
        Result := FindIn(TWinControl(C));
        if Result <> nil then
          Exit;
      end;
    end;
  end;

begin
  Result := FindIn(ASiteCtrl);
  if Result <> nil then
    ABarPt := Result.ScreenToClient(ASiteCtrl.ClientToScreen(AClientPt))
  else
    ABarPt := Point(-1, -1);
end;

procedure HbDockSetTabStripDrop(ASiteCtrl: TWinControl; ABar: THbPageControl;
  AInsertIndex: Integer);

  procedure ClearIn(ARoot: TWinControl);
  var
    I: Integer;
    C: TControl;
  begin
    for I := 0 to ARoot.ControlCount - 1 do
    begin
      C := ARoot.Controls[I];
      if C is THbPageControl then
      begin
        if (C <> ABar) and (THbPageControl(C).DropInsertIndex >= 0) then
          THbPageControl(C).DropInsertIndex := -1;
      end
      else if C is TWinControl then
        ClearIn(TWinControl(C));
    end;
  end;

begin
  ClearIn(ASiteCtrl);
  if (ABar <> nil) and (ABar.DropInsertIndex <> AInsertIndex) then
    ABar.DropInsertIndex := AInsertIndex;
end;

function HbDockDockedPositionOfInstance(AModel: THbDockLayoutModel;
  const AInstanceId: string): THbDockPosition;
var
  Grp: THbDockTabGroupNode;
  Node: THbDockNode;
  Split: THbDockSplitNode;
begin
  Result := dpCenterTab;
  if not AModel.FindGroupByInstance(AInstanceId, Grp) then
    Exit;
  Node := Grp;
  while Node.Parent is THbDockSplitNode do
  begin
    Split := THbDockSplitNode(Node.Parent);
    if Split.Orientation = dsoVertical then
    begin
      if Split.First = Node then
        Exit(dpLeft)
      else
        Exit(dpRight);
    end
    else if Split.First = Node then
      Exit(dpTop)
    else
      Exit(dpBottom);
  end;
end;

procedure HbDockPaintSiteSurface(ACanvas: TCanvas; const AClientRect: TRect;
  const ATokens: THbTokens);
var
  Scope: THbPaintScope;
  Brush: TGPSolidBrush;
  Pen: TGPPen;
begin
  ACanvas.Brush.Style := bsSolid;
  ACanvas.Brush.Color := AlphaColorToColor(ATokens.Surface);
  ACanvas.FillRect(AClientRect);

  Scope := THbPaintScope.BeginPaint(ACanvas, AClientRect);
  try
    Brush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.Surface));
    Scope.Graphics.FillRectangle(Brush, MakeRect(0.0, 0.0, Single(AClientRect.Width), Single(AClientRect.Height)));
    Pen := THbGdiPlusScratchpad.Pen(ColorToARGB(ATokens.Border), 1.0);
    Scope.Graphics.DrawRectangle(Pen, MakeRect(0.5, 0.5, Max(1.0, AClientRect.Width - 1.0), Max(1.0, AClientRect.Height - 1.0)));
  finally
    Scope.EndPaint;
  end;
end;

procedure HbDockComputePanelHeaderRects(AWidth, APpi: Integer;
  AHeaderHeightDip: Single; AHideHeader, ACloseable, AFloatable: Boolean;
  out AHeaderHeightPx: Integer; out ACloseBtnRect, AFloatBtnRect: TRect);
var
  BtnSize, Gap, RightX, TopY: Integer;
  Scale: Single;
begin
  if AHideHeader then
  begin
    AHeaderHeightPx := 0;
    ACloseBtnRect := TRect.Empty;
    AFloatBtnRect := TRect.Empty;
    Exit;
  end;

  Scale := Max(96, APpi) / 96.0;
  AHeaderHeightPx := Max(24, Round(AHeaderHeightDip * Scale));
  BtnSize := Max(18, Round(20.0 * Scale));
  Gap := Round(4.0 * Scale);
  TopY := Max(2, (AHeaderHeightPx - BtnSize) div 2);
  RightX := AWidth - Round(6.0 * Scale);

  if ACloseable then
  begin
    ACloseBtnRect := Rect(RightX - BtnSize, TopY, RightX, TopY + BtnSize);
    RightX := ACloseBtnRect.Left - Gap;
  end
  else
    ACloseBtnRect := TRect.Empty;

  if AFloatable then
    AFloatBtnRect := Rect(RightX - BtnSize, TopY, RightX, TopY + BtnSize)
  else
    AFloatBtnRect := TRect.Empty;
end;

procedure HbDockPaintPanelChrome(ACanvas: TCanvas; const AClientRect: TRect;
  const ATokens: THbTokens; APpi, AHeaderHeightPx, AHoveredBtn, APressedBtn: Integer;
  ACloseable, AFloatable: Boolean; const ACloseBtnRect, AFloatBtnRect: TRect;
  const ATitle: string);
var
  Scope: THbPaintScope;
  Scale: Single;
  HeaderR, BtnR: TGPRectF;
  Path: TGPGraphicsPath;
  Brush: TGPSolidBrush;
  Pen: TGPPen;
  LDC: HDC;
  LFont, LOldFont: HFONT;
  LPrevBk: Integer;
  TitleR: TRect;
  TitleEnd: Integer;
  CX, CY, Half: Single;

  procedure DrawBtnBg(const R: TRect; AIdx: Integer);
  var
    FillCol: TAlphaColor;
  begin
    if R.IsEmpty then
      Exit;
    if APressedBtn = AIdx then
      FillCol := BlendAlphaColor(ATokens.SurfaceAlt, ATokens.Primary, 0.25)
    else if AHoveredBtn = AIdx then
      FillCol := ATokens.Soft
    else
      Exit;
    BtnR := MakeRect(Single(R.Left), Single(R.Top), Single(R.Width), Single(R.Height));
    Path := HbCreateRoundRectPath(BtnR, 4.0 * Scale);
    try
      Brush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(FillCol));
      Scope.Graphics.FillPath(Brush, Path);
    finally
      Path.Free;
    end;
  end;

begin
  Scale := Max(96, APpi) / 96.0;
  ACanvas.Brush.Style := bsSolid;
  ACanvas.Brush.Color := AlphaColorToColor(ATokens.Surface);
  ACanvas.FillRect(AClientRect);
  if AHeaderHeightPx <= 0 then
    Exit;

  Scope := THbPaintScope.BeginPaint(ACanvas, AClientRect);
  try
    Brush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(ATokens.SurfaceAlt));
    HeaderR := MakeRect(0.0, 0.0, Single(AClientRect.Width), Single(AHeaderHeightPx));
    Scope.Graphics.FillRectangle(Brush, HeaderR);

    Pen := THbGdiPlusScratchpad.Pen(ColorToARGB(ATokens.Border), 1.0);
    Scope.Graphics.DrawLine(Pen, 0.0, Single(AHeaderHeightPx) - 0.5,
      Single(AClientRect.Width), Single(AHeaderHeightPx) - 0.5);

    if AFloatable and not AFloatBtnRect.IsEmpty then
    begin
      DrawBtnBg(AFloatBtnRect, 0);
      CX := (AFloatBtnRect.Left + AFloatBtnRect.Right) * 0.5;
      CY := (AFloatBtnRect.Top + AFloatBtnRect.Bottom) * 0.5;
      Half := 4.0 * Scale;
      Pen := THbGdiPlusScratchpad.Pen(ColorToARGB(ATokens.InkMuted), Max(1.2, 1.4 * Scale));
      Scope.Graphics.DrawRectangle(Pen, MakeRect(CX - Half, CY - Half, Half * 2.0, Half * 2.0));
    end;

    if ACloseable and not ACloseBtnRect.IsEmpty then
    begin
      DrawBtnBg(ACloseBtnRect, 1);
      CX := (ACloseBtnRect.Left + ACloseBtnRect.Right) * 0.5;
      CY := (ACloseBtnRect.Top + ACloseBtnRect.Bottom) * 0.5;
      Half := 4.0 * Scale;
      Pen := THbGdiPlusScratchpad.Pen(ColorToARGB(ATokens.InkMuted), Max(1.2, 1.4 * Scale));
      Scope.Graphics.DrawLine(Pen, CX - Half, CY - Half, CX + Half, CY + Half);
      Scope.Graphics.DrawLine(Pen, CX + Half, CY - Half, CX - Half, CY + Half);
    end;
  finally
    Scope.EndPaint;
  end;

  LDC := ACanvas.Handle;
  LPrevBk := SetBkMode(LDC, TRANSPARENT);
  try
    LFont := CreateFontW(-Max(1, Round(ATokens.SizeS * Scale)), 0, 0, 0, FW_SEMIBOLD,
      0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
      CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(ATokens.FontFamily));
    LOldFont := SelectObject(LDC, LFont);
    try
      SetTextColor(LDC, ColorToRGB(AlphaColorToColor(ATokens.Ink)));
      if not AFloatBtnRect.IsEmpty then
        TitleEnd := AFloatBtnRect.Left - Round(6.0 * Scale)
      else if not ACloseBtnRect.IsEmpty then
        TitleEnd := ACloseBtnRect.Left - Round(6.0 * Scale)
      else
        TitleEnd := AClientRect.Width - Round(8.0 * Scale);
      TitleR := Rect(Round(10.0 * Scale), 0, Max(16, TitleEnd), AHeaderHeightPx);
      DrawTextW(LDC, PChar(ATitle), Length(ATitle), TitleR,
        DT_LEFT or DT_VCENTER or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX);
    finally
      SelectObject(LDC, LOldFont);
      DeleteObject(LFont);
    end;
  finally
    SetBkMode(LDC, LPrevBk);
  end;
end;

end.
