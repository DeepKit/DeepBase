unit DeepBase.Browser.CdpTransport;

{ ============================================================================
  DeepBase.Browser.CdpTransport - Generalized CDP Transport Abstraction

  Description: Framework-agnostic (zero VCL/Forms/LLM) CDP command & event
               transport wrapping either IBrowserSession or TCDPStrategy.
               Uses leak-free TObjectDictionary ownership under TCriticalSection
               and adds safe DOM/frame-tree probe helpers for W6 consumers.
  ============================================================================ }

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.SyncObjs,
  System.Generics.Collections,
  DeepBase.Browser.Types,
  DeepBase.Browser.CDP;

type
  TBrowserCdpEventCallback = reference to procedure(const AMethod: string;
    const AParams: TJSONObject);
  TBrowserCdpEventRawCallback = reference to procedure(const AMethod,
    AParamsJson: string);

  IBrowserCdpTransport = interface
    ['{6D4A91E2-8B3F-4C5E-9A17-2F0E8C6D4B31}']
    procedure Subscribe(const AEventName: string;
      ACallback: TBrowserCdpEventCallback);
    procedure Unsubscribe(const AEventName: string);
    procedure EnableNetwork(ACallback: TCDPCallback = nil);
    procedure DisableNetwork(ACallback: TCDPCallback = nil);
    procedure SendCommand(const AMethod: string;
      AParams: TJSONObject; ACallback: TCDPCallback);
    function SendCommandSync(const AMethod: string;
      AParams: TJSONObject; out AResultJson, AError: string): Boolean;
    function EvaluateScriptJson(const AExpression: string;
      ATimeoutMs: Integer; out AResultJson, AError: string): Boolean;
    function ProbeDomFrameTree(out AFrameTreeJson, AError: string): Boolean;
    function IsAttached: Boolean;
  end;

  TBrowserCdpEventHolder = class
  public
    Callback: TBrowserCdpEventCallback;
    constructor Create(ACallback: TBrowserCdpEventCallback);
  end;

  TBrowserSessionCdpTransport = class(TInterfacedObject, IBrowserCdpTransport)
  private
    FLock: TCriticalSection;
    FSession: IBrowserSession;
    FSubscriber: IBrowserDevToolsSubscription;
    FCallbacks: TObjectDictionary<string, TBrowserCdpEventHolder>;
    FDisposed: Integer;
    procedure HandleDevToolsEvent(const AMethod, AParamsJson: string);
  public
    constructor Create(const ASession: IBrowserSession);
    destructor Destroy; override;
    procedure Subscribe(const AEventName: string;
      ACallback: TBrowserCdpEventCallback);
    procedure Unsubscribe(const AEventName: string);
    procedure EnableNetwork(ACallback: TCDPCallback = nil);
    procedure DisableNetwork(ACallback: TCDPCallback = nil);
    procedure SendCommand(const AMethod: string;
      AParams: TJSONObject; ACallback: TCDPCallback);
    function SendCommandSync(const AMethod: string;
      AParams: TJSONObject; out AResultJson, AError: string): Boolean;
    function EvaluateScriptJson(const AExpression: string;
      ATimeoutMs: Integer; out AResultJson, AError: string): Boolean;
    function ProbeDomFrameTree(out AFrameTreeJson, AError: string): Boolean;
    function IsAttached: Boolean;
    procedure DispatchRawEventForTest(const AMethod, AParamsJson: string);
  end;

  TCdpStrategyTransport = class(TInterfacedObject, IBrowserCdpTransport)
  private
    FCDP: TCDPStrategy;
  public
    constructor Create(ACDP: TCDPStrategy);
    procedure Subscribe(const AEventName: string;
      ACallback: TBrowserCdpEventCallback);
    procedure Unsubscribe(const AEventName: string);
    procedure EnableNetwork(ACallback: TCDPCallback = nil);
    procedure DisableNetwork(ACallback: TCDPCallback = nil);
    procedure SendCommand(const AMethod: string;
      AParams: TJSONObject; ACallback: TCDPCallback);
    function SendCommandSync(const AMethod: string;
      AParams: TJSONObject; out AResultJson, AError: string): Boolean;
    function EvaluateScriptJson(const AExpression: string;
      ATimeoutMs: Integer; out AResultJson, AError: string): Boolean;
    function ProbeDomFrameTree(out AFrameTreeJson, AError: string): Boolean;
    function IsAttached: Boolean;
  end;

  TBrowserDevToolsEventForwarder = class(TInterfacedObject,
    IBrowserDevToolsEventListener)
  private
    FCDP: TCDPStrategy;
    FRawCallback: TBrowserCdpEventRawCallback;
  public
    constructor Create(ACDP: TCDPStrategy); overload;
    constructor Create(ACallback: TBrowserCdpEventRawCallback); overload;
    procedure OnDevToolsEvent(const AMethod, AParams: string);
  end;

implementation

function ParseJsonObjectSafe(const AJson: string): TJSONObject;
var
  LVal: TJSONValue;
begin
  Result := nil;
  if Trim(AJson) = '' then
    Exit;
  try
    LVal := TJSONObject.ParseJSONValue(AJson);
    if LVal is TJSONObject then
      Result := TJSONObject(LVal)
    else
      LVal.Free;
  except
    on E: Exception do
      Result := nil;
  end;
end;

{ TBrowserCdpEventHolder }

constructor TBrowserCdpEventHolder.Create(ACallback: TBrowserCdpEventCallback);
begin
  inherited Create;
  Callback := ACallback;
end;

{ TBrowserSessionCdpTransport }

constructor TBrowserSessionCdpTransport.Create(const ASession: IBrowserSession);
var
  LHandler: TProc<string, string>;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FSession := ASession;
  FCallbacks := TObjectDictionary<string, TBrowserCdpEventHolder>.Create([doOwnsValues]);
  if (FSession <> nil) and Supports(FSession, IBrowserDevToolsSubscription, FSubscriber) then
  begin
    LHandler :=
      procedure(AMethod, AParams: string)
      begin
        HandleDevToolsEvent(AMethod, AParams);
      end;
    FSubscriber.SetDevToolsEventHandler(LHandler);
  end;
end;

destructor TBrowserSessionCdpTransport.Destroy;
begin
  TInterlocked.Exchange(FDisposed, 1);
  if FSubscriber <> nil then
  begin
    FSubscriber.SetDevToolsEventHandler(nil);
    FSubscriber := nil;
  end;
  FLock.Enter;
  try
    FCallbacks.Clear;
  finally
    FLock.Leave;
  end;
  FreeAndNil(FCallbacks);
  FSession := nil;
  FreeAndNil(FLock);
  inherited Destroy;
end;

procedure TBrowserSessionCdpTransport.HandleDevToolsEvent(
  const AMethod, AParamsJson: string);
var
  LHolder: TBrowserCdpEventHolder;
  LCallback: TBrowserCdpEventCallback;
  LObj: TJSONObject;
begin
  if TInterlocked.CompareExchange(FDisposed, 0, 0) <> 0 then
    Exit;
  LCallback := nil;
  FLock.Enter;
  try
    if FCallbacks.TryGetValue(AMethod, LHolder) and (LHolder <> nil) then
      LCallback := LHolder.Callback;
  finally
    FLock.Leave;
  end;
  if not Assigned(LCallback) then
    Exit;

  // Dispatch outside lock with leak-safe JSON parsing; malformed payloads pass nil.
  LObj := ParseJsonObjectSafe(AParamsJson);
  try
    LCallback(AMethod, LObj);
  finally
    LObj.Free;
  end;
end;

procedure TBrowserSessionCdpTransport.DispatchRawEventForTest(
  const AMethod, AParamsJson: string);
begin
  HandleDevToolsEvent(AMethod, AParamsJson);
end;

procedure TBrowserSessionCdpTransport.Subscribe(const AEventName: string;
  ACallback: TBrowserCdpEventCallback);
var
  LClean: string;
begin
  LClean := Trim(AEventName);
  if LClean = '' then
    Exit;
  FLock.Enter;
  try
    FCallbacks.AddOrSetValue(LClean, TBrowserCdpEventHolder.Create(ACallback));
  finally
    FLock.Leave;
  end;
  if FSubscriber <> nil then
    FSubscriber.SubscribeToDevToolsEvent(LClean);
end;

procedure TBrowserSessionCdpTransport.Unsubscribe(const AEventName: string);
begin
  FLock.Enter;
  try
    FCallbacks.Remove(Trim(AEventName));
  finally
    FLock.Leave;
  end;
end;

procedure TBrowserSessionCdpTransport.EnableNetwork(ACallback: TCDPCallback);
begin
  SendCommand('Network.enable', nil, ACallback);
end;

procedure TBrowserSessionCdpTransport.DisableNetwork(ACallback: TCDPCallback);
begin
  SendCommand('Network.disable', nil, ACallback);
end;

procedure TBrowserSessionCdpTransport.SendCommand(const AMethod: string;
  AParams: TJSONObject; ACallback: TCDPCallback);
var
  LResultJson: string;
  LError: string;
  LOk: Boolean;
begin
  LOk := SendCommandSync(AMethod, AParams, LResultJson, LError);
  if Assigned(ACallback) then
  begin
    if LOk then
      ACallback(True, LResultJson)
    else
      ACallback(False, LError);
  end;
end;

function TBrowserSessionCdpTransport.SendCommandSync(const AMethod: string;
  AParams: TJSONObject; out AResultJson, AError: string): Boolean;
var
  LParamsStr: string;
begin
  AResultJson := '';
  AError := '';
  if FSession = nil then
  begin
    AError := 'no_session';
    Exit(False);
  end;
  if AParams = nil then
    LParamsStr := '{}'
  else
    LParamsStr := AParams.ToJSON;
  Result := FSession.CallDevToolsProtocol(AMethod, LParamsStr, 5000,
    AResultJson, AError);
end;

function TBrowserSessionCdpTransport.EvaluateScriptJson(
  const AExpression: string; ATimeoutMs: Integer;
  out AResultJson, AError: string): Boolean;
var
  LTimeout: Integer;
begin
  AResultJson := '';
  AError := '';
  if FSession = nil then
  begin
    AError := 'no_session';
    Exit(False);
  end;
  LTimeout := ATimeoutMs;
  if LTimeout <= 0 then
    LTimeout := 5000;
  Result := FSession.EvaluateScript(AExpression, LTimeout, AResultJson, AError);
end;

function TBrowserSessionCdpTransport.ProbeDomFrameTree(
  out AFrameTreeJson, AError: string): Boolean;
begin
  Result := SendCommandSync('Page.getFrameTree', nil, AFrameTreeJson, AError);
end;

function TBrowserSessionCdpTransport.IsAttached: Boolean;
begin
  Result := FSession <> nil;
end;

{ TCdpStrategyTransport }

constructor TCdpStrategyTransport.Create(ACDP: TCDPStrategy);
begin
  inherited Create;
  FCDP := ACDP;
end;

procedure TCdpStrategyTransport.Subscribe(const AEventName: string;
  ACallback: TBrowserCdpEventCallback);
begin
  if FCDP = nil then
    Exit;
  FCDP.Subscribe(AEventName,
    procedure(const AMethod, AParams: string)
    var
      LObj: TJSONObject;
    begin
      if not Assigned(ACallback) then
        Exit;
      LObj := ParseJsonObjectSafe(AParams);
      try
        ACallback(AMethod, LObj);
      finally
        LObj.Free;
      end;
    end);
end;

procedure TCdpStrategyTransport.Unsubscribe(const AEventName: string);
begin
  if FCDP <> nil then
    FCDP.Unsubscribe(AEventName);
end;

procedure TCdpStrategyTransport.EnableNetwork(ACallback: TCDPCallback);
begin
  if FCDP <> nil then
    FCDP.EnableNetwork(ACallback)
  else if Assigned(ACallback) then
    ACallback(False, '{"error":"no_cdp_strategy"}');
end;

procedure TCdpStrategyTransport.DisableNetwork(ACallback: TCDPCallback);
begin
  if FCDP <> nil then
    FCDP.DisableNetwork(ACallback)
  else if Assigned(ACallback) then
    ACallback(False, '{"error":"no_cdp_strategy"}');
end;

procedure TCdpStrategyTransport.SendCommand(const AMethod: string;
  AParams: TJSONObject; ACallback: TCDPCallback);
begin
  if FCDP <> nil then
    FCDP.SendCommand(AMethod, AParams, ACallback)
  else if Assigned(ACallback) then
    ACallback(False, '{"error":"no_cdp_strategy"}');
end;

function TCdpStrategyTransport.SendCommandSync(const AMethod: string;
  AParams: TJSONObject; out AResultJson, AError: string): Boolean;
begin
  AResultJson := '';
  AError := '';
  if FCDP = nil then
  begin
    AError := 'no_cdp_strategy';
    Exit(False);
  end;
  Result := FCDP.SendCommandSync(AMethod, AParams, AResultJson);
  if not Result then
    AError := AResultJson;
end;

function TCdpStrategyTransport.EvaluateScriptJson(const AExpression: string;
  ATimeoutMs: Integer; out AResultJson, AError: string): Boolean;
var
  LParams: TJSONObject;
begin
  AResultJson := '';
  AError := '';
  if FCDP = nil then
  begin
    AError := 'no_cdp_strategy';
    Exit(False);
  end;
  LParams := TJSONObject.Create;
  try
    LParams.AddPair('expression', AExpression);
    LParams.AddPair('returnByValue', TJSONBool.Create(True));
    LParams.AddPair('awaitPromise', TJSONBool.Create(True));
    Result := FCDP.SendCommandSync('Runtime.evaluate', LParams, AResultJson);
    if not Result then
      AError := AResultJson;
  finally
    LParams.Free;
  end;
end;

function TCdpStrategyTransport.ProbeDomFrameTree(
  out AFrameTreeJson, AError: string): Boolean;
begin
  Result := SendCommandSync('Page.getFrameTree', nil, AFrameTreeJson, AError);
end;

function TCdpStrategyTransport.IsAttached: Boolean;
begin
  Result := (FCDP <> nil) and (FCDP.Session <> nil);
end;

{ TBrowserDevToolsEventForwarder }

constructor TBrowserDevToolsEventForwarder.Create(ACDP: TCDPStrategy);
begin
  inherited Create;
  FCDP := ACDP;
end;

constructor TBrowserDevToolsEventForwarder.Create(
  ACallback: TBrowserCdpEventRawCallback);
begin
  inherited Create;
  FRawCallback := ACallback;
end;

procedure TBrowserDevToolsEventForwarder.OnDevToolsEvent(
  const AMethod, AParams: string);
begin
  if FCDP <> nil then
    FCDP.HandleDevToolsEvent(AMethod, AParams);
  if Assigned(FRawCallback) then
    FRawCallback(AMethod, AParams);
end;

end.
