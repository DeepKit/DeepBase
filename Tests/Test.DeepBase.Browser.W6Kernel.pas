unit Test.DeepBase.Browser.W6Kernel;

{ ============================================================================
  Test.DeepBase.Browser.W6Kernel - Contract Tests for DeepBase W6 Browser Kernel

  Covers:
    1. ProfileLock: absent/held/EBWebView suffix/re-entry/dir-as-lock fail-closed
    2. WebView2Loader: COM options CoTaskMem round-trip, pool keys, process-failed
       mapping, and fail-closed held-profile CreateEnvironmentWithOptions
    3. CdpTransport: session & strategy adapters, Page.getFrameTree, malformed
       JSON safety, event forwarder
    4. Recovery: OutcomeUnknown fence, sliding-window CrashCircuit, ProfileLock
       guard on brsRecreate
    5. ControlledAction: zero-side-effect preview, esAI rejection, esHuman
       commit + ledger conservation, OutcomeUnknown zero blind retry, human
       reconciliation, process-crash handling, handoff ResumeAnchor, journal
       write-failure fail-closed
    6. R07 static boundary scan across all DeepBaseBrowser.dpk units
  ============================================================================ }

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  DUnitX.TestFramework,
  Winapi.Windows,
  Winapi.ActiveX,
  Winapi.WebView2,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  System.RegularExpressions,
  System.Generics.Collections,
  DeepBase.EHAI.Types,
  DeepBase.ICS.Contracts,
  DeepBase.Desktop.Actor.Types,
  DeepBase.Desktop.Actor.WebSnapshot,
  DeepBase.Browser.Types,
  DeepBase.Browser.CDP,
  DeepBase.Browser.Recovery,
  DeepBase.Browser.ProfileLock,
  DeepBase.Browser.WebView2Loader,
  DeepBase.Browser.CdpTransport,
  DeepBase.Browser.ControlledAction;

type
  [TestFixture]
  TTestBrowserW6Kernel = class
  public
    [Test]
    procedure Test_ProfileLock_AbsentFiles_IsReleased;
    [Test]
    procedure Test_ProfileLock_ExclusiveLockHeld_IsHeldAndWaitTimesOut;
    [Test]
    procedure Test_ProfileLock_EbWebViewNormalizedSuffix;
    [Test]
    procedure Test_ProfileLock_ReentrantSameDir_Rejected_DistinctDirsAllowed;
    [Test]
    procedure Test_ProfileLock_DirectoryInPlaceOfLockFile_IsUnknownFailClosed;
    [Test]
    procedure Test_WebView2Options_ComRoundTrip_CoTaskMemStrings;
    [Test]
    procedure Test_WebView2Loader_PoolKey_SharedIsolatedAndProfile;
    [Test]
    procedure Test_WebView2Loader_ProcessFailedKind_MappingAndFatalFlag;
    [Test]
    procedure Test_WebView2Loader_HeldProfile_CreateEnvFailsClosed;
    [Test]
    procedure Test_WebView2Loader_CreateControllerWithProfile_FailsClosedOnMissingEnv10;
    [Test]
    procedure Test_RealWebView2LoaderDll_DefaultOptions_CreateEnvironment_Succeeds;
    [Test]
    procedure Test_CdpTransport_Session_SendCommandSyncAndFrameTree;
    [Test]
    procedure Test_CdpTransport_Session_EventDispatch_AndMalformedJsonNoLeak;
    [Test]
    procedure Test_CdpTransport_StrategyAdapter_SendAndUnsubscribe;
    [Test]
    procedure Test_CdpTransport_Forwarder_RoutesToStrategyAndRawCallback;
    [Test]
    procedure Test_Recovery_OutcomeUnknownFence_BlocksAutoAndManualRecovery;
    [Test]
    procedure Test_Recovery_CrashCircuit_TripsAtThreshold;
    [Test]
    procedure Test_Recovery_Recreate_AbortsWhileProfileLockHeld;
    [Test]
    procedure Test_ControlledAction_Preview_ZeroSideEffect_AndEsAiRejected;
    [Test]
    procedure Test_ControlledAction_EsHumanCommit_SucceedsAndConservesLedger;
    [Test]
    procedure Test_ControlledAction_OutcomeUnknown_BlocksBlindRetry_UntilHumanReconciled;
    [Test]
    procedure Test_ControlledAction_ProcessCrash_MarksInFlightUnknown_AndFencesRecovery;
    [Test]
    procedure Test_ControlledAction_HandoffAndJournalWriteFailure_FailClosed;
    [Test]
    procedure Test_W6Boundary_R07_NoBusinessPluginsOrLlmInBrowserPackage;
  end;

implementation

type
  TFakeW6Session = class(TInterfacedObject, IBrowserSession, IBrowserDevToolsSubscription)
  public
    SessionId: TBrowserSessionId;
    LastMethod: string;
    LastParams: string;
    LastSubscribedEvent: string;
    NextCdpJson: string;
    NextCdpOk: Boolean;
    NextEvalJson: string;
    DevToolsHandler: TProc<string, string>;
    constructor Create(const ASessionId: TBrowserSessionId);
    function IsReady: Boolean;
    function GetCurrentUrl: string;
    function GetLastError: string;
    function Navigate(const AUrl: string; ATimeoutMs: Integer; out AError: string): Boolean;
    function ExecuteScript(const AScript: string; out AError: string): Boolean;
    function EvaluateScript(const AScript: string; ATimeoutMs: Integer;
      out AJsonResult, AError: string): Boolean;
    function CallDevToolsProtocol(const AMethod, AParams: string; ATimeoutMs: Integer;
      out AJsonResult, AError: string): Boolean;
    function CaptureScreenshot(out AImage: TBytes; out AError: string): Boolean;
    function GetSessionId: TBrowserSessionId;
    function GetState: TBrowserSessionState;
    function AsAutomationSession: IBrowserAutomationSession;
    procedure SetDevToolsEventHandler(AHandler: TProc<string, string>);
    function SubscribeToDevToolsEvent(const AEventName: string): Boolean;
    procedure EmitEvent(const AMethod, AParams: string);
  end;

  TFakeW6SnapshotExecutor = class(TInterfacedObject, IWebDomSnapshotExecutor)
  public
    SnapshotJson: string;
    ReceiptJson: string;
    DispatchCount: Integer;
    RaiseOnDispatch: Boolean;
    constructor Create(const ASnapshotJson, AReceiptJson: string);
    function QueryCapabilities: TWebDomCapabilities;
    function CaptureCompactSnapshot(const AIncludeOffscreenHint: Boolean;
      out ASnapshotJson, AErr: string): Boolean;
    function ExecuteRefAction(const ARequestJson: string;
      out AReceiptJson, AErr: string): Boolean;
  end;

  TFakeW6SessionFactory = class(TInterfacedObject, IBrowserSessionFactory)
  public
    CreateCalls: Integer;
    function CreateSession(const AHintId: TBrowserSessionId = ''): IBrowserSession;
    procedure DisposeSession(const ASession: IBrowserSession);
  end;

  TFakeBasicWebView2Env = class(TInterfacedObject, ICoreWebView2Environment)
  public
    DefaultCreateCalls: Integer;
    function CreateCoreWebView2Controller(ParentWindow: HWND;
      const handler: ICoreWebView2CreateCoreWebView2ControllerCompletedHandler): HResult; stdcall;
    function CreateWebResourceResponse(const Content: IStream; StatusCode: SYSINT;
      ReasonPhrase: PWideChar; Headers: PWideChar;
      out Response: ICoreWebView2WebResourceResponse): HResult; stdcall;
    function Get_BrowserVersionString(out versionInfo: PWideChar): HResult; stdcall;
    function add_NewBrowserVersionAvailable(
      const eventHandler: ICoreWebView2NewBrowserVersionAvailableEventHandler;
      out token: EventRegistrationToken): HResult; stdcall;
    function remove_NewBrowserVersionAvailable(
      token: EventRegistrationToken): HResult; stdcall;
  end;

{ Helpers }

function MakeTempDir(const APrefix: string): string;
begin
  Result := TPath.Combine(TPath.GetTempPath,
    APrefix + '_' + TGUID.NewGuid.ToString.Replace('{', '').Replace('}', ''));
  ForceDirectories(Result);
end;

procedure CleanupTempDir(const ADir: string);
begin
  if (ADir <> '') and TDirectory.Exists(ADir) then
    TDirectory.Delete(ADir, True);
end;

function MakeEpoch(ASessionGen, ADomEpoch, AGeoRev: Int64): TWebDomEpoch;
begin
  Result := Default(TWebDomEpoch);
  Result.SessionGen := ASessionGen;
  Result.DomEpoch := ADomEpoch;
  Result.GeometryRevision := AGeoRev;
  Result.OriginAndPath := 'https://example.test/form';
  Result.WindowTargetId := 'win-1';
  Result.ContextDigest := 'ctx-digest-w6';
  Result.CapturedAtUtc := TEhaiUtc.FromUnixMs(1766000000000);
end;

function MakeSnapshotJson(AHandoff: TWebDomHandoffState = wdhsNone): string;
var
  LSnap: TWebDomCompactSnapshot;
  LEpoch: TWebDomEpoch;
begin
  LEpoch := MakeEpoch(1, 10, 2);
  LSnap := Default(TWebDomCompactSnapshot);
  LSnap.SchemaVersion := WEBDOM_SCHEMA_VERSION;
  LSnap.OriginAndPath := LEpoch.OriginAndPath;
  LSnap.Url := LEpoch.OriginAndPath;
  LSnap.Title := 'W6 Fixture';
  LSnap.WindowTargetId := LEpoch.WindowTargetId;
  LSnap.Epoch := LEpoch;
  LSnap.HandoffState := AHandoff;
  LSnap.Capabilities := [wdcEvaluateScript, wdcCdpRuntimeDom, wdcCdpTrustedInput, wdcCdpIsolatedWorld];
  SetLength(LSnap.Refs, 1);
  LSnap.Refs[0] := Default(TWebDomRefEntry);
  LSnap.Refs[0].RefId := '@1';
  LSnap.Refs[0].RoleTag := 'button';
  LSnap.Refs[0].LabelText := 'Preview Button';
  LSnap.Refs[0].InferredRisk := grlRead;
  LSnap.Refs[0].AnchorFingerprint := 'fp-w6-r1';
  LSnap.Refs[0].InViewport := True;
  LSnap.Refs[0].ContextGroupId := 'ctx-1';
  Result := LSnap.ToJson;
end;

function MakeReceiptJson(AVerdict: TGuiGateVerdict;
  AOutcome: TWebDomDispatchOutcome; const AReadback: string = ''): string;
var
  LRec: TWebDomRefActionReceipt;
  LEpoch: TWebDomEpoch;
begin
  LEpoch := MakeEpoch(1, 10, 2);
  LRec := Default(TWebDomRefActionReceipt);
  LRec.Verdict := AVerdict;
  LRec.DispatchOutcome := AOutcome;
  LRec.BeforeEpoch := LEpoch;
  LRec.AfterEpoch := LEpoch;
  LRec.ReadbackValue := AReadback;
  if AOutcome = wddoDispatchedOutcomeUncertain then
    LRec.Message := 'simulated_mid_dispatch_uncertainty';
  Result := LRec.ToJson;
end;

function MakeActionForPlan(const APlan: TBrowserControlledActionPlan;
  ASource: TEhaiSource): TEhaiInteractionAction;
begin
  Result := TEhaiInteractionAction.CreateCandidate(
    1, 'Confirm', eipJudge, APlan.PreviewFrame.ContextBinding, 0, ASource)
    .WithTimestampUtc(TEhaiUtc.CaptureSystemUtcNow);
end;

function FastRecoveryConfig: TBrowserRecoveryConfig;
begin
  Result := TBrowserRecoveryConfig.Default;
  Result.RetryDelayMs := 1;
  Result.ProfileLockWaitMs := 80;
  Result.CrashCircuitWindowSec := 60;
  Result.CrashCircuitThreshold := 3;
  Result.AutoRecoveryEnabled := True;
end;

function FindRepoRoot: string;
var
  LDir: string;
begin
  LDir := ExtractFilePath(ParamStr(0));
  while LDir <> '' do
  begin
    if TFile.Exists(TPath.Combine(LDir, 'DeepBaseBrowser.dpk')) and
       TFile.Exists(TPath.Combine(LDir, 'tasks.md')) then
      Exit(LDir);
    if TPath.GetDirectoryName(ExcludeTrailingPathDelimiter(LDir)) = '' then
      Break;
    LDir := IncludeTrailingPathDelimiter(
      TPath.GetDirectoryName(ExcludeTrailingPathDelimiter(LDir)));
  end;
  Assert.Fail('Could not locate DeepBase repo root from ' + ParamStr(0));
  Result := '';
end;

function StripCommentsAndStrings(const AText: string): string;
var
  LNoComments: string;
begin
  LNoComments := TRegEx.Replace(AText, '\(\*.*?\*\)', '', [roSingleLine]);
  LNoComments := TRegEx.Replace(LNoComments, '\{.*?\}', '', [roSingleLine]);
  LNoComments := TRegEx.Replace(LNoComments, '//.*', '');
  Result := TRegEx.Replace(LNoComments, '''(?:''''|[^''])*''', '''''', [roSingleLine]);
end;

{ TFakeW6Session }

constructor TFakeW6Session.Create(const ASessionId: TBrowserSessionId);
begin
  inherited Create;
  SessionId := ASessionId;
  NextCdpOk := True;
  NextCdpJson := '{"frameTree":{"frame":{"id":"root"}}}';
  NextEvalJson := '"ok"';
end;

function TFakeW6Session.IsReady: Boolean;
begin
  Result := True;
end;

function TFakeW6Session.GetCurrentUrl: string;
begin
  Result := 'https://example.test/form';
end;

function TFakeW6Session.GetLastError: string;
begin
  Result := '';
end;

function TFakeW6Session.Navigate(const AUrl: string; ATimeoutMs: Integer;
  out AError: string): Boolean;
begin
  AError := '';
  Result := True;
end;

function TFakeW6Session.ExecuteScript(const AScript: string;
  out AError: string): Boolean;
begin
  AError := '';
  Result := True;
end;

function TFakeW6Session.EvaluateScript(const AScript: string;
  ATimeoutMs: Integer; out AJsonResult, AError: string): Boolean;
begin
  AError := '';
  AJsonResult := NextEvalJson;
  Result := True;
end;

function TFakeW6Session.CallDevToolsProtocol(const AMethod, AParams: string;
  ATimeoutMs: Integer; out AJsonResult, AError: string): Boolean;
begin
  LastMethod := AMethod;
  LastParams := AParams;
  if NextCdpOk then
  begin
    AJsonResult := NextCdpJson;
    AError := '';
    Result := True;
  end
  else
  begin
    AJsonResult := '';
    AError := 'fake_cdp_error';
    Result := False;
  end;
end;

function TFakeW6Session.CaptureScreenshot(out AImage: TBytes;
  out AError: string): Boolean;
begin
  AImage := nil;
  AError := '';
  Result := True;
end;

function TFakeW6Session.GetSessionId: TBrowserSessionId;
begin
  Result := SessionId;
end;

function TFakeW6Session.GetState: TBrowserSessionState;
begin
  Result := bssReady;
end;

function TFakeW6Session.AsAutomationSession: IBrowserAutomationSession;
begin
  Result := Self as IBrowserAutomationSession;
end;

procedure TFakeW6Session.SetDevToolsEventHandler(AHandler: TProc<string, string>);
begin
  DevToolsHandler := AHandler;
end;

function TFakeW6Session.SubscribeToDevToolsEvent(const AEventName: string): Boolean;
begin
  LastSubscribedEvent := AEventName;
  Result := True;
end;

procedure TFakeW6Session.EmitEvent(const AMethod, AParams: string);
begin
  if Assigned(DevToolsHandler) then
    DevToolsHandler(AMethod, AParams);
end;

{ TFakeW6SnapshotExecutor }

constructor TFakeW6SnapshotExecutor.Create(const ASnapshotJson,
  AReceiptJson: string);
begin
  inherited Create;
  SnapshotJson := ASnapshotJson;
  ReceiptJson := AReceiptJson;
end;

function TFakeW6SnapshotExecutor.QueryCapabilities: TWebDomCapabilities;
begin
  Result := [wdcEvaluateScript, wdcCdpRuntimeDom, wdcCdpTrustedInput, wdcCdpIsolatedWorld];
end;

function TFakeW6SnapshotExecutor.CaptureCompactSnapshot(
  const AIncludeOffscreenHint: Boolean; out ASnapshotJson, AErr: string): Boolean;
begin
  AErr := '';
  ASnapshotJson := SnapshotJson;
  Result := True;
end;

function TFakeW6SnapshotExecutor.ExecuteRefAction(const ARequestJson: string;
  out AReceiptJson, AErr: string): Boolean;
begin
  Inc(DispatchCount);
  AErr := '';
  if RaiseOnDispatch then
    raise Exception.Create('simulated_dispatch_exception');
  AReceiptJson := ReceiptJson;
  Result := True;
end;

{ TFakeW6SessionFactory }

function TFakeW6SessionFactory.CreateSession(
  const AHintId: TBrowserSessionId): IBrowserSession;
begin
  Inc(CreateCalls);
  Result := TFakeW6Session.Create(AHintId + '-new');
end;

procedure TFakeW6SessionFactory.DisposeSession(const ASession: IBrowserSession);
begin
end;

{ TFakeBasicWebView2Env }

function TFakeBasicWebView2Env.CreateCoreWebView2Controller(ParentWindow: HWND;
  const handler: ICoreWebView2CreateCoreWebView2ControllerCompletedHandler): HResult;
begin
  Inc(DefaultCreateCalls);
  Result := S_OK;
end;

function TFakeBasicWebView2Env.CreateWebResourceResponse(const Content: IStream;
  StatusCode: SYSINT; ReasonPhrase: PWideChar; Headers: PWideChar;
  out Response: ICoreWebView2WebResourceResponse): HResult;
begin
  Response := nil;
  Result := E_NOTIMPL;
end;

function TFakeBasicWebView2Env.Get_BrowserVersionString(
  out versionInfo: PWideChar): HResult;
begin
  versionInfo := nil;
  Result := E_NOTIMPL;
end;

function TFakeBasicWebView2Env.add_NewBrowserVersionAvailable(
  const eventHandler: ICoreWebView2NewBrowserVersionAvailableEventHandler;
  out token: EventRegistrationToken): HResult;
begin
  Result := E_NOTIMPL;
end;

function TFakeBasicWebView2Env.remove_NewBrowserVersionAvailable(
  token: EventRegistrationToken): HResult;
begin
  Result := E_NOTIMPL;
end;

{ TTestBrowserW6Kernel }

procedure TTestBrowserW6Kernel.Test_ProfileLock_AbsentFiles_IsReleased;
var
  LDir: string;
begin
  LDir := MakeTempDir('w6_absent');
  try
    Assert.IsTrue(ProbeWebViewProfileLock(LDir) = wplReleased);
    Assert.IsTrue(IsWebViewProfileReleased(LDir));
    Assert.IsTrue(WaitWebViewProfileReleased(LDir, 50));
  finally
    CleanupTempDir(LDir);
  end;
end;

procedure TTestBrowserW6Kernel.Test_ProfileLock_ExclusiveLockHeld_IsHeldAndWaitTimesOut;
var
  LDir: string;
  LLockPath: string;
  LHandle: THandle;
begin
  LDir := MakeTempDir('w6_held');
  LLockPath := TPath.Combine(LDir, 'EBWebView\Default\LOCK');
  ForceDirectories(ExtractFilePath(LLockPath));
  try
    LHandle := CreateFileW(PWideChar(LLockPath), GENERIC_READ or GENERIC_WRITE,
      0, nil, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, 0);
    Assert.IsTrue(LHandle <> INVALID_HANDLE_VALUE);
    try
      Assert.IsTrue(ProbeWebViewProfileLock(LDir) = wplHeld);
      Assert.IsFalse(IsWebViewProfileReleased(LDir));
      Assert.IsFalse(WaitWebViewProfileReleased(LDir, 100, 20));
    finally
      CloseHandle(LHandle);
    end;
    Assert.IsTrue(ProbeWebViewProfileLock(LDir) = wplReleased);
    Assert.IsTrue(WaitWebViewProfileReleased(LDir, 100, 20));
  finally
    CleanupTempDir(LDir);
  end;
end;

procedure TTestBrowserW6Kernel.Test_ProfileLock_EbWebViewNormalizedSuffix;
var
  LRootDir: string;
  LEbDir: string;
  LCand1: TArray<string>;
  LCand2: TArray<string>;
begin
  LRootDir := 'C:\Temp\W6Profile';
  LEbDir := 'C:\Temp\W6Profile\EBWebView';
  LCand1 := WebViewProfileLockCandidates(LRootDir);
  LCand2 := WebViewProfileLockCandidates(LEbDir);
  Assert.AreEqual(Integer(4), Integer(Length(LCand1)));
  Assert.AreEqual(Integer(4), Integer(Length(LCand2)));
  Assert.AreEqual(LCand1[0], LCand2[0]);
  Assert.AreEqual(LCand1[1], LCand2[1]);
end;

procedure TTestBrowserW6Kernel.Test_ProfileLock_ReentrantSameDir_Rejected_DistinctDirsAllowed;
var
  LDirA: string;
  LDirB: string;
  LLockA: string;
  LHandleA: THandle;
  LReentrantResult: Boolean;
  LDistinctResult: Boolean;
  LTested: Boolean;
begin
  LDirA := MakeTempDir('w6_reent_a');
  LDirB := MakeTempDir('w6_reent_b');
  LLockA := TPath.Combine(LDirA, 'EBWebView\Default\LOCK');
  ForceDirectories(ExtractFilePath(LLockA));
  LReentrantResult := True;
  LDistinctResult := False;
  LTested := False;
  try
    LHandleA := CreateFileW(PWideChar(LLockA), GENERIC_READ or GENERIC_WRITE,
      0, nil, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, 0);
    Assert.IsTrue(LHandleA <> INVALID_HANDLE_VALUE);
    try
      WaitWebViewProfileReleased(LDirA, 120, 20,
        procedure
        begin
          if not LTested then
          begin
            LTested := True;
            Assert.IsTrue(IsWebViewProfileWaitActive(LDirA));
            LReentrantResult := WaitWebViewProfileReleased(LDirA, 20, 10);
            LDistinctResult := WaitWebViewProfileReleased(LDirB, 20, 10);
          end;
        end);
    finally
      CloseHandle(LHandleA);
    end;
    Assert.IsTrue(LTested);
    Assert.IsFalse(LReentrantResult, 'Same-directory re-entry must be refused');
    Assert.IsTrue(LDistinctResult, 'Distinct directory wait must proceed');
    Assert.IsFalse(IsWebViewProfileWaitActive(LDirA));
  finally
    CleanupTempDir(LDirA);
    CleanupTempDir(LDirB);
  end;
end;

procedure TTestBrowserW6Kernel.Test_ProfileLock_DirectoryInPlaceOfLockFile_IsUnknownFailClosed;
var
  LDir: string;
begin
  LDir := MakeTempDir('w6_unk');
  ForceDirectories(TPath.Combine(LDir, 'EBWebView\Default\LOCK'));
  try
    Assert.IsTrue(ProbeWebViewProfileLock(LDir) = wplUnknown);
    Assert.IsFalse(IsWebViewProfileReleased(LDir));
    Assert.IsFalse(WaitWebViewProfileReleased(LDir, 60, 20));
  finally
    CleanupTempDir(LDir);
  end;
end;

procedure TTestBrowserW6Kernel.Test_WebView2Options_ComRoundTrip_CoTaskMemStrings;
var
  LRec: TWebView2EnvironmentOptionsRec;
  LEmptyRec: TWebView2EnvironmentOptionsRec;
  LOpts: ICoreWebView2EnvironmentOptions;
  LEmptyOpts: ICoreWebView2EnvironmentOptions;
  LPtr: PWideChar;
  LAllow: Integer;
begin
  LRec := TWebView2EnvironmentOptionsRec.Default;
  Assert.AreEqual(DEFAULT_WEBVIEW2_TARGET_COMPATIBLE_VERSION, LRec.TargetCompatibleBrowserVersion);

  LEmptyRec := Default(TWebView2EnvironmentOptionsRec);
  LEmptyOpts := TWebView2EnvironmentOptions.Create(LEmptyRec);
  LPtr := PWideChar(1);
  Assert.AreEqual(S_OK, LEmptyOpts.Get_AdditionalBrowserArguments(LPtr));
  Assert.IsTrue(LPtr = nil, 'Empty AdditionalBrowserArguments must marshal as nil');
  LPtr := PWideChar(1);
  Assert.AreEqual(S_OK, LEmptyOpts.Get_Language(LPtr));
  Assert.IsTrue(LPtr = nil, 'Empty Language must marshal as nil');
  LPtr := nil;
  Assert.AreEqual(S_OK, LEmptyOpts.Get_TargetCompatibleBrowserVersion(LPtr));
  Assert.IsNotNull(LPtr, 'Empty TargetCompatibleBrowserVersion must normalize to baseline');
  try
    Assert.AreEqual(DEFAULT_WEBVIEW2_TARGET_COMPATIBLE_VERSION, string(LPtr));
  finally
    CoTaskMemFree(LPtr);
  end;

  LRec.AdditionalBrowserArguments := '--disable-gpu';
  LRec.Language := 'en-US';
  LRec.TargetCompatibleBrowserVersion := '120.0.0.0';
  LRec.AllowSingleSignOnUsingOSPrimaryAccount := True;
  LOpts := TWebView2EnvironmentOptions.Create(LRec);

  LPtr := nil;
  Assert.AreEqual(S_OK, LOpts.Get_AdditionalBrowserArguments(LPtr));
  Assert.IsNotNull(LPtr);
  try
    Assert.AreEqual('--disable-gpu', string(LPtr));
  finally
    CoTaskMemFree(LPtr);
  end;

  Assert.AreEqual(S_OK, LOpts.Set_Language('ja-JP'));
  LPtr := nil;
  Assert.AreEqual(S_OK, LOpts.Get_Language(LPtr));
  try
    Assert.AreEqual('ja-JP', string(LPtr));
  finally
    CoTaskMemFree(LPtr);
  end;

  LPtr := nil;
  Assert.AreEqual(S_OK, LOpts.Get_TargetCompatibleBrowserVersion(LPtr));
  try
    Assert.AreEqual('120.0.0.0', string(LPtr));
  finally
    CoTaskMemFree(LPtr);
  end;

  LAllow := 0;
  Assert.AreEqual(S_OK, LOpts.Get_AllowSingleSignOnUsingOSPrimaryAccount(LAllow));
  Assert.AreEqual(1, LAllow);
  Assert.AreEqual(S_OK, LOpts.Set_AllowSingleSignOnUsingOSPrimaryAccount(0));
  Assert.AreEqual(S_OK, LOpts.Get_AllowSingleSignOnUsingOSPrimaryAccount(LAllow));
  Assert.AreEqual(0, LAllow);
end;

procedure TTestBrowserW6Kernel.Test_WebView2Loader_PoolKey_SharedIsolatedAndProfile;
var
  LSharedNoProf: string;
  LSharedProf: string;
  LIso1: string;
  LIso2: string;
begin
  LSharedNoProf := TWebView2Loader.ResolveSharedPoolKey('C:/Data/UDF/', '', 'h1', True);
  LSharedProf := TWebView2Loader.ResolveSharedPoolKey('C:\Data\UDF', 'AcctA', 'h1', True);
  LIso1 := TWebView2Loader.ResolveSharedPoolKey('C:\Data\UDF', '', 'h1', False);
  LIso2 := TWebView2Loader.ResolveSharedPoolKey('C:\Data\UDF', 'AcctB', 'h2', False);

  Assert.AreEqual('shared:c:\data\udf', LSharedNoProf);
  Assert.AreEqual('shared:c:\data\udf', LSharedProf);
  Assert.AreEqual('isolated:c:\data\udf:h1', LIso1);
  Assert.AreEqual('isolated:c:\data\udf:h2:profile=acctb', LIso2);
  Assert.AreNotEqual(LIso1, LIso2);
end;

procedure TTestBrowserW6Kernel.Test_WebView2Loader_ProcessFailedKind_MappingAndFatalFlag;
begin
  Assert.IsTrue(WebView2ProcessFailedKindFromRaw(0) = w2pfBrowserProcessExited);
  Assert.IsTrue(WebView2ProcessFailedKindFromRaw(1) = w2pfRenderProcessExited);
  Assert.IsTrue(WebView2ProcessFailedKindFromRaw(2) = w2pfRenderProcessUnresponsive);
  Assert.IsTrue(WebView2ProcessFailedKindFromRaw(6) = w2pfGpuProcessExited);
  Assert.IsTrue(WebView2ProcessFailedKindFromRaw(99) = w2pfUnknownProcessExited);

  Assert.IsTrue(IsWebView2FatalProcessFailure(w2pfBrowserProcessExited));
  Assert.IsTrue(IsWebView2FatalProcessFailure(w2pfRenderProcessExited));
  Assert.IsTrue(IsWebView2FatalProcessFailure(w2pfRenderProcessUnresponsive));
  Assert.IsFalse(IsWebView2FatalProcessFailure(w2pfGpuProcessExited));
  Assert.AreEqual('render_process_exited', WebView2ProcessFailedKindToStr(w2pfRenderProcessExited));
end;

procedure TTestBrowserW6Kernel.Test_WebView2Loader_HeldProfile_CreateEnvFailsClosed;
var
  LDir: string;
  LLockPath: string;
  LHandle: THandle;
  LOpts: TWebView2EnvironmentOptionsRec;
  LErr: string;
  LHr: HResult;
begin
  LDir := MakeTempDir('w6_env_lock');
  LLockPath := TPath.Combine(LDir, 'EBWebView\Default\LOCK');
  ForceDirectories(ExtractFilePath(LLockPath));
  try
    LHandle := CreateFileW(PWideChar(LLockPath), GENERIC_READ or GENERIC_WRITE,
      0, nil, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, 0);
    Assert.IsTrue(LHandle <> INVALID_HANDLE_VALUE);
    try
      LOpts := TWebView2EnvironmentOptionsRec.Default;
      LOpts.SharedEnvironment := False;
      LOpts.ProfileLockTimeoutMs := 80;
      LHr := TWebView2Loader.Instance.CreateEnvironmentWithOptions('', LDir, LOpts, nil, LErr);
      Assert.AreEqual(Integer(E_ACCESSDENIED), Integer(LHr));
      Assert.IsTrue(Pos('PROFILE_LOCK_HELD', LErr) > 0);
    finally
      CloseHandle(LHandle);
    end;
  finally
    CleanupTempDir(LDir);
  end;
end;

procedure TTestBrowserW6Kernel.Test_WebView2Loader_CreateControllerWithProfile_FailsClosedOnMissingEnv10;
var
  LFake: TFakeBasicWebView2Env;
  LEnv: ICoreWebView2Environment;
  LOpts: TWebView2EnvironmentOptionsRec;
  LErr: string;
  LHr: HResult;
begin
  LFake := TFakeBasicWebView2Env.Create;
  LEnv := LFake;
  LOpts := TWebView2EnvironmentOptionsRec.Default;
  LOpts.ProfileName := 'acct-isolated';
  LHr := TWebView2Loader.Instance.CreateControllerWithProfile(LEnv, 0, LOpts, nil, LErr);
  Assert.AreEqual(Integer(E_NOINTERFACE), Integer(LHr));
  Assert.IsTrue(Pos('PROFILE_ISOLATION_UNSUPPORTED', LErr) > 0, LErr);
  Assert.AreEqual(0, LFake.DefaultCreateCalls);

  LOpts.ProfileName := '';
  LOpts.IsInPrivateMode := True;
  LHr := TWebView2Loader.Instance.CreateControllerWithProfile(LEnv, 0, LOpts, nil, LErr);
  Assert.AreEqual(Integer(E_NOINTERFACE), Integer(LHr));
  Assert.AreEqual(0, LFake.DefaultCreateCalls);

  LOpts.IsInPrivateMode := False;
  LHr := TWebView2Loader.Instance.CreateControllerWithProfile(LEnv, 0, LOpts, nil, LErr);
  Assert.AreEqual(Integer(S_OK), Integer(LHr));
  Assert.AreEqual(1, LFake.DefaultCreateCalls);
end;

type
  TRealEnvCreatedHandler = class(TInterfacedObject,
    ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler)
  public
    Completed: Boolean;
    CallbackHr: HResult;
    Env: ICoreWebView2Environment;
    function Invoke(errorCode: HResult;
      const AEnv: ICoreWebView2Environment): HResult; stdcall;
  end;

function TRealEnvCreatedHandler.Invoke(errorCode: HResult;
  const AEnv: ICoreWebView2Environment): HResult;
begin
  Completed := True;
  CallbackHr := errorCode;
  Env := AEnv;
  Result := S_OK;
end;

procedure PumpStaMessages(ADurationMs: Cardinal);
var
  LStart: UInt64;
  LMsg: TMsg;
begin
  LStart := GetTickCount64;
  while (GetTickCount64 - LStart) < ADurationMs do
  begin
    while PeekMessage(LMsg, 0, 0, 0, PM_REMOVE) do
    begin
      TranslateMessage(LMsg);
      DispatchMessage(LMsg);
    end;
    Sleep(15);
  end;
end;

procedure TTestBrowserW6Kernel.Test_RealWebView2LoaderDll_DefaultOptions_CreateEnvironment_Succeeds;
var
  LCoHr: HResult;
  LNeedCoUninit: Boolean;
  LUdf: string;
  LHandlerObj: TRealEnvCreatedHandler;
  LHandler: ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler;
  LHr: HResult;
  LErr: string;
  LStart: UInt64;
  LMsg: TMsg;
  LVerPtr: PWideChar;
begin
  LCoHr := CoInitializeEx(nil, COINIT_APARTMENTTHREADED);
  LNeedCoUninit := (LCoHr = S_OK) or (LCoHr = S_FALSE);
  Assert.IsTrue(LNeedCoUninit or (LCoHr = RPC_E_CHANGED_MODE),
    Format('CoInitializeEx failed: 0x%.8x', [Cardinal(LCoHr)]));
  LUdf := '';
  LHandlerObj := nil;
  try
    Assert.IsTrue(TWebView2Loader.Instance.Probe(''),
      'Real Win64 WebView2Loader.dll not found: ' + TWebView2Loader.Instance.LastError);
    LUdf := MakeTempDir('w6_real_wv2');
    LHandlerObj := TRealEnvCreatedHandler.Create;
    LHandler := LHandlerObj;
    LHr := TWebView2Loader.Instance.CreateEnvironmentWithOptions(
      '', LUdf, TWebView2EnvironmentOptionsRec.Default, LHandler, LErr);
    Assert.AreEqual(Integer(S_OK), Integer(LHr),
      Format('CreateEnvironmentWithOptions failed hr=0x%.8x err=%s', [Cardinal(LHr), LErr]));

    LStart := GetTickCount64;
    while (not LHandlerObj.Completed) and ((GetTickCount64 - LStart) < 15000) do
    begin
      while PeekMessage(LMsg, 0, 0, 0, PM_REMOVE) do
      begin
        TranslateMessage(LMsg);
        DispatchMessage(LMsg);
      end;
      if not LHandlerObj.Completed then
        Sleep(15);
    end;

    Assert.IsTrue(LHandlerObj.Completed, 'Timed out waiting for WebView2 environment callback');
    Assert.AreEqual(Integer(S_OK), Integer(LHandlerObj.CallbackHr),
      Format('WebView2 env callback failed hr=0x%.8x', [Cardinal(LHandlerObj.CallbackHr)]));
    Assert.IsTrue(LHandlerObj.Env <> nil, 'WebView2 environment interface must be non-nil');

    LVerPtr := nil;
    Assert.AreEqual(Integer(S_OK), Integer(LHandlerObj.Env.Get_BrowserVersionString(LVerPtr)));
    Assert.IsNotNull(LVerPtr, 'BrowserVersionString must be non-nil');
    try
      Assert.IsTrue(Trim(string(LVerPtr)) <> '', 'BrowserVersionString must be non-empty');
    finally
      CoTaskMemFree(LVerPtr);
    end;
  finally
    if LHandlerObj <> nil then
      LHandlerObj.Env := nil;
    LHandler := nil;
    PumpStaMessages(150);
    if LNeedCoUninit then
      CoUninitialize;
    if LUdf <> '' then
    try
      CleanupTempDir(LUdf);
    except
    end;
  end;
end;

procedure TTestBrowserW6Kernel.Test_CdpTransport_Session_SendCommandSyncAndFrameTree;
var
  LFake: TFakeW6Session;
  LSession: IBrowserSession;
  LTransport: IBrowserCdpTransport;
  LRes: string;
  LErr: string;
begin
  LFake := TFakeW6Session.Create('s-cdp-1');
  LSession := LFake;
  LTransport := TBrowserSessionCdpTransport.Create(LSession);
  Assert.IsTrue(LTransport.IsAttached);
  Assert.IsTrue(LTransport.ProbeDomFrameTree(LRes, LErr));
  Assert.AreEqual('Page.getFrameTree', LFake.LastMethod);
  Assert.IsTrue(Pos('frameTree', LRes) > 0);

  Assert.IsTrue(LTransport.EvaluateScriptJson('1+1', 1000, LRes, LErr));
  Assert.AreEqual('"ok"', LRes);
  Assert.IsTrue(LErr = '');
end;

procedure TTestBrowserW6Kernel.Test_CdpTransport_Session_EventDispatch_AndMalformedJsonNoLeak;
var
  LFake: TFakeW6Session;
  LTransport: TBrowserSessionCdpTransport;
  LGotCount: Integer;
  LGotUrl: string;
  LGotNilOnBadJson: Boolean;
begin
  LGotCount := 0;
  LGotUrl := '';
  LGotNilOnBadJson := False;
  LFake := TFakeW6Session.Create('s-cdp-ev');
  LTransport := TBrowserSessionCdpTransport.Create(LFake);
  try
    LTransport.Subscribe('Network.requestWillBeSent',
      procedure(const AMethod: string; const AParams: TJSONObject)
      begin
        Inc(LGotCount);
        if AParams = nil then
          LGotNilOnBadJson := True
        else
          LGotUrl := AParams.GetValue<string>('url', '');
      end);
    Assert.AreEqual('Network.requestWillBeSent', LFake.LastSubscribedEvent);
    LFake.EmitEvent('Network.requestWillBeSent', '{"url":"https://example.test/api"}');
    Assert.AreEqual(1, LGotCount);
    Assert.AreEqual('https://example.test/api', LGotUrl);

    LTransport.DispatchRawEventForTest('Network.requestWillBeSent', '{bad-json');
    Assert.AreEqual(2, LGotCount);
    Assert.IsTrue(LGotNilOnBadJson);
    LTransport.Unsubscribe('Network.requestWillBeSent');
    LFake.EmitEvent('Network.requestWillBeSent', '{"url":"ignored"}');
    Assert.AreEqual(2, LGotCount);
  finally
    LTransport.Free;
  end;
end;

procedure TTestBrowserW6Kernel.Test_CdpTransport_StrategyAdapter_SendAndUnsubscribe;
var
  LFake: TFakeW6Session;
  LStrategy: TCDPStrategy;
  LTransport: IBrowserCdpTransport;
  LRes: string;
  LErr: string;
  LEventCount: Integer;
begin
  LEventCount := 0;
  LFake := TFakeW6Session.Create('s-cdp-strat');
  LStrategy := TCDPStrategy.Create(LFake);
  try
    LTransport := TCdpStrategyTransport.Create(LStrategy);
    Assert.IsTrue(LTransport.IsAttached);
    Assert.IsTrue(LTransport.SendCommandSync('DOM.getDocument', nil, LRes, LErr));
    Assert.AreEqual('DOM.getDocument', LFake.LastMethod);

    LTransport.Subscribe('Page.loadEventFired',
      procedure(const AMethod: string; const AParams: TJSONObject)
      begin
        Inc(LEventCount);
      end);
    LStrategy.HandleDevToolsEvent('Page.loadEventFired', '{"ok":true}');
    Assert.AreEqual(1, LEventCount);
    LTransport.Unsubscribe('Page.loadEventFired');
    LStrategy.HandleDevToolsEvent('Page.loadEventFired', '{"ok":true}');
    Assert.AreEqual(1, LEventCount);
  finally
    LStrategy.Free;
  end;
end;

procedure TTestBrowserW6Kernel.Test_CdpTransport_Forwarder_RoutesToStrategyAndRawCallback;
var
  LStrategy: TCDPStrategy;
  LFwdStrat: IBrowserDevToolsEventListener;
  LFwdRaw: IBrowserDevToolsEventListener;
  LStratCount: Integer;
  LRawMethod: string;
  LRawPayload: string;
begin
  LStratCount := 0;
  LRawMethod := '';
  LRawPayload := '';
  LStrategy := TCDPStrategy.Create(nil);
  try
    LStrategy.Subscribe('Runtime.consoleAPICalled',
      procedure(const AMethod, AParams: string)
      begin
        Inc(LStratCount);
      end);
    LFwdStrat := TBrowserDevToolsEventForwarder.Create(LStrategy);
    LFwdStrat.OnDevToolsEvent('Runtime.consoleAPICalled', '{"type":"log"}');
    Assert.AreEqual(1, LStratCount);

    LFwdRaw := TBrowserDevToolsEventForwarder.Create(
      procedure(const AMethod, AParamsJson: string)
      begin
        LRawMethod := AMethod;
        LRawPayload := AParamsJson;
      end);
    LFwdRaw.OnDevToolsEvent('Page.frameNavigated', '{"id":"1"}');
    Assert.AreEqual('Page.frameNavigated', LRawMethod);
    Assert.AreEqual('{"id":"1"}', LRawPayload);
  finally
    LStrategy.Free;
  end;
end;

procedure TTestBrowserW6Kernel.Test_Recovery_OutcomeUnknownFence_BlocksAutoAndManualRecovery;
var
  LRecMgr: TBrowserRecoveryManager;
  LRecIntf: IBrowserRecovery;
  LFactory: TFakeW6SessionFactory;
  LSafety: IBrowserRecoverySafety;
begin
  LFactory := TFakeW6SessionFactory.Create;
  LRecMgr := TBrowserRecoveryManager.Create(FastRecoveryConfig);
  LRecIntf := LRecMgr;
  LSafety := LRecMgr;
  LRecMgr.SessionFactory := LFactory;
  LSafety.MarkOutcomeUnknown('s-unk', 'mid_dispatch_timeout');
  Assert.IsTrue(LSafety.HasOutcomeUnknown('s-unk'));

  LRecIntf.UpdateHealthStatus('s-unk', bhsCrashed);
  Assert.AreEqual(0, LFactory.CreateCalls);
  Assert.AreEqual(0, LRecIntf.GetRetryCount('s-unk'));

  LRecIntf.TriggerRecovery('s-unk', brsRecreate);
  Assert.AreEqual(0, LFactory.CreateCalls);

  LSafety.ClearOutcomeUnknown('s-unk');
  Assert.IsFalse(LSafety.HasOutcomeUnknown('s-unk'));
  LRecIntf.TriggerRecovery('s-unk', brsRecreate);
  Assert.AreEqual(1, LFactory.CreateCalls);
end;

procedure TTestBrowserW6Kernel.Test_Recovery_CrashCircuit_TripsAtThreshold;
var
  LRecMgr: TBrowserRecoveryManager;
  LRecIntf: IBrowserRecovery;
  LFactory: TFakeW6SessionFactory;
  LSafety: IBrowserRecoverySafety;
begin
  LFactory := TFakeW6SessionFactory.Create;
  LRecMgr := TBrowserRecoveryManager.Create(FastRecoveryConfig);
  LRecIntf := LRecMgr;
  LSafety := LRecMgr;
  LRecMgr.SessionFactory := LFactory;
  LRecIntf.UpdateHealthStatus('s-cc', bhsCrashed);
  Assert.IsFalse(LSafety.IsCrashCircuitTripped('s-cc'));
  LRecIntf.UpdateHealthStatus('s-cc', bhsHealthy);
  LRecIntf.UpdateHealthStatus('s-cc', bhsCrashed);
  Assert.IsFalse(LSafety.IsCrashCircuitTripped('s-cc'));
  LRecIntf.UpdateHealthStatus('s-cc', bhsHealthy);
  LRecIntf.UpdateHealthStatus('s-cc', bhsCrashed);
  Assert.IsTrue(LSafety.IsCrashCircuitTripped('s-cc'));
  Assert.AreEqual(0, LFactory.CreateCalls);
end;

procedure TTestBrowserW6Kernel.Test_Recovery_Recreate_AbortsWhileProfileLockHeld;
var
  LDir: string;
  LLockPath: string;
  LHandle: THandle;
  LRecMgr: TBrowserRecoveryManager;
  LRecIntf: IBrowserRecovery;
  LFactory: TFakeW6SessionFactory;
  LSafety: IBrowserRecoverySafety;
begin
  LDir := MakeTempDir('w6_rec_lock');
  LLockPath := TPath.Combine(LDir, 'EBWebView\Default\LOCK');
  ForceDirectories(ExtractFilePath(LLockPath));
  LFactory := TFakeW6SessionFactory.Create;
  LRecMgr := TBrowserRecoveryManager.Create(FastRecoveryConfig);
  LRecIntf := LRecMgr;
  LSafety := LRecMgr;
  try
    LRecMgr.SessionFactory := LFactory;
    LSafety.RegisterProfileDir('s-lock', LDir);
    LHandle := CreateFileW(PWideChar(LLockPath), GENERIC_READ or GENERIC_WRITE,
      0, nil, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, 0);
    Assert.IsTrue(LHandle <> INVALID_HANDLE_VALUE);
    try
      LRecIntf.TriggerRecovery('s-lock', brsRecreate);
      Assert.AreEqual(0, LFactory.CreateCalls, 'Recreate must abort while profile lock is held');
    finally
      CloseHandle(LHandle);
    end;
    LRecIntf.TriggerRecovery('s-lock', brsRecreate);
    Assert.AreEqual(1, LFactory.CreateCalls);
  finally
    CleanupTempDir(LDir);
  end;
end;

procedure TTestBrowserW6Kernel.Test_ControlledAction_Preview_ZeroSideEffect_AndEsAiRejected;
var
  LExec: TFakeW6SnapshotExecutor;
  LCoord: TBrowserControlledActionCoordinator;
  LPlan: TBrowserControlledActionPlan;
  LReceipt: TBrowserControlledActionReceipt;
  LAiAction: TEhaiInteractionAction;
begin
  LExec := TFakeW6SnapshotExecutor.Create(
    MakeSnapshotJson(wdhsNone),
    MakeReceiptJson(gvOk, wddoDispatchedConfirmed, 'clicked'));
  LCoord := TBrowserControlledActionCoordinator.Create('s-ca-1', LExec);
  try
    LPlan := LCoord.PreparePreview('act-ai-1', '@1', wdakClick);
    Assert.IsTrue(LPlan.ReadyForHumanCommit, LPlan.BlockReason);
    Assert.AreEqual(0, LExec.DispatchCount);

    LAiAction := MakeActionForPlan(LPlan, esAI);
    Assert.IsFalse(LCoord.TryCommit(LPlan, LAiAction, LReceipt));
    Assert.IsTrue(LReceipt.Stage = bcasBlocked);
    Assert.AreEqual(0, LExec.DispatchCount);
    Assert.AreEqual(0, LCoord.ComputeLedger.TotalCount);
  finally
    LCoord.Free;
  end;
end;

procedure TTestBrowserW6Kernel.Test_ControlledAction_EsHumanCommit_SucceedsAndConservesLedger;
var
  LExec: TFakeW6SnapshotExecutor;
  LCoord: TBrowserControlledActionCoordinator;
  LPlan: TBrowserControlledActionPlan;
  LReceipt: TBrowserControlledActionReceipt;
  LHumanAction: TEhaiInteractionAction;
  LLedger: TIcsBatchOutcomeLedger;
begin
  LExec := TFakeW6SnapshotExecutor.Create(
    MakeSnapshotJson(wdhsNone),
    MakeReceiptJson(gvOk, wddoDispatchedConfirmed, 'clicked'));
  LCoord := TBrowserControlledActionCoordinator.Create('s-ca-ok', LExec);
  try
    LPlan := LCoord.PreparePreview('act-ok-1', '@1', wdakClick);
    Assert.IsTrue(LPlan.ReadyForHumanCommit, LPlan.BlockReason);
    LHumanAction := MakeActionForPlan(LPlan, esHuman);
    Assert.IsTrue(LCoord.TryCommit(LPlan, LHumanAction, LReceipt), LReceipt.Message);
    Assert.IsTrue(LReceipt.Stage = bcasCommitted);
    Assert.IsTrue(LReceipt.DispatchOutcome = wddoDispatchedConfirmed);
    Assert.AreEqual('clicked', LReceipt.ReadbackValue);
    Assert.AreEqual(1, LExec.DispatchCount);

    LLedger := LCoord.ComputeLedger;
    Assert.IsTrue(LLedger.IsConserved);
    Assert.AreEqual(1, LLedger.SucceededCount);
    Assert.AreEqual(0, LLedger.OutcomeUnknownCount);
    Assert.IsFalse(LCoord.HasUncertainOutcomes);
    Assert.IsFalse(LLedger.CanBlindRetryAll);
  finally
    LCoord.Free;
  end;
end;

procedure TTestBrowserW6Kernel.Test_ControlledAction_OutcomeUnknown_BlocksBlindRetry_UntilHumanReconciled;
var
  LExec: TFakeW6SnapshotExecutor;
  LRecMgr: TBrowserRecoveryManager;
  LRecovery: IBrowserRecovery;
  LSafety: IBrowserRecoverySafety;
  LCoord: TBrowserControlledActionCoordinator;
  LPlan1: TBrowserControlledActionPlan;
  LPlan2: TBrowserControlledActionPlan;
  LPlan3: TBrowserControlledActionPlan;
  LPlan4: TBrowserControlledActionPlan;
  LReceipt1: TBrowserControlledActionReceipt;
  LReceipt2: TBrowserControlledActionReceipt;
  LReceipt3: TBrowserControlledActionReceipt;
  LReceipt4: TBrowserControlledActionReceipt;
  LErr: string;
begin
  LRecMgr := TBrowserRecoveryManager.Create(FastRecoveryConfig);
  LRecovery := LRecMgr;
  LSafety := LRecMgr;
  LExec := TFakeW6SnapshotExecutor.Create(
    MakeSnapshotJson(wdhsNone),
    MakeReceiptJson(gvOk, wddoDispatchedOutcomeUncertain, ''));
  LCoord := TBrowserControlledActionCoordinator.Create('s-ca-unk', LExec, nil, LRecovery);
  try
    LPlan1 := LCoord.PreparePreview('act-unk-1', '@1', wdakClick);
    Assert.IsFalse(LCoord.TryCommit(LPlan1, MakeActionForPlan(LPlan1, esHuman), LReceipt1));
    Assert.IsTrue(LReceipt1.Stage = bcasOutcomeUnknown);
    Assert.IsTrue(LReceipt1.BlindRetryForbidden);
    Assert.IsTrue(LCoord.HasUncertainOutcomes);
    Assert.IsFalse(LCoord.CanBlindRetryAll);
    Assert.IsTrue(LSafety.HasOutcomeUnknown('s-ca-unk'));

    LPlan2 := LCoord.PreparePreview('act-unk-2', '@1', wdakClick);
    Assert.IsFalse(LCoord.TryCommit(LPlan2, MakeActionForPlan(LPlan2, esHuman), LReceipt2));
    Assert.IsTrue(LReceipt2.Stage = bcasOutcomeUnknown);
    Assert.AreEqual('OUTCOME_UNKNOWN_BLIND_RETRY_FORBIDDEN', LReceipt2.Message);
    Assert.AreEqual(1, LExec.DispatchCount);

    Assert.IsFalse(LCoord.AcknowledgeReconciledOutcome('act-unk-1', '', False, 'note', LErr));
    Assert.IsFalse(LCoord.AcknowledgeReconciledOutcome('act-unk-1', 'ai', False, 'note', LErr));
    Assert.AreEqual('ES_HUMAN_PROVENANCE_REQUIRED', LErr);
    Assert.IsFalse(LCoord.AcknowledgeReconciledOutcome('act-unk-1', 'bot:auto', False, 'note', LErr));
    Assert.AreEqual('ES_HUMAN_PROVENANCE_REQUIRED', LErr);
    Assert.IsFalse(LCoord.AcknowledgeReconciledOutcome('act-unk-1', 'llm', False, 'note', LErr));
    Assert.AreEqual('ES_HUMAN_PROVENANCE_REQUIRED', LErr);
    Assert.IsFalse(LCoord.AcknowledgeReconciledOutcome('act-unk-1', 'gpt-4', False, 'note', LErr));
    Assert.AreEqual('ES_HUMAN_PROVENANCE_REQUIRED', LErr);
    Assert.IsFalse(LCoord.AcknowledgeReconciledOutcome('act-unk-1', 'assistant', False, 'note', LErr));
    Assert.AreEqual('ES_HUMAN_PROVENANCE_REQUIRED', LErr);
    Assert.IsFalse(LCoord.AcknowledgeReconciledOutcome('act-unk-1',
      Default(TEhaiInteractionAction), True, 'note', LErr));
    Assert.AreEqual('COMMITTING_PROFILE_REQUIRED', LErr);
    Assert.IsFalse(LCoord.AcknowledgeReconciledOutcome('act-unk-1',
      TEhaiInteractionAction.CreateCandidate(1, 'Confirm', eipJudge,
        LPlan1.PreviewFrame.ContextBinding, 0, esHuman), True, 'note', LErr));
    Assert.AreEqual('HUMAN_TIMESTAMP_REQUIRED', LErr);
    Assert.IsFalse(LCoord.AcknowledgeReconciledOutcome('act-unk-1',
      MakeActionForPlan(LPlan2, esHuman), True, 'note', LErr));
    Assert.AreEqual('ACTION_CONTEXT_MISMATCH', LErr);
    Assert.IsFalse(LCoord.AcknowledgeReconciledOutcome('act-unk-1',
      MakeActionForPlan(LPlan1, esAI), True, 'note', LErr));
    Assert.AreEqual('ES_HUMAN_PROVENANCE_REQUIRED', LErr);
    Assert.IsFalse(LCoord.AcknowledgeReconciledOutcome('act-unk-1',
      TEhaiInteractionAction.CreateRegenerate(eipJudge, LPlan1.PreviewFrame.ContextBinding, 0, esHuman),
      True, 'note', LErr));
    Assert.AreEqual('EXPLICIT_HUMAN_CHOOSE_REQUIRED', LErr);
    Assert.IsFalse(LCoord.AcknowledgeReconciledOutcome('act-unk-1', 'operator', False, '', LErr));
    Assert.IsTrue(LCoord.AcknowledgeReconciledOutcome(
      'act-unk-1', MakeActionForPlan(LPlan1, esHuman), True, 'Verified remotely committed', LErr), LErr);
    Assert.AreEqual(0, LCoord.ComputeLedger.OutcomeUnknownCount);
    Assert.IsFalse(LCoord.HasUncertainOutcomes);
    Assert.IsFalse(LSafety.HasOutcomeUnknown('s-ca-unk'));

    // Switching executor to confirmed-OK must allow a fresh commit after reconciliation.
    LExec.ReceiptJson := MakeReceiptJson(gvOk, wddoDispatchedConfirmed, 'reconciled_ok');
    LPlan3 := LCoord.PreparePreview('act-ok-after-rec', '@1', wdakClick);
    Assert.IsTrue(LPlan3.ReadyForHumanCommit, LPlan3.BlockReason);
    Assert.IsTrue(LCoord.TryCommit(LPlan3, MakeActionForPlan(LPlan3, esHuman), LReceipt3), LReceipt3.Message);
    Assert.IsTrue(LReceipt3.Stage = bcasCommitted);
    Assert.AreEqual('reconciled_ok', LReceipt3.ReadbackValue);
    Assert.AreEqual(2, LExec.DispatchCount);

    // An external recovery OutcomeUnknown fence must also block commits.
    LSafety.MarkOutcomeUnknown('s-ca-unk', 'external_fence');
    LPlan4 := LCoord.PreparePreview('act-ext-fence', '@1', wdakClick);
    Assert.IsFalse(LCoord.TryCommit(LPlan4, MakeActionForPlan(LPlan4, esHuman), LReceipt4));
    Assert.IsTrue(LReceipt4.Stage = bcasOutcomeUnknown);
    Assert.AreEqual('OUTCOME_UNKNOWN_BLIND_RETRY_FORBIDDEN', LReceipt4.Message);
    Assert.AreEqual(2, LExec.DispatchCount);
    LSafety.ClearOutcomeUnknown('s-ca-unk');
  finally
    LCoord.Free;
  end;
end;

procedure TTestBrowserW6Kernel.Test_ControlledAction_ProcessCrash_MarksInFlightUnknown_AndFencesRecovery;
var
  LExec: TFakeW6SnapshotExecutor;
  LRecMgr: TBrowserRecoveryManager;
  LRecovery: IBrowserRecovery;
  LSafety: IBrowserRecoverySafety;
  LCoord: TBrowserControlledActionCoordinator;
  LErr: string;
  LCount: Integer;
begin
  LRecMgr := TBrowserRecoveryManager.Create(FastRecoveryConfig);
  LRecovery := LRecMgr;
  LSafety := LRecMgr;
  LExec := TFakeW6SnapshotExecutor.Create(
    MakeSnapshotJson(wdhsNone),
    MakeReceiptJson(gvOk, wddoDispatchedConfirmed, 'ok'));
  LCoord := TBrowserControlledActionCoordinator.Create('s-ca-crash', LExec, nil, LRecovery);
  try
    Assert.IsTrue(LCoord.Outbox.TryEnqueue('act-inflight', 'click @1',
      'https://example.test', 100, 0, LErr));
    Assert.AreEqual(Integer(1), Integer(Length(LCoord.Outbox.PopDueForDispatch(100))));

    LCount := LCoord.NotifyProcessCrash(w2pfBrowserProcessExited, 'browser_gone');
    Assert.AreEqual(1, LCount);
    Assert.IsTrue(LCoord.HasUncertainOutcomes);
    Assert.IsFalse(LCoord.CanBlindRetryAll);
    Assert.IsTrue(LSafety.HasOutcomeUnknown('s-ca-crash'));
    Assert.IsTrue(LRecovery.GetHealthStatus('s-ca-crash') = bhsCrashed);
  finally
    LCoord.Free;
  end;
end;

procedure TTestBrowserW6Kernel.Test_ControlledAction_HandoffAndJournalWriteFailure_FailClosed;
var
  LHandExec: TFakeW6SnapshotExecutor;
  LHandCoord: TBrowserControlledActionCoordinator;
  LHandPlan: TBrowserControlledActionPlan;
  LJournal: TIcsMemoryBufferJournal;
  LJournalExec: TFakeW6SnapshotExecutor;
  LJournalCoord: TBrowserControlledActionCoordinator;
  LJournalPlan: TBrowserControlledActionPlan;
  LReceipt: TBrowserControlledActionReceipt;
begin
  LHandExec := TFakeW6SnapshotExecutor.Create(
    MakeSnapshotJson(wdhsCaptchaDetected),
    MakeReceiptJson(gvOk, wddoDispatchedConfirmed, 'ok'));
  LHandCoord := TBrowserControlledActionCoordinator.Create('s-handoff', LHandExec);
  try
    LHandPlan := LHandCoord.PreparePreview('act-cap-1', '@1', wdakClick);
    Assert.IsFalse(LHandPlan.ReadyForHumanCommit);
    Assert.IsTrue(LHandPlan.HasResumeAnchor);
    Assert.IsTrue(LHandPlan.HandoffState = wdhsCaptchaDetected);
    Assert.AreEqual(0, LHandExec.DispatchCount);
  finally
    LHandCoord.Free;
  end;

  LJournal := TIcsMemoryBufferJournal.Create;
  LJournal.SimulateWriteFailure := True;
  LJournal.SimulatedError := 'disk_full';
  LJournalExec := TFakeW6SnapshotExecutor.Create(
    MakeSnapshotJson(wdhsNone),
    MakeReceiptJson(gvOk, wddoDispatchedConfirmed, 'ok'));
  LJournalCoord := TBrowserControlledActionCoordinator.Create('s-jfail', LJournalExec, LJournal);
  try
    LJournalPlan := LJournalCoord.PreparePreview('act-jf-1', '@1', wdakClick);
    Assert.IsTrue(LJournalPlan.ReadyForHumanCommit, LJournalPlan.BlockReason);
    Assert.IsFalse(LJournalCoord.TryCommit(
      LJournalPlan, MakeActionForPlan(LJournalPlan, esHuman), LReceipt));
    Assert.IsTrue(LReceipt.Stage = bcasBlocked);
    Assert.IsTrue(Pos('JOURNAL_WRITE_FAILED', LReceipt.Message) > 0);
    Assert.AreEqual(0, LJournalExec.DispatchCount);
  finally
    LJournalCoord.Free;
  end;
end;

procedure TTestBrowserW6Kernel.Test_W6Boundary_R07_NoBusinessPluginsOrLlmInBrowserPackage;
const
  CForbidden: array[0..5] of string = (
    '\bDOMIN\b',
    '\bDeepCompare\b',
    '\bDeepShine\b',
    '\bAutoStrategyCDP\b',
    '\bDeepBase\.LLM',
    '\bVcl\.Forms\b'
  );
var
  LRoot: string;
  LDpkText: string;
  LMatches: TMatchCollection;
  LMatch: TMatch;
  LRel: string;
  LFull: string;
  LCode: string;
  LPat: string;
begin
  LRoot := FindRepoRoot;
  LDpkText := TFile.ReadAllText(TPath.Combine(LRoot, 'DeepBaseBrowser.dpk'), TEncoding.UTF8);
  Assert.IsFalse(TRegEx.IsMatch(LDpkText, '\bDeepBaseLLM\b', [roIgnoreCase]),
    'DeepBaseBrowser.dpk must not require DeepBaseLLM');

  LMatches := TRegEx.Matches(LDpkText, '\bin\s+''([^'']+\.pas)''', [roIgnoreCase]);
  Assert.IsTrue(LMatches.Count >= 15, 'Expected >=15 units in DeepBaseBrowser.dpk');
  for LMatch in LMatches do
  begin
    LRel := LMatch.Groups[1].Value;
    LFull := TPath.Combine(LRoot, LRel.Replace('\', PathDelim));
    Assert.IsTrue(TFile.Exists(LFull), 'Missing unit: ' + LFull);
    LCode := StripCommentsAndStrings(TFile.ReadAllText(LFull, TEncoding.UTF8));
    for LPat in CForbidden do
      Assert.IsFalse(TRegEx.IsMatch(LCode, LPat, [roIgnoreCase]),
        Format('R07 violation in %s: matched %s', [LRel, LPat]));
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestBrowserW6Kernel);

end.
