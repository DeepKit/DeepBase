{ ============================================================================
  DeepBase.Desktop.Screen.Click.RegionLocator
  ---------------------------------------------------------------------------
  Description : Patch (template) matching over a captured screen snapshot:
                tells the click layer WHERE a small image occurs, in screen
                coordinates.

  像素层一律复用 DeepBase.Desktop.Perception.ColorMatch：TPixelBuffer 承载快照
  与模板，逐像素容差判定走 TColorMatcher.CheckColorAt，屏幕坐标换算走
  TPixelBuffer.OriginX/OriginY。本单元只新增"块匹配"这一层，不重复实现截屏、
  颜色距离与坐标映射——同一口径的第二套实现会把容差语义拆成两处。

  命中判据：模板内 CheckColorAt 通过的像素占比 >= MinConfidence。

  DPI 不在此处查询：逐监视器 DPI 的真相源是 DPIMapper（VCL TMonitor.PixelsPerInch），
  本单元原先的 GetCurrentScreenDPI/LastSearchTimeMs 无调用方且另立第二套 DPI 口径，已删。

  原头注释宣称的 multi-scale pyramid / sub-pixel cross-correlation refinement
  从未有实现（只有 0.5 占位评分），也没有调用方设置相应旋钮，故连同 MaxScale/
  ScaleStep/FastMode 一起从契约移除，而不是继续挂着假实现。
  ========================================================================== }

unit DeepBase.Desktop.Screen.Click.RegionLocator;

interface

uses
  System.SysUtils,
  System.Types,
  System.Classes,
  System.Math,
  Winapi.Windows,
  DeepBase.Desktop.Perception.ColorMatch;

type
  TMatchResult = record
    Found: Boolean;
    Position: TPoint;   // 匹配块左上角，屏幕坐标；仅 Found=True 时有意义
    Confidence: Double; // 命中像素占比 0..1；未命中恒为 0
    Rect: TRect;        // 匹配块，屏幕坐标
    class function NotFound: TMatchResult; static;
  end;

  TRegionLocatorOptions = record
    MinConfidence: Double; // 默认 0.7
    Tolerance: Integer;    // 三通道绝对差之和上限（0..765），与 TColorPointSpec.Tol 同口径；默认 30
    UseROI: Boolean;
    ROIBounds: TRect;      // 屏幕坐标；UseROI=True 时只在该矩形内搜索
  end;

  // 无状态块匹配：只吃像素缓冲，不触屏幕，可离线单测。
  // Sobel-edge ZNCC outcome: strong-negative / flat / Top-2 ambiguity must be
// distinguishable (an ambiguous hit is the most dangerous mis-click source).
TEdgeZnccOutcome = (ezOk, ezNotFound, ezFlat, ezAmbiguous);

TEdgeZnccResult = record
  Outcome: TEdgeZnccOutcome;
  X: Integer; // snapshot coords (template top-left)
  Y: Integer;
  Score: Double;
  SecondScore: Double;
end;

TTemplateMatcher = class
  public
    // 模板左上角对齐快照屏幕坐标 (AScreenX,AScreenY) 时的命中像素占比。
    // AMaxMismatch = 允许的失配像素数上限；一旦超出立即返回 -1（提前剪枝：
    // 超预算等价于占比必然低于阈值，调用方据此跳过而不必看完整模板）。
    // 传模板面积即得精确占比。模板越出快照的部分按失配计。
    class function ScoreAt(const ASnapshot, ATemplate: TPixelBuffer;
      AScreenX, AScreenY, ATolerance, AMaxMismatch: Integer): Double; static;

    // 在 AROI（屏幕坐标）内按扫描序返回至多 AMaxCount 个命中。
    // 任意两个返回的命中矩形互不相交（以模板宽高抑制邻域）。
    // 无命中返回空数组——本函数不报告"最接近但未达标"的位置。
    class function FindMatches(const ASnapshot, ATemplate: TPixelBuffer;
      const AROI: TRect; ATolerance: Integer; AMinConfidence: Double;
      AMaxCount: Integer): TArray<TMatchResult>; static;
    class function ComputeEdgeMap(const ABuf: TPixelBuffer): TArray<Double>; static;
    { D6（WO-20261216-DA-003-A1 §D6）：二维有符号 Sobel 向量图，交错布局
      [Gx0,Gy0,Gx1,Gy1,...]，长度 2*W*H。供双通道 ZNCC 使用，根除
      Gx+Gy 在 -45° 对角边上的抵消盲区。 }
    class function ComputeEdgeVectorMap(const ABuf: TPixelBuffer): TArray<Double>; static;
    class function ComputeSignedZncc(const AA, AB: TArray<Double>): Double; static;
    class function FindEdgeZncc(const ASnapshotEdge: TArray<Double>; ASnapW, ASnapH: Integer;
      const ATemplateEdge: TArray<Double>; ATemplateW, ATemplateH: Integer;
      const AROI: TRect; out AResult: TEdgeZnccResult): Boolean; overload; static;
    class function FindEdgeZncc(const ASnapshot: TPixelBuffer;
      const ATemplate: TPixelBuffer; const AROI: TRect;
      out AResult: TEdgeZnccResult): Boolean; overload; static;
  end;

  IScreenRegionLocator = interface
    ['{9C4E7A31-2F5B-4D8A-9E6C-70B1A5D3F842}']

    // 快照为空时自动抓取主屏；抓取失败一律抛出异常，不静默返回"没找到"。
    function FindTemplate(const ATemplate: TPixelBuffer): TMatchResult;
    function FindTemplateInROI(const ATemplate: TPixelBuffer;
      const AROI: TRect): TMatchResult;
    function FindAllTemplates(const ATemplate: TPixelBuffer;
      AMaxCount: Integer): TArray<TMatchResult>;

    procedure SetOptions(const AOptions: TRegionLocatorOptions);
    function GetOptions: TRegionLocatorOptions;

    // 重新抓取主屏并替换上一帧。
    procedure CaptureScreen;
  end;

  TScreenRegionLocator = class(TInterfacedObject, IScreenRegionLocator)
  private
    FSnapshot: TPixelBuffer; // 本实例持有，Destroy 里 Release
    FOptions: TRegionLocatorOptions;
    procedure EnsureSnapshot;
    function SearchRect: TRect;
    function Scan(const ATemplate: TPixelBuffer; const AROI: TRect;
      AMaxCount: Integer): TArray<TMatchResult>;
  public
    constructor Create;
    destructor Destroy; override;

    function FindTemplate(const ATemplate: TPixelBuffer): TMatchResult;
    function FindTemplateInROI(const ATemplate: TPixelBuffer;
      const AROI: TRect): TMatchResult;
    function FindAllTemplates(const ATemplate: TPixelBuffer;
      AMaxCount: Integer): TArray<TMatchResult>;
    procedure SetOptions(const AOptions: TRegionLocatorOptions);
    function GetOptions: TRegionLocatorOptions;
    procedure CaptureScreen;
  end;

procedure InitializeScreenRegionLocator;
function CurrentScreenRegionLocator: IScreenRegionLocator;

implementation

var
  GScreenLocator: IScreenRegionLocator = nil;

{ TMatchResult }

class function TMatchResult.NotFound: TMatchResult;
begin
  Result.Found := False;
  Result.Confidence := 0;
  Result.Position := Point(-1, -1);
  // 记录方法内裸写 Rect 会解析成本记录的 Rect 字段（E2124），取矩形构造函数须限定
  Result.Rect := System.Types.Rect(-1, -1, -1, -1);
end;

{ TTemplateMatcher }

class function TTemplateMatcher.ScoreAt(const ASnapshot, ATemplate: TPixelBuffer;
  AScreenX, AScreenY, ATolerance, AMaxMismatch: Integer): Double;
var
  LocalX, LocalY, TX, TY, Area, Hits, Misses: Integer;
begin
  Area := ATemplate.Width * ATemplate.Height;
  if Area <= 0 then
    Exit(-1);

  Hits := 0;
  Misses := 0;
  for TY := 0 to ATemplate.Height - 1 do
  begin
    LocalY := AScreenY + TY - ASnapshot.OriginY;
    for TX := 0 to ATemplate.Width - 1 do
    begin
      LocalX := AScreenX + TX - ASnapshot.OriginX;
      if TColorMatcher.CheckColorAt(ASnapshot, LocalX, LocalY,
        ATemplate.PixelAt(TX, TY), ATolerance) then
        Inc(Hits)
      else
      begin
        Inc(Misses);
        if Misses > AMaxMismatch then
          Exit(-1);
      end;
    end;
  end;
  Result := Hits / Area;
end;

class function TTemplateMatcher.FindMatches(const ASnapshot, ATemplate: TPixelBuffer;
  const AROI: TRect; ATolerance: Integer; AMinConfidence: Double;
  AMaxCount: Integer): TArray<TMatchResult>;
var
  LeftEdge, TopEdge, RightEdge, BottomEdge: Integer;
  TemplateW, TemplateH, ScanW, ScanH, Area, MaxMismatch: Integer;
  ScreenX, ScreenY, MarkX, MarkY, Index: Integer;
  Suppressed: TBytes;
  Score: Double;
begin
  SetLength(Result, 0);
  TemplateW := ATemplate.Width;
  TemplateH := ATemplate.Height;
  if (AMaxCount < 1) or (TemplateW <= 0) or (TemplateH <= 0) or
    not ASnapshot.IsValid then
    Exit;

  // 搜索面 = AROI ∩ 快照，且模板必须完整放得下
  LeftEdge := Max(AROI.Left, ASnapshot.OriginX);
  TopEdge := Max(AROI.Top, ASnapshot.OriginY);
  RightEdge := Min(AROI.Right, ASnapshot.OriginX + ASnapshot.Width);
  BottomEdge := Min(AROI.Bottom, ASnapshot.OriginY + ASnapshot.Height);
  if (RightEdge - LeftEdge < TemplateW) or (BottomEdge - TopEdge < TemplateH) then
    Exit;

  ScanW := RightEdge - LeftEdge;
  ScanH := BottomEdge - TopEdge;
  Area := TemplateW * TemplateH;
  // 占比阈值的等价失配预算（+1e-6 抵消浮点误差，宁严勿松）
  MaxMismatch := Trunc((1.0 - AMinConfidence) * Area + 1e-6);
  SetLength(Suppressed, ScanW * ScanH);

  for ScreenY := TopEdge to BottomEdge - TemplateH do
    for ScreenX := LeftEdge to RightEdge - TemplateW do
    begin
      Index := (ScreenY - TopEdge) * ScanW + (ScreenX - LeftEdge);
      if Suppressed[Index] <> 0 then
        Continue;

      Score := ScoreAt(ASnapshot, ATemplate, ScreenX, ScreenY, ATolerance, MaxMismatch);
      if Score < 0 then
        Continue;

      SetLength(Result, Length(Result) + 1);
      Result[High(Result)].Found := True;
      Result[High(Result)].Confidence := Score;
      Result[High(Result)].Position := Point(ScreenX, ScreenY);
      Result[High(Result)].Rect := Rect(ScreenX, ScreenY,
        ScreenX + TemplateW, ScreenY + TemplateH);
      if Length(Result) >= AMaxCount then
        Exit;

      // 邻域抑制：两个命中矩形不得共享任何像素
      for MarkY := Max(TopEdge, ScreenY - (TemplateH - 1))
        to Min(BottomEdge - TemplateH, ScreenY + (TemplateH - 1)) do
        for MarkX := Max(LeftEdge, ScreenX - (TemplateW - 1))
          to Min(RightEdge - TemplateW, ScreenX + (TemplateW - 1)) do
          Suppressed[(MarkY - TopEdge) * ScanW + (MarkX - LeftEdge)] := 1;
    end;
end;

{ TScreenRegionLocator }

constructor TScreenRegionLocator.Create;
begin
  inherited Create;
  FSnapshot.Bitmap := nil;
  FSnapshot.OriginX := 0;
  FSnapshot.OriginY := 0;
  FOptions.MinConfidence := 0.7;
  FOptions.Tolerance := 30;
  FOptions.UseROI := False;
  FOptions.ROIBounds := Rect(0, 0, 0, 0);
end;

destructor TScreenRegionLocator.Destroy;
begin
  FSnapshot.Release;
  inherited Destroy;
end;

function TScreenRegionLocator.SearchRect: TRect;
begin
  if FOptions.UseROI then
    Result := FOptions.ROIBounds
  else
    Result := Rect(FSnapshot.OriginX, FSnapshot.OriginY,
      FSnapshot.OriginX + FSnapshot.Width, FSnapshot.OriginY + FSnapshot.Height);
end;

procedure TScreenRegionLocator.CaptureScreen;
var
  NewBuffer: TPixelBuffer;
begin
  NewBuffer := TColorMatcher.CaptureRegion(
    Rect(0, 0, GetSystemMetrics(SM_CXSCREEN), GetSystemMetrics(SM_CYSCREEN)));
  if not NewBuffer.IsValid then
  begin
    // CaptureRegion 抓不到桌面时返回空缓冲而非抛异常；升格为显式失败，
    // 否则调用方会把"抓不到"误读成"屏幕上没有"。
    NewBuffer.Release;
    raise EInvalidOperation.Create('RegionLocator: 主屏快照抓取失败（无可用桌面会话？）');
  end;
  FSnapshot.Release;
  FSnapshot := NewBuffer;
end;

procedure TScreenRegionLocator.EnsureSnapshot;
begin
  if not FSnapshot.IsValid then
    CaptureScreen;
end;

function TScreenRegionLocator.Scan(const ATemplate: TPixelBuffer;
  const AROI: TRect; AMaxCount: Integer): TArray<TMatchResult>;
begin
  EnsureSnapshot;
  Result := TTemplateMatcher.FindMatches(FSnapshot, ATemplate, AROI,
    FOptions.Tolerance, FOptions.MinConfidence, AMaxCount);
end;

function TScreenRegionLocator.FindTemplate(const ATemplate: TPixelBuffer): TMatchResult;
var
  Hits: TArray<TMatchResult>;
begin
  Hits := Scan(ATemplate, SearchRect, 1);
  if Length(Hits) > 0 then
    Exit(Hits[0]);
  Exit(TMatchResult.NotFound);
end;

function TScreenRegionLocator.FindTemplateInROI(const ATemplate: TPixelBuffer;
  const AROI: TRect): TMatchResult;
var
  Hits: TArray<TMatchResult>;
begin
  Hits := Scan(ATemplate, AROI, 1);
  if Length(Hits) > 0 then
    Exit(Hits[0]);
  Exit(TMatchResult.NotFound);
end;

function TScreenRegionLocator.FindAllTemplates(const ATemplate: TPixelBuffer;
  AMaxCount: Integer): TArray<TMatchResult>;
begin
  Result := Scan(ATemplate, SearchRect, AMaxCount);
end;

procedure TScreenRegionLocator.SetOptions(const AOptions: TRegionLocatorOptions);
begin
  FOptions := AOptions;
end;

function TScreenRegionLocator.GetOptions: TRegionLocatorOptions;
begin
  Result := FOptions;
end;

procedure InitializeScreenRegionLocator;
begin
  if GScreenLocator = nil then
    GScreenLocator := TScreenRegionLocator.Create;
end;

function CurrentScreenRegionLocator: IScreenRegionLocator;
begin
  InitializeScreenRegionLocator;
  Result := GScreenLocator;
end;


function SobelVectorMap(const ABuf: TPixelBuffer): TArray<Double>; forward;

class function TTemplateMatcher.ComputeEdgeMap(const ABuf: TPixelBuffer): TArray<Double>;
var
  LW, LH, LX, LY: Integer;
  LGx, LGy, LGxGy, LGmag: Double;

  function GrayAt(AX, AY: Integer): Double;
  var
    LC: TColor32;
  begin
    LC := ABuf.PixelAt(AX, AY);
    Result := 0.299 * Double((LC shr 16) and $FF) + 0.587 * Double((LC shr 8) and $FF)
      + 0.114 * Double(LC and $FF);
  end;
begin
  Result := nil;
  if not ABuf.IsValid then Exit;
  LW := ABuf.Width;
  LH := ABuf.Height;
  SetLength(Result, LW * LH);
  { 真 3x3 Sobel 卷积（边缘钳制）：Gx=[-1 0 1;-2 0 2;-1 0 1]，Gy=Gx^T。 }
  for LY := 0 to LH - 1 do
    for LX := 0 to LW - 1 do
    begin
      LGx := -GrayAt(System.Math.Max(0, LX - 1), System.Math.Max(0, LY - 1))
        - 2 * GrayAt(System.Math.Max(0, LX - 1), LY)
        - GrayAt(System.Math.Max(0, LX - 1), System.Math.Min(LH - 1, LY + 1))
        + GrayAt(System.Math.Min(LW - 1, LX + 1), System.Math.Max(0, LY - 1))
        + 2 * GrayAt(System.Math.Min(LW - 1, LX + 1), LY)
        + GrayAt(System.Math.Min(LW - 1, LX + 1), System.Math.Min(LH - 1, LY + 1));
      LGy := -GrayAt(System.Math.Max(0, LX - 1), System.Math.Max(0, LY - 1))
        - 2 * GrayAt(LX, System.Math.Max(0, LY - 1))
        - GrayAt(System.Math.Min(LW - 1, LX + 1), System.Math.Max(0, LY - 1))
        + GrayAt(System.Math.Max(0, LX - 1), System.Math.Min(LH - 1, LY + 1))
        + 2 * GrayAt(LX, System.Math.Min(LH - 1, LY + 1))
        + GrayAt(System.Math.Min(LW - 1, LX + 1), System.Math.Min(LH - 1, LY + 1));
      { 有符号边: 幅值 sqrt(Gx²+Gy²) × 极性符号。原 Gx+Gy 在 -45° 对角边
        (Gx=-Gy) 上恒为 0 形成盲区 (D6)；极性由主投影给出 (Gx+Gy, 退化时
        Gx-Gy)，反色时 Gx/Gy 同时变号 → 极性翻转 → ZNCC 负相关被拒。 }
      LGxGy := LGx + LGy;
      if Abs(LGxGy) < 1e-9 then
        LGxGy := LGx - LGy;
      LGmag := Sqrt(LGx * LGx + LGy * LGy);
      if LGxGy < 0 then
        LGmag := -LGmag;
      Result[LY * LW + LX] := LGmag;
    end;
end;

class function TTemplateMatcher.ComputeEdgeVectorMap(const ABuf: TPixelBuffer): TArray<Double>;
begin
  Result := SobelVectorMap(ABuf);
end;

class function TTemplateMatcher.ComputeSignedZncc(const AA, AB: TArray<Double>): Double;
var
  LN, I: Integer;
  LMeanA, LMeanB, LNum, LDenA, LDenB: Double;
begin
  Result := 0;
  LN := Length(AA);
  if (LN <> Length(AB)) or (LN = 0) then Exit;
  LMeanA := 0;
  LMeanB := 0;
  for I := 0 to LN - 1 do
  begin
    LMeanA := LMeanA + AA[I];
    LMeanB := LMeanB + AB[I];
  end;
  LMeanA := LMeanA / LN;
  LMeanB := LMeanB / LN;
  LNum := 0;
  LDenA := 0;
  LDenB := 0;
  for I := 0 to LN - 1 do
  begin
    LNum := LNum + (AA[I] - LMeanA) * (AB[I] - LMeanB);
    LDenA := LDenA + (AA[I] - LMeanA) * (AA[I] - LMeanA);
    LDenB := LDenB + (AB[I] - LMeanB) * (AB[I] - LMeanB);
  end;
  if (LDenA <= 0) or (LDenB <= 0) then Exit(0);
  Result := LNum / Sqrt(LDenA * LDenB);
end;

{ D6 双通道边缘向量图：交错存 [Gx,Gy]，Sobel 核与 ComputeEdgeMap 相同，
  但不做幅值/极性压缩，保留二维符号信息。 }
function SobelVectorMap(const ABuf: TPixelBuffer): TArray<Double>;
var
  LW, LH, LX, LY, LI: Integer;
  LGx, LGy: Double;

  function GrayAt(AX, AY: Integer): Double;
  var
    LC: TColor32;
  begin
    LC := ABuf.PixelAt(AX, AY);
    Result := 0.299 * Double((LC shr 16) and $FF) + 0.587 * Double((LC shr 8) and $FF)
      + 0.114 * Double(LC and $FF);
  end;
begin
  Result := nil;
  if not ABuf.IsValid then Exit;
  LW := ABuf.Width;
  LH := ABuf.Height;
  SetLength(Result, 2 * LW * LH);
  for LY := 0 to LH - 1 do
    for LX := 0 to LW - 1 do
    begin
      LGx := -GrayAt(System.Math.Max(0, LX - 1), System.Math.Max(0, LY - 1))
        - 2 * GrayAt(System.Math.Max(0, LX - 1), LY)
        - GrayAt(System.Math.Max(0, LX - 1), System.Math.Min(LH - 1, LY + 1))
        + GrayAt(System.Math.Min(LW - 1, LX + 1), System.Math.Max(0, LY - 1))
        + 2 * GrayAt(System.Math.Min(LW - 1, LX + 1), LY)
        + GrayAt(System.Math.Min(LW - 1, LX + 1), System.Math.Min(LH - 1, LY + 1));
      LGy := -GrayAt(System.Math.Max(0, LX - 1), System.Math.Max(0, LY - 1))
        - 2 * GrayAt(LX, System.Math.Max(0, LY - 1))
        - GrayAt(System.Math.Min(LW - 1, LX + 1), System.Math.Max(0, LY - 1))
        + GrayAt(System.Math.Max(0, LX - 1), System.Math.Min(LH - 1, LY + 1))
        + 2 * GrayAt(LX, System.Math.Min(LH - 1, LY + 1))
        + GrayAt(System.Math.Min(LW - 1, LX + 1), System.Math.Min(LH - 1, LY + 1));
      LI := 2 * (LY * LW + LX);
      Result[LI] := LGx;
      Result[LI + 1] := LGy;
    end;
end;

{ D6 双通道 ZNCC 扫描：score = (ZNCC(Gx) + ZNCC(Gy)) / 2（仅计入模板与窗口
  该通道方差均过能量下限的通道；模板两通道皆平坦 -> ezFlat）。NMS 独立峰
  判据与工单一致：|dx| >= Max(1,TW div 2) 或 |dy| >= Max(1,TH div 2)。 }
function FindEdgeVectorZncc(const ASnapVec: TArray<Double>;
  ASnapW, ASnapH: Integer; const ATmplVec: TArray<Double>;
  ATmplW, ATmplH: Integer; const AROI: TRect;
  out AResult: TEdgeZnccResult): Boolean;
const
  cThreshold = 0.80;
  cMargin = 0.08;
  cFlatVarEps = 1e-9;
var
  LROI: TRect;
  LTMx, LTMx2, LTMY, LTMY2: Double;
  LTVarX, LTVarY, LTN: Double;
  LX, LY, LI: Integer;
  LWMx, LWMY, LWVarX, LWVarY: Double;
  LNumX, LNumY, LSum, LScore: Double;
  LChannels, LBestX, LBestY, LExclX, LExclY: Integer;
  LBestVarSum: Double;

  function ScoreAt(AX, AY: Integer): Double;
  var
    LSx, LSx2, LSy, LSy2, LCx, LCy: Double;
    LDen: Double;
    LTY, LTX, LTI2, LSI2: Integer;
  begin
    LSx := 0; LSx2 := 0; LSy := 0; LSy2 := 0; LCx := 0; LCy := 0;
    for LTY := 0 to ATmplH - 1 do
      for LTX := 0 to ATmplW - 1 do
      begin
        LTI2 := 2 * (LTY * ATmplW + LTX);
        LSI2 := 2 * ((AY + LTY) * ASnapW + AX + LTX);
        LSx := LSx + ASnapVec[LSI2];
        LSx2 := LSx2 + ASnapVec[LSI2] * ASnapVec[LSI2];
        LCx := LCx + ATmplVec[LTI2] * ASnapVec[LSI2];
        LSy := LSy + ASnapVec[LSI2 + 1];
        LSy2 := LSy2 + ASnapVec[LSI2 + 1] * ASnapVec[LSI2 + 1];
        LCy := LCy + ATmplVec[LTI2 + 1] * ASnapVec[LSI2 + 1];
      end;
    LWMx := LSx / LTN;
    LWMY := LSy / LTN;
    LWVarX := LSx2 - LTN * LWMx * LWMx;
    LWVarY := LSy2 - LTN * LWMY * LWMY;
    LNumX := LCx - LTN * LTMx * LWMx;
    LNumY := LCy - LTN * LTMY * LWMY;
    LSum := 0;
    LChannels := 0;
    if (LTVarX > cFlatVarEps) and (LWVarX > cFlatVarEps) then
    begin
      LDen := Sqrt(LTVarX * LWVarX);
      if LDen > 0 then
      begin
        LSum := LSum + LNumX / LDen;
        Inc(LChannels);
      end;
    end;
    if (LTVarY > cFlatVarEps) and (LWVarY > cFlatVarEps) then
    begin
      LDen := Sqrt(LTVarY * LWVarY);
      if LDen > 0 then
      begin
        LSum := LSum + LNumY / LDen;
        Inc(LChannels);
      end;
    end;
    if LChannels = 0 then
      Result := -2
    else
      Result := LSum / LChannels;
    LBestVarSum := LWVarX + LWVarY;
  end;
begin
  FillChar(AResult, SizeOf(AResult), 0);
  AResult.Outcome := ezNotFound;
  Result := False;
  if (Length(ASnapVec) <> 2 * ASnapW * ASnapH)
    or (Length(ATmplVec) <> 2 * ATmplW * ATmplH)
    or (ATmplW <= 0) or (ATmplH <= 0) then Exit;
  LROI := AROI;
  if LROI.IsEmpty then
    LROI := Rect(0, 0, ASnapW, ASnapH);
  LROI.Left := System.Math.Max(0, LROI.Left);
  LROI.Top := System.Math.Max(0, LROI.Top);
  LROI.Right := System.Math.Min(ASnapW, LROI.Right);
  LROI.Bottom := System.Math.Min(ASnapH, LROI.Bottom);
  if (LROI.Right - LROI.Left < ATmplW) or (LROI.Bottom - LROI.Top < ATmplH) then Exit;
  LTN := ATmplW * ATmplH;
  LTMx := 0; LTMx2 := 0; LTMY := 0; LTMY2 := 0;
  for LI := 0 to ATmplW * ATmplH - 1 do
  begin
    LTMx := LTMx + ATmplVec[2 * LI];
    LTMx2 := LTMx2 + ATmplVec[2 * LI] * ATmplVec[2 * LI];
    LTMY := LTMY + ATmplVec[2 * LI + 1];
    LTMY2 := LTMY2 + ATmplVec[2 * LI + 1] * ATmplVec[2 * LI + 1];
  end;
  LTMx := LTMx / LTN;
  LTMY := LTMY / LTN;
  LTVarX := LTMx2 - LTN * LTMx * LTMx;
  LTVarY := LTMY2 - LTN * LTMY * LTMY;
  if (LTVarX <= cFlatVarEps) and (LTVarY <= cFlatVarEps) then
  begin
    AResult.Outcome := ezFlat;
    Exit(True);
  end;
  AResult.Score := -2;
  AResult.SecondScore := -2;
  LBestX := -1;
  LBestY := -1;
  LBestVarSum := 0;
  for LY := LROI.Top to LROI.Bottom - ATmplH do
    for LX := LROI.Left to LROI.Right - ATmplW do
    begin
      LScore := ScoreAt(LX, LY);
      if LScore > AResult.Score then
      begin
        AResult.Score := LScore;
        LBestX := LX;
        LBestY := LY;
      end;
    end;
  if LBestX >= 0 then
  begin
    LExclX := System.Math.Max(1, ATmplW div 2);
    LExclY := System.Math.Max(1, ATmplH div 2);
    for LY := LROI.Top to LROI.Bottom - ATmplH do
      for LX := LROI.Left to LROI.Right - ATmplW do
      begin
        if (Abs(LX - LBestX) < LExclX) and (Abs(LY - LBestY) < LExclY) then Continue;
        LScore := ScoreAt(LX, LY);
        if LScore > AResult.SecondScore then
          AResult.SecondScore := LScore;
      end;
  end;
  Result := True;
  AResult.X := LBestX;
  AResult.Y := LBestY;
  if AResult.Score < cThreshold then
  begin
    if LBestVarSum <= cFlatVarEps then
      AResult.Outcome := ezFlat
    else
      AResult.Outcome := ezNotFound;
    Exit;
  end;
  if (AResult.SecondScore > -1.5) and (AResult.Score - AResult.SecondScore < cMargin) then
  begin
    AResult.Outcome := ezAmbiguous;
    Exit;
  end;
  AResult.Outcome := ezOk;
end;

class function TTemplateMatcher.FindEdgeZncc(const ASnapshotEdge: TArray<Double>;
  ASnapW, ASnapH: Integer; const ATemplateEdge: TArray<Double>;
  ATemplateW, ATemplateH: Integer; const AROI: TRect;
  out AResult: TEdgeZnccResult): Boolean;
const
  cThreshold = 0.80;
  cMargin = 0.08;
  cFlatVarEps = 1e-9;
var
  LROI: TRect;
  LX, LY, TX, TY, I: Integer;
  LWindow: TArray<Double>;
  LScore, LMean, LVar: Double;
  LBestX, LBestY, LExcl: Integer;
  LBestWindowVar: Double;
begin
  FillChar(AResult, SizeOf(AResult), 0);
  AResult.Outcome := ezNotFound;
  Result := False;
  if (Length(ASnapshotEdge) <> ASnapW * ASnapH)
    or (Length(ATemplateEdge) <> ATemplateW * ATemplateH)
    or (ATemplateW <= 0) or (ATemplateH <= 0) then Exit;
  LROI := AROI;
  if LROI.IsEmpty then
    LROI := Rect(0, 0, ASnapW, ASnapH);
  LROI.Left := System.Math.Max(0, LROI.Left);
  LROI.Top := System.Math.Max(0, LROI.Top);
  LROI.Right := System.Math.Min(ASnapW, LROI.Right);
  LROI.Bottom := System.Math.Min(ASnapH, LROI.Bottom);
  if (LROI.Right - LROI.Left < ATemplateW) or (LROI.Bottom - LROI.Top < ATemplateH) then Exit;
  LMean := 0;
  for I := 0 to Length(ATemplateEdge) - 1 do
    LMean := LMean + ATemplateEdge[I];
  LMean := LMean / Length(ATemplateEdge);
  LVar := 0;
  for I := 0 to Length(ATemplateEdge) - 1 do
    LVar := LVar + (ATemplateEdge[I] - LMean) * (ATemplateEdge[I] - LMean);
  if LVar <= cFlatVarEps then
  begin
    AResult.Outcome := ezFlat;
    Exit(True);
  end;
  AResult.Score := -2;
  AResult.SecondScore := -2;
  LBestX := -1;
  LBestY := -1;
  LBestWindowVar := 0;
  SetLength(LWindow, ATemplateW * ATemplateH);
  for LY := LROI.Top to LROI.Bottom - ATemplateH do
    for LX := LROI.Left to LROI.Right - ATemplateW do
    begin
      for TY := 0 to ATemplateH - 1 do
        for TX := 0 to ATemplateW - 1 do
          LWindow[TY * ATemplateW + TX] := ASnapshotEdge[(LY + TY) * ASnapW + LX + TX];
      LScore := ComputeSignedZncc(ATemplateEdge, LWindow);
      if LScore > AResult.Score then
      begin
        AResult.Score := LScore;
        LBestX := LX;
        LBestY := LY;
        LMean := 0;
        for I := 0 to Length(LWindow) - 1 do
          LMean := LMean + LWindow[I];
        LMean := LMean / Length(LWindow);
        LBestWindowVar := 0;
        for I := 0 to Length(LWindow) - 1 do
          LBestWindowVar := LBestWindowVar + (LWindow[I] - LMean) * (LWindow[I] - LMean);
      end;
    end;
  { D6 NMS 第二遍：歧义判定只比较独立第二峰。按工单公式，候选峰与最佳峰
    间距满足 Abs(dx) >= Max(1,TW div 2) 或 Abs(dy) >= Max(1,TH div 2) 才
    算独立峰；其余邻位高分多为同一目标响应，纳入 SecondScore 会误判歧义。 }
  if LBestX >= 0 then
  begin
    LExcl := System.Math.Max(1, ATemplateW div 2);
    for LY := LROI.Top to LROI.Bottom - ATemplateH do
      for LX := LROI.Left to LROI.Right - ATemplateW do
      begin
        if (Abs(LX - LBestX) < LExcl) and
           (Abs(LY - LBestY) < System.Math.Max(1, ATemplateH div 2)) then Continue;
        for TY := 0 to ATemplateH - 1 do
          for TX := 0 to ATemplateW - 1 do
            LWindow[TY * ATemplateW + TX] := ASnapshotEdge[(LY + TY) * ASnapW + LX + TX];
        LScore := ComputeSignedZncc(ATemplateEdge, LWindow);
        if LScore > AResult.SecondScore then
          AResult.SecondScore := LScore;
      end;
  end;
  Result := True;
  AResult.X := LBestX;
  AResult.Y := LBestY;
  if AResult.Score < cThreshold then
  begin
    if LBestWindowVar <= cFlatVarEps then
      AResult.Outcome := ezFlat
    else
      AResult.Outcome := ezNotFound;
    Exit;
  end;
  if (AResult.SecondScore > -1.5) and (AResult.Score - AResult.SecondScore < cMargin) then
  begin
    AResult.Outcome := ezAmbiguous;
    Exit;
  end;
  AResult.Outcome := ezOk;
end;

class function TTemplateMatcher.FindEdgeZncc(const ASnapshot: TPixelBuffer;
  const ATemplate: TPixelBuffer; const AROI: TRect;
  out AResult: TEdgeZnccResult): Boolean;
var
  LROI: TRect;
begin
  FillChar(AResult, SizeOf(AResult), 0);
  AResult.Outcome := ezNotFound;
  Result := False;
  if not ASnapshot.IsValid or not ATemplate.IsValid then Exit;
  LROI := AROI;
  if not LROI.IsEmpty then
    LROI.Offset(-ASnapshot.OriginX, -ASnapshot.OriginY);
  { D6：像素缓冲入口走双通道 [Gx,Gy] 向量路径（根除对角盲区）；旧幅值
    ComputeEdgeMap/FindEdgeZncc(edge-array) 保留兼容，不再供定位主路径。 }
  Result := FindEdgeVectorZncc(SobelVectorMap(ASnapshot), ASnapshot.Width, ASnapshot.Height,
    SobelVectorMap(ATemplate), ATemplate.Width, ATemplate.Height, LROI, AResult);
  if Result then
  begin
    AResult.X := AResult.X + ASnapshot.OriginX;
    AResult.Y := AResult.Y + ASnapshot.OriginY;
  end;
end;

initialization
finalization
  GScreenLocator := nil;

end.
