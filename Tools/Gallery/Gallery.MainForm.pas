{ ============================================================================
  Gallery.MainForm - DeepBase VCL HB 全量组件交互展厅
  - 覆盖 8 大类 35+ 活体交互 HB 组件，原生 PerMonitorV2 HiDPI 自适应
  - 顶栏支持 12 套内置主题、舒适/紧凑密度、全局禁用态切换与实时 WCAG AA/DPI 状态
  - 支持命令行 --page <cat_id> 与 --capture-all <dir> 自动导出全部 8 页实屏截图
  ============================================================================ }

unit Gallery.MainForm;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  System.Types,
  System.UITypes,
  System.UIConsts,
  System.IOUtils,
  System.Generics.Collections,
  System.Generics.Defaults,
  Winapi.Windows,
  Winapi.Messages,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  Vcl.Graphics,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.Dialogs,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Vcl.Imaging.pngimage,
  DeepBase.HB.Core,
  DeepBase.HB.DataState.Types,
  DeepBase.HB.VirtualList.Types,
  DeepBase.HB.Grid.Types,
  DeepBase.HB.Waterfall.Types,
  DeepBase.HB.Dialogs.Types,
  DeepBase.HB.Choice.Types,
  DeepBase.HB.CommandPalette.Types,
  DeepBase.HB.Gate.Types,
  DeepBase.HB.AI.Types,
  DeepBase.HB.Terminal.Types,
  DeepBase.HB.Voice.Types,
  DeepBase.HB.WebView.Types,
  DeepBase.HB.StatusStrip.Types,
  DeepBase.HB.Breadcrumb.Types,
  DeepBase.HB.Drawer.Types,
  DeepBase.HB.WorkspacePreset.Types,
  DeepBase.HB.Menu.Types,
  DeepBase.HB.Timeline.Types,
  DeepBase.HB.Command.Router,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Palettes,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Cards,
  DeepBase.VCL.HB.Inputs,
  DeepBase.VCL.HB.Text,
  DeepBase.VCL.HB.Status,
  DeepBase.VCL.HB.Glass,
  DeepBase.VCL.HB.NavTree,
  DeepBase.VCL.HB.PageControl,
  DeepBase.VCL.HB.SectionHost,
  DeepBase.VCL.HB.Splitter,
  DeepBase.VCL.HB.VirtualList,
  DeepBase.VCL.HB.Grid,
  DeepBase.VCL.HB.Waterfall,
  DeepBase.VCL.HB.Dialogs,
  DeepBase.VCL.HB.Choice,
  DeepBase.VCL.HB.CommandPalette,
  DeepBase.VCL.HB.Gate,
  DeepBase.VCL.HB.AI,
  DeepBase.VCL.HB.Terminal,
  DeepBase.VCL.HB.Voice,
  DeepBase.VCL.HB.WebViewHost,
  DeepBase.VCL.HB.StatusStrip,
  DeepBase.VCL.HB.Breadcrumb,
  DeepBase.VCL.HB.Drawer,
  DeepBase.VCL.HB.WorkspacePreset,
  DeepBase.VCL.HB.Menu,
  DeepBase.VCL.HB.Timeline,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.HB.Filmstrip.Types,
  DeepBase.HB.Floating.Types,
  DeepBase.VCL.HB.ResponsiveHost,
  DeepBase.VCL.HB.Filmstrip,
  DeepBase.VCL.HB.Floating,
  DeepBase.VCL.HB.ToastStack,
  DeepBase.VCL.HB.Splash;

type
  TGalleryMainForm = class(TForm)
  public
    procedure BeforeDestruction; override;
  protected
    procedure DoCreate; override;
    procedure DoShow; override;
    procedure DoDestroy; override;
  private
    FTopBar: TPanel;
    FTopBarDivider: TPanel;
    FLblTheme: TLabel;
    FCmbTheme: THbComboBox;
    FLblDensity: TLabel;
    FCmbDensity: THbComboBox;
    FChkDisablePreview: THbCheckBox;
    FLblWcag: TLabel;

    FNavTree: THbNavTree;
    FContentHost: TPanel;
    FPages: array[0..9] of TPanel;
    FPageIds: array[0..9] of string;
    FActivePageIndex: Integer;
    FAppliedDensity: THbDensity;
    FDensityBaseBounds: TDictionary<TControl, TRect>;

    // Interactive references for Data page, Voice page & WO-053 Workbench 7-piece page
    FVirtualList: THbVirtualList;
    FDataGrid: THbDataGrid;
    FGridRows: TArray<TArray<string>>;
    FVoiceWave: THbVoiceWaveform;
    FLblFeedback: THbText;
    FWbDrawer: THbDrawer;
    FWbDrawerContent: TPanel;
    FWbGrid: THbDataGrid;
    FWbTimeline: THbTimelineStrip;
    FWbRouter: THbCommandRouter;

    // Optional automated screenshot capture
    FCaptureDir: string;
    FCapturePageFile: string;
    FCapture4ShotDir: string;
    FCapture4Step: Integer;
    FTargetDpi: Integer;
    FCaptureIndex: Integer;
    FCaptureTimer: TTimer;
    FInitialPageId: string;
    FInitialThemeId: string;
    FInitialDensity: THbDensity;
    FFiveHost: THbResponsiveHost;
    FFiveFloat: THbFloatingForm;
    FCapturePageTimer: TTimer;
    FForcePPI: Integer;

    function S(ADip: Integer): Integer;
    procedure BuildTopBar;
    procedure BuildNavAndPages;
    procedure CaptureDensityBaseBounds(AContainer: TWinControl);
    procedure ApplyDensityLayout;
    procedure SyncThemeTree(AContainer: TWinControl; ASurf, AAlt, AInk: TColor);
    function CreateScrollPage(AIndex: Integer; const AId, ATitle, ASubtitle: string): TScrollBox;
    function CreateDirectPage(AIndex: Integer; const AId, ATitle, ASubtitle: string): TPanel;
    procedure BuildPageControls(AIndex: Integer);
    procedure BuildPageInputs(AIndex: Integer);
    procedure BuildPageCards(AIndex: Integer);
    procedure BuildPageData(AIndex: Integer);
    procedure BuildPageWaterfall(AIndex: Integer);
    procedure BuildPageShell(AIndex: Integer);
    procedure BuildPageFlows(AIndex: Integer);
    procedure BuildPageAiVoice(AIndex: Integer);
    procedure BuildPageWorkbench7(AIndex: Integer);
    procedure OnWbOpenDrawerClick(Sender: TObject);
    procedure OnWbGridGetCellText(Sender: TObject; ARow, ACol: Integer; var AValue: string);
    procedure OnWbGridDrawCell(Sender: TObject; AGraphics: TGPGraphics;
      const ACtx: THbDrawCellContext; var AHandled: Boolean);
    procedure BuildPageFivePiece(AIndex: Integer);
    procedure ShowFivePieceOverlays(AVisible: Boolean);
    procedure OnFiveCapsuleClick(Sender: TObject);
    procedure OnFiveFloatClick(Sender: TObject);
    procedure OnFiveSwapClick(Sender: TObject);
    procedure OnCapturePageTimer(Sender: TObject);

    procedure ShowPageById(const AId: string);
    procedure ApplyPreviewEnabled(AContainer: TWinControl; AEnabled: Boolean);
    procedure OnNavSelect(Sender: TObject; const ANodeId: string);
    procedure OnThemeComboChange(Sender: TObject);
    procedure OnDensityComboChange(Sender: TObject);
    procedure OnDisablePreviewChange(Sender: TObject);
    procedure OnThemeChanged(Sender: TObject);
    procedure UpdateWcagLabel;
    procedure OnGridGetCellText(Sender: TObject; ARow, ACol: Integer; var AValue: string);
    procedure OnDataStateBtnClick(Sender: TObject);
    procedure OnVoiceToggleClick(Sender: TObject);
    procedure OnCaptureTimer(Sender: TObject);
    procedure ParseCommandLine;
  public
  end;

var
  GalleryMainForm: TGalleryMainForm;

implementation

uses
  Gallery.SampleBuilders;

{$R *.dfm}

function PrintWindow(hwnd: HWND; hdcBlt: HDC; nFlags: UINT): BOOL; stdcall; external 'user32.dll';

const
  THEME_IDS: array[0..11] of string = (
    'ios-light', 'ios-dark',
    'huanjin-gold', 'huanjin-night', 'deeparw-indigo', 'admin-graphite',
    'jade-emerald', 'rose-clay', 'frost-contrast', 'ocean-deep',
    'violet-dusk', 'tea-green'
  );

  THEME_NAMES: array[0..11] of string = (
    'iOS·浅 (默认亮色)', 'iOS·深 (深色联动)',
    '暖金·曜 (经典暖金)', '墨金·夜 (暗色沉浸)', '数脉·靛 (科技商务)', '玄石·极 (中台后台)',
    '翠微·碧 (生机健康)', '赤陶·暮 (温暖消费)', '凝霜·素 (高对比可读)', '沧海·蓝 (企业稳健)',
    '紫暮·夜 (典雅智能)', '茶青·韵 (自然雅致)'
  );

function TGalleryMainForm.S(ADip: Integer): Integer;
var
  LPpi: Integer;
begin
  LPpi := Max(96, CurrentPPI);
  Result := MulDiv(ADip, LPpi, 96);
end;

procedure TGalleryMainForm.ParseCommandLine;
var
  I: Integer;
begin
  FInitialPageId := 'cat_controls';
  FInitialThemeId := 'ios-light';
  FInitialDensity := hdComfortable;
  FCaptureDir := '';
  FCapturePageFile := '';
  FCapture4ShotDir := '';
  FCapture4Step := 0;
  FTargetDpi := 0;
  FForcePPI := 0;
  I := 1;
  while I <= ParamCount do
  begin
    if SameText(ParamStr(I), '--page') and (I < ParamCount) then
    begin
      FInitialPageId := ParamStr(I + 1);
      Inc(I, 2);
    end
    else if SameText(ParamStr(I), '--theme') and (I < ParamCount) then
    begin
      FInitialThemeId := ParamStr(I + 1);
      Inc(I, 2);
    end
    else if SameText(ParamStr(I), '--density') and (I < ParamCount) then
    begin
      if SameText(ParamStr(I + 1), 'compact') then
        FInitialDensity := hdCompact
      else
        FInitialDensity := hdComfortable;
      Inc(I, 2);
    end
    else if SameText(ParamStr(I), '--capture-all') and (I < ParamCount) then
    begin
      FCaptureDir := ParamStr(I + 1);
      Inc(I, 2);
    end
    else if SameText(ParamStr(I), '--capture-page') and (I < ParamCount) then
    begin
      FCapturePageFile := ParamStr(I + 1);
      Inc(I, 2);
    end
    else if SameText(ParamStr(I), '--capture-wo053-4shot') and (I < ParamCount) then
    begin
      FCapture4ShotDir := ParamStr(I + 1);
      FInitialPageId := 'cat_workbench7';
      FInitialThemeId := 'ios-light';
      Inc(I, 2);
    end
    else if SameText(ParamStr(I), '--dpi') and (I < ParamCount) then
    begin
      FTargetDpi := StrToIntDef(ParamStr(I + 1), 0);
      Inc(I, 2);
    end
    else if SameText(ParamStr(I), '--force-ppi') and (I < ParamCount) then
    begin
      FForcePPI := StrToIntDef(ParamStr(I + 1), 0);
      Inc(I, 2);
    end
    else
      Inc(I);
  end;
end;

procedure TGalleryMainForm.DoCreate;
var
  LWork: TRect;
  LW, LH: Integer;
begin
  inherited DoCreate;
  FDensityBaseBounds := TDictionary<TControl, TRect>.Create;
  RegisterBuiltInThemes;
  ParseCommandLine;
  FAppliedDensity := hdComfortable;
  THbTheme.ApplyTheme(FInitialThemeId, FInitialDensity);

  Caption := 'DeepBase VCL HB 全量组件交互展厅 (9 大类 · PerMonitorV2 HiDPI)';
  LWork := Monitor.WorkareaRect;
  LW := Min(LWork.Width - S(40), S(1320));
  LH := Min(LWork.Height - S(40), S(840));
  SetBounds(
    LWork.Left + Max(0, (LWork.Width - LW) div 2),
    LWork.Top + Max(0, (LWork.Height - LH) div 2),
    LW, LH
  );

  THbTheme.AddListener(OnThemeChanged);

  BuildTopBar;
  BuildNavAndPages;
  OnThemeChanged(Self);
  ShowPageById(FInitialPageId);
end;

procedure TGalleryMainForm.DoShow;
var
  LWork: TRect;
begin
  inherited DoShow;
  if (FTargetDpi >= 96) and (FTargetDpi <> CurrentPPI) then
  begin
    ScaleForPPI(FTargetDpi);
    UpdateWcagLabel;
  end
  else if (FForcePPI > 0) and (FForcePPI <> PixelsPerInch) then
  begin
    ScaleForPPI(FForcePPI);
    LWork := Monitor.WorkareaRect;
    if Left < LWork.Left then Left := LWork.Left;
    if Top < LWork.Top then Top := LWork.Top;
    if Left + Width > LWork.Right then Left := Max(LWork.Left, LWork.Right - Width);
    if Top + Height > LWork.Bottom then Top := Max(LWork.Top, LWork.Bottom - Height);
  end;
  OnThemeChanged(Self);
  if FCapture4ShotDir <> '' then
  begin
    ForceDirectories(FCapture4ShotDir);
    FCapture4Step := 0;
    THbTheme.ApplyTheme('ios-light', hdComfortable);
    ShowPageById('cat_workbench7');
    FCaptureTimer := TTimer.Create(Self);
    FCaptureTimer.Interval := 600;
    FCaptureTimer.OnTimer := OnCaptureTimer;
    FCaptureTimer.Enabled := True;
  end
  else if FCapturePageFile <> '' then
  begin
    ForceDirectories(ExtractFilePath(FCapturePageFile));
    ShowPageById(FInitialPageId);
    if SameText(FInitialPageId, 'cat_fivepiece') then
    begin
      FCapturePageTimer := TTimer.Create(Self);
      FCapturePageTimer.Interval := 900;
      FCapturePageTimer.OnTimer := OnCapturePageTimer;
      FCapturePageTimer.Enabled := True;
    end
    else
    begin
      FCaptureTimer := TTimer.Create(Self);
      FCaptureTimer.Interval := 550;
      FCaptureTimer.OnTimer := OnCaptureTimer;
      FCaptureTimer.Enabled := True;
    end;
  end
  else if FCaptureDir <> '' then
  begin
    ForceDirectories(FCaptureDir);
    FCaptureIndex := 0;
    ShowPageById(FPageIds[0]);
    FCaptureTimer := TTimer.Create(Self);
    FCaptureTimer.Interval := 450;
    FCaptureTimer.OnTimer := OnCaptureTimer;
    FCaptureTimer.Enabled := True;
  end;
end;

procedure TGalleryMainForm.BeforeDestruction;
begin
  if Assigned(FCaptureTimer) then
    FCaptureTimer.Enabled := False;
  THbTheme.RemoveListener(OnThemeChanged);
  try
    ActiveControl := nil;
  except
  end;
  inherited BeforeDestruction;
end;

procedure TGalleryMainForm.DoDestroy;
begin
  if Assigned(FCaptureTimer) then
    FCaptureTimer.Enabled := False;
  THbTheme.RemoveListener(OnThemeChanged);
  FreeAndNil(FWbRouter);
  FreeAndNil(FDensityBaseBounds);
  inherited DoDestroy;
end;

procedure TGalleryMainForm.OnCaptureTimer(Sender: TObject);
const
  SHOT_NAMES: array[0..3] of string = (
    'wo053_gallery_ios-light_100dpi.png',
    'wo053_gallery_ios-light_150dpi.png',
    'wo053_gallery_ios-dark_100dpi.png',
    'wo053_gallery_ios-dark_150dpi.png'
  );
var
  LBmp: TBitmap;
  LPng: TPngImage;
  LOutFile: string;
begin
  FCaptureTimer.Enabled := False;
  try
    if FCapture4ShotDir <> '' then
    begin
      LOutFile := TPath.Combine(FCapture4ShotDir, SHOT_NAMES[FCapture4Step]);
      LBmp := TBitmap.Create;
      LPng := TPngImage.Create;
      try
        Update;
        Application.ProcessMessages;
        LBmp.PixelFormat := pf32bit;
        LBmp.SetSize(ClientWidth, ClientHeight);
        LBmp.Canvas.Brush.Color := Color;
        LBmp.Canvas.FillRect(Rect(0, 0, LBmp.Width, LBmp.Height));
        PaintTo(LBmp.Canvas.Handle, 0, 0);
        LPng.Assign(LBmp);
        LPng.SaveToFile(LOutFile);
      finally
        LPng.Free;
        LBmp.Free;
      end;
      Inc(FCapture4Step);
      case FCapture4Step of
        1: begin ScaleForPPI(144); SetBounds(Left, Top, MulDiv(1320, 144, 96), MulDiv(840, 144, 96)); OnThemeChanged(Self); Realign; FCaptureTimer.Enabled := True; end;
        2: begin ScaleForPPI(96); SetBounds(Left, Top, 1320, 840); THbTheme.ApplyTheme('ios-dark', hdComfortable); OnThemeChanged(Self); Realign; FCaptureTimer.Enabled := True; end;
        3: begin ScaleForPPI(144); SetBounds(Left, Top, MulDiv(1320, 144, 96), MulDiv(840, 144, 96)); OnThemeChanged(Self); Realign; FCaptureTimer.Enabled := True; end;
        else Close;
      end;
      Exit;
    end;

    Update;
    Application.ProcessMessages;
    LBmp := TBitmap.Create;
    LPng := TPngImage.Create;
    try
      LBmp.PixelFormat := pf32bit;
      LBmp.SetSize(Width, Height);
      PrintWindow(Handle, LBmp.Canvas.Handle, 2);
      LPng.Assign(LBmp);
      if FCapturePageFile <> '' then
        LOutFile := FCapturePageFile
      else
        LOutFile := TPath.Combine(FCaptureDir,
          Format('%.2d_%s.png', [FCaptureIndex + 1, FPageIds[FCaptureIndex]]));
      LPng.SaveToFile(LOutFile);
    finally
      LPng.Free;
      LBmp.Free;
    end;

    if FCapturePageFile <> '' then
    begin
      Close;
      Exit;
    end;

    Inc(FCaptureIndex);
    if FCaptureIndex <= High(FPageIds) then
    begin
      ShowPageById(FPageIds[FCaptureIndex]);
      FCaptureTimer.Enabled := True;
    end
    else
      Close;
  except
    Close;
  end;
end;

procedure TGalleryMainForm.BuildTopBar;
var
  I: Integer;
begin
  FTopBar := TPanel.Create(Self);
  FTopBar.Parent := Self;
  FTopBar.Align := alTop;
  FTopBar.Height := S(54);
  FTopBar.BevelOuter := bvNone;
  FTopBar.ParentBackground := False;

  FTopBarDivider := TPanel.Create(Self);
  FTopBarDivider.Parent := FTopBar;
  FTopBarDivider.Align := alBottom;
  FTopBarDivider.Height := 1;
  FTopBarDivider.BevelOuter := bvNone;
  FTopBarDivider.ParentBackground := False;

  FLblTheme := TLabel.Create(Self);
  FLblTheme.Parent := FTopBar;
  FLblTheme.Transparent := True;
  FLblTheme.Caption := '主题:';
  FLblTheme.SetBounds(S(16), S(17), S(44), S(22));

  FCmbTheme := THbComboBox.Create(Self);
  FCmbTheme.Parent := FTopBar;
  FCmbTheme.SetBounds(S(64), S(11), S(186), S(32));
  for I := Low(THEME_NAMES) to High(THEME_NAMES) do
    FCmbTheme.AddItem(THEME_NAMES[I]);
  FCmbTheme.ItemIndex := 0;
  FCmbTheme.OnChange := OnThemeComboChange;

  FLblDensity := TLabel.Create(Self);
  FLblDensity.Parent := FTopBar;
  FLblDensity.Transparent := True;
  FLblDensity.Caption := '密度:';
  FLblDensity.SetBounds(S(268), S(17), S(44), S(22));

  FCmbDensity := THbComboBox.Create(Self);
  FCmbDensity.Parent := FTopBar;
  FCmbDensity.SetBounds(S(314), S(11), S(124), S(32));
  FCmbDensity.AddItem('舒适 (默认)');
  FCmbDensity.AddItem('紧凑 (小屏)');
  FCmbDensity.ItemIndex := 0;
  FCmbDensity.OnChange := OnDensityComboChange;

  FChkDisablePreview := THbCheckBox.Create(Self);
  FChkDisablePreview.Parent := FTopBar;
  FChkDisablePreview.Caption := '预览禁用态 (40% Alpha)';
  FChkDisablePreview.SetBounds(S(452), S(13), S(236), S(28));
  FChkDisablePreview.OnChange := OnDisablePreviewChange;

  FLblWcag := TLabel.Create(Self);
  FLblWcag.Parent := FTopBar;
  FLblWcag.Transparent := True;
  FLblWcag.SetBounds(S(702), S(17), S(560), S(22));
  FLblWcag.Font.Style := [fsBold];
end;

procedure TGalleryMainForm.BuildNavAndPages;
begin
  FNavTree := THbNavTree.Create(Self);
  FNavTree.Parent := Self;
  FNavTree.Align := alLeft;
  FNavTree.ExpandedWidth := 230;
  FNavTree.Width := S(230);
  FNavTree.AddSection('HB 组件总览 (9 大类)');
  FNavTree.AddItem('cat_controls',  '1. 基础与反馈',   '12');
  FNavTree.AddItem('cat_inputs',    '2. 表单与输入',   '5');
  FNavTree.AddItem('cat_cards',     '3. 卡片与玻璃',   '5');
  FNavTree.AddDivider;
  FNavTree.AddSection('数据与壳层');
  FNavTree.AddItem('cat_data',      '4. 列表与表格',   '2');
  FNavTree.AddItem('cat_waterfall', '5. 瀑布流组件',   '1');
  FNavTree.AddItem('cat_shell',     '6. 导航与壳层',   '4');
  FNavTree.AddDivider;
  FNavTree.AddSection('交互流与智能');
  FNavTree.AddItem('cat_flows',      '7. 交互流与门禁', '3');
  FNavTree.AddItem('cat_ai_voice',   '8. AI 终端与语音','5');
  FNavTree.AddDivider;
  FNavTree.AddSection('工作台公共能力');
  FNavTree.AddItem('cat_workbench7', '9. 工作台七件套', '7');
  FNavTree.AddItem('cat_fivepiece',  '10. 导演台五件套', '5');
  FNavTree.OnNodeSelect := OnNavSelect;

  FContentHost := TPanel.Create(Self);
  FContentHost.Parent := Self;
  FContentHost.Align := alClient;
  FContentHost.BevelOuter := bvNone;
  FContentHost.ParentBackground := False;

  BuildPageControls(0);
  BuildPageInputs(1);
  BuildPageCards(2);
  BuildPageData(3);
  BuildPageWaterfall(4);
  BuildPageShell(5);
  BuildPageFlows(6);
  BuildPageAiVoice(7);
  BuildPageWorkbench7(8);
  BuildPageFivePiece(9);

  for var I := Low(FPages) to High(FPages) do
    if Assigned(FPages[I]) then
      CaptureDensityBaseBounds(FPages[I]);

  ApplyDensityLayout;
end;

procedure TGalleryMainForm.CaptureDensityBaseBounds(AContainer: TWinControl);
var
  I: Integer;
  LC: TControl;
begin
  if (AContainer = nil) or (FDensityBaseBounds = nil) then Exit;
  for I := 0 to AContainer.ControlCount - 1 do
  begin
    LC := AContainer.Controls[I];
    if (LC.Align = alNone) and not (LC.Parent = AContainer.Parent) then
      FDensityBaseBounds.AddOrSetValue(LC, LC.BoundsRect);
    if (LC is TScrollBox) or ((LC is TPanel) and not (LC is THbCustomControl)) then
      CaptureDensityBaseBounds(TWinControl(LC));
  end;
end;

procedure TGalleryMainForm.ApplyDensityLayout;
var
  LGapFactor, LHeightFactor: Double;
  Pair: TPair<TControl, TRect>;
  ByParent: TObjectDictionary<TWinControl, TList<TControl>>;
  LList: TList<TControl>;
  LParent: TWinControl;
  LC: TControl;
  R: TRect;
  I, LCurBaseRowTop, LPrevBaseRowBottom, LPrevNewRowBottom, LCurNewRowTop, LNewH, LRowMaxNewBottom: Integer;
begin
  FAppliedDensity := THbTheme.CurrentDensity;
  if FAppliedDensity = hdCompact then
  begin
    LGapFactor := 0.62;
    LHeightFactor := 0.84;
  end
  else
  begin
    LGapFactor := 1.0;
    LHeightFactor := 1.0;
  end;

  if Assigned(FVirtualList) then
  begin
    if FAppliedDensity = hdCompact then
      FVirtualList.Density := ldCompact
    else
      FVirtualList.Density := ldComfort;
  end;

  if Assigned(FDataGrid) then
  begin
    if FAppliedDensity = hdCompact then
    begin
      FDataGrid.RowHeight := S(28);
      FDataGrid.HeaderHeight := S(30);
    end
    else
    begin
      FDataGrid.RowHeight := S(38);
      FDataGrid.HeaderHeight := S(38);
    end;
  end;

  if FDensityBaseBounds = nil then Exit;
  ByParent := TObjectDictionary<TWinControl, TList<TControl>>.Create([doOwnsValues]);
  try
    for Pair in FDensityBaseBounds do
    begin
      LC := Pair.Key;
      if (LC = nil) or (LC.Parent = nil) then Continue;
      if (LC.Parent is TPanel) and (LC.Parent.Align = alTop) and (LC.Parent.Height = S(64)) then
        Continue;
      if not ByParent.TryGetValue(LC.Parent, LList) then
      begin
        LList := TList<TControl>.Create;
        ByParent.Add(LC.Parent, LList);
      end;
      LList.Add(LC);
    end;

    for LParent in ByParent.Keys do
    begin
      if LParent is TScrollBox then
        TScrollBox(LParent).VertScrollBar.Position := 0;
      LList := ByParent[LParent];
      LList.Sort(TComparer<TControl>.Construct(
        function(const A, B: TControl): Integer
        begin
          Result := FDensityBaseBounds[A].Top - FDensityBaseBounds[B].Top;
          if Result = 0 then
            Result := FDensityBaseBounds[A].Left - FDensityBaseBounds[B].Left;
        end));

      LCurBaseRowTop := -100000;
      LPrevBaseRowBottom := 0;
      LPrevNewRowBottom := 0;
      LCurNewRowTop := 0;
      LRowMaxNewBottom := 0;

      for I := 0 to LList.Count - 1 do
      begin
        LC := LList[I];
        R := FDensityBaseBounds[LC];
        // Start a new visual row when Base.Top advances past current row start by > S(8)
        if R.Top > LCurBaseRowTop + S(8) then
        begin
          if I > 0 then
            LPrevNewRowBottom := LRowMaxNewBottom;
          LCurBaseRowTop := R.Top;
          var BaseGap := Max(0, R.Top - LPrevBaseRowBottom);
          LCurNewRowTop := LPrevNewRowBottom + Round(BaseGap * LGapFactor);
          LPrevBaseRowBottom := R.Bottom;
          LRowMaxNewBottom := LCurNewRowTop;
        end
        else
        begin
          if R.Bottom > LPrevBaseRowBottom then
            LPrevBaseRowBottom := R.Bottom;
        end;

        var SubOffset := Max(0, R.Top - LCurBaseRowTop);
        var LNewTop := LCurNewRowTop + Round(SubOffset * LGapFactor);
        LNewH := R.Height;
        if (LC is THbButton) or (LC is THbDualButton) or (LC is THbChip) or
           (LC is THbEdit) or (LC is THbComboBox) or (LC is THbCheckBox) or
           (LC is THbToggleSwitch) or (LC is THbThemeSelector) or
           (LC is THbListRow) or (LC is THbKeyValRow) or (LC is THbToast) then
          LNewH := Max(S(22), Round(R.Height * LHeightFactor));

        LC.SetBounds(R.Left, LNewTop, R.Width, LNewH);
        if LNewTop + LNewH > LRowMaxNewBottom then
          LRowMaxNewBottom := LNewTop + LNewH;
      end;
    end;
  finally
    ByParent.Free;
  end;
end;

procedure TGalleryMainForm.SyncThemeTree(AContainer: TWinControl; ASurf, AAlt, AInk: TColor);
var
  I: Integer;
  LC: TControl;
begin
  if AContainer = nil then Exit;
  for I := 0 to AContainer.ControlCount - 1 do
  begin
    LC := AContainer.Controls[I];
    if LC is TScrollBox then
    begin
      TScrollBox(LC).Color := ASurf;
      if TScrollBox(LC).HandleAllocated then
        HbApplyDarkWin32Theme(TScrollBox(LC).Handle, THbTheme.IsDarkSurface);
      SyncThemeTree(TWinControl(LC), ASurf, AAlt, AInk);
    end
    else if (LC is TPanel) and not (LC is THbCustomControl) then
    begin
      TPanel(LC).ParentBackground := False;
      TPanel(LC).Color := ASurf;
      SyncThemeTree(TWinControl(LC), ASurf, AAlt, AInk);
    end
    else if LC is TLabel then
      TLabel(LC).Font.Color := AInk
    else if (LC is TWinControl) and not (LC is THbAIConsole) and not (LC is THbFacetWaterfall) and not (LC is THbGatePanel) then
      SyncThemeTree(TWinControl(LC), ASurf, AAlt, AInk);
  end;
end;

function TGalleryMainForm.CreateScrollPage(AIndex: Integer; const AId, ATitle,
  ASubtitle: string): TScrollBox;
var
  LPage, LHdr: TPanel;
  LTitle: THbText;
  LSub: THbText;
begin
  FPageIds[AIndex] := AId;
  LPage := TPanel.Create(Self);
  LPage.Parent := FContentHost;
  LPage.Align := alClient;
  LPage.BevelOuter := bvNone;
  LPage.ParentBackground := False;
  LPage.Visible := False;
  FPages[AIndex] := LPage;

  LHdr := TPanel.Create(Self);
  LHdr.Parent := LPage;
  LHdr.Align := alTop;
  LHdr.Height := S(64);
  LHdr.BevelOuter := bvNone;
  LHdr.ParentBackground := False;

  LTitle := THbText.Create(Self);
  LTitle.Parent := LHdr;
  LTitle.AutoSize := False;
  LTitle.Role := trHeading;
  LTitle.Caption := ATitle;
  LTitle.SetBounds(S(20), S(8), S(900), S(28));

  LSub := THbText.Create(Self);
  LSub.Parent := LHdr;
  LSub.AutoSize := False;
  LSub.Role := trMuted;
  LSub.Caption := ASubtitle;
  LSub.SetBounds(S(20), S(38), S(1040), S(22));
  LSub.Anchors := [akLeft, akTop, akRight];

  Result := TScrollBox.Create(Self);
  Result.Parent := LPage;
  Result.Align := alClient;
  Result.BorderStyle := bsNone;
  Result.VertScrollBar.Smooth := True;
end;

function TGalleryMainForm.CreateDirectPage(AIndex: Integer; const AId, ATitle,
  ASubtitle: string): TPanel;
var
  LPage, LHdr: TPanel;
  LTitle, LSub: THbText;
begin
  FPageIds[AIndex] := AId;
  LPage := TPanel.Create(Self);
  LPage.Parent := FContentHost;
  LPage.Align := alClient;
  LPage.BevelOuter := bvNone;
  LPage.ParentBackground := False;
  LPage.Visible := False;
  FPages[AIndex] := LPage;

  LHdr := TPanel.Create(Self);
  LHdr.Parent := LPage;
  LHdr.Align := alTop;
  LHdr.Height := S(64);
  LHdr.BevelOuter := bvNone;
  LHdr.ParentBackground := False;

  LTitle := THbText.Create(Self);
  LTitle.Parent := LHdr;
  LTitle.AutoSize := False;
  LTitle.Role := trHeading;
  LTitle.Caption := ATitle;
  LTitle.SetBounds(S(20), S(8), S(900), S(28));

  LSub := THbText.Create(Self);
  LSub.Parent := LHdr;
  LSub.AutoSize := False;
  LSub.Role := trMuted;
  LSub.Caption := ASubtitle;
  LSub.SetBounds(S(20), S(38), S(1040), S(22));
  LSub.Anchors := [akLeft, akTop, akRight];

  Result := TPanel.Create(Self);
  Result.Parent := LPage;
  Result.Align := alClient;
  Result.BevelOuter := bvNone;
  Result.ParentBackground := False;
end;

procedure TGalleryMainForm.BuildPageControls(AIndex: Integer);
var
  LBox: TScrollBox;
begin
  LBox := CreateScrollPage(AIndex, 'cat_controls',
    '1. 基础与反馈控件 (Controls / Text / Status)',
    '涵盖 THbButton(矢量图标/胶囊)、THbDualButton、THbChip、THbBadge、THbAvatar、THbProgressRing、THbSkeleton、THbToast、THbText、THbStatusDot、THbFlexPanel');
  BuildGalleryPageControls(Self, LBox, CurrentPPI);
end;

procedure TGalleryMainForm.BuildPageInputs(AIndex: Integer);
var
  LBox: TScrollBox;
begin
  LBox := CreateScrollPage(AIndex, 'cat_inputs',
    '2. 表单与输入控件 (DeepBase.VCL.HB.Inputs)',
    '涵盖 THbEdit、THbComboBox、THbCheckBox、THbToggleSwitch、THbThemeSelector（均可实时交互）');
  BuildGalleryPageInputs(Self, LBox, CurrentPPI);
end;

procedure TGalleryMainForm.BuildPageCards(AIndex: Integer);
var
  LBox: TScrollBox;
begin
  LBox := CreateScrollPage(AIndex, 'cat_cards',
    '3. 卡片、指标与毛玻璃容器 (Cards / Glass)',
    '涵盖 THbCard (Hero / Surface)、THbStatBig、THbListRow、THbEmptyState、THbGlassPanel');
  BuildGalleryPageCards(Self, LBox, CurrentPPI);
end;

procedure TGalleryMainForm.BuildPageData(AIndex: Integer);
var
  LHost: TPanel;
begin
  LHost := CreateDirectPage(AIndex, 'cat_data',
    '4. 虚拟列表与数据表格 (THbVirtualList / THbDataGrid)',
    '支持大规模虚拟滚动、分组、多选、结构化 DataState 状态切换（有数据 / 空状态 / 未加载 / 失败）');
  BuildGalleryPageData(Self, LHost, CurrentPPI, OnDataStateBtnClick, OnGridGetCellText,
    FVirtualList, FDataGrid, FGridRows);
end;

procedure TGalleryMainForm.OnGridGetCellText(Sender: TObject; ARow, ACol: Integer;
  var AValue: string);
begin
  if (ARow >= 0) and (ARow <= High(FGridRows)) and (ACol >= 0) and (ACol <= High(FGridRows[ARow])) then
    AValue := FGridRows[ARow][ACol];
end;

procedure TGalleryMainForm.OnDataStateBtnClick(Sender: TObject);
var
  LTag: Integer;
  LSt: THbDataState;
begin
  if not (Sender is TComponent) then Exit;
  LTag := TComponent(Sender).Tag;
  case LTag of
    0: LSt := THbDataState.CreateHasData(THbQualifiedCount.Exact(Length(FGridRows)), 'demo:ready');
    1: LSt := THbDataState.CreateVerifiedEmpty('demo:empty', '已核验筛选条件，当前确实无匹配记录');
    2: LSt := THbDataState.CreateUnloaded('demo:unloaded');
  else
    LSt := THbDataState.CreateFetchFailed('demo:failed', '模拟数据源连接超时，请稍后重试');
  end;
  if Assigned(FVirtualList) then FVirtualList.DataState := LSt;
  if Assigned(FDataGrid) then FDataGrid.DataState := LSt;
end;

procedure TGalleryMainForm.BuildPageWaterfall(AIndex: Integer);
var
  LHost: TPanel;
begin
  LHost := CreateDirectPage(AIndex, 'cat_waterfall',
    '5. 分面瀑布流组件 (THbFacetWaterfall)',
    '左侧分面过滤导轨 + 中部嵌套卡片流（支持分类分段 / 时间轴流切换与展开折叠）+ 右侧检视面板');
  BuildGalleryPageWaterfall(Self, LHost, CurrentPPI);
end;

procedure TGalleryMainForm.BuildPageShell(AIndex: Integer);
var
  LHost: TPanel;
begin
  LHost := CreateDirectPage(AIndex, 'cat_shell',
    '6. 导航、分栏与壳层组件 (PageControl / SectionHost / Splitter / SummaryBar)',
    '顶部 THbPageControl 页签 + 左侧 THbSectionHost 折叠区 + 可拖拽 THbSplitter + 右侧 THbSummaryBar 向导步骤条');
  BuildGalleryPageShell(Self, LHost, CurrentPPI);
end;

procedure TGalleryMainForm.BuildPageFlows(AIndex: Integer);
var
  LBox: TScrollBox;
begin
  LBox := CreateScrollPage(AIndex, 'cat_flows',
    '7. 交互流、命令面板与质量门禁 (ChoiceDeck / CommandPalette / GatePanel)',
    '涵盖 0-9 键盘快选流 THbChoiceDeck、实时模糊检索 THbCommandPalette、编译器风格门禁面板 THbGatePanel');
  BuildGalleryPageFlows(Self, LBox, CurrentPPI);
end;

procedure TGalleryMainForm.BuildPageAiVoice(AIndex: Integer);
var
  LBox: TScrollBox;
begin
  LBox := CreateScrollPage(AIndex, 'cat_ai_voice',
    '8. AI 控制台、终端流与语音抽取 (AI / Terminal / Voice)',
    '涵盖 THbAIConsole、THbKeyValRow (掩码/一键复制)、THbStreamBlock (思考折叠)、THbVoiceWaveform、THbVoiceFieldCard');
  BuildGalleryPageAiVoice(Self, LBox, CurrentPPI, OnVoiceToggleClick, FVoiceWave, FLblFeedback);
end;

procedure TGalleryMainForm.OnVoiceToggleClick(Sender: TObject);
begin
  if not Assigned(FVoiceWave) then Exit;
  if FVoiceWave.IsRecording then
    FVoiceWave.StopRecording
  else
    FVoiceWave.StartRecording;
end;

procedure TGalleryMainForm.BuildPageWorkbench7(AIndex: Integer);
var
  LPage, LMidHost, LRightCol: TPanel;
  LMenuBar: THbMenuBar;
  LMFile, LMView, LMWb: THbMenuItem;
  LTopStrip, LBottomStrip: THbStatusStrip;
  LBread: THbBreadcrumbBar;
  LWebHost: THbWebViewHost;
  LBtnDrawer: THbButton;
  LDrawerLbl: THbText;
  LM1, LM2, LS1, LS2, LF1, LF2: THbTimelineNode;
begin
  LPage := CreateDirectPage(AIndex, 'cat_workbench7',
    '9. 工作台七件套（WO-053）',
    'THbMenuBar/Popup · THbStatusStrip · THbBreadcrumbBar · THbWebViewHost · THbDataGrid.OnDrawCell · THbDrawer · THbTimelineStrip');

  FWbRouter := THbCommandRouter.Create(False);
  FWbRouter.RegisterCommand('cmd.wb.save', '保存工作区', '文件', 'Ctrl+S', cpApplication, '', nil, nil);
  FWbRouter.RegisterCommand('cmd.wb.gate', '运行门禁体检', '门禁', 'Ctrl+Shift+G', cpApplication, '', nil, nil);

  // WP6: Vector MenuBar
  LMenuBar := THbMenuBar.Create(Self);
  LMenuBar.Parent := LPage;
  LMenuBar.Align := alTop;
  LMenuBar.CommandRouter := FWbRouter;
  LMFile := LMenuBar.AddTopMenu('m_file', '文件(&F)');
  LMFile.AddChild('m_save', '保存工作区', 'cmd.wb.save');
  LMFile.AddSeparator;
  LMFile.AddChild('m_export', '导出审校包', '', nil, 'Ctrl+E');
  LMView := LMenuBar.AddTopMenu('m_view', '视图(&V)');
  LMView.AddRadioChild('v_novice', '小白视角', 1, False);
  LMView.AddRadioChild('v_pro', '专家视角', 1, True);
  LMWb := LMenuBar.AddTopMenu('m_wb', '工作台(&W)');
  LMWb.AddChild('m_gate', '运行门禁体检', 'cmd.wb.gate');
  LMenuBar.SyncWithRouter;

  // WP2: Top Control Bar embedding WP3 BreadcrumbBar
  LTopStrip := THbStatusStrip.Create(Self);
  LTopStrip.Parent := LPage;
  LTopStrip.Align := alTop;
  LTopStrip.StripRole := srTopControlBar;
  LTopStrip.AddItem(THbStatusStripItem.Create('st_proj', 'DeepRW 论文台', ssLeft, sikDotLabel, 90, btSuccess, 120));
  LTopStrip.AddItem(THbStatusStripItem.Create('st_div', '', ssLeft, sikHairlineDivider, 80));

  LBread := THbBreadcrumbBar.Create(Self);
  LBread.SetSegments([
    THbBreadcrumbSegment.Create('b0', '课题组'),
    THbBreadcrumbSegment.Create('b1', '2026主论文'),
    THbBreadcrumbSegment.Create('b2', '第三章方法'),
    THbBreadcrumbSegment.Create('b3', '实验验证表')
  ]);
  LTopStrip.AddItem(THbStatusStripItem.Create('st_bread', '', ssCenter, sikCustomControl, 96, btNeutral, 220), LBread);
  LTopStrip.AddItem(THbStatusStripItem.Create('st_alert', '1 项待复核', ssRight, sikPillBadge, 100, btWarning, 88));
  LTopStrip.AddItem(THbStatusStripItem.Create('st_cta', '提交终审', ssRight, sikActionButton, 98, btBrand, 82));

  // WP2: Bottom Fine Status Bar (26 DIP)
  LBottomStrip := THbStatusStrip.Create(Self);
  LBottomStrip.Parent := LPage;
  LBottomStrip.Align := alBottom;
  LBottomStrip.StripRole := srBottomStatusBar;
  LBottomStrip.AddItem(THbStatusStripItem.Create('b_sync', '本地 SQLite 正常', ssLeft, sikDotLabel, 95, btSuccess, 136));
  LBottomStrip.AddItem(THbStatusStripItem.Create('b_dpi', 'Per-Monitor v2 DPI 就绪', ssCenter, sikText, 50, btNeutral, 168));
  LBottomStrip.AddItem(THbStatusStripItem.Create('b_lic', 'Apache-2.0', ssRight, sikPillBadge, 90, btBrand, 88));

  // WP7: Three-Layer Explicit Drill-Down Timeline Strip
  FWbTimeline := THbTimelineStrip.Create(Self);
  FWbTimeline.Parent := LPage;
  FWbTimeline.Align := alBottom;
  LF1 := THbTimelineNode.Create('f1', '帧 1: 基准对齐', '0.4s', tnsDone);
  LF2 := THbTimelineNode.Create('f2', '帧 2: 显著性检验', '0.8s', tnsAttention);
  LS1 := THbTimelineNode.Create('s1', '镜头 1: 证据清洗', '2 帧', tnsActive);
  LS1.Children := [LF1, LF2];
  LS2 := THbTimelineNode.Create('s2', '镜头 2: 图表复核', '0 帧', tnsNormal);
  LM1 := THbTimelineNode.Create('m1', '故事线 A: 0→1 孵化', '2 镜头', tnsActive);
  LM1.Children := [LS1, LS2];
  LM2 := THbTimelineNode.Create('m2', '故事线 B: 审稿返修', '0 镜头', tnsDone);
  FWbTimeline.SetRoots([LM1, LM2]);

  // Center workbench body: Left WP1 WebViewHost + Right WP5 Grid.OnDrawCell & WP4 Drawer trigger
  LMidHost := TPanel.Create(Self);
  LMidHost.Parent := LPage;
  LMidHost.Align := alClient;
  LMidHost.BevelOuter := bvNone;
  LMidHost.ParentBackground := False;
  LMidHost.Padding.SetBounds(S(10), S(8), S(10), S(8));

  LWebHost := THbWebViewHost.Create(Self);
  LWebHost.Parent := LMidHost;
  LWebHost.Align := alLeft;
  LWebHost.Width := S(270);
  LWebHost.MapVirtualHost('assets.hb.local', 'assets\webview', whakAllow);
  LWebHost.FallbackText := '离线证据预览卡 · KaTeX / Mermaid 虚拟域名已映射 (assets.hb.local) · 主题 CSS 变量自动联动';
  LWebHost.ForceDegraded('Gallery 离线验真预览态（共享环境池 + 换父保活 + 无 Runtime 优雅降级）');

  LRightCol := TPanel.Create(Self);
  LRightCol.Parent := LMidHost;
  LRightCol.Align := alClient;
  LRightCol.BevelOuter := bvNone;
  LRightCol.ParentBackground := False;
  LRightCol.Padding.Left := S(12);

  LBtnDrawer := THbButton.Create(Self);
  LBtnDrawer.Parent := LRightCol;
  LBtnDrawer.Align := alTop;
  LBtnDrawer.Height := S(34);
  LBtnDrawer.Caption := '打开非模态侧滑抽屉 (WP4 THbDrawer)';
  LBtnDrawer.Kind := bkSoft;
  LBtnDrawer.OnClick := OnWbOpenDrawerClick;

  FWbGrid := THbDataGrid.Create(Self);
  FWbGrid.Parent := LRightCol;
  FWbGrid.Align := alClient;
  FWbGrid.AddColumn('item', '工作台能力项', S(130));
  FWbGrid.AddColumn('status', '自绘状态徽章', S(155));
  FWbGrid.RowCount := 4;
  FWbGrid.OnGetCellText := OnWbGridGetCellText;
  FWbGrid.OnDrawCell := OnWbGridDrawCell;

  // WP4: Non-modal Drawer (poCallerOwned content)
  FWbDrawer := THbDrawer.Create(Self);
  FWbDrawer.Edge := deRight;
  FWbDrawer.SizeDip := 380.0;
  FWbDrawer.ShowScrim := False;
  FWbDrawerContent := TPanel.Create(Self);
  FWbDrawerContent.BevelOuter := bvNone;
  FWbDrawerContent.Visible := False;
  LDrawerLbl := THbText.Create(Self);
  LDrawerLbl.Parent := FWbDrawerContent;
  LDrawerLbl.Align := alClient;
  LDrawerLbl.Caption := '非模态侧滑抽屉 (poCallerOwned)：关闭时不销毁内容 Frame，支持 92% 视口夹紧。';
end;

procedure TGalleryMainForm.OnWbOpenDrawerClick(Sender: TObject);
begin
  if Assigned(FWbDrawer) then
  begin
    if FWbDrawer.IsOpen then
      FWbDrawer.CloseDrawer(False)
    else
      FWbDrawer.Open(FPages[8], FWbDrawerContent, '审稿属性抽屉', '非模态');
  end;
end;

procedure TGalleryMainForm.OnWbGridGetCellText(Sender: TObject; ARow, ACol: Integer; var AValue: string);
const
  ITEMS: array[0..3] of string = ('WP1 WebView2 宿主', 'WP5 视角预设与撕出', 'WP6 矢量菜单栏', 'WP7 三层时间线');
  STATS: array[0..3] of string = ('PASS · 共享池', 'PASS · 零销毁', 'PASS · SSOT', 'PASS · 显式钻层');
begin
  if (ARow >= 0) and (ARow <= 3) then
  begin
    if ACol = 0 then AValue := ITEMS[ARow]
    else AValue := STATS[ARow];
  end;
end;

procedure TGalleryMainForm.OnWbGridDrawCell(Sender: TObject; AGraphics: TGPGraphics;
  const ACtx: THbDrawCellContext; var AHandled: Boolean);
var
  LPillR: TGPRectF;
  LPath: TGPGraphicsPath;
  LFont: TGPFont;
begin
  if (ACtx.Col <> 1) or (AGraphics = nil) then Exit;
  AHandled := True;
  LPillR := MakeRect(Single(ACtx.Bounds.Left) + 8.0, Single(ACtx.Bounds.Top) + 5.0,
    Max(40.0, Single(ACtx.Bounds.Width) - 16.0), Max(16.0, Single(ACtx.Bounds.Height) - 10.0));
  LPath := HbCreateRoundRectPath(LPillR, LPillR.Height * 0.5);
  try
    AGraphics.FillPath(THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(ACtx.Tokens.SuccessSoft)), LPath);
    AGraphics.DrawPath(THbGdiPlusScratchpad.Pen(HbColorToARGB(ACtx.Tokens.Success, 130), 1.0), LPath);
  finally
    LPath.Free;
  end;
  LFont := GetCachedFont(ACtx.Tokens.FontFamily, 11.5 * (ACtx.DPI / 96.0), FontStyleBold);
  AGraphics.DrawString(ACtx.Text, Length(ACtx.Text), LFont, LPillR,
    THbGdiPlusScratchpad.StringFormatCenter,
    THbGdiPlusScratchpad.SolidBrush(HbColorToARGB(ACtx.Tokens.Success)));
end;

procedure TGalleryMainForm.ShowPageById(const AId: string);
var
  I, LFound: Integer;
begin
  LFound := 0;
  for I := Low(FPageIds) to High(FPageIds) do
    if SameText(FPageIds[I], AId) then
    begin
      LFound := I;
      Break;
    end;
  FActivePageIndex := LFound;
  for I := Low(FPages) to High(FPages) do
    if Assigned(FPages[I]) then
      FPages[I].Visible := (I = LFound);
  if Assigned(FNavTree) and (not SameText(FNavTree.SelectedId, FPageIds[LFound])) then
    FNavTree.SelectNode(FPageIds[LFound]);
  if Assigned(FPages[LFound]) then
  begin
    ApplyPreviewEnabled(FPages[LFound], not FChkDisablePreview.Checked);
    FPages[LFound].Invalidate;
  end;
  ShowFivePieceOverlays(SameText(AId, 'cat_fivepiece'));
end;

{ --- WO-20261213-038 导演台五件套演示页（index 8） --- }

procedure TGalleryMainForm.BuildPageFivePiece(AIndex: Integer);
var
  LBox: TScrollBox;
  LY: Integer;
  Lbl, LT: THbText;
  LDeck: THbChoiceDeck;
  LBar: THbFilmstrip;
  LBtn: THbButton;

  procedure AddSection(const AText: string);
  begin
    Lbl := THbText.Create(Self);
    Lbl.Parent := LBox;
    Lbl.AutoSize := False;
    Lbl.Role := trHeading;
    Lbl.Caption := AText;
    Lbl.SetBounds(S(20), LY, S(1000), S(24));
    Inc(LY, S(32));
  end;

  procedure AddSlotText(AKind: THbResponsiveSlot; const AText: string);
  begin
    LT := THbText.Create(Self);
    LT.Parent := FFiveHost.SlotPanelFor(AKind);
    LT.Align := alClient;
    LT.Role := trBody;
    LT.Caption := AText;
  end;

begin
  LBox := CreateScrollPage(AIndex, 'cat_fivepiece',
    '9. 导演台五件套',
    '响应式三栏 / 胶片条 / CIAO N 方案条 / 静默胶囊 / 吸附浮窗（WO-20261213-038）');
  LY := S(12);

  { WP1 响应式槽位宿主 }
  AddSection('WP1 · THbResponsiveHost 响应式槽位宿主（CenterPinned 永久直挂）');
  FFiveHost := THbResponsiveHost.Create(Self);
  FFiveHost.Parent := LBox;
  FFiveHost.SetBounds(S(20), LY, S(1020), S(280));
  AddSlotText(rsLeftTop, '左上槽 LeftTop');
  AddSlotText(rsLeftBottom, '左下槽 LeftBottom（与右下可交换）');
  AddSlotText(rsCenter, '中置常驻槽 CenterPinned（切换只改 BoundsRect）');
  AddSlotText(rsRightTop, '右上槽 RightTop');
  AddSlotText(rsRightBottom, '右下槽 RightBottom');
  FFiveHost.ApplyDockLayout(Round(FFiveHost.Width * 96 / Max(1, FFiveHost.PixelsPerInch)));
  Inc(LY, S(292));
  LBtn := THbButton.Create(Self);
  LBtn.Parent := LBox;
  LBtn.SetBounds(S(20), LY, S(220), S(36));
  LBtn.Caption := '交换下侧槽 SwapLowerSlots';
  LBtn.OnClick := OnFiveSwapClick;
  Inc(LY, S(52));

  { WP2 胶片条 }
  AddSection('WP2 · THbFilmstripBar 胶片条（卡高 54 DIP）');
  LBar := THbFilmstrip.Create(Self);
  LBar.Parent := LBox;
  LBar.SetBounds(S(20), LY, S(1020), S(72));
  LBar.AddItem(THbFilmstripItem.Create('A1', 'UI-01', '主界面帧', '首页', fkUiFrame, fsConfirmed, 0, 0, 0));
  LBar.AddItem(THbFilmstripItem.Create('A2', 'UI-02', '列表帧', '含表格', fkUiFrame, fsReviewing, 0, 0, 0));
  LBar.AddItem(THbFilmstripItem.Create('A3', 'UI-03', '详情帧', '盲区提醒', fkUiFrame, fsBlindSpotAlert, 0, 2, 0));
  LBar.AddItem(THbFilmstripItem.Create('A4', 'GR-01', '图表帧', '已变更', fkGraphFrame, fsChanged, 0, 0, 0));
  LBar.AddItem(THbFilmstripItem.Create('A5', 'FL-01', '流程帧', '草稿', fkFlowFrame, fsDraft, 0, 0, 0));
  LBar.AddItem(THbFilmstripItem.Create('A6', 'DC-01', '文案帧', '已确认', fkDocFrame, fsConfirmed, 0, 0, 0));
  LBar.SelectIndex(2);
  Inc(LY, S(88));

  { WP3 CIAO N 方案条 }
  AddSection('WP3 · THbChoiceDeck CIAO N 方案条（clmVariantStrip）');
  LDeck := THbChoiceDeck.Create(Self);
  LDeck.Parent := LBox;
  LDeck.SetBounds(S(20), LY, S(1020), S(132));
  LDeck.SetOptions(TArray<string>.Create(
    '方案 A · 首屏优先', '方案 B · 信息架构', '方案 C · 视觉实验', '方案 D · 降级静态'), 0);
  LDeck.LayoutMode := clmVariantStrip;
  LDeck.BindCiaoAltShortcut(9);
  Inc(LY, S(148));

  { WP4/WP5 演示按钮 }
  AddSection('WP4/WP5 · 静默胶囊与吸附浮窗（点击演示）');
  LBtn := THbButton.Create(Self);
  LBtn.Parent := LBox;
  LBtn.SetBounds(S(20), LY, S(200), S(36));
  LBtn.Caption := '显示静默胶囊 WP4';
  LBtn.OnClick := OnFiveCapsuleClick;
  LBtn := THbButton.Create(Self);
  LBtn.Parent := LBox;
  LBtn.SetBounds(S(236), LY, S(220), S(36));
  LBtn.Caption := '显示吸附浮窗 WP5';
  LBtn.OnClick := OnFiveFloatClick;
  Inc(LY, S(52));

  { WP5 浮窗：页面激活时显示并吸附到主窗右侧 }
  FFiveFloat := THbFloatingForm.CreateNew(nil, 0);
  FFiveFloat.SetOwnerForm(Self);
  LT := THbText.Create(Self);
  LT.Parent := FFiveFloat;
  LT.AutoSize := False;
  LT.Role := trBody;
  LT.Caption := 'WP5 吸附浮窗演示';
  LT.SetBounds(S(12), S(40), S(260), S(24));
end;

procedure TGalleryMainForm.ShowFivePieceOverlays(AVisible: Boolean);
var
  LOpt: THbSilentCapsuleOptions;
  LFOpt: THbFloatingOptions;
  LRect, LWork, LOwner: TRect;
  LEdges: THbSnapEdges;
begin
  if AVisible then
  begin
    THbToastStack.DismissOwnerCapsule(Self);
    LOpt := THbSilentCapsuleOptions.Create(Self,
      '五件套演示胶囊：静默通知（模态期间自动 Yield）', ssInfo, 0, 14.0, 560.0);
    THbToastStack.ShowOwnerCapsule(LOpt);
    if Assigned(FFiveFloat) then
    begin
      LFOpt := THbFloatingOptions.DefaultOptions;
      FFiveFloat.ApplyOptions(LFOpt);
      LOwner := BoundsRect;
      LWork := Monitor.WorkareaRect;
      LRect := Rect(LOwner.Right - S(300), LOwner.Top + S(110),
        LOwner.Right - S(16), LOwner.Top + S(260));
      LRect := SnapRectToTargets(LRect, LWork, LOwner, S(12), LEdges);
      FFiveFloat.SetBounds(LRect.Left, LRect.Top, LRect.Width, LRect.Height);
      FFiveFloat.ShowNoActivate;
    end;
  end
  else
  begin
    THbToastStack.DismissOwnerCapsule(Self);
    if Assigned(FFiveFloat) then
      FFiveFloat.Hide;
  end;
end;

procedure TGalleryMainForm.OnFiveCapsuleClick(Sender: TObject);
begin
  ShowFivePieceOverlays(True);
end;

procedure TGalleryMainForm.OnFiveFloatClick(Sender: TObject);
begin
  ShowFivePieceOverlays(True);
end;

procedure TGalleryMainForm.OnFiveSwapClick(Sender: TObject);
begin
  if Assigned(FFiveHost) then
  begin
    FFiveHost.SwapLowerSlots;
    FFiveHost.ApplyDockLayout(Round(FFiveHost.Width * 96 / Max(1, FFiveHost.PixelsPerInch)));
  end;
end;

procedure TGalleryMainForm.OnCapturePageTimer(Sender: TObject);
var
  LBmp: TBitmap;
  LFloatBmp: TBitmap;
  LPng: TPngImage;
  LDC: HDC;
  LRect: TRect;
  LOffX: Integer;
  LOffY: Integer;
  LPrintOk: Boolean;
begin
  FCapturePageTimer.Enabled := False;
  try
    if not (Assigned(FFiveFloat) and FFiveFloat.Visible) then
      ShowFivePieceOverlays(True);
    Update;
    Application.ProcessMessages;
    LRect := BoundsRect;
    if Assigned(FFiveFloat) and FFiveFloat.Visible then
    begin
      if FFiveFloat.BoundsRect.Left < LRect.Left then LRect.Left := FFiveFloat.BoundsRect.Left;
      if FFiveFloat.BoundsRect.Top < LRect.Top then LRect.Top := FFiveFloat.BoundsRect.Top;
      if FFiveFloat.BoundsRect.Right > LRect.Right then LRect.Right := FFiveFloat.BoundsRect.Right;
      if FFiveFloat.BoundsRect.Bottom > LRect.Bottom then LRect.Bottom := FFiveFloat.BoundsRect.Bottom;
    end;
    LBmp := TBitmap.Create;
    LPng := TPngImage.Create;
    try
      LBmp.PixelFormat := pf32bit;
      LBmp.SetSize(LRect.Width, LRect.Height);
      { WO-038 截图修复：旧实现 BitBlt 屏幕 DC，窗口被遮挡/不在前台时整图纯白；
        改 PrintWindow(PW_RENDERFULLCONTENT=2) 离屏渲染主窗，浮窗单独 PrintWindow 后按偏移合成。 }
      LDC := LBmp.Canvas.Handle;
      LPrintOk := PrintWindow(Handle, LDC, 2);
      if not LPrintOk then
      begin
        LDC := GetDC(0);
        try
          BitBlt(LBmp.Canvas.Handle, 0, 0, LRect.Width, LRect.Height,
            LDC, LRect.Left, LRect.Top, SRCCOPY);
        finally
          ReleaseDC(0, LDC);
        end;
      end
      else if Assigned(FFiveFloat) and FFiveFloat.Visible then
      begin
        LOffX := FFiveFloat.BoundsRect.Left - BoundsRect.Left;
        LOffY := FFiveFloat.BoundsRect.Top - BoundsRect.Top;
        LFloatBmp := TBitmap.Create;
        try
          LFloatBmp.PixelFormat := pf32bit;
          LFloatBmp.SetSize(FFiveFloat.Width, FFiveFloat.Height);
          if PrintWindow(FFiveFloat.Handle, LFloatBmp.Canvas.Handle, 2) then
            BitBlt(LBmp.Canvas.Handle, LOffX, LOffY, FFiveFloat.Width, FFiveFloat.Height,
              LFloatBmp.Canvas.Handle, 0, 0, SRCCOPY);
        finally
          LFloatBmp.Free;
        end;
      end;
      LPng.Assign(LBmp);
      ForceDirectories(ExtractFilePath(FCapturePageFile));
      LPng.SaveToFile(FCapturePageFile);
    finally
      LPng.Free;
      LBmp.Free;
    end;
  finally
    { 截图已落盘后走正常关闭流程（WM_CLOSE），让窗体销毁链完整执行；
      此前 ExitProcess(0) 绕行（防 0xC0000409 析构链崩溃）待正例复验后摘除。 }
    PostMessage(Handle, WM_CLOSE, 0, 0);
  end;
end;

procedure TGalleryMainForm.ApplyPreviewEnabled(AContainer: TWinControl; AEnabled: Boolean);
var
  I: Integer;
  LC: TControl;
begin
  if AContainer = nil then Exit;
  for I := 0 to AContainer.ControlCount - 1 do
  begin
    LC := AContainer.Controls[I];
    if (LC is THbButton) or (LC is THbDualButton) or (LC is THbChip) or
       (LC is THbEdit) or (LC is THbComboBox) or (LC is THbCheckBox) or
       (LC is THbToggleSwitch) then
      LC.Enabled := AEnabled
    else if LC is TWinControl then
      ApplyPreviewEnabled(TWinControl(LC), AEnabled);
  end;
end;

procedure TGalleryMainForm.OnNavSelect(Sender: TObject; const ANodeId: string);
begin
  ShowPageById(ANodeId);
end;

procedure TGalleryMainForm.OnDisablePreviewChange(Sender: TObject);
begin
  if (FActivePageIndex >= Low(FPages)) and (FActivePageIndex <= High(FPages)) then
    ApplyPreviewEnabled(FPages[FActivePageIndex], not FChkDisablePreview.Checked);
end;

procedure TGalleryMainForm.OnThemeChanged(Sender: TObject);
var
  Tokens: THbTokens;
  LSurf, LAlt, LInk: TColor;
  I: Integer;
begin
  Tokens := THbTheme.Tokens;
  LSurf := AlphaColorToColor(Tokens.Surface);
  LAlt := AlphaColorToColor(Tokens.SurfaceAlt);
  LInk := AlphaColorToColor(Tokens.Ink);

  Color := LSurf;
  if HandleAllocated then
  begin
    HbApplyDarkWin32Theme(Handle, RelativeLuminance(Tokens.Surface) < 0.2, True);
    HbApplyWindowChrome(Handle, Tokens);
  end;
  if Assigned(FTopBar) then
  begin
    FTopBar.ParentBackground := False;
    FTopBar.Color := LAlt;
  end;
  if Assigned(FTopBarDivider) then
    FTopBarDivider.Color := AlphaColorToColor(Tokens.Border);
  if Assigned(FContentHost) then
  begin
    FContentHost.Color := LSurf;
    SyncThemeTree(FContentHost, LSurf, LAlt, LInk);
  end;
  if Assigned(FLblTheme) then FLblTheme.Font.Color := LInk;
  if Assigned(FLblDensity) then FLblDensity.Font.Color := LInk;
  if Assigned(FCmbTheme) then FCmbTheme.Invalidate;
  if Assigned(FCmbDensity) then FCmbDensity.Invalidate;
  if Assigned(FChkDisablePreview) then FChkDisablePreview.Invalidate;

  // Relayout page controls in-place when density changes (zero control destruction)
  if Assigned(FContentHost) and (FAppliedDensity <> THbTheme.CurrentDensity) then
    ApplyDensityLayout;

  // Sync theme combo if changed via THbThemeSelector
  if Assigned(FCmbTheme) then
    for I := Low(THEME_IDS) to High(THEME_IDS) do
      if SameText(THEME_IDS[I], THbTheme.CurrentId) then
      begin
        if FCmbTheme.ItemIndex <> I then
        begin
          FCmbTheme.OnChange := nil;
          try
            FCmbTheme.ItemIndex := I;
          finally
            FCmbTheme.OnChange := OnThemeComboChange;
          end;
        end;
        Break;
      end;

  // Sync density combo
  if Assigned(FCmbDensity) then
  begin
    var DesiredIdx := 0;
    if THbTheme.CurrentDensity = hdCompact then
      DesiredIdx := 1;
    if FCmbDensity.ItemIndex <> DesiredIdx then
    begin
      FCmbDensity.OnChange := nil;
      try
        FCmbDensity.ItemIndex := DesiredIdx;
      finally
        FCmbDensity.OnChange := OnDensityComboChange;
      end;
    end;
  end;

  UpdateWcagLabel;
  Invalidate;
end;

procedure TGalleryMainForm.UpdateWcagLabel;
var
  Tokens: THbTokens;
  Valid: Boolean;
  Reason: string;
begin
  Tokens := THbTheme.Tokens;
  Valid := Tokens.ValidateWcagAA(Reason);
  if Valid then
  begin
    var DensLabel := '舒适';
    if THbTheme.CurrentDensity = hdCompact then
      DensLabel := '紧凑';
    FLblWcag.Caption := Format('✓ WCAG AA (≥4.5:1) · DPI %d (%d%%) · 密度: %s · 8 大类 37 组件',
      [CurrentPPI, Round(CurrentPPI * 100 / 96), DensLabel]);
    FLblWcag.Font.Color := AlphaColorToColor(Tokens.Success);
  end
  else
  begin
    FLblWcag.Caption := '⚠ WCAG 对比度警告: ' + Reason;
    FLblWcag.Font.Color := AlphaColorToColor(Tokens.Danger);
  end;
end;

procedure TGalleryMainForm.OnThemeComboChange(Sender: TObject);
begin
  if (FCmbTheme.ItemIndex >= Low(THEME_IDS)) and (FCmbTheme.ItemIndex <= High(THEME_IDS)) then
    THbTheme.ApplyTheme(THEME_IDS[FCmbTheme.ItemIndex], THbTheme.CurrentDensity);
end;

procedure TGalleryMainForm.OnDensityComboChange(Sender: TObject);
begin
  if FCmbDensity.ItemIndex = 1 then
    THbTheme.SetDensity(hdCompact)
  else
    THbTheme.SetDensity(hdComfortable);
end;

end.
