unit Test.DeepBase.HB.DockTopmost;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  DUnitX.TestFramework,
  Winapi.Windows,
  System.SysUtils,
  System.Types,
  Vcl.Forms,
  DeepBase.HB.Dock.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Splash,
  DeepBase.VCL.HB.ToastStack;

type
  [TestFixture]
  TTestHbDockTopmost = class
  public
    [Test]
    procedure Test_Splash_ResolveOverlapFreeRect_NineGrid_And_UnequalHeights;
    [Test]
    procedure Test_ToastStack_TopMost_NineGrid_And_Splash_NonOverlapping;
  end;

implementation

procedure TTestHbDockTopmost.Test_Splash_ResolveOverlapFreeRect_NineGrid_And_UnequalHeights;
var
  Work: TRect;
  Sizes: TArray<TSize>;
  Slots: TArray<TRect>;
  Anchors: array [0 .. 8] of THbSplashAnchor;
  A: THbSplashAnchor;
  I, J: Integer;
  OverlapTmp: TRect;
  SmallWork: TRect;
begin
  THbTheme.Initialize;
  Work := Rect(0, 0, 1920, 1040);
  // Unequal heights (small info + tall danger with buttons + medium info) across all 9 anchors must never overlap.
  Sizes := [TSize.Create(400, 116), TSize.Create(400, 260), TSize.Create(400, 140)];
  Anchors[0] := saTopLeft;
  Anchors[1] := saTopCenter;
  Anchors[2] := saTopRight;
  Anchors[3] := saMiddleLeft;
  Anchors[4] := saCenter;
  Anchors[5] := saMiddleRight;
  Anchors[6] := saBottomLeft;
  Anchors[7] := saBottomCenter;
  Anchors[8] := saBottomRight;
  for A in Anchors do
  begin
    Slots := THbToastStackModel.ComputeStackSlotsForAnchor(Sizes, Work, 96, A);
    Assert.AreEqual<Integer>(3, Length(Slots));
    for I := 0 to 2 do
    begin
      Assert.IsTrue((Slots[I].Left >= Work.Left) and (Slots[I].Top >= Work.Top) and
        (Slots[I].Right <= Work.Right) and (Slots[I].Bottom <= Work.Bottom),
        Format('Anchor %d slot %d must stay inside workarea', [Ord(A), I]));
      for J := I + 1 to 2 do
        Assert.IsFalse(IntersectRect(OverlapTmp, Slots[I], Slots[J]),
          Format('Anchor %d slots %d and %d must never overlap', [Ord(A), I, J]));
    end;
  end;

  // Tight vertical room (720p workarea, 3 tall 380px cards): wraps horizontally instead of clamping onto sibling.
  SmallWork := Rect(0, 0, 1366, 720);
  Sizes := [TSize.Create(400, 380), TSize.Create(400, 380), TSize.Create(400, 380)];
  Slots := THbToastStackModel.ComputeStackSlotsForAnchor(Sizes, SmallWork, 96, saBottomRight);
  Assert.AreEqual<Integer>(3, Length(Slots));
  for I := 0 to 2 do
    for J := I + 1 to 2 do
      Assert.IsFalse(IntersectRect(OverlapTmp, Slots[I], Slots[J]),
        Format('Wrapped slots %d and %d on tight screen must not overlap', [I, J]));
end;

procedure TTestHbDockTopmost.Test_ToastStack_TopMost_NineGrid_And_Splash_NonOverlapping;
var
  Inst: THbToastStack;
  Item1, Item2, Item3: THbToastItem;
  S0, S1, S2: THbSplashForm;
  SplashOpts: THbSplashOptions;
  SplashFrm: THbSplashForm;
  R0, R1, R2, RS, Tmp: TRect;
  OwnerFrm: TForm;
begin
  THbTheme.Initialize;
  Inst := THbToastStack.InstanceForTest;
  OwnerFrm := TForm.CreateNew(nil);
  try
    THbToastStack.DismissAll;
    THbSplash.Dismiss;
    Application.ProcessMessages;

    // 1. Desktop toast & desktop splash default TopMost=True; owner-bound splash defaults TopMost=False.
    SplashOpts := THbSplashOptions.Create('主窗等待', '加载中', '仅绑定宿主', OwnerFrm);
    Assert.IsFalse(SplashOpts.TopMost, 'owner-bound splash must default TopMost=False');
    SplashOpts := THbSplashOptions.Create('桌面提醒', '该喝水了', '请休息一下', nil);
    Assert.IsTrue(SplashOpts.TopMost, 'desktop ownerless splash must default TopMost=True');

    // 2. Stack 3 toasts on saCenter with varying heights/buttons: all HWND_TOPMOST, no focus-steal, zero overlap.
    Item1 := THbToastItem.Create('通知一', '短提醒', ssInfo, 10, 'g-a');
    Item1.Anchor := saCenter;
    Item2 := THbToastItem.Create('告警二', '第一行文本'#13#10'第二行详细信息确保高度显著更高用于检验不重叠', ssDanger, 10, 'g-b');
    Item2.Anchor := saCenter;
    Item2.Actions := [
      THbSplashAction.Create('open_main', '打开主界面', True, True, nil),
      THbSplashAction.Create('dismiss', '隐藏', False, True, nil)];
    Item3 := THbToastItem.Create('通知三', '第三条提醒', ssWarn, 10, 'g-c');
    Item3.Anchor := saCenter;
    THbToastStack.PushItem(Item1);
    THbToastStack.PushItem(Item2);
    THbToastStack.PushItem(Item3);
    Application.ProcessMessages;

    S0 := Inst.SlotFormForTest(0);
    S1 := Inst.SlotFormForTest(1);
    S2 := Inst.SlotFormForTest(2);
    Assert.IsTrue((S0 <> nil) and S0.Visible and (S1 <> nil) and S1.Visible and (S2 <> nil) and S2.Visible);
    Assert.IsTrue((GetWindowLongPtr(S0.Handle, GWL_EXSTYLE) and NativeInt(WS_EX_TOPMOST)) <> 0,
      'Toast slot 0 must have WS_EX_TOPMOST');
    Assert.IsTrue((GetWindowLongPtr(S1.Handle, GWL_EXSTYLE) and NativeInt(WS_EX_TOPMOST)) <> 0,
      'Toast slot 1 must have WS_EX_TOPMOST');
    Assert.IsTrue((GetWindowLongPtr(S0.Handle, GWL_EXSTYLE) and NativeInt(WS_EX_NOACTIVATE)) <> 0,
      'Toast slot 0 must keep WS_EX_NOACTIVATE');
    R0 := S0.BoundsRect;
    R1 := S1.BoundsRect;
    R2 := S2.BoundsRect;
    Assert.IsFalse(IntersectRect(Tmp, R0, R1), 'saCenter Toast 0 and 1 must not overlap');
    Assert.IsFalse(IntersectRect(Tmp, R1, R2), 'saCenter Toast 1 and 2 must not overlap');
    Assert.IsFalse(IntersectRect(Tmp, R0, R2), 'saCenter Toast 0 and 2 must not overlap');

    // 3. Desktop THbSplash at same saBottomRight corner as active ToastStack must avoid overlapping.
    THbToastStack.DismissAll;
    Application.ProcessMessages;
    Item1 := THbToastItem.Create('任务通知', '底层轻提示', ssInfo, 10, 'g-mix');
    Item1.Anchor := saBottomRight;
    THbToastStack.PushItem(Item1);
    Application.ProcessMessages;
    SplashOpts := THbSplashOptions.Create('定时提醒', '休息一下', '同一右下角不应与 Toast 重叠', nil);
    SplashOpts.Anchor := saBottomRight;
    SplashOpts.ShowProgress := False;
    THbSplash.ShowOptions(SplashOpts);
    Application.ProcessMessages;
    SplashFrm := THbSplash.InstanceOrNil;
    Assert.IsTrue((SplashFrm <> nil) and SplashFrm.Visible);
    Assert.IsTrue((GetWindowLongPtr(SplashFrm.Handle, GWL_EXSTYLE) and NativeInt(WS_EX_TOPMOST)) <> 0,
      'Desktop THbSplash must have WS_EX_TOPMOST');
    R0 := Inst.SlotFormForTest(0).BoundsRect;
    RS := SplashFrm.BoundsRect;
    Assert.IsFalse(IntersectRect(Tmp, R0, RS),
      'Desktop THbSplash and THbToastStack at same corner must never overlap');
  finally
    THbSplash.Dismiss;
    THbToastStack.DismissAll;
    OwnerFrm.Free;
    Application.ProcessMessages;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbDockTopmost);

end.
