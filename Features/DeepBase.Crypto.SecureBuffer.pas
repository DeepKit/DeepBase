unit DeepBase.Crypto.SecureBuffer;

{*******************************************************************************
  DeepBase.Crypto.SecureBuffer - Unmanaged Zeroizing RAM Buffer, Direct DPAPI
  & DBV3 Portable Password-Encrypted Identity Vault (PBKDF2 210k + AES-256-GCM)

  Gate 0:
  1. 复用检查：现有最近邻是 Core/DeepBase.Security.DPAPI.pas:TDPAPIHelper 与 Core/DeepBase.Crypto.Platform.pas。
  2. 不复用理由：TDPAPIHelper 仅收发引用计数 TBytes（存在别名残留风险）；WAN v3.1 需独占
     VirtualAlloc/VirtualLock 非托管缓冲、RtlSecureZeroMemory 直拷 DPAPI 与 DBV3 便携口令库。
  3. 落位：新路径是 DeepBase/AGENTS.md Layout 清单中的 Features（Features/DeepBase.Crypto.SecureBuffer.pas）。
*******************************************************************************}

interface

uses
  System.SysUtils,
  DeepBase.Sync.WanTypes;

function AllocateSecretBuffer(ASize: Integer): IDbSecretBuffer;
function CreateSecretBufferCopy(APtr: PByte; ASize: Integer): IDbSecretBuffer;
procedure SecureZeroRawMemory(APtr: Pointer; ASize: NativeUInt);

function DpapiProtectSecret(const ASecret: IDbSecretBuffer;
  const AEntropy: TBytes = nil): TBytes;
function DpapiUnprotectIntoSecret(const ACipher: TBytes;
  const AEntropy: TBytes = nil): IDbSecretBuffer;

function ExportSecretVaultDbv3(const ASecret: IDbSecretBuffer;
  const APassphrase: string; AIterations: Integer = DB_WAN_DBV3_PBKDF2_ITERS): TBytes;
function ImportSecretVaultDbv3(const AVaultBytes: TBytes;
  const APassphrase: string): IDbSecretBuffer;

implementation

uses
  Winapi.Windows,
  DeepBase.Crypto.Platform,
  DeepBase.Crypto.Random,
  DeepBase.Sync.WanCodec;

const
  CRYPTPROTECT_UI_FORBIDDEN_CONST = $01;
  ERROR_WORKING_SET_QUOTA_CONST = 1453;

type
  TWin32DataBlob = record
    cbData: DWORD;
    pbData: PByte;
  end;
  PWin32DataBlob = ^TWin32DataBlob;

function CryptProtectData(pDataIn: PWin32DataBlob; szDataDescr: PWideChar;
  pOptionalEntropy: PWin32DataBlob; pvReserved: Pointer; pPromptStruct: Pointer;
  dwFlags: DWORD; pDataOut: PWin32DataBlob): BOOL; stdcall; external 'crypt32.dll';

function CryptUnprotectData(pDataIn: PWin32DataBlob; ppszDataDescr: PPWideChar;
  pOptionalEntropy: PWin32DataBlob; pvReserved: Pointer; pPromptStruct: Pointer;
  dwFlags: DWORD; pDataOut: PWin32DataBlob): BOOL; stdcall; external 'crypt32.dll';

procedure RtlSecureZeroMemory(Ptr: Pointer; Cnt: NativeUInt);
var
  LP: PByte;
  I: NativeUInt;
begin
  if (Ptr = nil) or (Cnt = 0) then Exit;
  LP := PByte(Ptr);
  for I := 0 to Cnt - 1 do
  begin
    LP^ := 0;
    Inc(LP);
  end;
  MemoryBarrier;
end;

type
  TDbZeroizingSecretBuffer = class(TInterfacedObject, IDbSecretBuffer)
  private
    FMem: PByte;
    FSize: Integer;
    FAllocSize: NativeUInt;
    FLocked: Boolean;
    function GetDataPtr: PByte;
    function GetSize: Integer;
    function GetIsLockedInRam: Boolean;
  public
    constructor Create(ASize: Integer);
    destructor Destroy; override;
    procedure Zeroize;
  end;

procedure SecureZeroRawMemory(APtr: Pointer; ASize: NativeUInt);
begin
  if (APtr <> nil) and (ASize > 0) then
    RtlSecureZeroMemory(APtr, ASize);
end;

{ TDbZeroizingSecretBuffer }

constructor TDbZeroizingSecretBuffer.Create(ASize: Integer);
begin
  inherited Create;
  if ASize < 0 then
    raise EArgumentOutOfRangeException.Create('Secret buffer size cannot be negative');
  FSize := ASize;
  FMem := nil;
  FAllocSize := 0;
  FLocked := False;
  if ASize = 0 then Exit;
  FAllocSize := NativeUInt(ASize);
  FMem := VirtualAlloc(nil, FAllocSize, MEM_COMMIT or MEM_RESERVE, PAGE_READWRITE);
  if FMem = nil then
    raise EOutOfMemory.CreateFmt('VirtualAlloc(%d) failed for secret buffer', [ASize]);
  RtlSecureZeroMemory(FMem, FAllocSize);
  // G-10: VirtualLock is best-effort; tolerate working-set quota exhaustion.
  if VirtualLock(FMem, FAllocSize) then
    FLocked := True
  else if GetLastError = ERROR_WORKING_SET_QUOTA_CONST then
    FLocked := False;
end;

destructor TDbZeroizingSecretBuffer.Destroy;
begin
  if FMem <> nil then
  begin
    RtlSecureZeroMemory(FMem, FAllocSize);
    if FLocked then
      VirtualUnlock(FMem, FAllocSize);
    VirtualFree(FMem, 0, MEM_RELEASE);
    FMem := nil;
    FLocked := False;
  end;
  FSize := 0;
  FAllocSize := 0;
  inherited Destroy;
end;

function TDbZeroizingSecretBuffer.GetDataPtr: PByte;
begin
  Result := FMem;
end;

function TDbZeroizingSecretBuffer.GetSize: Integer;
begin
  Result := FSize;
end;

function TDbZeroizingSecretBuffer.GetIsLockedInRam: Boolean;
begin
  Result := FLocked;
end;

procedure TDbZeroizingSecretBuffer.Zeroize;
begin
  if (FMem <> nil) and (FAllocSize > 0) then
    RtlSecureZeroMemory(FMem, FAllocSize);
end;

function AllocateSecretBuffer(ASize: Integer): IDbSecretBuffer;
begin
  Result := TDbZeroizingSecretBuffer.Create(ASize);
end;

function CreateSecretBufferCopy(APtr: PByte; ASize: Integer): IDbSecretBuffer;
begin
  Result := AllocateSecretBuffer(ASize);
  if (ASize > 0) and (APtr <> nil) then
    Move(APtr^, Result.DataPtr^, ASize);
end;

function DpapiProtectSecret(const ASecret: IDbSecretBuffer;
  const AEntropy: TBytes): TBytes;
var
  LIn, LEnt, LOut: TWin32DataBlob;
  LPent: PWin32DataBlob;
begin
  if (ASecret = nil) or (ASecret.Size <= 0) then
    raise EDbWanCryptoException.Create('DPAPI input secret buffer is empty');
  LIn.cbData := DWORD(ASecret.Size);
  LIn.pbData := ASecret.DataPtr;
  if Length(AEntropy) > 0 then
  begin
    LEnt.cbData := DWORD(Length(AEntropy));
    LEnt.pbData := @AEntropy[0];
    LPent := @LEnt;
  end
  else
    LPent := nil;
  FillChar(LOut, SizeOf(LOut), 0);
  if not CryptProtectData(@LIn, nil, LPent, nil, nil, CRYPTPROTECT_UI_FORBIDDEN_CONST, @LOut) then
    raise EDbWanCryptoException.CreateFmt('CryptProtectData failed: %d', [GetLastError]);
  try
    SetLength(Result, LOut.cbData);
    if LOut.cbData > 0 then
      Move(LOut.pbData^, Result[0], LOut.cbData);
  finally
    if LOut.pbData <> nil then
    begin
      RtlSecureZeroMemory(LOut.pbData, LOut.cbData);
      LocalFree(HLOCAL(LOut.pbData));
    end;
  end;
end;

function DpapiUnprotectIntoSecret(const ACipher: TBytes;
  const AEntropy: TBytes): IDbSecretBuffer;
var
  LIn, LEnt, LOut: TWin32DataBlob;
  LPent: PWin32DataBlob;
begin
  if Length(ACipher) = 0 then
    raise EDbWanCryptoException.Create('DPAPI ciphertext is empty');
  LIn.cbData := DWORD(Length(ACipher));
  LIn.pbData := @ACipher[0];
  if Length(AEntropy) > 0 then
  begin
    LEnt.cbData := DWORD(Length(AEntropy));
    LEnt.pbData := @AEntropy[0];
    LPent := @LEnt;
  end
  else
    LPent := nil;
  FillChar(LOut, SizeOf(LOut), 0);
  if not CryptUnprotectData(@LIn, nil, LPent, nil, nil, CRYPTPROTECT_UI_FORBIDDEN_CONST, @LOut) then
    raise EDbWanCryptoException.Create(
      '本机 DPAPI 凭据解密失败（可能已被复制到其他电脑或不同 Windows 用户下，请使用口令备份文件恢复）');
  try
    Result := CreateSecretBufferCopy(LOut.pbData, Integer(LOut.cbData));
  finally
    if LOut.pbData <> nil then
    begin
      RtlSecureZeroMemory(LOut.pbData, LOut.cbData);
      LocalFree(HLOCAL(LOut.pbData));
    end;
  end;
end;

procedure DerivePbkdf2IntoSecret(const APassphrase: string; APtrSalt: PByte;
  ASaltLen, AIterations: Integer; const AOutKey: IDbSecretBuffer);
var
  LPwdBytes: TBytes;
  LAlg: BCRYPT_ALG_HANDLE;
  LStatus: NTSTATUS;
  LDummy: Byte;
  LPwdPtr: PByte;
begin
  if AIterations < 1 then
    raise EDbWanCryptoException.Create('PBKDF2 iterations must be >= 1');
  LPwdBytes := TEncoding.UTF8.GetBytes(APassphrase);
  try
    LDummy := 0;
    if Length(LPwdBytes) > 0 then LPwdPtr := @LPwdBytes[0] else LPwdPtr := @LDummy;
    LAlg := 0;
    LStatus := BCryptOpenAlgorithmProvider(LAlg, BCRYPT_SHA256_ALGORITHM, nil,
      BCRYPT_ALG_HANDLE_HMAC_FLAG);
    if LStatus <> STATUS_SUCCESS then
      raise EDbWanCryptoException.CreateFmt('Open SHA256-HMAC failed: %d', [LStatus]);
    try
      LStatus := BCryptDeriveKeyPBKDF2(LAlg, LPwdPtr, Length(LPwdBytes),
        APtrSalt, ASaltLen, UInt64(AIterations), AOutKey.DataPtr, AOutKey.Size, 0);
      if LStatus <> STATUS_SUCCESS then
        raise EDbWanCryptoException.CreateFmt('BCryptDeriveKeyPBKDF2 failed: %d', [LStatus]);
    finally
      BCryptCloseAlgorithmProvider(LAlg, 0);
    end;
  finally
    if Length(LPwdBytes) > 0 then
      RtlSecureZeroMemory(@LPwdBytes[0], Length(LPwdBytes));
  end;
end;

procedure LocalGcmCrypt(AEncrypt: Boolean; const AKey: IDbSecretBuffer;
  APtrNonce, APtrAad: PByte; AAadLen: Integer;
  APtrIn: PByte; AInLen: Integer; APtrOut, APtrTag: PByte);
var
  LAlg: BCRYPT_ALG_HANDLE;
  LKeyHandle: BCRYPT_KEY_HANDLE;
  LAuth: BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO;
  LStatus: NTSTATUS;
  LRes: ULONG;
  LDummy: Byte;
  LInP, LOutP: PByte;
  LMode: string;
begin
  LAlg := 0;
  LKeyHandle := 0;
  LStatus := BCryptOpenAlgorithmProvider(LAlg, BCRYPT_AES_ALGORITHM, nil, 0);
  if LStatus <> STATUS_SUCCESS then
    raise EDbWanCryptoException.CreateFmt('Open AES failed: %d', [LStatus]);
  try
    LMode := BCRYPT_CHAIN_MODE_GCM;
    LStatus := BCryptSetProperty(LAlg, BCRYPT_CHAINING_MODE,
      PByte(PChar(LMode)), (Length(LMode) + 1) * SizeOf(Char), 0);
    if LStatus <> STATUS_SUCCESS then
      raise EDbWanCryptoException.CreateFmt('Set GCM mode failed: %d', [LStatus]);
    LStatus := BCryptGenerateSymmetricKey(LAlg, LKeyHandle, nil, 0,
      AKey.DataPtr, ULONG(AKey.Size), 0);
    if LStatus <> STATUS_SUCCESS then
      raise EDbWanCryptoException.CreateFmt('GenerateSymmetricKey failed: %d', [LStatus]);
    try
      FillChar(LAuth, SizeOf(LAuth), 0);
      LAuth.cbSize := SizeOf(LAuth);
      LAuth.dwInfoVersion := BCRYPT_INIT_AUTH_MODE_INFO_VERSION;
      LAuth.pbNonce := APtrNonce;
      LAuth.cbNonce := 12;
      LAuth.pbAuthData := APtrAad;
      LAuth.cbAuthData := ULONG(AAadLen);
      LAuth.pbTag := APtrTag;
      LAuth.cbTag := 16;
      LDummy := 0;
      if AInLen > 0 then begin LInP := APtrIn; LOutP := APtrOut; end
      else begin LInP := @LDummy; LOutP := @LDummy; end;
      if AEncrypt then
        LStatus := BCryptEncrypt(LKeyHandle, LInP, ULONG(AInLen), @LAuth, nil, 0,
          LOutP, ULONG(AInLen), LRes, 0)
      else
        LStatus := BCryptDecrypt(LKeyHandle, LInP, ULONG(AInLen), @LAuth, nil, 0,
          LOutP, ULONG(AInLen), LRes, 0);
      if LStatus <> STATUS_SUCCESS then
        raise EDbWanCryptoException.Create('口令备份解密或认证失败（口令错误或文件已损坏）');
    finally
      BCryptDestroyKey(LKeyHandle);
    end;
  finally
    BCryptCloseAlgorithmProvider(LAlg, 0);
  end;
end;

function ExportSecretVaultDbv3(const ASecret: IDbSecretBuffer;
  const APassphrase: string; AIterations: Integer): TBytes;
const
  HDR_LEN = 4 + 4 + 16 + 12; // 36 bytes
var
  LSalt, LNonce: TBytes;
  LKey: IDbSecretBuffer;
  LTag: array[0..15] of Byte;
begin
  if (ASecret = nil) or (ASecret.Size <= 0) then
    raise EDbWanCryptoException.Create('Vault plaintext is empty');
  if Length(APassphrase) < 8 then
    raise EDbWanCryptoException.Create('便携备份口令至少需要 8 位字符');
  LSalt := CryptoRandomBytes(16);
  LNonce := CryptoRandomBytes(12);
  LKey := AllocateSecretBuffer(32);
  try
    DerivePbkdf2IntoSecret(APassphrase, @LSalt[0], 16, AIterations, LKey);
    SetLength(Result, HDR_LEN + ASecret.Size + 16);
    Move(DB_WAN_DBV3_MAGIC[0], Result[0], 4);
    WriteUInt32BE(Result, 4, Cardinal(AIterations));
    Move(LSalt[0], Result[8], 16);
    Move(LNonce[0], Result[24], 12);
    LocalGcmCrypt(True, LKey, @Result[24], @Result[0], HDR_LEN,
      ASecret.DataPtr, ASecret.Size, @Result[HDR_LEN], @LTag[0]);
    Move(LTag[0], Result[HDR_LEN + ASecret.Size], 16);
  finally
    LKey.Zeroize;
  end;
end;

function ImportSecretVaultDbv3(const AVaultBytes: TBytes;
  const APassphrase: string): IDbSecretBuffer;
const
  HDR_LEN = 36;
var
  LIters: Cardinal;
  LPlainLen: Integer;
  LKey: IDbSecretBuffer;
  LTag: array[0..15] of Byte;
begin
  if Length(AVaultBytes) < HDR_LEN + 16 then
    raise EDbWanCryptoException.Create('便携备份文件长度无效');
  if not CompareMem(@AVaultBytes[0], @DB_WAN_DBV3_MAGIC[0], 4) then
    raise EDbWanCryptoException.Create('便携备份文件头无效（非 DBV3）');
  LIters := ReadUInt32BE(AVaultBytes, 4);
  if (LIters < 10000) or (LIters > 2000000) then
    raise EDbWanCryptoException.Create('便携备份迭代次数超出安全边界');
  LPlainLen := Length(AVaultBytes) - HDR_LEN - 16;
  Result := AllocateSecretBuffer(LPlainLen);
  LKey := AllocateSecretBuffer(32);
  try
    DerivePbkdf2IntoSecret(APassphrase, @AVaultBytes[8], 16, Integer(LIters), LKey);
    Move(AVaultBytes[HDR_LEN + LPlainLen], LTag[0], 16);
    try
      LocalGcmCrypt(False, LKey, @AVaultBytes[24], @AVaultBytes[0], HDR_LEN,
        @AVaultBytes[HDR_LEN], LPlainLen, Result.DataPtr, @LTag[0]);
    except
      Result.Zeroize;
      raise;
    end;
  finally
    LKey.Zeroize;
  end;
end;

end.
