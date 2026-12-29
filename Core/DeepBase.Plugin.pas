{ ============================================================================
  DeepBase.Plugin - Plugin Interfaces and Types
  
  Version: 0.3
  Description: Defines the plugin interface contract and supporting types
               for the DeepBase plugin system.
  
  Plugin developers should implement IDeepBasePlugin interface and export
  a RegisterPlugin function that returns the plugin instance.
  ============================================================================ }

unit DeepBase.Plugin;

interface

uses
  System.SysUtils,
  System.Classes;

type
  /// <summary>
  /// Plugin state enumeration
  /// </summary>
  TPluginState = (
    psUnloaded,    // Not loaded
    psLoading,     // Currently loading
    psLoaded,      // Loaded but not yet initialized
    psActive,      // Initialized and active
    psError,       // Failed to load or initialize
    psUnloading    // Currently unloading
  );
  
  /// <summary>
  /// Plugin capability flags
  /// </summary>
  TPluginCapability = (
    pcMenuItems,      // Plugin provides menu items
    pcToolbarItems,   // Plugin provides toolbar items
    pcSettingsPage,   // Plugin provides settings UI
    pcBackgroundTask, // Plugin runs background tasks
    pcEventHandler    // Plugin handles framework events
  );
  TPluginCapabilities = set of TPluginCapability;
  
  /// <summary>
  /// Plugin information record
  /// </summary>
  TPluginInfo = record
    /// <summary>Unique plugin identifier</summary>
    ID: TGUID;
    /// <summary>Display name</summary>
    Name: string;
    /// <summary>Version string (e.g., "1.0.0")</summary>
    Version: string;
    /// <summary>Author name</summary>
    Author: string;
    /// <summary>Description</summary>
    Description: string;
    /// <summary>Website or support URL</summary>
    URL: string;
    /// <summary>Plugin capabilities</summary>
    Capabilities: TPluginCapabilities;
    /// <summary>Minimum required DeepBase version</summary>
    MinDeepBaseVersion: string;
    /// <summary>GUIDs of required plugins</summary>
    Dependencies: TArray<TGUID>;
  end;
  
  /// <summary>
  /// Menu item provided by plugin
  /// </summary>
  TPluginMenuItem = record
    /// <summary>Unique identifier for this menu item</summary>
    ID: string;
    /// <summary>Display caption (can include & for accelerator)</summary>
    Caption: string;
    /// <summary>Parent menu path (e.g., "Tools" or "Tools/Options")</summary>
    ParentPath: string;
    /// <summary>Position hint (lower = higher in menu)</summary>
    Position: Integer;
    /// <summary>Keyboard shortcut (e.g., "Ctrl+Shift+P")</summary>
    Shortcut: string;
    /// <summary>Icon resource name (optional)</summary>
    IconName: string;
    /// <summary>Whether item is enabled</summary>
    Enabled: Boolean;
    /// <summary>Whether item is visible</summary>
    Visible: Boolean;
  end;
  
  /// <summary>
  /// Toolbar item provided by plugin
  /// </summary>
  TPluginToolbarItem = record
    /// <summary>Unique identifier</summary>
    ID: string;
    /// <summary>Tooltip text</summary>
    Hint: string;
    /// <summary>Target toolbar name (e.g., "Main", "Edit")</summary>
    ToolbarName: string;
    /// <summary>Position in toolbar</summary>
    Position: Integer;
    /// <summary>Icon resource name</summary>
    IconName: string;
    /// <summary>Whether item is enabled</summary>
    Enabled: Boolean;
  end;
  
  /// <summary>
  /// Plugin error event arguments
  /// </summary>
  TPluginErrorEventArgs = record
    PluginID: TGUID;
    PluginName: string;
    ErrorMessage: string;
    IsFatal: Boolean;
  end;
  
  /// <summary>
  /// Plugin event handler types
  /// </summary>
  TPluginLoadedEvent = procedure(Sender: TObject; const Info: TPluginInfo) of object;
  TPluginUnloadedEvent = procedure(Sender: TObject; const PluginID: TGUID) of object;
  TPluginErrorEvent = procedure(Sender: TObject; const Args: TPluginErrorEventArgs) of object;
  TPluginMenuClickEvent = procedure(Sender: TObject; const MenuItemID: string) of object;
  TPluginToolbarClickEvent = procedure(Sender: TObject; const ToolbarItemID: string) of object;
  TPluginStateChangedEvent = procedure(Sender: TObject; const PluginID: TGUID;
    OldState, NewState: TPluginState) of object;
  TPluginStoppingEvent = procedure(Sender: TObject; const PluginID: TGUID;
    LoadEpoch: UInt64) of object;

  /// <summary>How a plugin enters the process (external BPL, statically linked builtin, external pure C-ABI DLL, or signed zero-code data JSON).</summary>
  TPluginLoadKind = (plkExternalBpl, plkBuiltin, plkExternalDll, plkDataJson);

  /// <summary>Full descriptor for UI / host inventory (does not alter TPluginInfo layout).</summary>
  TPluginDescriptor = record
    Info: TPluginInfo;
    LoadKind: TPluginLoadKind;
    State: TPluginState;
    Enabled: Boolean;
    DefaultEnabled: Boolean;
    SourcePath: string;   // BPL/DLL/DataJson path; empty for builtin
    LastError: string;
    LoadEpoch: UInt64;    // Monotonic activation epoch (0 when never activated)
  end;
  
  /// <summary>
  /// Base plugin interface - all plugins must implement this.
  /// Thread contract (WO-014): Initialize/Finalize run on the PluginManager
  /// creating thread. Finalize must not block waiting on worker exit — signal
  /// stop and drop own refs only. Hosts must not keep IDeepBasePlugin refs
  /// across calls; AcquirePluginCall sections must stay short and non-blocking.
  /// </summary>
  IDeepBasePlugin = interface
    ['{D1E2F3A4-B5C6-4D7E-8F9A-0B1C2D3E4F5A}']
    
    /// <summary>Get plugin metadata</summary>
    function GetPluginInfo: TPluginInfo;
    
    /// <summary>
    /// Initialize the plugin. Called after loading on the manager owner thread.
    /// Return True if successful, False otherwise.
    /// </summary>
    function Initialize: Boolean;
    
    /// <summary>
    /// Finalize the plugin. Called before unloading on the manager owner thread.
    /// Must not block waiting for worker threads; signal stop and release refs only.
    /// Return True if safe to unload, False to cancel unload.
    /// </summary>
    function Finalize: Boolean;
    
    /// <summary>Get current plugin state</summary>
    function GetState: TPluginState;
    
    /// <summary>Get last error message (if State = psError)</summary>
    function GetLastError: string;
  end;
  
  /// <summary>
  /// Optional interface for plugins that provide UI elements
  /// </summary>
  IDeepBasePluginUI = interface
    ['{E2F3A4B5-C6D7-4E8F-9A0B-1C2D3E4F5A6B}']
    
    /// <summary>Get menu items to add to host application</summary>
    function GetMenuItems: TArray<TPluginMenuItem>;
    
    /// <summary>Get toolbar items to add to host application</summary>
    function GetToolbarItems: TArray<TPluginToolbarItem>;
    
    /// <summary>Get settings page component (nil if not supported)</summary>
    function GetSettingsPage(AOwner: TComponent): TComponent;
    
    /// <summary>Called when a menu item is clicked</summary>
    procedure OnMenuClick(const MenuItemID: string);
    
    /// <summary>Called when a toolbar item is clicked</summary>
    procedure OnToolbarClick(const ToolbarItemID: string);
  end;
  
  /// <summary>
  /// Optional interface for plugins that handle framework events
  /// </summary>
  IDeepBasePluginEvents = interface
    ['{F3A4B5C6-D7E8-4F9A-0B1C-2D3E4F5A6B7C}']
    
    /// <summary>Called when language changes</summary>
    procedure OnLanguageChanged(const NewLanguage: string);
    
    /// <summary>Called when theme changes</summary>
    procedure OnThemeChanged(const NewTheme: string);
    
    /// <summary>Called when a config value changes</summary>
    procedure OnConfigChanged(const Key, OldValue, NewValue: string);
  end;
  
  /// <summary>
  /// Plugin context passed to plugins during initialization
  /// Provides access to framework services
  /// </summary>
  IDeepBasePluginContext = interface
    ['{A4B5C6D7-E8F9-4A0B-1C2D-3E4F5A6B7C8D}']
    
    /// <summary>Get configuration value</summary>
    function GetConfig(const Key: string; const Default: string = ''): string;
    
    /// <summary>Set configuration value (restricted to plugin-specific keys)</summary>
    procedure SetConfig(const Key, Value: string);
    
    /// <summary>Translate text using current language</summary>
    function Translate(const Text: string): string;
    
    /// <summary>Log a message</summary>
    procedure Log(const Message: string; Level: Integer = 1); // 1=Info
    
    /// <summary>Get application root path</summary>
    function GetRootPath: string;
    
    /// <summary>Get plugin data directory (created if not exists)</summary>
    function GetPluginDataPath(const PluginID: TGUID): string;
  end;

  /// <summary>
  /// Optional: receive host context before Initialize.
  /// New GUID — negotiated via Supports; does not alter IDeepBasePlugin.
  /// Called on the PluginManager owner thread immediately before Initialize.
  /// </summary>
  IDeepBasePluginContextAware = interface
    ['{B5C6D7E8-F9A0-4B1C-2D3E-4F5A6B7C8D9E}']
    procedure SetContext(const AContext: IDeepBasePluginContext);
  end;

  /// <summary>
  /// Optional: resolve host services registered on the plugin manager.
  /// New GUID — negotiated via Supports on the context object.
  /// </summary>
  IDeepBasePluginServiceProvider = interface
    ['{C6D7E8F9-A0B1-4C2D-3E4F-5A6B7C8D9E0F}']
    function TryGetService(const AServiceId: string; out AService: IInterface): Boolean;
  end;

  /// <summary>
  /// Optional: byte-stream / JSON business task invocation (implemented by C-ABI DLL adapters or builtins).
  /// New GUID — negotiated via Supports; does not alter IDeepBasePlugin.
  /// </summary>
  IDeepBaseInvokablePlugin = interface
    ['{D7E8F9A0-B1C2-4D3E-4F5A-6B7C8D9E0F1A}']
    function Invoke(const ARequest: TBytes; out AResponse: TBytes): Boolean;
    function GetLastInvokeError: string;
  end;

  /// <summary>
  /// Optional trust verifier injected into TDeepBasePluginManager for external C-ABI DLLs
  /// (e.g. RSA-SHA256 signed manifest + SHA-256 hash check).
  /// </summary>
  IDeepBaseDllTrustVerifier = interface
    ['{E8F9A0B1-C2D3-4E4F-5A6B-7C8D9E0F1A2B}']
    function VerifyDllTrust(const ADllPath: string; out AReason: string): Boolean;
  end;

  /// <summary>
  /// Optional single-read artifact trust verifier for signed data plugins (*.plugin.json)
  /// and manifest-governed files. Reads bytes once from a read-pinned handle, verifies
  /// RSA-SHA256 manifest + SHA-256 on that exact memory buffer, and returns those bytes
  /// to eliminate TOCTOU swaps without changing IDeepBaseDllTrustVerifier.
  /// </summary>
  IDeepBaseArtifactBytesVerifier = interface
    ['{8D47C2A1-6E39-4B58-9C41-2F7A8E50D3B6}']
    function VerifyArtifactBytes(const APath: string; AMaxBytes: Integer;
      out AVerifiedBytes: TBytes; out AReason: string): Boolean;
  end;

  /// <summary>
  /// Optional provider exposing a plugin's raw UTF-8 metadata JSON (commands, hotkeys,
  /// settings schema, permissions) so hosts can inspect UI capabilities uniformly.
  /// </summary>
  IDeepBasePluginUiMetaProvider = interface
    ['{3A95E1D4-7C28-4F63-8B19-5E2C0D94A7F1}']
    function GetUiMetaJson: string;
  end;

  /// <summary>
  /// Side-effect action request delegated from pure-RTL plugin runtimes (e.g. plkDataJson)
  /// to a host-supplied IPluginActionHost implementation.
  /// </summary>
  TPluginActionRequest = record
    ActionKind: string;         // 'clipboard_set' | 'open_url' | 'call_host_service'
    RequiredPermission: string; // e.g. 'clipboard.write', 'url.open', 'host.service:<id>'
    Target: string;             // URL or service ID
    Payload: string;            // Text / JSON payload
  end;

  TPluginActionResponse = record
    Success: Boolean;
    OutputText: string;
    ErrorMessage: string;
  end;

  /// <summary>
  /// Host-owned side-effect executor for zero-code plugins. Enforces host permission policy
  /// on every invocation so DeepBaseCore stays strictly RTL-only (zero OS/UI/network I/O).
  /// </summary>
  IPluginActionHost = interface
    ['{6F18B4C9-2D57-4E3A-A862-9C4D1E73B5A0}']
    function ExecuteAction(const APluginID: TGUID; const ADeclaredPermissions: TArray<string>;
      const ARequest: TPluginActionRequest; out AResponse: TPluginActionResponse): Boolean;
  end;

  /// <summary>
  /// Optional interface for host services registered via RegisterHostService
  /// so external C-ABI DLLs can call them via dbp_host_api.call_host.
  /// </summary>
  IDeepBaseHostCallService = interface
    ['{F9A0B1C2-D3E4-4F5A-6B7C-8D9E0F1A2B3C}']
    function HandleHostCall(const ARequest: TBytes; out AResponse: TBytes): Boolean;
  end;

  /// <summary>
  /// Optional strict scoped config reader for external C-ABI DLLs:
  /// enforces Plugin.&lt;OwnID&gt;.* scope with no cross-plugin or host-level fallback.
  /// </summary>
  IDeepBaseStrictConfigReader = interface
    ['{A0B1C2D3-E4F5-4A6B-7C8D-9E0F1A2B3C4D}']
    function GetStrictScopedConfig(const Key: string; const Default: string = ''): string;
  end;
  
  /// <summary>
  /// Base class for plugin implementations.
  /// Provides default implementations and helper methods.
  /// </summary>
  TDeepBasePluginBase = class(TInterfacedObject, IDeepBasePlugin, IDeepBasePluginContextAware)
  private
    FState: TPluginState;
    FLastError: string;
    FContext: IDeepBasePluginContext;
  protected
    /// <summary>Plugin context for accessing framework services</summary>
    property Context: IDeepBasePluginContext read FContext;
    
    /// <summary>Set error state with message</summary>
    procedure SetError(const ErrorMsg: string);
    
    /// <summary>Set state</summary>
    procedure SetState(AState: TPluginState);
    
    /// <summary>Override to provide plugin info</summary>
    function DoGetPluginInfo: TPluginInfo; virtual; abstract;
    
    /// <summary>Override to perform initialization</summary>
    function DoInitialize: Boolean; virtual;
    
    /// <summary>Override to perform cleanup</summary>
    function DoFinalize: Boolean; virtual;
  public
    constructor Create;
    
    /// <summary>Set the plugin context (called by PluginManager)</summary>
    procedure SetContext(const AContext: IDeepBasePluginContext);
    
    // IDeepBasePlugin implementation
    function GetPluginInfo: TPluginInfo;
    function Initialize: Boolean;
    function Finalize: Boolean;
    function GetState: TPluginState;
    function GetLastError: string;
    
    property State: TPluginState read FState;
    property LastError: string read FLastError;
  end;

/// <summary>
/// Plugin registration function type.
/// Each plugin BPL must export a function of this type named "RegisterPlugin".
/// </summary>
type
  TRegisterPluginFunc = function: IDeepBasePlugin;

/// <summary>
/// Helper: Create a TPluginInfo record
/// </summary>
function MakePluginInfo(
  const AID: TGUID;
  const AName, AVersion, AAuthor, ADescription: string;
  ACapabilities: TPluginCapabilities = [];
  const AMinDeepBaseVersion: string = '0.3';
  const ADependencies: TArray<TGUID> = nil): TPluginInfo;

/// <summary>
/// Helper: Convert plugin state to string
/// </summary>
function PluginStateToStr(State: TPluginState): string;

/// <summary>
/// Helper: Compare version strings (returns -1, 0, or 1)
/// FR-013: redirects to the canonical implementation in DeepBase.Types.
/// </summary>
function CompareVersions(const V1, V2: string): Integer;

/// <summary>
/// Helper: GUID to string without braces
/// </summary>
function GUIDToShortString(const G: TGUID): string;

implementation

uses
  DeepBase.Types;

{ Helper Functions }

function MakePluginInfo(
  const AID: TGUID;
  const AName, AVersion, AAuthor, ADescription: string;
  ACapabilities: TPluginCapabilities;
  const AMinDeepBaseVersion: string;
  const ADependencies: TArray<TGUID>): TPluginInfo;
begin
  Result.ID := AID;
  Result.Name := AName;
  Result.Version := AVersion;
  Result.Author := AAuthor;
  Result.Description := ADescription;
  Result.URL := '';
  Result.Capabilities := ACapabilities;
  Result.MinDeepBaseVersion := AMinDeepBaseVersion;
  Result.Dependencies := ADependencies;
end;

function PluginStateToStr(State: TPluginState): string;
begin
  case State of
    psUnloaded:  Result := 'Unloaded';
    psLoading:   Result := 'Loading';
    psLoaded:    Result := 'Loaded';
    psActive:    Result := 'Active';
    psError:     Result := 'Error';
    psUnloading: Result := 'Unloading';
  else
    Result := 'Unknown';
  end;
end;

function CompareVersions(const V1, V2: string): Integer;
begin
  // FR-013: delegate to canonical implementation in DeepBase.Types
  Result := DeepBase.Types.CompareVersions(V1, V2);
end;

function GUIDToShortString(const G: TGUID): string;
begin
  Result := GUIDToString(G);
  // Remove braces
  if (Length(Result) > 2) and (Result[1] = '{') then
    Result := Copy(Result, 2, Length(Result) - 2);
end;

{ TDeepBasePluginBase }

constructor TDeepBasePluginBase.Create;
begin
  inherited Create;
  FState := psUnloaded;
  FLastError := '';
  FContext := nil;
end;

procedure TDeepBasePluginBase.SetContext(const AContext: IDeepBasePluginContext);
begin
  FContext := AContext;
end;

procedure TDeepBasePluginBase.SetError(const ErrorMsg: string);
begin
  FLastError := ErrorMsg;
  FState := psError;
end;

procedure TDeepBasePluginBase.SetState(AState: TPluginState);
begin
  FState := AState;
end;

function TDeepBasePluginBase.GetPluginInfo: TPluginInfo;
begin
  Result := DoGetPluginInfo;
end;

function TDeepBasePluginBase.Initialize: Boolean;
begin
  FState := psLoading;
  FLastError := '';
  
  try
    Result := DoInitialize;
    if Result then
      FState := psActive
    else if FState <> psError then
      FState := psLoaded; // DoInitialize returned False but didn't set error
  except
    on E: Exception do
    begin
      SetError('Initialize failed: ' + E.Message);
      Result := False;
    end;
  end;
end;

function TDeepBasePluginBase.Finalize: Boolean;
begin
  FState := psUnloading;
  
  try
    Result := DoFinalize;
    if Result then
      FState := psUnloaded;
  except
    on E: Exception do
    begin
      SetError('Finalize failed: ' + E.Message);
      Result := False;
    end;
  end;
end;

function TDeepBasePluginBase.DoInitialize: Boolean;
begin
  // Default implementation - override in derived classes
  Result := True;
end;

function TDeepBasePluginBase.DoFinalize: Boolean;
begin
  // Default implementation - override in derived classes
  Result := True;
end;

function TDeepBasePluginBase.GetState: TPluginState;
begin
  Result := FState;
end;

function TDeepBasePluginBase.GetLastError: string;
begin
  Result := FLastError;
end;

end.
