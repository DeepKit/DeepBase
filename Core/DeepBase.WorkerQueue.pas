unit DeepBase.WorkerQueue;

{*******************************************************************************
  DeepBase Worker Queue
  A background job processing system with:
  - Priority-based job scheduling
  - Configurable retry policies with exponential backoff
  - Concurrency control (max workers, job limits)
  - Job persistence (memory, file, database)
  - Job dependencies and chaining
  - Delayed/scheduled jobs
  - Dead letter queue for failed jobs
  - Progress tracking and callbacks
  - Graceful shutdown and job recovery
  
  Author: DeepBase Team
  Created: 2025-11-28
*******************************************************************************}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections,
  System.Generics.Defaults, System.SyncObjs, System.JSON, System.IOUtils,
  System.DateUtils, System.Variants, System.Threading,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  DeepBase.Constants,
  DeepBase.ManagedWorker;

type
  EWorkerQueueException = class(Exception);

  TJobId = string;
  
  /// <summary>Job status</summary>
  TJobStatus = (
    jsPending,      // Waiting to be processed
    jsScheduled,    // Scheduled for future execution
    jsRunning,      // Currently being processed
    jsCompleted,    // Successfully completed
    jsFailed,       // Failed after all retries
    jsCancelled,    // Cancelled by user
    jsRetrying,     // Waiting for retry
    jsDeadLetter    // Moved to dead letter queue
  );

  /// <summary>Job priority</summary>
  TJobPriority = (jpLowest, jpLow, jpNormal, jpHigh, jpHighest, jpCritical);

  /// <summary>Retry strategy</summary>
  TRetryStrategy = (
    rsNone,           // No retry
    rsImmediate,      // Retry immediately
    rsFixed,          // Fixed delay between retries
    rsExponential,    // Exponential backoff
    rsLinear          // Linear backoff
  );

  TJobData = TJSONObject;
  
  TJob = class;
  TWorkerQueue = class;
  
  /// <summary>Job handler procedure</summary>
  TJobHandler = reference to procedure(const AJob: TJob);
  
  /// <summary>Job progress callback</summary>
  TJobProgressCallback = reference to procedure(const AJobId: TJobId; AProgress: Integer; const AMessage: string);
  
  /// <summary>Job completion callback</summary>
  TJobCompletionCallback = reference to procedure(const AJobId: TJobId; ASuccess: Boolean; const AResult: string);

  /// <summary>Retry policy configuration</summary>
  TRetryPolicy = class
  private
    FStrategy: TRetryStrategy;
    FMaxRetries: Integer;
    FInitialDelay: Integer;  // milliseconds
    FMaxDelay: Integer;      // milliseconds
    FMultiplier: Double;
    FJitterFactor: Double;
  public
    constructor Create;
    
    /// <summary>Calculate delay for given attempt</summary>
    function GetDelay(AAttempt: Integer): Integer;
    
    /// <summary>Create no retry policy</summary>
    class function None: TRetryPolicy;
    /// <summary>Create immediate retry policy</summary>
    class function Immediate(AMaxRetries: Integer): TRetryPolicy;
    /// <summary>Create fixed delay policy</summary>
    class function Fixed(AMaxRetries: Integer; ADelayMs: Integer): TRetryPolicy;
    /// <summary>Create exponential backoff policy</summary>
    class function Exponential(AMaxRetries: Integer; AInitialDelayMs: Integer; AMaxDelayMs: Integer = 60000): TRetryPolicy;
    /// <summary>Create linear backoff policy</summary>
    class function Linear(AMaxRetries: Integer; ADelayIncrementMs: Integer): TRetryPolicy;
    
    property Strategy: TRetryStrategy read FStrategy write FStrategy;
    property MaxRetries: Integer read FMaxRetries write FMaxRetries;
    property InitialDelay: Integer read FInitialDelay write FInitialDelay;
    property MaxDelay: Integer read FMaxDelay write FMaxDelay;
    property Multiplier: Double read FMultiplier write FMultiplier;
    property JitterFactor: Double read FJitterFactor write FJitterFactor;
  end;

  /// <summary>Job execution result</summary>
  TJobResult = record
    Success: Boolean;
    ResultData: string;
    ErrorMessage: string;
    ExecutionTime: Integer;  // milliseconds
    
    class function CreateSuccess(const AResult: string = ''): TJobResult; static;
    class function CreateFailure(const AError: string): TJobResult; static;
  end;

  /// <summary>Job definition</summary>
  TJob = class
  private
    FId: TJobId;
    FJobType: string;
    FData: TJobData;
    FPriority: TJobPriority;
    FStatus: TJobStatus;
    FProgress: Integer;
    FProgressMessage: string;
    FRetryPolicy: TRetryPolicy;
    FAttempt: Integer;
    FMaxAttempts: Integer;
    FCreatedAt: TDateTime;
    FScheduledAt: TDateTime;
    FStartedAt: TDateTime;
    FCompletedAt: TDateTime;
    FNextRetryAt: TDateTime;
    FTimeout: Integer;
    FResult: TJobResult;
    FTags: TArray<string>;
    FDependencies: TArray<TJobId>;
    FMetadata: TDictionary<string, string>;
    FQueue: TWorkerQueue;
    FOnProgress: TJobProgressCallback;
    FOnCompletion: TJobCompletionCallback;
    
    function GetDataValue(const AKey: string): Variant;
    procedure SetDataValue(const AKey: string; const AValue: Variant);
  public
    constructor Create(const AJobType: string);
    destructor Destroy; override;
    
    /// <summary>Generate unique job ID</summary>
    class function GenerateId: TJobId;
    
    /// <summary>Set job data</summary>
    function WithData(const AKey: string; const AValue: Variant): TJob; overload;
    function WithData(AData: TJobData): TJob; overload;
    
    /// <summary>Set priority</summary>
    function WithPriority(APriority: TJobPriority): TJob;
    
    /// <summary>Set retry policy</summary>
    function WithRetryPolicy(APolicy: TRetryPolicy): TJob;
    
    /// <summary>Schedule for future execution</summary>
    function ScheduleAt(ATime: TDateTime): TJob;
    function DelayFor(ASeconds: Integer): TJob;
    
    /// <summary>Set timeout</summary>
    function WithTimeout(ATimeoutMs: Integer): TJob;
    
    /// <summary>Add tag</summary>
    function WithTag(const ATag: string): TJob;
    
    /// <summary>Add dependency</summary>
    function DependsOn(const AJobId: TJobId): TJob;
    
    /// <summary>Set metadata</summary>
    function WithMetadata(const AKey, AValue: string): TJob;
    
    /// <summary>Set progress callback</summary>
    function OnProgress(ACallback: TJobProgressCallback): TJob;
    
    /// <summary>Set completion callback</summary>
    function OnComplete(ACallback: TJobCompletionCallback): TJob;
    
    /// <summary>Report progress</summary>
    procedure ReportProgress(AProgress: Integer; const AMessage: string = '');
    
    /// <summary>Check if can retry</summary>
    function CanRetry: Boolean;
    
    /// <summary>Prepare for retry</summary>
    procedure PrepareRetry;
    
    /// <summary>Create from JSON</summary>
    class function FromJSON(AJSON: TJSONObject): TJob;
    /// <summary>Export to JSON</summary>
    function ToJSON: TJSONObject;
    
    property Id: TJobId read FId;
    property JobType: string read FJobType;
    property Data: TJobData read FData;
    property DataValue[const AKey: string]: Variant read GetDataValue write SetDataValue;
    property Priority: TJobPriority read FPriority write FPriority;
    property Status: TJobStatus read FStatus write FStatus;
    property Progress: Integer read FProgress;
    property ProgressMessage: string read FProgressMessage;
    property RetryPolicy: TRetryPolicy read FRetryPolicy;
    property Attempt: Integer read FAttempt;
    property MaxAttempts: Integer read FMaxAttempts write FMaxAttempts;
    property CreatedAt: TDateTime read FCreatedAt;
    property ScheduledAt: TDateTime read FScheduledAt write FScheduledAt;
    property StartedAt: TDateTime read FStartedAt write FStartedAt;
    property CompletedAt: TDateTime read FCompletedAt write FCompletedAt;
    property NextRetryAt: TDateTime read FNextRetryAt write FNextRetryAt;
    property Timeout: Integer read FTimeout write FTimeout;
    property Result: TJobResult read FResult write FResult;
    property Tags: TArray<string> read FTags;
    property Dependencies: TArray<TJobId> read FDependencies;
    property Metadata: TDictionary<string, string> read FMetadata;
    property Queue: TWorkerQueue read FQueue write FQueue;
  end;

  /// <summary>B4（WO-20260919-AUDIT-乙）：handler 超时执行的跨线程异常移交容器，
  /// 承接原 TJobHandlerThread.FError 的线程所有权语义。
  /// Capture 在线程体内于结束前写入；Take 转移所有权给调用方；
  /// 未被 Take 则由 Destroy 释放——Evacuate 抛弃路径经接口引用计数归零，无泄漏无悬挂。</summary>
  IJobErrorSink = interface
    ['{B7E4C012-6A3B-4C1E-9D2F-3F5A8C1E6B20}']
    procedure Capture(AError: Exception);
    function Take: Exception;
  end;

  TJobErrorSink = class(TInterfacedObject, IJobErrorSink)
  private
    FError: Exception;
    FTaken: Boolean;
  public
    destructor Destroy; override;
    procedure Capture(AError: Exception);
    function Take: Exception;
  end;

  /// <summary>Worker thread</summary>
  TWorkerThread = class(TThread)
  private
    FQueue: TWorkerQueue;
    FCurrentJob: TJob;
    FWorkerId: Integer;
    FIdle: Boolean;
    FProcessedCount: Integer;
    FErrorCount: Integer;
    FStartedAt: TDateTime;
  protected
    procedure Execute; override;
  public
    constructor Create(AQueue: TWorkerQueue; AWorkerId: Integer);
    
    property WorkerId: Integer read FWorkerId;
    property CurrentJob: TJob read FCurrentJob;
    property IsIdle: Boolean read FIdle;
    property ProcessedCount: Integer read FProcessedCount;
    property ErrorCount: Integer read FErrorCount;
    property StartedAt: TDateTime read FStartedAt;
  end;

  /// <summary>Queue statistics</summary>
  TQueueStats = record
    TotalJobs: Integer;
    PendingJobs: Integer;
    RunningJobs: Integer;
    CompletedJobs: Integer;
    FailedJobs: Integer;
    DeadLetterJobs: Integer;
    ActiveWorkers: Integer;
    IdleWorkers: Integer;
    TotalProcessed: Integer;
    TotalErrors: Integer;
    AverageProcessingTime: Double;
    Uptime: TDateTime;
  end;

  /// <summary>Job storage interface</summary>
  IJobStorage = interface
    ['{1E86A651-FC64-4564-894D-DC32BF31A9B3}']
    procedure SaveJob(const AJob: TJob);
    procedure DeleteJob(const AJobId: TJobId);
    function LoadJob(const AJobId: TJobId): TJob;
    function LoadPendingJobs: TObjectList<TJob>;
    function LoadJobsByStatus(AStatus: TJobStatus): TObjectList<TJob>;
    procedure Clear;
  end;

  /// <summary>Memory job storage</summary>
  TMemoryJobStorage = class(TInterfacedObject, IJobStorage)
  private
    FJobs: TObjectDictionary<TJobId, TJob>;
    FLock: TCriticalSection;
  public
    constructor Create;
    destructor Destroy; override;
    
    procedure SaveJob(const AJob: TJob);
    procedure DeleteJob(const AJobId: TJobId);
    function LoadJob(const AJobId: TJobId): TJob;
    function LoadPendingJobs: TObjectList<TJob>;
    function LoadJobsByStatus(AStatus: TJobStatus): TObjectList<TJob>;
    procedure Clear;
  end;

  /// <summary>File-based job storage</summary>
  TFileJobStorage = class(TInterfacedObject, IJobStorage)
  private
    FDirectory: string;
    FLock: TCriticalSection;
    FLockFilePath: string;  // BUG-117 FIX: 进程间文件锁路径

    function GetJobPath(const AJobId: TJobId): string;
    function AcquireFileLock: THandle;  // BUG-117 FIX: 获取进程间文件锁
    procedure ReleaseFileLock(AHandle: THandle);  // BUG-117 FIX: 释放进程间文件锁
  public
    constructor Create(const ADirectory: string);
    destructor Destroy; override;
    
    procedure SaveJob(const AJob: TJob);
    procedure DeleteJob(const AJobId: TJobId);
    function LoadJob(const AJobId: TJobId): TJob;
    function LoadPendingJobs: TObjectList<TJob>;
    function LoadJobsByStatus(AStatus: TJobStatus): TObjectList<TJob>;
    procedure Clear;
  end;

  /// <summary>Queue event</summary>
  TQueueEvent = procedure(Sender: TObject; const AJob: TJob) of object;
  
  /// <summary>Queue error event</summary>
  TQueueErrorEvent = procedure(Sender: TObject; const AJob: TJob; const AError: Exception) of object;

  /// <summary>Worker queue</summary>
  TWorkerQueue = class
  private
    FName: string;
    FHandlers: TDictionary<string, TJobHandler>;
    FJobs: TObjectDictionary<TJobId, TJob>;
    FPendingQueue: TList<TJob>;
    FWorkers: TObjectList<TWorkerThread>;
    FStorage: IJobStorage;
    FLock: TCriticalSection;
    FJobAvailable: TEvent;
    FShutdownEvent: TEvent;
    FMaxWorkers: Integer;
    FMinWorkers: Integer;  // BUG-056 FIX: 最小工作线程数
    FMaxPendingJobs: Integer;
    FDefaultRetryPolicy: TRetryPolicy;
    FDefaultTimeout: Integer;
    FPaused: Boolean;
    FShuttingDown: Boolean;
    FStartedAt: TDateTime;
    FTotalProcessed: Int64;
    FTotalErrors: Int64;
    FTotalProcessingTime: Int64;
    // BUG-056 FIX: 动态线程池调整相关字段
    FAutoScale: Boolean;
    FScaleUpThreshold: Double;    // 队列饱和度超过此值时增加线程
    FScaleDownThreshold: Double;  // 空闲率超过此值时减少线程
    FLastScaleTime: TDateTime;
    FScaleCooldownMs: Integer;    // 调整冷却时间(毫秒)
    
    FOnJobQueued: TQueueEvent;
    FOnJobStarted: TQueueEvent;
    FOnJobCompleted: TQueueEvent;
    FOnJobFailed: TQueueEvent;
    FOnJobRetrying: TQueueEvent;
    FOnError: TQueueErrorEvent;
    
    function GetNextJob: TJob;
    procedure ProcessJob(AJob: TJob);
    procedure MoveToDeadLetter(AJob: TJob);
    function AreDependenciesMet(const AJob: TJob): Boolean;
    procedure SortPendingQueue;
    procedure CheckAutoScale;  // BUG-056 FIX: 检查并执行自动调整

    function GetStats: TQueueStats;
    function GetActiveWorkerCount: Integer;
  public
    constructor Create(const AName: string = 'default'; AMaxWorkers: Integer = 4);
    destructor Destroy; override;
    
    /// <summary>Register job handler</summary>
    procedure RegisterHandler(const AJobType: string; AHandler: TJobHandler);
    
    /// <summary>Unregister job handler</summary>
    procedure UnregisterHandler(const AJobType: string);
    
    /// <summary>Create a new job</summary>
    function CreateJob(const AJobType: string): TJob;
    
    /// <summary>Enqueue a job</summary>
    function Enqueue(AJob: TJob): TJobId;
    
    /// <summary>Enqueue job with data</summary>
    function EnqueueJob(const AJobType: string; AData: TJobData = nil): TJobId;
    
    /// <summary>Schedule job for later</summary>
    function Schedule(AJob: TJob; ATime: TDateTime): TJobId;
    
    /// <summary>Get job by ID</summary>
    function GetJob(const AJobId: TJobId): TJob;
    
    /// <summary>Get job status</summary>
    function GetJobStatus(const AJobId: TJobId): TJobStatus;
    
    /// <summary>Cancel a job</summary>
    function CancelJob(const AJobId: TJobId): Boolean;
    
    /// <summary>Retry a failed job</summary>
    function RetryJob(const AJobId: TJobId): Boolean;
    
    /// <summary>Get jobs by status</summary>
    function GetJobsByStatus(AStatus: TJobStatus): TArray<TJob>;
    
    /// <summary>Get jobs by tag</summary>
    function GetJobsByTag(const ATag: string): TArray<TJob>;
    
    /// <summary>Get pending job count</summary>
    function GetPendingCount: Integer;
    
    /// <summary>Clear completed jobs</summary>
    procedure ClearCompletedJobs;
    
    /// <summary>Clear all jobs</summary>
    procedure ClearAllJobs;
    
    /// <summary>Start processing</summary>
    procedure Start;
    
    /// <summary>Stop processing.
    /// AWaitForCompletion=True waits for worker threads to exit (default).
    /// Note: this terminates workers immediately and DOES NOT drain pending jobs.
    /// To drain pending jobs first, call DrainAndStop instead.</summary>
    procedure Stop(AWaitForCompletion: Boolean = True);

    /// <summary>Drain pending jobs then stop. Waits for queued jobs to be
    /// processed (up to ATimeoutMs), then stops worker threads.
    /// Returns True if all jobs drained, False if timed out.
    /// ATimeoutMs = -1 means wait indefinitely.</summary>
    function DrainAndStop(ATimeoutMs: Integer = 30000): Boolean;
    
    /// <summary>Pause processing</summary>
    procedure Pause;
    
    /// <summary>Resume processing</summary>
    procedure Resume;
    
    /// <summary>Wait for all jobs to complete</summary>
    procedure WaitForCompletion(ATimeoutMs: Integer = -1);
    
    /// <summary>Scale workers</summary>
    procedure SetWorkerCount(ACount: Integer);
    
    /// <summary>Load jobs from storage</summary>
    procedure LoadFromStorage;
    
    /// <summary>Save jobs to storage</summary>
    procedure SaveToStorage;
    
    property Name: string read FName;
    property MaxWorkers: Integer read FMaxWorkers write FMaxWorkers;
    property MinWorkers: Integer read FMinWorkers write FMinWorkers;  // BUG-056 FIX
    property MaxPendingJobs: Integer read FMaxPendingJobs write FMaxPendingJobs;
    property DefaultRetryPolicy: TRetryPolicy read FDefaultRetryPolicy write FDefaultRetryPolicy;
    property DefaultTimeout: Integer read FDefaultTimeout write FDefaultTimeout;
    property Storage: IJobStorage read FStorage write FStorage;
    property IsPaused: Boolean read FPaused;
    property IsShuttingDown: Boolean read FShuttingDown;
    property Stats: TQueueStats read GetStats;
    property ActiveWorkerCount: Integer read GetActiveWorkerCount;
    // BUG-056 FIX: 动态线程池调整属性
    property AutoScale: Boolean read FAutoScale write FAutoScale;
    property ScaleUpThreshold: Double read FScaleUpThreshold write FScaleUpThreshold;
    property ScaleDownThreshold: Double read FScaleDownThreshold write FScaleDownThreshold;
    property ScaleCooldownMs: Integer read FScaleCooldownMs write FScaleCooldownMs;
    
    property OnJobQueued: TQueueEvent read FOnJobQueued write FOnJobQueued;
    property OnJobStarted: TQueueEvent read FOnJobStarted write FOnJobStarted;
    property OnJobCompleted: TQueueEvent read FOnJobCompleted write FOnJobCompleted;
    property OnJobFailed: TQueueEvent read FOnJobFailed write FOnJobFailed;
    property OnJobRetrying: TQueueEvent read FOnJobRetrying write FOnJobRetrying;
    property OnError: TQueueErrorEvent read FOnError write FOnError;
  end;

  /// <summary>Job builder</summary>
  TJobBuilder = class
  private
    FJob: TJob;
  public
    constructor Create(const AJobType: string);
    
    function Data(const AKey: string; const AValue: Variant): TJobBuilder; overload;
    function Data(AData: TJobData): TJobBuilder; overload;
    function Priority(APriority: TJobPriority): TJobBuilder;
    function Retry(AMaxRetries: Integer): TJobBuilder;
    function RetryPolicy(APolicy: TRetryPolicy): TJobBuilder;
    function ScheduleAt(ATime: TDateTime): TJobBuilder;
    function DelayFor(ASeconds: Integer): TJobBuilder;
    function Timeout(ATimeoutMs: Integer): TJobBuilder;
    function Tag(const ATag: string): TJobBuilder;
    function DependsOn(const AJobId: TJobId): TJobBuilder;
    function Metadata(const AKey, AValue: string): TJobBuilder;
    function OnProgress(ACallback: TJobProgressCallback): TJobBuilder;
    function OnComplete(ACallback: TJobCompletionCallback): TJobBuilder;
    
    function Build: TJob;
  end;

  /// <summary>Global worker queue helper</summary>
  TWorkerQueues = class
  private
    class var FQueues: TObjectDictionary<string, TWorkerQueue>;
    class var FDefaultQueue: TWorkerQueue;
    class var FLock: TCriticalSection;
  public
    class constructor Create;
    class destructor Destroy;
    
    /// <summary>Get or create queue by name</summary>
    class function GetQueue(const AName: string = 'default'): TWorkerQueue;
    
    /// <summary>Register job handler on default queue</summary>
    class procedure RegisterHandler(const AJobType: string; AHandler: TJobHandler);
    
    /// <summary>Enqueue job on default queue</summary>
    class function Enqueue(AJob: TJob): TJobId; overload;
    class function Enqueue(const AJobType: string; AData: TJobData = nil): TJobId; overload;
    
    /// <summary>Create job builder</summary>
    class function Job(const AJobType: string): TJobBuilder;
    
    /// <summary>Start all queues</summary>
    class procedure StartAll;
    
    /// <summary>Stop all queues</summary>
    class procedure StopAll(AWaitForCompletion: Boolean = True);
    
    /// <summary>Default queue</summary>
    class property Default: TWorkerQueue read FDefaultQueue;
  end;

/// <summary>Global worker queue</summary>
function WorkerQueue(const AName: string = 'default'): TWorkerQueue;

implementation

uses
  System.Math,
  DeepBase.WorkerQueue.Storage,
  DeepBase.WorkerQueue.Scheduler;

var
  GDefaultQueue: TWorkerQueue = nil;
  GQueueLock: TCriticalSection = nil;

function WorkerQueue(const AName: string): TWorkerQueue;
begin
  Result := TWorkerQueues.GetQueue(AName);
end;

{ TRetryPolicy }

constructor TRetryPolicy.Create;
begin
  inherited;
  FStrategy := rsNone;
  FMaxRetries := 0;
  FInitialDelay := 1000;
  FMaxDelay := 60000;
  FMultiplier := 2.0;
  FJitterFactor := 0.1;
end;

function TRetryPolicy.GetDelay(AAttempt: Integer): Integer;
begin
  Result := CalculateRetryDelayMs(FStrategy, FInitialDelay, FMaxDelay,
    FMultiplier, FJitterFactor, AAttempt);
end;

class function TRetryPolicy.None: TRetryPolicy;
begin
  Result := TRetryPolicy.Create;
  Result.FStrategy := rsNone;
  Result.FMaxRetries := 0;
end;

class function TRetryPolicy.Immediate(AMaxRetries: Integer): TRetryPolicy;
begin
  Result := TRetryPolicy.Create;
  Result.FStrategy := rsImmediate;
  Result.FMaxRetries := AMaxRetries;
end;

class function TRetryPolicy.Fixed(AMaxRetries: Integer; ADelayMs: Integer): TRetryPolicy;
begin
  Result := TRetryPolicy.Create;
  Result.FStrategy := rsFixed;
  Result.FMaxRetries := AMaxRetries;
  Result.FInitialDelay := ADelayMs;
  Result.FJitterFactor := 0;
end;

class function TRetryPolicy.Exponential(AMaxRetries: Integer; AInitialDelayMs: Integer;
  AMaxDelayMs: Integer): TRetryPolicy;
begin
  Result := TRetryPolicy.Create;
  Result.FStrategy := rsExponential;
  Result.FMaxRetries := AMaxRetries;
  Result.FInitialDelay := AInitialDelayMs;
  Result.FMaxDelay := AMaxDelayMs;
end;

class function TRetryPolicy.Linear(AMaxRetries: Integer; ADelayIncrementMs: Integer): TRetryPolicy;
begin
  Result := TRetryPolicy.Create;
  Result.FStrategy := rsLinear;
  Result.FMaxRetries := AMaxRetries;
  Result.FInitialDelay := ADelayIncrementMs;
end;

{ TJobResult }

class function TJobResult.CreateSuccess(const AResult: string): TJobResult;
begin
  Result.Success := True;
  Result.ResultData := AResult;
  Result.ErrorMessage := '';
end;

class function TJobResult.CreateFailure(const AError: string): TJobResult;
begin
  Result.Success := False;
  Result.ResultData := '';
  Result.ErrorMessage := AError;
end;

{ TJob }

constructor TJob.Create(const AJobType: string);
begin
  inherited Create;
  FId := GenerateId;
  FJobType := AJobType;
  FData := TJSONObject.Create;
  FPriority := jpNormal;
  FStatus := jsPending;
  FProgress := 0;
  FRetryPolicy := TRetryPolicy.Create;
  FAttempt := 0;
  FMaxAttempts := 1;
  FCreatedAt := Now;
  FScheduledAt := 0;
  FTimeout := 0;
  FMetadata := TDictionary<string, string>.Create;
end;

destructor TJob.Destroy;
begin
  FreeAndNil(FMetadata);
  FreeAndNil(FRetryPolicy);
  FreeAndNil(FData);
  inherited;
end;

class function TJob.GenerateId: TJobId;
var
  LGUID: TGUID;
begin
  CreateGUID(LGUID);
  Result := 'job_' + Copy(GUIDToString(LGUID), 2, 36).Replace('-', '', [rfReplaceAll]).ToLower;
end;

function TJob.GetDataValue(const AKey: string): Variant;
begin
  Result := GetJobDataVariant(FData, AKey);
end;

procedure TJob.SetDataValue(const AKey: string; const AValue: Variant);
begin
  SetJobDataVariant(FData, AKey, AValue);
end;

function TJob.WithData(const AKey: string; const AValue: Variant): TJob;
begin
  SetDataValue(AKey, AValue);
  Result := Self;
end;

function TJob.WithData(AData: TJobData): TJob;
var
  LPair: TJSONPair;
begin
  if Assigned(AData) then
  begin
    for LPair in AData do
      FData.AddPair(TJSONPair(LPair.Clone));
  end;
  Result := Self;
end;

function TJob.WithPriority(APriority: TJobPriority): TJob;
begin
  FPriority := APriority;
  Result := Self;
end;

function TJob.WithRetryPolicy(APolicy: TRetryPolicy): TJob;
begin
  FreeAndNil(FRetryPolicy);
  FRetryPolicy := APolicy;
  FMaxAttempts := APolicy.MaxRetries + 1;
  Result := Self;
end;

function TJob.ScheduleAt(ATime: TDateTime): TJob;
begin
  FScheduledAt := ATime;
  FStatus := jsScheduled;
  Result := Self;
end;

function TJob.DelayFor(ASeconds: Integer): TJob;
begin
  Result := ScheduleAt(IncSecond(Now, ASeconds));
end;

function TJob.WithTimeout(ATimeoutMs: Integer): TJob;
begin
  FTimeout := ATimeoutMs;
  Result := Self;
end;

function TJob.WithTag(const ATag: string): TJob;
begin
  SetLength(FTags, Length(FTags) + 1);
  FTags[High(FTags)] := ATag;
  Result := Self;
end;

function TJob.DependsOn(const AJobId: TJobId): TJob;
begin
  SetLength(FDependencies, Length(FDependencies) + 1);
  FDependencies[High(FDependencies)] := AJobId;
  Result := Self;
end;

function TJob.WithMetadata(const AKey, AValue: string): TJob;
begin
  FMetadata.AddOrSetValue(AKey, AValue);
  Result := Self;
end;

function TJob.OnProgress(ACallback: TJobProgressCallback): TJob;
begin
  FOnProgress := ACallback;
  Result := Self;
end;

function TJob.OnComplete(ACallback: TJobCompletionCallback): TJob;
begin
  FOnCompletion := ACallback;
  Result := Self;
end;

procedure TJob.ReportProgress(AProgress: Integer; const AMessage: string);
begin
  FProgress := AProgress;
  FProgressMessage := AMessage;

  // REVIEW5-CORE-002: Progress callback must not fail the job.
  if Assigned(FOnProgress) then
  try
    FOnProgress(FId, AProgress, AMessage);
  except
  end;
end;

function TJob.CanRetry: Boolean;
begin
  Result := (FAttempt < FMaxAttempts) and (FRetryPolicy.Strategy <> rsNone);
end;

procedure TJob.PrepareRetry;
var
  LDelay: Integer;
begin
  Inc(FAttempt);
  FStatus := jsRetrying;
  FProgress := 0;
  FProgressMessage := '';
  
  LDelay := FRetryPolicy.GetDelay(FAttempt);
  if LDelay > 0 then
    FNextRetryAt := IncMilliSecond(Now, LDelay)
  else
    FNextRetryAt := Now;
end;

class function TJob.FromJSON(AJSON: TJSONObject): TJob;
var
  LSnap: TJobJsonSnapshot;
  I: Integer;
begin
  LSnap := ParseJobJsonSnapshot(AJSON);
  try
    Result := TJob.Create(LSnap.JobType);
    if LSnap.HasId then
      Result.FId := LSnap.Id;
    if Assigned(LSnap.Data) then
    begin
      FreeAndNil(Result.FData);
      Result.FData := LSnap.Data;
      LSnap.Data := nil;
    end;
    Result.FPriority := LSnap.Priority;
    Result.FStatus := LSnap.Status;
    Result.FAttempt := LSnap.Attempt;
    Result.FMaxAttempts := LSnap.MaxAttempts;
    Result.FTimeout := LSnap.Timeout;
    Result.FProgress := LSnap.Progress;
    Result.FCreatedAt := LSnap.CreatedAt;
    Result.FTags := LSnap.Tags;
    Result.FDependencies := LSnap.Dependencies;
    for I := 0 to High(LSnap.MetadataKeys) do
      Result.FMetadata.AddOrSetValue(LSnap.MetadataKeys[I], LSnap.MetadataValues[I]);
  finally
    LSnap.Data.Free;
  end;
end;

function TJob.ToJSON: TJSONObject;
begin
  Result := SerializeJobToJson(Self);
end;

{ TJobErrorSink }

destructor TJobErrorSink.Destroy;
begin
  FreeAndNil(FError);
  inherited;
end;

procedure TJobErrorSink.Capture(AError: Exception);
begin
  // 入参恒为克隆新对象（BUG-438：except 结束时 RTL 自动释放 E，不得持 E 本体）。
  // Take 后所有权已移交 raise/Free 方；被抛弃 handler 迟到的写入在此直接释放，杜绝双 free/泄漏
  if FTaken or (FError <> nil) then
  begin
    AError.Free;
    Exit;
  end;
  FError := AError;
end;

function TJobErrorSink.Take: Exception;
begin
  Result := FError;
  FError := nil;
  FTaken := True; // 所有权转移给调用方
end;

{ TWorkerThread }

constructor TWorkerThread.Create(AQueue: TWorkerQueue; AWorkerId: Integer);
begin
  inherited Create(True);
  FQueue := AQueue;
  FWorkerId := AWorkerId;
  FIdle := True;
  FProcessedCount := 0;
  FErrorCount := 0;
  FStartedAt := Now;
  FreeOnTerminate := False;
end;

procedure TWorkerThread.Execute;
var
  LJob: TJob;
begin
  while not Terminated do
  begin
    if FQueue.FPaused then
    begin
      Sleep(100);
      Continue;
    end;
    
    // Wait for job or shutdown
    case FQueue.FJobAvailable.WaitFor(100) of
      wrSignaled, wrTimeout:
        begin
          if Terminated or FQueue.FShuttingDown then
            Break;
            
          LJob := FQueue.GetNextJob;
          if Assigned(LJob) then
          begin
            FIdle := False;
            FCurrentJob := LJob;
            try
              FQueue.ProcessJob(LJob);
              Inc(FProcessedCount);
            except
              on E: Exception do
                Inc(FErrorCount);
            end;
            FCurrentJob := nil;
            FIdle := True;
          end;
        end;

      wrAbandoned, wrError:
        Break;
    end;
  end;
end;

{ TMemoryJobStorage }

constructor TMemoryJobStorage.Create;
begin
  inherited;
  // Storage snapshots references; TWorkerQueue.FJobs owns job instances.
  FJobs := TObjectDictionary<TJobId, TJob>.Create([]);
  FLock := TCriticalSection.Create;
end;

destructor TMemoryJobStorage.Destroy;
begin
  FreeAndNil(FLock);
  FreeAndNil(FJobs);
  inherited;
end;

procedure TMemoryJobStorage.SaveJob(const AJob: TJob);
begin
  FLock.Enter;
  try
    FJobs.AddOrSetValue(AJob.Id, AJob);
  finally
    FLock.Leave;
  end;
end;

procedure TMemoryJobStorage.DeleteJob(const AJobId: TJobId);
begin
  FLock.Enter;
  try
    FJobs.Remove(AJobId);
  finally
    FLock.Leave;
  end;
end;

function TMemoryJobStorage.LoadJob(const AJobId: TJobId): TJob;
begin
  FLock.Enter;
  try
    if not FJobs.TryGetValue(AJobId, Result) then
      Result := nil;
  finally
    FLock.Leave;
  end;
end;

function TMemoryJobStorage.LoadPendingJobs: TObjectList<TJob>;
begin
  Result := FilterJobsInMemory(FJobs, FLock, True, jsPending);
end;

function TMemoryJobStorage.LoadJobsByStatus(AStatus: TJobStatus): TObjectList<TJob>;
begin
  Result := FilterJobsInMemory(FJobs, FLock, False, AStatus);
end;

procedure TMemoryJobStorage.Clear;
begin
  FLock.Enter;
  try
    FJobs.Clear;
  finally
    FLock.Leave;
  end;
end;

{ TFileJobStorage }

constructor TFileJobStorage.Create(const ADirectory: string);
begin
  inherited Create;
  FDirectory := ADirectory;
  FLock := TCriticalSection.Create;

  if not TDirectory.Exists(FDirectory) then
    TDirectory.CreateDirectory(FDirectory);

  // BUG-117 FIX: 初始化进程间锁文件路径
  FLockFilePath := TPath.Combine(FDirectory, '.lock');
end;

destructor TFileJobStorage.Destroy;
begin
  FreeAndNil(FLock);
  inherited;
end;

function TFileJobStorage.GetJobPath(const AJobId: TJobId): string;
begin
  Result := TPath.Combine(FDirectory, AJobId + '.json');
end;

// BUG-117 FIX: delegate inter-process file lock and persistence helpers.
function TFileJobStorage.AcquireFileLock: THandle;
begin
  Result := AcquireJobFileLock(FLockFilePath);
end;

procedure TFileJobStorage.ReleaseFileLock(AHandle: THandle);
begin
  ReleaseJobFileLock(AHandle);
end;

procedure TFileJobStorage.SaveJob(const AJob: TJob);
begin
  SaveJobToDirectory(FDirectory, FLockFilePath, FLock, AJob);
end;

procedure TFileJobStorage.DeleteJob(const AJobId: TJobId);
begin
  DeleteJobFromDirectory(FDirectory, FLockFilePath, FLock, AJobId);
end;

function TFileJobStorage.LoadJob(const AJobId: TJobId): TJob;
begin
  Result := LoadJobFromDirectory(FDirectory, FLockFilePath, FLock, AJobId);
end;

function TFileJobStorage.LoadPendingJobs: TObjectList<TJob>;
begin
  Result := LoadJobsFromDirectoryPending(FDirectory, FLockFilePath, FLock);
end;

function TFileJobStorage.LoadJobsByStatus(AStatus: TJobStatus): TObjectList<TJob>;
begin
  Result := LoadJobsFromDirectoryByStatus(FDirectory, FLockFilePath, FLock, AStatus);
end;

procedure TFileJobStorage.Clear;
begin
  ClearJobDirectory(FDirectory, FLockFilePath, FLock);
end;

{ TWorkerQueue }

constructor TWorkerQueue.Create(const AName: string; AMaxWorkers: Integer);
begin
  inherited Create;
  FName := AName;
  FMaxWorkers := AMaxWorkers;
  FMinWorkers := 1;  // BUG-056 FIX: 默认最小1个工作线程
  FMaxPendingJobs := 10000;
  FDefaultTimeout := 300000; // 5 minutes
  FHandlers := TDictionary<string, TJobHandler>.Create;
  FJobs := TObjectDictionary<TJobId, TJob>.Create([doOwnsValues]);
  FPendingQueue := TList<TJob>.Create;
  FWorkers := TObjectList<TWorkerThread>.Create(True);
  FLock := TCriticalSection.Create;
  // BUG-055 FIX: 改为手动重置事件，防止多线程场景下信号丢失
  // 自动重置事件(ManualReset=False)只唤醒一个线程后就重置，
  // 导致队列中有多个作业时其他作业无法被及时处理
  FJobAvailable := TEvent.Create(nil, True, False, '');
  FShutdownEvent := TEvent.Create(nil, True, False, '');
  FDefaultRetryPolicy := TRetryPolicy.Exponential(3, 1000, 60000);
  FStorage := TMemoryJobStorage.Create;
  // BUG-056 FIX: 初始化动态线程池调整相关字段
  FAutoScale := False;  // 默认关闭自动调整
  FScaleUpThreshold := 0.8;    // 队列饱和度超过80%时增加线程
  FScaleDownThreshold := 0.2;  // 空闲率超过80%(即利用率低于20%)时减少线程
  FLastScaleTime := 0;
  FScaleCooldownMs := 5000;    // 5秒冷却时间
end;

destructor TWorkerQueue.Destroy;
begin
  Stop(True);
  FreeAndNil(FDefaultRetryPolicy);
  FreeAndNil(FShutdownEvent);
  FreeAndNil(FJobAvailable);
  FreeAndNil(FLock);
  FreeAndNil(FWorkers);
  FreeAndNil(FPendingQueue);
  FreeAndNil(FJobs);
  FreeAndNil(FHandlers);
  inherited;
end;

procedure TWorkerQueue.RegisterHandler(const AJobType: string; AHandler: TJobHandler);
begin
  FLock.Enter;
  try
    FHandlers.AddOrSetValue(AJobType, AHandler);
  finally
    FLock.Leave;
  end;
end;

procedure TWorkerQueue.UnregisterHandler(const AJobType: string);
begin
  FLock.Enter;
  try
    FHandlers.Remove(AJobType);
  finally
    FLock.Leave;
  end;
end;

function TWorkerQueue.CreateJob(const AJobType: string): TJob;
begin
  Result := TJob.Create(AJobType);
  Result.FQueue := Self;
  Result.WithRetryPolicy(TRetryPolicy.Create);
  Result.FRetryPolicy.FStrategy := FDefaultRetryPolicy.Strategy;
  Result.FRetryPolicy.FMaxRetries := FDefaultRetryPolicy.MaxRetries;
  Result.FRetryPolicy.FInitialDelay := FDefaultRetryPolicy.InitialDelay;
  Result.FRetryPolicy.FMaxDelay := FDefaultRetryPolicy.MaxDelay;
  Result.FRetryPolicy.FMultiplier := FDefaultRetryPolicy.Multiplier;
  Result.FMaxAttempts := FDefaultRetryPolicy.MaxRetries + 1;
  Result.FTimeout := FDefaultTimeout;
end;

function TWorkerQueue.Enqueue(AJob: TJob): TJobId;
begin
  FLock.Enter;
  try
    if FPendingQueue.Count >= FMaxPendingJobs then
      raise EWorkerQueueException.Create('Queue is full');
      
    AJob.FQueue := Self;
    if AJob.FStatus <> jsScheduled then
      AJob.FStatus := jsPending;
    FJobs.AddOrSetValue(AJob.Id, AJob);
    FPendingQueue.Add(AJob);
    SortPendingQueue;
    
    if Assigned(FStorage) then
      FStorage.SaveJob(AJob);
      
    if Assigned(FOnJobQueued) then
      FOnJobQueued(Self, AJob);
      
    Result := AJob.Id;
    FJobAvailable.SetEvent;
  finally
    FLock.Leave;
  end;
end;

function TWorkerQueue.EnqueueJob(const AJobType: string; AData: TJobData): TJobId;
var
  LJob: TJob;
begin
  LJob := CreateJob(AJobType);
  if Assigned(AData) then
    LJob.WithData(AData);
  Result := Enqueue(LJob);
end;

function TWorkerQueue.Schedule(AJob: TJob; ATime: TDateTime): TJobId;
begin
  AJob.ScheduleAt(ATime);
  Result := Enqueue(AJob);
end;

function TWorkerQueue.GetJob(const AJobId: TJobId): TJob;
begin
  FLock.Enter;
  try
    if not FJobs.TryGetValue(AJobId, Result) then
      Result := nil;
  finally
    FLock.Leave;
  end;
end;

function TWorkerQueue.GetJobStatus(const AJobId: TJobId): TJobStatus;
var
  LJob: TJob;
begin
  LJob := GetJob(AJobId);
  if Assigned(LJob) then
    Result := LJob.Status
  else
    Result := jsFailed;
end;

function TWorkerQueue.CancelJob(const AJobId: TJobId): Boolean;
var
  LJob: TJob;
begin
  Result := False;
  FLock.Enter;
  try
    if FJobs.TryGetValue(AJobId, LJob) then
    begin
      if LJob.Status in [jsPending, jsScheduled, jsRetrying] then
      begin
        LJob.FStatus := jsCancelled;
        FPendingQueue.Remove(LJob);
        Result := True;
        
        if Assigned(FStorage) then
          FStorage.SaveJob(LJob);
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

function TWorkerQueue.RetryJob(const AJobId: TJobId): Boolean;
var
  LJob: TJob;
begin
  Result := False;
  FLock.Enter;
  try
    if FJobs.TryGetValue(AJobId, LJob) then
    begin
      if LJob.Status in [jsFailed, jsDeadLetter] then
      begin
        LJob.FStatus := jsPending;
        LJob.FAttempt := 0;
        FPendingQueue.Add(LJob);
        SortPendingQueue;
        Result := True;
        
        if Assigned(FStorage) then
          FStorage.SaveJob(LJob);
          
        FJobAvailable.SetEvent;
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

function TWorkerQueue.GetJobsByStatus(AStatus: TJobStatus): TArray<TJob>;
begin
  FLock.Enter;
  try
    Result := CollectJobsByStatusSnapshot(FJobs, AStatus);
  finally
    FLock.Leave;
  end;
end;

function TWorkerQueue.GetJobsByTag(const ATag: string): TArray<TJob>;
begin
  FLock.Enter;
  try
    Result := CollectJobsByTagSnapshot(FJobs, ATag);
  finally
    FLock.Leave;
  end;
end;

function TWorkerQueue.GetPendingCount: Integer;
begin
  FLock.Enter;
  try
    Result := FPendingQueue.Count;
  finally
    FLock.Leave;
  end;
end;

procedure TWorkerQueue.ClearCompletedJobs;
var
  LToRemove: TArray<TJobId>;
  LJobId: TJobId;
begin
  FLock.Enter;
  try
    LToRemove := CollectCompletedJobIds(FJobs);
    for LJobId in LToRemove do
    begin
      FJobs.Remove(LJobId);
      if Assigned(FStorage) then
        FStorage.DeleteJob(LJobId);
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TWorkerQueue.ClearAllJobs;
begin
  FLock.Enter;
  try
    FPendingQueue.Clear;
    FJobs.Clear;
    if Assigned(FStorage) then
      FStorage.Clear;
  finally
    FLock.Leave;
  end;
end;

function TWorkerQueue.GetNextJob: TJob;
var
  LHasAvailableJobs: Boolean;
begin
  FLock.Enter;
  try
    Result := PopNextReadyJob(FPendingQueue, FJobs, LHasAvailableJobs);
    if LHasAvailableJobs then
      FJobAvailable.SetEvent
    else
      FJobAvailable.ResetEvent;
  finally
    FLock.Leave;
  end;
end;

function TWorkerQueue.AreDependenciesMet(const AJob: TJob): Boolean;
begin
  Result := AreJobDependenciesCompleted(AJob, FJobs);
end;

procedure TWorkerQueue.SortPendingQueue;
begin
  SortJobListByPriority(FPendingQueue);
end;

procedure TWorkerQueue.ProcessJob(AJob: TJob);
var
  LHandler: TJobHandler;
  LStartTime: TDateTime;
  LElapsed: Integer;
  LHandlerErr: Exception;
  LTimedOut: Boolean;
  LErrMsg: string;
begin
  FLock.Enter;
  try
    if not FHandlers.TryGetValue(AJob.JobType, LHandler) then
    begin
      AJob.FResult := TJobResult.CreateFailure('No handler registered for job type: ' + AJob.JobType);
      AJob.FStatus := jsFailed;
      Exit;
    end;
    AJob.FStatus := jsRunning;
    AJob.FStartedAt := Now;
    Inc(AJob.FAttempt);
  finally
    FLock.Leave;
  end;

  try
    if Assigned(FOnJobStarted) then
    try FOnJobStarted(Self, AJob); except end;
    if Assigned(FStorage) then
    try FStorage.SaveJob(AJob); except end;

    LStartTime := Now;
    try
      LHandlerErr := ExecuteJobHandlerWithTimeout(AJob, LHandler, LElapsed, LTimedOut);
      if (not LTimedOut) and Assigned(LHandlerErr) then
        raise LHandlerErr;

      if LTimedOut then
      begin
        LErrMsg := 'Job execution timed out after ' + IntToStr(AJob.Timeout) + 'ms';
        AJob.FResult := TJobResult.CreateFailure(LErrMsg);
        AJob.FResult.ExecutionTime := LElapsed;
        AtomicIncrement(FTotalErrors);
        FLock.Enter;
        try
          AJob.FStatus := jsFailed;
          AJob.FCompletedAt := Now;
        finally
          FLock.Leave;
        end;
        MoveToDeadLetter(AJob);
        if Assigned(FOnJobFailed) then
        try FOnJobFailed(Self, AJob); except end;
        if Assigned(AJob.FOnCompletion) then
        try AJob.FOnCompletion(AJob.Id, False, LErrMsg); except end;
      end
      else
      begin
        FLock.Enter;
        try
          AJob.FResult := TJobResult.CreateSuccess;
          AJob.FResult.ExecutionTime := LElapsed;
          AJob.FStatus := jsCompleted;
          AJob.FCompletedAt := Now;
        finally
          FLock.Leave;
        end;
        AtomicIncrement(FTotalProcessed);
        TInterlocked.Add(FTotalProcessingTime, LElapsed);
        if Assigned(FOnJobCompleted) then
        try FOnJobCompleted(Self, AJob); except end;
        if Assigned(AJob.FOnCompletion) then
        try AJob.FOnCompletion(AJob.Id, True, AJob.Result.ResultData); except end;
      end;
    except
      on E: Exception do
      begin
        LElapsed := MilliSecondsBetween(Now, LStartTime);
        AJob.FResult := TJobResult.CreateFailure(E.Message);
        AJob.FResult.ExecutionTime := LElapsed;
        AtomicIncrement(FTotalErrors);
        if Assigned(FOnError) then
        try FOnError(Self, AJob, E); except end;
        if AJob.CanRetry then
        begin
          AJob.PrepareRetry;
          FLock.Enter;
          try
            FPendingQueue.Add(AJob);
            SortPendingQueue;
          finally
            FLock.Leave;
          end;
          if Assigned(FOnJobRetrying) then
          try FOnJobRetrying(Self, AJob); except end;
        end
        else
        begin
          FLock.Enter;
          try
            AJob.FStatus := jsFailed;
            AJob.FCompletedAt := Now;
          finally
            FLock.Leave;
          end;
          MoveToDeadLetter(AJob);
          if Assigned(FOnJobFailed) then
          try FOnJobFailed(Self, AJob); except end;
          if Assigned(AJob.FOnCompletion) then
          try AJob.FOnCompletion(AJob.Id, False, E.Message); except end;
        end;
      end;
    end;
  finally
    if Assigned(FStorage) then
    try FStorage.SaveJob(AJob); except end;
  end;

  FLock.Enter;
  try
    if FPendingQueue.Count > 0 then
      FJobAvailable.SetEvent;
  finally
    FLock.Leave;
  end;
  CheckAutoScale;
end;

procedure TWorkerQueue.MoveToDeadLetter(AJob: TJob);
begin
  // BUG-010 FIX: Protect status changes with lock
  FLock.Enter;
  try
    AJob.FStatus := jsDeadLetter;
  finally
    FLock.Leave;
  end;
end;

procedure TWorkerQueue.Start;
var
  I: Integer;
  LWorker: TWorkerThread;
begin
  FLock.Enter;
  try
    if FWorkers.Count > 0 then
      Exit;
      
    FShuttingDown := False;
    FStartedAt := Now;
    FShutdownEvent.ResetEvent;
    
    for I := 1 to FMaxWorkers do
    begin
      LWorker := TWorkerThread.Create(Self, I);
      FWorkers.Add(LWorker);
      LWorker.Start;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TWorkerQueue.Stop(AWaitForCompletion: Boolean);
var
  LWorker: TWorkerThread;
  LSnapshot: TArray<TWorkerThread>;
  I: Integer;
begin
  FShuttingDown := True;
  FShutdownEvent.SetEvent;
  FJobAvailable.SetEvent;

  // WO-20260902 FIX-5: always join workers. Snapshot refs under lock, WaitFor
  // outside lock (workers may need FLock to finish ProcessJob), then Clear.
  // FWorkers is TObjectList(OwnsObjects=True) — Clear must run ONLY after WaitFor.
  FLock.Enter;
  try
    SetLength(LSnapshot, FWorkers.Count);
    for I := 0 to FWorkers.Count - 1 do
      LSnapshot[I] := FWorkers[I];
  finally
    FLock.Leave;
  end;

  for LWorker in LSnapshot do
  begin
    LWorker.Terminate;
    LWorker.WaitFor;
  end;

  FLock.Enter;
  try
    FWorkers.Clear;
  finally
    FLock.Leave;
  end;
end;

function TWorkerQueue.DrainAndStop(ATimeoutMs: Integer): Boolean;
begin
  if FShuttingDown then
    Exit(True);
  Result := WaitUntilQueueDrained(
    function: TQueueStats begin Result := GetStats; end,
    function: Boolean begin Result := FShuttingDown; end,
    ATimeoutMs, 50, False);
  Stop(True);
end;

procedure TWorkerQueue.Pause;
begin
  FPaused := True;
end;

procedure TWorkerQueue.Resume;
begin
  FPaused := False;
  FJobAvailable.SetEvent;
end;

procedure TWorkerQueue.WaitForCompletion(ATimeoutMs: Integer);
begin
  WaitUntilQueueDrained(
    function: TQueueStats begin Result := GetStats; end,
    function: Boolean begin Result := False; end,
    ATimeoutMs, 250, True);
end;

// BUG-056 FIX: 实现线程池动态调整
procedure TWorkerQueue.CheckAutoScale;
var
  LStats: TQueueStats;
  LNewCount: Integer;
  LElapsedMs: Int64;
  LTotalWorkers, LMaxWorkersLocal, LMinWorkersLocal: Integer;
begin
  if (not FAutoScale) or FShuttingDown or FPaused then Exit;
  if FLastScaleTime > 0 then
  begin
    LElapsedMs := MilliSecondsBetween(Now, FLastScaleTime);
    if LElapsedMs < FScaleCooldownMs then Exit;
  end;

  FLock.Enter;
  try
    LTotalWorkers := FWorkers.Count;
    LMaxWorkersLocal := FMaxWorkers;
    LMinWorkersLocal := FMinWorkers;
  finally
    FLock.Leave;
  end;

  LStats := GetStats;
  LNewCount := ComputeAutoScaleWorkerCount(LStats, LTotalWorkers,
    LMinWorkersLocal, LMaxWorkersLocal, FScaleUpThreshold, FScaleDownThreshold);
  if LNewCount <> LTotalWorkers then
  begin
    FLastScaleTime := Now;
    SetWorkerCount(LNewCount);
  end;
end;

procedure TWorkerQueue.SetWorkerCount(ACount: Integer);
var
  LWorker: TWorkerThread;
  LRemoved: TList<TWorkerThread>;
begin
  LRemoved := TList<TWorkerThread>.Create;
  try
    FLock.Enter;
    try
      while FWorkers.Count > ACount do
      begin
        // Extract keeps the thread alive; Delete would free (OwnsObjects=True).
        LWorker := FWorkers.Extract(FWorkers.Last);
        LWorker.Terminate;
        LRemoved.Add(LWorker);
      end;

      while FWorkers.Count < ACount do
      begin
        LWorker := TWorkerThread.Create(Self, FWorkers.Count + 1);
        FWorkers.Add(LWorker);
        LWorker.Start;
      end;

      FMaxWorkers := ACount;
    finally
      FLock.Leave;
    end;

    for LWorker in LRemoved do
    begin
      LWorker.WaitFor;
      LWorker.Free;
    end;
  finally
    LRemoved.Free;
  end;
end;

procedure TWorkerQueue.LoadFromStorage;
begin
  if not Assigned(FStorage) then Exit;
  FLock.Enter;
  try
    LoadPendingJobsIntoQueue(FStorage, FJobs, FPendingQueue, Self);
  finally
    FLock.Leave;
  end;
  if FPendingQueue.Count > 0 then
    FJobAvailable.SetEvent;
end;

procedure TWorkerQueue.SaveToStorage;
var
  LPair: TPair<TJobId, TJob>;
begin
  if not Assigned(FStorage) then
    Exit;
    
  FLock.Enter;
  try
    for LPair in FJobs do
      FStorage.SaveJob(LPair.Value);
  finally
    FLock.Leave;
  end;
end;

function TWorkerQueue.GetStats: TQueueStats;
begin
  FLock.Enter;
  try
    Result := BuildQueueStatsSnapshot(FJobs, FWorkers, FTotalProcessed,
      FTotalErrors, FTotalProcessingTime, FStartedAt);
  finally
    FLock.Leave;
  end;
end;

function TWorkerQueue.GetActiveWorkerCount: Integer;
var
  LWorker: TWorkerThread;
begin
  Result := 0;
  FLock.Enter;
  try
    for LWorker in FWorkers do
    begin
      if not LWorker.IsIdle then
        Inc(Result);
    end;
  finally
    FLock.Leave;
  end;
end;

{ TJobBuilder }

constructor TJobBuilder.Create(const AJobType: string);
begin
  inherited Create;
  FJob := TJob.Create(AJobType);
end;

function TJobBuilder.Data(const AKey: string; const AValue: Variant): TJobBuilder;
begin
  FJob.WithData(AKey, AValue);
  Result := Self;
end;

function TJobBuilder.Data(AData: TJobData): TJobBuilder;
begin
  FJob.WithData(AData);
  Result := Self;
end;

function TJobBuilder.Priority(APriority: TJobPriority): TJobBuilder;
begin
  FJob.WithPriority(APriority);
  Result := Self;
end;

function TJobBuilder.Retry(AMaxRetries: Integer): TJobBuilder;
begin
  FJob.WithRetryPolicy(TRetryPolicy.Exponential(AMaxRetries, DEFAULT_RETRY_DELAY_MS, DEFAULT_WORKER_TIMEOUT_MS));
  Result := Self;
end;

function TJobBuilder.RetryPolicy(APolicy: TRetryPolicy): TJobBuilder;
begin
  FJob.WithRetryPolicy(APolicy);
  Result := Self;
end;

function TJobBuilder.ScheduleAt(ATime: TDateTime): TJobBuilder;
begin
  FJob.ScheduleAt(ATime);
  Result := Self;
end;

function TJobBuilder.DelayFor(ASeconds: Integer): TJobBuilder;
begin
  FJob.DelayFor(ASeconds);
  Result := Self;
end;

function TJobBuilder.Timeout(ATimeoutMs: Integer): TJobBuilder;
begin
  FJob.WithTimeout(ATimeoutMs);
  Result := Self;
end;

function TJobBuilder.Tag(const ATag: string): TJobBuilder;
begin
  FJob.WithTag(ATag);
  Result := Self;
end;

function TJobBuilder.DependsOn(const AJobId: TJobId): TJobBuilder;
begin
  FJob.DependsOn(AJobId);
  Result := Self;
end;

function TJobBuilder.Metadata(const AKey, AValue: string): TJobBuilder;
begin
  FJob.WithMetadata(AKey, AValue);
  Result := Self;
end;

function TJobBuilder.OnProgress(ACallback: TJobProgressCallback): TJobBuilder;
begin
  FJob.OnProgress(ACallback);
  Result := Self;
end;

function TJobBuilder.OnComplete(ACallback: TJobCompletionCallback): TJobBuilder;
begin
  FJob.OnComplete(ACallback);
  Result := Self;
end;

function TJobBuilder.Build: TJob;
begin
  Result := FJob;
  FJob := nil;
end;

{ TWorkerQueues }

class constructor TWorkerQueues.Create;
begin
  FQueues := TObjectDictionary<string, TWorkerQueue>.Create([doOwnsValues]);
  FLock := TCriticalSection.Create;
end;

class destructor TWorkerQueues.Destroy;
begin
  StopAll(True);
  FreeAndNil(FLock);
  FreeAndNil(FQueues);
end;

class function TWorkerQueues.GetQueue(const AName: string): TWorkerQueue;
begin
  FLock.Enter;
  try
    if not FQueues.TryGetValue(AName, Result) then
    begin
      Result := TWorkerQueue.Create(AName);
      FQueues.Add(AName, Result);
      
      if AName = 'default' then
        FDefaultQueue := Result;
    end;
  finally
    FLock.Leave;
  end;
end;

class procedure TWorkerQueues.RegisterHandler(const AJobType: string; AHandler: TJobHandler);
begin
  GetQueue('default').RegisterHandler(AJobType, AHandler);
end;

class function TWorkerQueues.Enqueue(AJob: TJob): TJobId;
begin
  Result := GetQueue('default').Enqueue(AJob);
end;

class function TWorkerQueues.Enqueue(const AJobType: string; AData: TJobData): TJobId;
begin
  Result := GetQueue('default').EnqueueJob(AJobType, AData);
end;

class function TWorkerQueues.Job(const AJobType: string): TJobBuilder;
begin
  Result := TJobBuilder.Create(AJobType);
end;

class procedure TWorkerQueues.StartAll;
var
  LPair: TPair<string, TWorkerQueue>;
begin
  FLock.Enter;
  try
    for LPair in FQueues do
      LPair.Value.Start;
  finally
    FLock.Leave;
  end;
end;

class procedure TWorkerQueues.StopAll(AWaitForCompletion: Boolean);
var
  LPair: TPair<string, TWorkerQueue>;
begin
  FLock.Enter;
  try
    for LPair in FQueues do
      LPair.Value.Stop(AWaitForCompletion);
  finally
    FLock.Leave;
  end;
end;

initialization
  GQueueLock := TCriticalSection.Create;
  Randomize;
  
finalization
  FreeAndNil(GDefaultQueue);
  FreeAndNil(GQueueLock);

end.
