unit DeepBase.WorkerQueue.Scheduler;

{*******************************************************************************
  DeepBase.WorkerQueue.Scheduler - Retry Backoff, Priority Sort & Scaling Math
  Extracted from DeepBase.WorkerQueue to keep queue execution flow focused.
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Generics.Collections,
  System.Generics.Defaults,
  System.DateUtils,
  System.Math,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  DeepBase.ManagedWorker,
  DeepBase.WorkerQueue;

function CalculateRetryDelayMs(AStrategy: TRetryStrategy; AInitialDelay,
  AMaxDelay: Integer; AMultiplier, AJitterFactor: Double;
  AAttempt: Integer): Integer;

procedure SortJobListByPriority(AList: TList<TJob>);

function AreJobDependenciesCompleted(const AJob: TJob;
  AJobs: TObjectDictionary<TJobId, TJob>): Boolean;

function IsJobReadyToRun(const AJob: TJob;
  AJobs: TObjectDictionary<TJobId, TJob>): Boolean;

function ComputeAutoScaleWorkerCount(const AStats: TQueueStats;
  ATotalWorkers, AMinWorkers, AMaxWorkers: Integer;
  AScaleUpThreshold, AScaleDownThreshold: Double): Integer;

function BuildQueueStatsSnapshot(AJobs: TObjectDictionary<TJobId, TJob>;
  AWorkers: TObjectList<TWorkerThread>; ATotalProcessed, ATotalErrors,
  ATotalProcessingTime: Int64; AStartedAt: TDateTime): TQueueStats;

function ExecuteJobHandlerWithTimeout(const AJob: TJob;
  AHandler: TJobHandler; out AElapsedMs: Integer; out ATimedOut: Boolean): Exception;

function CollectJobsByStatusSnapshot(AJobs: TObjectDictionary<TJobId, TJob>;
  AStatus: TJobStatus): TArray<TJob>;

function CollectJobsByTagSnapshot(AJobs: TObjectDictionary<TJobId, TJob>;
  const ATag: string): TArray<TJob>;

function CollectCompletedJobIds(AJobs: TObjectDictionary<TJobId, TJob>): TArray<TJobId>;

function PopNextReadyJob(APendingQueue: TList<TJob>;
  AJobs: TObjectDictionary<TJobId, TJob>; out AHasMoreReady: Boolean): TJob;

function WaitUntilQueueDrained(const AGetStats: TFunc<TQueueStats>;
  const AIsShuttingDown: TFunc<Boolean>; ATimeoutMs, APollMs: Integer;
  ARaiseOnTimeout: Boolean): Boolean;

procedure LoadPendingJobsIntoQueue(const AStorage: IJobStorage;
  AJobs: TObjectDictionary<TJobId, TJob>; APendingQueue: TList<TJob>;
  AQueueOwner: TWorkerQueue);

implementation

function CalculateRetryDelayMs(AStrategy: TRetryStrategy; AInitialDelay,
  AMaxDelay: Integer; AMultiplier, AJitterFactor: Double;
  AAttempt: Integer): Integer;
var
  LDelay: Double;
  LJitter: Double;
begin
  case AStrategy of
    rsNone:
      Result := 0;
    rsImmediate:
      Result := 0;
    rsFixed:
      Result := AInitialDelay;
    rsExponential:
      begin
        LDelay := AInitialDelay * Power(AMultiplier, AAttempt - 1);
        Result := Min(Round(LDelay), AMaxDelay);
      end;
    rsLinear:
      begin
        LDelay := AInitialDelay * AAttempt;
        Result := Min(Round(LDelay), AMaxDelay);
      end;
  else
    Result := 0;
  end;

  if (Result > 0) and (AJitterFactor > 0) then
  begin
    LJitter := Result * AJitterFactor * (Random - 0.5) * 2;
    Result := Max(0, Result + Round(LJitter));
  end;
end;

procedure SortJobListByPriority(AList: TList<TJob>);
begin
  AList.Sort(TComparer<TJob>.Construct(
    function(const Left, Right: TJob): Integer
    begin
      Result := Ord(Right.Priority) - Ord(Left.Priority);
      if Result = 0 then
        Result := CompareDateTime(Left.CreatedAt, Right.CreatedAt);
    end
  ));
end;

function AreJobDependenciesCompleted(const AJob: TJob;
  AJobs: TObjectDictionary<TJobId, TJob>): Boolean;
var
  LDepId: TJobId;
  LDepJob: TJob;
begin
  Result := True;
  for LDepId in AJob.Dependencies do
  begin
    if AJobs.TryGetValue(LDepId, LDepJob) and (LDepJob.Status <> jsCompleted) then
      Exit(False);
  end;
end;

function IsJobReadyToRun(const AJob: TJob;
  AJobs: TObjectDictionary<TJobId, TJob>): Boolean;
begin
  if (AJob.Status = jsScheduled) and (AJob.ScheduledAt > Now) then
    Exit(False);
  if (AJob.Status = jsRetrying) and (AJob.NextRetryAt > Now) then
    Exit(False);
  if not AreJobDependenciesCompleted(AJob, AJobs) then
    Exit(False);
  Result := True;
end;

function ComputeAutoScaleWorkerCount(const AStats: TQueueStats;
  ATotalWorkers, AMinWorkers, AMaxWorkers: Integer;
  AScaleUpThreshold, AScaleDownThreshold: Double): Integer;
var
  LSaturation: Double;
  LIdleRate: Double;
begin
  Result := ATotalWorkers;
  if ATotalWorkers <= 0 then
    Exit;

  // BIZ2-010 fix: saturation = pending jobs per worker, clamped to [0,1].
  LSaturation := AStats.PendingJobs / Max(1, ATotalWorkers);
  if LSaturation < 0.0 then
    LSaturation := 0.0
  else if LSaturation > 1.0 then
    LSaturation := 1.0;

  LIdleRate := AStats.IdleWorkers / ATotalWorkers;

  if (LSaturation > AScaleUpThreshold) and (Result < AMaxWorkers) then
    Result := Min(Result + Max(1, Round((LSaturation - AScaleUpThreshold) * 5)), AMaxWorkers)
  else if (LIdleRate > (1 - AScaleDownThreshold)) and (Result > AMinWorkers) then
    Result := Max(Result - 1, AMinWorkers);
end;

function BuildQueueStatsSnapshot(AJobs: TObjectDictionary<TJobId, TJob>;
  AWorkers: TObjectList<TWorkerThread>; ATotalProcessed, ATotalErrors,
  ATotalProcessingTime: Int64; AStartedAt: TDateTime): TQueueStats;
var
  LPair: TPair<TJobId, TJob>;
  LWorker: TWorkerThread;
begin
  Result.TotalJobs := AJobs.Count;
  Result.PendingJobs := 0;
  Result.RunningJobs := 0;
  Result.CompletedJobs := 0;
  Result.FailedJobs := 0;
  Result.DeadLetterJobs := 0;

  for LPair in AJobs do
  begin
    case LPair.Value.Status of
      jsPending, jsScheduled, jsRetrying: Inc(Result.PendingJobs);
      jsRunning: Inc(Result.RunningJobs);
      jsCompleted: Inc(Result.CompletedJobs);
      jsFailed: Inc(Result.FailedJobs);
      jsDeadLetter: Inc(Result.DeadLetterJobs);
    end;
  end;

  Result.ActiveWorkers := 0;
  Result.IdleWorkers := 0;
  Result.TotalProcessed := ATotalProcessed;
  Result.TotalErrors := ATotalErrors;

  for LWorker in AWorkers do
  begin
    if LWorker.IsIdle then
      Inc(Result.IdleWorkers)
    else
      Inc(Result.ActiveWorkers);
  end;

  if ATotalProcessed > 0 then
    Result.AverageProcessingTime := ATotalProcessingTime / ATotalProcessed
  else
    Result.AverageProcessingTime := 0;

  Result.Uptime := AStartedAt;
end;

function ExecuteJobHandlerWithTimeout(const AJob: TJob;
  AHandler: TJobHandler; out AElapsedMs: Integer; out ATimedOut: Boolean): Exception;
var
  LStartTime: TDateTime;
  LTimeoutMs: Integer;
  LWorker: TManagedWorker;
  LErrSink: IJobErrorSink;
begin
  Result := nil;
  ATimedOut := False;
  LTimeoutMs := AJob.Timeout;
  LStartTime := Now;

  if LTimeoutMs > 0 then
  begin
    LErrSink := TJobErrorSink.Create;
    LWorker := TManagedWorker.Create(
      procedure
      begin
        try
          AHandler(AJob);
        except
          on E: Exception do
            LErrSink.Capture(Exception.Create(E.Message));
        end;
      end, 'JobHandler:' + AJob.JobType);
    LWorker.Start;

    ATimedOut := not LWorker.Wait(LTimeoutMs);
    if ATimedOut then
    begin
      LWorker.Evacuate;
      AElapsedMs := MilliSecondsBetween(Now, LStartTime);
      {$IFDEF MSWINDOWS}
      OutputDebugString(PChar(Format(
        'DeepBase.WorkerQueue: job timed out after %dms; handler evacuated to quarantine (worker slot released)',
        [LTimeoutMs])));
      {$ENDIF}
    end
    else
    begin
      AElapsedMs := MilliSecondsBetween(Now, LStartTime);
      Result := LErrSink.Take;
      LWorker.Free;
    end;
  end
  else
  begin
    try
      AHandler(AJob);
    finally
      AElapsedMs := MilliSecondsBetween(Now, LStartTime);
    end;
  end;
end;

function CollectJobsByStatusSnapshot(AJobs: TObjectDictionary<TJobId, TJob>;
  AStatus: TJobStatus): TArray<TJob>;
var
  LList: TList<TJob>;
  LPair: TPair<TJobId, TJob>;
begin
  LList := TList<TJob>.Create;
  try
    for LPair in AJobs do
      if LPair.Value.Status = AStatus then
        LList.Add(LPair.Value);
    Result := LList.ToArray;
  finally
    LList.Free;
  end;
end;

function CollectJobsByTagSnapshot(AJobs: TObjectDictionary<TJobId, TJob>;
  const ATag: string): TArray<TJob>;
var
  LList: TList<TJob>;
  LPair: TPair<TJobId, TJob>;
  LTagItem: string;
begin
  LList := TList<TJob>.Create;
  try
    for LPair in AJobs do
      for LTagItem in LPair.Value.Tags do
        if LTagItem = ATag then
        begin
          LList.Add(LPair.Value);
          Break;
        end;
    Result := LList.ToArray;
  finally
    LList.Free;
  end;
end;

function CollectCompletedJobIds(AJobs: TObjectDictionary<TJobId, TJob>): TArray<TJobId>;
var
  LList: TList<TJobId>;
  LPair: TPair<TJobId, TJob>;
begin
  LList := TList<TJobId>.Create;
  try
    for LPair in AJobs do
      if LPair.Value.Status in [jsCompleted, jsCancelled] then
        LList.Add(LPair.Key);
    Result := LList.ToArray;
  finally
    LList.Free;
  end;
end;

function PopNextReadyJob(APendingQueue: TList<TJob>;
  AJobs: TObjectDictionary<TJobId, TJob>; out AHasMoreReady: Boolean): TJob;
var
  I: Integer;
  LJob: TJob;
begin
  Result := nil;
  I := 0;
  while I < APendingQueue.Count do
  begin
    LJob := APendingQueue[I];
    if IsJobReadyToRun(LJob, AJobs) then
    begin
      Result := LJob;
      APendingQueue.Delete(I);
      Break;
    end;
    Inc(I);
  end;

  AHasMoreReady := False;
  for I := 0 to APendingQueue.Count - 1 do
    if IsJobReadyToRun(APendingQueue[I], AJobs) then
    begin
      AHasMoreReady := True;
      Break;
    end;
end;

function WaitUntilQueueDrained(const AGetStats: TFunc<TQueueStats>;
  const AIsShuttingDown: TFunc<Boolean>; ATimeoutMs, APollMs: Integer;
  ARaiseOnTimeout: Boolean): Boolean;
var
  LStartTime: TDateTime;
  LStats: TQueueStats;
  LSleepMs, LRemaining: Integer;
begin
  Result := True;
  LStartTime := Now;
  while not AIsShuttingDown() do
  begin
    LStats := AGetStats();
    if (LStats.PendingJobs = 0) and (LStats.RunningJobs = 0) then
      Exit(True);

    LSleepMs := APollMs;
    if ATimeoutMs >= 0 then
    begin
      LRemaining := ATimeoutMs - MilliSecondsBetween(Now, LStartTime);
      if LRemaining <= 0 then
      begin
        if ARaiseOnTimeout then
          raise EWorkerQueueException.Create('Timeout waiting for job completion');
        Exit(False);
      end;
      if LRemaining < LSleepMs then
        LSleepMs := Max(0, LRemaining);
    end;
    Sleep(LSleepMs);
  end;
end;

procedure LoadPendingJobsIntoQueue(const AStorage: IJobStorage;
  AJobs: TObjectDictionary<TJobId, TJob>; APendingQueue: TList<TJob>;
  AQueueOwner: TWorkerQueue);
var
  LJobs: TObjectList<TJob>;
  LJob: TJob;
begin
  LJobs := AStorage.LoadPendingJobs;
  try
    for LJob in LJobs do
    begin
      LJob.Queue := AQueueOwner;
      AJobs.AddOrSetValue(LJob.Id, LJob);
      if LJob.Status in [jsPending, jsScheduled, jsRetrying] then
        APendingQueue.Add(LJob);
    end;
    LJobs.OwnsObjects := False;
    SortJobListByPriority(APendingQueue);
  finally
    LJobs.Free;
  end;
end;

end.
