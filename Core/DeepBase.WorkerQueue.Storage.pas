unit DeepBase.WorkerQueue.Storage;

{*******************************************************************************
  DeepBase.WorkerQueue.Storage - Job JSON Codec & File Storage Helpers
  Extracted from DeepBase.WorkerQueue to keep core queue orchestration concise.
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.SyncObjs,
  System.JSON,
  System.IOUtils,
  System.DateUtils,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  DeepBase.WorkerQueue;

type
  TJobJsonSnapshot = record
    Id: TJobId;
    HasId: Boolean;
    JobType: string;
    Data: TJSONObject; // owned by caller after parse
    Priority: TJobPriority;
    Status: TJobStatus;
    Attempt: Integer;
    MaxAttempts: Integer;
    Timeout: Integer;
    Progress: Integer;
    CreatedAt: TDateTime;
    Tags: TArray<string>;
    Dependencies: TArray<TJobId>;
    MetadataKeys: TArray<string>;
    MetadataValues: TArray<string>;
  end;

function JobPriorityToStr(APriority: TJobPriority): string;
function StrToJobPriority(const AValue: string): TJobPriority;
function JobStatusToStr(AStatus: TJobStatus): string;
function StrToJobStatus(const AValue: string): TJobStatus;

function ParseJobJsonSnapshot(AJSON: TJSONObject): TJobJsonSnapshot;
function SerializeJobToJson(const AJob: TJob): TJSONObject;

function AcquireJobFileLock(const ALockFilePath: string): THandle;
procedure ReleaseJobFileLock(AHandle: THandle);
procedure SaveJobToDirectory(const ADirectory, ALockFilePath: string;
  ALock: TCriticalSection; const AJob: TJob);
procedure DeleteJobFromDirectory(const ADirectory, ALockFilePath: string;
  ALock: TCriticalSection; const AJobId: TJobId);
function LoadJobFromDirectory(const ADirectory, ALockFilePath: string;
  ALock: TCriticalSection; const AJobId: TJobId): TJob;
function LoadJobsFromDirectoryPending(const ADirectory, ALockFilePath: string;
  ALock: TCriticalSection): TObjectList<TJob>;
function LoadJobsFromDirectoryByStatus(const ADirectory, ALockFilePath: string;
  ALock: TCriticalSection; AStatus: TJobStatus): TObjectList<TJob>;
procedure ClearJobDirectory(const ADirectory, ALockFilePath: string;
  ALock: TCriticalSection);

function FilterJobsInMemory(AJobs: TObjectDictionary<TJobId, TJob>;
  ALock: TCriticalSection; APendingOnly: Boolean;
  AStatus: TJobStatus): TObjectList<TJob>;

procedure SetJobDataVariant(AData: TJSONObject; const AKey: string;
  const AValue: Variant);
function GetJobDataVariant(AData: TJSONObject; const AKey: string): Variant;

implementation

uses
  System.Variants;

function GetJobFilePath(const ADirectory: string; const AJobId: TJobId): string;
begin
  Result := TPath.Combine(ADirectory, AJobId + '.json');
end;

function JobPriorityToStr(APriority: TJobPriority): string;
begin
  case APriority of
    jpLowest: Result := 'lowest';
    jpLow: Result := 'low';
    jpHigh: Result := 'high';
    jpHighest: Result := 'highest';
    jpCritical: Result := 'critical';
  else
    Result := 'normal';
  end;
end;

function StrToJobPriority(const AValue: string): TJobPriority;
begin
  if AValue = 'lowest' then Result := jpLowest
  else if AValue = 'low' then Result := jpLow
  else if AValue = 'high' then Result := jpHigh
  else if AValue = 'highest' then Result := jpHighest
  else if AValue = 'critical' then Result := jpCritical
  else Result := jpNormal;
end;

function JobStatusToStr(AStatus: TJobStatus): string;
begin
  case AStatus of
    jsPending: Result := 'pending';
    jsScheduled: Result := 'scheduled';
    jsRunning: Result := 'running';
    jsCompleted: Result := 'completed';
    jsFailed: Result := 'failed';
    jsCancelled: Result := 'cancelled';
    jsRetrying: Result := 'retrying';
    jsDeadLetter: Result := 'deadletter';
  else
    Result := 'pending';
  end;
end;

function StrToJobStatus(const AValue: string): TJobStatus;
begin
  if AValue = 'scheduled' then Result := jsScheduled
  else if AValue = 'running' then Result := jsRunning
  else if AValue = 'completed' then Result := jsCompleted
  else if AValue = 'failed' then Result := jsFailed
  else if AValue = 'cancelled' then Result := jsCancelled
  else if AValue = 'retrying' then Result := jsRetrying
  else if AValue = 'deadletter' then Result := jsDeadLetter
  else Result := jsPending;
end;

function ParseJobJsonSnapshot(AJSON: TJSONObject): TJobJsonSnapshot;
var
  LTags, LDeps: TJSONArray;
  LData, LMetadata: TJSONObject;
  LPair: TJSONPair;
  I: Integer;
begin
  // BUG-107 FIX: validate required fields and bounded lengths.
  if AJSON = nil then
    raise EWorkerQueueException.Create('Invalid JSON: nil object');

  Result := Default(TJobJsonSnapshot);
  Result.JobType := AJSON.GetValue<string>('jobType', '');
  if Result.JobType = '' then
    raise EWorkerQueueException.Create('Invalid JSON: missing jobType');
  if Length(Result.JobType) > 256 then
    raise EWorkerQueueException.Create('Invalid JSON: jobType too long');

  if AJSON.TryGetValue<string>('id', Result.Id) then
  begin
    if Length(Result.Id) > 256 then
      raise EWorkerQueueException.Create('Invalid JSON: id too long');
    Result.HasId := True;
  end;

  if AJSON.TryGetValue<TJSONObject>('data', LData) then
    Result.Data := LData.Clone as TJSONObject;

  Result.Priority := StrToJobPriority(AJSON.GetValue<string>('priority', 'normal'));
  Result.Status := StrToJobStatus(AJSON.GetValue<string>('status', 'pending'));
  Result.Attempt := AJSON.GetValue<Integer>('attempt', 0);
  Result.MaxAttempts := AJSON.GetValue<Integer>('maxAttempts', 1);
  Result.Timeout := AJSON.GetValue<Integer>('timeout', 0);
  Result.Progress := AJSON.GetValue<Integer>('progress', 0);
  Result.CreatedAt := ISO8601ToDate(
    AJSON.GetValue<string>('createdAt', DateToISO8601(Now, False)), False);

  if AJSON.TryGetValue<TJSONArray>('tags', LTags) then
  begin
    SetLength(Result.Tags, LTags.Count);
    for I := 0 to LTags.Count - 1 do
      Result.Tags[I] := LTags.Items[I].Value;
  end;

  if AJSON.TryGetValue<TJSONArray>('dependencies', LDeps) then
  begin
    SetLength(Result.Dependencies, LDeps.Count);
    for I := 0 to LDeps.Count - 1 do
      Result.Dependencies[I] := LDeps.Items[I].Value;
  end;

  if AJSON.TryGetValue<TJSONObject>('metadata', LMetadata) then
  begin
    SetLength(Result.MetadataKeys, LMetadata.Count);
    SetLength(Result.MetadataValues, LMetadata.Count);
    I := 0;
    for LPair in LMetadata do
    begin
      Result.MetadataKeys[I] := LPair.JsonString.Value;
      Result.MetadataValues[I] := LPair.JsonValue.Value;
      Inc(I);
    end;
  end;
end;

function SerializeJobToJson(const AJob: TJob): TJSONObject;
var
  LTags, LDeps: TJSONArray;
  LMetadata: TJSONObject;
  LPair: TPair<string, string>;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.AddPair('id', AJob.Id);
  Result.AddPair('jobType', AJob.JobType);
  Result.AddPair('data', AJob.Data.Clone as TJSONObject);
  Result.AddPair('priority', JobPriorityToStr(AJob.Priority));
  Result.AddPair('status', JobStatusToStr(AJob.Status));
  Result.AddPair('attempt', TJSONNumber.Create(AJob.Attempt));
  Result.AddPair('maxAttempts', TJSONNumber.Create(AJob.MaxAttempts));
  Result.AddPair('timeout', TJSONNumber.Create(AJob.Timeout));
  Result.AddPair('progress', TJSONNumber.Create(AJob.Progress));
  Result.AddPair('createdAt', DateToISO8601(AJob.CreatedAt, False));

  if AJob.ScheduledAt > 0 then
    Result.AddPair('scheduledAt', DateToISO8601(AJob.ScheduledAt, False));
  if AJob.StartedAt > 0 then
    Result.AddPair('startedAt', DateToISO8601(AJob.StartedAt, False));
  if AJob.CompletedAt > 0 then
    Result.AddPair('completedAt', DateToISO8601(AJob.CompletedAt, False));

  LTags := TJSONArray.Create;
  for I := 0 to High(AJob.Tags) do
    LTags.Add(AJob.Tags[I]);
  Result.AddPair('tags', LTags);

  LDeps := TJSONArray.Create;
  for I := 0 to High(AJob.Dependencies) do
    LDeps.Add(AJob.Dependencies[I]);
  Result.AddPair('dependencies', LDeps);

  LMetadata := TJSONObject.Create;
  for LPair in AJob.Metadata do
    LMetadata.AddPair(LPair.Key, LPair.Value);
  Result.AddPair('metadata', LMetadata);
end;

function AcquireJobFileLock(const ALockFilePath: string): THandle;
{$IFDEF MSWINDOWS}
var
  LRetries: Integer;
begin
  Result := INVALID_HANDLE_VALUE;
  LRetries := 0;
  while LRetries < 50 do
  begin
    // BIZ2-011 fix: drop FILE_FLAG_DELETE_ON_CLOSE so lock sentinel persists safely.
    Result := CreateFile(
      PChar(ALockFilePath),
      GENERIC_READ or GENERIC_WRITE,
      0,
      nil,
      CREATE_ALWAYS,
      FILE_ATTRIBUTE_HIDDEN,
      0
    );
    if Result <> INVALID_HANDLE_VALUE then
      Exit;
    Inc(LRetries);
    Sleep(100);
  end;
end;
{$ELSE}
begin
  Result := 0;
end;
{$ENDIF}

procedure ReleaseJobFileLock(AHandle: THandle);
begin
  {$IFDEF MSWINDOWS}
  if AHandle <> INVALID_HANDLE_VALUE then
    CloseHandle(AHandle);
  {$ENDIF}
end;

procedure SaveJobToDirectory(const ADirectory, ALockFilePath: string;
  ALock: TCriticalSection; const AJob: TJob);
var
  LPath: string;
  LJSON: TJSONObject;
  LFileLock: THandle;
begin
  LFileLock := AcquireJobFileLock(ALockFilePath);
  try
    ALock.Enter;
    try
      LPath := GetJobFilePath(ADirectory, AJob.Id);
      LJSON := AJob.ToJSON;
      try
        TFile.WriteAllText(LPath, LJSON.Format(2), TEncoding.UTF8);
      finally
        LJSON.Free;
      end;
    finally
      ALock.Leave;
    end;
  finally
    ReleaseJobFileLock(LFileLock);
  end;
end;

procedure DeleteJobFromDirectory(const ADirectory, ALockFilePath: string;
  ALock: TCriticalSection; const AJobId: TJobId);
var
  LPath: string;
  LFileLock: THandle;
begin
  LFileLock := AcquireJobFileLock(ALockFilePath);
  try
    ALock.Enter;
    try
      LPath := GetJobFilePath(ADirectory, AJobId);
      if TFile.Exists(LPath) then
        TFile.Delete(LPath);
    finally
      ALock.Leave;
    end;
  finally
    ReleaseJobFileLock(LFileLock);
  end;
end;

function LoadJobFromDirectory(const ADirectory, ALockFilePath: string;
  ALock: TCriticalSection; const AJobId: TJobId): TJob;
var
  LPath, LContent: string;
  LJSON: TJSONObject;
  LFileLock: THandle;
begin
  Result := nil;
  LFileLock := AcquireJobFileLock(ALockFilePath);
  try
    ALock.Enter;
    try
      LPath := GetJobFilePath(ADirectory, AJobId);
      if not TFile.Exists(LPath) then
        Exit;
      LContent := TFile.ReadAllText(LPath, TEncoding.UTF8);
      LJSON := TJSONObject.ParseJSONValue(LContent) as TJSONObject;
      if Assigned(LJSON) then
      begin
        try
          Result := TJob.FromJSON(LJSON);
        finally
          LJSON.Free;
        end;
      end;
    finally
      ALock.Leave;
    end;
  finally
    ReleaseJobFileLock(LFileLock);
  end;
end;

function LoadJobsMatching(const ADirectory, ALockFilePath: string;
  ALock: TCriticalSection; APendingOnly: Boolean; AStatus: TJobStatus): TObjectList<TJob>;
var
  LFiles: TArray<string>;
  LFile, LContent: string;
  LJSON: TJSONObject;
  LJob: TJob;
  LFileLock: THandle;
  LMatch: Boolean;
begin
  Result := TObjectList<TJob>.Create(True);
  LFileLock := AcquireJobFileLock(ALockFilePath);
  try
    ALock.Enter;
    try
      if not TDirectory.Exists(ADirectory) then
        Exit;
      LFiles := TDirectory.GetFiles(ADirectory, '*.json');
      for LFile in LFiles do
      begin
        LContent := TFile.ReadAllText(LFile, TEncoding.UTF8);
        LJSON := TJSONObject.ParseJSONValue(LContent) as TJSONObject;
        if Assigned(LJSON) then
        begin
          try
            LJob := TJob.FromJSON(LJSON);
            if APendingOnly then
              LMatch := LJob.Status in [jsPending, jsScheduled, jsRetrying]
            else
              LMatch := LJob.Status = AStatus;
            if LMatch then
              Result.Add(LJob)
            else
              LJob.Free;
          finally
            LJSON.Free;
          end;
        end;
      end;
    finally
      ALock.Leave;
    end;
  finally
    ReleaseJobFileLock(LFileLock);
  end;
end;

function LoadJobsFromDirectoryPending(const ADirectory, ALockFilePath: string;
  ALock: TCriticalSection): TObjectList<TJob>;
begin
  Result := LoadJobsMatching(ADirectory, ALockFilePath, ALock, True, jsPending);
end;

function LoadJobsFromDirectoryByStatus(const ADirectory, ALockFilePath: string;
  ALock: TCriticalSection; AStatus: TJobStatus): TObjectList<TJob>;
begin
  Result := LoadJobsMatching(ADirectory, ALockFilePath, ALock, False, AStatus);
end;

procedure ClearJobDirectory(const ADirectory, ALockFilePath: string;
  ALock: TCriticalSection);
var
  LFiles: TArray<string>;
  LFile: string;
  LFileLock: THandle;
begin
  LFileLock := AcquireJobFileLock(ALockFilePath);
  try
    ALock.Enter;
    try
      if TDirectory.Exists(ADirectory) then
      begin
        LFiles := TDirectory.GetFiles(ADirectory, '*.json');
        for LFile in LFiles do
          TFile.Delete(LFile);
      end;
    finally
      ALock.Leave;
    end;
  finally
    ReleaseJobFileLock(LFileLock);
  end;
end;

function FilterJobsInMemory(AJobs: TObjectDictionary<TJobId, TJob>;
  ALock: TCriticalSection; APendingOnly: Boolean;
  AStatus: TJobStatus): TObjectList<TJob>;
var
  LPair: TPair<TJobId, TJob>;
begin
  Result := TObjectList<TJob>.Create(False);
  ALock.Enter;
  try
    for LPair in AJobs do
    begin
      if APendingOnly then
      begin
        if LPair.Value.Status in [jsPending, jsScheduled, jsRetrying] then
          Result.Add(LPair.Value);
      end
      else if LPair.Value.Status = AStatus then
        Result.Add(LPair.Value);
    end;
  finally
    ALock.Leave;
  end;
end;

procedure SetJobDataVariant(AData: TJSONObject; const AKey: string;
  const AValue: Variant);
begin
  if VarIsNull(AValue) then
    AData.RemovePair(AKey)
  else if VarIsNumeric(AValue) then
    AData.AddPair(AKey, TJSONNumber.Create(Double(AValue)))
  else if VarIsType(AValue, varBoolean) then
    AData.AddPair(AKey, TJSONBool.Create(Boolean(AValue)))
  else
    AData.AddPair(AKey, VarToStr(AValue));
end;

function GetJobDataVariant(AData: TJSONObject; const AKey: string): Variant;
var
  LValue: TJSONValue;
begin
  if AData.TryGetValue(AKey, LValue) then
  begin
    if LValue is TJSONNumber then
      Result := TJSONNumber(LValue).AsDouble
    else if LValue is TJSONBool then
      Result := TJSONBool(LValue).AsBoolean
    else
      Result := LValue.Value;
  end
  else
    Result := Null;
end;

end.
