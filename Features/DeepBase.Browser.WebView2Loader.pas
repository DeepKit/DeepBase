unit DeepBase.Browser.WebView2Loader;

{ ============================================================================
  DeepBase.Browser.WebView2Loader - Canonical WebView2 ABI/Loader & Options

  Description: Single source of truth for dynamic WebView2Loader.dll probing,
               ICoreWebView2EnvironmentOptions COM implementation, fail-closed
               ProfileLock verification before isolated environment creation,
               ICoreWebView2ControllerOptions profile routing, and normalized
               shared/isolated pool key derivation (zero VCL dependency).
  ============================================================================ }

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  Winapi.ActiveX,
  Winapi.WebView2,
  {$ENDIF}
  DeepBase.Browser.ProfileLock;

const
  // Evergreen WebView2 GA baseline version; CreateCoreWebView2EnvironmentWithOptions
  // returns E_INVALIDARG (0x80070057) when TargetCompatibleBrowserVersion is empty/nil.
  DEFAULT_WEBVIEW2_TARGET_COMPATIBLE_VERSION = '86.0.616.0';

type
  TWebView2LoaderState = (
    w2lUnprobed,
    w2lAvailable,
    w2lUnavailable
  );

  TWebView2ProcessFailedKind = (
    w2pfBrowserProcessExited,
    w2pfRenderProcessExited,
    w2pfRenderProcessUnresponsive,
    w2pfFrameRenderProcessExited,
    w2pfUtilityProcessExited,
    w2pfSandboxHelperProcessExited,
    w2pfGpuProcessExited,
    w2pfPpapiPluginProcessExited,
    w2pfPpapiBrokerProcessExited,
    w2pfUnknownProcessExited
  );

  TWebView2EnvironmentOptionsRec = record
    AdditionalBrowserArguments: string;
    Language: string;
    TargetCompatibleBrowserVersion: string;
    AllowSingleSignOnUsingOSPrimaryAccount: Boolean;
    ProfileName: string;
    IsInPrivateMode: Boolean;
    UserDataFolder: string;
    SharedEnvironment: Boolean;
    ProfileLockTimeoutMs: Integer;
    class function Default: TWebView2EnvironmentOptionsRec; static;
  end;

  {$IFDEF MSWINDOWS}
  TCreateCoreWebView2EnvWithOptionsFn = function(
    browserExecutableFolder: PWideChar;
    userDataFolder: PWideChar;
    const environmentOptions: ICoreWebView2EnvironmentOptions;
    const environmentCreatedHandler: ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler
  ): HResult; stdcall;

  TGetAvailableCoreWebView2BrowserVersionFn = function(
    browserExecutableFolder: PWideChar;
    out versionInfo: PWideChar
  ): HResult; stdcall;

  TWebView2EnvironmentOptions = class(TInterfacedObject, ICoreWebView2EnvironmentOptions)
  private
    FAdditionalBrowserArguments: string;
    FLanguage: string;
    FTargetCompatibleBrowserVersion: string;
    FAllowSingleSignOn: Boolean;
    function AllocCoTaskStr(const AStr: string; out AValue: PWideChar): HResult;
  public
    constructor Create(const AOptions: TWebView2EnvironmentOptionsRec);
    function Get_AdditionalBrowserArguments(out value: PWideChar): HResult; stdcall;
    function Set_AdditionalBrowserArguments(value: PWideChar): HResult; stdcall;
    function Get_Language(out value: PWideChar): HResult; stdcall;
    function Set_Language(value: PWideChar): HResult; stdcall;
    function Get_TargetCompatibleBrowserVersion(out value: PWideChar): HResult; stdcall;
    function Set_TargetCompatibleBrowserVersion(value: PWideChar): HResult; stdcall;
    function Get_AllowSingleSignOnUsingOSPrimaryAccount(out allow: Integer): HResult; stdcall;
    function Set_AllowSingleSignOnUsingOSPrimaryAccount(allow: Integer): HResult; stdcall;
  end;
  {$ENDIF}

  TWebView2Loader = class
  private
    class var FInstance: TWebView2Loader;
    class var FInstanceLock: TCriticalSection;
  private
    FLock: TCriticalSection;
    FState: TWebView2LoaderState;
    FLoadedDllPath: string;
    FRuntimeVersion: string;
    FLastError: string;
    {$IFDEF MSWINDOWS}
    FModule: HMODULE;
    FCreateEnvFn: TCreateCoreWebView2EnvWithOptionsFn;
    FGetVersionFn: TGetAvailableCoreWebView2BrowserVersionFn;
    function TryLoadFromPath(const APath: string): Boolean;
    procedure RefreshRuntimeVersionLocked;
    {$ENDIF}
    function GetState: TWebView2LoaderState;
    function GetLoadedDllPath: string;
    function GetRuntimeVersion: string;
    function GetLastError: string;
  public
    class constructor Create;
    class destructor Destroy;
    class function Instance: TWebView2Loader; static;
    class procedure ReleaseInstance; static;
    class function ResolveSharedPoolKey(const AUserDataFolder, AProfileName,
      AInstanceId: string; ASharedEnvironment: Boolean): string; static;

    constructor Create;
    destructor Destroy; override;

    function Probe(const AExplicitDllPath: string = ''): Boolean;
    function IsAvailable: Boolean;
    {$IFDEF MSWINDOWS}
    function CreateEnvironmentWithOptions(
      const ABrowserExecutableFolder, AUserDataFolder: string;
      const AOptions: TWebView2EnvironmentOptionsRec;
      const AHandler: ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler;
      out AError: string): HResult;
    function CreateControllerWithProfile(
      const AEnv: ICoreWebView2Environment;
      AParentHwnd: HWND;
      const AOptions: TWebView2EnvironmentOptionsRec;
      const AHandler: ICoreWebView2CreateCoreWebView2ControllerCompletedHandler;
      out AError: string): HResult;
    {$ENDIF}
    procedure ResetForTest;

    property State: TWebView2LoaderState read GetState;
    property LoadedDllPath: string read GetLoadedDllPath;
    property RuntimeVersion: string read GetRuntimeVersion;
    property LastError: string read GetLastError;
  end;

function WebView2ProcessFailedKindFromRaw(ARaw: Cardinal): TWebView2ProcessFailedKind;
function WebView2ProcessFailedKindToStr(AKind: TWebView2ProcessFailedKind): string;
function IsWebView2FatalProcessFailure(AKind: TWebView2ProcessFailedKind): Boolean;

implementation

uses
  System.IOUtils;

function WebView2ProcessFailedKindFromRaw(ARaw: Cardinal): TWebView2ProcessFailedKind;
begin
  case ARaw of
    0: Result := w2pfBrowserProcessExited;
    1: Result := w2pfRenderProcessExited;
    2: Result := w2pfRenderProcessUnresponsive;
    3: Result := w2pfFrameRenderProcessExited;
    4: Result := w2pfUtilityProcessExited;
    5: Result := w2pfSandboxHelperProcessExited;
    6: Result := w2pfGpuProcessExited;
    7: Result := w2pfPpapiPluginProcessExited;
    8: Result := w2pfPpapiBrokerProcessExited;
  else
    Result := w2pfUnknownProcessExited;
  end;
end;

function WebView2ProcessFailedKindToStr(AKind: TWebView2ProcessFailedKind): string;
begin
  case AKind of
    w2pfBrowserProcessExited:       Result := 'browser_process_exited';
    w2pfRenderProcessExited:        Result := 'render_process_exited';
    w2pfRenderProcessUnresponsive:  Result := 'render_process_unresponsive';
    w2pfFrameRenderProcessExited:   Result := 'frame_render_process_exited';
    w2pfUtilityProcessExited:       Result := 'utility_process_exited';
    w2pfSandboxHelperProcessExited: Result := 'sandbox_helper_process_exited';
    w2pfGpuProcessExited:           Result := 'gpu_process_exited';
    w2pfPpapiPluginProcessExited:   Result := 'ppapi_plugin_process_exited';
    w2pfPpapiBrokerProcessExited:   Result := 'ppapi_broker_process_exited';
  else
    Result := 'unknown_process_exited';
  end;
end;

function IsWebView2FatalProcessFailure(AKind: TWebView2ProcessFailedKind): Boolean;
begin
  Result := AKind in [
    w2pfBrowserProcessExited,
    w2pfRenderProcessExited,
    w2pfRenderProcessUnresponsive
  ];
end;

{ TWebView2EnvironmentOptionsRec }

class function TWebView2EnvironmentOptionsRec.Default: TWebView2EnvironmentOptionsRec;
begin
  Result := System.Default(TWebView2EnvironmentOptionsRec);
  Result.Language := 'zh-CN';
  Result.TargetCompatibleBrowserVersion := DEFAULT_WEBVIEW2_TARGET_COMPATIBLE_VERSION;
  Result.AllowSingleSignOnUsingOSPrimaryAccount := False;
  Result.SharedEnvironment := True;
  Result.ProfileLockTimeoutMs := 3000;
end;

{ TWebView2EnvironmentOptions }

{$IFDEF MSWINDOWS}
constructor TWebView2EnvironmentOptions.Create(
  const AOptions: TWebView2EnvironmentOptionsRec);
begin
  inherited Create;
  FAdditionalBrowserArguments := AOptions.AdditionalBrowserArguments;
  FLanguage := AOptions.Language;
  FTargetCompatibleBrowserVersion := Trim(AOptions.TargetCompatibleBrowserVersion);
  if FTargetCompatibleBrowserVersion = '' then
    FTargetCompatibleBrowserVersion := DEFAULT_WEBVIEW2_TARGET_COMPATIBLE_VERSION;
  FAllowSingleSignOn := AOptions.AllowSingleSignOnUsingOSPrimaryAccount;
end;

function TWebView2EnvironmentOptions.AllocCoTaskStr(const AStr: string;
  out AValue: PWideChar): HResult;
var
  LBytes: NativeUInt;
  LBuf: PWideChar;
begin
  // Match WebView4Delphi AllocCoTaskMemStr('') = nil so empty optional fields
  // never trigger E_INVALIDARG (0x80070057) inside WebView2Loader.dll.
  if AStr = '' then
  begin
    AValue := nil;
    Exit(S_OK);
  end;
  // COM callers release returned LPWSTR values via CoTaskMemFree.
  LBytes := NativeUInt((Length(AStr) + 1) * SizeOf(WideChar));
  LBuf := PWideChar(CoTaskMemAlloc(LBytes));
  if LBuf = nil then
  begin
    AValue := nil;
    Exit(E_OUTOFMEMORY);
  end;
  if Length(AStr) > 0 then
    Move(PWideChar(AStr)^, LBuf^, Length(AStr) * SizeOf(WideChar));
  LBuf[Length(AStr)] := #0;
  AValue := LBuf;
  Result := S_OK;
end;

function TWebView2EnvironmentOptions.Get_AdditionalBrowserArguments(
  out value: PWideChar): HResult;
begin
  Result := AllocCoTaskStr(FAdditionalBrowserArguments, value);
end;

function TWebView2EnvironmentOptions.Set_AdditionalBrowserArguments(
  value: PWideChar): HResult;
begin
  if value <> nil then
    FAdditionalBrowserArguments := string(value)
  else
    FAdditionalBrowserArguments := '';
  Result := S_OK;
end;

function TWebView2EnvironmentOptions.Get_Language(out value: PWideChar): HResult;
begin
  Result := AllocCoTaskStr(FLanguage, value);
end;

function TWebView2EnvironmentOptions.Set_Language(value: PWideChar): HResult;
begin
  if value <> nil then
    FLanguage := string(value)
  else
    FLanguage := '';
  Result := S_OK;
end;

function TWebView2EnvironmentOptions.Get_TargetCompatibleBrowserVersion(
  out value: PWideChar): HResult;
begin
  Result := AllocCoTaskStr(FTargetCompatibleBrowserVersion, value);
end;

function TWebView2EnvironmentOptions.Set_TargetCompatibleBrowserVersion(
  value: PWideChar): HResult;
begin
  if value <> nil then
    FTargetCompatibleBrowserVersion := string(value)
  else
    FTargetCompatibleBrowserVersion := '';
  Result := S_OK;
end;

function TWebView2EnvironmentOptions.Get_AllowSingleSignOnUsingOSPrimaryAccount(
  out allow: Integer): HResult;
begin
  if FAllowSingleSignOn then
    allow := 1
  else
    allow := 0;
  Result := S_OK;
end;

function TWebView2EnvironmentOptions.Set_AllowSingleSignOnUsingOSPrimaryAccount(
  allow: Integer): HResult;
begin
  FAllowSingleSignOn := allow <> 0;
  Result := S_OK;
end;
{$ENDIF}

{ TWebView2Loader }

class constructor TWebView2Loader.Create;
begin
  FInstanceLock := TCriticalSection.Create;
  FInstance := nil;
end;

class destructor TWebView2Loader.Destroy;
begin
  FreeAndNil(FInstance);
  FreeAndNil(FInstanceLock);
end;

class function TWebView2Loader.Instance: TWebView2Loader;
begin
  if FInstance = nil then
  begin
    FInstanceLock.Enter;
    try
      if FInstance = nil then
        FInstance := TWebView2Loader.Create;
    finally
      FInstanceLock.Leave;
    end;
  end;
  Result := FInstance;
end;

class procedure TWebView2Loader.ReleaseInstance;
begin
  FInstanceLock.Enter;
  try
    FreeAndNil(FInstance);
  finally
    FInstanceLock.Leave;
  end;
end;

class function TWebView2Loader.ResolveSharedPoolKey(const AUserDataFolder,
  AProfileName, AInstanceId: string; ASharedEnvironment: Boolean): string;
var
  LFolder: string;
  LProfile: string;
begin
  LFolder := Trim(AUserDataFolder);
  if LFolder = '' then
    LFolder := 'default-shared-udf';
  LFolder := LowerCase(ExcludeTrailingPathDelimiter(
    StringReplace(LFolder, '/', '\', [rfReplaceAll])));
  LProfile := LowerCase(Trim(AProfileName));
  if ASharedEnvironment then
    Result := 'shared:' + LFolder
  else
  begin
    Result := 'isolated:' + LFolder + ':' + AInstanceId;
    if LProfile <> '' then
      Result := Result + ':profile=' + LProfile;
  end;
end;

constructor TWebView2Loader.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FState := w2lUnprobed;
  FLoadedDllPath := '';
  FRuntimeVersion := '';
  FLastError := '';
  {$IFDEF MSWINDOWS}
  FModule := 0;
  FCreateEnvFn := nil;
  FGetVersionFn := nil;
  {$ENDIF}
end;

destructor TWebView2Loader.Destroy;
begin
  {$IFDEF MSWINDOWS}
  if FModule <> 0 then
  begin
    FreeLibrary(FModule);
    FModule := 0;
  end;
  {$ENDIF}
  FLock.Free;
  inherited Destroy;
end;

function TWebView2Loader.GetState: TWebView2LoaderState;
begin
  FLock.Enter;
  try
    Result := FState;
  finally
    FLock.Leave;
  end;
end;

function TWebView2Loader.GetLoadedDllPath: string;
begin
  FLock.Enter;
  try
    Result := FLoadedDllPath;
  finally
    FLock.Leave;
  end;
end;

function TWebView2Loader.GetRuntimeVersion: string;
begin
  FLock.Enter;
  try
    Result := FRuntimeVersion;
  finally
    FLock.Leave;
  end;
end;

function TWebView2Loader.GetLastError: string;
begin
  FLock.Enter;
  try
    Result := FLastError;
  finally
    FLock.Leave;
  end;
end;

{$IFDEF MSWINDOWS}
function TWebView2Loader.TryLoadFromPath(const APath: string): Boolean;
var
  LMod: HMODULE;
  LCreateFn: Pointer;
  LVersionFn: Pointer;
begin
  Result := False;
  if Trim(APath) = '' then
    Exit;
  LMod := LoadLibraryW(PWideChar(APath));
  if LMod = 0 then
    Exit;
  LCreateFn := GetProcAddress(LMod, 'CreateCoreWebView2EnvironmentWithOptions');
  if LCreateFn = nil then
  begin
    FreeLibrary(LMod);
    Exit;
  end;
  LVersionFn := GetProcAddress(LMod, 'GetAvailableCoreWebView2BrowserVersionString');
  FModule := LMod;
  @FCreateEnvFn := LCreateFn;
  @FGetVersionFn := LVersionFn;
  FLoadedDllPath := APath;
  RefreshRuntimeVersionLocked;
  Result := True;
end;

procedure TWebView2Loader.RefreshRuntimeVersionLocked;
var
  LVerPtr: PWideChar;
begin
  FRuntimeVersion := '';
  if not Assigned(FGetVersionFn) then
    Exit;
  LVerPtr := nil;
  if Succeeded(FGetVersionFn(nil, LVerPtr)) and (LVerPtr <> nil) then
  try
    FRuntimeVersion := string(LVerPtr);
  finally
    CoTaskMemFree(LVerPtr);
  end;
end;
{$ENDIF}

function TWebView2Loader.Probe(const AExplicitDllPath: string): Boolean;
{$IFDEF MSWINDOWS}
var
  LEnvDll: string;
  LExeLocalDll: string;
{$ENDIF}
begin
  FLock.Enter;
  try
    if (FState <> w2lUnprobed) and (Trim(AExplicitDllPath) = '') then
      Exit(FState = w2lAvailable);

    {$IFDEF MSWINDOWS}
    if FModule <> 0 then
    begin
      if Trim(AExplicitDllPath) = '' then
        Exit(Assigned(FCreateEnvFn));
      FreeLibrary(FModule);
      FModule := 0;
      @FCreateEnvFn := nil;
      @FGetVersionFn := nil;
      FLoadedDllPath := '';
      FRuntimeVersion := '';
    end;

    if (Trim(AExplicitDllPath) <> '') and TryLoadFromPath(Trim(AExplicitDllPath)) then
    begin
      FState := w2lAvailable;
      FLastError := '';
      Exit(True);
    end;

    LEnvDll := Trim(GetEnvironmentVariable('WEBVIEW2_LOADER_DLL'));
    if (LEnvDll <> '') and TryLoadFromPath(LEnvDll) then
    begin
      FState := w2lAvailable;
      FLastError := '';
      Exit(True);
    end;

    LExeLocalDll := TPath.Combine(ExtractFilePath(ParamStr(0)), 'WebView2Loader.dll');
    if FileExists(LExeLocalDll) and TryLoadFromPath(LExeLocalDll) then
    begin
      FState := w2lAvailable;
      FLastError := '';
      Exit(True);
    end;

    if TryLoadFromPath('WebView2Loader.dll') then
    begin
      FState := w2lAvailable;
      FLastError := '';
      Exit(True);
    end;

    FState := w2lUnavailable;
    FLastError := 'WebView2Loader.dll not found or missing CreateCoreWebView2EnvironmentWithOptions';
    Result := False;
    {$ELSE}
    FState := w2lUnavailable;
    FLastError := 'WebView2 is supported on Windows only';
    Result := False;
    {$ENDIF}
  finally
    FLock.Leave;
  end;
end;

function TWebView2Loader.IsAvailable: Boolean;
begin
  Result := Probe('');
end;

{$IFDEF MSWINDOWS}
function TWebView2Loader.CreateEnvironmentWithOptions(
  const ABrowserExecutableFolder, AUserDataFolder: string;
  const AOptions: TWebView2EnvironmentOptionsRec;
  const AHandler: ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler;
  out AError: string): HResult;
var
  LCreateFn: TCreateCoreWebView2EnvWithOptionsFn;
  LBrowserPtr: PWideChar;
  LUdfPtr: PWideChar;
  LComOpts: ICoreWebView2EnvironmentOptions;
begin
  AError := '';
  // Fail closed when an isolated profile directory is still locked or inconclusive,
  // even before invoking or probing the external loader DLL.
  if (not AOptions.SharedEnvironment) and
     (Trim(AUserDataFolder) <> '') and
     (AOptions.ProfileLockTimeoutMs >= 0) then
  begin
    if not WaitWebViewProfileReleased(AUserDataFolder, AOptions.ProfileLockTimeoutMs) then
    begin
      AError := 'PROFILE_LOCK_HELD: ' + AUserDataFolder;
      Exit(E_ACCESSDENIED);
    end;
  end;

  if not IsAvailable then
  begin
    AError := GetLastError;
    Exit(E_FAIL);
  end;

  FLock.Enter;
  try
    LCreateFn := FCreateEnvFn;
  finally
    FLock.Leave;
  end;
  if not Assigned(LCreateFn) then
  begin
    AError := 'CreateCoreWebView2EnvironmentWithOptions is not bound';
    Exit(E_FAIL);
  end;

  if Trim(ABrowserExecutableFolder) <> '' then
    LBrowserPtr := PWideChar(ABrowserExecutableFolder)
  else
    LBrowserPtr := nil;
  if Trim(AUserDataFolder) <> '' then
    LUdfPtr := PWideChar(AUserDataFolder)
  else
    LUdfPtr := nil;

  LComOpts := TWebView2EnvironmentOptions.Create(AOptions);
  Result := LCreateFn(LBrowserPtr, LUdfPtr, LComOpts, AHandler);
  if Failed(Result) then
    AError := Format('CreateCoreWebView2EnvironmentWithOptions failed (0x%.8x)',
      [Cardinal(Result)]);
end;

function TWebView2Loader.CreateControllerWithProfile(
  const AEnv: ICoreWebView2Environment;
  AParentHwnd: HWND;
  const AOptions: TWebView2EnvironmentOptionsRec;
  const AHandler: ICoreWebView2CreateCoreWebView2ControllerCompletedHandler;
  out AError: string): HResult;
var
  LEnv10: ICoreWebView2Environment10;
  LCtrlOpts: ICoreWebView2ControllerOptions;
  LNeedProfileOpts: Boolean;
begin
  AError := '';
  if AEnv = nil then
  begin
    AError := 'WebView2 environment is nil';
    Exit(E_INVALIDARG);
  end;

  LNeedProfileOpts := (Trim(AOptions.ProfileName) <> '') or AOptions.IsInPrivateMode;
  if LNeedProfileOpts then
  begin
    // Fail closed when profile isolation or InPrivate mode was requested.
    if (not Supports(AEnv, ICoreWebView2Environment10, LEnv10)) or (LEnv10 = nil) then
    begin
      AError := 'PROFILE_ISOLATION_UNSUPPORTED: ICoreWebView2Environment10 unavailable';
      Exit(E_NOINTERFACE);
    end;
    Result := LEnv10.CreateCoreWebView2ControllerOptions(LCtrlOpts);
    if Failed(Result) or (LCtrlOpts = nil) then
    begin
      if Succeeded(Result) then
        Result := E_FAIL;
      AError := Format('PROFILE_OPTIONS_CREATION_FAILED (0x%.8x)', [Cardinal(Result)]);
      Exit;
    end;
    if Trim(AOptions.ProfileName) <> '' then
    begin
      Result := LCtrlOpts.Set_ProfileName(PWideChar(Trim(AOptions.ProfileName)));
      if Failed(Result) then
      begin
        AError := Format('SET_PROFILE_NAME_FAILED (0x%.8x)', [Cardinal(Result)]);
        Exit;
      end;
    end;
    if AOptions.IsInPrivateMode then
      Result := LCtrlOpts.Set_IsInPrivateModeEnabled(1)
    else
      Result := LCtrlOpts.Set_IsInPrivateModeEnabled(0);
    if Failed(Result) then
    begin
      AError := Format('SET_INPRIVATE_MODE_FAILED (0x%.8x)', [Cardinal(Result)]);
      Exit;
    end;
    Result := LEnv10.CreateCoreWebView2ControllerWithOptions(
      AParentHwnd, LCtrlOpts, AHandler);
    if Failed(Result) then
      AError := Format('CreateCoreWebView2ControllerWithOptions failed (0x%.8x)',
        [Cardinal(Result)]);
    Exit;
  end;

  Result := AEnv.CreateCoreWebView2Controller(AParentHwnd, AHandler);
  if Failed(Result) then
    AError := Format('CreateCoreWebView2Controller failed (0x%.8x)',
      [Cardinal(Result)]);
end;
{$ENDIF}

procedure TWebView2Loader.ResetForTest;
begin
  FLock.Enter;
  try
    {$IFDEF MSWINDOWS}
    if FModule <> 0 then
    begin
      FreeLibrary(FModule);
      FModule := 0;
    end;
    @FCreateEnvFn := nil;
    @FGetVersionFn := nil;
    {$ENDIF}
    FState := w2lUnprobed;
    FLoadedDllPath := '';
    FRuntimeVersion := '';
    FLastError := '';
  finally
    FLock.Leave;
  end;
end;

end.
