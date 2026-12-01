unit DeepBase.Commerce.EntitlementGate;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  System.DateUtils,
  DeepBase.Commerce.Types,
  DeepBase.Commerce.SafeClient,
  DeepBase.Commerce.JsonUtil,
  DeepBase.Crypto.RSA,
  DeepBase.Crypto.Ed25519,
  DeepBase.Security.DPAPI;

type
  TCommerceEntitlementTerm = (cetUnstated, cetTimed, cetLifetime);
  TCommerceGateTier = (cgtFree, cgtPro);

  TCommerceGateStatus = (
    cgsFree,
    cgsProTimed,
    cgsProUnstated,
    cgsProLifetime,
    cgsDegradedFree
  );

  TCommerceGateResult = record
    Status: TCommerceGateStatus;
    Tier: TCommerceGateTier;
    IsLifetime: Boolean;
    ValidUntilISO: string;
    EntitlementCode: string;
    ClockTrusted: Boolean;
    Reason: string;
    function IsPro: Boolean;
    function DisplayExpiry: string;
  end;

  TCommerceEntitlementGateConfig = record
    AppId: string;
    UserId: string;
    DeviceId: string;
    ProEntitlementCodes: TArray<string>;
    PublicKeys: TArray<TDeepKitLicenseSnapshotPublicKey>;
    Ed25519Keys: TArray<TEd25519PublicKey>;
    Verifier: TDeepKitLicenseSnapshotVerifier;
    SnapshotCachePath: string;
    ClockStatePath: string;
    ClockToleranceMinutes: Integer;
    class function Create(const AAppId, AUserId, ADeviceId: string;
      const ASnapshotCachePath, AClockStatePath: string): TCommerceEntitlementGateConfig; static;
  end;

  TCommerceEnvelopeVerification = record
    AppId: string;
    Verified: Boolean;
    Reason: string;
  end;

  TCommerceEntitlementGate = class
  private
    FConfig: TCommerceEntitlementGateConfig;
    FLast: TCommerceGateResult;
    function VerifySignature(const APayload, ASignature, AKeyId: string): Boolean;
    function ResolveClock(out ANowUtc: TDateTime; out AReason: string): Boolean;
    function ReadClockWatermark(out AWatermarkUtc: TDateTime): Boolean;
    function AdvanceClockWatermark(ANowUtc: TDateTime): Boolean;
    function ParseEntitlements(const ASignedPayload: string;
      ANowUtc: TDateTime; out AResult: TCommerceGateResult): Boolean;
    function Degrade(const AReason: string): TCommerceGateResult;
    function VerifyEnvelopeIdentity(const AEnvelope: TDeepKitEntitlementEnvelope;
      out AReason: string): Boolean;
  public
    constructor Create(const AConfig: TCommerceEntitlementGateConfig);
    function Evaluate(const ASnapshot: TDeepKitLicenseSnapshot): TCommerceGateResult;
    function EvaluateCached: TCommerceGateResult;
    function CacheVerified(const ASnapshot: TDeepKitLicenseSnapshot): Boolean;
    function VerifyEnvelope(const AEnvelope: TDeepKitEntitlementEnvelope;
      out AReason: string): Boolean;
    function IsUsable(const AEntitlementCode: string = ''): Boolean;
    property Last: TCommerceGateResult read FLast;
  end;

function MakeRsaSnapshotVerifier(
  const AKeys: TArray<TDeepKitLicenseSnapshotPublicKey>): TDeepKitLicenseSnapshotVerifier;
function MakeEd25519SnapshotVerifier(
  const AKeys: TArray<TEd25519PublicKey>): TDeepKitLicenseSnapshotVerifier;
function CommerceGateStatusToStr(AStatus: TCommerceGateStatus): string;

implementation

const
  SFieldEntitlements = 'entitlements';
  SFieldCode = 'code';
  SFieldStatus = 'status';
  SFieldValidUntil = 'valid_until';
  SFieldExpiresAt = 'expires_at';
  SFieldIsLifetime = 'is_lifetime';
  SFieldLifetime = 'lifetime';
  SFieldAppId = 'app_id';
  SFieldUserId = 'user_id';
  SFieldDeviceId = 'device_id';
  SFieldSnapshotId = 'snapshot_id';
  SFieldIssuedAt = 'issued_at';
  SFieldRevocationVersion = 'revocation_version';
  SClockKey = 'last_trusted_utc';
  SClockSchema = 'schema_version';

  SReasonNoKey = 'no_trusted_key';
  SReasonUnknownKey = 'untrusted_key_id';
  SReasonNoSignature = 'missing_signature';
  SReasonSignature = 'signature_mismatch';
  SReasonNoPayload = 'missing_payload';
  SReasonPayloadJson = 'corrupt_payload_json';
  SReasonAppId = 'app_id_mismatch';
  SReasonUser = 'user_id_mismatch';
  SReasonDevice = 'device_id_mismatch';
  SReasonStale = 'snapshot_stale';
  SReasonClockRewound = 'clock_rewound';
  SReasonClockCorrupt = 'clock_state_corrupt';
  SReasonClockWrite = 'clock_state_write_failed';
  SReasonOuterMismatch = 'snapshot_wrapper_mismatch';

function CommerceGateStatusToStr(AStatus: TCommerceGateStatus): string;
begin
  case AStatus of
    cgsFree: Result := 'free';
    cgsProTimed: Result := 'pro_timed';
    cgsProUnstated: Result := 'pro_unstated';
    cgsProLifetime: Result := 'pro_lifetime';
    cgsDegradedFree: Result := 'degraded_free';
  else
    Result := 'unknown';
  end;
end;

function MakeRsaSnapshotVerifier(
  const AKeys: TArray<TDeepKitLicenseSnapshotPublicKey>): TDeepKitLicenseSnapshotVerifier;
var
  Keys: TArray<TDeepKitLicenseSnapshotPublicKey>;
begin
  Keys := Copy(AKeys);
  Result :=
    function(const APayload, ASignature, AKeyId, AAppId, ADeviceId: string): Boolean
    var
      I: Integer;
      Verifier: TRSAVerifier;
    begin
      Result := False;
      for I := 0 to Length(Keys) - 1 do
      begin
        if not SameText(Keys[I].KeyId, AKeyId) then
          Continue;
        Verifier := TRSAVerifier.Create;
        try
          if not Verifier.LoadPublicKeyPEM(Keys[I].PublicKeyPEM) then
            Continue;
          if Verifier.VerifySignature(APayload, ASignature) then
            Exit(True);
        finally
          Verifier.Free;
        end;
      end;
    end;
end;

function MakeEd25519SnapshotVerifier(
  const AKeys: TArray<TEd25519PublicKey>): TDeepKitLicenseSnapshotVerifier;
var
  Keys: TArray<TEd25519PublicKey>;
begin
  Keys := Copy(AKeys);
  Result :=
    function(const APayload, ASignature, AKeyId, AAppId, ADeviceId: string): Boolean
    var
      I: Integer;
    begin
      Result := False;
      for I := 0 to Length(Keys) - 1 do
      begin
        if not SameText(Keys[I].KeyId, AKeyId) then
          Continue;
        Exit(TEd25519Verifier.VerifyEncoded(TEncoding.UTF8.GetBytes(APayload),
          ASignature, Keys[I].PublicKeyBase64));
      end;
    end;
end;

function TCommerceGateResult.IsPro: Boolean;
begin
  Result := Status in [cgsProTimed, cgsProUnstated, cgsProLifetime];
end;

function TCommerceGateResult.DisplayExpiry: string;
begin
  if IsLifetime then
    Exit('lifetime');
  if ValidUntilISO <> '' then
    Exit(ValidUntilISO);
  Result := '--';
end;

class function TCommerceEntitlementGateConfig.Create(const AAppId, AUserId,
  ADeviceId, ASnapshotCachePath, AClockStatePath: string): TCommerceEntitlementGateConfig;
begin
  Result.AppId := AAppId;
  Result.UserId := AUserId;
  Result.DeviceId := ADeviceId;
  Result.ProEntitlementCodes := [];
  Result.PublicKeys := [];
  Result.Ed25519Keys := [];
  Result.Verifier := nil;
  Result.SnapshotCachePath := ASnapshotCachePath;
  Result.ClockStatePath := AClockStatePath;
  Result.ClockToleranceMinutes := 120;
end;

constructor TCommerceEntitlementGate.Create(
  const AConfig: TCommerceEntitlementGateConfig);
begin
  inherited Create;
  FConfig := AConfig;
  FLast.Status := cgsDegradedFree;
  FLast.Tier := cgtFree;
  FLast.Reason := 'not_evaluated';
end;

function TCommerceEntitlementGate.Degrade(
  const AReason: string): TCommerceGateResult;
begin
  Result := Default(TCommerceGateResult);
  Result.Status := cgsDegradedFree;
  Result.Tier := cgtFree;
  Result.ClockTrusted := False;
  Result.Reason := AReason;
  FLast := Result;
end;

function TCommerceEntitlementGate.VerifySignature(const APayload, ASignature,
  AKeyId: string): Boolean;
begin
  if Assigned(FConfig.Verifier) then
    Exit(FConfig.Verifier(APayload, ASignature, AKeyId, FConfig.AppId,
      FConfig.DeviceId));
  if Length(FConfig.Ed25519Keys) = 0 then
    Exit(MakeRsaSnapshotVerifier(FConfig.PublicKeys)(APayload, ASignature,
      AKeyId, FConfig.AppId, FConfig.DeviceId));
  Result := MakeEd25519SnapshotVerifier(FConfig.Ed25519Keys)(APayload,
    ASignature, AKeyId, FConfig.AppId, FConfig.DeviceId);
  if Result then
    Exit(True);
  Result := MakeRsaSnapshotVerifier(FConfig.PublicKeys)(APayload, ASignature,
    AKeyId, FConfig.AppId, FConfig.DeviceId);
end;

function TCommerceEntitlementGate.ReadClockWatermark(
  out AWatermarkUtc: TDateTime): Boolean;
var
  Raw, Plain, Value: string;
  Data: TJSONValue;
  Root: TJSONObject;
begin
  Result := False;
  AWatermarkUtc := 0;
  if (FConfig.ClockStatePath = '') or (not FileExists(FConfig.ClockStatePath)) then
    Exit;
  try
    Raw := TFile.ReadAllText(FConfig.ClockStatePath);
    Plain := TDPAPIHelper.UnprotectString(Raw);
    Data := TJSONObject.ParseJSONValue(Plain);
    if not (Data is TJSONObject) then
    begin
      Data.Free;
      Exit;
    end;
    Root := TJSONObject(Data);
    try
      if JsonValueAsInt(Root, SClockSchema, 0) <> 1 then
        Exit;
      Value := JsonValueAsString(Root, SClockKey, '');
    finally
      Root.Free;
    end;
    if Value = '' then
      Exit;
    Result := TryISO8601ToDate(Value, AWatermarkUtc, True);
  except
    Result := False;
  end;
end;

function TCommerceEntitlementGate.AdvanceClockWatermark(ANowUtc: TDateTime): Boolean;
var
  Existing: TDateTime;
  Root: TJSONObject;
begin
  Result := False;
  if FConfig.ClockStatePath = '' then
    Exit;
  if FileExists(FConfig.ClockStatePath) then
  begin
    if not ReadClockWatermark(Existing) then
      Exit;
    if Existing >= ANowUtc then
      Exit(True);
  end;
  Root := TJSONObject.Create;
  try
    Root.AddPair(SClockSchema, TJSONNumber.Create(1));
    Root.AddPair(SClockKey, DateToISO8601(ANowUtc, True));
    Result := AtomicWriteText(FConfig.ClockStatePath,
      TDPAPIHelper.ProtectString(Root.ToJSON));
  finally
    Root.Free;
  end;
end;

function TCommerceEntitlementGate.ResolveClock(out ANowUtc: TDateTime;
  out AReason: string): Boolean;
var
  Watermark: TDateTime;
begin
  AReason := '';
  ANowUtc := CommerceNowUtc;
  if FConfig.ClockStatePath = '' then
  begin
    AReason := SReasonClockCorrupt;
    Exit(False);
  end;
  if not FileExists(FConfig.ClockStatePath) then
  begin
    if not AdvanceClockWatermark(ANowUtc) then
    begin
      AReason := SReasonClockWrite;
      Exit(False);
    end;
    Exit(True);
  end;
  if not ReadClockWatermark(Watermark) then
  begin
    AReason := SReasonClockCorrupt;
    Exit(False);
  end;
  if ANowUtc < IncMinute(Watermark, -FConfig.ClockToleranceMinutes) then
  begin
    AReason := SReasonClockRewound;
    Exit(False);
  end;
  if (ANowUtc > Watermark) and not AdvanceClockWatermark(ANowUtc) then
  begin
    AReason := SReasonClockWrite;
    Exit(False);
  end;
  Result := True;
end;

function StrictBool(const AJson: TJSONObject; const AName: string;
  out AValue: Boolean): Boolean;
var
  Item: TJSONValue;
begin
  Item := AJson.FindValue(AName);
  Result := Item is TJSONBool;
  if Result then
    AValue := TJSONBool(Item).AsBoolean
  else
    AValue := False;
end;

function TCommerceEntitlementGate.ParseEntitlements(const ASignedPayload: string;
  ANowUtc: TDateTime; out AResult: TCommerceGateResult): Boolean;
var
  Data: TJSONValue;
  Root: TJSONObject;
  Ents: TJSONArray;
  Item: TJSONValue;
  Ent: TJSONObject;
  Status, Code, ValidUntil: string;
  LifetimeA, LifetimeB, IsLifetime: Boolean;
  UntilUtc, BestUntil: TDateTime;
  GrantsPro, FoundTimed, FoundUnstated, FoundLifetime: Boolean;
  BestCode, BestUnstatedCode, BestLifetimeCode: string;
  I: Integer;
begin
  Result := False;
  AResult := Default(TCommerceGateResult);
  Data := TJSONObject.ParseJSONValue(ASignedPayload);
  if not (Data is TJSONObject) then
  begin
    Data.Free;
    AResult := Degrade(SReasonPayloadJson);
    Exit;
  end;
  Root := TJSONObject(Data);
  try
    Ents := Root.GetValue<TJSONArray>(SFieldEntitlements);
    if Ents = nil then
    begin
      AResult.Status := cgsFree;
      AResult.Tier := cgtFree;
      AResult.ClockTrusted := True;
      FLast := AResult;
      Exit(True);
    end;

    FoundTimed := False;
    FoundUnstated := False;
    FoundLifetime := False;
    BestUntil := 0;
    BestCode := '';
    BestUnstatedCode := '';
    BestLifetimeCode := '';
    for Item in Ents do
    begin
      if not (Item is TJSONObject) then
        Continue;
      Ent := TJSONObject(Item);
      Status := LowerCase(JsonValueAsString(Ent, SFieldStatus, ''));
      if Status <> 'active' then
        Continue;
      Code := JsonValueAsString(Ent, SFieldCode, '');
      if Code = '' then
        Continue;
      GrantsPro := False;
      for I := 0 to Length(FConfig.ProEntitlementCodes) - 1 do
        if SameText(FConfig.ProEntitlementCodes[I], Code) then
        begin
          GrantsPro := True;
          Break;
        end;
      if not GrantsPro then
        Continue;

      if not StrictBool(Ent, SFieldIsLifetime, LifetimeA) then
        LifetimeA := False;
      if not StrictBool(Ent, SFieldLifetime, LifetimeB) then
        LifetimeB := False;
      if LifetimeA and LifetimeB and (LifetimeA <> LifetimeB) then
        Continue;
      IsLifetime := LifetimeA or LifetimeB;
      if IsLifetime then
      begin
        FoundLifetime := True;
        BestLifetimeCode := Code;
        Continue;
      end;
      ValidUntil := JsonValueAsString(Ent, SFieldValidUntil, '');
      if ValidUntil = '' then
        ValidUntil := JsonValueAsString(Ent, SFieldExpiresAt, '');
      if ValidUntil <> '' then
      begin
        if not TryISO8601ToDate(ValidUntil, UntilUtc, True) then
          Continue;
        if UntilUtc <= ANowUtc then
          Continue;
        if (not FoundTimed) or (UntilUtc > BestUntil) then
        begin
          FoundTimed := True;
          BestUntil := UntilUtc;
          BestCode := Code;
        end;
      end
      else if not IsLifetime then
      begin
        FoundUnstated := True;
        BestUnstatedCode := Code;
      end;
    end;

    AResult.ClockTrusted := True;
    if FoundLifetime then
    begin
      AResult.Status := cgsProLifetime;
      AResult.Tier := cgtPro;
      AResult.IsLifetime := True;
      AResult.EntitlementCode := BestLifetimeCode;
    end
    else if FoundTimed then
    begin
      AResult.Status := cgsProTimed;
      AResult.Tier := cgtPro;
      AResult.ValidUntilISO := DateToISO8601(BestUntil, True);
      AResult.EntitlementCode := BestCode;
    end
    else if FoundUnstated then
    begin
      AResult.Status := cgsProUnstated;
      AResult.Tier := cgtPro;
      AResult.EntitlementCode := BestUnstatedCode;
    end
    else
    begin
      AResult.Status := cgsFree;
      AResult.Tier := cgtFree;
    end;
    FLast := AResult;
    Result := True;
  finally
    Root.Free;
  end;
end;

function SameInstant(const ALeft, ARight: string): Boolean;
var
  Left, Right: TDateTime;
begin
  Result := TryISO8601ToDate(ALeft, Left, True) and
    TryISO8601ToDate(ARight, Right, True) and (Left = Right);
end;

function TCommerceEntitlementGate.VerifyEnvelopeIdentity(
  const AEnvelope: TDeepKitEntitlementEnvelope; out AReason: string): Boolean;
var
  Data: TJSONValue;
  Root: TJSONObject;
  NowUtc, Expiry: TDateTime;
  ClockReason: string;
begin
  AReason := '';
  Result := False;
  if (AEnvelope.AppId = '') or (AEnvelope.Payload = '') or
    (AEnvelope.Signature = '') or (AEnvelope.KeyId = '') then
  begin
    AReason := SReasonNoPayload;
    Exit;
  end;
  if not SameText(AEnvelope.AppId, FConfig.AppId) then
  begin
    AReason := SReasonAppId;
    Exit;
  end;
  if not VerifySignature(AEnvelope.Payload, AEnvelope.Signature, AEnvelope.KeyId) then
  begin
    AReason := SReasonSignature;
    Exit;
  end;
  Data := TJSONObject.ParseJSONValue(AEnvelope.Payload);
  if not (Data is TJSONObject) then
  begin
    Data.Free;
    AReason := SReasonPayloadJson;
    Exit;
  end;
  Root := TJSONObject(Data);
  try
    if JsonValueAsString(Root, SFieldAppId, '') <> FConfig.AppId then
    begin
      AReason := SReasonAppId;
      Exit;
    end;
    if JsonValueAsString(Root, SFieldUserId, '') <> FConfig.UserId then
    begin
      AReason := SReasonUser;
      Exit;
    end;
    if JsonValueAsString(Root, SFieldDeviceId, '') <> FConfig.DeviceId then
    begin
      AReason := SReasonDevice;
      Exit;
    end;
  finally
    Root.Free;
  end;
  if not ResolveClock(NowUtc, ClockReason) then
  begin
    AReason := ClockReason;
    Exit;
  end;
  Data := TJSONObject.ParseJSONValue(AEnvelope.Payload);
  if not (Data is TJSONObject) then
  begin
    Data.Free;
    AReason := SReasonPayloadJson;
    Exit;
  end;
  Root := TJSONObject(Data);
  try
    if not TryISO8601ToDate(JsonValueAsString(Root, SFieldExpiresAt, ''),
      Expiry, True) or (Expiry <= NowUtc) then
    begin
      AReason := SReasonStale;
      Exit;
    end;
  finally
    Root.Free;
  end;
  Result := True;
end;

function TCommerceEntitlementGate.Evaluate(
  const ASnapshot: TDeepKitLicenseSnapshot): TCommerceGateResult;
var
  NowUtc, SnapshotExpiry, OuterExpiry, IssuedAt: TDateTime;
  Data: TJSONValue;
  Root: TJSONObject;
  PayloadAppId, PayloadUserId, PayloadDeviceId, SignedExpiry: string;
  ClockReason, WrapperReason: string;
  Verdict: TCommerceGateResult;
begin
  try
    if ASnapshot.Payload = '' then
      Exit(Degrade(SReasonNoPayload));
    if ASnapshot.Signature = '' then
      Exit(Degrade(SReasonNoSignature));
    if ASnapshot.KeyId = '' then
      Exit(Degrade(SReasonUnknownKey));
    if (ASnapshot.SnapshotId = '') or (ASnapshot.IssuedAtISO = '') or
      (ASnapshot.ExpiresAtISO = '') then
      Exit(Degrade('snapshot_metadata_missing'));
    if (FConfig.AppId = '') or (FConfig.UserId = '') or (FConfig.DeviceId = '') then
      Exit(Degrade('gate_identity_missing'));
    if (Length(FConfig.PublicKeys) = 0) and
      (Length(FConfig.Ed25519Keys) = 0) and (not Assigned(FConfig.Verifier)) then
      Exit(Degrade(SReasonNoKey));
    if not VerifySignature(ASnapshot.Payload, ASnapshot.Signature, ASnapshot.KeyId) then
      Exit(Degrade(SReasonSignature));

    Data := TJSONObject.ParseJSONValue(ASnapshot.Payload);
    if not (Data is TJSONObject) then
    begin
      Data.Free;
      Exit(Degrade(SReasonPayloadJson));
    end;
    Root := TJSONObject(Data);
    try
      PayloadAppId := JsonValueAsString(Root, SFieldAppId, '');
      PayloadUserId := JsonValueAsString(Root, SFieldUserId, '');
      PayloadDeviceId := JsonValueAsString(Root, SFieldDeviceId, '');
      SignedExpiry := JsonValueAsString(Root, SFieldExpiresAt, '');
      if (PayloadAppId <> '') and (PayloadAppId <> FConfig.AppId) then
        WrapperReason := SReasonAppId
      else if (PayloadUserId <> '') and (PayloadUserId <> FConfig.UserId) then
        WrapperReason := SReasonUser
      else if (PayloadDeviceId <> '') and (PayloadDeviceId <> FConfig.DeviceId) then
        WrapperReason := SReasonDevice
      else if (JsonValueAsString(Root, SFieldSnapshotId, '') <> '') and
        (JsonValueAsString(Root, SFieldSnapshotId, '') <> ASnapshot.SnapshotId) then
        WrapperReason := SReasonOuterMismatch
      else if (JsonValueAsString(Root, SFieldIssuedAt, '') <> '') and
        not SameInstant(JsonValueAsString(Root, SFieldIssuedAt, ''), ASnapshot.IssuedAtISO) then
        WrapperReason := SReasonOuterMismatch
      else if (JsonValueAsString(Root, 'key_id', '') <> '') and
        (JsonValueAsString(Root, 'key_id', '') <> ASnapshot.KeyId) then
        WrapperReason := SReasonOuterMismatch
      else if (JsonValueAsInt(Root, SFieldRevocationVersion, ASnapshot.RevocationVersion) <>
        ASnapshot.RevocationVersion) then
        WrapperReason := SReasonOuterMismatch
      else
        WrapperReason := '';
    finally
      Root.Free;
    end;
    if WrapperReason <> '' then
      Exit(Degrade(WrapperReason));
    if (PayloadAppId = '') or (PayloadUserId = '') or (PayloadDeviceId = '') then
      Exit(Degrade('gate_identity_missing'));
    if (SignedExpiry = '') or not TryISO8601ToDate(SignedExpiry, SnapshotExpiry, True) or
      not TryISO8601ToDate(ASnapshot.ExpiresAtISO, OuterExpiry, True) or
      not SameInstant(SignedExpiry, ASnapshot.ExpiresAtISO) then
      Exit(Degrade(SReasonOuterMismatch));
    if not TryISO8601ToDate(ASnapshot.IssuedAtISO, IssuedAt, True) then
      Exit(Degrade('snapshot_issued_at_invalid'));

    if not ResolveClock(NowUtc, ClockReason) then
      Exit(Degrade(ClockReason));
    if SnapshotExpiry <= NowUtc then
    begin
      Result := Degrade(SReasonStale);
      Result.ClockTrusted := True;
      FLast := Result;
      Exit;
    end;
    if IssuedAt > NowUtc then
      Exit(Degrade('snapshot_issued_in_future'));
    ParseEntitlements(ASnapshot.Payload, NowUtc, Verdict);
    Result := Verdict;
  except
    Result := Degrade('gate_exception');
  end;
end;

function TCommerceEntitlementGate.CacheVerified(
  const ASnapshot: TDeepKitLicenseSnapshot): Boolean;
var
  Verdict: TCommerceGateResult;
  Root: TJSONObject;
begin
  Result := False;
  try
    Verdict := Evaluate(ASnapshot);
    if Verdict.Status = cgsDegradedFree then
      Exit;
    if FConfig.SnapshotCachePath = '' then
      Exit;
    Root := TJSONObject.Create;
    try
      Root.AddPair(SFieldSnapshotId, ASnapshot.SnapshotId);
      Root.AddPair(SFieldIssuedAt, ASnapshot.IssuedAtISO);
      Root.AddPair(SFieldExpiresAt, ASnapshot.ExpiresAtISO);
      Root.AddPair('payload', ASnapshot.Payload);
      Root.AddPair('signature', ASnapshot.Signature);
      Root.AddPair('key_id', ASnapshot.KeyId);
      Root.AddPair('schema_version', TJSONNumber.Create(ASnapshot.SchemaVersion));
      Root.AddPair(SFieldRevocationVersion,
        TJSONNumber.Create(ASnapshot.RevocationVersion));
      Result := AtomicWriteText(FConfig.SnapshotCachePath, Root.ToJSON);
    finally
      Root.Free;
    end;
  except
    Result := False;
  end;
end;

function TCommerceEntitlementGate.EvaluateCached: TCommerceGateResult;
var
  Raw: string;
  Data: TJSONValue;
  Root: TJSONObject;
  Snapshot: TDeepKitLicenseSnapshot;
begin
  try
    if (FConfig.SnapshotCachePath = '') or
      (not FileExists(FConfig.SnapshotCachePath)) then
    begin
      Result := Default(TCommerceGateResult);
      Result.Status := cgsFree;
      Result.Tier := cgtFree;
      Result.ClockTrusted := True;
      FLast := Result;
      Exit;
    end;
    Raw := TFile.ReadAllText(FConfig.SnapshotCachePath);
    Data := TJSONObject.ParseJSONValue(Raw);
    if not (Data is TJSONObject) then
    begin
      Data.Free;
      Exit(Degrade(SReasonPayloadJson));
    end;
    Root := TJSONObject(Data);
    try
      Snapshot := Default(TDeepKitLicenseSnapshot);
      Snapshot.SnapshotId := JsonValueAsString(Root, SFieldSnapshotId, '');
      Snapshot.IssuedAtISO := JsonValueAsString(Root, SFieldIssuedAt, '');
      Snapshot.ExpiresAtISO := JsonValueAsString(Root, SFieldExpiresAt, '');
      Snapshot.Payload := JsonValueAsString(Root, 'payload', '');
      Snapshot.Signature := JsonValueAsString(Root, 'signature', '');
      Snapshot.KeyId := JsonValueAsString(Root, 'key_id', '');
      Snapshot.SchemaVersion := JsonValueAsInt(Root, 'schema_version', 1);
      Snapshot.RevocationVersion := JsonValueAsInt(Root,
        SFieldRevocationVersion, 0);
    finally
      Root.Free;
    end;
    Result := Evaluate(Snapshot);
  except
    Result := Degrade('gate_exception');
  end;
end;

function TCommerceEntitlementGate.VerifyEnvelope(
  const AEnvelope: TDeepKitEntitlementEnvelope; out AReason: string): Boolean;
begin
  try
    Result := VerifyEnvelopeIdentity(AEnvelope, AReason);
  except
    AReason := 'gate_exception';
    Result := False;
  end;
end;

function TCommerceEntitlementGate.IsUsable(const AEntitlementCode: string): Boolean;
begin
  Result := FLast.IsPro;
  if Result and (AEntitlementCode <> '') then
    Result := SameText(FLast.EntitlementCode, AEntitlementCode);
end;

end.
