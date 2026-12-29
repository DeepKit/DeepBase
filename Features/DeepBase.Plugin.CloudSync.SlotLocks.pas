{ ============================================================================
  DeepBase.Plugin.CloudSync.SlotLocks - Per-Slot OS Locks, Leases & Anchor

  Gate 0:
  1. 复用检查：现有最近邻是 Features/DeepBase.Plugin.CloudSync.pas（单文件已 1432 行，
     仅用 Local\ 命名互斥体且无 per-slot 目录、trial.owner/reader 租约与注册表双锚）。
  2. 不复用理由：把操作系统文件锁、在读租约、试运行归属锁与双防降级锚点拆出，既避免
     CloudSync.pas 逼近 2000 行红线，也让多实例并发与 portable.flag 免注册表语义可独立单测。
  3. 落位：DeepBase/Features/DeepBase.Plugin.CloudSync.SlotLocks.pas（已登记入 DeepBasePlatform.dpk）。
  ============================================================================ }

unit DeepBase.Plugin.CloudSync.SlotLocks;

interface

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  System.Win.Registry,
  {$ENDIF}
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  DeepBase.Plugin.OfficialKeys;

type
  THighWaterAnchor = record
    MaxSeenGen: Int64;
    MaxSeenSha256: string;
    ConflictDetected: Boolean;
    HasAnyStore: Boolean;
  end;

  { Exclusive non-blocking OS file lock (slot.lock). Never held across HTTP I/O. }
  TPluginSlotFileLock = class
  private
    FPath: string;
    FHandle: THandle;
    FHeld: Boolean;
  public
    constructor Create(const APath: string);
    destructor Destroy; override;
    function TryAcquire: Boolean;
    procedure Release;
    property Held: Boolean read FHeld;
    property LockPath: string read FPath;
  end;

  { Exclusive OS lease proving which running process owns the current TrialGen. }
  TPluginTrialOwnerLease = class
  private
    FPath: string;
    FHandle: THandle;
    FAttemptId: string;
    FOwnsLease: Boolean;
  public
    constructor Create(const APath: string);
    destructor Destroy; override;
    function TryAcquire(const AAttemptId: string): Boolean;
    function IsHeldByOtherProcess: Boolean;
    procedure Release;
    property OwnsLease: Boolean read FOwnsLease;
    property AttemptId: string read FAttemptId;
  end;

  { OS reader lease preventing startup GC from deleting an active versions\<gen>\ folder. }
  TPluginGenerationReaderLease = class
  private
    FLeasesDir: string;
    FGeneration: Int64;
    FPath: string;
    FHandle: THandle;
    FHeld: Boolean;
  public
    constructor Create(const ALeasesDir: string);
    destructor Destroy; override;
    function Acquire(AGeneration: Int64): Boolean;
    procedure Release;
    class function IsGenerationLeased(const ALeasesDir: string; AGeneration: Int64): Boolean; static;
    property Held: Boolean read FHeld;
    property Generation: Int64 read FGeneration;
  end;

  { Paired (max_seen_gen, max_seen_sha256) anti-rollback store.
    Standard mode: sync_state.json + HKCU\Software\DeepKit\<AppId>\PluginSlots\<channel>.
    Portable mode (portable.flag): NEVER touches HKCU; uses caller DB callbacks only. }
  TPluginHighWaterStore = class
  private
    FAppId: string;
    FChannel: string;
    FPortableMode: Boolean;
    FRegBaseKey: string;
    function ReadHkcu(out AGen: Int64; out ASha: string): Boolean;
    function WriteHkcu(AGen: Int64; const ASha: string): Boolean;
  public
    constructor Create(const AAppId, AChannel: string; APortableMode: Boolean;
      const ACustomRegSubKey: string = '');
    function Reconcile(AStateGen: Int64; const AStateSha: string;
      AHostFloorGen: Int64;
      const AOnReadExtGen: TFunc<Int64>;
      const AOnReadExtSha: TFunc<string>): THighWaterAnchor;
    function Persist(AGen: Int64; const ASha: string;
      const AOnWriteExtGen: TProc<Int64>;
      const AOnWriteExtSha: TProc<string>): Boolean;
    property PortableMode: Boolean read FPortableMode;
    property RegistrySubKey: string read FRegBaseKey;
  end;

function ResolvePluginSlotRootDir(const ABaseStorageRoot, AAppId, AChannel: string): string;
function SanitizeSlotFileToken(const AValue: string): string;

implementation

function SanitizeSlotFileToken(const AValue: string): string;
var
  I: Integer;
  C: Char;
begin
  Result := '';
  for I := 1 to Length(AValue) do
  begin
    C := AValue[I];
    if CharInSet(C, ['a'..'z', 'A'..'Z', '0'..'9', '-', '_']) then
      Result := Result + C
    else
      Result := Result + '_';
  end;
  if Result = '' then
    Result := 'default';
end;

function ResolvePluginSlotRootDir(const ABaseStorageRoot, AAppId, AChannel: string): string;
var
  LBase, LLocal, LApp: string;
begin
  if not IsValidPluginChannelName(AChannel) then
    raise EArgumentException.CreateFmt(
      'Invalid plugin channel name "%s": must match ^[a-z0-9][a-z0-9-]{0,47}$', [AChannel]);
  LBase := Trim(ABaseStorageRoot);
  if LBase = '' then
  begin
    LLocal := GetEnvironmentVariable('LOCALAPPDATA');
    if LLocal = '' then
      LLocal := TPath.GetHomePath;
    LApp := Trim(AAppId);
    if LApp = '' then
      LApp := 'DeepBaseApp';
    LBase := TPath.Combine(TPath.Combine(LLocal, LApp), 'Plugins');
  end;
  // Exact lowercase channel name as directory (zero lossy sanitization)
  Result := TPath.Combine(TPath.Combine(LBase, 'slots'), AChannel);
end;

function TryOpenExclusiveFile(const APath: string; out AHandle: THandle): Boolean;
begin
  {$IFDEF MSWINDOWS}
  AHandle := CreateFileW(
    PWideChar(APath),
    GENERIC_READ or GENERIC_WRITE,
    0, // dwShareMode = 0: strict OS exclusive ownership
    nil,
    OPEN_ALWAYS,
    FILE_ATTRIBUTE_NORMAL,
    0);
  Result := (AHandle <> INVALID_HANDLE_VALUE) and (AHandle <> 0);
  if not Result then
    AHandle := INVALID_HANDLE_VALUE;
  {$ELSE}
  AHandle := 0;
  Result := True;
  {$ENDIF}
end;

{ TPluginSlotFileLock }

constructor TPluginSlotFileLock.Create(const APath: string);
begin
  inherited Create;
  FPath := APath;
  FHandle := INVALID_HANDLE_VALUE;
  FHeld := False;
end;

destructor TPluginSlotFileLock.Destroy;
begin
  Release;
  inherited Destroy;
end;

function TPluginSlotFileLock.TryAcquire: Boolean;
begin
  if FHeld then
    Exit(True);
  ForceDirectories(ExtractFileDir(FPath));
  FHeld := TryOpenExclusiveFile(FPath, FHandle);
  Result := FHeld;
end;

procedure TPluginSlotFileLock.Release;
begin
  {$IFDEF MSWINDOWS}
  if FHeld and (FHandle <> INVALID_HANDLE_VALUE) and (FHandle <> 0) then
    CloseHandle(FHandle);
  FHandle := INVALID_HANDLE_VALUE;
  {$ENDIF}
  FHeld := False;
end;

{ TPluginTrialOwnerLease }

constructor TPluginTrialOwnerLease.Create(const APath: string);
begin
  inherited Create;
  FPath := APath;
  FHandle := INVALID_HANDLE_VALUE;
  FOwnsLease := False;
  FAttemptId := '';
end;

destructor TPluginTrialOwnerLease.Destroy;
begin
  Release;
  inherited Destroy;
end;

function TPluginTrialOwnerLease.TryAcquire(const AAttemptId: string): Boolean;
var
  LBytes: TBytes;
  LWritten: DWORD;
begin
  if FOwnsLease then
    Exit(True);
  ForceDirectories(ExtractFileDir(FPath));
  if not TryOpenExclusiveFile(FPath, FHandle) then
    Exit(False);
  FOwnsLease := True;
  FAttemptId := AAttemptId;
  {$IFDEF MSWINDOWS}
  LBytes := TEncoding.UTF8.GetBytes(AAttemptId);
  SetFilePointer(FHandle, 0, nil, FILE_BEGIN);
  SetEndOfFile(FHandle);
  if Length(LBytes) > 0 then
    WriteFile(FHandle, LBytes[0], DWORD(Length(LBytes)), LWritten, nil);
  FlushFileBuffers(FHandle);
  {$ENDIF}
  Result := True;
end;

function TPluginTrialOwnerLease.IsHeldByOtherProcess: Boolean;
var
  LProbe: THandle;
begin
  if FOwnsLease then
    Exit(False);
  if not TFile.Exists(FPath) then
    Exit(False);
  if TryOpenExclusiveFile(FPath, LProbe) then
  begin
    {$IFDEF MSWINDOWS}
    CloseHandle(LProbe);
    {$ENDIF}
    Result := False;
  end
  else
    Result := True;
end;

procedure TPluginTrialOwnerLease.Release;
begin
  {$IFDEF MSWINDOWS}
  if FOwnsLease and (FHandle <> INVALID_HANDLE_VALUE) and (FHandle <> 0) then
    CloseHandle(FHandle);
  FHandle := INVALID_HANDLE_VALUE;
  {$ENDIF}
  FOwnsLease := False;
  FAttemptId := '';
end;

{ TPluginGenerationReaderLease }

constructor TPluginGenerationReaderLease.Create(const ALeasesDir: string);
begin
  inherited Create;
  FLeasesDir := ALeasesDir;
  FGeneration := 0;
  FHandle := INVALID_HANDLE_VALUE;
  FHeld := False;
end;

destructor TPluginGenerationReaderLease.Destroy;
begin
  Release;
  inherited Destroy;
end;

function TPluginGenerationReaderLease.Acquire(AGeneration: Int64): Boolean;
var
  LG: TGUID;
  LPid: Cardinal;
begin
  if FHeld and (FGeneration = AGeneration) then
    Exit(True);
  Release;
  if AGeneration <= 0 then
    Exit(False);
  ForceDirectories(FLeasesDir);
  CreateGUID(LG);
  {$IFDEF MSWINDOWS}
  LPid := GetCurrentProcessId;
  {$ELSE}
  LPid := 0;
  {$ENDIF}
  FPath := TPath.Combine(FLeasesDir,
    Format('reader_%d_%d_%s.lease', [AGeneration, LPid, GUIDToString(LG).Replace('{', '').Replace('}', '')]));
  if TryOpenExclusiveFile(FPath, FHandle) then
  begin
    FGeneration := AGeneration;
    FHeld := True;
    Exit(True);
  end;
  FPath := '';
  Result := False;
end;

procedure TPluginGenerationReaderLease.Release;
begin
  {$IFDEF MSWINDOWS}
  if FHeld and (FHandle <> INVALID_HANDLE_VALUE) and (FHandle <> 0) then
    CloseHandle(FHandle);
  FHandle := INVALID_HANDLE_VALUE;
  {$ENDIF}
  if FPath <> '' then
  begin
    try
      if TFile.Exists(FPath) then
        TFile.Delete(FPath);
    except
      // Another observer may probe transiently; leave stale file for GC
    end;
    FPath := '';
  end;
  FHeld := False;
  FGeneration := 0;
end;

class function TPluginGenerationReaderLease.IsGenerationLeased(
  const ALeasesDir: string; AGeneration: Int64): Boolean;
var
  LFiles: TArray<string>;
  LFile: string;
  LProbe: THandle;
begin
  Result := False;
  if (AGeneration <= 0) or (not TDirectory.Exists(ALeasesDir)) then
    Exit;
  LFiles := TDirectory.GetFiles(ALeasesDir, Format('reader_%d_*.lease', [AGeneration]));
  for LFile in LFiles do
  begin
    if TryOpenExclusiveFile(LFile, LProbe) then
    begin
      {$IFDEF MSWINDOWS}
      CloseHandle(LProbe);
      {$ENDIF}
      try TFile.Delete(LFile); except end;
    end
    else
      Exit(True);
  end;
end;

{ TPluginHighWaterStore }

constructor TPluginHighWaterStore.Create(const AAppId, AChannel: string;
  APortableMode: Boolean; const ACustomRegSubKey: string);
begin
  inherited Create;
  FAppId := Trim(AAppId);
  FChannel := Trim(AChannel);
  FPortableMode := APortableMode;
  if Trim(ACustomRegSubKey) <> '' then
    FRegBaseKey := Trim(ACustomRegSubKey)
  else
    FRegBaseKey := Format('Software\DeepKit\%s\PluginSlots\%s',
      [SanitizeSlotFileToken(FAppId), FChannel]);
end;

function TPluginHighWaterStore.ReadHkcu(out AGen: Int64; out ASha: string): Boolean;
{$IFDEF MSWINDOWS}
var
  LReg: TRegistry;
  LGenStr: string;
begin
  Result := False;
  AGen := 0;
  ASha := '';
  if FPortableMode then
    Exit;
  LReg := TRegistry.Create(KEY_READ);
  try
    LReg.RootKey := HKEY_CURRENT_USER;
    if LReg.OpenKeyReadOnly(FRegBaseKey) then
    try
      if LReg.ValueExists('MaxSeenGen') then
      begin
        LGenStr := LReg.ReadString('MaxSeenGen');
        TryStrToInt64(LGenStr, AGen);
      end;
      if LReg.ValueExists('MaxSeenSha256') then
        ASha := LowerCase(Trim(LReg.ReadString('MaxSeenSha256')));
      Result := AGen > 0;
    finally
      LReg.CloseKey;
    end;
  except
    Result := False;
  end;
  LReg.Free;
end;
{$ELSE}
begin
  Result := False;
  AGen := 0;
  ASha := '';
end;
{$ENDIF}

function TPluginHighWaterStore.WriteHkcu(AGen: Int64; const ASha: string): Boolean;
{$IFDEF MSWINDOWS}
var
  LReg: TRegistry;
begin
  Result := False;
  if FPortableMode or (AGen <= 0) then
    Exit(FPortableMode);
  LReg := TRegistry.Create(KEY_WRITE);
  try
    LReg.RootKey := HKEY_CURRENT_USER;
    if LReg.OpenKey(FRegBaseKey, True) then
    try
      LReg.WriteString('MaxSeenGen', IntToStr(AGen));
      LReg.WriteString('MaxSeenSha256', LowerCase(Trim(ASha)));
      Result := True;
    finally
      LReg.CloseKey;
    end;
  except
    Result := False;
  end;
  LReg.Free;
end;
{$ELSE}
begin
  Result := True;
end;
{$ENDIF}

function TPluginHighWaterStore.Reconcile(AStateGen: Int64; const AStateSha: string;
  AHostFloorGen: Int64; const AOnReadExtGen: TFunc<Int64>;
  const AOnReadExtSha: TFunc<string>): THighWaterAnchor;
var
  LMirGen, LExtGen: Int64;
  LMirSha, LExtSha, LStSha: string;
  LHasMir: Boolean;
begin
  Result := Default(THighWaterAnchor);
  LStSha := LowerCase(Trim(AStateSha));
  LExtGen := 0;
  LExtSha := '';
  if Assigned(AOnReadExtGen) then
    LExtGen := AOnReadExtGen();
  if Assigned(AOnReadExtSha) then
    LExtSha := LowerCase(Trim(AOnReadExtSha()));

  LHasMir := ReadHkcu(LMirGen, LMirSha);
  Result.HasAnyStore := (AStateGen > 0) or (LExtGen > 0) or LHasMir;

  // Start from highest candidate gen across state file, host DB, HKCU mirror, and compile-time floor
  Result.MaxSeenGen := AHostFloorGen;
  Result.MaxSeenSha256 := '';

  if AStateGen > Result.MaxSeenGen then
  begin
    Result.MaxSeenGen := AStateGen;
    Result.MaxSeenSha256 := LStSha;
  end
  else if (AStateGen = Result.MaxSeenGen) and (AStateGen > 0) and (LStSha <> '') then
    Result.MaxSeenSha256 := LStSha;

  if LExtGen > Result.MaxSeenGen then
  begin
    Result.MaxSeenGen := LExtGen;
    Result.MaxSeenSha256 := LExtSha;
  end
  else if (LExtGen = Result.MaxSeenGen) and (LExtGen > 0) and (LExtSha <> '') then
  begin
    if (Result.MaxSeenSha256 <> '') and (not SameText(Result.MaxSeenSha256, LExtSha)) then
      Result.ConflictDetected := True
    else if Result.MaxSeenSha256 = '' then
      Result.MaxSeenSha256 := LExtSha;
  end;

  if LHasMir then
  begin
    if LMirGen > Result.MaxSeenGen then
    begin
      Result.MaxSeenGen := LMirGen;
      Result.MaxSeenSha256 := LMirSha;
    end
    else if (LMirGen = Result.MaxSeenGen) and (LMirSha <> '') then
    begin
      if (Result.MaxSeenSha256 <> '') and (not SameText(Result.MaxSeenSha256, LMirSha)) then
        Result.ConflictDetected := True
      else if Result.MaxSeenSha256 = '' then
        Result.MaxSeenSha256 := LMirSha;
    end;
  end;

  // Repair surviving HKCU mirror when missing/behind (non-portable mode only)
  if (not FPortableMode) and (not Result.ConflictDetected) and
     (Result.MaxSeenGen > 0) and (Result.MaxSeenGen > LMirGen) then
    WriteHkcu(Result.MaxSeenGen, Result.MaxSeenSha256);
end;

function TPluginHighWaterStore.Persist(AGen: Int64; const ASha: string;
  const AOnWriteExtGen: TProc<Int64>;
  const AOnWriteExtSha: TProc<string>): Boolean;
var
  LCleanSha: string;
begin
  LCleanSha := LowerCase(Trim(ASha));
  Result := True;
  if AGen <= 0 then
    Exit;
  if Assigned(AOnWriteExtGen) then
    AOnWriteExtGen(AGen);
  if Assigned(AOnWriteExtSha) then
    AOnWriteExtSha(LCleanSha);
  if not FPortableMode then
    WriteHkcu(AGen, LCleanSha);
end;

end.
