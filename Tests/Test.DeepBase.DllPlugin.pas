{ ============================================================================
  Test.DeepBase.DllPlugin - 单 EXE 静态宿主 + 外部纯 C-ABI 业务/任务 DLL 验收测试

  验证（全真实 Win64 DLL + 真实 RSA-2048 JCS 签名清单，零 ShareMem、零 -LU）：
  1. 放入已签名的外部业务 DLL + manifest -> LoadAllPlugins 自动发现并激活 -> InvokePluginJson
  2. ABI 1.2 宿主反向回调（log / 隔离配置读写 / 越权键拦截 / call_host 宿主服务调用）
  3. 验签 Fail-Closed（无验签器拒载 / 篡改 DLL 字节拒载 / 篡改签名拒载 / generation 回滚拒载）
  4. 运行期热停用（验证 Windows 文件级独占打开解除占用）+ 热启用重载
  5. ReloadDllPlugin 排空重载与 SafeGuard 崩溃熔断/恢复（内部错误熔断、输入错误不熔断）
  6. 持久化禁用的外部 DLL 重启后保持 psUnloaded 且不报 OnPluginError
  7. 外部 DLL 依赖拓扑排序（按字母排前的子插件依赖排后的父插件，自动先加载父插件 + 反向卸载保护）
  8. 外部 DLL 循环依赖检测与拒绝
  9. 路径穿越拦截
  ============================================================================ }

unit Test.DeepBase.DllPlugin;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  DeepBase.Plugin,
  DeepBase.PluginManager;

type
  [TestFixture]
  TDllPluginEndToEndTests = class
  private
    FBuildRoot: string;
    FSampleDllBuilt: string;
    FDepParentDllBuilt: string;
    FDepChildDllBuilt: string;
    FCycleADllBuilt: string;
    FCycleBDllBuilt: string;

    FConfig: TDictionary<string, string>;
    FLogs: TList<string>;
    FErrors: TList<string>;
    FLoadedOrder: TList<TGUID>;
    FStateEvents: TList<string>;

    function FindDcc64: string;
    function CompileDll(const ADprPath, AOutDir, ADcuDir: string; out AOutput: string): Boolean;
    function WriteMinimalTaskDllDpr(const ADprPath, AIdStr, AName, ADependsOnJson: string): string;
    function BuildSignedManifestJson(const ADllPaths: array of string;
      AGeneration: Int64 = 10): string;
    function CreateSignedTrustVerifier(const AManifestPath: string = '';
      AMinGen: Int64 = 1): IDeepBaseDllTrustVerifier;
    function CreateMemoryContext(const ARootDir: string): IDeepBasePluginContext;
    function CreateManager(const APluginsDir: string;
      const AVerifier: IDeepBaseDllTrustVerifier): TDeepBasePluginManager;
    function TryExclusiveOpen(const APath: string; out AErr: Cardinal): Boolean;
    function WaitUntilExclusiveUnlocked(const APath: string; AMaxWaitMs: Cardinal;
      out AErr: Cardinal): Boolean;

    procedure HandleLoaded(Sender: TObject; const Info: TPluginInfo);
    procedure HandleError(Sender: TObject; const Args: TPluginErrorEventArgs);
    procedure HandleStateChanged(Sender: TObject; const PluginID: TGUID;
      OldState, NewState: TPluginState);
  public
    [SetupFixture]
    procedure SetupFixture;
    [TearDownFixture]
    procedure TearDownFixture;
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_DropInDll_RestartAutoDiscover_And_InvokeJson;
    [Test]
    procedure Test_HostApi_LogConfigIsolation_And_CallHostService;
    [Test]
    procedure Test_SignedManifest_FailClosed_UnsignedTamperedAndRollback;
    [Test]
    procedure Test_HotDisable_UnlocksDllFile_And_HotEnable_Reloads;
    [Test]
    procedure Test_CircuitBreaker_And_ReloadDllPlugin;
    [Test]
    procedure Test_DisabledPersistedDll_RestartStaysUnloaded_NoError;
    [Test]
    procedure Test_TopologicalDiscovery_LoadsDependencyFirst_And_BlocksReverseUnload;
    [Test]
    procedure Test_DependencyCycle_DetectedAndRejected;
    [Test]
    procedure Test_PathTraversal_RejectedBeforeLoad;
    [Test]
    procedure Test_ConcurrentInvoke_ThreadSafe;
  end;

implementation

uses
  Winapi.Windows,
  System.SyncObjs,
  System.IOUtils,
  System.Hash,
  System.JSON,
  DeepBase.Crypto.JCS,
  DeepBase.Plugins.Verifier,
  Test.DeepBase.TestPaths,
  Test.DeepBase.UpdateFixtures;

const
  SAMPLE_PLUGIN_ID: TGUID = '{A1B2C3D4-E5F6-4789-ABCD-1234567890EF}';
  DEP_PARENT_ID: TGUID    = '{11111111-2222-4333-8444-555555555501}';
  DEP_CHILD_ID: TGUID     = '{11111111-2222-4333-8444-555555555502}';
  CYCLE_A_ID: TGUID       = '{11111111-2222-4333-8444-555555555511}';
  CYCLE_B_ID: TGUID       = '{11111111-2222-4333-8444-555555555512}';
  TEST_KEY_ID             = 'test-dll-key-2026';

type
  TEchoHostCallService = class(TInterfacedObject, IDeepBaseHostCallService)
  public
    CallCount: Integer;
    function HandleHostCall(const ARequest: TBytes; out AResponse: TBytes): Boolean;
  end;

function TEchoHostCallService.HandleHostCall(const ARequest: TBytes;
  out AResponse: TBytes): Boolean;
var
  LIn: string;
begin
  Inc(CallCount);
  LIn := TEncoding.UTF8.GetString(ARequest);
  AResponse := TEncoding.UTF8.GetBytes('HOST:' + UpperCase(LIn));
  Result := True;
end;

{ TDllPluginEndToEndTests }

function TDllPluginEndToEndTests.FindDcc64: string;
var
  LBds, LCandidate: string;
begin
  LBds := GetEnvironmentVariable('BDS');
  if LBds = '' then
    LBds := 'D:\Program Files (x86)\Embarcadero\Studio\37.0';
  LCandidate := TPath.Combine(LBds, 'bin\dcc64.exe');
  if FileExists(LCandidate) then
    Exit(LCandidate);
  LCandidate := TPath.Combine(LBds, 'bin64\dcc64.exe');
  if FileExists(LCandidate) then
    Exit(LCandidate);
  Result := '';
end;

function TDllPluginEndToEndTests.CompileDll(const ADprPath, AOutDir,
  ADcuDir: string; out AOutput: string): Boolean;
var
  LDcc, LCoreDir, LCmdLine, LPrebuilt: string;
  LSI: TStartupInfo;
  LPI: TProcessInformation;
  LExitCode: DWORD;
begin
  Result := False;
  AOutput := '';
  LDcc := FindDcc64;
  if LDcc = '' then
  begin
    LPrebuilt := TPath.Combine(ExtractFilePath(ParamStr(0)),
      TPath.Combine('PrebuiltDllFixtures', ChangeFileExt(ExtractFileName(ADprPath), '.dll')));
    if not FileExists(LPrebuilt) then
      LPrebuilt := TPath.Combine(ExtractFilePath(ParamStr(0)),
        TPath.Combine('Plugins\Win64\PrebuiltDllFixtures', ChangeFileExt(ExtractFileName(ADprPath), '.dll')));
    if FileExists(LPrebuilt) then
    begin
      TDirectory.CreateDirectory(AOutDir);
      TFile.Copy(LPrebuilt, TPath.Combine(AOutDir, ExtractFileName(LPrebuilt)), True);
      Exit(True);
    end;
    AOutput := 'dcc64.exe not found';
    Exit;
  end;
  TDirectory.CreateDirectory(AOutDir);
  TDirectory.CreateDirectory(ADcuDir);
  LCoreDir := TTestPaths.RepoPath('Core');

  LCmdLine := Format('"%s" -B -Q "-U%s" "-NU%s" "-E%s" "%s"',
    [LDcc, LCoreDir, ADcuDir, AOutDir, ADprPath]);

  FillChar(LSI, SizeOf(LSI), 0);
  LSI.cb := SizeOf(LSI);
  LSI.dwFlags := STARTF_USESHOWWINDOW;
  LSI.wShowWindow := SW_HIDE;
  FillChar(LPI, SizeOf(LPI), 0);

  UniqueString(LCmdLine);
  if not CreateProcess(nil, PChar(LCmdLine), nil, nil, False,
    CREATE_NO_WINDOW, nil, PChar(TTestPaths.RepoRoot), LSI, LPI) then
  begin
    AOutput := 'CreateProcess failed: ' + IntToStr(GetLastError);
    Exit;
  end;
  try
    if WaitForSingleObject(LPI.hProcess, 60000) <> WAIT_OBJECT_0 then
    begin
      TerminateProcess(LPI.hProcess, 1);
      AOutput := 'dcc64 timed out';
      Exit;
    end;
    LExitCode := 1;
    GetExitCodeProcess(LPI.hProcess, LExitCode);
    Result := (LExitCode = 0);
    if not Result then
      AOutput := Format('dcc64 exit=%d cmd=%s', [LExitCode, LCmdLine]);
  finally
    CloseHandle(LPI.hThread);
    CloseHandle(LPI.hProcess);
  end;
end;

function TDllPluginEndToEndTests.WriteMinimalTaskDllDpr(const ADprPath, AIdStr,
  AName, ADependsOnJson: string): string;
var
  LSrc: string;
begin
  LSrc :=
    'library ' + AName + ';' + sLineBreak +
    'uses System.SysUtils, DeepBase.Plugins.CAbi;' + sLineBreak +
    'function WriteUtf8(const S: string; AOut: Pdbp_out_buffer): Int32;' + sLineBreak +
    'var B: TBytes;' + sLineBreak +
    'begin' + sLineBreak +
    '  if AOut = nil then Exit(DBP_ERR_INVALID_INPUT);' + sLineBreak +
    '  B := TEncoding.UTF8.GetBytes(S);' + sLineBreak +
    '  if Length(B) = 0 then Exit(0);' + sLineBreak +
    '  if (AOut^.data = nil) or (AOut^.capacity < UInt32(Length(B))) then Exit(Length(B));' + sLineBreak +
    '  Move(B[0], AOut^.data^, Length(B));' + sLineBreak +
    '  Result := Length(B);' + sLineBreak +
    'end;' + sLineBreak +
    'function dbp_get_abi: dbp_abi_info; stdcall;' + sLineBreak +
    'begin Result.major := 1; Result.minor := 1; end;' + sLineBreak +
    'function dbp_create(const C: Pdbp_buffer): dbp_plugin_handle; stdcall;' + sLineBreak +
    'begin Result := Pointer(1); end;' + sLineBreak +
    'procedure dbp_destroy(H: dbp_plugin_handle); stdcall;' + sLineBreak +
    'begin end;' + sLineBreak +
    'function dbp_initialize(H: dbp_plugin_handle; const C: Pdbp_buffer): Int32; stdcall;' + sLineBreak +
    'begin Result := DBP_OK; end;' + sLineBreak +
    'function dbp_shutdown(H: dbp_plugin_handle): Int32; stdcall;' + sLineBreak +
    'begin Result := DBP_OK; end;' + sLineBreak +
    'function dbp_reload_config(H: dbp_plugin_handle; const C: Pdbp_buffer): Int32; stdcall;' + sLineBreak +
    'begin Result := DBP_OK; end;' + sLineBreak +
    'function dbp_get_metadata(H: dbp_plugin_handle; AOut: Pdbp_out_buffer): Int32; stdcall;' + sLineBreak +
    'begin' + sLineBreak +
    '  Result := WriteUtf8(''{"id":"' + AIdStr + '","name":"' + AName +
    '","version":"1.0.0","depends_on":' + ADependsOnJson + '}'', AOut);' + sLineBreak +
    'end;' + sLineBreak +
    'function dbp_get_health(H: dbp_plugin_handle; AOut: Pdbp_health_info): Int32; stdcall;' + sLineBreak +
    'begin if AOut <> nil then begin FillChar(AOut^, SizeOf(dbp_health_info), 0); AOut^.is_healthy := 1; end; Result := DBP_OK; end;' + sLineBreak +
    'function dbp_get_last_error(H: dbp_plugin_handle; AOut: Pdbp_out_buffer): Int32; stdcall;' + sLineBreak +
    'begin Result := 0; end;' + sLineBreak +
    'procedure dbp_free_buffer(P: Pointer); stdcall;' + sLineBreak +
    'begin end;' + sLineBreak +
    'function dbp_invoke(H: dbp_plugin_handle; const Req: Pdbp_buffer; AOut: Pdbp_out_buffer): Int32; stdcall;' + sLineBreak +
    'begin Result := WriteUtf8(''{"plugin":"' + AName + '"}'', AOut); end;' + sLineBreak +
    'exports dbp_get_abi, dbp_create, dbp_destroy, dbp_initialize, dbp_shutdown, ' +
    'dbp_reload_config, dbp_get_metadata, dbp_get_health, dbp_get_last_error, ' +
    'dbp_free_buffer, dbp_invoke;' + sLineBreak +
    'begin end.' + sLineBreak;
  TFile.WriteAllText(ADprPath, LSrc, TEncoding.UTF8);
  Result := ADprPath;
end;

function TDllPluginEndToEndTests.BuildSignedManifestJson(
  const ADllPaths: array of string; AGeneration: Int64): string;
var
  LRoot, LAbi, LPluginsObj, LItemObj: TJSONObject;
  LDllPath, LDllName, LHash, LCanonical, LSig: string;
begin
  LRoot := TJSONObject.Create;
  try
    LRoot.AddPair('artifact_id', 'deepbase-task-plugins');
    LRoot.AddPair('artifact_type', 'dll_plugins');
    LRoot.AddPair('version', '1.0.0');
    LRoot.AddPair('schema_version', TJSONNumber.Create(1));
    LAbi := TJSONObject.Create;
    LAbi.AddPair('major', TJSONNumber.Create(1));
    LAbi.AddPair('minor', TJSONNumber.Create(2));
    LRoot.AddPair('abi', LAbi);
    LRoot.AddPair('algorithm', 'rsa-sha256');
    LRoot.AddPair('signing_key_id', TEST_KEY_ID);
    LRoot.AddPair('generation', TJSONNumber.Create(AGeneration));
    LRoot.AddPair('issued_at', '2026-01-01T00:00:00Z');
    LRoot.AddPair('expires_at', '2030-12-31T23:59:59Z');

    LPluginsObj := TJSONObject.Create;
    for LDllPath in ADllPaths do
    begin
      LDllName := ExtractFileName(LDllPath);
      LHash := LowerCase(THashSHA2.GetHashStringFromFile(LDllPath));
      LItemObj := TJSONObject.Create;
      LItemObj.AddPair('dll', LDllName);
      LItemObj.AddPair('sha256', LHash);
      LPluginsObj.AddPair(LDllName, LItemObj);
    end;
    LRoot.AddPair('plugins', LPluginsObj);

    LCanonical := TJsonCanonicalizer.Canonicalize(LRoot);
    LSig := TestRSASign(LCanonical);
    Assert.IsNotEmpty(LSig, 'TestRSASign must produce RSA-SHA256 signature');
    LRoot.AddPair('signature', LSig);
    Result := LRoot.ToJSON;
  finally
    LRoot.Free;
  end;
end;

function TDllPluginEndToEndTests.CreateSignedTrustVerifier(
  const AManifestPath: string; AMinGen: Int64): IDeepBaseDllTrustVerifier;
var
  LV: TSignedManifestDllTrustVerifier;
begin
  LV := TSignedManifestDllTrustVerifier.Create(AManifestPath, AMinGen);
  LV.AddTrustedKey(TEST_KEY_ID, TEST_PUBLIC_KEY_PEM);
  Result := LV;
end;

function TDllPluginEndToEndTests.CreateMemoryContext(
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
      FLogs.Add(Format('[%d]%s', [Level, Msg]));
    end,
    ARootDir);
end;

function TDllPluginEndToEndTests.CreateManager(const APluginsDir: string;
  const AVerifier: IDeepBaseDllTrustVerifier): TDeepBasePluginManager;
begin
  TDirectory.CreateDirectory(APluginsDir);
  Result := TDeepBasePluginManager.Create(APluginsDir, CreateMemoryContext(APluginsDir));
  Result.DllTrustVerifier := AVerifier;
  Result.OnPluginLoaded := HandleLoaded;
  Result.OnPluginError := HandleError;
  Result.OnPluginStateChanged := HandleStateChanged;
end;

function TDllPluginEndToEndTests.TryExclusiveOpen(const APath: string;
  out AErr: Cardinal): Boolean;
var
  LH: THandle;
begin
  AErr := 0;
  LH := CreateFile(PChar(APath), GENERIC_READ or GENERIC_WRITE, 0, nil,
    OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
  if LH <> INVALID_HANDLE_VALUE then
  begin
    CloseHandle(LH);
    Result := True;
  end
  else
  begin
    AErr := GetLastError;
    Result := False;
  end;
end;

function TDllPluginEndToEndTests.WaitUntilExclusiveUnlocked(const APath: string;
  AMaxWaitMs: Cardinal; out AErr: Cardinal): Boolean;
var
  LStartTick: UInt64;
begin
  LStartTick := GetTickCount64;
  Result := TryExclusiveOpen(APath, AErr);
  while (not Result) and (AErr = ERROR_SHARING_VIOLATION) and
        (GetTickCount64 - LStartTick < AMaxWaitMs) do
  begin
    Sleep(25);
    Result := TryExclusiveOpen(APath, AErr);
  end;
end;

procedure TDllPluginEndToEndTests.HandleLoaded(Sender: TObject;
  const Info: TPluginInfo);
begin
  FLoadedOrder.Add(Info.ID);
end;

procedure TDllPluginEndToEndTests.HandleError(Sender: TObject;
  const Args: TPluginErrorEventArgs);
begin
  FErrors.Add(Args.ErrorMessage);
end;

procedure TDllPluginEndToEndTests.HandleStateChanged(Sender: TObject;
  const PluginID: TGUID; OldState, NewState: TPluginState);
begin
  FStateEvents.Add(Format('%s:%d->%d',
    [GUIDToString(PluginID), Ord(OldState), Ord(NewState)]));
end;

procedure TDllPluginEndToEndTests.SetupFixture;
var
  LDcuDir, LBinDir, LSrcDir, LOut: string;
  LSampleDpr, LParentDpr, LChildDpr, LCycADpr, LCycBDpr: string;
begin
  FBuildRoot := TPath.Combine(TPath.GetTempPath,
    'DeepBaseDllPluginTest_' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  LBinDir := TPath.Combine(FBuildRoot, 'bin');
  LDcuDir := TPath.Combine(FBuildRoot, 'dcu');
  LSrcDir := TPath.Combine(FBuildRoot, 'src');
  TDirectory.CreateDirectory(LBinDir);
  TDirectory.CreateDirectory(LDcuDir);
  TDirectory.CreateDirectory(LSrcDir);

  LSampleDpr := TTestPaths.RepoPath('Examples\PluginExample\SampleTaskDll.dpr');
  Assert.IsTrue(CompileDll(LSampleDpr, LBinDir, LDcuDir, LOut),
    'Compile SampleTaskDll.dpr failed: ' + LOut);
  FSampleDllBuilt := TPath.Combine(LBinDir, 'SampleTaskDll.dll');
  Assert.IsTrue(FileExists(FSampleDllBuilt), 'SampleTaskDll.dll missing');

  LParentDpr := WriteMinimalTaskDllDpr(
    TPath.Combine(LSrcDir, 'zzz_parent.dpr'),
    GUIDToString(DEP_PARENT_ID), 'zzz_parent', '[]');
  Assert.IsTrue(CompileDll(LParentDpr, LBinDir, LDcuDir, LOut),
    'Compile zzz_parent failed: ' + LOut);
  FDepParentDllBuilt := TPath.Combine(LBinDir, 'zzz_parent.dll');

  LChildDpr := WriteMinimalTaskDllDpr(
    TPath.Combine(LSrcDir, 'aaa_child.dpr'),
    GUIDToString(DEP_CHILD_ID), 'aaa_child',
    '["' + GUIDToString(DEP_PARENT_ID) + '"]');
  Assert.IsTrue(CompileDll(LChildDpr, LBinDir, LDcuDir, LOut),
    'Compile aaa_child failed: ' + LOut);
  FDepChildDllBuilt := TPath.Combine(LBinDir, 'aaa_child.dll');

  LCycADpr := WriteMinimalTaskDllDpr(
    TPath.Combine(LSrcDir, 'cyc_a.dpr'),
    GUIDToString(CYCLE_A_ID), 'cyc_a',
    '["' + GUIDToString(CYCLE_B_ID) + '"]');
  Assert.IsTrue(CompileDll(LCycADpr, LBinDir, LDcuDir, LOut),
    'Compile cyc_a failed: ' + LOut);
  FCycleADllBuilt := TPath.Combine(LBinDir, 'cyc_a.dll');

  LCycBDpr := WriteMinimalTaskDllDpr(
    TPath.Combine(LSrcDir, 'cyc_b.dpr'),
    GUIDToString(CYCLE_B_ID), 'cyc_b',
    '["' + GUIDToString(CYCLE_A_ID) + '"]');
  Assert.IsTrue(CompileDll(LCycBDpr, LBinDir, LDcuDir, LOut),
    'Compile cyc_b failed: ' + LOut);
  FCycleBDllBuilt := TPath.Combine(LBinDir, 'cyc_b.dll');
end;

procedure TDllPluginEndToEndTests.TearDownFixture;
begin
  if (FBuildRoot <> '') and TDirectory.Exists(FBuildRoot) then
    try
      TDirectory.Delete(FBuildRoot, True);
    except
    end;
end;

procedure TDllPluginEndToEndTests.Setup;
begin
  FConfig := TDictionary<string, string>.Create;
  FLogs := TList<string>.Create;
  FErrors := TList<string>.Create;
  FLoadedOrder := TList<TGUID>.Create;
  FStateEvents := TList<string>.Create;
end;

procedure TDllPluginEndToEndTests.TearDown;
begin
  FreeAndNil(FStateEvents);
  FreeAndNil(FLoadedOrder);
  FreeAndNil(FErrors);
  FreeAndNil(FLogs);
  FreeAndNil(FConfig);
end;

procedure TDllPluginEndToEndTests.Test_DropInDll_RestartAutoDiscover_And_InvokeJson;
var
  LDir, LDllDest, LResp, LErr: string;
  LMgr: TDeepBasePluginManager;
  LAll: TArray<TPluginDescriptor>;
  LObj: TJSONValue;
  LCalls: Int64;
begin
  LDir := TPath.Combine(FBuildRoot, 'case_discover');
  TDirectory.CreateDirectory(LDir);
  LDllDest := TPath.Combine(LDir, 'SampleTaskDll.dll');
  TFile.Copy(FSampleDllBuilt, LDllDest, True);
  TFile.WriteAllText(TPath.Combine(LDir, 'plugins.manifest.json'),
    BuildSignedManifestJson([LDllDest], 10), TEncoding.UTF8);

  LMgr := CreateManager(LDir, CreateSignedTrustVerifier);
  try
    LMgr.LoadAllPlugins;
    Assert.AreEqual(0, Integer(FErrors.Count), 'No errors expected: ' + string.Join('; ', FErrors.ToArray));
    Assert.IsTrue(LMgr.IsPluginLoaded(SAMPLE_PLUGIN_ID), 'SampleTaskDll should auto-load');

    LAll := LMgr.GetAllPlugins;
    Assert.AreEqual(1, Integer(Length(LAll)));
    Assert.AreEqual(Ord(plkExternalDll), Ord(LAll[0].LoadKind));
    Assert.AreEqual(Ord(psActive), Ord(LAll[0].State));
    Assert.IsTrue(LAll[0].Enabled);

    Assert.IsTrue(LMgr.InvokePluginJson(SAMPLE_PLUGIN_ID, '{"action":"ping"}', LResp, LErr),
      'Invoke 1 failed: ' + LErr);
    LObj := TJSONObject.ParseJSONValue(LResp);
    try
      Assert.IsNotNull(LObj);
      Assert.IsTrue(TJSONObject(LObj).TryGetValue<Int64>('calls', LCalls));
      Assert.AreEqual(Int64(1), LCalls, 'Two-phase invoke must execute action exactly once');
    finally
      LObj.Free;
    end;

    Assert.IsTrue(LMgr.InvokePluginJson(SAMPLE_PLUGIN_ID, '{"action":"ping"}', LResp, LErr),
      'Invoke 2 failed: ' + LErr);
    LObj := TJSONObject.ParseJSONValue(LResp);
    try
      Assert.IsTrue(TJSONObject(LObj).TryGetValue<Int64>('calls', LCalls));
      Assert.AreEqual(Int64(2), LCalls);
    finally
      LObj.Free;
    end;
  finally
    LMgr.Free;
  end;
end;

procedure TDllPluginEndToEndTests.Test_HostApi_LogConfigIsolation_And_CallHostService;
var
  LDir, LDllDest, LResp, LErr, LStoredVal: string;
  LMgr: TDeepBasePluginManager;
  LHostSvc: TEchoHostCallService;
  LSvcIntf: IInterface;
  LObj: TJSONValue;
  LCode: Integer;
  LOk: Boolean;
begin
  LDir := TPath.Combine(FBuildRoot, 'case_hostapi');
  TDirectory.CreateDirectory(LDir);
  LDllDest := TPath.Combine(LDir, 'SampleTaskDll.dll');
  TFile.Copy(FSampleDllBuilt, LDllDest, True);
  TFile.WriteAllText(TPath.Combine(LDir, 'plugins.manifest.json'),
    BuildSignedManifestJson([LDllDest], 10), TEncoding.UTF8);

  LHostSvc := TEchoHostCallService.Create;
  LSvcIntf := LHostSvc;

  LMgr := CreateManager(LDir, CreateSignedTrustVerifier);
  try
    LMgr.RegisterHostService('task.echo_svc', LSvcIntf);
    LMgr.LoadAllPlugins;
    Assert.IsTrue(LMgr.IsPluginLoaded(SAMPLE_PLUGIN_ID));

    // 1. Scoped config write + read + host log
    Assert.IsTrue(LMgr.InvokePluginJson(SAMPLE_PLUGIN_ID,
      '{"action":"config_roundtrip","key":"interval_ms","value":"2500"}', LResp, LErr),
      'config_roundtrip failed: ' + LErr);
    LObj := TJSONObject.ParseJSONValue(LResp);
    try
      Assert.IsTrue(TJSONObject(LObj).TryGetValue<Boolean>('ok', LOk) and LOk);
      Assert.IsTrue(TJSONObject(LObj).TryGetValue<string>('stored', LStoredVal));
      Assert.AreEqual('2500', LStoredVal);
    finally
      LObj.Free;
    end;
    Assert.IsTrue(FLogs.Count >= 2, 'Plugin initialize + invoke logs must reach host');

    // 2. Cross-plugin / .Enabled write must be rejected with DBP_ERR_INVALID_INPUT (-4)
    Assert.IsTrue(LMgr.InvokePluginJson(SAMPLE_PLUGIN_ID,
      '{"action":"config_roundtrip","key":"Plugin.{00000000-0000-0000-0000-000000000001}.Secret","value":"hack"}',
      LResp, LErr));
    LObj := TJSONObject.ParseJSONValue(LResp);
    try
      Assert.IsTrue(TJSONObject(LObj).TryGetValue<Boolean>('ok', LOk) and (not LOk));
      Assert.IsTrue(TJSONObject(LObj).TryGetValue<Integer>('code', LCode));
      Assert.AreEqual(-4, LCode);
    finally
      LObj.Free;
    end;

    // 2b. Cross-plugin & host-level unscoped config READ must NOT leak secrets (P1-2)
    FConfig.AddOrSetValue('Database.ConnectionString', 'HostSecretConnStr');
    FConfig.AddOrSetValue('Plugin.{00000000-0000-0000-0000-000000000001}.Token', 'OtherPluginSecret');
    Assert.IsTrue(LMgr.InvokePluginJson(SAMPLE_PLUGIN_ID,
      '{"action":"config_read","key":"Database.ConnectionString"}', LResp, LErr));
    LObj := TJSONObject.ParseJSONValue(LResp);
    try
      Assert.IsTrue(TJSONObject(LObj).TryGetValue<string>('value', LStoredVal));
      Assert.AreEqual('', LStoredVal, 'External DLL must never read unscoped host config');
    finally
      LObj.Free;
    end;
    Assert.IsTrue(LMgr.InvokePluginJson(SAMPLE_PLUGIN_ID,
      '{"action":"config_read","key":"Plugin.{00000000-0000-0000-0000-000000000001}.Token"}',
      LResp, LErr));
    LObj := TJSONObject.ParseJSONValue(LResp);
    try
      Assert.IsTrue(TJSONObject(LObj).TryGetValue<Boolean>('ok', LOk) and (not LOk));
      Assert.IsTrue(TJSONObject(LObj).TryGetValue<Integer>('code', LCode));
      Assert.AreEqual(-4, LCode, 'Cross-plugin config read must be rejected');
    finally
      LObj.Free;
    end;

    // 3. Reverse host service call
    Assert.IsTrue(LMgr.InvokePluginJson(SAMPLE_PLUGIN_ID,
      '{"action":"call_host","service":"task.echo_svc","payload":"hello"}', LResp, LErr));
    LObj := TJSONObject.ParseJSONValue(LResp);
    try
      Assert.IsTrue(TJSONObject(LObj).TryGetValue<Boolean>('ok', LOk) and LOk);
      Assert.IsTrue(TJSONObject(LObj).TryGetValue<string>('host_resp', LStoredVal));
      Assert.AreEqual('HOST:HELLO', LStoredVal);
    finally
      LObj.Free;
    end;
    Assert.AreEqual(1, LHostSvc.CallCount, 'Host service must be called once');
  finally
    LMgr.Free;
    LSvcIntf := nil;
  end;
end;

procedure TDllPluginEndToEndTests.Test_SignedManifest_FailClosed_UnsignedTamperedAndRollback;
var
  LDir, LDllDest, LManifestPath, LJson: string;
  LMgr: TDeepBasePluginManager;
  LBytes: TBytes;
begin
  LDir := TPath.Combine(FBuildRoot, 'case_trust');
  TDirectory.CreateDirectory(LDir);
  LDllDest := TPath.Combine(LDir, 'SampleTaskDll.dll');
  LManifestPath := TPath.Combine(LDir, 'plugins.manifest.json');
  TFile.Copy(FSampleDllBuilt, LDllDest, True);

  // 1. No verifier & unsigned DLL -> Fail-Closed
  LMgr := CreateManager(LDir, nil);
  try
    LMgr.LoadAllPlugins;
    Assert.IsFalse(LMgr.IsPluginLoaded(SAMPLE_PLUGIN_ID));
    Assert.IsTrue(FErrors.Count > 0);
  finally
    LMgr.Free;
  end;

  // 2. Generation rollback (manifest gen=5 < MinGen=10) -> Fail-Closed
  FErrors.Clear;
  TFile.WriteAllText(LManifestPath, BuildSignedManifestJson([LDllDest], 5), TEncoding.UTF8);
  LMgr := CreateManager(LDir, CreateSignedTrustVerifier('', 10));
  try
    LMgr.LoadAllPlugins;
    Assert.IsFalse(LMgr.IsPluginLoaded(SAMPLE_PLUGIN_ID));
    Assert.IsTrue(FErrors.Count > 0);
  finally
    LMgr.Free;
  end;

  // 3. Tampered signature -> Fail-Closed
  FErrors.Clear;
  LJson := BuildSignedManifestJson([LDllDest], 12);
  LJson := StringReplace(LJson, '"generation":12', '"generation":13', []);
  TFile.WriteAllText(LManifestPath, LJson, TEncoding.UTF8);
  LMgr := CreateManager(LDir, CreateSignedTrustVerifier('', 1));
  try
    LMgr.LoadAllPlugins;
    Assert.IsFalse(LMgr.IsPluginLoaded(SAMPLE_PLUGIN_ID));
    Assert.IsTrue(FErrors.Count > 0);
  finally
    LMgr.Free;
  end;

  // 4. Valid manifest, then tamper 1 byte of DLL -> SHA-256 mismatch Fail-Closed
  FErrors.Clear;
  TFile.WriteAllText(LManifestPath, BuildSignedManifestJson([LDllDest], 12), TEncoding.UTF8);
  LBytes := TFile.ReadAllBytes(LDllDest);
  LBytes[High(LBytes)] := LBytes[High(LBytes)] xor $FF;
  TFile.WriteAllBytes(LDllDest, LBytes);
  LMgr := CreateManager(LDir, CreateSignedTrustVerifier('', 1));
  try
    LMgr.LoadAllPlugins;
    Assert.IsFalse(LMgr.IsPluginLoaded(SAMPLE_PLUGIN_ID));
    Assert.IsTrue(FErrors.Count > 0);
  finally
    LMgr.Free;
  end;
end;

procedure TDllPluginEndToEndTests.Test_HotDisable_UnlocksDllFile_And_HotEnable_Reloads;
var
  LDir, LDllDest, LResp, LErr: string;
  LMgr: TDeepBasePluginManager;
  LOsErr: Cardinal;
  LObj: TJSONValue;
  LCalls: Int64;
begin
  LDir := TPath.Combine(FBuildRoot, 'case_hottoggle');
  TDirectory.CreateDirectory(LDir);
  LDllDest := TPath.Combine(LDir, 'SampleTaskDll.dll');
  TFile.Copy(FSampleDllBuilt, LDllDest, True);
  TFile.WriteAllText(TPath.Combine(LDir, 'plugins.manifest.json'),
    BuildSignedManifestJson([LDllDest], 10), TEncoding.UTF8);

  LMgr := CreateManager(LDir, CreateSignedTrustVerifier);
  try
    LMgr.LoadAllPlugins;
    Assert.IsTrue(LMgr.IsPluginLoaded(SAMPLE_PLUGIN_ID));
    // Negative control: while loaded, exclusive open MUST fail.
    Assert.IsFalse(TryExclusiveOpen(LDllDest, LOsErr),
      'Loaded DLL must hold OS file lock');

    Assert.IsTrue(LMgr.InvokePluginJson(SAMPLE_PLUGIN_ID, '{"action":"ping"}', LResp, LErr));

    // Hot disable -> FreeLibrary must release OS file lock!
    Assert.IsTrue(LMgr.DisablePlugin(SAMPLE_PLUGIN_ID));
    Assert.AreEqual(Ord(psUnloaded), Ord(LMgr.GetPluginState(SAMPLE_PLUGIN_ID)));
    Assert.IsFalse(LMgr.IsPluginLoaded(SAMPLE_PLUGIN_ID));
    Assert.IsTrue(TryExclusiveOpen(LDllDest, LOsErr),
      Format('Disabled DLL must be unlocked on disk (Win32 err=%d)', [LOsErr]));

    // Hot enable -> reloads fresh DLL instance from disk!
    Assert.IsTrue(LMgr.EnablePlugin(SAMPLE_PLUGIN_ID));
    Assert.IsTrue(LMgr.IsPluginLoaded(SAMPLE_PLUGIN_ID));
    Assert.IsTrue(LMgr.InvokePluginJson(SAMPLE_PLUGIN_ID, '{"action":"ping"}', LResp, LErr));
    LObj := TJSONObject.ParseJSONValue(LResp);
    try
      Assert.IsTrue(TJSONObject(LObj).TryGetValue<Int64>('calls', LCalls));
      Assert.AreEqual(Int64(1), LCalls, 'Reloaded DLL must have fresh instance call count=1');
    finally
      LObj.Free;
    end;
  finally
    LMgr.Free;
  end;
end;

procedure TDllPluginEndToEndTests.Test_CircuitBreaker_And_ReloadDllPlugin;
var
  LDir, LDllDest, LResp, LErr: string;
  LMgr: TDeepBasePluginManager;
begin
  LDir := TPath.Combine(FBuildRoot, 'case_cb');
  TDirectory.CreateDirectory(LDir);
  LDllDest := TPath.Combine(LDir, 'SampleTaskDll.dll');
  TFile.Copy(FSampleDllBuilt, LDllDest, True);
  TFile.WriteAllText(TPath.Combine(LDir, 'plugins.manifest.json'),
    BuildSignedManifestJson([LDllDest], 10), TEncoding.UTF8);

  LMgr := CreateManager(LDir, CreateSignedTrustVerifier);
  try
    LMgr.SafeGuard.MaxCrashBeforeDisable := 2;
    LMgr.LoadAllPlugins;
    Assert.IsTrue(LMgr.IsPluginLoaded(SAMPLE_PLUGIN_ID));

    // Caller invalid input (-4) must NOT trip circuit breaker
    Assert.IsFalse(LMgr.InvokePluginJson(SAMPLE_PLUGIN_ID, '{"action":"fail_invalid"}', LResp, LErr));
    Assert.IsFalse(LMgr.InvokePluginJson(SAMPLE_PLUGIN_ID, '{"action":"fail_invalid"}', LResp, LErr));
    Assert.IsFalse(LMgr.InvokePluginJson(SAMPLE_PLUGIN_ID, '{"action":"fail_invalid"}', LResp, LErr));
    Assert.IsTrue(LMgr.InvokePluginJson(SAMPLE_PLUGIN_ID, '{"action":"ping"}', LResp, LErr),
      'Invalid input errors must not open circuit breaker');

    // Internal errors (-5) x2 -> trip circuit breaker
    Assert.IsFalse(LMgr.InvokePluginJson(SAMPLE_PLUGIN_ID, '{"action":"fail_internal"}', LResp, LErr));
    Assert.IsFalse(LMgr.InvokePluginJson(SAMPLE_PLUGIN_ID, '{"action":"fail_internal"}', LResp, LErr));
    Assert.IsFalse(LMgr.InvokePluginJson(SAMPLE_PLUGIN_ID, '{"action":"ping"}', LResp, LErr),
      'Circuit breaker must block calls after MaxCrashBeforeDisable internal failures');
    Assert.IsTrue(Pos('circuit breaker', LowerCase(LErr)) > 0);

    // ReloadDllPlugin -> resets circuit breaker & reloads cleanly
    Assert.IsTrue(LMgr.ReloadDllPlugin(SAMPLE_PLUGIN_ID));
    Assert.IsTrue(LMgr.InvokePluginJson(SAMPLE_PLUGIN_ID, '{"action":"ping"}', LResp, LErr),
      'ReloadDllPlugin must restore healthy invocation');
  finally
    LMgr.Free;
  end;
end;

procedure TDllPluginEndToEndTests.Test_DisabledPersistedDll_RestartStaysUnloaded_NoError;
var
  LDir, LDllDest: string;
  LMgr: TDeepBasePluginManager;
  LAll: TArray<TPluginDescriptor>;
  LOsErr: Cardinal;
begin
  LDir := TPath.Combine(FBuildRoot, 'case_persist_disabled');
  TDirectory.CreateDirectory(LDir);
  LDllDest := TPath.Combine(LDir, 'SampleTaskDll.dll');
  TFile.Copy(FSampleDllBuilt, LDllDest, True);
  TFile.WriteAllText(TPath.Combine(LDir, 'plugins.manifest.json'),
    BuildSignedManifestJson([LDllDest], 10), TEncoding.UTF8);

  // Run 1: load and disable
  LMgr := CreateManager(LDir, CreateSignedTrustVerifier);
  try
    LMgr.LoadAllPlugins;
    Assert.IsTrue(LMgr.DisablePlugin(SAMPLE_PLUGIN_ID));
  finally
    LMgr.Free;
  end;

  // Run 2: simulated restart with same persisted config
  FErrors.Clear;
  LMgr := CreateManager(LDir, CreateSignedTrustVerifier);
  try
    LMgr.LoadAllPlugins;
    Assert.AreEqual(0, Integer(FErrors.Count), 'Disabled DLL on restart must not fire OnPluginError');
    Assert.IsFalse(LMgr.IsPluginLoaded(SAMPLE_PLUGIN_ID));
    LAll := LMgr.GetAllPlugins;
    Assert.AreEqual(1, Integer(Length(LAll)));
    Assert.AreEqual(Ord(plkExternalDll), Ord(LAll[0].LoadKind));
    Assert.AreEqual(Ord(psUnloaded), Ord(LAll[0].State));
    Assert.IsFalse(LAll[0].Enabled);
    Assert.IsTrue(TryExclusiveOpen(LDllDest, LOsErr),
      'Disabled DLL must not stay mapped after discovery');
  finally
    LMgr.Free;
  end;
end;

procedure TDllPluginEndToEndTests.Test_TopologicalDiscovery_LoadsDependencyFirst_And_BlocksReverseUnload;
var
  LDir, LParentDest, LChildDest: string;
  LMgr: TDeepBasePluginManager;
  LRaised: Boolean;
begin
  LDir := TPath.Combine(FBuildRoot, 'case_topo');
  TDirectory.CreateDirectory(LDir);
  // Child filename sorts alphabetically BEFORE parent filename!
  LChildDest := TPath.Combine(LDir, 'aaa_child.dll');
  LParentDest := TPath.Combine(LDir, 'zzz_parent.dll');
  TFile.Copy(FDepChildDllBuilt, LChildDest, True);
  TFile.Copy(FDepParentDllBuilt, LParentDest, True);
  TFile.WriteAllText(TPath.Combine(LDir, 'plugins.manifest.json'),
    BuildSignedManifestJson([LChildDest, LParentDest], 10), TEncoding.UTF8);

  LMgr := CreateManager(LDir, CreateSignedTrustVerifier);
  try
    LMgr.LoadAllPlugins;
    Assert.AreEqual(0, Integer(FErrors.Count), 'Topological load errors: ' + string.Join('; ', FErrors.ToArray));
    Assert.IsTrue(LMgr.IsPluginLoaded(DEP_PARENT_ID), 'Parent DLL must be loaded');
    Assert.IsTrue(LMgr.IsPluginLoaded(DEP_CHILD_ID), 'Child DLL must be loaded');
    Assert.AreEqual(2, Integer(FLoadedOrder.Count));
    Assert.AreEqual(GUIDToString(DEP_PARENT_ID), GUIDToString(FLoadedOrder[0]),
      'Parent dependency must activate strictly before child');
    Assert.AreEqual(GUIDToString(DEP_CHILD_ID), GUIDToString(FLoadedOrder[1]));

    LRaised := False;
    try
      LMgr.UnloadPlugin(DEP_PARENT_ID);
    except
      on EPluginInUse do
        LRaised := True;
    end;
    Assert.IsTrue(LRaised, 'Unloading parent while child DLL is active must raise EPluginInUse');
  finally
    LMgr.Free;
  end;
end;

procedure TDllPluginEndToEndTests.Test_DependencyCycle_DetectedAndRejected;
var
  LDir, LA, LB: string;
  LMgr: TDeepBasePluginManager;
  LOsErr: Cardinal;
begin
  LDir := TPath.Combine(FBuildRoot, 'case_cycle');
  TDirectory.CreateDirectory(LDir);
  LA := TPath.Combine(LDir, 'cyc_a.dll');
  LB := TPath.Combine(LDir, 'cyc_b.dll');
  TFile.Copy(FCycleADllBuilt, LA, True);
  TFile.Copy(FCycleBDllBuilt, LB, True);
  TFile.WriteAllText(TPath.Combine(LDir, 'plugins.manifest.json'),
    BuildSignedManifestJson([LA, LB], 10), TEncoding.UTF8);

  LMgr := CreateManager(LDir, CreateSignedTrustVerifier);
  try
    LMgr.LoadAllPlugins;
    Assert.IsFalse(LMgr.IsPluginLoaded(CYCLE_A_ID));
    Assert.IsFalse(LMgr.IsPluginLoaded(CYCLE_B_ID));
    Assert.IsTrue(FErrors.Count >= 2, 'Cycle errors must be reported');
    Assert.AreEqual(NativeUInt(0), NativeUInt(GetModuleHandle(PChar(LA))),
      'Rejected cyclic DLL A must be unloaded in-process');
    Assert.AreEqual(NativeUInt(0), NativeUInt(GetModuleHandle(PChar(LB))),
      'Rejected cyclic DLL B must be unloaded in-process');
    Assert.IsTrue(WaitUntilExclusiveUnlocked(LA, 2000, LOsErr),
      Format('Rejected cyclic DLL A must not remain locked on disk (Win32 err=%d)', [LOsErr]));
    Assert.IsTrue(WaitUntilExclusiveUnlocked(LB, 2000, LOsErr),
      Format('Rejected cyclic DLL B must not remain locked on disk (Win32 err=%d)', [LOsErr]));
  finally
    LMgr.Free;
  end;
end;

procedure TDllPluginEndToEndTests.Test_PathTraversal_RejectedBeforeLoad;
var
  LDir, LEvilPath, LAdsPath: string;
  LMgr: TDeepBasePluginManager;
begin
  LDir := TPath.Combine(FBuildRoot, 'case_traversal');
  TDirectory.CreateDirectory(LDir);
  LEvilPath := TPath.Combine(LDir, '..\SampleTaskDll.dll');
  LAdsPath := TPath.Combine(LDir, 'evil.txt:fake.dll');

  LMgr := CreateManager(LDir, CreateSignedTrustVerifier);
  try
    Assert.IsFalse(LMgr.LoadDllPlugin(LEvilPath));
    Assert.IsTrue(FErrors.Count > 0);
    FErrors.Clear;
    Assert.IsFalse(LMgr.LoadDllPlugin(LAdsPath), 'NTFS ADS path must be rejected');
    Assert.IsTrue(FErrors.Count > 0);
  finally
    LMgr.Free;
  end;
end;

procedure TDllPluginEndToEndTests.Test_ConcurrentInvoke_ThreadSafe;
const
  THREAD_COUNT = 4;
  CALLS_PER_THREAD = 15;
var
  LDir, LDllDest: string;
  LMgr: TDeepBasePluginManager;
  LThreads: array [0..THREAD_COUNT - 1] of TThread;
  LSuccessCount: Integer;
  LFailCount: Integer;
  I: Integer;
begin
  LDir := TPath.Combine(FBuildRoot, 'case_concurrent');
  TDirectory.CreateDirectory(LDir);
  LDllDest := TPath.Combine(LDir, 'SampleTaskDll.dll');
  TFile.Copy(FSampleDllBuilt, LDllDest, True);
  TFile.WriteAllText(TPath.Combine(LDir, 'plugins.manifest.json'),
    BuildSignedManifestJson([LDllDest], 10), TEncoding.UTF8);

  LSuccessCount := 0;
  LFailCount := 0;
  LMgr := CreateManager(LDir, CreateSignedTrustVerifier);
  try
    LMgr.LoadAllPlugins;
    Assert.IsTrue(LMgr.IsPluginLoaded(SAMPLE_PLUGIN_ID));

    for I := 0 to THREAD_COUNT - 1 do
    begin
      LThreads[I] := TThread.CreateAnonymousThread(
        procedure
        var
          K: Integer;
          LResp, LErr: string;
        begin
          for K := 1 to CALLS_PER_THREAD do
          begin
            if LMgr.InvokePluginJson(SAMPLE_PLUGIN_ID, '{"action":"ping"}', LResp, LErr) then
              TInterlocked.Increment(LSuccessCount)
            else
              TInterlocked.Increment(LFailCount);
          end;
        end);
      LThreads[I].FreeOnTerminate := False;
      LThreads[I].Start;
    end;

    for I := 0 to THREAD_COUNT - 1 do
    begin
      LThreads[I].WaitFor;
      LThreads[I].Free;
    end;

    Assert.AreEqual(0, LFailCount, 'Concurrent InvokePluginJson must have zero failures');
    Assert.AreEqual(THREAD_COUNT * CALLS_PER_THREAD, LSuccessCount);
  finally
    LMgr.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TDllPluginEndToEndTests);

end.
