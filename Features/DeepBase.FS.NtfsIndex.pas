unit DeepBase.FS.NtfsIndex;

{ ============================================================================
  DeepBase.FS.NtfsIndex - NTFS Dual-Watermark USN & Batch Directory Primitives

  Contract (WO-DEEPBASE-L1-WP8 V3.1 Sec 3.1):
    - Injectable INtfsVolumeBackend enables pure headless synthetic testing.
    - Supports USN_RECORD_V2 (64-bit FRN preserving 16-bit sequence number)
      and USN_RECORD_V3 (lossless 128-bit FILE_ID_128).
    - Batch hydration uses FileIdExtdDirectoryInfo with
      FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT (never crosses
      reparse points) and lowers thread/IO priority (THREAD_MODE_BACKGROUND_BEGIN
      / IoPriorityHintLow).
    - Multi-hardlink conflicts ALWAYS reconcile via OpenFileById (never
      last-directory-thread-wins).
    - Continuity invariant: JournalID unchanged AND
      max(FirstUsn, LowestValidUsn) <= ReplayStart <= NextUsn.
    - Long-open writes enqueue into bounded TDbDirtyMetaQueue with 2s->10s->30s
      backoff until USN_REASON_CLOSE or explicit degradation (crMetadataDirty).
    - Never reads cloud placeholder file contents and never alters journal size.
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Generics.Collections,
  Winapi.Windows,
  DeepBase.FS.IndexContract;

const
  DB_FSCTL_QUERY_USN_JOURNAL = $000900F4;
  DB_FSCTL_ENUM_USN_DATA = $000900B3;
  DB_FSCTL_READ_USN_JOURNAL = $000900BB;

  DB_USN_REASON_DATA_OVERWRITE = $00000001;
  DB_USN_REASON_DATA_EXTEND = $00000002;
  DB_USN_REASON_DATA_TRUNCATION = $00000004;
  DB_USN_REASON_BASIC_INFO_CHANGE = $00008000;
  DB_USN_REASON_HARD_LINK_CHANGE = $00010000;
  DB_USN_REASON_FILE_CREATE = $00000100;
  DB_USN_REASON_FILE_DELETE = $00000200;
  DB_USN_REASON_RENAME_OLD_NAME = $00001000;
  DB_USN_REASON_RENAME_NEW_NAME = $00002000;
  DB_USN_REASON_SECURITY_CHANGE = $00000800;
  DB_USN_REASON_REPARSE_POINT_CHANGE = $00100000;
  DB_USN_REASON_CLOSE = $80000000;

  DB_USN_WATCH_MASK =
    DB_USN_REASON_DATA_OVERWRITE or
    DB_USN_REASON_DATA_EXTEND or
    DB_USN_REASON_DATA_TRUNCATION or
    DB_USN_REASON_BASIC_INFO_CHANGE or
    DB_USN_REASON_HARD_LINK_CHANGE or
    DB_USN_REASON_FILE_CREATE or
    DB_USN_REASON_FILE_DELETE or
    DB_USN_REASON_RENAME_OLD_NAME or
    DB_USN_REASON_RENAME_NEW_NAME or
    DB_USN_REASON_SECURITY_CHANGE or
    DB_USN_REASON_REPARSE_POINT_CHANGE or
    DB_USN_REASON_CLOSE;

  DB_FILE_ATTRIBUTE_OFFLINE = $00001000;
  DB_FILE_ATTRIBUTE_RECALL_ON_OPEN = $00040000;
  DB_FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS = $00400000;
  DB_FILE_FLAG_OPEN_REPARSE_POINT = $00200000;
  DB_ERROR_JOURNAL_ENTRY_DELETED = 1181;
  DB_ERROR_JOURNAL_NOT_ACTIVE = 1179;

type
  TDbUsnJournalInfo = record
    VolumeGuid: string;
    VolumeSerial: UInt64;
    JournalId: UInt64;
    FirstUsn: Int64;
    NextUsn: Int64;
    LowestValidUsn: Int64;
  end;

  TDbUsnRecord = record
    MajorVersion: Word;
    MinorVersion: Word;
    FileId: TDbFileId128;
    ParentFileId: TDbFileId128;
    Usn: Int64;
    TimeStampUtc: UInt64;
    Reason: DWORD;
    FileAttributes: DWORD;
    FileName: string;
    function IsDirectory: Boolean;
    function IsReparsePoint: Boolean;
    function IsCloudPlaceholder: Boolean;
  end;

  TDbNtfsDirEntry = record
    FileId: TDbFileId128;
    Name: string;
    FileAttributes: DWORD;
    ReparseTag: DWORD;
    EndOfFile: UInt64;
    AllocationSize: UInt64;
    LastWriteTimeUtc: UInt64;
    function IsDirectory: Boolean;
    function IsReparsePoint: Boolean;
    function IsCloudPlaceholder: Boolean;
  end;

  TDbNtfsAuthoritativeMeta = record
    FileAttributes: DWORD;
    EndOfFile: UInt64;
    AllocationSize: UInt64;
    LastWriteTimeUtc: UInt64;
    NumberOfLinks: DWORD;
  end;

  TDbUsnParseResult = record
    Ok: Boolean;
    NextStartUsn: Int64;
    Records: TArray<TDbUsnRecord>;
    Win32Error: DWORD;
    ErrorMessage: string;
  end;

  TDbEnumUsnResult = record
    Ok: Boolean;
    NextStartFrn: UInt64;
    EndOfData: Boolean;
    Records: TArray<TDbUsnRecord>;
    Win32Error: DWORD;
    ErrorMessage: string;
  end;

  INtfsVolumeBackend = interface
    ['{C1F4D2A8-5902-4B73-9C81-2E64A903DF07}']
    function QueryUsnJournal(out Info: TDbUsnJournalInfo;
      out Win32Error: DWORD; out ErrorMessage: string): Boolean;
    function EnumUsnData(StartFrn: UInt64; MaxUsn: Int64): TDbEnumUsnResult;
    function ReadUsnJournal(JournalId: UInt64; StartUsn: Int64;
      ReasonMask: DWORD; TimeoutMs: Cardinal): TDbUsnParseResult;
    function EnumDirectoryExtd(const DirPath: string;
      out Entries: TArray<TDbNtfsDirEntry>; out Win32Error: DWORD): Boolean;
    function QueryAuthoritativeMetaById(const FileId: TDbFileId128;
      out Meta: TDbNtfsAuthoritativeMeta; out Win32Error: DWORD): Boolean;
  end;

  // Real Win32 NTFS volume backend (requires backup/admin privilege for USN/OpenFileById).
  TWin32NtfsVolumeBackend = class(TInterfacedObject, INtfsVolumeBackend)
  private
    FVolumeRoot: string;
    FVolumeGuid: string;
    FVolumeSerial: UInt64;
    FVolumeHandle: THandle;
    function EnsureVolumeOpen(out Win32Error: DWORD): Boolean;
  public
    constructor Create(const AVolumeRoot: string);
    destructor Destroy; override;
    function QueryUsnJournal(out Info: TDbUsnJournalInfo;
      out Win32Error: DWORD; out ErrorMessage: string): Boolean;
    function EnumUsnData(StartFrn: UInt64; MaxUsn: Int64): TDbEnumUsnResult;
    function ReadUsnJournal(JournalId: UInt64; StartUsn: Int64;
      ReasonMask: DWORD; TimeoutMs: Cardinal): TDbUsnParseResult;
    function EnumDirectoryExtd(const DirPath: string;
      out Entries: TArray<TDbNtfsDirEntry>; out Win32Error: DWORD): Boolean;
    function QueryAuthoritativeMetaById(const FileId: TDbFileId128;
      out Meta: TDbNtfsAuthoritativeMeta; out Win32Error: DWORD): Boolean;
  end;

  // Bounded periodic re-stat queue for long-open writes without USN_REASON_CLOSE.
  TDbDirtyMetaEntry = record
    FileId: TDbFileId128;
    NextCheckTick: UInt64;
    BackoffStage: Byte; // 0->2s, 1->10s, 2->30s
  end;

  TDbDirtyMetaQueue = class
  private
    FMaxEntries: Integer;
    FEntries: TDictionary<TDbFileId128, TDbDirtyMetaEntry>;
    FOverflowed: Boolean;
  public
    constructor Create(AMaxEntries: Integer = 16384);
    destructor Destroy; override;
    procedure Clear;
    procedure MarkDirty(const FileId: TDbFileId128; NowTick: UInt64);
    procedure ClearDirty(const FileId: TDbFileId128);
    function PopDue(NowTick: UInt64; MaxBatch: Integer): TArray<TDbFileId128>;
    function Count: Integer;
    property Overflowed: Boolean read FOverflowed;
    property MaxEntries: Integer read FMaxEntries;
  end;

function IsCloudPlaceholderAttrs(Attrs: DWORD): Boolean;
function IsUsnWriteReasonWithoutClose(Reason: DWORD): Boolean;
function CheckUsnContinuity(const Live: TDbUsnJournalInfo;
  ExpectedJournalId: UInt64; ReplayStartUsn: Int64;
  out FailReason: string): Boolean;
function ParseUsnRecordBuffer(Buf: PByte; BufBytes: DWORD; HasLeadingUsn8: Boolean;
  out LeadingUsn: Int64; out Records: TArray<TDbUsnRecord>;
  out ErrorMessage: string): Boolean;
function MetaEntriesConflict(const A, B: TDbNtfsAuthoritativeMeta): Boolean;
function ResolveHardlinkMeta(const Backend: INtfsVolumeBackend;
  const FileId: TDbFileId128; ObservedEdgeCount: Integer;
  const CandidateA, CandidateB: TDbNtfsAuthoritativeMeta;
  out Resolved: TDbNtfsAuthoritativeMeta; out UsedOpenById: Boolean;
  out Win32Error: DWORD): Boolean;
procedure SetLowIoPriorityForCurrentThread;
function ChooseHydrationWorkers(IsSsd, QueueBusy: Boolean): Integer;

implementation

const
  CFileIdExtdDirInfoClass = 19;
  CFileBasicInfoClass = 0;
  CFileStandardInfoClass = 1;
  CFileIoPriorityHintInfoClass = 12;
  CIoPriorityHintLow = 1;
  CThreadModeBackgroundBegin = $00010000;
  CExtendedFileIdType = 2;
  CFileIdType = 0;
  CMinUsnV2Len = 60;
  CMinUsnV3Len = 76;
  CBackoffMs: array[0..2] of Cardinal = (2000, 10000, 30000);

type
  TUsnJournalDataV1 = packed record
    UsnJournalID: UInt64;
    FirstUsn: Int64;
    NextUsn: Int64;
    LowestValidUsn: Int64;
    MaxUsn: Int64;
    MaximumSize: UInt64;
    AllocationDelta: UInt64;
    MinSupportedMajorVersion: Word;
    MaxSupportedMajorVersion: Word;
    Reserved: DWORD;
  end;

  TMftEnumDataV1 = packed record
    StartFileReferenceNumber: UInt64;
    LowUsn: Int64;
    HighUsn: Int64;
    MinMajorVersion: Word;
    MaxMajorVersion: Word;
    Reserved: DWORD;
  end;

  TReadUsnJournalDataV1 = packed record
    StartUsn: Int64;
    ReasonMask: DWORD;
    ReturnOnlyOnClose: DWORD;
    Timeout: UInt64;
    BytesToWaitFor: UInt64;
    UsnJournalID: UInt64;
    MinMajorVersion: Word;
    MaxMajorVersion: Word;
    Reserved: DWORD;
  end;

  PFileIdDescriptor = ^TFileIdDescriptor;
  TFileIdDescriptor = record
    dwSize: DWORD;
    IdType: DWORD;
    FileId: TDbFileId128;
  end;

  TFileBasicInfoRec = record
    CreationTime: Int64;
    LastAccessTime: Int64;
    LastWriteTime: Int64;
    ChangeTime: Int64;
    FileAttributes: DWORD;
    Reserved: DWORD;
  end;

  TFileStandardInfoRec = record
    AllocationSize: Int64;
    EndOfFile: Int64;
    NumberOfLinks: DWORD;
    DeletePending: ByteBool;
    Directory: ByteBool;
    Reserved: Word;
  end;

  TFileIoPriorityHintRec = record
    PriorityHint: DWORD;
  end;

function GetFileInformationByHandleEx(hFile: THandle;
  FileInformationClass: DWORD; lpFileInformation: Pointer;
  dwBufferSize: DWORD): BOOL; stdcall;
  external 'kernel32.dll' name 'GetFileInformationByHandleEx';

function SetFileInformationByHandle(hFile: THandle;
  FileInformationClass: DWORD; lpFileInformation: Pointer;
  dwBufferSize: DWORD): BOOL; stdcall;
  external 'kernel32.dll' name 'SetFileInformationByHandle';

function OpenFileById(hVolumeHint: THandle; lpFileId: PFileIdDescriptor;
  dwDesiredAccess, dwShareMode: DWORD; lpSecurityAttributes: PSecurityAttributes;
  dwFlagsAndAttributes: DWORD): THandle; stdcall;
  external 'kernel32.dll' name 'OpenFileById';

function GetVolumeNameForVolumeMountPointW(lpszVolumeMountPoint: LPCWSTR;
  lpszVolumeName: LPWSTR; cchBufferLength: DWORD): BOOL; stdcall;
  external 'kernel32.dll' name 'GetVolumeNameForVolumeMountPointW';

{ Helpers }

function IsCloudPlaceholderAttrs(Attrs: DWORD): Boolean;
begin
  Result := (Attrs and (DB_FILE_ATTRIBUTE_OFFLINE or
    DB_FILE_ATTRIBUTE_RECALL_ON_OPEN or
    DB_FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS)) <> 0;
end;

function IsUsnWriteReasonWithoutClose(Reason: DWORD): Boolean;
const
  CWriteBits = DB_USN_REASON_DATA_OVERWRITE or DB_USN_REASON_DATA_EXTEND or
    DB_USN_REASON_DATA_TRUNCATION;
begin
  Result := ((Reason and CWriteBits) <> 0) and ((Reason and DB_USN_REASON_CLOSE) = 0);
end;

function TDbUsnRecord.IsDirectory: Boolean;
begin
  Result := (FileAttributes and FILE_ATTRIBUTE_DIRECTORY) <> 0;
end;

function TDbUsnRecord.IsReparsePoint: Boolean;
begin
  Result := (FileAttributes and FILE_ATTRIBUTE_REPARSE_POINT) <> 0;
end;

function TDbUsnRecord.IsCloudPlaceholder: Boolean;
begin
  Result := IsCloudPlaceholderAttrs(FileAttributes);
end;

function TDbNtfsDirEntry.IsDirectory: Boolean;
begin
  Result := (FileAttributes and FILE_ATTRIBUTE_DIRECTORY) <> 0;
end;

function TDbNtfsDirEntry.IsReparsePoint: Boolean;
begin
  Result := (FileAttributes and FILE_ATTRIBUTE_REPARSE_POINT) <> 0;
end;

function TDbNtfsDirEntry.IsCloudPlaceholder: Boolean;
begin
  Result := IsCloudPlaceholderAttrs(FileAttributes);
end;

function CheckUsnContinuity(const Live: TDbUsnJournalInfo;
  ExpectedJournalId: UInt64; ReplayStartUsn: Int64;
  out FailReason: string): Boolean;
var
  LowerBound: Int64;
begin
  FailReason := '';
  if Live.JournalId <> ExpectedJournalId then
  begin
    FailReason := Format('JournalID changed (%u -> %u)', [ExpectedJournalId, Live.JournalId]);
    Exit(False);
  end;
  // V3.1 R2-P0-04: use max(FirstUsn, LowestValidUsn) because wrapped journals
  // can have LowestValidUsn < FirstUsn or vice versa depending on compaction.
  LowerBound := Live.FirstUsn;
  if Live.LowestValidUsn > LowerBound then
    LowerBound := Live.LowestValidUsn;
  if ReplayStartUsn < LowerBound then
  begin
    FailReason := Format('ReplayStartUsn %d below lower bound %d (First=%d Lowest=%d)',
      [ReplayStartUsn, LowerBound, Live.FirstUsn, Live.LowestValidUsn]);
    Exit(False);
  end;
  if ReplayStartUsn > Live.NextUsn then
  begin
    FailReason := Format('ReplayStartUsn %d ahead of NextUsn %d',
      [ReplayStartUsn, Live.NextUsn]);
    Exit(False);
  end;
  Result := True;
end;

function ParseUsnRecordBuffer(Buf: PByte; BufBytes: DWORD; HasLeadingUsn8: Boolean;
  out LeadingUsn: Int64; out Records: TArray<TDbUsnRecord>;
  out ErrorMessage: string): Boolean;
var
  Off, RecLen, NameLen, NameOff: DWORD;
  MajVer, MinVer: Word;
  P: PByte;
  Rec: TDbUsnRecord;
  Count: Integer;
  TimeRaw: Int64;
begin
  LeadingUsn := 0;
  Records := nil;
  ErrorMessage := '';
  Off := 0;
  if HasLeadingUsn8 then
  begin
    if BufBytes < 8 then
    begin
      ErrorMessage := 'USN buffer truncated before 8-byte continuation header';
      Exit(False);
    end;
    Move(Buf^, LeadingUsn, 8);
    Off := 8;
  end;

  Count := 0;
  SetLength(Records, 64);
  while Off < BufBytes do
  begin
    if BufBytes - Off < 8 then
    begin
      ErrorMessage := Format('USN record truncated at offset %u', [Off]);
      Records := nil;
      Exit(False);
    end;
    P := Buf + Off;
    Move(P^, RecLen, 4);
    Move((P + 4)^, MajVer, 2);
    Move((P + 6)^, MinVer, 2);
    if (RecLen = 0) or (RecLen > BufBytes - Off) then
    begin
      ErrorMessage := Format('Invalid USN RecordLength %u at offset %u (remaining %u)',
        [RecLen, Off, BufBytes - Off]);
      Records := nil;
      Exit(False);
    end;

    Rec := System.Default(TDbUsnRecord);
    Rec.MajorVersion := MajVer;
    Rec.MinorVersion := MinVer;
    if MajVer = 2 then
    begin
      if RecLen < CMinUsnV2Len then
      begin
        ErrorMessage := Format('Truncated USN_RECORD_V2 (%u < %u)', [RecLen, CMinUsnV2Len]);
        Records := nil;
        Exit(False);
      end;
      // Preserve full 64-bit FRN including top 16-bit sequence number.
      Move((P + 8)^, Rec.FileId.Lo, 8);
      Rec.FileId.Hi := 0;
      Move((P + 16)^, Rec.ParentFileId.Lo, 8);
      Rec.ParentFileId.Hi := 0;
      Move((P + 24)^, Rec.Usn, 8);
      Move((P + 32)^, TimeRaw, 8);
      Rec.TimeStampUtc := UInt64(TimeRaw);
      Move((P + 40)^, Rec.Reason, 4);
      Move((P + 52)^, Rec.FileAttributes, 4);
      NameLen := PWord(P + 56)^;
      NameOff := PWord(P + 58)^;
    end
    else if MajVer = 3 then
    begin
      if RecLen < CMinUsnV3Len then
      begin
        ErrorMessage := Format('Truncated USN_RECORD_V3 (%u < %u)', [RecLen, CMinUsnV3Len]);
        Records := nil;
        Exit(False);
      end;
      Move((P + 8)^, Rec.FileId, 16);
      Move((P + 24)^, Rec.ParentFileId, 16);
      Move((P + 40)^, Rec.Usn, 8);
      Move((P + 48)^, TimeRaw, 8);
      Rec.TimeStampUtc := UInt64(TimeRaw);
      Move((P + 56)^, Rec.Reason, 4);
      Move((P + 68)^, Rec.FileAttributes, 4);
      NameLen := PWord(P + 72)^;
      NameOff := PWord(P + 74)^;
    end
    else
    begin
      ErrorMessage := Format('Unsupported USN record MajorVersion %u', [MajVer]);
      Records := nil;
      Exit(False);
    end;

    if ((NameLen and 1) <> 0) or (NameOff > RecLen) or (NameLen > RecLen - NameOff) then
    begin
      ErrorMessage := Format('USN record filename bounds overflow (off=%u len=%u rec=%u)',
        [NameOff, NameLen, RecLen]);
      Records := nil;
      Exit(False);
    end;
    if NameLen > 0 then
      SetString(Rec.FileName, PWideChar(P + NameOff), Integer(NameLen div 2));

    if Count >= Length(Records) then
      SetLength(Records, Length(Records) * 2);
    Records[Count] := Rec;
    Inc(Count);
    Inc(Off, RecLen);
  end;
  SetLength(Records, Count);
  Result := True;
end;

function MetaEntriesConflict(const A, B: TDbNtfsAuthoritativeMeta): Boolean;
begin
  Result := (A.EndOfFile <> B.EndOfFile) or
    (A.AllocationSize <> B.AllocationSize) or
    (A.LastWriteTimeUtc <> B.LastWriteTimeUtc);
end;

function ResolveHardlinkMeta(const Backend: INtfsVolumeBackend;
  const FileId: TDbFileId128; ObservedEdgeCount: Integer;
  const CandidateA, CandidateB: TDbNtfsAuthoritativeMeta;
  out Resolved: TDbNtfsAuthoritativeMeta; out UsedOpenById: Boolean;
  out Win32Error: DWORD): Boolean;
begin
  UsedOpenById := False;
  Win32Error := ERROR_SUCCESS;
  // Multi-hardlink entries in NTFS may carry stale cached size/mtime; always
  // query authoritative metadata via OpenFileById when >1 edge or conflicting.
  if (ObservedEdgeCount > 1) or MetaEntriesConflict(CandidateA, CandidateB) then
  begin
    UsedOpenById := True;
    if Backend = nil then
    begin
      Win32Error := ERROR_INVALID_PARAMETER;
      Resolved := System.Default(TDbNtfsAuthoritativeMeta);
      Exit(False);
    end;
    Exit(Backend.QueryAuthoritativeMetaById(FileId, Resolved, Win32Error));
  end;
  Resolved := CandidateB;
  Result := True;
end;

procedure SetLowIoPriorityForCurrentThread;
begin
  SetThreadPriority(GetCurrentThread, CThreadModeBackgroundBegin);
end;

function ChooseHydrationWorkers(IsSsd, QueueBusy: Boolean): Integer;
begin
  if (not IsSsd) or QueueBusy then
    Result := 1
  else
    Result := 4;
end;

{ TDbDirtyMetaQueue }

constructor TDbDirtyMetaQueue.Create(AMaxEntries: Integer);
begin
  inherited Create;
  if AMaxEntries < 1 then
    AMaxEntries := 1;
  FMaxEntries := AMaxEntries;
  FEntries := TDictionary<TDbFileId128, TDbDirtyMetaEntry>.Create;
end;

destructor TDbDirtyMetaQueue.Destroy;
begin
  FEntries.Free;
  inherited Destroy;
end;

procedure TDbDirtyMetaQueue.Clear;
begin
  FEntries.Clear;
  FOverflowed := False;
end;

function TDbDirtyMetaQueue.Count: Integer;
begin
  Result := FEntries.Count;
end;

procedure TDbDirtyMetaQueue.MarkDirty(const FileId: TDbFileId128; NowTick: UInt64);
var
  Entry: TDbDirtyMetaEntry;
begin
  if FEntries.TryGetValue(FileId, Entry) then
    Exit;
  if FEntries.Count >= FMaxEntries then
  begin
    FOverflowed := True;
    Exit;
  end;
  Entry.FileId := FileId;
  Entry.BackoffStage := 0;
  Entry.NextCheckTick := NowTick + UInt64(CBackoffMs[0]);
  FEntries.Add(FileId, Entry);
end;

procedure TDbDirtyMetaQueue.ClearDirty(const FileId: TDbFileId128);
begin
  FEntries.Remove(FileId);
  if FEntries.Count < FMaxEntries then
    FOverflowed := False;
end;

function TDbDirtyMetaQueue.PopDue(NowTick: UInt64;
  MaxBatch: Integer): TArray<TDbFileId128>;
var
  Pair: TPair<TDbFileId128, TDbDirtyMetaEntry>;
  Due: TList<TDbDirtyMetaEntry>;
  I: Integer;
  E: TDbDirtyMetaEntry;
begin
  Result := nil;
  if (MaxBatch <= 0) or (FEntries.Count = 0) then
    Exit;
  Due := TList<TDbDirtyMetaEntry>.Create;
  try
    for Pair in FEntries do
      if NowTick >= Pair.Value.NextCheckTick then
      begin
        Due.Add(Pair.Value);
        if Due.Count >= MaxBatch then
          Break;
      end;
    SetLength(Result, Due.Count);
    for I := 0 to Due.Count - 1 do
    begin
      E := Due[I];
      Result[I] := E.FileId;
      // Advance backoff stage (2s -> 10s -> 30s) until CLOSE clears entry.
      if E.BackoffStage < 2 then
        Inc(E.BackoffStage);
      E.NextCheckTick := NowTick + UInt64(CBackoffMs[E.BackoffStage]);
      FEntries.AddOrSetValue(E.FileId, E);
    end;
  finally
    Due.Free;
  end;
end;

{ TWin32NtfsVolumeBackend }

constructor TWin32NtfsVolumeBackend.Create(const AVolumeRoot: string);
var
  LGuidBuf: array[0..127] of WideChar;
  LSerial, LMaxComp, LFlags: DWORD;
begin
  inherited Create;
  FVolumeRoot := IncludeTrailingPathDelimiter(AVolumeRoot);
  FVolumeHandle := INVALID_HANDLE_VALUE;
  FillChar(LGuidBuf, SizeOf(LGuidBuf), 0);
  if GetVolumeNameForVolumeMountPointW(PWideChar(FVolumeRoot), @LGuidBuf[0], Length(LGuidBuf)) then
    FVolumeGuid := string(PWideChar(@LGuidBuf[0]))
  else
    FVolumeGuid := FVolumeRoot;
  LSerial := 0;
  LMaxComp := 0;
  LFlags := 0;
  if GetVolumeInformationW(PWideChar(FVolumeRoot), nil, 0, @LSerial, LMaxComp, LFlags, nil, 0) then
    FVolumeSerial := LSerial;
end;

destructor TWin32NtfsVolumeBackend.Destroy;
begin
  if FVolumeHandle <> INVALID_HANDLE_VALUE then
    CloseHandle(FVolumeHandle);
  inherited Destroy;
end;

function TWin32NtfsVolumeBackend.EnsureVolumeOpen(out Win32Error: DWORD): Boolean;
var
  LDevPath: string;
begin
  if FVolumeHandle <> INVALID_HANDLE_VALUE then
  begin
    Win32Error := ERROR_SUCCESS;
    Exit(True);
  end;
  if (Length(FVolumeRoot) >= 2) and (FVolumeRoot[2] = ':') then
    LDevPath := '\\.\' + Copy(FVolumeRoot, 1, 2)
  else
    LDevPath := ExcludeTrailingPathDelimiter(FVolumeGuid);
  FVolumeHandle := CreateFileW(PWideChar(LDevPath), GENERIC_READ,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
    nil, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, 0);
  if FVolumeHandle = INVALID_HANDLE_VALUE then
  begin
    Win32Error := GetLastError;
    Exit(False);
  end;
  Win32Error := ERROR_SUCCESS;
  Result := True;
end;

function TWin32NtfsVolumeBackend.QueryUsnJournal(out Info: TDbUsnJournalInfo;
  out Win32Error: DWORD; out ErrorMessage: string): Boolean;
var
  LData: TUsnJournalDataV1;
  LBytes: DWORD;
begin
  Info := System.Default(TDbUsnJournalInfo);
  ErrorMessage := '';
  if not EnsureVolumeOpen(Win32Error) then
  begin
    ErrorMessage := Format('Open volume %s failed (%u)', [FVolumeRoot, Win32Error]);
    Exit(False);
  end;
  LData := System.Default(TUsnJournalDataV1);
  LBytes := 0;
  if not DeviceIoControl(FVolumeHandle, DB_FSCTL_QUERY_USN_JOURNAL, nil, 0,
    @LData, SizeOf(LData), LBytes, nil) then
  begin
    Win32Error := GetLastError;
    ErrorMessage := Format('FSCTL_QUERY_USN_JOURNAL failed (%u)', [Win32Error]);
    Exit(False);
  end;
  Info.VolumeGuid := FVolumeGuid;
  Info.VolumeSerial := FVolumeSerial;
  Info.JournalId := LData.UsnJournalID;
  Info.FirstUsn := LData.FirstUsn;
  Info.NextUsn := LData.NextUsn;
  Info.LowestValidUsn := LData.LowestValidUsn;
  Win32Error := ERROR_SUCCESS;
  Result := True;
end;

function TWin32NtfsVolumeBackend.EnumUsnData(StartFrn: UInt64;
  MaxUsn: Int64): TDbEnumUsnResult;
var
  LIn: TMftEnumDataV1;
  LBuf: TBytes;
  LBytes: DWORD;
  LLead: Int64;
begin
  Result := System.Default(TDbEnumUsnResult);
  if not EnsureVolumeOpen(Result.Win32Error) then
  begin
    Result.ErrorMessage := Format('Open volume failed (%u)', [Result.Win32Error]);
    Exit;
  end;
  LIn := System.Default(TMftEnumDataV1);
  LIn.StartFileReferenceNumber := StartFrn;
  LIn.LowUsn := 0;
  LIn.HighUsn := MaxUsn;
  LIn.MinMajorVersion := 2;
  LIn.MaxMajorVersion := 3;
  SetLength(LBuf, 65536);
  LBytes := 0;
  if not DeviceIoControl(FVolumeHandle, DB_FSCTL_ENUM_USN_DATA, @LIn, SizeOf(LIn),
    @LBuf[0], Cardinal(Length(LBuf)), LBytes, nil) then
  begin
    Result.Win32Error := GetLastError;
    if Result.Win32Error = ERROR_HANDLE_EOF then
    begin
      Result.Ok := True;
      Result.EndOfData := True;
      Result.Win32Error := ERROR_SUCCESS;
      Exit;
    end;
    Result.ErrorMessage := Format('FSCTL_ENUM_USN_DATA failed (%u)', [Result.Win32Error]);
    Exit;
  end;
  if not ParseUsnRecordBuffer(@LBuf[0], LBytes, True, LLead, Result.Records, Result.ErrorMessage) then
  begin
    Result.Win32Error := ERROR_INVALID_DATA;
    Exit;
  end;
  Result.NextStartFrn := UInt64(LLead);
  Result.EndOfData := Length(Result.Records) = 0;
  Result.Ok := True;
end;

function TWin32NtfsVolumeBackend.ReadUsnJournal(JournalId: UInt64;
  StartUsn: Int64; ReasonMask: DWORD; TimeoutMs: Cardinal): TDbUsnParseResult;
var
  LIn: TReadUsnJournalDataV1;
  LBuf: TBytes;
  LBytes: DWORD;
begin
  Result := System.Default(TDbUsnParseResult);
  if not EnsureVolumeOpen(Result.Win32Error) then
  begin
    Result.ErrorMessage := Format('Open volume failed (%u)', [Result.Win32Error]);
    Exit;
  end;
  LIn := System.Default(TReadUsnJournalDataV1);
  LIn.StartUsn := StartUsn;
  LIn.ReasonMask := ReasonMask;
  LIn.Timeout := UInt64(TimeoutMs) * 10000;
  if TimeoutMs > 0 then
    LIn.BytesToWaitFor := 1
  else
    LIn.BytesToWaitFor := 0;
  LIn.UsnJournalID := JournalId;
  LIn.MinMajorVersion := 2;
  LIn.MaxMajorVersion := 3;
  SetLength(LBuf, 65536);
  LBytes := 0;
  if not DeviceIoControl(FVolumeHandle, DB_FSCTL_READ_USN_JOURNAL, @LIn, SizeOf(LIn),
    @LBuf[0], Cardinal(Length(LBuf)), LBytes, nil) then
  begin
    Result.Win32Error := GetLastError;
    Result.ErrorMessage := Format('FSCTL_READ_USN_JOURNAL failed (%u)', [Result.Win32Error]);
    Exit;
  end;
  if not ParseUsnRecordBuffer(@LBuf[0], LBytes, True, Result.NextStartUsn,
    Result.Records, Result.ErrorMessage) then
  begin
    Result.Win32Error := ERROR_INVALID_DATA;
    Exit;
  end;
  Result.Ok := True;
end;

function TWin32NtfsVolumeBackend.EnumDirectoryExtd(const DirPath: string;
  out Entries: TArray<TDbNtfsDirEntry>; out Win32Error: DWORD): Boolean;
var
  hDir: THandle;
  LBuf: TBytes;
  LPrio: TFileIoPriorityHintRec;
  P: PByte;
  Off, BufCap, NextOff, NameLen, Count: DWORD;
  LInfo: TDbNtfsDirEntry;
  LWriteRaw, LEofRaw, LAllocRaw: Int64;
begin
  Entries := nil;
  // Open directory without following reparse points.
  hDir := CreateFileW(PWideChar(DirPath), FILE_LIST_DIRECTORY,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
    nil, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS or DB_FILE_FLAG_OPEN_REPARSE_POINT, 0);
  if hDir = INVALID_HANDLE_VALUE then
  begin
    Win32Error := GetLastError;
    Exit(False);
  end;
  try
    LPrio.PriorityHint := CIoPriorityHintLow;
    SetFileInformationByHandle(hDir, CFileIoPriorityHintInfoClass, @LPrio, SizeOf(LPrio));
    SetLength(LBuf, 65536);
    BufCap := Cardinal(Length(LBuf));
    Count := 0;
    SetLength(Entries, 64);
    while GetFileInformationByHandleEx(hDir, CFileIdExtdDirInfoClass,
      @LBuf[0], BufCap) do
    begin
      Off := 0;
      while Off + 88 <= BufCap do
      begin
        P := @LBuf[Off];
        Move(P^, NextOff, 4);
        Move((P + 24)^, LWriteRaw, 8);
        Move((P + 40)^, LEofRaw, 8);
        Move((P + 48)^, LAllocRaw, 8);
        LInfo := System.Default(TDbNtfsDirEntry);
        LInfo.LastWriteTimeUtc := UInt64(LWriteRaw);
        LInfo.EndOfFile := UInt64(LEofRaw);
        LInfo.AllocationSize := UInt64(LAllocRaw);
        Move((P + 56)^, LInfo.FileAttributes, 4);
        Move((P + 60)^, NameLen, 4);
        Move((P + 68)^, LInfo.ReparseTag, 4);
        Move((P + 72)^, LInfo.FileId, 16);
        if (NameLen > 0) and ((NameLen and 1) = 0) and (NameLen <= BufCap - Off - 88) then
          SetString(LInfo.Name, PWideChar(P + 88), Integer(NameLen div 2));
        if (LInfo.Name <> '') and (LInfo.Name <> '.') and (LInfo.Name <> '..') then
        begin
          if Integer(Count) >= Length(Entries) then
            SetLength(Entries, Length(Entries) * 2);
          Entries[Count] := LInfo;
          Inc(Count);
        end;
        if (NextOff = 0) or (NextOff < 88) or (NextOff >= BufCap - Off) then
          Break;
        Inc(Off, NextOff);
      end;
    end;
    Win32Error := GetLastError;
    if (Win32Error <> ERROR_NO_MORE_FILES) and (Win32Error <> ERROR_SUCCESS) then
    begin
      Entries := nil;
      Exit(False);
    end;
    SetLength(Entries, Count);
    Win32Error := ERROR_SUCCESS;
    Result := True;
  finally
    CloseHandle(hDir);
  end;
end;

function TWin32NtfsVolumeBackend.QueryAuthoritativeMetaById(
  const FileId: TDbFileId128; out Meta: TDbNtfsAuthoritativeMeta;
  out Win32Error: DWORD): Boolean;
var
  Desc: TFileIdDescriptor;
  hHint, hObj: THandle;
  Basic: TFileBasicInfoRec;
  Std: TFileStandardInfoRec;
  OwnHint: Boolean;
begin
  Meta := System.Default(TDbNtfsAuthoritativeMeta);
  hHint := FVolumeHandle;
  OwnHint := False;
  if hHint = INVALID_HANDLE_VALUE then
  begin
    // Open volume root directory as hint (works with or without raw volume privilege).
    hHint := CreateFileW(PWideChar(FVolumeRoot), 0,
      FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
      nil, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, 0);
    if hHint = INVALID_HANDLE_VALUE then
    begin
      Win32Error := GetLastError;
      Exit(False);
    end;
    OwnHint := True;
  end;
  try
    Desc := System.Default(TFileIdDescriptor);
    Desc.dwSize := SizeOf(Desc);
    if FileId.Hi = 0 then
      Desc.IdType := CFileIdType
    else
      Desc.IdType := CExtendedFileIdType;
    Desc.FileId := FileId;
    hObj := OpenFileById(hHint, @Desc, FILE_READ_ATTRIBUTES,
      FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
      nil, FILE_FLAG_BACKUP_SEMANTICS or DB_FILE_FLAG_OPEN_REPARSE_POINT);
    if hObj = INVALID_HANDLE_VALUE then
    begin
      Win32Error := GetLastError;
      Exit(False);
    end;
    try
      Basic := System.Default(TFileBasicInfoRec);
      Std := System.Default(TFileStandardInfoRec);
      if (not GetFileInformationByHandleEx(hObj, CFileBasicInfoClass, @Basic, SizeOf(Basic))) or
         (not GetFileInformationByHandleEx(hObj, CFileStandardInfoClass, @Std, SizeOf(Std))) then
      begin
        Win32Error := GetLastError;
        Exit(False);
      end;
      Meta.FileAttributes := Basic.FileAttributes;
      Meta.LastWriteTimeUtc := UInt64(Basic.LastWriteTime);
      Meta.EndOfFile := UInt64(Std.EndOfFile);
      Meta.AllocationSize := UInt64(Std.AllocationSize);
      Meta.NumberOfLinks := Std.NumberOfLinks;
      Win32Error := ERROR_SUCCESS;
      Result := True;
    finally
      CloseHandle(hObj);
    end;
  finally
    if OwnHint then
      CloseHandle(hHint);
  end;
end;

end.
