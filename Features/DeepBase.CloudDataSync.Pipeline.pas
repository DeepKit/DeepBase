{ ============================================================================
  DeepBase.CloudDataSync.Pipeline - Snapshot, Chunked E2EE Upload & P2P Saver

  Gate 0:
  1. 复用检查：直接复用 LocalLedger、AssetVault.CryptoSync、Sync.Engine、
     Sync.StateStore、Sync.WanTransport (TDbWanTokenBucket)、Cloud.Storage
     (ICloudStorageClient)、CloudBackup (TBackupCompressor) 与 Portable。
  2. 不复用理由：上述模块各自独立，尚无将「一致快照回调 -> 1-4 MB 增量分块
     去重 -> 压缩加密 -> 15 分钟一次性预签名上传 -> 乐观版本锁/409 双份副本 ->
     静默 P2P 省流与坏块回退云端」串成单线程无常驻后台的统一流水线编排器。
  3. 落位：DeepBase/Features/DeepBase.CloudDataSync.Pipeline.pas（Layout Features/）。
  ============================================================================ }

unit DeepBase.CloudDataSync.Pipeline;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Generics.Collections,
  System.SyncObjs,
  System.JSON,
  System.Hash,
  System.DateUtils,
  DeepBase.Portable,
  DeepBase.AssetVault.LocalLedger,
  DeepBase.AssetVault.CryptoSync,
  DeepBase.Sync.Types,
  DeepBase.Sync.StateStore,
  DeepBase.Sync.Engine,
  DeepBase.Sync.WanTransport,
  DeepBase.Cloud.Storage,
  DeepBase.CloudBackup,
  DeepBase.CloudDataSync.Types,
  DeepBase.CloudDataSync.GroupCrypto;

type
  TCdsChunkManifestItem = record
    Index: Integer;
    RawOffset: Int64;
    RawSize: Integer;
    RawSha256: string;
    CipherSize: Integer;
    CipherSha256: string;
    StorageKey: string;
  end;

  TCdsSnapshotExportResp = record
    Ok: Boolean;
    SnapshotFilePath: string;
    ObjectKey: string;
    ContentSha256: string;
    BaseServerVer: Int64;
    PrimaryWriterAppId: string;
    ErrorMessage: string;
  end;

  TCdsCloudManifestCommitResp = record
    HttpStatus: Integer; // 200 ok, 409 conflict, 413/507 quota full
    NewVer: Int64;
    ServerCurrentVer: Int64;
    ServerDeviceName: string;
    ServerDisplayTime: string;
    ServerPlaintextBytes: TBytes;
    ErrorMessage: string;
  end;

  TCdsHostExportSnapshotFunc = reference to function(const ATempDir: string): TCdsSnapshotExportResp;
  TCdsHostApplySnapshotFunc = reference to function(const AObjectKey, AFilePath,
    AExpectedSha256: string; AHasConflict: Boolean;
    const AConflict: TCdsConflictCopyInfo): Boolean;
  TCdsHostGetEntitlementFunc = reference to function: TCdsEntitlementSnapshot;

  TCdsPresignProviderFunc = reference to function(const AMethod, AObjectPrefix: string;
    AExactBytes: Int64; const AContentSha256: string): TCdsPresignUrlMeta;
  TCdsCloudPutFunc = reference to function(const AMeta: TCdsPresignUrlMeta;
    const ACipherBytes: TBytes): Boolean;
  TCdsCloudGetFunc = reference to function(const AMeta: TCdsPresignUrlMeta;
    out ACipherBytes: TBytes): Boolean;
  TCdsCloudCommitManifestFunc = reference to function(const AObjectKey: string;
    AExpectedBaseVer: Int64; const APrimaryWriterAppId: string;
    const AChunks: TArray<TCdsChunkManifestItem>): TCdsCloudManifestCommitResp;

  TCdsPeerAuthCheckFunc = reference to function(const APeerId, AAccountId,
    AScopeId: string): Boolean;
  TCdsPeerFetchChunkFunc = reference to function(const APeerId, ACipherSha256: string;
    AExpectedLen: Integer; AVersion: Int64; out ABytes: TBytes): Boolean;

  TCdsSyncResult = record
    Ok: Boolean;
    DormantSkipped: Boolean;
    ConflictHandled: Boolean;
    QuotaFullPending: Boolean;
    ChunksTotal: Integer;
    ChunksReused: Integer;
    ChunksUploaded: Integer;
    BytesUploaded: Int64;
    NewServerVer: Int64;
    ConflictInfo: TCdsConflictCopyInfo;
    MessageZh: string;
    function ToJson: TJSONObject;
  end;

  TCdsDownloadResult = record
    Ok: Boolean;
    UsedP2P: Boolean;
    FellBackToCloud: Boolean;
    TamperedRejected: Boolean;
    CooldownTriggered: Boolean;
    PlaintextBytes: TBytes;
    MessageZh: string;
  end;

  TCdsGraceExportResult = record
    Ok: Boolean;
    ManifestJson: string;
    ExportedLocalJson: string;
    PackPlan: TCdsGracePackPlan;
    MessageZh: string;
  end;

  /// <summary>
  /// Adapter helper binding DeepBase.Cloud.Storage.ICloudStorageClient
  /// to the pipeline presign/put/get callbacks (Standard storage class only).
  /// </summary>
  TCdsCloudStorageBridge = class
  private
    FClient: ICloudStorageClient;
    FBucket: string;
    FStorageClass: TStorageClass;
  public
    constructor Create(const AClient: ICloudStorageClient; const ABucket: string);
    function PutChunkDirect(const AKey: string; const ABytes: TBytes): Boolean;
    function GetChunkDirect(const AKey: string; out ABytes: TBytes): Boolean;
    function BuildPresignedUrl(const AKey: string;
      AExpiresSec: Integer = CDS_PRESIGN_TTL_SECONDS): string;
    property StorageClass: TStorageClass read FStorageClass;
  end;

  TCdsPeerCooldownState = record
    FailCount: Integer;
    CooldownUntilUtc: TDateTime;
  end;

  TCdsCompletedChunkMeta = record
    CipherSize: Integer;
    CipherSha256: string;
  end;

  TCdsSyncPipeline = class
  private
    FLock: TCriticalSection;
    FVaultDir: string;
    FWorkTempDir: string;
    FChunkSize: Integer;
    FLedger: TLocalAssetLedger;
    FStateStore: TDbSyncStateStore;
    FCompressor: TBackupCompressor;
    FTokenBucket: TDbWanTokenBucket;
    FPortableActive: Boolean;
    FUsedPresignNonces: TDictionary<string, Boolean>;
    FPrevChunkMap: TDictionary<string, TCdsChunkManifestItem>; // RawSha256 -> prior cipher item
    FCompletedChunkMeta: TDictionary<string, TCdsCompletedChunkMeta>; // object|whole|raw -> cipher meta
    FPeerCooldowns: TDictionary<string, TCdsPeerCooldownState>; // peer|cipherSha
    FMonotonicConflictSeq: Int64;
    FUnresolvedConflicts: TList<TCdsConflictCopyInfo>;
    FConfigStore: TDictionary<string, string>;
    FRecoveryVerified: Boolean;

    { Injectable callbacks (zero network or registry when unassigned) }
    FOnExportSnapshot: TCdsHostExportSnapshotFunc;
    FOnApplySnapshot: TCdsHostApplySnapshotFunc;
    FOnGetEntitlement: TCdsHostGetEntitlementFunc;
    FOnPresign: TCdsPresignProviderFunc;
    FOnCloudPut: TCdsCloudPutFunc;
    FOnCloudGet: TCdsCloudGetFunc;
    FOnCommitManifest: TCdsCloudCommitManifestFunc;
    FOnPeerAuthCheck: TCdsPeerAuthCheckFunc;
    FOnPeerFetchChunk: TCdsPeerFetchChunkFunc;
    FNowUtcFunc: TFunc<TDateTime>;

    function NowUtc: TDateTime;
    function ConsumePresignNonceLocked(const ANonce: string): Boolean;
    function CheckPeerCooldownLocked(const AKey: string; ANowUtc: TDateTime;
      out AReason: string): Boolean;
    procedure RecordPeerFailureLocked(const AKey: string; ANowUtc: TDateTime);
    procedure LoadSeqFromDisk;
    procedure SaveSeqToDisk;
    procedure LoadCompletedChunkMetaFromDisk;
    procedure SaveCompletedChunkMetaToDisk;
    function ChunkCkptKey(const AObjectKey, AWholeSha, ARawSha: string): string;
    function WriteConflictCopyDurable(const ATargetPath: string;
      const ABytes: TBytes; out ASha256: string): Boolean;
  public
    constructor Create(const AVaultDir: string = '';
      AChunkSize: Integer = CDS_DEFAULT_CHUNK_BYTES;
      AForcePortable: Boolean = False);
    destructor Destroy; override;

    { Strict Plugin.<GUIDShort>.* namespace config (portable mode: zero HKCU!) }
    function SetScopedConfig(const AKey, AValue: string; out AError: string): Boolean;
    function GetScopedConfig(const AKey: string; const ADefault: string = ''): string;

    function ExecuteSyncNow(const ACallerAppId: string;
      const AMasterKey32: TBytes;
      const AUserPrefix: string = ''): TCdsSyncResult;

    function FetchChunkWithP2PFallback(const AEnt: TCdsEntitlementSnapshot;
      const AItem: TCdsChunkManifestItem;
      const AObjectKey, AUserPrefix: string;
      AVersion: Int64;
      const APeerIds: TArray<string>;
      const AMasterKey32: TBytes): TCdsDownloadResult;

    function ExecuteGraceExport(const AObjectKey: string): TCdsGraceExportResult;

    function BuildSpaceStatus(const AEnt: TCdsEntitlementSnapshot): TCdsSpaceBreakdown;
    function UnresolvedConflictCount: Integer;
    function GetUnresolvedConflicts: TArray<TCdsConflictCopyInfo>;
    function GetMonotonicConflictSeq: Int64;
    function GetPreviousChunkInfo(const ARawSha256: string;
      out AItem: TCdsChunkManifestItem): Boolean;

    property VaultDir: string read FVaultDir;
    property WorkTempDir: string read FWorkTempDir;
    property ChunkSize: Integer read FChunkSize;
    property PortableActive: Boolean read FPortableActive;
    property Ledger: TLocalAssetLedger read FLedger;
    property RecoveryVerified: Boolean read FRecoveryVerified write FRecoveryVerified;

    property OnExportSnapshot: TCdsHostExportSnapshotFunc read FOnExportSnapshot write FOnExportSnapshot;
    property OnApplySnapshot: TCdsHostApplySnapshotFunc read FOnApplySnapshot write FOnApplySnapshot;
    property OnGetEntitlement: TCdsHostGetEntitlementFunc read FOnGetEntitlement write FOnGetEntitlement;
    property OnPresign: TCdsPresignProviderFunc read FOnPresign write FOnPresign;
    property OnCloudPut: TCdsCloudPutFunc read FOnCloudPut write FOnCloudPut;
    property OnCloudGet: TCdsCloudGetFunc read FOnCloudGet write FOnCloudGet;
    property OnCommitManifest: TCdsCloudCommitManifestFunc read FOnCommitManifest write FOnCommitManifest;
    property OnPeerAuthCheck: TCdsPeerAuthCheckFunc read FOnPeerAuthCheck write FOnPeerAuthCheck;
    property OnPeerFetchChunk: TCdsPeerFetchChunkFunc read FOnPeerFetchChunk write FOnPeerFetchChunk;
    property NowUtcFunc: TFunc<TDateTime> read FNowUtcFunc write FNowUtcFunc;
  end;

implementation

uses
  Winapi.Windows,
  System.Math;

function Sha256BytesHex(const ABytes: TBytes): string;
var
  LH: THashSHA2;
begin
  LH := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  if Length(ABytes) > 0 then
    LH.Update(ABytes[0], Length(ABytes));
  Result := LowerCase(LH.HashAsString);
end;

function TCdsSyncResult.ToJson: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('ok', TJSONBool.Create(Ok));
  Result.AddPair('dormant_skipped', TJSONBool.Create(DormantSkipped));
  Result.AddPair('conflict_handled', TJSONBool.Create(ConflictHandled));
  Result.AddPair('quota_full_pending', TJSONBool.Create(QuotaFullPending));
  Result.AddPair('chunks_total', TJSONNumber.Create(ChunksTotal));
  Result.AddPair('chunks_reused', TJSONNumber.Create(ChunksReused));
  Result.AddPair('chunks_uploaded', TJSONNumber.Create(ChunksUploaded));
  Result.AddPair('bytes_uploaded', TJSONNumber.Create(BytesUploaded));
  Result.AddPair('new_server_ver', TJSONNumber.Create(NewServerVer));
  if ConflictHandled then
    Result.AddPair('conflict_info', ConflictInfo.ToJson);
  Result.AddPair('message', MessageZh);
end;

{ TCdsCloudStorageBridge }

constructor TCdsCloudStorageBridge.Create(const AClient: ICloudStorageClient;
  const ABucket: string);
begin
  inherited Create;
  FClient := AClient;
  FBucket := ABucket;
  // Standard storage class enforced by default to avoid 60-day archive early-delete fees.
  FStorageClass := scStandard;
end;

function TCdsCloudStorageBridge.PutChunkDirect(const AKey: string;
  const ABytes: TBytes): Boolean;
var
  LMS: TMemoryStream;
begin
  if (FClient = nil) or (FBucket = '') then
    Exit(False);
  LMS := TMemoryStream.Create;
  try
    if Length(ABytes) > 0 then
      LMS.WriteBuffer(ABytes[0], Length(ABytes));
    LMS.Position := 0;
    Result := FClient.PutObject(FBucket, AKey, LMS, 'application/octet-stream');
  finally
    LMS.Free;
  end;
end;

function TCdsCloudStorageBridge.GetChunkDirect(const AKey: string;
  out ABytes: TBytes): Boolean;
var
  LMS: TMemoryStream;
begin
  Result := False;
  ABytes := nil;
  if (FClient = nil) or (FBucket = '') then
    Exit;
  LMS := TMemoryStream.Create;
  try
    if FClient.GetObject(FBucket, AKey, LMS) then
    begin
      SetLength(ABytes, LMS.Size);
      if LMS.Size > 0 then
      begin
        LMS.Position := 0;
        LMS.ReadBuffer(ABytes[0], LMS.Size);
      end;
      Result := True;
    end;
  finally
    LMS.Free;
  end;
end;

function TCdsCloudStorageBridge.BuildPresignedUrl(const AKey: string;
  AExpiresSec: Integer): string;
var
  LSec: Integer;
begin
  if FClient = nil then
    Exit('');
  LSec := AExpiresSec;
  if (LSec <= 0) or (LSec > CDS_PRESIGN_TTL_SECONDS) then
    LSec := CDS_PRESIGN_TTL_SECONDS;
  Result := FClient.GetPresignedUrl(FBucket, AKey, LSec);
end;

{ TCdsSyncPipeline }

constructor TCdsSyncPipeline.Create(const AVaultDir: string;
  AChunkSize: Integer; AForcePortable: Boolean);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FPortableActive := AForcePortable or IsDeepKitPortableMode;
  if Trim(AVaultDir) <> '' then
    FVaultDir := ExcludeTrailingPathDelimiter(TPath.GetFullPath(AVaultDir))
  else
    FVaultDir := ResolveDeepKitSharedVaultDir;
  TDirectory.CreateDirectory(FVaultDir);
  FWorkTempDir := TPath.Combine(FVaultDir, '_sync_staging');
  TDirectory.CreateDirectory(FWorkTempDir);
  FChunkSize := CdsClampChunkSize(AChunkSize);

  FLedger := TLocalAssetLedger.Create(FVaultDir);
  FStateStore := TDbSyncStateStore.Create(FVaultDir);
  FCompressor := TBackupCompressor.Create(clNormal);
  // Zero-rate token bucket means unlimited unless host throttles; zero threads created!
  FTokenBucket := TDbWanTokenBucket.Create(0);

  FUsedPresignNonces := TDictionary<string, Boolean>.Create;
  FPrevChunkMap := TDictionary<string, TCdsChunkManifestItem>.Create;
  FCompletedChunkMeta := TDictionary<string, TCdsCompletedChunkMeta>.Create;
  FPeerCooldowns := TDictionary<string, TCdsPeerCooldownState>.Create;
  FUnresolvedConflicts := TList<TCdsConflictCopyInfo>.Create;
  FConfigStore := TDictionary<string, string>.Create;
  FMonotonicConflictSeq := 0;
  LoadSeqFromDisk;
  LoadCompletedChunkMetaFromDisk;
end;

destructor TCdsSyncPipeline.Destroy;
begin
  FConfigStore.Free;
  FUnresolvedConflicts.Free;
  FPeerCooldowns.Free;
  FCompletedChunkMeta.Free;
  FPrevChunkMap.Free;
  FUsedPresignNonces.Free;
  FTokenBucket.Free;
  FCompressor.Free;
  FStateStore.Free;
  FLedger.Free;
  FLock.Free;
  inherited Destroy;
end;

function TCdsSyncPipeline.NowUtc: TDateTime;
begin
  if Assigned(FNowUtcFunc) then
    Result := FNowUtcFunc()
  else
    Result := TTimeZone.Local.ToUniversalTime(Now);
end;

procedure TCdsSyncPipeline.LoadSeqFromDisk;
var
  LPath, LText: string;
  LObj: TJSONObject;
begin
  LPath := TPath.Combine(FVaultDir, 'conflict_seq.json');
  if not TFile.Exists(LPath) then
    Exit;
  try
    LText := TFile.ReadAllText(LPath, TEncoding.UTF8);
    LObj := TJSONObject.ParseJSONValue(LText) as TJSONObject;
    if LObj <> nil then
    try
      LObj.TryGetValue<Int64>('monotonic_seq', FMonotonicConflictSeq);
    finally
      LObj.Free;
    end;
  except
  end;
end;

procedure TCdsSyncPipeline.SaveSeqToDisk;
var
  LPath: string;
  LObj: TJSONObject;
begin
  LPath := TPath.Combine(FVaultDir, 'conflict_seq.json');
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('monotonic_seq', TJSONNumber.Create(FMonotonicConflictSeq));
    WriteBytesAtomicDurable(LPath, TEncoding.UTF8.GetBytes(LObj.ToJSON));
  finally
    LObj.Free;
  end;
end;

function TCdsSyncPipeline.ChunkCkptKey(const AObjectKey, AWholeSha,
  ARawSha: string): string;
begin
  Result := LowerCase(AObjectKey) + '|' + LowerCase(AWholeSha) + '|' + LowerCase(ARawSha);
end;

procedure TCdsSyncPipeline.LoadCompletedChunkMetaFromDisk;
var
  LPath, LText, LCSha: string;
  LObj, LEntry: TJSONObject;
  LPair: TJSONPair;
  LMeta: TCdsCompletedChunkMeta;
  LCSize: Integer;
begin
  LPath := TPath.Combine(FVaultDir, 'chunk_cipher_ckpt.json');
  if not TFile.Exists(LPath) then
    Exit;
  try
    LText := TFile.ReadAllText(LPath, TEncoding.UTF8);
    LObj := TJSONObject.ParseJSONValue(LText) as TJSONObject;
    if LObj <> nil then
    try
      for LPair in LObj do
        if LPair.JsonValue is TJSONObject then
        begin
          LEntry := TJSONObject(LPair.JsonValue);
          LCSize := 0;
          LCSha := '';
          LEntry.TryGetValue<Integer>('cipher_size', LCSize);
          LEntry.TryGetValue<string>('cipher_sha256', LCSha);
          if (LCSize > 0) and IsValidSha256Hex(LCSha) then
          begin
            LMeta.CipherSize := LCSize;
            LMeta.CipherSha256 := LowerCase(LCSha);
            FCompletedChunkMeta.AddOrSetValue(LPair.JsonString.Value, LMeta);
          end;
        end;
    finally
      LObj.Free;
    end;
  except
  end;
end;

procedure TCdsSyncPipeline.SaveCompletedChunkMetaToDisk;
var
  LPath: string;
  LObj, LEntry: TJSONObject;
  LPair: TPair<string, TCdsCompletedChunkMeta>;
begin
  LPath := TPath.Combine(FVaultDir, 'chunk_cipher_ckpt.json');
  LObj := TJSONObject.Create;
  try
    for LPair in FCompletedChunkMeta do
    begin
      LEntry := TJSONObject.Create;
      LEntry.AddPair('cipher_size', TJSONNumber.Create(LPair.Value.CipherSize));
      LEntry.AddPair('cipher_sha256', LPair.Value.CipherSha256);
      LObj.AddPair(LPair.Key, LEntry);
    end;
    WriteBytesAtomicDurable(LPath, TEncoding.UTF8.GetBytes(LObj.ToJSON));
  finally
    LObj.Free;
  end;
end;

function TCdsSyncPipeline.SetScopedConfig(const AKey, AValue: string;
  out AError: string): Boolean;
begin
  AError := '';
  if not CdsIsAllowedPluginConfigKey(AKey) then
  begin
    AError := '越权配置键已拦截：仅允许读写本插件专属命名空间且禁改启用状态或敏感键';
    Exit(False);
  end;
  FLock.Enter;
  try
    FConfigStore.AddOrSetValue(LowerCase(Trim(AKey)), AValue);
    Result := True;
  finally
    FLock.Leave;
  end;
end;

function TCdsSyncPipeline.GetScopedConfig(const AKey, ADefault: string): string;
begin
  if not CdsIsAllowedPluginConfigKey(AKey) then
    Exit(ADefault);
  FLock.Enter;
  try
    if not FConfigStore.TryGetValue(LowerCase(Trim(AKey)), Result) then
      Result := ADefault;
  finally
    FLock.Leave;
  end;
end;

function TCdsSyncPipeline.ConsumePresignNonceLocked(const ANonce: string): Boolean;
var
  LKey: string;
begin
  LKey := Trim(ANonce);
  if (LKey = '') or FUsedPresignNonces.ContainsKey(LKey) then
    Exit(False);
  FUsedPresignNonces.Add(LKey, True);
  Result := True;
end;

function TCdsSyncPipeline.CheckPeerCooldownLocked(const AKey: string;
  ANowUtc: TDateTime; out AReason: string): Boolean;
var
  LState: TCdsPeerCooldownState;
begin
  Result := True;
  AReason := '';
  if FPeerCooldowns.TryGetValue(AKey, LState) then
  begin
    if (LState.CooldownUntilUtc > 0) and (ANowUtc < LState.CooldownUntilUtc) then
    begin
      AReason := '该对端节点处于 10 分钟失败冷却期';
      Exit(False);
    end;
    if LState.FailCount >= CDS_P2P_MAX_RETRIES_PER_CHUNK_PEER then
    begin
      AReason := '该对端同块重试已达上限（2 次）';
      Exit(False);
    end;
  end;
end;

procedure TCdsSyncPipeline.RecordPeerFailureLocked(const AKey: string;
  ANowUtc: TDateTime);
var
  LState: TCdsPeerCooldownState;
begin
  if not FPeerCooldowns.TryGetValue(AKey, LState) then
    LState := Default(TCdsPeerCooldownState);
  Inc(LState.FailCount);
  LState.CooldownUntilUtc := IncSecond(ANowUtc, CDS_P2P_COOLDOWN_SECONDS);
  FPeerCooldowns.AddOrSetValue(AKey, LState);
end;

function TCdsSyncPipeline.WriteConflictCopyDurable(const ATargetPath: string;
  const ABytes: TBytes; out ASha256: string): Boolean;
var
  LH: THandle;
  LWritten: DWORD;
  LReadBack: TBytes;
begin
  Result := False;
  ASha256 := Sha256BytesHex(ABytes);
  TDirectory.CreateDirectory(ExtractFileDir(ATargetPath));
  LH := CreateFileW(PWideChar(ATargetPath), GENERIC_WRITE, 0, nil, CREATE_NEW,
    FILE_ATTRIBUTE_NORMAL or FILE_FLAG_WRITE_THROUGH, 0);
  if LH = INVALID_HANDLE_VALUE then
    Exit(False);
  try
    LWritten := 0;
    if Length(ABytes) > 0 then
      if (not WriteFile(LH, ABytes[0], DWORD(Length(ABytes)), LWritten, nil)) or
         (LWritten <> DWORD(Length(ABytes))) then
        Exit(False);
    if not FlushFileBuffers(LH) then
      Exit(False);
  finally
    CloseHandle(LH);
  end;
  LReadBack := TFile.ReadAllBytes(ATargetPath);
  Result := SameText(Sha256BytesHex(LReadBack), ASha256);
end;

function TCdsSyncPipeline.ExecuteSyncNow(const ACallerAppId: string;
  const AMasterKey32: TBytes; const AUserPrefix: string): TCdsSyncResult;
var
  LEnt: TCdsEntitlementSnapshot;
  LSnap: TCdsSnapshotExportResp;
  LNormKey, LErr, LPrefix, LWholeSha, LConflictKey, LConflictPath, LConflictSha: string;
  LRawChunks: TArray<TDbSyncChunkInfo>;
  LNewManifest: TArray<TCdsChunkManifestItem>;
  LRawBytes, LCompressed, LCipher, LSnapBytes: TBytes;
  LItem, LPrevItem: TCdsChunkManifestItem;
  LPresign: TCdsPresignUrlMeta;
  LCommitResp: TCdsCloudManifestCommitResp;
  LNow: TDateTime;
  I: Integer;
  LConflictInfo: TCdsConflictCopyInfo;
  LEntry: TVaultAssetEntry;
  LNeedCommit: Boolean;
begin
  Result := Default(TCdsSyncResult);
  LNow := NowUtc;

  // 1. Entitlement check: dormant when not entitled (zero network / zero probes).
  if Assigned(FOnGetEntitlement) then
    LEnt := FOnGetEntitlement()
  else
    LEnt := TCdsEntitlementSnapshot.Dormant(ACallerAppId);
  if not LEnt.Entitled then
  begin
    Result.DormantSkipped := True;
    Result.MessageZh := '当前未开通云同步或云端防丢备份权益，插件保持休眠（零网络请求）。';
    Exit;
  end;
  if LEnt.IsGracePeriod then
  begin
    Result.MessageZh := '当前处于 30 天到期宽限期，已停止新增上传；请使用只读导出取回资料。';
    Exit;
  end;
  if Length(AMasterKey32) <> VAULT_KEY_BYTES then
  begin
    Result.MessageZh := '缺少有效的 32 字节本地加密主密钥，已拒绝上传';
    Exit;
  end;
  if not Assigned(FOnExportSnapshot) then
  begin
    Result.MessageZh := '宿主尚未注册一致性快照导出回调（sync.host.export_snapshot）';
    Exit;
  end;

  // 2. Consistent snapshot via host callback (never hard-copy live DB files).
  LSnap := FOnExportSnapshot(FWorkTempDir);
  if not LSnap.Ok then
  begin
    Result.MessageZh := '宿主导出一致性快照失败：' + LSnap.ErrorMessage;
    Exit;
  end;
  if not CdsValidateSafeRelativePath(LSnap.ObjectKey, LNormKey, LErr) then
  begin
    Result.MessageZh := '对象键安全校验未通过：' + LErr;
    Exit;
  end;
  if not CdsCanWriteObject(ACallerAppId, LSnap.PrimaryWriterAppId, LErr) then
  begin
    Result.MessageZh := LErr;
    Exit;
  end;
  if not TFile.Exists(LSnap.SnapshotFilePath) then
  begin
    Result.MessageZh := '宿主快照文件不存在';
    Exit;
  end;
  try
    EnsureNoReparsePointUnderRoot(FWorkTempDir, LSnap.SnapshotFilePath);
  except
    on E: Exception do
    begin
      Result.MessageZh := '快照路径安全校验拒绝（疑似符号链接逃逸）：' + E.Message;
      Exit;
    end;
  end;

  // 3. Streaming 1-4 MB chunking via existing Sync.Engine.HashFileChunked.
  HashFileChunked(LSnap.SnapshotFilePath, FChunkSize, LWholeSha, LRawChunks);
  if (LSnap.ContentSha256 <> '') and (not SameText(LSnap.ContentSha256, LWholeSha)) then
  begin
    Result.MessageZh := '宿主快照校验哈希不匹配，已中止本次上传防脏数据上云';
    Exit;
  end;

  if Trim(AUserPrefix) <> '' then
    LPrefix := Trim(AUserPrefix)
  else
    LPrefix := Format('u/%s/%s/', [LEnt.AccountId, LEnt.ScopeId]);

  SetLength(LNewManifest, Length(LRawChunks));
  Result.ChunksTotal := Length(LRawChunks);
  LNeedCommit := True;

  for I := 0 to High(LRawChunks) do
  begin
    LItem := Default(TCdsChunkManifestItem);
    LItem.Index := LRawChunks[I].Index;
    LItem.RawOffset := LRawChunks[I].Offset;
    LItem.RawSize := LRawChunks[I].Size;
    LItem.RawSha256 := LowerCase(LRawChunks[I].Sha256Hex);

    // Unchanged chunk keeps exact prior ciphertext hash (zero re-upload!).
    FLock.Enter;
    try
      if FPrevChunkMap.TryGetValue(LItem.RawSha256, LPrevItem) then
      begin
        LItem.CipherSize := LPrevItem.CipherSize;
        LItem.CipherSha256 := LPrevItem.CipherSha256;
        LItem.StorageKey := LPrevItem.StorageKey;
        LNewManifest[I] := LItem;
        Inc(Result.ChunksReused);
        Continue;
      end;
    finally
      FLock.Leave;
    end;

    // Skip already uploaded chunk ONLY when verified ciphertext metadata exists
    // (never substitute plaintext RawSha256 for CipherSha256!).
    var LCkptMeta: TCdsCompletedChunkMeta;
    var LCkptOk := False;
    FLock.Enter;
    try
      LCkptOk := FCompletedChunkMeta.TryGetValue(
        ChunkCkptKey(LNormKey, LWholeSha, LItem.RawSha256), LCkptMeta) and
        (LCkptMeta.CipherSize > 0) and
        IsValidSha256Hex(LCkptMeta.CipherSha256) and
        (not SameText(LCkptMeta.CipherSha256, LItem.RawSha256));
    finally
      FLock.Leave;
    end;
    if LCkptOk and FStateStore.HasCompletedChunk(LNormKey, LWholeSha, LItem.RawSha256) then
    begin
      LItem.CipherSize := LCkptMeta.CipherSize;
      LItem.CipherSha256 := LCkptMeta.CipherSha256;
      LItem.StorageKey := LPrefix + 'chunks/' + LCkptMeta.CipherSha256;
      LNewManifest[I] := LItem;
      Inc(Result.ChunksReused);
      Continue;
    end;

    LRawBytes := ReadFileChunkBytes(LSnap.SnapshotFilePath, LItem.RawOffset, LItem.RawSize);
    LCompressed := FCompressor.CompressBytes(LRawBytes);
    if not VaultAes256GcmEncrypt(AMasterKey32, LCompressed,
      TEncoding.UTF8.GetBytes(Format('%s|%s|%d', [LNormKey, LItem.RawSha256, LItem.Index])),
      LCipher, LErr) then
    begin
      Result.MessageZh := '数据块本机加密失败：' + LErr;
      Exit;
    end;
    LItem.CipherSize := Length(LCipher);
    LItem.CipherSha256 := Sha256BytesHex(LCipher);
    LItem.StorageKey := LPrefix + 'chunks/' + LItem.CipherSha256;

    // 4. Request & strictly validate 15-min single-use presigned PUT URL.
    if Assigned(FOnPresign) and Assigned(FOnCloudPut) then
    begin
      LPresign := FOnPresign('PUT', LItem.StorageKey, Length(LCipher), LItem.CipherSha256);
      if not CdsValidatePresignUrlMeta(LPresign, LPrefix, Length(LCipher),
        LItem.CipherSha256, LNow, LErr) then
      begin
        Result.MessageZh := LErr;
        Exit;
      end;
      FLock.Enter;
      try
        if not ConsumePresignNonceLocked(LPresign.Nonce) then
        begin
          Result.MessageZh := '预签名地址已被使用（禁止重复复用一次性地址）';
          Exit;
        end;
      finally
        FLock.Leave;
      end;
      if not FOnCloudPut(LPresign, LCipher) then
      begin
        Result.MessageZh := '上传密文块至云端对象存储失败，已完成块已记录断点可续传';
        Exit;
      end;
    end;

    FStateStore.MarkChunkCompleted(LNormKey, LWholeSha, Length(LRawChunks), LItem.RawSha256);
    var LDoneMeta: TCdsCompletedChunkMeta;
    LDoneMeta.CipherSize := LItem.CipherSize;
    LDoneMeta.CipherSha256 := LItem.CipherSha256;
    FLock.Enter;
    try
      FCompletedChunkMeta.AddOrSetValue(
        ChunkCkptKey(LNormKey, LWholeSha, LItem.RawSha256), LDoneMeta);
      SaveCompletedChunkMetaToDisk;
    finally
      FLock.Leave;
    end;
    LNewManifest[I] := LItem;
    Inc(Result.ChunksUploaded);
    Inc(Result.BytesUploaded, Length(LCipher));
  end;

  // 5. Cloud-authoritative optimistic version advance ONLY after all chunks landed.
  if not Assigned(FOnCommitManifest) then
  begin
    Result.MessageZh := '未配置云端清单乐观提交回调，已暂存本机断点';
    Exit;
  end;
  LCommitResp := FOnCommitManifest(LNormKey, LSnap.BaseServerVer,
    LSnap.PrimaryWriterAppId, LNewManifest);

  if LCommitResp.HttpStatus = 200 then
  begin
    FLock.Enter;
    try
      for I := 0 to High(LNewManifest) do
        FPrevChunkMap.AddOrSetValue(LNewManifest[I].RawSha256, LNewManifest[I]);
    finally
      FLock.Leave;
    end;
    FStateStore.ClearFileCheckpoint(LNormKey);
    FLock.Enter;
    try
      for I := 0 to High(LNewManifest) do
        FCompletedChunkMeta.Remove(ChunkCkptKey(LNormKey, LWholeSha, LNewManifest[I].RawSha256));
      SaveCompletedChunkMetaToDisk;
    finally
      FLock.Leave;
    end;
    LEntry := Default(TVaultAssetEntry);
    LEntry.ObjectKey := LNormKey;
    LEntry.Title := ExtractFileName(LNormKey);
    LEntry.AppId := LSnap.PrimaryWriterAppId;
    LEntry.LocalFilePath := LSnap.SnapshotFilePath;
    LEntry.ContentSha256 := LWholeSha;
    LEntry.SizeBytes := TFile.GetSize(LSnap.SnapshotFilePath);
    LEntry.ServerVer := LCommitResp.NewVer;
    LEntry.SyncState := assSynced;
    FLedger.UpsertAsset(LEntry);

    Result.Ok := True;
    Result.NewServerVer := LCommitResp.NewVer;
    Result.MessageZh := Format('已完成云端权威同步：共 %d 块，复用未改旧块 %d 块，新传 %d 块。',
      [Result.ChunksTotal, Result.ChunksReused, Result.ChunksUploaded]);
    Exit;
  end;

  if (LCommitResp.HttpStatus = 413) or (LCommitResp.HttpStatus = 507) then
  begin
    Result.QuotaFullPending := True;
    Result.MessageZh := '云端空间配额已满，本机数据与已传分片均已妥善保留，清理回收区或扩容后重试。';
    Exit;
  end;

  if LCommitResp.HttpStatus = 409 then
  begin
    // Dual-device offline divergence: keep BOTH copies with monotonic seq (never clock!).
    LSnapBytes := TFile.ReadAllBytes(LSnap.SnapshotFilePath);
    FLock.Enter;
    try
      Inc(FMonotonicConflictSeq);
      SaveSeqToDisk;
      LConflictInfo := Default(TCdsConflictCopyInfo);
      LConflictInfo.ObjectKey := LNormKey;
      LConflictKey := Format('%s-conflict-seq%d',
        [StringReplace(LNormKey, '/', '_', [rfReplaceAll]), FMonotonicConflictSeq]);
      LConflictInfo.ConflictKey := LConflictKey;
      if LEnt.DeviceName <> '' then
        LConflictInfo.DeviceName := LEnt.DeviceName
      else
        LConflictInfo.DeviceName := '本机设备';
      LConflictInfo.MonotonicSeq := FMonotonicConflictSeq;
      LConflictInfo.DisplayTime := FormatDateTime('yyyy-mm-dd hh:nn:ss', Now);
      LConflictInfo.CommonBaseVer := LSnap.BaseServerVer;
      LConflictInfo.LocalVer := LSnap.BaseServerVer + 1;
      LConflictInfo.RemoteVer := LCommitResp.ServerCurrentVer;
      LConflictInfo.PrimaryWriterAppId := LSnap.PrimaryWriterAppId;
      LConflictPath := TPath.Combine(FVaultDir, LConflictKey + '.conflict');
      LConflictInfo.LocalCopyPath := LConflictPath;
    finally
      FLock.Leave;
    end;

    if not WriteConflictCopyDurable(LConflictPath, LSnapBytes, LConflictSha) then
    begin
      Result.MessageZh := '检测到双机冲突，但创建本机冲突副本失败，已中止覆盖';
      Exit;
    end;
    LEntry := Default(TVaultAssetEntry);
    LEntry.ObjectKey := LConflictKey;
    LEntry.Kind := akConflictCopy;
    LEntry.Title := Format('冲突副本（%s · #%d）', [LConflictInfo.DeviceName,
      LConflictInfo.MonotonicSeq]);
    LEntry.AppId := LSnap.PrimaryWriterAppId;
    LEntry.LocalFilePath := LConflictPath;
    LEntry.ContentSha256 := LConflictSha;
    LEntry.SizeBytes := Length(LSnapBytes);
    LEntry.SyncState := assPendingConflictUpload;
    FLedger.UpsertAsset(LEntry);

    FLock.Enter;
    try
      FUnresolvedConflicts.Add(LConflictInfo);
    finally
      FLock.Leave;
    end;

    if Assigned(FOnApplySnapshot) then
    begin
      if Length(LCommitResp.ServerPlaintextBytes) > 0 then
        WriteBytesAtomicDurable(LSnap.SnapshotFilePath, LCommitResp.ServerPlaintextBytes);
      FOnApplySnapshot(LNormKey, LSnap.SnapshotFilePath,
        Sha256BytesHex(TFile.ReadAllBytes(LSnap.SnapshotFilePath)), True, LConflictInfo);
    end;

    Result.Ok := True;
    Result.ConflictHandled := True;
    Result.ConflictInfo := LConflictInfo;
    Result.NewServerVer := LCommitResp.ServerCurrentVer;
    Result.MessageZh := Format(
      '检测到双机同时改动（基于版本 %d 分叉）：已并列保留两份冲突副本（%s · 序号 #%d），绝不静默覆盖。',
      [LSnap.BaseServerVer, LConflictInfo.DeviceName, LConflictInfo.MonotonicSeq]);
    Exit;
  end;

  if LNeedCommit then
    Result.MessageZh := '云端清单提交失败：' + LCommitResp.ErrorMessage;
end;

function TCdsSyncPipeline.FetchChunkWithP2PFallback(
  const AEnt: TCdsEntitlementSnapshot; const AItem: TCdsChunkManifestItem;
  const AObjectKey, AUserPrefix: string; AVersion: Int64;
  const APeerIds: TArray<string>; const AMasterKey32: TBytes): TCdsDownloadResult;
var
  LNow: TDateTime;
  LPeerId, LCooldownKey, LReason, LErr, LPrefix: string;
  LCipherBytes, LDecompressed: TBytes;
  LProbes, LTry: Integer;
  LPresign: TCdsPresignUrlMeta;
begin
  Result := Default(TCdsDownloadResult);
  LNow := NowUtc;
  if not AEnt.Entitled then
  begin
    Result.MessageZh := '未开通云同步权益，已拒绝拉取';
    Exit;
  end;

  // 1. Optional silent P2P saver (strictly read-only acceleration; never authoritative).
  if (not AEnt.P2PDisabled) and Assigned(FOnPeerFetchChunk) and (Length(APeerIds) > 0) then
  begin
    LProbes := 0;
    for LPeerId in APeerIds do
    begin
      if LProbes >= CDS_P2P_PROBE_LIMIT then
        Break;
      LCooldownKey := LowerCase(Trim(LPeerId)) + '|' + LowerCase(AItem.CipherSha256);
      FLock.Enter;
      try
        if not CheckPeerCooldownLocked(LCooldownKey, LNow, LReason) then
        begin
          Result.CooldownTriggered := True;
          Continue;
        end;
      finally
        FLock.Leave;
      end;

      // Real-time peer entitlement/membership check BEFORE every transfer!
      if Assigned(FOnPeerAuthCheck) and
         (not FOnPeerAuthCheck(LPeerId, AEnt.AccountId, AEnt.ScopeId)) then
      begin
        FLock.Enter;
        try
          RecordPeerFailureLocked(LCooldownKey, LNow);
        finally
          FLock.Leave;
        end;
        Result.CooldownTriggered := True;
        Continue;
      end;

      Inc(LProbes);
      for LTry := 1 to CDS_P2P_MAX_RETRIES_PER_CHUNK_PEER do
      begin
        LCipherBytes := nil;
        if FOnPeerFetchChunk(LPeerId, AItem.CipherSha256, AItem.CipherSize,
          AVersion, LCipherBytes) then
        begin
          FTokenBucket.Consume(Length(LCipherBytes));
          if (Length(LCipherBytes) = AItem.CipherSize) and
             SameText(Sha256BytesHex(LCipherBytes), AItem.CipherSha256) then
          begin
            if VaultAes256GcmDecrypt(AMasterKey32, LCipherBytes,
              TEncoding.UTF8.GetBytes(Format('%s|%s|%d', [AObjectKey, AItem.RawSha256, AItem.Index])),
              LDecompressed, LErr) then
            begin
              Result.PlaintextBytes := FCompressor.DecompressBytes(LDecompressed);
              Result.UsedP2P := True;
              Result.Ok := True;
              Result.MessageZh := '已通过同账号在线设备静默直连完成块校验拉取。';
              Exit;
            end;
          end;
          // Tampered or corrupted bytes: discard immediately & cool down 10 min!
          LCipherBytes := nil;
          Result.TamperedRejected := True;
          Result.CooldownTriggered := True;
          FLock.Enter;
          try
            RecordPeerFailureLocked(LCooldownKey, LNow);
          finally
            FLock.Leave;
          end;
          Break;
        end
        else
        begin
          FLock.Enter;
          try
            RecordPeerFailureLocked(LCooldownKey, LNow);
          finally
            FLock.Leave;
          end;
          Result.CooldownTriggered := True;
        end;
      end;
    end;
  end;

  // 2. Seamless fallback to cloud-authoritative presigned GET.
  Result.FellBackToCloud := True;
  if (not Assigned(FOnPresign)) or (not Assigned(FOnCloudGet)) then
  begin
    Result.MessageZh := '直连不可用且未配置云端回退下载通道';
    Exit;
  end;
  if Trim(AUserPrefix) <> '' then
    LPrefix := Trim(AUserPrefix)
  else
    LPrefix := Format('u/%s/%s/', [AEnt.AccountId, AEnt.ScopeId]);

  LPresign := FOnPresign('GET', AItem.StorageKey, AItem.CipherSize, AItem.CipherSha256);
  if not CdsValidatePresignUrlMeta(LPresign, LPrefix, AItem.CipherSize,
    AItem.CipherSha256, LNow, LErr) then
  begin
    Result.MessageZh := '云端临时下载凭证校验失败：' + LErr;
    Exit;
  end;
  FLock.Enter;
  try
    if not ConsumePresignNonceLocked(LPresign.Nonce) then
    begin
      Result.MessageZh := '云端临时下载凭证已被复用，已拒绝';
      Exit;
    end;
  finally
    FLock.Leave;
  end;
  if (not FOnCloudGet(LPresign, LCipherBytes)) or
     (Length(LCipherBytes) <> AItem.CipherSize) or
     (not SameText(Sha256BytesHex(LCipherBytes), AItem.CipherSha256)) then
  begin
    Result.MessageZh := '云端数据块校验失败，已丢弃损坏字节';
    Exit;
  end;
  if not VaultAes256GcmDecrypt(AMasterKey32, LCipherBytes,
    TEncoding.UTF8.GetBytes(Format('%s|%s|%d', [AObjectKey, AItem.RawSha256, AItem.Index])),
    LDecompressed, LErr) then
  begin
    Result.MessageZh := '云端密文块解密失败：' + LErr;
    Exit;
  end;
  Result.PlaintextBytes := FCompressor.DecompressBytes(LDecompressed);
  Result.Ok := True;
  if Result.TamperedRejected then
    Result.MessageZh := '直连数据块校验不通过，已立即丢弃并无感回退云端取回完整数据。'
  else
    Result.MessageZh := '已从云端对象存储校验拉取数据块。';
end;

function TCdsSyncPipeline.ExecuteGraceExport(
  const AObjectKey: string): TCdsGraceExportResult;
var
  LEnt: TCdsEntitlementSnapshot;
  LRemYear: Int64;
  LManObj: TJSONObject;
  LAssetsArr: TJSONArray;
  LEntry: TVaultAssetEntry;
begin
  Result := Default(TCdsGraceExportResult);
  if Assigned(FOnGetEntitlement) then
    LEnt := FOnGetEntitlement()
  else
    LEnt := TCdsEntitlementSnapshot.Dormant;

  LRemYear := Max(Int64(0), LEnt.YearDownloadLimitBytes - LEnt.YearDownloadUsedBytes);
  Result.PackPlan := CdsCalcGracePackPlan(LRemYear, LEnt.OccupiedBytes);

  // Local plaintext export ALWAYS works even after expiration (no lock-in!).
  if AObjectKey <> '' then
    FLedger.ExportPlaintextJson(AObjectKey, Result.ExportedLocalJson);

  LManObj := TJSONObject.Create;
  try
    LManObj.AddPair('mode', 'grace_readonly_recovery');
    LManObj.AddPair('allow_new_writes', TJSONBool.Create(False));
    LManObj.AddPair('allow_baseline_reset', TJSONBool.Create(False));
    LManObj.AddPair('grace_days', TJSONNumber.Create(CDS_GRACE_PERIOD_DAYS));
    LManObj.AddPair('occupied_bytes', TJSONNumber.Create(LEnt.OccupiedBytes));
    LManObj.AddPair('remaining_year_download_bytes', TJSONNumber.Create(LRemYear));
    LManObj.AddPair('pack_plan', Result.PackPlan.ToJson);
    LAssetsArr := TJSONArray.Create;
    for LEntry in FLedger.AllAssets do
      LAssetsArr.Add(LEntry.ObjectKey);
    LManObj.AddPair('fixed_manifest_keys', LAssetsArr);
    Result.ManifestJson := LManObj.ToJSON;
  finally
    LManObj.Free;
  end;

  Result.Ok := True;
  Result.MessageZh := '已生成 30 天到期只读恢复清单，本机资料随时可读可导。' +
    Result.PackPlan.SummaryTextZh;
end;

function TCdsSyncPipeline.BuildSpaceStatus(
  const AEnt: TCdsEntitlementSnapshot): TCdsSpaceBreakdown;
var
  LEntry: TVaultAssetEntry;
begin
  Result := Default(TCdsSpaceBreakdown);
  Result.QuotaBytes := AEnt.QuotaBytes;
  Result.MonthDownloadUsedBytes := AEnt.MonthDownloadUsedBytes;
  Result.MonthDownloadLimitBytes := AEnt.MonthDownloadLimitBytes;
  Result.YearDownloadUsedBytes := AEnt.YearDownloadUsedBytes;
  Result.YearDownloadLimitBytes := AEnt.YearDownloadLimitBytes;
  for LEntry in FLedger.AllAssets do
  begin
    if LEntry.Kind = akConflictCopy then
      Inc(Result.PendingUploadBytes, LEntry.SizeBytes)
    else
      Inc(Result.CurrentDataBytes, LEntry.SizeBytes);
  end;
  Result.NextHistoryReleaseUtc := DateToISO8601(IncDay(NowUtc, 30), True);
  Result.NextTrashReleaseUtc := DateToISO8601(IncDay(NowUtc, 14), True);
  Result.NextPendingCleanupUtc := DateToISO8601(IncHour(NowUtc, CDS_MULTIPART_STALE_HOURS), True);
end;

function TCdsSyncPipeline.UnresolvedConflictCount: Integer;
begin
  FLock.Enter;
  try
    Result := FUnresolvedConflicts.Count;
  finally
    FLock.Leave;
  end;
end;

function TCdsSyncPipeline.GetUnresolvedConflicts: TArray<TCdsConflictCopyInfo>;
begin
  FLock.Enter;
  try
    Result := FUnresolvedConflicts.ToArray;
  finally
    FLock.Leave;
  end;
end;

function TCdsSyncPipeline.GetMonotonicConflictSeq: Int64;
begin
  FLock.Enter;
  try
    Result := FMonotonicConflictSeq;
  finally
    FLock.Leave;
  end;
end;

function TCdsSyncPipeline.GetPreviousChunkInfo(const ARawSha256: string;
  out AItem: TCdsChunkManifestItem): Boolean;
begin
  FLock.Enter;
  try
    Result := FPrevChunkMap.TryGetValue(LowerCase(ARawSha256), AItem);
  finally
    FLock.Leave;
  end;
end;

end.
