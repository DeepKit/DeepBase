{ ============================================================================
  DeepBase.AssetVault.CryptoSync - Windows CNG E2EE Vault & 409 Crash Barrier

  Exact spec guarantees (FINAL-SPEC §四.2):
  - Lazy dynamic load of Windows native bcrypt.dll (zero OpenSSL DLL added).
  - BCryptGenRandom 32-byte K_vault + AES-256-GCM (12B nonce + 16B tag).
  - Recovery code: 32B K_vault || 1B CRC-8(poly=$07) = 33 bytes (264 bits) ->
    exact 53 uppercase RFC 4648 unpadded Base32 chars (prefix 'DKVK1:'),
    trailing 1 padding bit strictly verified = 0. Identical payload for QR & paper.
  - 4-step crash-safe 409 barrier:
    1) Create conflict copy via FILE_CREATE_NEW + FlushFileBuffers + SHA-256 readback
    2) Atomically persist pending_conflict_upload in ledger BEFORE touching primary
    3) Atomically replace primary file with server copy (temp+flush+MOVEFILE_WRITE_THROUGH)
    4) Upload conflict copy; on 413/507 mark pending_quota_conflict with honest banner.
  Gate 0:
  1. 复用检查：现有最近邻是 Features/DeepBase.CloudSync.pas（通用明文/业务同步，
     无 Windows CNG AES-256-GCM、33B Base32 恢复码或 4 步 409 防丢稿屏障）。
  2. 不复用理由：私有云金库需客户端零知识端到端加密与防孤儿崩溃恢复屏障。
  3. 落位：DeepBase/Features/DeepBase.AssetVault.CryptoSync.pas（登记入 DeepBasePlatform.dpk）。
  ============================================================================ }

unit DeepBase.AssetVault.CryptoSync;

interface

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Hash,
  System.JSON,
  System.NetEncoding,
  DeepBase.AssetVault.LocalLedger;

const
  VAULT_KEY_BYTES = 32;
  VAULT_RECOVERY_RAW_BYTES = 33; // 32B K_vault + 1B CRC-8
  VAULT_RECOVERY_B32_CHARS = 53; // ceil(264 / 5) = 53 unpadded RFC4648 Base32 chars
  VAULT_RECOVERY_PREFIX = 'DKVK1:';
  VAULT_MAX_ITEM_BYTES = 65536;
  VAULT_MAX_USER_BYTES = 5 * 1024 * 1024;
  VAULT_NONCE_BYTES = 12;
  VAULT_TAG_BYTES = 16;

type
  TVaultUploadResponse = record
    HttpStatus: Integer; // 200 ok, 409 conflict, 413/507 quota full
    NewVer: Int64;
    ServerCurrentVer: Int64;
    ServerCiphertext: TBytes;
    ErrorMessage: string;
  end;

  TVaultUploadFunc = reference to function(const AObjectKey: string;
    AExpectedVer: Int64; const AAssetKind, ATeamScope: string;
    const ACiphertext: TBytes; const ACipherSha256: string): TVaultUploadResponse;

  TCrashPoint = (cpNone, cpAfterConflictFile, cpAfterLedgerMark);

  TVaultSyncOutcome = record
    Ok: Boolean;
    ConflictHandled: Boolean;
    QuotaFullPending: Boolean;
    ConflictFilePath: string;
    UserMessage: string;
    NewServerVer: Int64;
  end;

function VaultCrc8Poly07(const ABytes: TBytes; ALen: Integer): Byte;
function VaultBase32EncodeNoPad(const ABytes: TBytes): string;
function VaultBase32DecodeNoPadStrict(const AB32: string; out ABytes: TBytes;
  out AError: string): Boolean;
function VaultGenerateKey32(out AKey32: TBytes; out AError: string): Boolean;
function VaultEncodeRecoveryCode(const AKey32: TBytes; out ACode: string;
  out AError: string; AGrouped: Boolean = True): Boolean;
function VaultDecodeRecoveryCode(const ACode: string; out AKey32: TBytes;
  out AError: string): Boolean;
function VaultAes256GcmEncrypt(const AKey32, APlaintext, AAad: TBytes;
  out ACipherPacket: TBytes; out AError: string): Boolean;
function VaultAes256GcmDecrypt(const AKey32, ACipherPacket, AAad: TBytes;
  out APlaintext: TBytes; out AError: string): Boolean;

function VaultSyncUploadWith409Barrier(
  ALedger: TLocalAssetLedger;
  const AObjectKey, AAssetKind, ATeamScope, APrimaryFilePath: string;
  const AKey32: TBytes;
  AExpectedServerVer: Int64;
  const AUpload: TVaultUploadFunc;
  ASimulateCrash: TCrashPoint = cpNone): TVaultSyncOutcome;

implementation

uses
  System.StrUtils,
  System.DateUtils;

const
  B32_ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  STATUS_SUCCESS = 0;
  BCRYPT_RNG_ALG: PWideChar = 'RNG';
  BCRYPT_AES_ALG: PWideChar = 'AES';
  BCRYPT_CHAINING_MODE: PWideChar = 'ChainingMode';
  BCRYPT_CHAIN_MODE_GCM: PWideChar = 'ChainingModeGCM';
  BCRYPT_AUTH_MODE_INFO_VERSION = 1;

type
  NTSTATUS = Longint;
  BCRYPT_ALG_HANDLE = Pointer;
  BCRYPT_KEY_HANDLE = Pointer;

  BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO = record
    cbSize: ULONG;
    dwInfoVersion: ULONG;
    pbNonce: PUCHAR;
    cbNonce: ULONG;
    pbAuthData: PUCHAR;
    cbAuthData: ULONG;
    pbTag: PUCHAR;
    cbTag: ULONG;
    pbMacContext: PUCHAR;
    cbMacContext: ULONG;
    cbAAD: ULONG;
    cbData: UInt64;
    dwFlags: ULONG;
  end;
  PBCRYPT_AUTHENTICATED_CIPHER_MODE_INFO = ^BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO;

  TBCryptOpenAlgorithmProvider = function(out phAlgorithm: BCRYPT_ALG_HANDLE;
    pszAlgId, pszImplementation: PWideChar; dwFlags: ULONG): NTSTATUS; stdcall;
  TBCryptCloseAlgorithmProvider = function(hAlgorithm: BCRYPT_ALG_HANDLE;
    dwFlags: ULONG): NTSTATUS; stdcall;
  TBCryptSetProperty = function(hObject: Pointer; pszProperty: PWideChar;
    pbInput: PUCHAR; cbInput: ULONG; dwFlags: ULONG): NTSTATUS; stdcall;
  TBCryptGenerateSymmetricKey = function(hAlgorithm: BCRYPT_ALG_HANDLE;
    out phKey: BCRYPT_KEY_HANDLE; pbKeyObject: PUCHAR; cbKeyObject: ULONG;
    pbSecret: PUCHAR; cbSecret: ULONG; dwFlags: ULONG): NTSTATUS; stdcall;
  TBCryptDestroyKey = function(hKey: BCRYPT_KEY_HANDLE): NTSTATUS; stdcall;
  TBCryptEncrypt = function(hKey: BCRYPT_KEY_HANDLE; pbInput: PUCHAR; cbInput: ULONG;
    pPaddingInfo: Pointer; pbIV: PUCHAR; cbIV: ULONG; pbOutput: PUCHAR;
    cbOutput: ULONG; out pcbResult: ULONG; dwFlags: ULONG): NTSTATUS; stdcall;
  TBCryptDecrypt = function(hKey: BCRYPT_KEY_HANDLE; pbInput: PUCHAR; cbInput: ULONG;
    pPaddingInfo: Pointer; pbIV: PUCHAR; cbIV: ULONG; pbOutput: PUCHAR;
    cbOutput: ULONG; out pcbResult: ULONG; dwFlags: ULONG): NTSTATUS; stdcall;
  TBCryptGenRandom = function(hAlgorithm: BCRYPT_ALG_HANDLE; pbBuffer: PUCHAR;
    cbBuffer: ULONG; dwFlags: ULONG): NTSTATUS; stdcall;

var
  GBCryptLoaded: Boolean = False;
  GBCryptHandle: HMODULE = 0;
  FnOpenAlg: TBCryptOpenAlgorithmProvider = nil;
  FnCloseAlg: TBCryptCloseAlgorithmProvider = nil;
  FnSetProp: TBCryptSetProperty = nil;
  FnGenKey: TBCryptGenerateSymmetricKey = nil;
  FnDestroyKey: TBCryptDestroyKey = nil;
  FnEncrypt: TBCryptEncrypt = nil;
  FnDecrypt: TBCryptDecrypt = nil;
  FnGenRandom: TBCryptGenRandom = nil;

function EnsureBCryptLoaded(out AError: string): Boolean;
begin
  if GBCryptLoaded then
    Exit(True);
  AError := '';
  GBCryptHandle := LoadLibraryW('bcrypt.dll');
  if GBCryptHandle = 0 then
  begin
    AError := '无法加载系统 bcrypt.dll';
    Exit(False);
  end;
  @FnOpenAlg := GetProcAddress(GBCryptHandle, 'BCryptOpenAlgorithmProvider');
  @FnCloseAlg := GetProcAddress(GBCryptHandle, 'BCryptCloseAlgorithmProvider');
  @FnSetProp := GetProcAddress(GBCryptHandle, 'BCryptSetProperty');
  @FnGenKey := GetProcAddress(GBCryptHandle, 'BCryptGenerateSymmetricKey');
  @FnDestroyKey := GetProcAddress(GBCryptHandle, 'BCryptDestroyKey');
  @FnEncrypt := GetProcAddress(GBCryptHandle, 'BCryptEncrypt');
  @FnDecrypt := GetProcAddress(GBCryptHandle, 'BCryptDecrypt');
  @FnGenRandom := GetProcAddress(GBCryptHandle, 'BCryptGenRandom');
  GBCryptLoaded := Assigned(FnOpenAlg) and Assigned(FnCloseAlg) and
                   Assigned(FnSetProp) and Assigned(FnGenKey) and
                   Assigned(FnDestroyKey) and Assigned(FnEncrypt) and
                   Assigned(FnDecrypt) and Assigned(FnGenRandom);
  if not GBCryptLoaded then
    AError := '系统 bcrypt.dll 缺少 AES-GCM 接口';
  Result := GBCryptLoaded;
end;

function VaultCrc8Poly07(const ABytes: TBytes; ALen: Integer): Byte;
var
  I, Bit: Integer;
begin
  Result := 0;
  for I := 0 to ALen - 1 do
  begin
    Result := Result xor ABytes[I];
    for Bit := 0 to 7 do
      if (Result and $80) <> 0 then
        Result := Byte((Result shl 1) xor $07)
      else
        Result := Byte(Result shl 1);
  end;
end;

function VaultBase32EncodeNoPad(const ABytes: TBytes): string;
var
  Buf: Cardinal;
  BitsLeft, I: Integer;
  SB: TStringBuilder;
begin
  SB := TStringBuilder.Create((Length(ABytes) * 8 + 4) div 5);
  try
    Buf := 0;
    BitsLeft := 0;
    for I := 0 to High(ABytes) do
    begin
      Buf := (Buf shl 8) or ABytes[I];
      Inc(BitsLeft, 8);
      while BitsLeft >= 5 do
      begin
        Dec(BitsLeft, 5);
        SB.Append(B32_ALPHABET[((Buf shr BitsLeft) and $1F) + 1]);
      end;
    end;
    if BitsLeft > 0 then
      SB.Append(B32_ALPHABET[((Buf shl (5 - BitsLeft)) and $1F) + 1]);
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

function VaultBase32DecodeNoPadStrict(const AB32: string; out ABytes: TBytes;
  out AError: string): Boolean;
var
  Buf: Cardinal;
  BitsLeft, I, Val, OutIdx: Integer;
  Ch: Char;
begin
  Result := False;
  ABytes := nil;
  AError := '';
  if Length(AB32) <> VAULT_RECOVERY_B32_CHARS then
  begin
    AError := Format('恢复码有效字符必须严格为 %d 位（当前 %d 位）',
      [VAULT_RECOVERY_B32_CHARS, Length(AB32)]);
    Exit;
  end;
  SetLength(ABytes, VAULT_RECOVERY_RAW_BYTES);
  Buf := 0;
  BitsLeft := 0;
  OutIdx := 0;
  for I := 1 to Length(AB32) do
  begin
    Ch := AB32[I];
    Val := Pos(Ch, B32_ALPHABET) - 1;
    if Val < 0 then
    begin
      AError := '恢复码包含非法字符：' + Ch;
      ABytes := nil;
      Exit;
    end;
    Buf := (Buf shl 5) or Cardinal(Val);
    Inc(BitsLeft, 5);
    if BitsLeft >= 8 then
    begin
      Dec(BitsLeft, 8);
      ABytes[OutIdx] := Byte((Buf shr BitsLeft) and $FF);
      Inc(OutIdx);
    end;
  end;
  // For 33 bytes (264 bits), 53 Base32 chars carry 265 bits -> trailing 1 pad bit MUST be 0.
  if (BitsLeft <> 1) or ((Buf and 1) <> 0) or (OutIdx <> VAULT_RECOVERY_RAW_BYTES) then
  begin
    AError := '恢复码校验位异常（末位填充比特非 0）';
    ABytes := nil;
    Exit;
  end;
  Result := True;
end;

function VaultGenerateKey32(out AKey32: TBytes; out AError: string): Boolean;
var
  Alg: BCRYPT_ALG_HANDLE;
begin
  Result := False;
  AKey32 := nil;
  if not EnsureBCryptLoaded(AError) then Exit;
  Alg := nil;
  if FnOpenAlg(Alg, BCRYPT_RNG_ALG, nil, 0) <> STATUS_SUCCESS then
  begin
    AError := '无法打开系统随机数提供器';
    Exit;
  end;
  try
    SetLength(AKey32, VAULT_KEY_BYTES);
    if FnGenRandom(Alg, @AKey32[0], VAULT_KEY_BYTES, 0) <> STATUS_SUCCESS then
    begin
      AError := '生成安全密钥失败';
      AKey32 := nil;
      Exit;
    end;
    Result := True;
  finally
    FnCloseAlg(Alg, 0);
  end;
end;

function FormatGroupedCode(const ARaw53: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to Length(ARaw53) do
  begin
    if (I > 1) and (((I - 1) mod 5) = 0) then
      Result := Result + '-';
    Result := Result + ARaw53[I];
  end;
end;

function VaultEncodeRecoveryCode(const AKey32: TBytes; out ACode: string;
  out AError: string; AGrouped: Boolean): Boolean;
var
  Raw33: TBytes;
  B32: string;
begin
  Result := False;
  ACode := '';
  AError := '';
  if Length(AKey32) <> VAULT_KEY_BYTES then
  begin
    AError := '主密钥必须为 32 字节';
    Exit;
  end;
  SetLength(Raw33, VAULT_RECOVERY_RAW_BYTES);
  Move(AKey32[0], Raw33[0], VAULT_KEY_BYTES);
  Raw33[VAULT_KEY_BYTES] := VaultCrc8Poly07(Raw33, VAULT_KEY_BYTES);
  B32 := VaultBase32EncodeNoPad(Raw33);
  if Length(B32) <> VAULT_RECOVERY_B32_CHARS then
  begin
    AError := 'Base32 编码长度异常';
    Exit;
  end;
  if AGrouped then
    ACode := VAULT_RECOVERY_PREFIX + FormatGroupedCode(B32)
  else
    ACode := VAULT_RECOVERY_PREFIX + B32;
  Result := True;
end;

function VaultDecodeRecoveryCode(const ACode: string; out AKey32: TBytes;
  out AError: string): Boolean;
var
  Clean, Compact: string;
  Raw33: TBytes;
  Ch: Char;
  ExpectedCrc: Byte;
begin
  Result := False;
  AKey32 := nil;
  AError := '';
  Clean := UpperCase(Trim(ACode));
  if not Clean.StartsWith(VAULT_RECOVERY_PREFIX) then
  begin
    AError := '恢复码必须以 DKVK1: 开头';
    Exit;
  end;
  Delete(Clean, 1, Length(VAULT_RECOVERY_PREFIX));
  Compact := '';
  for Ch in Clean do
    if (Ch <> '-') and (Ch <> ' ') and (Ch <> #9) and (Ch <> #13) and (Ch <> #10) then
      Compact := Compact + Ch;
  if not VaultBase32DecodeNoPadStrict(Compact, Raw33, AError) then
    Exit;
  ExpectedCrc := VaultCrc8Poly07(Raw33, VAULT_KEY_BYTES);
  if Raw33[VAULT_KEY_BYTES] <> ExpectedCrc then
  begin
    AError := '恢复码校验失败，可能有抄错或漏字，请重新核对';
    Exit;
  end;
  SetLength(AKey32, VAULT_KEY_BYTES);
  Move(Raw33[0], AKey32[0], VAULT_KEY_BYTES);
  Result := True;
end;

function OpenAesGcmKey(const AKey32: TBytes; out AAlg: BCRYPT_ALG_HANDLE;
  out AHKey: BCRYPT_KEY_HANDLE; out AError: string): Boolean;
var
  ModeBytes: TBytes;
begin
  Result := False;
  AAlg := nil;
  AHKey := nil;
  if Length(AKey32) <> VAULT_KEY_BYTES then
  begin
    AError := 'AES-256 密钥长度必须为 32 字节';
    Exit;
  end;
  if not EnsureBCryptLoaded(AError) then Exit;
  if FnOpenAlg(AAlg, BCRYPT_AES_ALG, nil, 0) <> STATUS_SUCCESS then
  begin
    AError := '打开 AES 算法失败';
    Exit;
  end;
  SetLength(ModeBytes, (Length(BCRYPT_CHAIN_MODE_GCM) + 1) * SizeOf(WideChar));
  Move(BCRYPT_CHAIN_MODE_GCM^, ModeBytes[0], Length(ModeBytes));
  if FnSetProp(AAlg, BCRYPT_CHAINING_MODE, @ModeBytes[0], ULONG(Length(ModeBytes)), 0) <> STATUS_SUCCESS then
  begin
    FnCloseAlg(AAlg, 0);
    AAlg := nil;
    AError := '设置 AES-GCM 模式失败';
    Exit;
  end;
  if FnGenKey(AAlg, AHKey, nil, 0, @AKey32[0], VAULT_KEY_BYTES, 0) <> STATUS_SUCCESS then
  begin
    FnCloseAlg(AAlg, 0);
    AAlg := nil;
    AError := '导入对称密钥失败';
    Exit;
  end;
  Result := True;
end;

function VaultAes256GcmEncrypt(const AKey32, APlaintext, AAad: TBytes;
  out ACipherPacket: TBytes; out AError: string): Boolean;
var
  Alg, RngAlg: BCRYPT_ALG_HANDLE;
  HKey: BCRYPT_KEY_HANDLE;
  Nonce, Tag, CipherOnly: TBytes;
  AuthInfo: BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO;
  ResLen: ULONG;
  PtPtr, AadPtr, CtPtr: PUCHAR;
begin
  Result := False;
  ACipherPacket := nil;
  if not OpenAesGcmKey(AKey32, Alg, HKey, AError) then Exit;
  try
    SetLength(Nonce, VAULT_NONCE_BYTES);
    SetLength(Tag, VAULT_TAG_BYTES);
    RngAlg := nil;
    if FnOpenAlg(RngAlg, BCRYPT_RNG_ALG, nil, 0) <> STATUS_SUCCESS then
    begin
      AError := '打开随机数失败';
      Exit;
    end;
    try
      if FnGenRandom(RngAlg, @Nonce[0], VAULT_NONCE_BYTES, 0) <> STATUS_SUCCESS then
      begin
        AError := '生成 Nonce 失败';
        Exit;
      end;
    finally
      FnCloseAlg(RngAlg, 0);
    end;

    SetLength(CipherOnly, Length(APlaintext));
    FillChar(AuthInfo, SizeOf(AuthInfo), 0);
    AuthInfo.cbSize := SizeOf(AuthInfo);
    AuthInfo.dwInfoVersion := BCRYPT_AUTH_MODE_INFO_VERSION;
    AuthInfo.pbNonce := @Nonce[0];
    AuthInfo.cbNonce := VAULT_NONCE_BYTES;
    AuthInfo.pbTag := @Tag[0];
    AuthInfo.cbTag := VAULT_TAG_BYTES;
    if Length(AAad) > 0 then AadPtr := @AAad[0] else AadPtr := nil;
    AuthInfo.pbAuthData := AadPtr;
    AuthInfo.cbAuthData := ULONG(Length(AAad));
    if Length(APlaintext) > 0 then PtPtr := @APlaintext[0] else PtPtr := nil;
    if Length(CipherOnly) > 0 then CtPtr := @CipherOnly[0] else CtPtr := nil;
    ResLen := 0;
    if FnEncrypt(HKey, PtPtr, ULONG(Length(APlaintext)), @AuthInfo,
      nil, 0, CtPtr, ULONG(Length(CipherOnly)), ResLen, 0) <> STATUS_SUCCESS then
    begin
      AError := 'AES-256-GCM 加密失败';
      Exit;
    end;
    SetLength(ACipherPacket, VAULT_NONCE_BYTES + VAULT_TAG_BYTES + Length(CipherOnly));
    Move(Nonce[0], ACipherPacket[0], VAULT_NONCE_BYTES);
    Move(Tag[0], ACipherPacket[VAULT_NONCE_BYTES], VAULT_TAG_BYTES);
    if Length(CipherOnly) > 0 then
      Move(CipherOnly[0], ACipherPacket[VAULT_NONCE_BYTES + VAULT_TAG_BYTES], Length(CipherOnly));
    Result := True;
  finally
    FnDestroyKey(HKey);
    FnCloseAlg(Alg, 0);
  end;
end;

function VaultAes256GcmDecrypt(const AKey32, ACipherPacket, AAad: TBytes;
  out APlaintext: TBytes; out AError: string): Boolean;
var
  Alg: BCRYPT_ALG_HANDLE;
  HKey: BCRYPT_KEY_HANDLE;
  Nonce, Tag, CipherOnly: TBytes;
  AuthInfo: BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO;
  ResLen, CipherLen: ULONG;
  AadPtr, CtPtr, PtPtr: PUCHAR;
begin
  Result := False;
  APlaintext := nil;
  if Length(ACipherPacket) < (VAULT_NONCE_BYTES + VAULT_TAG_BYTES) then
  begin
    AError := '密文包过短或已损坏';
    Exit;
  end;
  if not OpenAesGcmKey(AKey32, Alg, HKey, AError) then Exit;
  try
    SetLength(Nonce, VAULT_NONCE_BYTES);
    SetLength(Tag, VAULT_TAG_BYTES);
    Move(ACipherPacket[0], Nonce[0], VAULT_NONCE_BYTES);
    Move(ACipherPacket[VAULT_NONCE_BYTES], Tag[0], VAULT_TAG_BYTES);
    CipherLen := ULONG(Length(ACipherPacket) - VAULT_NONCE_BYTES - VAULT_TAG_BYTES);
    SetLength(CipherOnly, CipherLen);
    if CipherLen > 0 then
      Move(ACipherPacket[VAULT_NONCE_BYTES + VAULT_TAG_BYTES], CipherOnly[0], CipherLen);
    SetLength(APlaintext, CipherLen);

    FillChar(AuthInfo, SizeOf(AuthInfo), 0);
    AuthInfo.cbSize := SizeOf(AuthInfo);
    AuthInfo.dwInfoVersion := BCRYPT_AUTH_MODE_INFO_VERSION;
    AuthInfo.pbNonce := @Nonce[0];
    AuthInfo.cbNonce := VAULT_NONCE_BYTES;
    AuthInfo.pbTag := @Tag[0];
    AuthInfo.cbTag := VAULT_TAG_BYTES;
    if Length(AAad) > 0 then AadPtr := @AAad[0] else AadPtr := nil;
    AuthInfo.pbAuthData := AadPtr;
    AuthInfo.cbAuthData := ULONG(Length(AAad));
    if CipherLen > 0 then begin CtPtr := @CipherOnly[0]; PtPtr := @APlaintext[0]; end
    else begin CtPtr := nil; PtPtr := nil; end;
    ResLen := 0;
    if FnDecrypt(HKey, CtPtr, CipherLen, @AuthInfo,
      nil, 0, PtPtr, CipherLen, ResLen, 0) <> STATUS_SUCCESS then
    begin
      APlaintext := nil;
      AError := '解密失败（恢复码不匹配或密文被篡改）';
      Exit;
    end;
    Result := True;
  finally
    FnDestroyKey(HKey);
    FnCloseAlg(Alg, 0);
  end;
end;

function WriteCreateNewDurableVerifySha(const APath: string; const ABytes: TBytes;
  out ASha256: string): Boolean;
var
  H: THandle;
  Written: DWORD;
  ReadBack: TBytes;
begin
  Result := False;
  // Raw byte hashing matches binary content identically.
  var Hasher := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  if Length(ABytes) > 0 then
    Hasher.Update(ABytes, Length(ABytes));
  ASha256 := LowerCase(Hasher.HashAsString);

  H := CreateFileW(PWideChar(APath), GENERIC_WRITE, 0, nil, CREATE_NEW,
    FILE_ATTRIBUTE_NORMAL or FILE_FLAG_WRITE_THROUGH, 0);
  if H = INVALID_HANDLE_VALUE then
    Exit(False);
  try
    Written := 0;
    if Length(ABytes) > 0 then
      if (not WriteFile(H, ABytes[0], DWORD(Length(ABytes)), Written, nil)) or
         (Written <> DWORD(Length(ABytes))) then
        Exit(False);
    if not FlushFileBuffers(H) then
      Exit(False);
  finally
    CloseHandle(H);
  end;
  // Readback SHA-256 verification before advancing ledger barrier.
  ReadBack := TFile.ReadAllBytes(APath);
  Hasher := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  if Length(ReadBack) > 0 then
    Hasher.Update(ReadBack, Length(ReadBack));
  Result := LowerCase(Hasher.HashAsString) = ASha256;
end;

function ReplaceFileAtomicDurable(const ATargetPath: string; const ABytes: TBytes): Boolean;
var
  Tmp: string;
  FS: TFileStream;
begin
  Result := False;
  Tmp := ATargetPath + '.tmp';
  try
    FS := TFileStream.Create(Tmp, fmCreate or fmShareExclusive);
    try
      if Length(ABytes) > 0 then
        FS.WriteBuffer(ABytes[0], Length(ABytes));
      FlushFileBuffers(FS.Handle);
    finally
      FS.Free;
    end;
    Result := MoveFileExW(PWideChar(Tmp), PWideChar(ATargetPath),
      MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH);
    if not Result then
      try TFile.Delete(Tmp); except end;
  except
    if TFile.Exists(Tmp) then
      try TFile.Delete(Tmp); except end;
    Result := False;
  end;
end;

function Sha256Bytes(const ABytes: TBytes): string;
var
  H: THashSHA2;
begin
  H := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  if Length(ABytes) > 0 then
    H.Update(ABytes, Length(ABytes));
  Result := LowerCase(H.HashAsString);
end;

function VaultSyncUploadWith409Barrier(
  ALedger: TLocalAssetLedger;
  const AObjectKey, AAssetKind, ATeamScope, APrimaryFilePath: string;
  const AKey32: TBytes;
  AExpectedServerVer: Int64;
  const AUpload: TVaultUploadFunc;
  ASimulateCrash: TCrashPoint): TVaultSyncOutcome;
var
  LocalPlain, Aad, LocalCipher, ServerPlain: TBytes;
  Err, ConflictKey, ConflictPath, ConflictSha, ServerCipherSha: string;
  Resp, ConflictResp: TVaultUploadResponse;
  ConflictEntry: TVaultAssetEntry;
begin
  Result := Default(TVaultSyncOutcome);
  if not TFile.Exists(APrimaryFilePath) then
  begin
    Result.UserMessage := '本机文件不存在，无法同步';
    Exit;
  end;
  LocalPlain := TFile.ReadAllBytes(APrimaryFilePath);
  Aad := TEncoding.UTF8.GetBytes(AObjectKey + '|' + AAssetKind + '|' + ATeamScope);
  if not VaultAes256GcmEncrypt(AKey32, LocalPlain, Aad, LocalCipher, Err) then
  begin
    Result.UserMessage := Err;
    Exit;
  end;
  if Length(LocalCipher) > VAULT_MAX_ITEM_BYTES then
  begin
    Result.UserMessage := '单条密文超过 64 KB 上限，云金库拒绝上传原片或大文件';
    Exit;
  end;

  Resp := AUpload(AObjectKey, AExpectedServerVer, AAssetKind, ATeamScope,
    LocalCipher, Sha256Bytes(LocalCipher));
  if Resp.HttpStatus = 200 then
  begin
    ALedger.UpdateSyncState(AObjectKey, assSynced, Resp.NewVer);
    Result.Ok := True;
    Result.NewServerVer := Resp.NewVer;
    Result.UserMessage := '已加密同步到私有云金库';
    Exit;
  end;
  if (Resp.HttpStatus = 413) or (Resp.HttpStatus = 507) then
  begin
    ALedger.UpdateSyncState(AObjectKey, assPendingQuotaConflict);
    Result.QuotaFullPending := True;
    Result.UserMessage := '云端 5 MB 空间已满，改动已稳妥保存在本机，清理旧版本后点重试即可上传';
    Exit;
  end;
  if Resp.HttpStatus <> 409 then
  begin
    Result.UserMessage := IfThen(Resp.ErrorMessage <> '', Resp.ErrorMessage, '同步暂时失败，本机文件未改动');
    Exit;
  end;

  // === 4-Step Crash-Safe 409 Barrier (FINAL-SPEC §四.2.4) ===
  Result.ConflictHandled := True;
  ConflictKey := Format('%s-conflict-%s-%s', [
    AObjectKey,
    FormatDateTime('yyyymmddhhnnsszzz', Now),
    Copy(LowerCase(TGUID.NewGuid.ToString.Replace('{', '').Replace('}', '').Replace('-', '')), 1, 8)]);
  ConflictPath := TPath.Combine(ALedger.VaultDir, ConflictKey + '.json');
  Result.ConflictFilePath := ConflictPath;

  // Step 1: Write unique conflict copy (CREATE_NEW + FlushFileBuffers + SHA-256 readback).
  if not WriteCreateNewDurableVerifySha(ConflictPath, LocalPlain, ConflictSha) then
  begin
    Result.UserMessage := '创建本机冲突副本失败，已保留原文件未覆盖';
    Exit;
  end;
  if ASimulateCrash = cpAfterConflictFile then
  begin
    Result.UserMessage := 'SIMULATED_CRASH_AFTER_CONFLICT_FILE';
    Exit;
  end;

  // Step 2: Atomically commit pending_conflict_upload BEFORE touching primary file!
  ConflictEntry := Default(TVaultAssetEntry);
  ConflictEntry.ObjectKey := ConflictKey;
  ConflictEntry.Kind := akConflictCopy;
  ConflictEntry.Title := '冲突副本：' + AObjectKey;
  ConflictEntry.AppId := 'deepkit';
  ConflictEntry.LocalFilePath := ConflictPath;
  ConflictEntry.ContentSha256 := ConflictSha;
  ConflictEntry.SizeBytes := Length(LocalPlain);
  ConflictEntry.SyncState := assPendingConflictUpload;
  if not ALedger.UpsertAsset(ConflictEntry) then
  begin
    Result.UserMessage := '写入冲突台账失败，已保留原文件未覆盖';
    Exit;
  end;
  if ASimulateCrash = cpAfterLedgerMark then
  begin
    Result.UserMessage := 'SIMULATED_CRASH_AFTER_LEDGER_MARK';
    Exit;
  end;

  // Step 3: Atomically replace primary file with decrypted server version.
  if Length(Resp.ServerCiphertext) > 0 then
  begin
    if not VaultAes256GcmDecrypt(AKey32, Resp.ServerCiphertext, Aad, ServerPlain, Err) then
    begin
      Result.UserMessage := '服务端最新版本解密失败，本机原稿与冲突副本均已保留：' + Err;
      Exit;
    end;
    if not ReplaceFileAtomicDurable(APrimaryFilePath, ServerPlain) then
    begin
      Result.UserMessage := '更新本机主本失败，本机冲突副本已完整保留';
      Exit;
    end;
    ALedger.UpdateSyncState(AObjectKey, assSynced, Resp.ServerCurrentVer);
  end;

  // Step 4: Upload conflict copy; handle 413/507 quota-full honestly.
  ServerCipherSha := Sha256Bytes(LocalCipher);
  ConflictResp := AUpload(ConflictKey, 0, 'conflict_copy', ATeamScope, LocalCipher, ServerCipherSha);
  if ConflictResp.HttpStatus = 200 then
  begin
    ALedger.UpdateSyncState(ConflictKey, assSynced, ConflictResp.NewVer);
    Result.Ok := True;
    Result.NewServerVer := Resp.ServerCurrentVer;
    Result.UserMessage := '检测到多机同时修改：已保留最新版并安全上传本机冲突副本，零丢稿';
  end
  else if (ConflictResp.HttpStatus = 413) or (ConflictResp.HttpStatus = 507) then
  begin
    ALedger.UpdateSyncState(ConflictKey, assPendingQuotaConflict);
    Result.QuotaFullPending := True;
    Result.UserMessage := '云端 5 MB 空间已满，改动已稳妥保存在本机冲突副本，清理旧版本后点重试即可上传';
  end
  else
  begin
    Result.UserMessage := '本机冲突副本已安全保存，网络恢复后可一键重试上传';
  end;
end;

end.
