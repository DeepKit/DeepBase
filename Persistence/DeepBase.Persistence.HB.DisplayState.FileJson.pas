{ ============================================================================
  DeepBase.Persistence.HB.DisplayState.FileJson - Default display-state backend

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: US-05 default backend (P0 §4). Stable side lock file +
               LockFileEx transaction, re-read/merge under lock, shared commit
               revision, epoch rejection, opId dedupe and atomic publication.
               Core owns schema/validation; this unit owns file/lock storage
               (uses DeepBase.HB.State.Storage contract types).
  ============================================================================ }

unit DeepBase.Persistence.HB.DisplayState.FileJson;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  System.DateUtils,
  System.Math,
  System.Generics.Collections,
  Winapi.Windows,
  DeepBase.HB.State.Storage;

type
  /// <summary>
  /// File-backed display state store. One JSON document per (app,user) scope
  /// with a stable side lock file that never participates in replacement.
  /// </summary>
  THbFileDisplayStateBackend = class(TInterfacedObject, IHbDisplayStateBackend)
  private
    FAppId: string;
    FUserId: string;
    FDirectory: string;
    FLastLoadStatus: THbLoadStatus;
    FLastLoadReason: string;

    function DataFilePath: string;
    function LockFilePath: string;
    function AcquireLock(out AHandle: THandle; ATimeoutMs: Cardinal;
      out AStatus: THbCommitStatus): Boolean;
    procedure ReleaseLock(AHandle: THandle);
    function ReadSnapshotUnlocked(out ASnapshot: THbStateSnapshot;
      out AStatus: THbLoadStatus; out AReason: string): Boolean;
    function BackupCorruptUnlocked(const AFilePath: string): Boolean;
    function PublishSnapshotUnlocked(const ASnapshot: THbStateSnapshot;
      out AReason: string): Boolean;
    procedure ParseSnapshot(const AContent: string; out ASnapshot: THbStateSnapshot;
      out AStatus: THbLoadStatus; out AReason: string);
  public
    constructor Create(const AAppId, AUserId, AStorageDir: string);
    // IHbDisplayStateBackend
    function GetBackendId: string;
    function GetStorageDirectory: string;
    function Load: THbLoadResult;
    function Commit(const AAppId, AUserId: string; ASchemaVersion: Integer;
      const ADeltas: TArray<THbStateDelta>; ADeltaEpoch: Int64;
      ALockTimeoutMs: Cardinal): THbCommitReceipt;
    function Reset(const AAppId, AUserId: string; ASchemaVersion: Integer;
      ADeltaEpoch: Int64; ALockTimeoutMs: Cardinal): THbCommitReceipt;
  end;

implementation

const
  MAX_OP_LOG = 256;

constructor THbFileDisplayStateBackend.Create(const AAppId, AUserId, AStorageDir: string);
begin
  inherited Create;
  FAppId := AAppId;
  FUserId := AUserId;
  if AStorageDir <> '' then
    FDirectory := AStorageDir
  else
    FDirectory := TPath.Combine(TPath.GetHomePath, 'DeepBase\DisplayState');
  ForceDirectories(FDirectory);
end;

function THbFileDisplayStateBackend.GetBackendId: string;
begin
  Result := 'file-json-v2';
end;

function THbFileDisplayStateBackend.GetStorageDirectory: string;
begin
  Result := FDirectory;
end;

function THbFileDisplayStateBackend.DataFilePath: string;
begin
  Result := TPath.Combine(FDirectory, MakeStateFileName(FAppId, FUserId));
end;

function THbFileDisplayStateBackend.LockFilePath: string;
begin
  Result := DataFilePath + '.lock';
end;

function THbFileDisplayStateBackend.AcquireLock(out AHandle: THandle;
  ATimeoutMs: Cardinal; out AStatus: THbCommitStatus): Boolean;
var
  Overlapped: TOverlapped;
  Deadline: UInt64;
  WaitMs: Cardinal;
begin
  AHandle := INVALID_HANDLE_VALUE;
  AStatus := csFailed;
  ForceDirectories(ExtractFilePath(LockFilePath));

  AHandle := CreateFileW(PWideChar(LockFilePath), GENERIC_READ or GENERIC_WRITE,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE, nil,
    OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, 0);
  if AHandle = INVALID_HANDLE_VALUE then
  begin
    AStatus := csFailed;
    Exit(False);
  end;

  FillChar(Overlapped, SizeOf(Overlapped), 0);
  Deadline := GetTickCount64 + ATimeoutMs;

  repeat
    if LockFileEx(AHandle, LOCKFILE_EXCLUSIVE_LOCK or LOCKFILE_FAIL_IMMEDIATELY,
      0, 1, 0, Overlapped) then
    begin
      AStatus := csCommitted;
      Exit(True);
    end;

    WaitMs := 5;
    if GetTickCount64 + WaitMs > Deadline then
    begin
      CloseHandle(AHandle);
      AHandle := INVALID_HANDLE_VALUE;
      AStatus := csTimeout;
      Exit(False);
    end;
    Sleep(WaitMs);
  until False;
end;

procedure THbFileDisplayStateBackend.ReleaseLock(AHandle: THandle);
var
  Overlapped: TOverlapped;
begin
  if (AHandle <> 0) and (AHandle <> INVALID_HANDLE_VALUE) then
  begin
    FillChar(Overlapped, SizeOf(Overlapped), 0);
    UnlockFileEx(AHandle, 0, 1, 0, Overlapped);
    CloseHandle(AHandle);
  end;
end;

procedure THbFileDisplayStateBackend.ParseSnapshot(const AContent: string;
  out ASnapshot: THbStateSnapshot; out AStatus: THbLoadStatus; out AReason: string);
var
  Val: TJSONValue;
  Root: TJSONObject;
  Items: TJSONArray;
  FileApp, FileUser: string;
  Schema, RevisionInt: Integer;
  CellCount, OpCount: Integer;
begin
  ASnapshot := Default(THbStateSnapshot);
  ASnapshot.AppId := FAppId;
  ASnapshot.UserId := FUserId;
  AStatus := lsCorrupt;
  AReason := '';

  Val := TJSONObject.ParseJSONValue(AContent);
  if not (Val is TJSONObject) then
  begin
    Val.Free;
    AReason := 'JSON_PARSE_FAILED';
    Exit;
  end;

  Root := TJSONObject(Val);
  try
    FileApp := Root.GetValue<string>('app_id', '');
    FileUser := Root.GetValue<string>('user_id', '');
    if (FileApp <> '') and (FileApp <> FAppId) then
    begin
      AStatus := lsScopeMismatch;
      AReason := 'APP_ID_MISMATCH';
      Exit;
    end;
    if (FileUser <> '') and (FileUser <> FUserId) then
    begin
      AStatus := lsScopeMismatch;
      AReason := 'USER_ID_MISMATCH';
      Exit;
    end;

    Schema := 1;
    Root.TryGetValue<Integer>('schema_version', Schema);
    ASnapshot.SchemaVersion := Schema;
    RevisionInt := 0;
    Root.TryGetValue<Integer>('revision', RevisionInt);
    ASnapshot.Revision := RevisionInt;
    Root.TryGetValue<Int64>('reset_epoch', ASnapshot.Epoch);

    Items := Root.GetValue<TJSONArray>('cells');
    CellCount := 0;
    if Items <> nil then
    begin
      SetLength(ASnapshot.Cells, Items.Count);
      for var Item in Items do
      begin
        if not (Item is TJSONObject) then
          Continue;
        var JO := TJSONObject(Item);
        var Cell := Default(THbStateCell);
        var TStr := '';
        try
          Cell.SurfaceId := JO.GetValue<string>('surface_id', '');
          Cell.ControlId := JO.GetValue<string>('control_id', '');
          Cell.FieldName := JO.GetValue<string>('field', '');
          Cell.Value := JO.GetValue<string>('value', '');
          Cell.Generation := JO.GetValue<Int64>('gen', 1);
          Cell.Revision := JO.GetValue<Int64>('rev', 0);
          Cell.OpId := JO.GetValue<string>('op', '');
          TStr := JO.GetValue<string>('timestamp_utc', '');
        except
          Continue;
        end;
        Cell.IsDirty := False;
        Cell.Epoch := ASnapshot.Epoch;
        if TStr <> '' then
          TryISO8601ToDate(TStr, Cell.TimestampUtc, True)
        else
          Cell.TimestampUtc := 0;
        if Cell.FieldName = '' then
          Continue;
        ASnapshot.Cells[CellCount] := Cell;
        Inc(CellCount);
      end;
      SetLength(ASnapshot.Cells, CellCount);
    end;

    var OpsVal := Root.GetValue<TJSONArray>('op_log');
    OpCount := 0;
    if OpsVal <> nil then
    begin
      SetLength(ASnapshot.OpIds, OpsVal.Count);
      for var Op in OpsVal do
      begin
        if (Op is TJSONString) and (TJSONString(Op).Value <> '') then
        begin
          ASnapshot.OpIds[OpCount] := TJSONString(Op).Value;
          Inc(OpCount);
        end;
      end;
      SetLength(ASnapshot.OpIds, OpCount);
    end;

    AStatus := lsLoaded;
  finally
    Root.Free;
  end;
end;

function THbFileDisplayStateBackend.BackupCorruptUnlocked(const AFilePath: string): Boolean;
var
  Stamp: string;
  BackupPath: string;
begin
  Result := False;
  if not FileExists(AFilePath) then
    Exit(True);
  Stamp := FormatDateTime('yyyymmdd-hhnnsszzz', TTimeZone.Local.ToUniversalTime(Now));
  BackupPath := AFilePath + '.corrupt-' + Stamp + '.json';
  try
    TFile.Copy(AFilePath, BackupPath, False);
    Result := True;
  except
    Result := False;
  end;
end;

function THbFileDisplayStateBackend.ReadSnapshotUnlocked(out ASnapshot: THbStateSnapshot;
  out AStatus: THbLoadStatus; out AReason: string): Boolean;
var
  FilePath: string;
  Content: string;
begin
  FilePath := DataFilePath;
  ASnapshot := Default(THbStateSnapshot);
  AStatus := lsNotFound;
  AReason := '';
  if not FileExists(FilePath) then
    Exit(True);

  try
    Content := TFile.ReadAllText(FilePath, TEncoding.UTF8);
  except
    on E: Exception do
    begin
      AStatus := lsFailed;
      AReason := 'READ_FAILED';
      Exit(False);
    end;
  end;

  if Trim(Content) = '' then
  begin
    AStatus := lsCorrupt;
    AReason := 'EMPTY_FILE';
    BackupCorruptUnlocked(FilePath);
    Exit(True);
  end;

  ParseSnapshot(Content, ASnapshot, AStatus, AReason);
  if (AStatus = lsCorrupt) or (AStatus = lsScopeMismatch) then
    BackupCorruptUnlocked(FilePath);
  Result := True;
end;

function THbFileDisplayStateBackend.PublishSnapshotUnlocked(
  const ASnapshot: THbStateSnapshot; out AReason: string): Boolean;
var
  Root: TJSONObject;
  Items: TJSONArray;
  Ops: TJSONArray;
  Content: string;
  TargetPath, TempPath: string;
  Stream: TFileStream;
  Written: TBytes;
  I: Integer;
begin
  Result := False;
  AReason := '';
  TargetPath := DataFilePath;
  TempPath := TargetPath + '.' + TGuid.NewGuid.ToString + '.tmp';

  Root := TJSONObject.Create;
  try
    Root.AddPair('schema_version', TJSONNumber.Create(ASnapshot.SchemaVersion));
    Root.AddPair('revision', TJSONNumber.Create(ASnapshot.Revision));
    Root.AddPair('reset_epoch', TJSONNumber.Create(ASnapshot.Epoch));
    Root.AddPair('app_id', ASnapshot.AppId);
    Root.AddPair('user_id', ASnapshot.UserId);
    Root.AddPair('updated_utc', DateToISO8601(TTimeZone.Local.ToUniversalTime(Now), True));

    Items := TJSONArray.Create;
    for var Cell in ASnapshot.Cells do
    begin
      var JO := TJSONObject.Create;
      JO.AddPair('surface_id', Cell.SurfaceId);
      JO.AddPair('control_id', Cell.ControlId);
      JO.AddPair('field', Cell.FieldName);
      JO.AddPair('value', Cell.Value);
      JO.AddPair('gen', TJSONNumber.Create(Cell.Generation));
      JO.AddPair('rev', TJSONNumber.Create(Cell.Revision));
      if Cell.OpId <> '' then
        JO.AddPair('op', Cell.OpId);
      JO.AddPair('timestamp_utc', DateToISO8601(Cell.TimestampUtc, True));
      Items.AddElement(JO);
    end;
    Root.AddPair('cells', Items);

    Ops := TJSONArray.Create;
    I := 0;
    if Length(ASnapshot.OpIds) > MAX_OP_LOG then
      I := Length(ASnapshot.OpIds) - MAX_OP_LOG;
    while I <= High(ASnapshot.OpIds) do
    begin
      Ops.Add(ASnapshot.OpIds[I]);
      Inc(I);
    end;
    Root.AddPair('op_log', Ops);

    Content := Root.ToJSON;
  finally
    Root.Free;
  end;

  Written := TEncoding.UTF8.GetBytes(Content);
  try
    Stream := TFileStream.Create(TempPath, fmCreate or fmShareExclusive);
    try
      Stream.WriteBuffer(Written[0], Length(Written));
      FlushFileBuffers(Stream.Handle);
    finally
      Stream.Free;
    end;
  except
    AReason := 'TEMP_WRITE_FAILED';
    DeleteFileW(PWideChar(TempPath));
    Exit(False);
  end;

  if FileExists(TargetPath) then
  begin
    if not ReplaceFileW(PWideChar(TargetPath), PWideChar(TempPath), nil,
      REPLACEFILE_IGNORE_MERGE_ERRORS, nil, nil) then
    begin
      AReason := Format('REPLACE_FAILED_%d', [GetLastError]);
      DeleteFileW(PWideChar(TempPath));
      Exit(False);
    end;
  end
  else
  begin
    if not MoveFileExW(PWideChar(TempPath), PWideChar(TargetPath), MOVEFILE_WRITE_THROUGH) then
    begin
      AReason := Format('MOVE_FAILED_%d', [GetLastError]);
      DeleteFileW(PWideChar(TempPath));
      Exit(False);
    end;
  end;

  Result := True;
end;

function THbFileDisplayStateBackend.Load: THbLoadResult;
var
  Snapshot: THbStateSnapshot;
  Status: THbLoadStatus;
  Reason: string;
begin
  FLastLoadStatus := lsNotFound;
  FLastLoadReason := '';
  if not ReadSnapshotUnlocked(Snapshot, Status, Reason) then
  begin
    FLastLoadStatus := Status;
    FLastLoadReason := Reason;
    Exit(THbLoadResult.Create(Status, Snapshot, Reason));
  end;
  FLastLoadStatus := Status;
  FLastLoadReason := Reason;
  Result := THbLoadResult.Create(Status, Snapshot, Reason);
end;

function THbFileDisplayStateBackend.Commit(const AAppId, AUserId: string;
  ASchemaVersion: Integer; const ADeltas: TArray<THbStateDelta>;
  ADeltaEpoch: Int64; ALockTimeoutMs: Cardinal): THbCommitReceipt;
var
  LockHandle: THandle;
  LockStatus: THbCommitStatus;
  Snapshot: THbStateSnapshot;
  LoadStatus: THbLoadStatus;
  Reason: string;
  Applied, Discarded, Deduped: Integer;
  NewRevision: Int64;
  Changed: Boolean;
  PublishReason: string;
  OpExists: Boolean;
  CellIndex: TDictionary<string, Integer>;
begin
  if not AcquireLock(LockHandle, ALockTimeoutMs, LockStatus) then
  begin
    if LockStatus = csTimeout then
      Exit(THbCommitReceipt.Create(csTimeout, 0, ADeltaEpoch, 0, 0, 'LOCK_TIMEOUT'))
    else
      Exit(THbCommitReceipt.Create(csFailed, 0, ADeltaEpoch, 0, 0, 'LOCK_ACQUIRE_FAILED'));
  end;

  try
    if not ReadSnapshotUnlocked(Snapshot, LoadStatus, Reason) then
      Exit(THbCommitReceipt.Create(csFailed, 0, ADeltaEpoch, 0, 0, Reason));

    case LoadStatus of
      lsScopeMismatch:
        Exit(THbCommitReceipt.Create(csFailed, 0, ADeltaEpoch, 0, 0, Reason));
      lsUnsupportedSchema:
        Exit(THbCommitReceipt.Create(csReadOnlySchema, 0, ADeltaEpoch, 0, 0, Reason));
    end;

    if Snapshot.SchemaVersion > ASchemaVersion then
      Exit(THbCommitReceipt.Create(csReadOnlySchema, Snapshot.Revision,
        Snapshot.Epoch, 0, 0, 'FUTURE_SCHEMA_READ_ONLY'));

    Snapshot.AppId := AAppId;
    Snapshot.UserId := AUserId;
    Snapshot.SchemaVersion := ASchemaVersion;

    CellIndex := TDictionary<string, Integer>.Create;
    try
      for var I := 0 to High(Snapshot.Cells) do
        CellIndex.AddOrSetValue(
          MakeStateScopeKey(Snapshot.Cells[I].SurfaceId, Snapshot.Cells[I].ControlId) +
          '/' + Snapshot.Cells[I].FieldName, I);

      Applied := 0;
      Discarded := 0;
      Deduped := 0;
      NewRevision := Snapshot.Revision;
      Changed := False;

      for var Delta in ADeltas do
      begin
        if Delta.Epoch < Snapshot.Epoch then
        begin
          Inc(Discarded);
          Continue;
        end;

        OpExists := False;
        for var Op in Snapshot.OpIds do
          if (Op <> '') and SameText(Op, Delta.OpId) then
          begin
            OpExists := True;
            Break;
          end;
        if OpExists then
        begin
          Inc(Deduped);
          Inc(Applied);
          Continue;
        end;

        if not Changed then
        begin
          NewRevision := Snapshot.Revision + 1;
          Changed := True;
        end;

        var Key := MakeStateScopeKey(Delta.SurfaceId, Delta.ControlId) + '/' + Delta.FieldName;
        var Idx: Integer;
        var NewCell := THbStateCell.Create(Delta.SurfaceId, Delta.ControlId,
          Delta.FieldName, Delta.Value, 1, TTimeZone.Local.ToUniversalTime(Now),
          False, Snapshot.Epoch, NewRevision, Delta.OpId);
        if CellIndex.TryGetValue(Key, Idx) then
          Snapshot.Cells[Idx] := NewCell
        else
        begin
          SetLength(Snapshot.Cells, Length(Snapshot.Cells) + 1);
          Idx := High(Snapshot.Cells);
          Snapshot.Cells[Idx] := NewCell;
          CellIndex.AddOrSetValue(Key, Idx);
        end;

        SetLength(Snapshot.OpIds, Length(Snapshot.OpIds) + 1);
        Snapshot.OpIds[High(Snapshot.OpIds)] := Delta.OpId;
        Inc(Applied);
      end;

      if Applied = 0 then
      begin
        if Discarded > 0 then
          Exit(THbCommitReceipt.Create(csConflict, Snapshot.Revision, Snapshot.Epoch,
            0, Discarded, 'STALE_EPOCH_ALL_DELTAS_DISCARDED'));
        Exit(THbCommitReceipt.Create(csCommitted, Snapshot.Revision, Snapshot.Epoch,
          0, 0, 'NO_DIRTY_DELTAS'));
      end;

      Snapshot.Revision := NewRevision;
      if not PublishSnapshotUnlocked(Snapshot, PublishReason) then
        Exit(THbCommitReceipt.Create(csFailed, Snapshot.Revision - 1, Snapshot.Epoch,
          Applied, Discarded, PublishReason));

      var ReceiptReason := '';
      if Deduped > 0 then
        ReceiptReason := 'DEDUPED_' + IntToStr(Deduped);
      if Discarded > 0 then
      begin
        if ReceiptReason <> '' then
          ReceiptReason := ReceiptReason + '+';
        Result := THbCommitReceipt.Create(csConflict, Snapshot.Revision, Snapshot.Epoch,
          Applied, Discarded, ReceiptReason + 'PARTIAL_STALE_EPOCH_DISCARDED')
      end
      else
        Result := THbCommitReceipt.Create(csCommitted, Snapshot.Revision, Snapshot.Epoch,
          Applied, Discarded, ReceiptReason);
    finally
      CellIndex.Free;
    end;
  finally
    ReleaseLock(LockHandle);
  end;
end;

function THbFileDisplayStateBackend.Reset(const AAppId, AUserId: string;
  ASchemaVersion: Integer; ADeltaEpoch: Int64;
  ALockTimeoutMs: Cardinal): THbCommitReceipt;
var
  LockHandle: THandle;
  LockStatus: THbCommitStatus;
  Snapshot: THbStateSnapshot;
  LoadStatus: THbLoadStatus;
  Reason: string;
  NewEpoch: Int64;
  PublishReason: string;
begin
  if not AcquireLock(LockHandle, ALockTimeoutMs, LockStatus) then
  begin
    if LockStatus = csTimeout then
      Exit(THbCommitReceipt.Create(csTimeout, 0, ADeltaEpoch, 0, 0, 'LOCK_TIMEOUT'))
    else
      Exit(THbCommitReceipt.Create(csFailed, 0, ADeltaEpoch, 0, 0, 'LOCK_ACQUIRE_FAILED'));
  end;

  try
    if not ReadSnapshotUnlocked(Snapshot, LoadStatus, Reason) then
      Exit(THbCommitReceipt.Create(csFailed, 0, ADeltaEpoch, 0, 0, Reason));

    if LoadStatus = lsScopeMismatch then
      Exit(THbCommitReceipt.Create(csFailed, 0, ADeltaEpoch, 0, 0, Reason));
    if Snapshot.SchemaVersion > ASchemaVersion then
      Exit(THbCommitReceipt.Create(csReadOnlySchema, Snapshot.Revision,
        Snapshot.Epoch, 0, 0, 'FUTURE_SCHEMA_READ_ONLY'));

    NewEpoch := Max(Snapshot.Epoch, ADeltaEpoch) + 1;
    var NewRevision := Snapshot.Revision + 1;
    Snapshot := Default(THbStateSnapshot);
    Snapshot.SchemaVersion := ASchemaVersion;
    Snapshot.Revision := NewRevision;
    Snapshot.Epoch := NewEpoch;
    Snapshot.AppId := AAppId;
    Snapshot.UserId := AUserId;

    if not PublishSnapshotUnlocked(Snapshot, PublishReason) then
      Exit(THbCommitReceipt.Create(csFailed, 0, ADeltaEpoch, 0, 0, PublishReason));

    Result := THbCommitReceipt.Create(csCommitted, Snapshot.Revision, Snapshot.Epoch, 0, 0, '');
  finally
    ReleaseLock(LockHandle);
  end;
end;

initialization
  RegisterDisplayStateBackendFactory(
    function(const AAppId, AUserId, AStorageDir: string): IHbDisplayStateBackend
    begin
      Result := THbFileDisplayStateBackend.Create(AAppId, AUserId, AStorageDir);
    end);

end.
