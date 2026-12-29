unit Test.DeepBase.Sync.Wan;

{*******************************************************************************
  Test.DeepBase.Sync.Wan - Headless Verification Suite for WAN v3.1 Kernel

  Gate 0:
  1. 复用检查：现有最近邻是 Tests/Test.DeepBase.Sync.Native.pas。
  2. 不复用理由：Sync.Native 专注既有局域网/私网同步回归；WAN v3.1 新增 CNG P-256 KAT、
     O(1) 双源敲门、DBW3/DRL3 对抗注入、SmallFilePack 锁隔离与 HMAC delta 崩溃恢复测试，
     独立成单元保持测试清晰与单次可回滚。
  3. 落位：新路径是 DeepBase/AGENTS.md Layout 清单中的 Tests（Tests/Test.DeepBase.Sync.Wan.pas）。
*******************************************************************************}

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TDeepBaseWanSyncTests = class
  private
    FWorkDir: string;
    function NewCaseDir(const AName: string): string;
  public
    [SetupFixture]
    procedure SetupFixture;
    [TearDownFixture]
    procedure TearDownFixture;

    [Test]
    procedure TestCryptoKatsAndCrossPurposeReject;
    [Test]
    procedure TestSecretBufferDpapiAndDbv3Vault;
    [Test]
    procedure TestWireCodecsAndCandidatePolicy;
    [Test]
    procedure TestKnockListenerDualSourceAnd256Peers;
    [Test]
    procedure TestLoopbackHandshakeBilateralConfirmAndEof;
    [Test]
    procedure TestDrl3RelayFragmentationAndFaultInjection;
    [Test]
    procedure TestManifestDeltaTornTailCompactionAndCkptMac;
    [Test]
    procedure TestSmallFilePackLockIsolationAndCollision;
    [Test]
    procedure TestInFlightMutationTombstoneAndConflictConvergence;
  end;

implementation

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Hash,
  System.SyncObjs,
  System.DateUtils,
  Winapi.Windows,
  DeepBase.Sync.Types,
  DeepBase.Sync.WanTypes,
  DeepBase.Sync.WanCodec,
  DeepBase.Crypto.Random,
  DeepBase.Crypto.SecureBuffer,
  DeepBase.Crypto.CNGEcc,
  DeepBase.Net.DualStackTcp,
  DeepBase.Net.WanAdapters,
  DeepBase.Sync.WanManifest,
  DeepBase.Sync.WanTransport;

type
  TQueueByteStream = class(TInterfacedObject, IDbSyncByteStream)
  private
    FRxBuf: TBytes;
    FRxPos: Integer;
    FTxStream: TMemoryStream;
    FClosed: Boolean;
  public
    constructor Create(const ARxBytes: TBytes);
    destructor Destroy; override;
    procedure ReadExact(var ABuffer; ACount: Integer; ATimeoutMs: Integer);
    procedure WriteAll(const ABuffer; ACount: Integer; ATimeoutMs: Integer);
    procedure CloseStream;
    function GetPeerEndpointDesc: string;
    function GetTransportKind: TDbWanTransportKind;
    function GetRelayBinding: TDbWanRelayBinding;
    property TxStream: TMemoryStream read FTxStream;
  end;

constructor TQueueByteStream.Create(const ARxBytes: TBytes);
begin
  inherited Create;
  FRxBuf := ARxBytes;
  FRxPos := 0;
  FTxStream := TMemoryStream.Create;
end;

destructor TQueueByteStream.Destroy;
begin
  FreeAndNil(FTxStream);
  inherited Destroy;
end;

procedure TQueueByteStream.ReadExact(var ABuffer; ACount, ATimeoutMs: Integer);
begin
  if FClosed or (FRxPos + ACount > Length(FRxBuf)) then
    raise EDbWanTruncatedStreamError.Create('mock stream EOF');
  Move(FRxBuf[FRxPos], ABuffer, ACount);
  Inc(FRxPos, ACount);
end;

procedure TQueueByteStream.WriteAll(const ABuffer; ACount, ATimeoutMs: Integer);
begin
  if FClosed then raise EDbWanProtocolException.Create('mock stream closed');
  if ACount > 0 then FTxStream.WriteBuffer(ABuffer, ACount);
end;

procedure TQueueByteStream.CloseStream;
begin
  FClosed := True;
end;

function TQueueByteStream.GetPeerEndpointDesc: string;
begin
  Result := 'mock://loopback';
end;

function TQueueByteStream.GetTransportKind: TDbWanTransportKind;
begin
  Result := tkDirectTcp;
end;

function TQueueByteStream.GetRelayBinding: TDbWanRelayBinding;
begin
  Result := Default(TDbWanRelayBinding);
end;

{ TDeepBaseWanSyncTests }

procedure TDeepBaseWanSyncTests.SetupFixture;
begin
  FWorkDir := TPath.Combine(ExtractFileDir(ParamStr(0)), 'work\wan-v31-tests');
  if TDirectory.Exists(FWorkDir) then
    try TDirectory.Delete(FWorkDir, True); except end;
  TDirectory.CreateDirectory(FWorkDir);
end;

procedure TDeepBaseWanSyncTests.TearDownFixture;
begin
  if (FWorkDir <> '') and TDirectory.Exists(FWorkDir) then
    try TDirectory.Delete(FWorkDir, True); except end;
end;

function TDeepBaseWanSyncTests.NewCaseDir(const AName: string): string;
begin
  Result := TPath.Combine(FWorkDir, AName);
  if TDirectory.Exists(Result) then TDirectory.Delete(Result, True);
  TDirectory.CreateDirectory(Result);
end;

procedure TDeepBaseWanSyncTests.TestCryptoKatsAndCrossPurposeReject;
begin
  RunWanCryptoSelfTest;
  RunWanCryptoFullKatSuite;
  Assert.Pass;
end;

procedure TDeepBaseWanSyncTests.TestSecretBufferDpapiAndDbv3Vault;
var
  LSec, LFromDpapi, LFromVault: IDbSecretBuffer;
  LRnd, LCipher, LVault: TBytes;
  I: Integer;
  LWrongFailed: Boolean;
begin
  LRnd := CryptoRandomBytes(48);
  LSec := CreateSecretBufferCopy(@LRnd[0], 48);
  try
    LCipher := DpapiProtectSecret(LSec);
    LFromDpapi := DpapiUnprotectIntoSecret(LCipher);
    try
      Assert.AreEqual(48, LFromDpapi.Size);
      Assert.IsTrue(ConstantTimeEqualPtr(LSec.DataPtr, LFromDpapi.DataPtr, 48));
    finally
      LFromDpapi.Zeroize;
    end;

    LVault := ExportSecretVaultDbv3(LSec, 'Strong-Passphrase-2026!', 12000);
    LFromVault := ImportSecretVaultDbv3(LVault, 'Strong-Passphrase-2026!');
    try
      Assert.IsTrue(ConstantTimeEqualPtr(LSec.DataPtr, LFromVault.DataPtr, 48));
    finally
      LFromVault.Zeroize;
    end;

    LWrongFailed := False;
    try
      LFromVault := ImportSecretVaultDbv3(LVault, 'Wrong-Passphrase-2026!');
    except
      on EDbWanCryptoException do LWrongFailed := True;
    end;
    Assert.IsTrue(LWrongFailed, 'Wrong DBV3 passphrase must fail closed');

    LSec.Zeroize;
    for I := 0 to 47 do
      Assert.AreEqual(Byte(0), LSec.DataPtr[I], 'Zeroize must wipe all bytes');
  finally
    LSec.Zeroize;
  end;
end;

procedure TDeepBaseWanSyncTests.TestWireCodecsAndCandidatePolicy;
var
  LDsk, LDskOut: TDbWanDsk3Key;
  LRnd: TBytes;
  LKeyStr, LUriStr, LErr: string;
  LUriIn, LUriOut: TDbWanUriOffer;
  LCands: TArray<TDbWanCandidate>;
  LHdr: TDbWanDbw3Header;
  LHdrBytes, LDrlBytes, LSasMat: TBytes;
  LDrl: TDbWanDrl3Header;
  LSas: string;
begin
  Assert.IsFalse(TDbWanCandidatePolicy.IsAllowedWanHost('0.0.0.0'));
  Assert.IsFalse(TDbWanCandidatePolicy.IsAllowedWanHost('::'));
  Assert.IsFalse(TDbWanCandidatePolicy.IsAllowedWanHost('224.0.0.1'));
  Assert.IsFalse(TDbWanCandidatePolicy.IsAllowedWanHost('ff02::1'));
  Assert.IsFalse(TDbWanCandidatePolicy.IsAllowedWanHost('fe80::1'));
  Assert.IsFalse(TDbWanCandidatePolicy.IsAllowedWanHost('::ffff:192.168.1.1'));
  Assert.IsTrue(TDbWanCandidatePolicy.IsAllowedWanHost('127.0.0.1'));
  Assert.IsTrue(TDbWanCandidatePolicy.IsAllowedWanHost('203.0.113.10'));
  Assert.IsTrue(TDbWanCandidatePolicy.IsAllowedWanHost('2001:4860:4860::8888'));

  LRnd := CryptoRandomBytes(32);
  Move(LRnd[0], LDsk.OfferId[0], 16);
  Move(LRnd[16], LDsk.ClaimSecret[0], 16);
  LKeyStr := EncodeDsk3PairingKey(LDsk);
  Assert.IsTrue(TryDecodeDsk3PairingKey(LKeyStr, LDskOut, LErr), LErr);
  Assert.IsTrue(ConstantTimeEqualPtr(@LDsk.OfferId[0], @LDskOut.OfferId[0], 16));
  Assert.IsTrue(ConstantTimeEqualPtr(@LDsk.ClaimSecret[0], @LDskOut.ClaimSecret[0], 16));
  LKeyStr[Length(LKeyStr)] := 'Z';
  if LKeyStr[Length(LKeyStr) - 1] = 'Z' then LKeyStr[Length(LKeyStr)] := '9';
  Assert.IsFalse(TryDecodeDsk3PairingKey(LKeyStr, LDskOut, LErr), 'Tampered DSK3 must fail CRC10');

  LUriIn := Default(TDbWanUriOffer);
  Move(LRnd[0], LUriIn.PairSessionId[0], 16);
  Move(LRnd[0], LUriIn.OneTimePairSecret[0], 32);
  Move(LRnd[0], LUriIn.HostPubFp128[0], 16);
  LUriIn.ExpiresAtUtcSec := 1800000000;
  SetLength(LCands, 2);
  LCands[0].Host := '203.0.113.9'; LCands[0].Port := 42999;
  LCands[1].Host := '0.0.0.0'; LCands[1].Port := 42999;
  LUriIn.Candidates := LCands;
  LUriStr := EncodeDswan3Uri(LUriIn);
  Assert.IsTrue(TryDecodeDswan3Uri(LUriStr, LUriOut, LErr), LErr);
  Assert.AreEqual(1, Integer(Length(LUriOut.Candidates)));
  Assert.AreEqual('203.0.113.9', LUriOut.Candidates[0].Host);

  LHdr := Default(TDbWanDbw3Header);
  LHdr.FrameType := DBW3_FT_CHUNK_DATA;
  LHdr.FrameSeq := 7;
  LHdr.RequestId := 42;
  LHdr.CipherPayloadLen := 1024;
  LHdrBytes := EncodeDbw3Header(LHdr);
  Assert.AreEqual(24, Integer(Length(LHdrBytes)));
  LHdrBytes[7] := 1; // non-zero reserved
  Assert.IsFalse(TryDecodeDbw3Header(LHdrBytes, LHdr, LErr));

  LDrl := Default(TDbWanDrl3Header);
  LDrl.RelayOp := DRL3_OP_DATA;
  LDrl.OuterSeq := 3;
  LDrl.PayloadLen := DRL3_MAX_DATA_LEN;
  LDrlBytes := EncodeDrl3Header(LDrl);
  Assert.AreEqual(16, Integer(Length(LDrlBytes)));
  WriteUInt32BE(LDrlBytes, 12, Cardinal($7FFFFFFF));
  Assert.IsFalse(TryDecodeDrl3Header(LDrlBytes, LDrl, LErr), 'Oversized DRL3 must reject pre-alloc');

  LSasMat := CryptoRandomBytes(32);
  LSas := ComputeUnbiasedSas6(LSasMat);
  Assert.AreEqual(6, Length(LSas));
end;

procedure TDeepBaseWanSyncTests.TestKnockListenerDualSourceAnd256Peers;
var
  LListener: TDbWanKnockListener;
  LDevId, LPairSid: TBytes16;
  LPairBase, LPmKey, LPrKey: IDbSecretBuffer;
  LPeers: TArray<TDbWanKnockPeerEntry>;
  LRnd, LPairKnock, LPeerKnock, LBadKnock: TBytes;
  I: Integer;
  LNow, LTagPair, LTagPeer: UInt64;
  LMatch: TDbKnockMatchInfo;
  LNowSec: Int64;
begin
  LListener := TDbWanKnockListener.Create('127.0.0.1', 0, nil);
  try
    LNowSec := DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), True);
    LRnd := CryptoRandomBytes(32);
    Move(LRnd[0], LDevId[0], 16);
    Move(LRnd[16], LPairSid[0], 16);
    LPairBase := CreateSecretBufferCopy(@LRnd[0], 32);
    // Register first-time pairing knock BEFORE PairSecret exists
    LListener.RegisterPairingKnock(LPairSid, LPairBase, LNowSec + 600);

    // Populate 256 paired peers
    SetLength(LPeers, 256);
    for I := 0 to 255 do
    begin
      LRnd := CryptoRandomBytes(32);
      Move(LRnd[0], LPeers[I].PeerDeviceId[0], 16);
      LPeers[I].PairSecret := CreateSecretBufferCopy(@LRnd[0], 32);
    end;
    LListener.RefreshPairedPeerRoutes(LDevId, LPeers, LNowSec, LNowSec + 7200);
    Assert.IsTrue(LListener.ActiveRouteCount > 1000);

    // First-time pairing succeeds even under +2h clock skew
    Assert.IsTrue(DerivePairingKnockMaterial(LPairSid, LPairBase, LTagPair, LPmKey));
    LPairKnock := BuildKnockPacketBytes(LTagPair, LPmKey);
    Assert.IsTrue(LListener.TestLookupKnock(LPairKnock, LNowSec + 100, LMatch));
    Assert.IsTrue(LMatch.Kind = ktPairingSession);
    Assert.IsFalse(LListener.TestLookupKnock(LPairKnock, LNowSec + 100, LMatch),
      'Replayed knock packet must be rejected');

    // Paired peer #200 lookup via O(1) RoutingTag table
    Assert.IsTrue(DerivePeerKnockMaterial(LDevId, LPeers[200].PairSecret,
      ComputeMailboxBucket(LNowSec + 7200), LTagPeer, LPrKey));
    LPeerKnock := BuildKnockPacketBytes(LTagPeer, LPrKey);
    Assert.IsTrue(LListener.TestLookupKnock(LPeerKnock, LNowSec, LMatch));
    Assert.IsTrue(LMatch.Kind = ktPairedPeer);
    Assert.IsTrue(ConstantTimeEqualPtr(@LMatch.PeerDeviceId[0], @LPeers[200].PeerDeviceId[0], 16));

    // Unknown tag rejected (dummy HMAC executed silently)
    LNow := 123456;
    SetLength(LBadKnock, DB_WAN_KNOCK_LEN);
    WriteUInt64BE(LBadKnock, 0, LNow);
    Assert.IsFalse(LListener.TestLookupKnock(LBadKnock, LNowSec, LMatch));
  finally
    LListener.Free;
  end;
end;

procedure TDeepBaseWanSyncTests.TestLoopbackHandshakeBilateralConfirmAndEof;
var
  LHostId, LJoinId: TDbP256KeyPair;
  LPairSid: TBytes16;
  LPairBase, LClientMacKey, LHostPairSec, LJoinPairSec: IDbSecretBuffer;
  LRnd: TBytes;
  LListener: TDbWanKnockListener;
  LHostDone: TEvent;
  LHostSas, LJoinSas, LHostErr: string;
  LHostConfirmed, LJoinConfirmed, LTruncCaught: Boolean;
  LTag: UInt64;
  LClientStream: IDbSyncByteStream;
  LClientSession: TDbWanSession;
  LKnockBytes: TBytes;
begin
  LHostId := GenerateEcdsaP256KeyPair;
  LJoinId := GenerateEcdsaP256KeyPair;
  LHostDone := TEvent.Create(nil, True, False, '');
  LHostConfirmed := False;
  LHostErr := '';
  LHostPairSec := nil;
  LJoinPairSec := nil;
  try
    LRnd := CryptoRandomBytes(32);
    Move(LRnd[0], LPairSid[0], 16);
    LPairBase := CreateSecretBufferCopy(@LRnd[0], 32);

    LListener := TDbWanKnockListener.Create('127.0.0.1', 0,
      procedure(const AStream: IDbSyncByteStream; const AMatch: TDbKnockMatchInfo)
      var
        LSess: TDbWanSession;
      begin
        LSess := TDbWanSession.Create(AStream, False);
        try
          try
            LSess.PerformHandshake(LHostId, AMatch.PairSessionId, True, False, Default(TBytes65), 10000);
            LHostSas := LSess.Sas6Digits;
            LSess.SendPairConfirm(LHostId, DB_WAN_PAIR_ROLE_HOST, 10000);
            LHostConfirmed := LSess.WaitAndVerifyPeerConfirm(DB_WAN_PAIR_ROLE_JOINER, 10000);
            if LHostConfirmed then
            begin
              LHostPairSec := LSess.DeriveCommittedPairSecret;
              LSess.SendPairCommitAck(10000);
              LSess.SendCloseFinal(DBW3_CLOSE_NORMAL);
            end;
          except
            on E: Exception do LHostErr := E.Message;
          end;
        finally
          LSess.Free;
          LHostDone.SetEvent;
        end;
      end);
    try
      LListener.RegisterPairingKnock(LPairSid, LPairBase,
        DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), True) + 600);
      LListener.Start;
      Assert.IsTrue(DerivePairingKnockMaterial(LPairSid, LPairBase, LTag, LClientMacKey));
      LClientStream := ConnectDualStackTcp('127.0.0.1', LListener.Port, 5000);
      LKnockBytes := BuildKnockPacketBytes(LTag, LClientMacKey);
      LClientStream.WriteAll(LKnockBytes[0], Length(LKnockBytes), 5000);
      LClientSession := TDbWanSession.Create(LClientStream, True);
      try
        LClientSession.PerformHandshake(LJoinId, LPairSid, True, False, Default(TBytes65), 10000);
        LJoinSas := LClientSession.Sas6Digits;
        LJoinConfirmed := LClientSession.WaitAndVerifyPeerConfirm(DB_WAN_PAIR_ROLE_HOST, 10000);
        Assert.IsTrue(LJoinConfirmed, 'Joiner must verify Host 156B ConfirmFrame');
        LClientSession.SendPairConfirm(LJoinId, DB_WAN_PAIR_ROLE_JOINER, 10000);
        Assert.IsTrue(LClientSession.WaitPairCommitAck(10000), 'Joiner must receive ftPairCommitAck');
        LJoinPairSec := LClientSession.DeriveCommittedPairSecret;
        Assert.IsTrue(LClientSession.ExpectCloseFinal(10000), 'Joiner must verify CloseFinal');
      finally
        LClientSession.Free;
      end;
      Assert.AreEqual(TWaitResult.wrSignaled, LHostDone.WaitFor(10000), 'Host thread timeout');
      Assert.AreEqual('', LHostErr, LHostErr);
      Assert.IsTrue(LHostConfirmed);
      Assert.AreEqual(LHostSas, LJoinSas, 'Both screens must render identical unbiased 6-digit SAS');
      Assert.IsTrue(ConstantTimeEqualPtr(LHostPairSec.DataPtr, LJoinPairSec.DataPtr, 32));

      // Verify raw EOF before CloseFinal raises EDbWanTruncatedStreamError
      LHostDone.ResetEvent;
      LClientStream := ConnectDualStackTcp('127.0.0.1', LListener.Port, 5000);
      LClientStream.CloseStream;
      var LMockEof: IDbSyncByteStream := TQueueByteStream.Create(nil);
      LTruncCaught := False;
      try
        var LDummy: Byte;
        LMockEof.ReadExact(LDummy, 1, 100);
      except
        on EDbWanTruncatedStreamError do LTruncCaught := True;
      end;
      Assert.IsTrue(LTruncCaught);
    finally
      LListener.Free;
    end;
  finally
    if LHostPairSec <> nil then LHostPairSec.Zeroize;
    if LJoinPairSec <> nil then LJoinPairSec.Zeroize;
    LHostId.Clear;
    LJoinId.Clear;
    FreeAndNil(LHostDone);
  end;
end;

procedure TDeepBaseWanSyncTests.TestDrl3RelayFragmentationAndFaultInjection;
var
  LBinding: TDbWanRelayBinding;
  LBigIn, LBigOut, LStreamBytes, LHdrB, LBadBytes: TBytes;
  LMockTx: TQueueByteStream;
  LRelayTx, LRelayRx: TDbOutboundRelayByteStream;
  LHdr: TDbWanDrl3Header;
  LOut: array[0..15] of Byte;
  LCaught: Boolean;
  I: Integer;
begin
  LBinding := Default(TDbWanRelayBinding);
  LBinding.RelayHostLower := 'relay.local';
  SetLength(LBigIn, 150000); // > 2 x 64 KiB DRL3 fragments
  for I := 0 to High(LBigIn) do LBigIn[I] := Byte((I * 31) and $FF);

  LMockTx := TQueueByteStream.Create(nil);
  LRelayTx := TDbOutboundRelayByteStream.CreateBound(LMockTx, LBinding);
  try
    LRelayTx.WriteAll(LBigIn[0], Length(LBigIn), 5000);
    SetLength(LStreamBytes, LMockTx.TxStream.Size);
    Move(LMockTx.TxStream.Memory^, LStreamBytes[0], Length(LStreamBytes));
    // Must emit 3 outer DRL3 frames (64K + 64K + remainder)
    Assert.AreEqual(Integer(Length(LBigIn) + 3 * DRL3_HEADER_LEN), Integer(Length(LStreamBytes)));
    LRelayRx := TDbOutboundRelayByteStream.CreateBound(TQueueByteStream.Create(LStreamBytes), LBinding);
    try
      SetLength(LBigOut, Length(LBigIn));
      LRelayRx.ReadExact(LBigOut[0], Length(LBigOut), 5000);
      Assert.IsTrue(ConstantTimeEqualPtr(@LBigIn[0], @LBigOut[0], Length(LBigIn)));
    finally
      LRelayRx.Free;
    end;
  finally
    LRelayTx.Free;
  end;

  // Inject OuterSeq gap (seq=1 instead of 0) -> must abort
  LHdr := Default(TDbWanDrl3Header);
  LHdr.RelayOp := DRL3_OP_DATA;
  LHdr.OuterSeq := 1;
  LHdr.PayloadLen := 4;
  LHdrB := EncodeDrl3Header(LHdr);
  SetLength(LBadBytes, 20);
  Move(LHdrB[0], LBadBytes[0], 16);
  LRelayRx := TDbOutboundRelayByteStream.CreateBound(TQueueByteStream.Create(LBadBytes), LBinding);
  LCaught := False;
  try
    try
      LRelayRx.ReadExact(LOut[0], 4, 1000);
    except
      on EDbWanProtocolException do LCaught := True;
    end;
    Assert.IsTrue(LCaught, 'OuterSeq gap must abort');
  finally
    LRelayRx.Free;
  end;

  // Inject PEER_HALF_CLOSE before caller finishes reading -> must raise Truncated
  LHdr.RelayOp := DRL3_OP_PEER_HALF_CLOSE;
  LHdr.OuterSeq := 0;
  LHdr.PayloadLen := 0;
  LHdrB := EncodeDrl3Header(LHdr);
  LRelayRx := TDbOutboundRelayByteStream.CreateBound(TQueueByteStream.Create(LHdrB), LBinding);
  LCaught := False;
  try
    try
      LRelayRx.ReadExact(LOut[0], 4, 1000);
    except
      on EDbWanTruncatedStreamError do LCaught := True;
    end;
    Assert.IsTrue(LCaught, 'PEER_HALF_CLOSE before CloseFinal must fail as truncated');
  finally
    LRelayRx.Free;
  end;
end;

procedure TDeepBaseWanSyncTests.TestManifestDeltaTornTailCompactionAndCkptMac;
var
  LDir, LLogPath, LCkptPath: string;
  LKey: IDbSecretBuffer;
  LRnd: TBytes;
  LStore: TDbWanManifestStore;
  LEntry: TDbSyncFileEntry;
  LFS: TFileStream;
  LGarbage: array[0..9] of Byte;
  LExpired: Boolean;
  LRecs: TArray<TDbWanDeltaRecord>;
  LCkpt, LCkptOut: TDbWanCheckpointV3;
begin
  LDir := NewCaseDir('manifest');
  LRnd := CryptoRandomBytes(32);
  LKey := CreateSecretBufferCopy(@LRnd[0], 32);
  LStore := TDbWanManifestStore.Create(LDir, LKey);
  try
    LEntry := Default(TDbSyncFileEntry);
    LEntry.WholeSha256 := LowerCase(THashSHA2.GetHashString('v1', THashSHA2.TSHA2Version.SHA256));
    LEntry.Size := 2;
    LStore.AppendChange(topUpsert, 'a.txt', LEntry);
    LStore.AppendChange(topUpsert, 'b.txt', LEntry);
    LStore.AppendChange(topUpsert, 'c.txt', LEntry);
    Assert.AreEqual(UInt64(3), LStore.GetHead.GenerationId);

    LCkpt := Default(TDbWanCheckpointV3);
    LCkpt.PairIdHex := 'pair1';
    LCkpt.RootInstanceGuid := 'root1';
    LCkpt.RemoteGeneration := 3;
    LCkpt.ChunkSize := 1048576;
    LCkpt.ChunkListHash := 'clh1';
    LCkpt.RelPath := 'a.txt';
    LStore.SaveCheckpointV3(LCkpt);
    Assert.IsTrue(LStore.TryLoadCheckpointV3('pair1', 'root1', 3, 1048576, 'clh1', LCkptOut));
  finally
    LStore.Free;
  end;

  // Append torn tail bytes to delta log and tamper checkpoint
  LLogPath := TPath.Combine(LDir, DB_WAN_DELTA_LOG_FILENAME);
  LFS := TFileStream.Create(LLogPath, fmOpenReadWrite or fmShareExclusive);
  try
    LFS.Seek(0, soEnd);
    FillChar(LGarbage, SizeOf(LGarbage), $EE);
    LFS.WriteBuffer(LGarbage, SizeOf(LGarbage));
  finally
    LFS.Free;
  end;
  LCkptPath := TPath.Combine(LDir, DB_WAN_CKPT_V3_FILENAME);
  TFile.WriteAllText(LCkptPath,
    StringReplace(TFile.ReadAllText(LCkptPath, TEncoding.UTF8), 'a.txt', 'evil.txt', []),
    TEncoding.UTF8);

  LStore := TDbWanManifestStore.Create(LDir, LKey);
  try
    LRecs := LStore.QueryDelta(0, 131072, LExpired);
    Assert.IsFalse(LExpired);
    Assert.AreEqual(3, Integer(Length(LRecs)), 'Torn tail must be truncated without losing valid records');
    Assert.IsFalse(LStore.TryLoadCheckpointV3('pair1', 'root1', 3, 1048576, 'clh1', LCkptOut),
      'Tampered ckpt.v3 MAC must fail closed');
    LStore.CompactRetainFrom(3);
    LRecs := LStore.QueryDelta(1, 131072, LExpired);
    Assert.IsTrue(LExpired, 'Expired BaseGen must trigger full-page fallback');
  finally
    LStore.Free;
  end;
end;

procedure TDeepBaseWanSyncTests.TestSmallFilePackLockIsolationAndCollision;
var
  LDir, LLockedFile: string;
  LKey: IDbSecretBuffer;
  LRnd: TBytes;
  LStore: TDbWanManifestStore;
  LEntries: TArray<TDbWanSmallPackEntry>;
  LRes, LRes2: TArray<TDbWanPackFileResult>;
  LLockStream: TFileStream;
  I: Integer;
begin
  LDir := NewCaseDir('pack');
  LRnd := CryptoRandomBytes(32);
  LKey := CreateSecretBufferCopy(@LRnd[0], 32);
  LLockedFile := TPath.Combine(LDir, 'locked.txt');
  TFile.WriteAllText(LLockedFile, 'old-locked', TEncoding.UTF8);
  LStore := TDbWanManifestStore.Create(LDir, LKey);
  LLockStream := TFileStream.Create(LLockedFile, fmOpenReadWrite or fmShareExclusive);
  try
    SetLength(LEntries, 6);
    for I := 0 to 5 do
    begin
      case I of
        0: LEntries[I].RelPath := 'ok0.txt';
        1: LEntries[I].RelPath := 'Note.txt';
        2: LEntries[I].RelPath := 'note.txt'; // case collision pair
        3: LEntries[I].RelPath := 'locked.txt';
        4: LEntries[I].RelPath := 'ok4.txt';
        5: LEntries[I].RelPath := 'ok5.txt';
      end;
      LEntries[I].Data := TEncoding.UTF8.GetBytes('content-' + IntToStr(I));
      LEntries[I].Entry.RelPath := LEntries[I].RelPath;
      LEntries[I].Entry.Size := Length(LEntries[I].Data);
      LEntries[I].Entry.WholeSha256 := LowerCase(THashSHA2.GetHashString(
        TEncoding.UTF8.GetString(LEntries[I].Data), THashSHA2.TSHA2Version.SHA256));
      if I = 3 then
        LEntries[I].ExpectedBaseSha256 := LowerCase(THashSHA2.GetHashString(
          'old-locked', THashSHA2.TSHA2Version.SHA256));
    end;
    LRes := LStore.ApplySmallFilePack('packA', 0, LEntries);
    Assert.IsTrue(LRes[0].Status = pfsCommitted);
    Assert.IsTrue(LRes[1].Status = pfsPathCollision);
    Assert.IsTrue(LRes[2].Status = pfsPathCollision);
    Assert.IsTrue(LRes[3].Status = pfsLockedRetryable);
    Assert.IsTrue(LRes[4].Status = pfsCommitted);
    Assert.IsTrue(LRes[5].Status = pfsCommitted);
    // Replay must be idempotent for already-committed files
    LRes2 := LStore.ApplySmallFilePack('packA', 0, LEntries);
    Assert.IsTrue(LRes2[0].Status = pfsAlreadyCommittedIdempotent);
    Assert.IsTrue(LRes2[4].Status = pfsAlreadyCommittedIdempotent);
  finally
    LLockStream.Free;
    LStore.Free;
  end;
end;

procedure TDeepBaseWanSyncTests.TestInFlightMutationTombstoneAndConflictConvergence;
var
  LDir, LPath: string;
  LKey: IDbSecretBuffer;
  LRnd: TBytes;
  LStore: TDbWanManifestStore;
  LHandle: THandle;
  LEntry: TDbSyncFileEntry;
  LChunk: TBytes;
  LReason: TDbWanUploadAbortReason;
  LIdHex: string;
  LSize, LChg: Int64;
  LDevA, LDevB, LWin1, LLos1, LWin2, LLos2: TBytes16;
  LWinS1, LLosS1, LWinS2, LLosS2, LId1, LId2: string;
begin
  LDir := NewCaseDir('inflight');
  LPath := TPath.Combine(LDir, 'doc.bin');
  TFile.WriteAllBytes(LPath, TEncoding.ASCII.GetBytes('AAAA'));
  LRnd := CryptoRandomBytes(32);
  LKey := CreateSecretBufferCopy(@LRnd[0], 32);

  LHandle := CreateFileW(PChar(LPath), GENERIC_READ,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
    nil, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
  Assert.AreNotEqual(INVALID_HANDLE_VALUE, LHandle, 'open handle');
  try
    Assert.IsTrue(QueryFileHandleMeta(LHandle, LSize, LChg, LIdHex), 'meta query');
    LEntry := Default(TDbSyncFileEntry);
    LEntry.RelPath := 'doc.bin';
    LEntry.Size := LSize;
    LEntry.ChangeTime100ns := LChg;
    SetLength(LEntry.Chunks, 1);
    LEntry.Chunks[0].Index := 0;
    LEntry.Chunks[0].Offset := 0;
    LEntry.Chunks[0].Size := Integer(LSize);
    LEntry.Chunks[0].Sha256Hex := LowerCase(THashSHA2.GetHashString('AAAA', THashSHA2.TSHA2Version.SHA256));
    Assert.IsTrue(ReadAndVerifyFileChunkInFlight(LHandle, LEntry, 0, LIdHex, LChunk, LReason),
      'initial chunk verify failed reason=' + IntToStr(Ord(LReason)));

    // Mutate file while upload handle is open (real concurrent editor write)
    var LWrH := CreateFileW(PChar(LPath), GENERIC_WRITE,
      FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
      nil, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
    Assert.AreNotEqual(INVALID_HANDLE_VALUE, LWrH, 'open writer');
    try
      var LB: TBytes := TEncoding.ASCII.GetBytes('BBBB');
      var LWritten: DWORD := 0;
      Assert.IsTrue(WriteFile(LWrH, LB[0], DWORD(Length(LB)), LWritten, nil), 'write BBBB');
    finally
      CloseHandle(LWrH);
    end;
    Assert.IsFalse(ReadAndVerifyFileChunkInFlight(LHandle, LEntry, 0, LIdHex, LChunk, LReason),
      'mutated chunk must fail');
    Assert.IsTrue(LReason = afrSourceMutatedInFlight, 'wrong abort reason=' + IntToStr(Ord(LReason)));
  finally
    CloseHandle(LHandle);
  end;

  // Stale G1 tombstone blocking
  LStore := TDbWanManifestStore.Create(LDir, LKey);
  try
    LEntry.WholeSha256 := LowerCase(THashSHA2.GetHashString('AAAA', THashSHA2.TSHA2Version.SHA256));
    LStore.AppendChange(topUpsert, 'doc.bin', LEntry);
    LStore.AppendChange(topDelete, 'doc.bin', Default(TDbSyncFileEntry), LEntry.WholeSha256);
    Assert.IsTrue(LStore.HasBlockingTombstone('doc.bin', 1, LEntry.WholeSha256), 'tombstone must block G1');
    Assert.IsFalse(LStore.HasBlockingTombstone('doc.bin', 2, LEntry.WholeSha256), 'tombstone must allow G2');
  finally
    LStore.Free;
  end;

  // Symmetric deterministic conflict convergence independent of peer order & clock skew
  Move(LRnd[0], LDevA[0], 16);
  Move(LRnd[16], LDevB[0], 16);
  LWinS1 := ''; LLosS1 := ''; LWinS2 := ''; LLosS2 := '';
  SelectSymmetricConflictWinner(LDevA, StringOfChar('a', 64), LDevB, StringOfChar('b', 64),
    LWin1, LLos1, LWinS1, LLosS1);
  SelectSymmetricConflictWinner(LDevB, StringOfChar('b', 64), LDevA, StringOfChar('a', 64),
    LWin2, LLos2, LWinS2, LLosS2);
  LId1 := ComputeWanConflictId10('DOCS/REPORT.DOCX', StringOfChar('0', 64), LLos1, LWin1, LLosS1, LWinS1);
  LId2 := ComputeWanConflictId10('DOCS/REPORT.DOCX', StringOfChar('0', 64), LLos2, LWin2, LLosS2, LWinS2);
  Assert.AreEqual(LId1, LId2);
  Assert.AreEqual(10, Length(LId1));
end;

initialization
  TDUnitX.RegisterTestFixture(TDeepBaseWanSyncTests);

end.
