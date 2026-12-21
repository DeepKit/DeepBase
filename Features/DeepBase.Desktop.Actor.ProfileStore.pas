unit DeepBase.Desktop.Actor.ProfileStore;
{ ============================================================================
  DeepBase.Desktop.Actor.ProfileStore - DA M1 持久层（规格 §3.2/§3.3）：
  shared.db（宿主只写、Actor 只读 query_only）+ consumer.db（Actor 独占读写：
  高水位 / 时钟守卫 / 吊销 / commit_lock / circuit_breaker / audit）。
  装载顺序：SQL 列 vs profile.json 逐字段比对 → ManifestVerifier 验签 →
  文件哈希 → 吊销/水位/时钟守卫。FireDAC SQLite 唯一实现，经 DeepBasePersistence。
  ============================================================================ }

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.SyncObjs,
  System.JSON, System.Zip, System.IOUtils,
  FireDAC.Comp.Client, FireDAC.Phys.SQLite,
  DeepBase.Desktop.Actor.Types;

const
  DA_RUNTIME_ABI_MAJOR = 1;
  DA_RUNTIME_ABI_MINOR = 1;
  DA_PACK_MAX_FILES = 64;
  DA_PACK_MAX_FILE_BYTES = 2 * 1024 * 1024;
  DA_PACK_MAX_TOTAL_BYTES = 16 * 1024 * 1024;

type
  TGuiPackFile = record
    Name: string;
    Data: TBytes;
  end;

  TGuiProfileStore = class
  private
    FSharedPath: string;
    FConsumerPath: string;
    FTrustedKeys: TDictionary<string, string>;
    FLiveLock: TCriticalSection;
    FLiveLocks: TDictionary<string, string>;
    function OpenConn(const APath: string; AReadOnly: Boolean): TFDConnection;
    function NewQuery(AConn: TFDConnection): TFDQuery;
    function IsKeyRevokedInternal(const AKeyId: string): Boolean;
    function GetWatermarkInternal(const ASlotKey: string): Int64;
    function GetClockGuardInternal: TDateTime;
  public
    constructor Create(const ASharedDbPath, AConsumerDbPath: string);
    destructor Destroy; override;
    procedure AddTrustedKey(const AKeyId, APem: string);
    procedure EnsureSchemas;
    function LoadVerifiedProfile(const AProfileKey: string; ANowUtc: TDateTime;
      out ABundle: TGuiProfileBundle; out AVerdict: TGuiGateVerdict;
      out AMessage: string; AReadOnlyConsumer: Boolean = False): TGuiGateVerdict;
    function VerifyProfileReadOnly(const AProfileKey: string; ANowUtc: TDateTime;
      out ABundle: TGuiProfileBundle; out AMessage: string): TGuiGateVerdict;
    function InstallPack(const APackBytes: TBytes; out AMessage: string): TGuiGateVerdict;
    procedure DeleteProfileGeneration(const AProfileKey: string; AGeneration: Int64);
    { D5：清理过期缓存——被新代次取代的 gui_profiles_cache 行 + 超 TTL 的行，返回删除行数。 }
    function CleanupStaleArtifacts(ATtlDays: Integer = 30): Integer;
    procedure RevokeKey(const AKeyId, AReason: string; ANowUtc: TDateTime);
    procedure RevokeProfile(const AProfileKey: string; AUpToGeneration: Int64;
      const AReason: string; ANowUtc: TDateTime);
    function TryBeginCommit(const AActionId, AProfileKey, AControlKey: string;
      AGeneration: Int64; const AEnvHash: string; ANowUtc: TDateTime): Boolean;
    function MarkCommitConfirmed(const AActionId: string; ANowUtc: TDateTime): Boolean;
    function MarkCommitUncertain(const AActionId: string; ANowUtc: TDateTime): Boolean;
    function MarkCommitAborted(const AActionId, AReason: string; ANowUtc: TDateTime): Boolean;
    function ResolveUncertainCommit(const AActionId: string; AAborted: Boolean;
      const AOperatorId, ANote: string; ANowUtc: TDateTime): Boolean;
    function GetCommitState(const AActionId: string): string;
    procedure RecordAudit(const AActionId, AProfileKey, AControlKey,
      AGateResult, AEnvHash: string; ANowUtc: TDateTime);
    { 熔断分级（设计 §2 电路矩阵）：ATripThreshold=0 不熔断；=1 单次即熔断
      （gvPostMismatch/gvGuardRoiCorrupted）；=2 连续 2 次熔断
      （gvAnchorMismatch/gvAnchorAmbiguous/gvLayoutDrifted，成功经
      ClearConsecutiveFailures 清零）。非熔断码（gvWindowOccluded 等）传 0。 }
    procedure RecordGateFailure(const AProfileKey, AControlKey: string;
      AGeneration: Int64; ACircuitable: Boolean; ATripThreshold: Integer;
      ANowUtc: TDateTime);
    procedure ClearConsecutiveFailures(const AProfileKey, AControlKey: string;
      AGeneration: Int64);
    function IsCircuitOpen(const AProfileKey: string; AGeneration: Int64;
      const AControlKey: string; ANowUtc: TDateTime): Boolean;
    procedure ResetCircuit(const AProfileKey: string; AGeneration: Int64;
      const AControlKey: string);
    class function ValidatePackEntryName(const AName: string): Boolean;
    class function UnpackPack(const APackBytes: TBytes;
      out AFiles: TArray<TGuiPackFile>; out AMessage: string): Boolean;
    property ConsumerDbPath: string read FConsumerPath;
  end;

implementation

uses
  System.DateUtils, System.Math, System.StrUtils, System.NetEncoding,
  { FireDAC 静态工厂注册：缺 Stan.Def 时 TFDConnection.Connected 触发 'Object factory missing'
    (控制台程序表现为 TMonitor.Enter AV)；须显式拉入注册单元，勿依赖 dcl 包。 }
  FireDAC.Stan.Def, FireDAC.Stan.Error, FireDAC.Stan.ExprFuncs,
  FireDAC.Stan.Param, FireDAC.DatS,
  FireDAC.Phys.SQLiteDef,
  DeepBase.Manifest.Verifier, DeepBase.Gate.Verdict, DeepBase.Crypto.Hash;

const
  { WO-20261216-DA-003 D1：shared 库按 §3.1 gui_profiles_cache 实表结构（与 DeepUiMap.Packager 直写零适配）。 }
  SQL_SHARED_SCHEMA =
    'CREATE TABLE IF NOT EXISTS gui_profiles_cache (' +
    'slot_key TEXT NOT NULL, profile_key TEXT NOT NULL, app_id TEXT NOT NULL,' +
    'app_version_min TEXT NOT NULL, app_version_max TEXT NOT NULL,' +
    'os_major INTEGER NOT NULL DEFAULT 10, version TEXT NOT NULL,' +
    'generation INTEGER NOT NULL CHECK (generation > 0),' +
    'locator_strategy TEXT NOT NULL CHECK (locator_strategy IN (''uia'',''web_dom'',''visual_map'')),' +
    'process_exe_name TEXT NOT NULL, window_class TEXT NOT NULL,' +
    'dpi_scale_pct INTEGER NOT NULL CHECK (dpi_scale_pct >= 0),' +
    'expected_w INTEGER NOT NULL CHECK (expected_w >= 0), expected_h INTEGER NOT NULL CHECK (expected_h >= 0),' +
    'trust_tier TEXT NOT NULL CHECK (trust_tier IN (''local_dev'',''prod'')),' +
    'promotion_stage TEXT NOT NULL CHECK (promotion_stage IN (''local_approved'',''canary'',''prod'',''revoked'')),' +
    'calibrator_id TEXT NOT NULL, approver_id TEXT NOT NULL, signing_key_id TEXT NOT NULL,' +
    'manifest_bytes BLOB NOT NULL, profile_bytes BLOB NOT NULL, templates_blob BLOB,' +
    'installed_at_utc TEXT NOT NULL, PRIMARY KEY (slot_key, generation),' +
    'CHECK ((trust_tier = ''local_dev'' AND promotion_stage = ''local_approved'') OR (trust_tier = ''prod'' AND promotion_stage IN (''canary'',''prod'',''revoked'') AND approver_id <> calibrator_id)))' +
    ';CREATE INDEX IF NOT EXISTS idx_gui_profiles_lookup ON gui_profiles_cache (profile_key, os_major, dpi_scale_pct, generation DESC)' +
    ';CREATE TABLE IF NOT EXISTS gui_revocation_snapshots (' +
    'snapshot_id INTEGER PRIMARY KEY AUTOINCREMENT, snapshot_gen INTEGER NOT NULL UNIQUE,' +
    'signed_payload_bytes BLOB NOT NULL, installed_at_utc TEXT NOT NULL)';
  SQL_CONSUMER_SCHEMA =
    'CREATE TABLE IF NOT EXISTS gui_consumer_watermarks (' +
    'slot_key TEXT PRIMARY KEY, max_accepted_gen INTEGER NOT NULL CHECK (max_accepted_gen > 0), updated_at_utc TEXT NOT NULL);' +
    'CREATE TABLE IF NOT EXISTS gui_consumer_clock_guard (' +
    'singleton_id INTEGER PRIMARY KEY CHECK (singleton_id = 1), max_trusted_issued_utc TEXT NOT NULL, updated_at_utc TEXT NOT NULL);' +
    'CREATE TABLE IF NOT EXISTS gui_consumer_revoked_keys (' +
    'signing_key_id TEXT PRIMARY KEY, reason TEXT NOT NULL, revoked_at_utc TEXT NOT NULL);' +
    'CREATE TABLE IF NOT EXISTS gui_consumer_revoked_profiles (' +
    'profile_key TEXT PRIMARY KEY, revoke_up_to_gen INTEGER NOT NULL CHECK (revoke_up_to_gen > 0), reason TEXT NOT NULL, updated_at_utc TEXT NOT NULL);' +
    'CREATE TABLE IF NOT EXISTS gui_actor_audit_log (' +
    'audit_id TEXT PRIMARY KEY, action_id TEXT NOT NULL, profile_key TEXT NOT NULL,' +
    'generation INTEGER NOT NULL, control_key TEXT NOT NULL,' +
    'risk_level TEXT NOT NULL CHECK (risk_level IN (''read'',''write'',''commit'',''destructive'')),' +
    'verdict TEXT NOT NULL, drift_dx INTEGER NOT NULL DEFAULT 0, drift_dy INTEGER NOT NULL DEFAULT 0,' +
    'elapsed_ms INTEGER NOT NULL DEFAULT 0, evidence_blob_enc BLOB, created_at_utc TEXT NOT NULL);' +
    'CREATE TABLE IF NOT EXISTS gui_commit_locks (' +
    'action_id TEXT PRIMARY KEY, profile_key TEXT NOT NULL, generation INTEGER NOT NULL,' +
    'control_key TEXT NOT NULL,' +
    'commit_state TEXT NOT NULL CHECK (commit_state IN (''in_flight'',''confirmed'',''uncertain'',''aborted'')),' +
    'operator_note TEXT NOT NULL DEFAULT '''', created_at_utc TEXT NOT NULL, updated_at_utc TEXT NOT NULL);' +
    'CREATE TABLE IF NOT EXISTS gui_actor_circuits (' +
    'profile_key TEXT NOT NULL, generation INTEGER NOT NULL,' +
    'consecutive_failures INTEGER NOT NULL DEFAULT 0, is_open INTEGER NOT NULL DEFAULT 0 CHECK (is_open IN (0, 1)),' +
    'trip_reason TEXT NOT NULL DEFAULT '''', tripped_at_utc TEXT,' +
    'reset_by TEXT NOT NULL DEFAULT '''', reset_at_utc TEXT,' +
    'PRIMARY KEY(profile_key, generation));' +
    'CREATE TABLE IF NOT EXISTS gate_failures (' +
    'profile_key TEXT, control_key TEXT, generation INTEGER, circuitable INTEGER, failed_at TEXT);' +
    'CREATE TABLE IF NOT EXISTS gui_calibration_revocations (' +
    'db_instance_guid TEXT NOT NULL, lease_id TEXT NOT NULL, scope_key TEXT NOT NULL,' +
    'revoked_up_to_rev INTEGER NOT NULL, reason TEXT NOT NULL, created_at_utc TEXT NOT NULL,' +
    'PRIMARY KEY (db_instance_guid, lease_id, revoked_up_to_rev))';

function InvariantSettings: TFormatSettings;
begin
  Result := TFormatSettings.Create;
  Result.DateSeparator := '-';
  Result.TimeSeparator := ':';
  Result.ShortDateFormat := 'yyyy-mm-dd';
  Result.ShortTimeFormat := 'hh:nn:ss';
  Result.DecimalSeparator := '.';
end;

function UtcToText(AUtc: TDateTime): string;
begin
  Result := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', AUtc, InvariantSettings) + 'Z';
end;

function TextToUtc(const AText: string; ADefault: TDateTime): TDateTime;
var
  S: string;
begin
  Result := ADefault;
  S := Trim(AText);
  if S = '' then Exit;
  if S.EndsWith('Z') then
    S := Copy(S, 1, Length(S) - 1);
  S := StringReplace(S, 'T', ' ', []);
  if not TryStrToDateTime(S, Result, InvariantSettings) then
    Result := ADefault;
end;

function ParseJsonObject(const AJson: string): TJSONObject;
var
  LValue: TJSONValue;
begin
  Result := nil;
  LValue := TJSONObject.ParseJSONValue(AJson);
  if LValue is TJSONObject then
    Result := TJSONObject(LValue)
  else
    LValue.Free;
end;

function PeekStr(AObj: TJSONObject; const AName: string): string;
var
  LValue: TJSONValue;
begin
  Result := '';
  if AObj = nil then Exit;
  LValue := AObj.GetValue(AName);
  if LValue is TJSONString then
    Result := TJSONString(LValue).Value;
end;

function PeekInt64(AObj: TJSONObject; const AName: string; ADefault: Int64): Int64;
var
  LValue: TJSONValue;
begin
  Result := ADefault;
  if AObj = nil then Exit;
  LValue := AObj.GetValue(AName);
  if LValue is TJSONNumber then
    Result := TJSONNumber(LValue).AsInt64;
end;

{ TGuiProfileStore }

constructor TGuiProfileStore.Create(const ASharedDbPath, AConsumerDbPath: string);
begin
  inherited Create;
  FSharedPath := ASharedDbPath;
  FConsumerPath := AConsumerDbPath;
  FTrustedKeys := TDictionary<string, string>.Create;
  FLiveLock := TCriticalSection.Create;
  FLiveLocks := TDictionary<string, string>.Create;
end;

destructor TGuiProfileStore.Destroy;
begin
  FLiveLocks.Free;
  FLiveLock.Free;
  FTrustedKeys.Free;
  inherited;
end;

procedure TGuiProfileStore.AddTrustedKey(const AKeyId, APem: string);
begin
  FTrustedKeys.AddOrSetValue(AKeyId, APem);
end;

function TGuiProfileStore.OpenConn(const APath: string; AReadOnly: Boolean): TFDConnection;
var
  LLink: TFDPhysSQLiteDriverLink;
  LQuery: TFDQuery;
  LF: THandle;
  LHdr: array[0..19] of Byte;
begin
  if AReadOnly and (not TFile.Exists(APath)) then
    Exit(nil);
  Result := TFDConnection.Create(nil);
  LLink := TFDPhysSQLiteDriverLink.Create(Result);
  LLink.DriverID := 'SQLite';
  Result.DriverName := 'SQLite';
  Result.Params.Database := APath;
  Result.Params.Add('Synchronous=Full');
  Result.Params.Add('LockingMode=Normal');
  Result.Params.Add('BusyTimeout=1500');
  if AReadOnly then
  begin
    Result.Params.Add('OpenMode=ReadOnly');
    LF := FileOpen(APath, fmOpenRead or fmShareDenyNone);
    if LF <> THandle(-1) then
    try
      if (FileRead(LF, LHdr, 20) = 20) and (LHdr[18] = 2) then
        Result.Params.Add('JournalMode=WAL');
    finally
      FileClose(LF);
    end;
  end
  else
  begin
    Result.Params.Add('OpenMode=CreateUTF8');
    if SameText(APath, FConsumerPath) then
      Result.Params.Add('JournalMode=WAL');
  end;
  Result.Connected := True;
  if AReadOnly then
  begin
    LQuery := NewQuery(Result);
    try
      LQuery.SQL.Text := 'PRAGMA query_only=ON';
      LQuery.ExecSQL;
    finally
      LQuery.Free;
    end;
  end;
end;

function TGuiProfileStore.NewQuery(AConn: TFDConnection): TFDQuery;
begin
  Result := TFDQuery.Create(nil);
  Result.Connection := AConn;
end;

procedure TGuiProfileStore.EnsureSchemas;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FSharedPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := SQL_SHARED_SCHEMA;
      LQuery.ExecSQL;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := SQL_CONSUMER_SCHEMA;
      LQuery.ExecSQL;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

class function TGuiProfileStore.ValidatePackEntryName(const AName: string): Boolean;
var
  LNormalized: string;
  LDrivePos: Integer;
begin
  // Zip-Slip 硬防线：仅相对 POSIX 路径，禁绝对路径/盘符/反斜杠/'..' 段。
  Result := False;
  if AName = '' then Exit;
  if AName[1] = '/' then Exit;
  if ContainsText(AName, '\') then Exit;
  if ContainsText(AName, ':') then Exit;
  LDrivePos := Pos('..', AName);
  if LDrivePos > 0 then
    Exit; // 任意 '..' 出现即拒绝（模板名无此合法用途）
  LNormalized := AName;
  if LNormalized.StartsWith('./') then
    LNormalized := Copy(LNormalized, 3, Length(LNormalized));
  if (LNormalized = '') or (LNormalized[1] = '/') then Exit;
  Result := True;
end;

class function TGuiProfileStore.UnpackPack(const APackBytes: TBytes;
  out AFiles: TArray<TGuiPackFile>; out AMessage: string): Boolean;
var
  LZip: TZipFile;
  LStream: TMemoryStream;
  I: Integer;
  LTotal: Int64;
  LName: string;
begin
  Result := False;
  AFiles := nil;
  AMessage := '';
  if Length(APackBytes) = 0 then
  begin
    AMessage := 'empty pack';
    Exit;
  end;
  LStream := TMemoryStream.Create;
  LZip := TZipFile.Create;
  try
    LStream.WriteBuffer(APackBytes, Length(APackBytes));
    LStream.Position := 0;
    try
      LZip.Open(LStream, zmRead);
    except
      on E: Exception do
      begin
        AMessage := 'zip open failed: ' + E.Message;
        Exit;
      end;
    end;
    if LZip.FileCount > DA_PACK_MAX_FILES then
    begin
      AMessage := 'pack file count exceeds limit';
      Exit;
    end;
    LTotal := 0;
    SetLength(AFiles, LZip.FileCount);
    for I := 0 to LZip.FileCount - 1 do
    begin
      LName := LZip.FileNames[I];
      if not ValidatePackEntryName(LName) then
      begin
        AMessage := 'zip-slip rejected entry: ' + LName;
        Exit;
      end;
      if LZip.FileInfo[I].UncompressedSize64 > DA_PACK_MAX_FILE_BYTES then
      begin
        AMessage := 'pack entry too large: ' + LName;
        Exit;
      end;
      LTotal := LTotal + Int64(LZip.FileInfo[I].UncompressedSize64);
      if LTotal > DA_PACK_MAX_TOTAL_BYTES then
      begin
        AMessage := 'pack total size exceeds limit';
        Exit;
      end;
      AFiles[I].Name := LName;
      LZip.Read(I, AFiles[I].Data);
    end;
  finally
    LZip.Free;
    LStream.Free;
  end;
  Result := True;
end;

function TGuiProfileStore.InstallPack(const APackBytes: TBytes;
  out AMessage: string): TGuiGateVerdict;
var
  LFiles: TArray<TGuiPackFile>;
  LManifestJson, LProfileJson: string;
  LManifest, LProfile: TJSONObject;
  LTemplates: TDictionary<string, TBytes>;
  LFile: TGuiPackFile;
  LBundle: TGuiProfileBundle;
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LBlobStream: TMemoryStream;
  LManifestStream, LPackStream: TMemoryStream;
  LJsonBytes: TBytes;
  LManifestFileBytes: TBytes;
  LInstalledAt: string;
begin
  Result := gvSignatureInvalid;
  AMessage := '';
  LBlobStream := nil;
  LManifestStream := nil;
  LPackStream := nil;
  LManifestFileBytes := nil;
  if not UnpackPack(APackBytes, LFiles, AMessage) then Exit;
  LManifestJson := '';
  LProfileJson := '';
  LTemplates := TDictionary<string, TBytes>.Create;
  try
    for LFile in LFiles do
      if LFile.Name = 'manifest.json' then
      begin
        LManifestFileBytes := LFile.Data;
        LManifestJson := TEncoding.UTF8.GetString(LFile.Data);
      end
      else if LFile.Name = 'profile.json' then
        LProfileJson := TEncoding.UTF8.GetString(LFile.Data)
      else
        LTemplates.Add(LFile.Name, LFile.Data);
    if (LManifestJson = '') or (LProfileJson = '') then
    begin
      AMessage := 'pack missing manifest.json/profile.json';
      Exit;
    end;
    LManifest := ParseJsonObject(LManifestJson);
    if LManifest = nil then
    begin
      AMessage := 'manifest parse failed';
      Exit;
    end;
    try
      LProfile := ParseJsonObject(LProfileJson);
      if LProfile = nil then
      begin
        AMessage := 'profile parse failed';
        Exit;
      end;
      try
        LBundle := BundleFromJsonObject(LProfile);
      finally
        LProfile.Free;
      end;
    finally
      LManifest.Free;
    end;
    if (LBundle.CalibratorId <> '') and (LBundle.CalibratorId = LBundle.ApproverId) then
    begin
      Result := gvTrustTierRejected;
      AMessage := 'calibrator_id equals approver_id';
      Exit;
    end;
    if (LBundle.TrustTier = gttProd) and (Trim(LBundle.ApproverId) = '') then
    begin
      Result := gvTrustTierRejected;
      AMessage := 'prod profile approver_id empty';
      Exit;
    end;
    if (LBundle.TrustTier = gttProd) and (Trim(LBundle.CalibratorId) = '') then
    begin
      Result := gvTrustTierRejected;
      AMessage := 'prod profile calibrator_id empty';
      Exit;
    end;
    { D1：信任层/阶段组合与 shared 库 CHECK 同源，安装前先行拒绝
      （避免 CHECK 失败被误报为代次不可变）。 }
    if (LBundle.TrustTier = gttLocalDev) and
       (LBundle.PromotionStage <> gpsLocalApproved) then
    begin
      Result := gvTrustTierRejected;
      AMessage := 'local_dev profile requires promotion_stage=local_approved';
      Exit;
    end;
    if (LBundle.TrustTier = gttProd) and
       not (LBundle.PromotionStage in [gpsCanary, gpsProd, gpsRevoked]) then
    begin
      Result := gvTrustTierRejected;
      AMessage := 'prod profile promotion_stage invalid';
      Exit;
    end;
    {$IFNDEF ALLOW_LOCAL_DEV_KEY}
    if LBundle.TrustTier = gttLocalDev then
    begin
      Result := gvTrustTierRejected;
      AMessage := 'local_dev profile refused in production build';
      Exit;
    end;
    {$ENDIF}
    { D1：templates_blob 存原始 .dbguipack ZIP 字节（LoadVerifiedProfile 以 TZipFile 解包），不再转 Base64 JSON。 }
    LInstalledAt := UtcToText(TTimeZone.Local.ToUniversalTime(Now));
    LConn := OpenConn(FSharedPath, False);
    try
      LQuery := NewQuery(LConn);
      try
        LQuery.SQL.Text :=
          'INSERT INTO gui_profiles_cache (slot_key, profile_key, app_id,' +
          'app_version_min, app_version_max, os_major, version, generation,' +
          'locator_strategy, process_exe_name, window_class, dpi_scale_pct,' +
          'expected_w, expected_h, trust_tier, promotion_stage, calibrator_id,' +
          'approver_id, signing_key_id, manifest_bytes, profile_bytes,' +
          'templates_blob, installed_at_utc) VALUES ' +
          '(:slot,:pk,:appid,:avmin,:avmax,:os,:ver,:gen,:loc,:exe,:wcls,:dpi,' +
          ':ew,:eh,:tier,:stage,:cal,:appr,:key,:manifest,:bytes,:templates,:installed)';
        LQuery.ParamByName('pk').AsString := LBundle.ProfileKey;
        LQuery.ParamByName('slot').AsString := LBundle.SlotKey;
        LQuery.ParamByName('gen').AsLargeInt := LBundle.Generation;
        LJsonBytes := TEncoding.UTF8.GetBytes(LProfileJson);
        LBlobStream := TMemoryStream.Create;
        LBlobStream.WriteBuffer(LJsonBytes, Length(LJsonBytes));
        LBlobStream.Position := 0;
        LQuery.ParamByName('bytes').AsStream := LBlobStream;
        LBlobStream := nil; // 所有权已转移给 FDParam, Query 释放时由 FireDAC 释放流
        LManifestStream := TMemoryStream.Create;
        LManifestStream.WriteBuffer(LManifestFileBytes, Length(LManifestFileBytes));
        LManifestStream.Position := 0;
        LQuery.ParamByName('manifest').AsStream := LManifestStream;
        LManifestStream := nil;
        LPackStream := TMemoryStream.Create;
        LPackStream.WriteBuffer(APackBytes, Length(APackBytes));
        LPackStream.Position := 0;
        LQuery.ParamByName('templates').AsStream := LPackStream;
        LPackStream := nil;
        LQuery.ParamByName('appid').AsString := LBundle.AppId;
        LQuery.ParamByName('avmin').AsString := LBundle.AppVersionMin;
        LQuery.ParamByName('avmax').AsString := LBundle.AppVersionMax;
        LQuery.ParamByName('os').AsInteger := LBundle.OsMajor;
        LQuery.ParamByName('ver').AsString := LBundle.Version;
        LQuery.ParamByName('loc').AsString := GuiLocatorKindToStr(LBundle.LocatorStrategy);
        LQuery.ParamByName('exe').AsString := LBundle.ProcessExeName;
        LQuery.ParamByName('wcls').AsString := LBundle.WindowClass;
        LQuery.ParamByName('dpi').AsInteger := LBundle.DpiScalePct;
        LQuery.ParamByName('ew').AsInteger := LBundle.ExpectedW;
        LQuery.ParamByName('eh').AsInteger := LBundle.ExpectedH;
        LQuery.ParamByName('tier').AsString := GuiTrustTierToStr(LBundle.TrustTier);
        LQuery.ParamByName('stage').AsString := GuiPromotionStageToStr(LBundle.PromotionStage);
        LQuery.ParamByName('cal').AsString := LBundle.CalibratorId;
        LQuery.ParamByName('appr').AsString := LBundle.ApproverId;
        LQuery.ParamByName('key').AsString := LBundle.SigningKeyId;
        LQuery.ParamByName('installed').AsString := LInstalledAt;
        try
          LQuery.ExecSQL;
        except
          on E: Exception do
          begin
            AMessage := 'generation already installed (immutable) ' +
              LBundle.ProfileKey + '#' + IntToStr(LBundle.Generation) +
              ': ' + E.Message;
            Exit(gvGenerationRollback);
          end;
        end;
      finally
        LQuery.Free;
        LBlobStream.Free; // 未成功转移所有权时为已建流的兜底释放(nil 安全)
        LManifestStream.Free;
        LPackStream.Free;
      end;
    finally
      LConn.Free;
    end;
  finally
    LTemplates.Free;
  end;
  Result := gvOk;
end;

function TGuiProfileStore.CleanupStaleArtifacts(ATtlDays: Integer): Integer;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LCutoff: string;
begin
  Result := 0;
  if ATtlDays < 0 then
    ATtlDays := 0;
  LCutoff := UtcToText(TTimeZone.Local.ToUniversalTime(Now) - ATtlDays);
  LConn := OpenConn(FSharedPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      { 被同 profile_key 更高代次取代的行（LoadVerifiedProfile 只取最新代，旧行仅占盘）。 }
      LQuery.SQL.Text :=
        'DELETE FROM gui_profiles_cache WHERE generation < ' +
        '(SELECT MAX(c2.generation) FROM gui_profiles_cache c2 ' +
        'WHERE c2.profile_key = gui_profiles_cache.profile_key)';
      LQuery.ExecSQL;
      if LQuery.RowsAffected > 0 then
        Inc(Result, LQuery.RowsAffected);
      { 超 TTL 的行（ISO 文本可排序比较）。 }
      LQuery.SQL.Text :=
        'DELETE FROM gui_profiles_cache WHERE installed_at_utc < :cutoff';
      LQuery.ParamByName('cutoff').AsString := LCutoff;
      LQuery.ExecSQL;
      if LQuery.RowsAffected > 0 then
        Inc(Result, LQuery.RowsAffected);
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

procedure TGuiProfileStore.DeleteProfileGeneration(const AProfileKey: string;
  AGeneration: Int64);
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FSharedPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'DELETE FROM gui_profiles_cache WHERE profile_key=:pk AND generation=:gen';
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('gen').AsLargeInt := AGeneration;
      LQuery.ExecSQL;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

function TGuiProfileStore.IsKeyRevokedInternal(const AKeyId: string): Boolean;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FConsumerPath, True);
  if LConn = nil then Exit(False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'SELECT 1 FROM gui_consumer_revoked_keys WHERE signing_key_id=:k';
      LQuery.ParamByName('k').AsString := AKeyId;
      LQuery.Open;
      Result := not LQuery.Eof;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

function TGuiProfileStore.GetWatermarkInternal(const ASlotKey: string): Int64;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  Result := 0;
  LConn := OpenConn(FConsumerPath, True);
  if LConn = nil then Exit;
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'SELECT max_accepted_gen FROM gui_consumer_watermarks WHERE slot_key=:s';
      LQuery.ParamByName('s').AsString := ASlotKey;
      LQuery.Open;
      if not LQuery.Eof then
        Result := LQuery.Fields[0].AsLargeInt;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

function TGuiProfileStore.GetClockGuardInternal: TDateTime;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  Result := 0;
  LConn := OpenConn(FConsumerPath, True);
  if LConn = nil then Exit;
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'SELECT max_trusted_issued_utc FROM gui_consumer_clock_guard WHERE singleton_id=1';
      LQuery.Open;
      if not LQuery.Eof then
        Result := TextToUtc(LQuery.Fields[0].AsString, 0);
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

function TGuiProfileStore.LoadVerifiedProfile(const AProfileKey: string;
  ANowUtc: TDateTime; out ABundle: TGuiProfileBundle;
  out AVerdict: TGuiGateVerdict; out AMessage: string;
  AReadOnlyConsumer: Boolean): TGuiGateVerdict;

  function Reject(const AV: TGuiGateVerdict; const AMsg: string): TGuiGateVerdict;
  begin
    FreeAndNil(ABundle.Templates);
    AVerdict := AV;
    AMessage := AMsg;
    Result := AV;
  end;

var
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LProfileBytes: TBytes;
  LManifestBytes, LPackBytes: TBytes;
  LManifestJson: string;
  LSql: TStringList;
  LZip: TZipFile;
  LZipStream: TMemoryStream;
  LEntryName: string;
  LEntryData: TBytes;
  LControlsArr: TJSONArray;
  LRiskText: string;
  LManifest, LProfile, LFilesArr: TJSONObject;
  LFilesValue: TJSONValue;
  LFilesArray: TJSONArray;
  I: Integer;
  LMeta: TManifestMetadata;
  LVerifier: TManifestVerifier;
  LPair: TPair<string, string>;
  LGeneration: Int64;
  LSigningKeyId, LSlotKey, LBand: string;
  LHasProfileFile: Boolean;
  LTemplates: TDictionary<string, TBytes>;
  LExpectedHash, LActualHash, LPath: string;
  LClockGuard: TDateTime;
  LManAbiMajor, LManAbiMinor: Int64;
  LBPair: TPair<string, TBytes>;
  LConn2: TFDConnection;
  LQuery2: TFDQuery;
begin
  AVerdict := gvSignatureInvalid;
  AMessage := '';
  FillChar(ABundle, SizeOf(ABundle), 0);
  LConn := OpenConn(FSharedPath, True);
  if LConn = nil then
    Exit(Reject(gvNoMatchingProfile, 'shared db missing'));
  LSql := TStringList.Create;
  LTemplates := TDictionary<string, TBytes>.Create;
  try
    LQuery := NewQuery(LConn);
    try
      { D1：按 §3.1 gui_profiles_cache 列读取；切片字段完整性由已验签 profile.json 承载。 }
      LQuery.SQL.Text :=
        'SELECT profile_key, slot_key, generation, profile_bytes, manifest_bytes,' +
        'templates_blob, locator_strategy, trust_tier, signing_key_id, installed_at_utc,' +
        'app_id, app_version_min, app_version_max, os_major, version,' +
        'dpi_scale_pct, expected_w, expected_h, window_class, process_exe_name,' +
        'promotion_stage, calibrator_id, approver_id' +
        ' FROM gui_profiles_cache WHERE profile_key=:pk' +
        ' ORDER BY generation DESC LIMIT 1';
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.Open;
      if LQuery.Eof then
        Exit(Reject(gvNoMatchingProfile, 'no profile row for key'));
      LSql.Add(LQuery.FieldByName('profile_key').AsString);       // [0]
      LSql.Add(LQuery.FieldByName('slot_key').AsString);          // [1]
      LSql.Add(IntToStr(LQuery.FieldByName('generation').AsLargeInt)); // [2]
      LSql.Add(LQuery.FieldByName('locator_strategy').AsString);  // [3]
      LSql.Add(LQuery.FieldByName('trust_tier').AsString);        // [4]
      LSql.Add(LQuery.FieldByName('signing_key_id').AsString);    // [5]
      LSql.Add(LQuery.FieldByName('app_id').AsString);             // [6]
      LSql.Add(LQuery.FieldByName('app_version_min').AsString);    // [7]
      LSql.Add(LQuery.FieldByName('app_version_max').AsString);    // [8]
      LSql.Add(IntToStr(LQuery.FieldByName('os_major').AsLargeInt)); // [9]
      LSql.Add(LQuery.FieldByName('version').AsString);            // [10]
      LSql.Add(IntToStr(LQuery.FieldByName('dpi_scale_pct').AsLargeInt)); // [11]
      LSql.Add(IntToStr(LQuery.FieldByName('expected_w').AsLargeInt));    // [12]
      LSql.Add(IntToStr(LQuery.FieldByName('expected_h').AsLargeInt));    // [13]
      LSql.Add(LQuery.FieldByName('window_class').AsString);       // [14]
      LSql.Add(LQuery.FieldByName('process_exe_name').AsString);   // [15]
      LSql.Add(LQuery.FieldByName('promotion_stage').AsString);    // [16]
      LSql.Add(LQuery.FieldByName('calibrator_id').AsString);      // [17]
      LSql.Add(LQuery.FieldByName('approver_id').AsString);        // [18]
      LProfileBytes := LQuery.FieldByName('profile_bytes').AsBytes;
      LManifestBytes := LQuery.FieldByName('manifest_bytes').AsBytes;
      LPackBytes := LQuery.FieldByName('templates_blob').AsBytes;
      LManifestJson := TEncoding.UTF8.GetString(LManifestBytes);
    finally
      LQuery.Free;
    end;
    LManifest := ParseJsonObject(LManifestJson);
    if LManifest = nil then
      Exit(Reject(gvSignatureInvalid, 'manifest parse failed'));
    try
      LProfile := ParseJsonObject(TEncoding.UTF8.GetString(LProfileBytes));
      if LProfile = nil then
        Exit(Reject(gvSignatureInvalid, 'profile parse failed'));
      try
        LGeneration := PeekInt64(LManifest, 'generation', PeekInt64(LProfile, 'generation', 0));
        LSigningKeyId := PeekStr(LManifest, 'signing_key_id');
        LBand := PeekStr(LProfile, 'app_ver_band');
        if LBand = '' then LBand := '*';
        LSlotKey := ComputeSlotKey(AProfileKey, LBand,
          Integer(PeekInt64(LProfile, 'dpi_scale_pct', 0)),
          Integer(PeekInt64(LProfile, 'expected_w', 0)),
          Integer(PeekInt64(LProfile, 'expected_h', 0)));
        // 时钟守卫（300s 容差）：now < max_trusted - 300s 视为时钟回拨
        LClockGuard := GetClockGuardInternal;
        if (LClockGuard > 0) and (ANowUtc < LClockGuard - (300 / 86400)) then
          Exit(Reject(gvClockRollbackDetected, 'system clock moved backwards beyond tolerance'));
        // 信任层：local_dev 仅开发构建可装载，生产构建一律拒绝
        {$IFNDEF ALLOW_LOCAL_DEV_KEY}
        if PeekStr(LProfile, 'trust_tier') = 'local_dev' then
          Exit(Reject(gvTrustTierRejected, 'local_dev profile refused in production build'));
        {$ENDIF}
        if PeekStr(LProfile, 'promotion_stage') = 'revoked' then
          Exit(Reject(gvProfileRevoked, 'profile promotion_stage=revoked'));
        { D11：prod 画像双查——approver_id 空、calibrator_id 空、或两者相同
          （自审自批）→ 信任层拒绝；安装期同样校验（见 InstallPack）。 }
        if PeekStr(LProfile, 'trust_tier') = 'prod' then
        begin
          if Trim(PeekStr(LProfile, 'approver_id')) = '' then
            Exit(Reject(gvTrustTierRejected, 'prod profile approver_id empty'));
          if Trim(PeekStr(LProfile, 'calibrator_id')) = '' then
            Exit(Reject(gvTrustTierRejected, 'prod profile calibrator_id empty'));
          if PeekStr(LProfile, 'calibrator_id') = PeekStr(LProfile, 'approver_id') then
            Exit(Reject(gvTrustTierRejected, 'prod profile calibrator = approver'));
        end;
        // 吊销：签名私钥 / 图纸版本
        if IsKeyRevokedInternal(LSigningKeyId) then
          Exit(Reject(gvKeyRevoked, 'signing key revoked: ' + LSigningKeyId));
        LConn2 := OpenConn(FConsumerPath, True);
        if LConn2 <> nil then
        try
          LQuery2 := NewQuery(LConn2);
          try
            LQuery2.SQL.Text := 'SELECT revoke_up_to_gen FROM gui_consumer_revoked_profiles WHERE profile_key=:pk';
            LQuery2.ParamByName('pk').AsString := AProfileKey;
            LQuery2.Open;
            if not LQuery2.Eof then
            begin
              if LGeneration <= LQuery2.Fields[0].AsLargeInt then
                Exit(Reject(gvProfileRevoked, 'profile generation revoked'));
            end;
          finally
            LQuery2.Free;
          end;
        finally
          LConn2.Free;
        end;
        // 代际高水位防回滚（同 slot_key）
        if LGeneration < GetWatermarkInternal(LSlotKey) then
          Exit(Reject(gvGenerationRollback, 'generation below accepted watermark'));
        // 过期（peek 映射精确裁决码；签名本身随后校核）
        if PeekStr(LManifest, 'expires_at') <> '' then
          if ANowUtc > TextToUtc(PeekStr(LManifest, 'expires_at'), 0) then
            Exit(Reject(gvProfileExpired, 'manifest expired'));
        // 验签（ManifestVerifier：JCS + RSA-SHA256 + 代际单调 + 未过期）
        if FTrustedKeys.Count = 0 then
          Exit(Reject(gvSignatureInvalid, 'no trusted signing keys configured'));
        LVerifier := TManifestVerifier.Create;
        try
          for LPair in FTrustedKeys do
            LVerifier.AddTrustedKey(LPair.Key, LPair.Value);
          if not LVerifier.VerifyManifest(LManifestJson, LGeneration, ANowUtc, LMeta).IsApproved then
            Exit(Reject(gvSignatureInvalid, 'manifest verification failed: ' + LVerifier.LastError));
        finally
          LVerifier.Free;
        end;
        // 模板解包（D1：templates_blob 为原始 .dbguipack ZIP，逐条目校验名与上限后载入）
        if Length(LPackBytes) = 0 then
          Exit(Reject(gvSignatureInvalid, 'templates_blob empty'));
        LZipStream := TMemoryStream.Create;
        LZip := TZipFile.Create;
        try
          LZipStream.WriteBuffer(LPackBytes, Length(LPackBytes));
          LZipStream.Position := 0;
          try
            LZip.Open(LZipStream, zmRead);
          except
            on E: Exception do
              Exit(Reject(gvSignatureInvalid, 'templates_blob zip open failed: ' + E.Message));
          end;
          if LZip.FileCount > DA_PACK_MAX_FILES then
            Exit(Reject(gvSignatureInvalid, 'templates_blob file count exceeds limit'));
          for I := 0 to LZip.FileCount - 1 do
          begin
            LEntryName := LZip.FileNames[I];
            if not ValidatePackEntryName(LEntryName) then
              Exit(Reject(gvSignatureInvalid, 'templates_blob zip-slip entry: ' + LEntryName));
            if LZip.FileInfo[I].UncompressedSize64 > DA_PACK_MAX_FILE_BYTES then
              Exit(Reject(gvSignatureInvalid, 'templates_blob entry too large: ' + LEntryName));
            LZip.Read(I, LEntryData);
            LTemplates.Add(LEntryName, LEntryData);
          end;
        finally
          LZip.Free;
          LZipStream.Free;
        end;
        // 文件哈希全量校核（manifest files[] ↔ profile_bytes/templates）
        LFilesValue := LManifest.GetValue('files');
        if not (LFilesValue is TJSONArray) then
          Exit(Reject(gvSignatureInvalid, 'manifest files missing'));
        LFilesArray := TJSONArray(LFilesValue);
        { D11：files[] 必含 profile.json（图纸哈希锚点），缺失即签名无效。 }
        LHasProfileFile := False;
        for I := 0 to LFilesArray.Count - 1 do
        begin
          if not (LFilesArray.Items[I] is TJSONObject) then
            Exit(Reject(gvSignatureInvalid, 'manifest files entry invalid'));
          LFilesArr := TJSONObject(LFilesArray.Items[I]);
          LPath := PeekStr(LFilesArr, 'path');
          LExpectedHash := LowerCase(PeekStr(LFilesArr, 'sha256'));
          if LPath = 'profile.json' then
          begin
            LHasProfileFile := True;
            LActualHash := LowerCase(THashUtils.HashToHex(LProfileBytes));
          end
          else if LTemplates.ContainsKey(LPath) then
            LActualHash := LowerCase(THashUtils.HashToHex(LTemplates[LPath]))
          else
            Exit(Reject(gvSignatureInvalid, 'manifest file missing in pack: ' + LPath));
          if LActualHash <> LExpectedHash then
            Exit(Reject(gvSignatureInvalid, 'file hash mismatch: ' + LPath));
        end;
        if not LHasProfileFile then
          Exit(Reject(gvSignatureInvalid, 'manifest files missing profile.json'));
        // SQL 列 vs profile.json 逐字段比对（D1 切片后仅比对缓存列，余字段由已验签字节承载）
        ABundle := BundleFromJsonObject(LProfile);
        ABundle.ProfileSha256 := LowerCase(THashUtils.HashToHex(LProfileBytes));
        if (ABundle.ProfileKey <> LSql[0])
          or (ABundle.Generation <> StrToInt64Def(LSql[2], 0))
          or (ABundle.LocatorStrategy <> StrToGuiLocatorKind(LSql[3], glkVisualMap))
          or (ABundle.TrustTier <> StrToGuiTrustTier(LSql[4], gttProd))
          or (ABundle.SigningKeyId <> LSql[5])
          or (LSlotKey <> LSql[1])
          or (ABundle.AppId <> LSql[6])
          or (ABundle.AppVersionMin <> LSql[7])
          or (ABundle.AppVersionMax <> LSql[8])
          or (ABundle.OsMajor <> StrToIntDef(LSql[9], -1))
          or (ABundle.Version <> LSql[10])
          or (ABundle.DpiScalePct <> StrToIntDef(LSql[11], -1))
          or (ABundle.ExpectedW <> StrToIntDef(LSql[12], -1))
          or (ABundle.ExpectedH <> StrToIntDef(LSql[13], -1))
          or (ABundle.WindowClass <> LSql[14])
          or (ABundle.ProcessExeName <> LSql[15])
          or (GuiPromotionStageToStr(ABundle.PromotionStage) <> LSql[16])
          or (ABundle.CalibratorId <> LSql[17])
          or (ABundle.ApproverId <> LSql[18]) then
          Exit(Reject(gvSignatureInvalid, 'sql/profile field mismatch'));
        // D5：加载期风险级别白名单（未知字符串在解析层默认降级 read，必须在此拒绝）
        LFilesValue := LProfile.GetValue('controls');
        if LFilesValue is TJSONArray then
        begin
          LControlsArr := TJSONArray(LFilesValue);
          for I := 0 to LControlsArr.Count - 1 do
          begin
            if not (LControlsArr.Items[I] is TJSONObject) then
              Exit(Reject(gvSignatureInvalid, 'controls entry invalid'));
            LRiskText := PeekStr(TJSONObject(LControlsArr.Items[I]), 'risk_level');
            if (LRiskText <> 'read') and (LRiskText <> 'write')
              and (LRiskText <> 'commit') and (LRiskText <> 'destructive') then
              Exit(Reject(gvSignatureInvalid, 'unknown risk_level: ' + LRiskText));
          end;
        end;
        // ABI：manifest（已验签内容）与图纸须一致，运行时只认 major=1 且 minor 不超过已理解版本
        LFilesValue := LManifest.GetValue('abi');
        if LFilesValue is TJSONObject then
        begin
          LManAbiMajor := PeekInt64(TJSONObject(LFilesValue), 'major', ABundle.AbiMajor);
          LManAbiMinor := PeekInt64(TJSONObject(LFilesValue), 'minor', ABundle.AbiMinor);
        end
        else
        begin
          LManAbiMajor := PeekInt64(LManifest, 'abi_major', ABundle.AbiMajor);
          LManAbiMinor := PeekInt64(LManifest, 'abi_minor', ABundle.AbiMinor);
        end;
        if (LManAbiMajor <> ABundle.AbiMajor) or (LManAbiMinor <> ABundle.AbiMinor)
          or (ABundle.AbiMajor <> DA_RUNTIME_ABI_MAJOR)
          or (ABundle.AbiMinor > DA_RUNTIME_ABI_MINOR) then
          Exit(Reject(gvAbiIncompatible, 'abi mismatch or unsupported'));
        if (ABundle.AbiMinor >= 1) and (ABundle.GeometryOrigin = ggoUnknownLegacy) then
          Exit(Reject(gvAbiIncompatible, 'abi >= 1.1 requires geometry_origin'));
        for LBPair in LTemplates do
          ABundle.Templates.Add(LBPair.Key, LBPair.Value);
        // 成功装载后推进高水位与时钟守卫（守卫只取 issued_at，绝不取 now，防自锁）
        if not AReadOnlyConsumer then
        begin
        LConn2 := OpenConn(FConsumerPath, False);
        try
          LQuery2 := NewQuery(LConn2);
          try
            { 捆绑 SQLite (&lt;3.24) 不支持 UPSERT ON CONFLICT，改 UPDATE/INSERT 两步。 }
            LQuery2.SQL.Text :=
              'UPDATE gui_consumer_watermarks SET max_accepted_gen=MAX(max_accepted_gen,:g), updated_at_utc=:t WHERE slot_key=:s';
            LQuery2.ParamByName('s').AsString := LSlotKey;
            LQuery2.ParamByName('g').AsLargeInt := LGeneration;
            LQuery2.ParamByName('t').AsString := UtcToText(LMeta.IssuedAt);
            LQuery2.ExecSQL;
            if LQuery2.RowsAffected = 0 then
            begin
              LQuery2.SQL.Text :=
                'INSERT INTO gui_consumer_watermarks(slot_key, max_accepted_gen, updated_at_utc) VALUES(:s,:g,:t)';
              LQuery2.ExecSQL;
            end;
            LQuery2.SQL.Text :=
              'UPDATE gui_consumer_clock_guard SET max_trusted_issued_utc=MAX(max_trusted_issued_utc,:t), updated_at_utc=:t WHERE singleton_id=1';
            LQuery2.ParamByName('t').AsString := UtcToText(LMeta.IssuedAt);
            LQuery2.ExecSQL;
            if LQuery2.RowsAffected = 0 then
            begin
              LQuery2.SQL.Text :=
                'INSERT INTO gui_consumer_clock_guard(singleton_id, max_trusted_issued_utc, updated_at_utc) VALUES(1,:t,:t)';
              LQuery2.ExecSQL;
            end;
          finally
            LQuery2.Free;
          end;
        finally
          LConn2.Free;
        end;
        end;
        AVerdict := gvOk;
        Result := gvOk;
      finally
        LProfile.Free;
      end;
    finally
      LManifest.Free;
    end;
  finally
    LTemplates.Free;
    LSql.Free;
    LConn.Free;
  end;
end;

function TGuiProfileStore.VerifyProfileReadOnly(const AProfileKey: string;
  ANowUtc: TDateTime; out ABundle: TGuiProfileBundle;
  out AMessage: string): TGuiGateVerdict;
var
  LV: TGuiGateVerdict;
begin
  Result := LoadVerifiedProfile(AProfileKey, ANowUtc, ABundle, LV, AMessage, True);
end;

procedure TGuiProfileStore.RevokeKey(const AKeyId, AReason: string; ANowUtc: TDateTime);
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'INSERT OR REPLACE INTO gui_consumer_revoked_keys(signing_key_id, reason, revoked_at_utc) VALUES(:k,:r,:t)';
      LQuery.ParamByName('k').AsString := AKeyId;
      LQuery.ParamByName('r').AsString := AReason;
      LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
      LQuery.ExecSQL;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

procedure TGuiProfileStore.RevokeProfile(const AProfileKey: string;
  AUpToGeneration: Int64; const AReason: string; ANowUtc: TDateTime);
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'INSERT OR REPLACE INTO gui_consumer_revoked_profiles(profile_key, revoke_up_to_gen, reason, updated_at_utc) VALUES(:pk,:g,:r,:t)';
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('g').AsLargeInt := AUpToGeneration;
      LQuery.ParamByName('r').AsString := AReason;
      LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
      LQuery.ExecSQL;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

function TGuiProfileStore.TryBeginCommit(const AActionId, AProfileKey,
  AControlKey: string; AGeneration: Int64; const AEnvHash: string;
  ANowUtc: TDateTime): Boolean;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LState: string;
begin
  Result := False;
  FLiveLock.Acquire;
  try
    if FLiveLocks.ContainsKey(AActionId) then Exit;
    FLiveLocks.Add(AActionId, 'in_flight');
  finally
    FLiveLock.Release;
  end;
  try
    LConn := OpenConn(FConsumerPath, False);
    try
      LQuery := NewQuery(LConn);
      try
        { D11：BEGIN IMMEDIATE 串行化写者，SELECT-then-INSERT/UPDATE 在单事务内原子完成。 }
        LQuery.SQL.Text := 'BEGIN IMMEDIATE';
        LQuery.ExecSQL;
        LQuery.SQL.Text := 'SELECT commit_state FROM gui_commit_locks WHERE action_id=:a';
        LQuery.ParamByName('a').AsString := AActionId;
        LQuery.Open;
        if LQuery.Eof then
        begin
          LQuery.Close;
          LQuery.SQL.Text := 'INSERT INTO gui_commit_locks(action_id, profile_key, control_key, generation, commit_state, created_at_utc, updated_at_utc) VALUES(:a,:pk,:ck,:g,''in_flight'',:t,:t)';
          LQuery.ParamByName('a').AsString := AActionId;
          LQuery.ParamByName('pk').AsString := AProfileKey;
          LQuery.ParamByName('ck').AsString := AControlKey;
          LQuery.ParamByName('g').AsLargeInt := AGeneration;
          LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
          LQuery.ExecSQL;
          Result := True;
        end
        else
        begin
          LState := LQuery.Fields[0].AsString;
          if LState = 'aborted' then
          begin
            LQuery.Close;
            LQuery.SQL.Text := 'UPDATE gui_commit_locks SET commit_state=''in_flight'', created_at_utc=:t, updated_at_utc=:t WHERE action_id=:a';
              LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
            LQuery.ParamByName('a').AsString := AActionId;
            LQuery.ExecSQL;
            Result := True;
          end;
        end;
        if Result then
        begin
          LQuery.Close;
          LQuery.SQL.Text := 'COMMIT';
          LQuery.ExecSQL;
        end
        else
        begin
          LQuery.Close;
          LQuery.SQL.Text := 'ROLLBACK';
          LQuery.ExecSQL;
        end;
      finally
        LQuery.Free;
      end;
    finally
      LConn.Free;
    end;
  except
    Result := False;
  end;
  if not Result then
  begin
    FLiveLock.Acquire;
    try
      FLiveLocks.Remove(AActionId);
    finally
      FLiveLock.Release;
    end;
  end;
end;

function TGuiProfileStore.MarkCommitConfirmed(const AActionId: string;
  ANowUtc: TDateTime): Boolean;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'UPDATE gui_commit_locks SET commit_state=''confirmed'', updated_at_utc=:t WHERE action_id=:a';
      LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
      LQuery.ParamByName('a').AsString := AActionId;
      LQuery.ExecSQL;
      Result := True;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

function TGuiProfileStore.MarkCommitUncertain(const AActionId: string;
  ANowUtc: TDateTime): Boolean;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'UPDATE gui_commit_locks SET commit_state=''uncertain'', updated_at_utc=:t WHERE action_id=:a';
      LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
      LQuery.ParamByName('a').AsString := AActionId;
      LQuery.ExecSQL;
      Result := True;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

function TGuiProfileStore.MarkCommitAborted(const AActionId, AReason: string;
  ANowUtc: TDateTime): Boolean;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'UPDATE gui_commit_locks SET commit_state=''aborted'', operator_note=:n, updated_at_utc=:t WHERE action_id=:a';
      LQuery.ParamByName('n').AsString := AReason;
      LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
      LQuery.ParamByName('a').AsString := AActionId;
      LQuery.ExecSQL;
      Result := True;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
  if Result then
  begin
    FLiveLock.Acquire;
    try
      FLiveLocks.Remove(AActionId);
    finally
      FLiveLock.Release;
    end;
  end;
end;

function TGuiProfileStore.ResolveUncertainCommit(const AActionId: string;
  AAborted: Boolean; const AOperatorId, ANote: string; ANowUtc: TDateTime): Boolean;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LState, LAuditProfile, LAuditControl, LAuditEnv: string;
  LAuditGen: Int64;
begin
  { §3.1 gui_commit_locks CHECK 仅 in_flight/confirmed/uncertain/aborted：
    人工核实已落手 -> confirmed（参数 AAborted=False 即已确认派发），未落手 -> aborted。 }
  if AAborted then LState := 'aborted' else LState := 'confirmed';
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'UPDATE gui_commit_locks SET commit_state=:s, updated_at_utc=:t, operator_note=:n WHERE action_id=:a';
      LQuery.ParamByName('s').AsString := LState;
      LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
      LQuery.ParamByName('n').AsString := AOperatorId + ': ' + ANote;
      LQuery.ParamByName('a').AsString := AActionId;
      LQuery.ExecSQL;
      Result := True;
      LQuery.SQL.Text := 'SELECT profile_key, control_key, generation FROM gui_commit_locks WHERE action_id=:a';
      LQuery.ParamByName('a').AsString := AActionId;
      LQuery.Open;
      if not LQuery.Eof then
      begin
        LAuditProfile := LQuery.FieldByName('profile_key').AsString;
        LAuditControl := LQuery.FieldByName('control_key').AsString;
        LAuditEnv := ''; LAuditGen := LQuery.FieldByName('generation').AsLargeInt;
        LQuery.Close;
        LQuery.SQL.Text := 'INSERT INTO gui_actor_audit_log(audit_id, action_id, profile_key, generation, control_key, risk_level, verdict, created_at_utc) VALUES(lower(hex(randomblob(16))),:a,:pk,:g,:ck,''commit'',:gr,:t)';
        LQuery.ParamByName('a').AsString := AActionId;
        LQuery.ParamByName('pk').AsString := LAuditProfile;
        LQuery.ParamByName('g').AsLargeInt := LAuditGen;
        LQuery.ParamByName('ck').AsString := LAuditControl;
        LQuery.ParamByName('gr').AsString := 'resolve_uncertain:' + LState;
        LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
        LQuery.ExecSQL;
      end;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
  if Result and AAborted then  { 已判定未落手: 解封活锁允许同 action_id 重发, DB 状态 aborted 仍留审 (WO-DA-001 §四#11) }
  begin
    FLiveLock.Acquire;
    try
      FLiveLocks.Remove(AActionId);
    finally
      FLiveLock.Release;
    end;
  end;
end;

function TGuiProfileStore.GetCommitState(const AActionId: string): string;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  Result := '';
  LConn := OpenConn(FConsumerPath, True);
  if LConn = nil then Exit;
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'SELECT commit_state FROM gui_commit_locks WHERE action_id=:a';
      LQuery.ParamByName('a').AsString := AActionId;
      LQuery.Open;
      if not LQuery.Eof then
        Result := LQuery.Fields[0].AsString;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

procedure TGuiProfileStore.RecordAudit(const AActionId, AProfileKey,
  AControlKey, AGateResult, AEnvHash: string; ANowUtc: TDateTime);
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'INSERT INTO gui_actor_audit_log(audit_id, action_id, profile_key, generation, control_key, risk_level, verdict, created_at_utc) VALUES(lower(hex(randomblob(16))),:a,:pk,0,:ck,''read'',:gr,:t)';
      LQuery.ParamByName('a').AsString := AActionId;
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('ck').AsString := AControlKey;
      LQuery.ParamByName('gr').AsString := AGateResult;
      LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
      LQuery.ExecSQL;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

procedure TGuiProfileStore.RecordGateFailure(const AProfileKey, AControlKey: string;
  AGeneration: Int64; ACircuitable: Boolean; ATripThreshold: Integer;
  ANowUtc: TDateTime);
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LCount: Integer;
begin
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'INSERT INTO gate_failures(profile_key, control_key, generation, circuitable, failed_at) VALUES(:pk,:ck,:g,:c,:t)';
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('ck').AsString := AControlKey;
      LQuery.ParamByName('g').AsLargeInt := AGeneration;
      LQuery.ParamByName('c').AsInteger := Ord(ACircuitable);
      LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
      LQuery.ExecSQL;
      if not ACircuitable or (ATripThreshold <= 0) then Exit;
      { 连续计数：成功执行时 ClearConsecutiveFailures 删除该三元组全部失败行，
        故现存行数即连续失败次数（不设时间窗，设计矩阵口径）。 }
      LQuery.SQL.Text := 'SELECT COUNT(*) FROM gate_failures WHERE profile_key=:pk AND control_key=:ck AND generation=:g AND circuitable=1';
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('ck').AsString := AControlKey;
      LQuery.ParamByName('g').AsLargeInt := AGeneration;
      LQuery.Open;
      LCount := LQuery.Fields[0].AsInteger;
      if LCount >= ATripThreshold then
      begin
        LQuery.Close;
        LQuery.SQL.Text := 'UPDATE gui_actor_circuits SET tripped_at_utc=:t, consecutive_failures=:n, is_open=1 WHERE profile_key=:pk AND generation=:g';
        LQuery.ParamByName('pk').AsString := AProfileKey;
        LQuery.ParamByName('g').AsLargeInt := AGeneration;
        LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
        LQuery.ParamByName('n').AsInteger := LCount;
        LQuery.ExecSQL;
        if LQuery.RowsAffected = 0 then
        begin
          LQuery.SQL.Text := 'INSERT INTO gui_actor_circuits(profile_key, generation, tripped_at_utc, consecutive_failures, is_open, trip_reason) VALUES(:pk,:g,:t,:n,1,''gate_failures'')';
          LQuery.ExecSQL;
        end;
      end;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

procedure TGuiProfileStore.ClearConsecutiveFailures(const AProfileKey,
  AControlKey: string; AGeneration: Int64);
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'DELETE FROM gate_failures WHERE profile_key=:pk AND control_key=:ck AND generation=:g AND circuitable=1';
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('ck').AsString := AControlKey;
      LQuery.ParamByName('g').AsLargeInt := AGeneration;
      LQuery.ExecSQL;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

function TGuiProfileStore.IsCircuitOpen(const AProfileKey: string;
  AGeneration: Int64; const AControlKey: string; ANowUtc: TDateTime): Boolean;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LOpened: TDateTime;
begin
  Result := False;
  LConn := OpenConn(FConsumerPath, True);
  if LConn = nil then Exit;
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'SELECT tripped_at_utc FROM gui_actor_circuits WHERE profile_key=:pk AND generation=:g';
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('g').AsLargeInt := AGeneration;
      LQuery.Open;
      if LQuery.Eof then Exit;
      LOpened := TextToUtc(LQuery.Fields[0].AsString, 0);
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
  if LOpened <= 0 then Exit;
  { D12：开闸后禁止到期静默 auto-reset；仅人工 ResetCircuit 或更高 generation 隔离。 }
  Result := True;
end;

procedure TGuiProfileStore.ResetCircuit(const AProfileKey: string;
  AGeneration: Int64; const AControlKey: string);
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'DELETE FROM gui_actor_circuits WHERE profile_key=:pk AND generation=:g';
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('g').AsLargeInt := AGeneration;
      LQuery.ExecSQL;
      { D12：同步清理连续失败计数并写审计行 }
      LQuery.SQL.Text := 'DELETE FROM gate_failures WHERE profile_key=:pk AND generation=:g AND control_key=:ck';
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('g').AsLargeInt := AGeneration;
      LQuery.ParamByName('ck').AsString := AControlKey;
      LQuery.ExecSQL;
      LQuery.SQL.Text := 'INSERT INTO gui_actor_audit_log(audit_id, action_id, profile_key, generation, control_key, risk_level, verdict, created_at_utc) VALUES(lower(hex(randomblob(16))),'''',:pk,:g,:ck,''read'',''circuit_reset'',:t)';
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('ck').AsString := AControlKey;
      LQuery.ParamByName('t').AsString := UtcToText(TTimeZone.Local.ToUniversalTime(Now));
      LQuery.ExecSQL;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

end.
