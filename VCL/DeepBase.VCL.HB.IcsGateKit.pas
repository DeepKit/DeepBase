{ ============================================================================
  DeepBase.VCL.HB.IcsGateKit - Q-* Traffic-Light Cluster Deck, One-Line N/H/T
                               Suppression Rule Bar & Stateless Tier Facade

  Description: Pure GDI+ anti-aliased 96-DPI float-DIP THbCustomControl widgets
               (ZERO TPanel, ZERO TTimer, ZERO Screen.PixelsPerInch, ZERO GDI
               RoundRect/Ellipse, ZERO TIcsWorkspace god container).
               Enforces 05docs/16 §2.1 & §3.4, 05docs/17 §1.3 & §3.3.
  ============================================================================ }

unit DeepBase.VCL.HB.IcsGateKit;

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
  DeepBase.HB.Core,
  DeepBase.ICS.Kit,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.IcsWidgets,
  DeepBase.VCL.HB.IcsActionKit;

type
  TIcsYellowDecisionEvent = procedure(Sender: TObject; const AClusterId: string;
    ADecision: TIcsYellowDecision; ACandidateIdx: Integer;
    ARemainingPending: Integer) of object;
  TIcsRedActionEvent = procedure(Sender: TObject; const AClusterId: string;
    const AActionKey: string) of object;
  TIcsSuppressionRuleEvent = procedure(Sender: TObject; const ARuleId: string) of object;

  /// <summary>
  /// Q-* traffic-light cluster deck: pinned red hard-fail band (zero batch
  /// ignore), <=3 visible yellow cards with single-key 1-second decisions
  /// ('1'..'3' accept, 'K' keep, 'I' intentional L1), and silent green summary.
  /// </summary>
  THbIcsTrafficLightDeck = class(THbCustomControl, IHbPlaceboAuditable)
  private
    FState: TIcsTrafficLightDeckState;
    FSelectedYellowIdx: Integer;
    FRedRowDip, FYellowCardDip, FGreenRowDip, FPadDip: Single;
    FHoverBtn: Integer;
    FPressedBtn: Integer;
    FOnYellowDecision: TIcsYellowDecisionEvent;
    FOnRedAction: TIcsRedActionEvent;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
    procedure SyncHeight(ANewPPI: Integer);
    function CalcYellowCardRect(AVisIdx: Integer): TRect;
    function CalcYellowBtnRects(AVisIdx: Integer;
      out AKeepR, AIntentR: TRect): TRect;
    function HitTestButton(X, Y: Integer; out AVisIdx: Integer;
      out ADecision: TIcsYellowDecision): Integer;
    procedure DrawCardBtn(G: TGPGraphics; const AR: TRect; const ACaption: string;
      AFont: TGPFont; ABg, ABorder, AInk: TAlphaColor; AEnabled: Boolean;
      AHitId: Integer);
  protected
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure ThemeChanged; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure ClearCards;
    procedure AddCard(const ACard: TIcsClusterCard);
    function VisibleYellowCount: Integer;
    function TryBatchIgnoreRed: Boolean;
    function SimulateKeyDecision(AKey: Word; out ARejectReason: string): Boolean;
    function SimulateYellowDecision(const AClusterId: string;
      ADecision: TIcsYellowDecision; ACandidateIdx: Integer;
      out ARejectReason: string): Boolean;
    procedure CollectPlaceboFindings(AList: TList<TIcsPlaceboFinding>);
    property State: TIcsTrafficLightDeckState read FState;
    property SelectedYellowIdx: Integer read FSelectedYellowIdx write FSelectedYellowIdx;
  published
    property Align; property Anchors; property Enabled; property Visible;
    property TabStop;
    property OnYellowDecision: TIcsYellowDecisionEvent
      read FOnYellowDecision write FOnYellowDecision;
    property OnRedAction: TIcsRedActionEvent read FOnRedAction write FOnRedAction;
  end;

  /// <summary>
  /// Single-line 36-DIP N/H/T suppression rule disclosure bar with instant
  /// zero-justification disable (05docs/17 §3.3, RT-Z10).
  /// </summary>
  THbIcsSuppressionRuleBar = class(THbCustomControl, IHbPlaceboAuditable)
  private
    FRule: TIcsSuppressionRuleDisclosure;
    FHeightDip: Single;
    FHoverBtn: Integer;   // 0=none, 1=view, 2=disable
    FPressedBtn: Integer;
    FOnViewSuppressed: TIcsSuppressionRuleEvent;
    FOnDisableRule: TIcsSuppressionRuleEvent;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
    procedure CalcBtnRects(out AViewR, ADisableR: TRect);
    function HitTestBtn(X, Y: Integer): Integer;
    procedure DrawBarBtn(G: TGPGraphics; const AR: TRect; const ACaption: string;
      AFont: TGPFont; ABg, ABorder, AInk: TAlphaColor; AEnabled: Boolean;
      AId: Integer);
  protected
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure ThemeChanged; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure SetRuleDisclosure(const ARule: TIcsSuppressionRuleDisclosure);
    function DisclosureText: string;
    function SimulateViewClick: Boolean;
    function SimulateDisableClick: Boolean;
    procedure CollectPlaceboFindings(AList: TList<TIcsPlaceboFinding>);
    property Rule: TIcsSuppressionRuleDisclosure read FRule;
    property HeightDip: Single read FHeightDip;
  published
    property Align; property Anchors; property Enabled; property Visible;
    property OnViewSuppressed: TIcsSuppressionRuleEvent
      read FOnViewSuppressed write FOnViewSuppressed;
    property OnDisableRule: TIcsSuppressionRuleEvent
      read FOnDisableRule write FOnDisableRule;
  end;

  /// <summary>
  /// Lightweight non-owning reference bundle returned by THbIcsTierFacade.MountKit.
  /// Intentionally NOT a state container or TIcsWorkspace god object.
  /// </summary>
  TIcsTierSurfaceRefs = record
    Profile: TIcsTierProfile;
    ActionBar: THbIcsAnchoredActionBar;
    PreviewBox: THbIcsMultiScenarioPreviewBox;
    TrafficDeck: THbIcsTrafficLightDeck;
    SuppressionBar: THbIcsSuppressionRuleBar;
    BufferLedgerBar: THbIcsBufferLedgerBar;
    ResumeStrip: THbIcsResumeStrip;
  end;

  /// <summary>
  /// Stateless factory facade mounting ONLY controls permitted by Tier-S/A/B/X.
  /// </summary>
  THbIcsTierFacade = class
  public
    class function ProfileFor(ATier: TIcsTierLevel;
      AHasExternalOutbox: Boolean = False): TIcsTierProfile; static;
    class function MountKit(AOwner: TComponent; AParent: TWinControl;
      ATier: TIcsTierLevel;
      AHasExternalOutbox: Boolean = False): TIcsTierSurfaceRefs; static;
    class function ValidateZeroPlacebo(ARoot: TWinControl;
      out AFindings: TArray<TIcsPlaceboFinding>): Boolean; static;
  end;

implementation

{ THbIcsTrafficLightDeck }

constructor THbIcsTrafficLightDeck.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  DoubleBuffered := True;
  TabStop := True;
  FSelectedYellowIdx := 0;
  FRedRowDip := 36.0;
  FYellowCardDip := 62.0;
  FGreenRowDip := 26.0;
  FPadDip := 10.0;
  FHoverBtn := 0;
  FPressedBtn := 0;
  Width := 720;
  SyncHeight(GetControlPPI);
end;

procedure THbIcsTrafficLightDeck.SyncHeight(ANewPPI: Integer);
var
  TotalDip: Single;
begin
  TotalDip := FPadDip * 2.0 +
    FState.RedCount * FRedRowDip +
    VisibleYellowCount * FYellowCardDip +
    FGreenRowDip;
  Height := Max(48, Round(TotalDip * (Max(96, ANewPPI) / 96.0)));
end;

procedure THbIcsTrafficLightDeck.UpdateDpiMetrics(ANewPPI: Integer);
begin
  inherited UpdateDpiMetrics(ANewPPI);
  SyncHeight(ANewPPI);
  Invalidate;
end;

procedure THbIcsTrafficLightDeck.ThemeChanged;
begin
  inherited ThemeChanged;
  Invalidate;
end;

procedure THbIcsTrafficLightDeck.ClearCards;
begin
  FState.Clear;
  FSelectedYellowIdx := 0;
  SyncHeight(GetControlPPI);
  Invalidate;
end;

procedure THbIcsTrafficLightDeck.AddCard(const ACard: TIcsClusterCard);
begin
  FState.AddCard(ACard);
  SyncHeight(GetControlPPI);
  Invalidate;
end;

function THbIcsTrafficLightDeck.VisibleYellowCount: Integer;
begin
  Result := Length(FState.GetVisibleYellowCards);
end;

function THbIcsTrafficLightDeck.TryBatchIgnoreRed: Boolean;
begin
  Result := FState.TryBatchIgnoreRed;
end;

function THbIcsTrafficLightDeck.SimulateYellowDecision(const AClusterId: string;
  ADecision: TIcsYellowDecision; ACandidateIdx: Integer;
  out ARejectReason: string): Boolean;
var
  Idx, Remain: Integer;
begin
  Result := FState.TryDecideYellow(AClusterId, ADecision, ACandidateIdx, ARejectReason);
  if Result then
  begin
    Idx := FState.FindIndex(AClusterId);
    if Idx >= 0 then Remain := FState.Cards[Idx].RemainingPendingCount else Remain := 0;
    if Assigned(FOnYellowDecision) then
      FOnYellowDecision(Self, AClusterId, ADecision, ACandidateIdx, Remain);
    SyncHeight(GetControlPPI);
    Invalidate;
  end;
end;

function THbIcsTrafficLightDeck.SimulateKeyDecision(AKey: Word;
  out ARejectReason: string): Boolean;
var
  VisY: TArray<TIcsClusterCard>;
  Card: TIcsClusterCard;
begin
  VisY := FState.GetVisibleYellowCards;
  if Length(VisY) = 0 then begin ARejectReason := 'NO_YELLOW_CARD'; Exit(False); end;
  if (FSelectedYellowIdx < 0) or (FSelectedYellowIdx > High(VisY)) then
    FSelectedYellowIdx := 0;
  Card := VisY[FSelectedYellowIdx];
  case AKey of
    Ord('1'), Ord('2'), Ord('3'):
      Result := SimulateYellowDecision(Card.ClusterId, iydAcceptCandidate,
        AKey - Ord('1'), ARejectReason);
    Ord('K'), Ord('k'):
      Result := SimulateYellowDecision(Card.ClusterId, iydKeepOriginal, -1, ARejectReason);
    Ord('I'), Ord('i'):
      Result := SimulateYellowDecision(Card.ClusterId, iydMarkIntentional, -1, ARejectReason);
  else
    begin
      ARejectReason := 'UNSUPPORTED_SHORTCUT';
      Result := False;
    end;
  end;
end;

procedure THbIcsTrafficLightDeck.KeyDown(var Key: Word; Shift: TShiftState);
var
  Reject: string;
begin
  inherited KeyDown(Key, Shift);
  if (Shift = []) and SimulateKeyDecision(Key, Reject) then
    Key := 0;
end;

function THbIcsTrafficLightDeck.CalcYellowCardRect(AVisIdx: Integer): TRect;
var
  PadPx, TopPx, CardH: Integer;
begin
  PadPx := ScalePixels(FPadDip);
  TopPx := ScalePixels(FPadDip + FState.RedCount * FRedRowDip + AVisIdx * FYellowCardDip);
  CardH := ScalePixels(FYellowCardDip - 4.0);
  Result := Rect(PadPx, TopPx, Width - PadPx, TopPx + CardH);
end;

function THbIcsTrafficLightDeck.CalcYellowBtnRects(AVisIdx: Integer;
  out AKeepR, AIntentR: TRect): TRect;
var
  BtnW, BtnH, Gap, MidY: Integer;
begin
  Result := CalcYellowCardRect(AVisIdx);
  BtnW := ScalePixels(74);
  BtnH := ScalePixels(24);
  Gap := ScalePixels(6);
  MidY := Result.Top + (Result.Height - BtnH) div 2;
  AIntentR := Rect(Result.Right - ScalePixels(8) - BtnW, MidY,
    Result.Right - ScalePixels(8), MidY + BtnH);
  AKeepR := Rect(AIntentR.Left - Gap - BtnW, MidY, AIntentR.Left - Gap, MidY + BtnH);
end;

function THbIcsTrafficLightDeck.HitTestButton(X, Y: Integer;
  out AVisIdx: Integer; out ADecision: TIcsYellowDecision): Integer;
var
  I, Cnt: Integer;
  CardR, KeepR, IntentR: TRect;
  Pt: TPoint;
begin
  AVisIdx := -1;
  ADecision := iydPending;
  Cnt := VisibleYellowCount;
  Pt := Point(X, Y);
  for I := 0 to Cnt - 1 do
  begin
    CardR := CalcYellowBtnRects(I, KeepR, IntentR);
    if PtInRect(KeepR, Pt) then
    begin AVisIdx := I; ADecision := iydKeepOriginal; Exit(10 + I * 2); end;
    if PtInRect(IntentR, Pt) then
    begin AVisIdx := I; ADecision := iydMarkIntentional; Exit(10 + I * 2 + 1); end;
    if PtInRect(CardR, Pt) then FSelectedYellowIdx := I;
  end;
  Result := 0;
end;

procedure THbIcsTrafficLightDeck.CollectPlaceboFindings(
  AList: TList<TIcsPlaceboFinding>);
var
  CtrlName: string;
begin
  CtrlName := Trim(Name);
  if CtrlName = '' then
    CtrlName := '<unnamed>';
  if (VisibleYellowCount > 0) and (not Assigned(FOnYellowDecision)) then
    AList.Add(TIcsPlaceboFinding.Create(CtrlName, ClassName,
      'Yellow cluster cards present without OnYellowDecision handler'));
  if (FState.RedCount > 0) and (not Assigned(FOnRedAction)) then
    AList.Add(TIcsPlaceboFinding.Create(CtrlName, ClassName,
      'Red hard-fail cards present without OnRedAction handler'));
end;

procedure THbIcsTrafficLightDeck.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  if FHoverBtn <> 0 then begin FHoverBtn := 0; Cursor := crDefault; Invalidate; end;
end;

procedure THbIcsTrafficLightDeck.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  Hit, VIdx: Integer;
  Dec: TIcsYellowDecision;
begin
  inherited;
  Hit := HitTestButton(X, Y, VIdx, Dec);
  if Hit <> 0 then Cursor := crHandPoint else Cursor := crDefault;
  if Hit <> FHoverBtn then begin FHoverBtn := Hit; Invalidate; end;
end;

procedure THbIcsTrafficLightDeck.MouseDown(Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  VIdx: Integer;
  Dec: TIcsYellowDecision;
begin
  inherited;
  if Button <> mbLeft then Exit;
  if CanFocus then SetFocus;
  FPressedBtn := HitTestButton(X, Y, VIdx, Dec);
  Invalidate;
end;

procedure THbIcsTrafficLightDeck.MouseUp(Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  Hit, VIdx: Integer;
  Dec: TIcsYellowDecision;
  VisY: TArray<TIcsClusterCard>;
  Reject: string;
begin
  inherited;
  if Button <> mbLeft then Exit;
  Hit := HitTestButton(X, Y, VIdx, Dec);
  if (Hit > 0) and (Hit = FPressedBtn) then
  begin
    VisY := FState.GetVisibleYellowCards;
    if (VIdx >= 0) and (VIdx <= High(VisY)) then
      SimulateYellowDecision(VisY[VIdx].ClusterId, Dec, -1, Reject);
  end;
  FPressedBtn := 0;
  Invalidate;
end;

procedure THbIcsTrafficLightDeck.DrawCardBtn(G: TGPGraphics; const AR: TRect;
  const ACaption: string; AFont: TGPFont; ABg, ABorder, AInk: TAlphaColor;
  AEnabled: Boolean; AHitId: Integer);
var
  Alpha: Byte;
  EffBg: TAlphaColor;
  LR: TGPRectF;
  Path: TGPGraphicsPath;
begin
  if AEnabled then Alpha := 255 else Alpha := 102;
  EffBg := ABg;
  if AEnabled and (FPressedBtn = AHitId) then EffBg := BlendAlphaColor(ABg, AInk, 0.14)
  else if AEnabled and (FHoverBtn = AHitId) then EffBg := BlendAlphaColor(ABg, AInk, 0.08);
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

procedure THbIcsTrafficLightDeck.Paint;
var
  Tokens: THbTokens;
  G: TGPGraphics;
  FontReg, FontBold, FontSmall: TGPFont;
  IsDark: Boolean;
  BoxR, RowR: TGPRectF;
  RedCards, VisY: TArray<TIcsClusterCard>;
  I: Integer;
  YDip, PadPx: Single;
  CardR, KeepR, IntentR: TRect;
  LineText, SubLine: string;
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
    PadPx := ScaleDIP(FPadDip);
    YDip := FPadDip;

    RedCards := FState.GetOrderedRedCards;
    for I := 0 to High(RedCards) do
    begin
      RowR := MakeRect(PadPx, ScaleDIP(YDip), Single(Width) - PadPx * 2.0, ScaleDIP(FRedRowDip - 4.0));
      DrawWebRoundedSurface(G, RowR, ScaleDIP(Tokens.RadiusS), Tokens.DangerSoft,
        Tokens.Danger, 0, IsDark);
      LineText := Format('✕ [红灯硬阻断 · 禁批量忽略] %s — %s',
        [RedCards[I].Title, RedCards[I].EvidenceSummary]);
      G.DrawString(PWideChar(LineText), Length(LineText), FontBold,
        MakeRect(RowR.X + ScaleDIP(8.0), RowR.Y, RowR.Width - ScaleDIP(16.0), RowR.Height),
        THbGdiPlusScratchpad.StringFormatNear,
        THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(Tokens.Danger)));
      YDip := YDip + FRedRowDip;
    end;

    VisY := FState.GetVisibleYellowCards;
    for I := 0 to High(VisY) do
    begin
      CardR := CalcYellowBtnRects(I, KeepR, IntentR);
      RowR := MakeRect(Single(CardR.Left) + 0.5, Single(CardR.Top) + 0.5,
        Max(1.0, Single(CardR.Width) - 1.0), Max(1.0, Single(CardR.Height) - 1.0));
      DrawWebRoundedSurface(G, RowR, ScaleDIP(Tokens.RadiusS), Tokens.Surface,
        Tokens.Warning, 0, IsDark);
      LineText := Format('⚠ %s（待决 %d/%d）',
        [VisY[I].Title, VisY[I].RemainingPendingCount, VisY[I].OccurrenceCount]);
      if VisY[I].HasZeroCandidates then
        SubLine := VisY[I].HonestEliminatedNote
      else
        SubLine := Format('快捷键: 1-%d 采纳候选 | K 保留原样 | I 刻意写法',
          [Length(VisY[I].Candidates)]);
      G.DrawString(PWideChar(LineText), Length(LineText), FontBold,
        MakeRect(RowR.X + ScaleDIP(8.0), RowR.Y + ScaleDIP(6.0),
          Max(40.0, Single(KeepR.Left - CardR.Left - ScalePixels(14))), ScaleDIP(22.0)),
        THbGdiPlusScratchpad.StringFormatNear,
        THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(Tokens.Ink)));
      G.DrawString(PWideChar(SubLine), Length(SubLine), FontSmall,
        MakeRect(RowR.X + ScaleDIP(8.0), RowR.Y + ScaleDIP(30.0),
          Max(40.0, Single(KeepR.Left - CardR.Left - ScalePixels(14))), ScaleDIP(20.0)),
        THbGdiPlusScratchpad.StringFormatNear,
        THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(Tokens.InkMuted)));
      DrawCardBtn(G, KeepR, '保留(K)', FontReg, Tokens.Soft, Tokens.Border,
        Tokens.Ink, Enabled, 10 + I * 2);
      DrawCardBtn(G, IntentR, '刻意(I)', FontReg, Tokens.ChangeSoft, Tokens.Change,
        Tokens.Change, Enabled, 10 + I * 2 + 1);
    end;

    LineText := Format('✓ 绿灯免打扰自动封存 %d 项', [FState.GreenAutoSealedCount]);
    if FState.QueuedYellowCount > 0 then
      LineText := LineText + Format(' · 排队黄灯 %d 簇（当前仅展 %d 簇）',
        [FState.QueuedYellowCount, Length(VisY)]);
    RowR := MakeRect(PadPx, Single(Height) - ScaleDIP(FPadDip + FGreenRowDip),
      Single(Width) - PadPx * 2.0, ScaleDIP(FGreenRowDip));
    G.DrawString(PWideChar(LineText), Length(LineText), FontSmall, RowR,
      THbGdiPlusScratchpad.StringFormatNear,
      THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(Tokens.Success)));
  finally
    G.Free;
  end;
end;

{ THbIcsSuppressionRuleBar }

constructor THbIcsSuppressionRuleBar.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  DoubleBuffered := True;
  FHeightDip := 36.0;
  FRule := TIcsSuppressionRuleDisclosure.Create('none', '未配置规则', 'default', -1, -1, '', False);
  FHoverBtn := 0;
  FPressedBtn := 0;
  Width := 720;
  Height := ScalePixels(FHeightDip);
end;

procedure THbIcsSuppressionRuleBar.UpdateDpiMetrics(ANewPPI: Integer);
begin
  inherited UpdateDpiMetrics(ANewPPI);
  Height := Max(28, Round(FHeightDip * (Max(96, ANewPPI) / 96.0)));
  Invalidate;
end;

procedure THbIcsSuppressionRuleBar.ThemeChanged;
begin
  inherited ThemeChanged;
  Invalidate;
end;

procedure THbIcsSuppressionRuleBar.SetRuleDisclosure(
  const ARule: TIcsSuppressionRuleDisclosure);
begin
  FRule := ARule;
  Invalidate;
end;

function THbIcsSuppressionRuleBar.DisclosureText: string;
begin
  Result := FRule.FormatOneLineDisclosure;
end;

procedure THbIcsSuppressionRuleBar.CalcBtnRects(out AViewR, ADisableR: TRect);
var
  PadX, BtnH, ViewW, DisW, TopY: Integer;
begin
  PadX := ScalePixels(10);
  BtnH := ScalePixels(24);
  ViewW := ScalePixels(92);
  DisW := ScalePixels(74);
  TopY := (Height - BtnH) div 2;
  ADisableR := Rect(Width - PadX - DisW, TopY, Width - PadX, TopY + BtnH);
  AViewR := Rect(ADisableR.Left - ScalePixels(6) - ViewW, TopY,
    ADisableR.Left - ScalePixels(6), TopY + BtnH);
end;

function THbIcsSuppressionRuleBar.HitTestBtn(X, Y: Integer): Integer;
var
  ViewR, DisR: TRect;
  Pt: TPoint;
begin
  if not Enabled then Exit(0);
  CalcBtnRects(ViewR, DisR);
  Pt := Point(X, Y);
  if PtInRect(ViewR, Pt) then Exit(1);
  if FRule.IsActive and PtInRect(DisR, Pt) then Exit(2);
  Result := 0;
end;

function THbIcsSuppressionRuleBar.SimulateViewClick: Boolean;
begin
  if (not Enabled) or (not Assigned(FOnViewSuppressed)) then Exit(False);
  FOnViewSuppressed(Self, FRule.RuleId);
  Result := True;
end;

function THbIcsSuppressionRuleBar.SimulateDisableClick: Boolean;
begin
  if (not Enabled) or (not FRule.IsActive) then Exit(False);
  FRule.DisableImmediately;
  if Assigned(FOnDisableRule) then
    FOnDisableRule(Self, FRule.RuleId);
  Invalidate;
  Result := True;
end;

procedure THbIcsSuppressionRuleBar.CollectPlaceboFindings(
  AList: TList<TIcsPlaceboFinding>);
var
  CtrlName: string;
begin
  CtrlName := Trim(Name);
  if CtrlName = '' then
    CtrlName := '<unnamed>';
  if FRule.IsActive and
     ((not Assigned(FOnViewSuppressed)) or (not Assigned(FOnDisableRule))) then
    AList.Add(TIcsPlaceboFinding.Create(CtrlName, ClassName,
      'Active suppression rule bar missing view/disable handlers'));
end;

procedure THbIcsSuppressionRuleBar.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  if FHoverBtn <> 0 then begin FHoverBtn := 0; Cursor := crDefault; Invalidate; end;
end;

procedure THbIcsSuppressionRuleBar.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  Hit: Integer;
begin
  inherited;
  Hit := HitTestBtn(X, Y);
  if Hit <> 0 then Cursor := crHandPoint else Cursor := crDefault;
  if Hit <> FHoverBtn then begin FHoverBtn := Hit; Invalidate; end;
end;

procedure THbIcsSuppressionRuleBar.MouseDown(Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if Button <> mbLeft then Exit;
  FPressedBtn := HitTestBtn(X, Y);
  Invalidate;
end;

procedure THbIcsSuppressionRuleBar.MouseUp(Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  Hit: Integer;
begin
  inherited;
  if Button <> mbLeft then Exit;
  Hit := HitTestBtn(X, Y);
  if (Hit > 0) and (Hit = FPressedBtn) then
  begin
    if Hit = 1 then SimulateViewClick
    else if Hit = 2 then SimulateDisableClick;
  end;
  FPressedBtn := 0;
  Invalidate;
end;

procedure THbIcsSuppressionRuleBar.DrawBarBtn(G: TGPGraphics; const AR: TRect;
  const ACaption: string; AFont: TGPFont; ABg, ABorder, AInk: TAlphaColor;
  AEnabled: Boolean; AId: Integer);
var
  Alpha: Byte;
  EffBg: TAlphaColor;
  LR: TGPRectF;
  Path: TGPGraphicsPath;
begin
  if AEnabled then Alpha := 255 else Alpha := 102;
  EffBg := ABg;
  if AEnabled and (FPressedBtn = AId) then EffBg := BlendAlphaColor(ABg, AInk, 0.14)
  else if AEnabled and (FHoverBtn = AId) then EffBg := BlendAlphaColor(ABg, AInk, 0.08);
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

procedure THbIcsSuppressionRuleBar.Paint;
var
  Tokens: THbTokens;
  G: TGPGraphics;
  FontSmall: TGPFont;
  IsDark: Boolean;
  BoxR, TextR: TGPRectF;
  ViewR, DisR: TRect;
  LineStr, ViewCap: string;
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
    DrawWebRoundedSurface(G, BoxR, ScaleDIP(Tokens.RadiusS), Tokens.SurfaceAlt,
      Tokens.Border, 0, IsDark);
    FontSmall := GetCachedFont(Tokens.FontFamily, ScaleDIP(Tokens.SizeXS), FontStyleRegular);
    CalcBtnRects(ViewR, DisR);
    LineStr := DisclosureText;
    TextR := MakeRect(ScaleDIP(10.0), 0.0,
      Max(40.0, Single(ViewR.Left) - ScaleDIP(18.0)), Single(Height));
    G.DrawString(PWideChar(LineStr), Length(LineStr), FontSmall, TextR,
      THbGdiPlusScratchpad.StringFormatNear,
      THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(Tokens.InkMuted)));
    if FRule.FoldedCountN >= 0 then
      ViewCap := Format('查看 %d 条', [FRule.FoldedCountN])
    else
      ViewCap := '查看记录';
    DrawBarBtn(G, ViewR, ViewCap, FontSmall, Tokens.Soft, Tokens.Border,
      Tokens.Ink, Enabled, 1);
    DrawBarBtn(G, DisR, '停用规则', FontSmall, Tokens.Surface, Tokens.Border,
      Tokens.Danger, Enabled and FRule.IsActive, 2);
  finally
    G.Free;
  end;
end;

{ THbIcsTierFacade }

class function THbIcsTierFacade.ProfileFor(ATier: TIcsTierLevel;
  AHasExternalOutbox: Boolean): TIcsTierProfile;
begin
  Result := TIcsTierProfile.ForTier(ATier, AHasExternalOutbox);
end;

class function THbIcsTierFacade.MountKit(AOwner: TComponent;
  AParent: TWinControl; ATier: TIcsTierLevel;
  AHasExternalOutbox: Boolean): TIcsTierSurfaceRefs;
begin
  Result := Default(TIcsTierSurfaceRefs);
  Result.Profile := ProfileFor(ATier, AHasExternalOutbox);

  if Result.Profile.Has(itcAnchoredActionBar) then
  begin
    Result.ActionBar := THbIcsAnchoredActionBar.Create(AOwner);
    Result.ActionBar.Align := alBottom;
    Result.ActionBar.Parent := AParent;
  end;
  if Result.Profile.Has(itcMultiScenarioPreview) then
  begin
    Result.PreviewBox := THbIcsMultiScenarioPreviewBox.Create(AOwner);
    Result.PreviewBox.Align := alTop;
    Result.PreviewBox.Parent := AParent;
  end;
  if Result.Profile.Has(itcSuppressionRuleBar) then
  begin
    Result.SuppressionBar := THbIcsSuppressionRuleBar.Create(AOwner);
    Result.SuppressionBar.Align := alTop;
    Result.SuppressionBar.Parent := AParent;
  end;
  if Result.Profile.Has(itcTrafficLightDeck) then
  begin
    Result.TrafficDeck := THbIcsTrafficLightDeck.Create(AOwner);
    Result.TrafficDeck.Align := alTop;
    Result.TrafficDeck.Parent := AParent;
  end;
  if Result.Profile.Has(itcResumeStrip) then
  begin
    Result.ResumeStrip := THbIcsResumeStrip.Create(AOwner);
    Result.ResumeStrip.Align := alTop;
    Result.ResumeStrip.Parent := AParent;
  end;
  if Result.Profile.Has(itcBufferLedger) then
  begin
    Result.BufferLedgerBar := THbIcsBufferLedgerBar.Create(AOwner);
    Result.BufferLedgerBar.Align := alBottom;
    Result.BufferLedgerBar.Parent := AParent;
  end;
end;

class function THbIcsTierFacade.ValidateZeroPlacebo(ARoot: TWinControl;
  out AFindings: TArray<TIcsPlaceboFinding>): Boolean;
begin
  AFindings := ScanIcsPlaceboControls(ARoot);
  Result := Length(AFindings) = 0;
end;

end.
