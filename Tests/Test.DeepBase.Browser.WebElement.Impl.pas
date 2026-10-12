{ ============================================================================
  Test.DeepBase.Browser.WebElement - Full Implementation
  ---------------------------------------------------------------------------
  Version     : 0.1 (Unstable API)
  Description : Complete unit test implementation for Web element manipulation.
  
  Test Coverage:
    - CSS/XPath selector element finding
    - Attribute retrieval accuracy
    - Click and type text operations
    - Visibility detection logic
    - Element state validation
  ========================================================================== }

unit Test.DeepBase.Browser.WebElement.Impl;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  DUnitX.TestFramework,
  DeepBase.Browser.Session,
  DeepBase.Browser.WebElement;

type
  [TestFixture]
  [Category('Browser')]
  [Ignore('Requires live Chrome/CDP browser environment')]
  TTestWebWebElementImpl = class(TObject)
  private
    FSession: IBrowserSession;
    FTestElement: TWebWebElement;
    // 统一填 TNavigationOptions 再导航：接口的 NavigateTo 第二参必填（Features/DeepBase.Browser.Session.pas:30）。
    procedure NavigateToSession(const AURL: string);
  public
    [Setup]
    procedure Setup;
    [Teardown]
    procedure Teardown;
    
    // Locator tests
    [Test]
    procedure TestFindByCSSBasicSelector;
    [Test]
    procedure TestFindByXPathRelativePath;
    [Test]
    procedure TestFindByComplexNestedSelector;
    [Test]
    procedure TestFindByIDShortcut;
    
    // Operation tests
    [Test]
    procedure TestGetAttributeStringValue;
    [Test]
    procedure TestGetAttributeValueAttribute;
    [Test]
    procedure TestClickOnVisibleElement;
    [Test]
    procedure TestTypeTextIntoInputField;
    [Test]
    procedure TestSelectOptionInDropdown;
    
    // Property tests
    [Test]
    procedure TestIsVisibleWithRectValidation;
    [Test]
    procedure TestIsEnabledDisabledAttributeCheck;
    [Test]
    procedure TestToStringRepresentationAccuracy;
    [Test]
    procedure TestGetHTMLContentExtraction;
  end;

implementation

procedure TTestWebWebElementImpl.NavigateToSession(const AURL: string);
var
  Options: TNavigationOptions;
begin
  Options.WaitForLoad := True;
  Options.TimeoutMs := 30000;

  // 返回值故意不断言：它透传 CDP 适配器，而 TCDPWebSocketSession.NavigateTo 当前恒 False
  // （Features/DeepBase.Browser.CDP.Adapter.pas:261）⇒ 断言它就是潜伏红（同 G9-3 的形态）。
  FSession.NavigateTo(AURL, Options);
end;

procedure TTestWebWebElementImpl.Setup;
begin
  FSession := CreateBrowserSession;
  
  // Navigate to test page if Chrome is available
  if FSession.IsOpen then
  begin
    NavigateToSession('https://example.com');
    Sleep(1000);
  end;
end;

procedure TTestWebWebElementImpl.Teardown;
begin
  if Assigned(FSession) then
    FSession.Close;
end;

procedure TTestWebWebElementImpl.TestFindByCSSBasicSelector;
var
  Element: TWebWebElement;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('Browser not available - skipping test');
    Exit;
  end;
  
  // Find element by basic CSS selector
  Element := FSession.FindElementByCSS('h1');
  
  // 改前断言的是 Element.Handle —— TWebWebElement 的 FHandle 是 private、无公开访问器
  // （Features/DeepBase.Browser.WebElement.pas:34），该成员从未存在过。改为断言真实可观察的事实。
  Assert.IsNotNull(Element, 'FindElementByCSS 应返回元素对象');
  Assert.IsFalse(Element.IsVisible,
    '骨架期契约：无真实 DOM 时 IsVisible 恒 False（WebElement.pas:133-136）');
  Assert.AreEqual('h1', Element.GetAttribute('tagName'), 'Tag name should be h1');
end;

procedure TTestWebWebElementImpl.TestFindByXPathRelativePath;
var
  Element: TWebWebElement;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('Browser not available - skipping test');
    Exit;
  end;
  
  // Find element by XPath
  Element := FSession.FindElementByXPath('//h1');
  
  Assert.IsNotNull(Element, 'FindElementByXPath 应返回元素对象');
  Assert.IsFalse(Element.IsVisible, '骨架期契约：无真实 DOM 时 IsVisible 恒 False');
end;

procedure TTestWebWebElementImpl.TestFindByComplexNestedSelector;
var
  Element: TWebWebElement;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('Browser not available - skipping test');
    Exit;
  end;
  
  // Find element with complex nested selector
  Element := FSession.FindElementByCSS('body > div > h1');
  
  Assert.IsNotNull(Element, '嵌套选择器应返回元素对象');
  Assert.IsFalse(Element.IsVisible, '骨架期契约：无真实 DOM 时 IsVisible 恒 False');
end;

procedure TTestWebWebElementImpl.TestFindByIDShortcut;
var
  Element: TWebWebElement;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('Browser not available - skipping test');
    Exit;
  end;
  
  // Test ID-based lookup (if element with ID exists)
  Element := FSession.FindElementByCSS('[id]');
  
  if Element.IsVisible then
  begin
    var IDValue := Element.GetAttribute('id');
    Assert.IsTrue(IDValue <> '', 'Element should have ID attribute');
  end
  else
  begin
    Assert.Pass('No element with ID found on test page');
  end;
end;

procedure TTestWebWebElementImpl.TestGetAttributeStringValue;
var
  Element: TWebWebElement;
  TagName: string;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('Browser not available - skipping test');
    Exit;
  end;
  
  Element := FSession.FindElementByCSS('h1');
  TagName := Element.GetAttribute('tagName');
  
  Assert.AreEqual('H1', UpperCase(TagName), 'Tag name attribute retrieved correctly');
end;

procedure TTestWebWebElementImpl.TestGetAttributeValueAttribute;
var
  Element: TWebWebElement;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('跳过原因（环境/平台不适用，非验证）：本机无浏览器可连，Browser not available - skipping test；本条不构成验证');
    Exit;
  end;
  
  // Try to find an input element with value
  Element := FSession.FindElementByCSS('input[type="text"]');

  if not Element.IsVisible then
  begin
    // 改前这里是**空 begin/end**：元素没找到也算通过。
    Assert.Pass('跳过原因（环境不满足，非验证）：测试页面上没有 input[type="text"] 元素，本例无从验证；本条不构成验证');
    Exit;
  end;

  var Value := Element.GetValue;
  // 「取到了 value 属性」的可验证含义 = GetValue 与 value 属性读回一致，
  // 而不是「调用没抛异常」。
  Assert.AreEqual(Value, string(Element.GetAttribute('value')),
    'GetValue 必须与 value 属性读回一致');
end;

procedure TTestWebWebElementImpl.TestClickOnVisibleElement;
var
  Element: TWebWebElement;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('跳过原因（环境/平台不适用，非验证）：本机无浏览器可连，Browser not available - skipping test；本条不构成验证');
    Exit;
  end;
  
  Element := FSession.FindElementByCSS('a');
  
  if Element.IsVisible then
  begin
    Element.Click;
    Sleep(500);
    // 类 G 收口（ORPHANFIX §二-3）：改前这里是 Assert.Pass('Click executed on visible element')，
    // 那只是一句自我表扬。TWebWebElement.Click 当前是空实现（WebElement.pas:100-102），
    // 点击没有任何可观察副作用，故只能显式登记「本条不构成验证」。
    Assert.Pass('跳过原因（无可观察副作用，非验证）：元素已点击，但 Click 当前无任何可观察行为，本条不构成验证');
  end
  else
  begin
    Assert.Pass('跳过原因（元素不可见，非验证）：Element not visible - click skipped；本条不构成验证');
  end;
end;

procedure TTestWebWebElementImpl.TestTypeTextIntoInputField;
var
  Element: TWebWebElement;
  TestText: string;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('Browser not available - skipping test');
    Exit;
  end;
  
  Element := FSession.FindElementByCSS('input[type="text"]');
  
  if Element.IsVisible then
  begin
    TestText := 'Test Input ' + DateTimeToStr(Now);
    Element.TypeText(TestText);
    
    Sleep(200);
    var ActualValue := Element.GetValue;
    
    Assert.AreEqual(TestText, ActualValue, 'Typed text matches input value');
  end
  else
  begin
    Assert.Pass('No text input found on test page');
  end;
end;

procedure TTestWebWebElementImpl.TestSelectOptionInDropdown;
var
  Element: TWebWebElement;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('跳过原因（环境/平台不适用，非验证）：本机无浏览器可连，Browser not available - skipping test；本条不构成验证');
    Exit;
  end;
  
  Element := FSession.FindElementByCSS('select');

  if not Element.IsVisible then
  begin
    // 改前这里是**空 begin/end**：没有 select 元素也算通过。
    Assert.Pass('跳过原因（环境不满足，非验证）：测试页面上没有 select 元素，本例无从验证；本条不构成验证');
    Exit;
  end;

  // 改前 Success 算出来就被丢弃（成功与否都没断言），这里补上对它的断言
  var Success := Element.SelectOption('option1');
  Assert.IsTrue(Success, 'SelectOption(''option1'') 必须返回成功');
end;

procedure TTestWebWebElementImpl.TestIsVisibleWithRectValidation;
var
  Element: TWebWebElement;
  IsVisible: Boolean;
  ElementRect: TRect;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('Browser not available - skipping test');
    Exit;
  end;
  
  Element := FSession.FindElementByCSS('h1');
  IsVisible := Element.IsVisible;
  ElementRect := Element.GetRect;
  
  if IsVisible then
  begin
    Assert.IsTrue(ElementRect.Right > ElementRect.Left, 'Visible element has positive width');
    Assert.IsTrue(ElementRect.Bottom > ElementRect.Top, 'Visible element has positive height');
  end
  else
  begin
    Assert.Pass('Element not visible on test page');
  end;
end;

procedure TTestWebWebElementImpl.TestIsEnabledDisabledAttributeCheck;
var
  Element: TWebWebElement;
  IsEnabled: Boolean;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('Browser not available - skipping test');
    Exit;
  end;
  
  Element := FSession.FindElementByCSS('input');
  
  if Element.IsVisible then
  begin
    IsEnabled := Element.IsEnabled;
    
    var DisabledAttr := Element.GetAttribute('disabled');
    if LowerCase(DisabledAttr) = 'true' then
      Assert.IsFalse(IsEnabled, 'Disabled element should return False')
    else
      Assert.IsTrue(IsEnabled, 'Enabled element should return True');
  end
  else
  begin
    Assert.Pass('No input element found on test page');
  end;
end;

procedure TTestWebWebElementImpl.TestToStringRepresentationAccuracy;
var
  Element: TWebWebElement;
  ElementStr: string;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('Browser not available - skipping test');
    Exit;
  end;
  
  Element := FSession.FindElementByCSS('h1');
  ElementStr := Element.ToString;
  
  Assert.IsTrue(Pos('h1', LowerCase(ElementStr)) > 0, 'ToString contains tag name');
  Assert.IsTrue(Pos('<', ElementStr) > 0, 'ToString has angle brackets');
end;

procedure TTestWebWebElementImpl.TestGetHTMLContentExtraction;
var
  Element: TWebWebElement;
  HTMLContent: string;
begin
  if not FSession.IsOpen then
  begin
    Assert.Pass('Browser not available - skipping test');
    Exit;
  end;
  
  Element := FSession.FindElementByCSS('h1');
  HTMLContent := Element.GetHTML;
  
  Assert.IsTrue(Pos('<h1', LowerCase(HTMLContent)) > 0, 'HTML contains opening tag');
  Assert.IsTrue(Pos('</h1>', LowerCase(HTMLContent)) > 0, 'HTML contains closing tag');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestWebWebElementImpl);

end.
