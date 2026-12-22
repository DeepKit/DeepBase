unit DeepBase.Desktop.Actor.DispatchLedger;

{ ============================================================================
  DeepBase.Desktop.Actor.DispatchLedger - 唯一持久派发权威 cu_dispatch_ledger.db
  V3.1 不变量 #6：业务意图 JCS SHA-256 主键 + 随机 owner_token/fencing_epoch +
  human_pending + DELETE 日志与每用户跨进程互斥锁 + 统一取消与可配自检急停键。
  诚实声明：至多一次仅对同机同用户同持久账本的合规宿主成立。
  约束：零 Vcl.Forms / FMX / Browser / LLM 依赖。
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Classes,
  System.DateUtils,
  System.IOUtils,
  System.JSON,
  System.SyncObjs,
  Winapi.Windows,
  FireDAC.Comp.Client,
  FireDAC.Stan.Def,
  FireDAC.Stan.Param,
  FireDAC.Phys.SQLite,
  FireDAC.Phys.SQLiteDef,
  DeepBase.Crypto.Hash,
  DeepBase.Crypto.JCS,
  DeepBase.Crypto.Random,
  DeepBase.Desktop.Actor.Types,
  DeepBase.Desktop.Actor.Binding;

type
  TDispatchIntentKey = record
    Domain: string;
    TenantOrAccount: string;
    EntityId: string;
    ActionVerb: string;
    IntentInstanceId: string;
    function IsValid: Boolean;
    function CanonicalJson: string;
    function IntentSha256: string;
  end;

  TDispatchEvidence = record
    BindingSha256: string;
    StepKey: string;
    PayloadSha256: string;
    PublisherNs: string;
    SlotKey: string;
    ProfileKey: string;
    ProfileGen: Int64;
    ProfileSha256: string;
    EnvHash: string;
  end;

  TDispatchLedgerState = (
    dlsNone,
    dlsDispatching,
    dlsHumanPending,
    dlsConfirmed,
    dlsUncertain,
    dlsAborted,
    dlsHalted
  );

  TDispatchAcquireResult = (
    dlrAcquired,
    dlrAlreadyDispatching,
    dlrAlreadyConfirmed,
    dlrUncertainBlocked,
    dlrHumanPendingBlocked,
    dlrPayloadMismatch,
    dlrInvalidInput,
    dlrStorageError
  );

  TDispatchRecord = record
    IntentKeySha256: string;
    State: TDispatchLedgerState;
    OwnerToken: string;
    FencingEpoch: Int64;
    LeaseExpiresUtc: TDateTime;
    PayloadSha256: string;
    BindingSha256: string;
    StepKey: string;
    PublisherNs: string;
    SlotKey: string;
    ProfileKey: string;
    ProfileGen: Int64;
    ProfileSha256: string;
    EnvHash: string;
    ReceiptSha256: string;
    Note: string;
    CreatedAtUtc: TDateTime;
    UpdatedAtUtc: TDateTime;
  end;

  TLedgerLockHandle = record
    MutexHandle: THandle;
    FileHandle: THandle;
  end;

  TCuDispatchLedger = class
  private
    FDbPath: string;
    FMutexName: string;
    function AcquireOsMutex(ATimeoutMs: DWORD; out AHandle: TLedgerLockHandle; out AErr: string): Boolean;
    procedure ReleaseOsMutex(var AHandle: TLedgerLockHandle);
    function OpenConn(AReadOnly: Boolean): TFDConnection;
    function NewQuery(AConn: TFDConnection): TFDQuery;
    procedure EnsureSchemaUnlocked(AConn: TFDConnection);
    function LoadRow(LQ: TFDQuery): TDispatchRecord;
    function TryFencedTransition(const AIntentSha256, AOwnerToken: string;
      AExpectedEpoch: Int64; const ATargetState, AReceiptSha256, ANote: string;
      ANowUtc: TDateTime; out AErr: string): Boolean;
  public
    constructor Create(const ADbPath: string);
    procedure EnsureSchema;
    function TryAcquireDispatch(const AIntent: TDispatchIntentKey;
      const AEvidence: TDispatchEvidence; ALeaseTtlSec: Integer; ANowUtc: TDateTime;
      out ARecord: TDispatchRecord; out AErr: string): TDispatchAcquireResult;
    function TryMarkConfirmed(const AIntentSha256, AOwnerToken: string;
      AExpectedEpoch: Int64; const AReceiptSha256, ANote: string;
      ANowUtc: TDateTime; out AErr: string): Boolean;
    function TryMarkUncertain(const AIntentSha256, AOwnerToken: string;
      AExpectedEpoch: Int64; const ANote: string;
      ANowUtc: TDateTime; out AErr: string): Boolean;
    function TryMarkAborted(const AIntentSha256, AOwnerToken: string;
      AExpectedEpoch: Int64; const AReason: string;
      ANowUtc: TDateTime; out AErr: string): Boolean;
    function TryEnterHumanPending(const AIntent: TDispatchIntentKey;
      const AEvidence: TDispatchEvidence; const AOwnerToken: string;
      AExpectedEpoch: Int64; const AReason: string; ANowUtc: TDateTime;
      out ARecord: TDispatchRecord; out AErr: string): Boolean;
    function ResolveHumanPending(const AIntentSha256: string;
      AOutcome: THumanTakeoverOutcome; const AReceipt: THumanTakeoverReceipt;
      const ANote: string; ANowUtc: TDateTime;
      out ACanResume: Boolean; out AErr: string): Boolean;
    function ResolveUncertain(const AIntentSha256: string; AAborted: Boolean;
      const AOperatorId, ANote: string; ANowUtc: TDateTime;
      out AErr: string): Boolean;
    function TryGetRecord(const AIntentSha256: string;
      out ARecord: TDispatchRecord): Boolean;
    property DbPath: string read FDbPath;
  end;

  { 可配且启动自检的急停组合键（兼容无 VK_PAUSE 笔记本）。 }
  TEmergencyStopConfig = record
    Modifiers: TArray<Word>;
    KeyVk: Word;
    class function DefaultLaptopSafe: TEmergencyStopConfig; static;
  end;

  TAsyncKeyStateProbe = reference to function(AVk: Integer): SmallInt;

  { 仅释放本引擎实际按下且尚未释放的修饰键。 }
  TTrackedModifierReleaser = class
  private
    FLock: TCriticalSection;
    FPressed: TArray<Word>;
    function IndexOfVk(AVk: Word): Integer;
  public
    constructor Create;
    destructor Destroy; override;
    procedure MarkModifierDown(AVk: Word);
    procedure MarkModifierUp(AVk: Word);
    procedure ClearPressed;
    function HasPressed: Boolean;
    function PressedModifiers: TArray<Word>;
    function BuildReleaseInputs(AClear: Boolean = False): TArray<TInput>;
  end;

  { 统一取消守卫：同时覆盖 Win32 与 WebDOM CDP 双通道；仅读 GetAsyncKeyState 高位 $8000。 }
  TUnifiedCancellationGuard = class
  private
    FLock: TCriticalSection;
    FCancelled: Boolean;
    FCancelReason: string;
    FEmergencyTriggered: Boolean;
    FConfig: TEmergencyStopConfig;
    FHasValidConfig: Boolean;
    FKeyProbe: TAsyncKeyStateProbe;
    FExternalCheck: TFunc<Boolean>;
    FModifierReleaser: TTrackedModifierReleaser;
  public
    constructor Create(const AConfig: TEmergencyStopConfig;
      const AKeyProbe: TAsyncKeyStateProbe = nil;
      const AExternalCheck: TFunc<Boolean> = nil);
    destructor Destroy; override;
    function SelfTest(out AErr: string): Boolean;
    procedure RequestCancel(const AReason: string);
    procedure Reset;
    function IsCancelled(out AReason: string; out AIsEmergencyStop: Boolean): Boolean;
    property ModifierReleaser: TTrackedModifierReleaser read FModifierReleaser;
  end;

function DispatchStateToStr(AState: TDispatchLedgerState): string;
function StrToDispatchState(const AValue: string): TDispatchLedgerState;
function SelfTestEmergencyStopConfig(const ACfg: TEmergencyStopConfig;
  out AErr: string): Boolean;
function IsEmergencyStopComboDown(const ACfg: TEmergencyStopConfig;
  const AProbe: TAsyncKeyStateProbe): Boolean;

implementation

const
  SQL_LEDGER_SCHEMA =
    'CREATE TABLE IF NOT EXISTS cu_dispatch_ledger (' +
    'intent_key_sha256 TEXT PRIMARY KEY,' +
    'intent_json TEXT NOT NULL,' +
    'state TEXT NOT NULL CHECK (state IN (''dispatching'',''human_pending'',''confirmed'',''uncertain'',''aborted'',''halted'')),' +
    'owner_token TEXT NOT NULL,' +
    'fencing_epoch INTEGER NOT NULL CHECK (fencing_epoch > 0),' +
    'lease_expires_utc TEXT NOT NULL,' +
    'payload_sha256 TEXT NOT NULL,' +
    'binding_sha256 TEXT NOT NULL,' +
    'step_key TEXT NOT NULL,' +
    'publisher_ns TEXT NOT NULL,' +
    'slot_key TEXT NOT NULL,' +
    'profile_key TEXT NOT NULL,' +
    'profile_gen INTEGER NOT NULL,' +
    'profile_sha256 TEXT NOT NULL,' +
    'env_hash TEXT NOT NULL,' +
    'receipt_sha256 TEXT NOT NULL DEFAULT '''',' +
    'note TEXT NOT NULL DEFAULT '''',' +
    'created_at_utc TEXT NOT NULL,' +
    'updated_at_utc TEXT NOT NULL)';

function InvFmtLedger: TFormatSettings;
begin
  Result := TFormatSettings.Create;
  Result.DateSeparator := '-';
  Result.TimeSeparator := ':';
  Result.ShortDateFormat := 'yyyy-mm-dd';
  Result.ShortTimeFormat := 'hh:nn:ss';
  Result.DecimalSeparator := '.';
end;

function UtcToStrL(AUtc: TDateTime): string;
begin
  if AUtc <= 0 then Exit('');
  Result := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss.zzz', AUtc, InvFmtLedger) + 'Z';
end;

function StrToUtcL(const AText: string): TDateTime;
var
  S: string;
begin
  Result := 0;
  S := Trim(AText);
  if S = '' then Exit;
  if S.EndsWith('Z') then S := Copy(S, 1, Length(S) - 1);
  if not TryStrToDateTime(StringReplace(S, 'T', ' ', []), Result, InvFmtLedger) then
    Result := 0;
end;

function DispatchStateToStr(AState: TDispatchLedgerState): string;
begin
  case AState of
    dlsDispatching: Result := 'dispatching';
    dlsHumanPending: Result := 'human_pending';
    dlsConfirmed: Result := 'confirmed';
    dlsUncertain: Result := 'uncertain';
    dlsAborted: Result := 'aborted';
    dlsHalted: Result := 'halted';
  else
    Result := '';
  end;
end;

function StrToDispatchState(const AValue: string): TDispatchLedgerState;
begin
  if AValue = 'dispatching' then Result := dlsDispatching
  else if AValue = 'human_pending' then Result := dlsHumanPending
  else if AValue = 'confirmed' then Result := dlsConfirmed
  else if AValue = 'uncertain' then Result := dlsUncertain
  else if AValue = 'aborted' then Result := dlsAborted
  else if AValue = 'halted' then Result := dlsHalted
  else Result := dlsNone;
end;

{ TDispatchIntentKey }

function TDispatchIntentKey.IsValid: Boolean;
begin
  Result := (Trim(Domain) <> '') and (Trim(TenantOrAccount) <> '') and
    (Trim(EntityId) <> '') and (Trim(ActionVerb) <> '') and
    (Trim(IntentInstanceId) <> '');
end;

function TDispatchIntentKey.CanonicalJson: string;
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('action_verb', ActionVerb);
    LObj.AddPair('domain', Domain);
    LObj.AddPair('entity_id', EntityId);
    LObj.AddPair('intent_instance_id', IntentInstanceId);
    LObj.AddPair('tenant_or_account', TenantOrAccount);
    Result := TJsonCanonicalizer.Canonicalize(LObj);
  finally
    LObj.Free;
  end;
end;

function TDispatchIntentKey.IntentSha256: string;
begin
  Result := LowerCase(THashUtils.HashToHex(TEncoding.UTF8.GetBytes(CanonicalJson)));
end;

{ TCuDispatchLedger }

constructor TCuDispatchLedger.Create(const ADbPath: string);
var
  LNorm, LSid: string;
begin
  inherited Create;
  FDbPath := ADbPath;
  LNorm := LowerCase(ExpandFileName(ADbPath));
  LSid := LowerCase(Trim(GetCurrentLogonUserSidString));
  FMutexName := 'Local\DeepBase_CuLedger_' +
    LowerCase(Copy(THashUtils.HashToHex(TEncoding.UTF8.GetBytes(LSid + '#' + LNorm)), 1, 32));
end;

function TCuDispatchLedger.AcquireOsMutex(ATimeoutMs: DWORD;
  out AHandle: TLedgerLockHandle; out AErr: string): Boolean;
var
  LWait, LStart: DWORD;
  LDir, LLockPath: string;
  LOv: TOverlapped;
begin
  Result := False;
  AHandle.MutexHandle := 0;
  AHandle.FileHandle := INVALID_HANDLE_VALUE;
  AErr := '';
  AHandle.MutexHandle := CreateMutexW(nil, False, PWideChar(FMutexName));
  if AHandle.MutexHandle = 0 then
  begin
    AErr := Format('CREATE_MUTEX_FAILED:%d', [GetLastError]);
    Exit;
  end;
  LWait := WaitForSingleObject(AHandle.MutexHandle, ATimeoutMs);
  if (LWait <> WAIT_OBJECT_0) and (LWait <> WAIT_ABANDONED) then
  begin
    CloseHandle(AHandle.MutexHandle);
    AHandle.MutexHandle := 0;
    AErr := 'LEDGER_MUTEX_TIMEOUT';
    Exit;
  end;
  // 叠加 .lock 文件锁（LockFileEx），保证同一用户 SID 跨 Windows 会话也严格串行。
  LDir := ExtractFileDir(FDbPath);
  if (LDir <> '') and (not TDirectory.Exists(LDir)) then
    TDirectory.CreateDirectory(LDir);
  LLockPath := ExpandFileName(FDbPath) + '.lock';
  AHandle.FileHandle := CreateFileW(PWideChar(LLockPath), GENERIC_READ or GENERIC_WRITE,
    FILE_SHARE_READ or FILE_SHARE_WRITE, nil, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, 0);
  if AHandle.FileHandle = INVALID_HANDLE_VALUE then
  begin
    ReleaseMutex(AHandle.MutexHandle);
    CloseHandle(AHandle.MutexHandle);
    AHandle.MutexHandle := 0;
    AErr := Format('LOCKFILE_OPEN_FAILED:%d', [GetLastError]);
    Exit;
  end;
  LStart := GetTickCount;
  FillChar(LOv, SizeOf(LOv), 0);
  while not LockFileEx(AHandle.FileHandle, LOCKFILE_EXCLUSIVE_LOCK or LOCKFILE_FAIL_IMMEDIATELY,
    0, 1, 0, LOv) do
  begin
    if (GetTickCount - LStart) >= ATimeoutMs then
    begin
      CloseHandle(AHandle.FileHandle);
      AHandle.FileHandle := INVALID_HANDLE_VALUE;
      ReleaseMutex(AHandle.MutexHandle);
      CloseHandle(AHandle.MutexHandle);
      AHandle.MutexHandle := 0;
      AErr := 'LEDGER_FILELOCK_TIMEOUT';
      Exit;
    end;
    Sleep(5);
  end;
  Result := True;
end;

procedure TCuDispatchLedger.ReleaseOsMutex(var AHandle: TLedgerLockHandle);
var
  LOv: TOverlapped;
begin
  if (AHandle.FileHandle <> 0) and (AHandle.FileHandle <> INVALID_HANDLE_VALUE) then
  begin
    FillChar(LOv, SizeOf(LOv), 0);
    UnlockFileEx(AHandle.FileHandle, 0, 1, 0, LOv);
    CloseHandle(AHandle.FileHandle);
    AHandle.FileHandle := INVALID_HANDLE_VALUE;
  end;
  if AHandle.MutexHandle <> 0 then
  begin
    ReleaseMutex(AHandle.MutexHandle);
    CloseHandle(AHandle.MutexHandle);
    AHandle.MutexHandle := 0;
  end;
end;

function TCuDispatchLedger.OpenConn(AReadOnly: Boolean): TFDConnection;
var
  LLink: TFDPhysSQLiteDriverLink;
  LQ: TFDQuery;
  LDir, LMode: string;
begin
  if AReadOnly and (not TFile.Exists(FDbPath)) then
    Exit(nil);
  if not AReadOnly then
  begin
    LDir := ExtractFileDir(FDbPath);
    if (LDir <> '') and (not TDirectory.Exists(LDir)) then
      TDirectory.CreateDirectory(LDir);
  end;
  Result := TFDConnection.Create(nil);
  try
    LLink := TFDPhysSQLiteDriverLink.Create(Result);
    LLink.DriverID := 'SQLite';
    Result.DriverName := 'SQLite';
    Result.Params.Database := FDbPath;
    Result.Params.Add('LockingMode=Normal');
    Result.Params.Add('Synchronous=Full');
    Result.Params.Add('BusyTimeout=5000');
    if AReadOnly then
      Result.Params.Add('OpenMode=ReadOnly')
    else
    begin
      Result.Params.Add('JournalMode=DELETE');
      Result.Params.Add('OpenMode=CreateUTF8');
    end;
    Result.Connected := True;
    LQ := NewQuery(Result);
    try
      if AReadOnly then
      begin
        LQ.SQL.Text := 'PRAGMA query_only=ON';
        LQ.ExecSQL;
      end
      else
      begin
        LQ.SQL.Text := 'PRAGMA journal_mode=DELETE';
        LQ.Open;
        if LQ.Eof then
          LMode := ''
        else
          LMode := LowerCase(Trim(LQ.Fields[0].AsString));
        if LMode <> 'delete' then
          raise Exception.Create('LEDGER_JOURNAL_MODE_NOT_DELETE:' + LMode);
      end;
    finally
      LQ.Free;
    end;
  except
    Result.Free;
    raise;
  end;
end;

function TCuDispatchLedger.NewQuery(AConn: TFDConnection): TFDQuery;
begin
  Result := TFDQuery.Create(nil);
  Result.Connection := AConn;
end;

procedure TCuDispatchLedger.EnsureSchemaUnlocked(AConn: TFDConnection);
var
  LQ: TFDQuery;
begin
  LQ := NewQuery(AConn);
  try
    LQ.SQL.Text := SQL_LEDGER_SCHEMA;
    LQ.ExecSQL;
  finally
    LQ.Free;
  end;
end;

procedure TCuDispatchLedger.EnsureSchema;
var
  LMutex: TLedgerLockHandle;
  LErr: string;
  LConn: TFDConnection;
begin
  if not AcquireOsMutex(5000, LMutex, LErr) then
    raise Exception.Create(LErr);
  try
    LConn := OpenConn(False);
    try
      EnsureSchemaUnlocked(LConn);
    finally
      LConn.Free;
    end;
  finally
    ReleaseOsMutex(LMutex);
  end;
end;

function TCuDispatchLedger.LoadRow(LQ: TFDQuery): TDispatchRecord;
begin
  Result := Default(TDispatchRecord);
  Result.IntentKeySha256 := LQ.FieldByName('intent_key_sha256').AsString;
  Result.State := StrToDispatchState(LQ.FieldByName('state').AsString);
  Result.OwnerToken := LQ.FieldByName('owner_token').AsString;
  Result.FencingEpoch := LQ.FieldByName('fencing_epoch').AsLargeInt;
  Result.LeaseExpiresUtc := StrToUtcL(LQ.FieldByName('lease_expires_utc').AsString);
  Result.PayloadSha256 := LQ.FieldByName('payload_sha256').AsString;
  Result.BindingSha256 := LQ.FieldByName('binding_sha256').AsString;
  Result.StepKey := LQ.FieldByName('step_key').AsString;
  Result.PublisherNs := LQ.FieldByName('publisher_ns').AsString;
  Result.SlotKey := LQ.FieldByName('slot_key').AsString;
  Result.ProfileKey := LQ.FieldByName('profile_key').AsString;
  Result.ProfileGen := LQ.FieldByName('profile_gen').AsLargeInt;
  Result.ProfileSha256 := LQ.FieldByName('profile_sha256').AsString;
  Result.EnvHash := LQ.FieldByName('env_hash').AsString;
  Result.ReceiptSha256 := LQ.FieldByName('receipt_sha256').AsString;
  Result.Note := LQ.FieldByName('note').AsString;
  Result.CreatedAtUtc := StrToUtcL(LQ.FieldByName('created_at_utc').AsString);
  Result.UpdatedAtUtc := StrToUtcL(LQ.FieldByName('updated_at_utc').AsString);
end;

function TCuDispatchLedger.TryAcquireDispatch(const AIntent: TDispatchIntentKey;
  const AEvidence: TDispatchEvidence; ALeaseTtlSec: Integer; ANowUtc: TDateTime;
  out ARecord: TDispatchRecord; out AErr: string): TDispatchAcquireResult;
var
  LMutex: TLedgerLockHandle;
  LConn: TFDConnection;
  LQ: TFDQuery;
  LIntentHash, LNewToken, LExpStr, LNowStr: string;
  LInTx: Boolean;
  LExisting: TDispatchRecord;
begin
  ARecord := Default(TDispatchRecord);
  AErr := '';
  if (not AIntent.IsValid) or (Trim(AEvidence.PayloadSha256) = '') or
     (Trim(AEvidence.BindingSha256) = '') or (Trim(AEvidence.StepKey) = '') then
  begin
    AErr := 'INVALID_INTENT_OR_EVIDENCE';
    Exit(dlrInvalidInput);
  end;
  if ALeaseTtlSec <= 0 then
    ALeaseTtlSec := 30;
  LIntentHash := AIntent.IntentSha256;
  LNewToken := LowerCase(TRandomGenerator.RandomHex(32));
  LExpStr := UtcToStrL(IncSecond(ANowUtc, ALeaseTtlSec));
  LNowStr := UtcToStrL(ANowUtc);

  if not AcquireOsMutex(5000, LMutex, AErr) then
    Exit(dlrStorageError);
  LInTx := False;
  try
    try
      LConn := OpenConn(False);
      try
        EnsureSchemaUnlocked(LConn);
        LQ := NewQuery(LConn);
        try
          LQ.SQL.Text := 'BEGIN IMMEDIATE';
          LQ.ExecSQL;
          LInTx := True;
          LQ.SQL.Text := 'SELECT * FROM cu_dispatch_ledger WHERE intent_key_sha256=:k';
          LQ.ParamByName('k').AsString := LIntentHash;
          LQ.Open;
          if LQ.Eof then
          begin
            LQ.Close;
            LQ.SQL.Text :=
              'INSERT INTO cu_dispatch_ledger(intent_key_sha256,intent_json,state,' +
              'owner_token,fencing_epoch,lease_expires_utc,payload_sha256,binding_sha256,' +
              'step_key,publisher_ns,slot_key,profile_key,profile_gen,profile_sha256,' +
              'env_hash,receipt_sha256,note,created_at_utc,updated_at_utc) ' +
              'VALUES(:k,:ij,''dispatching'',:tok,1,:exp,:pay,:bnd,:stp,:pns,:slt,:pk,:pg,:psha,:env,'''','''',:now,:now)';
            LQ.ParamByName('k').AsString := LIntentHash;
            LQ.ParamByName('ij').AsString := AIntent.CanonicalJson;
            LQ.ParamByName('tok').AsString := LNewToken;
            LQ.ParamByName('exp').AsString := LExpStr;
            LQ.ParamByName('pay').AsString := LowerCase(AEvidence.PayloadSha256);
            LQ.ParamByName('bnd').AsString := LowerCase(AEvidence.BindingSha256);
            LQ.ParamByName('stp').AsString := AEvidence.StepKey;
            LQ.ParamByName('pns').AsString := AEvidence.PublisherNs;
            LQ.ParamByName('slt').AsString := AEvidence.SlotKey;
            LQ.ParamByName('pk').AsString := AEvidence.ProfileKey;
            LQ.ParamByName('pg').AsLargeInt := AEvidence.ProfileGen;
            LQ.ParamByName('psha').AsString := LowerCase(AEvidence.ProfileSha256);
            LQ.ParamByName('env').AsString := AEvidence.EnvHash;
            LQ.ParamByName('now').AsString := LNowStr;
            LQ.ExecSQL;
            LQ.SQL.Text := 'SELECT * FROM cu_dispatch_ledger WHERE intent_key_sha256=:k';
            LQ.ParamByName('k').AsString := LIntentHash;
            LQ.Open;
            ARecord := LoadRow(LQ);
            LQ.Close;
            LQ.SQL.Text := 'COMMIT';
            LQ.ExecSQL;
            LInTx := False;
            Exit(dlrAcquired);
          end;

          LExisting := LoadRow(LQ);
          LQ.Close;
          ARecord := LExisting;

          // 同意图异载荷/异绑定/异步骤一律拒收，须生成新 intent_instance_id。
          if (LowerCase(LExisting.PayloadSha256) <> LowerCase(AEvidence.PayloadSha256)) or
             (LowerCase(LExisting.BindingSha256) <> LowerCase(AEvidence.BindingSha256)) or
             (LExisting.StepKey <> AEvidence.StepKey) then
          begin
            LQ.SQL.Text := 'ROLLBACK';
            LQ.ExecSQL;
            LInTx := False;
            AErr := 'SAME_INTENT_DIFFERENT_PAYLOAD_OR_BINDING';
            Exit(dlrPayloadMismatch);
          end;

          case LExisting.State of
            dlsConfirmed:
              begin
                LQ.SQL.Text := 'ROLLBACK';
                LQ.ExecSQL;
                LInTx := False;
                AErr := 'ALREADY_CONFIRMED';
                Exit(dlrAlreadyConfirmed);
              end;
            dlsHumanPending:
              begin
                LQ.SQL.Text := 'ROLLBACK';
                LQ.ExecSQL;
                LInTx := False;
                AErr := 'HUMAN_PENDING_BLOCKED';
                Exit(dlrHumanPendingBlocked);
              end;
            dlsUncertain, dlsHalted:
              begin
                LQ.SQL.Text := 'ROLLBACK';
                LQ.ExecSQL;
                LInTx := False;
                AErr := 'UNCERTAIN_OR_HALTED_BLOCKED';
                Exit(dlrUncertainBlocked);
              end;
            dlsDispatching:
              begin
                // 租约过期或检测到系统时钟回拨异常时，一律原子围栏转 uncertain（严禁长期卡死或放行第二次 dispatching）。
                if (ANowUtc <= LExisting.LeaseExpiresUtc) and
                   (ANowUtc >= LExisting.UpdatedAtUtc - (C_CLOCK_ROLLBACK_TOLERANCE_SEC / 86400.0)) then
                begin
                  LQ.SQL.Text := 'ROLLBACK';
                  LQ.ExecSQL;
                  LInTx := False;
                  AErr := 'ALREADY_DISPATCHING';
                  Exit(dlrAlreadyDispatching);
                end;
                // 租约过期（持锁进程疑似崩溃）：原子转 uncertain 并递增 fencing_epoch，严禁放出第二次 dispatching。
                LQ.SQL.Text :=
                  'UPDATE cu_dispatch_ledger SET state=''uncertain'', fencing_epoch=fencing_epoch+1,' +
                  'note=''lease_expired_crash_fence'', updated_at_utc=:now ' +
                  'WHERE intent_key_sha256=:k AND owner_token=:tok AND fencing_epoch=:ep AND state=''dispatching''';
                LQ.ParamByName('now').AsString := LNowStr;
                LQ.ParamByName('k').AsString := LIntentHash;
                LQ.ParamByName('tok').AsString := LExisting.OwnerToken;
                LQ.ParamByName('ep').AsLargeInt := LExisting.FencingEpoch;
                LQ.ExecSQL;
                LQ.SQL.Text := 'SELECT * FROM cu_dispatch_ledger WHERE intent_key_sha256=:k';
                LQ.ParamByName('k').AsString := LIntentHash;
                LQ.Open;
                ARecord := LoadRow(LQ);
                LQ.Close;
                LQ.SQL.Text := 'COMMIT';
                LQ.ExecSQL;
                LInTx := False;
                AErr := 'EXPIRED_DISPATCHING_FENCED_TO_UNCERTAIN';
                Exit(dlrUncertainBlocked);
              end;
            dlsAborted:
              begin
                // 仅已明确未派发的 aborted 且同载荷才允许重取，换发新 token + 递增 epoch。
                LQ.SQL.Text :=
                  'UPDATE cu_dispatch_ledger SET state=''dispatching'', owner_token=:tok,' +
                  'fencing_epoch=fencing_epoch+1, lease_expires_utc=:exp, env_hash=:env,' +
                  'updated_at_utc=:now WHERE intent_key_sha256=:k AND fencing_epoch=:ep AND state=''aborted''';
                LQ.ParamByName('tok').AsString := LNewToken;
                LQ.ParamByName('exp').AsString := LExpStr;
                LQ.ParamByName('env').AsString := AEvidence.EnvHash;
                LQ.ParamByName('now').AsString := LNowStr;
                LQ.ParamByName('k').AsString := LIntentHash;
                LQ.ParamByName('ep').AsLargeInt := LExisting.FencingEpoch;
                LQ.ExecSQL;
                if LQ.RowsAffected <> 1 then
                begin
                  LQ.SQL.Text := 'ROLLBACK';
                  LQ.ExecSQL;
                  LInTx := False;
                  AErr := 'FENCING_RETRY_CONFLICT';
                  Exit(dlrAlreadyDispatching);
                end;
                LQ.SQL.Text := 'SELECT * FROM cu_dispatch_ledger WHERE intent_key_sha256=:k';
                LQ.ParamByName('k').AsString := LIntentHash;
                LQ.Open;
                ARecord := LoadRow(LQ);
                LQ.Close;
                LQ.SQL.Text := 'COMMIT';
                LQ.ExecSQL;
                LInTx := False;
                Exit(dlrAcquired);
              end;
          else
            LQ.SQL.Text := 'ROLLBACK';
            LQ.ExecSQL;
            LInTx := False;
            AErr := 'UNKNOWN_LEDGER_STATE';
            Exit(dlrStorageError);
          end;
        finally
          if LInTx then
            try LQ.Close; LQ.SQL.Text := 'ROLLBACK'; LQ.ExecSQL; except end;
          LQ.Free;
        end;
      finally
        LConn.Free;
      end;
    except
      on E: Exception do
      begin
        AErr := E.Message;
        Result := dlrStorageError;
      end;
    end;
  finally
    ReleaseOsMutex(LMutex);
  end;
end;

function TCuDispatchLedger.TryFencedTransition(const AIntentSha256,
  AOwnerToken: string; AExpectedEpoch: Int64;
  const ATargetState, AReceiptSha256, ANote: string;
  ANowUtc: TDateTime; out AErr: string): Boolean;
var
  LMutex: TLedgerLockHandle;
  LConn: TFDConnection;
  LQ: TFDQuery;
  LInTx: Boolean;
begin
  Result := False;
  AErr := '';
  if (Trim(AIntentSha256) = '') or (Trim(AOwnerToken) = '') or (AExpectedEpoch <= 0) then
  begin
    AErr := 'INVALID_FENCING_ARGS';
    Exit;
  end;
  if not AcquireOsMutex(5000, LMutex, AErr) then
    Exit;
  LInTx := False;
  try
    try
      LConn := OpenConn(False);
      try
        EnsureSchemaUnlocked(LConn);
        LQ := NewQuery(LConn);
        try
          LQ.SQL.Text := 'BEGIN IMMEDIATE';
          LQ.ExecSQL;
          LInTx := True;
          LQ.SQL.Text :=
            'UPDATE cu_dispatch_ledger SET state=:st, fencing_epoch=fencing_epoch+1,' +
            'receipt_sha256=:rec, note=:note, updated_at_utc=:now ' +
            'WHERE intent_key_sha256=:k AND owner_token=:tok AND fencing_epoch=:ep AND state=''dispatching''';
          LQ.ParamByName('st').AsString := ATargetState;
          LQ.ParamByName('rec').AsString := AReceiptSha256;
          LQ.ParamByName('note').AsString := ANote;
          LQ.ParamByName('now').AsString := UtcToStrL(ANowUtc);
          LQ.ParamByName('k').AsString := AIntentSha256;
          LQ.ParamByName('tok').AsString := AOwnerToken;
          LQ.ParamByName('ep').AsLargeInt := AExpectedEpoch;
          LQ.ExecSQL;
          Result := LQ.RowsAffected = 1;
          if Result then
          begin
            LQ.SQL.Text := 'COMMIT';
            LQ.ExecSQL;
            LInTx := False;
          end
          else
          begin
            LQ.SQL.Text := 'ROLLBACK';
            LQ.ExecSQL;
            LInTx := False;
            AErr := 'FENCING_EPOCH_OR_OWNER_MISMATCH';
          end;
        finally
          if LInTx then
            try LQ.Close; LQ.SQL.Text := 'ROLLBACK'; LQ.ExecSQL; except end;
          LQ.Free;
        end;
      finally
        LConn.Free;
      end;
    except
      on E: Exception do
      begin
        AErr := E.Message;
        Result := False;
      end;
    end;
  finally
    ReleaseOsMutex(LMutex);
  end;
end;

function TCuDispatchLedger.TryMarkConfirmed(const AIntentSha256,
  AOwnerToken: string; AExpectedEpoch: Int64;
  const AReceiptSha256, ANote: string; ANowUtc: TDateTime;
  out AErr: string): Boolean;
begin
  Result := TryFencedTransition(AIntentSha256, AOwnerToken, AExpectedEpoch,
    'confirmed', AReceiptSha256, ANote, ANowUtc, AErr);
end;

function TCuDispatchLedger.TryMarkUncertain(const AIntentSha256,
  AOwnerToken: string; AExpectedEpoch: Int64; const ANote: string;
  ANowUtc: TDateTime; out AErr: string): Boolean;
begin
  Result := TryFencedTransition(AIntentSha256, AOwnerToken, AExpectedEpoch,
    'uncertain', '', ANote, ANowUtc, AErr);
end;

function TCuDispatchLedger.TryMarkAborted(const AIntentSha256,
  AOwnerToken: string; AExpectedEpoch: Int64; const AReason: string;
  ANowUtc: TDateTime; out AErr: string): Boolean;
begin
  Result := TryFencedTransition(AIntentSha256, AOwnerToken, AExpectedEpoch,
    'aborted', '', AReason, ANowUtc, AErr);
end;

function TCuDispatchLedger.TryEnterHumanPending(const AIntent: TDispatchIntentKey;
  const AEvidence: TDispatchEvidence; const AOwnerToken: string;
  AExpectedEpoch: Int64; const AReason: string; ANowUtc: TDateTime;
  out ARecord: TDispatchRecord; out AErr: string): Boolean;
var
  LMutex: TLedgerLockHandle;
  LConn: TFDConnection;
  LQ: TFDQuery;
  LIntentHash, LNewToken, LNowStr: string;
  LInTx: Boolean;
begin
  Result := False;
  ARecord := Default(TDispatchRecord);
  AErr := '';
  if not AIntent.IsValid then
  begin
    AErr := 'INVALID_INTENT_KEY';
    Exit;
  end;
  LIntentHash := AIntent.IntentSha256;
  LNowStr := UtcToStrL(ANowUtc);
  LNewToken := LowerCase(TRandomGenerator.RandomHex(32));
  if not AcquireOsMutex(5000, LMutex, AErr) then
    Exit;
  LInTx := False;
  try
    try
      LConn := OpenConn(False);
      try
        EnsureSchemaUnlocked(LConn);
        LQ := NewQuery(LConn);
        try
          LQ.SQL.Text := 'BEGIN IMMEDIATE';
          LQ.ExecSQL;
          LInTx := True;
          LQ.SQL.Text := 'SELECT state, lease_expires_utc FROM cu_dispatch_ledger WHERE intent_key_sha256=:k';
          LQ.ParamByName('k').AsString := LIntentHash;
          LQ.Open;
          if LQ.Eof then
          begin
            LQ.Close;
            LQ.SQL.Text :=
              'INSERT INTO cu_dispatch_ledger(intent_key_sha256,intent_json,state,' +
              'owner_token,fencing_epoch,lease_expires_utc,payload_sha256,binding_sha256,' +
              'step_key,publisher_ns,slot_key,profile_key,profile_gen,profile_sha256,' +
              'env_hash,receipt_sha256,note,created_at_utc,updated_at_utc) ' +
              'VALUES(:k,:ij,''human_pending'',:tok,1,:now,:pay,:bnd,:stp,:pns,:slt,:pk,:pg,:psha,:env,'''',:note,:now,:now)';
            LQ.ParamByName('k').AsString := LIntentHash;
            LQ.ParamByName('ij').AsString := AIntent.CanonicalJson;
            LQ.ParamByName('tok').AsString := LNewToken;
            LQ.ParamByName('now').AsString := LNowStr;
            LQ.ParamByName('pay').AsString := LowerCase(AEvidence.PayloadSha256);
            LQ.ParamByName('bnd').AsString := LowerCase(AEvidence.BindingSha256);
            LQ.ParamByName('stp').AsString := AEvidence.StepKey;
            LQ.ParamByName('pns').AsString := AEvidence.PublisherNs;
            LQ.ParamByName('slt').AsString := AEvidence.SlotKey;
            LQ.ParamByName('pk').AsString := AEvidence.ProfileKey;
            LQ.ParamByName('pg').AsLargeInt := AEvidence.ProfileGen;
            LQ.ParamByName('psha').AsString := LowerCase(AEvidence.ProfileSha256);
            LQ.ParamByName('env').AsString := AEvidence.EnvHash;
            LQ.ParamByName('note').AsString := AReason;
            LQ.ExecSQL;
          end
          else if (LQ.Fields[0].AsString = 'dispatching') and (AOwnerToken <> '') and (AExpectedEpoch > 0) then
          begin
            var LLeaseExpUtc: TDateTime := StrToUtcL(LQ.Fields[1].AsString);
            LQ.Close;
            if (LLeaseExpUtc > 0) and (ANowUtc > LLeaseExpUtc) then
            begin
              LQ.SQL.Text :=
                'UPDATE cu_dispatch_ledger SET state=''uncertain'', fencing_epoch=fencing_epoch+1,' +
                'note=''dispatch_lease_expired_before_human_pending'', updated_at_utc=:now ' +
                'WHERE intent_key_sha256=:k AND state=''dispatching''';
              LQ.ParamByName('now').AsString := LNowStr;
              LQ.ParamByName('k').AsString := LIntentHash;
              LQ.ExecSQL;
              LQ.SQL.Text := 'COMMIT';
              LQ.ExecSQL;
              LInTx := False;
              AErr := 'DISPATCH_LEASE_EXPIRED';
              Exit(False);
            end;
            LQ.SQL.Text :=
              'UPDATE cu_dispatch_ledger SET state=''human_pending'', fencing_epoch=fencing_epoch+1,' +
              'note=:note, updated_at_utc=:now ' +
              'WHERE intent_key_sha256=:k AND owner_token=:tok AND fencing_epoch=:ep AND state=''dispatching''';
            LQ.ParamByName('note').AsString := AReason;
            LQ.ParamByName('now').AsString := LNowStr;
            LQ.ParamByName('k').AsString := LIntentHash;
            LQ.ParamByName('tok').AsString := AOwnerToken;
            LQ.ParamByName('ep').AsLargeInt := AExpectedEpoch;
            LQ.ExecSQL;
            if LQ.RowsAffected <> 1 then
            begin
              LQ.SQL.Text := 'ROLLBACK';
              LQ.ExecSQL;
              LInTx := False;
              AErr := 'FENCING_MISMATCH_FOR_HUMAN_PENDING';
              Exit(False);
            end;
          end
          else if LQ.Fields[0].AsString = 'human_pending' then
            LQ.Close
          else
          begin
            AErr := 'INVALID_STATE_FOR_HUMAN_PENDING:' + LQ.Fields[0].AsString;
            LQ.Close;
            LQ.SQL.Text := 'ROLLBACK';
            LQ.ExecSQL;
            LInTx := False;
            Exit(False);
          end;
          LQ.SQL.Text := 'SELECT * FROM cu_dispatch_ledger WHERE intent_key_sha256=:k';
          LQ.ParamByName('k').AsString := LIntentHash;
          LQ.Open;
          ARecord := LoadRow(LQ);
          LQ.Close;
          LQ.SQL.Text := 'COMMIT';
          LQ.ExecSQL;
          LInTx := False;
          Result := True;
        finally
          if LInTx then
            try LQ.Close; LQ.SQL.Text := 'ROLLBACK'; LQ.ExecSQL; except end;
          LQ.Free;
        end;
      finally
        LConn.Free;
      end;
    except
      on E: Exception do
      begin
        AErr := E.Message;
        Result := False;
      end;
    end;
  finally
    ReleaseOsMutex(LMutex);
  end;
end;

function TCuDispatchLedger.ResolveHumanPending(const AIntentSha256: string;
  AOutcome: THumanTakeoverOutcome; const AReceipt: THumanTakeoverReceipt;
  const ANote: string; ANowUtc: TDateTime;
  out ACanResume: Boolean; out AErr: string): Boolean;
var
  LNextState, LRecSha: string;
  LMutex: TLedgerLockHandle;
  LConn: TFDConnection;
  LQ: TFDQuery;
  LInTx: Boolean;
begin
  Result := False;
  ACanResume := False;
  AErr := '';
  // 老板裁决 #2：仅正向新回执完整且 HumanCompletedVerified 允许续跑；其余一律停机 halted。
  if CanResumeAfterHumanTakeover(AOutcome, AReceipt, AErr) then
  begin
    LNextState := 'confirmed';
    LRecSha := AReceipt.ReceiptSha256;
    ACanResume := True;
  end
  else
  begin
    LNextState := 'halted';
    LRecSha := '';
    ACanResume := False;
  end;
  if not AcquireOsMutex(5000, LMutex, AErr) then
  begin
    ACanResume := False;
    Exit;
  end;
  LInTx := False;
  try
    try
      LConn := OpenConn(False);
      try
        EnsureSchemaUnlocked(LConn);
        LQ := NewQuery(LConn);
        try
          LQ.SQL.Text := 'BEGIN IMMEDIATE';
          LQ.ExecSQL;
          LInTx := True;
          LQ.SQL.Text :=
            'UPDATE cu_dispatch_ledger SET state=:st, fencing_epoch=fencing_epoch+1,' +
            'receipt_sha256=:rec, note=:note, updated_at_utc=:now ' +
            'WHERE intent_key_sha256=:k AND state=''human_pending''';
          LQ.ParamByName('st').AsString := LNextState;
          LQ.ParamByName('rec').AsString := LRecSha;
          LQ.ParamByName('note').AsString := HumanTakeoverOutcomeToStr(AOutcome) + ': ' + ANote;
          LQ.ParamByName('now').AsString := UtcToStrL(ANowUtc);
          LQ.ParamByName('k').AsString := AIntentSha256;
          LQ.ExecSQL;
          Result := LQ.RowsAffected = 1;
          if Result then
          begin
            LQ.SQL.Text := 'COMMIT';
            LQ.ExecSQL;
            LInTx := False;
          end
          else
          begin
            ACanResume := False;
            AErr := 'NOT_IN_HUMAN_PENDING';
            LQ.SQL.Text := 'ROLLBACK';
            LQ.ExecSQL;
            LInTx := False;
          end;
        finally
          if LInTx then
            try LQ.Close; LQ.SQL.Text := 'ROLLBACK'; LQ.ExecSQL; except end;
          LQ.Free;
        end;
      finally
        LConn.Free;
      end;
    except
      on E: Exception do
      begin
        ACanResume := False;
        AErr := E.Message;
        Result := False;
      end;
    end;
  finally
    ReleaseOsMutex(LMutex);
  end;
end;

function TCuDispatchLedger.ResolveUncertain(const AIntentSha256: string;
  AAborted: Boolean; const AOperatorId, ANote: string;
  ANowUtc: TDateTime; out AErr: string): Boolean;
var
  LMutex: TLedgerLockHandle;
  LConn: TFDConnection;
  LQ: TFDQuery;
  LState: string;
  LInTx: Boolean;
begin
  Result := False;
  AErr := '';
  if (Trim(AOperatorId) = '') or (Trim(ANote) = '') then
  begin
    AErr := 'OPERATOR_AND_NOTE_REQUIRED';
    Exit;
  end;
  if AAborted then LState := 'aborted' else LState := 'confirmed';
  if not AcquireOsMutex(5000, LMutex, AErr) then
    Exit;
  LInTx := False;
  try
    try
      LConn := OpenConn(False);
      try
        EnsureSchemaUnlocked(LConn);
        LQ := NewQuery(LConn);
        try
          LQ.SQL.Text := 'BEGIN IMMEDIATE';
          LQ.ExecSQL;
          LInTx := True;
          LQ.SQL.Text :=
            'UPDATE cu_dispatch_ledger SET state=:st, fencing_epoch=fencing_epoch+1,' +
            'note=:note, updated_at_utc=:now ' +
            'WHERE intent_key_sha256=:k AND state=''uncertain''';
          LQ.ParamByName('st').AsString := LState;
          LQ.ParamByName('note').AsString := Trim(AOperatorId) + ': ' + Trim(ANote);
          LQ.ParamByName('now').AsString := UtcToStrL(ANowUtc);
          LQ.ParamByName('k').AsString := AIntentSha256;
          LQ.ExecSQL;
          Result := LQ.RowsAffected = 1;
          if Result then
          begin
            LQ.SQL.Text := 'COMMIT';
            LQ.ExecSQL;
            LInTx := False;
          end
          else
          begin
            AErr := 'NOT_IN_UNCERTAIN_STATE';
            LQ.SQL.Text := 'ROLLBACK';
            LQ.ExecSQL;
            LInTx := False;
          end;
        finally
          if LInTx then
            try LQ.Close; LQ.SQL.Text := 'ROLLBACK'; LQ.ExecSQL; except end;
          LQ.Free;
        end;
      finally
        LConn.Free;
      end;
    except
      on E: Exception do
      begin
        AErr := E.Message;
        Result := False;
      end;
    end;
  finally
    ReleaseOsMutex(LMutex);
  end;
end;

function TCuDispatchLedger.TryGetRecord(const AIntentSha256: string;
  out ARecord: TDispatchRecord): Boolean;
var
  LMutex: TLedgerLockHandle;
  LErr: string;
  LConn: TFDConnection;
  LQ: TFDQuery;
begin
  Result := False;
  ARecord := Default(TDispatchRecord);
  if not TFile.Exists(FDbPath) then
    Exit;
  if not AcquireOsMutex(5000, LMutex, LErr) then
    Exit;
  try
    LConn := OpenConn(True);
    if LConn = nil then
      Exit;
    try
      LQ := NewQuery(LConn);
      try
        LQ.SQL.Text := 'SELECT 1 FROM sqlite_master WHERE type=''table'' AND name=''cu_dispatch_ledger''';
        LQ.Open;
        if LQ.Eof then
          Exit;
        LQ.Close;
        LQ.SQL.Text := 'SELECT * FROM cu_dispatch_ledger WHERE intent_key_sha256=:k';
        LQ.ParamByName('k').AsString := AIntentSha256;
        LQ.Open;
        if not LQ.Eof then
        begin
          ARecord := LoadRow(LQ);
          Result := True;
        end;
      finally
        LQ.Free;
      end;
    finally
      LConn.Free;
    end;
  finally
    ReleaseOsMutex(LMutex);
  end;
end;

{ TEmergencyStopConfig & Key Helpers }

class function TEmergencyStopConfig.DefaultLaptopSafe: TEmergencyStopConfig;
begin
  // 默认 Ctrl+Alt+F12，不依赖可能缺失的 VK_PAUSE。
  Result.Modifiers := TArray<Word>.Create(VK_CONTROL, VK_MENU);
  Result.KeyVk := VK_F12;
end;

function IsModifierVk(AVk: Word): Boolean;
begin
  Result := AVk in [VK_SHIFT, VK_LSHIFT, VK_RSHIFT, VK_CONTROL, VK_LCONTROL,
    VK_RCONTROL, VK_MENU, VK_LMENU, VK_RMENU, VK_LWIN, VK_RWIN];
end;

function NormalizeModifierVk(AVk: Word): Word;
begin
  case AVk of
    VK_LCONTROL, VK_RCONTROL: Result := VK_CONTROL;
    VK_LMENU, VK_RMENU: Result := VK_MENU;
    VK_LSHIFT, VK_RSHIFT: Result := VK_SHIFT;
  else
    Result := AVk;
  end;
end;

function SelfTestEmergencyStopConfig(const ACfg: TEmergencyStopConfig;
  out AErr: string): Boolean;
var
  I, J: Integer;
  LHasCtrl, LHasAlt: Boolean;
  LNormI, LNormJ: Word;
begin
  Result := False;
  AErr := '';
  if (ACfg.KeyVk = 0) or (ACfg.KeyVk > $FE) then
  begin
    AErr := 'INVALID_PRIMARY_VK';
    Exit;
  end;
  if ACfg.KeyVk in [VK_LBUTTON, VK_RBUTTON, VK_MBUTTON, VK_XBUTTON1, VK_XBUTTON2] then
  begin
    AErr := 'MOUSE_VK_FORBIDDEN';
    Exit;
  end;
  if IsModifierVk(ACfg.KeyVk) then
  begin
    AErr := 'MODIFIER_ONLY_PRIMARY_FORBIDDEN';
    Exit;
  end;
  if Length(ACfg.Modifiers) = 0 then
  begin
    AErr := 'AT_LEAST_ONE_MODIFIER_REQUIRED';
    Exit;
  end;
  LHasCtrl := False;
  LHasAlt := False;
  for I := 0 to High(ACfg.Modifiers) do
  begin
    if not IsModifierVk(ACfg.Modifiers[I]) then
    begin
      AErr := 'INVALID_MODIFIER_VK';
      Exit;
    end;
    LNormI := NormalizeModifierVk(ACfg.Modifiers[I]);
    if LNormI = VK_CONTROL then LHasCtrl := True;
    if LNormI = VK_MENU then LHasAlt := True;
    for J := I + 1 to High(ACfg.Modifiers) do
    begin
      LNormJ := NormalizeModifierVk(ACfg.Modifiers[J]);
      if LNormI = LNormJ then
      begin
        AErr := 'DUPLICATE_MODIFIER_VK';
        Exit;
      end;
    end;
  end;
  if LHasCtrl and LHasAlt and (ACfg.KeyVk = VK_DELETE) then
  begin
    AErr := 'RESERVED_SAS_COMBO_FORBIDDEN';
    Exit;
  end;
  Result := True;
end;

function IsEmergencyStopComboDown(const ACfg: TEmergencyStopConfig;
  const AProbe: TAsyncKeyStateProbe): Boolean;
var
  I: Integer;
  LErr: string;
  LState: SmallInt;
begin
  Result := False;
  if not SelfTestEmergencyStopConfig(ACfg, LErr) then
    Exit;
  // 仅读取 GetAsyncKeyState 高位 ($8000)，避免低位历史粘滞误触发。
  for I := 0 to High(ACfg.Modifiers) do
  begin
    if Assigned(AProbe) then
      LState := AProbe(ACfg.Modifiers[I])
    else
      LState := GetAsyncKeyState(ACfg.Modifiers[I]);
    if (Word(LState) and $8000) = 0 then
      Exit(False);
  end;
  if Assigned(AProbe) then
    LState := AProbe(ACfg.KeyVk)
  else
    LState := GetAsyncKeyState(ACfg.KeyVk);
  Result := (Word(LState) and $8000) <> 0;
end;

{ TTrackedModifierReleaser }

constructor TTrackedModifierReleaser.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FPressed := nil;
end;

destructor TTrackedModifierReleaser.Destroy;
begin
  FLock.Free;
  inherited Destroy;
end;

function TTrackedModifierReleaser.IndexOfVk(AVk: Word): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FPressed) do
    if FPressed[I] = AVk then
      Exit(I);
  Result := -1;
end;

procedure TTrackedModifierReleaser.MarkModifierDown(AVk: Word);
var
  LNorm: Word;
begin
  if not IsModifierVk(AVk) then
    Exit;
  LNorm := NormalizeModifierVk(AVk);
  FLock.Enter;
  try
    if IndexOfVk(LNorm) < 0 then
    begin
      SetLength(FPressed, Length(FPressed) + 1);
      FPressed[High(FPressed)] := LNorm;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TTrackedModifierReleaser.MarkModifierUp(AVk: Word);
var
  LNorm: Word;
  LIdx, I: Integer;
begin
  LNorm := NormalizeModifierVk(AVk);
  FLock.Enter;
  try
    LIdx := IndexOfVk(LNorm);
    if LIdx >= 0 then
    begin
      for I := LIdx to High(FPressed) - 1 do
        FPressed[I] := FPressed[I + 1];
      SetLength(FPressed, Length(FPressed) - 1);
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TTrackedModifierReleaser.ClearPressed;
begin
  FLock.Enter;
  try
    FPressed := nil;
  finally
    FLock.Leave;
  end;
end;

function TTrackedModifierReleaser.HasPressed: Boolean;
begin
  FLock.Enter;
  try
    Result := Length(FPressed) > 0;
  finally
    FLock.Leave;
  end;
end;

function TTrackedModifierReleaser.PressedModifiers: TArray<Word>;
begin
  FLock.Enter;
  try
    Result := Copy(FPressed);
  finally
    FLock.Leave;
  end;
end;

function TTrackedModifierReleaser.BuildReleaseInputs(AClear: Boolean): TArray<TInput>;
var
  I, LCount: Integer;
begin
  FLock.Enter;
  try
    LCount := Length(FPressed);
    SetLength(Result, LCount);
    // 严格逆序释放本引擎实际按下的修饰键；仅在调用方确认 SendInput 成功后清除。
    for I := 0 to LCount - 1 do
    begin
      Result[I] := Default(TInput);
      Result[I].Itype := INPUT_KEYBOARD;
      Result[I].ki.wVk := FPressed[LCount - 1 - I];
      Result[I].ki.dwFlags := KEYEVENTF_KEYUP;
    end;
    if AClear then
      FPressed := nil;
  finally
    FLock.Leave;
  end;
end;

{ TUnifiedCancellationGuard }

constructor TUnifiedCancellationGuard.Create(const AConfig: TEmergencyStopConfig;
  const AKeyProbe: TAsyncKeyStateProbe; const AExternalCheck: TFunc<Boolean>);
var
  LErr: string;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FConfig := AConfig;
  FHasValidConfig := SelfTestEmergencyStopConfig(FConfig, LErr);
  FKeyProbe := AKeyProbe;
  FExternalCheck := AExternalCheck;
  FModifierReleaser := TTrackedModifierReleaser.Create;
end;

destructor TUnifiedCancellationGuard.Destroy;
begin
  FModifierReleaser.Free;
  FKeyProbe := nil;
  FExternalCheck := nil;
  FLock.Free;
  inherited Destroy;
end;

function TUnifiedCancellationGuard.SelfTest(out AErr: string): Boolean;
begin
  FHasValidConfig := SelfTestEmergencyStopConfig(FConfig, AErr);
  Result := FHasValidConfig;
end;

procedure TUnifiedCancellationGuard.RequestCancel(const AReason: string);
begin
  FLock.Enter;
  try
    FCancelled := True;
    FCancelReason := AReason;
  finally
    FLock.Leave;
  end;
end;

procedure TUnifiedCancellationGuard.Reset;
begin
  FLock.Enter;
  try
    FCancelled := False;
    FCancelReason := '';
    FEmergencyTriggered := False;
  finally
    FLock.Leave;
  end;
end;

function TUnifiedCancellationGuard.IsCancelled(out AReason: string;
  out AIsEmergencyStop: Boolean): Boolean;
begin
  AReason := '';
  AIsEmergencyStop := False;
  FLock.Enter;
  try
    if FCancelled then
    begin
      AReason := FCancelReason;
      AIsEmergencyStop := FEmergencyTriggered;
      Exit(True);
    end;
  finally
    FLock.Leave;
  end;
  if FHasValidConfig and IsEmergencyStopComboDown(FConfig, FKeyProbe) then
  begin
    FLock.Enter;
    try
      FCancelled := True;
      FEmergencyTriggered := True;
      FCancelReason := 'emergency stop hotkey triggered';
      AReason := FCancelReason;
      AIsEmergencyStop := True;
    finally
      FLock.Leave;
    end;
    Exit(True);
  end;
  if Assigned(FExternalCheck) and FExternalCheck() then
  begin
    FLock.Enter;
    try
      FCancelled := True;
      FCancelReason := 'external cancellation requested';
      AReason := FCancelReason;
    finally
      FLock.Leave;
    end;
    Exit(True);
  end;
  Result := False;
end;

end.
