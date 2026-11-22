program Test.WO20261122.ConfigPerf;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.IOUtils,
  FireDAC.Comp.Client,
  FireDAC.Stan.Def,
  FireDAC.Stan.Async,
  FireDAC.DApt,
  FireDAC.Phys.SQLite,
  FireDAC.Phys.SQLiteDef,
  DUnitX.Loggers.Console,
  DUnitX.TestFramework,
  DeepBase.Storage.Interfaces,
  DeepBase.Persistence.Manager.FireDAC,
  DeepBase.Persistence.Config.FireDAC,
  DeepBase.Manager,
  Test.DeepBase.Performance in 'Test.DeepBase.Performance.pas',
  Test.DeepBase.Governance.Validation.SkeletonRules in 'Test.DeepBase.Governance.Validation.SkeletonRules.pas',
  Test.DeepBase.Governance.P1Validation in 'Test.DeepBase.Governance.P1Validation.pas';

type
  [TestFixture]
  TConfigStorageLifecycleTests = class
  public
    [Test] procedure FreeConnectionBeforeStorage_NoAVNoLeak;
    [Test] procedure DisconnectAndReconnect_AutoRecoversPreparedQuery;
    [Test] procedure WriteValue_PreservesSiblingColumns_CR008;
  end;

procedure TConfigStorageLifecycleTests.FreeConnectionBeforeStorage_NoAVNoLeak;
var
  Conn: TFDConnection;
  Storage: IConfigStorage;
begin
  Conn := TFDConnection.Create(nil);
  Conn.DriverName := 'SQLite';
  Conn.Params.Database := ':memory:';
  Conn.Connected := True;
  Conn.ExecSQL(
    'CREATE TABLE Settings (' +
    'Key TEXT PRIMARY KEY, Value TEXT, Category TEXT, ValueType TEXT, Description TEXT, ' +
    'DefaultValue TEXT, IsEncrypted INTEGER DEFAULT 0, UpdatedAt TEXT)');
  Storage := CreateConfigStorage(Conn);
  Storage.WriteValue('k1', 'v1', 'General', 'string', 'd1');
  Assert.AreEqual('v1', Storage.ReadValue('k1'));
  // Free connection BEFORE storage interface goes out of scope (counterfactual crash test!)
  Conn.Free;
  // Subsequent operations must safely no-op without AV
  Storage.WriteValue('k2', 'v2', 'General', 'string', 'd2');
  Assert.AreEqual('def', Storage.ReadValue('k2', 'def'));
  Storage := nil;
end;

procedure TConfigStorageLifecycleTests.DisconnectAndReconnect_AutoRecoversPreparedQuery;
var
  DBPath: string;
  Conn: TFDConnection;
  Storage: IConfigStorage;
begin
  DBPath := TPath.Combine(TPath.GetTempPath, 'db_cfg_reconn_' + TGUID.NewGuid.ToString + '.db');
  Conn := TFDConnection.Create(nil);
  try
    Conn.DriverName := 'SQLite';
    Conn.Params.Database := DBPath;
    Conn.Connected := True;
    Conn.ExecSQL(
      'CREATE TABLE Settings (' +
      'Key TEXT PRIMARY KEY, Value TEXT, Category TEXT, ValueType TEXT, Description TEXT, ' +
      'DefaultValue TEXT, UpdatedAt TEXT)');
    Storage := CreateConfigStorage(Conn);
    Storage.WriteValue('k1', 'v1', 'General', 'string', 'd1');
    Conn.Connected := False;
    Conn.Connected := True;
    Storage.WriteValue('k1', 'v2', 'General', 'string', 'd2');
    Assert.AreEqual('v2', Storage.ReadValue('k1'));
    Storage := nil;
  finally
    Conn.Free;
    if TFile.Exists(DBPath) then TFile.Delete(DBPath);
  end;
end;

procedure TConfigStorageLifecycleTests.WriteValue_PreservesSiblingColumns_CR008;
var
  Conn: TFDConnection;
  Storage: IConfigStorage;
  Q: TFDQuery;
begin
  Conn := TFDConnection.Create(nil);
  try
    Conn.DriverName := 'SQLite';
    Conn.Params.Database := ':memory:';
    Conn.Connected := True;
    Conn.ExecSQL(
      'CREATE TABLE Settings (' +
      'Key TEXT PRIMARY KEY, Value TEXT, Category TEXT, ValueType TEXT, Description TEXT, ' +
      'DefaultValue TEXT, IsEncrypted INTEGER DEFAULT 0, UpdatedAt TEXT)');
    Conn.ExecSQL(
      'INSERT INTO Settings (Key, Value, Category, ValueType, Description, DefaultValue, IsEncrypted) ' +
      'VALUES (''k_cr008'', ''old'', ''General'', ''string'', ''d'', ''keep_default'', 1)');
    Storage := CreateConfigStorage(Conn);
    Storage.WriteValue('k_cr008', 'new_val', 'General', 'string', 'd2');
    Q := TFDQuery.Create(nil);
    try
      Q.Connection := Conn;
      Q.SQL.Text := 'SELECT Value, DefaultValue, IsEncrypted FROM Settings WHERE Key = ''k_cr008''';
      Q.Open;
      Assert.AreEqual('new_val', Q.FieldByName('Value').AsString);
      Assert.AreEqual('keep_default', Q.FieldByName('DefaultValue').AsString);
      Assert.AreEqual(1, Q.FieldByName('IsEncrypted').AsInteger);
    finally
      Q.Free;
    end;
    Storage := nil;
  finally
    Conn.Free;
  end;
end;

var
  LRunner: ITestRunner;
  LResults: IRunResults;
begin
  ReportMemoryLeaksOnShutdown := True;
  TDUnitX.RegisterTestFixture(TConfigStorageLifecycleTests);
  TDUnitX.RegisterTestFixture(TSkeletonRuleTests);
  try
    TDUnitX.CheckCommandLine;
    LRunner := TDUnitX.CreateRunner;
    LRunner.UseRTTI := True;
    LRunner.FailsOnNoAsserts := True;
    LRunner.AddLogger(TDUnitXConsoleLogger.Create(True));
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
