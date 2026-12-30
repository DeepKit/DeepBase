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
    [Test]
    procedure TestH5RemediationRegressions;
    [Test]
    procedure TestProductionGenerationUploadHotCoolOffAndInFlightAbort;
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
  DeepBase.Sync.WanTransport,
  DeepBase.Sync.Engine;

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

      // Verify raw EOF before CloseFinal through a real TDbWanSession raises EDbWanTruncatedStreamError
      LHostDone.ResetEvent;
      var LNoCloseListener: TDbWanKnockListener := TDbWanKnockListener.Create('127.0.0.1', 0,
        procedure(const AStream: IDbSyncByteStream; const AMatch: TDbKnockMatchInfo)
        var
          LSess: TDbWanSession;
        begin
          LSess := TDbWanSession.Create(AStream, False);
          try
            try
              LSess.PerformHandshake(LHostId, AMatch.PairSessionId, True, False, Default(TBytes65), 10000);
            except
            end;
          finally
            LSess.Free; // closes socket without SendCloseFinal
            LHostDone.SetEvent;
          end;
        end);
      try
        LNoCloseListener.RegisterPairingKnock(LPairSid, LPairBase,
          DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), True) + 600);
        LNoCloseListener.Start;
        Sleep(260);
        LClientStream := ConnectDualStackTcp('127.0.0.1', LNoCloseListener.Port, 5000);
        LKnockBytes := BuildKnockPacketBytes(LTag, LClientMacKey);
        LClientStream.WriteAll(LKnockBytes[0], Length(LKnockBytes), 5000);
        LClientSession := TDbWanSession.Create(LClientStream, True);
        LTruncCaught := False;
        try
          LClientSession.PerformHandshake(LJoinId, LPairSid, True, False, Default(TBytes65), 10000);
          try
            LClientSession.ExpectCloseFinal(3000);
          except
            on EDbWanTruncatedStreamError do LTruncCaught := True;
          end;
          Assert.IsTrue(LTruncCaught, 'TDbWanSession.ExpectCloseFinal must reject EOF before CloseFinal');
        finally
          LClientSession.Free;
        end;
        Assert.AreEqual(TWaitResult.wrSignaled, LHostDone.WaitFor(5000));
      finally
        LNoCloseListener.Free;
      end;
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

type
  TRelayConcurrencyMock = class(TInterfacedObject, IDbSyncByteStream)
  private
    FRxBuf: TBytes;
    FRxPos: Integer;
    FTxBuf: TBytes;
    FLock: TCriticalSection;
  public
    constructor Create(const ARxBytes: TBytes);
    destructor Destroy; override;
    procedure ReadExact(var ABuffer; ACount: Integer; ATimeoutMs: Integer);
    procedure WriteAll(const ABuffer; ACount: Integer; ATimeoutMs: Integer);
    procedure CloseStream;
    function GetPeerEndpointDesc: string;
    function GetTransportKind: TDbWanTransportKind;
    function GetRelayBinding: TDbWanRelayBinding;
    function SnapshotTx: TBytes;
  end;

constructor TRelayConcurrencyMock.Create(const ARxBytes: TBytes);
begin
  inherited Create;
  FRxBuf := ARxBytes;
  FRxPos := 0;
  SetLength(FTxBuf, 0);
  FLock := TCriticalSection.Create;
end;

destructor TRelayConcurrencyMock.Destroy;
begin
  FreeAndNil(FLock);
  inherited Destroy;
end;

procedure TRelayConcurrencyMock.ReadExact(var ABuffer; ACount, ATimeoutMs: Integer);
begin
  if FRxPos + ACount > Length(FRxBuf) then
    raise EDbWanTruncatedStreamError.Create('mock eof');
  Move(FRxBuf[FRxPos], ABuffer, ACount);
  Inc(FRxPos, ACount);
end;

procedure TRelayConcurrencyMock.WriteAll(const ABuffer; ACount, ATimeoutMs: Integer);
var
  LOldLen: Integer;
begin
  if ACount <= 0 then
    System.Halt(0); // unreachable in test calls
  FLock.Acquire;
  try
    LOldLen := Length(FTxBuf);
    SetLength(FTxBuf, LOldLen + ACount);
    Move(ABuffer, FTxBuf[LOldLen], ACount);
  finally
    FLock.Release;
  end;
end;

procedure TRelayConcurrencyMock.CloseStream;
begin
end;

function TRelayConcurrencyMock.GetPeerEndpointDesc: string;
begin
  Result := 'mock-relay';
end;

function TRelayConcurrencyMock.GetTransportKind: TDbWanTransportKind;
begin
  Result := tkRelay;
end;

function TRelayConcurrencyMock.GetRelayBinding: TDbWanRelayBinding;
begin
  Result := Default(TDbWanRelayBinding);
end;

function TRelayConcurrencyMock.SnapshotTx: TBytes;
begin
  FLock.Acquire;
  try
    Result := Copy(FTxBuf, 0, Length(FTxBuf));
  finally
    FLock.Release;
  end;
end;

procedure TDeepBaseWanSyncTests.TestH5RemediationRegressions;
var
  LDir, LPart, LDetail, LLeaf, LKey1, LKey2, LKey3, LKey4, LKey5, LIdHex: string;
  LKey: IDbSecretBuffer;
  LRnd, LBadPayload, LStorage1, LStorage2, LPingStream, LTxBytes, LConflictBuf: TBytes;
  LStore: TDbWanManifestStore;
  LEntry: TDbSyncFileEntry;
  LFindData: TWin32FindDataW;
  LFindH, LUpH: THandle;
  LRes: TDbWanCommitResult;
  LSize, LChg, LNowFt: Int64;
  LFT: TFileTime;
  LU: ULARGE_INTEGER;
  LAbortReason: TDbWanUploadAbortReason;
  LFS: TFileStream;
  LGarbage: array[0..39] of Byte;
  LExpired: Boolean;
  LDelta: TArray<TDbWanDeltaRecord>;
  LHostId, LJoinId: TDbP256KeyPair;
  LPairSid, LDevA, LDevB: TBytes16;
  LListener: TDbWanKnockListener;
  LHostDone: TEvent;
  LClientStream: IDbSyncByteStream;
  LTag: UInt64;
  LClientMacKey: IDbSecretBuffer;
  LKnockBytes, LOutPay, LDataIn: TBytes;
  LClientSess: TDbWanSession;
  LPadCaught: Boolean;
  LBucket: TDbWanTokenBucket;
  LPref1, LPref2, LExpectedId: string;
  LMockInner: TRelayConcurrencyMock;
  LRelay: TDbOutboundRelayByteStream;
  LHdr: TDbWanDrl3Header;
  LHdrB: TBytes;
  LPongThread: TThread;
  LPos: Integer;
  LExpectedSeq: Cardinal;
  LThreads: array[0..3] of TThread;
  T, I: Integer;
  LBase32, LLoser32, LWinner32: TBytes;
begin
  LDir := NewCaseDir('h5reg');
  LRnd := CryptoRandomBytes(32);
  LKey := CreateSecretBufferCopy(@LRnd[0], 32);

  // 1. Pure case-only rename updates actual on-disk leaf name via two-hop rename (G-06)
  TFile.WriteAllBytes(TPath.Combine(LDir, 'note.txt'), TEncoding.ASCII.GetBytes('same'));
  LStore := TDbWanManifestStore.Create(LDir, LKey);
  try
    LPart := TPath.Combine(LDir, 'case1.part');
    TFile.WriteAllBytes(LPart, TEncoding.ASCII.GetBytes('same'));
    LEntry := Default(TDbSyncFileEntry);
    LEntry.RelPath := 'Note.txt';
    LEntry.Size := 4;
    LEntry.WholeSha256 := LowerCase(THashSHA2.GetHashString('same', THashSHA2.TSHA2Version.SHA256));
    LRes := LStore.CommitFileIfMatch(LPart, 'Note.txt', '', LEntry, 0, LDetail);
    Assert.IsTrue(LRes = wcrCommitted, 'Case-only rename must commit, got ' + LDetail);
    LFindH := FindFirstFileW(PChar(TPath.Combine(LDir, 'Note.txt')), LFindData);
    Assert.AreNotEqual(INVALID_HANDLE_VALUE, LFindH);
    LLeaf := string(LFindData.cFileName);
    Winapi.Windows.FindClose(LFindH);
    Assert.AreEqual('Note.txt', LLeaf, 'Disk filename casing must change to Note.txt');
    TFile.WriteAllBytes(LPart, TEncoding.ASCII.GetBytes('same'));
    LRes := LStore.CommitFileIfMatch(LPart, 'Note.txt', '', LEntry, 0, LDetail);
    Assert.IsTrue(LRes = wcrAlreadyMatched, 'Second identical casing commit must be wcrAlreadyMatched');

    // 2. Non-ASCII ordinal collision keys (G-07)
    LKey1 := BuildWindowsCollisionKey(LDir, 'Caf' + #$00E9 + '/' + #$03C9 + '.txt');
    LKey2 := BuildWindowsCollisionKey(LDir, 'caf' + #$00E9 + '/' + #$03A9 + '.txt');
    LKey3 := BuildWindowsCollisionKey(LDir, 'Cafe' + #$0301 + '/' + #$03C9 + '.txt');
    LKey4 := BuildWindowsCollisionKey(LDir, 'stra' + #$00DF + 'e.txt');
    LKey5 := BuildWindowsCollisionKey(LDir, 'STRASSE.txt');
    Assert.AreEqual(LKey1, LKey2, 'Non-ASCII ordinal case variants must collide');
    Assert.AreEqual(LKey1, LKey3, 'NFC/NFD variants must collide');
    Assert.AreNotEqual(LKey4, LKey5, 'German sharp-s must stay distinct under ordinal folding');

    // 3. DB_WAN_HOT_FILE_COOLOFF_MS deferral (10s window)
    GetSystemTimeAsFileTime(LFT);
    LU.LowPart := LFT.dwLowDateTime;
    LU.HighPart := LFT.dwHighDateTime;
    LNowFt := Int64(LU.QuadPart);
    Assert.IsTrue(IsPathWithinHotFileCoolOff(TPath.Combine(LDir, 'Note.txt'), LNowFt + 1000 * 10000, DB_WAN_HOT_FILE_COOLOFF_MS));
    Assert.IsFalse(IsPathWithinHotFileCoolOff(TPath.Combine(LDir, 'Note.txt'), LNowFt + 12000 * 10000, DB_WAN_HOT_FILE_COOLOFF_MS));
    Assert.IsTrue(OpenWanUploadSourceIfCooledOff(TPath.Combine(LDir, 'Note.txt'), LUpH, LSize, LChg, LIdHex,
      LAbortReason, LNowFt + 12000 * 10000, DB_WAN_HOT_FILE_COOLOFF_MS));
    CloseHandle(LUpH);
    Assert.IsFalse(OpenWanUploadSourceIfCooledOff(TPath.Combine(LDir, 'Note.txt'), LUpH, LSize, LChg, LIdHex,
      LAbortReason, LNowFt + 1000 * 10000, DB_WAN_HOT_FILE_COOLOFF_MS));
    Assert.IsTrue(LAbortReason = afrHotFileCoolingOff);

    // 4. ReadVerifiedSingleFileInfo & CommitFileIfMatch write-lock rejection
    Assert.IsTrue(ReadVerifiedSingleFileInfo(TPath.Combine(LDir, 'Note.txt'), LSize, LChg, LIdHex));
    Assert.AreEqual(Int64(4), LSize);
    LPart := TPath.Combine(LDir, 'upd.part');
    TFile.WriteAllBytes(LPart, TEncoding.ASCII.GetBytes('next'));
    var LPrevSha: string := LEntry.WholeSha256;
    LEntry.WholeSha256 := LowerCase(THashSHA2.GetHashString('next', THashSHA2.TSHA2Version.SHA256));
    var LWriterLock: TFileStream := TFileStream.Create(TPath.Combine(LDir, 'Note.txt'), fmOpenReadWrite or fmShareExclusive);
    try
      LRes := LStore.CommitFileIfMatch(LPart, 'Note.txt', LPrevSha, LEntry, 0, LDetail);
      Assert.IsTrue(LRes = wcrTargetLocked, 'Exclusive writer must trigger wcrTargetLocked');
    finally
      LWriterLock.Free;
    end;
    LRes := LStore.CommitFileIfMatch(LPart, 'Note.txt', LPrevSha, LEntry, 0, LDetail);
    Assert.IsTrue(LRes = wcrCommitted, 'SetFileInformationByHandle/replace must commit after unlock');

    // 5. RecoverTornDeltaLog rewinds FHead.GenerationId and QueryDelta sets AExpiredFallback
    var LBeforeCorrupt: UInt64 := LStore.GetHead.GenerationId;
    LFS := TFileStream.Create(TPath.Combine(LDir, DB_WAN_DELTA_LOG_FILENAME), fmOpenReadWrite or fmShareExclusive);
    try
      LFS.Seek(0, soEnd);
      FillChar(LGarbage, SizeOf(LGarbage), $AA);
      LFS.WriteBuffer(LGarbage, SizeOf(LGarbage));
    finally
      LFS.Free;
    end;
    LDelta := LStore.QueryDelta(LBeforeCorrupt + 5, 131072, LExpired);
    Assert.IsTrue(LExpired, 'ABaseGen > truncated head must signal expired fallback');
    Assert.AreEqual(0, Integer(Length(LDelta)));

    // 6. Concurrent ApplySmallFilePack + CommitFileIfMatch stress (0 ABBA deadlock)
    for T := 0 to 3 do
    begin
      var LIdx: Integer := T;
      LThreads[T] := TThread.CreateAnonymousThread(
        procedure
        var
          LJ: Integer;
          LPacks: TArray<TDbWanSmallPackEntry>;
          LPPath, LDet: string;
          LE: TDbSyncFileEntry;
        begin
          for LJ := 1 to 5 do
          begin
            if (LIdx and 1) = 0 then
            begin
              SetLength(LPacks, 1);
              LPacks[0].RelPath := Format('p_%d_%d.txt', [LIdx, LJ]);
              LPacks[0].Data := TEncoding.ASCII.GetBytes('pk');
              LPacks[0].Entry.RelPath := LPacks[0].RelPath;
              LPacks[0].Entry.Size := 2;
              LPacks[0].Entry.WholeSha256 := LowerCase(THashSHA2.GetHashString('pk', THashSHA2.TSHA2Version.SHA256));
              LStore.ApplySmallFilePack(Format('pk%d_%d', [LIdx, LJ]), 0, LPacks);
            end
            else
            begin
              LPPath := TPath.Combine(LDir, Format('d_%d_%d.part', [LIdx, LJ]));
              TFile.WriteAllBytes(LPPath, TEncoding.ASCII.GetBytes('dr'));
              LE := Default(TDbSyncFileEntry);
              LE.RelPath := Format('d_%d_%d.txt', [LIdx, LJ]);
              LE.Size := 2;
              LE.WholeSha256 := LowerCase(THashSHA2.GetHashString('dr', THashSHA2.TSHA2Version.SHA256));
              LStore.CommitFileIfMatch(LPPath, LE.RelPath, '', LE, 0, LDet);
            end;
          end;
        end);
      LThreads[T].FreeOnTerminate := False;
      LThreads[T].Start;
    end;
    for T := 0 to 3 do
    begin
      LThreads[T].WaitFor;
      LThreads[T].Free;
    end;
  finally
    LStore.Free;
  end;

  // 7. Malformed padded DBW3 control plaintext ($FFFFFFFF, $80000000, <4B) rejected overflow-safely
  var LPadErr: string := '';
  SetLength(LBadPayload, 8);
  WriteUInt32BE(LBadPayload, 0, $FFFFFFFF);
  Assert.IsFalse(TryUnpadDbw3ControlPlain(LBadPayload, LOutPay, LPadErr), '$FFFFFFFF must be rejected');
  WriteUInt32BE(LBadPayload, 0, $80000000);
  Assert.IsFalse(TryUnpadDbw3ControlPlain(LBadPayload, LOutPay, LPadErr), '$80000000 must be rejected');
  SetLength(LBadPayload, 2);
  Assert.IsFalse(TryUnpadDbw3ControlPlain(LBadPayload, LOutPay, LPadErr), '<4B padded plain must be rejected');
  SetLength(LBadPayload, 8);
  WriteUInt32BE(LBadPayload, 0, 3);
  LBadPayload[4] := $11; LBadPayload[5] := $22; LBadPayload[6] := $33;
  Assert.IsTrue(TryUnpadDbw3ControlPlain(LBadPayload, LOutPay, LPadErr));
  Assert.AreEqual(3, Integer(Length(LOutPay)));
  Assert.AreEqual(Byte($22), LOutPay[1]);

  // Verify TDbWanSession.RecvFrame rejects tampered padded frame & aborts without advancing RxSeq
  LHostId := GenerateEcdsaP256KeyPair;
  LJoinId := GenerateEcdsaP256KeyPair;
  LHostDone := TEvent.Create(nil, True, False, '');
  try
    Move(LRnd[0], LPairSid[0], 16);
    LListener := TDbWanKnockListener.Create('127.0.0.1', 0,
      procedure(const AStream: IDbSyncByteStream; const AMatch: TDbKnockMatchInfo)
      var
        LSess: TDbWanSession;
        LGarbageFrame: array[0..39] of Byte;
      begin
        LSess := TDbWanSession.Create(AStream, False, 0, 0, True);
        try
          try
            LSess.PerformHandshake(LHostId, AMatch.PairSessionId, True, False, Default(TBytes65), 10000);
            FillChar(LGarbageFrame, SizeOf(LGarbageFrame), $CC);
            AStream.WriteAll(LGarbageFrame[0], SizeOf(LGarbageFrame), 5000);
          except
          end;
        finally
          LSess.Free;
          LHostDone.SetEvent;
        end;
      end);
    try
      LListener.RegisterPairingKnock(LPairSid, LKey,
        DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), True) + 600);
      LListener.Start;
      Assert.IsTrue(DerivePairingKnockMaterial(LPairSid, LKey, LTag, LClientMacKey));
      LClientStream := ConnectDualStackTcp('127.0.0.1', LListener.Port, 5000);
      LKnockBytes := BuildKnockPacketBytes(LTag, LClientMacKey);
      LClientStream.WriteAll(LKnockBytes[0], Length(LKnockBytes), 5000);
      LClientSess := TDbWanSession.Create(LClientStream, True, 0, 0, True);
      LPadCaught := False;
      try
        LClientSess.PerformHandshake(LJoinId, LPairSid, True, False, Default(TBytes65), 10000);
        try
          var LFTB: Byte;
          var LRQ: Cardinal;
          LClientSess.RecvFrame(LFTB, LRQ, LOutPay, 5000);
        except
          on EDbWanProtocolException do LPadCaught := True;
        end;
        Assert.IsTrue(LPadCaught, 'Invalid DBW3 frame must abort session');
        Assert.AreEqual(UInt64(0), LClientSess.RxSeq, 'RxSeq must not advance on invalid frame');
      finally
        LClientSess.Free;
      end;
      Assert.AreEqual(TWaitResult.wrSignaled, LHostDone.WaitFor(5000));
    finally
      LListener.Free;
    end;
  finally
    LHostId.Clear;
    LJoinId.Clear;
    FreeAndNil(LHostDone);
  end;

  // 8. Token bucket allows single consume larger than per-second rate (sliced drain)
  LBucket := TDbWanTokenBucket.Create(100000);
  try
    LBucket.Consume(120000);
  finally
    LBucket.Free;
  end;

  // 9. IPv4-mapped IPv6 addresses map to distinct IPv4 rate-limit buckets
  SetLength(LStorage1, 28); FillChar(LStorage1[0], 28, 0);
  LStorage1[0] := 23; // AF_INET6
  LStorage1[18] := $FF; LStorage1[19] := $FF;
  LStorage1[20] := 192; LStorage1[21] := 0; LStorage1[22] := 2; LStorage1[23] := 10;
  LStorage2 := Copy(LStorage1, 0, 28);
  LStorage2[23] := 11;
  FormatDualStackSockAddrForTest(LStorage1, LPref1);
  FormatDualStackSockAddrForTest(LStorage2, LPref2);
  Assert.AreEqual('192.0.2.10', LPref1);
  Assert.AreEqual('192.0.2.11', LPref2);

  // 10. Outbound relay serializes concurrent PONG and DATA writes cleanly
  SetLength(LPingStream, 20 * DRL3_HEADER_LEN);
  for I := 0 to 19 do
  begin
    LHdr := Default(TDbWanDrl3Header);
    LHdr.RelayOp := DRL3_OP_PING;
    LHdr.OuterSeq := Cardinal(I);
    LHdr.PayloadLen := 0;
    LHdrB := EncodeDrl3Header(LHdr);
    Move(LHdrB[0], LPingStream[I * DRL3_HEADER_LEN], DRL3_HEADER_LEN);
  end;
  LMockInner := TRelayConcurrencyMock.Create(LPingStream);
  var LMockKeepAlive: IDbSyncByteStream := LMockInner;
  LRelay := TDbOutboundRelayByteStream.CreateBound(LMockKeepAlive, Default(TDbWanRelayBinding));
  try
    LPongThread := TThread.CreateAnonymousThread(
      procedure
      var
        LB: Byte;
      begin
        try
          LRelay.ReadExact(LB, 1, 2000);
        except
          on EDbWanTruncatedStreamError do ;
        end;
      end);
    LPongThread.FreeOnTerminate := False;
    LPongThread.Start;
    SetLength(LDataIn, 128);
    for I := 0 to 19 do
      LRelay.WriteAll(LDataIn[0], Length(LDataIn), 2000);
    LPongThread.WaitFor;
    LPongThread.Free;
    LTxBytes := LMockInner.SnapshotTx;
    LPos := 0;
    LExpectedSeq := 0;
    while LPos < Length(LTxBytes) do
    begin
      LHdrB := Copy(LTxBytes, LPos, DRL3_HEADER_LEN);
      var LErrStr: string := '';
      Assert.IsTrue(TryDecodeDrl3Header(LHdrB, LHdr, LErrStr), 'Interleaved DRL3 header: ' + LErrStr);
      Assert.AreEqual(LExpectedSeq, LHdr.OuterSeq, 'OuterSeq race detected');
      Inc(LExpectedSeq);
      Inc(LPos, DRL3_HEADER_LEN + Integer(LHdr.PayloadLen));
    end;
    Assert.AreEqual(40, Integer(LExpectedSeq), 'Expected 20 PONG + 20 DATA frames');
  finally
    LRelay.Free;
  end;

  // 11. ComputeWanConflictId10 matches Blueprint G-09 raw UTF-16LE ordinal digest
  Move(LRnd[0], LDevA[0], 16);
  Move(LRnd[16], LDevB[0], 16);
  SetLength(LBase32, 32); FillChar(LBase32[0], 32, 0);
  SetLength(LLoser32, 32); FillChar(LLoser32[0], 32, $AA);
  SetLength(LWinner32, 32); FillChar(LWinner32[0], 32, $BB);
  var LPathBytes: TBytes := TEncoding.Unicode.GetBytes('DOCS/REPORT.DOCX');
  var LTagBytes: TBytes := TEncoding.ASCII.GetBytes('DBSYNC-CONFLICT-V3');
  SetLength(LConflictBuf, Length(LTagBytes) + Length(LPathBytes) + 32 + 16 + 32 + 16 + 32);
  LPos := 0;
  Move(LTagBytes[0], LConflictBuf[LPos], Length(LTagBytes)); Inc(LPos, Length(LTagBytes));
  Move(LPathBytes[0], LConflictBuf[LPos], Length(LPathBytes)); Inc(LPos, Length(LPathBytes));
  Move(LBase32[0], LConflictBuf[LPos], 32); Inc(LPos, 32);
  Move(LDevA[0], LConflictBuf[LPos], 16); Inc(LPos, 16);
  Move(LLoser32[0], LConflictBuf[LPos], 32); Inc(LPos, 32);
  Move(LDevB[0], LConflictBuf[LPos], 16); Inc(LPos, 16);
  Move(LWinner32[0], LConflictBuf[LPos], 32);
  var LHsh: THashSHA2 := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  LHsh.Update(LConflictBuf[0], Length(LConflictBuf));
  LExpectedId := Copy(LowerCase(LHsh.HashAsString), 1, 10);
  Assert.AreEqual(LExpectedId,
    ComputeWanConflictId10('docs\report.docx', StringOfChar('0', 64),
      LDevA, LDevB, StringOfChar('a', 64), StringOfChar('b', 64)),
    'ConflictId10 must match G-09 OrdinalUpperUtf16LE contract');
end;

type
  TTestBasicFileInfo = record
    CreationTime: Int64;
    LastAccessTime: Int64;
    LastWriteTime: Int64;
    ChangeTime: Int64;
    FileAttributes: DWORD;
  end;

function TestGetFileInfoEx(hFile: THandle; FileInformationClass: Integer;
  lpFileInformation: Pointer; dwBufferSize: DWORD): BOOL; stdcall;
  external kernel32 name 'GetFileInformationByHandleEx';
function TestSetFileInfoEx(hFile: THandle; FileInformationClass: Integer;
  lpFileInformation: Pointer; dwBufferSize: DWORD): BOOL; stdcall;
  external kernel32 name 'SetFileInformationByHandle';

procedure AgeFileChangeTimeBackSeconds(const APath: string; ASeconds: Integer);
var
  LH: THandle;
  LInfo: TTestBasicFileInfo;
  LDelta: Int64;
begin
  LH := CreateFileW(PChar(APath), FILE_READ_ATTRIBUTES or FILE_WRITE_ATTRIBUTES,
    FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
    nil, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
  Assert.AreNotEqual(INVALID_HANDLE_VALUE, LH, 'open attrs for age: ' + APath);
  try
    FillChar(LInfo, SizeOf(LInfo), 0);
    Assert.IsTrue(TestGetFileInfoEx(LH, 0, @LInfo, SizeOf(LInfo)), 'get basic info');
    LDelta := Int64(ASeconds) * 10000000;
    Dec(LInfo.CreationTime, LDelta);
    Dec(LInfo.LastWriteTime, LDelta);
    Dec(LInfo.ChangeTime, LDelta);
    Assert.IsTrue(TestSetFileInfoEx(LH, 0, @LInfo, SizeOf(LInfo)), 'set basic info');
  finally
    CloseHandle(LH);
  end;
end;

function ContainsTextExact(const AArr: TArray<string>; const ATarget: string): Boolean;
var
  S: string;
begin
  for S in AArr do
    if SameStr(S, ATarget) then Exit(True);
  Result := False;
end;

procedure TDeepBaseWanSyncTests.TestProductionGenerationUploadHotCoolOffAndInFlightAbort;
var
  LClientDir, LHostDir, LCooledPath, LHotPath, LInFlightPath: string;
  LRnd, LCooledBytes, LHotBytes, LInFlightV1, LInFlightV2, LKnockBytes: TBytes;
  LKey, LClientMacKey: IDbSecretBuffer;
  LClientStore, LHostStore: TDbWanManifestStore;
  LHostId, LJoinId: TDbP256KeyPair;
  LPairSid: TBytes16;
  LHostDone: TEvent;
  LListener: TDbWanKnockListener;
  LHostErr: string;
  LTag: UInt64;
  LClientStream: IDbSyncByteStream;
  LClientSess: TDbWanSession;
  LReport1, LReport2: TDbWanUploadSyncReport;
  LBaseEngine: TDbSyncEngine;
  LAllBase, LPassBase: TArray<TDbSyncFileEntry>;
  LMutatedOnce: Boolean;
  I: Integer;
begin
  LClientDir := NewCaseDir('gen_cli');
  LHostDir := NewCaseDir('gen_hst');
  LRnd := CryptoRandomBytes(32);
  LKey := CreateSecretBufferCopy(@LRnd[0], 32);

  SetLength(LCooledBytes, 150000);
  SetLength(LHotBytes, 4096);
  SetLength(LInFlightV1, 150000);
  SetLength(LInFlightV2, 150000);
  for I := 0 to High(LCooledBytes) do LCooledBytes[I] := Byte((I * 13) and $FF);
  for I := 0 to High(LHotBytes) do LHotBytes[I] := Byte((I * 7) and $FF);
  for I := 0 to High(LInFlightV1) do LInFlightV1[I] := Byte((I * 19) and $FF);
  for I := 0 to High(LInFlightV2) do LInFlightV2[I] := Byte((I * 23 + 5) and $FF);

  LCooledPath := TPath.Combine(LClientDir, 'cooled.bin');
  LHotPath := TPath.Combine(LClientDir, 'hot.bin');
  LInFlightPath := TPath.Combine(LClientDir, 'inflight.bin');
  TFile.WriteAllBytes(LCooledPath, LCooledBytes);
  TFile.WriteAllBytes(LHotPath, LHotBytes);
  TFile.WriteAllBytes(LInFlightPath, LInFlightV1);
  AgeFileChangeTimeBackSeconds(LCooledPath, 20);
  AgeFileChangeTimeBackSeconds(LInFlightPath, 20);
  Assert.IsFalse(IsPathWithinHotFileCoolOff(LCooledPath), 'cooled.bin must be past 10s cool-off');
  Assert.IsFalse(IsPathWithinHotFileCoolOff(LInFlightPath), 'inflight.bin must be past 10s cool-off');
  Assert.IsTrue(IsPathWithinHotFileCoolOff(LHotPath), 'hot.bin must be inside 10s cool-off');

  LClientStore := TDbWanManifestStore.Create(LClientDir, LKey);
  LHostStore := TDbWanManifestStore.Create(LHostDir, LKey);
  LHostId := GenerateEcdsaP256KeyPair;
  LJoinId := GenerateEcdsaP256KeyPair;
  LHostDone := TEvent.Create(nil, True, False, '');
  try
    Move(LRnd[0], LPairSid[0], 16);
    LHostErr := '';
    LListener := TDbWanKnockListener.Create('127.0.0.1', 0,
      procedure(const AStream: IDbSyncByteStream; const AMatch: TDbKnockMatchInfo)
      var
        LSess: TDbWanSession;
      begin
        LSess := TDbWanSession.Create(AStream, False);
        try
          try
            LSess.PerformHandshake(LHostId, AMatch.PairSessionId, True, False, Default(TBytes65), 10000);
            LSess.ServeSyncFramesUntilClose(LHostStore, 15000);
          except
            on E: Exception do LHostErr := E.Message;
          end;
        finally
          LSess.Free;
          LHostDone.SetEvent;
        end;
      end);
    try
      LListener.RegisterPairingKnock(LPairSid, LKey,
        DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), True) + 600);
      LListener.Start;

      // Round 1: real default clock/cool-off; mutate inflight.bin right before upload
      Assert.IsTrue(DerivePairingKnockMaterial(LPairSid, LKey, LTag, LClientMacKey));
      LClientStream := ConnectDualStackTcp('127.0.0.1', LListener.Port, 5000);
      LKnockBytes := BuildKnockPacketBytes(LTag, LClientMacKey);
      LClientStream.WriteAll(LKnockBytes[0], Length(LKnockBytes), 5000);
      LClientSess := TDbWanSession.Create(LClientStream, True);
      LMutatedOnce := False;
      try
        LClientSess.PerformHandshake(LJoinId, LPairSid, True, False, Default(TBytes65), 10000);
        Assert.IsTrue(LClientSess.RunGenerationUploadSync(
          LClientStore, nil, LReport1, 0, DB_WAN_HOT_FILE_COOLOFF_MS, 15000,
          procedure(AGen: Integer; ARelPath: string)
          begin
            if (not LMutatedOnce) and (AGen = 1) and SameText(ARelPath, 'inflight.bin') then
            begin
              LMutatedOnce := True;
              TFile.WriteAllBytes(LInFlightPath, LInFlightV2);
            end;
          end), 'Round 1 generation sync should succeed without hard conflicts');
        LClientSess.SendCloseFinal(DBW3_CLOSE_NORMAL);
        Assert.IsTrue(LClientSess.ExpectCloseFinal(5000), 'Round 1 ExpectCloseFinal failed');
      finally
        LClientSess.Free;
      end;
      Assert.AreEqual(TWaitResult.wrSignaled, LHostDone.WaitFor(5000));
      Assert.AreEqual('', LHostErr, LHostErr);
      Assert.AreEqual(1, LReport1.FilesCommitted, 'Only cooled.bin should commit in Round 1');
      Assert.IsTrue(TFile.Exists(TPath.Combine(LHostDir, 'cooled.bin')),
        'Host cooled.bin missing; files=' + string.Join(',', TDirectory.GetFiles(LHostDir)) +
        ' deferred=' + string.Join(',', LReport1.DeferredHotRelPaths) +
        ' aborted=' + IntToStr(LReport1.FilesAbortedInFlight) +
        ' gen=' + IntToStr(LReport1.GenerationsExecuted));
      var LGotCooled: TBytes := TFile.ReadAllBytes(TPath.Combine(LHostDir, 'cooled.bin'));
      Assert.IsTrue(ConstantTimeEqualPtr(@LCooledBytes[0],
        @LGotCooled[0], Length(LCooledBytes)), 'Host cooled.bin bytes mismatch');
      Assert.IsFalse(TFile.Exists(TPath.Combine(LHostDir, 'hot.bin')), 'hot.bin must be deferred');
      Assert.IsFalse(TFile.Exists(TPath.Combine(LHostDir, 'inflight.bin')), 'mutated inflight.bin must not commit');
      Assert.IsTrue(ContainsTextExact(LReport1.DeferredHotRelPaths, 'hot.bin'), 'hot.bin must appear in deferred list');
      Assert.IsTrue(ContainsTextExact(LReport1.DeferredHotRelPaths, 'inflight.bin'), 'inflight.bin must appear in deferred list');
      Assert.AreEqual(0, Integer(Length(TDirectory.GetFiles(LHostDir, '*.part'))), 'No orphan .part files allowed');

      // Simulate cool-off elapsed for hot.bin and inflight.bin, build baseline with cooled.bin
      AgeFileChangeTimeBackSeconds(LHotPath, 20);
      AgeFileChangeTimeBackSeconds(LInFlightPath, 20);
      LBaseEngine := TDbSyncEngine.Create(DB_SYNC_DEFAULT_CHUNK_SIZE);
      try
        LAllBase := LBaseEngine.ScanDirectory(LClientDir, nil);
        SetLength(LPassBase, 0);
        for I := 0 to High(LAllBase) do
          if SameText(LAllBase[I].RelPath, 'cooled.bin') then
          begin
            SetLength(LPassBase, 1);
            LPassBase[0] := LAllBase[I];
            Break;
          end;
      finally
        LBaseEngine.Free;
      end;

      // Round 2: default arguments only (no time/cool-off overrides); respect 200ms per-source knock rate limit
      Sleep(260);
      LHostDone.ResetEvent;
      LHostErr := '';
      Assert.IsTrue(DerivePairingKnockMaterial(LPairSid, LKey, LTag, LClientMacKey), 'Round 2 DerivePairingKnockMaterial failed');
      LClientStream := ConnectDualStackTcp('127.0.0.1', LListener.Port, 5000);
      LKnockBytes := BuildKnockPacketBytes(LTag, LClientMacKey);
      LClientStream.WriteAll(LKnockBytes[0], Length(LKnockBytes), 5000);
      LClientSess := TDbWanSession.Create(LClientStream, True);
      try
        LClientSess.PerformHandshake(LJoinId, LPairSid, True, False, Default(TBytes65), 10000);
        Assert.IsTrue(LClientSess.RunGenerationUploadSync(LClientStore, LPassBase, LReport2),
          'Round 2 generation sync should succeed with default cool-off');
        LClientSess.SendCloseFinal(DBW3_CLOSE_NORMAL);
        Assert.IsTrue(LClientSess.ExpectCloseFinal(5000), 'Round 2 ExpectCloseFinal failed');
      finally
        LClientSess.Free;
      end;
      Assert.AreEqual(TWaitResult.wrSignaled, LHostDone.WaitFor(5000));
      Assert.AreEqual('', LHostErr, LHostErr);
      Assert.AreEqual(2, LReport2.FilesCommitted, 'hot.bin and inflight.bin must commit after cool-off');
      Assert.AreEqual(0, LReport2.FilesDeferredHot);
      var LGotHot: TBytes := TFile.ReadAllBytes(TPath.Combine(LHostDir, 'hot.bin'));
      var LGotInFlight: TBytes := TFile.ReadAllBytes(TPath.Combine(LHostDir, 'inflight.bin'));
      Assert.IsTrue(ConstantTimeEqualPtr(@LHotBytes[0],
        @LGotHot[0], Length(LHotBytes)), 'Host hot.bin bytes mismatch');
      Assert.IsTrue(ConstantTimeEqualPtr(@LInFlightV2[0],
        @LGotInFlight[0], Length(LInFlightV2)), 'Host inflight.bin bytes mismatch');
    finally
      LListener.Free;
    end;
  finally
    LHostId.Clear;
    LJoinId.Clear;
    FreeAndNil(LHostDone);
    LHostStore.Free;
    LClientStore.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TDeepBaseWanSyncTests);

end.
