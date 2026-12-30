unit DeepBase.Sync.WanTransport;

{*******************************************************************************
  DeepBase.Sync.WanTransport - DBW3 Authenticated Multiplexed Session,
  Bilateral Confirm Ceremony, Token-Bucket Pacer & In-Flight Hash-Verified Sync

  Gate 0:
  1. 复用检查：现有最近邻是 Features/DeepBase.Sync.LanTransport.pas。
  2. 不复用理由：LanTransport 采用串行 SendRpc 与私网 HMAC 握手；WAN v3.1 需 DBW3
     24B AAD 帧、ECDH-P256 前向保密、156B 双边确认、ftCloseFinal 截断防护、8 MiB 窗口与
     读时逐块哈希防途中突变。
  3. 落位：新路径是 DeepBase/AGENTS.md Layout 清单中的 Features（Features/DeepBase.Sync.WanTransport.pas）。
*******************************************************************************}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.SyncObjs,
  DeepBase.Sync.Types,
  DeepBase.Sync.WanTypes,
  DeepBase.Crypto.CNGEcc,
  DeepBase.Sync.WanManifest;

type
  TDbWanHandshakeResult = record
    PeerDeviceId: TBytes16;
    PeerStaticPub65: TBytes65;
    TranscriptHash: TBytes32;
    Sas6Digits: string;
    PairSecretIfConfirmed: IDbSecretBuffer;
    EndpointDesc: string;
  end;

  TDbWanTokenBucket = class
  private
    FRateBytesPerSec: Int64;
    FTokens: Double;
    FLastTick: UInt64;
    FLock: TCriticalSection;
  public
    constructor Create(ARateBytesPerSec: Int64);
    destructor Destroy; override;
    procedure Consume(ABytes: Integer);
  end;

  TDbWanUploadAbortReason = (
    afrNone,
    afrSourceMutatedInFlight,
    afrSourceMissing,
    afrRemoteRejected,
    afrHotFileCoolingOff
  );

  /// <summary>Encrypted DBW3 session running strictly over IDbSyncByteStream.</summary>
  TDbWanSession = class
  private
    FStream: IDbSyncByteStream;
    FIsInitiator: Boolean;
    FTxKey: IDbSecretBuffer;
    FRxKey: IDbSecretBuffer;
    FTxPrefix: array[0..3] of Byte;
    FRxPrefix: array[0..3] of Byte;
    FPrk: IDbSecretBuffer;
    FTxSeq: UInt64;
    FRxSeq: UInt64;
    FNextRequestId: Cardinal;
    FPadControl4KiB: Boolean;
    FCloseFinalReceived: Boolean;
    FClosed: Boolean;
    FTranscriptHash: TBytes32;
    FPairSessionId: TBytes16;
    FPeerDeviceId: TBytes16;
    FPeerStaticPub65: TBytes65;
    FSas6: string;
    FUploadLimiter: TDbWanTokenBucket;
    FDownloadLimiter: TDbWanTokenBucket;
    FSendLock: TCriticalSection;
    FRecvLock: TCriticalSection;
    procedure DeriveDirectionalKeys(const APrk: IDbSecretBuffer);
    procedure SendRawPlain(const AData: TBytes; ATimeoutMs: Integer);
    function RecvRawPlain(AMaxLen, ATimeoutMs: Integer): TBytes;
  public
    constructor Create(const AStream: IDbSyncByteStream; AIsInitiator: Boolean;
      AUpRateBps: Int64 = 0; ADownRateBps: Int64 = 0;
      APadControl4KiB: Boolean = False);
    destructor Destroy; override;

    procedure PerformHandshake(const ALocalIdentity: TDbP256KeyPair;
      const APairSessionId: TBytes16;
      AIsPairingMode: Boolean;
      AHasPinnedPeer: Boolean;
      const APinnedPeerPub65: TBytes65;
      ATimeoutMs: Integer = 15000);

    procedure SendFrame(AFrameType: Byte; ARequestId: Cardinal;
      const APayload: TBytes; ATimeoutMs: Integer = 30000);
    function RecvFrame(out AFrameType: Byte; out ARequestId: Cardinal;
      out APayload: TBytes; ATimeoutMs: Integer = 30000): Boolean;

    procedure SendPairConfirm(const ALocalIdentity: TDbP256KeyPair;
      ALocalRole: Byte; ATimeoutMs: Integer = 15000);
    function WaitAndVerifyPeerConfirm(AExpectedPeerRole: Byte;
      ATimeoutMs: Integer = 120000): Boolean;
    procedure SendPairCommitAck(ATimeoutMs: Integer = 10000);
    function WaitPairCommitAck(ATimeoutMs: Integer = 15000): Boolean;
    function DeriveCommittedPairSecret: IDbSecretBuffer;

    procedure SendCloseFinal(AReason: Byte = DBW3_CLOSE_NORMAL);
    function NeedsKeyRotation: Boolean;
    function ExpectCloseFinal(ATimeoutMs: Integer = 10000): Boolean;
    procedure AbortAndZeroize;

    function UploadFileInFlightVerified(const ALocalRoot: string;
      const AEntry: TDbSyncFileEntry; const AExpectedBaseSha256: string;
      ABaseGen: UInt64; out ACommitResult: TDbWanCommitResult;
      out AAbortReason: TDbWanUploadAbortReason;
      AUtcNowFileTime100ns: Int64 = 0;
      ACoolOffMs: Integer = DB_WAN_HOT_FILE_COOLOFF_MS;
      ATimeoutMs: Integer = 30000): Boolean;

    function RunGenerationUploadSync(AManifestStore: TDbWanManifestStore;
      const ABaseline: TArray<TDbSyncFileEntry>;
      out AReport: TDbWanUploadSyncReport;
      AUtcNowFileTime100ns: Int64 = 0;
      ACoolOffMs: Integer = DB_WAN_HOT_FILE_COOLOFF_MS;
      ATimeoutMs: Integer = 30000;
      const AOnBeforeFileUpload: TProc<Integer, string> = nil): Boolean;

    procedure ServeSyncFramesUntilClose(ATargetStore: TDbWanManifestStore;
      ATimeoutMs: Integer = 30000);

    function NextReqId: Cardinal;
    property TranscriptHash: TBytes32 read FTranscriptHash;
    property PeerDeviceId: TBytes16 read FPeerDeviceId;
    property PeerStaticPub65: TBytes65 read FPeerStaticPub65;
    property Sas6Digits: string read FSas6;
    property CloseFinalReceived: Boolean read FCloseFinalReceived;
    property TxSeq: UInt64 read FTxSeq;
    property RxSeq: UInt64 read FRxSeq;
  end;

/// <summary>Single-handle upload verifying FileId/Size/ChangeTime and per-chunk SHA-256 against G1.</summary>
function ReadAndVerifyFileChunkInFlight(AHandle: THandle;
  const AExpectedEntry: TDbSyncFileEntry; AChunkIndex: Integer;
  const AInitialFileIdHex: string;
  out AChunkBytes: TBytes; out AAbortReason: TDbWanUploadAbortReason): Boolean;

function QueryFileHandleMeta(AHandle: THandle;
  out ASize, AChangeTime100ns: Int64; out AFileIdHex: string): Boolean;
function IsHandleWithinHotFileCoolOff(AHandle: THandle;
  AUtcNowFileTime100ns: Int64 = 0;
  ACoolOffMs: Integer = DB_WAN_HOT_FILE_COOLOFF_MS): Boolean;
function OpenWanUploadSourceIfCooledOff(const AFullPath: string;
  out AHandle: THandle; out ASize, AChangeTime100ns: Int64;
  out AFileIdHex: string; out AAbortReason: TDbWanUploadAbortReason;
  AUtcNowFileTime100ns: Int64 = 0;
  ACoolOffMs: Integer = DB_WAN_HOT_FILE_COOLOFF_MS): Boolean;

function BuildQueryChunksPresenceBitmap(const AHashes: TArray<string>;
  const AHasFunc: TFunc<string, Boolean>): TBytes;

function IsHashPresentInBitmap(const ABitmap: TBytes; AIndex: Integer): Boolean;

implementation

uses
  Winapi.Windows,
  System.IOUtils,
  System.JSON,
  System.Hash,
  DeepBase.Crypto.Random,
  DeepBase.Crypto.SecureBuffer,
  DeepBase.Sync.Engine,
  DeepBase.Sync.WanCodec;

type
  TInFlightBasicInfo = record
    CreationTime: Int64;
    LastAccessTime: Int64;
    LastWriteTime: Int64;
    ChangeTime: Int64;
    FileAttributes: DWORD;
  end;
  TInFlightIdInfo = record
    VolumeSerialNumber: UInt64;
    FileId: array[0..15] of Byte;
  end;

function GetFileInfoEx(hFile: THandle; FileInformationClass: Integer;
  lpFileInformation: Pointer; dwBufferSize: DWORD): BOOL; stdcall;
  external kernel32 name 'GetFileInformationByHandleEx';

function QueryFileHandleMeta(AHandle: THandle;
  out ASize, AChangeTime100ns: Int64; out AFileIdHex: string): Boolean;
var
  LBasic: TInFlightBasicInfo;
  LId: TInFlightIdInfo;
  LSizeRec: TLargeInteger;
begin
  Result := False;
  ASize := 0; AChangeTime100ns := 0; AFileIdHex := '';
  FillChar(LBasic, SizeOf(LBasic), 0);
  if not GetFileInfoEx(AHandle, 0, @LBasic, SizeOf(LBasic)) then Exit;
  AChangeTime100ns := LBasic.ChangeTime;
  if not GetFileSizeEx(AHandle, LSizeRec) then Exit;
  ASize := LSizeRec;
  FillChar(LId, SizeOf(LId), 0);
  if GetFileInfoEx(AHandle, 18, @LId, SizeOf(LId)) then
    AFileIdHex := BytesToHexLower(@LId.FileId[0], 16);
  Result := True;
end;

function ReadAndVerifyFileChunkInFlight(AHandle: THandle;
  const AExpectedEntry: TDbSyncFileEntry; AChunkIndex: Integer;
  const AInitialFileIdHex: string;
  out AChunkBytes: TBytes; out AAbortReason: TDbWanUploadAbortReason): Boolean;
var
  LChunk: TDbSyncChunkInfo;
  LPosRec, LNewPos: TLargeInteger;
  LRead: DWORD;
  LGotSha: string;
  LCurSize, LCurChange: Int64;
  LCurIdHex: string;
begin
  Result := False;
  SetLength(AChunkBytes, 0);
  AAbortReason := afrNone;
  if (AChunkIndex < 0) or (AChunkIndex > High(AExpectedEntry.Chunks)) then
  begin AAbortReason := afrRemoteRejected; Exit; end;
  LChunk := AExpectedEntry.Chunks[AChunkIndex];
  if (AHandle = INVALID_HANDLE_VALUE) then
  begin AAbortReason := afrSourceMissing; Exit; end;
  LPosRec := LChunk.Offset;
  if not SetFilePointerEx(AHandle, LPosRec, @LNewPos, FILE_BEGIN) then
  begin AAbortReason := afrSourceMutatedInFlight; Exit; end;
  SetLength(AChunkBytes, LChunk.Size);
  LRead := 0;
  if (LChunk.Size > 0) and (not ReadFile(AHandle, AChunkBytes[0], DWORD(LChunk.Size), LRead, nil)) then
  begin AAbortReason := afrSourceMutatedInFlight; SetLength(AChunkBytes, 0); Exit; end;
  if Integer(LRead) <> LChunk.Size then
  begin AAbortReason := afrSourceMutatedInFlight; SetLength(AChunkBytes, 0); Exit; end;
  var LHasher := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  if LChunk.Size > 0 then LHasher.Update(AChunkBytes[0], LChunk.Size);
  LGotSha := LowerCase(LHasher.HashAsString);
  if not SameText(LGotSha, LChunk.Sha256Hex) then
  begin
    SetLength(AChunkBytes, 0);
    AAbortReason := afrSourceMutatedInFlight;
    Exit;
  end;
  if QueryFileHandleMeta(AHandle, LCurSize, LCurChange, LCurIdHex) then
  begin
    if (LCurSize <> AExpectedEntry.Size) or
       ((AExpectedEntry.ChangeTime100ns <> 0) and (LCurChange <> AExpectedEntry.ChangeTime100ns)) or
       ((AInitialFileIdHex <> '') and (LCurIdHex <> '') and (LCurIdHex <> AInitialFileIdHex)) then
    begin
      SetLength(AChunkBytes, 0);
      AAbortReason := afrSourceMutatedInFlight;
      Exit;
    end;
  end;
  Result := True;
end;

function BuildQueryChunksPresenceBitmap(const AHashes: TArray<string>;
  const AHasFunc: TFunc<string, Boolean>): TBytes;
var
  I: Integer;
begin
  if Length(AHashes) > DB_WAN_MAX_QUERY_HASHES then
    raise EDbWanProtocolException.Create('QueryChunksPresence exceeds 1024 hashes cap');
  SetLength(Result, (Length(AHashes) + 7) div 8);
  if Length(Result) > 0 then FillChar(Result[0], Length(Result), 0);
  for I := 0 to High(AHashes) do
    if Assigned(AHasFunc) and AHasFunc(AHashes[I]) then
      Result[I shr 3] := Result[I shr 3] or Byte(1 shl (I and 7));
end;

function CurrentUtcFileTime100ns: Int64;
var
  LFT: TFileTime;
  LU: ULARGE_INTEGER;
begin
  GetSystemTimeAsFileTime(LFT);
  LU.LowPart := LFT.dwLowDateTime;
  LU.HighPart := LFT.dwHighDateTime;
  Result := Int64(LU.QuadPart);
end;

function IsHandleWithinHotFileCoolOff(AHandle: THandle;
  AUtcNowFileTime100ns: Int64; ACoolOffMs: Integer): Boolean;
var
  LSize, LChg, LNow: Int64;
  LIdHex: string;
begin
  Result := False;
  if (AHandle = INVALID_HANDLE_VALUE) or (ACoolOffMs <= 0) then Exit;
  if not QueryFileHandleMeta(AHandle, LSize, LChg, LIdHex) then Exit;
  if AUtcNowFileTime100ns > 0 then LNow := AUtcNowFileTime100ns else LNow := CurrentUtcFileTime100ns;
  Result := (LChg > 0) and (LNow >= LChg) and ((LNow - LChg) < Int64(ACoolOffMs) * 10000);
end;

function OpenWanUploadSourceIfCooledOff(const AFullPath: string;
  out AHandle: THandle; out ASize, AChangeTime100ns: Int64;
  out AFileIdHex: string; out AAbortReason: TDbWanUploadAbortReason;
  AUtcNowFileTime100ns: Int64; ACoolOffMs: Integer): Boolean;
begin
  Result := False;
  AHandle := INVALID_HANDLE_VALUE;
  ASize := 0; AChangeTime100ns := 0; AFileIdHex := '';
  AAbortReason := afrSourceMissing;
  AHandle := CreateFileW(PChar(AFullPath), GENERIC_READ,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
    nil, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
  if AHandle = INVALID_HANDLE_VALUE then Exit;
  if not QueryFileHandleMeta(AHandle, ASize, AChangeTime100ns, AFileIdHex) then
  begin
    CloseHandle(AHandle);
    AHandle := INVALID_HANDLE_VALUE;
    AAbortReason := afrSourceMutatedInFlight;
    Exit;
  end;
  if IsHandleWithinHotFileCoolOff(AHandle, AUtcNowFileTime100ns, ACoolOffMs) then
  begin
    CloseHandle(AHandle);
    AHandle := INVALID_HANDLE_VALUE;
    AAbortReason := afrHotFileCoolingOff;
    Exit;
  end;
  AAbortReason := afrNone;
  Result := True;
end;

function IsHashPresentInBitmap(const ABitmap: TBytes; AIndex: Integer): Boolean;
begin
  if (AIndex < 0) or ((AIndex shr 3) > High(ABitmap)) then Exit(False);
  Result := (ABitmap[AIndex shr 3] and Byte(1 shl (AIndex and 7))) <> 0;
end;

{ TDbWanTokenBucket }

constructor TDbWanTokenBucket.Create(ARateBytesPerSec: Int64);
begin
  inherited Create;
  FRateBytesPerSec := ARateBytesPerSec;
  FTokens := ARateBytesPerSec;
  FLastTick := GetTickCount64;
  FLock := TCriticalSection.Create;
end;

destructor TDbWanTokenBucket.Destroy;
begin
  FreeAndNil(FLock);
  inherited Destroy;
end;

procedure TDbWanTokenBucket.Consume(ABytes: Integer);
var
  LRemain, LStep: Integer;
  LNow: UInt64;
  LElapsedSec, LNeedMs: Double;
begin
  if (FRateBytesPerSec <= 0) or (ABytes <= 0) then Exit;
  LRemain := ABytes;
  while LRemain > 0 do
  begin
    LStep := LRemain;
    if Int64(LStep) > FRateBytesPerSec then
      LStep := Integer(FRateBytesPerSec);
    LNeedMs := 0;
    FLock.Acquire;
    try
      LNow := GetTickCount64;
      LElapsedSec := (LNow - FLastTick) / 1000.0;
      FLastTick := LNow;
      FTokens := FTokens + LElapsedSec * FRateBytesPerSec;
      if FTokens > FRateBytesPerSec then FTokens := FRateBytesPerSec;
      if FTokens >= LStep then
      begin
        FTokens := FTokens - LStep;
        Dec(LRemain, LStep);
      end
      else
        LNeedMs := ((LStep - FTokens) / FRateBytesPerSec) * 1000.0;
    finally
      FLock.Release;
    end;
    if LNeedMs > 0 then
    begin
      if LNeedMs < 1 then Sleep(1) else Sleep(Trunc(LNeedMs) + 1);
    end;
  end;
end;

{ TDbWanSession }

constructor TDbWanSession.Create(const AStream: IDbSyncByteStream; AIsInitiator: Boolean;
  AUpRateBps, ADownRateBps: Int64; APadControl4KiB: Boolean);
begin
  inherited Create;
  if AStream = nil then
    raise EDbWanProtocolException.Create('Byte stream cannot be nil');
  FStream := AStream;
  FIsInitiator := AIsInitiator;
  FTxSeq := 0;
  FRxSeq := 0;
  FNextRequestId := 1;
  FPadControl4KiB := APadControl4KiB;
  FUploadLimiter := TDbWanTokenBucket.Create(AUpRateBps);
  FDownloadLimiter := TDbWanTokenBucket.Create(ADownRateBps);
  FSendLock := TCriticalSection.Create;
  FRecvLock := TCriticalSection.Create;
end;

destructor TDbWanSession.Destroy;
begin
  AbortAndZeroize;
  FreeAndNil(FRecvLock);
  FreeAndNil(FSendLock);
  FreeAndNil(FDownloadLimiter);
  FreeAndNil(FUploadLimiter);
  inherited Destroy;
end;

procedure TDbWanSession.AbortAndZeroize;
begin
  FClosed := True;
  if FTxKey <> nil then begin FTxKey.Zeroize; FTxKey := nil; end;
  if FRxKey <> nil then begin FRxKey.Zeroize; FRxKey := nil; end;
  if FPrk <> nil then begin FPrk.Zeroize; FPrk := nil; end;
  FillChar(FTxPrefix, SizeOf(FTxPrefix), 0);
  FillChar(FRxPrefix, SizeOf(FRxPrefix), 0);
  if FStream <> nil then
  begin
    try FStream.CloseStream; except end;
    FStream := nil;
  end;
end;

function TDbWanSession.NextReqId: Cardinal;
begin
  Result := TInterlocked.Increment(Integer(FNextRequestId));
end;

procedure TDbWanSession.SendRawPlain(const AData: TBytes; ATimeoutMs: Integer);
var
  LLenBuf: TBytes;
begin
  SetLength(LLenBuf, 4);
  WriteUInt32BE(LLenBuf, 0, Cardinal(Length(AData)));
  FStream.WriteAll(LLenBuf[0], 4, ATimeoutMs);
  if Length(AData) > 0 then
    FStream.WriteAll(AData[0], Length(AData), ATimeoutMs);
end;

function TDbWanSession.RecvRawPlain(AMaxLen, ATimeoutMs: Integer): TBytes;
var
  LLenBuf: TBytes;
  LLen: Cardinal;
begin
  SetLength(LLenBuf, 4);
  FStream.ReadExact(LLenBuf[0], 4, ATimeoutMs);
  LLen := ReadUInt32BE(LLenBuf, 0);
  if (LLen = 0) or (Integer(LLen) > AMaxLen) then
    raise EDbWanProtocolException.CreateFmt('Invalid handshake message length: %u', [LLen]);
  SetLength(Result, Integer(LLen));
  FStream.ReadExact(Result[0], Integer(LLen), ATimeoutMs);
end;

procedure TDbWanSession.DeriveDirectionalKeys(const APrk: IDbSecretBuffer);
var
  LKeyI2R, LKeyR2I: IDbSecretBuffer;
  LPfxI2R, LPfxR2I, LSasMat: TBytes;
  LEmpty: array of TBytes;
begin
  SetLength(LEmpty, 0);
  LKeyI2R := HkdfExpandSha256IntoSecret(APrk, EncodeHkdfInfo('dbsync-k-i2r-v3', LEmpty), 32);
  LKeyR2I := HkdfExpandSha256IntoSecret(APrk, EncodeHkdfInfo('dbsync-k-r2i-v3', LEmpty), 32);
  LPfxI2R := HkdfExpandSha256Bytes(APrk, EncodeHkdfInfo('dbsync-p-i2r-v3', LEmpty), 4);
  LPfxR2I := HkdfExpandSha256Bytes(APrk, EncodeHkdfInfo('dbsync-p-r2i-v3', LEmpty), 4);
  LSasMat := HkdfExpandSha256Bytes(APrk, EncodeHkdfInfo('dbsync-sas-v3', LEmpty), 32);
  FSas6 := ComputeUnbiasedSas6(LSasMat);
  if FIsInitiator then
  begin
    FTxKey := LKeyI2R; FRxKey := LKeyR2I;
    Move(LPfxI2R[0], FTxPrefix[0], 4);
    Move(LPfxR2I[0], FRxPrefix[0], 4);
  end
  else
  begin
    FTxKey := LKeyR2I; FRxKey := LKeyI2R;
    Move(LPfxR2I[0], FTxPrefix[0], 4);
    Move(LPfxI2R[0], FRxPrefix[0], 4);
  end;
  FTxSeq := 0;
  FRxSeq := 0;
end;

procedure TDbWanSession.PerformHandshake(const ALocalIdentity: TDbP256KeyPair;
  const APairSessionId: TBytes16; AIsPairingMode, AHasPinnedPeer: Boolean;
  const APinnedPeerPub65: TBytes65; ATimeoutMs: Integer);
var
  LEph: TDbP256KeyPair;
  LMyNonce, LPeerNonce: TBytes32;
  LRnd: TBytes;
  LMyDevId, LHostDev, LJoinDev: TBytes16;
  LHostStat, LJoinStat, LHostEph, LJoinEph, LPeerEph: TBytes65;
  LHostN, LJoinN: TBytes32;
  LHello, LPeerHello, LSigIn: TBytes;
  LMySig, LPeerSig: TBytes64;
  LSignPrefix: TBytes;
begin
  FPairSessionId := APairSessionId;
  LMyDevId := DeriveDeviceId16FromPub65(ALocalIdentity.PublicSec1_65);
  LEph := GenerateEcdhP256KeyPair;
  try
    LRnd := CryptoRandomBytes(32);
    Move(LRnd[0], LMyNonce[0], 32);
    // Hello format: [Ver=3(1) | Mode(1) | PairSessionId(16) | StaticPub65 | EphPub65 | Nonce32] = 180B
    SetLength(LHello, 180);
    LHello[0] := DBW3_PROTO_VERSION;
    LHello[1] := Ord(AIsPairingMode);
    Move(APairSessionId[0], LHello[2], 16);
    Move(ALocalIdentity.PublicSec1_65[0], LHello[18], 65);
    Move(LEph.PublicSec1_65[0], LHello[83], 65);
    Move(LMyNonce[0], LHello[148], 32);

    if FIsInitiator then
    begin
      SendRawPlain(LHello, ATimeoutMs);
      LPeerHello := RecvRawPlain(256, ATimeoutMs);
    end
    else
    begin
      LPeerHello := RecvRawPlain(256, ATimeoutMs);
      SendRawPlain(LHello, ATimeoutMs);
    end;

    if (Length(LPeerHello) <> 180) or (LPeerHello[0] <> DBW3_PROTO_VERSION) then
      raise EDbWanAuthException.Create('Invalid peer Hello message');
    if (LPeerHello[1] <> Byte(Ord(AIsPairingMode))) or
       (not CompareMem(@LPeerHello[2], @APairSessionId[0], 16)) then
      raise EDbWanAuthException.Create('Peer Hello mode/session mismatch');

    Move(LPeerHello[18], FPeerStaticPub65[0], 65);
    Move(LPeerHello[83], LPeerEph[0], 65);
    Move(LPeerHello[148], LPeerNonce[0], 32);
    FPeerDeviceId := DeriveDeviceId16FromPub65(FPeerStaticPub65);

    if AHasPinnedPeer and (not ConstantTimeEqualPtr(@FPeerStaticPub65[0], @APinnedPeerPub65[0], 65)) then
      raise EDbWanAuthException.Create('对端设备公钥已变更，已硬拒绝连接（需人工撤销旧配对后重新配对）');

    if FIsInitiator then
    begin
      // Initiator = Joiner, Responder = Host
      LHostDev := FPeerDeviceId; LJoinDev := LMyDevId;
      LHostStat := FPeerStaticPub65; LJoinStat := ALocalIdentity.PublicSec1_65;
      LHostEph := LPeerEph; LJoinEph := LEph.PublicSec1_65;
      LHostN := LPeerNonce; LJoinN := LMyNonce;
    end
    else
    begin
      LHostDev := LMyDevId; LJoinDev := FPeerDeviceId;
      LHostStat := ALocalIdentity.PublicSec1_65; LJoinStat := FPeerStaticPub65;
      LHostEph := LEph.PublicSec1_65; LJoinEph := LPeerEph;
      LHostN := LMyNonce; LJoinN := LPeerNonce;
    end;

    FTranscriptHash := BuildWanTranscriptHash(APairSessionId,
      LHostDev, LJoinDev, LHostStat, LJoinStat, LHostEph, LJoinEph,
      LHostN, LJoinN, FStream.TransportKind, FStream.RelayBinding, AIsPairingMode);

    // Exchange ECDSA-P256 signatures over canonical transcript
    LSignPrefix := TEncoding.ASCII.GetBytes('DBSYNC-HANDSHAKE-SIG-V3');
    SetLength(LSigIn, Length(LSignPrefix) + 1 + 32);
    Move(LSignPrefix[0], LSigIn[0], Length(LSignPrefix));
    if FIsInitiator then LSigIn[Length(LSignPrefix)] := DB_WAN_PAIR_ROLE_JOINER
    else LSigIn[Length(LSignPrefix)] := DB_WAN_PAIR_ROLE_HOST;
    Move(FTranscriptHash[0], LSigIn[Length(LSignPrefix) + 1], 32);
    LMySig := EcdsaP256SignMessage64(ALocalIdentity.PrivateBlob104, LSigIn);

    var LMySigBytes: TBytes;
    SetLength(LMySigBytes, 64);
    Move(LMySig[0], LMySigBytes[0], 64);
    var LPeerSigBytes: TBytes;
    if FIsInitiator then
    begin
      SendRawPlain(LMySigBytes, ATimeoutMs);
      LPeerSigBytes := RecvRawPlain(128, ATimeoutMs);
      LSigIn[Length(LSignPrefix)] := DB_WAN_PAIR_ROLE_HOST;
    end
    else
    begin
      LPeerSigBytes := RecvRawPlain(128, ATimeoutMs);
      SendRawPlain(LMySigBytes, ATimeoutMs);
      LSigIn[Length(LSignPrefix)] := DB_WAN_PAIR_ROLE_JOINER;
    end;
    if Length(LPeerSigBytes) <> 64 then
      raise EDbWanAuthException.Create('Invalid peer handshake signature length');
    Move(LPeerSigBytes[0], LPeerSig[0], 64);
    if not EcdsaP256VerifyMessage64(FPeerStaticPub65, LSigIn, LPeerSig) then
      raise EDbWanAuthException.Create('Peer handshake ECDSA signature invalid');

    // Verified Windows CNG BCRYPT_KDF_HMAC == RFC 5869 Extract(TranscriptHash, Z_BE_32)
    FPrk := EcdhP256ExtractPrk(LEph.PrivateBlob104, LPeerEph, FTranscriptHash);
    DeriveDirectionalKeys(FPrk);
  finally
    LEph.Clear;
  end;
end;

procedure TDbWanSession.SendFrame(AFrameType: Byte; ARequestId: Cardinal;
  const APayload: TBytes; ATimeoutMs: Integer);
var
  LHdr: TDbWanDbw3Header;
  LPlain, LHdrBytes, LNonce, LCipherAndTag: TBytes;
  LTargetLen: Integer;
begin
  FSendLock.Acquire;
  try
    if FClosed or (FTxKey = nil) then
      raise EDbWanProtocolException.Create('Session closed');
    if FTxSeq >= DBW3_REKEY_HARD_SEQ then
    begin
      AbortAndZeroize;
      raise EDbWanProtocolException.Create('DBW3 TxSeq overflow guard triggered');
    end;
    LHdr.Version := DBW3_PROTO_VERSION;
    LHdr.FrameType := AFrameType;
    LHdr.Flags := 0;
    LHdr.Reserved := 0;
    LHdr.FrameSeq := FTxSeq;
    LHdr.RequestId := ARequestId;

    // Optional 4 KiB padding on control frames to obscure metadata length
    if FPadControl4KiB and (AFrameType <> DBW3_FT_CHUNK_DATA) and
       (AFrameType <> DBW3_FT_SMALL_FILE_PACK) and (Length(APayload) + 4 <= 4096) then
    begin
      LHdr.Flags := DBW3_FLAG_PADDED;
      LTargetLen := 4096;
      SetLength(LPlain, LTargetLen);
      FillChar(LPlain[0], LTargetLen, 0);
      WriteUInt32BE(LPlain, 0, Cardinal(Length(APayload)));
      if Length(APayload) > 0 then Move(APayload[0], LPlain[4], Length(APayload));
    end
    else
      LPlain := APayload;

    LHdr.CipherPayloadLen := Cardinal(Length(LPlain));
    LHdrBytes := EncodeDbw3Header(LHdr);
    LNonce := BuildDbw3Nonce12(FTxPrefix, FTxSeq);
    LCipherAndTag := CngAes256GcmSealWithSecret(FTxKey, LNonce, LHdrBytes, LPlain);
    FUploadLimiter.Consume(DBW3_HEADER_LEN + Length(LCipherAndTag));
    FStream.WriteAll(LHdrBytes[0], DBW3_HEADER_LEN, ATimeoutMs);
    FStream.WriteAll(LCipherAndTag[0], Length(LCipherAndTag), ATimeoutMs);
    Inc(FTxSeq);
  finally
    FSendLock.Release;
  end;
end;

function TDbWanSession.RecvFrame(out AFrameType: Byte; out ARequestId: Cardinal;
  out APayload: TBytes; ATimeoutMs: Integer): Boolean;
var
  LHdrBytes, LCipherAndTag, LNonce, LPlain: TBytes;
  LHdr: TDbWanDbw3Header;
  LErr: string;
begin
  Result := False;
  AFrameType := 0; ARequestId := 0; SetLength(APayload, 0);
  FRecvLock.Acquire;
  try
    if FClosed or (FRxKey = nil) then
      raise EDbWanTruncatedStreamError.Create('Session closed before CloseFinal');
    SetLength(LHdrBytes, DBW3_HEADER_LEN);
    FStream.ReadExact(LHdrBytes[0], DBW3_HEADER_LEN, ATimeoutMs);
    if not TryDecodeDbw3Header(LHdrBytes, LHdr, LErr) then
    begin AbortAndZeroize; raise EDbWanProtocolException.Create('Bad DBW3 header: ' + LErr); end;
    if LHdr.FrameSeq <> FRxSeq then
    begin AbortAndZeroize; raise EDbWanProtocolException.Create('DBW3 FrameSeq replay/gap detected'); end;
    SetLength(LCipherAndTag, Integer(LHdr.CipherPayloadLen) + DBW3_TAG_LEN);
    FStream.ReadExact(LCipherAndTag[0], Length(LCipherAndTag), ATimeoutMs);
    LNonce := BuildDbw3Nonce12(FRxPrefix, FRxSeq);
    try
      LPlain := CngAes256GcmOpenWithSecret(FRxKey, LNonce, LHdrBytes, LCipherAndTag);
    except
      AbortAndZeroize;
      raise;
    end;
    FDownloadLimiter.Consume(DBW3_HEADER_LEN + Length(LCipherAndTag));
    if (LHdr.Flags and DBW3_FLAG_PADDED) <> 0 then
    begin
      if not TryUnpadDbw3ControlPlain(LPlain, APayload, LErr) then
      begin
        AbortAndZeroize;
        raise EDbWanProtocolException.Create(LErr);
      end;
    end
    else
      APayload := LPlain;
    Inc(FRxSeq);
    AFrameType := LHdr.FrameType;
    ARequestId := LHdr.RequestId;
    if AFrameType = DBW3_FT_CLOSE_FINAL then
      FCloseFinalReceived := True;
    Result := True;
  finally
    FRecvLock.Release;
  end;
end;

procedure TDbWanSession.SendPairConfirm(const ALocalIdentity: TDbP256KeyPair;
  ALocalRole: Byte; ATimeoutMs: Integer);
var
  LFrame: TDbWanConfirmFrame;
  LRnd, LSignIn, LWire: TBytes;
begin
  LFrame := Default(TDbWanConfirmFrame);
  LFrame.ProtoVer := DBW3_PROTO_VERSION;
  LFrame.SenderRole := ALocalRole;
  LFrame.ExplicitUserConfirmed := 1;
  LFrame.Reserved := 0;
  LFrame.PairSessionId := FPairSessionId;
  LFrame.SenderDeviceId := DeriveDeviceId16FromPub65(ALocalIdentity.PublicSec1_65);
  LRnd := CryptoRandomBytes(16);
  Move(LRnd[0], LFrame.SenderConfirmNonce[0], 16);
  LFrame.ConfirmCounter := 1;
  LFrame.TranscriptHash := FTranscriptHash;
  LSignIn := BuildConfirmFrameSignInput(LFrame);
  LFrame.SignatureP1363 := EcdsaP256SignMessage64(ALocalIdentity.PrivateBlob104, LSignIn);
  LWire := EncodeConfirmFrame156(LFrame);
  SendFrame(DBW3_FT_PAIR_CONFIRM, NextReqId, LWire, ATimeoutMs);
end;

function TDbWanSession.WaitAndVerifyPeerConfirm(AExpectedPeerRole: Byte;
  ATimeoutMs: Integer): Boolean;
var
  LType: Byte;
  LReqId: Cardinal;
  LPayload, LSignIn: TBytes;
  LFrame: TDbWanConfirmFrame;
  LErr: string;
begin
  Result := False;
  if not RecvFrame(LType, LReqId, LPayload, ATimeoutMs) then Exit;
  if LType <> DBW3_FT_PAIR_CONFIRM then Exit;
  if not TryDecodeConfirmFrame156(LPayload, LFrame, LErr) then Exit;
  if LFrame.SenderRole <> AExpectedPeerRole then Exit;
  if not ConstantTimeEqualPtr(@LFrame.PairSessionId[0], @FPairSessionId[0], 16) then Exit;
  if not ConstantTimeEqualPtr(@LFrame.SenderDeviceId[0], @FPeerDeviceId[0], 16) then Exit;
  if not ConstantTimeEqualPtr(@LFrame.TranscriptHash[0], @FTranscriptHash[0], 32) then Exit;
  LSignIn := BuildConfirmFrameSignInput(LFrame);
  Result := EcdsaP256VerifyMessage64(FPeerStaticPub65, LSignIn, LFrame.SignatureP1363);
end;

procedure TDbWanSession.SendPairCommitAck(ATimeoutMs: Integer);
var
  LPayload: TBytes;
begin
  SetLength(LPayload, 16);
  Move(FPairSessionId[0], LPayload[0], 16);
  SendFrame(DBW3_FT_PAIR_COMMIT_ACK, NextReqId, LPayload, ATimeoutMs);
end;

function TDbWanSession.WaitPairCommitAck(ATimeoutMs: Integer): Boolean;
var
  LType: Byte;
  LReqId: Cardinal;
  LPayload: TBytes;
begin
  Result := RecvFrame(LType, LReqId, LPayload, ATimeoutMs) and
            (LType = DBW3_FT_PAIR_COMMIT_ACK) and
            (Length(LPayload) = 16) and
            ConstantTimeEqualPtr(@LPayload[0], @FPairSessionId[0], 16);
end;

function TDbWanSession.DeriveCommittedPairSecret: IDbSecretBuffer;
var
  LEmpty: array of TBytes;
begin
  if FPrk = nil then
    raise EDbWanCryptoException.Create('Cannot derive PairSecret without active handshake PRK');
  SetLength(LEmpty, 0);
  Result := HkdfExpandSha256IntoSecret(FPrk, EncodeHkdfInfo('dbsync-pair-secret-v3', LEmpty), 32);
end;

procedure TDbWanSession.SendCloseFinal(AReason: Byte);
var
  LPayload: TBytes;
begin
  SetLength(LPayload, 1);
  LPayload[0] := AReason;
  SendFrame(DBW3_FT_CLOSE_FINAL, 0, LPayload, 5000);
end;

function TDbWanSession.NeedsKeyRotation: Boolean;
begin
  Result := FTxSeq >= DBW3_REKEY_SOFT_SEQ;
end;

function TDbWanSession.ExpectCloseFinal(ATimeoutMs: Integer): Boolean;
var
  LType: Byte;
  LReqId: Cardinal;
  LPayload: TBytes;
begin
  Result := RecvFrame(LType, LReqId, LPayload, ATimeoutMs) and
            (LType = DBW3_FT_CLOSE_FINAL);
  if not Result then
    raise EDbWanTruncatedStreamError.Create('Missing authenticated DBW3 CloseFinal before EOF');
end;

function TDbWanSession.UploadFileInFlightVerified(const ALocalRoot: string;
  const AEntry: TDbSyncFileEntry; const AExpectedBaseSha256: string;
  ABaseGen: UInt64; out ACommitResult: TDbWanCommitResult;
  out AAbortReason: TDbWanUploadAbortReason;
  AUtcNowFileTime100ns: Int64; ACoolOffMs, ATimeoutMs: Integer): Boolean;
var
  LNorm, LFullPath, LFileIdHex, LCurIdHex: string;
  LHandle: THandle;
  LSize, LChg, LCurSize, LCurChg: Int64;
  LReqId, LRspReqId: Cardinal;
  LRspType: Byte;
  LSentAnyChunk: Boolean;
  I: Integer;
  LChunkBytes, LFramePay, LCommitBytes, LRspPayload: TBytes;
  LCommitObj: TJSONObject;
  LNormEntry: TDbSyncFileEntry;
begin
  Result := False;
  ACommitResult := wcrTargetChanged;
  AAbortReason := afrNone;
  if not IsSafeWanRelativePath(AEntry.RelPath, LNorm) then
  begin
    ACommitResult := wcrPathRejected;
    AAbortReason := afrRemoteRejected;
    Exit(False);
  end;
  LFullPath := TPath.Combine(ALocalRoot, StringReplace(LNorm, '/', PathDelim, [rfReplaceAll]));
  try
    EnsureNoReparsePointUnderRoot(ALocalRoot, LFullPath);
  except
    ACommitResult := wcrPathRejected;
    AAbortReason := afrSourceMutatedInFlight;
    Exit(False);
  end;

  if not OpenWanUploadSourceIfCooledOff(LFullPath, LHandle, LSize, LChg, LFileIdHex,
    AAbortReason, AUtcNowFileTime100ns, ACoolOffMs) then
  begin
    ACommitResult := wcrTargetChanged;
    Exit(False);
  end;
  try
    if (LSize <> AEntry.Size) or
       ((AEntry.ChangeTime100ns <> 0) and (LChg <> AEntry.ChangeTime100ns)) then
    begin
      AAbortReason := afrSourceMutatedInFlight;
      ACommitResult := wcrTargetChanged;
      Exit(False);
    end;

    LReqId := NextReqId;
    LSentAnyChunk := False;
    for I := 0 to High(AEntry.Chunks) do
    begin
      if not ReadAndVerifyFileChunkInFlight(LHandle, AEntry, I, LFileIdHex, LChunkBytes, AAbortReason) then
      begin
        SendFrame(DBW3_FT_ABORT_FILE_UPLOAD, LReqId, TBytes.Create(Byte(Ord(AAbortReason))), ATimeoutMs);
        if (not RecvFrame(LRspType, LRspReqId, LRspPayload, ATimeoutMs)) or
           (LRspType <> DBW3_FT_RPC_RESPONSE) or (LRspReqId <> LReqId) then
        begin
          AbortAndZeroize;
          raise EDbWanProtocolException.Create('Invalid abort acknowledgement frame');
        end;
        ACommitResult := wcrTargetChanged;
        Exit(False);
      end;
      SetLength(LFramePay, 12 + Length(LChunkBytes));
      WriteUInt32BE(LFramePay, 0, Cardinal(AEntry.Chunks[I].Index));
      WriteInt64BE(LFramePay, 4, AEntry.Chunks[I].Offset);
      if Length(LChunkBytes) > 0 then
        Move(LChunkBytes[0], LFramePay[12], Length(LChunkBytes));
      SendFrame(DBW3_FT_CHUNK_DATA, LReqId, LFramePay, ATimeoutMs);
      LSentAnyChunk := True;
    end;

    if Length(AEntry.Chunks) = 0 then
    begin
      if (not QueryFileHandleMeta(LHandle, LCurSize, LCurChg, LCurIdHex)) or
         (LCurSize <> 0) or (LCurChg <> LChg) or
         ((LFileIdHex <> '') and (LCurIdHex <> '') and (LCurIdHex <> LFileIdHex)) then
      begin
        AAbortReason := afrSourceMutatedInFlight;
        ACommitResult := wcrTargetChanged;
        Exit(False);
      end;
    end;

    if IsHandleWithinHotFileCoolOff(LHandle, AUtcNowFileTime100ns, ACoolOffMs) then
    begin
      if LSentAnyChunk then
      begin
        SendFrame(DBW3_FT_ABORT_FILE_UPLOAD, LReqId, TBytes.Create(Byte(Ord(afrHotFileCoolingOff))), ATimeoutMs);
        if (not RecvFrame(LRspType, LRspReqId, LRspPayload, ATimeoutMs)) or
           (LRspType <> DBW3_FT_RPC_RESPONSE) or (LRspReqId <> LReqId) then
        begin
          AbortAndZeroize;
          raise EDbWanProtocolException.Create('Invalid cool-off abort acknowledgement frame');
        end;
      end;
      AAbortReason := afrHotFileCoolingOff;
      ACommitResult := wcrTargetChanged;
      Exit(False);
    end;
  finally
    CloseHandle(LHandle);
  end;

  LNormEntry := AEntry;
  LNormEntry.RelPath := LNorm;
  LCommitObj := TJSONObject.Create;
  try
    LCommitObj.AddPair('relPath', LNorm);
    LCommitObj.AddPair('baseSha', AExpectedBaseSha256);
    LCommitObj.AddPair('baseGen', UIntToStr(ABaseGen));
    LCommitObj.AddPair('entry', LNormEntry.ToJsonObject);
    LCommitBytes := TEncoding.UTF8.GetBytes(LCommitObj.ToJSON);
  finally
    LCommitObj.Free;
  end;
  SendFrame(DBW3_FT_COMMIT_FILE_IF_MATCH, LReqId, LCommitBytes, ATimeoutMs);
  if (not RecvFrame(LRspType, LRspReqId, LRspPayload, ATimeoutMs)) or
     (LRspType <> DBW3_FT_RPC_RESPONSE) or (LRspReqId <> LReqId) or
     (Length(LRspPayload) < 1) or (LRspPayload[0] > Byte(Ord(High(TDbWanCommitResult)))) then
  begin
    AbortAndZeroize;
    raise EDbWanProtocolException.Create('Invalid commit response frame');
  end;
  ACommitResult := TDbWanCommitResult(LRspPayload[0]);
  if ACommitResult in [wcrCommitted, wcrAlreadyMatched] then
  begin
    AAbortReason := afrNone;
    Result := True;
  end
  else
  begin
    AAbortReason := afrRemoteRejected;
    Result := False;
  end;
end;

function TDbWanSession.RunGenerationUploadSync(
  AManifestStore: TDbWanManifestStore;
  const ABaseline: TArray<TDbSyncFileEntry>;
  out AReport: TDbWanUploadSyncReport;
  AUtcNowFileTime100ns: Int64; ACoolOffMs, ATimeoutMs: Integer;
  const AOnBeforeFileUpload: TProc<Integer, string>): Boolean;
var
  LBaseMap: TDictionary<string, TDbSyncFileEntry>;
  LDeferredMap, LConflictMap: TDictionary<string, string>;
  LStrikeMap: TDictionary<string, Integer>;
  LWorkingBaseline, LCandidates: TArray<TDbSyncFileEntry>;
  LScanHot: TArray<string>;
  LPrev, LEntry: TDbSyncFileEntry;
  LGen, I, LStrikes: Integer;
  LColKey, LExpectedBaseSha, LHotPath: string;
  LNeedNextGen, LOk: Boolean;
  LCommitRes: TDbWanCommitResult;
  LAbortReason: TDbWanUploadAbortReason;
  LDefList, LConfList: TList<string>;
begin
  AReport := Default(TDbWanUploadSyncReport);
  if AManifestStore = nil then
    raise EDbWanProtocolException.Create('ManifestStore cannot be nil');
  LBaseMap := TDictionary<string, TDbSyncFileEntry>.Create;
  LDeferredMap := TDictionary<string, string>.Create;
  LConflictMap := TDictionary<string, string>.Create;
  LStrikeMap := TDictionary<string, Integer>.Create;
  try
    for I := 0 to High(ABaseline) do
    begin
      LPrev := ABaseline[I];
      if not LPrev.Deleted then
        LBaseMap.AddOrSetValue(BuildWindowsCollisionKey(AManifestStore.RootDir, LPrev.RelPath), LPrev);
    end;

    for LGen := 1 to DB_WAN_MAX_GENERATIONS_PER_RUN do
    begin
      LWorkingBaseline := LBaseMap.Values.ToArray;
      LCandidates := AManifestStore.ScanUploadGeneration(
        LWorkingBaseline, LScanHot, AUtcNowFileTime100ns, ACoolOffMs);
      for LHotPath in LScanHot do
        LDeferredMap.AddOrSetValue(BuildWindowsCollisionKey(AManifestStore.RootDir, LHotPath), LHotPath);
      if Length(LCandidates) = 0 then
        Break;
      Inc(AReport.GenerationsExecuted);
      LNeedNextGen := False;
      for I := 0 to High(LCandidates) do
      begin
        LEntry := LCandidates[I];
        LColKey := BuildWindowsCollisionKey(AManifestStore.RootDir, LEntry.RelPath);
        if LStrikeMap.TryGetValue(LColKey, LStrikes) and (LStrikes >= 2) then
        begin
          LDeferredMap.AddOrSetValue(LColKey, LEntry.RelPath);
          Continue;
        end;
        if Assigned(AOnBeforeFileUpload) then
          AOnBeforeFileUpload(AReport.GenerationsExecuted, LEntry.RelPath);
        if LBaseMap.TryGetValue(LColKey, LPrev) then
          LExpectedBaseSha := LPrev.WholeSha256
        else
          LExpectedBaseSha := '';
        LOk := UploadFileInFlightVerified(
          AManifestStore.RootDir, LEntry, LExpectedBaseSha,
          AManifestStore.GetHead.GenerationId,
          LCommitRes, LAbortReason, AUtcNowFileTime100ns, ACoolOffMs, ATimeoutMs);
        if LOk then
        begin
          if LCommitRes = wcrCommitted then
          begin
            AManifestStore.AppendChange(topUpsert, LEntry.RelPath, LEntry);
            Inc(AReport.FilesCommitted);
          end
          else
            Inc(AReport.FilesAlreadyMatched);
          LBaseMap.AddOrSetValue(LColKey, LEntry);
          LDeferredMap.Remove(LColKey);
        end
        else if LAbortReason = afrHotFileCoolingOff then
          LDeferredMap.AddOrSetValue(LColKey, LEntry.RelPath)
        else if LAbortReason = afrSourceMutatedInFlight then
        begin
          Inc(AReport.FilesAbortedInFlight);
          if not LStrikeMap.TryGetValue(LColKey, LStrikes) then LStrikes := 0;
          Inc(LStrikes);
          LStrikeMap.AddOrSetValue(LColKey, LStrikes);
          if LStrikes >= 2 then
            LDeferredMap.AddOrSetValue(LColKey, LEntry.RelPath)
          else
            LNeedNextGen := True;
        end
        else
          LConflictMap.AddOrSetValue(LColKey, LEntry.RelPath);
      end;
      if not LNeedNextGen then
        Break;
    end;

    LDefList := TList<string>.Create;
    LConfList := TList<string>.Create;
    try
      for LHotPath in LDeferredMap.Values do LDefList.Add(LHotPath);
      for LHotPath in LConflictMap.Values do LConfList.Add(LHotPath);
      AReport.DeferredHotRelPaths := LDefList.ToArray;
      AReport.FilesDeferredHot := Length(AReport.DeferredHotRelPaths);
      AReport.ConflictedRelPaths := LConfList.ToArray;
    finally
      LConfList.Free;
      LDefList.Free;
    end;
    Result := Length(AReport.ConflictedRelPaths) = 0;
  finally
    LStrikeMap.Free;
    LConflictMap.Free;
    LDeferredMap.Free;
    LBaseMap.Free;
  end;
end;

procedure TDbWanSession.ServeSyncFramesUntilClose(
  ATargetStore: TDbWanManifestStore; ATimeoutMs: Integer);
const
  MAX_UPLOAD_FILE_BYTES = Int64(16) * 1024 * 1024 * 1024;
var
  LParts: TDictionary<Cardinal, string>;
  LType: Byte;
  LReqId: Cardinal;
  LPayload, LPackAck, LTagRnd: TBytes;
  LOffset: Int64;
  LDataLen, I: Integer;
  LPartPath, LRelPath, LBaseSha, LDetail, LPackId, LPackErr: string;
  LBaseGen: UInt64;
  LFS: TFileStream;
  LObj, LEntryObj: TJSONObject;
  LEntry: TDbSyncFileEntry;
  LCommitRes: TDbWanCommitResult;
  LPackEntries: TArray<TDbWanSmallPackEntry>;
  LPackRes: TArray<TDbWanPackFileResult>;
begin
  if ATargetStore = nil then
    raise EDbWanProtocolException.Create('TargetStore cannot be nil');
  LParts := TDictionary<Cardinal, string>.Create;
  try
    while True do
    begin
      if not RecvFrame(LType, LReqId, LPayload, ATimeoutMs) then
        raise EDbWanTruncatedStreamError.Create('Peer closed without DBW3 CloseFinal');
      case LType of
        DBW3_FT_CHUNK_DATA:
          begin
            if Length(LPayload) < 12 then
            begin
              AbortAndZeroize;
              raise EDbWanProtocolException.Create('Truncated DBW3_FT_CHUNK_DATA payload');
            end;
            LOffset := ReadInt64BE(LPayload, 4);
            LDataLen := Length(LPayload) - 12;
            if (LOffset < 0) or (LDataLen < 0) or
               (LOffset > MAX_UPLOAD_FILE_BYTES - LDataLen) then
            begin
              AbortAndZeroize;
              raise EDbWanProtocolException.Create('Invalid DBW3_FT_CHUNK_DATA offset/length');
            end;
            if not LParts.TryGetValue(LReqId, LPartPath) then
            begin
              LTagRnd := CryptoRandomBytes(4);
              LPartPath := TPath.Combine(ATargetStore.RootDir,
                '.dbsync.rx.' + BytesToHexLower(@LTagRnd[0], 4) + '.' + IntToStr(LReqId) + '.part');
              LParts.Add(LReqId, LPartPath);
            end;
            if not TFile.Exists(LPartPath) then
              LFS := TFileStream.Create(LPartPath, fmCreate or fmShareExclusive)
            else
              LFS := TFileStream.Create(LPartPath, fmOpenReadWrite or fmShareExclusive);
            try
              LFS.Seek(LOffset, soBeginning);
              if LDataLen > 0 then
                LFS.WriteBuffer(LPayload[12], LDataLen);
            finally
              LFS.Free;
            end;
          end;

        DBW3_FT_ABORT_FILE_UPLOAD:
          begin
            if LParts.TryGetValue(LReqId, LPartPath) then
            begin
              if TFile.Exists(LPartPath) then
                try TFile.Delete(LPartPath); except end;
              LParts.Remove(LReqId);
            end;
            SendFrame(DBW3_FT_RPC_RESPONSE, LReqId, TBytes.Create(0), ATimeoutMs);
          end;

        DBW3_FT_COMMIT_FILE_IF_MATCH:
          begin
            LObj := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(LPayload)) as TJSONObject;
            if LObj = nil then
            begin
              AbortAndZeroize;
              raise EDbWanProtocolException.Create('Invalid DBW3_FT_COMMIT_FILE_IF_MATCH JSON');
            end;
            try
              LRelPath := LObj.GetValue<string>('relPath', '');
              LBaseSha := LObj.GetValue<string>('baseSha', '');
              LBaseGen := StrToUInt64Def(LObj.GetValue<string>('baseGen', '0'), 0);
              LEntryObj := LObj.GetValue('entry') as TJSONObject;
              if LEntryObj = nil then
              begin
                AbortAndZeroize;
                raise EDbWanProtocolException.Create('Missing entry object in commit frame');
              end;
              LEntry := TDbSyncFileEntry.FromJsonObject(LEntryObj);
            finally
              LObj.Free;
            end;
            if not LParts.TryGetValue(LReqId, LPartPath) then
            begin
              LTagRnd := CryptoRandomBytes(4);
              LPartPath := TPath.Combine(ATargetStore.RootDir,
                '.dbsync.rx.' + BytesToHexLower(@LTagRnd[0], 4) + '.' + IntToStr(LReqId) + '.part');
              LFS := TFileStream.Create(LPartPath, fmCreate or fmShareExclusive);
              LFS.Free;
              LParts.Add(LReqId, LPartPath);
            end;
            LCommitRes := ATargetStore.CommitFileIfMatch(
              LPartPath, LRelPath, LBaseSha, LEntry, LBaseGen, LDetail);
            if TFile.Exists(LPartPath) then
              try TFile.Delete(LPartPath); except end;
            LParts.Remove(LReqId);
            SendFrame(DBW3_FT_RPC_RESPONSE, LReqId, TBytes.Create(Byte(Ord(LCommitRes))), ATimeoutMs);
          end;

        DBW3_FT_SMALL_FILE_PACK:
          begin
            if not TryDecodeSmallFilePackBytes(LPayload, LPackId, LPackEntries, LPackErr) then
            begin
              AbortAndZeroize;
              raise EDbWanProtocolException.Create('Bad small file pack: ' + LPackErr);
            end;
            LPackRes := ATargetStore.ApplySmallFilePack(LPackId, 0, LPackEntries);
            SetLength(LPackAck, 2 + Length(LPackRes));
            WriteUInt16BE(LPackAck, 0, Word(Length(LPackRes)));
            for I := 0 to High(LPackRes) do
              LPackAck[2 + I] := Byte(Ord(LPackRes[I].Status));
            SendFrame(DBW3_FT_PACK_ACK, LReqId, LPackAck, ATimeoutMs);
          end;

        DBW3_FT_KEEP_ALIVE:
          SendFrame(DBW3_FT_RPC_RESPONSE, LReqId, TBytes.Create(0), ATimeoutMs);

        DBW3_FT_CLOSE_FINAL:
          begin
            SendCloseFinal(DBW3_CLOSE_NORMAL);
            Break;
          end;
      else
        begin
          AbortAndZeroize;
          raise EDbWanProtocolException.CreateFmt('Unexpected DBW3 frame type: %d', [LType]);
        end;
      end;
    end;
  finally
    for LPartPath in LParts.Values do
      if TFile.Exists(LPartPath) then
        try TFile.Delete(LPartPath); except end;
    LParts.Free;
  end;
end;

end.
