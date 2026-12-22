unit Test.DeepBase.FS.IndexClient;

{ ============================================================================
  Test.DeepBase.FS.IndexClient - L1-WP8F Client Routing & Fail-Closed Tests
  ============================================================================ }

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.IOUtils,
  Winapi.Windows,
  DeepBase.FS.IndexContract,
  DeepBase.IPC.NamedPipe,
  DeepBase.FS.IndexClient;

type
  [TestFixture]
  TTestDeepBaseFsIndexClient = class
  public
    [Test] procedure Test_Tier0Fallback_AllowedOnlyForNotInstalledOrStopped;
    [Test] procedure Test_FailClosed_SecurityAndTransitioningNeverFallback;
    [Test] procedure Test_EverythingHook_OnlyForSearchWithoutRootNeverForScanOrChanges;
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

end.
