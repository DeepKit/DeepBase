{ ============================================================================
  DeepBase.VCL.HB.Scene - v3.1 Apple/Smooth Showcase Scene Renderer & UIA

  Gate 0:
  1. 复用检查：现有最近邻是 VCL/DeepBase.VCL.HB.Controls.pas（每个控件独立子
     HWND 且 GDI+ 绘制），经 actual read 核实无单画布场景内核与三图打样场景。
  2. 不复用理由：彻底消除 80+ 子 HWND 与圆角黑底漏边，在一张 Skia 抗锯齿画布
     内统一绘制顶栏/分段胶囊/主按钮/主角倒计时卡(0..9: 等宽图集)/任务列表/空态
     微动画，全部颜色 100% 源自 THbDerivedVisual（零硬编码主题色）。
  3. 落位：DeepBase/VCL/DeepBase.VCL.HB.Scene.pas（已登记入 DeepBaseVCL.dpk）。
  ============================================================================ }

unit DeepBase.VCL.HB.Scene;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  Winapi.Windows,
  System.SysUtils,
  System.Types,
  System.UITypes,
  System.Math,
  System.Skia,
  DeepBase.HB.Spring,
  DeepBase.HB.Squircle,
  DeepBase.HB.VisualDerive,
  DeepBase.VCL.HB.Gpu,
  DeepBase.VCL.HB.ShellForm,
  DeepBase.VCL.HB.SkiaAssets;

type
  THbShowcaseRowStatus = (srsDone, srsWaiting, srsFailed);

  THbShowcaseRow = record
    TimeText: string;
    TitleText: string;
    Status: THbShowcaseRowStatus;
    StatusText: string;
  end;

  THbShellSceneModel = record
    AppTitle: string;
    TabTitles: array[0..2] of string;
    ActiveTabIndex: Integer;
    TabSliderPos: Single; // 0.0..2.0 spring value
    PrimaryBtnText: string;
    HeroCaption: string;
    HeroTitle: string;
    HeroCountdownText: string;
    HeroExactTimeText: string;
    HeroRunBtnText: string;
    Rows: TArray<THbShowcaseRow>;
    SummaryText: string;
    ShowAllDoneEmpty: Boolean;
    EmptyTitle: string;
    EmptyNextSchedule: string;
    EmptyEmblemProgress: Single;
    RowCheckProgress: Single;
    HoverCapBtn: THbCaptionButtonHit;
    PressedCapBtn: THbCaptionButtonHit;
    class function DefaultDueRunDemo(AAllDone: Boolean = False): THbShellSceneModel; static;
  end;

  THbShellSceneRenderer = class
  private
    FPool: THbSkiaAssetPool;
    FOwnsPool: Boolean;
    function DipToPx(ADip: Single; ADpi: Integer): Single; inline;
    procedure DrawWindowBackground(const ACanvas: ISkCanvas; AW, AH: Integer;
      const AVisual: THbDerivedVisual);
    procedure DrawHeaderBar(const ACanvas: ISkCanvas; AW, ADpi: Integer;
      const AVisual: THbDerivedVisual; const AModel: THbShellSceneModel;
      out AHeaderH: Single);
    procedure DrawHeroCard(const ACanvas: ISkCanvas; const ARect: TRectF;
      ADpi: Integer; const AVisual: THbDerivedVisual; const AModel: THbShellSceneModel);
    procedure DrawTodayList(const ACanvas: ISkCanvas; const ARect: TRectF;
      ADpi: Integer; const AVisual: THbDerivedVisual; const AModel: THbShellSceneModel);
    procedure DrawEmptyAllDone(const ACanvas: ISkCanvas; const ARect: TRectF;
      ADpi: Integer; const AVisual: THbDerivedVisual; const AModel: THbShellSceneModel);
    procedure DrawBottomSummary(const ACanvas: ISkCanvas; const ARect: TRectF;
      ADpi: Integer; const AVisual: THbDerivedVisual; const AModel: THbShellSceneModel);
  public
    constructor Create(APool: THbSkiaAssetPool = nil);
    destructor Destroy; override;
    function RenderFrame(AWidthPx, AHeightPx, ADpi: Integer;
      const AVisual: THbDerivedVisual; const AModel: THbShellSceneModel;
      AForceOpaqueBg: Boolean = False): THbPremulBitmap;
    function RenderToPng(AWidthPx, AHeightPx, ADpi: Integer;
      const AVisual: THbDerivedVisual; const AModel: THbShellSceneModel;
      const APngPath: string; AForceOpaqueBg: Boolean = True): Boolean;
    function HitTestHeader(AX, AY, AClientW, ADpi: Integer;
      out AIsDragCaption: Boolean; out ACapBtn: THbCaptionButtonHit;
      out ATabIndex: Integer; out AIsPrimaryBtn: Boolean): Boolean;
  end;

implementation

{ THbShellSceneModel }

class function THbShellSceneModel.DefaultDueRunDemo(AAllDone: Boolean): THbShellSceneModel;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.AppTitle := '准点办';
  Result.TabTitles[0] := '今天';
  Result.TabTitles[1] := '提醒';
  Result.TabTitles[2] := '记录';
  Result.ActiveTabIndex := 0;
  Result.TabSliderPos := 0.0;
  Result.PrimaryBtnText := '新建任务';
  Result.HeroCaption := '下一项';
  Result.HeroTitle := '备份工作文件夹';
  Result.HeroCountdownText := '1:27:05';
  Result.HeroExactTimeText := '今天 18:30';
  Result.HeroRunBtnText := '立即运行';
  Result.ShowAllDoneEmpty := AAllDone;
  Result.EmptyTitle := '今天的事都办完了';
  Result.EmptyNextSchedule := '下一次安排 · 明天 09:00 晨间整理工作清单';
  Result.EmptyEmblemProgress := 1.0;
  Result.RowCheckProgress := 1.0;

  SetLength(Result.Rows, 4);
  Result.Rows[0].TimeText := '09:00';
  Result.Rows[0].TitleText := '晨间整理今日待办清单';
  Result.Rows[0].Status := srsDone;
  Result.Rows[0].StatusText := '已完成';

  Result.Rows[1].TimeText := '12:30';
  Result.Rows[1].TitleText := '检查本地数据备份状态';
  Result.Rows[1].Status := srsDone;
  Result.Rows[1].StatusText := '已完成';

  Result.Rows[2].TimeText := '15:00';
  Result.Rows[2].TitleText := '同步项目日报归档目录';
  Result.Rows[2].Status := srsFailed;
  Result.Rows[2].StatusText := '没成功 · 去看看';

  Result.Rows[3].TimeText := '18:30';
  Result.Rows[3].TitleText := '备份工作文件夹';
  Result.Rows[3].Status := srsWaiting;
  Result.Rows[3].StatusText := '等待中';

  Result.SummaryText := '今天成功 12 次，有 1 件需要你看看';
end;

{ THbShellSceneRenderer }

constructor THbShellSceneRenderer.Create(APool: THbSkiaAssetPool);
begin
  inherited Create;
  if APool <> nil then
  begin
    FPool := APool;
    FOwnsPool := False;
  end
  else
  begin
    FPool := HbGlobalAssetPool;
    FOwnsPool := False;
  end;
end;

destructor THbShellSceneRenderer.Destroy;
begin
  if FOwnsPool then
    FreeAndNil(FPool);
  inherited Destroy;
end;

function THbShellSceneRenderer.DipToPx(ADip: Single; ADpi: Integer): Single;
begin
  Result := ADip * (Max(96, ADpi) / 96.0);
end;

procedure THbShellSceneRenderer.DrawWindowBackground(const ACanvas: ISkCanvas;
  AW, AH: Integer; const AVisual: THbDerivedVisual);
var
  Paint: ISkPaint;
  NoiseImg: ISkImage;
  RadGrad: ISkShader;
begin
  Paint := TSkPaint.Create;
  Paint.AntiAlias := True;
  if AVisual.IsHighContrastMode or AVisual.IsHighContrastTheme then
  begin
    ACanvas.Clear(AVisual.S0);
    Exit;
  end;

  // 竖向柔和背景渐变
  Paint.Shader := TSkShader.MakeGradientLinear(
    PointF(0, 0), PointF(0, AH),
    AVisual.GradTopColor, AVisual.GradBottomColor
  );
  ACanvas.DrawRect(RectF(0, 0, AW, AH), Paint);
  Paint.Shader := nil;

  // 左上角极为克制的主题环境微光（仅 6% 透明度，制造苹果桌面纵深）
  RadGrad := TSkShader.MakeGradientRadial(
    PointF(AW * 0.16, AH * 0.08),
    Max(AW, AH) * 0.65,
    HbSkiaColorWithAlpha(AVisual.PrimaryAccent, Byte(IfThen(AVisual.IsDark, 22, 16))),
    HbSkiaColorWithAlpha(AVisual.PrimaryAccent, 0)
  );
  Paint.Shader := RadGrad;
  ACanvas.DrawRect(RectF(0, 0, AW, AH), Paint);
  Paint.Shader := nil;

  // 底面防色带微颗粒
  if (FPool <> nil) and (AVisual.NoiseAmpSteps > 0.05) then
  begin
    NoiseImg := FPool.NoiseTile(AVisual.NoiseAmpSteps);
    if NoiseImg <> nil then
    begin
      Paint.Shader := NoiseImg.MakeShader(TSkTileMode.&Repeat, TSkTileMode.&Repeat);
      ACanvas.DrawRect(RectF(0, 0, AW, AH), Paint);
      Paint.Shader := nil;
    end;
  end;
end;

procedure THbShellSceneRenderer.DrawHeaderBar(const ACanvas: ISkCanvas;
  AW, ADpi: Integer; const AVisual: THbDerivedVisual;
  const AModel: THbShellSceneModel; out AHeaderH: Single);
var
  Scale, PadX, IconBoxSz, TitleX, SegW, SegH, SegX, SegY, PillW: Single;
  BtnW, BtnH, BtnX, BtnY, CapBtnW, CapBtnH, CapX: Single;
  SegRect, PillRect, PrimaryRect, CapRect, IconR: TRectF;
  FontTitle, FontTab, FontBtn: ISkFont;
  Paint: ISkPaint;
  FM: TSkFontMetrics;
  Bounds: TRectF;
  I: Integer;
  Tw, BaselineY: Single;
  CapBg: TAlphaColor;
  IconColor: TAlphaColor;
begin
  Scale := Max(96, ADpi) / 96.0;
  AHeaderH := DipToPx(52, ADpi);
  PadX := DipToPx(24, ADpi);

  HbSkiaDrawFrostedBar(ACanvas, RectF(0, 0, AW, AHeaderH), AVisual, Scale, FPool);

  Paint := TSkPaint.Create;
  Paint.AntiAlias := True;

  // 左侧：品牌超椭圆图标徽章 + 软件中文名
  IconBoxSz := DipToPx(28, ADpi);
  IconR := RectF(PadX, (AHeaderH - IconBoxSz) * 0.5, PadX + IconBoxSz, (AHeaderH + IconBoxSz) * 0.5);
  HbSkiaDrawCard(ACanvas, IconR, IconBoxSz * HB_SQUIRCLE_ICON_RATIO,
    AVisual.PrimaryFill, AVisual, Scale, 0, True, nil, False);
  HbSkiaDrawVectorIcon(ACanvas, RectF(IconR.Left + 5 * Scale, IconR.Top + 5 * Scale,
    IconR.Right - 5 * Scale, IconR.Bottom - 5 * Scale),
    'clock', AVisual.OnPrimaryInk, 1.75 * Scale);

  FontTitle := HbSkiaMakeFont(FPool.UiTypeface(600), DipToPx(17, ADpi));
  FontTitle.GetMetrics(FM);
  TitleX := IconR.Right + DipToPx(10, ADpi);
  BaselineY := (AHeaderH - (FM.Ascent + FM.Descent)) * 0.5;
  Paint.Color := AVisual.Ink;
  ACanvas.DrawSimpleText(AModel.AppTitle, TitleX, BaselineY, FontTitle, Paint);

  // 中间：3 段滑动胶囊页签
  SegW := DipToPx(216, ADpi);
  SegH := DipToPx(34, ADpi);
  SegX := (AW - SegW) * 0.5;
  SegY := (AHeaderH - SegH) * 0.5;
  SegRect := RectF(SegX, SegY, SegX + SegW, SegY + SegH);
  HbSkiaDrawCard(ACanvas, SegRect, SegH * 0.5,
    HbSkiaMixColor(AVisual.S0, AVisual.S1, 0.35), AVisual, Scale, 0, False, nil, True);

  PillW := (SegW - DipToPx(6, ADpi)) / 3.0;
  PillRect := RectF(
    SegX + DipToPx(3, ADpi) + EnsureRange(AModel.TabSliderPos, 0.0, 2.0) * PillW,
    SegY + DipToPx(3, ADpi),
    SegX + DipToPx(3, ADpi) + EnsureRange(AModel.TabSliderPos, 0.0, 2.0) * PillW + PillW,
    SegY + SegH - DipToPx(3, ADpi)
  );
  HbSkiaDrawCard(ACanvas, PillRect, PillRect.Height * 0.5,
    IfThen(AVisual.IsDark, AVisual.S3, AVisual.S1), AVisual, Scale, 1, True, nil, True);

  FontTab := HbSkiaMakeFont(FPool.UiTypeface(500), DipToPx(13.5, ADpi));
  FontTab.GetMetrics(FM);
  BaselineY := SegY + (SegH - (FM.Ascent + FM.Descent)) * 0.5;
  for I := 0 to 2 do
  begin
    Tw := FontTab.MeasureText(AModel.TabTitles[I], Bounds);
    if I = AModel.ActiveTabIndex then
      Paint.Color := AVisual.Ink
    else
      Paint.Color := AVisual.InkMuted;
    ACanvas.DrawSimpleText(AModel.TabTitles[I],
      SegX + DipToPx(3, ADpi) + I * PillW + (PillW - Tw) * 0.5,
      BaselineY, FontTab, Paint);
  end;

  // 右侧：自定义三键 + 全屏唯一实心主按钮「＋ 新建任务」
  CapBtnW := DipToPx(44, ADpi);
  CapBtnH := AHeaderH;
  CapX := AW - CapBtnW * 3;
  for I := 0 to 2 do
  begin
    CapRect := RectF(CapX + I * CapBtnW, 0, CapX + (I + 1) * CapBtnW, CapBtnH);
    CapBg := TAlphaColors.Null;
    IconColor := AVisual.InkMuted;
    if ((I = 0) and (AModel.PressedCapBtn = cbhMin)) or
       ((I = 1) and (AModel.PressedCapBtn = cbhMax)) or
       ((I = 2) and (AModel.PressedCapBtn = cbhClose)) then
    begin
      if I = 2 then
      begin
        CapBg := AVisual.DangerColor;
        IconColor := AVisual.S1;
      end
      else
        CapBg := HbSkiaColorWithAlpha(AVisual.Ink, 34);
    end
    else if ((I = 0) and (AModel.HoverCapBtn = cbhMin)) or
            ((I = 1) and (AModel.HoverCapBtn = cbhMax)) or
            ((I = 2) and (AModel.HoverCapBtn = cbhClose)) then
    begin
      if I = 2 then
      begin
        CapBg := HbSkiaColorWithAlpha(AVisual.DangerColor, 225);
        IconColor := AVisual.S1;
      end
      else
        CapBg := HbSkiaColorWithAlpha(AVisual.Ink, 18);
    end;

    if CapBg <> TAlphaColors.Null then
    begin
      Paint.Style := TSkPaintStyle.Fill;
      Paint.Color := CapBg;
      ACanvas.DrawRect(CapRect, Paint);
    end;
    case I of
      0: HbSkiaDrawVectorIcon(ACanvas, RectF(CapRect.Left + 15 * Scale, (CapRect.Top + CapRect.Bottom - 14 * Scale) * 0.5,
           CapRect.Right - 15 * Scale, (CapRect.Top + CapRect.Bottom + 14 * Scale) * 0.5), 'min', IconColor, 1.3 * Scale);
      1: HbSkiaDrawVectorIcon(ACanvas, RectF(CapRect.Left + 15 * Scale, (CapRect.Top + CapRect.Bottom - 14 * Scale) * 0.5,
           CapRect.Right - 15 * Scale, (CapRect.Top + CapRect.Bottom + 14 * Scale) * 0.5), 'max', IconColor, 1.3 * Scale);
    else
      HbSkiaDrawVectorIcon(ACanvas, RectF(CapRect.Left + 15 * Scale, (CapRect.Top + CapRect.Bottom - 14 * Scale) * 0.5,
        CapRect.Right - 15 * Scale, (CapRect.Top + CapRect.Bottom + 14 * Scale) * 0.5), 'close', IconColor, 1.3 * Scale);
    end;
  end;

  // 灵动小胶囊微图标按钮
  var CapToggleRect := RectF(CapX - DipToPx(40, ADpi), (AHeaderH - DipToPx(28, ADpi)) * 0.5,
    CapX - DipToPx(12, ADpi), (AHeaderH + DipToPx(28, ADpi)) * 0.5);
  HbSkiaDrawVectorIcon(ACanvas, RectF(CapToggleRect.Left + 4 * Scale, CapToggleRect.Top + 4 * Scale,
    CapToggleRect.Right - 4 * Scale, CapToggleRect.Bottom - 4 * Scale),
    'capsule', AVisual.InkMuted, 1.5 * Scale);

  // 全屏唯一实心主按钮「＋ 新建任务」
  BtnW := DipToPx(112, ADpi);
  BtnH := DipToPx(34, ADpi);
  BtnX := CapToggleRect.Left - DipToPx(10, ADpi) - BtnW;
  BtnY := (AHeaderH - BtnH) * 0.5;
  PrimaryRect := RectF(BtnX, BtnY, BtnX + BtnW, BtnY + BtnH);
  HbSkiaDrawCard(ACanvas, PrimaryRect, AVisual.RadiusControlDip * Scale,
    AVisual.PrimaryFill, AVisual, Scale, 1, True, nil, False);
  HbSkiaDrawVectorIcon(ACanvas, RectF(BtnX + DipToPx(12, ADpi), BtnY + DipToPx(9, ADpi),
    BtnX + DipToPx(28, ADpi), BtnY + DipToPx(25, ADpi)),
    'plus', AVisual.OnPrimaryInk, 1.8 * Scale);

  FontBtn := HbSkiaMakeFont(FPool.UiTypeface(600), DipToPx(13.5, ADpi));
  FontBtn.GetMetrics(FM);
  Paint.Style := TSkPaintStyle.Fill;
  Paint.Color := AVisual.OnPrimaryInk;
  ACanvas.DrawSimpleText(AModel.PrimaryBtnText,
    BtnX + DipToPx(32, ADpi),
    BtnY + (BtnH - (FM.Ascent + FM.Descent)) * 0.5, FontBtn, Paint);
end;

procedure THbShellSceneRenderer.DrawHeroCard(const ACanvas: ISkCanvas;
  const ARect: TRectF; ADpi: Integer; const AVisual: THbDerivedVisual;
  const AModel: THbShellSceneModel);
var
  Scale, PadX, PadY, BtnW, BtnH, ClockY: Single;
  FontCap, FontTitle, FontSub, FontBtn: ISkFont;
  FM: TSkFontMetrics;
  Paint: ISkPaint;
  BtnRect, Bounds: TRectF;
  AtlasKey: string;
  CardColor: TAlphaColor;
  Tw: Single;
begin
  Scale := Max(96, ADpi) / 96.0;
  PadX := DipToPx(28, ADpi);
  PadY := DipToPx(22, ADpi);
  CardColor := IfThen(AVisual.IsDark, AVisual.S2, AVisual.S1);
  HbSkiaDrawCard(ACanvas, ARect, AVisual.RadiusCardDip * Scale,
    CardColor, AVisual, Scale, 2, True, FPool, False);

  Paint := TSkPaint.Create;
  Paint.AntiAlias := True;

  // 左侧：状态小标 + 大标题 + 次级描边「立即运行」（不与新建任务争主位）
  FontCap := HbSkiaMakeFont(FPool.UiTypeface(500), DipToPx(12, ADpi));
  FontCap.GetMetrics(FM);
  Paint.Color := AVisual.PrimaryAccent;
  ACanvas.DrawCircle(PointF(ARect.Left + PadX + DipToPx(4, ADpi),
    ARect.Top + PadY + DipToPx(7, ADpi)), DipToPx(3.5, ADpi), Paint);
  Paint.Color := AVisual.InkMuted;
  ACanvas.DrawSimpleText(AModel.HeroCaption,
    ARect.Left + PadX + DipToPx(14, ADpi),
    ARect.Top + PadY + Abs(FM.Ascent) - DipToPx(1, ADpi), FontCap, Paint);

  FontTitle := HbSkiaMakeFont(FPool.UiTypeface(600), DipToPx(22, ADpi));
  FontTitle.GetMetrics(FM);
  Paint.Color := AVisual.Ink;
  ACanvas.DrawSimpleText(AModel.HeroTitle,
    ARect.Left + PadX,
    ARect.Top + PadY + DipToPx(24, ADpi) + Abs(FM.Ascent), FontTitle, Paint);

  BtnW := DipToPx(108, ADpi);
  BtnH := DipToPx(34, ADpi);
  BtnRect := RectF(ARect.Left + PadX, ARect.Bottom - PadY - BtnH,
    ARect.Left + PadX + BtnW, ARect.Bottom - PadY);
  HbSkiaDrawCard(ACanvas, BtnRect, AVisual.RadiusControlDip * Scale,
    HbSkiaColorWithAlpha(AVisual.PrimaryAccent, Byte(IfThen(AVisual.IsHighContrastMode, 0, 22))),
    AVisual, Scale, 0, False, nil, False);
  Paint.Style := TSkPaintStyle.Stroke;
  Paint.StrokeWidth := Max(1.0, 1.2 * Scale);
  Paint.Color := IfThen(AVisual.IsHighContrastMode, AVisual.BorderColor,
    HbSkiaColorWithAlpha(AVisual.PrimaryAccent, 140));
  ACanvas.DrawPath(HbSkiaBuildSquirclePath(BtnRect, AVisual.RadiusControlDip * Scale), Paint);

  Paint.Style := TSkPaintStyle.Fill;
  HbSkiaDrawVectorIcon(ACanvas, RectF(BtnRect.Left + DipToPx(12, ADpi),
    BtnRect.Top + DipToPx(9, ADpi), BtnRect.Left + DipToPx(27, ADpi), BtnRect.Top + DipToPx(25, ADpi)),
    'play', AVisual.PrimaryAccent, 1.5 * Scale);
  FontBtn := HbSkiaMakeFont(FPool.UiTypeface(500), DipToPx(13.5, ADpi));
  FontBtn.GetMetrics(FM);
  Paint.Color := IfThen(AVisual.IsDark, AVisual.Ink, AVisual.PrimaryAccent);
  ACanvas.DrawSimpleText(AModel.HeroRunBtnText,
    BtnRect.Left + DipToPx(31, ADpi),
    BtnRect.Top + (BtnH - (FM.Ascent + FM.Descent)) * 0.5, FontBtn, Paint);

  // 右侧：预烘焙 0..9: 等宽数字图集倒计时（每秒跳秒零重排零重烘）+ 明确执行时间
  AtlasKey := Format('hero_%d_%d_%.8x_%d', [Round(DipToPx(40, ADpi)), ADpi, AVisual.Ink, Ord(AVisual.IsDark)]);
  if not FPool.DigitAtlas.Matches(AtlasKey) then
    FPool.DigitAtlas.Rebuild(AtlasKey, DipToPx(40, ADpi), AVisual.Ink,
      FPool.UiTypeface(600), AVisual.IsDark);
  ClockY := ARect.Top + PadY + DipToPx(14, ADpi);
  FPool.DigitAtlas.DrawClockText(ACanvas, AModel.HeroCountdownText,
    ARect.Right - PadX, ClockY, True);

  // 细弧光装饰进度环（表达即将执行）
  var RingR := DipToPx(16, ADpi);
  var RingCx := ARect.Right - PadX - RingR;
  var RingCy := ARect.Bottom - PadY - RingR;
  FontSub := HbSkiaMakeFont(FPool.UiTypeface(500), DipToPx(13, ADpi));
  FontSub.GetMetrics(FM);
  Tw := FontSub.MeasureText(AModel.HeroExactTimeText, Bounds);
  Paint.Color := AVisual.InkMuted;
  ACanvas.DrawSimpleText(AModel.HeroExactTimeText,
    RingCx - RingR - DipToPx(10, ADpi) - Tw,
    RingCy - (FM.Ascent + FM.Descent) * 0.5, FontSub, Paint);

  Paint.Style := TSkPaintStyle.Stroke;
  Paint.StrokeWidth := 2.4 * Scale;
  Paint.StrokeCap := TSkStrokeCap.Round;
  Paint.Color := HbSkiaColorWithAlpha(AVisual.BorderColor, 95);
  ACanvas.DrawCircle(PointF(RingCx, RingCy), RingR * 0.72, Paint);
  Paint.Color := AVisual.PrimaryAccent;
  ACanvas.DrawArc(RectF(RingCx - RingR * 0.72, RingCy - RingR * 0.72,
    RingCx + RingR * 0.72, RingCy + RingR * 0.72), -90, 260, False, Paint);
end;

procedure THbShellSceneRenderer.DrawTodayList(const ACanvas: ISkCanvas;
  const ARect: TRectF; ADpi: Integer; const AVisual: THbDerivedVisual;
  const AModel: THbShellSceneModel);
var
  Scale, RowH, HeaderH, PadX, CurY, PillW, PillH, Tw: Single;
  FontSec, FontTime, FontTitle, FontPill: ISkFont;
  FM: TSkFontMetrics;
  Paint: ISkPaint;
  RowRect, PillRect, Bounds: TRectF;
  I: Integer;
  PillBg, PillFg: TAlphaColor;
begin
  Scale := Max(96, ADpi) / 96.0;
  PadX := DipToPx(20, ADpi);
  HeaderH := DipToPx(36, ADpi);
  RowH := DipToPx(52, ADpi);

  FontSec := HbSkiaMakeFont(FPool.UiTypeface(600), DipToPx(14, ADpi));
  FontSec.GetMetrics(FM);
  Paint := TSkPaint.Create;
  Paint.AntiAlias := True;
  Paint.Color := AVisual.InkMuted;
  ACanvas.DrawSimpleText('今天', ARect.Left + DipToPx(4, ADpi),
    ARect.Top + DipToPx(8, ADpi) + Abs(FM.Ascent), FontSec, Paint);

  var CardR := RectF(ARect.Left, ARect.Top + HeaderH, ARect.Right,
    Min(ARect.Bottom, ARect.Top + HeaderH + RowH * Max(1, Length(AModel.Rows))));
  HbSkiaDrawCard(ACanvas, CardR, AVisual.RadiusCardDip * Scale,
    AVisual.S1, AVisual, Scale, 1, True, FPool, False);

  FontTime := HbSkiaMakeFont(FPool.MonoTypeface, DipToPx(13.5, ADpi));
  FontTitle := HbSkiaMakeFont(FPool.UiTypeface(500), DipToPx(15, ADpi));
  FontPill := HbSkiaMakeFont(FPool.UiTypeface(500), DipToPx(12.5, ADpi));

  CurY := CardR.Top;
  for I := 0 to High(AModel.Rows) do
  begin
    RowRect := RectF(CardR.Left, CurY, CardR.Right, CurY + RowH);
    if I > 0 then
    begin
      Paint.Style := TSkPaintStyle.Stroke;
      Paint.StrokeWidth := 1.0;
      Paint.Color := HbSkiaColorWithAlpha(AVisual.BorderColor,
        Byte(IfThen(AVisual.IsHighContrastMode, 255, 70)));
      ACanvas.DrawLine(RowRect.Left + PadX, RowRect.Top, RowRect.Right - PadX, RowRect.Top, Paint);
    end;

    Paint.Style := TSkPaintStyle.Fill;
    FontTime.GetMetrics(FM);
    Paint.Color := AVisual.InkMuted;
    ACanvas.DrawSimpleText(AModel.Rows[I].TimeText, RowRect.Left + PadX,
      RowRect.Top + (RowH - (FM.Ascent + FM.Descent)) * 0.5, FontTime, Paint);

    FontTitle.GetMetrics(FM);
    Paint.Color := AVisual.Ink;
    ACanvas.DrawSimpleText(AModel.Rows[I].TitleText, RowRect.Left + PadX + DipToPx(72, ADpi),
      RowRect.Top + (RowH - (FM.Ascent + FM.Descent)) * 0.5, FontTitle, Paint);

    // 状态药丸（真胶囊圆头）
    case AModel.Rows[I].Status of
      srsDone:
        begin
          PillBg := HbSkiaColorWithAlpha(AVisual.SuccessColor, Byte(IfThen(AVisual.IsDark, 42, 30)));
          PillFg := AVisual.SuccessColor;
        end;
      srsFailed:
        begin
          PillBg := HbSkiaColorWithAlpha(AVisual.DangerColor, Byte(IfThen(AVisual.IsDark, 46, 30)));
          PillFg := AVisual.DangerColor;
        end;
    else
      PillBg := HbSkiaColorWithAlpha(AVisual.InkMuted, Byte(IfThen(AVisual.IsDark, 36, 24)));
      PillFg := AVisual.InkMuted;
    end;
    FontPill.GetMetrics(FM);
    Tw := FontPill.MeasureText(AModel.Rows[I].StatusText, Bounds);
    PillW := Tw + DipToPx(34, ADpi);
    PillH := DipToPx(26, ADpi);
    PillRect := RectF(RowRect.Right - PadX - PillW, RowRect.Top + (RowH - PillH) * 0.5,
      RowRect.Right - PadX, RowRect.Top + (RowH + PillH) * 0.5);
    HbSkiaDrawCard(ACanvas, PillRect, PillH * 0.5, PillBg, AVisual, Scale, 0, False, nil, True);

    if AModel.Rows[I].Status = srsDone then
      HbSkiaDrawCheckmarkBurst(ACanvas, PillRect.Left + DipToPx(13, ADpi),
        (PillRect.Top + PillRect.Bottom) * 0.5, DipToPx(6.5, ADpi),
        AVisual.SuccessColor, AVisual.S1, AModel.RowCheckProgress)
    else if AModel.Rows[I].Status = srsFailed then
    begin
      Paint.Style := TSkPaintStyle.Fill;
      Paint.Color := AVisual.DangerColor;
      ACanvas.DrawCircle(PointF(PillRect.Left + DipToPx(13, ADpi),
        (PillRect.Top + PillRect.Bottom) * 0.5), DipToPx(3.6, ADpi), Paint);
    end
    else
    begin
      Paint.Style := TSkPaintStyle.Fill;
      Paint.Color := AVisual.InkMuted;
      ACanvas.DrawCircle(PointF(PillRect.Left + DipToPx(13, ADpi),
        (PillRect.Top + PillRect.Bottom) * 0.5), DipToPx(3.2, ADpi), Paint);
    end;

    Paint.Style := TSkPaintStyle.Fill;
    Paint.Color := PillFg;
    ACanvas.DrawSimpleText(AModel.Rows[I].StatusText,
      PillRect.Left + DipToPx(24, ADpi),
      PillRect.Top + (PillH - (FM.Ascent + FM.Descent)) * 0.5, FontPill, Paint);

    CurY := CurY + RowH;
  end;
end;

procedure THbShellSceneRenderer.DrawEmptyAllDone(const ACanvas: ISkCanvas;
  const ARect: TRectF; ADpi: Integer; const AVisual: THbDerivedVisual;
  const AModel: THbShellSceneModel);
var
  Scale, Cx, Cy, Tw: Single;
  FontT, FontSub: ISkFont;
  FM: TSkFontMetrics;
  Paint: ISkPaint;
  Bounds: TRectF;
begin
  Scale := Max(96, ADpi) / 96.0;
  HbSkiaDrawCard(ACanvas, ARect, AVisual.RadiusCardDip * Scale,
    AVisual.S1, AVisual, Scale, 1, True, FPool, False);

  Cx := (ARect.Left + ARect.Right) * 0.5;
  Cy := ARect.Top + ARect.Height * 0.40;
  HbSkiaDrawAllDoneEmblem(ACanvas, Cx, Cy, DipToPx(34, ADpi), AVisual, AModel.EmptyEmblemProgress);

  Paint := TSkPaint.Create;
  Paint.AntiAlias := True;
  FontT := HbSkiaMakeFont(FPool.UiTypeface(600), DipToPx(22, ADpi));
  FontT.GetMetrics(FM);
  Tw := FontT.MeasureText(AModel.EmptyTitle, Bounds);
  Paint.Color := AVisual.Ink;
  ACanvas.DrawSimpleText(AModel.EmptyTitle, Cx - Tw * 0.5,
    Cy + DipToPx(64, ADpi) + Abs(FM.Ascent), FontT, Paint);

  FontSub := HbSkiaMakeFont(FPool.UiTypeface(400), DipToPx(14, ADpi));
  FontSub.GetMetrics(FM);
  Tw := FontSub.MeasureText(AModel.EmptyNextSchedule, Bounds);
  Paint.Color := AVisual.InkMuted;
  ACanvas.DrawSimpleText(AModel.EmptyNextSchedule, Cx - Tw * 0.5,
    Cy + DipToPx(98, ADpi) + Abs(FM.Ascent), FontSub, Paint);
end;

procedure THbShellSceneRenderer.DrawBottomSummary(const ACanvas: ISkCanvas;
  const ARect: TRectF; ADpi: Integer; const AVisual: THbDerivedVisual;
  const AModel: THbShellSceneModel);
var
  Font: ISkFont;
  FM: TSkFontMetrics;
  Paint: ISkPaint;
begin
  Font := HbSkiaMakeFont(FPool.UiTypeface(400), DipToPx(13, ADpi));
  Font.GetMetrics(FM);
  Paint := TSkPaint.Create;
  Paint.AntiAlias := True;
  Paint.Color := AVisual.InkMuted;
  ACanvas.DrawSimpleText(AModel.SummaryText, ARect.Left + DipToPx(6, ADpi),
    ARect.Top + (ARect.Height - (FM.Ascent + FM.Descent)) * 0.5, Font, Paint);
end;

function THbShellSceneRenderer.RenderFrame(AWidthPx, AHeightPx, ADpi: Integer;
  const AVisual: THbDerivedVisual; const AModel: THbShellSceneModel;
  AForceOpaqueBg: Boolean): THbPremulBitmap;
var
  Surf: ISkSurface;
  C: ISkCanvas;
  PadX, HeaderH, Gap, HeroH, FooterH: Single;
  HeroR, BodyR, FooterR: TRectF;
begin
  Result := HbAllocPremulBitmap(AWidthPx, AHeightPx);
  if (not Result.IsValid) or (not HbIsSkiaReady) then
    Exit;

  FPool.NotifyThemeFingerprint(AVisual.Fingerprint);
  Surf := TSkSurface.MakeRasterDirect(
    TSkImageInfo.Create(AWidthPx, AHeightPx, TSkColorType.BGRA8888, TSkAlphaType.Premul),
    @Result.Pixels[0], Cardinal(Result.Stride));
  if Surf = nil then
    Exit;

  C := Surf.Canvas;
  if AVisual.UseMica and (not AForceOpaqueBg) then
    C.Clear(TAlphaColors.Null)
  else
    DrawWindowBackground(C, AWidthPx, AHeightPx, AVisual);

  PadX := DipToPx(24, ADpi);
  Gap := DipToPx(20, ADpi);
  FooterH := DipToPx(34, ADpi);
  DrawHeaderBar(C, AWidthPx, ADpi, AVisual, AModel, HeaderH);

  if AModel.ShowAllDoneEmpty then
  begin
    BodyR := RectF(PadX, HeaderH + Gap, AWidthPx - PadX, AHeightPx - PadX);
    DrawEmptyAllDone(C, BodyR, ADpi, AVisual, AModel);
  end
  else
  begin
    HeroH := DipToPx(148, ADpi);
    HeroR := RectF(PadX, HeaderH + Gap, AWidthPx - PadX, HeaderH + Gap + HeroH);
    DrawHeroCard(C, HeroR, ADpi, AVisual, AModel);

    BodyR := RectF(PadX, HeroR.Bottom + Gap, AWidthPx - PadX, AHeightPx - FooterH - DipToPx(10, ADpi));
    DrawTodayList(C, BodyR, ADpi, AVisual, AModel);

    FooterR := RectF(PadX, AHeightPx - FooterH - DipToPx(6, ADpi), AWidthPx - PadX, AHeightPx - DipToPx(6, ADpi));
    DrawBottomSummary(C, FooterR, ADpi, AVisual, AModel);
  end;
end;

function THbShellSceneRenderer.RenderToPng(AWidthPx, AHeightPx, ADpi: Integer;
  const AVisual: THbDerivedVisual; const AModel: THbShellSceneModel;
  const APngPath: string; AForceOpaqueBg: Boolean): Boolean;
var
  Frame: THbPremulBitmap;
begin
  Frame := RenderFrame(AWidthPx, AHeightPx, ADpi, AVisual, AModel, AForceOpaqueBg);
  Result := HbSavePremulBitmapToPng(Frame, APngPath);
end;

function THbShellSceneRenderer.HitTestHeader(AX, AY, AClientW, ADpi: Integer;
  out AIsDragCaption: Boolean; out ACapBtn: THbCaptionButtonHit;
  out ATabIndex: Integer; out AIsPrimaryBtn: Boolean): Boolean;
var
  HeaderH, CapBtnW, CapBtnH, CapX, SegW, SegX, PillW: Single;
  BtnW, BtnX: Single;
begin
  AIsDragCaption := False;
  ACapBtn := cbhNone;
  ATabIndex := -1;
  AIsPrimaryBtn := False;

  HeaderH := DipToPx(52, ADpi);
  if (AY < 0) or (AY >= HeaderH) then
    Exit(False);

  CapBtnW := DipToPx(44, ADpi);
  CapBtnH := DipToPx(36, ADpi);
  CapX := AClientW - CapBtnW * 3;
  if (AY <= CapBtnH) and (AX >= CapX) then
  begin
    if AX >= CapX + CapBtnW * 2 then ACapBtn := cbhClose
    else if AX >= CapX + CapBtnW then ACapBtn := cbhMax
    else ACapBtn := cbhMin;
    Exit(True);
  end;

  SegW := DipToPx(216, ADpi);
  SegX := (AClientW - SegW) * 0.5;
  if (AX >= SegX) and (AX <= SegX + SegW) then
  begin
    PillW := SegW / 3.0;
    ATabIndex := EnsureRange(Trunc((AX - SegX) / PillW), 0, 2);
    Exit(True);
  end;

  BtnW := DipToPx(112, ADpi);
  BtnX := CapX - DipToPx(50, ADpi) - BtnW;
  if (AX >= BtnX) and (AX <= BtnX + BtnW) then
  begin
    AIsPrimaryBtn := True;
    Exit(True);
  end;

  AIsDragCaption := True;
  Result := True;
end;

end.
