{ ============================================================================
  DeepBase.VCL.HB.Dock - Modern Docking, Float Island & Multi-Monitor Proportions for VCL

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: THbDockSite, THbDockPanel, THbFloatIsland, and
               THbWindowProportionHelper for multi-monitor native excellence.
  ============================================================================ }

unit DeepBase.VCL.HB.Dock;

interface

uses
  Winapi.Windows,
  Winapi.Messages,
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
  DeepBase.VCL.HB.Theme;

type
  THbDockPanel = class;

  /// <summary>
  /// THbDockSite: Container supporting dockable panels.
  /// </summary>
  THbDockSite = class(TCustomControl)
  private
    FPanels: TList<THbDockPanel>;
    FActiveGuideZone: THbDockGuideZone;
  protected
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure DockPanel(APanel: THbDockPanel; APosition: THbDockPosition);
    procedure UndockPanel(APanel: THbDockPanel);

    property Panels: TList<THbDockPanel> read FPanels;
    property ActiveGuideZone: THbDockGuideZone read FActiveGuideZone write FActiveGuideZone;
  published
    property Align;
    property Anchors;
  end;

  /// <summary>
  /// THbDockPanel: Individual dockable/floatable panel.
  /// </summary>
  THbDockPanel = class(TCustomControl)
  private
    FTitle: string;
    FPosition: THbDockPosition;
    FIsFloating: Boolean;
    FFloatForm: TCustomForm;
    procedure SetTitle(const Value: string);
  protected
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure TearOffToFloat;
    procedure DockBackTo(ASite: THbDockSite; APosition: THbDockPosition);

    property IsFloating: Boolean read FIsFloating;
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

{ THbDockSite }

constructor THbDockSite.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 600;
  Height := 400;
  FPanels := TList<THbDockPanel>.Create;
  FActiveGuideZone := dgzNone;
  DoubleBuffered := True;
end;

destructor THbDockSite.Destroy;
begin
  FPanels.Free;
  inherited;
end;

procedure THbDockSite.DockPanel(APanel: THbDockPanel; APosition: THbDockPosition);
begin
  if not FPanels.Contains(APanel) then
    FPanels.Add(APanel);

  APanel.Parent := Self;
  APanel.Position := APosition;
  case APosition of
    dpLeft:   APanel.Align := alLeft;
    dpRight:  APanel.Align := alRight;
    dpTop:    APanel.Align := alTop;
    dpBottom: APanel.Align := alBottom;
    dpCenterTab: APanel.Align := alClient;
  end;
  Invalidate;
end;

procedure THbDockSite.UndockPanel(APanel: THbDockPanel);
begin
  FPanels.Remove(APanel);
  APanel.Parent := nil;
  Invalidate;
end;

procedure THbDockSite.Paint;
var
  Tokens: THbTokens;
begin
  Tokens := THbTheme.Tokens;
  Canvas.Brush.Color := TColor(Tokens.Surface and $00FFFFFF);
  Canvas.FillRect(ClientRect);
end;

{ THbDockPanel }

constructor THbDockPanel.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 200;
  Height := 200;
  FTitle := 'Dock Panel';
  FPosition := dpCenterTab;
  FIsFloating := False;
  FFloatForm := nil;
  DoubleBuffered := True;
end;

destructor THbDockPanel.Destroy;
begin
  if Assigned(FFloatForm) then
    FFloatForm.Free;
  inherited;
end;

procedure THbDockPanel.SetTitle(const Value: string);
begin
  if FTitle <> Value then
  begin
    FTitle := Value;
    Invalidate;
  end;
end;

procedure THbDockPanel.TearOffToFloat;
begin
  if not FIsFloating then
  begin
    FIsFloating := True;
    if not Assigned(FFloatForm) then
    begin
      FFloatForm := TCustomForm.CreateNew(nil);
      FFloatForm.Caption := FTitle;
      FFloatForm.SetBounds(200, 200, Width, Height);
    end;
    Parent := FFloatForm;
    Align := alClient;
    FFloatForm.Show;
  end;
end;

procedure THbDockPanel.DockBackTo(ASite: THbDockSite; APosition: THbDockPosition);
begin
  if FIsFloating then
  begin
    FIsFloating := False;
    if Assigned(FFloatForm) then
    begin
      FFloatForm.Hide;
      FreeAndNil(FFloatForm);
    end;
  end;
  if Assigned(ASite) then
    ASite.DockPanel(Self, APosition);
end;

procedure THbDockPanel.Paint;
var
  Tokens: THbTokens;
begin
  Tokens := THbTheme.Tokens;
  Canvas.Brush.Color := TColor(Tokens.SurfaceAlt and $00FFFFFF);
  Canvas.FillRect(ClientRect);
  Canvas.Font.Color := TColor(Tokens.Ink and $00FFFFFF);
  Canvas.TextOut(8, 6, FTitle);
end;

{ THbWindowProportionHelper }

class procedure THbWindowProportionHelper.ApplyProportions(AForm: TCustomForm; const AProp: THbWindowProportion);
var
  Mon: TMonitor;
  WorkW, WorkH, TargetW, TargetH: Integer;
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
  if (AForm = nil) then
    Exit(False);
  Mons := GetAllMonitorWorkareas;
  if Length(Mons) = 0 then
    Exit(False);
  if AForm.HandleAllocated and GetWindowRect(AForm.Handle, CurRect) then
  begin
    // Use actual OS bounds when HWND exists
  end
  else
    CurRect := AForm.BoundsRect;

  if THbMonitorGuardMath.IsTitleBarSufficientlyVisible(CurRect, Mons, AMinVisibleTitlePx) then
  begin
    // Also enforce <= 92% workarea ratio on nearest monitor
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
