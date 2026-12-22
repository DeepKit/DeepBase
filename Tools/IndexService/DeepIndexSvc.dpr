program DeepIndexSvc;

{$APPTYPE CONSOLE}

{ ============================================================================
  DeepIndexSvc - Standalone Read-Only NTFS Metadata Index Service

  Strict static closure (WO-DEEPBASE-L1-WP8 V3.1 Sec 3.6):
    - ZERO Vcl.*
    - ZERO Indy / Id*
    - ZERO DeepBase.Commerce*
    - ZERO DeepBase.Everything*
    - ZERO DeepBase.FileWatcher
  ============================================================================ }

uses
  System.SysUtils,
  Winapi.Windows,
  DeepBase.FS.IndexContract in '..\..\Core\DeepBase.FS.IndexContract.pas',
  DeepBase.Text.Pinyin in '..\..\Features\DeepBase.Text.Pinyin.pas',
  DeepBase.WinService.Host in '..\..\Features\DeepBase.WinService.Host.pas',
  DeepBase.IPC.NamedPipe in '..\..\Features\DeepBase.IPC.NamedPipe.pas',
  DeepBase.FS.NtfsIndex in '..\..\Features\DeepBase.FS.NtfsIndex.pas',
  IndexSvc.Visibility in 'IndexSvc.Visibility.pas',
  IndexSvc.Engine in 'IndexSvc.Engine.pas',
  IndexSvc.Queries in 'IndexSvc.Queries.pas',
  IndexSvc.Snapshot in 'IndexSvc.Snapshot.pas',
  IndexSvc.RpcServer in 'IndexSvc.RpcServer.pas',
  IndexSvc.Installer in 'IndexSvc.Installer.pas',
  IndexSvc.VolumeHost in 'IndexSvc.VolumeHost.pas';

function RunServer(AStopEvent: THandle; const AOnReady: TProc;
  const APipeName: string; AServerMode: TDbFsServerMode;
  const ADataDir, AVolumesCsv: string): DWORD;
var
  LServer: TDbIndexRpcServer;
  LVolHost: TDbVolumeHostManager;
begin
  Result := 0;
  if (ADataDir <> '') then
    ForceDirectories(ADataDir);
  LServer := TDbIndexRpcServer.Create(APipeName, AServerMode, AStopEvent);
  try
    LVolHost := TDbVolumeHostManager.Create(ADataDir, AStopEvent, LServer, AVolumesCsv);
    try
      // Start background NTFS cold-build/tail workers so pipe accept stays immediate.
      LVolHost.StartAll;
      try
        LServer.RunAcceptLoop(AOnReady);
      finally
        LVolHost.StopAndJoin;
      end;
    finally
      LVolHost.Free;
    end;
  finally
    LServer.Free;
  end;
end;

var
  LArgs: TDbWinServiceArgs;
  LPipe, LData, LErr, LStatus: string;
  LCode: DWORD;
begin
  LArgs := ParseWinServiceCommandLine;
  case LArgs.Command of
    wscService:
      begin
        LPipe := DB_FS_INDEX_PIPE_NAME;
        LData := GetDefaultDataDir;
        LCode := RunAsWindowsService(DB_FS_INDEX_SERVICE_NAME,
          function(AStopEvent: THandle; const AOnReady: TProc): DWORD
          begin
            Result := RunServer(AStopEvent, AOnReady, LPipe, smService, LData, LArgs.VolumesCsv);
          end, LErr);
        if LCode <> 0 then
          Writeln(ErrOutput, LErr);
        ExitCode := Integer(LCode);
      end;
    wscConsole:
      begin
        if LArgs.PipeName <> '' then
          LPipe := LArgs.PipeName
        else
          LPipe := DB_FS_INDEX_PIPE_NAME;
        if LArgs.DataDir <> '' then
          LData := LArgs.DataDir
        else
          LData := GetDefaultDataDir;
        Writeln('DeepIndexSvc console mode listening on ' + LPipe);
        ExitCode := Integer(RunAsConsoleService(
          function(AStopEvent: THandle; const AOnReady: TProc): DWORD
          begin
            Result := RunServer(AStopEvent, AOnReady, LPipe, smSameUser, LData, LArgs.VolumesCsv);
          end));
      end;
    wscInstall:
      begin
        if InstallIndexService(ParamStr(0), LErr) then
        begin
          Writeln('OK: installed');
          ExitCode := 0;
        end
        else
        begin
          Writeln(ErrOutput, 'ERROR: ' + LErr);
          ExitCode := 2;
        end;
      end;
    wscUpgrade:
      begin
        if UpgradeIndexService(ParamStr(0), LErr) then
        begin
          Writeln('OK: upgraded');
          ExitCode := 0;
        end
        else
        begin
          Writeln(ErrOutput, 'ERROR: ' + LErr);
          ExitCode := 2;
        end;
      end;
    wscUninstall:
      begin
        if UninstallIndexService(LArgs.PurgeData, LErr) then
        begin
          Writeln('OK: uninstalled');
          ExitCode := 0;
        end
        else
        begin
          Writeln(ErrOutput, 'ERROR: ' + LErr);
          ExitCode := 2;
        end;
      end;
    wscStatus:
      begin
        QueryIndexServiceStatus(LStatus, LCode);
        Writeln(LStatus);
        ExitCode := Integer(LCode);
      end;
  else
    Writeln(ErrOutput, 'ERROR: ' + LArgs.ErrorMessage);
    ExitCode := 64;
  end;
end.
