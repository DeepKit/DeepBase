unit DeepBase.VCL.HB.GraphicControl;

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.DateUtils,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.Lifecycle,
  DeepBase.HB.Touchpoint.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra;

type
  THbGraphicControl = class(TGraphicControl, IHbTouchpoint)
  private
    FLife: THbLifecycleState;
    FCurrentPPI: Integer;
    FLastLayoutPPI: Integer;
    FLayoutMetricsCount: Integer;
    FLastActionKind: string;
    FLastActionUtcMs: Int64;
    FActionCount: Integer;
    FIsHovered: Boolean;
    FIsPressed: Boolean;
    procedure OnThemeChanged(Sender: TObject);
    procedure CMMouseEnter(var Message: TMessage); message CM_MOUSEENTER;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
  protected
    procedure SetParent(AParent: TWinControl); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure RelayoutMetrics(ANewPPI: Integer); virtual;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure Paint; override;
    function GetTokens: THbTokens;
    function GetControlPPI: Integer;
    function CreateRoundRectPath(const ARect: TGPRectF; ARadius: Single): TGPGraphicsPath;
    procedure EraseBackground(AGraphics: TGPGraphics);
    property IsHovered: Boolean read FIsHovered;
    property IsPressed: Boolean read FIsPressed;
    property CurrentControlPPI: Integer read FCurrentPPI;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    function GetContainerBgColor: TAlphaColor;
    function ScaleDIP(ADip: Single): Single;
    function ScalePixels(ADip: Integer): Integer;
    procedure NotifyDpiChanged(ANewPPI: Integer);

    { IHbTouchpoint }
    function GetID: string; virtual;
    function GetLevel: THbTouchpointLevel; virtual;
    function GetBeforeState: string; virtual;
    function GetAction: string; reintroduce; virtual;
    function GetAfterState: string; virtual;
    function GetMeasure: TMetricDefinition; virtual;
    function EmitEvidence: TTouchEvidence; virtual;
    procedure ExecuteNextAction; virtual;
    procedure ExecuteFallbackAction; virtual;
  end;

implementation

{ THbGraphicControl }

constructor THbGraphicControl.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FLife.ResetCreated;
  FLife.BindToken;
  FLife.BindState;
  FCurrentPPI := 96;
  FLastLayoutPPI := 96;
  FLayoutMetricsCount := 0;
  FLastActionKind := '';
  FLastActionUtcMs := 0;
  FActionCount := 0;
  FIsHovered := False;
  FIsPressed := False;
  THbTheme.AddListener(OnThemeChanged);
end;

destructor THbGraphicControl.Destroy;
begin
  THbTheme.RemoveListener(OnThemeChanged);
  FLife.Dispose;
  inherited Destroy;
end;

procedure THbGraphicControl.SetParent(AParent: TWinControl);
begin
  inherited SetParent(AParent);
  if (AParent <> nil) and (AParent.CurrentPPI > 0) then
    FCurrentPPI := AParent.CurrentPPI;
end;

procedure THbGraphicControl.OnThemeChanged(Sender: TObject);
begin
  Invalidate;
end;

procedure THbGraphicControl.CMMouseEnter(var Message: TMessage);
begin
  inherited;
  FIsHovered := True;
  Invalidate;
end;

procedure THbGraphicControl.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  FIsHovered := False;
  FIsPressed := False;
  Invalidate;
end;

procedure THbGraphicControl.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if (Button = mbLeft) and Enabled then
  begin
    FIsPressed := True;
    Invalidate;
  end;
end;

procedure THbGraphicControl.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if Button = mbLeft then
  begin
    FIsPressed := False;
    Invalidate;
  end;
end;

function THbGraphicControl.GetTokens: THbTokens;
begin
  Result := THbTheme.Tokens;
end;

function THbGraphicControl.GetControlPPI: Integer;
begin
  if FCurrentPPI > 0 then
    Result := FCurrentPPI
  else
    Result := 96;
end;

function THbGraphicControl.CreateRoundRectPath(const ARect: TGPRectF; ARadius: Single): TGPGraphicsPath;
begin
  Result := HbCreateRoundRectPath(ARect, ARadius);
end;

procedure THbGraphicControl.EraseBackground(AGraphics: TGPGraphics);
begin
  // TGraphicControl naturally inherits parent background on parent DC without seams
end;

function THbGraphicControl.GetContainerBgColor: TAlphaColor;
var
  P: TControl;
  SP: IHbSurfaceProvider;
begin
  P := Parent;
  while P <> nil do
  begin
    if Supports(P, IHbSurfaceProvider, SP) then
      Exit(SP.GetSurfaceColor);
    P := P.Parent;
  end;
  Result := THbTheme.Tokens.Surface;
end;

function THbGraphicControl.ScaleDIP(ADip: Single): Single;
var
  PPI: Integer;
begin
  PPI := FCurrentPPI;
  if PPI <= 0 then
    PPI := 96;
  Result := ADip * (PPI / 96.0);
end;

function THbGraphicControl.ScalePixels(ADip: Integer): Integer;
begin
  Result := Round(ScaleDIP(ADip));
end;

procedure THbGraphicControl.RelayoutMetrics(ANewPPI: Integer);
begin
  if ANewPPI > 0 then
    FCurrentPPI := ANewPPI;
  FLastLayoutPPI := GetControlPPI;
  Inc(FLayoutMetricsCount);
  Invalidate;
end;

procedure THbGraphicControl.NotifyDpiChanged(ANewPPI: Integer);
begin
  if ANewPPI > 0 then
  begin
    FCurrentPPI := ANewPPI;
    RelayoutMetrics(ANewPPI);
    Invalidate;
  end;
end;

procedure THbGraphicControl.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited ChangeScale(M, D, isDpiChange);
  if isDpiChange then
    NotifyDpiChanged(CurrentPPI);
end;

procedure THbGraphicControl.Paint;
begin
  FLife.AssertPaintAllowed(ClassName);
  FLife.MarkRendered;
end;

function THbGraphicControl.GetID: string;
begin
  if FLife.TouchpointId <> '' then
    Result := FLife.TouchpointId
  else
    Result := 'tp_' + LowerCase(ClassName);
end;

function THbGraphicControl.GetLevel: THbTouchpointLevel;
begin
  Result := tlStandard;
end;

function THbGraphicControl.GetBeforeState: string;
begin
  Result := 'Ready';
end;

function THbGraphicControl.GetAction: string;
begin
  if FLastActionKind <> '' then
    Result := FLastActionKind
  else
    Result := 'Interact';
end;

function THbGraphicControl.GetAfterState: string;
begin
  if FLastActionKind = 'NextAction' then
    Result := 'NextActionExecuted'
  else if FLastActionKind = 'FallbackAction' then
    Result := 'FallbackExecuted'
  else if FLife.TargetState <> '' then
    Result := FLife.TargetState
  else
    Result := 'Completed';
end;

function THbGraphicControl.GetMeasure: TMetricDefinition;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.MetricKey := GetID;
  Result.TargetValue := 1.0;
end;

function THbGraphicControl.EmitEvidence: TTouchEvidence;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.TouchpointId := GetID;
  Result.SurfaceId := FLife.SurfaceId;
  Result.TimestampUtc := IfThen(FLastActionUtcMs > 0, FLastActionUtcMs,
    DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), False) * 1000);
  Result.DwellTimeMs := FActionCount;
  Result.Success := True;
  Result.BeforeState := GetBeforeState;
  Result.AfterState := GetAfterState;
  Result.ActionType := GetAction;
  Result.ExitPosition := '';
  Result.ErrorCode := 0;
  Result.SupportDeflected := True;
end;

procedure THbGraphicControl.ExecuteNextAction;
begin
  if not Enabled then
    Exit;
  FLastActionKind := 'NextAction';
  FLastActionUtcMs := DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), False) * 1000;
  Inc(FActionCount);
  Invalidate;
end;

procedure THbGraphicControl.ExecuteFallbackAction;
begin
  FLastActionKind := 'FallbackAction';
  FLastActionUtcMs := DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), False) * 1000;
  Inc(FActionCount);
  Invalidate;
end;

end.
