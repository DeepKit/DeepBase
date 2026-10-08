{ ============================================================================
  Test.DeepBase.Browser.CDPSession - Full Implementation
  ---------------------------------------------------------------------------
  Version     : 0.1 (Unstable API)
  Description : Complete unit test implementation for Chrome DevTools Protocol session.
  
  Test Coverage:
    - WebSocket connection establishment/failure
    - Page navigation command execution
    - Script evaluation capability
    - Screenshot capture functionality
    - Timeout handling for load states
  ========================================================================== }

unit Test.DeepBase.Browser.CDPSession.Impl;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  Winapi.Windows,
  DUnitX.TestFramework,
  DeepBase.Browser.CDP.Adapter;

type
[TestFixture]
  TTestCDPSessionImpl = class(TObject)
  private
    FSession: ICDPSession;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    // ── 骨架期契约用例（ORPHANFIX 判据 G9-1 / G9-2）────────────────────────────
    // 这 10 条**全部是骨架期契约、非功能验证**：它们逐条钉住 TCDPWebSocketSession 的
    // 一个恒定量（恒 False / 恒 True / 恒 nil / 恒空串 / 恒空流），而不是声称验功能。
    //
    // 为什么不再有「本机无 Chrome ⇒ Assert.Pass」的环境守卫：
    //   改前每条用例开头都是 `if not ConnectToBrowser('http://localhost:9222') then
    //   Assert.Pass + Exit`，而 ConnectToBrowser 在 USE_SYSTEM_WEBSOCKETS 未定义时
    //   **恒返回 False**（Features/DeepBase.Browser.CDP.Adapter.pas:220-223 的 {$ELSE} 支）
    //   ⇒ 守卫恒命中 ⇒ 10/10 用例一次断言都没执行，纯粹是往套件里加必然全绿的条目。
    //   而契约本身**不需要浏览器**：IsConnected 恒 False、WaitForLoadState 恒 True、
    //   ExecuteScript 恒 Null、CaptureScreenshot 恒空流……这些都与连不连得上无关，
    //   所以守卫已全部删除，让契约断言真正跑起来。
    //
    // 一旦 CDP 适配器落地实现（SendCommand 不再是桩），下面每条都会**先红** ——
    // 那正是「该把本用例改写成功能验证」的信号，而不是误报。
    [Test]
    procedure TestContract_ConnectToBrowser_AlwaysFalse_SkeletonNotFunctional;
    [Test]
    procedure TestContract_ConnectToInvalidPort_AlwaysFalse_SkeletonNotFunctional;
    [Test]
    procedure TestContract_IsConnected_AlwaysFalse_SkeletonNotFunctional;
    [Test]
    procedure TestContract_Disconnect_KeepsDisconnected_SkeletonNotFunctional;
    [Test]
    procedure TestContract_NavigateTo_AlwaysFalse_SkeletonNotFunctional;
    [Test]
    procedure TestContract_GetURL_AlwaysEmpty_SkeletonNotFunctional;
    [Test]
    procedure TestContract_ExecuteScript_AlwaysNull_SkeletonNotFunctional;
    [Test]
    procedure TestContract_CaptureScreenshot_AlwaysEmptyStream_SkeletonNotFunctional;
    [Test]
    procedure TestContract_GetElementBoxModel_AlwaysZeroRect_SkeletonNotFunctional;
    [Test]
    procedure TestContract_WaitForLoadState_AlwaysTrue_SkeletonNotFunctional;
  end;

implementation

procedure TTestCDPSessionImpl.Setup;
begin
  FSession := CurrentBrowserAdapter;
end;

procedure TTestCDPSessionImpl.Teardown;
begin
  if FSession.IsConnected then
    FSession.Disconnect;
end;

procedure TTestCDPSessionImpl.TestContract_ConnectToBrowser_AlwaysFalse_SkeletonNotFunctional;
var
  Success: Boolean;
begin
  // 骨架期契约，非功能验证。依据：Features/DeepBase.Browser.CDP.Adapter.pas:220-223，
  // USE_SYSTEM_WEBSOCKETS 全仓未定义 ⇒ ConnectToBrowser 走 {$ELSE} 支恒 False。
  Success := FSession.ConnectToBrowser('http://localhost:9222');
  Assert.IsFalse(Success,
    '骨架期契约：ConnectToBrowser 恒返回 False（WebSocket 路径未实现）—— 若为 True，说明适配器已落地实现，本用例须改写为功能验证');
  Assert.IsFalse(FSession.IsConnected,
    '骨架期契约：连接失败后 IsConnected 恒为 False');
end;

procedure TTestCDPSessionImpl.TestContract_ConnectToInvalidPort_AlwaysFalse_SkeletonNotFunctional;
var
  Success: Boolean;
begin
  // 骨架期契约，非功能验证。非法端口与合法端口的返回值当前**完全相同**（都恒 False），
  // 因为根本还没走到「连不上」那一步 —— IsConnected 先恒 False 把 NavigateTo 之类的
  // 全部短路了。改前这条用例断言的是「连不上」这个功能语义，方向与实际相反。
  Success := FSession.ConnectToBrowser('http://localhost:99999');
  Assert.IsFalse(Success,
    '骨架期契约：非法端口同样恒返回 False —— 若为 True，说明适配器已落地实现，本用例须改写为功能验证');
  Assert.IsFalse(FSession.IsConnected, '骨架期契约：IsConnected 恒为 False');
end;

procedure TTestCDPSessionImpl.TestContract_IsConnected_AlwaysFalse_SkeletonNotFunctional;
begin
  // 骨架期契约，非功能验证。依据：CDP.Adapter.pas:245-252 的 {$ELSE} 支硬编码 Result := False。
  Assert.IsFalse(FSession.IsConnected,
    '骨架期契约：IsConnected 恒为 False（硬编码于 {$ELSE} 支）');
end;

procedure TTestCDPSessionImpl.TestContract_Disconnect_KeepsDisconnected_SkeletonNotFunctional;
begin
  // 骨架期契约，非功能验证。Disconnect 只把 FState 置为 bssDisconnected
  // （CDP.Adapter.pas:236-243），而 IsConnected 压根不看 FState（{$ELSE} 支恒 False）。
  FSession.Disconnect;
  Assert.IsFalse(FSession.IsConnected,
    '骨架期契约：Disconnect 之后 IsConnected 仍恒为 False');
end;

procedure TTestCDPSessionImpl.TestContract_NavigateTo_AlwaysFalse_SkeletonNotFunctional;
var
  Success: Boolean;
begin
  // 骨架期契约，非功能验证。依据（Features/DeepBase.Browser.CDP.Adapter.pas）：
  //   :245 IsConnected  {$ELSE} 支硬编码 Result := False —— USE_SYSTEM_WEBSOCKETS 全仓未定义
  //   :261 NavigateTo    if not IsConnected then Exit(False)
  //   :330 SendCommand   桩：Result.Result := nil; Result.Error := 'Not implemented';
  // ⇒ 合法 URL 与非法 URL 的返回值完全相同（恒 False），产品当前**没有任何 URL 合法性校验**。
  //
  // 改前这对断言声称「合法 URL 必须成功、非法 URL 必须失败」，方向与实际相反：
  // 一旦越过环境守卫，先红的是正对照 Assert.IsTrue(NavigateTo('about:blank'))。
  // 该方向错误由 CLASSG-R 验收 F2/F9 纠正；URL 校验本身归 CDPSKELETON 单，已裁「不加」。
  Success := FSession.NavigateTo('about:blank');
  Assert.IsFalse(Success,
    '骨架期契约：未连通时 NavigateTo 对合法 URL 也恒返回 False —— 若为 True，说明会话已连通，本用例须改写为功能验证');

  Success := FSession.NavigateTo('not-a-valid-url');
  Assert.IsFalse(Success,
    '骨架期契约：NavigateTo 不做 URL 校验，非法 URL 与合法 URL 返回值相同（恒 False）');
end;

procedure TTestCDPSessionImpl.TestContract_GetURL_AlwaysEmpty_SkeletonNotFunctional;
var
  CurrentURL: string;
begin
  // 骨架期契约，非功能验证。FCurrentURL 只在 NavigateTo 成功时才被赋值
  // （CDP.Adapter.pas:276-277），而 NavigateTo 恒 False ⇒ GetURL 恒为空串。
  CurrentURL := FSession.GetURL;
  Assert.AreEqual<string>('', CurrentURL,
    '骨架期契约：NavigateTo 从未成功，故 GetURL 恒为空串');
end;

procedure TTestCDPSessionImpl.TestContract_ExecuteScript_AlwaysNull_SkeletonNotFunctional;
var
  LResult: Variant;
begin
  // 骨架期契约，非功能验证。ExecuteScript 是 `Result := Null` 的桩
  // （CDP.Adapter.pas:294-297）。改前这条用例断言 `AreEqual<Integer>(4, Integer(Result))`
  // —— Result 恒 Null ⇒ 一旦越过环境守卫就必红，是潜伏红。
  LResult := FSession.ExecuteScript('return 2 + 2;');
  Assert.IsNull(Variant(LResult),
    '骨架期契约：ExecuteScript 恒返回 Null（桩实现）—— 若返回非空，说明适配器已落地实现，本用例须改写为功能验证');
end;

procedure TTestCDPSessionImpl.TestContract_CaptureScreenshot_AlwaysEmptyStream_SkeletonNotFunctional;
var
  Stream: TMemoryStream;
begin
  // 骨架期契约，非功能验证。CaptureScreenshot 恒返回一个**空** TMemoryStream
  // （CDP.Adapter.pas:310-314）。改前这条用例断言 PNG 签名的 4 个字节
  // （$89/$50/$4E/$47），空流读出来全是 0 ⇒ 一旦越过环境守卫就必红，是潜伏红。
  Stream := FSession.CaptureScreenshot('png', 80);
  try
    Assert.IsNotNull(Stream, 'CaptureScreenshot 至少要返回一个流对象（当前是空流，不是 nil）');
    Assert.AreEqual<Integer>(0, Stream.Size,
      '骨架期契约：CaptureScreenshot 当前恒返回空流（0 字节）—— 若有数据，说明适配器已落地实现，本用例须改写为功能验证');
  finally
    Stream.Free;
  end;
end;

procedure TTestCDPSessionImpl.TestContract_GetElementBoxModel_AlwaysZeroRect_SkeletonNotFunctional;
var
  LRect: TRect;
begin
  // 骨架期契约，非功能验证。GetElementBoxModel 恒返回 Rect(0,0,0,0)
  // （CDP.Adapter.pas:299-302）。
  LRect := FSession.GetElementBoxModel('h1');
  Assert.AreEqual<Integer>(0, (LRect.Left) + (LRect.Top) + (LRect.Right) + (LRect.Bottom),
    '骨架期契约：GetElementBoxModel 恒返回 Rect(0,0,0,0)');
end;

procedure TTestCDPSessionImpl.TestContract_WaitForLoadState_AlwaysTrue_SkeletonNotFunctional;
var
  Success: Boolean;
  StartTime, Elapsed: Cardinal;
begin
  // 骨架期契约，非功能验证。WaitForLoadState（CDP.Adapter.pas:289-292）是
  // `Result := True` 的恒真桩，与超时时长、与页面是否加载完成都无关 ⇒ 恒 True 且立即返回。
  //
  // 改前这里是一条 Assert.IsFalse(Success, '短超时（2000ms）必须等不到加载完成')：
  // WaitForLoadState 恒 True，该断言一旦越过环境守卫就必红，且测的与声称的相反
  // ⇒ 潜伏红（CLASSG-R 验收 F9 / ORPHANFIX G9-3）。
  StartTime := GetTickCount64;
  Success := FSession.WaitForLoadState(2000);  // Short timeout
  Assert.IsTrue(Success,
    '骨架期契约：WaitForLoadState 恒返回 True（桩实现）—— 若为 False，说明 CDP 适配器已落地实现，本用例须改写为功能验证');
  Elapsed := GetTickCount64 - StartTime;

  Assert.IsTrue(Elapsed < 5000,
    '骨架期契约：WaitForLoadState 直接返回、不等待，耗时应远小于超时值');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestCDPSessionImpl);

end.
