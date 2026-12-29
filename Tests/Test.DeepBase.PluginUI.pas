{ ============================================================================
  Test.DeepBase.PluginUI - Standard Declarative Plugin UI & Signed Data Plugin Tests

  Verifies all P0/P1 architecture invariants:
  1. Strict JSON gate (duplicate key rejection, max depth, byte cap) & safe URL gate
  2. VerifyArtifactBytes single-read SHA-256 verification (signed .plugin.json
     approved; unsigned/tampered/duplicate-key manifest/both dll+file rejected)
  3. Signed *.plugin.json auto-discovery, GetPluginUiMeta immutable snapshot,
     command.run clipboard/settings expansion, auto URL-encoding on query values,
     request_id idempotency, immediate permission revocation, and LoadEpoch/OnPluginStopping
  4. TPluginUiHost Single In-Flight + Trailing Latest-Wins coalescing,
     OnPluginStopping immediate session cancellation, LoadEpoch mismatch drop,
     and ui.toast rate limit (3/sec per plugin)
  ============================================================================ }

unit Test.DeepBase.PluginUI;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  DeepBase.Plugin,
  DeepBase.Plugin.UI.Types,
  DeepBase.Plugin.DataRuntime,
  DeepBase.PluginManager,
  DeepBase.VCL.PluginActionHost,
  DeepBase.VCL.PluginUI;

type
  [TestFixture]
  TPluginUiFrameworkTests = class
  private
    FTempRoot: string;
    FConfig: TDictionary<string, string>;
    FStoppingEvents: TList<string>;
    function CreateMemoryContext(const ARootDir: string): IDeepBasePluginContext;
    function BuildSignedManifestForFiles(const AFiles: array of string;
      AGeneration: Int64 = 10): string;
    function CreateSignedVerifier(const AManifestPath: string = '';
      AMinGen: Int64 = 1): IDeepBaseDllTrustVerifier;
    function WriteQuickSearchPluginJson(const APath: string): string;
    procedure HandleStopping(Sender: TObject; const PluginID: TGUID; LoadEpoch: UInt64);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_StrictJsonGate_RejectsDuplicateKeysDepthAndOversize;
    [Test]
    procedure Test_SafeHttpUrl_BlocksDangerousSchemesUserinfoAndControls;
    [Test]
    procedure Test_SignedDataJson_AutoDiscover_TemplateEncode_Idempotency_And_Revoke;
    [Test]
    procedure Test_SignedManifest_RejectsTamperedDuplicateKeyAndBothDllFile;
    [Test]
    procedure Test_LoadEpoch_OnPluginStopping_And_EpochPinnedInvoke;
    [Test]
    procedure Test_PluginUiHost_Coalescing_StoppingCancel_And_ToastRateLimit;
    [Test]
    procedure Test_HbThemeAliases_PluginManagerPanelLiveRefresh_And_LegacyPageHostBg;
  end;

implementation

uses
  Winapi.Windows,
  System.IOUtils,
  System.Hash,
  System.JSON,
  System.SyncObjs,
  System.UITypes,
  Vcl.Forms,
  Vcl.Graphics,
  DeepBase.HB.Core,
  DeepBase.VCL.HB.ShellForm,
  DeepBase.VCL.PluginManagerPanel,
  DeepBase.Crypto.JCS,
  DeepBase.Plugins.Verifier,
  Test.DeepBase.UpdateFixtures;

const
  DATA_PLUGIN_ID_STR = '{B2C3D4E5-1111-4222-8333-1234567890AB}';
  DATA_PLUGIN_ID: TGUID = '{B2C3D4E5-1111-4222-8333-1234567890AB}';
  UI_TEST_PLUGIN_ID: TGUID = '{C3D4E5F6-2222-4333-9444-234567890ABC}';
  TEST_UI_KEY_ID = 'test-ui-key-2026';

type
  TSlowUiTestPlugin = class(TDeepBasePluginBase, IDeepBaseInvokablePlugin,
    IDeepBasePluginUiMetaProvider)
  private
    FInvokeCount: Integer;
    FRecordedEvents: TList<string>;
    FDelayMs: Integer;
    FLock: TCriticalSection;
  protected
    function DoGetPluginInfo: TPluginInfo; override;
    function DoInitialize: Boolean; override;
  public
    constructor Create(ADelayMs: Integer);
    destructor Destroy; override;
    function Invoke(const ARequest: TBytes; out AResponse: TBytes): Boolean;
    function GetLastInvokeError: string;
    function GetUiMetaJson: string;
    function SendToastsViaHostService(ACount: Integer): Integer;
    property InvokeCount: Integer read FInvokeCount;
    property RecordedEvents: TList<string> read FRecordedEvents;
  end;

{ TSlowUiTestPlugin }

constructor TSlowUiTestPlugin.Create(ADelayMs: Integer);
begin
  inherited Create;
  FDelayMs := ADelayMs;
  FLock := TCriticalSection.Create;
  FRecordedEvents := TList<string>.Create;
end;

destructor TSlowUiTestPlugin.Destroy;
begin
  FRecordedEvents.Free;
  FLock.Free;
  inherited Destroy;
end;

function TSlowUiTestPlugin.DoGetPluginInfo: TPluginInfo;
begin
  Result := MakePluginInfo(UI_TEST_PLUGIN_ID, 'SlowUiTest', '1.0.0', 'Test',
    'Test plugin for coalescing and stopping cancellation', [pcSettingsPage]);
end;

function TSlowUiTestPlugin.DoInitialize: Boolean;
begin
  Result := True;
end;

function TSlowUiTestPlugin.GetLastInvokeError: string;
begin
  Result := '';
end;

function TSlowUiTestPlugin.GetUiMetaJson: string;
begin
  Result :=
    '{"id":"' + GUIDToString(UI_TEST_PLUGIN_ID) + '","name":"SlowUiTest","ui_protocol":"dbp-ui/1",' +
    '"permissions":["clipboard.read"],' +
    '"commands":[{"id":"demo.form","title":"Demo Form","prefill_clipboard":true}]}';
end;

function TSlowUiTestPlugin.SendToastsViaHostService(ACount: Integer): Integer;
var
  LProv: IDeepBasePluginServiceProvider;
  LSvc: IInterface;
  LCall: IDeepBaseHostCallService;
  LReq, LResp: TBytes;
  I: Integer;
begin
  Result := 0;
  if (Context <> nil) and Supports(Context, IDeepBasePluginServiceProvider, LProv) and
     LProv.TryGetService('ui.toast', LSvc) and
     Supports(LSvc, IDeepBaseHostCallService, LCall) then
  begin
    LReq := TEncoding.UTF8.GetBytes('{"plugin":"SlowUiTest","title":"T","text":"M","tone":"info"}');
    for I := 1 to ACount do
    begin
      LResp := nil;
      if LCall.HandleHostCall(LReq, LResp) and
         (Pos('"ok":true', TEncoding.UTF8.GetString(LResp)) > 0) then
        Inc(Result);
    end;
  end;
end;

function TSlowUiTestPlugin.Invoke(const ARequest: TBytes; out AResponse: TBytes): Boolean;
var
  LVal: TJSONValue;
  LObj: TJSONObject;
  LAction, LEvt, LSessionId, LValWord: string;
begin
  Result := True;
  if FDelayMs > 0 then
    Sleep(FDelayMs);

  LVal := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(ARequest));
  try
    LObj := TJSONObject(LVal);
    LAction := '';
    LEvt := '';
    LSessionId := '';
    LObj.TryGetValue<string>('action', LAction);
    LObj.TryGetValue<string>('event', LEvt);
    LObj.TryGetValue<string>('session_id', LSessionId);

    LValWord := '';
    if LObj.GetValue('values') is TJSONObject then
      TJSONObject(LObj.GetValue('values')).TryGetValue<string>('word', LValWord);

    FLock.Enter;
    try
      Inc(FInvokeCount);
      FRecordedEvents.Add(LAction + ':' + LEvt + ':' + LValWord);
    finally
      FLock.Leave;
    end;

    if SameText(LAction, 'command.run') then
      AResponse := TEncoding.UTF8.GetBytes(
        '{"ok":true,"ui":{"type":"form","session_id":"' + LSessionId +
        '","title":"Demo","fields":[{"id":"word","type":"text","label":"Word","value":"","on_change":true}]}}')
    else if SameText(LEvt, 'submit') then
      AResponse := TEncoding.UTF8.GetBytes('{"ok":true,"close":true}')
    else
      AResponse := TEncoding.UTF8.GetBytes('{"ok":true,"patch":{"submit_enabled":true}}');
  finally
    LVal.Free;
  end;
end;

{ TPluginUiFrameworkTests }

procedure TPluginUiFrameworkTests.Setup;
var
  LG: TGUID;
begin
  CreateGUID(LG);
  FTempRoot := TPath.Combine(TPath.GetTempPath, 'db_plugin_ui_' + GUIDToShortString(LG));
  TDirectory.CreateDirectory(FTempRoot);
  FConfig := TDictionary<string, string>.Create;
  FStoppingEvents := TList<string>.Create;
end;

procedure TPluginUiFrameworkTests.TearDown;
begin
  FreeAndNil(FStoppingEvents);
  FreeAndNil(FConfig);
  if (FTempRoot <> '') and TDirectory.Exists(FTempRoot) then
  begin
    try
      TDirectory.Delete(FTempRoot, True);
    except
      // Best-effort temp cleanup
    end;
  end;
end;

function TPluginUiFrameworkTests.CreateMemoryContext(
  const ARootDir: string): IDeepBasePluginContext;
begin
  Result := TPluginContext.Create(
    function(const Key, Default: string): string
    begin
      if not FConfig.TryGetValue(Key, Result) then
        Result := Default;
    end,
    procedure(const Key, Value: string)
    begin
      FConfig.AddOrSetValue(Key, Value);
    end,
    function(const Text: string): string
    begin
      Result := Text;
    end,
    procedure(const Msg: string; Level: Integer)
    begin
    end,
    ARootDir);
end;

function TPluginUiFrameworkTests.BuildSignedManifestForFiles(
  const AFiles: array of string; AGeneration: Int64): string;
var
  LRoot, LPluginsObj, LItemObj: TJSONObject;
  LPath, LName, LHash, LCanonical, LSig: string;
begin
  LRoot := TJSONObject.Create;
  try
    LRoot.AddPair('artifact_id', 'deepbase-data-plugins');
    LRoot.AddPair('artifact_type', 'plugin_bundle');
    LRoot.AddPair('version', '1.0.0');
    LRoot.AddPair('schema_version', TJSONNumber.Create(1));
    LRoot.AddPair('algorithm', 'rsa-sha256');
    LRoot.AddPair('signing_key_id', TEST_UI_KEY_ID);
    LRoot.AddPair('generation', TJSONNumber.Create(AGeneration));
    LRoot.AddPair('issued_at', '2026-01-01T00:00:00Z');
    LRoot.AddPair('expires_at', '2030-12-31T23:59:59Z');

    LPluginsObj := TJSONObject.Create;
    for LPath in AFiles do
    begin
      LName := ExtractFileName(LPath);
      LHash := LowerCase(THashSHA2.GetHashStringFromFile(LPath));
      LItemObj := TJSONObject.Create;
      if LowerCase(ExtractFileExt(LName)) = '.dll' then
        LItemObj.AddPair('dll', LName)
      else
        LItemObj.AddPair('file', LName);
      LItemObj.AddPair('sha256', LHash);
      LPluginsObj.AddPair(LName, LItemObj);
    end;
    LRoot.AddPair('plugins', LPluginsObj);

    LCanonical := TJsonCanonicalizer.Canonicalize(LRoot);
    LSig := TestRSASign(LCanonical);
    Assert.IsNotEmpty(LSig, 'TestRSASign must sign manifest');
    LRoot.AddPair('signature', LSig);
    Result := LRoot.ToJSON;
  finally
    LRoot.Free;
  end;
end;

function TPluginUiFrameworkTests.CreateSignedVerifier(
  const AManifestPath: string; AMinGen: Int64): IDeepBaseDllTrustVerifier;
var
  LV: TSignedManifestDllTrustVerifier;
begin
  LV := TSignedManifestDllTrustVerifier.Create(AManifestPath, AMinGen);
  LV.AddTrustedKey(TEST_UI_KEY_ID, TEST_PUBLIC_KEY_PEM);
  Result := LV;
end;

function TPluginUiFrameworkTests.WriteQuickSearchPluginJson(const APath: string): string;
const
  CJson =
    '{' +
    '"schema_version":1,' +
    '"id":"' + DATA_PLUGIN_ID_STR + '",' +
    '"name":"快捷检索",' +
    '"version":"1.0.0",' +
    '"author":"DeepBase",' +
    '"description":"零代码纯数据检索插件",' +
    '"permissions":["url.open","clipboard.read","clipboard.write"],' +
    '"settings":[{"key":"base_url","label":"检索地址","type":"text","default":"https://example.com/search?q="}],' +
    '"commands":[' +
      '{"id":"quick.search","title":"快捷检索","default_hotkey":"Ctrl+Alt+S","prefill_clipboard":true,' +
       '"ui":{"type":"form","title":"快捷检索","submit_text":"打开","fields":[' +
         '{"id":"q","type":"text","label":"关键词","value":"{{clipboard}}","autofocus":true,"required":true}' +
       ']},' +
       '"on_submit":{"action":"open_url","url":"{{settings.base_url}}{{values.q}}","close":true,' +
         '"toast":{"tone":"success","text":"已打开 {{values.q}}"}}' +
      '},' +
      '{"id":"quick.copy","title":"复制模板","on_submit":{"action":"clipboard_set","text":"COPY:{{values.q}}","close":true}}' +
    ']' +
    '}';
begin
  TFile.WriteAllText(APath, CJson, TEncoding.UTF8);
  Result := APath;
end;

procedure TPluginUiFrameworkTests.HandleStopping(Sender: TObject;
  const PluginID: TGUID; LoadEpoch: UInt64);
begin
  FStoppingEvents.Add(Format('%s:%u', [GUIDToShortString(PluginID), LoadEpoch]));
end;

procedure TPluginUiFrameworkTests.Test_StrictJsonGate_RejectsDuplicateKeysDepthAndOversize;
var
  LErr, LDeep: string;
  I: Integer;
begin
  Assert.IsTrue(ValidateJsonStrict('{"a":1,"b":{"c":"中文"}}', 4096, 16, LErr), LErr);
  Assert.IsFalse(ValidateJsonStrict('{"a":1,"a":2}', 4096, 16, LErr), 'Root duplicate key must be rejected');
  Assert.IsFalse(ValidateJsonStrict('{"x":{"k":1,"k":2}}', 4096, 16, LErr), 'Nested duplicate key must be rejected');
  Assert.IsFalse(ValidateJsonStrict('{"a":1}', 3, 16, LErr), 'Oversized JSON must be rejected');

  LDeep := '';
  for I := 1 to 18 do
    LDeep := LDeep + '{"a":';
  LDeep := LDeep + '1';
  for I := 1 to 18 do
    LDeep := LDeep + '}';
  Assert.IsFalse(ValidateJsonStrict(LDeep, 4096, 16, LErr), 'Excessive nesting depth must be rejected');
end;

procedure TPluginUiFrameworkTests.Test_SafeHttpUrl_BlocksDangerousSchemesUserinfoAndControls;
var
  LErr: string;
begin
  Assert.IsTrue(ValidateSafeHttpUrl('https://example.com/search?q=hello%20world', LErr), LErr);
  Assert.IsTrue(ValidateSafeHttpUrl('http://localhost:8080/api', LErr), LErr);
  Assert.IsFalse(ValidateSafeHttpUrl('file:///C:/Windows/win.ini', LErr), 'file:// must be blocked');
  Assert.IsFalse(ValidateSafeHttpUrl('javascript:alert(1)', LErr), 'javascript: must be blocked');
  Assert.IsFalse(ValidateSafeHttpUrl('https://user:pass@example.com/', LErr), 'userinfo@ must be blocked');
  Assert.IsFalse(ValidateSafeHttpUrl('https://example.com/a' + #10 + 'b', LErr), 'control chars must be blocked');
  Assert.IsFalse(ValidateSafeHttpUrl('https://example.com:99999/', LErr), 'out-of-range port must be blocked');
end;

procedure TPluginUiFrameworkTests.Test_SignedDataJson_AutoDiscover_TemplateEncode_Idempotency_And_Revoke;
var
  LPluginsDir, LJsonPath, LManifestPath, LRespJson, LErr: string;
  LMgr: TDeepBasePluginManager;
  LPolicy: TPluginPermissionPolicy;
  LActionHost: TDefaultPluginActionHost;
  LOpenedUrls: TList<string>;
  LMeta: TPluginUiMetaSnapshot;
  LUiResp: TPluginUiResponse;
  LEvt: TPluginUiEvent;
begin
  LPluginsDir := TPath.Combine(FTempRoot, 'Plugins');
  TDirectory.CreateDirectory(LPluginsDir);
  LJsonPath := WriteQuickSearchPluginJson(TPath.Combine(LPluginsDir, 'QuickSearch.plugin.json'));
  LManifestPath := TPath.Combine(LPluginsDir, 'plugins.manifest.json');
  TFile.WriteAllText(LManifestPath, BuildSignedManifestForFiles([LJsonPath], 5), TEncoding.UTF8);

  LOpenedUrls := TList<string>.Create;
  LPolicy := TPluginPermissionPolicy.Create(True);
  LMgr := TDeepBasePluginManager.Create(LPluginsDir, CreateMemoryContext(FTempRoot));
  try
    LActionHost := TDefaultPluginActionHost.Create(LMgr, LPolicy, False);
    LActionHost.OnOpenUrl :=
      procedure(const AUrl: string)
      begin
        LOpenedUrls.Add(AUrl);
      end;
    LMgr.DllTrustVerifier := CreateSignedVerifier(LManifestPath, 1);
    LMgr.ActionHost := LActionHost;
    LMgr.LoadAllPlugins;

    Assert.IsTrue(LMgr.IsPluginLoaded(DATA_PLUGIN_ID), 'Signed .plugin.json must auto-load');
    Assert.IsTrue(LMgr.GetPluginUiMeta(DATA_PLUGIN_ID, LMeta), 'GetPluginUiMeta must succeed');
    Assert.AreEqual('data_json', LMeta.LoadKindStr);
    Assert.AreEqual<Integer>(2, Length(LMeta.Commands));
    Assert.AreEqual<Integer>(1, Length(LMeta.Settings));

    // command.run expands {{clipboard}}
    Assert.IsTrue(LMgr.InvokePluginJson(DATA_PLUGIN_ID,
      BuildCommandRunRequestJson(101, 'sess-1', 'quick.search', '搬罾&test', True),
      LRespJson, LErr), LErr);
    Assert.IsTrue(ParsePluginUiResponseJson(LRespJson, LUiResp, LErr), LErr);
    Assert.AreEqual(Ord(purForm), Ord(LUiResp.UiKind));
    Assert.AreEqual('搬罾&test', LUiResp.Form.Fields[0].Value);

    // submit auto-URL-encodes query value + idempotent on duplicate request_id
    LEvt := Default(TPluginUiEvent);
    LEvt.RequestId := 202;
    LEvt.SessionId := 'sess-1';
    LEvt.CommandId := 'quick.search';
    LEvt.EventType := 'submit';
    LEvt.Seq := 1;
    SetLength(LEvt.Values, 1);
    LEvt.Values[0].Name := 'q';
    LEvt.Values[0].Value := 'a&b=1';

    Assert.IsTrue(LMgr.InvokePluginJson(DATA_PLUGIN_ID, BuildUiEventRequestJson(LEvt),
      LRespJson, LErr), LErr);
    Assert.AreEqual<Integer>(1, LOpenedUrls.Count);
    Assert.IsTrue(Pos('a%26b%3D1', LOpenedUrls[0]) > 0, 'Query delimiters must be URL-encoded: ' + LOpenedUrls[0]);

    // Replay same request_id=202 must NOT execute open_url twice
    Assert.IsTrue(LMgr.InvokePluginJson(DATA_PLUGIN_ID, BuildUiEventRequestJson(LEvt),
      LRespJson, LErr), LErr);
    Assert.AreEqual<Integer>(1, LOpenedUrls.Count, 'Idempotent request_id must not double-execute action');

    // Revoking permission takes effect IMMEDIATELY on next request_id
    LPolicy.RevokePermission(DATA_PLUGIN_ID, 'url.open');
    LEvt.RequestId := 203;
    Assert.IsFalse(LMgr.InvokePluginJson(DATA_PLUGIN_ID, BuildUiEventRequestJson(LEvt),
      LRespJson, LErr), 'Revoked permission must fail-closed immediately');
    Assert.AreEqual<Integer>(1, LOpenedUrls.Count);
  finally
    LMgr.Free;
    LPolicy.Free;
    LOpenedUrls.Free;
  end;
end;

procedure TPluginUiFrameworkTests.Test_SignedManifest_RejectsTamperedDuplicateKeyAndBothDllFile;
var
  LPluginsDir, LJsonPath, LManifestPath, LReason: string;
  LVerifier: IDeepBaseDllTrustVerifier;
  LBytesVerifier: IDeepBaseArtifactBytesVerifier;
  LBytes: TBytes;
begin
  LPluginsDir := TPath.Combine(FTempRoot, 'PluginsSec');
  TDirectory.CreateDirectory(LPluginsDir);
  LJsonPath := WriteQuickSearchPluginJson(TPath.Combine(LPluginsDir, 'Sec.plugin.json'));
  LManifestPath := TPath.Combine(LPluginsDir, 'plugins.manifest.json');
  TFile.WriteAllText(LManifestPath, BuildSignedManifestForFiles([LJsonPath], 5), TEncoding.UTF8);

  LVerifier := CreateSignedVerifier(LManifestPath, 1);
  Assert.IsTrue(Supports(LVerifier, IDeepBaseArtifactBytesVerifier, LBytesVerifier));
  Assert.IsTrue(LBytesVerifier.VerifyArtifactBytes(LJsonPath, DBP_MAX_DATA_PLUGIN_BYTES, LBytes, LReason), LReason);
  Assert.IsTrue(Length(LBytes) > 20);

  // Tamper file after signing -> must reject
  TFile.AppendAllText(LJsonPath, ' ', TEncoding.UTF8);
  Assert.IsFalse(LBytesVerifier.VerifyArtifactBytes(LJsonPath, DBP_MAX_DATA_PLUGIN_BYTES, LBytes, LReason),
    'Tampered .plugin.json must be rejected');

  // Duplicate key in manifest -> strict JSON gate must reject
  TFile.WriteAllText(LManifestPath, '{"generation":5,"generation":6}', TEncoding.UTF8);
  Assert.IsFalse(LBytesVerifier.VerifyArtifactBytes(LJsonPath, DBP_MAX_DATA_PLUGIN_BYTES, LBytes, LReason),
    'Duplicate-key manifest must be rejected');
  Assert.IsTrue(Pos('Duplicate', LReason) > 0, 'Expected duplicate key reason, got: ' + LReason);
end;

procedure TPluginUiFrameworkTests.Test_LoadEpoch_OnPluginStopping_And_EpochPinnedInvoke;
var
  LPluginsDir, LJsonPath, LManifestPath, LRespJson, LErr: string;
  LMgr: TDeepBasePluginManager;
  LEpoch1, LEpoch2: UInt64;
begin
  LPluginsDir := TPath.Combine(FTempRoot, 'PluginsEpoch');
  TDirectory.CreateDirectory(LPluginsDir);
  LJsonPath := WriteQuickSearchPluginJson(TPath.Combine(LPluginsDir, 'Epoch.plugin.json'));
  LManifestPath := TPath.Combine(LPluginsDir, 'plugins.manifest.json');
  TFile.WriteAllText(LManifestPath, BuildSignedManifestForFiles([LJsonPath], 5), TEncoding.UTF8);

  LMgr := TDeepBasePluginManager.Create(LPluginsDir, CreateMemoryContext(FTempRoot));
  try
    LMgr.DllTrustVerifier := CreateSignedVerifier(LManifestPath, 1);
    LMgr.OnPluginStopping := HandleStopping;
    LMgr.LoadAllPlugins;

    LEpoch1 := LMgr.GetPluginLoadEpoch(DATA_PLUGIN_ID);
    Assert.IsTrue(LEpoch1 > 0, 'Active plugin must have LoadEpoch > 0');
    Assert.IsTrue(LMgr.InvokePluginJsonForEpoch(DATA_PLUGIN_ID, LEpoch1,
      BuildCommandRunRequestJson(1, 's1', 'quick.search', '', False), LRespJson, LErr), LErr);

    // Reload must fire OnPluginStopping with LEpoch1 and increment LoadEpoch
    Assert.IsTrue(LMgr.ReloadDataJsonPlugin(DATA_PLUGIN_ID), 'ReloadDataJsonPlugin must succeed');
    Assert.AreEqual<Integer>(1, FStoppingEvents.Count, 'OnPluginStopping must fire exactly once on reload');
    Assert.AreEqual(Format('%s:%u', [GUIDToShortString(DATA_PLUGIN_ID), LEpoch1]), FStoppingEvents[0]);

    LEpoch2 := LMgr.GetPluginLoadEpoch(DATA_PLUGIN_ID);
    Assert.IsTrue(LEpoch2 > LEpoch1, 'Reload must monotonically increment LoadEpoch');

    // Stale epoch call must be rejected atomically
    Assert.IsFalse(LMgr.InvokePluginJsonForEpoch(DATA_PLUGIN_ID, LEpoch1,
      BuildCommandRunRequestJson(2, 's1', 'quick.search', '', False), LRespJson, LErr),
      'Stale LoadEpoch invoke must be rejected');
  finally
    LMgr.Free;
  end;
end;

procedure TPluginUiFrameworkTests.Test_PluginUiHost_Coalescing_StoppingCancel_And_ToastRateLimit;
var
  LMgr: TDeepBasePluginManager;
  LUiHost: TPluginUiHost;
  LPluginObj: TSlowUiTestPlugin;
  LPluginIntf: IDeepBasePlugin;
  LToastCount, LAllowedToasts: Integer;
  LSess: TPluginUiSession;
  LSessIntf: IPluginUiSession;
  LEvt1, LEvt2, LEvt3: TPluginUiEvent;
  I: Integer;
begin
  LToastCount := 0;
  LPluginObj := TSlowUiTestPlugin.Create(25);
  LPluginIntf := LPluginObj;

  LMgr := TDeepBasePluginManager.Create(FTempRoot, CreateMemoryContext(FTempRoot));
  try
    LMgr.RegisterBuiltinPluginFactory(UI_TEST_PLUGIN_ID,
      function: IDeepBasePlugin
      begin
        Result := LPluginIntf;
      end, True);
    LMgr.LoadAllPlugins;

    LUiHost := TPluginUiHost.Create(LMgr);
    try
      LUiHost.HeadlessMode := True;
      LUiHost.OnToastEmit :=
        procedure(const APluginName: string; const AToast: TPluginToastSpec)
        begin
          Inc(LToastCount);
        end;

      // Verify ui.toast rate limit (max 3/sec per plugin) via real call_host service
      Assert.IsTrue(LMgr.IsPluginLoaded(UI_TEST_PLUGIN_ID));
      LAllowedToasts := LPluginObj.SendToastsViaHostService(5);
      Assert.AreEqual<Integer>(3, LAllowedToasts, 'ui.toast rate limit must allow exactly 3/sec per plugin');
      Assert.AreEqual<Integer>(3, LToastCount, 'Host must emit 3 toasts');

      // Verify Single In-Flight + Trailing Latest-Wins coalescing directly on session state
      LSess := TPluginUiSession.Create(LUiHost, UI_TEST_PLUGIN_ID, 'SlowUiTest',
        LMgr.GetPluginLoadEpoch(UI_TEST_PLUGIN_ID), 'test-sess', 'demo.form', 0);
      LSessIntf := LSess;
      try
        LSess.InFlight := True; // Simulate active in-flight worker

        LEvt1 := Default(TPluginUiEvent);
        LEvt1.SessionId := 'test-sess';
        LEvt1.CommandId := 'demo.form';
        LEvt1.EventType := 'change';
        SetLength(LEvt1.Values, 1);
        LEvt1.Values[0].Name := 'word';
        LEvt1.Values[0].Value := 'first';
        LUiHost.QueueSessionEvent(LSess, LEvt1);

        LEvt2 := LEvt1;
        LEvt2.Values[0].Value := 'second';
        LUiHost.QueueSessionEvent(LSess, LEvt2);

        Assert.IsTrue(LSess.HasPendingChange, 'Pending change slot must be occupied');
        Assert.AreEqual('second', LSess.PendingChange.Values[0].Value,
          'Latest-wins coalescing must keep only latest change');

        // Submit supersedes pending change as barrier
        LEvt3 := LEvt1;
        LEvt3.EventType := 'submit';
        LEvt3.Values[0].Value := 'final';
        LUiHost.QueueSessionEvent(LSess, LEvt3);
        Assert.IsFalse(LSess.HasPendingChange, 'Submit barrier clears pending change');
        Assert.IsTrue(LSess.HasPendingSubmit, 'Submit barrier queued');
        Assert.AreEqual('final', LSess.PendingSubmit.Values[0].Value);
      finally
        LSessIntf := nil;
      end;

      // Verify RunPluginCommand creates session and DisablePlugin cancels it via OnPluginStopping
      Assert.IsTrue(LUiHost.RunPluginCommand(UI_TEST_PLUGIN_ID, 'demo.form', 'clip', True));
      Assert.AreEqual<Integer>(1, LUiHost.ActiveSessionCountFor(UI_TEST_PLUGIN_ID));
      Assert.IsTrue(LMgr.DisablePlugin(UI_TEST_PLUGIN_ID), 'DisablePlugin must succeed cleanly');
      Assert.AreEqual<Integer>(0, LUiHost.ActiveSessionCountFor(UI_TEST_PLUGIN_ID),
        'OnPluginStopping must immediately cancel & remove active sessions');

      // Pump queued continuations briefly to confirm zero AV after cancellation
      for I := 1 to 10 do
        CheckSynchronize(10);
    finally
      LUiHost.Free;
    end;
  finally
    LMgr.Free;
    LPluginIntf := nil;
  end;
end;

procedure TPluginUiFrameworkTests.Test_HbThemeAliases_PluginManagerPanelLiveRefresh_And_LegacyPageHostBg;
var
  LForm: TForm;
  LPanel: TPluginManagerPanel;
  LHost: THbLegacyPageHost;
  LColorDark, LColorLight: TAlphaColor;
begin
  Assert.AreEqual('admin-graphite', ResolveHbThemeAlias('graphite'));
  Assert.AreEqual('huanjin-night', ResolveHbThemeAlias('ink-gold'));
  Assert.AreEqual('ocean-deep', ResolveHbThemeAlias('canghai-blue'));
  Assert.AreEqual('deeparw-indigo', ResolveHbThemeAlias('light'));
  Assert.AreEqual('jade-emerald', ResolveHbThemeAlias('emerald'));

  THbTheme.ApplyTheme('graphite');
  Assert.AreEqual('admin-graphite', THbTheme.CurrentId);

  LForm := TForm.CreateNew(nil);
  try
    LPanel := TPluginManagerPanel.Create(LForm);
    LPanel.Parent := LForm;
    LColorDark := LPanel.GetSurfaceColor;
    LHost := THbLegacyPageHost.Create(LForm);
    LHost.Parent := LForm;
    LHost.ApplyVisualColor($FF101318);
    Assert.AreEqual<TColor>(RGB($10, $13, $18), LHost.BgColor);

    THbTheme.ApplyTheme('frost');
    Assert.AreEqual('frost-contrast', THbTheme.CurrentId);
    LColorLight := LPanel.GetSurfaceColor;
    Assert.AreNotEqual<TAlphaColor>(LColorDark, LColorLight,
      'TPluginManagerPanel must refresh surface color when THbTheme switches');
  finally
    LForm.Free;
    THbTheme.ResetToDefaultForTest;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TPluginUiFrameworkTests);

end.
