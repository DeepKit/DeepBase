{ ============================================================================
  DeepBase.FMX.HB.Controls.Primitives - Shared HB FMX Base Control,
  Vector Icon Renderer, Alpha Helper, and Flex Layout Container.

  Belongs to: DeepBaseFMX (sibling unit of DeepBase.FMX.HB.Controls).
  ============================================================================ }

unit DeepBase.FMX.HB.Controls.Primitives;

interface

uses
  System.SysUtils,
  System.Classes,
  System.UITypes,
  System.Types,
  System.Math,
  System.DateUtils,
  System.Messaging,
  FMX.Types,
  FMX.Controls,
  FMX.Graphics,
  DeepBase.HB.Core,
  DeepBase.HB.Runtime,
  DeepBase.HB.Lifecycle,
  DeepBase.HB.StateSlot.Types,
  DeepBase.HB.Touchpoint.Types,
  DeepBase.HB.Touchpoint.Engine;

type
  THbControlState = (stNormal, stHover, stPressed, stDisabled, stFocused);
  THbFlexDirection = (fdHorizontal, fdVertical);
  THbLifecyclePhase = DeepBase.HB.Runtime.THbLifecyclePhase;
  EHbLifecycleViolation = DeepBase.HB.Runtime.EHbLifecycleViolation;
  THbLifecycleErrorEvent = procedure(Sender: TObject; const AStep: string; AException: Exception) of object;

  /// <summary>Abstract base class for all HB FMX vector-rendered controls.</summary>
  THbFmxControl = class(TControl, IHbTouchpoint)
  private
    FState: THbControlState;
    FThemeSubId: Integer;
    FLife: THbLifecycleState;
    FOnLifecycleError: THbLifecycleErrorEvent;
    procedure OnThemeChangedMessage(const Sender: TObject; const M: TMessage);
    function GetLifecyclePhase: THbLifecyclePhase;
    procedure SetLifecyclePhase(Value: THbLifecyclePhase);
    function GetTouchpointId: string;
    procedure SetTouchpointId(const Value: string);
    function GetSurfaceId: string;
    procedure SetSurfaceId(const Value: string);
    function GetIsDisposed: Boolean;
    function GetTargetState: string;
    procedure SetTargetState(const Value: string);
  protected
    FTouchpoint: IHbTouchpoint;
    procedure BindToken; virtual;
    procedure BindState; virtual;
    procedure AttachTouchpoint(const ATouchpoint: IHbTouchpoint); virtual;
    procedure Render; virtual;
    procedure EmitTelemetry; virtual;
    procedure HandleLifecycleError(const AStep: string; AException: Exception); virtual;
    procedure DoMouseEnter; override;
    procedure DoMouseLeave; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Single); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Single); override;
    procedure DoEnter; override;
    procedure DoExit; override;
    procedure Paint; override;
    procedure DrawHbControl(const Canvas: TCanvas; const ARect: TRectF; const Tokens: THbTokens); virtual; abstract;
    function GetEffectiveState: THbControlState; virtual;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure DoDispose; virtual;

    function GetID: string; virtual;
    function GetLevel: THbTouchpointLevel; virtual;
    function GetBeforeState: string; virtual;
    function GetAction: string; reintroduce; virtual;
    function GetAfterState: string; virtual;
    function GetMeasure: TMetricDefinition; virtual;
    function EmitEvidence: TTouchEvidence; virtual;
    procedure ExecuteNextAction; virtual;
    procedure ExecuteFallbackAction; virtual;
    procedure RecordTouchpoint(const AAction: string; ASuccess: Boolean;
      const AAfterState: string = ''; const AExitPos: string = ''; AErrorCode: Integer = 0); virtual;

    class procedure RegisterStateSlot(const AWorkOrder: string;
      const ASlot: IHbStateSlotProvider); static;
    property State: THbControlState read FState;
    property LifecyclePhase: THbLifecyclePhase read GetLifecyclePhase write SetLifecyclePhase;
    property Touchpoint: IHbTouchpoint read FTouchpoint write FTouchpoint;
    property TouchpointId: string read GetTouchpointId write SetTouchpointId;
    property SurfaceId: string read GetSurfaceId write SetSurfaceId;
    property TargetState: string read GetTargetState write SetTargetState;
    property IsDisposed: Boolean read GetIsDisposed;
    property OnLifecycleError: THbLifecycleErrorEvent read FOnLifecycleError write FOnLifecycleError;
  end;

  /// <summary>Gap/padding/direction/wrap automatic child layout container.</summary>
  THbFlexPanel = class(THbFmxControl)
  private
    FDirection: THbFlexDirection;
    FGap: Single;
    FWrap: Boolean;
    FContentPadding: Single;
    FAutoHeight: Boolean;
    FLayouting: Boolean;
    procedure SetDirection(const Value: THbFlexDirection);
    procedure SetGap(const Value: Single);
    procedure SetWrap(const Value: Boolean);
    procedure SetContentPadding(const Value: Single);
    procedure SetAutoHeight(const Value: Boolean);
  protected
    procedure DrawHbControl(const Canvas: TCanvas; const ARect: TRectF; const Tokens: THbTokens); override;
    procedure DoRealign; override;
    procedure Resize; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure Relayout;
  published
    property Align;
    property Anchors;
    property AutoHeight: Boolean read FAutoHeight write SetAutoHeight default False;
    property ContentPadding: Single read FContentPadding write SetContentPadding;
    property Direction: THbFlexDirection read FDirection write SetDirection default fdHorizontal;
    property Gap: Single read FGap write SetGap;
    property Visible;
    property Wrap: Boolean read FWrap write SetWrap default True;
  end;

function HbScaleAlpha(AColor: TAlphaColor; AOpacity: Single): TAlphaColor;
procedure DrawHbVectorIconImpl(const Canvas: TCanvas; const Center: TPointF;
  ASize: Single; const AIconName: string; AColor: TAlphaColor);

implementation

function HbScaleAlpha(AColor: TAlphaColor; AOpacity: Single): TAlphaColor;
var
  C: TAlphaColorRec;
  A: Single;
begin
  if AColor = TAlphaColors.Null then
    Exit(TAlphaColors.Null);
  A := Max(0.0, Min(1.0, AOpacity));
  C.Color := AColor;
  C.A := Byte(Round(C.A * A));
  Result := C.Color;
end;

procedure DrawHbVectorIconImpl(const Canvas: TCanvas; const Center: TPointF;
  ASize: Single; const AIconName: string; AColor: TAlphaColor);
var
  SaveColor: TAlphaColor;
  SaveThickness: Single;
  SaveCap: TStrokeCap;
  SaveJoin: TStrokeJoin;
  SaveKind: TBrushKind;
  IconName: string;
  S, H, X, Y: Single;
  I: Integer;
  Ang, Cs, Sn: Single;
  R: TRectF;

  procedure Seg(AX1, AY1, AX2, AY2: Single);
  begin
    Canvas.DrawLine(TPointF.Create(AX1, AY1), TPointF.Create(AX2, AY2), 1.0);
  end;

  procedure ArcLike(const Points: array of TPointF);
  var
    J: Integer;
  begin
    if Length(Points) < 2 then
      Exit;
    for J := 0 to High(Points) - 1 do
      Canvas.DrawLine(Points[J], Points[J + 1], 1.0);
  end;

  procedure Circle(const CR: TRectF);
  begin
    Canvas.DrawEllipse(CR, 1.0);
  end;

  procedure Box(const BR: TRectF);
  begin
    Canvas.DrawRect(BR, 0, 0, AllCorners, 1.0);
  end;

begin
  if (Canvas = nil) or (ASize <= 0) then
    Exit;

  SaveColor := Canvas.Stroke.Color;
  SaveThickness := Canvas.Stroke.Thickness;
  SaveCap := Canvas.Stroke.Cap;
  SaveJoin := Canvas.Stroke.Join;
  SaveKind := Canvas.Stroke.Kind;
  try
    Canvas.Stroke.Kind := TBrushKind.Solid;
    Canvas.Stroke.Color := AColor;
    Canvas.Stroke.Thickness := 1.6 * (ASize / 16.0);
    Canvas.Stroke.Cap := TStrokeCap.Round;
    Canvas.Stroke.Join := TStrokeJoin.Round;

    IconName := LowerCase(AIconName);
    S := ASize;
    H := S / 2.0;
    X := Center.X;
    Y := Center.Y;
    R := RectF(X - H, Y - H, X + H, Y + H);

    if IconName = 'check' then
    begin
      Seg(X - S * 0.30, Y + S * 0.02, X - S * 0.08, Y + S * 0.24);
      Seg(X - S * 0.08, Y + S * 0.24, X + S * 0.32, Y - S * 0.24);
    end
    else if IconName = 'plus' then
    begin
      Seg(X - S * 0.30, Y, X + S * 0.30, Y);
      Seg(X, Y - S * 0.30, X, Y + S * 0.30);
    end
    else if IconName = 'close' then
    begin
      Seg(X - S * 0.28, Y - S * 0.28, X + S * 0.28, Y + S * 0.28);
      Seg(X + S * 0.28, Y - S * 0.28, X - S * 0.28, Y + S * 0.28);
    end
    else if IconName = 'search' then
    begin
      Circle(RectF(X - S * 0.30, Y - S * 0.30, X + S * 0.10, Y + S * 0.10));
      Seg(X + S * 0.07, Y + S * 0.07, X + S * 0.34, Y + S * 0.34);
    end
    else if IconName = 'settings' then
    begin
      Circle(RectF(X - S * 0.18, Y - S * 0.18, X + S * 0.18, Y + S * 0.18));
      for I := 0 to 7 do
      begin
        Ang := I * Pi / 4.0;
        Cs := Cos(Ang);
        Sn := Sin(Ang);
        Seg(X + Cs * S * 0.22, Y + Sn * S * 0.22, X + Cs * S * 0.36, Y + Sn * S * 0.36);
      end;
    end
    else if IconName = 'chevron-right' then
    begin
      Seg(X - S * 0.08, Y - S * 0.28, X + S * 0.20, Y);
      Seg(X + S * 0.20, Y, X - S * 0.08, Y + S * 0.28);
    end
    else if IconName = 'chevron-down' then
    begin
      Seg(X - S * 0.28, Y - S * 0.08, X, Y + S * 0.20);
      Seg(X, Y + S * 0.20, X + S * 0.28, Y - S * 0.08);
    end
    else if IconName = 'arrow-right' then
    begin
      Seg(X - S * 0.34, Y, X + S * 0.32, Y);
      Seg(X + S * 0.10, Y - S * 0.22, X + S * 0.32, Y);
      Seg(X + S * 0.10, Y + S * 0.22, X + S * 0.32, Y);
    end
    else if IconName = 'refresh' then
    begin
      ArcLike([
        TPointF.Create(X + S * 0.30, Y - S * 0.10),
        TPointF.Create(X + S * 0.22, Y - S * 0.28),
        TPointF.Create(X, Y - S * 0.36),
        TPointF.Create(X - S * 0.26, Y - S * 0.24),
        TPointF.Create(X - S * 0.36, Y),
        TPointF.Create(X - S * 0.24, Y + S * 0.26),
        TPointF.Create(X, Y + S * 0.36),
        TPointF.Create(X + S * 0.26, Y + S * 0.24),
        TPointF.Create(X + S * 0.34, Y + S * 0.04)
      ]);
      Seg(X + S * 0.34, Y + S * 0.04, X + S * 0.34, Y - S * 0.16);
      Seg(X + S * 0.34, Y + S * 0.04, X + S * 0.15, Y + S * 0.06);
    end
    else if IconName = 'copy' then
    begin
      Box(RectF(X - S * 0.30, Y - S * 0.28, X + S * 0.10, Y + S * 0.12));
      Box(RectF(X - S * 0.10, Y - S * 0.08, X + S * 0.30, Y + S * 0.32));
    end
    else if IconName = 'trash' then
    begin
      Seg(X - S * 0.32, Y - S * 0.24, X + S * 0.32, Y - S * 0.24);
      Seg(X - S * 0.08, Y - S * 0.34, X + S * 0.08, Y - S * 0.34);
      Box(RectF(X - S * 0.24, Y - S * 0.16, X + S * 0.24, Y + S * 0.34));
      Seg(X - S * 0.10, Y - S * 0.06, X - S * 0.10, Y + S * 0.22);
      Seg(X + S * 0.10, Y - S * 0.06, X + S * 0.10, Y + S * 0.22);
    end
    else if IconName = 'edit' then
    begin
      Seg(X - S * 0.32, Y + S * 0.32, X - S * 0.04, Y + S * 0.04);
      Seg(X - S * 0.04, Y + S * 0.04, X + S * 0.30, Y - S * 0.30);
      Seg(X + S * 0.14, Y - S * 0.34, X + S * 0.34, Y - S * 0.14);
      Seg(X + S * 0.30, Y - S * 0.30, X + S * 0.34, Y - S * 0.34);
    end
    else if IconName = 'info' then
    begin
      Circle(R);
      Circle(RectF(X - 0.8, Y - S * 0.20 - 0.8, X + 0.8, Y - S * 0.20 + 0.8));
      Seg(X, Y - S * 0.04, X, Y + S * 0.28);
    end
    else if IconName = 'warning' then
    begin
      Seg(X, Y - S * 0.34, X + S * 0.36, Y + S * 0.28);
      Seg(X + S * 0.36, Y + S * 0.28, X - S * 0.36, Y + S * 0.28);
      Seg(X - S * 0.36, Y + S * 0.28, X, Y - S * 0.34);
      Seg(X, Y - S * 0.12, X, Y + S * 0.08);
      Circle(RectF(X - 0.8, Y + S * 0.22 - 0.8, X + 0.8, Y + S * 0.22 + 0.8));
    end
    else if IconName = 'sparkle' then
    begin
      Seg(X, Y - S * 0.36, X + S * 0.08, Y - S * 0.08);
      Seg(X + S * 0.08, Y - S * 0.08, X + S * 0.36, Y);
      Seg(X + S * 0.36, Y, X + S * 0.08, Y + S * 0.08);
      Seg(X + S * 0.08, Y + S * 0.08, X, Y + S * 0.36);
      Seg(X, Y + S * 0.36, X - S * 0.08, Y + S * 0.08);
      Seg(X - S * 0.08, Y + S * 0.08, X - S * 0.36, Y);
      Seg(X - S * 0.36, Y, X - S * 0.08, Y - S * 0.08);
      Seg(X - S * 0.08, Y - S * 0.08, X, Y - S * 0.36);
    end
    else if IconName = 'folder' then
    begin
      Seg(X - S * 0.36, Y - S * 0.24, X - S * 0.08, Y - S * 0.24);
      Seg(X - S * 0.08, Y - S * 0.24, X + S * 0.02, Y - S * 0.10);
      Seg(X + S * 0.02, Y - S * 0.10, X + S * 0.36, Y - S * 0.10);
      Seg(X + S * 0.36, Y - S * 0.10, X + S * 0.36, Y + S * 0.28);
      Seg(X + S * 0.36, Y + S * 0.28, X - S * 0.36, Y + S * 0.28);
      Seg(X - S * 0.36, Y + S * 0.28, X - S * 0.36, Y - S * 0.24);
    end
    else
    begin
      Circle(R);
      Seg(X, Y - S * 0.18, X, Y - S * 0.16);
      Seg(X, Y - S * 0.04, X, Y + S * 0.28);
    end;
  finally
    Canvas.Stroke.Kind := SaveKind;
    Canvas.Stroke.Color := SaveColor;
    Canvas.Stroke.Thickness := SaveThickness;
    Canvas.Stroke.Cap := SaveCap;
    Canvas.Stroke.Join := SaveJoin;
  end;
end;

{ THbFmxControl }

constructor THbFmxControl.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FLife.ResetCreated;
  FState := stNormal;
  HitTest := True;
  TabStop := True;
  FTouchpoint := nil;
  FThemeSubId := Integer(TMessageManager.DefaultManager.SubscribeToMessage(
    THbThemeChangedMessage, OnThemeChangedMessage));
  try
    BindToken;
    BindState;
  except
    on E: Exception do
    begin
      HandleLifecycleError('Create/Binding', E);
      raise;
    end;
  end;
end;

destructor THbFmxControl.Destroy;
begin
  DoDispose;
  TMessageManager.DefaultManager.Unsubscribe(THbThemeChangedMessage, FThemeSubId);
  inherited Destroy;
end;

function THbFmxControl.GetLifecyclePhase: THbLifecyclePhase;
begin
  Result := FLife.Phase;
end;

procedure THbFmxControl.SetLifecyclePhase(Value: THbLifecyclePhase);
begin
  FLife.Phase := Value;
end;

function THbFmxControl.GetTouchpointId: string;
begin
  Result := FLife.TouchpointId;
end;

procedure THbFmxControl.SetTouchpointId(const Value: string);
begin
  FLife.TouchpointId := Value;
end;

function THbFmxControl.GetSurfaceId: string;
begin
  Result := FLife.SurfaceId;
end;

procedure THbFmxControl.SetSurfaceId(const Value: string);
begin
  FLife.SurfaceId := Value;
end;

function THbFmxControl.GetIsDisposed: Boolean;
begin
  Result := FLife.IsDisposed;
end;

function THbFmxControl.GetTargetState: string;
begin
  Result := FLife.TargetState;
end;

procedure THbFmxControl.SetTargetState(const Value: string);
begin
  FLife.TargetState := Value;
end;

class procedure THbFmxControl.RegisterStateSlot(const AWorkOrder: string;
  const ASlot: IHbStateSlotProvider);
begin
  THbRuntime.RegisterStateSlot(AWorkOrder, ASlot);
end;

procedure THbFmxControl.BindToken;
begin
  FLife.BindToken;
end;

procedure THbFmxControl.BindState;
begin
  FLife.BindState;
end;

procedure THbFmxControl.AttachTouchpoint(const ATouchpoint: IHbTouchpoint);
begin
  FTouchpoint := ATouchpoint;
  FLife.AttachTouchpoint(ATouchpoint, FLife.SurfaceId);
end;

procedure THbFmxControl.Render;
begin
end;

procedure THbFmxControl.EmitTelemetry;
begin
  FLife.EmitTelemetry(FTouchpoint, 'Render');
end;

procedure THbFmxControl.HandleLifecycleError(const AStep: string; AException: Exception);
begin
  try
    if Assigned(FOnLifecycleError) then
      FOnLifecycleError(Self, AStep, AException);
  finally
    try
      THbTouchpointEngine.Instance.FlushSink;
    except
    end;
    DoDispose;
  end;
end;

function THbFmxControl.GetID: string;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.GetID
  else if TouchpointId <> '' then
    Result := TouchpointId
  else
    Result := 'tp_' + LowerCase(ClassName);
end;

function THbFmxControl.GetLevel: THbTouchpointLevel;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.GetLevel
  else
    Result := tlStandard;
end;

function THbFmxControl.GetBeforeState: string;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.GetBeforeState
  else
    Result := 'Ready';
end;

function THbFmxControl.GetAction: string;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.GetAction
  else
    Result := 'Interact';
end;

function THbFmxControl.GetAfterState: string;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.GetAfterState
  else if TargetState <> '' then
    Result := TargetState
  else
    Result := 'Completed';
end;

function THbFmxControl.GetMeasure: TMetricDefinition;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.GetMeasure
  else
  begin
    FillChar(Result, SizeOf(Result), 0);
    Result.MetricKey := GetID;
    Result.TargetValue := 1.0;
  end;
end;

function THbFmxControl.EmitEvidence: TTouchEvidence;
begin
  if FTouchpoint <> nil then
    Result := FTouchpoint.EmitEvidence
  else
  begin
    FillChar(Result, SizeOf(Result), 0);
    Result.TouchpointId := GetID;
    Result.SurfaceId := SurfaceId;
    Result.TimestampUtc := DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), False) * 1000;
    Result.DwellTimeMs := 0;
    Result.Success := True;
    Result.BeforeState := GetBeforeState;
    Result.AfterState := GetAfterState;
    Result.ActionType := GetAction;
    Result.ExitPosition := '';
    Result.ErrorCode := 0;
    Result.SupportDeflected := True;
  end;
end;

procedure THbFmxControl.ExecuteNextAction;
begin
  if FTouchpoint <> nil then
    FTouchpoint.ExecuteNextAction;
end;

procedure THbFmxControl.ExecuteFallbackAction;
begin
  if FTouchpoint <> nil then
    FTouchpoint.ExecuteFallbackAction;
end;

procedure THbFmxControl.RecordTouchpoint(const AAction: string; ASuccess: Boolean;
  const AAfterState, AExitPos: string; AErrorCode: Integer);
var
  Ev: TTouchEvidence;
begin
  Ev := EmitEvidence;
  Ev.ActionType := AAction;
  Ev.Success := ASuccess;
  if AAfterState <> '' then
    Ev.AfterState := AAfterState;
  Ev.ExitPosition := AExitPos;
  Ev.ErrorCode := AErrorCode;
  THbTouchpointEngine.RecordEvidence(Ev);
end;

procedure THbFmxControl.DoDispose;
begin
  if FLife.IsDisposed then
    Exit;
  FLife.Dispose;
  FTouchpoint := nil;
end;

procedure THbFmxControl.OnThemeChangedMessage(const Sender: TObject; const M: TMessage);
begin
  Repaint;
end;

procedure THbFmxControl.DoMouseEnter;
begin
  inherited DoMouseEnter;
  if Enabled and (FState <> stPressed) then
  begin
    FState := stHover;
    Repaint;
  end;
end;

procedure THbFmxControl.DoMouseLeave;
begin
  inherited DoMouseLeave;
  if Enabled and (FState <> stPressed) then
  begin
    FState := stNormal;
    Repaint;
  end;
end;

procedure THbFmxControl.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Single);
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Enabled and (Button = TMouseButton.mbLeft) then
  begin
    FState := stPressed;
    Repaint;
  end;
end;

procedure THbFmxControl.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Single);
begin
  inherited MouseUp(Button, Shift, X, Y);
  if Enabled then
  begin
    if PointInObject(X, Y) then
      FState := stHover
    else
      FState := stNormal;
    Repaint;
  end;
end;

procedure THbFmxControl.DoEnter;
begin
  inherited DoEnter;
  Repaint;
end;

procedure THbFmxControl.DoExit;
begin
  inherited DoExit;
  Repaint;
end;

function THbFmxControl.GetEffectiveState: THbControlState;
begin
  if not Enabled then
    Result := stDisabled
  else if IsFocused then
    Result := stFocused
  else
    Result := FState;
end;

procedure THbFmxControl.Paint;
var
  Tokens: THbTokens;
  R: TRectF;
begin
  FLife.AssertPaintAllowed(ClassName);
  try
    inherited Paint;
    Tokens := THbTheme.Tokens;
    R := LocalRect;

    DrawHbControl(Canvas, R, Tokens);
    Render;
    EmitTelemetry;
    FLife.MarkRendered;

    if IsFocused and TabStop and Enabled then
    begin
      Canvas.Stroke.Color := Tokens.FocusRing;
      Canvas.Stroke.Thickness := 2.0;
      Canvas.Stroke.Kind := TBrushKind.Solid;
      R.Inflate(-1, -1);
      Canvas.DrawRect(R, Tokens.RadiusS, Tokens.RadiusS, AllCorners, 0.75);
    end;
  except
    on E: Exception do
      HandleLifecycleError('Paint/Render', E);
  end;
end;

{ THbFlexPanel }

constructor THbFlexPanel.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FDirection := fdHorizontal;
  FGap := 8.0;
  FWrap := True;
  FContentPadding := 0.0;
  FAutoHeight := False;
  FLayouting := False;
end;

procedure THbFlexPanel.SetDirection(const Value: THbFlexDirection);
begin
  if FDirection <> Value then
  begin
    FDirection := Value;
    Relayout;
  end;
end;

procedure THbFlexPanel.SetGap(const Value: Single);
begin
  if Abs(FGap - Value) > 0.001 then
  begin
    FGap := Value;
    Relayout;
  end;
end;

procedure THbFlexPanel.SetWrap(const Value: Boolean);
begin
  if FWrap <> Value then
  begin
    FWrap := Value;
    Relayout;
  end;
end;

procedure THbFlexPanel.SetContentPadding(const Value: Single);
begin
  if Abs(FContentPadding - Value) > 0.001 then
  begin
    FContentPadding := Value;
    Relayout;
  end;
end;

procedure THbFlexPanel.SetAutoHeight(const Value: Boolean);
begin
  if FAutoHeight <> Value then
  begin
    FAutoHeight := Value;
    Relayout;
  end;
end;

procedure THbFlexPanel.DrawHbControl(const Canvas: TCanvas; const ARect: TRectF;
  const Tokens: THbTokens);
begin
end;

procedure THbFlexPanel.DoRealign;
begin
  inherited DoRealign;
  Relayout;
end;

procedure THbFlexPanel.Resize;
begin
  inherited Resize;
  Relayout;
end;

procedure THbFlexPanel.Relayout;
var
  I: Integer;
  Child: TControl;
  X, Y, LineExtent, Needed, Pad, GapValue: Single;
begin
  if FLayouting then
    Exit;

  FLayouting := True;
  try
    Pad := Max(0.0, FContentPadding);
    GapValue := Max(0.0, FGap);

    if FDirection = fdHorizontal then
    begin
      X := Pad;
      Y := Pad;
      LineExtent := 0.0;
      Needed := Pad * 2.0;

      for I := 0 to ControlsCount - 1 do
      begin
        Child := Controls[I];
        if (Child = nil) or (not Child.Visible) then
          Continue;

        if FWrap and (LineExtent > 0.0) and (X + Child.Width > Width - Pad) then
        begin
          X := Pad;
          Y := Y + LineExtent + GapValue;
          LineExtent := 0.0;
        end;

        Child.SetBounds(X, Y, Child.Width, Child.Height);
        X := X + Child.Width + GapValue;
        LineExtent := Max(LineExtent, Child.Height);
      end;

      Needed := Y + LineExtent + Pad;
      if FAutoHeight and (Abs(Height - Needed) > 0.5) then
        Height := Needed;
    end
    else
    begin
      X := Pad;
      Y := Pad;
      LineExtent := 0.0;
      Needed := Pad * 2.0;

      for I := 0 to ControlsCount - 1 do
      begin
        Child := Controls[I];
        if (Child = nil) or (not Child.Visible) then
          Continue;

        if FWrap and (LineExtent > 0.0) and (Y + Child.Height > Height - Pad) then
        begin
          Y := Pad;
          X := X + LineExtent + GapValue;
          LineExtent := 0.0;
        end;

        Child.SetBounds(X, Y, Child.Width, Child.Height);
        LineExtent := Max(LineExtent, Child.Width);
        Y := Y + Child.Height + GapValue;
        Needed := Max(Needed, Y - GapValue + Pad);
      end;

      if FAutoHeight and (not FWrap) and (Abs(Height - Needed) > 0.5) then
        Height := Needed;
    end;
  finally
    FLayouting := False;
  end;
end;

end.
