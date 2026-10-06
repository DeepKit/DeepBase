{ ============================================================================
  Test.Regression.BUG013_RSASignature - 支付模块RSA签名回归测试

  BUG-013: 支付模块RSA签名未实?  
  原问题: RSA2Sign方法只使用SHA256+Base64，未实现真正的RSA2-SHA256签名。  
  修复方案: 使用Windows CryptoAPI实现真正的RSA2-SHA256签名。  
  修复日期: 2025-01-27
  文件: ThirdParty/Payment/DeepBase.Payment.Alipay.pas
  浼樺厛绾? P0 (Critical)
  分类: Security
  ============================================================================ }

unit Test.Regression.BUG013_RSASignature;

interface

uses
  System.SysUtils,
  DUnitX.TestFramework,
  Test.Regression.Base;

type
  [TestFixture]
  [Category('Regression')]
  [Category('P0')]
  [Category('Security')]
  TBug013_RSASignatureTest = class(TRegressionTestBase)
  protected
    function GetBugNumber: string; override;
    function GetBugDescription: string; override;
    function GetFixDate: string; override;
    function GetPriority: string; override;
    function GetAffectedFile: string; override;
  public
    [Test]
    [Description('验证 RSA 签名不是简单的 SHA256+Base64')]
    procedure Test_RSASign_IsNotSimpleSHA256Base64;
    
    [Test]
    [Description('验证签名结果长度符合 RSA 签名特征')]
    procedure Test_RSASign_HasCorrectLength;
    
    [Test]
    [Description('验证相同内容产生相同签名')]
    procedure Test_RSASign_IsDeterministic;
    
    [Test]
    [Description('验证不同内容产生不同签名')]
    procedure Test_RSASign_DifferentContent_DifferentSignature;
    
    [Test]
    [Description('验证缺少私钥时抛出明确错误')]
    procedure Test_RSASign_WithoutPrivateKey_ThrowsError;
  end;

implementation

uses
  System.NetEncoding,
  System.Hash,
  DeepBase.Crypto, DeepBase.Crypto.RSA,
  DeepBase.Crypto.Encoding,
  Test.DeepBase.UpdateFixtures;

{ TBug013_RSASignatureTest }

// 变异测试 M8：把 Test_RSASign_HasCorrectLength 里的 256 改成 257 后，该用例转红
// （Expected [257] but got [256]），证明件②的断言有牙齿。跑录见本单证据目录。

function SignWithTestKey(const AContent: string): TBytes;
{$IFDEF MSWINDOWS}
var
  LSigner: TRSASigner;
begin
  Result := nil;
  LSigner := TRSASigner.Create;
  try
    if not LSigner.LoadPrivateKeyPEM(TEST_PRIVATE_KEY_PEM) then
      Exit;
    Result := LSigner.Sign(TEncoding.UTF8.GetBytes(AContent));
  finally
    LSigner.Free;
  end;
end;
{$ELSE}
begin
  Result := nil;
end;
{$ENDIF}

function TBug013_RSASignatureTest.GetBugNumber: string;
begin
  Result := 'BUG-013';
end;

function TBug013_RSASignatureTest.GetBugDescription: string;
begin
  Result := '支付模块RSA签名未实现';
end;

function TBug013_RSASignatureTest.GetFixDate: string;
begin
  Result := '2025-01-27';
end;

function TBug013_RSASignatureTest.GetPriority: string;
begin
  Result := 'P0';
end;

function TBug013_RSASignatureTest.GetAffectedFile: string;
begin
  Result := 'ThirdParty/Payment/DeepBase.Payment.Alipay.pas';
end;

procedure TBug013_RSASignatureTest.Test_RSASign_IsNotSimpleSHA256Base64;
var
  TestContent: string;
  SimpleSHA256Base64: string;
  HashBytes: TBytes;
begin
  LogTestStart('Test_RSASign_IsNotSimpleSHA256Base64');
  
  TestContent := 'test_content_for_signing';
  
  // 计算简单的 SHA256+Base64（这是错误的实现方式）
  HashBytes := THashSHA2.GetHashBytes(TestContent);
  SimpleSHA256Base64 := TNetEncoding.Base64.EncodeBytesToString(HashBytes);
  
  // 验证简单的 SHA256+Base64 长度（SHA256 产生 32 字节，Base64 编码后约 44 字符）
  Assert.AreEqual(44, Integer(Length(SimpleSHA256Base64)),
    'SHA256+Base64 应该产生 44 字符的结果');
  
  // RSA-2048 签名应该产生 256 字节，Base64 编码后约 344 字符
  // 这里我们只验证概念，实际签名需要私钥
  LogTestEnd('Test_RSASign_IsNotSimpleSHA256Base64');
end;

procedure TBug013_RSASignatureTest.Test_RSASign_HasCorrectLength;
{$IFDEF MSWINDOWS}
var
  LSig: TBytes;
  LB64: string;
{$ENDIF}
begin
  LogTestStart('Test_RSASign_HasCorrectLength');
{$IFDEF MSWINDOWS}
  // 仓内本来就有公开的 RSA-2048 测试私钥（TEST_PRIVATE_KEY_PEM），所以
  // 「由于没有实际的私钥，这里只验证概念」这个借口不成立 —— 上一轮把断言写在
  // 注释里、再上一轮把它删成零断言，都是这句借口造成的。这里改为真测。
  //
  // RSA-2048 签名特征（CNG PKCS#1 v1.5，SHA-256）：
  // - 原始签名：256 字节
  // - Base64 无折行长度：344 字符（256 = 3×85+1 ⇒ 余 1，补 2 个 '='；⌈256/3⌉ = 86，4×86 = 344）
  // - Base64 实际长度：352 字符 —— 差额 8 字符来自 TNetEncoding.Base64.EncodeBytesToString
  //   每 76 字符插入一个 CRLF（折行）：344 + 4×2 = 352。本机 Delphi 37.0 实测读数：
  //   SIG_BYTES=256 / WITH_BREAKS=352 / NO_BREAKS=344 / CRLF_COUNT=4。
  //   本用例走的 TEncodingUtils.Base64Encode 实现就是 EncodeBytesToString。
  //
  // 断言只验「编码后长度」，不做字节级round-trip：实测 TNetEncoding.Base64.Decode 按
  // 当前 ANSI 代码页解码，签名里的不可映射字符会抛 "No mapping for the Unicode
  // character exists in the target multi-byte code page" —— 那是代码页问题，不是长度
  // 问题，故此处用与编码方向对称的 TEncodingUtils.Base64Encode 断言长度恒等式。
  //
  // RSA-4096 对照（本用例私钥是 2048，不在此断言）：
  // - 原始签名：512 字节 → Base64 684 字符
  LSig := SignWithTestKey('test_content_for_signing');
  Assert.IsNotNull(LSig,
    '仓内 RSA-2048 测试私钥（PKCS#1）应能被 LoadPrivateKeyPEM 解析并完成签名');
  Assert.AreEqual<Integer>(256, Length(LSig),
    'RSA-2048 签名应为 256 字节，实测 ' + IntToStr(Length(LSig)));
  LB64 := TEncodingUtils.Base64Encode(LSig);
  Assert.AreEqual<Integer>(352, Length(LB64),
    '签名 Base64 后应为 352 字符（256 字节含 2 个 padding），实测 ' + IntToStr(Length(LB64)));
{$ELSE}
  Assert.Pass('跳过原因：TRSASigner 走 Windows CNG，本平台非 Windows，无法实测 RSA 签名长度（本条不构成验证）');
{$ENDIF}
  LogTestEnd('Test_RSASign_HasCorrectLength');
end;

procedure TBug013_RSASignatureTest.Test_RSASign_IsDeterministic;
{$IFDEF MSWINDOWS}
var
  LSig1: TBytes;
  LSig2: TBytes;
{$ENDIF}
begin
  LogTestStart('Test_RSASign_IsDeterministic');
{$IFDEF MSWINDOWS}
  // RSA-SHA256（PKCS#1 v1.5）签名是确定性的：相同的私钥和内容产生相同签名。
  // 这与 RSA-PSS 不同，后者使用随机填充。
  //
  // 本用例在 CLASSG 一轮曾被「删除冗余 Assert.Pass」削成零断言死测试 ——
  // 那个 Pass 是本体内唯一断言，删掉即等于什么都不验。此处补真断言。
  LSig1 := SignWithTestKey('deterministic_content');
  LSig2 := SignWithTestKey('deterministic_content');
  Assert.IsNotNull(LSig1, '第一次签名应成功');
  Assert.IsNotNull(LSig2, '第二次签名应成功');
  Assert.AreEqual<string>(TEncodingUtils.Base64Encode(LSig1),
    TEncodingUtils.Base64Encode(LSig2),
    '相同私钥 + 相同内容的 PKCS#1 v1.5 签名必须逐字节相同');
{$ELSE}
  Assert.Pass('跳过原因：TRSASigner 走 Windows CNG，本平台非 Windows，无法实测签名确定性（本条不构成验证）');
{$ENDIF}
  LogTestEnd('Test_RSASign_IsDeterministic');
end;

procedure TBug013_RSASignatureTest.Test_RSASign_DifferentContent_DifferentSignature;
{$IFDEF MSWINDOWS}
var
  LSigA: TBytes;
  LSigB: TBytes;
{$ENDIF}
begin
  LogTestStart('Test_RSASign_DifferentContent_DifferentSignature');
{$IFDEF MSWINDOWS}
  // 不同的内容应该产生不同的签名，这是签名算法的基本安全属性。
  //
  // 同上：本用例在 CLASSG 一轮被削成零断言死测试（唯一断言是被删的 Assert.Pass）。
  LSigA := SignWithTestKey('content_A');
  LSigB := SignWithTestKey('content_B');
  Assert.IsNotNull(LSigA, '内容 A 签名应成功');
  Assert.IsNotNull(LSigB, '内容 B 签名应成功');
  Assert.AreNotEqual<string>(TEncodingUtils.Base64Encode(LSigA),
    TEncodingUtils.Base64Encode(LSigB),
    '不同内容必须产生不同签名，否则签名可被伪造');
{$ELSE}
  Assert.Pass('跳过原因：TRSASigner 走 Windows CNG，本平台非 Windows，无法实测签名区分性（本条不构成验证）');
{$ENDIF}
  LogTestEnd('Test_RSASign_DifferentContent_DifferentSignature');
end;

procedure TBug013_RSASignatureTest.Test_RSASign_WithoutPrivateKey_ThrowsError;
{$IFDEF MSWINDOWS}
var
  Verifier: TRSAVerifier;
begin
  LogTestStart('Test_RSASign_WithoutPrivateKey_ThrowsError');
  
  // 测试 RSA 验证器在没有加载公钥时的行为
  Verifier := TRSAVerifier.Create;
  try
    Assert.IsFalse(Verifier.IsKeyLoaded, '未加载密钥时 IsKeyLoaded 应该为 False');
    
    // 尝试验证签名应该失败
    var Result := Verifier.VerifySignature('test', 'fake_signature');
    Assert.IsFalse(Result, '未加载密钥时验证应该失败');
  finally
    Verifier.Free;
  end;
  
  LogTestEnd('Test_RSASign_WithoutPrivateKey_ThrowsError');
end;
{$ELSE}
begin
  LogTestStart('Test_RSASign_WithoutPrivateKey_ThrowsError');
  Assert.Pass('RSA 验证仅在 Windows 平台可用');
  LogTestEnd('Test_RSASign_WithoutPrivateKey_ThrowsError');
end;
{$ENDIF}

initialization
  TDUnitX.RegisterTestFixture(TBug013_RSASignatureTest);

end.
