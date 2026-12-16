{ ============================================================================
  Test.DeepBase.HB.Drawer - Unit Tests for WP4 THbDrawer

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64)
  ============================================================================ }

unit Test.DeepBase.HB.Drawer;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.Types,
  Winapi.Windows,
  Vcl.Forms,
  Vcl.ExtCtrls,
  Vcl.StdCtrls,
  DeepBase.HB.Core,
  DeepBase.HB.Drawer.Types,
  DeepBase.VCL.HB.Drawer;

type
  [TestFixture]
  TTestHbDrawer = class
  private
    FBlockClose: Boolean;
    FBeforeCloseCalls: Integer;
    FClosedCalls: Integer;
    procedure HandleBeforeClose(Sender: TObject; var ACanClose: Boolean);
    procedure HandleClosed(Sender: TObject);
  public
    [Setup]
    procedure Setup;

    [Test]
    procedure Test_LayoutMath_ThreeEdges_RightLeftBottom;

    [Test]
    procedure Test_LayoutMath_ViewportClamp92Percent_At100And150DPI;

    [Test]
    procedure Test_OpenAndClose_CallerOwnedContentNeverFreed;

    [Test]
    procedure Test_EscKeyAndOnBeforeCloseInterception;

    [Test]
    procedure Test_ScrimVsNonModalSideBySideBounds;
  end;

implementation

procedure TTestHbDrawer.Setup;
begin
  FBlockClose := False;
  FBeforeCloseCalls := 0;
  FClosedCalls := 0;
end;

procedure TTestHbDrawer.HandleBeforeClose(Sender: TObject; var ACanClose: Boolean);
begin
  Inc(FBeforeCloseCalls);
  ACanClose := not FBlockClose;
end;

procedure TTestHbDrawer.HandleClosed(Sender: TObject);
begin
  Inc(FClosedCalls);
end;

procedure TTestHbDrawer.Test_LayoutMath_ThreeEdges_RightLeftBottom;
var
  LHost, LR: TRect;
begin
  LHost := Rect(0, 0, 1280, 800);
  LR := THbDrawerLayoutMath.ComputeDrawerRect(deRight, 460.0, LHost, 96, 1.0);
  Assert.AreEqual(1280 - 460, LR.Left);
  Assert.AreEqual(1280, LR.Right);
  Assert.AreEqual(800, LR.Height);

  LR := THbDrawerLayoutMath.ComputeDrawerRect(deLeft, 360.0, LHost, 96, 1.0);
  Assert.AreEqual(0, LR.Left);
  Assert.AreEqual(360, LR.Right);

  LR := THbDrawerLayoutMath.ComputeDrawerRect(deBottom, 300.0, LHost, 96, 1.0);
  Assert.AreEqual(800 - 300, LR.Top);
  Assert.AreEqual(800, LR.Bottom);
  Assert.AreEqual(1280, LR.Width);
end;

procedure TTestHbDrawer.Test_LayoutMath_ViewportClamp92Percent_At100And150DPI;
var
  LHost: TRect;
  LSize96, LSize144: Integer;
begin
  LHost := Rect(0, 0, 1000, 700);
  LSize96 := THbDrawerLayoutMath.ComputeClampedSizePx(1200.0, deRight, LHost, 96);
  Assert.IsTrue(LSize96 <= 920);

  LSize144 := THbDrawerLayoutMath.ComputeClampedSizePx(700.0, deRight, LHost, 144);
  Assert.IsTrue(LSize144 <= 920);
end;

procedure TTestHbDrawer.Test_OpenAndClose_CallerOwnedContentNeverFreed;
var
  LForm: TCustomForm;
  LDrawer: THbDrawer;
  LContent: TPanel;
  LEdit: TEdit;
begin
  LForm := TForm.CreateNew(nil);
  LContent := TPanel.Create(nil);
  try
    LForm.SetBounds(0, 0, 1000, 700);
    LEdit := TEdit.Create(LContent);
    LEdit.Parent := LContent;
    LEdit.Text := '抽屉内未提交草稿';

    LDrawer := THbDrawer.Create(LForm);
    LDrawer.Open(LForm, LContent, '属性检查器', '只读');
    Assert.IsTrue(LDrawer.IsOpen);
    Assert.IsTrue(LContent.Visible);

    Assert.IsTrue(LDrawer.CloseDrawer(False));
    Assert.IsFalse(LDrawer.IsOpen);
    Assert.IsNull(LContent.Parent);
    Assert.AreEqual('抽屉内未提交草稿', LEdit.Text);

    // Freeing drawer must still keep caller-owned content alive
    LDrawer.Free;
    Assert.AreEqual('抽屉内未提交草稿', LEdit.Text);
  finally
    LContent.Free;
    LForm.Free;
  end;
end;

procedure TTestHbDrawer.Test_EscKeyAndOnBeforeCloseInterception;
var
  LForm: TCustomForm;
  LDrawer: THbDrawer;
  LContent: TPanel;
begin
  LForm := TForm.CreateNew(nil);
  LContent := TPanel.Create(nil);
  try
    LForm.SetBounds(0, 0, 1000, 700);
    LDrawer := THbDrawer.Create(LForm);
    LDrawer.OnBeforeClose := HandleBeforeClose;
    LDrawer.OnClosed := HandleClosed;
    LDrawer.Open(LForm, LContent, '审稿批注');

    FBlockClose := True;
    Assert.IsTrue(LDrawer.HandleKeyDownForTest(VK_ESCAPE));
    Assert.AreEqual(1, FBeforeCloseCalls);
    Assert.IsTrue(LDrawer.IsOpen);
    Assert.AreEqual(0, FClosedCalls);

    FBlockClose := False;
    Assert.IsTrue(LDrawer.HandleKeyDownForTest(VK_ESCAPE));
    Assert.AreEqual(2, FBeforeCloseCalls);
    Assert.IsFalse(LDrawer.IsOpen);
    Assert.AreEqual(1, FClosedCalls);
  finally
    LContent.Free;
    LForm.Free;
  end;
end;

procedure TTestHbDrawer.Test_ScrimVsNonModalSideBySideBounds;
var
  LForm: TCustomForm;
  LDrawer: THbDrawer;
  LContent: TPanel;
begin
  LForm := TForm.CreateNew(nil);
  LContent := TPanel.Create(nil);
  try
    LForm.SetBounds(0, 0, 1000, 700);
    LDrawer := THbDrawer.Create(LForm);
    LDrawer.SizeDip := 400.0;
    LDrawer.ShowScrim := True;
    LDrawer.Open(LForm, LContent, '带遮罩');
    Assert.AreEqual(LForm.ClientWidth, LDrawer.Width);

    LDrawer.ShowScrim := False;
    Assert.IsTrue(LDrawer.Width < LForm.ClientWidth);
    Assert.IsTrue(LDrawer.Width <= 420);
  finally
    LContent.Free;
    LForm.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbDrawer);

end.
