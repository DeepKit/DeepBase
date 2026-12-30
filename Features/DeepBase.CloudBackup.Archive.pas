unit DeepBase.CloudBackup.Archive;

{*******************************************************************************
  DeepBase.CloudBackup.Archive - Backup Types, Manifest, Change Detector,
  Compressor, Encryptor, and Path-Traversal Guards.

  Belongs to: DeepBasePlatform (sibling unit of DeepBase.CloudBackup)
*******************************************************************************}

interface

uses
  System.SysUtils, System.Classes, System.Types, System.Generics.Collections,
  System.JSON, System.SyncObjs, System.DateUtils, System.Hash,
  System.IOUtils, System.Zip, System.ZLib, System.RegularExpressions,
  DeepBase.Exceptions;

const
  BACKUP_ID_PATTERN = '^[0-9A-Za-z_-]{1,64}$';

type
  /// <summary>Backup status.</summary>
  TBackupStatus = (
    bsIdle,
    bsPreparing,
    bsCompressing,
    bsEncrypting,
    bsUploading,
    bsDownloading,
    bsDecrypting,
    bsDecompressing,
    bsRestoring,
    bsCompleted,
    bsError
  );

  /// <summary>Backup mode.</summary>
  TBackupType = (
    btFull,
    btIncremental,
    btDifferential
  );

  /// <summary>Compression level.</summary>
  TCompressionLevel = (
    clNone,
    clFast,
    clNormal,
    clMax
  );

  /// <summary>Backup schedule cadence.</summary>
  TScheduleType = (
    stNone,
    stHourly,
    stDaily,
    stWeekly,
    stMonthly
  );

  /// <summary>Detected file change kind.</summary>
  TFileChangeType = (
    fctAdded,
    fctModified,
    fctDeleted
  );

  /// <summary>Backup file metadata entry.</summary>
  TBackupFileInfo = record
    RelativePath: string;
    FileSize: Int64;
    ModifiedTime: TDateTime;
    Checksum: string;
    ChangeType: TFileChangeType;
    class function Create(const APath: string; ASize: Int64;
      AModTime: TDateTime; const AChecksum: string): TBackupFileInfo; static;
    function ToJSON: TJSONObject;
    class function FromJSON(AJSON: TJSONObject): TBackupFileInfo; static;
  end;

  /// <summary>Backup manifest containing tracked files and metadata.</summary>
  TBackupManifest = class
  private
    FBackupId: string;
    FBackupType: TBackupType;
    FCreatedAt: TDateTime;
    FBasePath: string;
    FFiles: TList<TBackupFileInfo>;
    FTotalSize: Int64;
    FCompressedSize: Int64;
    FFileCount: Integer;
    FParentBackupId: string;
    FDescription: string;
    FTags: TStringList;
  public
    constructor Create;
    destructor Destroy; override;

    procedure AddFile(const AFileInfo: TBackupFileInfo);
    procedure RemoveFile(const APath: string);
    function FindFile(const APath: string): Integer;

    function ToJSON: TJSONObject;
    class function FromJSON(AJSON: TJSONObject): TBackupManifest;

    procedure SaveToFile(const APath: string);
    class function LoadFromFile(const APath: string): TBackupManifest;

    property BackupId: string read FBackupId write FBackupId;
    property BackupType: TBackupType read FBackupType write FBackupType;
    property CreatedAt: TDateTime read FCreatedAt write FCreatedAt;
    property BasePath: string read FBasePath write FBasePath;
    property Files: TList<TBackupFileInfo> read FFiles;
    property TotalSize: Int64 read FTotalSize write FTotalSize;
    property CompressedSize: Int64 read FCompressedSize write FCompressedSize;
    property FileCount: Integer read FFileCount write FFileCount;
    property ParentBackupId: string read FParentBackupId write FParentBackupId;
    property Description: string read FDescription write FDescription;
    property Tags: TStringList read FTags;
  end;

  /// <summary>Backup version summary record.</summary>
  TBackupVersion = class
  private
    FBackupId: string;
    FBackupType: TBackupType;
    FCreatedAt: TDateTime;
    FFileCount: Integer;
    FTotalSize: Int64;
    FCompressedSize: Int64;
    FDescription: string;
    FIsLocal: Boolean;
    FIsCloud: Boolean;
    FParentBackupId: string;
  public
    function ToJSON: TJSONObject;
    class function FromJSON(AJSON: TJSONObject): TBackupVersion;

    property BackupId: string read FBackupId write FBackupId;
    property BackupType: TBackupType read FBackupType write FBackupType;
    property CreatedAt: TDateTime read FCreatedAt write FCreatedAt;
    property FileCount: Integer read FFileCount write FFileCount;
    property TotalSize: Int64 read FTotalSize write FTotalSize;
    property CompressedSize: Int64 read FCompressedSize write FCompressedSize;
    property Description: string read FDescription write FDescription;
    property IsLocal: Boolean read FIsLocal write FIsLocal;
    property IsCloud: Boolean read FIsCloud write FIsCloud;
    property ParentBackupId: string read FParentBackupId write FParentBackupId;
  end;

  /// <summary>Backup progress snapshot.</summary>
  TBackupProgress = record
    Status: TBackupStatus;
    CurrentFile: string;
    TotalFiles: Integer;
    ProcessedFiles: Integer;
    TotalBytes: Int64;
    ProcessedBytes: Int64;
    BytesPerSecond: Int64;
    EstimatedSecondsRemaining: Integer;
    ErrorMessage: string;
    function ProgressPercent: Integer;
    function FormattedProgress: string;
  end;

  /// <summary>Backup configuration.</summary>
  TBackupConfig = record
    SourcePaths: TArray<string>;
    ExcludePatterns: TArray<string>;
    IncludePatterns: TArray<string>;
    LocalBackupPath: string;
    CloudServiceURL: string;
    CloudApiKey: string;
    CloudBucket: string;
    EncryptionKey: string;
    EnableEncryption: Boolean;
    CompressionLevel: TCompressionLevel;
    MaxVersionsToKeep: Integer;
    MaxBackupSizeGB: Integer;
    ScheduleType: TScheduleType;
    ScheduleTime: TTime;
    ScheduleDayOfWeek: Integer;
    ScheduleDayOfMonth: Integer;
    class function Default: TBackupConfig; static;
  end;

  /// <summary>Backup statistics.</summary>
  TBackupStatistics = record
    TotalBackups: Integer;
    SuccessfulBackups: Integer;
    FailedBackups: Integer;
    TotalBytesBackedUp: Int64;
    TotalBytesRestored: Int64;
    LastBackupTime: TDateTime;
    LastRestoreTime: TDateTime;
    AverageBackupDurationSec: Double;
    procedure Reset;
  end;

  TBackupProgressEvent = procedure(Sender: TObject; const Progress: TBackupProgress) of object;
  TBackupCompleteEvent = procedure(Sender: TObject; Success: Boolean;
    const BackupId, ErrorMsg: string) of object;
  TRestoreCompleteEvent = procedure(Sender: TObject; Success: Boolean;
    const ErrorMsg: string) of object;

  /// <summary>File change detector.</summary>
  TFileChangeDetector = class
  private
    FBasePath: string;
    FLastSnapshot: TDictionary<string, TBackupFileInfo>;
    FLock: TCriticalSection;

    function CalculateFileChecksum(const APath: string): string;
    function ShouldInclude(const APath: string;
      const AIncludePatterns, AExcludePatterns: TArray<string>): Boolean;
  public
    constructor Create(const ABasePath: string);
    destructor Destroy; override;

    procedure TakeSnapshot(const AIncludePatterns, AExcludePatterns: TArray<string>);
    function DetectChanges(const AIncludePatterns, AExcludePatterns: TArray<string>): TList<TBackupFileInfo>;
    procedure LoadSnapshot(const AManifest: TBackupManifest);
    procedure SaveSnapshot(AManifest: TBackupManifest);

    property BasePath: string read FBasePath;
  end;

  /// <summary>Backup stream and ZIP archive compressor.</summary>
  TBackupCompressor = class
  private
    FCompressionLevel: TCompressionLevel;

    function GetZLibLevel: TZCompressionLevel;
  public
    constructor Create(ALevel: TCompressionLevel = clNormal);

    procedure CompressFile(const ASourcePath, ADestPath: string);
    procedure DecompressFile(const ASourcePath, ADestPath: string);
    procedure CompressStream(ASource, ADest: TStream);
    procedure DecompressStream(ASource, ADest: TStream);
    function CompressBytes(const AData: TBytes): TBytes;
    function DecompressBytes(const AData: TBytes): TBytes;

    procedure CreateArchive(const AArchivePath: string;
      const AFiles: TList<TBackupFileInfo>; const ABasePath: string;
      AProgressCallback: TProc<Integer, Integer> = nil);
    procedure ExtractArchive(const AArchivePath, ADestPath: string;
      AProgressCallback: TProc<Integer, Integer> = nil);

    property CompressionLevel: TCompressionLevel read FCompressionLevel write FCompressionLevel;
  end;

  /// <summary>Backup encryptor delegating to TSimpleCrypto (AES-256-GCM + PBKDF2).</summary>
  TBackupEncryptor = class
  private
    FPassword: string;
  public
    constructor Create(const APassword: string);
    destructor Destroy; override;

    procedure EncryptFile(const ASourcePath, ADestPath: string);
    procedure DecryptFile(const ASourcePath, ADestPath: string);
    procedure EncryptStream(ASource, ADest: TStream);
    procedure DecryptStream(ASource, ADest: TStream);
    function EncryptBytes(const AData: TBytes): TBytes;
    function DecryptBytes(const AData: TBytes): TBytes;
  end;

function FormatFileSize(ABytes: Int64): string;
function FormatDuration(ASeconds: Integer): string;
function IsValidBackupId(const ABackupId: string): Boolean;
function SafeBackupId(const ABackupId: string): string;
function BackupRootPrefix(const ABackupRoot: string): string;
function BackupFileUnderRoot(const ABackupRoot, ABackupId, AExtension: string): string;

implementation

uses
  Winapi.Windows,
  DeepBase.Crypto, DeepBase.Crypto.AES, DeepBase.Sync.Types;

type
  TFileDispositionInfo = record
    DeleteFile: ByteBool;
  end;

  TUnicodeString = record
    Length: Word;
    MaximumLength: Word;
    Buffer: PWideChar;
  end;
  PUnicodeString = ^TUnicodeString;

  TObjectAttributes = record
    Length: DWORD;
    RootDirectory: THandle;
    ObjectName: PUnicodeString;
    Attributes: DWORD;
    SecurityDescriptor: Pointer;
    SecurityQualityOfService: Pointer;
  end;
  PObjectAttributes = ^TObjectAttributes;

  TIoStatusBlock = record
    Status: NativeInt;
    Information: NativeUInt;
  end;
  PIoStatusBlock = ^TIoStatusBlock;

const
  FILE_DISPOSITION_INFO_CLASS = 4;
  VOLUME_NAME_DOS_FLAG = $0;
  VOLUME_NAME_NT_FLAG = $2;
  FILE_FLAG_OPEN_REPARSE_POINT_FLAG = $00200000;
  FILE_ATTRIBUTE_REPARSE_POINT_FLAG = $00000400;
  INVALID_SET_FILE_PTR_FLAG = DWORD($FFFFFFFF);
  DELETE_ACCESS_FLAG = DWORD($00010000);
  OBJ_CASE_INSENSITIVE_FLAG = DWORD($00000040);
  FILE_OPEN_DISP = DWORD(1);
  FILE_CREATE_DISP = DWORD(2);
  FILE_OPEN_IF_DISP = DWORD(3);
  FILE_DIRECTORY_FILE_OPT = DWORD($00000001);
  FILE_SYNCHRONOUS_IO_NONALERT_OPT = DWORD($00000020);
  FILE_NON_DIRECTORY_FILE_OPT = DWORD($00000040);
  FILE_OPEN_REPARSE_POINT_OPT = DWORD($00200000);
  DIR_TRAVERSE_ATTR_ACCESS = DWORD($001000A0);
  DIR_PIN_ACCESS = DWORD($001000A1);
  FILE_RW_ACCESS = DWORD($0012019F);
  STATUS_OBJECT_NAME_NOT_FOUND_CODE = Cardinal($C0000034);
  STATUS_OBJECT_NAME_COLLISION_CODE = Cardinal($C0000035);
  STATUS_FILE_IS_A_DIRECTORY_CODE = Cardinal($C00000BA);
  STATUS_NOT_A_DIRECTORY_CODE = Cardinal($C0000103);

function GetFinalPathNameByHandleW(hFile: THandle; lpszFilePath: PWideChar;
  cchFilePath: DWORD; dwFlags: DWORD): DWORD; stdcall;
  external kernel32 name 'GetFinalPathNameByHandleW';

function SetFileInformationByHandleW(hFile: THandle; FileInformationClass: Integer;
  lpFileInformation: Pointer; dwBufferSize: DWORD): BOOL; stdcall;
  external kernel32 name 'SetFileInformationByHandle';

function NtCreateFile(out FileHandle: THandle; DesiredAccess: DWORD;
  ObjectAttributes: PObjectAttributes; IoStatusBlock: PIoStatusBlock;
  AllocationSize: PInt64; FileAttributes: DWORD; ShareAccess: DWORD;
  CreateDisposition: DWORD; CreateOptions: DWORD; EaBuffer: Pointer;
  EaLength: DWORD): LongInt; stdcall;
  external 'ntdll.dll' name 'NtCreateFile';

function RtlNtStatusToDosError(Status: LongInt): DWORD; stdcall;
  external 'ntdll.dll' name 'RtlNtStatusToDosError';

function QueryFinalPathByHandle(AHandle: THandle; AFlags: DWORD): string;
var
  LCap, LLen: DWORD;
  LBuf: string;
begin
  LCap := GetFinalPathNameByHandleW(AHandle, nil, 0, AFlags);
  if LCap = 0 then
    raise EDbSyncSecurityException.Create('Failed to resolve final path by handle');
  SetLength(LBuf, LCap);
  LLen := GetFinalPathNameByHandleW(AHandle, PWideChar(LBuf), LCap, AFlags);
  if (LLen = 0) or (LLen >= LCap) then
    raise EDbSyncSecurityException.Create('Failed to resolve final path by handle');
  Result := Copy(LBuf, 1, LLen);
end;

function NtOpenRelative(ARootDir: THandle; const AName: string;
  AAccess, AShare, ADisp, AOpts: DWORD; out AHandle: THandle): Cardinal;
var
  LUS: TUnicodeString;
  LOA: TObjectAttributes;
  LIOSB: TIoStatusBlock;
begin
  AHandle := 0;
  LUS.Length := Word(System.Length(AName) * SizeOf(WideChar));
  LUS.MaximumLength := LUS.Length;
  LUS.Buffer := PWideChar(AName);
  FillChar(LOA, SizeOf(LOA), 0);
  LOA.Length := SizeOf(LOA);
  LOA.RootDirectory := ARootDir;
  LOA.ObjectName := @LUS;
  LOA.Attributes := OBJ_CASE_INSENSITIVE_FLAG;
  FillChar(LIOSB, SizeOf(LIOSB), 0);
  Result := Cardinal(NtCreateFile(AHandle, AAccess, @LOA, @LIOSB, nil,
    FILE_ATTRIBUTE_NORMAL, AShare, ADisp, AOpts, nil, 0));
  if (LongInt(Result) < 0) and (AHandle <> 0) and (AHandle <> INVALID_HANDLE_VALUE) then
  begin
    CloseHandle(AHandle);
    AHandle := 0;
  end;
end;

function IsReparseOrDirMismatchStatus(AStatus: Cardinal; AExpectDir: Boolean): Boolean;
begin
  Result := (AStatus >= Cardinal($C0000275)) and (AStatus <= Cardinal($C0000280));
  if (not Result) and AExpectDir then
    Result := (AStatus = STATUS_NOT_A_DIRECTORY_CODE);
  if (not Result) and (not AExpectDir) then
    Result := (AStatus = STATUS_FILE_IS_A_DIRECTORY_CODE);
end;

procedure ValidateSingleSegment(const ASeg, AContext: string);
begin
  if (ASeg = '') or (ASeg = '.') or (ASeg = '..') or
     (Pos('/', ASeg) > 0) or (Pos('\', ASeg) > 0) or (Pos(':', ASeg) > 0) then
    raise EDbSyncSecurityException.CreateFmt('Unsafe path segment rejected in %s: "%s"', [AContext, ASeg]);
end;

function GetJsonString(AJSON: TJSONObject; const AName: string;
  const AFallbackName: string = ''; const ADefault: string = ''): string;
var
  LValue: TJSONValue;
begin
  Result := ADefault;
  if not Assigned(AJSON) then
    Exit;

  LValue := AJSON.GetValue(AName);
  if (not Assigned(LValue)) and (AFallbackName <> '') then
    LValue := AJSON.GetValue(AFallbackName);

  if Assigned(LValue) then
    Result := LValue.Value;
end;

function GetJsonInt64(AJSON: TJSONObject; const AName: string;
  const AFallbackName: string = ''; const ADefault: Int64 = 0): Int64;
var
  LValue: string;
begin
  LValue := GetJsonString(AJSON, AName, AFallbackName, '');
  if (LValue = '') or (not TryStrToInt64(LValue, Result)) then
    Result := ADefault;
end;

function GetJsonInteger(AJSON: TJSONObject; const AName: string;
  const AFallbackName: string = ''; const ADefault: Integer = 0): Integer;
var
  LValue: string;
begin
  LValue := GetJsonString(AJSON, AName, AFallbackName, '');
  if (LValue = '') or (not TryStrToInt(LValue, Result)) then
    Result := ADefault;
end;

function GetJsonArray(AJSON: TJSONObject; const AName: string): TJSONArray;
var
  LValue: TJSONValue;
begin
  Result := nil;
  if not Assigned(AJSON) then
    Exit;

  LValue := AJSON.GetValue(AName);
  if LValue is TJSONArray then
    Result := TJSONArray(LValue);
end;

function JsonStringToDateTime(const AValue: string; const ADefault: TDateTime): TDateTime;
var
  LValue: string;
  LFloat: Double;
  LFormatSettings: TFormatSettings;
begin
  LValue := Trim(AValue);
  if LValue = '' then
    Exit(ADefault);

  if TryStrToFloat(LValue, LFloat) then
    Exit(LFloat);

  LFormatSettings := TFormatSettings.Create;
  LFormatSettings.DecimalSeparator := '.';
  LFormatSettings.ThousandSeparator := ',';
  if TryStrToFloat(LValue, LFloat, LFormatSettings) then
    Exit(LFloat);

  Result := ISO8601ToDate(LValue);
end;

function FormatFileSize(ABytes: Int64): string;
const
  KB = 1024;
  MB = KB * 1024;
  GB = MB * 1024;
begin
  if ABytes >= GB then
    Result := Format('%.2f GB', [ABytes / GB])
  else if ABytes >= MB then
    Result := Format('%.2f MB', [ABytes / MB])
  else if ABytes >= KB then
    Result := Format('%.2f KB', [ABytes / KB])
  else
    Result := Format('%d B', [ABytes]);
end;

function FormatDuration(ASeconds: Integer): string;
var
  H, M, S: Integer;
begin
  H := ASeconds div 3600;
  M := (ASeconds mod 3600) div 60;
  S := ASeconds mod 60;

  if H > 0 then
    Result := Format('%dh %dm %ds', [H, M, S])
  else if M > 0 then
    Result := Format('%dm %ds', [M, S])
  else
    Result := Format('%ds', [S]);
end;

{ Top20 #06: ABackupId path traversal defense (SSOT) }

function IsValidBackupId(const ABackupId: string): Boolean;
begin
  Result := TRegEx.IsMatch(ABackupId, BACKUP_ID_PATTERN);
end;

function SafeBackupId(const ABackupId: string): string;
var
  LDisplay: string;
begin
  if IsValidBackupId(ABackupId) then
    Exit(ABackupId);
  LDisplay := ABackupId;
  if Length(LDisplay) > 80 then
    LDisplay := Copy(LDisplay, 1, 80) + '...';
  raise EBackupInvalidIdException.CreateFmt('Invalid backup id (rejected by whitelist %s): %s',
    [BACKUP_ID_PATTERN, QuotedStr(LDisplay)]);
end;

function BackupRootPrefix(const ABackupRoot: string): string;
begin
  Result := IncludeTrailingPathDelimiter(TPath.GetFullPath(ABackupRoot));
end;

function BackupFileUnderRoot(const ABackupRoot, ABackupId, AExtension: string): string;
var
  LRoot: string;
begin
  LRoot := BackupRootPrefix(ABackupRoot);
  Result := TPath.GetFullPath(TPath.Combine(LRoot, SafeBackupId(ABackupId) + '.' + AExtension));
  if not SameText(Copy(Result, 1, Length(LRoot)), LRoot) then
    raise EBackupException.CreateFmt('Backup path escapes backup root: %s', [ABackupId]);
end;

{ TBackupFileInfo }

class function TBackupFileInfo.Create(const APath: string; ASize: Int64;
  AModTime: TDateTime; const AChecksum: string): TBackupFileInfo;
begin
  Result.RelativePath := APath;
  Result.FileSize := ASize;
  Result.ModifiedTime := AModTime;
  Result.Checksum := AChecksum;
  Result.ChangeType := fctAdded;
end;

function TBackupFileInfo.ToJSON: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('relativePath', RelativePath);
  Result.AddPair('fileSize', TJSONNumber.Create(FileSize));
  Result.AddPair('modifiedTime', DateToISO8601(ModifiedTime));
  Result.AddPair('checksum', Checksum);
  Result.AddPair('changeType', TJSONNumber.Create(Ord(ChangeType)));
end;

class function TBackupFileInfo.FromJSON(AJSON: TJSONObject): TBackupFileInfo;
begin
  Result.RelativePath := GetJsonString(AJSON, 'relativePath', 'path');
  Result.FileSize := GetJsonInt64(AJSON, 'fileSize', 'size');
  Result.ModifiedTime := JsonStringToDateTime(
    GetJsonString(AJSON, 'modifiedTime', 'modified'), 0);
  Result.Checksum := GetJsonString(AJSON, 'checksum');
  Result.ChangeType := TFileChangeType(GetJsonInteger(AJSON, 'changeType'));
end;

{ TBackupManifest }

constructor TBackupManifest.Create;
begin
  inherited Create;
  FFiles := TList<TBackupFileInfo>.Create;
  FTags := TStringList.Create;
  FBackupId := '';
  FCreatedAt := Now;
end;

destructor TBackupManifest.Destroy;
begin
  FreeAndNil(FFiles);
  FreeAndNil(FTags);
  inherited;
end;

procedure TBackupManifest.AddFile(const AFileInfo: TBackupFileInfo);
begin
  FFiles.Add(AFileInfo);
  Inc(FFileCount);
  FTotalSize := FTotalSize + AFileInfo.FileSize;
end;

procedure TBackupManifest.RemoveFile(const APath: string);
var
  I: Integer;
begin
  I := FindFile(APath);
  if I >= 0 then
  begin
    FTotalSize := FTotalSize - FFiles[I].FileSize;
    Dec(FFileCount);
    FFiles.Delete(I);
  end;
end;

function TBackupManifest.FindFile(const APath: string): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to FFiles.Count - 1 do
    if SameText(FFiles[I].RelativePath, APath) then
      Exit(I);
end;

function TBackupManifest.ToJSON: TJSONObject;
var
  LFilesArray, LTagsArray: TJSONArray;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.AddPair('backupId', FBackupId);
  Result.AddPair('backupType', TJSONNumber.Create(Ord(FBackupType)));
  Result.AddPair('createdAt', DateToISO8601(FCreatedAt));
  Result.AddPair('basePath', FBasePath);
  Result.AddPair('totalSize', TJSONNumber.Create(FTotalSize));
  Result.AddPair('compressedSize', TJSONNumber.Create(FCompressedSize));
  Result.AddPair('fileCount', TJSONNumber.Create(FFileCount));
  Result.AddPair('parentBackupId', FParentBackupId);
  Result.AddPair('description', FDescription);

  LFilesArray := TJSONArray.Create;
  for I := 0 to FFiles.Count - 1 do
    LFilesArray.Add(FFiles[I].ToJSON);
  Result.AddPair('files', LFilesArray);

  LTagsArray := TJSONArray.Create;
  for I := 0 to FTags.Count - 1 do
    LTagsArray.Add(FTags[I]);
  Result.AddPair('tags', LTagsArray);
end;

class function TBackupManifest.FromJSON(AJSON: TJSONObject): TBackupManifest;
var
  LFilesArray, LTagsArray: TJSONArray;
  I: Integer;
begin
  Result := TBackupManifest.Create;
  try
    Result.FBackupId := GetJsonString(AJSON, 'backupId');
    Result.FBackupType := TBackupType(GetJsonInteger(AJSON, 'backupType'));
    Result.FCreatedAt := JsonStringToDateTime(GetJsonString(AJSON, 'createdAt'), 0);
    Result.FBasePath := GetJsonString(AJSON, 'basePath');
    Result.FTotalSize := GetJsonInt64(AJSON, 'totalSize');
    Result.FCompressedSize := GetJsonInt64(AJSON, 'compressedSize');
    Result.FFileCount := GetJsonInteger(AJSON, 'fileCount');
    Result.FParentBackupId := GetJsonString(AJSON, 'parentBackupId');
    Result.FDescription := GetJsonString(AJSON, 'description');

    LFilesArray := GetJsonArray(AJSON, 'files');
    if Assigned(LFilesArray) then
      for I := 0 to LFilesArray.Count - 1 do
        Result.FFiles.Add(TBackupFileInfo.FromJSON(LFilesArray.Items[I] as TJSONObject));

    LTagsArray := GetJsonArray(AJSON, 'tags');
    if Assigned(LTagsArray) then
      for I := 0 to LTagsArray.Count - 1 do
        Result.FTags.Add(LTagsArray.Items[I].Value);
  except
    Result.Free;
    raise;
  end;
end;

procedure TBackupManifest.SaveToFile(const APath: string);
var
  LJSON: TJSONObject;
begin
  LJSON := ToJSON;
  try
    TFile.WriteAllText(APath, LJSON.ToJSON, TEncoding.UTF8);
  finally
    LJSON.Free;
  end;
end;

class function TBackupManifest.LoadFromFile(const APath: string): TBackupManifest;
var
  LContent: string;
  LJSON: TJSONObject;
begin
  LContent := TFile.ReadAllText(APath, TEncoding.UTF8);
  LJSON := TJSONObject.ParseJSONValue(LContent) as TJSONObject;
  try
    Result := FromJSON(LJSON);
  finally
    LJSON.Free;
  end;
end;

{ TBackupVersion }

function TBackupVersion.ToJSON: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('backupId', FBackupId);
  Result.AddPair('backupType', TJSONNumber.Create(Ord(FBackupType)));
  Result.AddPair('createdAt', DateToISO8601(FCreatedAt));
  Result.AddPair('fileCount', TJSONNumber.Create(FFileCount));
  Result.AddPair('totalSize', TJSONNumber.Create(FTotalSize));
  Result.AddPair('compressedSize', TJSONNumber.Create(FCompressedSize));
  Result.AddPair('description', FDescription);
  Result.AddPair('isLocal', TJSONBool.Create(FIsLocal));
  Result.AddPair('isCloud', TJSONBool.Create(FIsCloud));
  Result.AddPair('parentBackupId', FParentBackupId);
end;

class function TBackupVersion.FromJSON(AJSON: TJSONObject): TBackupVersion;
begin
  Result := TBackupVersion.Create;
  try
    Result.FBackupId := GetJsonString(AJSON, 'backupId');
    Result.FBackupType := TBackupType(GetJsonInteger(AJSON, 'backupType'));
    Result.FCreatedAt := JsonStringToDateTime(GetJsonString(AJSON, 'createdAt'), 0);
    Result.FFileCount := GetJsonInteger(AJSON, 'fileCount');
    Result.FTotalSize := GetJsonInt64(AJSON, 'totalSize');
    Result.FCompressedSize := GetJsonInt64(AJSON, 'compressedSize');
    Result.FDescription := GetJsonString(AJSON, 'description');
    Result.FIsLocal := AJSON.GetValue<Boolean>('isLocal', False);
    Result.FIsCloud := AJSON.GetValue<Boolean>('isCloud', False);
    Result.FParentBackupId := GetJsonString(AJSON, 'parentBackupId');
  except
    Result.Free;
    raise;
  end;
end;

{ TBackupProgress }

function TBackupProgress.ProgressPercent: Integer;
begin
  if TotalBytes > 0 then
    Result := (ProcessedBytes * 100) div TotalBytes
  else if TotalFiles > 0 then
    Result := (ProcessedFiles * 100) div TotalFiles
  else
    Result := 0;
end;

function TBackupProgress.FormattedProgress: string;
begin
  Result := Format('%d%% (%s / %s) - %s/s',
    [ProgressPercent,
     FormatFileSize(ProcessedBytes),
     FormatFileSize(TotalBytes),
     FormatFileSize(BytesPerSecond)]);
end;

{ TBackupConfig }

class function TBackupConfig.Default: TBackupConfig;
begin
  SetLength(Result.SourcePaths, 0);
  SetLength(Result.ExcludePatterns, 0);
  SetLength(Result.IncludePatterns, 0);
  Result.LocalBackupPath := TPath.Combine(TPath.GetHomePath, 'DeepBaseBackups');
  Result.CloudServiceURL := 'https://backup.DeepBase.cloud/v1';
  Result.CloudApiKey := '';
  Result.CloudBucket := 'default';
  Result.EncryptionKey := '';
  Result.EnableEncryption := False;
  Result.CompressionLevel := clNormal;
  Result.MaxVersionsToKeep := 10;
  Result.MaxBackupSizeGB := 100;
  Result.ScheduleType := stNone;
  Result.ScheduleTime := EncodeTime(2, 0, 0, 0);
  Result.ScheduleDayOfWeek := 1;
  Result.ScheduleDayOfMonth := 1;
end;

{ TBackupStatistics }

procedure TBackupStatistics.Reset;
begin
  TotalBackups := 0;
  SuccessfulBackups := 0;
  FailedBackups := 0;
  TotalBytesBackedUp := 0;
  TotalBytesRestored := 0;
  LastBackupTime := 0;
  LastRestoreTime := 0;
  AverageBackupDurationSec := 0;
end;

{ TFileChangeDetector }

constructor TFileChangeDetector.Create(const ABasePath: string);
begin
  inherited Create;
  FBasePath := ABasePath;
  FLastSnapshot := TDictionary<string, TBackupFileInfo>.Create;
  FLock := TCriticalSection.Create;
end;

destructor TFileChangeDetector.Destroy;
begin
  FreeAndNil(FLastSnapshot);
  FreeAndNil(FLock);
  inherited;
end;

function TFileChangeDetector.CalculateFileChecksum(const APath: string): string;
var
  LStream: TFileStream;
begin
  LStream := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  try
    Result := THashSHA2.GetHashString(LStream);
  finally
    LStream.Free;
  end;
end;

function TFileChangeDetector.ShouldInclude(const APath: string;
  const AIncludePatterns, AExcludePatterns: TArray<string>): Boolean;
var
  LPattern: string;
  LFileName: string;
begin
  LFileName := ExtractFileName(APath);

  for LPattern in AExcludePatterns do
    if TPath.MatchesPattern(LFileName, LPattern, False) then
      Exit(False);

  if Length(AIncludePatterns) = 0 then
    Exit(True);

  for LPattern in AIncludePatterns do
    if TPath.MatchesPattern(LFileName, LPattern, False) then
      Exit(True);

  Result := False;
end;

procedure TFileChangeDetector.TakeSnapshot(const AIncludePatterns,
  AExcludePatterns: TArray<string>);
var
  LFiles: TStringDynArray;
  LFile: string;
  LInfo: TBackupFileInfo;
  LRelPath: string;
begin
  FLock.Enter;
  try
    FLastSnapshot.Clear;

    if not TDirectory.Exists(FBasePath) then
      Exit;

    LFiles := TDirectory.GetFiles(FBasePath, '*', TSearchOption.soAllDirectories);
    for LFile in LFiles do
    begin
      if not ShouldInclude(LFile, AIncludePatterns, AExcludePatterns) then
        Continue;

      LRelPath := ExtractRelativePath(FBasePath + PathDelim, LFile);
      LInfo.RelativePath := LRelPath;
      LInfo.FileSize := TFile.GetSize(LFile);
      LInfo.ModifiedTime := TFile.GetLastWriteTime(LFile);
      LInfo.Checksum := CalculateFileChecksum(LFile);
      LInfo.ChangeType := fctAdded;

      FLastSnapshot.Add(LRelPath, LInfo);
    end;
  finally
    FLock.Leave;
  end;
end;

function TFileChangeDetector.DetectChanges(const AIncludePatterns,
  AExcludePatterns: TArray<string>): TList<TBackupFileInfo>;
var
  LFiles: TStringDynArray;
  LFile: string;
  LInfo, LOldInfo: TBackupFileInfo;
  LRelPath: string;
  LCurrentFiles: TDictionary<string, TBackupFileInfo>;
  LPair: TPair<string, TBackupFileInfo>;
begin
  Result := TList<TBackupFileInfo>.Create;
  LCurrentFiles := TDictionary<string, TBackupFileInfo>.Create;

  FLock.Enter;
  try
    try
      if not TDirectory.Exists(FBasePath) then
        Exit;

      LFiles := TDirectory.GetFiles(FBasePath, '*', TSearchOption.soAllDirectories);
      for LFile in LFiles do
      begin
        if not ShouldInclude(LFile, AIncludePatterns, AExcludePatterns) then
          Continue;

        LRelPath := ExtractRelativePath(FBasePath + PathDelim, LFile);
        LInfo.RelativePath := LRelPath;
        LInfo.FileSize := TFile.GetSize(LFile);
        LInfo.ModifiedTime := TFile.GetLastWriteTime(LFile);
        LInfo.Checksum := CalculateFileChecksum(LFile);

        if FLastSnapshot.TryGetValue(LRelPath, LOldInfo) then
        begin
          if LInfo.Checksum <> LOldInfo.Checksum then
          begin
            LInfo.ChangeType := fctModified;
            Result.Add(LInfo);
          end;
        end
        else
        begin
          LInfo.ChangeType := fctAdded;
          Result.Add(LInfo);
        end;

        LCurrentFiles.Add(LRelPath, LInfo);
      end;

      for LPair in FLastSnapshot do
      begin
        if not LCurrentFiles.ContainsKey(LPair.Key) then
        begin
          LInfo := LPair.Value;
          LInfo.ChangeType := fctDeleted;
          Result.Add(LInfo);
        end;
      end;

      FLastSnapshot.Clear;
      for LPair in LCurrentFiles do
        FLastSnapshot.Add(LPair.Key, LPair.Value);

    finally
      LCurrentFiles.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TFileChangeDetector.LoadSnapshot(const AManifest: TBackupManifest);
var
  I: Integer;
begin
  FLock.Enter;
  try
    FLastSnapshot.Clear;
    for I := 0 to AManifest.Files.Count - 1 do
      FLastSnapshot.Add(AManifest.Files[I].RelativePath, AManifest.Files[I]);
  finally
    FLock.Leave;
  end;
end;

procedure TFileChangeDetector.SaveSnapshot(AManifest: TBackupManifest);
var
  LPair: TPair<string, TBackupFileInfo>;
begin
  FLock.Enter;
  try
    AManifest.Files.Clear;
    AManifest.FFileCount := 0;
    AManifest.FTotalSize := 0;

    for LPair in FLastSnapshot do
      AManifest.AddFile(LPair.Value);
  finally
    FLock.Leave;
  end;
end;

{ TBackupCompressor }

constructor TBackupCompressor.Create(ALevel: TCompressionLevel);
begin
  inherited Create;
  FCompressionLevel := ALevel;
end;

function TBackupCompressor.GetZLibLevel: TZCompressionLevel;
begin
  case FCompressionLevel of
    clNone: Result := zcNone;
    clFast: Result := zcFastest;
    clNormal: Result := zcDefault;
    clMax: Result := zcMax;
  else
    Result := zcDefault;
  end;
end;

procedure TBackupCompressor.CompressFile(const ASourcePath, ADestPath: string);
var
  LSource, LDest: TFileStream;
begin
  LSource := TFileStream.Create(ASourcePath, fmOpenRead or fmShareDenyWrite);
  try
    LDest := TFileStream.Create(ADestPath, fmCreate);
    try
      CompressStream(LSource, LDest);
    finally
      LDest.Free;
    end;
  finally
    LSource.Free;
  end;
end;

procedure TBackupCompressor.DecompressFile(const ASourcePath, ADestPath: string);
var
  LSource, LDest: TFileStream;
begin
  LSource := TFileStream.Create(ASourcePath, fmOpenRead or fmShareDenyWrite);
  try
    LDest := TFileStream.Create(ADestPath, fmCreate);
    try
      DecompressStream(LSource, LDest);
    finally
      LDest.Free;
    end;
  finally
    LSource.Free;
  end;
end;

procedure TBackupCompressor.CompressStream(ASource, ADest: TStream);
begin
  if FCompressionLevel = clNone then
  begin
    ADest.CopyFrom(ASource, 0);
    Exit;
  end;

  ZCompressStream(ASource, ADest, GetZLibLevel);
end;

procedure TBackupCompressor.DecompressStream(ASource, ADest: TStream);
var
  LDecompressor: TZDecompressionStream;
  LBuffer: TBytes;
  LBytesRead: Integer;
begin
  LDecompressor := TZDecompressionStream.Create(ASource);
  try
    SetLength(LBuffer, 65536);
    repeat
      LBytesRead := LDecompressor.Read(LBuffer[0], Length(LBuffer));
      if LBytesRead > 0 then
        ADest.WriteBuffer(LBuffer[0], LBytesRead);
    until LBytesRead = 0;
  finally
    LDecompressor.Free;
  end;
end;

function TBackupCompressor.CompressBytes(const AData: TBytes): TBytes;
var
  LSource, LDest: TBytesStream;
begin
  LSource := TBytesStream.Create(AData);
  try
    LDest := TBytesStream.Create;
    try
      CompressStream(LSource, LDest);
      Result := LDest.Bytes;
      SetLength(Result, LDest.Size);
    finally
      LDest.Free;
    end;
  finally
    LSource.Free;
  end;
end;

function TBackupCompressor.DecompressBytes(const AData: TBytes): TBytes;
var
  LSource, LDest: TBytesStream;
begin
  LSource := TBytesStream.Create(AData);
  try
    LDest := TBytesStream.Create;
    try
      DecompressStream(LSource, LDest);
      Result := LDest.Bytes;
      SetLength(Result, LDest.Size);
    finally
      LDest.Free;
    end;
  finally
    LSource.Free;
  end;
end;

procedure TBackupCompressor.CreateArchive(const AArchivePath: string;
  const AFiles: TList<TBackupFileInfo>; const ABasePath: string;
  AProgressCallback: TProc<Integer, Integer>);
var
  LZip: TZipFile;
  I: Integer;
  LFullPath: string;
begin
  LZip := TZipFile.Create;
  try
    LZip.Open(AArchivePath, zmWrite);
    try
      for I := 0 to AFiles.Count - 1 do
      begin
        if AFiles[I].ChangeType <> fctDeleted then
        begin
          LFullPath := TPath.Combine(ABasePath, AFiles[I].RelativePath);
          if TFile.Exists(LFullPath) then
            LZip.Add(LFullPath, AFiles[I].RelativePath);
        end;

        if Assigned(AProgressCallback) then
          AProgressCallback(I + 1, AFiles.Count);
      end;
    finally
      LZip.Close;
    end;
  finally
    LZip.Free;
  end;
end;

procedure TBackupCompressor.ExtractArchive(const AArchivePath, ADestPath: string;
  AProgressCallback: TProc<Integer, Integer>);
var
  LZip: TZipFile;
  I: Integer;
  LEntryName, LDestPath, LRootClean, LCanonicalRoot: string;
  LVolFlag: DWORD;
  LBytes: TBytes;
  LPinnedDirs: TDictionary<string, THandle>;
  LPair: TPair<string, THandle>;
  LTargetDirH: THandle;

  function BuildSafeDestination(const AEntryName: string): string;
  var
    LRoot, LEntry: string;
  begin
    LEntry := StringReplace(AEntryName, '/', PathDelim, [rfReplaceAll]);
    LEntry := StringReplace(LEntry, '\', PathDelim, [rfReplaceAll]);
    if (LEntry = '') or (ExtractFileDrive(LEntry) <> '') or (Pos(':', LEntry) > 0) or
       LEntry.StartsWith(PathDelim) or LEntry.StartsWith('/') or
       LEntry.StartsWith('\') then
      raise Exception.CreateFmt('Unsafe backup archive entry path: %s', [AEntryName]);
    LRoot := IncludeTrailingPathDelimiter(LRootClean);
    Result := TPath.GetFullPath(TPath.Combine(LRoot, LEntry));
    if not SameText(Copy(Result, 1, Length(LRoot)), LRoot) then
      raise Exception.CreateFmt('Backup archive entry escapes destination directory: %s', [AEntryName]);
  end;

  procedure AssertDirHandleSafe(AHandle: THandle; const ALabel: string);
  var
    LInfo: TByHandleFileInformation;
  begin
    FillChar(LInfo, SizeOf(LInfo), 0);
    if (not GetFileInformationByHandle(AHandle, LInfo)) or
       ((LInfo.dwFileAttributes and FILE_ATTRIBUTE_DIRECTORY) = 0) or
       ((LInfo.dwFileAttributes and FILE_ATTRIBUTE_REPARSE_POINT_FLAG) <> 0) then
      raise EDbSyncSecurityException.CreateFmt('Reparse point or non-directory rejected: "%s"', [ALabel]);
  end;

  procedure RaiseNtOpenFailure(AStatus: Cardinal; const ALabel: string; AExpectDir: Boolean);
  begin
    if IsReparseOrDirMismatchStatus(AStatus, AExpectDir) then
      raise EDbSyncSecurityException.CreateFmt('Reparse point or path-type mismatch rejected (NTSTATUS=0x%x): "%s"', [AStatus, ALabel]);
    raise EDbSyncSecurityException.CreateFmt('Failed to open path safely (NTSTATUS=0x%x): "%s"', [AStatus, ALabel]);
  end;

  procedure PrepareAndPinDestRoot;
  var
    LFullDest, LDrive, LNtRoot, LCur, LRootFinal: string;
    LSeg: string;
    LParts: TList<string>;
    J: Integer;
    LStatus: Cardinal;
    LParentH, LChildH: THandle;
    LOpts: DWORD;
  begin
    LFullDest := TPath.GetFullPath(ADestPath);
    LDrive := ExtractFileDrive(LFullDest);
    LRootClean := ExcludeTrailingPathDelimiter(LFullDest);
    if (LDrive = '') or SameText(LRootClean, LDrive) then
      raise EDbSyncSecurityException.CreateFmt('Unsafe backup destination root: "%s"', [ADestPath]);
    LParts := TList<string>.Create;
    try
      for LSeg in Copy(LRootClean, Length(LDrive) + 2, MaxInt).Split([PathDelim]) do
        if LSeg <> '' then
        begin
          ValidateSingleSegment(LSeg, ADestPath);
          LParts.Add(LSeg);
        end;
      if LParts.Count = 0 then
        raise EDbSyncSecurityException.CreateFmt('Unsafe backup destination root: "%s"', [ADestPath]);
      if LDrive.StartsWith('\\') then
        LNtRoot := '\??\UNC\' + Copy(LDrive, 3, MaxInt) + '\'
      else
        LNtRoot := '\??\' + LDrive + '\';
      LOpts := FILE_DIRECTORY_FILE_OPT or FILE_OPEN_REPARSE_POINT_OPT or FILE_SYNCHRONOUS_IO_NONALERT_OPT;
      LStatus := NtOpenRelative(0, LNtRoot, DIR_TRAVERSE_ATTR_ACCESS,
        FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE, FILE_OPEN_DISP, LOpts, LParentH);
      if LongInt(LStatus) < 0 then
        RaiseNtOpenFailure(LStatus, LDrive, True);
      try
        LCur := LDrive;
        for J := 0 to LParts.Count - 2 do
        begin
          LCur := LCur + PathDelim + LParts[J];
          AssertDirHandleSafe(LParentH, LCur);
          LStatus := NtOpenRelative(LParentH, LParts[J], DIR_TRAVERSE_ATTR_ACCESS,
            FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE, FILE_OPEN_DISP, LOpts, LChildH);
          if LStatus = STATUS_OBJECT_NAME_NOT_FOUND_CODE then
            LStatus := NtOpenRelative(LParentH, LParts[J], DIR_TRAVERSE_ATTR_ACCESS,
              FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE, FILE_OPEN_IF_DISP, LOpts, LChildH);
          if LongInt(LStatus) < 0 then
            RaiseNtOpenFailure(LStatus, LCur, True);
          try
            AssertDirHandleSafe(LChildH, LCur);
          except
            CloseHandle(LChildH);
            raise;
          end;
          CloseHandle(LParentH);
          LParentH := LChildH;
        end;
        AssertDirHandleSafe(LParentH, LRootClean);
        LStatus := NtOpenRelative(LParentH, LParts[LParts.Count - 1], DIR_PIN_ACCESS,
          FILE_SHARE_READ, FILE_OPEN_IF_DISP, LOpts, LChildH);
        if LongInt(LStatus) < 0 then
          RaiseNtOpenFailure(LStatus, LRootClean, True);
      finally
        CloseHandle(LParentH);
      end;
      try
        AssertDirHandleSafe(LChildH, LRootClean);
        LVolFlag := VOLUME_NAME_DOS_FLAG;
        if GetFinalPathNameByHandleW(LChildH, nil, 0, LVolFlag) = 0 then
          LVolFlag := VOLUME_NAME_NT_FLAG;
        LRootFinal := QueryFinalPathByHandle(LChildH, LVolFlag);
        LCanonicalRoot := IncludeTrailingPathDelimiter(LRootFinal);
        LPinnedDirs.Add(UpperCase(LRootClean), LChildH);
      except
        CloseHandle(LChildH);
        raise;
      end;
    finally
      LParts.Free;
    end;
  end;

  function EnsureAndPinSubdir(const ATargetDir: string): THandle;
  var
    LClean, LRel, LCur, LKey, LFinal, LSeg: string;
    LParentH, LChildH: THandle;
    LStatus: Cardinal;
    LOpts: DWORD;
  begin
    LClean := ExcludeTrailingPathDelimiter(TPath.GetFullPath(ATargetDir));
    Result := LPinnedDirs[UpperCase(LRootClean)];
    AssertDirHandleSafe(Result, LRootClean);
    if SameText(LClean, LRootClean) then
      Exit;
    if not LClean.StartsWith(IncludeTrailingPathDelimiter(LRootClean), True) then
      raise EDbSyncSecurityException.CreateFmt('Backup subdirectory escapes destination root: "%s"', [ATargetDir]);
    LRel := Copy(LClean, Length(LRootClean) + 2, MaxInt);
    LOpts := FILE_DIRECTORY_FILE_OPT or FILE_OPEN_REPARSE_POINT_OPT or FILE_SYNCHRONOUS_IO_NONALERT_OPT;
    LParentH := Result;
    LCur := LRootClean;
    for LSeg in LRel.Split([PathDelim]) do
    begin
      if LSeg = '' then Continue;
      ValidateSingleSegment(LSeg, ATargetDir);
      LCur := LCur + PathDelim + LSeg;
      LKey := UpperCase(LCur);
      AssertDirHandleSafe(LParentH, LCur);
      if LPinnedDirs.TryGetValue(LKey, LChildH) then
        AssertDirHandleSafe(LChildH, LCur)
      else
      begin
        LStatus := NtOpenRelative(LParentH, LSeg, DIR_PIN_ACCESS,
          FILE_SHARE_READ, FILE_OPEN_IF_DISP, LOpts, LChildH);
        if LongInt(LStatus) < 0 then
          RaiseNtOpenFailure(LStatus, LCur, True);
        try
          AssertDirHandleSafe(LChildH, LCur);
          LFinal := IncludeTrailingPathDelimiter(QueryFinalPathByHandle(LChildH, LVolFlag));
          if not LFinal.StartsWith(LCanonicalRoot, True) then
            raise EDbSyncSecurityException.CreateFmt('Directory resolves outside destination root: "%s"', [LCur]);
          LPinnedDirs.Add(LKey, LChildH);
        except
          CloseHandle(LChildH);
          raise;
        end;
      end;
      LParentH := LChildH;
    end;
    Result := LParentH;
  end;

  procedure WriteVerifiedFile(AParentDirH: THandle; const AFileName, AFilePath: string; const AData: TBytes);
  var
    LFileH, LMetaH: THandle;
    LCreatedNew: Boolean;
    LStatus: Cardinal;
    LChunk, LWritten, LOpts: DWORD;
    LInfo: TByHandleFileInformation;
    LFileFinal: string;
    LDisp: TFileDispositionInfo;
    LOffset: Integer;
  begin
    ValidateSingleSegment(AFileName, AFilePath);
    AssertDirHandleSafe(AParentDirH, ExtractFileDir(AFilePath));
    LOpts := FILE_NON_DIRECTORY_FILE_OPT or FILE_OPEN_REPARSE_POINT_OPT or FILE_SYNCHRONOUS_IO_NONALERT_OPT;
    LCreatedNew := True;
    LStatus := NtOpenRelative(AParentDirH, AFileName, FILE_RW_ACCESS or DELETE_ACCESS_FLAG,
      FILE_SHARE_READ, FILE_CREATE_DISP, LOpts, LFileH);
    if LStatus = STATUS_OBJECT_NAME_COLLISION_CODE then
    begin
      LCreatedNew := False;
      LStatus := NtOpenRelative(AParentDirH, AFileName, FILE_RW_ACCESS,
        FILE_SHARE_READ, FILE_OPEN_DISP, LOpts, LFileH);
    end;
    if LongInt(LStatus) < 0 then
    begin
      if IsReparseOrDirMismatchStatus(LStatus, False) then
        raise EDbSyncSecurityException.CreateFmt('Reparse point or directory rejected at file destination (NTSTATUS=0x%x): "%s"', [LStatus, AFilePath]);
      if NtOpenRelative(AParentDirH, AFileName, FILE_READ_ATTRIBUTES,
           FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
           FILE_OPEN_DISP, FILE_OPEN_REPARSE_POINT_OPT, LMetaH) = 0 then
      begin
        try
          FillChar(LInfo, SizeOf(LInfo), 0);
          if GetFileInformationByHandle(LMetaH, LInfo) and
             ((LInfo.dwFileAttributes and (FILE_ATTRIBUTE_REPARSE_POINT_FLAG or FILE_ATTRIBUTE_DIRECTORY)) <> 0) then
            raise EDbSyncSecurityException.CreateFmt('Reparse point or directory rejected at file destination: "%s"', [AFilePath]);
        finally
          CloseHandle(LMetaH);
        end;
      end;
      System.SysUtils.RaiseLastOSError(Integer(RtlNtStatusToDosError(LongInt(LStatus))));
    end;
    try
      FillChar(LInfo, SizeOf(LInfo), 0);
      if (not GetFileInformationByHandle(LFileH, LInfo)) or
         ((LInfo.dwFileAttributes and (FILE_ATTRIBUTE_REPARSE_POINT_FLAG or FILE_ATTRIBUTE_DIRECTORY)) <> 0) then
        raise EDbSyncSecurityException.CreateFmt('Reparse point or directory rejected at file destination: "%s"', [AFilePath]);
      if LInfo.nNumberOfLinks > 1 then
        raise EDbSyncSecurityException.CreateFmt('Hard-linked file rejected at file destination: "%s"', [AFilePath]);
      LFileFinal := QueryFinalPathByHandle(LFileH, LVolFlag);
      if not LFileFinal.StartsWith(LCanonicalRoot, True) then
      begin
        if LCreatedNew then
        begin
          LDisp.DeleteFile := True;
          if not SetFileInformationByHandleW(LFileH, FILE_DISPOSITION_INFO_CLASS, @LDisp, SizeOf(LDisp)) then
            raise EDbSyncSecurityException.CreateFmt('Failed to remove newly created out-of-root file (error %d): "%s"', [GetLastError, AFilePath]);
        end;
        raise EDbSyncSecurityException.CreateFmt('Reparse point escape rejected at file destination: "%s"', [AFilePath]);
      end;
      if not LCreatedNew then
      begin
        if (SetFilePointer(LFileH, 0, nil, FILE_BEGIN) = INVALID_SET_FILE_PTR_FLAG) and (GetLastError <> NO_ERROR) then
          RaiseLastOSError;
        if not SetEndOfFile(LFileH) then
          RaiseLastOSError;
      end;
      LOffset := 0;
      while LOffset < Length(AData) do
      begin
        LChunk := DWORD(Length(AData) - LOffset);
        if (not WriteFile(LFileH, AData[LOffset], LChunk, LWritten, nil)) or (LWritten = 0) then
          RaiseLastOSError;
        Inc(LOffset, LWritten);
      end;
    finally
      CloseHandle(LFileH);
    end;
  end;

begin
  LPinnedDirs := TDictionary<string, THandle>.Create;
  try
    PrepareAndPinDestRoot;
    LZip := TZipFile.Create;
    try
      LZip.Open(AArchivePath, zmRead);
      try
        for I := 0 to LZip.FileCount - 1 do
        begin
          LEntryName := LZip.FileName[I];
          LDestPath := BuildSafeDestination(LEntryName);
          if LEntryName.EndsWith('/') or LEntryName.EndsWith('\') then
            EnsureAndPinSubdir(LDestPath)
          else
          begin
            LTargetDirH := EnsureAndPinSubdir(TPath.GetDirectoryName(LDestPath));
            LZip.Read(I, LBytes);
            WriteVerifiedFile(LTargetDirH, ExtractFileName(LDestPath), LDestPath, LBytes);
          end;
          if Assigned(AProgressCallback) then
            AProgressCallback(I + 1, LZip.FileCount);
        end;
      finally
        LZip.Close;
      end;
    finally
      LZip.Free;
    end;
  finally
    for LPair in LPinnedDirs do
      CloseHandle(LPair.Value);
    LPinnedDirs.Free;
  end;
end;

{ TBackupEncryptor }

constructor TBackupEncryptor.Create(const APassword: string);
begin
  inherited Create;
  FPassword := APassword;
end;

destructor TBackupEncryptor.Destroy;
begin
  inherited;
end;

procedure TBackupEncryptor.EncryptFile(const ASourcePath, ADestPath: string);
var
  LSource, LDest: TFileStream;
begin
  LSource := TFileStream.Create(ASourcePath, fmOpenRead or fmShareDenyWrite);
  try
    LDest := TFileStream.Create(ADestPath, fmCreate);
    try
      EncryptStream(LSource, LDest);
    finally
      LDest.Free;
    end;
  finally
    LSource.Free;
  end;
end;

procedure TBackupEncryptor.DecryptFile(const ASourcePath, ADestPath: string);
var
  LSource, LDest: TFileStream;
begin
  LSource := TFileStream.Create(ASourcePath, fmOpenRead or fmShareDenyWrite);
  try
    LDest := TFileStream.Create(ADestPath, fmCreate);
    try
      DecryptStream(LSource, LDest);
    finally
      LDest.Free;
    end;
  finally
    LSource.Free;
  end;
end;

procedure TBackupEncryptor.EncryptStream(ASource, ADest: TStream);
var
  LData: TBytes;
begin
  SetLength(LData, ASource.Size);
  ASource.Position := 0;
  ASource.ReadBuffer(LData[0], Length(LData));

  LData := EncryptBytes(LData);

  ADest.WriteBuffer(LData[0], Length(LData));
end;

procedure TBackupEncryptor.DecryptStream(ASource, ADest: TStream);
var
  LData: TBytes;
begin
  SetLength(LData, ASource.Size);
  ASource.Position := 0;
  ASource.ReadBuffer(LData[0], Length(LData));

  LData := DecryptBytes(LData);

  ADest.WriteBuffer(LData[0], Length(LData));
end;

function TBackupEncryptor.EncryptBytes(const AData: TBytes): TBytes;
begin
  if (Length(AData) = 0) or (FPassword = '') then
  begin
    SetLength(Result, 0);
    Exit;
  end;
  Result := TSimpleCrypto.EncryptBytes(AData, FPassword);
end;

function TBackupEncryptor.DecryptBytes(const AData: TBytes): TBytes;
begin
  if (Length(AData) = 0) or (FPassword = '') then
  begin
    SetLength(Result, 0);
    Exit;
  end;
  Result := TSimpleCrypto.DecryptBytes(AData, FPassword);
end;

end.
