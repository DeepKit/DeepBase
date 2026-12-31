program DeepBaseFsIndexTests;

{$APPTYPE CONSOLE}
{$STRONGLINKTYPES ON}

uses
  System.SysUtils,
  DUnitX.TestFramework,
  DUnitX.Loggers.Console,
  DUnitX.Loggers.Xml.NUnit,
  Test.DeepBase.FS.IndexContract in 'Test.DeepBase.FS.IndexContract.pas',
  Test.DeepBase.FS.PinyinAndHost in 'Test.DeepBase.FS.PinyinAndHost.pas',
  Test.DeepBase.FS.NamedPipe in 'Test.DeepBase.FS.NamedPipe.pas',
  Test.DeepBase.FS.NtfsIndex in 'Test.DeepBase.FS.NtfsIndex.pas',
  IndexSvc.MmapStore in '..\Tools\IndexService\IndexSvc.MmapStore.pas',
  IndexSvc.DeltaOverlay in '..\Tools\IndexService\IndexSvc.DeltaOverlay.pas',
  IndexSvc.Engine in '..\Tools\IndexService\IndexSvc.Engine.pas',
  IndexSvc.Snapshot in '..\Tools\IndexService\IndexSvc.Snapshot.pas',
  IndexSvc.RpcServer in '..\Tools\IndexService\IndexSvc.RpcServer.pas',
  Test.DeepBase.FS.IndexEngine in 'Test.DeepBase.FS.IndexEngine.pas',
  Test.DeepBase.FS.IndexClient in 'Test.DeepBase.FS.IndexClient.pas';

var
  LRunner: ITestRunner;
  LResults: IRunResults;
  LAllPassed: Boolean;
begin
  {$IFDEF DEBUG}
  ReportMemoryLeaksOnShutdown := True;
  {$ELSE}
  ReportMemoryLeaksOnShutdown := False;
  {$ENDIF}
  try
    if (ParamCount >= 2) and (ParamStr(1) = '--pipe-interop-server') then
    begin
      ExitCode := RunPipeInteropServerMode(ParamStr(2), 10000);
      Halt(ExitCode);
    end;
    TDUnitX.CheckCommandLine;
    LRunner := TDUnitX.CreateRunner;
    LRunner.UseRTTI := True;
    LRunner.FailsOnNoAsserts := True;
    LRunner.AddLogger(TDUnitXConsoleLogger.Create(True));
    if TDUnitX.Options.XMLOutputFile <> '' then
      LRunner.AddLogger(TDUnitXXMLNUnitFileLogger.Create(TDUnitX.Options.XMLOutputFile));
    LResults := LRunner.Execute;
    LAllPassed := LResults.AllPassed and (LResults.TestCount > 0);
    LResults := nil;
    LRunner := nil;
    if not LAllPassed then
      ExitCode := 1;
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 2;
    end;
  end;
end.
