{ ============================================================================
  Test.DeepBase.HB.Menu - Unit Tests for WP6 THbMenuBar & THbPopupMenu

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64)
  ============================================================================ }

unit Test.DeepBase.HB.Menu;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.Types,
  Winapi.Windows,
  Vcl.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.Command.Router,
  DeepBase.HB.Menu.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Menu;

type
  [TestFixture]
  TTestHbMenu = class
  public
    [Test]
    procedure Test_CommandRouter_SyncEnabledShortcutAndExecute;

    [Test]
    procedure Test_CheckAndRadioItems_ToggleAndExclusiveGroup;

    [Test]
    procedure Test_AltMnemonic_MatchingAndMenuBarRouting;

    [Test]
    procedure Test_PopupPlacement_FlipOnRightBottomAndNegativeLeftMonitor150DPI;

    [Test]
    procedure Test_MenuBar_DpiScalingAndThemeTokens;
  end;

implementation

procedure TTestHbMenu.Test_CommandRouter_SyncEnabledShortcutAndExecute;
var
  LRouter: THbCommandRouter;
  LPopup: THbPopupMenu;
  LItem: THbMenuItem;
  LCanExec: Boolean;
  LExecCount: Integer;
begin
  LCanExec := False;
  LExecCount := 0;
  LRouter := THbCommandRouter.Create(False);
  LPopup := THbPopupMenu.Create(nil);
  try
    LRouter.RegisterCommand('cmd.file.save', '保存论文', '文件', 'Ctrl+S',
      cpApplication, '',
      function: Boolean begin Result := LCanExec; end,
      procedure begin Inc(LExecCount); end,
      True, False,
      function: string begin Result := '当前无未保存修改'; end);

    LPopup.CommandRouter := LRouter;
    LItem := LPopup.AddItem('m_save', '保存(&S)', 'cmd.file.save');
    LPopup.SyncWithRouter;

    Assert.IsFalse(LItem.Enabled);
    Assert.AreEqual('Ctrl+S', LItem.ShortcutText);
    Assert.AreEqual('当前无未保存修改', LItem.DisabledReason);
    Assert.IsFalse(LItem.Execute(LPopup, LRouter));
    Assert.AreEqual(0, LExecCount);

    LCanExec := True;
    LPopup.SyncWithRouter;
    Assert.IsTrue(LItem.Enabled);
    Assert.IsTrue(LItem.Execute(LPopup, LRouter));
    Assert.AreEqual(1, LExecCount);
  finally
    LPopup.Free;
    LRouter.Free;
  end;
end;

procedure TTestHbMenu.Test_CheckAndRadioItems_ToggleAndExclusiveGroup;
var
  LRoot, LChk, LR1, LR2: THbMenuItem;
begin
  LRoot := THbMenuItem.Create('root', '视图', mikSubMenu);
  try
    LChk := LRoot.AddCheckChild('chk_grid', '显示参考线', False);
    LR1 := LRoot.AddRadioChild('r_light', '浅色', 1, True);
    LR2 := LRoot.AddRadioChild('r_dark', '深色', 1, False);

    Assert.IsFalse(LChk.Checked);
    Assert.IsTrue(LChk.Execute(nil, nil));
    Assert.IsTrue(LChk.Checked);

    Assert.IsTrue(LR1.Checked);
    Assert.IsFalse(LR2.Checked);
    Assert.IsTrue(LR2.Execute(nil, nil));
    Assert.IsFalse(LR1.Checked);
    Assert.IsTrue(LR2.Checked);
  finally
    LRoot.Free;
  end;
end;

procedure TTestHbMenu.Test_AltMnemonic_MatchingAndMenuBarRouting;
var
  LForm: TCustomForm;
  LBar: THbMenuBar;
  LM1, LM2: THbMenuItem;
begin
  LForm := TForm.CreateNew(nil);
  try
    LBar := THbMenuBar.Create(LForm);
    LBar.Parent := LForm;
    LM1 := LBar.AddTopMenu('file', '文件(&F)');
    LM2 := LBar.AddTopMenu('edit', '编辑 && 校对(&E)');

    Assert.AreEqual('F', string(LM1.MnemonicChar));
    Assert.AreEqual('E', string(LM2.MnemonicChar));
    Assert.AreEqual('编辑 & 校对(E)', LM2.DisplayCaption);

    Assert.IsTrue(LBar.HandleAltMnemonic('e', False));
    Assert.AreEqual(1, LBar.ActiveMenuIndex);
    Assert.IsTrue(LBar.HandleNavigationKey(VK_LEFT, False));
    Assert.AreEqual(0, LBar.ActiveMenuIndex);
    Assert.IsTrue(LBar.HandleNavigationKey(VK_ESCAPE, False));
    Assert.AreEqual(-1, LBar.ActiveMenuIndex);
  finally
    LForm.Free;
  end;
end;

procedure TTestHbMenu.Test_PopupPlacement_FlipOnRightBottomAndNegativeLeftMonitor150DPI;
var
  LPrimaryWork, LLeftMonWork, LParentR, LR: TRect;
begin
  // Primary monitor 1920x1040: anchor near bottom-right must flip left & up
  LPrimaryWork := Rect(0, 0, 1920, 1040);
  LR := THbMenuPopupPlacementMath.ComputePopupRect(
    Point(1880, 1000), 240, 260, LPrimaryWork, 96, TRect.Empty, False);
  Assert.IsTrue(LR.Right <= LPrimaryWork.Right);
  Assert.IsTrue(LR.Bottom <= LPrimaryWork.Bottom);
  Assert.IsTrue(LR.Left >= LPrimaryWork.Left);
  Assert.IsTrue(LR.Top >= LPrimaryWork.Top);

  // Negative-coordinate left monitor [-1920..0] at 150% DPI (144 PPI): submenu near x=-40 flips left
  LLeftMonWork := Rect(-1920, 0, 0, 1080);
  LParentR := Rect(-260, 200, -20, 245);
  LR := THbMenuPopupPlacementMath.ComputePopupRect(
    Point(-20, 200), 300, 320, LLeftMonWork, 144, LParentR, True);
  Assert.IsTrue(LR.Right <= LLeftMonWork.Right);
  Assert.IsTrue(LR.Left >= LLeftMonWork.Left);
  Assert.IsTrue(LR.Left < LParentR.Left);
end;

procedure TTestHbMenu.Test_MenuBar_DpiScalingAndThemeTokens;
var
  LForm: TCustomForm;
  LBar: THbMenuBar;
begin
  LForm := TForm.CreateNew(nil);
  try
    LBar := THbMenuBar.Create(LForm);
    LBar.Parent := LForm;
    Assert.AreEqual(Integer(28), Integer(Round(LBar.BarHeightDip)));
    LBar.AddTopMenu('file', '文件(&F)');
    Assert.IsFalse(LBar.GetTopMenuRect(0).IsEmpty);
  finally
    LForm.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbMenu);

end.
