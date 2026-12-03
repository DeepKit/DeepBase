{ ============================================================================
  Test.DeepBase.PluginFramework.WO014 - WO-20261203-014 acceptance
  ============================================================================ }

unit Test.DeepBase.PluginFramework.WO014;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.IOUtils,
  System.SyncObjs,
  System.Diagnostics,
  DUnitX.TestFramework,
  DeepBase.Plugin,
  DeepBase.PluginManager;

type
  [TestFixture]
  [Category('unit')]
  TTestPluginFrameworkWO014 = class
  private
    FDir: string;
    FConfig: TDictionary<string, string>;
    FContext: IDeepBasePluginContext;
    FMgr: TDeepBasePluginManager;
    FErrors: Integer;
    FStateEvents: TList<string>;
    function MakeCtx: IDeepBasePluginContext;
    function GetCfg(const Key, Default: string): string;
    procedure SetCfg(const Key, Value: string);
    function Tr(const Text: string): string;
    procedure Log(const Msg: string; Level: Integer);
    procedure OnErr(Sender: TObject; const Args: TPluginErrorEventArgs);
    procedure OnErrReentrant(Sender: TObject; const Args: TPluginErrorEventArgs);
    procedure OnState(Sender: TObject; const PluginID: TGUID;
      OldState, NewState: TPluginState);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test] procedure P0_1_RefCount_BaseAndPureContextAware;
    [Test] procedure P0_2_InFlightIsolation_DisableAWhileBHeld;
    [Test] procedure P0_2_FinalizeReentersGetPluginState_NoDeadlock;
    [Test] procedure P0_2_InitializeReentersGetPlugin_NoDeadlock;
    [Test] procedure P0_2_TimeoutKeepsActive_ThenRetryOk;
    [Test] procedure P1_1_BuiltinInventory_DefaultOffNoError;
    [Test] procedure P1_2_HotEnableDisable_AndDepGuard;
    [Test] procedure P1_3_HostService_AndConfigIsolation;
    [Test] procedure P1_4_AutoLoadPlugins_False_DefersLoad;
    [Test] procedure P0_3_ThreadAffinity_Raises;
    [Test] procedure P0_3_DrainEvent_NoFixedPollDelay;
    [Test] procedure P0_4_NotifySkipsUnloadingPlugin;
    [Test] procedure P1_3b_ResourceReturnsToBaseline;
    [Test] procedure P1_5_CreatePluginContextOverride;
    [Test] procedure R2_1_EnabledSurvivesNewManager;
    [Test] procedure R2_2_FailedDisableDoesNotWriteConfig;
    [Test] procedure R2_3_LoadAllHonorsRegistrationOrder;
    [Test] procedure R2_4_DuplicateRegisterReentrant_NoDeadlock;
    [Test] procedure R2_4_ReentrantEnable_FactoryOnce;
    [Test] procedure R2_5_ZeroTimeoutAndEventWake;
  end;

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  Winapi.TlHelp32,
  {$ENDIF}
  DeepBase.Manager,
  DeepBase.Persistence.Manager.FireDAC;

type
  TDtorCounter = class
  public
    class var Count: Integer;
  end;

  TBaseCountingPlugin = class(TDeepBasePluginBase)
  private
    FID: TGUID;
    FName: string;
  protected
    function DoGetPluginInfo: TPluginInfo; override;
  public
    constructor Create(const AID: TGUID; const AName: string);
    destructor Destroy; override;
  end;

  TPureCountingPlugin = class(TInterfacedObject, IDeepBasePlugin, IDeepBasePluginContextAware)
  private
    FID: TGUID;
    FName: string;
    FState: TPluginState;
    FCtx: IDeepBasePluginContext;
    FLastError: string;
  public
    constructor Create(const AID: TGUID; const AName: string);
    destructor Destroy; override;
    procedure SetContext(const AContext: IDeepBasePluginContext);
    function GetPluginInfo: TPluginInfo;
    function Initialize: Boolean;
    function Finalize: Boolean;
    function GetState: TPluginState;
    function GetLastError: string;
  end;

  TReentryFinalizePlugin = class(TDeepBasePluginBase)
  private
    FID: TGUID;
    FMgr: TDeepBasePluginManager;
  protected
    function DoGetPluginInfo: TPluginInfo; override;
    function DoFinalize: Boolean; override;
  public
    constructor Create(const AID: TGUID; AMgr: TDeepBasePluginManager);
  end;

  TReentryInitPlugin = class(TDeepBasePluginBase)
  private
    FID, FDep: TGUID;
    FMgr: TDeepBasePluginManager;
  protected
    function DoGetPluginInfo: TPluginInfo; override;
    function DoInitialize: Boolean; override;
  public
    class var LastSawDep: Boolean;
    constructor Create(const AID, ADep: TGUID; AMgr: TDeepBasePluginManager);
  end;

  TServiceAwarePlugin = class(TDeepBasePluginBase)
  private
    FID: TGUID;
  protected
    function DoGetPluginInfo: TPluginInfo; override;
    function DoInitialize: Boolean; override;
  public
    class var LastGotSvc: Boolean;
    class var LastSvc: IInterface;
    constructor Create(const AID: TGUID);
  end;

  TDepPlugin = class(TDeepBasePluginBase)
  private
    FID: TGUID;
    FDep: TGUID;
    FName: string;
    FSeq: Integer;
  protected
    function DoGetPluginInfo: TPluginInfo; override;
  public
    class var NextSeq: Integer;
    class var LastInitSeq: Integer;
    function DoInitialize: Boolean; override;
    constructor Create(const AID, ADep: TGUID; const AName: string);
  end;

  TThemeCountingPlugin = class(TDeepBasePluginBase, IDeepBasePluginEvents)
  private
    FID: TGUID;
  protected
    function DoGetPluginInfo: TPluginInfo; override;
  public
    class var ThemeHits: Integer;
    class var InitThreadId: TThreadID;
    class var FinalThreadId: TThreadID;
    constructor Create(const AID: TGUID);
    function DoInitialize: Boolean; override;
    function DoFinalize: Boolean; override;
    procedure OnLanguageChanged(const NewLanguage: string);
    procedure OnThemeChanged(const NewTheme: string);
    procedure OnConfigChanged(const Key, OldValue, NewValue: string);
  end;

  TReentryEnablePlugin = class(TDeepBasePluginBase)
  private
    FID: TGUID;
    FMgr: TDeepBasePluginManager;
  protected
    function DoGetPluginInfo: TPluginInfo; override;
    function DoInitialize: Boolean; override;
    function DoFinalize: Boolean; override;
  public
    class var FactoryCalls: Integer;
    class var ReentryEnableResult: Boolean;
    class var FinalizeCalls: Integer;
    constructor Create(const AID: TGUID; AMgr: TDeepBasePluginManager);
  end;

  TConfigWritePlugin = class(TDeepBasePluginBase)
  private
    FID: TGUID;
  protected
    function DoGetPluginInfo: TPluginInfo; override;
    function DoInitialize: Boolean; override;
  public
    class var LastReadPreset: string;
    constructor Create(const AID: TGUID);
  end;

  TResourcePlugin = class(TDeepBasePluginBase)
  private
    FID: TGUID;
    FStop: TEvent;
    FWorker: TThread;
  protected
    function DoGetPluginInfo: TPluginInfo; override;
    function DoInitialize: Boolean; override;
    function DoFinalize: Boolean; override;
  public
    constructor Create(const AID: TGUID);
  end;

  TStubConfigContext = class(TInterfacedObject, IDeepBasePluginContext)
  public
    Writes: TDictionary<string, string>;
    LastSetKey, LastSetValue: string;
    constructor Create;
    destructor Destroy; override;
    function GetConfig(const Key: string; const Default: string = ''): string;
    procedure SetConfig(const Key, Value: string);
    function Translate(const Text: string): string;
    procedure Log(const Message: string; Level: Integer = 1);
    function GetRootPath: string;
    function GetPluginDataPath(const PluginID: TGUID): string;
  end;

  THostManagerStub = class(TDeepBaseManager)
  protected
    function CreatePluginContext: IDeepBasePluginContext; override;
  public
    StubCtx: TStubConfigContext;
    destructor Destroy; override;
  end;

function CurrentProcessHandleCount: Integer;
{$IFDEF MSWINDOWS}
var
  N: DWORD;
begin
  if GetProcessHandleCount(GetCurrentProcess, N) then
    Result := Integer(N)
  else
    Result := -1;
end;
{$ELSE}
begin
  Result := -1;
end;
{$ENDIF}

function CurrentProcessThreadCount: Integer;
{$IFDEF MSWINDOWS}
var
  Snap: THandle;
  Te: TThreadEntry32;
  Pid: DWORD;
  N: Integer;
begin
  Result := -1;
  Pid := GetCurrentProcessId;
  Snap := CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
  if Snap = INVALID_HANDLE_VALUE then
    Exit;
  try
    Te.dwSize := SizeOf(Te);
    N := 0;
    if Thread32First(Snap, Te) then
      repeat
        if Te.th32OwnerProcessID = Pid then
          Inc(N);
      until not Thread32Next(Snap, Te);
    Result := N;
  finally
    CloseHandle(Snap);
  end;
end;
{$ELSE}
begin
  Result := -1;
end;
{$ENDIF}

{ counters }

constructor TBaseCountingPlugin.Create(const AID: TGUID; const AName: string);
begin
  inherited Create;
  FID := AID;
  FName := AName;
end;

destructor TBaseCountingPlugin.Destroy;
begin
  Inc(TDtorCounter.Count);
  inherited;
end;

function TBaseCountingPlugin.DoGetPluginInfo: TPluginInfo;
begin
  Result := MakePluginInfo(FID, FName, '1.0.0', 'WO014', 'base');
end;

constructor TPureCountingPlugin.Create(const AID: TGUID; const AName: string);
begin
  inherited Create;
  FID := AID;
  FName := AName;
  FState := psUnloaded;
end;

destructor TPureCountingPlugin.Destroy;
begin
  Inc(TDtorCounter.Count);
  inherited;
end;

procedure TPureCountingPlugin.SetContext(const AContext: IDeepBasePluginContext);
begin
  FCtx := AContext;
end;

function TPureCountingPlugin.GetPluginInfo: TPluginInfo;
begin
  Result := MakePluginInfo(FID, FName, '1.0.0', 'WO014', 'pure');
end;

function TPureCountingPlugin.Initialize: Boolean;
begin
  FState := psActive;
  Result := True;
end;

function TPureCountingPlugin.Finalize: Boolean;
begin
  FState := psUnloaded;
  FCtx := nil;
  Result := True;
end;

function TPureCountingPlugin.GetState: TPluginState;
begin
  Result := FState;
end;

function TPureCountingPlugin.GetLastError: string;
begin
  Result := FLastError;
end;

constructor TReentryFinalizePlugin.Create(const AID: TGUID; AMgr: TDeepBasePluginManager);
begin
  inherited Create;
  FID := AID;
  FMgr := AMgr;
end;

function TReentryFinalizePlugin.DoGetPluginInfo: TPluginInfo;
begin
  Result := MakePluginInfo(FID, 'ReentryFin', '1.0.0', 'WO014', 'fin');
end;

function TReentryFinalizePlugin.DoFinalize: Boolean;
begin
  FMgr.GetPluginState(FID);
  FMgr.GetAllPlugins;
  Result := True;
end;

constructor TReentryInitPlugin.Create(const AID, ADep: TGUID; AMgr: TDeepBasePluginManager);
begin
  inherited Create;
  FID := AID;
  FDep := ADep;
  FMgr := AMgr;
end;

function TReentryInitPlugin.DoGetPluginInfo: TPluginInfo;
begin
  Result := MakePluginInfo(FID, 'ReentryInit', '1.0.0', 'WO014', 'init', [], '0.3', [FDep]);
end;

function TReentryInitPlugin.DoInitialize: Boolean;
begin
  LastSawDep := FMgr.GetPlugin(FDep) <> nil;
  Result := LastSawDep;
end;

constructor TServiceAwarePlugin.Create(const AID: TGUID);
begin
  inherited Create;
  FID := AID;
end;

function TServiceAwarePlugin.DoGetPluginInfo: TPluginInfo;
begin
  Result := MakePluginInfo(FID, 'SvcPlug', '1.0.0', 'WO014', 'svc');
end;

function TServiceAwarePlugin.DoInitialize: Boolean;
var
  Prov: IDeepBasePluginServiceProvider;
begin
  LastGotSvc := False;
  LastSvc := nil;
  if (Context <> nil) and Supports(Context, IDeepBasePluginServiceProvider, Prov) then
    LastGotSvc := Prov.TryGetService('pulse.tasks', LastSvc);
  Result := True;
end;

constructor TDepPlugin.Create(const AID, ADep: TGUID; const AName: string);
begin
  inherited Create;
  FID := AID;
  FDep := ADep;
  FName := AName;
  FSeq := TInterlocked.Increment(NextSeq);
end;

function TDepPlugin.DoInitialize: Boolean;
begin
  LastInitSeq := FSeq;
  Result := True;
end;

function TDepPlugin.DoGetPluginInfo: TPluginInfo;
var
  Deps: TArray<TGUID>;
begin
  if FDep = TGUID.Empty then
    Deps := nil
  else
    Deps := [FDep];
  Result := MakePluginInfo(FID, FName, '1.0.0', 'WO014', 'dep', [], '0.3', Deps);
end;

constructor TThemeCountingPlugin.Create(const AID: TGUID);
begin
  inherited Create;
  FID := AID;
end;

function TThemeCountingPlugin.DoGetPluginInfo: TPluginInfo;
begin
  Result := MakePluginInfo(FID, 'Theme', '1.0.0', 'WO014', 'theme');
end;

function TThemeCountingPlugin.DoInitialize: Boolean;
begin
  InitThreadId := TThread.CurrentThread.ThreadID;
  Result := True;
end;

function TThemeCountingPlugin.DoFinalize: Boolean;
begin
  FinalThreadId := TThread.CurrentThread.ThreadID;
  Result := True;
end;

procedure TThemeCountingPlugin.OnLanguageChanged(const NewLanguage: string);
begin
end;

procedure TThemeCountingPlugin.OnThemeChanged(const NewTheme: string);
begin
  TInterlocked.Increment(ThemeHits);
end;

procedure TThemeCountingPlugin.OnConfigChanged(const Key, OldValue, NewValue: string);
begin
end;

constructor TResourcePlugin.Create(const AID: TGUID);
begin
  inherited Create;
  FID := AID;
end;

constructor TReentryEnablePlugin.Create(const AID: TGUID; AMgr: TDeepBasePluginManager);
begin
  inherited Create;
  FID := AID;
  FMgr := AMgr;
end;

function TReentryEnablePlugin.DoGetPluginInfo: TPluginInfo;
begin
  Result := MakePluginInfo(FID, 'ReentryEn', '1.0.0', 'WO014', 'reen');
end;

function TReentryEnablePlugin.DoInitialize: Boolean;
begin
  // Same-thread reentry while psLoading must reject without second factory call.
  ReentryEnableResult := FMgr.EnablePlugin(FID);
  Result := True;
end;

function TReentryEnablePlugin.DoFinalize: Boolean;
begin
  Inc(FinalizeCalls);
  Result := True;
end;

constructor TConfigWritePlugin.Create(const AID: TGUID);
begin
  inherited Create;
  FID := AID;
end;

function TConfigWritePlugin.DoGetPluginInfo: TPluginInfo;
begin
  Result := MakePluginInfo(FID, 'CfgWrite', '1.0.0', 'WO014', 'cfg');
end;

function TConfigWritePlugin.DoInitialize: Boolean;
begin
  LastReadPreset := '';
  if Context <> nil then
  begin
    LastReadPreset := Context.GetConfig('Preset', '');
    Context.SetConfig('Foo', '1');
  end;
  Result := True;
end;

function TResourcePlugin.DoGetPluginInfo: TPluginInfo;
begin
  Result := MakePluginInfo(FID, 'Res', '1.0.0', 'WO014', 'res');
end;

function TResourcePlugin.DoInitialize: Boolean;
begin
  FStop := TEvent.Create(nil, True, False, '');
  FWorker := TThread.CreateAnonymousThread(
    procedure
    begin
      FStop.WaitFor(INFINITE);
    end);
  FWorker.FreeOnTerminate := False;
  FWorker.Start;
  Result := True;
end;

function TResourcePlugin.DoFinalize: Boolean;
begin
  if Assigned(FStop) then
    FStop.SetEvent;
  if Assigned(FWorker) then
  begin
    FWorker.WaitFor;
    FreeAndNil(FWorker);
  end;
  FreeAndNil(FStop);
  Result := True;
end;

function TStubConfigContext.GetConfig(const Key: string; const Default: string): string;
begin
  if not Writes.TryGetValue(Key, Result) then
    Result := Default;
end;

constructor TStubConfigContext.Create;
begin
  inherited Create;
  Writes := TDictionary<string, string>.Create;
end;

destructor TStubConfigContext.Destroy;
begin
  Writes.Free;
  inherited Destroy;
end;

procedure TStubConfigContext.SetConfig(const Key, Value: string);
begin
  Writes.AddOrSetValue(Key, Value);
  LastSetKey := Key;
  LastSetValue := Value;
end;

function TStubConfigContext.Translate(const Text: string): string;
begin
  Result := Text;
end;

procedure TStubConfigContext.Log(const Message: string; Level: Integer);
begin
end;

function TStubConfigContext.GetRootPath: string;
begin
  Result := TPath.GetTempPath;
end;

function TStubConfigContext.GetPluginDataPath(const PluginID: TGUID): string;
begin
  Result := TPath.GetTempPath;
end;

function THostManagerStub.CreatePluginContext: IDeepBasePluginContext;
begin
  StubCtx := TStubConfigContext.Create;
  Result := StubCtx;
end;

destructor THostManagerStub.Destroy;
begin
  StubCtx := nil;
  inherited;
end;

{ fixture }

function TTestPluginFrameworkWO014.GetCfg(const Key, Default: string): string;
begin
  if not FConfig.TryGetValue(Key, Result) then
    Result := Default;
end;

procedure TTestPluginFrameworkWO014.SetCfg(const Key, Value: string);
begin
  FConfig.AddOrSetValue(Key, Value);
end;

function TTestPluginFrameworkWO014.Tr(const Text: string): string;
begin
  Result := Text;
end;

procedure TTestPluginFrameworkWO014.Log(const Msg: string; Level: Integer);
begin
end;

function TTestPluginFrameworkWO014.MakeCtx: IDeepBasePluginContext;
begin
  Result := TPluginContext.Create(GetCfg, SetCfg, Tr, Log, FDir);
end;

procedure TTestPluginFrameworkWO014.OnErr(Sender: TObject; const Args: TPluginErrorEventArgs);
begin
  Inc(FErrors);
end;

procedure TTestPluginFrameworkWO014.OnErrReentrant(Sender: TObject;
  const Args: TPluginErrorEventArgs);
begin
  FMgr.GetAllPlugins; // reenter while handling duplicate error
  Inc(FErrors);
end;

procedure TTestPluginFrameworkWO014.OnState(Sender: TObject; const PluginID: TGUID;
  OldState, NewState: TPluginState);
begin
  FStateEvents.Add(Format('%s:%s',
    [PluginStateToStr(OldState), PluginStateToStr(NewState)]));
end;

procedure TTestPluginFrameworkWO014.Setup;
begin
  FDir := TPath.Combine(TPath.GetTempPath, Format('wo014_%d', [Random(MaxInt)]));
  ForceDirectories(FDir);
  FConfig := TDictionary<string, string>.Create;
  FContext := MakeCtx;
  FMgr := TDeepBasePluginManager.Create(FDir, FContext);
  FMgr.OnPluginError := OnErr;
  FMgr.OnPluginStateChanged := OnState;
  FErrors := 0;
  FStateEvents := TList<string>.Create;
  TDtorCounter.Count := 0;
end;

procedure TTestPluginFrameworkWO014.TearDown;
begin
  FreeAndNil(FMgr);
  FContext := nil; // manager held the interface ref; do not Free TInterfacedObject
  FreeAndNil(FConfig);
  FreeAndNil(FStateEvents);
  if TDirectory.Exists(FDir) then
    TDirectory.Delete(FDir, True);
end;

procedure TTestPluginFrameworkWO014.P0_1_RefCount_BaseAndPureContextAware;
var
  IdBase, IdPure: TGUID;
begin
  CreateGUID(IdBase);
  CreateGUID(IdPure);
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(IdBase,
    function: IDeepBasePlugin
    begin
      Result := TBaseCountingPlugin.Create(IdBase, 'Base');
    end));
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(IdPure,
    function: IDeepBasePlugin
    begin
      Result := TPureCountingPlugin.Create(IdPure, 'Pure');
    end));
  Assert.IsTrue(FMgr.EnablePlugin(IdBase));
  Assert.IsTrue(FMgr.EnablePlugin(IdPure));
  TDtorCounter.Count := 0;
  Assert.IsTrue(FMgr.DisablePlugin(IdBase));
  Assert.IsTrue(FMgr.DisablePlugin(IdPure));
  Assert.AreEqual(2, TDtorCounter.Count, 'Each disable must destroy exactly one instance');
  Assert.IsNull(FMgr.GetPlugin(IdBase));
  Assert.IsNull(FMgr.GetPlugin(IdPure));
end;

procedure TTestPluginFrameworkWO014.P0_2_InFlightIsolation_DisableAWhileBHeld;
var
  IdA, IdB: TGUID;
begin
  CreateGUID(IdA);
  CreateGUID(IdB);
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(IdA,
    function: IDeepBasePlugin begin Result := TBaseCountingPlugin.Create(IdA, 'A'); end));
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(IdB,
    function: IDeepBasePlugin begin Result := TBaseCountingPlugin.Create(IdB, 'B'); end));
  Assert.IsTrue(FMgr.EnablePlugin(IdA));
  Assert.IsTrue(FMgr.EnablePlugin(IdB));
  Assert.IsTrue(FMgr.AcquirePluginCall(IdB));
  try
    Assert.IsTrue(FMgr.DisablePlugin(IdA), 'Disable A must succeed while B in-flight');
    Assert.AreEqual(psUnloaded, FMgr.GetPluginState(IdA));
    Assert.AreEqual(psActive, FMgr.GetPluginState(IdB));
  finally
    FMgr.ReleasePluginCall(IdB);
  end;
end;

procedure TTestPluginFrameworkWO014.P0_2_FinalizeReentersGetPluginState_NoDeadlock;
var
  Id: TGUID;
begin
  CreateGUID(Id);
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(Id,
    function: IDeepBasePlugin
    begin
      Result := TReentryFinalizePlugin.Create(Id, FMgr);
    end));
  Assert.IsTrue(FMgr.EnablePlugin(Id));
  Assert.IsTrue(FMgr.DisablePlugin(Id), 'Finalize reentry must not deadlock');
end;

procedure TTestPluginFrameworkWO014.P0_2_InitializeReentersGetPlugin_NoDeadlock;
var
  IdDep, Id: TGUID;
begin
  CreateGUID(IdDep);
  CreateGUID(Id);
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(IdDep,
    function: IDeepBasePlugin
    begin
      Result := TDepPlugin.Create(IdDep, TGUID.Empty, 'Dep');
    end));
  Assert.IsTrue(FMgr.EnablePlugin(IdDep));
  TReentryInitPlugin.LastSawDep := False;
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(Id,
    function: IDeepBasePlugin
    begin
      Result := TReentryInitPlugin.Create(Id, IdDep, FMgr);
    end));
  Assert.IsTrue(FMgr.EnablePlugin(Id), 'Initialize reentry GetPlugin(dep) must work');
  Assert.IsTrue(TReentryInitPlugin.LastSawDep);
end;

procedure TTestPluginFrameworkWO014.P0_2_TimeoutKeepsActive_ThenRetryOk;
var
  Id: TGUID;
  Raised: Boolean;
begin
  CreateGUID(Id);
  FMgr.UnloadTimeoutMS := 100;
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(Id,
    function: IDeepBasePlugin begin Result := TBaseCountingPlugin.Create(Id, 'A'); end));
  Assert.IsTrue(FMgr.EnablePlugin(Id));
  Assert.IsTrue(FMgr.AcquirePluginCall(Id));
  Raised := False;
  try
    FMgr.DisablePlugin(Id);
  except
    on E: EPluginInUse do
      Raised := True;
  end;
  Assert.IsTrue(Raised);
  Assert.AreEqual(psActive, FMgr.GetPluginState(Id));
  var All := FMgr.GetAllPlugins;
  var Found := False;
  for var D in All do
    if D.Info.ID = Id then
    begin
      Found := True;
      Assert.AreEqual(psActive, D.State);
    end;
  Assert.IsTrue(Found);
  FMgr.ReleasePluginCall(Id);
  Assert.IsTrue(FMgr.DisablePlugin(Id));
  Assert.AreEqual(psUnloaded, FMgr.GetPluginState(Id));
end;

procedure TTestPluginFrameworkWO014.P1_1_BuiltinInventory_DefaultOffNoError;
var
  IdOn, IdOff: TGUID;
  All: TArray<TPluginDescriptor>;
  SawOn, SawOff: Boolean;
  D: TPluginDescriptor;
begin
  CreateGUID(IdOn);
  CreateGUID(IdOff);
  FErrors := 0;
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(IdOn,
    function: IDeepBasePlugin begin Result := TBaseCountingPlugin.Create(IdOn, 'On'); end, True));
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(IdOff,
    function: IDeepBasePlugin begin Result := TBaseCountingPlugin.Create(IdOff, 'Off'); end, False));
  FMgr.LoadAllPlugins;
  Assert.AreEqual(0, FErrors, 'Default-disabled must not FirePluginError');
  Assert.AreEqual(psActive, FMgr.GetPluginState(IdOn));
  Assert.AreEqual(psUnloaded, FMgr.GetPluginState(IdOff));
  All := FMgr.GetAllPlugins;
  SawOn := False;
  SawOff := False;
  for D in All do
  begin
    if D.Info.ID = IdOn then
    begin
      SawOn := True;
      Assert.AreEqual(psActive, D.State);
      Assert.IsTrue(D.Enabled);
    end;
    if D.Info.ID = IdOff then
    begin
      SawOff := True;
      Assert.AreEqual(psUnloaded, D.State);
      Assert.IsFalse(D.Enabled);
    end;
  end;
  Assert.IsTrue(SawOn and SawOff);
end;

procedure TTestPluginFrameworkWO014.P1_2_HotEnableDisable_AndDepGuard;
var
  IdA, IdB: TGUID;
  Raised: Boolean;
  FirstSeqA, SecondSeqA: Integer;
begin
  CreateGUID(IdA);
  CreateGUID(IdB);
  FStateEvents.Clear;
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(IdA,
    function: IDeepBasePlugin begin Result := TDepPlugin.Create(IdA, TGUID.Empty, 'A'); end, False),
    'register A');
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(IdB,
    function: IDeepBasePlugin begin Result := TDepPlugin.Create(IdB, IdA, 'B'); end, False),
    'register B');
  Assert.IsTrue(FMgr.EnablePlugin(IdA), 'enable A');
  FirstSeqA := TDepPlugin.LastInitSeq;
  Assert.IsTrue(FStateEvents.Contains('Unloaded:Active'),
    'EnablePlugin on a fresh entry must report Unloaded->Active');
  Assert.IsTrue(FMgr.EnablePlugin(IdB), 'enable B');
  Raised := False;
  try
    FMgr.DisablePlugin(IdA);
  except
    on E: EPluginInUse do
      Raised := True;
  end;
  Assert.IsTrue(Raised, 'active dependent B must block DisablePlugin(A) with EPluginInUse');
  Assert.AreEqual(psActive, FMgr.GetPluginState(IdA), 'A must stay psActive after blocked unload');
  Assert.IsTrue(FMgr.DisablePlugin(IdB), 'disable B');
  Assert.IsTrue(FStateEvents.Contains('Active:Unloaded'));
  TDtorCounter.Count := 0;
  Assert.IsTrue(FMgr.DisablePlugin(IdA));
  Assert.IsTrue(FMgr.EnablePlugin(IdA), 'Re-enable must construct a fresh instance');
  SecondSeqA := TDepPlugin.LastInitSeq;
  Assert.AreNotEqual(FirstSeqA, SecondSeqA, 'Re-enable must yield a new plugin instance');
end;

procedure TTestPluginFrameworkWO014.P1_3_HostService_AndConfigIsolation;
var
  IdA, IdB: TGUID;
  Mock: IInterface;
  Raised: Boolean;
  ShortA, ShortB: string;
  Scoped: IDeepBasePluginContext;
  Prov: IDeepBasePluginServiceProvider;
  Svc: IInterface;
begin
  CreateGUID(IdA);
  CreateGUID(IdB);
  Mock := TInterfacedObject.Create;
  FMgr.RegisterHostService('pulse.tasks', Mock);
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(IdA,
    function: IDeepBasePlugin
    begin
      Result := TServiceAwarePlugin.Create(IdA);
    end));
  TServiceAwarePlugin.LastGotSvc := False;
  TServiceAwarePlugin.LastSvc := nil;
  Assert.IsTrue(FMgr.EnablePlugin(IdA));
  Assert.IsTrue(TServiceAwarePlugin.LastGotSvc);
  Assert.AreSame(Mock, TServiceAwarePlugin.LastSvc);

  ShortA := GUIDToShortString(IdA);
  ShortB := GUIDToShortString(IdB);
  Scoped := TPluginContext.Create(GetCfg, SetCfg, Tr, Log, FDir, IdA,
    function(const Sid: string; out ASvc: IInterface): Boolean
    begin
      Result := SameText(Sid, 'pulse.tasks');
      if Result then ASvc := Mock else ASvc := nil;
    end);
  Assert.IsTrue(Supports(Scoped, IDeepBasePluginServiceProvider, Prov));
  Assert.IsTrue(Prov.TryGetService('pulse.tasks', Svc));
  Assert.AreSame(Mock, Svc);
  Scoped.SetConfig('Foo', '1');
  Assert.AreEqual('1', FConfig['Plugin.' + ShortA + '.Foo']);
  Raised := False;
  try
    Scoped.SetConfig('Plugin.' + ShortB + '.Foo', 'x');
  except
    on E: EInvalidOpException do
      Raised := True;
  end;
  Assert.IsTrue(Raised);
  Raised := False;
  try
    Scoped.SetConfig('Plugin.' + ShortA + '.Enabled', '0');
  except
    on E: EInvalidOpException do
      Raised := True;
  end;
  Assert.IsTrue(Raised);
  Prov := nil;
  Scoped := nil;

  FMgr.UnregisterHostService('pulse.tasks');
  Assert.IsTrue(FMgr.DisablePlugin(IdA));
  TServiceAwarePlugin.LastGotSvc := True;
  Assert.IsTrue(FMgr.EnablePlugin(IdA));
  Assert.IsFalse(TServiceAwarePlugin.LastGotSvc, 'UnregisterHostService must hide service');
end;

procedure TTestPluginFrameworkWO014.P1_4_AutoLoadPlugins_False_DefersLoad;
var
  Host: TDeepBaseManager;
  Id: TGUID;
  HostDir, DBPath, PluginsDirPath: string;
  MockSvc: IInterface;
begin
  RegisterManagerConnectionAdapter;
  RegisterManagerStorageFactory;
  HostDir := TPath.Combine(TPath.GetTempPath, Format('wo014_p14_%d', [Random(MaxInt)]));
  ForceDirectories(HostDir);
  DBPath := TPath.Combine(HostDir, 'host.db');
  PluginsDirPath := TPath.Combine(HostDir, DEFAULT_PLUGINS_DIR);
  Host := TDeepBaseManager.Create(nil);
  try
    Assert.IsTrue(Host.AutoLoadPlugins, 'AutoLoadPlugins must default to True');
    Host.AutoLoadPlugins := False;
    Assert.IsFalse(Host.AutoLoadPlugins);
    Host.InitializeWithDBOrRaise(DBPath);
    try
      Assert.IsNotNull(Host.PluginManager);
      Assert.IsFalse(TDirectory.Exists(PluginsDirPath),
        'AutoLoadPlugins=False must defer LoadAllPlugins (Plugins dir not auto-created)');
      CreateGUID(Id);
      MockSvc := TInterfacedObject.Create;
      Host.PluginManager.RegisterHostService('pulse.tasks', MockSvc);
      Assert.IsTrue(Host.PluginManager.RegisterBuiltinPluginFactory(Id,
        function: IDeepBasePlugin
        begin
          Result := TServiceAwarePlugin.Create(Id);
        end, True));
      Assert.AreEqual(psUnloaded, Host.PluginManager.GetPluginState(Id),
        'Registration alone must not Initialize');
      TServiceAwarePlugin.LastGotSvc := False;
      TServiceAwarePlugin.LastSvc := nil;
      Host.PluginManager.LoadAllPlugins;
      Assert.IsTrue(TDirectory.Exists(PluginsDirPath),
        'Explicit LoadAllPlugins must run after deferred startup');
      Assert.AreEqual(psActive, Host.PluginManager.GetPluginState(Id));
      Assert.IsTrue(TServiceAwarePlugin.LastGotSvc,
        'Initialize after host service registration must resolve service');
      Assert.AreSame(MockSvc, TServiceAwarePlugin.LastSvc);
    finally
      Host.Finalize;
    end;
  finally
    Host.Free;
    if TDirectory.Exists(HostDir) then
      TDirectory.Delete(HostDir, True);
  end;
end;

procedure TTestPluginFrameworkWO014.P0_3_ThreadAffinity_Raises;
var
  Id: TGUID;
  RaisedDisable, RaisedUnload, RaisedLoadAll: Boolean;
  Ev: TEvent;
begin
  CreateGUID(Id);
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(Id,
    function: IDeepBasePlugin
    begin
      Result := TThemeCountingPlugin.Create(Id);
    end));
  Assert.IsTrue(FMgr.EnablePlugin(Id));
  Assert.AreEqual(FMgr.OwnerThreadId, TThemeCountingPlugin.InitThreadId);
  RaisedDisable := False;
  RaisedUnload := False;
  RaisedLoadAll := False;
  Ev := TEvent.Create(nil, True, False, '');
  try
    TThread.CreateAnonymousThread(
      procedure
      begin
        try
          FMgr.DisablePlugin(Id);
        except
          on E: EInvalidOperation do
            RaisedDisable := True;
        end;
        try
          FMgr.UnloadPlugin(Id);
        except
          on E: EInvalidOperation do
            RaisedUnload := True;
        end;
        try
          FMgr.LoadAllPlugins;
        except
          on E: EInvalidOperation do
            RaisedLoadAll := True;
        end;
        Ev.SetEvent;
      end).Start;
    Assert.AreEqual(wrSignaled, Ev.WaitFor(5000));
  finally
    Ev.Free;
  end;
  Assert.IsTrue(RaisedDisable, 'DisablePlugin from foreign thread must raise EInvalidOperation');
  Assert.IsTrue(RaisedUnload, 'UnloadPlugin from foreign thread must raise EInvalidOperation');
  Assert.IsTrue(RaisedLoadAll, 'LoadAllPlugins from foreign thread must raise EInvalidOperation');
  Assert.IsTrue(FMgr.DisablePlugin(Id));
  Assert.AreEqual(FMgr.OwnerThreadId, TThemeCountingPlugin.FinalThreadId);
end;

procedure TTestPluginFrameworkWO014.P0_3_DrainEvent_NoFixedPollDelay;
var
  Id: TGUID;
  Sw: TStopwatch;
  Raised: Boolean;
begin
  CreateGUID(Id);
  FMgr.UnloadTimeoutMS := 100;
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(Id,
    function: IDeepBasePlugin begin Result := TBaseCountingPlugin.Create(Id, 'A'); end));
  Assert.IsTrue(FMgr.EnablePlugin(Id));
  Assert.IsTrue(FMgr.AcquirePluginCall(Id));
  Raised := False;
  Sw := TStopwatch.StartNew;
  try
    FMgr.DisablePlugin(Id);
  except
    on E: EPluginInUse do
      Raised := True;
  end;
  Sw.Stop;
  Assert.IsTrue(Raised);
  Assert.IsTrue(Sw.ElapsedMilliseconds >= 95, 'timeout path must wait ~UnloadTimeoutMS');
  Assert.IsTrue(Sw.ElapsedMilliseconds <= 200);
  FMgr.ReleasePluginCall(Id);
  Sw := TStopwatch.StartNew;
  Assert.IsTrue(FMgr.DisablePlugin(Id));
  Sw.Stop;
  Assert.IsTrue(Sw.ElapsedMilliseconds < 50, 'drain after release must not poll-delay');
end;

procedure TTestPluginFrameworkWO014.P0_4_NotifySkipsUnloadingPlugin;
var
  IdA, IdB: TGUID;
  EvUnloading, EvDone: TEvent;
  HitsBefore: Integer;
begin
  CreateGUID(IdA);
  CreateGUID(IdB);
  TThemeCountingPlugin.ThemeHits := 0;
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(IdA,
    function: IDeepBasePlugin begin Result := TThemeCountingPlugin.Create(IdA); end));
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(IdB,
    function: IDeepBasePlugin begin Result := TThemeCountingPlugin.Create(IdB); end));
  Assert.IsTrue(FMgr.EnablePlugin(IdA));
  Assert.IsTrue(FMgr.EnablePlugin(IdB));
  FMgr.UnloadTimeoutMS := 300;
  Assert.IsTrue(FMgr.AcquirePluginCall(IdA));
  EvUnloading := TEvent.Create(nil, True, False, '');
  EvDone := TEvent.Create(nil, True, False, '');
  try
    TThread.CreateAnonymousThread(
      procedure
      begin
        while FMgr.GetPluginState(IdA) <> psUnloading do
          TThread.Sleep(5);
        EvUnloading.SetEvent;
        FMgr.NotifyThemeChanged('Dark');
        EvDone.SetEvent;
      end).Start;
    HitsBefore := TThemeCountingPlugin.ThemeHits;
    try
      FMgr.DisablePlugin(IdA);
      Assert.Fail('expected EPluginInUse');
    except
      on E: EPluginInUse do
        ;
    end;
    Assert.AreEqual(wrSignaled, EvUnloading.WaitFor(1000));
    Assert.AreEqual(wrSignaled, EvDone.WaitFor(1000));
    // A was unloading → skipped; B active → hit. Total hits == +1 from B only.
    Assert.AreEqual(HitsBefore + 1, TThemeCountingPlugin.ThemeHits);
  finally
    FMgr.ReleasePluginCall(IdA);
    EvUnloading.Free;
    EvDone.Free;
  end;
end;

procedure TTestPluginFrameworkWO014.P1_3b_ResourceReturnsToBaseline;
var
  Id: TGUID;
  BaseH, BaseT, H, T: Integer;
  Deadline: Cardinal;
begin
  CreateGUID(Id);
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(Id,
    function: IDeepBasePlugin begin Result := TResourcePlugin.Create(Id); end, False));
  BaseH := CurrentProcessHandleCount;
  BaseT := CurrentProcessThreadCount;
  Assert.IsTrue(FMgr.EnablePlugin(Id));
  Assert.IsTrue(FMgr.DisablePlugin(Id));
  Deadline := TThread.GetTickCount + 5000;
  repeat
    H := CurrentProcessHandleCount;
    T := CurrentProcessThreadCount;
    if (H <= BaseH) and (T <= BaseT) then
      Break;
    TThread.Sleep(50);
  until Integer(Deadline - TThread.GetTickCount) <= 0;
  Assert.IsTrue(H <= BaseH, Format('handles %d > baseline %d', [H, BaseH]));
  Assert.IsTrue(T <= BaseT, Format('threads %d > baseline %d', [T, BaseT]));
end;

procedure TTestPluginFrameworkWO014.P1_5_CreatePluginContextOverride;
var
  Host: THostManagerStub;
  Id: TGUID;
  Dir, DBPath, ShortId: string;
begin
  RegisterManagerConnectionAdapter;
  RegisterManagerStorageFactory;
  Dir := TPath.Combine(TPath.GetTempPath, Format('wo014_p15_%d', [Random(MaxInt)]));
  ForceDirectories(Dir);
  DBPath := TPath.Combine(Dir, 'host.db');
  Host := THostManagerStub.Create(nil);
  try
    Host.AutoLoadPlugins := False;
    Host.InitializeWithDBOrRaise(DBPath);
    try
      Assert.IsNotNull(Host.StubCtx, 'InitializeModules must invoke overridden CreatePluginContext');
      Assert.IsNotNull(Host.PluginManager);
      CreateGUID(Id);
      ShortId := GUIDToShortString(Id);
      Host.StubCtx.Writes.AddOrSetValue('Plugin.' + ShortId + '.Preset', 'from-host-stub');
      Assert.IsTrue(Host.PluginManager.RegisterBuiltinPluginFactory(Id,
        function: IDeepBasePlugin
        begin
          Result := TConfigWritePlugin.Create(Id);
        end, False));
      TConfigWritePlugin.LastReadPreset := '';
      Assert.IsTrue(Host.PluginManager.EnablePlugin(Id));
      Assert.AreEqual('from-host-stub', TConfigWritePlugin.LastReadPreset,
        'plugin GetConfig must read scoped key from overridden host context');
      Assert.IsTrue(Host.StubCtx.Writes.ContainsKey('Plugin.' + ShortId + '.Foo'),
        'plugin SetConfig must reach the host context with Plugin.<GUIDShort>. scoping');
      Assert.AreEqual('1', Host.StubCtx.Writes['Plugin.' + ShortId + '.Foo'],
        'scoped SetConfig value must pass through the host context');
    finally
      Host.Finalize;
    end;
  finally
    Host.Free;
    if TDirectory.Exists(Dir) then
      TDirectory.Delete(Dir, True);
  end;
end;

procedure TTestPluginFrameworkWO014.R2_1_EnabledSurvivesNewManager;
var
  Id: TGUID;
  Mgr2: TDeepBasePluginManager;
begin
  CreateGUID(Id);
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(Id,
    function: IDeepBasePlugin begin Result := TBaseCountingPlugin.Create(Id, 'A'); end, False));
  Assert.IsTrue(FMgr.EnablePlugin(Id));
  Assert.IsTrue(FMgr.IsPluginEnabled(Id));
  Mgr2 := TDeepBasePluginManager.Create(FDir, FContext);
  try
    Assert.IsTrue(Mgr2.RegisterBuiltinPluginFactory(Id,
      function: IDeepBasePlugin begin Result := TBaseCountingPlugin.Create(Id, 'A'); end, False));
    Mgr2.LoadAllPlugins;
    Assert.AreEqual(psActive, Mgr2.GetPluginState(Id));
    Assert.IsTrue(Mgr2.IsPluginEnabled(Id));
  finally
    Mgr2.Free;
  end;
end;

procedure TTestPluginFrameworkWO014.R2_2_FailedDisableDoesNotWriteConfig;
var
  IdA, IdB, IdC, IdMissing: TGUID;
  Key, KeyC: string;
begin
  CreateGUID(IdA);
  CreateGUID(IdB);
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(IdA,
    function: IDeepBasePlugin begin Result := TDepPlugin.Create(IdA, TGUID.Empty, 'A'); end));
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(IdB,
    function: IDeepBasePlugin begin Result := TDepPlugin.Create(IdB, IdA, 'B'); end));
  Assert.IsTrue(FMgr.EnablePlugin(IdA));
  Assert.IsTrue(FMgr.EnablePlugin(IdB));
  Key := 'Plugin.' + GUIDToShortString(IdA) + '.Enabled';
  Assert.AreEqual('1', FConfig[Key]);
  try
    FMgr.DisablePlugin(IdA);
    Assert.Fail('expected EPluginInUse');
  except
    on E: EPluginInUse do
      ;
  end;
  Assert.IsTrue(FMgr.IsPluginEnabled(IdA));
  Assert.AreEqual('1', FConfig[Key]);

  FMgr.UnloadTimeoutMS := 50;
  Assert.IsTrue(FMgr.AcquirePluginCall(IdB));
  try
    try
      FMgr.DisablePlugin(IdB);
      Assert.Fail('expected timeout EPluginInUse');
    except
      on E: EPluginInUse do
        ;
    end;
    Assert.IsTrue(FMgr.IsPluginEnabled(IdB));
  finally
    FMgr.ReleasePluginCall(IdB);
  end;

  // Enable fails on missing dependency → config/enabled unchanged.
  CreateGUID(IdC);
  CreateGUID(IdMissing);
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(IdC,
    function: IDeepBasePlugin
    begin
      Result := TDepPlugin.Create(IdC, IdMissing, 'C');
    end, False));
  KeyC := 'Plugin.' + GUIDToShortString(IdC) + '.Enabled';
  Assert.IsFalse(FMgr.IsPluginEnabled(IdC));
  Assert.IsFalse(FMgr.EnablePlugin(IdC));
  Assert.IsFalse(FMgr.IsPluginEnabled(IdC));
  Assert.IsFalse(FConfig.ContainsKey(KeyC));
end;

procedure TTestPluginFrameworkWO014.R2_3_LoadAllHonorsRegistrationOrder;
var
  IdA, IdB: TGUID;
begin
  CreateGUID(IdA);
  CreateGUID(IdB);
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(IdA,
    function: IDeepBasePlugin begin Result := TDepPlugin.Create(IdA, TGUID.Empty, 'A'); end, True));
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(IdB,
    function: IDeepBasePlugin begin Result := TDepPlugin.Create(IdB, IdA, 'B'); end, True));
  FMgr.LoadAllPlugins;
  Assert.AreEqual(psActive, FMgr.GetPluginState(IdA));
  Assert.AreEqual(psActive, FMgr.GetPluginState(IdB));
end;

procedure TTestPluginFrameworkWO014.R2_4_DuplicateRegisterReentrant_NoDeadlock;
var
  Id: TGUID;
  Ok: Boolean;
begin
  CreateGUID(Id);
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(Id,
    function: IDeepBasePlugin begin Result := TBaseCountingPlugin.Create(Id, 'A'); end));
  FErrors := 0;
  FMgr.OnPluginError := OnErrReentrant;
  Ok := FMgr.RegisterBuiltinPluginFactory(Id,
    function: IDeepBasePlugin begin Result := TBaseCountingPlugin.Create(Id, 'A2'); end);
  Assert.IsFalse(Ok);
  Assert.IsTrue(FErrors > 0);
  FMgr.OnPluginError := OnErr;
end;

procedure TTestPluginFrameworkWO014.R2_4_ReentrantEnable_FactoryOnce;
var
  Id: TGUID;
begin
  CreateGUID(Id);
  TReentryEnablePlugin.FactoryCalls := 0;
  TReentryEnablePlugin.FinalizeCalls := 0;
  TReentryEnablePlugin.ReentryEnableResult := True;
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(Id,
    function: IDeepBasePlugin
    begin
      TInterlocked.Increment(TReentryEnablePlugin.FactoryCalls);
      Result := TReentryEnablePlugin.Create(Id, FMgr);
    end, False));
  // Register probe + Enable activation = 2 factory calls; reentry must not add a 3rd.
  Assert.AreEqual(1, TReentryEnablePlugin.FactoryCalls, 'register probe');
  Assert.IsTrue(FMgr.EnablePlugin(Id));
  Assert.AreEqual(2, TReentryEnablePlugin.FactoryCalls);
  Assert.IsFalse(TReentryEnablePlugin.ReentryEnableResult,
    'reentrant Enable during psLoading must return False');
  Assert.AreEqual(0, TReentryEnablePlugin.FinalizeCalls,
    'no discarded instance Finalize');
end;

procedure TTestPluginFrameworkWO014.R2_5_ZeroTimeoutAndEventWake;
var
  Id: TGUID;
  Sw: TStopwatch;
  Raised: Boolean;
begin
  CreateGUID(Id);
  Assert.IsTrue(FMgr.RegisterBuiltinPluginFactory(Id,
    function: IDeepBasePlugin begin Result := TBaseCountingPlugin.Create(Id, 'A'); end));
  Assert.IsTrue(FMgr.EnablePlugin(Id));
  Assert.IsTrue(FMgr.AcquirePluginCall(Id));
  FMgr.UnloadTimeoutMS := 0;
  Raised := False;
  Sw := TStopwatch.StartNew;
  try
    FMgr.DisablePlugin(Id);
  except
    on E: EPluginInUse do
      Raised := True;
  end;
  Sw.Stop;
  Assert.IsTrue(Raised);
  Assert.IsTrue(Sw.ElapsedMilliseconds < 20);
  Assert.AreEqual(psActive, FMgr.GetPluginState(Id));
  Assert.IsTrue(FMgr.IsPluginEnabled(Id));

  FMgr.UnloadTimeoutMS := 2000;
  TThread.CreateAnonymousThread(
    procedure
    begin
      TThread.Sleep(20);
      FMgr.ReleasePluginCall(Id);
    end).Start;
  Sw := TStopwatch.StartNew;
  Assert.IsTrue(FMgr.DisablePlugin(Id));
  Sw.Stop;
  Assert.IsTrue(Sw.ElapsedMilliseconds < 100);
end;

initialization
  TDUnitX.RegisterTestFixture(TTestPluginFrameworkWO014);

end.
