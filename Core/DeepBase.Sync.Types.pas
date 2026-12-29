unit DeepBase.Sync.Types;

{*******************************************************************************
  DeepBase.Sync.Types - Pure-RTL Contracts & Security Guards for Native Sync
  Zero Winapi.*, Vcl.*, FMX.*, FireDAC*, or Data.* dependency.
  Part of DeepBase self-developed LAN/private-network & chunked sync kernel.
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.JSON,
  DeepBase.FS.IndexContract;

const
  DB_SYNC_DEFAULT_CHUNK_SIZE = 1048576; // 1 MiB
  DB_SYNC_MIN_CHUNK_SIZE = 4096;        // 4 KiB
  DB_SYNC_MAX_CHUNK_SIZE = 16777216;    // 16 MiB
  DB_SYNC_STATE_FILENAME = '.dbsync.state.json';
  DB_SYNC_CKPT_FILENAME = '.dbsync.ckpt.json';
  DB_SYNC_CHUNK_DIRNAME = '.dbsync.chunks';
  DB_SYNC_PART_SUFFIX = '.dbsync.part';
  DB_SYNC_PROTO_MAGIC: array[0..3] of Byte = ($44, $42, $53, $59); // 'DBSY'
  DB_SYNC_PROTO_VERSION = 1;
  DB_SYNC_PBKDF2_ITERATIONS = 100000;
  DB_SYNC_MAX_FRAME_BYTES = 33554432;   // 32 MiB hard frame ceiling

type
  EDbSyncException = class(Exception);
  EDbSyncSecurityException = class(EDbSyncException);
  EDbSyncAuthException = class(EDbSyncSecurityException);

  TDbSyncMode = (
    smOneWayMirror,
    smTwoWayControlled
  );

  TDbSyncConflictPolicy = (
    scpKeepBothConflictCopy,
    scpPreferNewerMtime,
    scpPreferSource
  );

  TDbSyncChunkInfo = record
    Index: Integer;
    Offset: Int64;
    Size: Integer;
    Sha256Hex: string;
    function ToJsonObject: TJSONObject;
    class function FromJsonObject(AObj: TJSONObject): TDbSyncChunkInfo; static;
  end;

  TDbSyncFileEntry = record
    RelPath: string;
    Size: Int64;
    MtimeUtcMs: Int64;
    ChangeTime100ns: Int64;
    FileId: TDbFileId128;
    WholeSha256: string;
    Chunks: TArray<TDbSyncChunkInfo>;
    Deleted: Boolean;
    function ToJsonObject: TJSONObject;
    class function FromJsonObject(AObj: TJSONObject): TDbSyncFileEntry; static;
  end;

  TDbSyncActionKind = (
    sakNoOp,
    sakUploadFile,
    sakDownloadFile,
    sakLocalRenameMove,
    sakRemoteRenameMove,
    sakDeleteLocal,
    sakDeleteRemote,
    sakConflictCopy
  );

  TDbSyncPlanItem = record
    Kind: TDbSyncActionKind;
    RelPath: string;
    OldRelPath: string;
    ConflictRelPath: string;
    SourceEntry: TDbSyncFileEntry;
    TargetEntry: TDbSyncFileEntry;
  end;

  TDbSyncStats = record
    FilesScanned: Integer;
    FilesUploaded: Integer;
    FilesDownloaded: Integer;
    FilesRenamedMoved: Integer;
    FilesDeleted: Integer;
    ConflictsCreated: Integer;
    ChunksUploaded: Integer;
    ChunksDownloaded: Integer;
    ChunksSkippedByResume: Integer;
    BytesUploaded: Int64;
    BytesDownloaded: Int64;
    procedure Reset;
  end;

  /// <summary>Abstract transport for local-folder, LAN-encrypted, or future cloud sync.</summary>
  IDbSyncTransport = interface
    ['{9E4C7A21-3B58-4D6F-A2E8-7C1D4F9B8203}']
    function ListRemoteEntries: TArray<TDbSyncFileEntry>;
    function HasChunk(const ASha256Hex: string): Boolean;
    procedure PutChunk(const ASha256Hex: string; const AData: TBytes);
    function GetChunk(const ASha256Hex: string): TBytes;
    procedure CommitRemoteFile(const AEntry: TDbSyncFileEntry;
      const AOldRelPathToMove: string = '');
    function RenameRemoteFile(const AOldRelPath, ANewRelPath: string): Boolean;
    procedure DeleteRemoteFile(const ARelPath: string);
  end;

function IsAllowedPrivateSyncHost(const AHostOrIp: string): Boolean;
function NormalizeSafeRelativeSyncPath(const ARelPath: string; out ANorm: string): Boolean;
function IsSafeRelativeSyncPath(const ARelPath: string): Boolean;
function IsValidSha256Hex(const AHex: string): Boolean;
function ConstantTimeBytesEqual(const A, B: TBytes): Boolean;
function BuildSyncConflictCopyPath(const ARelPath: string; AUtcNow: TDateTime;
  const AGuid8: string): string;
function SyncEntriesArrayToJson(const AEntries: TArray<TDbSyncFileEntry>): TJSONArray;
function SyncEntriesArrayFromJson(AArr: TJSONArray): TArray<TDbSyncFileEntry>;

implementation

function ParseStrictIPv4Octets(const AAddr: string; out B0, B1, B2, B3: Byte): Boolean;
var
  LParts: TArray<string>;
  I, LVal, J: Integer;
  LP: string;
begin
  B0 := 0; B1 := 0; B2 := 0; B3 := 0;
  LParts := AAddr.Split(['.']);
  if Length(LParts) <> 4 then Exit(False);
  for I := 0 to 3 do
  begin
    LP := LParts[I];
    if (LP = '') or (Length(LP) > 3) then Exit(False);
    if (Length(LP) > 1) and (LP[1] = '0') then Exit(False); // reject octal ambiguity
    for J := 1 to Length(LP) do
      if not CharInSet(LP[J], ['0'..'9']) then Exit(False);
    if (not TryStrToInt(LP, LVal)) or (LVal < 0) or (LVal > 255) then Exit(False);
    case I of
      0: B0 := LVal;
      1: B1 := LVal;
      2: B2 := LVal;
      3: B3 := LVal;
    end;
  end;
  Result := True;
end;

function ParseFirstIPv6Hextet(const AAddr: string; out H0: Word): Boolean;
var
  LColon: Integer;
  LSeg: string;
  LVal: Integer;
begin
  H0 := 0;
  if not AAddr.Contains(':') then Exit(False);
  LColon := Pos(':', AAddr);
  if LColon <= 1 then Exit(False);
  LSeg := Copy(AAddr, 1, LColon - 1);
  if (Length(LSeg) < 1) or (Length(LSeg) > 4) then Exit(False);
  if (not TryStrToInt('$' + LSeg, LVal)) or (LVal < 0) or (LVal > $FFFF) then
    Exit(False);
  H0 := Word(LVal);
  Result := True;
end;

function IsAllowedPrivateSyncHost(const AHostOrIp: string): Boolean;
var
  LHost: string;
  LZoneIdx: Integer;
  B0, B1, B2, B3: Byte;
  H0: Word;
begin
  // Fail-closed: only loopback, RFC1918, link-local, CGNAT/Tailscale, IPv6 ULA/link-local.
  LHost := LowerCase(Trim(AHostOrIp));
  if LHost = '' then Exit(False);

  if (Length(LHost) > 2) and LHost.StartsWith('[') and LHost.EndsWith(']') then
    LHost := Copy(LHost, 2, Length(LHost) - 2);
  LZoneIdx := Pos('%', LHost);
  if LZoneIdx > 0 then
    LHost := Copy(LHost, 1, LZoneIdx - 1);
  if LHost = '' then Exit(False);

  if LHost = 'localhost' then Exit(True);

  if ParseStrictIPv4Octets(LHost, B0, B1, B2, B3) then
  begin
    if B0 = 127 then Exit(True);                                  // 127.0.0.0/8 loopback
    if B0 = 10 then Exit(True);                                   // 10.0.0.0/8 RFC1918
    if (B0 = 172) and (B1 >= 16) and (B1 <= 31) then Exit(True);  // 172.16.0.0/12 RFC1918
    if (B0 = 192) and (B1 = 168) then Exit(True);                 // 192.168.0.0/16 RFC1918
    if (B0 = 169) and (B1 = 254) then Exit(True);                 // 169.254.0.0/16 link-local
    if (B0 = 100) and (B1 >= 64) and (B1 <= 127) then Exit(True); // 100.64.0.0/10 CGNAT/Tailscale
    Exit(False);
  end;

  // IPv6 checks (reject IPv4-mapped addresses, multicast, global unicast, unspecified ::)
  if LHost.Contains('.') then Exit(False);
  if (LHost = '::1') or (LHost = '0:0:0:0:0:0:0:1') then Exit(True);
  if ParseFirstIPv6Hextet(LHost, H0) then
  begin
    if (H0 >= $FC00) and (H0 <= $FDFF) then Exit(True); // fc00::/7 ULA
    if (H0 >= $FE80) and (H0 <= $FEBF) then Exit(True); // fe80::/10 link-local
  end;
  Result := False;
end;

function IsReservedWin32DeviceName(const ASegment: string): Boolean;
var
  LDotPos: Integer;
  LBase: string;
begin
  LDotPos := Pos('.', ASegment);
  if LDotPos > 0 then
    LBase := UpperCase(Copy(ASegment, 1, LDotPos - 1))
  else
    LBase := UpperCase(ASegment);

  Result := (LBase = 'CON') or (LBase = 'PRN') or (LBase = 'AUX') or (LBase = 'NUL') or
            (LBase = 'COM1') or (LBase = 'COM2') or (LBase = 'COM3') or
            (LBase = 'COM4') or (LBase = 'COM5') or (LBase = 'COM6') or
            (LBase = 'COM7') or (LBase = 'COM8') or (LBase = 'COM9') or
            (LBase = 'LPT1') or (LBase = 'LPT2') or (LBase = 'LPT3') or
            (LBase = 'LPT4') or (LBase = 'LPT5') or (LBase = 'LPT6') or
            (LBase = 'LPT7') or (LBase = 'LPT8') or (LBase = 'LPT9');
end;

function NormalizeSafeRelativeSyncPath(const ARelPath: string; out ANorm: string): Boolean;
var
  LWork: string;
  LSegs: TArray<string>;
  LSeg: string;
  C: Char;
begin
  ANorm := '';
  if ARelPath = '' then Exit(False);

  LWork := StringReplace(ARelPath, '\', '/', [rfReplaceAll]);
  if LWork.StartsWith('/') or LWork.EndsWith('/') then Exit(False);

  for C in LWork do
    if (Ord(C) < 32) or CharInSet(C, [':', '*', '?', '"', '<', '>', '|']) then
      Exit(False);

  LSegs := LWork.Split(['/']);
  if Length(LSegs) = 0 then Exit(False);

  for LSeg in LSegs do
  begin
    if (LSeg = '') or (LSeg = '.') or (LSeg = '..') then Exit(False);
    if LSeg.EndsWith('.') or LSeg.EndsWith(' ') then Exit(False);
    if LowerCase(LSeg).StartsWith('.dbsync.') then Exit(False);
    if IsReservedWin32DeviceName(LSeg) then Exit(False);
  end;

  ANorm := LWork;
  Result := True;
end;

function IsSafeRelativeSyncPath(const ARelPath: string): Boolean;
var
  LNorm: string;
begin
  Result := NormalizeSafeRelativeSyncPath(ARelPath, LNorm);
end;

function IsValidSha256Hex(const AHex: string): Boolean;
var
  C: Char;
begin
  if Length(AHex) <> 64 then Exit(False);
  for C in AHex do
    if not CharInSet(C, ['0'..'9', 'a'..'f', 'A'..'F']) then
      Exit(False);
  Result := True;
end;

function ConstantTimeBytesEqual(const A, B: TBytes): Boolean;
var
  I, LDiff: Integer;
begin
  if Length(A) <> Length(B) then Exit(False);
  LDiff := 0;
  for I := 0 to High(A) do
    LDiff := LDiff or (A[I] xor B[I]);
  Result := LDiff = 0;
end;

function BuildSyncConflictCopyPath(const ARelPath: string; AUtcNow: TDateTime;
  const AGuid8: string): string;
var
  LNorm, LDir, LFile, LExt, LStem, LStamp, LShortId: string;
  LSlash, LDot: Integer;
begin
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
  LStamp := FormatDateTime('yyyymmdd-hhnnss', AUtcNow);
  LShortId := LowerCase(Copy(AGuid8, 1, 8));
  if LShortId = '' then LShortId := '00000000';
  Result := LDir + LStem + '.conflict-' + LStamp + '-' + LShortId + LExt;
end;

{ TDbSyncChunkInfo }

function TDbSyncChunkInfo.ToJsonObject: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('index', TJSONNumber.Create(Index));
  Result.AddPair('offset', TJSONNumber.Create(Offset));
  Result.AddPair('size', TJSONNumber.Create(Size));
  Result.AddPair('sha256', LowerCase(Sha256Hex));
end;

class function TDbSyncChunkInfo.FromJsonObject(AObj: TJSONObject): TDbSyncChunkInfo;
begin
  Result := Default(TDbSyncChunkInfo);
  if AObj = nil then Exit;
  Result.Index := AObj.GetValue<Integer>('index', 0);
  Result.Offset := AObj.GetValue<Int64>('offset', 0);
  Result.Size := AObj.GetValue<Integer>('size', 0);
  Result.Sha256Hex := LowerCase(AObj.GetValue<string>('sha256', ''));
end;

{ TDbSyncFileEntry }

function TDbSyncFileEntry.ToJsonObject: TJSONObject;
var
  LArr: TJSONArray;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.AddPair('relPath', RelPath);
  Result.AddPair('size', TJSONNumber.Create(Size));
  Result.AddPair('mtimeUtcMs', TJSONNumber.Create(MtimeUtcMs));
  Result.AddPair('changeTime100ns', TJSONNumber.Create(ChangeTime100ns));
  Result.AddPair('fileId', FileId.ToHex);
  Result.AddPair('sha256', LowerCase(WholeSha256));
  Result.AddPair('deleted', TJSONBool.Create(Deleted));
  LArr := TJSONArray.Create;
  for I := 0 to High(Chunks) do
    LArr.AddElement(Chunks[I].ToJsonObject);
  Result.AddPair('chunks', LArr);
end;

class function TDbSyncFileEntry.FromJsonObject(AObj: TJSONObject): TDbSyncFileEntry;
var
  LArr: TJSONArray;
  I: Integer;
  LIdHex: string;
begin
  Result := Default(TDbSyncFileEntry);
  if AObj = nil then Exit;
  Result.RelPath := AObj.GetValue<string>('relPath', '');
  Result.Size := AObj.GetValue<Int64>('size', 0);
  Result.MtimeUtcMs := AObj.GetValue<Int64>('mtimeUtcMs', 0);
  Result.ChangeTime100ns := AObj.GetValue<Int64>('changeTime100ns', 0);
  LIdHex := AObj.GetValue<string>('fileId', '');
  if not TDbFileId128.TryParseHex(LIdHex, Result.FileId) then
    Result.FileId := TDbFileId128.Zero;
  Result.WholeSha256 := LowerCase(AObj.GetValue<string>('sha256', ''));
  Result.Deleted := AObj.GetValue<Boolean>('deleted', False);
  if AObj.TryGetValue<TJSONArray>('chunks', LArr) then
  begin
    SetLength(Result.Chunks, LArr.Count);
    for I := 0 to LArr.Count - 1 do
      Result.Chunks[I] := TDbSyncChunkInfo.FromJsonObject(LArr.Items[I] as TJSONObject);
  end;
end;

{ TDbSyncStats }

procedure TDbSyncStats.Reset;
begin
  Self := Default(TDbSyncStats);
end;

function SyncEntriesArrayToJson(const AEntries: TArray<TDbSyncFileEntry>): TJSONArray;
var
  I: Integer;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(AEntries) do
    Result.AddElement(AEntries[I].ToJsonObject);
end;

function SyncEntriesArrayFromJson(AArr: TJSONArray): TArray<TDbSyncFileEntry>;
var
  I: Integer;
begin
  if AArr = nil then
  begin
    SetLength(Result, 0);
    Exit;
  end;
  SetLength(Result, AArr.Count);
  for I := 0 to AArr.Count - 1 do
    Result[I] := TDbSyncFileEntry.FromJsonObject(AArr.Items[I] as TJSONObject);
end;

end.
