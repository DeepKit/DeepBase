{ ============================================================================
  DeepBase.VCL.HB.Drawer - Non-Modal Three-Edge Slide-Over Drawer Container

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64)
  Description: WP4 THbDrawer:
               - Slides in from Right / Left / Bottom edges inside host window
               - Optional translucent scrim (click scrim or Esc to close) or
                 scrimless side-by-side non-modal interaction
               - poCallerOwned hosting of arbitrary TFrame/TWinControl (never freed)
               - Vector header, subtitle badge, close button, 150ms Ease-Out
                 (auto-degrades to 0ms under low PerfTier / headless tests)
  ============================================================================ }

unit DeepBase.VCL.HB.Drawer;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  Winapi.Messages,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  {$ENDIF}
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.PerfTier,
  DeepBase.HB.Drawer.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls;

type
  THbDrawerContentHost = class(THbCustomControl)
  protected
    procedure Paint; override;
  end;

  THbDrawer = class(THbCustomControl)
  private
    FEdge: THbDrawerEdge;
    FSizeDip: Single;
    FHeaderHeightDip: Single;
    FMaxViewportRatio: Single;
    FShowScrim: Boolean;
    FTitle: string;
    FSubtitleBadge: string;
    FAnimDurationMs: Integer;
    FState: THbDrawerState;
    FAnimProgress: Single;
    FAnimHandle: Integer;
    FHostParent: TWinControl;
    FHostedContent: TWinControl;
    FContentHost: THbDrawerContentHost;
    FDrawerRect: TRect;
    FCloseBtnRect: TRect;
    FCloseHovered: Boolean;
    FClosePressed: Boolean;
    FOnBeforeClose: THbDrawerBeforeCloseEvent;
    FOnOpened: TNotifyEvent;
    FOnClosed: TNotifyEvent;
    procedure SetEdge(AValue: THbDrawerEdge);
    procedure SetSizeDip(AValue: Single);
    procedure SetShowScrim(AValue: Boolean);
    procedure SetTitle(const AValue: string);
    procedure SetSubtitleBadge(const AValue: string);
    function GetIsOpen: Boolean;
    procedure StopAnimation;
    procedure StartAnimation(AOpening: Boolean);
    procedure OnAnimTick(ADeltaMs: Double);
    procedure CompleteOpen;
    procedure CompleteClose;
    procedure DetachHostedContent;
    procedure UpdateLayoutGeometry;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    procedure Paint; override;
    procedure Resize; override;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure ThemeChanged; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure Open(AOwnerParent: TWinControl; AContent: TWinControl;
      const ATitle: string; const ASubtitleBadge: string = '');
    function CloseDrawer(AForce: Boolean = False): Boolean;
    procedure SyncToHostBounds;
    function HandleKeyDownForTest(AKey: Word): Boolean;

    property IsOpen: Boolean read GetIsOpen;
    property State: THbDrawerState read FState;
    property HostedContent: TWinControl read FHostedContent;
    property DrawerRect: TRect read FDrawerRect;
    property CloseButtonRect: TRect read FCloseBtnRect;
  published
    property Edge: THbDrawerEdge read FEdge write SetEdge default deRight;
    property SizeDip: Single read FSizeDip write SetSizeDip;
    property MaxViewportRatio: Single read FMaxViewportRatio write FMaxViewportRatio;
    property ShowScrim: Boolean read FShowScrim write SetShowScrim default True;
    property Title: string read FTitle write SetTitle;
    property SubtitleBadge: string read FSubtitleBadge write SetSubtitleBadge;
    property AnimDurationMs: Integer read FAnimDurationMs write FAnimDurationMs default 150;
    property TabStop default True;
    property OnBeforeClose: THbDrawerBeforeCloseEvent read FOnBeforeClose write FOnBeforeClose;
    property OnOpened: TNotifyEvent read FOnOpened write FOnOpened;
    property OnClosed: TNotifyEvent read FOnClosed write FOnClosed;
  end;

implementation

{ THbDrawerContentHost }

procedure THbDrawerContentHost.Paint;
{$IFDEF MSWINDOWS}
var
  LG: TGPGraphics;
{$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  LG := TGPGraphics.Create(Canvas.Handle);
  try
    LG.FillRectangle(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(GetTokens.Surface)),
      0.0, 0.0, Single(Width), Single(Height));
  finally
    LG.Free;
  end;
  {$ENDIF}
end;

{ THbDrawer }

constructor THbDrawer.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque, csAcceptsControls];
  DoubleBuffered := True;
  TabStop := True;
  Visible := False;
  FEdge := deRight;
  FSizeDip := THbDrawerLayoutMath.DEFAULT_SIZE_DIP;
  FHeaderHeightDip := 48.0;
  FMaxViewportRatio := THbDrawerLayoutMath.DEFAULT_MAX_VIEWPORT_RATIO;
  FShowScrim := True;
  FAnimDurationMs := THbDrawerLayoutMath.DEFAULT_ANIM_DURATION_MS;
  FState := dsClosed;
  FAnimProgress := 0.0;
  FAnimHandle := 0;

  FContentHost := THbDrawerContentHost.Create(Self);
  FContentHost.Parent := Self;
  FContentHost.Visible := True;
end;

destructor THbDrawer.Destroy;
begin
  StopAnimation;
  DetachHostedContent;
  if Assigned(FHostParent) then
  begin
    FHostParent.RemoveFreeNotification(Self);
    FHostParent := nil;
  end;
  inherited Destroy;
end;

procedure THbDrawer.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if Operation = opRemove then
  begin
    if AComponent = FHostedContent then
      FHostedContent := nil
    else if AComponent = FHostParent then
      FHostParent := nil;
  end;
end;

function THbDrawer.GetIsOpen: Boolean;
begin
  Result := FState in [dsOpening, dsOpen];
end;

procedure THbDrawer.SetEdge(AValue: THbDrawerEdge);
begin
  if FEdge = AValue then Exit;
  FEdge := AValue;
  SyncToHostBounds;
end;

procedure THbDrawer.SetSizeDip(AValue: Single);
begin
  FSizeDip := Max(120.0, AValue);
  SyncToHostBounds;
end;

procedure THbDrawer.SetShowScrim(AValue: Boolean);
begin
  if FShowScrim = AValue then Exit;
  FShowScrim := AValue;
  SyncToHostBounds;
end;

procedure THbDrawer.SetTitle(const AValue: string);
begin
  if FTitle <> AValue then begin FTitle := AValue; Invalidate; end;
end;

procedure THbDrawer.SetSubtitleBadge(const AValue: string);
begin
  if FSubtitleBadge <> AValue then begin FSubtitleBadge := AValue; Invalidate; end;
end;

procedure THbDrawer.StopAnimation;
begin
  if FAnimHandle <> 0 then
  begin
    THbAnimationScheduler.Instance.Unsubscribe(FAnimHandle);
    FAnimHandle := 0;
  end;
end;

procedure THbDrawer.DetachHostedContent;
begin
  if Assigned(FHostedContent) then
  begin
    FHostedContent.RemoveFreeNotification(Self);
    // poCallerOwned invariant: hide and detach, NEVER free caller-owned TFrame/TWinControl.
    FHostedContent.Visible := False;
    if FHostedContent.Parent = FContentHost then
      FHostedContent.Parent := nil;
    FHostedContent := nil;
  end;
end;

procedure THbDrawer.Open(AOwnerParent: TWinControl; AContent: TWinControl;
  const ATitle, ASubtitleBadge: string);
begin
  if AOwnerParent = nil then
    raise EHbDrawerException.Create('THbDrawer.Open 需要有效的宿主父控件 AOwnerParent');

  StopAnimation;
  if Assigned(FHostedContent) and (FHostedContent <> AContent) then
    DetachHostedContent;

  if FHostParent <> AOwnerParent then
  begin
    if Assigned(FHostParent) then
      FHostParent.RemoveFreeNotification(Self);
    FHostParent := AOwnerParent;
    FHostParent.FreeNotification(Self);
  end;

  Parent := AOwnerParent;
  FTitle := ATitle;
  FSubtitleBadge := ASubtitleBadge;
  FHostedContent := AContent;
  if Assigned(FHostedContent) then
  begin
    FHostedContent.FreeNotification(Self);
    FHostedContent.Parent := FContentHost;
    FHostedContent.Align := alClient;
    FHostedContent.Visible := True;
  end;

  Visible := True;
  BringToFront;
  StartAnimation(True);
  if CanFocus and Showing then
    SetFocus;
end;

function THbDrawer.CloseDrawer(AForce: Boolean): Boolean;
var
  LCanClose: Boolean;
begin
  if FState = dsClosed then
    Exit(True);
  if not AForce then
  begin
    LCanClose := True;
    if Assigned(FOnBeforeClose) then
      FOnBeforeClose(Self, LCanClose);
    if not LCanClose then
      Exit(False);
  end;
  StartAnimation(False);
  Result := True;
end;

procedure THbDrawer.StartAnimation(AOpening: Boolean);
begin
  StopAnimation;
  if AOpening then
    FState := dsOpening
  else
    FState := dsClosing;

  // Instant transition when low PerfTier, AnimDurationMs <= 0, or headless/non-showing test.
  if (not THbPerfTier.CanAnimate) or (FAnimDurationMs <= 0) or (not Showing) then
  begin
    if AOpening then
    begin
      FAnimProgress := 1.0;
      CompleteOpen;
    end
    else
    begin
      FAnimProgress := 0.0;
      CompleteClose;
    end;
    Exit;
  end;

  if AOpening then FAnimProgress := 0.0 else FAnimProgress := 1.0;
  SyncToHostBounds;
  FAnimHandle := THbAnimationScheduler.Instance.Subscribe(OnAnimTick, 16.0);
end;

procedure THbDrawer.OnAnimTick(ADeltaMs: Double);
var
  LStep: Single;
begin
  LStep := Single(ADeltaMs) / Max(1.0, Single(FAnimDurationMs));
  if FState = dsOpening then
  begin
    FAnimProgress := Min(1.0, FAnimProgress + LStep);
    SyncToHostBounds;
    if FAnimProgress >= 1.0 then
      CompleteOpen;
  end
  else if FState = dsClosing then
  begin
    FAnimProgress := Max(0.0, FAnimProgress - LStep);
    SyncToHostBounds;
    if FAnimProgress <= 0.0 then
      CompleteClose;
  end
  else
    StopAnimation;
end;

procedure THbDrawer.CompleteOpen;
begin
  StopAnimation;
  FAnimProgress := 1.0;
  FState := dsOpen;
  SyncToHostBounds;
  if Assigned(FOnOpened) and (not (csDestroying in ComponentState)) then
    FOnOpened(Self);
end;

procedure THbDrawer.CompleteClose;
begin
  StopAnimation;
  FAnimProgress := 0.0;
  FState := dsClosed;
  DetachHostedContent;
  Visible := False;
  if Assigned(FOnClosed) and (not (csDestroying in ComponentState)) then
    FOnClosed(Self);
end;

procedure THbDrawer.UpdateLayoutGeometry;
var
  LHostRect, LFullDrawerRect: TRect;
  LPPI, LHdrH, LBtnSz, LPad: Integer;
begin
  if FHostParent = nil then Exit;
  LPPI := Max(96, GetControlPPI);
  LHostRect := Rect(0, 0, FHostParent.ClientWidth, FHostParent.ClientHeight);
  LFullDrawerRect := THbDrawerLayoutMath.ComputeDrawerRect(
    FEdge, FSizeDip, LHostRect, LPPI, FAnimProgress, FMaxViewportRatio);

  if FShowScrim then
  begin
    Align := alNone;
    BoundsRect := LHostRect;
    FDrawerRect := LFullDrawerRect;
  end
  else
  begin
    Align := alNone;
    BoundsRect := LFullDrawerRect;
    FDrawerRect := Rect(0, 0, LFullDrawerRect.Width, LFullDrawerRect.Height);
  end;

  LHdrH := Max(36, THbDrawerLayoutMath.ScaleDipToPx(FHeaderHeightDip, LPPI));
  LPad := Max(8, THbDrawerLayoutMath.ScaleDipToPx(12.0, LPPI));
  LBtnSz := Max(24, THbDrawerLayoutMath.ScaleDipToPx(28.0, LPPI));
  FCloseBtnRect := Rect(
    FDrawerRect.Right - LPad - LBtnSz,
    FDrawerRect.Top + (LHdrH - LBtnSz) div 2,
    FDrawerRect.Right - LPad,
    FDrawerRect.Top + (LHdrH + LBtnSz) div 2);

  if Assigned(FContentHost) then
    FContentHost.BoundsRect := Rect(
      FDrawerRect.Left + 1,
      FDrawerRect.Top + LHdrH + 1,
      Max(FDrawerRect.Left + 2, FDrawerRect.Right - 1),
      Max(FDrawerRect.Top + LHdrH + 2, FDrawerRect.Bottom - 1));
end;

procedure THbDrawer.SyncToHostBounds;
begin
  if (FState = dsClosed) or (FHostParent = nil) then Exit;
  UpdateLayoutGeometry;
  Invalidate;
end;

procedure THbDrawer.Resize;
begin
  inherited Resize;
  if FState <> dsClosed then
    UpdateLayoutGeometry;
end;

procedure THbDrawer.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited ChangeScale(M, D, isDpiChange);
  if isDpiChange then
    UpdateDpiMetrics(GetControlPPI);
end;

procedure THbDrawer.UpdateDpiMetrics(ANewPPI: Integer);
begin
  inherited UpdateDpiMetrics(ANewPPI);
  SyncToHostBounds;
end;

procedure THbDrawer.ThemeChanged;
begin
  inherited ThemeChanged;
  if Assigned(FContentHost) then FContentHost.Invalidate;
  Invalidate;
end;

procedure THbDrawer.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  LHitClose: Boolean;
begin
  inherited MouseMove(Shift, X, Y);
  LHitClose := PtInRect(FCloseBtnRect, Point(X, Y));
  if LHitClose then Cursor := crHandPoint else Cursor := crDefault;
  if LHitClose <> FCloseHovered then
  begin
    FCloseHovered := LHitClose;
    Invalidate;
  end;
end;

procedure THbDrawer.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  if FCloseHovered then
  begin
    FCloseHovered := False;
    Cursor := crDefault;
    Invalidate;
  end;
end;

procedure THbDrawer.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Pt: TPoint;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button <> mbLeft then Exit;
  Pt := Point(X, Y);
  if PtInRect(FCloseBtnRect, Pt) then
  begin
    FClosePressed := True;
    Invalidate;
  end
  else if FShowScrim and (not PtInRect(FDrawerRect, Pt)) then
    CloseDrawer(False);
end;

procedure THbDrawer.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseUp(Button, Shift, X, Y);
  if (Button = mbLeft) and FClosePressed then
  begin
    FClosePressed := False;
    if PtInRect(FCloseBtnRect, Point(X, Y)) then
      CloseDrawer(False)
    else
      Invalidate;
  end;
end;

function THbDrawer.HandleKeyDownForTest(AKey: Word): Boolean;
begin
  Result := False;
  if (AKey = VK_ESCAPE) and IsOpen then
  begin
    CloseDrawer(False);
    Result := True;
  end;
end;

procedure THbDrawer.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  if HandleKeyDownForTest(Key) then
    Key := 0;
end;

procedure THbDrawer.Paint;
{$IFDEF MSWINDOWS}
var
  LG: TGPGraphics;
  LTokens: THbTokens;
  LIsDark: Boolean;
  LHdrH, LPillW: Single;
  LPanelR, LHdrR, LTitleR, LPillR, LBtnR: TGPRectF;
  LPath: TGPGraphicsPath;
  LTitleFont, LPillFont: TGPFont;
  LCx, LCy, LArm: Single;
{$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  LTokens := GetTokens;
  LIsDark := RelativeLuminance(LTokens.Surface) < 0.25;
  LG := TGPGraphics.Create(Canvas.Handle);
  try
    LG.SetSmoothingMode(SmoothingModeAntiAlias);
    LG.SetPixelOffsetMode(PixelOffsetModeHighQuality);
    LG.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);

    if FShowScrim then
      LG.FillRectangle(THbGdiPlusScratchpad.SolidBrush(
        HbColorToARGB($FF000000, Byte(Round(72 * FAnimProgress)))),
        0.0, 0.0, Single(Width), Single(Height));

    LPanelR := MakeRect(Single(FDrawerRect.Left) + 0.5, Single(FDrawerRect.Top) + 0.5,
      Max(10.0, Single(FDrawerRect.Width) - 1.0), Max(10.0, Single(FDrawerRect.Height) - 1.0));
    DrawWebRoundedSurface(LG, LPanelR, ScaleDIP(8.0), LTokens.Surface, LTokens.Border, 2, LIsDark);

    LHdrH := ScaleDIP(FHeaderHeightDip);
    LHdrR := MakeRect(LPanelR.X, LPanelR.Y, LPanelR.Width, LHdrH);
    LG.DrawLine(THbGdiPlusScratchpad.Pen(HbColorToARGB(LTokens.Border, 160), 1.0),
      LHdrR.X, LHdrR.Y + LHdrR.Height, LHdrR.X + LHdrR.Width, LHdrR.Y + LHdrR.Height);

    LTitleFont := GetCachedFont(LTokens.FontFamily, ScaleDIP(LTokens.SizeM), FontStyleBold);
    LPillW := 0.0;
    if FSubtitleBadge <> '' then
      LPillW := Max(ScaleDIP(56.0), ScaleDIP(Length(FSubtitleBadge) * 8.0 + 20.0));

    LTitleR := MakeRect(LHdrR.X + ScaleDIP(16.0), LHdrR.Y,
      Max(40.0, Single(FCloseBtnRect.Left) - LHdrR.X - ScaleDIP(24.0) - LPillW), LHdrR.Height);
    LG.DrawString(FTitle, Length(FTitle), LTitleFont, LTitleR,
      THbGdiPlusScratchpad.StringFormatNear, THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Ink)));

    if FSubtitleBadge <> '' then
    begin
      LPillR := MakeRect(Single(FCloseBtnRect.Left) - LPillW - ScaleDIP(8.0),
        LHdrR.Y + (LHdrR.Height - ScaleDIP(22.0)) * 0.5, LPillW, ScaleDIP(22.0));
      LPath := HbCreateRoundRectPath(LPillR, LPillR.Height * 0.5);
      try
        LG.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Primary, 30)), LPath);
        LG.DrawPath(THbGdiPlusScratchpad.Pen(HbColorToARGB(LTokens.Primary, 110), 1.0), LPath);
      finally LPath.Free; end;
      LPillFont := GetCachedFont(LTokens.FontFamily, ScaleDIP(LTokens.SizeXS), FontStyleBold);
      LG.DrawString(FSubtitleBadge, Length(FSubtitleBadge), LPillFont, LPillR,
        THbGdiPlusScratchpad.StringFormatCenter, THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Primary)));
    end;

    // Close button
    LBtnR := MakeRect(Single(FCloseBtnRect.Left) + 0.5, Single(FCloseBtnRect.Top) + 0.5,
      Single(FCloseBtnRect.Width) - 1.0, Single(FCloseBtnRect.Height) - 1.0);
    if FCloseHovered or FClosePressed then
    begin
      LPath := HbCreateRoundRectPath(LBtnR, ScaleDIP(6.0));
      try
        if FClosePressed then
          LG.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Sunken)), LPath)
        else
          LG.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Soft)), LPath);
      finally LPath.Free; end;
    end;
    LCx := LBtnR.X + LBtnR.Width * 0.5;
    LCy := LBtnR.Y + LBtnR.Height * 0.5;
    LArm := ScaleDIP(4.5);
    LG.DrawLine(THbGdiPlusScratchpad.Pen(HbColorToARGB(LTokens.Ink), Max(1.3, ScaleDIP(1.5))),
      LCx - LArm, LCy - LArm, LCx + LArm, LCy + LArm);
    LG.DrawLine(THbGdiPlusScratchpad.Pen(HbColorToARGB(LTokens.Ink), Max(1.3, ScaleDIP(1.5))),
      LCx - LArm, LCy + LArm, LCx + LArm, LCy - LArm);
  finally
    LG.Free;
  end;
  {$ENDIF}
end;

end.
