{ ============================================================================
  DeepBase.VCL.HB.Menu - Theme-Aware Vector MenuBar & Multi-Level PopupMenu

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64)
  Description: WP6 THbMenuBar & THbPopupMenu:
               - Pure GDI+ subpixel rendering consuming THbTheme.Tokens (zero native TMainMenu)
               - Single command source (THbCommandRouter SSOT) + OnClick callbacks
               - Multi-level hover submenus with multi-monitor flip math
               - Alt+mnemonic, arrow navigation, Esc close, monospaced shortcuts,
                 check/radio indicators, 40% disabled alpha, 2px focus ring
  ============================================================================ }

unit DeepBase.VCL.HB.Menu;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.Generics.Collections,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  Winapi.Messages,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  {$ENDIF}
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  Vcl.ExtCtrls,
  DeepBase.HB.Core,
  DeepBase.HB.PerfTier,
  DeepBase.HB.Command.Router,
  DeepBase.HB.Menu.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls;

type
  THbPopupMenu = class;
  THbPopupMenuForm = class;

  /// <summary>
  /// Tool-window popup surface rendering one level of a THbPopupMenu.
  /// </summary>
  THbPopupMenuForm = class(TCustomForm)
  private
    FOwnerMenu: THbPopupMenu;
    FItems: TObjectList<THbMenuItem>;
    FItemRects: TList<TRect>;
    FHoverIndex: Integer;
    FChildForm: THbPopupMenuForm;
    FParentForm: THbPopupMenuForm;
    FSubMenuTimer: TTimer;
    FPendingSubIndex: Integer;
    FIsClosing: Boolean;
    FRadiusDip: Single;
    FItemHeightDip: Single;
    FSepHeightDip: Single;
    FPadDip: Single;
    function CurrentFormPPI: Integer;
    function ScaleDIP(ADip: Single): Single;
    procedure ComputeMetrics(out AWidthPx, AHeightPx: Integer);
    function HitTestItem(X, Y: Integer): Integer;
    procedure OnSubMenuTimerTick(Sender: TObject);
    procedure OpenSubMenuForIndex(AIndex: Integer);
    procedure CloseChildSubMenu;
    procedure ActivateIndex(AIndex: Integer);
    procedure MoveSelection(ADelta: Integer);
    procedure WMMouseActivate(var Msg: TWMMouseActivate); message WM_MOUSEACTIVATE;
    procedure WMActivate(var Msg: TWMActivate); message WM_ACTIVATE;
    procedure WMActivateApp(var Msg: TWMActivateApp); message WM_ACTIVATEAPP;
    procedure WMEraseBkgnd(var Msg: TWMEraseBkgnd); message WM_ERASEBKGND;
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure Paint; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
  public
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    destructor Destroy; override;
    procedure PopupItemsAt(AOwnerMenu: THbPopupMenu; AItems: TObjectList<THbMenuItem>;
      const AAnchorPt: TPoint; const ASubMenuParentRect: TRect; AIsSubMenu: Boolean);
    procedure ClosePopupChain;
    function IsHwndInChain(AWnd: HWND): Boolean;
  end;

  /// <summary>
  /// Standalone vector popup menu for context menus, overflow menus, and menu bar dropdowns.
  /// </summary>
  THbPopupMenu = class(TComponent)
  private
    FItems: TObjectList<THbMenuItem>;
    FCommandRouter: THbCommandRouter;
    FActiveScopeId: string;
    FRootForm: THbPopupMenuForm;
    FOnItemExecute: THbMenuItemEvent;
    FOnPopupClosed: TNotifyEvent;
    function GetIsOpen: Boolean;
    procedure NotifyClosed;
    procedure NotifyExecuted(AItem: THbMenuItem);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    function AddItem(const AId, ACaption: string; const ACommandId: string = '';
      AOnClick: TNotifyEvent = nil; const AShortcut: string = ''): THbMenuItem;
    function AddCheckItem(const AId, ACaption: string; AChecked: Boolean = False;
      AOnClick: TNotifyEvent = nil): THbMenuItem;
    function AddRadioItem(const AId, ACaption: string; AGroupIndex: Integer;
      AChecked: Boolean = False; AOnClick: TNotifyEvent = nil): THbMenuItem;
    function AddSubMenu(const AId, ACaption: string): THbMenuItem;
    function AddSeparator: THbMenuItem;
    procedure Clear;
    procedure SyncWithRouter;
    procedure Popup(X, Y: Integer);
    procedure CloseMenu;
    function ComputeRectForWorkarea(const AAnchorPt: TPoint; const AWorkarea: TRect;
      ADPI: Integer): TRect; overload;
    function ComputeRectForWorkarea(const AAnchorPt: TPoint; const AWorkarea: TRect;
      ADPI: Integer; AIsSubMenu: Boolean; const AParentRect: TRect): TRect; overload;

    property Items: TObjectList<THbMenuItem> read FItems;
    property CommandRouter: THbCommandRouter read FCommandRouter write FCommandRouter;
    property ActiveScopeId: string read FActiveScopeId write FActiveScopeId;
    property IsOpen: Boolean read GetIsOpen;
  published
    property OnItemExecute: THbMenuItemEvent read FOnItemExecute write FOnItemExecute;
    property OnPopupClosed: TNotifyEvent read FOnPopupClosed write FOnPopupClosed;
  end;

  /// <summary>
  /// Fixed 28 DIP theme-aware vector menu bar replacing native Win32 TMainMenu.
  /// </summary>
  THbMenuBar = class(THbCustomControl)
  private
    FTopMenus: TObjectList<THbMenuItem>;
    FMenuRects: TList<TRect>;
    FCommandRouter: THbCommandRouter;
    FActiveScopeId: string;
    FActiveMenuIndex: Integer;
    FHoveredMenuIndex: Integer;
    FBarHeightDip: Single;
    FDropdownPopup: THbPopupMenu;
    FOnMenuExecuted: THbMenuItemEvent;
    function GetIsMenuOpen: Boolean;
    procedure RebuildMenuRects;
    function HitTestTopMenu(X, Y: Integer): Integer;
    procedure OpenTopMenu(AIndex: Integer; AShowPopup: Boolean = True);
    procedure HandleDropdownClosed(Sender: TObject);
    procedure HandleDropdownExecuted(Sender: TObject; AItem: THbMenuItem);
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure ThemeChanged; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    function AddTopMenu(const AId, ACaption: string): THbMenuItem;
    procedure ClearMenus;
    procedure SyncWithRouter;
    procedure CloseActiveMenu;
    function HandleAltMnemonic(AKeyChar: Char; AShowPopup: Boolean = False): Boolean;
    function HandleNavigationKey(AKey: Word; AShowPopup: Boolean = False): Boolean;
    function GetTopMenuRect(AIndex: Integer): TRect;

    property TopMenus: TObjectList<THbMenuItem> read FTopMenus;
    property CommandRouter: THbCommandRouter read FCommandRouter write FCommandRouter;
    property ActiveScopeId: string read FActiveScopeId write FActiveScopeId;
    property ActiveMenuIndex: Integer read FActiveMenuIndex;
    property HoveredMenuIndex: Integer read FHoveredMenuIndex;
    property IsMenuOpen: Boolean read GetIsMenuOpen;
    property BarHeightDip: Single read FBarHeightDip;
  published
    property Align;
    property Anchors;
    property Enabled;
    property Visible;
    property TabStop default True;
    property OnMenuExecuted: THbMenuItemEvent read FOnMenuExecuted write FOnMenuExecuted;
  end;

implementation

{ THbPopupMenuForm }

constructor THbPopupMenuForm.CreateNew(AOwner: TComponent; Dummy: Integer);
begin
  inherited CreateNew(AOwner, Dummy);
  BorderStyle := bsNone;
  FormStyle := fsStayOnTop;
  DoubleBuffered := True;
  KeyPreview := True;
  FHoverIndex := -1;
  FPendingSubIndex := -1;
  FRadiusDip := 10.0;
  FItemHeightDip := 30.0;
  FSepHeightDip := 9.0;
  FPadDip := 6.0;
  FItemRects := TList<TRect>.Create;
  FSubMenuTimer := TTimer.Create(Self);
  FSubMenuTimer.Enabled := False;
  FSubMenuTimer.Interval := 160;
  FSubMenuTimer.OnTimer := OnSubMenuTimerTick;
end;

destructor THbPopupMenuForm.Destroy;
begin
  FSubMenuTimer.Enabled := False;
  CloseChildSubMenu;
  FreeAndNil(FItemRects);
  inherited Destroy;
end;

procedure THbPopupMenuForm.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  {$IFDEF MSWINDOWS}
  Params.Style := NativeInt(WS_POPUP) or WS_CLIPSIBLINGS or WS_CLIPCHILDREN;
  Params.ExStyle := Params.ExStyle or WS_EX_TOOLWINDOW or WS_EX_TOPMOST;
  {$ENDIF}
end;

function THbPopupMenuForm.CurrentFormPPI: Integer; begin Result := Max(96, CurrentPPI); end;
function THbPopupMenuForm.ScaleDIP(ADip: Single): Single; begin Result := ADip * (CurrentFormPPI / 96.0); end;
procedure THbPopupMenuForm.WMMouseActivate(var Msg: TWMMouseActivate); begin Msg.Result := MA_NOACTIVATE; end;
procedure THbPopupMenuForm.WMEraseBkgnd(var Msg: TWMEraseBkgnd); begin Msg.Result := 1; end;
function THbPopupMenu.GetIsOpen: Boolean; begin Result := Assigned(FRootForm) and FRootForm.Visible; end;
procedure THbPopupMenu.NotifyClosed; begin if Assigned(FOnPopupClosed) and (not (csDestroying in ComponentState)) then FOnPopupClosed(Self); end;
procedure THbPopupMenu.NotifyExecuted(AItem: THbMenuItem); begin if Assigned(FOnItemExecute) and (not (csDestroying in ComponentState)) then FOnItemExecute(Self, AItem); end;
function THbPopupMenu.AddSubMenu(const AId, ACaption: string): THbMenuItem; begin Result := THbMenuItem.Create(AId, ACaption, mikSubMenu); FItems.Add(Result); end;
function THbPopupMenu.AddSeparator: THbMenuItem; begin Result := THbMenuItem.Create('', '', mikSeparator); Result.Enabled := False; FItems.Add(Result); end;
procedure THbPopupMenu.Clear; begin CloseMenu; FItems.Clear; end;
procedure THbMenuBar.HandleDropdownClosed(Sender: TObject); begin FActiveMenuIndex := -1; Invalidate; end;
procedure THbMenuBar.HandleDropdownExecuted(Sender: TObject; AItem: THbMenuItem); begin if Assigned(FOnMenuExecuted) then FOnMenuExecuted(Self, AItem); end;
procedure THbMenuBar.Resize; begin inherited Resize; RebuildMenuRects; end;
procedure THbMenuBar.ChangeScale(M, D: Integer; isDpiChange: Boolean); begin inherited ChangeScale(M, D, isDpiChange); if isDpiChange then UpdateDpiMetrics(GetControlPPI); end;
procedure THbMenuBar.ThemeChanged; begin inherited ThemeChanged; RebuildMenuRects; Invalidate; end;

procedure THbPopupMenuForm.ComputeMetrics(out AWidthPx, AHeightPx: Integer);
var
  LItem: THbMenuItem;
  LPad, LItemH, LSepH, LY, LMaxTextW, LMaxShortW, LW: Integer;
  LTokens: THbTokens;
  LCapW, LShW: Integer;
begin
  FItemRects.Clear;
  LPad := Round(ScaleDIP(FPadDip));
  LItemH := Max(22, Round(ScaleDIP(FItemHeightDip)));
  LSepH := Max(7, Round(ScaleDIP(FSepHeightDip)));
  LTokens := THbTheme.Tokens;
  LMaxTextW := Round(ScaleDIP(110.0));
  LMaxShortW := 0;
  LY := LPad;

  if Assigned(FItems) then
  begin
    for LItem in FItems do
    begin
      if not LItem.Visible then
      begin
        FItemRects.Add(TRect.Empty);
        Continue;
      end;
      if LItem.Kind = mikSeparator then
      begin
        FItemRects.Add(Rect(LPad, LY, LPad + 100, LY + LSepH));
        Inc(LY, LSepH);
      end
      else
      begin
        LCapW := Round(Length(LItem.DisplayCaption) * ScaleDIP(LTokens.SizeS * 0.82)) + Round(ScaleDIP(24.0));
        if LCapW > LMaxTextW then LMaxTextW := LCapW;
        if LItem.ShortcutText <> '' then
        begin
          LShW := Round(Length(LItem.ShortcutText) * ScaleDIP(LTokens.SizeXS * 0.72)) + Round(ScaleDIP(18.0));
          if LShW > LMaxShortW then LMaxShortW := LShW;
        end;
        FItemRects.Add(Rect(LPad, LY, LPad + 100, LY + LItemH));
        Inc(LY, LItemH);
      end;
    end;
  end;

  LW := LPad * 2 + Round(ScaleDIP(34.0)) + LMaxTextW + LMaxShortW + Round(ScaleDIP(24.0));
  LW := EnsureRange(LW, Round(ScaleDIP(180.0)), Round(ScaleDIP(380.0)));
  for var I := 0 to FItemRects.Count - 1 do
    if not FItemRects[I].IsEmpty then
      FItemRects[I] := Rect(LPad, FItemRects[I].Top, LW - LPad, FItemRects[I].Bottom);

  AWidthPx := LW;
  AHeightPx := Max(Round(ScaleDIP(40.0)), LY + LPad);
end;

procedure THbPopupMenuForm.PopupItemsAt(AOwnerMenu: THbPopupMenu; AItems: TObjectList<THbMenuItem>;
  const AAnchorPt: TPoint; const ASubMenuParentRect: TRect; AIsSubMenu: Boolean);
var
  LW, LH: Integer;
  LMon: TMonitor;
  LWork, LPopupR: TRect;
begin
  FOwnerMenu := AOwnerMenu;
  FItems := AItems;
  FHoverIndex := -1;
  CloseChildSubMenu;
  ComputeMetrics(LW, LH);

  LMon := Screen.MonitorFromPoint(AAnchorPt);
  if Assigned(LMon) then
    LWork := LMon.WorkareaRect
  else
    LWork := Rect(0, 0, 1920, 1080);

  LPopupR := THbMenuPopupPlacementMath.ComputePopupRect(
    AAnchorPt, LW, LH, LWork, CurrentFormPPI, ASubMenuParentRect, AIsSubMenu);
  SetBounds(LPopupR.Left, LPopupR.Top, LPopupR.Width, LPopupR.Height);
  {$IFDEF MSWINDOWS}
  HandleNeeded;
  HbTrySetDwmRoundedCorners(Handle);
  ShowWindow(Handle, SW_SHOWNOACTIVATE);
  {$ENDIF}
  Visible := True;
  Invalidate;
end;

function THbPopupMenuForm.IsHwndInChain(AWnd: HWND): Boolean;
begin
  if AWnd = 0 then Exit(False);
  if HandleAllocated and (Handle = AWnd) then Exit(True);
  if Assigned(FChildForm) and FChildForm.IsHwndInChain(AWnd) then Exit(True);
  Result := False;
end;

procedure THbPopupMenuForm.CloseChildSubMenu;
begin
  FSubMenuTimer.Enabled := False;
  FPendingSubIndex := -1;
  if Assigned(FChildForm) then
  begin
    FChildForm.ClosePopupChain;
    FreeAndNil(FChildForm);
  end;
end;

procedure THbPopupMenuForm.ClosePopupChain;
begin
  if FIsClosing then Exit;
  FIsClosing := True;
  try
    CloseChildSubMenu;
    Hide;
  finally
    FIsClosing := False;
  end;
end;

function THbPopupMenuForm.HitTestItem(X, Y: Integer): Integer;
var
  I: Integer;
  Pt: TPoint;
begin
  Result := -1;
  Pt := Point(X, Y);
  for I := 0 to FItemRects.Count - 1 do
    if (not FItemRects[I].IsEmpty) and PtInRect(FItemRects[I], Pt) then
      Exit(I);
end;

procedure THbPopupMenuForm.OpenSubMenuForIndex(AIndex: Integer);
var
  LItem: THbMenuItem;
  LR, LScreenR: TRect;
  LPtTL, LPtBR: TPoint;
begin
  CloseChildSubMenu;
  if (FItems = nil) or (AIndex < 0) or (AIndex >= FItems.Count) then Exit;
  LItem := FItems[AIndex];
  if (not LItem.Enabled) or (not LItem.HasChildren) then Exit;
  LR := FItemRects[AIndex];
  LPtTL := ClientToScreen(Point(LR.Left, LR.Top));
  LPtBR := ClientToScreen(Point(LR.Right, LR.Bottom));
  LScreenR := Rect(LPtTL.X, LPtTL.Y, LPtBR.X, LPtBR.Y);

  FChildForm := THbPopupMenuForm.CreateNew(nil);
  FChildForm.FParentForm := Self;
  FChildForm.PopupItemsAt(FOwnerMenu, LItem.Children, Point(LScreenR.Right, LScreenR.Top), LScreenR, True);
end;

procedure THbPopupMenuForm.OnSubMenuTimerTick(Sender: TObject);
begin
  FSubMenuTimer.Enabled := False;
  if FPendingSubIndex >= 0 then
    OpenSubMenuForIndex(FPendingSubIndex);
end;

procedure THbPopupMenuForm.ActivateIndex(AIndex: Integer);
var
  LItem: THbMenuItem;
  LOwner: THbPopupMenu;
begin
  if (FItems = nil) or (AIndex < 0) or (AIndex >= FItems.Count) then Exit;
  LItem := FItems[AIndex];
  if (not LItem.Visible) or (not LItem.Enabled) or (LItem.Kind = mikSeparator) then Exit;
  if LItem.HasChildren then
  begin
    OpenSubMenuForIndex(AIndex);
    Exit;
  end;
  LOwner := FOwnerMenu;
  if Assigned(LOwner) then
  begin
    LOwner.CloseMenu;
    if LItem.Execute(LOwner, LOwner.CommandRouter, LOwner.ActiveScopeId) then
      LOwner.NotifyExecuted(LItem);
  end;
end;

procedure THbPopupMenuForm.MoveSelection(ADelta: Integer);
var
  I, LCount, LIdx: Integer;
begin
  if (FItems = nil) or (FItems.Count = 0) then Exit;
  LCount := FItems.Count;
  LIdx := FHoverIndex;
  for I := 0 to LCount - 1 do
  begin
    if LIdx < 0 then
      LIdx := 0
    else
      LIdx := (LIdx + ADelta + LCount) mod LCount;
    if FItems[LIdx].Visible and FItems[LIdx].Enabled and (FItems[LIdx].Kind <> mikSeparator) then
    begin
      FHoverIndex := LIdx;
      Invalidate;
      Exit;
    end;
  end;
end;

procedure THbPopupMenuForm.WMActivate(var Msg: TWMActivate);
begin
  inherited;
  if (Msg.Active = WA_INACTIVE) and Assigned(FOwnerMenu) and
     (not IsHwndInChain(Msg.ActiveWindow)) then
    FOwnerMenu.CloseMenu;
end;

procedure THbPopupMenuForm.WMActivateApp(var Msg: TWMActivateApp);
begin
  inherited;
  if (not Msg.Active) and Assigned(FOwnerMenu) then
    FOwnerMenu.CloseMenu;
end;

procedure THbPopupMenuForm.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  LIdx: Integer;
begin
  inherited MouseMove(Shift, X, Y);
  LIdx := HitTestItem(X, Y);
  if LIdx <> FHoverIndex then
  begin
    FHoverIndex := LIdx;
    if (LIdx >= 0) and (LIdx < FItems.Count) and FItems[LIdx].Enabled and
       (FItems[LIdx].Kind <> mikSeparator) then
      Cursor := crHandPoint
    else
      Cursor := crDefault;

    FSubMenuTimer.Enabled := False;
    if (LIdx >= 0) and (LIdx < FItems.Count) and FItems[LIdx].Enabled and FItems[LIdx].HasChildren then
    begin
      FPendingSubIndex := LIdx;
      if THbPerfTier.CanAnimate then
        FSubMenuTimer.Enabled := True
      else
        OpenSubMenuForIndex(LIdx);
    end
    else
      CloseChildSubMenu;
    Invalidate;
  end;
end;

procedure THbPopupMenuForm.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button = mbLeft then
    ActivateIndex(HitTestItem(X, Y));
end;

procedure THbPopupMenuForm.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  case Key of
    VK_DOWN: begin MoveSelection(1); Key := 0; end;
    VK_UP: begin MoveSelection(-1); Key := 0; end;
    VK_RIGHT:
    begin
      if (FHoverIndex >= 0) and (FHoverIndex < FItems.Count) and FItems[FHoverIndex].HasChildren then
        OpenSubMenuForIndex(FHoverIndex);
      Key := 0;
    end;
    VK_LEFT:
    begin
      if Assigned(FParentForm) then
        FParentForm.CloseChildSubMenu;
      Key := 0;
    end;
    VK_RETURN, VK_SPACE: begin ActivateIndex(FHoverIndex); Key := 0; end;
    VK_ESCAPE:
    begin
      if Assigned(FOwnerMenu) then FOwnerMenu.CloseMenu;
      Key := 0;
    end;
  end;
end;

procedure THbPopupMenuForm.Paint;
{$IFDEF MSWINDOWS}
var
  LG: TGPGraphics;
  LTokens: THbTokens;
  LIsDark: Boolean;
  LOuterR, LRowR, LIconR, LTextR, LShortR: TGPRectF;
  LPath: TGPGraphicsPath;
  LItem: THbMenuItem;
  LFont, LMonoFont: TGPFont;
  LInkCol, LMutedCol: TAlphaColor;
  I: Integer;
  LAlpha: Byte;
  LCx, LCy, LArm: Single;
{$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  LTokens := THbTheme.Tokens;
  LIsDark := RelativeLuminance(LTokens.Surface) < 0.25;
  LG := TGPGraphics.Create(Canvas.Handle);
  try
    LG.SetSmoothingMode(SmoothingModeAntiAlias);
    LG.SetPixelOffsetMode(PixelOffsetModeHighQuality);
    LG.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);

    LOuterR := MakeRect(0.5, 0.5, Single(Width) - 1.0, Single(Height) - 1.0);
    HbDrawWebRoundedSurface(LG, LOuterR, ScaleDIP(FRadiusDip), LTokens.Elevation2, LTokens.Border, 2, LIsDark);

    LFont := GetCachedFont(LTokens.FontFamily, ScaleDIP(LTokens.SizeS), FontStyleRegular);
    LMonoFont := GetCachedFont('Consolas', ScaleDIP(LTokens.SizeXS), FontStyleRegular);

    if Assigned(FItems) then
    for I := 0 to FItems.Count - 1 do
    begin
      LItem := FItems[I];
      if (not LItem.Visible) or (I >= FItemRects.Count) or FItemRects[I].IsEmpty then
        Continue;
      LRowR := MakeRect(Single(FItemRects[I].Left), Single(FItemRects[I].Top),
        Single(FItemRects[I].Width), Single(FItemRects[I].Height));

      if LItem.Kind = mikSeparator then
      begin
        LCy := LRowR.Y + LRowR.Height * 0.5 + 0.5;
        LG.DrawLine(THbGdiPlusScratchpad.Pen(HbColorToARGB(LTokens.Border, 140), 1.0),
          LRowR.X + ScaleDIP(8.0), LCy, LRowR.X + LRowR.Width - ScaleDIP(8.0), LCy);
        Continue;
      end;

      if LItem.Enabled then LAlpha := 255 else LAlpha := 102; // 40% Alpha for Disabled
      LInkCol := HbColorWithAlpha(LTokens.Ink, LAlpha);
      LMutedCol := HbColorWithAlpha(LTokens.InkMuted, LAlpha);

      if (I = FHoverIndex) and LItem.Enabled then
      begin
        LPath := HbCreateRoundRectPath(LRowR, ScaleDIP(6.0));
        try
          LG.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Soft)), LPath);
        finally
          LPath.Free;
        end;
      end;

      // Check / Radio / Vector Icon slot
      LIconR := MakeRect(LRowR.X + ScaleDIP(8.0), LRowR.Y + (LRowR.Height - ScaleDIP(14.0)) * 0.5,
        ScaleDIP(14.0), ScaleDIP(14.0));
      if (LItem.Kind = mikCheck) and LItem.Checked then
      begin
        LG.DrawLine(THbGdiPlusScratchpad.Pen(HbColorToARGB(LTokens.Primary, LAlpha), ScaleDIP(1.6)),
          LIconR.X + ScaleDIP(2.0), LIconR.Y + ScaleDIP(7.0), LIconR.X + ScaleDIP(5.5), LIconR.Y + ScaleDIP(10.5));
        LG.DrawLine(THbGdiPlusScratchpad.Pen(HbColorToARGB(LTokens.Primary, LAlpha), ScaleDIP(1.6)),
          LIconR.X + ScaleDIP(5.5), LIconR.Y + ScaleDIP(10.5), LIconR.X + ScaleDIP(12.0), LIconR.Y + ScaleDIP(3.5));
      end
      else if (LItem.Kind = mikRadio) and LItem.Checked then
      begin
        LG.FillEllipse(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Primary, LAlpha)),
          LIconR.X + ScaleDIP(4.0), LIconR.Y + ScaleDIP(4.0), ScaleDIP(6.0), ScaleDIP(6.0));
      end
      else if LItem.IconName <> '' then
        HbDrawVectorIcon(LG, LIconR, LItem.IconName, LInkCol, ScaleDIP(1.3));

      // Caption
      LTextR := MakeRect(LRowR.X + ScaleDIP(28.0), LRowR.Y,
        Max(20.0, LRowR.Width - ScaleDIP(90.0)), LRowR.Height);
      var LCap := LItem.DisplayCaption;
      LG.DrawString(LCap, Length(LCap), LFont, LTextR,
        THbGdiPlusScratchpad.StringFormatNear, THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LInkCol)));

      // Shortcut or Submenu Chevron
      if LItem.HasChildren then
      begin
        LCx := LRowR.X + LRowR.Width - ScaleDIP(12.0);
        LCy := LRowR.Y + LRowR.Height * 0.5;
        LArm := ScaleDIP(3.5);
        LG.DrawLine(THbGdiPlusScratchpad.Pen(HbColorToARGB(LMutedCol), ScaleDIP(1.4)),
          LCx - LArm, LCy - LArm, LCx, LCy);
        LG.DrawLine(THbGdiPlusScratchpad.Pen(HbColorToARGB(LMutedCol), ScaleDIP(1.4)),
          LCx, LCy, LCx - LArm, LCy + LArm);
      end
      else if LItem.ShortcutText <> '' then
      begin
        LShortR := MakeRect(LRowR.X + LRowR.Width - ScaleDIP(96.0), LRowR.Y,
          ScaleDIP(86.0), LRowR.Height);
        LG.DrawString(LItem.ShortcutText, Length(LItem.ShortcutText), LMonoFont, LShortR,
          THbGdiPlusScratchpad.StringFormatFar, THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LMutedCol)));
      end;
    end;
  finally
    LG.Free;
  end;
  {$ENDIF}
end;

{ THbPopupMenu }

constructor THbPopupMenu.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FItems := TObjectList<THbMenuItem>.Create(True);
end;

destructor THbPopupMenu.Destroy;
begin
  CloseMenu;
  FreeAndNil(FRootForm);
  FreeAndNil(FItems);
  inherited Destroy;
end;

function THbPopupMenu.AddItem(const AId, ACaption, ACommandId: string;
  AOnClick: TNotifyEvent; const AShortcut: string): THbMenuItem;
begin
  Result := THbMenuItem.Create(AId, ACaption, mikAction);
  Result.CommandId := ACommandId;
  Result.ShortcutText := AShortcut;
  Result.OnClick := AOnClick;
  FItems.Add(Result);
end;

function THbPopupMenu.AddCheckItem(const AId, ACaption: string; AChecked: Boolean;
  AOnClick: TNotifyEvent): THbMenuItem;
begin
  Result := THbMenuItem.Create(AId, ACaption, mikCheck);
  Result.Checked := AChecked;
  Result.OnClick := AOnClick;
  FItems.Add(Result);
end;

function THbPopupMenu.AddRadioItem(const AId, ACaption: string; AGroupIndex: Integer;
  AChecked: Boolean; AOnClick: TNotifyEvent): THbMenuItem;
begin
  Result := THbMenuItem.Create(AId, ACaption, mikRadio);
  Result.RadioGroupIndex := AGroupIndex;
  Result.Checked := AChecked;
  Result.OnClick := AOnClick;
  FItems.Add(Result);
end;

procedure THbPopupMenu.SyncWithRouter;
var
  LItem: THbMenuItem;
begin
  if FCommandRouter = nil then Exit;
  for LItem in FItems do
    LItem.SyncTreeFromRouter(FCommandRouter, FActiveScopeId);
end;

procedure THbPopupMenu.Popup(X, Y: Integer);
begin
  SyncWithRouter;
  if FRootForm = nil then
    FRootForm := THbPopupMenuForm.CreateNew(nil);
  FRootForm.PopupItemsAt(Self, FItems, Point(X, Y), TRect.Empty, False);
end;

procedure THbPopupMenu.CloseMenu;
var
  LWasOpen: Boolean;
begin
  LWasOpen := GetIsOpen;
  if Assigned(FRootForm) then
    FRootForm.ClosePopupChain;
  if LWasOpen then
    NotifyClosed;
end;

function THbPopupMenu.ComputeRectForWorkarea(const AAnchorPt: TPoint; const AWorkarea: TRect;
  ADPI: Integer): TRect;
begin
  Result := ComputeRectForWorkarea(AAnchorPt, AWorkarea, ADPI, False, TRect.Empty);
end;

function THbPopupMenu.ComputeRectForWorkarea(const AAnchorPt: TPoint; const AWorkarea: TRect;
  ADPI: Integer; AIsSubMenu: Boolean; const AParentRect: TRect): TRect;
var
  LScale: Single;
  LW, LH: Integer;
  LItem: THbMenuItem;
begin
  LScale := Max(96, ADPI) / 96.0;
  LW := Round(210.0 * LScale);
  LH := Round(12.0 * LScale);
  for LItem in FItems do
    if LItem.Visible then
      if LItem.Kind = mikSeparator then Inc(LH, Round(9.0 * LScale))
      else Inc(LH, Round(30.0 * LScale));
  Result := THbMenuPopupPlacementMath.ComputePopupRect(
    AAnchorPt, LW, Max(Round(40.0 * LScale), LH), AWorkarea, ADPI, AParentRect, AIsSubMenu);
end;

{ THbMenuBar }

constructor THbMenuBar.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  DoubleBuffered := True;
  TabStop := True;
  FBarHeightDip := 28.0;
  FActiveMenuIndex := -1;
  FHoveredMenuIndex := -1;
  FTopMenus := TObjectList<THbMenuItem>.Create(True);
  FMenuRects := TList<TRect>.Create;
  FDropdownPopup := THbPopupMenu.Create(Self);
  FDropdownPopup.OnPopupClosed := HandleDropdownClosed;
  FDropdownPopup.OnItemExecute := HandleDropdownExecuted;
  Align := alTop;
  Height := ScalePixels(FBarHeightDip);
end;

destructor THbMenuBar.Destroy;
begin
  CloseActiveMenu;
  FreeAndNil(FMenuRects);
  FreeAndNil(FTopMenus);
  inherited Destroy;
end;

function THbMenuBar.GetIsMenuOpen: Boolean;
begin
  Result := (FActiveMenuIndex >= 0) and Assigned(FDropdownPopup) and FDropdownPopup.IsOpen;
end;

function THbMenuBar.AddTopMenu(const AId, ACaption: string): THbMenuItem;
begin
  Result := THbMenuItem.Create(AId, ACaption, mikSubMenu);
  FTopMenus.Add(Result);
  RebuildMenuRects;
  Invalidate;
end;

procedure THbMenuBar.ClearMenus;
begin
  CloseActiveMenu;
  FTopMenus.Clear;
  FMenuRects.Clear;
  FActiveMenuIndex := -1;
  FHoveredMenuIndex := -1;
  Invalidate;
end;

procedure THbMenuBar.SyncWithRouter;
var
  LMenu: THbMenuItem;
begin
  if FCommandRouter = nil then Exit;
  for LMenu in FTopMenus do
    LMenu.SyncTreeFromRouter(FCommandRouter, FActiveScopeId);
end;

procedure THbMenuBar.RebuildMenuRects;
var
  I, LX, LW, LH, LPadX: Integer;
  LCap: string;
  LTokens: THbTokens;
begin
  FMenuRects.Clear;
  LTokens := GetTokens;
  LX := ScalePixels(6.0);
  LH := Max(20, Height - ScalePixels(4.0));
  LPadX := ScalePixels(10.0);
  for I := 0 to FTopMenus.Count - 1 do
  begin
    if not FTopMenus[I].Visible then
    begin
      FMenuRects.Add(TRect.Empty);
      Continue;
    end;
    LCap := FTopMenus[I].DisplayCaption;
    LW := Max(ScalePixels(44.0), Round(Length(LCap) * ScaleDIP(LTokens.SizeS * 0.85)) + LPadX * 2);
    FMenuRects.Add(Rect(LX, ScalePixels(2.0), LX + LW, ScalePixels(2.0) + LH));
    Inc(LX, LW + ScalePixels(2.0));
  end;
end;

function THbMenuBar.HitTestTopMenu(X, Y: Integer): Integer;
var
  I: Integer;
  Pt: TPoint;
begin
  Result := -1;
  Pt := Point(X, Y);
  for I := 0 to FMenuRects.Count - 1 do
    if (not FMenuRects[I].IsEmpty) and PtInRect(FMenuRects[I], Pt) then
      Exit(I);
end;

function THbMenuBar.GetTopMenuRect(AIndex: Integer): TRect;
begin
  if (AIndex >= 0) and (AIndex < FMenuRects.Count) then
    Result := FMenuRects[AIndex]
  else
    Result := TRect.Empty;
end;

procedure THbMenuBar.OpenTopMenu(AIndex: Integer; AShowPopup: Boolean);
var
  LTop, LChild: THbMenuItem;
  LPt: TPoint;
  LR: TRect;

  function CloneItem(ASrc: THbMenuItem): THbMenuItem;
  var LC: THbMenuItem;
  begin
    Result := THbMenuItem.Create(ASrc.Id, ASrc.Caption, ASrc.Kind);
    Result.CommandId := ASrc.CommandId; Result.ShortcutText := ASrc.ShortcutText;
    Result.IconName := ASrc.IconName; Result.Enabled := ASrc.Enabled;
    Result.Checked := ASrc.Checked; Result.RadioGroupIndex := ASrc.RadioGroupIndex;
    Result.Visible := ASrc.Visible; Result.Tag := ASrc.Tag; Result.OnClick := ASrc.OnClick;
    for LC in ASrc.Children do Result.Children.Add(CloneItem(LC));
  end;

begin
  if (AIndex < 0) or (AIndex >= FTopMenus.Count) then Exit;
  FActiveMenuIndex := AIndex;
  Invalidate;
  if not AShowPopup then Exit;
  SyncWithRouter;
  LTop := FTopMenus[AIndex];
  FDropdownPopup.Clear;
  FDropdownPopup.CommandRouter := FCommandRouter;
  FDropdownPopup.ActiveScopeId := FActiveScopeId;
  for LChild in LTop.Children do
    FDropdownPopup.Items.Add(CloneItem(LChild));
  LR := GetTopMenuRect(AIndex);
  LPt := ClientToScreen(Point(LR.Left, Height));
  FDropdownPopup.Popup(LPt.X, LPt.Y);
end;

procedure THbMenuBar.CloseActiveMenu;
begin
  if Assigned(FDropdownPopup) then
    FDropdownPopup.CloseMenu;
  if FActiveMenuIndex <> -1 then
  begin
    FActiveMenuIndex := -1;
    Invalidate;
  end;
end;

function THbMenuBar.HandleAltMnemonic(AKeyChar: Char; AShowPopup: Boolean): Boolean;
var
  LIdx: Integer;
begin
  LIdx := THbMenuPopupPlacementMath.FindMnemonicIndex(FTopMenus.ToArray, AKeyChar);
  Result := LIdx >= 0;
  if Result then
    OpenTopMenu(LIdx, AShowPopup);
end;

function THbMenuBar.HandleNavigationKey(AKey: Word; AShowPopup: Boolean): Boolean;
begin
  Result := False;
  if FTopMenus.Count = 0 then Exit;
  case AKey of
    VK_LEFT:
    begin
      if FActiveMenuIndex <= 0 then OpenTopMenu(FTopMenus.Count - 1, AShowPopup)
      else OpenTopMenu(FActiveMenuIndex - 1, AShowPopup);
      Result := True;
    end;
    VK_RIGHT:
    begin
      if (FActiveMenuIndex < 0) or (FActiveMenuIndex >= FTopMenus.Count - 1) then OpenTopMenu(0, AShowPopup)
      else OpenTopMenu(FActiveMenuIndex + 1, AShowPopup);
      Result := True;
    end;
    VK_ESCAPE:
    begin
      CloseActiveMenu;
      Result := True;
    end;
  end;
end;

procedure THbMenuBar.UpdateDpiMetrics(ANewPPI: Integer);
begin
  inherited UpdateDpiMetrics(ANewPPI);
  Height := Max(22, Round(FBarHeightDip * Max(96, ANewPPI) / 96.0));
  RebuildMenuRects;
  Invalidate;
end;

procedure THbMenuBar.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  LIdx: Integer;
begin
  inherited MouseMove(Shift, X, Y);
  LIdx := HitTestTopMenu(X, Y);
  if LIdx >= 0 then Cursor := crHandPoint else Cursor := crDefault;
  if LIdx <> FHoveredMenuIndex then
  begin
    FHoveredMenuIndex := LIdx;
    // Seamless top-menu switch while dropdown is open.
    if (LIdx >= 0) and IsMenuOpen and (LIdx <> FActiveMenuIndex) then
      OpenTopMenu(LIdx, True);
    Invalidate;
  end;
end;

procedure THbMenuBar.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  if FHoveredMenuIndex <> -1 then
  begin
    FHoveredMenuIndex := -1;
    Cursor := crDefault;
    Invalidate;
  end;
end;

procedure THbMenuBar.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  LIdx: Integer;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button <> mbLeft then Exit;
  LIdx := HitTestTopMenu(X, Y);
  if LIdx < 0 then
  begin
    CloseActiveMenu;
    Exit;
  end;
  if (LIdx = FActiveMenuIndex) and IsMenuOpen then
    CloseActiveMenu
  else
    OpenTopMenu(LIdx, True);
end;

procedure THbMenuBar.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  if HandleNavigationKey(Key, Showing) then
    Key := 0;
end;

procedure THbMenuBar.Paint;
{$IFDEF MSWINDOWS}
var
  LG: TGPGraphics;
  LTokens: THbTokens;
  LFont: TGPFont;
  I: Integer;
  LR: TGPRectF;
  LPath: TGPGraphicsPath;
  LCap: string;
  LAlpha: Byte;
{$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  LTokens := GetTokens;
  LG := TGPGraphics.Create(Canvas.Handle);
  try
    LG.SetSmoothingMode(SmoothingModeAntiAlias);
    LG.SetPixelOffsetMode(PixelOffsetModeHighQuality);
    LG.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);

    LG.FillRectangle(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.SurfaceAlt)),
      0.0, 0.0, Single(Width), Single(Height));
    LG.DrawLine(THbGdiPlusScratchpad.Pen(HbColorToARGB(LTokens.Border, 150), 1.0),
      0.0, Single(Height) - 0.5, Single(Width), Single(Height) - 0.5);

    LFont := GetCachedFont(LTokens.FontFamily, ScaleDIP(LTokens.SizeS), FontStyleRegular);
    for I := 0 to FTopMenus.Count - 1 do
    begin
      if (I >= FMenuRects.Count) or FMenuRects[I].IsEmpty then Continue;
      LR := MakeRect(Single(FMenuRects[I].Left) + 0.5, Single(FMenuRects[I].Top) + 0.5,
        Single(FMenuRects[I].Width) - 1.0, Single(FMenuRects[I].Height) - 1.0);

      if (I = FActiveMenuIndex) or (I = FHoveredMenuIndex) then
      begin
        LPath := HbCreateRoundRectPath(LR, ScaleDIP(5.0));
        try
          if I = FActiveMenuIndex then
            LG.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Primary, 36)), LPath)
          else
            LG.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Soft)), LPath);
        finally
          LPath.Free;
        end;
      end;

      if FTopMenus[I].Enabled then LAlpha := 255 else LAlpha := 102;
      LCap := FTopMenus[I].DisplayCaption;
      LG.DrawString(LCap, Length(LCap), LFont, LR,
        THbGdiPlusScratchpad.StringFormatCenter,
        THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Ink, LAlpha)));

      if Focused and (I = FActiveMenuIndex) then
        DrawFocusRing(LG, LR, ScaleDIP(5.0));
    end;
  finally
    LG.Free;
  end;
  {$ENDIF}
end;

end.
