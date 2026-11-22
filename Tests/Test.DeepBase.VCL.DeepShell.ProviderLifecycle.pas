unit Test.DeepBase.VCL.DeepShell.ProviderLifecycle;

interface

uses
  DUnitX.TestFramework,
  System.Classes,
  System.SysUtils,
  Vcl.Controls,
  Vcl.ExtCtrls,
  Vcl.Forms,
  DeepBase.VCL.DeepShell.Types,
  DeepBase.VCL.DeepShell.Intf,
  DeepBase.VCL.DeepShell.MainForm;

type
  TProbeMainForm = class(TDeepMainForm)
  public
    procedure RegisterView(const AProvider: IShellMainViewProvider);
    function ViewProviderCount: Integer;
  end;

  [TestFixture]
  TProviderLifecycleTests = class
  private
    FForm: TProbeMainForm;
    function StatusHas(const APart: string): Boolean;
    function FindLife: TPanel;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure Unregister_RemovesProviderFromLaterOpen;
    [Test] procedure Register_SameInstanceOnce;
    [Test] procedure Unregister_ClosesOnlyThatProvidersView;
    [Test] procedure Unregister_FreesViewOnce;
    [Test] procedure Unregister_LastProviderLeavesDiagnosableShell;
  end;

implementation

type
  TLifeView = class(TPanel)
  public
    class var Live: Integer;
    TagText: string;
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

  TProbeProvider = class(TInterfacedObject, IShellMainViewProvider)
  public
    Id: string;
    Token: string;
    function ProviderId: string;
    function CanOpen(const ARef: TShellObjectRef): Boolean;
    function GetViewForObject(const ARef: TShellObjectRef): TShellViewInfo;
    function CreateViewControl(AOwner: TComponent; const ARef: TShellObjectRef;
      const AInfo: TShellViewInfo): TControl;
  end;

constructor TLifeView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Inc(Live);
end;

destructor TLifeView.Destroy;
begin
  Dec(Live);
  inherited;
end;

function TProbeProvider.ProviderId: string;
begin
  Result := Id;
end;

function TProbeProvider.CanOpen(const ARef: TShellObjectRef): Boolean;
begin
  Result := SameText(ARef.ProviderId, Id);
end;

function TProbeProvider.GetViewForObject(const ARef: TShellObjectRef): TShellViewInfo;
begin
  Result := TShellViewInfo.Make('view.' + ARef.Id, svkControl, ARef.DisplayName, '');
end;

function TProbeProvider.CreateViewControl(AOwner: TComponent;
  const ARef: TShellObjectRef; const AInfo: TShellViewInfo): TControl;
var
  LView: TLifeView;
begin
  if AOwner = nil then
    Exit(nil);
  LView := TLifeView.Create(AOwner);
  LView.TagText := Token;
  Result := LView;
end;

procedure TProbeMainForm.RegisterView(const AProvider: IShellMainViewProvider);
begin
  RegisterMainViewProvider(AProvider);
end;

function TProbeMainForm.ViewProviderCount: Integer;
begin
  Result := MainViewProviderCount;
end;

procedure TProviderLifecycleTests.Setup;
begin
  TLifeView.Live := 0;
  FForm := TProbeMainForm.Create(nil);
  FForm.Position := poDesigned;
  FForm.Left := -32000;
  FForm.Top := -32000;
  FForm.Visible := False;
end;

procedure TProviderLifecycleTests.TearDown;
begin
  FForm.Free;
  FForm := nil;
end;

function TProviderLifecycleTests.StatusHas(const APart: string): Boolean;
var
  LEntry: TShellStatusEntry;
begin
  Result := False;
  for LEntry in FForm.Status.GetEntries do
    if LEntry.MessageText.Contains(APart) then
      Exit(True);
end;

function TProviderLifecycleTests.FindLife: TPanel;
var
  I: Integer;
begin
  Result := nil;
  if FForm.MiddleHost = nil then
    Exit;
  for I := 0 to FForm.MiddleHost.ControlCount - 1 do
    if FForm.MiddleHost.Controls[I] is TLifeView then
      Exit(TLifeView(FForm.MiddleHost.Controls[I]));
end;

procedure TProviderLifecycleTests.Unregister_RemovesProviderFromLaterOpen;
var
  LProvider: IShellMainViewProvider;
  LProbe: TProbeProvider;
begin
  LProbe := TProbeProvider.Create;
  LProbe.Id := 'alpha';
  LProbe.Token := 'alpha-view';
  LProvider := LProbe;
  FForm.RegisterView(LProvider);
  FForm.OpenView(TShellObjectRef.Make('1', 'person', 'alpha', '甲'));
  Assert.IsNotNull(FindLife);
  Assert.IsTrue(FForm.UnregisterMainViewProvider(LProvider));
  Assert.IsNull(FindLife);
  FForm.OpenView(TShellObjectRef.Make('1', 'person', 'alpha', '甲'));
  Assert.IsNull(FindLife, 'removed provider must not match OpenView');
  Assert.AreEqual(0, TLifeView.Live);
  Assert.IsTrue(StatusHas('No provider can open alpha/person'));
end;

procedure TProviderLifecycleTests.Register_SameInstanceOnce;
var
  LProvider: IShellMainViewProvider;
  LProbe: TProbeProvider;
  LOther: IShellMainViewProvider;
  LOtherProbe: TProbeProvider;
begin
  LProbe := TProbeProvider.Create;
  LProbe.Id := 'alpha';
  LProbe.Token := 'alpha-view';
  LProvider := LProbe;
  FForm.RegisterView(LProvider);
  FForm.RegisterView(LProvider);
  Assert.AreEqual(1, FForm.ViewProviderCount);
  Assert.IsTrue(StatusHas('duplicate main view provider rejected alpha'));

  LOtherProbe := TProbeProvider.Create;
  LOtherProbe.Id := 'alpha';
  LOtherProbe.Token := 'other-instance';
  LOther := LOtherProbe;
  FForm.RegisterView(LOther);
  Assert.AreEqual(2, FForm.ViewProviderCount, 'a different instance with the same id stays');
end;

procedure TProviderLifecycleTests.Unregister_ClosesOnlyThatProvidersView;
var
  LA, LB: IShellMainViewProvider;
  LProbeA, LProbeB: TProbeProvider;
begin
  LProbeA := TProbeProvider.Create;
  LProbeA.Id := 'alpha';
  LProbeA.Token := 'view-a';
  LA := LProbeA;
  LProbeB := TProbeProvider.Create;
  LProbeB.Id := 'beta';
  LProbeB.Token := 'view-b';
  LB := LProbeB;
  FForm.RegisterView(LA);
  FForm.RegisterView(LB);
  FForm.OpenView(TShellObjectRef.Make('1', 'person', 'beta', '乙'));
  Assert.AreEqual('view-b', TLifeView(FindLife).TagText);
  Assert.IsTrue(FForm.UnregisterMainViewProvider(LA));
  Assert.IsNotNull(FindLife);
  Assert.AreEqual('view-b', TLifeView(FindLife).TagText);
  Assert.AreEqual(1, TLifeView.Live);
  Assert.IsTrue(FForm.UnregisterMainViewProvider(LB));
  Assert.IsNull(FindLife);
  Assert.AreEqual(0, TLifeView.Live);

  LProbeA := TProbeProvider.Create;
  LProbeA.Id := 'twin';
  LProbeA.Token := 'first';
  LA := LProbeA;
  LProbeB := TProbeProvider.Create;
  LProbeB.Id := 'twin';
  LProbeB.Token := 'second';
  LB := LProbeB;
  FForm.RegisterView(LA);
  FForm.RegisterView(LB);
  FForm.OpenView(TShellObjectRef.Make('2', 'person', 'twin', '同名'));
  Assert.AreEqual('first', TLifeView(FindLife).TagText);
  Assert.IsTrue(FForm.UnregisterMainViewProvider(LB));
  Assert.AreEqual('first', TLifeView(FindLife).TagText);
  Assert.IsTrue(FForm.UnregisterMainViewProvider(LA));
  Assert.IsNull(FindLife);
end;

procedure TProviderLifecycleTests.Unregister_FreesViewOnce;
var
  LProvider: IShellMainViewProvider;
  LProbe: TProbeProvider;
begin
  LProbe := TProbeProvider.Create;
  LProbe.Id := 'alpha';
  LProbe.Token := 'once';
  LProvider := LProbe;
  FForm.RegisterView(LProvider);
  FForm.OpenView(TShellObjectRef.Make('1', 'person', 'alpha', '甲'));
  Assert.AreEqual(1, TLifeView.Live);
  Assert.IsNotNull(FForm.MiddleHost);
  Assert.IsTrue(FForm.UnregisterMainViewProvider(LProvider));
  Assert.AreEqual(0, TLifeView.Live);
  Assert.IsFalse(FForm.UnregisterMainViewProvider(LProvider));
  Assert.AreEqual(0, TLifeView.Live, 'a second unregister must not free the view again');
  Assert.IsNotNull(FForm.MiddleHost);
end;

procedure TProviderLifecycleTests.Unregister_LastProviderLeavesDiagnosableShell;
var
  LProvider: IShellMainViewProvider;
  LProbe: TProbeProvider;
begin
  LProbe := TProbeProvider.Create;
  LProbe.Id := 'alpha';
  LProbe.Token := 'last';
  LProvider := LProbe;
  FForm.RegisterView(LProvider);
  FForm.OpenView(TShellObjectRef.Make('1', 'person', 'alpha', '甲'));
  Assert.IsTrue(FForm.UnregisterMainViewProvider(LProvider));
  Assert.AreEqual(0, FForm.ViewProviderCount);
  Assert.IsFalse(FForm.UnregisterMainViewProvider(nil));
  Assert.IsTrue(StatusHas('unregister rejected nil main view provider'));
  FForm.OpenView(TShellObjectRef.Make('1', 'person', 'alpha', '甲'));
  Assert.IsNull(FindLife);
  Assert.IsTrue(StatusHas('No provider can open alpha/person'));
  Assert.AreNotEqual('', FForm.Caption);
  Assert.IsNotNull(FForm.Status);
end;

initialization
  TDUnitX.RegisterTestFixture(TProviderLifecycleTests);

end.
