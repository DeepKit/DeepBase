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
  /// Internal record to track a loaded plugin
  /// </summary>
  TLoadedPlugin = record
    Plugin: IDeepBasePlugin;
    Info: TPluginInfo;
    BPLPath: string;
    PackageHandle: HMODULE;
    LoadOrder: Integer;
    State: TPluginState;
    LastError: string;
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
    { Per-PluginID in-flight call counts (A8 / WO-014 P0). }
    FInFlight: TDictionary<TGUID, Integer>;
    FUnloadTimeoutMS: Cardinal;
    FOwnerThreadId: TThreadID;
    FDrainEvent: TEvent;
    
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
    function VerifyPluginSignature(const Path: string; out ATrustStatus: Longint): Boolean;
    function GetPluginEnabledSetting(const PluginID: TGUID): Boolean;
    procedure SetPluginEnabledSetting(const PluginID: TGUID; Enabled: Boolean);
    function SnapshotLoadedPlugins: TArray<TLoadedPluginData>;
    function WaitForInFlightDrain(const PluginID: TGUID): Boolean;
    function GetInFlightCount: Integer;
    function GetInFlightFor(const PluginID: TGUID): Integer;
    function ActivatePluginInstance(const APlugin: IDeepBasePlugin;
      const AInfo: TPluginInfo; const ASourcePath: string;
      APackageHandle: HMODULE; out AErrorMsg: string): Boolean;
    function DeactivatePlugin(const PluginID: TGUID): Boolean;
    procedure EnsureOwnerThread;
    
  public
    constructor Create(const APluginsDir: string; AContext: IDeepBasePluginContext);
    destructor Destroy; override;
    
    /// <summary>Synchronous, owner-thread only (VCL/FMX = main thread; raises EInvalidOperation on other threads). Loads a signed external BPL. Plugin Initialize must not long-block.</summary>
    function LoadPlugin(const BPLPath: string): Boolean;
    /// <summary>Synchronous, owner-thread only (raises EInvalidOperation on other threads). Unloads by ID. Plugin Finalize must not long-block.</summary>
    function UnloadPlugin(const PluginID: TGUID): Boolean;
    /// <summary>Synchronous, owner-thread only (raises EInvalidOperation on other threads). Loads all BPLs in PluginsDir.</summary>
    procedure LoadAllPlugins;
    /// <summary>Synchronous, owner-thread only (raises EInvalidOperation on other threads). Unloads all plugins in reverse load order.</summary>
    procedure UnloadAllPlugins;
    /// <summary>Thread-safe read-only query. Hosts must not hold returned reference across calls.</summary>
    function GetPlugin(const PluginID: TGUID): IDeepBasePlugin;
    /// <summary>Thread-safe read-only query of currently active plugins.</summary>
    function GetLoadedPlugins: TArray<TPluginInfo>;
    /// <summary>Thread-safe read-only query; True only when psActive.</summary>
    function IsPluginLoaded(const PluginID: TGUID): Boolean;
    /// <summary>Thread-safe read-only count of active plugins.</summary>
    function PluginCount: Integer;
    procedure SetPluginEnabled(const PluginID: TGUID; Enabled: Boolean);
    function IsPluginEnabled(const PluginID: TGUID): Boolean;
    procedure NotifyLanguageChanged(const NewLanguage: string);
    procedure NotifyThemeChanged(const NewTheme: string);
    procedure NotifyConfigChanged(const Key, OldValue, NewValue: string);
    
    property PluginsDir: string read FPluginsDir;
    property OwnerThreadId: TThreadID read FOwnerThreadId;

    /// <summary>Thread-safe. Increments per-ID in-flight count only when psActive; protected section must stay short and non-blocking.</summary>
    function AcquirePluginCall(const PluginID: TGUID): Boolean;
    /// <summary>Thread-safe. Decrements per-ID in-flight count and wakes drain waiters when count hits zero.</summary>
    procedure ReleasePluginCall(const PluginID: TGUID);
    property InFlightCount: Integer read GetInFlightCount;
    property UnloadTimeoutMS: Cardinal read FUnloadTimeoutMS write FUnloadTimeoutMS;
    
    property OnPluginLoaded: TPluginLoadedEvent read FOnPluginLoaded write FOnPluginLoaded;
    property OnPluginUnloaded: TPluginUnloadedEvent read FOnPluginUnloaded write FOnPluginUnloaded;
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
  if not Assigned(FGetConfigFunc) then
    Exit(Default);

  Result := FGetConfigFunc(Key, Default);
  if (Result = Default) and (Key <> '') and (not Key.Contains('.')) then
  begin
    NormalizedKey := NormalizePluginConfigKey(Key);
    Result := FGetConfigFunc(NormalizedKey, Default);
  end;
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
  FInFlight := TDictionary<TGUID, Integer>.Create;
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
  FreeAndNil(FDrainEvent);
  FreeAndNil(FInFlight);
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

function TDeepBasePluginManager.GetPluginEnabledSetting(const PluginID: TGUID): Boolean;
var
  Key, Value: string;
begin
  Key := PLUGIN_CONFIG_PREFIX + GUIDToShortString(PluginID) + '.Enabled';
  if Assigned(FContext) then
    Value := FContext.GetConfig(Key, '1')
  else
    Value := '1';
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
  const AInfo: TPluginInfo; const ASourcePath: string;
  APackageHandle: HMODULE; out AErrorMsg: string): Boolean;
var
  ContextAware: IDeepBasePluginContextAware;
  Entry: TLoadedPlugin;
  InfoCopy: TPluginInfo;
  InitOk: Boolean;
begin
  Result := False;
  AErrorMsg := '';
  InfoCopy := AInfo;

  if Supports(APlugin, IDeepBasePluginContextAware, ContextAware) then
    ContextAware.SetContext(FContext);
  ContextAware := nil;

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
    if FPlugins.TryGetValue(InfoCopy.ID, Entry) and
      (Entry.Plugin <> nil) and (Entry.State = psActive) then
    begin
      AErrorMsg := 'Plugin already loaded: ' + InfoCopy.Name;
      Exit;
    end;
    Entry := Default(TLoadedPlugin);
    Entry.Plugin := APlugin;
    Entry.Info := InfoCopy;
    Entry.BPLPath := ASourcePath;
    Entry.PackageHandle := APackageHandle;
    Entry.State := psActive;
    Entry.LastError := '';
    Entry.LoadOrder := FNextLoadOrder;
    Inc(FNextLoadOrder);
    FPlugins.AddOrSetValue(InfoCopy.ID, Entry);
    if FLoadOrder.IndexOf(InfoCopy.ID) < 0 then
      FLoadOrder.Add(InfoCopy.ID);
    Result := True;
  finally
    TMonitor.Exit(FLock);
  end;

  if Result then
    FirePluginLoaded(InfoCopy);
end;

function TDeepBasePluginManager.DeactivatePlugin(const PluginID: TGUID): Boolean;
var
  Entry, Other: TLoadedPlugin;
  DepID: TGUID;
  DependentNames: string;
  PluginIntf: IDeepBasePlugin;
  PackageHandle: HMODULE;
  PluginName: string;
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
      Exit(True);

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

    Entry.State := psUnloading;
    FPlugins.AddOrSetValue(PluginID, Entry);
    PluginIntf := Entry.Plugin;
    PackageHandle := Entry.PackageHandle;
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

  // Stage 4: under lock remove entry; clear refs; UnloadBPL; event
  TMonitor.Enter(FLock);
  try
    FPlugins.Remove(PluginID);
    FLoadOrder.Remove(PluginID);
    FInFlight.Remove(PluginID);
  finally
    TMonitor.Exit(FLock);
  end;

  PluginIntf := nil;
  Entry := Default(TLoadedPlugin);

  if PackageHandle <> 0 then
    UnloadBPL(PackageHandle);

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
      ErrorMsg := 'Plugin is disabled: ' + Info.Name;
      Exit;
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

    if not ActivatePluginInstance(Plugin, Info, BPLPath, Handle, ErrorMsg) then
      Exit;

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
  Result := DeactivatePlugin(PluginID);
end;

procedure TDeepBasePluginManager.LoadAllPlugins;
var
  Files: TArray<string>;
  BPLPath: string;
begin
  EnsureOwnerThread;
  if not TDirectory.Exists(FPluginsDir) then
  begin
    TDirectory.CreateDirectory(FPluginsDir);
    Exit;
  end;

  Files := TDirectory.GetFiles(FPluginsDir, '*.bpl');
  for BPLPath in Files do
    LoadPlugin(BPLPath);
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
      DeactivatePlugin(Ids[I]);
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

function TDeepBasePluginManager.IsValidPluginPath(const Path: string): Boolean;
var
  CanonicalPath, PluginsCanonical: string;
begin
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
