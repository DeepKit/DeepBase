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
  Winapi.Windows,
  DeepBase.FS.IndexContract,
  DeepBase.FS.NtfsIndex,
  IndexSvc.Engine;

const
  DB_SNAPSHOT_MAGIC: array[0..7] of AnsiChar = 'DBIDX001';
  DB_SNAPSHOT_VERSION: UInt32 = 1;

function ComputeCrc32C(Seed: UInt32; Data: PByte; Len: NativeUInt): UInt32;
function SaveEngineSnapshotAtomic(const FilePath: string;
  const Data: TDbSnapshotRawData; out ErrorMessage: string): Boolean;
function LoadEngineSnapshot(const FilePath: string;
  out Data: TDbSnapshotRawData; out ErrorMessage: string): Boolean;
function LoadAndVerifySnapshotAgainstJournal(const FilePath: string;
  const LiveJournal: TDbUsnJournalInfo; out Data: TDbSnapshotRawData;
  out ErrorMessage: string): Boolean;
function ExportEngineSnapshot(Engine: TDbVolumeIndexEngine): TDbSnapshotRawData;
procedure ImportEngineSnapshot(Engine: TDbVolumeIndexEngine;
  const Data: TDbSnapshotRawData);

implementation

const
  CMoveFileReplaceExisting = $00000001;
  CMoveFileWriteThrough = $00000008;

var
  GCrc32CTable: array[0..255] of UInt32;
  GCrcReady: Boolean = False;

procedure EnsureCrc32CTable;
var
  I, J: UInt32;
  C: UInt32;
begin
  if GCrcReady then
    Exit;
  for I := 0 to 255 do
  begin
    C := I;
    for J := 0 to 7 do
      if (C and 1) <> 0 then
        C := (C shr 1) xor $82F63B78
      else
        C := C shr 1;
    GCrc32CTable[I] := C;
  end;
  GCrcReady := True;
end;

function ComputeCrc32C(Seed: UInt32; Data: PByte; Len: NativeUInt): UInt32;
var
  I: NativeUInt;
begin
  EnsureCrc32CTable;
  Result := not Seed;
  for I := 0 to Len - 1 do
    Result := (Result shr 8) xor GCrc32CTable[(Result xor Data[I]) and $FF];
  Result := not Result;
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
var
  FS: TFileStream;
  BodyBytes: TBytes;
  StoredCrc, CalcCrc, Ver, N, ArenaLen: UInt32;
  Magic: array[0..7] of AnsiChar;
  MS: TMemoryStream;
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
      SetLength(BodyBytes, Integer(FS.Size - 4));
      FS.ReadBuffer(BodyBytes[0], Length(BodyBytes));
      FS.ReadBuffer(StoredCrc, 4);
    finally
      FS.Free;
    end;
    CalcCrc := ComputeCrc32C(0, @BodyBytes[0], NativeUInt(Length(BodyBytes)));
    if CalcCrc <> StoredCrc then
    begin
      ErrorMessage := Format('Snapshot CRC32C mismatch (expected %.8x got %.8x)',
        [StoredCrc, CalcCrc]);
      Exit(False);
    end;

    MS := TMemoryStream.Create;
    try
      MS.WriteBuffer(BodyBytes[0], Length(BodyBytes));
      MS.Position := 0;
      if (not ReadChunkChecked(MS, @Magic[0], 8)) or
         (not CompareMem(@Magic[0], @DB_SNAPSHOT_MAGIC[0], 8)) then
      begin
        ErrorMessage := 'Invalid snapshot magic';
        Exit(False);
      end;
      if (not ReadUInt32(MS, Ver)) or (Ver <> DB_SNAPSHOT_VERSION) then
      begin
        ErrorMessage := Format('Unsupported snapshot version %u', [Ver]);
        Exit(False);
      end;
      if (not ReadUtf16Str(MS, Data.VolumeGuid)) or
         (not ReadUtf16Str(MS, Data.DriveRoot)) or
         (not ReadUInt64(MS, Data.VolumeSerial)) or
         (not ReadUInt64(MS, Data.AppliedJournalId)) or
         (not ReadInt64(MS, Data.AppliedUsn)) or
         (not ReadChunkChecked(MS, @Data.RootFileId, SizeOf(TDbFileId128))) then
      begin
        ErrorMessage := 'Snapshot header truncated';
        Exit(False);
      end;

      if not ReadUInt32(MS, Data.ObjCount) then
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
        if (not ReadChunkChecked(MS, @Data.ObjFileIdLo[0], NativeUInt(Data.ObjCount) * 8)) or
           (not ReadChunkChecked(MS, @Data.ObjEndOfFile[0], NativeUInt(Data.ObjCount) * 8)) or
           (not ReadChunkChecked(MS, @Data.ObjAllocSize[0], NativeUInt(Data.ObjCount) * 8)) or
           (not ReadChunkChecked(MS, @Data.ObjLastWriteUtc[0], NativeUInt(Data.ObjCount) * 8)) or
           (not ReadChunkChecked(MS, @Data.ObjAttrs[0], NativeUInt(Data.ObjCount) * 4)) or
           (not ReadChunkChecked(MS, @Data.ObjFlags[0], NativeUInt(Data.ObjCount))) or
           (not ReadChunkChecked(MS, @Data.ObjFirstEdge[0], NativeUInt(Data.ObjCount) * 4)) or
           (not ReadChunkChecked(MS, @Data.ObjDirMetaIdx[0], NativeUInt(Data.ObjCount) * 4)) then
        begin
          ErrorMessage := 'Snapshot object table truncated';
          Exit(False);
        end;
      end;

      if not ReadUInt32(MS, N) then
        Exit(False);
      if N > 0 then
      begin
        SetLength(Data.V3HiObjIdx, N);
        SetLength(Data.V3HiVals, N);
        if (not ReadChunkChecked(MS, @Data.V3HiObjIdx[0], NativeUInt(N) * 4)) or
           (not ReadChunkChecked(MS, @Data.V3HiVals[0], NativeUInt(N) * 8)) then
          Exit(False);
      end;

      if not ReadUInt32(MS, Data.DirMetaCount) then
        Exit(False);
      if Data.DirMetaCount > 0 then
      begin
        SetLength(Data.DirMetas, Data.DirMetaCount);
        if not ReadChunkChecked(MS, @Data.DirMetas[0],
          NativeUInt(Data.DirMetaCount) * SizeOf(TDbDirMetaRow)) then
          Exit(False);
      end;

      if not ReadUInt32(MS, Data.EdgeCount) then
        Exit(False);
      if Data.EdgeCount > 0 then
      begin
        SetLength(Data.EdgeParentObj, Data.EdgeCount);
        SetLength(Data.EdgeChildObj, Data.EdgeCount);
        SetLength(Data.EdgeNameId, Data.EdgeCount);
        SetLength(Data.EdgeNextSibling, Data.EdgeCount);
        SetLength(Data.EdgeNextObjEdge, Data.EdgeCount);
        SetLength(Data.EdgeState, Data.EdgeCount);
        if (not ReadChunkChecked(MS, @Data.EdgeParentObj[0], NativeUInt(Data.EdgeCount) * 4)) or
           (not ReadChunkChecked(MS, @Data.EdgeChildObj[0], NativeUInt(Data.EdgeCount) * 4)) or
           (not ReadChunkChecked(MS, @Data.EdgeNameId[0], NativeUInt(Data.EdgeCount) * 4)) or
           (not ReadChunkChecked(MS, @Data.EdgeNextSibling[0], NativeUInt(Data.EdgeCount) * 4)) or
           (not ReadChunkChecked(MS, @Data.EdgeNextObjEdge[0], NativeUInt(Data.EdgeCount) * 4)) or
           (not ReadChunkChecked(MS, @Data.EdgeState[0], NativeUInt(Data.EdgeCount))) then
        begin
          ErrorMessage := 'Snapshot edge table truncated';
          Exit(False);
        end;
      end;

      if not ReadUInt32(MS, Data.NameCount) then
        Exit(False);
      SetLength(Data.NameOffsets, Data.NameCount + 1);
      if not ReadChunkChecked(MS, @Data.NameOffsets[0], NativeUInt(Data.NameCount + 1) * 4) then
        Exit(False);
      if not ReadUInt32(MS, ArenaLen) then
        Exit(False);
      if ArenaLen > 0 then
      begin
        SetLength(Data.NameArena, ArenaLen);
        if not ReadChunkChecked(MS, @Data.NameArena[0], NativeUInt(ArenaLen)) then
          Exit(False);
      end;

      if not ReadUInt32(MS, N) then
        Exit(False);
      SetLength(Data.SurrogateNameIds, N);
      SetLength(Data.SurrogateTexts, N);
      for I := 0 to Integer(N) - 1 do
      begin
        if (not ReadUInt32(MS, Data.SurrogateNameIds[I])) or
           (not ReadUtf16Str(MS, Data.SurrogateTexts[I])) then
          Exit(False);
      end;

      if not ReadUInt32(MS, N) then
        Exit(False);
      if N > 0 then
      begin
        SetLength(Data.FailedDirs, N);
        if not ReadChunkChecked(MS, @Data.FailedDirs[0],
          NativeUInt(N) * SizeOf(TDbFileId128)) then
          Exit(False);
      end;

      if MS.Position <> MS.Size then
      begin
        ErrorMessage := 'Snapshot has unexpected trailing bytes';
        Exit(False);
      end;
      Result := True;
    finally
      MS.Free;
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

procedure ImportEngineSnapshot(Engine: TDbVolumeIndexEngine;
  const Data: TDbSnapshotRawData);
var
  A: TEngineSnapAccess;
  I, SlotLen, Mask, Slot: UInt32;
  J: Integer;
  StartOff, NextOff: UInt32;
  H: UInt64;
  Id: TDbFileId128;
  RawName: string;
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
    // ALWAYS issue a brand new ChangeLogEpochGuid on snapshot import/restart!
    A.FEpochGuid := EngineNewGuidCompact;
    A.FHeadSeq := 0;
    Inc(A.FGeneration);

    A.FObjCount := Data.ObjCount;
    A.FObjFileIdLo := Copy(Data.ObjFileIdLo, 0, A.FObjCount);
    A.FObjEndOfFile := Copy(Data.ObjEndOfFile, 0, A.FObjCount);
    A.FObjAllocSize := Copy(Data.ObjAllocSize, 0, A.FObjCount);
    A.FObjLastWriteUtc := Copy(Data.ObjLastWriteUtc, 0, A.FObjCount);
    A.FObjAttrs := Copy(Data.ObjAttrs, 0, A.FObjCount);
    A.FObjFlags := Copy(Data.ObjFlags, 0, A.FObjCount);
    A.FObjFirstEdge := Copy(Data.ObjFirstEdge, 0, A.FObjCount);
    A.FObjDirMetaIdx := Copy(Data.ObjDirMetaIdx, 0, A.FObjCount);

    A.FV3HiMap.Clear;
    for J := 0 to High(Data.V3HiObjIdx) do
      A.FV3HiMap.AddOrSetValue(Data.V3HiObjIdx[J], Data.V3HiVals[J]);

    A.FDirMetaCount := Data.DirMetaCount;
    A.FDirMetas := Copy(Data.DirMetas, 0, A.FDirMetaCount);

    A.FEdgeCount := Data.EdgeCount;
    A.FEdgeParentObj := Copy(Data.EdgeParentObj, 0, A.FEdgeCount);
    A.FEdgeChildObj := Copy(Data.EdgeChildObj, 0, A.FEdgeCount);
    A.FEdgeNameId := Copy(Data.EdgeNameId, 0, A.FEdgeCount);
    A.FEdgeNextSibling := Copy(Data.EdgeNextSibling, 0, A.FEdgeCount);
    A.FEdgeNextObjEdge := Copy(Data.EdgeNextObjEdge, 0, A.FEdgeCount);
    A.FEdgeState := Copy(Data.EdgeState, 0, A.FEdgeCount);

    A.FNameCount := Data.NameCount;
    A.FNameOffsets := Copy(Data.NameOffsets, 0, A.FNameCount + 1);
    A.FNameArena := Copy(Data.NameArena, 0, Length(Data.NameArena));
    A.FNameArenaLen := UInt32(Length(A.FNameArena));

    A.FSurrogateNames.Clear;
    for J := 0 to High(Data.SurrogateNameIds) do
      A.FSurrogateNames.AddOrSetValue(Data.SurrogateNameIds[J], Data.SurrogateTexts[J]);

    A.FFailedDirs.Clear;
    for J := 0 to High(Data.FailedDirs) do
      A.FFailedDirs.AddOrSetValue(Data.FailedDirs[J], 1);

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
    for I := 0 to A.FNameCount - 1 do
    begin
      StartOff := A.FNameOffsets[I];
      NextOff := A.FNameOffsets[I + 1];
      if (NextOff = StartOff) and A.FSurrogateNames.TryGetValue(I, RawName) then
        H := A.HashBytes(PByte(PWideChar(RawName)), Length(RawName) * 2) xor UInt64($55AA)
      else
      begin
        if NextOff > StartOff then
          H := A.HashBytes(@A.FNameArena[StartOff], Integer(NextOff - StartOff))
        else
          H := UInt64($CBF29CE484222325);
        RawName := A.GetNameLocked(I);
        A.FPinyinPool.AddName(I, RawName);
      end;
      Slot := UInt32(H) and A.FNameSlotMask;
      while A.FNameSlots[Slot] <> 0 do
        Slot := (Slot + 1) and A.FNameSlotMask;
      A.FNameSlots[Slot] := I + 1;
    end;
    if A.FFailedDirs.Count > 0 then
      A.FVolumeState := vsDegradedPartial
    else
      A.FVolumeState := vsReplayingUsn;
  finally
    A.UnlockExclusive;
  end;
end;

end.
