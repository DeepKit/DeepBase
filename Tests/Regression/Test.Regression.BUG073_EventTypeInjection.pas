{ ============================================================================
  Test.Regression.BUG073_EventTypeInjection - 事件类型注入风险回归测试

  BUG-073: 事件类型注入风险
  
  原问? 允许通过字符串动态注册事件类型，可能被恶意利?
  
  修复方案: 实现事件类型白名单验证机?
  
  修复日期: 2025-01-27
  文件: Core/DeepBase.EventBus.pas
  浼樺厛绾? P1 (High)
  分类: Security
  ============================================================================ }

unit Test.Regression.BUG073_EventTypeInjection;

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  Test.Regression.Base;

type
  [TestFixture]
  [Category('Regression')]
  [Category('P1')]
  [Category('Security')]
  TBug073_EventTypeInjectionTest = class(TRegressionTestBase)
  protected
    function GetBugNumber: string; override;
    function GetBugDescription: string; override;
    function GetFixDate: string; override;
    function GetPriority: string; override;
    function GetAffectedFile: string; override;
  public
    [Test]
    [Description('验证事件类型白名单验证存在')]
    procedure Test_EventTypeWhitelist_Exists;
    
    [Test]
    [Description('验证恶意事件类型被拒绝')]
    procedure Test_MaliciousEventType_IsRejected;
  end;

implementation

uses
  System.IOUtils,
  System.Rtti,
  DeepBase.EventBus,
  Test.DeepBase.TestPaths;

{ TBug073_EventTypeInjectionTest }

function TBug073_EventTypeInjectionTest.GetBugNumber: string;
begin
  Result := 'BUG-073';
end;

function TBug073_EventTypeInjectionTest.GetBugDescription: string;
begin
  Result := '事件类型注入风险';
end;

function TBug073_EventTypeInjectionTest.GetFixDate: string;
begin
  Result := '2025-01-27';
end;

function TBug073_EventTypeInjectionTest.GetPriority: string;
begin
  Result := 'P1';
end;

function TBug073_EventTypeInjectionTest.GetAffectedFile: string;
begin
  Result := 'Core/DeepBase.EventBus.pas';
end;

procedure TBug073_EventTypeInjectionTest.Test_EventTypeWhitelist_Exists;
var
  SourcePath: string;
  SourceCode: string;
begin
  LogTestStart('Test_EventTypeWhitelist_Exists');
  
  SourcePath := TTestPaths.FirstExistingFile(['\Core\DeepBase.EventBus.pas', '..\Core\DeepBase.EventBus.pas']);
  if SourcePath = '' then
  begin
    Assert.Fail('源文件无法定位（fail-closed，路径已按仓库根锚定解析）: Core\DeepBase.EventBus.pas');
    Exit;
  end;
  
  SourceCode := TFile.ReadAllText(SourcePath);
  
  // 验证存在事件类型验证相关代码
  Assert.IsTrue(
    SourceCode.Contains('Whitelist') or 
    SourceCode.Contains('AllowedEvents') or
    SourceCode.Contains('ValidateEventType') or
    SourceCode.Contains('IsValidEventType'),
    '代码应该包含事件类型白名单验证机制');
  
  LogTestEnd('Test_EventTypeWhitelist_Exists');
end;

procedure TBug073_EventTypeInjectionTest.Test_MaliciousEventType_IsRejected;
var
  Bus: TEventBus;
  Handler: TUntypedEventHandler;
begin
  LogTestStart('Test_MaliciousEventType_IsRejected');

  // 防线实测点：TEventBus.IsValidEventType（Core/DeepBase.EventBus.pas:1237，public static）
  // 拒绝空串/首尾点/连续点，并对非白名单类型套用「含 system 且含 exec|cmd」黑名单；
  // 强制点在 SubscribeByType（L718），非法类型抛 EArgumentException。
  //
  // 注意黑名单只作用于**非白名单**类型：`TSystem.Exec` 以 'TSystem' 开头会被白名单
  // 提前短路为合法，所以反例必须避开 T 前缀可信类型。

  // 正对照：白名单前缀必须放行，否则「一律拒绝」也能让本用例变绿
  Assert.IsTrue(TEventBus.IsValidEventType('TUser.Created'),
    'T 前缀可信类型必须放行（正对照）');

  // 黑名单反例（system + cmd）
  Assert.IsFalse(TEventBus.IsValidEventType('MyApp.System.Cmd'),
    '含 system+cmd 的非白名单事件类型必须被判非法');
  // 首尾点反例
  Assert.IsFalse(TEventBus.IsValidEventType('Evil.Type.'),
    '以点结尾的事件类型必须被判非法');
  // 连续点反例
  Assert.IsFalse(TEventBus.IsValidEventType('Evil..Type'),
    '含连续点的事件类型必须被判非法');

  // 强制点：不是只有判定函数，订阅入口真的拒绝
  Bus := TEventBus.Create;
  try
    Handler := procedure(const Event: TValue)
    begin
    end;
    Assert.WillRaise(
      procedure
      begin
        Bus.SubscribeByType('MyApp.System.Cmd', Handler);
      end,
      EArgumentException,
      '恶意事件类型必须在 SubscribeByType 入口被拒绝');
  finally
    Bus.Free;
  end;

  LogTestEnd('Test_MaliciousEventType_IsRejected');
end;

initialization
  TDUnitX.RegisterTestFixture(TBug073_EventTypeInjectionTest);

end.
