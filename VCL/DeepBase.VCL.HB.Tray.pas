{ ============================================================================
  DeepBase.VCL.HB.Tray - Modern Token-Driven Tray Icon & Popup Menu for VCL

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: Modern HB-themed Tray Icon & Popup Menu for VCL:
               - THbTrayIcon: Tray icon with dynamic badge count & breathing dot
               - THbTrayMenu: Multi-zone token-driven popup menu with smart
                 multi-monitor positioning, no-focus-stealing, and dark mode support.
  ============================================================================ }

unit DeepBase.VCL.HB.Tray;

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.ShellAPI,
  Winapi.GDIPOBJ,
  Winapi.GDIPAPI,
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
  Vcl.ImgList,
  Vcl.Menus,
  DeepBase.HB.Core,
  DeepBase.HB.PerfTier,
  DeepBase.HB.Tray.Types,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Theme;

type
  THbTrayMenu = class;

  /// <summary>
  /// Single item in the HB Tray Menu.
  /// </summary>
  THbTrayMenuItem = class
  private
    FId: string;
    FCaption: string;
    FShortcutText: string;
    FKind: THbTrayItemKind;
    FIsDefault: Boolean;
    FIsChecked: Boolean;
    FIsDestructive: Boolean;
    FIsEnabled: Boolean;
    FBadgeText: string;
    FBadgeTone: THbBadgeTone;
    FTag: NativeInt;
    FOnClick: TNotifyEvent;
  public
    constructor Create;
    property Id: string read FId write FId;
    property Caption: string read FCaption write FCaption;
    property ShortcutText: string read FShortcutText write FShortcutText;
    property Kind: THbTrayItemKind read FKind write FKind;
    property IsDefault: Boolean read FIsDefault write FIsDefault;
    property IsChecked: Boolean read FIsChecked write FIsChecked;
    property IsDestructive: Boolean read FIsDestructive write FIsDestructive;
    property IsEnabled: Boolean read FIsEnabled write FIsEnabled;
    property BadgeText: string read FBadgeText write FBadgeText;
    property BadgeTone: THbBadgeTone read FBadgeTone write FBadgeTone;
    property Tag: NativeInt read FTag write FTag;
    property OnClick: TNotifyEvent read FOnClick write FOnClick;
  end;

  /// <summary>
  /// Popup floating menu form for modern HB tray menu.
  /// </summary>
  THbTrayMenuForm = class(TCustomForm)
  private
    FMenu: THbTrayMenu;
    FHoverIndex: Integer;
    FItemRects: TList<TRect>;
    procedure WMNCHitTest(var Msg: TWMNCHitTest); message WM_NCHITTEST;
    procedure WMActivate(var Msg: TWMActivate); message WM_ACTIVATE;
    procedure WMActivateApp(var Msg: TWMActivateApp); message WM_ACTIVATEAPP;
    procedure WMKillFocus(var Msg: TWMKillFocus); message WM_KILLFOCUS;
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure Paint; override;
  public
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    destructor Destroy; override;
    procedure PopupAt(X, Y: Integer);
    property Menu: THbTrayMenu read FMenu write FMenu;
  end;

  /// <summary>
  /// THbTrayMenu: Multi-zone token-driven popup menu container.
  /// </summary>
  THbTrayMenu = class(TComponent)
  private
    FHeader: THbTrayHeaderData;
    FItems: TObjectList<THbTrayMenuItem>;
    FForm: THbTrayMenuForm;
    procedure EnsureForm;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure SetHeader(const ATitle: string; const ASubtitle: string = ''; const AVersion: string = ''; ATone: THbBadgeTone = btSuccess; AHasDot: Boolean = True);
    function AddItem(const ACaption: string; AOnClick: TNotifyEvent = nil; const AShortcut: string = ''; AIsDefault: Boolean = False): THbTrayMenuItem;
    function AddCheckItem(const ACaption: string; AOnClick: TNotifyEvent; AIsChecked: Boolean = False): THbTrayMenuItem;
    function AddSeparator: THbTrayMenuItem;
    function AddDestructiveItem(const ACaption: string; AOnClick: TNotifyEvent): THbTrayMenuItem;
    procedure Clear;
    procedure Popup(X, Y: Integer);
    procedure PopupAtTray;
    property Header: THbTrayHeaderData read FHeader write FHeader;
    property Items: TObjectList<THbTrayMenuItem> read FItems;
  end;

  /// <summary>
  /// THbTrayIcon: Modern tray icon with dynamic badges & token menu integration.
  /// </summary>
  THbTrayIcon = class(TComponent)
  private
    FTrayIcon: TTrayIcon;
    FMenu: THbTrayMenu;
    FBadgeCount: Integer;
    FBadgeSeverity: THbTrayBadgeSeverity;
    FBreathingDot: Boolean;
    FBaseToolTip: string;
    FToolTipLines: TStringList;
    FBaseIcon: TIcon;
    FOverlayIcon: TIcon;
    FBreathPhase: Single;
    FBreathHandle: Integer;
    FClickDebounceMs: Integer;
    FPendingLeftClick: Boolean;
    FPendingLeftClickTick: UInt64;
    FClickDebounceHandle: Integer;
    FOnLeftClick: TNotifyEvent;
    FOnDblClick: TNotifyEvent;
    procedure SetBadgeCount(Value: Integer);
    procedure SetBadgeSeverity(Value: THbTrayBadgeSeverity);
    procedure SetBreathingDot(Value: Boolean);
    function GetActive: Boolean;
    procedure SetActive(Value: Boolean);
    function GetIcon: TIcon;
    procedure SetIcon(Value: TIcon);
    function GetToolTip: string;
    procedure SetToolTip(const Value: string);
    function GetToolTipLines: TStrings;
    procedure OnToolTipLinesChanged(Sender: TObject);
    procedure OnTrayMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure OnTrayDblClick(Sender: TObject);
    procedure UpdateHintText;
    procedure EnsureBreathSubscription;
    procedure ReleaseBreathSubscription;
    procedure EnsureClickDebounceSubscription;
    procedure ReleaseClickDebounceSubscription;
    procedure OnBreathTick(ADeltaMs: Double);
    procedure OnClickDebounceTick(ADeltaMs: Double);
    procedure ApplyOverlayIcon;
    function ResolveTrayPPI: Integer;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure ShowBalloonHint(const ATitle, AMessage: string; AIcon: TBalloonFlags = bfInfo; ATimeoutMs: Integer = 3000);
    /// <summary>Test/automation hook: paint badge/dot overlay onto ABase into a 32bpp bitmap.</summary>
    class function RenderOverlayBitmap(ABase: TIcon; ABadgeCount: Integer; ABreathingDot: Boolean;
      ABreathPhase: Single; APPI: Integer): TBitmap; overload; static;
    class function RenderOverlayBitmap(ABase: TIcon; ABadgeCount: Integer; ASeverity: THbTrayBadgeSeverity;
      ABreathingDot: Boolean; ABreathPhase: Single; APPI: Integer): TBitmap; overload; static;
    class function CountAccentPixels(ABmp: TBitmap): Integer; static;
    property ToolTipLines: TStrings read GetToolTipLines;
  published
    property Active: Boolean read GetActive write SetActive default False;
    property BadgeCount: Integer read FBadgeCount write SetBadgeCount default 0;
    property BadgeSeverity: THbTrayBadgeSeverity read FBadgeSeverity write SetBadgeSeverity default tbsNone;
    property BreathingDot: Boolean read FBreathingDot write SetBreathingDot default False;
    property ClickDebounceMs: Integer read FClickDebounceMs write FClickDebounceMs default 220;
    property Icon: TIcon read GetIcon write SetIcon;
    property Menu: THbTrayMenu read FMenu;
    property ToolTip: string read GetToolTip write SetToolTip;
    property OnLeftClick: TNotifyEvent read FOnLeftClick write FOnLeftClick;
    property OnDblClick: TNotifyEvent read FOnDblClick write FOnDblClick;
  end;

implementation

function ScaleDIP(APixels: Single; APPI: Integer = 0): Single;
begin
  // Callers must pass tray/notification-area PPI; never fall back to PrimaryMonitor
  // (HB Per-Monitor v2 hard rule). Missing PPI → 96 DIP identity.
  if APPI <= 0 then
    APPI := 96;
  Result := APixels * (APPI / 96.0);
end;

function ScalePixels(APixels: Single; APPI: Integer = 0): Integer;
begin
  Result := Round(ScaleDIP(APixels, APPI));
end;

function QueryWindowPPI(AWnd: HWND): Integer;
type
  TGetDpiForWindowFn = function(hwnd: HWND): UINT; stdcall;
var
  LMod: HMODULE;
  LFn: TGetDpiForWindowFn;
  LDpi: UINT;
begin
  Result := 0;
  if AWnd = 0 then
    Exit;
  LMod := GetModuleHandle('user32.dll');
  if LMod = 0 then
    Exit;
  @LFn := GetProcAddress(LMod, 'GetDpiForWindow');
  if not Assigned(LFn) then
    Exit;
  LDpi := LFn(AWnd);
  if LDpi >= 96 then
    Result := Integer(LDpi);
end;

{ THbTrayMenuItem }

constructor THbTrayMenuItem.Create;
begin
  inherited Create;
  FKind := tikItem;
  FIsDefault := False;
  FIsChecked := False;
  FIsDestructive := False;
  FIsEnabled := True;
  FBadgeTone := btBrand;
  FTag := 0;
end;

{ THbTrayMenuForm }

constructor THbTrayMenuForm.CreateNew(AOwner: TComponent; Dummy: Integer);
begin
  inherited CreateNew(AOwner, Dummy);
  BorderStyle := bsNone;
  Position := poDesigned;
  Color := clBlack;
  FHoverIndex := -1;
  FItemRects := TList<TRect>.Create;
  DoubleBuffered := True;
end;

destructor THbTrayMenuForm.Destroy;
begin
  FItemRects.Free;
  inherited;
end;

procedure THbTrayMenuForm.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.Style := WS_POPUP;
  Params.ExStyle := Params.ExStyle or WS_EX_TOOLWINDOW or WS_EX_TOPMOST;
end;

procedure THbTrayMenuForm.WMNCHitTest(var Msg: TWMNCHitTest);
begin
  Msg.Result := HTCLIENT;
end;

procedure THbTrayMenuForm.WMActivate(var Msg: TWMActivate);
var
  IsChildWnd, IsOwnedWnd: Boolean;
begin
  inherited;
  if (Msg.Active = WA_INACTIVE) and Visible then
  begin
    HbQueryWindowRelation(Handle, Msg.ActiveWindow, IsChildWnd, IsOwnedWnd);
    if ShouldDismissTrayFlyout(NativeUInt(Msg.ActiveWindow), NativeUInt(Handle), IsChildWnd, IsOwnedWnd) then
      Hide;
  end;
end;

procedure THbTrayMenuForm.WMActivateApp(var Msg: TWMActivateApp);
begin
  inherited;
  if not Msg.Active then
    Hide;
end;

procedure THbTrayMenuForm.WMKillFocus(var Msg: TWMKillFocus);
var
  IsChildWnd, IsOwnedWnd: Boolean;
begin
  inherited;
  if (Msg.FocusedWnd <> 0) and Visible then
  begin
    HbQueryWindowRelation(Handle, Msg.FocusedWnd, IsChildWnd, IsOwnedWnd);
    if ShouldDismissTrayFlyout(NativeUInt(Msg.FocusedWnd), NativeUInt(Handle), IsChildWnd, IsOwnedWnd) then
      Hide;
  end;
end;

procedure THbTrayMenuForm.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  I: Integer;
  NewHover: Integer;
begin
  inherited;
  NewHover := -1;
  for I := 0 to FItemRects.Count - 1 do
  begin
    if PtInRect(FItemRects[I], Point(X, Y)) then
    begin
      NewHover := I;
      Break;
    end;
  end;

  if FHoverIndex <> NewHover then
  begin
    FHoverIndex := NewHover;
    Invalidate;
  end;
end;

procedure THbTrayMenuForm.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  I: Integer;
  Item: THbTrayMenuItem;
begin
  inherited;
  if Button = mbLeft then
  begin
    for I := 0 to FItemRects.Count - 1 do
    begin
      if PtInRect(FItemRects[I], Point(X, Y)) then
      begin
        if Assigned(FMenu) and (I < FMenu.Items.Count) then
        begin
          Item := FMenu.Items[I];
          if Item.IsEnabled and (Item.Kind <> tikSeparator) then
          begin
            if Item.Kind = tikCheck then
              Item.IsChecked := not Item.IsChecked;

            Hide;
            if Assigned(Item.OnClick) then
              Item.OnClick(Item);
          end;
        end;
        Break;
      end;
    end;
  end;
end;

procedure THbTrayMenuForm.PopupAt(X, Y: Integer);
var
  Mon: TMonitor;
  MonRect: TRect;
  CalcH, CalcW, I: Integer;
  Item: THbTrayMenuItem;
  LPPI: Integer;
begin
  if not Assigned(FMenu) then
    Exit;

  // Multi-monitor coordinate detection & clamping
  Mon := Screen.MonitorFromPoint(Point(X, Y));
  if Assigned(Mon) then
  begin
    MonRect := Mon.WorkareaRect;
    LPPI := Mon.PixelsPerInch;
  end
  else
  begin
    MonRect := Screen.WorkAreaRect;
    if (Screen <> nil) and (Screen.PrimaryMonitor <> nil) and (Screen.PrimaryMonitor.PixelsPerInch > 0) then
      LPPI := Screen.PrimaryMonitor.PixelsPerInch
    else
      LPPI := 96;
  end;

  CalcW := ScalePixels(280, LPPI);
  CalcH := ScalePixels(16, LPPI); // Top/Bottom padding

  if FMenu.Header.Visible then
    Inc(CalcH, ScalePixels(60, LPPI));

  for I := 0 to FMenu.Items.Count - 1 do
  begin
    Item := FMenu.Items[I];
    if Item.Kind = tikSeparator then
      Inc(CalcH, ScalePixels(9, LPPI))
    else
      Inc(CalcH, ScalePixels(32, LPPI));
  end;

  Width := CalcW;
  Height := CalcH;

  // Clamping X
  if X + Width > MonRect.Right - ScalePixels(8, LPPI) then
    X := MonRect.Right - Width - ScalePixels(8, LPPI);
  if X < MonRect.Left + ScalePixels(8, LPPI) then
    X := MonRect.Left + ScalePixels(8, LPPI);

  // Clamping Y (upwards from bottom taskbar)
  if Y + Height > MonRect.Bottom - ScalePixels(8, LPPI) then
    Y := Y - Height - ScalePixels(8, LPPI);
  if Y < MonRect.Top + ScalePixels(8, LPPI) then
    Y := MonRect.Top + ScalePixels(8, LPPI);

  Left := X;
  Top := Y;
  FHoverIndex := -1;
  if HandleAllocated then
    SetForegroundWindow(Handle);
  Show;
  SetWindowPos(Handle, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE or SWP_NOSIZE or SWP_SHOWWINDOW);
end;

procedure THbTrayMenuForm.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  PenBorder: TGPPen;
  FontFamily: TGPFontFamily;
  FontNormal, FontBold, FontSmall: TGPFont;
  StrFmtNear, StrFmtFar, StrFmtCenter: TGPStringFormat;
  CurY: Single;
  I: Integer;
  Item: THbTrayMenuItem;
  R, HeaderRect, ItemRect: TGPRectF;
  NativeRect: TRect;
  LPPI: Integer;
begin
  Tokens := THbTheme.Tokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  FItemRects.Clear;
  LPPI := CurrentPPI;
  if (LPPI <= 0) and (Monitor <> nil) then
    LPPI := Monitor.PixelsPerInch;
  if LPPI <= 0 then
    LPPI := 96;

  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);

    R := MakeRect(0.0, 0.0, Single(Width), Single(Height));

    // Outer surface
    PenBorder := TGPPen.Create(ColorToARGB(Tokens.Border), 1.0);
    try
      Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Surface)), R);
      Graphics.DrawRectangle(PenBorder, 0.5, 0.5, Single(Width) - 1.0, Single(Height) - 1.0);
    finally
      PenBorder.Free;
    end;

    FontFamily := TGPFontFamily.Create(Tokens.FontFamily);
    try
      FontNormal := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeS, LPPI), FontStyleRegular, UnitPixel);
      FontBold := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeS, LPPI), FontStyleBold, UnitPixel);
      FontSmall := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeXS, LPPI), FontStyleRegular, UnitPixel);
      StrFmtNear := TGPStringFormat.Create;
      StrFmtFar := TGPStringFormat.Create;
      StrFmtCenter := TGPStringFormat.Create;
      try
        StrFmtNear.SetAlignment(StringAlignmentNear);
        StrFmtNear.SetLineAlignment(StringAlignmentCenter);
        StrFmtFar.SetAlignment(StringAlignmentFar);
        StrFmtFar.SetLineAlignment(StringAlignmentCenter);
        StrFmtCenter.SetAlignment(StringAlignmentCenter);
        StrFmtCenter.SetLineAlignment(StringAlignmentCenter);

        CurY := ScaleDIP(8.0, LPPI);

        // 1. Header Zone
        if Assigned(FMenu) and FMenu.Header.Visible then
        begin
          HeaderRect := MakeRect(ScaleDIP(12.0, LPPI), CurY, Single(Width) - ScaleDIP(24.0, LPPI), ScaleDIP(48.0, LPPI));
          Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Sunken)), HeaderRect);

          // Header Title
          var HdrTitleRect := MakeRect(ScaleDIP(24.0, LPPI), CurY + ScaleDIP(6.0, LPPI), Single(Width) - ScaleDIP(48.0, LPPI), ScaleDIP(18.0, LPPI));
          Graphics.DrawString(FMenu.Header.Title, Length(FMenu.Header.Title), FontBold, HdrTitleRect, StrFmtNear,
            THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Ink)));

          // Subtitle / Status
          var HdrSubRect := MakeRect(ScaleDIP(24.0, LPPI), CurY + ScaleDIP(26.0, LPPI), Single(Width) - ScaleDIP(48.0, LPPI), ScaleDIP(16.0, LPPI));
          Graphics.DrawString(FMenu.Header.Subtitle, Length(FMenu.Header.Subtitle), FontSmall, HdrSubRect, StrFmtNear,
            THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.InkMuted)));

          // Breathing dot
          if FMenu.Header.HasBreathingDot and THbPerfTier.CanAnimate then
          begin
            Graphics.FillEllipse(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Success)),
              ScaleDIP(14.0, LPPI), CurY + ScaleDIP(11.0, LPPI), ScaleDIP(6.0, LPPI), ScaleDIP(6.0, LPPI));
          end
          else if FMenu.Header.HasBreathingDot then
          begin
            Graphics.FillEllipse(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.InkMuted)),
              ScaleDIP(14.0, LPPI), CurY + ScaleDIP(11.0, LPPI), ScaleDIP(6.0, LPPI), ScaleDIP(6.0, LPPI));
          end;

          CurY := CurY + ScaleDIP(54.0, LPPI);
        end;

        // 2. Menu Items
        if Assigned(FMenu) then
        begin
          for I := 0 to FMenu.Items.Count - 1 do
          begin
            Item := FMenu.Items[I];
            if Item.Kind = tikSeparator then
            begin
              var PenDiv := TGPPen.Create(ColorToARGB(Tokens.Border), 1.0);
              try
                Graphics.DrawLine(PenDiv, ScaleDIP(12.0, LPPI), CurY + ScaleDIP(4.0, LPPI), Single(Width) - ScaleDIP(12.0, LPPI), CurY + ScaleDIP(4.0, LPPI));
              finally
                PenDiv.Free;
              end;
              NativeRect := Rect(ScalePixels(12, LPPI), Trunc(CurY), Width - ScalePixels(12, LPPI), Trunc(CurY + ScaleDIP(9.0, LPPI)));
              FItemRects.Add(NativeRect);
              CurY := CurY + ScaleDIP(9.0, LPPI);
            end
            else
            begin
              ItemRect := MakeRect(ScaleDIP(8.0, LPPI), CurY, Single(Width) - ScaleDIP(16.0, LPPI), ScaleDIP(32.0, LPPI));
              NativeRect := Rect(ScalePixels(8, LPPI), Trunc(CurY), Width - ScalePixels(8, LPPI), Trunc(CurY + ScaleDIP(32.0, LPPI)));
              FItemRects.Add(NativeRect);

              // Hover effect
              if I = FHoverIndex then
              begin
                if Item.IsDestructive then
                  Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Danger, 30)), ItemRect)
                else
                  Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.SurfaceAlt)), ItemRect);
              end;

              // Checkbox indicator
              if Item.Kind = tikCheck then
              begin
                if Item.IsChecked then
                begin
                  var CheckStr: string := #$2713;
                  var CheckRect := MakeRect(ScaleDIP(12.0, LPPI), CurY, ScaleDIP(20.0, LPPI), ScaleDIP(32.0, LPPI));
                  Graphics.DrawString(CheckStr, Length(CheckStr), FontBold, CheckRect, StrFmtCenter,
                    THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Primary)));
                end;
              end;

              // Caption
              var CapRect := MakeRect(ScaleDIP(32.0, LPPI), CurY, Single(Width) - ScaleDIP(120.0, LPPI), ScaleDIP(32.0, LPPI));
              var FontToUse := FontNormal;
              if Item.IsDefault then
                FontToUse := FontBold;

              if Item.IsDestructive and (I = FHoverIndex) then
              begin
                Graphics.DrawString(Item.Caption, Length(Item.Caption), FontToUse, CapRect, StrFmtNear,
                  THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Danger)));
              end
              else
              begin
                Graphics.DrawString(Item.Caption, Length(Item.Caption), FontToUse, CapRect, StrFmtNear,
                  THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Ink)));
              end;

              // Shortcut Text
              if Item.ShortcutText <> '' then
              begin
                var ShortRect := MakeRect(Single(Width) - ScaleDIP(100.0, LPPI), CurY, ScaleDIP(86.0, LPPI), ScaleDIP(32.0, LPPI));
                Graphics.DrawString(Item.ShortcutText, Length(Item.ShortcutText), FontSmall, ShortRect, StrFmtFar,
                  THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.InkMuted)));
              end;

              CurY := CurY + ScaleDIP(32.0, LPPI);
            end;
          end;
        end;

      finally
        StrFmtCenter.Free;
        StrFmtFar.Free;
        StrFmtNear.Free;
        FontSmall.Free;
        FontBold.Free;
        FontNormal.Free;
      end;
    finally
      FontFamily.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

{ THbTrayMenu }

constructor THbTrayMenu.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FItems := TObjectList<THbTrayMenuItem>.Create(True);
  FHeader.Visible := False;
end;

destructor THbTrayMenu.Destroy;
begin
  FForm.Free;
  FItems.Free;
  inherited;
end;

procedure THbTrayMenu.EnsureForm;
begin
  if not Assigned(FForm) then
  begin
    FForm := THbTrayMenuForm.CreateNew(nil);
    FForm.Menu := Self;
  end;
end;

procedure THbTrayMenu.SetHeader(const ATitle, ASubtitle, AVersion: string; ATone: THbBadgeTone; AHasDot: Boolean);
begin
  FHeader.Title := ATitle;
  FHeader.Subtitle := ASubtitle;
  FHeader.VersionText := AVersion;
  FHeader.Tone := ATone;
  FHeader.HasBreathingDot := AHasDot;
  FHeader.Visible := True;
end;

function THbTrayMenu.AddItem(const ACaption: string; AOnClick: TNotifyEvent; const AShortcut: string; AIsDefault: Boolean): THbTrayMenuItem;
begin
  Result := THbTrayMenuItem.Create;
  Result.Caption := ACaption;
  Result.OnClick := AOnClick;
  Result.ShortcutText := AShortcut;
  Result.IsDefault := AIsDefault;
  FItems.Add(Result);
end;

function THbTrayMenu.AddCheckItem(const ACaption: string; AOnClick: TNotifyEvent; AIsChecked: Boolean): THbTrayMenuItem;
begin
  Result := THbTrayMenuItem.Create;
  Result.Caption := ACaption;
  Result.Kind := tikCheck;
  Result.OnClick := AOnClick;
  Result.IsChecked := AIsChecked;
  FItems.Add(Result);
end;

function THbTrayMenu.AddSeparator: THbTrayMenuItem;
begin
  Result := THbTrayMenuItem.Create;
  Result.Kind := tikSeparator;
  FItems.Add(Result);
end;

function THbTrayMenu.AddDestructiveItem(const ACaption: string; AOnClick: TNotifyEvent): THbTrayMenuItem;
begin
  Result := THbTrayMenuItem.Create;
  Result.Caption := ACaption;
  Result.OnClick := AOnClick;
  Result.IsDestructive := True;
  FItems.Add(Result);
end;

procedure THbTrayMenu.Clear;
begin
  FItems.Clear;
end;

procedure THbTrayMenu.Popup(X, Y: Integer);
begin
  EnsureForm;
  FForm.PopupAt(X, Y);
end;

procedure THbTrayMenu.PopupAtTray;
var
  P: TPoint;
begin
  GetCursorPos(P);
  Popup(P.X, P.Y);
end;

{ THbTrayIcon }

constructor THbTrayIcon.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FTrayIcon := TTrayIcon.Create(Self);
  FTrayIcon.OnMouseUp := OnTrayMouseUp;
  FTrayIcon.OnDblClick := OnTrayDblClick;
  FMenu := THbTrayMenu.Create(Self);
  FBaseIcon := TIcon.Create;
  FOverlayIcon := TIcon.Create;
  FToolTipLines := TStringList.Create;
  FToolTipLines.OnChange := OnToolTipLinesChanged;
  FBadgeCount := 0;
  FBadgeSeverity := tbsNone;
  FBreathingDot := False;
  FBreathPhase := 0;
  FBreathHandle := 0;
  FClickDebounceMs := 220;
  FPendingLeftClick := False;
  FPendingLeftClickTick := 0;
  FClickDebounceHandle := 0;
end;

destructor THbTrayIcon.Destroy;
begin
  ReleaseClickDebounceSubscription;
  ReleaseBreathSubscription;
  FreeAndNil(FToolTipLines);
  FreeAndNil(FOverlayIcon);
  FreeAndNil(FBaseIcon);
  inherited;
end;

function THbTrayIcon.ResolveTrayPPI: Integer;
var
  TrayWnd: HWND;
  Mon: TMonitor;
begin
  // Prefer the notification-area window DPI; then MainForm monitor; never PrimaryMonitor-only.
  TrayWnd := FindWindow('Shell_TrayWnd', nil);
  Result := QueryWindowPPI(TrayWnd);
  if Result >= 96 then
    Exit;
  if (Application <> nil) and (Application.MainForm <> nil) then
  begin
    if Application.MainForm.HandleAllocated then
    begin
      Result := QueryWindowPPI(Application.MainForm.Handle);
      if Result >= 96 then
        Exit;
    end;
    Mon := Application.MainForm.Monitor;
    if (Mon <> nil) and (Mon.PixelsPerInch > 0) then
      Exit(Mon.PixelsPerInch);
  end;
  Result := 96;
end;

procedure THbTrayIcon.UpdateHintText;
var
  Summary: string;
  Extra: string;
begin
  if FBadgeCount > 0 then
    Summary := Format('%s (%d 条新通知)', [FBaseToolTip, FBadgeCount])
  else
    Summary := FBaseToolTip;

  if (FToolTipLines <> nil) and (FToolTipLines.Count > 0) then
  begin
    Extra := TrimRight(FToolTipLines.Text);
    if Extra <> '' then
    begin
      if Summary <> '' then
        Summary := Summary + sLineBreak + Extra
      else
        Summary := Extra;
    end;
  end;
  FTrayIcon.Hint := Summary;
end;

class function THbTrayIcon.CountAccentPixels(ABmp: TBitmap): Integer;
var
  X, Y: Integer;
  Line: PByteArray;
  B, G, R, A: Byte;
begin
  Result := 0;
  if (ABmp = nil) or (ABmp.Empty) then
    Exit;
  ABmp.PixelFormat := pf32bit;
  for Y := 0 to ABmp.Height - 1 do
  begin
    Line := ABmp.ScanLine[Y];
    for X := 0 to ABmp.Width - 1 do
    begin
      B := Line[X * 4 + 0];
      G := Line[X * 4 + 1];
      R := Line[X * 4 + 2];
      A := Line[X * 4 + 3];
      // Accent = reddish badge/dot. GDI bitmaps may keep A=0; RGB gate is enough.
      if (R > 160) and (R > G + 40) and (R > B + 40) and ((A = 0) or (A > 120)) then
        Inc(Result);
    end;
  end;
end;

class function THbTrayIcon.RenderOverlayBitmap(ABase: TIcon; ABadgeCount: Integer;
  ABreathingDot: Boolean; ABreathPhase: Single; APPI: Integer): TBitmap;
begin
  Result := RenderOverlayBitmap(ABase, ABadgeCount, tbsNone, ABreathingDot, ABreathPhase, APPI);
end;

class function THbTrayIcon.RenderOverlayBitmap(ABase: TIcon; ABadgeCount: Integer;
  ASeverity: THbTrayBadgeSeverity; ABreathingDot: Boolean; ABreathPhase: Single;
  APPI: Integer): TBitmap;
var
  Size: Integer;
  Graphics: TGPGraphics;
  Brush: TGPSolidBrush;
  Pen: TGPPen;
  Cx, Cy, Radius, AlphaScale: Single;
  BadgeText: string;
  FontFamily: TGPFontFamily;
  Font: TGPFont;
  Format: TGPStringFormat;
  TextBrush: TGPSolidBrush;
  Layout: TGPRectF;
  IconBmp: TBitmap;
  DotR, DotG, DotB: Byte;
begin
  if APPI <= 0 then
    APPI := 96;
  Size := Max(16, ScalePixels(16, APPI));
  Result := TBitmap.Create;
  Result.PixelFormat := pf32bit;
  Result.SetSize(Size, Size);
  Result.Canvas.Brush.Color := clNone;
  Result.Canvas.FillRect(Rect(0, 0, Size, Size));

  case ASeverity of
    tbsInfo:  begin DotR := 37;  DotG := 99;  DotB := 235; end;
    tbsWarn:  begin DotR := 230; DotG := 148; DotB := 20;  end;
  else
    // tbsNone / tbsError preserve high-visibility red accent expected by badge tests.
    DotR := 220; DotG := 50; DotB := 40;
  end;

  IconBmp := TBitmap.Create;
  try
    IconBmp.PixelFormat := pf32bit;
    IconBmp.SetSize(Size, Size);
    IconBmp.Canvas.Brush.Color := clNone;
    IconBmp.Canvas.FillRect(Rect(0, 0, Size, Size));
    if (ABase <> nil) and not ABase.Empty then
      IconBmp.Canvas.Draw((Size - ABase.Width) div 2, (Size - ABase.Height) div 2, ABase)
    else
    begin
      IconBmp.Canvas.Brush.Color := clNavy;
      IconBmp.Canvas.Ellipse(2, 2, Size - 2, Size - 2);
    end;
    Result.Canvas.Draw(0, 0, IconBmp);
  finally
    IconBmp.Free;
  end;

  Graphics := TGPGraphics.Create(Result.Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintAntiAliasGridFit);

    if ABadgeCount > 0 then
    begin
      Radius := ScaleDIP(5.5, APPI);
      Cx := Size - Radius - ScaleDIP(1.0, APPI);
      Cy := Radius + ScaleDIP(1.0, APPI);
      Brush := TGPSolidBrush.Create(MakeColor(235, DotR, DotG, DotB));
      try
        Graphics.FillEllipse(Brush, Cx - Radius, Cy - Radius, Radius * 2, Radius * 2);
      finally
        Brush.Free;
      end;
      Pen := TGPPen.Create(MakeColor(220, 255, 255, 255), ScaleDIP(1.0, APPI));
      try
        Graphics.DrawEllipse(Pen, Cx - Radius, Cy - Radius, Radius * 2, Radius * 2);
      finally
        Pen.Free;
      end;
      if ABadgeCount > 99 then
        BadgeText := '99+'
      else
        BadgeText := IntToStr(ABadgeCount);
      FontFamily := TGPFontFamily.Create(THbTheme.GetDefaultFontFamily);
      Font := TGPFont.Create(FontFamily, ScaleDIP(7.0, APPI), FontStyleBold, UnitPixel);
      Format := TGPStringFormat.Create;
      TextBrush := TGPSolidBrush.Create(MakeColor(255, 255, 255, 255));
      try
        Format.SetAlignment(StringAlignmentCenter);
        Format.SetLineAlignment(StringAlignmentCenter);
        Layout := MakeRect(Cx - Radius, Cy - Radius, Radius * 2, Radius * 2);
        Graphics.DrawString(BadgeText, -1, Font, Layout, Format, TextBrush);
      finally
        TextBrush.Free;
        Format.Free;
        Font.Free;
        FontFamily.Free;
      end;
    end
    else if ABreathingDot or (ASeverity <> tbsNone) then
    begin
      if ABreathingDot then
      begin
        AlphaScale := 0.45 + 0.55 * (0.5 + 0.5 * Sin(ABreathPhase));
        Radius := ScaleDIP(3.2, APPI) * (0.85 + 0.15 * Sin(ABreathPhase));
      end
      else
      begin
        AlphaScale := 1.0;
        Radius := ScaleDIP(3.4, APPI);
      end;
      Cx := Size - Radius - ScaleDIP(1.5, APPI);
      Cy := Radius + ScaleDIP(1.5, APPI);
      Brush := TGPSolidBrush.Create(MakeColor(Byte(Round(235 * AlphaScale)), DotR, DotG, DotB));
      try
        Graphics.FillEllipse(Brush, Cx - Radius, Cy - Radius, Radius * 2, Radius * 2);
      finally
        Brush.Free;
      end;
    end;
  finally
    Graphics.Free;
  end;
end;

procedure THbTrayIcon.ApplyOverlayIcon;
var
  Bmp: TBitmap;
  Images: TImageList;
begin
  if FTrayIcon = nil then
    Exit;
  if (FBadgeCount <= 0) and (not FBreathingDot) and (FBadgeSeverity = tbsNone) then
  begin
    FOverlayIcon.Assign(nil);
    if (FBaseIcon <> nil) and not FBaseIcon.Empty then
      FTrayIcon.Icon.Assign(FBaseIcon)
    else if FTrayIcon.Icon <> nil then
      FTrayIcon.Icon.Assign(nil);
    Exit;
  end;

  Bmp := RenderOverlayBitmap(FBaseIcon, FBadgeCount, FBadgeSeverity, FBreathingDot, FBreathPhase, ResolveTrayPPI);
  try
    Images := TImageList.CreateSize(Bmp.Width, Bmp.Height);
    try
      Images.ColorDepth := cd32Bit;
      Images.Add(Bmp, nil);
      // Release previous overlay handle before acquiring a new HICON to avoid GDI/USER drift.
      FOverlayIcon.Assign(nil);
      Images.GetIcon(0, FOverlayIcon);
      FTrayIcon.Icon.Assign(FOverlayIcon);
    finally
      Images.Free;
    end;
  finally
    Bmp.Free;
  end;
end;

procedure THbTrayIcon.EnsureBreathSubscription;
begin
  if FBreathHandle <> 0 then
    Exit;
  if TThread.Current.ThreadID <> MainThreadID then
    Exit;
  FBreathHandle := THbAnimationScheduler.Instance.Subscribe(OnBreathTick, 33.0);
end;

procedure THbTrayIcon.ReleaseBreathSubscription;
begin
  if FBreathHandle = 0 then
    Exit;
  if TThread.Current.ThreadID = MainThreadID then
    THbAnimationScheduler.Instance.Unsubscribe(FBreathHandle);
  FBreathHandle := 0;
end;

procedure THbTrayIcon.OnBreathTick(ADeltaMs: Double);
begin
  FBreathPhase := FBreathPhase + Single(ADeltaMs / 450.0);
  if FBreathPhase > (Pi * 2) then
    FBreathPhase := FBreathPhase - Pi * 2;
  ApplyOverlayIcon;
end;

function THbTrayIcon.GetActive: Boolean;
begin
  Result := FTrayIcon.Visible;
end;

procedure THbTrayIcon.SetActive(Value: Boolean);
begin
  FTrayIcon.Visible := Value;
  if Value then
    ApplyOverlayIcon;
end;

function THbTrayIcon.GetIcon: TIcon;
begin
  Result := FBaseIcon;
end;

procedure THbTrayIcon.SetIcon(Value: TIcon);
begin
  if Value <> nil then
    FBaseIcon.Assign(Value)
  else
    FBaseIcon.Assign(nil);
  ApplyOverlayIcon;
end;

function THbTrayIcon.GetToolTip: string;
begin
  Result := FTrayIcon.Hint;
end;

procedure THbTrayIcon.SetToolTip(const Value: string);
begin
  FBaseToolTip := Value;
  UpdateHintText;
end;

procedure THbTrayIcon.SetBadgeCount(Value: Integer);
begin
  if Value < 0 then
    Value := 0;
  if FBadgeCount = Value then
    Exit;
  FBadgeCount := Value;
  UpdateHintText;
  // Badge overlay wins over breath animation when count > 0.
  if (FBadgeCount > 0) and FBreathingDot then
    ReleaseBreathSubscription
  else if (FBadgeCount = 0) and FBreathingDot then
    EnsureBreathSubscription;
  ApplyOverlayIcon;
end;

procedure THbTrayIcon.SetBadgeSeverity(Value: THbTrayBadgeSeverity);
begin
  if FBadgeSeverity = Value then
    Exit;
  FBadgeSeverity := Value;
  ApplyOverlayIcon;
end;

function THbTrayIcon.GetToolTipLines: TStrings;
begin
  Result := FToolTipLines;
end;

procedure THbTrayIcon.OnToolTipLinesChanged(Sender: TObject);
begin
  UpdateHintText;
end;

procedure THbTrayIcon.SetBreathingDot(Value: Boolean);
begin
  if FBreathingDot = Value then
    Exit;
  FBreathingDot := Value;
  if FBreathingDot and (FBadgeCount = 0) then
    EnsureBreathSubscription
  else
    ReleaseBreathSubscription;
  ApplyOverlayIcon;
end;

procedure THbTrayIcon.EnsureClickDebounceSubscription;
begin
  if FClickDebounceHandle <> 0 then
    Exit;
  if TThread.Current.ThreadID <> MainThreadID then
    Exit;
  FClickDebounceHandle := THbAnimationScheduler.Instance.Subscribe(OnClickDebounceTick, 25.0);
end;

procedure THbTrayIcon.ReleaseClickDebounceSubscription;
begin
  if FClickDebounceHandle = 0 then
    Exit;
  if TThread.Current.ThreadID = MainThreadID then
    THbAnimationScheduler.Instance.Unsubscribe(FClickDebounceHandle);
  FClickDebounceHandle := 0;
end;

procedure THbTrayIcon.OnClickDebounceTick(ADeltaMs: Double);
begin
  if not FPendingLeftClick then
  begin
    ReleaseClickDebounceSubscription;
    Exit;
  end;
  if Int64(GetTickCount64 - FPendingLeftClickTick) >= Max(0, FClickDebounceMs) then
  begin
    FPendingLeftClick := False;
    ReleaseClickDebounceSubscription;
    if Assigned(FOnLeftClick) then
      FOnLeftClick(Self);
  end;
end;

procedure THbTrayIcon.ShowBalloonHint(const ATitle, AMessage: string; AIcon: TBalloonFlags; ATimeoutMs: Integer);
begin
  FTrayIcon.BalloonTitle := ATitle;
  FTrayIcon.BalloonHint := AMessage;
  FTrayIcon.BalloonFlags := AIcon;
  FTrayIcon.BalloonTimeout := ATimeoutMs;
  FTrayIcon.ShowBalloonHint;
end;

procedure THbTrayIcon.OnTrayMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if Button = mbRight then
    FMenu.PopupAtTray
  else if Button = mbLeft then
  begin
    if not Assigned(FOnLeftClick) then
      Exit;
    // Debounce left-click only when a double-click handler is also wired so single-click stays instant otherwise.
    if (not Assigned(FOnDblClick)) or (FClickDebounceMs <= 0) then
      FOnLeftClick(Self)
    else
    begin
      FPendingLeftClick := True;
      FPendingLeftClickTick := GetTickCount64;
      EnsureClickDebounceSubscription;
    end;
  end;
end;

procedure THbTrayIcon.OnTrayDblClick(Sender: TObject);
begin
  FPendingLeftClick := False;
  ReleaseClickDebounceSubscription;
  if Assigned(FOnDblClick) then
    FOnDblClick(Self)
  else if Assigned(Application.MainForm) then
  begin
    if Application.MainForm.Visible then
      Application.MainForm.Hide
    else
    begin
      Application.MainForm.Show;
      Application.MainForm.BringToFront;
    end;
  end;
end;

end.
