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
  DeepBase.Plugin.UI.Types,
  DeepBase.Plugins.SafeGuard,
  DeepBase.PluginManager.Context;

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
    LoadEpoch: UInt64;
    Factory: TFunc<IDeepBasePlugin>;
  end;

  // Callback types and TPluginContext re-exported from DeepBase.PluginManager.Context
  TPluginGetConfigFunc = DeepBase.PluginManager.Context.TPluginGetConfigFunc;
  TPluginSetConfigProc = DeepBase.PluginManager.Context.TPluginSetConfigProc;
  TPluginTranslateFunc = DeepBase.PluginManager.Context.TPluginTranslateFunc;
  TPluginLogProc = DeepBase.PluginManager.Context.TPluginLogProc;
  TPluginTryGetServiceFunc = DeepBase.PluginManager.Context.TPluginTryGetServiceFunc;
  TPluginContext = DeepBase.PluginManager.Context.TPluginContext;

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
    FNextLoadEpoch: UInt64;
    { Per-PluginID in-flight call counts (A8 / WO-014). }
    FInFlight: TDictionary<TGUID, Integer>;
    FHostServices: TDictionary<string, IInterface>;
    FUnloadTimeoutMS: Cardinal;
    FOwnerThreadId: TThreadID;
    FDrainEvent: TEvent;
    FDllTrustVerifier: IDeepBaseDllTrustVerifier;
    FActionHost: IPluginActionHost;
    FSafeGuard: TPluginSafeGuard;
    
    // Events
    FOnPluginLoaded: TPluginLoadedEvent;
    FOnPluginUnloaded: TPluginUnloadedEvent;
    FOnPluginError: TPluginErrorEvent;
    FOnPluginStateChanged: TPluginStateChangedEvent;
    FOnPluginStopping: TPluginStoppingEvent;
    
    // Internal methods
    function LoadBPL(const Path: string): HMODULE;
    procedure UnloadBPL(Handle: HMODULE);
    function GetRegisterFunc(Handle: HMODULE): TRegisterPluginFunc;
    procedure RecordDisabledEntry(const AInfo: TPluginInfo; const APath: string;
      AKind: TPluginLoadKind);
    function IsEntryActiveOrBusy(const AID: TGUID): Boolean;
    procedure SetEntryErrorState(const AID: TGUID; const AErrMsg: string);
    function ReloadExternalByKind(const PluginID: TGUID;
      AExpectedKind: TPluginLoadKind): Boolean;
    function CheckDependencies(const Info: TPluginInfo): Boolean;
    function CheckVersionCompatibility(const MinVersion: string): Boolean;
    procedure FirePluginLoaded(const Info: TPluginInfo);
    procedure FirePluginUnloaded(const PluginID: TGUID);
    procedure FirePluginError(const PluginID: TGUID; const PluginName, ErrorMsg: string; IsFatal: Boolean);
    procedure FirePluginStateChanged(const PluginID: TGUID; OldState, NewState: TPluginState);
    procedure FirePluginStopping(const PluginID: TGUID; ALoadEpoch: UInt64);
    procedure DispatchPluginEvent(const AEventName: string;
      const ACallback: TProc<IDeepBasePluginEvents>);
    function IsValidPluginPathWithExt(const Path, ExpectedExt: string): Boolean;
    function IsValidPluginPath(const Path: string): Boolean;
    function VerifyPluginSignature(const Path: string; out ATrustStatus: Longint): Boolean;
    function LoadDllPluginInternal(const ADllPath: string;
      const AExpectedID: TGUID; AHasExpectedID: Boolean;
      const APriorState: TPluginState; APersistEnabled: Boolean;
      AHonorDisabledSetting: Boolean; out AErrorMsg: string): Boolean;
    function LoadDataJsonPluginInternal(const AJsonPath: string;
      const AExpectedID: TGUID; AHasExpectedID: Boolean;
      const APriorState: TPluginState; APersistEnabled: Boolean;
      AHonorDisabledSetting: Boolean; out AErrorMsg: string): Boolean;
    procedure DiscoverAndLoadExternalDlls;
    procedure DiscoverAndLoadDataJsonPlugins;
    procedure PopulateArtifactLoadEnv(AEnvPtr: Pointer);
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
    /// <summary>Synchronous, owner-thread only. Loads a verified signed zero-code *.plugin.json data plugin from single-read memory snapshot.</summary>
    function LoadDataJsonPlugin(const AJsonPath: string): Boolean;
    /// <summary>Synchronous, owner-thread only. Hot-reloads a signed *.plugin.json data plugin.</summary>
    function ReloadDataJsonPlugin(const PluginID: TGUID): Boolean;
    /// <summary>Synchronous, owner-thread only (raises EInvalidOperation on other threads). Unloads by ID (external BPL, external DLL, or builtin). Plugin Finalize must not long-block.</summary>
    function UnloadPlugin(const PluginID: TGUID): Boolean;
    /// <summary>Synchronous, owner-thread only (raises EInvalidOperation on other threads). Activates enabled builtins (registration order), external BPLs, then external C-ABI DLLs in topological dependency order.</summary>
    procedure LoadAllPlugins;
    /// <summary>Synchronous, owner-thread only (raises EInvalidOperation on other threads). Deactivates all plugins in reverse load order.</summary>
    procedure UnloadAllPlugins;
    /// <summary>Owner-thread only. Redirects PluginsDir before initial LoadAllPlugins (or when no external plugins are active).</summary>
    procedure SetPluginsDirectory(const ANewDir: string);
    /// <summary>
    /// Owner-thread only. Live hot-swap for pure-data (*.plugin.json) changes ONLY
    /// (caller guarantees zero DLL/BPL changes). Preserves user Enabled prefs and
    /// invokes AOnPluginRemoved for plugins dropped from the new generation.
    /// </summary>
    function HotSwapDataPluginsFromDirectory(const ANewDir: string;
      const AOnPluginRemoved: TProc<TGUID> = nil): Boolean;
    /// <summary>Owner-thread transactional swap for pure-data (*.plugin.json) plugins with zero-in-flight pre-check and rollback if ADurableCommit returns False.</summary>
    function HotSwapDataPluginsTransactional(const ANewDir: string;
      const ADurableCommit: TFunc<Boolean>; const AOnPluginRemoved: TProc<TGUID>;
      out ADeferredBusy: Boolean): Boolean;
    /// <summary>Thread-safe invocation of a registered IDeepBaseHostCallService by service ID.</summary>
    function InvokeHostService(const AServiceId: string; const ARequest: TBytes;
      out AResponse: TBytes; out AErrorMsg: string): Boolean;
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
    /// <summary>Thread-safe epoch-pinned JSON invocation; rejects calls whose LoadEpoch no longer matches the active instance.</summary>
    function InvokePluginJsonForEpoch(const PluginID: TGUID; AExpectedEpoch: UInt64;
      const ARequestJson: string; out AResponseJson: string; out AErrorMsg: string): Boolean;
    /// <summary>Thread-safe read-only query of the monotonic activation epoch (0 when inactive/unknown).</summary>
    function GetPluginLoadEpoch(const PluginID: TGUID): UInt64;
    /// <summary>Thread-safe immutable UI metadata snapshot (commands, hotkeys, settings, permissions).</summary>
    function GetPluginUiMeta(const PluginID: TGUID; out AMeta: TPluginUiMetaSnapshot): Boolean;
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
    /// <summary>Optional host-owned side-effect executor for zero-code data JSON plugins (enforces host permission policy per call).</summary>
    property ActionHost: IPluginActionHost read FActionHost write FActionHost;
    /// <summary>Crash isolation &amp; circuit breaker guarding InvokePlugin calls.</summary>
    property SafeGuard: TPluginSafeGuard read FSafeGuard;

    /// <summary>Thread-safe. Increments per-ID in-flight count only when psActive; protected section must stay short and non-blocking.</summary>
    function AcquirePluginCall(const PluginID: TGUID): Boolean; overload;
    /// <summary>Thread-safe epoch-pinned call gate: succeeds only when psActive and LoadEpoch matches AExpectedEpoch.</summary>
    function AcquirePluginCall(const PluginID: TGUID; AExpectedEpoch: UInt64): Boolean; overload;
    /// <summary>Thread-safe. Decrements per-ID in-flight count and wakes drain waiters when count hits zero.</summary>
    procedure ReleasePluginCall(const PluginID: TGUID);
    property InFlightCount: Integer read GetInFlightCount;
    property UnloadTimeoutMS: Cardinal read FUnloadTimeoutMS write FUnloadTimeoutMS;
    
    property OnPluginLoaded: TPluginLoadedEvent read FOnPluginLoaded write FOnPluginLoaded;
    property OnPluginUnloaded: TPluginUnloadedEvent read FOnPluginUnloaded write FOnPluginUnloaded;
    property OnPluginError: TPluginErrorEvent read FOnPluginError write FOnPluginError;
    property OnPluginStateChanged: TPluginStateChangedEvent read FOnPluginStateChanged write FOnPluginStateChanged;
    /// <summary>Fired on owner thread immediately after transitioning to psUnloading and before draining in-flight calls, so UI hosts can cancel sessions and close modeless windows.</summary>
    property OnPluginStopping: TPluginStoppingEvent read FOnPluginStopping write FOnPluginStopping;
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
  DeepBase.PluginManager.Security, DeepBase.PluginManager.Discovery,
  DeepBase.PluginManager.ArtifactLoader;

const
  // FR-001 fix: use canonical DeepBase_VERSION_STRING from DeepBase.Consts.
  DeepBase_VERSION = DeepBase_VERSION_STRING;
  PLUGIN_CATEGORY = 'Plugins';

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
  FNextLoadEpoch := 0;
  FUnloadTimeoutMS := UNLOAD_DEFAULT_TIMEOUT_MS;
  FOwnerThreadId := TThread.CurrentThread.ThreadID;
end;

destructor TDeepBasePluginManager.Destroy;
begin
  UnloadAllPlugins;
  FActionHost := nil;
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
  Result := PlatformLoadBpl(Path);
end;

procedure TDeepBasePluginManager.UnloadBPL(Handle: HMODULE);
begin
  PlatformUnloadBpl(Handle);
end;

function TDeepBasePluginManager.GetRegisterFunc(Handle: HMODULE): TRegisterPluginFunc;
begin
  Result := PlatformGetRegisterPluginFunc(Handle, REGISTER_PLUGIN_FUNC);
end;

procedure TDeepBasePluginManager.RecordDisabledEntry(const AInfo: TPluginInfo;
  const APath: string; AKind: TPluginLoadKind);
var
  LEntry: TLoadedPlugin;
begin
  TMonitor.Enter(FLock);
  try
    if not FPlugins.ContainsKey(AInfo.ID) then
    begin
      LEntry := Default(TLoadedPlugin);
      LEntry.Info := AInfo;
      LEntry.BPLPath := APath;
      LEntry.LoadKind := AKind;
      LEntry.State := psUnloaded;
      LEntry.Enabled := False;
      LEntry.DefaultEnabled := True;
      LEntry.LoadOrder := -1;
      FPlugins.Add(AInfo.ID, LEntry);
    end;
  finally
    TMonitor.Exit(FLock);
  end;
end;

function TDeepBasePluginManager.IsEntryActiveOrBusy(const AID: TGUID): Boolean;
var
  LEntry: TLoadedPlugin;
begin
  TMonitor.Enter(FLock);
  try
    Result := FPlugins.TryGetValue(AID, LEntry) and
      (((LEntry.Plugin <> nil) and (LEntry.State = psActive)) or
       (LEntry.State in [psLoading, psUnloading]));
  finally
    TMonitor.Exit(FLock);
  end;
end;

procedure TDeepBasePluginManager.SetEntryErrorState(const AID: TGUID; const AErrMsg: string);
var
  LEntry: TLoadedPlugin;
begin
  TMonitor.Enter(FLock);
  try
    if FPlugins.TryGetValue(AID, LEntry) then
    begin
      LEntry.State := psError;
      LEntry.LastError := AErrMsg;
      FPlugins.AddOrSetValue(AID, LEntry);
    end;
  finally
    TMonitor.Exit(FLock);
  end;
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

procedure TDeepBasePluginManager.FirePluginStopping(const PluginID: TGUID;
  ALoadEpoch: UInt64);
begin
  if Assigned(FOnPluginStopping) then
    FOnPluginStopping(Self, PluginID, ALoadEpoch);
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

function TDeepBasePluginManager.AcquirePluginCall(const PluginID: TGUID;
  AExpectedEpoch: UInt64): Boolean;
var
  Entry: TLoadedPlugin;
  N: Integer;
begin
  TMonitor.Enter(FLock);
  try
    if not FPlugins.TryGetValue(PluginID, Entry) then
      Exit(False);
    if (Entry.State <> psActive) or (Entry.Plugin = nil) or
       (Entry.LoadEpoch <> AExpectedEpoch) then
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
begin
  Result := BuildScopedPluginContext(FContext, APluginID,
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
      Inc(FNextLoadEpoch);
      Entry.LoadEpoch := FNextLoadEpoch;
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
      Inc(FNextLoadEpoch);
      Entry.LoadEpoch := FNextLoadEpoch;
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
  LoadEpoch: UInt64;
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
    LoadEpoch := Entry.LoadEpoch;
    Entry.State := psUnloading;
    FPlugins.AddOrSetValue(PluginID, Entry);
    PluginIntf := Entry.Plugin;
    PackageHandle := Entry.PackageHandle;
    LoadKind := Entry.LoadKind;
    PluginName := Entry.Info.Name;
  finally
    TMonitor.Exit(FLock);
  end;

  // Stage 1.5: outside lock on owner thread — notify UI hosts to cancel active
  // sessions and close modeless windows before waiting for in-flight drain.
  FirePluginStopping(PluginID, LoadEpoch);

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
  LErrorMsg: string;
  LEnv: TArtifactLoadEnv;
begin
  EnsureOwnerThread;
  PopulateArtifactLoadEnv(@LEnv);
  Result := LoadExternalBplArtifact(LEnv, BPLPath, LErrorMsg);
end;

function TDeepBasePluginManager.UnloadPlugin(const PluginID: TGUID): Boolean;
begin
  EnsureOwnerThread;
  Result := DeactivatePlugin(PluginID, True);
end;

procedure TDeepBasePluginManager.PopulateArtifactLoadEnv(AEnvPtr: Pointer);
var
  LEnvPtr: ^TArtifactLoadEnv;
begin
  LEnvPtr := AEnvPtr;
  LEnvPtr^.PluginsDir := FPluginsDir;
  LEnvPtr^.DeepBaseVersion := DeepBase_VERSION;
  LEnvPtr^.TrustVerifier := FDllTrustVerifier;
  LEnvPtr^.ActionHost := FActionHost;
  LEnvPtr^.OnError := procedure(const AID: TGUID; const AName, AMsg: string; AFatal: Boolean) begin FirePluginError(AID, AName, AMsg, AFatal); end;
  LEnvPtr^.OnGetEnabled := function(const AID: TGUID): Boolean begin Result := GetPluginEnabledSetting(AID); end;
  LEnvPtr^.OnRecordDisabled := procedure(const AInfo: TPluginInfo; const APath: string; AKind: TPluginLoadKind) begin RecordDisabledEntry(AInfo, APath, AKind); end;
  LEnvPtr^.OnCheckAlreadyActive := function(const AID: TGUID): Boolean begin Result := IsEntryActiveOrBusy(AID); end;
  LEnvPtr^.OnCheckVersion := function(const AMinVer: string): Boolean begin Result := CheckVersionCompatibility(AMinVer); end;
  LEnvPtr^.OnCheckDeps := function(const AInfo: TPluginInfo): Boolean begin Result := CheckDependencies(AInfo); end;
  LEnvPtr^.OnSetErrorState := procedure(const AID: TGUID; const AErrMsg: string) begin SetEntryErrorState(AID, AErrMsg); end;
  LEnvPtr^.OnActivate := function(const APlugin: IDeepBasePlugin; const AInfo: TPluginInfo; AKind: TPluginLoadKind; const APath: string; AHandle: HMODULE; const APrior: TPluginState; APersist: Boolean; out AErr: string): Boolean begin Result := ActivatePluginInstance(APlugin, AInfo, AKind, APath, AHandle, APrior, APersist, AErr); end;
  LEnvPtr^.OnLoadBpl := function(const APath: string): HMODULE begin Result := LoadBPL(APath); end;
  LEnvPtr^.OnUnloadBpl := procedure(AHandle: HMODULE) begin UnloadBPL(AHandle); end;
  LEnvPtr^.OnGetBplRegFunc := function(AHandle: HMODULE): TRegisterPluginFunc begin Result := GetRegisterFunc(AHandle); end;
  LEnvPtr^.OnIsValidBplPath := function(const APath: string): Boolean begin Result := IsValidPluginPath(APath); end;
  LEnvPtr^.OnVerifyBplSig := function(const APath: string; out AStatus: Longint): Boolean begin Result := VerifyPluginSignature(APath, AStatus); end;
end;

function TDeepBasePluginManager.ReloadExternalByKind(const PluginID: TGUID;
  AExpectedKind: TPluginLoadKind): Boolean;
var
  LEntry: TLoadedPlugin;
  LMatch, LIsActive, LBusy: Boolean;
begin
  EnsureOwnerThread;
  LMatch := False; LIsActive := False; LBusy := False;
  TMonitor.Enter(FLock);
  try
    if FPlugins.TryGetValue(PluginID, LEntry) then
    begin
      LMatch := (LEntry.LoadKind = AExpectedKind) and (LEntry.BPLPath <> '');
      LBusy := LEntry.State in [psLoading, psUnloading];
      LIsActive := (LEntry.Plugin <> nil) and (LEntry.State = psActive);
    end;
  finally
    TMonitor.Exit(FLock);
  end;
  if (not LMatch) or LBusy then Exit(False);
  if LIsActive and (not DeactivatePlugin(PluginID, False, False)) then Exit(False);
  FSafeGuard.ReEnablePlugin(GUIDToString(PluginID));
  Result := EnablePlugin(PluginID);
end;

function TDeepBasePluginManager.LoadDllPluginInternal(const ADllPath: string;
  const AExpectedID: TGUID; AHasExpectedID: Boolean;
  const APriorState: TPluginState; APersistEnabled: Boolean;
  AHonorDisabledSetting: Boolean; out AErrorMsg: string): Boolean;
var
  LEnv: TArtifactLoadEnv;
begin
  PopulateArtifactLoadEnv(@LEnv);
  Result := LoadExternalDllArtifact(LEnv, ADllPath, AExpectedID, AHasExpectedID,
    APriorState, APersistEnabled, AHonorDisabledSetting, AErrorMsg);
end;

function TDeepBasePluginManager.LoadDllPlugin(const ADllPath: string): Boolean;
var
  LErrorMsg: string;
begin
  EnsureOwnerThread;
  Result := LoadDllPluginInternal(ADllPath, TGUID.Empty, False, psUnloaded, False, True, LErrorMsg);
end;

function TDeepBasePluginManager.ReloadDllPlugin(const PluginID: TGUID): Boolean;
begin
  Result := ReloadExternalByKind(PluginID, plkExternalDll);
end;

procedure TDeepBasePluginManager.DiscoverAndLoadExternalDlls;
var
  LOrderedPaths: TArray<string>;
  LDllPath: string;
begin
  DiscoverAndSortCAbiDlls(FPluginsDir, FDllTrustVerifier,
    procedure(const AID: TGUID; const AName, AMsg: string; AFatal: Boolean)
    begin FirePluginError(AID, AName, AMsg, AFatal); end, LOrderedPaths);
  for LDllPath in LOrderedPaths do LoadDllPlugin(LDllPath);
end;

function TDeepBasePluginManager.LoadDataJsonPluginInternal(const AJsonPath: string;
  const AExpectedID: TGUID; AHasExpectedID: Boolean;
  const APriorState: TPluginState; APersistEnabled: Boolean;
  AHonorDisabledSetting: Boolean; out AErrorMsg: string): Boolean;
var
  LEnv: TArtifactLoadEnv;
begin
  PopulateArtifactLoadEnv(@LEnv);
  Result := LoadDataJsonArtifact(LEnv, AJsonPath, AExpectedID, AHasExpectedID,
    APriorState, APersistEnabled, AHonorDisabledSetting, AErrorMsg);
end;

function TDeepBasePluginManager.LoadDataJsonPlugin(const AJsonPath: string): Boolean;
var
  LErrorMsg: string;
begin
  EnsureOwnerThread;
  Result := LoadDataJsonPluginInternal(AJsonPath, TGUID.Empty, False, psUnloaded, False, True, LErrorMsg);
end;

function TDeepBasePluginManager.ReloadDataJsonPlugin(const PluginID: TGUID): Boolean;
begin
  Result := ReloadExternalByKind(PluginID, plkDataJson);
end;

procedure TDeepBasePluginManager.DiscoverAndLoadDataJsonPlugins;
var
  LOrderedPaths: TArray<string>;
  LPath: string;
begin
  DiscoverAndSortDataJsonPlugins(FPluginsDir, FDllTrustVerifier,
    procedure(const AID: TGUID; const AName, AMsg: string; AFatal: Boolean)
    begin FirePluginError(AID, AName, AMsg, AFatal); end, LOrderedPaths);
  for LPath in LOrderedPaths do LoadDataJsonPlugin(LPath);
end;

function TDeepBasePluginManager.InvokeHostService(const AServiceId: string;
  const ARequest: TBytes; out AResponse: TBytes; out AErrorMsg: string): Boolean;
var
  LIntf: IInterface;
  LCallSvc: IDeepBaseHostCallService;
begin
  Result := False;
  AResponse := nil;
  AErrorMsg := '';
  if AServiceId = '' then
  begin
    AErrorMsg := 'Empty host service ID';
    Exit;
  end;
  TMonitor.Enter(FLock);
  try
    if not TryGetHostServiceLocked(AServiceId, LIntf) then
    begin
      AErrorMsg := 'Host service not registered: ' + AServiceId;
      Exit;
    end;
  finally
    TMonitor.Exit(FLock);
  end;
  if not Supports(LIntf, IDeepBaseHostCallService, LCallSvc) then
  begin
    AErrorMsg := 'Host service does not implement IDeepBaseHostCallService: ' + AServiceId;
    Exit;
  end;
  Result := LCallSvc.HandleHostCall(ARequest, AResponse);
  if (not Result) and (AErrorMsg = '') then
    AErrorMsg := 'Host service returned failure: ' + AServiceId;
end;

function TDeepBasePluginManager.InvokePlugin(const PluginID: TGUID;
  const ARequest: TBytes; out AResponse: TBytes; out AErrorMsg: string): Boolean;
var
  LKey, LName: string;
  LPlugin: IDeepBasePlugin;
  LEntry: TLoadedPlugin;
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
    Result := ExecutePluginInvocation(PluginID, LName, LPlugin, FSafeGuard,
      ARequest, AResponse, AErrorMsg,
      procedure(const AID: TGUID; const AErrName, AMsg: string; AFatal: Boolean)
      begin
        FirePluginError(AID, AErrName, AMsg, AFatal);
      end);
  finally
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

function TDeepBasePluginManager.InvokePluginJsonForEpoch(const PluginID: TGUID;
  AExpectedEpoch: UInt64; const ARequestJson: string; out AResponseJson: string;
  out AErrorMsg: string): Boolean;
var
  LKey, LName: string;
  LReqBytes, LRespBytes: TBytes;
  LPlugin: IDeepBasePlugin;
  LEntry: TLoadedPlugin;
begin
  Result := False;
  AResponseJson := '';
  AErrorMsg := '';
  LKey := GUIDToString(PluginID);

  if FSafeGuard.IsPluginDisabled(LKey) then
  begin
    AErrorMsg := 'Plugin circuit breaker is open (disabled after repeated failures): ' + LKey;
    Exit;
  end;

  if not AcquirePluginCall(PluginID, AExpectedEpoch) then
  begin
    AErrorMsg := 'Plugin is not active, unloading, or LoadEpoch mismatch: ' + LKey;
    Exit;
  end;
  try
    LPlugin := nil;
    LName := LKey;
    TMonitor.Enter(FLock);
    try
      if FPlugins.TryGetValue(PluginID, LEntry) and (LEntry.State = psActive) and
         (LEntry.LoadEpoch = AExpectedEpoch) then
      begin
        LPlugin := LEntry.Plugin;
        LName := LEntry.Info.Name;
      end;
    finally
      TMonitor.Exit(FLock);
    end;
    if LPlugin = nil then
    begin
      AErrorMsg := 'Plugin is no longer active at expected epoch: ' + LName;
      Exit;
    end;
    LReqBytes := TEncoding.UTF8.GetBytes(ARequestJson);
    Result := ExecutePluginInvocation(PluginID, LName, LPlugin, FSafeGuard,
      LReqBytes, LRespBytes, AErrorMsg,
      procedure(const AID: TGUID; const AErrName, AMsg: string; AFatal: Boolean)
      begin
        FirePluginError(AID, AErrName, AMsg, AFatal);
      end);
    if Result and (Length(LRespBytes) > 0) then
      AResponseJson := TEncoding.UTF8.GetString(LRespBytes);
  finally
    LPlugin := nil;
    ReleasePluginCall(PluginID);
  end;
end;

function TDeepBasePluginManager.GetPluginLoadEpoch(const PluginID: TGUID): UInt64;
var
  LEntry: TLoadedPlugin;
begin
  Result := 0;
  TMonitor.Enter(FLock);
  try
    if FPlugins.TryGetValue(PluginID, LEntry) and (LEntry.State = psActive) then
      Result := LEntry.LoadEpoch;
  finally
    TMonitor.Exit(FLock);
  end;
end;

function TDeepBasePluginManager.GetPluginUiMeta(const PluginID: TGUID;
  out AMeta: TPluginUiMetaSnapshot): Boolean;
var
  LEntry: TLoadedPlugin;
  LPlugin: IDeepBasePlugin;
  LKind: TPluginLoadKind;
  LInfo: TPluginInfo;
begin
  AMeta := Default(TPluginUiMetaSnapshot);
  LPlugin := nil;
  TMonitor.Enter(FLock);
  try
    if not FPlugins.TryGetValue(PluginID, LEntry) then
      Exit(False);
    LPlugin := LEntry.Plugin;
    LKind := LEntry.LoadKind;
    LInfo := LEntry.Info;
  finally
    TMonitor.Exit(FLock);
  end;
  Result := BuildPluginUiMetaSnapshot(LPlugin, LInfo, LKind, AMeta);
  LPlugin := nil;
end;

procedure TDeepBasePluginManager.SetPluginsDirectory(const ANewDir: string);
begin
  EnsureOwnerThread;
  FPluginsDir := ANewDir;
end;

function TDeepBasePluginManager.HotSwapDataPluginsFromDirectory(
  const ANewDir: string; const AOnPluginRemoved: TProc<TGUID>): Boolean;
var
  LDeferred: Boolean;
begin
  Result := HotSwapDataPluginsTransactional(ANewDir, nil, AOnPluginRemoved, LDeferred);
  if (not Result) and LDeferred then
    FirePluginError(TGUID.Empty, 'HotSwapDataPlugins',
      'Deferred hot-swap: active plkDataJson in-flight call(s)', False);
end;

function TDeepBasePluginManager.HotSwapDataPluginsTransactional(
  const ANewDir: string; const ADurableCommit: TFunc<Boolean>;
  const AOnPluginRemoved: TProc<TGUID>; out ADeferredBusy: Boolean): Boolean;
var
  LOldDir: string;
  LOldEntries, LNewEntries: TArray<TLoadedPlugin>;
  LOldExtPaths: TArray<TPair<TGUID, string>>;
  LOldOrder, LRemovedIds: TArray<TGUID>;
  LPair: TPair<TGUID, TLoadedPlugin>;
  LEntry: TLoadedPlugin;
  LBusyCnt, I: Integer;
  LCommitted: Boolean;
begin
  EnsureOwnerThread;
  Result := False;
  ADeferredBusy := False;
  if not TDirectory.Exists(ANewDir) then Exit;

  SetLength(LOldEntries, 0); SetLength(LNewEntries, 0);
  SetLength(LOldExtPaths, 0); SetLength(LRemovedIds, 0);
  TMonitor.Enter(FLock);
  try
    for LPair in FPlugins do
      if (LPair.Value.LoadKind = plkDataJson) and FInFlight.TryGetValue(LPair.Key, LBusyCnt) and (LBusyCnt > 0) then
      begin ADeferredBusy := True; Exit(False); end;
    LOldDir := FPluginsDir;
    LOldOrder := FLoadOrder.ToArray;
    for LPair in FPlugins do
      if LPair.Value.LoadKind = plkDataJson then
        LOldEntries := LOldEntries + [LPair.Value]
      else if (LPair.Value.LoadKind in [plkExternalDll, plkExternalBpl]) and (LPair.Value.BPLPath <> '') then
        LOldExtPaths := LOldExtPaths + [TPair<TGUID, string>.Create(LPair.Key, LPair.Value.BPLPath)];
    for I := 0 to High(LOldEntries) do
    begin
      FPlugins.Remove(LOldEntries[I].Info.ID);
      FLoadOrder.Remove(LOldEntries[I].Info.ID);
    end;
    FPluginsDir := ANewDir;
    for I := 0 to High(LOldExtPaths) do
      if FPlugins.TryGetValue(LOldExtPaths[I].Key, LEntry) then
      begin
        LEntry.BPLPath := TPath.Combine(ANewDir, ExtractFileName(LOldExtPaths[I].Value));
        FPlugins.AddOrSetValue(LOldExtPaths[I].Key, LEntry);
      end;
  finally
    TMonitor.Exit(FLock);
  end;

  DiscoverAndLoadDataJsonPlugins;
  LCommitted := (not Assigned(ADurableCommit)) or ADurableCommit();
  TMonitor.Enter(FLock);
  try
    if LCommitted then
    begin
      for I := 0 to High(LOldEntries) do
        if not FPlugins.ContainsKey(LOldEntries[I].Info.ID) then
        begin
          FInFlight.Remove(LOldEntries[I].Info.ID);
          LRemovedIds := LRemovedIds + [LOldEntries[I].Info.ID];
        end;
    end
    else
    begin
      for LPair in FPlugins.ToArray do
        if LPair.Value.LoadKind = plkDataJson then
        begin
          LNewEntries := LNewEntries + [LPair.Value];
          FPlugins.Remove(LPair.Key);
          FInFlight.Remove(LPair.Key);
        end;
      FLoadOrder.Clear;
      for I := 0 to High(LOldOrder) do FLoadOrder.Add(LOldOrder[I]);
      for I := 0 to High(LOldEntries) do FPlugins.AddOrSetValue(LOldEntries[I].Info.ID, LOldEntries[I]);
      FPluginsDir := LOldDir;
      for I := 0 to High(LOldExtPaths) do
        if FPlugins.TryGetValue(LOldExtPaths[I].Key, LEntry) then
        begin
          LEntry.BPLPath := LOldExtPaths[I].Value;
          FPlugins.AddOrSetValue(LOldExtPaths[I].Key, LEntry);
        end;
    end;
  finally
    TMonitor.Exit(FLock);
  end;

  if LCommitted then
  begin
    for I := 0 to High(LOldEntries) do
      if LOldEntries[I].Plugin <> nil then
      begin
        try
          var LEv: IDeepBasePluginEvents;
          if Supports(LOldEntries[I].Plugin, IDeepBasePluginEvents, LEv) then
            LEv.OnConfigChanged('plugin.stopping', 'active', 'swapped');
        except end;
        try LOldEntries[I].Plugin.Finalize; except end;
      end;
    for I := 0 to High(LRemovedIds) do
    begin
      FSafeGuard.ReEnablePlugin(GUIDToString(LRemovedIds[I]));
      FirePluginUnloaded(LRemovedIds[I]);
      if Assigned(AOnPluginRemoved) then AOnPluginRemoved(LRemovedIds[I]);
    end;
    Result := True;
  end
  else
    for I := 0 to High(LNewEntries) do
      if LNewEntries[I].Plugin <> nil then try LNewEntries[I].Plugin.Finalize; except end;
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
  DiscoverAndLoadDataJsonPlugins;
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
      Desc.LoadEpoch := LoadedRec.LoadEpoch;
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
  Info: TPluginInfo;
  ErrMsg: string;
  Dup: Boolean;
begin
  EnsureOwnerThread;
  Result := False;
  TMonitor.Enter(FLock);
  try
    Dup := FPlugins.ContainsKey(APluginID);
  finally
    TMonitor.Exit(FLock);
  end;
  if Dup then
  begin
    FirePluginError(APluginID, 'RegisterBuiltinPluginFactory', 'Duplicate plugin ID', False);
    Exit;
  end;
  if not ProbeBuiltinFactoryInfo(APluginID, AFactory, Info, ErrMsg) then
  begin
    FirePluginError(APluginID, 'RegisterBuiltinPluginFactory', ErrMsg, False);
    Exit;
  end;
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
    if FPlugins.ContainsKey(APluginID) then Dup := True
    else begin FPlugins.Add(APluginID, Entry); FBuiltinOrder.Add(APluginID); Result := True; end;
  finally
    TMonitor.Exit(FLock);
  end;
  if Dup then
    FirePluginError(APluginID, 'RegisterBuiltinPluginFactory', 'Duplicate plugin ID', False);
end;

function TDeepBasePluginManager.EnablePlugin(const PluginID: TGUID): Boolean;
var
  Entry: TLoadedPlugin;
  Factory: TFunc<IDeepBasePlugin>;
  ErrorMsg, Name, DllPath: string;
  Info: TPluginInfo;
  LoadKind: TPluginLoadKind;
  Unknown, AlreadyActive, Busy, UnsupportedKind: Boolean;
  PriorState: TPluginState;
  LEnv: TArtifactLoadEnv;
begin
  EnsureOwnerThread;
  Factory := nil; Name := ''; DllPath := ''; LoadKind := plkBuiltin;
  Unknown := False; AlreadyActive := False; Busy := False; UnsupportedKind := False;
  PriorState := psUnloaded;
  TMonitor.Enter(FLock);
  try
    if not FPlugins.TryGetValue(PluginID, Entry) then Unknown := True
    else if (Entry.Plugin <> nil) and (Entry.State = psActive) then AlreadyActive := True
    else if Entry.State in [psLoading, psUnloading] then Busy := True
    else if ((Entry.LoadKind = plkBuiltin) and Assigned(Entry.Factory)) or
            ((Entry.LoadKind in [plkExternalDll, plkDataJson]) and (Entry.BPLPath <> '')) then
    begin
      PriorState := Entry.State;
      Entry.State := psLoading;
      FPlugins.AddOrSetValue(PluginID, Entry);
      Factory := Entry.Factory;
      DllPath := Entry.BPLPath;
      Info := Entry.Info;
      Name := Entry.Info.Name;
      LoadKind := Entry.LoadKind;
    end
    else UnsupportedKind := True;
  finally
    TMonitor.Exit(FLock);
  end;
  if Unknown then begin SetPluginEnabledSetting(PluginID, True); Exit(True); end;
  if AlreadyActive then Exit(True);
  if Busy or UnsupportedKind then Exit(False);
  if LoadKind in [plkExternalDll, plkDataJson] then
  begin
    if LoadKind = plkExternalDll then
      Result := LoadDllPluginInternal(DllPath, PluginID, True, PriorState, True, False, ErrorMsg)
    else
      Result := LoadDataJsonPluginInternal(DllPath, PluginID, True, PriorState, True, False, ErrorMsg);
    if not Result then SetEntryErrorState(PluginID, ErrorMsg);
    Exit;
  end;
  PopulateArtifactLoadEnv(@LEnv);
  Result := ActivateBuiltinFactoryArtifact(LEnv, PluginID, Name, Info, Factory, PriorState, ErrorMsg);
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

procedure TDeepBasePluginManager.DispatchPluginEvent(const AEventName: string;
  const ACallback: TProc<IDeepBasePluginEvents>);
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
          ACallback(EventHandler);
        except
          on E: Exception do
            FirePluginError(Item.Info.ID, Item.Info.Name,
              AEventName + ' error: ' + E.Message, False);
        end;
      end;
    finally
      ReleasePluginCall(Item.Info.ID);
    end;
  end;
end;

procedure TDeepBasePluginManager.NotifyLanguageChanged(const NewLanguage: string);
begin
  DispatchPluginEvent('OnLanguageChanged',
    procedure(EventHandler: IDeepBasePluginEvents)
    begin
      EventHandler.OnLanguageChanged(NewLanguage);
    end);
end;

procedure TDeepBasePluginManager.NotifyThemeChanged(const NewTheme: string);
begin
  DispatchPluginEvent('OnThemeChanged',
    procedure(EventHandler: IDeepBasePluginEvents)
    begin
      EventHandler.OnThemeChanged(NewTheme);
    end);
end;

procedure TDeepBasePluginManager.NotifyConfigChanged(const Key, OldValue, NewValue: string);
begin
  DispatchPluginEvent('OnConfigChanged',
    procedure(EventHandler: IDeepBasePluginEvents)
    begin
      EventHandler.OnConfigChanged(Key, OldValue, NewValue);
    end);
end;

function TDeepBasePluginManager.IsValidPluginPathWithExt(const Path,
  ExpectedExt: string): Boolean;
begin
  Result := IsValidPluginPathWithinDir(Path, FPluginsDir, ExpectedExt);
end;

function TDeepBasePluginManager.IsValidPluginPath(const Path: string): Boolean;
begin
  Result := IsValidPluginPathWithExt(Path, '.bpl');
end;

function TDeepBasePluginManager.VerifyPluginSignature(const Path: string;
  out ATrustStatus: Longint): Boolean;
begin
  Result := VerifyPluginSignatureAgainstWintrust(Path, ATrustStatus);
end;

end.
