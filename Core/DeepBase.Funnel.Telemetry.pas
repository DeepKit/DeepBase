{ ============================================================================
  DeepBase.Funnel.Telemetry - Zero-Privacy 5-Step Integer Funnel Counter

  Hard Guarantee (FINAL-SPEC §六.2):
  - When PureToolMode=True, TelemetryEnabled=False, EndpointUrl='', or offline,
    the constructor short-circuits immediately:
    IsShortCircuited=True, 0 timers, 0 background threads, 0 sockets.
  - Only sends integer counts (bucket-free server date, app_id, app_edition,
    metric_key, count_delta). ZERO free text, install_id, or phone hash.
  - Seed / demo events (AIsSeed=True) are strictly ignored.
  Gate 0:
  1. 复用检查：现有最近邻是 Core/DeepBase.Metrics.pas（服务端性能指标），
     无短路零后台线程承诺或五步整数漏斗防隐私白名单。
  2. 不复用理由：需严格保障纯工具态/离线态构造期直接短路且只传 5 步整数。
  3. 落位：DeepBase/Core/DeepBase.Funnel.Telemetry.pas（登记入 DeepBaseCore.dpk）。
  ============================================================================ }

unit DeepBase.Funnel.Telemetry;

interface

uses
  System.SysUtils,
  System.SyncObjs,
  System.JSON,
  System.DateUtils,
  System.Generics.Collections;

type
  TFunnelStepMetric = (
    fmStep1OpenTemplateOrSelfTest,
    fmStep2FirstResult,
    fmStep3SecondAssetSaved,
    fmStep4PaidSuccess,
    fmStep5ShareOrInvite
  );

  TFunnelPostProc = reference to function(const AUrl, AJsonBody: string): Boolean;

  TFunnelTelemetryConfig = record
    AppId: string;
    AppEdition: string;
    EndpointUrl: string;
    PureToolMode: Boolean;
    TelemetryEnabled: Boolean;
    IsOnline: Boolean;
    PostJson: TFunnelPostProc;
  end;

  TFunnelTelemetryClient = class
  private
    FConfig: TFunnelTelemetryConfig;
    FLock: TCriticalSection;
    FShortCircuited: Boolean;
    FTimerCount: Integer;
    FThreadCount: Integer;
    FNetworkCalls: Integer;
    FLastFlushUtc: TDateTime;
    FPending: TDictionary<string, Integer>;
    class function MetricToKey(AMetric: TFunnelStepMetric): string; static;
  public
    constructor Create(const AConfig: TFunnelTelemetryConfig);
    destructor Destroy; override;

    procedure SetPureToolMode(AEnabled: Boolean);
    procedure RecordStep(AMetric: TFunnelStepMetric; AIsSeedOrDemo: Boolean = False;
      ADelta: Integer = 1);
    function BuildBatchPayloadJson: string;
    function TryFlushIfDue(ANowUtc: TDateTime; AForceForTest: Boolean = False): Boolean;
    function PendingTotalCount: Integer;

    property IsShortCircuited: Boolean read FShortCircuited;
    property TimerCount: Integer read FTimerCount;
    property ThreadCount: Integer read FThreadCount;
    property NetworkCalls: Integer read FNetworkCalls;
  end;

implementation

class function TFunnelTelemetryClient.MetricToKey(AMetric: TFunnelStepMetric): string;
begin
  case AMetric of
    fmStep1OpenTemplateOrSelfTest: Result := 'step1_open_template_or_selftest';
    fmStep2FirstResult:            Result := 'step2_first_result';
    fmStep3SecondAssetSaved:       Result := 'step3_second_asset_saved';
    fmStep4PaidSuccess:            Result := 'step4_paid_success';
    fmStep5ShareOrInvite:          Result := 'step5_share_or_invite';
  else
    Result := 'step1_open_template_or_selftest';
  end;
end;

constructor TFunnelTelemetryClient.Create(const AConfig: TFunnelTelemetryConfig);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FConfig := AConfig;
  FTimerCount := 0;
  FThreadCount := 0;
  FNetworkCalls := 0;
  FLastFlushUtc := 0.0;
  // Short-circuit in constructor: 0 timers, 0 threads, 0 network sockets.
  FShortCircuited := AConfig.PureToolMode or
                     (not AConfig.TelemetryEnabled) or
                     (Trim(AConfig.EndpointUrl) = '') or
                     (not AConfig.IsOnline);
  FPending := TDictionary<string, Integer>.Create;
end;

destructor TFunnelTelemetryClient.Destroy;
begin
  FreeAndNil(FPending);
  FreeAndNil(FLock);
  inherited Destroy;
end;

procedure TFunnelTelemetryClient.SetPureToolMode(AEnabled: Boolean);
begin
  FLock.Enter;
  try
    FConfig.PureToolMode := AEnabled;
    FShortCircuited := AEnabled or
                       (not FConfig.TelemetryEnabled) or
                       (Trim(FConfig.EndpointUrl) = '') or
                       (not FConfig.IsOnline);
    if AEnabled then
      FPending.Clear;
  finally
    FLock.Leave;
  end;
end;

procedure TFunnelTelemetryClient.RecordStep(AMetric: TFunnelStepMetric;
  AIsSeedOrDemo: Boolean; ADelta: Integer);
var
  Key: string;
  Cur: Integer;
begin
  if AIsSeedOrDemo or (ADelta <= 0) then
    Exit;
  FLock.Enter;
  try
    if FShortCircuited then
      Exit;
    Key := MetricToKey(AMetric);
    if FPending.TryGetValue(Key, Cur) then
      FPending[Key] := Cur + ADelta
    else
      FPending.Add(Key, ADelta);
  finally
    FLock.Leave;
  end;
end;

function TFunnelTelemetryClient.PendingTotalCount: Integer;
var
  V: Integer;
begin
  Result := 0;
  FLock.Enter;
  try
    for V in FPending.Values do
      Inc(Result, V);
  finally
    FLock.Leave;
  end;
end;

function TFunnelTelemetryClient.BuildBatchPayloadJson: string;
var
  Root, ItemObj: TJSONObject;
  Arr: TJSONArray;
  Pair: TPair<string, Integer>;
begin
  Root := TJSONObject.Create;
  try
    Arr := TJSONArray.Create;
    FLock.Enter;
    try
      for Pair in FPending do
      begin
        ItemObj := TJSONObject.Create;
        ItemObj.AddPair('app_id', LowerCase(Trim(FConfig.AppId)));
        ItemObj.AddPair('app_edition', Trim(FConfig.AppEdition));
        ItemObj.AddPair('metric_key', Pair.Key);
        ItemObj.AddPair('count_delta', TJSONNumber.Create(Pair.Value));
        Arr.AddElement(ItemObj);
      end;
    finally
      FLock.Leave;
    end;
    Root.AddPair('items', Arr);
    Result := Root.ToJSON;
  finally
    Root.Free;
  end;
end;

function TFunnelTelemetryClient.TryFlushIfDue(ANowUtc: TDateTime;
  AForceForTest: Boolean): Boolean;
var
  Payload, Url: string;
  PostFn: TFunnelPostProc;
begin
  Result := False;
  FLock.Enter;
  try
    if FShortCircuited or (FPending.Count = 0) then
      Exit;
    if (not AForceForTest) and (FLastFlushUtc > 0.0) and (HoursBetween(ANowUtc, FLastFlushUtc) < 24) then
      Exit;
    if not Assigned(FConfig.PostJson) then
      Exit;
    Payload := BuildBatchPayloadJson;
    Url := FConfig.EndpointUrl;
    PostFn := FConfig.PostJson;
  finally
    FLock.Leave;
  end;
  TInterlocked.Increment(FNetworkCalls);
  if PostFn(Url, Payload) then
  begin
    FLock.Enter;
    try
      FPending.Clear;
      FLastFlushUtc := ANowUtc;
    finally
      FLock.Leave;
    end;
    Result := True;
  end;
end;

end.
