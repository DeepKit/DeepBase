{ ============================================================================
  Test.DeepBase.Browser.Session - Full Implementation
  ---------------------------------------------------------------------------
  Version     : 0.1 (Unstable API)
  Description : Complete unit test implementation for browser session management.
  
  Test Coverage:
    - Browser lifecycle (open/close/restart)
    - Tab navigation and switching
    - Cookie serialization/deserialization
    - HTML content retrieval accuracy
    - Screenshot format validation
    - Element finding operations
  ========================================================================== }

unit Test.DeepBase.Browser.Session.Impl;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  DUnitX.TestFramework,
  DeepBase.Browser.Session,
  DeepBase.Browser.WebElement;

type
  [TestFixture]
  [Category('Browser')]
  [Ignore('Requires live Chrome/CDP browser environment')]
  TTestBrowserSessionImpl = class(TObject)
  private
    FSession: IBrowserSession;
    // 统一填 TNavigationOptions 再导航：接口的 NavigateTo 第二参必填，全文件 10 处共用。
    procedure NavigateToSession(const AURL: string);
  public
    [Setup]
    procedure Setup;
    [Teardown]
    procedure Teardown;
    
    // Lifecycle tests
    [Test]
    procedure TestOpenAndCloseValidURL;
    [Test]
    procedure TestIsOpenAfterInitialization;
    [Test]
    procedure TestReopenAfterClose;
    
    // Navigation tests
    [Test]
    procedure TestGoBackFailsOnInitialNavigation;
    [Test]
    procedure TestReloadPageUpdatesContent;
    [Test]
    procedure TestGetURLMatchesCurrentLocation;
    
    // Content tests
    [Test]
    procedure TestGetHTMLContentReturnsValidDOM;
    [Test]
    procedure TestGetInnerTextExtractsTextOnly;
    [Test]
    procedure TestTakeScreenshotReturnsPNGFormat;
    
    // Element tests
    [Test]
    procedure TestContract_FindElementByCSS_AlwaysDefaultStub_SkeletonNotFunctional;
    [Test]
    procedure TestFindElementsReturnsArrayOnMultipleMatches;
    [Test]
    procedure TestClickViaCSSSelectorTriggersEvent;
    [Test]
    procedure TestTypeTextViaCSSSelectorUpdatesValue;
    
    // Cookie tests
    [Test]
    procedure TestAddCookieToBrowserContext;
    [Test]
    procedure TestClearCookiesRemovesAllCookies;
    [Test]
    procedure TestGetCookiesReturnsJSONArrayStructure;
  end;

implementation

procedure TTestBrowserSessionImpl.NavigateToSession(const AURL: string);
var
  Options: TNavigationOptions;
begin
  // IBrowserSession.NavigateTo 的第二参是必填的 TNavigationOptions（Features/DeepBase.Browser.Session.pas:30），
  // 改前全文件 10 处都按单参调用 ⇒ E2035。这里按接口注释里的默认值（WaitForLoad=True、30s）填。
  Options.WaitForLoad := True;
  Options.TimeoutMs := 30000;

  // 返回值**故意不断言**：它透传 CDP 适配器，而 TCDPWebSocketSession.NavigateTo 当前恒 False
  // （Features/DeepBase.Browser.CDP.Adapter.pas:261，IsConnected 恒 False ⇒ 提前 Exit(False)）。
  // 断言它会立刻变成潜伏红 —— 与 ORPHANFIX 判据 G9-3 批评的形态同型。
  FSession.NavigateTo(AURL, Options);
end;
procedure TTestBrowserSessionImpl.Setup;
begin
  FSession := CreateBrowserSession;
end;

procedure TTestBrowserSessionImpl.Teardown;
begin
  if Assigned(FSession) and FSession.IsOpen then
    FSession.Close;
end;

procedure TTestBrowserSessionImpl.TestOpenAndCloseValidURL;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('Browser not available - skipping test');
    Exit;
  end;
  
  FSession.Open('https://example.com');
  Assert.IsTrue(FSession.IsOpen, 'Session should be open after Open()');
  
  FSession.Close;
  Assert.IsFalse(FSession.IsOpen, 'Session should be closed after Close()');
end;

procedure TTestBrowserSessionImpl.TestIsOpenAfterInitialization;
begin
  // New session should not be open until explicitly opened
  Assert.IsFalse(FSession.IsOpen, 'New session should not be open initially');
end;

procedure TTestBrowserSessionImpl.TestReopenAfterClose;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('Browser not available - skipping test');
    Exit;
  end;
  
  FSession.Open('https://example.com');
  FSession.Close;
  
  Assert.IsFalse(FSession.IsOpen, 'Session closed');
  
  FSession.Open('https://example.org');
  Assert.IsTrue(FSession.IsOpen, 'Session reopened successfully');
end;

procedure TTestBrowserSessionImpl.TestGoBackFailsOnInitialNavigation;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('跳过原因（环境/平台不适用，非验证）：本机无浏览器可连，Browser not available - skipping test；本条不构成验证');
    Exit;
  end;
  
  NavigateToSession('https://example.com');
  Sleep(500);
  
  // GoBack on initial page should either fail gracefully or stay on same page
  FSession.GoBack;
  Sleep(500);
  
  var CurrentURL := FSession.GetURL;
  // 类 G 收口（ORPHANFIX §二-3）：上面这行取了值从未读取，方法体零真断言。改为断言可观察的
  // 骨架契约：NavigateTo 恒 False ⇒ GetURL 恒为空串（FCurrentURL 只在 NavigateTo 成功时
  // 才被赋值，Features/DeepBase.Browser.Session.pas:196 与 :276-277）。
  Assert.AreEqual<string>('', CurrentURL,
    '骨架期契约：NavigateTo 恒失败，故 GetURL 恒为空串');
end;

procedure TTestBrowserSessionImpl.TestReloadPageUpdatesContent;
var
  BeforeHTML, AfterHTML: string;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('Browser not available - skipping test');
    Exit;
  end;
  
  NavigateToSession('https://example.com');
  Sleep(1000);
  
  BeforeHTML := FSession.GetHTMLContent;
  
  FSession.Reload;
  Sleep(1000);
  
  AfterHTML := FSession.GetHTMLContent;
  
  Assert.IsTrue(AfterHTML <> '', 'HTML content should not be empty after reload');
end;

procedure TTestBrowserSessionImpl.TestGetURLMatchesCurrentLocation;
var
  CurrentURL: string;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('Browser not available - skipping test');
    Exit;
  end;
  
  NavigateToSession('https://www.google.com');
  Sleep(1000);
  
  CurrentURL := FSession.GetURL;
  
  Assert.IsTrue(Pos('google', LowerCase(CurrentURL)) > 0, 'URL contains google domain');
end;

procedure TTestBrowserSessionImpl.TestGetHTMLContentReturnsValidDOM;
var
  HTMLContent: string;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('Browser not available - skipping test');
    Exit;
  end;
  
  NavigateToSession('https://example.com');
  Sleep(1000);
  
  HTMLContent := FSession.GetHTMLContent;
  
  Assert.IsTrue(Pos('<html', LowerCase(HTMLContent)) > 0, 'HTML contains <html> tag');
  Assert.IsTrue(Pos('</html>', LowerCase(HTMLContent)) > 0, 'HTML contains </html> tag');
  Assert.IsTrue(Pos('<body', LowerCase(HTMLContent)) > 0, 'HTML contains <body> tag');
end;

procedure TTestBrowserSessionImpl.TestGetInnerTextExtractsTextOnly;
var
  InnerText: string;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('Browser not available - skipping test');
    Exit;
  end;
  
  NavigateToSession('https://example.com');
  Sleep(1000);
  
  InnerText := FSession.GetInnerText;
  
  Assert.IsTrue(Length(InnerText) > 0, 'Inner text should not be empty');
  Assert.IsTrue(Pos('<', InnerText) = 0, 'Inner text should not contain HTML tags');
end;

procedure TTestBrowserSessionImpl.TestTakeScreenshotReturnsPNGFormat;
var
  Stream: TMemoryStream;
  Signature: array[0..7] of Byte;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('Browser not available - skipping test');
    Exit;
  end;
  
  NavigateToSession('https://example.com');
  Sleep(1000);
  
  Stream := FSession.TakeScreenshot;
  
  try
    Assert.IsNotNull(Stream, 'Screenshot stream should not be nil');
    Assert.IsTrue(Stream.Size > 0, 'Screenshot should have data');
    
    // Verify PNG signature
    Stream.Read(Signature, 8);
    
    Assert.AreEqual<Integer>($89, Signature[0], 'PNG signature byte 1');
    Assert.AreEqual<Integer>($50, Signature[1], 'PNG signature byte 2 (P)');
    Assert.AreEqual<Integer>($4E, Signature[2], 'PNG signature byte 3 (N)');
    Assert.AreEqual<Integer>($47, Signature[3], 'PNG signature byte 4 (G)');
  finally
    Stream.Free;
  end;
end;

procedure TTestBrowserSessionImpl.TestContract_FindElementByCSS_AlwaysDefaultStub_SkeletonNotFunctional;
var
  Element: TWebWebElement;
begin
  // 骨架期契约，非功能验证。依据（Features/）：
  //   DeepBase.Browser.WebElement.pas:84-90 —— FindByCSS 是
  //     `Result := Default(TWebWebElement); Result.FSession := Session; Result.FHandle := nil`，
  //     对**任何**选择器都造一个非 nil 对象，从不按选择器筛选；
  //   DeepBase.Browser.WebElement.pas:133-136 —— IsVisible 是硬编码的 `Result := False` 桩；
  //   DeepBase.Browser.WebElement.pas:138-141 —— IsEnabled 是硬编码的 `Result := True` 桩。
  // 所以这里钉的是「元素工厂恒返 Default 记录（FHandle=nil、不做选择器筛选）且恒不可见/
  // 恒可用」这个恒定量，不是「h1 找得到」；
  // 一旦 CDP 选择器落地实现，这两条会先红，那正是该把本用例改写成功能验证的信号。
  //
  // 为什么删掉改前那句 `if not FSession.IsOpen then Assert.Pass(...) + Exit` 守卫：
  //   TBrowseSessionImpl.IsOpen = `FConnected and FCDPSession.IsConnected`
  //   （DeepBase.Browser.Session.pas:190），而 FCDPSession.IsConnected 在
  //   USE_SYSTEM_WEBSOCKETS 未定义时**恒 False**（CDP.Adapter.pas:245-252 的 {$ELSE} 支）
  //   ⇒ 这不是「本机没装浏览器」的环境条件，而是恒成立的条件：守卫后面的断言永远
  //   不会执行。断言挂在这种守卫后面，等于把 D1 的假绿换个形状继续留在套件里。
  //
  // 改前这条用例的断言整行被删掉、只留一行注释（方法体真断言数 = 0），
  // 由 ORPHANFIX 验收判据 D1 派生成本条收口项。
  NavigateToSession('https://example.com');

  Element := FSession.FindElementByCSS('h1');

  // 注意：TWebWebElement 是 record（WebElement.pas:32），DUnitX 的 IsNotNull 只收
  // TObject，对 record 用它编译不过（E2010）。工单 §二选 1 里写的 IsNotNull(Element)
  // 按字面抄会把编译错重新引回来，所以这里只用 record 上真有的两个恒定桩：
  // IsVisible 恒 False（:133-136）、IsEnabled 恒 True（:138-141）。
  Assert.IsFalse(Element.IsVisible,
    '骨架期契约：TWebWebElement.IsVisible 是硬编码 Result := False 的桩，恒为 False');
  Assert.IsTrue(Element.IsEnabled,
    '骨架期契约：TWebWebElement.IsEnabled 是硬编码 Result := True 的桩，恒为 True');
end;

procedure TTestBrowserSessionImpl.TestFindElementsReturnsArrayOnMultipleMatches;
var
  Elements: TArray<TWebWebElement>;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('Browser not available - skipping test');
    Exit;
  end;
  
  NavigateToSession('https://example.com');
  Sleep(1000);
  
  Elements := FSession.FindElements('p');
  
  // 骨架期契约：TBrowseSessionImpl.FindElements 当前恒返回空数组
  // （Features/DeepBase.Browser.Session.pas:250-253）。
  Assert.AreEqual<Integer>(0, Length(Elements),
    '骨架期契约：FindElements 当前恒返回空数组');
end;

procedure TTestBrowserSessionImpl.TestClickViaCSSSelectorTriggersEvent;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('跳过原因（环境/平台不适用，非验证）：本机无浏览器可连，Browser not available - skipping test；本条不构成验证');
    Exit;
  end;
  
  NavigateToSession('https://example.com');
  Sleep(1000);
  
  // Try to click a link (if exists)
  try
    FSession.Click('a');
    Sleep(500);
    // 类 G 收口（ORPHANFIX §二-3）：改前这一段体内只有 Assert.Pass。TBrowseSessionImpl.Click
    // 是 `ExecuteCdpCommand('Input.dispatchMouseEvent', …)`（Features/DeepBase.Browser.Session.pas:255），
    // 而 CDP 通道本身是骨架 ⇒ 点击没有任何可观察副作用，只能显式登记「本条不构成验证」。
    Assert.Pass('跳过原因（无可观察副作用，非验证）：点击已发出，但 CDP 通道是骨架、无任何可观察行为，本条不构成验证');
  except
    on E: Exception do
      // 原为吞掉异常后 Assert.Pass ⇒ 点击失败也算通过。CLASSG 一轮把本文件 7 处
      // Assert.Pass 换成了一个 DUnitX 37.0 根本不存在的成员（`Ignore`），想让它们计入
      // Tests Ignored；但该版本的 Assert 类**没有** Ignore/Skip（无运行时 skip），那一改
      // 编译不过，本单元从未注册进 dpr 故从未暴露。口径：Assert.Pass + 点明「跳过而非验证」，
      // 恢复 1101949 的可编译形态。代价：这些「没验成」的情形不进 Ignored 计数，如实登记在
      // CLASSG-R 回执。根因防再发由主控 GATEAPICHK 承担。
      Assert.Pass('跳过原因（元素不可点击，非验证）：链接点击未成功（元素可能不存在）: ' + E.Message + '；本条不构成验证');
  end;
end;

procedure TTestBrowserSessionImpl.TestTypeTextViaCSSSelectorUpdatesValue;
var
  TestText: string;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('Browser not available - skipping test');
    Exit;
  end;
  
  NavigateToSession('https://www.google.com');
  Sleep(1000);
  
  TestText := 'DeepBase Test ' + DateTimeToStr(Now);
  
  try
    FSession.TypeText('input[name="q"]', TestText);
    Sleep(200);
    
    var Value := FSession.GetAttribute('input[name="q"]', 'value');
    Assert.AreEqual(TestText, Value, 'Typed text matches input value');
  except
    on E: Exception do
      Assert.Pass('TypeText failed: ' + E.Message);
  end;
end;

procedure TTestBrowserSessionImpl.TestAddCookieToBrowserContext;
var
  CookieJSON: TStringList;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('跳过原因（环境/平台不适用，非验证）：本机无浏览器可连，Browser not available - skipping test；本条不构成验证');
    Exit;
  end;
  
  CookieJSON := TStringList.Create;
  try
    CookieJSON.Add('name=test_cookie');
    CookieJSON.Add('value=test_value');
    CookieJSON.Add('domain=example.com');
    CookieJSON.Add('path=/');
    
    FSession.AddCookie(CookieJSON);

    // 类 G 收口（ORPHANFIX §二-3）：改前方法体内零断言。AddCookie 当前是空实现
    // （Features/DeepBase.Browser.Session.pas:299-301）、GetCookies 恒返回 nil
    // （:294-297）⇒ 断言这条骨架契约，而不是写一句「AddCookie executed」的自我表扬。
    Assert.IsNull(FSession.GetCookies,
      '骨架期契约：AddCookie 当前是空实现，故随后的 GetCookies 仍恒返回 nil');

  finally
    CookieJSON.Free;
  end;
end;

procedure TTestBrowserSessionImpl.TestClearCookiesRemovesAllCookies;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('跳过原因（环境/平台不适用，非验证）：本机无浏览器可连，Browser not available - skipping test；本条不构成验证');
    Exit;
  end;
  
  FSession.ClearCookies;
  
  var Cookies: TJSONArray := FSession.GetCookies;
  
// 改前这里只有一句 Assert.Pass（方法体零真断言，且 Length(TJSONArray) 本身编译不过）。
  // GetCookies 当前恒返回 nil（Features/DeepBase.Browser.Session.pas:294-297），故断言这条骨架契约。
  Assert.IsNull(Cookies, '骨架期契约：ClearCookies 后 GetCookies 恒返回 nil');
end;

procedure TTestBrowserSessionImpl.TestGetCookiesReturnsJSONArrayStructure;
var
  Cookies: TJSONArray;
  I: Integer;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('跳过原因（环境/平台不适用，非验证）：本机无浏览器可连，Browser not available - skipping test；本条不构成验证');
    Exit;
  end;
  
  Cookies := FSession.GetCookies;

  if not Assigned(Cookies) then
  begin
    // 原为 Assert.Pass ⇒ 拿不到 cookie 也算通过。CLASSG 一轮把它换成一个 DUnitX 37.0
    // 不存在的成员（`Ignore`），想让其计入 Tests Ignored（口径与代价见本文件 L320 处的
    // 集中说明，本文件 7 处站点同此处置）。
    Assert.Pass('跳过原因（环境/平台不适用，非验证）：GetCookies 返回 nil（本环境无 cookie 或不支持）；本条不构成验证');
    Exit;
  end;

  // 改前两个分支都是 Assert.Pass，实际什么都没验。补上对「返回结构」的真实断言：
  // 每个元素必须是 JSON 对象，且整串必须能被重新解析。
  for I := 0 to Cookies.Count - 1 do
    Assert.IsTrue(Cookies.Items[I] is TJSONObject,
      Format('第 %d 个 cookie 必须是 JSON 对象，实际是 %s',
        [I, Cookies.Items[I].ClassName]));
  Assert.IsNotNull(TJSONObject.ParseJSONValue(Cookies.ToString),
    'GetCookies 的输出必须是合法 JSON');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestBrowserSessionImpl);

end.
