{ ============================================================================
  DeepBase.HB.Squircle - Continuous-Curvature Rounded Rect Path Generator (v3.1)

  Gate 0:
  1. 复用检查：现有最近邻是 VCL/DeepBase.VCL.HB.RenderInfra.pas:HbCreateRoundRectPath
     （GDI+ 圆弧四段拼圆角），经 actual read 核实无连续曲率超椭圆路径生成器。
  2. 不复用理由：需纯数学跨后端输出 MoveTo/LineTo/CubicTo 命令序列，同时供给
     Skia ISkPathBuilder 与 D2D ID2D1PathGeometry，并强制小尺寸防自交钳制。
  3. 落位：DeepBase/Core/DeepBase.HB.Squircle.pas（已登记入 DeepBaseCore.dpk）。
  ============================================================================ }

unit DeepBase.HB.Squircle;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.Math,
  System.Types;

const
  // PaintCode 逆向 iOS 连续曲率近似系数（非严格数学 G2，视觉无限接近苹果圆角）
  HB_SQUIRCLE_ENTRY_RATIO = 1.52866483;
  HB_SQUIRCLE_ICON_RATIO = 0.2237;

type
  THbPathCmdKind = (pcMoveTo, pcLineTo, pcCubicTo, pcClose);

  THbPathCmd = record
    Kind: THbPathCmdKind;
    P1: TPointF;
    P2: TPointF;
    P3: TPointF;
  end;

function HbClampSquircleRadius(AWidth, AHeight, ARadius: Single): Single;
function HbConcentricInnerRadius(AOuterRadius, APadding, AMinRadius: Single): Single;
function HbTruePillRadius(AWidth, AHeight: Single): Single;
function HbBuildSquircleCommands(const ARect: TRectF; ARadius: Single): TArray<THbPathCmd>;
function HbSampleSquirclePoints(const ARect: TRectF; ARadius: Single;
  AStepsPerCubic: Integer = 8): TArray<TPointF>;

implementation

function HbClampSquircleRadius(AWidth, AHeight, ARadius: Single): Single;
var
  MinSide, MaxR: Single;
begin
  if (AWidth <= 0.0) or (AHeight <= 0.0) or (ARadius <= 0.0) then
    Exit(0.0);
  MinSide := Min(AWidth, AHeight);
  MaxR := MinSide / (2.0 * HB_SQUIRCLE_ENTRY_RATIO);
  Result := Min(ARadius, MaxR);
end;

function HbConcentricInnerRadius(AOuterRadius, APadding, AMinRadius: Single): Single;
begin
  Result := Max(AMinRadius, AOuterRadius - Max(0.0, APadding));
end;

function HbTruePillRadius(AWidth, AHeight: Single): Single;
begin
  if (AWidth <= 0.0) or (AHeight <= 0.0) then
    Exit(0.0);
  Result := Min(AWidth, AHeight) * 0.5;
end;

function MakeCmd(AKind: THbPathCmdKind; X1, Y1: Single;
  X2: Single = 0.0; Y2: Single = 0.0; X3: Single = 0.0; Y3: Single = 0.0): THbPathCmd;
begin
  Result.Kind := AKind;
  Result.P1 := PointF(X1, Y1);
  Result.P2 := PointF(X2, Y2);
  Result.P3 := PointF(X3, Y3);
end;

function HbBuildSquircleCommands(const ARect: TRectF; ARadius: Single): TArray<THbPathCmd>;
const
  K0 = 1.52866483;
  C1 = 1.08849296;
  C2 = 0.86840694;
  E1 = 0.63149399;
  E2 = 0.07491100;
  M1 = 0.37282392;
  M2 = 0.16905998;
var
  L, T, Rgt, Bot, W, H, R: Single;
  Idx: Integer;
begin
  L := ARect.Left;
  T := ARect.Top;
  Rgt := ARect.Right;
  Bot := ARect.Bottom;
  W := Rgt - L;
  H := Bot - T;
  if (W <= 0.0) or (H <= 0.0) then
    Exit(nil);

  R := HbClampSquircleRadius(W, H, ARadius);
  if R < 0.25 then
  begin
    SetLength(Result, 5);
    Result[0] := MakeCmd(pcMoveTo, L, T);
    Result[1] := MakeCmd(pcLineTo, Rgt, T);
    Result[2] := MakeCmd(pcLineTo, Rgt, Bot);
    Result[3] := MakeCmd(pcLineTo, L, Bot);
    Result[4] := MakeCmd(pcClose, 0, 0);
    Exit;
  end;

  // 起点位于顶边靠右 (Rgt - K0*R, T)，顺时针绕 4 角各 3 段三次贝塞尔曲线
  SetLength(Result, 18);
  Idx := 0;
  Result[Idx] := MakeCmd(pcMoveTo, Rgt - K0 * R, T); Inc(Idx);

  // 右上角（基准 (Rgt, T)，dx = -*R, dy = +*R）
  Result[Idx] := MakeCmd(pcCubicTo,
    Rgt - C1 * R, T,
    Rgt - C2 * R, T,
    Rgt - E1 * R, T + E2 * R); Inc(Idx);
  Result[Idx] := MakeCmd(pcCubicTo,
    Rgt - M1 * R, T + M2 * R,
    Rgt - M2 * R, T + M1 * R,
    Rgt - E2 * R, T + E1 * R); Inc(Idx);
  Result[Idx] := MakeCmd(pcCubicTo,
    Rgt, T + C2 * R,
    Rgt, T + C1 * R,
    Rgt, T + K0 * R); Inc(Idx);

  // 右边 -> 右下角（基准 (Rgt, Bot)，dx = -*R, dy = -*R）
  Result[Idx] := MakeCmd(pcLineTo, Rgt, Bot - K0 * R); Inc(Idx);
  Result[Idx] := MakeCmd(pcCubicTo,
    Rgt, Bot - C1 * R,
    Rgt, Bot - C2 * R,
    Rgt - E2 * R, Bot - E1 * R); Inc(Idx);
  Result[Idx] := MakeCmd(pcCubicTo,
    Rgt - M2 * R, Bot - M1 * R,
    Rgt - M1 * R, Bot - M2 * R,
    Rgt - E1 * R, Bot - E2 * R); Inc(Idx);
  Result[Idx] := MakeCmd(pcCubicTo,
    Rgt - C2 * R, Bot,
    Rgt - C1 * R, Bot,
    Rgt - K0 * R, Bot); Inc(Idx);

  // 底边 -> 左下角（基准 (L, Bot)，dx = +*R, dy = -*R）
  Result[Idx] := MakeCmd(pcLineTo, L + K0 * R, Bot); Inc(Idx);
  Result[Idx] := MakeCmd(pcCubicTo,
    L + C1 * R, Bot,
    L + C2 * R, Bot,
    L + E1 * R, Bot - E2 * R); Inc(Idx);
  Result[Idx] := MakeCmd(pcCubicTo,
    L + M1 * R, Bot - M2 * R,
    L + M2 * R, Bot - M1 * R,
    L + E2 * R, Bot - E1 * R); Inc(Idx);
  Result[Idx] := MakeCmd(pcCubicTo,
    L, Bot - C2 * R,
    L, Bot - C1 * R,
    L, Bot - K0 * R); Inc(Idx);

  // 左边 -> 左上角（基准 (L, T)，dx = +*R, dy = +*R）
  Result[Idx] := MakeCmd(pcLineTo, L, T + K0 * R); Inc(Idx);
  Result[Idx] := MakeCmd(pcCubicTo,
    L, T + C1 * R,
    L, T + C2 * R,
    L + E2 * R, T + E1 * R); Inc(Idx);
  Result[Idx] := MakeCmd(pcCubicTo,
    L + M2 * R, T + M1 * R,
    L + M1 * R, T + M2 * R,
    L + E1 * R, T + E2 * R); Inc(Idx);
  Result[Idx] := MakeCmd(pcCubicTo,
    L + C2 * R, T,
    L + C1 * R, T,
    L + K0 * R, T); Inc(Idx);

  // 回到顶边起点
  Result[Idx] := MakeCmd(pcLineTo, Rgt - K0 * R, T); Inc(Idx);
  Result[Idx] := MakeCmd(pcClose, 0, 0);
end;

function EvalCubic(const P0, P1, P2, P3: TPointF; T: Single): TPointF;
var
  U, U2, U3, T2, T3: Single;
begin
  U := 1.0 - T;
  U2 := U * U;
  U3 := U2 * U;
  T2 := T * T;
  T3 := T2 * T;
  Result.X := U3 * P0.X + 3.0 * U2 * T * P1.X + 3.0 * U * T2 * P2.X + T3 * P3.X;
  Result.Y := U3 * P0.Y + 3.0 * U2 * T * P1.Y + 3.0 * U * T2 * P2.Y + T3 * P3.Y;
end;

function HbSampleSquirclePoints(const ARect: TRectF; ARadius: Single;
  AStepsPerCubic: Integer): TArray<TPointF>;
var
  Cmds: TArray<THbPathCmd>;
  Cur: TPointF;
  Count, I, S: Integer;
begin
  if AStepsPerCubic < 1 then
    AStepsPerCubic := 1;
  Cmds := HbBuildSquircleCommands(ARect, ARadius);
  if Length(Cmds) = 0 then
    Exit(nil);

  Count := 0;
  SetLength(Result, Length(Cmds) * AStepsPerCubic + 1);
  Cur := PointF(0, 0);

  for I := 0 to High(Cmds) do
  begin
    case Cmds[I].Kind of
      pcMoveTo:
        begin
          Cur := Cmds[I].P1;
          Result[Count] := Cur;
          Inc(Count);
        end;
      pcLineTo:
        begin
          Cur := Cmds[I].P1;
          Result[Count] := Cur;
          Inc(Count);
        end;
      pcCubicTo:
        begin
          for S := 1 to AStepsPerCubic do
          begin
            Result[Count] := EvalCubic(Cur, Cmds[I].P1, Cmds[I].P2, Cmds[I].P3,
              S / AStepsPerCubic);
            Inc(Count);
          end;
          Cur := Cmds[I].P3;
        end;
      pcClose:
        ;
    end;
  end;
  SetLength(Result, Count);
end;

end.
