{ ============================================================================
  DeepBase.ICS.Baton - Zero-Privilege Cross-App Intent Baton Envelope

  Version: 1.0 (DEEPBASE-ICS-HB-V1, Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Cross-app intent handoff packet ('ics.baton.v1'):
               - Physically carries ZERO TEhaiAuthorityBasis
               - Hard-rejects authority/bypass JSON keys & >16KB payloads
               - Whitelists read-only SourceAnchor URIs (blocks executables,
                 shell/script schemes, UNC/drive paths, and '..' traversal)
               - Enforces target app match, UTC TTL window, and 1-time Nonce store
  ============================================================================ }

unit DeepBase.ICS.Baton;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.Hash,
  System.IOUtils,
  System.SyncObjs,
  System.Generics.Collections,
  DeepBase.EHAI.Types;

const
  ICS_BATON_SCHEMA_V1 = 'ics.baton.v1';
  ICS_BATON_MAX_BYTES = 16384;
  ICS_BATON_MAX_TTL_SEC = 300;
  ICS_BATON_CLOCK_SKEW_SEC = 30;

type
  TIcsBatonVerb = (
    ibvInspectAnchor,
    ibvStageDraft,
    ibvOpenGateReview,
    ibvFocusObject
  );

  /// <summary>
  /// Anti-replay nonce store interface (RT19 / RT-Z06).
  /// </summary>
  IIcsNonceStore = interface
    ['{7C3E9A15-4D82-4F6B-9E21-5A8D3C7B2E44}']
    function TryConsumeNonce(const ANonce: string;
      const AExpiresAtUtc, ANowUtc: TEhaiUtc): Boolean;
  end;

  /// <summary>
  /// Thread-safe in-memory nonce replay cache with expiration pruning.
  /// </summary>
  TIcsMemoryNonceStore = class(TInterfacedObject, IIcsNonceStore)
  protected
    FLock: TCriticalSection;
    FUsedNonces: TDictionary<string, Int64>; // Nonce -> ExpiresAtUnixMs
    procedure PruneExpiredLocked(ANowUnixMs: Int64);
    function PersistNoncesLocked: Boolean; virtual;
  public
    constructor Create;
    destructor Destroy; override;
    function TryConsumeNonce(const ANonce: string;
      const AExpiresAtUtc, ANowUtc: TEhaiUtc): Boolean;
  end;

  /// <summary>
  /// Disk-backed nonce replay cache persisting active nonces atomically.
  /// </summary>
  TIcsFileNonceStore = class(TIcsMemoryNonceStore)
  private
    FFilePath: string;
    procedure LoadFromDiskLocked;
  protected
    function PersistNoncesLocked: Boolean; override;
  public
    constructor Create(const AFilePath: string);
    property FilePath: string read FFilePath;
  end;

  TIcsBatonClaim = record
    Key: string;
    UntrustedValue: string;
    class function Create(const AKey, AValue: string): TIcsBatonClaim; static;
  end;

  /// <summary>
  /// Zero-privilege cross-app handoff envelope (no authority inheritance).
  /// </summary>
  TIcsIntentBatonV1 = record
    SchemaVersion: string;
    SourceAppId: string;
    TargetAppId: string;
    TargetScope: string;
    Nonce: string;
    IssuedAtUtc: TEhaiUtc;
    ExpiresAtUtc: TEhaiUtc;
    SuggestedVerb: TIcsBatonVerb;
    SourceAnchor: string;
    CorrelationId: string;
    Signature: string;
    SourceClaims: TArray<TIcsBatonClaim>;

    class function Create(const ASourceAppId, ATargetAppId, ANonce: string;
      const AIssuedAtUtc, AExpiresAtUtc: TEhaiUtc; ASuggestedVerb: TIcsBatonVerb;
      const ASourceAnchor: string; const ACorrelationId: string = '';
      const ATargetScope: string = ''): TIcsIntentBatonV1; static;
    class function IsSafeReadOnlyAnchor(const AAnchor: string;
      out AReason: string): Boolean; static;
    class function IsSafeTargetScope(const AScope: string;
      out AReason: string): Boolean; static;
    function CanonicalSigningPayload: string;
    function ComputeSignature(const ASigningKey: string): string;
    function SignWithKey(const ASigningKey: string): Boolean;
    function VerifySignature(const ASigningKey: string): Boolean;
    function ToJson(out AJson: string; out AError: string): Boolean;
    function ToSignedJson(const ASigningKey: string; out AJson: string;
      out AError: string): Boolean;
    class function TryConsumeFromJson(const AJson, AExpectedTargetAppId: string;
      const ANowUtc: TEhaiUtc; const ANonceStore: IIcsNonceStore;
      out ABaton: TIcsIntentBatonV1; out ARejectReason: string): Boolean; static;
    class function TryConsumeVerifiedFromJson(const AJson, AExpectedTargetAppId,
      AExpectedIssuer, AExpectedTargetScope, ASigningKey: string;
      const ANowUtc: TEhaiUtc; const ANonceStore: IIcsNonceStore;
      out ABaton: TIcsIntentBatonV1; out ARejectReason: string): Boolean; static;
  end;

function IcsBatonVerbToStr(AVerb: TIcsBatonVerb): string;
function TryStrToIcsBatonVerb(const AStr: string; out AVerb: TIcsBatonVerb): Boolean;

implementation

function IcsBatonVerbToStr(AVerb: TIcsBatonVerb): string;
begin
  case AVerb of
    ibvInspectAnchor:  Result := 'inspect_anchor';
    ibvStageDraft:     Result := 'stage_draft';
    ibvOpenGateReview: Result := 'open_gate_review';
    ibvFocusObject:    Result := 'focus_object';
  else
    Result := '';
  end;
end;

function TryStrToIcsBatonVerb(const AStr: string; out AVerb: TIcsBatonVerb): Boolean;
var
  Clean: string;
begin
  Clean := LowerCase(Trim(AStr));
  if Clean = 'inspect_anchor' then
  begin
    AVerb := ibvInspectAnchor;
    Exit(True);
  end;
  if Clean = 'stage_draft' then
  begin
    AVerb := ibvStageDraft;
    Exit(True);
  end;
  if Clean = 'open_gate_review' then
  begin
    AVerb := ibvOpenGateReview;
    Exit(True);
  end;
  if Clean = 'focus_object' then
  begin
    AVerb := ibvFocusObject;
    Exit(True);
  end;
  Result := False;
end;

{ TIcsMemoryNonceStore }

constructor TIcsMemoryNonceStore.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FUsedNonces := TDictionary<string, Int64>.Create;
end;

destructor TIcsMemoryNonceStore.Destroy;
begin
  FUsedNonces.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TIcsMemoryNonceStore.PruneExpiredLocked(ANowUnixMs: Int64);
var
  LExpired: TList<string>;
  LPair: TPair<string, Int64>;
  I: Integer;
begin
  LExpired := TList<string>.Create;
  try
    for LPair in FUsedNonces do
      if LPair.Value < ANowUnixMs then
        LExpired.Add(LPair.Key);
    for I := 0 to LExpired.Count - 1 do
      FUsedNonces.Remove(LExpired[I]);
  finally
    LExpired.Free;
  end;
end;

function TIcsMemoryNonceStore.PersistNoncesLocked: Boolean;
begin
  Result := True;
end;

function TIcsMemoryNonceStore.TryConsumeNonce(const ANonce: string;
  const AExpiresAtUtc, ANowUtc: TEhaiUtc): Boolean;
var
  LClean: string;
begin
  LClean := Trim(ANonce);
  if (LClean = '') or (Length(LClean) > 128) then
    Exit(False);
  if (not AExpiresAtUtc.IsSet) or (not ANowUtc.IsSet) then
    Exit(False);
  if AExpiresAtUtc.UnixMs < ANowUtc.UnixMs then
    Exit(False);

  FLock.Enter;
  try
    PruneExpiredLocked(ANowUtc.UnixMs);
    if FUsedNonces.ContainsKey(LClean) then
      Exit(False);
    FUsedNonces.Add(LClean, AExpiresAtUtc.UnixMs);
    Result := PersistNoncesLocked;
    if not Result then
      FUsedNonces.Remove(LClean);
  finally
    FLock.Leave;
  end;
end;

{ TIcsFileNonceStore }

constructor TIcsFileNonceStore.Create(const AFilePath: string);
var
  DirPath: string;
begin
  inherited Create;
  FFilePath := Trim(AFilePath);
  if FFilePath = '' then
    raise EArgumentException.Create('TIcsFileNonceStore requires a non-empty FilePath.');
  DirPath := TPath.GetDirectoryName(FFilePath);
  if (DirPath <> '') and (not TDirectory.Exists(DirPath)) then
    TDirectory.CreateDirectory(DirPath);
  LoadFromDiskLocked;
end;

procedure TIcsFileNonceStore.LoadFromDiskLocked;
var
  Raw: TBytes;
  Val: TJSONValue;
  Obj: TJSONObject;
  Pair: TJSONPair;
  ExpMs: Int64;
begin
  FUsedNonces.Clear;
  if not TFile.Exists(FFilePath) then Exit;
  Raw := TFile.ReadAllBytes(FFilePath);
  if Length(Raw) = 0 then Exit;
  Val := TJSONObject.ParseJSONValue(Raw, 0, True);
  if not (Val is TJSONObject) then
  begin
    Val.Free;
    raise EInOutError.Create('Corrupt nonce store JSON: ' + FFilePath);
  end;
  Obj := TJSONObject(Val);
  try
    for Pair in Obj do
      if (Pair.JsonValue is TJSONNumber) and TryStrToInt64(Pair.JsonValue.Value, ExpMs) then
        FUsedNonces.AddOrSetValue(Pair.JsonString.Value, ExpMs);
  finally
    Obj.Free;
  end;
end;

function TIcsFileNonceStore.PersistNoncesLocked: Boolean;
var
  Obj: TJSONObject;
  Pair: TPair<string, Int64>;
  Payload: TBytes;
  TempPath: string;
  Stream: TFileStream;
begin
  Obj := TJSONObject.Create;
  try
    for Pair in FUsedNonces do
      Obj.AddPair(Pair.Key, TJSONNumber.Create(Pair.Value));
    Payload := TEncoding.UTF8.GetBytes(Obj.ToJSON);
  finally
    Obj.Free;
  end;
  TempPath := FFilePath + '.tmp';
  try
    Stream := TFileStream.Create(TempPath, fmCreate or fmShareExclusive);
    try
      if Length(Payload) > 0 then
        Stream.WriteBuffer(Payload[0], Length(Payload));
    finally
      Stream.Free;
    end;
    if TFile.Exists(FFilePath) then
      TFile.Replace(TempPath, FFilePath, '')
    else
      TFile.Move(TempPath, FFilePath);
    Result := True;
  except
    if TFile.Exists(TempPath) then
      try TFile.Delete(TempPath); except end;
    Result := False;
  end;
end;

{ TIcsBatonClaim }

class function TIcsBatonClaim.Create(const AKey, AValue: string): TIcsBatonClaim;
begin
  Result.Key := Trim(AKey);
  Result.UntrustedValue := AValue;
end;

{ TIcsIntentBatonV1 }

class function TIcsIntentBatonV1.Create(const ASourceAppId, ATargetAppId,
  ANonce: string; const AIssuedAtUtc, AExpiresAtUtc: TEhaiUtc;
  ASuggestedVerb: TIcsBatonVerb; const ASourceAnchor,
  ACorrelationId, ATargetScope: string): TIcsIntentBatonV1;
begin
  Result := Default(TIcsIntentBatonV1);
  Result.SchemaVersion := ICS_BATON_SCHEMA_V1;
  Result.SourceAppId := Trim(ASourceAppId);
  Result.TargetAppId := Trim(ATargetAppId);
  Result.TargetScope := Trim(ATargetScope);
  Result.Nonce := Trim(ANonce);
  Result.IssuedAtUtc := AIssuedAtUtc;
  Result.ExpiresAtUtc := AExpiresAtUtc;
  Result.SuggestedVerb := ASuggestedVerb;
  Result.SourceAnchor := Trim(ASourceAnchor);
  Result.CorrelationId := Trim(ACorrelationId);
end;

class function TIcsIntentBatonV1.IsSafeTargetScope(const AScope: string;
  out AReason: string): Boolean;
var
  S, LowerS: string;
  I: Integer;
begin
  AReason := '';
  S := Trim(AScope);
  if S = '' then
  begin
    AReason := 'TargetScope is empty';
    Exit(False);
  end;
  if Length(S) > 256 then
  begin
    AReason := 'TargetScope exceeds 256 chars';
    Exit(False);
  end;
  LowerS := LowerCase(S);
  if (LowerS = '*') or (LowerS = 'all') or (LowerS = '*.*') or (Pos('..', LowerS) > 0) then
  begin
    AReason := 'TargetScope contains forbidden wildcard or traversal';
    Exit(False);
  end;
  for I := 1 to Length(S) do
    if (Ord(S[I]) < 32) or CharInSet(S[I], ['*', '?', '|', ';', '`', '"', '''', '\']) then
    begin
      AReason := 'TargetScope contains illegal character';
      Exit(False);
    end;
  Result := True;
end;

class function TIcsIntentBatonV1.IsSafeReadOnlyAnchor(const AAnchor: string;
  out AReason: string): Boolean;
const
  FORBIDDEN_SCHEMES: array[0..8] of string = (
    'file:', 'shell:', 'javascript:', 'vbscript:', 'cmd:',
    'powershell:', 'ms-', 'http:', 'https:'
  );
  FORBIDDEN_EXTS: array[0..11] of string = (
    '.exe', '.bat', '.cmd', '.ps1', '.vbs', '.js',
    '.msi', '.scr', '.com', '.dll', '.hta', '.lnk'
  );
var
  S, LowerS, Namespace, Opaque: string;
  ColonIdx, I: Integer;
  Ch: Char;
begin
  AReason := '';
  S := Trim(AAnchor);
  if S = '' then
  begin
    AReason := 'SourceAnchor is empty';
    Exit(False);
  end;
  if Length(S) > 512 then
  begin
    AReason := 'SourceAnchor exceeds 512 chars';
    Exit(False);
  end;
  for I := 1 to Length(S) do
  begin
    if Ord(S[I]) < 32 then
    begin
      AReason := 'SourceAnchor contains control characters';
      Exit(False);
    end;
    if CharInSet(S[I], ['"', '''', '`', '|', '&', ';', '<', '>', '*', '?', '\']) then
    begin
      AReason := 'SourceAnchor contains forbidden path/shell metacharacter';
      Exit(False);
    end;
  end;

  LowerS := LowerCase(S);
  if (Pos('..', LowerS) > 0) or (Pos('//', LowerS) > 0) then
  begin
    AReason := 'SourceAnchor contains path traversal or scheme slashes';
    Exit(False);
  end;

  for I := 0 to High(FORBIDDEN_SCHEMES) do
  begin
    if LowerS.StartsWith(FORBIDDEN_SCHEMES[I]) then
    begin
      AReason := 'SourceAnchor scheme is forbidden: ' + FORBIDDEN_SCHEMES[I];
      Exit(False);
    end;
  end;

  // Windows drive letter (e.g. C:/ or c:\)
  if (Length(LowerS) >= 2) and (LowerS[2] = ':') and
     CharInSet(LowerS[1], ['a'..'z']) and
     ((Length(LowerS) = 2) or (LowerS[3] = '/') or (LowerS[3] = '\')) then
  begin
    AReason := 'Raw drive paths are forbidden in SourceAnchor';
    Exit(False);
  end;

  for I := 0 to High(FORBIDDEN_EXTS) do
  begin
    if LowerS.EndsWith(FORBIDDEN_EXTS[I]) or
       (Pos(FORBIDDEN_EXTS[I] + '#', LowerS) > 0) or
       (Pos(FORBIDDEN_EXTS[I] + '/', LowerS) > 0) or
       (Pos(FORBIDDEN_EXTS[I] + ':', LowerS) > 0) then
    begin
      AReason := 'Executable file extensions are forbidden in SourceAnchor';
      Exit(False);
    end;
  end;

  ColonIdx := Pos(':', S);
  if (ColonIdx <= 1) or (ColonIdx >= Length(S)) then
  begin
    AReason := 'SourceAnchor must match read-only <namespace>:<opaque-id> syntax';
    Exit(False);
  end;

  Namespace := Copy(S, 1, ColonIdx - 1);
  Opaque := Copy(S, ColonIdx + 1, Length(S));
  for I := 1 to Length(Namespace) do
  begin
    Ch := Namespace[I];
    if not CharInSet(Ch, ['A'..'Z', 'a'..'z', '0'..'9', '_', '.', '-']) then
    begin
      AReason := 'SourceAnchor namespace contains illegal characters';
      Exit(False);
    end;
  end;
  if Trim(Opaque) = '' then
  begin
    AReason := 'SourceAnchor opaque id is empty';
    Exit(False);
  end;
  for I := 1 to Length(Opaque) do
  begin
    Ch := Opaque[I];
    if not CharInSet(Ch, ['A'..'Z', 'a'..'z', '0'..'9', '_', '.', ':', '/', '-', '#', '=']) then
    begin
      AReason := 'SourceAnchor id contains illegal characters';
      Exit(False);
    end;
  end;

  Result := True;
end;

function ConstantTimeHexEquals(const A, B: string): Boolean;
var
  I, Diff: Integer;
begin
  if (A = '') or (Length(A) <> Length(B)) then
    Exit(False);
  Diff := 0;
  for I := 1 to Length(A) do
    Diff := Diff or (Ord(UpCase(A[I])) xor Ord(UpCase(B[I])));
  Result := Diff = 0;
end;

function TIcsIntentBatonV1.CanonicalSigningPayload: string;
begin
  Result :=
    Trim(SchemaVersion) + '|' +
    Trim(SourceAppId) + '|' +
    Trim(TargetAppId) + '|' +
    Trim(TargetScope) + '|' +
    Trim(Nonce) + '|' +
    IntToStr(IssuedAtUtc.UnixMs) + '|' +
    IntToStr(ExpiresAtUtc.UnixMs) + '|' +
    IcsBatonVerbToStr(SuggestedVerb) + '|' +
    Trim(SourceAnchor) + '|' +
    Trim(CorrelationId);
end;

function TIcsIntentBatonV1.ComputeSignature(const ASigningKey: string): string;
begin
  if Trim(ASigningKey) = '' then
    Exit('');
  Result := LowerCase(THashSHA2.GetHMAC(CanonicalSigningPayload, ASigningKey,
    THashSHA2.TSHA2Version.SHA256));
end;

function TIcsIntentBatonV1.SignWithKey(const ASigningKey: string): Boolean;
begin
  if Trim(ASigningKey) = '' then
    Exit(False);
  Signature := ComputeSignature(ASigningKey);
  Result := Signature <> '';
end;

function TIcsIntentBatonV1.VerifySignature(const ASigningKey: string): Boolean;
var
  Expected: string;
begin
  Expected := ComputeSignature(ASigningKey);
  Result := (Expected <> '') and ConstantTimeHexEquals(Trim(Signature), Expected);
end;

function TIcsIntentBatonV1.ToSignedJson(const ASigningKey: string;
  out AJson, AError: string): Boolean;
begin
  if Trim(ASigningKey) = '' then
  begin
    AJson := '';
    AError := 'Signing key cannot be empty';
    Exit(False);
  end;
  if not SignWithKey(ASigningKey) then
  begin
    AJson := '';
    AError := 'Failed to sign baton';
    Exit(False);
  end;
  Result := ToJson(AJson, AError);
end;

function TIcsIntentBatonV1.ToJson(out AJson, AError: string): Boolean;
var
  Obj, ClaimsObj: TJSONObject;
  VerbStr: string;
  I: Integer;
  Bytes: TBytes;
begin
  AJson := '';
  AError := '';
  if Trim(SchemaVersion) = '' then
    SchemaVersion := ICS_BATON_SCHEMA_V1;
  if SchemaVersion <> ICS_BATON_SCHEMA_V1 then
  begin
    AError := 'Unsupported baton schema version: ' + SchemaVersion;
    Exit(False);
  end;
  if (Trim(SourceAppId) = '') or (Trim(TargetAppId) = '') or (Trim(Nonce) = '') then
  begin
    AError := 'SourceAppId, TargetAppId, and Nonce are mandatory';
    Exit(False);
  end;
  if (Trim(TargetScope) <> '') and (not IsSafeTargetScope(TargetScope, AError)) then
    Exit(False);
  if (not IssuedAtUtc.IsSet) or (not ExpiresAtUtc.IsSet) or
     (ExpiresAtUtc.UnixMs <= IssuedAtUtc.UnixMs) then
  begin
    AError := 'IssuedAtUtc and ExpiresAtUtc must form a positive UTC window';
    Exit(False);
  end;
  VerbStr := IcsBatonVerbToStr(SuggestedVerb);
  if VerbStr = '' then
  begin
    AError := 'Invalid SuggestedVerb';
    Exit(False);
  end;
  if not IsSafeReadOnlyAnchor(SourceAnchor, AError) then
    Exit(False);

  Obj := TJSONObject.Create;
  try
    Obj.AddPair('schema', SchemaVersion);
    Obj.AddPair('source_app_id', Trim(SourceAppId));
    Obj.AddPair('target_app_id', Trim(TargetAppId));
    if Trim(TargetScope) <> '' then
      Obj.AddPair('target_scope', Trim(TargetScope));
    Obj.AddPair('nonce', Trim(Nonce));
    Obj.AddPair('issued_at_unix_ms', TJSONNumber.Create(IssuedAtUtc.UnixMs));
    Obj.AddPair('expires_at_unix_ms', TJSONNumber.Create(ExpiresAtUtc.UnixMs));
    Obj.AddPair('suggested_verb', VerbStr);
    Obj.AddPair('source_anchor', Trim(SourceAnchor));
    if Trim(CorrelationId) <> '' then
      Obj.AddPair('correlation_id', Trim(CorrelationId));
    if Trim(Signature) <> '' then
      Obj.AddPair('signature', Trim(Signature));

    if Length(SourceClaims) > 0 then
    begin
      ClaimsObj := TJSONObject.Create;
      for I := 0 to High(SourceClaims) do
        if Trim(SourceClaims[I].Key) <> '' then
          ClaimsObj.AddPair(Trim(SourceClaims[I].Key), SourceClaims[I].UntrustedValue);
      Obj.AddPair('source_claims', ClaimsObj);
    end;

    AJson := Obj.ToJSON;
  finally
    Obj.Free;
  end;

  Bytes := TEncoding.UTF8.GetBytes(AJson);
  if Length(Bytes) > ICS_BATON_MAX_BYTES then
  begin
    AJson := '';
    AError := Format('Baton payload exceeds %d byte limit (%d bytes)',
      [ICS_BATON_MAX_BYTES, Length(Bytes)]);
    Exit(False);
  end;

  Result := True;
end;

class function TIcsIntentBatonV1.TryConsumeFromJson(const AJson,
  AExpectedTargetAppId: string; const ANowUtc: TEhaiUtc;
  const ANonceStore: IIcsNonceStore; out ABaton: TIcsIntentBatonV1;
  out ARejectReason: string): Boolean;
begin
  Result := TryConsumeVerifiedFromJson(AJson, AExpectedTargetAppId, '', '', '',
    ANowUtc, ANonceStore, ABaton, ARejectReason);
end;

class function TIcsIntentBatonV1.TryConsumeVerifiedFromJson(const AJson,
  AExpectedTargetAppId, AExpectedIssuer, AExpectedTargetScope, ASigningKey: string;
  const ANowUtc: TEhaiUtc; const ANonceStore: IIcsNonceStore;
  out ABaton: TIcsIntentBatonV1; out ARejectReason: string): Boolean;
const
  FORBIDDEN_PRIVILEGE_KEYS: array[0..6] of string = (
    'authority_basis',
    'inherited_authority',
    'permit_id',
    'standing_authorization',
    'auto_execute',
    'bypass_gate',
    'skip_gate'
  );
var
  Bytes: TBytes;
  RootVal, SubVal: TJSONValue;
  Obj, ClaimsObj: TJSONObject;
  Pair: TJSONPair;
  SchemaStr, VerbStr, ClaimKey: string;
  IssuedMs, ExpiresMs, TtlMs, SkewMs: Int64;
  ClaimsList: TList<TIcsBatonClaim>;

  function ReadReqString(const AField: string; out AOut: string): Boolean;
  var
    V: TJSONValue;
  begin
    AOut := '';
    V := Obj.GetValue(AField);
    if (V = nil) or not (V is TJSONString) then
      Exit(False);
    AOut := Trim(TJSONString(V).Value);
    Result := AOut <> '';
  end;

  function ReadReqInt64(const AField: string; out AOut: Int64): Boolean;
  var
    V: TJSONValue;
  begin
    AOut := 0;
    V := Obj.GetValue(AField);
    if (V = nil) or not (V is TJSONNumber) then
      Exit(False);
    try
      AOut := TJSONNumber(V).AsInt64;
      Result := True;
    except
      Result := False;
    end;
  end;

  function ContainsForbiddenKey(AObj: TJSONObject; out ABadKey: string): Boolean;
  var
    K: Integer;
    P: TJSONPair;
  begin
    for K := 0 to High(FORBIDDEN_PRIVILEGE_KEYS) do
      for P in AObj do
        if SameText(Trim(P.JsonString.Value), FORBIDDEN_PRIVILEGE_KEYS[K]) then
        begin
          ABadKey := FORBIDDEN_PRIVILEGE_KEYS[K];
          Exit(True);
        end;
    Result := False;
  end;

begin
  ABaton := Default(TIcsIntentBatonV1);
  ARejectReason := '';

  if ANonceStore = nil then
  begin
    ARejectReason := 'NONCE_STORE_MISSING';
    Exit(False);
  end;
  if not ANowUtc.IsSet then
  begin
    ARejectReason := 'EVAL_UTC_UNSET';
    Exit(False);
  end;

  Bytes := TEncoding.UTF8.GetBytes(AJson);
  if Length(Bytes) = 0 then
  begin
    ARejectReason := 'EMPTY_PAYLOAD';
    Exit(False);
  end;
  if Length(Bytes) > ICS_BATON_MAX_BYTES then
  begin
    ARejectReason := 'PAYLOAD_TOO_LARGE';
    Exit(False);
  end;

  RootVal := TJSONObject.ParseJSONValue(Bytes, 0, True);
  if not (RootVal is TJSONObject) then
  begin
    RootVal.Free;
    ARejectReason := 'INVALID_JSON_OBJECT';
    Exit(False);
  end;

  Obj := TJSONObject(RootVal);
  try
    if ContainsForbiddenKey(Obj, ClaimKey) then
    begin
      ARejectReason := 'FORBIDDEN_AUTHORITY_KEY:' + ClaimKey;
      Exit(False);
    end;

    if (not ReadReqString('schema', SchemaStr)) or (SchemaStr <> ICS_BATON_SCHEMA_V1) then
    begin
      ARejectReason := 'INVALID_SCHEMA';
      Exit(False);
    end;
    ABaton.SchemaVersion := SchemaStr;

    if not ReadReqString('source_app_id', ABaton.SourceAppId) then
    begin
      ARejectReason := 'MISSING_SOURCE_APP';
      Exit(False);
    end;
    if (Trim(AExpectedIssuer) <> '') and
       (not SameText(ABaton.SourceAppId, Trim(AExpectedIssuer))) then
    begin
      ARejectReason := 'ISSUER_MISMATCH';
      Exit(False);
    end;

    if not ReadReqString('target_app_id', ABaton.TargetAppId) then
    begin
      ARejectReason := 'MISSING_TARGET_APP';
      Exit(False);
    end;
    if (Trim(AExpectedTargetAppId) = '') or
       (not SameText(ABaton.TargetAppId, Trim(AExpectedTargetAppId))) then
    begin
      ARejectReason := 'TARGET_APP_MISMATCH';
      Exit(False);
    end;

    SubVal := Obj.GetValue('target_scope');
    if SubVal <> nil then
    begin
      if not (SubVal is TJSONString) then
      begin
        ARejectReason := 'TARGET_SCOPE_MISMATCH';
        Exit(False);
      end;
      ABaton.TargetScope := Trim(TJSONString(SubVal).Value);
      if not IsSafeTargetScope(ABaton.TargetScope, ARejectReason) then
      begin
        ARejectReason := 'TARGET_SCOPE_MISMATCH';
        Exit(False);
      end;
    end;
    if Trim(AExpectedTargetScope) <> '' then
    begin
      if (ABaton.TargetScope = '') or
         (not TEhaiAuthorityBasis.ScopeCoversTarget(Trim(AExpectedTargetScope), ABaton.TargetScope)) then
      begin
        ARejectReason := 'TARGET_SCOPE_MISMATCH';
        Exit(False);
      end;
    end;

    if (not ReadReqString('nonce', ABaton.Nonce)) or (Length(ABaton.Nonce) > 128) then
    begin
      ARejectReason := 'MISSING_NONCE';
      Exit(False);
    end;

    if (not ReadReqInt64('issued_at_unix_ms', IssuedMs)) or
       (not ReadReqInt64('expires_at_unix_ms', ExpiresMs)) then
    begin
      ARejectReason := 'MISSING_UTC_TIMESTAMPS';
      Exit(False);
    end;
    ABaton.IssuedAtUtc := TEhaiUtc.FromUnixMs(IssuedMs);
    ABaton.ExpiresAtUtc := TEhaiUtc.FromUnixMs(ExpiresMs);

    TtlMs := ExpiresMs - IssuedMs;
    if (TtlMs <= 0) or (TtlMs > Int64(ICS_BATON_MAX_TTL_SEC) * 1000) then
    begin
      ARejectReason := 'INVALID_TTL_WINDOW';
      Exit(False);
    end;

    SkewMs := Int64(ICS_BATON_CLOCK_SKEW_SEC) * 1000;
    if ANowUtc.UnixMs < (IssuedMs - SkewMs) then
    begin
      ARejectReason := 'BATON_NOT_YET_VALID';
      Exit(False);
    end;
    if ANowUtc.UnixMs > ExpiresMs then
    begin
      ARejectReason := 'BATON_EXPIRED';
      Exit(False);
    end;

    if (not ReadReqString('suggested_verb', VerbStr)) or
       (not TryStrToIcsBatonVerb(VerbStr, ABaton.SuggestedVerb)) then
    begin
      ARejectReason := 'INVALID_SUGGESTED_VERB';
      Exit(False);
    end;

    if not ReadReqString('source_anchor', ABaton.SourceAnchor) then
    begin
      ARejectReason := 'MISSING_SOURCE_ANCHOR';
      Exit(False);
    end;
    if not IsSafeReadOnlyAnchor(ABaton.SourceAnchor, ARejectReason) then
      Exit(False);

    SubVal := Obj.GetValue('correlation_id');
    if SubVal is TJSONString then
      ABaton.CorrelationId := Trim(TJSONString(SubVal).Value);

    SubVal := Obj.GetValue('signature');
    if SubVal is TJSONString then
      ABaton.Signature := Trim(TJSONString(SubVal).Value)
    else if SubVal <> nil then
    begin
      ARejectReason := 'INVALID_SIGNATURE';
      Exit(False);
    end;

    if Trim(ASigningKey) <> '' then
    begin
      if ABaton.Signature = '' then
      begin
        ARejectReason := 'MISSING_SIGNATURE';
        Exit(False);
      end;
      if not ABaton.VerifySignature(ASigningKey) then
      begin
        ARejectReason := 'INVALID_SIGNATURE';
        Exit(False);
      end;
    end
    else if ABaton.Signature <> '' then
    begin
      ARejectReason := 'SIGNATURE_KEY_REQUIRED';
      Exit(False);
    end;

    SubVal := Obj.GetValue('source_claims');
    if SubVal <> nil then
    begin
      if not (SubVal is TJSONObject) then
      begin
        ARejectReason := 'INVALID_SOURCE_CLAIMS';
        Exit(False);
      end;
      ClaimsObj := TJSONObject(SubVal);
      if ContainsForbiddenKey(ClaimsObj, ClaimKey) then
      begin
        ARejectReason := 'FORBIDDEN_AUTHORITY_KEY:' + ClaimKey;
        Exit(False);
      end;
      ClaimsList := TList<TIcsBatonClaim>.Create;
      try
        for Pair in ClaimsObj do
          if Pair.JsonValue is TJSONString then
            ClaimsList.Add(TIcsBatonClaim.Create(Pair.JsonString.Value,
              TJSONString(Pair.JsonValue).Value))
          else
            ClaimsList.Add(TIcsBatonClaim.Create(Pair.JsonString.Value,
              Pair.JsonValue.ToJSON));
        ABaton.SourceClaims := ClaimsList.ToArray;
      finally
        ClaimsList.Free;
      end;
    end;

    // Replay protection executes last so malformed packets do not pollute nonce store
    if not ANonceStore.TryConsumeNonce(ABaton.Nonce, ABaton.ExpiresAtUtc, ANowUtc) then
    begin
      ABaton := Default(TIcsIntentBatonV1);
      ARejectReason := 'NONCE_REPLAYED';
      Exit(False);
    end;

    Result := True;
  finally
    Obj.Free;
  end;
end;

end.
