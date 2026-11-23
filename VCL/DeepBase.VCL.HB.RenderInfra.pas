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
  public
    constructor Create;
    destructor Destroy; override;
    class function Instance: THbAnimationScheduler; static;
    class procedure ReleaseInstance; static;

    function Subscribe(const ACallback: THbAnimTickProc): Integer;
    procedure Unsubscribe(AHandleId: Integer);
    procedure ClearAll;
    procedure StepForTest(ARawDeltaMs: Double);
    function ActiveCount: Integer;
    function IsRunning: Boolean;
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
    class function SolidBrush(AColor: ARGB): TGPSolidBrush; static;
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

implementation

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

function THbAnimationScheduler.Subscribe(const ACallback: THbAnimTickProc): Integer;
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
  FSlots.Add(Slot);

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

  if (ActiveCount = 0) and (FTimer <> nil) then
    FTimer.Enabled := False;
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
  if FTimer <> nil then
    FTimer.Enabled := False;
end;

procedure THbAnimationScheduler.StepForTest(ARawDeltaMs: Double);
var
  DeltaMs: Double;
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
        Slot.Callback(DeltaMs);
    end;
  finally
    Dec(FDispatchDepth);
    if FDispatchDepth = 0 then
    begin
      CompactDeadSlots;
      if (ActiveCount = 0) and (FTimer <> nil) then
        FTimer.Enabled := False;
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

initialization

finalization
  THbAnimationScheduler.ReleaseInstance;
  THbGdiPlusScratchpad.ReleaseResources;

end.
