unit Test.DeepBase.FS.IndexClient;

{ ============================================================================
  Test.DeepBase.FS.IndexClient - L1-WP8F Client Routing & Fail-Closed Tests
  ============================================================================ }

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.SyncObjs,
  System.Generics.Collections,
  Winapi.Windows,
  DeepBase.FS.IndexContract,
  DeepBase.IPC.NamedPipe,
  DeepBase.FS.IndexClient,
  IndexSvc.Visibility,
  IndexSvc.Engine,
  IndexSvc.RpcServer;

type
  [TestFixture]
  TTestDeepBaseFsIndexClient = class
  public
    [Test] procedure Test_Tier0Fallback_AllowedOnlyForNotInstalledOrStopped;
    [Test] procedure Test_FailClosed_SecurityAndTransitioningNeverFallback;
    [Test] procedure Test_EverythingHook_OnlyForSearchWithoutRootNeverForScanOrChanges;
    [Test] procedure Test_RpcRoundTrip_ScanTreeMetadataAndPolicyDigestChanges;
    [Test] procedure Test_RpcServer_PrunesFinishedWorkerThreads;
  end;

implementation

type
  TStubScmVerifier = class(TInterfacedObject, IDbPipeScmVerifier)
  public
    ErrReason: TDbFsErrorReason;
    function QueryService(const ServiceName: string): TDbServiceProbe;
    function QueryProcessImagePath(ProcessId: DWORD; out ImagePath: string;
      out Win32Error: DWORD): Boolean;
    function IsReparsePointPath(const Path: string): Boolean;
  end;

function TStubScmVerifier.QueryService(const ServiceName: string): TDbServiceProbe;
begin
  Result := System.Default(TDbServiceProbe);
  Result.Ok := False;
  Result.ErrorReason := ErrReason;
end;

function TStubScmVerifier.QueryProcessImagePath(ProcessId: DWORD;
  out ImagePath: string; out Win32Error: DWORD): Boolean;
begin
  ImagePath := '';
  Win32Error := ERROR_FILE_NOT_FOUND;
  Result := False;
end;

function TStubScmVerifier.IsReparsePointPath(const Path: string): Boolean;
begin
  Result := False;
end;

procedure TTestDeepBaseFsIndexClient.Test_Tier0Fallback_AllowedOnlyForNotInstalledOrStopped;
var
  LDir: string;
  LVerObj: TStubScmVerifier;
  LVer: IDbPipeScmVerifier;
  LOpts: TDbFsIndexClientOptions;
  LClient: IDbFsIndexClient;
  LTRes: TDbFsScanTreeResult;
  LSRes: TDbFsSearchResult;
  LBatchItems: Integer;
begin
  LDir := TPath.Combine(TPath.GetTempPath,
    'wp8f_t0_' + TGUID.NewGuid.ToString.Replace('{', '').Replace('}', ''));
  ForceDirectories(LDir);
  try
    TFile.WriteAllText(TPath.Combine(LDir, 'alpha.txt'), 'hello');
    LVerObj := TStubScmVerifier.Create;
    LVerObj.ErrReason := erServiceNotInstalled;
    LVer := LVerObj;
    LOpts := TDbFsIndexClientOptions.DefaultService(True);
    LClient := TDbFsIndexClient.Create(LOpts, LVer, nil);

    LBatchItems := 0;
    LTRes := LClient.ScanTree(TDbFsScanTreeRequest.Default(LDir),
      function(const Items: TArray<TDbFsTreeItem>): Boolean
      begin
        Inc(LBatchItems, Length(Items));
        Result := True;
      end);
    Assert.IsTrue(LTRes.Ok);
    Assert.AreEqual(fbFastScannerTier0, LTRes.Backend);
    Assert.AreEqual(1, LBatchItems);
    Assert.IsTrue(LTRes.SafeForReconcile);

    // Stopped service also allows Tier-0 fallback for search with explicit RootPath.
    LVerObj.ErrReason := erServiceStopped;
    LSRes := LClient.Search(TDbFsSearchRequest.Default('alpha'));
    Assert.IsFalse(LSRes.Ok, 'Tier-0 search without RootPath must fail cleanly');
  finally
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDeepBaseFsIndexClient.Test_FailClosed_SecurityAndTransitioningNeverFallback;
const
  CFailClosed: array[0..3] of TDbFsErrorReason = (
    erAccessDenied, erUntrustedServer, erServiceTransitioning, erVersionMismatch
  );
var
  R: TDbFsErrorReason;
  LVerObj: TStubScmVerifier;
  LVer: IDbPipeScmVerifier;
  LClient: IDbFsIndexClient;
  LTRes: TDbFsScanTreeResult;
  LDir: string;
begin
  LDir := TPath.Combine(TPath.GetTempPath,
    'wp8f_fc_' + TGUID.NewGuid.ToString.Replace('{', '').Replace('}', ''));
  ForceDirectories(LDir);
  try
    for R in CFailClosed do
    begin
      LVerObj := TStubScmVerifier.Create;
      LVerObj.ErrReason := R;
      LVer := LVerObj;
      LClient := TDbFsIndexClient.Create(TDbFsIndexClientOptions.DefaultService(True), LVer, nil);
      LTRes := LClient.ScanTree(TDbFsScanTreeRequest.Default(LDir), nil);
      Assert.IsFalse(LTRes.Ok, 'Security/transitioning error must fail closed');
      Assert.AreEqual(R, LTRes.ErrorReason);
      Assert.AreNotEqual(fbFastScannerTier0, LTRes.Backend);
    end;
  finally
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDeepBaseFsIndexClient.Test_EverythingHook_OnlyForSearchWithoutRootNeverForScanOrChanges;
var
  HookCalls: Integer;
  LVerObj: TStubScmVerifier;
  LVer: IDbPipeScmVerifier;
  LOpts: TDbFsIndexClientOptions;
  LClient: IDbFsIndexClient;
  LSRes: TDbFsSearchResult;
  LCRes: TDbFsChangesResult;
  LStRes: TDbFsStatsResult;
begin
  HookCalls := 0;
  LVerObj := TStubScmVerifier.Create;
  LVerObj.ErrReason := erServiceNotInstalled;
  LVer := LVerObj;
  LOpts := TDbFsIndexClientOptions.DefaultService(True);
  LOpts.AllowEverythingForSearch := True;
  LClient := TDbFsIndexClient.Create(LOpts, LVer,
    function(const Req: TDbFsSearchRequest): TDbFsSearchResult
    begin
      Inc(HookCalls);
      Result := System.Default(TDbFsSearchResult);
      Result.Ok := True;
      Result.Backend := fbEverythingIpc;
    end);

  LSRes := LClient.Search(TDbFsSearchRequest.Default('doc'));
  Assert.IsTrue(LSRes.Ok);
  Assert.AreEqual(fbEverythingIpc, LSRes.Backend);
  Assert.AreEqual(1, HookCalls);

  LCRes := LClient.Changes(TDbFsChangesRequest.Default('C:\', System.Default(TDbFsCursor)));
  Assert.IsFalse(LCRes.Ok);
  Assert.AreEqual(1, HookCalls, 'Everything hook must NEVER be called for changes');

  LStRes := LClient.Stats(TDbFsStatsRequest.Default('C:\'));
  Assert.IsFalse(LStRes.Ok);
  Assert.AreEqual(1, HookCalls, 'Everything hook must NEVER be called for stats');
end;

type
  TRpcAllowAllChecker = class(TInterfacedObject, IDbVisibilityChecker)
  public
    function CheckPathChain(const Caller: TDbCallerVisContext;
      const VolumeRoot: string; VolumeSerial: UInt64;
      const ChainFileIds: TArray<TDbFileId128>;
      const ChainNames: TArray<string>;
      RequireListOnLast: Boolean): TDbVisibilityCheckResult;
  end;

  TRpcServerThread = class(TThread)
  private
    FServer: TDbIndexRpcServer;
    FReady: TEvent;
  protected
    procedure Execute; override;
  public
    constructor Create(AServer: TDbIndexRpcServer);
    destructor Destroy; override;
    function WaitReady(TimeoutMs: Cardinal = 3000): Boolean;
  end;

function TRpcAllowAllChecker.CheckPathChain(const Caller: TDbCallerVisContext;
  const VolumeRoot: string; VolumeSerial: UInt64;
  const ChainFileIds: TArray<TDbFileId128>; const ChainNames: TArray<string>;
  RequireListOnLast: Boolean): TDbVisibilityCheckResult;
begin
  Result := vrAllowed;
end;

constructor TRpcServerThread.Create(AServer: TDbIndexRpcServer);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FServer := AServer;
  FReady := TEvent.Create(nil, True, False, '');
end;

destructor TRpcServerThread.Destroy;
begin
  FReady.Free;
  inherited Destroy;
end;

function TRpcServerThread.WaitReady(TimeoutMs: Cardinal): Boolean;
begin
  Result := FReady.WaitFor(TimeoutMs) = wrSignaled;
end;

procedure TRpcServerThread.Execute;
begin
  FServer.RunAcceptLoop(
    procedure
    begin
      FReady.SetEvent;
    end);
end;

procedure TTestDeepBaseFsIndexClient.Test_RpcRoundTrip_ScanTreeMetadataAndPolicyDigestChanges;
const
  CRecallOnDataAccess = $00400000;
var
  LPipe: string;
  LStop: THandle;
  LEng: TDbVolumeIndexEngine;
  LSrv: TDbIndexRpcServer;
  LThr: TRpcServerThread;
  LClient: IDbFsIndexClient;
  LRootId, LSyncId, LSubId, LOtherId, LFileId, LReparseId, LCloudId, LNoiseId: TDbFileId128;
  LScanReq: TDbFsScanTreeRequest;
  LScanRes: TDbFsScanTreeResult;
  LChReq: TDbFsChangesRequest;
  LChRes: TDbFsChangesResult;
  LItems: TList<TDbFsTreeItem>;
  LItem: TDbFsTreeItem;
  LSawFile, LSawReparse, LSawCloud: Boolean;
  LOldSeq: UInt64;
begin
  LPipe := '\\.\pipe\DeepBaseTest.Wp81.' +
    TGUID.NewGuid.ToString.Replace('{', '').Replace('}', '').Replace('-', '');
  LStop := CreateEventW(nil, True, False, nil);
  LEng := TDbVolumeIndexEngine.Create('\\?\Volume{wp81-rpc}\', 'Z:\', 7777, 64);
  LSrv := TDbIndexRpcServer.Create(LPipe, smSameUser, LStop, TRpcAllowAllChecker.Create);
  LSrv.AddVolume(LEng);
  LThr := TRpcServerThread.Create(LSrv);
  LItems := TList<TDbFsTreeItem>.Create;
  try
    LRootId := TDbFileId128.Create(5);
    LSyncId := TDbFileId128.Create(10);
    LSubId := TDbFileId128.Create(11);
    LOtherId := TDbFileId128.Create(20);
    LFileId := TDbFileId128.Create(101);
    LReparseId := TDbFileId128.Create(102);
    LCloudId := TDbFileId128.Create(103);
    LNoiseId := TDbFileId128.Create(201);
    LEng.SetRootFileId(LRootId);
    LEng.UpsertObject(LSyncId, LRootId, 'SyncRoot', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 10,
      msHydrated, esAuthoritative);
    LEng.UpsertObject(LSubId, LSyncId, 'Sub', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 10,
      msHydrated, esAuthoritative);
    LEng.UpsertObject(LOtherId, LRootId, 'Other', FILE_ATTRIBUTE_DIRECTORY, 0, 0, 10,
      msHydrated, esAuthoritative);
    LEng.UpsertObject(LFileId, LSubId, 'data.bin', FILE_ATTRIBUTE_ARCHIVE,
      12345, 16384, 133500000000000000, msHydrated, esAuthoritative);
    LEng.UpsertObject(LReparseId, LSubId, 'linkdir',
      FILE_ATTRIBUTE_DIRECTORY or FILE_ATTRIBUTE_REPARSE_POINT, 0, 0, 20,
      msHydrated, esAuthoritative);
    LEng.UpsertObject(LCloudId, LSubId, 'cloud.dat',
      FILE_ATTRIBUTE_ARCHIVE or CRecallOnDataAccess, 4096, 0, 30,
      msHydrated, esAuthoritative);
    LEng.SetVolumeState(vsReady);

    LThr.Start;
    Assert.IsTrue(LThr.WaitReady, 'RPC server did not become ready');
    LClient := TDbFsIndexClient.Create(TDbFsIndexClientOptions.DefaultSameUser(LPipe, False));

    LScanReq := TDbFsScanTreeRequest.Default('Z:\SyncRoot');
    LScanReq.PolicyDigest := 'sync-rule-v1';
    LScanRes := LClient.ScanTree(LScanReq,
      function(const Batch: TArray<TDbFsTreeItem>): Boolean
      var
        B: TDbFsTreeItem;
      begin
        for B in Batch do
          LItems.Add(B);
        Result := True;
      end);
    Assert.IsTrue(LScanRes.Ok, LScanRes.ErrorMessage);
    Assert.IsTrue(LScanRes.SafeForReconcile);
    Assert.AreEqual('sync-rule-v1', LScanRes.Cursor.PolicyDigest);

    LSawFile := False;
    LSawReparse := False;
    LSawCloud := False;
    for LItem in LItems do
    begin
      if SameText(LItem.Name, 'data.bin') then
      begin
        LSawFile := True;
        Assert.IsTrue(LItem.MetaAvailable);
        Assert.AreEqual(UInt64(12345), LItem.EndOfFile);
        Assert.AreEqual(UInt64(16384), LItem.AllocationSize);
        Assert.AreEqual(UInt64(133500000000000000), LItem.LastWriteTimeUtc);
        Assert.AreEqual(Cardinal(FILE_ATTRIBUTE_ARCHIVE), LItem.Attributes);
        Assert.IsTrue(LItem.ParentFileId.Equals(LSubId));
      end
      else if SameText(LItem.Name, 'linkdir') then
      begin
        LSawReparse := True;
        Assert.IsTrue(LItem.IsReparsePoint);
        Assert.IsTrue(LItem.ParentFileId.Equals(LSubId));
      end
      else if SameText(LItem.Name, 'cloud.dat') then
      begin
        LSawCloud := True;
        Assert.IsTrue(LItem.IsCloudPlaceholder);
        Assert.IsTrue(LItem.MetaAvailable);
        Assert.AreEqual(UInt64(4096), LItem.EndOfFile);
      end;
    end;
    Assert.IsTrue(LSawFile and LSawReparse and LSawCloud, 'missing expected ScanTree items');

    LOldSeq := LScanRes.Cursor.Seq;
    LEng.UpsertObject(LNoiseId, LOtherId, 'noise.txt', FILE_ATTRIBUTE_ARCHIVE,
      5, 4096, 40, msHydrated, esAuthoritative, True, 40);

    LChReq := TDbFsChangesRequest.Default('Z:\SyncRoot', LScanRes.Cursor);
    Assert.AreEqual('sync-rule-v1', LChReq.PolicyDigest);
    LChRes := LClient.Changes(LChReq);
    Assert.IsTrue(LChRes.Ok);
    Assert.IsFalse(LChRes.ResyncRequired);
    Assert.IsTrue(LChRes.SafeForReconcile);
    Assert.AreEqual(0, Integer(Length(LChRes.Events)));
    Assert.AreEqual(0, Integer(Length(LChRes.ReconcileScopes)));
    Assert.IsTrue(LChRes.Cursor.Seq > LOldSeq);

    LChReq.PolicyDigest := 'sync-rule-v2';
    LChRes := LClient.Changes(LChReq);
    Assert.IsTrue(LChRes.Ok);
    Assert.IsTrue(LChRes.ResyncRequired);
    Assert.AreEqual(erResyncRequired, LChRes.ErrorReason);
  finally
    LClient := nil;
    SetEvent(LStop);
    LThr.WaitFor;
    LThr.Free;
    LSrv.Free;
    LEng.Free;
    LItems.Free;
    CloseHandle(LStop);
  end;
end;

procedure TTestDeepBaseFsIndexClient.Test_RpcServer_PrunesFinishedWorkerThreads;
var
  LPipe: string;
  LStop: THandle;
  LEng: TDbVolumeIndexEngine;
  LSrv: TDbIndexRpcServer;
  LThr: TRpcServerThread;
  LClient: IDbFsIndexClient;
  I: Integer;
  LHello: TDbFsHelloResponse;
begin
  LPipe := '\\.\pipe\DeepBaseTest.Prune.' +
    TGUID.NewGuid.ToString.Replace('{', '').Replace('}', '').Replace('-', '');
  LStop := CreateEventW(nil, True, False, nil);
  LEng := TDbVolumeIndexEngine.Create('\\?\Volume{prune}\', 'Z:\', 8888, 64);
  LSrv := TDbIndexRpcServer.Create(LPipe, smSameUser, LStop, TRpcAllowAllChecker.Create);
  LSrv.AddVolume(LEng);
  LThr := TRpcServerThread.Create(LSrv);
  try
    LEng.SetRootFileId(TDbFileId128.Create(5));
    LEng.SetVolumeState(vsReady);
    LThr.Start;
    Assert.IsTrue(LThr.WaitReady, 'RPC server did not become ready');

    for I := 1 to 10 do
    begin
      LClient := TDbFsIndexClient.Create(TDbFsIndexClientOptions.DefaultSameUser(LPipe, False));
      LHello := LClient.Hello(TDbFsHelloRequest.Default('PruneTest'));
      Assert.IsTrue(LHello.Ok, LHello.ErrorMessage);
      LClient := nil;
      Sleep(15);
    end;
    Assert.IsTrue(LSrv.WorkerCount <= 2,
      Format('Finished RPC workers must be pruned (got WorkerCount=%d after 10 sequential clients)',
        [LSrv.WorkerCount]));
  finally
    LClient := nil;
    SetEvent(LStop);
    LThr.WaitFor;
    LThr.Free;
    LSrv.Free;
    LEng.Free;
    CloseHandle(LStop);
  end;
end;

end.
