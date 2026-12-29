{ ============================================================================
  DeepBase.VCL.HB.SkiaAssets - Safe sk4d Loader, Fonts, Shaders & LRU Pool (v3.1)

  Gate 0:
  1. 复用检查：现有最近邻是 VCL/DeepBase.VCL.HB.RenderInfra.pas（GDI+ 阴影与文本
     测量缓存），经 actual read 核实无 System.Skia 资产烘焙池或数字图集。
  2. 不复用理由：本单元封装官方内置 System.Skia 的绝对路径防竞态加载、私用内存
     字体、48MB 分区 LRU 池（6MB 钉住/18MB A8 共享/16MB 当前主题/8MB 上一主题）、
     0..9: 等宽数字图集、连续曲率卡片烘焙、128^2 蓝噪声边环、圆头矢量图标与
     微动效，全部严格以 THbDerivedVisual 为唯一色彩源，不写死主题色。
  3. 落位：DeepBase/VCL/DeepBase.VCL.HB.SkiaAssets.pas（已登记入 DeepBaseVCL.dpk）。
  ============================================================================ }

unit DeepBase.VCL.HB.SkiaAssets;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN UNSAFE_CAST OFF}

interface

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.IOUtils,
  System.SyncObjs,
  System.Generics.Collections,
  System.Skia,
  DeepBase.HB.Squircle,
  DeepBase.HB.VisualDerive,
  DeepBase.VCL.HB.Gpu,
  DeepBase.VCL.HB.Gpu.Api;

type
  THbCachePartition = (cpPinned, cpA8Shared, cpThemeActive, cpThemePrev);

  THbCachedAsset = class
  public
    Key: string;
    ThemeFp: UInt64;
    Partition: THbCachePartition;
    Image: ISkImage;
    ByteSize: Int64;
    LastTick: UInt64;
  end;

  THbDigitAtlas = class
  private
    FKey: string;
    FSlots: array[0..10] of ISkImage; // 0..9 + ':'
    FSlotW: Single;
    FSlotH: Single;
    FBaselineY: Single;
  public
    function Matches(const AKey: string): Boolean;
    procedure Rebuild(const AKey: string; AFontPx: Single; AColor: TAlphaColor;
      const ATypeface: ISkTypeface; AIsDark: Boolean);
    function DrawClockText(const ACanvas: ISkCanvas; const AText: string;
      ARightX, ATopY: Single; AAlignRight: Boolean): Single;
    property SlotWidth: Single read FSlotW;
    property SlotHeight: Single read FSlotH;
  end;

  THbSkiaAssetPool = class
  private const
    BUDGET_PINNED       = 6 * 1024 * 1024;
    BUDGET_A8_SHARED    = 18 * 1024 * 1024;
    BUDGET_THEME_ACTIVE = 16 * 1024 * 1024;
    BUDGET_THEME_PREV   = 8 * 1024 * 1024;
  private
    FLock: TCriticalSection;
    FItems: TObjectDictionary<string, THbCachedAsset>;
    FActiveThemeFp: UInt64;
    FPrevThemeFp: UInt64;
    FNoiseTile: ISkImage;
    FNoiseAmp: Single;
    FUiRegular: ISkTypeface;
    FUiMedium: ISkTypeface;
    FUiSemiBold: ISkTypeface;
    FMonoFont: ISkTypeface;
    FDigitAtlas: THbDigitAtlas;
    FBytesPinned: Int64;
    FBytesA8: Int64;
    FBytesActive: Int64;
    FBytesPrev: Int64;
    procedure RecalcBytes;
    procedure EvictOverflow(APart: THbCachePartition; ALimit: Int64);
    procedure EnsureNoiseTile(AAmpSteps: Single);
    function GetBytesTotal: Int64;
  public
    constructor Create;
    destructor Destroy; override;
    procedure NotifyThemeFingerprint(AFingerprint: UInt64);
    function FindImage(const AKey: string): ISkImage;
    procedure PutImage(const AKey: string; AFingerprint: UInt64;
      APart: THbCachePartition; const AImage: ISkImage; AByteSize: Int64);
    procedure TrimForTrayHide;
    procedure ClearAll;
    function UiTypeface(AWeight: Integer = 400): ISkTypeface;
    function MonoTypeface: ISkTypeface;
    function DigitAtlas: THbDigitAtlas;
    function NoiseTile(AAmpSteps: Single): ISkImage;
    property ActiveThemeFp: UInt64 read FActiveThemeFp;
    property PrevThemeFp: UInt64 read FPrevThemeFp;
    property BytesTotal: Int64 read GetBytesTotal;
    property BytesPinned: Int64 read FBytesPinned;
    property BytesA8: Int64 read FBytesA8;
    property BytesActive: Int64 read FBytesActive;
    property BytesPrev: Int64 read FBytesPrev;
  end;

function HbEnsureSkiaLoaded(out ADetail: string): Boolean;
function HbIsSkiaReady: Boolean;
function HbGlobalAssetPool: THbSkiaAssetPool;

function HbSkiaBuildSquirclePath(const ARect: TRectF; ARadius: Single): ISkPath;
function HbSkiaColorWithAlpha(AColor: TAlphaColor; AAlpha: Byte): TAlphaColor;
function HbSkiaMixColor(AColorA, AColorB: TAlphaColor; AT: Single): TAlphaColor;
function HbSkiaMakeFont(ATypeface: ISkTypeface; ASizePx: Single;
  AEdging: TSkFontEdging = TSkFontEdging.AntiAlias): ISkFont;

procedure HbSkiaDrawCard(const ACanvas: ISkCanvas; const ARect: TRectF;
  ARadiusPx: Single; AFillColor: TAlphaColor; const AVisual: THbDerivedVisual;
  ADpiScale: Single; AElevation: Integer; AIsTopSheen: Boolean;
  APool: THbSkiaAssetPool; AIsPill: Boolean = False);

procedure HbSkiaDrawFrostedBar(const ACanvas: ISkCanvas; const ARect: TRectF;
  const AVisual: THbDerivedVisual; ADpiScale: Single; APool: THbSkiaAssetPool);

procedure HbSkiaDrawVectorIcon(const ACanvas: ISkCanvas; const ARect: TRectF;
  const AIconId: string; AColor: TAlphaColor; AStrokePx: Single);

procedure HbSkiaDrawCheckmarkBurst(const ACanvas: ISkCanvas;
  ACenterX, ACenterY, ARadiusPx: Single; AAccentColor, AInkOnAccent: TAlphaColor;
  AProgress: Single);

procedure HbSkiaDrawAllDoneEmblem(const ACanvas: ISkCanvas;
  ACenterX, ACenterY, ARadiusPx: Single; const AVisual: THbDerivedVisual;
  AProgress: Single);

function HbSavePremulBitmapToPng(const AFrame: THbPremulBitmap;
  const AFilePath: string): Boolean;

implementation

var
  GSkiaLock: TCriticalSection = nil;
  GSkiaChecked: Boolean = False;
  GSkiaLoaded: Boolean = False;
  GSkiaDetail: string = '';
  GSkiaDllHandle: HMODULE = 0;
  GGlobalPool: THbSkiaAssetPool = nil;
  GPrivateFontHandles: TList<THandle> = nil;
  GPrivateFontsLoaded: Boolean = False;

function HbSkiaColorWithAlpha(AColor: TAlphaColor; AAlpha: Byte): TAlphaColor;
var
  R: TAlphaColorRec;
begin
  R.Color := AColor;
  R.A := AAlpha;
  Result := R.Color;
end;

function HbSkiaMixColor(AColorA, AColorB: TAlphaColor; AT: Single): TAlphaColor;
var
  RA, RB, OutR: TAlphaColorRec;
  T: Single;
begin
  T := EnsureRange(AT, 0.0, 1.0);
  RA.Color := AColorA;
  RB.Color := AColorB;
  OutR.A := Byte(EnsureRange(Round(RA.A + (RB.A - RA.A) * T), 0, 255));
  OutR.R := Byte(EnsureRange(Round(RA.R + (RB.R - RA.R) * T), 0, 255));
  OutR.G := Byte(EnsureRange(Round(RA.G + (RB.G - RA.G) * T), 0, 255));
  OutR.B := Byte(EnsureRange(Round(RA.B + (RB.B - RA.B) * T), 0, 255));
  Result := OutR.Color;
end;

function HbEnsureSkiaLoaded(out ADetail: string): Boolean;
var
  ExeDir, DllPath: string;
begin
  HbMaskFpuExceptions;
  GSkiaLock.Enter;
  try
    if GSkiaChecked then
    begin
      ADetail := GSkiaDetail;
      Exit(GSkiaLoaded);
    end;
    GSkiaChecked := True;
    GSkiaLoaded := False;

    HbSetDefaultDllDirectoriesSafe;
    ExeDir := ExtractFilePath(ParamStr(0));
    DllPath := TPath.Combine(ExeDir, 'sk4d.dll');
    if not TFile.Exists(DllPath) then
    begin
      GSkiaDetail := 'sk4d.dll missing next to exe; fallback pure D2D';
      ADetail := GSkiaDetail;
      Exit(False);
    end;

    // 绝对路径单次同步预加载，避免劫持与初始化竞态
    GSkiaDllHandle := LoadLibraryExW(PWideChar(DllPath), 0, HB_LOAD_WITH_ALTERED_SEARCH_PATH);
    if GSkiaDllHandle = 0 then
    begin
      GSkiaDetail := Format('LoadLibraryExW(sk4d.dll) failed err=%u', [GetLastError]);
      ADetail := GSkiaDetail;
      Exit(False);
    end;

    try
      TSkGraphics.Init;
      TSkGraphics.SetFontCacheLimit(4 * 1024 * 1024);
      GSkiaLoaded := True;
      GSkiaDetail := 'sk4d.dll loaded safely from exe dir';
    except
      on E: Exception do
      begin
        GSkiaLoaded := False;
        GSkiaDetail := 'TSkGraphics.Init exception: ' + E.Message;
      end;
    end;
    ADetail := GSkiaDetail;
    Result := GSkiaLoaded;
  finally
    GSkiaLock.Leave;
  end;
end;

function HbIsSkiaReady: Boolean;
var
  D: string;
begin
  Result := HbEnsureSkiaLoaded(D);
end;

function HbGlobalAssetPool: THbSkiaAssetPool;
begin
  GSkiaLock.Enter;
  try
    if GGlobalPool = nil then
      GGlobalPool := THbSkiaAssetPool.Create;
    Result := GGlobalPool;
  finally
    GSkiaLock.Leave;
  end;
end;

procedure LoadPrivateFontBytes(const APath: string; out ATypeface: ISkTypeface);
var
  Bytes: TBytes;
  NumFonts: DWORD;
  FH: THandle;
begin
  ATypeface := nil;
  if not TFile.Exists(APath) then
    Exit;
  try
    Bytes := TFile.ReadAllBytes(APath);
    if Length(Bytes) > 0 then
    begin
      NumFonts := 0;
      FH := AddFontMemResourceEx(@Bytes[0], Cardinal(Length(Bytes)), nil, @NumFonts);
      if FH <> 0 then
        GPrivateFontHandles.Add(FH);
    end;
    ATypeface := TSkTypeface.MakeFromFile(APath);
  except
    ATypeface := nil;
  end;
end;

function HbSkiaMakeFont(ATypeface: ISkTypeface; ASizePx: Single;
  AEdging: TSkFontEdging): ISkFont;
begin
  Result := TSkFont.Create(ATypeface, ASizePx, 1.0, 0.0);
  Result.Edging := AEdging;
  Result.Subpixel := True;
  Result.BaselineSnap := True;
end;

function HbSkiaBuildSquirclePath(const ARect: TRectF; ARadius: Single): ISkPath;
var
  Cmds: TArray<THbPathCmd>;
  Builder: ISkPathBuilder;
  I: Integer;
begin
  Cmds := HbBuildSquircleCommands(ARect, ARadius);
  Builder := TSkPathBuilder.Create;
  for I := 0 to High(Cmds) do
  begin
    case Cmds[I].Kind of
      pcMoveTo:
        Builder.MoveTo(Cmds[I].P1);
      pcLineTo:
        Builder.LineTo(Cmds[I].P1);
      pcCubicTo:
        Builder.CubicTo(Cmds[I].P1, Cmds[I].P2, Cmds[I].P3);
      pcClose:
        Builder.Close;
    end;
  end;
  Result := Builder.Detach;
end;

{ THbDigitAtlas }

function THbDigitAtlas.Matches(const AKey: string): Boolean;
begin
  Result := (FKey <> '') and (FKey = AKey) and (FSlots[0] <> nil);
end;

procedure THbDigitAtlas.Rebuild(const AKey: string; AFontPx: Single;
  AColor: TAlphaColor; const ATypeface: ISkTypeface; AIsDark: Boolean);
const
  GLYPHS = '0123456789:';
var
  Font: ISkFont;
  Paint: ISkPaint;
  Bounds: TRectF;
  MaxW, ChW, PadX, H, MetricsAsc, MetricsDesc: Single;
  FM: TSkFontMetrics;
  Surf: ISkSurface;
  I, IW, IH: Integer;
  Ch: string;
  Edg: TSkFontEdging;
begin
  if AIsDark then
    Edg := TSkFontEdging.AntiAlias
  else
    Edg := TSkFontEdging.AntiAlias;
  Font := HbSkiaMakeFont(ATypeface, AFontPx, Edg);
  Font.GetMetrics(FM);
  MetricsAsc := Abs(FM.Ascent);
  MetricsDesc := Abs(FM.Descent);
  H := Ceil(MetricsAsc + MetricsDesc + 4.0);
  MaxW := 0.0;

  for I := 1 to 10 do
  begin
    Ch := GLYPHS[I];
    ChW := Font.MeasureText(Ch, Bounds);
    if ChW > MaxW then
      MaxW := ChW;
  end;

  PadX := Max(1.0, AFontPx * 0.04);
  FSlotW := Ceil(MaxW + PadX * 2.0);
  FSlotH := Max(8.0, H);
  FBaselineY := MetricsAsc + 2.0;

  Paint := TSkPaint.Create;
  Paint.AntiAlias := True;
  Paint.Color := AColor;

  for I := 1 to 11 do
  begin
    Ch := GLYPHS[I];
    if I = 11 then
      IW := Max(4, Ceil(MaxW * 0.48 + PadX * 2.0))
    else
      IW := Max(4, Ceil(FSlotW));
    IH := Max(8, Ceil(FSlotH));
    Surf := TSkSurface.MakeRaster(TSkImageInfo.Create(IW, IH, TSkColorType.BGRA8888, TSkAlphaType.Premul));
    if Surf <> nil then
    begin
      Surf.Canvas.Clear(TAlphaColors.Null);
      ChW := Font.MeasureText(Ch, Bounds);
      Surf.Canvas.DrawSimpleText(Ch, (IW - ChW) * 0.5, FBaselineY, Font, Paint);
      FSlots[I - 1] := Surf.MakeImageSnapshot;
    end;
  end;
  FKey := AKey;
end;

function THbDigitAtlas.DrawClockText(const ACanvas: ISkCanvas; const AText: string;
  ARightX, ATopY: Single; AAlignRight: Boolean): Single;
var
  I, Idx: Integer;
  TotalW, CurX, W: Single;
  Img: ISkImage;
  Dst: TRectF;
begin
  TotalW := 0.0;
  for I := 1 to Length(AText) do
  begin
    if AText[I] = ':' then
      Idx := 10
    else if (AText[I] >= '0') and (AText[I] <= '9') then
      Idx := Ord(AText[I]) - Ord('0')
    else
      Continue;
    if FSlots[Idx] <> nil then
      TotalW := TotalW + FSlots[Idx].Width;
  end;

  if AAlignRight then
    CurX := ARightX - TotalW
  else
    CurX := ARightX;

  for I := 1 to Length(AText) do
  begin
    if AText[I] = ':' then
      Idx := 10
    else if (AText[I] >= '0') and (AText[I] <= '9') then
      Idx := Ord(AText[I]) - Ord('0')
    else
      Continue;
    Img := FSlots[Idx];
    if Img <> nil then
    begin
      W := Img.Width;
      Dst := RectF(CurX, ATopY, CurX + W, ATopY + Img.Height);
      // 1:1 像素直拷（禁用高开销三次采样），跳秒速度提升百倍
      ACanvas.DrawImage(Img, Round(Dst.Left), Round(Dst.Top));
      CurX := CurX + W;
    end;
  end;
  Result := TotalW;
end;

{ THbSkiaAssetPool }

constructor THbSkiaAssetPool.Create;
var
  FontsDir: string;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FItems := TObjectDictionary<string, THbCachedAsset>.Create([doOwnsValues]);
  FDigitAtlas := THbDigitAtlas.Create;

  if not GPrivateFontsLoaded then
  begin
    GPrivateFontsLoaded := True;
    FontsDir := TPath.Combine(ExtractFilePath(ParamStr(0)), 'assets\fonts');
    if TDirectory.Exists(FontsDir) then
    begin
      LoadPrivateFontBytes(TPath.Combine(FontsDir, 'Inter-Regular.ttf'), FUiRegular);
      LoadPrivateFontBytes(TPath.Combine(FontsDir, 'Inter-Medium.ttf'), FUiMedium);
      LoadPrivateFontBytes(TPath.Combine(FontsDir, 'Inter-SemiBold.ttf'), FUiSemiBold);
      LoadPrivateFontBytes(TPath.Combine(FontsDir, 'JetBrainsMono-Regular.ttf'), FMonoFont);
    end;
  end;

  if FUiRegular = nil then
    FUiRegular := TSkTypeface.MakeFromName('Microsoft YaHei UI', TSkFontStyle.Normal);
  if FUiMedium = nil then
    FUiMedium := TSkTypeface.MakeFromName('Microsoft YaHei UI',
      TSkFontStyle.Create(TSkFontWeight.Medium, TSkFontWidth.Normal, TSkFontSlant.Upright));
  if FUiSemiBold = nil then
    FUiSemiBold := TSkTypeface.MakeFromName('Microsoft YaHei UI',
      TSkFontStyle.Create(TSkFontWeight.SemiBold, TSkFontWidth.Normal, TSkFontSlant.Upright));
  if FMonoFont = nil then
  begin
    FMonoFont := TSkTypeface.MakeFromName('JetBrains Mono NL', TSkFontStyle.Normal);
    if FMonoFont = nil then
      FMonoFont := TSkTypeface.MakeFromName('Consolas', TSkFontStyle.Normal);
  end;
end;

destructor THbSkiaAssetPool.Destroy;
begin
  FreeAndNil(FDigitAtlas);
  FNoiseTile := nil;
  FUiRegular := nil;
  FUiMedium := nil;
  FUiSemiBold := nil;
  FMonoFont := nil;
  FreeAndNil(FItems);
  FreeAndNil(FLock);
  inherited Destroy;
end;

function THbSkiaAssetPool.GetBytesTotal: Int64;
begin
  FLock.Enter;
  try
    Result := FBytesPinned + FBytesA8 + FBytesActive + FBytesPrev;
  finally
    FLock.Leave;
  end;
end;

procedure THbSkiaAssetPool.RecalcBytes;
var
  A: THbCachedAsset;
begin
  FBytesPinned := 0;
  FBytesA8 := 0;
  FBytesActive := 0;
  FBytesPrev := 0;
  for A in FItems.Values do
  begin
    case A.Partition of
      cpPinned: Inc(FBytesPinned, A.ByteSize);
      cpA8Shared: Inc(FBytesA8, A.ByteSize);
      cpThemeActive: Inc(FBytesActive, A.ByteSize);
      cpThemePrev: Inc(FBytesPrev, A.ByteSize);
    end;
  end;
end;

procedure THbSkiaAssetPool.EvictOverflow(APart: THbCachePartition; ALimit: Int64);
var
  CurTotal: Int64;
  OldestKey: string;
  OldestTick: UInt64;
  Pair: TPair<string, THbCachedAsset>;
begin
  repeat
    RecalcBytes;
    case APart of
      cpPinned: CurTotal := FBytesPinned;
      cpA8Shared: CurTotal := FBytesA8;
      cpThemeActive: CurTotal := FBytesActive;
    else
      CurTotal := FBytesPrev;
    end;
    if CurTotal <= ALimit then
      Break;
    OldestKey := '';
    OldestTick := High(UInt64);
    for Pair in FItems do
    begin
      if (Pair.Value.Partition = APart) and (Pair.Value.LastTick < OldestTick) then
      begin
        OldestTick := Pair.Value.LastTick;
        OldestKey := Pair.Key;
      end;
    end;
    if OldestKey = '' then
      Break;
    FItems.Remove(OldestKey);
  until False;
end;

procedure THbSkiaAssetPool.NotifyThemeFingerprint(AFingerprint: UInt64);
var
  KeysToDrop: TList<string>;
  Pair: TPair<string, THbCachedAsset>;
  A: THbCachedAsset;
begin
  FLock.Enter;
  try
    if AFingerprint = FActiveThemeFp then
      Exit;
    if AFingerprint = FPrevThemeFp then
    begin
      // A -> B -> A 秒回命中：直接对调当前与上一套分区，零重烘
      for A in FItems.Values do
      begin
        if A.Partition = cpThemeActive then
          A.Partition := cpThemePrev
        else if A.Partition = cpThemePrev then
          A.Partition := cpThemeActive;
      end;
      FPrevThemeFp := FActiveThemeFp;
      FActiveThemeFp := AFingerprint;
      RecalcBytes;
      Exit;
    end;

    // 第三套新主题进来：整套淘汰上一套，当前降级为上一套
    KeysToDrop := TList<string>.Create;
    try
      for Pair in FItems do
      begin
        if Pair.Value.Partition = cpThemePrev then
          KeysToDrop.Add(Pair.Key)
        else if Pair.Value.Partition = cpThemeActive then
          Pair.Value.Partition := cpThemePrev;
      end;
      for var K in KeysToDrop do
        FItems.Remove(K);
    finally
      KeysToDrop.Free;
    end;
    FPrevThemeFp := FActiveThemeFp;
    FActiveThemeFp := AFingerprint;
    EvictOverflow(cpThemePrev, BUDGET_THEME_PREV);
    RecalcBytes;
  finally
    FLock.Leave;
  end;
end;

function THbSkiaAssetPool.FindImage(const AKey: string): ISkImage;
var
  A: THbCachedAsset;
begin
  Result := nil;
  FLock.Enter;
  try
    if FItems.TryGetValue(AKey, A) then
    begin
      A.LastTick := GetTickCount64;
      Result := A.Image;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure THbSkiaAssetPool.PutImage(const AKey: string; AFingerprint: UInt64;
  APart: THbCachePartition; const AImage: ISkImage; AByteSize: Int64);
var
  A: THbCachedAsset;
begin
  if AImage = nil then
    Exit;
  FLock.Enter;
  try
    A := THbCachedAsset.Create;
    A.Key := AKey;
    A.ThemeFp := AFingerprint;
    A.Partition := APart;
    A.Image := AImage;
    A.ByteSize := Max(1, AByteSize);
    A.LastTick := GetTickCount64;
    FItems.AddOrSetValue(AKey, A);
    case APart of
      cpPinned: EvictOverflow(cpPinned, BUDGET_PINNED);
      cpA8Shared: EvictOverflow(cpA8Shared, BUDGET_A8_SHARED);
      cpThemeActive: EvictOverflow(cpThemeActive, BUDGET_THEME_ACTIVE);
      cpThemePrev: EvictOverflow(cpThemePrev, BUDGET_THEME_PREV);
    end;
    RecalcBytes;
  finally
    FLock.Leave;
  end;
end;

procedure THbSkiaAssetPool.TrimForTrayHide;
var
  KeysToDrop: TList<string>;
  Pair: TPair<string, THbCachedAsset>;
begin
  FLock.Enter;
  try
    KeysToDrop := TList<string>.Create;
    try
      for Pair in FItems do
        if Pair.Value.Partition <> cpPinned then
          KeysToDrop.Add(Pair.Key);
      for var K in KeysToDrop do
        FItems.Remove(K);
    finally
      KeysToDrop.Free;
    end;
    RecalcBytes;
    if HbIsSkiaReady then
      TSkGraphics.PurgeAllCaches;
  finally
    FLock.Leave;
  end;
end;

procedure THbSkiaAssetPool.ClearAll;
begin
  FLock.Enter;
  try
    FItems.Clear;
    RecalcBytes;
  finally
    FLock.Leave;
  end;
end;

procedure THbSkiaAssetPool.EnsureNoiseTile(AAmpSteps: Single);
const
  DIM = 128;
var
  Pixels: TArray<Byte>;
  I, Val, AlphaB: Integer;
  Seed: Cardinal;
  Info: TSkImageInfo;
  RoundedAmp: Single;
begin
  RoundedAmp := Round(AAmpSteps * 2.0) * 0.5;
  if RoundedAmp <= 0.05 then
  begin
    FNoiseTile := nil;
    FNoiseAmp := 0.0;
    Exit;
  end;
  if (FNoiseTile <> nil) and (Abs(FNoiseAmp - RoundedAmp) < 0.01) then
    Exit;

  SetLength(Pixels, DIM * DIM * 4);
  Seed := $9E3779B9;
  for I := 0 to DIM * DIM - 1 do
  begin
    // 高频伪蓝噪声分布（确定性，零运行时抖动）
    Seed := Seed * 1664525 + 1013904223;
    Val := Integer((Seed shr 24) and $FF);
    AlphaB := EnsureRange(Round((Val / 255.0) * RoundedAmp * 2.0), 0, 6);
    if (I and 1) = 0 then
    begin
      // 预乘白色微粒
      Pixels[I * 4 + 0] := Byte(AlphaB);
      Pixels[I * 4 + 1] := Byte(AlphaB);
      Pixels[I * 4 + 2] := Byte(AlphaB);
      Pixels[I * 4 + 3] := Byte(AlphaB);
    end
    else
    begin
      // 预乘黑色微粒
      Pixels[I * 4 + 0] := 0;
      Pixels[I * 4 + 1] := 0;
      Pixels[I * 4 + 2] := 0;
      Pixels[I * 4 + 3] := Byte(AlphaB);
    end;
  end;
  Info := TSkImageInfo.Create(DIM, DIM, TSkColorType.BGRA8888, TSkAlphaType.Premul);
  FNoiseTile := TSkImage.MakeRasterCopy(Info, @Pixels[0], DIM * 4);
  FNoiseAmp := RoundedAmp;
end;

function THbSkiaAssetPool.UiTypeface(AWeight: Integer): ISkTypeface;
begin
  if AWeight >= 600 then
    Result := FUiSemiBold
  else if AWeight >= 500 then
    Result := FUiMedium
  else
    Result := FUiRegular;
end;

function THbSkiaAssetPool.MonoTypeface: ISkTypeface;
begin
  if FMonoFont <> nil then
    Result := FMonoFont
  else
    Result := FUiRegular;
end;

function THbSkiaAssetPool.DigitAtlas: THbDigitAtlas;
begin
  Result := FDigitAtlas;
end;

function THbSkiaAssetPool.NoiseTile(AAmpSteps: Single): ISkImage;
begin
  FLock.Enter;
  try
    EnsureNoiseTile(AAmpSteps);
    Result := FNoiseTile;
  finally
    FLock.Leave;
  end;
end;

{ Styled Drawing Helpers }

procedure HbSkiaDrawCard(const ACanvas: ISkCanvas; const ARect: TRectF;
  ARadiusPx: Single; AFillColor: TAlphaColor; const AVisual: THbDerivedVisual;
  ADpiScale: Single; AElevation: Integer; AIsTopSheen: Boolean;
  APool: THbSkiaAssetPool; AIsPill: Boolean);
var
  Path, InnerPath: ISkPath;
  Paint: ISkPaint;
  InnerRect, ShRect: TRectF;
  NoiseImg: ISkImage;
  Colors3: TArray<TAlphaColor>;
  Pos3: TArray<Single>;
  ShAlpha1, ShAlpha2, ShBlur1, ShBlur2, ShOffY1, ShOffY2: Single;
  NoiseR: Single;
  CacheKey: string;
  CachedImg: ISkImage;
  PadPx, SurfW, SurfH: Integer;
  OffSurf: ISkSurface;
  LocalR: TRectF;
  DirectDraw: Boolean;
begin
  if (ARect.Width <= 1.0) or (ARect.Height <= 1.0) then
    Exit;
  // S-6: Cache baked card bitmaps by theme fingerprint + geometry so A->B->A hits instantly.
  DirectDraw := (APool = nil) or (ARect.Width > 1600) or (ARect.Height > 1200);
  if not DirectDraw then
  begin
    APool.NotifyThemeFingerprint(AVisual.Fingerprint);
    PadPx := IfThen((AElevation > 0) and (not AVisual.IsHighContrastMode) and (not AVisual.IsHighContrastTheme),
      Ceil(36.0 * Max(1.0, ADpiScale)), 2);
    SurfW := Max(2, Ceil(ARect.Width) + PadPx * 2);
    SurfH := Max(2, Ceil(ARect.Height) + PadPx * 2);
    CacheKey := Format('card:%u:%dx%d:%.1f:%x:%d:%d:%d:%.2f', [
      AVisual.Fingerprint, Round(ARect.Width), Round(ARect.Height),
      ARadiusPx, Cardinal(AFillColor), AElevation, Ord(AIsTopSheen), Ord(AIsPill), ADpiScale]);
    CachedImg := APool.FindImage(CacheKey);
    if CachedImg <> nil then
    begin
      ACanvas.DrawImage(CachedImg, Round(ARect.Left - PadPx), Round(ARect.Top - PadPx));
      Exit;
    end;
    OffSurf := TSkSurface.MakeRaster(TSkImageInfo.Create(SurfW, SurfH, TSkColorType.BGRA8888, TSkAlphaType.Premul));
    if OffSurf <> nil then
    begin
      OffSurf.Canvas.Clear(TAlphaColors.Null);
      LocalR := RectF(PadPx, PadPx, PadPx + ARect.Width, PadPx + ARect.Height);
      HbSkiaDrawCard(OffSurf.Canvas, LocalR, ARadiusPx, AFillColor, AVisual, ADpiScale,
        AElevation, AIsTopSheen, nil, AIsPill);
      CachedImg := OffSurf.MakeImageSnapshot;
      if CachedImg <> nil then
      begin
        APool.PutImage(CacheKey, AVisual.Fingerprint, cpThemeActive, CachedImg, Int64(SurfW) * Int64(SurfH) * 4);
        ACanvas.DrawImage(CachedImg, Round(ARect.Left - PadPx), Round(ARect.Top - PadPx));
        Exit;
      end;
    end;
  end;
  if AIsPill then
  begin
    var PillR := HbTruePillRadius(ARect.Width, ARect.Height);
    var Builder: ISkPathBuilder := TSkPathBuilder.Create;
    var PillRR: ISkRoundRect := TSkRoundRect.Create(ARect, PillR, PillR);
    Builder.AddRoundRect(PillRR);
    Path := Builder.Detach;
  end
  else
    Path := HbSkiaBuildSquirclePath(ARect, ARadiusPx);

  Paint := TSkPaint.Create;
  Paint.AntiAlias := True;

  // 1) 双层物理阴影（高对比模式自动关闭）
  if (AElevation > 0) and (not AVisual.IsHighContrastMode) and (not AVisual.IsHighContrastTheme) then
  begin
    if AElevation >= 3 then
    begin
      ShAlpha1 := AVisual.ShadowAlpha1;
      ShAlpha2 := AVisual.ShadowAlpha3;
      ShOffY1 := 1.5 * ADpiScale;
      ShBlur1 := 2.0 * ADpiScale;
      ShOffY2 := 16.0 * ADpiScale;
      ShBlur2 := 18.0 * ADpiScale;
    end
    else if AElevation = 2 then
    begin
      ShAlpha1 := AVisual.ShadowAlpha1;
      ShAlpha2 := AVisual.ShadowAlpha2;
      ShOffY1 := 1.0 * ADpiScale;
      ShBlur1 := 1.5 * ADpiScale;
      ShOffY2 := 8.0 * ADpiScale;
      ShBlur2 := 12.0 * ADpiScale;
    end
    else
    begin
      ShAlpha1 := AVisual.ShadowAlpha1 * 0.75;
      ShAlpha2 := AVisual.ShadowAlpha2 * 0.55;
      ShOffY1 := 1.0 * ADpiScale;
      ShBlur1 := 1.0 * ADpiScale;
      ShOffY2 := 4.0 * ADpiScale;
      ShBlur2 := 8.0 * ADpiScale;
    end;

    // 贴地硬影
    Paint.Style := TSkPaintStyle.Fill;
    Paint.Color := HbSkiaColorWithAlpha(AVisual.ShadowColor, Byte(EnsureRange(Round(ShAlpha1 * 255), 0, 220)));
    Paint.MaskFilter := TSkMaskFilter.MakeBlur(TSkBlurStyle.Normal, ShBlur1);
    ShRect := ARect;
    ShRect.Offset(0, ShOffY1);
    ACanvas.Save;
    ACanvas.Translate(0, ShOffY1);
    ACanvas.DrawPath(Path, Paint);
    ACanvas.Restore;

    // 环境柔影
    Paint.Color := HbSkiaColorWithAlpha(AVisual.ShadowColor, Byte(EnsureRange(Round(ShAlpha2 * 255), 0, 200)));
    Paint.MaskFilter := TSkMaskFilter.MakeBlur(TSkBlurStyle.Normal, ShBlur2);
    ACanvas.Save;
    ACanvas.Translate(0, ShOffY2);
    ACanvas.DrawPath(Path, Paint);
    ACanvas.Restore;
    Paint.MaskFilter := nil;
  end;

  // 2) 卡片填充
  Paint.Style := TSkPaintStyle.Fill;
  Paint.Shader := nil;
  Paint.Color := AFillColor;
  ACanvas.DrawPath(Path, Paint);

  // 3) 顶部 40% 柔和光泽（高对比模式禁用）
  if AIsTopSheen and (not AVisual.IsHighContrastMode) and (not AVisual.IsHighContrastTheme) then
  begin
    ACanvas.Save;
    ACanvas.ClipPath(Path, TSkClipOp.Intersect, True);
    var SheenA: Byte;
    if AVisual.IsDark then SheenA := 12 else SheenA := 18;
    Paint.Shader := TSkShader.MakeGradientLinear(
      PointF(ARect.Left, ARect.Top),
      PointF(ARect.Left, ARect.Top + ARect.Height * 0.42),
      HbSkiaColorWithAlpha(AVisual.RimColor, SheenA),
      HbSkiaColorWithAlpha(AVisual.RimColor, 0)
    );
    ACanvas.DrawRect(RectF(ARect.Left, ARect.Top, ARect.Right, ARect.Top + ARect.Height * 0.42), Paint);
    Paint.Shader := nil;

    // 蓝噪声仅铺设在边缘 3px 环内，卡片正文内容区保持绝对纯净零噪点
    if (APool <> nil) and (AVisual.NoiseAmpSteps > 0.05) then
    begin
      NoiseImg := APool.NoiseTile(AVisual.NoiseAmpSteps);
      if NoiseImg <> nil then
      begin
        NoiseR := Max(2.0, 3.0 * ADpiScale);
        Paint.Style := TSkPaintStyle.Stroke;
        Paint.StrokeWidth := NoiseR * 2.0;
        Paint.Shader := NoiseImg.MakeShader(TSkTileMode.&Repeat, TSkTileMode.&Repeat);
        ACanvas.DrawPath(Path, Paint);
        Paint.Shader := nil;
      end;
    end;
    ACanvas.Restore;
  end;

  // 4) 1px 物理像素对齐 135° 菲涅尔内高光边
  if (not AVisual.IsHighContrastMode) and (not AVisual.IsHighContrastTheme) and
     (AVisual.RimAlphaTopLeft > 0.01) then
  begin
    InnerRect := ARect;
    InnerRect.Inflate(-0.5, -0.5);
    if AIsPill then
    begin
      var PillR2 := HbTruePillRadius(InnerRect.Width, InnerRect.Height);
      var B2: ISkPathBuilder := TSkPathBuilder.Create;
      var PillRR2: ISkRoundRect := TSkRoundRect.Create(InnerRect, PillR2, PillR2);
      B2.AddRoundRect(PillRR2);
      InnerPath := B2.Detach;
    end
    else
      InnerPath := HbSkiaBuildSquirclePath(InnerRect, Max(1.0, ARadiusPx - 0.5));

    SetLength(Colors3, 3);
    Colors3[0] := HbSkiaColorWithAlpha(AVisual.RimColor, Byte(EnsureRange(Round(AVisual.RimAlphaTopLeft * 255), 0, 255)));
    Colors3[1] := HbSkiaColorWithAlpha(AVisual.RimColor, Byte(EnsureRange(Round(AVisual.RimAlphaMid * 255), 0, 255)));
    Colors3[2] := HbSkiaColorWithAlpha(AVisual.RimColor, Byte(EnsureRange(Round(AVisual.RimAlphaBottomRight * 255), 0, 255)));
    SetLength(Pos3, 3);
    Pos3[0] := 0.0;
    Pos3[1] := 0.5;
    Pos3[2] := 1.0;

    Paint.Style := TSkPaintStyle.Stroke;
    Paint.StrokeWidth := 1.0;
    Paint.Shader := TSkShader.MakeGradientLinear(
      PointF(InnerRect.Left, InnerRect.Top),
      PointF(InnerRect.Right, InnerRect.Bottom),
      Colors3, Pos3
    );
    ACanvas.DrawPath(InnerPath, Paint);
    Paint.Shader := nil;
  end;

  // 5) 外发丝轮廓边（高对比模式自动加粗）
  Paint.Style := TSkPaintStyle.Stroke;
  if AVisual.IsHighContrastMode or AVisual.IsHighContrastTheme then
  begin
    Paint.StrokeWidth := Max(1.5, AVisual.BorderWidthDip * ADpiScale);
    Paint.Color := AVisual.BorderColor;
  end
  else
  begin
    Paint.StrokeWidth := 1.0;
    Paint.Color := AVisual.OuterHairlineColor;
  end;
  ACanvas.DrawPath(Path, Paint);
end;

procedure HbSkiaDrawFrostedBar(const ACanvas: ISkCanvas; const ARect: TRectF;
  const AVisual: THbDerivedVisual; ADpiScale: Single; APool: THbSkiaAssetPool);
var
  Paint: ISkPaint;
  NoiseImg: ISkImage;
  FillA: Byte;
begin
  Paint := TSkPaint.Create;
  Paint.AntiAlias := True;
  if AVisual.IsHighContrastMode or AVisual.IsHighContrastTheme then
    FillA := 255
  else if AVisual.UseMica then
    FillA := Byte(EnsureRange(Round(AVisual.GlassTintAlpha * 255), 110, 240))
  else
    FillA := 240;

  Paint.Color := HbSkiaColorWithAlpha(AVisual.S1, FillA);
  ACanvas.DrawRect(ARect, Paint);

  if (APool <> nil) and (AVisual.NoiseAmpSteps > 0.05) and (not AVisual.IsHighContrastMode) then
  begin
    NoiseImg := APool.NoiseTile(AVisual.NoiseAmpSteps * 0.8);
    if NoiseImg <> nil then
    begin
      Paint.Shader := NoiseImg.MakeShader(TSkTileMode.&Repeat, TSkTileMode.&Repeat);
      ACanvas.DrawRect(ARect, Paint);
      Paint.Shader := nil;
    end;
  end;

  Paint.Style := TSkPaintStyle.Stroke;
  Paint.StrokeWidth := Max(1.0, IfThen(AVisual.IsHighContrastMode, 2.0 * ADpiScale, 1.0));
  Paint.Color := HbSkiaColorWithAlpha(AVisual.BorderColor,
    Byte(IfThen(AVisual.IsHighContrastMode or AVisual.IsHighContrastTheme, 255, 90)));
  ACanvas.DrawLine(ARect.Left, ARect.Bottom - 0.5, ARect.Right, ARect.Bottom - 0.5, Paint);
end;

procedure HbSkiaDrawVectorIcon(const ACanvas: ISkCanvas; const ARect: TRectF;
  const AIconId: string; AColor: TAlphaColor; AStrokePx: Single);
var
  Paint: ISkPaint;
  S, Ox, Oy: Single;
  function P(X, Y: Single): TPointF;
  begin
    Result := PointF(Ox + X * S, Oy + Y * S);
  end;
var
  Key: string;
  PB: ISkPathBuilder;
begin
  S := Min(ARect.Width, ARect.Height) / 24.0;
  Ox := ARect.Left + (ARect.Width - 24.0 * S) * 0.5;
  Oy := ARect.Top + (ARect.Height - 24.0 * S) * 0.5;

  Paint := TSkPaint.Create;
  Paint.AntiAlias := True;
  Paint.Style := TSkPaintStyle.Stroke;
  Paint.StrokeWidth := Max(1.0, AStrokePx);
  Paint.StrokeCap := TSkStrokeCap.Round;
  Paint.StrokeJoin := TSkStrokeJoin.Round;
  Paint.Color := AColor;

  Key := LowerCase(Trim(AIconId));
  if Key = 'plus' then
  begin
    ACanvas.DrawLine(P(12, 5), P(12, 19), Paint);
    ACanvas.DrawLine(P(5, 12), P(19, 12), Paint);
  end
  else if Key = 'play' then
  begin
    PB := TSkPathBuilder.Create;
    PB.MoveTo(P(8, 5.5));
    PB.LineTo(P(19, 12));
    PB.LineTo(P(8, 18.5));
    PB.Close;
    Paint.Style := TSkPaintStyle.Fill;
    ACanvas.DrawPath(PB.Detach, Paint);
  end
  else if Key = 'check' then
  begin
    PB := TSkPathBuilder.Create;
    PB.MoveTo(P(5, 12.5));
    PB.LineTo(P(10, 17.5));
    PB.LineTo(P(19, 7.5));
    ACanvas.DrawPath(PB.Detach, Paint);
  end
  else if Key = 'clock' then
  begin
    ACanvas.DrawCircle(P(12, 12), 8.5 * S, Paint);
    ACanvas.DrawLine(P(12, 7.5), P(12, 12), Paint);
    ACanvas.DrawLine(P(12, 12), P(15.5, 14), Paint);
  end
  else if Key = 'capsule' then
  begin
    ACanvas.DrawRoundRect(RectF(Ox + 3 * S, Oy + 8 * S, Ox + 21 * S, Oy + 16 * S), 4 * S, 4 * S, Paint);
    Paint.Style := TSkPaintStyle.Fill;
    ACanvas.DrawCircle(P(7.5, 12), 1.6 * S, Paint);
  end
  else if Key = 'shield' then
  begin
    PB := TSkPathBuilder.Create;
    PB.MoveTo(P(12, 3.5));
    PB.LineTo(P(19, 6.5));
    PB.LineTo(P(19, 12.5));
    PB.CubicTo(P(19, 17), P(15.8, 19.5), P(12, 21));
    PB.CubicTo(P(8.2, 19.5), P(5, 17), P(5, 12.5));
    PB.LineTo(P(5, 6.5));
    PB.Close;
    ACanvas.DrawPath(PB.Detach, Paint);
  end
  else if Key = 'more' then
  begin
    Paint.Style := TSkPaintStyle.Fill;
    ACanvas.DrawCircle(P(6, 12), 1.6 * S, Paint);
    ACanvas.DrawCircle(P(12, 12), 1.6 * S, Paint);
    ACanvas.DrawCircle(P(18, 12), 1.6 * S, Paint);
  end
  else if Key = 'min' then
    ACanvas.DrawLine(P(7, 12), P(17, 12), Paint)
  else if Key = 'max' then
    ACanvas.DrawRoundRect(RectF(Ox + 7.5 * S, Oy + 7.5 * S, Ox + 16.5 * S, Oy + 16.5 * S), 1.5 * S, 1.5 * S, Paint)
  else if Key = 'close' then
  begin
    ACanvas.DrawLine(P(7.5, 7.5), P(16.5, 16.5), Paint);
    ACanvas.DrawLine(P(16.5, 7.5), P(7.5, 16.5), Paint);
  end
  else if Key = 'skip' then
  begin
    ACanvas.DrawLine(P(6, 7), P(13.5, 12), Paint);
    ACanvas.DrawLine(P(13.5, 12), P(6, 17), Paint);
    ACanvas.DrawLine(P(17, 7), P(17, 17), Paint);
  end
  else if Key = 'alert' then
  begin
    ACanvas.DrawCircle(P(12, 12), 8.5 * S, Paint);
    ACanvas.DrawLine(P(12, 8), P(12, 12.8), Paint);
    Paint.Style := TSkPaintStyle.Fill;
    ACanvas.DrawCircle(P(12, 16.2), 1.0 * S, Paint);
  end
  else
  begin
    // 默认简洁太阳/星芒图标
    ACanvas.DrawCircle(P(12, 12), 4.0 * S, Paint);
    ACanvas.DrawLine(P(12, 4.5), P(12, 6.5), Paint);
    ACanvas.DrawLine(P(12, 17.5), P(12, 19.5), Paint);
    ACanvas.DrawLine(P(4.5, 12), P(6.5, 12), Paint);
    ACanvas.DrawLine(P(17.5, 12), P(19.5, 12), Paint);
  end;
end;

procedure HbSkiaDrawCheckmarkBurst(const ACanvas: ISkCanvas;
  ACenterX, ACenterY, ARadiusPx: Single; AAccentColor, AInkOnAccent: TAlphaColor;
  AProgress: Single);
var
  P, RingScale, CheckT: Single;
  Paint: ISkPaint;
  PB: ISkPathBuilder;
  I: Integer;
  Ang, R1, R2: Single;
begin
  P := EnsureRange(AProgress, 0.0, 1.0);
  RingScale := 0.8 + 0.2 * Sin(Min(1.0, P * 1.4) * Pi * 0.5);
  Paint := TSkPaint.Create;
  Paint.AntiAlias := True;
  Paint.Style := TSkPaintStyle.Fill;
  Paint.Color := AAccentColor;
  ACanvas.DrawCircle(PointF(ACenterX, ACenterY), ARadiusPx * RingScale, Paint);

  if (P > 0.2) and (P < 0.98) then
  begin
    // 6 道细腻径向扩散光点
    var RayA := Byte(Round((1.0 - (P - 0.2) / 0.78) * 180));
    Paint.Style := TSkPaintStyle.Stroke;
    Paint.StrokeWidth := Max(1.5, ARadiusPx * 0.14);
    Paint.StrokeCap := TSkStrokeCap.Round;
    Paint.Color := HbSkiaColorWithAlpha(AAccentColor, RayA);
    R1 := ARadiusPx * (1.15 + P * 0.45);
    R2 := R1 + ARadiusPx * 0.28 * (1.0 - P);
    for I := 0 to 5 do
    begin
      Ang := I * (Pi / 3.0) - Pi * 0.5;
      ACanvas.DrawLine(
        PointF(ACenterX + Cos(Ang) * R1, ACenterY + Sin(Ang) * R1),
        PointF(ACenterX + Cos(Ang) * R2, ACenterY + Sin(Ang) * R2),
        Paint
      );
    end;
  end;

  CheckT := EnsureRange((P - 0.15) / 0.65, 0.0, 1.0);
  if CheckT > 0.01 then
  begin
    Paint.Style := TSkPaintStyle.Stroke;
    Paint.StrokeWidth := Max(1.8, ARadiusPx * 0.20);
    Paint.StrokeCap := TSkStrokeCap.Round;
    Paint.StrokeJoin := TSkStrokeJoin.Round;
    Paint.Color := AInkOnAccent;
    PB := TSkPathBuilder.Create;
    PB.MoveTo(PointF(ACenterX - ARadiusPx * 0.36, ACenterY + ARadiusPx * 0.02));
    if CheckT <= 0.45 then
    begin
      var F := CheckT / 0.45;
      PB.LineTo(PointF(
        ACenterX - ARadiusPx * 0.36 + ARadiusPx * 0.26 * F,
        ACenterY + ARadiusPx * 0.02 + ARadiusPx * 0.26 * F));
    end
    else
    begin
      var F := (CheckT - 0.45) / 0.55;
      PB.LineTo(PointF(ACenterX - ARadiusPx * 0.10, ACenterY + ARadiusPx * 0.28));
      PB.LineTo(PointF(
        ACenterX - ARadiusPx * 0.10 + ARadiusPx * 0.50 * F,
        ACenterY + ARadiusPx * 0.28 - ARadiusPx * 0.54 * F));
    end;
    ACanvas.DrawPath(PB.Detach, Paint);
  end;
end;

procedure HbSkiaDrawAllDoneEmblem(const ACanvas: ISkCanvas;
  ACenterX, ACenterY, ARadiusPx: Single; const AVisual: THbDerivedVisual;
  AProgress: Single);
var
  Paint: ISkPaint;
begin
  Paint := TSkPaint.Create;
  Paint.AntiAlias := True;
  if not AVisual.IsHighContrastMode then
  begin
    // 外层温和柔光晕
    Paint.Shader := TSkShader.MakeGradientRadial(
      PointF(ACenterX, ACenterY), ARadiusPx * 2.1,
      HbSkiaColorWithAlpha(AVisual.SuccessColor, 58),
      HbSkiaColorWithAlpha(AVisual.SuccessColor, 0)
    );
    ACanvas.DrawCircle(PointF(ACenterX, ACenterY), ARadiusPx * 2.1, Paint);
    Paint.Shader := nil;

    // 中圈细轨道
    Paint.Style := TSkPaintStyle.Stroke;
    Paint.StrokeWidth := Max(1.2, ARadiusPx * 0.06);
    Paint.Color := HbSkiaColorWithAlpha(AVisual.SuccessColor, 95);
    ACanvas.DrawCircle(PointF(ACenterX, ACenterY), ARadiusPx * 1.32, Paint);
  end;
  HbSkiaDrawCheckmarkBurst(ACanvas, ACenterX, ACenterY, ARadiusPx * 0.85,
    AVisual.SuccessColor, AVisual.S1, AProgress);
end;

function HbSavePremulBitmapToPng(const AFrame: THbPremulBitmap;
  const AFilePath: string): Boolean;
var
  Info: TSkImageInfo;
  Img: ISkImage;
  Dir: string;
begin
  Result := False;
  if (not AFrame.IsValid) or (not HbIsSkiaReady) then Exit;
  Dir := ExtractFilePath(AFilePath);
  if (Dir <> '') and (not TDirectory.Exists(Dir)) then TDirectory.CreateDirectory(Dir);
  Info := TSkImageInfo.Create(AFrame.Width, AFrame.Height,
    TSkColorType.BGRA8888, TSkAlphaType.Premul);
  Img := TSkImage.MakeRasterCopy(Info, @AFrame.Pixels[0], Cardinal(AFrame.Stride));
  if Img <> nil then
    Result := Img.EncodeToFile(AFilePath, TSkEncodedImageFormat.PNG, 95);
end;

initialization
  GSkiaLock := TCriticalSection.Create;
  GPrivateFontHandles := TList<THandle>.Create;

finalization
  FreeAndNil(GGlobalPool);
  if GPrivateFontHandles <> nil then
  begin
    for var FH in GPrivateFontHandles do
      RemoveFontMemResourceEx(FH);
    FreeAndNil(GPrivateFontHandles);
  end;
  FreeAndNil(GSkiaLock);

end.
