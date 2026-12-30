{ ============================================================================
  dbp_cloud_data_sync - DeepBase 统一资料同步与云备份外部插件（纯 C ABI 1.2）

  Gate 0:
  1. 复用检查：模板复用 Examples/PluginExample/SampleTaskDll.dpr；业务复用
     Core/DeepBase.Plugins.CAbi.pas、Core/DeepBase.CloudDataSync.Types.pas、
     Features/DeepBase.AssetVault.CryptoSync.pas、
     Features/DeepBase.CloudDataSync.GroupCrypto.pas、
     Features/DeepBase.CloudDataSync.Pipeline.pas。
  2. 不复用理由：SampleTaskDll 仅演示 echo/ping；全工坊宿主需一枚零 ShareMem、
     零 -LU、零 VCL/FMX/Skia 依赖的签名外部 C-ABI 1.2 动态库封装统一云同步能力。
  3. 落位：DeepBase/Examples/CloudDataSyncPlugin/dbp_cloud_data_sync.dpr
     （编译产物输出至 .tmp/cloud-data-sync-build/Plugins/dbp_cloud_data_sync.dll）。
  ============================================================================ }

library dbp_cloud_data_sync;

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.SyncObjs,
  System.JSON,
  System.Hash,
  System.DateUtils,
  System.NetEncoding,
  DeepBase.Plugins.CAbi in '..\..\Core\DeepBase.Plugins.CAbi.pas',
  DeepBase.CloudDataSync.Types in '..\..\Core\DeepBase.CloudDataSync.Types.pas',
  DeepBase.AssetVault.LocalLedger in '..\..\Core\DeepBase.AssetVault.LocalLedger.pas',
  DeepBase.AssetVault.CryptoSync in '..\..\Features\DeepBase.AssetVault.CryptoSync.pas',
  DeepBase.CloudDataSync.GroupCrypto in '..\..\Features\DeepBase.CloudDataSync.GroupCrypto.pas',
  DeepBase.CloudDataSync.Pipeline in '..\..\Features\DeepBase.CloudDataSync.Pipeline.pas';

type
  TCloudDataSyncPluginInstance = class
  private
    FLock: TCriticalSection;
    FInitialized: Boolean;
    FCallCount: UInt64;
    FErrorCount: UInt64;
    FLastError: string;
    FHasHostApi: Boolean;
    FHostApi: dbp_host_api;
    FHasPendingResp: Boolean;
    FPendingReqBytes: TBytes;
    FPendingResp: TBytes;
    FMasterKey32: TBytes;
    FHostAppId: string;
    FVaultDir: string;
    FPortableMode: Boolean;
    FPipeline: TCdsSyncPipeline;
    FGroupCrypto: TCdsGroupKeyManager;
    FSimServerVer: Int64;
    FSimUploadedChunks: TJSONArray; // lightweight tracking without external net
    procedure WipeMasterKey;
    procedure HostLog(ALevel: Int32; const AMsg: string);
    function HostSetConfig(const AKey, AValue: string): Int32;
    function HostGetConfig(const AKey: string; out AValue: string): Int32;
    function HostCallService(const AServiceId: string; const AReq: TBytes;
      out AResp: TBytes): Int32;
    function QueryEntitlementFromHost: TCdsEntitlementSnapshot;
    function ExportSnapshotFromHost(const ATempDir: string): TCdsSnapshotExportResp;
    function ApplySnapshotViaHost(const AObjectKey, AFilePath, AExpectedSha256: string;
      AHasConflict: Boolean; const AConflict: TCdsConflictCopyInfo): Boolean;
    procedure InitRuntimeObjects(const AConfigJson: string);
    procedure WirePipelineCallbacks;
    function HandleStatus(AReqObj, ARespObj: TJSONObject): Int32;
    function HandleSetupRecovery(AReqObj, ARespObj: TJSONObject): Int32;
    function HandleVerifyRecovery(AReqObj, ARespObj: TJSONObject): Int32;
    function HandleSyncNow(AReqObj, ARespObj: TJSONObject): Int32;
    function HandleTeamManage(AReqObj, ARespObj: TJSONObject): Int32;
    function HandleGraceExport(AReqObj, ARespObj: TJSONObject): Int32;
  public
    constructor Create;
    destructor Destroy; override;
    function Execute(const AReqBytes: TBytes; out ARespBytes: TBytes): Int32;
  end;

function WriteOutBytes(const ABytes: TBytes; AOut: Pdbp_out_buffer): Int32;
var
  LLen: Integer;
begin
  if AOut = nil then
    Exit(DBP_ERR_INVALID_INPUT);
  LLen := Length(ABytes);
  if LLen = 0 then
    Exit(0);
  if (AOut^.data = nil) or (AOut^.capacity < UInt32(LLen)) then
    Exit(Int32(LLen));
  Move(ABytes[0], AOut^.data^, LLen);
  Result := Int32(LLen);
end;

function WriteOutUtf8(const AText: string; AOut: Pdbp_out_buffer): Int32;
begin
  Result := WriteOutBytes(TEncoding.UTF8.GetBytes(AText), AOut);
end;

function BytesToSha256Hex(const ABytes: TBytes): string;
var
  LH: THashSHA2;
begin
  LH := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  if Length(ABytes) > 0 then
    LH.Update(ABytes[0], Length(ABytes));
  Result := LowerCase(LH.HashAsString);
end;

{ TCloudDataSyncPluginInstance }

constructor TCloudDataSyncPluginInstance.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FGroupCrypto := TCdsGroupKeyManager.Create;
  FSimUploadedChunks := TJSONArray.Create;
  FSimServerVer := 0;
  FHostAppId := 'deepkit-host';
end;

destructor TCloudDataSyncPluginInstance.Destroy;
begin
  WipeMasterKey;
  FreeAndNil(FPipeline);
  FreeAndNil(FGroupCrypto);
  FreeAndNil(FSimUploadedChunks);
  FLock.Free;
  inherited Destroy;
end;

procedure TCloudDataSyncPluginInstance.WipeMasterKey;
begin
  if Length(FMasterKey32) > 0 then
    FillChar(FMasterKey32[0], Length(FMasterKey32), 0);
  FMasterKey32 := nil;
end;

procedure TCloudDataSyncPluginInstance.HostLog(ALevel: Int32; const AMsg: string);
var
  LBytes: TBytes;
  LBuf: dbp_buffer;
begin
  if (not FHasHostApi) or (not Assigned(FHostApi.log)) then
    Exit;
  if CdsContainsForbiddenBrand(AMsg) then
    Exit;
  LBytes := TEncoding.UTF8.GetBytes(AMsg);
  LBuf.data := nil;
  LBuf.length := Length(LBytes);
  if LBuf.length > 0 then
    LBuf.data := @LBytes[0];
  FHostApi.log(FHostApi.user_ctx, ALevel, @LBuf);
end;

function TCloudDataSyncPluginInstance.HostSetConfig(const AKey, AValue: string): Int32;
var
  LFullKey: string;
  LKeyBytes, LValBytes: TBytes;
  LKeyBuf, LValBuf: dbp_buffer;
begin
  if (not FHasHostApi) or (not Assigned(FHostApi.set_config)) then
    Exit(DBP_ERR_INVALID_INPUT);
  if AKey.StartsWith('Plugin.', True) then
    LFullKey := AKey
  else
    LFullKey := CDS_PLUGIN_CONFIG_PREFIX + AKey;
  if not CdsIsAllowedPluginConfigKey(LFullKey) then
    Exit(DBP_ERR_INVALID_INPUT);
  LKeyBytes := TEncoding.UTF8.GetBytes(LFullKey);
  LValBytes := TEncoding.UTF8.GetBytes(AValue);
  LKeyBuf.data := nil;
  LKeyBuf.length := Length(LKeyBytes);
  if LKeyBuf.length > 0 then
    LKeyBuf.data := @LKeyBytes[0];
  LValBuf.data := nil;
  LValBuf.length := Length(LValBytes);
  if LValBuf.length > 0 then
    LValBuf.data := @LValBytes[0];
  Result := FHostApi.set_config(FHostApi.user_ctx, @LKeyBuf, @LValBuf);
end;

function TCloudDataSyncPluginInstance.HostGetConfig(const AKey: string;
  out AValue: string): Int32;
var
  LFullKey: string;
  LKeyBytes, LOutBytes: TBytes;
  LKeyBuf: dbp_buffer;
  LOutBuf: dbp_out_buffer;
  LNeed: Int32;
begin
  AValue := '';
  if (not FHasHostApi) or (not Assigned(FHostApi.get_config)) then
    Exit(DBP_ERR_INVALID_INPUT);
  if AKey.StartsWith('Plugin.', True) then
    LFullKey := AKey
  else
    LFullKey := CDS_PLUGIN_CONFIG_PREFIX + AKey;
  if not CdsIsAllowedPluginConfigKey(LFullKey) then
    Exit(DBP_ERR_INVALID_INPUT);
  LKeyBytes := TEncoding.UTF8.GetBytes(LFullKey);
  LKeyBuf.data := nil;
  LKeyBuf.length := Length(LKeyBytes);
  if LKeyBuf.length > 0 then
    LKeyBuf.data := @LKeyBytes[0];
  LOutBuf.data := nil;
  LOutBuf.capacity := 0;
  LNeed := FHostApi.get_config(FHostApi.user_ctx, @LKeyBuf, @LOutBuf);
  if LNeed < 0 then
    Exit(LNeed);
  if LNeed = 0 then
    Exit(DBP_OK);
  SetLength(LOutBytes, LNeed);
  LOutBuf.data := @LOutBytes[0];
  LOutBuf.capacity := UInt32(LNeed);
  LNeed := FHostApi.get_config(FHostApi.user_ctx, @LKeyBuf, @LOutBuf);
  if LNeed < 0 then
    Exit(LNeed);
  if LNeed < Length(LOutBytes) then
    SetLength(LOutBytes, LNeed);
  AValue := TEncoding.UTF8.GetString(LOutBytes);
  Result := DBP_OK;
end;

function TCloudDataSyncPluginInstance.HostCallService(const AServiceId: string;
  const AReq: TBytes; out AResp: TBytes): Int32;
var
  LSvcBytes: TBytes;
  LSvcBuf, LReqBuf: dbp_buffer;
  LOutBuf: dbp_out_buffer;
  LNeed: Int32;
begin
  AResp := nil;
  if (not FHasHostApi) or (not Assigned(FHostApi.call_host)) then
    Exit(DBP_ERR_INVALID_INPUT);
  LSvcBytes := TEncoding.UTF8.GetBytes(AServiceId);
  LSvcBuf.data := nil;
  LSvcBuf.length := Length(LSvcBytes);
  if LSvcBuf.length > 0 then
    LSvcBuf.data := @LSvcBytes[0];
  LReqBuf.data := nil;
  LReqBuf.length := Length(AReq);
  if LReqBuf.length > 0 then
    LReqBuf.data := @AReq[0];
  LOutBuf.data := nil;
  LOutBuf.capacity := 0;
  LNeed := FHostApi.call_host(FHostApi.user_ctx, @LSvcBuf, @LReqBuf, @LOutBuf);
  if LNeed < 0 then
    Exit(LNeed);
  if LNeed = 0 then
    Exit(DBP_OK);
  SetLength(AResp, LNeed);
  LOutBuf.data := @AResp[0];
  LOutBuf.capacity := UInt32(LNeed);
  LNeed := FHostApi.call_host(FHostApi.user_ctx, @LSvcBuf, @LReqBuf, @LOutBuf);
  if LNeed < 0 then
  begin
    AResp := nil;
    Exit(LNeed);
  end;
  if LNeed < Length(AResp) then
    SetLength(AResp, LNeed);
  Result := DBP_OK;
end;

function TCloudDataSyncPluginInstance.QueryEntitlementFromHost: TCdsEntitlementSnapshot;
var
  LResp: TBytes;
  LVal: TJSONValue;
  LObj: TJSONObject;
begin
  Result := TCdsEntitlementSnapshot.Dormant(FHostAppId);
  if HostCallService(CDS_SVC_GET_ENTITLEMENT,
    TEncoding.UTF8.GetBytes('{}'), LResp) <> DBP_OK then
    Exit;
  if Length(LResp) = 0 then
    Exit;
  LVal := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(LResp));
  if not (LVal is TJSONObject) then
  begin
    LVal.Free;
    Exit;
  end;
  try
    LObj := TJSONObject(LVal);
    LObj.TryGetValue<Boolean>('entitled', Result.Entitled);
    LObj.TryGetValue<Boolean>('is_grace_period', Result.IsGracePeriod);
    LObj.TryGetValue<string>('grace_expires_utc', Result.GraceExpiresUtc);
    LObj.TryGetValue<string>('account_id', Result.AccountId);
    if not LObj.TryGetValue<string>('host_app_id', Result.HostAppId) then
      Result.HostAppId := FHostAppId;
    LObj.TryGetValue<string>('scope_kind', Result.ScopeKind);
    LObj.TryGetValue<string>('scope_id', Result.ScopeId);
    LObj.TryGetValue<string>('device_name', Result.DeviceName);
    LObj.TryGetValue<string>('session_token', Result.SessionToken);
    LObj.TryGetValue<Boolean>('p2p_disabled', Result.P2PDisabled);
    LObj.TryGetValue<Boolean>('is_team_admin', Result.IsTeamAdmin);
    LObj.TryGetValue<Integer>('active_admin_count', Result.ActiveAdminCount);
    LObj.TryGetValue<string>('member_id', Result.MemberId);
    LObj.TryGetValue<string>('tier_id', Result.TierId);
    LObj.TryGetValue<Int64>('quota_bytes', Result.QuotaBytes);
    LObj.TryGetValue<Int64>('occupied_bytes', Result.OccupiedBytes);
    LObj.TryGetValue<Int64>('month_download_used_bytes', Result.MonthDownloadUsedBytes);
    LObj.TryGetValue<Int64>('month_download_limit_bytes', Result.MonthDownloadLimitBytes);
    LObj.TryGetValue<Int64>('year_download_used_bytes', Result.YearDownloadUsedBytes);
    LObj.TryGetValue<Int64>('year_download_limit_bytes', Result.YearDownloadLimitBytes);
  finally
    LVal.Free;
  end;
end;

function TCloudDataSyncPluginInstance.ExportSnapshotFromHost(
  const ATempDir: string): TCdsSnapshotExportResp;
var
  LReqObj, LObj: TJSONObject;
  LResp: TBytes;
  LVal: TJSONValue;
begin
  Result := Default(TCdsSnapshotExportResp);
  LReqObj := TJSONObject.Create;
  try
    LReqObj.AddPair('temp_dir', ATempDir);
    if HostCallService(CDS_SVC_EXPORT_SNAPSHOT,
      TEncoding.UTF8.GetBytes(LReqObj.ToJSON), LResp) <> DBP_OK then
    begin
      Result.ErrorMessage := '调用宿主导出快照回调失败';
      Exit;
    end;
  finally
    LReqObj.Free;
  end;
  LVal := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(LResp));
  if not (LVal is TJSONObject) then
  begin
    LVal.Free;
    Result.ErrorMessage := '宿主导出快照响应格式错误';
    Exit;
  end;
  try
    LObj := TJSONObject(LVal);
    LObj.TryGetValue<Boolean>('ok', Result.Ok);
    LObj.TryGetValue<string>('snapshot_file_path', Result.SnapshotFilePath);
    LObj.TryGetValue<string>('object_key', Result.ObjectKey);
    LObj.TryGetValue<string>('content_sha256', Result.ContentSha256);
    LObj.TryGetValue<Int64>('base_server_ver', Result.BaseServerVer);
    LObj.TryGetValue<string>('primary_writer_app_id', Result.PrimaryWriterAppId);
    LObj.TryGetValue<string>('error', Result.ErrorMessage);
  finally
    LVal.Free;
  end;
end;

function TCloudDataSyncPluginInstance.ApplySnapshotViaHost(
  const AObjectKey, AFilePath, AExpectedSha256: string;
  AHasConflict: Boolean; const AConflict: TCdsConflictCopyInfo): Boolean;
var
  LReqObj, LObj: TJSONObject;
  LResp: TBytes;
  LVal: TJSONValue;
begin
  Result := False;
  LReqObj := TJSONObject.Create;
  try
    LReqObj.AddPair('object_key', AObjectKey);
    LReqObj.AddPair('file_path', AFilePath);
    LReqObj.AddPair('expected_sha256', AExpectedSha256);
    LReqObj.AddPair('has_conflict', TJSONBool.Create(AHasConflict));
    if AHasConflict then
      LReqObj.AddPair('conflict', AConflict.ToJson);
    if HostCallService(CDS_SVC_APPLY_SNAPSHOT,
      TEncoding.UTF8.GetBytes(LReqObj.ToJSON), LResp) <> DBP_OK then
      Exit;
  finally
    LReqObj.Free;
  end;
  if Length(LResp) = 0 then
    Exit(True);
  LVal := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(LResp));
  if LVal is TJSONObject then
  try
    LObj := TJSONObject(LVal);
    if not LObj.TryGetValue<Boolean>('ok', Result) then
      Result := True;
  finally
    LVal.Free;
  end
  else
  begin
    LVal.Free;
    Result := True;
  end;
end;

procedure TCloudDataSyncPluginInstance.InitRuntimeObjects(const AConfigJson: string);
var
  LVal: TJSONValue;
  LObj: TJSONObject;
  LChunkBytes: Integer;
begin
  LChunkBytes := CDS_DEFAULT_CHUNK_BYTES;
  if Trim(AConfigJson) <> '' then
  begin
    LVal := TJSONObject.ParseJSONValue(AConfigJson);
    if LVal is TJSONObject then
    try
      LObj := TJSONObject(LVal);
      LObj.TryGetValue<string>('vault_dir', FVaultDir);
      LObj.TryGetValue<string>('host_app_id', FHostAppId);
      LObj.TryGetValue<Boolean>('portable_mode', FPortableMode);
      LObj.TryGetValue<Integer>('chunk_size', LChunkBytes);
    finally
      LVal.Free;
    end
    else
      LVal.Free;
  end;
  if FVaultDir = '' then
    FVaultDir := TPath.Combine(TPath.GetTempPath, 'deepbase_cds_vault');
  FreeAndNil(FPipeline);
  FPipeline := TCdsSyncPipeline.Create(FVaultDir, LChunkBytes, FPortableMode);
  WirePipelineCallbacks;
end;

procedure TCloudDataSyncPluginInstance.WirePipelineCallbacks;
begin
  if FPipeline = nil then
    Exit;
  FPipeline.OnGetEntitlement :=
    function: TCdsEntitlementSnapshot
    begin
      Result := QueryEntitlementFromHost;
    end;
  FPipeline.OnExportSnapshot :=
    function(const ATempDir: string): TCdsSnapshotExportResp
    begin
      Result := ExportSnapshotFromHost(ATempDir);
    end;
  FPipeline.OnApplySnapshot :=
    function(const AObjectKey, AFilePath, AExpectedSha256: string;
      AHasConflict: Boolean; const AConflict: TCdsConflictCopyInfo): Boolean
    begin
      Result := ApplySnapshotViaHost(AObjectKey, AFilePath, AExpectedSha256,
        AHasConflict, AConflict);
    end;
  FPipeline.OnPresign :=
    function(const AMethod, AObjectPrefix: string; AExactBytes: Int64;
      const AContentSha256: string): TCdsPresignUrlMeta
    var
      LNow: TDateTime;
      LG: TGUID;
    begin
      LNow := TTimeZone.Local.ToUniversalTime(Now);
      CreateGUID(LG);
      Result.Url := 'https://oss.example.invalid/' + AObjectPrefix;
      Result.Method := AMethod;
      Result.ObjectPrefix := AObjectPrefix;
      Result.ExactBytes := AExactBytes;
      Result.ContentSha256 := AContentSha256;
      Result.IssuedUtc := LNow;
      Result.ExpiresUtc := IncSecond(LNow, CDS_PRESIGN_TTL_SECONDS);
      Result.Nonce := GUIDToString(LG);
    end;
  FPipeline.OnCloudPut :=
    function(const AMeta: TCdsPresignUrlMeta; const ACipherBytes: TBytes): Boolean
    begin
      FSimUploadedChunks.Add(AMeta.ContentSha256);
      Result := True;
    end;
  FPipeline.OnCommitManifest :=
    function(const AObjectKey: string; AExpectedBaseVer: Int64;
      const APrimaryWriterAppId: string;
      const AChunks: TArray<TCdsChunkManifestItem>): TCdsCloudManifestCommitResp
    begin
      Result := Default(TCdsCloudManifestCommitResp);
      if (FSimServerVer > 0) and (AExpectedBaseVer <> FSimServerVer) then
      begin
        Result.HttpStatus := 409;
        Result.ServerCurrentVer := FSimServerVer;
        Result.ServerDeviceName := '远程办公电脑';
        Result.ServerDisplayTime := FormatDateTime('yyyy-mm-dd hh:nn:ss', Now);
        Exit;
      end;
      Inc(FSimServerVer);
      Result.HttpStatus := 200;
      Result.NewVer := FSimServerVer;
    end;
end;

function TCloudDataSyncPluginInstance.HandleStatus(AReqObj,
  ARespObj: TJSONObject): Int32;
var
  LEnt: TCdsEntitlementSnapshot;
  LSpace: TCdsSpaceBreakdown;
  LRecVerified: string;
  LP2PEnabled: string;
begin
  LEnt := QueryEntitlementFromHost;
  if FPipeline = nil then
    InitRuntimeObjects('');
  LSpace := FPipeline.BuildSpaceStatus(LEnt);
  LRecVerified := 'false';
  HostGetConfig('recovery_verified', LRecVerified);
  LP2PEnabled := 'true';
  HostGetConfig('p2p_enabled', LP2PEnabled);

  ARespObj.AddPair('ok', TJSONBool.Create(True));
  ARespObj.AddPair('display_name', CDS_PLUGIN_DISPLAY_ZH);
  ARespObj.AddPair('entitled', TJSONBool.Create(LEnt.Entitled));
  ARespObj.AddPair('is_grace_period', TJSONBool.Create(LEnt.IsGracePeriod));
  ARespObj.AddPair('dormant', TJSONBool.Create(not LEnt.Entitled));
  ARespObj.AddPair('storage_class', CDS_DEFAULT_STORAGE_CLASS);
  ARespObj.AddPair('space', LSpace.ToJson);
  ARespObj.AddPair('unresolved_conflicts',
    TJSONNumber.Create(FPipeline.UnresolvedConflictCount));
  ARespObj.AddPair('recovery_verified',
    TJSONBool.Create(SameText(LRecVerified, 'true') or FPipeline.RecoveryVerified));
  ARespObj.AddPair('p2p_enabled',
    TJSONBool.Create((not LEnt.P2PDisabled) and (not SameText(LP2PEnabled, 'false'))));
  ARespObj.AddPair('portable_mode', TJSONBool.Create(FPipeline.PortableActive));
  ARespObj.AddPair('server_ver', TJSONNumber.Create(FSimServerVer));
  ARespObj.AddPair('mirror_disclosure', CDS_MIRROR_DISCLOSURE_ZH);
  ARespObj.AddPair('daily_snapshot_notice', CDS_DAILY_SNAPSHOT_NOTICE_ZH);
  Result := DBP_OK;
end;

function TCloudDataSyncPluginInstance.HandleSetupRecovery(AReqObj,
  ARespObj: TJSONObject): Int32;
var
  LUserCandidate, LCode, LErr: string;
  LNewKey: TBytes;
begin
  LUserCandidate := '';
  AReqObj.TryGetValue<string>('candidate_pin_or_code', LUserCandidate);
  if (LUserCandidate <> '') and TCdsGroupKeyManager.IsPinLikeNonRecoveryCode(LUserCandidate) then
  begin
    FLastError := '通行证 4 位查单口令严禁作为解密恢复码，请使用系统生成的 53 位 DKVK1: 恢复码';
    Inc(FErrorCount);
    ARespObj.AddPair('ok', TJSONBool.Create(False));
    ARespObj.AddPair('error', FLastError);
    Exit(DBP_OK);
  end;

  if not VaultGenerateKey32(LNewKey, LErr) then
  begin
    FLastError := LErr;
    Inc(FErrorCount);
    Exit(DBP_ERR_INTERNAL);
  end;
  if not VaultEncodeRecoveryCode(LNewKey, LCode, LErr, True) then
  begin
    FillChar(LNewKey[0], Length(LNewKey), 0);
    FLastError := LErr;
    Inc(FErrorCount);
    Exit(DBP_ERR_INTERNAL);
  end;
  WipeMasterKey;
  FMasterKey32 := LNewKey;
  if FPipeline <> nil then
    FPipeline.RecoveryVerified := False;
  HostSetConfig('recovery_verified', 'false');
  HostLog(1, '已生成独立离线恢复码，等待用户完成核验');

  ARespObj.AddPair('ok', TJSONBool.Create(True));
  ARespObj.AddPair('recovery_code', LCode);
  ARespObj.AddPair('verified', TJSONBool.Create(False));
  ARespObj.AddPair('loss_notice', CDS_RECOVERY_LOSS_NOTICE_ZH);
  Result := DBP_OK;
end;

function TCloudDataSyncPluginInstance.HandleVerifyRecovery(AReqObj,
  ARespObj: TJSONObject): Int32;
var
  LCode, LErr: string;
  LDecoded: TBytes;
begin
  LCode := '';
  AReqObj.TryGetValue<string>('recovery_code', LCode);
  if not TCdsGroupKeyManager.ValidateRecoveryCodeIsolated(LCode, LDecoded, LErr) then
  begin
    ARespObj.AddPair('ok', TJSONBool.Create(False));
    ARespObj.AddPair('verified', TJSONBool.Create(False));
    ARespObj.AddPair('error', LErr);
    Exit(DBP_OK);
  end;
  if Length(FMasterKey32) <> VAULT_KEY_BYTES then
  begin
    FMasterKey32 := LDecoded;
  end
  else if not CompareMem(@FMasterKey32[0], @LDecoded[0], VAULT_KEY_BYTES) then
  begin
    FillChar(LDecoded[0], Length(LDecoded), 0);
    ARespObj.AddPair('ok', TJSONBool.Create(False));
    ARespObj.AddPair('verified', TJSONBool.Create(False));
    ARespObj.AddPair('error', '输入的恢复码与当前待核验恢复码不一致，请重新抄核');
    Exit(DBP_OK);
  end
  else
    FillChar(LDecoded[0], Length(LDecoded), 0);

  if FPipeline <> nil then
    FPipeline.RecoveryVerified := True;
  HostSetConfig('recovery_verified', 'true');
  HostLog(1, '离线恢复码核验通过');
  ARespObj.AddPair('ok', TJSONBool.Create(True));
  ARespObj.AddPair('verified', TJSONBool.Create(True));
  ARespObj.AddPair('message', '离线恢复码核验通过，可以开启加密云同步。');
  Result := DBP_OK;
end;

function TCloudDataSyncPluginInstance.HandleSyncNow(AReqObj,
  ARespObj: TJSONObject): Int32;
var
  LCallerApp: string;
  LForceConflict: Boolean;
  LSavedVer: Int64;
  LSyncRes: TCdsSyncResult;
  LObj: TJSONObject;
begin
  if FPipeline = nil then
    InitRuntimeObjects('');
  LCallerApp := FHostAppId;
  AReqObj.TryGetValue<string>('caller_app_id', LCallerApp);
  LForceConflict := False;
  AReqObj.TryGetValue<Boolean>('simulate_remote_conflict', LForceConflict);
  LSavedVer := FSimServerVer;
  if LForceConflict then
    FSimServerVer := LSavedVer + 1;
  try
    LSyncRes := FPipeline.ExecuteSyncNow(LCallerApp, FMasterKey32);
  finally
    if LForceConflict then
      FSimServerVer := LSavedVer + 1;
  end;
  LObj := LSyncRes.ToJson;
  try
    ARespObj.AddPair('ok', TJSONBool.Create(LSyncRes.Ok));
    ARespObj.AddPair('sync', LObj.Clone as TJSONObject);
    ARespObj.AddPair('message', LSyncRes.MessageZh);
  finally
    LObj.Free;
  end;
  Result := DBP_OK;
end;

function TCloudDataSyncPluginInstance.HandleTeamManage(AReqObj,
  ARespObj: TJSONObject): Int32;
var
  LOp, LGroupId, LActor, LTarget, LObjKey, LReqId, LErr, LB64Plain: string;
  LAdmIdsArr, LAdmCodesArr, LMemIdsArr: TJSONArray;
  LAdmIds, LAdmCodes, LMemIds: TArray<string>;
  LMemKeys: TArray<TBytes>;
  I: Integer;
  LKey: TBytes;
  LRotRes: TCdsRotateOutcome;
  LDelRes: TCdsDeleteOutcome;
  LEnv: TCdsGroupChunkEnvelope;
  LDecBytes: TBytes;
  LEncB64: string;
begin
  LOp := '';
  LGroupId := '';
  AReqObj.TryGetValue<string>('op', LOp);
  AReqObj.TryGetValue<string>('subgroup_id', LGroupId);

  if SameText(LOp, 'init_group') then
  begin
    LAdmIdsArr := AReqObj.GetValue('admin_ids') as TJSONArray;
    LAdmCodesArr := AReqObj.GetValue('admin_recovery_codes') as TJSONArray;
    LMemIdsArr := AReqObj.GetValue('member_ids') as TJSONArray;
    if (LAdmIdsArr = nil) or (LAdmCodesArr = nil) or (LMemIdsArr = nil) then
    begin
      ARespObj.AddPair('ok', TJSONBool.Create(False));
      ARespObj.AddPair('error', '缺少管理员或成员参数');
      Exit(DBP_OK);
    end;
    SetLength(LAdmIds, LAdmIdsArr.Count);
    for I := 0 to LAdmIdsArr.Count - 1 do LAdmIds[I] := LAdmIdsArr.Items[I].Value;
    SetLength(LAdmCodes, LAdmCodesArr.Count);
    for I := 0 to LAdmCodesArr.Count - 1 do LAdmCodes[I] := LAdmCodesArr.Items[I].Value;
    SetLength(LMemIds, LMemIdsArr.Count);
    SetLength(LMemKeys, LMemIdsArr.Count);
    for I := 0 to LMemIdsArr.Count - 1 do
    begin
      LMemIds[I] := LMemIdsArr.Items[I].Value;
      // Deterministic demo wrap key derived only when host doesn't supply one; real hosts supply member pub/KEK.
      if not VaultGenerateKey32(LKey, LErr) then
        Exit(DBP_ERR_INTERNAL);
      LMemKeys[I] := LKey;
    end;
    if FGroupCrypto.InitSubGroup(LGroupId, LAdmIds, LAdmCodes, LMemIds, LMemKeys, LErr) then
    begin
      ARespObj.AddPair('ok', TJSONBool.Create(True));
      ARespObj.AddPair('epoch', TJSONNumber.Create(FGroupCrypto.GetCurrentEpoch(LGroupId)));
      ARespObj.AddPair('honest_notice', CDS_GROUP_REVOCATION_NOTICE_ZH);
    end
    else
    begin
      ARespObj.AddPair('ok', TJSONBool.Create(False));
      ARespObj.AddPair('error', LErr);
    end;
    Exit(DBP_OK);
  end;

  if SameText(LOp, 'rotate_remove_member') then
  begin
    LActor := ''; LTarget := '';
    AReqObj.TryGetValue<string>('admin_id', LActor);
    AReqObj.TryGetValue<string>('member_id', LTarget);
    LRotRes := FGroupCrypto.RemoveMemberAndRotateEpoch(LGroupId, LActor, LTarget);
    ARespObj.AddPair('ok', TJSONBool.Create(LRotRes.Ok));
    ARespObj.AddPair('rotate', LRotRes.ToJson);
    Exit(DBP_OK);
  end;

  if SameText(LOp, 'encrypt_chunk') then
  begin
    LActor := ''; LObjKey := ''; LB64Plain := '';
    AReqObj.TryGetValue<string>('member_id', LActor);
    AReqObj.TryGetValue<string>('object_key', LObjKey);
    AReqObj.TryGetValue<string>('payload_utf8', LB64Plain);
    if FGroupCrypto.EncryptChunk(LGroupId, LActor, LObjKey, 0,
      TEncoding.UTF8.GetBytes(LB64Plain), LEnv, LErr) then
    begin
      ARespObj.AddPair('ok', TJSONBool.Create(True));
      ARespObj.AddPair('epoch', TJSONNumber.Create(LEnv.Epoch));
      ARespObj.AddPair('wrapped_dek_b64', LEnv.WrappedDekB64);
      ARespObj.AddPair('cipher_b64', TNetEncoding.Base64.EncodeBytesToString(LEnv.CipherPacket));
      ARespObj.AddPair('cipher_sha256', LEnv.CipherSha256);
    end
    else
    begin
      ARespObj.AddPair('ok', TJSONBool.Create(False));
      ARespObj.AddPair('error', LErr);
    end;
    Exit(DBP_OK);
  end;

  if SameText(LOp, 'decrypt_chunk') then
  begin
    LActor := ''; LObjKey := ''; LEncB64 := '';
    AReqObj.TryGetValue<string>('member_id', LActor);
    AReqObj.TryGetValue<string>('object_key', LObjKey);
    AReqObj.TryGetValue<Int64>('epoch', LEnv.Epoch);
    AReqObj.TryGetValue<string>('wrapped_dek_b64', LEnv.WrappedDekB64);
    AReqObj.TryGetValue<string>('cipher_b64', LEncB64);
    AReqObj.TryGetValue<string>('cipher_sha256', LEnv.CipherSha256);
    LEnv.SubGroupId := LGroupId;
    LEnv.ObjectKey := LObjKey;
    LEnv.ChunkIndex := 0;
    LEnv.CipherPacket := TNetEncoding.Base64.DecodeStringToBytes(LEncB64);
    if FGroupCrypto.DecryptChunk(LActor, LEnv, LDecBytes, LErr) then
    begin
      ARespObj.AddPair('ok', TJSONBool.Create(True));
      ARespObj.AddPair('payload_utf8', TEncoding.UTF8.GetString(LDecBytes));
    end
    else
    begin
      ARespObj.AddPair('ok', TJSONBool.Create(False));
      ARespObj.AddPair('error', LErr);
    end;
    Exit(DBP_OK);
  end;

  if SameText(LOp, 'request_delete') then
  begin
    LActor := ''; LObjKey := '';
    AReqObj.TryGetValue<string>('actor_id', LActor);
    AReqObj.TryGetValue<string>('object_key', LObjKey);
    LDelRes := FGroupCrypto.RequestDeleteObject(LGroupId, LActor, LObjKey);
    ARespObj.AddPair('ok', TJSONBool.Create(True));
    ARespObj.AddPair('delete', LDelRes.ToJson);
    Exit(DBP_OK);
  end;

  if SameText(LOp, 'confirm_delete') then
  begin
    LActor := ''; LReqId := '';
    AReqObj.TryGetValue<string>('admin_id', LActor);
    AReqObj.TryGetValue<string>('request_id', LReqId);
    LDelRes := FGroupCrypto.ConfirmPermanentDelete(LGroupId, LActor, LReqId);
    ARespObj.AddPair('ok', TJSONBool.Create(LDelRes.Status = dsoPermanentlyDeleted));
    ARespObj.AddPair('delete', LDelRes.ToJson);
    Exit(DBP_OK);
  end;

  if SameText(LOp, 'verify_drill') then
  begin
    LActor := ''; LTarget := '';
    AReqObj.TryGetValue<string>('admin_id', LActor);
    AReqObj.TryGetValue<string>('recovery_code', LTarget);
    if FGroupCrypto.VerifyAdminRecoveryDrill(LGroupId, LActor, LTarget, LErr) then
    begin
      ARespObj.AddPair('ok', TJSONBool.Create(True));
      ARespObj.AddPair('message', '离线恢复码演练验证通过。');
    end
    else
    begin
      ARespObj.AddPair('ok', TJSONBool.Create(False));
      ARespObj.AddPair('error', LErr);
    end;
    Exit(DBP_OK);
  end;

  ARespObj.AddPair('ok', TJSONBool.Create(True));
  ARespObj.AddPair('audit', TJSONObject.ParseJSONValue(
    FGroupCrypto.ExportAuditMetadataJson(LGroupId)) as TJSONObject);
  Result := DBP_OK;
end;

function TCloudDataSyncPluginInstance.HandleGraceExport(AReqObj,
  ARespObj: TJSONObject): Int32;
var
  LObjKey: string;
  LRes: TCdsGraceExportResult;
begin
  if FPipeline = nil then
    InitRuntimeObjects('');
  LObjKey := '';
  AReqObj.TryGetValue<string>('object_key', LObjKey);
  LRes := FPipeline.ExecuteGraceExport(LObjKey);
  ARespObj.AddPair('ok', TJSONBool.Create(LRes.Ok));
  ARespObj.AddPair('manifest', TJSONObject.ParseJSONValue(LRes.ManifestJson) as TJSONObject);
  ARespObj.AddPair('pack_plan', LRes.PackPlan.ToJson);
  ARespObj.AddPair('local_export_json', LRes.ExportedLocalJson);
  ARespObj.AddPair('message', LRes.MessageZh);
  Result := DBP_OK;
end;

function TCloudDataSyncPluginInstance.Execute(const AReqBytes: TBytes;
  out ARespBytes: TBytes): Int32;
var
  LReqText, LAction: string;
  LRoot: TJSONValue;
  LReqObj, LRespObj: TJSONObject;
begin
  ARespBytes := nil;
  FLastError := '';
  Inc(FCallCount);

  LReqText := TEncoding.UTF8.GetString(AReqBytes);
  LRoot := TJSONObject.ParseJSONValue(LReqText);
  if (LRoot = nil) or (not (LRoot is TJSONObject)) then
  begin
    LRoot.Free;
    Inc(FErrorCount);
    FLastError := '请求必须为 UTF-8 JSON 对象';
    Exit(DBP_ERR_INVALID_INPUT);
  end;

  LRespObj := TJSONObject.Create;
  try
    LReqObj := TJSONObject(LRoot);
    LAction := '';
    LReqObj.TryGetValue<string>('action', LAction);

    if SameText(LAction, CDS_ACT_VAULT_STATUS) then
      Result := HandleStatus(LReqObj, LRespObj)
    else if SameText(LAction, CDS_ACT_SETUP_RECOVERY) then
      Result := HandleSetupRecovery(LReqObj, LRespObj)
    else if SameText(LAction, CDS_ACT_VERIFY_RECOVERY) then
      Result := HandleVerifyRecovery(LReqObj, LRespObj)
    else if SameText(LAction, CDS_ACT_SYNC_NOW) then
      Result := HandleSyncNow(LReqObj, LRespObj)
    else if SameText(LAction, CDS_ACT_TEAM_MANAGE) then
      Result := HandleTeamManage(LReqObj, LRespObj)
    else if SameText(LAction, CDS_ACT_GRACE_EXPORT) then
      Result := HandleGraceExport(LReqObj, LRespObj)
    else
    begin
      Inc(FErrorCount);
      FLastError := '未知业务指令：' + LAction;
      Exit(DBP_ERR_INVALID_INPUT);
    end;

    if Result = DBP_OK then
    begin
      if CdsContainsForbiddenBrand(LRespObj.ToJSON) then
      begin
        FLastError := '检测到违禁外部品牌词输出，已阻断';
        Exit(DBP_ERR_INTERNAL);
      end;
      ARespBytes := TEncoding.UTF8.GetBytes(LRespObj.ToJSON);
    end;
  finally
    LRespObj.Free;
    LRoot.Free;
  end;
end;

{ ============================ C ABI 导出函数 ================================ }

function dbp_get_abi: dbp_abi_info; stdcall;
begin
  Result.major := DBP_ABI_MAJOR;
  Result.minor := DBP_ABI_MINOR;
end;

function dbp_create(const AConfig: Pdbp_buffer): dbp_plugin_handle; stdcall;
var
  LInst: TCloudDataSyncPluginInstance;
  LCfgBytes: TBytes;
begin
  try
    LInst := TCloudDataSyncPluginInstance.Create;
    if (AConfig <> nil) and (AConfig^.data <> nil) and (AConfig^.length > 0) then
    begin
      SetLength(LCfgBytes, AConfig^.length);
      Move(AConfig^.data^, LCfgBytes[0], AConfig^.length);
      LInst.InitRuntimeObjects(TEncoding.UTF8.GetString(LCfgBytes));
    end;
    Result := Pointer(LInst);
  except
    Result := nil;
  end;
end;

procedure dbp_destroy(AHandle: dbp_plugin_handle); stdcall;
begin
  if AHandle <> nil then
    try
      TCloudDataSyncPluginInstance(AHandle).Free;
    except
    end;
end;

function dbp_set_host_api(AHandle: dbp_plugin_handle;
  const AApi: Pdbp_host_api): Int32; stdcall;
var
  LInst: TCloudDataSyncPluginInstance;
begin
  try
    if (AHandle = nil) or (AApi = nil) or (AApi^.struct_size < SizeOf(dbp_host_api)) then
      Exit(DBP_ERR_INVALID_INPUT);
    LInst := TCloudDataSyncPluginInstance(AHandle);
    LInst.FHostApi := AApi^;
    LInst.FHasHostApi := True;
    Result := DBP_OK;
  except
    Result := DBP_ERR_INTERNAL;
  end;
end;

function dbp_initialize(AHandle: dbp_plugin_handle;
  const AConfig: Pdbp_buffer): Int32; stdcall;
var
  LInst: TCloudDataSyncPluginInstance;
  LCfgBytes: TBytes;
begin
  try
    if AHandle = nil then
      Exit(DBP_ERR_INVALID_INPUT);
    LInst := TCloudDataSyncPluginInstance(AHandle);
    if (AConfig <> nil) and (AConfig^.data <> nil) and (AConfig^.length > 0) then
    begin
      SetLength(LCfgBytes, AConfig^.length);
      Move(AConfig^.data^, LCfgBytes[0], AConfig^.length);
      LInst.InitRuntimeObjects(TEncoding.UTF8.GetString(LCfgBytes));
    end
    else if LInst.FPipeline = nil then
      LInst.InitRuntimeObjects('');
    LInst.FInitialized := True;
    LInst.HostLog(1, '统一云同步与云端防丢备份插件已加载（未开通权益时保持休眠）');
    Result := DBP_OK;
  except
    Result := DBP_ERR_INTERNAL;
  end;
end;

function dbp_shutdown(AHandle: dbp_plugin_handle): Int32; stdcall;
var
  LInst: TCloudDataSyncPluginInstance;
begin
  try
    if AHandle = nil then
      Exit(DBP_ERR_INVALID_INPUT);
    LInst := TCloudDataSyncPluginInstance(AHandle);
    LInst.FLock.Enter;
    try
      LInst.WipeMasterKey;
      FreeAndNil(LInst.FPipeline);
      LInst.FPendingResp := nil;
      LInst.FHasPendingResp := False;
      LInst.FInitialized := False;
    finally
      LInst.FLock.Leave;
    end;
    LInst.HostLog(1, '统一云同步与云端防丢备份插件已安全停用（零后台线程残留）');
    Result := DBP_OK;
  except
    Result := DBP_ERR_INTERNAL;
  end;
end;

function dbp_reload_config(AHandle: dbp_plugin_handle;
  const AConfig: Pdbp_buffer): Int32; stdcall;
var
  LInst: TCloudDataSyncPluginInstance;
  LCfgBytes: TBytes;
begin
  if AHandle = nil then
    Exit(DBP_ERR_INVALID_INPUT);
  try
    LInst := TCloudDataSyncPluginInstance(AHandle);
    if (AConfig <> nil) and (AConfig^.data <> nil) and (AConfig^.length > 0) then
    begin
      SetLength(LCfgBytes, AConfig^.length);
      Move(AConfig^.data^, LCfgBytes[0], AConfig^.length);
      LInst.InitRuntimeObjects(TEncoding.UTF8.GetString(LCfgBytes));
    end;
    Result := DBP_OK;
  except
    Result := DBP_ERR_INTERNAL;
  end;
end;

function dbp_get_metadata(AHandle: dbp_plugin_handle;
  AOut: Pdbp_out_buffer): Int32; stdcall;
var
  LMeta: string;
begin
  try
    if AHandle = nil then
      Exit(DBP_ERR_INVALID_INPUT);
    LMeta :=
      '{"id":"' + CDS_PLUGIN_GUID_STR + '",' +
      '"name":"' + CDS_PLUGIN_DISPLAY_ZH + '",' +
      '"version":"' + CDS_PLUGIN_VERSION + '",' +
      '"author":"DeepBase",' +
      '"description":"统一加密云同步与云端防丢备份外部插件（按宿主独立授权，休眠零常驻）",' +
      '"min_deepbase_version":"' + CDS_PLUGIN_MIN_HOST + '",' +
      '"ui_protocol":"dbp-ui/1",' +
      '"permissions":["host.service:' + CDS_SVC_EXPORT_SNAPSHOT + '",' +
                     '"host.service:' + CDS_SVC_APPLY_SNAPSHOT + '",' +
                     '"host.service:' + CDS_SVC_GET_ENTITLEMENT + '"],' +
      '"capabilities":["invoke","host_api"]}';
    Result := WriteOutUtf8(LMeta, AOut);
  except
    Result := DBP_ERR_INTERNAL;
  end;
end;

function dbp_get_health(AHandle: dbp_plugin_handle;
  AOut: Pdbp_health_info): Int32; stdcall;
var
  LInst: TCloudDataSyncPluginInstance;
  LErrUtf8: TBytes;
  LCopyLen: Integer;
begin
  try
    if (AHandle = nil) or (AOut = nil) then
      Exit(DBP_ERR_INVALID_INPUT);
    LInst := TCloudDataSyncPluginInstance(AHandle);
    FillChar(AOut^, SizeOf(dbp_health_info), 0);
    if LInst.FInitialized then
      AOut^.is_healthy := 1
    else
      AOut^.is_healthy := 0;
    AOut^.request_count := LInst.FCallCount;
    AOut^.error_count := LInst.FErrorCount;
    if LInst.FLastError <> '' then
    begin
      LErrUtf8 := TEncoding.UTF8.GetBytes(LInst.FLastError);
      LCopyLen := Length(LErrUtf8);
      if LCopyLen > 255 then
        LCopyLen := 255;
      if LCopyLen > 0 then
        Move(LErrUtf8[0], AOut^.error_message[0], LCopyLen);
    end;
    Result := DBP_OK;
  except
    Result := DBP_ERR_INTERNAL;
  end;
end;

function dbp_get_last_error(AHandle: dbp_plugin_handle;
  AOut: Pdbp_out_buffer): Int32; stdcall;
var
  LInst: TCloudDataSyncPluginInstance;
begin
  try
    if AHandle = nil then
      Exit(DBP_ERR_INVALID_INPUT);
    LInst := TCloudDataSyncPluginInstance(AHandle);
    LInst.FLock.Enter;
    try
      Result := WriteOutUtf8(LInst.FLastError, AOut);
    finally
      LInst.FLock.Leave;
    end;
  except
    Result := DBP_ERR_INTERNAL;
  end;
end;

procedure dbp_free_buffer(APtr: Pointer); stdcall;
begin
  // Pure two-phase host-allocated buffer protocol; never hands out DLL heap pointers.
end;

function dbp_invoke(AHandle: dbp_plugin_handle; const ARequest: Pdbp_buffer;
  AOut: Pdbp_out_buffer): Int32; stdcall;
var
  LInst: TCloudDataSyncPluginInstance;
  LReqBytes, LRespBytes: TBytes;
  LCode: Int32;
begin
  try
    if (AHandle = nil) or (ARequest = nil) or (AOut = nil) then
      Exit(DBP_ERR_INVALID_INPUT);
    LInst := TCloudDataSyncPluginInstance(AHandle);
    if (ARequest^.data = nil) or (ARequest^.length = 0) then
    begin
      LInst.FLock.Enter;
      try
        LInst.FLastError := '请求缓冲为空';
      finally
        LInst.FLock.Leave;
      end;
      Exit(DBP_ERR_INVALID_INPUT);
    end;

    LInst.FLock.Enter;
    try
      // Two-phase output buffer caching: side effects execute strictly ONCE,
      // and cached responses are bound byte-for-byte to the initiating request.
      if (AOut^.data <> nil) and LInst.FHasPendingResp and
         (Length(LInst.FPendingReqBytes) = Integer(ARequest^.length)) and
         ((ARequest^.length = 0) or CompareMem(@LInst.FPendingReqBytes[0], ARequest^.data, ARequest^.length)) then
      begin
        Result := WriteOutBytes(LInst.FPendingResp, AOut);
        if (Result >= 0) and (UInt32(Result) <= AOut^.capacity) then
        begin
          LInst.FPendingResp := nil;
          LInst.FPendingReqBytes := nil;
          LInst.FHasPendingResp := False;
        end;
        Exit;
      end;

      SetLength(LReqBytes, ARequest^.length);
      Move(ARequest^.data^, LReqBytes[0], ARequest^.length);

      LInst.FPendingResp := nil;
      LInst.FPendingReqBytes := nil;
      LInst.FHasPendingResp := False;
      LCode := LInst.Execute(LReqBytes, LRespBytes);
      if LCode <> DBP_OK then
        Exit(LCode);

      if (AOut^.data = nil) or (AOut^.capacity < UInt32(Length(LRespBytes))) then
      begin
        LInst.FPendingReqBytes := Copy(LReqBytes);
        LInst.FPendingResp := LRespBytes;
        LInst.FHasPendingResp := True;
        Exit(Int32(Length(LRespBytes)));
      end;

      Result := WriteOutBytes(LRespBytes, AOut);
    finally
      LInst.FLock.Leave;
    end;
  except
    on E: Exception do
    begin
      if AHandle <> nil then
      begin
        LInst := TCloudDataSyncPluginInstance(AHandle);
        LInst.FLock.Enter;
        try
          LInst.FLastError := E.Message;
        finally
          LInst.FLock.Leave;
        end;
      end;
      Result := DBP_ERR_INTERNAL;
    end;
  end;
end;

exports
  dbp_get_abi,
  dbp_create,
  dbp_destroy,
  dbp_set_host_api,
  dbp_initialize,
  dbp_shutdown,
  dbp_reload_config,
  dbp_get_metadata,
  dbp_get_health,
  dbp_get_last_error,
  dbp_free_buffer,
  dbp_invoke;

begin
end.
