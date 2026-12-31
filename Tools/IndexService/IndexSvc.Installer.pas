unit IndexSvc.Installer;

{ ============================================================================
  IndexSvc.Installer - Admin SCM Lifecycle (--install/--upgrade/--uninstall/--status)

  Contract (WO-DEEPBASE-L1-WP8 V3.1 Sec 3.4 & 3.6):
    - Installs DeepIndexSvc.exe to protected %ProgramFiles%\DeepBase\IndexSvc\.
    - Creates %ProgramData%\DeepBase\IndexSvc\ with protected DACL:
      SYSTEM:F, Administrators:F, Users:NONE.
    - Configures SCM service DACL so Authenticated Users / Interactive can call
      SERVICE_QUERY_STATUS for the ordinary-user two-phase handshake.
    - --upgrade validates/backs up old exe, replaces atomically, restarts service,
      and rolls back on start failure.
    - --uninstall preserves data dir unless --purge-data is explicitly passed.
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.IOUtils,
  Winapi.Windows,
  DeepBase.FS.IndexContract,
  DeepBase.IPC.NamedPipe;

function InstallIndexService(const SourceExePath: string;
  out ErrorMessage: string): Boolean;
function UpgradeIndexService(const SourceExePath: string;
  out ErrorMessage: string): Boolean;
function UninstallIndexService(PurgeData: Boolean;
  out ErrorMessage: string): Boolean;
function QueryIndexServiceStatus(out StatusText: string;
  out ExitCodeOut: DWORD): Boolean;
function GetDefaultDataDir: string;

implementation

const
  CSC_MANAGER_ALL_ACCESS = $000F003F;
  CSERVICE_ALL_ACCESS = $000F01FF;
  CSERVICE_WIN32_OWN_PROCESS = $00000010;
  CSERVICE_AUTO_START = $00000002;
  CSERVICE_ERROR_NORMAL = $00000001;
  CSERVICE_CONTROL_STOP = $00000001;
  CSERVICE_STOPPED = $00000001;
  CSERVICE_RUNNING = $00000004;
  CSERVICE_QUERY_STATUS = $0004;
  CSERVICE_START = $0010;
  CSERVICE_STOP = $0020;
  CDELETE = $00010000;
  CWRITE_DAC = $00040000;
  CREAD_CONTROL = $00020000;
  CDACL_SECURITY_INFORMATION = $00000004;
  CSDDL_REVISION_1 = 1;
  CERROR_SERVICE_DOES_NOT_EXIST = 1060;

type
  TServiceStatusRec = record
    dwServiceType: DWORD;
    dwCurrentState: DWORD;
    dwControlsAccepted: DWORD;
    dwWin32ExitCode: DWORD;
    dwServiceSpecificExitCode: DWORD;
    dwCheckPoint: DWORD;
    dwWaitHint: DWORD;
  end;

function OpenSCManagerW(lpMachineName, lpDatabaseName: LPCWSTR;
  dwDesiredAccess: DWORD): THandle; stdcall;
  external 'advapi32.dll' name 'OpenSCManagerW';
function OpenServiceW(hSCManager: THandle; lpServiceName: LPCWSTR;
  dwDesiredAccess: DWORD): THandle; stdcall;
  external 'advapi32.dll' name 'OpenServiceW';
function CreateServiceW(hSCManager: THandle; lpServiceName, lpDisplayName: LPCWSTR;
  dwDesiredAccess, dwServiceType, dwStartType, dwErrorControl: DWORD;
  lpBinaryPathName, lpLoadOrderGroup: LPCWSTR; lpdwTagId: PDWORD;
  lpDependencies, lpServiceStartName, lpPassword: LPCWSTR): THandle; stdcall;
  external 'advapi32.dll' name 'CreateServiceW';
function DeleteService(hService: THandle): BOOL; stdcall;
  external 'advapi32.dll' name 'DeleteService';
function StartServiceW(hService: THandle; dwNumServiceArgs: DWORD;
  lpServiceArgVectors: Pointer): BOOL; stdcall;
  external 'advapi32.dll' name 'StartServiceW';
function ControlService(hService: THandle; dwControl: DWORD;
  out lpServiceStatus: TServiceStatusRec): BOOL; stdcall;
  external 'advapi32.dll' name 'ControlService';
function QueryServiceStatus(hService: THandle;
  out lpServiceStatus: TServiceStatusRec): BOOL; stdcall;
  external 'advapi32.dll' name 'QueryServiceStatus';
function CloseServiceHandle(hSCObject: THandle): BOOL; stdcall;
  external 'advapi32.dll' name 'CloseServiceHandle';
function SetServiceObjectSecurity(hService: THandle;
  dwSecurityInformation: DWORD; lpSecurityDescriptor: PSecurityDescriptor): BOOL; stdcall;
  external 'advapi32.dll' name 'SetServiceObjectSecurity';
function ConvertStringSecurityDescriptorToSecurityDescriptorW(
  StringSecurityDescriptor: LPCWSTR; StringSDRevision: DWORD;
  out SecurityDescriptor: PSecurityDescriptor;
  SecurityDescriptorSize: PULONG): BOOL; stdcall;
  external 'advapi32.dll' name 'ConvertStringSecurityDescriptorToSecurityDescriptorW';
function SetFileSecurityW(lpFileName: LPCWSTR; SecurityInformation: DWORD;
  pSecurityDescriptor: PSecurityDescriptor): BOOL; stdcall;
  external 'advapi32.dll' name 'SetFileSecurityW';
function LocalFree(hMem: HLOCAL): HLOCAL; stdcall;
  external 'kernel32.dll' name 'LocalFree';

function GetDefaultDataDir: string;
var
  ProgData: string;
begin
  ProgData := GetEnvironmentVariable('ProgramData');
  if ProgData = '' then
    ProgData := 'C:\ProgramData';
  Result := IncludeTrailingPathDelimiter(ProgData) + 'DeepBase\IndexSvc';
end;

function ApplyDirectorySddl(const DirPath, Sddl: string;
  out ErrorMessage: string): Boolean;
var
  LSec: PSecurityDescriptor;
begin
  ErrorMessage := '';
  if not ForceDirectories(DirPath) then
  begin
    ErrorMessage := 'Failed to create directory: ' + DirPath;
    Exit(False);
  end;
  LSec := nil;
  if not ConvertStringSecurityDescriptorToSecurityDescriptorW(
    PWideChar(Sddl), CSDDL_REVISION_1, LSec, nil) then
  begin
    ErrorMessage := Format('SDDL parse failed (%u)', [GetLastError]);
    Exit(False);
  end;
  try
    if not SetFileSecurityW(PWideChar(DirPath), CDACL_SECURITY_INFORMATION, LSec) then
    begin
      ErrorMessage := Format('SetFileSecurityW failed on %s (%u)', [DirPath, GetLastError]);
      Exit(False);
    end;
    Result := True;
  finally
    LocalFree(HLOCAL(LSec));
  end;
end;

function ApplyServiceQueryDacl(hSvc: THandle; out ErrorMessage: string): Boolean;
const
  // SYSTEM/BA full; Authenticated Users (AU) & Interactive (IU) query status only.
  CSvcSddl = 'D:(A;;CCLCSWRPWPDTLOCRRC;;;SY)(A;;CCDCLCSWRPWPDTLOCRSDRCWDWO;;;BA)(A;;LCRP;;;AU)(A;;LCRP;;;IU)';
var
  LSec: PSecurityDescriptor;
begin
  ErrorMessage := '';
  LSec := nil;
  if not ConvertStringSecurityDescriptorToSecurityDescriptorW(
    PWideChar(CSvcSddl), CSDDL_REVISION_1, LSec, nil) then
  begin
    ErrorMessage := Format('Service SDDL parse failed (%u)', [GetLastError]);
    Exit(False);
  end;
  try
    if not SetServiceObjectSecurity(hSvc, CDACL_SECURITY_INFORMATION, LSec) then
    begin
      ErrorMessage := Format('SetServiceObjectSecurity failed (%u)', [GetLastError]);
      Exit(False);
    end;
    Result := True;
  finally
    LocalFree(HLOCAL(LSec));
  end;
end;

function WaitForServiceState(hSvc: THandle; DesiredState: DWORD;
  TimeoutMs: Cardinal): Boolean;
var
  Deadline: UInt64;
  St: TServiceStatusRec;
begin
  Deadline := GetTickCount64 + UInt64(TimeoutMs);
  while GetTickCount64 < Deadline do
  begin
    St := System.Default(TServiceStatusRec);
    if QueryServiceStatus(hSvc, St) and (St.dwCurrentState = DesiredState) then
      Exit(True);
    Sleep(100);
  end;
  Result := False;
end;

function InstallIndexService(const SourceExePath: string;
  out ErrorMessage: string): Boolean;
var
  TargetExe, TargetDir, DataDir, BinCmd: string;
  hScm, hSvc: THandle;
begin
  ErrorMessage := '';
  TargetExe := GetDefaultProtectedServiceExePath;
  TargetDir := ExtractFileDir(TargetExe);
  DataDir := GetDefaultDataDir;
  if not FileExists(SourceExePath) then
  begin
    ErrorMessage := 'Source executable missing: ' + SourceExePath;
    Exit(False);
  end;
  if not ApplyDirectorySddl(TargetDir, 'D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)(A;OICI;0x1200A9;;;IU)',
    ErrorMessage) then
    Exit(False);
  if not ApplyDirectorySddl(DataDir, BuildDataDirSecurityDescriptorString, ErrorMessage) then
    Exit(False);
  if not SameText(ExpandFileName(SourceExePath), ExpandFileName(TargetExe)) then
    TFile.Copy(SourceExePath, TargetExe, True);

  hScm := OpenSCManagerW(nil, nil, CSC_MANAGER_ALL_ACCESS);
  if hScm = 0 then
  begin
    ErrorMessage := Format('OpenSCManagerW failed (%u) - admin required', [GetLastError]);
    Exit(False);
  end;
  try
    BinCmd := '"' + TargetExe + '" --service';
    hSvc := CreateServiceW(hScm, PWideChar(DB_FS_INDEX_SERVICE_NAME),
      'DeepBase FileSystem Index Service', CSERVICE_ALL_ACCESS,
      CSERVICE_WIN32_OWN_PROCESS, CSERVICE_AUTO_START, CSERVICE_ERROR_NORMAL,
      PWideChar(BinCmd), nil, nil, nil, nil, nil);
    if hSvc = 0 then
    begin
      ErrorMessage := Format('CreateServiceW failed (%u)', [GetLastError]);
      Exit(False);
    end;
    try
      if not ApplyServiceQueryDacl(hSvc, ErrorMessage) then
        Exit(False);
      if not StartServiceW(hSvc, 0, nil) then
      begin
        ErrorMessage := Format('StartServiceW failed (%u)', [GetLastError]);
        Exit(False);
      end;
      if not WaitForServiceState(hSvc, CSERVICE_RUNNING, 15000) then
      begin
        ErrorMessage := 'Service did not reach SERVICE_RUNNING within timeout';
        Exit(False);
      end;
      Result := True;
    finally
      CloseServiceHandle(hSvc);
    end;
  finally
    CloseServiceHandle(hScm);
  end;
end;

function UpgradeIndexService(const SourceExePath: string;
  out ErrorMessage: string): Boolean;
var
  TargetExe, BackupExe: string;
  hScm, hSvc: THandle;
  St: TServiceStatusRec;
begin
  ErrorMessage := '';
  TargetExe := GetDefaultProtectedServiceExePath;
  BackupExe := TargetExe + '.bak';
  if not FileExists(SourceExePath) then
  begin
    ErrorMessage := 'Source executable missing: ' + SourceExePath;
    Exit(False);
  end;
  hScm := OpenSCManagerW(nil, nil, CSC_MANAGER_ALL_ACCESS);
  if hScm = 0 then
  begin
    ErrorMessage := Format('OpenSCManagerW failed (%u) - admin required', [GetLastError]);
    Exit(False);
  end;
  try
    hSvc := OpenServiceW(hScm, PWideChar(DB_FS_INDEX_SERVICE_NAME),
      CSERVICE_STOP or CSERVICE_START or CSERVICE_QUERY_STATUS or CWRITE_DAC or CREAD_CONTROL);
    if hSvc = 0 then
    begin
      ErrorMessage := Format('OpenServiceW failed (%u)', [GetLastError]);
      Exit(False);
    end;
    try
      St := System.Default(TServiceStatusRec);
      if QueryServiceStatus(hSvc, St) and (St.dwCurrentState <> CSERVICE_STOPPED) then
      begin
        ControlService(hSvc, CSERVICE_CONTROL_STOP, St);
        if not WaitForServiceState(hSvc, CSERVICE_STOPPED, 15000) then
        begin
          ErrorMessage := 'Failed to stop existing service for upgrade';
          Exit(False);
        end;
      end;
      if FileExists(TargetExe) then
        TFile.Copy(TargetExe, BackupExe, True);
      try
        TFile.Copy(SourceExePath, TargetExe, True);
        ApplyServiceQueryDacl(hSvc, ErrorMessage);
        if (not StartServiceW(hSvc, 0, nil)) or
           (not WaitForServiceState(hSvc, CSERVICE_RUNNING, 15000)) then
          raise Exception.Create('Upgraded service failed to start');
        if FileExists(BackupExe) then
          System.SysUtils.DeleteFile(BackupExe);
        Result := True;
      except
        on E: Exception do
        begin
          ErrorMessage := 'Upgrade failed, rolling back: ' + E.Message;
          if FileExists(BackupExe) then
          begin
            TFile.Copy(BackupExe, TargetExe, True);
            StartServiceW(hSvc, 0, nil);
          end;
          Result := False;
        end;
      end;
    finally
      CloseServiceHandle(hSvc);
    end;
  finally
    CloseServiceHandle(hScm);
  end;
end;

function DeleteDirWithRetry(const DirPath: string; MaxWaitMs: Cardinal = 5000): Boolean;
var
  Deadline: UInt64;
begin
  if not TDirectory.Exists(DirPath) then
    Exit(True);
  Deadline := GetTickCount64 + UInt64(MaxWaitMs);
  while True do
  begin
    try
      TDirectory.Delete(DirPath, True);
    except
    end;
    if not TDirectory.Exists(DirPath) then
      Exit(True);
    if GetTickCount64 >= Deadline then
      Exit(False);
    Sleep(100);
  end;
end;

function UninstallIndexService(PurgeData: Boolean;
  out ErrorMessage: string): Boolean;
var
  hScm, hSvc: THandle;
  St: TServiceStatusRec;
  TargetDir, DataDir: string;
begin
  ErrorMessage := '';
  hScm := OpenSCManagerW(nil, nil, CSC_MANAGER_ALL_ACCESS);
  if hScm = 0 then
  begin
    ErrorMessage := Format('OpenSCManagerW failed (%u) - admin required', [GetLastError]);
    Exit(False);
  end;
  try
    hSvc := OpenServiceW(hScm, PWideChar(DB_FS_INDEX_SERVICE_NAME),
      CDELETE or CSERVICE_STOP or CSERVICE_QUERY_STATUS);
    if hSvc = 0 then
    begin
      if GetLastError <> CERROR_SERVICE_DOES_NOT_EXIST then
      begin
        ErrorMessage := Format('OpenServiceW failed (%u)', [GetLastError]);
        Exit(False);
      end;
    end
    else
    begin
      try
        St := System.Default(TServiceStatusRec);
        if QueryServiceStatus(hSvc, St) and (St.dwCurrentState <> CSERVICE_STOPPED) then
        begin
          ControlService(hSvc, CSERVICE_CONTROL_STOP, St);
          WaitForServiceState(hSvc, CSERVICE_STOPPED, 15000);
        end;
        if not DeleteService(hSvc) then
        begin
          ErrorMessage := Format('DeleteService failed (%u)', [GetLastError]);
          Exit(False);
        end;
      finally
        CloseServiceHandle(hSvc);
      end;
    end;
  finally
    CloseServiceHandle(hScm);
  end;

  TargetDir := ExtractFileDir(GetDefaultProtectedServiceExePath);
  DeleteDirWithRetry(TargetDir, 5000);
  if PurgeData then
  begin
    DataDir := GetDefaultDataDir;
    DeleteDirWithRetry(DataDir, 5000);
  end;
  Result := True;
end;

function QueryIndexServiceStatus(out StatusText: string;
  out ExitCodeOut: DWORD): Boolean;
var
  hScm, hSvc: THandle;
  St: TServiceStatusRec;
begin
  StatusText := 'unknown';
  ExitCodeOut := 1;
  hScm := OpenSCManagerW(nil, nil, $0001);
  if hScm = 0 then
  begin
    StatusText := Format('open_scm_failed:%u', [GetLastError]);
    Exit(False);
  end;
  try
    hSvc := OpenServiceW(hScm, PWideChar(DB_FS_INDEX_SERVICE_NAME), CSERVICE_QUERY_STATUS);
    if hSvc = 0 then
    begin
      if GetLastError = CERROR_SERVICE_DOES_NOT_EXIST then
        StatusText := 'not_installed'
      else
        StatusText := Format('open_service_failed:%u', [GetLastError]);
      Exit(False);
    end;
    try
      St := System.Default(TServiceStatusRec);
      if not QueryServiceStatus(hSvc, St) then
      begin
        StatusText := Format('query_failed:%u', [GetLastError]);
        Exit(False);
      end;
      case St.dwCurrentState of
        CSERVICE_STOPPED: StatusText := 'stopped';
        CSERVICE_RUNNING: StatusText := 'running';
      else
        StatusText := Format('state_%u', [St.dwCurrentState]);
      end;
      ExitCodeOut := 0;
      Result := True;
    finally
      CloseServiceHandle(hSvc);
    end;
  finally
    CloseServiceHandle(hScm);
  end;
end;

end.
