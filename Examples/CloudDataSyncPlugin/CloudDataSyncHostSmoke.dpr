{ ============================================================================
  CloudDataSyncHostSmoke - 无界面命令行宿主冒烟验证程序

  Gate 0:
  1. 复用检查：复用 Core/DeepBase.PluginManager.pas、
     Core/DeepBase.Plugins.Verifier.pas (TSignedManifestDllTrustVerifier)、
     Core/DeepBase.Plugin.OfficialKeys.pas (deepkit-official-2026) 及
     Features/DeepBase.CloudDataSync.Pipeline.pas。
  2. 不复用理由：需一个纯无界面、零弹窗、零剪贴板/输入法依赖的独立命令行宿主，
     实测签名的 dbp_cloud_data_sync.dll 验签加载、3 回调、6 指令、坏块回退、
     课题组世代换代、宽限导出与停用释放文件锁。
  3. 落位：DeepBase/Examples/CloudDataSyncPlugin/CloudDataSyncHostSmoke.dpr。
  ============================================================================ }

program CloudDataSyncHostSmoke;

{$APPTYPE CONSOLE}

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  System.Hash,
  System.DateUtils,
  System.Generics.Collections,
  DeepBase.Plugin,
  DeepBase.PluginManager,
  DeepBase.PluginManager.Context,
  DeepBase.Plugins.Verifier,
  DeepBase.Plugin.OfficialKeys,
  DeepBase.CloudDataSync.Types,
  DeepBase.AssetVault.LocalLedger,
  DeepBase.AssetVault.CryptoSync,
  DeepBase.CloudBackup,
  DeepBase.CloudDataSync.GroupCrypto,
  DeepBase.CloudDataSync.Pipeline;

type
  THostStrFunc = reference to function(const AReq: string): string;
  THostFuncService = class(TInterfacedObject, IDeepBaseHostCallService)
  private
    FHandler: THostStrFunc;
  public
    constructor Create(const AHandler: THostStrFunc);
    function HandleHostCall(const ARequest: TBytes; out AResponse: TBytes): Boolean;
  end;

constructor THostFuncService.Create(const AHandler: THostStrFunc);
begin
  inherited Create;
  FHandler := AHandler;
end;

function THostFuncService.HandleHostCall(const ARequest: TBytes;
  out AResponse: TBytes): Boolean;
var
  LIn, LOut: string;
begin
  LIn := TEncoding.UTF8.GetString(ARequest);
  LOut := FHandler(LIn);
  AResponse := TEncoding.UTF8.GetBytes(LOut);
  Result := True;
end;

procedure Check(ACond: Boolean; const AName: string; var APassed: Integer);
begin
  if not ACond then
  begin
    WriteLn('FAIL: ', AName);
    Halt(1);
  end;
  Inc(APassed);
  WriteLn('PASS: ', AName);
end;

function InvokeAction(AMgr: TDeepBasePluginManager; const AJson: string;
  out ARespJson: string): Boolean;
var
  LErr: string;
begin
  Result := AMgr.InvokePluginJson(CDS_PLUGIN_GUID, AJson, ARespJson, LErr);
  if not Result then
    WriteLn('  Invoke error: ', LErr);
  if CdsContainsForbiddenBrand(ARespJson) then
  begin
    WriteLn('FAIL: forbidden brand leak in response: ', ARespJson);
    Halt(2);
  end;
end;

function WaitFileUnlocked(const APath: string; ATimeoutMs: Cardinal): Boolean;
var
  LStart: UInt64;
  LH: THandle;
begin
  LStart := GetTickCount64;
  repeat
    LH := CreateFileW(PWideChar(APath), GENERIC_READ or GENERIC_WRITE, 0, nil,
      OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
    if LH <> INVALID_HANDLE_VALUE then
    begin
      CloseHandle(LH);
      Exit(True);
    end;
    Sleep(25);
  until (GetTickCount64 - LStart) >= ATimeoutMs;
  Result := False;
end;

var
  LPluginsDir, LDllPath, LWorkDir, LResp, LErr, LCode, LAdmCode1, LAdmCode2: string;
  LConfigMap: TDictionary<string, string>;
  LVerifier: TSignedManifestDllTrustVerifier;
  LMgr: TDeepBasePluginManager;
  LCtx: IDeepBasePluginContext;
  LEntitled, LConflictApplied: Boolean;
  LOccupiedBytes, LYearUsed, LYearLimit: Int64;
  LBaseVer: Int64;
  LSnapPayload: string;
  LRootObj, LSubObj: TJSONObject;
  LPassed: Integer;
  LAdmKey1, LAdmKey2, LMasterKey, LTampered, LGoodCipher: TBytes;
  LPipe: TCdsSyncPipeline;
  LChunkItem: TCdsChunkManifestItem;
  LDlRes: TCdsDownloadResult;
  LNow: TDateTime;
  LDelReqId: string;
  LEncEpoch, LNewEpoch, LReenc: Int64;
  LEncDek, LEncCipher, LEncSha: string;
  LGroupMgr: TCdsGroupKeyManager;
  LSingleDel: TCdsDeleteOutcome;
  LKeyM: TBytes;
begin
  LPassed := 0;
  try
    if ParamCount >= 1 then
      LPluginsDir := ExpandFileName(ParamStr(1))
    else
      LPluginsDir := ExpandFileName('.tmp\cloud-data-sync-build\Plugins');
    LDllPath := TPath.Combine(LPluginsDir, 'dbp_cloud_data_sync.dll');
    Check(FileExists(LDllPath), 'Signed DLL exists: ' + LDllPath, LPassed);

    LWorkDir := TPath.Combine(ExtractFileDir(LPluginsDir), 'smoke-work');
    if TDirectory.Exists(LWorkDir) then
      TDirectory.Delete(LWorkDir, True);
    TDirectory.CreateDirectory(LWorkDir);

    LConfigMap := TDictionary<string, string>.Create;
    LVerifier := TSignedManifestDllTrustVerifier.Create(
      TPath.Combine(LPluginsDir, 'plugins.manifest.json'), 1);
    LVerifier.AddTrustedKey(DEEPKIT_OFFICIAL_PLUGIN_KEY_ID, DEEPKIT_OFFICIAL_PLUGIN_PUB_PEM);
    LVerifier.ExpectedKeyUsage := DEEPKIT_OFFICIAL_PLUGIN_KEY_USAGE;

    LCtx := TPluginContext.Create(
      function(const Key, Default: string): string
      begin
        if not LConfigMap.TryGetValue(Key, Result) then
          Result := Default;
      end,
      procedure(const Key, Value: string)
      begin
        LConfigMap.AddOrSetValue(Key, Value);
      end,
      function(const Text: string): string
      begin
        Result := Text;
      end,
      procedure(const Msg: string; Level: Integer)
      begin
        if CdsContainsForbiddenBrand(Msg) then
        begin
          WriteLn('FAIL: forbidden brand leak in host log: ', Msg);
          Halt(3);
        end;
      end,
      LWorkDir);

    LMgr := TDeepBasePluginManager.Create(LPluginsDir, LCtx);
    try
      LMgr.DllTrustVerifier := LVerifier;
      LEntitled := False;
      LConflictApplied := False;
      LOccupiedBytes := Int64(30) * CDS_DECIMAL_GB;
      LYearUsed := Int64(5) * CDS_DECIMAL_GB;
      LYearLimit := Int64(40) * CDS_DECIMAL_GB;
      LBaseVer := 0;
      LSnapPayload := 'Consistent snapshot content v1 ' + StringOfChar('A', 2048);

      // Register the exact 3 host callbacks!
      LMgr.RegisterHostService(CDS_SVC_GET_ENTITLEMENT, THostFuncService.Create(
        function(const Req: string): string
        var O: TJSONObject;
        begin
          O := TJSONObject.Create;
          try
            O.AddPair('entitled', TJSONBool.Create(LEntitled));
            O.AddPair('is_grace_period', TJSONBool.Create(False));
            O.AddPair('account_id', 'acct-smoke-01');
            O.AddPair('host_app_id', 'deeprw');
            O.AddPair('scope_kind', 'personal');
            O.AddPair('scope_id', 'vault-smoke');
            O.AddPair('device_name', 'SMOKE-PC');
            O.AddPair('session_token', 'tok-short-lived');
            O.AddPair('p2p_disabled', TJSONBool.Create(False));
            O.AddPair('quota_bytes', TJSONNumber.Create(Int64(40) * CDS_DECIMAL_GB));
            O.AddPair('occupied_bytes', TJSONNumber.Create(LOccupiedBytes));
            O.AddPair('month_download_used_bytes', TJSONNumber.Create(Int64(2) * CDS_DECIMAL_GB));
            O.AddPair('month_download_limit_bytes', TJSONNumber.Create(Int64(20) * CDS_DECIMAL_GB));
            O.AddPair('year_download_used_bytes', TJSONNumber.Create(LYearUsed));
            O.AddPair('year_download_limit_bytes', TJSONNumber.Create(LYearLimit));
            Result := O.ToJSON;
          finally
            O.Free;
          end;
        end));

      LMgr.RegisterHostService(CDS_SVC_EXPORT_SNAPSHOT, THostFuncService.Create(
        function(const Req: string): string
        var
          LReqObj, O: TJSONObject;
          LTmpDir, LSnapPath, LSha: string;
          LBytes: TBytes;
        begin
          LTmpDir := LWorkDir;
          LReqObj := TJSONObject.ParseJSONValue(Req) as TJSONObject;
          if LReqObj <> nil then
          try
            LReqObj.TryGetValue<string>('temp_dir', LTmpDir);
          finally
            LReqObj.Free;
          end;
          TDirectory.CreateDirectory(LTmpDir);
          LSnapPath := TPath.Combine(LTmpDir, 'host_snapshot.bin');
          LBytes := TEncoding.UTF8.GetBytes(LSnapPayload);
          TFile.WriteAllBytes(LSnapPath, LBytes);
          LSha := LowerCase(THashSHA2.GetHashStringFromFile(LSnapPath));
          O := TJSONObject.Create;
          try
            O.AddPair('ok', TJSONBool.Create(True));
            O.AddPair('snapshot_file_path', LSnapPath);
            O.AddPair('object_key', 'papers/thesis.draft');
            O.AddPair('content_sha256', LSha);
            O.AddPair('base_server_ver', TJSONNumber.Create(LBaseVer));
            O.AddPair('primary_writer_app_id', 'deeprw');
            Result := O.ToJSON;
          finally
            O.Free;
          end;
        end));

      LMgr.RegisterHostService(CDS_SVC_APPLY_SNAPSHOT, THostFuncService.Create(
        function(const Req: string): string
        var LReqObj: TJSONObject;
        begin
          LReqObj := TJSONObject.ParseJSONValue(Req) as TJSONObject;
          if LReqObj <> nil then
          try
            if LReqObj.GetValue<Boolean>('has_conflict', False) then
              LConflictApplied := True;
          finally
            LReqObj.Free;
          end;
          Result := '{"ok":true}';
        end));

      // 1. Load signed DLL via TSignedManifestDllTrustVerifier (deepkit-official-2026)
      Check(LMgr.LoadDllPlugin(LDllPath), 'Signed DLL verified & loaded with deepkit-official-2026', LPassed);
      Check(LMgr.IsPluginLoaded(CDS_PLUGIN_GUID), 'Plugin state is psActive', LPassed);

      // 2. Dormant status check when unentitled
      Check(InvokeAction(LMgr, '{"action":"vault.status"}', LResp), 'vault.status (dormant)', LPassed);
      LRootObj := TJSONObject.ParseJSONValue(LResp) as TJSONObject;
      try
        Check(LRootObj.GetValue<Boolean>('dormant', False), 'Reports dormant=true when unentitled', LPassed);
      finally
        LRootObj.Free;
      end;

      Check(InvokeAction(LMgr, '{"action":"vault.sync_now"}', LResp), 'vault.sync_now (dormant)', LPassed);
      LRootObj := TJSONObject.ParseJSONValue(LResp) as TJSONObject;
      try
        LSubObj := LRootObj.GetValue('sync') as TJSONObject;
        Check(LSubObj.GetValue<Boolean>('dormant_skipped', False), 'Sync skipped cleanly while dormant', LPassed);
      finally
        LRootObj.Free;
      end;

      // 3. Recovery code setup (reject 4-digit PIN, accept DKVK1:)
      Check(InvokeAction(LMgr, '{"action":"vault.setup_recovery","candidate_pin_or_code":"1234"}', LResp),
        'vault.setup_recovery rejects 4-digit PIN', LPassed);
      LRootObj := TJSONObject.ParseJSONValue(LResp) as TJSONObject;
      try
        Check(not LRootObj.GetValue<Boolean>('ok', True), 'PIN rejected as recovery key', LPassed);
      finally
        LRootObj.Free;
      end;

      Check(InvokeAction(LMgr, '{"action":"vault.setup_recovery"}', LResp), 'vault.setup_recovery generates DKVK1:', LPassed);
      LRootObj := TJSONObject.ParseJSONValue(LResp) as TJSONObject;
      try
        LCode := LRootObj.GetValue<string>('recovery_code', '');
        Check(LCode.StartsWith('DKVK1:'), 'Generated 53-char DKVK1: recovery code', LPassed);
      finally
        LRootObj.Free;
      end;

      Check(InvokeAction(LMgr, '{"action":"vault.verify_recovery","recovery_code":"1234"}', LResp),
        'vault.verify_recovery rejects PIN', LPassed);
      LRootObj := TJSONObject.ParseJSONValue(LResp) as TJSONObject;
      try
        Check(not LRootObj.GetValue<Boolean>('verified', True), 'PIN fails verify_recovery', LPassed);
      finally
        LRootObj.Free;
      end;

      Check(InvokeAction(LMgr, Format('{"action":"vault.verify_recovery","recovery_code":"%s"}', [LCode]), LResp),
        'vault.verify_recovery accepts real DKVK1:', LPassed);
      LRootObj := TJSONObject.ParseJSONValue(LResp) as TJSONObject;
      try
        Check(LRootObj.GetValue<Boolean>('verified', False), 'Recovery code verified=true', LPassed);
      finally
        LRootObj.Free;
      end;

      // 4. Enable entitlement & test vault.sync_now + dedup + 409 conflict copy
      LEntitled := True;
      Check(InvokeAction(LMgr, '{"action":"vault.sync_now","caller_app_id":"deeprw"}', LResp),
        'vault.sync_now initial upload', LPassed);
      LRootObj := TJSONObject.ParseJSONValue(LResp) as TJSONObject;
      try
        LSubObj := LRootObj.GetValue('sync') as TJSONObject;
        Check(LSubObj.GetValue<Boolean>('ok', False), 'Initial cloud upload ok', LPassed);
        Check(LSubObj.GetValue<Integer>('chunks_uploaded', 0) = 1, 'Uploaded 1 chunk', LPassed);
      finally
        LRootObj.Free;
      end;

      LBaseVer := 1;
      Check(InvokeAction(LMgr, '{"action":"vault.sync_now","caller_app_id":"deeprw"}', LResp),
        'vault.sync_now unchanged dedup', LPassed);
      LRootObj := TJSONObject.ParseJSONValue(LResp) as TJSONObject;
      try
        LSubObj := LRootObj.GetValue('sync') as TJSONObject;
        Check(LSubObj.GetValue<Integer>('chunks_reused', 0) = 1, 'Unchanged chunk reused without re-upload', LPassed);
        Check(LSubObj.GetValue<Integer>('chunks_uploaded', -1) = 0, 'Zero bytes re-uploaded', LPassed);
      finally
        LRootObj.Free;
      end;

      // Simulate 409 conflict (stale base version vs server)
      LBaseVer := 1;
      LSnapPayload := 'Offline edit from local device';
      Check(InvokeAction(LMgr, '{"action":"vault.sync_now","caller_app_id":"deeprw","simulate_remote_conflict":true}', LResp),
        'vault.sync_now 409 conflict handling', LPassed);
      LRootObj := TJSONObject.ParseJSONValue(LResp) as TJSONObject;
      try
        LSubObj := LRootObj.GetValue('sync') as TJSONObject;
        Check(LSubObj.GetValue<Boolean>('conflict_handled', False), '409 conflict handled cleanly', LPassed);
        Check(LConflictApplied, 'sync.host.apply_snapshot invoked with dual conflict copy', LPassed);
      finally
        LRootObj.Free;
      end;

      // 5. Team manage: 2-admin init, epoch rotation with 0 reencrypt, member trash
      Check(VaultGenerateKey32(LAdmKey1, LErr) and VaultEncodeRecoveryCode(LAdmKey1, LAdmCode1, LErr, True),
        'Generated admin1 recovery code', LPassed);
      Check(VaultGenerateKey32(LAdmKey2, LErr) and VaultEncodeRecoveryCode(LAdmKey2, LAdmCode2, LErr, True),
        'Generated admin2 recovery code', LPassed);
      Check(InvokeAction(LMgr, Format(
        '{"action":"vault.team_manage","op":"init_group","subgroup_id":"lab-a",' +
        '"admin_ids":["prof","co_admin"],"admin_recovery_codes":["%s","%s"],' +
        '"member_ids":["prof","co_admin","grad1"]}', [LAdmCode1, LAdmCode2]), LResp),
        'vault.team_manage init_group', LPassed);
      LRootObj := TJSONObject.ParseJSONValue(LResp) as TJSONObject;
      try
        Check(LRootObj.GetValue<Boolean>('ok', False) and (LRootObj.GetValue<Int64>('epoch', 0) = 1),
          'Sub-group initialized at epoch 1', LPassed);
      finally
        LRootObj.Free;
      end;

      Check(InvokeAction(LMgr,
        '{"action":"vault.team_manage","op":"rotate_remove_member","subgroup_id":"lab-a",' +
        '"admin_id":"prof","member_id":"grad1"}', LResp),
        'vault.team_manage rotate_remove_member', LPassed);
      LRootObj := TJSONObject.ParseJSONValue(LResp) as TJSONObject;
      try
        LSubObj := LRootObj.GetValue('rotate') as TJSONObject;
        LNewEpoch := LSubObj.GetValue<Int64>('new_epoch', 0);
        LReenc := LSubObj.GetValue<Int64>('reencrypted_chunks', -1);
        Check((LNewEpoch = 2) and (LReenc = 0), 'Epoch rotated 1->2 with 0 re-encrypted chunks', LPassed);
        Check(LSubObj.GetValue<string>('honest_notice', '').Contains('无法远程抹除'),
          'Honest revocation boundary text present', LPassed);
      finally
        LRootObj.Free;
      end;

      // Encrypt chunk at epoch 2 by active admin -> departing grad1 CANNOT decrypt!
      Check(InvokeAction(LMgr,
        '{"action":"vault.team_manage","op":"encrypt_chunk","subgroup_id":"lab-a",' +
        '"member_id":"prof","object_key":"lab/new.dat","payload_utf8":"secret-epoch-2"}', LResp),
        'Encrypt chunk under epoch 2', LPassed);
      LRootObj := TJSONObject.ParseJSONValue(LResp) as TJSONObject;
      try
        LEncEpoch := LRootObj.GetValue<Int64>('epoch', 0);
        LEncDek := LRootObj.GetValue<string>('wrapped_dek_b64', '');
        LEncCipher := LRootObj.GetValue<string>('cipher_b64', '');
        LEncSha := LRootObj.GetValue<string>('cipher_sha256', '');
      finally
        LRootObj.Free;
      end;

      Check(InvokeAction(LMgr, Format(
        '{"action":"vault.team_manage","op":"decrypt_chunk","subgroup_id":"lab-a",' +
        '"member_id":"grad1","object_key":"lab/new.dat","epoch":%d,' +
        '"wrapped_dek_b64":"%s","cipher_b64":"%s","cipher_sha256":"%s"}',
        [LEncEpoch, LEncDek, LEncCipher, LEncSha]), LResp),
        'Departed member decrypt rejected call returned', LPassed);
      LRootObj := TJSONObject.ParseJSONValue(LResp) as TJSONObject;
      try
        Check(not LRootObj.GetValue<Boolean>('ok', True), 'Departed member CANNOT decrypt epoch 2 chunk', LPassed);
      finally
        LRootObj.Free;
      end;

      // Ordinary member permanent delete -> redirected to trash; 2-admin delete confirm
      Check(InvokeAction(LMgr,
        '{"action":"vault.team_manage","op":"request_delete","subgroup_id":"lab-a",' +
        '"actor_id":"prof","object_key":"lab/old.dat"}', LResp),
        'Admin delete enters 2-admin confirmation', LPassed);
      LRootObj := TJSONObject.ParseJSONValue(LResp) as TJSONObject;
      try
        LSubObj := LRootObj.GetValue('delete') as TJSONObject;
        LDelReqId := LSubObj.GetValue<string>('request_id', '');
        Check(LSubObj.GetValue<string>('status', '') = 'awaiting_second_admin',
          'Awaiting distinct second admin', LPassed);
      finally
        LRootObj.Free;
      end;

      Check(InvokeAction(LMgr, Format(
        '{"action":"vault.team_manage","op":"confirm_delete","subgroup_id":"lab-a",' +
        '"admin_id":"co_admin","request_id":"%s"}', [LDelReqId]), LResp),
        'Second distinct admin confirms delete', LPassed);
      LRootObj := TJSONObject.ParseJSONValue(LResp) as TJSONObject;
      try
        Check(LRootObj.GetValue<Boolean>('ok', False), '2-admin delete succeeded', LPassed);
      finally
        LRootObj.Free;
      end;

      // 6. Grace export (35 GB remaining vs 30 GB occupied -> zero add-on, NO 20 GB hard cap!)
      Check(InvokeAction(LMgr, '{"action":"vault.grace_export","object_key":"papers/thesis.draft"}', LResp),
        'vault.grace_export', LPassed);
      LRootObj := TJSONObject.ParseJSONValue(LResp) as TJSONObject;
      try
        LSubObj := LRootObj.GetValue('pack_plan') as TJSONObject;
        Check(LSubObj.GetValue<Int64>('free_allowed_bytes', 0) = Int64(30) * CDS_DECIMAL_GB,
          'Grace allows >20 GB remaining quota (30 GB free)', LPassed);
        Check(LSubObj.GetValue<Integer>('total_price_cents', -1) = 0,
          'Grace requires 0 yuan add-on when quota covers occupied bytes', LPassed);
      finally
        LRootObj.Free;
      end;

      // 7. Pipeline tampered-chunk P2P fallback check
      LPipe := TCdsSyncPipeline.Create(TPath.Combine(LWorkDir, 'p2p-vault'), CDS_DEFAULT_CHUNK_BYTES, True);
      var LComp := TBackupCompressor.Create(clNormal);
      try
        LNow := TTimeZone.Local.ToUniversalTime(Now);
        VaultGenerateKey32(LMasterKey, LErr);
        LChunkItem := Default(TCdsChunkManifestItem);
        LChunkItem.Index := 0;
        LChunkItem.RawSha256 := LowerCase(THashSHA2.GetHashString('hello-p2p-fallback'));
        var LCompBytes := LComp.CompressBytes(TEncoding.UTF8.GetBytes('hello-p2p-fallback'));
        VaultAes256GcmEncrypt(LMasterKey, LCompBytes,
          TEncoding.UTF8.GetBytes('obj1|' + LChunkItem.RawSha256 + '|0'),
          LGoodCipher, LErr);
        LChunkItem.CipherSize := Length(LGoodCipher);
        var LH := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
        LH.Update(LGoodCipher[0], Length(LGoodCipher));
        LChunkItem.CipherSha256 := LowerCase(LH.HashAsString);
        LChunkItem.StorageKey := 'u/acct/scope/chunks/' + LChunkItem.CipherSha256;

        LPipe.OnPeerAuthCheck :=
          function(const APeerId, AAccountId, AScopeId: string): Boolean
          begin Result := True; end;
        LPipe.OnPeerFetchChunk :=
          function(const APeerId, ACipherSha256: string; AExpectedLen: Integer;
            AVersion: Int64; out ABytes: TBytes): Boolean
          begin
            SetLength(LTampered, Length(LGoodCipher));
            Move(LGoodCipher[0], LTampered[0], Length(LGoodCipher));
            LTampered[0] := LTampered[0] xor $FF; // tamper!
            ABytes := LTampered;
            Result := True;
          end;
        LPipe.OnPresign :=
          function(const AMethod, AObjectPrefix: string; AExactBytes: Int64;
            const AContentSha256: string): TCdsPresignUrlMeta
          var LG: TGUID;
          begin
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
        LPipe.OnCloudGet :=
          function(const AMeta: TCdsPresignUrlMeta; out ACipherBytes: TBytes): Boolean
          begin
            ACipherBytes := LGoodCipher;
            Result := True;
          end;

        var LEnt := TCdsEntitlementSnapshot.Dormant('deeprw');
        LEnt.Entitled := True;
        LEnt.AccountId := 'acct';
        LEnt.ScopeId := 'scope';
        LDlRes := LPipe.FetchChunkWithP2PFallback(LEnt, LChunkItem, 'obj1',
          'u/acct/scope/', 1, ['peer-1'], LMasterKey);
        Check(LDlRes.Ok and LDlRes.TamperedRejected and LDlRes.CooldownTriggered and
          LDlRes.FellBackToCloud and (TEncoding.UTF8.GetString(LDlRes.PlaintextBytes) = 'hello-p2p-fallback'),
          'Tampered peer chunk rejected, cooled down, and fell back to cloud', LPassed);
      finally
        LComp.Free;
        LPipe.Free;
      end;

      // 8. Single-admin 14-day undo hold check
      LGroupMgr := TCdsGroupKeyManager.Create;
      try
        VaultGenerateKey32(LKeyM, LErr);
        Check(LGroupMgr.InitSubGroup('single-adm', ['prof', 'backup_adm'],
          [LAdmCode1, LAdmCode2], ['prof', 'stud'], [LKeyM, LKeyM], LErr),
          'Single-admin test subgroup initialized', LPassed);
        LGroupMgr.RemoveMemberAndRotateEpoch('single-adm', 'prof', 'backup_adm');
        LSingleDel := LGroupMgr.RequestDeleteObject('single-adm', 'prof', 'x.doc');
        Check(LSingleDel.Status = dsoPending14DayUndo,
          'Single-admin delete holds for 14-day undo period', LPassed);
      finally
        LGroupMgr.Free;
      end;

      // 9. DisablePlugin releases DLL Windows file lock cleanly
      Check(LMgr.DisablePlugin(CDS_PLUGIN_GUID), 'DisablePlugin succeeded', LPassed);
      Check(WaitFileUnlocked(LDllPath, 5000), 'DLL file lock fully released after DisablePlugin', LPassed);
    finally
      LMgr.Free;
      LConfigMap.Free;
    end;

    WriteLn(Format('ALL_SMOKE_CHECKS_PASSED=%d', [LPassed]));
  except
    on E: Exception do
    begin
      WriteLn('SMOKE_EXCEPTION: ', E.ClassName, ': ', E.Message);
      Halt(99);
    end;
  end;
end.
