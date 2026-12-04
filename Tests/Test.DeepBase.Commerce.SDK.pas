unit Test.DeepBase.Commerce.SDK;

{ Runtime tests for the thin client SDK pieces added by the matrix checkout
  work order: Ed25519 verification against RFC 8032 vectors, the fail-closed
  entitlement gate, and the cashier pending-order recovery protocol. }

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  System.DateUtils,
  System.Generics.Collections,
  System.Net.URLClient,
  System.NetEncoding,
  DUnitX.TestFramework,
  DeepBase.Commerce.Types,
  DeepBase.Commerce.Backend.Http,
  DeepBase.Commerce.SafeClient,
  DeepBase.Commerce.Cashier,
  DeepBase.Commerce.EntitlementGate,
  DeepBase.Commerce.Idempotency,
  DeepBase.Commerce.JsonUtil,
  DeepBase.Crypto.Ed25519,
  DeepBase.Security.DPAPI;

type
  TRecordedSdkRequest = record
    Method: string;
    Url: string;
    Body: string;
    Headers: TNetHeaders;
  end;

  /// <summary>Scripted transport: canned responses plus request recording.</summary>
  TSdkFakeTransport = class(TInterfacedObject, ICommerceBackendHttpTransport)
  private
    FRequests: TList<TRecordedSdkRequest>;
    FResponses: TQueue<TCommerceBackendHttpResponse>;
  public
    constructor Create;
    destructor Destroy; override;
    function Send(const AMethod, AUrl, ABody: string;
      const AHeaders: TNetHeaders): TCommerceBackendHttpResponse;
    procedure QueueResponse(AStatusCode: Integer; const ABody: string);
    function RequestCount: Integer;
    function RequestAt(AIndex: Integer): TRecordedSdkRequest;
  end;

function SdkHeaderValue(const AHeaders: TNetHeaders; const AName: string): string;
function SdkMakeTempDir: string;

type
  [TestFixture]
  TSdkEd25519Tests = class
  public
    [Test]
    procedure Test_RFC8032_Test1_EmptyMessage_Verifies;
    [Test]
    procedure Test_RFC8032_Test2_SingleByteMessage_Verifies;
    [Test]
    procedure Test_CommercePayload_Vector_Verifies;
    [Test]
    procedure Test_TamperedSignature_Fails;
    [Test]
    procedure Test_WrongMessage_Fails;
    [Test]
    procedure Test_TamperedPublicKey_Fails;
    [Test]
    procedure Test_VerifyEncoded_AcceptsBase64Form;
    [Test]
    procedure Test_Verify_RejectsWrongLengthInputs;
  end;

  [TestFixture]
  TSdkEntitlementGateTests = class
  public
    [Test]
    procedure Test_Gate_Lifetime_Wins_AndIsUsable;
    [Test]
    procedure Test_Gate_Timed_Future_IsPro;
    [Test]
    procedure Test_Gate_Unstated_IsProWithDashDisplay;
    [Test]
    procedure Test_Gate_ExpiredTimed_IsFree;
    [Test]
    procedure Test_Gate_UserMismatch_Degrades;
    [Test]
    procedure Test_Gate_NoTrustedKey_Degrades;
    [Test]
    procedure Test_Gate_CorruptCache_DegradesFree;
    [Test]
    procedure Test_Gate_ClockRollback_Degrades;
    [Test]
    procedure Test_Gate_CacheRoundTrip_KeepsLifetime;
    [Test]
    procedure Test_Gate_VerifyEnvelope_IdentityAndExpiry;
  end;

  [TestFixture]
  TSdkCashierTests = class
  public
    [Test]
    procedure Test_StartPurchase_SendsOrderAndIntentIdempotencyKeys;
    [Test]
    procedure Test_StartPurchase_ReusesPendingWithEmptyOrderId_ViaRequestKey;
    [Test]
    procedure Test_LoadPending_DropsForeignIdentityRecords;
    [Test]
    procedure Test_LoadPending_DropsTerminalRecords;
    [Test]
    procedure Test_Resume_SkipsTerminalRecords;
    [Test]
    procedure Test_PaidOrder_Delivers_AfterRefreshWhenProbeTrue;
    [Test]
    procedure Test_PaidOrder_StaysPending_WhenProbeFalse;
    [Test]
    procedure Test_OpenCoffeeDonatePage_RejectsInvalidAppIds;
  end;

  [TestFixture]
  TIdempotencyMonotonicTTLTests = class
  public
    [Test]
    procedure Test_Expire_PurgesAfterMonotonicTTL_WithoutWallClockAdvance;
    [Test]
    procedure Test_Expire_RetainsEntryBeforeMonotonicTTL;
    [Test]
    procedure Test_Expire_DoesNotPurgeIncompleteEntryAfterTTL;
  end;

implementation

const
  Vec1Pub = 'd75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a';
  Vec1Sig = 'e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b';
  Vec1SigTampered = 'e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100c';
  Vec2Pub = '3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c';
  Vec2Sig = '92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00';
  CommercePub = '79b5562e8fe654f94078b112e8a98ba7901f853ae695bed7e0e3910bad049664';
  CommerceSig = 'cc37be7333af774a4df816e0522ff3238daed648759041f55fe872deae17583921b0f138201b493706285d2865c77bddc512538b383bca65fbe95e1105201e0d';
  CommerceMsgHex = '7b226170705f6964223a2264656570696e707574222c22757365725f6964223a227573725f303031222c226465766963655f6964223a226465765f303031222c656e7469746c656d656e7473223a5b7b22636f6465223a2264656570696e7075745f70726f222c22737461747573223a22616374697665222c2269735f6c69666574696d65223a747275657d5d7d';

function HexToBytes(const AHex: string): TBytes;
var
  I, V: Integer;
begin
  SetLength(Result, Length(AHex) div 2);
  for I := 0 to Length(Result) - 1 do
  begin
    V := StrToIntDef('$' + Copy(AHex, I * 2 + 1, 2), -1);
    if V < 0 then
      raise EArgumentException.Create('bad hex');
    Result[I] := Byte(V);
  end;
end;

function SdkHeaderValue(const AHeaders: TNetHeaders;
  const AName: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to Length(AHeaders) - 1 do
    if SameText(AHeaders[I].Name, AName) then
      Exit(AHeaders[I].Value);
end;

function SdkMakeTempDir: string;
begin
  Result := TPath.Combine(TPath.GetTempPath,
    'dbsdktest_' + TGUID.NewGuid.ToString.Replace('{', '').
    Replace('}', '').Replace('-', ''));
  ForceDirectories(Result);
end;

function SdkSeedStoreRecord(const AOrderId, AProductId, ARequestKey,
  AState, AAppId, AUserId, ADeviceId: string): string;
begin
  Result := '{"order_id":"' + AOrderId + '","product_id":"' + AProductId +
    '","request_key":"' + ARequestKey + '","app_id":"' + AAppId +
    '","user_id":"' + AUserId + '","device_id":"' + ADeviceId +
    '","state":"' + AState + '","created_at":"' +
    DateToISO8601(CommerceNowUtc, True) + '","last_polled_at":"","poll_attempts":0}';
end;

function SdkSeedStore(const ARecordJson: string): string;
begin
  Result := '{"schema_version":1,"orders":[' + ARecordJson + ']}';
end;

{ TSdkFakeTransport }

constructor TSdkFakeTransport.Create;
begin
  inherited Create;
  FRequests := TList<TRecordedSdkRequest>.Create;
  FResponses := TQueue<TCommerceBackendHttpResponse>.Create;
end;

destructor TSdkFakeTransport.Destroy;
begin
  FRequests.Free;
  FResponses.Free;
  inherited;
end;

function TSdkFakeTransport.Send(const AMethod, AUrl, ABody: string;
  const AHeaders: TNetHeaders): TCommerceBackendHttpResponse;
var
  Req: TRecordedSdkRequest;
begin
  Req.Method := AMethod;
  Req.Url := AUrl;
  Req.Body := ABody;
  Req.Headers := Copy(AHeaders);
  FRequests.Add(Req);
  if FResponses.Count = 0 then
    Exit(TCommerceBackendHttpResponse.Create(500, '{"success":false}'));
  Result := FResponses.Dequeue;
end;

procedure TSdkFakeTransport.QueueResponse(AStatusCode: Integer;
  const ABody: string);
begin
  FResponses.Enqueue(TCommerceBackendHttpResponse.Create(AStatusCode, ABody));
end;

function TSdkFakeTransport.RequestCount: Integer;
begin
  Result := FRequests.Count;
end;

function TSdkFakeTransport.RequestAt(AIndex: Integer): TRecordedSdkRequest;
begin
  Result := FRequests[AIndex];
end;

{ TSdkEd25519Tests }

procedure TSdkEd25519Tests.Test_RFC8032_Test1_EmptyMessage_Verifies;
begin
  Assert.IsTrue(TEd25519Verifier.Verify(nil, HexToBytes(Vec1Sig),
    HexToBytes(Vec1Pub)), 'RFC 8032 TEST 1 must verify');
  Assert.IsTrue(TEd25519Verifier.VerifyEncoded(nil, Vec1Sig, Vec1Pub),
    'hex-encoded form must verify');
end;

procedure TSdkEd25519Tests.Test_RFC8032_Test2_SingleByteMessage_Verifies;
begin
  Assert.IsTrue(TEd25519Verifier.Verify(HexToBytes('72'),
    HexToBytes(Vec2Sig), HexToBytes(Vec2Pub)),
    'RFC 8032 TEST 2 must verify');
end;

procedure TSdkEd25519Tests.Test_CommercePayload_Vector_Verifies;
begin
  Assert.IsTrue(TEd25519Verifier.VerifyEncoded(HexToBytes(CommerceMsgHex),
    CommerceSig, CommercePub),
    'commerce-shaped signed payload must verify');
end;

procedure TSdkEd25519Tests.Test_TamperedSignature_Fails;
begin
  Assert.IsFalse(TEd25519Verifier.Verify(nil, HexToBytes(Vec1SigTampered),
    HexToBytes(Vec1Pub)), 'one flipped signature bit must fail');
end;

procedure TSdkEd25519Tests.Test_WrongMessage_Fails;
begin
  Assert.IsFalse(TEd25519Verifier.Verify(HexToBytes('72'),
    HexToBytes(Vec1Sig), HexToBytes(Vec1Pub)),
    'a signature over a different message must fail');
end;

procedure TSdkEd25519Tests.Test_TamperedPublicKey_Fails;
var
  BadPub: string;
begin
  BadPub := Vec1Pub;
  BadPub[Length(BadPub)] := '2';
  Assert.IsFalse(TEd25519Verifier.VerifyEncoded(nil, Vec1Sig, BadPub),
    'a corrupted public key must fail');
end;

procedure TSdkEd25519Tests.Test_VerifyEncoded_AcceptsBase64Form;
var
  SigB64, PubB64: string;
begin
  SigB64 := TNetEncoding.Base64.EncodeBytesToString(HexToBytes(Vec1Sig));
  PubB64 := TNetEncoding.Base64.EncodeBytesToString(HexToBytes(Vec1Pub));
  Assert.IsTrue(TEd25519Verifier.VerifyEncoded(nil, SigB64, PubB64),
    'base64 form must verify like hex');
end;

procedure TSdkEd25519Tests.Test_Verify_RejectsWrongLengthInputs;
begin
  Assert.IsFalse(TEd25519Verifier.Verify(nil, HexToBytes(Copy(Vec1Sig, 1, 62)),
    HexToBytes(Vec1Pub)), 'short signature must fail');
  Assert.IsFalse(TEd25519Verifier.Verify(nil, HexToBytes(Vec1Sig),
    HexToBytes(Copy(Vec1Pub, 1, 62))), 'short public key must fail');
end;

{ TSdkEntitlementGateTests }

function GateMakeConfig(const ADir: string): TCommerceEntitlementGateConfig;
begin
  Result := TCommerceEntitlementGateConfig.Create('deepinput', 'usr_001',
    'dev_001', TPath.Combine(ADir, 'snapshot_cache.json'),
    TPath.Combine(ADir, 'clock_state.json'));
  Result.ProEntitlementCodes := TArray<string>.Create('deepinput_pro');
  Result.Verifier :=
    function(const APayload, ASignature, AKeyId, AAppId, ADeviceId: string): Boolean
    begin
      Result := ASignature = 'sig_ok';
    end;
end;

function GateSnap(const APayload: string;
  const AExpiresISO: string = '2099-01-01T00:00:00Z'): TDeepKitLicenseSnapshot;
begin
  Result := Default(TDeepKitLicenseSnapshot);
  Result.SnapshotId := 'snap_1';
  Result.IssuedAtISO := '2026-01-01T00:00:00Z';
  Result.ExpiresAtISO := AExpiresISO;
  Result.Payload := APayload;
  Result.Signature := 'sig_ok';
  Result.KeyId := 'k1';
  Result.SchemaVersion := 1;
  Result.RevocationVersion := 0;
end;

function GatePayload(const AUser, ADeviceId, AEntitlements: string): string;
begin
  Result := '{"app_id":"deepinput","user_id":"' + AUser + '","device_id":"' +
    ADeviceId + '","expires_at":"2099-01-01T00:00:00Z","entitlements":[' +
    AEntitlements + ']}';
end;

procedure TSdkEntitlementGateTests.Test_Gate_Lifetime_Wins_AndIsUsable;
var
  Dir: string;
  Gate: TCommerceEntitlementGate;
  Verdict: TCommerceGateResult;
begin
  Dir := SdkMakeTempDir;
  Gate := TCommerceEntitlementGate.Create(GateMakeConfig(Dir));
  try
    Verdict := Gate.Evaluate(GateSnap(GatePayload('usr_001', 'dev_001',
      '{"code":"deepinput_pro","status":"active","valid_until":"2099-06-01T00:00:00Z"},' +
      '{"code":"deepinput_pro","status":"active","is_lifetime":true}')));
    Assert.AreEqual(Ord(cgsProLifetime), Ord(Verdict.Status), 'lifetime must win');
    Assert.IsTrue(Verdict.IsPro);
    Assert.IsTrue(Verdict.IsLifetime);
    Assert.AreEqual('lifetime', Verdict.DisplayExpiry);
    Assert.AreEqual('deepinput_pro', Verdict.EntitlementCode);
    Assert.IsTrue(Gate.IsUsable);
  finally
    Gate.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TSdkEntitlementGateTests.Test_Gate_Timed_Future_IsPro;
var
  Dir: string;
  Gate: TCommerceEntitlementGate;
  Verdict: TCommerceGateResult;
begin
  Dir := SdkMakeTempDir;
  Gate := TCommerceEntitlementGate.Create(GateMakeConfig(Dir));
  try
    Verdict := Gate.Evaluate(GateSnap(GatePayload('usr_001', 'dev_001',
      '{"code":"deepinput_pro","status":"active","valid_until":"2099-06-01T00:00:00Z"}')));
    Assert.AreEqual(Ord(cgsProTimed), Ord(Verdict.Status));
    Assert.IsTrue(Verdict.IsPro);
    Assert.IsFalse(Verdict.IsLifetime);
    Assert.IsTrue(Verdict.ValidUntilISO <> '');
  finally
    Gate.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TSdkEntitlementGateTests.Test_Gate_Unstated_IsProWithDashDisplay;
var
  Dir: string;
  Gate: TCommerceEntitlementGate;
  Verdict: TCommerceGateResult;
begin
  Dir := SdkMakeTempDir;
  Gate := TCommerceEntitlementGate.Create(GateMakeConfig(Dir));
  try
    Verdict := Gate.Evaluate(GateSnap(GatePayload('usr_001', 'dev_001',
      '{"code":"deepinput_pro","status":"active"}')));
    Assert.AreEqual(Ord(cgsProUnstated), Ord(Verdict.Status),
      'entitlement without a stated end is usable Pro but not lifetime');
    Assert.IsTrue(Verdict.IsPro);
    Assert.IsFalse(Verdict.IsLifetime);
    Assert.AreEqual('--', Verdict.DisplayExpiry);
  finally
    Gate.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TSdkEntitlementGateTests.Test_Gate_ExpiredTimed_IsFree;
var
  Dir: string;
  Gate: TCommerceEntitlementGate;
  Verdict: TCommerceGateResult;
begin
  Dir := SdkMakeTempDir;
  Gate := TCommerceEntitlementGate.Create(GateMakeConfig(Dir));
  try
    Verdict := Gate.Evaluate(GateSnap(GatePayload('usr_001', 'dev_001',
      '{"code":"deepinput_pro","status":"active","valid_until":"2000-01-01T00:00:00Z"}')));
    Assert.AreEqual(Ord(cgsFree), Ord(Verdict.Status));
    Assert.IsFalse(Verdict.IsPro);
  finally
    Gate.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TSdkEntitlementGateTests.Test_Gate_UserMismatch_Degrades;
var
  Dir: string;
  Gate: TCommerceEntitlementGate;
  Verdict: TCommerceGateResult;
begin
  Dir := SdkMakeTempDir;
  Gate := TCommerceEntitlementGate.Create(GateMakeConfig(Dir));
  try
    Verdict := Gate.Evaluate(GateSnap(GatePayload('usr_other', 'dev_001',
      '{"code":"deepinput_pro","status":"active","is_lifetime":true}')));
    Assert.AreEqual(Ord(cgsDegradedFree), Ord(Verdict.Status));
    Assert.AreEqual('user_id_mismatch', Verdict.Reason);
    Assert.IsFalse(Verdict.IsPro);
  finally
    Gate.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TSdkEntitlementGateTests.Test_Gate_NoTrustedKey_Degrades;
var
  Dir: string;
  Config: TCommerceEntitlementGateConfig;
  Gate: TCommerceEntitlementGate;
  Verdict: TCommerceGateResult;
begin
  Dir := SdkMakeTempDir;
  Config := GateMakeConfig(Dir);
  Config.Verifier := nil;
  Gate := TCommerceEntitlementGate.Create(Config);
  try
    Verdict := Gate.Evaluate(GateSnap(GatePayload('usr_001', 'dev_001',
      '{"code":"deepinput_pro","status":"active","is_lifetime":true}')));
    Assert.AreEqual(Ord(cgsDegradedFree), Ord(Verdict.Status));
    Assert.AreEqual('no_trusted_key', Verdict.Reason);
  finally
    Gate.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TSdkEntitlementGateTests.Test_Gate_CorruptCache_DegradesFree;
var
  Dir: string;
  Gate: TCommerceEntitlementGate;
  Verdict: TCommerceGateResult;
begin
  Dir := SdkMakeTempDir;
  Gate := TCommerceEntitlementGate.Create(GateMakeConfig(Dir));
  try
    TFile.WriteAllText(TPath.Combine(Dir, 'snapshot_cache.json'), 'garbage{{{');
    Verdict := Gate.EvaluateCached;
    Assert.AreEqual(Ord(cgsDegradedFree), Ord(Verdict.Status),
      'a corrupt cache must degrade to Free, never raise');
  finally
    Gate.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TSdkEntitlementGateTests.Test_Gate_ClockRollback_Degrades;
var
  Dir: string;
  Gate: TCommerceEntitlementGate;
  Verdict: TCommerceGateResult;
begin
  Dir := SdkMakeTempDir;
  Gate := TCommerceEntitlementGate.Create(GateMakeConfig(Dir));
  try
    // Watermark far in the future: the current clock looks rewound beyond tolerance.
    TFile.WriteAllText(TPath.Combine(Dir, 'clock_state.json'),
      TDPAPIHelper.ProtectString('{"schema_version":1,"last_trusted_utc":"' +
        DateToISO8601(IncDay(CommerceNowUtc, 3), True) + '"}'));
    Verdict := Gate.Evaluate(GateSnap(GatePayload('usr_001', 'dev_001',
      '{"code":"deepinput_pro","status":"active","is_lifetime":true}')));
    Assert.AreEqual(Ord(cgsDegradedFree), Ord(Verdict.Status));
    Assert.AreEqual('clock_rewound', Verdict.Reason);
  finally
    Gate.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TSdkEntitlementGateTests.Test_Gate_CacheRoundTrip_KeepsLifetime;
var
  Dir: string;
  Gate: TCommerceEntitlementGate;
  Verdict: TCommerceGateResult;
begin
  Dir := SdkMakeTempDir;
  Gate := TCommerceEntitlementGate.Create(GateMakeConfig(Dir));
  try
    Assert.IsTrue(Gate.CacheVerified(GateSnap(GatePayload('usr_001', 'dev_001',
      '{"code":"deepinput_pro","status":"active","is_lifetime":true}'))),
      'a verified lifetime snapshot must be cacheable');
    Verdict := Gate.EvaluateCached;
    Assert.AreEqual(Ord(cgsProLifetime), Ord(Verdict.Status));
  finally
    Gate.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TSdkEntitlementGateTests.Test_Gate_VerifyEnvelope_IdentityAndExpiry;
var
  Dir: string;
  Gate: TCommerceEntitlementGate;
  Reason: string;
  Envelope: TDeepKitEntitlementEnvelope;
begin
  Dir := SdkMakeTempDir;
  Gate := TCommerceEntitlementGate.Create(GateMakeConfig(Dir));
  try
    Envelope := Default(TDeepKitEntitlementEnvelope);
    Envelope.AppId := 'deeplaunch';
    Envelope.Payload := '{"app_id":"deeplaunch","user_id":"usr_001","device_id":"dev_001","expires_at":"2099-01-01T00:00:00Z"}';
    Envelope.Signature := 'sig_ok';
    Envelope.KeyId := 'k1';
    Assert.IsFalse(Gate.VerifyEnvelope(Envelope, Reason),
      'a foreign-app envelope must be refused');
    Assert.AreEqual('app_id_mismatch', Reason);

    Envelope.AppId := 'deepinput';
    Envelope.Payload := '{"app_id":"deepinput","user_id":"usr_001","device_id":"dev_001","expires_at":"2099-01-01T00:00:00Z"}';
    Assert.IsTrue(Gate.VerifyEnvelope(Envelope, Reason), Reason);
    Assert.AreEqual('', Reason);

    Envelope.Payload := '{"app_id":"deepinput","user_id":"usr_001","device_id":"dev_001","expires_at":"2000-01-01T00:00:00Z"}';
    Assert.IsFalse(Gate.VerifyEnvelope(Envelope, Reason),
      'an expired envelope must be refused');
    Assert.AreEqual('snapshot_stale', Reason);
  finally
    Gate.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

{ TSdkCashierTests }

procedure TSdkCashierTests.Test_StartPurchase_SendsOrderAndIntentIdempotencyKeys;
var
  Dir: string;
  Transport: TSdkFakeTransport;
  Client: TDeepKitSafeClient;
  Cashier: TCommerceCashier;
  Config: TCommerceCashierConfig;
  ResultData: TCommerceCashierResult;
begin
  Dir := SdkMakeTempDir;
  Transport := TSdkFakeTransport.Create;
  Transport.QueueResponse(200,
    '{"order_id":"ord_001","app_id":"deepinput","product_id":"prod_1","amount_minor":3900,"currency":"CNY","status":"created"}');
  Transport.QueueResponse(200,
    '{"success":true,"payment_id":"pay_1","qr_code_data":"weixin://wxpay/xyz","pay_url":""}');
  Client := TDeepKitSafeClient.Create(
    TDeepKitSafeClientConfig.CreateDeepKit('https://api.example.test', 'atk'),
    Transport);
  try
    Config := TCommerceCashierConfig.Create('deepinput', 'usr_001', 'dev_001');
    Config.PendingStorePath := TPath.Combine(Dir, 'pending.json');
    Cashier := TCommerceCashier.Create(Client, Config);
    try
      Assert.IsTrue(Cashier.StartPurchase('prod_1', ResultData),
        ResultData.ErrorMessage);
      Assert.AreEqual('ord_001', ResultData.OrderId);
      Assert.AreEqual('weixin://wxpay/xyz', ResultData.QRCodeData);
      Assert.IsTrue(Pos('ord_', SdkHeaderValue(
        Transport.RequestAt(0).Headers, 'Idempotency-Key')) = 1,
        'order create must carry the deterministic request key');
      Assert.AreEqual('pay_ord_001', SdkHeaderValue(
        Transport.RequestAt(1).Headers, 'Idempotency-Key'),
        'payment intent must reuse the order-scoped key');
      Assert.IsTrue(FileExists(Config.PendingStorePath),
        'the checkout attempt must be persisted');
      Assert.AreEqual(1, Cashier.PendingCount);
    finally
      Cashier.Free;
    end;
  finally
    Client.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TSdkCashierTests.Test_StartPurchase_ReusesPendingWithEmptyOrderId_ViaRequestKey;
var
  Dir, StorePath: string;
  Transport: TSdkFakeTransport;
  Client: TDeepKitSafeClient;
  Cashier: TCommerceCashier;
  Config: TCommerceCashierConfig;
  ResultData: TCommerceCashierResult;
begin
  Dir := SdkMakeTempDir;
  StorePath := TPath.Combine(Dir, 'pending.json');
  TFile.WriteAllText(StorePath, SdkSeedStore(SdkSeedStoreRecord('', 'prod_1',
    'ord_seedkey', 'pending_payment', 'deepinput', 'usr_001', 'dev_001')));
  Transport := TSdkFakeTransport.Create;
  Transport.QueueResponse(200,
    '{"order_id":"ord_recovered","app_id":"deepinput","product_id":"prod_1","amount_minor":3900,"currency":"CNY","status":"created"}');
  Transport.QueueResponse(200,
    '{"success":true,"payment_id":"pay_2","qr_code_data":"weixin://wxpay/abc","pay_url":""}');
  Client := TDeepKitSafeClient.Create(
    TDeepKitSafeClientConfig.CreateDeepKit('https://api.example.test', 'atk'),
    Transport);
  try
    Config := TCommerceCashierConfig.Create('deepinput', 'usr_001', 'dev_001');
    Config.PendingStorePath := StorePath;
    Cashier := TCommerceCashier.Create(Client, Config);
    try
      Assert.IsTrue(Cashier.StartPurchase('prod_1', ResultData),
        ResultData.ErrorMessage);
      Assert.IsTrue(ResultData.Reused);
      Assert.AreEqual('ord_recovered', ResultData.OrderId);
      Assert.AreEqual('ord_seedkey', SdkHeaderValue(
        Transport.RequestAt(0).Headers, 'Idempotency-Key'),
        'the interrupted attempt must be recovered through its stored key');
      Assert.AreEqual(1, Cashier.PendingCount);
    finally
      Cashier.Free;
    end;
  finally
    Client.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TSdkCashierTests.Test_LoadPending_DropsForeignIdentityRecords;
var
  Dir, StorePath: string;
  Transport: TSdkFakeTransport;
  Client: TDeepKitSafeClient;
  Cashier: TCommerceCashier;
  Config: TCommerceCashierConfig;
begin
  Dir := SdkMakeTempDir;
  StorePath := TPath.Combine(Dir, 'pending.json');
  TFile.WriteAllText(StorePath, SdkSeedStore(SdkSeedStoreRecord('ord_x',
    'prod_1', 'ord_k', 'pending_payment', 'deeplaunch', 'usr_001', 'dev_001')));
  Transport := TSdkFakeTransport.Create;
  Client := TDeepKitSafeClient.Create(
    TDeepKitSafeClientConfig.CreateDeepKit('https://api.example.test', 'atk'),
    Transport);
  try
    Config := TCommerceCashierConfig.Create('deepinput', 'usr_001', 'dev_001');
    Config.PendingStorePath := StorePath;
    Cashier := TCommerceCashier.Create(Client, Config);
    try
      Assert.AreEqual(0, Cashier.PendingCount,
        'another product''s pending orders must not be adopted');
      Assert.AreEqual(0, Transport.RequestCount);
    finally
      Cashier.Free;
    end;
  finally
    Client.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TSdkCashierTests.Test_LoadPending_DropsTerminalRecords;
var
  Dir, StorePath: string;
  Transport: TSdkFakeTransport;
  Client: TDeepKitSafeClient;
  Cashier: TCommerceCashier;
  Config: TCommerceCashierConfig;
begin
  Dir := SdkMakeTempDir;
  StorePath := TPath.Combine(Dir, 'pending.json');
  TFile.WriteAllText(StorePath, SdkSeedStore(SdkSeedStoreRecord('ord_f',
    'prod_1', 'ord_k', 'failed', 'deepinput', 'usr_001', 'dev_001')));
  Transport := TSdkFakeTransport.Create;
  Client := TDeepKitSafeClient.Create(
    TDeepKitSafeClientConfig.CreateDeepKit('https://api.example.test', 'atk'),
    Transport);
  try
    Config := TCommerceCashierConfig.Create('deepinput', 'usr_001', 'dev_001');
    Config.PendingStorePath := StorePath;
    Cashier := TCommerceCashier.Create(Client, Config);
    try
      Assert.AreEqual(0, Cashier.PendingCount,
        'terminal failed/refunded records must not be re-polled on start');
    finally
      Cashier.Free;
    end;
  finally
    Client.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TSdkCashierTests.Test_Resume_SkipsTerminalRecords;
var
  Dir, StorePath: string;
  Transport: TSdkFakeTransport;
  Client: TDeepKitSafeClient;
  Cashier: TCommerceCashier;
  Config: TCommerceCashierConfig;
  Results: TArray<TCommerceCashierResult>;
begin
  Dir := SdkMakeTempDir;
  StorePath := TPath.Combine(Dir, 'pending.json');
  TFile.WriteAllText(StorePath, SdkSeedStore(SdkSeedStoreRecord('ord_r',
    'prod_1', 'ord_k', 'refunded', 'deepinput', 'usr_001', 'dev_001')));
  Transport := TSdkFakeTransport.Create;
  Client := TDeepKitSafeClient.Create(
    TDeepKitSafeClientConfig.CreateDeepKit('https://api.example.test', 'atk'),
    Transport);
  try
    Config := TCommerceCashierConfig.Create('deepinput', 'usr_001', 'dev_001');
    Config.PendingStorePath := StorePath;
    Cashier := TCommerceCashier.Create(Client, Config);
    try
      Assert.AreEqual(0, Cashier.ResumePendingOrders(Results));
      Assert.AreEqual(0, Transport.RequestCount,
        'terminal records must not trigger network calls on resume');
    finally
      Cashier.Free;
    end;
  finally
    Client.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TSdkCashierTests.Test_PaidOrder_Delivers_AfterRefreshWhenProbeTrue;
var
  Dir, StorePath: string;
  Transport: TSdkFakeTransport;
  Client: TDeepKitSafeClient;
  Cashier: TCommerceCashier;
  Config: TCommerceCashierConfig;
  ResultData: TCommerceCashierResult;
  RefreshCount: Integer;
begin
  Dir := SdkMakeTempDir;
  StorePath := TPath.Combine(Dir, 'pending.json');
  TFile.WriteAllText(StorePath, SdkSeedStore(SdkSeedStoreRecord('ord_2',
    'prod_1', 'ord_k', 'pending_payment', 'deepinput', 'usr_001', 'dev_001')));
  Transport := TSdkFakeTransport.Create;
  Transport.QueueResponse(200,
    '{"order_id":"ord_2","app_id":"deepinput","product_id":"prod_1","amount_minor":3900,"currency":"CNY","status":"paid"}');
  Client := TDeepKitSafeClient.Create(
    TDeepKitSafeClientConfig.CreateDeepKit('https://api.example.test', 'atk'),
    Transport);
  try
    Config := TCommerceCashierConfig.Create('deepinput', 'usr_001', 'dev_001');
    Config.PendingStorePath := StorePath;
    Cashier := TCommerceCashier.Create(Client, Config);
    try
      RefreshCount := 0;
      Cashier.SnapshotRefresher :=
        procedure
        begin
          Inc(RefreshCount);
        end;
      Cashier.EntitlementProbe :=
        function(const AProductId: string): Boolean
        begin
          Result := True;
        end;
      Assert.IsTrue(Cashier.PollOnce('ord_2', ResultData));
      Assert.AreEqual(Ord(ccsDelivered), Ord(ResultData.State));
      Assert.AreEqual(1, RefreshCount,
        'the signed snapshot must be refreshed before the probe');
      Assert.AreEqual(0, Cashier.PendingCount,
        'a delivered order must leave the pending store');
    finally
      Cashier.Free;
    end;
  finally
    Client.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TSdkCashierTests.Test_PaidOrder_StaysPending_WhenProbeFalse;
var
  Dir, StorePath: string;
  Transport: TSdkFakeTransport;
  Client: TDeepKitSafeClient;
  Cashier: TCommerceCashier;
  Config: TCommerceCashierConfig;
  ResultData: TCommerceCashierResult;
begin
  Dir := SdkMakeTempDir;
  StorePath := TPath.Combine(Dir, 'pending.json');
  TFile.WriteAllText(StorePath, SdkSeedStore(SdkSeedStoreRecord('ord_3',
    'prod_1', 'ord_k', 'pending_payment', 'deepinput', 'usr_001', 'dev_001')));
  Transport := TSdkFakeTransport.Create;
  Transport.QueueResponse(200,
    '{"order_id":"ord_3","app_id":"deepinput","product_id":"prod_1","amount_minor":3900,"currency":"CNY","status":"paid"}');
  Client := TDeepKitSafeClient.Create(
    TDeepKitSafeClientConfig.CreateDeepKit('https://api.example.test', 'atk'),
    Transport);
  try
    Config := TCommerceCashierConfig.Create('deepinput', 'usr_001', 'dev_001');
    Config.PendingStorePath := StorePath;
    Cashier := TCommerceCashier.Create(Client, Config);
    try
      Assert.IsTrue(Cashier.PollOnce('ord_3', ResultData));
      Assert.AreEqual(Ord(ccsPaidPendingDelivery), Ord(ResultData.State),
        'without a confirming probe, paid stays pending delivery');
      Assert.AreEqual(1, Cashier.PendingCount);
    finally
      Cashier.Free;
    end;
  finally
    Client.Free;
    TDirectory.Delete(Dir, True);
  end;
end;

procedure TSdkCashierTests.Test_OpenCoffeeDonatePage_RejectsInvalidAppIds;
begin
  // Valid ids would open a browser; only rejection paths are exercised here
  // and none of them may reach the shell.
  Assert.IsFalse(OpenCoffeeDonatePage(''),
    'an empty app id must be rejected');
  Assert.IsFalse(OpenCoffeeDonatePage('deep/input'),
    'a path-bearing app id must be rejected');
  Assert.IsFalse(OpenCoffeeDonatePage('DEEPINPUT'),
    'uppercase app ids must be rejected');
  Assert.IsFalse(OpenCoffeeDonatePage('deepinput?x=1'),
    'a query-bearing app id must be rejected');
end;

{ TIdempotencyMonotonicTTLTests }

procedure TIdempotencyMonotonicTTLTests.Test_Expire_PurgesAfterMonotonicTTL_WithoutWallClockAdvance;
var
  Tracker: TIdempotencyNonceTracker;
  Key: string;
  NowMs: Int64;
begin
  NowMs := 1000;
  Tracker := TIdempotencyNonceTracker.Create(5); // 5 minutes = 300000 ms
  try
    Tracker.SetElapsedMsFunc(function: Int64 begin Result := NowMs; end);
    Key := Tracker.NewKey('create_order');
    Tracker.RecordSuccess(Key, '{"ok":true}');
    Assert.IsTrue(Tracker.IsAlreadyCompleted(Key));

    // Advance only the monotonic clock past 5 minutes while wall clock stands still.
    // Counterfactual: wall-clock PurgeExpired fails to evict this entry.
    NowMs := 1000 + (5 * 60 * 1000) + 1;
    Tracker.Expire;
    Assert.IsFalse(Tracker.IsAlreadyCompleted(Key),
      'Completed entry past monotonic TTL must be purged regardless of wall clock');
    Assert.AreEqual(0, Tracker.Count);
  finally
    Tracker.Free;
  end;
end;

procedure TIdempotencyMonotonicTTLTests.Test_Expire_RetainsEntryBeforeMonotonicTTL;
var
  Tracker: TIdempotencyNonceTracker;
  Key: string;
  NowMs: Int64;
begin
  NowMs := 5000;
  Tracker := TIdempotencyNonceTracker.Create(5);
  try
    Tracker.SetElapsedMsFunc(function: Int64 begin Result := NowMs; end);
    Key := Tracker.NewKey('consume_quota');
    Tracker.RecordSuccess(Key, '{"quota":1}');

    // Exactly at TTL boundary (> ExpiryMs is strict) must stay alive.
    NowMs := 5000 + (5 * 60 * 1000);
    Tracker.Expire;
    Assert.IsTrue(Tracker.IsAlreadyCompleted(Key),
      'Entry at or within monotonic TTL must not be prematurely purged');
    Assert.AreEqual('{"quota":1}', Tracker.GetCachedResponse(Key));
  finally
    Tracker.Free;
  end;
end;

procedure TIdempotencyMonotonicTTLTests.Test_Expire_DoesNotPurgeIncompleteEntryAfterTTL;
var
  Tracker: TIdempotencyNonceTracker;
  Key: string;
  NowMs: Int64;
begin
  NowMs := 0;
  Tracker := TIdempotencyNonceTracker.Create(1);
  try
    Tracker.SetElapsedMsFunc(function: Int64 begin Result := NowMs; end);
    Key := Tracker.NewKey('pending_op');

    NowMs := 120000;
    Tracker.Expire;
    Assert.AreEqual(1, Tracker.Count,
      'Incomplete entry must remain tracked until completed');
    Assert.IsFalse(Tracker.IsAlreadyCompleted(Key));
  finally
    Tracker.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TSdkEd25519Tests);
  TDUnitX.RegisterTestFixture(TSdkEntitlementGateTests);
  TDUnitX.RegisterTestFixture(TSdkCashierTests);
  TDUnitX.RegisterTestFixture(TIdempotencyMonotonicTTLTests);

end.
