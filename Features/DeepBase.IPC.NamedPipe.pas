unit DeepBase.IPC.NamedPipe;

{ ============================================================================
  DeepBase.IPC.NamedPipe - Secure Overlapped Byte-Mode Named Pipe Transport

  Contract (WO-DEEPBASE-L1-WP8 V3.1 Sec 3.4 & 3.5):
    - Byte-mode Overlapped pipes ONLY (PIPE_TYPE_BYTE | PIPE_READMODE_BYTE |
      PIPE_WAIT | PIPE_REJECT_REMOTE_CLIENTS; first instance adds
      FILE_FLAG_FIRST_PIPE_INSTANCE).
    - Minimal DACL ($00100083 = SYNCHRONIZE|FILE_READ_DATA|FILE_WRITE_DATA|
      FILE_READ_ATTRIBUTES) + Medium-IL NO_WRITE_UP SACL (S:(ML;;NW;;;ME)).
    - Client NEVER calls SetNamedPipeHandleState and opens with exact $00100083
      plus FILE_FLAG_OVERLAPPED | SECURITY_SQOS_PRESENT | SECURITY_IMPERSONATION.
    - Two-phase SCM identity handshake (smService) or same-user SID check
      (smSameUser, test/console only).
    - ImpersonateAndCaptureCallerToken MUST run strictly after bounded hello
      frame read, verifies SecurityImpersonation + Medium-IL, duplicates token,
      and ALWAYS calls RevertToSelf.
    - All reads/writes are Overlapped + CancelIoEx + StopEvent + idle/total
      deadlines (zero FlushFileBuffers hangs, zero Sleep(10) polling).
    - Zero VCL dependency.
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  Winapi.Windows,
  DeepBase.FS.IndexContract;

const
  DB_PIPE_REJECT_REMOTE_CLIENTS = $00000008;
  DB_FILE_FLAG_FIRST_PIPE_INSTANCE = $00080000;
  DB_SECURITY_SQOS_PRESENT = $00100000;
  DB_SECURITY_IMPERSONATION = $00020000;
  DB_SECURITY_MANDATORY_MEDIUM_RID = $00002000;
  DB_DEFAULT_PIPE_BUF_BYTES = 65536;
  DB_DEFAULT_HELLO_TIMEOUT_MS = 1000;
  DB_DEFAULT_IDLE_TIMEOUT_MS = 15000;
  DB_DEFAULT_TOTAL_TIMEOUT_MS = 60000;

type
  TDbCallerTokenInfo = record
    TokenHandle: THandle;
    UserSid: string;
    AuthIdLo: DWORD;
    AuthIdHi: LONGINT;
    ModifiedIdLo: DWORD;
    ModifiedIdHi: LONGINT;
    IntegrityRid: DWORD;
    PrivilegesHash: UInt64;
    ContextId: string;
    procedure Close;
  end;

  TDbServiceProbe = record
    Ok: Boolean;
    ErrorReason: TDbFsErrorReason;
    Win32Error: DWORD;
    CurrentState: DWORD;
    ProcessId: DWORD;
  end;

  IDbPipeScmVerifier = interface
    ['{A2C7E914-83F0-4B15-9D2A-71C4E6F02B11}']
    function QueryService(const ServiceName: string): TDbServiceProbe;
    function QueryProcessImagePath(ProcessId: DWORD; out ImagePath: string;
      out Win32Error: DWORD): Boolean;
    function IsReparsePointPath(const Path: string): Boolean;
  end;

  TDbPipeConnectOptions = record
    PipeName: string;
    ServerMode: TDbFsServerMode;
    ServiceName: string;
    ExpectedImagePath: string;
    ConnectTimeoutMs: Cardinal;
    class function DefaultService(
      const APipeName: string = DB_FS_INDEX_PIPE_NAME): TDbPipeConnectOptions; static;
    class function DefaultSameUser(
      const APipeName: string): TDbPipeConnectOptions; static;
  end;

  TDbPipeConnectResult = record
    Ok: Boolean;
    Handle: THandle;
    ServerPid: DWORD;
    ErrorReason: TDbFsErrorReason;
    Win32Error: DWORD;
    ErrorMessage: string;
  end;

function GetCurrentProcessUserSid(out SidStr: string; out Win32Error: DWORD): Boolean;
function GetDefaultProtectedServiceExePath: string;
function BuildPipeSecurityDescriptorString(ServerMode: TDbFsServerMode;
  const CurrentUserSid: string): string;
function BuildDataDirSecurityDescriptorString: string;
function CreateSecureNamedPipeInstance(const PipeName: string;
  ServerMode: TDbFsServerMode; IsFirstInstance: Boolean;
  MaxInstances: DWORD; OutBufBytes, InBufBytes: DWORD;
  out PipeHandle: THandle; out Win32Error: DWORD;
  out ErrorMessage: string): Boolean;
function WaitPipeClientConnected(PipeHandle, StopEvent: THandle;
  TimeoutMs: Cardinal; out Win32Error: DWORD): Boolean;

function ConnectAndVerifyPipe(const Options: TDbPipeConnectOptions;
  StopEvent: THandle; const Verifier: IDbPipeScmVerifier = nil): TDbPipeConnectResult;

function ImpersonateAndCaptureCallerToken(PipeHandle: THandle;
  out TokenInfo: TDbCallerTokenInfo; out ErrorMessage: string): Boolean;

function PipeReadExactOverlapped(PipeHandle: THandle; Buf: Pointer;
  ByteCount: Cardinal; StopEvent: THandle; IdleTimeoutMs: Cardinal;
  TotalDeadlineTick: UInt64; out Win32Error: DWORD): Boolean;
function PipeWriteAllOverlapped(PipeHandle: THandle; Buf: Pointer;
  ByteCount: Cardinal; StopEvent: THandle; IdleTimeoutMs: Cardinal;
  TotalDeadlineTick: UInt64; out Win32Error: DWORD): Boolean;

function PipeReadFrame(PipeHandle: THandle; MaxBytes: Cardinal;
  StopEvent: THandle; IdleTimeoutMs: Cardinal; TotalDeadlineTick: UInt64;
  out Payload: TBytes; out Win32Error: DWORD; out ErrorMessage: string): Boolean;
function PipeWriteFrame(PipeHandle: THandle; const Payload: TBytes;
  MaxBytes: Cardinal; StopEvent: THandle; IdleTimeoutMs: Cardinal;
  TotalDeadlineTick: UInt64; out Win32Error: DWORD; out ErrorMessage: string): Boolean;
function PipeReadJsonFrame(PipeHandle: THandle; MaxBytes: Cardinal;
  StopEvent: THandle; IdleTimeoutMs: Cardinal; TotalDeadlineTick: UInt64;
  out Obj: TJSONObject; out Win32Error: DWORD; out ErrorMessage: string): Boolean;
function PipeWriteJsonFrame(PipeHandle: THandle; const Obj: TJSONObject;
  MaxBytes: Cardinal; StopEvent: THandle; IdleTimeoutMs: Cardinal;
  TotalDeadlineTick: UInt64; out Win32Error: DWORD; out ErrorMessage: string): Boolean;

function MakeDeadlineTick(TimeoutMs: Cardinal): UInt64;
function NormalizePipePath(const RawPath: string): string;

implementation

const
  CSddlRevision1 = 1;
  CScManagerConnect = $0001;
  CServiceQueryStatus = $0004;
  CScStatusProcessInfo = 0;
  CServiceStopped = $00000001;
  CServiceStartPending = $00000002;
  CServiceStopPending = $00000003;
  CServiceRunning = $00000004;
  CServiceContinuePending = $00000005;
  CServicePausePending = $00000006;
  CServicePaused = $00000007;
  CProcessQueryLimitedInfo = $1000;
  CErrorServiceDoesNotExist = 1060;
  CErrorPipeBusy = 231;
  CErrorIoPending = 997;
  CErrorOperationAborted = 995;
  CErrorPipeConnected = 535;
  CTokenUserClass = 1;
  CTokenPrivilegesClass = 3;
  CTokenImpersonationLevelClass = 9;
  CTokenStatisticsClass = 10;
  CTokenIntegrityLevelClass = 25;
  CSecurityImpersonation = 2;
  CTokenImpersonationType = 2;
  CSE_PRIVILEGE_ENABLED = $00000002;

type
  TServiceStatusProcess = record
    dwServiceType: DWORD;
    dwCurrentState: DWORD;
    dwControlsAccepted: DWORD;
    dwWin32ExitCode: DWORD;
    dwServiceSpecificExitCode: DWORD;
    dwCheckPoint: DWORD;
    dwWaitHint: DWORD;
    dwProcessId: DWORD;
    dwServiceFlags: DWORD;
  end;

  TTokenStatisticsRec = record
    TokenId: Int64;
    AuthenticationId: TLUID;
    ExpirationTime: Int64;
    TokenType: DWORD;
    ImpersonationLevel: DWORD;
    DynamicCharged: DWORD;
    DynamicAvailable: DWORD;
    GroupCount: DWORD;
    PrivilegeCount: DWORD;
    ModifiedId: TLUID;
  end;

  TTokenMandatoryLabel = record
    LabelSid: PSID;
    LabelAttrs: DWORD;
  end;

  TTokenUserRec = record
    UserSid: PSID;
    UserAttrs: DWORD;
  end;

  TSidSubAuthCountPtr = ^Byte;
  TSidSubAuthPtr = ^DWORD;

function ConvertStringSecurityDescriptorToSecurityDescriptorW(
  StringSecurityDescriptor: LPCWSTR; StringSDRevision: DWORD;
  out SecurityDescriptor: PSecurityDescriptor;
  SecurityDescriptorSize: PULONG): BOOL; stdcall;
  external 'advapi32.dll' name 'ConvertStringSecurityDescriptorToSecurityDescriptorW';

function ConvertSidToStringSidW(Sid: PSID; out StringSid: PWideChar): BOOL; stdcall;
  external 'advapi32.dll' name 'ConvertSidToStringSidW';

function GetSidSubAuthorityCount(pSid: PSID): TSidSubAuthCountPtr; stdcall;
  external 'advapi32.dll' name 'GetSidSubAuthorityCount';

function GetSidSubAuthority(pSid: PSID; nSubAuthority: DWORD): TSidSubAuthPtr; stdcall;
  external 'advapi32.dll' name 'GetSidSubAuthority';

function OpenSCManagerW(lpMachineName, lpDatabaseName: LPCWSTR;
  dwDesiredAccess: DWORD): THandle; stdcall;
  external 'advapi32.dll' name 'OpenSCManagerW';

function OpenServiceW(hSCManager: THandle; lpServiceName: LPCWSTR;
  dwDesiredAccess: DWORD): THandle; stdcall;
  external 'advapi32.dll' name 'OpenServiceW';

function CloseServiceHandle(hSCObject: THandle): BOOL; stdcall;
  external 'advapi32.dll' name 'CloseServiceHandle';

function QueryServiceStatusEx(hService: THandle; InfoLevel: DWORD;
  lpBuffer: PByte; cbBufSize: DWORD; out pcbBytesNeeded: DWORD): BOOL; stdcall;
  external 'advapi32.dll' name 'QueryServiceStatusEx';

function GetNamedPipeServerProcessId(Pipe: THandle;
  out ServerProcessId: ULONG): BOOL; stdcall;
  external 'kernel32.dll' name 'GetNamedPipeServerProcessId';

function QueryFullProcessImageNameW(hProcess: THandle; dwFlags: DWORD;
  lpExeName: LPWSTR; var lpdwSize: DWORD): BOOL; stdcall;
  external 'kernel32.dll' name 'QueryFullProcessImageNameW';

function CancelIoEx(hFile: THandle; lpOverlapped: POverlapped): BOOL; stdcall;
  external 'kernel32.dll' name 'CancelIoEx';

function ImpersonateNamedPipeClient(hNamedPipe: THandle): BOOL; stdcall;
  external 'advapi32.dll' name 'ImpersonateNamedPipeClient';

function RevertToSelf: BOOL; stdcall;
  external 'advapi32.dll' name 'RevertToSelf';

function DuplicateTokenEx(hExistingToken: THandle; dwDesiredAccess: DWORD;
  lpTokenAttributes: PSecurityAttributes; ImpersonationLevel: DWORD;
  TokenType: DWORD; out phNewToken: THandle): BOOL; stdcall;
  external 'advapi32.dll' name 'DuplicateTokenEx';

function LocalFree(hMem: HLOCAL): HLOCAL; stdcall;
  external 'kernel32.dll' name 'LocalFree';

{ Helpers }

function MakeDeadlineTick(TimeoutMs: Cardinal): UInt64;
begin
  Result := GetTickCount64 + UInt64(TimeoutMs);
end;

function RemainingWaitMs(IdleTimeoutMs: Cardinal; TotalDeadlineTick: UInt64): DWORD;
var
  NowTick, Rem: UInt64;
begin
  NowTick := GetTickCount64;
  if (TotalDeadlineTick > 0) and (NowTick >= TotalDeadlineTick) then
    Exit(0);
  if TotalDeadlineTick > 0 then
    Rem := TotalDeadlineTick - NowTick
  else
    Rem := IdleTimeoutMs;
  if Rem > IdleTimeoutMs then
    Rem := IdleTimeoutMs;
  Result := DWORD(Rem);
end;

function NormalizePipePath(const RawPath: string): string;
var
  S: string;
begin
  S := StringReplace(Trim(RawPath), '/', '\', [rfReplaceAll]);
  if (Length(S) >= 4) and (Copy(S, 1, 4) = '\\?\') then
    Delete(S, 1, 4);
  Result := LowerCase(S);
end;

function GetDefaultProtectedServiceExePath: string;
var
  ProgFiles: string;
begin
  ProgFiles := GetEnvironmentVariable('ProgramFiles');
  if ProgFiles = '' then
    ProgFiles := 'C:\Program Files';
  Result := IncludeTrailingPathDelimiter(ProgFiles) +
    'DeepBase\IndexSvc\DeepIndexSvc.exe';
end;

function SidToString(Sid: PSID; out SidStr: string): Boolean;
var
  Ptr: PWideChar;
begin
  SidStr := '';
  Ptr := nil;
  if (Sid = nil) or (not ConvertSidToStringSidW(Sid, Ptr)) then
    Exit(False);
  try
    SidStr := string(Ptr);
    Result := True;
  finally
    LocalFree(HLOCAL(Ptr));
  end;
end;

function QueryTokenUserSid(hToken: THandle; out SidStr: string;
  out Win32Error: DWORD): Boolean;
var
  NeedLen: DWORD;
  Buf: TBytes;
  TU: ^TTokenUserRec;
begin
  SidStr := '';
  NeedLen := 0;
  GetTokenInformation(hToken, TTokenInformationClass(CTokenUserClass), nil, 0, NeedLen);
  if NeedLen = 0 then
  begin
    Win32Error := GetLastError;
    Exit(False);
  end;
  SetLength(Buf, NeedLen);
  if not GetTokenInformation(hToken, TTokenInformationClass(CTokenUserClass),
    @Buf[0], NeedLen, NeedLen) then
  begin
    Win32Error := GetLastError;
    Exit(False);
  end;
  TU := @Buf[0];
  Result := SidToString(TU^.UserSid, SidStr);
  if Result then
    Win32Error := ERROR_SUCCESS
  else
    Win32Error := GetLastError;
end;

function GetCurrentProcessUserSid(out SidStr: string; out Win32Error: DWORD): Boolean;
var
  hTok: THandle;
begin
  hTok := 0;
  if not OpenProcessToken(GetCurrentProcess, TOKEN_QUERY, hTok) then
  begin
    Win32Error := GetLastError;
    SidStr := '';
    Exit(False);
  end;
  try
    Result := QueryTokenUserSid(hTok, SidStr, Win32Error);
  finally
    CloseHandle(hTok);
  end;
end;

function QueryProcessUserSid(ProcessId: DWORD; out SidStr: string;
  out Win32Error: DWORD): Boolean;
var
  hProc, hTok: THandle;
begin
  SidStr := '';
  hProc := OpenProcess(CProcessQueryLimitedInfo, False, ProcessId);
  if hProc = 0 then
  begin
    Win32Error := GetLastError;
    Exit(False);
  end;
  try
    hTok := 0;
    if not OpenProcessToken(hProc, TOKEN_QUERY, hTok) then
    begin
      Win32Error := GetLastError;
      Exit(False);
    end;
    try
      Result := QueryTokenUserSid(hTok, SidStr, Win32Error);
    finally
      CloseHandle(hTok);
    end;
  finally
    CloseHandle(hProc);
  end;
end;

{ TDbCallerTokenInfo }

procedure TDbCallerTokenInfo.Close;
begin
  if TokenHandle <> 0 then
  begin
    CloseHandle(TokenHandle);
    TokenHandle := 0;
  end;
end;

{ TDbPipeConnectOptions }

class function TDbPipeConnectOptions.DefaultService(
  const APipeName: string): TDbPipeConnectOptions;
begin
  Result := System.Default(TDbPipeConnectOptions);
  Result.PipeName := APipeName;
  Result.ServerMode := smService;
  Result.ServiceName := DB_FS_INDEX_SERVICE_NAME;
  Result.ExpectedImagePath := GetDefaultProtectedServiceExePath;
  Result.ConnectTimeoutMs := 2000;
end;

class function TDbPipeConnectOptions.DefaultSameUser(
  const APipeName: string): TDbPipeConnectOptions;
begin
  Result := System.Default(TDbPipeConnectOptions);
  Result.PipeName := APipeName;
  Result.ServerMode := smSameUser;
  Result.ConnectTimeoutMs := 2000;
end;

{ SDDL & Pipe creation }

function BuildPipeSecurityDescriptorString(ServerMode: TDbFsServerMode;
  const CurrentUserSid: string): string;
begin
  // Exact $00100083 = SYNCHRONIZE|FILE_READ_DATA|FILE_WRITE_DATA|FILE_READ_ATTRIBUTES.
  // Mandatory label S:(ML;;NW;;;ME) blocks Low-IL and AppContainer clients.
  if ServerMode = smService then
    Result := 'D:P(A;;GA;;;SY)(A;;GA;;;BA)(A;;0x00100083;;;IU)S:(ML;;NW;;;ME)'
  else
  begin
    if CurrentUserSid = '' then
      raise EArgumentException.Create('CurrentUserSid required for smSameUser pipe SDDL');
    Result := Format('D:P(A;;GA;;;SY)(A;;GA;;;BA)(A;;0x00100083;;;%s)S:(ML;;NW;;;ME)',
      [CurrentUserSid]);
  end;
end;

function BuildDataDirSecurityDescriptorString: string;
begin
  Result := 'D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)';
end;

function CreateSecureNamedPipeInstance(const PipeName: string;
  ServerMode: TDbFsServerMode; IsFirstInstance: Boolean;
  MaxInstances, OutBufBytes, InBufBytes: DWORD;
  out PipeHandle: THandle; out Win32Error: DWORD;
  out ErrorMessage: string): Boolean;
var
  LSid, LSddl: string;
  LSecDesc: PSecurityDescriptor;
  LSecAttr: TSecurityAttributes;
  LOpenMode, LPipeMode: DWORD;
begin
  PipeHandle := INVALID_HANDLE_VALUE;
  Win32Error := ERROR_SUCCESS;
  ErrorMessage := '';
  LSid := '';
  if ServerMode = smSameUser then
  begin
    if not GetCurrentProcessUserSid(LSid, Win32Error) then
    begin
      ErrorMessage := Format('Failed to query current user SID (%u)', [Win32Error]);
      Exit(False);
    end;
  end;
  LSddl := BuildPipeSecurityDescriptorString(ServerMode, LSid);
  LSecDesc := nil;
  if not ConvertStringSecurityDescriptorToSecurityDescriptorW(
    PWideChar(LSddl), CSddlRevision1, LSecDesc, nil) then
  begin
    Win32Error := GetLastError;
    ErrorMessage := Format('ConvertStringSecurityDescriptor failed (%u)', [Win32Error]);
    Exit(False);
  end;
  try
    LSecAttr := System.Default(TSecurityAttributes);
    LSecAttr.nLength := SizeOf(LSecAttr);
    LSecAttr.lpSecurityDescriptor := LSecDesc;
    LSecAttr.bInheritHandle := False;

    LOpenMode := PIPE_ACCESS_DUPLEX or FILE_FLAG_OVERLAPPED;
    if IsFirstInstance then
      LOpenMode := LOpenMode or DB_FILE_FLAG_FIRST_PIPE_INSTANCE;
    // Byte-mode + reject remote clients (strict V3.1 requirement).
    LPipeMode := PIPE_TYPE_BYTE or PIPE_READMODE_BYTE or PIPE_WAIT or
      DB_PIPE_REJECT_REMOTE_CLIENTS;

    PipeHandle := CreateNamedPipeW(PWideChar(PipeName), LOpenMode, LPipeMode,
      MaxInstances, OutBufBytes, InBufBytes, 0, @LSecAttr);
    if PipeHandle = INVALID_HANDLE_VALUE then
    begin
      Win32Error := GetLastError;
      ErrorMessage := Format('CreateNamedPipeW failed (%u)', [Win32Error]);
      Exit(False);
    end;
    Result := True;
  finally
    LocalFree(HLOCAL(LSecDesc));
  end;
end;

function WaitOverlappedIo(PipeHandle: THandle; var Ovl: TOverlapped;
  StopEvent: THandle; TimeoutMs: Cardinal; out Transferred: DWORD;
  out Win32Error: DWORD): Boolean;
var
  Handles: array[0..1] of THandle;
  WaitCount, WaitRes: DWORD;
begin
  Transferred := 0;
  Handles[0] := Ovl.hEvent;
  WaitCount := 1;
  if (StopEvent <> 0) and (StopEvent <> INVALID_HANDLE_VALUE) then
  begin
    Handles[1] := StopEvent;
    WaitCount := 2;
  end;
  WaitRes := WaitForMultipleObjects(WaitCount, @Handles[0], False, TimeoutMs);
  if WaitRes = WAIT_OBJECT_0 then
  begin
    if GetOverlappedResult(PipeHandle, Ovl, Transferred, False) then
    begin
      Win32Error := ERROR_SUCCESS;
      Exit(True);
    end;
    Win32Error := GetLastError;
    Exit(False);
  end;
  // Cancel in-flight overlapped I/O and wait for kernel release so stack buffer stays valid.
  CancelIoEx(PipeHandle, @Ovl);
  GetOverlappedResult(PipeHandle, Ovl, Transferred, True);
  if WaitRes = WAIT_OBJECT_0 + 1 then
    Win32Error := CErrorOperationAborted
  else if WaitRes = WAIT_TIMEOUT then
    Win32Error := WAIT_TIMEOUT
  else
    Win32Error := GetLastError;
  Result := False;
end;

function WaitPipeClientConnected(PipeHandle, StopEvent: THandle;
  TimeoutMs: Cardinal; out Win32Error: DWORD): Boolean;
var
  Ovl: TOverlapped;
  Dummy: DWORD;
begin
  Ovl := System.Default(TOverlapped);
  Ovl.hEvent := CreateEventW(nil, True, False, nil);
  if Ovl.hEvent = 0 then
  begin
    Win32Error := GetLastError;
    Exit(False);
  end;
  try
    if ConnectNamedPipe(PipeHandle, @Ovl) then
    begin
      Win32Error := ERROR_SUCCESS;
      Exit(True);
    end;
    Win32Error := GetLastError;
    if Win32Error = CErrorPipeConnected then
    begin
      Win32Error := ERROR_SUCCESS;
      Exit(True);
    end;
    if Win32Error <> CErrorIoPending then
      Exit(False);
    Result := WaitOverlappedIo(PipeHandle, Ovl, StopEvent, TimeoutMs, Dummy, Win32Error);
  finally
    CloseHandle(Ovl.hEvent);
  end;
end;

{ Default SCM verifier }

type
  TWin32PipeScmVerifier = class(TInterfacedObject, IDbPipeScmVerifier)
  public
    function QueryService(const ServiceName: string): TDbServiceProbe;
    function QueryProcessImagePath(ProcessId: DWORD; out ImagePath: string;
      out Win32Error: DWORD): Boolean;
    function IsReparsePointPath(const Path: string): Boolean;
  end;

function TWin32PipeScmVerifier.QueryService(const ServiceName: string): TDbServiceProbe;
var
  hScm, hSvc: THandle;
  Status: TServiceStatusProcess;
  Needed: DWORD;
begin
  Result := System.Default(TDbServiceProbe);
  hScm := OpenSCManagerW(nil, nil, CScManagerConnect);
  if hScm = 0 then
  begin
    Result.Win32Error := GetLastError;
    if Result.Win32Error = ERROR_ACCESS_DENIED then
      Result.ErrorReason := erAccessDenied
    else
      Result.ErrorReason := erInternalError;
    Exit;
  end;
  try
    hSvc := OpenServiceW(hScm, PWideChar(ServiceName), CServiceQueryStatus);
    if hSvc = 0 then
    begin
      Result.Win32Error := GetLastError;
      if Result.Win32Error = CErrorServiceDoesNotExist then
        Result.ErrorReason := erServiceNotInstalled
      else if Result.Win32Error = ERROR_ACCESS_DENIED then
        Result.ErrorReason := erAccessDenied
      else
        Result.ErrorReason := erInternalError;
      Exit;
    end;
    try
      Status := System.Default(TServiceStatusProcess);
      Needed := 0;
      if not QueryServiceStatusEx(hSvc, CScStatusProcessInfo, @Status,
        SizeOf(Status), Needed) then
      begin
        Result.Win32Error := GetLastError;
        if Result.Win32Error = ERROR_ACCESS_DENIED then
          Result.ErrorReason := erAccessDenied
        else
          Result.ErrorReason := erInternalError;
        Exit;
      end;
      Result.CurrentState := Status.dwCurrentState;
      Result.ProcessId := Status.dwProcessId;
      if Status.dwCurrentState = CServiceStopped then
        Result.ErrorReason := erServiceStopped
      else if Status.dwCurrentState in [CServiceStartPending, CServiceStopPending,
        CServiceContinuePending, CServicePausePending] then
        Result.ErrorReason := erServiceTransitioning
      else if (Status.dwCurrentState = CServiceRunning) and (Status.dwProcessId <> 0) then
      begin
        Result.Ok := True;
        Result.ErrorReason := erNone;
      end
      else
        Result.ErrorReason := erServiceTransitioning;
    finally
      CloseServiceHandle(hSvc);
    end;
  finally
    CloseServiceHandle(hScm);
  end;
end;

function TWin32PipeScmVerifier.QueryProcessImagePath(ProcessId: DWORD;
  out ImagePath: string; out Win32Error: DWORD): Boolean;
var
  hProc: THandle;
  BufLen: DWORD;
  Buf: array[0..1023] of WideChar;
begin
  ImagePath := '';
  hProc := OpenProcess(CProcessQueryLimitedInfo, False, ProcessId);
  if hProc = 0 then
  begin
    Win32Error := GetLastError;
    Exit(False);
  end;
  try
    BufLen := Length(Buf);
    if not QueryFullProcessImageNameW(hProc, 0, @Buf[0], BufLen) then
    begin
      Win32Error := GetLastError;
      Exit(False);
    end;
    SetString(ImagePath, PWideChar(@Buf[0]), Integer(BufLen));
    Win32Error := ERROR_SUCCESS;
    Result := True;
  finally
    CloseHandle(hProc);
  end;
end;

function TWin32PipeScmVerifier.IsReparsePointPath(const Path: string): Boolean;
var
  Attrs: DWORD;
begin
  Attrs := GetFileAttributesW(PWideChar(Path));
  Result := (Attrs <> INVALID_FILE_ATTRIBUTES) and
    ((Attrs and FILE_ATTRIBUTE_REPARSE_POINT) <> 0);
end;

{ Two-phase client connect & verify }

function ConnectAndVerifyPipe(const Options: TDbPipeConnectOptions;
  StopEvent: THandle; const Verifier: IDbPipeScmVerifier): TDbPipeConnectResult;
var
  LVer: IDbPipeScmVerifier;
  LProbe1, LProbe2: TDbServiceProbe;
  LPipePid: ULONG;
  LImgPath, LSelfSid, LSrvSid: string;
  LDeadline: UInt64;
  LErr: DWORD;
  hPipe: THandle;
begin
  Result := System.Default(TDbPipeConnectResult);
  Result.Handle := INVALID_HANDLE_VALUE;
  if Verifier <> nil then
    LVer := Verifier
  else
    LVer := TWin32PipeScmVerifier.Create;

  // Phase 1: pre-open SCM verification (never guess or open spoofed pipe).
  if Options.ServerMode = smService then
  begin
    LProbe1 := LVer.QueryService(Options.ServiceName);
    if not LProbe1.Ok then
    begin
      Result.ErrorReason := LProbe1.ErrorReason;
      Result.Win32Error := LProbe1.Win32Error;
      Result.ErrorMessage := Format('SCM pre-check failed: %s (state=%u err=%u)',
        [FsErrorReasonToStr(LProbe1.ErrorReason), LProbe1.CurrentState, LProbe1.Win32Error]);
      Exit;
    end;
  end;

  LDeadline := MakeDeadlineTick(Options.ConnectTimeoutMs);
  repeat
    if (StopEvent <> 0) and (WaitForSingleObject(StopEvent, 0) = WAIT_OBJECT_0) then
    begin
      Result.ErrorReason := erCancelled;
      Result.Win32Error := CErrorOperationAborted;
      Result.ErrorMessage := 'Cancelled before pipe connect';
      Exit;
    end;
    // Exact $00100083 mask + SQOS impersonation; NEVER call SetNamedPipeHandleState.
    hPipe := CreateFileW(PWideChar(Options.PipeName),
      DB_FS_INDEX_CLIENT_ACCESS_MASK, 0, nil, OPEN_EXISTING,
      FILE_FLAG_OVERLAPPED or DB_SECURITY_SQOS_PRESENT or DB_SECURITY_IMPERSONATION, 0);
    if hPipe <> INVALID_HANDLE_VALUE then
      Break;
    LErr := GetLastError;
    if LErr = ERROR_ACCESS_DENIED then
    begin
      Result.ErrorReason := erAccessDenied;
      Result.Win32Error := LErr;
      Result.ErrorMessage := 'Pipe CreateFileW access denied';
      Exit;
    end;
    if LErr = CErrorPipeBusy then
    begin
      if GetTickCount64 >= LDeadline then
      begin
        Result.ErrorReason := erTimeout;
        Result.Win32Error := WAIT_TIMEOUT;
        Result.ErrorMessage := 'Pipe busy timeout';
        Exit;
      end;
      WaitNamedPipeW(PWideChar(Options.PipeName), DWORD(RemainingWaitMs(200, LDeadline)));
      Continue;
    end;
    if Options.ServerMode = smService then
      Result.ErrorReason := erUntrustedServer
    else
      Result.ErrorReason := erServiceStopped;
    Result.Win32Error := LErr;
    Result.ErrorMessage := Format('Pipe open failed (%u)', [LErr]);
    Exit;
  until False;

  LPipePid := 0;
  if not GetNamedPipeServerProcessId(hPipe, LPipePid) then
  begin
    LErr := GetLastError;
    CloseHandle(hPipe);
    Result.ErrorReason := erUntrustedServer;
    Result.Win32Error := LErr;
    Result.ErrorMessage := Format('GetNamedPipeServerProcessId failed (%u)', [LErr]);
    Exit;
  end;

  if Options.ServerMode = smService then
  begin
    // Phase 2: post-open SCM re-query ensures no TOCTOU PID swap.
    LProbe2 := LVer.QueryService(Options.ServiceName);
    if (not LProbe2.Ok) or (LProbe2.ProcessId <> LProbe1.ProcessId) or
       (LProbe2.ProcessId <> LPipePid) then
    begin
      CloseHandle(hPipe);
      Result.ErrorReason := erUntrustedServer;
      Result.ErrorMessage := 'SCM PID mismatch against connected pipe server';
      Exit;
    end;
    if Options.ExpectedImagePath <> '' then
    begin
      if (not LVer.QueryProcessImagePath(LPipePid, LImgPath, LErr)) or
         LVer.IsReparsePointPath(LImgPath) or
         (NormalizePipePath(LImgPath) <> NormalizePipePath(Options.ExpectedImagePath)) then
      begin
        CloseHandle(hPipe);
        Result.ErrorReason := erUntrustedServer;
        Result.Win32Error := LErr;
        Result.ErrorMessage := 'Pipe server image path verification failed';
        Exit;
      end;
    end;
  end
  else
  begin
    // smSameUser (console test mode only): verify server SID == caller SID.
    if (not GetCurrentProcessUserSid(LSelfSid, LErr)) or
       (not QueryProcessUserSid(LPipePid, LSrvSid, LErr)) or
       (not SameText(LSelfSid, LSrvSid)) then
    begin
      CloseHandle(hPipe);
      Result.ErrorReason := erUntrustedServer;
      Result.Win32Error := LErr;
      Result.ErrorMessage := 'Same-user pipe server SID mismatch';
      Exit;
    end;
  end;

  Result.Ok := True;
  Result.Handle := hPipe;
  Result.ServerPid := LPipePid;
  Result.ErrorReason := erNone;
end;

{ Post-hello impersonation capture }

function HashEnabledPrivileges(hToken: THandle): UInt64;
var
  NeedLen, I, Count: DWORD;
  Buf: TBytes;
  LuidVal: UInt64;
  Attrs: DWORD;
  P: PByte;
  B: Byte;
begin
  // FNV-1a 64-bit over enabled privilege LUIDs.
  Result := $CBF29CE484222325;
  NeedLen := 0;
  GetTokenInformation(hToken, TTokenInformationClass(CTokenPrivilegesClass), nil, 0, NeedLen);
  if NeedLen < SizeOf(DWORD) then
    Exit;
  SetLength(Buf, NeedLen);
  if not GetTokenInformation(hToken, TTokenInformationClass(CTokenPrivilegesClass),
    @Buf[0], NeedLen, NeedLen) then
    Exit;
  Count := PDWORD(@Buf[0])^;
  P := @Buf[4];
  for I := 0 to Count - 1 do
  begin
    if (NativeUInt(P) - NativeUInt(@Buf[0])) + 12 > NativeUInt(NeedLen) then
      Break;
    Move(P^, LuidVal, 8);
    Move((P + 8)^, Attrs, 4);
    Inc(P, 12);
    if (Attrs and CSE_PRIVILEGE_ENABLED) <> 0 then
    begin
      for B := 0 to 7 do
      begin
        Result := Result xor ((UInt64(LuidVal) shr (B * 8)) and $FF);
        Result := Result * UInt64($100000001B3);
      end;
    end;
  end;
end;

function ImpersonateAndCaptureCallerToken(PipeHandle: THandle;
  out TokenInfo: TDbCallerTokenInfo; out ErrorMessage: string): Boolean;
var
  hThreadTok, hDupTok: THandle;
  NeedLen, ImpLevel, IntRid: DWORD;
  Stats: TTokenStatisticsRec;
  LabelBuf: TBytes;
  TML: ^TTokenMandatoryLabel;
  SubCountPtr: TSidSubAuthCountPtr;
  Err: DWORD;
begin
  TokenInfo := System.Default(TDbCallerTokenInfo);
  ErrorMessage := '';
  if not ImpersonateNamedPipeClient(PipeHandle) then
  begin
    ErrorMessage := Format('ImpersonateNamedPipeClient failed (%u)', [GetLastError]);
    Exit(False);
  end;
  try
    hThreadTok := 0;
    if not OpenThreadToken(GetCurrentThread,
      TOKEN_QUERY or TOKEN_DUPLICATE or TOKEN_IMPERSONATE, True, hThreadTok) then
    begin
      ErrorMessage := Format('OpenThreadToken failed (%u)', [GetLastError]);
      Exit(False);
    end;
    try
      // Verify ImpersonationLevel >= SecurityImpersonation.
      ImpLevel := 0;
      NeedLen := 0;
      if (not GetTokenInformation(hThreadTok,
        TTokenInformationClass(CTokenImpersonationLevelClass),
        @ImpLevel, SizeOf(ImpLevel), NeedLen)) or
         (ImpLevel < CSecurityImpersonation) then
      begin
        ErrorMessage := 'Caller impersonation level below SecurityImpersonation';
        Exit(False);
      end;

      // Verify IntegrityLevel >= Medium ($2000).
      NeedLen := 0;
      GetTokenInformation(hThreadTok,
        TTokenInformationClass(CTokenIntegrityLevelClass), nil, 0, NeedLen);
      if NeedLen = 0 then
      begin
        ErrorMessage := 'Failed to query caller integrity level';
        Exit(False);
      end;
      SetLength(LabelBuf, NeedLen);
      if not GetTokenInformation(hThreadTok,
        TTokenInformationClass(CTokenIntegrityLevelClass),
        @LabelBuf[0], NeedLen, NeedLen) then
      begin
        ErrorMessage := 'Failed to read caller integrity label';
        Exit(False);
      end;
      TML := @LabelBuf[0];
      SubCountPtr := GetSidSubAuthorityCount(TML^.LabelSid);
      if (SubCountPtr = nil) or (SubCountPtr^ = 0) then
      begin
        ErrorMessage := 'Malformed caller integrity SID';
        Exit(False);
      end;
      IntRid := GetSidSubAuthority(TML^.LabelSid, DWORD(SubCountPtr^ - 1))^;
      if IntRid < DB_SECURITY_MANDATORY_MEDIUM_RID then
      begin
        ErrorMessage := Format('Caller integrity level too low (0x%x)', [IntRid]);
        Exit(False);
      end;

      // Capture AuthenticationId + ModifiedId + UserSid + PrivilegesHash.
      Stats := System.Default(TTokenStatisticsRec);
      NeedLen := 0;
      if not GetTokenInformation(hThreadTok,
        TTokenInformationClass(CTokenStatisticsClass),
        @Stats, SizeOf(Stats), NeedLen) then
      begin
        ErrorMessage := 'Failed to read caller token statistics';
        Exit(False);
      end;
      if not QueryTokenUserSid(hThreadTok, TokenInfo.UserSid, Err) then
      begin
        ErrorMessage := Format('Failed to read caller user SID (%u)', [Err]);
        Exit(False);
      end;

      hDupTok := 0;
      if not DuplicateTokenEx(hThreadTok, TOKEN_IMPERSONATE or TOKEN_QUERY, nil,
        CSecurityImpersonation, CTokenImpersonationType, hDupTok) then
      begin
        ErrorMessage := Format('DuplicateTokenEx failed (%u)', [GetLastError]);
        Exit(False);
      end;
      TokenInfo.TokenHandle := hDupTok;
      TokenInfo.AuthIdLo := Stats.AuthenticationId.LowPart;
      TokenInfo.AuthIdHi := Stats.AuthenticationId.HighPart;
      TokenInfo.ModifiedIdLo := Stats.ModifiedId.LowPart;
      TokenInfo.ModifiedIdHi := Stats.ModifiedId.HighPart;
      TokenInfo.IntegrityRid := IntRid;
      TokenInfo.PrivilegesHash := HashEnabledPrivileges(hThreadTok);
      TokenInfo.ContextId := Format('%.8x%.8x:%.8x%.8x:%x:%.16x',
        [Cardinal(TokenInfo.AuthIdHi), TokenInfo.AuthIdLo,
         Cardinal(TokenInfo.ModifiedIdHi), TokenInfo.ModifiedIdLo,
         TokenInfo.IntegrityRid, TokenInfo.PrivilegesHash]);
      Result := True;
    finally
      CloseHandle(hThreadTok);
    end;
  finally
    // ALWAYS revert impersonation immediately.
    RevertToSelf;
  end;
end;

{ Overlapped exact read/write & framed JSON I/O }

function PipeReadExactOverlapped(PipeHandle: THandle; Buf: Pointer;
  ByteCount: Cardinal; StopEvent: THandle; IdleTimeoutMs: Cardinal;
  TotalDeadlineTick: UInt64; out Win32Error: DWORD): Boolean;
var
  Done, Chunk, Got: DWORD;
  Ovl: TOverlapped;
  WaitMs: DWORD;
  P: PByte;
begin
  Win32Error := ERROR_SUCCESS;
  if ByteCount = 0 then
    Exit(True);
  Ovl := System.Default(TOverlapped);
  Ovl.hEvent := CreateEventW(nil, True, False, nil);
  if Ovl.hEvent = 0 then
  begin
    Win32Error := GetLastError;
    Exit(False);
  end;
  try
    Done := 0;
    P := PByte(Buf);
    while Done < ByteCount do
    begin
      if (StopEvent <> 0) and (WaitForSingleObject(StopEvent, 0) = WAIT_OBJECT_0) then
      begin
        Win32Error := CErrorOperationAborted;
        Exit(False);
      end;
      WaitMs := RemainingWaitMs(IdleTimeoutMs, TotalDeadlineTick);
      if (TotalDeadlineTick > 0) and (WaitMs = 0) then
      begin
        Win32Error := WAIT_TIMEOUT;
        Exit(False);
      end;
      ResetEvent(Ovl.hEvent);
      Ovl.Offset := 0;
      Ovl.OffsetHigh := 0;
      Chunk := ByteCount - Done;
      Got := 0;
      if not ReadFile(PipeHandle, P^, Chunk, Got, @Ovl) then
      begin
        Win32Error := GetLastError;
        if Win32Error <> CErrorIoPending then
          Exit(False);
        if not WaitOverlappedIo(PipeHandle, Ovl, StopEvent, WaitMs, Got, Win32Error) then
          Exit(False);
      end;
      if Got = 0 then
      begin
        Win32Error := ERROR_BROKEN_PIPE;
        Exit(False);
      end;
      Inc(Done, Got);
      Inc(P, Got);
    end;
    Win32Error := ERROR_SUCCESS;
    Result := True;
  finally
    CloseHandle(Ovl.hEvent);
  end;
end;

function PipeWriteAllOverlapped(PipeHandle: THandle; Buf: Pointer;
  ByteCount: Cardinal; StopEvent: THandle; IdleTimeoutMs: Cardinal;
  TotalDeadlineTick: UInt64; out Win32Error: DWORD): Boolean;
var
  Done, Chunk, Put: DWORD;
  Ovl: TOverlapped;
  WaitMs: DWORD;
  P: PByte;
begin
  Win32Error := ERROR_SUCCESS;
  if ByteCount = 0 then
    Exit(True);
  Ovl := System.Default(TOverlapped);
  Ovl.hEvent := CreateEventW(nil, True, False, nil);
  if Ovl.hEvent = 0 then
  begin
    Win32Error := GetLastError;
    Exit(False);
  end;
  try
    Done := 0;
    P := PByte(Buf);
    while Done < ByteCount do
    begin
      if (StopEvent <> 0) and (WaitForSingleObject(StopEvent, 0) = WAIT_OBJECT_0) then
      begin
        Win32Error := CErrorOperationAborted;
        Exit(False);
      end;
      WaitMs := RemainingWaitMs(IdleTimeoutMs, TotalDeadlineTick);
      if (TotalDeadlineTick > 0) and (WaitMs = 0) then
      begin
        Win32Error := WAIT_TIMEOUT;
        Exit(False);
      end;
      ResetEvent(Ovl.hEvent);
      Ovl.Offset := 0;
      Ovl.OffsetHigh := 0;
      Chunk := ByteCount - Done;
      Put := 0;
      if not WriteFile(PipeHandle, P^, Chunk, Put, @Ovl) then
      begin
        Win32Error := GetLastError;
        if Win32Error <> CErrorIoPending then
          Exit(False);
        if not WaitOverlappedIo(PipeHandle, Ovl, StopEvent, WaitMs, Put, Win32Error) then
          Exit(False);
      end;
      if Put = 0 then
      begin
        Win32Error := ERROR_BROKEN_PIPE;
        Exit(False);
      end;
      Inc(Done, Put);
      Inc(P, Put);
    end;
    Win32Error := ERROR_SUCCESS;
    Result := True;
  finally
    CloseHandle(Ovl.hEvent);
  end;
end;

function PipeReadFrame(PipeHandle: THandle; MaxBytes: Cardinal;
  StopEvent: THandle; IdleTimeoutMs: Cardinal; TotalDeadlineTick: UInt64;
  out Payload: TBytes; out Win32Error: DWORD; out ErrorMessage: string): Boolean;
var
  Hdr: array[0..3] of Byte;
  LLen: Cardinal;
begin
  Payload := nil;
  Win32Error := ERROR_SUCCESS;
  ErrorMessage := '';
  if not PipeReadExactOverlapped(PipeHandle, @Hdr[0], 4, StopEvent,
    IdleTimeoutMs, TotalDeadlineTick, Win32Error) then
  begin
    ErrorMessage := Format('Frame header read failed (%u)', [Win32Error]);
    Exit(False);
  end;
  if not TryDecodeFrameLength(Hdr, MaxBytes, LLen, ErrorMessage) then
  begin
    Win32Error := ERROR_INVALID_DATA;
    Exit(False);
  end;
  SetLength(Payload, LLen);
  if not PipeReadExactOverlapped(PipeHandle, @Payload[0], LLen, StopEvent,
    IdleTimeoutMs, TotalDeadlineTick, Win32Error) then
  begin
    Payload := nil;
    ErrorMessage := Format('Frame payload read failed (%u)', [Win32Error]);
    Exit(False);
  end;
  if not IsValidStrictUtf8(Payload) then
  begin
    Payload := nil;
    Win32Error := ERROR_NO_UNICODE_TRANSLATION;
    ErrorMessage := 'Frame payload is not valid strict UTF-8';
    Exit(False);
  end;
  Result := True;
end;

function PipeWriteFrame(PipeHandle: THandle; const Payload: TBytes;
  MaxBytes: Cardinal; StopEvent: THandle; IdleTimeoutMs: Cardinal;
  TotalDeadlineTick: UInt64; out Win32Error: DWORD; out ErrorMessage: string): Boolean;
var
  Frame: TBytes;
begin
  Win32Error := ERROR_SUCCESS;
  ErrorMessage := '';
  try
    Frame := EncodeFrameBytes(Payload, MaxBytes);
  except
    on E: Exception do
    begin
      Win32Error := ERROR_INVALID_DATA;
      ErrorMessage := E.Message;
      Exit(False);
    end;
  end;
  if not PipeWriteAllOverlapped(PipeHandle, @Frame[0], Cardinal(Length(Frame)),
    StopEvent, IdleTimeoutMs, TotalDeadlineTick, Win32Error) then
  begin
    ErrorMessage := Format('Frame write failed (%u)', [Win32Error]);
    Exit(False);
  end;
  Result := True;
end;

function PipeReadJsonFrame(PipeHandle: THandle; MaxBytes: Cardinal;
  StopEvent: THandle; IdleTimeoutMs: Cardinal; TotalDeadlineTick: UInt64;
  out Obj: TJSONObject; out Win32Error: DWORD; out ErrorMessage: string): Boolean;
var
  Payload: TBytes;
begin
  Obj := nil;
  if not PipeReadFrame(PipeHandle, MaxBytes, StopEvent, IdleTimeoutMs,
    TotalDeadlineTick, Payload, Win32Error, ErrorMessage) then
    Exit(False);
  if not TryDecodeFrameJson(Payload, Obj, ErrorMessage) then
  begin
    Win32Error := ERROR_INVALID_DATA;
    Exit(False);
  end;
  Result := True;
end;

function PipeWriteJsonFrame(PipeHandle: THandle; const Obj: TJSONObject;
  MaxBytes: Cardinal; StopEvent: THandle; IdleTimeoutMs: Cardinal;
  TotalDeadlineTick: UInt64; out Win32Error: DWORD; out ErrorMessage: string): Boolean;
var
  Utf8: TBytes;
begin
  if Obj = nil then
  begin
    Win32Error := ERROR_INVALID_PARAMETER;
    ErrorMessage := 'JSON object is nil';
    Exit(False);
  end;
  Utf8 := TEncoding.UTF8.GetBytes(Obj.ToJSON);
  Result := PipeWriteFrame(PipeHandle, Utf8, MaxBytes, StopEvent,
    IdleTimeoutMs, TotalDeadlineTick, Win32Error, ErrorMessage);
end;

end.
