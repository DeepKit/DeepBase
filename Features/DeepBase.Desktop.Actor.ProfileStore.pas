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
  DA_RUNTIME_ABI_MINOR = 0;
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
      out AMessage: string): TGuiGateVerdict;
    function InstallPack(const APackBytes: TBytes; out AMessage: string): TGuiGateVerdict;
    procedure DeleteProfileGeneration(const AProfileKey: string; AGeneration: Int64);
    procedure RevokeKey(const AKeyId, AReason: string; ANowUtc: TDateTime);
    procedure RevokeProfile(const AProfileKey: string; AUpToGeneration: Int64;
      const AReason: string; ANowUtc: TDateTime);
    function TryBeginCommit(const AActionId, AProfileKey, AControlKey: string;
      AGeneration: Int64; const AEnvHash: string; ANowUtc: TDateTime): Boolean;
    function MarkCommitConfirmed(const AActionId: string; ANowUtc: TDateTime): Boolean;
    function MarkCommitUncertain(const AActionId: string; ANowUtc: TDateTime): Boolean;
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
  end;

implementation

uses
  System.DateUtils, System.Math, System.StrUtils, System.NetEncoding,
  { FireDAC 静态工厂注册：缺 Stan.Def 时 TFDConnection.Connected 触发 'Object factory missing'
    (控制台程序表现为 TMonitor.Enter AV)；须显式拉入注册单元，勿依赖 dcl 包。 }
  FireDAC.Stan.Def, FireDAC.Stan.Error, FireDAC.Stan.ExprFuncs, FireDAC.DatS,
  FireDAC.Phys.SQLiteDef,
  DeepBase.Manifest.Verifier, DeepBase.Gate.Verdict, DeepBase.Crypto.Hash;

const
  SQL_SHARED_SCHEMA =
    'CREATE TABLE IF NOT EXISTS gui_profiles (' +
    'profile_key TEXT, app_id TEXT, app_version_min TEXT, app_version_max TEXT,' +
    'os_major INTEGER, version TEXT, generation INTEGER, locator_strategy TEXT,' +
    'process_exe_name TEXT, window_class TEXT, dpi_scale_pct INTEGER,' +
    'expected_w INTEGER, expected_h INTEGER, abi_major INTEGER, abi_minor INTEGER,' +
    'trust_tier TEXT, promotion_stage TEXT, calibrator_id TEXT, approver_id TEXT,' +
    'signing_key_id TEXT, slot_key TEXT, profile_bytes BLOB, manifest_json TEXT,' +
    'templates_blob TEXT, PRIMARY KEY(profile_key, generation),' +
    'CHECK(length(calibrator_id)=0 OR length(approver_id)=0 OR calibrator_id<>approver_id))';
  SQL_CONSUMER_SCHEMA =
    'CREATE TABLE IF NOT EXISTS profile_watermarks (' +
    'slot_key TEXT PRIMARY KEY, max_accepted_gen INTEGER);' +
    'CREATE TABLE IF NOT EXISTS clock_guard (' +
    'id INTEGER PRIMARY KEY, max_trusted_utc TEXT);' +
    'CREATE TABLE IF NOT EXISTS revoked_keys (' +
    'key_id TEXT PRIMARY KEY, reason TEXT, revoked_at TEXT);' +
    'CREATE TABLE IF NOT EXISTS revoked_profiles (' +
    'profile_key TEXT PRIMARY KEY, max_upto_generation INTEGER, reason TEXT, revoked_at TEXT);' +
    'CREATE TABLE IF NOT EXISTS commit_locks (' +
    'action_id TEXT PRIMARY KEY, profile_key TEXT, control_key TEXT,' +
    'generation INTEGER, env_hash TEXT, state TEXT, started_at TEXT,' +
    'confirmed_at TEXT, uncertain_at TEXT, resolved_at TEXT, resolved_by TEXT, resolve_note TEXT);' +
    'CREATE TABLE IF NOT EXISTS circuit_breakers (' +
    'profile_key TEXT, generation INTEGER, control_key TEXT, opened_at TEXT,' +
    'failure_count INTEGER, PRIMARY KEY(profile_key, generation, control_key));' +
    'CREATE TABLE IF NOT EXISTS gate_failures (' +
    'profile_key TEXT, control_key TEXT, generation INTEGER, circuitable INTEGER, failed_at TEXT);' +
    'CREATE TABLE IF NOT EXISTS audit_log (' +
    'action_id TEXT, profile_key TEXT, control_key TEXT, gate_result TEXT,' +
    'env_hash TEXT, created_at TEXT)';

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
  LAbi: TJSONObject;
begin
  Result := ADefault;
  if AObj = nil then Exit;
  LValue := AObj.GetValue(AName);
  if LValue is TJSONNumber then
    Result := TJSONNumber(LValue).AsInt64
  else if LValue is TJSONObject then
  begin
    LAbi := TJSONObject(LValue);
    Result := PeekInt64(LAbi, 'major', ADefault);
  end;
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
begin
  Result := TFDConnection.Create(nil);
  LLink := TFDPhysSQLiteDriverLink.Create(Result);
  LLink.DriverID := 'SQLite';
  Result.DriverName := 'SQLite';
  Result.Params.Database := APath;
  Result.Params.Values['Synchronous'] := 'Full';
  if AReadOnly then
    Result.Params.Values['OpenMode'] := 'OpenOrCreate';
  try
    Result.Connected := True;
  except
    on E: Exception do
    begin
      raise;
    end;
  end;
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
  LTemplatesJson: string;
  LFile: TGuiPackFile;
  LBundle: TGuiProfileBundle;
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LPair: TPair<string, TBytes>;
  LBuilder: TStringBuilder;
  LFirst: Boolean;
  LBlobStream: TMemoryStream;
  LJsonBytes: TBytes;
begin
  Result := gvSignatureInvalid;
  AMessage := '';
  LBlobStream := nil;
  if not UnpackPack(APackBytes, LFiles, AMessage) then Exit;
  LManifestJson := '';
  LProfileJson := '';
  LTemplates := TDictionary<string, TBytes>.Create;
  try
    for LFile in LFiles do
      if LFile.Name = 'manifest.json' then
        LManifestJson := TEncoding.UTF8.GetString(LFile.Data)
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
    LBuilder := TStringBuilder.Create;
    try
      LBuilder.Append('{');
      LFirst := True;
      for LPair in LTemplates do
      begin
        if not LFirst then
          LBuilder.Append(',');
        LFirst := False;
        LBuilder.Append('"').Append(LPair.Key).Append('":"')
          .Append(TNetEncoding.Base64.EncodeBytesToString(LPair.Value)).Append('"');
      end;
      LBuilder.Append('}');
      LTemplatesJson := LBuilder.ToString;
    finally
      LBuilder.Free;
    end;
    LConn := OpenConn(FSharedPath, False);
    try
      LQuery := NewQuery(LConn);
      try
        LQuery.SQL.Text :=
          'INSERT INTO gui_profiles (profile_key, app_id, app_version_min, app_version_max,' +
          'os_major, version, generation, locator_strategy, process_exe_name, window_class,' +
          'dpi_scale_pct, expected_w, expected_h, abi_major, abi_minor, trust_tier,' +
          'promotion_stage, calibrator_id, approver_id, signing_key_id, slot_key,' +
          'profile_bytes, manifest_json, templates_blob) VALUES ' +
          '(:pk,:app,:vmin,:vmax,:os,:ver,:gen,:loc,:exe,:cls,:dpi,:ew,:eh,:abimaj,:abimin,' +
          ':tier,:stage,:cal,:app2,:key,:slot,:bytes,:manifest,:templates)';
        LQuery.ParamByName('pk').AsString := LBundle.ProfileKey;
        LQuery.ParamByName('app').AsString := LBundle.AppId;
        LQuery.ParamByName('vmin').AsString := LBundle.AppVersionMin;
        LQuery.ParamByName('vmax').AsString := LBundle.AppVersionMax;
        LQuery.ParamByName('os').AsInteger := LBundle.OsMajor;
        LQuery.ParamByName('ver').AsString := LBundle.Version;
        LQuery.ParamByName('gen').AsLargeInt := LBundle.Generation;
        LQuery.ParamByName('loc').AsString := GuiLocatorKindToStr(LBundle.LocatorStrategy);
        LQuery.ParamByName('exe').AsString := LBundle.ProcessExeName;
        LQuery.ParamByName('cls').AsString := LBundle.WindowClass;
        LQuery.ParamByName('dpi').AsInteger := LBundle.DpiScalePct;
        LQuery.ParamByName('ew').AsInteger := LBundle.ExpectedW;
        LQuery.ParamByName('eh').AsInteger := LBundle.ExpectedH;
        LQuery.ParamByName('abimaj').AsInteger := LBundle.AbiMajor;
        LQuery.ParamByName('abimin').AsInteger := LBundle.AbiMinor;
        LQuery.ParamByName('tier').AsString := GuiTrustTierToStr(LBundle.TrustTier);
        LQuery.ParamByName('stage').AsString := GuiPromotionStageToStr(LBundle.PromotionStage);
        LQuery.ParamByName('cal').AsString := LBundle.CalibratorId;
        LQuery.ParamByName('app2').AsString := LBundle.ApproverId;
        LQuery.ParamByName('key').AsString := LBundle.SigningKeyId;
        LQuery.ParamByName('slot').AsString := LBundle.SlotKey;
        LJsonBytes := TEncoding.UTF8.GetBytes(LProfileJson);
        LBlobStream := TMemoryStream.Create;
        LBlobStream.WriteBuffer(LJsonBytes, Length(LJsonBytes));
        LBlobStream.Position := 0;
        LQuery.ParamByName('bytes').AsStream := LBlobStream;
        LBlobStream := nil; // 所有权已转移给 FDParam, Query 释放时由 FireDAC 释放流
        LQuery.ParamByName('manifest').AsString := LManifestJson;
        LQuery.ParamByName('templates').AsString := LTemplatesJson;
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
      end;
    finally
      LConn.Free;
    end;
  finally
    LTemplates.Free;
  end;
  Result := gvOk;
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
      LQuery.SQL.Text := 'DELETE FROM gui_profiles WHERE profile_key=:pk AND generation=:gen';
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
  Result := False;
  LConn := OpenConn(FConsumerPath, True);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'SELECT 1 FROM revoked_keys WHERE key_id=:k';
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
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'SELECT max_accepted_gen FROM profile_watermarks WHERE slot_key=:s';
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
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'SELECT max_trusted_utc FROM clock_guard WHERE id=1';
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
  out AVerdict: TGuiGateVerdict; out AMessage: string): TGuiGateVerdict;

  function Reject(const AV: TGuiGateVerdict; const AMsg: string): TGuiGateVerdict;
  begin
    AVerdict := AV;
    AMessage := AMsg;
    Result := AV;
  end;

var
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LProfileBytes: TBytes;
  LManifestJson, LTemplatesJson: string;
  LSql: TStringList;
  LManifest, LProfile, LFilesArr: TJSONObject;
  LFilesValue: TJSONValue;
  LFilesArray: TJSONArray;
  I: Integer;
  LMeta: TManifestMetadata;
  LVerifier: TManifestVerifier;
  LPair: TPair<string, string>;
  LGeneration: Int64;
  LSigningKeyId, LSlotKey, LBand: string;
  LTemplates: TDictionary<string, TBytes>;
  LTemplateObj: TJSONObject;
  LTemplateValue: TJSONValue;
  LExpectedHash, LActualHash, LPath: string;
  LClockGuard: TDateTime;
  LManAbiMajor, LManAbiMinor: Int64;
  LBPair: TPair<string, TBytes>;
  LSqlBundle: TGuiProfileBundle;
  LConn2: TFDConnection;
  LQuery2: TFDQuery;
begin
  AVerdict := gvSignatureInvalid;
  AMessage := '';
  FillChar(ABundle, SizeOf(ABundle), 0);
  LConn := OpenConn(FSharedPath, True);
  LSql := TStringList.Create;
  LTemplates := TDictionary<string, TBytes>.Create;
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text :=
        'SELECT profile_key, app_id, app_version_min, app_version_max, os_major, version,' +
        'generation, locator_strategy, process_exe_name, window_class, dpi_scale_pct,' +
        'expected_w, expected_h, abi_major, abi_minor, trust_tier, promotion_stage,' +
        'calibrator_id, approver_id, signing_key_id, slot_key, profile_bytes,' +
        'manifest_json, templates_blob FROM gui_profiles WHERE profile_key=:pk' +
        ' ORDER BY generation DESC LIMIT 1';
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.Open;
      if LQuery.Eof then
        Exit(Reject(gvNoMatchingProfile, 'no profile row for key'));
      LSql.Add(LQuery.FieldByName('profile_key').AsString);
      LSql.Add(LQuery.FieldByName('app_id').AsString);
      LSql.Add(LQuery.FieldByName('app_version_min').AsString);
      LSql.Add(LQuery.FieldByName('app_version_max').AsString);
      LSql.Add(IntToStr(LQuery.FieldByName('os_major').AsInteger));
      LSql.Add(LQuery.FieldByName('version').AsString);
      LSql.Add(IntToStr(LQuery.FieldByName('generation').AsLargeInt));
      LSql.Add(LQuery.FieldByName('locator_strategy').AsString);
      LSql.Add(LQuery.FieldByName('process_exe_name').AsString);
      LSql.Add(LQuery.FieldByName('window_class').AsString);
      LSql.Add(IntToStr(LQuery.FieldByName('dpi_scale_pct').AsInteger));
      LSql.Add(IntToStr(LQuery.FieldByName('expected_w').AsInteger));
      LSql.Add(IntToStr(LQuery.FieldByName('expected_h').AsInteger));
      LSql.Add(IntToStr(LQuery.FieldByName('abi_major').AsInteger));
      LSql.Add(IntToStr(LQuery.FieldByName('abi_minor').AsInteger));
      LSql.Add(LQuery.FieldByName('trust_tier').AsString);
      LSql.Add(LQuery.FieldByName('promotion_stage').AsString);
      LSql.Add(LQuery.FieldByName('calibrator_id').AsString);
      LSql.Add(LQuery.FieldByName('approver_id').AsString);
      LSql.Add(LQuery.FieldByName('signing_key_id').AsString);
      LSql.Add(LQuery.FieldByName('slot_key').AsString);
      LProfileBytes := LQuery.FieldByName('profile_bytes').AsBytes;
      LManifestJson := LQuery.FieldByName('manifest_json').AsString;
      LTemplatesJson := LQuery.FieldByName('templates_blob').AsString;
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
        LSlotKey := ComputeSlotKey(AProfileKey, LBand, StrToIntDef(LSql[10], 0),
          StrToIntDef(LSql[11], 0), StrToIntDef(LSql[12], 0));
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
        // 吊销：签名私钥 / 图纸版本
        if IsKeyRevokedInternal(LSigningKeyId) then
          Exit(Reject(gvKeyRevoked, 'signing key revoked: ' + LSigningKeyId));
        LConn2 := OpenConn(FConsumerPath, True);
        try
          LQuery2 := NewQuery(LConn2);
          try
            LQuery2.SQL.Text := 'SELECT max_upto_generation FROM revoked_profiles WHERE profile_key=:pk';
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
        // 模板解码
        LTemplateObj := ParseJsonObject(LTemplatesJson);
        if LTemplateObj <> nil then
        try
          for I := 0 to LTemplateObj.Count - 1 do
          begin
            LTemplateValue := LTemplateObj.GetValue(LTemplateObj.Pairs[I].JsonString.Value);
            if LTemplateValue is TJSONString then
              LTemplates.Add(LTemplateObj.Pairs[I].JsonString.Value,
                TNetEncoding.Base64.DecodeStringToBytes(TJSONString(LTemplateValue).Value));
          end;
        finally
          LTemplateObj.Free;
        end;
        // 文件哈希全量校核（manifest files[] ↔ profile_bytes/templates）
        LFilesValue := LManifest.GetValue('files');
        if not (LFilesValue is TJSONArray) then
          Exit(Reject(gvSignatureInvalid, 'manifest files missing'));
        LFilesArray := TJSONArray(LFilesValue);
        for I := 0 to LFilesArray.Count - 1 do
        begin
          if not (LFilesArray.Items[I] is TJSONObject) then
            Exit(Reject(gvSignatureInvalid, 'manifest files entry invalid'));
          LFilesArr := TJSONObject(LFilesArray.Items[I]);
          LPath := PeekStr(LFilesArr, 'path');
          LExpectedHash := LowerCase(PeekStr(LFilesArr, 'sha256'));
          if LPath = 'profile.json' then
            LActualHash := LowerCase(THashUtils.HashToHex(LProfileBytes))
          else if LTemplates.ContainsKey(LPath) then
            LActualHash := LowerCase(THashUtils.HashToHex(LTemplates[LPath]))
          else
            Exit(Reject(gvSignatureInvalid, 'manifest file missing in pack: ' + LPath));
          if LActualHash <> LExpectedHash then
            Exit(Reject(gvSignatureInvalid, 'file hash mismatch: ' + LPath));
        end;
        // SQL 列 vs profile.json 逐字段比对（防选择性篡改 SQL 列绕过签名）
        ABundle := BundleFromJsonObject(LProfile);
        LSqlBundle.ProfileKey := LSql[0];
        LSqlBundle.AppId := LSql[1];
        LSqlBundle.AppVersionMin := LSql[2];
        LSqlBundle.AppVersionMax := LSql[3];
        LSqlBundle.OsMajor := StrToIntDef(LSql[4], 0);
        LSqlBundle.Version := LSql[5];
        LSqlBundle.Generation := StrToInt64Def(LSql[6], 0);
        LSqlBundle.LocatorStrategy := StrToGuiLocatorKind(LSql[7], glkVisualMap);
        LSqlBundle.ProcessExeName := LSql[8];
        LSqlBundle.WindowClass := LSql[9];
        LSqlBundle.DpiScalePct := StrToIntDef(LSql[10], 0);
        LSqlBundle.ExpectedW := StrToIntDef(LSql[11], 0);
        LSqlBundle.ExpectedH := StrToIntDef(LSql[12], 0);
        LSqlBundle.AbiMajor := StrToIntDef(LSql[13], 0);
        LSqlBundle.AbiMinor := StrToIntDef(LSql[14], 0);
        LSqlBundle.TrustTier := StrToGuiTrustTier(LSql[15], gttProd);
        LSqlBundle.PromotionStage := StrToGuiPromotionStage(LSql[16], gpsProd);
        LSqlBundle.CalibratorId := LSql[17];
        LSqlBundle.ApproverId := LSql[18];
        LSqlBundle.SigningKeyId := LSql[19];
        if (ABundle.ProfileKey <> LSqlBundle.ProfileKey)
          or (ABundle.AppId <> LSqlBundle.AppId)
          or (ABundle.AppVersionMin <> LSqlBundle.AppVersionMin)
          or (ABundle.AppVersionMax <> LSqlBundle.AppVersionMax)
          or (ABundle.OsMajor <> LSqlBundle.OsMajor)
          or (ABundle.Version <> LSqlBundle.Version)
          or (ABundle.Generation <> LSqlBundle.Generation)
          or (ABundle.LocatorStrategy <> LSqlBundle.LocatorStrategy)
          or (ABundle.ProcessExeName <> LSqlBundle.ProcessExeName)
          or (ABundle.WindowClass <> LSqlBundle.WindowClass)
          or (ABundle.DpiScalePct <> LSqlBundle.DpiScalePct)
          or (ABundle.ExpectedW <> LSqlBundle.ExpectedW)
          or (ABundle.ExpectedH <> LSqlBundle.ExpectedH)
          or (ABundle.AbiMajor <> LSqlBundle.AbiMajor)
          or (ABundle.AbiMinor <> LSqlBundle.AbiMinor)
          or (ABundle.TrustTier <> LSqlBundle.TrustTier)
          or (ABundle.PromotionStage <> LSqlBundle.PromotionStage)
          or (ABundle.CalibratorId <> LSqlBundle.CalibratorId)
          or (ABundle.ApproverId <> LSqlBundle.ApproverId)
          or (ABundle.SigningKeyId <> LSqlBundle.SigningKeyId)
          or (LSlotKey <> LSql[20]) then
          Exit(Reject(gvSignatureInvalid, 'sql/profile field mismatch'));
        // ABI：manifest（已验签内容）与图纸须一致，运行时只认 major=1 且 minor 不超过已理解版本
        LManAbiMajor := PeekInt64(LManifest, 'abi_major', PeekInt64(LManifest, 'abi', ABundle.AbiMajor));
        LManAbiMinor := PeekInt64(LManifest, 'abi_minor', PeekInt64(LManifest, 'abi_minor', ABundle.AbiMinor));
        if (LManAbiMajor <> ABundle.AbiMajor) or (LManAbiMinor <> ABundle.AbiMinor)
          or (ABundle.AbiMajor <> DA_RUNTIME_ABI_MAJOR)
          or (ABundle.AbiMinor > DA_RUNTIME_ABI_MINOR) then
          Exit(Reject(gvAbiIncompatible, 'abi mismatch or unsupported'));
        for LBPair in LTemplates do
          ABundle.Templates.Add(LBPair.Key, LBPair.Value);
        // 成功装载后推进高水位与时钟守卫（守卫只取 issued_at，绝不取 now，防自锁）
        LConn2 := OpenConn(FConsumerPath, False);
        try
          LQuery2 := NewQuery(LConn2);
          try
            LQuery2.SQL.Text :=
              'INSERT INTO profile_watermarks(slot_key, max_accepted_gen) VALUES(:s,:g)' +
              ' ON CONFLICT(slot_key) DO UPDATE SET max_accepted_gen=MAX(max_accepted_gen,:g)';
            LQuery2.ParamByName('s').AsString := LSlotKey;
            LQuery2.ParamByName('g').AsLargeInt := LGeneration;
            LQuery2.ExecSQL;
            LQuery2.SQL.Text :=
              'INSERT INTO clock_guard(id, max_trusted_utc) VALUES(1,:t)' +
              ' ON CONFLICT(id) DO UPDATE SET max_trusted_utc=MAX(max_trusted_utc,:t)';
            LQuery2.ParamByName('t').AsString := UtcToText(LMeta.IssuedAt);
            LQuery2.ExecSQL;
          finally
            LQuery2.Free;
          end;
        finally
          LConn2.Free;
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

procedure TGuiProfileStore.RevokeKey(const AKeyId, AReason: string; ANowUtc: TDateTime);
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'INSERT OR REPLACE INTO revoked_keys(key_id, reason, revoked_at) VALUES(:k,:r,:t)';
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
      LQuery.SQL.Text := 'INSERT OR REPLACE INTO revoked_profiles(profile_key, max_upto_generation, reason, revoked_at) VALUES(:pk,:g,:r,:t)';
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
        LQuery.SQL.Text := 'SELECT state FROM commit_locks WHERE action_id=:a';
        LQuery.ParamByName('a').AsString := AActionId;
        LQuery.Open;
        if LQuery.Eof then
        begin
          LQuery.Close;
          LQuery.SQL.Text := 'INSERT INTO commit_locks(action_id, profile_key, control_key, generation, env_hash, state, started_at) VALUES(:a,:pk,:ck,:g,:h,''in_flight'',:t)';
          LQuery.ParamByName('a').AsString := AActionId;
          LQuery.ParamByName('pk').AsString := AProfileKey;
          LQuery.ParamByName('ck').AsString := AControlKey;
          LQuery.ParamByName('g').AsLargeInt := AGeneration;
          LQuery.ParamByName('h').AsString := AEnvHash;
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
            LQuery.SQL.Text := 'UPDATE commit_locks SET state=''in_flight'', env_hash=:h, started_at=:t, confirmed_at=NULL, uncertain_at=NULL, resolved_at=NULL WHERE action_id=:a';
            LQuery.ParamByName('h').AsString := AEnvHash;
            LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
            LQuery.ParamByName('a').AsString := AActionId;
            LQuery.ExecSQL;
            Result := True;
          end;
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
  Result := False;
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'UPDATE commit_locks SET state=''confirmed'', confirmed_at=:t WHERE action_id=:a';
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
  Result := False;
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'UPDATE commit_locks SET state=''uncertain'', uncertain_at=:t WHERE action_id=:a';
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

function TGuiProfileStore.ResolveUncertainCommit(const AActionId: string;
  AAborted: Boolean; const AOperatorId, ANote: string; ANowUtc: TDateTime): Boolean;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LState, LAuditProfile, LAuditControl, LAuditEnv: string;
begin
  Result := False;
  if AAborted then LState := 'aborted' else LState := 'resolved';
  LConn := OpenConn(FConsumerPath, False);
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'UPDATE commit_locks SET state=:s, resolved_at=:t, resolved_by=:o, resolve_note=:n WHERE action_id=:a';
      LQuery.ParamByName('s').AsString := LState;
      LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
      LQuery.ParamByName('o').AsString := AOperatorId;
      LQuery.ParamByName('n').AsString := ANote;
      LQuery.ParamByName('a').AsString := AActionId;
      LQuery.ExecSQL;
      Result := True;
      LQuery.SQL.Text := 'SELECT profile_key, control_key, env_hash FROM commit_locks WHERE action_id=:a';
      LQuery.ParamByName('a').AsString := AActionId;
      LQuery.Open;
      if not LQuery.Eof then
      begin
        LAuditProfile := LQuery.FieldByName('profile_key').AsString;
        LAuditControl := LQuery.FieldByName('control_key').AsString;
        LAuditEnv := LQuery.FieldByName('env_hash').AsString;
        LQuery.Close;
        LQuery.SQL.Text := 'INSERT INTO audit_log(action_id, profile_key, control_key, gate_result, env_hash, created_at) VALUES(:a,:pk,:ck,:gr,:h,:t)';
        LQuery.ParamByName('a').AsString := AActionId;
        LQuery.ParamByName('pk').AsString := LAuditProfile;
        LQuery.ParamByName('ck').AsString := LAuditControl;
        LQuery.ParamByName('gr').AsString := 'resolve_uncertain:' + LState;
        LQuery.ParamByName('h').AsString := LAuditEnv;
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
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'SELECT state FROM commit_locks WHERE action_id=:a';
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
      LQuery.SQL.Text := 'INSERT INTO audit_log(action_id, profile_key, control_key, gate_result, env_hash, created_at) VALUES(:a,:pk,:ck,:gr,:h,:t)';
      LQuery.ParamByName('a').AsString := AActionId;
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('ck').AsString := AControlKey;
      LQuery.ParamByName('gr').AsString := AGateResult;
      LQuery.ParamByName('h').AsString := AEnvHash;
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
        LQuery.SQL.Text := 'INSERT INTO circuit_breakers(profile_key, generation, control_key, opened_at, failure_count) VALUES(:pk,:g,:ck,:t,:n) ON CONFLICT(profile_key, generation, control_key) DO UPDATE SET opened_at=:t, failure_count=:n';
        LQuery.ParamByName('pk').AsString := AProfileKey;
        LQuery.ParamByName('g').AsLargeInt := AGeneration;
        LQuery.ParamByName('ck').AsString := AControlKey;
        LQuery.ParamByName('t').AsString := UtcToText(ANowUtc);
        LQuery.ParamByName('n').AsInteger := LCount;
        LQuery.ExecSQL;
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
  try
    LQuery := NewQuery(LConn);
    try
      LQuery.SQL.Text := 'SELECT opened_at FROM circuit_breakers WHERE profile_key=:pk AND generation=:g AND control_key=:ck';
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('g').AsLargeInt := AGeneration;
      LQuery.ParamByName('ck').AsString := AControlKey;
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
  if ANowUtc - LOpened < (300 / 86400) then
    Result := True
  else
    ResetCircuit(AProfileKey, AGeneration, AControlKey);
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
      LQuery.SQL.Text := 'DELETE FROM circuit_breakers WHERE profile_key=:pk AND generation=:g AND control_key=:ck';
      LQuery.ParamByName('pk').AsString := AProfileKey;
      LQuery.ParamByName('g').AsLargeInt := AGeneration;
      LQuery.ParamByName('ck').AsString := AControlKey;
      LQuery.ExecSQL;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

end.
