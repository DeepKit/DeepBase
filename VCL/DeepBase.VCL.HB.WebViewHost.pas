{ ============================================================================
  DeepBase.VCL.HB.WebViewHost - Shared-Environment Lightweight WebView2 Host

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64)
  Description: THbWebViewHost & THbWebViewEnvPool (WO-20261215-053 WP1):
               - Process-wide shared ICoreWebView2Environment pool (2-4+ parallel
                 instances sharing one browser process pool) or isolated mode
               - Dynamic WebView2Loader.dll probing with graceful HB degraded card
               - Offline virtual host mapping (ICoreWebView2_3)
               - Live HB Design Token & DPI CSS variable injection without reload
               - Bidirectional PostJson / OnWebMessage / OnTextSelection / ScrollToAnchor
               - Handle-stable THbDockPanel reparent preservation (SetParent)
  ============================================================================ }

unit DeepBase.VCL.HB.WebViewHost;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils, System.Classes, System.Types, System.UITypes, System.Math,
  System.SyncObjs, System.Generics.Collections,
  {$IFDEF MSWINDOWS}
  Winapi.Windows, Winapi.Messages, Winapi.ActiveX,
  Winapi.GDIPAPI, Winapi.GDIPOBJ, Winapi.WebView2,
  {$ENDIF}
  Vcl.Controls, Vcl.Graphics, Vcl.Forms,
  DeepBase.HB.Core, DeepBase.HB.Dock.Types, DeepBase.HB.Semantics.Types,
  DeepBase.HB.WebView.Types,
  DeepBase.Browser.Types, DeepBase.Browser.ProfileLock,
  DeepBase.Browser.WebView2Loader,
  DeepBase.VCL.HB.Theme, DeepBase.VCL.HB.RenderInfra, DeepBase.VCL.HB.Controls;

type
  THbWebViewHost = class;

  THbWebProcessFailedEvent = procedure(Sender: TObject;
    AKind: TWebView2ProcessFailedKind; const AReason: string) of object;
  THbWebDevToolsEvent = procedure(Sender: TObject;
    const AMethod, AParamsJson: string) of object;
  THbWebAcceleratorEvent = procedure(Sender: TObject; AVirtualKey: Word;
    AKeyDown: Boolean; var AHandled: Boolean) of object;

  THbWebViewEnvPool = class
  private
    class var FInstance: THbWebViewEnvPool;
  private
    FLock: TCriticalSection;
    FConfig: THbWebViewEnvConfig;
    FHostKeys: TDictionary<TObject, string>;
    {$IFDEF MSWINDOWS}
    FEnvironments: TDictionary<string, ICoreWebView2Environment>;
    FCreatingKeys: TDictionary<string, TList<THbWebViewHost>>;
    procedure NotifyEnvCreated(const APoolKey: string; AResult: HResult;
      const AEnv: ICoreWebView2Environment; const AErrorDetail: string = '');
    {$ENDIF}
  public
    constructor Create;
    destructor Destroy; override;
    class function Instance: THbWebViewEnvPool; static;
    class procedure ReleaseInstance; static;
    procedure Configure(const AConfig: THbWebViewEnvConfig);
    function GetConfig: THbWebViewEnvConfig;
    function ResolvePoolKey(const AConfig: THbWebViewEnvConfig; const AHostInstanceId: string): string;
    procedure RegisterHost(AHost: TObject; const APoolKey: string);
    procedure UnregisterHost(AHost: TObject);
    function ActiveHostCount(const APoolKey: string = ''): Integer;
    function EnvironmentCount: Integer;
    function IsRuntimeAvailable: Boolean;
    function ProbeProfileLock(const AProfileDir: string): TWebViewProfileLockState;
    function WaitProfileReleased(const AProfileDir: string;
      ATimeoutMs: Integer = 3000): Boolean;
    {$IFDEF MSWINDOWS}
    function RequestEnvironment(AHost: THbWebViewHost; const APoolKey, AUserDataFolder: string): Boolean;
    {$ENDIF}
    procedure ResetForTest;
  end;

  THbWebViewHost = class(THbCustomControl, IHbDockPanelContent)
  private
    FInstanceId: string;
    FTitle: string;
    FEnvConfig: THbWebViewEnvConfig;
    FPoolKey: string;
    FState: THbWebViewState;
    FDegradedTitle: string;
    FDegradedReason: string;
    FFallbackText: string;
    FCurrentUrl: string;
    FPendingHtml: string;
    FLastError: string;
    FLastPostedJson: string;
    FLastExecutedScript: string;
    FLastInjectedCssScript: string;
    FControllerCreateCount: Integer;
    FReparentCount: Integer;
    FLastProcessFailedKind: TWebView2ProcessFailedKind;
    FProcessFailureCount: Integer;
    FCardPaddingDip: Single;
    FCardRadiusDip: Single;
    FVirtualHosts: TList<THbWebVirtualHostMapping>;
    FPendingMessages: TList<string>;
    FOnWebMessage: THbWebMessageEvent;
    FOnTextSelection: THbWebSelectionEvent;
    FOnStateChanged: THbWebStateChangedEvent;
    FOnProcessFailed: THbWebProcessFailedEvent;
    FOnDevToolsEvent: THbWebDevToolsEvent;
    FFocusAnchor: THbFocusAnchor;
    FFocusReturnTarget: TWinControl;
    FOnAcceleratorKey: THbWebAcceleratorEvent;
    {$IFDEF MSWINDOWS}
    FController: ICoreWebView2Controller;
    FWebView: ICoreWebView2;
    FWebMessageToken: EventRegistrationToken;
    FWebMessageSubscribed: Boolean;
    FProcessFailedToken: EventRegistrationToken;
    FProcessFailedSubscribed: Boolean;
    FAccelToken: EventRegistrationToken;
    FAccelSubscribed: Boolean;
    FControllerHandler: ICoreWebView2CreateCoreWebView2ControllerCompletedHandler;
    FMessageHandler: ICoreWebView2WebMessageReceivedEventHandler;
    FProcessFailedHandler: ICoreWebView2ProcessFailedEventHandler;
    FAccelHandler: ICoreWebView2AcceleratorKeyPressedEventHandler;
    FDevToolsReceivers: TList<ICoreWebView2DevToolsProtocolEventReceiver>;
    FDevToolsTokens: TList<EventRegistrationToken>;
    FDevToolsHandlers: TList<ICoreWebView2DevToolsProtocolEventReceivedEventHandler>;
    procedure OnControllerReady(AResult: HResult; const AController: ICoreWebView2Controller);
    procedure SyncControllerBounds;
    procedure ApplyPendingVirtualHosts;
    procedure FlushPendingMessages;
    procedure CloseController;
    {$ENDIF}
    procedure SetState(ANewState: THbWebViewState; const AReason: string = '');
    procedure SetEnvConfig(const AValue: THbWebViewEnvConfig);
    procedure SetDegradedTitle(const AValue: string);
    procedure SetDegradedReason(const AValue: string);
    procedure SetFallbackText(const AValue: string);
    procedure SetFocusReturnTarget(Value: TWinControl);
    function GetVirtualHostCount: Integer;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
    {$IFDEF MSWINDOWS}
    procedure OnEnvironmentReady(AResult: HResult;
      const AEnv: ICoreWebView2Environment; const AErrorDetail: string = '');
    {$ENDIF}
    procedure Paint; override;
    procedure Resize; override;
    procedure SetParent(AParent: TWinControl); override;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure ThemeChanged; override;
    procedure DestroyHandle; override;
    procedure CMRecreateWnd(var Message: TMessage); message CM_RECREATEWND;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    function GetInstanceId: string;
    function GetTitle: string;
    procedure OnAttached(const ASiteOrForm: TObject; const ASubscriptions: IHbDockSubscriptionBag);
    procedure OnBeforeReparent(ANewSurface: THbDockPosition);
    procedure OnAfterReparent(ANewSurface: THbDockPosition);
    procedure OnBeforeClose(var ACanClose: Boolean);
    procedure OnClosed;
    procedure OnDispose;
    procedure InitializeWebView;
    procedure ForceDegraded(const AReason: string);
    function MapVirtualHost(const AHostName, AFolderPath: string;
      AAccessKind: THbWebHostAccessKind = whakAllow): Boolean;
    function GetVirtualHostMappings: TArray<THbWebVirtualHostMapping>;
    function PostJson(const AType, APayloadJson: string): Boolean;
    function DispatchIncomingWebMessage(const ARawJson: string): Boolean;
    function CallDevToolsProtocolMethod(const AMethod, AParamsJson: string;
      out AError: string): Boolean;
    function SubscribeDevToolsEvent(const AEventName: string;
      out AError: string): Boolean;
    procedure DispatchDevToolsEvent(const AMethod, AParamsJson: string);
    procedure HandleProcessFailed(AKind: TWebView2ProcessFailedKind;
      const AReason: string);
    function DispatchAcceleratorKey(AVirtualKey: Word; AKeyDown: Boolean;
      out AHandled: Boolean): Boolean;
    function ScrollToAnchor(const AAnchorId: string; AHighlightMs: Integer = 1600): Boolean;
    procedure PushThemeTokensToPage;
    function Navigate(const AUrl: string): Boolean;
    function NavigateToString(const AHtml: string): Boolean;
    property State: THbWebViewState read FState;
    property EnvConfig: THbWebViewEnvConfig read FEnvConfig write SetEnvConfig;
    property PoolKey: string read FPoolKey;
    property InstanceId: string read FInstanceId write FInstanceId;
    property Title: string read FTitle write FTitle;
    property DegradedTitle: string read FDegradedTitle write SetDegradedTitle;
    property DegradedReason: string read FDegradedReason write SetDegradedReason;
    property FallbackText: string read FFallbackText write SetFallbackText;
    property CurrentUrl: string read FCurrentUrl;
    property LastError: string read FLastError;
    property LastPostedJson: string read FLastPostedJson;
    property LastExecutedScript: string read FLastExecutedScript;
    property LastInjectedCssScript: string read FLastInjectedCssScript;
    property ControllerCreateCount: Integer read FControllerCreateCount;
    property ReparentCount: Integer read FReparentCount;
    property LastProcessFailedKind: TWebView2ProcessFailedKind read FLastProcessFailedKind;
    property ProcessFailureCount: Integer read FProcessFailureCount;
    property VirtualHostCount: Integer read GetVirtualHostCount;
    property FocusAnchor: THbFocusAnchor read FFocusAnchor write FFocusAnchor;
    property FocusReturnTarget: TWinControl read FFocusReturnTarget write SetFocusReturnTarget;
  published
    property Align;
    property Anchors;
    property Enabled;
    property Visible;
    property TabStop;
    property OnWebMessage: THbWebMessageEvent read FOnWebMessage write FOnWebMessage;
    property OnTextSelection: THbWebSelectionEvent read FOnTextSelection write FOnTextSelection;
    property OnStateChanged: THbWebStateChangedEvent read FOnStateChanged write FOnStateChanged;
    property OnProcessFailed: THbWebProcessFailedEvent read FOnProcessFailed write FOnProcessFailed;
    property OnDevToolsEvent: THbWebDevToolsEvent read FOnDevToolsEvent write FOnDevToolsEvent;
    property OnAcceleratorKey: THbWebAcceleratorEvent read FOnAcceleratorKey write FOnAcceleratorKey;
  end;

implementation

{$IFDEF MSWINDOWS}
type
  THbWebViewEnvCompletedHandler = class(TInterfacedObject, ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler)
  private
    FPool: THbWebViewEnvPool;
    FPoolKey: string;
  public
    constructor Create(APool: THbWebViewEnvPool; const APoolKey: string);
    function Invoke(errorCode: HResult; const AEnvObj: ICoreWebView2Environment): HResult; stdcall;
  end;

  THbWebViewControllerCompletedHandler = class(TInterfacedObject, ICoreWebView2CreateCoreWebView2ControllerCompletedHandler)
  private
    FHost: THbWebViewHost;
  public
    constructor Create(AHost: THbWebViewHost);
    procedure Detach;
    function Invoke(errorCode: HResult; const ACtrlObj: ICoreWebView2Controller): HResult; stdcall;
  end;

  THbWebViewMessageReceivedHandler = class(TInterfacedObject, ICoreWebView2WebMessageReceivedEventHandler)
  private
    FHost: THbWebViewHost;
  public
    constructor Create(AHost: THbWebViewHost);
    procedure Detach;
    function Invoke(const ASender: ICoreWebView2; const AArgs: ICoreWebView2WebMessageReceivedEventArgs): HResult; stdcall;
  end;

  THbWebViewProcessFailedHandler = class(TInterfacedObject, ICoreWebView2ProcessFailedEventHandler)
  private
    FHost: THbWebViewHost;
  public
    constructor Create(AHost: THbWebViewHost);
    procedure Detach;
    function Invoke(const ASender: ICoreWebView2; const AArgs: ICoreWebView2ProcessFailedEventArgs): HResult; stdcall;
  end;

  THbWebViewDevToolsEventHandler = class(TInterfacedObject, ICoreWebView2DevToolsProtocolEventReceivedEventHandler)
  private
    FHost: THbWebViewHost;
    FEventName: string;
  public
    constructor Create(AHost: THbWebViewHost; const AEventName: string);
    procedure Detach;
    function Invoke(const ASender: ICoreWebView2; const AArgs: ICoreWebView2DevToolsProtocolEventReceivedEventArgs): HResult; stdcall;
  end;

  THbWebViewDevToolsCallHandler = class(TInterfacedObject, ICoreWebView2CallDevToolsProtocolMethodCompletedHandler)
  public
    function Invoke(errorCode: HResult; aResult: PWideChar): HResult; stdcall;
  end;

  THbWebViewAcceleratorKeyHandler = class(TInterfacedObject, ICoreWebView2AcceleratorKeyPressedEventHandler)
  private
    FHost: THbWebViewHost;
  public
    constructor Create(AHost: THbWebViewHost);
    procedure Detach;
    function Invoke(const ASender: ICoreWebView2Controller;
      const AArgs: ICoreWebView2AcceleratorKeyPressedEventArgs): HResult; stdcall;
  end;

constructor THbWebViewEnvCompletedHandler.Create(APool: THbWebViewEnvPool; const APoolKey: string);
begin inherited Create; FPool := APool; FPoolKey := APoolKey; end;

function THbWebViewEnvCompletedHandler.Invoke(errorCode: HResult; const AEnvObj: ICoreWebView2Environment): HResult;
begin if Assigned(FPool) then FPool.NotifyEnvCreated(FPoolKey, errorCode, AEnvObj); Result := S_OK; end;

constructor THbWebViewControllerCompletedHandler.Create(AHost: THbWebViewHost);
begin inherited Create; FHost := AHost; end;
procedure THbWebViewControllerCompletedHandler.Detach; begin FHost := nil; end;
function THbWebViewControllerCompletedHandler.Invoke(errorCode: HResult; const ACtrlObj: ICoreWebView2Controller): HResult;
begin if Assigned(FHost) then FHost.OnControllerReady(errorCode, ACtrlObj); Result := S_OK; end;

constructor THbWebViewMessageReceivedHandler.Create(AHost: THbWebViewHost);
begin inherited Create; FHost := AHost; end;
procedure THbWebViewMessageReceivedHandler.Detach; begin FHost := nil; end;
function THbWebViewMessageReceivedHandler.Invoke(const ASender: ICoreWebView2; const AArgs: ICoreWebView2WebMessageReceivedEventArgs): HResult;
var
  LRaw: PWideChar;
begin
  Result := S_OK;
  if (FHost = nil) or (AArgs = nil) then Exit;
  LRaw := nil;
  if Succeeded(AArgs.Get_webMessageAsJson(LRaw)) and (LRaw <> nil) then
  try
    FHost.DispatchIncomingWebMessage(string(LRaw));
  finally
    CoTaskMemFree(LRaw);
  end;
end;

constructor THbWebViewProcessFailedHandler.Create(AHost: THbWebViewHost);
begin
  inherited Create;
  FHost := AHost;
end;

procedure THbWebViewProcessFailedHandler.Detach;
begin
  FHost := nil;
end;

function THbWebViewProcessFailedHandler.Invoke(const ASender: ICoreWebView2;
  const AArgs: ICoreWebView2ProcessFailedEventArgs): HResult;
var
  LKindRaw: COREWEBVIEW2_PROCESS_FAILED_KIND;
  LKind: TWebView2ProcessFailedKind;
begin
  Result := S_OK;
  if FHost = nil then
    Exit;
  LKindRaw := COREWEBVIEW2_PROCESS_FAILED_KIND_UNKNOWN_PROCESS_EXITED;
  if AArgs <> nil then
    AArgs.Get_ProcessFailedKind(LKindRaw);
  LKind := WebView2ProcessFailedKindFromRaw(Cardinal(LKindRaw));
  FHost.HandleProcessFailed(LKind, WebView2ProcessFailedKindToStr(LKind));
end;

constructor THbWebViewDevToolsEventHandler.Create(AHost: THbWebViewHost;
  const AEventName: string);
begin
  inherited Create;
  FHost := AHost;
  FEventName := AEventName;
end;

procedure THbWebViewDevToolsEventHandler.Detach;
begin
  FHost := nil;
end;

function THbWebViewDevToolsEventHandler.Invoke(const ASender: ICoreWebView2;
  const AArgs: ICoreWebView2DevToolsProtocolEventReceivedEventArgs): HResult;
var
  LRaw: PWideChar;
begin
  Result := S_OK;
  if (FHost = nil) or (AArgs = nil) then
    Exit;
  LRaw := nil;
  if Succeeded(AArgs.Get_ParameterObjectAsJson(LRaw)) and (LRaw <> nil) then
  try
    FHost.DispatchDevToolsEvent(FEventName, string(LRaw));
  finally
    CoTaskMemFree(LRaw);
  end;
end;

function THbWebViewDevToolsCallHandler.Invoke(errorCode: HResult;
  aResult: PWideChar): HResult;
begin
  Result := S_OK;
end;

constructor THbWebViewAcceleratorKeyHandler.Create(AHost: THbWebViewHost);
begin
  inherited Create;
  FHost := AHost;
end;

procedure THbWebViewAcceleratorKeyHandler.Detach;
begin
  FHost := nil;
end;

function THbWebViewAcceleratorKeyHandler.Invoke(
  const ASender: ICoreWebView2Controller;
  const AArgs: ICoreWebView2AcceleratorKeyPressedEventArgs): HResult;
var
  LKind: COREWEBVIEW2_KEY_EVENT_KIND;
  LVk: SYSUINT;
  LKeyDown, LHandled: Boolean;
begin
  Result := S_OK;
  if (FHost = nil) or (AArgs = nil) then
    Exit;
  LKind := COREWEBVIEW2_KEY_EVENT_KIND_KEY_DOWN;
  LVk := 0;
  if Failed(AArgs.Get_KeyEventKind(LKind)) or Failed(AArgs.Get_VirtualKey(LVk)) then
    Exit;
  LKeyDown := (LKind = COREWEBVIEW2_KEY_EVENT_KIND_KEY_DOWN) or
              (LKind = COREWEBVIEW2_KEY_EVENT_KIND_SYSTEM_KEY_DOWN);
  if FHost.DispatchAcceleratorKey(Word(LVk), LKeyDown, LHandled) and LHandled then
    AArgs.Set_Handled(1);
end;
{$ENDIF}

{ THbWebViewEnvPool }

constructor THbWebViewEnvPool.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FConfig := THbWebViewEnvConfig.Default;
  FHostKeys := TDictionary<TObject, string>.Create;
  {$IFDEF MSWINDOWS}
  FEnvironments := TDictionary<string, ICoreWebView2Environment>.Create;
  FCreatingKeys := TDictionary<string, TList<THbWebViewHost>>.Create;
  {$ENDIF}
end;

destructor THbWebViewEnvPool.Destroy;
{$IFDEF MSWINDOWS}
var
  LList: TList<THbWebViewHost>;
{$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  for LList in FCreatingKeys.Values do
    LList.Free;
  FCreatingKeys.Free;
  FEnvironments.Free;
  {$ENDIF}
  FHostKeys.Free;
  FLock.Free;
  inherited Destroy;
end;

class function THbWebViewEnvPool.Instance: THbWebViewEnvPool;
begin if FInstance = nil then FInstance := THbWebViewEnvPool.Create; Result := FInstance; end;

class procedure THbWebViewEnvPool.ReleaseInstance;
begin FreeAndNil(FInstance); end;

procedure THbWebViewEnvPool.Configure(const AConfig: THbWebViewEnvConfig);
begin FLock.Acquire; try FConfig := AConfig; finally FLock.Release; end; end;

function THbWebViewEnvPool.GetConfig: THbWebViewEnvConfig;
begin FLock.Acquire; try Result := FConfig; finally FLock.Release; end; end;

function THbWebViewEnvPool.ResolvePoolKey(const AConfig: THbWebViewEnvConfig;
  const AHostInstanceId: string): string;
var
  LFolder: string;
begin
  LFolder := Trim(AConfig.UserDataFolder);
  if LFolder = '' then
    LFolder := Trim(FConfig.UserDataFolder);
  Result := TWebView2Loader.ResolveSharedPoolKey(
    LFolder, AConfig.ProfileName, AHostInstanceId, AConfig.SharedEnvironment);
end;

procedure THbWebViewEnvPool.RegisterHost(AHost: TObject; const APoolKey: string);
begin
  if AHost = nil then Exit;
  FLock.Acquire;
  try FHostKeys.AddOrSetValue(AHost, APoolKey); finally FLock.Release; end;
end;

procedure THbWebViewEnvPool.UnregisterHost(AHost: TObject);
{$IFDEF MSWINDOWS}
var LList: TList<THbWebViewHost>;
{$ENDIF}
begin
  if AHost = nil then Exit;
  FLock.Acquire;
  try
    FHostKeys.Remove(AHost);
    {$IFDEF MSWINDOWS}
    if AHost is THbWebViewHost then
      for LList in FCreatingKeys.Values do LList.Remove(THbWebViewHost(AHost));
    {$ENDIF}
  finally FLock.Release; end;
end;

function THbWebViewEnvPool.ActiveHostCount(const APoolKey: string): Integer;
var LPair: TPair<TObject, string>;
begin
  Result := 0;
  FLock.Acquire;
  try
    if APoolKey = '' then Exit(FHostKeys.Count);
    for LPair in FHostKeys do
      if SameText(LPair.Value, APoolKey) then Inc(Result);
  finally FLock.Release; end;
end;

function THbWebViewEnvPool.EnvironmentCount: Integer;
var LUnique: TDictionary<string, Byte>; LKey: string;
begin
  FLock.Acquire;
  try
    {$IFDEF MSWINDOWS}if FEnvironments.Count > 0 then Exit(FEnvironments.Count);{$ENDIF}
    LUnique := TDictionary<string, Byte>.Create;
    try
      for LKey in FHostKeys.Values do LUnique.AddOrSetValue(LKey, 1);
      Result := LUnique.Count;
    finally LUnique.Free; end;
  finally FLock.Release; end;
end;

function THbWebViewEnvPool.IsRuntimeAvailable: Boolean;
begin
  Result := TWebView2Loader.Instance.IsAvailable;
end;

function THbWebViewEnvPool.ProbeProfileLock(
  const AProfileDir: string): TWebViewProfileLockState;
begin
  Result := ProbeWebViewProfileLock(AProfileDir);
end;

function THbWebViewEnvPool.WaitProfileReleased(const AProfileDir: string;
  ATimeoutMs: Integer): Boolean;
begin
  Result := WaitWebViewProfileReleased(AProfileDir, ATimeoutMs);
end;

{$IFDEF MSWINDOWS}
function THbWebViewEnvPool.RequestEnvironment(AHost: THbWebViewHost;
  const APoolKey, AUserDataFolder: string): Boolean;
var
  LEnv: ICoreWebView2Environment;
  LWaiters: TList<THbWebViewHost>;
  LHandler: ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler;
  LOpts: TWebView2EnvironmentOptionsRec;
  LErr: string;
  LHr: HResult;
begin
  Result := False;
  if not IsRuntimeAvailable then
    Exit;
  FLock.Acquire;
  try
    if FEnvironments.TryGetValue(APoolKey, LEnv) and (LEnv <> nil) then
    begin
      FLock.Release;
      try
        AHost.OnEnvironmentReady(S_OK, LEnv);
        Exit(True);
      finally
        FLock.Acquire;
      end;
    end;
    if FCreatingKeys.TryGetValue(APoolKey, LWaiters) then
    begin
      if not LWaiters.Contains(AHost) then
        LWaiters.Add(AHost);
      Exit(True);
    end;
    LWaiters := TList<THbWebViewHost>.Create;
    LWaiters.Add(AHost);
    FCreatingKeys.Add(APoolKey, LWaiters);
  finally
    FLock.Release;
  end;

  LHandler := THbWebViewEnvCompletedHandler.Create(Self, APoolKey);
  LOpts := TWebView2EnvironmentOptionsRec.Default;
  LOpts.AdditionalBrowserArguments := AHost.EnvConfig.AdditionalBrowserArgs;
  LOpts.Language := AHost.EnvConfig.Language;
  LOpts.ProfileName := AHost.EnvConfig.ProfileName;
  LOpts.UserDataFolder := AUserDataFolder;
  LOpts.SharedEnvironment := AHost.EnvConfig.SharedEnvironment;
  LHr := TWebView2Loader.Instance.CreateEnvironmentWithOptions(
    '', AUserDataFolder, LOpts, LHandler, LErr);
  if Failed(LHr) then
  begin
    NotifyEnvCreated(APoolKey, LHr, nil, LErr);
    Exit(False);
  end;
  Result := True;
end;

procedure THbWebViewEnvPool.NotifyEnvCreated(const APoolKey: string; AResult: HResult;
  const AEnv: ICoreWebView2Environment; const AErrorDetail: string);
var
  LWaiters: TList<THbWebViewHost>;
  LSnapshot: TArray<THbWebViewHost>;
  LHost: THbWebViewHost;
begin
  LSnapshot := nil;
  FLock.Acquire;
  try
    if Succeeded(AResult) and (AEnv <> nil) then
      FEnvironments.AddOrSetValue(APoolKey, AEnv);
    if FCreatingKeys.TryGetValue(APoolKey, LWaiters) then
    begin
      LSnapshot := LWaiters.ToArray;
      FCreatingKeys.Remove(APoolKey);
      LWaiters.Free;
    end;
  finally
    FLock.Release;
  end;
  for LHost in LSnapshot do
    if Assigned(LHost) then
      LHost.OnEnvironmentReady(AResult, AEnv, AErrorDetail);
end;
{$ENDIF}

procedure THbWebViewEnvPool.ResetForTest;
{$IFDEF MSWINDOWS}
var
  LList: TList<THbWebViewHost>;
{$ENDIF}
begin
  FLock.Acquire;
  try
    FConfig := THbWebViewEnvConfig.Default;
    FHostKeys.Clear;
    {$IFDEF MSWINDOWS}
    FEnvironments.Clear;
    for LList in FCreatingKeys.Values do
      LList.Free;
    FCreatingKeys.Clear;
    {$ENDIF}
  finally
    FLock.Release;
  end;
end;

{ THbWebViewHost }

var
  GNextWebViewInstanceSeq: Integer = 0;

constructor THbWebViewHost.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque];
  DoubleBuffered := True;
  TabStop := True;
  FInstanceId := Format('hb-webview-%d', [TInterlocked.Increment(GNextWebViewInstanceSeq)]);
  FTitle := 'WebView';
  FEnvConfig := THbWebViewEnvPool.Instance.GetConfig;
  FPoolKey := THbWebViewEnvPool.Instance.ResolvePoolKey(FEnvConfig, FInstanceId);
  THbWebViewEnvPool.Instance.RegisterHost(Self, FPoolKey);
  FState := wvsUninitialized;
  FDegradedTitle := 'WebView2 渲染宿主降级模式';
  FDegradedReason := '未检测到可用 WebView2 Runtime 或当前处于无头环境';
  FCardPaddingDip := 20.0;
  FCardRadiusDip := 12.0;
  FVirtualHosts := TList<THbWebVirtualHostMapping>.Create;
  FPendingMessages := TList<string>.Create;
  FLastProcessFailedKind := w2pfUnknownProcessExited;
  FProcessFailureCount := 0;
  {$IFDEF MSWINDOWS}
  FDevToolsReceivers := TList<ICoreWebView2DevToolsProtocolEventReceiver>.Create;
  FDevToolsTokens := TList<EventRegistrationToken>.Create;
  FDevToolsHandlers := TList<ICoreWebView2DevToolsProtocolEventReceivedEventHandler>.Create;
  {$ENDIF}
  Width := ScalePixels(480);
  Height := ScalePixels(320);
  PushThemeTokensToPage;
end;

destructor THbWebViewHost.Destroy;
begin
  FState := wvsDisposed;
  {$IFDEF MSWINDOWS}
  CloseController;
  FreeAndNil(FDevToolsHandlers);
  FreeAndNil(FDevToolsTokens);
  FreeAndNil(FDevToolsReceivers);
  {$ENDIF}
  THbWebViewEnvPool.Instance.UnregisterHost(Self);
  FreeAndNil(FPendingMessages);
  FreeAndNil(FVirtualHosts);
  inherited Destroy;
end;

{$IFDEF MSWINDOWS}
procedure THbWebViewHost.CloseController;
var
  I: Integer;
begin
  if Assigned(FControllerHandler) then
  begin
    THbWebViewControllerCompletedHandler(FControllerHandler as TObject).Detach;
    FControllerHandler := nil;
  end;
  if Assigned(FAccelHandler) then
  begin
    if Assigned(FController) and FAccelSubscribed then
      FController.remove_AcceleratorKeyPressed(FAccelToken);
    THbWebViewAcceleratorKeyHandler(FAccelHandler as TObject).Detach;
    FAccelHandler := nil;
    FAccelSubscribed := False;
  end;
  if Assigned(FProcessFailedHandler) then
  begin
    if Assigned(FWebView) and FProcessFailedSubscribed then
      FWebView.remove_ProcessFailed(FProcessFailedToken);
    THbWebViewProcessFailedHandler(FProcessFailedHandler as TObject).Detach;
    FProcessFailedHandler := nil;
    FProcessFailedSubscribed := False;
  end;
  if Assigned(FDevToolsHandlers) then
  begin
    for I := 0 to FDevToolsHandlers.Count - 1 do
    begin
      if (FDevToolsReceivers <> nil) and (FDevToolsTokens <> nil) and
         (I < FDevToolsReceivers.Count) and (I < FDevToolsTokens.Count) and
         (FDevToolsReceivers[I] <> nil) then
        FDevToolsReceivers[I].remove_DevToolsProtocolEventReceived(FDevToolsTokens[I]);
      if FDevToolsHandlers[I] <> nil then
        THbWebViewDevToolsEventHandler(FDevToolsHandlers[I] as TObject).Detach;
    end;
    FDevToolsHandlers.Clear;
    if FDevToolsTokens <> nil then
      FDevToolsTokens.Clear;
    if FDevToolsReceivers <> nil then
      FDevToolsReceivers.Clear;
  end;
  if Assigned(FMessageHandler) then
  begin
    if Assigned(FWebView) and FWebMessageSubscribed then
      FWebView.remove_WebMessageReceived(FWebMessageToken);
    THbWebViewMessageReceivedHandler(FMessageHandler as TObject).Detach;
    FMessageHandler := nil;
    FWebMessageSubscribed := False;
  end;
  FWebView := nil;
  if Assigned(FController) then
  begin
    try
      FController.Close;
    except
    end;
    FController := nil;
  end;
end;
{$ENDIF}

procedure THbWebViewHost.SetState(ANewState: THbWebViewState; const AReason: string);
begin
  if (FState = ANewState) and (AReason = '') then
    Exit;
  FState := ANewState;
  if AReason <> '' then
    FDegradedReason := AReason;
  if Assigned(FOnStateChanged) and (not (csDestroying in ComponentState)) then
    FOnStateChanged(Self, FState, AReason);
  Invalidate;
end;

procedure THbWebViewHost.SetEnvConfig(const AValue: THbWebViewEnvConfig);
begin
  FEnvConfig := AValue;
  FPoolKey := THbWebViewEnvPool.Instance.ResolvePoolKey(FEnvConfig, FInstanceId);
  THbWebViewEnvPool.Instance.RegisterHost(Self, FPoolKey);
end;

procedure THbWebViewHost.SetDegradedTitle(const AValue: string);
begin if FDegradedTitle <> AValue then begin FDegradedTitle := AValue; Invalidate; end; end;
procedure THbWebViewHost.SetDegradedReason(const AValue: string);
begin if FDegradedReason <> AValue then begin FDegradedReason := AValue; Invalidate; end; end;
procedure THbWebViewHost.SetFallbackText(const AValue: string);
begin if FFallbackText <> AValue then begin FFallbackText := AValue; Invalidate; end; end;

procedure THbWebViewHost.SetFocusReturnTarget(Value: TWinControl);
begin
  if FFocusReturnTarget <> Value then
  begin
    if Assigned(FFocusReturnTarget) then
      FFocusReturnTarget.RemoveFreeNotification(Self);
    FFocusReturnTarget := Value;
    if Assigned(FFocusReturnTarget) then
      FFocusReturnTarget.FreeNotification(Self);
  end;
end;

procedure THbWebViewHost.Notification(AComponent: TComponent;
  Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and (AComponent = FFocusReturnTarget) then
    FFocusReturnTarget := nil;
end;

function THbWebViewHost.DispatchAcceleratorKey(AVirtualKey: Word;
  AKeyDown: Boolean; out AHandled: Boolean): Boolean;
begin
  AHandled := False;
  if Assigned(FOnAcceleratorKey) then
    FOnAcceleratorKey(Self, AVirtualKey, AKeyDown, AHandled);
  if (not AHandled) and AKeyDown and (AVirtualKey = VK_ESCAPE) and
     FFocusAnchor.ShouldReturnOnEscape and
     Assigned(FFocusReturnTarget) and FFocusReturnTarget.CanFocus then
  begin
    FFocusReturnTarget.SetFocus;
    AHandled := True;
  end;
  Result := AHandled;
end;

function THbWebViewHost.GetVirtualHostCount: Integer; begin Result := FVirtualHosts.Count; end;

function THbWebViewHost.GetInstanceId: string; begin Result := FInstanceId; end;
function THbWebViewHost.GetTitle: string; begin Result := FTitle; end;
procedure THbWebViewHost.OnAttached(const ASiteOrForm: TObject; const ASubscriptions: IHbDockSubscriptionBag); begin PushThemeTokensToPage; end;
procedure THbWebViewHost.OnBeforeReparent(ANewSurface: THbDockPosition); begin end;
procedure THbWebViewHost.OnBeforeClose(var ACanClose: Boolean); begin ACanClose := True; end;
procedure THbWebViewHost.OnClosed; begin Visible := False; end;

procedure THbWebViewHost.OnAfterReparent(ANewSurface: THbDockPosition);
begin
  Inc(FReparentCount);
  {$IFDEF MSWINDOWS}
  if Assigned(FController) and HandleAllocated then
  begin
    FController.Set_ParentWindow(wireHWND(Handle));
    SyncControllerBounds;
    FController.NotifyParentWindowPositionChanged;
  end;
  {$ENDIF}
  PushThemeTokensToPage;
  Invalidate;
end;

procedure THbWebViewHost.OnDispose;
begin
  {$IFDEF MSWINDOWS}
  CloseController;
  {$ENDIF}
  FState := wvsDisposed;
end;

procedure THbWebViewHost.InitializeWebView;
begin
  if (FState = wvsReady) or (FState = wvsInitializing) or (FState = wvsDisposed) then
    Exit;
  {$IFDEF MSWINDOWS}
  if (csDesigning in ComponentState) or (not Showing) or (not HandleAllocated) then
  begin
    ForceDegraded('当前处于无头或设计态环境，已启用 HB 降级呈现卡片');
    Exit;
  end;
  if not THbWebViewEnvPool.Instance.IsRuntimeAvailable then
  begin
    ForceDegraded('系统未安装 WebView2 Runtime (WebView2Loader.dll 不可用)');
    Exit;
  end;
  SetState(wvsInitializing, '');
  if (not THbWebViewEnvPool.Instance.RequestEnvironment(Self, FPoolKey, FEnvConfig.UserDataFolder)) and
     (FState <> wvsDegraded) then
    ForceDegraded('共享 WebView2 环境初始化失败');
  {$ELSE}
  ForceDegraded('当前平台不支持 Win32 WebView2 Runtime');
  {$ENDIF}
end;

procedure THbWebViewHost.ForceDegraded(const AReason: string);
begin
  FLastError := AReason;
  SetState(wvsDegraded, AReason);
end;

{$IFDEF MSWINDOWS}
procedure THbWebViewHost.OnEnvironmentReady(AResult: HResult;
  const AEnv: ICoreWebView2Environment; const AErrorDetail: string);
var
  LHr: HResult;
  LOpts: TWebView2EnvironmentOptionsRec;
  LErr: string;
  LReason: string;
begin
  if (csDestroying in ComponentState) or (FState = wvsDisposed) then Exit;
  if Failed(AResult) or (AEnv = nil) or (not HandleAllocated) then
  begin
    LReason := Format('WebView2 环境不可用 (HRESULT=0x%.8x)', [Cardinal(AResult)]);
    if Trim(AErrorDetail) <> '' then
      LReason := LReason + ' ' + Trim(AErrorDetail);
    ForceDegraded(LReason);
    Exit;
  end;
  FControllerHandler := THbWebViewControllerCompletedHandler.Create(Self);
  LOpts := TWebView2EnvironmentOptionsRec.Default;
  LOpts.ProfileName := FEnvConfig.ProfileName;
  LOpts.UserDataFolder := FEnvConfig.UserDataFolder;
  LOpts.SharedEnvironment := FEnvConfig.SharedEnvironment;
  LHr := TWebView2Loader.Instance.CreateControllerWithProfile(
    AEnv, Handle, LOpts, FControllerHandler, LErr);
  if Failed(LHr) then
    ForceDegraded(Format('创建 WebView2 Controller 失败 (HRESULT=0x%.8x) %s',
      [Cardinal(LHr), LErr]));
end;

procedure THbWebViewHost.OnControllerReady(AResult: HResult; const AController: ICoreWebView2Controller);
var
  LView: ICoreWebView2;
begin
  if (csDestroying in ComponentState) or (FState = wvsDisposed) then
  begin
    if Assigned(AController) then AController.Close;
    Exit;
  end;
  if Failed(AResult) or (AController = nil) then
  begin
    ForceDegraded(Format('WebView2 Controller 初始化失败 (HRESULT=0x%.8x)', [Cardinal(AResult)]));
    Exit;
  end;
  FController := AController;
  Inc(FControllerCreateCount);
  FAccelHandler := THbWebViewAcceleratorKeyHandler.Create(Self);
  if Succeeded(FController.add_AcceleratorKeyPressed(FAccelHandler, FAccelToken)) then
    FAccelSubscribed := True;
  if Succeeded(FController.Get_CoreWebView2(LView)) and (LView <> nil) then
  begin
    FWebView := LView;
    FMessageHandler := THbWebViewMessageReceivedHandler.Create(Self);
    if Succeeded(FWebView.add_WebMessageReceived(FMessageHandler, FWebMessageToken)) then
      FWebMessageSubscribed := True;
    FProcessFailedHandler := THbWebViewProcessFailedHandler.Create(Self);
    if Succeeded(FWebView.add_ProcessFailed(FProcessFailedHandler, FProcessFailedToken)) then
      FProcessFailedSubscribed := True;
  end;
  SyncControllerBounds;
  FController.Set_IsVisible(1);
  SetState(wvsReady, '');
  ApplyPendingVirtualHosts;
  PushThemeTokensToPage;
  FlushPendingMessages;
  if FCurrentUrl <> '' then Navigate(FCurrentUrl)
  else if FPendingHtml <> '' then NavigateToString(FPendingHtml);
end;

procedure THbWebViewHost.SyncControllerBounds;
var LR: tagRECT;
begin
  if Assigned(FController) and HandleAllocated then
  begin
    LR.Left := 0; LR.Top := 0; LR.Right := ClientWidth; LR.Bottom := ClientHeight;
    FController.Set_Bounds(LR);
  end;
end;

procedure THbWebViewHost.ApplyPendingVirtualHosts;
var
  LView3: ICoreWebView2_3;
  LMap: THbWebVirtualHostMapping;
  LKind: COREWEBVIEW2_HOST_RESOURCE_ACCESS_KIND;
begin
  if (FWebView = nil) or (FVirtualHosts.Count = 0) then Exit;
  if Supports(FWebView, IID_ICoreWebView2_3, LView3) and (LView3 <> nil) then
    for LMap in FVirtualHosts do
    begin
      case LMap.AccessKind of
        whakDeny: LKind := COREWEBVIEW2_HOST_RESOURCE_ACCESS_KIND_DENY;
        whakDenyCors: LKind := COREWEBVIEW2_HOST_RESOURCE_ACCESS_KIND_DENY_CORS;
        else LKind := COREWEBVIEW2_HOST_RESOURCE_ACCESS_KIND_ALLOW;
      end;
      LView3.SetVirtualHostNameToFolderMapping(PWideChar(LMap.HostName), PWideChar(LMap.FolderPath), LKind);
    end;
end;

procedure THbWebViewHost.FlushPendingMessages;
var
  LMsg: string;
begin
  if (FWebView = nil) or (FPendingMessages.Count = 0) then Exit;
  for LMsg in FPendingMessages do
    FWebView.PostWebMessageAsJson(PWideChar(LMsg));
  FPendingMessages.Clear;
end;
{$ENDIF}

function THbWebViewHost.MapVirtualHost(const AHostName, AFolderPath: string;
  AAccessKind: THbWebHostAccessKind): Boolean;
var
  LMap: THbWebVirtualHostMapping;
  LReason: string;
  I: Integer;
begin
  LMap := THbWebVirtualHostMapping.Create(AHostName, AFolderPath, AAccessKind);
  if not LMap.IsValid(LReason) then
  begin
    FLastError := LReason;
    Exit(False);
  end;
  for I := 0 to FVirtualHosts.Count - 1 do
    if SameText(FVirtualHosts[I].HostName, LMap.HostName) then
    begin
      FVirtualHosts[I] := LMap;
      {$IFDEF MSWINDOWS}ApplyPendingVirtualHosts;{$ENDIF}
      Exit(True);
    end;
  FVirtualHosts.Add(LMap);
  {$IFDEF MSWINDOWS}ApplyPendingVirtualHosts;{$ENDIF}
  Result := True;
end;

function THbWebViewHost.GetVirtualHostMappings: TArray<THbWebVirtualHostMapping>;
begin
  Result := FVirtualHosts.ToArray;
end;

function THbWebViewHost.PostJson(const AType, APayloadJson: string): Boolean;
var
  LEnvJson: string;
begin
  if Trim(AType) = '' then
  begin
    FLastError := '消息类型不能为空';
    Exit(False);
  end;
  LEnvJson := THbWebMessageEnvelope.Encode(AType, APayloadJson);
  FLastPostedJson := LEnvJson;
  {$IFDEF MSWINDOWS}
  if (FState = wvsReady) and Assigned(FWebView) then
    Result := Succeeded(FWebView.PostWebMessageAsJson(PWideChar(LEnvJson)))
  else
  begin
    FPendingMessages.Add(LEnvJson);
    Result := True;
  end;
  {$ELSE}
  FPendingMessages.Add(LEnvJson);
  Result := True;
  {$ENDIF}
end;

function THbWebViewHost.DispatchIncomingWebMessage(const ARawJson: string): Boolean;
var
  LType, LPayload: string;
  LSel: THbWebSelection;
begin
  Result := THbWebMessageEnvelope.TryDecode(ARawJson, LType, LPayload);
  if not Result then Exit(False);
  if Assigned(FOnWebMessage) then
    FOnWebMessage(Self, LType, LPayload);
  if SameText(LType, 'hb.selection') and THbWebSelection.FromJson(LPayload, LSel) then
    if Assigned(FOnTextSelection) then
      FOnTextSelection(Self, LSel);
end;

function THbWebViewHost.CallDevToolsProtocolMethod(const AMethod,
  AParamsJson: string; out AError: string): Boolean;
{$IFDEF MSWINDOWS}
var
  LParams: string;
  LHr: HResult;
  LHandler: ICoreWebView2CallDevToolsProtocolMethodCompletedHandler;
{$ENDIF}
begin
  AError := '';
  if Trim(AMethod) = '' then
  begin
    AError := 'CDP method name must not be empty';
    Exit(False);
  end;
  {$IFDEF MSWINDOWS}
  if (FState <> wvsReady) or (FWebView = nil) then
  begin
    AError := 'WebView2 is not ready';
    Exit(False);
  end;
  LParams := Trim(AParamsJson);
  if LParams = '' then
    LParams := '{}';
  LHandler := THbWebViewDevToolsCallHandler.Create;
  LHr := FWebView.CallDevToolsProtocolMethod(
    PWideChar(Trim(AMethod)), PWideChar(LParams), LHandler);
  Result := Succeeded(LHr);
  if not Result then
    AError := Format('CallDevToolsProtocolMethod failed (0x%.8x)', [Cardinal(LHr)]);
  {$ELSE}
  AError := 'WebView2 is supported on Windows only';
  Result := False;
  {$ENDIF}
end;

function THbWebViewHost.SubscribeDevToolsEvent(const AEventName: string;
  out AError: string): Boolean;
{$IFDEF MSWINDOWS}
var
  LClean: string;
  LReceiver: ICoreWebView2DevToolsProtocolEventReceiver;
  LHandler: ICoreWebView2DevToolsProtocolEventReceivedEventHandler;
  LToken: EventRegistrationToken;
  LHr: HResult;
{$ENDIF}
begin
  AError := '';
  if Trim(AEventName) = '' then
  begin
    AError := 'CDP event name must not be empty';
    Exit(False);
  end;
  {$IFDEF MSWINDOWS}
  if (FState <> wvsReady) or (FWebView = nil) then
  begin
    AError := 'WebView2 is not ready';
    Exit(False);
  end;
  LClean := Trim(AEventName);
  LHr := FWebView.GetDevToolsProtocolEventReceiver(PWideChar(LClean), LReceiver);
  if Failed(LHr) or (LReceiver = nil) then
  begin
    AError := Format('GetDevToolsProtocolEventReceiver failed (0x%.8x)', [Cardinal(LHr)]);
    Exit(False);
  end;
  LHandler := THbWebViewDevToolsEventHandler.Create(Self, LClean);
  LHr := LReceiver.add_DevToolsProtocolEventReceived(LHandler, LToken);
  if Failed(LHr) then
  begin
    THbWebViewDevToolsEventHandler(LHandler as TObject).Detach;
    AError := Format('add_DevToolsProtocolEventReceived failed (0x%.8x)', [Cardinal(LHr)]);
    Exit(False);
  end;
  FDevToolsReceivers.Add(LReceiver);
  FDevToolsTokens.Add(LToken);
  FDevToolsHandlers.Add(LHandler);
  Result := True;
  {$ELSE}
  AError := 'WebView2 is supported on Windows only';
  Result := False;
  {$ENDIF}
end;

procedure THbWebViewHost.DispatchDevToolsEvent(const AMethod, AParamsJson: string);
begin
  if Assigned(FOnDevToolsEvent) and (not (csDestroying in ComponentState)) then
    FOnDevToolsEvent(Self, AMethod, AParamsJson);
end;

procedure THbWebViewHost.HandleProcessFailed(AKind: TWebView2ProcessFailedKind;
  const AReason: string);
var
  LReason: string;
begin
  FLastProcessFailedKind := AKind;
  Inc(FProcessFailureCount);
  LReason := Trim(AReason);
  if LReason = '' then
    LReason := WebView2ProcessFailedKindToStr(AKind);
  {$IFDEF MSWINDOWS}
  if IsWebView2FatalProcessFailure(AKind) then
    CloseController;
  {$ENDIF}
  ForceDegraded('WebView2 进程异常退出: ' + LReason);
  if Assigned(FOnProcessFailed) and (not (csDestroying in ComponentState)) then
    FOnProcessFailed(Self, AKind, LReason);
end;

function THbWebViewHost.ScrollToAnchor(const AAnchorId: string; AHighlightMs: Integer): Boolean;
begin
  if Trim(AAnchorId) = '' then
  begin
    FLastError := '锚点 ID 不能为空';
    Exit(False);
  end;
  FLastExecutedScript := THbWebViewTokenCssBuilder.BuildScrollToAnchorScript(AAnchorId, AHighlightMs);
  {$IFDEF MSWINDOWS}
  if (FState = wvsReady) and Assigned(FWebView) then
    Result := Succeeded(FWebView.ExecuteScript(PWideChar(FLastExecutedScript), nil))
  else
    Result := True;
  {$ELSE}
  Result := True;
  {$ENDIF}
end;

procedure THbWebViewHost.PushThemeTokensToPage;
var
  LJs: string;
begin
  LJs := THbWebViewTokenCssBuilder.BuildCssVariablesScript(GetTokens, Max(96, GetControlPPI) / 96.0);
  FLastInjectedCssScript := LJs;
  {$IFDEF MSWINDOWS}
  if (FState = wvsReady) and Assigned(FWebView) then
    FWebView.ExecuteScript(PWideChar(LJs), nil);
  {$ENDIF}
end;

function THbWebViewHost.Navigate(const AUrl: string): Boolean;
begin
  if Trim(AUrl) = '' then Exit(False);
  FCurrentUrl := Trim(AUrl); FPendingHtml := '';
  {$IFDEF MSWINDOWS}
  if (FState = wvsReady) and Assigned(FWebView) then Result := Succeeded(FWebView.Navigate(PWideChar(FCurrentUrl))) else Result := True;
  {$ELSE}Result := True;{$ENDIF}
end;

function THbWebViewHost.NavigateToString(const AHtml: string): Boolean;
begin
  FPendingHtml := AHtml; FCurrentUrl := '';
  {$IFDEF MSWINDOWS}
  if (FState = wvsReady) and Assigned(FWebView) then Result := Succeeded(FWebView.NavigateToString(PWideChar(AHtml))) else Result := True;
  {$ELSE}Result := True;{$ENDIF}
end;

procedure THbWebViewHost.SetParent(AParent: TWinControl);
var LOldParent: TWinControl;
begin
  LOldParent := Parent;
  inherited SetParent(AParent);
  if (LOldParent <> nil) and (AParent <> nil) and (LOldParent <> AParent) then
  begin
    Inc(FReparentCount);
    {$IFDEF MSWINDOWS}
    if Assigned(FController) and HandleAllocated then
    begin FController.Set_ParentWindow(wireHWND(Handle)); SyncControllerBounds; FController.NotifyParentWindowPositionChanged; end;
    {$ENDIF}
  end;
end;

procedure THbWebViewHost.DestroyHandle; begin inherited DestroyHandle; end;
procedure THbWebViewHost.CMRecreateWnd(var Message: TMessage);
begin
  inherited;
  {$IFDEF MSWINDOWS}if Assigned(FController) and HandleAllocated then begin FController.Set_ParentWindow(wireHWND(Handle)); SyncControllerBounds; end;{$ENDIF}
end;
procedure THbWebViewHost.Resize; begin inherited Resize; {$IFDEF MSWINDOWS}SyncControllerBounds;{$ENDIF} end;
procedure THbWebViewHost.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin inherited ChangeScale(M, D, isDpiChange); if isDpiChange then UpdateDpiMetrics(GetControlPPI); end;
procedure THbWebViewHost.UpdateDpiMetrics(ANewPPI: Integer);
begin inherited UpdateDpiMetrics(ANewPPI); PushThemeTokensToPage; {$IFDEF MSWINDOWS}SyncControllerBounds;{$ENDIF} Invalidate; end;
procedure THbWebViewHost.ThemeChanged; begin inherited ThemeChanged; PushThemeTokensToPage; Invalidate; end;

procedure THbWebViewHost.Paint;
{$IFDEF MSWINDOWS}
var
  LGraphics: TGPGraphics;
  LTokens: THbTokens;
  LIsDark: Boolean;
  LPad, LRadius, LDotSz, LY: Single;
  LCardR, LBadgeR, LFallbackR: TGPRectF;
  LPath: TGPGraphicsPath;
  LTitleFont, LBodyFont, LBadgeFont: TGPFont;
  LBadgeText: string;
  LDotColor: TAlphaColor;
{$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  LTokens := GetTokens;
  LIsDark := RelativeLuminance(LTokens.Surface) < 0.25;
  LGraphics := TGPGraphics.Create(Canvas.Handle);
  try
    LGraphics.SetSmoothingMode(SmoothingModeAntiAlias);
    LGraphics.SetPixelOffsetMode(PixelOffsetModeHighQuality);
    LGraphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);
    LGraphics.FillRectangle(
      THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.SurfaceAlt)),
      0.0, 0.0, Single(Width), Single(Height));
    if FState = wvsReady then Exit;

    LPad := ScaleDIP(FCardPaddingDip);
    LRadius := ScaleDIP(FCardRadiusDip);
    LCardR := MakeRect(LPad + 0.5, LPad + 0.5,
      Max(40.0, Width - LPad * 2.0 - 1.0), Max(40.0, Height - LPad * 2.0 - 1.0));
    DrawWebRoundedSurface(LGraphics, LCardR, LRadius, LTokens.Surface, LTokens.Border, 1, LIsDark);

    case FState of
      wvsInitializing: begin LBadgeText := '初始化中'; LDotColor := LTokens.Info; end;
      wvsDegraded: begin LBadgeText := '降级卡片'; LDotColor := LTokens.Warning; end;
      else begin LBadgeText := '待启动 WebView2'; LDotColor := LTokens.Primary; end;
    end;

    LBadgeR := MakeRect(LCardR.X + ScaleDIP(16.0), LCardR.Y + ScaleDIP(16.0),
      ScaleDIP(116.0), ScaleDIP(24.0));
    LPath := HbCreateRoundRectPath(LBadgeR, LBadgeR.Height * 0.5);
    try
      LGraphics.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LDotColor, 34)), LPath);
      LGraphics.DrawPath(THbGdiPlusScratchpad.Pen(HbColorToARGB(LDotColor, 110), 1.0), LPath);
    finally
      LPath.Free;
    end;
    LDotSz := ScaleDIP(7.0);
    LGraphics.FillEllipse(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LDotColor)),
      LBadgeR.X + ScaleDIP(10.0), LBadgeR.Y + (LBadgeR.Height - LDotSz) * 0.5, LDotSz, LDotSz);

    LBadgeFont := GetCachedFont(LTokens.FontFamily, ScaleDIP(LTokens.SizeXS), FontStyleBold);
    LGraphics.DrawString(LBadgeText, Length(LBadgeText), LBadgeFont,
      MakeRect(LBadgeR.X + ScaleDIP(22.0), LBadgeR.Y, LBadgeR.Width - ScaleDIP(26.0), LBadgeR.Height),
      THbGdiPlusScratchpad.StringFormatNear, THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LDotColor)));

    LY := LBadgeR.Y + LBadgeR.Height + ScaleDIP(12.0);
    LTitleFont := GetCachedFont(LTokens.FontFamily, ScaleDIP(LTokens.SizeM), FontStyleBold);
    LGraphics.DrawString(FDegradedTitle, Length(FDegradedTitle), LTitleFont,
      MakeRect(LCardR.X + ScaleDIP(16.0), LY, LCardR.Width - ScaleDIP(32.0), ScaleDIP(24.0)),
      THbGdiPlusScratchpad.StringFormatNear, THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Ink)));

    LY := LY + ScaleDIP(28.0);
    LBodyFont := GetCachedFont(LTokens.FontFamily, ScaleDIP(LTokens.SizeS), FontStyleRegular);
    LGraphics.DrawString(FDegradedReason, Length(FDegradedReason), LBodyFont,
      MakeRect(LCardR.X + ScaleDIP(16.0), LY, LCardR.Width - ScaleDIP(32.0), ScaleDIP(22.0)),
      THbGdiPlusScratchpad.StringFormatNear, THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.InkMuted)));

    if FFallbackText <> '' then
    begin
      LY := LY + ScaleDIP(28.0);
      LFallbackR := MakeRect(LCardR.X + ScaleDIP(16.0), LY, LCardR.Width - ScaleDIP(32.0),
        Max(24.0, (LCardR.Y + LCardR.Height) - LY - ScaleDIP(14.0)));
      LPath := HbCreateRoundRectPath(LFallbackR, ScaleDIP(8.0));
      try
        LGraphics.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Sunken)), LPath);
        LGraphics.DrawPath(THbGdiPlusScratchpad.Pen(HbColorToARGB(LTokens.Border), 1.0), LPath);
      finally
        LPath.Free;
      end;
      LGraphics.DrawString(FFallbackText, Length(FFallbackText), LBodyFont,
        MakeRect(LFallbackR.X + ScaleDIP(10.0), LFallbackR.Y + ScaleDIP(8.0),
          Max(10.0, LFallbackR.Width - ScaleDIP(20.0)), Max(10.0, LFallbackR.Height - ScaleDIP(16.0))),
        THbGdiPlusScratchpad.StringFormatNear, THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(LTokens.Ink)));
    end;
  finally
    LGraphics.Free;
  end;
  {$ENDIF}
end;

initialization

finalization
  THbWebViewEnvPool.ReleaseInstance;

end.
