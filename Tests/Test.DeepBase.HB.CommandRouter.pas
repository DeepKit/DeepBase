{ ============================================================================
  Test.DeepBase.HB.CommandRouter - DisabledReason live refresh (WO-20261130-007 B3)
 ============================================================================ }

unit Test.DeepBase.HB.CommandRouter;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  DeepBase.HB.CommandPalette.Types,
  DeepBase.HB.Command.Router;

type
  [TestFixture]
  TTestHbCommandRouter = class
  public
    [Test]
    procedure Test_QuerySearchableCommands_Refreshes_DisabledReason;
  end;

implementation

procedure TTestHbCommandRouter.Test_QuerySearchableCommands_Refreshes_DisabledReason;
var
  Router: THbCommandRouter;
  EnabledFlag: Boolean;
  Items: TArray<THbCommandItem>;
  Found: Boolean;
  I: Integer;
begin
  EnabledFlag := True;
  Router := THbCommandRouter.Create(False);
  try
    Router.RegisterCommand(
      'cmd.gate.run', '运行门禁', '门禁', '', cpApplication, '',
      function: Boolean
      begin
        Result := EnabledFlag;
      end,
      procedure
      begin
      end,
      True,
      False,
      function: string
      begin
        Result := '门禁未就绪：缺少证据包';
      end);

    Items := Router.QuerySearchableCommands('', '');
    Found := False;
    for I := 0 to High(Items) do
      if Items[I].CommandID = 'cmd.gate.run' then
      begin
        Found := True;
        Assert.IsTrue(Items[I].Enabled, 'initially enabled');
        Assert.AreEqual('', Items[I].DisabledReason, 'enabled clears DisabledReason');
        Break;
      end;
    Assert.IsTrue(Found, 'command must appear in searchable catalog');

    EnabledFlag := False;
    Items := Router.QuerySearchableCommands('', '');
    Found := False;
    for I := 0 to High(Items) do
      if Items[I].CommandID = 'cmd.gate.run' then
      begin
        Found := True;
        Assert.IsFalse(Items[I].Enabled, 'CanExecute flip must disable item');
        Assert.AreEqual('门禁未就绪：缺少证据包', Items[I].DisabledReason,
          'DisabledReason must refresh from IHbCommandDisableInfo');
        Break;
      end;
    Assert.IsTrue(Found, 'disabled command must remain searchable');

    EnabledFlag := True;
    Items := Router.QuerySearchableCommands('', '');
    for I := 0 to High(Items) do
      if Items[I].CommandID = 'cmd.gate.run' then
      begin
        Assert.IsTrue(Items[I].Enabled);
        Assert.AreEqual('', Items[I].DisabledReason, 're-enable clears DisabledReason');
        Break;
      end;
  finally
    Router.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbCommandRouter);

end.
