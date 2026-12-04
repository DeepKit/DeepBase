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
  DeepBase.Plugin,
  DeepBase.Plugins.SafeGuard;

const
  /// <summary>Default plugins subdirectory name</summary>
  DEFAULT_PLUGINS_DIR = 'Plugins';
  /// <summary>A8 在途计数门禁：卸载前等待在途调用归零的缺省超时（ms）。</summary>
  UNLOAD_DEFAULT_TIMEOUT_MS = 5000;
  
  /// <summary>Plugin registration export name</summary>
  REGISTER_PLUGIN_FUNC = 'RegisterPlugin';

type
  /// <summary>
  /// Internal record to track a registered / loaded plugin
  /// </summary>
  TLoadedPlugin = record
    Plugin: IDeepBasePlugin;
    Info: TPluginInfo;
    BPLPath: string;
    PackageHandle: HMODULE;
    LoadOrder: Integer;
    LoadKind: TPluginLoadKind;
    State: TPluginState;
    Enabled: Boolean;
    DefaultEnabled: Boolean;
    LastError: string;
    Factory: TFunc<IDeepBasePlugin>;
  end;
  
  // Callback types for plugin context
  TPluginGetConfigFunc = reference to function(const Key, Default: string): string;
  TPluginSetConfigProc = reference to procedure(const Key, Value: string);
  TPluginTranslateFunc = reference to function(const Text: string): string;
  TPluginLogProc = reference to procedure(const Msg: string; Level: Integer);
  TPluginTryGetServiceFunc = reference to function(const AServiceId: string;
    out AService: IInterface): Boolean;
  
  /// <summary>
  /// Plugin context implementation providing access to framework services
  /// </summary>
  TPluginContext = class(TInterfacedObject, IDeepBasePluginContext,
    IDeepBasePluginServiceProvider, IDeepBaseStrictConfigReader)
  private
    FGetConfigFunc: TPluginGetConfigFunc;
    FSetConfigProc: TPluginSetConfigProc;
    FTranslateFunc: TPluginTranslateFunc;
    FLogProc: TPluginLogProc;
    FTryGetServiceFunc: TPluginTryGetServiceFunc;
    FRootPath: string;
    FPluginID: TGUID;
    FHasPluginScope: Boolean;
    function ScopedPrefix: string;
  public
    constructor Create(
      AGetConfigFunc: TPluginGetConfigFunc;
      ASetConfigProc: TPluginSetConfigProc;
      ATranslateFunc: TPluginTranslateFunc;
      ALogProc: TPluginLogProc;
      const ARootPath: string); overload;
    constructor Create(
      AGetConfigFunc: TPluginGetConfigFunc;
      ASetConfigProc: TPluginSetConfigProc;
      ATranslateFunc: TPluginTranslateFunc;
      ALogProc: TPluginLogProc;
      const ARootPath: string;
      const APluginID: TGUID;
      ATryGetService: TPluginTryGetServiceFunc); overload;
    
    // IDeepBasePluginContext implementation
    function GetConfig(const Key: string; const Default: string = ''): string;
    /// <summary>Strict scoped read for external C-ABI DLLs: no cross-plugin or unscoped host fallback.</summary>
    function GetStrictScopedConfig(const Key: string; const Default: string = ''): string;
    procedure SetConfig(const Key, Value: string);
    function Translate(const Text: string): string;
    procedure Log(const Message: string; Level: Integer = 1);
    function GetRootPath: string;
    function GetPluginDataPath(const PluginID: TGUID): string;
    // IDeepBasePluginServiceProvider
    function TryGetService(const AServiceId: string; out AService: IInterface): Boolean;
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
    FBuiltinOrder: TList<TGUID>;
    FPluginsDir: string;
    FContext: IDeepBasePluginContext;
    FLock: TObject;
    FNextLoadOrder: Integer;
    { Per-PluginID in-flight call counts (A8 / WO-014). }
    FInFlight: TDictionary<TGUID, Integer>;
    FHostServices: TDictionary<string, IInterface>;
    FUnloadTimeoutMS: Cardinal;
    FOwnerThreadId: TThreadID;
    FDrainEvent: TEvent;
    FDllTrustVerifier: IDeepBaseDllTrustVerifier;
    FSafeGuard: TPluginSafeGuard;
    
    // Events
    FOnPluginLoaded: TPluginLoadedEvent;
    FOnPluginUnloaded: TPluginUnloadedEvent;
    FOnPluginError: TPluginErrorEvent;
    FOnPluginStateChanged: TPluginStateChangedEvent;
    
    // Internal methods
    function LoadBPL(const Path: string): HMODULE;
    procedure UnloadBPL(Handle: HMODULE);
    function GetRegisterFunc(Handle: HMODULE): TRegisterPluginFunc;
    function CheckDependencies(const Info: TPluginInfo): Boolean;
    function CheckVersionCompatibility(const MinVersion: string): Boolean;
    procedure FirePluginLoaded(const Info: TPluginInfo);
    procedure FirePluginUnloaded(const PluginID: TGUID);
    procedure FirePluginError(const PluginID: TGUID; const PluginName, ErrorMsg: string; IsFatal: Boolean);
    procedure FirePluginStateChanged(const PluginID: TGUID; OldState, NewState: TPluginState);
    function IsValidPluginPathWithExt(const Path, ExpectedExt: string): Boolean;
    function IsValidPluginPath(const Path: string): Boolean;
    function IsValidDllPluginPath(const Path: string): Boolean;
    function VerifyPluginSignature(const Path: string; out ATrustStatus: Longint): Boolean;
    function VerifyDllTrust(const Path: string; out AReason: string): Boolean;
    function LoadDllPluginInternal(const ADllPath: string;
      const AExpectedID: TGUID; AHasExpectedID: Boolean;
      const APriorState: TPluginState; APersistEnabled: Boolean;
      AHonorDisabledSetting: Boolean; out AErrorMsg: string): Boolean;
    procedure DiscoverAndLoadExternalDlls;
    function GetPluginEnabledSetting(const PluginID: TGUID;
      ADefaultEnabled: Boolean = True): Boolean;
    procedure SetPluginEnabledSetting(const PluginID: TGUID; Enabled: Boolean);
    function SnapshotLoadedPlugins: TArray<TLoadedPluginData>;
    function WaitForInFlightDrain(const PluginID: TGUID): Boolean;
    function GetInFlightCount: Integer;
    function GetInFlightFor(const PluginID: TGUID): Integer;
    function CreateScopedContext(const APluginID: TGUID): IDeepBasePluginContext;
    function ActivatePluginInstance(const APlugin: IDeepBasePlugin;
      const AInfo: TPluginInfo; ALoadKind: TPluginLoadKind;
      const ASourcePath: string; APackageHandle: HMODULE;
      const APriorState: TPluginState; APersistEnabled: Boolean;
      out AErrorMsg: string): Boolean;
    function DeactivatePlugin(const PluginID: TGUID; ARemoveExternalEntry: Boolean;
      APersistDisabled: Boolean = False): Boolean;
    function TryGetHostServiceLocked(const AServiceId: string; out AService: IInterface): Boolean;
    procedure EnsureOwnerThread;
    
  public
    constructor Create(const APluginsDir: string; AContext: IDeepBasePluginContext);
    destructor Destroy; override;
    
    /// <summary>Synchronous, owner-thread only (VCL/FMX = main thread; raises EInvalidOperation on other threads). Loads a signed external BPL. Plugin Initialize must not long-block.</summary>
    function LoadPlugin(const BPLPath: string): Boolean;
    /// <summary>Synchronous, owner-thread only. Loads a verified external pure C-ABI business/task DLL (no ShareMem / no runtime packages required).</summary>
    function LoadDllPlugin(const ADllPath: string): Boolean;
    /// <summary>Synchronous, owner-thread only. Hot-reloads an external C-ABI DLL plugin (drains in-flight calls, unloads DLL, re-verifies trust, reloads from disk).</summary>
    function ReloadDllPlugin(const PluginID: TGUID): Boolean;
    /// <summary>Synchronous, owner-thread only (raises EInvalidOperation on other threads). Unloads by ID (external BPL, external DLL, or builtin). Plugin Finalize must not long-block.</summary>
    function UnloadPlugin(const PluginID: TGUID): Boolean;
    /// <summary>Synchronous, owner-thread only (raises EInvalidOperation on other threads). Activates enabled builtins (registration order), external BPLs, then external C-ABI DLLs in topological dependency order.</summary>
    procedure LoadAllPlugins;
    /// <summary>Synchronous, owner-thread only (raises EInvalidOperation on other threads). Deactivates all plugins in reverse load order.</summary>
    procedure UnloadAllPlugins;
    /// <summary>Thread-safe business/task invocation with per-ID in-flight gate and SafeGuard crash isolation + circuit breaker.</summary>
    function InvokePlugin(const PluginID: TGUID; const ARequest: TBytes;
      out AResponse: TBytes; out AErrorMsg: string): Boolean; overload;
    function InvokePlugin(const PluginID: TGUID; const ARequest: TBytes;
      out AResponse: TBytes): Boolean; overload;
    /// <summary>Thread-safe UTF-8 JSON convenience wrapper over InvokePlugin.</summary>
    function InvokePluginJson(const PluginID: TGUID; const ARequestJson: string;
      out AResponseJson: string; out AErrorMsg: string): Boolean; overload;
    function InvokePluginJson(const PluginID: TGUID; const ARequestJson: string;
      out AResponseJson: string): Boolean; overload;
    /// <summary>Thread-safe read-only query. Hosts must not hold returned reference across calls.</summary>
    function GetPlugin(const PluginID: TGUID): IDeepBasePlugin;
    /// <summary>Thread-safe read-only query of currently active plugins.</summary>
    function GetLoadedPlugins: TArray<TPluginInfo>;
    /// <summary>Thread-safe read-only inventory of all registered/known plugins across all states.</summary>
    function GetAllPlugins: TArray<TPluginDescriptor>;
    /// <summary>Thread-safe read-only query of plugin lifecycle state.</summary>
    function GetPluginState(const PluginID: TGUID): TPluginState;
    /// <summary>Thread-safe read-only query; True only when psActive.</summary>
    function IsPluginLoaded(const PluginID: TGUID): Boolean;
    /// <summary>Thread-safe read-only count of active plugins.</summary>
    function PluginCount: Integer;
    /// <summary>Synchronous, owner-thread only (delegates to EnablePlugin / DisablePlugin).</summary>
    procedure SetPluginEnabled(const PluginID: TGUID; Enabled: Boolean);
    /// <summary>Thread-safe read-only query of persisted/default enabled flag.</summary>
    function IsPluginEnabled(const PluginID: TGUID): Boolean;
    /// <summary>Synchronous, owner-thread only (raises EInvalidOperation on other threads). Hot-enable builtin or external DLL; config written only after success. Plugin Initialize must not long-block.</summary>
    function EnablePlugin(const PluginID: TGUID): Boolean;
    /// <summary>Synchronous, owner-thread only (raises EInvalidOperation on other threads). Hot-disable; config written only after success. Plugin Finalize must not long-block.</summary>
    function DisablePlugin(const PluginID: TGUID): Boolean;
    /// <summary>
    /// Synchronous, owner-thread only (raises EInvalidOperation on other threads).
    /// Probes factory once for metadata then discards — plugin constructors must
    /// have no side effects (threads/timers/hooks belong in Initialize).
    /// </summary>
    function RegisterBuiltinPluginFactory(const APluginID: TGUID;
      const AFactory: TFunc<IDeepBasePlugin>; ADefaultEnabled: Boolean = True): Boolean;
    /// <summary>Thread-safe host service registration resolved via IDeepBasePluginServiceProvider.</summary>
    procedure RegisterHostService(const AServiceId: string; const AService: IInterface);
    /// <summary>Thread-safe host service removal.</summary>
    procedure UnregisterHostService(const AServiceId: string);
    procedure NotifyLanguageChanged(const NewLanguage: string);
    procedure NotifyThemeChanged(const NewTheme: string);
    procedure NotifyConfigChanged(const Key, OldValue, NewValue: string);
    
    property PluginsDir: string read FPluginsDir;
    property OwnerThreadId: TThreadID read FOwnerThreadId;
    /// <summary>Optional external DLL trust verifier (e.g. TSignedManifestDllTrustVerifier). When assigned, it is authoritative (no fallback to unpinned WinVerifyTrust); when nil, falls back to WinVerifyTrust (Fail-Closed).</summary>
    property DllTrustVerifier: IDeepBaseDllTrustVerifier read FDllTrustVerifier write FDllTrustVerifier;
    /// <summary>Crash isolation &amp; circuit breaker guarding InvokePlugin calls.</summary>
    property SafeGuard: TPluginSafeGuard read FSafeGuard;

    /// <summary>Thread-safe. Increments per-ID in-flight count only when psActive; protected section must stay short and non-blocking.</summary>
    function AcquirePluginCall(const PluginID: TGUID): Boolean;
    /// <summary>Thread-safe. Decrements per-ID in-flight count and wakes drain waiters when count hits zero.</summary>
    procedure ReleasePluginCall(const PluginID: TGUID);
    property InFlightCount: Integer read GetInFlightCount;
    property UnloadTimeoutMS: Cardinal read FUnloadTimeoutMS write FUnloadTimeoutMS;
    
    property OnPluginLoaded: TPluginLoadedEvent read FOnPluginLoaded write FOnPluginLoaded;
    property OnPluginUnloaded: TPluginUnloadedEvent read FOnPluginUnloaded write FOnPluginUnloaded;
    property OnPluginError: TPluginErrorEvent read FOnPluginError write FOnPluginError;
    property OnPluginStateChanged: TPluginStateChangedEvent read FOnPluginStateChanged write FOnPluginStateChanged;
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
  DeepBase.Consts, DeepBase.Logging,
  DeepBase.Plugins.CAbi, DeepBase.Plugins.CAbiLoader;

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

function GetFinalPathNameByHandleW(hFile: THandle; lpszFilePath: PWideChar;
  cchFilePath: DWORD; dwFlags: DWORD): DWORD; stdcall;
  external kernel32 name 'GetFinalPathNameByHandleW';

function ResolveFinalWinPath(const APath: string; out AFinalPath: string): Boolean;
var
  LH: THandle;
  LNeed: DWORD;
  LBuf: string;
begin
  Result := False;
  AFinalPath := '';
  LH := CreateFileW(PChar(APath), 0,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE, nil,
    OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, 0);
  if LH = INVALID_HANDLE_VALUE then
    Exit;
  try
    LNeed := GetFinalPathNameByHandleW(LH, nil, 0, 0);
    if LNeed = 0 then
      Exit;
    SetLength(LBuf, LNeed);
    LNeed := GetFinalPathNameByHandleW(LH, PChar(LBuf), LNeed, 0);
    if LNeed = 0 then
      Exit;
    SetLength(LBuf, LNeed);
    if LBuf.StartsWith('\\?\UNC\', True) then
      LBuf := '\\' + LBuf.Substring(8)
    else if LBuf.StartsWith('\\?\', True) then
      LBuf := LBuf.Substring(4);
    AFinalPath := ExcludeTrailingPathDelimiter(LBuf);
    Result := AFinalPath <> '';
  finally
    CloseHandle(LH);
  end;
end;

function OpenDllReadPinHandle(const ADllPath: string; out APinHandle: THandle): Boolean;
begin
  // Hold a read-only handle with FILE_SHARE_READ only (no write/delete share)
  // across trust verification and LoadLibraryEx to close the TOCTOU swap window.
  APinHandle := CreateFileW(PChar(ADllPath), GENERIC_READ, FILE_SHARE_READ, nil,
    OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
  Result := APinHandle <> INVALID_HANDLE_VALUE;
end;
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
  FTryGetServiceFunc := nil;
  FRootPath := ARootPath;
  FPluginID := TGUID.Empty;
  FHasPluginScope := False;
end;

constructor TPluginContext.Create(
  AGetConfigFunc: TPluginGetConfigFunc;
  ASetConfigProc: TPluginSetConfigProc;
  ATranslateFunc: TPluginTranslateFunc;
  ALogProc: TPluginLogProc;
  const ARootPath: string;
  const APluginID: TGUID;
  ATryGetService: TPluginTryGetServiceFunc);
begin
  Create(AGetConfigFunc, ASetConfigProc, ATranslateFunc, ALogProc, ARootPath);
  FPluginID := APluginID;
  FHasPluginScope := True;
  FTryGetServiceFunc := ATryGetService;
end;

function TPluginContext.ScopedPrefix: string;
begin
  Result := PLUGIN_CONFIG_PREFIX + GUIDToShortString(FPluginID) + '.';
end;

function TPluginContext.GetConfig(const Key: string; const Default: string): string;
var
  NormalizedKey, ScopedKey: string;
begin
  if not Assigned(FGetConfigFunc) then
    Exit(Default);

  if FHasPluginScope then
  begin
    if Key.StartsWith(PLUGIN_CONFIG_PREFIX, True) then
      ScopedKey := Key
    else
      ScopedKey := ScopedPrefix + Key;
    Result := FGetConfigFunc(ScopedKey, Default);
    // Fallback to legacy bare / unscoped key for non-sensitive reads only.
    if (Result = Default) and (not IsSecurityConfigKey(ScopedKey)) then
    begin
      Result := FGetConfigFunc(Key, Default);
      if (Result = Default) and (Key <> '') and (not Key.Contains('.')) then
      begin
        NormalizedKey := PLUGIN_CONFIG_PREFIX + Key;
        Result := FGetConfigFunc(NormalizedKey, Default);
      end;
    end;
    Exit;
  end;

  Result := FGetConfigFunc(Key, Default);
  if (Result = Default) and (Key <> '') and (not Key.Contains('.')) then
  begin
    NormalizedKey := NormalizePluginConfigKey(Key);
    Result := FGetConfigFunc(NormalizedKey, Default);
  end;
end;

function TPluginContext.GetStrictScopedConfig(const Key: string;
  const Default: string): string;
var
  ScopedKey: string;
begin
  if not Assigned(FGetConfigFunc) then
    Exit(Default);
  if FHasPluginScope then
  begin
    if Key.StartsWith(PLUGIN_CONFIG_PREFIX, True) then
    begin
      if not Key.StartsWith(ScopedPrefix, True) then
        raise EInvalidOpException.CreateFmt(
          'Plugin cannot read another plugin''s configuration: %s', [Key]);
      ScopedKey := Key;
    end
    else
      ScopedKey := ScopedPrefix + Key;
    if IsSecurityConfigKey(ScopedKey) then
      raise EInvalidOpException.CreateFmt(
        'Plugin cannot read security-related configuration: %s', [Key]);
    Exit(FGetConfigFunc(ScopedKey, Default));
  end;
  Result := Default;
end;

procedure TPluginContext.SetConfig(const Key, Value: string);
var
  NormalizedKey, Prefix: string;
begin
  if FHasPluginScope then
  begin
    Prefix := ScopedPrefix;
    if Key.StartsWith(PLUGIN_CONFIG_PREFIX, True) then
    begin
      if not Key.StartsWith(Prefix, True) then
        raise EInvalidOpException.CreateFmt(
          'Plugin cannot write another plugin''s configuration: %s', [Key]);
      NormalizedKey := Key;
    end
    else
      NormalizedKey := Prefix + Key;

    if SameText(Key, 'Enabled') or NormalizedKey.EndsWith('.Enabled', True) then
      raise EInvalidOpException.CreateFmt(
        'Plugin cannot modify enable/disable control key: %s', [Key]);
  end
  else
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
  
  if not TDirectory.Exists(Result) then
    TDirectory.CreateDirectory(Result);
end;

function TPluginContext.TryGetService(const AServiceId: string; out AService: IInterface): Boolean;
begin
  AService := nil;
  if Assigned(FTryGetServiceFunc) then
    Result := FTryGetServiceFunc(AServiceId, AService)
  else
    Result := False;
end;

{ TDeepBasePluginManager }

constructor TDeepBasePluginManager.Create(const APluginsDir: string; 
  AContext: IDeepBasePluginContext);
begin
  inherited Create;
  FPlugins := TDictionary<TGUID, TLoadedPlugin>.Create;
  FLoadOrder := TList<TGUID>.Create;
  FBuiltinOrder := TList<TGUID>.Create;
  FInFlight := TDictionary<TGUID, Integer>.Create;
  FHostServices := TDictionary<string, IInterface>.Create;
  FSafeGuard := TPluginSafeGuard.Create;
  FPluginsDir := APluginsDir;
  FContext := AContext;
  FLock := TObject.Create;
  FDrainEvent := TEvent.Create(nil, True, False, '');
  FNextLoadOrder := 0;
  FUnloadTimeoutMS := UNLOAD_DEFAULT_TIMEOUT_MS;
  FOwnerThreadId := TThread.CurrentThread.ThreadID;
end;

destructor TDeepBasePluginManager.Destroy;
begin
  UnloadAllPlugins;
  FDllTrustVerifier := nil;
  FreeAndNil(FSafeGuard);
  FreeAndNil(FDrainEvent);
  FreeAndNil(FHostServices);
  FreeAndNil(FInFlight);
  FreeAndNil(FBuiltinOrder);
  FreeAndNil(FLoadOrder);
  FreeAndNil(FPlugins);
  FreeAndNil(FLock);
  inherited;
end;

procedure TDeepBasePluginManager.EnsureOwnerThread;
begin
  if TThread.CurrentThread.ThreadID <> FOwnerThreadId then
    raise EInvalidOperation.Create(
      'PluginManager lifecycle methods must be called on the creating thread');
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
    if DepID = Info.ID then
      Exit(False);
    if not IsPluginLoaded(DepID) then
      Exit(False);
  end;
end;

procedure TDeepBasePluginManager.FirePluginStateChanged(const PluginID: TGUID;
  OldState, NewState: TPluginState);
begin
  if Assigned(FOnPluginStateChanged) and (OldState <> NewState) then
    FOnPluginStateChanged(Self, PluginID, OldState, NewState);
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
    SetLength(Result, 0);
    for LoadedRec in FPlugins.Values do
    begin
      if (LoadedRec.Plugin = nil) or (LoadedRec.State <> psActive) then
        Continue;
      I := Length(Result);
      SetLength(Result, I + 1);
      Result[I].Info := LoadedRec.Info;
      Result[I].Plugin := LoadedRec.Plugin;
      Result[I].PackageHandle := LoadedRec.PackageHandle;
    end;
  finally
    TMonitor.Exit(FLock);
  end;
end;

function TDeepBasePluginManager.GetInFlightFor(const PluginID: TGUID): Integer;
begin
  TMonitor.Enter(FLock);
  try
    if not FInFlight.TryGetValue(PluginID, Result) then
      Result := 0;
  finally
    TMonitor.Exit(FLock);
  end;
end;

function TDeepBasePluginManager.GetInFlightCount: Integer;
var
  N: Integer;
begin
  Result := 0;
  TMonitor.Enter(FLock);
  try
    for N in FInFlight.Values do
      Inc(Result, N);
  finally
    TMonitor.Exit(FLock);
  end;
end;

function TDeepBasePluginManager.AcquirePluginCall(const PluginID: TGUID): Boolean;
var
  Entry: TLoadedPlugin;
  N: Integer;
begin
  TMonitor.Enter(FLock);
  try
    if not FPlugins.TryGetValue(PluginID, Entry) then
      Exit(False);
    if (Entry.State <> psActive) or (Entry.Plugin = nil) then
      Exit(False);
    if not FInFlight.TryGetValue(PluginID, N) then
      N := 0;
    FInFlight.AddOrSetValue(PluginID, N + 1);
    Result := True;
  finally
    TMonitor.Exit(FLock);
  end;
end;

procedure TDeepBasePluginManager.ReleasePluginCall(const PluginID: TGUID);
var
  N: Integer;
  HitZero: Boolean;
begin
  HitZero := False;
  TMonitor.Enter(FLock);
  try
    if not FInFlight.TryGetValue(PluginID, N) then
      Exit;
    Dec(N);
    if N <= 0 then
    begin
      FInFlight.Remove(PluginID);
      HitZero := True;
    end
    else
      FInFlight.AddOrSetValue(PluginID, N);
  finally
    TMonitor.Exit(FLock);
  end;
  if HitZero and Assigned(FDrainEvent) then
    FDrainEvent.SetEvent;
end;

function TDeepBasePluginManager.WaitForInFlightDrain(const PluginID: TGUID): Boolean;
var
  LDeadline, LNow, LWait: Cardinal;
  Wr: TWaitResult;
begin
  if GetInFlightFor(PluginID) <= 0 then
    Exit(True);
  // UnloadTimeoutMS=0 → immediate fail when still in-flight (no infinite wait).
  if FUnloadTimeoutMS = 0 then
    Exit(False);

  LDeadline := TThread.GetTickCount + FUnloadTimeoutMS;
  while GetInFlightFor(PluginID) > 0 do
  begin
    LNow := TThread.GetTickCount;
    if Integer(LDeadline - LNow) <= 0 then
      Exit(False);
    LWait := LDeadline - LNow;
    if Assigned(FDrainEvent) then
    begin
      FDrainEvent.ResetEvent;
      // Re-check after reset to avoid missing a Set that raced Reset.
      if GetInFlightFor(PluginID) <= 0 then
        Exit(True);
      Wr := FDrainEvent.WaitFor(LWait);
      if Wr = wrError then
        Exit(GetInFlightFor(PluginID) <= 0);
    end
    else
    begin
      if LWait > 10 then
        TThread.Sleep(10)
      else
        TThread.Sleep(LWait);
    end;
  end;
  Result := True;
end;

function TDeepBasePluginManager.TryGetHostServiceLocked(const AServiceId: string;
  out AService: IInterface): Boolean;
begin
  Result := FHostServices.TryGetValue(AServiceId, AService);
end;

function TDeepBasePluginManager.CreateScopedContext(const APluginID: TGUID): IDeepBasePluginContext;
var
  Host: IDeepBasePluginContext;
  Root: string;
begin
  Host := FContext;
  if Assigned(Host) then
    Root := Host.GetRootPath
  else
    Root := '';

  Result := TPluginContext.Create(
    function(const Key, Default: string): string
    begin
      if Assigned(Host) then
        Result := Host.GetConfig(Key, Default)
      else
        Result := Default;
    end,
    procedure(const Key, Value: string)
    begin
      if Assigned(Host) then
        Host.SetConfig(Key, Value);
    end,
    function(const Text: string): string
    begin
      if Assigned(Host) then
        Result := Host.Translate(Text)
      else
        Result := Text;
    end,
    procedure(const Msg: string; Level: Integer)
    begin
      if Assigned(Host) then
        Host.Log(Msg, Level);
    end,
    Root,
    APluginID,
    function(const AServiceId: string; out AService: IInterface): Boolean
    begin
      TMonitor.Enter(FLock);
      try
        Result := TryGetHostServiceLocked(AServiceId, AService);
      finally
        TMonitor.Exit(FLock);
      end;
    end);
end;

function TDeepBasePluginManager.GetPluginEnabledSetting(const PluginID: TGUID;
  ADefaultEnabled: Boolean): Boolean;
var
  Key, Value: string;
begin
  Key := PLUGIN_CONFIG_PREFIX + GUIDToShortString(PluginID) + '.Enabled';
  if Assigned(FContext) then
    Value := FContext.GetConfig(Key, '')
  else
    Value := '';
  if Value = '' then
    Exit(ADefaultEnabled);
  Result := (Value = '1') or SameText(Value, 'true');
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

function TDeepBasePluginManager.ActivatePluginInstance(const APlugin: IDeepBasePlugin;
  const AInfo: TPluginInfo; ALoadKind: TPluginLoadKind;
  const ASourcePath: string; APackageHandle: HMODULE;
  const APriorState: TPluginState; APersistEnabled: Boolean;
  out AErrorMsg: string): Boolean;
var
  ContextAware: IDeepBasePluginContextAware;
  ScopedCtx: IDeepBasePluginContext;
  Entry: TLoadedPlugin;
  OldState: TPluginState;
  InfoCopy: TPluginInfo;
  InitOk: Boolean;
begin
  Result := False;
  AErrorMsg := '';
  InfoCopy := AInfo;
  ScopedCtx := CreateScopedContext(InfoCopy.ID);

  if Supports(APlugin, IDeepBasePluginContextAware, ContextAware) then
    ContextAware.SetContext(ScopedCtx);
  ContextAware := nil;
  ScopedCtx := nil;

  try
    InitOk := APlugin.Initialize;
  except
    on E: Exception do
    begin
      AErrorMsg := 'Plugin initialization exception: ' + E.Message;
      Exit;
    end;
  end;

  if not InitOk then
  begin
    AErrorMsg := 'Plugin initialization failed';
    if APlugin.GetLastError <> '' then
      AErrorMsg := AErrorMsg + ': ' + APlugin.GetLastError;
    Exit;
  end;

  TMonitor.Enter(FLock);
  try
    // Re-check under lock before publish.
    if FPlugins.TryGetValue(InfoCopy.ID, Entry) then
    begin
      if (Entry.Plugin <> nil) and (Entry.State = psActive) then
      begin
        AErrorMsg := 'Plugin already loaded: ' + InfoCopy.Name;
        Exit;
      end;
      // Report the state before the transient psLoading was applied, so
      // subscribers observe Unloaded->Active / Error->Active (WO-014 P1-2).
      OldState := APriorState;
      Entry.Plugin := APlugin;
      Entry.Info := InfoCopy;
      Entry.BPLPath := ASourcePath;
      Entry.PackageHandle := APackageHandle;
      Entry.LoadKind := ALoadKind;
      Entry.State := psActive;
      Entry.Enabled := True;
      Entry.LastError := '';
      if Entry.LoadOrder < 0 then
      begin
        Entry.LoadOrder := FNextLoadOrder;
        Inc(FNextLoadOrder);
        if FLoadOrder.IndexOf(InfoCopy.ID) < 0 then
          FLoadOrder.Add(InfoCopy.ID);
      end;
      FPlugins.AddOrSetValue(InfoCopy.ID, Entry);
    end
    else
    begin
      OldState := psUnloaded;
      Entry := Default(TLoadedPlugin);
      Entry.Plugin := APlugin;
      Entry.Info := InfoCopy;
      Entry.BPLPath := ASourcePath;
      Entry.PackageHandle := APackageHandle;
      Entry.LoadKind := ALoadKind;
      Entry.State := psActive;
      Entry.Enabled := True;
      Entry.DefaultEnabled := True;
      Entry.LastError := '';
      Entry.LoadOrder := FNextLoadOrder;
      Inc(FNextLoadOrder);
      FPlugins.Add(InfoCopy.ID, Entry);
      FLoadOrder.Add(InfoCopy.ID);
    end;
    Result := True;
  finally
    TMonitor.Exit(FLock);
  end;

  if Result then
  begin
    FSafeGuard.ReEnablePlugin(GUIDToString(InfoCopy.ID));
    // R2-2: persist Enabled only after state commit, before notifying subscribers.
    if APersistEnabled then
      SetPluginEnabledSetting(InfoCopy.ID, True);
    FirePluginStateChanged(InfoCopy.ID, OldState, psActive);
    FirePluginLoaded(InfoCopy);
  end;
end;

function TDeepBasePluginManager.DeactivatePlugin(const PluginID: TGUID;
  ARemoveExternalEntry: Boolean; APersistDisabled: Boolean): Boolean;
var
  Entry, Other: TLoadedPlugin;
  DepID: TGUID;
  DependentNames: string;
  PluginIntf: IDeepBasePlugin;
  PackageHandle: HMODULE;
  LoadKind: TPluginLoadKind;
  PluginName: string;
  OldState: TPluginState;
begin
  Result := False;
  PluginIntf := nil;

  // Stage 1: under lock — existence, reverse deps, mark unloading, snapshot, unlock
  TMonitor.Enter(FLock);
  try
    if not FPlugins.TryGetValue(PluginID, Entry) then
      Exit;
    if (Entry.State = psUnloading) or (Entry.State = psLoading) then
      Exit(False);
    if (Entry.Plugin = nil) or (Entry.State = psUnloaded) then
    begin
      Entry.Enabled := False;
      Entry.State := psUnloaded;
      FPlugins.AddOrSetValue(PluginID, Entry);
      Exit(True);
    end;

    DependentNames := '';
    for Other in FPlugins.Values do
    begin
      if Other.Info.ID = PluginID then
        Continue;
      if (Other.Plugin = nil) or (Other.State <> psActive) then
        Continue;
      for DepID in Other.Info.Dependencies do
      begin
        if DepID = PluginID then
        begin
          if DependentNames <> '' then
            DependentNames := DependentNames + ', ';
          DependentNames := DependentNames + Other.Info.Name;
          Break;
        end;
      end;
    end;
    Other := Default(TLoadedPlugin);
    if DependentNames <> '' then
      raise EPluginInUse.CreateFmt(
        'Cannot unload plugin "%s": the following loaded plugins depend on it: %s',
        [Entry.Info.Name, DependentNames]);

    OldState := Entry.State;
    Entry.State := psUnloading;
    FPlugins.AddOrSetValue(PluginID, Entry);
    PluginIntf := Entry.Plugin;
    PackageHandle := Entry.PackageHandle;
    LoadKind := Entry.LoadKind;
    PluginName := Entry.Info.Name;
  finally
    TMonitor.Exit(FLock);
  end;

  // Stage 2: outside lock — drain in-flight for this ID only
  if not WaitForInFlightDrain(PluginID) then
  begin
    TMonitor.Enter(FLock);
    try
      if FPlugins.TryGetValue(PluginID, Entry) then
      begin
        Entry.State := psActive;
        Entry.LastError := Format(
          'In-flight drain timeout (%d ms); plugin restored to active',
          [FUnloadTimeoutMS]);
        FPlugins.AddOrSetValue(PluginID, Entry);
      end;
    finally
      TMonitor.Exit(FLock);
    end;
    raise EPluginInUse.CreateFmt(
      'Cannot unload plugin "%s": %d in-flight call(s) still active after %d ms timeout',
      [PluginName, GetInFlightFor(PluginID), FUnloadTimeoutMS]);
  end;

  // Stage 3: outside lock — Finalize
  if PluginIntf <> nil then
  begin
    try
      PluginIntf.Finalize;
    except
      on E: Exception do
        FirePluginError(PluginID, PluginName, 'Finalize failed: ' + E.Message, False);
    end;
  end;

  // Stage 4: under lock remove/retain entry; then clear refs; UnloadBPL; events
  TMonitor.Enter(FLock);
  try
    if FPlugins.TryGetValue(PluginID, Entry) then
    begin
      if (LoadKind = plkBuiltin) or (not ARemoveExternalEntry) then
      begin
        Entry.Plugin := nil;
        Entry.PackageHandle := 0;
        Entry.State := psUnloaded;
        Entry.Enabled := False;
        Entry.LastError := '';
        FPlugins.AddOrSetValue(PluginID, Entry);
      end
      else
      begin
        FPlugins.Remove(PluginID);
        FLoadOrder.Remove(PluginID);
      end;
    end;
    FInFlight.Remove(PluginID);
  finally
    TMonitor.Exit(FLock);
  end;

  PluginIntf := nil;
  Entry := Default(TLoadedPlugin);

  if (LoadKind = plkExternalBpl) and (PackageHandle <> 0) then
    UnloadBPL(PackageHandle);

  FSafeGuard.ReEnablePlugin(GUIDToString(PluginID));

  if APersistDisabled then
    SetPluginEnabledSetting(PluginID, False);

  FirePluginStateChanged(PluginID, OldState, psUnloaded);
  FirePluginUnloaded(PluginID);
  Result := True;
end;

function TDeepBasePluginManager.LoadPlugin(const BPLPath: string): Boolean;
var
  Handle: HMODULE;
  RegisterFunc: TRegisterPluginFunc;
  Plugin: IDeepBasePlugin;
  Info: TPluginInfo;
  ErrorMsg: string;
  ErrorID: TGUID;
  ErrorName: string;
  ErrorFatal: Boolean;
  LTrustStatus: Longint;
  Entry: TLoadedPlugin;
  AlreadyActive: Boolean;
begin
  EnsureOwnerThread;
  Result := False;
  ErrorMsg := '';
  ErrorID := TGUID.Empty;
  ErrorName := ExtractFileName(BPLPath);
  ErrorFatal := False;
  Plugin := nil;
  Info := Default(TPluginInfo);

  // Path / signature / LoadBPL / Register / Initialize — all outside FLock.
  if not IsValidPluginPath(BPLPath) then
  begin
    FirePluginError(TGUID.Empty, ErrorName,
      'Invalid plugin path (potential path traversal): ' + BPLPath, True);
    Exit;
  end;

  LTrustStatus := 0;
  if not VerifyPluginSignature(BPLPath, LTrustStatus) then
  begin
    FirePluginError(TGUID.Empty, ErrorName,
      Format('Plugin signature verification failed (0x%.8x): %s',
        [Cardinal(LTrustStatus), BPLPath]), True);
    Exit;
  end;

  Handle := LoadBPL(BPLPath);
  if Handle = 0 then
  begin
    FirePluginError(TGUID.Empty, ErrorName, 'Failed to load BPL: ' + BPLPath, False);
    Exit;
  end;

  try
    RegisterFunc := GetRegisterFunc(Handle);
    if not Assigned(RegisterFunc) then
    begin
      ErrorMsg := 'Plugin does not export RegisterPlugin function';
      Exit;
    end;

    try
      Plugin := RegisterFunc();
    except
      on E: Exception do
      begin
        ErrorMsg := 'RegisterPlugin failed: ' + E.Message;
        Exit;
      end;
    end;

    if Plugin = nil then
    begin
      ErrorMsg := 'RegisterPlugin returned nil';
      Exit;
    end;

    Info := Plugin.GetPluginInfo;
    ErrorID := Info.ID;
    ErrorName := Info.Name;

    if not GetPluginEnabledSetting(Info.ID) then
    begin
      // Disabled: inventory only, no FirePluginError.
      TMonitor.Enter(FLock);
      try
        if not FPlugins.ContainsKey(Info.ID) then
        begin
          Entry := Default(TLoadedPlugin);
          Entry.Info := Info;
          Entry.BPLPath := BPLPath;
          Entry.LoadKind := plkExternalBpl;
          Entry.State := psUnloaded;
          Entry.Enabled := False;
          Entry.DefaultEnabled := True;
          Entry.LoadOrder := -1;
          FPlugins.Add(Info.ID, Entry);
        end;
      finally
        TMonitor.Exit(FLock);
      end;
      Plugin := nil;
      UnloadBPL(Handle);
      Handle := 0;
      Exit(False);
    end;

    AlreadyActive := False;
    TMonitor.Enter(FLock);
    try
      if FPlugins.TryGetValue(Info.ID, Entry) and
        (((Entry.Plugin <> nil) and (Entry.State = psActive)) or
         (Entry.State in [psLoading, psUnloading])) then
        AlreadyActive := True;
    finally
      TMonitor.Exit(FLock);
    end;
    if AlreadyActive then
    begin
      ErrorMsg := 'Plugin already loaded: ' + Info.Name;
      Exit;
    end;

    if not CheckVersionCompatibility(Info.MinDeepBaseVersion) then
    begin
      ErrorMsg := Format('Plugin requires DeepBase %s, but current version is %s',
        [Info.MinDeepBaseVersion, DeepBase_VERSION]);
      Exit;
    end;

    if not CheckDependencies(Info) then
    begin
      ErrorMsg := 'Required dependencies not loaded';
      Exit;
    end;

    if not ActivatePluginInstance(Plugin, Info, plkExternalBpl, BPLPath, Handle, psUnloaded, False, ErrorMsg) then
      Exit;

    // Ownership of Handle transferred into registry on success.
    Handle := 0;
    Plugin := nil;
    Result := True;
  finally
    Plugin := nil;
    if (not Result) and (Handle <> 0) then
      UnloadBPL(Handle);
    if (not Result) and (ErrorMsg <> '') then
      FirePluginError(ErrorID, ErrorName, ErrorMsg, ErrorFatal);
    Info := Default(TPluginInfo);
  end;
end;

function TDeepBasePluginManager.UnloadPlugin(const PluginID: TGUID): Boolean;
begin
  EnsureOwnerThread;
  Result := DeactivatePlugin(PluginID, True);
end;

function TDeepBasePluginManager.LoadDllPluginInternal(const ADllPath: string;
  const AExpectedID: TGUID; AHasExpectedID: Boolean;
  const APriorState: TPluginState; APersistEnabled: Boolean;
  AHonorDisabledSetting: Boolean; out AErrorMsg: string): Boolean;
var
  LReason: string;
  LCAbi: TCAbiPlugin;
  LMetaBytes: TBytes;
  LInfo: TPluginInfo;
  LAdapter: IDeepBasePlugin;
  LEntry: TLoadedPlugin;
  LAlreadyActive: Boolean;
  LErrorID: TGUID;
  LErrorName: string;
  LErrorFatal: Boolean;
  {$IFDEF MSWINDOWS}
  LPinHandle: THandle;
  {$ENDIF}
begin
  Result := False;
  AErrorMsg := '';
  LCAbi := nil;
  LAdapter := nil;
  LInfo := Default(TPluginInfo);
  LErrorID := AExpectedID;
  LErrorName := ExtractFileName(ADllPath);
  LErrorFatal := False;

  if not IsValidDllPluginPath(ADllPath) then
  begin
    AErrorMsg := 'Invalid DLL plugin path (potential path traversal): ' + ADllPath;
    LErrorFatal := True;
    FirePluginError(LErrorID, LErrorName, AErrorMsg, LErrorFatal);
    Exit;
  end;

  {$IFDEF MSWINDOWS}
  LPinHandle := INVALID_HANDLE_VALUE;
  if not OpenDllReadPinHandle(ADllPath, LPinHandle) then
  begin
    AErrorMsg := Format('Failed to open/pin DLL for trust verification (Win32 error %d): %s',
      [GetLastError, ADllPath]);
    LErrorFatal := True;
    FirePluginError(LErrorID, LErrorName, AErrorMsg, LErrorFatal);
    Exit;
  end;
  try
  {$ENDIF}
    if not VerifyDllTrust(ADllPath, LReason) then
    begin
      AErrorMsg := LReason;
      LErrorFatal := True;
      FirePluginError(LErrorID, LErrorName, AErrorMsg, LErrorFatal);
      Exit;
    end;

    try
      LCAbi := TCAbiPlugin.Create(ADllPath);
    except
      on E: Exception do
      begin
        AErrorMsg := 'Failed to load C-ABI DLL plugin: ' + E.Message;
        FirePluginError(LErrorID, LErrorName, AErrorMsg, False);
        Exit;
      end;
    end;
  {$IFDEF MSWINDOWS}
  finally
    if LPinHandle <> INVALID_HANDLE_VALUE then
      CloseHandle(LPinHandle);
  end;
  {$ENDIF}

  try
    try
      LMetaBytes := LCAbi.GetMetadata;
    except
      on E: Exception do
      begin
        AErrorMsg := 'Failed to read C-ABI plugin metadata: ' + E.Message;
        Exit;
      end;
    end;

    if not ParseCAbiMetadataToPluginInfo(LMetaBytes, ADllPath, LInfo, AErrorMsg) then
      Exit;

    LErrorID := LInfo.ID;
    LErrorName := LInfo.Name;

    if AHasExpectedID and (LInfo.ID <> AExpectedID) then
    begin
      AErrorMsg := Format('DLL plugin ID mismatch: expected %s, got %s',
        [GUIDToString(AExpectedID), GUIDToString(LInfo.ID)]);
      Exit;
    end;

    if AHonorDisabledSetting and (not GetPluginEnabledSetting(LInfo.ID)) then
    begin
      // Disabled: record inventory without FirePluginError and unload DLL cleanly.
      TMonitor.Enter(FLock);
      try
        if not FPlugins.ContainsKey(LInfo.ID) then
        begin
          LEntry := Default(TLoadedPlugin);
          LEntry.Info := LInfo;
          LEntry.BPLPath := ADllPath;
          LEntry.LoadKind := plkExternalDll;
          LEntry.State := psUnloaded;
          LEntry.Enabled := False;
          LEntry.DefaultEnabled := True;
          LEntry.LoadOrder := -1;
          FPlugins.Add(LInfo.ID, LEntry);
        end;
      finally
        TMonitor.Exit(FLock);
      end;
      FreeAndNil(LCAbi);
      Exit(False);
    end;

    if not AHasExpectedID then
    begin
      LAlreadyActive := False;
      TMonitor.Enter(FLock);
      try
        if FPlugins.TryGetValue(LInfo.ID, LEntry) and
          (((LEntry.Plugin <> nil) and (LEntry.State = psActive)) or
           (LEntry.State in [psLoading, psUnloading])) then
          LAlreadyActive := True;
      finally
        TMonitor.Exit(FLock);
      end;
      if LAlreadyActive then
      begin
        AErrorMsg := 'Plugin already loaded: ' + LInfo.Name;
        Exit;
      end;
    end;

    if not CheckVersionCompatibility(LInfo.MinDeepBaseVersion) then
    begin
      AErrorMsg := Format('Plugin requires DeepBase %s, but current version is %s',
        [LInfo.MinDeepBaseVersion, DeepBase_VERSION]);
      Exit;
    end;

    if not CheckDependencies(LInfo) then
    begin
      AErrorMsg := 'Required dependencies not loaded';
      Exit;
    end;

    // Transfer LCAbi ownership to TCAbiPluginAdapter.
    LAdapter := TCAbiPluginAdapter.Create(LCAbi, LInfo);
    LCAbi := nil;

    if not ActivatePluginInstance(LAdapter, LInfo, plkExternalDll, ADllPath, 0,
      APriorState, APersistEnabled, AErrorMsg) then
      Exit;

    LAdapter := nil;
    Result := True;
  finally
    LAdapter := nil;
    FreeAndNil(LCAbi);
    if (not Result) and (AErrorMsg <> '') then
      FirePluginError(LErrorID, LErrorName, AErrorMsg, LErrorFatal);
  end;
end;

function TDeepBasePluginManager.LoadDllPlugin(const ADllPath: string): Boolean;
var
  LErrorMsg: string;
begin
  EnsureOwnerThread;
  Result := LoadDllPluginInternal(ADllPath, TGUID.Empty, False, psUnloaded,
    False, True, LErrorMsg);
end;

function TDeepBasePluginManager.ReloadDllPlugin(const PluginID: TGUID): Boolean;
var
  LEntry: TLoadedPlugin;
  LIsDll: Boolean;
  LIsActive: Boolean;
  LBusy: Boolean;
begin
  EnsureOwnerThread;
  LIsDll := False;
  LIsActive := False;
  LBusy := False;

  TMonitor.Enter(FLock);
  try
    if FPlugins.TryGetValue(PluginID, LEntry) then
    begin
      LIsDll := (LEntry.LoadKind = plkExternalDll) and (LEntry.BPLPath <> '');
      LBusy := LEntry.State in [psLoading, psUnloading];
      LIsActive := (LEntry.Plugin <> nil) and (LEntry.State = psActive);
    end;
  finally
    TMonitor.Exit(FLock);
  end;

  if (not LIsDll) or LBusy then
    Exit(False);

  if LIsActive then
  begin
    if not DeactivatePlugin(PluginID, False, False) then
      Exit(False);
  end;

  FSafeGuard.ReEnablePlugin(GUIDToString(PluginID));
  Result := EnablePlugin(PluginID);
end;

procedure TDeepBasePluginManager.DiscoverAndLoadExternalDlls;
type
  TDllCandidate = record
    DllPath: string;
    Info: TPluginInfo;
  end;
var
  LFiles: TArray<string>;
  LDllPath, LReason, LMetaErr: string;
  LCandidates: TList<TDllCandidate>;
  LIdToIdx: TDictionary<TGUID, Integer>;
  LAdj: TArray<TList<Integer>>;
  LInDegree: TArray<Integer>;
  LQueue: TList<Integer>;
  LOrdered: TList<Integer>;
  LCAbi: TCAbiPlugin;
  LMetaBytes: TBytes;
  LCand: TDllCandidate;
  I, J, LDepIdx, LCur, LNext, LHead: Integer;
  LDepID: TGUID;
begin
  if not TDirectory.Exists(FPluginsDir) then
    Exit;

  LFiles := TDirectory.GetFiles(FPluginsDir, '*.dll');
  if Length(LFiles) = 0 then
    Exit;
  TArray.Sort<string>(LFiles);

  LCandidates := TList<TDllCandidate>.Create;
  LIdToIdx := TDictionary<TGUID, Integer>.Create;
  LQueue := TList<Integer>.Create;
  LOrdered := TList<Integer>.Create;
  try
    // Phase 1: Path + pinned trust verification BEFORE LoadLibrary, then probe metadata.
    for LDllPath in LFiles do
    begin
      if not IsValidDllPluginPath(LDllPath) then
      begin
        FirePluginError(TGUID.Empty, ExtractFileName(LDllPath),
          'Invalid DLL plugin path (potential path traversal): ' + LDllPath, True);
        Continue;
      end;

      LCAbi := nil;
      try
        {$IFDEF MSWINDOWS}
        var LPinHandle: THandle := INVALID_HANDLE_VALUE;
        if not OpenDllReadPinHandle(LDllPath, LPinHandle) then
        begin
          FirePluginError(TGUID.Empty, ExtractFileName(LDllPath),
            Format('Failed to open/pin DLL for trust verification (Win32 error %d): %s',
              [GetLastError, LDllPath]), True);
          Continue;
        end;
        try
        {$ENDIF}
          if not VerifyDllTrust(LDllPath, LReason) then
          begin
            FirePluginError(TGUID.Empty, ExtractFileName(LDllPath), LReason, True);
            Continue;
          end;
          try
            LCAbi := TCAbiPlugin.Create(LDllPath);
          except
            on E: Exception do
            begin
              FirePluginError(TGUID.Empty, ExtractFileName(LDllPath),
                'Failed to probe C-ABI DLL plugin: ' + E.Message, False);
              Continue;
            end;
          end;
        {$IFDEF MSWINDOWS}
        finally
          if LPinHandle <> INVALID_HANDLE_VALUE then
            CloseHandle(LPinHandle);
        end;
        {$ENDIF}

        try
          LMetaBytes := LCAbi.GetMetadata;
        except
          on E: Exception do
          begin
            FirePluginError(TGUID.Empty, ExtractFileName(LDllPath),
              'Failed to probe C-ABI DLL plugin metadata: ' + E.Message, False);
            Continue;
          end;
        end;

        if not ParseCAbiMetadataToPluginInfo(LMetaBytes, LDllPath, LCand.Info, LMetaErr) then
        begin
          FirePluginError(TGUID.Empty, ExtractFileName(LDllPath), LMetaErr, False);
          Continue;
        end;
      finally
        FreeAndNil(LCAbi);
      end;

      if LIdToIdx.ContainsKey(LCand.Info.ID) then
      begin
        FirePluginError(LCand.Info.ID, LCand.Info.Name,
          'Duplicate external DLL plugin ID discovered: ' + GUIDToString(LCand.Info.ID), False);
        Continue;
      end;

      LCand.DllPath := LDllPath;
      LIdToIdx.Add(LCand.Info.ID, LCandidates.Count);
      LCandidates.Add(LCand);
    end;

    if LCandidates.Count = 0 then
      Exit;

    // Phase 2: Kahn topological sort on intra-batch dependencies + cycle detection.
    SetLength(LAdj, LCandidates.Count);
    SetLength(LInDegree, LCandidates.Count);
    for I := 0 to LCandidates.Count - 1 do
    begin
      LAdj[I] := TList<Integer>.Create;
      LInDegree[I] := 0;
    end;
    try
      for I := 0 to LCandidates.Count - 1 do
      begin
        for LDepID in LCandidates[I].Info.Dependencies do
        begin
          if LDepID = LCandidates[I].Info.ID then
            Inc(LInDegree[I]) // self-cycle
          else if LIdToIdx.TryGetValue(LDepID, LDepIdx) then
          begin
            LAdj[LDepIdx].Add(I);
            Inc(LInDegree[I]);
          end;
        end;
      end;

      for I := 0 to LCandidates.Count - 1 do
        if LInDegree[I] = 0 then
          LQueue.Add(I);

      LHead := 0;
      while LHead < LQueue.Count do
      begin
        LCur := LQueue[LHead];
        Inc(LHead);
        LOrdered.Add(LCur);
        for J := 0 to LAdj[LCur].Count - 1 do
        begin
          LNext := LAdj[LCur][J];
          Dec(LInDegree[LNext]);
          if LInDegree[LNext] = 0 then
            LQueue.Add(LNext);
        end;
      end;

      // Load acyclic DLLs in dependency order.
      for I := 0 to LOrdered.Count - 1 do
        LoadDllPlugin(LCandidates[LOrdered[I]].DllPath);

      // Report any cyclic / cycle-blocked candidates.
      for I := 0 to LCandidates.Count - 1 do
        if LInDegree[I] > 0 then
          FirePluginError(LCandidates[I].Info.ID, LCandidates[I].Info.Name,
            'Dependency cycle detected among external DLL plugins', False);
    finally
      for I := 0 to High(LAdj) do
        LAdj[I].Free;
    end;
  finally
    LOrdered.Free;
    LQueue.Free;
    LIdToIdx.Free;
    LCandidates.Free;
  end;
end;

function TDeepBasePluginManager.InvokePlugin(const PluginID: TGUID;
  const ARequest: TBytes; out AResponse: TBytes; out AErrorMsg: string): Boolean;
var
  LKey, LName: string;
  LPlugin: IDeepBasePlugin;
  LInvokable: IDeepBaseInvokablePlugin;
  LEntry: TLoadedPlugin;
  LErrCode: Integer;
begin
  Result := False;
  AResponse := nil;
  AErrorMsg := '';
  LKey := GUIDToString(PluginID);

  if FSafeGuard.IsPluginDisabled(LKey) then
  begin
    AErrorMsg := 'Plugin circuit breaker is open (disabled after repeated failures): ' + LKey;
    Exit;
  end;

  if not AcquirePluginCall(PluginID) then
  begin
    AErrorMsg := 'Plugin is not active or is unloading: ' + LKey;
    Exit;
  end;
  try
    LPlugin := nil;
    LName := LKey;
    TMonitor.Enter(FLock);
    try
      if FPlugins.TryGetValue(PluginID, LEntry) and (LEntry.State = psActive) then
      begin
        LPlugin := LEntry.Plugin;
        LName := LEntry.Info.Name;
      end;
    finally
      TMonitor.Exit(FLock);
    end;

    if LPlugin = nil then
    begin
      AErrorMsg := 'Plugin is no longer active: ' + LName;
      Exit;
    end;

    if not Supports(LPlugin, IDeepBaseInvokablePlugin, LInvokable) then
    begin
      AErrorMsg := 'Plugin does not support IDeepBaseInvokablePlugin: ' + LName;
      Exit;
    end;

    try
      if LPlugin is TCAbiPluginAdapter then
      begin
        LErrCode := DBP_OK;
        Result := TCAbiPluginAdapter(LPlugin).InvokeEx(ARequest, AResponse, LErrCode, AErrorMsg);
        if Result then
          FSafeGuard.ResetCrashCount(LKey)
        else if LErrCode = DBP_ERR_INTERNAL then
        begin
          FSafeGuard.RecordCrash(LKey);
          if Assigned(FSafeGuard.OnCrash) then
            FSafeGuard.OnCrash(LKey, 'DBP_ERR_INTERNAL', AErrorMsg);
          FirePluginError(PluginID, LName, 'Plugin internal error: ' + AErrorMsg, False);
        end;
      end
      else
      begin
        Result := LInvokable.Invoke(ARequest, AResponse);
        if Result then
          FSafeGuard.ResetCrashCount(LKey)
        else
          AErrorMsg := LInvokable.GetLastInvokeError;
      end;
    except
      on E: Exception do
      begin
        FSafeGuard.RecordCrash(LKey);
        if Assigned(FSafeGuard.OnCrash) then
          FSafeGuard.OnCrash(LKey, E.ClassName, E.Message);
        AErrorMsg := 'Plugin invocation exception: ' + E.Message;
        FirePluginError(PluginID, LName, AErrorMsg, False);
        Result := False;
      end;
    end;
  finally
    LInvokable := nil;
    LPlugin := nil;
    ReleasePluginCall(PluginID);
  end;
end;

function TDeepBasePluginManager.InvokePlugin(const PluginID: TGUID;
  const ARequest: TBytes; out AResponse: TBytes): Boolean;
var
  LErr: string;
begin
  Result := InvokePlugin(PluginID, ARequest, AResponse, LErr);
end;

function TDeepBasePluginManager.InvokePluginJson(const PluginID: TGUID;
  const ARequestJson: string; out AResponseJson: string;
  out AErrorMsg: string): Boolean;
var
  LReqBytes, LRespBytes: TBytes;
begin
  AResponseJson := '';
  LReqBytes := TEncoding.UTF8.GetBytes(ARequestJson);
  Result := InvokePlugin(PluginID, LReqBytes, LRespBytes, AErrorMsg);
  if Result and (Length(LRespBytes) > 0) then
    AResponseJson := TEncoding.UTF8.GetString(LRespBytes);
end;

function TDeepBasePluginManager.InvokePluginJson(const PluginID: TGUID;
  const ARequestJson: string; out AResponseJson: string): Boolean;
var
  LErr: string;
begin
  Result := InvokePluginJson(PluginID, ARequestJson, AResponseJson, LErr);
end;

procedure TDeepBasePluginManager.LoadAllPlugins;
var
  Files: TArray<string>;
  BPLPath: string;
  Ids: TArray<TGUID>;
  I: Integer;
  Entry: TLoadedPlugin;
  DefEnabled: Boolean;
begin
  EnsureOwnerThread;
  // Activate enabled builtins in registration order (R2-3).
  TMonitor.Enter(FLock);
  try
    SetLength(Ids, FBuiltinOrder.Count);
    for I := 0 to FBuiltinOrder.Count - 1 do
      Ids[I] := FBuiltinOrder[I];
  finally
    TMonitor.Exit(FLock);
  end;
  for I := 0 to High(Ids) do
  begin
    TMonitor.Enter(FLock);
    try
      if not FPlugins.TryGetValue(Ids[I], Entry) then
        Continue;
      if (Entry.LoadKind <> plkBuiltin) or not Assigned(Entry.Factory) then
        Continue;
      DefEnabled := Entry.DefaultEnabled;
    finally
      TMonitor.Exit(FLock);
    end;
    if GetPluginEnabledSetting(Ids[I], DefEnabled) then
      EnablePlugin(Ids[I]);
  end;

  if not TDirectory.Exists(FPluginsDir) then
  begin
    TDirectory.CreateDirectory(FPluginsDir);
    Exit;
  end;

  Files := TDirectory.GetFiles(FPluginsDir, '*.bpl');
  for BPLPath in Files do
    LoadPlugin(BPLPath);

  DiscoverAndLoadExternalDlls;
end;

procedure TDeepBasePluginManager.UnloadAllPlugins;
var
  Ids: TArray<TGUID>;
  I: Integer;
begin
  EnsureOwnerThread;
  TMonitor.Enter(FLock);
  try
    SetLength(Ids, FLoadOrder.Count);
    for I := 0 to FLoadOrder.Count - 1 do
      Ids[I] := FLoadOrder[I];
  finally
    TMonitor.Exit(FLock);
  end;

  for I := High(Ids) downto 0 do
  begin
    try
      DeactivatePlugin(Ids[I], True);
    except
      on E: EPluginInUse do
        FirePluginError(Ids[I], 'UnloadAllPlugins', E.Message, True);
    end;
  end;
end;

function TDeepBasePluginManager.GetPlugin(const PluginID: TGUID): IDeepBasePlugin;
var
  LoadedRec: TLoadedPlugin;
begin
  Result := nil;
  TMonitor.Enter(FLock);
  try
    if FPlugins.TryGetValue(PluginID, LoadedRec) and (LoadedRec.State = psActive) then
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
    SetLength(Result, 0);
    for LoadedRec in FPlugins.Values do
    begin
      if (LoadedRec.Plugin <> nil) and (LoadedRec.State = psActive) then
      begin
        I := Length(Result);
        SetLength(Result, I + 1);
        Result[I] := LoadedRec.Info;
      end;
    end;
  finally
    TMonitor.Exit(FLock);
  end;
end;

function TDeepBasePluginManager.GetAllPlugins: TArray<TPluginDescriptor>;
var
  I: Integer;
  LoadedRec: TLoadedPlugin;
  Desc: TPluginDescriptor;
begin
  TMonitor.Enter(FLock);
  try
    SetLength(Result, FPlugins.Count);
    I := 0;
    for LoadedRec in FPlugins.Values do
    begin
      Desc.Info := LoadedRec.Info;
      Desc.LoadKind := LoadedRec.LoadKind;
      Desc.State := LoadedRec.State;
      Desc.Enabled := LoadedRec.Enabled;
      Desc.DefaultEnabled := LoadedRec.DefaultEnabled;
      Desc.SourcePath := LoadedRec.BPLPath;
      Desc.LastError := LoadedRec.LastError;
      Result[I] := Desc;
      Inc(I);
    end;
  finally
    TMonitor.Exit(FLock);
  end;
end;

function TDeepBasePluginManager.GetPluginState(const PluginID: TGUID): TPluginState;
var
  LoadedRec: TLoadedPlugin;
begin
  TMonitor.Enter(FLock);
  try
    if FPlugins.TryGetValue(PluginID, LoadedRec) then
      Result := LoadedRec.State
    else
      Result := psUnloaded;
  finally
    TMonitor.Exit(FLock);
  end;
end;

function TDeepBasePluginManager.IsPluginLoaded(const PluginID: TGUID): Boolean;
var
  LoadedRec: TLoadedPlugin;
begin
  TMonitor.Enter(FLock);
  try
    Result := FPlugins.TryGetValue(PluginID, LoadedRec) and
      (LoadedRec.Plugin <> nil) and (LoadedRec.State = psActive);
  finally
    TMonitor.Exit(FLock);
  end;
end;

function TDeepBasePluginManager.PluginCount: Integer;
var
  LoadedRec: TLoadedPlugin;
begin
  Result := 0;
  TMonitor.Enter(FLock);
  try
    for LoadedRec in FPlugins.Values do
      if (LoadedRec.Plugin <> nil) and (LoadedRec.State = psActive) then
        Inc(Result);
  finally
    TMonitor.Exit(FLock);
  end;
end;

procedure TDeepBasePluginManager.SetPluginEnabled(const PluginID: TGUID; Enabled: Boolean);
begin
  if Enabled then
    EnablePlugin(PluginID)
  else
    DisablePlugin(PluginID);
end;

function TDeepBasePluginManager.IsPluginEnabled(const PluginID: TGUID): Boolean;
var
  Entry: TLoadedPlugin;
  Def: Boolean;
begin
  Def := True;
  TMonitor.Enter(FLock);
  try
    if FPlugins.TryGetValue(PluginID, Entry) then
      Def := Entry.DefaultEnabled;
  finally
    TMonitor.Exit(FLock);
  end;
  Result := GetPluginEnabledSetting(PluginID, Def);
end;

function TDeepBasePluginManager.RegisterBuiltinPluginFactory(const APluginID: TGUID;
  const AFactory: TFunc<IDeepBasePlugin>; ADefaultEnabled: Boolean): Boolean;
var
  Entry: TLoadedPlugin;
  Probe: IDeepBasePlugin;
  Info: TPluginInfo;
  Dup: Boolean;
begin
  EnsureOwnerThread;
  Result := False;
  if (APluginID = TGUID.Empty) or not Assigned(AFactory) then
  begin
    FirePluginError(APluginID, 'RegisterBuiltinPluginFactory',
      'PluginID empty or factory nil', False);
    Exit;
  end;

  TMonitor.Enter(FLock);
  try
    Dup := FPlugins.ContainsKey(APluginID);
  finally
    TMonitor.Exit(FLock);
  end;
  if Dup then
  begin
    FirePluginError(APluginID, 'RegisterBuiltinPluginFactory',
      'Duplicate plugin ID', False);
    Exit;
  end;

  // Probe for metadata only; discard — constructors must be side-effect free.
  try
    Probe := AFactory();
  except
    on E: Exception do
    begin
      FirePluginError(APluginID, 'RegisterBuiltinPluginFactory',
        'Factory probe failed: ' + E.Message, False);
      Exit;
    end;
  end;
  if Probe = nil then
  begin
    FirePluginError(APluginID, 'RegisterBuiltinPluginFactory',
      'Factory returned nil', False);
    Exit;
  end;
  Info := Probe.GetPluginInfo;
  if Info.ID <> APluginID then
  begin
    Probe := nil;
    FirePluginError(APluginID, 'RegisterBuiltinPluginFactory',
      'Factory plugin ID mismatch', False);
    Exit;
  end;
  Probe := nil;

  // R2-1: never force-write Enabled; honor stored config or DefaultEnabled.
  Entry := Default(TLoadedPlugin);
  Entry.Info := Info;
  Entry.LoadKind := plkBuiltin;
  Entry.State := psUnloaded;
  Entry.DefaultEnabled := ADefaultEnabled;
  Entry.Enabled := GetPluginEnabledSetting(APluginID, ADefaultEnabled);
  Entry.Factory := AFactory;
  Entry.LoadOrder := -1;

  Dup := False;
  TMonitor.Enter(FLock);
  try
    if FPlugins.ContainsKey(APluginID) then
      Dup := True
    else
    begin
      FPlugins.Add(APluginID, Entry);
      FBuiltinOrder.Add(APluginID);
      Result := True;
    end;
  finally
    TMonitor.Exit(FLock);
  end;
  if Dup then
    FirePluginError(APluginID, 'RegisterBuiltinPluginFactory',
      'Duplicate plugin ID', False);
end;

function TDeepBasePluginManager.EnablePlugin(const PluginID: TGUID): Boolean;
var
  Entry: TLoadedPlugin;
  Plugin: IDeepBasePlugin;
  Factory: TFunc<IDeepBasePlugin>;
  ErrorMsg: string;
  Info: TPluginInfo;
  Name: string;
  DllPath: string;
  LoadKind: TPluginLoadKind;
  Unknown: Boolean;
  AlreadyActive: Boolean;
  Busy: Boolean;
  UnsupportedKind: Boolean;
  PriorState: TPluginState;
begin
  EnsureOwnerThread;
  Plugin := nil;
  Factory := nil;
  Name := '';
  DllPath := '';
  LoadKind := plkBuiltin;
  Unknown := False;
  AlreadyActive := False;
  Busy := False;
  UnsupportedKind := False;
  PriorState := psUnloaded;

  TMonitor.Enter(FLock);
  try
    if not FPlugins.TryGetValue(PluginID, Entry) then
      Unknown := True
    else if (Entry.Plugin <> nil) and (Entry.State = psActive) then
      AlreadyActive := True
    else if (Entry.State = psLoading) or (Entry.State = psUnloading) then
      Busy := True
    else if (Entry.LoadKind = plkBuiltin) and Assigned(Entry.Factory) then
    begin
      PriorState := Entry.State;
      Entry.State := psLoading;
      FPlugins.AddOrSetValue(PluginID, Entry);
      Factory := Entry.Factory;
      Info := Entry.Info;
      Name := Entry.Info.Name;
      LoadKind := plkBuiltin;
    end
    else if (Entry.LoadKind = plkExternalDll) and (Entry.BPLPath <> '') then
    begin
      PriorState := Entry.State;
      Entry.State := psLoading;
      FPlugins.AddOrSetValue(PluginID, Entry);
      DllPath := Entry.BPLPath;
      Info := Entry.Info;
      Name := Entry.Info.Name;
      LoadKind := plkExternalDll;
    end
    else
      UnsupportedKind := True;
  finally
    TMonitor.Exit(FLock);
  end;

  if Unknown then
  begin
    SetPluginEnabledSetting(PluginID, True);
    Exit(True);
  end;
  if AlreadyActive then
    Exit(True);
  if Busy or UnsupportedKind then
    Exit(False);

  if LoadKind = plkExternalDll then
  begin
    Result := LoadDllPluginInternal(DllPath, PluginID, True, PriorState, True,
      False, ErrorMsg);
    if not Result then
    begin
      TMonitor.Enter(FLock);
      try
        if FPlugins.TryGetValue(PluginID, Entry) then
        begin
          Entry.State := psError;
          Entry.LastError := ErrorMsg;
          FPlugins.AddOrSetValue(PluginID, Entry);
        end;
      finally
        TMonitor.Exit(FLock);
      end;
    end;
    Exit;
  end;

  if not Assigned(Factory) then
    Exit(False);

  if not CheckDependencies(Info) then
  begin
    TMonitor.Enter(FLock);
    try
      if FPlugins.TryGetValue(PluginID, Entry) then
      begin
        Entry.State := psError;
        Entry.LastError := 'Required dependencies not loaded';
        FPlugins.AddOrSetValue(PluginID, Entry);
      end;
    finally
      TMonitor.Exit(FLock);
    end;
    FirePluginError(PluginID, Name, 'Required dependencies not loaded', False);
    Exit(False);
  end;

  try
    Plugin := Factory();
  except
    on E: Exception do
    begin
      TMonitor.Enter(FLock);
      try
        if FPlugins.TryGetValue(PluginID, Entry) then
        begin
          Entry.State := psError;
          Entry.LastError := 'Factory failed: ' + E.Message;
          FPlugins.AddOrSetValue(PluginID, Entry);
        end;
      finally
        TMonitor.Exit(FLock);
      end;
      FirePluginError(PluginID, Name, 'Factory failed: ' + E.Message, False);
      Exit(False);
    end;
  end;
  if Plugin = nil then
  begin
    TMonitor.Enter(FLock);
    try
      if FPlugins.TryGetValue(PluginID, Entry) then
      begin
        Entry.State := psError;
        Entry.LastError := 'Factory returned nil';
        FPlugins.AddOrSetValue(PluginID, Entry);
      end;
    finally
      TMonitor.Exit(FLock);
    end;
    FirePluginError(PluginID, Name, 'Factory returned nil', False);
    Exit(False);
  end;

  Info := Plugin.GetPluginInfo;
  if not ActivatePluginInstance(Plugin, Info, plkBuiltin, '', 0, PriorState, True, ErrorMsg) then
  begin
    Plugin := nil;
    TMonitor.Enter(FLock);
    try
      if FPlugins.TryGetValue(PluginID, Entry) then
      begin
        Entry.State := psError;
        Entry.LastError := ErrorMsg;
        FPlugins.AddOrSetValue(PluginID, Entry);
      end;
    finally
      TMonitor.Exit(FLock);
    end;
    FirePluginError(PluginID, Name, ErrorMsg, False);
    Exit(False);
  end;
  Plugin := nil;
  Result := True;
end;

function TDeepBasePluginManager.DisablePlugin(const PluginID: TGUID): Boolean;
var
  Entry: TLoadedPlugin;
  Unknown: Boolean;
  AlreadyOff: Boolean;
begin
  EnsureOwnerThread;
  Unknown := False;
  AlreadyOff := False;

  TMonitor.Enter(FLock);
  try
    if not FPlugins.TryGetValue(PluginID, Entry) then
      Unknown := True
    else if (Entry.Plugin = nil) or (Entry.State = psUnloaded) then
    begin
      Entry.Enabled := False;
      Entry.State := psUnloaded;
      FPlugins.AddOrSetValue(PluginID, Entry);
      AlreadyOff := True;
    end;
  finally
    TMonitor.Exit(FLock);
  end;

  if Unknown or AlreadyOff then
  begin
    SetPluginEnabledSetting(PluginID, False);
    Exit(True);
  end;

  Result := DeactivatePlugin(PluginID, False, True);
end;

procedure TDeepBasePluginManager.RegisterHostService(const AServiceId: string;
  const AService: IInterface);
begin
  if AServiceId = '' then
    Exit;
  TMonitor.Enter(FLock);
  try
    FHostServices.AddOrSetValue(AServiceId, AService);
  finally
    TMonitor.Exit(FLock);
  end;
end;

procedure TDeepBasePluginManager.UnregisterHostService(const AServiceId: string);
begin
  TMonitor.Enter(FLock);
  try
    FHostServices.Remove(AServiceId);
  finally
    TMonitor.Exit(FLock);
  end;
end;

procedure TDeepBasePluginManager.NotifyLanguageChanged(const NewLanguage: string);
var
  Snapshot: TArray<TLoadedPluginData>;
  Item: TLoadedPluginData;
  EventHandler: IDeepBasePluginEvents;
begin
  Snapshot := SnapshotLoadedPlugins;
  for Item in Snapshot do
  begin
    if not AcquirePluginCall(Item.Info.ID) then
      Continue;
    try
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
    finally
      ReleasePluginCall(Item.Info.ID);
    end;
  end;
end;

procedure TDeepBasePluginManager.NotifyThemeChanged(const NewTheme: string);
var
  Snapshot: TArray<TLoadedPluginData>;
  Item: TLoadedPluginData;
  EventHandler: IDeepBasePluginEvents;
begin
  Snapshot := SnapshotLoadedPlugins;
  for Item in Snapshot do
  begin
    if not AcquirePluginCall(Item.Info.ID) then
      Continue;
    try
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
    finally
      ReleasePluginCall(Item.Info.ID);
    end;
  end;
end;

procedure TDeepBasePluginManager.NotifyConfigChanged(const Key, OldValue, NewValue: string);
var
  Snapshot: TArray<TLoadedPluginData>;
  Item: TLoadedPluginData;
  EventHandler: IDeepBasePluginEvents;
begin
  Snapshot := SnapshotLoadedPlugins;
  for Item in Snapshot do
  begin
    if not AcquirePluginCall(Item.Info.ID) then
      Continue;
    try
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
    finally
      ReleasePluginCall(Item.Info.ID);
    end;
  end;
end;

function TDeepBasePluginManager.IsValidPluginPathWithExt(const Path,
  ExpectedExt: string): Boolean;
var
  CanonicalPath, PluginsCanonical, TailPath: string;
  {$IFDEF MSWINDOWS}
  FinalFile, FinalPluginsDir: string;
  {$ENDIF}
begin
  try
    if Trim(Path) = '' then
      Exit(False);

    CanonicalPath := TPath.GetFullPath(Path);
    PluginsCanonical := ExcludeTrailingPathDelimiter(TPath.GetFullPath(FPluginsDir));

    // Reject NTFS Alternate Data Streams (any ':' after drive prefix "C:").
    if (Length(CanonicalPath) >= 2) and (CanonicalPath[2] = ':') then
      TailPath := CanonicalPath.Substring(2)
    else
      TailPath := CanonicalPath;
    if TailPath.Contains(':') then
      Exit(False);

    // Must be strictly inside PluginsCanonical (case-insensitive on Windows).
    Result := CanonicalPath.StartsWith(PluginsCanonical + TPath.DirectorySeparatorChar, True);

    // Extension check on canonicalized path.
    if Result then
      Result := SameText(TPath.GetExtension(CanonicalPath), ExpectedExt);

    {$IFDEF MSWINDOWS}
    // Resolve symlinks / junctions when target exists so reparse points cannot escape FPluginsDir.
    if Result and FileExists(CanonicalPath) then
    begin
      if (not ResolveFinalWinPath(PluginsCanonical, FinalPluginsDir)) or
         (not ResolveFinalWinPath(CanonicalPath, FinalFile)) then
        Exit(False);
      Result := FinalFile.StartsWith(FinalPluginsDir + TPath.DirectorySeparatorChar, True) and
                SameText(TPath.GetExtension(FinalFile), ExpectedExt);
    end;
    {$ENDIF}
  except
    on E: Exception do
      Result := False;
  end;
end;

function TDeepBasePluginManager.IsValidPluginPath(const Path: string): Boolean;
begin
  Result := IsValidPluginPathWithExt(Path, '.bpl');
end;

function TDeepBasePluginManager.IsValidDllPluginPath(const Path: string): Boolean;
begin
  Result := IsValidPluginPathWithExt(Path, '.dll');
end;

function TDeepBasePluginManager.VerifyDllTrust(const Path: string;
  out AReason: string): Boolean;
var
  LVerifier: IDeepBaseDllTrustVerifier;
  LManifestReason: string;
  LTrustStatus: Longint;
begin
  Result := False;
  AReason := '';
  LManifestReason := '';

  // When host injects a pinned DllTrustVerifier (e.g. RSA-2048 signed manifest
  // + SHA-256 + anti-rollback + expiry), it is authoritative: do NOT fall back
  // to unpinned WinVerifyTrust on rejection.
  LVerifier := FDllTrustVerifier;
  if LVerifier <> nil then
  begin
    if LVerifier.VerifyDllTrust(Path, LManifestReason) then
      Exit(True);
    AReason := Format('DLL trust verification failed (%s): %s', [LManifestReason, Path]);
    Exit(False);
  end;

  LTrustStatus := 0;
  if VerifyPluginSignature(Path, LTrustStatus) then
    Exit(True);

  AReason := Format('DLL trust verification failed (no manifest verifier; WinVerifyTrust: 0x%.8x): %s',
    [Cardinal(LTrustStatus), Path]);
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
  ATrustStatus := Longint($80092026);
  if DeepBase.Logging.Logger <> nil then
    DeepBase.Logging.Logger.Warn('Plugin signature verification not available on this platform (fail-closed): ' + Path, 'Plugin');
  Result := False;
end;
{$ENDIF}

end.
