unit DeepBase.Sync.StateStore;

{*******************************************************************************
  DeepBase.Sync.StateStore - Atomic Baseline Manifest, Resume Checkpoints & Planner
  Part of DeepBase self-developed native sync kernel (no Syncthing dependency).
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.Generics.Defaults,
  System.JSON,
  System.IOUtils,
  System.DateUtils,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  DeepBase.FS.IndexContract,
  DeepBase.Sync.Types;

procedure WriteFileAtomicDurableUtf8(const ATargetPath, AContent: string);
procedure WriteBytesAtomicDurable(const ATargetPath: string; const ABytes: TBytes);
function NewSyncGuid8: string;

type
  TDbSyncCheckpoint = record
    RelPath: string;
    WholeSha256: string;
    TotalChunks: Integer;
    DoneChunkHashes: TArray<string>;
  end;

  TDbSyncStateStore = class
  private
    FStatePath: string;
    FCkptPath: string;
    FCheckpoints: TDictionary<string, TDbSyncCheckpoint>;
    procedure LoadCheckpoints;
    procedure SaveCheckpoints;
  public
    constructor Create(const ARootDir: string);
    destructor Destroy; override;

    function LoadBaseline: TArray<TDbSyncFileEntry>;
    procedure SaveBaseline(const AEntries: TArray<TDbSyncFileEntry>);

    function HasCompletedChunk(const ARelPath, AWholeSha256, AChunkSha256: string): Boolean;
    procedure MarkChunkCompleted(const ARelPath, AWholeSha256: string;
      ATotalChunks: Integer; const AChunkSha256: string);
    procedure ClearFileCheckpoint(const ARelPath: string);

    property StatePath: string read FStatePath;
    property CheckpointPath: string read FCkptPath;
  end;

  TDbSyncPlanner = class
  public
    class function BuildPlan(AMode: TDbSyncMode; AConflictPolicy: TDbSyncConflictPolicy;
      const ABaseline, ALocal, ARemote: TArray<TDbSyncFileEntry>;
      AUtcNow: TDateTime = 0): TArray<TDbSyncPlanItem>; static;
  end;

implementation

procedure WriteBytesAtomicDurable(const ATargetPath: string; const ABytes: TBytes);
var
  LDir, LTmpPath: string;
  LGUID: TGUID;
  LStream: TFileStream;
  {$IFDEF MSWINDOWS}
  LMoveOk: Boolean;
  {$ENDIF}
begin
  LDir := TPath.GetDirectoryName(ATargetPath);
  if (LDir <> '') and (not TDirectory.Exists(LDir)) then
    TDirectory.CreateDirectory(LDir);

  CreateGUID(LGUID);
  LTmpPath := ATargetPath + '.tmp-' + Copy(GUIDToString(LGUID), 2, 8);
  try
    LStream := TFileStream.Create(LTmpPath, fmCreate or fmShareExclusive);
    try
      if Length(ABytes) > 0 then
        LStream.WriteBuffer(ABytes[0], Length(ABytes));
      {$IFDEF MSWINDOWS}
      if not FlushFileBuffers(LStream.Handle) then
        RaiseLastOSError;
      {$ENDIF}
    finally
      LStream.Free;
    end;

    {$IFDEF MSWINDOWS}
    LMoveOk := MoveFileExW(PChar(LTmpPath), PChar(ATargetPath),
      MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH);
    if not LMoveOk then
      RaiseLastOSError;
    {$ELSE}
    if TFile.Exists(ATargetPath) then
      TFile.Delete(ATargetPath);
    TFile.Move(LTmpPath, ATargetPath);
    {$ENDIF}
  except
    if TFile.Exists(LTmpPath) then
      try TFile.Delete(LTmpPath); except end;
    raise;
  end;
end;

procedure WriteFileAtomicDurableUtf8(const ATargetPath, AContent: string);
begin
  WriteBytesAtomicDurable(ATargetPath, TEncoding.UTF8.GetBytes(AContent));
end;

function NewSyncGuid8: string;
var
  LGUID: TGUID;
begin
  CreateGUID(LGUID);
  Result := LowerCase(StringReplace(Copy(GUIDToString(LGUID), 2, 9), '-', '', [rfReplaceAll]));
  Result := Copy(Result, 1, 8);
end;

{ TDbSyncStateStore }

constructor TDbSyncStateStore.Create(const ARootDir: string);
begin
  inherited Create;
  FStatePath := TPath.Combine(ARootDir, DB_SYNC_STATE_FILENAME);
  FCkptPath := TPath.Combine(ARootDir, DB_SYNC_CKPT_FILENAME);
  FCheckpoints := TDictionary<string, TDbSyncCheckpoint>.Create;
  LoadCheckpoints;
end;

destructor TDbSyncStateStore.Destroy;
begin
  FreeAndNil(FCheckpoints);
  inherited;
end;

function TDbSyncStateStore.LoadBaseline: TArray<TDbSyncFileEntry>;
var
  LText: string;
  LObj: TJSONObject;
  LArr: TJSONArray;
begin
  SetLength(Result, 0);
  if not TFile.Exists(FStatePath) then Exit;
  LText := TFile.ReadAllText(FStatePath, TEncoding.UTF8);
  LObj := TJSONObject.ParseJSONValue(LText) as TJSONObject;
  if LObj = nil then Exit;
  try
    if LObj.TryGetValue<TJSONArray>('entries', LArr) then
      Result := SyncEntriesArrayFromJson(LArr);
  finally
    LObj.Free;
  end;
end;

procedure TDbSyncStateStore.SaveBaseline(const AEntries: TArray<TDbSyncFileEntry>);
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('version', TJSONNumber.Create(DB_SYNC_PROTO_VERSION));
    LObj.AddPair('savedUtc', DateToISO8601(TTimeZone.Local.ToUniversalTime(Now), True));
    LObj.AddPair('entries', SyncEntriesArrayToJson(AEntries));
    WriteFileAtomicDurableUtf8(FStatePath, LObj.ToJSON);
  finally
    LObj.Free;
  end;
end;

procedure TDbSyncStateStore.LoadCheckpoints;
var
  LText: string;
  LObj, LCkObj: TJSONObject;
  LArr, LHashes: TJSONArray;
  LCk: TDbSyncCheckpoint;
  I, J: Integer;
begin
  FCheckpoints.Clear;
  if not TFile.Exists(FCkptPath) then Exit;
  try
    LText := TFile.ReadAllText(FCkptPath, TEncoding.UTF8);
    LObj := TJSONObject.ParseJSONValue(LText) as TJSONObject;
    if LObj = nil then Exit;
    try
      if LObj.TryGetValue<TJSONArray>('items', LArr) then
        for I := 0 to LArr.Count - 1 do
        begin
          LCkObj := LArr.Items[I] as TJSONObject;
          LCk := Default(TDbSyncCheckpoint);
          LCk.RelPath := LCkObj.GetValue<string>('relPath', '');
          LCk.WholeSha256 := LowerCase(LCkObj.GetValue<string>('wholeSha256', ''));
          LCk.TotalChunks := LCkObj.GetValue<Integer>('totalChunks', 0);
          if LCkObj.TryGetValue<TJSONArray>('done', LHashes) then
          begin
            SetLength(LCk.DoneChunkHashes, LHashes.Count);
            for J := 0 to LHashes.Count - 1 do
              LCk.DoneChunkHashes[J] := LowerCase(LHashes.Items[J].Value);
          end;
          if LCk.RelPath <> '' then
            FCheckpoints.AddOrSetValue(LCk.RelPath, LCk);
        end;
    finally
      LObj.Free;
    end;
  except
    // Corrupt checkpoint resets cleanly without breaking sync correctness.
    FCheckpoints.Clear;
  end;
end;

procedure TDbSyncStateStore.SaveCheckpoints;
var
  LObj, LCkObj: TJSONObject;
  LArr, LHashes: TJSONArray;
  LPair: TPair<string, TDbSyncCheckpoint>;
  LH: string;
begin
  if FCheckpoints.Count = 0 then
  begin
    if TFile.Exists(FCkptPath) then
      TFile.Delete(FCkptPath);
    Exit;
  end;

  LObj := TJSONObject.Create;
  try
    LObj.AddPair('version', TJSONNumber.Create(DB_SYNC_PROTO_VERSION));
    LArr := TJSONArray.Create;
    for LPair in FCheckpoints do
    begin
      LCkObj := TJSONObject.Create;
      LCkObj.AddPair('relPath', LPair.Value.RelPath);
      LCkObj.AddPair('wholeSha256', LPair.Value.WholeSha256);
      LCkObj.AddPair('totalChunks', TJSONNumber.Create(LPair.Value.TotalChunks));
      LHashes := TJSONArray.Create;
      for LH in LPair.Value.DoneChunkHashes do
        LHashes.Add(LH);
      LCkObj.AddPair('done', LHashes);
      LArr.AddElement(LCkObj);
    end;
    LObj.AddPair('items', LArr);
    WriteFileAtomicDurableUtf8(FCkptPath, LObj.ToJSON);
  finally
    LObj.Free;
  end;
end;

function TDbSyncStateStore.HasCompletedChunk(const ARelPath, AWholeSha256,
  AChunkSha256: string): Boolean;
var
  LCk: TDbSyncCheckpoint;
  LNormWhole, LNormChunk, LH: string;
begin
  Result := False;
  if not FCheckpoints.TryGetValue(ARelPath, LCk) then Exit;
  LNormWhole := LowerCase(AWholeSha256);
  if LCk.WholeSha256 <> LNormWhole then Exit;
  LNormChunk := LowerCase(AChunkSha256);
  for LH in LCk.DoneChunkHashes do
    if LH = LNormChunk then Exit(True);
end;

procedure TDbSyncStateStore.MarkChunkCompleted(const ARelPath, AWholeSha256: string;
  ATotalChunks: Integer; const AChunkSha256: string);
var
  LCk: TDbSyncCheckpoint;
  LNormWhole, LNormChunk, LH: string;
begin
  LNormWhole := LowerCase(AWholeSha256);
  LNormChunk := LowerCase(AChunkSha256);
  if (not FCheckpoints.TryGetValue(ARelPath, LCk)) or
     (LCk.WholeSha256 <> LNormWhole) then
  begin
    LCk := Default(TDbSyncCheckpoint);
    LCk.RelPath := ARelPath;
    LCk.WholeSha256 := LNormWhole;
    LCk.TotalChunks := ATotalChunks;
    SetLength(LCk.DoneChunkHashes, 0);
  end;
  for LH in LCk.DoneChunkHashes do
    if LH = LNormChunk then Exit;
  SetLength(LCk.DoneChunkHashes, Length(LCk.DoneChunkHashes) + 1);
  LCk.DoneChunkHashes[High(LCk.DoneChunkHashes)] := LNormChunk;
  FCheckpoints.AddOrSetValue(ARelPath, LCk);
  SaveCheckpoints;
end;

procedure TDbSyncStateStore.ClearFileCheckpoint(const ARelPath: string);
begin
  if FCheckpoints.ContainsKey(ARelPath) then
  begin
    FCheckpoints.Remove(ARelPath);
    SaveCheckpoints;
  end;
end;

{ TDbSyncPlanner }

function EntryMatches(const A, B: TDbSyncFileEntry): Boolean;
begin
  Result := (A.Size = B.Size) and
            SameText(A.WholeSha256, B.WholeSha256);
end;

function HasMatchingConflictCopyForPath(const ARelPath: string;
  const ARemoteEntry: TDbSyncFileEntry;
  ALocalMap: TDictionary<string, TDbSyncFileEntry>): Boolean;
var
  LNorm, LDir, LFile, LStem, LExt, LPrefix: string;
  LSlash, LDot: Integer;
  LPair: TPair<string, TDbSyncFileEntry>;
begin
  Result := False;
  LNorm := StringReplace(ARelPath, '\', '/', [rfReplaceAll]);
  LSlash := LastDelimiter('/', LNorm);
  if LSlash > 0 then
  begin
    LDir := Copy(LNorm, 1, LSlash);
    LFile := Copy(LNorm, LSlash + 1, MaxInt);
  end
  else
  begin
    LDir := '';
    LFile := LNorm;
  end;
  LDot := LastDelimiter('.', LFile);
  if LDot > 1 then
  begin
    LStem := Copy(LFile, 1, LDot - 1);
    LExt := Copy(LFile, LDot, MaxInt);
  end
  else
  begin
    LStem := LFile;
    LExt := '';
  end;
  LPrefix := LDir + LStem + '.conflict-';
  for LPair in ALocalMap do
    if LPair.Key.StartsWith(LPrefix, True) and
       ((LExt = '') or LPair.Key.EndsWith(LExt, True)) and
       EntryMatches(LPair.Value, ARemoteEntry) then
      Exit(True);
end;

function IndexEntries(const AArr: TArray<TDbSyncFileEntry>): TDictionary<string, TDbSyncFileEntry>;
var
  LE: TDbSyncFileEntry;
begin
  Result := TDictionary<string, TDbSyncFileEntry>.Create;
  for LE in AArr do
    if not LE.Deleted then
      Result.AddOrSetValue(LE.RelPath, LE);
end;

function FindMissingRenameMatch(const ANewEntry: TDbSyncFileEntry;
  ABaseMap, ACurMap, AOtherMap, AUsedOld: TDictionary<string, TDbSyncFileEntry>;
  AUseFileId: Boolean; out AOldPath: string): Boolean;
var
  LPair: TPair<string, TDbSyncFileEntry>;
  LIdMatch, LHashMatch: Boolean;
begin
  AOldPath := '';
  for LPair in ABaseMap do
  begin
    if ACurMap.ContainsKey(LPair.Key) then Continue;
    if (AUsedOld <> nil) and AUsedOld.ContainsKey(LPair.Key) then Continue;
    if (AOtherMap <> nil) and (not AOtherMap.ContainsKey(LPair.Key)) then Continue;

    LIdMatch := AUseFileId and (not ANewEntry.FileId.IsZero) and
                ANewEntry.FileId.Equals(LPair.Value.FileId) and
                (ANewEntry.Size = LPair.Value.Size);
    LHashMatch := (ANewEntry.Size > 0) and (ANewEntry.WholeSha256 <> '') and
                  (ANewEntry.Size = LPair.Value.Size) and
                  SameText(ANewEntry.WholeSha256, LPair.Value.WholeSha256);
    if LIdMatch or LHashMatch then
    begin
      AOldPath := LPair.Key;
      Exit(True);
    end;
  end;
  Result := False;
end;

class function TDbSyncPlanner.BuildPlan(AMode: TDbSyncMode;
  AConflictPolicy: TDbSyncConflictPolicy;
  const ABaseline, ALocal, ARemote: TArray<TDbSyncFileEntry>;
  AUtcNow: TDateTime): TArray<TDbSyncPlanItem>;
var
  LBaseMap, LLocalMap, LRemoteMap: TDictionary<string, TDbSyncFileEntry>;
  LAllPaths: TList<string>;
  LPathSet: TDictionary<string, Byte>;
  LConsumedOld, LConsumedNew: TDictionary<string, TDbSyncFileEntry>;
  LPlan: TList<TDbSyncPlanItem>;
  LPath, LOldPath: string;
  LHasBase, LHasLocal, LHasRemote: Boolean;
  LBaseE, LLocalE, LRemoteE: TDbSyncFileEntry;
  LItem: TDbSyncPlanItem;
  LLocalChanged, LRemoteChanged: Boolean;
  LUtc: TDateTime;

  procedure AddPath(const P: string);
  begin
    if not LPathSet.ContainsKey(P) then
    begin
      LPathSet.Add(P, 1);
      LAllPaths.Add(P);
    end;
  end;

begin
  if AUtcNow <= 0 then
    LUtc := TTimeZone.Local.ToUniversalTime(Now)
  else
    LUtc := AUtcNow;

  LBaseMap := IndexEntries(ABaseline);
  LLocalMap := IndexEntries(ALocal);
  LRemoteMap := IndexEntries(ARemote);
  LAllPaths := TList<string>.Create;
  LPathSet := TDictionary<string, Byte>.Create;
  LConsumedOld := TDictionary<string, TDbSyncFileEntry>.Create;
  LConsumedNew := TDictionary<string, TDbSyncFileEntry>.Create;
  LPlan := TList<TDbSyncPlanItem>.Create;
  try
    for LPath in LBaseMap.Keys do AddPath(LPath);
    for LPath in LLocalMap.Keys do AddPath(LPath);
    for LPath in LRemoteMap.Keys do AddPath(LPath);
    LAllPaths.Sort(TComparer<string>.Construct(
      function(const A, B: string): Integer
      begin
        Result := CompareStr(A, B);
      end));

    // Pass 1: Detect zero-retransfer local renames/moves (prefer FileId128, then WholeSha256).
    for LPath in LAllPaths do
    begin
      if (not LLocalMap.TryGetValue(LPath, LLocalE)) then Continue;
      if LBaseMap.ContainsKey(LPath) or LRemoteMap.ContainsKey(LPath) then Continue;
      if FindMissingRenameMatch(LLocalE, LBaseMap, LLocalMap, LRemoteMap, LConsumedOld, True, LOldPath) or
         FindMissingRenameMatch(LLocalE, LBaseMap, LLocalMap, LRemoteMap, LConsumedOld, False, LOldPath) then
      begin
        LBaseE := LBaseMap[LOldPath];
        LRemoteE := LRemoteMap[LOldPath];
        if EntryMatches(LRemoteE, LBaseE) and EntryMatches(LLocalE, LBaseE) then
        begin
          LItem := Default(TDbSyncPlanItem);
          LItem.Kind := sakRemoteRenameMove;
          LItem.OldRelPath := LOldPath;
          LItem.RelPath := LPath;
          LItem.SourceEntry := LLocalE;
          LItem.TargetEntry := LRemoteE;
          LPlan.Add(LItem);
          LConsumedOld.AddOrSetValue(LOldPath, LBaseE);
          LConsumedNew.AddOrSetValue(LPath, LLocalE);
        end;
      end;
    end;

    // Pass 2: In two-way mode, detect remote renames/moves.
    if AMode = smTwoWayControlled then
      for LPath in LAllPaths do
      begin
        if not LRemoteMap.TryGetValue(LPath, LRemoteE) then Continue;
        if LBaseMap.ContainsKey(LPath) or LLocalMap.ContainsKey(LPath) then Continue;
        if LConsumedNew.ContainsKey(LPath) then Continue;
        if FindMissingRenameMatch(LRemoteE, LBaseMap, LRemoteMap, LLocalMap, LConsumedOld, False, LOldPath) then
        begin
          LBaseE := LBaseMap[LOldPath];
          LLocalE := LLocalMap[LOldPath];
          if EntryMatches(LLocalE, LBaseE) and EntryMatches(LRemoteE, LBaseE) then
          begin
            LItem := Default(TDbSyncPlanItem);
            LItem.Kind := sakLocalRenameMove;
            LItem.OldRelPath := LOldPath;
            LItem.RelPath := LPath;
            LItem.SourceEntry := LRemoteE;
            LItem.TargetEntry := LLocalE;
            LPlan.Add(LItem);
            LConsumedOld.AddOrSetValue(LOldPath, LBaseE);
            LConsumedNew.AddOrSetValue(LPath, LRemoteE);
          end;
        end;
      end;

    // Pass 3: Reconcile remaining paths deterministically.
    for LPath in LAllPaths do
    begin
      if LConsumedOld.ContainsKey(LPath) or LConsumedNew.ContainsKey(LPath) then Continue;

      LHasBase := LBaseMap.TryGetValue(LPath, LBaseE);
      LHasLocal := LLocalMap.TryGetValue(LPath, LLocalE);
      LHasRemote := LRemoteMap.TryGetValue(LPath, LRemoteE);
      LItem := Default(TDbSyncPlanItem);
      LItem.RelPath := LPath;

      if AMode = smOneWayMirror then
      begin
        if LHasLocal and (not LHasRemote) then
        begin
          LItem.Kind := sakUploadFile;
          LItem.SourceEntry := LLocalE;
          LPlan.Add(LItem);
        end
        else if LHasLocal and LHasRemote and (not EntryMatches(LLocalE, LRemoteE)) then
        begin
          LItem.Kind := sakUploadFile;
          LItem.SourceEntry := LLocalE;
          LItem.TargetEntry := LRemoteE;
          LPlan.Add(LItem);
        end
        else if (not LHasLocal) and LHasRemote then
        begin
          LItem.Kind := sakDeleteRemote;
          LItem.TargetEntry := LRemoteE;
          LPlan.Add(LItem);
        end;
      end
      else
      begin
        // Controlled two-way sync using baseline.
        if LHasLocal and LHasRemote then
        begin
          if EntryMatches(LLocalE, LRemoteE) then Continue;
          if LHasBase then
          begin
            LLocalChanged := not EntryMatches(LLocalE, LBaseE);
            LRemoteChanged := not EntryMatches(LRemoteE, LBaseE);
          end
          else
          begin
            LLocalChanged := True;
            LRemoteChanged := True;
          end;

          if LLocalChanged and (not LRemoteChanged) then
          begin
            LItem.Kind := sakUploadFile;
            LItem.SourceEntry := LLocalE;
            LItem.TargetEntry := LRemoteE;
            LPlan.Add(LItem);
          end
          else if LRemoteChanged and (not LLocalChanged) then
          begin
            LItem.Kind := sakDownloadFile;
            LItem.SourceEntry := LRemoteE;
            LItem.TargetEntry := LLocalE;
            LPlan.Add(LItem);
          end
          else
          begin
            // Both sides diverged!
            case AConflictPolicy of
              scpPreferSource:
                begin
                  LItem.Kind := sakUploadFile;
                  LItem.SourceEntry := LLocalE;
                  LItem.TargetEntry := LRemoteE;
                end;
              scpPreferNewerMtime:
                if LLocalE.MtimeUtcMs >= LRemoteE.MtimeUtcMs then
                begin
                  LItem.Kind := sakUploadFile;
                  LItem.SourceEntry := LLocalE;
                  LItem.TargetEntry := LRemoteE;
                end
                else
                begin
                  LItem.Kind := sakDownloadFile;
                  LItem.SourceEntry := LRemoteE;
                  LItem.TargetEntry := LLocalE;
                end;
            else
              begin
                if HasMatchingConflictCopyForPath(LPath, LRemoteE, LLocalMap) then
                begin
                  // Interrupted prior conflict already saved remote B locally: converge canonical path to local A.
                  LItem.Kind := sakUploadFile;
                  LItem.SourceEntry := LLocalE;
                  LItem.TargetEntry := LRemoteE;
                end
                else
                begin
                  LItem.Kind := sakConflictCopy;
                  LItem.SourceEntry := LRemoteE;
                  LItem.TargetEntry := LLocalE;
                  LItem.ConflictRelPath := BuildSyncConflictCopyPath(LPath, LUtc, NewSyncGuid8);
                end;
              end;
            end;
            LPlan.Add(LItem);
          end;
        end
        else if LHasLocal and (not LHasRemote) then
        begin
          if LHasBase and EntryMatches(LLocalE, LBaseE) then
          begin
            LItem.Kind := sakDeleteLocal;
            LItem.TargetEntry := LLocalE;
          end
          else
          begin
            LItem.Kind := sakUploadFile;
            LItem.SourceEntry := LLocalE;
          end;
          LPlan.Add(LItem);
        end
        else if (not LHasLocal) and LHasRemote then
        begin
          if LHasBase and EntryMatches(LRemoteE, LBaseE) then
          begin
            LItem.Kind := sakDeleteRemote;
            LItem.TargetEntry := LRemoteE;
          end
          else
          begin
            LItem.Kind := sakDownloadFile;
            LItem.SourceEntry := LRemoteE;
          end;
          LPlan.Add(LItem);
        end;
      end;
    end;

    Result := LPlan.ToArray;
  finally
    LPlan.Free;
    LConsumedNew.Free;
    LConsumedOld.Free;
    LPathSet.Free;
    LAllPaths.Free;
    LRemoteMap.Free;
    LLocalMap.Free;
    LBaseMap.Free;
  end;
end;

end.
