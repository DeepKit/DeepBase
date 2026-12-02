{ ============================================================================
  Test.DeepBase.DiagnosticLogger

  Diagnostic ITestLogger that writes each test and fixture event to
  Tests/Logs/test-diagnostic.log with a timestamp. The file is opened
  in append mode so each event is persisted immediately; when the test
  suite hangs the log shows exactly which test was the last one to
  start/complete.

  Also maintains an incremental NUnit-style XML (same path as --xmlfile
  when provided via Create overload, otherwise Logs/incremental-results.xml)
  that is rewritten after every test end so a killed process still leaves
  per-case results on disk.

  Register alongside TDUnitXConsoleLogger via Runner.AddLogger.
 ============================================================================ }

unit Test.DeepBase.DiagnosticLogger;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Generics.Collections,
  {$IFDEF MSWINDOWS}Winapi.Windows,{$ENDIF}
  DUnitX.TestFramework,
  DUnitX.Loggers.Null;

type
  TDunitXDiagnosticLogger = class(TDUnitXNullLogger)
  strict private
    FWriter: TStreamWriter;
    FXmlPath: string;
    FResults: TList<string>; // one <test-case .../> element per finished test
    FTotal, FFailures, FErrors, FIgnored: Integer;
    FRunComplete: Boolean; // OnTestingEnds → True; Destroy must not re-mark incomplete
    FHandleSeq: Integer;
    FLastHandleCount: DWORD;
    procedure WriteLn(const ALine: string);
    procedure RecordCase(const AFullName, AResult: string; const AMessage: string = '');
    procedure FlushXml;
    procedure SampleProcessHandles(const AWhere, AName: string);
    class function XmlEscape(const S: string): string; static;
    class function CurrentProcessHandleCount: DWORD; static;
  public
    constructor Create(const ALogPath: string); overload;
    constructor Create(const ALogPath, AIncrementalXmlPath: string); overload;
    destructor Destroy; override;

    procedure OnTestingStarts(const threadId: TThreadID; testCount, testActiveCount: Cardinal); override;
    procedure OnStartTestFixture(const threadId: TThreadID; const fixture: ITestFixtureInfo); override;
    procedure OnBeginTest(const threadId: TThreadID; const Test: ITestInfo); override;
    procedure OnEndTest(const threadId: TThreadID; const Test: ITestResult); override;
    procedure OnTestSuccess(const threadId: TThreadID; const Test: ITestResult); override;
    procedure OnTestFailure(const threadId: TThreadID; const Failure: ITestError); override;
    procedure OnTestError(const threadId: TThreadID; const Error: ITestError); override;
    procedure OnTestIgnored(const threadId: TThreadID; const AIgnored: ITestResult); override;
    procedure OnEndTestFixture(const threadId: TThreadID; const results: IFixtureResult); override;
    procedure OnTestingEnds(const RunResults: IRunResults); override;
  end;

implementation

{ TDunitXDiagnosticLogger }

constructor TDunitXDiagnosticLogger.Create(const ALogPath: string);
begin
  Create(ALogPath, TPath.Combine(TPath.GetDirectoryName(ALogPath), 'incremental-results.xml'));
end;

constructor TDunitXDiagnosticLogger.Create(const ALogPath, AIncrementalXmlPath: string);
var
  LStream: TFileStream;
begin
  inherited Create;
  FXmlPath := AIncrementalXmlPath;
  FResults := TList<string>.Create;
  FTotal := 0;
  FFailures := 0;
  FErrors := 0;
  FIgnored := 0;
  FRunComplete := False;
  FHandleSeq := 0;
  FLastHandleCount := 0;
  var LDir := TPath.GetDirectoryName(ALogPath);
  if (LDir <> '') and not TDirectory.Exists(LDir) then
    TDirectory.CreateDirectory(LDir);
  var LXmlDir := TPath.GetDirectoryName(FXmlPath);
  if (LXmlDir <> '') and not TDirectory.Exists(LXmlDir) then
    TDirectory.CreateDirectory(LXmlDir);
  // BUG-282 reference: Use fmShareDenyNone + OwnStream so readers can tail
  // the log while the suite runs, and the stream is freed with the writer.
  TFileStream.Create(ALogPath, fmCreate).Free;
  LStream := TFileStream.Create(ALogPath, fmOpenReadWrite or fmShareDenyNone);
  LStream.Seek(0, soEnd);
  FWriter := TStreamWriter.Create(LStream, TEncoding.UTF8);
  FWriter.OwnStream;
  FWriter.AutoFlush := True;
  FlushXml; // empty skeleton so the path exists before first case
end;

destructor TDunitXDiagnosticLogger.Destroy;
begin
  FlushXml;
  FResults.Free;
  FWriter.Free;
  inherited;
end;

class function TDunitXDiagnosticLogger.XmlEscape(const S: string): string;
begin
  Result := S.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;')
    .Replace('"', '&quot;').Replace('''', '&apos;');
end;

class function TDunitXDiagnosticLogger.CurrentProcessHandleCount: DWORD;
begin
{$IFDEF MSWINDOWS}
  if not GetProcessHandleCount(GetCurrentProcess, Result) then
    Result := 0;
{$ELSE}
  Result := 0;
{$ENDIF}
end;

procedure TDunitXDiagnosticLogger.SampleProcessHandles(const AWhere, AName: string);
var
  LCount: DWORD;
  LDelta: Integer;
begin
  // Why: WO-20261202-012 process-handle attribution — one kernel query per
  // finished case; cost is negligible vs fixture work.
  Inc(FHandleSeq);
  LCount := CurrentProcessHandleCount;
  if FHandleSeq = 1 then
    LDelta := 0
  else
    LDelta := Integer(LCount) - Integer(FLastHandleCount);
  FLastHandleCount := LCount;
  WriteLn(Format('HANDLE seq=%d where=%s count=%d delta=%d name=%s',
    [FHandleSeq, AWhere, LCount, LDelta, AName]));
end;

procedure TDunitXDiagnosticLogger.WriteLn(const ALine: string);
begin
  FWriter.WriteLine(FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now) + '  ' + ALine);
end;

procedure TDunitXDiagnosticLogger.RecordCase(const AFullName, AResult: string;
  const AMessage: string);
var
  LLine: string;
begin
  Inc(FTotal);
  if SameText(AResult, 'Failure') then
    Inc(FFailures)
  else if SameText(AResult, 'Error') then
    Inc(FErrors)
  else if SameText(AResult, 'Ignored') then
    Inc(FIgnored);

  if AMessage <> '' then
    LLine := Format(
      '  <test-case name="%s" result="%s" time="0"><failure message="%s"/></test-case>',
      [XmlEscape(AFullName), XmlEscape(AResult), XmlEscape(AMessage)])
  else
    LLine := Format(
      '  <test-case name="%s" result="%s" time="0"/>',
      [XmlEscape(AFullName), XmlEscape(AResult)]);
  FResults.Add(LLine);
  FlushXml;
end;

procedure TDunitXDiagnosticLogger.FlushXml;
var
  LBuilder: TStringBuilder;
  LLine: string;
begin
  if FXmlPath = '' then
    Exit;
  LBuilder := TStringBuilder.Create;
  try
    LBuilder.AppendLine('<?xml version="1.0" encoding="utf-8"?>');
    LBuilder.AppendLine(Format(
      '<test-results name="DeepBaseTests" total="%d" errors="%d" failures="%d" ignored="%d" incomplete="%d">',
      [FTotal, FErrors, FFailures, FIgnored, Ord(not FRunComplete)]));
    LBuilder.AppendLine('  <!-- incremental: rewritten after every finished test -->');
    for LLine in FResults do
      LBuilder.AppendLine(LLine);
    LBuilder.AppendLine('</test-results>');
    // Atomic-ish replace: write temp then rename
    var LTmp := FXmlPath + '.tmp';
    TFile.WriteAllText(LTmp, LBuilder.ToString, TEncoding.UTF8);
    if TFile.Exists(FXmlPath) then
      TFile.Delete(FXmlPath);
    TFile.Move(LTmp, FXmlPath);
  finally
    LBuilder.Free;
  end;
end;

procedure TDunitXDiagnosticLogger.OnTestingStarts(const threadId: TThreadID;
  testCount, testActiveCount: Cardinal);
begin
  inherited;
  WriteLn(Format('=== TestingStarts  total=%d active=%d ===', [testCount, testActiveCount]));
  SampleProcessHandles('TestingStarts', '(suite)');
end;

procedure TDunitXDiagnosticLogger.OnStartTestFixture(const threadId: TThreadID;
  const fixture: ITestFixtureInfo);
begin
  inherited;
  WriteLn('>> Fixture BEGIN  ' + fixture.Name);
end;

procedure TDunitXDiagnosticLogger.OnBeginTest(const threadId: TThreadID;
  const Test: ITestInfo);
begin
  inherited;
  WriteLn('>> Test BEGIN      ' + Test.FullName);
end;

procedure TDunitXDiagnosticLogger.OnEndTest(const threadId: TThreadID;
  const Test: ITestResult);
begin
  inherited;
  WriteLn('<< Test END        ' + Test.Test.FullName);
  SampleProcessHandles('TestEnd', Test.Test.FullName);
end;

procedure TDunitXDiagnosticLogger.OnTestSuccess(const threadId: TThreadID;
  const Test: ITestResult);
begin
  inherited;
  WriteLn('   Test PASS       ' + Test.Test.FullName);
  RecordCase(Test.Test.FullName, 'Success');
end;

procedure TDunitXDiagnosticLogger.OnTestFailure(const threadId: TThreadID;
  const Failure: ITestError);
begin
  inherited;
  WriteLn('   Test FAIL       ' + Failure.Test.FullName + ' -- ' + Failure.Message);
  RecordCase(Failure.Test.FullName, 'Failure', Failure.Message);
end;

procedure TDunitXDiagnosticLogger.OnTestError(const threadId: TThreadID;
  const Error: ITestError);
begin
  inherited;
  WriteLn('   Test ERROR      ' + Error.Test.FullName + ' -- ' + Error.Message);
  RecordCase(Error.Test.FullName, 'Error', Error.Message);
end;

procedure TDunitXDiagnosticLogger.OnTestIgnored(const threadId: TThreadID;
  const AIgnored: ITestResult);
begin
  inherited;
  WriteLn('   Test IGNORED    ' + AIgnored.Test.FullName);
  RecordCase(AIgnored.Test.FullName, 'Ignored');
end;

procedure TDunitXDiagnosticLogger.OnEndTestFixture(const threadId: TThreadID;
  const results: IFixtureResult);
begin
  inherited;
  WriteLn('<< Fixture END     ' + results.Fixture.Name);
end;

procedure TDunitXDiagnosticLogger.OnTestingEnds(const RunResults: IRunResults);
begin
  inherited;
  WriteLn(Format('=== TestingEnds  allPassed=%s ===', [BoolToStr(RunResults.AllPassed, True)]));
  SampleProcessHandles('TestingEnds', '(suite)');
  FRunComplete := True;
  FlushXml; // incomplete=0; Destroy must not flip it back
end;

end.
