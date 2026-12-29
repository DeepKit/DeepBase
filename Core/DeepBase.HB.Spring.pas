{ ============================================================================
  DeepBase.HB.Spring - Analytical Damped Spring Solver (v3.1)

  Gate 0:
  1. 复用检查：现有最近邻是 VCL/DeepBase.VCL.HB.RenderInfra.pas:THbAnimationScheduler
     （基于 TTimer 线性增量推进），经 actual read 核实无解析弹簧求解器。
  2. 不复用理由：纯数学弹簧需无 VCL 依赖、可放 Core 接受 DUnitX/CLI 黄金向量单测，
     并支持欠阻尼/临界阻尼/过阻尼闭式解析解、高速率截断、连续 2 帧静止收敛停钟。
  3. 落位：DeepBase/Core/DeepBase.HB.Spring.pas（已登记入 DeepBaseCore.dpk）。
  ============================================================================ }

unit DeepBase.HB.Spring;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.Math;

type
  THbSpringParams = record
    ResponseSec: Double;
    DampingRatio: Double;
    class function Create(AResponseSec, ADampingRatio: Double): THbSpringParams; static;
    class function PresetPress: THbSpringParams; static;
    class function PresetHover: THbSpringParams; static;
    class function PresetSegmented: THbSpringParams; static;
    class function PresetIsland: THbSpringParams; static;
    class function PresetCapsule: THbSpringParams; static;
  end;

  THbSpring1D = record
    Position: Double;
    Velocity: Double;
    Target: Double;
    Params: THbSpringParams;
    SettledFrames: Integer;
    Active: Boolean;
    procedure Reset(AValue: Double);
    procedure SetTarget(ATarget: Double; const AParams: THbSpringParams;
      AReduceMotion: Boolean = False); overload;
    procedure SetTarget(ATarget: Double; AReduceMotion: Boolean = False); overload;
    procedure SnapToTarget;
    { 返回 True 表示仍在运动（需继续出帧）；返回 False 表示连续 2 帧收敛已停表 }
    function Step(ADtSec: Double; AReduceMotion: Boolean = False;
      APosEpsilon: Double = 0.25; AVelEpsilon: Double = 2.0): Boolean;
  end;

  THbSpring2D = record
    X: THbSpring1D;
    Y: THbSpring1D;
    procedure Reset(AX, AY: Double);
    procedure SetTarget(AX, AY: Double; const AParams: THbSpringParams;
      AReduceMotion: Boolean = False);
    procedure SnapToTarget;
    function Step(ADtSec: Double; AReduceMotion: Boolean = False): Boolean;
  end;

  THbSpringRect = record
    Left: THbSpring1D;
    Top: THbSpring1D;
    Width: THbSpring1D;
    Height: THbSpring1D;
    procedure Reset(ALeft, ATop, AWidth, AHeight: Double);
    procedure SetTarget(ALeft, ATop, AWidth, AHeight: Double;
      const AParams: THbSpringParams; AReduceMotion: Boolean = False);
    procedure SnapToTarget;
    function Step(ADtSec: Double; AReduceMotion: Boolean = False): Boolean;
  end;

function HbSpringStepAnalytical(APosition, AVelocity, ATarget, ADtSec: Double;
  const AParams: THbSpringParams; AReduceMotion: Boolean;
  out ANewPos, ANewVel: Double): Boolean;

implementation

const
  HB_MAX_DT_SEC = 1.0 / 30.0;
  HB_MIN_RESPONSE_SEC = 0.02;
  HB_CRITICAL_EPS = 1.0E-4;
  HB_SETTLE_FRAMES_REQUIRED = 2;

{ THbSpringParams }

class function THbSpringParams.Create(AResponseSec, ADampingRatio: Double): THbSpringParams;
begin
  Result.ResponseSec := Max(HB_MIN_RESPONSE_SEC, AResponseSec);
  Result.DampingRatio := Max(0.05, ADampingRatio);
end;

class function THbSpringParams.PresetPress: THbSpringParams;
begin
  Result := Create(0.15, 0.90);
end;

class function THbSpringParams.PresetHover: THbSpringParams;
begin
  Result := Create(0.18, 1.00);
end;

class function THbSpringParams.PresetSegmented: THbSpringParams;
begin
  Result := Create(0.29, 0.85);
end;

class function THbSpringParams.PresetIsland: THbSpringParams;
begin
  Result := Create(0.40, 0.84);
end;

class function THbSpringParams.PresetCapsule: THbSpringParams;
begin
  Result := Create(0.40, 0.80);
end;

function HbSpringStepAnalytical(APosition, AVelocity, ATarget, ADtSec: Double;
  const AParams: THbSpringParams; AReduceMotion: Boolean;
  out ANewPos, ANewVel: Double): Boolean;
var
  Dt, Resp, Zeta, Omega, X0, V0: Double;
  OmegaD, Decay, CosT, SinT, A, B: Double;
  S, R1, R2, C1, C2, E1, E2: Double;
begin
  if IsNan(APosition) or IsInfinite(APosition) then
    APosition := ATarget;
  if IsNan(AVelocity) or IsInfinite(AVelocity) then
    AVelocity := 0.0;

  Dt := ADtSec;
  if IsNan(Dt) or (Dt <= 0.0) then
  begin
    ANewPos := APosition;
    ANewVel := AVelocity;
    Exit(True);
  end;
  if Dt > HB_MAX_DT_SEC then
    Dt := HB_MAX_DT_SEC;

  Resp := Max(HB_MIN_RESPONSE_SEC, AParams.ResponseSec);
  Zeta := Max(0.05, AParams.DampingRatio);

  if AReduceMotion then
  begin
    Zeta := 1.0;
    Resp := Resp * 0.5;
    if Resp <= 0.05 then
    begin
      ANewPos := ATarget;
      ANewVel := 0.0;
      Exit(False);
    end;
  end;

  Omega := (2.0 * Pi) / Resp;
  X0 := APosition - ATarget;
  V0 := AVelocity;

  if Abs(Zeta - 1.0) <= HB_CRITICAL_EPS then
  begin
    // 临界阻尼：x(t) = (x0 + (v0 + w*x0)*t) * exp(-w*t)
    Decay := Exp(-Omega * Dt);
    B := V0 + Omega * X0;
    ANewPos := ATarget + (X0 + B * Dt) * Decay;
    ANewVel := (V0 - B * Omega * Dt) * Decay;
  end
  else if Zeta < 1.0 then
  begin
    // 欠阻尼：保留速度，平滑回弹
    OmegaD := Omega * Sqrt(1.0 - Zeta * Zeta);
    Decay := Exp(-Zeta * Omega * Dt);
    A := X0;
    B := (V0 + Zeta * Omega * X0) / OmegaD;
    CosT := Cos(OmegaD * Dt);
    SinT := Sin(OmegaD * Dt);
    ANewPos := ATarget + Decay * (A * CosT + B * SinT);
    ANewVel := Decay * (
      (B * OmegaD - A * Zeta * Omega) * CosT -
      (A * OmegaD + B * Zeta * Omega) * SinT
    );
  end
  else
  begin
    // 过阻尼：双指数无超调
    S := Omega * Sqrt(Zeta * Zeta - 1.0);
    R1 := -Zeta * Omega + S;
    R2 := -Zeta * Omega - S;
    C1 := (V0 - R2 * X0) / (R1 - R2);
    C2 := X0 - C1;
    E1 := Exp(R1 * Dt);
    E2 := Exp(R2 * Dt);
    ANewPos := ATarget + C1 * E1 + C2 * E2;
    ANewVel := C1 * R1 * E1 + C2 * R2 * E2;
  end;

  if IsNan(ANewPos) or IsInfinite(ANewPos) or IsNan(ANewVel) or IsInfinite(ANewVel) then
  begin
    ANewPos := ATarget;
    ANewVel := 0.0;
    Exit(False);
  end;

  Result := True;
end;

{ THbSpring1D }

procedure THbSpring1D.Reset(AValue: Double);
begin
  Position := AValue;
  Target := AValue;
  Velocity := 0.0;
  SettledFrames := HB_SETTLE_FRAMES_REQUIRED;
  Active := False;
  if Params.ResponseSec < HB_MIN_RESPONSE_SEC then
    Params := THbSpringParams.PresetIsland;
end;

procedure THbSpring1D.SetTarget(ATarget: Double; const AParams: THbSpringParams;
  AReduceMotion: Boolean);
begin
  Params := AParams;
  SetTarget(ATarget, AReduceMotion);
end;

procedure THbSpring1D.SetTarget(ATarget: Double; AReduceMotion: Boolean);
begin
  if Params.ResponseSec < HB_MIN_RESPONSE_SEC then
    Params := THbSpringParams.PresetIsland;
  Target := ATarget;
  if AReduceMotion and ((Params.ResponseSec * 0.5) <= 0.05) then
  begin
    SnapToTarget;
    Exit;
  end;
  if (Abs(Position - Target) < 1.0E-4) and (Abs(Velocity) < 1.0E-3) then
  begin
    SnapToTarget;
    Exit;
  end;
  // 中途改目标时保留 Velocity，保证动量连续不生硬
  SettledFrames := 0;
  Active := True;
end;

procedure THbSpring1D.SnapToTarget;
begin
  Position := Target;
  Velocity := 0.0;
  SettledFrames := HB_SETTLE_FRAMES_REQUIRED;
  Active := False;
end;

function THbSpring1D.Step(ADtSec: Double; AReduceMotion: Boolean;
  APosEpsilon, AVelEpsilon: Double): Boolean;
var
  NextPos, NextVel: Double;
begin
  if not Active then
    Exit(False);

  if not HbSpringStepAnalytical(Position, Velocity, Target, ADtSec, Params,
    AReduceMotion, NextPos, NextVel) then
  begin
    SnapToTarget;
    Exit(False);
  end;

  Position := NextPos;
  Velocity := NextVel;

  if (Abs(Position - Target) < APosEpsilon) and (Abs(Velocity) < AVelEpsilon) then
  begin
    Inc(SettledFrames);
    if SettledFrames >= HB_SETTLE_FRAMES_REQUIRED then
    begin
      SnapToTarget;
      Exit(False);
    end;
  end
  else
    SettledFrames := 0;

  Result := True;
end;

{ THbSpring2D }

procedure THbSpring2D.Reset(AX, AY: Double);
begin
  X.Reset(AX);
  Y.Reset(AY);
end;

procedure THbSpring2D.SetTarget(AX, AY: Double; const AParams: THbSpringParams;
  AReduceMotion: Boolean);
begin
  X.SetTarget(AX, AParams, AReduceMotion);
  Y.SetTarget(AY, AParams, AReduceMotion);
end;

procedure THbSpring2D.SnapToTarget;
begin
  X.SnapToTarget;
  Y.SnapToTarget;
end;

function THbSpring2D.Step(ADtSec: Double; AReduceMotion: Boolean): Boolean;
var
  MX, MY: Boolean;
begin
  MX := X.Step(ADtSec, AReduceMotion);
  MY := Y.Step(ADtSec, AReduceMotion);
  Result := MX or MY;
end;

{ THbSpringRect }

procedure THbSpringRect.Reset(ALeft, ATop, AWidth, AHeight: Double);
begin
  Left.Reset(ALeft);
  Top.Reset(ATop);
  Width.Reset(AWidth);
  Height.Reset(AHeight);
end;

procedure THbSpringRect.SetTarget(ALeft, ATop, AWidth, AHeight: Double;
  const AParams: THbSpringParams; AReduceMotion: Boolean);
begin
  Left.SetTarget(ALeft, AParams, AReduceMotion);
  Top.SetTarget(ATop, AParams, AReduceMotion);
  Width.SetTarget(AWidth, AParams, AReduceMotion);
  Height.SetTarget(AHeight, AParams, AReduceMotion);
end;

procedure THbSpringRect.SnapToTarget;
begin
  Left.SnapToTarget;
  Top.SnapToTarget;
  Width.SnapToTarget;
  Height.SnapToTarget;
end;

function THbSpringRect.Step(ADtSec: Double; AReduceMotion: Boolean): Boolean;
var
  ML, MT, MW, MH: Boolean;
begin
  ML := Left.Step(ADtSec, AReduceMotion);
  MT := Top.Step(ADtSec, AReduceMotion);
  MW := Width.Step(ADtSec, AReduceMotion);
  MH := Height.Step(ADtSec, AReduceMotion);
  Result := ML or MT or MW or MH;
end;

end.
