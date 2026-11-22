program Test.WO20261117.WaterfallShell;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  Vcl.Forms,
  DUnitX.Loggers.Console,
  DUnitX.Loggers.Xml.NUnit,
  DUnitX.TestFramework,
  Test.DeepBase.VCL.HB.Waterfall.Wizard in 'Test.DeepBase.VCL.HB.Waterfall.Wizard.pas',
  Test.DeepBase.VCL.DeepShell.ProviderLifecycle in 'Test.DeepBase.VCL.DeepShell.ProviderLifecycle.pas';

var
  LRunner: ITestRunner;
  LResults: IRunResults;
  LLogger: ITestLogger;
  LXml: ITestLogger;
begin
  Application.Initialize;
  Application.ShowMainForm := False;
  try
    TDUnitX.CheckCommandLine;
    LRunner := TDUnitX.CreateRunner;
    LRunner.UseRTTI := True;
    LRunner.FailsOnNoAsserts := True;
    LLogger := TDUnitXConsoleLogger.Create(True);
    LRunner.AddLogger(LLogger);
    if TDUnitX.Options.XMLOutputFile <> '' then
    begin
      LXml := TDUnitXXMLNUnitFileLogger.Create(TDUnitX.Options.XMLOutputFile);
      LRunner.AddLogger(LXml);
    end;
    LResults := LRunner.Execute;
    if not LResults.AllPassed then
      ExitCode := 1;
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 2;
    end;
  end;
end.
