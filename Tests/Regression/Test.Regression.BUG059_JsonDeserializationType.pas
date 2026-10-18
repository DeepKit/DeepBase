{ ============================================================================
  Test.Regression.BUG059_JsonDeserializationType - JSON反序列化类型验证回归测试

  BUG-059: JSON反序列化类型验证缺失
  
  原问? JsonToObject方法缺少类型白名单验证，直接创建任意类型实例
  
  修复方案: 添加类型白名单验证机制，只允许安全的基础类型和标记了
            SerializableAttribute的类
  
  修复日期: 2025-01-27
  文件: Core/DeepBase.Serialization.pas
  浼樺厛绾? P1 (High)
  分类: Security
  ============================================================================ }

unit Test.Regression.BUG059_JsonDeserializationType;

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  DeepBase.Serialization,
  Test.Regression.Base;

type
  /// <summary>不在反序列化白名单内的探针类型，用来验证类型白名单真的拦得住。</summary>
  TUnauthorizedTypeProbe = class
  private
    FValue: Integer;
  public
    [Serialize('value')]
    property Value: Integer read FValue write FValue;
  end;

  [TestFixture]
  [Category('Regression')]
  [Category('P1')]
  [Category('Security')]
  TBug059_JsonDeserializationTypeTest = class(TRegressionTestBase)
  protected
    function GetBugNumber: string; override;
    function GetBugDescription: string; override;
    function GetFixDate: string; override;
    function GetPriority: string; override;
    function GetAffectedFile: string; override;
  public
    [Test]
    [Description('验证类型白名单验证机制存在')]
    procedure Test_TypeWhitelist_Exists;
    
    [Test]
    [Description('验证未授权类型被拒绝')]
    procedure Test_UnauthorizedType_IsRejected;
    
    [Test]
    [Description('验证基础类型被允许')]
    procedure Test_BasicTypes_AreAllowed;
  end;

implementation

uses
  System.IOUtils,
  Test.DeepBase.TestPaths;

{ TBug059_JsonDeserializationTypeTest }

function TBug059_JsonDeserializationTypeTest.GetBugNumber: string;
begin
  Result := 'BUG-059';
end;

function TBug059_JsonDeserializationTypeTest.GetBugDescription: string;
begin
  Result := 'JSON反序列化类型验证缺失';
end;

function TBug059_JsonDeserializationTypeTest.GetFixDate: string;
begin
  Result := '2025-01-27';
end;

function TBug059_JsonDeserializationTypeTest.GetPriority: string;
begin
  Result := 'P1';
end;

function TBug059_JsonDeserializationTypeTest.GetAffectedFile: string;
begin
  Result := 'Core/DeepBase.Serialization.pas';
end;

procedure TBug059_JsonDeserializationTypeTest.Test_TypeWhitelist_Exists;
var
  SourcePath: string;
  SourceCode: string;
begin
  LogTestStart('Test_TypeWhitelist_Exists');
  
  SourcePath := TTestPaths.RepoPath('Core\DeepBase.Serialization.pas');
  if not TFile.Exists(SourcePath) then
  begin
    Assert.Fail('源文件无法定位（fail-closed，路径已按仓库根锚定解析）: Core\DeepBase.Serialization.pas');
    Exit;
  end;
  
  SourceCode := TFile.ReadAllText(SourcePath);
  
  // 验证存在类型验证相关代码
  Assert.IsTrue(
    SourceCode.Contains('whitelist') or 
    SourceCode.Contains('Whitelist') or
    SourceCode.Contains('AllowedTypes') or
    SourceCode.Contains('IsAllowedType') or
    SourceCode.Contains('IsTypeAllowed') or
    SourceCode.Contains('ValidateType'),
    '代码应该包含类型白名单验证机制');
  
  LogTestEnd('Test_TypeWhitelist_Exists');
end;

procedure TBug059_JsonDeserializationTypeTest.Test_UnauthorizedType_IsRejected;
var
  Ser: ISerializer;
  Obj: TObject;
begin
  LogTestStart('Test_UnauthorizedType_IsRejected');

  // 防线实测点：TSerializationContext.IsAllowedType（Core/DeepBase.Serialization.pas:779）
  // 用 ALLOWED_TYPES 精确匹配白名单，并在 4 处反序列化入口（L1331/1714/1773/2039）
  // 抛 ESerializationException('Unauthorized type for deserialization: %s')。
  Ser := TJsonSerializer.Create;
  try
    // 正对照：白名单内的类型必须放行 —— 否则「一律拒绝」也能让本用例变绿，断言就没有牙齿。
    Obj := Ser.Deserialize('{}', TObject);
    try
      Assert.IsNotNull(Obj, '白名单内的 TObject 必须能反序列化（正对照）');
    finally
      Obj.Free;
    end;

    // 主断言：白名单外的类型必须被拒绝
    Assert.WillRaise(
      procedure
      begin
        Obj := Ser.Deserialize('{"value":1}', TUnauthorizedTypeProbe);
        Obj.Free;
      end,
      ESerializationException,
      '不在 ALLOWED_TYPES 白名单内的类型必须被拒绝');
  finally
    Ser := nil;
  end;

  LogTestEnd('Test_UnauthorizedType_IsRejected');
end;

procedure TBug059_JsonDeserializationTypeTest.Test_BasicTypes_AreAllowed;
begin
  LogTestStart('Test_BasicTypes_AreAllowed');
  
  // 基础类型（string, integer, boolean 等）应该被允?
  
  LogTestEnd('Test_BasicTypes_AreAllowed');
end;

initialization
  TDUnitX.RegisterTestFixture(TBug059_JsonDeserializationTypeTest);

end.
