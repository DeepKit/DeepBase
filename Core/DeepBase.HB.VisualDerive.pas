{ ============================================================================
  DeepBase.HB.VisualDerive - v3.1 OKLCH Parametric Visual Token Derivation

  Gate 0:
  1. 复用检查：现有最近邻是 Core/DeepBase.HB.Theme.Types.pas:THbTokens 及
     Core/DeepBase.HB.Core.pas:CalculateContrastRatio/RelativeLuminance。
  2. 不复用理由：现有结构仅存基础色值且 JSON 中 elevation1..3 为阴影透明度，
     缺少 OKLCH 感知四层抬升、Mica 染色、对比度自动保护、胶囊配色与内容指纹。
  3. 落位：DeepBase/Core/DeepBase.HB.VisualDerive.pas（已登记入 DeepBaseCore.dpk）。
  ============================================================================ }

unit DeepBase.HB.VisualDerive;

{$WARN IMPLICIT_STRING_CAST OFF}
{$WARN UNSAFE_CAST OFF}

interface

uses
  System.SysUtils,
  System.UITypes,
  System.Math,
  DeepBase.HB.Theme.Types;

type
  THbOklch = record
    L: Double; // 0..1
    C: Double; // >= 0
    H: Double; // radians [0, 2*Pi)
  end;

  THbSystemVisualFlags = record
    Win11MicaSupported: Boolean;
    TransparencyEnabled: Boolean;
    IsHighContrast: Boolean;
    ReduceMotion: Boolean;
    PowerSaver: Boolean;
    HcWindowColor: TAlphaColor;
    HcWindowTextColor: TAlphaColor;
    HcGrayTextColor: TAlphaColor;
    HcHighlightColor: TAlphaColor;
    HcHighlightTextColor: TAlphaColor;
    HcBtnFaceColor: TAlphaColor;
    HcBtnTextColor: TAlphaColor;
    class function DefaultStandard(AWin11Mica: Boolean = True;
      ATransparency: Boolean = True): THbSystemVisualFlags; static;
    class function DefaultHighContrast: THbSystemVisualFlags; static;
  end;

  THbDerivedVisual = record
    ThemeId: string;
    IsDark: Boolean;
    IsHighContrastMode: Boolean;
    IsHighContrastTheme: Boolean;
    UseMica: Boolean;
    UseBlurGlass: Boolean;
    ImmersiveDarkMode: Boolean;

    // 窗口底色 / Mica 染色 / 退路竖向渐变
    MicaTintColor: TAlphaColor;
    MicaTintAlpha: Single;
    GradTopColor: TAlphaColor;
    GradBottomColor: TAlphaColor;

    // 四层表面（深色严格 Y(S0) < Y(S1) < Y(S2) < Y(S3)）
    S0: TAlphaColor;
    S1: TAlphaColor;
    S2: TAlphaColor;
    S3: TAlphaColor;

    // 语义文字、描边与按钮对
    Ink: TAlphaColor;
    InkMuted: TAlphaColor;
    BorderColor: TAlphaColor;
    BorderWidthDip: Single;
    PrimaryAccent: TAlphaColor;
    PrimaryFill: TAlphaColor;
    OnPrimaryInk: TAlphaColor;
    PrimaryHoverFill: TAlphaColor;
    PrimaryPressedFill: TAlphaColor;
    SuccessColor: TAlphaColor;
    WarningColor: TAlphaColor;
    DangerColor: TAlphaColor;

    // 材质：蓝噪声幅度（8位色阶）、定向高光、双层阴影
    NoiseAmpSteps: Single;
    RimColor: TAlphaColor;
    RimAlphaTopLeft: Single;
    RimAlphaMid: Single;
    RimAlphaBottomRight: Single;
    OuterHairlineColor: TAlphaColor;
    ShadowColor: TAlphaColor;
    ShadowAlpha1: Single;
    ShadowAlpha2: Single;
    ShadowAlpha3: Single;
    AmbientShadowAlpha: Single;
    GlassSaturation: Single;
    GlassTintAlpha: Single;

    // 密度联动指标（已对齐物理像素）
    DensityScale: Single;
    RowHeightDip: Single;
    PadXDip: Single;
    PadYDip: Single;
    RadiusIslandDip: Single;
    RadiusCardDip: Single;
    RadiusControlDip: Single;
    BodyFontDip: Single;
    CaptionFontDip: Single;
    HeroCountdownDip: Single;

    // 灵动小胶囊恒定深曜石派生
    CapsuleBodyColor: TAlphaColor;
    CapsuleOuterEdgeColor: TAlphaColor;
    CapsuleInk: TAlphaColor;
    CapsuleMutedAlpha: Single;
    CapsuleArcColor: TAlphaColor;
    CapsuleSuccessColor: TAlphaColor;
    CapsuleWarningColor: TAlphaColor;
    CapsuleDangerColor: TAlphaColor;

    // 64 位内容指纹（用于 A->B->A 缓存命中，不依赖单调递增的 TokenRevision）
    Fingerprint: UInt64;
  end;

function HbColorToOklch(AColor: TAlphaColor): THbOklch;
function HbOklchToColor(const AColor: THbOklch; AAlpha: Byte = 255): TAlphaColor;
function HbComputeThemeFingerprint(const AThemeId: string; const ATokens: THbTokens;
  ADensity: THbDensity; const ASysFlags: THbSystemVisualFlags; APPI: Integer): UInt64;
function HbDeriveVisual(const AThemeId: string; const ATokens: THbTokens;
  ADensity: THbDensity; const ASysFlags: THbSystemVisualFlags;
  APPI: Integer = 96): THbDerivedVisual;

implementation

function SrgbToLinear(V: Double): Double; inline;
begin
  if V <= 0.04045 then
    Result := V / 12.92
  else
    Result := Power((V + 0.055) / 1.055, 2.4);
end;

function LinearToSrgb(V: Double): Double; inline;
begin
  if V <= 0.0 then
    Exit(0.0);
  if V >= 1.0 then
    Exit(1.0);
  if V <= 0.0031308 then
    Result := 12.92 * V
  else
    Result := 1.055 * Power(V, 1.0 / 2.4) - 0.055;
end;

function Clamp01(V: Double): Double; inline;
begin
  if IsNan(V) then
    Exit(0.0);
  if V < 0.0 then
    Exit(0.0);
  if V > 1.0 then
    Exit(1.0);
  Result := V;
end;

function CubeRoot(V: Double): Double; inline;
begin
  if V > 0.0 then
    Result := Power(V, 1.0 / 3.0)
  else if V < 0.0 then
    Result := -Power(-V, 1.0 / 3.0)
  else
    Result := 0.0;
end;

function HbColorToOklch(AColor: TAlphaColor): THbOklch;
var
  R, G, B, L_, M_, S_, LC, MC, SC, LabA, LabB: Double;
begin
  R := SrgbToLinear(TAlphaColorRec(AColor).R / 255.0);
  G := SrgbToLinear(TAlphaColorRec(AColor).G / 255.0);
  B := SrgbToLinear(TAlphaColorRec(AColor).B / 255.0);

  L_ := 0.4122214708 * R + 0.5363325363 * G + 0.0514459929 * B;
  M_ := 0.2119034982 * R + 0.6806995451 * G + 0.1073969566 * B;
  S_ := 0.0883024619 * R + 0.2817188376 * G + 0.6299787005 * B;

  LC := CubeRoot(L_);
  MC := CubeRoot(M_);
  SC := CubeRoot(S_);

  Result.L := Clamp01(0.2104542553 * LC + 0.7936177850 * MC - 0.0040720468 * SC);
  LabA := 1.9779984951 * LC - 2.4285922050 * MC + 0.4505937099 * SC;
  LabB := 0.0259040371 * LC + 0.7827717662 * MC - 0.8086757660 * SC;

  Result.C := Sqrt(LabA * LabA + LabB * LabB);
  if Result.C < 1.0E-6 then
  begin
    Result.C := 0.0;
    Result.H := 0.0;
  end
  else
  begin
    Result.H := ArcTan2(LabB, LabA);
    if Result.H < 0.0 then
      Result.H := Result.H + 2.0 * Pi;
  end;
end;

procedure OklchToLinearRgb(AL, AC, AH: Double; out OR_, OG_, OB_: Double);
var
  LabA, LabB, LC, MC, SC, L3, M3, S3: Double;
begin
  LabA := AC * Cos(AH);
  LabB := AC * Sin(AH);

  LC := AL + 0.3963377774 * LabA + 0.2158037573 * LabB;
  MC := AL - 0.1055613458 * LabA - 0.0638541728 * LabB;
  SC := AL - 0.0894841775 * LabA - 1.2914855480 * LabB;

  L3 := LC * LC * LC;
  M3 := MC * MC * MC;
  S3 := SC * SC * SC;

  OR_ := 4.0767416621 * L3 - 3.3077115913 * M3 + 0.2309699292 * S3;
  OG_ := -1.2684380046 * L3 + 2.6097574011 * M3 - 0.3413193965 * S3;
  OB_ := -0.0041960863 * L3 - 0.7034186147 * M3 + 1.7076147010 * S3;
end;

function InLinearGamut(R, G, B: Double): Boolean; inline;
begin
  Result := (R >= -1.0E-5) and (R <= 1.00001) and
            (G >= -1.0E-5) and (G <= 1.00001) and
            (B >= -1.0E-5) and (B <= 1.00001);
end;

function HbOklchToColor(const AColor: THbOklch; AAlpha: Byte): TAlphaColor;
var
  L, C, H, Lo, Hi, Mid, R, G, B: Double;
  I: Integer;
  Rec: TAlphaColorRec;
begin
  L := Clamp01(AColor.L);
  C := Max(0.0, AColor.C);
  H := AColor.H;

  if L <= 0.0005 then
  begin
    Rec.A := AAlpha; Rec.R := 0; Rec.G := 0; Rec.B := 0;
    Exit(Rec.Color);
  end;
  if L >= 0.9995 then
  begin
    Rec.A := AAlpha; Rec.R := 255; Rec.G := 255; Rec.B := 255;
    Exit(Rec.Color);
  end;

  OklchToLinearRgb(L, C, H, R, G, B);
  if not InLinearGamut(R, G, B) then
  begin
    Lo := 0.0;
    Hi := C;
    for I := 1 to 14 do
    begin
      Mid := (Lo + Hi) * 0.5;
      OklchToLinearRgb(L, Mid, H, R, G, B);
      if InLinearGamut(R, G, B) then
        Lo := Mid
      else
        Hi := Mid;
    end;
    OklchToLinearRgb(L, Lo, H, R, G, B);
  end;

  Rec.A := AAlpha;
  Rec.R := Byte(EnsureRange(Round(LinearToSrgb(Clamp01(R)) * 255.0), 0, 255));
  Rec.G := Byte(EnsureRange(Round(LinearToSrgb(Clamp01(G)) * 255.0), 0, 255));
  Rec.B := Byte(EnsureRange(Round(LinearToSrgb(Clamp01(B)) * 255.0), 0, 255));
  Result := Rec.Color;
end;

function MakeOpaque(AColor: TAlphaColor): TAlphaColor; inline;
var
  Rec: TAlphaColorRec;
begin
  Rec.Color := AColor;
  Rec.A := 255;
  Result := Rec.Color;
end;

function SnapDip(AValDip: Single; APPI: Integer): Single; inline;
var
  Scale: Single;
begin
  if APPI <= 0 then
    APPI := 96;
  Scale := APPI / 96.0;
  Result := Round(AValDip * Scale) / Scale;
end;

function MixColors(A, B: TAlphaColor; TB: Single): TAlphaColor;
var
  RA, RB, OutR: TAlphaColorRec;
  T: Single;
begin
  T := EnsureRange(TB, 0.0, 1.0);
  RA.Color := A;
  RB.Color := B;
  OutR.A := 255;
  OutR.R := Byte(EnsureRange(Round(RA.R + (RB.R - RA.R) * T), 0, 255));
  OutR.G := Byte(EnsureRange(Round(RA.G + (RB.G - RA.G) * T), 0, 255));
  OutR.B := Byte(EnsureRange(Round(RA.B + (RB.B - RA.B) * T), 0, 255));
  Result := OutR.Color;
end;

function HueRotateToward(AHFrom, AHTo, AFrac: Double): Double;
var
  Diff: Double;
begin
  Diff := AHTo - AHFrom;
  while Diff > Pi do
    Diff := Diff - 2.0 * Pi;
  while Diff < -Pi do
    Diff := Diff + 2.0 * Pi;
  Result := AHFrom + Diff * AFrac;
end;

function EnsureColorContrast(AColor, ABg: TAlphaColor; AMinCR: Double;
  APreferLighter: Boolean): TAlphaColor;
var
  Okl: THbOklch;
  Step: Double;
  I: Integer;
begin
  Result := MakeOpaque(AColor);
  if CalculateContrastRatio(Result, ABg) >= AMinCR then
    Exit;
  Okl := HbColorToOklch(Result);
  if APreferLighter then
    Step := 0.015
  else
    Step := -0.015;
  for I := 1 to 75 do
  begin
    Okl.L := Clamp01(Okl.L + Step);
    Result := HbOklchToColor(Okl, 255);
    if CalculateContrastRatio(Result, ABg) >= AMinCR then
      Exit;
    if (Okl.L <= 0.001) or (Okl.L >= 0.999) then
      Break;
  end;
end;

function EnsureColorContrastAgainstAll(AColor, ABg0, ABg1, ABg2, ABg3: TAlphaColor;
  AMinCR: Double; APreferLighter: Boolean): TAlphaColor;
var
  Okl: THbOklch;
  Step: Double;
  I: Integer;
  OkAll: Boolean;
begin
  Result := MakeOpaque(AColor);
  OkAll := (CalculateContrastRatio(Result, ABg0) >= AMinCR) and
           (CalculateContrastRatio(Result, ABg1) >= AMinCR) and
           (CalculateContrastRatio(Result, ABg2) >= AMinCR) and
           (CalculateContrastRatio(Result, ABg3) >= AMinCR);
  if OkAll then
    Exit;

  Okl := HbColorToOklch(Result);
  if APreferLighter then
    Step := 0.015
  else
    Step := -0.015;
  for I := 1 to 75 do
  begin
    Okl.L := Clamp01(Okl.L + Step);
    Result := HbOklchToColor(Okl, 255);
    if (CalculateContrastRatio(Result, ABg0) >= AMinCR) and
       (CalculateContrastRatio(Result, ABg1) >= AMinCR) and
       (CalculateContrastRatio(Result, ABg2) >= AMinCR) and
       (CalculateContrastRatio(Result, ABg3) >= AMinCR) then
      Exit;
    if (Okl.L <= 0.001) or (Okl.L >= 0.999) then
      Break;
  end;
  // 极端浅/深下退回纯白或纯黑，保证数学可达最高对比度
  if APreferLighter then
    Result := $FFFFFFFF
  else
    Result := $FF000000;
end;

procedure ResolveButtonPair(AFill, AAuthorInk: TAlphaColor; AMinCR: Double;
  APrimaryHue, APrimaryChroma: Double; out AOutFill, AOutInk: TAlphaColor);
var
  TintedDark, CandInk: TAlphaColor;
  CrAuthor, CrWhite, CrDark, BestCr: Double;
  FillOkl, DarkOkl: THbOklch;
  Dir: Double;
  I: Integer;
begin
  AOutFill := MakeOpaque(AFill);
  AAuthorInk := MakeOpaque(AAuthorInk);

  if CalculateContrastRatio(AAuthorInk, AOutFill) >= AMinCR then
  begin
    AOutInk := AAuthorInk;
    Exit;
  end;

  DarkOkl.L := 0.20;
  DarkOkl.C := Min(APrimaryChroma, 0.05);
  DarkOkl.H := APrimaryHue;
  TintedDark := HbOklchToColor(DarkOkl, 255);

  CrAuthor := CalculateContrastRatio(AAuthorInk, AOutFill);
  CrWhite := CalculateContrastRatio($FFFFFFFF, AOutFill);
  CrDark := CalculateContrastRatio(TintedDark, AOutFill);

  BestCr := CrAuthor;
  CandInk := AAuthorInk;
  if CrWhite > BestCr then
  begin
    BestCr := CrWhite;
    CandInk := $FFFFFFFF;
  end;
  if CrDark > BestCr then
  begin
    BestCr := CrDark;
    CandInk := TintedDark;
  end;

  AOutInk := CandInk;
  if BestCr >= AMinCR then
    Exit;

  // 仍不足：保持色相彩度，沿远离文字亮度的方向微调填充亮度直至达标
  FillOkl := HbColorToOklch(AOutFill);
  if RelativeLuminance(CandInk) > 0.5 then
    Dir := -0.01
  else
    Dir := 0.01;
  for I := 1 to 80 do
  begin
    FillOkl.L := Clamp01(FillOkl.L + Dir);
    AOutFill := HbOklchToColor(FillOkl, 255);
    if CalculateContrastRatio(AOutInk, AOutFill) >= AMinCR then
      Exit;
    if (FillOkl.L <= 0.001) or (FillOkl.L >= 0.999) then
      Break;
  end;
end;

function SafeShadowAlpha(ATokenColor: TAlphaColor; AFallback: Single): Single;
var
  A: Byte;
begin
  A := TAlphaColorRec(ATokenColor).A;
  if (A > 0) and (A < 255) then
    Result := EnsureRange(A / 255.0, 0.04, 0.72)
  else
    Result := AFallback;
end;

{ THbSystemVisualFlags }

class function THbSystemVisualFlags.DefaultStandard(AWin11Mica,
  ATransparency: Boolean): THbSystemVisualFlags;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.Win11MicaSupported := AWin11Mica;
  Result.TransparencyEnabled := ATransparency;
  Result.IsHighContrast := False;
  Result.ReduceMotion := False;
  Result.PowerSaver := False;
  Result.HcWindowColor := $FF000000;
  Result.HcWindowTextColor := $FFFFFFFF;
  Result.HcGrayTextColor := $FFA8FFA8;
  Result.HcHighlightColor := $FF1AEBFF;
  Result.HcHighlightTextColor := $FF000000;
  Result.HcBtnFaceColor := $FF000000;
  Result.HcBtnTextColor := $FFFFFFFF;
end;

class function THbSystemVisualFlags.DefaultHighContrast: THbSystemVisualFlags;
begin
  Result := DefaultStandard(False, False);
  Result.IsHighContrast := True;
end;

{ FNV-1a 64-bit Fingerprint }

{$IFOPT Q+}{$DEFINE VD_RESTORE_Q}{$Q-}{$ENDIF}
{$IFOPT R+}{$DEFINE VD_RESTORE_R}{$R-}{$ENDIF}
procedure FnvByte(var H: UInt64; B: Byte); inline;
begin
  H := (H xor UInt64(B)) * UInt64($00000100000001B3);
end;

procedure FnvU32(var H: UInt64; V: Cardinal); inline;
begin
  FnvByte(H, Byte(V and $FF));
  FnvByte(H, Byte((V shr 8) and $FF));
  FnvByte(H, Byte((V shr 16) and $FF));
  FnvByte(H, Byte((V shr 24) and $FF));
end;

procedure FnvSingle(var H: UInt64; V: Single); inline;
var
  Bits: Cardinal absolute V;
begin
  FnvU32(H, Bits);
end;

procedure FnvStr(var H: UInt64; const S: string);
var
  I: Integer;
begin
  FnvU32(H, Cardinal(Length(S)));
  for I := 1 to Length(S) do
    FnvU32(H, Ord(S[I]));
end;

function HbComputeThemeFingerprint(const AThemeId: string; const ATokens: THbTokens;
  ADensity: THbDensity; const ASysFlags: THbSystemVisualFlags; APPI: Integer): UInt64;
begin
  Result := UInt64($CBF29CE484222325);
  FnvStr(Result, LowerCase(Trim(AThemeId)));
  FnvU32(Result, Cardinal(Ord(ADensity)));
  FnvU32(Result, Cardinal(APPI));
  FnvByte(Result, Byte(Ord(ASysFlags.Win11MicaSupported)));
  FnvByte(Result, Byte(Ord(ASysFlags.TransparencyEnabled)));
  FnvByte(Result, Byte(Ord(ASysFlags.IsHighContrast)));
  FnvByte(Result, Byte(Ord(ASysFlags.PowerSaver)));
  FnvU32(Result, Cardinal(ATokens.Surface));
  FnvU32(Result, Cardinal(ATokens.SurfaceAlt));
  FnvU32(Result, Cardinal(ATokens.Sunken));
  FnvU32(Result, Cardinal(ATokens.Border));
  FnvU32(Result, Cardinal(ATokens.Ink));
  FnvU32(Result, Cardinal(ATokens.InkMuted));
  FnvU32(Result, Cardinal(ATokens.Primary));
  FnvU32(Result, Cardinal(ATokens.PrimaryHover));
  FnvU32(Result, Cardinal(ATokens.PrimaryPressed));
  FnvU32(Result, Cardinal(ATokens.OnPrimary));
  FnvU32(Result, Cardinal(ATokens.Success));
  FnvU32(Result, Cardinal(ATokens.Warning));
  FnvU32(Result, Cardinal(ATokens.Danger));
  FnvU32(Result, Cardinal(ATokens.Elevation1));
  FnvU32(Result, Cardinal(ATokens.Elevation2));
  FnvU32(Result, Cardinal(ATokens.Elevation3));
  FnvSingle(Result, ATokens.RadiusS);
  FnvSingle(Result, ATokens.RadiusM);
  FnvSingle(Result, ATokens.RadiusL);
  FnvSingle(Result, ATokens.BorderWidth);
  FnvSingle(Result, ATokens.RowHeightScale);
  if ASysFlags.IsHighContrast then
  begin
    FnvU32(Result, Cardinal(ASysFlags.HcWindowColor));
    FnvU32(Result, Cardinal(ASysFlags.HcWindowTextColor));
    FnvU32(Result, Cardinal(ASysFlags.HcHighlightColor));
    FnvU32(Result, Cardinal(ASysFlags.HcHighlightTextColor));
  end;
end;
{$IFDEF VD_RESTORE_R}{$R+}{$UNDEF VD_RESTORE_R}{$ENDIF}
{$IFDEF VD_RESTORE_Q}{$Q+}{$UNDEF VD_RESTORE_Q}{$ENDIF}

function HbDeriveVisual(const AThemeId: string; const ATokens: THbTokens;
  ADensity: THbDensity; const ASysFlags: THbSystemVisualFlags;
  APPI: Integer): THbDerivedVisual;
var
  Bed, S1OklBase: TAlphaColor;
  BedOkl, PriOkl, S1Okl, S0Okl, S2Okl, S3Okl, TintOkl, TopOkl, BotOkl: THbOklch;
  ShadOkl, CapBodyOkl: THbOklch;
  BaseH, Cmax, Delta, Yc, SScale, BaseRCard, BaseRIsland, BaseRCtrl: Double;
  MinTextCR, MinBtnCR, StepBump: Double;
  I: Integer;
begin
  FillChar(Result, SizeOf(Result), 0);
  if APPI <= 0 then
    APPI := 96;
  Result.ThemeId := AThemeId;
  Result.Fingerprint := HbComputeThemeFingerprint(AThemeId, ATokens, ADensity, ASysFlags, APPI);

  // 密度联动缩放（0.85x 紧凑模式只适度收紧行高与外框，绝不缩坏可读字号与点击热区）
  if ADensity = hdCompact then
    SScale := 0.85
  else
    SScale := 1.0;
  Result.DensityScale := SScale;
  Result.RowHeightDip := Max(28.0, SnapDip(52.0 * SScale, APPI));
  Result.PadYDip := Max(4.0, SnapDip(12.0 * SScale, APPI));
  Result.PadXDip := Max(8.0, SnapDip(16.0 * (1.0 + SScale) * 0.5, APPI));

  BaseRIsland := IfThen(ATokens.RadiusL > 4.0, Max(16.0, ATokens.RadiusL), 20.0);
  BaseRCard := IfThen(ATokens.RadiusM > 4.0, Max(12.0, ATokens.RadiusM), 14.0);
  BaseRCtrl := IfThen(ATokens.RadiusS > 2.0, Max(8.0, ATokens.RadiusS), 10.0);
  Result.RadiusIslandDip := SnapDip(BaseRIsland * (0.5 + 0.5 * SScale), APPI);
  Result.RadiusCardDip := SnapDip(BaseRCard * (0.5 + 0.5 * SScale), APPI);
  Result.RadiusControlDip := Max(4.0, SnapDip(BaseRCtrl * (0.5 + 0.5 * SScale), APPI));
  Result.BodyFontDip := Max(12.0, Round(14.0 * (1.0 - 0.4 * (1.0 - SScale))));
  Result.CaptionFontDip := Max(11.0, Round(12.0 * (1.0 - 0.4 * (1.0 - SScale))));
  Result.HeroCountdownDip := 40.0;

  // 1) 系统高对比度：100% 让位给操作系统配色，关透明/关噪声/关高光/关阴影
  if ASysFlags.IsHighContrast then
  begin
    Result.IsHighContrastMode := True;
    Result.IsHighContrastTheme := True;
    Result.IsDark := RelativeLuminance(ASysFlags.HcWindowColor) < 0.2;
    Result.ImmersiveDarkMode := Result.IsDark;
    Result.UseMica := False;
    Result.UseBlurGlass := False;
    Result.S0 := MakeOpaque(ASysFlags.HcWindowColor);
    Result.S1 := Result.S0;
    Result.S2 := MakeOpaque(ASysFlags.HcBtnFaceColor);
    Result.S3 := Result.S0;
    Result.MicaTintColor := Result.S0;
    Result.MicaTintAlpha := 1.0;
    Result.GradTopColor := Result.S0;
    Result.GradBottomColor := Result.S0;
    Result.Ink := MakeOpaque(ASysFlags.HcWindowTextColor);
    Result.InkMuted := MakeOpaque(ASysFlags.HcGrayTextColor);
    Result.BorderColor := MakeOpaque(ASysFlags.HcWindowTextColor);
    Result.BorderWidthDip := Max(2.0, ATokens.BorderWidth);
    Result.PrimaryAccent := MakeOpaque(ASysFlags.HcHighlightColor);
    Result.PrimaryFill := MakeOpaque(ASysFlags.HcHighlightColor);
    Result.OnPrimaryInk := MakeOpaque(ASysFlags.HcHighlightTextColor);
    Result.PrimaryHoverFill := Result.PrimaryFill;
    Result.PrimaryPressedFill := Result.PrimaryFill;
    Result.SuccessColor := Result.Ink;
    Result.WarningColor := Result.Ink;
    Result.DangerColor := Result.Ink;
    Result.NoiseAmpSteps := 0.0;
    Result.RimColor := Result.BorderColor;
    Result.RimAlphaTopLeft := 0.0;
    Result.RimAlphaMid := 0.0;
    Result.RimAlphaBottomRight := 0.0;
    Result.OuterHairlineColor := Result.BorderColor;
    Result.ShadowColor := $00000000;
    Result.ShadowAlpha1 := 0.0;
    Result.ShadowAlpha2 := 0.0;
    Result.ShadowAlpha3 := 0.0;
    Result.AmbientShadowAlpha := 0.0;
    Result.GlassSaturation := 1.0;
    Result.GlassTintAlpha := 1.0;

    Result.CapsuleBodyColor := Result.S0;
    Result.CapsuleOuterEdgeColor := Result.BorderColor;
    Result.CapsuleInk := Result.Ink;
    Result.CapsuleMutedAlpha := 1.0;
    Result.CapsuleArcColor := Result.PrimaryAccent;
    Result.CapsuleSuccessColor := Result.Ink;
    Result.CapsuleWarningColor := Result.Ink;
    Result.CapsuleDangerColor := Result.Ink;
    Exit;
  end;

  Result.IsHighContrastTheme := SameText(Trim(AThemeId), 'frost-contrast');
  MinTextCR := IfThen(Result.IsHighContrastTheme, 7.0, 4.5);
  MinBtnCR := IfThen(Result.IsHighContrastTheme, 7.0, 4.5);

  Result.IsDark := RelativeLuminance(ATokens.Surface) < 0.2;
  Result.ImmersiveDarkMode := Result.IsDark;
  Result.UseMica := ASysFlags.Win11MicaSupported and ASysFlags.TransparencyEnabled and
                    (not Result.IsHighContrastTheme) and (not ASysFlags.PowerSaver);
  Result.UseBlurGlass := (not Result.IsHighContrastTheme) and (not ASysFlags.PowerSaver) and
                         ASysFlags.TransparencyEnabled;

  // 2) 四层表面派生（深色严格 Y(S0) < Y(S1) < Y(S2) < Y(S3)；绕开 JSON elevation 阴影值）
  S1OklBase := MakeOpaque(ATokens.Surface);
  PriOkl := HbColorToOklch(MakeOpaque(ATokens.Primary));

  if Result.IsDark then
  begin
    Result.S1 := S1OklBase;
    S1Okl := HbColorToOklch(S1OklBase);
    BaseH := IfThen(S1Okl.C >= 0.01, S1Okl.H, PriOkl.H);

    // S0（窗口底）比卡片暗 0.04；若 Sunken 更暗且合理则取更暗者
    S0Okl.L := Max(0.03, S1Okl.L - 0.04);
    S0Okl.C := IfThen(S1Okl.C >= 0.01, S1Okl.C, 0.006);
    S0Okl.H := BaseH;
    Result.S0 := HbOklchToColor(S0Okl, 255);
    if (TAlphaColorRec(ATokens.Sunken).A > 0) and
       (RelativeLuminance(MakeOpaque(ATokens.Sunken)) < RelativeLuminance(Result.S0)) then
      Result.S0 := MakeOpaque(ATokens.Sunken);

    // S2 / S3 逐层 +0.04 / +0.08，彩度微降保持通透不发艳
    S2Okl.L := Min(0.38, S1Okl.L + 0.04);
    S2Okl.C := IfThen(S1Okl.C >= 0.01, S1Okl.C * 0.88, 0.006);
    S2Okl.H := BaseH;
    Result.S2 := HbOklchToColor(S2Okl, 255);

    S3Okl.L := Min(0.42, S1Okl.L + 0.08);
    S3Okl.C := IfThen(S1Okl.C >= 0.01, S1Okl.C * 0.77, 0.006);
    S3Okl.H := BaseH;
    Result.S3 := HbOklchToColor(S3Okl, 255);

    // 若极暗主题因舍入导致相邻层亮度未严格递增，按小步进抬升确保严格单调
    for I := 1 to 20 do
    begin
      StepBump := 0.012;
      if RelativeLuminance(Result.S1) <= RelativeLuminance(Result.S0) then
      begin
        S0Okl := HbColorToOklch(Result.S0);
        S0Okl.L := Max(0.0, S0Okl.L - StepBump);
        Result.S0 := HbOklchToColor(S0Okl, 255);
      end;
      if RelativeLuminance(Result.S2) <= RelativeLuminance(Result.S1) then
      begin
        S2Okl := HbColorToOklch(Result.S2);
        S2Okl.L := Min(0.40, S2Okl.L + StepBump);
        Result.S2 := HbOklchToColor(S2Okl, 255);
      end;
      if RelativeLuminance(Result.S3) <= RelativeLuminance(Result.S2) then
      begin
        S3Okl := HbColorToOklch(Result.S3);
        S3Okl.L := Min(0.44, S3Okl.L + StepBump);
        Result.S3 := HbOklchToColor(S3Okl, 255);
      end;
    end;
    Bed := Result.S0;
  end
  else
  begin
    Bed := MakeOpaque(ATokens.SurfaceAlt);
    Result.S0 := Bed;
    Result.S1 := S1OklBase;
    Result.S2 := S1OklBase;
    Result.S3 := S1OklBase;
  end;

  // 3) 窗口底染色（Mica 透底）与 Win10 退路渐变
  BedOkl := HbColorToOklch(Bed);
  if BedOkl.C >= 0.01 then
  begin
    BaseH := BedOkl.H;
    Cmax := IfThen(Result.IsDark, 0.045, 0.035);
    TintOkl.C := Min(BedOkl.C, Cmax);
  end
  else
  begin
    BaseH := PriOkl.H;
    TintOkl.C := Min(0.25 * PriOkl.C, 0.006);
  end;
  TintOkl.L := BedOkl.L;
  TintOkl.H := BaseH;
  Result.MicaTintColor := HbOklchToColor(TintOkl, 255);
  Result.MicaTintAlpha := IfThen(Result.IsHighContrastTheme, 1.0,
    IfThen(Result.IsDark, 0.80, 0.72));

  Delta := IfThen(Result.IsDark, 0.020, 0.012);
  TopOkl.L := Clamp01(BedOkl.L + Delta);
  TopOkl.C := BedOkl.C;
  TopOkl.H := BedOkl.H;
  BotOkl.L := Clamp01(BedOkl.L - Delta);
  BotOkl.C := BedOkl.C * 1.1;
  BotOkl.H := HueRotateToward(BedOkl.H, PriOkl.H, 0.10);
  Result.GradTopColor := HbOklchToColor(TopOkl, 255);
  Result.GradBottomColor := HbOklchToColor(BotOkl, 255);
  if Result.IsHighContrastTheme then
  begin
    Result.GradTopColor := Result.S0;
    Result.GradBottomColor := Result.S0;
  end;

  // 4) 文字、边框与主按钮对比度自动保护
  Result.Ink := EnsureColorContrastAgainstAll(ATokens.Ink, Result.S0, Result.S1,
    Result.S2, Result.S3, MinTextCR, Result.IsDark);
  Result.InkMuted := EnsureColorContrast(ATokens.InkMuted, Result.S1, 4.5, Result.IsDark);
  Result.BorderColor := MakeOpaque(ATokens.Border);
  Result.BorderWidthDip := Max(1.0, ATokens.BorderWidth);
  if Result.IsHighContrastTheme then
  begin
    Result.BorderColor := EnsureColorContrast(Result.BorderColor, Result.S1, 3.0, Result.IsDark);
    Result.BorderWidthDip := Max(1.5, Result.BorderWidthDip);
  end;

  Result.PrimaryAccent := MakeOpaque(ATokens.Primary);
  ResolveButtonPair(ATokens.Primary, ATokens.OnPrimary, MinBtnCR, PriOkl.H, PriOkl.C,
    Result.PrimaryFill, Result.OnPrimaryInk);
  ResolveButtonPair(ATokens.PrimaryHover, ATokens.OnPrimary, MinBtnCR, PriOkl.H, PriOkl.C,
    Result.PrimaryHoverFill, Result.OnPrimaryInk);
  // 重新以主填充稳妥确定 OnPrimaryInk，保证常态与悬停一致可读
  ResolveButtonPair(ATokens.Primary, ATokens.OnPrimary, MinBtnCR, PriOkl.H, PriOkl.C,
    Result.PrimaryFill, Result.OnPrimaryInk);
  Result.PrimaryPressedFill := EnsureColorContrast(ATokens.PrimaryPressed, Result.OnPrimaryInk,
    MinBtnCR, RelativeLuminance(Result.OnPrimaryInk) < 0.5);

  Result.SuccessColor := EnsureColorContrast(ATokens.Success, Result.S1, 3.0, Result.IsDark);
  Result.WarningColor := EnsureColorContrast(ATokens.Warning, Result.S1, 3.0, Result.IsDark);
  Result.DangerColor := EnsureColorContrast(ATokens.Danger, Result.S1, 3.0, Result.IsDark);

  // 5) 材质：蓝噪声、定向高光、双层阴影（frost-contrast 关噪声与高光）
  Yc := RelativeLuminance(Result.S1);
  if Result.IsHighContrastTheme then
  begin
    Result.NoiseAmpSteps := 0.0;
    Result.RimColor := Result.BorderColor;
    Result.RimAlphaTopLeft := 0.0;
    Result.RimAlphaMid := 0.0;
    Result.RimAlphaBottomRight := 0.0;
    Result.OuterHairlineColor := Result.BorderColor;
    Result.ShadowColor := $00000000;
    Result.ShadowAlpha1 := 0.0;
    Result.ShadowAlpha2 := 0.0;
    Result.ShadowAlpha3 := 0.0;
    Result.AmbientShadowAlpha := 0.0;
    Result.GlassSaturation := 1.0;
    Result.GlassTintAlpha := 1.0;
  end
  else
  begin
    Result.NoiseAmpSteps := EnsureRange(1.0 + Sqr(1.0 - Yc), 1.0, 2.0);
    Result.RimColor := MixColors($FFFFFFFF, Result.PrimaryAccent, 0.08);
    if Result.IsDark then
    begin
      Result.RimAlphaTopLeft := EnsureRange(0.06 + 0.30 * Yc, 0.06, 0.14);
      Result.RimAlphaMid := Result.RimAlphaTopLeft * 0.25;
      Result.RimAlphaBottomRight := Result.RimAlphaTopLeft * 0.50;
      Result.OuterHairlineColor := $80000000;
      Result.ShadowAlpha1 := SafeShadowAlpha(ATokens.Elevation1, 0.40);
      Result.ShadowAlpha2 := SafeShadowAlpha(ATokens.Elevation2, 0.50);
      Result.ShadowAlpha3 := SafeShadowAlpha(ATokens.Elevation3, 0.60);
      Result.AmbientShadowAlpha := 0.0;
      Result.GlassSaturation := 1.25;
      Result.GlassTintAlpha := 0.60;
    end
    else
    begin
      Result.RimAlphaTopLeft := EnsureRange(2.0 * (1.0 - Yc), 0.18, 0.85);
      Result.RimAlphaMid := Result.RimAlphaTopLeft * 0.20;
      Result.RimAlphaBottomRight := Result.RimAlphaTopLeft * 0.42;
      Result.OuterHairlineColor := $0F000000;
      Result.ShadowAlpha1 := 0.08;
      Result.ShadowAlpha2 := 0.12;
      Result.ShadowAlpha3 := 0.16;
      Result.AmbientShadowAlpha := 0.06;
      Result.GlassSaturation := 1.25;
      Result.GlassTintAlpha := 0.55;
    end;
    ShadOkl.L := 0.18;
    ShadOkl.C := BedOkl.C * 0.5;
    ShadOkl.H := BedOkl.H;
    Result.ShadowColor := HbOklchToColor(ShadOkl, 255);
  end;

  // 6) 灵动小胶囊：恒定微色相深曜石底 + 主题强调色弧光（CR >= 3.0）
  CapBodyOkl.L := 0.145;
  CapBodyOkl.C := Min(0.08 * PriOkl.C, 0.012);
  CapBodyOkl.H := PriOkl.H;
  Result.CapsuleBodyColor := HbOklchToColor(CapBodyOkl, 255);
  Result.CapsuleOuterEdgeColor := $14FFFFFF;
  Result.CapsuleInk := EnsureColorContrast($FFF5F5F7, Result.CapsuleBodyColor, 7.0, True);
  Result.CapsuleMutedAlpha := 0.70;
  if PriOkl.C < 0.03 then
  begin
    // 石墨等中性色主题：银白色高雅弧光
    Result.CapsuleArcColor := HbOklchToColor(
      HbColorToOklch($FFDCE2EC), 255);
  end
  else
    Result.CapsuleArcColor := EnsureColorContrast(ATokens.Primary, Result.CapsuleBodyColor, 3.0, True);
  Result.CapsuleSuccessColor := EnsureColorContrast(ATokens.Success, Result.CapsuleBodyColor, 3.0, True);
  Result.CapsuleWarningColor := EnsureColorContrast(ATokens.Warning, Result.CapsuleBodyColor, 3.0, True);
  Result.CapsuleDangerColor := EnsureColorContrast(ATokens.Danger, Result.CapsuleBodyColor, 3.0, True);
end;

end.
