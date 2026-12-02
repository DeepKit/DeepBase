{ ============================================================================
  DeepBase.PluginManager - Plugin Manager
  
  Version: 0.3
  Description: Manages plugin lifecycle including loading, initialization,
               dependency resolution, and unloading.
  
  Thread Safety: LoadPlugin/UnloadPlugin should be called from main thread.
  ============================================================================ }

unit DeepBase.PluginManager;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Generics.Collections,
  System.SyncObjs,
  DeepBase.Plugin;

const
  /// <summary>Default plugins subdirectory name</summary>
  DEFAULT_PLUGINS_DIR = 'Plugins';
  /// <summary>A8 在途计数门禁：卸载前等待在途调用归零的缺省超时（ms）。</summary>
  UNLOAD_DEFAULT_TIMEOUT_MS = 5000;
  
  /// <summary>Plugin registration export name</summary>
  REGISTER_PLUGIN_FUNC = 'RegisterPlugin';

type
  /// <summary>
  /// Internal record to track loaded plugin
  /// </summary>
  TLoadedPlugin = record
    Plugin: IDeepBasePlugin;
    Info: TPluginInfo;
    BPLPath: string;
    PackageHandle: HMODULE;
    LoadOrder: Integer;
  end;
  
  // Callback types for plugin context
  TPluginGetConfigFunc = reference to function(const Key, Default: string): string;
  TPluginSetConfigProc = reference to procedure(const Key, Value: string);
  TPluginTranslateFunc = reference to function(const Text: string): string;
  TPluginLogProc = reference to procedure(const Msg: string; Level: Integer);
  
  /// <summary>
  /// Plugin context implementation providing access to framework services
  /// </summary>
  TPluginContext = class(TInterfacedObject, IDeepBasePluginContext)
  private
    FGetConfigFunc: TPluginGetConfigFunc;
    FSetConfigProc: TPluginSetConfigProc;
    FTranslateFunc: TPluginTranslateFunc;
    FLogProc: TPluginLogProc;
    FRootPath: string;
  public
    constructor Create(
      AGetConfigFunc: TPluginGetConfigFunc;
      ASetConfigProc: TPluginSetConfigProc;
      ATranslateFunc: TPluginTranslateFunc;
      ALogProc: TPluginLogProc;
      const ARootPath: string);
    
    // IDeepBasePluginContext implementation
    function GetConfig(const Key: string; const Default: string = ''): string;
    procedure SetConfig(const Key, Value: string);
    function Translate(const Text: string): string;
    procedure Log(const Message: string; Level: Integer = 1);
    function GetRootPath: string;
    function GetPluginDataPath(const PluginID: TGUID): string;
  end;

  /// <summary>
  /// Immutable snapshot of a loaded plugin used by notification and
  /// unload-all paths so that callbacks can be invoked outside FLock
  /// without racing against concurrent mutations (BIZ2-023).
  /// </summary>
  TLoadedPluginData = record
    Info: TPluginInfo;
    Plugin: IDeepBasePlugin;
    PackageHandle: HMODULE;
  end;

  /// <summary>
  /// Plugin manager - handles plugin lifecycle
  /// </summary>
  TDeepBasePluginManager = class
  private
    FPlugins: TDictionary<TGUID, TLoadedPlugin>;
    FLoadOrder: TList<TGUID>;
    FPluginsDir: string;
    FContext: IDeepBasePluginContext;
    FLock: TObject;
    FNextLoadOrder: Integer;
    { A8 在途计数门禁：线程安全的插件调用在途计数，用于卸载前 drain。 }
    FInFlightCount: Integer;
    FUnloadTimeoutMS: Cardinal;
    
    // Events
    FOnPluginLoaded: TPluginLoadedEvent;
    FOnPluginUnloaded: TPluginUnloadedEvent;
    FOnPluginError: TPluginErrorEvent;
    
    // Internal methods
    function LoadBPL(const Path: string): HMODULE;
    procedure UnloadBPL(Handle: HMODULE);
    function GetRegisterFunc(Handle: HMODULE): TRegisterPluginFunc;
    function CheckDependencies(const Info: TPluginInfo): Boolean;
    function CheckVersionCompatibility(const MinVersion: string): Boolean;
    procedure FirePluginLoaded(const Info: TPluginInfo);
    procedure FirePluginUnloaded(const PluginID: TGUID);
    procedure FirePluginError(const PluginID: TGUID; const PluginName, ErrorMsg: string; IsFatal: Boolean);
    function IsValidPluginPath(const Path: string): Boolean;
    /// <summary>Authenticode check. On False, ATrustStatus holds WinVerifyTrust
    /// code (e.g. 0x800B0100 TRUST_E_NOSIGNATURE) for fail-closed error text.</summary>
    function VerifyPluginSignature(const Path: string; out ATrustStatus: Longint): Boolean;
    function GetPluginEnabledSetting(const PluginID: TGUID): Boolean;
    procedure SetPluginEnabledSetting(const PluginID: TGUID; Enabled: Boolean);
    /// <summary>
    /// Capture a thread-safe snapshot of currently loaded plugins.
    /// WARNING: the returned array holds IDeepBasePlugin references whose
    /// _Release/destructor code lives inside the plugin BPL. Callers must
    /// drop the array BEFORE the plugin is unloaded, or the final release
    /// executes against unmapped code (use-after-free).
    /// BIZ2-023: used to invoke callbacks outside FLock safely.
    /// </summary>
    function SnapshotLoadedPlugins: TArray<TLoadedPluginData>;
    /// A8: spin-wait until FInFlightCount=0 or timeout. True=drained, False=timeout.
    function WaitForInFlightDrain: Boolean;
    
  public
    constructor Create(const APluginsDir: string; AContext: IDeepBasePluginContext);
    destructor Destroy; override;
    
    /// <summary>
    /// Load a single plugin from BPL file
    /// </summary>
    function LoadPlugin(const BPLPath: string): Boolean;
    
    /// <summary>
    /// Unload a plugin by its ID
    /// </summary>
    function UnloadPlugin(const PluginID: TGUID): Boolean;
    
    /// <summary>
    /// Load all plugins from the plugins directory
    /// </summary>
    procedure LoadAllPlugins;
    
    /// <summary>
    /// Unload all plugins in reverse load order
    /// </summary>
    procedure UnloadAllPlugins;
    
    /// <summary>
    /// Get a loaded plugin by ID
    /// </summary>
    function GetPlugin(const PluginID: TGUID): IDeepBasePlugin;
    
    /// <summary>
    /// Get all loaded plugin infos
    /// </summary>
    function GetLoadedPlugins: TArray<TPluginInfo>;
    
    /// <summary>
    /// Check if a plugin is loaded
    /// </summary>
    function IsPluginLoaded(const PluginID: TGUID): Boolean;
    
    /// <summary>
    /// Get plugin count
    /// </summary>
    function PluginCount: Integer;
    
    /// <summary>
    /// Enable or disable a plugin (affects next load)
    /// </summary>
    procedure SetPluginEnabled(const PluginID: TGUID; Enabled: Boolean);
    
    /// <summary>
    /// Check if a plugin is enabled
    /// </summary>
    function IsPluginEnabled(const PluginID: TGUID): Boolean;
    
    /// <summary>
    /// Notify plugins of language change
    /// </summary>
    procedure NotifyLanguageChanged(const NewLanguage: string);
    
    /// <summary>
    /// Notify plugins of theme change
    /// </summary>
    procedure NotifyThemeChanged(const NewTheme: string);
    
    /// <summary>
    /// Notify plugins of config change
    /// </summary>
    procedure NotifyConfigChanged(const Key, OldValue, NewValue: string);
    
    /// <summary>Plugins directory path</summary>
    property PluginsDir: string read FPluginsDir;

    /// <summary>A8 在途计数：调用方取得插件接口执行前 Acquire，执行后 Release。</summary>
    procedure AcquirePluginCall;
    procedure ReleasePluginCall;
    /// <summary>A8 当前在途调用数（只读，供测试/监控）。</summary>
    property InFlightCount: Integer read FInFlightCount;
    /// <summary>A8 卸载超时（ms），可配置。</summary>
    property UnloadTimeoutMS: Cardinal read FUnloadTimeoutMS write FUnloadTimeoutMS;
    
    /// <summary>Plugin loaded event</summary>
    property OnPluginLoaded: TPluginLoadedEvent read FOnPluginLoaded write FOnPluginLoaded;
    
    /// <summary>Plugin unloaded event</summary>
    property OnPluginUnloaded: TPluginUnloadedEvent read FOnPluginUnloaded write FOnPluginUnloaded;
    
    /// <summary>Plugin error event</summary>
    property OnPluginError: TPluginErrorEvent read FOnPluginError write FOnPluginError;
  end;

  /// <summary>
  /// Raised when a plugin cannot be unloaded because one or more other
  /// loaded plugins declare a dependency on it (BIZ2-024).
  /// </summary>
  EPluginInUse = class(Exception);

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  DeepBase.Consts, DeepBase.Logging;

{$IFDEF MSWINDOWS}
const
  WINTRUST_ACTION_GENERIC_VERIFY_V2: TGUID = '{00AAC56B-CD44-11d0-8CC2-00C04FC295EE}';

type
  WINTRUST_FILE_INFO = record
    cbStruct: DWORD;
    pcwszFilePath: PWideChar;
    hFile: THandle;
    pgKnownSubject: Pointer;
  end;
  PWINTRUST_FILE_INFO = ^WINTRUST_FILE_INFO;

  WINTRUST_DATA = record
    cbStruct: DWORD;
    pPolicyCallbackData: Pointer;
    pSIPClientData: Pointer;
    dwUIChoice: DWORD;
    fdwRevocationChecks: DWORD;
    dwUnionChoice: DWORD;
    // R7-P4: the SDK declares the five union members overlapped in ONE
    // pointer slot. The previous declaration listed them as five sequential
    // fields, shifting dwStateAction et al. by 32 bytes (wintrust AV).
    // dwUnionChoice is always WTD_CHOICE_FILE here, so only pFile exists.
    pFile: PWINTRUST_FILE_INFO;
    dwStateAction: DWORD;
    hWVTStateData: THandle;
    pwszURLReference: PWideChar;
    dwProvFlags: DWORD;
    dwUIContext: DWORD;
    pSignatureSettings: Pointer;
  end;
  PWINTRUST_DATA = ^WINTRUST_DATA;

const
  WTD_UI_NONE = 2;
  WTD_REVOKE_NONE = 0;
  WTD_CHOICE_FILE = 1;
  WTD_STATEACTION_VERIFY = 1;
  WTD_STATEACTION_CLOSE = 2;
  // BIZ-R3-018: force WinVerifyTrust to only use cached URLs (no live CRL/OCSP
  // network fetch). With WTD_REVOKE_NONE, revocation checking is already
  // disabled, so a live network round-trip is unnecessary and would freeze the
  // calling (often UI/main) thread on slow networks across many plugins.
  WTD_CACHE_ONLY_URL_RETRIEVAL = $40;

function WinVerifyTrust(hwnd: THandle; pgActionID: PGUID; pWVTData: Pointer): Longint;
  stdcall; external 'wintrust.dll' name 'WinVerifyTrust';
{$ENDIF}

const
  // FR-001 fix: use canonical DeepBase_VERSION_STRING from DeepBase.Consts.
  DeepBase_VERSION = DeepBase_VERSION_STRING;
  PLUGIN_CATEGORY = 'Plugins';
  PLUGIN_CONFIG_PREFIX = 'Plugin.';

function NormalizePluginConfigKey(const Key: string): string;
begin
  if Key.StartsWith(PLUGIN_CONFIG_PREFIX) then
    Exit(Key);

  if (Key <> '') and (not Key.Contains('.')) then
    Exit(PLUGIN_CONFIG_PREFIX + Key);

  raise EArgumentException.CreateFmt(
    'Plugin configuration keys must start with Plugin. Invalid key: %s',
    [Key]
  );
end;

function IsSecurityConfigKey(const Key: string): Boolean;
var
  LowerKey: string;
  Token: string;
  Tokens: TArray<string>;
begin
  LowerKey := Key.ToLower;

  if LowerKey.Contains('password') or LowerKey.Contains('secret') or
    LowerKey.Contains('token') or LowerKey.Contains('credential') or
    LowerKey.Contains('private') then
    Exit(True);

  Tokens := LowerKey.Split(['.', '_', '-', ' ', '/', #92, ':']);
  for Token in Tokens do
    if (Token = 'key') or (Token = 'auth') then
      Exit(True);

  Result := False;
end;

{ TPluginContext }

constructor TPluginContext.Create(
  AGetConfigFunc: TPluginGetConfigFunc;
  ASetConfigProc: TPluginSetConfigProc;
  ATranslateFunc: TPluginTranslateFunc;
  ALogProc: TPluginLogProc;
  const ARootPath: string);
begin
  inherited Create;
  FGetConfigFunc := AGetConfigFunc;
  FSetConfigProc := ASetConfigProc;
  FTranslateFunc := ATranslateFunc;
  FLogProc := ALogProc;
  FRootPath := ARootPath;
end;

function TPluginContext.GetConfig(const Key: string; const Default: string): string;
var
  NormalizedKey: string;
begin
  if Assigned(FGetConfigFunc) then
  begin
    Result := FGetConfigFunc(Key, Default);
    if (Result = Default) and (Key <> '') and (not Key.Contains('.')) then
    begin
      NormalizedKey := NormalizePluginConfigKey(Key);
      Result := FGetConfigFunc(NormalizedKey, Default);
    end;
  end
  else
    Result := Default;
end;
procedure TPluginContext.SetConfig(const Key, Value: string);
var
  NormalizedKey: string;
begin
  NormalizedKey := NormalizePluginConfigKey(Key);

  if IsSecurityConfigKey(NormalizedKey) then
    raise EInvalidOpException.CreateFmt(
      'Plugin cannot modify security-related configuration: %s', [Key]
    );

  if Assigned(FSetConfigProc) then
    FSetConfigProc(NormalizedKey, Value);
end;
function TPluginContext.Translate(const Text: string): string;
begin
  if Assigned(FTranslateFunc) then
    Result := FTranslateFunc(Text)
  else
    Result := Text;
end;

procedure TPluginContext.Log(const Message: string; Level: Integer);
begin
  if Assigned(FLogProc) then
    FLogProc(Message, Level);
end;

function TPluginContext.GetRootPath: string;
begin
  Result := FRootPath;
end;

function TPluginContext.GetPluginDataPath(const PluginID: TGUID): string;
begin
  Result := TPath.Combine(FRootPath, 'PluginData');
  Result := TPath.Combine(Result, GUIDToShortString(PluginID));
  
  // Create directory if not exists
  if not TDirectory.Exists(Result) then
    TDirectory.CreateDirectory(Result);
end;

{ TDeepBasePluginManager }

constructor TDeepBasePluginManager.Create(const APluginsDir: string; 
  AContext: IDeepBasePluginContext);
begin
  inherited Create;
  FPlugins := TDictionary<TGUID, TLoadedPlugin>.Create;
  FLoadOrder := TList<TGUID>.Create;
  FPluginsDir := APluginsDir;
  FContext := AContext;
  FLock := TObject.Create;
  FNextLoadOrder := 0;
  FInFlightCount := 0;
  FUnloadTimeoutMS := UNLOAD_DEFAULT_TIMEOUT_MS;
end;

destructor TDeepBasePluginManager.Destroy;
begin
  UnloadAllPlugins;
  FreeAndNil(FLoadOrder);
  FreeAndNil(FPlugins);
  FreeAndNil(FLock);
  inherited;
end;

function TDeepBasePluginManager.LoadBPL(const Path: string): HMODULE;
begin
  Result := 0;
  
  if not TFile.Exists(Path) then
    Exit;
  
  try
    {$IFDEF MSWINDOWS}
    Result := LoadPackage(Path);
    {$ELSE}
    // Non-Windows platforms would need different implementation
    Result := 0;
    {$ENDIF}
  except
    on E: Exception do
    begin
      Result := 0;
      // Error will be reported by caller
    end;
  end;
end;

procedure TDeepBasePluginManager.UnloadBPL(Handle: HMODULE);
begin
  if Handle <> 0 then
  begin
    try
      {$IFDEF MSWINDOWS}
      UnloadPackage(Handle);
      {$ENDIF}
    except
      on E: Exception do
        {$IFDEF DEBUG}
        OutputDebugString(PChar('DeepBase.PluginManager: UnloadPackage failed: ' + E.Message));
        {$ENDIF}
    end;
  end;
end;

function TDeepBasePluginManager.GetRegisterFunc(Handle: HMODULE): TRegisterPluginFunc;
var
  ProcAddr: Pointer;
begin
  Result := nil;
  
  if Handle = 0 then
    Exit;
  
  {$IFDEF MSWINDOWS}
  ProcAddr := GetProcAddress(Handle, REGISTER_PLUGIN_FUNC);
  if ProcAddr <> nil then
    Result := TRegisterPluginFunc(ProcAddr);
  {$ENDIF}
end;

function TDeepBasePluginManager.CheckDependencies(const Info: TPluginInfo): Boolean;
var
  DepID: TGUID;
begin
  Result := True;
  
  for DepID in Info.Dependencies do
  begin
    if not IsPluginLoaded(DepID) then
    begin
      Result := False;
      Exit;
    end;
  end;
end;

function TDeepBasePluginManager.CheckVersionCompatibility(const MinVersion: string): Boolean;
begin
  if MinVersion = '' then
    Result := True
  else
    Result := CompareVersions(DeepBase_VERSION, MinVersion) >= 0;
end;

procedure TDeepBasePluginManager.FirePluginLoaded(const Info: TPluginInfo);
begin
  if Assigned(FOnPluginLoaded) then
    FOnPluginLoaded(Self, Info);
end;

procedure TDeepBasePluginManager.FirePluginUnloaded(const PluginID: TGUID);
begin
  if Assigned(FOnPluginUnloaded) then
    FOnPluginUnloaded(Self, PluginID);
end;

procedure TDeepBasePluginManager.FirePluginError(const PluginID: TGUID; 
  const PluginName, ErrorMsg: string; IsFatal: Boolean);
var
  Args: TPluginErrorEventArgs;
begin
  if Assigned(FOnPluginError) then
  begin
    Args.PluginID := PluginID;
    Args.PluginName := PluginName;
    Args.ErrorMessage := ErrorMsg;
    Args.IsFatal := IsFatal;
    FOnPluginError(Self, Args);
  end;
end;

function TDeepBasePluginManager.SnapshotLoadedPlugins: TArray<TLoadedPluginData>;
var
  I: Integer;
  LoadedRec: TLoadedPlugin;
begin
  TMonitor.Enter(FLock);
  try
    SetLength(Result, FPlugins.Count);
    I := 0;
    for LoadedRec in FPlugins.Values do
    begin
      Result[I].Info := LoadedRec.Info;
      Result[I].Plugin := LoadedRec.Plugin;
      Result[I].PackageHandle := LoadedRec.PackageHandle;
      Inc(I);
    end;
  finally
    TMonitor.Exit(FLock);
  end;
end;

{ A8 在途计数门禁：调用方在取得 IDeepBasePlugin 并执行前 Acquire，执行完成后 Release。 }
procedure TDeepBasePluginManager.AcquirePluginCall;
begin
  System.SyncObjs.TInterlocked.Increment(FInFlightCount);
end;

procedure TDeepBasePluginManager.ReleasePluginCall;
begin
  System.SyncObjs.TInterlocked.Decrement(FInFlightCount);
end;

function TDeepBasePluginManager.WaitForInFlightDrain: Boolean;
var
  LDeadline, LRemaining: Cardinal;
const
  POLL_INTERVAL_MS = 10;
begin
  if FInFlightCount <= 0 then
    Exit(True);
  LDeadline := FUnloadTimeoutMS;
  LRemaining := LDeadline;
  while (FInFlightCount > 0) and (LRemaining > 0) do
  begin
    TThread.Sleep(POLL_INTERVAL_MS);
    Dec(LRemaining, POLL_INTERVAL_MS);
  end;
  Result := (FInFlightCount <= 0);
end;

function TDeepBasePluginManager.GetPluginEnabledSetting(const PluginID: TGUID): Boolean;
var
  Key, Value: string;
begin
  Key := PLUGIN_CONFIG_PREFIX + GUIDToShortString(PluginID) + '.Enabled';
  if Assigned(FContext) then
    Value := FContext.GetConfig(Key, '1')
  else
    Value := '1';
  Result := (Value = '1') or (Value.ToLower = 'true');
end;

procedure TDeepBasePluginManager.SetPluginEnabledSetting(const PluginID: TGUID; Enabled: Boolean);
var
  Key: string;
begin
  Key := PLUGIN_CONFIG_PREFIX + GUIDToShortString(PluginID) + '.Enabled';
  if Assigned(FContext) then
  begin
    if Enabled then
      FContext.SetConfig(Key, '1')
    else
      FContext.SetConfig(Key, '0');
  end;
end;

function TDeepBasePluginManager.LoadPlugin(const BPLPath: string): Boolean;
var
  Handle: HMODULE;
  RegisterFunc: TRegisterPluginFunc;
  Plugin: IDeepBasePlugin;
  PluginBase: TDeepBasePluginBase;
  Info: TPluginInfo;
  LoadedRec: TLoadedPlugin;
  // BIZ2-023 fix: error details captured under lock, callback fired outside.
  ErrorMsg: string;
  ErrorID: TGUID;
  ErrorName: string;
  ErrorFatal: Boolean;
begin
  Result := False;
  Handle := 0;
  ErrorMsg := '';
  ErrorID := TGUID.Empty;
  ErrorName := '';
  ErrorFatal := False;

  TMonitor.Enter(FLock);
  try
    // 1. 验证插件文件路径安全性
    if not IsValidPluginPath(BPLPath) then
    begin
      ErrorMsg := 'Invalid plugin path (potential path traversal): ' + BPLPath;
      ErrorID := TGUID.Empty;
      ErrorName := ExtractFileName(BPLPath);
      ErrorFatal := True;
      // No BPL loaded yet, nothing to clean up
      Exit;
    end;

    // 2. Validate plugin signature — fail closed with file + trust status;
    // never soft-skip an unsigned / untrusted BPL.
    var LTrustStatus: Longint := 0;
    if not VerifyPluginSignature(BPLPath, LTrustStatus) then
    begin
      ErrorMsg := Format('Plugin signature verification failed (0x%.8x): %s',
        [Cardinal(LTrustStatus), BPLPath]);
      ErrorID := TGUID.Empty;
      ErrorName := ExtractFileName(BPLPath);
      ErrorFatal := True;
      Exit;
    end;

    // 3. Load BPL
    Handle := LoadBPL(BPLPath);
    if Handle = 0 then
    begin
      ErrorMsg := 'Failed to load BPL: ' + BPLPath;
      ErrorID := TGUID.Empty;
      ErrorName := ExtractFileName(BPLPath);
      ErrorFatal := False;
      Exit;
    end;

    // 4. Get RegisterPlugin function
    RegisterFunc := GetRegisterFunc(Handle);
    if not Assigned(RegisterFunc) then
    begin
      ErrorMsg := 'Plugin does not export RegisterPlugin function';
      ErrorID := TGUID.Empty;
      ErrorName := ExtractFileName(BPLPath);
      ErrorFatal := False;
      Exit;
    end;

    // 5. Call RegisterPlugin to get plugin instance
    try
      Plugin := RegisterFunc();
    except
      on E: Exception do
      begin
        ErrorMsg := 'RegisterPlugin failed: ' + E.Message;
        ErrorID := TGUID.Empty;
        ErrorName := ExtractFileName(BPLPath);
        ErrorFatal := False;
        Exit;
      end;
    end;

    if Plugin = nil then
    begin
      ErrorMsg := 'RegisterPlugin returned nil';
      ErrorID := TGUID.Empty;
      ErrorName := ExtractFileName(BPLPath);
      ErrorFatal := False;
      Exit;
    end;

    // 6. Get plugin info
    Info := Plugin.GetPluginInfo;

    if not GetPluginEnabledSetting(Info.ID) then
    begin
      ErrorMsg := 'Plugin disabled by configuration: ' + Info.Name;
      ErrorID := Info.ID;
      ErrorName := Info.Name;
      ErrorFatal := False;
      Exit;
    end;

    // Check if already loaded
    if FPlugins.ContainsKey(Info.ID) then
    begin
      ErrorMsg := 'Plugin already loaded: ' + Info.Name;
      ErrorID := Info.ID;
      ErrorName := Info.Name;
      ErrorFatal := False;
      Exit;
    end;

    // 7. Check version compatibility
    if not CheckVersionCompatibility(Info.MinDeepBaseVersion) then
    begin
      ErrorMsg := Format('Plugin requires DeepBase %s, but current version is %s',
        [Info.MinDeepBaseVersion, DeepBase_VERSION]);
      ErrorID := Info.ID;
      ErrorName := Info.Name;
      ErrorFatal := False;
      Exit;
    end;

    // 8. Check dependencies
    if not CheckDependencies(Info) then
    begin
      ErrorMsg := 'Required dependencies not loaded';
      ErrorID := Info.ID;
      ErrorName := Info.Name;
      ErrorFatal := False;
      Exit;
    end;

    // 9. Set context (if TDeepBasePluginBase)
    if Plugin.QueryInterface(IDeepBasePlugin, PluginBase) = S_OK then
    begin
      // Try to get the actual object
    end;
    // Use reflection to call SetContext if available
    if Plugin is TDeepBasePluginBase then
      TDeepBasePluginBase(Plugin).SetContext(FContext);

    // 10. Initialize plugin
    if not Plugin.Initialize then
    begin
      ErrorMsg := 'Plugin initialization failed';
      if Plugin.GetLastError <> '' then
        ErrorMsg := ErrorMsg + ': ' + Plugin.GetLastError;
      ErrorID := Info.ID;
      ErrorName := Info.Name;
      ErrorFatal := False;
      Exit;
    end;

    // 11. Add to loaded plugins
    LoadedRec.Plugin := Plugin;
    LoadedRec.Info := Info;
    LoadedRec.BPLPath := BPLPath;
    LoadedRec.PackageHandle := Handle;
    LoadedRec.LoadOrder := FNextLoadOrder;
    Inc(FNextLoadOrder);

    FPlugins.Add(Info.ID, LoadedRec);
    FLoadOrder.Add(Info.ID);
    Result := True;

  finally
    // BIZ2-023 fix: release FLock BEFORE invoking any user callback.
    // If the callback re-enters the manager (e.g. calls GetPluginState)
    // it must not deadlock on FLock. Exit from try..finally runs the
    // finally block first, so all post-lock work goes here.
    TMonitor.Exit(FLock);

    // A2-06/B-PM-06 fail-before-unload 范式：所有指向 BPL 侧代码的托管引用
    // （接口局变量、含托管字段的 record）必须在 UnloadBPL 之前释放——否则
    // 过程帧尾的 _Release/@FinalizeRecord 跳进已解映射的模块代码。
    PluginBase := nil;
    Plugin := nil;

    // Post-lock: clean up BPL on failure and fire callbacks lock-free
    if (not Result) and (Handle <> 0) then
      UnloadBPL(Handle);

    if (not Result) and (ErrorMsg <> '') then
      FirePluginError(ErrorID, ErrorName, ErrorMsg, ErrorFatal)
    else if Result then
      FirePluginLoaded(Info);

    // Info 的托管字段释放同样不得晚于帧尾；FirePluginLoaded 用完后立即清
    Info := Default(TPluginInfo);
  end;
end;

function TDeepBasePluginManager.UnloadPlugin(const PluginID: TGUID): Boolean;
var
  LoadedRec: TLoadedPlugin;
  OtherRec: TLoadedPlugin;
  DepID: TGUID;
  DependentNames: string;
  PluginInfo: TPluginInfo;
  PackageHandle: HMODULE;
  PluginIntf: IDeepBasePlugin;
begin
  Result := False;

  TMonitor.Enter(FLock);
  try
    if not FPlugins.TryGetValue(PluginID, LoadedRec) then
      Exit;

    // BIZ2-024 fix: check reverse dependencies before unloading.
    // If any loaded plugin declares a dependency on this one, refuse
    // to unload (raises EPluginInUse so the caller can handle it).
    DependentNames := '';
    for OtherRec in FPlugins.Values do
    begin
      if OtherRec.Info.ID = PluginID then
        Continue;
      for DepID in OtherRec.Info.Dependencies do
      begin
        if DepID = PluginID then
        begin
          if DependentNames <> '' then
            DependentNames := DependentNames + ', ';
          DependentNames := DependentNames + OtherRec.Info.Name;
          Break;
        end;
      end;
    end;
    if DependentNames <> '' then
      raise EPluginInUse.CreateFmt(
        'Cannot unload plugin "%s": the following loaded plugins depend on it: %s',
        [LoadedRec.Info.Name, DependentNames]);

    // Snapshot data needed for post-lock operations
    PluginInfo := LoadedRec.Info;
    PackageHandle := LoadedRec.PackageHandle;
    PluginIntf := LoadedRec.Plugin;

    // 依赖检查循环结束后立刻清掉循环变量的接口/托管拷贝（A2-06/B-PM-06：
    // 任何 BPL 侧托管引用不得活过 UnloadBPL）
    OtherRec := Default(TLoadedPlugin);

    // Finalize plugin while BPL is still loaded
    if PluginIntf <> nil then
    begin
      try
        PluginIntf.Finalize;
      except
        on E: Exception do
          FirePluginError(PluginID, PluginInfo.Name, 'Finalize failed: ' + E.Message, False);
      end;
    end;

    // WO-20260902 FIX-11: drop dictionary + local interface refs before UnloadBPL
    FPlugins.Remove(PluginID);
    FLoadOrder.Remove(PluginID);
    PluginIntf := nil;

    // A8 在途计数门禁：等待已发出但尚未完成的插件调用归零，超时则拒绝卸载。
    if not WaitForInFlightDrain then
      raise EPluginInUse.CreateFmt(
        'Cannot unload plugin "%s": %d in-flight call(s) still active after %d ms timeout',
        [PluginInfo.Name, FInFlightCount, FUnloadTimeoutMS]);

    // A2-06/B-PM-06 fail-before-unload：UnloadBPL 之前释放最后一份指向 BPL
    // 侧代码的托管引用（LoadedRec 内含接口；PluginInfo 为 record 托管字段），
    // 否则过程帧尾的 _Release/@FinalizeRecord 会跳进已解映射的模块。
    LoadedRec := Default(TLoadedPlugin);
    PluginInfo := Default(TPluginInfo);

    UnloadBPL(PackageHandle);
    Result := True;
  finally
    // BIZ2-023 fix: release FLock BEFORE invoking the Unloaded callback.
    TMonitor.Exit(FLock);

    // Fire callback lock-free. Only fires with Result=True on success;
    // on the early Exit (plugin not found) Result stays False and the
    // callback is skipped.
    if Result then
      FirePluginUnloaded(PluginID);
  end;
end;

procedure TDeepBasePluginManager.LoadAllPlugins;
var
  Files: TArray<string>;
  BPLPath: string;
begin
  if not TDirectory.Exists(FPluginsDir) then
  begin
    TDirectory.CreateDirectory(FPluginsDir);
    Exit; // No plugins to load
  end;
  
  Files := TDirectory.GetFiles(FPluginsDir, '*.bpl');
  
  for BPLPath in Files do
  begin
    // Check if plugin is enabled
    // For first-time loading, we load all by default
    LoadPlugin(BPLPath);
  end;
end;

procedure TDeepBasePluginManager.UnloadAllPlugins;
var
  Snapshot: TArray<TLoadedPluginData>;
  I: Integer;
  LoadedRec: TLoadedPlugin;
  CallbackID: TGUID;
  UnloadedCallback: TPluginUnloadedEvent;
begin
  // BIZ2-023 fix: snapshot plugins and clear collections under lock,
  // then finalize each plugin and fire callbacks outside the lock.
  // This prevents deadlock if a callback re-enters the manager.
  TMonitor.Enter(FLock);
  try
    SetLength(Snapshot, FLoadOrder.Count);
    for I := 0 to FLoadOrder.Count - 1 do
    begin
      if FPlugins.TryGetValue(FLoadOrder[I], LoadedRec) then
      begin
        Snapshot[I].Info := LoadedRec.Info;
        Snapshot[I].Plugin := LoadedRec.Plugin;
        Snapshot[I].PackageHandle := LoadedRec.PackageHandle;
      end;
    end;
    // A2-06/B-PM-06：复制循环的循环变量同样持有 BPL 侧接口引用，快照建完即清
    LoadedRec := Default(TLoadedPlugin);
    FPlugins.Clear;
    FLoadOrder.Clear;
    UnloadedCallback := FOnPluginUnloaded;
  finally
    TMonitor.Exit(FLock);
  end;

  // A8 在途计数门禁：等待所有在途插件调用归零，超时则跳过 UnloadBPL（保留 BPL 映射不卸载）。
  if not WaitForInFlightDrain then
  begin
    // 无法安全卸载：已取出的 Snapshot 指向已移除的注册，但 BPL 内存仍有效。
    // 记录错误并返回（不崩溃），由调用方决定后续动作。
    FirePluginError(Default(TGUID), 'UnloadAllPlugins',
      Format('In-flight drain timeout (%d ms): %d call(s) pending; BPL unload skipped',
        [FUnloadTimeoutMS, FInFlightCount]), True);
    Exit;
  end;

  // Finalize and unload in reverse load order, lock-free
  for I := Length(Snapshot) - 1 downto 0 do
  begin
    if Snapshot[I].Plugin <> nil then
    begin
      try
        Snapshot[I].Plugin.Finalize;
      except
        on E: Exception do
          FirePluginError(Snapshot[I].Info.ID, Snapshot[I].Info.Name,
            'Finalize failed: ' + E.Message, False);
      end;
    end;
    // A2-06/B-PM-06 fail-before-unload：逐项在 UnloadBPL 之前释放快照里的
    // 接口与托管 record，最后的 _Release 必须发生在模块还映射在进程内时。
    // GUID 是无托管字段的值类型，先行取出供卸载后的回调使用。
    Snapshot[I].Plugin := nil;
    CallbackID := Snapshot[I].Info.ID;
    Snapshot[I].Info := Default(TPluginInfo);
    UnloadBPL(Snapshot[I].PackageHandle);
    if Assigned(UnloadedCallback) then
      UnloadedCallback(Self, CallbackID);
  end;
end;

function TDeepBasePluginManager.GetPlugin(const PluginID: TGUID): IDeepBasePlugin;
var
  LoadedRec: TLoadedPlugin;
begin
  Result := nil;
  
  TMonitor.Enter(FLock);
  try
    if FPlugins.TryGetValue(PluginID, LoadedRec) then
      Result := LoadedRec.Plugin;
  finally
    TMonitor.Exit(FLock);
  end;
end;

function TDeepBasePluginManager.GetLoadedPlugins: TArray<TPluginInfo>;
var
  I: Integer;
  LoadedRec: TLoadedPlugin;
begin
  TMonitor.Enter(FLock);
  try
    SetLength(Result, FPlugins.Count);
    I := 0;
    for LoadedRec in FPlugins.Values do
    begin
      Result[I] := LoadedRec.Info;
      Inc(I);
    end;
  finally
    TMonitor.Exit(FLock);
  end;
end;

function TDeepBasePluginManager.IsPluginLoaded(const PluginID: TGUID): Boolean;
begin
  TMonitor.Enter(FLock);
  try
    Result := FPlugins.ContainsKey(PluginID);
  finally
    TMonitor.Exit(FLock);
  end;
end;

function TDeepBasePluginManager.PluginCount: Integer;
begin
  TMonitor.Enter(FLock);
  try
    Result := FPlugins.Count;
  finally
    TMonitor.Exit(FLock);
  end;
end;

procedure TDeepBasePluginManager.SetPluginEnabled(const PluginID: TGUID; Enabled: Boolean);
begin
  SetPluginEnabledSetting(PluginID, Enabled);
end;

function TDeepBasePluginManager.IsPluginEnabled(const PluginID: TGUID): Boolean;
begin
  Result := GetPluginEnabledSetting(PluginID);
end;

procedure TDeepBasePluginManager.NotifyLanguageChanged(const NewLanguage: string);
var
  Snapshot: TArray<TLoadedPluginData>;
  Item: TLoadedPluginData;
  EventHandler: IDeepBasePluginEvents;
begin
  // BIZ2-023 fix: snapshot plugins under lock, then invoke callbacks
  // outside the lock to prevent deadlock if a handler re-enters FLock.
  Snapshot := SnapshotLoadedPlugins;
  for Item in Snapshot do
  begin
    if Supports(Item.Plugin, IDeepBasePluginEvents, EventHandler) then
    begin
      try
        EventHandler.OnLanguageChanged(NewLanguage);
      except
        on E: Exception do
          FirePluginError(Item.Info.ID, Item.Info.Name,
            'OnLanguageChanged error: ' + E.Message, False);
      end;
    end;
  end;
end;

procedure TDeepBasePluginManager.NotifyThemeChanged(const NewTheme: string);
var
  Snapshot: TArray<TLoadedPluginData>;
  Item: TLoadedPluginData;
  EventHandler: IDeepBasePluginEvents;
begin
  // BIZ2-023 fix: snapshot plugins under lock, then invoke callbacks
  // outside the lock to prevent deadlock if a handler re-enters FLock.
  Snapshot := SnapshotLoadedPlugins;
  for Item in Snapshot do
  begin
    if Supports(Item.Plugin, IDeepBasePluginEvents, EventHandler) then
    begin
      try
        EventHandler.OnThemeChanged(NewTheme);
      except
        on E: Exception do
          FirePluginError(Item.Info.ID, Item.Info.Name,
            'OnThemeChanged error: ' + E.Message, False);
      end;
    end;
  end;
end;

procedure TDeepBasePluginManager.NotifyConfigChanged(const Key, OldValue, NewValue: string);
var
  Snapshot: TArray<TLoadedPluginData>;
  Item: TLoadedPluginData;
  EventHandler: IDeepBasePluginEvents;
begin
  // BIZ2-023 fix: snapshot plugins under lock, then invoke callbacks
  // outside the lock to prevent deadlock if a handler re-enters FLock.
  Snapshot := SnapshotLoadedPlugins;
  for Item in Snapshot do
  begin
    if Supports(Item.Plugin, IDeepBasePluginEvents, EventHandler) then
    begin
      try
        EventHandler.OnConfigChanged(Key, OldValue, NewValue);
      except
        on E: Exception do
          FirePluginError(Item.Info.ID, Item.Info.Name,
            'OnConfigChanged error: ' + E.Message, False);
      end;
    end;
  end;
end;

function TDeepBasePluginManager.IsValidPluginPath(const Path: string): Boolean;
var
  CanonicalPath, PluginsCanonical: string;
begin
  Result := False;
  
  try
    // 获取规范化路径
    CanonicalPath := TPath.GetFullPath(Path);
    PluginsCanonical := TPath.GetFullPath(FPluginsDir);
    
    // 检查路径是否在插件目录内
    Result := CanonicalPath.StartsWith(PluginsCanonical + TPath.DirectorySeparatorChar) or
              (CanonicalPath = PluginsCanonical);
              
    // 检查文件扩展名
    if Result then
      Result := SameText(TPath.GetExtension(Path), '.bpl');
      
  except
    on E: Exception do
      Result := False;
  end;
end;

function TDeepBasePluginManager.VerifyPluginSignature(const Path: string;
  out ATrustStatus: Longint): Boolean;
{$IFDEF MSWINDOWS}
var
  FileInfo: WINTRUST_FILE_INFO;
  TrustData: WINTRUST_DATA;
  ActionId: TGUID;
  // R7-P4: the path buffer must outlive both WinVerifyTrust calls.
  // PWideChar(WideString(Path)) took the address of a statement temporary
  // that the compiler frees immediately (use-after-free -> AV in wintrust).
  LPathW: WideString;
begin
  ATrustStatus := 0;
  if not FileExists(Path) then
  begin
    ATrustStatus := Longint($80070002); // ERROR_FILE_NOT_FOUND as HRESULT-ish
    Exit(False);
  end;

  LPathW := WideString(Path);
  FillChar(FileInfo, SizeOf(FileInfo), 0);
  FileInfo.cbStruct := SizeOf(FileInfo);
  FileInfo.pcwszFilePath := PWideChar(LPathW);

  FillChar(TrustData, SizeOf(TrustData), 0);
  TrustData.cbStruct := SizeOf(TrustData);
  TrustData.dwUIChoice := WTD_UI_NONE;
  TrustData.fdwRevocationChecks := WTD_REVOKE_NONE;
  TrustData.dwUnionChoice := WTD_CHOICE_FILE;
  TrustData.pFile := @FileInfo;
  TrustData.dwStateAction := WTD_STATEACTION_VERIFY;
  // BIZ-R3-018: avoid blocking CRL/OCSP network fetches on the calling thread.
  TrustData.dwProvFlags := WTD_CACHE_ONLY_URL_RETRIEVAL;

  ActionId := WINTRUST_ACTION_GENERIC_VERIFY_V2;
  ATrustStatus := WinVerifyTrust(INVALID_HANDLE_VALUE, @ActionId, @TrustData);

  // Close state handle
  TrustData.dwStateAction := WTD_STATEACTION_CLOSE;
  WinVerifyTrust(INVALID_HANDLE_VALUE, @ActionId, @TrustData);

  Result := (ATrustStatus = 0);
  if not Result then
  begin
    if DeepBase.Logging.Logger <> nil then
      DeepBase.Logging.Logger.Warn(Format('Plugin signature verification failed (0x%.8x): %s',
        [Cardinal(ATrustStatus), Path]), 'Plugin');
  end;
end;
{$ELSE}
begin
  ATrustStatus := 0;
  if DeepBase.Logging.Logger <> nil then
    DeepBase.Logging.Logger.Warn('Plugin signature verification not available on this platform: ' + Path, 'Plugin');
  Result := True;
end;
{$ENDIF}

end.
