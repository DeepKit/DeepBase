unit DeepBase.Feedback.Transport;

{*******************************************************************************
  DeepBase.Feedback.Transport - Feedback HTTP, SystemInfo, Logs & Offline Queue
  Extracted from DeepBase.Feedback (zero Vcl.*/FMX.* dependency).
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.Generics.Collections,
  System.JSON,
  System.SyncObjs,
  System.DateUtils,
  System.Net.HttpClient,
  System.Net.URLClient,
  System.IOUtils,
  System.Zip,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  DeepBase.Feedback;

function GetFeedbackJsonString(AJSON: TJSONObject; const AName: string;
  const ADefault: string = ''): string;
function GetFeedbackJsonObject(AJSON: TJSONObject; const AName: string): TJSONObject;
function GetFeedbackJsonArray(AJSON: TJSONObject; const AName: string): TJSONArray;
function FeedbackJsonStrToDateTime(const AValue: string;
  const ADefault: TDateTime): TDateTime;

function FbTypeToString(AType: TFeedbackType): string;
function FbStringToType(const AValue: string): TFeedbackType;
function FbStatusToString(AStatus: TFeedbackStatus): string;
function FbStringToStatus(const AValue: string): TFeedbackStatus;
function FbPriorityToString(APriority: TFeedbackPriority): string;
function FbStringToPriority(const AValue: string): TFeedbackPriority;

function CollectFeedbackSystemInfo: TSystemInfo;
function CollectRecentLogsToZip(ALogPaths: TStringList; ADays, AMaxSizeMB: Integer;
  const AOutputPath: string): Boolean;
function CalcFeedbackLogsSize(ALogPaths: TStringList): Int64;

function FeedbackHttpDoRequest(AHttpClient: THTTPClient; ALock: TCriticalSection;
  const AConfig: TFeedbackConfig; const AMethod, AEndpoint: string;
  ABody: TJSONObject): TJSONObject;
function FeedbackHttpUploadFile(AHttpClient: THTTPClient; ALock: TCriticalSection;
  const AConfig: TFeedbackConfig; const AEndpoint, AFilePath: string): TJSONObject;

procedure LoadFeedbackOfflineQueue(const AQueuePath: string; ALock: TCriticalSection;
  AItems: TObjectList<TFeedbackItem>);
procedure SaveFeedbackOfflineQueue(const AQueuePath: string; ALock: TCriticalSection;
  AItems: TObjectList<TFeedbackItem>);

function FbAttachmentToJson(const AInfo: TAttachmentInfo): TJSONObject;
function FbAttachmentFromJson(AJSON: TJSONObject): TAttachmentInfo;
function FbSystemInfoToJson(const AInfo: TSystemInfo): TJSONObject;
function FbSystemInfoFromJson(AJSON: TJSONObject): TSystemInfo;
function FbCommentToJson(AComment: TFeedbackComment): TJSONObject;
function FbCommentFromJson(AJSON: TJSONObject): TFeedbackComment;
function FbNotificationToJson(ANotif: TUserNotification): TJSONObject;
function FbNotificationFromJson(AJSON: TJSONObject): TUserNotification;
function FbValidateItem(AItem: TFeedbackItem): TArray<string>;
function FbItemToJson(AItem: TFeedbackItem): TJSONObject;
function FbItemFromJson(AJSON: TJSONObject): TFeedbackItem;

implementation

function GetFeedbackJsonString(AJSON: TJSONObject; const AName: string;
  const ADefault: string): string;
var
  LValue: TJSONValue;
begin
  Result := ADefault;
  if not Assigned(AJSON) then Exit;
  LValue := AJSON.GetValue(AName);
  if Assigned(LValue) then Result := LValue.Value;
end;

function GetFeedbackJsonObject(AJSON: TJSONObject; const AName: string): TJSONObject;
var
  LValue: TJSONValue;
begin
  Result := nil;
  if not Assigned(AJSON) then Exit;
  LValue := AJSON.GetValue(AName);
  if LValue is TJSONObject then Result := TJSONObject(LValue);
end;

function GetFeedbackJsonArray(AJSON: TJSONObject; const AName: string): TJSONArray;
var
  LValue: TJSONValue;
begin
  Result := nil;
  if not Assigned(AJSON) then Exit;
  LValue := AJSON.GetValue(AName);
  if LValue is TJSONArray then Result := TJSONArray(LValue);
end;

function FeedbackJsonStrToDateTime(const AValue: string;
  const ADefault: TDateTime): TDateTime;
var
  LValue: string;
  LFloat: Double;
  LFS: TFormatSettings;
begin
  LValue := Trim(AValue);
  if LValue = '' then Exit(ADefault);
  if TryStrToFloat(LValue, LFloat) then Exit(LFloat);
  LFS := TFormatSettings.Create;
  LFS.DecimalSeparator := '.';
  LFS.ThousandSeparator := ',';
  if TryStrToFloat(LValue, LFloat, LFS) then Exit(LFloat);
  Result := ISO8601ToDate(LValue);
end;

function FbTypeToString(AType: TFeedbackType): string;
begin
  case AType of
    ftBug: Result := 'Bug';
    ftFeature: Result := 'Feature';
    ftQuestion: Result := 'Question';
    ftImprovement: Result := 'Improvement';
    ftCrash: Result := 'Crash';
    ftPerformance: Result := 'Performance';
    ftOther: Result := 'Other';
  else
    Result := 'Other';
  end;
end;

function FbStringToType(const AValue: string): TFeedbackType;
var
  LOrd: Integer;
begin
  if TryStrToInt(AValue, LOrd) and (LOrd >= Ord(Low(TFeedbackType))) and
     (LOrd <= Ord(High(TFeedbackType))) then Exit(TFeedbackType(LOrd));
  if SameText(AValue, 'Bug') then Result := ftBug
  else if SameText(AValue, 'Feature') then Result := ftFeature
  else if SameText(AValue, 'Question') then Result := ftQuestion
  else if SameText(AValue, 'Improvement') then Result := ftImprovement
  else if SameText(AValue, 'Crash') then Result := ftCrash
  else if SameText(AValue, 'Performance') then Result := ftPerformance
  else Result := ftOther;
end;

function FbStatusToString(AStatus: TFeedbackStatus): string;
begin
  case AStatus of
    fsNew: Result := 'New';
    fsPending: Result := 'Pending';
    fsInProgress: Result := 'InProgress';
    fsResolved: Result := 'Resolved';
    fsClosed: Result := 'Closed';
    fsRejected: Result := 'Rejected';
  else
    Result := 'New';
  end;
end;

function FbStringToStatus(const AValue: string): TFeedbackStatus;
var
  LOrd: Integer;
begin
  if TryStrToInt(AValue, LOrd) and (LOrd >= Ord(Low(TFeedbackStatus))) and
     (LOrd <= Ord(High(TFeedbackStatus))) then Exit(TFeedbackStatus(LOrd));
  if SameText(AValue, 'New') then Result := fsNew
  else if SameText(AValue, 'Pending') then Result := fsPending
  else if SameText(AValue, 'InProgress') then Result := fsInProgress
  else if SameText(AValue, 'Resolved') then Result := fsResolved
  else if SameText(AValue, 'Closed') then Result := fsClosed
  else if SameText(AValue, 'Rejected') then Result := fsRejected
  else Result := fsNew;
end;

function FbPriorityToString(APriority: TFeedbackPriority): string;
begin
  case APriority of
    fpLow: Result := 'Low';
    fpNormal: Result := 'Normal';
    fpHigh: Result := 'High';
    fpCritical: Result := 'Critical';
  else
    Result := 'Normal';
  end;
end;

function FbStringToPriority(const AValue: string): TFeedbackPriority;
var
  LOrd: Integer;
begin
  if TryStrToInt(AValue, LOrd) and (LOrd >= Ord(Low(TFeedbackPriority))) and
     (LOrd <= Ord(High(TFeedbackPriority))) then Exit(TFeedbackPriority(LOrd));
  if SameText(AValue, 'Low') then Result := fpLow
  else if SameText(AValue, 'Normal') then Result := fpNormal
  else if SameText(AValue, 'High') then Result := fpHigh
  else if SameText(AValue, 'Critical') then Result := fpCritical
  else Result := fpNormal;
end;

function CollectFeedbackSystemInfo: TSystemInfo;
{$IFDEF MSWINDOWS}
var
  LMemStatus: TMemoryStatusEx;
  LFreeBytes, LTotalBytes, LTotalFreeBytes: Int64;
  LHome: string;
  LTZInfo: TTimeZoneInformation;
{$ENDIF}
begin
  Result := Default(TSystemInfo);
  {$IFDEF MSWINDOWS}
  Result.OSName := 'Windows';
  Result.OSVersion := TOSVersion.ToString;
  Result.CPUName := 'x86/x64 Processor';
  {$ENDIF}
  {$IFDEF MACOS} Result.OSName := 'macOS'; {$ENDIF}
  {$IFDEF LINUX} Result.OSName := 'Linux'; {$ENDIF}
  {$IFDEF ANDROID} Result.OSName := 'Android'; {$ENDIF}
  {$IFDEF IOS} Result.OSName := 'iOS'; {$ENDIF}
  {$IFNDEF MSWINDOWS}
  Result.OSVersion := 'Unknown';
  Result.CPUName := 'Unknown';
  {$ENDIF}
  {$IFDEF CPUX64}
  Result.OSArchitecture := 'x64';
  {$ELSE}
  Result.OSArchitecture := 'x86';
  {$ENDIF}
  Result.CPUCores := System.CPUCount;

  {$IFDEF MSWINDOWS}
  LMemStatus.dwLength := SizeOf(LMemStatus);
  if GlobalMemoryStatusEx(LMemStatus) then
  begin
    Result.RAMTotalMB := LMemStatus.ullTotalPhys div (1024 * 1024);
    Result.RAMFreeMB := LMemStatus.ullAvailPhys div (1024 * 1024);
  end;
  // CR-4708 fix: guard against empty GetHomePath.
  LHome := TPath.GetHomePath;
  if LHome.Length < 2 then LHome := 'C:';
  if GetDiskFreeSpaceEx(PChar(LHome[1] + ':\'),
    LFreeBytes, LTotalBytes, @LTotalFreeBytes) then
  begin
    Result.DiskTotalMB := LTotalBytes div (1024 * 1024);
    Result.DiskFreeMB := LFreeBytes div (1024 * 1024);
  end;
  Result.ScreenWidth := GetSystemMetrics(SM_CXSCREEN);
  Result.ScreenHeight := GetSystemMetrics(SM_CYSCREEN);
  GetTimeZoneInformation(LTZInfo);
  Result.TimeZone := LTZInfo.StandardName;
  {$ENDIF}

  Result.DelphiVersion := {$IFDEF VER350}'Delphi 11.x'{$ELSE}'Delphi'{$ENDIF};
  Result.UserLocale := IntToStr(TLanguages.UserDefaultLocale);
end;

function CollectRecentLogsToZip(ALogPaths: TStringList; ADays, AMaxSizeMB: Integer;
  const AOutputPath: string): Boolean;
var
  LZip: TZipFile;
  LPath, LFile: string;
  LFiles: TStringDynArray;
  LCutoffDate: TDateTime;
  LTotalSize, LMaxSize, LFileSize: Int64;
begin
  LCutoffDate := IncDay(Now, -ADays);
  LMaxSize := Int64(AMaxSizeMB) * 1024 * 1024;
  LTotalSize := 0;

  LZip := TZipFile.Create;
  try
    LZip.Open(AOutputPath, zmWrite);
    try
      for LPath in ALogPaths do
      begin
        if TDirectory.Exists(LPath) then
        begin
          LFiles := TDirectory.GetFiles(LPath, '*.log', TSearchOption.soAllDirectories);
          for LFile in LFiles do
          begin
            if TFile.GetLastWriteTime(LFile) >= LCutoffDate then
            begin
              LFileSize := TFile.GetSize(LFile);
              if LTotalSize + LFileSize <= LMaxSize then
              begin
                LZip.Add(LFile, TPath.GetFileName(LFile));
                LTotalSize := LTotalSize + LFileSize;
              end;
            end;
          end;
        end
        else if TFile.Exists(LPath) then
        begin
          if TFile.GetLastWriteTime(LPath) >= LCutoffDate then
          begin
            LFileSize := TFile.GetSize(LPath);
            if LTotalSize + LFileSize <= LMaxSize then
            begin
              LZip.Add(LPath, TPath.GetFileName(LPath));
              LTotalSize := LTotalSize + LFileSize;
            end;
          end;
        end;
      end;
      Result := True;
    finally
      LZip.Close;
    end;
  finally
    LZip.Free;
  end;
end;

function CalcFeedbackLogsSize(ALogPaths: TStringList): Int64;
var
  LPath, LFile: string;
  LFiles: TStringDynArray;
begin
  Result := 0;
  for LPath in ALogPaths do
  begin
    if TDirectory.Exists(LPath) then
    begin
      LFiles := TDirectory.GetFiles(LPath, '*.log', TSearchOption.soAllDirectories);
      for LFile in LFiles do
        Result := Result + TFile.GetSize(LFile);
    end
    else if TFile.Exists(LPath) then
      Result := Result + TFile.GetSize(LPath);
  end;
end;

function FeedbackHttpDoRequest(AHttpClient: THTTPClient; ALock: TCriticalSection;
  const AConfig: TFeedbackConfig; const AMethod, AEndpoint: string;
  ABody: TJSONObject): TJSONObject;
var
  LResponse: IHTTPResponse;
  LURL: string;
  LStream: TStringStream;
  LHeaders: TNetHeaders;
begin
  Result := nil;
  LURL := AConfig.ServiceURL + AEndpoint;
  SetLength(LHeaders, 3);
  LHeaders[0] := TNameValuePair.Create('Content-Type', 'application/json');
  LHeaders[1] := TNameValuePair.Create('X-API-Key', AConfig.ApiKey);
  LHeaders[2] := TNameValuePair.Create('X-User-Id', AConfig.UserId);

  ALock.Enter;
  try
    if AMethod = 'GET' then
      LResponse := AHttpClient.Get(LURL, nil, LHeaders)
    else if AMethod = 'POST' then
    begin
      LStream := TStringStream.Create('', TEncoding.UTF8);
      try
        if Assigned(ABody) then
          LStream.WriteString(ABody.ToJSON);
        LStream.Position := 0;
        LResponse := AHttpClient.Post(LURL, LStream, nil, LHeaders);
      finally
        LStream.Free;
      end;
    end
    else if AMethod = 'PUT' then
    begin
      LStream := TStringStream.Create('', TEncoding.UTF8);
      try
        if Assigned(ABody) then
          LStream.WriteString(ABody.ToJSON);
        LStream.Position := 0;
        LResponse := AHttpClient.Put(LURL, LStream, nil, LHeaders);
      finally
        LStream.Free;
      end;
    end
    else if AMethod = 'DELETE' then
      LResponse := AHttpClient.Delete(LURL, nil, LHeaders);

    if Assigned(LResponse) and (LResponse.StatusCode = 200) and
       (LResponse.ContentAsString <> '') then
      Result := TJSONObject.ParseJSONValue(LResponse.ContentAsString) as TJSONObject;
  finally
    ALock.Leave;
  end;
end;

function FeedbackHttpUploadFile(AHttpClient: THTTPClient; ALock: TCriticalSection;
  const AConfig: TFeedbackConfig; const AEndpoint, AFilePath: string): TJSONObject;
var
  LResponse: IHTTPResponse;
  LURL: string;
  LStream: TFileStream;
  LHeaders: TNetHeaders;
begin
  Result := nil;
  LURL := AConfig.ServiceURL + AEndpoint;
  if not TFile.Exists(AFilePath) then Exit;

  SetLength(LHeaders, 3);
  LHeaders[0] := TNameValuePair.Create('Content-Type', 'application/octet-stream');
  LHeaders[1] := TNameValuePair.Create('X-API-Key', AConfig.ApiKey);
  LHeaders[2] := TNameValuePair.Create('X-File-Name', TPath.GetFileName(AFilePath));

  ALock.Enter;
  try
    LStream := TFileStream.Create(AFilePath, fmOpenRead or fmShareDenyWrite);
    try
      LResponse := AHttpClient.Post(LURL, LStream, nil, LHeaders);
      if (LResponse.StatusCode = 200) and (LResponse.ContentAsString <> '') then
        Result := TJSONObject.ParseJSONValue(LResponse.ContentAsString) as TJSONObject;
    finally
      LStream.Free;
    end;
  finally
    ALock.Leave;
  end;
end;

procedure LoadFeedbackOfflineQueue(const AQueuePath: string; ALock: TCriticalSection;
  AItems: TObjectList<TFeedbackItem>);
var
  LContent: string;
  LJSON: TJSONArray;
  I: Integer;
begin
  if (AQueuePath = '') or (not TFile.Exists(AQueuePath)) then Exit;
  ALock.Enter;
  try
    LContent := TFile.ReadAllText(AQueuePath, TEncoding.UTF8);
    LJSON := TJSONObject.ParseJSONValue(LContent) as TJSONArray;
    try
      if Assigned(LJSON) then
        for I := 0 to LJSON.Count - 1 do
          AItems.Add(TFeedbackItem.FromJSON(LJSON.Items[I] as TJSONObject));
    finally
      LJSON.Free;
    end;
  finally
    ALock.Leave;
  end;
end;

procedure SaveFeedbackOfflineQueue(const AQueuePath: string; ALock: TCriticalSection;
  AItems: TObjectList<TFeedbackItem>);
var
  LJSON: TJSONArray;
  I: Integer;
begin
  if AQueuePath = '' then Exit;
  ALock.Enter;
  try
    LJSON := TJSONArray.Create;
    try
      for I := 0 to AItems.Count - 1 do
        LJSON.Add(AItems[I].ToJSON);
      TFile.WriteAllText(AQueuePath, LJSON.ToJSON, TEncoding.UTF8);
    finally
      LJSON.Free;
    end;
  finally
    ALock.Leave;
  end;
end;

function FbAttachmentToJson(const AInfo: TAttachmentInfo): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('id', AInfo.Id);
  Result.AddPair('fileName', AInfo.FileName);
  Result.AddPair('fileSize', TJSONNumber.Create(AInfo.FileSize));
  Result.AddPair('mimeType', AInfo.MimeType);
  Result.AddPair('localPath', AInfo.LocalPath);
  Result.AddPair('remoteURL', AInfo.RemoteURL);
  if AInfo.UploadedAt > 0 then
    Result.AddPair('uploadedAt', DateToISO8601(AInfo.UploadedAt));
end;

function FbAttachmentFromJson(AJSON: TJSONObject): TAttachmentInfo;
var
  LUploadedStr: string;
begin
  Result.Id := AJSON.GetValue<string>('id', '');
  Result.FileName := AJSON.GetValue<string>('fileName', '');
  Result.FileSize := AJSON.GetValue<Int64>('fileSize', 0);
  Result.MimeType := AJSON.GetValue<string>('mimeType', 'application/octet-stream');
  Result.LocalPath := AJSON.GetValue<string>('localPath', '');
  Result.RemoteURL := AJSON.GetValue<string>('remoteURL', '');
  LUploadedStr := AJSON.GetValue<string>('uploadedAt', '');
  if LUploadedStr <> '' then
    Result.UploadedAt := FeedbackJsonStrToDateTime(LUploadedStr, 0)
  else
    Result.UploadedAt := 0;
end;

function FbSystemInfoToJson(const AInfo: TSystemInfo): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('osName', AInfo.OSName);
  Result.AddPair('osVersion', AInfo.OSVersion);
  Result.AddPair('osArchitecture', AInfo.OSArchitecture);
  Result.AddPair('cpuName', AInfo.CPUName);
  Result.AddPair('cpuCores', TJSONNumber.Create(AInfo.CPUCores));
  Result.AddPair('ramTotalMB', TJSONNumber.Create(AInfo.RAMTotalMB));
  Result.AddPair('ramFreeMB', TJSONNumber.Create(AInfo.RAMFreeMB));
  Result.AddPair('diskTotalMB', TJSONNumber.Create(AInfo.DiskTotalMB));
  Result.AddPair('diskFreeMB', TJSONNumber.Create(AInfo.DiskFreeMB));
  Result.AddPair('screenWidth', TJSONNumber.Create(AInfo.ScreenWidth));
  Result.AddPair('screenHeight', TJSONNumber.Create(AInfo.ScreenHeight));
  Result.AddPair('appVersion', AInfo.AppVersion);
  Result.AddPair('appBuildDate', AInfo.AppBuildDate);
  Result.AddPair('delphiVersion', AInfo.DelphiVersion);
  Result.AddPair('userLocale', AInfo.UserLocale);
  Result.AddPair('timeZone', AInfo.TimeZone);
end;

function FbSystemInfoFromJson(AJSON: TJSONObject): TSystemInfo;
begin
  Result.OSName := AJSON.GetValue<string>('osName', '');
  Result.OSVersion := AJSON.GetValue<string>('osVersion', '');
  Result.OSArchitecture := AJSON.GetValue<string>('osArchitecture', '');
  Result.CPUName := AJSON.GetValue<string>('cpuName', '');
  Result.CPUCores := AJSON.GetValue<Integer>('cpuCores', 0);
  Result.RAMTotalMB := AJSON.GetValue<Integer>('ramTotalMB', 0);
  Result.RAMFreeMB := AJSON.GetValue<Integer>('ramFreeMB', 0);
  Result.DiskTotalMB := AJSON.GetValue<Integer>('diskTotalMB', 0);
  Result.DiskFreeMB := AJSON.GetValue<Integer>('diskFreeMB', 0);
  Result.ScreenWidth := AJSON.GetValue<Integer>('screenWidth', 0);
  Result.ScreenHeight := AJSON.GetValue<Integer>('screenHeight', 0);
  Result.AppVersion := AJSON.GetValue<string>('appVersion', '');
  Result.AppBuildDate := AJSON.GetValue<string>('appBuildDate', '');
  Result.DelphiVersion := AJSON.GetValue<string>('delphiVersion', '');
  Result.UserLocale := AJSON.GetValue<string>('userLocale', '');
  Result.TimeZone := AJSON.GetValue<string>('timeZone', '');
end;

function FbCommentToJson(AComment: TFeedbackComment): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('id', AComment.Id);
  Result.AddPair('feedbackId', AComment.FeedbackId);
  Result.AddPair('authorId', AComment.AuthorId);
  Result.AddPair('authorName', AComment.AuthorName);
  Result.AddPair('content', AComment.Content);
  Result.AddPair('isStaff', TJSONBool.Create(AComment.IsStaff));
  Result.AddPair('createdAt', DateToISO8601(AComment.CreatedAt));
end;

function FbCommentFromJson(AJSON: TJSONObject): TFeedbackComment;
begin
  Result := TFeedbackComment.Create;
  try
    Result.Id := GetFeedbackJsonString(AJSON, 'id');
    Result.FeedbackId := GetFeedbackJsonString(AJSON, 'feedbackId');
    Result.AuthorId := GetFeedbackJsonString(AJSON, 'authorId');
    Result.AuthorName := GetFeedbackJsonString(AJSON, 'authorName');
    Result.Content := GetFeedbackJsonString(AJSON, 'content');
    Result.IsStaff := AJSON.GetValue<Boolean>('isStaff', False);
    Result.CreatedAt := FeedbackJsonStrToDateTime(GetFeedbackJsonString(AJSON, 'createdAt'), Result.CreatedAt);
  except
    Result.Free;
    raise;
  end;
end;

function FbNotificationToJson(ANotif: TUserNotification): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('id', ANotif.Id);
  Result.AddPair('notificationType', TJSONNumber.Create(Ord(ANotif.NotificationType)));
  Result.AddPair('title', ANotif.Title);
  Result.AddPair('message', ANotif.Message);
  Result.AddPair('feedbackId', ANotif.FeedbackId);
  Result.AddPair('isRead', TJSONBool.Create(ANotif.IsRead));
  Result.AddPair('createdAt', DateToISO8601(ANotif.CreatedAt));
  if ANotif.ReadAt > 0 then
    Result.AddPair('readAt', DateToISO8601(ANotif.ReadAt));
end;

function FbNotificationFromJson(AJSON: TJSONObject): TUserNotification;
var
  LStr: string;
begin
  Result := TUserNotification.Create;
  try
    Result.Id := GetFeedbackJsonString(AJSON, 'id');
    Result.NotificationType := TNotificationType(AJSON.GetValue<Integer>('notificationType', 0));
    Result.Title := GetFeedbackJsonString(AJSON, 'title');
    Result.Message := GetFeedbackJsonString(AJSON, 'message');
    Result.FeedbackId := GetFeedbackJsonString(AJSON, 'feedbackId');
    Result.IsRead := AJSON.GetValue<Boolean>('isRead', False);
    Result.CreatedAt := FeedbackJsonStrToDateTime(GetFeedbackJsonString(AJSON, 'createdAt'), Result.CreatedAt);
    LStr := GetFeedbackJsonString(AJSON, 'readAt');
    if LStr <> '' then
      Result.ReadAt := FeedbackJsonStrToDateTime(LStr, 0);
  except
    Result.Free;
    raise;
  end;
end;

function FbValidateItem(AItem: TFeedbackItem): TArray<string>;
var
  LErrors: TList<string>;
begin
  LErrors := TList<string>.Create;
  try
    if AItem.Title.Trim = '' then LErrors.Add('标题不能为空');
    if Length(AItem.Title) > 200 then LErrors.Add('标题不能超过200个字符');
    if AItem.Description.Trim = '' then LErrors.Add('描述不能为空');
    if (AItem.UserEmail <> '') and (not AItem.UserEmail.Contains('@')) then
      LErrors.Add('邮箱格式不正确');
    Result := LErrors.ToArray;
  finally
    LErrors.Free;
  end;
end;

function FbItemToJson(AItem: TFeedbackItem): TJSONObject;
var
  LAttArray, LTagsArray: TJSONArray;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.AddPair('id', AItem.Id);
  Result.AddPair('feedbackType', FbTypeToString(AItem.FeedbackType));
  Result.AddPair('priority', FbPriorityToString(AItem.Priority));
  Result.AddPair('status', FbStatusToString(AItem.Status));
  Result.AddPair('title', AItem.Title);
  Result.AddPair('description', AItem.Description);
  Result.AddPair('stepsToReproduce', AItem.StepsToReproduce);
  Result.AddPair('expectedBehavior', AItem.ExpectedBehavior);
  Result.AddPair('actualBehavior', AItem.ActualBehavior);
  Result.AddPair('userId', AItem.UserId);
  Result.AddPair('userEmail', AItem.UserEmail);
  Result.AddPair('userName', AItem.UserName);
  Result.AddPair('createdAt', DateToISO8601(AItem.CreatedAt));
  Result.AddPair('updatedAt', DateToISO8601(AItem.UpdatedAt));
  if AItem.SubmittedAt > 0 then
    Result.AddPair('submittedAt', DateToISO8601(AItem.SubmittedAt));
  Result.AddPair('isSubmitted', TJSONBool.Create(AItem.IsSubmitted));
  Result.AddPair('trackingCode', AItem.TrackingCode);
  Result.AddPair('systemInfo', AItem.SystemInfo.ToJSON);

  LAttArray := TJSONArray.Create;
  for I := 0 to AItem.Attachments.Count - 1 do
    LAttArray.Add(AItem.Attachments[I].ToJSON);
  Result.AddPair('attachments', LAttArray);

  LTagsArray := TJSONArray.Create;
  for I := 0 to AItem.Tags.Count - 1 do
    LTagsArray.Add(AItem.Tags[I]);
  Result.AddPair('tags', LTagsArray);
end;

function FbItemFromJson(AJSON: TJSONObject): TFeedbackItem;
var
  LAttArray, LTagsArray: TJSONArray;
  LSysObj: TJSONObject;
  I: Integer;
  LStr: string;
begin
  Result := TFeedbackItem.Create;
  try
    Result.Id := GetFeedbackJsonString(AJSON, 'id', Result.Id);
    Result.FeedbackType := FbStringToType(GetFeedbackJsonString(AJSON, 'feedbackType'));
    Result.Priority := FbStringToPriority(GetFeedbackJsonString(AJSON, 'priority'));
    Result.Status := FbStringToStatus(GetFeedbackJsonString(AJSON, 'status'));
    Result.Title := GetFeedbackJsonString(AJSON, 'title');
    Result.Description := GetFeedbackJsonString(AJSON, 'description');
    Result.StepsToReproduce := GetFeedbackJsonString(AJSON, 'stepsToReproduce');
    Result.ExpectedBehavior := GetFeedbackJsonString(AJSON, 'expectedBehavior');
    Result.ActualBehavior := GetFeedbackJsonString(AJSON, 'actualBehavior');
    Result.UserId := GetFeedbackJsonString(AJSON, 'userId');
    Result.UserEmail := GetFeedbackJsonString(AJSON, 'userEmail');
    Result.UserName := GetFeedbackJsonString(AJSON, 'userName');
    Result.CreatedAt := FeedbackJsonStrToDateTime(GetFeedbackJsonString(AJSON, 'createdAt'), Result.CreatedAt);
    Result.UpdatedAt := FeedbackJsonStrToDateTime(GetFeedbackJsonString(AJSON, 'updatedAt'), Result.UpdatedAt);
    LStr := GetFeedbackJsonString(AJSON, 'submittedAt');
    if LStr <> '' then
      Result.SubmittedAt := FeedbackJsonStrToDateTime(LStr, 0);
    Result.IsSubmitted := AJSON.GetValue<Boolean>('isSubmitted', False);
    Result.TrackingCode := GetFeedbackJsonString(AJSON, 'trackingCode');

    LSysObj := GetFeedbackJsonObject(AJSON, 'systemInfo');
    if Assigned(LSysObj) then
      Result.SystemInfo := TSystemInfo.FromJSON(LSysObj);

    LAttArray := GetFeedbackJsonArray(AJSON, 'attachments');
    if Assigned(LAttArray) then
      for I := 0 to LAttArray.Count - 1 do
        Result.Attachments.Add(TAttachmentInfo.FromJSON(LAttArray.Items[I] as TJSONObject));

    LTagsArray := GetFeedbackJsonArray(AJSON, 'tags');
    if Assigned(LTagsArray) then
      for I := 0 to LTagsArray.Count - 1 do
        Result.Tags.Add(LTagsArray.Items[I].Value);
  except
    Result.Free;
    raise;
  end;
end;

end.
