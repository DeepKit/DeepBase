{ ============================================================================
  DeepBase.VCL.HB.Island - Jewel-Grade Obsidian Dynamic Capsule (v3.1)

  Gate 0:
  1. 复用检查：现有最近邻是 DueRun/src/UI/DueRun.UI.Capsule.pas（GDI 矩形裁切
     Region 锯齿严重，且绑定 DueRun 业务快照）。
  2. 不复用理由：本单元提供跨产品通用的固定最大画布 420x160 DIP 预乘 PBGRA +
     Skia 抗锯齿 + UpdateLayeredWindow 灵动小胶囊，带主题微色相深曜石本体、
     1px 内高光环、锚定状态点舒展、互斥呼吸/弧光/5柱声波及首次展开光泽扫过。
  3. 落位：DeepBase/VCL/DeepBase.VCL.HB.Island.pas（已登记入 DeepBaseVCL.dpk）。
  ============================================================================ }

unit DeepBase.VCL.HB.Island;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.MultiMon,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.Skia,
  Vcl.Controls,
  Vcl.Forms,
  DeepBase.HB.Spring,
  DeepBase.HB.Squircle,
  DeepBase.HB.VisualDerive,
  DeepBase.VCL.HB.Gpu,
  DeepBase.VCL.HB.Gpu.Api,
  DeepBase.VCL.HB.SkiaAssets;

type
  THbIslandMode = (imCompact, imExpanded, imAlertRunning, imAlertSuccess, imAlertFailed);

  THbIslandState = record
    Mode: THbIslandMode;
    CompactTitle: string;
    ExpandedTitle: string;
    ClockText: string;
    ProgressRatio: Single; // 0..1 countdown / progress arc
    DetailText: string;
    PrimaryActionText: string;
    SecondaryActionText: string;
    PulsePhase: Single;    // 0..1 breathing dot / wave bars
    SweepProgress: Single; // 0..1 one-shot 30-degree specular sweep on first expand
    class function SampleCompact: THbIslandState; static;
    class function SampleExpanded: THbIslandState; static;
    class function SampleAlertRunning: THbIslandState; static;
    class function SampleAlertSuccess: THbIslandState; static;
    class function SampleAlertFailed: THbIslandState; static;
  end;

  THbIslandRenderer = class
  private
    FPool: THbSkiaAssetPool;
    function DipToPx(ADip: Single; ADpi: Integer): Single; inline;
  public
    constructor Create(APool: THbSkiaAssetPool = nil);
    procedure GetBodyDipSize(AMode: THbIslandMode; out AW, AH, ARadius: Single; out AIsPill: Boolean);
    function RenderCapsuleCanvas(const AState: THbIslandState;
      const AVisual: THbDerivedVisual; ADpi: Integer;
      out ALiveBodyRectPx: TRect): THbPremulBitmap;
    function RenderThreeStatesShowcasePng(const AVisual: THbDerivedVisual;
      ADpi: Integer; const APngPath: string): Boolean;
  end;

  { 独立零锯齿桌面灵动小胶囊宿主（固定最大画布 420x160 DIP，动画绝不改 HWND 尺寸） }
  THbDynamicIslandForm = class(TCustomForm)
  private
    FRenderer: THbIslandRenderer;
    FState: THbIslandState;
    FVisual: THbDerivedVisual;
    FDpi: Integer;
    FDibDC: HDC;
    FDibBmp: HBITMAP;
    FDibBits: Pointer;
    FDibW: Integer;
    FDibH: Integer;
    FLiveBodyRect: TRect;
    procedure EnsureDib(AW, AH: Integer);
    procedure ReleaseDib;
    procedure PushLayeredFrame;
    procedure WMMouseActivate(var Message: TWMMouseActivate); message WM_MOUSEACTIVATE;
    procedure WMNCHitTest(var Message: TWMNCHitTest); message WM_NCHITTEST;
    procedure WMEraseBkgnd(var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
    procedure WMPaint(var Message: TWMPaint); message WM_PAINT;
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure CreateWnd; override;
  public
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); reintroduce;
    destructor Destroy; override;
    procedure ApplyState(const AState: THbIslandState; const AVisual: THbDerivedVisual);
    procedure ShowAtTopCenter;
    property LiveBodyRect: TRect read FLiveBodyRect;
  end;

const
  HB_ISLAND_CANVAS_W_DIP = 420;
  HB_ISLAND_CANVAS_H_DIP = 160;

implementation

{ THbIslandState }

class function THbIslandState.SampleCompact: THbIslandState;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.Mode := imCompact;
  Result.CompactTitle := '备份';
  Result.ClockText := '1:27:05';
  Result.ProgressRatio := 0.72;
  Result.PulsePhase := 0.35;
end;

class function THbIslandState.SampleExpanded: THbIslandState;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.Mode := imExpanded;
  Result.ExpandedTitle := '备份工作文件夹';
  Result.ClockText := '今天 18:30';
  Result.ProgressRatio := 0.72;
  Result.PrimaryActionText := '立即运行';
  Result.SecondaryActionText := '跳过';
  Result.SweepProgress := 0.38;
end;

class function THbIslandState.SampleAlertRunning: THbIslandState;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.Mode := imAlertRunning;
  Result.ExpandedTitle := '正在备份工作文件夹…';
  Result.DetailText := '已完成 62% · 预计剩余 50 秒';
  Result.ProgressRatio := 0.62;
  Result.PulsePhase := 0.42;
end;

class function THbIslandState.SampleAlertSuccess: THbIslandState;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.Mode := imAlertSuccess;
  Result.ExpandedTitle := '备份完成';
  Result.DetailText := '用时 2 分 14 秒 · 全部文件校验一致';
  Result.ProgressRatio := 1.0;
end;

class function THbIslandState.SampleAlertFailed: THbIslandState;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.Mode := imAlertFailed;
  Result.ExpandedTitle := '备份没成功';
  Result.DetailText := '目标盘空间不足 · 点我查看处理办法';
  Result.ProgressRatio := 0.45;
end;

{ THbIslandRenderer }

constructor THbIslandRenderer.Create(APool: THbSkiaAssetPool);
begin
  inherited Create;
  if APool <> nil then
    FPool := APool
  else
    FPool := HbGlobalAssetPool;
end;

function THbIslandRenderer.DipToPx(ADip: Single; ADpi: Integer): Single;
begin
  Result := ADip * (Max(96, ADpi) / 96.0);
end;

procedure THbIslandRenderer.GetBodyDipSize(AMode: THbIslandMode;
  out AW, AH, ARadius: Single; out AIsPill: Boolean);
begin
  case AMode of
    imCompact:
      begin
        AW := 168.0; AH := 36.0; ARadius := 18.0; AIsPill := True;
      end;
    imExpanded:
      begin
        AW := 364.0; AH := 64.0; ARadius := 32.0; AIsPill := True;
      end;
  else
    begin
      AW := 380.0; AH := 112.0; ARadius := 28.0; AIsPill := False;
    end;
  end;
end;

function THbIslandRenderer.RenderCapsuleCanvas(const AState: THbIslandState;
  const AVisual: THbDerivedVisual; ADpi: Integer;
  out ALiveBodyRectPx: TRect): THbPremulBitmap;
var
  Scale, CW, CH, BW, BH, BR, Bx, By, ShadowBlur1, ShadowBlur2: Single;
  IsPill: Boolean;
  Surf: ISkSurface;
  C: ISkCanvas;
  BodyR, InnerR, BtnR1, BtnR2, Bounds: TRectF;
  BodyPath, InnerPath: ISkPath;
  Paint: ISkPaint;
  FontTitle, FontSub, FontBtn, FontClock: ISkFont;
  FM: TSkFontMetrics;
  Colors3: TArray<TAlphaColor>;
  Pos3: TArray<Single>;
  MutedInk: TAlphaColor;
  AnchorX, AnchorY: Single;
  I: Integer;
  BarH, BarX, Tw: Single;
begin
  Scale := Max(96, ADpi) / 96.0;
  CW := DipToPx(HB_ISLAND_CANVAS_W_DIP, ADpi);
  CH := DipToPx(HB_ISLAND_CANVAS_H_DIP, ADpi);
  Result := HbAllocPremulBitmap(Ceil(CW), Ceil(CH));
  if (not Result.IsValid) or (not HbIsSkiaReady) then
    Exit;

  GetBodyDipSize(AState.Mode, BW, BH, BR, IsPill);
  BW := DipToPx(BW, ADpi);
  BH := DipToPx(BH, ADpi);
  BR := DipToPx(BR, ADpi);
  Bx := (CW - BW) * 0.5;
  By := DipToPx(16, ADpi);
  BodyR := RectF(Bx, By, Bx + BW, By + BH);
  ALiveBodyRectPx := Rect(Floor(Bx), Floor(By), Ceil(Bx + BW), Ceil(By + BH));

  Surf := TSkSurface.MakeRasterDirect(
    TSkImageInfo.Create(Result.Width, Result.Height, TSkColorType.BGRA8888, TSkAlphaType.Premul),
    @Result.Pixels[0], Cardinal(Result.Stride));
  if Surf = nil then
    Exit;

  C := Surf.Canvas;
  // 胶囊本体与收紧阴影以外严格 Alpha = 0，确保跨进程鼠标穿透不吞点击
  C.Clear(TAlphaColors.Null);

  if IsPill then
  begin
    var B: ISkPathBuilder := TSkPathBuilder.Create;
    var BodyRR: ISkRoundRect := TSkRoundRect.Create(BodyR, BH * 0.5, BH * 0.5);
    B.AddRoundRect(BodyRR);
    BodyPath := B.Detach;
  end
  else
    BodyPath := HbSkiaBuildSquirclePath(BodyR, BR);

  Paint := TSkPaint.Create;
  Paint.AntiAlias := True;

  // 双层收紧阴影（高对比模式不画阴影）
  if not AVisual.IsHighContrastMode then
  begin
    ShadowBlur1 := 1.5 * Scale;
    ShadowBlur2 := 12.0 * Scale;
    Paint.Color := HbSkiaColorWithAlpha(AVisual.ShadowColor, 90);
    Paint.MaskFilter := TSkMaskFilter.MakeBlur(TSkBlurStyle.Normal, ShadowBlur1);
    C.Save;
    C.Translate(0, 1.5 * Scale);
    C.DrawPath(BodyPath, Paint);
    C.Restore;

    Paint.Color := HbSkiaColorWithAlpha(AVisual.ShadowColor, 72);
    Paint.MaskFilter := TSkMaskFilter.MakeBlur(TSkBlurStyle.Normal, ShadowBlur2);
    C.Save;
    C.Translate(0, 7.0 * Scale);
    C.DrawPath(BodyPath, Paint);
    C.Restore;
    Paint.MaskFilter := nil;
  end;

  // 曜石深底本体（微染主题色相，始终不透明防在白网页上消失）
  Paint.Style := TSkPaintStyle.Fill;
  Paint.Color := AVisual.CapsuleBodyColor;
  C.DrawPath(BodyPath, Paint);

  if not AVisual.IsHighContrastMode then
  begin
    // 顶部 40% 玻璃柔光
    C.Save;
    C.ClipPath(BodyPath, TSkClipOp.Intersect, True);
    Paint.Shader := TSkShader.MakeGradientLinear(
      PointF(BodyR.Left, BodyR.Top),
      PointF(BodyR.Left, BodyR.Top + BH * 0.42),
      HbSkiaColorWithAlpha(AVisual.CapsuleInk, 20),
      HbSkiaColorWithAlpha(AVisual.CapsuleInk, 0)
    );
    C.DrawRect(RectF(BodyR.Left, BodyR.Top, BodyR.Right, BodyR.Top + BH * 0.42), Paint);

    // 首次展开一次性 30° 光泽扫过（仅 Expanded 形态演示）
    if (AState.Mode = imExpanded) and (AState.SweepProgress > 0.01) and (AState.SweepProgress < 0.99) then
    begin
      var Sx := BodyR.Left - DipToPx(60, ADpi) + (BW + DipToPx(120, ADpi)) * AState.SweepProgress;
      Paint.Shader := TSkShader.MakeGradientLinear(
        PointF(Sx - DipToPx(34, ADpi), BodyR.Top),
        PointF(Sx + DipToPx(34, ADpi), BodyR.Bottom),
        HbSkiaColorWithAlpha(AVisual.CapsuleInk, 0),
        HbSkiaColorWithAlpha(AVisual.CapsuleInk, 26)
      );
      C.DrawRect(BodyR, Paint);
    end;
    Paint.Shader := nil;
    C.Restore;

    // 1px 内高光环（顶 0.28 -> 底 0.06）
    InnerR := BodyR;
    InnerR.Inflate(-0.5, -0.5);
    if IsPill then
    begin
      var B2: ISkPathBuilder := TSkPathBuilder.Create;
      var InnerRR: ISkRoundRect := TSkRoundRect.Create(InnerR, InnerR.Height * 0.5, InnerR.Height * 0.5);
      B2.AddRoundRect(InnerRR);
      InnerPath := B2.Detach;
    end
    else
      InnerPath := HbSkiaBuildSquirclePath(InnerR, Max(2.0, BR - 0.5));

    SetLength(Colors3, 3);
    Colors3[0] := HbSkiaColorWithAlpha(AVisual.CapsuleInk, 72);
    Colors3[1] := HbSkiaColorWithAlpha(AVisual.CapsuleInk, 20);
    Colors3[2] := HbSkiaColorWithAlpha(AVisual.CapsuleInk, 16);
    SetLength(Pos3, 3);
    Pos3[0] := 0.0; Pos3[1] := 0.5; Pos3[2] := 1.0;
    Paint.Style := TSkPaintStyle.Stroke;
    Paint.StrokeWidth := 1.0;
    Paint.Shader := TSkShader.MakeGradientLinear(
      PointF(InnerR.Left, InnerR.Top), PointF(InnerR.Left, InnerR.Bottom), Colors3, Pos3);
    C.DrawPath(InnerPath, Paint);
    Paint.Shader := nil;
  end;

  // 外侧 1px 分隔边（确保在深色壁纸上也轮廓清晰）
  Paint.Style := TSkPaintStyle.Stroke;
  Paint.StrokeWidth := IfThen(AVisual.IsHighContrastMode, 2.0 * Scale, 1.0);
  Paint.Color := AVisual.CapsuleOuterEdgeColor;
  C.DrawPath(BodyPath, Paint);

  // 内容：状态指示锚定于左端同一相对高度，三者互斥不争焦
  MutedInk := HbSkiaColorWithAlpha(AVisual.CapsuleInk, Byte(Round(AVisual.CapsuleMutedAlpha * 255)));
  AnchorX := BodyR.Left + DipToPx(18, ADpi);
  AnchorY := BodyR.Top + BH * 0.5;

  case AState.Mode of
    imCompact:
      begin
        // 仅呼吸圆点 + 简称 + 等宽倒计时
        var DotR := DipToPx(4.2, ADpi) * (0.9 + 0.16 * Sin(AState.PulsePhase * Pi * 2.0));
        Paint.Style := TSkPaintStyle.Fill;
        Paint.Color := HbSkiaColorWithAlpha(AVisual.CapsuleArcColor, 64);
        C.DrawCircle(PointF(AnchorX, AnchorY), DotR * 1.9, Paint);
        Paint.Color := AVisual.CapsuleArcColor;
        C.DrawCircle(PointF(AnchorX, AnchorY), DotR, Paint);

        FontTitle := HbSkiaMakeFont(FPool.UiTypeface(500), DipToPx(13, ADpi));
        FontTitle.GetMetrics(FM);
        Paint.Color := AVisual.CapsuleInk;
        C.DrawSimpleText(AState.CompactTitle, AnchorX + DipToPx(13, ADpi),
          AnchorY - (FM.Ascent + FM.Descent) * 0.5, FontTitle, Paint);

        FontClock := HbSkiaMakeFont(FPool.MonoTypeface, DipToPx(13, ADpi));
        FontClock.GetMetrics(FM);
        Tw := FontClock.MeasureText(AState.ClockText, Bounds);
        Paint.Color := MutedInk;
        C.DrawSimpleText(AState.ClockText, BodyR.Right - DipToPx(16, ADpi) - Tw,
          AnchorY - (FM.Ascent + FM.Descent) * 0.5, FontClock, Paint);
      end;

    imExpanded:
      begin
        // 仅弧光进度环（不与声波/呼吸点同屏）+ 标题 + 双胶囊操作键
        var RingCx := BodyR.Left + DipToPx(28, ADpi);
        var RingR := DipToPx(13, ADpi);
        Paint.Style := TSkPaintStyle.Stroke;
        Paint.StrokeWidth := 2.5 * Scale;
        Paint.StrokeCap := TSkStrokeCap.Round;
        Paint.Color := HbSkiaColorWithAlpha(AVisual.CapsuleInk, 34);
        C.DrawCircle(PointF(RingCx, AnchorY), RingR, Paint);
        Paint.Color := AVisual.CapsuleArcColor;
        C.DrawArc(RectF(RingCx - RingR, AnchorY - RingR, RingCx + RingR, AnchorY + RingR),
          -90, 360.0 * EnsureRange(AState.ProgressRatio, 0.05, 1.0), False, Paint);

        FontTitle := HbSkiaMakeFont(FPool.UiTypeface(600), DipToPx(14, ADpi));
        FontTitle.GetMetrics(FM);
        Paint.Style := TSkPaintStyle.Fill;
        Paint.Color := AVisual.CapsuleInk;
        C.DrawSimpleText(AState.ExpandedTitle, RingCx + RingR + DipToPx(12, ADpi),
          AnchorY - DipToPx(3, ADpi), FontTitle, Paint);

        FontSub := HbSkiaMakeFont(FPool.UiTypeface(400), DipToPx(11.5, ADpi));
        FontSub.GetMetrics(FM);
        Paint.Color := MutedInk;
        C.DrawSimpleText(AState.ClockText, RingCx + RingR + DipToPx(12, ADpi),
          AnchorY + DipToPx(14, ADpi), FontSub, Paint);

        // 右侧双胶囊按钮
        BtnR2 := RectF(BodyR.Right - DipToPx(64, ADpi), AnchorY - DipToPx(14, ADpi),
          BodyR.Right - DipToPx(14, ADpi), AnchorY + DipToPx(14, ADpi));
        BtnR1 := RectF(BtnR2.Left - DipToPx(76, ADpi), AnchorY - DipToPx(14, ADpi),
          BtnR2.Left - DipToPx(8, ADpi), AnchorY + DipToPx(14, ADpi));

        Paint.Color := AVisual.CapsuleArcColor;
        C.DrawRoundRect(BtnR1, BtnR1.Height * 0.5, BtnR1.Height * 0.5, Paint);
        FontBtn := HbSkiaMakeFont(FPool.UiTypeface(600), DipToPx(11.5, ADpi));
        FontBtn.GetMetrics(FM);
        Tw := FontBtn.MeasureText(AState.PrimaryActionText, Bounds);
        Paint.Color := AVisual.CapsuleBodyColor;
        C.DrawSimpleText(AState.PrimaryActionText, BtnR1.Left + (BtnR1.Width - Tw) * 0.5,
          AnchorY - (FM.Ascent + FM.Descent) * 0.5, FontBtn, Paint);

        Paint.Color := HbSkiaColorWithAlpha(AVisual.CapsuleInk, 28);
        C.DrawRoundRect(BtnR2, BtnR2.Height * 0.5, BtnR2.Height * 0.5, Paint);
        Tw := FontBtn.MeasureText(AState.SecondaryActionText, Bounds);
        Paint.Color := AVisual.CapsuleInk;
        C.DrawSimpleText(AState.SecondaryActionText, BtnR2.Left + (BtnR2.Width - Tw) * 0.5,
          AnchorY - (FM.Ascent + FM.Descent) * 0.5, FontBtn, Paint);
      end;

  else
    begin
      // 提醒态：声波 / 绿勾 / 红点 严格三选一互斥
      var IconCx := BodyR.Left + DipToPx(34, ADpi);
      if AState.Mode = imAlertRunning then
      begin
        Paint.Style := TSkPaintStyle.Fill;
        Paint.Color := AVisual.CapsuleArcColor;
        for I := 0 to 4 do
        begin
          BarH := DipToPx(8 + 18 * (0.35 + 0.65 * Abs(Sin(AState.PulsePhase * Pi * 2 + I * 0.85))), ADpi);
          BarX := IconCx - DipToPx(12, ADpi) + I * DipToPx(5.5, ADpi);
          C.DrawRoundRect(
            RectF(BarX, AnchorY - BarH * 0.5, BarX + DipToPx(3.4, ADpi), AnchorY + BarH * 0.5),
            DipToPx(1.7, ADpi), DipToPx(1.7, ADpi), Paint);
        end;
      end
      else if AState.Mode = imAlertSuccess then
        HbSkiaDrawCheckmarkBurst(C, IconCx, AnchorY, DipToPx(14, ADpi),
          AVisual.CapsuleSuccessColor, AVisual.CapsuleBodyColor, 1.0)
      else
      begin
        Paint.Style := TSkPaintStyle.Fill;
        Paint.Color := HbSkiaColorWithAlpha(AVisual.CapsuleDangerColor, 58);
        C.DrawCircle(PointF(IconCx, AnchorY), DipToPx(14, ADpi), Paint);
        Paint.Color := AVisual.CapsuleDangerColor;
        C.DrawCircle(PointF(IconCx, AnchorY), DipToPx(6, ADpi), Paint);
      end;

      FontTitle := HbSkiaMakeFont(FPool.UiTypeface(600), DipToPx(16, ADpi));
      FontTitle.GetMetrics(FM);
      Paint.Style := TSkPaintStyle.Fill;
      Paint.Color := AVisual.CapsuleInk;
      C.DrawSimpleText(AState.ExpandedTitle, IconCx + DipToPx(28, ADpi),
        AnchorY - DipToPx(4, ADpi), FontTitle, Paint);

      FontSub := HbSkiaMakeFont(FPool.UiTypeface(400), DipToPx(13, ADpi));
      FontSub.GetMetrics(FM);
      Paint.Color := MutedInk;
      C.DrawSimpleText(AState.DetailText, IconCx + DipToPx(28, ADpi),
        AnchorY + DipToPx(18, ADpi), FontSub, Paint);

      if AState.Mode = imAlertRunning then
      begin
        // 底部柔和进度条
        var BarTrack := RectF(BodyR.Left + DipToPx(24, ADpi), BodyR.Bottom - DipToPx(16, ADpi),
          BodyR.Right - DipToPx(24, ADpi), BodyR.Bottom - DipToPx(12, ADpi));
        Paint.Color := HbSkiaColorWithAlpha(AVisual.CapsuleInk, 28);
        C.DrawRoundRect(BarTrack, BarTrack.Height * 0.5, BarTrack.Height * 0.5, Paint);
        var FillR := BarTrack;
        FillR.Right := FillR.Left + FillR.Width * EnsureRange(AState.ProgressRatio, 0.05, 1.0);
        Paint.Color := AVisual.CapsuleArcColor;
        C.DrawRoundRect(FillR, FillR.Height * 0.5, FillR.Height * 0.5, Paint);
      end;
    end;
  end;
end;

function THbIslandRenderer.RenderThreeStatesShowcasePng(const AVisual: THbDerivedVisual;
  ADpi: Integer; const APngPath: string): Boolean;
var
  SheetW, SheetH: Integer;
  Scale: Single;
  Frame: THbPremulBitmap;
  Surf: ISkSurface;
  C: ISkCanvas;
  Paint: ISkPaint;
  FontLbl: ISkFont;
  FM: TSkFontMetrics;
  LiveR: TRect;
  States: array[0..4] of THbIslandState;
  Labels: array[0..4] of string;
  OffsetsY: array[0..4] of Single;
  I: Integer;
  CapFrame: THbPremulBitmap;
  CapImg: ISkImage;
  Info: TSkImageInfo;
begin
  Scale := Max(96, ADpi) / 96.0;
  SheetW := Ceil(DipToPx(980, ADpi));
  SheetH := Ceil(DipToPx(560, ADpi));
  Frame := HbAllocPremulBitmap(SheetW, SheetH);
  if (not Frame.IsValid) or (not HbIsSkiaReady) then
    Exit(False);

  Surf := TSkSurface.MakeRasterDirect(
    TSkImageInfo.Create(SheetW, SheetH, TSkColorType.BGRA8888, TSkAlphaType.Premul),
    @Frame.Pixels[0], Cardinal(Frame.Stride));
  if Surf = nil then
    Exit(False);
  C := Surf.Canvas;

  // 浅雅柔和演示壁纸渐变（衬托曜石胶囊通透投影）
  Paint := TSkPaint.Create;
  Paint.AntiAlias := True;
  Paint.Shader := TSkShader.MakeGradientLinear(
    PointF(0, 0), PointF(SheetW, SheetH),
    AVisual.GradTopColor, HbSkiaMixColor(AVisual.GradBottomColor, AVisual.PrimaryAccent, 0.08));
  C.DrawRect(RectF(0, 0, SheetW, SheetH), Paint);
  Paint.Shader := nil;

  // 大标题
  FontLbl := HbSkiaMakeFont(FPool.UiTypeface(600), DipToPx(20, ADpi));
  FontLbl.GetMetrics(FM);
  Paint.Color := AVisual.Ink;
  C.DrawSimpleText('灵动小胶囊 · 三态锚定舒展预览', DipToPx(36, ADpi), DipToPx(34, ADpi) + Abs(FM.Ascent), FontLbl, Paint);

  FontLbl := HbSkiaMakeFont(FPool.UiTypeface(500), DipToPx(13, ADpi));
  FontLbl.GetMetrics(FM);

  States[0] := THbIslandState.SampleCompact;      Labels[0] := '① 紧凑态（锚定呼吸点 + 等宽倒计时）';
  States[1] := THbIslandState.SampleExpanded;     Labels[1] := '② 展开态（弧光进度环 + 立即运行 / 跳过）';
  States[2] := THbIslandState.SampleAlertRunning; Labels[2] := '③ 提醒态 · 运行中（5 柱声波互斥）';
  States[3] := THbIslandState.SampleAlertSuccess; Labels[3] := '④ 提醒态 · 完成（绿色打勾互斥）';
  States[4] := THbIslandState.SampleAlertFailed;  Labels[4] := '⑤ 提醒态 · 失败（红点提示互斥）';

  OffsetsY[0] := DipToPx(92, ADpi);
  OffsetsY[1] := DipToPx(216, ADpi);
  OffsetsY[2] := DipToPx(360, ADpi);
  OffsetsY[3] := DipToPx(92, ADpi);
  OffsetsY[4] := DipToPx(286, ADpi);

  for I := 0 to 4 do
  begin
    var ColX: Single;
    if I < 3 then ColX := DipToPx(36, ADpi) else ColX := DipToPx(500, ADpi);
    Paint.Color := AVisual.InkMuted;
    C.DrawSimpleText(Labels[I], ColX, OffsetsY[I] + Abs(FM.Ascent), FontLbl, Paint);

    CapFrame := RenderCapsuleCanvas(States[I], AVisual, ADpi, LiveR);
    if CapFrame.IsValid then
    begin
      Info := TSkImageInfo.Create(CapFrame.Width, CapFrame.Height,
        TSkColorType.BGRA8888, TSkAlphaType.Premul);
      CapImg := TSkImage.MakeRasterCopy(Info, @CapFrame.Pixels[0], Cardinal(CapFrame.Stride));
      if CapImg <> nil then
        C.DrawImage(CapImg, ColX - LiveR.Left, OffsetsY[I] + DipToPx(14, ADpi));
    end;
  end;

  if Scale > 0 then
    Result := HbSavePremulBitmapToPng(Frame, APngPath)
  else
    Result := False;
end;

{ THbDynamicIslandForm }

constructor THbDynamicIslandForm.CreateNew(AOwner: TComponent; Dummy: Integer);
begin
  inherited CreateNew(AOwner, Dummy);
  FRenderer := THbIslandRenderer.Create;
  FDpi := 96;
  BorderStyle := bsNone;
  Position := poDesigned;
  ShowInTaskBar := False;
end;

destructor THbDynamicIslandForm.Destroy;
begin
  ReleaseDib;
  FreeAndNil(FRenderer);
  inherited Destroy;
end;

procedure THbDynamicIslandForm.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.Style := WS_POPUP;
  Params.ExStyle := (Params.ExStyle or HB_WS_EX_LAYERED or HB_WS_EX_TOOLWINDOW or
    HB_WS_EX_NOACTIVATE or WS_EX_TOPMOST) and not WS_EX_APPWINDOW;
end;

procedure THbDynamicIslandForm.CreateWnd;
var
  ExStyle: LONG_PTR;
begin
  inherited CreateWnd;
  // Delphi TCustomForm.SetLayeredAttribs 在 AlphaBlend=False 时会摘掉 WS_EX_LAYERED，必须补回
  ExStyle := GetWindowLongPtrW(Handle, GWL_EXSTYLE);
  if (ExStyle and HB_WS_EX_LAYERED) = 0 then
    SetWindowLongPtrW(Handle, GWL_EXSTYLE, ExStyle or HB_WS_EX_LAYERED);
  FDpi := HbGetWindowDpiSafe(Handle);
  HbDwmConfigureBackdrop(Handle, True, False, HB_DWMWCP_DONOTROUND);
  SetWindowPos(Handle, HWND_TOPMOST, 0, 0,
    MulDiv(HB_ISLAND_CANVAS_W_DIP, FDpi, 96),
    MulDiv(HB_ISLAND_CANVAS_H_DIP, FDpi, 96),
    SWP_NOMOVE or SWP_NOACTIVATE or SWP_NOREDRAW);
end;

procedure THbDynamicIslandForm.ReleaseDib;
begin
  if FDibBmp <> 0 then
  begin
    DeleteObject(FDibBmp);
    FDibBmp := 0;
  end;
  if FDibDC <> 0 then
  begin
    DeleteDC(FDibDC);
    FDibDC := 0;
  end;
  FDibBits := nil;
  FDibW := 0;
  FDibH := 0;
end;

procedure THbDynamicIslandForm.EnsureDib(AW, AH: Integer);
var
  BI: TBitmapInfo;
begin
  if (FDibBmp <> 0) and (FDibW = AW) and (FDibH = AH) then
    Exit;
  ReleaseDib;
  FDibDC := CreateCompatibleDC(0);
  FillChar(BI, SizeOf(BI), 0);
  BI.bmiHeader.biSize := SizeOf(TBitmapInfoHeader);
  BI.bmiHeader.biWidth := AW;
  BI.bmiHeader.biHeight := -AH;
  BI.bmiHeader.biPlanes := 1;
  BI.bmiHeader.biBitCount := 32;
  BI.bmiHeader.biCompression := BI_RGB;
  FDibBmp := CreateDIBSection(FDibDC, BI, DIB_RGB_COLORS, FDibBits, 0, 0);
  if (FDibBmp <> 0) and (FDibBits <> nil) then
  begin
    SelectObject(FDibDC, FDibBmp);
    FDibW := AW;
    FDibH := AH;
  end;
end;

procedure THbDynamicIslandForm.PushLayeredFrame;
var
  Frame: THbPremulBitmap;
  ScreenDC: HDC;
  PtSrc, PtDst: TPoint;
  Sz: TSize;
  Blend: TBlendFunction;
  R: TRect;
  ExStyle: LONG_PTR;
begin
  if not HandleAllocated then
    Exit;
  ExStyle := GetWindowLongPtrW(Handle, GWL_EXSTYLE);
  if (ExStyle and HB_WS_EX_LAYERED) = 0 then
    SetWindowLongPtrW(Handle, GWL_EXSTYLE, ExStyle or HB_WS_EX_LAYERED);
  Frame := FRenderer.RenderCapsuleCanvas(FState, FVisual, FDpi, FLiveBodyRect);
  if not Frame.IsValid then
    Exit;
  EnsureDib(Frame.Width, Frame.Height);
  if FDibBits = nil then
    Exit;
  Move(Frame.Pixels[0], FDibBits^, Frame.Stride * Frame.Height);

  GetWindowRect(Handle, R);
  PtDst := R.TopLeft;
  PtSrc := Point(0, 0);
  Sz.cx := Frame.Width;
  Sz.cy := Frame.Height;
  Blend.BlendOp := AC_SRC_OVER;
  Blend.BlendFlags := 0;
  Blend.SourceConstantAlpha := 255;
  Blend.AlphaFormat := AC_SRC_ALPHA;

  ScreenDC := GetDC(0);
  try
    UpdateLayeredWindow(Handle, ScreenDC, @PtDst, @Sz, FDibDC, @PtSrc, 0, @Blend, ULW_ALPHA);
  finally
    ReleaseDC(0, ScreenDC);
  end;
end;

procedure THbDynamicIslandForm.ApplyState(const AState: THbIslandState;
  const AVisual: THbDerivedVisual);
begin
  FState := AState;
  FVisual := AVisual;
  if HandleAllocated then
    PushLayeredFrame;
end;

procedure THbDynamicIslandForm.ShowAtTopCenter;
var
  Mon: HMONITOR;
  MI: TMonitorInfo;
  W, X, Y: Integer;
begin
  if not HandleAllocated then
    HandleNeeded;
  FDpi := HbGetWindowDpiSafe(Handle);
  Mon := MonitorFromWindow(Handle, MONITOR_DEFAULTTONEAREST);
  FillChar(MI, SizeOf(MI), 0);
  MI.cbSize := SizeOf(MI);
  GetMonitorInfoW(Mon, @MI);
  W := MulDiv(HB_ISLAND_CANVAS_W_DIP, FDpi, 96);
  X := MI.rcWork.Left + (MI.rcWork.Right - MI.rcWork.Left - W) div 2;
  Y := MI.rcWork.Top + MulDiv(10, FDpi, 96);
  SetWindowPos(Handle, HWND_TOPMOST, X, Y, W, MulDiv(HB_ISLAND_CANVAS_H_DIP, FDpi, 96),
    SWP_NOACTIVATE or SWP_SHOWWINDOW);
  PushLayeredFrame;
end;

procedure THbDynamicIslandForm.WMMouseActivate(var Message: TWMMouseActivate);
begin
  Message.Result := MA_NOACTIVATE;
end;

procedure THbDynamicIslandForm.WMEraseBkgnd(var Message: TWMEraseBkgnd);
begin
  Message.Result := 1;
end;

procedure THbDynamicIslandForm.WMPaint(var Message: TWMPaint);
var
  PS: TPaintStruct;
begin
  BeginPaint(Handle, PS);
  EndPaint(Handle, PS);
end;

procedure THbDynamicIslandForm.WMNCHitTest(var Message: TWMNCHitTest);
var
  Pt: TPoint;
begin
  Pt.X := SmallInt(Message.XPos);
  Pt.Y := SmallInt(Message.YPos);
  Winapi.Windows.ScreenToClient(Handle, Pt);
  if PtInRect(FLiveBodyRect, Pt) then
    Message.Result := HTCLIENT
  else
    // 阴影与外围严格穿透，绝不误挡桌面或底层软件点击
    Message.Result := HTTRANSPARENT;
end;

end.
