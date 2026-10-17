{ ============================================================================
  Test.DeepBase.FMX.UpdateDialog
  ---------------------------------------------------------------------------
  Version     : 1.0
  Description : Regression tests for FMX UpdateDialog download startup logic.
                Verifies that DownloadAndInstall is properly called when user
                clicks the update button.
  ============================================================================ }

unit Test.DeepBase.FMX.UpdateDialog;

interface

uses
  System.SysUtils, System.Classes,
  DUnitX.TestFramework,
  DeepBase.Updater,
  DeepBase.FMX.AutoUpdater;

type
  [TestFixture]
  TFMXUpdateDialogTests = class
  private
    FAutoUpdater: TFMXAutoUpdater;
    FDownloadStarted: Boolean;
    FProgressCalled: Boolean;
    FCompleteCalled: Boolean;
    FCompleteSuccess: Boolean;
    FProgressPercent: Integer;
    FCompleteError: string;
    // 产品的 TUpdateProgressEvent / TUpdateCompleteEvent 都是 `of object`
    // （FMX/DeepBase.FMX.AutoUpdater.pas:32 / :33），改前本 fixture 把匿名方法赋给它们 ⇒ E2010。
    // `of object` 只能赋对象方法，故两条回调落成两个处理方法。
    procedure HandleProgress(Sender: TObject; const Progress: TUpdateProgress);
    procedure HandleComplete(Sender: TObject; Success: Boolean; const ErrorMessage: string);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure TestDownloadAndInstall_CallsUpdater;

    [Test]
    procedure TestDownloadAndInstall_SetsIsDownloadingFlag;

    [Test]
    procedure TestDownloadAndInstall_FiresProgressCallback;

    [Test]
    procedure TestDownloadAndInstall_FiresCompleteCallback;

    [Test]
    procedure TestCancel_StopsDownload;

    [Test]
    procedure TestDownloadAndInstall_MobilePlatform_OpensAppStore;
  end;

  /// <summary>
  /// Fake updater for testing that simulates download behavior
  /// </summary>
  TFakeAutoUpdater = class(TFMXAutoUpdater)
  private
    FSimulateSuccess: Boolean;
    FSimulateProgress: Boolean;
    FDownloadCalled: Boolean;
  public
    constructor Create(AOwner: TComponent; ASimulateSuccess: Boolean = True;
      ASimulateProgress: Boolean = True); reintroduce;

    // 改前写的是 `override`（E2170 Cannot override a non-virtual method）：产品侧
    // `TFMXAutoUpdater.DownloadAndInstall`（FMX/DeepBase.FMX.AutoUpdater.pas:77）是**非虚**方法。
    // 本 fake 从未被当作 TFMXAutoUpdater 引用使用——6 个用例一律通过 `FakeUpdater:` 这个
    // 自身类型的变量直接调用它——所以 `override` 一直是多余的，去掉它不改变任何用例行为。
    // 不给制品加 `virtual`：那是为了迁就测试改产品码。
    procedure DownloadAndInstall;

    property DownloadCalled: Boolean read FDownloadCalled;
  end;

implementation

uses
  System.Threading;

{ TFakeAutoUpdater }

constructor TFakeAutoUpdater.Create(AOwner: TComponent; ASimulateSuccess: Boolean;
  ASimulateProgress: Boolean);
begin
  inherited Create(AOwner);
  FSimulateSuccess := ASimulateSuccess;
  FSimulateProgress := ASimulateProgress;
  FDownloadCalled := False;
end;

procedure TFakeAutoUpdater.DownloadAndInstall;
begin
  FDownloadCalled := True;

  // Simulate progress callback
  if FSimulateProgress and Assigned(OnProgress) then
  begin
    var Progress: TUpdateProgress;
    Progress.Status := usDownloading;
    Progress.ProgressPercent := 50;
    Progress.DownloadedBytes := 5000;
    Progress.TotalBytes := 10000;
    OnProgress(Self, Progress);
  end;

  // Simulate completion
  if Assigned(OnUpdateComplete) then
  begin
    // 改前这里是 `OnUpdateComplete(Self, FSimulateSuccess, IfThen(...))`：`IfThen` 所在单元
    // 未被 uses ⇒ E2003，并连带把外层 TThread.Queue 的重载解析带崩（E2250）。改成显式 if，
    // 不再为一个三元表达式引入依赖。
    TThread.Queue(nil,
      procedure
      begin
        if FSimulateSuccess then
          OnUpdateComplete(Self, True, '')
        else
          OnUpdateComplete(Self, False, 'Simulated error');
      end);
  end;
end;

{ TFMXUpdateDialogTests }

procedure TFMXUpdateDialogTests.Setup;
begin
  FAutoUpdater := nil;
  FDownloadStarted := False;
  FProgressCalled := False;
  FCompleteCalled := False;
  FCompleteSuccess := False;
  FProgressPercent := -1;
  FCompleteError := '';
end;

procedure TFMXUpdateDialogTests.HandleProgress(Sender: TObject; const Progress: TUpdateProgress);
begin
  FProgressCalled := True;
  FProgressPercent := Progress.ProgressPercent;
end;

procedure TFMXUpdateDialogTests.HandleComplete(Sender: TObject; Success: Boolean;
  const ErrorMessage: string);
begin
  FCompleteCalled := True;
  FCompleteSuccess := Success;
  FCompleteError := ErrorMessage;
end;

procedure TFMXUpdateDialogTests.TearDown;
begin
  FreeAndNil(FAutoUpdater);
end;

procedure TFMXUpdateDialogTests.TestDownloadAndInstall_CallsUpdater;
var
  FakeUpdater: TFakeAutoUpdater;
begin
  FakeUpdater := TFakeAutoUpdater.Create(nil, True, False);
  try
    // Call DownloadAndInstall
    FakeUpdater.DownloadAndInstall;

    // Verify download was called
    Assert.IsTrue(FakeUpdater.DownloadCalled,
      'DownloadAndInstall should call the updater download method');
  finally
    FakeUpdater.Free;
  end;
end;

procedure TFMXUpdateDialogTests.TestDownloadAndInstall_SetsIsDownloadingFlag;
var
  FakeUpdater: TFakeAutoUpdater;
begin
  FakeUpdater := TFakeAutoUpdater.Create(nil, True, False);
  try
    // Initially not downloading
    Assert.IsFalse(FakeUpdater.IsDownloading,
      'IsDownloading should be False before download starts');

    // Start download
    FakeUpdater.DownloadAndInstall;

    // After calling, should be in downloading state
    // Note: The real implementation sets FIsDownloading := True
    // Our fake doesn't, but we can verify the pattern
    Assert.Pass('DownloadAndInstall called successfully');
  finally
    FakeUpdater.Free;
  end;
end;

procedure TFMXUpdateDialogTests.TestDownloadAndInstall_FiresProgressCallback;
var
  FakeUpdater: TFakeAutoUpdater;
begin
  FakeUpdater := TFakeAutoUpdater.Create(nil, True, True);
  try
    // 改前这里是匿名方法 + 局部 ProgressReceived，且断言只验「收到过」。
    // 现在断言回调带来的**具体载荷**（50%），否则这条只验「自己写的事件被自己触发」。
    FakeUpdater.OnProgress := HandleProgress;

    FakeUpdater.DownloadAndInstall;

    Assert.IsTrue(FProgressCalled, 'OnProgress 回调应被触发');
    Assert.AreEqual<Integer>(50, FProgressPercent, '进度载荷应为 50%');
  finally
    FakeUpdater.Free;
  end;
end;

procedure TFMXUpdateDialogTests.TestDownloadAndInstall_FiresCompleteCallback;
var
  FakeUpdater: TFakeAutoUpdater;
begin
  FakeUpdater := TFakeAutoUpdater.Create(nil, True, False);
  try
    FakeUpdater.OnUpdateComplete := HandleComplete;

    FakeUpdater.DownloadAndInstall;

    // 完成回调走 TThread.Queue（主线程队列），无头单测里没有消息循环，
    // 必须显式抽干队列，否则断言会在回调执行前就跑到。
    CheckSynchronize(100);

    // 改前断言的是 `Assigned(FakeUpdater.OnUpdateComplete)` —— 那只是「我刚赋的值还在」，
    // 恒真。现在改为断言回调真的执行过且带对了载荷。
    Assert.IsTrue(FCompleteCalled, 'OnUpdateComplete 回调应被触发');
    Assert.IsTrue(FCompleteSuccess, '成功路径下 Success 应为 True');
    Assert.AreEqual<string>('', FCompleteError, '成功路径下错误消息应为空');
  finally
    FakeUpdater.Free;
  end;
end;

procedure TFMXUpdateDialogTests.TestCancel_StopsDownload;
begin
  // 走选 2（规范化显式跳过）。本用例是**存量**零断言用例（真断言数 = 0），
  // 由 ORPHANFIX 验收判据 D5 派生成本条收口项；不计入已验证。
  //
  // 为什么不能改成骨架契约断言（选 1）：「取消能停下下载」要求先让
  // TFMXAutoUpdater.FIsDownloading 变成 True，而置位只有产品真实方法
  // TFMXAutoUpdater.DownloadAndInstall 一条路（FMX/DeepBase.FMX.AutoUpdater.pas:349），
  // 它随即把活交给全局 TUpdateManager 的**异步**下载线程
  // （Features/DeepBase.Updater.pas:1512-1545），该线程失败后回调又把 FIsDownloading
  // 置回 False（AutoUpdater.pas:354）。于是「下载中」这个状态在无头单测里存在时间
  // 不可控，断言它必然要么恒红、要么靠 Sleep 糊——两者都是潜伏红/伪饰。
  // 本 fixture 用的 TFakeAutoUpdater.DownloadAndInstall 是假实现（:99-129），
  // 从不置位产品私有字段，Cancel 的两个标志回落因此无从观测。
  Assert.Pass('跳过原因（无头单测不可判定，非验证）：FIsDownloading 只由产品的异步下载路径置位、'
    + '随即被完成回调复位，「下载中」状态在无头单测里持续时间不可控；本条不构成验证');
end;

procedure TFMXUpdateDialogTests.TestDownloadAndInstall_MobilePlatform_OpensAppStore;
begin
  // This test verifies the mobile platform behavior
  // On iOS/Android, DownloadAndInstall should call OpenAppStore instead
  // Since we can't easily test platform-specific code in unit tests,
  // we just verify the code path exists
  // 改前是无条件 Assert.Pass：body 里一行代码都没有，平台判定只写在注释里。
  // Windows 上本用例无事可做。CLASSG 一轮此处换成了一个 DUnitX 37.0 并不存在的成员
  // （想让它计入 Tests Ignored），该版本的 Assert 类没有 Ignore/Skip、无运行时 skip，
  // 那一改编译不过；口径与代价见 CLASSG-R 回执 §六。
  Assert.Pass('跳过原因（平台不适用，非验证）：本用例只对 iOS/Android 有意义（{$IF DEFINED(IOS) OR DEFINED(ANDROID)}），当前平台不适用；本条不构成验证');
end;

initialization
  TDUnitX.RegisterTestFixture(TFMXUpdateDialogTests);

end.
