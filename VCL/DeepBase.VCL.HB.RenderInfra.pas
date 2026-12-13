unit DeepBase.VCL.HB.RenderInfra;

interface

uses
  Winapi.Windows,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.Diagnostics,
  System.Generics.Collections,
  Vcl.Graphics,
  Vcl.ExtCtrls,
  DeepBase.HB.Core,
  DeepBase.HB.PerfTier;

type
  THbAnimTickProc = procedure(ADeltaMs: Double) of object;

  THbAnimSlot = record
    Id: Integer;
    Callback: THbAnimTickProc;
    Alive: Boolean;
    IntervalMs: Double;
    AccumMs: Double;
  end;

  THbAnimationScheduler = class
  private
    class var FInstance: THbAnimationScheduler;
  private
    FTimer: TTimer;
    FSlots: TList<THbAnimSlot>;
    FNextId: Integer;
    FDispatchDepth: Integer;
    FLastTickSw: TStopwatch;
    procedure OnTimerTick(Sender: TObject);
    procedure CompactDeadSlots;
    procedure UpdateTimerInterval;
  public
    constructor Create;
    destructor Destroy; override;
    class function Instance: THbAnimationScheduler; static;
    class procedure ReleaseInstance; static;

    function Subscribe(const ACallback: THbAnimTickProc; AIntervalMs: Double = 0.0): Integer;
    procedure Unsubscribe(AHandleId: Integer);
    procedure ClearAll;
    procedure StepForTest(ARawDeltaMs: Double);
    function ActiveCount: Integer;
    function IsRunning: Boolean;
    function CurrentIntervalMs: Integer;
  end;

  THbGdiPlusScratchpad = class
  private
    class var FSolidBrush: TGPSolidBrush;
    class var FPen: TGPPen;
    class var FPath: TGPGraphicsPath;
    class var FStrFmtCenter: TGPStringFormat;
    class var FStrFmtNear: TGPStringFormat;
    class var FStrFmtFar: TGPStringFormat;
  public
    { 返回共享单例（内部复用并 SetColor），调用方仅借用、禁止 Free，
      生命周期由 ReleaseResources 统一回收。 }
    class function SolidBrush(AColor: ARGB): TGPSolidBrush; static;
    { 同 SolidBrush：共享单例，借用禁 Free。 }
    class function Pen(AColor: ARGB; AWidth: Single = 1.0): TGPPen; static;
    class function Path: TGPGraphicsPath; static;
    class function StringFormatCenter: TGPStringFormat; static;
    class function StringFormatNear: TGPStringFormat; static;
    class function StringFormatFar: TGPStringFormat; static;
    class procedure ReleaseResources; static;
  end;

  THbPaintScope = record
    Graphics: TGPGraphics;
    StartTick: Int64;
    class function BeginPaint(ACanvas: TCanvas; const AClipRect: TRect): THbPaintScope; static;
    procedure EndPaint;
  end;

  THbShadowCache = class
  private
    const MAX_SHADOW_ENTRIES = 64;
    class var FCache: TObjectDictionary<string, TBitmap>;
    class var FOrder: TList<string>;
    class var FLastTokenRev: Int64;
    class procedure EnsureCache; static;
    class function MakeKey(AElevation, ARadius: Integer; AIsDark: Boolean; APPI: Integer): string; static;
    class function BakeShadowBitmap(AElevation, ARadius: Integer; AIsDark: Boolean; APPI: Integer): TBitmap; static;
  public
    class procedure DrawShadow(ADC: HDC; const ARect: TRect; ARadius, AElevation: Integer;
      AIsDark: Boolean; APPI: Integer); static;
    class function CacheCount: Integer; static;
    class procedure Clear; static;
    class procedure ReleaseResources; static;
  end;

  THbTextMeasureCache = class
  private
    const MAX_ENTRIES = 512;
    class var FCache: TDictionary<string, TSize>;
    class var FLruOrder: TList<string>;
    class var FLastTokenRev: Int64;
    class procedure EnsureCache; static;
    class function MakeKey(const AText, AFontName: string; AFontSize: Single;
      AFontStyle, AMaxWidth: Integer; AWordWrap: Boolean): string; static;
  public
    class function MeasureText(ADC: HDC; const AText, AFontName: string;
      AFontSize: Single; AFontStyle: Integer; AMaxWidth: Integer; AWordWrap: Boolean): TSize; static;
    class function CacheCount: Integer; static;
    class procedure Clear; static;
    class procedure ReleaseResources; static;
  end;

function HbColorToARGB(AColor: TAlphaColor; AAlphaOverride: Byte = 0): ARGB;
function HbCreateRoundRectPath(const ARect: TGPRectF; ARadius: Single): TGPGraphicsPath;
procedure HbQueryWindowRelation(AParentWnd, ATargetWnd: HWND;
  out AIsChild, AIsInOwnerChain: Boolean);
function HbTrySetDwmRoundedCorners(AWnd: HWND): Boolean;
function HbGetDpiForWindow(AWnd: HWND): Integer;

implementation

function HbColorToARGB(AColor: TAlphaColor; AAlphaOverride: Byte): ARGB;
var
  T: TAlphaColor;
begin
  T := HbColorWithAlpha(AColor, AAlphaOverride);
  Result := (ARGB(TAlphaColorRec(T).A) shl 24) or
            (ARGB(TAlphaColorRec(T).R) shl 16) or
            (ARGB(TAlphaColorRec(T).G) shl 8) or
            ARGB(TAlphaColorRec(T).B);
end;

function HbCreateRoundRectPath(const ARect: TGPRectF; ARadius: Single): TGPGraphicsPath;
var
  R2: Single;
begin
  Result := TGPGraphicsPath.Create;
  R2 := ARadius * 2;
  if R2 > ARect.Width then R2 := ARect.Width;
  if R2 > ARect.Height then R2 := ARect.Height;
  if R2 <= 0.1 then
    Result.AddRectangle(ARect)
  else
  begin
    Result.AddArc(ARect.X, ARect.Y, R2, R2, 180, 90);
    Result.AddArc(ARect.X + ARect.Width - R2, ARect.Y, R2, R2, 270, 90);
    Result.AddArc(ARect.X + ARect.Width - R2, ARect.Y + ARect.Height - R2, R2, R2, 0, 90);
    Result.AddArc(ARect.X, ARect.Y + ARect.Height - R2, R2, R2, 90, 90);
    Result.CloseFigure;
  end;
end;

{ THbAnimationScheduler }

constructor THbAnimationScheduler.Create;
begin
  inherited Create;
  FSlots := TList<THbAnimSlot>.Create;
  FNextId := 1;
  FDispatchDepth := 0;
  FTimer := TTimer.Create(nil);
  FTimer.Interval := 16;
  FTimer.Enabled := False;
  FTimer.OnTimer := OnTimerTick;
  FLastTickSw := TStopwatch.Create;
end;

destructor THbAnimationScheduler.Destroy;
begin
  if FTimer <> nil then
  begin
    FTimer.Enabled := False;
    FreeAndNil(FTimer);
  end;
  FreeAndNil(FSlots);
  inherited Destroy;
end;

class function THbAnimationScheduler.Instance: THbAnimationScheduler;
begin
  Assert(TThread.Current.ThreadID = MainThreadID, 'THbAnimationScheduler.Instance must be accessed on main thread');
  if FInstance = nil then
    FInstance := THbAnimationScheduler.Create;
  Result := FInstance;
end;

class procedure THbAnimationScheduler.ReleaseInstance;
begin
  FreeAndNil(FInstance);
end;

procedure THbAnimationScheduler.CompactDeadSlots;
var
  I: Integer;
begin
  for I := FSlots.Count - 1 downto 0 do
  begin
    if not FSlots[I].Alive then
      FSlots.Delete(I);
  end;
end;

procedure THbAnimationScheduler.UpdateTimerInterval;
var
  I: Integer;
  TargetInterval: Cardinal;
  HasAlive: Boolean;
  MinMs: Double;
  Slot: THbAnimSlot;
begin
  HasAlive := False;
  MinMs := 50.0;
  for I := 0 to FSlots.Count - 1 do
  begin
    Slot := FSlots[I];
    if Slot.Alive then
    begin
      HasAlive := True;
      if Slot.IntervalMs <= 0.0 then
        MinMs := 16.0
      else
        MinMs := Min(MinMs, Slot.IntervalMs);
    end;
  end;

  if not HasAlive then
  begin
    if FTimer <> nil then
      FTimer.Enabled := False;
    Exit;
  end;

  // TTimer.Interval 是 Cardinal；用同型比较，避免有符号/无符号 W1023。
  TargetInterval := Cardinal(EnsureRange(Round(MinMs), 16, 50));
  if (FTimer <> nil) and (FTimer.Interval <> TargetInterval) then
    FTimer.Interval := TargetInterval;
end;

function THbAnimationScheduler.ActiveCount: Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to FSlots.Count - 1 do
  begin
    if FSlots[I].Alive then
      Inc(Result);
  end;
end;

function THbAnimationScheduler.IsRunning: Boolean;
begin
  Result := (FTimer <> nil) and FTimer.Enabled;
end;

function THbAnimationScheduler.CurrentIntervalMs: Integer;
begin
  if FTimer <> nil then
    Result := FTimer.Interval
  else
    Result := 16;
end;

function THbAnimationScheduler.Subscribe(const ACallback: THbAnimTickProc; AIntervalMs: Double): Integer;
var
  Slot: THbAnimSlot;
begin
  Assert(TThread.Current.ThreadID = MainThreadID, 'THbAnimationScheduler.Subscribe must be called on main thread');
  if not Assigned(ACallback) then
    Exit(0);

  Result := FNextId;
  Inc(FNextId);

  Slot.Id := Result;
  Slot.Callback := ACallback;
  Slot.Alive := True;
  Slot.IntervalMs := Max(0.0, AIntervalMs);
  Slot.AccumMs := 0.0;
  FSlots.Add(Slot);

  UpdateTimerInterval;
  if (FTimer <> nil) and (not FTimer.Enabled) then
  begin
    FLastTickSw := TStopwatch.StartNew;
    FTimer.Enabled := True;
  end;
end;

procedure THbAnimationScheduler.Unsubscribe(AHandleId: Integer);
var
  I: Integer;
  Slot: THbAnimSlot;
begin
  Assert(TThread.Current.ThreadID = MainThreadID, 'THbAnimationScheduler.Unsubscribe must be called on main thread');
  if AHandleId = 0 then
    Exit;

  for I := 0 to FSlots.Count - 1 do
  begin
    Slot := FSlots[I];
    if (Slot.Id = AHandleId) and Slot.Alive then
    begin
      Slot.Alive := False;
      Slot.Callback := nil;
      FSlots[I] := Slot;
      Break;
    end;
  end;

  if FDispatchDepth = 0 then
    CompactDeadSlots;

  UpdateTimerInterval;
end;

procedure THbAnimationScheduler.ClearAll;
var
  I: Integer;
  Slot: THbAnimSlot;
begin
  Assert(TThread.Current.ThreadID = MainThreadID, 'THbAnimationScheduler.ClearAll must be called on main thread');
  if FDispatchDepth = 0 then
    FSlots.Clear
  else
  begin
    for I := 0 to FSlots.Count - 1 do
    begin
      Slot := FSlots[I];
      Slot.Alive := False;
      Slot.Callback := nil;
      FSlots[I] := Slot;
    end;
  end;
  UpdateTimerInterval;
end;

procedure THbAnimationScheduler.StepForTest(ARawDeltaMs: Double);
var
  DeltaMs, FireDelta: Double;
  I, CountSnapshot: Integer;
  Slot: THbAnimSlot;
begin
  Assert(TThread.Current.ThreadID = MainThreadID, 'THbAnimationScheduler.StepForTest must be called on main thread');
  DeltaMs := EnsureRange(ARawDeltaMs, 1.0, 50.0);
  CountSnapshot := FSlots.Count;

  Inc(FDispatchDepth);
  try
    for I := 0 to CountSnapshot - 1 do
    begin
      if I >= FSlots.Count then
        Break;
      Slot := FSlots[I];
      if Slot.Alive and Assigned(Slot.Callback) then
      begin
        if Slot.IntervalMs <= 0.0 then
          Slot.Callback(DeltaMs)
        else
        begin
          Slot.AccumMs := Slot.AccumMs + DeltaMs;
          if Slot.AccumMs >= Slot.IntervalMs then
          begin
            FireDelta := Slot.AccumMs;
            Slot.AccumMs := 0.0;
            FSlots[I] := Slot;
            Slot.Callback(FireDelta);
          end
          else
            FSlots[I] := Slot;
        end;
      end;
    end;
  finally
    Dec(FDispatchDepth);
    if FDispatchDepth = 0 then
    begin
      CompactDeadSlots;
      UpdateTimerInterval;
    end;
  end;
end;

procedure THbAnimationScheduler.OnTimerTick(Sender: TObject);
var
  ElapsedMs: Double;
begin
  if ActiveCount = 0 then
  begin
    if FTimer <> nil then
      FTimer.Enabled := False;
    Exit;
  end;

  if FLastTickSw.IsRunning then
    ElapsedMs := FLastTickSw.Elapsed.TotalMilliseconds
  else
    ElapsedMs := 16.0;

  FLastTickSw.Reset;
  FLastTickSw.Start;

  THbPerfTier.RecordTick;
  StepForTest(ElapsedMs);
end;

{ THbGdiPlusScratchpad }

class function THbGdiPlusScratchpad.SolidBrush(AColor: ARGB): TGPSolidBrush;
begin
  Assert(TThread.Current.ThreadID = MainThreadID, 'THbGdiPlusScratchpad must be used on main thread');
  if FSolidBrush = nil then
    FSolidBrush := TGPSolidBrush.Create(AColor)
  else
    FSolidBrush.SetColor(AColor);
  Result := FSolidBrush;
end;

class function THbGdiPlusScratchpad.Pen(AColor: ARGB; AWidth: Single): TGPPen;
begin
  Assert(TThread.Current.ThreadID = MainThreadID, 'THbGdiPlusScratchpad must be used on main thread');
  if FPen = nil then
    FPen := TGPPen.Create(AColor, AWidth)
  else
  begin
    FPen.SetColor(AColor);
    FPen.SetWidth(AWidth);
  end;
  Result := FPen;
end;

class function THbGdiPlusScratchpad.Path: TGPGraphicsPath;
begin
  Assert(TThread.Current.ThreadID = MainThreadID, 'THbGdiPlusScratchpad must be used on main thread');
  if FPath = nil then
    FPath := TGPGraphicsPath.Create
  else
    FPath.Reset;
  Result := FPath;
end;

class function THbGdiPlusScratchpad.StringFormatCenter: TGPStringFormat;
begin
  Assert(TThread.Current.ThreadID = MainThreadID, 'THbGdiPlusScratchpad must be used on main thread');
  if FStrFmtCenter = nil then
  begin
    FStrFmtCenter := TGPStringFormat.Create;
    FStrFmtCenter.SetAlignment(StringAlignmentCenter);
    FStrFmtCenter.SetLineAlignment(StringAlignmentCenter);
  end;
  Result := FStrFmtCenter;
end;

class function THbGdiPlusScratchpad.StringFormatNear: TGPStringFormat;
begin
  Assert(TThread.Current.ThreadID = MainThreadID, 'THbGdiPlusScratchpad must be used on main thread');
  if FStrFmtNear = nil then
  begin
    FStrFmtNear := TGPStringFormat.Create;
    FStrFmtNear.SetAlignment(StringAlignmentNear);
    FStrFmtNear.SetLineAlignment(StringAlignmentCenter);
  end;
  Result := FStrFmtNear;
end;

class function THbGdiPlusScratchpad.StringFormatFar: TGPStringFormat;
begin
  Assert(TThread.Current.ThreadID = MainThreadID, 'THbGdiPlusScratchpad must be used on main thread');
  if FStrFmtFar = nil then
  begin
    FStrFmtFar := TGPStringFormat.Create;
    FStrFmtFar.SetAlignment(StringAlignmentFar);
    FStrFmtFar.SetLineAlignment(StringAlignmentCenter);
  end;
  Result := FStrFmtFar;
end;

class procedure THbGdiPlusScratchpad.ReleaseResources;
begin
  FreeAndNil(FSolidBrush);
  FreeAndNil(FPen);
  FreeAndNil(FPath);
  FreeAndNil(FStrFmtCenter);
  FreeAndNil(FStrFmtNear);
  FreeAndNil(FStrFmtFar);
end;

{ THbPaintScope }

class function THbPaintScope.BeginPaint(ACanvas: TCanvas; const AClipRect: TRect): THbPaintScope;
begin
  Result.StartTick := TStopwatch.GetTimeStamp;
  Result.Graphics := TGPGraphics.Create(ACanvas.Handle);
  Result.Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
  Result.Graphics.SetPixelOffsetMode(PixelOffsetModeHalf);
  Result.Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
  if (AClipRect.Width > 0) and (AClipRect.Height > 0) then
    Result.Graphics.SetClip(MakeRect(AClipRect.Left, AClipRect.Top, AClipRect.Width, AClipRect.Height));
end;

procedure THbPaintScope.EndPaint;
begin
  FreeAndNil(Graphics);
end;

{ THbShadowCache }

class procedure THbShadowCache.EnsureCache;
begin
  if FCache = nil then
  begin
    FCache := TObjectDictionary<string, TBitmap>.Create([doOwnsValues]);
    FOrder := TList<string>.Create;
    FLastTokenRev := THbTheme.TokenRevision;
  end;
end;

class function THbShadowCache.MakeKey(AElevation, ARadius: Integer; AIsDark: Boolean; APPI: Integer): string;
begin
  Result := Format('%d_%d_%d_%d', [AElevation, ARadius, Ord(AIsDark), APPI]);
end;

class function THbShadowCache.BakeShadowBitmap(AElevation, ARadius: Integer;
  AIsDark: Boolean; APPI: Integer): TBitmap;
var
  Scale: Single;
  Spread, RadiusPx, Margin, BmpSize, CenterSize: Integer;
  GPBmp: TGPBitmap;
  G: TGPGraphics;
  Path: TGPGraphicsPath;
  Brush: TGPSolidBrush;
  Layer, Layers: Integer;
  Inset, R2: Single;
  BaseAlpha, LayerAlpha: Byte;
  BmpData: TBitmapData;
  Y: Integer;
  SrcRow, DstRow: PByte;
  RectF: TGPRectF;
begin
  Result := TBitmap.Create;
  try
    if APPI <= 0 then
      APPI := 96;
    Scale := APPI / 96.0;
    Spread := Max(4, Round(AElevation * 4 * Scale));
    RadiusPx := Max(2, Round(ARadius * Scale));
    Margin := RadiusPx + Spread;
    CenterSize := 8;
    BmpSize := Margin * 2 + CenterSize;

    Result.PixelFormat := pf32bit;
    Result.AlphaFormat := afPremultiplied;
    Result.SetSize(BmpSize, BmpSize);

    GPBmp := TGPBitmap.Create(BmpSize, BmpSize, PixelFormat32bppPARGB);
    try
      G := TGPGraphics.Create(GPBmp);
      try
        G.SetSmoothingMode(SmoothingModeAntiAlias);
        G.Clear(MakeColor(0, 0, 0, 0));

        if AIsDark then
          BaseAlpha := 72
        else
          BaseAlpha := 36;

        Layers := 4;
        for Layer := 0 to Layers - 1 do
        begin
          Inset := (Spread / Layers) * Layer;
          RectF := MakeRect(Inset, Inset + Scale * 1.0,
            BmpSize - Inset * 2.0, BmpSize - Inset * 2.0 - Scale * 1.0);
          if (RectF.Width <= 1.0) or (RectF.Height <= 1.0) then
            Continue;

          R2 := Min(RadiusPx * 2.0, Min(RectF.Width, RectF.Height));
          Path := TGPGraphicsPath.Create;
          try
            if R2 <= 0.5 then
              Path.AddRectangle(RectF)
            else
            begin
              Path.AddArc(RectF.X, RectF.Y, R2, R2, 180, 90);
              Path.AddArc(RectF.X + RectF.Width - R2, RectF.Y, R2, R2, 270, 90);
              Path.AddArc(RectF.X + RectF.Width - R2, RectF.Y + RectF.Height - R2, R2, R2, 0, 90);
              Path.AddArc(RectF.X, RectF.Y + RectF.Height - R2, R2, R2, 90, 90);
              Path.CloseFigure;
            end;

            LayerAlpha := Byte(EnsureRange(Round(BaseAlpha / Layers), 4, 255));
            Brush := TGPSolidBrush.Create(MakeColor(LayerAlpha, 0, 0, 0));
            try
              G.FillPath(Brush, Path);
            finally
              Brush.Free;
            end;
          finally
            Path.Free;
          end;
        end;
      finally
        G.Free;
      end;

      if GPBmp.LockBits(MakeRect(0, 0, BmpSize, BmpSize), ImageLockModeRead,
           PixelFormat32bppPARGB, BmpData) = Ok then
      begin
        try
          for Y := 0 to BmpSize - 1 do
          begin
            SrcRow := PByte(NativeUInt(BmpData.Scan0) + NativeUInt(Y * BmpData.Stride));
            DstRow := Result.ScanLine[Y];
            Move(SrcRow^, DstRow^, BmpSize * 4);
          end;
        finally
          GPBmp.UnlockBits(BmpData);
        end;
      end;
    finally
      GPBmp.Free;
    end;
  except
    Result.Free;
    raise;
  end;
end;

class procedure THbShadowCache.DrawShadow(ADC: HDC; const ARect: TRect;
  ARadius, AElevation: Integer; AIsDark: Boolean; APPI: Integer);
var
  Key, OldKey: string;
  Bmp: TBitmap;
  BF: TBlendFunction;
  SrcMargin, DstMarginW, DstMarginH: Integer;
  SrcCenterW, SrcCenterH, DstCenterW, DstCenterH: Integer;
  SrcDC: HDC;
begin
  Assert(TThread.Current.ThreadID = MainThreadID, 'THbShadowCache.DrawShadow must be called on main thread');
  if (ADC = 0) or (ARect.Width <= 0) or (ARect.Height <= 0) or (AElevation <= 0) then
    Exit;

  EnsureCache;
  if THbTheme.TokenRevision <> FLastTokenRev then
  begin
    Clear;
    FLastTokenRev := THbTheme.TokenRevision;
  end;

  Key := MakeKey(AElevation, ARadius, AIsDark, APPI);
  if not FCache.TryGetValue(Key, Bmp) then
  begin
    while FCache.Count >= MAX_SHADOW_ENTRIES do
    begin
      if FOrder.Count > 0 then
      begin
        OldKey := FOrder[0];
        FOrder.Delete(0);
        FCache.Remove(OldKey);
      end
      else
      begin
        FCache.Clear;
        Break;
      end;
    end;
    Bmp := BakeShadowBitmap(AElevation, ARadius, AIsDark, APPI);
    FCache.Add(Key, Bmp);
    FOrder.Add(Key);
  end;

  if (Bmp = nil) or (Bmp.Width < 3) or (Bmp.Height < 3) then
    Exit;

  BF.BlendOp := AC_SRC_OVER;
  BF.BlendFlags := 0;
  BF.SourceConstantAlpha := 255;
  BF.AlphaFormat := AC_SRC_ALPHA;

  SrcMargin := (Bmp.Width - 8) div 2;
  if SrcMargin < 1 then
    SrcMargin := Bmp.Width div 3;
  SrcCenterW := Max(1, Bmp.Width - SrcMargin * 2);
  SrcCenterH := Max(1, Bmp.Height - SrcMargin * 2);

  DstMarginW := Min(SrcMargin, ARect.Width div 2);
  DstMarginH := Min(SrcMargin, ARect.Height div 2);
  DstCenterW := ARect.Width - DstMarginW * 2;
  DstCenterH := ARect.Height - DstMarginH * 2;

  SrcDC := Bmp.Canvas.Handle;

  // Top-Left, Top-Right, Bottom-Left, Bottom-Right corners
  Winapi.Windows.AlphaBlend(ADC, ARect.Left, ARect.Top, DstMarginW, DstMarginH,
    SrcDC, 0, 0, SrcMargin, SrcMargin, BF);
  Winapi.Windows.AlphaBlend(ADC, ARect.Right - DstMarginW, ARect.Top, DstMarginW, DstMarginH,
    SrcDC, Bmp.Width - SrcMargin, 0, SrcMargin, SrcMargin, BF);
  Winapi.Windows.AlphaBlend(ADC, ARect.Left, ARect.Bottom - DstMarginH, DstMarginW, DstMarginH,
    SrcDC, 0, Bmp.Height - SrcMargin, SrcMargin, SrcMargin, BF);
  Winapi.Windows.AlphaBlend(ADC, ARect.Right - DstMarginW, ARect.Bottom - DstMarginH, DstMarginW, DstMarginH,
    SrcDC, Bmp.Width - SrcMargin, Bmp.Height - SrcMargin, SrcMargin, SrcMargin, BF);

  // Top & Bottom edges
  if DstCenterW > 0 then
  begin
    Winapi.Windows.AlphaBlend(ADC, ARect.Left + DstMarginW, ARect.Top, DstCenterW, DstMarginH,
      SrcDC, SrcMargin, 0, SrcCenterW, SrcMargin, BF);
    Winapi.Windows.AlphaBlend(ADC, ARect.Left + DstMarginW, ARect.Bottom - DstMarginH, DstCenterW, DstMarginH,
      SrcDC, SrcMargin, Bmp.Height - SrcMargin, SrcCenterW, SrcMargin, BF);
  end;

  // Left & Right edges
  if DstCenterH > 0 then
  begin
    Winapi.Windows.AlphaBlend(ADC, ARect.Left, ARect.Top + DstMarginH, DstMarginW, DstCenterH,
      SrcDC, 0, SrcMargin, SrcMargin, SrcCenterH, BF);
    Winapi.Windows.AlphaBlend(ADC, ARect.Right - DstMarginW, ARect.Top + DstMarginH, DstMarginW, DstCenterH,
      SrcDC, Bmp.Width - SrcMargin, SrcMargin, SrcMargin, SrcCenterH, BF);
  end;

  // Center
  if (DstCenterW > 0) and (DstCenterH > 0) then
    Winapi.Windows.AlphaBlend(ADC, ARect.Left + DstMarginW, ARect.Top + DstMarginH, DstCenterW, DstCenterH,
      SrcDC, SrcMargin, SrcMargin, SrcCenterW, SrcCenterH, BF);
end;

class function THbShadowCache.CacheCount: Integer;
begin
  if FCache <> nil then
    Result := FCache.Count
  else
    Result := 0;
end;

class procedure THbShadowCache.Clear;
begin
  if FCache <> nil then
    FCache.Clear;
  if FOrder <> nil then
    FOrder.Clear;
end;

class procedure THbShadowCache.ReleaseResources;
begin
  FreeAndNil(FOrder);
  FreeAndNil(FCache);
end;

{ THbTextMeasureCache }

class procedure THbTextMeasureCache.EnsureCache;
begin
  if FCache = nil then
  begin
    FCache := TDictionary<string, TSize>.Create;
    FLruOrder := TList<string>.Create;
    FLastTokenRev := THbTheme.TokenRevision;
  end;
end;

class function THbTextMeasureCache.MakeKey(const AText, AFontName: string;
  AFontSize: Single; AFontStyle, AMaxWidth: Integer; AWordWrap: Boolean): string;
begin
  Result := Format('%d:%s|%d:%s|%d|%d|%d|%d',
    [Length(AText), AText, Length(AFontName), AFontName,
     Round(AFontSize * 10), AFontStyle, AMaxWidth, Ord(AWordWrap)]);
end;

class function THbTextMeasureCache.MeasureText(ADC: HDC; const AText, AFontName: string;
  AFontSize: Single; AFontStyle: Integer; AMaxWidth: Integer; AWordWrap: Boolean): TSize;
var
  Key, OldKey: string;
  Idx: Integer;
  UseDC: HDC;
  OwnDC: Boolean;
  NewFont, OldFont: HFONT;
  R: TRect;
  Flags: UINT;
  Weight: Integer;
  ItalicFlag, UnderlineFlag, StrikeFlag: DWORD;
begin
  Assert(TThread.Current.ThreadID = MainThreadID, 'THbTextMeasureCache.MeasureText must be called on main thread');
  EnsureCache;
  if THbTheme.TokenRevision <> FLastTokenRev then
  begin
    Clear;
    FLastTokenRev := THbTheme.TokenRevision;
  end;

  Key := MakeKey(AText, AFontName, AFontSize, AFontStyle, AMaxWidth, AWordWrap);
  if FCache.TryGetValue(Key, Result) then
  begin
    Idx := FLruOrder.IndexOf(Key);
    if (Idx >= 0) and (Idx < FLruOrder.Count - 1) then
    begin
      FLruOrder.Delete(Idx);
      FLruOrder.Add(Key);
    end;
    Exit;
  end;

  if AText = '' then
  begin
    Result.cx := 0;
    Result.cy := 0;
  end
  else
  begin
    OwnDC := ADC = 0;
    if OwnDC then
      UseDC := GetDC(0)
    else
      UseDC := ADC;

    try
      if (AFontStyle and 1) <> 0 then
        Weight := FW_BOLD
      else
        Weight := FW_NORMAL;
      if (AFontStyle and 2) <> 0 then
        ItalicFlag := 1
      else
        ItalicFlag := 0;
      if (AFontStyle and 4) <> 0 then
        UnderlineFlag := 1
      else
        UnderlineFlag := 0;
      if (AFontStyle and 8) <> 0 then
        StrikeFlag := 1
      else
        StrikeFlag := 0;

      NewFont := CreateFontW(-Max(1, Round(AFontSize)), 0, 0, 0, Weight,
        ItalicFlag, UnderlineFlag, StrikeFlag, DEFAULT_CHARSET,
        OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY,
        DEFAULT_PITCH or FF_DONTCARE, PChar(AFontName));
      if NewFont <> 0 then
      begin
        OldFont := SelectObject(UseDC, NewFont);
        try
          Flags := DT_CALCRECT or DT_NOPREFIX;
          if AWordWrap and (AMaxWidth > 0) then
            Flags := Flags or DT_WORDBREAK
          else
            Flags := Flags or DT_SINGLELINE;

          R := Rect(0, 0, Max(0, AMaxWidth), 0);
          Winapi.Windows.DrawTextW(UseDC, PChar(AText), Length(AText), R, Flags);
          Result.cx := R.Right - R.Left;
          Result.cy := R.Bottom - R.Top;
        finally
          SelectObject(UseDC, OldFont);
          DeleteObject(NewFont);
        end;
      end
      else
      begin
        Result.cx := 0;
        Result.cy := 0;
      end;
    finally
      if OwnDC and (UseDC <> 0) then
        ReleaseDC(0, UseDC);
    end;
  end;

  while FCache.Count >= MAX_ENTRIES do
  begin
    if FLruOrder.Count > 0 then
    begin
      OldKey := FLruOrder[0];
      FLruOrder.Delete(0);
      FCache.Remove(OldKey);
    end
    else
    begin
      FCache.Clear;
      Break;
    end;
  end;
  FCache.Add(Key, Result);
  FLruOrder.Add(Key);
end;

class function THbTextMeasureCache.CacheCount: Integer;
begin
  if FCache <> nil then
    Result := FCache.Count
  else
    Result := 0;
end;

class procedure THbTextMeasureCache.Clear;
begin
  if FCache <> nil then
    FCache.Clear;
  if FLruOrder <> nil then
    FLruOrder.Clear;
end;

class procedure THbTextMeasureCache.ReleaseResources;
begin
  FreeAndNil(FLruOrder);
  FreeAndNil(FCache);
end;

procedure HbQueryWindowRelation(AParentWnd, ATargetWnd: HWND;
  out AIsChild, AIsInOwnerChain: Boolean);
var
  Cur: HWND;
  Depth: Integer;
begin
  AIsChild := False;
  AIsInOwnerChain := False;
  if (AParentWnd = 0) or (ATargetWnd = 0) then
    Exit;

  AIsChild := IsChild(AParentWnd, ATargetWnd);
  if AIsChild then
    Exit;

  Cur := ATargetWnd;
  for Depth := 1 to 16 do
  begin
    Cur := GetWindow(Cur, GW_OWNER);
    if Cur = 0 then
      Break;
    if (Cur = AParentWnd) or IsChild(AParentWnd, Cur) then
    begin
      AIsInOwnerChain := True;
      Exit;
    end;
  end;
end;

function HbTrySetDwmRoundedCorners(AWnd: HWND): Boolean;
const
  DWMWA_WINDOW_CORNER_PREFERENCE = 33;
  DWMWCP_ROUND = 2;
type
  TDwmSetWindowAttributeFunc = function(hwnd: HWND; dwAttribute: DWORD;
    pvAttribute: Pointer; cbAttribute: DWORD): HRESULT; stdcall;
var
  LHMod: HMODULE;
  LFn: TDwmSetWindowAttributeFunc;
  LPref: Cardinal;
begin
  Result := False;
  if AWnd = 0 then
    Exit;
  LHMod := GetModuleHandle('dwmapi.dll');
  if LHMod = 0 then
    LHMod := LoadLibrary('dwmapi.dll');
  if LHMod = 0 then
    Exit;
  @LFn := GetProcAddress(LHMod, 'DwmSetWindowAttribute');
  if Assigned(LFn) then
  begin
    LPref := DWMWCP_ROUND;
    Result := Succeeded(LFn(AWnd, DWMWA_WINDOW_CORNER_PREFERENCE, @LPref, SizeOf(LPref)));
  end;
end;

function HbGetDpiForWindow(AWnd: HWND): Integer;
type
  TGetDpiForWindowFn = function(hwnd: HWND): UINT; stdcall;
var
  LMod: HMODULE;
  LFn: TGetDpiForWindowFn;
  LDpi: UINT;
begin
  Result := 0;
  if AWnd = 0 then
    Exit;
  LMod := GetModuleHandle('user32.dll');
  if LMod = 0 then
    Exit;
  @LFn := GetProcAddress(LMod, 'GetDpiForWindow');
  if not Assigned(LFn) then
    Exit;
  LDpi := LFn(AWnd);
  if LDpi >= 96 then
    Result := Integer(LDpi);
end;

initialization

finalization
  THbAnimationScheduler.ReleaseInstance;
  THbGdiPlusScratchpad.ReleaseResources;
  THbShadowCache.ReleaseResources;
  THbTextMeasureCache.ReleaseResources;

end.
