unit DeepBase.Commerce.MatrixRelay;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  System.DateUtils,
  System.Generics.Collections,
  System.Net.URLClient,
  DeepBase.Crypto.Hash,
  DeepBase.Commerce.Types
  {$IFDEF MSWINDOWS}, Winapi.ShellAPI, Winapi.Windows{$ENDIF};

type
  TCommerceRelayTarget = record
    ProductId: string;
    DisplayName: string;
    ExecutableName: string;
    DownloadUrl: string;
    EntryKey: string;
    class function Create(const AProductId, ADisplayName, AExecutableName,
      ADownloadUrl, AEntryKey: string): TCommerceRelayTarget; static;
  end;

  TCommerceRelayPresence = (crpAbsent, crpInstalled);
  TCommerceRelayAction = (craNone, craLaunched, craDownloadOpened, craFailed);

  TCommerceRelayResult = record
    Ok: Boolean;
    Target: TCommerceRelayTarget;
    Presence: TCommerceRelayPresence;
    Action: TCommerceRelayAction;
    ExecutablePath: string;
    EventQueued: Boolean;
    ErrorMessage: string;
  end;

  TCommerceMatrixRelayConfig = record
    SelfProductId: string;
    SelfExecutablePath: string;
    ExtraSearchRoots: TArray<string>;
    EventQueuePath: string;
    DeviceId: string;
    SessionId: string;
    AppVersion: string;
    AllowedDownloadHosts: TArray<string>;
    class function Create(const ASelfProductId, ASelfExecutablePath,
      AEventQueuePath, ADeviceId, ASessionId, AAppVersion: string)
      : TCommerceMatrixRelayConfig; static;
  end;

  TCommerceMatrixRelay = class
  private
    FConfig: TCommerceMatrixRelayConfig;
    function SearchRoots: TArray<string>;
    function DeviceIdHash: string;
    function BuildEvent(const AEventName: string;
      const ATarget: TCommerceRelayTarget): TJSONObject;
    function Enqueue(const AEventName: string;
      const ATarget: TCommerceRelayTarget): Boolean;
    function QueueMutexName: string;
    function AcquireQueueLock(out AHandle: THandle): Boolean;
    procedure ReleaseQueueLock(AHandle: THandle);
    function ValidTarget(const ATarget: TCommerceRelayTarget;
      out AReason: string): Boolean;
    function AllowedDownloadUrl(const AUrl: string): Boolean;
  public
    constructor Create(const AConfig: TCommerceMatrixRelayConfig);
    function Detect(const ATarget: TCommerceRelayTarget;
      out AExecutablePath: string): TCommerceRelayPresence;
    function Activate(const ATarget: TCommerceRelayTarget): TCommerceRelayResult;
    function RecordShown(const ATarget: TCommerceRelayTarget): Boolean;
    function DrainEvents: TArray<string>;
    function RequeueEvents(const ALines: TArray<string>): Boolean;
    function PendingEventCount: Integer;
  end;

const
  SMatrixRelayEventShown = 'm2s.entry_shown';
  SMatrixRelayEventClicked = 'm2s.entry_clicked';
  SMatrixRelaySchemaVersion = 'm2s.v1';

implementation

const
  SFieldEventId = 'event_id';
  SFieldEventName = 'event_name';
  SFieldOccurredAt = 'occurred_at';
  SFieldSessionId = 'session_id';
  SFieldDeviceId = 'device_id';
  SFieldAppVersion = 'app_version';
  SFieldSchemaVersion = 'schema_version';
  SFieldPayload = 'payload';
  SFieldEntryKey = 'entry_key';
  SFieldTargetProduct = 'target_product';
  SWaitObject0 = 0;

class function TCommerceRelayTarget.Create(const AProductId, ADisplayName,
  AExecutableName, ADownloadUrl, AEntryKey: string): TCommerceRelayTarget;
begin
  Result.ProductId := AProductId;
  Result.DisplayName := ADisplayName;
  Result.ExecutableName := AExecutableName;
  Result.DownloadUrl := ADownloadUrl;
  Result.EntryKey := AEntryKey;
end;

class function TCommerceMatrixRelayConfig.Create(const ASelfProductId,
  ASelfExecutablePath, AEventQueuePath, ADeviceId, ASessionId,
  AAppVersion: string): TCommerceMatrixRelayConfig;
begin
  Result.SelfProductId := ASelfProductId;
  Result.SelfExecutablePath := ASelfExecutablePath;
  Result.ExtraSearchRoots := [];
  Result.EventQueuePath := AEventQueuePath;
  Result.DeviceId := ADeviceId;
  Result.SessionId := ASessionId;
  Result.AppVersion := AAppVersion;
  Result.AllowedDownloadHosts := [];
end;

function IsSafeSegment(const AValue: string): Boolean;
var
  C: Char;
begin
  Result := (AValue <> '') and (AValue <> '.') and (AValue <> '..')
    and (AValue.Trim = AValue);
  if not Result then
    Exit;
  for C in AValue do
    if not CharInSet(C, ['a'..'z', 'A'..'Z', '0'..'9', '_', '-']) then
      Exit(False);
end;

function IsSafeExecutableName(const AValue: string): Boolean;
begin
  Result := IsSafeSegment(AValue) and AValue.EndsWith('.exe', True);
end;

procedure AddUniqueRoot(var ARoots: TArray<string>; const ARoot: string);
var
  Normalized, Existing: string;
  I: Integer;
begin
  if ARoot.Trim = '' then
    Exit;
  try
    Normalized := IncludeTrailingPathDelimiter(TPath.GetFullPath(ARoot));
  except
    Exit;
  end;
  for I := 0 to Length(ARoots) - 1 do
  begin
    Existing := ARoots[I];
    if SameText(Existing, Normalized) then
      Exit;
  end;
  ARoots := ARoots + [Normalized];
end;

constructor TCommerceMatrixRelay.Create(
  const AConfig: TCommerceMatrixRelayConfig);
begin
  inherited Create;
  FConfig := AConfig;
end;

function TCommerceMatrixRelay.SearchRoots: TArray<string>;
var
  SelfDir, ParentDir: string;
  Root: string;
begin
  Result := [];
  if FConfig.SelfExecutablePath <> '' then
  begin
    SelfDir := ExtractFileDir(FConfig.SelfExecutablePath);
    AddUniqueRoot(Result, SelfDir);
    if SelfDir <> '' then
    begin
      ParentDir := ExtractFileDir(SelfDir);
      AddUniqueRoot(Result, ParentDir);
    end;
  end;
  for Root in FConfig.ExtraSearchRoots do
    AddUniqueRoot(Result, Root);
end;

function TCommerceMatrixRelay.DeviceIdHash: string;
begin
  if FConfig.DeviceId = '' then
    Exit('');
  Result := Copy(THashUtils.SHA256('m2s|' + FConfig.DeviceId), 1, 32);
end;

function TCommerceMatrixRelay.ValidTarget(const ATarget: TCommerceRelayTarget;
  out AReason: string): Boolean;
begin
  AReason := '';
  if not IsSafeSegment(ATarget.ProductId) then
    AReason := 'invalid_product_id'
  else if not IsSafeExecutableName(ATarget.ExecutableName) then
    AReason := 'invalid_executable_name'
  else if ATarget.EntryKey.Trim = '' then
    AReason := 'missing_entry_key';
  Result := AReason = '';
end;

function TCommerceMatrixRelay.AllowedDownloadUrl(const AUrl: string): Boolean;
{$IFDEF MSWINDOWS}
var
  Uri: TURI;
  I: Integer;
{$ENDIF}
begin
  Result := False;
  if Length(FConfig.AllowedDownloadHosts) = 0 then
    Exit;
{$IFDEF MSWINDOWS}
  if (AUrl = '') or (Pos(#13, AUrl) > 0) or (Pos(#10, AUrl) > 0)
    or (Pos('\', AUrl) > 0) then
    Exit;
  try
    Uri := TURI.Create(AUrl);
  except
    Exit;
  end;
  if not SameText(Uri.Scheme, 'https') or (Uri.Host = '')
    or (Uri.UserName <> '') or (Uri.Password <> '') then
    Exit;
  for I := 0 to Length(FConfig.AllowedDownloadHosts) - 1 do
    if SameText(Uri.Host, FConfig.AllowedDownloadHosts[I].Trim) then
      Exit(True);
{$ENDIF}
end;

function TCommerceMatrixRelay.Detect(const ATarget: TCommerceRelayTarget;
  out AExecutablePath: string): TCommerceRelayPresence;
var
  Reason: string;
  Root, Direct, Nested: string;
begin
  AExecutablePath := '';
  if not ValidTarget(ATarget, Reason) then
    Exit(crpAbsent);
  for Root in SearchRoots do
  begin
    Direct := TPath.Combine(Root, ATarget.ExecutableName);
    if FileExists(Direct) then
    begin
      AExecutablePath := Direct;
      Exit(crpInstalled);
    end;
    Nested := TPath.Combine(TPath.Combine(Root, ATarget.ProductId),
      ATarget.ExecutableName);
    if FileExists(Nested) then
    begin
      AExecutablePath := Nested;
      Exit(crpInstalled);
    end;
  end;
  Result := crpAbsent;
end;

function TCommerceMatrixRelay.BuildEvent(const AEventName: string;
  const ATarget: TCommerceRelayTarget): TJSONObject;
var
  Payload: TJSONObject;
  EpochMs: Int64;
begin
  Result := TJSONObject.Create;
  Result.AddPair(SFieldEventId,
    TGUID.NewGuid.ToString.Replace('{', '').Replace('}', '').ToLower);
  Result.AddPair(SFieldEventName, AEventName);
  EpochMs := MilliSecondsBetween(UnixDateDelta, CommerceNowUtc);
  Result.AddPair(SFieldOccurredAt, TJSONNumber.Create(EpochMs));
  Result.AddPair(SFieldSessionId, FConfig.SessionId);
  Result.AddPair(SFieldDeviceId, DeviceIdHash);
  Result.AddPair(SFieldAppVersion, FConfig.AppVersion);
  Result.AddPair(SFieldSchemaVersion, SMatrixRelaySchemaVersion);
  Payload := TJSONObject.Create;
  Payload.AddPair(SFieldEntryKey, ATarget.EntryKey);
  Payload.AddPair(SFieldTargetProduct, ATarget.ProductId);
  Result.AddPair(SFieldPayload, Payload);
end;

function TCommerceMatrixRelay.QueueMutexName: string;
begin
  Result := 'Local\DeepBase.MatrixRelay.' + Copy(THashUtils.SHA256(
    LowerCase(TPath.GetFullPath(FConfig.EventQueuePath))), 1, 40);
end;

function TCommerceMatrixRelay.AcquireQueueLock(
  out AHandle: THandle): Boolean;
{$IFDEF MSWINDOWS}
var
  WaitResult: Cardinal;
{$ENDIF}
begin
  AHandle := 0;
  Result := False;
{$IFDEF MSWINDOWS}
  if FConfig.EventQueuePath = '' then
    Exit;
  AHandle := CreateMutex(nil, False, PChar(QueueMutexName));
  if AHandle = 0 then
    Exit;
  WaitResult := WaitForSingleObject(AHandle, INFINITE);
  if WaitResult <> WAIT_OBJECT_0 then
  begin
    CloseHandle(AHandle);
    AHandle := 0;
    Exit;
  end;
  Result := True;
{$ENDIF}
end;

procedure TCommerceMatrixRelay.ReleaseQueueLock(AHandle: THandle);
begin
{$IFDEF MSWINDOWS}
  if AHandle <> 0 then
  begin
    ReleaseMutex(AHandle);
    CloseHandle(AHandle);
  end;
{$ENDIF}
end;

function TCommerceMatrixRelay.Enqueue(const AEventName: string;
  const ATarget: TCommerceRelayTarget): Boolean;
{$IFDEF MSWINDOWS}
var
  Event: TJSONObject;
  Bytes: TBytes;
  Handle: THandle;
  Stream: TFileStream;
  LastByte: Byte;
  NeedBreak: Boolean;
  Dir, Reason: string;
{$ENDIF}
begin
  Result := False;
{$IFDEF MSWINDOWS}
  if (FConfig.EventQueuePath = '') or not ValidTarget(ATarget, Reason) then
    Exit;
  if not AcquireQueueLock(Handle) then
    Exit;
  Event := nil;
  Stream := nil;
  try
    try
      Dir := ExtractFileDir(FConfig.EventQueuePath);
      if Dir <> '' then
        ForceDirectories(Dir);
      Event := BuildEvent(AEventName, ATarget);
      NeedBreak := False;
      if FileExists(FConfig.EventQueuePath) then
      begin
        Stream := TFileStream.Create(FConfig.EventQueuePath, fmOpenReadWrite);
        if Stream.Size > 0 then
        begin
          Stream.Seek(-1, soEnd);
          Stream.ReadBuffer(LastByte, 1);
          NeedBreak := (LastByte <> 10) and (LastByte <> 13);
        end;
        Stream.Seek(0, soEnd);
      end
      else
        Stream := TFileStream.Create(FConfig.EventQueuePath, fmCreate);
      if NeedBreak then
        Bytes := TEncoding.UTF8.GetBytes(sLineBreak + Event.ToJSON + sLineBreak)
      else
        Bytes := TEncoding.UTF8.GetBytes(Event.ToJSON + sLineBreak);
      if Length(Bytes) > 0 then
        Stream.WriteBuffer(Bytes[0], Length(Bytes));
      Result := True;
    except
      Result := False;
    end;
  finally
    Stream.Free;
    Event.Free;
    ReleaseQueueLock(Handle);
  end;
{$ENDIF}
end;

function TCommerceMatrixRelay.RecordShown(
  const ATarget: TCommerceRelayTarget): Boolean;
begin
  Result := Enqueue(SMatrixRelayEventShown, ATarget);
end;

function TCommerceMatrixRelay.Activate(
  const ATarget: TCommerceRelayTarget): TCommerceRelayResult;
var
  ExePath, Reason: string;
  Opened: Boolean;
begin
  Result := Default(TCommerceRelayResult);
  Result.Target := ATarget;
  if not ValidTarget(ATarget, Reason) then
  begin
    Result.Action := craFailed;
    Result.ErrorMessage := Reason;
    Exit;
  end;
  Result.Presence := Detect(ATarget, ExePath);
  Result.ExecutablePath := ExePath;

  if Result.Presence = crpInstalled then
  begin
{$IFDEF MSWINDOWS}
    Opened := ShellExecute(0, 'open', PChar(ExePath), nil,
      PChar(ExtractFileDir(ExePath)), SW_SHOWNORMAL) > 32;
{$ELSE}
    Opened := False;
{$ENDIF}
    if Opened then
      Result.Action := craLaunched
    else
    begin
      Result.Action := craFailed;
      Result.ErrorMessage := 'installed copy could not be launched';
    end;
  end
  else if not AllowedDownloadUrl(ATarget.DownloadUrl) then
  begin
    Result.Action := craFailed;
    Result.ErrorMessage := 'download URL is not an allowed HTTPS official host';
  end
  else
  begin
{$IFDEF MSWINDOWS}
    Opened := ShellExecute(0, 'open', PChar(ATarget.DownloadUrl), nil, nil,
      SW_SHOWNORMAL) > 32;
{$ENDIF}
    if Opened then
      Result.Action := craDownloadOpened
    else
    begin
      Result.Action := craFailed;
      Result.ErrorMessage := 'download page could not be opened';
    end;
  end;

  Result.EventQueued := Enqueue(SMatrixRelayEventClicked, ATarget);
  Result.Ok := Result.Action in [craLaunched, craDownloadOpened];
end;

function TCommerceMatrixRelay.DrainEvents: TArray<string>;
{$IFDEF MSWINDOWS}
var
  Content: string;
  Line: string;
  Handle: THandle;
  Cleared: Boolean;
{$ENDIF}
begin
  Result := [];
{$IFDEF MSWINDOWS}
  if (FConfig.EventQueuePath = '') or (not FileExists(FConfig.EventQueuePath)) then
    Exit;
  if not AcquireQueueLock(Handle) then
    Exit;
  try
    try
      Content := TFile.ReadAllText(FConfig.EventQueuePath);
      for Line in Content.Split([#13, #10], TStringSplitOptions.ExcludeEmpty) do
        if Trim(Line) <> '' then
          Result := Result + [Trim(Line)];
      TFile.WriteAllText(FConfig.EventQueuePath, '');
      Cleared := True;
    except
      Cleared := False;
    end;
  finally
    ReleaseQueueLock(Handle);
  end;
  if not Cleared then
    Result := [];
{$ENDIF}
end;

function TCommerceMatrixRelay.RequeueEvents(const ALines: TArray<string>): Boolean;
{$IFDEF MSWINDOWS}
var
  Handle: THandle;
  Stream: TFileStream;
  Line: string;
  Bytes: TBytes;
  LastByte: Byte;
  NeedBreak: Boolean;
  Dir: string;
{$ENDIF}
begin
  Result := False;
{$IFDEF MSWINDOWS}
  if (FConfig.EventQueuePath = '') or (Length(ALines) = 0) then
    Exit(True);
  if not AcquireQueueLock(Handle) then
    Exit;
  Stream := nil;
  try
    try
      Dir := ExtractFileDir(FConfig.EventQueuePath);
      if Dir <> '' then
        ForceDirectories(Dir);
      NeedBreak := False;
      if FileExists(FConfig.EventQueuePath) then
      begin
        Stream := TFileStream.Create(FConfig.EventQueuePath, fmOpenReadWrite);
        if Stream.Size > 0 then
        begin
          Stream.Seek(-1, soEnd);
          Stream.ReadBuffer(LastByte, 1);
          NeedBreak := (LastByte <> 10) and (LastByte <> 13);
        end;
        Stream.Seek(0, soEnd);
      end
      else
        Stream := TFileStream.Create(FConfig.EventQueuePath, fmCreate);
      if NeedBreak then
      begin
        Bytes := TEncoding.UTF8.GetBytes(sLineBreak);
        Stream.WriteBuffer(Bytes[0], Length(Bytes));
      end;
      for Line in ALines do
        if Trim(Line) <> '' then
        begin
          Bytes := TEncoding.UTF8.GetBytes(Trim(Line) + sLineBreak);
          if Length(Bytes) > 0 then
            Stream.WriteBuffer(Bytes[0], Length(Bytes));
        end;
      Result := True;
    except
      Result := False;
    end;
  finally
    Stream.Free;
    ReleaseQueueLock(Handle);
  end;
{$ENDIF}
end;

function TCommerceMatrixRelay.PendingEventCount: Integer;
{$IFDEF MSWINDOWS}
var
  Content: string;
  Line: string;
  Handle: THandle;
{$ENDIF}
begin
  Result := 0;
{$IFDEF MSWINDOWS}
  if (FConfig.EventQueuePath = '') or (not FileExists(FConfig.EventQueuePath)) then
    Exit;
  if not AcquireQueueLock(Handle) then
    Exit;
  try
    try
      Content := TFile.ReadAllText(FConfig.EventQueuePath);
      for Line in Content.Split([#13, #10], TStringSplitOptions.ExcludeEmpty) do
        if Trim(Line) <> '' then
          Inc(Result);
    except
      Result := 0;
    end;
  finally
    ReleaseQueueLock(Handle);
  end;
{$ENDIF}
end;

end.
