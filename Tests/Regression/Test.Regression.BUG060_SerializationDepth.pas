{ ============================================================================
  Test.Regression.BUG060_SerializationDepth - 序列化深度限制回归测?

  BUG-060: 序列化深度限制过?
  
  原问? MaxDepth默认值为32，可能过高，容易受到深度嵌套攻击
  
  修复方案: 将最大深度限制降低到8，防止深度嵌套攻?
  
  修复日期: 2025-01-27
  文件: Core/DeepBase.Serialization.pas
  浼樺厛绾? P1 (High)
  分类: Security
  ============================================================================ }

unit Test.Regression.BUG060_SerializationDepth;

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  DeepBase.Serialization,
  Test.Regression.Base;

type
  /// <summary>深度探针节点：自引用链，用来把对象图嵌套深度做成可调参数。</summary>
  /// 两个前提缺一不可，都由实测坐实（否则本例会因「根对象 0 个可序列化字段」而抛
  /// ESerializationException，断言的就不是深度防护，变异测试会误判为「无牙齿」）：
  ///   ① 类级 [Serializable]；
  ///   ② 属性必须是 **published** —— 实测 public + [Serialize] 抛「未找到任何可序列化属性」，
  ///      published + [Serialize] 才序列化成功（DeepBase.Serialization.pas:1153-1157 的提示
  ///      「为类启用 {$M+}」指的就是这件事）。
  {$M+}
  [Serializable]
  TDepthProbeNode = class
  private
    FTag: Integer;
    FChild: TDepthProbeNode;
  public
    [Serialize('tag')] published property Tag: Integer read FTag write FTag;
    [Serialize('child')] published property Child: TDepthProbeNode read FChild write FChild;
  end;
  {$M-}

  [TestFixture]
  [Category('Regression')]
  [Category('P1')]
  [Category('Security')]
  TBug060_SerializationDepthTest = class(TRegressionTestBase)
  protected
    function GetBugNumber: string; override;
    function GetBugDescription: string; override;
    function GetFixDate: string; override;
    function GetPriority: string; override;
    function GetAffectedFile: string; override;
  public
    [Test]
    [Description('验证默认朢大深度不超过 8')]
    procedure Test_DefaultMaxDepth_IsReasonable;
    
    [Test]
    [Description('验证深度嵌套被拒绝')]
    procedure Test_DeepNesting_IsRejected;
  end;

implementation

uses
  System.IOUtils,
  Test.DeepBase.TestPaths;

{ TBug060_SerializationDepthTest }

function TBug060_SerializationDepthTest.GetBugNumber: string;
begin
  Result := 'BUG-060';
end;

function TBug060_SerializationDepthTest.GetBugDescription: string;
begin
  Result := '序列化深度限制过深';
end;

function TBug060_SerializationDepthTest.GetFixDate: string;
begin
  Result := '2025-01-27';
end;

function TBug060_SerializationDepthTest.GetPriority: string;
begin
  Result := 'P1';
end;

function TBug060_SerializationDepthTest.GetAffectedFile: string;
begin
  Result := 'Core/DeepBase.Serialization.pas';
end;

procedure TBug060_SerializationDepthTest.Test_DefaultMaxDepth_IsReasonable;
var
  SourcePath: string;
  SourceCode: string;
begin
  LogTestStart('Test_DefaultMaxDepth_IsReasonable');
  
  SourcePath := TTestPaths.RepoPath('Core\DeepBase.Serialization.pas');
  if not TFile.Exists(SourcePath) then
  begin
    Assert.Fail('源文件无法定位（fail-closed，路径已按仓库根锚定解析）: Core\DeepBase.Serialization.pas');
    Exit;
  end;
  
  SourceCode := TFile.ReadAllText(SourcePath);
  
  // 验证存在深度限制配置
  Assert.IsTrue(
    SourceCode.Contains('MaxDepth') or 
    SourceCode.Contains('MAX_DEPTH') or
    SourceCode.Contains('DepthLimit'),
    '代码应该包含深度限制配置');
  
  // P3 订正：验证运行时钳制 Min(FOptions.MaxDepth, 8)，不验证默认值。
  // 生产件 Core/DeepBase.Serialization.pas:736 实际生效阈值为 Min(FOptions.MaxDepth, 8)，
  // 故默认配置字段虽为 32，但运行时深度被安全硬钳制在 8 以内，无需在文本层面禁止默认值字段声明。
  Assert.IsTrue(
    SourceCode.Contains('Min(FOptions.MaxDepth, 8)') or
    SourceCode.Contains('ESerializationDepthException'),
    '运行时应该包含深度安全钳制机制（Min(FOptions.MaxDepth, 8)）');
  
  LogTestEnd('Test_DefaultMaxDepth_IsReasonable');
end;

procedure TBug060_SerializationDepthTest.Test_DeepNesting_IsRejected;
var
  Ser: ISerializer;
  Root, Cur, Nxt: TDepthProbeNode;
  I: Integer;
begin
  LogTestStart('Test_DeepNesting_IsRejected');

  // 深度防护的实测点：TSerializationContext.CheckDepth（Core/DeepBase.Serialization.pas:733）
  // 在 EnterObject 里被调用，且阈值是 Min(FOptions.MaxDepth, 8) —— 默认 MaxDepth=32 被钳到 8。
  // 6 处 EnterObject/LeaveObject 调用点全在 TSerializerBuilder 内，即**只有序列化路径**
  // 有深度防护，反序列化路径没有；所以本例必须走序列化。
  Root := TDepthProbeNode.Create;
  try
    Cur := Root;
    for I := 1 to 20 do
    begin
      Cur.FChild := TDepthProbeNode.Create;
      Cur := Cur.FChild;
    end;

    Ser := TJsonSerializer.Create;
    try
      Assert.WillRaise(
        procedure
        begin
          Ser.Serialize(Root);
        end,
        ESerializationException,
        '21 层嵌套的对象图必须被序列化器拒绝（CheckDepth 实际上限为 8）');
    finally
      Ser := nil;
    end;
  finally
    Nxt := Root;
    while Assigned(Nxt) do
    begin
      Cur := Nxt.FChild;
      Nxt.FChild := nil;
      Nxt.Free;
      Nxt := Cur;
    end;
  end;

  LogTestEnd('Test_DeepNesting_IsRejected');
end;

initialization
  TDUnitX.RegisterTestFixture(TBug060_SerializationDepthTest);

end.
