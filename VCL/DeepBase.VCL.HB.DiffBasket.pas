{ ============================================================================
  DeepBase.VCL.HB.DiffBasket - Standalone Vector Diff Review Basket Control

  Description: Pure GDI+ anti-aliased 96-DPI float-DIP diff review basket
               decoupled from chat boxes and legacy TPanel layouts:
               - 3 buckets: 新增 / 修改 / 受保护已确认 (+ 全部 filter tab)
               - Neutral per-row pills: 采纳 / 拒绝 / 暂缓
               - Amber NeedsRebase warning banner when validity stamps expire
  ============================================================================ }

unit DeepBase.VCL.HB.DiffBasket;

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
  Vcl.Controls,
  Vcl.Graphics,
  DeepBase.EHAI.Types,
  DeepBase.Gate.Verdict,
  DeepBase.ICS.Protection,
  DeepBase.HB.Core,
  DeepBase.HB.Semantics.Types,
  DeepBase.HB.DiffBasket.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls;

type
  THbDiffBasketDispositionEvent = procedure(Sender: TObject;
    const AItemId: string; ADisposition: THbDiffDisposition;
    const AVerdict: TGateVerdict) of object;

  THbDiffOverrideReasonEvent = procedure(Sender: TObject;
    const AItemId: string; var AOverrideReason: string) of object;

  /// <summary>
  /// Standalone vector diff review basket reusable across any surface.
  /// </summary>
  THbDiffReviewBasket = class(THbCustomControl)
  private
    FModel: THbDiffReviewBasketModel;
    FShowAllBuckets: Boolean;
    FActiveBucket: THbDiffBucket;
    FFocusedRowIndex: Integer;
    FHoverHit: Integer;
    FPressedHit: Integer;
    FLastFeedbackText: string;
    FLastFeedbackIsError: Boolean;
    FOnDispositionChanged: THbDiffBasketDispositionEvent;
    FOnOverrideReasonRequired: THbDiffOverrideReasonEvent;

    FPadDip: Single;
    FTabBarDip: Single;
    FBannerDip: Single;
    FFeedbackDip: Single;
    FRowDip: Single;
    FGapDip: Single;

    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
    procedure WMGetDlgCode(var Message: TWMGetDlgCode); message WM_GETDLGCODE;
    function VisibleItems: TArray<THbDiffBasketItem>;
    function CalcTabRect(AIndex: Integer; ANewPPI: Integer): TRect;
    function CalcRowRect(ARowIndex: Integer; ANewPPI: Integer): TRect;
    procedure CalcRowActionRects(const ARowR: TRect; ANewPPI: Integer;
      out AAcceptR, ARejectR, ADeferR: TRect);
    function HitTestAll(X, Y: Integer; out AIsTab: Boolean;
      out ATabIdx, ARowIdx: Integer; out ADisp: THbDiffDisposition): Integer;
    function TriggerRowDisposition(ARowIdx: Integer; ADisp: THbDiffDisposition): TGateVerdict;
    procedure CycleBucket(AStep: Integer);
    procedure ClampFocusedRow;
    procedure DrawPill(G: TGPGraphics; const AR: TRect; const ACaption: string;
      AFont: TGPFont; ABg, ABorder, AInk: TAlphaColor; AEnabled: Boolean;
      AHitId: Integer);
  protected
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure ThemeChanged; override;
    procedure DoEnter; override;
    procedure DoExit; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure AddProposal(const AItem: THbDiffBasketItem);
    procedure Clear;
    function RefreshFreshness(const ACurrentSessionId: string;
      ACurrentRevision: Int64; const ACurrentObservableHash: string;
      AMinRequestGen: Int64; const ANowUtc: TEhaiUtc): Integer;

    procedure SimulateBucketSelect(AShowAll: Boolean; ABucket: THbDiffBucket = dbAdded);
    function SimulateItemDisposition(const AItemId: string;
      ADisposition: THbDiffDisposition;
      const AOverrideReason: string = ''): TGateVerdict;

    function BucketCount(ABucket: THbDiffBucket): Integer;
    function NeedsRebaseCount: Integer;
    function VisibleCount: Integer;

    property Model: THbDiffReviewBasketModel read FModel;
    property ShowAllBuckets: Boolean read FShowAllBuckets;
    property ActiveBucket: THbDiffBucket read FActiveBucket;
    property FocusedRowIndex: Integer read FFocusedRowIndex;
    property LastFeedbackText: string read FLastFeedbackText;
  published
    property Align;
    property Anchors;
    property Enabled;
    property TabStop default True;
    property Visible;
    property OnDispositionChanged: THbDiffBasketDispositionEvent
      read FOnDispositionChanged write FOnDispositionChanged;
    property OnOverrideReasonRequired: THbDiffOverrideReasonEvent
      read FOnOverrideReasonRequired write FOnOverrideReasonRequired;
  end;

implementation

function BasketColorToARGB(AColor: TAlphaColor; AAlpha: Byte = 255): ARGB;
var
  LRec: TAlphaColorRec;
  LEffAlpha: Byte;
begin
  // Preserve semantic source alpha by modulating it with the caller's override alpha.
  LRec := TAlphaColorRec(AColor);
  LEffAlpha := Byte(Round(LRec.A * (AAlpha / 255.0)));
  Result := (ARGB(LEffAlpha) shl 24) or
            (ARGB(LRec.R) shl 16) or
            (ARGB(LRec.G) shl 8) or
            ARGB(LRec.B);
end;

{ THbDiffReviewBasket }

constructor THbDiffReviewBasket.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  DoubleBuffered := True;
  TabStop := True;
  FModel := THbDiffReviewBasketModel.Create;
  FShowAllBuckets := True;
  FActiveBucket := dbAdded;
  FFocusedRowIndex := 0;
  FHoverHit := 0;
  FPressedHit := 0;
  FLastFeedbackText := '';
  FLastFeedbackIsError := False;

  FPadDip := 10.0;
  FTabBarDip := 30.0;
  FBannerDip := 26.0;
  FFeedbackDip := 24.0;
  FRowDip := 52.0;
  FGapDip := 6.0;

  Width := ScalePixels(620.0);
  Height := ScalePixels(200.0);
end;

destructor THbDiffReviewBasket.Destroy;
begin
  FModel.Free;
  inherited Destroy;
end;

function THbDiffReviewBasket.VisibleItems: TArray<THbDiffBasketItem>;
begin
  if FShowAllBuckets then
    Result := FModel.GetAllItems
  else
    Result := FModel.GetBucketItems(FActiveBucket);
end;

function THbDiffReviewBasket.VisibleCount: Integer;
begin
  Result := Length(VisibleItems);
end;

function THbDiffReviewBasket.BucketCount(ABucket: THbDiffBucket): Integer;
begin
  Result := FModel.BucketCount(ABucket);
end;

function THbDiffReviewBasket.NeedsRebaseCount: Integer;
begin
  Result := FModel.NeedsRebaseCount;
end;

procedure THbDiffReviewBasket.AddProposal(const AItem: THbDiffBasketItem);
begin
  FModel.AddOrUpdateItem(AItem);
  Invalidate;
end;

procedure THbDiffReviewBasket.Clear;
begin
  FModel.Clear;
  FFocusedRowIndex := 0;
  FLastFeedbackText := '';
  FLastFeedbackIsError := False;
  Invalidate;
end;

function THbDiffReviewBasket.RefreshFreshness(const ACurrentSessionId: string;
  ACurrentRevision: Int64; const ACurrentObservableHash: string;
  AMinRequestGen: Int64; const ANowUtc: TEhaiUtc): Integer;
begin
  Result := FModel.ValidateFreshness(ACurrentSessionId, ACurrentRevision,
    ACurrentObservableHash, AMinRequestGen, ANowUtc);
  Invalidate;
end;

procedure THbDiffReviewBasket.ClampFocusedRow;
var
  LMax: Integer;
begin
  LMax := VisibleCount - 1;
  if LMax < 0 then
    FFocusedRowIndex := 0
  else if FFocusedRowIndex < 0 then
    FFocusedRowIndex := 0
  else if FFocusedRowIndex > LMax then
    FFocusedRowIndex := LMax;
end;

procedure THbDiffReviewBasket.CycleBucket(AStep: Integer);
var
  LCurTab, LNextTab: Integer;
begin
  if FShowAllBuckets then
    LCurTab := 0
  else
    case FActiveBucket of
      dbAdded:              LCurTab := 1;
      dbModified:           LCurTab := 2;
      dbProtectedConfirmed: LCurTab := 3;
    else
      LCurTab := 0;
    end;
  LNextTab := (LCurTab + AStep + 4) mod 4;
  case LNextTab of
    0: SimulateBucketSelect(True);
    1: SimulateBucketSelect(False, dbAdded);
    2: SimulateBucketSelect(False, dbModified);
  else
    SimulateBucketSelect(False, dbProtectedConfirmed);
  end;
end;

procedure THbDiffReviewBasket.SimulateBucketSelect(AShowAll: Boolean;
  ABucket: THbDiffBucket);
begin
  FShowAllBuckets := AShowAll;
  FActiveBucket := ABucket;
  FFocusedRowIndex := 0;
  ClampFocusedRow;
  Invalidate;
end;

function THbDiffReviewBasket.TriggerRowDisposition(ARowIdx: Integer;
  ADisp: THbDiffDisposition): TGateVerdict;
var
  LItems: TArray<THbDiffBasketItem>;
  LItem: THbDiffBasketItem;
  LReason: string;
begin
  Result := TGateVerdict.Rejected('DIFF_ITEM_NOT_FOUND');
  LItems := VisibleItems;
  if (ARowIdx < 0) or (ARowIdx > High(LItems)) then
    Exit;
  LItem := LItems[ARowIdx];
  LReason := '';
  if (ADisp = ddAccept) and
     ((LItem.Bucket = dbProtectedConfirmed) or
      (LItem.Protection.Level = plPinnedBaselineHard)) and
     Assigned(FOnOverrideReasonRequired) then
    FOnOverrideReasonRequired(Self, LItem.Id, LReason);
  Result := SimulateItemDisposition(LItem.Id, ADisp, LReason);
end;

function THbDiffReviewBasket.SimulateItemDisposition(const AItemId: string;
  ADisposition: THbDiffDisposition;
  const AOverrideReason: string): TGateVerdict;
begin
  Result := FModel.TrySetDisposition(AItemId, ADisposition, AOverrideReason, esHuman);
  if Result.IsApproved then
  begin
    FLastFeedbackText := '';
    FLastFeedbackIsError := False;
  end
  else
  begin
    FLastFeedbackIsError := True;
    if Result.Reason = 'DIFF_PROTECTED_REASON_REQUIRED' then
      FLastFeedbackText := '受保护项覆写需填写人工原因后方可采纳'
    else if Result.Reason = 'DIFF_NEEDS_REBASE' then
      FLastFeedbackText := '该差异已过期，请先重基后再采纳'
    else if Result.Reason = 'DIFF_PROTECTED_HUMAN_REQUIRED' then
      FLastFeedbackText := '受保护项仅允许人工确认采纳'
    else
      FLastFeedbackText := '操作未放行：' + Result.Reason;
  end;
  Invalidate;
  if Assigned(FOnDispositionChanged) then
    FOnDispositionChanged(Self, AItemId, ADisposition, Result);
end;

function THbDiffReviewBasket.CalcTabRect(AIndex: Integer; ANewPPI: Integer): TRect;
var
  LScale: Double;
  LPad, LGap, LTabH, LTabW, LLeft: Integer;
begin
  LScale := Max(96, ANewPPI) / 96.0;
  LPad := Round(FPadDip * LScale);
  LGap := Round(FGapDip * LScale);
  LTabH := Round(FTabBarDip * LScale);
  LTabW := Round(92.0 * LScale);
  if AIndex = 3 then
    LTabW := Round(124.0 * LScale);
  LLeft := LPad;
  if AIndex > 0 then
    LLeft := LLeft + AIndex * (Round(92.0 * LScale) + LGap);
  Result := Rect(LLeft, LPad, LLeft + LTabW, LPad + LTabH);
end;

function THbDiffReviewBasket.CalcRowRect(ARowIndex: Integer; ANewPPI: Integer): TRect;
var
  LScale: Double;
  LPad, LGap, LTop, LRowH: Integer;
begin
  LScale := Max(96, ANewPPI) / 96.0;
  LPad := Round(FPadDip * LScale);
  LGap := Round(FGapDip * LScale);
  LRowH := Round(FRowDip * LScale);
  LTop := LPad + Round(FTabBarDip * LScale) + LGap;
  if NeedsRebaseCount > 0 then
    LTop := LTop + Round(FBannerDip * LScale) + LGap;
  if FLastFeedbackText <> '' then
    LTop := LTop + Round(FFeedbackDip * LScale) + LGap;
  LTop := LTop + ARowIndex * (LRowH + LGap);
  Result := Rect(LPad, LTop, Max(LPad + 120, Width - LPad), LTop + LRowH);
end;

procedure THbDiffReviewBasket.CalcRowActionRects(const ARowR: TRect;
  ANewPPI: Integer; out AAcceptR, ARejectR, ADeferR: TRect);
var
  LScale: Double;
  LBtnW, LBtnH, LGap, LTop: Integer;
begin
  LScale := Max(96, ANewPPI) / 96.0;
  LBtnW := Round(54.0 * LScale);
  LBtnH := Round(26.0 * LScale);
  LGap := Round(5.0 * LScale);
  LTop := ARowR.Top + (ARowR.Height - LBtnH) div 2;
  ADeferR := Rect(ARowR.Right - Round(8.0 * LScale) - LBtnW, LTop,
    ARowR.Right - Round(8.0 * LScale), LTop + LBtnH);
  ARejectR := Rect(ADeferR.Left - LGap - LBtnW, LTop, ADeferR.Left - LGap, LTop + LBtnH);
  AAcceptR := Rect(ARejectR.Left - LGap - LBtnW, LTop, ARejectR.Left - LGap, LTop + LBtnH);
end;

function THbDiffReviewBasket.HitTestAll(X, Y: Integer; out AIsTab: Boolean;
  out ATabIdx, ARowIdx: Integer; out ADisp: THbDiffDisposition): Integer;
var
  I, LPPI: Integer;
  LPt: TPoint;
  LItems: TArray<THbDiffBasketItem>;
  LRowR, LAccR, LRejR, LDefR: TRect;
begin
  Result := 0;
  AIsTab := False;
  ATabIdx := -1;
  ARowIdx := -1;
  ADisp := ddPending;
  LPt := Point(X, Y);
  LPPI := GetControlPPI;

  for I := 0 to 3 do
    if PtInRect(CalcTabRect(I, LPPI), LPt) then
    begin
      AIsTab := True;
      ATabIdx := I;
      Exit(10 + I);
    end;

  LItems := VisibleItems;
  for I := 0 to High(LItems) do
  begin
    LRowR := CalcRowRect(I, LPPI);
    if LRowR.Top >= Height then
      Break;
    CalcRowActionRects(LRowR, LPPI, LAccR, LRejR, LDefR);
    if PtInRect(LAccR, LPt) then
    begin
      ARowIdx := I;
      ADisp := ddAccept;
      Exit(100 + I * 3);
    end;
    if PtInRect(LRejR, LPt) then
    begin
      ARowIdx := I;
      ADisp := ddReject;
      Exit(101 + I * 3);
    end;
    if PtInRect(LDefR, LPt) then
    begin
      ARowIdx := I;
      ADisp := ddDefer;
      Exit(102 + I * 3);
    end;
  end;
end;

procedure THbDiffReviewBasket.UpdateDpiMetrics(ANewPPI: Integer);
begin
  inherited UpdateDpiMetrics(ANewPPI);
  Invalidate;
end;

procedure THbDiffReviewBasket.ThemeChanged;
begin
  inherited ThemeChanged;
  Invalidate;
end;

procedure THbDiffReviewBasket.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  if FHoverHit <> 0 then
  begin
    FHoverHit := 0;
    Cursor := crDefault;
    Invalidate;
  end;
end;

procedure THbDiffReviewBasket.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  LIsTab: Boolean;
  LTabIdx, LRowIdx, LHit: Integer;
  LDisp: THbDiffDisposition;
begin
  inherited;
  LHit := HitTestAll(X, Y, LIsTab, LTabIdx, LRowIdx, LDisp);
  if LHit <> 0 then
    Cursor := crHandPoint
  else
    Cursor := crDefault;
  if LHit <> FHoverHit then
  begin
    FHoverHit := LHit;
    Invalidate;
  end;
end;

procedure THbDiffReviewBasket.WMGetDlgCode(var Message: TWMGetDlgCode);
begin
  inherited;
  Message.Result := Message.Result or DLGC_WANTARROWS or DLGC_WANTCHARS or DLGC_WANTALLKEYS;
end;

procedure THbDiffReviewBasket.DoEnter;
begin
  inherited DoEnter;
  ClampFocusedRow;
  Invalidate;
end;

procedure THbDiffReviewBasket.DoExit;
begin
  inherited DoExit;
  Invalidate;
end;

procedure THbDiffReviewBasket.KeyDown(var Key: Word; Shift: TShiftState);
var
  LMax: Integer;
begin
  inherited KeyDown(Key, Shift);
  if not Enabled then
    Exit;
  if Shift <> [] then
    Exit;
  LMax := VisibleCount - 1;
  case Key of
    VK_UP:
      if LMax >= 0 then
      begin
        FFocusedRowIndex := Max(0, FFocusedRowIndex - 1);
        Invalidate;
        Key := 0;
      end;
    VK_DOWN:
      if LMax >= 0 then
      begin
        FFocusedRowIndex := Min(LMax, FFocusedRowIndex + 1);
        Invalidate;
        Key := 0;
      end;
    VK_LEFT:
    begin
      CycleBucket(-1);
      Key := 0;
    end;
    VK_RIGHT:
    begin
      CycleBucket(1);
      Key := 0;
    end;
    VK_RETURN, Ord('A'):
      if LMax >= 0 then
      begin
        ClampFocusedRow;
        TriggerRowDisposition(FFocusedRowIndex, ddAccept);
        Key := 0;
      end;
    Ord('R'):
      if LMax >= 0 then
      begin
        ClampFocusedRow;
        TriggerRowDisposition(FFocusedRowIndex, ddReject);
        Key := 0;
      end;
    Ord('D'):
      if LMax >= 0 then
      begin
        ClampFocusedRow;
        TriggerRowDisposition(FFocusedRowIndex, ddDefer);
        Key := 0;
      end;
  end;
end;

procedure THbDiffReviewBasket.MouseDown(Button: TMouseButton; Shift: TShiftState;
  X, Y: Integer);
var
  LIsTab: Boolean;
  LTabIdx, LRowIdx: Integer;
  LDisp: THbDiffDisposition;
begin
  inherited;
  if (Button = mbLeft) and Enabled then
  begin
    if CanFocus then
      SetFocus;
    FPressedHit := HitTestAll(X, Y, LIsTab, LTabIdx, LRowIdx, LDisp);
    if (not LIsTab) and (LRowIdx >= 0) then
      FFocusedRowIndex := LRowIdx;
    Invalidate;
  end;
end;

procedure THbDiffReviewBasket.MouseUp(Button: TMouseButton; Shift: TShiftState;
  X, Y: Integer);
var
  LIsTab: Boolean;
  LTabIdx, LRowIdx, LHit: Integer;
  LDisp: THbDiffDisposition;
begin
  inherited;
  if (Button = mbLeft) and Enabled then
  begin
    LHit := HitTestAll(X, Y, LIsTab, LTabIdx, LRowIdx, LDisp);
    if (LHit <> 0) and (LHit = FPressedHit) then
    begin
      if LIsTab then
      begin
        case LTabIdx of
          0: SimulateBucketSelect(True);
          1: SimulateBucketSelect(False, dbAdded);
          2: SimulateBucketSelect(False, dbModified);
          3: SimulateBucketSelect(False, dbProtectedConfirmed);
        end;
      end
      else if LRowIdx >= 0 then
        TriggerRowDisposition(LRowIdx, LDisp);
    end;
    FPressedHit := 0;
    Invalidate;
  end;
end;

procedure THbDiffReviewBasket.DrawPill(G: TGPGraphics; const AR: TRect;
  const ACaption: string; AFont: TGPFont; ABg, ABorder, AInk: TAlphaColor;
  AEnabled: Boolean; AHitId: Integer);
var
  LR: TGPRectF;
  LPath: TGPGraphicsPath;
  LEffBg: TAlphaColor;
  LAlpha: Byte;
begin
  if AEnabled then
    LAlpha := 255
  else
    LAlpha := 102;
  LEffBg := ABg;
  if AEnabled and (FPressedHit = AHitId) then
    LEffBg := BlendAlphaColor(ABg, AInk, 0.16)
  else if AEnabled and (FHoverHit = AHitId) then
    LEffBg := BlendAlphaColor(ABg, AInk, 0.08);
  LR := MakeRect(Single(AR.Left) + 0.5, Single(AR.Top) + 0.5,
    Max(1.0, Single(AR.Width) - 1.0), Max(1.0, Single(AR.Height) - 1.0));
  LPath := HbCreateRoundRectPath(LR, ScaleDIP(6.0));
  try
    G.FillPath(THbGdiPlusScratchpad.SolidBrush(BasketColorToARGB(LEffBg, LAlpha)), LPath);
    G.DrawPath(THbGdiPlusScratchpad.Pen(BasketColorToARGB(ABorder, LAlpha), 1.0), LPath);
  finally
    LPath.Free;
  end;
  G.DrawString(PWideChar(ACaption), Length(ACaption), AFont, LR,
    THbGdiPlusScratchpad.StringFormatCenter,
    THbGdiPlusScratchpad.SolidBrush(BasketColorToARGB(AInk, LAlpha)));
end;

procedure THbDiffReviewBasket.Paint;
var
  G: TGPGraphics;
  Tokens: THbTokens;
  IsDark: Boolean;
  LPPI, I, LRebaseCnt: Integer;
  FontFam: TGPFontFamily;
  FontTitle, FontSmall: TGPFont;
  CardR, BannerR, TextR: TGPRectF;
  LPath: TGPGraphicsPath;
  LTabR, LRowR, LAccR, LRejR, LDefR: TRect;
  LTabText, LSummary, LMeta: string;
  LItems: TArray<THbDiffBasketItem>;
  LItem: THbDiffBasketItem;
  LSelectedTab: Boolean;
  LTabBg, LTabBorder, LTabInk, LRowBorder: TAlphaColor;
begin
  Tokens := GetTokens;
  IsDark := RelativeLuminance(Tokens.Surface) < 0.25;
  LPPI := GetControlPPI;
  LRebaseCnt := NeedsRebaseCount;

  G := TGPGraphics.Create(Canvas.Handle);
  try
    G.SetSmoothingMode(SmoothingModeAntiAlias);
    G.SetPixelOffsetMode(PixelOffsetModeHighQuality);
    G.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
    EraseBackground(G);
    CardR := MakeRect(0.5, 0.5, Max(1.0, Single(Width) - 1.0), Max(1.0, Single(Height) - 1.0));
    DrawWebRoundedSurface(G, CardR, ScaleDIP(Tokens.RadiusM), Tokens.Surface, Tokens.Border, 1, IsDark);

    FontFam := TGPFontFamily.Create(Tokens.FontFamily);
    try
      FontTitle := TGPFont.Create(FontFam, ScaleDIP(Tokens.SizeS), FontStyleBold, UnitPixel);
      FontSmall := TGPFont.Create(FontFam, ScaleDIP(Tokens.SizeXS), FontStyleRegular, UnitPixel);
      try
        for I := 0 to 3 do
        begin
          LTabR := CalcTabRect(I, LPPI);
          case I of
            0:
            begin
              LTabText := Format('全部 (%d)', [FModel.Count]);
              LSelectedTab := FShowAllBuckets;
            end;
            1:
            begin
              LTabText := Format('新增 (%d)', [BucketCount(dbAdded)]);
              LSelectedTab := (not FShowAllBuckets) and (FActiveBucket = dbAdded);
            end;
            2:
            begin
              LTabText := Format('修改 (%d)', [BucketCount(dbModified)]);
              LSelectedTab := (not FShowAllBuckets) and (FActiveBucket = dbModified);
            end;
          else
            begin
              LTabText := Format('受保护已确认 (%d)', [BucketCount(dbProtectedConfirmed)]);
              LSelectedTab := (not FShowAllBuckets) and (FActiveBucket = dbProtectedConfirmed);
            end;
          end;
          if LSelectedTab then
          begin
            LTabBg := BlendAlphaColor(Tokens.Surface, Tokens.Primary, 0.14);
            LTabBorder := Tokens.Primary;
            LTabInk := Tokens.Primary;
          end
          else
          begin
            LTabBg := Tokens.SurfaceAlt;
            LTabBorder := Tokens.Border;
            LTabInk := Tokens.InkMuted;
          end;
          DrawPill(G, LTabR, LTabText, FontSmall, LTabBg, LTabBorder, LTabInk, Enabled, 10 + I);
        end;

        if LRebaseCnt > 0 then
        begin
          BannerR := MakeRect(ScaleDIP(FPadDip) + 0.5,
            ScaleDIP(FPadDip + FTabBarDip + FGapDip) + 0.5,
            Max(40.0, Single(Width) - ScaleDIP(FPadDip * 2.0) - 1.0),
            ScaleDIP(FBannerDip));
          LPath := HbCreateRoundRectPath(BannerR, ScaleDIP(Tokens.RadiusS));
          try
            G.FillPath(THbGdiPlusScratchpad.SolidBrush(BasketColorToARGB(Tokens.Warning, 28)), LPath);
            G.DrawPath(THbGdiPlusScratchpad.Pen(BasketColorToARGB(Tokens.Warning, 160), 1.0), LPath);
          finally
            LPath.Free;
          end;
          LTabText := Format('提示：存在 %d 项过期差异（需重基后才可采纳）', [LRebaseCnt]);
          G.DrawString(PWideChar(LTabText), Length(LTabText), FontSmall,
            MakeRect(BannerR.X + ScaleDIP(8.0), BannerR.Y, BannerR.Width - ScaleDIP(16.0), BannerR.Height),
            THbGdiPlusScratchpad.StringFormatNear,
            THbGdiPlusScratchpad.SolidBrush(BasketColorToARGB(Tokens.Warning)));
        end;

        if FLastFeedbackText <> '' then
        begin
          var LFbTopDip: Single := FPadDip + FTabBarDip + FGapDip;
          if LRebaseCnt > 0 then
            LFbTopDip := LFbTopDip + FBannerDip + FGapDip;
          var LFbColor: TAlphaColor;
          if FLastFeedbackIsError then
            LFbColor := Tokens.Danger
          else
            LFbColor := Tokens.Warning;
          var LFbRect: TGPRectF := MakeRect(ScaleDIP(FPadDip) + 0.5,
            ScaleDIP(LFbTopDip) + 0.5,
            Max(40.0, Single(Width) - ScaleDIP(FPadDip * 2.0) - 1.0),
            ScaleDIP(FFeedbackDip));
          LPath := HbCreateRoundRectPath(LFbRect, ScaleDIP(Tokens.RadiusS));
          try
            G.FillPath(THbGdiPlusScratchpad.SolidBrush(BasketColorToARGB(LFbColor, 26)), LPath);
            G.DrawPath(THbGdiPlusScratchpad.Pen(BasketColorToARGB(LFbColor, 175), 1.0), LPath);
          finally
            LPath.Free;
          end;
          G.DrawString(PWideChar(FLastFeedbackText), Length(FLastFeedbackText), FontSmall,
            MakeRect(LFbRect.X + ScaleDIP(8.0), LFbRect.Y, LFbRect.Width - ScaleDIP(16.0), LFbRect.Height),
            THbGdiPlusScratchpad.StringFormatNear,
            THbGdiPlusScratchpad.SolidBrush(BasketColorToARGB(LFbColor)));
        end;

        LItems := VisibleItems;
        ClampFocusedRow;
        if Focused and (Length(LItems) = 0) then
        begin
          LPath := HbCreateRoundRectPath(CardR, ScaleDIP(Tokens.RadiusM));
          try
            G.DrawPath(THbGdiPlusScratchpad.Pen(BasketColorToARGB(Tokens.FocusRing), 2.0), LPath);
          finally
            LPath.Free;
          end;
        end;
        for I := 0 to High(LItems) do
        begin
          LRowR := CalcRowRect(I, LPPI);
          if LRowR.Top >= Height then
            Break;
          LItem := LItems[I];
          if LItem.NeedsRebase then
            LRowBorder := Tokens.Warning
          else if LItem.Bucket = dbProtectedConfirmed then
            LRowBorder := Tokens.Danger
          else
            LRowBorder := Tokens.Border;
          TextR := MakeRect(Single(LRowR.Left) + 0.5, Single(LRowR.Top) + 0.5,
            Max(1.0, Single(LRowR.Width) - 1.0), Max(1.0, Single(LRowR.Height) - 1.0));
          LPath := HbCreateRoundRectPath(TextR, ScaleDIP(Tokens.RadiusS));
          try
            G.FillPath(THbGdiPlusScratchpad.SolidBrush(BasketColorToARGB(Tokens.SurfaceAlt)), LPath);
            if Focused and (I = FFocusedRowIndex) then
              G.DrawPath(THbGdiPlusScratchpad.Pen(BasketColorToARGB(Tokens.FocusRing), 2.0), LPath)
            else
              G.DrawPath(THbGdiPlusScratchpad.Pen(BasketColorToARGB(LRowBorder, 180), 1.0), LPath);
          finally
            LPath.Free;
          end;

          CalcRowActionRects(LRowR, LPPI, LAccR, LRejR, LDefR);
          LSummary := Format('[%s] %s', [HbDiffBucketToLabel(LItem.Bucket), LItem.TargetLabel]);
          LMeta := Format('%s -> %s · %s', [LItem.OldValue, LItem.NewValue,
            HbDiffDispositionToLabel(LItem.Disposition)]);
          G.DrawString(PWideChar(LSummary), Length(LSummary), FontTitle,
            MakeRect(Single(LRowR.Left) + ScaleDIP(8.0), Single(LRowR.Top) + ScaleDIP(6.0),
              Max(40.0, Single(LAccR.Left - LRowR.Left) - ScaleDIP(14.0)), ScaleDIP(20.0)),
            THbGdiPlusScratchpad.StringFormatNear,
            THbGdiPlusScratchpad.SolidBrush(BasketColorToARGB(Tokens.Ink)));
          G.DrawString(PWideChar(LMeta), Length(LMeta), FontSmall,
            MakeRect(Single(LRowR.Left) + ScaleDIP(8.0), Single(LRowR.Top) + ScaleDIP(27.0),
              Max(40.0, Single(LAccR.Left - LRowR.Left) - ScaleDIP(14.0)), ScaleDIP(18.0)),
            THbGdiPlusScratchpad.StringFormatNear,
            THbGdiPlusScratchpad.SolidBrush(BasketColorToARGB(Tokens.InkMuted)));

          DrawPill(G, LAccR, '采纳', FontSmall, Tokens.Surface, Tokens.Border, Tokens.Ink,
            Enabled and (not LItem.NeedsRebase), 100 + I * 3);
          DrawPill(G, LRejR, '拒绝', FontSmall, Tokens.Surface, Tokens.Border, Tokens.Ink,
            Enabled, 101 + I * 3);
          DrawPill(G, LDefR, '暂缓', FontSmall, Tokens.Surface, Tokens.Border, Tokens.Ink,
            Enabled, 102 + I * 3);
        end;
      finally
        FontSmall.Free;
        FontTitle.Free;
      end;
    finally
      FontFam.Free;
    end;
  finally
    G.Free;
  end;
end;

end.
