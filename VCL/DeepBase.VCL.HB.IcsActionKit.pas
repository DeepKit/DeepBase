{ ============================================================================
  DeepBase.VCL.HB.IcsActionKit - Three-Anchored Action Bar, Multi-Scenario
                                 Preview Box & Zero-Placebo Control Scanner

  Description: Pure GDI+ anti-aliased 96-DPI float-DIP THbCustomControl widgets
               (ZERO TPanel, ZERO TTimer, ZERO Screen.PixelsPerInch, ZERO GDI
               RoundRect/Ellipse). Enforces 05docs/16 §2.3, §4.1-§4.3 and
               05docs/15 §3.1 #4.
  ============================================================================ }

unit DeepBase.VCL.HB.IcsActionKit;

{$WARN IMPLICIT_STRING_CAST OFF}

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
  Vcl.StdCtrls,
  DeepBase.EHAI.Types,
  DeepBase.HB.Core,
  DeepBase.HB.DataState.Types,
  DeepBase.ICS.Contracts,
  DeepBase.ICS.Kit,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Gate,
  DeepBase.VCL.HB.StatusStrip,
  DeepBase.VCL.HB.IcsWidgets;

type
  TIcsAssistanceModeEvent = procedure(Sender: TObject;
    AMode: TUserAssistanceMode) of object;
  TIcsTweakChangeEvent = procedure(Sender: TObject; const ATweakId: string;
    ANewValue: Double; AScope: TIcsTweakScope) of object;
  TIcsStretchConfirmEvent = procedure(Sender: TObject; const ATweakId: string;
    AAffectedAdditional: Integer) of object;

  TIcsPlaceboFinding = record
    ControlName: string;
    ControlClass: string;
    Reason: string;
    class function Create(const AName, AClass,
      AReason: string): TIcsPlaceboFinding; static;
  end;

  IHbPlaceboAuditable = interface
    ['{D74C38B2-6F19-4A8E-9D05-2E8C74A1B930}']
    procedure CollectPlaceboFindings(AList: TList<TIcsPlaceboFinding>);
  end;

  /// <summary>
  /// Three-anchored zero-displacement action bar: right-edge PrimaryActionRect
  /// never shifts when alignment cues or offline/no-Key banners toggle.
  /// Includes one-click uamPureTool switch and 600ms anti-misclick grace.
  /// </summary>
  THbIcsAnchoredActionBar = class(THbCustomControl, IHbPlaceboAuditable)
  private
    FHeightDip: Single;
    FGuard: TIcsAnchoredActionGuard;
    FAssistanceMode: TUserAssistanceMode;
    FLastNonPureMode: TUserAssistanceMode;
    FConnectivity: TIcsHonestConnectivityBanner;
    FAlignCueText: string;
    FHoverId: Integer;   // 0=none, 1=primary, 2=puretool
    FPressedId: Integer;
    FHasPendingRebind: Boolean;
    FPendingActionId: string;
    FPendingCaption: string;
    FPendingStage: TEhaiExecutionStage;
    FPendingConfirmed: Boolean;
    FOnPrimaryClick: TNotifyEvent;
    FOnAssistanceModeChanged: TIcsAssistanceModeEvent;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
    procedure CalcRects(out APrimaryR, APureR: TRect);
    function HitTestId(X, Y: Integer): Integer;
    procedure DrawPill(G: TGPGraphics; const AR: TRect; ARadius: Single;
      ABg, ABorder, AText: TAlphaColor; const ACaption: string; AFont: TGPFont;
      AEnabled, AFocused: Boolean; AId: Integer; AFocusRing: TAlphaColor);
  protected
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure ThemeChanged; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure SetPrimaryAction(const AActionId, ACaption: string;
      AStage: TEhaiExecutionStage; AHumanConfirmed: Boolean = False;
      ANowTickMs: UInt64 = 0);
    function TryRebindPrimaryAction(const AActionId, ACaption: string;
      AStage: TEhaiExecutionStage; ANowTickMs: UInt64;
      out ARejectReason: string; AHumanConfirmed: Boolean = False): Boolean;
    procedure UpdateAsyncSafetyState(AIsSafe: Boolean; APendingCount: Integer;
      const ABlockReason: string; ANowTickMs: UInt64 = 0);
    procedure SetAlignmentCue(const ACueText: string);
    procedure SetConnectivityState(AState: TIcsConnectivityState;
      const ADeterministicScope: string = ''; const AAiScope: string = '');
    procedure SetAssistanceMode(AMode: TUserAssistanceMode);
    procedure TogglePureToolMode;
    function PrimaryActionRect: TRect;
    function PureToolToggleRect: TRect;
    function SimulatePointerMove(X, Y: Integer; ANowTickMs: UInt64): Boolean;
    function FlushDeferredLayout(ANowTickMs: UInt64 = 0): Boolean;
    function SimulatePrimaryClick: Boolean;
    function SimulatePureToolClick: Boolean;
    function IsPrimarySafeToExecute: Boolean;
    function CurrentStatusNote: string;
    procedure CollectPlaceboFindings(AList: TList<TIcsPlaceboFinding>);
    property Guard: TIcsAnchoredActionGuard read FGuard;
    property AssistanceMode: TUserAssistanceMode read FAssistanceMode;
    property Connectivity: TIcsHonestConnectivityBanner read FConnectivity;
    property HeightDip: Single read FHeightDip;
  published
    property Align; property Anchors; property Enabled; property Visible;
    property TabStop;
    property OnPrimaryClick: TNotifyEvent read FOnPrimaryClick write FOnPrimaryClick;
    property OnAssistanceModeChanged: TIcsAssistanceModeEvent
      read FOnAssistanceModeChanged write FOnAssistanceModeChanged;
  end;

  /// <summary>
  /// Multi-scenario zero-side-effect preview box with mandatory non-collapsible
  /// blind-spot headline, esRule vs esAI visual separation, inline L1 tweak
  /// handles ([-]/[+]), and non-blocking L2 stretch + Undo capsule.
  /// </summary>
  THbIcsMultiScenarioPreviewBox = class(THbCustomControl, IHbPlaceboAuditable)
  private
    FModel: TIcsMultiScenarioPreviewModel;
    FEvaluator: TIcsPurePreviewEvaluator;
    FEnvFrame: TIcsPreviewEnvFrame;
    FHasEnvFrame: Boolean;
    FHeaderDip, FRowDip, FTweakDip, FCapsuleDip, FPadDip: Single;
    FHoverHit: Integer;
    FPressedHit: Integer;
    FOnTweakChanged: TIcsTweakChangeEvent;
    FOnStretchConfirmed: TIcsStretchConfirmEvent;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
    procedure SyncHeightToMetrics(ANewPPI: Integer);
    function HitTestHandle(X, Y: Integer; out AIsPlus: Boolean): Integer;
    function CalcCapsuleRects(out AStretchR, AUndoR: TRect): Boolean;
    function CalcTweakRects(AIndex: Integer; out AMinusR, APlusR: TRect): TRect;
    procedure DrawMiniBtn(G: TGPGraphics; const AR: TRect; const ACaption: string;
      AFont: TGPFont; ABg, ABorder, AInk: TAlphaColor; AEnabled: Boolean;
      AHitId: Integer);
  protected
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure ThemeChanged; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure SetPreviewData(const AModel: TIcsMultiScenarioPreviewModel;
      const AEvaluator: TIcsPurePreviewEvaluator = nil);
    procedure SetEnvFrame(const AFrame: TIcsPreviewEnvFrame);
    function MandatoryHeadlineText: string;
    function SimulateTweakStep(const ATweakId: string; ASign: Integer): Boolean;
    function SimulateUndoLastTweak: Boolean;
    function SimulateConfirmStretchL2(AUserConfirmed: Boolean = True): Boolean;
    procedure CollectPlaceboFindings(AList: TList<TIcsPlaceboFinding>);
    property Model: TIcsMultiScenarioPreviewModel read FModel;
    property HasEnvFrame: Boolean read FHasEnvFrame;
  published
    property Align; property Anchors; property Enabled; property Visible;
    property OnTweakChanged: TIcsTweakChangeEvent
      read FOnTweakChanged write FOnTweakChanged;
    property OnStretchConfirmed: TIcsStretchConfirmEvent
      read FOnStretchConfirmed write FOnStretchConfirmed;
  end;

function ScanIcsPlaceboControls(ARoot: TWinControl): TArray<TIcsPlaceboFinding>;

implementation

{ TIcsPlaceboFinding }

class function TIcsPlaceboFinding.Create(const AName, AClass,
  AReason: string): TIcsPlaceboFinding;
begin
  Result.ControlName := AName;
  Result.ControlClass := AClass;
  Result.Reason := AReason;
end;

function ControlDisplayName(ACtrl: TControl): string;
begin
  if ACtrl = nil then Exit('');
  if Trim(ACtrl.Name) <> '' then Result := ACtrl.Name
  else Result := '<unnamed>';
end;

{ THbIcsAnchoredActionBar }

constructor THbIcsAnchoredActionBar.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  DoubleBuffered := True;
  TabStop := True;
  FHeightDip := 56.0;
  FGuard := Default(TIcsAnchoredActionGuard);
  FGuard.PrimaryCaption := '继续';
  FGuard.PrimaryStage := eesExploratory;
  FGuard.IsSafeToExecute := True;
  FGuard.HoverGraceMs := ICS_DEFAULT_HOVER_GRACE_MS;
  FAssistanceMode := uamFullCoShaping;
  FLastNonPureMode := uamFullCoShaping;
  FConnectivity := TIcsHonestConnectivityBanner.Build(icsOnlineReady, '', '');
  FHoverId := 0;
  FPressedId := 0;
  Width := 720;
  Height := ScalePixels(FHeightDip);
end;

procedure THbIcsAnchoredActionBar.UpdateDpiMetrics(ANewPPI: Integer);
begin
  inherited UpdateDpiMetrics(ANewPPI);
  Height := Max(40, Round(FHeightDip * (Max(96, ANewPPI) / 96.0)));
  Invalidate;
end;

procedure THbIcsAnchoredActionBar.ThemeChanged;
begin
  inherited ThemeChanged;
  Invalidate;
end;

procedure THbIcsAnchoredActionBar.CalcRects(out APrimaryR, APureR: TRect);
var
  PadX, BtnH, PrimW, PureW, Gap, TopY: Integer;
begin
  PadX := ScalePixels(12);
  BtnH := ScalePixels(30);
  PrimW := ScalePixels(124);
  PureW := ScalePixels(128);
  Gap := ScalePixels(8);
  TopY := (Height - BtnH) div 2;
  // Geometric anchor: right edge pinned strictly to Width - PadX regardless of cues.
  APrimaryR := Rect(Width - PadX - PrimW, TopY, Width - PadX, TopY + BtnH);
  APureR := Rect(APrimaryR.Left - Gap - PureW, TopY, APrimaryR.Left - Gap, TopY + BtnH);
end;

function THbIcsAnchoredActionBar.PrimaryActionRect: TRect;
var
  Dummy: TRect;
begin
  CalcRects(Result, Dummy);
end;

function THbIcsAnchoredActionBar.PureToolToggleRect: TRect;
var
  Dummy: TRect;
begin
  CalcRects(Dummy, Result);
end;

function THbIcsAnchoredActionBar.HitTestId(X, Y: Integer): Integer;
var
  PrimR, PureR: TRect;
  Pt: TPoint;
begin
  CalcRects(PrimR, PureR);
  Pt := Point(X, Y);
  if Enabled and FGuard.IsSafeToExecute and PtInRect(PrimR, Pt) then Exit(1);
  if Enabled and PtInRect(PureR, Pt) then Exit(2);
  Result := 0;
end;

procedure THbIcsAnchoredActionBar.SetPrimaryAction(const AActionId,
  ACaption: string; AStage: TEhaiExecutionStage; AHumanConfirmed: Boolean;
  ANowTickMs: UInt64);
var
  Tick: UInt64;
  Reject, CleanId: string;
begin
  CleanId := Trim(AActionId);
  if CleanId = '' then
    Exit;
  if not FGuard.IsBound then
  begin
    // Initial bind preserves safety, pending counts, and pointer grace state.
    FGuard.PrimaryActionId := CleanId;
    FGuard.PrimaryCaption := ACaption;
    FGuard.PrimaryStage := AStage;
    FGuard.IsBound := True;
    Invalidate;
    Exit;
  end;
  if ANowTickMs > 0 then
    Tick := ANowTickMs
  else
    Tick := GetTickCount64;
  if TryRebindPrimaryAction(CleanId, ACaption, AStage, Tick, Reject, AHumanConfirmed) then
    Invalidate;
end;

function THbIcsAnchoredActionBar.TryRebindPrimaryAction(const AActionId,
  ACaption: string; AStage: TEhaiExecutionStage; ANowTickMs: UInt64;
  out ARejectReason: string; AHumanConfirmed: Boolean): Boolean;
begin
  Result := FGuard.TryRebindPrimaryAction(AActionId, ACaption, AStage,
    ANowTickMs, ARejectReason, AHumanConfirmed);
  if Result then
  begin
    FHasPendingRebind := False;
    Invalidate;
  end
  else if ARejectReason = 'ANTI_MISCLICK_GRACE_ACTIVE' then
  begin
    FHasPendingRebind := True;
    FPendingActionId := Trim(AActionId);
    FPendingCaption := ACaption;
    FPendingStage := AStage;
    FPendingConfirmed := AHumanConfirmed;
  end;
end;

function THbIcsAnchoredActionBar.FlushDeferredLayout(ANowTickMs: UInt64): Boolean;
var
  Tick: UInt64;
  Reject: string;
begin
  if ANowTickMs > 0 then
    Tick := ANowTickMs
  else
    Tick := GetTickCount64;
  Result := FGuard.ConsumeDeferredLayoutIfAllowed(Tick);
  if not Result then
    Exit;
  if FHasPendingRebind then
  begin
    FHasPendingRebind := False;
    // Still enforces escalation rules on deferred application.
    FGuard.TryRebindPrimaryAction(FPendingActionId, FPendingCaption, FPendingStage,
      Tick, Reject, FPendingConfirmed);
  end;
  Invalidate;
end;

procedure THbIcsAnchoredActionBar.UpdateAsyncSafetyState(AIsSafe: Boolean;
  APendingCount: Integer; const ABlockReason: string; ANowTickMs: UInt64);
var
  Tick: UInt64;
begin
  if ANowTickMs > 0 then Tick := ANowTickMs else Tick := GetTickCount64;
  FGuard.UpdateAsyncSafety(AIsSafe, APendingCount, ABlockReason, Tick);
  Invalidate;
end;

procedure THbIcsAnchoredActionBar.SetAlignmentCue(const ACueText: string);
begin
  FAlignCueText := Trim(ACueText);
  Invalidate;
end;

procedure THbIcsAnchoredActionBar.SetConnectivityState(
  AState: TIcsConnectivityState; const ADeterministicScope, AAiScope: string);
begin
  FConnectivity := TIcsHonestConnectivityBanner.Build(AState,
    ADeterministicScope, AAiScope);
  Invalidate;
end;

procedure THbIcsAnchoredActionBar.SetAssistanceMode(AMode: TUserAssistanceMode);
begin
  if FAssistanceMode = AMode then Exit;
  if FAssistanceMode <> uamPureTool then
    FLastNonPureMode := FAssistanceMode;
  FAssistanceMode := AMode;
  if Assigned(FOnAssistanceModeChanged) then
    FOnAssistanceModeChanged(Self, FAssistanceMode);
  Invalidate;
end;

procedure THbIcsAnchoredActionBar.TogglePureToolMode;
begin
  if FAssistanceMode = uamPureTool then
    SetAssistanceMode(FLastNonPureMode)
  else
    SetAssistanceMode(uamPureTool);
end;

function THbIcsAnchoredActionBar.SimulatePointerMove(X, Y: Integer;
  ANowTickMs: UInt64): Boolean;
var
  PrimR, PureR: TRect;
  OverPrimary: Boolean;
begin
  CalcRects(PrimR, PureR);
  OverPrimary := PtInRect(PrimR, Point(X, Y));
  FGuard.RecordPointerState(OverPrimary, ANowTickMs);
  if not OverPrimary then
    FlushDeferredLayout(ANowTickMs);
  Result := OverPrimary;
end;

function THbIcsAnchoredActionBar.SimulatePrimaryClick: Boolean;
begin
  if (not Enabled) or (not FGuard.IsSafeToExecute) then Exit(False);
  if Assigned(FOnPrimaryClick) then
  begin
    FOnPrimaryClick(Self);
    Exit(True);
  end;
  Result := False;
end;

function THbIcsAnchoredActionBar.SimulatePureToolClick: Boolean;
begin
  if not Enabled then Exit(False);
  TogglePureToolMode;
  Result := True;
end;

function THbIcsAnchoredActionBar.IsPrimarySafeToExecute: Boolean;
begin
  Result := FGuard.IsSafeToExecute;
end;

function THbIcsAnchoredActionBar.CurrentStatusNote: string;
begin
  if FConnectivity.IsNoticeVisible then
    Exit(FConnectivity.FormatBannerText);
  if FGuard.EffectiveStatusNote <> '' then
    Exit(FGuard.EffectiveStatusNote);
  if FAssistanceMode = uamPureTool then
    Exit('纯工具直控态 · 0 AI / 0 自动重排');
  Result := FAlignCueText;
end;

procedure THbIcsAnchoredActionBar.CollectPlaceboFindings(
  AList: TList<TIcsPlaceboFinding>);
begin
  if not Assigned(FOnPrimaryClick) then
    AList.Add(TIcsPlaceboFinding.Create(ControlDisplayName(Self), ClassName,
      'OnPrimaryClick is not bound'));
end;

procedure THbIcsAnchoredActionBar.CMMouseLeave(var Message: TMessage);
var
  Tick: UInt64;
begin
  inherited;
  Tick := GetTickCount64;
  FGuard.RecordPointerState(False, Tick);
  FlushDeferredLayout(Tick);
  if FHoverId <> 0 then
  begin
    FHoverId := 0;
    Cursor := crDefault;
    Invalidate;
  end;
end;

procedure THbIcsAnchoredActionBar.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  Hit: Integer;
begin
  inherited;
  SimulatePointerMove(X, Y, GetTickCount64);
  Hit := HitTestId(X, Y);
  if Hit <> 0 then Cursor := crHandPoint else Cursor := crDefault;
  if Hit <> FHoverId then
  begin
    FHoverId := Hit;
    Invalidate;
  end;
end;

procedure THbIcsAnchoredActionBar.MouseDown(Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if Button <> mbLeft then Exit;
  FPressedId := HitTestId(X, Y);
  Invalidate;
end;

procedure THbIcsAnchoredActionBar.MouseUp(Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  Hit: Integer;
begin
  inherited;
  if Button <> mbLeft then Exit;
  Hit := HitTestId(X, Y);
  if (Hit > 0) and (Hit = FPressedId) then
  begin
    if Hit = 1 then SimulatePrimaryClick
    else if Hit = 2 then SimulatePureToolClick;
  end;
  FPressedId := 0;
  Invalidate;
end;

procedure THbIcsAnchoredActionBar.DrawPill(G: TGPGraphics; const AR: TRect;
  ARadius: Single; ABg, ABorder, AText: TAlphaColor; const ACaption: string;
  AFont: TGPFont; AEnabled, AFocused: Boolean; AId: Integer;
  AFocusRing: TAlphaColor);
var
  Alpha: Byte;
  EffBg, EffBorder: TAlphaColor;
  LR: TGPRectF;
  Path: TGPGraphicsPath;
begin
  if AEnabled then Alpha := 255 else Alpha := 102;
  EffBg := ABg;
  if AEnabled and (FPressedId = AId) then EffBg := BlendAlphaColor(ABg, AText, 0.14)
  else if AEnabled and (FHoverId = AId) then EffBg := BlendAlphaColor(ABg, AText, 0.08);
  EffBorder := ABorder;
  if AEnabled and AFocused then EffBorder := AFocusRing;
  LR := MakeRect(Single(AR.Left) + 0.5, Single(AR.Top) + 0.5,
    Max(1.0, Single(AR.Width) - 1.0), Max(1.0, Single(AR.Height) - 1.0));
  Path := HbCreateRoundRectPath(LR, ARadius);
  try
    G.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(EffBg, Alpha)), Path);
    G.DrawPath(THbGdiPlusScratchpad.Pen(HbColorToARGB(EffBorder, Alpha), 1.0), Path);
  finally
    Path.Free;
  end;
  G.DrawString(PWideChar(ACaption), Length(ACaption), AFont, LR,
    THbGdiPlusScratchpad.StringFormatCenter,
    THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(AText, Alpha)));
end;

procedure THbIcsAnchoredActionBar.Paint;
var
  Tokens: THbTokens;
  G: TGPGraphics;
  FontReg, FontBold, FontSmall: TGPFont;
  IsDark: Boolean;
  BoxR, NoteR, SubR: TGPRectF;
  PrimR, PureR: TRect;
  RightLim: Single;
  NoteStr, PureCap, SubNote: string;
  NoteColor, PureBg, PureBorder, PureInk: TAlphaColor;
begin
  Tokens := GetTokens;
  G := TGPGraphics.Create(Canvas.Handle);
  try
    G.SetSmoothingMode(SmoothingModeAntiAlias);
    G.SetPixelOffsetMode(PixelOffsetModeHighQuality);
    G.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
    IsDark := RelativeLuminance(Tokens.Surface) < 0.25;
    G.FillRectangle(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(GetContainerBgColor)),
      0.0, 0.0, Single(Width), Single(Height));
    BoxR := MakeRect(0.5, 0.5, Max(1.0, Single(Width) - 1.0), Max(1.0, Single(Height) - 1.0));
    DrawWebRoundedSurface(G, BoxR, ScaleDIP(Tokens.RadiusM), Tokens.SurfaceAlt,
      Tokens.Border, 1, IsDark);

    FontReg := GetCachedFont(Tokens.FontFamily, ScaleDIP(Tokens.SizeS), FontStyleRegular);
    FontBold := GetCachedFont(Tokens.FontFamily, ScaleDIP(Tokens.SizeS), FontStyleBold);
    FontSmall := GetCachedFont(Tokens.FontFamily, ScaleDIP(Tokens.SizeXS), FontStyleRegular);

    CalcRects(PrimR, PureR);
    RightLim := Max(ScaleDIP(48.0), Single(PureR.Left) - ScaleDIP(10.0));
    NoteStr := CurrentStatusNote;
    if NoteStr = '' then NoteStr := '主动作已锚定 · 就绪';
    if FConnectivity.IsNoticeVisible then NoteColor := Tokens.Warning
    else if not FGuard.IsSafeToExecute then NoteColor := Tokens.Danger
    else NoteColor := Tokens.Ink;

    NoteR := MakeRect(ScaleDIP(12.0), ScaleDIP(8.0),
      RightLim - ScaleDIP(12.0), ScaleDIP(22.0));
    G.DrawString(PWideChar(NoteStr), Length(NoteStr), FontReg, NoteR,
      THbGdiPlusScratchpad.StringFormatNear,
      THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(NoteColor)));

    SubNote := '';
    if FConnectivity.IsNoticeVisible and (FGuard.EffectiveStatusNote <> '') then
      SubNote := FGuard.EffectiveStatusNote
    else if FAlignCueText <> '' then
      SubNote := FAlignCueText;
    if SubNote <> '' then
    begin
      SubR := MakeRect(ScaleDIP(12.0), ScaleDIP(30.0),
        RightLim - ScaleDIP(12.0), ScaleDIP(18.0));
      G.DrawString(PWideChar(SubNote), Length(SubNote), FontSmall, SubR,
        THbGdiPlusScratchpad.StringFormatNear,
        THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(Tokens.InkMuted)));
    end;

    if FAssistanceMode = uamPureTool then
    begin
      PureCap := HbUiTr('hb.ics.pure_on', '纯工具态 · 开');
      PureBg := Tokens.ChangeSoft; PureBorder := Tokens.Change; PureInk := Tokens.Change;
    end
    else
    begin
      PureCap := HbUiTr('hb.ics.switch_pure', '切回纯工具');
      PureBg := Tokens.Soft; PureBorder := Tokens.Border; PureInk := Tokens.InkMuted;
    end;
    DrawPill(G, PureR, ScaleDIP(Tokens.RadiusS), PureBg, PureBorder, PureInk,
      PureCap, FontReg, Enabled, False, 2, Tokens.FocusRing);
    DrawPill(G, PrimR, ScaleDIP(Tokens.RadiusS), Tokens.Primary, Tokens.Primary,
      Tokens.OnPrimary, FGuard.EffectiveButtonCaption, FontBold,
      Enabled and FGuard.IsSafeToExecute, Focused, 1, Tokens.FocusRing);
  finally
    G.Free;
  end;
end;

{ THbIcsMultiScenarioPreviewBox }

constructor THbIcsMultiScenarioPreviewBox.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  DoubleBuffered := True;
  FHeaderDip := 44.0;
  FRowDip := 28.0;
  FTweakDip := 30.0;
  FCapsuleDip := 30.0;
  FPadDip := 10.0;
  FHoverHit := 0;
  FPressedHit := 0;
  Width := 720;
  SyncHeightToMetrics(GetControlPPI);
end;

procedure THbIcsMultiScenarioPreviewBox.SyncHeightToMetrics(ANewPPI: Integer);
var
  TotalDip: Single;
begin
  TotalDip := FPadDip * 2.0 + FHeaderDip +
    Max(1, Length(FModel.Scenarios)) * FRowDip +
    Length(FModel.Tweaks) * FTweakDip;
  if FModel.LastStretch.Active or FModel.LastStretch.UndoAvailable then
    TotalDip := TotalDip + FCapsuleDip;
  Height := Max(72, Round(TotalDip * (Max(96, ANewPPI) / 96.0)));
end;

procedure THbIcsMultiScenarioPreviewBox.UpdateDpiMetrics(ANewPPI: Integer);
begin
  inherited UpdateDpiMetrics(ANewPPI);
  SyncHeightToMetrics(ANewPPI);
  Invalidate;
end;

procedure THbIcsMultiScenarioPreviewBox.ThemeChanged;
begin
  inherited ThemeChanged;
  Invalidate;
end;

procedure THbIcsMultiScenarioPreviewBox.SetPreviewData(
  const AModel: TIcsMultiScenarioPreviewModel;
  const AEvaluator: TIcsPurePreviewEvaluator);
begin
  FModel := AModel;
  FEvaluator := AEvaluator;
  SyncHeightToMetrics(GetControlPPI);
  Invalidate;
end;

procedure THbIcsMultiScenarioPreviewBox.SetEnvFrame(
  const AFrame: TIcsPreviewEnvFrame);
begin
  FEnvFrame := AFrame;
  FHasEnvFrame := True;
  Invalidate;
end;

function THbIcsMultiScenarioPreviewBox.MandatoryHeadlineText: string;
begin
  Result := FModel.BlindSpot.BuildMandatoryHeadline;
end;

function THbIcsMultiScenarioPreviewBox.CalcTweakRects(AIndex: Integer;
  out AMinusR, APlusR: TRect): TRect;
var
  TopPx, RowPx, BtnW, BtnH, PadPx: Integer;
begin
  PadPx := ScalePixels(FPadDip);
  TopPx := ScalePixels(FPadDip + FHeaderDip +
    Max(1, Length(FModel.Scenarios)) * FRowDip + AIndex * FTweakDip);
  RowPx := ScalePixels(FTweakDip);
  BtnW := ScalePixels(28);
  BtnH := ScalePixels(22);
  Result := Rect(PadPx, TopPx, Width - PadPx, TopPx + RowPx);
  APlusR := Rect(Result.Right - BtnW, TopPx + (RowPx - BtnH) div 2,
    Result.Right, TopPx + (RowPx + BtnH) div 2);
  AMinusR := Rect(APlusR.Left - ScalePixels(6) - BtnW, APlusR.Top,
    APlusR.Left - ScalePixels(6), APlusR.Bottom);
end;

function THbIcsMultiScenarioPreviewBox.CalcCapsuleRects(
  out AStretchR, AUndoR: TRect): Boolean;
var
  TopPx, PadPx, BtnH: Integer;
begin
  Result := FModel.LastStretch.Active or FModel.LastStretch.UndoAvailable;
  if not Result then
  begin
    AStretchR := Rect(0, 0, 0, 0);
    AUndoR := Rect(0, 0, 0, 0);
    Exit;
  end;
  PadPx := ScalePixels(FPadDip);
  TopPx := Height - ScalePixels(FPadDip + FCapsuleDip) + ScalePixels(3);
  BtnH := ScalePixels(24);
  AUndoR := Rect(Width - PadPx - ScalePixels(64), TopPx, Width - PadPx, TopPx + BtnH);
  AStretchR := Rect(AUndoR.Left - ScalePixels(8) - ScalePixels(168), TopPx,
    AUndoR.Left - ScalePixels(8), TopPx + BtnH);
end;

function THbIcsMultiScenarioPreviewBox.HitTestHandle(X, Y: Integer;
  out AIsPlus: Boolean): Integer;
var
  I: Integer;
  MinusR, PlusR, StretchR, UndoR: TRect;
  Pt: TPoint;
begin
  AIsPlus := False;
  Pt := Point(X, Y);
  for I := 0 to High(FModel.Tweaks) do
  begin
    CalcTweakRects(I, MinusR, PlusR);
    if PtInRect(MinusR, Pt) then Exit(100 + I * 2);
    if PtInRect(PlusR, Pt) then
    begin
      AIsPlus := True;
      Exit(100 + I * 2 + 1);
    end;
  end;
  if CalcCapsuleRects(StretchR, UndoR) then
  begin
    if FModel.LastStretch.Active and PtInRect(StretchR, Pt) then Exit(2);
    if FModel.LastStretch.UndoAvailable and PtInRect(UndoR, Pt) then Exit(1);
  end;
  Result := 0;
end;

function THbIcsMultiScenarioPreviewBox.SimulateTweakStep(const ATweakId: string;
  ASign: Integer): Boolean;
var
  Idx: Integer;
  Delta: Double;
begin
  Idx := FModel.FindTweakIndex(ATweakId);
  if Idx < 0 then Exit(False);
  if ASign >= 0 then Delta := FModel.Tweaks[Idx].StepValue
  else Delta := -FModel.Tweaks[Idx].StepValue;
  Result := FModel.ApplyInlineTweakL1(ATweakId, Delta, FEvaluator);
  if Result then
  begin
    SyncHeightToMetrics(GetControlPPI);
    if Assigned(FOnTweakChanged) then
      FOnTweakChanged(Self, FModel.Tweaks[Idx].TweakId,
        FModel.Tweaks[Idx].Value, FModel.Tweaks[Idx].Scope);
    Invalidate;
  end;
end;

function THbIcsMultiScenarioPreviewBox.SimulateUndoLastTweak: Boolean;
begin
  Result := FModel.UndoLastTweak(FEvaluator);
  if Result then
  begin
    SyncHeightToMetrics(GetControlPPI);
    Invalidate;
  end;
end;

function THbIcsMultiScenarioPreviewBox.SimulateConfirmStretchL2(
  AUserConfirmed: Boolean): Boolean;
var
  TweakId: string;
  Count: Integer;
begin
  if not FModel.LastStretch.Active then Exit(False);
  TweakId := FModel.LastStretch.TweakId;
  Count := FModel.LastStretch.AffectedAdditionalCount;
  Result := FModel.ConfirmStretchToL2(TweakId, AUserConfirmed);
  if Result then
  begin
    if Assigned(FOnStretchConfirmed) then
      FOnStretchConfirmed(Self, TweakId, Count);
    Invalidate;
  end;
end;

procedure THbIcsMultiScenarioPreviewBox.CollectPlaceboFindings(
  AList: TList<TIcsPlaceboFinding>);
begin
  if (Length(FModel.Tweaks) > 0) and (not Assigned(FOnTweakChanged)) then
    AList.Add(TIcsPlaceboFinding.Create(ControlDisplayName(Self), ClassName,
      'Tweaks configured without OnTweakChanged handler'));
end;

procedure THbIcsMultiScenarioPreviewBox.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  if FHoverHit <> 0 then
  begin
    FHoverHit := 0;
    Cursor := crDefault;
    Invalidate;
  end;
end;

procedure THbIcsMultiScenarioPreviewBox.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  Hit: Integer;
  IsPlus: Boolean;
begin
  inherited;
  Hit := HitTestHandle(X, Y, IsPlus);
  if Hit <> 0 then Cursor := crHandPoint else Cursor := crDefault;
  if Hit <> FHoverHit then
  begin
    FHoverHit := Hit;
    Invalidate;
  end;
end;

procedure THbIcsMultiScenarioPreviewBox.MouseDown(Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  IsPlus: Boolean;
begin
  inherited;
  if Button <> mbLeft then Exit;
  FPressedHit := HitTestHandle(X, Y, IsPlus);
  Invalidate;
end;

procedure THbIcsMultiScenarioPreviewBox.MouseUp(Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  Hit, Idx: Integer;
  IsPlus: Boolean;
begin
  inherited;
  if Button <> mbLeft then Exit;
  Hit := HitTestHandle(X, Y, IsPlus);
  if (Hit > 0) and (Hit = FPressedHit) then
  begin
    if Hit = 1 then SimulateUndoLastTweak
    else if Hit = 2 then SimulateConfirmStretchL2(True)
    else if Hit >= 100 then
    begin
      Idx := (Hit - 100) div 2;
      if (Idx >= 0) and (Idx <= High(FModel.Tweaks)) then
      begin
        if IsPlus then SimulateTweakStep(FModel.Tweaks[Idx].TweakId, 1)
        else SimulateTweakStep(FModel.Tweaks[Idx].TweakId, -1);
      end;
    end;
  end;
  FPressedHit := 0;
  Invalidate;
end;

procedure THbIcsMultiScenarioPreviewBox.DrawMiniBtn(G: TGPGraphics;
  const AR: TRect; const ACaption: string; AFont: TGPFont;
  ABg, ABorder, AInk: TAlphaColor; AEnabled: Boolean; AHitId: Integer);
var
  Alpha: Byte;
  EffBg: TAlphaColor;
  LR: TGPRectF;
  Path: TGPGraphicsPath;
begin
  if AEnabled then Alpha := 255 else Alpha := 102;
  EffBg := ABg;
  if AEnabled and (FPressedHit = AHitId) then EffBg := BlendAlphaColor(ABg, AInk, 0.14)
  else if AEnabled and (FHoverHit = AHitId) then EffBg := BlendAlphaColor(ABg, AInk, 0.08);
  LR := MakeRect(Single(AR.Left) + 0.5, Single(AR.Top) + 0.5,
    Max(1.0, Single(AR.Width) - 1.0), Max(1.0, Single(AR.Height) - 1.0));
  Path := HbCreateRoundRectPath(LR, ScaleDIP(4.0));
  try
    G.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(EffBg, Alpha)), Path);
    G.DrawPath(THbGdiPlusScratchpad.Pen(HbColorToARGB(ABorder, Alpha), 1.0), Path);
  finally
    Path.Free;
  end;
  G.DrawString(PWideChar(ACaption), Length(ACaption), AFont, LR,
    THbGdiPlusScratchpad.StringFormatCenter,
    THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(AInk, Alpha)));
end;

procedure THbIcsMultiScenarioPreviewBox.Paint;
var
  Tokens: THbTokens;
  G: TGPGraphics;
  FontReg, FontBold, FontSmall: TGPFont;
  IsDark: Boolean;
  BoxR, LineR: TGPRectF;
  I: Integer;
  YDip, PadDip: Single;
  Sc: TIcsPreviewScenario;
  RowText: string;
  RowColor: TAlphaColor;
  RowR, MinusR, PlusR, StretchR, UndoR: TRect;
  WrapFmt: TGPStringFormat;
begin
  Tokens := GetTokens;
  G := TGPGraphics.Create(Canvas.Handle);
  try
    G.SetSmoothingMode(SmoothingModeAntiAlias);
    G.SetPixelOffsetMode(PixelOffsetModeHighQuality);
    G.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
    IsDark := RelativeLuminance(Tokens.Surface) < 0.25;
    G.FillRectangle(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(GetContainerBgColor)),
      0.0, 0.0, Single(Width), Single(Height));
    BoxR := MakeRect(0.5, 0.5, Max(1.0, Single(Width) - 1.0), Max(1.0, Single(Height) - 1.0));
    DrawWebRoundedSurface(G, BoxR, ScaleDIP(Tokens.RadiusM), Tokens.SurfaceAlt,
      Tokens.Border, 1, IsDark);

    FontReg := GetCachedFont(Tokens.FontFamily, ScaleDIP(Tokens.SizeS), FontStyleRegular);
    FontBold := GetCachedFont(Tokens.FontFamily, ScaleDIP(Tokens.SizeS), FontStyleBold);
    FontSmall := GetCachedFont(Tokens.FontFamily, ScaleDIP(Tokens.SizeXS), FontStyleRegular);

    PadDip := ScaleDIP(FPadDip);
    LineR := MakeRect(PadDip, PadDip, Single(Width) - PadDip * 2.0, ScaleDIP(FHeaderDip - 4.0));
    RowText := MandatoryHeadlineText;
    if RowText = '' then
      RowText := '多情境预演 · 零副作用（不影响正式数据）';
    WrapFmt := TGPStringFormat.Create;
    try
      WrapFmt.SetAlignment(StringAlignmentNear);
      WrapFmt.SetLineAlignment(StringAlignmentNear);
      G.DrawString(PWideChar(RowText), Length(RowText), FontBold, LineR,
        WrapFmt,
        THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(Tokens.Ink)));
    finally
      WrapFmt.Free;
    end;

    YDip := FPadDip + FHeaderDip;
    for I := 0 to High(FModel.Scenarios) do
    begin
      Sc := FModel.Scenarios[I];
      if Sc.OutcomeKind = sokFlipped then RowColor := Tokens.Warning
      else if Sc.OutcomeKind = sokBlocked then RowColor := Tokens.Danger
      else if Sc.IsAiDerived then RowColor := Tokens.Change
      else RowColor := Tokens.Ink;
      RowText := Format('[%s] %s：%s', [Sc.SourceBadgeText, Sc.ScenarioLabel, Sc.ConclusionText]);
      if Sc.FlipConditionText <> '' then
        RowText := RowText + '（翻转：' + Sc.FlipConditionText + '）';
      LineR := MakeRect(PadDip, ScaleDIP(YDip), Single(Width) - PadDip * 2.0, ScaleDIP(FRowDip));
      G.DrawString(PWideChar(RowText), Length(RowText), FontReg, LineR,
        THbGdiPlusScratchpad.StringFormatNear,
        THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(RowColor)));
      YDip := YDip + FRowDip;
    end;

    for I := 0 to High(FModel.Tweaks) do
    begin
      RowR := CalcTweakRects(I, MinusR, PlusR);
      RowText := Format('微调 %s：%s', [FModel.Tweaks[I].LabelText,
        FModel.Tweaks[I].FormatDisplay]);
      LineR := MakeRect(Single(RowR.Left), Single(RowR.Top),
        Max(40.0, Single(MinusR.Left - RowR.Left - ScalePixels(8))), Single(RowR.Height));
      G.DrawString(PWideChar(RowText), Length(RowText), FontSmall, LineR,
        THbGdiPlusScratchpad.StringFormatNear,
        THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(Tokens.InkMuted)));
      DrawMiniBtn(G, MinusR, '-', FontBold, Tokens.Soft, Tokens.Border, Tokens.Ink, Enabled, 100 + I * 2);
      DrawMiniBtn(G, PlusR, '+', FontBold, Tokens.Soft, Tokens.Border, Tokens.Ink, Enabled, 100 + I * 2 + 1);
    end;

    if CalcCapsuleRects(StretchR, UndoR) then
    begin
      if FModel.LastStretch.Active then
        DrawMiniBtn(G, StretchR, FModel.LastStretch.StretchLabel, FontSmall,
          Tokens.ChangeSoft, Tokens.Change, Tokens.Change, Enabled, 2);
      if FModel.LastStretch.UndoAvailable then
        DrawMiniBtn(G, UndoR, '撤销', FontSmall, Tokens.Soft, Tokens.Border,
          Tokens.Ink, Enabled, 1);
    end;
  finally
    G.Free;
  end;
end;

type
  TControlOnClickAccess = class(TControl);

procedure ScanRecursive(AParent: TWinControl; AList: TList<TIcsPlaceboFinding>);
var
  I: Integer;
  C: TControl;
  Aud: IHbPlaceboAuditable;
  Unbound: TArray<string>;
  U: string;
begin
  if AParent = nil then Exit;
  for I := 0 to AParent.ControlCount - 1 do
  begin
    C := AParent.Controls[I];
    if Supports(C, IHbPlaceboAuditable, Aud) then
      Aud.CollectPlaceboFindings(AList)
    else if C is THbStatusStrip then
    begin
      if not THbStatusStrip(C).ValidateBoundActions(Unbound) then
        for U in Unbound do
          AList.Add(TIcsPlaceboFinding.Create(ControlDisplayName(C) + '.' + U,
            C.ClassName, 'Unbound feedback action in THbStatusStrip'));
    end
    else if C is THbIcsPreviewBanner then
    begin
      if (not Assigned(THbIcsPreviewBanner(C).OnCommitClick)) or
         (not Assigned(THbIcsPreviewBanner(C).OnDiscardClick)) then
        AList.Add(TIcsPlaceboFinding.Create(ControlDisplayName(C), C.ClassName,
          'PreviewBanner missing commit or discard handler'));
    end
    else if C is THbIcsBufferLedgerBar then
    begin
      if THbIcsBufferLedgerBar(C).CanRetryFailed and
         (not Assigned(THbIcsBufferLedgerBar(C).OnRetryDeterministicFailed)) then
        AList.Add(TIcsPlaceboFinding.Create(ControlDisplayName(C), C.ClassName,
          'BufferLedgerBar can retry failed items without OnRetryDeterministicFailed handler'));
      if (THbIcsBufferLedgerBar(C).CurrentLedger.QueuedCount > 0) and
         (not Assigned(THbIcsBufferLedgerBar(C).OnItemCancelled)) then
        AList.Add(TIcsPlaceboFinding.Create(ControlDisplayName(C), C.ClassName,
          'BufferLedgerBar has queued items without OnItemCancelled handler'));
    end
    else if C is THbGatePanel then
    begin
      if (THbGatePanel(C).Rules.Count > 0) and
         (not Assigned(THbGatePanel(C).OnAction)) and
         (not Assigned(THbGatePanel(C).OnRecheck)) then
        AList.Add(TIcsPlaceboFinding.Create(ControlDisplayName(C), C.ClassName,
          'THbGatePanel has findings without OnAction or OnRecheck handler'));
    end
    else if C is THbButton then
    begin
      if not Assigned(THbButton(C).OnClick) then
        AList.Add(TIcsPlaceboFinding.Create(ControlDisplayName(C), C.ClassName,
          'THbButton has no OnClick handler'));
    end
    else if (C is TCustomButton) and (TCustomButton(C).ModalResult = mrNone) and
            (not Assigned(TControlOnClickAccess(C).OnClick)) then
      AList.Add(TIcsPlaceboFinding.Create(ControlDisplayName(C), C.ClassName,
        'Button has no OnClick handler'));

    if C is TWinControl then
      ScanRecursive(TWinControl(C), AList);
  end;
end;

function ScanIcsPlaceboControls(ARoot: TWinControl): TArray<TIcsPlaceboFinding>;
var
  List: TList<TIcsPlaceboFinding>;
begin
  List := TList<TIcsPlaceboFinding>.Create;
  try
    ScanRecursive(ARoot, List);
    Result := List.ToArray;
  finally
    List.Free;
  end;
end;

end.
