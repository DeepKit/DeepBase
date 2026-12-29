{ ============================================================================
  DeepBase.Plugin.CloudSync - Immutable-Generation Plugin Cloud Sync Client

  Batch 0B hardened dual-track offline-signed distribution against deepkit.top:
  - Per-slot isolation under <StorageRoot>\slots\<channel>\ with non-blocking
    OS locks (slot.lock), trial.owner.lease, and reader.lease GC safety.
  - Paired (max_seen_gen, max_seen_sha256) anti-rollback anchor (standard mode:
    sync_state.json + HKCU; portable.flag mode: zero HKCU).
  - Pure data plugins (*.plugin.json) & pack-* channels: live owner-thread
    transactional hot-swap (or eager in-memory pack validation when Manager=nil).
  - Native C-ABI DLL plugins (*.dll): never hot-unloaded mid-flight; staged as
    pending_gen and promoted on next startup with 2-strike crash quarantine.
  - Single managed worker thread with wake-now event and safe BeginShutdown.
  - D4=A internal-numeric (generation), external-date (HumanEdition) display.
  ============================================================================ }

unit DeepBase.Plugin.CloudSync;

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.Generics.Collections,
  DeepBase.Plugin,
  DeepBase.Manifest.Verifier,
  DeepBase.Plugins.Verifier,
  DeepBase.Plugin.OfficialKeys,
  DeepBase.Plugin.CloudSync.SlotLocks,
  DeepBase.PluginManager;

const
  CPluginCloudKeyUsage      = DEEPKIT_OFFICIAL_PLUGIN_KEY_USAGE;
  CPluginCloudArtifactType  = 'plugin_bundle';
  CPluginCloudManifestName  = 'plugins.manifest.json';
  CPluginCloudStateFileName = 'sync_state.json';
  CPluginCloudMaxZipBytes   = 16 * 1024 * 1024;
  CPluginCloudMaxUnzipBytes = 32 * 1024 * 1024;
  CPluginCloudMaxFiles      = 64;
  CPluginCloudMaxJsonBytes  = 128 * 1024;
  CPluginCloudDefaultGcAgeSec = 7 * 86400;

type
  TPluginSyncAction = (
    psaUpToDate,
    psaNoRelease,
    psaExpiredRelease,
    psaIncompatibleHost,
    psaSkippedQuarantined,
    psaSkippedRollback,
    psaHotSwappedData,
    psaPendingRestart,
    psaSafeModeBypass,
    psaBusy,
    psaFailed
  );

  TPluginSyncOutcome = record
    Action: TPluginSyncAction;
    RemoteGeneration: Int64;
    ActiveGeneration: Int64;
    PendingGeneration: Int64;
    HumanEdition: string;
    Message: string;
    ErrorCode: string;
  end;

  TPluginQuarantineEntry = record
    Generation: Int64;
    ManifestSha256: string;
    Reason: string;
  end;

  TPluginSyncState = record
    CommittedGen: Int64;
    CommittedManifestSha256: string;
    PreviousGen: Int64;
    PendingGen: Int64;
    PendingManifestSha256: string;
    TrialGen: Int64;
    TrialManifestSha256: string;
    TrialAttempts: Integer;
    MaxSeenGen: Int64;
    MaxSeenSha256: string;
    Quarantined: TArray<TPluginQuarantineEntry>;
  end;

  TPluginCloudHttpGetFunc = reference to function(const AUrl: string;
    ATimeoutMs: Integer): TBytes;
  TPluginReadMaxSeenGenFunc = reference to function: Int64;
  TPluginWriteMaxSeenGenProc = reference to procedure(AGeneration: Int64);
  TPluginSyncNotifyProc = reference to procedure(const AOutcome: TPluginSyncOutcome);

  TPluginCloudSyncConfig = record
    BaseUrl: string;
    AppId: string;
    Channel: string;
    HostVersion: string;
    StorageRootDir: string;
    FallbackPluginsDir: string;
    PollIntervalSec: Integer;
    HttpTimeoutMs: Integer;
    ForceSafeMode: Boolean;
    PortableMode: Boolean;
    HostFloorGen: Int64;
    MinGcAgeSec: Int64;
    TrustedKeys: TArray<TPair<string, string>>;
    HttpGetBytes: TPluginCloudHttpGetFunc;
    NowUtcProvider: TFunc<TDateTime>;
    OnReadMaxSeenGen: TPluginReadMaxSeenGenFunc;
    OnWriteMaxSeenGen: TPluginWriteMaxSeenGenProc;
    OnReadMaxSeenSha256: TFunc<string>;
    OnWriteMaxSeenSha256: TProc<string>;
    OnValidatePackJson: TFunc<string, TBytes, Boolean>;
    OnPackCommittedBytes: TProc<string, TBytes>;
    OnRevokeRemovedPluginPermissions: TProc<TGUID>;
    OnSyncCompleted: TPluginSyncNotifyProc;
  end;

  TPluginCloudSyncClient = class
  private
    FConfig: TPluginCloudSyncConfig;
    FManager: TDeepBasePluginManager;
    FState: TPluginSyncState;
    FStateLock: TCriticalSection;
    FSyncInFlight: Integer;
    FShuttingDown: Integer;
    FStopEvent: TEvent;
    FWakeNowEvent: TEvent;
    FWorkerThread: TThread;
    FSlotDir: string;
    FStatePath: string;
    FVersionsDir: string;
    FStagingRootDir: string;
    FTrashDir: string;
    FLeasesDir: string;
    FSlotLockPath: string;
    FTrialLeasePath: string;
    FReaderLease: TPluginGenerationReaderLease;
    FTrialLease: TPluginTrialOwnerLease;
    FHighWater: TPluginHighWaterStore;
    FMinGcAgeSec: Int64;
    function NowUtc: TDateTime;
    function GetVersionDir(AGeneration: Int64): string;
    function LoadStateUnlocked: Boolean;
    function SaveStateUnlocked: Boolean;
    function ReconcileAnchorUnlocked: THighWaterAnchor;
    procedure AdvanceAnchorUnlocked(AGeneration: Int64; const AManifestSha256: string);
    function IsQuarantinedUnlocked(AGeneration: Int64; const AManifestSha256: string): Boolean;
    procedure AddQuarantineUnlocked(AGeneration: Int64; const AManifestSha256, AReason: string);
    procedure GarbageCollectVersionsUnlocked;
    procedure MoveDirToTrash(const ADirPath: string);
    function CreateConfiguredVerifier(AMinGen: Int64;
      AAllowExpired: Boolean): TSignedManifestDllTrustVerifier;
    function BuildVerifierForDir(AMinGen: Int64;
      AAllowExpired: Boolean): IDeepBaseDllTrustVerifier;
    function ParseArtifactKindMap(const AManifestPath: string;
      out AArtifacts: TDictionary<string, string>; out AReason: string): Boolean;
    function HasNativeDllDiff(const AOldDir, ANewDir: string; out AReason: string): Boolean;
    function SafeExtractFlatZip(const AZipBytes: TBytes; const ADestDir: string;
      out AReason: string): Boolean;
    function DefaultHttpGetBytes(const AUrl: string; ATimeoutMs: Integer): TBytes;
    function DoHttpGet(const AUrl: string): TBytes;
    function ApplyPackOrDataCommit(ARemoteGen: Int64; const AManifestSha256,
      ATargetDir, AHumanEdition: string; out AOutcome: TPluginSyncOutcome): Boolean;
    function ReadAndValidatePackBytes(const ADir: string;
      out APacks: TArray<TPair<string, TBytes>>; out AReason: string): Boolean;
    function IsSafeUrl(const AUrl: string): Boolean;
    function HasNoCloudSafeModeFlag: Boolean;
    function ResolveDownloadUrl(const ADownloadPath: string): string;
    function PromoteStageDir(const AStageDir, ATargetDir, AExpectedManSha: string;
      AMinGen: Int64; out AReason: string): Boolean;
    function CommitOrStageGeneration(ARemoteGen: Int64; const AManifestSha256,
      AStageDir, AHumanEdition: string; out AOutcome: TPluginSyncOutcome): Boolean;
    function ShouldQuarantineCategory(ACat: TVerifyFailureCategory): Boolean;
  public
    constructor Create(const AConfig: TPluginCloudSyncConfig;
      AManager: TDeepBasePluginManager = nil);
    destructor Destroy; override;

    class function DefaultStorageRoot(const AAppId: string): string; static;

    function PrepareStartupPluginsDirectory(out AActiveDir: string;
      out AUsingCloudGen: Boolean): Boolean;
    procedure ConfirmStartupHealthy;
    function SyncOnce(out AOutcome: TPluginSyncOutcome): Boolean;

    procedure StartAutoSync;
    procedure BeginShutdown;
    procedure StopAutoSync;
    procedure CheckNowAsync;

    function CurrentState: TPluginSyncState;
    property StorageRootDir: string read FConfig.StorageRootDir;
    property SlotRootDir: string read FSlotDir;
    property VersionsDir: string read FVersionsDir;
  end;

{ P-4 reusable 6-step clean host shutdown coordinator (completes < 1s). }
function ExecuteCleanPluginHostShutdown(ACloudSync: TPluginCloudSyncClient;
  AManager: TDeepBasePluginManager; AOnDetachPanels: TProc = nil;
  AOnReleaseUiHost: TProc = nil; AOnStopGpuClock: TProc = nil): Boolean;

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  System.IOUtils,
  System.JSON,
  System.Hash,
  System.Zip,
  System.Math,
  System.Types,
  System.DateUtils,
  System.Net.HttpClient,
  System.Net.URLClient,
  System.NetEncoding,
  DeepBase.Portable,
  DeepBase.Plugin.UI.Types;

type
  TPluginSyncWorkerThread = class(TThread)
  private
    FOwner: TPluginCloudSyncClient;
    FStopEvent: TEvent;
    FWakeNowEvent: TEvent;
    FIntervalSec: Integer;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TPluginCloudSyncClient;
      AStopEvent, AWakeNowEvent: TEvent; AIntervalSec: Integer);
  end;

function ComputeSha256HexBytes(const AData: TBytes): string;
var
  LHasher: THashSHA2;
begin
  LHasher := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  if Length(AData) > 0 then
    LHasher.Update(AData, Length(AData));
  Result := LowerCase(LHasher.HashAsString);
end;

function WriteFileAtomicDurable(const ATargetPath: string; const ABytes: TBytes): Boolean;
var
  LDir, LTmpPath: string;
  LStream: TFileStream;
begin
  Result := False;
  LDir := ExtractFileDir(ATargetPath);
  if LDir <> '' then
    TDirectory.CreateDirectory(LDir);
  LTmpPath := ATargetPath + '.tmp';
  try
    LStream := TFileStream.Create(LTmpPath, fmCreate or fmShareExclusive);
    try
      if Length(ABytes) > 0 then
        LStream.WriteBuffer(ABytes[0], Length(ABytes));
      {$IFDEF MSWINDOWS}
      FlushFileBuffers(LStream.Handle);
      {$ENDIF}
    finally
      LStream.Free;
    end;
    {$IFDEF MSWINDOWS}
    Result := MoveFileExW(PChar(LTmpPath), PChar(ATargetPath),
      MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH);
    if not Result then
      TFile.Delete(LTmpPath);
    {$ELSE}
    if TFile.Exists(ATargetPath) then
      TFile.Delete(ATargetPath);
    TFile.Move(LTmpPath, ATargetPath);
    Result := True;
    {$ENDIF}
  except
    if TFile.Exists(LTmpPath) then
      TFile.Delete(LTmpPath);
    Result := False;
  end;
end;

function IsFlatSafeEntryName(const AName: string; AForbidDll: Boolean): Boolean;
var
  LLow: string;
begin
  Result := False;
  if (AName = '') or (Pos('/', AName) > 0) or (Pos('\', AName) > 0) or
     (Pos(':', AName) > 0) or (Pos(#0, AName) > 0) or
     (AName = '.') or (AName = '..') or (Pos('..', AName) > 0) then
    Exit;
  LLow := LowerCase(AName);
  if AForbidDll and LLow.EndsWith('.dll') then
    Exit;
  Result := (LLow = CPluginCloudManifestName) or
            LLow.EndsWith('.plugin.json') or
            LLow.EndsWith('.dll');
end;

function IsDirOlderThanSec(const ADirPath: string; AMinAgeSec: Int64;
  ANowUtc: TDateTime): Boolean;
var
  LWriteUtc: TDateTime;
begin
  if AMinAgeSec <= 0 then
    Exit(True);
  try
    LWriteUtc := TDirectory.GetLastWriteTimeUtc(ADirPath);
    Result := SecondsBetween(ANowUtc, LWriteUtc) >= AMinAgeSec;
  except
    Result := False;
  end;
end;

{ TPluginSyncWorkerThread }

constructor TPluginSyncWorkerThread.Create(AOwner: TPluginCloudSyncClient;
  AStopEvent, AWakeNowEvent: TEvent; AIntervalSec: Integer);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FOwner := AOwner;
  FStopEvent := AStopEvent;
  FWakeNowEvent := AWakeNowEvent;
  FIntervalSec := Max(30, AIntervalSec);
end;

procedure TPluginSyncWorkerThread.Execute;
var
  LOutcome: TPluginSyncOutcome;
  LDelayMs: Integer;
  LHandles: THandleObjectArray;
  LSignaled: THandleObject;
begin
  SetLength(LHandles, 2);
  LHandles[0] := FStopEvent;
  LHandles[1] := FWakeNowEvent;
  if TEvent.WaitForMultiple(LHandles, Random(3000), False, LSignaled) = wrSignaled then
    if LSignaled = FStopEvent then
      Exit;
  while not Terminated do
  begin
    FWakeNowEvent.ResetEvent;
    FOwner.SyncOnce(LOutcome);
    if Terminated then
      Break;
    if LOutcome.Action = psaFailed then
      LDelayMs := Min(3600, Max(60, FIntervalSec * 2)) * 1000
    else
      LDelayMs := FIntervalSec * 1000;
    LDelayMs := LDelayMs + Random(5000);
    if TEvent.WaitForMultiple(LHandles, LDelayMs, False, LSignaled) = wrSignaled then
      if LSignaled = FStopEvent then
        Break;
  end;
end;

{ TPluginCloudSyncClient }

class function TPluginCloudSyncClient.DefaultStorageRoot(const AAppId: string): string;
var
  LClean: string;
begin
  LClean := Trim(AAppId);
  if LClean = '' then
    LClean := 'DeepBaseApp';
  if IsDeepKitPortableMode then
    Exit(TPath.Combine(ResolveDeepKitAppDataDir(LClean), 'Plugins'));
  Result := TPath.Combine(ResolveDeepKitAppDataDir(LClean), 'Plugins');
end;

constructor TPluginCloudSyncClient.Create(const AConfig: TPluginCloudSyncConfig;
  AManager: TDeepBasePluginManager);
begin
  inherited Create;
  FConfig := AConfig;
  // P-7: Auto-detect portable.flag so callers cannot accidentally leak HKCU writes.
  if IsDeepKitPortableMode then
    FConfig.PortableMode := True;
  if Trim(FConfig.Channel) = '' then
    FConfig.Channel := BuildHostDefaultChannel(FConfig.HostVersion);
  if Trim(FConfig.StorageRootDir) = '' then
    FConfig.StorageRootDir := DefaultStorageRoot(FConfig.AppId);
  if FConfig.PollIntervalSec <= 0 then
    FConfig.PollIntervalSec := 3600;
  if FConfig.HttpTimeoutMs <= 0 then
    FConfig.HttpTimeoutMs := 15000;
  if FConfig.MinGcAgeSec < 0 then
    FMinGcAgeSec := 0
  else if FConfig.MinGcAgeSec = 0 then
    FMinGcAgeSec := CPluginCloudDefaultGcAgeSec
  else
    FMinGcAgeSec := FConfig.MinGcAgeSec;

  FManager := AManager;
  FStateLock := TCriticalSection.Create;
  FStopEvent := TEvent.Create(nil, True, False, '');
  FWakeNowEvent := TEvent.Create(nil, True, False, '');
  FShuttingDown := 0;

  FSlotDir := ResolvePluginSlotRootDir(FConfig.StorageRootDir, FConfig.AppId, FConfig.Channel);
  FStatePath := TPath.Combine(FSlotDir, CPluginCloudStateFileName);
  FVersionsDir := TPath.Combine(FSlotDir, 'versions');
  FStagingRootDir := TPath.Combine(FSlotDir, 'staging');
  FTrashDir := TPath.Combine(FSlotDir, 'trash');
  FLeasesDir := TPath.Combine(FSlotDir, 'leases');
  FSlotLockPath := TPath.Combine(FSlotDir, 'slot.lock');
  FTrialLeasePath := TPath.Combine(FSlotDir, 'trial.owner.lease');
  FReaderLease := TPluginGenerationReaderLease.Create(FLeasesDir);
  FTrialLease := TPluginTrialOwnerLease.Create(FTrialLeasePath);
  FHighWater := TPluginHighWaterStore.Create(FConfig.AppId, FConfig.Channel, FConfig.PortableMode);

  FState := Default(TPluginSyncState);
  TDirectory.CreateDirectory(FVersionsDir);
  TDirectory.CreateDirectory(FStagingRootDir);
  TDirectory.CreateDirectory(FTrashDir);
  TDirectory.CreateDirectory(FLeasesDir);

  FStateLock.Enter;
  try
    LoadStateUnlocked;
  finally
    FStateLock.Leave;
  end;
end;

destructor TPluginCloudSyncClient.Destroy;
begin
  StopAutoSync;
  FreeAndNil(FTrialLease);
  FreeAndNil(FReaderLease);
  FreeAndNil(FHighWater);
  FreeAndNil(FWakeNowEvent);
  FreeAndNil(FStopEvent);
  FreeAndNil(FStateLock);
  inherited Destroy;
end;

function TPluginCloudSyncClient.NowUtc: TDateTime;
begin
  if Assigned(FConfig.NowUtcProvider) then
    Result := FConfig.NowUtcProvider()
  else
    Result := TManifestVerifier.CurrentUtcTime;
end;

function TPluginCloudSyncClient.GetVersionDir(AGeneration: Int64): string;
begin
  Result := TPath.Combine(FVersionsDir, IntToStr(AGeneration));
end;

function TPluginCloudSyncClient.ReconcileAnchorUnlocked: THighWaterAnchor;
var
  LStateGen: Int64;
  LStateSha: string;
begin
  LStateGen := FState.MaxSeenGen;
  LStateSha := FState.MaxSeenSha256;
  if FState.CommittedGen > LStateGen then
  begin
    LStateGen := FState.CommittedGen;
    LStateSha := FState.CommittedManifestSha256;
  end;
  Result := FHighWater.Reconcile(
    LStateGen, LStateSha, FConfig.HostFloorGen,
    FConfig.OnReadMaxSeenGen, FConfig.OnReadMaxSeenSha256);
  if Result.MaxSeenGen > FState.MaxSeenGen then
  begin
    FState.MaxSeenGen := Result.MaxSeenGen;
    FState.MaxSeenSha256 := Result.MaxSeenSha256;
  end;
end;

procedure TPluginCloudSyncClient.AdvanceAnchorUnlocked(AGeneration: Int64;
  const AManifestSha256: string);
var
  LCleanSha: string;
begin
  if AGeneration <= 0 then
    Exit;
  LCleanSha := LowerCase(Trim(AManifestSha256));
  if AGeneration > FState.MaxSeenGen then
  begin
    FState.MaxSeenGen := AGeneration;
    FState.MaxSeenSha256 := LCleanSha;
  end
  else if (AGeneration = FState.MaxSeenGen) and (FState.MaxSeenSha256 = '') then
    FState.MaxSeenSha256 := LCleanSha;
  FHighWater.Persist(FState.MaxSeenGen, FState.MaxSeenSha256,
    FConfig.OnWriteMaxSeenGen, FConfig.OnWriteMaxSeenSha256);
end;

function TPluginCloudSyncClient.LoadStateUnlocked: Boolean;
var
  LText: string;
  LVal: TJSONValue;
  LObj, LQObj: TJSONObject;
  LQArr: TJSONArray;
  I: Integer;
  LQ: TPluginQuarantineEntry;
begin
  Result := False;
  FState := Default(TPluginSyncState);
  if not TFile.Exists(FStatePath) then
    Exit;
  try
    LText := TFile.ReadAllText(FStatePath, TEncoding.UTF8);
    LVal := TJSONObject.ParseJSONValue(LText);
    if not (LVal is TJSONObject) then
    begin
      LVal.Free;
      Exit;
    end;
    try
      LObj := TJSONObject(LVal);
      LObj.TryGetValue<Int64>('committed_gen', FState.CommittedGen);
      LObj.TryGetValue<string>('committed_manifest_sha256', FState.CommittedManifestSha256);
      LObj.TryGetValue<Int64>('previous_gen', FState.PreviousGen);
      LObj.TryGetValue<Int64>('pending_gen', FState.PendingGen);
      LObj.TryGetValue<string>('pending_manifest_sha256', FState.PendingManifestSha256);
      LObj.TryGetValue<Int64>('trial_gen', FState.TrialGen);
      LObj.TryGetValue<string>('trial_manifest_sha256', FState.TrialManifestSha256);
      LObj.TryGetValue<Integer>('trial_attempts', FState.TrialAttempts);
      LObj.TryGetValue<Int64>('max_seen_gen', FState.MaxSeenGen);
      LObj.TryGetValue<string>('max_seen_sha256', FState.MaxSeenSha256);
      if LObj.TryGetValue<TJSONArray>('quarantined', LQArr) and (LQArr <> nil) then
      begin
        SetLength(FState.Quarantined, 0);
        for I := 0 to LQArr.Count - 1 do
          if LQArr.Items[I] is TJSONObject then
          begin
            LQObj := TJSONObject(LQArr.Items[I]);
            LQ := Default(TPluginQuarantineEntry);
            LQObj.TryGetValue<Int64>('generation', LQ.Generation);
            LQObj.TryGetValue<string>('manifest_sha256', LQ.ManifestSha256);
            LQObj.TryGetValue<string>('reason', LQ.Reason);
            if LQ.Generation > 0 then
              FState.Quarantined := FState.Quarantined + [LQ];
          end;
      end;
      Result := True;
    finally
      LVal.Free;
    end;
  except
    FState := Default(TPluginSyncState);
    Result := False;
  end;
end;

function TPluginCloudSyncClient.SaveStateUnlocked: Boolean;
var
  LObj, LQObj: TJSONObject;
  LQArr: TJSONArray;
  I: Integer;
  LBytes: TBytes;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('schema_version', TJSONNumber.Create(2));
    LObj.AddPair('committed_gen', TJSONNumber.Create(FState.CommittedGen));
    LObj.AddPair('committed_manifest_sha256', FState.CommittedManifestSha256);
    LObj.AddPair('previous_gen', TJSONNumber.Create(FState.PreviousGen));
    LObj.AddPair('pending_gen', TJSONNumber.Create(FState.PendingGen));
    LObj.AddPair('pending_manifest_sha256', FState.PendingManifestSha256);
    LObj.AddPair('trial_gen', TJSONNumber.Create(FState.TrialGen));
    LObj.AddPair('trial_manifest_sha256', FState.TrialManifestSha256);
    LObj.AddPair('trial_attempts', TJSONNumber.Create(FState.TrialAttempts));
    LObj.AddPair('max_seen_gen', TJSONNumber.Create(FState.MaxSeenGen));
    LObj.AddPair('max_seen_sha256', LowerCase(Trim(FState.MaxSeenSha256)));
    LQArr := TJSONArray.Create;
    for I := 0 to High(FState.Quarantined) do
    begin
      LQObj := TJSONObject.Create;
      LQObj.AddPair('generation', TJSONNumber.Create(FState.Quarantined[I].Generation));
      LQObj.AddPair('manifest_sha256', LowerCase(FState.Quarantined[I].ManifestSha256));
      LQObj.AddPair('reason', FState.Quarantined[I].Reason);
      LQArr.AddElement(LQObj);
    end;
    LObj.AddPair('quarantined', LQArr);
    LBytes := TEncoding.UTF8.GetBytes(LObj.ToJSON);
    Result := WriteFileAtomicDurable(FStatePath, LBytes);
  finally
    LObj.Free;
  end;
end;

function TPluginCloudSyncClient.IsQuarantinedUnlocked(AGeneration: Int64;
  const AManifestSha256: string): Boolean;
var
  I: Integer;
  LClean: string;
begin
  Result := False;
  LClean := LowerCase(Trim(AManifestSha256));
  // P-6: Strictly match non-empty (gen, lower(sha256)) so empty hashes never poison valid builds.
  if (AGeneration <= 0) or (LClean = '') then
    Exit(False);
  for I := 0 to High(FState.Quarantined) do
    if (FState.Quarantined[I].Generation = AGeneration) and
       (FState.Quarantined[I].ManifestSha256 <> '') and
       SameText(FState.Quarantined[I].ManifestSha256, LClean) then
      Exit(True);
end;

procedure TPluginCloudSyncClient.AddQuarantineUnlocked(AGeneration: Int64;
  const AManifestSha256, AReason: string);
var
  LQ: TPluginQuarantineEntry;
  LKeep: TArray<TPluginQuarantineEntry>;
  I, LStart: Integer;
  LClean: string;
begin
  LClean := LowerCase(Trim(AManifestSha256));
  if (AGeneration <= 0) or (LClean = '') or IsQuarantinedUnlocked(AGeneration, LClean) then
    Exit;
  // Prune entries older than CommittedGen and cap quarantine table at 32 entries.
  SetLength(LKeep, 0);
  for I := 0 to High(FState.Quarantined) do
    if (FState.CommittedGen <= 0) or (FState.Quarantined[I].Generation >= FState.CommittedGen) then
      LKeep := LKeep + [FState.Quarantined[I]];
  LQ.Generation := AGeneration;
  LQ.ManifestSha256 := LClean;
  LQ.Reason := AReason;
  LKeep := LKeep + [LQ];
  if Length(LKeep) > 32 then
  begin
    LStart := Length(LKeep) - 32;
    FState.Quarantined := Copy(LKeep, LStart, 32);
  end
  else
    FState.Quarantined := LKeep;
end;

procedure TPluginCloudSyncClient.MoveDirToTrash(const ADirPath: string);
var
  LDest: string;
begin
  if not TDirectory.Exists(ADirPath) then
    Exit;
  TDirectory.CreateDirectory(FTrashDir);
  LDest := TPath.Combine(FTrashDir,
    Format('%s_%d', [ExtractFileName(ADirPath), GetTickCount64]));
  try
    TDirectory.Move(ADirPath, LDest);
  except
    // Leave in place if another process holds a file handle
  end;
end;

procedure TPluginCloudSyncClient.GarbageCollectVersionsUnlocked;
var
  LDirs: TArray<string>;
  LDir, LLeaf: string;
  LGen: Int64;
  LNow: TDateTime;
begin
  LNow := NowUtc;
  if TDirectory.Exists(FVersionsDir) then
  begin
    LDirs := TDirectory.GetDirectories(FVersionsDir);
    for LDir in LDirs do
    begin
      LLeaf := ExtractFileName(LDir);
      if TryStrToInt64(LLeaf, LGen) then
      begin
        if (LGen = FState.CommittedGen) or (LGen = FState.PreviousGen) or
           (LGen = FState.PendingGen) or (LGen = FState.TrialGen) then
          Continue;
        if TPluginGenerationReaderLease.IsGenerationLeased(FLeasesDir, LGen) then
          Continue;
        if not IsDirOlderThanSec(LDir, FMinGcAgeSec, LNow) then
          Continue;
        try
          TDirectory.Delete(LDir, True);
        except
          // Another process may still hold a loaded DLL; retry next GC
        end;
      end;
    end;
  end;
  if TDirectory.Exists(FStagingRootDir) then
  begin
    LDirs := TDirectory.GetDirectories(FStagingRootDir);
    for LDir in LDirs do
      if IsDirOlderThanSec(LDir, CPluginCloudDefaultGcAgeSec, LNow) then
        try TDirectory.Delete(LDir, True); except end;
  end;
  if TDirectory.Exists(FTrashDir) then
  begin
    LDirs := TDirectory.GetDirectories(FTrashDir);
    for LDir in LDirs do
      if IsDirOlderThanSec(LDir, FMinGcAgeSec, LNow) then
        try TDirectory.Delete(LDir, True); except end;
  end;
end;

function TPluginCloudSyncClient.CreateConfiguredVerifier(AMinGen: Int64;
  AAllowExpired: Boolean): TSignedManifestDllTrustVerifier;
var
  LPair: TPair<string, string>;
begin
  Result := TSignedManifestDllTrustVerifier.Create('', AMinGen);
  Result.AllowExpired := AAllowExpired;
  Result.ExpectedKeyUsage := CPluginCloudKeyUsage;
  Result.ExpectedArtifactType := CPluginCloudArtifactType;
  Result.ExpectedAppId := FConfig.AppId;
  Result.RequireAppIdMatch := FConfig.AppId <> '';
  Result.ExpectedChannel := FConfig.Channel;
  Result.HostVersion := FConfig.HostVersion;
  Result.NowProvider :=
    function: TDateTime
    begin
      Result := NowUtc;
    end;
  for LPair in FConfig.TrustedKeys do
    Result.AddTrustedKey(LPair.Key, LPair.Value);
end;

function TPluginCloudSyncClient.BuildVerifierForDir(AMinGen: Int64;
  AAllowExpired: Boolean): IDeepBaseDllTrustVerifier;
begin
  Result := CreateConfiguredVerifier(AMinGen, AAllowExpired);
end;

function TPluginCloudSyncClient.ShouldQuarantineCategory(ACat: TVerifyFailureCategory): Boolean;
begin
  Result := ACat in [vfcSignatureOrTamper, vfcSchemaOrFileSet];
end;

function TPluginCloudSyncClient.HasNoCloudSafeModeFlag: Boolean;
var
  I: Integer;
begin
  Result := FConfig.ForceSafeMode;
  if Result then
    Exit;
  for I := 1 to ParamCount do
    if SameText(ParamStr(I), '--no-cloud-plugins') then
      Exit(True);
end;

function TPluginCloudSyncClient.PrepareStartupPluginsDirectory(out AActiveDir: string;
  out AUsingCloudGen: Boolean): Boolean;
var
  LSlotLock: TPluginSlotFileLock;
  LCandGen, LAnchorGen: Int64;
  LAnchor: THighWaterAnchor;
  LCandDir, LReason: string;
  LVerifier: TSignedManifestDllTrustVerifier;
  LMeta: TManifestMetadata;
  LFailCat: TVerifyFailureCategory;
  LOwnedLock, LOtherOwnsTrial: Boolean;
begin
  AActiveDir := FConfig.FallbackPluginsDir;
  AUsingCloudGen := False;
  Result := False;
  if HasNoCloudSafeModeFlag then
    Exit;

  LSlotLock := TPluginSlotFileLock.Create(FSlotLockPath);
  try
    LOwnedLock := LSlotLock.TryAcquire;
    FStateLock.Enter;
    try
      LoadStateUnlocked;
      LAnchor := ReconcileAnchorUnlocked;
      if LAnchor.ConflictDetected then
        Exit(False);
      LAnchorGen := Max(1, LAnchor.MaxSeenGen);

      // 2-strike trial crash quarantine (only mutate state if we hold slot.lock
      // and no other live process owns the current trial lease)
      LOtherOwnsTrial := FTrialLease.IsHeldByOtherProcess;
      if LOwnedLock and (not LOtherOwnsTrial) then
      begin
        if (FState.TrialGen > 0) and (FState.TrialAttempts >= 2) then
        begin
          AddQuarantineUnlocked(FState.TrialGen, FState.TrialManifestSha256,
            'startup_trial_crash_2_strikes');
          FState.TrialGen := 0;
          FState.TrialManifestSha256 := '';
          FState.TrialAttempts := 0;
          SaveStateUnlocked;
        end;

        if (FState.TrialGen = 0) and (FState.PendingGen > 0) then
        begin
          if IsQuarantinedUnlocked(FState.PendingGen, FState.PendingManifestSha256) then
          begin
            FState.PendingGen := 0;
            FState.PendingManifestSha256 := '';
            SaveStateUnlocked;
          end
          else if FTrialLease.TryAcquire(Format('gen_%d_%d', [FState.PendingGen, GetTickCount64])) then
          begin
            FState.TrialGen := FState.PendingGen;
            FState.TrialManifestSha256 := FState.PendingManifestSha256;
            FState.TrialAttempts := 1;
            FState.PendingGen := 0;
            FState.PendingManifestSha256 := '';
            SaveStateUnlocked;
          end;
        end
        else if (FState.TrialGen > 0) and
                FTrialLease.TryAcquire(Format('gen_%d_%d', [FState.TrialGen, GetTickCount64])) then
        begin
          Inc(FState.TrialAttempts);
          SaveStateUnlocked;
        end;
      end;

      // Try trial_gen only when we own its lease; otherwise prefer committed_gen
      if (FState.TrialGen > 0) and (FTrialLease.OwnsLease or (not LOwnedLock)) and (not LOtherOwnsTrial) then
      begin
        LCandGen := FState.TrialGen;
        LCandDir := GetVersionDir(LCandGen);
        LFailCat := vfcNone;
        // P-3: First-time TrialGen MUST enforce AllowExpired=False (AllowExpired=True only for CommittedGen).
        LVerifier := CreateConfiguredVerifier(LAnchorGen, False);
        try
          if LVerifier.VerifyDirectoryExactFileSet(LCandDir, LMeta, LReason) then
          begin
            FReaderLease.Acquire(LCandGen);
            AActiveDir := LCandDir;
            AUsingCloudGen := True;
            Result := True;
            if FManager <> nil then
            begin
              FManager.DllTrustVerifier := BuildVerifierForDir(LAnchorGen, False);
              FManager.SetPluginsDirectory(LCandDir);
            end;
            Exit;
          end;
          LFailCat := LVerifier.LastFailureCategory;
        finally
          LVerifier.Free;
        end;
        if LOwnedLock then
        begin
          FTrialLease.Release;
          if ShouldQuarantineCategory(LFailCat) then
            AddQuarantineUnlocked(FState.TrialGen, FState.TrialManifestSha256, 'trial_verify_failed: ' + LReason)
          else
          begin
            // P-3: Pre-trial expiry/skew/unknown key/incompatible host parks cleanly with 0 strikes.
            FState.PendingGen := FState.TrialGen;
            FState.PendingManifestSha256 := FState.TrialManifestSha256;
          end;
          FState.TrialGen := 0;
          FState.TrialManifestSha256 := '';
          FState.TrialAttempts := 0;
          SaveStateUnlocked;
        end;
      end;

      if FState.CommittedGen > 0 then
      begin
        LCandGen := FState.CommittedGen;
        LCandDir := GetVersionDir(LCandGen);
        if not TDirectory.Exists(LCandDir) then
        begin
          if LOwnedLock then
          begin
            FState.CommittedGen := 0;
            FState.CommittedManifestSha256 := '';
            SaveStateUnlocked;
          end;
          Exit;
        end;
        LVerifier := CreateConfiguredVerifier(LAnchorGen, True);
        try
          if LVerifier.VerifyDirectoryExactFileSet(LCandDir, LMeta, LReason) then
          begin
            FReaderLease.Acquire(LCandGen);
            AActiveDir := LCandDir;
            AUsingCloudGen := True;
            Result := True;
            if FManager <> nil then
            begin
              FManager.DllTrustVerifier := BuildVerifierForDir(LAnchorGen, True);
              FManager.SetPluginsDirectory(LCandDir);
            end;
            Exit;
          end;
        finally
          LVerifier.Free;
        end;
      end;
    finally
      FStateLock.Leave;
    end;
  finally
    LSlotLock.Free;
  end;
end;

procedure TPluginCloudSyncClient.ConfirmStartupHealthy;
var
  LSlotLock: TPluginSlotFileLock;
begin
  LSlotLock := TPluginSlotFileLock.Create(FSlotLockPath);
  try
    if not LSlotLock.TryAcquire then
      Exit;
    FStateLock.Enter;
    try
      if (FState.TrialGen > 0) and FTrialLease.OwnsLease then
      begin
        if FState.CommittedGen <> FState.TrialGen then
          FState.PreviousGen := FState.CommittedGen;
        FState.CommittedGen := FState.TrialGen;
        FState.CommittedManifestSha256 := FState.TrialManifestSha256;
        FState.TrialGen := 0;
        FState.TrialManifestSha256 := '';
        FState.TrialAttempts := 0;
        FTrialLease.Release;
        AdvanceAnchorUnlocked(FState.CommittedGen, FState.CommittedManifestSha256);
        SaveStateUnlocked;
        GarbageCollectVersionsUnlocked;
      end
      else if FState.CommittedGen > 0 then
      begin
        AdvanceAnchorUnlocked(FState.CommittedGen, FState.CommittedManifestSha256);
        GarbageCollectVersionsUnlocked;
      end;
    finally
      FStateLock.Leave;
    end;
  finally
    LSlotLock.Free;
  end;
end;

function TPluginCloudSyncClient.ParseArtifactKindMap(const AManifestPath: string;
  out AArtifacts: TDictionary<string, string>; out AReason: string): Boolean;
var
  LVal: TJSONValue;
  LRoot, LPlugins, LItem: TJSONObject;
  LPair: TJSONPair;
  LName, LSha: string;
begin
  Result := False;
  AReason := '';
  AArtifacts := TDictionary<string, string>.Create;
  if not TFile.Exists(AManifestPath) then
  begin
    AReason := 'Manifest missing: ' + AManifestPath;
    Exit;
  end;
  try
    LVal := TJSONObject.ParseJSONValue(TFile.ReadAllText(AManifestPath, TEncoding.UTF8));
    if not (LVal is TJSONObject) then
    begin
      LVal.Free;
      AReason := 'Manifest root is not JSON object';
      Exit;
    end;
    try
      LRoot := TJSONObject(LVal);
      if not LRoot.TryGetValue<TJSONObject>('plugins', LPlugins) or (LPlugins = nil) then
      begin
        AReason := 'Manifest missing plugins map';
        Exit;
      end;
      for LPair in LPlugins do
      begin
        if not (LPair.JsonValue is TJSONObject) then
        begin
          AReason := 'Invalid plugin item in manifest';
          Exit;
        end;
        LItem := TJSONObject(LPair.JsonValue);
        LSha := '';
        LItem.TryGetValue<string>('sha256', LSha);
        LName := '';
        if LItem.TryGetValue<string>('dll', LName) and (LName <> '') then
          AArtifacts.AddOrSetValue(LowerCase(LName), 'dll:' + LowerCase(LSha))
        else if LItem.TryGetValue<string>('file', LName) and (LName <> '') then
          AArtifacts.AddOrSetValue(LowerCase(LName), 'file:' + LowerCase(LSha))
        else
        begin
          AReason := 'Plugin entry must declare dll or file';
          Exit;
        end;
      end;
      Result := True;
    finally
      LVal.Free;
    end;
  except
    on E: Exception do
    begin
      AReason := 'Failed parsing manifest map: ' + E.Message;
      Result := False;
    end;
  end;
end;

function TPluginCloudSyncClient.HasNativeDllDiff(const AOldDir, ANewDir: string;
  out AReason: string): Boolean;
var
  LOldMap, LNewMap: TDictionary<string, string>;
  LPair: TPair<string, string>;
  LOtherVal: string;
begin
  Result := False;
  AReason := '';
  LOldMap := nil;
  LNewMap := nil;
  try
    if (AOldDir <> '') and TFile.Exists(TPath.Combine(AOldDir, CPluginCloudManifestName)) then
    begin
      if not ParseArtifactKindMap(TPath.Combine(AOldDir, CPluginCloudManifestName), LOldMap, AReason) then
        Exit(True);
    end
    else
      LOldMap := TDictionary<string, string>.Create;

    if not ParseArtifactKindMap(TPath.Combine(ANewDir, CPluginCloudManifestName), LNewMap, AReason) then
      Exit(True);

    for LPair in LNewMap do
      if LPair.Value.StartsWith('dll:') then
        if (not LOldMap.TryGetValue(LPair.Key, LOtherVal)) or (not SameText(LOtherVal, LPair.Value)) then
          Exit(True);
    for LPair in LOldMap do
      if LPair.Value.StartsWith('dll:') then
        if (not LNewMap.TryGetValue(LPair.Key, LOtherVal)) or (not SameText(LOtherVal, LPair.Value)) then
          Exit(True);
  finally
    LOldMap.Free;
    LNewMap.Free;
  end;
end;

function TPluginCloudSyncClient.SafeExtractFlatZip(const AZipBytes: TBytes;
  const ADestDir: string; out AReason: string): Boolean;
var
  LStream: TBytesStream;
  LZip: TZipFile;
  LSeen: TDictionary<string, Boolean>;
  I: Integer;
  LName, LLow, LOutFile: string;
  LTotalSize: Int64;
  LData: TBytes;
  LForbidDll: Boolean;
begin
  Result := False;
  AReason := '';
  LForbidDll := IsPackOnlyChannel(FConfig.Channel);
  if (Length(AZipBytes) = 0) or (Length(AZipBytes) > CPluginCloudMaxZipBytes) then
  begin
    AReason := 'Bundle ZIP size out of range (1..16 MiB)';
    Exit;
  end;
  if TDirectory.Exists(ADestDir) then
    TDirectory.Delete(ADestDir, True);
  TDirectory.CreateDirectory(ADestDir);

  LStream := TBytesStream.Create(AZipBytes);
  LZip := TZipFile.Create;
  LSeen := TDictionary<string, Boolean>.Create;
  try
    try
      LZip.Open(LStream, zmRead);
      if (LZip.FileCount = 0) or (LZip.FileCount > CPluginCloudMaxFiles) then
      begin
        AReason := 'Bundle ZIP file count out of range (1..64)';
        Exit;
      end;
      LTotalSize := 0;
      for I := 0 to LZip.FileCount - 1 do
      begin
        LName := LZip.FileNames[I];
        if not IsFlatSafeEntryName(LName, LForbidDll) then
        begin
          AReason := 'Disallowed or unsafe ZIP entry: ' + LName;
          Exit;
        end;
        LLow := LowerCase(LName);
        if LSeen.ContainsKey(LLow) then
        begin
          AReason := 'Duplicate ZIP entry: ' + LName;
          Exit;
        end;
        LSeen.Add(LLow, True);

        // P-6: Pre-check declared UncompressedSize before extracting bytes (anti zip-bomb).
        if (LZip.FileInfo[I].UncompressedSize > CPluginCloudMaxUnzipBytes) or
           ((LTotalSize + LZip.FileInfo[I].UncompressedSize) > CPluginCloudMaxUnzipBytes) then
        begin
          AReason := 'Bundle declared uncompressed size exceeds 32 MiB limit';
          Exit;
        end;
        if LLow.EndsWith('.plugin.json') and (LZip.FileInfo[I].UncompressedSize > CPluginCloudMaxJsonBytes) then
        begin
          AReason := 'Data plugin JSON exceeds 128 KiB limit: ' + LName;
          Exit;
        end;
        LZip.Read(I, LData);
        Inc(LTotalSize, Length(LData));
        if LTotalSize > CPluginCloudMaxUnzipBytes then
        begin
          AReason := 'Bundle uncompressed size exceeds 32 MiB limit';
          Exit;
        end;
        if LLow.EndsWith('.plugin.json') and (Length(LData) > CPluginCloudMaxJsonBytes) then
        begin
          AReason := 'Data plugin JSON exceeds 128 KiB limit: ' + LName;
          Exit;
        end;
        LOutFile := TPath.Combine(ADestDir, LName);
        TFile.WriteAllBytes(LOutFile, LData);
      end;
      if not TFile.Exists(TPath.Combine(ADestDir, CPluginCloudManifestName)) then
      begin
        AReason := 'Bundle missing plugins.manifest.json';
        Exit;
      end;
      Result := True;
    except
      on E: Exception do
      begin
        AReason := 'ZIP extraction failed: ' + E.Message;
        Result := False;
      end;
    end;
  finally
    LSeen.Free;
    LZip.Free;
    LStream.Free;
  end;
end;

function TPluginCloudSyncClient.IsSafeUrl(const AUrl: string): Boolean;
var
  LUri: TURI;
  LScheme, LHost: string;
begin
  Result := False;
  try
    LUri := TURI.Create(Trim(AUrl));
    LScheme := LowerCase(LUri.Scheme);
    LHost := LowerCase(LUri.Host);
    if LScheme = 'https' then
      Result := LHost <> ''
    else if LScheme = 'http' then
      Result := (LHost = '127.0.0.1') or (LHost = 'localhost') or (LHost = '::1') or (LHost = '[::1]');
  except
    Result := False;
  end;
end;

function TPluginCloudSyncClient.DefaultHttpGetBytes(const AUrl: string;
  ATimeoutMs: Integer): TBytes;
var
  LClient, LDetClient: THTTPClient;
  LAsync, LDetAsync: IAsyncResult;
  LResp: IHTTPResponse;
  LMem, LDetMem: TMemoryStream;
  LStartTick: UInt64;
  LExpectedSha, LActualSha: string;
begin
  Result := nil;
  if FShuttingDown <> 0 then
    raise Exception.Create('HTTP cancelled: shutting down');
  LClient := THTTPClient.Create;
  LMem := TMemoryStream.Create;
  LAsync := nil;
  try
    LClient.ConnectionTimeout := ATimeoutMs;
    LClient.ResponseTimeout := ATimeoutMs;
    LStartTick := GetTickCount64;
    LAsync := LClient.BeginGet(AUrl, LMem);
    while not LAsync.IsCompleted do
    begin
      if (FStopEvent.WaitFor(25) = wrSignaled) or (FShuttingDown <> 0) or
         (Int64(GetTickCount64 - LStartTick) > Int64(ATimeoutMs) + 2000) then
      begin
        LAsync.Cancel;
        // Detach teardown so worker thread never blocks on WinHTTP cancel.
        LDetClient := LClient; LDetMem := LMem; LDetAsync := LAsync;
        LClient := nil; LMem := nil; LAsync := nil;
        TThread.CreateAnonymousThread(
          procedure
          begin
            try try THTTPClient.EndAsyncHTTP(LDetAsync); except end;
            finally LDetMem.Free; LDetClient.Free; end;
          end).Start;
        raise Exception.Create('HTTP cancelled: shutting down');
      end;
    end;
    LResp := THTTPClient.EndAsyncHTTP(LAsync);
    LAsync := nil;
    if FShuttingDown <> 0 then
      raise Exception.Create('HTTP cancelled: shutting down');
    if LResp = nil then
      raise Exception.CreateFmt('HTTP GET failed (%s)', [AUrl]);
    if LResp.StatusCode = 409 then
      raise Exception.Create('HTTP_409_EXPIRED: plugin release expired');
    if LResp.StatusCode <> 200 then
      raise Exception.CreateFmt('HTTP GET status %d (%s)', [LResp.StatusCode, AUrl]);
    if (LResp.ContentLength > CPluginCloudMaxZipBytes) or (LMem.Size > CPluginCloudMaxZipBytes) then
      raise Exception.Create('HTTP response exceeds 16 MiB download limit');
    SetLength(Result, LMem.Size);
    if LMem.Size > 0 then
    begin
      LMem.Position := 0;
      LMem.ReadBuffer(Result[0], LMem.Size);
    end;
    LExpectedSha := LowerCase(Trim(LResp.HeaderValue['X-Plugin-Bundle-SHA256']));
    if LExpectedSha <> '' then
    begin
      LActualSha := ComputeSha256HexBytes(Result);
      if LActualSha <> LExpectedSha then
        raise Exception.Create('X-Plugin-Bundle-SHA256 mismatch on download');
    end;
  finally
    LAsync := nil;
    FreeAndNil(LMem);
    FreeAndNil(LClient);
  end;
end;

function TPluginCloudSyncClient.DoHttpGet(const AUrl: string): TBytes;
begin
  if not IsSafeUrl(AUrl) then
    raise Exception.Create('Insecure non-HTTPS URL rejected: ' + AUrl);
  if Assigned(FConfig.HttpGetBytes) then
    Result := FConfig.HttpGetBytes(AUrl, FConfig.HttpTimeoutMs)
  else
    Result := DefaultHttpGetBytes(AUrl, FConfig.HttpTimeoutMs);
end;

function TPluginCloudSyncClient.ResolveDownloadUrl(const ADownloadPath: string): string;
var
  LBase: string;
begin
  if ADownloadPath.StartsWith('https://', True) or ADownloadPath.StartsWith('http://', True) then
    Exit(ADownloadPath);
  LBase := FConfig.BaseUrl;
  while LBase.EndsWith('/') do
    Delete(LBase, Length(LBase), 1);
  if ADownloadPath.StartsWith('/') then
    Result := LBase + ADownloadPath
  else
    Result := LBase + '/' + ADownloadPath;
end;

function TPluginCloudSyncClient.ReadAndValidatePackBytes(const ADir: string;
  out APacks: TArray<TPair<string, TBytes>>; out AReason: string): Boolean;
var
  LFiles: TArray<string>;
  LFile, LName: string;
  LBytes: TBytes;
begin
  Result := False;
  AReason := '';
  SetLength(APacks, 0);
  if not TDirectory.Exists(ADir) then
  begin
    AReason := 'Pack directory missing: ' + ADir;
    Exit;
  end;
  LFiles := TDirectory.GetFiles(ADir, '*.plugin.json');
  for LFile in LFiles do
  begin
    LName := ExtractFileName(LFile);
    LBytes := TFile.ReadAllBytes(LFile);
    if Assigned(FConfig.OnValidatePackJson) and (not FConfig.OnValidatePackJson(LName, LBytes)) then
    begin
      AReason := 'Pack validation rejected: ' + LName;
      Exit;
    end;
    APacks := APacks + [TPair<string, TBytes>.Create(LName, LBytes)];
  end;
  Result := True;
end;

function TPluginCloudSyncClient.PromoteStageDir(const AStageDir, ATargetDir,
  AExpectedManSha: string; AMinGen: Int64; out AReason: string): Boolean;
var
  LVerifier: TSignedManifestDllTrustVerifier;
  LMeta: TManifestMetadata;
  LExistingSha, LIgnore: string;
begin
  Result := False;
  AReason := '';
  try
    if TDirectory.Exists(ATargetDir) then
    begin
      LVerifier := CreateConfiguredVerifier(AMinGen, True);
      try
        if LVerifier.VerifyDirectoryExactFileSet(ATargetDir, LMeta, LIgnore) then
        begin
          LExistingSha := ComputeSha256HexBytes(
            TFile.ReadAllBytes(TPath.Combine(ATargetDir, CPluginCloudManifestName)));
          if SameText(LExistingSha, AExpectedManSha) then
            Exit(True);
        end;
      finally
        LVerifier.Free;
      end;
      // P-7: Never move a mismatched generation dir while another live process holds a reader lease.
      var LLeafGen: Int64;
      if TryStrToInt64(ExtractFileName(ATargetDir), LLeafGen) and
         TPluginGenerationReaderLease.IsGenerationLeased(FLeasesDir, LLeafGen) then
      begin
        AReason := 'Existing generation directory has an active reader lease';
        Exit(False);
      end;
      // Never delete an existing generation dir in place; quarantine it into trash\
      MoveDirToTrash(ATargetDir);
      if TDirectory.Exists(ATargetDir) then
      begin
        AReason := 'Existing generation directory is locked and cannot be moved to trash';
        Exit(False);
      end;
    end;
    TDirectory.CreateDirectory(ExtractFileDir(ATargetDir));
    TDirectory.Move(AStageDir, ATargetDir);
    Result := True;
  except
    on E: Exception do
    begin
      AReason := 'Failed promoting staged generation: ' + E.Message;
      Result := False;
    end;
  end;
end;

function TPluginCloudSyncClient.ApplyPackOrDataCommit(ARemoteGen: Int64;
  const AManifestSha256, ATargetDir, AHumanEdition: string;
  out AOutcome: TPluginSyncOutcome): Boolean;
var
  LPacks: TArray<TPair<string, TBytes>>;
  LReason: string;
  LDeferred, LOk, LSaveOk: Boolean;
  LAnchorGen, LPrevGen: Int64;
  I: Integer;
  LRunSwap: TProc;
begin
  Result := False;
  if FShuttingDown <> 0 then
  begin
    AOutcome.Action := psaFailed;
    AOutcome.ErrorCode := 'shutting_down';
    AOutcome.Message := 'Client shutting down';
    Exit;
  end;

  if not ReadAndValidatePackBytes(ATargetDir, LPacks, LReason) then
  begin
    AOutcome.Action := psaFailed;
    AOutcome.ErrorCode := 'pack_validation_failed';
    AOutcome.Message := LReason;
    Exit;
  end;

  if FManager = nil then
  begin
    FStateLock.Enter;
    try
      if FState.CommittedGen <> ARemoteGen then
        FState.PreviousGen := FState.CommittedGen;
      FState.CommittedGen := ARemoteGen;
      FState.CommittedManifestSha256 := AManifestSha256;
      if FState.PendingGen <= ARemoteGen then
      begin
        FState.PendingGen := 0;
        FState.PendingManifestSha256 := '';
      end;
      AdvanceAnchorUnlocked(ARemoteGen, AManifestSha256);
      LSaveOk := SaveStateUnlocked;
      if LSaveOk then
        GarbageCollectVersionsUnlocked;
      AOutcome.ActiveGeneration := FState.CommittedGen;
      AOutcome.PendingGeneration := FState.PendingGen;
    finally
      FStateLock.Leave;
    end;
    if not LSaveOk then
    begin
      AOutcome.Action := psaFailed;
      AOutcome.ErrorCode := 'state_commit_failed';
      AOutcome.Message := 'Failed persisting sync_state.json';
      Exit;
    end;
    if Assigned(FConfig.OnPackCommittedBytes) then
      for I := 0 to High(LPacks) do
        FConfig.OnPackCommittedBytes(LPacks[I].Key, LPacks[I].Value);
    AOutcome.Action := psaHotSwappedData;
    AOutcome.HumanEdition := AHumanEdition;
    AOutcome.Message := Format('Applied pack update %s (gen %d)', [AHumanEdition, ARemoteGen]);
    Exit(True);
  end;

  LOk := False;
  LDeferred := False;
  FStateLock.Enter;
  try
    LAnchorGen := Max(1, FState.MaxSeenGen);
  finally
    FStateLock.Leave;
  end;

  LRunSwap :=
    procedure
    begin
      FManager.DllTrustVerifier := BuildVerifierForDir(LAnchorGen, True);
      LOk := FManager.HotSwapDataPluginsTransactional(
        ATargetDir,
        function: Boolean
        begin
          FStateLock.Enter;
          try
            LPrevGen := FState.PreviousGen;
            if FState.CommittedGen <> ARemoteGen then
              FState.PreviousGen := FState.CommittedGen;
            FState.CommittedGen := ARemoteGen;
            FState.CommittedManifestSha256 := AManifestSha256;
            if FState.PendingGen <= ARemoteGen then
            begin
              FState.PendingGen := 0;
              FState.PendingManifestSha256 := '';
            end;
            Result := SaveStateUnlocked;
            if Result then
            begin
              AdvanceAnchorUnlocked(ARemoteGen, AManifestSha256);
              FReaderLease.Acquire(ARemoteGen);
              GarbageCollectVersionsUnlocked;
            end
            else
              FState.PreviousGen := LPrevGen;
          finally
            FStateLock.Leave;
          end;
        end,
        FConfig.OnRevokeRemovedPluginPermissions,
        LDeferred);
    end;

  if GetCurrentThreadId = MainThreadID then
    LRunSwap()
  else if FShuttingDown = 0 then
    TThread.Synchronize(TThread.CurrentThread, procedure begin if FShuttingDown = 0 then LRunSwap(); end);

  if FShuttingDown <> 0 then
  begin
    AOutcome.Action := psaFailed;
    AOutcome.ErrorCode := 'shutting_down';
    Exit(False);
  end;

  if LDeferred then
  begin
    // P-1: Pure-data plugin busy must NOT write PendingGen, prompt restart, or add crash strikes.
    FStateLock.Enter;
    try
      AOutcome.ActiveGeneration := FState.CommittedGen;
      AOutcome.PendingGeneration := FState.PendingGen;
    finally
      FStateLock.Leave;
    end;
    AOutcome.Action := psaBusy;
    AOutcome.ErrorCode := 'deferred_busy';
    AOutcome.HumanEdition := AHumanEdition;
    AOutcome.Message := Format('Data update %s kept staged (plugin busy); will retry when idle', [AHumanEdition]);
    Exit(False);
  end;

  if not LOk then
  begin
    AOutcome.Action := psaFailed;
    AOutcome.ErrorCode := 'hotswap_failed';
    AOutcome.Message := 'Failed transactional hot-swap of pure-data plugins';
    Exit;
  end;

  if Assigned(FConfig.OnPackCommittedBytes) then
    for I := 0 to High(LPacks) do
      FConfig.OnPackCommittedBytes(LPacks[I].Key, LPacks[I].Value);

  FStateLock.Enter;
  try
    AOutcome.ActiveGeneration := FState.CommittedGen;
    AOutcome.PendingGeneration := FState.PendingGen;
  finally
    FStateLock.Leave;
  end;
  AOutcome.Action := psaHotSwappedData;
  AOutcome.HumanEdition := AHumanEdition;
  AOutcome.Message := Format('Applied pure-data plugin update %s (gen %d) live', [AHumanEdition, ARemoteGen]);
  Result := True;
end;

function TPluginCloudSyncClient.CommitOrStageGeneration(ARemoteGen: Int64;
  const AManifestSha256, AStageDir, AHumanEdition: string;
  out AOutcome: TPluginSyncOutcome): Boolean;
var
  LTargetDir, LOldDir, LReason: string;
  LAnchorGen: Int64;
  LNeedsRestart: Boolean;
begin
  Result := False;
  LTargetDir := GetVersionDir(ARemoteGen);
  FStateLock.Enter;
  try
    LAnchorGen := Max(1, FState.MaxSeenGen);
  finally
    FStateLock.Leave;
  end;
  if not PromoteStageDir(AStageDir, LTargetDir, AManifestSha256, LAnchorGen, LReason) then
  begin
    AOutcome.Action := psaFailed;
    AOutcome.ErrorCode := 'promote_failed';
    AOutcome.Message := LReason;
    Exit;
  end;

  LOldDir := '';
  FStateLock.Enter;
  try
    if (FState.CommittedGen > 0) and TDirectory.Exists(GetVersionDir(FState.CommittedGen)) then
      LOldDir := GetVersionDir(FState.CommittedGen);
  finally
    FStateLock.Leave;
  end;

  LNeedsRestart := (not IsPackOnlyChannel(FConfig.Channel)) and
                   HasNativeDllDiff(LOldDir, LTargetDir, LReason);
  if LNeedsRestart then
  begin
    FStateLock.Enter;
    try
      FState.PendingGen := ARemoteGen;
      FState.PendingManifestSha256 := AManifestSha256;
      SaveStateUnlocked;
      AOutcome.ActiveGeneration := FState.CommittedGen;
      AOutcome.PendingGeneration := ARemoteGen;
    finally
      FStateLock.Leave;
    end;
    AOutcome.Action := psaPendingRestart;
    AOutcome.HumanEdition := AHumanEdition;
    AOutcome.Message := Format('Native DLL update %s (gen %d) staged for next restart',
      [AHumanEdition, ARemoteGen]);
    Exit(True);
  end;

  Result := ApplyPackOrDataCommit(ARemoteGen, AManifestSha256, LTargetDir,
    AHumanEdition, AOutcome);
end;

function TPluginCloudSyncClient.SyncOnce(out AOutcome: TPluginSyncOutcome): Boolean;
var
  LSlotLock: TPluginSlotFileLock;
  LAnchor: THighWaterAnchor;
  LCommittedGen, LMinAcceptedGen, LRemoteGen, LPendingGen: Int64;
  LCommittedSha, LPendingSha: string;
  LHasLocalCommitted: Boolean;
  LBaseUrl, LManifestUrl, LStatus, LDownloadPath, LRemoteManSha, LReason, LStageDir: string;
  LHumanEd, LIssuedIso: string;
  LManifestBytes, LZipBytes: TBytes;
  LVal: TJSONValue;
  LRoot, LRelObj: TJSONObject;
  LUpdateAvail: Boolean;
  LVerifier: TSignedManifestDllTrustVerifier;
  LMeta: TManifestMetadata;
begin
  AOutcome := Default(TPluginSyncOutcome);
  AOutcome.Action := psaFailed;
  Result := False;

  if HasNoCloudSafeModeFlag then
  begin
    AOutcome.Action := psaSafeModeBypass;
    AOutcome.Message := 'Cloud plugin sync disabled by safe mode';
    Exit(True);
  end;

  if FShuttingDown <> 0 then
  begin
    AOutcome.ErrorCode := 'shutting_down';
    AOutcome.Message := 'Client shutting down';
    Exit(False);
  end;

  if TInterlocked.CompareExchange(FSyncInFlight, 1, 0) <> 0 then
  begin
    AOutcome.Action := psaBusy;
    AOutcome.Message := 'Plugin sync already in progress';
    Exit(False);
  end;
  try
    LSlotLock := TPluginSlotFileLock.Create(FSlotLockPath);
    try
      // Snapshot state under short slot lock; NEVER hold slot.lock across HTTP I/O
      if not LSlotLock.TryAcquire then
      begin
        AOutcome.Action := psaBusy;
        AOutcome.Message := 'Another process holds the plugin slot lock';
        Exit(False);
      end;
      try
        FStateLock.Enter;
        try
          LoadStateUnlocked;
          LAnchor := ReconcileAnchorUnlocked;
          if LAnchor.ConflictDetected then
          begin
            AOutcome.ErrorCode := 'anchor_conflict';
            AOutcome.Message := 'Anti-rollback anchor conflict detected';
            Exit(False);
          end;
          LCommittedGen := FState.CommittedGen;
          LCommittedSha := FState.CommittedManifestSha256;
          LPendingGen := FState.PendingGen;
          LPendingSha := FState.PendingManifestSha256;
          LHasLocalCommitted := (LCommittedGen > 0) and TDirectory.Exists(GetVersionDir(LCommittedGen));
          if (LCommittedGen > 0) and (not LHasLocalCommitted) then
          begin
            FState.CommittedGen := 0;
            FState.CommittedManifestSha256 := '';
            LCommittedGen := 0;
            LCommittedSha := '';
            SaveStateUnlocked;
          end;
          AOutcome.ActiveGeneration := LCommittedGen;
          AOutcome.PendingGeneration := LPendingGen;
          if LHasLocalCommitted then
            LMinAcceptedGen := Max(LCommittedGen + 1, LAnchor.MaxSeenGen)
          else
            LMinAcceptedGen := Max(1, LAnchor.MaxSeenGen);
        finally
          FStateLock.Leave;
        end;
      finally
        LSlotLock.Release;
      end;

      LBaseUrl := Trim(FConfig.BaseUrl);
      while LBaseUrl.EndsWith('/') do
        Delete(LBaseUrl, Length(LBaseUrl), 1);
      LManifestUrl := Format('%s/dk/plugins/public/manifest?app_id=%s&channel=%s&current_gen=%d&host_version=%s',
        [LBaseUrl, TNetEncoding.URL.Encode(FConfig.AppId), TNetEncoding.URL.Encode(FConfig.Channel),
         LCommittedGen, TNetEncoding.URL.Encode(FConfig.HostVersion)]);

      try
        LManifestBytes := DoHttpGet(LManifestUrl);
      except
        on E: Exception do
        begin
          AOutcome.ErrorCode := 'manifest_fetch_failed';
          AOutcome.Message := E.Message;
          Exit(False);
        end;
      end;
      if FShuttingDown <> 0 then
      begin
        AOutcome.ErrorCode := 'shutting_down';
        Exit(False);
      end;

      LVal := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(LManifestBytes));
      if not (LVal is TJSONObject) then
      begin
        LVal.Free;
        AOutcome.ErrorCode := 'invalid_manifest_response';
        AOutcome.Message := 'Server manifest response is not a JSON object';
        Exit(False);
      end;
      try
        LRoot := TJSONObject(LVal);
        LStatus := ''; LUpdateAvail := False; LDownloadPath := '';
        LRoot.TryGetValue<string>('status', LStatus);
        LRoot.TryGetValue<Boolean>('update_available', LUpdateAvail);
        LRoot.TryGetValue<string>('download_path', LDownloadPath);

        if SameText(LStatus, 'none') then
        begin
          AOutcome.Action := psaNoRelease;
          AOutcome.Message := 'No active plugin release on server';
          Exit(True);
        end;
        if SameText(LStatus, 'expired') then
        begin
          AOutcome.Action := psaExpiredRelease;
          AOutcome.ErrorCode := 'release_expired';
          AOutcome.Message := 'Active server plugin release has expired';
          Exit(False);
        end;
        if SameText(LStatus, 'incompatible_host_version') then
        begin
          AOutcome.Action := psaIncompatibleHost;
          AOutcome.Message := 'Server plugin release requires a different host version';
          Exit(True);
        end;
        if (not LUpdateAvail) or SameText(LStatus, 'up_to_date') then
        begin
          AOutcome.Action := psaUpToDate;
          AOutcome.Message := 'Plugins are up to date';
          Exit(True);
        end;
        if not LRoot.TryGetValue<TJSONObject>('release', LRelObj) or (LRelObj = nil) then
        begin
          AOutcome.ErrorCode := 'missing_release_object';
          AOutcome.Message := 'Manifest response missing release object';
          Exit(False);
        end;
        LRemoteGen := 0; LRemoteManSha := ''; LHumanEd := ''; LIssuedIso := '';
        LRelObj.TryGetValue<Int64>('generation', LRemoteGen);
        LRelObj.TryGetValue<string>('manifest_sha256', LRemoteManSha);
        LRelObj.TryGetValue<string>('human_edition', LHumanEd);
        LRelObj.TryGetValue<string>('issued_at', LIssuedIso);
        if LHumanEd = '' then
          LHumanEd := FormatPluginHumanEdition(LIssuedIso, LRemoteGen);
        AOutcome.RemoteGeneration := LRemoteGen;
        AOutcome.HumanEdition := LHumanEd;
      finally
        LVal.Free;
      end;

      // Reject same-gen digest mismatch against either anchor or committed state
      if (LCommittedGen > 0) and (LRemoteGen = LCommittedGen) and
         (LCommittedSha <> '') and (not SameText(LRemoteManSha, LCommittedSha)) then
      begin
        AOutcome.Action := psaSkippedRollback;
        AOutcome.ErrorCode := 'same_gen_digest_mismatch';
        AOutcome.Message := Format('Rejected same-gen %d digest mismatch', [LRemoteGen]);
        Exit(False);
      end;
      if (LAnchor.MaxSeenGen > 0) and (LRemoteGen = LAnchor.MaxSeenGen) and
         (LAnchor.MaxSeenSha256 <> '') and (not SameText(LRemoteManSha, LAnchor.MaxSeenSha256)) then
      begin
        AOutcome.Action := psaSkippedRollback;
        AOutcome.ErrorCode := 'same_gen_digest_mismatch';
        AOutcome.Message := Format('Rejected same-gen %d anchor digest mismatch', [LRemoteGen]);
        Exit(False);
      end;
      if LRemoteGen < LMinAcceptedGen then
      begin
        AOutcome.Action := psaSkippedRollback;
        AOutcome.ErrorCode := 'rollback_rejected';
        AOutcome.Message := Format('Rejected rollback gen %d (< min accepted %d)',
          [LRemoteGen, LMinAcceptedGen]);
        Exit(False);
      end;

      // Skip re-downloading an already-staged pending release
      if (LPendingGen > 0) and (LRemoteGen = LPendingGen) and
         SameText(LRemoteManSha, LPendingSha) then
      begin
        AOutcome.Action := psaPendingRestart;
        AOutcome.PendingGeneration := LPendingGen;
        AOutcome.Message := Format('Release %s (gen %d) already staged for restart', [LHumanEd, LRemoteGen]);
        Exit(True);
      end;

      FStateLock.Enter;
      try
        if IsQuarantinedUnlocked(LRemoteGen, LRemoteManSha) then
        begin
          AOutcome.Action := psaSkippedQuarantined;
          AOutcome.Message := Format('Skipped quarantined generation %d', [LRemoteGen]);
          Exit(True);
        end;
      finally
        FStateLock.Leave;
      end;

      try
        LZipBytes := DoHttpGet(ResolveDownloadUrl(LDownloadPath));
      except
        on E: Exception do
        begin
          AOutcome.ErrorCode := 'bundle_download_failed';
          AOutcome.Message := E.Message;
          Exit(False);
        end;
      end;
      if FShuttingDown <> 0 then
      begin
        AOutcome.ErrorCode := 'shutting_down';
        Exit(False);
      end;

      LStageDir := TPath.Combine(FStagingRootDir,
        Format('gen_%d_%s', [LRemoteGen, IntToStr(GetTickCount64)]));
      try
        if not SafeExtractFlatZip(LZipBytes, LStageDir, LReason) then
        begin
          if LSlotLock.TryAcquire then
          try
            FStateLock.Enter;
            try
              AddQuarantineUnlocked(LRemoteGen, LRemoteManSha, 'zip_rejected: ' + LReason);
              SaveStateUnlocked;
            finally
              FStateLock.Leave;
            end;
          finally
            LSlotLock.Release;
          end;
          AOutcome.ErrorCode := 'zip_rejected';
          AOutcome.Message := LReason;
          Exit(False);
        end;

        LVerifier := CreateConfiguredVerifier(LMinAcceptedGen, False);
        try
          if not LVerifier.VerifyDirectoryExactFileSet(LStageDir, LMeta, LReason) then
          begin
            if ShouldQuarantineCategory(LVerifier.LastFailureCategory) and LSlotLock.TryAcquire then
            try
              FStateLock.Enter;
              try
                AddQuarantineUnlocked(LRemoteGen, LRemoteManSha, 'verify_rejected: ' + LReason);
                SaveStateUnlocked;
              finally
                FStateLock.Leave;
              end;
            finally
              LSlotLock.Release;
            end;
            AOutcome.ErrorCode := 'verify_rejected';
            AOutcome.Message := LReason;
            Exit(False);
          end;
        finally
          LVerifier.Free;
        end;

        if LMeta.Generation <> LRemoteGen then
        begin
          AOutcome.ErrorCode := 'generation_mismatch';
          AOutcome.Message := 'Downloaded manifest generation does not match API metadata';
          Exit(False);
        end;
        LRemoteManSha := ComputeSha256HexBytes(TFile.ReadAllBytes(TPath.Combine(LStageDir, CPluginCloudManifestName)));
        FStateLock.Enter;
        try
          if IsQuarantinedUnlocked(LRemoteGen, LRemoteManSha) then begin AOutcome.Action := psaSkippedQuarantined; AOutcome.Message := Format('Skipped quarantined gen %d', [LRemoteGen]); Exit(True); end;
        finally FStateLock.Leave; end;
        if (LAnchor.MaxSeenGen > 0) and (LRemoteGen = LAnchor.MaxSeenGen) and
           (LAnchor.MaxSeenSha256 <> '') and (not SameText(LRemoteManSha, LAnchor.MaxSeenSha256)) then begin
          AOutcome.Action := psaSkippedRollback; AOutcome.ErrorCode := 'same_gen_digest_mismatch'; AOutcome.Message := 'Downloaded manifest SHA-256 differs from anchor'; Exit(False);
        end;
        LHumanEd := FormatPluginHumanEdition(LMeta.IssuedAt, LMeta.Generation);
        AOutcome.HumanEdition := LHumanEd;
        if not LSlotLock.TryAcquire then begin AOutcome.Action := psaBusy; AOutcome.Message := 'Another process acquired slot lock before commit'; Exit(False); end;
        try Result := CommitOrStageGeneration(LRemoteGen, LRemoteManSha, LStageDir, LHumanEd, AOutcome);
        finally LSlotLock.Release; end;
      finally
        if TDirectory.Exists(LStageDir) then
          try TDirectory.Delete(LStageDir, True); except end;
      end;
    finally
      LSlotLock.Free;
    end;
  finally
    TInterlocked.Exchange(FSyncInFlight, 0);
    if Assigned(FConfig.OnSyncCompleted) and (FShuttingDown = 0) then
    begin
      var LCopyOutcome := AOutcome;
      var LCallback := FConfig.OnSyncCompleted;
      if GetCurrentThreadId = MainThreadID then
        LCallback(LCopyOutcome)
      else
        TThread.Queue(FWorkerThread,
          procedure
          begin
            if FShuttingDown = 0 then
              LCallback(LCopyOutcome);
          end);
    end;
  end;
end;

procedure TPluginCloudSyncClient.StartAutoSync;
begin
  if (FWorkerThread <> nil) or (FShuttingDown <> 0) then
    Exit;
  FStopEvent.ResetEvent;
  FWakeNowEvent.ResetEvent;
  FWorkerThread := TPluginSyncWorkerThread.Create(Self, FStopEvent, FWakeNowEvent,
    FConfig.PollIntervalSec);
  FWorkerThread.Start;
end;

procedure TPluginCloudSyncClient.BeginShutdown;
begin
  TInterlocked.Exchange(FShuttingDown, 1);
  FStopEvent.SetEvent;
  FWakeNowEvent.SetEvent;
  if FWorkerThread <> nil then
  begin
    FWorkerThread.Terminate;
    TThread.RemoveQueuedEvents(FWorkerThread);
  end;
end;

procedure TPluginCloudSyncClient.StopAutoSync;
begin
  BeginShutdown;
  if FWorkerThread = nil then
    Exit;
  FWorkerThread.WaitFor;
  FreeAndNil(FWorkerThread);
end;

procedure TPluginCloudSyncClient.CheckNowAsync;
begin
  if FShuttingDown <> 0 then
    Exit;
  if FWorkerThread = nil then
    StartAutoSync;
  FWakeNowEvent.SetEvent;
end;

function TPluginCloudSyncClient.CurrentState: TPluginSyncState;
begin
  FStateLock.Enter;
  try
    Result := FState;
  finally
    FStateLock.Leave;
  end;
end;

function ExecuteCleanPluginHostShutdown(ACloudSync: TPluginCloudSyncClient;
  AManager: TDeepBasePluginManager; AOnDetachPanels: TProc;
  AOnReleaseUiHost: TProc; AOnStopGpuClock: TProc): Boolean;
var
  LStartTick: UInt64;
begin
  LStartTick := GetTickCount64;
  // Step 1-2: Close admission, abort HTTP, purge queued worker callbacks.
  if ACloudSync <> nil then
    ACloudSync.StopAutoSync;
  // Step 3: Detach UI panels before releasing plugin host.
  if Assigned(AOnDetachPanels) then
    AOnDetachPanels();
  // Step 4: Release TPluginUiHost while plugins are still alive.
  if Assigned(AOnReleaseUiHost) then
    AOnReleaseUiHost();
  // Step 5: Unload plugins.
  if AManager <> nil then
    AManager.UnloadAllPlugins;
  // Step 6: Stop GPU / frame clock timers.
  if Assigned(AOnStopGpuClock) then
    AOnStopGpuClock();
  Result := (GetTickCount64 - LStartTick) < 1000;
end;

end.
