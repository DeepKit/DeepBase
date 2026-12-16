{ ============================================================================
  Test.DeepBase.HB.Breadcrumb - Unit Tests for WP3 THbBreadcrumbBar

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64)
  ============================================================================ }

unit Test.DeepBase.HB.Breadcrumb;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  Winapi.Windows,
  Vcl.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.Breadcrumb.Types,
  DeepBase.VCL.HB.Breadcrumb;

type
  [TestFixture]
  TTestHbBreadcrumb = class
  private
    FLastIndex: Integer;
    FLastId: string;
    FClickCount: Integer;
    procedure HandleSegmentClick(Sender: TObject; AIndex: Integer; const ASegment: THbBreadcrumbSegment);
  public
    [Setup]
    procedure Setup;

    [Test]
    procedure Test_Segments_AddRemoveSetAndClear;

    [Test]
    procedure Test_OverflowCollapse_KeepsFirstAndLastTwoWithEllipsis;

    [Test]
    procedure Test_KeyboardNavigation_LeftRightEnterSpaceTriggersCallback;

    [Test]
    procedure Test_DisabledSegment_ClickIgnored;

    [Test]
    procedure Test_DpiScaling_96_144_192;
  end;

implementation

procedure TTestHbBreadcrumb.Setup;
begin
  FLastIndex := -1;
  FLastId := '';
  FClickCount := 0;
end;

procedure TTestHbBreadcrumb.HandleSegmentClick(Sender: TObject; AIndex: Integer;
  const ASegment: THbBreadcrumbSegment);
begin
  FLastIndex := AIndex;
  FLastId := ASegment.Id;
  Inc(FClickCount);
end;

procedure TTestHbBreadcrumb.Test_Segments_AddRemoveSetAndClear;
var
  LForm: TCustomForm;
  LBar: THbBreadcrumbBar;
begin
  LForm := TForm.CreateNew(nil);
  try
    LBar := THbBreadcrumbBar.Create(LForm);
    LBar.Parent := LForm;
    LBar.SetSegments([
      THbBreadcrumbSegment.Create('p1', '课题组'),
      THbBreadcrumbSegment.Create('p2', '主论文'),
      THbBreadcrumbSegment.Create('p3', '第三章')
    ]);
    Assert.AreEqual(3, LBar.SegmentCount);
    Assert.AreEqual('课题组 / 主论文 / 第三章', LBar.GetAccessiblePathText);
    LBar.AddSegment(THbBreadcrumbSegment.Create('p4', '实验表'));
    Assert.AreEqual(4, LBar.SegmentCount);
    LBar.RemoveSegment(2);
    Assert.AreEqual(3, LBar.SegmentCount);
    Assert.AreEqual('p4', LBar.GetSegment(2).Id);
    LBar.ClearSegments;
    Assert.AreEqual(0, LBar.SegmentCount);
  finally
    LForm.Free;
  end;
end;

procedure TTestHbBreadcrumb.Test_OverflowCollapse_KeepsFirstAndLastTwoWithEllipsis;
var
  LSegs: TArray<THbBreadcrumbSegment>;
  LRes: THbBreadcrumbLayoutResult;
begin
  LSegs := [
    THbBreadcrumbSegment.Create('s0', '工作区'),
    THbBreadcrumbSegment.Create('s1', '项目A'),
    THbBreadcrumbSegment.Create('s2', '论文B'),
    THbBreadcrumbSegment.Create('s3', '第四节'),
    THbBreadcrumbSegment.Create('s4', '公式组'),
    THbBreadcrumbSegment.Create('s5', '公式12')
  ];
  // 6 items x 90px = 540px+ > 320px available => keep index 0, '...', index 4, index 5
  LRes := THbBreadcrumbLayoutMath.ComputeLayout(LSegs, [90, 90, 90, 90, 90, 90], 320, 32, 96);
  Assert.IsTrue(LRes.HasOverflow);
  Assert.AreEqual(Integer(4), Integer(Length(LRes.Entries)));
  Assert.AreEqual('s0', LRes.Entries[0].Id);
  Assert.IsTrue(LRes.Entries[1].IsEllipsis);
  Assert.AreEqual('s4', LRes.Entries[2].Id);
  Assert.AreEqual('s5', LRes.Entries[3].Id);
  Assert.IsTrue(LRes.Entries[3].IsActive);
  Assert.AreEqual(Integer(3), Integer(Length(LRes.CollapsedIndices)));
  Assert.AreEqual(1, LRes.CollapsedIndices[0]);
  Assert.AreEqual(2, LRes.CollapsedIndices[1]);
  Assert.AreEqual(3, LRes.CollapsedIndices[2]);
end;

procedure TTestHbBreadcrumb.Test_KeyboardNavigation_LeftRightEnterSpaceTriggersCallback;
var
  LForm: TCustomForm;
  LBar: THbBreadcrumbBar;
begin
  LForm := TForm.CreateNew(nil);
  try
    LBar := THbBreadcrumbBar.Create(LForm);
    LBar.Parent := LForm;
    LBar.Width := 600;
    LBar.OnSegmentClick := HandleSegmentClick;
    LBar.SetSegments([
      THbBreadcrumbSegment.Create('s0', '首页'),
      THbBreadcrumbSegment.Create('s1', '只读锁', '', '', False),
      THbBreadcrumbSegment.Create('s2', '草稿')
    ]);
    Assert.IsTrue(LBar.HandleNavigationKey(VK_RIGHT));
    Assert.AreEqual(0, LBar.FocusedEntryIndex);
    // Right skips disabled s1 -> lands on s2 (index 2)
    Assert.IsTrue(LBar.HandleNavigationKey(VK_RIGHT));
    Assert.AreEqual(2, LBar.FocusedEntryIndex);
    Assert.IsTrue(LBar.HandleNavigationKey(VK_RETURN));
    Assert.AreEqual(1, FClickCount);
    Assert.AreEqual('s2', FLastId);
    Assert.AreEqual(2, FLastIndex);
    // Left goes back to s0 (index 0) and Space activates it
    Assert.IsTrue(LBar.HandleNavigationKey(VK_LEFT));
    Assert.AreEqual(0, LBar.FocusedEntryIndex);
    Assert.IsTrue(LBar.HandleNavigationKey(VK_SPACE));
    Assert.AreEqual(2, FClickCount);
    Assert.AreEqual('s0', FLastId);
  finally
    LForm.Free;
  end;
end;

procedure TTestHbBreadcrumb.Test_DisabledSegment_ClickIgnored;
var
  LForm: TCustomForm;
  LBar: THbBreadcrumbBar;
begin
  LForm := TForm.CreateNew(nil);
  try
    LBar := THbBreadcrumbBar.Create(LForm);
    LBar.Parent := LForm;
    LBar.Width := 400;
    LBar.OnSegmentClick := HandleSegmentClick;
    LBar.SetSegments([
      THbBreadcrumbSegment.Create('s0', '禁用段', '', '', False),
      THbBreadcrumbSegment.Create('s1', '可用段', '', '', True)
    ]);
    Assert.IsFalse(LBar.SimulateEntryClick(0));
    Assert.AreEqual(0, FClickCount);
    Assert.IsTrue(LBar.SimulateEntryClick(1));
    Assert.AreEqual(1, FClickCount);
  finally
    LForm.Free;
  end;
end;

procedure TTestHbBreadcrumb.Test_DpiScaling_96_144_192;
begin
  Assert.AreEqual(32, THbBreadcrumbLayoutMath.ScaleDipToPx(32.0, 96));
  Assert.AreEqual(48, THbBreadcrumbLayoutMath.ScaleDipToPx(32.0, 144));
  Assert.AreEqual(64, THbBreadcrumbLayoutMath.ScaleDipToPx(32.0, 192));
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbBreadcrumb);

end.
