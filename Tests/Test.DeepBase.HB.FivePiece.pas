{ ============================================================================
  Test.DeepBase.HB.FivePiece - WO-20261213-038 WP1-WP5 专测
  规格真源: WO-20261213-037。
  WP1: THbResponsiveColumnModel 三档断点 + THbResponsiveHost 中枢零重挂。
  WP2: THbFilmstripModel 命中/键盘/滚动纯逻辑。
  WP3: CIAO Alt 仲裁 (Alt+1..6/9, 0/7/8 永不绑) + THbChoiceDeck 预览只预览不落选。
  WP4: THbSilentCapsuleOptions 归一 + ShowOwnerCapsule/DismissOwnerCapsule + YieldForModal。
  WP5: THbFloatingOptions 三字段尾部追加 + THbMonitorGuardMath 磁吸纯函数 + OwnerBoundPopup 硬禁 TOPMOST。
  ============================================================================ }

unit Test.DeepBase.HB.FivePiece;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  DUnitX.TestFramework,
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.Generics.Collections,
  Vcl.Forms,
  Vcl.Controls,
  DeepBase.HB.Layout.Types,
  DeepBase.VCL.HB.Splash,
  DeepBase.HB.Choice.Types,
  DeepBase.HB.Floating.Types,
  DeepBase.HB.Dock.Types,
  DeepBase.HB.Filmstrip.Types,
  DeepBase.VCL.HB.ResponsiveHost,
  DeepBase.VCL.HB.Filmstrip,
  DeepBase.VCL.HB.Choice,
  DeepBase.VCL.HB.ToastStack,
  DeepBase.VCL.HB.Floating;

type
  [TestFixture]
  TTestHbFivePiece = class
  private
    FPreviewCalled: Boolean;
    FPreviewIndexSeen: Integer;
    FActionCalled: Boolean;
    FTierEvents: Integer;
    procedure OnPreview(Sender: TObject; AIndex: Integer;
      const AItem: THbChoiceItem; APreview: Boolean);
    procedure OnAction(Sender: TObject; const AAction: THbChoiceAction);
    procedure OnTierChanged(Sender: TObject; AOldTier, ANewTier: THbResponsiveTier);
    function MakeItem(const AId: string; AAlerts: Integer = 0;
      AStatus: THbFilmstripStatus = fsDraft): THbFilmstripItem;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
  published
    // ---- WP1 响应式三栏 ----
    procedure TestResponsiveTierBoundaries;
    procedure TestResponsiveHostCenterPinNotReparented;
    procedure TestResponsiveHostTierChangeKeepsCenter;
    procedure TestResponsiveSwapLowerSlotsLogicalOnly;
    procedure TestResponsiveJsonRoundTrip;
    // ---- WP2 胶片条 ----
    procedure TestFilmstripModelHitAndNavigate;
    procedure TestFilmstripModelScrollAndBadge;
    procedure TestFilmstripControlSelect;
    // ---- WP3 CIAO N 方案条 ----
    procedure TestAltDigitBindRules;
    procedure TestResolveCiaoShortcutVerdicts;
    procedure TestVariantStripAltPreviewOnly;
    procedure TestVariantStripBareDigitStillSelects;
    // ---- WP4 无打扰胶囊 ----
    procedure TestCapsuleOptionsCreateDefaults;
    procedure TestOwnerCapsuleShowAndDismiss;
    procedure TestCapsuleYieldForModalHides;
    // ---- WP5 吸附浮窗 ----
    procedure TestFloatingOptionsTailDefaults;
    procedure TestSnapRectNearEdge;
    procedure TestSnapRectMultiMonitorNegative;
    procedure TestOwnerBoundPopupForbidsTopmost;
  end;

implementation

procedure TTestHbFivePiece.Setup;
begin
  FPreviewCalled := False;
  FPreviewIndexSeen := -99;
  FActionCalled := False;
  FTierEvents := 0;
end;

procedure TTestHbFivePiece.TearDown;
begin
end;

procedure TTestHbFivePiece.OnPreview(Sender: TObject; AIndex: Integer;
  const AItem: THbChoiceItem; APreview: Boolean);
begin
  FPreviewCalled := True;
  FPreviewIndexSeen := AIndex;
end;

procedure TTestHbFivePiece.OnAction(Sender: TObject;
  const AAction: THbChoiceAction);
begin
  FActionCalled := True;
end;

procedure TTestHbFivePiece.OnTierChanged(Sender: TObject;
  AOldTier, ANewTier: THbResponsiveTier);
begin
  Inc(FTierEvents);
end;

function TTestHbFivePiece.MakeItem(const AId: string; AAlerts: Integer;
  AStatus: THbFilmstripStatus): THbFilmstripItem;
begin
  Result := THbFilmstripItem.Create(AId, 'SC-' + AId, 'Title ' + AId,
    'Sub ' + AId, fkUiFrame, AStatus, 0, AAlerts, 0);
end;

{ WP1 }

procedure TTestHbFivePiece.TestResponsiveTierBoundaries;
var
  Cfg: THbResponsiveBreakpointConfig;
  M: THbResponsiveColumnModel;
begin
  Cfg := THbResponsiveBreakpointConfig.Default;
  Assert.AreEqual(1440.0, Cfg.WideMinDip, 0.001);
  Assert.AreEqual(1000.0, Cfg.MediumMinDip, 0.001);
  Assert.AreEqual(32.0, Cfg.RightRailWidthDip, 0.001);
  Assert.AreEqual(480.0, Cfg.MinCenterWidthDip, 0.001);
  M := THbResponsiveColumnModel.Create(Cfg);
  try
    Assert.AreEqual(rtWideThreeCol, M.ResolveTier(1440.0));
    Assert.AreEqual(rtWideThreeCol, M.ResolveTier(1920.0));
    Assert.AreEqual(rtMediumTwoColRail, M.ResolveTier(1439.0));
    Assert.AreEqual(rtMediumTwoColRail, M.ResolveTier(1000.0));
    Assert.AreEqual(rtCompactSingleDrawer, M.ResolveTier(999.0));
    Assert.AreEqual(rtCompactSingleDrawer, M.ResolveTier(640.0));
  finally
    M.Free;
  end;
end;

procedure TTestHbFivePiece.TestResponsiveHostCenterPinNotReparented;
var
  F: TForm;
  Host: THbResponsiveHost;
  Center: TWinControl;
  H0: HWND;
  P0: TWinControl;
  L0: Integer;
begin
  F := TForm.Create(nil);
  try
    F.Width := 1200;
    F.Height := 800;
    Host := THbResponsiveHost.Create(F);
    Host.Parent := F;
    Host.Align := alClient;
    F.Show;
    Center := Host.SlotPanelFor(rsCenter);
    Assert.IsNotNull(Center);
    H0 := Host.CenterPinnedHandle;
    P0 := Host.CenterPinnedParent;
    Assert.IsTrue(NativeInt(H0) <> 0);
    // CenterPinnedParent 返回中央槽的 Parent（=Host 本身），非中央槽容器自身。
    Assert.AreSame(Host, P0);
    // 档位切换只改几何：Handle/Parent 不变、子控件不重挂。
    Host.Width := 1920;
    Host.Height := 1080;
    Host.ApplyDockLayout(1920.0);
    Assert.AreEqual(H0, Host.CenterPinnedHandle);
    Assert.AreSame(P0, Host.CenterPinnedParent);
    Host.ApplyDockLayout(1200.0);
    Assert.AreEqual(H0, Host.CenterPinnedHandle);
    Assert.AreSame(P0, Host.CenterPinnedParent);
    Host.ApplyDockLayout(800.0);
    Assert.AreEqual(H0, Host.CenterPinnedHandle);
    Assert.AreSame(P0, Host.CenterPinnedParent);
    L0 := Center.Left;
    Assert.IsTrue(L0 >= 0);
  finally
    F.Free;
  end;
end;

procedure TTestHbFivePiece.TestResponsiveHostTierChangeKeepsCenter;
var
  Host: THbResponsiveHost;
begin
  Host := THbResponsiveHost.Create(nil);
  try
    Host.OnTierChanged := OnTierChanged;
    Host.Width := 1920;
    Host.Height := 1080;
    Host.ApplyDockLayout(1920.0);
    Assert.AreEqual(rtWideThreeCol, Host.CurrentTier);
    Host.SetRightDrawerOpen(False);
    Assert.IsFalse(Host.Model.RightDrawerOpen);
    Host.ApplyDockLayout(800.0);
    Assert.AreEqual(rtCompactSingleDrawer, Host.CurrentTier);
    Assert.AreEqual(2, FTierEvents);
  finally
    Host.Free;
  end;
end;

procedure TTestHbFivePiece.TestResponsiveSwapLowerSlotsLogicalOnly;
var
  Host: THbResponsiveHost;
  LB: TWinControl;
begin
  Host := THbResponsiveHost.Create(nil);
  try
    LB := Host.SlotPanelFor(rsLeftBottom);
    Assert.IsFalse(Host.LowerSwapped);
    Assert.AreEqual(rsLeftBottom, Host.LowerPhysicalForLeft);
    Host.SwapLowerSlots;
    Assert.IsTrue(Host.LowerSwapped);
    Assert.AreSame(LB, Host.SlotPanelFor(rsLeftBottom));
    Assert.AreEqual(rsRightBottom, Host.LowerPhysicalForLeft);
    Host.SwapLowerSlots;
    Assert.IsFalse(Host.LowerSwapped);
    Assert.AreEqual(rsLeftBottom, Host.LowerPhysicalForLeft);
  finally
    Host.Free;
  end;
end;

procedure TTestHbFivePiece.TestResponsiveJsonRoundTrip;
var
  M1, M2: THbResponsiveColumnModel;
  J: string;
begin
  M1 := THbResponsiveColumnModel.Create(THbResponsiveBreakpointConfig.Default);
  try
    M1.LeftDip := 333.0;
    M1.RightDip := 222.0;
    M1.LeftCollapsed := True;
    M1.RightCollapsed := False;
    M1.SwapLowerSlots;
    J := M1.ToJson;
    Assert.IsTrue(Pos('333', J) > 0);
  finally
    M1.Free;
  end;
  M2 := THbResponsiveColumnModel.Create(THbResponsiveBreakpointConfig.Default);
  try
    M2.FromJson(J);
    Assert.AreEqual(333.0, M2.LeftDip, 0.001);
    Assert.AreEqual(222.0, M2.RightDip, 0.001);
    Assert.IsTrue(M2.LeftCollapsed);
    Assert.IsFalse(M2.RightCollapsed);
    Assert.IsTrue(M2.LowerSwapped);
  finally
    M2.Free;
  end;
end;

{ WP2 }

procedure TTestHbFivePiece.TestFilmstripModelHitAndNavigate;
var
  M: THbFilmstripModel;
begin
  M := THbFilmstripModel.Create(148.0, 10.0);
  try
    M.Add(MakeItem('A'));
    M.Add(MakeItem('B', 2));
    M.Add(MakeItem('C', 0, fsBlindSpotAlert));
    Assert.AreEqual(3, M.Count);
    Assert.AreEqual(0, M.IndexAtDip(10.0));
    Assert.AreEqual(1, M.IndexAtDip(148.0 + 10.0 + 10.0));
    Assert.AreEqual(-1, M.IndexAtDip(148.0 + 5.0)); // 间隙
    Assert.IsTrue(M.NavigateKey('right'));
    Assert.AreEqual(1, M.SelectedIndex);
    Assert.IsTrue(M.NavigateKey('end'));
    Assert.AreEqual(2, M.SelectedIndex);
    Assert.IsFalse(M.NavigateKey('right')); // 已到尾
    Assert.IsTrue(M.NavigateKey('home'));
    Assert.AreEqual(0, M.SelectedIndex);
    Assert.IsFalse(M.SelectByIndex(99));
    Assert.AreEqual(0, M.SelectedIndex);
    Assert.AreEqual(2, M.AlertBadgeCount); // B 的 AlertCount + C 的 BlindSpotAlert
  finally
    M.Free;
  end;
end;

procedure TTestHbFivePiece.TestFilmstripModelScrollAndBadge;
var
  M: THbFilmstripModel;
  I: Integer;
begin
  M := THbFilmstripModel.Create(100.0, 10.0);
  try
    for I := 0 to 9 do
      M.Add(MakeItem('S' + IntToStr(I)));
    M.SetViewportDip(320.0);
    Assert.AreEqual(10 * 100.0 + 9 * 10.0, M.TotalWidthDip, 0.001);
    M.ScrollByWheel(-120); // 向下前进一格
    Assert.AreEqual(110.0, M.ScrollOffsetDip, 0.001);
    M.ScrollByWheel(120); // 回退
    Assert.AreEqual(0.0, M.ScrollOffsetDip, 0.001);
    M.ScrollByWheel(-12000); // 整格步进：每次一卡，夹紧到底需多次滚轮
    for I := 1 to 20 do
      M.ScrollByWheel(-120);
    Assert.AreEqual(1090.0 - 320.0, M.ScrollOffsetDip, 0.001);
    Assert.IsTrue(M.SelectById('S9'));
    Assert.AreEqual(9, M.SelectedIndex);
    Assert.IsTrue(M.RemoveAt(9));
    Assert.AreEqual(9, M.Count);
    Assert.IsTrue(M.SelectedIndex < M.Count);
  finally
    M.Free;
  end;
end;

procedure TTestHbFivePiece.TestFilmstripControlSelect;
var
  Bar: THbFilmstrip;
begin
  Bar := THbFilmstrip.Create(nil);
  try
    Bar.Width := 600;
    Bar.Height := 120;
    Bar.AddItem(MakeItem('A'));
    Bar.AddItem(MakeItem('B'));
    Assert.AreEqual(2, Bar.Model.Count);
    Assert.IsTrue(Bar.SelectIndex(1));
    Assert.AreEqual(1, Bar.SelectedIndex);
    Assert.IsFalse(Bar.SelectIndex(42));
    Assert.AreEqual(1, Bar.SelectedIndex);
    Bar.ClearItems;
    Assert.AreEqual(0, Bar.Model.Count);
  finally
    Bar.Free;
  end;
end;

{ WP3 }

procedure TTestHbFivePiece.TestAltDigitBindRules;
var
  D, OutDigit: Integer;
  Ok: Boolean;
begin
  for D in [1, 2, 3, 4, 5, 6, 9] do
  begin
    OutDigit := -1;
    Ok := TryParseAltDigitShortcut(Ord('0') + D, True, OutDigit);
    Assert.IsTrue(Ok, 'Alt+' + IntToStr(D) + ' 应可解析');
    Assert.AreEqual(D, OutDigit);
  end;
  // Alt+0/7/8 与无 Alt 一律不解析
  OutDigit := -1;
  Assert.IsFalse(TryParseAltDigitShortcut(Ord('0'), True, OutDigit));
  Assert.IsFalse(TryParseAltDigitShortcut(Ord('7'), True, OutDigit));
  Assert.IsFalse(TryParseAltDigitShortcut(Ord('8'), True, OutDigit));
  Assert.IsFalse(TryParseAltDigitShortcut(Ord('1'), False, OutDigit));
  Assert.IsTrue(CanBindAltDigit(0, 1));
  Assert.IsFalse(CanBindAltDigit(0, 7));
  Assert.IsFalse(CanBindAltDigit(0, 8));
  Assert.IsFalse(CanBindAltDigit(0, 0));
  Assert.IsFalse(CanBindAltDigit(0, 10));
  Assert.AreEqual((1 shl 1), BindAltDigit(0, 1));
  Assert.IsFalse(CanBindAltDigit(BindAltDigit(0, 1), 1)); // 同手势双绑拒绝
  Assert.IsTrue(CanBindAltDigit(BindAltDigit(0, 1), 9));
end;

procedure TTestHbFivePiece.TestResolveCiaoShortcutVerdicts;
var
  Digit: Integer;
  Mask: Integer;
begin
  Mask := BindAltDigit(0, 1);
  Digit := -1;
  // 已绑 Alt+1 → Bound
  Assert.AreEqual(csvBound, ResolveCiaoShortcut(Ord('1'), True, Mask, Digit));
  Assert.AreEqual(1, Digit);
  // 未绑 Alt+2 → Unbound（产品口径：仍回传已解析数字，Digit=2）
  Digit := -1;
  Assert.AreEqual(csvUnbound, ResolveCiaoShortcut(Ord('2'), True, Mask, Digit));
  Assert.AreEqual(2, Digit);
  // Alt+0/7/8 永不绑 → None
  Assert.AreEqual(csvNone, ResolveCiaoShortcut(Ord('0'), True, Mask, Digit));
  Assert.AreEqual(csvNone, ResolveCiaoShortcut(Ord('7'), True, Mask, Digit));
  Assert.AreEqual(csvNone, ResolveCiaoShortcut(Ord('8'), True, Mask, Digit));
  // 无 Alt → None
  Assert.AreEqual(csvNone, ResolveCiaoShortcut(Ord('1'), False, Mask, Digit));
  // 小键盘 Alt+9 数码键未绑 → Unbound（绑定后 Bound）
  Assert.AreEqual(csvUnbound, ResolveCiaoShortcut(VK_NUMPAD9, True, Mask, Digit));
  Mask := BindAltDigit(Mask, 9);
  Assert.AreEqual(csvBound, ResolveCiaoShortcut(VK_NUMPAD9, True, Mask, Digit));
  Assert.AreEqual(9, Digit);
end;

procedure TTestHbFivePiece.TestVariantStripAltPreviewOnly;
var
  Deck: THbChoiceDeck;
  Key: Word;
  Handled: Boolean;
begin
  Deck := THbChoiceDeck.Create(nil);
  try
    Deck.SetOptions(['甲案', '乙案', '丙案'], 1);
    Deck.LayoutMode := clmVariantStrip;
    Assert.IsTrue(Deck.BindCiaoAltShortcut(2));
    Assert.IsFalse(Deck.BindCiaoAltShortcut(2)); // 同手势不可双绑
    Assert.IsFalse(Deck.BindCiaoAltShortcut(8)); // Alt+8 永不绑
    Deck.OnVariantPreview := OnPreview;
    Deck.OnAction := OnAction;
    Key := Ord('2');
    Handled := Deck.HandleExternalKey(Key, [ssAlt]);
    Assert.IsTrue(Handled);
    Assert.AreEqual(0, Key);
    Assert.IsTrue(FPreviewCalled);
    Assert.AreEqual(1, FPreviewIndexSeen);
    Assert.AreEqual(1, Deck.PreviewIndex);
    Assert.IsFalse(FActionCalled); // 只预览不落选
  finally
    Deck.Free;
  end;
end;

procedure TTestHbFivePiece.TestVariantStripBareDigitStillSelects;
var
  Deck: THbChoiceDeck;
  Key: Word;
  Handled: Boolean;
begin
  Deck := THbChoiceDeck.Create(nil);
  try
    Deck.Width := 800;
    Deck.Height := 300;
    Deck.SetOptions(['甲案', '乙案', '丙案'], 1);
    Deck.LayoutMode := clmVariantStrip;
    Deck.OnVariantPreview := OnPreview;
    Deck.OnAction := OnAction;
    Key := Ord('3');
    Handled := Deck.HandleExternalKey(Key, []);
    Assert.IsTrue(Handled);
    Assert.IsTrue(FActionCalled); // 裸数字走默认落选路径不变
  finally
    Deck.Free;
  end;
end;

{ WP4 }

procedure TTestHbFivePiece.TestCapsuleOptionsCreateDefaults;
var
  Opt: THbSilentCapsuleOptions;
  F: TCustomForm;
begin
  F := TForm.Create(nil);
  try
    Opt := THbSilentCapsuleOptions.Create(F, '静默提示');
    Assert.AreSame(F, Opt.OwnerForm);
    Assert.AreEqual('静默提示', Opt.Text);
    Assert.AreEqual(14.0, Opt.TopOffsetDip, 0.001);
    Assert.AreEqual(560.0, Opt.MaxWidthDip, 0.001);
    Assert.AreEqual(ssInfo, Opt.Severity);
    Assert.AreEqual(0, Opt.AutoCloseSec);
  finally
    F.Free;
  end;
end;

procedure TTestHbFivePiece.TestOwnerCapsuleShowAndDismiss;
var
  F: TCustomForm;
  Id: string;
  Opt: THbSilentCapsuleOptions;
begin
  F := TForm.Create(nil);
  try
    F.Width := 900;
    F.Height := 600;
    F.Show;
    Application.ProcessMessages;
    Opt := THbSilentCapsuleOptions.Create(F, '顶部胶囊', ssInfo, 0, 14.0, 560.0);
    Id := THbToastStack.ShowOwnerCapsule(Opt);
    Assert.IsTrue(Id <> '');
    Assert.AreEqual(1, THbToastStack.CapsuleCount);
    THbToastStack.DismissOwnerCapsule(F);
    Assert.AreEqual(0, THbToastStack.CapsuleCount);
  finally
    THbToastStack.DismissOwnerCapsule(F);
    F.Free;
  end;
end;

procedure TTestHbFivePiece.TestCapsuleYieldForModalHides;
var
  F: TCustomForm;
  Opt: THbSilentCapsuleOptions;
  Caps: TList<THbSilentCapsule>;
  Cap: THbSilentCapsule;
  I: Integer;
begin
  F := TForm.Create(nil);
  try
    F.Width := 900;
    F.Height := 600;
    F.Show;
    Application.ProcessMessages;
    Opt := THbSilentCapsuleOptions.Create(F, '模态让步', ssWarn, 0, 14.0, 560.0);
    THbToastStack.ShowOwnerCapsule(Opt);
    Assert.AreEqual(1, THbToastStack.CapsuleCount);
    Caps := THbToastStack.CapsuleList;
    Cap := nil;
    for I := 0 to Caps.Count - 1 do
      if Caps[I].CapsuleId <> '' then Cap := Caps[I];
    Assert.IsNotNull(Cap);
    Assert.IsTrue(Cap.Visible);
    THbToastStack.YieldForModal; // 静态入口应隐藏胶囊
    Assert.IsFalse(Cap.Visible);
  finally
    THbToastStack.DismissOwnerCapsule(F);
    F.Free;
  end;
end;

{ WP5 }

procedure TTestHbFivePiece.TestFloatingOptionsTailDefaults;
var
  Opt: THbFloatingOptions;
begin
  Opt := THbFloatingOptions.DefaultOptions;
  Assert.IsFalse(Opt.OwnerBoundPopup);
  Assert.AreEqual(12.0, Opt.SnapThresholdDip, 0.001);
  Assert.IsFalse(Opt.BorderlessChrome);
  // PopupMode 为 VCL TForm 属性（037），非记录字段；OwnerBoundPopup 硬禁见 TestOwnerBoundPopupForbidsTopmost。
end;

procedure TTestHbFivePiece.TestSnapRectNearEdge;
var
  Work: TRect;
  Empty: TRect;
  R: TRect;
  Edges: THbSnapEdges;
begin
  Work := Rect(0, 0, 1920, 1040);
  Empty := Rect(0, 0, 0, 0);
  // 左沿 6px 内（阈值 12px）→ 吸到左边（规格版 SnapRectToTargets 只对齐边缘，不强制居中）
  R := SnapRectToTargets(Rect(6, 200, 406, 540), Work, Empty, 12, Edges);
  Assert.AreEqual(0, R.Left);
  Assert.AreEqual(200, R.Top);
  Assert.IsTrue(seWorkLeft in Edges);
  // 远离所有边 → 不动
  R := SnapRectToTargets(Rect(500, 300, 900, 640), Work, Empty, 12, Edges);
  Assert.AreEqual(500, R.Left);
  Assert.AreEqual(300, R.Top);
  Assert.IsTrue(Edges = []);
  // 阈值 0 → 不吸附
  R := SnapRectToTargets(Rect(6, 200, 406, 540), Work, Empty, 0, Edges);
  Assert.AreEqual(6, R.Left);
  // 150% DPI：阈值 12 DIP = 18px，距边 15px 命中（调用方已按真实 DPI 换算）
  R := SnapRectToTargets(Rect(15, 200, 415, 540), Work, Empty, 18, Edges);
  Assert.AreEqual(0, R.Left);
  // 主窗外缘磁吸：窗口左沿距主窗右沿 8px → 贴到主窗右沿
  R := SnapRectToTargets(Rect(908, 200, 1308, 540), Work, Rect(100, 100, 900, 700), 12, Edges);
  Assert.AreEqual(900, R.Left);
  Assert.IsTrue(seOwnerRight in Edges);
end;

procedure TTestHbFivePiece.TestSnapRectMultiMonitorNegative;
var
  Work: TRect;
  Empty: TRect;
  R: TRect;
  Edges: THbSnapEdges;
begin
  Empty := Rect(0, 0, 0, 0);
  // 左副屏工作区（负坐标）：窗口左沿距工作区左界 6px → 吸到 -1920
  Work := Rect(-1920, 0, 0, 1040);
  R := SnapRectToTargets(Rect(-1914, 200, -1514, 540), Work, Empty, 12, Edges);
  Assert.AreEqual(-1920, R.Left);
  Assert.AreEqual(200, R.Top);
  Assert.IsTrue(seWorkLeft in Edges);
  // Clamp 把越界窗拉回工作区且标题栏可见
  R := THbMonitorGuardMath.ClampWindowToWorkarea(
    Rect(-2400, 200, -2000, 500), Rect(-1920, 0, 0, 1040), 96);
  Assert.IsTrue(R.Right > -1920);
  Assert.AreEqual(400, R.Width);
end;

procedure TTestHbFivePiece.TestOwnerBoundPopupForbidsTopmost;
var
  F: THbFloatingForm;
  Opt: THbFloatingOptions;
  Owner: TCustomForm;
begin
  Owner := TForm.Create(nil);
  Owner.Width := 900;
  Owner.Height := 600;
  Owner.Left := 120;
  Owner.Top := 90;
  try
    OutputDebugString('');
    F := THbFloatingForm.CreateNew(nil, 0);
    try
      F.SetOwnerForm(Owner);
      Opt := THbFloatingOptions.DefaultOptions;
      Opt.OwnerBoundPopup := True;
      Opt.Topmost := True;
      Opt.NoActivate := False;
      F.ApplyOptions(Opt);
      Assert.IsFalse(F.Options.Topmost);
      Assert.IsTrue(F.Options.NoActivate);
      F.SetTopmost(True);
      Assert.IsFalse(F.Options.Topmost);
      // 窗口句柄风格：非 TOPMOST
      if F.HandleAllocated then
        Assert.IsTrue((NativeInt(GetWindowLongPtr(F.Handle, GWL_EXSTYLE)) and WS_EX_TOPMOST) = 0);
    finally
      F.Free;
    end;
  finally
    Owner.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbFivePiece);

end.
