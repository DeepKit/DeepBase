{ DeepBase.ICS.DispatchAuth - Scoped AuthRev CAS & Atomic Idempotency (W3.5) }
unit DeepBase.ICS.DispatchAuth;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils;

type
  TIcsAuthorizationScope = record
    SubjectId, ScopeId, Purpose, LeaseId: string;
    class function Create(const ASubjectId, AScopeId, APurpose, ALeaseId: string): TIcsAuthorizationScope; static;
    function IsValid: Boolean;
    function CanonicalKey: string;
  end;

  TIcsAuthVersion = type UInt64;

  TIcsAuthStamp = record AuthRev, LeaseVersion, FencingEpoch: TIcsAuthVersion; class function Create(AAuthRev, ALeaseVersion, AFencingEpoch: TIcsAuthVersion): TIcsAuthStamp; static; end;

  TIcsDispatchCasResult = (
    dcrCommitted, dcrStaleAuthRev, dcrStaleLeaseVersion, dcrStaleEpoch,
    dcrScopeInvalid, dcrDenied, dcrUnknown, dcrAlreadyDispatched
  );

  IIcsDispatchAuthority = interface
    ['{6046AC1C-7414-443E-8535-EA96D9A9D958}']
    function SeedOrGrantScope(const AScope: TIcsAuthorizationScope; AInitialEpoch: TIcsAuthVersion = 1): TIcsAuthStamp;
    function GetCurrentStamp(const AScope: TIcsAuthorizationScope; out AStamp: TIcsAuthStamp): Boolean;
    function BumpAuthRev(const AScope: TIcsAuthorizationScope): Boolean;
    function RevokeLease(const AScope: TIcsAuthorizationScope): Boolean;
    function GetOperationOutcome(const AOperationId: string; out AOutcome: TIcsDispatchCasResult): Boolean;
    function TryDispatchOnce(const AScope: TIcsAuthorizationScope; const AExpected: TIcsAuthStamp;
      const AOperationId: string; const AEffect: TProc): TIcsDispatchCasResult;
    function ReloadFromJournal(out AError: string): Boolean;
  end;

  /// <summary>Thread-safe CAS dispatch authority with optional durable atomic journal.</summary>
  TIcsAtomicDispatchAuthority = class(TInterfacedObject, IIcsDispatchAuthority)
  private
    FLock: TObject;
    FJournalPath, FLastJournalError: string;
    FJournalCorrupt: Boolean;
    FFenceSeq: Int64;
    FScopes, FOperations: TObject;
    function GetIsJournalHealthy: Boolean;
    function PersistJournalLocked(out AError: string): Boolean;
    function LoadJournalLocked(out AError: string): Boolean;
    function MutateExistingScope(const AScope: TIcsAuthorizationScope; ARevoke: Boolean): Boolean;
    function VerifyAndReserveLocked(const AScope: TIcsAuthorizationScope;
      const AExpected: TIcsAuthStamp; const AOpId: string; AHasEffect: Boolean): TIcsDispatchCasResult;
  public
    constructor Create(const AJournalPath: string = '');
    destructor Destroy; override;
    function SeedOrGrantScope(const AScope: TIcsAuthorizationScope; AInitialEpoch: TIcsAuthVersion = 1): TIcsAuthStamp;
    function GetCurrentStamp(const AScope: TIcsAuthorizationScope; out AStamp: TIcsAuthStamp): Boolean;
    function BumpAuthRev(const AScope: TIcsAuthorizationScope): Boolean;
    function RevokeLease(const AScope: TIcsAuthorizationScope): Boolean;
    function GetOperationOutcome(const AOperationId: string; out AOutcome: TIcsDispatchCasResult): Boolean;
    function TryDispatchOnce(const AScope: TIcsAuthorizationScope; const AExpected: TIcsAuthStamp;
      const AOperationId: string; const AEffect: TProc): TIcsDispatchCasResult;
    function ReloadFromJournal(out AError: string): Boolean;
    function LastJournalError: string;
    property JournalPath: string read FJournalPath;
    property IsJournalHealthy: Boolean read GetIsJournalHealthy;
  end;

implementation

uses
  System.Classes, System.SyncObjs, System.Generics.Collections, System.IOUtils, System.JSON, System.Hash
  {$IFDEF MSWINDOWS}, Winapi.Windows{$ENDIF};

const
  JOURNAL_SCHEMA_V1 = 'ics.dispatch.journal.v1';

type
  TScopeEntry = record Stamp: TIcsAuthStamp; Revoked: Boolean; end;
  TOpEntry = record Outcome: TIcsDispatchCasResult; Detail: string; end;
  TScopeMap = TDictionary<string, TScopeEntry>;
  TOpMap = TDictionary<string, TOpEntry>;

function IsSafeSegment(const S: string): Boolean;
var T: string;
begin
  T := Trim(S);
  Result := (T <> '') and (Pos('*', T) = 0) and (Pos(#0, T) = 0) and (Pos(#10, T) = 0) and (Pos(#13, T) = 0);
end;

function TryTokenToOutcome(const AToken: string; out AOutcome: TIcsDispatchCasResult): Boolean;
begin
  if AToken = 'COMMITTED' then begin AOutcome := dcrCommitted; Exit(True); end;
  if (AToken = 'UNKNOWN') or (AToken = 'DISPATCHING') then begin AOutcome := dcrUnknown; Exit(True); end;
  AOutcome := dcrUnknown; Result := False;
end;

class function TIcsAuthorizationScope.Create(const ASubjectId, AScopeId, APurpose, ALeaseId: string): TIcsAuthorizationScope;
begin Result.SubjectId := Trim(ASubjectId); Result.ScopeId := Trim(AScopeId); Result.Purpose := Trim(APurpose); Result.LeaseId := Trim(ALeaseId); end;

function TIcsAuthorizationScope.IsValid: Boolean;
begin Result := IsSafeSegment(SubjectId) and IsSafeSegment(ScopeId) and IsSafeSegment(Purpose) and IsSafeSegment(LeaseId); end;

function TIcsAuthorizationScope.CanonicalKey: string;
var S, Sc, P, L: string;
begin
  if not IsValid then Exit('');
  S := Trim(SubjectId); Sc := Trim(ScopeId); P := Trim(Purpose); L := Trim(LeaseId);
  Result := Format('%d:%s|%d:%s|%d:%s|%d:%s', [Length(S), S, Length(Sc), Sc, Length(P), P, Length(L), L]);
end;

class function TIcsAuthStamp.Create(AAuthRev, ALeaseVersion, AFencingEpoch: TIcsAuthVersion): TIcsAuthStamp;
begin Result.AuthRev := AAuthRev; Result.LeaseVersion := ALeaseVersion; Result.FencingEpoch := AFencingEpoch; end;

constructor TIcsAtomicDispatchAuthority.Create(const AJournalPath: string);
var DirPath, Err: string;
begin
  inherited Create;
  FLock := TObject.Create; FJournalPath := Trim(AJournalPath);
  FJournalCorrupt := False; FLastJournalError := ''; FFenceSeq := 0;
  FScopes := TScopeMap.Create; FOperations := TOpMap.Create;
  if FJournalPath <> '' then
  begin
    DirPath := TPath.GetDirectoryName(FJournalPath);
    if (DirPath <> '') and (not TDirectory.Exists(DirPath)) then TDirectory.CreateDirectory(DirPath);
    if TFile.Exists(FJournalPath) then LoadJournalLocked(Err);
  end;
end;

destructor TIcsAtomicDispatchAuthority.Destroy;
begin FOperations.Free; FScopes.Free; FLock.Free; inherited Destroy; end;

function TIcsAtomicDispatchAuthority.GetIsJournalHealthy: Boolean;
begin TMonitor.Enter(FLock); try Result := not FJournalCorrupt; finally TMonitor.Exit(FLock); end; end;

function TIcsAtomicDispatchAuthority.LastJournalError: string;
begin TMonitor.Enter(FLock); try Result := FLastJournalError; finally TMonitor.Exit(FLock); end; end;

function TIcsAtomicDispatchAuthority.PersistJournalLocked(out AError: string): Boolean;
var
  ScopesObj, OpsObj, RootObj, Item: TJSONObject;
  SP: TPair<string, TScopeEntry>; OP: TPair<string, TOpEntry>;
  ScopesRaw, OpsRaw, TempPath, Tok: string; Bytes: TBytes; Stream: TFileStream;
begin
  AError := '';
  if FJournalPath = '' then Exit(True);
  if FJournalCorrupt then begin AError := 'Corrupt journal: ' + FLastJournalError; Exit(False); end;
  ScopesObj := TJSONObject.Create; OpsObj := TJSONObject.Create;
  try
    for SP in TScopeMap(FScopes) do
    begin
      Item := TJSONObject.Create;
      Item.AddPair('auth_rev', UIntToStr(UInt64(SP.Value.Stamp.AuthRev))).AddPair('lease_ver', UIntToStr(UInt64(SP.Value.Stamp.LeaseVersion)))
          .AddPair('epoch', UIntToStr(UInt64(SP.Value.Stamp.FencingEpoch))).AddPair('revoked', TJSONBool.Create(SP.Value.Revoked));
      ScopesObj.AddPair(SP.Key, Item);
    end;
    for OP in TOpMap(FOperations) do
    begin
      if OP.Value.Outcome = dcrCommitted then Tok := 'COMMITTED' else Tok := 'UNKNOWN';
      OpsObj.AddPair(OP.Key, TJSONObject.Create.AddPair('outcome', Tok).AddPair('detail', OP.Value.Detail));
    end;
    ScopesRaw := ScopesObj.ToJSON; OpsRaw := OpsObj.ToJSON;
    RootObj := TJSONObject.Create;
    try
      RootObj.AddPair('schema', JOURNAL_SCHEMA_V1).AddPair('fence_seq', IntToStr(TInterlocked.Read(FFenceSeq)))
             .AddPair('scopes_json', ScopesRaw).AddPair('ops_json', OpsRaw)
             .AddPair('sha256', THashSHA2.GetHashString(ScopesRaw + #10 + OpsRaw, THashSHA2.TSHA2Version.SHA256));
      Bytes := TEncoding.UTF8.GetBytes(RootObj.ToJSON);
    finally RootObj.Free; end;
  finally OpsObj.Free; ScopesObj.Free; end;
  TempPath := FJournalPath + '.tmp';
  try
    Stream := TFileStream.Create(TempPath, fmCreate or fmShareExclusive);
    try
      if Length(Bytes) > 0 then Stream.WriteBuffer(Bytes[0], Length(Bytes));
      {$IFDEF MSWINDOWS}
      if not FlushFileBuffers(Stream.Handle) then RaiseLastOSError;
      {$ENDIF}
    finally Stream.Free; end;
    {$IFDEF MSWINDOWS}
    if not MoveFileExW(PChar(TempPath), PChar(FJournalPath), MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then RaiseLastOSError;
    {$ELSE}
    if TFile.Exists(FJournalPath) then TFile.Replace(TempPath, FJournalPath, FJournalPath + '.bak') else TFile.Move(TempPath, FJournalPath);
    {$ENDIF}
    Result := True;
  except
    on E: Exception do
    begin
      if TFile.Exists(TempPath) then try TFile.Delete(TempPath); except end;
      AError := E.ClassName + ': ' + E.Message; FLastJournalError := AError; Result := False;
    end;
  end;
end;

function TIcsAtomicDispatchAuthority.LoadJournalLocked(out AError: string): Boolean;
var
  RawBytes: TBytes; RootVal, ScopesVal, OpsVal: TJSONValue; RootObj, Item: TJSONObject;
  Pair: TJSONPair; ScopesRaw, OpsRaw, StoredHash, Tok: string;
  SR: TScopeEntry; ORc: TOpEntry; NewScopes: TScopeMap; NewOps: TOpMap;
begin
  AError := '';
  if FJournalPath = '' then Exit(True);
  if not TFile.Exists(FJournalPath) then begin FJournalCorrupt := False; FLastJournalError := ''; Exit(True); end;
  NewScopes := nil; NewOps := nil; RootVal := nil; ScopesVal := nil; OpsVal := nil;
  try
    RawBytes := TFile.ReadAllBytes(FJournalPath);
    if Length(RawBytes) = 0 then raise EInOutError.Create('Empty journal.');
    RootVal := TJSONObject.ParseJSONValue(RawBytes, 0, True);
    if not (RootVal is TJSONObject) then raise EInOutError.Create('Malformed journal root.');
    RootObj := TJSONObject(RootVal);
    if RootObj.GetValue<string>('schema', '') <> JOURNAL_SCHEMA_V1 then raise EInOutError.Create('Schema mismatch.');
    ScopesRaw := RootObj.GetValue<string>('scopes_json', '');
    OpsRaw := RootObj.GetValue<string>('ops_json', '');
    StoredHash := RootObj.GetValue<string>('sha256', '');
    if (StoredHash = '') or (not SameText(StoredHash, THashSHA2.GetHashString(ScopesRaw + #10 + OpsRaw, THashSHA2.TSHA2Version.SHA256))) then
      raise EInOutError.Create('Checksum mismatch.');
    ScopesVal := TJSONObject.ParseJSONValue(ScopesRaw, False, True);
    OpsVal := TJSONObject.ParseJSONValue(OpsRaw, False, True);
    if (not (ScopesVal is TJSONObject)) or (not (OpsVal is TJSONObject)) then raise EInOutError.Create('Malformed sections.');
    NewScopes := TScopeMap.Create; NewOps := TOpMap.Create;
    for Pair in TJSONObject(ScopesVal) do
    begin
      if not (Pair.JsonValue is TJSONObject) then raise EInOutError.Create('Invalid scope entry.');
      Item := TJSONObject(Pair.JsonValue);
      SR.Stamp := TIcsAuthStamp.Create(TIcsAuthVersion(StrToUInt64(Item.GetValue<string>('auth_rev', '0'))),
        TIcsAuthVersion(StrToUInt64(Item.GetValue<string>('lease_ver', '0'))),
        TIcsAuthVersion(StrToUInt64(Item.GetValue<string>('epoch', '0'))));
      SR.Revoked := Item.GetValue<Boolean>('revoked', True);
      NewScopes.AddOrSetValue(Pair.JsonString.Value, SR);
    end;
    for Pair in TJSONObject(OpsVal) do
    begin
      if not (Pair.JsonValue is TJSONObject) then raise EInOutError.Create('Invalid op entry.');
      Item := TJSONObject(Pair.JsonValue);
      Tok := Item.GetValue<string>('outcome', '');
      if not TryTokenToOutcome(Tok, ORc.Outcome) then raise EInOutError.Create('Invalid outcome: ' + Tok);
      ORc.Detail := Item.GetValue<string>('detail', '');
      NewOps.AddOrSetValue(Pair.JsonString.Value, ORc);
    end;
    TInterlocked.Exchange(FFenceSeq, StrToInt64Def(RootObj.GetValue<string>('fence_seq', '0'), 0));
    FScopes.Free; FOperations.Free; FScopes := NewScopes; FOperations := NewOps;
    NewScopes := nil; NewOps := nil; FJournalCorrupt := False; FLastJournalError := ''; Result := True;
  except
    on E: Exception do
    begin
      NewScopes.Free; NewOps.Free; FJournalCorrupt := True;
      AError := E.ClassName + ': ' + E.Message; FLastJournalError := AError; Result := False;
    end;
  end;
  OpsVal.Free; ScopesVal.Free; RootVal.Free;
end;

function TIcsAtomicDispatchAuthority.SeedOrGrantScope(
  const AScope: TIcsAuthorizationScope; AInitialEpoch: TIcsAuthVersion): TIcsAuthStamp;
var Key, Err: string; Entry, Prev: TScopeEntry; HadPrev: Boolean;
begin
  if not AScope.IsValid then raise EArgumentException.Create('Invalid authorization scope.');
  Key := AScope.CanonicalKey;
  TMonitor.Enter(FLock);
  try
    if FJournalCorrupt then raise EInOutError.Create('Dispatch journal corrupt: ' + FLastJournalError);
    HadPrev := TScopeMap(FScopes).TryGetValue(Key, Prev);
    if HadPrev then
    begin
      Entry := Prev;
      Entry.Stamp.LeaseVersion := TIcsAuthVersion(UInt64(Entry.Stamp.LeaseVersion) + 1);
      if UInt64(AInitialEpoch) > UInt64(Entry.Stamp.FencingEpoch) then Entry.Stamp.FencingEpoch := AInitialEpoch
      else Entry.Stamp.FencingEpoch := TIcsAuthVersion(UInt64(Entry.Stamp.FencingEpoch) + 1);
    end else
      Entry.Stamp := TIcsAuthStamp.Create(1, 1, TIcsAuthVersion(UInt64(AInitialEpoch) + UInt64(Ord(UInt64(AInitialEpoch) = 0))));
    Entry.Revoked := False;
    TScopeMap(FScopes).AddOrSetValue(Key, Entry);
    TInterlocked.Increment(FFenceSeq);
    if not PersistJournalLocked(Err) then
    begin
      if HadPrev then TScopeMap(FScopes).AddOrSetValue(Key, Prev) else TScopeMap(FScopes).Remove(Key);
      raise EInOutError.Create('Failed persisting scope grant: ' + Err);
    end;
    Result := Entry.Stamp;
  finally TMonitor.Exit(FLock); end;
end;

function TIcsAtomicDispatchAuthority.GetCurrentStamp(const AScope: TIcsAuthorizationScope; out AStamp: TIcsAuthStamp): Boolean;
var Entry: TScopeEntry;
begin
  AStamp := Default(TIcsAuthStamp);
  if not AScope.IsValid then Exit(False);
  TMonitor.Enter(FLock);
  try
    if FJournalCorrupt or (not TScopeMap(FScopes).TryGetValue(AScope.CanonicalKey, Entry)) or Entry.Revoked then Exit(False);
    AStamp := Entry.Stamp; Result := True;
  finally TMonitor.Exit(FLock); end;
end;

function TIcsAtomicDispatchAuthority.MutateExistingScope(const AScope: TIcsAuthorizationScope; ARevoke: Boolean): Boolean;
var Key, Err: string; Entry, Prev: TScopeEntry;
begin
  if not AScope.IsValid then Exit(False);
  Key := AScope.CanonicalKey;
  TMonitor.Enter(FLock);
  try
    if FJournalCorrupt or (not TScopeMap(FScopes).TryGetValue(Key, Prev)) or Prev.Revoked then Exit(False);
    Entry := Prev;
    if ARevoke then
    begin
      Entry.Revoked := True;
      Entry.Stamp.LeaseVersion := TIcsAuthVersion(UInt64(Entry.Stamp.LeaseVersion) + 1);
      Entry.Stamp.FencingEpoch := TIcsAuthVersion(UInt64(Entry.Stamp.FencingEpoch) + 1);
    end else Entry.Stamp.AuthRev := TIcsAuthVersion(UInt64(Entry.Stamp.AuthRev) + 1);
    TScopeMap(FScopes).AddOrSetValue(Key, Entry);
    TInterlocked.Increment(FFenceSeq);
    Result := PersistJournalLocked(Err);
    if not Result then TScopeMap(FScopes).AddOrSetValue(Key, Prev);
  finally TMonitor.Exit(FLock); end;
end;

function TIcsAtomicDispatchAuthority.BumpAuthRev(const AScope: TIcsAuthorizationScope): Boolean; begin Result := MutateExistingScope(AScope, False); end;
function TIcsAtomicDispatchAuthority.RevokeLease(const AScope: TIcsAuthorizationScope): Boolean; begin Result := MutateExistingScope(AScope, True); end;

function TIcsAtomicDispatchAuthority.GetOperationOutcome(const AOperationId: string; out AOutcome: TIcsDispatchCasResult): Boolean;
var Entry: TOpEntry;
begin
  AOutcome := dcrDenied;
  TMonitor.Enter(FLock);
  try
    Result := TOpMap(FOperations).TryGetValue(Trim(AOperationId), Entry);
    if Result then AOutcome := Entry.Outcome;
  finally TMonitor.Exit(FLock); end;
end;

function TIcsAtomicDispatchAuthority.VerifyAndReserveLocked(const AScope: TIcsAuthorizationScope;
  const AExpected: TIcsAuthStamp; const AOpId: string; AHasEffect: Boolean): TIcsDispatchCasResult;
var ScopeEntry: TScopeEntry; OpEntry: TOpEntry; Err: string;
begin
  if not AScope.IsValid then Exit(dcrScopeInvalid);
  if FJournalCorrupt or (AOpId = '') or (not AHasEffect) then Exit(dcrDenied);
  if TOpMap(FOperations).ContainsKey(AOpId) then Exit(dcrAlreadyDispatched);
  if (not TScopeMap(FScopes).TryGetValue(AScope.CanonicalKey, ScopeEntry)) or ScopeEntry.Revoked then Exit(dcrDenied);
  if UInt64(ScopeEntry.Stamp.FencingEpoch) <> UInt64(AExpected.FencingEpoch) then Exit(dcrStaleEpoch);
  if UInt64(ScopeEntry.Stamp.AuthRev) <> UInt64(AExpected.AuthRev) then Exit(dcrStaleAuthRev);
  if UInt64(ScopeEntry.Stamp.LeaseVersion) <> UInt64(AExpected.LeaseVersion) then Exit(dcrStaleLeaseVersion);
  OpEntry.Outcome := dcrUnknown; OpEntry.Detail := 'DISPATCHING';
  TOpMap(FOperations).Add(AOpId, OpEntry);
  TInterlocked.Increment(FFenceSeq);
  if not PersistJournalLocked(Err) then Exit(dcrUnknown);
  Result := dcrCommitted;
end;

function TIcsAtomicDispatchAuthority.TryDispatchOnce(const AScope: TIcsAuthorizationScope;
  const AExpected: TIcsAuthStamp; const AOperationId: string; const AEffect: TProc): TIcsDispatchCasResult;
var OpId, Err: string; OpEntry: TOpEntry; Res: TIcsDispatchCasResult;
begin
  OpId := Trim(AOperationId);
  TMonitor.Enter(FLock);
  try Res := VerifyAndReserveLocked(AScope, AExpected, OpId, Assigned(AEffect)); finally TMonitor.Exit(FLock); end;
  if Res <> dcrCommitted then Exit(Res);
  try
    AEffect(); OpEntry.Outcome := dcrCommitted; OpEntry.Detail := '';
  except
    on E: Exception do begin OpEntry.Outcome := dcrUnknown; OpEntry.Detail := E.ClassName + ': ' + E.Message; end;
  end;
  TMonitor.Enter(FLock);
  try
    TOpMap(FOperations).AddOrSetValue(OpId, OpEntry);
    TInterlocked.Increment(FFenceSeq);
    if not PersistJournalLocked(Err) then begin OpEntry.Outcome := dcrUnknown; OpEntry.Detail := 'JOURNAL_PERSIST_FAILED: ' + Err; TOpMap(FOperations).AddOrSetValue(OpId, OpEntry); end;
    Result := OpEntry.Outcome;
  finally TMonitor.Exit(FLock); end;
end;

function TIcsAtomicDispatchAuthority.ReloadFromJournal(out AError: string): Boolean;
begin TMonitor.Enter(FLock); try Result := LoadJournalLocked(AError); finally TMonitor.Exit(FLock); end; end;

end.
