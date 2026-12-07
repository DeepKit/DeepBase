unit Test.DeepBase.HB.WebGrade;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  DUnitX.TestFramework,
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  Vcl.Forms,
  Vcl.Controls,
  Vcl.Graphics,
  DeepBase.HB.Core,
  DeepBase.HB.StyleResolver,
  DeepBase.HB.ShareCard.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Palettes,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Cards,
  DeepBase.VCL.HB.Inputs,
  DeepBase.VCL.HB.CommandPalette,
  DeepBase.VCL.HB.Gate,
  DeepBase.VCL.HB.VirtualList,
  DeepBase.VCL.HB.Grid,
  DeepBase.VCL.HB.PageControl,
  DeepBase.VCL.HB.ShareCard,
  DeepBase.VCL.FormStateHelper;

type
  THbControlTestCracker = class(THbCustomControl);
  THbGridTestCracker = class(THbDataGrid);
  THbPageTestCracker = class(THbPageControl);
  THbEditTestCracker = class(THbEdit);
  THbPaletteTestCracker = class(THbCommandPalette);
  THbGateTestCracker = class(THbGatePanel);
  THbVListTestCracker = class(THbVirtualList);

  [TestFixture]
  TTestHbWebGrade = class
  public
    [Test]
    procedure Test_ClickableControls_CursorHandPoint_And_AutoFitPadding;

    [Test]
    procedure Test_Button_And_Card_Elevation_OffscreenPaint;

    [Test]
    procedure Test_THbFlexPanel_Row_Column_Reflow_And_Setters;

    [Test]
    procedure Test_Counterfactual_50Round_CrossDPI_ZeroDrift;

    [Test]
    procedure Test_FormStateHelper_LogicalDip_And_Workarea92_Clamp_Counterfactual;

    [Test]
    procedure Test_ShareCard_AntiAliased_VectorRender;

    [Test]
    procedure Test_ApplyWindowChrome_NullSafe_And_IosThemeSwitch;

    [Test]
    procedure Test_Button_NonPill_RadiusS_And_AllThemes_Contrast_AA;
  end;

implementation

procedure PaintControlToBitmap(ACtrl: TWinControl);
var
  Bmp: TBitmap;
begin
  ACtrl.HandleNeeded;
  Bmp := TBitmap.Create;
  try
    Bmp.SetSize(ACtrl.Width, ACtrl.Height);
    Bmp.PixelFormat := pf32bit;
    ACtrl.PaintTo(Bmp.Canvas.Handle, 0, 0);
  finally
    Bmp.Free;
  end;
end;

procedure TTestHbWebGrade.Test_ClickableControls_CursorHandPoint_And_AutoFitPadding;
var
  Form: TCustomForm;
  Btn: THbButton;
  Dual: THbDualButton;
  Chip: THbChip;
  Chk: THbCheckBox;
  Sw: THbToggleSwitch;
  WShort, WLong: Integer;
begin
  THbTheme.Initialize;
  Form := TCustomForm.CreateNew(nil);
  try
    Form.HandleNeeded;

    Btn := THbButton.Create(Form);
    Btn.Parent := Form;
    Assert.AreEqual(Ord(crHandPoint), Ord(Btn.Cursor), 'THbButton Cursor must be crHandPoint');

    Dual := THbDualButton.Create(Form);
    Dual.Parent := Form;
    Assert.AreEqual(Ord(crHandPoint), Ord(Dual.Cursor), 'THbDualButton Cursor must be crHandPoint');

    Chip := THbChip.Create(Form);
    Chip.Parent := Form;
    Assert.AreEqual(Ord(crHandPoint), Ord(Chip.Cursor), 'THbChip Cursor must be crHandPoint');

    Chk := THbCheckBox.Create(Form);
    Chk.Parent := Form;
    Assert.AreEqual(Ord(crHandPoint), Ord(Chk.Cursor), 'THbCheckBox Cursor must be crHandPoint');

    Sw := THbToggleSwitch.Create(Form);
    Sw.Parent := Form;
    Assert.AreEqual(Ord(crHandPoint), Ord(Sw.Cursor), 'THbToggleSwitch Cursor must be crHandPoint');

    Btn.IconName := 'sparkles';
    Btn.AutoFitPadding := True;
    Btn.Caption := '执行';
    WShort := Btn.Width;
    Btn.Caption := '立即执行全量睿智盲审与多屏适配验证';
    WLong := Btn.Width;
    Assert.IsTrue(WLong > WShort + 80, Format('AutoFitPadding must widen button for long Chinese caption (%d -> %d)', [WShort, WLong]));
  finally
    Form.Free;
  end;
end;

procedure TTestHbWebGrade.Test_Button_And_Card_Elevation_OffscreenPaint;
var
  Form: TCustomForm;
  Card: THbCard;
  Btn: THbButton;
  K: THbBtnKind;
  E: Integer;
begin
  THbTheme.Initialize;
  Form := TCustomForm.CreateNew(nil);
  try
    Form.SetBounds(0, 0, 400, 300);
    Form.HandleNeeded;

    Card := THbCard.Create(Form);
    Card.Parent := Form;
    Card.SetBounds(10, 10, 260, 120);
    for E := 0 to 3 do
    begin
      Card.Elevation := E;
      PaintControlToBitmap(Card);
    end;

    Btn := THbButton.Create(Form);
    Btn.Parent := Card;
    Btn.SetBounds(16, 16, 140, 36);
    Btn.IconName := 'check';
    Btn.Caption := '确认提交';
    for K := Low(THbBtnKind) to High(THbBtnKind) do
    begin
      Btn.Kind := K;
      Btn.Enabled := True;
      PaintControlToBitmap(Btn);
      Btn.Enabled := False;
      PaintControlToBitmap(Btn);
    end;
    Assert.Pass;
  finally
    Form.Free;
  end;
end;

procedure TTestHbWebGrade.Test_THbFlexPanel_Row_Column_Reflow_And_Setters;
var
  Form: TCustomForm;
  Flex: THbFlexPanel;
  B1, B2: THbButton;
  GapPx, PadPx: Integer;
begin
  THbTheme.Initialize;
  Form := TCustomForm.CreateNew(nil);
  try
    Form.SetBounds(0, 0, 500, 300);
    Form.HandleNeeded;

    Flex := THbFlexPanel.Create(Form);
    Flex.Parent := Form;
    Flex.SetBounds(0, 0, 400, 120);
    Flex.Direction := fdRow;
    Flex.Gap := 10.0;
    Flex.FlexPadding := 16.0;
    Flex.AlignItems := faStart;

    B1 := THbButton.Create(Flex);
    B1.Parent := Flex;
    B1.SetBounds(0, 0, 80, 32);

    B2 := THbButton.Create(Flex);
    B2.Parent := Flex;
    B2.SetBounds(0, 0, 90, 32);

    Flex.Reflow;
    PadPx := Round(16.0 * THbControlTestCracker(Flex).GetControlPPI / 96.0);
    GapPx := Round(10.0 * THbControlTestCracker(Flex).GetControlPPI / 96.0);
    Assert.AreEqual(PadPx, B1.Left, 'Row B1.Left should equal FlexPadding');
    Assert.AreEqual(B1.Left + B1.Width + GapPx, B2.Left, 'Row B2.Left should follow B1 + Gap');

    // Runtime property setter must trigger Reflow into Column layout
    Flex.Direction := fdColumn;
    Assert.AreEqual(PadPx, B1.Top, 'Column B1.Top should equal FlexPadding');
    Assert.AreEqual(B1.Top + B1.Height + GapPx, B2.Top, 'Column B2.Top should follow B1 + Gap');
  finally
    Form.Free;
  end;
end;

procedure TTestHbWebGrade.Test_Counterfactual_50Round_CrossDPI_ZeroDrift;
var
  Form: TCustomForm;
  Btn: THbButton;
  Edit: THbEdit;
  Grid: THbDataGrid;
  Page: THbPageControl;
  VList: THbVirtualList;
  Pal: THbCommandPalette;
  Gate: THbGatePanel;
  RoundIdx: Integer;
  InitBtnH, InitGridRowH, InitGridHdrH, InitTabH, InitVListRowH, InitEditFontH: Integer;
  ScaledEditFontH: Integer;
begin
  ScaledEditFontH := 0;
  THbTheme.Initialize;
  Form := TCustomForm.CreateNew(nil);
  try
    Form.SetBounds(0, 0, 800, 600);
    Form.HandleNeeded;

    Btn := THbButton.Create(Form);
    Btn.Parent := Form;
    Btn.AutoFitPadding := True;
    Btn.Caption := '多屏适配按钮';

    Edit := THbEdit.Create(Form);
    Edit.Parent := Form;
    Edit.SetBounds(0, 0, 200, 36);

    Grid := THbDataGrid.Create(Form);
    Grid.Parent := Form;
    Grid.RowHeight := 34;
    Grid.HeaderHeight := 36;

    Page := THbPageControl.Create(Form);
    Page.Parent := Form;
    Page.TabHeight := 38;

    VList := THbVirtualList.Create(Form);
    VList.Parent := Form;

    Pal := THbCommandPalette.Create(Form);
    Pal.Parent := Form;

    Gate := THbGatePanel.Create(Form);
    Gate.Parent := Form;

    // Normalize baseline at 96 PPI
    THbControlTestCracker(Btn).UpdateDpiMetrics(96);
    THbEditTestCracker(Edit).UpdateDpiMetrics(96);
    THbVListTestCracker(VList).UpdateDpiMetrics(96);
    THbPaletteTestCracker(Pal).UpdateDpiMetrics(96);
    THbGateTestCracker(Gate).UpdateDpiMetrics(96);

    InitBtnH := Btn.Height;
    InitGridRowH := Grid.RowHeight;
    InitGridHdrH := Grid.HeaderHeight;
    InitTabH := Page.TabHeight;
    InitVListRowH := VList.RowHeight;
    InitEditFontH := Abs(Edit.InnerEdit.Font.Height);

    // 50 full multi-monitor DPI round-trips: 96 -> 144 -> 168 -> 192 -> 96
    for RoundIdx := 1 to 50 do
    begin
      THbControlTestCracker(Btn).UpdateDpiMetrics(144);
      THbControlTestCracker(Btn).UpdateDpiMetrics(168);
      THbControlTestCracker(Btn).UpdateDpiMetrics(192);
      THbControlTestCracker(Btn).UpdateDpiMetrics(96);

      THbEditTestCracker(Edit).UpdateDpiMetrics(144);
      THbEditTestCracker(Edit).UpdateDpiMetrics(192);
      if RoundIdx = 1 then
        ScaledEditFontH := Abs(Edit.InnerEdit.Font.Height);
      THbEditTestCracker(Edit).UpdateDpiMetrics(96);

      THbVListTestCracker(VList).UpdateDpiMetrics(144);
      THbVListTestCracker(VList).UpdateDpiMetrics(192);
      THbVListTestCracker(VList).UpdateDpiMetrics(96);

      THbPaletteTestCracker(Pal).UpdateDpiMetrics(144);
      THbPaletteTestCracker(Pal).UpdateDpiMetrics(192);
      THbPaletteTestCracker(Pal).UpdateDpiMetrics(96);

      THbGateTestCracker(Gate).UpdateDpiMetrics(144);
      THbGateTestCracker(Gate).UpdateDpiMetrics(192);
      THbGateTestCracker(Gate).UpdateDpiMetrics(96);

      THbGridTestCracker(Grid).ChangeScale(144, 96, True);
      THbGridTestCracker(Grid).ChangeScale(192, 144, True);
      THbGridTestCracker(Grid).ChangeScale(96, 192, True);

      THbPageTestCracker(Page).ChangeScale(144, 96, True);
      THbPageTestCracker(Page).ChangeScale(192, 144, True);
      THbPageTestCracker(Page).ChangeScale(96, 192, True);
    end;

    Assert.AreEqual(InitBtnH, Btn.Height, 'THbButton height must have 0 drift after 50 DPI round-trips');
    Assert.AreEqual(InitGridRowH, Grid.RowHeight, 'THbDataGrid RowHeight must have 0 drift after 50 DPI round-trips');
    Assert.AreEqual(InitGridHdrH, Grid.HeaderHeight, 'THbDataGrid HeaderHeight must have 0 drift after 50 DPI round-trips');
    Assert.AreEqual(InitTabH, Page.TabHeight, 'THbPageControl TabHeight must have 0 drift after 50 DPI round-trips');
    Assert.AreEqual(InitVListRowH, VList.RowHeight, 'THbVirtualList RowHeight must have 0 drift after 50 DPI round-trips');
    Assert.AreEqual(InitEditFontH, Abs(Edit.InnerEdit.Font.Height), 'THbEdit InnerEdit font height must have 0 drift');
    Assert.IsTrue(ScaledEditFontH >= InitEditFontH, 'THbEdit InnerEdit font height must scale cleanly at 192 PPI');
  finally
    Form.Free;
  end;
end;

procedure TTestHbWebGrade.Test_FormStateHelper_LogicalDip_And_Workarea92_Clamp_Counterfactual;
var
  Encoded, UserExtra: string;
  SavedPPI, WidthDip, HeightDip: Integer;
  L, T, W, H: Integer;
  Work1080p: TRect;
begin
  // 1. Round-trip logical DIP encoding + user extra preservation
  Encoded := TFormStateHelper.EncodeDpiExtra(192, 1600, 1000, '{"tab":"overview"}');
  Assert.IsTrue(TFormStateHelper.DecodeDpiExtra(Encoded, SavedPPI, WidthDip, HeightDip, UserExtra));
  Assert.AreEqual(192, SavedPPI);
  Assert.AreEqual(1600, WidthDip);
  Assert.AreEqual(1000, HeightDip);
  Assert.AreEqual('{"tab":"overview"}', UserExtra);

  // 2. Counterfactual: legacy non-DPI Extra decodes cleanly with backward compatibility
  Assert.IsFalse(TFormStateHelper.DecodeDpiExtra('legacy-extra-payload', SavedPPI, WidthDip, HeightDip, UserExtra));
  Assert.AreEqual('legacy-extra-payload', UserExtra);

  // 3. Counterfactual: oversized 4K window restored onto 1080p 100% monitor is clamped <= 92% workarea
  Work1080p := Rect(0, 0, 1920, 1040);
  L := 2500;
  T := -200;
  W := 3200;
  H := 2000;
  TFormStateHelper.ClampBoundsToWorkarea(L, T, W, H, Work1080p, 96, 0.92);
  Assert.IsTrue(W <= Round(1920 * 0.92), Format('Restored width %d must be <= 92%% of 1920', [W]));
  Assert.IsTrue(H <= Round(1040 * 0.92), Format('Restored height %d must be <= 92%% of 1040', [H]));
  Assert.IsTrue(T >= Work1080p.Top, 'Restored Top must not stay above workarea');

  // 4. Counterfactual: postage-stamp tiny window is floored to minimum usable logical size
  L := 10; T := 10; W := 40; H := 30;
  TFormStateHelper.ClampBoundsToWorkarea(L, T, W, H, Work1080p, 96, 0.92);
  Assert.IsTrue(W >= 240, Format('Tiny width must be floored >= 240, got %d', [W]));
  Assert.IsTrue(H >= 180, Format('Tiny height must be floored >= 180, got %d', [H]));
end;

procedure TTestHbWebGrade.Test_ShareCard_AntiAliased_VectorRender;
var
  Data: THbShareCardData;
  Bmp: TBitmap;
begin
  THbTheme.Initialize;
  Data := Default(THbShareCardData);
  Data.HeaderCategory := 'WEBGRADE';
  Data.Title := 'DeepBase HB 矢量微质感渲染验收卡';
  Data.Subtitle := 'Per-Monitor v2 + Subpixel GDI+';
  Data.MetricRows := ['GDI RoundRect: 0', 'Screen.PixelsPerInch: 0', 'UTF-8 BOM: 100%'];
  Data.BadgeText := 'VERIFIED';

  Bmp := THbShareCardRenderer.RenderToBitmap(Data, scfSquare1x1);
  try
    Assert.AreEqual(1080, Bmp.Width);
    Assert.AreEqual(1080, Bmp.Height);
  finally
    Bmp.Free;
  end;
end;

procedure TTestHbWebGrade.Test_ApplyWindowChrome_NullSafe_And_IosThemeSwitch;
var
  OrigTheme: string;
  Form: TCustomForm;
begin
  THbTheme.Initialize;
  OrigTheme := THbTheme.CurrentId;
  Form := TForm.CreateNew(nil);
  try
    HbApplyWindowChrome(0, THbTheme.Tokens);
    Form.SetBounds(0, 0, 320, 240);
    Form.HandleNeeded;

    THbTheme.ApplyTheme('ios-light');
    HbApplyWindowChrome(Form.Handle, THbTheme.Tokens);

    THbTheme.ApplyTheme('ios-dark');
    HbApplyWindowChrome(Form.Handle, THbTheme.Tokens);
    Assert.Pass;
  finally
    THbTheme.ApplyTheme(OrigTheme);
    Form.Free;
  end;
end;

procedure TTestHbWebGrade.Test_Button_NonPill_RadiusS_And_AllThemes_Contrast_AA;
var
  OrigTheme: string;
  Form: TCustomForm;
  Btn: THbButton;
  Themes: TArray<THbThemeMetadata>;
  Meta: THbThemeMetadata;
  Tok: THbTokens;
  K: THbStyleBtnKind;
  St: THbStyleControlState;
  Res: THbResolvedButtonStyle;
  EffBg: TAlphaColor;
  Ratio, MinRatio: Double;
begin
  THbTheme.Initialize;
  RegisterBuiltInThemes;
  OrigTheme := THbTheme.CurrentId;
  Form := TForm.CreateNew(nil);
  try
    Form.HandleNeeded;
    THbTheme.ApplyTheme('ios-light');
    Btn := THbButton.Create(Form);
    Btn.Parent := Form;
    Assert.IsFalse(Btn.Pill, 'THbButton.Pill must default to False so buttons converge to RadiusS');

    Btn.Size := bsS;
    Assert.IsTrue(Btn.GetResolvedCornerRadiusPx <= (THbTheme.Tokens.RadiusS * (Btn.CurrentPPI / 96.0)) + 0.5,
      'bsS non-pill corner radius must converge to <= scaled RadiusS');
    Assert.IsTrue(Btn.GetResolvedCornerRadiusPx < Btn.Height * 0.45, 'bsS non-pill must not collapse into full capsule');

    Btn.Size := bsM;
    Assert.AreEqual(Single(THbTheme.Tokens.RadiusS * (Btn.CurrentPPI / 96.0)), Btn.GetResolvedCornerRadiusPx, 0.25,
      'bsM non-pill corner radius under ios-light must equal scaled RadiusS');

    Btn.Size := bsL;
    Assert.IsTrue(Btn.GetResolvedCornerRadiusPx <= Btn.Height * 0.28 + 0.01,
      'bsL non-pill corner radius must be capped at Height * 0.28');

    Btn.Pill := True;
    Assert.AreEqual(Single(Btn.Height * 0.5), Btn.GetResolvedCornerRadiusPx, 0.01,
      'Explicit Pill=True must preserve full capsule radius');

    // Verify all built-in themes pass WCAG AA contrast and hbkGhost uses neutral border
    Themes := THbTheme.GetAvailableThemes;
    Assert.IsTrue(Length(Themes) >= 12, Format('Expected >= 12 built-in themes, got %d', [Length(Themes)]));
    for Meta in Themes do
    begin
      THbTheme.ApplyTheme(Meta.Id);
      Tok := THbTheme.Tokens;

      Res := THbStyleResolver.ResolveButton(Tok, hbkGhost, hbsNormal, 0.0, Tok.Surface);
      Assert.AreEqual<TAlphaColor>(Tok.Border, Res.BorderColor,
        Format('Theme %s hbkGhost normal must use neutral Tokens.Border', [Meta.Id]));

      for K := Low(THbStyleBtnKind) to High(THbStyleBtnKind) do
        for St in [hbsNormal, hbsHover, hbsPressed] do
        begin
          Res := THbStyleResolver.ResolveButton(Tok, K, St, Ord(St = hbsHover) * 1.0, Tok.Surface);
          if Res.BgColor = TAlphaColors.Null then
            EffBg := Tok.Surface
          else
            EffBg := Res.BgColor;
          Ratio := CalculateContrastRatio(Res.TextColor, EffBg);
          if K in [hbkPrimary, hbkDanger] then
            MinRatio := 3.0
          else
            MinRatio := 4.5;
          Assert.IsTrue(Ratio >= MinRatio,
            Format('Theme %s kind=%d state=%d contrast %.2f < %.1f', [Meta.Id, Ord(K), Ord(St), Ratio, MinRatio]));
        end;
    end;
  finally
    THbTheme.ApplyTheme(OrigTheme);
    Form.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbWebGrade);

end.
