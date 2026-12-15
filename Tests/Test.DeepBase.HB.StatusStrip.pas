{ ============================================================================
  Test.DeepBase.HB.StatusStrip - Unit Tests for WP2 THbStatusStrip

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64)
  ============================================================================ }

unit Test.DeepBase.HB.StatusStrip;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  Vcl.Forms,
  Vcl.ExtCtrls,
  DeepBase.HB.Core,
  DeepBase.HB.StatusStrip.Types,
  DeepBase.VCL.HB.StatusStrip;

type
  [TestFixture]
  TTestHbStatusStrip = class
  private
    FLastClickedId: string;
    FClickCount: Integer;
    procedure HandleItemClick(Sender: TObject; const AItemId: string);
  public
    [Setup]
    procedure Setup;

    [Test]
    procedure Test_DefaultHeights_And_DpiScaling_96_144_192;

    [Test]
    procedure Test_ThreeSlotLayout_LeftCenterRightNonOverlapping;

    [Test]
    procedure Test_NarrowWidth_OverflowCollapsesLowestPriorityFirst;

    [Test]
    procedure Test_ClickDispatch_VisibleAndDisabledGuard;

    [Test]
    procedure Test_CustomControlHost_RepositionsAndHidesOnOverflow;
  end;

implementation

procedure TTestHbStatusStrip.Setup;
begin
  FLastClickedId := '';
  FClickCount := 0;
end;

procedure TTestHbStatusStrip.HandleItemClick(Sender: TObject; const AItemId: string);
begin
  FLastClickedId := AItemId;
  Inc(FClickCount);
end;

procedure TTestHbStatusStrip.Test_DefaultHeights_And_DpiScaling_96_144_192;
begin
  Assert.AreEqual(Integer(38), Integer(Round(THbStatusStripLayout.DefaultHeightDip(srTopControlBar))));
  Assert.AreEqual(Integer(26), Integer(Round(THbStatusStripLayout.DefaultHeightDip(srBottomStatusBar))));
  Assert.AreEqual(38, THbStatusStripLayout.ScaleDipToPx(38.0, 96));
  Assert.AreEqual(57, THbStatusStripLayout.ScaleDipToPx(38.0, 144));
  Assert.AreEqual(76, THbStatusStripLayout.ScaleDipToPx(38.0, 192));
  Assert.AreEqual(39, THbStatusStripLayout.ScaleDipToPx(26.0, 144));
end;

procedure TTestHbStatusStrip.Test_ThreeSlotLayout_LeftCenterRightNonOverlapping;
var
  LItems: TArray<THbStatusStripItem>;
  LRes: THbStatusStripLayoutResult;
begin
  LItems := [
    THbStatusStripItem.Create('l1', '项目A', ssLeft, sikText, 80, btNeutral, 80),
    THbStatusStripItem.Create('c1', '进行中', ssCenter, sikPillBadge, 60, btBrand, 90),
    THbStatusStripItem.Create('r1', '运行体检', ssRight, sikActionButton, 100, btBrand, 100)
  ];
  LRes := THbStatusStripLayout.ComputeLayout(LItems, [80, 90, 100], 900, 38, 96);
  Assert.IsFalse(LRes.HasOverflowButton);
  Assert.AreEqual(Integer(0), Integer(Length(LRes.OverflowIds)));
  Assert.IsTrue(LRes.Placed[0].BoundsPx.Right <= LRes.Placed[1].BoundsPx.Left);
  Assert.IsTrue(LRes.Placed[1].BoundsPx.Right <= LRes.Placed[2].BoundsPx.Left);
end;

procedure TTestHbStatusStrip.Test_NarrowWidth_OverflowCollapsesLowestPriorityFirst;
var
  LItems: TArray<THbStatusStripItem>;
  LRes: THbStatusStripLayoutResult;
begin
  LItems := [
    THbStatusStripItem.Create('alert_red', '2 红灯', ssLeft, sikPillBadge, 100, btDanger, 90),
    THbStatusStripItem.Create('minor_meta', '次要标签', ssLeft, sikPillBadge, 10, btNeutral, 120),
    THbStatusStripItem.Create('mid_tag', '中级胶囊', ssCenter, sikPillBadge, 30, btWarning, 110),
    THbStatusStripItem.Create('cta_run', '提交审校', ssRight, sikActionButton, 95, btBrand, 100)
  ];
  // 260px can hold alert_red (90) + cta_run (100) + overflow (28) + padding/gaps, forcing low-priority items into overflow
  LRes := THbStatusStripLayout.ComputeLayout(LItems, [90, 120, 110, 100], 260, 38, 96);
  Assert.IsTrue(LRes.HasOverflowButton);
  Assert.IsFalse(LRes.Placed[0].Overflowed); // Priority 100 kept
  Assert.IsTrue(LRes.Placed[1].Overflowed);  // Priority 10 collapsed first
  Assert.IsTrue(LRes.Placed[2].Overflowed);  // Priority 30 collapsed second
  Assert.IsFalse(LRes.Placed[3].Overflowed); // Priority 95 CTA kept
  Assert.AreEqual('minor_meta', LRes.OverflowIds[0]);
end;

procedure TTestHbStatusStrip.Test_ClickDispatch_VisibleAndDisabledGuard;
var
  LForm: TCustomForm;
  LStrip: THbStatusStrip;
  LDisabled: THbStatusStripItem;
begin
  LForm := TForm.CreateNew(nil);
  try
    LStrip := THbStatusStrip.Create(LForm);
    LStrip.Parent := LForm;
    LStrip.OnItemClick := HandleItemClick;
    LStrip.AddItem(THbStatusStripItem.Create('btn_ok', '确认', ssRight, sikActionButton, 90, btBrand));
    LDisabled := THbStatusStripItem.Create('btn_off', '禁用', ssRight, sikActionButton, 50);
    LDisabled.Enabled := False;
    LStrip.AddItem(LDisabled);

    Assert.IsTrue(LStrip.SimulateItemClick('btn_ok'));
    Assert.AreEqual('btn_ok', FLastClickedId);
    Assert.AreEqual(1, FClickCount);

    Assert.IsFalse(LStrip.SimulateItemClick('btn_off'));
    Assert.AreEqual(1, FClickCount);
  finally
    LForm.Free;
  end;
end;

procedure TTestHbStatusStrip.Test_CustomControlHost_RepositionsAndHidesOnOverflow;
var
  LForm: TCustomForm;
  LStrip: THbStatusStrip;
  LCustom: TPanel;
begin
  LForm := TForm.CreateNew(nil);
  try
    LStrip := THbStatusStrip.Create(LForm);
    LStrip.Parent := LForm;
    LStrip.SetBounds(0, 0, 600, 38);
    LCustom := TPanel.Create(LForm);
    LCustom.Width := 140;

    LStrip.AddItem(THbStatusStripItem.Create('alert', '红灯', ssLeft, sikPillBadge, 100, btDanger, 90));
    LStrip.AddItem(THbStatusStripItem.Create('custom_slot', '', ssCenter, sikCustomControl, 15, btNeutral, 140), LCustom);
    Assert.IsTrue(LCustom.Visible);

    // Shrink strip so low-priority custom control overflows and hides cleanly
    LStrip.Width := 160;
    Assert.IsFalse(LCustom.Visible);
    Assert.IsTrue(Length(LStrip.GetOverflowItemIds) >= 1);
  finally
    LForm.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbStatusStrip);

end.
