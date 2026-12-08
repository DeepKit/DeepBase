{ ============================================================================
  DeepBase.VCL.HB.Dock - Model-Driven Docking, Floating Bridge & Multi-Monitor Guard

  Version: 2.0 (Delphi 13.1 on Win64)
  Description: Model-driven THbDockSite (reusing THbSplitter + THbPageViewHost +
               THbDockLayoutModel), THbDockPanel with explicit Owner<>Parent
               invariants and IHbDockPanelContent lifecycle + async ForceQueue
               circuit breaker, transparent click-through guide overlay,
               THbMonitorGuard, and THbWindowProportionHelper.
  ============================================================================ }

unit DeepBase.VCL.HB.Dock;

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
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  Vcl.ExtCtrls,
  DeepBase.HB.Core,
  DeepBase.HB.Dock.Types,
  DeepBase.HB.Dock.Model,
  DeepBase.HB.Floating.Types,
  DeepBase.HB.PageControl.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Splitter,
  DeepBase.VCL.HB.PageControl,
  DeepBase.VCL.HB.PageHost,
  DeepBase.VCL.HB.Floating;

type
  THbDockSite = class;
  THbDockPanel = class;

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

  /// <summary>
  /// Layered, click-through transparent compass overlay painted above docked content
  /// when ActiveGuideZone <> dgzNone.
  /// </summary>
  THbDockGuideOverlay = class(TCustomForm)
  private
    FSite: THbDockSite;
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
    procedure SyncToSite(ASite: THbDockSite; AZone: THbDockGuideZone);
    property ActiveZone: THbDockGuideZone read FActiveZone write SetActiveZone;
  end;

  /// <summary>
  /// Internal split container coupling THbDockSplitNode ratio with THbSplitter.
  /// Inherits THbCustomControl so layout wrappers never expose native Win95 panels.
  /// </summary>
  THbDockSplitContainer = class(THbCustomControl)
  private
    FSite: THbDockSite;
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
    constructor CreateSplit(AOwner: TComponent; ASite: THbDockSite;
      const ASplitNodeId: string; AOrientation: THbDockSplitOrientation; ARatio: Single);
    property PaneFirst: THbCustomControl read FPaneFirst;
    property PaneSecond: THbCustomControl read FPaneSecond;
  end;

  /// <summary>
  /// THbDockStagingHost: DockSite 内部的隐藏中转宿主。换面期间面板临时停在这里，
  /// 让面板（连同整棵后代 HWND 树）始终有真实父窗口，不必被 VCL 销毁重建。
  /// </summary>
  THbDockStagingHost = class(THbCustomControl);

  /// <summary>
  /// THbDockSite: Model-driven dock container composing THbDockLayoutModel,
  /// THbSplitter, THbPageViewHost, interactive split depth cap, and guide overlay.
  /// </summary>
  THbDockSite = class(THbCustomControl)
  private
    FModel: THbDockLayoutModel;
    FOwnsModel: Boolean;
    FPanels: TList<THbDockPanel>;
    FVisualRoot: TWinControl;
    FVisualOwner: TComponent;
    FStagingHost: THbDockStagingHost;
    FGuideOverlay: THbDockGuideOverlay;
    FActiveGuideZone: THbDockGuideZone;
    FMaxInteractiveSplitDepth: Integer;
    FAllowedAreas: THbDockPositions;
    FUpdatingFromSplitter: Boolean;
    FRebuildPending: Boolean;
    FDestroyingSite: Boolean;
    FHideSinglePanelHeader: Boolean;
    FOnActivePanelChanged: TNotifyEvent;
    FOnContentFault: THbDockPanelFaultEvent;
    procedure SetActiveGuideZone(Value: THbDockGuideZone);
    procedure SetMaxInteractiveSplitDepth(Value: Integer);
    procedure SetHideSinglePanelHeader(Value: Boolean);
    procedure RefreshPanelHeaderLayouts;
    function StagingHost: THbDockStagingHost;
    procedure DetachDockedPanelsToHiddenStaging;
    function BuildControlForNode(ANode: THbDockNode; AParentCtrl: TWinControl): TWinControl;
    procedure HandleHostPageChange(Sender: TObject; const ANewTabId: string; APageIndex: Integer);
    procedure HandleHostTabClose(Sender: TObject; ATabIndex: Integer; var CanClose: Boolean);
    procedure NotifySplitRatioChanged(const ASplitNodeId: string; ANewRatio: Single);
    procedure DetachPanelInternal(APanel: THbDockPanel);
    procedure EnsurePanelId(APanel: THbDockPanel);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Resize; override;
    procedure Render; override;
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure ThemeChanged; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure DockPanel(APanel: THbDockPanel; APosition: THbDockPosition); overload;
    function DockPanel(APanel: THbDockPanel; APosition: THbDockPosition;
      const ATargetInstanceId: string; ARatio: Single = 0.35;
      AInteractive: Boolean = False): Boolean; overload;
    procedure UndockPanel(APanel: THbDockPanel);
    function RequestClosePanel(APanel: THbDockPanel): Boolean;

    function FindPanelByInstanceId(const AInstanceId: string): THbDockPanel;
    function CanSplitInteractive(const ATargetInstanceId: string = ''): Boolean;
    function HitTestGuideZone(const AClientPt: TPoint;
      const ATargetAllowedAreas: THbDockPositions = [dpLeft, dpRight, dpTop, dpBottom, dpCenterTab]): THbDockGuideZone;
    function ComputeGuideZoneRect(AZone: THbDockGuideZone): TRect;
    function HitTestPanelAt(const AClientPt: TPoint): THbDockPanel;
    function ReorderTabInGroup(const AGroupNodeId, AInstanceId: string; ANewIndex: Integer): Boolean;
    procedure RebuildFromModel;

    property Model: THbDockLayoutModel read FModel;
    property Panels: TList<THbDockPanel> read FPanels;
    property ActiveGuideZone: THbDockGuideZone read FActiveGuideZone write SetActiveGuideZone;
    property AllowedAreas: THbDockPositions read FAllowedAreas write FAllowedAreas;
    property MaxInteractiveSplitDepth: Integer read FMaxInteractiveSplitDepth write SetMaxInteractiveSplitDepth default 2;
    property OnActivePanelChanged: TNotifyEvent read FOnActivePanelChanged write FOnActivePanelChanged;
    property OnContentFault: THbDockPanelFaultEvent read FOnContentFault write FOnContentFault;
  published
    property Align;
    property Anchors;
    property HideSinglePanelHeader: Boolean read FHideSinglePanelHeader write SetHideSinglePanelHeader default False;
  end;

  /// <summary>
  /// THbDockPanel: Individual dockable/floatable panel with vector header bar,
  /// strict Owner <> Parent lifecycle isolation, and Fault Async Circuit Breaker.
  /// 句柄稳定：面板窗口一生只创建一次，停靠、撕离、回停、换面都只做一次 Win32 换父，
  /// 后代 HWND（含别的进程挂在下面的浏览器宿主窗口）全程存活。
  /// </summary>
  THbDockPanel = class(THbCustomControl)
  private
    FInstanceId: string;
    FTitle: string;
    FPosition: THbDockPosition;
    FAllowedAreas: THbDockPositions;
    FIsFloating: Boolean;
    FFloatForm: THbFloatingForm;
    FSite: THbDockSite;
    FCloseable: Boolean;
    FFloatable: Boolean;
    FLifecycleState: THbDockPanelLifecycleState;
    FOwnership: THbDockPanelOwnership;
    FContentObject: TObject;
    FContentInterface: IHbDockPanelContent;
    FContentControl: TControl;
    FSubscriptions: IHbDockSubscriptionBag;
    FAliveToken: IHbDockAliveToken;
    FHeaderHeightDip: Single;
    FHeaderHeightPx: Integer;
    FFloatBtnRect: TRect;
    FCloseBtnRect: TRect;
    FHoveredBtn: Integer; // -1 none, 0 float, 1 close
    FPressedBtn: Integer;
    FHeaderDragArmed: Boolean;
    FDraggingHeader: Boolean;
    FDragStartScreenPt: TPoint;
    FInFaultCircuitBreaker: Boolean;
    FCircuitTripped: Boolean;
    FReparenting: Boolean;
    FLastFaultStep: string;
    FLastFaultMessage: string;
    FOnClosing: THbDockPanelClosingEvent;
    FOnContentFault: THbDockPanelFaultEvent;
    procedure SetTitle(const Value: string);
    procedure SetInstanceId(const Value: string);
    function ShouldHideHeader: Boolean;
    procedure UpdateHeaderRects;
    procedure AttachContentHostLayout;
    function ExecuteContentGuarded(const AStep: string; const AAction: TProc): Boolean;
    procedure HandleContentFault(const AStep: string; AException: Exception);
    procedure TripFaultCircuitBreaker;
    procedure HandleFloatFormClose(Sender: TObject; const AKey: THbFloatingScopeKey);
    procedure HandleFloatFormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure ReleaseFloatFormWithoutClosingPanel;
    procedure ReleaseContentOnClose(ADisposeObject: Boolean);
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Resize; override;
    procedure Render; override;
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure ThemeChanged; override;
    procedure DestroyHandle; override;
    procedure SetParent(AParent: TWinControl); override;
    procedure CMRecreateWnd(var Message: TMessage); message CM_RECREATEWND;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure AttachContent(AContent: TObject;
      AOwnership: THbDockPanelOwnership = dpoCallerOwned);
    procedure DetachContent;
    procedure TearOffToFloat;
    procedure DockBackTo(ASite: THbDockSite; APosition: THbDockPosition); overload;
    procedure DockBackTo(ASite: THbDockSite; APosition: THbDockPosition;
      const ATargetInstanceId: string; ARatio: Single = 0.35); overload;
    function RequestClose: Boolean;
    procedure NotifyBeforeReparent(ANewSurface: THbDockPosition);
    procedure NotifyAfterReparent(ANewSurface: THbDockPosition);

    property InstanceId: string read FInstanceId write SetInstanceId;
    property AllowedAreas: THbDockPositions read FAllowedAreas write FAllowedAreas;
    property IsFloating: Boolean read FIsFloating;
    property FloatForm: THbFloatingForm read FFloatForm;
    property Site: THbDockSite read FSite;
    property LifecycleState: THbDockPanelLifecycleState read FLifecycleState;
    property Ownership: THbDockPanelOwnership read FOwnership;
    property ContentObject: TObject read FContentObject;
    property ContentControl: TControl read FContentControl;
    property HeaderHeightPx: Integer read FHeaderHeightPx;
    property CircuitTripped: Boolean read FCircuitTripped;
    property LastFaultStep: string read FLastFaultStep;
    property LastFaultMessage: string read FLastFaultMessage;
    property Closeable: Boolean read FCloseable write FCloseable default True;
    property Floatable: Boolean read FFloatable write FFloatable default True;
    property OnClosing: THbDockPanelClosingEvent read FOnClosing write FOnClosing;
    property OnContentFault: THbDockPanelFaultEvent read FOnContentFault write FOnContentFault;
  published
    property Align;
    property Anchors;
    property Title: string read FTitle write SetTitle;
    property Position: THbDockPosition read FPosition write FPosition default dpCenterTab;
  end;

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

implementation

var
  GNextPanelSeq: Int64 = 0;

function NextGeneratedInstanceId: string;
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

procedure THbDockGuideOverlay.SyncToSite(ASite: THbDockSite; AZone: THbDockGuideZone);
var
  OriginPt: TPoint;
  ExStyle: NativeInt;
begin
  FSite := ASite;
  FActiveZone := AZone;
  if (ASite = nil) or (not ASite.HandleAllocated) or (not ASite.Showing) or (AZone = dgzNone) then
  begin
    if HandleAllocated then
      ShowWindow(Handle, SW_HIDE);
    Visible := False;
    Exit;
  end;

  HandleNeeded;
  OriginPt := ASite.ClientToScreen(Point(0, 0));
  SetBounds(OriginPt.X, OriginPt.Y, Max(60, ASite.Width), Max(60, ASite.Height));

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

  if (FSite = nil) or (FActiveZone = dgzNone) then
    Exit;

  Ppi := Max(96, FSite.GetControlPPI);
  Scale := Ppi / 96.0;
  ZoneR := FSite.ComputeGuideZoneRect(FActiveZone);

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

    // Compass center indicator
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

constructor THbDockSplitContainer.CreateSplit(AOwner: TComponent; ASite: THbDockSite;
  const ASplitNodeId: string; AOrientation: THbDockSplitOrientation; ARatio: Single);
begin
  inherited Create(AOwner);
  FSite := ASite;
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
  if FSite <> nil then
    FSite.NotifySplitRatioChanged(FSplitNodeId, FRatio);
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

{ THbDockSite }

constructor THbDockSite.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 600;
  Height := 400;
  FModel := THbDockLayoutModel.Create;
  FOwnsModel := True;
  FPanels := TList<THbDockPanel>.Create;
  FVisualOwner := TComponent.Create(nil);
  FVisualRoot := nil;
  FStagingHost := nil;
  FGuideOverlay := nil;
  FActiveGuideZone := dgzNone;
  FMaxInteractiveSplitDepth := 2;
  FAllowedAreas := [dpLeft, dpRight, dpTop, dpBottom, dpCenterTab, dpFloatWindow];
  FUpdatingFromSplitter := False;
  FRebuildPending := False;
  FDestroyingSite := False;
  FHideSinglePanelHeader := False;
end;

destructor THbDockSite.Destroy;
var
  I: Integer;
  P: THbDockPanel;
begin
  FDestroyingSite := True;
  if FGuideOverlay <> nil then
  begin
    FGuideOverlay.SyncToSite(nil, dgzNone);
    FreeAndNil(FGuideOverlay);
  end;

  for I := FPanels.Count - 1 downto 0 do
  begin
    P := FPanels[I];
    if P <> nil then
    begin
      P.RemoveFreeNotification(Self);
      P.FSite := nil;
      if (not P.IsFloating) and (P.Parent <> nil) then
        P.Parent := nil;
    end;
  end;

  FreeAndNil(FVisualRoot);
  FreeAndNil(FVisualOwner);
  FPanels.Free;
  if FOwnsModel then
    FreeAndNil(FModel);
  inherited Destroy;
end;

procedure THbDockSite.Notification(AComponent: TComponent; Operation: TOperation);
var
  P: THbDockPanel;
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and (AComponent is THbDockPanel) and (not FDestroyingSite) then
  begin
    P := THbDockPanel(AComponent);
    if FPanels.Contains(P) then
      DetachPanelInternal(P);
  end;
end;

procedure THbDockSite.EnsurePanelId(APanel: THbDockPanel);
begin
  if (APanel <> nil) and (Trim(APanel.InstanceId) = '') then
    APanel.FInstanceId := NextGeneratedInstanceId;
end;

procedure THbDockSite.SetHideSinglePanelHeader(Value: Boolean);
begin
  if FHideSinglePanelHeader <> Value then
  begin
    FHideSinglePanelHeader := Value;
    RefreshPanelHeaderLayouts;
  end;
end;

procedure THbDockSite.RefreshPanelHeaderLayouts;
var
  I: Integer;
  P: THbDockPanel;
begin
  for I := 0 to FPanels.Count - 1 do
  begin
    P := FPanels[I];
    if P <> nil then
    begin
      P.UpdateHeaderRects;
      P.AttachContentHostLayout;
      P.Invalidate;
    end;
  end;
end;

function THbDockSite.FindPanelByInstanceId(const AInstanceId: string): THbDockPanel;
var
  I: Integer;
begin
  for I := 0 to FPanels.Count - 1 do
    if (FPanels[I] <> nil) and SameText(FPanels[I].InstanceId, AInstanceId) then
      Exit(FPanels[I]);
  Result := nil;
end;

procedure THbDockSite.SetActiveGuideZone(Value: THbDockGuideZone);
begin
  if FActiveGuideZone <> Value then
  begin
    FActiveGuideZone := Value;
    if Value = dgzNone then
    begin
      if FGuideOverlay <> nil then
        FGuideOverlay.SyncToSite(nil, dgzNone);
    end
    else
    begin
      if FGuideOverlay = nil then
        FGuideOverlay := THbDockGuideOverlay.CreateNew(nil);
      FGuideOverlay.SyncToSite(Self, Value);
    end;
    Invalidate;
  end;
end;

procedure THbDockSite.SetMaxInteractiveSplitDepth(Value: Integer);
begin
  FMaxInteractiveSplitDepth := EnsureRange(Value, 0, HB_DOCK_MAX_TREE_DEPTH);
end;

function THbDockSite.CanSplitInteractive(const ATargetInstanceId: string): Boolean;
var
  CurDepth: Integer;
begin
  if FMaxInteractiveSplitDepth <= 0 then
    Exit(False);
  if FModel.Root = nil then
    Exit(True);
  CurDepth := FModel.GetSplitDepthForInstance(ATargetInstanceId);
  Result := CurDepth < FMaxInteractiveSplitDepth;
end;

function THbDockSite.StagingHost: THbDockStagingHost;
begin
  if FStagingHost = nil then
  begin
    FStagingHost := THbDockStagingHost.Create(Self);
    FStagingHost.Parent := Self;
    FStagingHost.Align := alClient;
    FStagingHost.Visible := False;
  end;
  Result := FStagingHost;
end;

procedure THbDockSite.DetachDockedPanelsToHiddenStaging;
var
  I: Integer;
  P: THbDockPanel;
begin
  for I := 0 to FPanels.Count - 1 do
  begin
    P := FPanels[I];
    if (P <> nil) and (not P.IsFloating) then
    begin
      P.Visible := False;
      P.Parent := StagingHost;
    end;
  end;
end;

procedure THbDockSite.HandleHostPageChange(Sender: TObject; const ANewTabId: string;
  APageIndex: Integer);
var
  Host: THbPageViewHost;
  TabId: string;
  Grp: THbDockTabGroupNode;
begin
  if not (Sender is THbPageViewHost) then
    Exit;
  Host := THbPageViewHost(Sender);
  if ANewTabId <> '' then
    TabId := ANewTabId
  else
    TabId := Host.ActiveTabId;
  if (TabId <> '') and FModel.FindGroupByInstance(TabId, Grp) then
    FModel.SetActiveTab(TabId);
  if Assigned(FOnActivePanelChanged) then
    FOnActivePanelChanged(Self);
end;

procedure THbDockSite.HandleHostTabClose(Sender: TObject; ATabIndex: Integer; var CanClose: Boolean);
var
  Bar: THbPageControl;
  TabId: string;
  Panel: THbDockPanel;
begin
  // Intentional ownership contract: DockSite owns panel destruction via RequestClosePanel
  // (preventing THbPageControl from closing tabs directly out from under model state).
  CanClose := False;
  if not (Sender is THbPageControl) then
    Exit;
  Bar := THbPageControl(Sender);
  if (ATabIndex < 0) or (ATabIndex >= Bar.Tabs.Count) then
    Exit;
  TabId := Bar.Tabs[ATabIndex].Id;
  Panel := FindPanelByInstanceId(TabId);
  if Panel <> nil then
    RequestClosePanel(Panel);
end;

procedure THbDockSite.NotifySplitRatioChanged(const ASplitNodeId: string; ANewRatio: Single);
begin
  if FUpdatingFromSplitter then
    Exit;
  FUpdatingFromSplitter := True;
  try
    FModel.SetSplitRatio(ASplitNodeId, ANewRatio);
  finally
    FUpdatingFromSplitter := False;
  end;
end;

function THbDockSite.BuildControlForNode(ANode: THbDockNode; AParentCtrl: TWinControl): TWinControl;
var
  SplitNode: THbDockSplitNode;
  SplitCtrl: THbDockSplitContainer;
  GrpNode: THbDockTabGroupNode;
  Host: THbPageViewHost;
  I, Idx: Integer;
  InstId: string;
  Panel: THbDockPanel;
  Item: THbTabItemData;
begin
  Result := nil;
  if ANode = nil then
    Exit;

  if ANode is THbDockSplitNode then
  begin
    SplitNode := THbDockSplitNode(ANode);
    SplitCtrl := THbDockSplitContainer.CreateSplit(
      FVisualOwner, Self, SplitNode.NodeId, SplitNode.Orientation, SplitNode.Ratio);
    SplitCtrl.Parent := AParentCtrl;
    SplitCtrl.Align := alClient;
    BuildControlForNode(SplitNode.First, SplitCtrl.PaneFirst);
    BuildControlForNode(SplitNode.Second, SplitCtrl.PaneSecond);
    Exit(SplitCtrl);
  end;

  if ANode is THbDockTabGroupNode then
  begin
    GrpNode := THbDockTabGroupNode(ANode);
    Host := THbPageViewHost.Create(FVisualOwner);
    Host.Parent := AParentCtrl;
    Host.Align := alClient;
    Host.TabBar.TabStyle := tsCard;
    Host.TabBar.OnTabClose := HandleHostTabClose;
    Host.OnPageChange := HandleHostPageChange;

    for I := 0 to GrpNode.InstanceIds.Count - 1 do
    begin
      InstId := GrpNode.InstanceIds[I];
      Panel := FindPanelByInstanceId(InstId);
      if Panel <> nil then
      begin
        Idx := Host.AddPage(InstId, Panel.Title, Panel, poCallerOwned);
        if (Idx >= 0) and (Idx < Host.TabBar.Tabs.Count) then
        begin
          Item := Host.TabBar.Tabs[Idx];
          Item.IsClosable := Panel.Closeable;
          Host.TabBar.Tabs[Idx] := Item;
        end;
      end;
    end;

    if GrpNode.ActiveInstanceId <> '' then
      Host.SelectPage(GrpNode.ActiveInstanceId);
    Exit(Host);
  end;
end;

procedure THbDockSite.RebuildFromModel;
begin
  if FDestroyingSite then
    Exit;
  DisableAlign;
  try
    DetachDockedPanelsToHiddenStaging;
    FreeAndNil(FVisualRoot);
    FreeAndNil(FVisualOwner);
    FVisualOwner := TComponent.Create(nil);

    if FModel.Root <> nil then
      FVisualRoot := BuildControlForNode(FModel.Root, Self);
  finally
    EnableAlign;
    Realign;
  end;
  RefreshPanelHeaderLayouts;
  Invalidate;
end;

procedure THbDockSite.DockPanel(APanel: THbDockPanel; APosition: THbDockPosition);
begin
  DockPanel(APanel, APosition, '', 0.35, False);
end;

function THbDockSite.DockPanel(APanel: THbDockPanel; APosition: THbDockPosition;
  const ATargetInstanceId: string; ARatio: Single; AInteractive: Boolean): Boolean;
var
  EffPos: THbDockPosition;
begin
  if (APanel = nil) or FDestroyingSite then
    Exit(False);

  EnsurePanelId(APanel);
  EffPos := APosition;

  if not (EffPos in FAllowedAreas) or not (EffPos in APanel.AllowedAreas) then
    Exit(False);

  if AInteractive and (EffPos in [dpLeft, dpRight, dpTop, dpBottom]) and
     (not CanSplitInteractive(ATargetInstanceId)) then
  begin
    if (dpCenterTab in FAllowedAreas) and (dpCenterTab in APanel.AllowedAreas) then
      EffPos := dpCenterTab
    else
      Exit(False);
  end;

  if EffPos = dpFloatWindow then
  begin
    if not FPanels.Contains(APanel) then
    begin
      FPanels.Add(APanel);
      APanel.FreeNotification(Self);
    end;
    APanel.FSite := Self;
    APanel.FPosition := dpFloatWindow;
    APanel.TearOffToFloat;
    Exit(True);
  end;

  APanel.NotifyBeforeReparent(EffPos);
  if APanel.IsFloating then
  begin
    // 先停进中转宿主再放开浮动窗：面板句柄全程保活，随后由 RebuildFromModel 摆进新宿主
    APanel.Visible := False;
    APanel.Parent := StagingHost;
    APanel.ReleaseFloatFormWithoutClosingPanel;
  end;

  if not FPanels.Contains(APanel) then
  begin
    FPanels.Add(APanel);
    APanel.FreeNotification(Self);
  end;
  APanel.FSite := Self;
  APanel.FPosition := EffPos;

  if not FModel.Dock(APanel.InstanceId, EffPos, ATargetInstanceId, ARatio) then
    Exit(False);

  RebuildFromModel;
  APanel.NotifyAfterReparent(EffPos);
  Result := True;
end;

procedure THbDockSite.DetachPanelInternal(APanel: THbDockPanel);
begin
  if APanel = nil then
    Exit;
  APanel.RemoveFreeNotification(Self);
  FPanels.Remove(APanel);
  if not APanel.IsFloating then
  begin
    APanel.Visible := False;
    APanel.Parent := nil;
  end;
  APanel.FSite := nil;
  FModel.Close(APanel.InstanceId);
  if not FDestroyingSite then
    RebuildFromModel;
end;

procedure THbDockSite.UndockPanel(APanel: THbDockPanel);
begin
  DetachPanelInternal(APanel);
end;

function THbDockSite.RequestClosePanel(APanel: THbDockPanel): Boolean;
begin
  if APanel = nil then
    Exit(False);
  Result := APanel.RequestClose;
end;

function THbDockSite.HitTestGuideZone(const AClientPt: TPoint;
  const ATargetAllowedAreas: THbDockPositions): THbDockGuideZone;
var
  W, H, EdgeMarginX, EdgeMarginY: Integer;
begin
  W := Max(1, Width);
  H := Max(1, Height);
  EdgeMarginX := Max(28, Round(W * 0.22));
  EdgeMarginY := Max(28, Round(H * 0.22));

  if not PtInRect(Rect(0, 0, W, H), AClientPt) then
    Exit(dgzNone);

  if (AClientPt.X <= EdgeMarginX) and (dpLeft in FAllowedAreas) and (dpLeft in ATargetAllowedAreas) then
    Exit(dgzLeft);
  if (AClientPt.X >= W - EdgeMarginX) and (dpRight in FAllowedAreas) and (dpRight in ATargetAllowedAreas) then
    Exit(dgzRight);
  if (AClientPt.Y <= EdgeMarginY) and (dpTop in FAllowedAreas) and (dpTop in ATargetAllowedAreas) then
    Exit(dgzTop);
  if (AClientPt.Y >= H - EdgeMarginY) and (dpBottom in FAllowedAreas) and (dpBottom in ATargetAllowedAreas) then
    Exit(dgzBottom);
  if (dpCenterTab in FAllowedAreas) and (dpCenterTab in ATargetAllowedAreas) then
    Exit(dgzCenterTab);

  Result := dgzNone;
end;

function THbDockSite.ComputeGuideZoneRect(AZone: THbDockGuideZone): TRect;
var
  W, H, SplitW, SplitH: Integer;
begin
  W := Max(60, Width);
  H := Max(60, Height);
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

function THbDockSite.ReorderTabInGroup(const AGroupNodeId, AInstanceId: string;
  ANewIndex: Integer): Boolean;
begin
  if FDestroyingSite then
    Exit(False);
  Result := FModel.ReorderTab(AGroupNodeId, AInstanceId, ANewIndex);
  if Result then
    RebuildFromModel;
end;

function THbDockSite.HitTestPanelAt(const AClientPt: TPoint): THbDockPanel;
var
  I: Integer;
  P: THbDockPanel;
  TopLeftInSite: TPoint;
  R: TRect;
begin
  for I := 0 to FPanels.Count - 1 do
  begin
    P := FPanels[I];
    if (P <> nil) and (not P.IsFloating) and P.Visible and HandleAllocated and P.HandleAllocated then
    begin
      TopLeftInSite := ScreenToClient(P.ClientToScreen(Point(0, 0)));
      R := Rect(TopLeftInSite.X, TopLeftInSite.Y, TopLeftInSite.X + P.Width, TopLeftInSite.Y + P.Height);
      if PtInRect(R, AClientPt) then
        Exit(P);
    end;
  end;
  Result := nil;
end;

procedure THbDockSite.Resize;
begin
  inherited Resize;
  if (FGuideOverlay <> nil) and (FActiveGuideZone <> dgzNone) then
    FGuideOverlay.SyncToSite(Self, FActiveGuideZone);
end;

procedure THbDockSite.UpdateDpiMetrics(ANewPPI: Integer);
begin
  inherited UpdateDpiMetrics(ANewPPI);
  if (FGuideOverlay <> nil) and (FActiveGuideZone <> dgzNone) then
    FGuideOverlay.SyncToSite(Self, FActiveGuideZone);
end;

procedure THbDockSite.ThemeChanged;
begin
  inherited ThemeChanged;
  if FGuideOverlay <> nil then
    FGuideOverlay.Invalidate;
end;

procedure THbDockSite.Render;
var
  Tok: THbTokens;
  Scope: THbPaintScope;
  Brush: TGPSolidBrush;
  Pen: TGPPen;
begin
  Tok := GetTokens;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := AlphaColorToColor(Tok.Surface);
  Canvas.FillRect(ClientRect);

  Scope := THbPaintScope.BeginPaint(Canvas, ClientRect);
  try
    Brush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tok.Surface));
    Scope.Graphics.FillRectangle(Brush, MakeRect(0.0, 0.0, Single(ClientWidth), Single(ClientHeight)));
    Pen := THbGdiPlusScratchpad.Pen(ColorToARGB(Tok.Border), 1.0);
    Scope.Graphics.DrawRectangle(Pen, MakeRect(0.5, 0.5, Max(1.0, ClientWidth - 1.0), Max(1.0, ClientHeight - 1.0)));
  finally
    Scope.EndPaint;
  end;
end;

{ THbDockPanel }

constructor THbDockPanel.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 280;
  Height := 240;
  FInstanceId := NextGeneratedInstanceId;
  FTitle := 'Dock Panel';
  FPosition := dpCenterTab;
  FAllowedAreas := [dpLeft, dpRight, dpTop, dpBottom, dpCenterTab, dpFloatWindow];
  FIsFloating := False;
  FFloatForm := nil;
  FSite := nil;
  FCloseable := True;
  FFloatable := True;
  FLifecycleState := dplsCreated;
  FOwnership := dpoCallerOwned;
  FContentObject := nil;
  FContentInterface := nil;
  FContentControl := nil;
  FSubscriptions := THbDockSubscriptionBag.Create;
  FAliveToken := THbDockAliveToken.Create;
  FHeaderHeightDip := 32.0;
  FHeaderHeightPx := ScalePixels(FHeaderHeightDip);
  FHoveredBtn := -1;
  FPressedBtn := -1;
  FInFaultCircuitBreaker := False;
  FCircuitTripped := False;
  FReparenting := False;
  UpdateHeaderRects;
end;

destructor THbDockPanel.Destroy;
var
  Token: IHbDockAliveToken;
begin
  Token := FAliveToken;
  if Token <> nil then
    Token.MarkDead;

  ReleaseContentOnClose(True);

  if FSite <> nil then
  begin
    FSite.DetachPanelInternal(Self);
    FSite := nil;
  end;

  if FFloatForm <> nil then
    ReleaseFloatFormWithoutClosingPanel;

  FSubscriptions := nil;
  FAliveToken := nil;
  inherited Destroy;
end;

procedure THbDockPanel.DestroyHandle;
begin
  // 换父期间不销毁：VCL 的 DestroyHandle 会连带销毁全部后代 HWND，外进程子窗口一去不回
  if FReparenting then
    Exit;
  inherited;
end;

procedure THbDockPanel.SetParent(AParent: TWinControl);
begin
  // 无句柄可保、目标无父、原地不动、自身正在释放：走 VCL 常规路径
  if not HandleAllocated or (AParent = nil) or (AParent = Parent) or
    (csDestroying in ComponentState) then
  begin
    inherited;
    Exit;
  end;

  FReparenting := True;
  try
    // VCL 先从旧父摘除（DestroyHandle 已被挡下），再插入新父；它以为句柄重建过
    inherited;
  finally
    FReparenting := False;
  end;
  // Win32 层窗口其实还挂在旧父下，这里补一次真正的换父
  Winapi.Windows.SetParent(WindowHandle, AParent.Handle);
  UpdateBounds;
end;

procedure THbDockPanel.CMRecreateWnd(var Message: TMessage);
begin
  // 面板窗口终身不重建：句柄已存在时忽略重建请求（祖先、主题、父属性连带触发都不例外）
  if HandleAllocated then
    Exit;
  inherited;
end;

procedure THbDockPanel.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if Operation = opRemove then
  begin
    if AComponent = FSite then
      FSite := nil
    else if AComponent = FFloatForm then
      FFloatForm := nil
    else if AComponent = FContentControl then
    begin
      FContentControl := nil;
      if FContentObject = AComponent then
      begin
        FContentObject := nil;
        FContentInterface := nil;
      end;
    end;
  end;
end;

procedure THbDockPanel.SetInstanceId(const Value: string);
var
  CleanId: string;
begin
  CleanId := Trim(Value);
  if CleanId = '' then
    CleanId := NextGeneratedInstanceId;
  FInstanceId := CleanId;
end;

procedure THbDockPanel.SetTitle(const Value: string);
begin
  if FTitle <> Value then
  begin
    FTitle := Value;
    if FFloatForm <> nil then
      FFloatForm.Caption := Value;
    Invalidate;
  end;
end;

procedure THbDockPanel.UpdateDpiMetrics(ANewPPI: Integer);
begin
  FHeaderHeightPx := Max(24, Round(FHeaderHeightDip * Max(96, ANewPPI) / 96.0));
  UpdateHeaderRects;
  AttachContentHostLayout;
  Invalidate;
end;

procedure THbDockPanel.ThemeChanged;
begin
  Invalidate;
end;

function THbDockPanel.ShouldHideHeader: Boolean;
begin
  Result := (not FIsFloating) and (FSite <> nil) and FSite.HideSinglePanelHeader and
    (FSite.Model <> nil) and (FSite.Model.Root is THbDockTabGroupNode);
end;

procedure THbDockPanel.UpdateHeaderRects;
var
  BtnSize, Gap, RightX, TopY: Integer;
  Scale: Single;
begin
  if ShouldHideHeader then
  begin
    FHeaderHeightPx := 0;
    FCloseBtnRect := TRect.Empty;
    FFloatBtnRect := TRect.Empty;
    Exit;
  end;

  Scale := Max(96, GetControlPPI) / 96.0;
  FHeaderHeightPx := Max(24, Round(FHeaderHeightDip * Scale));
  BtnSize := Max(18, Round(20.0 * Scale));
  Gap := Round(4.0 * Scale);
  TopY := Max(2, (FHeaderHeightPx - BtnSize) div 2);
  RightX := Width - Round(6.0 * Scale);

  if FCloseable then
  begin
    FCloseBtnRect := Rect(RightX - BtnSize, TopY, RightX, TopY + BtnSize);
    RightX := FCloseBtnRect.Left - Gap;
  end
  else
    FCloseBtnRect := TRect.Empty;

  if FFloatable then
    FFloatBtnRect := Rect(RightX - BtnSize, TopY, RightX, TopY + BtnSize)
  else
    FFloatBtnRect := TRect.Empty;
end;

procedure THbDockPanel.AttachContentHostLayout;
begin
  if FContentControl <> nil then
    FContentControl.SetBounds(0, FHeaderHeightPx, Width, Max(0, Height - FHeaderHeightPx));
end;

function THbDockPanel.ExecuteContentGuarded(const AStep: string; const AAction: TProc): Boolean;
begin
  if FCircuitTripped or (FLifecycleState = dplsFaulted) then
    Exit(False);
  try
    AAction();
    Result := True;
  except
    on E: Exception do
    begin
      HandleContentFault(AStep, E);
      Result := False;
    end;
  end;
end;

procedure THbDockPanel.HandleContentFault(const AStep: string; AException: Exception);
var
  Token: IHbDockAliveToken;
  PanelSelf: THbDockPanel;
begin
  if FInFaultCircuitBreaker then
    Exit;
  FInFaultCircuitBreaker := True;
  try
    FLifecycleState := dplsFaulted;
    FLastFaultStep := AStep;
    if AException <> nil then
      FLastFaultMessage := AException.Message
    else
      FLastFaultMessage := 'Unknown content exception';

    if FSubscriptions <> nil then
      FSubscriptions.DisposeAll;

    if Assigned(FOnContentFault) then
    try
      FOnContentFault(Self, FInstanceId, AStep, AException);
    except
    end;

    if (FSite <> nil) and Assigned(FSite.OnContentFault) then
    try
      FSite.OnContentFault(Self, FInstanceId, AStep, AException);
    except
    end;

    Token := FAliveToken;
    PanelSelf := Self;
    TThread.ForceQueue(nil,
      procedure
      begin
        if (Token <> nil) and Token.IsAlive then
          PanelSelf.TripFaultCircuitBreaker;
      end);
  finally
    FInFaultCircuitBreaker := False;
  end;
end;

procedure THbDockPanel.TripFaultCircuitBreaker;
begin
  if FCircuitTripped then
    Exit;
  FCircuitTripped := True;
  FLifecycleState := dplsFaulted;

  if FSubscriptions <> nil then
    FSubscriptions.DisposeAll;

  FContentInterface := nil;
  if FContentControl <> nil then
  begin
    FContentControl.RemoveFreeNotification(Self);
    if FOwnership = dpoHostOwned then
    begin
      var CtrlToFree := FContentControl;
      FContentControl := nil;
      FContentObject := nil;
      CtrlToFree.Free;
    end
    else
    begin
      FContentControl.Visible := False;
      FContentControl.Parent := nil;
    end;
  end;
  if HandleAllocated then
    DestroyHandle;
  Invalidate;
end;

procedure THbDockPanel.AttachContent(AContent: TObject; AOwnership: THbDockPanelOwnership);
var
  Intf: IHbDockPanelContent;
  Ctrl: TControl;
begin
  if (FContentObject = AContent) and (FOwnership = AOwnership) and (AContent <> nil) then
    Exit;

  if (FContentObject <> nil) or (FContentInterface <> nil) then
    ReleaseContentOnClose(FOwnership = dpoHostOwned);

  FOwnership := AOwnership;
  FContentObject := AContent;
  FContentInterface := nil;
  FContentControl := nil;
  FCircuitTripped := False;
  FLastFaultStep := '';
  FLastFaultMessage := '';

  FSubscriptions := THbDockSubscriptionBag.Create;

  if AContent = nil then
  begin
    FLifecycleState := dplsCreated;
    Exit;
  end;

  if AContent is TControl then
  begin
    Ctrl := TControl(AContent);
    FContentControl := Ctrl;
    Ctrl.FreeNotification(Self);
    Ctrl.Parent := Self;
    Ctrl.Align := alNone;
    AttachContentHostLayout;
    Ctrl.Visible := True;
  end;

  if Supports(AContent, IHbDockPanelContent, Intf) then
  begin
    FContentInterface := Intf;
    if Intf.GetTitle <> '' then
      Title := Intf.GetTitle;
    if Intf.GetInstanceId <> '' then
      InstanceId := Intf.GetInstanceId;

    FLifecycleState := dplsAttached;
    ExecuteContentGuarded('OnAttached',
      procedure
      begin
        Intf.OnAttached(Self, FSubscriptions);
      end);
  end
  else
    FLifecycleState := dplsAttached;
end;

procedure THbDockPanel.DetachContent;
begin
  ReleaseContentOnClose(False);
end;

procedure THbDockPanel.ReleaseContentOnClose(ADisposeObject: Boolean);
var
  Intf: IHbDockPanelContent;
  Ctrl: TControl;
  Obj: TObject;
begin
  if FLifecycleState = dplsDisposed then
    Exit;

  Intf := FContentInterface;
  Ctrl := FContentControl;
  Obj := FContentObject;

  if Intf <> nil then
  begin
    ExecuteContentGuarded('OnClosed',
      procedure
      begin
        Intf.OnClosed;
      end);
  end;

  if FSubscriptions <> nil then
  begin
    FSubscriptions.DisposeAll;
    FSubscriptions := nil;
  end;

  if Intf <> nil then
  begin
    ExecuteContentGuarded('OnDispose',
      procedure
      begin
        Intf.OnDispose;
      end);
  end;

  FContentInterface := nil;
  FContentControl := nil;
  FContentObject := nil;

  if Ctrl <> nil then
  begin
    Ctrl.RemoveFreeNotification(Self);
    Ctrl.Visible := False;
    if (not (csDestroying in Ctrl.ComponentState)) and (Ctrl.Parent = Self) then
      Ctrl.Parent := nil;
  end;

  if ADisposeObject and (FOwnership = dpoHostOwned) and (Obj <> nil) then
    Obj.Free;

  FLifecycleState := dplsDisposed;
end;

procedure THbDockPanel.NotifyBeforeReparent(ANewSurface: THbDockPosition);
var
  Intf: IHbDockPanelContent;
begin
  Intf := FContentInterface;
  if Intf <> nil then
    ExecuteContentGuarded('OnBeforeReparent',
      procedure
      begin
        Intf.OnBeforeReparent(ANewSurface);
      end);
end;

procedure THbDockPanel.NotifyAfterReparent(ANewSurface: THbDockPosition);
var
  Intf: IHbDockPanelContent;
begin
  Intf := FContentInterface;
  if Intf <> nil then
    ExecuteContentGuarded('OnAfterReparent',
      procedure
      begin
        Intf.OnAfterReparent(ANewSurface);
      end);
end;

procedure THbDockPanel.ReleaseFloatFormWithoutClosingPanel;
var
  OldForm: THbFloatingForm;
begin
  OldForm := FFloatForm;
  FFloatForm := nil;
  FIsFloating := False;
  if OldForm <> nil then
  begin
    OldForm.RemoveFreeNotification(Self);
    OldForm.OnFloatingClose := nil;
    OldForm.OnCloseQuery := nil;
    if Parent = OldForm then
      Parent := nil;
    OldForm.Hide;
    OldForm.Free;
  end;
end;

procedure THbDockPanel.HandleFloatFormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := True;
  if Assigned(FOnClosing) then
    FOnClosing(Self, CanClose);
  if CanClose and (FContentInterface <> nil) then
  begin
    var LocalCan := True;
    var Intf := FContentInterface;
    if ExecuteContentGuarded('OnBeforeClose',
      procedure
      begin
        Intf.OnBeforeClose(LocalCan);
      end) then
      CanClose := LocalCan;
  end;
  if CanClose and (Parent = FFloatForm) then
  begin
    // Detach Self from FFloatForm BEFORE VCL destroys HWND/Form so Owner<>Parent never double-frees
    Visible := False;
    Parent := nil;
  end;
end;

procedure THbDockPanel.HandleFloatFormClose(Sender: TObject; const AKey: THbFloatingScopeKey);
begin
  RequestClose;
end;

procedure THbDockPanel.TearOffToFloat;
var
  ScreenOrigin: TPoint;
  TargetW, TargetH: Integer;
begin
  if FIsFloating then
    Exit;

  NotifyBeforeReparent(dpFloatWindow);

  if HandleAllocated then
    ScreenOrigin := ClientToScreen(Point(0, 0))
  else
    ScreenOrigin := Point(120, 120);

  TargetW := Max(240, Width);
  TargetH := Max(180, Height);

  if FSite <> nil then
  begin
    FSite.FModel.Float(FInstanceId, THbMonitorPlacement.DefaultPlacement);
    FSite.RebuildFromModel;
  end;

  FIsFloating := True;
  FPosition := dpFloatWindow;

  if FFloatForm = nil then
  begin
    FFloatForm := THbFloatingForm.CreateNew(nil);
    FFloatForm.FreeNotification(Self);
    FFloatForm.ScopeKey := THbFloatingScopeKey.Create('hb', 'dock', 'panel', FInstanceId);
    FFloatForm.Caption := FTitle;
    FFloatForm.SetBounds(ScreenOrigin.X, ScreenOrigin.Y, TargetW, TargetH);
    FFloatForm.OnCloseQuery := HandleFloatFormCloseQuery;
    FFloatForm.OnFloatingClose := HandleFloatFormClose;
  end;

  // Enforce strict Owner <> Parent: THbFloatingForm never owns THbDockPanel.
  Parent := FFloatForm;
  Align := alClient;
  Visible := True;
  UpdateHeaderRects;
  AttachContentHostLayout;
  THbMonitorGuard.EnsureWindowVisible(FFloatForm, 32);
  FFloatForm.ShowNoActivate;

  NotifyAfterReparent(dpFloatWindow);
end;

procedure THbDockPanel.DockBackTo(ASite: THbDockSite; APosition: THbDockPosition);
begin
  DockBackTo(ASite, APosition, '', 0.35);
end;

procedure THbDockPanel.DockBackTo(ASite: THbDockSite; APosition: THbDockPosition;
  const ATargetInstanceId: string; ARatio: Single);
begin
  if ASite <> nil then
    ASite.DockPanel(Self, APosition, ATargetInstanceId, ARatio, False)
  else if FIsFloating then
  begin
    NotifyBeforeReparent(APosition);
    ReleaseFloatFormWithoutClosingPanel;
    NotifyAfterReparent(APosition);
  end;
end;

function THbDockPanel.RequestClose: Boolean;
var
  CanClose: Boolean;
  Intf: IHbDockPanelContent;
begin
  CanClose := True;
  if Assigned(FOnClosing) then
    FOnClosing(Self, CanClose);
  if not CanClose then
    Exit(False);

  Intf := FContentInterface;
  if Intf <> nil then
  begin
    var LocalCan := True;
    if ExecuteContentGuarded('OnBeforeClose',
      procedure
      begin
        Intf.OnBeforeClose(LocalCan);
      end) then
      CanClose := LocalCan;
  end;
  if not CanClose then
    Exit(False);

  FLifecycleState := dplsClosing;
  ReleaseContentOnClose(True);

  if FIsFloating then
    ReleaseFloatFormWithoutClosingPanel;

  if FSite <> nil then
    FSite.DetachPanelInternal(Self)
  else
  begin
    Visible := False;
    Parent := nil;
  end;

  Result := True;
end;

procedure THbDockPanel.Resize;
begin
  inherited Resize;
  UpdateHeaderRects;
  AttachContentHostLayout;
end;

procedure THbDockPanel.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  NewHover, Threshold: Integer;
  ScreenPt, SitePt: TPoint;
begin
  inherited MouseMove(Shift, X, Y);
  if FHeaderDragArmed and (not FIsFloating) and (FSite <> nil) then
  begin
    ScreenPt := ClientToScreen(Point(X, Y));
    if not FDraggingHeader then
    begin
      Threshold := Max(6, Round(6.0 * Max(96, GetControlPPI) / 96.0));
      if (Abs(ScreenPt.X - FDragStartScreenPt.X) >= Threshold) or
         (Abs(ScreenPt.Y - FDragStartScreenPt.Y) >= Threshold) then
        FDraggingHeader := True;
    end;
    if FDraggingHeader then
    begin
      SitePt := FSite.ScreenToClient(ScreenPt);
      FSite.ActiveGuideZone := FSite.HitTestGuideZone(SitePt, FAllowedAreas);
      Cursor := crDrag;
      Exit;
    end;
  end;

  NewHover := -1;
  if FCloseable and PtInRect(FCloseBtnRect, Point(X, Y)) then
    NewHover := 1
  else if FFloatable and PtInRect(FFloatBtnRect, Point(X, Y)) then
    NewHover := 0;

  if NewHover <> FHoveredBtn then
  begin
    FHoveredBtn := NewHover;
    if FHoveredBtn >= 0 then
      Cursor := crHandPoint
    else
      Cursor := crDefault;
    Invalidate;
  end;
end;

procedure THbDockPanel.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button = mbLeft then
  begin
    FHeaderDragArmed := False;
    FDraggingHeader := False;
    if FCloseable and PtInRect(FCloseBtnRect, Point(X, Y)) then
      FPressedBtn := 1
    else if FFloatable and PtInRect(FFloatBtnRect, Point(X, Y)) then
      FPressedBtn := 0
    else
    begin
      FPressedBtn := -1;
      if (FHeaderHeightPx > 0) and (not FIsFloating) and (FSite <> nil) and
         (Y >= 0) and (Y < FHeaderHeightPx) then
      begin
        FHeaderDragArmed := True;
        FDragStartScreenPt := ClientToScreen(Point(X, Y));
      end;
    end;
    Invalidate;
  end;
end;

procedure THbDockPanel.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Btn: Integer;
  WasDragging: Boolean;
  ScreenPt, SitePt: TPoint;
  Zone: THbDockGuideZone;
  TargetPos: THbDockPosition;
  TargetPanel: THbDockPanel;
  TargetId: string;
begin
  inherited MouseUp(Button, Shift, X, Y);
  Btn := FPressedBtn;
  WasDragging := FDraggingHeader;
  FPressedBtn := -1;
  FHeaderDragArmed := False;
  FDraggingHeader := False;

  if (Button = mbLeft) and WasDragging and (not FIsFloating) and (FSite <> nil) then
  begin
    ScreenPt := ClientToScreen(Point(X, Y));
    SitePt := FSite.ScreenToClient(ScreenPt);
    Zone := FSite.HitTestGuideZone(SitePt, FAllowedAreas);
    FSite.ActiveGuideZone := dgzNone;
    Cursor := crDefault;
    case Zone of
      dgzLeft: TargetPos := dpLeft;
      dgzRight: TargetPos := dpRight;
      dgzTop: TargetPos := dpTop;
      dgzBottom: TargetPos := dpBottom;
      dgzCenterTab: TargetPos := dpCenterTab;
    else
      Exit;
    end;
    TargetPanel := FSite.HitTestPanelAt(SitePt);
    if (TargetPanel <> nil) and (TargetPanel <> Self) then
      TargetId := TargetPanel.InstanceId
    else
      TargetId := '';
    FSite.DockPanel(Self, TargetPos, TargetId, 0.25, True);
    Exit;
  end;

  if (Button = mbLeft) and (Btn >= 0) then
  begin
    if (Btn = 1) and FCloseable and PtInRect(FCloseBtnRect, Point(X, Y)) then
      RequestClose
    else if (Btn = 0) and FFloatable and PtInRect(FFloatBtnRect, Point(X, Y)) then
    begin
      if FIsFloating and (FSite <> nil) then
        DockBackTo(FSite, dpCenterTab)
      else
        TearOffToFloat;
    end
    else
      Invalidate;
  end
  else
    Invalidate;
end;

procedure THbDockPanel.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  if (not FDraggingHeader) and ((FHoveredBtn >= 0) or (FPressedBtn >= 0)) then
  begin
    FHoveredBtn := -1;
    FPressedBtn := -1;
    Cursor := crDefault;
    Invalidate;
  end;
end;

procedure THbDockPanel.Render;
var
  Tok: THbTokens;
  Scope: THbPaintScope;
  Scale: Single;
  Ppi: Integer;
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
    if FPressedBtn = AIdx then
      FillCol := BlendAlphaColor(Tok.SurfaceAlt, Tok.Primary, 0.25)
    else if FHoveredBtn = AIdx then
      FillCol := Tok.Soft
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
  Tok := GetTokens;
  Ppi := Max(96, GetControlPPI);
  Scale := Ppi / 96.0;
  UpdateHeaderRects;

  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := AlphaColorToColor(Tok.Surface);
  Canvas.FillRect(ClientRect);
  if FHeaderHeightPx <= 0 then
    Exit;

  Scope := THbPaintScope.BeginPaint(Canvas, ClientRect);
  try
    Brush := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tok.SurfaceAlt));
    HeaderR := MakeRect(0.0, 0.0, Single(ClientWidth), Single(FHeaderHeightPx));
    Scope.Graphics.FillRectangle(Brush, HeaderR);

    Pen := THbGdiPlusScratchpad.Pen(ColorToARGB(Tok.Border), 1.0);
    Scope.Graphics.DrawLine(Pen, 0.0, Single(FHeaderHeightPx) - 0.5,
      Single(ClientWidth), Single(FHeaderHeightPx) - 0.5);

    if FFloatable and not FFloatBtnRect.IsEmpty then
    begin
      DrawBtnBg(FFloatBtnRect, 0);
      CX := (FFloatBtnRect.Left + FFloatBtnRect.Right) * 0.5;
      CY := (FFloatBtnRect.Top + FFloatBtnRect.Bottom) * 0.5;
      Half := 4.0 * Scale;
      Pen := THbGdiPlusScratchpad.Pen(ColorToARGB(Tok.InkMuted), Max(1.2, 1.4 * Scale));
      Scope.Graphics.DrawRectangle(Pen, MakeRect(CX - Half, CY - Half, Half * 2.0, Half * 2.0));
    end;

    if FCloseable and not FCloseBtnRect.IsEmpty then
    begin
      DrawBtnBg(FCloseBtnRect, 1);
      CX := (FCloseBtnRect.Left + FCloseBtnRect.Right) * 0.5;
      CY := (FCloseBtnRect.Top + FCloseBtnRect.Bottom) * 0.5;
      Half := 4.0 * Scale;
      Pen := THbGdiPlusScratchpad.Pen(ColorToARGB(Tok.InkMuted), Max(1.2, 1.4 * Scale));
      Scope.Graphics.DrawLine(Pen, CX - Half, CY - Half, CX + Half, CY + Half);
      Scope.Graphics.DrawLine(Pen, CX + Half, CY - Half, CX - Half, CY + Half);
    end;
  finally
    Scope.EndPaint;
  end;

  LDC := Canvas.Handle;
  LPrevBk := SetBkMode(LDC, TRANSPARENT);
  try
    LFont := CreateFontW(-Max(1, Round(Tok.SizeS * Scale)), 0, 0, 0, FW_SEMIBOLD,
      0, 0, 0, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
      CLEARTYPE_QUALITY, DEFAULT_PITCH or FF_DONTCARE, PChar(Tok.FontFamily));
    LOldFont := SelectObject(LDC, LFont);
    try
      SetTextColor(LDC, ColorToRGB(AlphaColorToColor(Tok.Ink)));
      if not FFloatBtnRect.IsEmpty then
        TitleEnd := FFloatBtnRect.Left - Round(6.0 * Scale)
      else if not FCloseBtnRect.IsEmpty then
        TitleEnd := FCloseBtnRect.Left - Round(6.0 * Scale)
      else
        TitleEnd := Width - Round(8.0 * Scale);
      TitleR := Rect(Round(10.0 * Scale), 0, Max(16, TitleEnd), FHeaderHeightPx);
      DrawTextW(LDC, PChar(FTitle), Length(FTitle), TitleR,
        DT_LEFT or DT_VCENTER or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX);
    finally
      SelectObject(LDC, LOldFont);
      DeleteObject(LFont);
    end;
  finally
    SetBkMode(LDC, LPrevBk);
  end;
end;

{ THbWindowProportionHelper }

class procedure THbWindowProportionHelper.ApplyProportions(AForm: TCustomForm; const AProp: THbWindowProportion);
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

end.
