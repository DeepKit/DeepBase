unit DeepBase.Feedback;

{*******************************************************************************
  DeepBase Framework - User Feedback System
  
  用户反馈收集系统，支持：
  - 反馈提交（Bug/功能建议/问题）
  - 附件和日志自动收集
  - 系统信息采集
  - 反馈追踪和状态更新
  - 用户通知中心
  - 离线反馈队列
  
  Author: DeepBase Team
  Created: 2025-11-30
*******************************************************************************}

interface

uses
  System.SysUtils, System.Classes, System.Types, System.Generics.Collections,
  System.JSON, System.SyncObjs, System.DateUtils, System.Hash, System.NetEncoding,
  System.Net.HttpClient, System.Net.URLClient, System.Threading, System.IOUtils,
  System.Zip, DeepBase.ManagedWorker;

type
  /// <summary>反馈类型</summary>
  TFeedbackType = (
    ftBug,            // Bug报告
    ftFeature,        // 功能建议
    ftQuestion,       // 问题咨询
    ftImprovement,    // 改进建议
    ftCrash,          // 崩溃报告
    ftPerformance,    // 性能问题
    ftOther           // 其他
  );

  /// <summary>反馈优先级</summary>
  TFeedbackPriority = (
    fpLow,            // 低
    fpNormal,         // 普通
    fpHigh,           // 高
    fpCritical        // 紧急
  );

  /// <summary>反馈状态</summary>
  TFeedbackStatus = (
    fsNew,            // 新建
    fsPending,        // 待处理
    fsInProgress,     // 处理中
    fsResolved,       // 已解决
    fsClosed,         // 已关闭
    fsRejected        // 已拒绝
  );

  /// <summary>通知类型</summary>
  TNotificationType = (
    ntStatusChange,   // 状态变更
    ntComment,        // 新评论
    ntAssignment,     // 被指派
    ntResolution,     // 已解决
    ntAnnouncement,   // 公告
    ntReminder        // 提醒
  );

  /// <summary>附件信息</summary>
  TAttachmentInfo = record
    Id: string;
    FileName: string;
    FileSize: Int64;
    MimeType: string;
    LocalPath: string;
    RemoteURL: string;
    UploadedAt: TDateTime;
    class function Create(const AFileName, ALocalPath: string): TAttachmentInfo; static;
    function ToJSON: TJSONObject;
    class function FromJSON(AJSON: TJSONObject): TAttachmentInfo; static;
  end;

  /// <summary>系统信息</summary>
  TSystemInfo = record
    OSName: string;
    OSVersion: string;
    OSArchitecture: string;
    CPUName: string;
    CPUCores: Integer;
    RAMTotalMB: Integer;
    RAMFreeMB: Integer;
    DiskTotalMB: Integer;
    DiskFreeMB: Integer;
    ScreenWidth: Integer;
    ScreenHeight: Integer;
    AppVersion: string;
    AppBuildDate: string;
    DelphiVersion: string;
    UserLocale: string;
    TimeZone: string;
    function ToJSON: TJSONObject;
    class function FromJSON(AJSON: TJSONObject): TSystemInfo; static;
  end;

  /// <summary>反馈条目</summary>
  TFeedbackItem = class
  private
    FId: string;
    FFeedbackType: TFeedbackType;
    FPriority: TFeedbackPriority;
    FStatus: TFeedbackStatus;
    FTitle: string;
    FDescription: string;
    FStepsToReproduce: string;
    FExpectedBehavior: string;
    FActualBehavior: string;
    FAttachments: TList<TAttachmentInfo>;
    FSystemInfo: TSystemInfo;
    FUserId: string;
    FUserEmail: string;
    FUserName: string;
    FTags: TStringList;
    FCreatedAt: TDateTime;
    FUpdatedAt: TDateTime;
    FSubmittedAt: TDateTime;
    FIsSubmitted: Boolean;
    FTrackingCode: string;
  public
    constructor Create;
    destructor Destroy; override;
    
    procedure AddAttachment(const AInfo: TAttachmentInfo);
    procedure RemoveAttachment(const AId: string);
    procedure ClearAttachments;
    
    function ToJSON: TJSONObject;
    class function FromJSON(AJSON: TJSONObject): TFeedbackItem;
    
    function Validate: TArray<string>;  // 返回验证错误
    
    property Id: string read FId write FId;
    property FeedbackType: TFeedbackType read FFeedbackType write FFeedbackType;
    property Priority: TFeedbackPriority read FPriority write FPriority;
    property Status: TFeedbackStatus read FStatus write FStatus;
    property Title: string read FTitle write FTitle;
    property Description: string read FDescription write FDescription;
    property StepsToReproduce: string read FStepsToReproduce write FStepsToReproduce;
    property ExpectedBehavior: string read FExpectedBehavior write FExpectedBehavior;
    property ActualBehavior: string read FActualBehavior write FActualBehavior;
    property Attachments: TList<TAttachmentInfo> read FAttachments;
    property SystemInfo: TSystemInfo read FSystemInfo write FSystemInfo;
    property UserId: string read FUserId write FUserId;
    property UserEmail: string read FUserEmail write FUserEmail;
    property UserName: string read FUserName write FUserName;
    property Tags: TStringList read FTags;
    property CreatedAt: TDateTime read FCreatedAt write FCreatedAt;
    property UpdatedAt: TDateTime read FUpdatedAt write FUpdatedAt;
    property SubmittedAt: TDateTime read FSubmittedAt write FSubmittedAt;
    property IsSubmitted: Boolean read FIsSubmitted write FIsSubmitted;
    property TrackingCode: string read FTrackingCode write FTrackingCode;
  end;

  /// <summary>反馈评论</summary>
  TFeedbackComment = class
  private
    FId: string;
    FFeedbackId: string;
    FAuthorId: string;
    FAuthorName: string;
    FContent: string;
    FIsStaff: Boolean;
    FCreatedAt: TDateTime;
  public
    function ToJSON: TJSONObject;
    class function FromJSON(AJSON: TJSONObject): TFeedbackComment;
    
    property Id: string read FId write FId;
    property FeedbackId: string read FFeedbackId write FFeedbackId;
    property AuthorId: string read FAuthorId write FAuthorId;
    property AuthorName: string read FAuthorName write FAuthorName;
    property Content: string read FContent write FContent;
    property IsStaff: Boolean read FIsStaff write FIsStaff;
    property CreatedAt: TDateTime read FCreatedAt write FCreatedAt;
  end;

  /// <summary>用户通知</summary>
  TUserNotification = class
  private
    FId: string;
    FNotificationType: TNotificationType;
    FTitle: string;
    FMessage: string;
    FFeedbackId: string;
    FIsRead: Boolean;
    FCreatedAt: TDateTime;
    FReadAt: TDateTime;
  public
    function ToJSON: TJSONObject;
    class function FromJSON(AJSON: TJSONObject): TUserNotification;
    
    property Id: string read FId write FId;
    property NotificationType: TNotificationType read FNotificationType write FNotificationType;
    property Title: string read FTitle write FTitle;
    property Message: string read FMessage write FMessage;
    property FeedbackId: string read FFeedbackId write FFeedbackId;
    property IsRead: Boolean read FIsRead write FIsRead;
    property CreatedAt: TDateTime read FCreatedAt write FCreatedAt;
    property ReadAt: TDateTime read FReadAt write FReadAt;
  end;

  /// <summary>提交进度</summary>
  TSubmitProgress = record
    CurrentFile: string;
    TotalFiles: Integer;
    ProcessedFiles: Integer;
    TotalBytes: Int64;
    ProcessedBytes: Int64;
    function ProgressPercent: Integer;
  end;

  /// <summary>反馈服务配置</summary>
  TFeedbackConfig = record
    ServiceURL: string;
    ApiKey: string;
    UserId: string;
    UserEmail: string;
    UserName: string;
    AppVersion: string;
    EnableAutoSystemInfo: Boolean;
    EnableAutoLogCollection: Boolean;
    LogRetentionDays: Integer;
    MaxAttachmentSizeMB: Integer;
    MaxTotalAttachmentsMB: Integer;
    OfflineQueuePath: string;
    class function Default: TFeedbackConfig; static;
  end;

  // 事件类型
  TFeedbackSubmitEvent = procedure(Sender: TObject; AFeedback: TFeedbackItem;
    Success: Boolean; const AErrorMsg: string) of object;
  TSubmitProgressEvent = procedure(Sender: TObject; const Progress: TSubmitProgress) of object;
  TNotificationEvent = procedure(Sender: TObject; ANotification: TUserNotification) of object;

  /// <summary>系统信息收集器</summary>
  TSystemInfoCollector = class
  private
    class function GetOSInfo: string;
    class function GetOSVersion: string;
    class function GetCPUInfo: string;
    class function GetMemoryInfo(out ATotalMB, AFreeMB: Integer): Boolean;
    class function GetDiskInfo(out ATotalMB, AFreeMB: Integer): Boolean;
    class function GetScreenInfo(out AWidth, AHeight: Integer): Boolean;
  public
    class function Collect: TSystemInfo;
  end;

  /// <summary>日志收集器</summary>
  TLogCollector = class
  private
    FLogPaths: TStringList;
    FMaxDays: Integer;
    FMaxSizeMB: Integer;
    FTempPath: string;
  public
    constructor Create;
    destructor Destroy; override;
    
    procedure AddLogPath(const APath: string);
    procedure ClearLogPaths;
    
    function CollectLogs(const AOutputPath: string): Boolean;
    function CollectRecentLogs(ADays: Integer; const AOutputPath: string): Boolean;
    function GetCollectedSize: Int64;
    
    property MaxDays: Integer read FMaxDays write FMaxDays;
    property MaxSizeMB: Integer read FMaxSizeMB write FMaxSizeMB;
  end;

  /// <summary>截图捕获器</summary>
  TScreenCaptureProc = reference to function(ALeft, ATop, AWidth, AHeight: Integer;
    const AOutputPath: string): Boolean;

  TScreenshotCapture = class
  private
    class var FCaptureProc: TScreenCaptureProc;
  public
    class procedure SetCaptureProc(AProc: TScreenCaptureProc);
    class function CaptureScreen(const AOutputPath: string): Boolean;
    class function CaptureActiveWindow(const AOutputPath: string): Boolean;
    class function CaptureRegion(ALeft, ATop, AWidth, AHeight: Integer;
      const AOutputPath: string): Boolean;
  end;

  /// <summary>反馈服务客户端</summary>
  TFeedbackServiceClient = class
  private
    FConfig: TFeedbackConfig;
    FHttpClient: THTTPClient;
    FLock: TCriticalSection;
    
    function DoRequest(const AMethod, AEndpoint: string;
      ABody: TJSONObject = nil): TJSONObject;
    function UploadFile(const AEndpoint, AFilePath: string): TJSONObject;
  public
    constructor Create(const AConfig: TFeedbackConfig);
    destructor Destroy; override;
    
    function SubmitFeedback(AFeedback: TFeedbackItem): Boolean;
    function UploadAttachment(AFeedbackId: string; const AFilePath: string;
      out AAttachmentInfo: TAttachmentInfo): Boolean;
    function GetFeedbackStatus(const AFeedbackId: string): TFeedbackStatus;
    function GetFeedbackDetails(const AFeedbackId: string): TFeedbackItem;
    function GetMyFeedbacks: TObjectList<TFeedbackItem>;
    function GetComments(const AFeedbackId: string): TObjectList<TFeedbackComment>;
    function AddComment(const AFeedbackId, AContent: string): Boolean;
    function GetNotifications: TObjectList<TUserNotification>;
    function MarkNotificationRead(const ANotificationId: string): Boolean;
    function MarkAllNotificationsRead: Boolean;
    function GetUnreadCount: Integer;
    function SearchByTrackingCode(const ACode: string): TFeedbackItem;
    
    property Config: TFeedbackConfig read FConfig write FConfig;
  end;

  /// <summary>离线反馈队列</summary>
  TOfflineFeedbackQueue = class
  private
    FQueuePath: string;
    FItems: TObjectList<TFeedbackItem>;
    FLock: TCriticalSection;
    
    procedure LoadQueue;
    procedure SaveQueue;
  public
    constructor Create(const AQueuePath: string);
    destructor Destroy; override;
    
    procedure Enqueue(AFeedback: TFeedbackItem);
    function Dequeue: TFeedbackItem;
    function Peek: TFeedbackItem;
    function Count: Integer;
    function IsEmpty: Boolean;
    procedure Clear;
    
    function GetAll: TObjectList<TFeedbackItem>;
  end;

  /// <summary>反馈管理器</summary>
  TFeedbackManager = class
  private
    FConfig: TFeedbackConfig;
    FClient: TFeedbackServiceClient;
    FOfflineQueue: TOfflineFeedbackQueue;
    FLogCollector: TLogCollector;
    FNotifications: TObjectList<TUserNotification>;
    FLock: TCriticalSection;
    // WO-乙 B4：后台线程统一走 TManagedWorker（取消→WaitFor→置nil 内聚于 Destroy），
    // 消灭旧 FreeOnTerminate=True 与宿主销毁并存的 UAF/竞态
    FSubmitWorker: TManagedWorker;
    FPollingWorker: TManagedWorker;
    FOfflineWorker: TManagedWorker;
    FPollingEnabled: Boolean;
    FPollingInterval: Integer;
    
    FOnFeedbackSubmit: TFeedbackSubmitEvent;
    FOnSubmitProgress: TSubmitProgressEvent;
    FOnNotification: TNotificationEvent;
    
    procedure DoFeedbackSubmit(AFeedback: TFeedbackItem; Success: Boolean;
      const AErrorMsg: string);
    procedure DoNotification(ANotification: TUserNotification);
    
    function InternalSubmit(AFeedback: TFeedbackItem): Boolean;
    procedure ProcessOfflineQueue;
    procedure PollNotifications;
    
    function GenerateFeedbackId: string;
    function GenerateTrackingCode: string;
  public
    constructor Create(const AConfig: TFeedbackConfig);
    destructor Destroy; override;
    
    // 创建反馈
    function CreateFeedback(AType: TFeedbackType): TFeedbackItem;
    function CreateBugReport(const ATitle, ADescription: string): TFeedbackItem;
    function CreateFeatureRequest(const ATitle, ADescription: string): TFeedbackItem;
    function CreateCrashReport(const AException: Exception): TFeedbackItem;
    
    // 提交反馈
    function Submit(AFeedback: TFeedbackItem): Boolean;
    procedure SubmitAsync(AFeedback: TFeedbackItem);
    function SubmitQuickFeedback(const ATitle, ADescription: string;
      AType: TFeedbackType = ftOther): string;  // 返回追踪码
    
    // 附件管理
    function AddScreenshot(AFeedback: TFeedbackItem): Boolean;
    function AddLogFiles(AFeedback: TFeedbackItem): Boolean;
    function AddFile(AFeedback: TFeedbackItem; const AFilePath: string): Boolean;
    
    // 反馈查询
    function GetFeedback(const AFeedbackId: string): TFeedbackItem;
    function GetMyFeedbacks: TObjectList<TFeedbackItem>;
    function SearchByTrackingCode(const ACode: string): TFeedbackItem;
    function GetFeedbackStatus(const AFeedbackId: string): TFeedbackStatus;
    
    // 评论
    function GetComments(const AFeedbackId: string): TObjectList<TFeedbackComment>;
    function AddComment(const AFeedbackId, AContent: string): Boolean;
    
    // ֪ͨ
    function GetNotifications: TObjectList<TUserNotification>;
    function GetUnreadNotificationCount: Integer;
    procedure MarkNotificationRead(const ANotificationId: string);
    procedure MarkAllNotificationsRead;
    
    // 通知轮询
    procedure StartNotificationPolling(AIntervalSeconds: Integer = 300);
    procedure StopNotificationPolling;
    
    // 离线队列
    procedure ProcessOfflineQueueAsync;
    function GetOfflineQueueCount: Integer;
    
    // 系统信息
    function GetSystemInfo: TSystemInfo;
    
    // 日志收集
    procedure AddLogPath(const APath: string);
    function CollectLogs(const AOutputPath: string): Boolean;
    
    // 配置
    property Config: TFeedbackConfig read FConfig write FConfig;
    
    // 事件
    property OnFeedbackSubmit: TFeedbackSubmitEvent read FOnFeedbackSubmit write FOnFeedbackSubmit;
    property OnSubmitProgress: TSubmitProgressEvent read FOnSubmitProgress write FOnSubmitProgress;
    property OnNotification: TNotificationEvent read FOnNotification write FOnNotification;
  end;

  /// <summary>快速反馈对话框辅助</summary>
  TQuickFeedbackHelper = class
  public
    class function ShowBugReport(AManager: TFeedbackManager;
      const ATitle: string = ''): string;
    class function ShowFeatureRequest(AManager: TFeedbackManager;
      const ATitle: string = ''): string;
    class function ShowQuickFeedback(AManager: TFeedbackManager;
      AType: TFeedbackType = ftOther): string;
  end;

// 全局函数
function FeedbackManager: TFeedbackManager;
procedure SetFeedbackManager(AManager: TFeedbackManager);

// 辅助函数
function FeedbackTypeToString(AType: TFeedbackType): string;
function StringToFeedbackType(const AValue: string): TFeedbackType;
function FeedbackStatusToString(AStatus: TFeedbackStatus): string;
function StringToFeedbackStatus(const AValue: string): TFeedbackStatus;
function FeedbackPriorityToString(APriority: TFeedbackPriority): string;
function StringToFeedbackPriority(const AValue: string): TFeedbackPriority;

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows, Winapi.ShlObj,
  {$ENDIF}
  DeepBase.Feedback.Transport;

var
  GFeedbackManager: TFeedbackManager = nil;

function GetJsonString(AJSON: TJSONObject; const AName: string;
  const ADefault: string = ''): string;
begin
  Result := GetFeedbackJsonString(AJSON, AName, ADefault);
end;

function GetJsonObject(AJSON: TJSONObject; const AName: string): TJSONObject;
begin
  Result := GetFeedbackJsonObject(AJSON, AName);
end;

function GetJsonArray(AJSON: TJSONObject; const AName: string): TJSONArray;
begin
  Result := GetFeedbackJsonArray(AJSON, AName);
end;

function JsonStringToDateTime(const AValue: string; const ADefault: TDateTime): TDateTime;
begin
  Result := FeedbackJsonStrToDateTime(AValue, ADefault);
end;

function FeedbackManager: TFeedbackManager;
begin
  Result := GFeedbackManager;
end;

procedure SetFeedbackManager(AManager: TFeedbackManager);
begin
  GFeedbackManager := AManager;
end;

function FeedbackTypeToString(AType: TFeedbackType): string;
begin
  Result := FbTypeToString(AType);
end;

function StringToFeedbackType(const AValue: string): TFeedbackType;
begin
  Result := FbStringToType(AValue);
end;

function FeedbackStatusToString(AStatus: TFeedbackStatus): string;
begin
  Result := FbStatusToString(AStatus);
end;

function StringToFeedbackStatus(const AValue: string): TFeedbackStatus;
begin
  Result := FbStringToStatus(AValue);
end;

function FeedbackPriorityToString(APriority: TFeedbackPriority): string;
begin
  Result := FbPriorityToString(APriority);
end;

function StringToFeedbackPriority(const AValue: string): TFeedbackPriority;
begin
  Result := FbStringToPriority(AValue);
end;

{ TAttachmentInfo }

class function TAttachmentInfo.Create(const AFileName, ALocalPath: string): TAttachmentInfo;
var
  GUID: TGUID;
begin
  CreateGUID(GUID);
  Result.Id := GUIDToString(GUID);
  Result.FileName := AFileName;
  Result.LocalPath := ALocalPath;
  Result.RemoteURL := '';
  Result.UploadedAt := 0;
  
  if TFile.Exists(ALocalPath) then
  begin
    Result.FileSize := TFile.GetSize(ALocalPath);
    Result.MimeType := 'application/octet-stream';
    
    // 根据扩展名设置MIME类型
    var LExt := LowerCase(TPath.GetExtension(AFileName));
    if LExt = '.txt' then Result.MimeType := 'text/plain'
    else if LExt = '.log' then Result.MimeType := 'text/plain'
    else if LExt = '.png' then Result.MimeType := 'image/png'
    else if LExt = '.jpg' then Result.MimeType := 'image/jpeg'
    else if LExt = '.jpeg' then Result.MimeType := 'image/jpeg'
    else if LExt = '.gif' then Result.MimeType := 'image/gif'
    else if LExt = '.zip' then Result.MimeType := 'application/zip'
    else if LExt = '.json' then Result.MimeType := 'application/json'
    else if LExt = '.xml' then Result.MimeType := 'application/xml';
  end
  else
  begin
    Result.FileSize := 0;
    Result.MimeType := 'application/octet-stream';
  end;
end;

function TAttachmentInfo.ToJSON: TJSONObject;
begin
  Result := FbAttachmentToJson(Self);
end;

class function TAttachmentInfo.FromJSON(AJSON: TJSONObject): TAttachmentInfo;
begin
  Result := FbAttachmentFromJson(AJSON);
end;

{ TSystemInfo }

function TSystemInfo.ToJSON: TJSONObject;
begin
  Result := FbSystemInfoToJson(Self);
end;

class function TSystemInfo.FromJSON(AJSON: TJSONObject): TSystemInfo;
begin
  Result := FbSystemInfoFromJson(AJSON);
end;

{ TFeedbackItem }

constructor TFeedbackItem.Create;
var
  GUID: TGUID;
begin
  inherited Create;
  CreateGUID(GUID);
  FId := GUIDToString(GUID);
  FFeedbackType := ftOther;
  FPriority := fpNormal;
  FStatus := fsNew;
  FAttachments := TList<TAttachmentInfo>.Create;
  FTags := TStringList.Create;
  FCreatedAt := Now;
  FUpdatedAt := Now;
  FIsSubmitted := False;
end;

destructor TFeedbackItem.Destroy;
begin
  FreeAndNil(FAttachments);
  FreeAndNil(FTags);
  inherited;
end;

procedure TFeedbackItem.AddAttachment(const AInfo: TAttachmentInfo);
begin
  FAttachments.Add(AInfo);
  FUpdatedAt := Now;
end;

procedure TFeedbackItem.RemoveAttachment(const AId: string);
var
  I: Integer;
begin
  for I := FAttachments.Count - 1 downto 0 do
    if FAttachments[I].Id = AId then
    begin
      FAttachments.Delete(I);
      FUpdatedAt := Now;
      Break;
    end;
end;

procedure TFeedbackItem.ClearAttachments;
begin
  FAttachments.Clear;
  FUpdatedAt := Now;
end;

function TFeedbackItem.ToJSON: TJSONObject;
begin
  Result := FbItemToJson(Self);
end;

class function TFeedbackItem.FromJSON(AJSON: TJSONObject): TFeedbackItem;
begin
  Result := FbItemFromJson(AJSON);
end;

function TFeedbackItem.Validate: TArray<string>;
begin
  Result := FbValidateItem(Self);
end;

{ TFeedbackComment }

function TFeedbackComment.ToJSON: TJSONObject;
begin
  Result := FbCommentToJson(Self);
end;

class function TFeedbackComment.FromJSON(AJSON: TJSONObject): TFeedbackComment;
begin
  Result := FbCommentFromJson(AJSON);
end;

{ TUserNotification }

function TUserNotification.ToJSON: TJSONObject;
begin
  Result := FbNotificationToJson(Self);
end;

class function TUserNotification.FromJSON(AJSON: TJSONObject): TUserNotification;
begin
  Result := FbNotificationFromJson(AJSON);
end;

{ TSubmitProgress }

function TSubmitProgress.ProgressPercent: Integer;
begin
  if TotalBytes > 0 then
    Result := (ProcessedBytes * 100) div TotalBytes
  else if TotalFiles > 0 then
    Result := (ProcessedFiles * 100) div TotalFiles
  else
    Result := 0;
end;

{ TFeedbackConfig }

class function TFeedbackConfig.Default: TFeedbackConfig;
begin
  Result.ServiceURL := 'https://feedback.DeepBase.cloud/v1';
  Result.ApiKey := '';
  Result.UserId := '';
  Result.UserEmail := '';
  Result.UserName := '';
  Result.AppVersion := '1.0.0';
  Result.EnableAutoSystemInfo := True;
  Result.EnableAutoLogCollection := True;
  Result.LogRetentionDays := 7;
  Result.MaxAttachmentSizeMB := 10;
  Result.MaxTotalAttachmentsMB := 50;
  Result.OfflineQueuePath := '';
end;

{ TSystemInfoCollector }

class function TSystemInfoCollector.GetOSInfo: string;
begin
  Result := CollectFeedbackSystemInfo.OSName;
end;

class function TSystemInfoCollector.GetOSVersion: string;
begin
  Result := CollectFeedbackSystemInfo.OSVersion;
end;

class function TSystemInfoCollector.GetCPUInfo: string;
begin
  Result := CollectFeedbackSystemInfo.CPUName;
end;

class function TSystemInfoCollector.GetMemoryInfo(out ATotalMB, AFreeMB: Integer): Boolean;
var
  LInfo: TSystemInfo;
begin
  LInfo := CollectFeedbackSystemInfo;
  ATotalMB := LInfo.RAMTotalMB;
  AFreeMB := LInfo.RAMFreeMB;
  Result := ATotalMB > 0;
end;

class function TSystemInfoCollector.GetDiskInfo(out ATotalMB, AFreeMB: Integer): Boolean;
var
  LInfo: TSystemInfo;
begin
  LInfo := CollectFeedbackSystemInfo;
  ATotalMB := LInfo.DiskTotalMB;
  AFreeMB := LInfo.DiskFreeMB;
  Result := ATotalMB > 0;
end;

class function TSystemInfoCollector.GetScreenInfo(out AWidth, AHeight: Integer): Boolean;
var
  LInfo: TSystemInfo;
begin
  LInfo := CollectFeedbackSystemInfo;
  AWidth := LInfo.ScreenWidth;
  AHeight := LInfo.ScreenHeight;
  Result := (AWidth > 0) or (AHeight > 0);
end;

class function TSystemInfoCollector.Collect: TSystemInfo;
begin
  Result := CollectFeedbackSystemInfo;
end;

{ TLogCollector }

constructor TLogCollector.Create;
begin
  inherited Create;
  FLogPaths := TStringList.Create;
  FMaxDays := 7;
  FMaxSizeMB := 50;
  FTempPath := TPath.GetTempPath;
end;

destructor TLogCollector.Destroy;
begin
  FreeAndNil(FLogPaths);
  inherited;
end;

procedure TLogCollector.AddLogPath(const APath: string);
begin
  if FLogPaths.IndexOf(APath) < 0 then
    FLogPaths.Add(APath);
end;

procedure TLogCollector.ClearLogPaths;
begin
  FLogPaths.Clear;
end;

function TLogCollector.CollectLogs(const AOutputPath: string): Boolean;
begin
  Result := CollectRecentLogs(FMaxDays, AOutputPath);
end;

function TLogCollector.CollectRecentLogs(ADays: Integer;
  const AOutputPath: string): Boolean;
begin
  Result := CollectRecentLogsToZip(FLogPaths, ADays, FMaxSizeMB, AOutputPath);
end;

function TLogCollector.GetCollectedSize: Int64;
begin
  Result := CalcFeedbackLogsSize(FLogPaths);
end;

{ TScreenshotCapture }

class procedure TScreenshotCapture.SetCaptureProc(AProc: TScreenCaptureProc);
begin
  FCaptureProc := AProc;
end;

class function TScreenshotCapture.CaptureScreen(const AOutputPath: string): Boolean;
begin
  if Assigned(FCaptureProc) then
    Result := FCaptureProc(-1, 0, 0, 0, AOutputPath)
  else
    Result := False;
end;

class function TScreenshotCapture.CaptureActiveWindow(const AOutputPath: string): Boolean;
begin
  if Assigned(FCaptureProc) then
    Result := FCaptureProc(-2, 0, 0, 0, AOutputPath)
  else
    Result := False;
end;

class function TScreenshotCapture.CaptureRegion(ALeft, ATop, AWidth, AHeight: Integer;
  const AOutputPath: string): Boolean;
begin
  if Assigned(FCaptureProc) then
    Result := FCaptureProc(ALeft, ATop, AWidth, AHeight, AOutputPath)
  else
    Result := False;
end;

{ TFeedbackServiceClient }

constructor TFeedbackServiceClient.Create(const AConfig: TFeedbackConfig);
begin
  inherited Create;
  FConfig := AConfig;
  FHttpClient := THTTPClient.Create;
  FHttpClient.ConnectionTimeout := 30000;
  FHttpClient.ResponseTimeout := 60000;
  FLock := TCriticalSection.Create;
end;

destructor TFeedbackServiceClient.Destroy;
begin
  FreeAndNil(FHttpClient);
  FreeAndNil(FLock);
  inherited;
end;

function TFeedbackServiceClient.DoRequest(const AMethod, AEndpoint: string;
  ABody: TJSONObject): TJSONObject;
begin
  Result := FeedbackHttpDoRequest(FHttpClient, FLock, FConfig, AMethod, AEndpoint, ABody);
end;

function TFeedbackServiceClient.UploadFile(const AEndpoint, AFilePath: string): TJSONObject;
begin
  Result := FeedbackHttpUploadFile(FHttpClient, FLock, FConfig, AEndpoint, AFilePath);
end;

function TFeedbackServiceClient.SubmitFeedback(AFeedback: TFeedbackItem): Boolean;
var
  LResponse: TJSONObject;
begin
  Result := False;
  LResponse := DoRequest('POST', '/feedback', AFeedback.ToJSON);
  try
    if Assigned(LResponse) then
      Result := LResponse.GetValue<Boolean>('success', False);
  finally
    LResponse.Free;
  end;
end;

function TFeedbackServiceClient.UploadAttachment(AFeedbackId: string;
  const AFilePath: string; out AAttachmentInfo: TAttachmentInfo): Boolean;
var
  LResponse: TJSONObject;
begin
  Result := False;
  LResponse := UploadFile('/feedback/' + AFeedbackId + '/attachments', AFilePath);
  try
    if Assigned(LResponse) and LResponse.GetValue<Boolean>('success', False) then
    begin
      var LAttObj := LResponse.GetValue<TJSONObject>('attachment');
      if Assigned(LAttObj) then
      begin
        AAttachmentInfo := TAttachmentInfo.FromJSON(LAttObj);
        Result := True;
      end;
    end;
  finally
    LResponse.Free;
  end;
end;

function TFeedbackServiceClient.GetFeedbackStatus(const AFeedbackId: string): TFeedbackStatus;
var
  LResponse: TJSONObject;
begin
  Result := fsNew;
  LResponse := DoRequest('GET', '/feedback/' + AFeedbackId + '/status', nil);
  try
    if Assigned(LResponse) then
      Result := StringToFeedbackStatus(LResponse.GetValue<string>('status', 'New'));
  finally
    LResponse.Free;
  end;
end;

function TFeedbackServiceClient.GetFeedbackDetails(const AFeedbackId: string): TFeedbackItem;
var
  LResponse: TJSONObject;
begin
  Result := nil;
  LResponse := DoRequest('GET', '/feedback/' + AFeedbackId, nil);
  try
    if Assigned(LResponse) then
      Result := TFeedbackItem.FromJSON(LResponse);
  finally
    LResponse.Free;
  end;
end;

function TFeedbackServiceClient.GetMyFeedbacks: TObjectList<TFeedbackItem>;
var
  LResponse: TJSONObject;
  LItems: TJSONArray;
  I: Integer;
begin
  Result := TObjectList<TFeedbackItem>.Create(True);
  LResponse := DoRequest('GET', '/feedback/my', nil);
  try
    if Assigned(LResponse) then
    begin
      LItems := LResponse.GetValue<TJSONArray>('items');
      if Assigned(LItems) then
        for I := 0 to LItems.Count - 1 do
          Result.Add(TFeedbackItem.FromJSON(LItems.Items[I] as TJSONObject));
    end;
  finally
    LResponse.Free;
  end;
end;

function TFeedbackServiceClient.GetComments(const AFeedbackId: string): TObjectList<TFeedbackComment>;
var
  LResponse: TJSONObject;
  LItems: TJSONArray;
  I: Integer;
begin
  Result := TObjectList<TFeedbackComment>.Create(True);
  LResponse := DoRequest('GET', '/feedback/' + AFeedbackId + '/comments', nil);
  try
    if Assigned(LResponse) then
    begin
      LItems := LResponse.GetValue<TJSONArray>('items');
      if Assigned(LItems) then
        for I := 0 to LItems.Count - 1 do
          Result.Add(TFeedbackComment.FromJSON(LItems.Items[I] as TJSONObject));
    end;
  finally
    LResponse.Free;
  end;
end;

function TFeedbackServiceClient.AddComment(const AFeedbackId, AContent: string): Boolean;
var
  LBody: TJSONObject;
  LResponse: TJSONObject;
begin
  Result := False;
  LBody := TJSONObject.Create;
  try
    LBody.AddPair('content', AContent);
    LResponse := DoRequest('POST', '/feedback/' + AFeedbackId + '/comments', LBody);
    try
      if Assigned(LResponse) then
        Result := LResponse.GetValue<Boolean>('success', False);
    finally
      LResponse.Free;
    end;
  finally
    LBody.Free;
  end;
end;

function TFeedbackServiceClient.GetNotifications: TObjectList<TUserNotification>;
var
  LResponse: TJSONObject;
  LItems: TJSONArray;
  I: Integer;
begin
  Result := TObjectList<TUserNotification>.Create(True);
  LResponse := DoRequest('GET', '/notifications', nil);
  try
    if Assigned(LResponse) then
    begin
      LItems := LResponse.GetValue<TJSONArray>('items');
      if Assigned(LItems) then
        for I := 0 to LItems.Count - 1 do
          Result.Add(TUserNotification.FromJSON(LItems.Items[I] as TJSONObject));
    end;
  finally
    LResponse.Free;
  end;
end;

function TFeedbackServiceClient.MarkNotificationRead(const ANotificationId: string): Boolean;
var
  LResponse: TJSONObject;
begin
  Result := False;
  LResponse := DoRequest('PUT', '/notifications/' + ANotificationId + '/read', nil);
  try
    if Assigned(LResponse) then
      Result := LResponse.GetValue<Boolean>('success', False);
  finally
    LResponse.Free;
  end;
end;

function TFeedbackServiceClient.MarkAllNotificationsRead: Boolean;
var
  LResponse: TJSONObject;
begin
  Result := False;
  LResponse := DoRequest('PUT', '/notifications/read-all', nil);
  try
    if Assigned(LResponse) then
      Result := LResponse.GetValue<Boolean>('success', False);
  finally
    LResponse.Free;
  end;
end;

function TFeedbackServiceClient.GetUnreadCount: Integer;
var
  LResponse: TJSONObject;
begin
  Result := 0;
  LResponse := DoRequest('GET', '/notifications/unread-count', nil);
  try
    if Assigned(LResponse) then
      Result := LResponse.GetValue<Integer>('count', 0);
  finally
    LResponse.Free;
  end;
end;

function TFeedbackServiceClient.SearchByTrackingCode(const ACode: string): TFeedbackItem;
var
  LResponse: TJSONObject;
begin
  Result := nil;
  LResponse := DoRequest('GET', '/feedback/track/' + TNetEncoding.URL.Encode(ACode), nil);
  try
    if Assigned(LResponse) and LResponse.GetValue<Boolean>('found', False) then
    begin
      var LFeedbackObj := LResponse.GetValue<TJSONObject>('feedback');
      if Assigned(LFeedbackObj) then
        Result := TFeedbackItem.FromJSON(LFeedbackObj);
    end;
  finally
    LResponse.Free;
  end;
end;

{ TOfflineFeedbackQueue }

constructor TOfflineFeedbackQueue.Create(const AQueuePath: string);
begin
  inherited Create;
  FQueuePath := AQueuePath;
  FItems := TObjectList<TFeedbackItem>.Create(True);
  FLock := TCriticalSection.Create;
  
  if FQueuePath <> '' then
  begin
    TDirectory.CreateDirectory(TPath.GetDirectoryName(FQueuePath));
    LoadQueue;
  end;
end;

destructor TOfflineFeedbackQueue.Destroy;
begin
  SaveQueue;
  FreeAndNil(FItems);
  FreeAndNil(FLock);
  inherited;
end;

procedure TOfflineFeedbackQueue.LoadQueue;
begin
  LoadFeedbackOfflineQueue(FQueuePath, FLock, FItems);
end;

procedure TOfflineFeedbackQueue.SaveQueue;
begin
  SaveFeedbackOfflineQueue(FQueuePath, FLock, FItems);
end;

procedure TOfflineFeedbackQueue.Enqueue(AFeedback: TFeedbackItem);
begin
  FLock.Enter;
  try
    FItems.Add(AFeedback);
    SaveQueue;
  finally
    FLock.Leave;
  end;
end;

function TOfflineFeedbackQueue.Dequeue: TFeedbackItem;
begin
  Result := nil;
  FLock.Enter;
  try
    if FItems.Count > 0 then
    begin
      Result := FItems.Extract(FItems[0]);
      SaveQueue;
    end;
  finally
    FLock.Leave;
  end;
end;

function TOfflineFeedbackQueue.Peek: TFeedbackItem;
begin
  Result := nil;
  FLock.Enter;
  try
    if FItems.Count > 0 then
      Result := FItems[0];
  finally
    FLock.Leave;
  end;
end;

function TOfflineFeedbackQueue.Count: Integer;
begin
  FLock.Enter;
  try
    Result := FItems.Count;
  finally
    FLock.Leave;
  end;
end;

function TOfflineFeedbackQueue.IsEmpty: Boolean;
begin
  Result := Count = 0;
end;

procedure TOfflineFeedbackQueue.Clear;
begin
  FLock.Enter;
  try
    FItems.Clear;
    SaveQueue;
  finally
    FLock.Leave;
  end;
end;

function TOfflineFeedbackQueue.GetAll: TObjectList<TFeedbackItem>;
var
  I: Integer;
begin
  Result := TObjectList<TFeedbackItem>.Create(False);  // 不拥有对象
  FLock.Enter;
  try
    for I := 0 to FItems.Count - 1 do
      Result.Add(FItems[I]);
  finally
    FLock.Leave;
  end;
end;

{ TFeedbackManager }

constructor TFeedbackManager.Create(const AConfig: TFeedbackConfig);
begin
  inherited Create;
  FConfig := AConfig;
  FClient := TFeedbackServiceClient.Create(AConfig);
  
  if AConfig.OfflineQueuePath <> '' then
    FOfflineQueue := TOfflineFeedbackQueue.Create(AConfig.OfflineQueuePath)
  else
    FOfflineQueue := TOfflineFeedbackQueue.Create(
      TPath.Combine(TPath.GetTempPath, 'DeepBase_feedback_queue.json'));
      
  FLogCollector := TLogCollector.Create;
  FLogCollector.MaxDays := AConfig.LogRetentionDays;
  FLogCollector.MaxSizeMB := AConfig.MaxTotalAttachmentsMB;
  
  FNotifications := TObjectList<TUserNotification>.Create(True);
  FLock := TCriticalSection.Create;
  FPollingEnabled := False;
  FPollingInterval := 300;
end;

destructor TFeedbackManager.Destroy;
begin
  StopNotificationPolling;
  // B4：在途提交/离线处理经 TManagedWorker 收敛（取消→WaitFor），不再裸弃线程
  FreeAndNil(FSubmitWorker);
  FreeAndNil(FOfflineWorker);
  FreeAndNil(FNotifications);
  FreeAndNil(FLogCollector);
  FreeAndNil(FOfflineQueue);
  FreeAndNil(FClient);
  FreeAndNil(FLock);
  inherited;
end;

procedure TFeedbackManager.DoFeedbackSubmit(AFeedback: TFeedbackItem;
  Success: Boolean; const AErrorMsg: string);
begin
  if Assigned(FOnFeedbackSubmit) then
    TThread.Synchronize(TThread.Current,
      procedure
      begin
        FOnFeedbackSubmit(Self, AFeedback, Success, AErrorMsg);
      end);
end;


procedure TFeedbackManager.DoNotification(ANotification: TUserNotification);
begin
  if Assigned(FOnNotification) then
    TThread.Synchronize(TThread.Current,
      procedure
      begin
        FOnNotification(Self, ANotification);
      end);
end;

function TFeedbackManager.GenerateFeedbackId: string;
var
  GUID: TGUID;
begin
  CreateGUID(GUID);
  Result := GUIDToString(GUID);
end;

function TFeedbackManager.GenerateTrackingCode: string;
begin
  // 生成6位易读追踪码
  var G: TGUID; CreateGUID(G); // CR-4810 fix: ensure uniqueness across concurrent calls
  Result := FormatDateTime('yymmdd', Now) + '-' +
            Copy(THashMD5.GetHashString(FormatDateTime('hhnnsszzz', Now) + GUIDToString(G)), 1, 6).ToUpper;
end;


function TFeedbackManager.InternalSubmit(AFeedback: TFeedbackItem): Boolean;
begin
  Result := False;
  
  // 自动收集系统信息
  if FConfig.EnableAutoSystemInfo then
    AFeedback.SystemInfo := TSystemInfoCollector.Collect;
    
  // 设置用户信息
  AFeedback.UserId := FConfig.UserId;
  AFeedback.UserEmail := FConfig.UserEmail;
  AFeedback.UserName := FConfig.UserName;
  
  // 生成追踪码
  if AFeedback.TrackingCode = '' then
    AFeedback.TrackingCode := GenerateTrackingCode;
    
  try
    // 提交反馈
    Result := FClient.SubmitFeedback(AFeedback);
    
    if Result then
    begin
      AFeedback.IsSubmitted := True;
      AFeedback.SubmittedAt := Now;
    end;
  except
    on E: Exception do
      Result := False; // CR-122 fix: no enqueue (ownership ambiguity with OwnsObjects queue)
  end;
end;

procedure TFeedbackManager.ProcessOfflineQueue;
var
  LFeedback: TFeedbackItem;
begin
  while not FOfflineQueue.IsEmpty do
  begin
    LFeedback := FOfflineQueue.Peek;
    if InternalSubmit(LFeedback) then
    begin
      // CR-122 fix: release the Extract-ed object after successful retry
      var LDone := FOfflineQueue.Dequeue;
      if Assigned(LDone) then
        LDone.Free;
    end
    else
      Break;  // 仍然失败，停止处理
  end;
end;

procedure TFeedbackManager.PollNotifications;
var
  LNotifications: TObjectList<TUserNotification>;
  LNotif: TUserNotification;
begin
  try
    LNotifications := FClient.GetNotifications;
    try
      for LNotif in LNotifications do
      begin
        if not LNotif.IsRead then
          DoNotification(LNotif);
      end;
      
      FLock.Enter;
      try
        FNotifications.Clear;
        FNotifications.OwnsObjects := False;
        for LNotif in LNotifications do
          FNotifications.Add(LNotif);
        FNotifications.OwnsObjects := True;
        LNotifications.OwnsObjects := False;
      finally
        FLock.Leave;
      end;
    finally
      LNotifications.Free;
    end;
  except
    on E: Exception do
      {$IFDEF DEBUG}
      OutputDebugString(PChar('DeepBase.Feedback: Polling error: ' + E.Message));
      {$ENDIF}
  end;
end;

function TFeedbackManager.CreateFeedback(AType: TFeedbackType): TFeedbackItem;
begin
  Result := TFeedbackItem.Create;
  Result.FeedbackType := AType;
  Result.Id := GenerateFeedbackId;
  
  if FConfig.EnableAutoSystemInfo then
    Result.SystemInfo := TSystemInfoCollector.Collect;
end;

function TFeedbackManager.CreateBugReport(const ATitle, ADescription: string): TFeedbackItem;
begin
  Result := CreateFeedback(ftBug);
  Result.Title := ATitle;
  Result.Description := ADescription;
end;

function TFeedbackManager.CreateFeatureRequest(const ATitle, ADescription: string): TFeedbackItem;
begin
  Result := CreateFeedback(ftFeature);
  Result.Title := ATitle;
  Result.Description := ADescription;
end;

function TFeedbackManager.CreateCrashReport(const AException: Exception): TFeedbackItem;
begin
  Result := CreateFeedback(ftCrash);
  Result.Title := '程序崩溃: ' + AException.ClassName;
  Result.Description := AException.Message;
  Result.Priority := fpCritical;
  
  // 自动添加日志
  if FConfig.EnableAutoLogCollection then
    AddLogFiles(Result);
end;

function TFeedbackManager.Submit(AFeedback: TFeedbackItem): Boolean;
begin
  FLock.Enter;
  try
    Result := InternalSubmit(AFeedback);
    DoFeedbackSubmit(AFeedback, Result, '');
  finally
    FLock.Leave;
  end;
end;

procedure TFeedbackManager.SubmitAsync(AFeedback: TFeedbackItem);
var
  LWorker: TManagedWorker;
begin
  // 旧实现：FreeOnTerminate=True 的匿名线程，宿主销毁不等待→访问已释放 Manager 的 UAF 竞态。
  // 现由 TManagedWorker 接管：Destroy/FreeAndNil 时 Cancel→WaitFor，生命周期闭合。
  LWorker := TManagedWorker.Create(
    procedure
    var
      LSuccess: Boolean;
    begin
      FLock.Enter;
      try
        LSuccess := InternalSubmit(AFeedback);
        DoFeedbackSubmit(AFeedback, LSuccess, '');
      finally
        FLock.Leave;
      end;
    end, 'FeedbackSubmit');
  FSubmitWorker := LWorker;
  FSubmitWorker.Start;
end;

function TFeedbackManager.SubmitQuickFeedback(const ATitle, ADescription: string;
  AType: TFeedbackType): string;
var
  LFeedback: TFeedbackItem;
begin
  LFeedback := CreateFeedback(AType);
  try
    LFeedback.Title := ATitle;
    LFeedback.Description := ADescription;
    
    if Submit(LFeedback) then
      Result := LFeedback.TrackingCode
    else
      Result := '';
  finally
    LFeedback.Free;
  end;
end;

function TFeedbackManager.AddScreenshot(AFeedback: TFeedbackItem): Boolean;
var
  LPath: string;
  LInfo: TAttachmentInfo;
begin
  LPath := TPath.Combine(TPath.GetTempPath,
    'screenshot_' + FormatDateTime('yyyymmdd_hhnnss', Now) + '.png');
    
  Result := TScreenshotCapture.CaptureScreen(LPath);
  if Result then
  begin
    LInfo := TAttachmentInfo.Create('screenshot.png', LPath);
    AFeedback.AddAttachment(LInfo);
  end;
end;

function TFeedbackManager.AddLogFiles(AFeedback: TFeedbackItem): Boolean;
var
  LPath: string;
  LInfo: TAttachmentInfo;
begin
  LPath := TPath.Combine(TPath.GetTempPath,
    'logs_' + FormatDateTime('yyyymmdd_hhnnss', Now) + '.zip');
    
  Result := FLogCollector.CollectLogs(LPath);
  if Result then
  begin
    LInfo := TAttachmentInfo.Create('logs.zip', LPath);
    AFeedback.AddAttachment(LInfo);
  end;
end;

function TFeedbackManager.AddFile(AFeedback: TFeedbackItem;
  const AFilePath: string): Boolean;
var
  LInfo: TAttachmentInfo;
  LFileSize: Int64;
begin
  Result := False;
  
  if not TFile.Exists(AFilePath) then
    Exit;
    
  LFileSize := TFile.GetSize(AFilePath);
  if LFileSize > Int64(FConfig.MaxAttachmentSizeMB) * 1024 * 1024 then
    Exit;
    
  LInfo := TAttachmentInfo.Create(TPath.GetFileName(AFilePath), AFilePath);
  AFeedback.AddAttachment(LInfo);
  Result := True;
end;

function TFeedbackManager.GetFeedback(const AFeedbackId: string): TFeedbackItem;
begin
  Result := FClient.GetFeedbackDetails(AFeedbackId);
end;

function TFeedbackManager.GetMyFeedbacks: TObjectList<TFeedbackItem>;
begin
  Result := FClient.GetMyFeedbacks;
end;

function TFeedbackManager.SearchByTrackingCode(const ACode: string): TFeedbackItem;
begin
  Result := FClient.SearchByTrackingCode(ACode);
end;

function TFeedbackManager.GetFeedbackStatus(const AFeedbackId: string): TFeedbackStatus;
begin
  Result := FClient.GetFeedbackStatus(AFeedbackId);
end;

function TFeedbackManager.GetComments(const AFeedbackId: string): TObjectList<TFeedbackComment>;
begin
  Result := FClient.GetComments(AFeedbackId);
end;

function TFeedbackManager.AddComment(const AFeedbackId, AContent: string): Boolean;
begin
  Result := FClient.AddComment(AFeedbackId, AContent);
end;

function TFeedbackManager.GetNotifications: TObjectList<TUserNotification>;
var
  I: Integer;
begin
  Result := TObjectList<TUserNotification>.Create(False);
  FLock.Enter;
  try
    for I := 0 to FNotifications.Count - 1 do
      Result.Add(FNotifications[I]);
  finally
    FLock.Leave;
  end;
end;

function TFeedbackManager.GetUnreadNotificationCount: Integer;
begin
  Result := FClient.GetUnreadCount;
end;

procedure TFeedbackManager.MarkNotificationRead(const ANotificationId: string);
begin
  FClient.MarkNotificationRead(ANotificationId);
end;

procedure TFeedbackManager.MarkAllNotificationsRead;
begin
  FClient.MarkAllNotificationsRead;
end;

procedure TFeedbackManager.StartNotificationPolling(AIntervalSeconds: Integer);
var
  LWorker: TManagedWorker;
begin
  StopNotificationPolling; // 幂等：禁止叠加多个看护循环
  FPollingInterval := AIntervalSeconds;
  FPollingEnabled := True;

  LWorker := TManagedWorker.Create(
    procedure
    var
      LWait: Cardinal;
    begin
      // Wait first so Stop/Destroy Cancel wakes before a blocking PollNotifications.
      LWait := Cardinal(FPollingInterval) * 1000;
      while FPollingEnabled and not TThread.CurrentThread.CheckTerminated do
      begin
        if LWorker.CancelEvent.WaitFor(LWait) = wrSignaled then
          Break;
        if not FPollingEnabled then
          Break;
        PollNotifications;
      end;
    end, 'FeedbackPolling');
  FPollingWorker := LWorker;
  FPollingWorker.Start;
end;

procedure TFeedbackManager.StopNotificationPolling;
begin
  FPollingEnabled := False;
  // TManagedWorker.Destroy 内聚 Cancel→WaitFor→释放，不存在“销毁不等结束”路径
  FreeAndNil(FPollingWorker);
end;

procedure TFeedbackManager.ProcessOfflineQueueAsync;
var
  LWorker: TManagedWorker;
begin
  // 旧实现同样 fire-and-forget；FreeAndNil(FSubmitWorker) 不互斥：离线路径独立计时
  if FOfflineWorker <> nil then
    Exit; // 已在处理：不叠加
  LWorker := TManagedWorker.Create(
    procedure
    begin
      FLock.Enter;
      try
        ProcessOfflineQueue;
      finally
        FLock.Leave;
      end;
    end, 'FeedbackOfflineQueue');
  FOfflineWorker := LWorker;
  FOfflineWorker.Start;
end;

function TFeedbackManager.GetOfflineQueueCount: Integer;
begin
  Result := FOfflineQueue.Count;
end;

function TFeedbackManager.GetSystemInfo: TSystemInfo;
begin
  Result := TSystemInfoCollector.Collect;
  Result.AppVersion := FConfig.AppVersion;
end;

procedure TFeedbackManager.AddLogPath(const APath: string);
begin
  FLogCollector.AddLogPath(APath);
end;

function TFeedbackManager.CollectLogs(const AOutputPath: string): Boolean;
begin
  Result := FLogCollector.CollectLogs(AOutputPath);
end;

{ TQuickFeedbackHelper }

class function TQuickFeedbackHelper.ShowBugReport(AManager: TFeedbackManager;
  const ATitle: string): string;
begin
  // 这里应该显示一个对话框让用户输入，简化实现直接提交
  Result := AManager.SubmitQuickFeedback(ATitle, '', ftBug);
end;

class function TQuickFeedbackHelper.ShowFeatureRequest(AManager: TFeedbackManager;
  const ATitle: string): string;
begin
  Result := AManager.SubmitQuickFeedback(ATitle, '', ftFeature);
end;

class function TQuickFeedbackHelper.ShowQuickFeedback(AManager: TFeedbackManager;
  AType: TFeedbackType): string;
begin
  Result := AManager.SubmitQuickFeedback('', '', AType);
end;

end.
