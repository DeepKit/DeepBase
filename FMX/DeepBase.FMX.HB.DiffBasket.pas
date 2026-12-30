{ 1. 复用检查：现有最近邻是 DeepBase/VCL/DeepBase.VCL.HB.DiffBasket.pas:THbDiffReviewBasket 与 DeepBase/Core/DeepBase.HB.DiffBasket.Types.pas:THbDiffReviewBasketModel（实际读取）。
  2. 不复用理由：VCL 版本依赖 Winapi.GDIPOBJ / Vcl.Controls，无法用于 FireMonkey 跨平台界面；核心模型不含 UI 渲染与交互；需独立 FMX 控件适配层。
  3. 落位：DeepBase/FMX/ 既有 Layout 条目（同级 DeepBase.FMX.HB.Choice.pas / Controls.pas）。 }

unit DeepBase.FMX.HB.DiffBasket;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  FMX.Types,
  FMX.Controls,
  FMX.Graphics,
  DeepBase.EHAI.Types,
  DeepBase.Gate.Verdict,
  DeepBase.ICS.Protection,
  DeepBase.HB.Core,
  DeepBase.HB.Semantics.Types,
  DeepBase.HB.DiffBasket.Types,
  DeepBase.FMX.HB.Theme,
  DeepBase.FMX.HB.Controls,
  DeepBase.FMX.HB.Controls.Primitives;

type
  THbFmxDiffBasketDispositionEvent = procedure(Sender: TObject;
    const AItemId: string; ADisposition: THbDiffDisposition;
    const AVerdict: TGateVerdict) of object;

  THbFmxDiffOverrideReasonEvent = procedure(Sender: TObject;
    const AItemId: string; var AOverrideReason: string) of object;

  /// <summary>
  /// Standalone vector-rendered FMX diff review basket consuming
  /// THbDiffReviewBasketModel (新增 / 修改 / 受保护已确认 + 全部 tabs,
  /// 采纳 / 拒绝 / 暂缓 pills, amber NeedsRebase banner).
  /// </summary>
  THbFmxDiffReviewBasket = class(THbFmxControl)
  private
    FModel: THbDiffReviewBasketModel;
    FShowAllBuckets: Boolean;
    FActiveBucket: THbDiffBucket;
    FFocusedRowIndex: Integer;
    FHoverHit: Integer;
    FPressedHit: Integer;
    FLastFeedbackText: string;
    FLastFeedbackIsError: Boolean;
    FOnDispositionChanged: THbFmxDiffBasketDispositionEvent;
    FOnOverrideReasonRequired: THbFmxDiffOverrideReasonEvent;

    FPadDip: Single;
    FTabBarDip: Single;
    FBannerDip: Single;
    FFeedbackDip: Single;
    FRowDip: Single;
    FGapDip: Single;

    function VisibleItems: TArray<THbDiffBasketItem>;
    function CalcTabRect(AIndex: Integer; const ARect: TRectF): TRectF;
    function CalcRowRect(ARowIndex: Integer; const ARect: TRectF): TRectF;
    procedure CalcRowActionRects(const ARowR: TRectF;
      out AAcceptR, ARejectR, ADeferR: TRectF);
    function HitTestAll(X, Y: Single; out AIsTab: Boolean;
      out ATabIdx, ARowIdx: Integer; out ADisp: THbDiffDisposition): Integer;
    function TriggerRowDisposition(ARowIdx: Integer;
      ADisp: THbDiffDisposition): TGateVerdict;
    procedure CycleBucket(AStep: Integer);
    procedure ClampFocusedRow;
    procedure DrawPill(const Canvas: TCanvas; const AR: TRectF;
      const ACaption: string; ABg, ABorder, AInk: TAlphaColor;
      AEnabled: Boolean; AHitId: Integer);
  protected
    procedure DrawHbControl(const Canvas: TCanvas; const ARect: TRectF;
      const Tokens: THbTokens); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Single); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState;
      X, Y: Single); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState;
      X, Y: Single); override;
    procedure DoMouseLeave; override;
    procedure KeyDown(var Key: Word; var KeyChar: WideChar;
      Shift: TShiftState); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure AddProposal(const AItem: THbDiffBasketItem);
    procedure Clear;
    function RefreshFreshness(const ACurrentSessionId: string;
      ACurrentRevision: Int64; const ACurrentObservableHash: string;
      AMinRequestGen: Int64; const ANowUtc: TEhaiUtc): Integer;

    procedure SimulateBucketSelect(AShowAll: Boolean;
      ABucket: THbDiffBucket = dbAdded);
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
    property LastFeedbackIsError: Boolean read FLastFeedbackIsError;
  published
    property Align;
    property Anchors;
    property Enabled;
    property TabOrder;
    property TabStop;
    property Visible;
    property OnDispositionChanged: THbFmxDiffBasketDispositionEvent
      read FOnDispositionChanged write FOnDispositionChanged;
    property OnOverrideReasonRequired: THbFmxDiffOverrideReasonEvent
      read FOnOverrideReasonRequired write FOnOverrideReasonRequired;
  end;

  THbDiffReviewBasket = THbFmxDiffReviewBasket;

implementation

const
  TAB_TITLES: array[0..3] of string = ('全部', '新增', '修改', '受保护已确认');

{ THbFmxDiffReviewBasket }

constructor THbFmxDiffReviewBasket.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FModel := THbDiffReviewBasketModel.Create;
  FShowAllBuckets := True;
  FActiveBucket := dbAdded;
  FFocusedRowIndex := 0;
  FHoverHit := 0;
  FPressedHit := 0;
  FLastFeedbackText := '';
  FLastFeedbackIsError := False;
  FPadDip := 12.0;
  FTabBarDip := 32.0;
  FBannerDip := 30.0;
  FFeedbackDip := 22.0;
  FRowDip := 64.0;
  FGapDip := 8.0;
  CanFocus := True;
  TabStop := True;
  Cursor := crHandPoint;
  Width := 620;
  Height := 300;
end;

destructor THbFmxDiffReviewBasket.Destroy;
begin
  FreeAndNil(FModel);
  inherited Destroy;
end;

function THbFmxDiffReviewBasket.VisibleItems: TArray<THbDiffBasketItem>;
begin
  if FShowAllBuckets then
    Result := FModel.GetAllItems
  else
    Result := FModel.GetBucketItems(FActiveBucket);
end;

function THbFmxDiffReviewBasket.BucketCount(ABucket: THbDiffBucket): Integer;
begin
  Result := FModel.BucketCount(ABucket);
end;

function THbFmxDiffReviewBasket.NeedsRebaseCount: Integer;
begin
  Result := FModel.NeedsRebaseCount;
end;

function THbFmxDiffReviewBasket.VisibleCount: Integer;
begin
  Result := Length(VisibleItems);
end;

procedure THbFmxDiffReviewBasket.ClampFocusedRow;
var
  LCount: Integer;
begin
  LCount := VisibleCount;
  if LCount <= 0 then
    FFocusedRowIndex := 0
  else if FFocusedRowIndex >= LCount then
    FFocusedRowIndex := LCount - 1
  else if FFocusedRowIndex < 0 then
    FFocusedRowIndex := 0;
end;

procedure THbFmxDiffReviewBasket.AddProposal(const AItem: THbDiffBasketItem);
begin
  FModel.AddOrUpdateItem(AItem);
  ClampFocusedRow;
  Repaint;
end;

procedure THbFmxDiffReviewBasket.Clear;
begin
  FModel.Clear;
  FFocusedRowIndex := 0;
  FLastFeedbackText := '';
  FLastFeedbackIsError := False;
  Repaint;
end;

function THbFmxDiffReviewBasket.RefreshFreshness(
  const ACurrentSessionId: string; ACurrentRevision: Int64;
  const ACurrentObservableHash: string; AMinRequestGen: Int64;
  const ANowUtc: TEhaiUtc): Integer;
begin
  Result := FModel.ValidateFreshness(ACurrentSessionId, ACurrentRevision,
    ACurrentObservableHash, AMinRequestGen, ANowUtc);
  if Result > 0 then
  begin
    FLastFeedbackText := Format('检测到 %d 项基线变化，需重基后才能采纳。', [Result]);
    FLastFeedbackIsError := True;
  end;
  Repaint;
end;

procedure THbFmxDiffReviewBasket.SimulateBucketSelect(AShowAll: Boolean;
  ABucket: THbDiffBucket);
begin
  FShowAllBuckets := AShowAll;
  FActiveBucket := ABucket;
  FFocusedRowIndex := 0;
  ClampFocusedRow;
  Repaint;
end;

function THbFmxDiffReviewBasket.SimulateItemDisposition(const AItemId: string;
  ADisposition: THbDiffDisposition; const AOverrideReason: string): TGateVerdict;
var
  LReason: string;
begin
  LReason := AOverrideReason;
  Result := FModel.TrySetDisposition(AItemId, ADisposition, LReason, esHuman);
  if (not Result.IsApproved) and (Result.Reason = 'DIFF_PROTECTED_REASON_REQUIRED') then
  begin
    if Assigned(FOnOverrideReasonRequired) then
    begin
      FOnOverrideReasonRequired(Self, AItemId, LReason);
      if Trim(LReason) <> '' then
        Result := FModel.TrySetDisposition(AItemId, ADisposition, LReason, esHuman);
    end;
  end;
  if Result.IsApproved then
  begin
    FLastFeedbackText := Format('已更新：%s', [HbDiffDispositionToLabel(ADisposition)]);
    FLastFeedbackIsError := False;
  end
  else
  begin
    FLastFeedbackIsError := True;
    if Result.Reason = 'DIFF_NEEDS_REBASE' then
      FLastFeedbackText := '基线已过期，需重基后再采纳。'
    else if Result.Reason = 'DIFF_PROTECTED_REASON_REQUIRED' then
      FLastFeedbackText := '受保护确认项必须填写覆写理由。'
    else
      FLastFeedbackText := '操作未放行：' + Result.Reason;
  end;
  if Assigned(FOnDispositionChanged) then
    FOnDispositionChanged(Self, AItemId, ADisposition, Result);
  Repaint;
end;

function THbFmxDiffReviewBasket.CalcTabRect(AIndex: Integer;
  const ARect: TRectF): TRectF;
var
  LAvailW, LTabW, LLeft, LTop: Single;
begin
  LAvailW := Max(120.0, ARect.Width - FPadDip * 2.0 - FGapDip * 3.0);
  LTabW := LAvailW / 4.0;
  LLeft := ARect.Left + FPadDip + AIndex * (LTabW + FGapDip);
  LTop := ARect.Top + FPadDip;
  Result := RectF(LLeft, LTop, LLeft + LTabW, LTop + FTabBarDip);
end;

function THbFmxDiffReviewBasket.CalcRowRect(ARowIndex: Integer;
  const ARect: TRectF): TRectF;
var
  LTop: Single;
begin
  LTop := ARect.Top + FPadDip + FTabBarDip + FGapDip;
  if FModel.NeedsRebaseCount > 0 then
    LTop := LTop + FBannerDip + FGapDip;
  if FLastFeedbackText <> '' then
    LTop := LTop + FFeedbackDip + 4.0;
  LTop := LTop + ARowIndex * (FRowDip + FGapDip);
  Result := RectF(ARect.Left + FPadDip, LTop, ARect.Right - FPadDip, LTop + FRowDip);
end;

procedure THbFmxDiffReviewBasket.CalcRowActionRects(const ARowR: TRectF;
  out AAcceptR, ARejectR, ADeferR: TRectF);
var
  LPillW, LPillH, LTop, LGap, LRight: Single;
begin
  LPillW := 54.0;
  LPillH := 26.0;
  LGap := 6.0;
  LTop := ARowR.Top + (ARowR.Height - LPillH) * 0.5;
  LRight := ARowR.Right - 10.0;
  ADeferR := RectF(LRight - LPillW, LTop, LRight, LTop + LPillH);
  LRight := ADeferR.Left - LGap;
  ARejectR := RectF(LRight - LPillW, LTop, LRight, LTop + LPillH);
  LRight := ARejectR.Left - LGap;
  AAcceptR := RectF(LRight - LPillW, LTop, LRight, LTop + LPillH);
end;

function THbFmxDiffReviewBasket.HitTestAll(X, Y: Single; out AIsTab: Boolean;
  out ATabIdx, ARowIdx: Integer; out ADisp: THbDiffDisposition): Integer;
var
  I: Integer;
  LPt: TPointF;
  LBounds, LR, LAccR, LRejR, LDefR: TRectF;
  LItems: TArray<THbDiffBasketItem>;
begin
  Result := 0;
  AIsTab := False;
  ATabIdx := -1;
  ARowIdx := -1;
  ADisp := ddPending;
  LPt := PointF(X, Y);
  LBounds := LocalRect;

  for I := 0 to 3 do
    if CalcTabRect(I, LBounds).Contains(LPt) then
    begin
      AIsTab := True;
      ATabIdx := I;
      Exit(10 + I);
    end;

  LItems := VisibleItems;
  for I := 0 to High(LItems) do
  begin
    LR := CalcRowRect(I, LBounds);
    if LR.Top > LBounds.Bottom - FPadDip then
      Break;
    if LR.Contains(LPt) then
    begin
      ARowIdx := I;
      CalcRowActionRects(LR, LAccR, LRejR, LDefR);
      if LAccR.Contains(LPt) then
      begin
        ADisp := ddAccept;
        Exit(1000 + I * 10 + 1);
      end;
      if LRejR.Contains(LPt) then
      begin
        ADisp := ddReject;
        Exit(1000 + I * 10 + 2);
      end;
      if LDefR.Contains(LPt) then
      begin
        ADisp := ddDefer;
        Exit(1000 + I * 10 + 3);
      end;
      Exit(2000 + I);
    end;
  end;
end;

function THbFmxDiffReviewBasket.TriggerRowDisposition(ARowIdx: Integer;
  ADisp: THbDiffDisposition): TGateVerdict;
var
  LItems: TArray<THbDiffBasketItem>;
begin
  LItems := VisibleItems;
  if (ARowIdx < 0) or (ARowIdx > High(LItems)) then
    Exit(TGateVerdict.Rejected('DIFF_ROW_OUT_OF_RANGE'));
  Result := SimulateItemDisposition(LItems[ARowIdx].Id, ADisp);
end;

procedure THbFmxDiffReviewBasket.CycleBucket(AStep: Integer);
var
  LCur: Integer;
begin
  if FShowAllBuckets then
    LCur := 0
  else
    LCur := Ord(FActiveBucket) + 1;
  LCur := (LCur + AStep + 4) mod 4;
  if LCur = 0 then
    SimulateBucketSelect(True, dbAdded)
  else
    SimulateBucketSelect(False, THbDiffBucket(LCur - 1));
end;

procedure THbFmxDiffReviewBasket.MouseMove(Shift: TShiftState; X, Y: Single);
var
  LIsTab: Boolean;
  LTab, LRow, LHit: Integer;
  LDisp: THbDiffDisposition;
begin
  inherited;
  if not Enabled then
    Exit;
  LHit := HitTestAll(X, Y, LIsTab, LTab, LRow, LDisp);
  if LHit <> FHoverHit then
  begin
    FHoverHit := LHit;
    Repaint;
  end;
end;

procedure THbFmxDiffReviewBasket.MouseDown(Button: TMouseButton;
  Shift: TShiftState; X, Y: Single);
var
  LIsTab: Boolean;
  LTab, LRow, LHit: Integer;
  LDisp: THbDiffDisposition;
begin
  inherited;
  if not Enabled then
    Exit;
  if CanFocus then
    SetFocus;
  if Button <> TMouseButton.mbLeft then
    Exit;
  LHit := HitTestAll(X, Y, LIsTab, LTab, LRow, LDisp);
  FPressedHit := LHit;
  if (LRow >= 0) and (LRow <> FFocusedRowIndex) then
    FFocusedRowIndex := LRow;
  Repaint;
end;

procedure THbFmxDiffReviewBasket.MouseUp(Button: TMouseButton;
  Shift: TShiftState; X, Y: Single);
var
  LIsTab: Boolean;
  LTab, LRow, LHit, LOldPress: Integer;
  LDisp: THbDiffDisposition;
begin
  inherited;
  LOldPress := FPressedHit;
  FPressedHit := 0;
  if (not Enabled) or (Button <> TMouseButton.mbLeft) then
  begin
    Repaint;
    Exit;
  end;
  LHit := HitTestAll(X, Y, LIsTab, LTab, LRow, LDisp);
  if (LHit <> 0) and (LHit = LOldPress) then
  begin
    if LIsTab then
    begin
      if LTab = 0 then
        SimulateBucketSelect(True, dbAdded)
      else
        SimulateBucketSelect(False, THbDiffBucket(LTab - 1));
    end
    else if (LHit >= 1000) and (LHit < 2000) then
      TriggerRowDisposition(LRow, LDisp);
  end;
  Repaint;
end;

procedure THbFmxDiffReviewBasket.DoMouseLeave;
begin
  inherited;
  if (FHoverHit <> 0) or (FPressedHit <> 0) then
  begin
    FHoverHit := 0;
    FPressedHit := 0;
    Repaint;
  end;
end;

procedure THbFmxDiffReviewBasket.KeyDown(var Key: Word; var KeyChar: WideChar;
  Shift: TShiftState);
var
  LCount: Integer;
begin
  if not Enabled then
  begin
    inherited;
    Exit;
  end;
  LCount := VisibleCount;
  case Key of
    vkLeft:  begin CycleBucket(-1); Key := 0; end;
    vkRight: begin CycleBucket(1); Key := 0; end;
    vkUp:
      if LCount > 0 then
      begin
        FFocusedRowIndex := Max(0, FFocusedRowIndex - 1);
        Key := 0;
        Repaint;
      end;
    vkDown:
      if LCount > 0 then
      begin
        FFocusedRowIndex := Min(LCount - 1, FFocusedRowIndex + 1);
        Key := 0;
        Repaint;
      end;
    vkReturn:
      if LCount > 0 then
      begin
        TriggerRowDisposition(FFocusedRowIndex, ddAccept);
        Key := 0;
      end;
    vkDelete:
      if LCount > 0 then
      begin
        TriggerRowDisposition(FFocusedRowIndex, ddReject);
        Key := 0;
      end;
    vkSpace:
      if LCount > 0 then
      begin
        TriggerRowDisposition(FFocusedRowIndex, ddDefer);
        Key := 0;
      end;
  else
    inherited;
  end;
end;

procedure THbFmxDiffReviewBasket.DrawPill(const Canvas: TCanvas;
  const AR: TRectF; const ACaption: string; ABg, ABorder, AInk: TAlphaColor;
  AEnabled: Boolean; AHitId: Integer);
var
  LFill, LStroke, LText: TAlphaColor;
  LAlpha: Single;
begin
  LAlpha := 1.0;
  LFill := ABg;
  LStroke := ABorder;
  LText := AInk;
  if not AEnabled then
    LAlpha := 0.45
  else if FPressedHit = AHitId then
    LFill := HbScaleAlpha(ABorder, 0.25)
  else if FHoverHit = AHitId then
    LFill := HbScaleAlpha(ABorder, 0.14);

  Canvas.Fill.Kind := TBrushKind.Solid;
  Canvas.Fill.Color := LFill;
  Canvas.FillRect(AR, 6, 6, AllCorners, LAlpha);
  Canvas.Stroke.Kind := TBrushKind.Solid;
  Canvas.Stroke.Color := LStroke;
  Canvas.Stroke.Thickness := 1.0;
  Canvas.DrawRect(AR, 6, 6, AllCorners, LAlpha);
  Canvas.Fill.Color := LText;
  Canvas.Font.Size := 11.5;
  Canvas.Font.Style := [TFontStyle.fsBold];
  Canvas.FillText(AR, ACaption, False, LAlpha, [],
    TTextAlign.Center, TTextAlign.Center);
end;

procedure THbFmxDiffReviewBasket.DrawHbControl(const Canvas: TCanvas;
  const ARect: TRectF; const Tokens: THbTokens);
var
  I, LRebaseCount: Integer;
  LTabR, LBannerR, LFeedR, LR, LAccR, LRejR, LDefR, LTextR, LBadgeR: TRectF;
  LItems: TArray<THbDiffBasketItem>;
  LItem: THbDiffBasketItem;
  LActive: Boolean;
  LCount: Integer;
  LCap, LValStr: string;
  LState: THbControlState;
begin
  LState := GetEffectiveState;
  Canvas.Font.Family := Tokens.FontFamily;

  // Background card
  Canvas.Fill.Kind := TBrushKind.Solid;
  Canvas.Fill.Color := Tokens.Surface;
  Canvas.FillRect(ARect, Tokens.RadiusM, Tokens.RadiusM, AllCorners, 1.0);
  Canvas.Stroke.Kind := TBrushKind.Solid;
  if LState = stFocused then
  begin
    Canvas.Stroke.Color := Tokens.FocusRing;
    Canvas.Stroke.Thickness := 2.0;
  end
  else
  begin
    Canvas.Stroke.Color := Tokens.Border;
    Canvas.Stroke.Thickness := 1.0;
  end;
  Canvas.DrawRect(ARect, Tokens.RadiusM, Tokens.RadiusM, AllCorners, 1.0);

  // 1. Bucket tabs
  for I := 0 to 3 do
  begin
    LTabR := CalcTabRect(I, ARect);
    if I = 0 then
    begin
      LActive := FShowAllBuckets;
      LCount := FModel.Count;
    end
    else
    begin
      LActive := (not FShowAllBuckets) and (Ord(FActiveBucket) = I - 1);
      LCount := FModel.BucketCount(THbDiffBucket(I - 1));
    end;
    LCap := Format('%s (%d)', [TAB_TITLES[I], LCount]);
    if LActive then
      DrawPill(Canvas, LTabR, LCap, Tokens.Soft, Tokens.Primary, Tokens.Primary,
        Enabled, 10 + I)
    else
      DrawPill(Canvas, LTabR, LCap, Tokens.SurfaceAlt, Tokens.Border,
        Tokens.InkMuted, Enabled, 10 + I);
  end;

  // 2. Amber NeedsRebase warning banner
  LRebaseCount := FModel.NeedsRebaseCount;
  if LRebaseCount > 0 then
  begin
    LBannerR := RectF(ARect.Left + FPadDip, ARect.Top + FPadDip + FTabBarDip + FGapDip,
      ARect.Right - FPadDip, ARect.Top + FPadDip + FTabBarDip + FGapDip + FBannerDip);
    Canvas.Fill.Color := Tokens.WarningSoft;
    Canvas.FillRect(LBannerR, Tokens.RadiusS, Tokens.RadiusS, AllCorners, 1.0);
    Canvas.Stroke.Color := Tokens.Warning;
    Canvas.Stroke.Thickness := 1.0;
    Canvas.DrawRect(LBannerR, Tokens.RadiusS, Tokens.RadiusS, AllCorners, 1.0);
    Canvas.Fill.Color := Tokens.Ink;
    Canvas.Font.Size := 11.5;
    Canvas.Font.Style := [TFontStyle.fsBold];
    Canvas.FillText(RectF(LBannerR.Left + 10, LBannerR.Top, LBannerR.Right - 10,
      LBannerR.Bottom), Format('! 存在 %d 项基线已过期（需重基），采纳已被拦截。', [LRebaseCount]),
      False, 1.0, [], TTextAlign.Leading, TTextAlign.Center);
  end;

  // 3. Feedback strip
  if FLastFeedbackText <> '' then
  begin
    LFeedR := RectF(ARect.Left + FPadDip,
      ARect.Top + FPadDip + FTabBarDip + FGapDip +
        IfThen(LRebaseCount > 0, FBannerDip + FGapDip, 0),
      ARect.Right - FPadDip,
      ARect.Top + FPadDip + FTabBarDip + FGapDip +
        IfThen(LRebaseCount > 0, FBannerDip + FGapDip, 0) + FFeedbackDip);
    if FLastFeedbackIsError then
      Canvas.Fill.Color := Tokens.Danger
    else
      Canvas.Fill.Color := Tokens.Success;
    Canvas.Font.Size := 11.0;
    Canvas.Font.Style := [];
    Canvas.FillText(LFeedR, FLastFeedbackText, False, 1.0, [],
      TTextAlign.Leading, TTextAlign.Center);
  end;

  // 4. Rows
  LItems := VisibleItems;
  if Length(LItems) = 0 then
  begin
    LR := CalcRowRect(0, ARect);
    Canvas.Fill.Color := Tokens.InkMuted;
    Canvas.Font.Size := 12.0;
    Canvas.Font.Style := [];
    Canvas.FillText(LR, '当前分组暂无待审变更。', False, 1.0, [],
      TTextAlign.Center, TTextAlign.Center);
    Exit;
  end;

  for I := 0 to High(LItems) do
  begin
    LItem := LItems[I];
    LR := CalcRowRect(I, ARect);
    if LR.Top > ARect.Bottom - FPadDip then
      Break;

    if LItem.NeedsRebase then
      Canvas.Fill.Color := Tokens.WarningSoft
    else
      Canvas.Fill.Color := Tokens.SurfaceAlt;
    Canvas.FillRect(LR, Tokens.RadiusS, Tokens.RadiusS, AllCorners, 1.0);

    if (I = FFocusedRowIndex) and (LState = stFocused) then
    begin
      Canvas.Stroke.Color := Tokens.FocusRing;
      Canvas.Stroke.Thickness := 2.0;
    end
    else if LItem.NeedsRebase then
    begin
      Canvas.Stroke.Color := Tokens.Warning;
      Canvas.Stroke.Thickness := 1.2;
    end
    else
    begin
      Canvas.Stroke.Color := Tokens.Border;
      Canvas.Stroke.Thickness := 1.0;
    end;
    Canvas.DrawRect(LR, Tokens.RadiusS, Tokens.RadiusS, AllCorners, 1.0);

    CalcRowActionRects(LR, LAccR, LRejR, LDefR);

    // Status pill
    LBadgeR := RectF(LR.Left + 10, LR.Top + 10, LR.Left + 92, LR.Top + 28);
    Canvas.Fill.Color := Tokens.Soft;
    Canvas.FillRect(LBadgeR, 4, 4, AllCorners, 1.0);
    Canvas.Fill.Color := Tokens.Primary;
    Canvas.Font.Size := 10.5;
    Canvas.Font.Style := [TFontStyle.fsBold];
    Canvas.FillText(LBadgeR, HbDiffBucketToLabel(LItem.Bucket), False, 1.0, [],
      TTextAlign.Center, TTextAlign.Center);

    LTextR := RectF(LBadgeR.Right + 8, LR.Top + 7, LAccR.Left - 8, LR.Top + 29);
    Canvas.Fill.Color := Tokens.Ink;
    Canvas.Font.Size := 12.5;
    Canvas.Font.Style := [TFontStyle.fsBold];
    Canvas.FillText(LTextR, LItem.TargetLabel, False, 1.0, [],
      TTextAlign.Leading, TTextAlign.Center);

    LValStr := Format('%s -> %s  [%s]', [LItem.OldValue, LItem.NewValue,
      HbDiffDispositionToLabel(LItem.Disposition)]);
    Canvas.Fill.Color := Tokens.InkMuted;
    Canvas.Font.Size := 11.0;
    Canvas.Font.Style := [];
    Canvas.FillText(RectF(LR.Left + 10, LR.Top + 34, LAccR.Left - 8, LR.Bottom - 6),
      LValStr, False, 1.0, [], TTextAlign.Leading, TTextAlign.Center);

    DrawPill(Canvas, LAccR, '采纳', Tokens.SuccessSoft, Tokens.Success,
      Tokens.Success, Enabled and (not LItem.NeedsRebase), 1000 + I * 10 + 1);
    DrawPill(Canvas, LRejR, '拒绝', Tokens.DangerSoft, Tokens.Danger,
      Tokens.Danger, Enabled, 1000 + I * 10 + 2);
    DrawPill(Canvas, LDefR, '暂缓', Tokens.Surface, Tokens.Border,
      Tokens.InkMuted, Enabled, 1000 + I * 10 + 3);
  end;
end;

end.
