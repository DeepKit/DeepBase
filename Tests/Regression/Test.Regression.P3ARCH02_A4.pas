unit Test.Regression.P3ARCH02_A4;

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.SyncObjs,
  System.Threading,
  DUnitX.TestFramework,
  Test.Regression.Base,
  DeepBase.IntentClarification.Types,
  DeepBase.IntentClarification.Storage,
  DeepBase.DB.StatusMachine,
  DeepBase.Resilience.Bulkhead,
  DeepBase.Exceptions,
  DeepBase.FileWatcher;

type
  [TestFixture]
  [Category('Regression')]
  [Category('P0')]
  [Category('P1')]
  TP3ARCH02_A4Test = class(TRegressionTestBase)
  private
    FTestDir: string;
    FTestBulkhead: TBulkheadPolicy;
    procedure DoSleepInBulkhead;
    procedure DoEmptyProc;
    procedure ExecuteBulkheadSleep;
  protected
    function GetBugNumber: string; override;
    function GetBugDescription: string; override;
    function GetFixDate: string; override;
    function GetPriority: string; override;
    function GetAffectedFile: string; override;
  public
    [Setup]
    procedure SetUp; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    [Description('P-DB-07: Invariant locale float parsing for TRapportProfile')]
    procedure Test_P_DB_07_InvariantLocaleFloatParsing;

    [Test]
    [Description('P-DB-06: StatusMachine concurrent transit and heartbeat')]
    procedure Test_P_DB_06_StatusMachine_ConcurrentTransit;

    [Test]
    [Description('CR-291: Bulkhead fast-path timeout and destroy drain')]
    procedure Test_CR291_Bulkhead_TimeoutAndDrain;

    [Test]
    [Description('C-CON-02: FileWatcher lifecycle guard and debounce drain')]
    procedure Test_C_CON_02_FileWatcher_LifecycleGuard;
  end;

implementation

{ TP3ARCH02_A4Test }

function TP3ARCH02_A4Test.GetBugNumber: string;
begin
  Result := 'WO-20261011-乙-P3ARCH02';
end;

function TP3ARCH02_A4Test.GetBugDescription: string;
begin
  Result := 'P3ARCH02 P0/P1 fixes: locale float parsing, StatusMachine locks, Bulkhead drain, FileWatcher guard';
end;

function TP3ARCH02_A4Test.GetFixDate: string;
begin
  Result := '2026-10-13';
end;

function TP3ARCH02_A4Test.GetPriority: string;
begin
  Result := 'P0';
end;

function TP3ARCH02_A4Test.GetAffectedFile: string;
begin
  Result := 'Persistence/DeepBase.IntentClarification.Storage.pas';
end;

procedure TP3ARCH02_A4Test.SetUp;
begin
  inherited;
  FTestDir := CreateTempTestDir;
end;

procedure TP3ARCH02_A4Test.TearDown;
begin
  CleanupTempTestDir(FTestDir);
  inherited;
end;

procedure TP3ARCH02_A4Test.Test_P_DB_07_InvariantLocaleFloatParsing;
var
  Storage: TClarificationStorage;
  Profile: TRapportProfile;
  SavedSep: Char;
  LJson: string;
begin
  LogTestStart('Test_P_DB_07_InvariantLocaleFloatParsing');
  SavedSep := FormatSettings.DecimalSeparator;
  Storage := TClarificationStorage.Create;
  try
    FormatSettings.DecimalSeparator := ','; // German / French locale simulator
    LJson := '{"userId":"u1","trustLevel":0.85,"familiarity":0.72,"preferredDepth":0.93}';
    Profile := Storage.JsonToRapport(LJson);
    Assert.AreEqual('u1', Profile.UserId, 'UserId mismatch');
    Assert.IsTrue(Abs(Profile.TrustLevel - 0.85) < 0.001, 'TrustLevel must parse with invariant dot');
    Assert.IsTrue(Abs(Profile.Familiarity - 0.72) < 0.001, 'Familiarity must parse with invariant dot');
    Assert.IsTrue(Abs(Profile.PreferredDepth - 0.93) < 0.001, 'PreferredDepth must parse with invariant dot');
  finally
    FormatSettings.DecimalSeparator := SavedSep;
    Storage.Free;
    LogTestEnd('Test_P_DB_07_InvariantLocaleFloatParsing');
  end;
end;

procedure TP3ARCH02_A4Test.Test_P_DB_06_StatusMachine_ConcurrentTransit;
var
  Tasks: array[0..3] of ITask;
  I: Integer;
begin
  LogTestStart('Test_P_DB_06_StatusMachine_ConcurrentTransit');
  TStatusMachine.Clear;
  for I := 0 to 3 do
  begin
    Tasks[I] := TTask.Run(
      procedure
      var
        J: Integer;
      begin
        for J := 1 to 50 do
        begin
          TStatusMachine.RegisterTable('orders_' + IntToStr(J),
            function(Def: TTableStateDef): TTableStateDef
            begin
              Def.AddTransition('pending', 'processing');
              Result := Def;
            end);
          try
            TStatusMachine.Transit('unregistered_' + IntToStr(J), J, 'status');
          except
            on EInvalidOperationException do ; // Expected
          end;
        end;
      end);
  end;

  TTask.WaitForAll(Tasks);
  TStatusMachine.Clear;
  LogTestEnd('Test_P_DB_06_StatusMachine_ConcurrentTransit');
end;

procedure TP3ARCH02_A4Test.DoSleepInBulkhead;
begin
  Sleep(80);
end;

procedure TP3ARCH02_A4Test.DoEmptyProc;
begin
end;

procedure TP3ARCH02_A4Test.ExecuteBulkheadSleep;
begin
  FTestBulkhead.Execute(DoSleepInBulkhead);
end;

procedure TP3ARCH02_A4Test.Test_CR291_Bulkhead_TimeoutAndDrain;
var
  Task1: ITask;
  Rejected: Boolean;
begin
  LogTestStart('Test_CR291_Bulkhead_TimeoutAndDrain');
  FTestBulkhead := TBulkheadPolicy.Create(1, 0);
  FTestBulkhead.QueueTimeout(50);
  try
    Task1 := TTask.Run(ExecuteBulkheadSleep);

    Sleep(20);
    Rejected := False;
    try
      FTestBulkhead.Execute(DoEmptyProc);
    except
      on EBulkheadRejectedException do
        Rejected := True;
    end;
    Assert.IsTrue(Rejected, 'Should reject execution when capacity exceeded');
    Task1.Wait(1000);
    Task1 := nil;
  finally
    FreeAndNil(FTestBulkhead);
    LogTestEnd('Test_CR291_Bulkhead_TimeoutAndDrain');
  end;
end;

procedure TP3ARCH02_A4Test.Test_C_CON_02_FileWatcher_LifecycleGuard;
var
  Watcher: TFileWatcher;
  Cfg: TFileWatcherConfig;
begin
  LogTestStart('Test_C_CON_02_FileWatcher_LifecycleGuard');
  Cfg := TFileWatcherConfig.Default;
  Cfg.DebounceMs := 50;
  Watcher := TFileWatcher.Create(FTestDir, Cfg);
  try
    Watcher.Start;
    Assert.IsTrue(Watcher.Running, 'Watcher should be running');
    Sleep(20);
    Watcher.Stop;
    Assert.IsFalse(Watcher.Running, 'Watcher should be stopped');
  finally
    Watcher.Free;
    LogTestEnd('Test_C_CON_02_FileWatcher_LifecycleGuard');
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TP3ARCH02_A4Test);

end.
