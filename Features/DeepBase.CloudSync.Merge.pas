unit DeepBase.CloudSync.Merge;

{*******************************************************************************
  DeepBase.CloudSync.Merge - Cloud Config Sync Types, JSON Deep-Merge Helpers,
  Conflict Resolution Models, Batch Response Evaluator, and Change Log.

  Belongs to: DeepBasePlatform (sibling unit of DeepBase.CloudSync)
*******************************************************************************}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.JSON,
  System.SyncObjs, System.DateUtils, System.Hash, System.Math, System.IOUtils;

type
  TSyncStatus = (
    ssIdle,
    ssSyncing,
    ssUploading,
    ssDownloading,
    ssConflict,
    ssError
  );

  TConflictResolution = (
    crLocalWins,
    crRemoteWins,
    crNewerWins,
    crMerge,
    crManual
  );

  TArrayMergeStrategy = (
    amsReplace,
    amsAppend,
    amsMergeByIndex,
    amsUnion
  );

  TSyncDirection = (
    sdBidirectional,
    sdUploadOnly,
    sdDownloadOnly
  );

  TConfigItemType = (
    citString,
    citInteger,
    citFloat,
    citBoolean,
    citDateTime,
    citJSON,
    citBinary
  );

  TConfigVersion = record
    Version: Integer;
    ModifiedAt: TDateTime;
    ModifiedBy: string;
    Checksum: string;
    class function Create(AVersion: Integer; AModifiedAt: TDateTime;
      const AModifiedBy, AChecksum: string): TConfigVersion; static;
    function ToJSON: TJSONObject;
    class function FromJSON(AJSON: TJSONObject): TConfigVersion; static;
  end;

  TConfigItem = class
  private
    FKey: string;
    FValue: string;
    FItemType: TConfigItemType;
    FLocalVersion: TConfigVersion;
    FRemoteVersion: TConfigVersion;
    FIsDeleted: Boolean;
    FIsDirty: Boolean;
  public
    constructor Create(const AKey: string; AItemType: TConfigItemType = citString);
    destructor Destroy; override;

    function ToJSON: TJSONObject;
    class function FromJSON(AJSON: TJSONObject): TConfigItem;

    function GetStringValue: string;
    function GetIntegerValue: Integer;
    function GetFloatValue: Double;
    function GetBooleanValue: Boolean;
    function GetDateTimeValue: TDateTime;
    function GetJSONValue: TJSONValue;

    procedure SetStringValue(const AValue: string);
    procedure SetIntegerValue(AValue: Integer);
    procedure SetFloatValue(AValue: Double);
    procedure SetBooleanValue(AValue: Boolean);
    procedure SetDateTimeValue(AValue: TDateTime);
    procedure SetJSONValue(AValue: TJSONValue);

    function Clone: TConfigItem;

    property Key: string read FKey;
    property Value: string read FValue write FValue;
    property ItemType: TConfigItemType read FItemType write FItemType;
    property LocalVersion: TConfigVersion read FLocalVersion write FLocalVersion;
    property RemoteVersion: TConfigVersion read FRemoteVersion write FRemoteVersion;
    property IsDeleted: Boolean read FIsDeleted write FIsDeleted;
    property IsDirty: Boolean read FIsDirty write FIsDirty;
  end;

  TSyncConflict = class
  private
    FKey: string;
    FLocalItem: TConfigItem;
    FRemoteItem: TConfigItem;
    FResolved: Boolean;
    FResolution: TConflictResolution;
  public
    constructor Create(const AKey: string; ALocalItem, ARemoteItem: TConfigItem);
    destructor Destroy; override;

    procedure Resolve(AResolution: TConflictResolution);
    function GetResolvedItem: TConfigItem;

    property Key: string read FKey;
    property LocalItem: TConfigItem read FLocalItem;
    property RemoteItem: TConfigItem read FRemoteItem;
    property Resolved: Boolean read FResolved;
    property Resolution: TConflictResolution read FResolution;
  end;

  TSyncProgress = record
    Status: TSyncStatus;
    TotalItems: Integer;
    ProcessedItems: Integer;
    UploadedItems: Integer;
    DownloadedItems: Integer;
    ConflictCount: Integer;
    ErrorMessage: string;
    function ProgressPercent: Integer;
  end;

  TSyncStatistics = record
    LastSyncTime: TDateTime;
    TotalSyncs: Integer;
    SuccessfulSyncs: Integer;
    FailedSyncs: Integer;
    TotalUploaded: Int64;
    TotalDownloaded: Int64;
    ConflictsResolved: Integer;
    AverageSyncDurationMs: Double;
    procedure Reset;
  end;

  TCloudServiceConfig = record
    ServiceURL: string;
    ApiKey: string;
    DeviceId: string;
    UserId: string;
    EncryptionKey: string;
    TimeoutSeconds: Integer;
    RetryCount: Integer;
    EnableCompression: Boolean;
    EnableEncryption: Boolean;
    SyncDirection: TSyncDirection;
    ConflictResolution: TConflictResolution;
    class function Default: TCloudServiceConfig; static;
  end;

  TSyncProgressEvent = procedure(Sender: TObject; const Progress: TSyncProgress) of object;
  TSyncCompleteEvent = procedure(Sender: TObject; Success: Boolean; const ErrorMsg: string) of object;
  TConflictEvent = procedure(Sender: TObject; Conflict: TSyncConflict; var Resolution: TConflictResolution) of object;

  TConfigChangeLog = class
  private
    FLogPath: string;
    FLock: TCriticalSection;
  public
    constructor Create(const ALogPath: string);
    destructor Destroy; override;

    procedure LogChange(const AKey, AOldValue, ANewValue: string; AChangeType: string);
    procedure LogSync(const ASyncId: string; ASuccess: Boolean; const ADetails: string);
    procedure LogConflict(const AKey: string; AResolution: TConflictResolution);
    function GetRecentChanges(ACount: Integer = 100): TJSONArray;
    procedure Cleanup(ADaysToKeep: Integer = 30);
  end;

function GenerateDeviceId: string;
function CalculateChecksum(const AData: string): string;
function JSONClone(AValue: TJSONValue): TJSONValue;
function JSONValuesEqual(A, B: TJSONValue): Boolean;
procedure JSONMergeArrays(ATarget, ASource: TJSONArray; AStrategy: TArrayMergeStrategy);
procedure JSONDeepMerge(ATarget, ASource: TJSONObject; AArrayStrategy: TArrayMergeStrategy = amsReplace);
function EvaluateCloudBatchUploadResponse(AResponse: TJSONObject; AItemCount: Integer): Boolean;

implementation

function GenerateDeviceId: string;
var
  GUID: TGUID;
begin
  CreateGUID(GUID);
  Result := THashMD5.GetHashString(GUIDToString(GUID) + FormatDateTime('yyyymmddhhnnsszzz', Now));
end;

function CalculateChecksum(const AData: string): string;
begin
  Result := THashSHA2.GetHashString(AData, THashSHA2.TSHA2Version.SHA256);
end;

function JSONClone(AValue: TJSONValue): TJSONValue;
begin
  if AValue = nil then
    Exit(nil);
  Result := TJSONObject.ParseJSONValue(AValue.ToJSON);
end;

function JSONValuesEqual(A, B: TJSONValue): Boolean;
begin
  if (A = nil) and (B = nil) then
    Exit(True);
  if (A = nil) or (B = nil) then
    Exit(False);
  Result := A.ToJSON = B.ToJSON;
end;

procedure JSONMergeArrays(ATarget, ASource: TJSONArray;
  AStrategy: TArrayMergeStrategy);
var
  I, J: Integer;
  LSourceItem, LTargetItem, LCloned, LRemoved: TJSONValue;
  LFound: Boolean;
begin
  case AStrategy of
    amsReplace:
      begin
        while ATarget.Count > 0 do
        begin
          LRemoved := ATarget.Remove(0);
          LRemoved.Free;
        end;
        for I := 0 to ASource.Count - 1 do
        begin
          LCloned := JSONClone(ASource.Items[I]);
          if LCloned <> nil then
            ATarget.AddElement(LCloned);
        end;
      end;

    amsAppend:
      begin
        for I := 0 to ASource.Count - 1 do
        begin
          LCloned := JSONClone(ASource.Items[I]);
          if LCloned <> nil then
            ATarget.AddElement(LCloned);
        end;
      end;

    amsMergeByIndex:
      begin
        for I := 0 to ASource.Count - 1 do
        begin
          LSourceItem := ASource.Items[I];
          if I < ATarget.Count then
          begin
            LTargetItem := ATarget.Items[I];
            if (LTargetItem is TJSONObject) and (LSourceItem is TJSONObject) then
              JSONDeepMerge(TJSONObject(LTargetItem), TJSONObject(LSourceItem), amsMergeByIndex)
            else
            begin
              LCloned := JSONClone(LSourceItem);
              if LCloned <> nil then
              begin
                LRemoved := ATarget.Remove(I);
                LRemoved.Free;
                ATarget.AddElement(LCloned);
              end;
            end;
          end
          else
          begin
            LCloned := JSONClone(LSourceItem);
            if LCloned <> nil then
              ATarget.AddElement(LCloned);
          end;
        end;
      end;

    amsUnion:
      begin
        for I := 0 to ASource.Count - 1 do
        begin
          LSourceItem := ASource.Items[I];
          LFound := False;
          for J := 0 to ATarget.Count - 1 do
          begin
            if JSONValuesEqual(ATarget.Items[J], LSourceItem) then
            begin
              LFound := True;
              Break;
            end;
          end;
          if not LFound then
          begin
            LCloned := JSONClone(LSourceItem);
            if LCloned <> nil then
              ATarget.AddElement(LCloned);
          end;
        end;
      end;
  end;
end;

procedure JSONDeepMerge(ATarget, ASource: TJSONObject;
  AArrayStrategy: TArrayMergeStrategy);
var
  LPair: TJSONPair;
  LTargetValue, LSourceValue, LCloned: TJSONValue;
  LKey: string;
begin
  if (ATarget = nil) or (ASource = nil) then
    Exit;

  for LPair in ASource do
  begin
    LKey := LPair.JsonString.Value;
    LSourceValue := LPair.JsonValue;
    LTargetValue := ATarget.GetValue(LKey);

    if LTargetValue = nil then
    begin
      LCloned := JSONClone(LSourceValue);
      if LCloned <> nil then
        ATarget.AddPair(LKey, LCloned);
    end
    else if (LTargetValue is TJSONObject) and (LSourceValue is TJSONObject) then
      JSONDeepMerge(TJSONObject(LTargetValue), TJSONObject(LSourceValue), AArrayStrategy)
    else if (LTargetValue is TJSONArray) and (LSourceValue is TJSONArray) then
      JSONMergeArrays(TJSONArray(LTargetValue), TJSONArray(LSourceValue), AArrayStrategy)
    else
    begin
      LCloned := JSONClone(LSourceValue);
      if LCloned <> nil then
      begin
        ATarget.RemovePair(LKey).Free;
        ATarget.AddPair(LKey, LCloned);
      end;
    end;
  end;
end;

function EvaluateCloudBatchUploadResponse(AResponse: TJSONObject;
  AItemCount: Integer): Boolean;
var
  LResults: TJSONValue;
  LItemObj: TJSONValue;
  I: Integer;
begin
  if not Assigned(AResponse) then
    Exit(False);
  if not AResponse.GetValue<Boolean>('success', False) then
    Exit(False);

  LResults := AResponse.GetValue('results');
  if Assigned(LResults) then
  begin
    if not (LResults is TJSONArray) then
      Exit(False);
    if TJSONArray(LResults).Count <> AItemCount then
      Exit(False);
    for I := 0 to TJSONArray(LResults).Count - 1 do
    begin
      LItemObj := TJSONArray(LResults).Items[I];
      if not (LItemObj is TJSONObject) then
        Exit(False);
      if not TJSONObject(LItemObj).GetValue<Boolean>('success', False) then
        Exit(False);
    end;
  end;
  Result := True;
end;

{ TConfigVersion }

class function TConfigVersion.Create(AVersion: Integer; AModifiedAt: TDateTime;
  const AModifiedBy, AChecksum: string): TConfigVersion;
begin
  Result.Version := AVersion;
  Result.ModifiedAt := AModifiedAt;
  Result.ModifiedBy := AModifiedBy;
  Result.Checksum := AChecksum;
end;

function TConfigVersion.ToJSON: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('version', TJSONNumber.Create(Version));
  Result.AddPair('modifiedAt', DateToISO8601(ModifiedAt));
  Result.AddPair('modifiedBy', ModifiedBy);
  Result.AddPair('checksum', Checksum);
end;

class function TConfigVersion.FromJSON(AJSON: TJSONObject): TConfigVersion;
begin
  Result.Version := AJSON.GetValue<Integer>('version', 0);
  Result.ModifiedAt := ISO8601ToDate(AJSON.GetValue<string>('modifiedAt', ''));
  Result.ModifiedBy := AJSON.GetValue<string>('modifiedBy', '');
  Result.Checksum := AJSON.GetValue<string>('checksum', '');
end;

{ TConfigItem }

constructor TConfigItem.Create(const AKey: string; AItemType: TConfigItemType);
begin
  inherited Create;
  FKey := AKey;
  FItemType := AItemType;
  FValue := '';
  FIsDeleted := False;
  FIsDirty := False;
  FLocalVersion.Version := 0;
  FRemoteVersion.Version := 0;
end;

destructor TConfigItem.Destroy;
begin
  inherited;
end;

function TConfigItem.ToJSON: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('key', FKey);
  Result.AddPair('value', FValue);
  Result.AddPair('type', TJSONNumber.Create(Ord(FItemType)));
  Result.AddPair('isDeleted', TJSONBool.Create(FIsDeleted));
  Result.AddPair('isDirty', TJSONBool.Create(FIsDirty));
  Result.AddPair('localVersion', FLocalVersion.ToJSON);
  Result.AddPair('remoteVersion', FRemoteVersion.ToJSON);
end;

class function TConfigItem.FromJSON(AJSON: TJSONObject): TConfigItem;
var
  LValue: TJSONValue;
begin
  Result := TConfigItem.Create(AJSON.GetValue<string>('key', ''));
  Result.FValue := AJSON.GetValue<string>('value', '');
  Result.FItemType := TConfigItemType(AJSON.GetValue<Integer>('type', 0));
  Result.FIsDeleted := AJSON.GetValue<Boolean>('isDeleted', False);
  Result.FIsDirty := AJSON.GetValue<Boolean>('isDirty', False);

  LValue := AJSON.GetValue('localVersion');
  if LValue is TJSONObject then
    Result.FLocalVersion := TConfigVersion.FromJSON(TJSONObject(LValue));

  LValue := AJSON.GetValue('remoteVersion');
  if LValue is TJSONObject then
    Result.FRemoteVersion := TConfigVersion.FromJSON(TJSONObject(LValue));
end;

function TConfigItem.Clone: TConfigItem;
var
  LJson: TJSONObject;
begin
  LJson := ToJSON;
  try
    Result := TConfigItem.FromJSON(LJson);
  finally
    LJson.Free;
  end;
end;

function TConfigItem.GetStringValue: string;
begin
  Result := FValue;
end;

function TConfigItem.GetIntegerValue: Integer;
begin
  Result := StrToIntDef(FValue, 0);
end;

function TConfigItem.GetFloatValue: Double;
begin
  Result := StrToFloatDef(FValue, 0);
end;

function TConfigItem.GetBooleanValue: Boolean;
begin
  Result := SameText(FValue, 'true') or (FValue = '1');
end;

function TConfigItem.GetDateTimeValue: TDateTime;
begin
  if FValue <> '' then
    Result := ISO8601ToDate(FValue)
  else
    Result := 0;
end;

function TConfigItem.GetJSONValue: TJSONValue;
begin
  if FValue <> '' then
    Result := TJSONObject.ParseJSONValue(FValue)
  else
    Result := nil;
end;

procedure TConfigItem.SetStringValue(const AValue: string);
begin
  FValue := AValue;
  FItemType := citString;
  FIsDirty := True;
end;

procedure TConfigItem.SetIntegerValue(AValue: Integer);
begin
  FValue := IntToStr(AValue);
  FItemType := citInteger;
  FIsDirty := True;
end;

procedure TConfigItem.SetFloatValue(AValue: Double);
begin
  FValue := FloatToStr(AValue);
  FItemType := citFloat;
  FIsDirty := True;
end;

procedure TConfigItem.SetBooleanValue(AValue: Boolean);
begin
  if AValue then
    FValue := 'true'
  else
    FValue := 'false';
  FItemType := citBoolean;
  FIsDirty := True;
end;

procedure TConfigItem.SetDateTimeValue(AValue: TDateTime);
begin
  FValue := DateToISO8601(AValue);
  FItemType := citDateTime;
  FIsDirty := True;
end;

procedure TConfigItem.SetJSONValue(AValue: TJSONValue);
begin
  if Assigned(AValue) then
    FValue := AValue.ToJSON
  else
    FValue := '';
  FItemType := citJSON;
  FIsDirty := True;
end;

{ TSyncConflict }

constructor TSyncConflict.Create(const AKey: string; ALocalItem, ARemoteItem: TConfigItem);
begin
  inherited Create;
  FKey := AKey;
  FLocalItem := ALocalItem;
  FRemoteItem := ARemoteItem;
  FResolved := False;
  FResolution := crManual;
end;

destructor TSyncConflict.Destroy;
begin
  inherited;
end;

procedure TSyncConflict.Resolve(AResolution: TConflictResolution);
begin
  FResolution := AResolution;
  FResolved := True;
end;

function TSyncConflict.GetResolvedItem: TConfigItem;
begin
  Result := nil;
  if not FResolved then
    Exit;

  case FResolution of
    crLocalWins:
      Result := FLocalItem;
    crRemoteWins:
      Result := FRemoteItem;
    crNewerWins:
      begin
        if FLocalItem.LocalVersion.ModifiedAt > FRemoteItem.RemoteVersion.ModifiedAt then
          Result := FLocalItem
        else
          Result := FRemoteItem;
      end;
    crMerge, crManual:
      Result := FLocalItem;
  end;
end;

{ TSyncProgress }

function TSyncProgress.ProgressPercent: Integer;
begin
  if TotalItems > 0 then
    Result := (ProcessedItems * 100) div TotalItems
  else
    Result := 0;
end;

{ TSyncStatistics }

procedure TSyncStatistics.Reset;
begin
  LastSyncTime := 0;
  TotalSyncs := 0;
  SuccessfulSyncs := 0;
  FailedSyncs := 0;
  TotalUploaded := 0;
  TotalDownloaded := 0;
  ConflictsResolved := 0;
  AverageSyncDurationMs := 0;
end;

{ TCloudServiceConfig }

class function TCloudServiceConfig.Default: TCloudServiceConfig;
begin
  Result.ServiceURL := 'https://api.DeepBase.cloud/v1';
  Result.ApiKey := '';
  Result.DeviceId := GenerateDeviceId;
  Result.UserId := '';
  Result.EncryptionKey := '';
  Result.TimeoutSeconds := 30;
  Result.RetryCount := 3;
  Result.EnableCompression := True;
  Result.EnableEncryption := True;
  Result.SyncDirection := sdBidirectional;
  Result.ConflictResolution := crNewerWins;
end;

{ TConfigChangeLog }

constructor TConfigChangeLog.Create(const ALogPath: string);
begin
  inherited Create;
  FLogPath := ALogPath;
  FLock := TCriticalSection.Create;
  TDirectory.CreateDirectory(TPath.GetDirectoryName(FLogPath));
end;

destructor TConfigChangeLog.Destroy;
begin
  FreeAndNil(FLock);
  inherited;
end;

procedure TConfigChangeLog.LogChange(const AKey, AOldValue, ANewValue: string;
  AChangeType: string);
var
  LEntry: TJSONObject;
  LFile: TStreamWriter;
begin
  FLock.Enter;
  try
    LEntry := TJSONObject.Create;
    try
      LEntry.AddPair('timestamp', DateToISO8601(Now));
      LEntry.AddPair('type', 'change');
      LEntry.AddPair('changeType', AChangeType);
      LEntry.AddPair('key', AKey);
      LEntry.AddPair('oldValue', AOldValue);
      LEntry.AddPair('newValue', ANewValue);

      LFile := TStreamWriter.Create(FLogPath, True, TEncoding.UTF8);
      try
        LFile.WriteLine(LEntry.ToJSON);
      finally
        LFile.Free;
      end;
    finally
      LEntry.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TConfigChangeLog.LogSync(const ASyncId: string; ASuccess: Boolean;
  const ADetails: string);
var
  LEntry: TJSONObject;
  LFile: TStreamWriter;
begin
  FLock.Enter;
  try
    LEntry := TJSONObject.Create;
    try
      LEntry.AddPair('timestamp', DateToISO8601(Now));
      LEntry.AddPair('type', 'sync');
      LEntry.AddPair('syncId', ASyncId);
      LEntry.AddPair('success', TJSONBool.Create(ASuccess));
      LEntry.AddPair('details', ADetails);

      LFile := TStreamWriter.Create(FLogPath, True, TEncoding.UTF8);
      try
        LFile.WriteLine(LEntry.ToJSON);
      finally
        LFile.Free;
      end;
    finally
      LEntry.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TConfigChangeLog.LogConflict(const AKey: string;
  AResolution: TConflictResolution);
var
  LEntry: TJSONObject;
  LFile: TStreamWriter;
  LResStr: string;
begin
  case AResolution of
    crLocalWins: LResStr := 'LocalWins';
    crRemoteWins: LResStr := 'RemoteWins';
    crNewerWins: LResStr := 'NewerWins';
    crMerge: LResStr := 'Merge';
    crManual: LResStr := 'Manual';
  end;

  FLock.Enter;
  try
    LEntry := TJSONObject.Create;
    try
      LEntry.AddPair('timestamp', DateToISO8601(Now));
      LEntry.AddPair('type', 'conflict');
      LEntry.AddPair('key', AKey);
      LEntry.AddPair('resolution', LResStr);

      LFile := TStreamWriter.Create(FLogPath, True, TEncoding.UTF8);
      try
        LFile.WriteLine(LEntry.ToJSON);
      finally
        LFile.Free;
      end;
    finally
      LEntry.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

function TConfigChangeLog.GetRecentChanges(ACount: Integer): TJSONArray;
var
  LLines: TStringList;
  I, LStart: Integer;
  LObj: TJSONObject;
begin
  Result := TJSONArray.Create;

  if not TFile.Exists(FLogPath) then
    Exit;

  FLock.Enter;
  try
    LLines := TStringList.Create;
    try
      LLines.LoadFromFile(FLogPath, TEncoding.UTF8);
      LStart := Max(0, LLines.Count - ACount);
      for I := LLines.Count - 1 downto LStart do
      begin
        LObj := TJSONObject.ParseJSONValue(LLines[I]) as TJSONObject;
        if Assigned(LObj) then
          Result.Add(LObj);
      end;
    finally
      LLines.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TConfigChangeLog.Cleanup(ADaysToKeep: Integer);
var
  LLines, LNewLines: TStringList;
  I: Integer;
  LObj: TJSONObject;
  LTimestamp: TDateTime;
  LCutoff: TDateTime;
begin
  if not TFile.Exists(FLogPath) then
    Exit;

  LCutoff := IncDay(Now, -ADaysToKeep);

  FLock.Enter;
  try
    LLines := TStringList.Create;
    LNewLines := TStringList.Create;
    try
      LLines.LoadFromFile(FLogPath, TEncoding.UTF8);

      for I := 0 to LLines.Count - 1 do
      begin
        LObj := TJSONObject.ParseJSONValue(LLines[I]) as TJSONObject;
        if Assigned(LObj) then
        begin
          try
            LTimestamp := ISO8601ToDate(LObj.GetValue<string>('timestamp', ''));
            if LTimestamp >= LCutoff then
              LNewLines.Add(LLines[I]);
          finally
            LObj.Free;
          end;
        end;
      end;

      LNewLines.SaveToFile(FLogPath, TEncoding.UTF8);
    finally
      LLines.Free;
      LNewLines.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

end.
