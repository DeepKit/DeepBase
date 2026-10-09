{ ============================================================================
  Test.SeedTool - SeedTool 工具单元测试

  测试覆盖:
    - TBasicProtection: 加密解密、HMAC、哈?    - TAntiTamperPackage: 防篡改数据包
  ============================================================================ }

unit Test.SeedTool;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Hash,
  DUnitX.TestFramework;

type
  // ============================================================================
  // TBasicProtection Tests
  // ============================================================================

  [TestFixture]
  TBasicProtectionTests = class
  public
    [Test]
    procedure Test_EncryptDecrypt_String;

    [Test]
    procedure Test_EncryptDecrypt_CustomPassword;

    [Test]
    procedure Test_EncryptDecrypt_Empty;

    [Test]
    procedure Test_EncryptDecrypt_Unicode;

    [Test]
    procedure Test_EncryptDecrypt_LongString;

    [Test]
    procedure Test_EncryptDecrypt_Binary;

    [Test]
    procedure Test_CalculateHMAC;

    [Test]
    procedure Test_VerifyDataIntegrity_Valid;

    [Test]
    procedure Test_VerifyDataIntegrity_Invalid;

    [Test]
    procedure Test_CalculateDataHash;

    [Test]
    procedure Test_CalculateDataHash_Consistency;

    [Test]
    procedure Test_CalculateFileHash;

    [Test]
    procedure Test_Encrypted_Different_Each_Time;
  end;

  // ============================================================================
  // TAntiTamperPackage Tests
  // ============================================================================

  [TestFixture]
  TAntiTamperPackageTests = class
  private
    FPlain: TBytes;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    // 以下 5 条按 ORPHANFIX §八-二 裁定重写：原用例按「Create + 实例方法」形状调用
    // SetData / SaveToFile / LoadFromFile / GetData / Timestamp / IsValid —— 这六个成员
    // 在 SeedTool 史上从不存在（主控 git log -S 复算），是测试自始虚构的产品能力。
    // 裁定：改测试、禁止给制品加成员；「建包 → 存盘 → 篡改 → 检出」的意图改由
    // EncryptImageData / DecryptImageData / CalculateSHA256 / VerifyImageIntegrity
    // （制品的无依赖层，Tools/SeedTool/uAntiTamperPackage.pas:65-103）承载。
    [Test]
    procedure Test_EncryptImageData_ProducesCiphertext;

    [Test]
    procedure Test_DecryptImageData_RoundTripsPlaintext;

    [Test]
    procedure Test_CalculateSHA256_StableAndSensitive;

    [Test]
    procedure Test_VerifyImageIntegrity_AcceptsIntactAndRejectsTampered;

    [Test]
    procedure Test_TamperedCiphertext_NotRestoredAndFailsIntegrity;
  end;

implementation

uses
  uBasicProtection,
  uAntiTamperPackage;

{ TBasicProtectionTests }

procedure TBasicProtectionTests.Test_EncryptDecrypt_String;
var
  Original, Encrypted, Decrypted: string;
begin
  Original := 'Hello World!';
  Encrypted := TBasicProtection.EncryptSensitiveData(Original);
  Decrypted := TBasicProtection.DecryptSensitiveData(Encrypted);

  Assert.AreNotEqual(Original, Encrypted);
  Assert.AreEqual(Original, Decrypted);
end;

procedure TBasicProtectionTests.Test_EncryptDecrypt_CustomPassword;
var
  Original, Encrypted, Decrypted: string;
begin
  Original := 'Secret Data';
  Encrypted := TBasicProtection.EncryptSensitiveData(Original, 'MyCustomPassword123');
  Decrypted := TBasicProtection.DecryptSensitiveData(Encrypted, 'MyCustomPassword123');

  Assert.AreEqual(Original, Decrypted);
end;

procedure TBasicProtectionTests.Test_EncryptDecrypt_Empty;
var
  Encrypted, Decrypted: string;
begin
  Encrypted := TBasicProtection.EncryptSensitiveData('');
  Decrypted := TBasicProtection.DecryptSensitiveData(Encrypted);

  Assert.AreEqual('', Decrypted);
end;

procedure TBasicProtectionTests.Test_EncryptDecrypt_Unicode;
var
  Original, Encrypted, Decrypted: string;
begin
  Original := '中文测试 日本語頃滉淡鞏?馃帀';
  Encrypted := TBasicProtection.EncryptSensitiveData(Original);
  Decrypted := TBasicProtection.DecryptSensitiveData(Encrypted);

  Assert.AreEqual(Original, Decrypted);
end;

procedure TBasicProtectionTests.Test_EncryptDecrypt_LongString;
var
  Original, Encrypted, Decrypted: string;
  I: Integer;
begin
  // 生成 10KB 测试数据
  Original := '';
  for I := 1 to 1000 do
    Original := Original + 'TestData_' + IntToStr(I) + '_';

  Encrypted := TBasicProtection.EncryptSensitiveData(Original);
  Decrypted := TBasicProtection.DecryptSensitiveData(Encrypted);

  Assert.AreEqual(Original, Decrypted);
end;

procedure TBasicProtectionTests.Test_EncryptDecrypt_Binary;
var
  Original, Encrypted, Decrypted: TBytes;
  I: Integer;
begin
  SetLength(Original, 256);
  for I := 0 to 255 do
    Original[I] := Byte(I);

  Encrypted := TBasicProtection.EncryptBinaryData(Original);
  Decrypted := TBasicProtection.DecryptBinaryData(Encrypted);

  Assert.AreEqual(Length(Original), Length(Decrypted));
  for I := 0 to High(Original) do
    Assert.AreEqual(Original[I], Decrypted[I]);
end;

procedure TBasicProtectionTests.Test_CalculateHMAC;
var
  Data, HMAC: string;
begin
  Data := 'Test data for HMAC';
  HMAC := TBasicProtection.CalculateHMAC(Data);

  Assert.IsNotEmpty(HMAC);
  Assert.AreEqual(64, Integer(Length(HMAC)));  // SHA-256 produces 64 hex chars
end;

procedure TBasicProtectionTests.Test_VerifyDataIntegrity_Valid;
var
  Data, HMAC: string;
begin
  Data := 'Original data';
  HMAC := TBasicProtection.CalculateHMAC(Data);

  Assert.IsTrue(TBasicProtection.VerifyDataIntegrity(Data, HMAC));
end;

procedure TBasicProtectionTests.Test_VerifyDataIntegrity_Invalid;
var
  Data, HMAC: string;
begin
  Data := 'Original data';
  HMAC := TBasicProtection.CalculateHMAC(Data);

  // 修改数据后，用原数据的 HMAC 校验必须失败。
  // 改前这条断言整行躺在 `//` 注释里（真断言数 = 0），是**存量**零断言用例，
  // 由 ORPHANFIX 验收判据 D5 派生成本条收口项。制品侧
  // `TBasicProtection.VerifyDataIntegrity` 是 `SameText(CalculateHMAC(AData, APassword), AHMAC)`
  // （Tools/SeedTool/uBasicProtection.pas:471-474），对被改过的数据必然为 False，
  // 与正对照 Test_VerifyDataIntegrity_Valid 构成一对可判定的正/负对照。
  Assert.IsFalse(TBasicProtection.VerifyDataIntegrity('Modified data', HMAC),
    'VerifyDataIntegrity 用原数据的 HMAC 校验被改过的数据，必须返回 False');
end;

procedure TBasicProtectionTests.Test_CalculateDataHash;
var
  Data: TBytes;
  Hash: string;
begin
  Data := TEncoding.UTF8.GetBytes('Test data');
  Hash := TBasicProtection.CalculateDataHash(Data);

  Assert.IsNotEmpty(Hash);
  Assert.AreEqual(64, Integer(Length(Hash)));  // SHA-256
end;

procedure TBasicProtectionTests.Test_CalculateDataHash_Consistency;
var
  Data: TBytes;
  Hash1, Hash2: string;
begin
  Data := TEncoding.UTF8.GetBytes('Consistent data');
  Hash1 := TBasicProtection.CalculateDataHash(Data);
  Hash2 := TBasicProtection.CalculateDataHash(Data);

  Assert.AreEqual(Hash1, Hash2);
end;

procedure TBasicProtectionTests.Test_CalculateFileHash;
var
  FileName, Hash: string;
begin
  FileName := TPath.Combine(TPath.GetTempPath, 'test_hash_' + FormatDateTime('hhnnsszzz', Now) + '.tmp');
  try
    TFile.WriteAllText(FileName, 'File content for hashing');
    Hash := TBasicProtection.CalculateFileHash(FileName);

    Assert.IsNotEmpty(Hash);
    Assert.AreEqual(64, Integer(Length(Hash)));
  finally
    if TFile.Exists(FileName) then
      TFile.Delete(FileName);
  end;
end;

procedure TBasicProtectionTests.Test_Encrypted_Different_Each_Time;
var
  Original, Encrypted1, Encrypted2: string;
begin
  Original := 'Same input data';
  Encrypted1 := TBasicProtection.EncryptSensitiveData(Original);
  Encrypted2 := TBasicProtection.EncryptSensitiveData(Original);

  // 由于随机 IV，每次加密结果应该不同。
  // CLASSG-R 尺子站：改前这两行是 `// 由于随机 IV，每次加密结果应该不?  Assert.AreNotEqual(...)`
  // —— 早期 encoding 损伤把换行吃掉、断言整行落进注释，于是 Encrypted1 赋值后从未被读取
  // （尺子 v7 剥掉行尾 `// 解密后的数据应和原数据相同` 后才暴露）。此处复原成真断言。
  Assert.AreNotEqual<string>(Encrypted1, Encrypted2);

  // 但两个都应该能正确解密。
  Assert.AreEqual<string>(Original, TBasicProtection.DecryptSensitiveData(Encrypted1));
  Assert.AreEqual<string>(Original, TBasicProtection.DecryptSensitiveData(Encrypted2));
end;

{ TAntiTamperPackageTests }

/// <summary>两个字节序列是否逐字节相等。</summary>
function BytesEqual(const A, B: TBytes): Boolean;
var
  I: Integer;
begin
  if Length(A) <> Length(B) then
    Exit(False);
  for I := 0 to High(A) do
    if A[I] <> B[I] then
      Exit(False);
  Result := True;
end;

procedure TAntiTamperPackageTests.Setup;
var
  Cfg: TAntiTamperConfig;
  I: Integer;
begin
  // EncryptImageData / DecryptImageData 未初始化会 raise EAntiTamperException
  // （Tools/SeedTool/uAntiTamperPackage.pas:257/:278），所以每次 Setup 都要 Initialize。
  Cfg := TAntiTamperPackage.GetDefaultConfig;
  // 默认 EnableLogging=True 会往 CWD 写 antitamper_debug.log（uAntiTamperPackage.pas:130-148），
  // 测试进程 CWD 是 Tests/ ⇒ 会在仓里落一个日志文件。关掉它。
  Cfg.EnableLogging := False;
  TAntiTamperPackage.Initialize(Cfg);

  SetLength(FPlain, 64);
  for I := 0 to High(FPlain) do
    FPlain[I] := Byte(I * 3 + 7);
end;

procedure TAntiTamperPackageTests.TearDown;
begin
  SetLength(FPlain, 0);
end;

procedure TAntiTamperPackageTests.Test_EncryptImageData_ProducesCiphertext;
var
  LCipher: TBytes;
begin
  LCipher := TAntiTamperPackage.EncryptImageData(FPlain);

  Assert.IsFalse(BytesEqual(LCipher, FPlain), '密文不得等于明文');
  Assert.IsTrue(Length(LCipher) > Length(FPlain),
    Format('密文应长于明文（AES-256 + 填充），实测 plain=%d cipher=%d',
      [Length(FPlain), Length(LCipher)]));
end;

procedure TAntiTamperPackageTests.Test_DecryptImageData_RoundTripsPlaintext;
var
  LCipher, LPlain: TBytes;
  I: Integer;
begin
  LCipher := TAntiTamperPackage.EncryptImageData(FPlain);
  LPlain := TAntiTamperPackage.DecryptImageData(LCipher);

  Assert.AreEqual(Length(FPlain), Length(LPlain), '往返后长度应一致');
  Assert.IsTrue(BytesEqual(LPlain, FPlain), '往返后应逐字节还原原数据');
  for I := 0 to High(FPlain) do
    Assert.AreEqual(FPlain[I], LPlain[I],
      Format('第 %d 字节不一致：期望 %d 实测 %d', [I, FPlain[I], LPlain[I]]));
end;

procedure TAntiTamperPackageTests.Test_CalculateSHA256_StableAndSensitive;
var
  LHash1, LHash2, LHashTampered: string;
  LTampered: TBytes;
begin
  LHash1 := TAntiTamperPackage.CalculateSHA256(FPlain);
  LHash2 := TAntiTamperPackage.CalculateSHA256(FPlain);
  LTampered := Copy(FPlain, 0, Length(FPlain));
  LTampered[10] := Byte(LTampered[10] xor $FF);
  LHashTampered := TAntiTamperPackage.CalculateSHA256(LTampered);

  Assert.AreEqual(64, Length(LHash1), 'SHA-256 十六进制长度应为 64，实测 ' + IntToStr(Length(LHash1)));
  Assert.AreEqual(LHash1, LHash2, '同一份数据的哈希必须稳定');
  Assert.AreNotEqual(LHash1, LHashTampered, '改一个字节，哈希必须变');
end;

procedure TAntiTamperPackageTests.Test_VerifyImageIntegrity_AcceptsIntactAndRejectsTampered;
var
  LHash: string;
  LTampered: TBytes;
begin
  LHash := TAntiTamperPackage.CalculateSHA256(FPlain);
  LTampered := Copy(FPlain, 0, Length(FPlain));
  LTampered[0] := Byte(LTampered[0] xor $FF);

  Assert.IsTrue(TAntiTamperPackage.VerifyImageIntegrity(FPlain, LHash),
    '未篡改的数据 + 正确哈希，校验应通过');
  Assert.IsFalse(TAntiTamperPackage.VerifyImageIntegrity(LTampered, LHash),
    '篡改一个字节后 + 原哈希，校验必须拒绝');
end;

procedure TAntiTamperPackageTests.Test_TamperedCiphertext_NotRestoredAndFailsIntegrity;
var
  LCipher, LTamperedCipher, LRestored: TBytes;
  LHash: string;
begin
  LHash := TAntiTamperPackage.CalculateSHA256(FPlain);
  LCipher := TAntiTamperPackage.EncryptImageData(FPlain);
  LTamperedCipher := Copy(LCipher, 0, Length(LCipher));
  LTamperedCipher[10] := Byte(LTamperedCipher[10] xor $FF);

  // 实测（仓外探针，固定输入）：被篡改的密文解密**不抛异常**，返回与原值不同的字节，
  // 且完整性校验返 False。若将来实现改成抛异常，本行会 Error 并把该行为变化暴露出来——
  // 那正是需要人看一眼的信号，故不做兜底、不写「抛异常也算通过」那种恒真断言。
  LRestored := TAntiTamperPackage.DecryptImageData(LTamperedCipher);
  Assert.IsFalse(BytesEqual(LRestored, FPlain),
    '篡改密文后解密不得还原出原数据');
  Assert.IsFalse(TAntiTamperPackage.VerifyImageIntegrity(LRestored, LHash),
    '篡改密文解密出的数据必须通不过原哈希的完整性校验');
end;


initialization
  TDUnitX.RegisterTestFixture(TBasicProtectionTests);
  TDUnitX.RegisterTestFixture(TAntiTamperPackageTests);

end.
