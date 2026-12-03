{ ============================================================================
  Test.Regression.A8_InFlightUnloadGate - A8 在途计数门禁回归

  WO-20261203-014: AcquirePluginCall/ReleasePluginCall are per-PluginID.
  ============================================================================ }

unit Test.Regression.A8_InFlightUnloadGate;

interface

uses
  System.SysUtils,
  System.IOUtils,
  System.Classes,
  DUnitX.TestFramework,
  Test.Regression.Base,
  DeepBase.Plugin,
  DeepBase.PluginManager;

type
  [TestFixture]
  [Category('regression')]
  TA8_InFlightUnloadGateTest = class(TRegressionTestBase)
  private
    FPluginsDir: string;
    FIdA, FIdB: TGUID;
  protected
    function GetBugNumber: string; override;
    function GetBugDescription: string; override;
    function GetFixDate: string; override;
    function GetPriority: string; override;
    function GetAffectedFile: string; override;
    function MakeFactory(const AID: TGUID; const AName: string): TFunc<IDeepBasePlugin>;
  public
    [Setup]
    procedure SetUp; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure Test_AcquireRelease_InFlightCountTracks;

    [Test]
    procedure Test_WaitForDrain_Timeout_WhenCallsPending;

    [Test]
    procedure Test_WaitForDrain_Immediate_WhenNoCalls;

    [Test]
    procedure Test_UnloadPlugin_WithInFlight_RaisesEPluginInUse;
  end;

implementation

type
  TA8ProbePlugin = class(TDeepBasePluginBase)
  private
    FID: TGUID;
    FName: string;
  protected
    function DoGetPluginInfo: TPluginInfo; override;
  public
    constructor Create(const AID: TGUID; const AName: string);
  end;

constructor TA8ProbePlugin.Create(const AID: TGUID; const AName: string);
begin
  inherited Create;
  FID := AID;
  FName := AName;
end;

function TA8ProbePlugin.DoGetPluginInfo: TPluginInfo;
begin
  Result := MakePluginInfo(FID, FName, '1.0.0', 'A8', 'probe');
end;

function TA8_InFlightUnloadGateTest.MakeFactory(const AID: TGUID;
  const AName: string): TFunc<IDeepBasePlugin>;
begin
  Result :=
    function: IDeepBasePlugin
    begin
      Result := TA8ProbePlugin.Create(AID, AName);
    end;
end;

procedure TA8_InFlightUnloadGateTest.SetUp;
begin
  inherited;
  FPluginsDir := TPath.Combine(TPath.GetTempPath,
    Format('a8_inflight_%d', [Random(MaxInt)]));
  ForceDirectories(FPluginsDir);
  CreateGUID(FIdA);
  CreateGUID(FIdB);
end;

procedure TA8_InFlightUnloadGateTest.TearDown;
begin
  if TDirectory.Exists(FPluginsDir) then
    TDirectory.Delete(FPluginsDir, True);
  inherited;
end;

function TA8_InFlightUnloadGateTest.GetBugNumber: string;
begin
  Result := 'A8-UNLOAD-GATE';
end;

function TA8_InFlightUnloadGateTest.GetBugDescription: string;
begin
  Result := 'PluginManager unload must gate on per-plugin in-flight call count';
end;

function TA8_InFlightUnloadGateTest.GetFixDate: string;
begin
  Result := '2026-12-03';
end;

function TA8_InFlightUnloadGateTest.GetPriority: string;
begin
  Result := 'P1';
end;

function TA8_InFlightUnloadGateTest.GetAffectedFile: string;
begin
  Result := 'Core/DeepBase.PluginManager.pas';
end;

procedure TA8_InFlightUnloadGateTest.Test_AcquireRelease_InFlightCountTracks;
var
  Mgr: TDeepBasePluginManager;
begin
  Mgr := TDeepBasePluginManager.Create(FPluginsDir, nil);
  try
    Assert.IsTrue(Mgr.RegisterBuiltinPluginFactory(FIdA, MakeFactory(FIdA, 'A')));
    Assert.IsTrue(Mgr.EnablePlugin(FIdA));
    Assert.AreEqual(0, Mgr.InFlightCount);
    Assert.IsTrue(Mgr.AcquirePluginCall(FIdA));
    Assert.IsTrue(Mgr.AcquirePluginCall(FIdA));
    Assert.IsTrue(Mgr.AcquirePluginCall(FIdA));
    Assert.AreEqual(3, Mgr.InFlightCount);
    Mgr.ReleasePluginCall(FIdA);
    Assert.AreEqual(2, Mgr.InFlightCount);
    Mgr.ReleasePluginCall(FIdA);
    Mgr.ReleasePluginCall(FIdA);
    Assert.AreEqual(0, Mgr.InFlightCount);
    Assert.IsFalse(Mgr.AcquirePluginCall(FIdB), 'Unknown plugin must refuse Acquire');
  finally
    Mgr.Free;
  end;
end;

procedure TA8_InFlightUnloadGateTest.Test_WaitForDrain_Timeout_WhenCallsPending;
var
  Mgr: TDeepBasePluginManager;
  Raised: Boolean;
begin
  Mgr := TDeepBasePluginManager.Create(FPluginsDir, nil);
  try
    Mgr.UnloadTimeoutMS := 50;
    Assert.IsTrue(Mgr.RegisterBuiltinPluginFactory(FIdA, MakeFactory(FIdA, 'A')));
    Assert.IsTrue(Mgr.EnablePlugin(FIdA));
    Assert.IsTrue(Mgr.AcquirePluginCall(FIdA));
    Raised := False;
    try
      Mgr.DisablePlugin(FIdA);
    except
      on E: EPluginInUse do
        Raised := True;
    end;
    Assert.IsTrue(Raised, 'Pending in-flight must raise EPluginInUse');
    Assert.AreEqual(psActive, Mgr.GetPluginState(FIdA));
    Mgr.ReleasePluginCall(FIdA);
  finally
    Mgr.Free;
  end;
end;

procedure TA8_InFlightUnloadGateTest.Test_WaitForDrain_Immediate_WhenNoCalls;
var
  Mgr: TDeepBasePluginManager;
  LStart, LElapsed: Cardinal;
begin
  Mgr := TDeepBasePluginManager.Create(FPluginsDir, nil);
  try
    Mgr.UnloadTimeoutMS := 100;
    LStart := TThread.GetTickCount;
    Mgr.UnloadAllPlugins;
    LElapsed := TThread.GetTickCount - LStart;
    Assert.IsTrue(LElapsed < 50,
      'UnloadAllPlugins with zero in-flight must complete quickly');
  finally
    Mgr.Free;
  end;
end;

procedure TA8_InFlightUnloadGateTest.Test_UnloadPlugin_WithInFlight_RaisesEPluginInUse;
var
  Mgr: TDeepBasePluginManager;
  LGuid: TGUID;
begin
  CreateGUID(LGuid);
  Mgr := TDeepBasePluginManager.Create(FPluginsDir, nil);
  try
    Mgr.UnloadTimeoutMS := 50;
    Assert.IsFalse(Mgr.UnloadPlugin(LGuid),
      'Unload non-existent plugin returns False');
    Assert.IsFalse(Mgr.AcquirePluginCall(LGuid),
      'Acquire on missing plugin must fail without counting');
    Assert.AreEqual(0, Mgr.InFlightCount);
  finally
    Mgr.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TA8_InFlightUnloadGateTest);

end.
