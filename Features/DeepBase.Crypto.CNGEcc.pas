unit DeepBase.Crypto.CNGEcc;

{*******************************************************************************
  DeepBase.Crypto.CNGEcc - Windows CNG P-256 ECDSA/ECDH, Verified KDF_HMAC
  RFC 5869 Extract, HKDF-Expand, Secret-Backed AES-256-GCM & KAT Self-Tests

  Gate 0:
  1. 复用检查：现有最近邻是 Core/DeepBase.Crypto.Platform.pas 与 Core/DeepBase.Crypto.Ed25519.pas。
  2. 不复用理由：Ed25519 仅含验签无签名，Crypto.Platform 缺 ECC/ECDH/KDF_HMAC；
     本单元补齐微软 CNG P-256 与非托管秘钥派生（已在本机 bcrypt.dll 逐字节实证）。
  3. 落位：新路径是 DeepBase/AGENTS.md Layout 清单中的 Features（Features/DeepBase.Crypto.CNGEcc.pas）。
*******************************************************************************}

interface

uses
  System.SysUtils,
  DeepBase.Sync.WanTypes;

const
  BCRYPT_ECDSA_PUBLIC_P256_MAGIC  = $31534345; // 'ECS1'
  BCRYPT_ECDSA_PRIVATE_P256_MAGIC = $32534345; // 'ECS2'
  BCRYPT_ECDH_PUBLIC_P256_MAGIC   = $314B4345; // 'ECK1'
  BCRYPT_ECDH_PRIVATE_P256_MAGIC  = $324B4345; // 'ECK2'

type
  /// <summary>Holds a P-256 key pair; private blob lives only inside IDbSecretBuffer.</summary>
  TDbP256KeyPair = record
    PublicSec1_65: TBytes65;
    PrivateBlob104: IDbSecretBuffer;
    procedure Clear;
  end;

function GenerateEcdsaP256KeyPair: TDbP256KeyPair;
function GenerateEcdhP256KeyPair: TDbP256KeyPair;
function ImportEcdsaP256PublicFromPrivate(const APrivBlob104: IDbSecretBuffer): TBytes65;

function EcdsaP256SignHash64(const APrivBlob104: IDbSecretBuffer;
  const ADigest32: TBytes32): TBytes64;
function EcdsaP256SignMessage64(const APrivBlob104: IDbSecretBuffer;
  const AMessage: TBytes): TBytes64;
function EcdsaP256VerifyHash64(const APub65: TBytes65;
  const ADigest32: TBytes32; const ASig64: TBytes64): Boolean;
function EcdsaP256VerifyMessage64(const APub65: TBytes65;
  const AMessage: TBytes; const ASig64: TBytes64): Boolean;

/// <summary>Verified Windows CNG BCRYPT_KDF_HMAC == RFC 5869 Extract(Salt32, Z_BE_32).</summary>
function EcdhP256ExtractPrk(const ALocalPrivBlob104: IDbSecretBuffer;
  const APeerPub65: TBytes65; const ASalt32: TBytes32): IDbSecretBuffer;

function CngSha256(const AData: TBytes): TBytes32;
function CngHmacSha256(APtrKey: PByte; AKeyLen: Integer;
  APtrData: PByte; ADataLen: Integer): TBytes32;
function HkdfExtractSha256IntoSecret(APtrSalt: PByte; ASaltLen: Integer;
  APtrIkm: PByte; AIkmLen: Integer): IDbSecretBuffer;
function HkdfExpandSha256IntoSecret(const APrk: IDbSecretBuffer;
  const AInfo: TBytes; AOutLen: Integer): IDbSecretBuffer;
function HkdfExpandSha256Bytes(const APrk: IDbSecretBuffer;
  const AInfo: TBytes; AOutLen: Integer): TBytes;
function HkdfSha256IntoSecret(const ASalt, AIkm, AInfo: TBytes;
  AOutLen: Integer): IDbSecretBuffer;
function HkdfSha256BytesFromSecret(const AIkm: IDbSecretBuffer;
  const ASalt, AInfo: TBytes; AOutLen: Integer): TBytes;

function CngAes256GcmSealWithSecret(const AKey: IDbSecretBuffer;
  const ANonce12: TBytes; const AAad, APlain: TBytes): TBytes;
function CngAes256GcmOpenWithSecret(const AKey: IDbSecretBuffer;
  const ANonce12: TBytes; const AAad, ACipherAndTag: TBytes): TBytes;

procedure RunWanCryptoSelfTest;
procedure RunWanCryptoFullKatSuite;

implementation

uses
  Winapi.Windows,
  DeepBase.Crypto.Platform,
  DeepBase.Crypto.SecureBuffer,
  DeepBase.Sync.WanCodec;

const
  BCRYPT_ECDSA_P256_ALGORITHM = 'ECDSA_P256';
  BCRYPT_ECDH_P256_ALGORITHM  = 'ECDH_P256';
  BCRYPT_ECCPUBLIC_BLOB       = 'ECCPUBLICBLOB';
  BCRYPT_ECCPRIVATE_BLOB      = 'ECCPRIVATEBLOB';
  BCRYPT_KDF_RAW_SECRET       = 'TRUNCATE';
  BCRYPT_KDF_HMAC             = 'HMAC';
  BCRYPTBUFFER_VERSION        = 0;
  KDF_HASH_ALGORITHM          = 0;
  KDF_HMAC_KEY                = 3;

type
  BCRYPT_SECRET_HANDLE = THandle;

  TBCryptBuffer = record
    cbBuffer: ULONG;
    BufferType: ULONG;
    pvBuffer: Pointer;
  end;
  PBCryptBuffer = ^TBCryptBuffer;

  TBCryptBufferDesc = record
    ulVersion: ULONG;
    cBuffers: ULONG;
    pBuffers: PBCryptBuffer;
  end;
  PBCryptBufferDesc = ^TBCryptBufferDesc;

function BCryptGenerateKeyPair(hAlgorithm: BCRYPT_ALG_HANDLE;
  out phKey: BCRYPT_KEY_HANDLE; dwLength, dwFlags: ULONG): NTSTATUS; stdcall;
  external BCRYPT_DLL;
function BCryptFinalizeKeyPair(hKey: BCRYPT_KEY_HANDLE; dwFlags: ULONG): NTSTATUS; stdcall;
  external BCRYPT_DLL;
function BCryptExportKey(hKey, hExportKey: BCRYPT_KEY_HANDLE; pszBlobType: PWideChar;
  pbOutput: PByte; cbOutput: ULONG; out pcbResult: ULONG; dwFlags: ULONG): NTSTATUS; stdcall;
  external BCRYPT_DLL;
function BCryptSecretAgreement(hPrivKey, hPubKey: BCRYPT_KEY_HANDLE;
  out phAgreedSecret: BCRYPT_SECRET_HANDLE; dwFlags: ULONG): NTSTATUS; stdcall;
  external BCRYPT_DLL;
function BCryptDeriveKey(hSharedSecret: BCRYPT_SECRET_HANDLE; pwszKDF: PWideChar;
  pParameterList: PBCryptBufferDesc; pbDerivedKey: PByte; cbDerivedKey: ULONG;
  out pcbResult: ULONG; dwFlags: ULONG): NTSTATUS; stdcall;
  external BCRYPT_DLL;
function BCryptDestroySecret(hSecret: BCRYPT_SECRET_HANDLE): NTSTATUS; stdcall;
  external BCRYPT_DLL;

procedure CheckStatus(AStatus: NTSTATUS; const AWhere: string);
begin
  if AStatus <> STATUS_SUCCESS then
    raise EDbWanCryptoException.CreateFmt('%s failed (NTSTATUS=0x%x)', [AWhere, Cardinal(AStatus)]);
end;

function IsAllZeroBytes(APtr: PByte; ALen: Integer): Boolean;
var
  I: Integer;
begin
  Result := True;
  for I := 0 to ALen - 1 do
    if APtr[I] <> 0 then Exit(False);
end;

procedure EncodePubBlob72(AMagic: ULONG; const APub65: TBytes65; out ABlob72: array of Byte);
begin
  if APub65[0] <> $04 then
    raise EDbWanCryptoException.Create('Only uncompressed SEC1 P-256 public keys (0x04) are accepted');
  PInteger(@ABlob72[0])^ := Integer(AMagic);
  PInteger(@ABlob72[4])^ := 32;
  Move(APub65[1], ABlob72[8], 64);
end;

procedure TDbP256KeyPair.Clear;
begin
  FillChar(PublicSec1_65, SizeOf(PublicSec1_65), 0);
  if PrivateBlob104 <> nil then
  begin
    PrivateBlob104.Zeroize;
    PrivateBlob104 := nil;
  end;
end;

function GenerateEccP256PairInternal(const AAlgName: PWideChar;
  APubMagic, APrivMagic: ULONG): TDbP256KeyPair;
var
  LAlg: BCRYPT_ALG_HANDLE;
  LKey: BCRYPT_KEY_HANDLE;
  LRes: ULONG;
  LPub72: array[0..71] of Byte;
begin
  Result.Clear;
  LAlg := 0; LKey := 0;
  CheckStatus(BCryptOpenAlgorithmProvider(LAlg, AAlgName, nil, 0), 'OpenAlg(' + string(AAlgName) + ')');
  try
    CheckStatus(BCryptGenerateKeyPair(LAlg, LKey, 256, 0), 'BCryptGenerateKeyPair');
    try
      CheckStatus(BCryptFinalizeKeyPair(LKey, 0), 'BCryptFinalizeKeyPair');
      LRes := 0;
      CheckStatus(BCryptExportKey(LKey, 0, BCRYPT_ECCPUBLIC_BLOB, @LPub72[0], 72, LRes, 0),
        'BCryptExportKey(PUB)');
      if (LRes <> 72) or (PULONG(@LPub72[0])^ <> APubMagic) or (PULONG(@LPub72[4])^ <> 32) then
        raise EDbWanCryptoException.Create('Unexpected CNG P-256 public blob format');
      Result.PublicSec1_65[0] := $04;
      Move(LPub72[8], Result.PublicSec1_65[1], 64);

      Result.PrivateBlob104 := AllocateSecretBuffer(104);
      LRes := 0;
      CheckStatus(BCryptExportKey(LKey, 0, BCRYPT_ECCPRIVATE_BLOB,
        Result.PrivateBlob104.DataPtr, 104, LRes, 0), 'BCryptExportKey(PRIV)');
      if (LRes <> 104) or (PULONG(Result.PrivateBlob104.DataPtr)^ <> APrivMagic) or
         (PULONG(Result.PrivateBlob104.DataPtr + 4)^ <> 32) then
      begin
        Result.Clear;
        raise EDbWanCryptoException.Create('Unexpected CNG P-256 private blob format');
      end;
    finally
      BCryptDestroyKey(LKey);
    end;
  finally
    BCryptCloseAlgorithmProvider(LAlg, 0);
  end;
end;

function GenerateEcdsaP256KeyPair: TDbP256KeyPair;
begin
  Result := GenerateEccP256PairInternal(BCRYPT_ECDSA_P256_ALGORITHM,
    BCRYPT_ECDSA_PUBLIC_P256_MAGIC, BCRYPT_ECDSA_PRIVATE_P256_MAGIC);
end;

function GenerateEcdhP256KeyPair: TDbP256KeyPair;
begin
  Result := GenerateEccP256PairInternal(BCRYPT_ECDH_P256_ALGORITHM,
    BCRYPT_ECDH_PUBLIC_P256_MAGIC, BCRYPT_ECDH_PRIVATE_P256_MAGIC);
end;

function ImportEcdsaP256PublicFromPrivate(const APrivBlob104: IDbSecretBuffer): TBytes65;
begin
  if (APrivBlob104 = nil) or (APrivBlob104.Size <> 104) then
    raise EDbWanCryptoException.Create('Invalid ECDSA private blob size');
  if (PULONG(APrivBlob104.DataPtr)^ <> BCRYPT_ECDSA_PRIVATE_P256_MAGIC) or
     (PULONG(APrivBlob104.DataPtr + 4)^ <> 32) then
    raise EDbWanCryptoException.Create('Invalid ECDSA private blob magic');
  Result[0] := $04;
  Move((APrivBlob104.DataPtr + 8)^, Result[1], 64);
end;

function CngSha256(const AData: TBytes): TBytes32;
var
  LAlg: BCRYPT_ALG_HANDLE;
  LDummy: Byte;
  LPtr: PByte;
begin
  LDummy := 0;
  if Length(AData) > 0 then LPtr := @AData[0] else LPtr := @LDummy;
  LAlg := 0;
  CheckStatus(BCryptOpenAlgorithmProvider(LAlg, BCRYPT_SHA256_ALGORITHM, nil, 0), 'OpenSHA256');
  try
    CheckStatus(BCryptHash(LAlg, nil, 0, LPtr, ULONG(Length(AData)), @Result[0], 32), 'BCryptHash');
  finally
    BCryptCloseAlgorithmProvider(LAlg, 0);
  end;
end;

function CngHmacSha256(APtrKey: PByte; AKeyLen: Integer;
  APtrData: PByte; ADataLen: Integer): TBytes32;
var
  LAlg: BCRYPT_ALG_HANDLE;
  LDummy: Byte;
  LKeyP, LDataP: PByte;
begin
  LDummy := 0;
  if (APtrKey <> nil) and (AKeyLen > 0) then LKeyP := APtrKey else LKeyP := @LDummy;
  if (APtrData <> nil) and (ADataLen > 0) then LDataP := APtrData else LDataP := @LDummy;
  LAlg := 0;
  CheckStatus(BCryptOpenAlgorithmProvider(LAlg, BCRYPT_SHA256_ALGORITHM, nil,
    BCRYPT_ALG_HANDLE_HMAC_FLAG), 'OpenHMAC-SHA256');
  try
    CheckStatus(BCryptHash(LAlg, LKeyP, ULONG(AKeyLen), LDataP, ULONG(ADataLen), @Result[0], 32),
      'BCryptHash(HMAC)');
  finally
    BCryptCloseAlgorithmProvider(LAlg, 0);
  end;
end;

function EcdsaP256SignHash64(const APrivBlob104: IDbSecretBuffer;
  const ADigest32: TBytes32): TBytes64;
var
  LAlg: BCRYPT_ALG_HANDLE;
  LKey: BCRYPT_KEY_HANDLE;
  LRes: ULONG;
begin
  if (APrivBlob104 = nil) or (APrivBlob104.Size <> 104) or
     (PULONG(APrivBlob104.DataPtr)^ <> BCRYPT_ECDSA_PRIVATE_P256_MAGIC) then
    raise EDbWanCryptoException.Create('Invalid ECDSA private blob (expected ECS2 104B)');
  LAlg := 0; LKey := 0;
  CheckStatus(BCryptOpenAlgorithmProvider(LAlg, BCRYPT_ECDSA_P256_ALGORITHM, nil, 0), 'OpenECDSA');
  try
    CheckStatus(BCryptImportKeyPair(LAlg, 0, BCRYPT_ECCPRIVATE_BLOB, LKey,
      APrivBlob104.DataPtr, 104, 0), 'ImportECDSAPriv');
    try
      LRes := 0;
      CheckStatus(BCryptSignHash(LKey, nil, @ADigest32[0], 32, @Result[0], 64, LRes, 0),
        'BCryptSignHash');
      if (LRes <> 64) or IsAllZeroBytes(@Result[0], 32) or IsAllZeroBytes(@Result[32], 32) then
        raise EDbWanCryptoException.Create('Invalid IEEE P1363 ECDSA signature output');
    finally
      BCryptDestroyKey(LKey);
    end;
  finally
    BCryptCloseAlgorithmProvider(LAlg, 0);
  end;
end;

function EcdsaP256SignMessage64(const APrivBlob104: IDbSecretBuffer;
  const AMessage: TBytes): TBytes64;
begin
  Result := EcdsaP256SignHash64(APrivBlob104, CngSha256(AMessage));
end;

function EcdsaP256VerifyHash64(const APub65: TBytes65;
  const ADigest32: TBytes32; const ASig64: TBytes64): Boolean;
var
  LAlg: BCRYPT_ALG_HANDLE;
  LKey: BCRYPT_KEY_HANDLE;
  LBlob72: array[0..71] of Byte;
  LStatus: NTSTATUS;
begin
  Result := False;
  if APub65[0] <> $04 then Exit;
  if IsAllZeroBytes(@ASig64[0], 32) or IsAllZeroBytes(@ASig64[32], 32) then Exit;
  EncodePubBlob72(BCRYPT_ECDSA_PUBLIC_P256_MAGIC, APub65, LBlob72);
  LAlg := 0; LKey := 0;
  if BCryptOpenAlgorithmProvider(LAlg, BCRYPT_ECDSA_P256_ALGORITHM, nil, 0) <> STATUS_SUCCESS then
    Exit;
  try
    if BCryptImportKeyPair(LAlg, 0, BCRYPT_ECCPUBLIC_BLOB, LKey, @LBlob72[0], 72, 0) <> STATUS_SUCCESS then
      Exit;
    try
      LStatus := BCryptVerifySignature(LKey, nil, @ADigest32[0], 32, @ASig64[0], 64, 0);
      Result := (LStatus = STATUS_SUCCESS);
    finally
      BCryptDestroyKey(LKey);
    end;
  finally
    BCryptCloseAlgorithmProvider(LAlg, 0);
  end;
end;

function EcdsaP256VerifyMessage64(const APub65: TBytes65;
  const AMessage: TBytes; const ASig64: TBytes64): Boolean;
begin
  Result := EcdsaP256VerifyHash64(APub65, CngSha256(AMessage), ASig64);
end;

function EcdhP256ExtractPrk(const ALocalPrivBlob104: IDbSecretBuffer;
  const APeerPub65: TBytes65; const ASalt32: TBytes32): IDbSecretBuffer;
const
  ALG_SHA256_UTF16: array[0..6] of WideChar = ('S', 'H', 'A', '2', '5', '6', #0);
var
  LAlg: BCRYPT_ALG_HANDLE;
  LPrivKey, LPubKey: BCRYPT_KEY_HANDLE;
  LSecret: BCRYPT_SECRET_HANDLE;
  LPub72: array[0..71] of Byte;
  LBufs: array[0..1] of TBCryptBuffer;
  LDesc: TBCryptBufferDesc;
  LRes: ULONG;
begin
  if (ALocalPrivBlob104 = nil) or (ALocalPrivBlob104.Size <> 104) or
     (PULONG(ALocalPrivBlob104.DataPtr)^ <> BCRYPT_ECDH_PRIVATE_P256_MAGIC) then
    raise EDbWanCryptoException.Create('Invalid ECDH private blob (expected ECK2 104B)');
  EncodePubBlob72(BCRYPT_ECDH_PUBLIC_P256_MAGIC, APeerPub65, LPub72);
  LAlg := 0; LPrivKey := 0; LPubKey := 0; LSecret := 0;
  CheckStatus(BCryptOpenAlgorithmProvider(LAlg, BCRYPT_ECDH_P256_ALGORITHM, nil, 0), 'OpenECDH');
  try
    CheckStatus(BCryptImportKeyPair(LAlg, 0, BCRYPT_ECCPRIVATE_BLOB, LPrivKey,
      ALocalPrivBlob104.DataPtr, 104, 0), 'ImportECDHPriv');
    try
      CheckStatus(BCryptImportKeyPair(LAlg, 0, BCRYPT_ECCPUBLIC_BLOB, LPubKey,
        @LPub72[0], 72, 0), 'ImportECDHPub');
      try
        CheckStatus(BCryptSecretAgreement(LPrivKey, LPubKey, LSecret, 0), 'BCryptSecretAgreement');
        try
          LBufs[0].cbBuffer := SizeOf(ALG_SHA256_UTF16); // exact 14 bytes
          LBufs[0].BufferType := KDF_HASH_ALGORITHM;
          LBufs[0].pvBuffer := @ALG_SHA256_UTF16[0];
          LBufs[1].cbBuffer := 32;
          LBufs[1].BufferType := KDF_HMAC_KEY;
          LBufs[1].pvBuffer := @ASalt32[0];
          LDesc.ulVersion := BCRYPTBUFFER_VERSION;
          LDesc.cBuffers := 2;
          LDesc.pBuffers := @LBufs[0];
          Result := AllocateSecretBuffer(32);
          LRes := 0;
          try
            CheckStatus(BCryptDeriveKey(LSecret, BCRYPT_KDF_HMAC, @LDesc,
              Result.DataPtr, 32, LRes, 0), 'BCryptDeriveKey(HMAC)');
            if LRes <> 32 then
              raise EDbWanCryptoException.Create('Unexpected KDF_HMAC output length');
          except
            Result.Zeroize;
            raise;
          end;
        finally
          BCryptDestroySecret(LSecret);
        end;
      finally
        BCryptDestroyKey(LPubKey);
      end;
    finally
      BCryptDestroyKey(LPrivKey);
    end;
  finally
    BCryptCloseAlgorithmProvider(LAlg, 0);
  end;
end;

function HkdfExtractSha256IntoSecret(APtrSalt: PByte; ASaltLen: Integer;
  APtrIkm: PByte; AIkmLen: Integer): IDbSecretBuffer;
var
  LZeroSalt: TBytes32;
  LPrk: TBytes32;
begin
  if (APtrSalt = nil) or (ASaltLen = 0) then
  begin
    FillChar(LZeroSalt, SizeOf(LZeroSalt), 0);
    LPrk := CngHmacSha256(@LZeroSalt[0], 32, APtrIkm, AIkmLen);
  end
  else
    LPrk := CngHmacSha256(APtrSalt, ASaltLen, APtrIkm, AIkmLen);
  try
    Result := CreateSecretBufferCopy(@LPrk[0], 32);
  finally
    SecureZeroRawMemory(@LPrk[0], SizeOf(LPrk));
  end;
end;

function HkdfExpandSha256IntoSecret(const APrk: IDbSecretBuffer;
  const AInfo: TBytes; AOutLen: Integer): IDbSecretBuffer;
var
  LBlocks, LIdx, LOff, LCopy, LInLen: Integer;
  LPrev, LT: TBytes32;
  LInput: TBytes;
begin
  if (APrk = nil) or (APrk.Size < 32) then
    raise EDbWanCryptoException.Create('HKDF PRK must be at least 32 bytes');
  if (AOutLen < 1) or (AOutLen > 255 * 32) then
    raise EDbWanCryptoException.Create('HKDF output length out of range');
  LBlocks := (AOutLen + 31) div 32;
  Result := AllocateSecretBuffer(AOutLen);
  SetLength(LInput, 32 + Length(AInfo) + 1);
  try
    LOff := 0;
    for LIdx := 1 to LBlocks do
    begin
      LInLen := 0;
      if LIdx > 1 then
      begin
        Move(LPrev[0], LInput[0], 32);
        LInLen := 32;
      end;
      if Length(AInfo) > 0 then
      begin
        Move(AInfo[0], LInput[LInLen], Length(AInfo));
        Inc(LInLen, Length(AInfo));
      end;
      LInput[LInLen] := Byte(LIdx);
      Inc(LInLen);
      LT := CngHmacSha256(APrk.DataPtr, APrk.Size, @LInput[0], LInLen);
      LCopy := AOutLen - LOff;
      if LCopy > 32 then LCopy := 32;
      Move(LT[0], (Result.DataPtr + LOff)^, LCopy);
      LPrev := LT;
      Inc(LOff, LCopy);
    end;
  finally
    SecureZeroRawMemory(@LPrev[0], SizeOf(LPrev));
    SecureZeroRawMemory(@LT[0], SizeOf(LT));
    if Length(LInput) > 0 then
      SecureZeroRawMemory(@LInput[0], Length(LInput));
  end;
end;

function HkdfExpandSha256Bytes(const APrk: IDbSecretBuffer;
  const AInfo: TBytes; AOutLen: Integer): TBytes;
var
  LBuf: IDbSecretBuffer;
begin
  LBuf := HkdfExpandSha256IntoSecret(APrk, AInfo, AOutLen);
  try
    SetLength(Result, AOutLen);
    Move(LBuf.DataPtr^, Result[0], AOutLen);
  finally
    LBuf.Zeroize;
  end;
end;

function HkdfSha256IntoSecret(const ASalt, AIkm, AInfo: TBytes;
  AOutLen: Integer): IDbSecretBuffer;
var
  LSaltP, LIkmP: PByte;
  LPrk: IDbSecretBuffer;
begin
  if Length(ASalt) > 0 then LSaltP := @ASalt[0] else LSaltP := nil;
  if Length(AIkm) > 0 then LIkmP := @AIkm[0] else LIkmP := nil;
  LPrk := HkdfExtractSha256IntoSecret(LSaltP, Length(ASalt), LIkmP, Length(AIkm));
  try
    Result := HkdfExpandSha256IntoSecret(LPrk, AInfo, AOutLen);
  finally
    LPrk.Zeroize;
  end;
end;

function HkdfSha256BytesFromSecret(const AIkm: IDbSecretBuffer;
  const ASalt, AInfo: TBytes; AOutLen: Integer): TBytes;
var
  LSaltP: PByte;
  LPrk: IDbSecretBuffer;
begin
  if Length(ASalt) > 0 then LSaltP := @ASalt[0] else LSaltP := nil;
  LPrk := HkdfExtractSha256IntoSecret(LSaltP, Length(ASalt), AIkm.DataPtr, AIkm.Size);
  try
    Result := HkdfExpandSha256Bytes(LPrk, AInfo, AOutLen);
  finally
    LPrk.Zeroize;
  end;
end;

function CngAes256GcmSealWithSecret(const AKey: IDbSecretBuffer;
  const ANonce12: TBytes; const AAad, APlain: TBytes): TBytes;
var
  LAlg: BCRYPT_ALG_HANDLE;
  LKeyHandle: BCRYPT_KEY_HANDLE;
  LAuth: BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO;
  LMode: string;
  LRes: ULONG;
  LDummy: Byte;
  LAadP, LPlainP, LOutP: PByte;
  LTag: array[0..15] of Byte;
begin
  if (AKey = nil) or (AKey.Size <> 32) then
    raise EDbWanCryptoException.Create('AES-256-GCM key must be 32 bytes');
  if Length(ANonce12) <> 12 then
    raise EDbWanCryptoException.Create('AES-256-GCM nonce must be 12 bytes');
  LAlg := 0; LKeyHandle := 0;
  CheckStatus(BCryptOpenAlgorithmProvider(LAlg, BCRYPT_AES_ALGORITHM, nil, 0), 'OpenAES');
  try
    LMode := BCRYPT_CHAIN_MODE_GCM;
    CheckStatus(BCryptSetProperty(LAlg, BCRYPT_CHAINING_MODE,
      PByte(PChar(LMode)), (Length(LMode) + 1) * SizeOf(Char), 0), 'SetGCM');
    CheckStatus(BCryptGenerateSymmetricKey(LAlg, LKeyHandle, nil, 0,
      AKey.DataPtr, 32, 0), 'GenSymKey');
    try
      LDummy := 0;
      if Length(AAad) > 0 then LAadP := @AAad[0] else LAadP := nil;
      SetLength(Result, Length(APlain) + 16);
      if Length(APlain) > 0 then
      begin LPlainP := @APlain[0]; LOutP := @Result[0]; end
      else
      begin LPlainP := @LDummy; LOutP := @LDummy; end;
      FillChar(LAuth, SizeOf(LAuth), 0);
      LAuth.cbSize := SizeOf(LAuth);
      LAuth.dwInfoVersion := BCRYPT_INIT_AUTH_MODE_INFO_VERSION;
      LAuth.pbNonce := @ANonce12[0];
      LAuth.cbNonce := 12;
      LAuth.pbAuthData := LAadP;
      LAuth.cbAuthData := ULONG(Length(AAad));
      LAuth.pbTag := @LTag[0];
      LAuth.cbTag := 16;
      CheckStatus(BCryptEncrypt(LKeyHandle, LPlainP, ULONG(Length(APlain)), @LAuth,
        nil, 0, LOutP, ULONG(Length(APlain)), LRes, 0), 'BCryptEncrypt(GCM)');
      Move(LTag[0], Result[Length(APlain)], 16);
    finally
      BCryptDestroyKey(LKeyHandle);
    end;
  finally
    BCryptCloseAlgorithmProvider(LAlg, 0);
  end;
end;

function CngAes256GcmOpenWithSecret(const AKey: IDbSecretBuffer;
  const ANonce12: TBytes; const AAad, ACipherAndTag: TBytes): TBytes;
var
  LAlg: BCRYPT_ALG_HANDLE;
  LKeyHandle: BCRYPT_KEY_HANDLE;
  LAuth: BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO;
  LMode: string;
  LRes: ULONG;
  LPlainLen: Integer;
  LDummy: Byte;
  LAadP, LInP, LOutP: PByte;
  LTag: array[0..15] of Byte;
begin
  if (AKey = nil) or (AKey.Size <> 32) then
    raise EDbWanCryptoException.Create('AES-256-GCM key must be 32 bytes');
  if Length(ANonce12) <> 12 then
    raise EDbWanCryptoException.Create('AES-256-GCM nonce must be 12 bytes');
  if Length(ACipherAndTag) < 16 then
    raise EDbWanAuthException.Create('AES-256-GCM frame shorter than 16B tag');
  LPlainLen := Length(ACipherAndTag) - 16;
  Move(ACipherAndTag[LPlainLen], LTag[0], 16);
  LAlg := 0; LKeyHandle := 0;
  CheckStatus(BCryptOpenAlgorithmProvider(LAlg, BCRYPT_AES_ALGORITHM, nil, 0), 'OpenAES');
  try
    LMode := BCRYPT_CHAIN_MODE_GCM;
    CheckStatus(BCryptSetProperty(LAlg, BCRYPT_CHAINING_MODE,
      PByte(PChar(LMode)), (Length(LMode) + 1) * SizeOf(Char), 0), 'SetGCM');
    CheckStatus(BCryptGenerateSymmetricKey(LAlg, LKeyHandle, nil, 0,
      AKey.DataPtr, 32, 0), 'GenSymKey');
    try
      LDummy := 0;
      if Length(AAad) > 0 then LAadP := @AAad[0] else LAadP := nil;
      SetLength(Result, LPlainLen);
      if LPlainLen > 0 then
      begin LInP := @ACipherAndTag[0]; LOutP := @Result[0]; end
      else
      begin LInP := @LDummy; LOutP := @LDummy; end;
      FillChar(LAuth, SizeOf(LAuth), 0);
      LAuth.cbSize := SizeOf(LAuth);
      LAuth.dwInfoVersion := BCRYPT_INIT_AUTH_MODE_INFO_VERSION;
      LAuth.pbNonce := @ANonce12[0];
      LAuth.cbNonce := 12;
      LAuth.pbAuthData := LAadP;
      LAuth.cbAuthData := ULONG(Length(AAad));
      LAuth.pbTag := @LTag[0];
      LAuth.cbTag := 16;
      if BCryptDecrypt(LKeyHandle, LInP, ULONG(LPlainLen), @LAuth,
        nil, 0, LOutP, ULONG(LPlainLen), LRes, 0) <> STATUS_SUCCESS then
      begin
        if LPlainLen > 0 then SecureZeroRawMemory(@Result[0], LPlainLen);
        SetLength(Result, 0);
        raise EDbWanAuthException.Create('AES-256-GCM tag verification failed');
      end;
    finally
      BCryptDestroyKey(LKeyHandle);
    end;
  finally
    BCryptCloseAlgorithmProvider(LAlg, 0);
  end;
end;

procedure RunVerifiedEcdhKat(ACheckRawReverse: Boolean);
var
  LDA, LDB, LQAX, LQAY, LQBX, LQBY, LZBE, LZLE, LSalt, LExpPrk: TBytes;
  LPrivABlob, LPrk: IDbSecretBuffer;
  LPeerPub: TBytes65;
  LSalt32: TBytes32;
  LAlg: BCRYPT_ALG_HANDLE;
  LPrivH, LPubH: BCRYPT_KEY_HANDLE;
  LSecH: BCRYPT_SECRET_HANDLE;
  LPub72: array[0..71] of Byte;
  LRaw: array[0..31] of Byte;
  LRes: ULONG;
  I: Integer;
begin
  TryHexToBytes('c88f01f510d9ac3f70a292daa2316de544e9aab8afe84049c62a9c57862d1433', LDA);
  TryHexToBytes('dad0b65394221cf9b051e1feca5787d098dfe637fc90b9ef945d0c3772581180', LQAX);
  TryHexToBytes('5271a0461cdb8252d61f1c456fa3e59ab1f45b33accf5f58389e0577b8990bb3', LQAY);
  TryHexToBytes('c6ef9c5d78ae012a011164acb397ce2088685d8f06bf9be0b283ab46476bee53', LDB);
  TryHexToBytes('d12dfb5289c8d4f81208b70270398c342296970a0bccb74c736fc7554494bf63', LQBX);
  TryHexToBytes('56fbf3ca366cc23e8157854c13c58d6aac23f046ada30f8353e74f33039872ab', LQBY);
  TryHexToBytes('d6840f6b42f6edafd13116e0e12565202fef8e9ece7dce03812464d04b9442de', LZBE);
  TryHexToBytes('de42944bd064248103ce7dce9e8eef2f206525e1e01631d1afedf6426b0f84d6', LZLE);
  TryHexToBytes('4f352c0eaec542f008fc44e7823d9a21a0bb063334f6fa74bb2cd9576d47346a', LSalt);
  TryHexToBytes('795bef4b9d6889fbad869af9aab76b440e8ee234099fd7cbca8ca9516516770c', LExpPrk);

  LPrivABlob := AllocateSecretBuffer(104);
  try
    PULONG(LPrivABlob.DataPtr)^ := BCRYPT_ECDH_PRIVATE_P256_MAGIC;
    PULONG(LPrivABlob.DataPtr + 4)^ := 32;
    Move(LQAX[0], (LPrivABlob.DataPtr + 8)^, 32);
    Move(LQAY[0], (LPrivABlob.DataPtr + 40)^, 32);
    Move(LDA[0], (LPrivABlob.DataPtr + 72)^, 32);
    LPeerPub[0] := $04;
    Move(LQBX[0], LPeerPub[1], 32);
    Move(LQBY[0], LPeerPub[33], 32);
    Move(LSalt[0], LSalt32[0], 32);
    LPrk := EcdhP256ExtractPrk(LPrivABlob, LPeerPub, LSalt32);
    try
      if not ConstantTimeEqualPtr(LPrk.DataPtr, @LExpPrk[0], 32) then
        raise EDbWanCryptoException.Create('CNG ECDH BCRYPT_KDF_HMAC KAT mismatch');
    finally
      LPrk.Zeroize;
    end;

    if ACheckRawReverse then
    begin
      EncodePubBlob72(BCRYPT_ECDH_PUBLIC_P256_MAGIC, LPeerPub, LPub72);
      LAlg := 0; LPrivH := 0; LPubH := 0; LSecH := 0;
      CheckStatus(BCryptOpenAlgorithmProvider(LAlg, BCRYPT_ECDH_P256_ALGORITHM, nil, 0), 'KAT OpenECDH');
      try
        CheckStatus(BCryptImportKeyPair(LAlg, 0, BCRYPT_ECCPRIVATE_BLOB, LPrivH,
          LPrivABlob.DataPtr, 104, 0), 'KAT ImportPriv');
        try
          CheckStatus(BCryptImportKeyPair(LAlg, 0, BCRYPT_ECCPUBLIC_BLOB, LPubH,
            @LPub72[0], 72, 0), 'KAT ImportPub');
          try
            CheckStatus(BCryptSecretAgreement(LPrivH, LPubH, LSecH, 0), 'KAT Secret');
            try
              CheckStatus(BCryptDeriveKey(LSecH, BCRYPT_KDF_RAW_SECRET, nil, @LRaw[0], 32, LRes, 0),
                'KAT RawSecret');
              if not ConstantTimeEqualPtr(@LRaw[0], @LZLE[0], 32) then
                raise EDbWanCryptoException.Create('KAT raw secret LE mismatch');
              for I := 0 to 31 do
                if LRaw[31 - I] <> LZBE[I] then
                  raise EDbWanCryptoException.Create('KAT raw secret reverse != Z_BE');
            finally
              BCryptDestroySecret(LSecH);
            end;
          finally
            BCryptDestroyKey(LPubH);
          end;
        finally
          BCryptDestroyKey(LPrivH);
        end;
      finally
        BCryptCloseAlgorithmProvider(LAlg, 0);
      end;
    end;
  finally
    LPrivABlob.Zeroize;
    if Length(LDA) > 0 then SecureZeroRawMemory(@LDA[0], Length(LDA));
    if Length(LDB) > 0 then SecureZeroRawMemory(@LDB[0], Length(LDB));
  end;
end;

procedure RunRfc5869Case1;
var
  LIkm, LSalt, LInfo, LExpOkm, LGot: TBytes;
  LOut: IDbSecretBuffer;
begin
  SetLength(LIkm, 22); FillChar(LIkm[0], 22, $0B);
  TryHexToBytes('000102030405060708090a0b0c', LSalt);
  TryHexToBytes('f0f1f2f3f4f5f6f7f8f9', LInfo);
  TryHexToBytes('3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865', LExpOkm);
  LOut := HkdfSha256IntoSecret(LSalt, LIkm, LInfo, 42);
  try
    SetLength(LGot, 42);
    Move(LOut.DataPtr^, LGot[0], 42);
    if not ConstantTimeEqualPtr(@LGot[0], @LExpOkm[0], 42) then
      raise EDbWanCryptoException.Create('RFC 5869 Test Case 1 mismatch');
  finally
    LOut.Zeroize;
  end;
end;

procedure RunRfc5869Case3;
var
  LIkm, LSalt, LInfo, LExpOkm, LGot: TBytes;
  LOut: IDbSecretBuffer;
begin
  SetLength(LIkm, 22); FillChar(LIkm[0], 22, $0B);
  SetLength(LSalt, 0);
  SetLength(LInfo, 0);
  TryHexToBytes('8da4e775a563c18f715f802a063c5a31b8a11f5c5ee1879ec3454e5f3c738d2d9d201395faa4b61a96c8', LExpOkm);
  LOut := HkdfSha256IntoSecret(LSalt, LIkm, LInfo, 42);
  try
    SetLength(LGot, 42);
    Move(LOut.DataPtr^, LGot[0], 42);
    if not ConstantTimeEqualPtr(@LGot[0], @LExpOkm[0], 42) then
      raise EDbWanCryptoException.Create('RFC 5869 Test Case 3 mismatch');
  finally
    LOut.Zeroize;
  end;
end;

procedure RunWanCryptoSelfTest;
begin
  Assert(SizeOf(TBCryptBuffer) = 16, 'TBCryptBuffer must be 16 bytes on Win64');
  RunVerifiedEcdhKat(False);
  RunRfc5869Case1;
end;

procedure RunWanCryptoFullKatSuite;
var
  LPair: TDbP256KeyPair;
  LMsg: TBytes;
  LSig: TBytes64;
  LBadMagicRejected: Boolean;
  LDummySalt: TBytes32;
  LBadPrk: IDbSecretBuffer;
begin
  RunVerifiedEcdhKat(True);
  RunRfc5869Case1;
  RunRfc5869Case3;
  LPair := GenerateEcdsaP256KeyPair;
  try
    LMsg := TEncoding.UTF8.GetBytes('DBSYNC-WAN-V31-ECDSA-SELFTEST');
    LSig := EcdsaP256SignMessage64(LPair.PrivateBlob104, LMsg);
    if not EcdsaP256VerifyMessage64(LPair.PublicSec1_65, LMsg, LSig) then
      raise EDbWanCryptoException.Create('ECDSA P-256 self-sign verify failed');
    LSig[17] := LSig[17] xor $01;
    if EcdsaP256VerifyMessage64(LPair.PublicSec1_65, LMsg, LSig) then
      raise EDbWanCryptoException.Create('ECDSA P-256 accepted tampered signature');
    // Cross-purpose guard: ECS2 must never import into ECDH
    LBadMagicRejected := False;
    FillChar(LDummySalt, SizeOf(LDummySalt), $42);
    try
      LBadPrk := EcdhP256ExtractPrk(LPair.PrivateBlob104, LPair.PublicSec1_65, LDummySalt);
    except
      on EDbWanCryptoException do
        LBadMagicRejected := True;
    end;
    if not LBadMagicRejected then
      raise EDbWanCryptoException.Create('ECS2 key erroneously accepted by ECDH');
  finally
    LPair.Clear;
  end;
end;

end.
