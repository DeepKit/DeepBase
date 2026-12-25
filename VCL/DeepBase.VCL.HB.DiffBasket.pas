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

  /// <summary>
  /// Standalone vector diff review basket reusable across any surface.
  /// </summary>
  THbDiffReviewBasket = class(THbCustomControl)
  private
    FModel: THbDiffReviewBasketModel;
    FShowAllBuckets: Boolean;
    FActiveBucket: THbDiffBucket;
    FHoverHit: Integer;
    FPressedHit: Integer;
    FOnDispositionChanged: THbDiffBasketDispositionEvent;

    FPadDip: Single;
    FTabBarDip: Single;
    FBannerDip: Single;
    FRowDip: Single;
    FGapDip: Single;

    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
    function VisibleItems: TArray<THbDiffBasketItem>;
    function CalcTabRect(AIndex: Integer; ANewPPI: Integer): TRect;
    function CalcRowRect(ARowIndex: Integer; ANewPPI: Integer): TRect;
    procedure CalcRowActionRects(const ARowR: TRect; ANewPPI: Integer;
      out AAcceptR, ARejectR, ADeferR: TRect);
    function HitTestAll(X, Y: Integer; out AIsTab: Boolean;
      out ATabIdx, ARowIdx: Integer; out ADisp: THbDiffDisposition): Integer;
    procedure DrawPill(G: TGPGraphics; const AR: TRect; const ACaption: string;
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
  published
    property Align;
    property Anchors;
    property Enabled;
    property Visible;
    property OnDispositionChanged: THbDiffBasketDispositionEvent
      read FOnDispositionChanged write FOnDispositionChanged;
  end;

implementation

function BasketColorToARGB(AColor: TAlphaColor; AAlpha: Byte = 255): ARGB;
var
  LEffAlpha: Byte;
begin
  LEffAlpha := Byte(Round(((AColor shr 24) and $FF) * (AAlpha / 255.0)));
  Result := (ARGB(LEffAlpha) shl 24) or (AColor and $00FFFFFF);
end;

{ THbDiffReviewBasket }

constructor THbDiffReviewBasket.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  DoubleBuffered := True;
  FModel := THbDiffReviewBasketModel.Create;
  FShowAllBuckets := True;
  FActiveBucket := dbAdded;
  FHoverHit := 0;
  FPressedHit := 0;

  FPadDip := 10.0;
  FTabBarDip := 30.0;
  FBannerDip := 26.0;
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

procedure THbDiffReviewBasket.SimulateBucketSelect(AShowAll: Boolean;
  ABucket: THbDiffBucket);
begin
  FShowAllBuckets := AShowAll;
  FActiveBucket := ABucket;
  Invalidate;
end;

function THbDiffReviewBasket.SimulateItemDisposition(const AItemId: string;
  ADisposition: THbDiffDisposition;
  const AOverrideReason: string): TGateVerdict;
begin
  Result := FModel.TrySetDisposition(AItemId, ADisposition, AOverrideReason, esHuman);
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
    FPressedHit := HitTestAll(X, Y, LIsTab, LTabIdx, LRowIdx, LDisp);
    Invalidate;
  end;
end;

procedure THbDiffReviewBasket.MouseUp(Button: TMouseButton; Shift: TShiftState;
  X, Y: Integer);
var
  LIsTab: Boolean;
  LTabIdx, LRowIdx, LHit: Integer;
  LDisp: THbDiffDisposition;
  LItems: TArray<THbDiffBasketItem>;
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
      else
      begin
        LItems := VisibleItems;
        if (LRowIdx >= 0) and (LRowIdx <= High(LItems)) then
          SimulateItemDisposition(LItems[LRowIdx].Id, LDisp);
      end;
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

        LItems := VisibleItems;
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
