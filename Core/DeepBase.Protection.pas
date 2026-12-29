unit DeepBase.Protection;

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.Hash, System.NetEncoding,
  System.IOUtils, System.AnsiStrings, System.DateUtils, System.Math,
  DeepBase.Logging, DeepBase.Exceptions, DeepBase.Crypto.Platform;

const
  BASIC_PROTECTION_GCM_TEXT_PREFIX = 'UBG1|';
  BASIC_PROTECTION_GCM_MAGIC: array[0..3] of Byte = ($55, $42, $47, $31); // UBG1
  BASIC_PROTECTION_GCM_NONCE_SIZE = 12;
  BASIC_PROTECTION_GCM_TAG_SIZE = 16;
  BASIC_PROTECTION_GCM_HEADER_SIZE = 4 + BASIC_PROTECTION_GCM_NONCE_SIZE + BASIC_PROTECTION_GCM_TAG_SIZE;

  // PBKDF2-derived GCM payload (CORE-R2-005).
  // Layout: Magic(4) + Salt(16) + Nonce(12) + Tag(16) + CipherText
  BASIC_PROTECTION_PBKDF2_MAGIC: array[0..3] of Byte = ($55, $42, $47, $32); // UBG2
  BASIC_PROTECTION_PBKDF2_SALT_SIZE = 16;
  BASIC_PROTECTION_PBKDF2_ITERATIONS = 100000;  // NIST SP 800-132 minimum (2023)
  BASIC_PROTECTION_PBKDF2_NONCE_SIZE = BASIC_PROTECTION_GCM_NONCE_SIZE;
  BASIC_PROTECTION_PBKDF2_TAG_SIZE = BASIC_PROTECTION_GCM_TAG_SIZE;
  BASIC_PROTECTION_PBKDF2_HEADER_SIZE = 4 + BASIC_PROTECTION_PBKDF2_SALT_SIZE +
    BASIC_PROTECTION_PBKDF2_NONCE_SIZE + BASIC_PROTECTION_PBKDF2_TAG_SIZE;
  // Text prefix for password-based PBKDF2 encryption (EncryptSensitiveData)
  BASIC_PROTECTION_PBKDF2_TEXT_PREFIX = 'UBP1|';

type
  TBasicProtection = class
  private
    class function GenerateRandomBytes(ALength: Integer): TBytes; static;
    class function DeriveLegacyUbg1Key(const APassword: string): TBytes; static;
    class function IsGcmPayload(const AData: TBytes): Boolean; static;
    class function DecryptGcmBytes(const AEncryptedData: TBytes; const APassword: string): TBytes; static;
    class function DecryptCbcBytes(const AEncryptedData: TBytes; const APassword: string): TBytes; static;
    class function BytesToHex(const ABytes: TBytes): string; static;
    class function HexToBytes(const AHex: string): TBytes; static;
    class function UnpadData(const AData: TBytes): TBytes; static;
    class function CalculateHMACBinary(const AData: TBytes; const AKey: TBytes): TBytes; static;
    /// <summary>
    ///   PBKDF2-HMAC-SHA256 key derivation (RFC 2898).
    ///   Use for new encryption code paths. Successor of the single-SHA-256
    ///   UBG1 legacy derivation (DeriveLegacyUbg1Key) with iteration hardening
    ///   that resists brute-force and dictionary attacks.
    /// </summary>
    /// <param name="APassword">Password string (UTF-8 encoded internally).</param>
    /// <param name="ASalt">Random salt; 16 bytes recommended. Must be unique per derivation.</param>
    /// <param name="AIterations">Iteration count. Minimum 100000 (NIST 2023).</param>
    /// <returns>32-byte (256-bit) derived key suitable for AES-256.</returns>
    class function DeriveAes256KeyPBKDF2(const APassword: string;
      const ASalt: TBytes; AIterations: Integer): TBytes; static;
    class function IsPbkdf2Payload(const AData: TBytes): Boolean; static;
    class function EncryptGcmPbkdf2Bytes(const AData: TBytes; const APassword: string): TBytes; static;
    class function DecryptGcmPbkdf2Bytes(const AEncryptedData: TBytes; const APassword: string): TBytes; static;
  public
    // 密钥生成（为兼容保留，当前返回空字符串）
    class function GetDynamicKey: string; static; deprecated 'Use DeepBase.Security for key management';
    // 加密解密
    // BUG-034 FIX: Remove hardcoded default password - require explicit password
    class function EncryptSensitiveData(const AData: string; const APassword: string): string; static;
    class function DecryptSensitiveData(const AEncryptedData: string; const APassword: string): string; static;
    class function EncryptBinaryData(const AData: TBytes; const APassword: string): TBytes; static;
    class function DecryptBinaryData(const AEncryptedData: TBytes; const APassword: string): TBytes; static;
    // 完整性校验
    class function CalculateHMAC(const AData: string; const APassword: string): string; static;
    class function VerifyDataIntegrity(const AData, AHMAC: string; const APassword: string): Boolean; static;
    class function CalculateFileHash(const AFileName: string): string; static;
    class function CalculateDataHash(const AData: TBytes): string; static;
  end;

implementation

// 以下实现直接来自?uBasicProtection.pas，保持语义不?

class function TBasicProtection.GetDynamicKey: string;
begin
  // 移除动态密钥生成，返回空字符串
  // 这个方法已被弃用，建议使用更安全的密钥管理方?
  Result := '';
  
  // 记录警告日志
  try
    if DeepBase.Logging.Logger <> nil then
      DeepBase.Logging.Logger.Warn('GetDynamicKey is deprecated and returns empty string for security reasons');
  except
    // Ignore logging errors
  end;
end;

class function TBasicProtection.GenerateRandomBytes(ALength: Integer): TBytes;
var
  Status: NTSTATUS;
begin
  if ALength < 0 then
    raise ERandomException.Create('Invalid random byte count');

  SetLength(Result, ALength);
  if ALength = 0 then
    Exit;

  Status := BCryptGenRandom(0, @Result[0], ALength, BCRYPT_USE_SYSTEM_PREFERRED_RNG);
  if Status <> STATUS_SUCCESS then
    raise ERandomException.CreateFmt('BCryptGenRandom failed with status: %d', [Status]);
end;

class function TBasicProtection.DeriveLegacyUbg1Key(const APassword: string): TBytes;
begin
  if Trim(APassword) = '' then
    raise EMissingConfigurationException.Create('Password is required');

  // UBG1 遗留载荷（PBKDF2 升级前由 EncryptGcmBytes 产出）的密钥派生：单次 SHA-256。
  // 仅 DecryptGcmBytes 读取旧数据使用；新加密路径必须走
  // DeriveAes256KeyPBKDF2 + EncryptGcmPbkdf2Bytes / DecryptGcmPbkdf2Bytes (UBG2)。
  // 弱 KDF 本身不构成可移除的弃用项——旧密文可读性依赖它（CORE-R2-005 / WO-20260829-0229）。
  Result := THashSHA2.GetHashBytes(APassword);
  if Length(Result) <> 32 then
    raise EHashException.Create('Failed to derive AES-256 key');
end;

class function TBasicProtection.IsGcmPayload(const AData: TBytes): Boolean;
var
  I: Integer;
begin
  Result := Length(AData) >= BASIC_PROTECTION_GCM_HEADER_SIZE;
  if not Result then
    Exit;

  for I := 0 to High(BASIC_PROTECTION_GCM_MAGIC) do
  begin
    if AData[I] <> BASIC_PROTECTION_GCM_MAGIC[I] then
      Exit(False);
  end;
end;

class function TBasicProtection.DecryptGcmBytes(const AEncryptedData: TBytes; const APassword: string): TBytes;
var
  AlgHandle: BCRYPT_ALG_HANDLE;
  KeyHandle: BCRYPT_KEY_HANDLE;
  KeyObjectSize, PropSize, ResultSize: ULONG;
  Status: NTSTATUS;
  ChainMode: WideString;
  KeyObject, KeyBytes, Nonce, Tag, Ciphertext: TBytes;
  AuthInfo: BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO;
  Offset, CipherLen: Integer;
begin
  if not IsGcmPayload(AEncryptedData) then
    raise EDecryptionException.Create('Invalid AES-GCM encrypted data format');

  Offset := Length(BASIC_PROTECTION_GCM_MAGIC);

  SetLength(Nonce, BASIC_PROTECTION_GCM_NONCE_SIZE);
  Move(AEncryptedData[Offset], Nonce[0], Length(Nonce));
  Inc(Offset, Length(Nonce));

  SetLength(Tag, BASIC_PROTECTION_GCM_TAG_SIZE);
  Move(AEncryptedData[Offset], Tag[0], Length(Tag));
  Inc(Offset, Length(Tag));

  CipherLen := Length(AEncryptedData) - Offset;
  SetLength(Ciphertext, CipherLen);
  if CipherLen > 0 then
    Move(AEncryptedData[Offset], Ciphertext[0], CipherLen);

  AlgHandle := 0;
  KeyHandle := 0;
  KeyBytes := DeriveLegacyUbg1Key(APassword);

  try
    Status := BCryptOpenAlgorithmProvider(AlgHandle, BCRYPT_AES_ALGORITHM, nil, 0);
    if Status <> STATUS_SUCCESS then
      raise EDecryptionException.CreateFmt('BCryptOpenAlgorithmProvider failed: %d', [Status]);

    ChainMode := BCRYPT_CHAIN_MODE_GCM;
    Status := BCryptSetProperty(AlgHandle, BCRYPT_CHAINING_MODE,
      PByte(PWideChar(ChainMode)), (Length(ChainMode) + 1) * SizeOf(WideChar), 0);
    if Status <> STATUS_SUCCESS then
      raise EDecryptionException.CreateFmt('BCryptSetProperty (GCM) failed: %d', [Status]);

    Status := BCryptGetProperty(AlgHandle, BCRYPT_OBJECT_LENGTH,
      @KeyObjectSize, SizeOf(KeyObjectSize), PropSize, 0);
    if Status <> STATUS_SUCCESS then
      raise EDecryptionException.CreateFmt('BCryptGetProperty failed: %d', [Status]);

    SetLength(KeyObject, KeyObjectSize);
    Status := BCryptGenerateSymmetricKey(AlgHandle, KeyHandle,
      @KeyObject[0], KeyObjectSize, @KeyBytes[0], Length(KeyBytes), 0);
    if Status <> STATUS_SUCCESS then
      raise EDecryptionException.CreateFmt('BCryptGenerateSymmetricKey failed: %d', [Status]);

    SetLength(Result, Length(Ciphertext));
    FillChar(AuthInfo, SizeOf(AuthInfo), 0);
    AuthInfo.cbSize := SizeOf(AuthInfo);
    AuthInfo.dwInfoVersion := 1;
    AuthInfo.pbNonce := @Nonce[0];
    AuthInfo.cbNonce := Length(Nonce);
    AuthInfo.pbTag := @Tag[0];
    AuthInfo.cbTag := Length(Tag);

    if Length(Ciphertext) > 0 then
      Status := BCryptDecrypt(KeyHandle, @Ciphertext[0], Length(Ciphertext), @AuthInfo,
        nil, 0, @Result[0], Length(Result), ResultSize, 0)
    else
      Status := BCryptDecrypt(KeyHandle, nil, 0, @AuthInfo,
        nil, 0, nil, 0, ResultSize, 0);

    if Status <> STATUS_SUCCESS then
      raise EDecryptionException.CreateFmt('AES-GCM authentication failed: %d', [Status]);

    SetLength(Result, ResultSize);
  finally
    if KeyHandle <> 0 then
      BCryptDestroyKey(KeyHandle);
    if AlgHandle <> 0 then
      BCryptCloseAlgorithmProvider(AlgHandle, 0);
  end;
end;

class function TBasicProtection.UnpadData(const AData: TBytes): TBytes;
var
  PadLength: Integer;
  I: Integer;
begin
  if Length(AData) = 0 then
  begin
    SetLength(Result, 0);
    Exit;
  end;

  PadLength := AData[High(AData)];

  if (PadLength <= 0) or (PadLength > Length(AData)) then
    raise EDecryptionException.Create('Invalid data padding');

  for I := Length(AData) - PadLength to High(AData) do
  begin
    if AData[I] <> PadLength then
      raise EDecryptionException.Create('Invalid data padding');
  end;

  SetLength(Result, Length(AData) - PadLength);
  if Length(Result) > 0 then
    Move(AData[0], Result[0], Length(Result));
end;

class function TBasicProtection.IsPbkdf2Payload(const AData: TBytes): Boolean;
var
  I: Integer;
begin
  Result := Length(AData) >= BASIC_PROTECTION_PBKDF2_HEADER_SIZE;
  if not Result then
    Exit;
  for I := 0 to High(BASIC_PROTECTION_PBKDF2_MAGIC) do
    if AData[I] <> BASIC_PROTECTION_PBKDF2_MAGIC[I] then
      Exit(False);
end;

class function TBasicProtection.EncryptGcmPbkdf2Bytes(
  const AData: TBytes; const APassword: string): TBytes;
var
  AlgHandle: BCRYPT_ALG_HANDLE;
  KeyHandle: BCRYPT_KEY_HANDLE;
  KeyObjectSize, PropSize, ResultSize: ULONG;
  Status: NTSTATUS;
  ChainMode: WideString;
  KeyObject, KeyBytes, Salt, Nonce, Tag, Ciphertext: TBytes;
  AuthInfo: BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO;
  Offset: Integer;
begin
  AlgHandle := 0;
  KeyHandle := 0;
  Salt := GenerateRandomBytes(BASIC_PROTECTION_PBKDF2_SALT_SIZE);
  Nonce := GenerateRandomBytes(BASIC_PROTECTION_PBKDF2_NONCE_SIZE);
  KeyBytes := DeriveAes256KeyPBKDF2(APassword, Salt, BASIC_PROTECTION_PBKDF2_ITERATIONS);

  try
    Status := BCryptOpenAlgorithmProvider(AlgHandle, BCRYPT_AES_ALGORITHM, nil, 0);
    if Status <> STATUS_SUCCESS then
      raise EEncryptionException.CreateFmt('BCryptOpenAlgorithmProvider failed: %d', [Status]);

    ChainMode := BCRYPT_CHAIN_MODE_GCM;
    Status := BCryptSetProperty(AlgHandle, BCRYPT_CHAINING_MODE,
      PByte(PWideChar(ChainMode)), (Length(ChainMode) + 1) * SizeOf(WideChar), 0);
    if Status <> STATUS_SUCCESS then
      raise EEncryptionException.CreateFmt('BCryptSetProperty (GCM) failed: %d', [Status]);

    Status := BCryptGetProperty(AlgHandle, BCRYPT_OBJECT_LENGTH,
      @KeyObjectSize, SizeOf(KeyObjectSize), PropSize, 0);
    if Status <> STATUS_SUCCESS then
      raise EEncryptionException.CreateFmt('BCryptGetProperty failed: %d', [Status]);

    SetLength(KeyObject, KeyObjectSize);
    Status := BCryptGenerateSymmetricKey(AlgHandle, KeyHandle,
      @KeyObject[0], KeyObjectSize, @KeyBytes[0], Length(KeyBytes), 0);
    if Status <> STATUS_SUCCESS then
      raise EEncryptionException.CreateFmt('BCryptGenerateSymmetricKey failed: %d', [Status]);

    SetLength(Tag, BASIC_PROTECTION_PBKDF2_TAG_SIZE);
    SetLength(Ciphertext, Length(AData));

    FillChar(AuthInfo, SizeOf(AuthInfo), 0);
    AuthInfo.cbSize := SizeOf(AuthInfo);
    AuthInfo.dwInfoVersion := 1;
    AuthInfo.pbNonce := @Nonce[0];
    AuthInfo.cbNonce := Length(Nonce);
    AuthInfo.pbTag := @Tag[0];
    AuthInfo.cbTag := Length(Tag);

    if Length(AData) > 0 then
      Status := BCryptEncrypt(KeyHandle, @AData[0], Length(AData), @AuthInfo,
        nil, 0, @Ciphertext[0], Length(Ciphertext), ResultSize, 0)
    else
      Status := BCryptEncrypt(KeyHandle, nil, 0, @AuthInfo,
        nil, 0, nil, 0, ResultSize, 0);

    if Status <> STATUS_SUCCESS then
      raise EEncryptionException.CreateFmt('AES-GCM encryption failed: %d', [Status]);

    SetLength(Ciphertext, ResultSize);

    // Output: Magic(4) + Salt(16) + Nonce(12) + Tag(16) + CipherText
    SetLength(Result, BASIC_PROTECTION_PBKDF2_HEADER_SIZE + Length(Ciphertext));
    Offset := 0;
    Move(BASIC_PROTECTION_PBKDF2_MAGIC[0], Result[Offset], Length(BASIC_PROTECTION_PBKDF2_MAGIC));
    Inc(Offset, Length(BASIC_PROTECTION_PBKDF2_MAGIC));
    Move(Salt[0], Result[Offset], Length(Salt));
    Inc(Offset, Length(Salt));
    Move(Nonce[0], Result[Offset], Length(Nonce));
    Inc(Offset, Length(Nonce));
    Move(Tag[0], Result[Offset], Length(Tag));
    Inc(Offset, Length(Tag));
    if Length(Ciphertext) > 0 then
      Move(Ciphertext[0], Result[Offset], Length(Ciphertext));
  finally
    if KeyHandle <> 0 then
      BCryptDestroyKey(KeyHandle);
    if AlgHandle <> 0 then
      BCryptCloseAlgorithmProvider(AlgHandle, 0);
  end;
end;

class function TBasicProtection.DecryptGcmPbkdf2Bytes(
  const AEncryptedData: TBytes; const APassword: string): TBytes;
var
  AlgHandle: BCRYPT_ALG_HANDLE;
  KeyHandle: BCRYPT_KEY_HANDLE;
  KeyObjectSize, PropSize, ResultSize: ULONG;
  Status: NTSTATUS;
  ChainMode: WideString;
  KeyObject, KeyBytes, Salt, Nonce, Tag, Ciphertext: TBytes;
  AuthInfo: BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO;
  Offset, CipherLen: Integer;
begin
  if not IsPbkdf2Payload(AEncryptedData) then
    raise EDecryptionException.Create('Invalid PBKDF2-GCM encrypted data format');

  Offset := Length(BASIC_PROTECTION_PBKDF2_MAGIC);

  SetLength(Salt, BASIC_PROTECTION_PBKDF2_SALT_SIZE);
  Move(AEncryptedData[Offset], Salt[0], Length(Salt));
  Inc(Offset, Length(Salt));

  SetLength(Nonce, BASIC_PROTECTION_PBKDF2_NONCE_SIZE);
  Move(AEncryptedData[Offset], Nonce[0], Length(Nonce));
  Inc(Offset, Length(Nonce));

  SetLength(Tag, BASIC_PROTECTION_PBKDF2_TAG_SIZE);
  Move(AEncryptedData[Offset], Tag[0], Length(Tag));
  Inc(Offset, Length(Tag));

  CipherLen := Length(AEncryptedData) - Offset;
  SetLength(Ciphertext, CipherLen);
  if CipherLen > 0 then
    Move(AEncryptedData[Offset], Ciphertext[0], CipherLen);

  // Derive key using PBKDF2 with the salt embedded in the payload
  KeyBytes := DeriveAes256KeyPBKDF2(APassword, Salt, BASIC_PROTECTION_PBKDF2_ITERATIONS);

  AlgHandle := 0;
  KeyHandle := 0;

  try
    Status := BCryptOpenAlgorithmProvider(AlgHandle, BCRYPT_AES_ALGORITHM, nil, 0);
    if Status <> STATUS_SUCCESS then
      raise EDecryptionException.CreateFmt('BCryptOpenAlgorithmProvider failed: %d', [Status]);

    ChainMode := BCRYPT_CHAIN_MODE_GCM;
    Status := BCryptSetProperty(AlgHandle, BCRYPT_CHAINING_MODE,
      PByte(PWideChar(ChainMode)), (Length(ChainMode) + 1) * SizeOf(WideChar), 0);
    if Status <> STATUS_SUCCESS then
      raise EDecryptionException.CreateFmt('BCryptSetProperty (GCM) failed: %d', [Status]);

    Status := BCryptGetProperty(AlgHandle, BCRYPT_OBJECT_LENGTH,
      @KeyObjectSize, SizeOf(KeyObjectSize), PropSize, 0);
    if Status <> STATUS_SUCCESS then
      raise EDecryptionException.CreateFmt('BCryptGetProperty failed: %d', [Status]);

    SetLength(KeyObject, KeyObjectSize);
    Status := BCryptGenerateSymmetricKey(AlgHandle, KeyHandle,
      @KeyObject[0], KeyObjectSize, @KeyBytes[0], Length(KeyBytes), 0);
    if Status <> STATUS_SUCCESS then
      raise EEncryptionException.CreateFmt('BCryptGenerateSymmetricKey failed: %d', [Status]);

    SetLength(Result, Length(Ciphertext));
    FillChar(AuthInfo, SizeOf(AuthInfo), 0);
    AuthInfo.cbSize := SizeOf(AuthInfo);
    AuthInfo.dwInfoVersion := 1;
    AuthInfo.pbNonce := @Nonce[0];
    AuthInfo.cbNonce := Length(Nonce);
    AuthInfo.pbTag := @Tag[0];
    AuthInfo.cbTag := Length(Tag);

    if Length(Ciphertext) > 0 then
      Status := BCryptDecrypt(KeyHandle, @Ciphertext[0], Length(Ciphertext), @AuthInfo,
        nil, 0, @Result[0], Length(Result), ResultSize, 0)
    else
      Status := BCryptDecrypt(KeyHandle, nil, 0, @AuthInfo,
        nil, 0, nil, 0, ResultSize, 0);

    if Status <> STATUS_SUCCESS then
      raise EDecryptionException.CreateFmt('AES-GCM authentication failed: %d', [Status]);

    SetLength(Result, ResultSize);
  finally
    if KeyHandle <> 0 then
      BCryptDestroyKey(KeyHandle);
    if AlgHandle <> 0 then
      BCryptCloseAlgorithmProvider(AlgHandle, 0);
  end;
end;

class function TBasicProtection.EncryptSensitiveData(const AData: string; const APassword: string): string;
var
  Payload: TBytes;
begin
  if AData = '' then
  begin
    Result := '';
    Exit;
  end;

  // CORE-R2-005: New encryption uses PBKDF2-HMAC-SHA256 key derivation + AES-GCM.
  Payload := EncryptGcmPbkdf2Bytes(TEncoding.UTF8.GetBytes(AData), APassword);
  Result := BASIC_PROTECTION_PBKDF2_TEXT_PREFIX + BytesToHex(Payload);
end;

class function TBasicProtection.DecryptSensitiveData(const AEncryptedData: string; const APassword: string): string;
var
  Parts: TArray<string>;
  IV, EncryptedBytes, Payload: TBytes;
begin
  Result := '';
  if AEncryptedData = '' then
    Exit;

  // CORE-R2-005: PBKDF2-GCM path (new format)
  if Copy(AEncryptedData, 1, Length(BASIC_PROTECTION_PBKDF2_TEXT_PREFIX)) = BASIC_PROTECTION_PBKDF2_TEXT_PREFIX then
  begin
    Payload := HexToBytes(Copy(AEncryptedData, Length(BASIC_PROTECTION_PBKDF2_TEXT_PREFIX) + 1, MaxInt));
    Result := TEncoding.UTF8.GetString(DecryptGcmPbkdf2Bytes(Payload, APassword));
    Exit;
  end;

  // Legacy UBG1 path: SHA-256 key derivation + AES-GCM
  if Copy(AEncryptedData, 1, Length(BASIC_PROTECTION_GCM_TEXT_PREFIX)) = BASIC_PROTECTION_GCM_TEXT_PREFIX then
  begin
    Payload := HexToBytes(Copy(AEncryptedData, Length(BASIC_PROTECTION_GCM_TEXT_PREFIX) + 1, MaxInt));
    Result := TEncoding.UTF8.GetString(DecryptGcmBytes(Payload, APassword));
    Exit;
  end;

  // Legacy CBC path: no authentication. Reject if the data looks like a
  // truncated GCM payload (starts with GCM magic bytes in hex) to prevent
  // downgrade attacks where an attacker strips the UBG1| prefix.
  if Length(AEncryptedData) >= Length(BASIC_PROTECTION_GCM_MAGIC) * 2 then
  begin
    var HexPrefix := LowerCase(Copy(AEncryptedData, 1, Length(BASIC_PROTECTION_GCM_MAGIC) * 2));
    var MagicHex: string;
    for var I := 0 to High(BASIC_PROTECTION_GCM_MAGIC) do
      MagicHex := MagicHex + IntToHex(BASIC_PROTECTION_GCM_MAGIC[I], 2);
    MagicHex := LowerCase(MagicHex);
    if HexPrefix = MagicHex then
      raise EDecryptionException.Create('Refusing legacy CBC decrypt of GCM-formatted data (possible downgrade)');
  end;

  Parts := AEncryptedData.Split(['|']);
  if Length(Parts) <> 2 then
    raise EDecryptionException.Create('Invalid encrypted data format');

  IV := HexToBytes(Parts[0]);
  EncryptedBytes := HexToBytes(Parts[1]);

  SetLength(Payload, Length(IV) + Length(EncryptedBytes));
  if Length(IV) > 0 then
    Move(IV[0], Payload[0], Length(IV));
  if Length(EncryptedBytes) > 0 then
    Move(EncryptedBytes[0], Payload[Length(IV)], Length(EncryptedBytes));

  Result := TEncoding.UTF8.GetString(DecryptCbcBytes(Payload, APassword));
end;

class function TBasicProtection.EncryptBinaryData(const AData: TBytes; const APassword: string): TBytes;
begin
  if Length(AData) = 0 then
  begin
    SetLength(Result, 0);
    Exit;
  end;

  // CORE-R2-005: Use PBKDF2-HMAC-SHA256 key derivation + AES-GCM.
  // The output uses the UBG2 magic so DecryptBinaryData can distinguish it
  // from the legacy UBG1 (single SHA-256 key derivation) format.
  Result := EncryptGcmPbkdf2Bytes(AData, APassword);
end;


class function TBasicProtection.DecryptBinaryData(const AEncryptedData: TBytes; const APassword: string): TBytes;
begin
  SetLength(Result, 0);
  if Length(AEncryptedData) = 0 then
    Exit;

  // CORE-R2-005: Detect PBKDF2-GCM payload first (UBG2), then legacy SHA-256
  // GCM payload (UBG1), and finally fall back to legacy CBC (no magic).
  if IsPbkdf2Payload(AEncryptedData) then
    Result := DecryptGcmPbkdf2Bytes(AEncryptedData, APassword)
  else if IsGcmPayload(AEncryptedData) then
    Result := DecryptGcmBytes(AEncryptedData, APassword)
  else
    Result := DecryptCbcBytes(AEncryptedData, APassword);
end;

class function TBasicProtection.DecryptCbcBytes(const AEncryptedData: TBytes; const APassword: string): TBytes;
var
  hProv: HCRYPTPROV;
  hKey: HCRYPTKEY;
  hHash: HCRYPTHASH;
  IV, EncryptedBytes, DecryptedData: TBytes;
  DataLen: DWORD;
  KeyBytes: TBytes;
  Mode: DWORD;
begin
  SetLength(Result, 0);
  if Length(AEncryptedData) < 16 then Exit;

  SetLength(IV, 16);
  Move(AEncryptedData[0], IV[0], 16);
  SetLength(EncryptedBytes, Length(AEncryptedData) - 16);
  Move(AEncryptedData[16], EncryptedBytes[0], Length(EncryptedBytes));

  KeyBytes := TEncoding.UTF8.GetBytes(APassword);

  if not CryptAcquireContext(hProv, nil, MS_ENH_RSA_AES_PROV, PROV_RSA_AES, CRYPT_VERIFYCONTEXT) then
    raise EDecryptionException.Create('Failed to acquire AES decryption context');

  try
    if not CryptCreateHash(hProv, CALG_SHA_256, 0, 0, hHash) then
      raise EHashException.Create('Failed to create hash object');
    try
      if not CryptHashData(hHash, @KeyBytes[0], Length(KeyBytes), 0) then
        raise EHashException.Create('Failed to hash key data');
      if not CryptDeriveKey(hProv, CALG_AES_256, hHash, CRYPT_EXPORTABLE, hKey) then
        raise EEncryptionException.Create('Failed to derive AES key');
      try
        Mode := CRYPT_MODE_CBC;
        if not CryptSetKeyParam(hKey, KP_MODE, @Mode, 0) then
          raise EEncryptionException.Create('Failed to set CBC mode');
        if not CryptSetKeyParam(hKey, KP_IV, @IV[0], 0) then
          raise EEncryptionException.Create('Failed to set IV');

        DecryptedData := Copy(EncryptedBytes);
        DataLen := Length(DecryptedData);
        if not CryptDecrypt(hKey, 0, True, 0, @DecryptedData[0], DataLen) then
          raise EDecryptionException.Create('AES decryption failed');

        SetLength(DecryptedData, DataLen);
        Result := UnpadData(DecryptedData);
      finally
        CryptDestroyKey(hKey);
      end;
    finally
      CryptDestroyHash(hHash);
    end;
  finally
    CryptReleaseContext(hProv, 0);
  end;
end;

class function TBasicProtection.DeriveAes256KeyPBKDF2(
  const APassword: string; const ASalt: TBytes; AIterations: Integer): TBytes;
var
  LPasswordBytes: TBytes;
begin
  if Trim(APassword) = '' then
    raise EMissingConfigurationException.Create('Password is required');
  if Length(ASalt) = 0 then
    raise EMissingConfigurationException.Create('Salt is required for PBKDF2');
  if AIterations < 1000 then
    raise EMissingConfigurationException.CreateFmt(
      'PBKDF2 iteration count too low: %d (minimum 1000)', [AIterations]);
  if AIterations > 10000000 then
    raise EMissingConfigurationException.CreateFmt(
      'PBKDF2 iteration count exceeds safety cap: %d', [AIterations]);

  LPasswordBytes := TEncoding.UTF8.GetBytes(APassword);
  try
    Result := CNG_PBKDF2_SHA256(LPasswordBytes, ASalt, AIterations, 32);
  finally
    if Length(LPasswordBytes) > 0 then
      FillChar(LPasswordBytes[0], Length(LPasswordBytes), 0);
  end;
end;

class function TBasicProtection.CalculateHMACBinary(const AData: TBytes; const AKey: TBytes): TBytes;
begin
  if Length(AKey) = 0 then
    raise EMissingConfigurationException.Create('HMAC key is required');

  Result := THashSHA2.GetHMACAsBytes(
    AData,
    AKey,
    THashSHA2.TSHA2Version.SHA256
  );
end;

class function TBasicProtection.VerifyDataIntegrity(const AData, AHMAC: string; const APassword: string): Boolean;
var
  ExpectedHMAC: string;
  I, Diff: Integer;
begin
  // BUG-036 FIX: Use constant-time comparison to prevent timing attacks
  ExpectedHMAC := CalculateHMAC(AData, APassword);
  
  // Constant-time string comparison
  if Length(ExpectedHMAC) <> Length(AHMAC) then
    Exit(False);
  
  Diff := 0;
  for I := 1 to Length(ExpectedHMAC) do
    Diff := Diff or (Ord(ExpectedHMAC[I]) xor Ord(AHMAC[I]));
  
  Result := Diff = 0;
end;

class function TBasicProtection.CalculateFileHash(const AFileName: string): string;
var
  FileStream: TFileStream;
begin
  if not TFile.Exists(AFileName) then
    raise EFileNotFoundExceptionEx.Create('File not found: ' + AFileName);

  FileStream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    Result := THashSHA2.GetHashString(FileStream);
  finally
    FileStream.Free;
  end;
end;

class function TBasicProtection.CalculateDataHash(const AData: TBytes): string;
var
  LHash: THashSHA2;
begin
  LHash := THashSHA2.Create;
  LHash.Update(AData, Length(AData));
  Result := LHash.HashAsString;
end;

class function TBasicProtection.BytesToHex(const ABytes: TBytes): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to Length(ABytes) - 1 do
    Result := Result + IntToHex(ABytes[I], 2);
end;

class function TBasicProtection.HexToBytes(const AHex: string): TBytes;
var
  I: Integer;
begin
  SetLength(Result, Length(AHex) div 2);
  for I := 0 to Length(Result) - 1 do
    Result[I] := StrToInt('$' + Copy(AHex, I * 2 + 1, 2));
end;


class function TBasicProtection.CalculateHMAC(const AData: string; const APassword: string): string;
var
  DataBytes, KeyBytes, HMACBytes: TBytes;
begin
  if Trim(APassword) = '' then
    raise EMissingConfigurationException.Create('Password is required');

  DataBytes := TEncoding.UTF8.GetBytes(AData);
  KeyBytes := TEncoding.UTF8.GetBytes(APassword);
  HMACBytes := CalculateHMACBinary(DataBytes, KeyBytes);
  Result := BytesToHex(HMACBytes);
end;

end.
