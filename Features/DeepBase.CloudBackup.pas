unit DeepBase.CloudBackup;

{*******************************************************************************
  DeepBase Framework - Cloud Backup & Restore
  
  云端备份恢复模块，支持：
  - 增量备份（仅备份变更）
  - 压缩存储（ZLib/LZMA）
  - 版本管理（多版本保留）
  - 一键恢复
  - 备份加密（AES-256）
  - 自动备份调度
  
  Author: DeepBase Team
  Created: 2025-11-30
*******************************************************************************}

interface

uses
  System.SysUtils, System.Classes, System.Types, System.Generics.Collections,
  System.JSON, System.SyncObjs, System.DateUtils, System.Hash, System.NetEncoding,
  System.Net.HttpClient, System.Net.URLClient, System.Threading, System.IOUtils,
  System.Zip, DeepBase.Exceptions, DeepBase.CloudBackup.Archive;

const
  BACKUP_ID_PATTERN = DeepBase.CloudBackup.Archive.BACKUP_ID_PATTERN;

  bsIdle = DeepBase.CloudBackup.Archive.bsIdle;
  bsPreparing = DeepBase.CloudBackup.Archive.bsPreparing;
  bsCompressing = DeepBase.CloudBackup.Archive.bsCompressing;
  bsEncrypting = DeepBase.CloudBackup.Archive.bsEncrypting;
  bsUploading = DeepBase.CloudBackup.Archive.bsUploading;
  bsDownloading = DeepBase.CloudBackup.Archive.bsDownloading;
  bsDecrypting = DeepBase.CloudBackup.Archive.bsDecrypting;
  bsDecompressing = DeepBase.CloudBackup.Archive.bsDecompressing;
  bsRestoring = DeepBase.CloudBackup.Archive.bsRestoring;
  bsCompleted = DeepBase.CloudBackup.Archive.bsCompleted;
  bsError = DeepBase.CloudBackup.Archive.bsError;

  btFull = DeepBase.CloudBackup.Archive.btFull;
  btIncremental = DeepBase.CloudBackup.Archive.btIncremental;
  btDifferential = DeepBase.CloudBackup.Archive.btDifferential;

  clNone = DeepBase.CloudBackup.Archive.clNone;
  clFast = DeepBase.CloudBackup.Archive.clFast;
  clNormal = DeepBase.CloudBackup.Archive.clNormal;
  clMax = DeepBase.CloudBackup.Archive.clMax;

  stNone = DeepBase.CloudBackup.Archive.stNone;
  stHourly = DeepBase.CloudBackup.Archive.stHourly;
  stDaily = DeepBase.CloudBackup.Archive.stDaily;
  stWeekly = DeepBase.CloudBackup.Archive.stWeekly;
  stMonthly = DeepBase.CloudBackup.Archive.stMonthly;

  fctAdded = DeepBase.CloudBackup.Archive.fctAdded;
  fctModified = DeepBase.CloudBackup.Archive.fctModified;
  fctDeleted = DeepBase.CloudBackup.Archive.fctDeleted;

type
  /// <summary>Type aliases preserving 100% source compatibility (implemented in DeepBase.CloudBackup.Archive).</summary>
  TBackupStatus = DeepBase.CloudBackup.Archive.TBackupStatus;
  TBackupType = DeepBase.CloudBackup.Archive.TBackupType;
  TCompressionLevel = DeepBase.CloudBackup.Archive.TCompressionLevel;
  TScheduleType = DeepBase.CloudBackup.Archive.TScheduleType;
  TFileChangeType = DeepBase.CloudBackup.Archive.TFileChangeType;
  TBackupFileInfo = DeepBase.CloudBackup.Archive.TBackupFileInfo;
  TBackupManifest = DeepBase.CloudBackup.Archive.TBackupManifest;
  TBackupVersion = DeepBase.CloudBackup.Archive.TBackupVersion;
  TBackupProgress = DeepBase.CloudBackup.Archive.TBackupProgress;
  TBackupConfig = DeepBase.CloudBackup.Archive.TBackupConfig;
  TBackupStatistics = DeepBase.CloudBackup.Archive.TBackupStatistics;
  TBackupProgressEvent = DeepBase.CloudBackup.Archive.TBackupProgressEvent;
  TBackupCompleteEvent = DeepBase.CloudBackup.Archive.TBackupCompleteEvent;
  TRestoreCompleteEvent = DeepBase.CloudBackup.Archive.TRestoreCompleteEvent;
  TFileChangeDetector = DeepBase.CloudBackup.Archive.TFileChangeDetector;
  TBackupCompressor = DeepBase.CloudBackup.Archive.TBackupCompressor;
  TBackupEncryptor = DeepBase.CloudBackup.Archive.TBackupEncryptor;

  /// <summary>云端备份客户端</summary>
  TCloudBackupClient = class
  private
    FServiceURL: string;
    FApiKey: string;
    FBucket: string;
    FHttpClient: THTTPClient;
    FLock: TCriticalSection;
    
    function DoRequest(const AMethod, AEndpoint: string;
      ABody: TStream = nil; AHeaders: TNetHeaders = nil): IHTTPResponse;
  public
    constructor Create(const AServiceURL, AApiKey, ABucket: string);
    destructor Destroy; override;
    
    function UploadBackup(const ALocalPath, ARemoteKey: string;
      AProgressCallback: TProc<Int64, Int64> = nil): Boolean;
    function DownloadBackup(const ARemoteKey, ALocalPath: string;
      AProgressCallback: TProc<Int64, Int64> = nil): Boolean;
    function DeleteBackup(const ARemoteKey: string): Boolean;
    function ListBackups(const APrefix: string = ''): TObjectList<TBackupVersion>;
    function GetBackupInfo(const ABackupId: string): TBackupVersion;
    function BackupExists(const ARemoteKey: string): Boolean;
    
    /// <summary>
    /// 组装默认认证头与请求级附加头（T4 回归覆盖点：TNetHeaders 含 string
    /// 托管字段，只能逐元素赋值，禁止 Move 批量拷贝，暴露为静态方法供测试）。
    /// </summary>
    class function BuildRequestHeaders(const AApiKey, ABucket: string;
      AExtraHeaders: TNetHeaders): TNetHeaders; static;
    
    property ServiceURL: string read FServiceURL;
    property Bucket: string read FBucket;
  end;

  /// <summary>备份调度器</summary>
  TBackupScheduler = class
  private
    FConfig: TBackupConfig;
    FEnabled: Boolean;
    FSchedulerThread: TThread;
    FStopEvent: TEvent;
    FOnBackupTriggered: TNotifyEvent;
    FLastTriggerTime: TDateTime;
    FLock: TCriticalSection;
    
    function ShouldTrigger: Boolean;
    procedure SchedulerLoop;
  public
    constructor Create(const AConfig: TBackupConfig);
    destructor Destroy; override;
    
    procedure Start;
    procedure Stop;
    function GetNextScheduledTime: TDateTime;
    
    property Enabled: Boolean read FEnabled;
    property LastTriggerTime: TDateTime read FLastTriggerTime;
    property OnBackupTriggered: TNotifyEvent read FOnBackupTriggered write FOnBackupTriggered;
  end;

  /// <summary>云端备份管理器</summary>
  TCloudBackupManager = class
  private
    FConfig: TBackupConfig;
    FCloudClient: TCloudBackupClient;
    FChangeDetector: TFileChangeDetector;
    FCompressor: TBackupCompressor;
    FEncryptor: TBackupEncryptor;
    FScheduler: TBackupScheduler;
    FVersions: TObjectList<TBackupVersion>;
    FStatus: TBackupStatus;
    FProgress: TBackupProgress;
    FStatistics: TBackupStatistics;
    FLock: TCriticalSection;
    FBackupThread: TThread;
    FRestoreThread: TThread;
    FCancelled: Boolean;
    
    FOnProgress: TBackupProgressEvent;
    FOnBackupComplete: TBackupCompleteEvent;
    FOnRestoreComplete: TRestoreCompleteEvent;
    
    procedure DoProgress;
    procedure DoBackupComplete(Success: Boolean; const ABackupId, AErrorMsg: string);
    procedure DoRestoreComplete(Success: Boolean; const AErrorMsg: string);

    function GetBackupArchivePath(const ABackupId: string): string;
    function GetManifestPath(const ABackupId: string): string;

    /// <summary>把备份归档解析为可按 zip 读取的明文路径（B2-07 单一入口）。
    /// 加密归档解密到同根下的 tmp.zip；ATempPath 非空时调用方必须在所有出口删除。</summary>
    function PlainArchivePath(const ABackupId, AArchivePath: string;
      out ATempPath: string): string;

  protected
    // virtual: 测试子类可固定 ID，逼近"同 ID 二次备份覆盖归档"缺陷路径
    function GenerateBackupId: string; virtual;
    procedure InternalBackup(ABackupType: TBackupType; const ADescription: string);
    procedure InternalRestore(const ABackupId: string; const ATargetPath: string);

    procedure LoadVersions;
    procedure SaveVersions;
    procedure CleanupOldVersions;
    
    procedure SchedulerBackupTriggered(Sender: TObject);
  public
    constructor Create(const AConfig: TBackupConfig);
    destructor Destroy; override;
    
    // 备份操作
    procedure BackupFull(const ADescription: string = '');
    procedure BackupIncremental(const ADescription: string = '');
    procedure BackupDifferential(const ADescription: string = '');
    procedure BackupFullAsync(const ADescription: string = '');
    procedure BackupIncrementalAsync(const ADescription: string = '');
    
    // 恢复操作
    procedure Restore(const ABackupId: string; const ATargetPath: string = '');
    procedure RestoreAsync(const ABackupId: string; const ATargetPath: string = '');
    procedure RestoreLatest(const ATargetPath: string = '');
    
    // 取消操作
    procedure Cancel;
    
    // 版本管理
    function GetVersions: TObjectList<TBackupVersion>;
    function GetVersion(const ABackupId: string): TBackupVersion;
    procedure DeleteVersion(const ABackupId: string);
    procedure DeleteAllVersions;
    
    // 云端同步
    procedure SyncToCloud(const ABackupId: string);
    procedure SyncFromCloud(const ABackupId: string);
    procedure SyncAllToCloud;
    function GetCloudVersions: TObjectList<TBackupVersion>;
    
    // 验证
    function VerifyBackup(const ABackupId: string): Boolean;
    function GetBackupManifest(const ABackupId: string): TBackupManifest;
    
    // 调度
    procedure EnableScheduler;
    procedure DisableScheduler;
    function GetNextScheduledBackup: TDateTime;
    
    // ״̬
    property Status: TBackupStatus read FStatus;
    property Progress: TBackupProgress read FProgress;
    property Statistics: TBackupStatistics read FStatistics;
    property Config: TBackupConfig read FConfig write FConfig;
    
    // 事件
    property OnProgress: TBackupProgressEvent read FOnProgress write FOnProgress;
    property OnBackupComplete: TBackupCompleteEvent read FOnBackupComplete write FOnBackupComplete;
    property OnRestoreComplete: TRestoreCompleteEvent read FOnRestoreComplete write FOnRestoreComplete;
  end;

// 全局函数
function CloudBackup: TCloudBackupManager;
procedure SetCloudBackup(AManager: TCloudBackupManager);

// 辅助函数
function FormatFileSize(ABytes: Int64): string;
function FormatDuration(ASeconds: Integer): string;

// ============================================================================
// Top20 #06: ABackupId 路径遍历防御（SSOT 单一校验入口）
// 所有 ABackupId 消费点（含未来新增）必须先经 SafeBackupId 规范化再拼路径；
// 拼路径一律经 BackupFileUnderRoot（白名单 + 拼接后根前缀二次防御）。
// 云端来源 id 与本地生成 id 走同一校验，不因来源豁免。
// ============================================================================

/// <summary>备份 id 白名单：1-64 位字母/数字/'_'/'-'（时间戳与 GUID 派生 id 均在此格式内）</summary>
function IsValidBackupId(const ABackupId: string): Boolean;

/// <summary>
/// 备份 id 单一校验入口：不合规直接 raise EBackupInvalidIdException
/// （fail-closed，不返回空串让调用方自行判断）。
/// </summary>
function SafeBackupId(const ABackupId: string): string;

/// <summary>备份根前缀：GetFullPath + 尾分隔符，供根内包含性比较（调用方按 OrdinalIgnoreCase 比较）</summary>
function BackupRootPrefix(const ABackupRoot: string): string;

/// <summary>
/// 在备份根内安全拼接文件：id 经 SafeBackupId 白名单校验 →
/// GetFullPath 规范化 → 结果必须以根前缀为前缀（OrdinalIgnoreCase），否则拒绝。
/// 二次防御口径与本仓 BuildSafeDestination（归档解压侧）一致，不另造轮子。
/// </summary>
function BackupFileUnderRoot(const ABackupRoot, ABackupId, AExtension: string): string;

implementation

var
  GCloudBackup: TCloudBackupManager = nil;

function CloudBackup: TCloudBackupManager;
begin
  Result := GCloudBackup;
end;

procedure SetCloudBackup(AManager: TCloudBackupManager);
begin
  GCloudBackup := AManager;
end;

function FormatFileSize(ABytes: Int64): string;
begin
  Result := DeepBase.CloudBackup.Archive.FormatFileSize(ABytes);
end;

function FormatDuration(ASeconds: Integer): string;
begin
  Result := DeepBase.CloudBackup.Archive.FormatDuration(ASeconds);
end;

function IsValidBackupId(const ABackupId: string): Boolean;
begin
  Result := DeepBase.CloudBackup.Archive.IsValidBackupId(ABackupId);
end;

function SafeBackupId(const ABackupId: string): string;
begin
  Result := DeepBase.CloudBackup.Archive.SafeBackupId(ABackupId);
end;

function BackupRootPrefix(const ABackupRoot: string): string;
begin
  Result := DeepBase.CloudBackup.Archive.BackupRootPrefix(ABackupRoot);
end;

function BackupFileUnderRoot(const ABackupRoot, ABackupId, AExtension: string): string;
begin
  Result := DeepBase.CloudBackup.Archive.BackupFileUnderRoot(ABackupRoot, ABackupId, AExtension);
end;

{ TCloudBackupClient }

constructor TCloudBackupClient.Create(const AServiceURL, AApiKey, ABucket: string);
begin
  // FEAT-R3-006 (E-006): enforce HTTPS for the cloud service URL. The X-API-Key
  // header carries FApiKey in cleartext on every DoRequest; an http:// URL would
  // expose it to MITM. Reject at construction so no insecure client can exist.
  if not AServiceURL.ToLower.StartsWith('https://') then
    raise ECloudServiceNotConfiguredException.CreateFmt(
      'Cloud service URL must use HTTPS (got "%s"). HTTP is rejected to protect the API key in transit.',
      [AServiceURL]);
  inherited Create;
  FServiceURL := AServiceURL;
  FApiKey := AApiKey;
  FBucket := ABucket;
  FHttpClient := THTTPClient.Create;
  FHttpClient.ConnectionTimeout := 60000;
  FHttpClient.ResponseTimeout := 300000;  // 5分钟
  FLock := TCriticalSection.Create;
end;

destructor TCloudBackupClient.Destroy;
begin
  FreeAndNil(FHttpClient);
  FreeAndNil(FLock);
  inherited;
end;

function TCloudBackupClient.DoRequest(const AMethod, AEndpoint: string;
  ABody: TStream; AHeaders: TNetHeaders): IHTTPResponse;
var
  LURL: string;
  LDefaultHeaders: TNetHeaders;
begin
  LURL := FServiceURL + AEndpoint;
  LDefaultHeaders := BuildRequestHeaders(FApiKey, FBucket, AHeaders);
  
  FLock.Enter;
  try
    if AMethod = 'GET' then
      Result := FHttpClient.Get(LURL, nil, LDefaultHeaders)
    else if AMethod = 'POST' then
      Result := FHttpClient.Post(LURL, ABody, nil, LDefaultHeaders)
    else if AMethod = 'PUT' then
      Result := FHttpClient.Put(LURL, ABody, nil, LDefaultHeaders)
    else if AMethod = 'DELETE' then
      Result := FHttpClient.Delete(LURL, nil, LDefaultHeaders);
  finally
    FLock.Leave;
  end;
end;

class function TCloudBackupClient.BuildRequestHeaders(const AApiKey, ABucket: string;
  AExtraHeaders: TNetHeaders): TNetHeaders;
begin
  SetLength(Result, 2 + Length(AExtraHeaders));
  Result[0] := TNameValuePair.Create('X-API-Key', AApiKey);
  Result[1] := TNameValuePair.Create('X-Bucket', ABucket);
  // T4 FIX: 托管类型 (string 字段) 禁止使用非托管 Move 内存拷贝，防止 double-free
  for var I := 0 to High(AExtraHeaders) do
    Result[2 + I] := AExtraHeaders[I];
end;

function TCloudBackupClient.UploadBackup(const ALocalPath, ARemoteKey: string;
  AProgressCallback: TProc<Int64, Int64>): Boolean;
var
  LStream: TFileStream;
  LResponse: IHTTPResponse;
  LTotalSize: Int64;
begin
  Result := False;
  
  if not TFile.Exists(ALocalPath) then
    Exit;
    
  LStream := TFileStream.Create(ALocalPath, fmOpenRead or fmShareDenyWrite);
  try
    LTotalSize := LStream.Size;
    
    // 简化实现：实际应分块上传并支持进度回调
    LResponse := DoRequest('PUT', '/backup/' + TNetEncoding.URL.Encode(ARemoteKey), LStream);
    
    if Assigned(AProgressCallback) then
      AProgressCallback(LTotalSize, LTotalSize);
      
    Result := LResponse.StatusCode = 200;
  finally
    LStream.Free;
  end;
end;

function TCloudBackupClient.DownloadBackup(const ARemoteKey, ALocalPath: string;
  AProgressCallback: TProc<Int64, Int64>): Boolean;
var
  LResponse: IHTTPResponse;
  LStream: TFileStream;
begin
  Result := False;
  
  TDirectory.CreateDirectory(TPath.GetDirectoryName(ALocalPath));
  
  LResponse := DoRequest('GET', '/backup/' + TNetEncoding.URL.Encode(ARemoteKey), nil);
  
  if LResponse.StatusCode = 200 then
  begin
    LStream := TFileStream.Create(ALocalPath, fmCreate);
    try
      LStream.CopyFrom(LResponse.ContentStream, 0);
      
      if Assigned(AProgressCallback) then
        AProgressCallback(LStream.Size, LStream.Size);
        
      Result := True;
    finally
      LStream.Free;
    end;
  end;
end;

function TCloudBackupClient.DeleteBackup(const ARemoteKey: string): Boolean;
var
  LResponse: IHTTPResponse;
begin
  LResponse := DoRequest('DELETE', '/backup/' + TNetEncoding.URL.Encode(ARemoteKey), nil);
  Result := LResponse.StatusCode = 200;
end;

function TCloudBackupClient.ListBackups(const APrefix: string): TObjectList<TBackupVersion>;
var
  LResponse: IHTTPResponse;
  LJSON: TJSONObject;
  LItems: TJSONArray;
  I: Integer;
begin
  Result := TObjectList<TBackupVersion>.Create(True);
  
  LResponse := DoRequest('GET', '/backups?prefix=' + TNetEncoding.URL.Encode(APrefix), nil);
  
  if LResponse.StatusCode = 200 then
  begin
    LJSON := TJSONObject.ParseJSONValue(LResponse.ContentAsString) as TJSONObject;
    try
      if Assigned(LJSON) then
      begin
        LItems := LJSON.GetValue<TJSONArray>('items');
        if Assigned(LItems) then
          for I := 0 to LItems.Count - 1 do
            Result.Add(TBackupVersion.FromJSON(LItems.Items[I] as TJSONObject));
      end;
    finally
      LJSON.Free;
    end;
  end;
end;

function TCloudBackupClient.GetBackupInfo(const ABackupId: string): TBackupVersion;
var
  LResponse: IHTTPResponse;
  LJSON: TJSONObject;
begin
  Result := nil;
  
  LResponse := DoRequest('GET', '/backup/' + TNetEncoding.URL.Encode(ABackupId) + '/info', nil);
  
  if LResponse.StatusCode = 200 then
  begin
    LJSON := TJSONObject.ParseJSONValue(LResponse.ContentAsString) as TJSONObject;
    try
      if Assigned(LJSON) then
        Result := TBackupVersion.FromJSON(LJSON);
    finally
      LJSON.Free;
    end;
  end;
end;

function TCloudBackupClient.BackupExists(const ARemoteKey: string): Boolean;
var
  LResponse: IHTTPResponse;
begin
  LResponse := DoRequest('GET', '/backup/' + TNetEncoding.URL.Encode(ARemoteKey) + '/exists', nil);
  Result := LResponse.StatusCode = 200;
end;

{ TBackupScheduler }

constructor TBackupScheduler.Create(const AConfig: TBackupConfig);
begin
  inherited Create;
  FConfig := AConfig;
  FEnabled := False;
  FLastTriggerTime := 0;
  FLock := TCriticalSection.Create;
  FStopEvent := TEvent.Create(nil, True, False, '');
end;

destructor TBackupScheduler.Destroy;
begin
  Stop;
  FreeAndNil(FStopEvent);
  FreeAndNil(FLock);
  inherited;
end;

function TBackupScheduler.ShouldTrigger: Boolean;
var
  LNow: TDateTime;
  LNextTime: TDateTime;
begin
  Result := False;
  
  if FConfig.ScheduleType = stNone then
    Exit;
    
  LNow := Now;
  LNextTime := GetNextScheduledTime;
  
  // 检查是否到达调度时间
  if (LNextTime <= LNow) and
     ((FLastTriggerTime = 0) or (MinutesBetween(LNow, FLastTriggerTime) > 1)) then
  begin
    Result := True;
    FLastTriggerTime := LNow;
  end;
end;

procedure TBackupScheduler.SchedulerLoop;
begin
  while not TThread.CurrentThread.CheckTerminated and FEnabled do
  begin
    if Assigned(FStopEvent) and (FStopEvent.WaitFor(60000) <> wrTimeout) then
      Break;

    if TThread.CurrentThread.CheckTerminated or not FEnabled then
      Break;

    if ShouldTrigger then
    begin
      if Assigned(FOnBackupTriggered) then
        FOnBackupTriggered(Self);
    end;
  end;
end;

procedure TBackupScheduler.Start;
begin
  if FEnabled then
    Exit;

  FEnabled := True;
  if Assigned(FStopEvent) then
    FStopEvent.ResetEvent;
  FSchedulerThread := TThread.CreateAnonymousThread(SchedulerLoop);
  FSchedulerThread.FreeOnTerminate := False;
  FSchedulerThread.Start;
end;

procedure TBackupScheduler.Stop;
var
  LThread: TThread;
begin
  FEnabled := False;
  if Assigned(FStopEvent) then
    FStopEvent.SetEvent;

  LThread := FSchedulerThread;
  FSchedulerThread := nil;
  if Assigned(LThread) then
  begin
    LThread.Terminate;
    LThread.WaitFor;
    LThread.Free;
  end;
end;

function TBackupScheduler.GetNextScheduledTime: TDateTime;
var
  LNow: TDateTime;
  LDate: TDate;
  LNextDate: TDate;
begin
  LNow := Now;
  LDate := DateOf(LNow);
  
  case FConfig.ScheduleType of
    stHourly:
      begin
        Result := IncHour(Trunc(LNow), HourOf(LNow) + 1);
        Result := Result + TimeOf(FConfig.ScheduleTime);
      end;
      
    stDaily:
      begin
        Result := LDate + TimeOf(FConfig.ScheduleTime);
        if Result <= LNow then
          Result := IncDay(Result, 1);
      end;
      
    stWeekly:
      begin
        LNextDate := LDate;
        while DayOfTheWeek(LNextDate) <> FConfig.ScheduleDayOfWeek do
          LNextDate := IncDay(LNextDate, 1);
        Result := LNextDate + TimeOf(FConfig.ScheduleTime);
        if Result <= LNow then
          Result := IncDay(Result, 7);
      end;
      
    stMonthly:
      begin
        LNextDate := EncodeDate(YearOf(LDate), MonthOf(LDate), FConfig.ScheduleDayOfMonth);
        Result := LNextDate + TimeOf(FConfig.ScheduleTime);
        if Result <= LNow then
          Result := IncMonth(Result, 1);
      end;
  else
    Result := 0;
  end;
end;

{ TCloudBackupManager }

constructor TCloudBackupManager.Create(const AConfig: TBackupConfig);
begin
  inherited Create;
  FConfig := AConfig;
  
  if (FConfig.CloudServiceURL <> '') and (FConfig.CloudApiKey <> '') then
    FCloudClient := TCloudBackupClient.Create(
      FConfig.CloudServiceURL, FConfig.CloudApiKey, FConfig.CloudBucket)
  else
    FCloudClient := nil;
    
  FChangeDetector := nil;  // 按需创建
  FCompressor := TBackupCompressor.Create(FConfig.CompressionLevel);
  
  if FConfig.EnableEncryption and (FConfig.EncryptionKey <> '') then
    FEncryptor := TBackupEncryptor.Create(FConfig.EncryptionKey)
  else
    FEncryptor := nil;
    
  FScheduler := TBackupScheduler.Create(FConfig);
  FScheduler.OnBackupTriggered := SchedulerBackupTriggered;
  
  FVersions := TObjectList<TBackupVersion>.Create(True);
  FStatus := bsIdle;
  FLock := TCriticalSection.Create;
  FCancelled := False;
  FStatistics.Reset;
  
  // 确保备份目录存在
  if FConfig.LocalBackupPath <> '' then
    TDirectory.CreateDirectory(FConfig.LocalBackupPath);
    
  LoadVersions;
end;

destructor TCloudBackupManager.Destroy;
begin
  Cancel;
  FreeAndNil(FScheduler);
  FreeAndNil(FVersions);
  FreeAndNil(FEncryptor);
  FreeAndNil(FCompressor);
  FreeAndNil(FChangeDetector);
  FreeAndNil(FCloudClient);
  FreeAndNil(FLock);
  inherited;
end;

procedure TCloudBackupManager.DoProgress;
begin
  if Assigned(FOnProgress) then
    FOnProgress(Self, FProgress);
end;

procedure TCloudBackupManager.DoBackupComplete(Success: Boolean;
  const ABackupId, AErrorMsg: string);
begin
  if Assigned(FOnBackupComplete) then
    FOnBackupComplete(Self, Success, ABackupId, AErrorMsg);
end;

procedure TCloudBackupManager.DoRestoreComplete(Success: Boolean;
  const AErrorMsg: string);
begin
  if Assigned(FOnRestoreComplete) then
    FOnRestoreComplete(Self, Success, AErrorMsg);
end;

function TCloudBackupManager.GenerateBackupId: string;
begin
  Result := FormatDateTime('yyyymmdd_hhnnss', Now) + '_' +
            Copy(THashMD5.GetHashString(FormatDateTime('yyyymmddhhnnsszzz', Now)), 1, 8);
end;

function TCloudBackupManager.GetBackupArchivePath(const ABackupId: string): string;
begin
  if FConfig.EnableEncryption then
    Result := BackupFileUnderRoot(FConfig.LocalBackupPath, ABackupId, 'zip.enc')
  else
    Result := BackupFileUnderRoot(FConfig.LocalBackupPath, ABackupId, 'zip');
end;

function TCloudBackupManager.PlainArchivePath(const ABackupId, AArchivePath: string;
  out ATempPath: string): string;
var
  LTemp: string;
begin
  // 加密归档不能直接交给 TZipFile（B2-07）：所有"按 zip 读备份"的消费点
  // （VerifyBackup / InternalRestore）必须先经本函数得到明文路径。
  // ATempPath 非空即表示返回值是本次新建的临时明文，所有权移交调用方删除。
  ATempPath := '';
  if not (Assigned(FEncryptor) and AArchivePath.EndsWith('.enc')) then
    Exit(AArchivePath);

  LTemp := BackupFileUnderRoot(FConfig.LocalBackupPath, ABackupId, 'tmp.zip');
  try
    FEncryptor.DecryptFile(AArchivePath, LTemp);
  except
    // DecryptFile 先 fmCreate 落地再校验 MAC：损坏/口令不符时磁盘上已留半空文件。
    // 判定要求"不留半开临时文件"，故在抛错前就地清掉。
    if TFile.Exists(LTemp) then
      TFile.Delete(LTemp);
    raise;
  end;

  ATempPath := LTemp;
  Result := LTemp;
end;

function TCloudBackupManager.GetManifestPath(const ABackupId: string): string;
begin
  Result := BackupFileUnderRoot(FConfig.LocalBackupPath, ABackupId, 'manifest.json');
end;

procedure TCloudBackupManager.InternalBackup(ABackupType: TBackupType;
  const ADescription: string);
var
  LBackupId: string;
  LManifest: TBackupManifest;
  LFiles: TList<TBackupFileInfo>;
  LArchivePath, LTempPath: string;
  LStartTime: TDateTime;
  LVersion: TBackupVersion;
  I: Integer;
begin
  LStartTime := Now;
  LBackupId := GenerateBackupId;
  FCancelled := False;
  
  FStatus := bsPreparing;
  FProgress.Status := bsPreparing;
  FProgress.ErrorMessage := '';
  DoProgress;
  
  try
    // B2-07 fail-closed：EnableEncryption 决定归档取 .enc 扩展名，但只有同时配了
    // EncryptionKey 才存在加密器。请求加密却无密钥时旧行为是写出明文并挂上 .enc
    // 后缀（伪密文），故拒绝产出归档，而不是留下"看起来已加密"的现场。
    if FConfig.EnableEncryption and not Assigned(FEncryptor) then
      raise EBackupException.Create(
        'Encryption requested but no encryption key configured; backup refused');

    // 创建清单
    LManifest := TBackupManifest.Create;
    try
      LManifest.BackupId := LBackupId;
      LManifest.BackupType := ABackupType;
      LManifest.CreatedAt := Now;
      LManifest.Description := ADescription;
      
      // 获取要备份的文件
      if Length(FConfig.SourcePaths) > 0 then
        LManifest.BasePath := FConfig.SourcePaths[0];
        
      // 初始化变更检测器
      if not Assigned(FChangeDetector) and (LManifest.BasePath <> '') then
        FChangeDetector := TFileChangeDetector.Create(LManifest.BasePath);
        
      // 根据备份类型获取文件列表
      case ABackupType of
        btFull:
          begin
            if Assigned(FChangeDetector) then
            begin
              FChangeDetector.TakeSnapshot(FConfig.IncludePatterns, FConfig.ExcludePatterns);
              FChangeDetector.SaveSnapshot(LManifest);
            end;
          end;
          
        btIncremental, btDifferential:
          begin
            if Assigned(FChangeDetector) then
            begin
              // 加载上一次的快照
              if FVersions.Count > 0 then
              begin
                var LLastManifest := TBackupManifest.LoadFromFile(
                  GetManifestPath(FVersions[FVersions.Count - 1].BackupId));
                try
                  FChangeDetector.LoadSnapshot(LLastManifest);
                  LManifest.ParentBackupId := LLastManifest.BackupId;
                finally
                  LLastManifest.Free;
                end;
              end;
              
              // 检测变更
              LFiles := FChangeDetector.DetectChanges(
                FConfig.IncludePatterns, FConfig.ExcludePatterns);
              try
                for I := 0 to LFiles.Count - 1 do
                  LManifest.AddFile(LFiles[I]);
              finally
                LFiles.Free;
              end;
            end;
          end;
      end;
      
      if FCancelled then
        raise EBackupCancelledException.Create('Backup cancelled');
        
      FProgress.TotalFiles := LManifest.FileCount;
      FProgress.TotalBytes := LManifest.TotalSize;
      
      // 压缩
      FStatus := bsCompressing;
      FProgress.Status := bsCompressing;
      DoProgress;
      
      LTempPath := TPath.Combine(FConfig.LocalBackupPath, LBackupId + '.tmp.zip');
      FCompressor.CreateArchive(LTempPath, LManifest.Files, LManifest.BasePath,
        procedure(ACurrent, ATotal: Integer)
        begin
          FProgress.ProcessedFiles := ACurrent;
          DoProgress;
        end);
        
      if FCancelled then
      begin
        TFile.Delete(LTempPath);
        raise EBackupCancelledException.Create('Backup cancelled');
      end;
      
      LArchivePath := GetBackupArchivePath(LBackupId);
      
      // 加密（如果启用）
      if Assigned(FEncryptor) then
      begin
        FStatus := bsEncrypting;
        FProgress.Status := bsEncrypting;
        DoProgress;
        
        FEncryptor.EncryptFile(LTempPath, LArchivePath);
        TFile.Delete(LTempPath);
      end
      else
      begin
        LArchivePath := GetBackupArchivePath(LBackupId);
        // R7-P1: TFile.Move refuses to replace an existing destination
        // (ERROR_ALREADY_EXISTS), so a second backup that reuses the same
        // LBackupId would fail outright. Retire any stale archive first,
        // matching the delete-then-move guard used by Guardian/HealthSignal.
        if TFile.Exists(LArchivePath) then
          TFile.Delete(LArchivePath);
        TFile.Move(LTempPath, LArchivePath);
      end;
      
      // 更新清单中的压缩大小
      LManifest.CompressedSize := TFile.GetSize(LArchivePath);
      
      // 保存清单
      LManifest.SaveToFile(GetManifestPath(LBackupId));
      
      // 创建版本记录
      LVersion := TBackupVersion.Create;
      LVersion.BackupId := LBackupId;
      LVersion.BackupType := ABackupType;
      LVersion.CreatedAt := LManifest.CreatedAt;
      LVersion.FileCount := LManifest.FileCount;
      LVersion.TotalSize := LManifest.TotalSize;
      LVersion.CompressedSize := LManifest.CompressedSize;
      LVersion.Description := ADescription;
      LVersion.IsLocal := True;
      LVersion.IsCloud := False;
      LVersion.ParentBackupId := LManifest.ParentBackupId;
      
      FVersions.Add(LVersion);
      SaveVersions;
      
      // 清理旧版本
      CleanupOldVersions;
      
      // 更新统计
      Inc(FStatistics.TotalBackups);
      Inc(FStatistics.SuccessfulBackups);
      FStatistics.TotalBytesBackedUp := FStatistics.TotalBytesBackedUp + LManifest.TotalSize;
      FStatistics.LastBackupTime := Now;
      
      var LDuration := SecondsBetween(Now, LStartTime);
      if FStatistics.TotalBackups > 1 then
        FStatistics.AverageBackupDurationSec :=
          (FStatistics.AverageBackupDurationSec * (FStatistics.TotalBackups - 1) + LDuration) /
          FStatistics.TotalBackups
      else
        FStatistics.AverageBackupDurationSec := LDuration;
      
      FStatus := bsCompleted;
      FProgress.Status := bsCompleted;
      DoBackupComplete(True, LBackupId, '');
      
    finally
      LManifest.Free;
    end;
    
  except
    on E: Exception do
    begin
      FStatus := bsError;
      FProgress.Status := bsError;
      FProgress.ErrorMessage := E.Message;
      Inc(FStatistics.TotalBackups);
      Inc(FStatistics.FailedBackups);
      DoBackupComplete(False, '', E.Message);
    end;
  end;
  
  FStatus := bsIdle;
end;

procedure TCloudBackupManager.InternalRestore(const ABackupId: string;
  const ATargetPath: string);
var
  LArchivePath, LPlainPath, LTempPath, LDestPath: string;
  LManifest: TBackupManifest;
begin
  FCancelled := False;
  
  FStatus := bsPreparing;
  FProgress.Status := bsPreparing;
  FProgress.ErrorMessage := '';
  DoProgress;
  
  try
    LArchivePath := GetBackupArchivePath(ABackupId);
    
    if not TFile.Exists(LArchivePath) then
      raise EBackupFileNotFoundException.CreateFmt('Backup file not found: %s', [LArchivePath]);
      
    // Top20 #15 FIX: 恢复链前置校验完整性与清单哈希，校验未过立即阻断恢复
    if not VerifyBackup(ABackupId) then
      raise EBackupException.CreateFmt('Backup archive integrity verification failed: %s', [ABackupId]);
      
    // 加载清单
    LManifest := TBackupManifest.LoadFromFile(GetManifestPath(ABackupId));
    try
      FProgress.TotalFiles := LManifest.FileCount;
      FProgress.TotalBytes := LManifest.TotalSize;
      
      // 确定目标路径
      if ATargetPath <> '' then
        LDestPath := ATargetPath
      else
        LDestPath := LManifest.BasePath;
        
      TDirectory.CreateDirectory(LDestPath);
      
      // 解密（B2-07：与 VerifyBackup 共用同一明文解析入口，不再各写一份）
      if Assigned(FEncryptor) and LArchivePath.EndsWith('.enc') then
      begin
        FStatus := bsDecrypting;
        FProgress.Status := bsDecrypting;
        DoProgress;
      end;

      LPlainPath := PlainArchivePath(ABackupId, LArchivePath, LTempPath);

      try
        if FCancelled then
          raise EBackupCancelledException.Create('Restore cancelled');

        // 解压
        FStatus := bsDecompressing;
        FProgress.Status := bsDecompressing;
        DoProgress;

        FStatus := bsRestoring;
        FProgress.Status := bsRestoring;
        DoProgress;

        FCompressor.ExtractArchive(LPlainPath, LDestPath,
          procedure(ACurrent, ATotal: Integer)
          begin
            FProgress.ProcessedFiles := ACurrent;
            DoProgress;
          end);

        // 更新统计
        FStatistics.TotalBytesRestored := FStatistics.TotalBytesRestored + LManifest.TotalSize;
        FStatistics.LastRestoreTime := Now;

        FStatus := bsCompleted;
        FProgress.Status := bsCompleted;
        DoRestoreComplete(True, '');
      finally
        // 旧实现只在成功路径删临时明文，解压抛错即把解密后的原文留在备份根下
        if LTempPath <> '' then
          TFile.Delete(LTempPath);
      end;

    finally
      LManifest.Free;
    end;
    
  except
    on E: Exception do
    begin
      FStatus := bsError;
      FProgress.Status := bsError;
      FProgress.ErrorMessage := E.Message;
      DoRestoreComplete(False, E.Message);
    end;
  end;
  
  FStatus := bsIdle;
end;

procedure TCloudBackupManager.LoadVersions;
var
  LVersionsPath: string;
  LContent: string;
  LJSON: TJSONArray;
  LVersion: TBackupVersion;
  I: Integer;
begin
  LVersionsPath := TPath.Combine(FConfig.LocalBackupPath, 'versions.json');
  
  if not TFile.Exists(LVersionsPath) then
    Exit;
    
  LContent := TFile.ReadAllText(LVersionsPath, TEncoding.UTF8);
  LJSON := TJSONObject.ParseJSONValue(LContent) as TJSONArray;
  try
    if Assigned(LJSON) then
      for I := 0 to LJSON.Count - 1 do
      begin
        LVersion := TBackupVersion.FromJSON(LJSON.Items[I] as TJSONObject);
        // Top20 #06: versions.json 可被本地篡改或历史投毒写入，载入即白名单校验（fail-closed）
        SafeBackupId(LVersion.BackupId);
        FVersions.Add(LVersion);
      end;
  finally
    LJSON.Free;
  end;
end;

procedure TCloudBackupManager.SaveVersions;
var
  LVersionsPath: string;
  LJSON: TJSONArray;
  I: Integer;
begin
  LVersionsPath := TPath.Combine(FConfig.LocalBackupPath, 'versions.json');
  
  LJSON := TJSONArray.Create;
  try
    for I := 0 to FVersions.Count - 1 do
      LJSON.Add(FVersions[I].ToJSON);
      
    TFile.WriteAllText(LVersionsPath, LJSON.ToJSON, TEncoding.UTF8);
  finally
    LJSON.Free;
  end;
end;

procedure TCloudBackupManager.CleanupOldVersions;
var
  LVersion: TBackupVersion;
begin
  // 保留指定数量的版本
  while FVersions.Count > FConfig.MaxVersionsToKeep do
  begin
    LVersion := FVersions[0];
    
    // 删除备份文件
    if TFile.Exists(GetBackupArchivePath(LVersion.BackupId)) then
      TFile.Delete(GetBackupArchivePath(LVersion.BackupId));
    if TFile.Exists(GetManifestPath(LVersion.BackupId)) then
      TFile.Delete(GetManifestPath(LVersion.BackupId));
      
    FVersions.Delete(0);
  end;
  
  SaveVersions;
end;

procedure TCloudBackupManager.SchedulerBackupTriggered(Sender: TObject);
begin
  // 调度器触发的备份使用增量备份
  if FVersions.Count = 0 then
    BackupFullAsync('Scheduled full backup')
  else
    BackupIncrementalAsync('Scheduled incremental backup');
end;

procedure TCloudBackupManager.BackupFull(const ADescription: string);
begin
  if FStatus <> bsIdle then
    raise EBackupInProgressException.Create('Backup operation in progress');
    
  FLock.Enter;
  try
    InternalBackup(btFull, ADescription);
  finally
    FLock.Leave;
  end;
end;

procedure TCloudBackupManager.BackupIncremental(const ADescription: string);
begin
  if FStatus <> bsIdle then
    raise EBackupInProgressException.Create('Backup operation in progress');
    
  // 如果没有之前的备份，执行全量备份
  if FVersions.Count = 0 then
  begin
    BackupFull(ADescription);
    Exit;
  end;
  
  FLock.Enter;
  try
    InternalBackup(btIncremental, ADescription);
  finally
    FLock.Leave;
  end;
end;

procedure TCloudBackupManager.BackupDifferential(const ADescription: string);
begin
  if FStatus <> bsIdle then
    raise EBackupInProgressException.Create('Backup operation in progress');
    
  if FVersions.Count = 0 then
  begin
    BackupFull(ADescription);
    Exit;
  end;
  
  FLock.Enter;
  try
    InternalBackup(btDifferential, ADescription);
  finally
    FLock.Leave;
  end;
end;

procedure TCloudBackupManager.BackupFullAsync(const ADescription: string);
begin
  if FStatus <> bsIdle then
    raise EBackupInProgressException.Create('Backup operation in progress');
    
  FBackupThread := TThread.CreateAnonymousThread(
    procedure
    begin
      FLock.Enter;
      try
        InternalBackup(btFull, ADescription);
      finally
        FLock.Leave;
      end;
    end);
  FBackupThread.FreeOnTerminate := False;
  FBackupThread.Start;
end;

procedure TCloudBackupManager.BackupIncrementalAsync(const ADescription: string);
begin
  if FStatus <> bsIdle then
    raise EBackupInProgressException.Create('Backup operation in progress');
    
  if FVersions.Count = 0 then
  begin
    BackupFullAsync(ADescription);
    Exit;
  end;
  
  FBackupThread := TThread.CreateAnonymousThread(
    procedure
    begin
      FLock.Enter;
      try
        InternalBackup(btIncremental, ADescription);
      finally
        FLock.Leave;
      end;
    end);
  FBackupThread.FreeOnTerminate := False;
  FBackupThread.Start;
end;

procedure TCloudBackupManager.Restore(const ABackupId: string;
  const ATargetPath: string);
begin
  if FStatus <> bsIdle then
    raise EOperationInProgressException.Create('Operation in progress');
    
  FLock.Enter;
  try
    InternalRestore(ABackupId, ATargetPath);
  finally
    FLock.Leave;
  end;
end;

procedure TCloudBackupManager.RestoreAsync(const ABackupId: string;
  const ATargetPath: string);
begin
  if FStatus <> bsIdle then
    raise EOperationInProgressException.Create('Operation in progress');
    
  FRestoreThread := TThread.CreateAnonymousThread(
    procedure
    begin
      FLock.Enter;
      try
        InternalRestore(ABackupId, ATargetPath);
      finally
        FLock.Leave;
      end;
    end);
  FRestoreThread.FreeOnTerminate := False;
  FRestoreThread.Start;
end;

procedure TCloudBackupManager.RestoreLatest(const ATargetPath: string);
begin
  if FVersions.Count = 0 then
    raise EBackupFileNotFoundException.Create('No available backups');
    
  Restore(FVersions[FVersions.Count - 1].BackupId, ATargetPath);
end;

procedure TCloudBackupManager.Cancel;
var
  LBackupThread: TThread;
  LRestoreThread: TThread;
begin
  FCancelled := True;

  LBackupThread := FBackupThread;
  FBackupThread := nil;
  if Assigned(LBackupThread) then
  begin
    LBackupThread.Terminate;
    LBackupThread.WaitFor;
    LBackupThread.Free;
  end;

  LRestoreThread := FRestoreThread;
  FRestoreThread := nil;
  if Assigned(LRestoreThread) then
  begin
    LRestoreThread.Terminate;
    LRestoreThread.WaitFor;
    LRestoreThread.Free;
  end;
end;

function TCloudBackupManager.GetVersions: TObjectList<TBackupVersion>;
begin
  Result := FVersions;
end;

function TCloudBackupManager.GetVersion(const ABackupId: string): TBackupVersion;
var
  I: Integer;
begin
  Result := nil;
  for I := 0 to FVersions.Count - 1 do
    if FVersions[I].BackupId = ABackupId then
      Exit(FVersions[I]);
end;

procedure TCloudBackupManager.DeleteVersion(const ABackupId: string);
var
  I: Integer;
begin
  for I := FVersions.Count - 1 downto 0 do
  begin
    if FVersions[I].BackupId = ABackupId then
    begin
      // 删除文件
      if TFile.Exists(GetBackupArchivePath(ABackupId)) then
        TFile.Delete(GetBackupArchivePath(ABackupId));
      if TFile.Exists(GetManifestPath(ABackupId)) then
        TFile.Delete(GetManifestPath(ABackupId));
        
      FVersions.Delete(I);
      SaveVersions;
      Break;
    end;
  end;
end;

procedure TCloudBackupManager.DeleteAllVersions;
var
  I: Integer;
begin
  for I := FVersions.Count - 1 downto 0 do
  begin
    if TFile.Exists(GetBackupArchivePath(FVersions[I].BackupId)) then
      TFile.Delete(GetBackupArchivePath(FVersions[I].BackupId));
    if TFile.Exists(GetManifestPath(FVersions[I].BackupId)) then
      TFile.Delete(GetManifestPath(FVersions[I].BackupId));
  end;
  
  FVersions.Clear;
  SaveVersions;
end;

procedure TCloudBackupManager.SyncToCloud(const ABackupId: string);
var
  LVersion: TBackupVersion;
  LArchivePath: string;
begin
  if not Assigned(FCloudClient) then
    raise ECloudServiceNotConfiguredException.Create('Cloud service not configured');
    
  LVersion := GetVersion(ABackupId);
  if not Assigned(LVersion) then
    raise EBackupFileNotFoundException.CreateFmt('Backup version not found: %s', [ABackupId]);
    
  LArchivePath := GetBackupArchivePath(ABackupId);
  if not TFile.Exists(LArchivePath) then
    raise EBackupFileNotFoundException.Create('Local backup file not found');
    
  FStatus := bsUploading;
  FProgress.Status := bsUploading;
  DoProgress;
  
  try
    if FCloudClient.UploadBackup(LArchivePath, ABackupId,
      procedure(AProcessed, ATotal: Int64)
      begin
        FProgress.ProcessedBytes := AProcessed;
        FProgress.TotalBytes := ATotal;
        DoProgress;
      end) then
    begin
      LVersion.IsCloud := True;
      SaveVersions;
    end
    else
      raise EBackupTransferException.Create('Upload failed');
  finally
    FStatus := bsIdle;
  end;
end;

procedure TCloudBackupManager.SyncFromCloud(const ABackupId: string);
var
  LArchivePath: string;
  LVersion: TBackupVersion;
begin
  // Top20 #06: 云端 id 与本地 id 同源同校验——入口先于任何网络/落盘动作拒绝非法 id
  // （服务器被攻陷或 MITM 投毒清单时，恶意 id 在此即 fail-closed）
  LArchivePath := GetBackupArchivePath(ABackupId);

  if not Assigned(FCloudClient) then
    raise ECloudServiceNotConfiguredException.Create('Cloud service not configured');
  
  FStatus := bsDownloading;
  FProgress.Status := bsDownloading;
  DoProgress;
  
  try
    if FCloudClient.DownloadBackup(ABackupId, LArchivePath,
      procedure(AProcessed, ATotal: Int64)
      begin
        FProgress.ProcessedBytes := AProcessed;
        FProgress.TotalBytes := ATotal;
        DoProgress;
      end) then
    begin
      // 更新或创建版本记录
      LVersion := GetVersion(ABackupId);
      if not Assigned(LVersion) then
      begin
        LVersion := FCloudClient.GetBackupInfo(ABackupId);
        if Assigned(LVersion) then
          FVersions.Add(LVersion);
      end;
      
      if Assigned(LVersion) then
      begin
        LVersion.IsLocal := True;
        SaveVersions;
      end;
    end
    else
      raise EBackupTransferException.Create('Download failed');
  finally
    FStatus := bsIdle;
  end;
end;

procedure TCloudBackupManager.SyncAllToCloud;
var
  I: Integer;
begin
  for I := 0 to FVersions.Count - 1 do
  begin
    if FVersions[I].IsLocal and not FVersions[I].IsCloud then
      SyncToCloud(FVersions[I].BackupId);
  end;
end;

function TCloudBackupManager.GetCloudVersions: TObjectList<TBackupVersion>;
begin
  if not Assigned(FCloudClient) then
    raise ECloudServiceNotConfiguredException.Create('Cloud service not configured');
    
  Result := FCloudClient.ListBackups;
end;

function TCloudBackupManager.VerifyBackup(const ABackupId: string): Boolean;
var
  LArchivePath: string;
  LPlainPath: string;
  LTempPath: string;
  LManifest: TBackupManifest;
  LZip: TZipFile;
  LManifestPaths: TDictionary<string, TBackupFileInfo>;
  LFileInfo: TBackupFileInfo;
  LStream: TStream;
  LLocalHeader: TZipHeader;
  LEntryHash: string;
  I: Integer;
  LEntryName: string;
  LVerifiedCount: Integer;
begin
  Result := False;

  LArchivePath := GetBackupArchivePath(ABackupId);
  if not TFile.Exists(LArchivePath) then
    Exit;

  if not TFile.Exists(GetManifestPath(ABackupId)) then
    Exit;

  try
    // B2-07: 加密归档必须先解密再开 zip，旧实现直接把 .zip.enc 交给 TZipFile，
    // 加密备份的完整性校验在启用加密时必然失败。临时明文由 finally 统一回收。
    LPlainPath := PlainArchivePath(ABackupId, LArchivePath, LTempPath);
    try
      LManifest := TBackupManifest.LoadFromFile(GetManifestPath(ABackupId));
      try
        LZip := TZipFile.Create;
        try
          LZip.Open(LPlainPath, zmRead);
          try
            // File count must match manifest
            if LZip.FileCount <> LManifest.FileCount then
              Exit;

            // Build lookup from manifest relative paths to file info
            LManifestPaths := TDictionary<string, TBackupFileInfo>.Create(LManifest.Files.Count);
            try
              for LFileInfo in LManifest.Files do
                LManifestPaths.Add(LFileInfo.RelativePath.Replace('\', '/'), LFileInfo);

              LVerifiedCount := 0;

              // Verify each zip entry against manifest checksum
              for I := 0 to LZip.FileCount - 1 do
              begin
                LEntryName := LZip.FileName[I].Replace('\', '/');

                // Every archive entry must exist in manifest
                if not LManifestPaths.TryGetValue(LEntryName, LFileInfo) then
                  Exit;

                // Verify SHA256 of entry content
                if LFileInfo.Checksum <> '' then
                begin
                  LZip.Read(I, LStream, LLocalHeader);
                  try
                    LStream.Position := 0;
                    LEntryHash := THashSHA2.GetHashString(LStream);
                  finally
                    LStream.Free;
                  end;

                  if not SameText(LEntryHash, LFileInfo.Checksum) then
                    Exit;
                end;

                Inc(LVerifiedCount);
              end;

              // All manifest entries must have been found in archive
              Result := LVerifiedCount = LManifestPaths.Count;
            finally
              LManifestPaths.Free;
            end;
          finally
            LZip.Close;
          end;
        finally
          LZip.Free;
        end;
      finally
        LManifest.Free;
      end;
    finally
      if LTempPath <> '' then
        TFile.Delete(LTempPath);
    end;
  except
    Result := False;
  end;
end;

function TCloudBackupManager.GetBackupManifest(const ABackupId: string): TBackupManifest;
begin
  Result := TBackupManifest.LoadFromFile(GetManifestPath(ABackupId));
end;

procedure TCloudBackupManager.EnableScheduler;
begin
  FScheduler.Start;
end;

procedure TCloudBackupManager.DisableScheduler;
begin
  FScheduler.Stop;
end;

function TCloudBackupManager.GetNextScheduledBackup: TDateTime;
begin
  Result := FScheduler.GetNextScheduledTime;
end;

end.
