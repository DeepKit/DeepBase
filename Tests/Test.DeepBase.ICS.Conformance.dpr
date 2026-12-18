program TestDeepBaseIcsConformance;

{$APPTYPE CONSOLE}
{$WARN IMPLICIT_STRING_CAST OFF}

uses
  System.SysUtils,
  Test.DeepBase.ICS.Conformance in 'Test.DeepBase.ICS.Conformance.pas';

var
  Total, Failed: Integer;
  FailureReport: string;
  Passed: Boolean;
begin
  ReportMemoryLeaksOnShutdown := True;
  Passed := RunAllIcsConformanceChecks(Total, Failed, FailureReport,
    procedure(const ALine: string)
    begin
      Writeln(ALine);
    end);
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
