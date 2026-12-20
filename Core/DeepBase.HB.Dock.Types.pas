{ ============================================================================
  DeepBase.HB.Dock.Types - Docking, Monitor Guard & Panel Content Contracts

  Version: 2.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Contracts for Dock layout, THbMonitorGuardMath (shared by D1/D3/D4/D4b),
               panel content lifecycle, subscription bag, and window proportions.
  ============================================================================ }

unit DeepBase.HB.Dock.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.Math,
  System.Generics.Collections;

type
  /// <summary>
  /// Docking position inside a host site.
  /// </summary>
  THbDockPosition = (
    dpLeft,
    dpRight,
    dpTop,
    dpBottom,
    dpCenterTab,
    dpFloatWindow
  );

  THbDockPositions = set of THbDockPosition;

  /// <summary>
  /// Visual compass zones for magnetic drag-docking.
  /// </summary>
  THbDockGuideZone = (
    dgzNone,
    dgzLeft,
    dgzRight,
    dgzTop,
    dgzBottom,
    dgzCenterTab
  );

  /// <summary>
  /// Window proportional anchoring descriptor for multi-monitor consistency.
  /// </summary>
  THbWindowProportion = record
    WidthRatio: Single;       // e.g. 0.65 (65% of workarea width)
    HeightRatio: Single;      // e.g. 0.75 (75% of workarea height)
    LockAspectRatio: Boolean; // True: locks AspectRatio
    AspectRatio: Single;      // e.g. 16.0 / 10.0
    MinWidthPx: Integer;      // Minimum width safeguard (e.g. 960)
    MinHeightPx: Integer;     // Minimum height safeguard (e.g. 600)
  end;

  /// <summary>
  /// Anchor/saved placement relative to target monitor workarea in 96-DPI logical DIPs
  /// so cross-DPI and monitor-topology recovery stays invariant.
  /// </summary>
  THbMonitorPlacement = record
    MonitorId: string;
    RelLeftDip: Single;
    RelTopDip: Single;
    WidthDip: Single;
    HeightDip: Single;
    SavedDPI: Integer;
    class function DefaultPlacement: THbMonitorPlacement; static;
  end;

  /// <summary>
  /// Snapshot of a physical monitor's geometry and DPI for pure-function placement math.
  /// </summary>
  THbMonitorWorkareaInfo = record
    MonitorId: string;
    BoundsRect: TRect;
    WorkareaRect: TRect;
    DPI: Integer;
    IsPrimary: Boolean;
  end;

  /// <summary>
  /// Pure monitor math shared by D1 layout validation, D3 floating/window guard,
  /// D4 tray flyout, and D4b splash/toast stack to ensure one clamping truth.
  /// </summary>
  THbMonitorGuardMath = record
    class function TitleBarVisibleArea(const AWindowRect, AWorkarea: TRect;
      ATitleHeightPx: Integer): Integer; static;
    class function IsTitleBarSufficientlyVisible(const AWindowRect: TRect;
      const AMonitors: TArray<THbMonitorWorkareaInfo>;
      ATitleHeightPx: Integer; AMinVisiblePxWidth: Integer = 48;
      AMinVisiblePxHeight: Integer = 16): Boolean; static;
    class function SelectTargetMonitor(const AWindowRect: TRect;
      const AMonitors: TArray<THbMonitorWorkareaInfo>;
      const APreferredMonitorId: string = ''): Integer; static;
    class function ClampWindowToWorkarea(const AWindowRect, AWorkarea: TRect;
      ATargetDPI: Integer; ATitleHeightDip: Single = 32.0;
      AMaxWorkareaRatio: Single = 0.92; AMinVisibleWidthDip: Single = 64.0;
      AFullInside: Boolean = False): TRect; static;
    class function ClampOverlayToWorkarea(const ACandidateRect, AWorkarea: TRect;
      ATargetDPI: Integer; AMarginDip: Single = 8.0): TRect; static;
    class function ResolveGridAnchorRect(const AWorkarea: TRect;
      AHAlign, AVAlign, AWidthPx, AHeightPx, AMarginPx: Integer): TRect; static;
    class function ResolveNonOverlappingRect(const ACandidate, ABaseRect, AWorkarea: TRect;
      AGrowsUp, APreferLeftFirst: Boolean; const AObstacles: TArray<TRect>;
      ADPI: Integer; AGapDip: Single = 10.0; AMarginDip: Single = 8.0): TRect; static;
    class function CaptureRelativePlacement(const AWindowRect: TRect;
      const AMonitor: THbMonitorWorkareaInfo): THbMonitorPlacement; static;
    class function ResolveRelativePlacement(const APlacement: THbMonitorPlacement;
      const AMonitors: TArray<THbMonitorWorkareaInfo>;
      AMaxWorkareaRatio: Single = 0.92): TRect; static;
  end;

  THbDockPanelLifecycleState = (
    dplsCreated,
    dplsAttached,
    dplsHidden,
    dplsClosing,
    dplsDisposed,
    dplsFaulted
  );

  THbDockPanelOwnership = (dpoCallerOwned, dpoHostOwned);

  THbDockUnsubscribeProc = reference to procedure;

  /// <summary>
  /// Tracks theme/animation/i18n/worker subscriptions so Dispose releases every listener
  /// deterministically before HWND teardown.
  /// </summary>
  IHbDockSubscriptionBag = interface
    ['{D7E2B6C1-4B8F-49A2-8D90-63A5A1E4F201}']
    procedure Add(const AUnsubscribe: THbDockUnsubscribeProc);
    procedure DisposeAll;
    function Count: Integer;
  end;

  THbDockSubscriptionBag = class(TInterfacedObject, IHbDockSubscriptionBag)
  private
    FItems: TList<THbDockUnsubscribeProc>;
    FDisposed: Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Add(const AUnsubscribe: THbDockUnsubscribeProc);
    procedure DisposeAll;
    function Count: Integer;
  end;

  /// <summary>
  /// Panel content lifecycle contract. VCL Reparent may recreate child HWNDs, but Delphi
  /// objects and logical state MUST survive surface transitions without rebuilding business objects.
  /// OnDispose is guaranteed to execute on the main thread.
  /// </summary>
  IHbDockPanelContent = interface
    ['{A41E92F8-2C6D-4D7E-9F1B-8E4C72D15390}']
    function GetInstanceId: string;
    function GetTitle: string;
    procedure OnAttached(const ASiteOrForm: TObject; const ASubscriptions: IHbDockSubscriptionBag);
    procedure OnBeforeReparent(ANewSurface: THbDockPosition);
    procedure OnAfterReparent(ANewSurface: THbDockPosition);
    procedure OnBeforeClose(var ACanClose: Boolean);
    procedure OnClosed;
    procedure OnDispose;
  end;

  THbDockPanelClosingEvent = procedure(Sender: TObject; var CanClose: Boolean) of object;
  THbDockPanelFaultEvent = procedure(Sender: TObject; const AInstanceId, AStep: string; AException: Exception) of object;

implementation

function IntersectArea(const A, B: TRect): Int64;
var
  L, T, R, Bt: Integer;
begin
  L := Max(A.Left, B.Left);
  T := Max(A.Top, B.Top);
  R := Min(A.Right, B.Right);
  Bt := Min(A.Bottom, B.Bottom);
  if (R <= L) or (Bt <= T) then
    Result := 0
  else
    Result := Int64(R - L) * Int64(Bt - T);
end;

function DistanceSquaredToRect(const Pt: TPoint; const R: TRect): Int64;
var
  Dx, Dy: Int64;
begin
  if Pt.X < R.Left then
    Dx := R.Left - Pt.X
  else if Pt.X > R.Right then
    Dx := Pt.X - R.Right
  else
    Dx := 0;

  if Pt.Y < R.Top then
    Dy := R.Top - Pt.Y
  else if Pt.Y > R.Bottom then
    Dy := Pt.Y - R.Bottom
  else
    Dy := 0;

  Result := Dx * Dx + Dy * Dy;
end;

{ THbMonitorPlacement }

class function THbMonitorPlacement.DefaultPlacement: THbMonitorPlacement;
begin
  Result := Default(THbMonitorPlacement);
  Result.RelLeftDip := 80.0;
  Result.RelTopDip := 80.0;
  Result.WidthDip := 460.0;
  Result.HeightDip := 340.0;
  Result.SavedDPI := 96;
end;

{ THbMonitorGuardMath }

class function THbMonitorGuardMath.TitleBarVisibleArea(const AWindowRect, AWorkarea: TRect;
  ATitleHeightPx: Integer): Integer;
var
  TitleRect: TRect;
  L, T, R, B: Integer;
begin
  if (AWindowRect.Width <= 0) or (AWindowRect.Height <= 0) then
    Exit(0);
  if ATitleHeightPx < 1 then
    ATitleHeightPx := 1;
  TitleRect := Rect(
    AWindowRect.Left,
    AWindowRect.Top,
    AWindowRect.Right,
    Min(AWindowRect.Bottom, AWindowRect.Top + ATitleHeightPx)
  );
  L := Max(TitleRect.Left, AWorkarea.Left);
  T := Max(TitleRect.Top, AWorkarea.Top);
  R := Min(TitleRect.Right, AWorkarea.Right);
  B := Min(TitleRect.Bottom, AWorkarea.Bottom);
  if (R <= L) or (B <= T) then
    Result := 0
  else
    Result := (R - L) * (B - T);
end;

class function THbMonitorGuardMath.IsTitleBarSufficientlyVisible(const AWindowRect: TRect;
  const AMonitors: TArray<THbMonitorWorkareaInfo>; ATitleHeightPx: Integer;
  AMinVisiblePxWidth: Integer; AMinVisiblePxHeight: Integer): Boolean;
var
  I: Integer;
  TitleRect: TRect;
  L, T, R, B: Integer;
  ReqW, ReqH: Integer;
begin
  Result := False;
  if (Length(AMonitors) = 0) or (AWindowRect.Width <= 0) or (AWindowRect.Height <= 0) then
    Exit(False);

  if ATitleHeightPx < 1 then
    ATitleHeightPx := 32;
  TitleRect := Rect(
    AWindowRect.Left,
    AWindowRect.Top,
    AWindowRect.Right,
    Min(AWindowRect.Bottom, AWindowRect.Top + ATitleHeightPx)
  );
  ReqW := Min(Max(1, AMinVisiblePxWidth), AWindowRect.Width);
  ReqH := Min(Max(1, AMinVisiblePxHeight), TitleRect.Height);

  for I := 0 to High(AMonitors) do
  begin
    L := Max(TitleRect.Left, AMonitors[I].WorkareaRect.Left);
    T := Max(TitleRect.Top, AMonitors[I].WorkareaRect.Top);
    R := Min(TitleRect.Right, AMonitors[I].WorkareaRect.Right);
    B := Min(TitleRect.Bottom, AMonitors[I].WorkareaRect.Bottom);
    if ((R - L) >= ReqW) and ((B - T) >= ReqH) then
      Exit(True);
  end;
end;

class function THbMonitorGuardMath.SelectTargetMonitor(const AWindowRect: TRect;
  const AMonitors: TArray<THbMonitorWorkareaInfo>; const APreferredMonitorId: string): Integer;
var
  I: Integer;
  BestArea, Area: Int64;
  BestDist, Dist: Int64;
  CenterPt: TPoint;
begin
  Result := -1;
  if Length(AMonitors) = 0 then
    Exit;

  // Prefer the monitor containing the largest intersection area (matches MonitorFromRect nearest semantics).
  BestArea := 0;
  for I := 0 to High(AMonitors) do
  begin
    Area := IntersectArea(AWindowRect, AMonitors[I].BoundsRect);
    if Area > BestArea then
    begin
      BestArea := Area;
      Result := I;
    end;
  end;
  if Result >= 0 then
    Exit;

  // Window is completely off all monitors: honor preferred monitor ID if still connected.
  if APreferredMonitorId <> '' then
  begin
    for I := 0 to High(AMonitors) do
      if SameText(AMonitors[I].MonitorId, APreferredMonitorId) then
        Exit(I);
  end;

  CenterPt := Point(
    AWindowRect.Left + AWindowRect.Width div 2,
    AWindowRect.Top + AWindowRect.Height div 2
  );
  BestDist := High(Int64);
  Result := 0;
  for I := 0 to High(AMonitors) do
  begin
    Dist := DistanceSquaredToRect(CenterPt, AMonitors[I].WorkareaRect);
    if (Dist < BestDist) or ((Dist = BestDist) and AMonitors[I].IsPrimary) then
    begin
      BestDist := Dist;
      Result := I;
    end;
  end;
end;

class function THbMonitorGuardMath.ClampWindowToWorkarea(const AWindowRect, AWorkarea: TRect;
  ATargetDPI: Integer; ATitleHeightDip: Single; AMaxWorkareaRatio: Single;
  AMinVisibleWidthDip: Single; AFullInside: Boolean): TRect;
var
  Scale: Single;
  W, H, MaxW, MaxH, MinW, MinH: Integer;
  TitleH, MinVisW: Integer;
  L, T: Integer;
  HasEnoughOverlapX: Boolean;
begin
  if (AWorkarea.Width <= 0) or (AWorkarea.Height <= 0) then
    Exit(AWindowRect);

  if ATargetDPI <= 0 then
    ATargetDPI := 96;
  Scale := ATargetDPI / 96.0;

  MinW := Min(AWorkarea.Width, Max(64, Round(80.0 * Scale)));
  MinH := Min(AWorkarea.Height, Max(28, Round(28.0 * Scale)));
  if (AMaxWorkareaRatio > 0.0) and (AMaxWorkareaRatio <= 1.0) then
  begin
    MaxW := Max(MinW, Round(AWorkarea.Width * AMaxWorkareaRatio));
    MaxH := Max(MinH, Round(AWorkarea.Height * AMaxWorkareaRatio));
  end
  else
  begin
    MaxW := AWorkarea.Width;
    MaxH := AWorkarea.Height;
  end;

  W := EnsureRange(AWindowRect.Width, MinW, Min(AWorkarea.Width, MaxW));
  H := EnsureRange(AWindowRect.Height, MinH, Min(AWorkarea.Height, MaxH));

  TitleH := Min(H, Max(16, Round(Max(16.0, ATitleHeightDip) * Scale)));
  MinVisW := Min(W, Max(24, Round(Max(24.0, AMinVisibleWidthDip) * Scale)));

  L := AWindowRect.Left;
  T := AWindowRect.Top;

  if AFullInside then
  begin
    L := EnsureRange(L, AWorkarea.Left, Max(AWorkarea.Left, AWorkarea.Right - W));
    T := EnsureRange(T, AWorkarea.Top, Max(AWorkarea.Top, AWorkarea.Bottom - H));
  end
  else
  begin
    // Keep enough horizontal titlebar grip inside the workarea, or pull completely inside if off-screen.
    HasEnoughOverlapX := (Min(L + W, AWorkarea.Right) - Max(L, AWorkarea.Left)) >= MinVisW;
    if not HasEnoughOverlapX then
      L := EnsureRange(L, AWorkarea.Left, Max(AWorkarea.Left, AWorkarea.Right - W))
    else
      L := EnsureRange(L, AWorkarea.Left - W + MinVisW, AWorkarea.Right - MinVisW);

    // Never allow the titlebar above Workarea.Top or below Workarea.Bottom - TitleH.
    if (T < AWorkarea.Top) or (T + TitleH > AWorkarea.Bottom) then
      T := EnsureRange(T, AWorkarea.Top, Max(AWorkarea.Top, AWorkarea.Bottom - H));
  end;

  Result := Rect(L, T, L + W, T + H);
end;

class function THbMonitorGuardMath.ClampOverlayToWorkarea(const ACandidateRect, AWorkarea: TRect;
  ATargetDPI: Integer; AMarginDip: Single): TRect;
var
  Scale: Single;
  MarginPx: Integer;
  W, H, L, T: Integer;
  SafeLeft, SafeTop, SafeRight, SafeBottom: Integer;
begin
  if (AWorkarea.Width <= 0) or (AWorkarea.Height <= 0) then
    Exit(ACandidateRect);

  if ATargetDPI <= 0 then
    ATargetDPI := 96;
  Scale := ATargetDPI / 96.0;
  MarginPx := Max(0, Round(AMarginDip * Scale));
  if MarginPx * 2 >= AWorkarea.Width then
    MarginPx := 0;
  if MarginPx * 2 >= AWorkarea.Height then
    MarginPx := 0;

  SafeLeft := AWorkarea.Left + MarginPx;
  SafeTop := AWorkarea.Top + MarginPx;
  SafeRight := AWorkarea.Right - MarginPx;
  SafeBottom := AWorkarea.Bottom - MarginPx;

  W := EnsureRange(ACandidateRect.Width, 1, Max(1, SafeRight - SafeLeft));
  H := EnsureRange(ACandidateRect.Height, 1, Max(1, SafeBottom - SafeTop));

  L := EnsureRange(ACandidateRect.Left, SafeLeft, Max(SafeLeft, SafeRight - W));
  T := EnsureRange(ACandidateRect.Top, SafeTop, Max(SafeTop, SafeBottom - H));

  Result := Rect(L, T, L + W, T + H);
end;

class function THbMonitorGuardMath.ResolveGridAnchorRect(const AWorkarea: TRect;
  AHAlign, AVAlign, AWidthPx, AHeightPx, AMarginPx: Integer): TRect;
var
  LWorkW, LWorkH, LX, LY: Integer;
begin
  LWorkW := AWorkarea.Width;
  LWorkH := AWorkarea.Height;
  if AHAlign < 0 then
    LX := AWorkarea.Left + AMarginPx
  else if AHAlign > 0 then
    LX := AWorkarea.Right - AMarginPx - AWidthPx
  else
    LX := AWorkarea.Left + (LWorkW - AWidthPx) div 2;

  if AVAlign < 0 then
    LY := AWorkarea.Top + AMarginPx
  else if AVAlign > 0 then
    LY := AWorkarea.Bottom - AMarginPx - AHeightPx
  else
    LY := AWorkarea.Top + (LWorkH - AHeightPx) div 2;

  Result := Rect(LX, LY, LX + AWidthPx, LY + AHeightPx);
end;

class function THbMonitorGuardMath.ResolveNonOverlappingRect(const ACandidate, ABaseRect, AWorkarea: TRect;
  AGrowsUp, APreferLeftFirst: Boolean; const AObstacles: TArray<TRect>;
  ADPI: Integer; AGapDip, AMarginDip: Single): TRect;
var
  Scale: Single;
  GapPx, SepTolPx, ClampMarginPx, W, H: Integer;
  SafeLeft, SafeTop, SafeRight, SafeBottom: Integer;
  Obs: TArray<TRect>;
  Count, I, CIdx, Pass: Integer;
  BaseRect, Cand, Hit, BestRect: TRect;
  BaseLefts: array [0 .. 1] of Integer;
  ColOffsets: TArray<Integer>;

  function FitsSafe(const R: TRect): Boolean;
  begin
    Result := (R.Left >= SafeLeft) and (R.Top >= SafeTop) and
              (R.Right <= SafeRight) and (R.Bottom <= SafeBottom);
  end;

  function OverlapsObstacle(const R: TRect; out AHit: TRect): Boolean;
  var
    K: Integer;
    B: TRect;
  begin
    Result := False;
    AHit := TRect.Empty;
    for K := 0 to High(Obs) do
    begin
      B := Obs[K];
      if (R.Left < B.Right) and (R.Right > B.Left) and
         (R.Top < B.Bottom + SepTolPx) and (R.Bottom + SepTolPx > B.Top) then
      begin
        AHit := B;
        Exit(True);
      end;
    end;
  end;

  function TryVerticalScan(const AStart: TRect; AMoveUp: Boolean; out AOut: TRect): Boolean;
  var
    Step: Integer;
    Cur, HitRect: TRect;
  begin
    Cur := AStart;
    for Step := 0 to Length(Obs) + 2 do
    begin
      if not OverlapsObstacle(Cur, HitRect) then
      begin
        if not FitsSafe(Cur) then
          Exit(False);
        AOut := Cur;
        Exit(True);
      end;
      if AMoveUp then
        Cur.Top := HitRect.Top - GapPx - H
      else
        Cur.Top := HitRect.Bottom + GapPx;
      Cur.Bottom := Cur.Top + H;
      if (AMoveUp and (Cur.Top < SafeTop)) or
         ((not AMoveUp) and (Cur.Bottom > SafeBottom)) then
        Exit(False);
    end;
    Result := False;
  end;

  function ColumnEdgeX(ALeft, ARight: Integer; AWantLeft: Boolean): Integer;
  var
    K: Integer;
  begin
    if AWantLeft then Result := ALeft else Result := ARight;
    for K := 0 to High(Obs) do
      if (ALeft < Obs[K].Right) and (ARight > Obs[K].Left) then
      begin
        if AWantLeft and (Obs[K].Left < Result) then Result := Obs[K].Left
        else if (not AWantLeft) and (Obs[K].Right > Result) then Result := Obs[K].Right;
      end;
  end;

begin
  Result := ClampOverlayToWorkarea(ACandidate, AWorkarea, ADPI, AMarginDip);
  if Length(AObstacles) = 0 then
    Exit;

  if ADPI <= 0 then ADPI := 96;
  Scale := ADPI / 96.0;
  GapPx := Max(2, Round(AGapDip * Scale));
  SepTolPx := Max(1, GapPx - 2);
  ClampMarginPx := Max(0, Round(AMarginDip * Scale));
  if ClampMarginPx * 2 >= AWorkarea.Width then ClampMarginPx := 0;
  if ClampMarginPx * 2 >= AWorkarea.Height then ClampMarginPx := 0;
  SafeLeft := AWorkarea.Left + ClampMarginPx;
  SafeTop := AWorkarea.Top + ClampMarginPx;
  SafeRight := AWorkarea.Right - ClampMarginPx;
  SafeBottom := AWorkarea.Bottom - ClampMarginPx;
  W := Max(1, Result.Width);
  H := Max(1, Result.Height);

  SetLength(Obs, Length(AObstacles));
  Count := 0;
  for I := 0 to High(AObstacles) do
    if (not AObstacles[I].IsEmpty) and
       (AObstacles[I].Left < AWorkarea.Right) and (AObstacles[I].Right > AWorkarea.Left) and
       (AObstacles[I].Top < AWorkarea.Bottom) and (AObstacles[I].Bottom > AWorkarea.Top) then
    begin
      Obs[Count] := AObstacles[I];
      Inc(Count);
    end;
  SetLength(Obs, Count);
  if (Count = 0) or (not OverlapsObstacle(Result, Hit)) then
    Exit;

  BaseRect := ClampOverlayToWorkarea(ABaseRect, AWorkarea, ADPI, AMarginDip);
  if TryVerticalScan(Result, AGrowsUp, BestRect) then Exit(BestRect);
  if TryVerticalScan(Result, not AGrowsUp, BestRect) then Exit(BestRect);
  if TryVerticalScan(BaseRect, AGrowsUp, BestRect) then Exit(BestRect);
  if TryVerticalScan(BaseRect, not AGrowsUp, BestRect) then Exit(BestRect);

  ColOffsets := TArray<Integer>.Create(1, 2);
  if APreferLeftFirst then
  begin
    BaseLefts[0] := ColumnEdgeX(BaseRect.Left, BaseRect.Right, True) - GapPx - W;
    BaseLefts[1] := ColumnEdgeX(BaseRect.Left, BaseRect.Right, False) + GapPx;
  end
  else
  begin
    BaseLefts[0] := ColumnEdgeX(BaseRect.Left, BaseRect.Right, False) + GapPx;
    BaseLefts[1] := ColumnEdgeX(BaseRect.Left, BaseRect.Right, True) - GapPx - W;
  end;
  for CIdx := 0 to High(ColOffsets) do
    for Pass := 0 to 1 do
    begin
      if (Pass = 0) = APreferLeftFirst then
        Cand.Left := BaseLefts[Pass] - (ColOffsets[CIdx] - 1) * (W + GapPx)
      else
        Cand.Left := BaseLefts[Pass] + (ColOffsets[CIdx] - 1) * (W + GapPx);
      Cand.Right := Cand.Left + W;
      Cand.Top := BaseRect.Top;
      Cand.Bottom := BaseRect.Bottom;
      if (Cand.Left >= SafeLeft) and (Cand.Right <= SafeRight) then
      begin
        if TryVerticalScan(Cand, AGrowsUp, BestRect) then Exit(BestRect);
        if TryVerticalScan(Cand, not AGrowsUp, BestRect) then Exit(BestRect);
      end;
    end;
end;

class function THbMonitorGuardMath.CaptureRelativePlacement(const AWindowRect: TRect;
  const AMonitor: THbMonitorWorkareaInfo): THbMonitorPlacement;
var
  Scale: Single;
  DPI: Integer;
begin
  DPI := Max(96, AMonitor.DPI);
  Scale := DPI / 96.0;
  Result.MonitorId := AMonitor.MonitorId;
  Result.RelLeftDip := (AWindowRect.Left - AMonitor.WorkareaRect.Left) / Scale;
  Result.RelTopDip := (AWindowRect.Top - AMonitor.WorkareaRect.Top) / Scale;
  Result.WidthDip := Max(80.0, AWindowRect.Width / Scale);
  Result.HeightDip := Max(28.0, AWindowRect.Height / Scale);
  Result.SavedDPI := DPI;
end;


class function THbMonitorGuardMath.ResolveRelativePlacement(const APlacement: THbMonitorPlacement;
  const AMonitors: TArray<THbMonitorWorkareaInfo>; AMaxWorkareaRatio: Single): TRect;
var
  I, TargetIdx: Integer;
  TargetMon: THbMonitorWorkareaInfo;
  Scale: Single;
  TargetDPI: Integer;
  W, H, L, T: Integer;
begin
  if Length(AMonitors) = 0 then
  begin
    TargetDPI := Max(96, APlacement.SavedDPI);
    Scale := TargetDPI / 96.0;
    Exit(Rect(
      Round(APlacement.RelLeftDip * Scale),
      Round(APlacement.RelTopDip * Scale),
      Round((APlacement.RelLeftDip + Max(80.0, APlacement.WidthDip)) * Scale),
      Round((APlacement.RelTopDip + Max(28.0, APlacement.HeightDip)) * Scale)
    ));
  end;

  TargetIdx := -1;
  if APlacement.MonitorId <> '' then
  begin
    for I := 0 to High(AMonitors) do
      if SameText(AMonitors[I].MonitorId, APlacement.MonitorId) then
      begin
        TargetIdx := I;
        Break;
      end;
  end;

  if TargetIdx < 0 then
  begin
    TargetIdx := 0;
    for I := 0 to High(AMonitors) do
      if AMonitors[I].IsPrimary then
      begin
        TargetIdx := I;
        Break;
      end;
  end;

  TargetMon := AMonitors[TargetIdx];
  TargetDPI := Max(96, TargetMon.DPI);
  Scale := TargetDPI / 96.0;

  W := Round(Max(80.0, APlacement.WidthDip) * Scale);
  H := Round(Max(28.0, APlacement.HeightDip) * Scale);
  L := TargetMon.WorkareaRect.Left + Round(APlacement.RelLeftDip * Scale);
  T := TargetMon.WorkareaRect.Top + Round(APlacement.RelTopDip * Scale);

  Result := ClampWindowToWorkarea(
    Rect(L, T, L + W, T + H),
    TargetMon.WorkareaRect,
    TargetDPI,
    32.0,
    AMaxWorkareaRatio,
    64.0,
    True
  );
end;

{ THbDockSubscriptionBag }

constructor THbDockSubscriptionBag.Create;
begin
  inherited Create;
  FItems := TList<THbDockUnsubscribeProc>.Create;
  FDisposed := False;
end;

destructor THbDockSubscriptionBag.Destroy;
begin
  DisposeAll;
  FItems.Free;
  inherited Destroy;
end;

procedure THbDockSubscriptionBag.Add(const AUnsubscribe: THbDockUnsubscribeProc);
begin
  if not Assigned(AUnsubscribe) then
    Exit;
  if FDisposed then
  begin
    // Run immediately if already disposed so late callers never leak subscriptions.
    AUnsubscribe();
    Exit;
  end;
  FItems.Add(AUnsubscribe);
end;

procedure THbDockSubscriptionBag.DisposeAll;
var
  I: Integer;
  Item: THbDockUnsubscribeProc;
begin
  if FDisposed then
    Exit;
  FDisposed := True;
  for I := FItems.Count - 1 downto 0 do
  begin
    Item := FItems[I];
    FItems[I] := nil;
    if Assigned(Item) then
    begin
      try
        Item();
      except
        // Isolate individual unsubscribe failures so remaining listeners still release.
      end;
    end;
  end;
  FItems.Clear;
end;

function THbDockSubscriptionBag.Count: Integer;
begin
  Result := FItems.Count;
end;

end.
