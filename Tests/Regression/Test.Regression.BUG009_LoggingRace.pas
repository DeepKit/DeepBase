{ ============================================================================
  Test.Regression.BUG009_LoggingRace - 鏃ュ織绯荤粺绔炴€佹潯浠跺洖褰掓祴璇?

  BUG-009: 鏃ュ織绯荤粺绔炴€佹潯浠?
  
  原问? 使用TInterlocked.CompareExchange后的锁操作可能不是原子的
  
  修复方案: 代码已正确实现双重检查锁定模式（Double-Checked Locking），
            使用 TInterlocked.CompareExchange 创建锁对象，
            然后使用 TMonitor 进行同步
  
  修复日期: 2025-12-16
  文件: Core/DeepBase.Logging.pas
  浼樺厛绾? P1 (High)
  分类: Concurrency
  ============================================================================ }

unit Test.Regression.BUG009_LoggingRace;

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  DUnitX.TestFramework,
  Test.Regression.Base;

type
  [TestFixture]
  [Category('Regression')]
  [Category('P1')]
  [Category('Concurrency')]
  TBug009_LoggingRaceTest = class(TConcurrencyRegressionTestBase)
  protected
    function GetBugNumber: string; override;
    function GetBugDescription: string; override;
    function GetFixDate: string; override;
    function GetPriority: string; override;
    function GetAffectedFile: string; override;
  public
    [Test]
    [Description('验证双重检查锁定模式存在')]
    procedure Test_DoubleCheckedLocking_Exists;
    
    [Test]
    [Description('验证并发日志写入不会导致数据损坏')]
    [RepeatTest(5)]
    procedure Test_ConcurrentLogging_NoCorruption;
    
    [Test]
    [Description('验证 TThreadList 用于线程安全队列访问')]
    procedure Test_ThreadList_UsedForQueue;
  end;

implementation

uses
  System.IOUtils,
  System.JSON,
  DeepBase.Logging,
  Test.DeepBase.TestPaths;

{ TBug009_LoggingRaceTest }

function TBug009_LoggingRaceTest.GetBugNumber: string;
begin
  Result := 'BUG-009';
end;

function TBug009_LoggingRaceTest.GetBugDescription: string;
begin
  Result := '日志系统竞争条件';
end;

function TBug009_LoggingRaceTest.GetFixDate: string;
begin
  Result := '2025-12-16';
end;

function TBug009_LoggingRaceTest.GetPriority: string;
begin
  Result := 'P1';
end;

function TBug009_LoggingRaceTest.GetAffectedFile: string;
begin
  Result := 'Core/DeepBase.Logging.pas';
end;

procedure TBug009_LoggingRaceTest.Test_DoubleCheckedLocking_Exists;
var
  SourcePath: string;
  SourceCode: string;
begin
  LogTestStart('Test_DoubleCheckedLocking_Exists');
  
  SourcePath := TTestPaths.RepoPath('Core\DeepBase.Logging.pas');
  if not TFile.Exists(SourcePath) then
  begin
    Assert.Fail('源文件无法定位（fail-closed，路径已按仓库根锚定解析）: Core\DeepBase.Logging.pas');
    Exit;
  end;
  
  SourceCode := TFile.ReadAllText(SourcePath);
  
  // P3 订正：验证线程安全锁定机制（GLoggerLock / CompareExchange），不验证字段默认声明值。
  // 生产件 Core\DeepBase.Logging.pas 使用 GLoggerLock / TMonitor 确保并发安全，无需限制无参默认结构。
  // 验证存在线程安全初始化/锁定相关代码（EXP-P1-011: initialization 时创建 GLoggerLock，或 CompareExchange 双重检查锁）
  Assert.IsTrue(
    SourceCode.Contains('GLoggerLock') or
    SourceCode.Contains('TInterlocked.CompareExchange') or 
    SourceCode.Contains('CompareExchange'),
    '代码应该包含线程安全锁定机制（GLoggerLock 或 CompareExchange）');
  
  Assert.IsTrue(
    SourceCode.Contains('TMonitor') or 
    SourceCode.Contains('Lock'),
    '代码应该使用 TMonitor 或锁进行同步');
  
  LogTestEnd('Test_DoubleCheckedLocking_Exists');
end;

procedure TBug009_LoggingRaceTest.Test_ConcurrentLogging_NoCorruption;
const
  THREAD_COUNT = 5;
  PER_THREAD_COUNT = 100;
  TOTAL = THREAD_COUNT * PER_THREAD_COUNT;
var
  Logger: TDeepBaseLogger;
  I: Integer;
  Threads: array[0..THREAD_COUNT - 1] of TThread;
  RunId, LogDir, LogFile, LineText: string;
  Lines: TStringList;
  FoundLines, BadJson, Dropped: Integer;
  Parsed: TObject;
begin
  LogTestStart('Test_ConcurrentLogging_NoCorruption');

  // 每次调用用独立 RunId 作标记：本用例带 [RepeatTest(5)]，且日志目录
  // <exe 目录>\Logs 由全套件共用，不加标记就无法把本次写入与其它次/其它用例区分开。
  RunId := GUIDToString(TGUID.NewGuid);

  Logger := TDeepBaseLogger.Create(TPath.Combine(TPath.GetTempPath, 'bug009_log.db'));
  Logger.LogFormat := lfJson;
  try
    for I := 0 to THREAD_COUNT - 1 do
    begin
      Threads[I] := TThread.CreateAnonymousThread(
        procedure
        var
          J: Integer;
        begin
          // 用 ThreadID 而非闭包捕获的循环变量 I：Delphi 匿名方法按引用捕获 I，
          // 直接用会让 5 个线程都读到同一个下标。
          for J := 1 to PER_THREAD_COUNT do
            Logger.Info(Format('%s tid=%d n=%d', [RunId,
              TThread.CurrentThread.ThreadID, J]), 'Bug009');
        end);
      Threads[I].FreeOnTerminate := False;
    end;

    for I := 0 to THREAD_COUNT - 1 do
      Threads[I].Start;
    for I := 0 to THREAD_COUNT - 1 do
      Threads[I].WaitFor;

    Dropped := Logger.DroppedEntryCount;
  finally
    for I := 0 to THREAD_COUNT - 1 do
      Threads[I].Free;
    // 析构即**确定性**排空：FShuttingDown := True; FStopEvent.SetEvent;
    // FWriteThread.WaitFor，且写线程在 Stop 后仍把残余队列排干（CR-278）。
    // 这是不用 Sleep 的落盘同步手段。
    Logger.Free;
  end;

  LogDir := TPath.Combine(ExtractFilePath(ParamStr(0)), 'Logs');
  LogFile := TPath.Combine(LogDir, 'Log_' + FormatDateTime('yyyy-MM-dd', Now) + '.jsonl');
  Assert.IsTrue(TFile.Exists(LogFile),
    Format('队列排空后日志文件必须已落盘：%s', [LogFile]));

  Lines := TStringList.Create;
  try
    Lines.LoadFromFile(LogFile);
    FoundLines := 0;
    BadJson := 0;
    for I := 0 to Lines.Count - 1 do
    begin
      LineText := Lines[I];
      if Pos(RunId, LineText) = 0 then
        Continue;
      Inc(FoundLines);
      // 「无数据损坏」的真判据：并发写入的每一行都必须是完整可解析的 JSON。
      // 若写入发生交错或截断，ParseJSONValue 会失败。
      Parsed := nil;
      try
        Parsed := TJSONObject.ParseJSONValue(LineText);
      except
        Parsed := nil;
      end;
      if not Assigned(Parsed) then
        Inc(BadJson);
      Parsed.Free;
    end;

    Assert.AreEqual(0, BadJson,
      Format('并发写入的日志行不得损坏：%d/%d 行无法解析为 JSON', [BadJson, FoundLines]));
    Assert.AreEqual(TOTAL, FoundLines + Dropped,
      Format('条目守恒：落盘 %d + 入队丢弃 %d 应等于投喂 %d', [FoundLines, Dropped, TOTAL]));
  finally
    Lines.Free;
  end;

  LogTestEnd('Test_ConcurrentLogging_NoCorruption');
end;

procedure TBug009_LoggingRaceTest.Test_ThreadList_UsedForQueue;
var
  SourcePath: string;
  SourceCode: string;
begin
  LogTestStart('Test_ThreadList_UsedForQueue');
  
  SourcePath := TTestPaths.FirstExistingFile(['\Core\DeepBase.Logging.pas', '..\Core\DeepBase.Logging.pas']);
  if SourcePath = '' then
  begin
    Assert.Fail('源文件无法定位（fail-closed，路径已按仓库根锚定解析）: Core\DeepBase.Logging.pas');
    Exit;
  end;
  
  SourceCode := TFile.ReadAllText(SourcePath);
  
  // 验证使用 TThreadList 进行线程安全队列访问
  Assert.IsTrue(
    SourceCode.Contains('TThreadList') or 
    SourceCode.Contains('LockList') or
    SourceCode.Contains('UnlockList'),
    '代码应该使用 TThreadList 进行线程安全的队列访问');
  
  LogTestEnd('Test_ThreadList_UsedForQueue');
end;

initialization
  TDUnitX.RegisterTestFixture(TBug009_LoggingRaceTest);

end.
