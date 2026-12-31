unit IndexSvc.Snapshot;

{ ============================================================================
  IndexSvc.Snapshot - CRC32C Atomic Snapshot Persistence (AppliedUsn Only)

  Contract (WO-DEEPBASE-L1-WP8 V3.1 Sec 3.2):
    - Persists ONLY AppliedUsn (never unapplied live NextUsn), FormatVersion,
      VolumeGuid, VolumeSerial, AppliedJournalId, FailedDirs, and Object+Edge
      + NameArena tables with trailing CRC32C checksum.
    - NEVER persists ChangeLogEpochGuid (restarting service generates a fresh
      epoch so old logical cursors always return resync_required=true).
    - Atomic write: write <path>.snap.tmp -> FlushFileBuffers -> MoveFileExW
      (MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH).
    - Load verifies magic, FormatVersion, trailing CRC32C, and optional live
      journal continuity invariant max(FirstUsn, LowestValidUsn) <= AppliedUsn.
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.Generics.Defaults,
  Winapi.Windows,
  DeepBase.FS.IndexContract,
  DeepBase.FS.NtfsIndex,
  DeepBase.Text.Pinyin,
  IndexSvc.MmapStore,
  IndexSvc.DeltaOverlay,
  IndexSvc.Engine;

const
  DB_SNAPSHOT_MAGIC: array[0..7] of AnsiChar = 'DBIDX001';
  DB_SNAPSHOT_VERSION: UInt32 = 1;

function ComputeCrc32C(Seed: UInt32; Data: PByte; Len: NativeUInt): UInt32;
function SaveEngineSnapshotAtomic(const FilePath: string;
  const Data: TDbSnapshotRawData; out ErrorMessage: string): Boolean;
function SaveEngineSnapshotDirect(Engine: TDbVolumeIndexEngine;
  const FilePath: string; out ErrorMessage: string): Boolean;
function LoadEngineSnapshot(const FilePath: string;
  out Data: TDbSnapshotRawData; out ErrorMessage: string): Boolean;
function LoadAndVerifySnapshotAgainstJournal(const FilePath: string;
  const LiveJournal: TDbUsnJournalInfo; out Data: TDbSnapshotRawData;
  out ErrorMessage: string): Boolean;
function ExportEngineSnapshot(Engine: TDbVolumeIndexEngine): TDbSnapshotRawData;
procedure ImportEngineSnapshot(Engine: TDbVolumeIndexEngine;
  const Data: TDbSnapshotRawData);
procedure ImportEngineSnapshotConsume(Engine: TDbVolumeIndexEngine;
  var Data: TDbSnapshotRawData);
function CommitEngineToMmapV2(Engine: TDbVolumeIndexEngine;
  const DataDir: string; out ErrorMessage: string): Boolean;

implementation

const
  CMoveFileReplaceExisting = $00000001;
  CMoveFileWriteThrough = $00000008;

function ComputeCrc32C(Seed: UInt32; Data: PByte; Len: NativeUInt): UInt32;
begin
  Result := ComputeMmapCrc32C(Seed, Data, Len);
end;

procedure WriteChunk(S: TStream; var Crc: UInt32; Ptr: Pointer; Len: NativeUInt);
begin
  if Len = 0 then
    Exit;
  Crc := ComputeCrc32C(Crc, PByte(Ptr), Len);
  S.WriteBuffer(Ptr^, Len);
end;

procedure WriteUInt32(S: TStream; var Crc: UInt32; Val: UInt32);
begin
  WriteChunk(S, Crc, @Val, SizeOf(Val));
end;

procedure WriteUInt64(S: TStream; var Crc: UInt32; Val: UInt64);
begin
  WriteChunk(S, Crc, @Val, SizeOf(Val));
end;

procedure WriteInt64(S: TStream; var Crc: UInt32; Val: Int64);
begin
  WriteChunk(S, Crc, @Val, SizeOf(Val));
end;

procedure WriteUtf16Str(S: TStream; var Crc: UInt32; const Str: string);
var
  ByteLen: UInt32;
begin
  ByteLen := UInt32(Length(Str) * 2);
  WriteUInt32(S, Crc, ByteLen);
  if ByteLen > 0 then
    WriteChunk(S, Crc, PWideChar(Str), ByteLen);
end;

function ReadChunkChecked(S: TStream; Ptr: Pointer; Len: NativeUInt): Boolean;
begin
  if Len = 0 then
    Exit(True);
  if S.Position + Int64(Len) > S.Size then
    Exit(False);
  S.ReadBuffer(Ptr^, Len);
  Result := True;
end;

function ReadUInt32(S: TStream; out Val: UInt32): Boolean;
begin
  Val := 0;
  Result := ReadChunkChecked(S, @Val, SizeOf(Val));
end;

function ReadUInt64(S: TStream; out Val: UInt64): Boolean;
begin
  Val := 0;
  Result := ReadChunkChecked(S, @Val, SizeOf(Val));
end;

function ReadInt64(S: TStream; out Val: Int64): Boolean;
begin
  Val := 0;
  Result := ReadChunkChecked(S, @Val, SizeOf(Val));
end;

function ReadUtf16Str(S: TStream; out Str: string): Boolean;
var
  ByteLen: UInt32;
begin
  Str := '';
  if not ReadUInt32(S, ByteLen) then
    Exit(False);
  if ((ByteLen and 1) <> 0) or (ByteLen > 16 * 1024 * 1024) then
    Exit(False);
  if ByteLen = 0 then
    Exit(True);
  SetLength(Str, Integer(ByteLen div 2));
  Result := ReadChunkChecked(S, PWideChar(Str), ByteLen);
end;

function ReadStreamChecked(S: TStream; BodyLimit: Int64; Ptr: Pointer;
  Len: NativeUInt): Boolean;
begin
  if Len = 0 then
    Exit(True);
  if S.Position + Int64(Len) > BodyLimit then
    Exit(False);
  S.ReadBuffer(Ptr^, Len);
  Result := True;
end;

function ReadUInt32Lim(S: TStream; BodyLimit: Int64; out Val: UInt32): Boolean;
begin
  Val := 0;
  Result := ReadStreamChecked(S, BodyLimit, @Val, SizeOf(Val));
end;

function ReadUInt64Lim(S: TStream; BodyLimit: Int64; out Val: UInt64): Boolean;
begin
  Val := 0;
  Result := ReadStreamChecked(S, BodyLimit, @Val, SizeOf(Val));
end;

function ReadInt64Lim(S: TStream; BodyLimit: Int64; out Val: Int64): Boolean;
begin
  Val := 0;
  Result := ReadStreamChecked(S, BodyLimit, @Val, SizeOf(Val));
end;

function ReadUtf16StrLim(S: TStream; BodyLimit: Int64; out Str: string): Boolean;
var
  ByteLen: UInt32;
begin
  Str := '';
  if not ReadUInt32Lim(S, BodyLimit, ByteLen) then
    Exit(False);
  if ((ByteLen and 1) <> 0) or (ByteLen > 16 * 1024 * 1024) then
    Exit(False);
  if ByteLen = 0 then
    Exit(True);
  SetLength(Str, Integer(ByteLen div 2));
  Result := ReadStreamChecked(S, BodyLimit, PWideChar(Str), ByteLen);
end;

function SaveEngineSnapshotAtomic(const FilePath: string;
  const Data: TDbSnapshotRawData; out ErrorMessage: string): Boolean;
var
  TmpPath, DirPath: string;
  FS: TFileStream;
  Crc: UInt32;
  I: Integer;
begin
  ErrorMessage := '';
  DirPath := ExtractFileDir(FilePath);
  if (DirPath <> '') and (not ForceDirectories(DirPath)) then
  begin
    ErrorMessage := 'Failed to create snapshot directory: ' + DirPath;
    Exit(False);
  end;
  TmpPath := FilePath + '.snap.tmp';
  Crc := 0;
  try
    FS := TFileStream.Create(TmpPath, fmCreate or fmShareExclusive);
    try
      WriteChunk(FS, Crc, @DB_SNAPSHOT_MAGIC[0], SizeOf(DB_SNAPSHOT_MAGIC));
      WriteUInt32(FS, Crc, DB_SNAPSHOT_VERSION);
      WriteUtf16Str(FS, Crc, Data.VolumeGuid);
      WriteUtf16Str(FS, Crc, Data.DriveRoot);
      WriteUInt64(FS, Crc, Data.VolumeSerial);
      WriteUInt64(FS, Crc, Data.AppliedJournalId);
      WriteInt64(FS, Crc, Data.AppliedUsn);
      WriteChunk(FS, Crc, @Data.RootFileId, SizeOf(TDbFileId128));

      WriteUInt32(FS, Crc, Data.ObjCount);
      if Data.ObjCount > 0 then
      begin
        WriteChunk(FS, Crc, @Data.ObjFileIdLo[0], NativeUInt(Data.ObjCount) * 8);
        WriteChunk(FS, Crc, @Data.ObjEndOfFile[0], NativeUInt(Data.ObjCount) * 8);
        WriteChunk(FS, Crc, @Data.ObjAllocSize[0], NativeUInt(Data.ObjCount) * 8);
        WriteChunk(FS, Crc, @Data.ObjLastWriteUtc[0], NativeUInt(Data.ObjCount) * 8);
        WriteChunk(FS, Crc, @Data.ObjAttrs[0], NativeUInt(Data.ObjCount) * 4);
        WriteChunk(FS, Crc, @Data.ObjFlags[0], NativeUInt(Data.ObjCount));
        WriteChunk(FS, Crc, @Data.ObjFirstEdge[0], NativeUInt(Data.ObjCount) * 4);
        WriteChunk(FS, Crc, @Data.ObjDirMetaIdx[0], NativeUInt(Data.ObjCount) * 4);
      end;

      WriteUInt32(FS, Crc, UInt32(Length(Data.V3HiObjIdx)));
      if Length(Data.V3HiObjIdx) > 0 then
      begin
        WriteChunk(FS, Crc, @Data.V3HiObjIdx[0], NativeUInt(Length(Data.V3HiObjIdx)) * 4);
        WriteChunk(FS, Crc, @Data.V3HiVals[0], NativeUInt(Length(Data.V3HiVals)) * 8);
      end;

      WriteUInt32(FS, Crc, Data.DirMetaCount);
      if Data.DirMetaCount > 0 then
        WriteChunk(FS, Crc, @Data.DirMetas[0],
          NativeUInt(Data.DirMetaCount) * SizeOf(TDbDirMetaRow));

      WriteUInt32(FS, Crc, Data.EdgeCount);
      if Data.EdgeCount > 0 then
      begin
        WriteChunk(FS, Crc, @Data.EdgeParentObj[0], NativeUInt(Data.EdgeCount) * 4);
        WriteChunk(FS, Crc, @Data.EdgeChildObj[0], NativeUInt(Data.EdgeCount) * 4);
        WriteChunk(FS, Crc, @Data.EdgeNameId[0], NativeUInt(Data.EdgeCount) * 4);
        WriteChunk(FS, Crc, @Data.EdgeNextSibling[0], NativeUInt(Data.EdgeCount) * 4);
        WriteChunk(FS, Crc, @Data.EdgeNextObjEdge[0], NativeUInt(Data.EdgeCount) * 4);
        WriteChunk(FS, Crc, @Data.EdgeState[0], NativeUInt(Data.EdgeCount));
      end;

      WriteUInt32(FS, Crc, Data.NameCount);
      if Length(Data.NameOffsets) > 0 then
        WriteChunk(FS, Crc, @Data.NameOffsets[0], NativeUInt(Data.NameCount + 1) * 4);
      WriteUInt32(FS, Crc, UInt32(Length(Data.NameArena)));
      if Length(Data.NameArena) > 0 then
        WriteChunk(FS, Crc, @Data.NameArena[0], NativeUInt(Length(Data.NameArena)));

      WriteUInt32(FS, Crc, UInt32(Length(Data.SurrogateNameIds)));
      for I := 0 to High(Data.SurrogateNameIds) do
      begin
        WriteUInt32(FS, Crc, Data.SurrogateNameIds[I]);
        WriteUtf16Str(FS, Crc, Data.SurrogateTexts[I]);
      end;

      WriteUInt32(FS, Crc, UInt32(Length(Data.FailedDirs)));
      if Length(Data.FailedDirs) > 0 then
        WriteChunk(FS, Crc, @Data.FailedDirs[0],
          NativeUInt(Length(Data.FailedDirs)) * SizeOf(TDbFileId128));

      // Trailing CRC32C (4 bytes, not included in CRC calculation itself).
      FS.WriteBuffer(Crc, SizeOf(Crc));
      if not FlushFileBuffers(FS.Handle) then
      begin
        ErrorMessage := Format('FlushFileBuffers failed (%u)', [GetLastError]);
        Exit(False);
      end;
    finally
      FS.Free;
    end;
    if not MoveFileExW(PWideChar(TmpPath), PWideChar(FilePath),
      CMoveFileReplaceExisting or CMoveFileWriteThrough) then
    begin
      ErrorMessage := Format('MoveFileExW atomic swap failed (%u)', [GetLastError]);
      Exit(False);
    end;
    Result := True;
  except
    on E: Exception do
    begin
      ErrorMessage := 'Snapshot save error: ' + E.Message;
      System.SysUtils.DeleteFile(TmpPath);
      Result := False;
    end;
  end;
end;

function LoadEngineSnapshot(const FilePath: string;
  out Data: TDbSnapshotRawData; out ErrorMessage: string): Boolean;
const
  CCrcChunkSize = 262144;
var
  FS: TFileStream;
  Buf: TBytes;
  BodyLimit, Remaining: Int64;
  Chunk, Got: Integer;
  StoredCrc, CalcCrc, Ver, N, ArenaLen: UInt32;
  Magic: array[0..7] of AnsiChar;
  I: Integer;
begin
  Data := System.Default(TDbSnapshotRawData);
  ErrorMessage := '';
  if not FileExists(FilePath) then
  begin
    ErrorMessage := 'Snapshot file missing';
    Exit(False);
  end;
  try
    FS := TFileStream.Create(FilePath, fmOpenRead or fmShareDenyWrite);
    try
      if FS.Size < 16 then
      begin
        ErrorMessage := 'Snapshot file truncated';
        Exit(False);
      end;
      BodyLimit := FS.Size - 4;
      Remaining := BodyLimit;
      CalcCrc := 0;
      SetLength(Buf, CCrcChunkSize);
      try
        while Remaining > 0 do
        begin
          if Remaining > CCrcChunkSize then
            Chunk := CCrcChunkSize
          else
            Chunk := Integer(Remaining);
          Got := FS.Read(Buf[0], Chunk);
          if Got <= 0 then
          begin
            ErrorMessage := 'Snapshot file truncated';
            Exit(False);
          end;
          CalcCrc := ComputeCrc32C(CalcCrc, @Buf[0], NativeUInt(Got));
          Dec(Remaining, Got);
        end;
      finally
        Buf := nil;
      end;
      FS.ReadBuffer(StoredCrc, 4);
      if CalcCrc <> StoredCrc then
      begin
        ErrorMessage := Format('Snapshot CRC32C mismatch (expected %.8x got %.8x)',
          [StoredCrc, CalcCrc]);
        Exit(False);
      end;

      // Pass 2: stream directly into Data arrays (no full-file BodyBytes / TMemoryStream copy).
      FS.Position := 0;
      if (not ReadStreamChecked(FS, BodyLimit, @Magic[0], 8)) or
         (not CompareMem(@Magic[0], @DB_SNAPSHOT_MAGIC[0], 8)) then
      begin
        ErrorMessage := 'Invalid snapshot magic';
        Exit(False);
      end;
      if (not ReadUInt32Lim(FS, BodyLimit, Ver)) or (Ver <> DB_SNAPSHOT_VERSION) then
      begin
        ErrorMessage := Format('Unsupported snapshot version %u', [Ver]);
        Exit(False);
      end;
      if (not ReadUtf16StrLim(FS, BodyLimit, Data.VolumeGuid)) or
         (not ReadUtf16StrLim(FS, BodyLimit, Data.DriveRoot)) or
         (not ReadUInt64Lim(FS, BodyLimit, Data.VolumeSerial)) or
         (not ReadUInt64Lim(FS, BodyLimit, Data.AppliedJournalId)) or
         (not ReadInt64Lim(FS, BodyLimit, Data.AppliedUsn)) or
         (not ReadStreamChecked(FS, BodyLimit, @Data.RootFileId, SizeOf(TDbFileId128))) then
      begin
        ErrorMessage := 'Snapshot header truncated';
        Exit(False);
      end;

      if not ReadUInt32Lim(FS, BodyLimit, Data.ObjCount) then
        Exit(False);
      if Data.ObjCount > 0 then
      begin
        SetLength(Data.ObjFileIdLo, Data.ObjCount);
        SetLength(Data.ObjEndOfFile, Data.ObjCount);
        SetLength(Data.ObjAllocSize, Data.ObjCount);
        SetLength(Data.ObjLastWriteUtc, Data.ObjCount);
        SetLength(Data.ObjAttrs, Data.ObjCount);
        SetLength(Data.ObjFlags, Data.ObjCount);
        SetLength(Data.ObjFirstEdge, Data.ObjCount);
        SetLength(Data.ObjDirMetaIdx, Data.ObjCount);
        if (not ReadStreamChecked(FS, BodyLimit, @Data.ObjFileIdLo[0], NativeUInt(Data.ObjCount) * 8)) or
           (not ReadStreamChecked(FS, BodyLimit, @Data.ObjEndOfFile[0], NativeUInt(Data.ObjCount) * 8)) or
           (not ReadStreamChecked(FS, BodyLimit, @Data.ObjAllocSize[0], NativeUInt(Data.ObjCount) * 8)) or
           (not ReadStreamChecked(FS, BodyLimit, @Data.ObjLastWriteUtc[0], NativeUInt(Data.ObjCount) * 8)) or
           (not ReadStreamChecked(FS, BodyLimit, @Data.ObjAttrs[0], NativeUInt(Data.ObjCount) * 4)) or
           (not ReadStreamChecked(FS, BodyLimit, @Data.ObjFlags[0], NativeUInt(Data.ObjCount))) or
           (not ReadStreamChecked(FS, BodyLimit, @Data.ObjFirstEdge[0], NativeUInt(Data.ObjCount) * 4)) or
           (not ReadStreamChecked(FS, BodyLimit, @Data.ObjDirMetaIdx[0], NativeUInt(Data.ObjCount) * 4)) then
        begin
          ErrorMessage := 'Snapshot object table truncated';
          Exit(False);
        end;
      end;

      if not ReadUInt32Lim(FS, BodyLimit, N) then
        Exit(False);
      if N > 0 then
      begin
        SetLength(Data.V3HiObjIdx, N);
        SetLength(Data.V3HiVals, N);
        if (not ReadStreamChecked(FS, BodyLimit, @Data.V3HiObjIdx[0], NativeUInt(N) * 4)) or
           (not ReadStreamChecked(FS, BodyLimit, @Data.V3HiVals[0], NativeUInt(N) * 8)) then
          Exit(False);
      end;

      if not ReadUInt32Lim(FS, BodyLimit, Data.DirMetaCount) then
        Exit(False);
      if Data.DirMetaCount > 0 then
      begin
        SetLength(Data.DirMetas, Data.DirMetaCount);
        if not ReadStreamChecked(FS, BodyLimit, @Data.DirMetas[0],
          NativeUInt(Data.DirMetaCount) * SizeOf(TDbDirMetaRow)) then
          Exit(False);
      end;

      if not ReadUInt32Lim(FS, BodyLimit, Data.EdgeCount) then
        Exit(False);
      if Data.EdgeCount > 0 then
      begin
        SetLength(Data.EdgeParentObj, Data.EdgeCount);
        SetLength(Data.EdgeChildObj, Data.EdgeCount);
        SetLength(Data.EdgeNameId, Data.EdgeCount);
        SetLength(Data.EdgeNextSibling, Data.EdgeCount);
        SetLength(Data.EdgeNextObjEdge, Data.EdgeCount);
        SetLength(Data.EdgeState, Data.EdgeCount);
        if (not ReadStreamChecked(FS, BodyLimit, @Data.EdgeParentObj[0], NativeUInt(Data.EdgeCount) * 4)) or
           (not ReadStreamChecked(FS, BodyLimit, @Data.EdgeChildObj[0], NativeUInt(Data.EdgeCount) * 4)) or
           (not ReadStreamChecked(FS, BodyLimit, @Data.EdgeNameId[0], NativeUInt(Data.EdgeCount) * 4)) or
           (not ReadStreamChecked(FS, BodyLimit, @Data.EdgeNextSibling[0], NativeUInt(Data.EdgeCount) * 4)) or
           (not ReadStreamChecked(FS, BodyLimit, @Data.EdgeNextObjEdge[0], NativeUInt(Data.EdgeCount) * 4)) or
           (not ReadStreamChecked(FS, BodyLimit, @Data.EdgeState[0], NativeUInt(Data.EdgeCount))) then
        begin
          ErrorMessage := 'Snapshot edge table truncated';
          Exit(False);
        end;
      end;

      if not ReadUInt32Lim(FS, BodyLimit, Data.NameCount) then
        Exit(False);
      SetLength(Data.NameOffsets, Data.NameCount + 1);
      if not ReadStreamChecked(FS, BodyLimit, @Data.NameOffsets[0], NativeUInt(Data.NameCount + 1) * 4) then
        Exit(False);
      if not ReadUInt32Lim(FS, BodyLimit, ArenaLen) then
        Exit(False);
      if ArenaLen > 0 then
      begin
        SetLength(Data.NameArena, ArenaLen);
        if not ReadStreamChecked(FS, BodyLimit, @Data.NameArena[0], NativeUInt(ArenaLen)) then
          Exit(False);
      end;

      if not ReadUInt32Lim(FS, BodyLimit, N) then
        Exit(False);
      SetLength(Data.SurrogateNameIds, N);
      SetLength(Data.SurrogateTexts, N);
      for I := 0 to Integer(N) - 1 do
      begin
        if (not ReadUInt32Lim(FS, BodyLimit, Data.SurrogateNameIds[I])) or
           (not ReadUtf16StrLim(FS, BodyLimit, Data.SurrogateTexts[I])) then
          Exit(False);
      end;

      if not ReadUInt32Lim(FS, BodyLimit, N) then
        Exit(False);
      if N > 0 then
      begin
        SetLength(Data.FailedDirs, N);
        if not ReadStreamChecked(FS, BodyLimit, @Data.FailedDirs[0],
          NativeUInt(N) * SizeOf(TDbFileId128)) then
          Exit(False);
      end;

      if FS.Position <> BodyLimit then
      begin
        ErrorMessage := 'Snapshot has unexpected trailing bytes';
        Exit(False);
      end;
      Result := True;
    finally
      FS.Free;
    end;
  except
    on E: Exception do
    begin
      ErrorMessage := 'Snapshot load error: ' + E.Message;
      Result := False;
    end;
  end;
end;

function LoadAndVerifySnapshotAgainstJournal(const FilePath: string;
  const LiveJournal: TDbUsnJournalInfo; out Data: TDbSnapshotRawData;
  out ErrorMessage: string): Boolean;
begin
  if not LoadEngineSnapshot(FilePath, Data, ErrorMessage) then
    Exit(False);
  if (LiveJournal.VolumeGuid <> '') and
     (not SameText(Data.VolumeGuid, LiveJournal.VolumeGuid)) then
  begin
    ErrorMessage := 'Snapshot VolumeGuid mismatch';
    Exit(False);
  end;
  if not CheckUsnContinuity(LiveJournal, Data.AppliedJournalId, Data.AppliedUsn,
    ErrorMessage) then
    Exit(False);
  Result := True;
end;

type
  TEngineSnapAccess = class(TDbVolumeIndexEngine);

function ExportEngineSnapshot(Engine: TDbVolumeIndexEngine): TDbSnapshotRawData;
var
  A: TEngineSnapAccess;
  PairV3: TPair<UInt32, UInt64>;
  PairS: TPair<UInt32, string>;
  PairF: TPair<TDbFileId128, Byte>;
  I: Integer;
begin
  A := TEngineSnapAccess(Engine);
  Result := System.Default(TDbSnapshotRawData);
  A.LockShared;
  try
    Result.VolumeGuid := A.FVolumeGuid;
    Result.DriveRoot := A.FDriveRoot;
    Result.VolumeSerial := A.FVolumeSerial;
    Result.AppliedJournalId := A.FAppliedJournalId;
    Result.AppliedUsn := A.FAppliedUsn;
    Result.RootFileId := A.FRootFileId;
    Result.ObjCount := A.FObjCount;
    Result.ObjFileIdLo := Copy(A.FObjFileIdLo, 0, A.FObjCount);
    Result.ObjEndOfFile := Copy(A.FObjEndOfFile, 0, A.FObjCount);
    Result.ObjAllocSize := Copy(A.FObjAllocSize, 0, A.FObjCount);
    Result.ObjLastWriteUtc := Copy(A.FObjLastWriteUtc, 0, A.FObjCount);
    Result.ObjAttrs := Copy(A.FObjAttrs, 0, A.FObjCount);
    Result.ObjFlags := Copy(A.FObjFlags, 0, A.FObjCount);
    Result.ObjFirstEdge := Copy(A.FObjFirstEdge, 0, A.FObjCount);
    Result.ObjDirMetaIdx := Copy(A.FObjDirMetaIdx, 0, A.FObjCount);
    SetLength(Result.V3HiObjIdx, A.FV3HiMap.Count);
    SetLength(Result.V3HiVals, A.FV3HiMap.Count);
    I := 0;
    for PairV3 in A.FV3HiMap do
    begin
      Result.V3HiObjIdx[I] := PairV3.Key;
      Result.V3HiVals[I] := PairV3.Value;
      Inc(I);
    end;
    Result.DirMetaCount := A.FDirMetaCount;
    Result.DirMetas := Copy(A.FDirMetas, 0, A.FDirMetaCount);
    Result.EdgeCount := A.FEdgeCount;
    Result.EdgeParentObj := Copy(A.FEdgeParentObj, 0, A.FEdgeCount);
    Result.EdgeChildObj := Copy(A.FEdgeChildObj, 0, A.FEdgeCount);
    Result.EdgeNameId := Copy(A.FEdgeNameId, 0, A.FEdgeCount);
    Result.EdgeNextSibling := Copy(A.FEdgeNextSibling, 0, A.FEdgeCount);
    Result.EdgeNextObjEdge := Copy(A.FEdgeNextObjEdge, 0, A.FEdgeCount);
    Result.EdgeState := Copy(A.FEdgeState, 0, A.FEdgeCount);
    Result.NameCount := A.FNameCount;
    Result.NameOffsets := Copy(A.FNameOffsets, 0, A.FNameCount + 1);
    Result.NameArena := Copy(A.FNameArena, 0, A.FNameArenaLen);
    SetLength(Result.SurrogateNameIds, A.FSurrogateNames.Count);
    SetLength(Result.SurrogateTexts, A.FSurrogateNames.Count);
    I := 0;
    for PairS in A.FSurrogateNames do
    begin
      Result.SurrogateNameIds[I] := PairS.Key;
      Result.SurrogateTexts[I] := PairS.Value;
      Inc(I);
    end;
    SetLength(Result.FailedDirs, A.FFailedDirs.Count);
    I := 0;
    for PairF in A.FFailedDirs do
    begin
      Result.FailedDirs[I] := PairF.Key;
      Inc(I);
    end;
  finally
    A.UnlockShared;
  end;
end;

function SaveEngineSnapshotDirect(Engine: TDbVolumeIndexEngine;
  const FilePath: string; out ErrorMessage: string): Boolean;
var
  A: TEngineSnapAccess;
  TmpPath, DirPath: string;
  BFS: TBufferedFileStream;
  Crc: UInt32;
  PairV3: TPair<UInt32, UInt64>;
  PairS: TPair<UInt32, string>;
  PairF: TPair<TDbFileId128, Byte>;
begin
  ErrorMessage := '';
  DirPath := ExtractFileDir(FilePath);
  if (DirPath <> '') and (not ForceDirectories(DirPath)) then
  begin
    ErrorMessage := 'Failed to create snapshot directory: ' + DirPath;
    Exit(False);
  end;
  A := TEngineSnapAccess(Engine);
  TmpPath := FilePath + '.snap.tmp';
  Crc := 0;
  try
    BFS := TBufferedFileStream.Create(TmpPath, fmCreate or fmShareExclusive, 262144);
    try
      A.LockShared;
      try
        WriteChunk(BFS, Crc, @DB_SNAPSHOT_MAGIC[0], SizeOf(DB_SNAPSHOT_MAGIC));
        WriteUInt32(BFS, Crc, DB_SNAPSHOT_VERSION);
        WriteUtf16Str(BFS, Crc, A.FVolumeGuid);
        WriteUtf16Str(BFS, Crc, A.FDriveRoot);
        WriteUInt64(BFS, Crc, A.FVolumeSerial);
        WriteUInt64(BFS, Crc, A.FAppliedJournalId);
        WriteInt64(BFS, Crc, A.FAppliedUsn);
        WriteChunk(BFS, Crc, @A.FRootFileId, SizeOf(TDbFileId128));

        WriteUInt32(BFS, Crc, A.FObjCount);
        if A.FObjCount > 0 then
        begin
          WriteChunk(BFS, Crc, @A.FObjFileIdLo[0], NativeUInt(A.FObjCount) * 8);
          WriteChunk(BFS, Crc, @A.FObjEndOfFile[0], NativeUInt(A.FObjCount) * 8);
          WriteChunk(BFS, Crc, @A.FObjAllocSize[0], NativeUInt(A.FObjCount) * 8);
          WriteChunk(BFS, Crc, @A.FObjLastWriteUtc[0], NativeUInt(A.FObjCount) * 8);
          WriteChunk(BFS, Crc, @A.FObjAttrs[0], NativeUInt(A.FObjCount) * 4);
          WriteChunk(BFS, Crc, @A.FObjFlags[0], NativeUInt(A.FObjCount));
          WriteChunk(BFS, Crc, @A.FObjFirstEdge[0], NativeUInt(A.FObjCount) * 4);
          WriteChunk(BFS, Crc, @A.FObjDirMetaIdx[0], NativeUInt(A.FObjCount) * 4);
        end;

        WriteUInt32(BFS, Crc, UInt32(A.FV3HiMap.Count));
        for PairV3 in A.FV3HiMap do
          WriteUInt32(BFS, Crc, PairV3.Key);
        for PairV3 in A.FV3HiMap do
          WriteUInt64(BFS, Crc, PairV3.Value);

        WriteUInt32(BFS, Crc, A.FDirMetaCount);
        if A.FDirMetaCount > 0 then
          WriteChunk(BFS, Crc, @A.FDirMetas[0],
            NativeUInt(A.FDirMetaCount) * SizeOf(TDbDirMetaRow));

        WriteUInt32(BFS, Crc, A.FEdgeCount);
        if A.FEdgeCount > 0 then
        begin
          WriteChunk(BFS, Crc, @A.FEdgeParentObj[0], NativeUInt(A.FEdgeCount) * 4);
          WriteChunk(BFS, Crc, @A.FEdgeChildObj[0], NativeUInt(A.FEdgeCount) * 4);
          WriteChunk(BFS, Crc, @A.FEdgeNameId[0], NativeUInt(A.FEdgeCount) * 4);
          WriteChunk(BFS, Crc, @A.FEdgeNextSibling[0], NativeUInt(A.FEdgeCount) * 4);
          WriteChunk(BFS, Crc, @A.FEdgeNextObjEdge[0], NativeUInt(A.FEdgeCount) * 4);
          WriteChunk(BFS, Crc, @A.FEdgeState[0], NativeUInt(A.FEdgeCount));
        end;

        WriteUInt32(BFS, Crc, A.FNameCount);
        if Length(A.FNameOffsets) > 0 then
          WriteChunk(BFS, Crc, @A.FNameOffsets[0], NativeUInt(A.FNameCount + 1) * 4);
        WriteUInt32(BFS, Crc, A.FNameArenaLen);
        if A.FNameArenaLen > 0 then
          WriteChunk(BFS, Crc, @A.FNameArena[0], NativeUInt(A.FNameArenaLen));

        WriteUInt32(BFS, Crc, UInt32(A.FSurrogateNames.Count));
        for PairS in A.FSurrogateNames do
        begin
          WriteUInt32(BFS, Crc, PairS.Key);
          WriteUtf16Str(BFS, Crc, PairS.Value);
        end;

        WriteUInt32(BFS, Crc, UInt32(A.FFailedDirs.Count));
        for PairF in A.FFailedDirs do
          WriteChunk(BFS, Crc, @PairF.Key, SizeOf(TDbFileId128));
      finally
        A.UnlockShared;
      end;

      BFS.WriteBuffer(Crc, SizeOf(Crc));
      BFS.FlushBuffer;
      if not FlushFileBuffers(BFS.Handle) then
      begin
        ErrorMessage := Format('FlushFileBuffers failed (%u)', [GetLastError]);
        Exit(False);
      end;
    finally
      BFS.Free;
    end;
    if not MoveFileExW(PWideChar(TmpPath), PWideChar(FilePath),
      CMoveFileReplaceExisting or CMoveFileWriteThrough) then
    begin
      ErrorMessage := Format('MoveFileExW atomic swap failed (%u)', [GetLastError]);
      Exit(False);
    end;
    Result := True;
  except
    on E: Exception do
    begin
      ErrorMessage := 'Snapshot save error: ' + E.Message;
      System.SysUtils.DeleteFile(TmpPath);
      Result := False;
    end;
  end;
end;

procedure ImportEngineSnapshotInternal(Engine: TDbVolumeIndexEngine;
  var Data: TDbSnapshotRawData; MoveArrays: Boolean);
var
  A: TEngineSnapAccess;
  I, SlotLen, Mask, Slot, K: UInt32;
  J: Integer;
  StartOff, NextOff: UInt32;
  H: UInt64;
  Id: TDbFileId128;
  RawName: string;
  HasUtf8Mb: Boolean;
begin
  A := TEngineSnapAccess(Engine);
  A.LockExclusive;
  try
    A.FVolumeGuid := Data.VolumeGuid;
    A.FDriveRoot := Data.DriveRoot;
    A.FVolumeSerial := Data.VolumeSerial;
    A.FAppliedJournalId := Data.AppliedJournalId;
    A.FAppliedUsn := Data.AppliedUsn;
    A.FRootFileId := Data.RootFileId;
    // Reset any prior mapped mode when importing v1 heap snapshot
    A.FMappedMode := False;
    A.FBaseView := nil;
    FreeAndNil(A.FFrozenDelta);
    FreeAndNil(A.FDelta);
    A.FActiveGeneration := 0;
    // ALWAYS issue a brand new ChangeLogEpochGuid on snapshot import/restart!
    A.FEpochGuid := EngineNewGuidCompact;
    A.FHeadSeq := 0;
    Inc(A.FGeneration);

    A.FObjCount := Data.ObjCount;
    if MoveArrays and (UInt32(Length(Data.ObjFileIdLo)) = A.FObjCount) and
       (UInt32(Length(Data.ObjEndOfFile)) = A.FObjCount) and
       (UInt32(Length(Data.ObjAllocSize)) = A.FObjCount) and
       (UInt32(Length(Data.ObjLastWriteUtc)) = A.FObjCount) and
       (UInt32(Length(Data.ObjAttrs)) = A.FObjCount) and
       (UInt32(Length(Data.ObjFlags)) = A.FObjCount) and
       (UInt32(Length(Data.ObjFirstEdge)) = A.FObjCount) and
       (UInt32(Length(Data.ObjDirMetaIdx)) = A.FObjCount) then
    begin
      A.FObjFileIdLo := Data.ObjFileIdLo; Data.ObjFileIdLo := nil;
      A.FObjEndOfFile := Data.ObjEndOfFile; Data.ObjEndOfFile := nil;
      A.FObjAllocSize := Data.ObjAllocSize; Data.ObjAllocSize := nil;
      A.FObjLastWriteUtc := Data.ObjLastWriteUtc; Data.ObjLastWriteUtc := nil;
      A.FObjAttrs := Data.ObjAttrs; Data.ObjAttrs := nil;
      A.FObjFlags := Data.ObjFlags; Data.ObjFlags := nil;
      A.FObjFirstEdge := Data.ObjFirstEdge; Data.ObjFirstEdge := nil;
      A.FObjDirMetaIdx := Data.ObjDirMetaIdx; Data.ObjDirMetaIdx := nil;
    end
    else
    begin
      A.FObjFileIdLo := Copy(Data.ObjFileIdLo, 0, A.FObjCount);
      A.FObjEndOfFile := Copy(Data.ObjEndOfFile, 0, A.FObjCount);
      A.FObjAllocSize := Copy(Data.ObjAllocSize, 0, A.FObjCount);
      A.FObjLastWriteUtc := Copy(Data.ObjLastWriteUtc, 0, A.FObjCount);
      A.FObjAttrs := Copy(Data.ObjAttrs, 0, A.FObjCount);
      A.FObjFlags := Copy(Data.ObjFlags, 0, A.FObjCount);
      A.FObjFirstEdge := Copy(Data.ObjFirstEdge, 0, A.FObjCount);
      A.FObjDirMetaIdx := Copy(Data.ObjDirMetaIdx, 0, A.FObjCount);
    end;

    A.FV3HiMap.Clear;
    for J := 0 to High(Data.V3HiObjIdx) do
      A.FV3HiMap.AddOrSetValue(Data.V3HiObjIdx[J], Data.V3HiVals[J]);

    A.FDirMetaCount := Data.DirMetaCount;
    if MoveArrays and (UInt32(Length(Data.DirMetas)) = A.FDirMetaCount) then
    begin
      A.FDirMetas := Data.DirMetas; Data.DirMetas := nil;
    end
    else
      A.FDirMetas := Copy(Data.DirMetas, 0, A.FDirMetaCount);

    A.FEdgeCount := Data.EdgeCount;
    if MoveArrays and (UInt32(Length(Data.EdgeParentObj)) = A.FEdgeCount) and
       (UInt32(Length(Data.EdgeChildObj)) = A.FEdgeCount) and
       (UInt32(Length(Data.EdgeNameId)) = A.FEdgeCount) and
       (UInt32(Length(Data.EdgeNextSibling)) = A.FEdgeCount) and
       (UInt32(Length(Data.EdgeNextObjEdge)) = A.FEdgeCount) and
       (UInt32(Length(Data.EdgeState)) = A.FEdgeCount) then
    begin
      A.FEdgeParentObj := Data.EdgeParentObj; Data.EdgeParentObj := nil;
      A.FEdgeChildObj := Data.EdgeChildObj; Data.EdgeChildObj := nil;
      A.FEdgeNameId := Data.EdgeNameId; Data.EdgeNameId := nil;
      A.FEdgeNextSibling := Data.EdgeNextSibling; Data.EdgeNextSibling := nil;
      A.FEdgeNextObjEdge := Data.EdgeNextObjEdge; Data.EdgeNextObjEdge := nil;
      A.FEdgeState := Data.EdgeState; Data.EdgeState := nil;
    end
    else
    begin
      A.FEdgeParentObj := Copy(Data.EdgeParentObj, 0, A.FEdgeCount);
      A.FEdgeChildObj := Copy(Data.EdgeChildObj, 0, A.FEdgeCount);
      A.FEdgeNameId := Copy(Data.EdgeNameId, 0, A.FEdgeCount);
      A.FEdgeNextSibling := Copy(Data.EdgeNextSibling, 0, A.FEdgeCount);
      A.FEdgeNextObjEdge := Copy(Data.EdgeNextObjEdge, 0, A.FEdgeCount);
      A.FEdgeState := Copy(Data.EdgeState, 0, A.FEdgeCount);
    end;

    A.FNameCount := Data.NameCount;
    if MoveArrays and (Length(Data.NameOffsets) = Integer(A.FNameCount + 1)) then
    begin
      A.FNameOffsets := Data.NameOffsets; Data.NameOffsets := nil;
      A.FNameArena := Data.NameArena; Data.NameArena := nil;
    end
    else
    begin
      A.FNameOffsets := Copy(Data.NameOffsets, 0, A.FNameCount + 1);
      A.FNameArena := Copy(Data.NameArena, 0, Length(Data.NameArena));
    end;
    A.FNameArenaLen := UInt32(Length(A.FNameArena));

    A.FSurrogateNames.Clear;
    for J := 0 to High(Data.SurrogateNameIds) do
      A.FSurrogateNames.AddOrSetValue(Data.SurrogateNameIds[J], Data.SurrogateTexts[J]);

    A.FFailedDirs.Clear;
    for J := 0 to High(Data.FailedDirs) do
      A.FFailedDirs.AddOrSetValue(Data.FailedDirs[J], 1);

    if MoveArrays then
      Data := System.Default(TDbSnapshotRawData);

    // Rebuild open-addressing FileId hash table.
    SlotLen := 1024;
    while UInt64(SlotLen) * 3 < UInt64(A.FObjCount + 1) * 4 do
      SlotLen := SlotLen shl 1;
    SetLength(A.FIdSlots, SlotLen);
    FillChar(A.FIdSlots[0], SlotLen * 4, 0);
    A.FIdSlotCount := 0;
    Mask := SlotLen - 1;
    for I := 0 to A.FObjCount - 1 do
    begin
      Id := A.GetObjFileIdLocked(I);
      Slot := UInt32(A.HashFileId(Id)) and Mask;
      while A.FIdSlots[Slot] <> 0 do
        Slot := (Slot + 1) and Mask;
      A.FIdSlots[Slot] := I + 1;
      Inc(A.FIdSlotCount);
    end;

    // Rebuild name hash table & CJK-only pinyin pool.
    SlotLen := 1024;
    while UInt64(SlotLen) * 3 < UInt64(A.FNameCount + 1) * 4 do
      SlotLen := SlotLen shl 1;
    SetLength(A.FNameSlots, SlotLen);
    FillChar(A.FNameSlots[0], SlotLen * 4, 0);
    A.FNameSlotMask := SlotLen - 1;
    A.FPinyinPool.Clear;
    if A.FNameCount > 0 then
    for I := 0 to A.FNameCount - 1 do
    begin
      StartOff := A.FNameOffsets[I];
      NextOff := A.FNameOffsets[I + 1];
      if (NextOff = StartOff) and (A.FSurrogateNames.Count > 0) and
         A.FSurrogateNames.TryGetValue(I, RawName) then
        H := A.HashBytes(PByte(PWideChar(RawName)), Length(RawName) * 2) xor UInt64($55AA)
      else if NextOff > StartOff then
      begin
        H := A.HashBytes(@A.FNameArena[StartOff], Integer(NextOff - StartOff));
        // CJK Hanzi UTF-8 sequences are 3-byte starting with $E4..$E9 (>= $E0).
        HasUtf8Mb := False;
        for K := StartOff to NextOff - 1 do
          if A.FNameArena[K] >= $E0 then
          begin
            HasUtf8Mb := True;
            Break;
          end;
        if HasUtf8Mb then
        begin
          RawName := A.GetNameLocked(I);
          A.FPinyinPool.AddName(I, RawName);
        end;
      end
      else
        H := UInt64($CBF29CE484222325);
      Slot := UInt32(H) and A.FNameSlotMask;
      while A.FNameSlots[Slot] <> 0 do
        Slot := (Slot + 1) and A.FNameSlotMask;
      A.FNameSlots[Slot] := I + 1;
    end;
    A.FPinyinPool.TrimExcess;
    if A.FFailedDirs.Count > 0 then
      A.FVolumeState := vsDegradedPartial
    else
      A.FVolumeState := vsReplayingUsn;
  finally
    A.UnlockExclusive;
  end;
end;

procedure ImportEngineSnapshot(Engine: TDbVolumeIndexEngine;
  const Data: TDbSnapshotRawData);
var
  LocalData: TDbSnapshotRawData;
begin
  LocalData := Data;
  ImportEngineSnapshotInternal(Engine, LocalData, False);
end;

procedure ImportEngineSnapshotConsume(Engine: TDbVolumeIndexEngine;
  var Data: TDbSnapshotRawData);
begin
  ImportEngineSnapshotInternal(Engine, Data, True);
end;

{ ============================================================================
  v2 28-Section 4096B-Aligned Streaming Writer + Two-Layer Delta Compaction
  ============================================================================ }

procedure WriteZeroPadTo4096(S: TStream; WrittenBytes: UInt64);
var
  Pad: UInt64;
  Zeros: array[0..4095] of Byte;
begin
  Pad := AlignUp4096(WrittenBytes) - WrittenBytes;
  if Pad > 0 then
  begin
    FillChar(Zeros[0], Pad, 0);
    S.WriteBuffer(Zeros[0], NativeInt(Pad));
  end;
end;

procedure WriteZeroRegion(S: TStream; TotalBytes: UInt64);
var
  Zeros: array[0..65535] of Byte;
  Rem, Chunk: UInt64;
begin
  if TotalBytes = 0 then
    Exit;
  FillChar(Zeros[0], SizeOf(Zeros), 0);
  Rem := TotalBytes;
  while Rem > 0 do
  begin
    if Rem > SizeOf(Zeros) then
      Chunk := SizeOf(Zeros)
    else
      Chunk := Rem;
    S.WriteBuffer(Zeros[0], NativeInt(Chunk));
    Dec(Rem, Chunk);
  end;
end;

procedure InitHeaderV2Layout(var Hdr: TDbMmapHeaderV2;
  const VolGuid, DriveRoot: string; VolSerial, AppliedJournalId: UInt64;
  AppliedUsn: Int64; const RootFileId: TDbFileId128; Generation: UInt64;
  ObjCnt, DirMetaCnt, EdgeCnt, NameCnt, NameArenaLen, IdSlotCap, NameSlotCap,
  V3HiCnt, PyEntCnt, PyTokCnt, PyReadCnt, PyInitCnt, FailedDirCnt,
  SurrCnt, SurrBlobBytes, DeadEdgeCnt: UInt32);
const
  CElemSizes: array[0..DB_MMAP_SECTION_COUNT - 1] of UInt32 = (
    4, 1, 1, 4, 12, 8, 2, 1, 8, 4, 1, 4, 4, 4, 8, 12,
    4, 4, 4, 4, 4, 1, 4, 4, 16, 8, 8, 8
  );
var
  Counts: array[0..DB_MMAP_SECTION_COUNT - 1] of UInt32;
  GuidB, RootB: TBytes;
  CurOff, ByteLen: UInt64;
  I: Integer;
begin
  FillChar(Hdr, SizeOf(Hdr), 0);
  Move(DB_MMAP_MAGIC[0], Hdr.Magic[0], 8);
  Hdr.FormatVersion := DB_MMAP_VERSION;
  Hdr.HeaderSize := SizeOf(TDbMmapHeaderV2);
  Hdr.HashAlgoVersion := DB_MMAP_HASH_ALGO_V1;
  Hdr.Flags := 0;
  Hdr.Generation := Generation;
  Hdr.VolumeSerial := VolSerial;
  Hdr.AppliedJournalId := AppliedJournalId;
  Hdr.AppliedUsn := AppliedUsn;
  Hdr.RootFileId := RootFileId;
  Hdr.ObjCount := ObjCnt;
  Hdr.DirMetaCount := DirMetaCnt;
  Hdr.EdgeCount := EdgeCnt;
  Hdr.NameCount := NameCnt;
  Hdr.NameArenaLen := NameArenaLen;
  Hdr.IdSlotCap := IdSlotCap;
  Hdr.NameSlotCap := NameSlotCap;
  Hdr.V3HiCount := V3HiCnt;
  Hdr.PinyinEntryCount := PyEntCnt;
  Hdr.PinyinTokenCount := PyTokCnt;
  Hdr.PinyinReadingCount := PyReadCnt;
  Hdr.PinyinInitCount := PyInitCnt;
  Hdr.FailedDirCount := FailedDirCnt;
  Hdr.SurrogateCount := SurrCnt;
  Hdr.DeadEdgeCount := DeadEdgeCnt;
  Hdr.SectionCount := DB_MMAP_SECTION_COUNT;

  GuidB := TEncoding.UTF8.GetBytes(VolGuid);
  if Length(GuidB) > Length(Hdr.VolumeGuidUtf8) then
    SetLength(GuidB, Length(Hdr.VolumeGuidUtf8));
  Hdr.VolumeGuidLen := Word(Length(GuidB));
  if Length(GuidB) > 0 then
    Move(GuidB[0], Hdr.VolumeGuidUtf8[0], Length(GuidB));

  RootB := TEncoding.UTF8.GetBytes(DriveRoot);
  if Length(RootB) > Length(Hdr.DriveRootUtf8) then
    SetLength(RootB, Length(Hdr.DriveRootUtf8));
  Hdr.DriveRootLen := Word(Length(RootB));
  if Length(RootB) > 0 then
    Move(RootB[0], Hdr.DriveRootUtf8[0], Length(RootB));

  if NameCnt > 0 then Counts[DB_SEC_NAME_OFFSETS] := NameCnt + 1 else Counts[DB_SEC_NAME_OFFSETS] := 0;
  Counts[DB_SEC_NAME_ARENA] := NameArenaLen;
  Counts[DB_SEC_SURROGATE_BLOB] := SurrBlobBytes;
  Counts[DB_SEC_PINYIN_NAME_IDS] := PyEntCnt;
  Counts[DB_SEC_PINYIN_ENTRIES] := PyEntCnt;
  Counts[DB_SEC_PINYIN_TOKENS] := PyTokCnt;
  Counts[DB_SEC_PINYIN_READINGS] := PyReadCnt;
  Counts[DB_SEC_PINYIN_INITIALS] := PyInitCnt;
  Counts[DB_SEC_OBJ_FILEID_LO] := ObjCnt;
  Counts[DB_SEC_OBJ_ATTRS] := ObjCnt;
  Counts[DB_SEC_OBJ_FLAGS] := ObjCnt;
  Counts[DB_SEC_OBJ_FIRST_EDGE] := ObjCnt;
  Counts[DB_SEC_OBJ_DIRMETA_IDX] := ObjCnt;
  Counts[DB_SEC_V3HI_OBJ_IDX] := V3HiCnt;
  Counts[DB_SEC_V3HI_VALS] := V3HiCnt;
  Counts[DB_SEC_DIR_METAS] := DirMetaCnt;
  Counts[DB_SEC_EDGE_PARENT_OBJ] := EdgeCnt;
  Counts[DB_SEC_EDGE_CHILD_OBJ] := EdgeCnt;
  Counts[DB_SEC_EDGE_NAME_ID] := EdgeCnt;
  Counts[DB_SEC_EDGE_NEXT_SIBLING] := EdgeCnt;
  Counts[DB_SEC_EDGE_NEXT_OBJ_EDGE] := EdgeCnt;
  Counts[DB_SEC_EDGE_STATE] := EdgeCnt;
  Counts[DB_SEC_ID_SLOTS] := IdSlotCap;
  Counts[DB_SEC_NAME_SLOTS] := NameSlotCap;
  Counts[DB_SEC_FAILED_DIRS] := FailedDirCnt;
  Counts[DB_SEC_OBJ_END_OF_FILE] := ObjCnt;
  Counts[DB_SEC_OBJ_ALLOC_SIZE] := ObjCnt;
  Counts[DB_SEC_OBJ_LAST_WRITE_UTC] := ObjCnt;

  CurOff := DB_MMAP_PAGE_ALIGN;
  for I := 0 to DB_MMAP_SECTION_COUNT - 1 do
  begin
    ByteLen := UInt64(Counts[I]) * UInt64(CElemSizes[I]);
    Hdr.Sections[I].SectionId := UInt32(I);
    Hdr.Sections[I].ElemSize := CElemSizes[I];
    Hdr.Sections[I].ElemCount := Counts[I];
    if I >= DB_SEC_OBJ_END_OF_FILE then
      Hdr.Sections[I].Flags := DB_SEC_FLAG_COLD
    else
      Hdr.Sections[I].Flags := 0;
    Hdr.Sections[I].FileOffset := CurOff;
    Hdr.Sections[I].ByteLength := ByteLen;
    Hdr.Sections[I].SectionCrc32C := 0;
    Hdr.Sections[I].Reserved := 0;
    CurOff := AlignUp4096(CurOff + ByteLen);
  end;
  Hdr.HeaderCrc32C := ComputeMmapCrc32C(0, @Hdr, SizeOf(TDbMmapHeaderV2) - SizeOf(UInt32));
end;

function BuildSurrogateBlob(const Ids: TArray<UInt32>; const Texts: TArray<string>): TBytes;
var
  TotalBytes, PosOff, I, CharLen: Integer;
begin
  TotalBytes := 0;
  for I := 0 to High(Ids) do
    Inc(TotalBytes, 8 + Length(Texts[I]) * 2);
  SetLength(Result, TotalBytes);
  PosOff := 0;
  for I := 0 to High(Ids) do
  begin
    PUInt32(@Result[PosOff])^ := Ids[I];
    Inc(PosOff, 4);
    CharLen := Length(Texts[I]);
    PUInt32(@Result[PosOff])^ := UInt32(CharLen);
    Inc(PosOff, 4);
    if CharLen > 0 then
    begin
      Move(PWideChar(Texts[I])^, Result[PosOff], CharLen * 2);
      Inc(PosOff, CharLen * 2);
    end;
  end;
end;

procedure SortU32Pair(var Keys: TArray<UInt32>; var Vals: TArray<UInt64>);
type
  TPairRec = record
    K: UInt32;
    V: UInt64;
  end;
var
  Pairs: TArray<TPairRec>;
  I, N: Integer;
begin
  N := Length(Keys);
  if N <= 1 then
    Exit;
  SetLength(Pairs, N);
  for I := 0 to N - 1 do
  begin
    Pairs[I].K := Keys[I];
    Pairs[I].V := Vals[I];
  end;
  TArray.Sort<TPairRec>(Pairs, TComparer<TPairRec>.Construct(
    function(const L, R: TPairRec): Integer
    begin
      if L.K < R.K then Result := -1
      else if L.K > R.K then Result := 1
      else Result := 0;
    end));
  for I := 0 to N - 1 do
  begin
    Keys[I] := Pairs[I].K;
    Vals[I] := Pairs[I].V;
  end;
end;

function WriteHeapEngineToV2Tmp(A: TEngineSnapAccess; const TmpPath: string;
  Generation: UInt64; out FileSize: UInt64; out FileCrc: UInt32;
  out ErrorMessage: string): Boolean;
var
  Hdr: TDbMmapHeaderV2;
  IdSlotCap, NameSlotCap, DeadEdges, I, NameId, CharOff, NextOff: UInt32;
  V3Keys: TArray<UInt32>;
  V3Vals: TArray<UInt64>;
  SurrIds: TArray<UInt32>;
  SurrTexts: TArray<string>;
  SurrBlob: TBytes;
  FailedArr: TArray<TDbFileId128>;
  PairV3: TPair<UInt32, UInt64>;
  PairS: TPair<UInt32, string>;
  PairF: TPair<TDbFileId128, Byte>;
  BFS: TBufferedFileStream;
  PyEnt: TDbPinyinNamePoolEntry;
  PyEntryCountActual: UInt32;
  hFile: THandle;
  J: Integer;
begin
  FileSize := 0;
  FileCrc := 0;
  ErrorMessage := '';
  try
    A.LockShared;
    try
      DeadEdges := 0;
      if A.FEdgeCount > 0 then
        for I := 0 to A.FEdgeCount - 1 do
          if (A.FEdgeState[I] and DB_EDGE_DELETED) <> 0 then
            Inc(DeadEdges);

      SetLength(V3Keys, A.FV3HiMap.Count);
      SetLength(V3Vals, A.FV3HiMap.Count);
      J := 0;
      for PairV3 in A.FV3HiMap do
      begin
        V3Keys[J] := PairV3.Key;
        V3Vals[J] := PairV3.Value;
        Inc(J);
      end;
      SortU32Pair(V3Keys, V3Vals);

      SetLength(SurrIds, A.FSurrogateNames.Count);
      SetLength(SurrTexts, A.FSurrogateNames.Count);
      J := 0;
      for PairS in A.FSurrogateNames do
      begin
        SurrIds[J] := PairS.Key;
        SurrTexts[J] := PairS.Value;
        Inc(J);
      end;
      SurrBlob := BuildSurrogateBlob(SurrIds, SurrTexts);

      SetLength(FailedArr, A.FFailedDirs.Count);
      J := 0;
      for PairF in A.FFailedDirs do
      begin
        FailedArr[J] := PairF.Key;
        Inc(J);
      end;

      // Count exact pinyin entries by ascending NameId (never depends on dict order)
      PyEntryCountActual := 0;
      if (A.FPinyinPool.EntryCount > 0) and (A.FNameCount > 0) then
        for NameId := 0 to A.FNameCount - 1 do
          if A.FPinyinPool.HasEntry(NameId) then
            Inc(PyEntryCountActual);

      IdSlotCap := NextPowerOfTwoCap(A.FObjCount);
      NameSlotCap := NextPowerOfTwoCap(A.FNameCount);
      InitHeaderV2Layout(Hdr, A.FVolumeGuid, A.FDriveRoot, A.FVolumeSerial,
        A.FAppliedJournalId, A.FAppliedUsn, A.FRootFileId, Generation,
        A.FObjCount, A.FDirMetaCount, A.FEdgeCount, A.FNameCount, A.FNameArenaLen,
        IdSlotCap, NameSlotCap, UInt32(Length(V3Keys)),
        PyEntryCountActual, UInt32(A.FPinyinPool.TokenCount),
        UInt32(A.FPinyinPool.ReadingCount), UInt32(A.FPinyinPool.InitialCount),
        UInt32(Length(FailedArr)), UInt32(Length(SurrIds)), UInt32(Length(SurrBlob)),
        DeadEdges);

      BFS := TBufferedFileStream.Create(TmpPath, fmCreate or fmShareExclusive, 262144);
      try
        // Page 0: header padded to 4096B
        BFS.WriteBuffer(Hdr, SizeOf(Hdr));
        WriteZeroPadTo4096(BFS, SizeOf(Hdr));

        // 0: NameOffsets
        if A.FNameCount > 0 then
          BFS.WriteBuffer(A.FNameOffsets[0], NativeInt(A.FNameCount + 1) * 4);
        WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_NAME_OFFSETS].ByteLength);

        // 1: NameArena
        if A.FNameArenaLen > 0 then
          BFS.WriteBuffer(A.FNameArena[0], NativeInt(A.FNameArenaLen));
        WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_NAME_ARENA].ByteLength);

        // 2: SurrogateBlob
        if Length(SurrBlob) > 0 then
          BFS.WriteBuffer(SurrBlob[0], Length(SurrBlob));
        WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_SURROGATE_BLOB].ByteLength);

        // 3: PinyinNameIds (strictly ascending)
        if PyEntryCountActual > 0 then
          for NameId := 0 to A.FNameCount - 1 do
            if A.FPinyinPool.HasEntry(NameId) then
              BFS.WriteBuffer(NameId, 4);
        WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_PINYIN_NAME_IDS].ByteLength);

        // 4: PinyinEntries (in same strictly ascending NameId order)
        if PyEntryCountActual > 0 then
          for NameId := 0 to A.FNameCount - 1 do
            if A.FPinyinPool.TryGetEntryRaw(NameId, PyEnt) then
              BFS.WriteBuffer(PyEnt, SizeOf(PyEnt));
        WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_PINYIN_ENTRIES].ByteLength);

        // 5..7: PinyinTokens, PinyinReadings, PinyinInitials
        if A.FPinyinPool.TokenCount > 0 then
          BFS.WriteBuffer(A.FPinyinPool.TokensPtr^, NativeInt(A.FPinyinPool.TokenCount) * SizeOf(TDbPinyinPoolToken));
        WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_PINYIN_TOKENS].ByteLength);

        if A.FPinyinPool.ReadingCount > 0 then
          BFS.WriteBuffer(A.FPinyinPool.ReadingsPtr^, NativeInt(A.FPinyinPool.ReadingCount) * SizeOf(Word));
        WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_PINYIN_READINGS].ByteLength);

        if A.FPinyinPool.InitialCount > 0 then
          BFS.WriteBuffer(A.FPinyinPool.InitialsPtr^, NativeInt(A.FPinyinPool.InitialCount));
        WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_PINYIN_INITIALS].ByteLength);

        // 8..12: Hot Object columns
        if A.FObjCount > 0 then
        begin
          BFS.WriteBuffer(A.FObjFileIdLo[0], NativeInt(A.FObjCount) * 8);
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_OBJ_FILEID_LO].ByteLength);
          BFS.WriteBuffer(A.FObjAttrs[0], NativeInt(A.FObjCount) * 4);
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_OBJ_ATTRS].ByteLength);
          BFS.WriteBuffer(A.FObjFlags[0], NativeInt(A.FObjCount));
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_OBJ_FLAGS].ByteLength);
          BFS.WriteBuffer(A.FObjFirstEdge[0], NativeInt(A.FObjCount) * 4);
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_OBJ_FIRST_EDGE].ByteLength);
          BFS.WriteBuffer(A.FObjDirMetaIdx[0], NativeInt(A.FObjCount) * 4);
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_OBJ_DIRMETA_IDX].ByteLength);
        end;

        // 13..14: V3Hi sorted
        if Length(V3Keys) > 0 then
        begin
          BFS.WriteBuffer(V3Keys[0], Length(V3Keys) * 4);
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_V3HI_OBJ_IDX].ByteLength);
          BFS.WriteBuffer(V3Vals[0], Length(V3Vals) * 8);
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_V3HI_VALS].ByteLength);
        end;

        // 15: DirMetas
        if A.FDirMetaCount > 0 then
          BFS.WriteBuffer(A.FDirMetas[0], NativeInt(A.FDirMetaCount) * SizeOf(TDbDirMetaRow));
        WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_DIR_METAS].ByteLength);

        // 16..21: Edges
        if A.FEdgeCount > 0 then
        begin
          BFS.WriteBuffer(A.FEdgeParentObj[0], NativeInt(A.FEdgeCount) * 4);
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_EDGE_PARENT_OBJ].ByteLength);
          BFS.WriteBuffer(A.FEdgeChildObj[0], NativeInt(A.FEdgeCount) * 4);
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_EDGE_CHILD_OBJ].ByteLength);
          BFS.WriteBuffer(A.FEdgeNameId[0], NativeInt(A.FEdgeCount) * 4);
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_EDGE_NAME_ID].ByteLength);
          BFS.WriteBuffer(A.FEdgeNextSibling[0], NativeInt(A.FEdgeCount) * 4);
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_EDGE_NEXT_SIBLING].ByteLength);
          BFS.WriteBuffer(A.FEdgeNextObjEdge[0], NativeInt(A.FEdgeCount) * 4);
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_EDGE_NEXT_OBJ_EDGE].ByteLength);
          BFS.WriteBuffer(A.FEdgeState[0], NativeInt(A.FEdgeCount));
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_EDGE_STATE].ByteLength);
        end;

        // 22..23: IdSlots & NameSlots zero-reserved (populated via 64KB-aligned file-backed mmap)
        WriteZeroRegion(BFS, AlignUp4096(Hdr.Sections[DB_SEC_ID_SLOTS].ByteLength));
        WriteZeroRegion(BFS, AlignUp4096(Hdr.Sections[DB_SEC_NAME_SLOTS].ByteLength));

        // 24: FailedDirs
        if Length(FailedArr) > 0 then
          BFS.WriteBuffer(FailedArr[0], Length(FailedArr) * SizeOf(TDbFileId128));
        WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_FAILED_DIRS].ByteLength);

        // 25..27: Cold tail sections (EndOfFile, AllocSize, LastWriteUtc)
        if A.FObjCount > 0 then
        begin
          BFS.WriteBuffer(A.FObjEndOfFile[0], NativeInt(A.FObjCount) * 8);
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_OBJ_END_OF_FILE].ByteLength);
          BFS.WriteBuffer(A.FObjAllocSize[0], NativeInt(A.FObjCount) * 8);
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_OBJ_ALLOC_SIZE].ByteLength);
          BFS.WriteBuffer(A.FObjLastWriteUtc[0], NativeInt(A.FObjCount) * 8);
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_OBJ_LAST_WRITE_UTC].ByteLength);
        end;

        BFS.FlushBuffer;
        FlushFileBuffers(BFS.Handle);
      finally
        BFS.Free;
      end;

      // Populate IdSlots & NameSlots via 64KB-aligned file-backed mmap (0 Private Commit!)
      hFile := CreateFileW(PWideChar(TmpPath), GENERIC_READ or GENERIC_WRITE, 0, nil,
        OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
      if hFile = INVALID_HANDLE_VALUE then
      begin
        ErrorMessage := Format('Reopen tmp for hash slots failed (%u)', [GetLastError]);
        Exit(False);
      end;
      try
        if not PopulateFileBackedSectionWrite(hFile,
          Hdr.Sections[DB_SEC_ID_SLOTS].FileOffset,
          Hdr.Sections[DB_SEC_ID_SLOTS].ByteLength, IdSlotCap,
          procedure(Slots: PUInt32; Cap: UInt32)
          var
            Idx, Mask, Slot: UInt32;
            Id: TDbFileId128;
          begin
            if A.FObjCount = 0 then Exit;
            Mask := Cap - 1;
            for Idx := 0 to A.FObjCount - 1 do
            begin
              Id := A.GetObjFileIdLocked(Idx);
              Slot := UInt32(HashFileIdV1(Id)) and Mask;
              while PUInt32(PByte(Slots) + NativeUInt(Slot) * 4)^ <> 0 do
                Slot := (Slot + 1) and Mask;
              PUInt32(PByte(Slots) + NativeUInt(Slot) * 4)^ := Idx + 1;
            end;
          end, ErrorMessage) then
          Exit(False);

        if not PopulateFileBackedSectionWrite(hFile,
          Hdr.Sections[DB_SEC_NAME_SLOTS].FileOffset,
          Hdr.Sections[DB_SEC_NAME_SLOTS].ByteLength, NameSlotCap,
          procedure(Slots: PUInt32; Cap: UInt32)
          var
            NId, Mask, Slot: UInt32;
            H: UInt64;
            Surr: string;
          begin
            if A.FNameCount = 0 then Exit;
            Mask := Cap - 1;
            for NId := 0 to A.FNameCount - 1 do
            begin
              CharOff := A.FNameOffsets[NId];
              NextOff := A.FNameOffsets[NId + 1];
              if (NextOff = CharOff) and (A.FSurrogateNames.Count > 0) and
                 A.FSurrogateNames.TryGetValue(NId, Surr) then
                H := HashBytesV1(PByte(PWideChar(Surr)), Length(Surr) * 2) xor UInt64($55AA)
              else if NextOff > CharOff then
                H := HashBytesV1(@A.FNameArena[CharOff], Integer(NextOff - CharOff))
              else
                H := UInt64($CBF29CE484222325);
              Slot := UInt32(H) and Mask;
              while PUInt32(PByte(Slots) + NativeUInt(Slot) * 4)^ <> 0 do
                Slot := (Slot + 1) and Mask;
              PUInt32(PByte(Slots) + NativeUInt(Slot) * 4)^ := NId + 1;
            end;
          end, ErrorMessage) then
          Exit(False);
      finally
        CloseHandle(hFile);
      end;
    finally
      A.UnlockShared;
    end;

    // Stream full file CRC32C footer after all writes & unmaps are flushed and closed
    if not FinalizeFileFooterCrc32C(TmpPath, FileSize, FileCrc, ErrorMessage) then
      Exit(False);
    Result := True;
  except
    on E: Exception do
    begin
      ErrorMessage := 'WriteHeapEngineToV2Tmp error: ' + E.Message;
      Result := False;
    end;
  end;
end;

function WriteLayeredToV2Tmp(const BaseView: IDbMmapSnapshotView;
  Frozen: TDbIndexDeltaOverlay; const VolGuid, DriveRoot: string;
  VolSerial, AppliedJournalId: UInt64; AppliedUsn: Int64;
  const RootFileId: TDbFileId128; Generation: UInt64; const TmpPath: string;
  out FileSize: UInt64; out FileCrc: UInt32; out ErrorMessage: string): Boolean;
var
  Hdr: TDbMmapHeaderV2;
  BaseObjCnt, BaseDirCnt, BaseEdgeCnt, BaseNameCnt, BaseArenaLen: UInt32;
  TotObj, TotDir, TotEdge, TotName, TotArenaLen: UInt32;
  IdSlotCap, NameSlotCap, DeadEdges, I, Val32: UInt32;
  Val64: UInt64;
  ValByte: Byte;
  DirRow: TDbDirMetaRow;
  BasePy: TDbPinyinMappedView;
  DeltaPy: TDbPinyinNamePool;
  DeltaPyEntCnt: UInt32;
  PyEnt: TDbPinyinNamePoolEntry;
  PyTok: TDbPinyinPoolToken;
  BaseV3Cnt: UInt32;
  DeltaV3Keys: TArray<UInt32>;
  DeltaV3Vals: TArray<UInt64>;
  PairV3: TPair<UInt32, UInt64>;
  BaseSurrIds, AllSurrIds: TArray<UInt32>;
  BaseSurrTexts, AllSurrTexts: TArray<string>;
  SurrBlob: TBytes;
  PairS: TPair<UInt32, string>;
  FailedMap: TDictionary<TDbFileId128, Byte>;
  FailedArr: TArray<TDbFileId128>;
  PairF: TPair<TDbFileId128, Byte>;
  BaseFailsPtr: PDbFileId128;
  BFS: TBufferedFileStream;
  hFile: THandle;
  J: Integer;
  NamePtr: PByte;
  NameLen: Integer;
  IsSurr: Boolean;
begin
  FileSize := 0;
  FileCrc := 0;
  ErrorMessage := '';
  FailedMap := TDictionary<TDbFileId128, Byte>.Create;
  try
    try
      BaseObjCnt := BaseView.GetObjCount;
      BaseDirCnt := BaseView.GetDirMetaCount;
      BaseEdgeCnt := BaseView.GetEdgeCount;
      BaseNameCnt := BaseView.GetNameCount;
      BaseArenaLen := BaseView.GetNameArenaLen;

      TotObj := Frozen.TotalObjCount;
      TotDir := Frozen.TotalDirMetaCount;
      TotEdge := Frozen.TotalEdgeCount;
      TotName := Frozen.TotalNameCount;
      TotArenaLen := BaseArenaLen + Frozen.NewNameArenaLen;

      // Count dead edges cleanly
      DeadEdges := 0;
      for I := 0 to TotEdge - 1 do
        if (LayeredEdgeState(BaseView, Frozen, nil, I) and DB_EDGE_DELETED) <> 0 then
          Inc(DeadEdges);

      // Prepare sorted Delta V3Hi (all keys >= BaseObjCnt)
      BaseV3Cnt := BaseView.GetV3HiCount;
      SetLength(DeltaV3Keys, Frozen.NewV3HiMap.Count);
      SetLength(DeltaV3Vals, Frozen.NewV3HiMap.Count);
      J := 0;
      for PairV3 in Frozen.NewV3HiMap do
      begin
        DeltaV3Keys[J] := PairV3.Key;
        DeltaV3Vals[J] := PairV3.Value;
        Inc(J);
      end;
      SortU32Pair(DeltaV3Keys, DeltaV3Vals);

      // Combine surrogates
      BaseView.ExportSurrogates(BaseSurrIds, BaseSurrTexts);
      SetLength(AllSurrIds, Length(BaseSurrIds) + Frozen.NewSurrogates.Count);
      SetLength(AllSurrTexts, Length(BaseSurrTexts) + Frozen.NewSurrogates.Count);
      for J := 0 to High(BaseSurrIds) do
      begin
        AllSurrIds[J] := BaseSurrIds[J];
        AllSurrTexts[J] := BaseSurrTexts[J];
      end;
      J := Length(BaseSurrIds);
      for PairS in Frozen.NewSurrogates do
      begin
        AllSurrIds[J] := PairS.Key;
        AllSurrTexts[J] := PairS.Value;
        Inc(J);
      end;
      SurrBlob := BuildSurrogateBlob(AllSurrIds, AllSurrTexts);

      // Combine FailedDirs
      BaseFailsPtr := BaseView.GetFailedDirsPtr;
      if (BaseView.GetFailedDirCount > 0) and (BaseFailsPtr <> nil) then
        for I := 0 to BaseView.GetFailedDirCount - 1 do
          FailedMap.AddOrSetValue(PDbFileId128(PByte(BaseFailsPtr) + NativeUInt(I) * SizeOf(TDbFileId128))^, 1);
      for PairF in Frozen.FailedDel do FailedMap.Remove(PairF.Key);
      for PairF in Frozen.FailedAdd do FailedMap.AddOrSetValue(PairF.Key, 1);
      SetLength(FailedArr, FailedMap.Count);
      J := 0;
      for PairF in FailedMap do
      begin
        FailedArr[J] := PairF.Key;
        Inc(J);
      end;

      // Count Delta Pinyin entries in strictly ascending NameId order
      BasePy := BaseView.GetPinyinView;
      DeltaPy := Frozen.NewPinyinPool;
      DeltaPyEntCnt := 0;
      if (DeltaPy.EntryCount > 0) and (Frozen.NewNameCount > 0) then
        for I := BaseNameCnt to TotName - 1 do
          if DeltaPy.HasEntry(I) then
            Inc(DeltaPyEntCnt);

      IdSlotCap := NextPowerOfTwoCap(TotObj);
      NameSlotCap := NextPowerOfTwoCap(TotName);
      InitHeaderV2Layout(Hdr, VolGuid, DriveRoot, VolSerial, AppliedJournalId,
        AppliedUsn, RootFileId, Generation, TotObj, TotDir, TotEdge, TotName,
        TotArenaLen, IdSlotCap, NameSlotCap, BaseV3Cnt + UInt32(Length(DeltaV3Keys)),
        BasePy.EntryCount + DeltaPyEntCnt,
        BasePy.TokenCount + UInt32(DeltaPy.TokenCount),
        BasePy.ReadingCount + UInt32(DeltaPy.ReadingCount),
        BasePy.InitialCount + UInt32(DeltaPy.InitialCount),
        UInt32(Length(FailedArr)), UInt32(Length(AllSurrIds)), UInt32(Length(SurrBlob)),
        DeadEdges);

      BFS := TBufferedFileStream.Create(TmpPath, fmCreate or fmShareExclusive, 262144);
      try
        // Page 0: Header
        BFS.WriteBuffer(Hdr, SizeOf(Hdr));
        WriteZeroPadTo4096(BFS, SizeOf(Hdr));

        // 0: NameOffsets (Base offsets verbatim + Delta offsets rebased by BaseArenaLen)
        if TotName > 0 then
        begin
          if BaseNameCnt > 0 then
            BFS.WriteBuffer(BaseView.GetNameOffsetsPtr^, NativeInt(BaseNameCnt) * 4);
          Val32 := BaseArenaLen;
          if Frozen.NewNameCount = 0 then
            BFS.WriteBuffer(Val32, 4)
          else
          begin
            BFS.WriteBuffer(Val32, 4); // offset for NameId = BaseNameCnt
            for I := BaseNameCnt to TotName - 1 do
            begin
              Frozen.TryGetNewNameUtf8Slice(I, NamePtr, NameLen, IsSurr);
              if not IsSurr then
                Inc(Val32, UInt32(NameLen));
              BFS.WriteBuffer(Val32, 4);
            end;
          end;
        end;
        WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_NAME_OFFSETS].ByteLength);

        // 1: NameArena
        if BaseArenaLen > 0 then
          BFS.WriteBuffer(BaseView.GetNameArenaPtr^, NativeInt(BaseArenaLen));
        if Frozen.NewNameCount > 0 then
          for I := BaseNameCnt to TotName - 1 do
            if Frozen.TryGetNewNameUtf8Slice(I, NamePtr, NameLen, IsSurr) and
               (not IsSurr) and (NameLen > 0) and (NamePtr <> nil) then
              BFS.WriteBuffer(NamePtr^, NameLen);
        WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_NAME_ARENA].ByteLength);

        // 2: SurrogateBlob
        if Length(SurrBlob) > 0 then
          BFS.WriteBuffer(SurrBlob[0], Length(SurrBlob));
        WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_SURROGATE_BLOB].ByteLength);

        // 3: PinyinNameIds (Base strictly ascending + Delta strictly ascending >= BaseNameCnt)
        if BasePy.EntryCount > 0 then
          BFS.WriteBuffer(BasePy.NameIds^, NativeInt(BasePy.EntryCount) * 4);
        if DeltaPyEntCnt > 0 then
          for I := BaseNameCnt to TotName - 1 do
            if DeltaPy.HasEntry(I) then
              BFS.WriteBuffer(I, 4);
        WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_PINYIN_NAME_IDS].ByteLength);

        // 4: PinyinEntries (Base verbatim + Delta rebased TokenOffset & InitOffset)
        if BasePy.EntryCount > 0 then
          BFS.WriteBuffer(BasePy.Entries^, NativeInt(BasePy.EntryCount) * SizeOf(TDbPinyinNamePoolEntry));
        if DeltaPyEntCnt > 0 then
          for I := BaseNameCnt to TotName - 1 do
            if DeltaPy.TryGetEntryRaw(I, PyEnt) then
            begin
              Inc(PyEnt.TokenOffset, BasePy.TokenCount);
              Inc(PyEnt.InitOffset, BasePy.InitialCount);
              BFS.WriteBuffer(PyEnt, SizeOf(PyEnt));
            end;
        WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_PINYIN_ENTRIES].ByteLength);

        // 5: PinyinTokens (Base verbatim + Delta rebased ReadingOffset)
        if BasePy.TokenCount > 0 then
          BFS.WriteBuffer(BasePy.Tokens^, NativeInt(BasePy.TokenCount) * SizeOf(TDbPinyinPoolToken));
        if DeltaPy.TokenCount > 0 then
          for J := 0 to DeltaPy.TokenCount - 1 do
          begin
            PyTok := PDbPinyinPoolToken(PByte(DeltaPy.TokensPtr) + NativeUInt(J) * SizeOf(TDbPinyinPoolToken))^;
            Inc(PyTok.ReadingOffset, BasePy.ReadingCount);
            BFS.WriteBuffer(PyTok, SizeOf(PyTok));
          end;
        WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_PINYIN_TOKENS].ByteLength);

        // 6..7: PinyinReadings & PinyinInitials
        if BasePy.ReadingCount > 0 then
          BFS.WriteBuffer(BasePy.Readings^, NativeInt(BasePy.ReadingCount) * SizeOf(Word));
        if DeltaPy.ReadingCount > 0 then
          BFS.WriteBuffer(DeltaPy.ReadingsPtr^, NativeInt(DeltaPy.ReadingCount) * SizeOf(Word));
        WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_PINYIN_READINGS].ByteLength);

        if BasePy.InitialCount > 0 then
          BFS.WriteBuffer(BasePy.Initials^, NativeInt(BasePy.InitialCount));
        if DeltaPy.InitialCount > 0 then
          BFS.WriteBuffer(DeltaPy.InitialsPtr^, NativeInt(DeltaPy.InitialCount));
        WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_PINYIN_INITIALS].ByteLength);

        // 8..12: Hot Object columns (streamed Base+Frozen with sparse overrides folded in)
        if TotObj > 0 then
        begin
          if BaseObjCnt > 0 then
            BFS.WriteBuffer(BaseView.GetObjFileIdLoPtr^, NativeInt(BaseObjCnt) * 8);
          for I := BaseObjCnt to TotObj - 1 do
          begin
            Val64 := LayeredObjFileId(BaseView, Frozen, nil, I).Lo;
            BFS.WriteBuffer(Val64, 8);
          end;
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_OBJ_FILEID_LO].ByteLength);

          for I := 0 to TotObj - 1 do
          begin
            Val32 := LayeredObjAttrs(BaseView, Frozen, nil, I);
            BFS.WriteBuffer(Val32, 4);
          end;
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_OBJ_ATTRS].ByteLength);

          for I := 0 to TotObj - 1 do
          begin
            ValByte := LayeredObjFlags(BaseView, Frozen, nil, I);
            BFS.WriteBuffer(ValByte, 1);
          end;
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_OBJ_FLAGS].ByteLength);

          for I := 0 to TotObj - 1 do
          begin
            Val32 := LayeredObjFirstEdge(BaseView, Frozen, nil, I);
            BFS.WriteBuffer(Val32, 4);
          end;
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_OBJ_FIRST_EDGE].ByteLength);

          for I := 0 to TotObj - 1 do
          begin
            Val32 := LayeredObjDirMetaIdx(BaseView, Frozen, nil, I);
            BFS.WriteBuffer(Val32, 4);
          end;
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_OBJ_DIRMETA_IDX].ByteLength);
        end;

        // 13..14: V3Hi sorted
        if BaseV3Cnt + UInt32(Length(DeltaV3Keys)) > 0 then
        begin
          if BaseV3Cnt > 0 then
            BFS.WriteBuffer(BaseView.GetV3HiObjIdxPtr^, NativeInt(BaseV3Cnt) * 4);
          if Length(DeltaV3Keys) > 0 then
            BFS.WriteBuffer(DeltaV3Keys[0], Length(DeltaV3Keys) * 4);
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_V3HI_OBJ_IDX].ByteLength);

          if BaseV3Cnt > 0 then
            BFS.WriteBuffer(BaseView.GetV3HiValsPtr^, NativeInt(BaseV3Cnt) * 8);
          if Length(DeltaV3Vals) > 0 then
            BFS.WriteBuffer(DeltaV3Vals[0], Length(DeltaV3Vals) * 8);
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_V3HI_VALS].ByteLength);
        end;

        // 15: DirMetas
        if TotDir > 0 then
          for I := 1 to TotDir do
          begin
            DirRow := LayeredDirMeta(BaseView, Frozen, nil, I);
            BFS.WriteBuffer(DirRow, SizeOf(DirRow));
          end;
        WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_DIR_METAS].ByteLength);

        // 16..21: Edges (Base immutable columns copied fast + Frozen new edges appended)
        if TotEdge > 0 then
        begin
          if BaseEdgeCnt > 0 then BFS.WriteBuffer(BaseView.GetEdgeParentPtr^, NativeInt(BaseEdgeCnt) * 4);
          for I := BaseEdgeCnt to TotEdge - 1 do begin Val32 := LayeredEdgeParent(BaseView, Frozen, nil, I); BFS.WriteBuffer(Val32, 4); end;
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_EDGE_PARENT_OBJ].ByteLength);

          if BaseEdgeCnt > 0 then BFS.WriteBuffer(BaseView.GetEdgeChildPtr^, NativeInt(BaseEdgeCnt) * 4);
          for I := BaseEdgeCnt to TotEdge - 1 do begin Val32 := LayeredEdgeChild(BaseView, Frozen, nil, I); BFS.WriteBuffer(Val32, 4); end;
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_EDGE_CHILD_OBJ].ByteLength);

          if BaseEdgeCnt > 0 then BFS.WriteBuffer(BaseView.GetEdgeNameIdPtr^, NativeInt(BaseEdgeCnt) * 4);
          for I := BaseEdgeCnt to TotEdge - 1 do begin Val32 := LayeredEdgeNameId(BaseView, Frozen, nil, I); BFS.WriteBuffer(Val32, 4); end;
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_EDGE_NAME_ID].ByteLength);

          if BaseEdgeCnt > 0 then BFS.WriteBuffer(BaseView.GetEdgeNextSiblingPtr^, NativeInt(BaseEdgeCnt) * 4);
          for I := BaseEdgeCnt to TotEdge - 1 do begin Val32 := LayeredEdgeNextSibling(BaseView, Frozen, nil, I); BFS.WriteBuffer(Val32, 4); end;
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_EDGE_NEXT_SIBLING].ByteLength);

          if BaseEdgeCnt > 0 then BFS.WriteBuffer(BaseView.GetEdgeNextObjEdgePtr^, NativeInt(BaseEdgeCnt) * 4);
          for I := BaseEdgeCnt to TotEdge - 1 do begin Val32 := LayeredEdgeNextObjEdge(BaseView, Frozen, nil, I); BFS.WriteBuffer(Val32, 4); end;
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_EDGE_NEXT_OBJ_EDGE].ByteLength);

          for I := 0 to TotEdge - 1 do begin ValByte := LayeredEdgeState(BaseView, Frozen, nil, I); BFS.WriteBuffer(ValByte, 1); end;
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_EDGE_STATE].ByteLength);
        end;

        // 22..23: IdSlots & NameSlots zero-reserved
        WriteZeroRegion(BFS, AlignUp4096(Hdr.Sections[DB_SEC_ID_SLOTS].ByteLength));
        WriteZeroRegion(BFS, AlignUp4096(Hdr.Sections[DB_SEC_NAME_SLOTS].ByteLength));

        // 24: FailedDirs
        if Length(FailedArr) > 0 then
          BFS.WriteBuffer(FailedArr[0], Length(FailedArr) * SizeOf(TDbFileId128));
        WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_FAILED_DIRS].ByteLength);

        // 25..27: Cold tail sections (EndOfFile, AllocSize, LastWriteUtc)
        if TotObj > 0 then
        begin
          for I := 0 to TotObj - 1 do begin Val64 := LayeredObjEndOfFile(BaseView, Frozen, nil, I); BFS.WriteBuffer(Val64, 8); end;
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_OBJ_END_OF_FILE].ByteLength);
          for I := 0 to TotObj - 1 do begin Val64 := LayeredObjAllocSize(BaseView, Frozen, nil, I); BFS.WriteBuffer(Val64, 8); end;
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_OBJ_ALLOC_SIZE].ByteLength);
          for I := 0 to TotObj - 1 do begin Val64 := LayeredObjLastWriteUtc(BaseView, Frozen, nil, I); BFS.WriteBuffer(Val64, 8); end;
          WriteZeroPadTo4096(BFS, Hdr.Sections[DB_SEC_OBJ_LAST_WRITE_UTC].ByteLength);
        end;

        BFS.FlushBuffer;
        FlushFileBuffers(BFS.Handle);
      finally
        BFS.Free;
      end;

      // Populate IdSlots & NameSlots via 64KB-aligned file-backed mmap (0 Private Commit!)
      hFile := CreateFileW(PWideChar(TmpPath), GENERIC_READ or GENERIC_WRITE, 0, nil,
        OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
      if hFile = INVALID_HANDLE_VALUE then
      begin
        ErrorMessage := Format('Reopen layered tmp for hash slots failed (%u)', [GetLastError]);
        Exit(False);
      end;
      try
        if not PopulateFileBackedSectionWrite(hFile,
          Hdr.Sections[DB_SEC_ID_SLOTS].FileOffset,
          Hdr.Sections[DB_SEC_ID_SLOTS].ByteLength, IdSlotCap,
          procedure(Slots: PUInt32; Cap: UInt32)
          var
            Idx, Mask, Slot: UInt32;
            Id: TDbFileId128;
          begin
            if TotObj = 0 then Exit;
            Mask := Cap - 1;
            for Idx := 0 to TotObj - 1 do
            begin
              Id := LayeredObjFileId(BaseView, Frozen, nil, Idx);
              Slot := UInt32(HashFileIdV1(Id)) and Mask;
              while PUInt32(PByte(Slots) + NativeUInt(Slot) * 4)^ <> 0 do
                Slot := (Slot + 1) and Mask;
              PUInt32(PByte(Slots) + NativeUInt(Slot) * 4)^ := Idx + 1;
            end;
          end, ErrorMessage) then
          Exit(False);

        if not PopulateFileBackedSectionWrite(hFile,
          Hdr.Sections[DB_SEC_NAME_SLOTS].FileOffset,
          Hdr.Sections[DB_SEC_NAME_SLOTS].ByteLength, NameSlotCap,
          procedure(Slots: PUInt32; Cap: UInt32)
          var
            NId, Mask, Slot, SOff, NOff: UInt32;
            H: UInt64;
            BaseOffs: PUInt32;
            BaseArena, SliceP: PByte;
            SliceLen: Integer;
            SurrFlag: Boolean;
            SurrStr: string;
          begin
            if TotName = 0 then Exit;
            Mask := Cap - 1;
            BaseOffs := BaseView.GetNameOffsetsPtr;
            BaseArena := BaseView.GetNameArenaPtr;
            for NId := 0 to TotName - 1 do
            begin
              if NId < BaseNameCnt then
              begin
                SOff := PUInt32(PByte(BaseOffs) + NativeUInt(NId) * 4)^;
                NOff := PUInt32(PByte(BaseOffs) + NativeUInt(NId + 1) * 4)^;
                if (NOff = SOff) and BaseView.TryGetSurrogateName(NId, SurrStr) then
                  H := HashBytesV1(PByte(PWideChar(SurrStr)), Length(SurrStr) * 2) xor UInt64($55AA)
                else if NOff > SOff then
                  H := HashBytesV1(BaseArena + NativeUInt(SOff), Integer(NOff - SOff))
                else
                  H := UInt64($CBF29CE484222325);
              end
              else
              begin
                if Frozen.TryGetNewNameUtf8Slice(NId, SliceP, SliceLen, SurrFlag) then
                begin
                  if SurrFlag then
                  begin
                    Frozen.TryGetNewName(NId, SurrStr);
                    H := HashBytesV1(PByte(PWideChar(SurrStr)), Length(SurrStr) * 2) xor UInt64($55AA);
                  end
                  else if (SliceLen > 0) and (SliceP <> nil) then
                    H := HashBytesV1(SliceP, SliceLen)
                  else
                    H := UInt64($CBF29CE484222325);
                end
                else
                  H := UInt64($CBF29CE484222325);
              end;
              Slot := UInt32(H) and Mask;
              while PUInt32(PByte(Slots) + NativeUInt(Slot) * 4)^ <> 0 do
                Slot := (Slot + 1) and Mask;
              PUInt32(PByte(Slots) + NativeUInt(Slot) * 4)^ := NId + 1;
            end;
          end, ErrorMessage) then
          Exit(False);
      finally
        CloseHandle(hFile);
      end;

      if not FinalizeFileFooterCrc32C(TmpPath, FileSize, FileCrc, ErrorMessage) then
        Exit(False);
      Result := True;
    except
      on E: Exception do
      begin
        ErrorMessage := 'WriteLayeredToV2Tmp error: ' + E.Message;
        Result := False;
      end;
    end;
  finally
    FailedMap.Free;
  end;
end;

function CommitEngineToMmapV2(Engine: TDbVolumeIndexEngine;
  const DataDir: string; out ErrorMessage: string): Boolean;
var
  A: TEngineSnapAccess;
  VolSafe, GenFileName, FinalPath, TmpPath, OldPath: string;
  NextGen, FileSize, VolSerial, AppliedJid: UInt64;
  AppliedUsn: Int64;
  RootId: TDbFileId128;
  VolGuid, DriveRoot: string;
  FileCrc: UInt32;
  WasMapped: Boolean;
  PinnedBase, NewView, OldView: IDbMmapSnapshotView;
  Frozen: TDbIndexDeltaOverlay;
  WriteOk: Boolean;
begin
  ErrorMessage := '';
  if DataDir = '' then
  begin
    ErrorMessage := 'DataDir is empty';
    Exit(False);
  end;
  if not ForceDirectories(DataDir) then
  begin
    ErrorMessage := 'Failed to create snapshot directory: ' + DataDir;
    Exit(False);
  end;

  A := TEngineSnapAccess(Engine);
  A.FCompactionLock.Acquire;
  try
    Frozen := nil;
    PinnedBase := nil;
    A.LockExclusive;
    try
      WasMapped := A.FMappedMode;
      VolGuid := A.FVolumeGuid;
      DriveRoot := A.FDriveRoot;
      VolSerial := A.FVolumeSerial;
      AppliedJid := A.FAppliedJournalId;
      AppliedUsn := A.FAppliedUsn;
      RootId := A.FRootFileId;
      NextGen := A.FActiveGeneration + 1;
      if NextGen = 0 then NextGen := 1;

      if WasMapped then
      begin
        if (A.FDelta = nil) or (A.FDelta.OpsCount = 0) then
          Exit(True);
        PinnedBase := A.FBaseView;
        Frozen := A.FDelta;
        A.FFrozenDelta := Frozen;
        // Allocate fresh active Delta starting at Frozen's exact Total* counts
        // so concurrent writers during compaction NEVER block and NEVER lose updates!
        A.FDelta := TDbIndexDeltaOverlay.Create(
          Frozen.TotalObjCount, Frozen.TotalDirMetaCount,
          Frozen.TotalEdgeCount, Frozen.TotalNameCount);
      end;
    finally
      A.UnlockExclusive;
    end;

    VolSafe := VolumeSafeToken(VolGuid);
    GenFileName := GenSnapshotFileName(VolSafe, NextGen);
    FinalPath := IncludeTrailingPathDelimiter(DataDir) + GenFileName;
    TmpPath := FinalPath + '.tmp';

    if WasMapped then
      WriteOk := WriteLayeredToV2Tmp(PinnedBase, Frozen, VolGuid, DriveRoot,
        VolSerial, AppliedJid, AppliedUsn, RootId, NextGen, TmpPath, FileSize, FileCrc, ErrorMessage)
    else
      WriteOk := WriteHeapEngineToV2Tmp(A, TmpPath, NextGen, FileSize, FileCrc, ErrorMessage);

    if WriteOk then
    begin
      if not MoveFileExW(PWideChar(TmpPath), PWideChar(FinalPath),
        CMoveFileReplaceExisting or CMoveFileWriteThrough) then
      begin
        ErrorMessage := Format('MoveFileExW v2 generation failed (%u)', [GetLastError]);
        WriteOk := False;
      end;
    end;

    if WriteOk then
      WriteOk := OpenMmapSnapshotView(FinalPath, NewView, ErrorMessage);

    if WriteOk then
      WriteOk := WriteCurrentPointerAtomic(DataDir, VolSafe, NextGen, GenFileName,
        FileSize, FileCrc, ErrorMessage);

    if not WriteOk then
    begin
      NewView := nil;
      Winapi.Windows.DeleteFileW(PWideChar(TmpPath));
      if WasMapped and (Frozen <> nil) then
      begin
        // Lossless rollback: fold any updates written to A.FDelta during failed compaction back into Frozen
        A.LockExclusive;
        try
          if A.FDelta <> nil then
          begin
            Frozen.FoldFrom(A.FDelta);
            A.FDelta.Free;
          end;
          A.FDelta := Frozen;
          A.FFrozenDelta := nil;
        finally
          A.UnlockExclusive;
        end;
      end;
      Exit(False);
    end;

    // Atomic short-lock generation swap!
    OldView := nil;
    A.LockExclusive;
    try
      OldView := A.FBaseView;
      A.FBaseView := NewView;
      A.FMappedMode := True;
      A.FActiveGeneration := NextGen;
      Inc(A.FGeneration);
      if WasMapped then
        A.FFrozenDelta := nil
      else
      begin
        A.ReleaseBuildHeapArraysLocked;
        FreeAndNil(A.FDelta);
        A.FDelta := TDbIndexDeltaOverlay.Create(
          NewView.GetObjCount, NewView.GetDirMetaCount,
          NewView.GetEdgeCount, NewView.GetNameCount);
      end;
    finally
      A.UnlockExclusive;
    end;

    // Outside lock: free FrozenDelta, retire old mmap view, clean up orphans & compact heap
    PinnedBase := nil;
    FreeAndNil(Frozen);
    if OldView <> nil then
    begin
      OldPath := OldView.GetFilePath;
      OldView.MarkRetireOnFree;
      OldView := nil;
      if (OldPath <> '') and FileExists(OldPath) then
        if not Winapi.Windows.DeleteFileW(PWideChar(OldPath)) then
          A.FRetiredFiles.Add(OldPath);
    end;
    CleanupOrphanSnapshotFiles(DataDir, VolSafe, NextGen);
    HeapCompact(GetProcessHeap, 0);
    Result := True;
  finally
    A.FCompactionLock.Release;
  end;
end;

end.
