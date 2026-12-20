program TestDeepBaseIcsConformance;

{$APPTYPE CONSOLE}
{$WARN IMPLICIT_STRING_CAST OFF}

uses
  System.SysUtils,
  Test.DeepBase.ICS.Conformance in 'Test.DeepBase.ICS.Conformance.pas',
  Test.DeepBase.ICS.W35Conformance in 'Test.DeepBase.ICS.W35Conformance.pas',
  Test.DeepBase.ICS.KitConformance in 'Test.DeepBase.ICS.KitConformance.pas';

var
  Total, Failed, W35Total, W35Failed, KitTotal, KitFailed: Integer;
  FailureReport, W35Report, KitReport: string;
  Passed, W35Passed, KitPassed: Boolean;
begin
  ReportMemoryLeaksOnShutdown := True;
  Passed := RunAllIcsConformanceChecks(Total, Failed, FailureReport,
    procedure(const ALine: string)
    begin
      Writeln(ALine);
    end);
  W35Passed := RunAllW35ConformanceChecks(W35Total, W35Failed, W35Report,
    procedure(const ALine: string)
    begin
      Writeln(ALine);
    end);
  KitPassed := RunAllKitConformanceChecks(KitTotal, KitFailed, KitReport,
    procedure(const ALine: string)
    begin
      Writeln(ALine);
    end);
  Total := Total + W35Total + KitTotal;
  Failed := Failed + W35Failed + KitFailed;
  Passed := Passed and W35Passed and KitPassed;
  if W35Report <> '' then
  begin
    if FailureReport <> '' then
      FailureReport := FailureReport + sLineBreak + W35Report
    else
      FailureReport := W35Report;
  end;
  if KitReport <> '' then
  begin
    if FailureReport <> '' then
      FailureReport := FailureReport + sLineBreak + KitReport
    else
      FailureReport := KitReport;
  end;
  Writeln(Format('TOTAL=%d FAIL=%d RESULT=%s',
    [Total, Failed, BoolToStr(Passed, True)]));
  if Passed then
    ExitCode := 0
  else
  begin
    Writeln(FailureReport);
    ExitCode := 1;
  end;
end.
