{ ============================================================================
  Test.DeepBase.HB.Timeline - Unit Tests for WP7 THbTimelineStrip

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64)
  ============================================================================ }

unit Test.DeepBase.HB.Timeline;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.UITypes,
  Winapi.Windows,
  Vcl.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.Timeline.Types,
  DeepBase.VCL.HB.Timeline;

type
  [TestFixture]
  TTestHbTimeline = class
  private
    FSelectCount: Integer;
    FLayerChangeCount: Integer;
    FLockedBlockCount: Integer;
    FLastBreadcrumb: string;
    function BuildSampleTree: TArray<THbTimelineNode>;
    procedure HandleNodeSelect(Sender: TObject; ALayer: THbTimelineLayer; AIndex: Integer;
      const ANode: THbTimelineNode);
    procedure HandleLayerChanged(Sender: TObject; AOldLayer, ANewLayer: THbTimelineLayer;
      const ABreadcrumbText: string);
    procedure HandleLockedBlocked(Sender: TObject; const AAttemptedAction: string;
      ACurrentLayer: THbTimelineLayer);
  public
    [Setup]
    procedure Setup;

    [Test]
    procedure Test_SingleClick_OnlySelects_NeverChangesLayer;

    [Test]
    procedure Test_DoubleClickAndEnter_DrillsThreeLayers_AndEscReturns;

    [Test]
    procedure Test_LockedLayer_BlocksDrillDownUpAndSwitch_FiresOnLockedBlocked;

    [Test]
    procedure Test_PlaybackCursor_StepNextAndWrapAround;

    [Test]
    procedure Test_CollapsedToggle_ChangesHeightAndRestores;

    [Test]
    procedure Test_LayerAccentColors_DistinctForThreeLayers;
  end;

implementation

procedure TTestHbTimeline.Setup;
begin
  FSelectCount := 0;
  FLayerChangeCount := 0;
  FLockedBlockCount := 0;
  FLastBreadcrumb := '';
end;

function TTestHbTimeline.BuildSampleTree: TArray<THbTimelineNode>;
var
  LM1, LM2, LS1, LS2, LF1, LF2: THbTimelineNode;
begin
  LF1 := THbTimelineNode.Create('f1', '帧 1: 参数校准', '0.4s', tnsDone);
  LF2 := THbTimelineNode.Create('f2', '帧 2: 误差对比', '0.8s', tnsAttention);
  LS1 := THbTimelineNode.Create('s1', '镜头 1: 数据清洗', '2 帧', tnsActive);
  LS1.Children := [LF1, LF2];
  LS2 := THbTimelineNode.Create('s2', '镜头 2: 结论校验', '0 帧', tnsNormal);
  LM1 := THbTimelineNode.Create('m1', '故事线 A: 新论文孵化', '2 镜头', tnsActive);
  LM1.Children := [LS1, LS2];
  LM2 := THbTimelineNode.Create('m2', '故事线 B: 审稿返修', '0 镜头', tnsNormal);
  Result := [LM1, LM2];
end;

procedure TTestHbTimeline.HandleNodeSelect(Sender: TObject; ALayer: THbTimelineLayer;
  AIndex: Integer; const ANode: THbTimelineNode);
begin
  Inc(FSelectCount);
end;

procedure TTestHbTimeline.HandleLayerChanged(Sender: TObject; AOldLayer, ANewLayer: THbTimelineLayer;
  const ABreadcrumbText: string);
begin
  Inc(FLayerChangeCount);
  FLastBreadcrumb := ABreadcrumbText;
end;

procedure TTestHbTimeline.HandleLockedBlocked(Sender: TObject; const AAttemptedAction: string;
  ACurrentLayer: THbTimelineLayer);
begin
  Inc(FLockedBlockCount);
end;

procedure TTestHbTimeline.Test_SingleClick_OnlySelects_NeverChangesLayer;
var
  LForm: TCustomForm;
  LStrip: THbTimelineStrip;
begin
  LForm := TForm.CreateNew(nil);
  try
    LStrip := THbTimelineStrip.Create(LForm);
    LStrip.Parent := LForm;
    LStrip.OnNodeSelect := HandleNodeSelect;
    LStrip.OnLayerChanged := HandleLayerChanged;
    LStrip.SetRoots(BuildSampleTree);

    Assert.IsTrue(LStrip.SelectNode(1));
    Assert.IsTrue(LStrip.SelectNode(0));
    Assert.IsTrue(LStrip.Layer = tlMacro);
    Assert.AreEqual(2, FSelectCount);
    Assert.AreEqual(0, FLayerChangeCount);
  finally
    LForm.Free;
  end;
end;

procedure TTestHbTimeline.Test_DoubleClickAndEnter_DrillsThreeLayers_AndEscReturns;
var
  LForm: TCustomForm;
  LStrip: THbTimelineStrip;
begin
  LForm := TForm.CreateNew(nil);
  try
    LStrip := THbTimelineStrip.Create(LForm);
    LStrip.Parent := LForm;
    LStrip.OnLayerChanged := HandleLayerChanged;
    LStrip.SetRoots(BuildSampleTree);

    // Enter drills tlMacro -> tlShot
    Assert.IsTrue(LStrip.HandleKeyForTest(VK_RETURN));
    Assert.IsTrue(LStrip.Layer = tlShot);
    Assert.IsTrue(Pos('镜头 1', LStrip.BreadcrumbText) > 0);

    // Enter drills tlShot -> tlFrame
    Assert.IsTrue(LStrip.HandleKeyForTest(VK_RETURN));
    Assert.IsTrue(LStrip.Layer = tlFrame);
    Assert.IsTrue(Pos('帧 1', LStrip.BreadcrumbText) > 0);

    // Esc returns tlFrame -> tlShot -> tlMacro
    Assert.IsTrue(LStrip.HandleKeyForTest(VK_ESCAPE));
    Assert.IsTrue(LStrip.Layer = tlShot);
    Assert.IsTrue(LStrip.HandleKeyForTest(VK_ESCAPE));
    Assert.IsTrue(LStrip.Layer = tlMacro);
    Assert.AreEqual(4, FLayerChangeCount);
  finally
    LForm.Free;
  end;
end;

procedure TTestHbTimeline.Test_LockedLayer_BlocksDrillDownUpAndSwitch_FiresOnLockedBlocked;
var
  LForm: TCustomForm;
  LStrip: THbTimelineStrip;
begin
  LForm := TForm.CreateNew(nil);
  try
    LStrip := THbTimelineStrip.Create(LForm);
    LStrip.Parent := LForm;
    LStrip.OnLockedBlocked := HandleLockedBlocked;
    LStrip.SetRoots(BuildSampleTree);

    LStrip.LockedLayer := True;
    Assert.IsFalse(LStrip.DrillDown);
    Assert.IsFalse(LStrip.SwitchLayer(tlShot));
    Assert.IsTrue(LStrip.Layer = tlMacro);
    Assert.AreEqual(2, FLockedBlockCount);

    LStrip.LockedLayer := False;
    Assert.IsTrue(LStrip.DrillDown);
    LStrip.LockedLayer := True;
    Assert.IsFalse(LStrip.DrillUp);
    Assert.IsTrue(LStrip.Layer = tlShot);
    Assert.AreEqual(3, FLockedBlockCount);
  finally
    LForm.Free;
  end;
end;

procedure TTestHbTimeline.Test_PlaybackCursor_StepNextAndWrapAround;
var
  LForm: TCustomForm;
  LStrip: THbTimelineStrip;
begin
  LForm := TForm.CreateNew(nil);
  try
    LStrip := THbTimelineStrip.Create(LForm);
    LStrip.Parent := LForm;
    LStrip.SetRoots(BuildSampleTree);

    LStrip.StartPlay;
    Assert.IsTrue(LStrip.IsPlaying);
    Assert.AreEqual(0, LStrip.SelectedIndex);
    Assert.IsTrue(LStrip.StepNext);
    Assert.AreEqual(1, LStrip.SelectedIndex);
    Assert.IsTrue(LStrip.StepNext);
    Assert.AreEqual(0, LStrip.SelectedIndex); // wraps around
    LStrip.StopPlay;
    Assert.IsFalse(LStrip.IsPlaying);
  finally
    LForm.Free;
  end;
end;

procedure TTestHbTimeline.Test_CollapsedToggle_ChangesHeightAndRestores;
var
  LForm: TCustomForm;
  LStrip: THbTimelineStrip;
  LExpandedH: Integer;
begin
  LForm := TForm.CreateNew(nil);
  try
    LStrip := THbTimelineStrip.Create(LForm);
    LStrip.Parent := LForm;
    LExpandedH := LStrip.Height;
    LStrip.Collapsed := True;
    Assert.IsTrue(LStrip.Height < LExpandedH);
    LStrip.Collapsed := False;
    Assert.AreEqual(LExpandedH, LStrip.Height);
  finally
    LForm.Free;
  end;
end;

procedure TTestHbTimeline.Test_LayerAccentColors_DistinctForThreeLayers;
var
  CM, CS, CF: TAlphaColor;
begin
  CM := THbTimelineModel.LayerAccentColor(tlMacro, False);
  CS := THbTimelineModel.LayerAccentColor(tlShot, False);
  CF := THbTimelineModel.LayerAccentColor(tlFrame, False);
  Assert.AreNotEqual(CM, CS);
  Assert.AreNotEqual(CS, CF);
  Assert.AreNotEqual(CM, CF);
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbTimeline);

end.
