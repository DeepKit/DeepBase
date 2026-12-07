{ ============================================================================
  DeepBase.Browser.Engine.WebView2
  ---------------------------------------------------------------------------
  Version     : 1.0
  Description : WebView2 default engine implementation for the Browser
                Automation framework. Wraps WebView4Delphi's TWVBrowser
                and implements IBrowserSession + IBrowserSessionAsync.
                Requires WebView4Delphi package and Microsoft Edge WebView2
                Runtime to be installed.
  Status      : 待接依赖。依赖件（uWVBrowser/uWVTypes/uWVInterfaces 等十件同级外部单元）
                未随仓提供，且全仓无任何工程定义 USE_WEBVIEW2，因此本单元实体整段被编译掉、
                不参与任何编译面，在构建归属门禁中按 O1 孤儿持续报红——这是预期状态，
                不得改为录入门禁基线来消音。接入路径 = 把 WebView4Delphi 落到
                ThirdParty/Browser/ 下并在消费工程打开该开关。
                缺口取证：CodeReview/20260923-AUDIT-甲-D6-证据/D6-段3-02。
  ============================================================================ }

unit DeepBase.Browser.Engine.WebView2;

interface

{$IFDEF USE_WEBVIEW2}

uses
  Winapi.ActiveX,
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.Threading,
  System.JSON,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.ExtCtrls,
  DeepBase.Browser.Types,
  DeepBase.BrowserAutomation,
  uWVBrowser,
  uWVWinControl,
  uWVWindowParent,
  uWVTypes,
  uWVConstants,
  uWVTypeLibrary,
  uWVLoader,
  uWVInterfaces,
  uWVCoreWebView2Args,
  uWVBrowserBase;

type
  TWebView2BrowserSession = class(TInterfacedObject,
    IBrowserSession, IBrowserSessionAsync, IBrowserMessageReceiver,
    IBrowserDevToolsSubscription)
  private
    FBrowser: TWVBrowser;
    FWindowParent: TWVWindowParent;
    FOwner: TWinControl;
    FProfileName: string;
    FUserDataFolder: string;
    FOnDevToolsEvent: TProc<string, string>;  // BUG-012: DevTools event callback
    FReady: Boolean;
    FLastError: string;
    FCurrentUrl: string;
    FSessionId: TBrowserSessionId;

    // BUG-BA-014 fix: per-call CDP routing instead of shared instance fields.
    FCDPCalls: TDictionary<Integer, TObject>;  // Integer -> TPendingCDPCall
    FCDPCallsLock: TCriticalSection;
    FNextCallId: Integer;
    FDevToolsPending: TStringList;  // P0-6: 未就绪时缓存的 DevTools 事件名

    // FEAT-R3-002 (E-002) fix: track in-flight async tasks so Destroy can wait
    // for them. NavigateAsync/ExecuteScriptAsync/EvaluateScriptAsync/
    // CaptureScreenshotAsync return TTask.Run(LProc) whose closure captures
    // Self; Destroy previously freed Self while tasks were still running → UAF.
    FAsyncTasks: TList<ITask>;
    FAsyncTasksLock: TCriticalSection;

    FNavigationEvent: TEvent;  // BUG-BA-021 fix: real wait for navigation completion
    FNavigationOk: Boolean;
    // H3 fix: serialize concurrent Navigate calls (shared FNavigationEvent).
    FNavigateMutex: TCriticalSection;

    FScreenshotStream: TMemoryStream;
    FScreenshotReady: Boolean;
    FScreenshotEvent: TEvent;
    // H4 fix: serialize concurrent Screenshot calls (shared FScreenshotStream).
    FScreenshotMutex: TCriticalSection;

    // C6 fix: callback for window.chrome.webview.postMessage payloads.
    // Wired by ResponseWaiter et al. to receive JS-side notifications.
    FOnWebMessage: TProc<string>;

    procedure BrowserAfterCreated(Sender: TObject);
    procedure BrowserNavigationCompleted(Sender: TObject;
      const AWebView: ICoreWebView2;
      const AArgs: ICoreWebView2NavigationCompletedEventArgs);
    procedure BrowserInitializationError(Sender: TObject;
      AErrorCode: HResult; const AErrorMessage: wvstring);
    procedure BrowserCapturePreviewCompleted(Sender: TObject;
      ARestult: HResult);
    procedure BrowserCallDevToolsProtocolMethodCompleted(
      Sender: TObject; AResult: HResult;
      const AResultObjectAsJson: wvstring;
      AExecutionId: Integer);
    procedure BrowserWebMessageReceived(Sender: TObject;
      const AWebView: ICoreWebView2;
      const AArgs: ICoreWebView2WebMessageReceivedEventArgs);
    // BUG-012 fix: DevTools event outlet
    procedure BrowserDevToolsProtocolEventReceived(Sender: TObject;
      const AWebView: ICoreWebView2;
      const AArgs: ICoreWebView2DevToolsProtocolEventReceivedEventArgs;
      const AEventName: wvstring; AEventID: Integer);

    // C7 fix: marshal a COM call to the main (STA) thread.
    procedure OnMainThread(AProc: TThreadProcedure);
    // C7 fix: pump messages while waiting if called from main thread,
    // simple WaitFor otherwise.
    function WaitForEventSafe(AEvent: TEvent;
      ATimeoutMs: Cardinal): TWaitResult;

    function CallCDPSync(const AMethod, AParams: string;
      ATimeoutMs: Integer): string;
    function WaitForReady(ATimeoutMs: Integer): Boolean;
    // FEAT-R3-002 (E-002): run LProc as a task AND register it for
    // Destroy-time waiting, so the closure (which captures Self) cannot
    // outlive the instance.
    function RunTrackedAsync(const LProc: TProc): ITask;
    procedure WaitForAsyncTasks;
  public
    constructor Create(AOwner: TWinControl); overload;
    constructor Create(AOwner: TWinControl; const AProfileName: string); overload;
    /// <summary>按独立 UserDataFolder 创建会话（可再叠 ProfileName）。
    /// 用于多账号物理隔离：CreateBrowser(..., False) 自建 Environment。</summary>
    constructor Create(AOwner: TWinControl; const AUserDataFolder,
      AProfileName: string); overload;
    destructor Destroy; override;

    /// <summary>供下游会话池直接创建隔离会话，避免绕 Registry 工厂。</summary>
    class function CreateWithUserDataFolder(AOwner: TWinControl;
      const AUserDataFolder: string;
      const AProfileName: string = ''): IBrowserSession; static;

    { IBrowserSession }
    function IsReady: Boolean;
    function GetSessionId: TBrowserSessionId;
    function GetState: TBrowserSessionState;
    function GetCurrentUrl: string;
    function GetLastError: string;
    function Navigate(const AUrl: string; ATimeoutMs: Integer;
      out AError: string): Boolean;
    function ExecuteScript(const AScript: string;
      out AError: string): Boolean;
    function EvaluateScript(const AScript: string;
      ATimeoutMs: Integer; out AJsonResult, AError: string): Boolean;
    function CallDevToolsProtocol(const AMethod, AParams: string;
      ATimeoutMs: Integer; out AJsonResult, AError: string): Boolean;
    function CaptureScreenshot(out AImage: TBytes;
      out AError: string): Boolean;
    function AsAutomationSession: IBrowserAutomationSession;

    { IBrowserSessionAsync }
    function NavigateAsync(const AUrl: string; ATimeoutMs: Integer;
      ACallback: TProc<Boolean, string>): ITask;
    function ExecuteScriptAsync(const AScript: string;
      ACallback: TProc<Boolean, string>): ITask;
    function EvaluateScriptAsync(const AScript: string;
      ATimeoutMs: Integer;
      ACallback: TProc<Boolean, string, string>): ITask;
    function CaptureScreenshotAsync(
      ACallback: TProc<Boolean, TBytes, string>): ITask;

    { IBrowserMessageReceiver }
    procedure SetMessageHandler(AHandler: TProc<string>);
    procedure ClearMessageHandler;

    { IBrowserDevToolsSubscription (P0-6) }
    procedure SetDevToolsEventHandler(AHandler: TProc<string, string>);
    function SubscribeToDevToolsEvent(const AEventName: string): Boolean;

    property Browser: TWVBrowser read FBrowser;
    property WindowParent: TWVWindowParent read FWindowParent;
    property Ready: Boolean read FReady;
    // C6 fix: assign to receive postMessage(json) from JS.
    property OnWebMessage: TProc<string> read FOnWebMessage write FOnWebMessage;
    // BUG-012 fix: assign to receive CDP DevTools events (Method, ParamsJson)
    property OnDevToolsEvent: TProc<string, string> read FOnDevToolsEvent write FOnDevToolsEvent;
  end;

procedure InitializeWebView2(
  const AUserDataFolder: string = '';
  AEnableExtensions: Boolean = False);

// C5 fix: register a function that yields the TWinControl host owner.
// Called by the registry-driven factory at session-creation time.
procedure SetWebView2OwnerProvider(AProvider: TFunc<TWinControl>);

implementation

uses
  System.Diagnostics,
  DeepBase.Browser.Registry,
  DeepBase.Browser.AutomationAdapter,
  DeepBase.Logging;

type
  // BUG-BA-014 fix: per-call CDP state. Each CallCDPSync allocates one.
  TPendingCDPCall = class
    Event: TEvent;
    ResultJson: string;
    Success: Boolean;
    constructor Create;
    destructor Destroy; override;
  end;

constructor TPendingCDPCall.Create;
begin
  inherited Create;
  Event := TEvent.Create(nil, True, False, '');
  Success := False;
end;

destructor TPendingCDPCall.Destroy;
begin
  Event.Free;
  inherited;
end;

var
  GWebView2Initialized: Boolean = False;
  GWebView2OwnerProvider: TFunc<TWinControl> = nil;

procedure ApplyWebView2LoaderConfig;
var
  LLoaderDll: string;
begin
  if GlobalWebView2Loader = nil then
    Exit;

  LLoaderDll := GetEnvironmentVariable('WEBVIEW2_LOADER_DLL');
  if LLoaderDll <> '' then
    GlobalWebView2Loader.LoaderDllPath := LLoaderDll;
end;

procedure SetWebView2OwnerProvider(AProvider: TFunc<TWinControl>);
begin
  GWebView2OwnerProvider := AProvider;
end;

procedure InitializeWebView2(const AUserDataFolder: string;
  AEnableExtensions: Boolean);
var
  LFolder: string;
begin
  if GWebView2Initialized then
    Exit;

  if GlobalWebView2Loader = nil then
  begin
    if AUserDataFolder <> '' then
      LFolder := AUserDataFolder
    else
      LFolder := ExtractFilePath(ParamStr(0)) + 'Data\Browser';

    GlobalWebView2Loader := TWVLoader.Create(nil);
    GlobalWebView2Loader.UserDataFolder := LFolder;
    GlobalWebView2Loader.ShowMessageDlg := False;
    GlobalWebView2Loader.AreBrowserExtensionsEnabled := AEnableExtensions;
    ApplyWebView2LoaderConfig;
  end;

  if not GlobalWebView2Loader.Initialized then
  begin
    GlobalWebView2Loader.ShowMessageDlg := False;
    GlobalWebView2Loader.AreBrowserExtensionsEnabled := AEnableExtensions;
    ApplyWebView2LoaderConfig;
  end;

  if not GlobalWebView2Loader.Initialized then
    GlobalWebView2Loader.StartWebView2;

  // B-002: Only flag initialized when loader is actually ready.
  // StartWebView2 is async — the flag must not be set until
  // GlobalWebView2Loader.Initialized reflects true.
  GWebView2Initialized := GlobalWebView2Loader.Initialized;
end;

{ TWebView2BrowserSession }

constructor TWebView2BrowserSession.Create(AOwner: TWinControl);
begin
  inherited Create;
  FOwner := AOwner;
  FReady := False;
  FSessionId := TGUID.NewGuid.ToString;

  // BUG-BA-014 fix: dictionary of in-flight CDP calls
  FCDPCalls := TDictionary<Integer, TObject>.Create;
  FCDPCallsLock := TCriticalSection.Create;
  FNextCallId := 0;

  // FEAT-R3-002 (E-002) fix: in-flight async task tracking
  FAsyncTasks := TList<ITask>.Create;
  FAsyncTasksLock := TCriticalSection.Create;

  // BUG-BA-021 fix: navigation completion event
  FNavigationEvent := TEvent.Create(nil, True, False, '');
  FNavigateMutex := TCriticalSection.Create;       // H3 fix
  FScreenshotMutex := TCriticalSection.Create;     // H4 fix

  FScreenshotEvent := TEvent.Create(nil, True, False, '');
  FScreenshotStream := TMemoryStream.Create;

  FWindowParent := TWVWindowParent.Create(AOwner);
  FWindowParent.Align := alClient;
  if AOwner <> nil then
    FWindowParent.Parent := AOwner;

  FBrowser := TWVBrowser.Create(AOwner);
  FWindowParent.Browser := FBrowser;
  FBrowser.OnAfterCreated := BrowserAfterCreated;
  FBrowser.OnNavigationCompleted := BrowserNavigationCompleted;
  FBrowser.OnInitializationError := BrowserInitializationError;
  FBrowser.OnCapturePreviewCompleted :=
    BrowserCapturePreviewCompleted;
  FBrowser.OnCallDevToolsProtocolMethodCompleted :=
    BrowserCallDevToolsProtocolMethodCompleted;
  // C6 fix: subscribe to JS-side window.chrome.webview.postMessage
  FBrowser.OnWebMessageReceived := BrowserWebMessageReceived;
  // BUG-012 fix: subscribe to CDP DevTools protocol events
  FBrowser.OnDevToolsProtocolEventReceived := BrowserDevToolsProtocolEventReceived;

  // Profile / UserDataFolder 必须在 CreateBrowser 之前设置
  if FProfileName <> '' then
    FBrowser.ProfileName := wvstring(FProfileName);
  if FUserDataFolder <> '' then
  begin
    ForceDirectories(FUserDataFolder);
    FBrowser.UserDataFolder := wvstring(FUserDataFolder);
  end;

  InitializeWebView2;
  if GlobalWebView2Loader.Initialized then
  begin
    // 独立 UserDataFolder → 自建 Environment，不复用全局默认环境（否则仍落同一 profile）
    // 透传全局 Loader 的代理等参数到每个独立 Environment
    if FUserDataFolder <> '' then
    begin
      if (GlobalWebView2Loader <> nil) and
         (string(GlobalWebView2Loader.AdditionalBrowserArguments) <> '') then
        FBrowser.AdditionalBrowserArguments :=
          GlobalWebView2Loader.AdditionalBrowserArguments;
      FBrowser.CreateBrowser(FWindowParent.Handle, False);
    end
    else
      FBrowser.CreateBrowser(FWindowParent.Handle);
  end
  else
    Logger.Warn('WebView2 loader not yet initialized',
      'TWebView2BrowserSession');
end;

constructor TWebView2BrowserSession.Create(AOwner: TWinControl; const AProfileName: string);
begin
  FProfileName := AProfileName;
  Create(AOwner);
end;

constructor TWebView2BrowserSession.Create(AOwner: TWinControl;
  const AUserDataFolder, AProfileName: string);
begin
  FUserDataFolder := Trim(AUserDataFolder);
  FProfileName := AProfileName;
  Create(AOwner);
end;

class function TWebView2BrowserSession.CreateWithUserDataFolder(
  AOwner: TWinControl; const AUserDataFolder, AProfileName: string): IBrowserSession;
begin
  Result := TWebView2BrowserSession.Create(AOwner, AUserDataFolder, AProfileName);
end;

destructor TWebView2BrowserSession.Destroy;
var
  LObj: TObject;
begin
  // FEAT-R3-002 (E-002): MUST wait for in-flight async tasks FIRST. Their
  // closures capture Self and call instance methods (Navigate/ExecuteScript/
  // EvaluateScript/CaptureScreenshot); freeing Self before they finish → UAF.
  // Bounded 5s/task so a stuck task cannot deadlock teardown forever.
  WaitForAsyncTasks;

  // B-035: Drain CDP calls and free lock BEFORE stopping browser.
  // FBrowser.Stop can trigger callbacks that access FCDPCallsLock.
  FCDPCallsLock.Enter;
  try
    for LObj in FCDPCalls.Values do
      LObj.Free;
    FCDPCalls.Clear;
  finally
    FCDPCallsLock.Leave;
  end;
  FCDPCalls.Free;
  FCDPCallsLock.Free;

  FBrowser.Stop;
  FBrowser.Free;
  FWindowParent.Free;
  FScreenshotStream.Free;
  FScreenshotEvent.Free;
  FNavigationEvent.Free;
  FNavigateMutex.Free;
  FScreenshotMutex.Free;

  // FEAT-R3-002 (E-002): async task tracking containers (tasks already
  // released by WaitForAsyncTasks, which drained the list under the lock).
  FAsyncTasksLock.Free;
  FAsyncTasks.Free;

  inherited;
end;

procedure TWebView2BrowserSession.BrowserAfterCreated(Sender: TObject);
begin
  FReady := True;
  FWindowParent.UpdateSize;
  if FBrowser.CoreWebView2Settings <> nil then
  begin
    FBrowser.CoreWebView2Settings.IsScriptEnabled := True;
    FBrowser.CoreWebView2Settings.AreDefaultScriptDialogsEnabled := True;
  end;
  // P0-6 fix: 浏览器就绪后补订阅先前缓存的 DevTools 事件
  if FDevToolsPending <> nil then
  try
    for var LEventName in FDevToolsPending do
      FBrowser.SubscribeToDevToolsProtocolEvent(LEventName);
    Logger.InfoFmt('DevTools pending subscriptions flushed: %d',
      [FDevToolsPending.Count], 'TWebView2BrowserSession');
  finally
    FDevToolsPending.Free;
    FDevToolsPending := nil;
  end;
  Logger.InfoFmt('WebView2 session created: %s',
    [FSessionId], 'TWebView2BrowserSession');
end;

procedure TWebView2BrowserSession.BrowserNavigationCompleted(
  Sender: TObject; const AWebView: ICoreWebView2;
  const AArgs: ICoreWebView2NavigationCompletedEventArgs);
var
  LIsSuccess: Integer;
begin
  FCurrentUrl := FBrowser.Source;
  // BUG-BA-021 fix: signal Navigate's WaitFor
  if AArgs.Get_IsSuccess(LIsSuccess) = S_OK then
    FNavigationOk := LIsSuccess <> 0
  else
    FNavigationOk := True;
  FNavigationEvent.SetEvent;
end;

procedure TWebView2BrowserSession.BrowserInitializationError(
  Sender: TObject; AErrorCode: HResult;
  const AErrorMessage: wvstring);
begin
  FLastError := string(AErrorMessage);
  Logger.ErrorFmt('WebView2 init error: %s (%d)',
    [FLastError, AErrorCode], 'TWebView2BrowserSession');
end;

procedure TWebView2BrowserSession.BrowserCapturePreviewCompleted(
  Sender: TObject; ARestult: HResult);
begin
  FScreenshotReady := (ARestult = S_OK);
  FScreenshotEvent.SetEvent;
end;

procedure TWebView2BrowserSession.
  BrowserCallDevToolsProtocolMethodCompleted(
  Sender: TObject; AResult: HResult;
  const AResultObjectAsJson: wvstring;
  AExecutionId: Integer);
var
  LObj: TObject;
  LCall: TPendingCDPCall;
begin
  // BUG-BA-014 fix: route by AExecutionId, no shared state
  FCDPCallsLock.Enter;
  try
    if not FCDPCalls.TryGetValue(AExecutionId, LObj) then
      Exit;
  finally
    FCDPCallsLock.Leave;
  end;

  LCall := LObj as TPendingCDPCall;
  if AResult = S_OK then
  begin
    LCall.ResultJson := string(AResultObjectAsJson);
    LCall.Success := True;
  end
  else
  begin
    LCall.ResultJson := '';
    LCall.Success := False;
  end;
  LCall.Event.SetEvent;
end;

procedure TWebView2BrowserSession.BrowserWebMessageReceived(
  Sender: TObject; const AWebView: ICoreWebView2;
  const AArgs: ICoreWebView2WebMessageReceivedEventArgs);
var
  LJson: wvstring;
  LRaw: PWideChar;
  LHandler: TProc<string>;
begin
  // C6 fix: dispatch JS postMessage payloads to a registered handler.
  // The handler runs on the main (UI) thread, same as this event.
  LRaw := nil;
  if AArgs.Get_WebMessageAsJson(LRaw) <> S_OK then Exit;
  try
    LJson := LRaw;
  finally
    CoTaskMemFree(LRaw);
  end;
  LHandler := FOnWebMessage;
  if Assigned(LHandler) then
  try
    LHandler(string(LJson));
  except
    on E: Exception do
      Logger.ErrorFmt('OnWebMessage handler raised: %s',
        [E.Message], 'TWebView2BrowserSession');
  end;
end;

// BUG-012 fix: DevTools protocol event outlet.
// WebView2 fires this for every CDP event the browser emits.
// Forward to FOnDevToolsEvent so TCDPStrategy (or any consumer) can process.
procedure TWebView2BrowserSession.BrowserDevToolsProtocolEventReceived(
  Sender: TObject; const AWebView: ICoreWebView2;
  const AArgs: ICoreWebView2DevToolsProtocolEventReceivedEventArgs;
  const AEventName: wvstring; AEventID: Integer);
var
  LParamsJson: PWideChar;
  LParams: string;
  LHandler: TProc<string, string>;
begin
  if not Assigned(AArgs) then Exit;
  LParamsJson := nil;
  AArgs.Get_ParameterObjectAsJson(LParamsJson);
  try
    LParams := string(LParamsJson);
  finally
    if Assigned(LParamsJson) then
      CoTaskMemFree(LParamsJson);
  end;
  LHandler := FOnDevToolsEvent;
  if Assigned(LHandler) then
  try
    LHandler(string(AEventName), LParams);
  except
    on E: Exception do
      Logger.ErrorFmt('OnDevToolsEvent handler raised: %s',
        [E.Message], 'TWebView2BrowserSession');
  end;
end;

procedure TWebView2BrowserSession.OnMainThread(AProc: TThreadProcedure);
begin
  // C7 fix: WebView2 COM objects are STA-bound to the thread that created
  // them (the main thread). Worker threads must marshal calls.
  if (MainThreadID = TThread.CurrentThread.ThreadID) then
    AProc()
  else
    TThread.Synchronize(nil, AProc);
end;

function TWebView2BrowserSession.WaitForEventSafe(AEvent: TEvent;
  ATimeoutMs: Cardinal): TWaitResult;
var
  LElapsed: Cardinal;
  LStep: Cardinal;
begin
  // C7 fix: if called from main thread, plain WaitFor would block the
  // message pump and prevent WebView2 callbacks from running -> deadlock.
  // Pump messages periodically while waiting.
  if MainThreadID <> TThread.CurrentThread.ThreadID then
  begin
    Result := AEvent.WaitFor(ATimeoutMs);
    Exit;
  end;

  LElapsed := 0;
  LStep := 50;
  while True do
  begin
    Result := AEvent.WaitFor(LStep);
    if Result = wrSignaled then Exit;
    Inc(LElapsed, LStep);
    if (ATimeoutMs <> INFINITE) and (LElapsed >= ATimeoutMs) then
    begin
      Result := wrTimeout;
      Exit;
    end;
    Application.ProcessMessages;
  end;
end;

function TWebView2BrowserSession.CallCDPSync(
  const AMethod, AParams: string;
  ATimeoutMs: Integer): string;
var
  LCall: TPendingCDPCall;
  LId: Integer;
  LWaitResult: TWaitResult;
begin
  LCall := TPendingCDPCall.Create;
  try
    FCDPCallsLock.Enter;
    try
      Inc(FNextCallId);
      if FNextCallId <= 0 then
        FNextCallId := 1;  // skip 0 to avoid colliding with default
      LId := FNextCallId;
      FCDPCalls.Add(LId, LCall);
    finally
      FCDPCallsLock.Leave;
    end;

    try
      // C7 fix: COM call must be on main thread
      OnMainThread(procedure
      begin
        FBrowser.CallDevToolsProtocolMethod(AMethod, AParams, LId);
      end);

      LWaitResult := WaitForEventSafe(LCall.Event, Cardinal(ATimeoutMs));

      if LWaitResult <> wrSignaled then
      begin
        FLastError := 'CDP timeout';
        Exit('');
      end;

      if not LCall.Success then
      begin
        FLastError := 'CDP failed';
        Exit('');
      end;

      Result := LCall.ResultJson;
    finally
      FCDPCallsLock.Enter;
      try
        FCDPCalls.Remove(LId);
      finally
        FCDPCallsLock.Leave;
      end;
    end;
  finally
    LCall.Free;
  end;
end;

function TWebView2BrowserSession.WaitForReady(
  ATimeoutMs: Integer): Boolean;
var
  LTimer: TStopwatch;
begin
  // H3 fix: only pump messages on the main thread. From a worker thread,
  // ProcessMessages is unsafe (it can dispatch UI events to background
  // contexts that expect the main thread).
  LTimer := TStopwatch.StartNew;
  while not FReady do
  begin
    if LTimer.ElapsedMilliseconds >= ATimeoutMs then
      Exit(False);
    Sleep(50);
    if MainThreadID = TThread.CurrentThread.ThreadID then
      Application.ProcessMessages;
  end;
  Result := True;
end;

{ FEAT-R3-002 (E-002): run LProc as a task AND register it so Destroy can wait.
  Captures Self via FAsyncTasks/FAsyncTasksLock; the returned ITask is also
  held by the caller, but tracking here ensures Destroy blocks until the
  closure stops touching Self. }
function TWebView2BrowserSession.RunTrackedAsync(const LProc: TProc): ITask;
begin
  Result := TTask.Run(LProc);
  FAsyncTasksLock.Enter;
  try
    FAsyncTasks.Add(Result);
  finally
    FAsyncTasksLock.Leave;
  end;
end;

{ FEAT-R3-002 (E-002): wait for every in-flight async task (bounded), so the
  closure that captured Self can no longer run before Self is freed. Pruned
  tasks (already-completed) drop out cheaply. }
procedure TWebView2BrowserSession.WaitForAsyncTasks;
var
  LSnap: TArray<ITask>;
  LTask: ITask;
begin
  FAsyncTasksLock.Enter;
  try
    LSnap := FAsyncTasks.ToArray;
    FAsyncTasks.Clear;
  finally
    FAsyncTasksLock.Leave;
  end;
  for LTask in LSnap do
  begin
    try
      // Bounded wait so a hung task cannot deadlock Destroy forever; the
      // task object is released (refcount drop) after the loop regardless.
      LTask.Wait(5000);
    except
      // Ignore WaitFor failures (timeout/AV) — Self is being torn down; we
      // cannot salvage a stuck task, and re-raising would mask teardown.
    end;
  end;
end;

{ IBrowserSession }

function TWebView2BrowserSession.IsReady: Boolean;
begin
  Result := FReady;
end;


function TWebView2BrowserSession.GetSessionId: TBrowserSessionId;
begin
  Result := FSessionId;
end;

function TWebView2BrowserSession.GetState: TBrowserSessionState;
begin
  if not FReady then
    Exit(bssInitializing);
  Result := bssReady;
end;

function TWebView2BrowserSession.GetCurrentUrl: string;
begin
  Result := FCurrentUrl;
end;

function TWebView2BrowserSession.GetLastError: string;
begin
  Result := FLastError;
end;

function TWebView2BrowserSession.Navigate(
  const AUrl: string; ATimeoutMs: Integer;
  out AError: string): Boolean;
var
  LWaitResult: TWaitResult;
  LWaitMs: Cardinal;
begin
  AError := '';
  if not FReady then
  begin
    AError := 'Browser not ready';
    Exit(False);
  end;

  // H3 fix: serialize concurrent Navigate calls (we share FNavigationEvent
  // / FNavigationOk so they would otherwise race).
  FNavigateMutex.Enter;
  try
    // BUG-BA-021 fix: actually wait for NavigationCompleted before returning
    FNavigationEvent.ResetEvent;
    FNavigationOk := False;
    // C7 fix: COM call must be on main thread
    OnMainThread(procedure
    begin
      FBrowser.Navigate(AUrl);
    end);

    if ATimeoutMs <= 0 then
      LWaitMs := 30000  // sane default for navigation
    else
      LWaitMs := Cardinal(ATimeoutMs);

    LWaitResult := WaitForEventSafe(FNavigationEvent, LWaitMs);
    if LWaitResult <> wrSignaled then
    begin
      AError := 'Navigation timeout';
      Exit(False);
    end;

    if not FNavigationOk then
    begin
      AError := 'Navigation failed';
      Exit(False);
    end;

    Result := True;
  finally
    FNavigateMutex.Leave;
  end;
end;

function TWebView2BrowserSession.ExecuteScript(
  const AScript: string; out AError: string): Boolean;
begin
  AError := '';
  if not FReady then
  begin
    AError := 'Browser not ready';
    Exit(False);
  end;
  // C7 fix: COM call on main thread
  OnMainThread(procedure
  begin
    FBrowser.ExecuteScript(AScript);
  end);
  Result := True;
end;

function TWebView2BrowserSession.EvaluateScript(
  const AScript: string; ATimeoutMs: Integer;
  out AJsonResult, AError: string): Boolean;

  // H6 fix: Runtime.evaluate returns
  //   {"result":{"type":"...", "value":<actual>, ...}, "exceptionDetails":...}
  // Unwrap so callers (TryJsonBool, BrowserAutomation.Runner) see the
  // actual return value rather than the CDP envelope.
  function UnwrapCdpResult(const ARaw: string;
    out AUnwrapped, AException: string): Boolean;
  var
    LRoot: TJSONValue;
    LObj: TJSONObject;
    LExceptionDetails: TJSONValue;
    LResultObj: TJSONValue;
    LValue: TJSONValue;
  begin
    Result := False;
    AUnwrapped := ARaw;
    AException := '';
    LRoot := TJSONObject.ParseJSONValue(ARaw);
    if LRoot = nil then Exit;
    try
      if not (LRoot is TJSONObject) then Exit;
      LObj := LRoot as TJSONObject;

      // Surface JS exceptions
      LExceptionDetails := LObj.GetValue('exceptionDetails');
      if LExceptionDetails <> nil then
      begin
        AException := LExceptionDetails.ToJSON;
        AUnwrapped := '';
        Exit(True);
      end;

      LResultObj := LObj.GetValue('result');
      if (LResultObj = nil) or not (LResultObj is TJSONObject) then Exit;
      LValue := (LResultObj as TJSONObject).GetValue('value');
      if LValue = nil then
      begin
        // Could be undefined or unserializable
        AUnwrapped := 'null';
        Exit(True);
      end;
      AUnwrapped := LValue.ToJSON;
      Result := True;
    finally
      LRoot.Free;
    end;
  end;

var
  LResult, LUnwrapped, LException: string;
begin
  AError := '';
  AJsonResult := '';
  if not FReady then
  begin
    AError := 'Browser not ready';
    Exit(False);
  end;

  LResult := CallCDPSync('Runtime.evaluate',
    '{"expression":' + JsStringLiteral(AScript) +
    ',"returnByValue":true,"awaitPromise":true}',
    ATimeoutMs);

  if LResult = '' then
  begin
    AError := FLastError;
    Exit(False);
  end;

  if UnwrapCdpResult(LResult, LUnwrapped, LException) then
  begin
    if LException <> '' then
    begin
      AError := 'JS exception: ' + LException;
      Exit(False);
    end;
    AJsonResult := LUnwrapped;
    Result := True;
  end
  else
  begin
    // Couldn't parse - hand the raw envelope back so caller can salvage
    AJsonResult := LResult;
    Result := True;
  end;
end;

function TWebView2BrowserSession.CallDevToolsProtocol(
  const AMethod, AParams: string; ATimeoutMs: Integer;
  out AJsonResult, AError: string): Boolean;
var
  LResult: string;
begin
  AError := '';
  AJsonResult := '';
  if not FReady then
  begin
    AError := 'Browser not ready';
    Exit(False);
  end;

  LResult := CallCDPSync(AMethod, AParams, ATimeoutMs);

  if LResult = '' then
  begin
    AError := FLastError;
    Exit(False);
  end;

  AJsonResult := LResult;
  Result := True;
end;

{ IBrowserDevToolsSubscription (P0-6 fix: CDP 事件桥接) }

procedure TWebView2BrowserSession.SetDevToolsEventHandler(
  AHandler: TProc<string, string>);
begin
  FOnDevToolsEvent := AHandler;
end;

function TWebView2BrowserSession.SubscribeToDevToolsEvent(
  const AEventName: string): Boolean;
begin
  Result := False;
  if (not FReady) or (FBrowser = nil) then
  begin
    // P0-6 fix: 浏览器未就绪时缓存, BrowserAfterCreated 后补订阅
    if FDevToolsPending = nil then
      FDevToolsPending := TStringList.Create;
    FDevToolsPending.Add(AEventName);
    Logger.InfoFmt('DevTools event queued (browser not ready): %s',
      [AEventName], 'TWebView2BrowserSession');
    Exit(True);   // 视为已接受 (延迟订阅)
  end;
  try
    // WebView4Delphi 原生订阅; 事件经 OnDevToolsProtocolEventReceived →
    // BrowserDevToolsProtocolEventReceived → FOnDevToolsEvent 分发
    Result := FBrowser.SubscribeToDevToolsProtocolEvent(AEventName);
    if Result then
      Logger.InfoFmt('DevTools event subscribed: %s', [AEventName], 'TWebView2BrowserSession')
    else
      Logger.WarnFmt('DevTools event subscribe FAILED: %s', [AEventName], 'TWebView2BrowserSession');
  except
    on E: Exception do
    begin
      Logger.ErrorFmt('SubscribeToDevToolsEvent exception: %s', [E.Message], 'TWebView2BrowserSession');
      Result := False;
    end;
  end;
end;

function TWebView2BrowserSession.CaptureScreenshot(
  out AImage: TBytes; out AError: string): Boolean;
var
  LStream: IStream;
  LWaitResult: TWaitResult;
begin
  AError := '';
  if not FReady then
  begin
    AError := 'Browser not ready';
    Exit(False);
  end;

  // H4 fix: serialize concurrent screenshots (shared FScreenshotStream)
  FScreenshotMutex.Enter;
  try
    FScreenshotReady := False;
    FScreenshotStream.Clear;
    FScreenshotEvent.ResetEvent;
    LStream := TStreamAdapter.Create(FScreenshotStream, soReference) as IStream;

    // C7 fix: COM call on main thread
    OnMainThread(procedure
    begin
      FBrowser.CapturePreview(
        COREWEBVIEW2_CAPTURE_PREVIEW_IMAGE_FORMAT_PNG,
        LStream);
    end);

    LWaitResult := WaitForEventSafe(FScreenshotEvent, 5000);
    if LWaitResult <> wrSignaled then
    begin
      AError := 'Screenshot timeout';
      Exit(False);
    end;

    if not FScreenshotReady then
    begin
      AError := 'Screenshot failed';
      Exit(False);
    end;

    SetLength(AImage, FScreenshotStream.Size);
    if FScreenshotStream.Size > 0 then
    begin
      FScreenshotStream.Position := 0;
      FScreenshotStream.Read(AImage[0], FScreenshotStream.Size);
    end;

    Result := True;
  finally
    FScreenshotMutex.Leave;
  end;
end;

function TWebView2BrowserSession.AsAutomationSession: IBrowserAutomationSession;
begin
  Result := Self as IBrowserAutomationSession;
end;

{ IBrowserMessageReceiver }

procedure TWebView2BrowserSession.SetMessageHandler(
  AHandler: TProc<string>);
begin
  // Field assignment is atomic for reference types; no lock needed for
  // this swap, but readers grab a local copy before invoking (see
  // BrowserWebMessageReceived).
  FOnWebMessage := AHandler;
end;

procedure TWebView2BrowserSession.ClearMessageHandler;
begin
  FOnWebMessage := nil;
end;

{ IBrowserSessionAsync }

function TWebView2BrowserSession.NavigateAsync(
  const AUrl: string; ATimeoutMs: Integer;
  ACallback: TProc<Boolean, string>): ITask;
var
  LProc: TProc;
begin
  LProc :=
    procedure
    var
      LError: string;
      LSuccess: Boolean;
    begin
      LSuccess := Navigate(AUrl, ATimeoutMs, LError);
      if Assigned(ACallback) then
        ACallback(LSuccess, LError);
    end;
  Result := RunTrackedAsync(LProc);
end;

function TWebView2BrowserSession.ExecuteScriptAsync(
  const AScript: string;
  ACallback: TProc<Boolean, string>): ITask;
var
  LProc: TProc;
begin
  LProc :=
    procedure
    var
      LError: string;
      LSuccess: Boolean;
    begin
      LSuccess := ExecuteScript(AScript, LError);
      if Assigned(ACallback) then
        ACallback(LSuccess, LError);
    end;
  Result := RunTrackedAsync(LProc);
end;

function TWebView2BrowserSession.EvaluateScriptAsync(
  const AScript: string; ATimeoutMs: Integer;
  ACallback: TProc<Boolean, string, string>): ITask;
var
  LProc: TProc;
begin
  LProc :=
    procedure
    var
      LResult, LError: string;
      LSuccess: Boolean;
    begin
      LSuccess := EvaluateScript(AScript, ATimeoutMs,
        LResult, LError);
      if Assigned(ACallback) then
        ACallback(LSuccess, LResult, LError);
    end;
  Result := RunTrackedAsync(LProc);
end;

function TWebView2BrowserSession.CaptureScreenshotAsync(
  ACallback: TProc<Boolean, TBytes, string>): ITask;
var
  LProc: TProc;
begin
  LProc :=
    procedure
    var
      LImage: TBytes;
      LError: string;
      LSuccess: Boolean;
    begin
      LSuccess := CaptureScreenshot(LImage, LError);
      if Assigned(ACallback) then
        ACallback(LSuccess, LImage, LError);
    end;
  Result := RunTrackedAsync(LProc);
end;

{ Self-registration }

procedure RegisterWebView2Backend;
var
  LInfo: TBrowserBackendInfo;
begin
  LInfo := Default(TBrowserBackendInfo);
  LInfo.Kind := bbkWebView2;
  LInfo.Name := 'WebView2';
  LInfo.Enabled := True;
  LInfo.Priority := 0;
  LInfo.IsAvailableFunc :=
    function: Boolean
    begin
      Result := GWebView2Initialized and
        (GlobalWebView2Loader <> nil) and
        GlobalWebView2Loader.Initialized;
    end;
  // C5 fix: provide a real FactoryFunc that pulls the host TWinControl from
  // the user-registered owner provider. Without a provider, the factory
  // raises a clear error rather than returning nil.
  LInfo.FactoryFunc :=
    function: IBrowserSession
    var
      LOwner: TWinControl;
    begin
      if not Assigned(GWebView2OwnerProvider) then
        raise EBrowserError.Create(
          'WebView2 backend has no owner provider; ' +
          'call SetWebView2OwnerProvider(...) before requesting a session');
      LOwner := GWebView2OwnerProvider();
      if LOwner = nil then
        raise EBrowserError.Create(
          'WebView2 owner provider returned nil');
      Result := TWebView2BrowserSession.Create(LOwner);
    end;
  TBrowserRegistry.Register(LInfo);
end;

initialization
  RegisterWebView2Backend;

finalization
  // H8 fix: release the global WebView2 loader on shutdown so the WebView2
  // host process and its lock files exit cleanly.
  GWebView2OwnerProvider := nil;
  if GlobalWebView2Loader <> nil then
  begin
    GlobalWebView2Loader.Free;
    GlobalWebView2Loader := nil;
  end;
  GWebView2Initialized := False;

{$ELSE}

implementation

{$ENDIF USE_WEBVIEW2}

end.
