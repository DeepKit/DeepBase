unit DeepBase.WinService.Host;

{ ============================================================================
  DeepBase.WinService.Host - Explicit-Mode SCM Service Host Primitive

  Contract (WO-DEEPBASE-L1-WP8 V3.1 Sec 3.6):
    - Explicit launch modes only (--service / --console / --install / --upgrade
      / --uninstall / --status). NEVER guesses mode from parent process name.
    - --service fails immediately with non-zero error code if SCM dispatcher
      refuses launch (never falls back silently to console).
    - Periodically increments dwCheckPoint during START_PENDING and STOP_PENDING
      via a cancellable heartbeat thread.
    - Zero VCL dependency (suitable for DeepIndexSvc.exe static closure).
    - Injectable IDbWinServiceScmBackend enables deterministic unit testing.
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  Winapi.Windows;

const
  DB_SVC_WIN32_OWN_PROCESS = $00000010;
  DB_SVC_STOPPED = $00000001;
  DB_SVC_START_PENDING = $00000002;
  DB_SVC_STOP_PENDING = $00000003;
  DB_SVC_RUNNING = $00000004;
  DB_SVC_ACCEPT_STOP = $00000001;
  DB_SVC_ACCEPT_SHUTDOWN = $00000004;
  DB_SVC_CONTROL_STOP = $00000001;
  DB_SVC_CONTROL_INTERROGATE = $00000004;
  DB_SVC_CONTROL_SHUTDOWN = $00000005;
  DB_ERROR_SERVICE_SPECIFIC_ERROR = 1066;

type
  TDbWinServiceCommand = (
    wscNone,
    wscService,
    wscConsole,
    wscInstall,
    wscUpgrade,
    wscUninstall,
    wscStatus,
    wscInvalid
  );

  TDbWinServiceArgs = record
    Command: TDbWinServiceCommand;
    PipeName: string;
    DataDir: string;
    VolumesCsv: string;
    PurgeData: Boolean;
    ErrorMessage: string;
  end;

  TDbWinServiceStatusRecord = record
    ServiceType: DWORD;
    CurrentState: DWORD;
    ControlsAccepted: DWORD;
    Win32ExitCode: DWORD;
    ServiceSpecificExitCode: DWORD;
    CheckPoint: DWORD;
    WaitHint: DWORD;
  end;

  // AOnReady transitions service START_PENDING -> RUNNING once pipe/loader are up.
  // AWork MUST observe AStopEvent and return promptly when signaled.
  TDbWinServiceWork = reference to function(AStopEvent: THandle;
    const AOnReady: TProc): DWORD;

  TDbServiceCtrlCallback = reference to procedure(Control: DWORD);

  IDbWinServiceScmBackend = interface
    ['{4E8A2B13-5C91-44E2-B7A0-1F6D9C3802B4}']
    function RegisterStatus(const ServiceName: string;
      const OnControl: TDbServiceCtrlCallback; out Handle: THandle;
      out LastError: DWORD): Boolean;
    function ReportStatus(Handle: THandle;
      const Status: TDbWinServiceStatusRecord): Boolean;
  end;

  TDbWinServiceHost = class
  private
    FServiceName: string;
    FBackend: IDbWinServiceScmBackend;
    FHeartbeatIntervalMs: Cardinal;
    FWaitHintMs: Cardinal;
    FLock: TCriticalSection;
    FStatusHandle: THandle;
    FCurrentState: DWORD;
    FCheckPoint: DWORD;
    FStopEvent: THandle;
    FHeartbeatStop: TEvent;
    FHeartbeatThread: TThread;
    procedure StartHeartbeat;
    procedure StopHeartbeat;
    procedure SetStateLocked(AState, AWin32Exit, ASpecificExit: DWORD;
      AResetCheckPoint: Boolean);
    procedure TickCheckPoint;
    procedure HandleControl(AControl: DWORD);
  public
    constructor Create(const AServiceName: string;
      const ABackend: IDbWinServiceScmBackend = nil;
      AHeartbeatIntervalMs: Cardinal = 1000;
      AWaitHintMs: Cardinal = 30000);
    destructor Destroy; override;
    function ExecuteServiceMain(const AWork: TDbWinServiceWork;
      out ExitCode: DWORD): Boolean;
    property CurrentState: DWORD read FCurrentState;
    property LastCheckPoint: DWORD read FCheckPoint;
  end;

function ParseWinServiceArgs(const Args: TArray<string>): TDbWinServiceArgs;
function ParseWinServiceCommandLine: TDbWinServiceArgs;
function RunAsWindowsService(const AServiceName: string;
  const AWork: TDbWinServiceWork; out ErrorMessage: string): DWORD;
function RunAsConsoleService(const AWork: TDbWinServiceWork): DWORD;

implementation

type
  TWinServiceTableEntry = record
    lpServiceName: PWideChar;
    lpServiceProc: Pointer;
  end;

  TServiceDispatchTable = array[0..1] of TWinServiceTableEntry;

function StartServiceCtrlDispatcherW(lpServiceStartTable: Pointer): BOOL; stdcall;
  external 'advapi32.dll' name 'StartServiceCtrlDispatcherW';
function RegisterServiceCtrlHandlerExW(lpServiceName: LPCWSTR; lpHandlerProc,
  lpContext: Pointer): THandle; stdcall;
  external 'advapi32.dll' name 'RegisterServiceCtrlHandlerExW';
function SetServiceStatus(hServiceStatus: THandle;
  var lpServiceStatus: TDbWinServiceStatusRecord): BOOL; stdcall;
  external 'advapi32.dll' name 'SetServiceStatus';

var
  GActiveHost: TDbWinServiceHost = nil;
  GActiveWork: TDbWinServiceWork = nil;
  GActiveName: string = '';
  GActiveExitCode: DWORD = 0;
  GActiveCtrlCallback: TDbServiceCtrlCallback = nil;
  GConsoleStopEvent: THandle = 0;
  GDispatchLock: TObject = nil;

function ScmHandlerEx(dwControl, dwEventType: DWORD; lpEventData,
  lpContext: Pointer): DWORD; stdcall;
begin
  Result := NO_ERROR;
  if Assigned(GActiveCtrlCallback) then
    GActiveCtrlCallback(dwControl);
end;

procedure ScmServiceMain(dwNumServicesArgs: DWORD;
  lpServiceArgVectors: Pointer); stdcall;
var
  LHost: TDbWinServiceHost;
begin
  LHost := TDbWinServiceHost.Create(GActiveName, nil, 1000, 30000);
  GActiveHost := LHost;
  try
    LHost.ExecuteServiceMain(GActiveWork, GActiveExitCode);
  finally
    GActiveHost := nil;
    GActiveCtrlCallback := nil;
    LHost.Free;
  end;
end;

function ConsoleCtrlHandler(dwCtrlType: DWORD): BOOL; stdcall;
begin
  if (dwCtrlType in [CTRL_C_EVENT, CTRL_BREAK_EVENT, CTRL_CLOSE_EVENT,
      CTRL_SHUTDOWN_EVENT]) and (GConsoleStopEvent <> 0) then
  begin
    SetEvent(GConsoleStopEvent);
    Result := True;
  end
  else
    Result := False;
end;

type
  TRealScmBackend = class(TInterfacedObject, IDbWinServiceScmBackend)
  public
    function RegisterStatus(const ServiceName: string;
      const OnControl: TDbServiceCtrlCallback; out Handle: THandle;
      out LastError: DWORD): Boolean;
    function ReportStatus(Handle: THandle;
      const Status: TDbWinServiceStatusRecord): Boolean;
  end;

  THeartbeatThread = class(TThread)
  private
    FOwner: TDbWinServiceHost;
    FStop: TEvent;
    FIntervalMs: Cardinal;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TDbWinServiceHost; AStop: TEvent;
      AIntervalMs: Cardinal);
  end;

function TRealScmBackend.RegisterStatus(const ServiceName: string;
  const OnControl: TDbServiceCtrlCallback; out Handle: THandle;
  out LastError: DWORD): Boolean;
begin
  GActiveCtrlCallback := OnControl;
  Handle := RegisterServiceCtrlHandlerExW(PWideChar(ServiceName),
    @ScmHandlerEx, nil);
  if Handle = 0 then
  begin
    LastError := GetLastError;
    GActiveCtrlCallback := nil;
    Exit(False);
  end;
  LastError := ERROR_SUCCESS;
  Result := True;
end;

function TRealScmBackend.ReportStatus(Handle: THandle;
  const Status: TDbWinServiceStatusRecord): Boolean;
var
  LCopy: TDbWinServiceStatusRecord;
begin
  LCopy := Status;
  Result := SetServiceStatus(Handle, LCopy);
end;

constructor THeartbeatThread.Create(AOwner: TDbWinServiceHost; AStop: TEvent;
  AIntervalMs: Cardinal);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FOwner := AOwner;
  FStop := AStop;
  FIntervalMs := AIntervalMs;
  if FIntervalMs = 0 then
    FIntervalMs := 50;
end;

procedure THeartbeatThread.Execute;
begin
  while not Terminated do
  begin
    if FStop.WaitFor(FIntervalMs) = wrSignaled then
      Break;
    if not Terminated then
      FOwner.TickCheckPoint;
  end;
end;

{ TDbWinServiceHost }

constructor TDbWinServiceHost.Create(const AServiceName: string;
  const ABackend: IDbWinServiceScmBackend; AHeartbeatIntervalMs,
  AWaitHintMs: Cardinal);
begin
  inherited Create;
  FServiceName := AServiceName;
  if ABackend <> nil then
    FBackend := ABackend
  else
    FBackend := TRealScmBackend.Create;
  FHeartbeatIntervalMs := AHeartbeatIntervalMs;
  FWaitHintMs := AWaitHintMs;
  FLock := TCriticalSection.Create;
  FHeartbeatStop := TEvent.Create(nil, True, False, '');
  FStopEvent := CreateEventW(nil, True, False, nil);
  FCurrentState := DB_SVC_STOPPED;
end;

destructor TDbWinServiceHost.Destroy;
begin
  StopHeartbeat;
  if FStopEvent <> 0 then
    CloseHandle(FStopEvent);
  FHeartbeatStop.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TDbWinServiceHost.StartHeartbeat;
begin
  if FHeartbeatThread <> nil then
    Exit;
  FHeartbeatStop.ResetEvent;
  FHeartbeatThread := THeartbeatThread.Create(Self, FHeartbeatStop,
    FHeartbeatIntervalMs);
  FHeartbeatThread.Start;
end;

procedure TDbWinServiceHost.StopHeartbeat;
begin
  if FHeartbeatThread = nil then
    Exit;
  FHeartbeatThread.Terminate;
  FHeartbeatStop.SetEvent;
  FHeartbeatThread.WaitFor;
  FreeAndNil(FHeartbeatThread);
end;

procedure TDbWinServiceHost.SetStateLocked(AState, AWin32Exit,
  ASpecificExit: DWORD; AResetCheckPoint: Boolean);
var
  LStatus: TDbWinServiceStatusRecord;
begin
  FCurrentState := AState;
  if AResetCheckPoint then
    FCheckPoint := 0
  else if (AState = DB_SVC_START_PENDING) or (AState = DB_SVC_STOP_PENDING) then
    Inc(FCheckPoint)
  else
    FCheckPoint := 0;

  if FStatusHandle = 0 then
    Exit;
  LStatus := Default(TDbWinServiceStatusRecord);
  LStatus.ServiceType := DB_SVC_WIN32_OWN_PROCESS;
  LStatus.CurrentState := AState;
  if AState = DB_SVC_RUNNING then
    LStatus.ControlsAccepted := DB_SVC_ACCEPT_STOP or DB_SVC_ACCEPT_SHUTDOWN
  else
    LStatus.ControlsAccepted := 0;
  LStatus.Win32ExitCode := AWin32Exit;
  LStatus.ServiceSpecificExitCode := ASpecificExit;
  LStatus.CheckPoint := FCheckPoint;
  if (AState = DB_SVC_START_PENDING) or (AState = DB_SVC_STOP_PENDING) then
    LStatus.WaitHint := FWaitHintMs
  else
    LStatus.WaitHint := 0;
  FBackend.ReportStatus(FStatusHandle, LStatus);
end;

procedure TDbWinServiceHost.TickCheckPoint;
begin
  FLock.Acquire;
  try
    if (FCurrentState = DB_SVC_START_PENDING) or (FCurrentState = DB_SVC_STOP_PENDING) then
      SetStateLocked(FCurrentState, NO_ERROR, 0, False);
  finally
    FLock.Release;
  end;
end;

procedure TDbWinServiceHost.HandleControl(AControl: DWORD);
begin
  case AControl of
    DB_SVC_CONTROL_STOP, DB_SVC_CONTROL_SHUTDOWN:
      begin
        FLock.Acquire;
        try
          if FCurrentState <> DB_SVC_STOPPED then
            SetStateLocked(DB_SVC_STOP_PENDING, NO_ERROR, 0, True);
        finally
          FLock.Release;
        end;
        StartHeartbeat;
        if FStopEvent <> 0 then
          SetEvent(FStopEvent);
      end;
    DB_SVC_CONTROL_INTERROGATE:
      begin
        FLock.Acquire;
        try
          SetStateLocked(FCurrentState, NO_ERROR, 0, False);
        finally
          FLock.Release;
        end;
      end;
  end;
end;

function TDbWinServiceHost.ExecuteServiceMain(const AWork: TDbWinServiceWork;
  out ExitCode: DWORD): Boolean;
var
  LErr: DWORD;
  LReadyCalled: Boolean;
begin
  ExitCode := 0;
  if not Assigned(AWork) then
  begin
    ExitCode := ERROR_INVALID_PARAMETER;
    Exit(False);
  end;
  if not FBackend.RegisterStatus(FServiceName,
    procedure(Control: DWORD)
    begin
      HandleControl(Control);
    end, FStatusHandle, LErr) then
  begin
    ExitCode := LErr;
    Exit(False);
  end;

  LReadyCalled := False;
  FLock.Acquire;
  try
    SetStateLocked(DB_SVC_START_PENDING, NO_ERROR, 0, True);
  finally
    FLock.Release;
  end;
  StartHeartbeat;
  try
    try
      ExitCode := AWork(FStopEvent,
        procedure
        begin
          if LReadyCalled then
            Exit;
          LReadyCalled := True;
          StopHeartbeat;
          FLock.Acquire;
          try
            if WaitForSingleObject(FStopEvent, 0) <> WAIT_OBJECT_0 then
              SetStateLocked(DB_SVC_RUNNING, NO_ERROR, 0, True);
          finally
            FLock.Release;
          end;
        end);
    except
      ExitCode := ERROR_EXCEPTION_IN_SERVICE;
    end;
  finally
    StopHeartbeat;
    FLock.Acquire;
    try
      if ExitCode = 0 then
        SetStateLocked(DB_SVC_STOPPED, NO_ERROR, 0, True)
      else
        SetStateLocked(DB_SVC_STOPPED, DB_ERROR_SERVICE_SPECIFIC_ERROR, ExitCode, True);
    finally
      FLock.Release;
    end;
  end;
  Result := ExitCode = 0;
end;

{ CLI & Launchers }

function ParseWinServiceArgs(const Args: TArray<string>): TDbWinServiceArgs;
var
  I: Integer;
  A: string;

  function TakeValue(out Val: string): Boolean;
  begin
    if I + 1 <= High(Args) then
    begin
      Inc(I);
      Val := Args[I];
      Result := True;
    end
    else
    begin
      Val := '';
      Result := False;
    end;
  end;

begin
  Result := Default(TDbWinServiceArgs);
  I := 0;
  while I <= High(Args) do
  begin
    A := LowerCase(Trim(Args[I]));
    if (A = '--service') then
    begin
      if Result.Command <> wscNone then
      begin
        Result.Command := wscInvalid;
        Result.ErrorMessage := 'Conflicting mode flags';
        Exit;
      end;
      Result.Command := wscService;
    end
    else if A = '--console' then
    begin
      if Result.Command <> wscNone then
      begin
        Result.Command := wscInvalid;
        Result.ErrorMessage := 'Conflicting mode flags';
        Exit;
      end;
      Result.Command := wscConsole;
    end
    else if A = '--install' then
    begin
      if Result.Command <> wscNone then
      begin
        Result.Command := wscInvalid;
        Result.ErrorMessage := 'Conflicting mode flags';
        Exit;
      end;
      Result.Command := wscInstall;
    end
    else if A = '--upgrade' then
    begin
      if Result.Command <> wscNone then
      begin
        Result.Command := wscInvalid;
        Result.ErrorMessage := 'Conflicting mode flags';
        Exit;
      end;
      Result.Command := wscUpgrade;
    end
    else if A = '--uninstall' then
    begin
      if Result.Command <> wscNone then
      begin
        Result.Command := wscInvalid;
        Result.ErrorMessage := 'Conflicting mode flags';
        Exit;
      end;
      Result.Command := wscUninstall;
    end
    else if A = '--status' then
    begin
      if Result.Command <> wscNone then
      begin
        Result.Command := wscInvalid;
        Result.ErrorMessage := 'Conflicting mode flags';
        Exit;
      end;
      Result.Command := wscStatus;
    end
    else if A = '--pipe-name' then
    begin
      if not TakeValue(Result.PipeName) then
      begin
        Result.Command := wscInvalid;
        Result.ErrorMessage := 'Missing value for --pipe-name';
        Exit;
      end;
    end
    else if A = '--data-dir' then
    begin
      if not TakeValue(Result.DataDir) then
      begin
        Result.Command := wscInvalid;
        Result.ErrorMessage := 'Missing value for --data-dir';
        Exit;
      end;
    end
    else if A = '--volumes' then
    begin
      if not TakeValue(Result.VolumesCsv) then
      begin
        Result.Command := wscInvalid;
        Result.ErrorMessage := 'Missing value for --volumes';
        Exit;
      end;
    end
    else if A = '--purge-data' then
      Result.PurgeData := True
    else
    begin
      Result.Command := wscInvalid;
      Result.ErrorMessage := 'Unknown flag: ' + Args[I];
      Exit;
    end;
    Inc(I);
  end;
  if Result.Command = wscNone then
  begin
    Result.Command := wscInvalid;
    Result.ErrorMessage := 'Explicit mode required (--service|--console|--install|--upgrade|--uninstall|--status)';
  end;
end;

function ParseWinServiceCommandLine: TDbWinServiceArgs;
var
  Args: TArray<string>;
  I: Integer;
begin
  SetLength(Args, ParamCount);
  for I := 1 to ParamCount do
    Args[I - 1] := ParamStr(I);
  Result := ParseWinServiceArgs(Args);
end;

function RunAsWindowsService(const AServiceName: string;
  const AWork: TDbWinServiceWork; out ErrorMessage: string): DWORD;
var
  LTable: TServiceDispatchTable;
begin
  ErrorMessage := '';
  TMonitor.Enter(GDispatchLock);
  try
    GActiveName := AServiceName;
    GActiveWork := AWork;
    GActiveExitCode := 0;
    LTable[0].lpServiceName := PWideChar(AServiceName);
    LTable[0].lpServiceProc := @ScmServiceMain;
    LTable[1].lpServiceName := nil;
    LTable[1].lpServiceProc := nil;
    // Explicit --service mode NEVER guesses or falls back to console.
    if not StartServiceCtrlDispatcherW(@LTable[0]) then
    begin
      Result := GetLastError;
      ErrorMessage := Format('StartServiceCtrlDispatcherW failed (%u): --service must be started by SCM', [Result]);
      Exit;
    end;
    Result := GActiveExitCode;
  finally
    GActiveWork := nil;
    TMonitor.Exit(GDispatchLock);
  end;
end;

function RunAsConsoleService(const AWork: TDbWinServiceWork): DWORD;
var
  LStop: THandle;
begin
  if not Assigned(AWork) then
    Exit(ERROR_INVALID_PARAMETER);
  LStop := CreateEventW(nil, True, False, nil);
  if LStop = 0 then
    Exit(GetLastError);
  GConsoleStopEvent := LStop;
  SetConsoleCtrlHandler(@ConsoleCtrlHandler, True);
  try
    Result := AWork(LStop,
      procedure
      begin
      end);
  finally
    SetConsoleCtrlHandler(@ConsoleCtrlHandler, False);
    GConsoleStopEvent := 0;
    CloseHandle(LStop);
  end;
end;

initialization
  GDispatchLock := TObject.Create;

finalization
  FreeAndNil(GDispatchLock);

end.
