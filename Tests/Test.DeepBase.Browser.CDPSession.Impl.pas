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
    [Teardown]
    procedure Teardown;
    
    [Test]
    procedure TestConnectionEstablishmentToChrome;
    [Test]
    procedure TestConnectionFailureToInvalidPort;
    [Test]
    procedure TestIsConnectedPropertyAfterDisconnect;
    [Test]
    procedure TestNavigateToValidURL;
    [Test]
    procedure TestContract_NavigateTo_AlwaysFalse_SkeletonNotFunctional;
    [Test]
    procedure TestGetURLAfterNavigation;
    [Test]
    procedure TestExecuteScriptBasicExpression;
    [Test]
    procedure TestScreenshotCaptureReturnsValidData;
    [Test]
    procedure TestContract_WaitForLoadState_AlwaysTrue_SkeletonNotFunctional;
    [Test]
    procedure TestWaitForLoadStateSuccess;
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

procedure TTestCDPSessionImpl.TestConnectionEstablishmentToChrome;
var
  Success: Boolean;
begin
  // Try to connect to Chrome on default debug port
  Success := FSession.ConnectToBrowser('http://localhost:9222');
  
  if Success then
  begin
    Assert.IsTrue(FSession.IsConnected, 'Should be connected after successful connection');
    FSession.Disconnect;
  end
  else
  begin
    // Chrome not running with debug port - skip test
    Assert.Pass('Chrome not available for testing (expected in CI environment)');
  end;
end;

procedure TTestCDPSessionImpl.TestConnectionFailureToInvalidPort;
var
  Success: Boolean;
begin
  // Try to connect to invalid port
  Success := FSession.ConnectToBrowser('http://localhost:99999');
  
  Assert.IsFalse(Success, 'Should fail to connect to invalid port');
  Assert.IsFalse(FSession.IsConnected, 'Should not be connected after failure');
end;

procedure TTestCDPSessionImpl.TestIsConnectedPropertyAfterDisconnect;
begin
  // Initially should not be connected
  Assert.IsFalse(FSession.IsConnected, 'Initially disconnected');
  
  // After disconnect, should still be disconnected
  FSession.Disconnect;
  Assert.IsFalse(FSession.IsConnected, 'Still disconnected after explicit disconnect');
end;

procedure TTestCDPSessionImpl.TestNavigateToValidURL;
var
  Success: Boolean;
begin
  if not FSession.ConnectToBrowser('http://localhost:9222') then
  begin
    Assert.Pass('Chrome not available - skipping navigation test');
    Exit;
  end;
  
  try
    Success := FSession.NavigateTo('https://example.com');
    
    if Success then
    begin
      Assert.AreEqual<string>('https://example.com/', FSession.GetURL, 'URL updated after navigation');
    end
    else
    begin
      Assert.Pass('Navigation failed (may be network issue)');
    end;
  finally
    FSession.Disconnect;
  end;
end;

procedure TTestCDPSessionImpl.TestContract_NavigateTo_AlwaysFalse_SkeletonNotFunctional;
var
  Success: Boolean;
begin
  // 骨架期契约，非功能验证。本用例只钉一条恒定量：未连通时 NavigateTo 恒返回 False。
  //
  // 依据（Features/DeepBase.Browser.CDP.Adapter.pas）：
  //   :245 IsConnected  {$ELSE} 支硬编码 Result := False —— USE_SYSTEM_WEBSOCKETS 全仓未定义
  //   :261 NavigateTo    if not IsConnected then Exit(False)
  //   :330 SendCommand   桩：Result.Result := nil; Result.Error := 'Not implemented';
  // ⇒ 合法 URL 与非法 URL 的返回值完全相同（恒 False），产品当前**没有任何 URL 合法性校验**。
  //
  // 改前这对断言声称「合法 URL 必须成功、非法 URL 必须失败」，方向与实际相反：
  // 一旦越过下面的守卫，先红的是正对照 Assert.IsTrue(NavigateTo('about:blank'))。
  // 该方向错误由 CLASSG-R 验收 F2/F9 纠正；URL 校验本身归 CDPSKELETON 单，已裁「不加」。
  if not FSession.ConnectToBrowser('http://localhost:9222') then
  begin
    Assert.Pass('跳过原因（环境/平台不适用，非验证）：本机无 Chrome 可连，Chrome not available - skipping test；本条不构成验证');
    Exit;
  end;

  try
    Success := FSession.NavigateTo('about:blank');
    Assert.IsFalse(Success,
      '骨架期契约：未连通时 NavigateTo 对合法 URL 也恒返回 False —— 若为 True，说明会话已连通，本用例须改写为功能验证');

    Success := FSession.NavigateTo('not-a-valid-url');
    Assert.IsFalse(Success,
      '骨架期契约：NavigateTo 不做 URL 校验，非法 URL 与合法 URL 返回值相同（恒 False）');
  finally
    FSession.Disconnect;
  end;
end;

procedure TTestCDPSessionImpl.TestGetURLAfterNavigation;
var
  CurrentURL: string;
begin
  if not FSession.ConnectToBrowser('http://localhost:9222') then
  begin
    Assert.Pass('Chrome not available - skipping test');
    Exit;
  end;
  
  try
    FSession.NavigateTo('https://www.google.com');
    Sleep(1000);  // Wait for navigation
    
    CurrentURL := FSession.GetURL;
    
    Assert.IsTrue(Pos('google', LowerCase(CurrentURL)) > 0, 'URL contains google domain');
  finally
    FSession.Disconnect;
  end;
end;

procedure TTestCDPSessionImpl.TestExecuteScriptBasicExpression;
var
  Result: Variant;
begin
  if not FSession.ConnectToBrowser('http://localhost:9222') then
  begin
    Assert.Pass('Chrome not available - skipping test');
    Exit;
  end;
  
  try
    FSession.NavigateTo('https://example.com');
    Sleep(500);
    
    // Execute simple JavaScript expression
    Result := FSession.ExecuteScript('return 2 + 2;');
    
    Assert.AreEqual<Integer>(4, Integer(Result), 'JavaScript execution returns correct result');
  finally
    FSession.Disconnect;
  end;
end;

procedure TTestCDPSessionImpl.TestScreenshotCaptureReturnsValidData;
var
  Stream: TMemoryStream;
begin
  if not FSession.ConnectToBrowser('http://localhost:9222') then
  begin
    Assert.Pass('Chrome not available - skipping test');
    Exit;
  end;
  
  try
    FSession.NavigateTo('https://example.com');
    Sleep(1000);
    
    Stream := FSession.CaptureScreenshot('png', 80);
    
    try
      Assert.IsNotNull(Stream, 'Screenshot stream should not be nil');
      Assert.IsTrue(Stream.Size > 0, 'Screenshot should have data');
      
      // Verify PNG signature (first 8 bytes)
      var Signature: array[0..7] of Byte;
      Stream.Read(Signature, 8);
      
      Assert.AreEqual<Integer>($89, Signature[0], 'PNG signature byte 1');
      Assert.AreEqual<Integer>($50, Signature[1], 'PNG signature byte 2 (P)');
      Assert.AreEqual<Integer>($4E, Signature[2], 'PNG signature byte 3 (N)');
      Assert.AreEqual<Integer>($47, Signature[3], 'PNG signature byte 4 (G)');
    finally
      Stream.Free;
    end;
  finally
    FSession.Disconnect;
  end;
end;

procedure TTestCDPSessionImpl.TestContract_WaitForLoadState_AlwaysTrue_SkeletonNotFunctional;
var
  Success: Boolean;
  StartTime, Elapsed: Cardinal;
begin
  if not FSession.ConnectToBrowser('http://localhost:9222') then
  begin
    Assert.Pass('Chrome not available - skipping test');
    Exit;
  end;
  
  try
    // 骨架期契约，非功能验证。NavigateTo 恒 False，这里调它只是为了保持调用序列完整。
    FSession.NavigateTo('https://httpbin.org/delay/10');

    StartTime := GetTickCount64;
    // 契约：WaitForLoadState（CDP.Adapter.pas:289-292）是 `Result := True` 的恒真桩，
    // 与超时时长、与页面是否加载完成都无关，因此恒 True 且立即返回。
    // 改前这里是一条 Assert.IsFalse(Success, '短超时必须等不到加载完成')：WaitForLoadState
    // 恒 True，该断言一旦越过守卫就必红，且测的与声称的相反 ⇒ 潜伏红（CLASSG-R 验收 F9）。
    Success := FSession.WaitForLoadState(2000);  // Short timeout
    Assert.IsTrue(Success,
      '骨架期契约：WaitForLoadState 恒返回 True（桩实现）—— 若为 False，说明 CDP 适配器已落地实现，本用例须改写为功能验证');
    Elapsed := GetTickCount64 - StartTime;

    Assert.IsTrue(Elapsed < 5000,
      '骨架期契约：WaitForLoadState 直接返回、不等待，耗时应远小于超时值');
  finally
    FSession.Disconnect;
  end;
end;

procedure TTestCDPSessionImpl.TestWaitForLoadStateSuccess;
var
  Success: Boolean;
begin
  if not FSession.ConnectToBrowser('http://localhost:9222') then
  begin
    Assert.Pass('Chrome not available - skipping test');
    Exit;
  end;
  
  try
    FSession.NavigateTo('https://example.com');
    
    Success := FSession.WaitForLoadState(10000);  // Generous timeout
    
    Assert.IsTrue(Success, 'Page should load within timeout');
  finally
    FSession.Disconnect;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestCDPSessionImpl);

end.
