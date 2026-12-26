{ ============================================================================
  DeepBase.Manager - Core Manager
  
  Version: 0.3
  Description: Core manager of DeepBase framework providing unified
               initialization and resource management.
  Thread Safety: Initialize/Finalize methods should only be called from
                 the main thread.
  ============================================================================ }

unit DeepBase.Manager;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.SyncObjs,
  System.Threading,  // BUG-007 FIX: Added for TTask.Run
  System.Generics.Collections,
  DeepBase.Types,
  DeepBase.Consts,
  DeepBase.Interfaces,
  DeepBase.Config,
  DeepBase.i18n,
  DeepBase.Theme,
  DeepBase.Logging,
  DeepBase.Security,
  DeepBase.Plugin,
  DeepBase.PluginManager,
  DeepBase.FormState,
  DeepBase.MRU,
  DeepBase.Hotkeys,
  DeepBase.Storage.Interfaces,
  DeepBase.StorageFactory;

const
  // FR-001 fix: alias to the canonical version constant in DeepBase.Consts
  // so framework code does not duplicate or drift from the single source.
  DeepBase_VERSION = DeepBase_VERSION_STRING;
  CONFIG_DB_SUFFIX = 'Config.db';
  DATA_DB_SUFFIX = 'Data.db';
  ROOT_TXT_NAME = 'root.txt';
  
  // R-004: Schema 验证所需的核心表
  REQUIRED_CORE_TABLES: array[0..5] of string = (
    'SchemaInfo', 'ProjectInfo', 'Settings', 'FormStates', 'Languages', 'I18nTexts'
  );
  
  /// <summary>
  /// Schema version compatibility error code
  /// </summary>
  ecSchemaVersionMismatch = TInitErrorCode(10);

type
  TDeepBaseManager = class;
  TManagerConnectionFactory = function(const DBPath: string): TObject;
  TManagerConnectionIsConnected = function(AConnection: TObject): Boolean;
  TManagerConnectionCloser = procedure(AConnection: TObject);

  /// <summary>
  /// DeepBase 核心管理器
  /// </summary>
  TDeepBaseManager = class(TComponent)
  private
    // 核心状态
    FRootPath: string;
    FConfigDBPath: string;
    FConfigDB: TObject;
    FStorage: IManagerStorage;
    FIsInitialized: Boolean;
    // A5-R03: 模块创建流程是否已开始。InitializeModules 一进入就置位，因此中途抛异常时
    // 它仍为 True 而 FIsInitialized 为 False；释放路径必须以本标志为判据，否则
    // Finalize 首行的 FIsInitialized 检查会跳过 FinalizeModules，把半批已创建模块
    // 以及它们装上的全局 logger/翻译回调留在原地（悬垂 + 泄漏）。
    // 不引入逐模块位图：FinalizeModules 的逐字段 Assigned 检查就是「已创建子集」的唯一真相源。
    FModulesCreated: Boolean;
    FLastError: string;
    FInitErrorCode: TInitErrorCode;
    
    // 当前设置
    FCurrentLanguage: string;
    FCurrentTheme: string;
    
    // 线程同步
    FLock: TObject;
    
    // 延迟初始化回调
    FReadyCallbacks: TList<TProc>;
    FReadyFired: Boolean;
    // BIZ-R3-016 FIX: track pending WhenReady async tasks so FinalizeModules
    // can wait for them before releasing FLogger and other modules, preventing
    // use-after-free of FLogger inside the callback.
    FPendingReadyTasks: TList<ITask>;
    
    // 事件
    FOnLanguageChanged: TNotifyEvent;
    FOnThemeChanged: TNotifyEvent;
    FOnConfigChanged: TConfigChangedEvent;
    
    // 核心模块
    FConfig: TDeepBaseConfig;
    FI18n: TDeepBaseI18n;
    FTheme: TDeepBaseTheme;
    FLogger: TDeepBaseLogger;
    FSecurity: TDeepBaseSecurity;
    FPluginManager: TDeepBasePluginManager;
    FAutoLoadPlugins: Boolean;
    FFormState: TDeepBaseFormState;
    FMRU: TDeepBaseMRU;
    FHotkeys: TDeepBaseHotkeys;
    class var FConnectionFactory: TManagerConnectionFactory;
    class var FConnectionIsConnected: TManagerConnectionIsConnected;
    class var FConnectionCloser: TManagerConnectionCloser;
    
    // 内部方法
    procedure InitializeModules;
    procedure FinalizeModules;
    /// <summary>
    /// 释放本次初始化创建的全部模块与配置库连接，并复位初始化状态。
    /// Finalize 与两条初始化 except 分支共用的唯一释放路径；调用方必须已持有 FLock。
    /// </summary>
    procedure ReleaseModulesAndConnection;
    procedure WaitForPendingReadyTasks;
    function ReadRootTxt(const FilePath: string): string;
    function WriteRootTxt(const FilePath, RootPath: string): Boolean;
    function CreateRootTxt(out FilePath: string): Boolean;
    function ConnectToDatabase(const DBPath: string): Boolean;
    function ValidateSchema: Boolean;
    function CreateSchema: Boolean;
    function GetSchemaVersionInternal: string;
    procedure RunOperationalRetention;
    function GetExeDir: string;
    function GetAppDataDir: string;
    function CheckWritePermission(const Path: string): Boolean;
    function FindRootPath: string;
    class function IsConnectionAlive(AConnection: TObject): Boolean; static;
    class procedure CloseConnection(var AConnection: TObject); static;
    
    // InitializeEx 辅助方法（R-001 重构）
    function DoFindRootPath(out ErrorMsg: string): Boolean;
    function DoLocateConfigDB(out ErrorMsg: string): Boolean;
    function DoConnectAndValidate(out ErrorMsg: string): Boolean;
    function FormatInitializationError(const Operation,
      ErrorMsg: string): string;
    procedure RaiseInitializationError(const Operation,
      ErrorMsg: string);
    
    // 事件处理器 (用于子模块回调)
    procedure HandleConfigChanged(Sender: TObject; const Key, OldValue, NewValue: string);
    procedure HandleLanguageChanged(Sender: TObject);
    procedure HandleThemeChanged(Sender: TObject);
    
    // 属性 Setter
    procedure SetCurrentLanguage(const Value: string);
    procedure SetCurrentTheme(const Value: string);
    
  protected
    procedure DoLanguageChanged;
    procedure DoThemeChanged;
    procedure DoConfigChanged(const Key, OldValue, NewValue: string);
    /// <summary>
    /// Host may override to supply plugin config/enable storage (e.g. pulse_settings).
    /// Manager scopes keys to Plugin.&lt;GUIDShort&gt;.* before calling into this context.
    /// </summary>
    function CreatePluginContext: IDeepBasePluginContext; virtual;
    
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    class procedure SetStorageFactory(
      const AFactory: TFunc<TObject, IManagerStorage>); static;
    class procedure SetConnectionAdapter(
      const AFactory: TManagerConnectionFactory;
      const AIsConnected: TManagerConnectionIsConnected;
      const ACloser: TManagerConnectionCloser); static;
    
    // ========================================
    // 初始化方法
    // ========================================
    
    /// <summary>
    /// 初始化 DeepBase（主线程调用）
    /// Boolean 入口：失败时返回 False，并通过 LastError / InitErrorCode 暴露原因。
    /// </summary>
    function Initialize: Boolean;
    
    /// <summary>
    /// 初始化 DeepBase，返回详细错误信息
    /// Boolean 入口：失败时不抛出初始化异常，调用方应检查返回值。
    /// </summary>
    function InitializeEx(out ErrorMsg: string): Boolean;
    
    /// <summary>
    /// 使用指定数据库路径初始化（支持 :memory: 用于测试）
    /// Boolean 入口：失败时返回 False，并通过 LastError / InitErrorCode 暴露原因。
    /// </summary>
    function InitializeWithDB(const DBPath: string): Boolean;

    /// <summary>
    /// 异常入口：初始化失败时抛出 EInitializationException。
    /// </summary>
    procedure InitializeOrRaise;

    /// <summary>
    /// 异常入口：使用指定数据库路径初始化，失败时抛出 EInitializationException。
    /// </summary>
    procedure InitializeWithDBOrRaise(const DBPath: string);
    
    /// <summary>
    /// 注册初始化完成后的回调。如果已初始化则立即执行。
    /// 用于解决窗体 FormShow 中访问 DeepBase 功能时对象未就绪的问题。
    /// </summary>
    /// <example>
    /// procedure TMyForm.FormShow(Sender: TObject);
    /// begin
    ///   DeepBase.WhenReady(procedure
    ///   begin
    ///     LoadProviders;  // 安全：此时 DeepBase 已完全初始化
    ///   end);
    /// end;
    /// </example>
    procedure WhenReady(ACallback: TProc);
    
    /// <summary>
    /// 触发所有已注册的 Ready 回调（由 Application.Run 前调用）
    /// </summary>
    procedure FireReadyCallbacks;
    
    /// <summary>Clean up resources</summary>
    procedure Finalize;
    
    // ========================================
    // Schema Migration
    // ========================================
    
    /// <summary>Get current database schema version</summary>
    function GetCurrentSchemaVersion: string;
    
    /// <summary>
    /// Check and migrate schema to target version.
    /// Looks for scripts: {RootPath}/sql/upgrade_vX_to_vY.sql
    /// </summary>
    function CheckAndMigrateSchema(const TargetVersion: string = ''): Boolean;
    
    // ========================================
    // Health Check
    // ========================================
    
    /// <summary>
    /// 执行健康检查
    /// </summary>
    function HealthCheck: THealthCheckResult;
    
    // ========================================
    // 项目信息
    // ========================================
    
    /// <summary>
    /// 获取项目信息
    /// </summary>
    function GetProjectInfo(const Key: string): string;
    
    /// <summary>
    /// 设置项目信息
    /// </summary>
    procedure SetProjectInfo(const Key, Value: string);
    
    // ========================================
    // 资源路径
    // ========================================
    
    /// <summary>
    /// 获取资源完整路径
    /// </summary>
    function GetAssetPath(const RelativePath: string): string;
    
    // ========================================
    // 属性
    // ========================================
    
    /// <summary>数据库连接（供子模块使用）</summary>
    property ConfigDB: TObject read FConfigDB;
    
    // 子模块访问点
    property Config: TDeepBaseConfig read FConfig;
    property I18n: TDeepBaseI18n read FI18n;
    property Theme: TDeepBaseTheme read FTheme;
    property Logger: TDeepBaseLogger read FLogger;
    property Security: TDeepBaseSecurity read FSecurity;
    property PluginManager: TDeepBasePluginManager read FPluginManager;
    /// <summary>
    /// When True (default), InitializeModules calls LoadAllPlugins after creating
    /// PluginManager. Set False before InitializeOrRaise to register host services
    /// / builtin factories first, then call PluginManager.LoadAllPlugins explicitly.
    /// </summary>
    property AutoLoadPlugins: Boolean read FAutoLoadPlugins write FAutoLoadPlugins;
    property FormState: TDeepBaseFormState read FFormState;
    property MRU: TDeepBaseMRU read FMRU;
    property Hotkeys: TDeepBaseHotkeys read FHotkeys;
    
    /// <summary>项目根目录</summary>
    property RootPath: string read FRootPath;
    
    /// <summary>配置数据库路径</summary>
    property ConfigDBPath: string read FConfigDBPath;
    
    /// <summary>是否已初始化</summary>
    property IsInitialized: Boolean read FIsInitialized;
    
    /// <summary>最后一次错误信息</summary>
    property LastError: string read FLastError;
    
    /// <summary>初始化错误码</summary>
    property InitErrorCode: TInitErrorCode read FInitErrorCode;
    
    /// <summary>当前语言</summary>
    property CurrentLanguage: string read FCurrentLanguage write SetCurrentLanguage;
    
    /// <summary>当前主题</summary>
    property CurrentTheme: string read FCurrentTheme write SetCurrentTheme;
    
    /// <summary>同步锁对象（供子模块使用）</summary>
    property Lock: TObject read FLock;
    
    // ========================================
    // 事件
    // ========================================
    
    property OnLanguageChanged: TNotifyEvent read FOnLanguageChanged write FOnLanguageChanged;
    property OnThemeChanged: TNotifyEvent read FOnThemeChanged write FOnThemeChanged;
    property OnConfigChanged: TConfigChangedEvent read FOnConfigChanged write FOnConfigChanged;
  end;

/// <summary>
/// Get global DeepBase singleton
/// </summary>
function DeepBase: TDeepBaseManager;

/// <summary>
/// Set the global DeepBase instance (for testing/dependency injection only)
/// Passing nil will reset to default lazy-initialization behavior.
/// IMPORTANT: Must be called before any DeepBase() call, or after explicit cleanup.
/// </summary>
procedure SetDeepBaseInstance(AInstance: TDeepBaseManager);

// ============================================================================
// Direct Module Access Functions (Convenience Shortcuts)
// These provide direct access to sub-modules without calling DeepBase() first.
// Usage:
//   uses DeepBase.Manager;
//   Value := UBConfig.GetConfig('Key', 'Default');
//   UBI18n.Translate('Hello');
// ============================================================================

/// <summary>Direct access to Config module</summary>
function UBConfig: TDeepBaseConfig;
/// <summary>Direct access to I18n module</summary>
function UBI18n: TDeepBaseI18n;
/// <summary>Direct access to Theme module</summary>
function UBTheme: TDeepBaseTheme;
/// <summary>Direct access to Logger module</summary>
function UBLogger: TDeepBaseLogger;
/// <summary>Direct access to Security module</summary>
function UBSecurity: TDeepBaseSecurity;
/// <summary>Direct access to PluginManager module</summary>
function UBPlugins: TDeepBasePluginManager;
/// <summary>Direct access to FormState module</summary>
function UBFormState: TDeepBaseFormState;
/// <summary>Direct access to MRU module</summary>
function UBMRU: TDeepBaseMRU;
/// <summary>Direct access to Hotkeys module</summary>
function UBHotkeys: TDeepBaseHotkeys;

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  Winapi.ShlObj,
  {$ENDIF}
  DeepBase.Manager.Schema,
  DeepBase.Manager.Operational,
  DeepBase.Exception,
  DeepBase.Exceptions;

var
  GDeepBaseManager: TDeepBaseManager = nil;
  GDeepBaseLock: TObject = nil;

function DeepBase: TDeepBaseManager;
begin
  if GDeepBaseManager = nil then
  begin
    TMonitor.Enter(GDeepBaseLock);
    try
      if GDeepBaseManager = nil then
        GDeepBaseManager := TDeepBaseManager.Create(nil);
    finally
      TMonitor.Exit(GDeepBaseLock);
    end;
  end;
  Result := GDeepBaseManager;
end;

procedure SetDeepBaseInstance(AInstance: TDeepBaseManager);
begin
  TMonitor.Enter(GDeepBaseLock);
  try
    // Free existing instance if it was auto-created (not externally owned)
    if (GDeepBaseManager <> nil) and (GDeepBaseManager <> AInstance) then
    begin
      // Only free if no owner (auto-created by DeepBase function)
      if GDeepBaseManager.Owner = nil then
        FreeAndNil(GDeepBaseManager);
    end;
    GDeepBaseManager := AInstance;
  finally
    TMonitor.Exit(GDeepBaseLock);
  end;
end;

function UBConfig: TDeepBaseConfig;
begin
  Result := DeepBase.Config;
end;

function UBI18n: TDeepBaseI18n;
begin
  Result := DeepBase.I18n;
end;

function UBTheme: TDeepBaseTheme;
begin
  Result := DeepBase.Theme;
end;

function UBLogger: TDeepBaseLogger;
begin
  Result := DeepBase.Logger;
end;

function UBSecurity: TDeepBaseSecurity;
begin
  Result := DeepBase.Security;
end;

function UBPlugins: TDeepBasePluginManager;
begin
  Result := DeepBase.PluginManager;
end;

function UBFormState: TDeepBaseFormState;
begin
  Result := DeepBase.FormState;
end;

function UBMRU: TDeepBaseMRU;
begin
  Result := DeepBase.MRU;
end;

function UBHotkeys: TDeepBaseHotkeys;
begin
  Result := DeepBase.Hotkeys;
end;

{ TDeepBaseManager }

class procedure TDeepBaseManager.SetStorageFactory(
  const AFactory: TFunc<TObject, IManagerStorage>);
begin
  TConnectionStorageFactory<IManagerStorage>.SetFactory(AFactory);
end;

class procedure TDeepBaseManager.SetConnectionAdapter(
  const AFactory: TManagerConnectionFactory;
  const AIsConnected: TManagerConnectionIsConnected;
  const ACloser: TManagerConnectionCloser);
begin
  FConnectionFactory := AFactory;
  FConnectionIsConnected := AIsConnected;
  FConnectionCloser := ACloser;
end;

class function TDeepBaseManager.IsConnectionAlive(AConnection: TObject): Boolean;
begin
  if not Assigned(AConnection) then
    Exit(False);

  if Assigned(FConnectionIsConnected) then
    Exit(FConnectionIsConnected(AConnection));

  Result := True;
end;

class procedure TDeepBaseManager.CloseConnection(var AConnection: TObject);
var
  Connection: TObject;
begin
  Connection := AConnection;
  AConnection := nil;
  if not Assigned(Connection) then
    Exit;

  if Assigned(FConnectionCloser) then
    FConnectionCloser(Connection)
  else
    Connection.Free;
end;

constructor TDeepBaseManager.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FLock := TObject.Create;
  FReadyCallbacks := TList<TProc>.Create;
  FPendingReadyTasks := TList<ITask>.Create;
  FReadyFired := False;
  FIsInitialized := False;
  FAutoLoadPlugins := True;
  FModulesCreated := False;
  FInitErrorCode := ecUnknown;
  FLastError := '';
  FCurrentLanguage := 'en-US';
  FCurrentTheme := 'Windows11';
  FStorage := nil;
end;

destructor TDeepBaseManager.Destroy;
begin
  Finalize;
  FreeAndNil(FPendingReadyTasks);
  FreeAndNil(FReadyCallbacks);
  FreeAndNil(FLock);
  inherited;
end;

function TDeepBaseManager.Initialize: Boolean;
var
  Dummy: string;
begin
  Result := InitializeEx(Dummy);
end;

function TDeepBaseManager.DoFindRootPath(out ErrorMsg: string): Boolean;
var
  RootTxtPath: string;
begin
  Result := False;
  ErrorMsg := '';
  
  // 查找 root.txt
  FRootPath := FindRootPath;
  
  if FRootPath = '' then
  begin
    // 尝试创建 root.txt
    if not CreateRootTxt(RootTxtPath) then
    begin
      FInitErrorCode := ecPermissionDenied;
      FLastError := 'Cannot create root.txt';
      ErrorMsg := Format('[%d] %s: %s', [Ord(FInitErrorCode), 
        InitErrorCodeToStr(FInitErrorCode), FLastError]);
      Exit;
    end;
    FRootPath := ExtractFilePath(RootTxtPath);
  end;
  
  // 验证根目录
  if not TDirectory.Exists(FRootPath) then
  begin
    FInitErrorCode := ecInvalidPath;
    FLastError := 'Root path does not exist: ' + FRootPath;
    ErrorMsg := Format('[%d] %s: %s', [Ord(FInitErrorCode),
      InitErrorCodeToStr(FInitErrorCode), FLastError]);
    Exit;
  end;
  
  Result := True;
end;

function TDeepBaseManager.DoLocateConfigDB(out ErrorMsg: string): Boolean;
var
  AppName: string;
  ConfigFileName: string;
  AppDataDir: string;
  FallbackPath: string;
begin
  Result := False;
  ErrorMsg := '';
  
  // 计算 ConfigDB 文件名：{AppName}Config.db
  AppName := ChangeFileExt(ExtractFileName(ParamStr(0)), '');
  if AppName = '' then
    AppName := 'DeepBase'; // 兜底，避免空应用名

  // Avoid doubled "Config" (e.g. DeepShineConfig.exe → DeepShineConfigConfig.db)
  if AppName.EndsWith('Config', True) then
    ConfigFileName := AppName + '.db'
  else
    ConfigFileName := AppName + CONFIG_DB_SUFFIX;

  // 优先在 RootPath 下查找 {AppName}Config.db
  FConfigDBPath := TPath.Combine(FRootPath, ConfigFileName);

  if not TFile.Exists(FConfigDBPath) then
  begin
    // 备用位置：%APPDATA%/{AppName}/{AppName}Config.db
    AppDataDir := GetAppDataDir;
    if AppDataDir <> '' then
    begin
      FallbackPath := TPath.Combine(AppDataDir, ConfigFileName);
      if TFile.Exists(FallbackPath) then
      begin
        FConfigDBPath := FallbackPath;
      end;
      // 如果两个位置都不存在，保持 FConfigDBPath 指向 RootPath 下的路径
      // ConnectToDatabase 会使用 OpenMode=CreateUTF8 自动创建数据库文件
    end;
    // 不再报错，让 ConnectToDatabase 自动创建数据库
  end;
  
  Result := True;
end;

function TDeepBaseManager.DoConnectAndValidate(out ErrorMsg: string): Boolean;
begin
  Result := False;
  ErrorMsg := '';
  
  // 连接数据库
  if not ConnectToDatabase(FConfigDBPath) then
  begin
    ErrorMsg := Format('[%d] %s: %s', [Ord(FInitErrorCode),
      InitErrorCodeToStr(FInitErrorCode), FLastError]);
    Exit;
  end;
  
  // 验证/创建 Schema（使用 IF NOT EXISTS 确保所有表存在）
  if not CreateSchema then
  begin
    ErrorMsg := Format('[%d] %s: %s', [Ord(FInitErrorCode),
      InitErrorCodeToStr(FInitErrorCode), FLastError]);
    Exit;
  end;
  
  Result := True;
end;

function TDeepBaseManager.FormatInitializationError(const Operation,
  ErrorMsg: string): string;
var
  Detail: string;
begin
  Detail := ErrorMsg;
  if Detail = '' then
    Detail := FLastError;
  if Detail = '' then
    Detail := InitErrorCodeToStr(FInitErrorCode);

  Result := Format('%s failed [%d] %s: %s', [
    Operation,
    Ord(FInitErrorCode),
    InitErrorCodeToStr(FInitErrorCode),
    Detail
  ]);
end;

procedure TDeepBaseManager.RaiseInitializationError(const Operation,
  ErrorMsg: string);
begin
  raise EInitializationException.Create(
    FormatInitializationError(Operation, ErrorMsg),
    Ord(FInitErrorCode),
    'DeepBase.Manager.' + Operation);
end;

function TDeepBaseManager.InitializeEx(out ErrorMsg: string): Boolean;
begin
  Result := False;
  ErrorMsg := '';
  
  // BASIC-018 fix: protect against concurrent initialization. Finalize
  // already uses FLock; initialization must use the same lock so a
  // racing second thread sees FIsInitialized = True after the first
  // thread completes, rather than duplicating module creation.
  TMonitor.Enter(FLock);
  try
    if FIsInitialized then
    begin
      Result := True;
      Exit;
    end;
    
    try
      // 1. Find and verify root directory
      if not DoFindRootPath(ErrorMsg) then
        Exit;
      
      // 2. Locate config database
      if not DoLocateConfigDB(ErrorMsg) then
        Exit;
      
      // 3. Connect and validate schema
      if not DoConnectAndValidate(ErrorMsg) then
        Exit;
      
      // 4. Initialize modules
      InitializeModules;

      // 5. Register exception handler callbacks
      TDeepBaseExceptionHandler.SetManagerCallbacks(
        function: Boolean begin Result := FIsInitialized end,
        function: TDeepBaseLogger begin Result := FLogger end,
        function: TObject begin Result := FConfigDB end);

      FIsInitialized := True;
      FInitErrorCode := ecSuccess;
      Result := True;

    except
      on E: Exception do
      begin
        FInitErrorCode := ecUnknown;
        FLastError := E.Message;
        ErrorMsg := Format('[%d] %s: %s', [Ord(FInitErrorCode),
          InitErrorCodeToStr(FInitErrorCode), FLastError]);
        // A5-R03: 失败即回收。已成功创建的模块与它们注册的全局 logger/翻译回调
        // 不能等调用方再走 Finalize/析构——IsInitialized=False 的实例对外已不可用，
        // 保留它们只会留下指向半初始化对象的悬垂全局指针。
        ReleaseModulesAndConnection;
      end;
    end;
  finally
    TMonitor.Exit(FLock);
  end;
end;

procedure TDeepBaseManager.InitializeOrRaise;
var
  ErrorMsg: string;
begin
  if not InitializeEx(ErrorMsg) then
    RaiseInitializationError('Initialize', ErrorMsg);
end;

function TDeepBaseManager.InitializeWithDB(const DBPath: string): Boolean;
begin
  Result := False;
  
  // BASIC-018 fix: same lock as InitializeEx/Finalize.
  TMonitor.Enter(FLock);
  try
    if FIsInitialized then
    begin
      Result := True;
      Exit;
    end;
    
    try
      if DBPath = ':memory:' then
      begin
        FRootPath := GetExeDir;
        FConfigDBPath := DBPath;
      end
      else
      begin
        FRootPath := ExtractFilePath(DBPath);
        FConfigDBPath := DBPath;
      end;
      
      if not ConnectToDatabase(DBPath) then
        Exit;
        
      if DBPath = ':memory:' then
      begin
        if not CreateSchema then
          Exit;
      end
      else
      begin
        if not ValidateSchema then
        begin
          if not CreateSchema then
            Exit;
        end;
      end;
      
      InitializeModules;

      TDeepBaseExceptionHandler.SetManagerCallbacks(
        function: Boolean begin Result := FIsInitialized end,
        function: TDeepBaseLogger begin Result := FLogger end,
        function: TObject begin Result := FConfigDB end);

      FIsInitialized := True;
      FInitErrorCode := ecSuccess;
      Result := True;

    except
      on E: Exception do
      begin
        FInitErrorCode := ecUnknown;
        FLastError := E.Message;
        // A5-R03: 与 InitializeEx 同一条失败回收路径（两条 except 分支同缺陷同修法）
        ReleaseModulesAndConnection;
      end;
    end;
  finally
    TMonitor.Exit(FLock);
  end;
end;

procedure TDeepBaseManager.InitializeWithDBOrRaise(const DBPath: string);
begin
  if not InitializeWithDB(DBPath) then
    RaiseInitializationError('InitializeWithDB', '');
end;

procedure TDeepBaseManager.ReleaseModulesAndConnection;
begin
  FinalizeModules;

  CloseConnection(FConfigDB);
  FStorage := nil;

  FIsInitialized := False;
  FModulesCreated := False;
  FReadyFired := False;
  FRootPath := '';
  FConfigDBPath := '';
end;

procedure TDeepBaseManager.Finalize;
begin
  // CR-289 fix: FIsInitialized check moved inside lock to prevent race with
  // concurrent Initialize; also WaitForPendingReadyTasks no longer holds
  // the main lock during its 5-second wait, preventing potential deadlock
  TMonitor.Enter(FLock);
  try
    // A5-R03: 释放判据是「有没有东西要回收」，不是「是否成功初始化过」。
    // 单看 FIsInitialized 会让初始化失败的实例跳过整条释放路径，
    // 把已创建的半批模块和全局 logger/翻译回调留在原地。
    if (not FIsInitialized) and (not FModulesCreated) then
      Exit;

    // Release the lock while waiting for async callbacks so they can
    // acquire it if needed (prevents deadlock), then re-acquire.
    TMonitor.Exit(FLock);
    try
      WaitForPendingReadyTasks;
    finally
      TMonitor.Enter(FLock);
    end;

    ReleaseModulesAndConnection;
  finally
    TMonitor.Exit(FLock);
  end;
end;

procedure TDeepBaseManager.WhenReady(ACallback: TProc);
begin
  if not Assigned(ACallback) then
    Exit;
    
  // 如果已经触发过 Ready，使用异步执行避免嵌套锁定导致死锁
  // BUG-007 FIX: Use TTask.Run to prevent deadlock when callback calls DeepBase functions
  if FReadyFired then
  begin
    // BIZ-R3-016 FIX: snapshot FLogger into a local so the async callback
    // doesn't dereference the (potentially freed) field directly, and track
    // the task so FinalizeModules can wait before releasing modules.
    var LLogger := FLogger;
    var LTask := TTask.Run(
      procedure
      begin
        try
          ACallback();
        except
          on E: Exception do
            if Assigned(LLogger) then
              LLogger.Error('WhenReady callback failed: ' + E.Message, 'DeepBase');
        end;
      end);
    TMonitor.Enter(FLock);
    try
      FPendingReadyTasks.Add(LTask);
    finally
      TMonitor.Exit(FLock);
    end;
    Exit;
  end;
  
  // 否则加入队列等待
  TMonitor.Enter(FLock);
  try
    FReadyCallbacks.Add(ACallback);
  finally
    TMonitor.Exit(FLock);
  end;
end;

procedure TDeepBaseManager.FireReadyCallbacks;
var
  Callback: TProc;
  I: Integer;
begin
  if FReadyFired then
    Exit;
    
  FReadyFired := True;
  
  TMonitor.Enter(FLock);
  try
    for I := 0 to FReadyCallbacks.Count - 1 do
    begin
      Callback := FReadyCallbacks[I];
      try
        Callback();
      except
        on E: Exception do
          if Assigned(FLogger) then
            FLogger.Error('Ready callback failed: ' + E.Message, 'DeepBase');
      end;
    end;
    FReadyCallbacks.Clear;
  finally
    TMonitor.Exit(FLock);
  end;
end;

procedure TDeepBaseManager.InitializeModules;
var
  I18nRef: TDeepBaseI18n;
  TranslateCallback: TTranslateCallback;
  ConfigStorage: IConfigStorage;
  I18nStorage: II18nStorage;
  ThemeStorage: IThemeStorage;
  SecurityStorage: ISecuritySecretStorage;
  FormStateStorage: IFormStateStorage;
  MRUStorage: IMRUStorage;
  HotkeyStorage: IHotkeyStorage;
begin
  // A5-R03: 置位必须先于第一个模块实例化——本过程后续任何一步抛异常，
  // 释放路径都要能识别「模块已经存在（哪怕是半批）」并回收它们。
  FModulesCreated := True;

  // 1. Logger - create and register as global logger
  FLogger := TDeepBaseLogger.Create(FConfigDBPath);
  SetGlobalLogger(FLogger);  // Register with global Logger() function
  
  // 2. Config
  ConfigStorage := nil;
  if Assigned(FStorage) then
  begin
    try
      ConfigStorage := FStorage.CreateConfigStorage;
    except
      on E: Exception do
        FLogger.Warn('CreateConfigStorage failed: ' + E.Message, 'DeepBase.Manager');
    end;
  end;
  if Assigned(ConfigStorage) then
    FConfig := TDeepBaseConfig.Create(ConfigStorage, FLock)
  else
    FConfig := TDeepBaseConfig.Create(FConfigDB, FLock);
  FConfig.OnConfigChanged := HandleConfigChanged;
  
  // PERF-001: 预热配置缓存，避免首次访问时产生多次小查询
  try
    FConfig.PreloadCache;
  except
    // 预热失败不影响正常运行，保持静默或在 DEBUG 下输出
    {$IFDEF DEBUG}
    OutputDebugString('DeepBase.Manager: PreloadCache failed');
    {$ENDIF}
  end;
  
  // 3. i18n
  I18nStorage := nil;
  if Assigned(FStorage) then
  begin
    try
      I18nStorage := FStorage.CreateI18nStorage;
    except
      on E: Exception do
        FLogger.Warn('CreateI18nStorage failed: ' + E.Message, 'DeepBase.Manager');
    end;
  end;
  if Assigned(I18nStorage) then
    FI18n := TDeepBaseI18n.Create(I18nStorage, FLock)
  else
    FI18n := TDeepBaseI18n.Create(FConfigDB, FLock);
  FI18n.OnLanguageChanged := HandleLanguageChanged;
  // Set global T() callback to decouple i18n from Manager
  I18nRef := FI18n;
  TranslateCallback := function(const Text: string): string
    begin
      Result := I18nRef.Translate(Text);
    end;
  SetGlobalTranslateCallback(TranslateCallback);
  SetGlobalLanguageCallback(
    function: string
    begin
      Result := I18nRef.CurrentLanguage;
    end);
  try
    FI18n.LoadDefaultLanguagePacks(FRootPath);
    if not SameText(GetExeDir, FRootPath) then
      FI18n.LoadDefaultLanguagePacks(GetExeDir);
  except
    on E: Exception do
      if Assigned(FLogger) then
        FLogger.Warn('LoadDefaultLanguagePacks failed: ' + E.Message, 'DeepBase.Manager');
  end;
  
  // 4. Theme
  ThemeStorage := nil;
  if Assigned(FStorage) then
  begin
    try
      ThemeStorage := FStorage.CreateThemeStorage;
    except
      on E: Exception do
        FLogger.Warn('CreateThemeStorage failed: ' + E.Message, 'DeepBase.Manager');
    end;
  end;
  if Assigned(ThemeStorage) then
    FTheme := TDeepBaseTheme.Create(ThemeStorage, FLock)
  else
    FTheme := TDeepBaseTheme.Create(FConfigDB, FLock);
  FTheme.OnThemeChanged := HandleThemeChanged;
  
  // 5. Security (DPAPI encryption for secrets)
  SecurityStorage := nil;
  if Assigned(FStorage) then
  begin
    try
      SecurityStorage := FStorage.CreateSecuritySecretStorage;
    except
      on E: Exception do
        FLogger.Warn('CreateSecuritySecretStorage failed: ' + E.Message, 'DeepBase.Manager');
    end;
  end;
  if Assigned(SecurityStorage) then
    FSecurity := TDeepBaseSecurity.Create(SecurityStorage, FLock)
  else
    FSecurity := TDeepBaseSecurity.Create(FConfigDB, FLock);
  
  // Load Initial Settings (env override > explicit config > Windows UI locale auto-detect)
  var EnvLang := Trim(GetEnvironmentVariable('DEEPBASE_LANG'));
  if EnvLang <> '' then
    FCurrentLanguage := NormalizeLanguageCode(EnvLang)
  else
  begin
    var CfgLang := Trim(FConfig.GetConfig(SConfigKeyLanguage, SLangCodeAuto));
    if (CfgLang = '') or SameText(CfgLang, SLangCodeAuto) then
      FCurrentLanguage := DetectSystemLanguageCode
    else
      FCurrentLanguage := CfgLang;
  end;
  FI18n.CurrentLanguage := FCurrentLanguage;
  
  FCurrentTheme := FConfig.GetConfig(SConfigKeyTheme, SDefaultTheme);
  // Note: Theme application usually happens in VCL/FMX layer, Manager just holds data
  // But TDeepBaseTheme might apply it if linked to VCL
  if Assigned(FTheme) then
    FTheme.ApplyTheme(FCurrentTheme);
  
  // 6. Load log level from settings (runtime configurable)
  if Assigned(FLogger) then
  begin
    var LogLevelStr := FConfig.GetConfig(SConfigKeyLogLevel, 'INFO');
    FLogger.MinLevel := StrToLogLevel(LogLevelStr);
  end;
  RunOperationalRetention;
  
  // 7. FormState - form position persistence
  FormStateStorage := nil;
  if Assigned(FStorage) then
  begin
    try
      FormStateStorage := FStorage.CreateFormStateStorage;
    except
      on E: Exception do
        FLogger.Warn('CreateFormStateStorage failed: ' + E.Message, 'DeepBase.Manager');
    end;
  end;
  if Assigned(FormStateStorage) then
    FFormState := TDeepBaseFormState.Create(FormStateStorage, FLock)
  else
    FFormState := TDeepBaseFormState.Create(FConfigDB, FLock);
  
  // 8. MRU - Most Recently Used tracking
  MRUStorage := nil;
  if Assigned(FStorage) then
  begin
    try
      MRUStorage := FStorage.CreateMRUStorage;
    except
      on E: Exception do
        FLogger.Warn('CreateMRUStorage failed: ' + E.Message, 'DeepBase.Manager');
    end;
  end;
  if Assigned(MRUStorage) then
    FMRU := TDeepBaseMRU.Create(MRUStorage, FLock)
  else
    FMRU := TDeepBaseMRU.Create(FConfigDB, FLock);
  
  // 9. Hotkeys - keyboard shortcut management
  HotkeyStorage := nil;
  if Assigned(FStorage) then
  begin
    try
      HotkeyStorage := FStorage.CreateHotkeyStorage;
    except
      on E: Exception do
        FLogger.Warn('CreateHotkeyStorage failed: ' + E.Message, 'DeepBase.Manager');
    end;
  end;
  if Assigned(HotkeyStorage) then
    FHotkeys := TDeepBaseHotkeys.Create(HotkeyStorage, FLock)
  else
    FHotkeys := TDeepBaseHotkeys.Create(FConfigDB, FLock);
  
  // 10. PluginManager - create; optionally load plugins
  FPluginManager := TDeepBasePluginManager.Create(
    TPath.Combine(FRootPath, DEFAULT_PLUGINS_DIR),
    CreatePluginContext);
  // Host may set AutoLoadPlugins=False before Initialize to register services /
  // builtin factories first, then call LoadAllPlugins explicitly.
  if FAutoLoadPlugins then
    FPluginManager.LoadAllPlugins;
end;

function TDeepBaseManager.CreatePluginContext: IDeepBasePluginContext;
var
  ConfigRef: TDeepBaseConfig;
  I18nRef: TDeepBaseI18n;
  LoggerRef: TDeepBaseLogger;
  RootPathStr: string;
begin
  ConfigRef := FConfig;
  I18nRef := FI18n;
  LoggerRef := FLogger;
  RootPathStr := FRootPath;
  
  Result := TPluginContext.Create(
    // GetConfig
    function(const Key, Default: string): string
    begin
      if Assigned(ConfigRef) then
        Result := ConfigRef.GetConfig(Key, Default)
      else
        Result := Default;
    end,
    // SetConfig
    procedure(const Key, Value: string)
    begin
      if Assigned(ConfigRef) then
        ConfigRef.SetConfig(Key, Value);
    end,
    // Translate
    function(const Text: string): string
    begin
      if Assigned(I18nRef) then
        Result := I18nRef.Translate(Text)
      else
        Result := Text;
    end,
    // Log
    procedure(const Msg: string; Level: Integer)
    begin
      if Assigned(LoggerRef) then
        LoggerRef.Log(Msg, TLogLevel(Level), 'Plugin');
    end,
    RootPathStr
  );
end;

procedure TDeepBaseManager.WaitForPendingReadyTasks;
var
  LTasks: TArray<ITask>;
  LTask: ITask;
begin
  // BIZ-R3-016 FIX: snapshot pending tasks under lock, then release the lock
  // before waiting (waiting while holding FLock would deadlock any callback
  // that calls back into a locked method). Finite timeout (5s) prevents hang.
  TMonitor.Enter(FLock);
  try
    LTasks := TArray<ITask>(FPendingReadyTasks.ToArray);
    FPendingReadyTasks.Clear;
  finally
    TMonitor.Exit(FLock);
  end;

  for LTask in LTasks do
  begin
    if LTask = nil then
      Continue;
    try
      // Wait for completion with a finite timeout to avoid indefinite hang.
      LTask.Wait(5000);
    except
      // Swallow: task may be canceled or may have raised. We proceed with
      // finalization regardless; the callback's own try/except already
      // captured application errors via the snapshot logger.
    end;
  end;
end;

procedure TDeepBaseManager.FinalizeModules;
begin
  // BASIC-020 fix: clear global translate callback BEFORE releasing FI18n,
  // so any late T('...') call after finalize does not access freed memory.
  SetGlobalTranslateCallback(nil);
  SetGlobalLanguageCallback(nil);

  // Unload plugins first (reverse order of initialization)
  if Assigned(FPluginManager) then FreeAndNil(FPluginManager);
  if Assigned(FHotkeys) then FreeAndNil(FHotkeys);
  if Assigned(FMRU) then FreeAndNil(FMRU);
  if Assigned(FFormState) then FreeAndNil(FFormState);
  if Assigned(FSecurity) then FreeAndNil(FSecurity);
  if Assigned(FTheme) then FreeAndNil(FTheme);
  if Assigned(FI18n) then FreeAndNil(FI18n);
  if Assigned(FConfig) then FreeAndNil(FConfig);
  if Assigned(FLogger) then
  begin
    SetGlobalLogger(nil);
    FreeAndNil(FLogger);
  end;
end;

function TDeepBaseManager.FindRootPath: string;
var
  ExeDir, AppDataDir: string;
  RootTxtPath, ReadPath: string;
begin
  Result := '';
  
  // 优先级 1: EXE 所在目录
  ExeDir := GetExeDir;
  RootTxtPath := TPath.Combine(ExeDir, ROOT_TXT_NAME);
  
  if TFile.Exists(RootTxtPath) then
  begin
    ReadPath := ReadRootTxt(RootTxtPath);
    if ReadPath <> '' then
    begin
      Result := ReadPath;
      Exit;
    end;
  end;
  
  // 优先级 2: APPDATA 目录
  AppDataDir := GetAppDataDir;
  if AppDataDir <> '' then
  begin
    RootTxtPath := TPath.Combine(AppDataDir, ROOT_TXT_NAME);
    if TFile.Exists(RootTxtPath) then
    begin
      ReadPath := ReadRootTxt(RootTxtPath);
      if ReadPath <> '' then
        Result := ReadPath;
    end;
  end;
end;

function TDeepBaseManager.ReadRootTxt(const FilePath: string): string;
var
  Lines: TArray<string>;
  Line: string;
begin
  Result := '';
  
  try
    Lines := TFile.ReadAllLines(FilePath, TEncoding.UTF8);
    if Length(Lines) > 0 then
    begin
      Line := Trim(Lines[0]);
      
      // 检查是否是 INI 格式扩展
      if (Length(Line) > 0) and (Line[1] = '[') then
      begin
        // INI 格式的 [Paths] 扩展目前不支持，为保持兼容直接返回空路径
        Exit;
      end;
      
      // 简单格式：第一行是路径
      if TDirectory.Exists(Line) then
        Result := Line;
    end;
  except
    on E: Exception do
    begin
      // 读取失败，记录日志后返回空
      if Assigned(FLogger) then
        FLogger.Log('ReadRootTxt failed: ' + FilePath + ' - ' + E.Message, llWarn, 'Manager');
    end;
  end;
end;

function TDeepBaseManager.WriteRootTxt(const FilePath, RootPath: string): Boolean;
begin
  Result := False;
  try
    TFile.WriteAllText(FilePath, RootPath, TEncoding.UTF8);
    Result := True;
  except
    on E: Exception do
    begin
      // 写入失败，记录日志
      if Assigned(FLogger) then
        FLogger.Log('WriteRootTxt failed: ' + FilePath + ' - ' + E.Message, llWarn, 'Manager');
    end;
  end;
end;

function TDeepBaseManager.CreateRootTxt(out FilePath: string): Boolean;
var
  ExeDir, AppDataDir: string;
begin
  Result := False;
  FilePath := '';
  
  // 优先尝试 EXE 目录
  ExeDir := GetExeDir;
  if CheckWritePermission(ExeDir) then
  begin
    FilePath := TPath.Combine(ExeDir, ROOT_TXT_NAME);
    Result := WriteRootTxt(FilePath, ExeDir);
    if Result then
      Exit;
  end;
  
  // 回退到 APPDATA
  AppDataDir := GetAppDataDir;
  if (AppDataDir <> '') and TDirectory.Exists(AppDataDir) then
  begin
    FilePath := TPath.Combine(AppDataDir, ROOT_TXT_NAME);
    Result := WriteRootTxt(FilePath, AppDataDir);
  end;
end;

function TDeepBaseManager.ConnectToDatabase(const DBPath: string): Boolean;
var
  Connection: TObject;
begin
  Result := False;

  try
    if not Assigned(FConnectionFactory) then
    begin
      FInitErrorCode := ecConfigDBNotFound;
      FLastError :=
        'No DB connection adapter registered. Include DeepBase.Persistence.Manager.FireDAC.';
      Exit;
    end;

    Connection := FConnectionFactory(DBPath);
    if not Assigned(Connection) then
    begin
      FInitErrorCode := ecConfigDBNotFound;
      FLastError := 'Connection adapter returned nil.';
      Exit;
    end;

    if not IsConnectionAlive(Connection) then
    begin
      CloseConnection(Connection);
      FInitErrorCode := ecConfigDBNotFound;
      FLastError := 'Connection adapter returned a disconnected connection.';
      Exit;
    end;

    CloseConnection(FConfigDB);
    FConfigDB := Connection;

    FStorage := nil;
    try
      FStorage := TConnectionStorageFactory<IManagerStorage>.Create(FConfigDB);
    except
      on E: Exception do
      begin
        FStorage := nil;
        if Assigned(FLogger) then
          FLogger.Warn('Manager storage factory failed: ' + E.Message, 'DeepBase.Manager');
      end;
    end;

    if not Assigned(FStorage) then
    begin
      CloseConnection(FConfigDB);
      FInitErrorCode := ecConfigDBCorrupted;
      FLastError :=
        'No manager storage factory registered. Include DeepBase.Persistence.Manager.FireDAC.';
      Exit;
    end;

    FInitErrorCode := ecSuccess;
    Result := True;
  except
    on E: Exception do
    begin
      FInitErrorCode := ecConfigDBNotFound;
      FLastError := 'Database connection error: ' + E.Message;
    end;
  end;
end;

function TDeepBaseManager.ValidateSchema: Boolean;
var
  ErrorCode: TInitErrorCode;
  ErrorMsg: string;
begin
  Result := TDeepBaseManagerSchema.ValidateSchema(FStorage,
    Assigned(FConfigDB) and IsConnectionAlive(FConfigDB), REQUIRED_CORE_TABLES,
    ErrorCode, ErrorMsg);
  if (not Result) and ((ErrorCode <> ecSuccess) or (ErrorMsg <> '')) then
  begin
    FInitErrorCode := ErrorCode;
    FLastError := ErrorMsg;
  end;
end;


function TDeepBaseManager.CreateSchema: Boolean;
var
  ErrorCode: TInitErrorCode;
  ErrorMsg: string;
begin
  Result := TDeepBaseManagerSchema.CreateSchema(FStorage,
    Assigned(FConfigDB) and IsConnectionAlive(FConfigDB), FLogger, ErrorCode,
    ErrorMsg);
  if Result then
    FInitErrorCode := ErrorCode
  else if (ErrorCode <> ecSuccess) or (ErrorMsg <> '') then
  begin
    FInitErrorCode := ErrorCode;
    FLastError := ErrorMsg;
  end;
end;







procedure TDeepBaseManager.RunOperationalRetention;
begin
  TDeepBaseManagerOperational.RunRetention(FStorage,
    Assigned(FConfigDB) and IsConnectionAlive(FConfigDB), FConfig, FLogger);
end;

function TDeepBaseManager.GetSchemaVersionInternal: string;
begin
  Result := TDeepBaseManagerSchema.GetSchemaVersion(FStorage,
    Assigned(FConfigDB) and IsConnectionAlive(FConfigDB));
end;

function TDeepBaseManager.GetCurrentSchemaVersion: string;
begin
  TMonitor.Enter(FLock);
  try
    Result := GetSchemaVersionInternal;
  finally
    TMonitor.Exit(FLock);
  end;
end;



function TDeepBaseManager.CheckAndMigrateSchema(const TargetVersion: string): Boolean;
var
  CurrentVer: string;
  ErrorMsg: string;
begin
  TMonitor.Enter(FLock);
  try
    CurrentVer := GetSchemaVersionInternal;
    Result := TDeepBaseManagerSchema.CheckAndMigrateSchema(FStorage, FRootPath,
      CurrentVer, TargetVersion, DeepBase_VERSION, ErrorMsg);
    if not Result then
      FLastError := ErrorMsg;
  finally
    TMonitor.Exit(FLock);
  end;
end;

function TDeepBaseManager.GetExeDir: string;
begin
  Result := ExtractFilePath(ParamStr(0));
end;

function TDeepBaseManager.GetAppDataDir: string;
{$IFDEF MSWINDOWS}
var
  Path: array[0..MAX_PATH] of Char;
{$ENDIF}
var
  AppName: string;
begin
  Result := '';
  
  // 应用名约定：使用 EXE 文件名（不含扩展）
  AppName := ChangeFileExt(ExtractFileName(ParamStr(0)), '');
  if AppName = '' then
    AppName := 'DeepBase';
  
  {$IFDEF MSWINDOWS}
  if SHGetFolderPath(0, CSIDL_APPDATA, 0, 0, @Path) = S_OK then
  begin
    Result := TPath.Combine(Path, AppName);
    if not TDirectory.Exists(Result) then
    begin
      try
        TDirectory.CreateDirectory(Result);
      except
        Result := '';
      end;
    end;
  end;
  {$ELSE}
  // 非 Windows 平台：使用 ~/.{AppName}
  Result := TPath.Combine(TPath.GetHomePath, '.' + AppName.ToLower);
  if not TDirectory.Exists(Result) then
  begin
    try
      TDirectory.CreateDirectory(Result);
    except
      Result := '';
    end;
  end;
  {$ENDIF}
end;

function TDeepBaseManager.CheckWritePermission(const Path: string): Boolean;
var
  TestFile: string;
begin
  Result := False;
  
  if not TDirectory.Exists(Path) then
    Exit;
    
  TestFile := TPath.Combine(Path, '.DeepBase_write_test');
  try
    TFile.WriteAllText(TestFile, 'test');
    TFile.Delete(TestFile);
    Result := True;
  except
    // 无写入权限
  end;
end;

function TDeepBaseManager.HealthCheck: THealthCheckResult;
begin
  Result := TDeepBaseManagerOperational.HealthCheck(FIsInitialized,
    Assigned(FConfigDB) and IsConnectionAlive(FConfigDB), FRootPath);
end;

function TDeepBaseManager.GetProjectInfo(const Key: string): string;
begin
  Result := '';
  
  if not FIsInitialized then
    Exit;
    
  TMonitor.Enter(FLock);
  try
    if not Assigned(FStorage) then
      Exit('');
    Result := FStorage.ReadProjectInfo(Key);
  finally
    TMonitor.Exit(FLock);
  end;
end;

procedure TDeepBaseManager.SetProjectInfo(const Key, Value: string);
begin
  if not FIsInitialized then
    Exit;
    
  TMonitor.Enter(FLock);
  try
    if Assigned(FStorage) then
      FStorage.UpsertProjectInfo(Key, Value);
  finally
    TMonitor.Exit(FLock);
  end;
end;

function TDeepBaseManager.GetAssetPath(const RelativePath: string): string;
begin
  if FRootPath <> '' then
    Result := TPath.Combine(TPath.Combine(FRootPath, 'assets'), RelativePath)
  else
    Result := RelativePath;
end;

procedure TDeepBaseManager.SetCurrentLanguage(const Value: string);
var
  OldValue: string;
begin
  if FCurrentLanguage <> Value then
  begin
    OldValue := FCurrentLanguage;
    FCurrentLanguage := Value;
    if Assigned(FConfig) then
      FConfig.SetConfig(SConfigKeyLanguage, Value);
    if Assigned(FI18n) then
      FI18n.CurrentLanguage := Value
    else
      DoLanguageChanged;
    DoConfigChanged('App.Language', OldValue, Value);
  end;
end;

procedure TDeepBaseManager.SetCurrentTheme(const Value: string);
var
  OldValue: string;
begin
  if FCurrentTheme <> Value then
  begin
    OldValue := FCurrentTheme;
    FCurrentTheme := Value;
    DoThemeChanged;
    DoConfigChanged('App.Theme', OldValue, Value);
  end;
end;

procedure TDeepBaseManager.DoLanguageChanged;
begin
  if Assigned(FOnLanguageChanged) then
    FOnLanguageChanged(Self);
end;

procedure TDeepBaseManager.DoThemeChanged;
begin
  if Assigned(FOnThemeChanged) then
    FOnThemeChanged(Self);
end;

procedure TDeepBaseManager.DoConfigChanged(const Key, OldValue, NewValue: string);
begin
  if Assigned(FOnConfigChanged) then
    FOnConfigChanged(Self, Key, OldValue, NewValue);
end;

procedure TDeepBaseManager.HandleConfigChanged(Sender: TObject; const Key, OldValue, NewValue: string);
begin
  // Handle log level changes at runtime
  if (Key = SConfigKeyLogLevel) and Assigned(FLogger) then
    FLogger.MinLevel := StrToLogLevel(NewValue);
  
  DoConfigChanged(Key, OldValue, NewValue);
end;

procedure TDeepBaseManager.HandleLanguageChanged(Sender: TObject);
begin
  DoLanguageChanged;
end;

procedure TDeepBaseManager.HandleThemeChanged(Sender: TObject);
begin
  DoThemeChanged;
end;

initialization
  GDeepBaseLock := TObject.Create;

finalization
  FreeAndNil(GDeepBaseManager);
  FreeAndNil(GDeepBaseLock);

end.
