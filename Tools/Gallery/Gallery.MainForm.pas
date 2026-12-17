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
  LSec: THbSectionHeader;
  LBtn: THbButton;
  LDual: THbDualButton;
  LChip: THbChip;
  LBadge: THbBadge;
  LAv: THbAvatar;
  LRing: THbProgressRing;
  LSkel: THbSkeleton;
  LToast: THbToast;
  LTxt: THbText;
  LDot: THbStatusDot;
  LFlex: THbFlexPanel;
  LY: Integer;
begin
  LBox := CreateScrollPage(AIndex, 'cat_controls',
    '1. 基础与反馈控件 (Controls / Text / Status)',
    '涵盖 THbButton(矢量图标/胶囊)、THbDualButton、THbChip、THbBadge、THbAvatar、THbProgressRing、THbSkeleton、THbToast、THbText、THbStatusDot、THbFlexPanel');

  LY := S(12);
  LSec := THbSectionHeader.Create(Self);
  LSec.Parent := LBox;
  LSec.SetBounds(S(20), LY, S(960), S(28));
  LSec.Title := 'THbButton · 5 种语义样式 + 矢量图标 + 胶囊态 + THbDualButton';
  LSec.Count := 6;
  Inc(LY, S(38));

  LBtn := THbButton.Create(Self); LBtn.Parent := LBox; LBtn.SetBounds(S(20), LY, S(124), S(36));
  LBtn.Caption := '主操作'; LBtn.Kind := bkPrimary; LBtn.IconName := 'check';

  LBtn := THbButton.Create(Self); LBtn.Parent := LBox; LBtn.SetBounds(S(156), LY, S(124), S(36));
  LBtn.Caption := '柔和按钮'; LBtn.Kind := bkSoft; LBtn.IconName := 'search';

  LBtn := THbButton.Create(Self); LBtn.Parent := LBox; LBtn.SetBounds(S(292), LY, S(124), S(36));
  LBtn.Caption := '幽灵按钮'; LBtn.Kind := bkGhost; LBtn.IconName := 'settings';

  LBtn := THbButton.Create(Self); LBtn.Parent := LBox; LBtn.SetBounds(S(428), LY, S(124), S(36));
  LBtn.Caption := '危险操作'; LBtn.Kind := bkDanger;

  LBtn := THbButton.Create(Self); LBtn.Parent := LBox; LBtn.SetBounds(S(564), LY, S(130), S(36));
  LBtn.Caption := '胶囊主按钮'; LBtn.Kind := bkPrimary; LBtn.Pill := True;

  LDual := THbDualButton.Create(Self); LDual.Parent := LBox; LDual.SetBounds(S(708), LY, S(268), S(36));
  LDual.CaptionFree := '开场白 · 免费'; LDual.CaptionPoints := 'AI 方案'; LDual.PointsCost := 5;
  Inc(LY, S(52));

  // Chips, Badges, Avatars, StatusDots
  LSec := THbSectionHeader.Create(Self);
  LSec.Parent := LBox;
  LSec.SetBounds(S(20), LY, S(960), S(28));
  LSec.Title := 'THbChip / THbBadge / THbAvatar / THbStatusDot';
  LSec.Count := 14;
  Inc(LY, S(38));

  LChip := THbChip.Create(Self); LChip.Parent := LBox; LChip.SetBounds(S(20), LY, S(84), S(30));
  LChip.Caption := '全部'; LChip.Selected := True;

  LChip := THbChip.Create(Self); LChip.Parent := LBox; LChip.SetBounds(S(114), LY, S(122), S(30));
  LChip.Caption := '高价值客户'; LChip.Tone := ttBrand; LChip.Closable := True;

  LChip := THbChip.Create(Self); LChip.Parent := LBox; LChip.SetBounds(S(246), LY, S(94), S(30));
  LChip.Caption := '已跟进'; LChip.Tone := DeepBase.VCL.HB.Controls.ttSuccess;

  LChip := THbChip.Create(Self); LChip.Parent := LBox; LChip.SetBounds(S(350), LY, S(94), S(30));
  LChip.Caption := '待挽回'; LChip.Tone := DeepBase.VCL.HB.Controls.ttDanger;

  LBadge := THbBadge.Create(Self); LBadge.Parent := LBox; LBadge.SetBounds(S(468), LY + S(3), S(86), S(24));
  LBadge.Caption := '失联97天'; LBadge.Tone := btDanger;

  LBadge := THbBadge.Create(Self); LBadge.Parent := LBox; LBadge.SetBounds(S(564), LY + S(3), S(78), S(24));
  LBadge.Caption := 'VIP客户'; LBadge.Tone := btBrand;

  LBadge := THbBadge.Create(Self); LBadge.Parent := LBox; LBadge.SetBounds(S(652), LY + S(3), S(82), S(24));
  LBadge.Caption := '方形徽章'; LBadge.Shape := hpSquare; LBadge.Tone := btSuccess;

  LAv := THbAvatar.Create(Self); LAv.Parent := LBox; LAv.SetBounds(S(756), LY - S(2), S(36), S(36));
  LAv.Initials := '张'; LAv.Seed := '张'; LAv.StatusDot := sdOnline;

  LAv := THbAvatar.Create(Self); LAv.Parent := LBox; LAv.SetBounds(S(804), LY - S(2), S(36), S(36));
  LAv.Initials := '李'; LAv.Seed := '李'; LAv.Size := avsL; LAv.StatusDot := sdAway;

  LAv := THbAvatar.Create(Self); LAv.Parent := LBox; LAv.SetBounds(S(852), LY - S(2), S(36), S(36));
  LAv.Initials := '王'; LAv.Seed := '王'; LAv.Size := avsL; LAv.StatusDot := sdOffline;
  Inc(LY, S(46));

  LDot := THbStatusDot.Create(Self); LDot.Parent := LBox; LDot.SetBounds(S(20), LY, S(140), S(24));
  LDot.Status := sdSuccess; LDot.Pulse := True; LDot.ShowLabel := True; LDot.Caption := '服务运行中 (呼吸)';

  LDot := THbStatusDot.Create(Self); LDot.Parent := LBox; LDot.SetBounds(S(180), LY, S(120), S(24));
  LDot.Status := sdWarning; LDot.ShowLabel := True; LDot.Caption := '待审核队列';

  LDot := THbStatusDot.Create(Self); LDot.Parent := LBox; LDot.SetBounds(S(316), LY, S(120), S(24));
  LDot.Status := sdDanger; LDot.ShowLabel := True; LDot.Caption := '门禁拦截';

  LDot := THbStatusDot.Create(Self); LDot.Parent := LBox; LDot.SetBounds(S(452), LY, S(120), S(24));
  LDot.Status := sdMuted; LDot.ShowLabel := True; LDot.Caption := '已离线';
  Inc(LY, S(40));

  // ProgressRing, Skeleton, Toast
  LSec := THbSectionHeader.Create(Self);
  LSec.Parent := LBox;
  LSec.SetBounds(S(20), LY, S(960), S(28));
  LSec.Title := 'THbProgressRing / THbSkeleton / THbToast / THbText / THbFlexPanel';
  LSec.Count := 8;
  Inc(LY, S(38));

  LRing := THbProgressRing.Create(Self); LRing.Parent := LBox; LRing.SetBounds(S(20), LY, S(68), S(68));
  LRing.Percent := 78.0;

  LRing := THbProgressRing.Create(Self); LRing.Parent := LBox; LRing.SetBounds(S(104), LY, S(68), S(68));
  LRing.Indeterminate := True;

  LSkel := THbSkeleton.Create(Self); LSkel.Parent := LBox; LSkel.SetBounds(S(194), LY + S(8), S(240), S(18));
  LSkel := THbSkeleton.Create(Self); LSkel.Parent := LBox; LSkel.SetBounds(S(194), LY + S(38), S(170), S(18));

  LToast := THbToast.Create(Self); LToast.Parent := LBox; LToast.SetBounds(S(460), LY, S(480), S(36));
  LToast.Kind := tkSuccess; LToast.MessageText := 'THbToast (Success)：已通过合规检查并保存快照';

  LToast := THbToast.Create(Self); LToast.Parent := LBox; LToast.SetBounds(S(460), LY + S(44), S(480), S(36));
  LToast.Kind := tkWarning; LToast.MessageText := 'THbToast (Warning)：检测到新 DPI 档位，已自动缩放';
  Inc(LY, S(96));

  // THbText typography roles
  LTxt := THbText.Create(Self); LTxt.Parent := LBox; LTxt.AutoSize := False;
  LTxt.SetBounds(S(20), LY, S(220), S(26)); LTxt.Role := trHeading; LTxt.Caption := 'THbText · Heading';

  LTxt := THbText.Create(Self); LTxt.Parent := LBox; LTxt.AutoSize := False;
  LTxt.SetBounds(S(250), LY + S(2), S(200), S(24)); LTxt.Role := trSubheading; LTxt.Caption := 'Subheading 副标题';

  LTxt := THbText.Create(Self); LTxt.Parent := LBox; LTxt.AutoSize := False;
  LTxt.SetBounds(S(460), LY + S(2), S(150), S(24)); LTxt.Role := trSuccess; LTxt.Caption := 'Success 语义绿';

  LTxt := THbText.Create(Self); LTxt.Parent := LBox; LTxt.AutoSize := False;
  LTxt.SetBounds(S(620), LY + S(2), S(150), S(24)); LTxt.Role := trWarning; LTxt.Caption := 'Warning 警示琥珀';

  LTxt := THbText.Create(Self); LTxt.Parent := LBox; LTxt.AutoSize := False;
  LTxt.SetBounds(S(780), LY + S(2), S(150), S(24)); LTxt.Role := trDanger; LTxt.Caption := 'Danger 危险红';
  Inc(LY, S(40));

  // THbFlexPanel
  LFlex := THbFlexPanel.Create(Self);
  LFlex.Parent := LBox;
  LFlex.SetBounds(S(20), LY, S(940), S(54));
  for var K := 1 to 5 do
  begin
    LBtn := THbButton.Create(Self);
    LBtn.Parent := LFlex;
    LBtn.Caption := Format('Flex 子项 %d', [K]);
    LBtn.Width := S(128);
    LBtn.Height := S(34);
    if K = 1 then LBtn.Kind := bkPrimary else LBtn.Kind := bkSoft;
  end;
end;

procedure TGalleryMainForm.BuildPageInputs(AIndex: Integer);
var
  LBox: TScrollBox;
  LSec: THbSectionHeader;
  LEdt: THbEdit;
  LCmb: THbComboBox;
  LChk: THbCheckBox;
  LTog: THbToggleSwitch;
  LThemeSel: THbThemeSelector;
  LY: Integer;
begin
  LBox := CreateScrollPage(AIndex, 'cat_inputs',
    '2. 表单与输入控件 (DeepBase.VCL.HB.Inputs)',
    '涵盖 THbEdit、THbComboBox、THbCheckBox、THbToggleSwitch、THbThemeSelector（均可实时交互）');

  LY := S(16);
  LSec := THbSectionHeader.Create(Self); LSec.Parent := LBox;
  LSec.SetBounds(S(20), LY, S(940), S(28)); LSec.Title := 'THbEdit · 单行矢量输入框 & THbComboBox · 矢量下拉框';
  Inc(LY, S(40));

  LEdt := THbEdit.Create(Self); LEdt.Parent := LBox; LEdt.SetBounds(S(20), LY, S(300), S(38));
  LEdt.PlaceholderText := '输入联系人称谓或关键词搜索...';

  LEdt := THbEdit.Create(Self); LEdt.Parent := LBox; LEdt.SetBounds(S(340), LY, S(300), S(38));
  LEdt.Text := '已填写内容（支持焦点描边与高亮）';

  LCmb := THbComboBox.Create(Self); LCmb.Parent := LBox; LCmb.SetBounds(S(660), LY, S(280), S(38));
  LCmb.PlaceholderText := '选择筛选条件';
  LCmb.Items.Add('全部活跃联系人');
  LCmb.Items.Add('近 7 天纪念日提醒');
  LCmb.Items.Add('高价值核心贵人');
  LCmb.ItemIndex := 0;
  Inc(LY, S(58));

  LSec := THbSectionHeader.Create(Self); LSec.Parent := LBox;
  LSec.SetBounds(S(20), LY, S(940), S(28)); LSec.Title := 'THbCheckBox · 复选框 & THbToggleSwitch · 胶囊开关';
  Inc(LY, S(40));

  LChk := THbCheckBox.Create(Self); LChk.Parent := LBox; LChk.SetBounds(S(20), LY, S(245), S(30));
  LChk.Caption := '已勾选：启用本地 DPAPI 加密'; LChk.Checked := True;

  LChk := THbCheckBox.Create(Self); LChk.Parent := LBox; LChk.SetBounds(S(280), LY, S(215), S(30));
  LChk.Caption := '未勾选：静默后台校验'; LChk.Checked := False;

  LTog := THbToggleSwitch.Create(Self); LTog.Parent := LBox; LTog.SetBounds(S(510), LY, S(160), S(30));
  LTog.Checked := True; LTog.OnText := '合规开启'; LTog.OffText := '已关闭';

  LTog := THbToggleSwitch.Create(Self); LTog.Parent := LBox; LTog.SetBounds(S(686), LY, S(160), S(30));
  LTog.Checked := False; LTog.OnText := '自动备份'; LTog.OffText := '手动模式';
  Inc(LY, S(56));

  LSec := THbSectionHeader.Create(Self); LSec.Parent := LBox;
  LSec.SetBounds(S(20), LY, S(940), S(28)); LSec.Title := 'THbThemeSelector · 内置主题色板选择器（点击实时切换全窗体主题）';
  Inc(LY, S(40));

  LThemeSel := THbThemeSelector.Create(Self);
  LThemeSel.Parent := LBox;
  LThemeSel.SetBounds(S(20), LY, S(340), S(42));
end;

procedure TGalleryMainForm.BuildPageCards(AIndex: Integer);
var
  LBox: TScrollBox;
  LCard: THbCard;
  LStat: THbStatBig;
  LRow: THbListRow;
  LEmpty: THbEmptyState;
  LGlass: THbGlassPanel;
  LTxt: THbText;
  LY: Integer;
begin
  LBox := CreateScrollPage(AIndex, 'cat_cards',
    '3. 卡片、指标与毛玻璃容器 (Cards / Glass)',
    '涵盖 THbCard (Hero / Surface)、THbStatBig、THbListRow、THbEmptyState、THbGlassPanel');

  LY := S(16);
  LCard := THbCard.Create(Self); LCard.Parent := LBox; LCard.SetBounds(S(20), LY, S(450), S(92));
  LCard.Kind := ckHero;
  LStat := THbStatBig.Create(Self); LStat.Parent := LCard; LStat.SetBounds(S(18), S(14), S(240), S(64));
  LStat.Value := '6,580'; LStat.Caption := '已建索核心联系人 (THbCard Hero)'; LStat.Emphasis := peHero;

  LCard := THbCard.Create(Self); LCard.Parent := LBox; LCard.SetBounds(S(490), LY, S(450), S(92));
  LCard.Kind := ckSurface;
  LStat := THbStatBig.Create(Self); LStat.Parent := LCard; LStat.SetBounds(S(18), S(14), S(200), S(64));
  LStat.Value := '61'; LStat.Caption := '原生微信标签组';
  LStat := THbStatBig.Create(Self); LStat.Parent := LCard; LStat.SetBounds(S(230), S(14), S(200), S(64));
  LStat.Value := '100%'; LStat.Caption := 'BSK2 盲检对账一致'; LStat.Emphasis := peNormal;
  Inc(LY, S(110));

  // ListRows
  LRow := THbListRow.Create(Self); LRow.Parent := LBox; LRow.SetBounds(S(20), LY, S(920), S(60));
  LRow.AvatarSeed := '陈'; LRow.Title := '陈架构师'; LRow.Badge1Text := '核心贵人'; LRow.Badge1Tone := btBrand;
  LRow.ContextText := '上次致谢：2026-10-01 寄送明前龙井 · 纪念日 11-28';
  LRow.FreeButtonText := '看 30 秒小抄'; LRow.PointsButtonText := '破冰递笔'; LRow.PointsCost := 0;
  Inc(LY, S(68));

  LRow := THbListRow.Create(Self); LRow.Parent := LBox; LRow.SetBounds(S(20), LY, S(920), S(60));
  LRow.AvatarSeed := '林'; LRow.Title := '林法务顾问'; LRow.Badge1Text := '已跟进'; LRow.Badge1Tone := btSuccess;
  LRow.ContextText := '合规合同条款逐字把关 · 数据隐私协议已确认';
  LRow.FreeButtonText := '查看记录'; LRow.PointsButtonText := '追记近况'; LRow.PointsCost := 2;
  LRow.Dimmed := True;
  Inc(LY, S(78));

  // EmptyState + GlassPanel side by side
  LEmpty := THbEmptyState.Create(Self); LEmpty.Parent := LBox; LEmpty.SetBounds(S(20), LY, S(450), S(176));
  LEmpty.Glyph := '✓'; LEmpty.Title := 'THbEmptyState · 当前清单已清空';
  LEmpty.Hint := '所有待回访贵人都在健康联系节奏内，无需焦虑打扰';
  LEmpty.ActionCaption := '查看全部历史记录';

  LGlass := THbGlassPanel.Create(Self); LGlass.Parent := LBox; LGlass.SetBounds(S(490), LY, S(450), S(176));
  LGlass.Acrylic := True; LGlass.DropShadow := True;
  LTxt := THbText.Create(Self); LTxt.Parent := LGlass; LTxt.AutoSize := False;
  LTxt.Role := trHeading; LTxt.Caption := 'THbGlassPanel · 柔光玻璃容器';
  LTxt.SetBounds(S(20), S(24), S(400), S(30));
  LTxt := THbText.Create(Self); LTxt.Parent := LGlass; LTxt.AutoSize := False;
  LTxt.Role := trMuted; LTxt.WordWrap := True;
  LTxt.Caption := '支持 Acrylic 透明层次、DropShadow 双层柔和阴影与 FadeIn/FadeOut 渐隐过渡，适合浮层卡片与详情抽屉。';
  LTxt.SetBounds(S(20), S(64), S(400), S(80));
end;

procedure TGalleryMainForm.BuildPageData(AIndex: Integer);
var
  LHost, LBar, LSplit: TPanel;
  LBtn: THbButton;
  LAct1, LAct2: THbVirtualListAction;
  I: Integer;
begin
  LHost := CreateDirectPage(AIndex, 'cat_data',
    '4. 虚拟列表与数据表格 (THbVirtualList / THbDataGrid)',
    '支持大规模虚拟滚动、分组、多选、结构化 DataState 状态切换（有数据 / 空状态 / 未加载 / 失败）');

  LBar := TPanel.Create(Self);
  LBar.Parent := LHost;
  LBar.Align := alTop;
  LBar.Height := S(46);
  LBar.BevelOuter := bvNone;
  LBar.ParentBackground := False;

  for I := 0 to 3 do
  begin
    LBtn := THbButton.Create(Self);
    LBtn.Parent := LBar;
    LBtn.Tag := I;
    LBtn.OnClick := OnDataStateBtnClick;
    LBtn.SetBounds(S(20 + I * 136), S(6), S(124), S(32));
    case I of
      0: begin LBtn.Caption := '态1: 有数据'; LBtn.Kind := bkPrimary; end;
      1: begin LBtn.Caption := '态2: 验证为空'; LBtn.Kind := bkSoft; end;
      2: begin LBtn.Caption := '态3: 未加载'; LBtn.Kind := bkSoft; end;
      3: begin LBtn.Caption := '态4: 拉取失败'; LBtn.Kind := bkDanger; end;
    end;
  end;

  LSplit := TPanel.Create(Self);
  LSplit.Parent := LHost;
  LSplit.Align := alClient;
  LSplit.BevelOuter := bvNone;
  LSplit.ParentBackground := False;
  LSplit.Padding.SetBounds(S(20), S(8), S(20), S(16));

  FVirtualList := THbVirtualList.Create(Self);
  FVirtualList.Parent := LSplit;
  FVirtualList.Align := alLeft;
  FVirtualList.Width := S(360);
  if THbTheme.CurrentDensity = hdCompact then
    FVirtualList.Density := ldCompact
  else
    FVirtualList.Density := ldComfort;
  LAct1.ActionKey := 'read';
  LAct1.Caption := '已读';
  LAct1.Tone := btBrand;
  LAct2.ActionKey := 'snooze';
  LAct2.Caption := '10m';
  LAct2.Tone := btNeutral;
  FVirtualList.SetDefaultItemActions([LAct1, LAct2]);
  FVirtualList.AddItem('vl-1', 'g1', '今日可走动', '赵总监 · 供应链华东仓扩建负责人', '正在筹备年底华东仓扩建项目二期评审会', '上次互动 3 天前', btBrand, '小抄就绪');
  FVirtualList.AddItem('vl-2', 'g1', '今日可走动', '陈架构师 · 天使引荐人', '11-28 重要纪念日临近 · 提前准备致谢问候', '已记致谢 2 次', btSuccess, '贵人');
  FVirtualList.AddItem('vl-3', 'g2', '近期新动态', '林法务顾问 · 隐私合规与企业授权', '协助梳理数据隐私协议与条款审计清单', '上次互动 8 天前', btNeutral, '温和');
  FVirtualList.AddItem('vl-4', 'g2', '近期新动态', '周总 · 渠道伙伴', '咨询企业版便携部署包离线激活流程', '上次互动 14 天前', btWarning, '待跟进');
  FVirtualList.AddItem('vl-5', 'g2', '近期新动态', '孙财务 · 大客户结算中心', '确认年度采购框架协议与电子签章排期', '上次互动 18 天前', btBrand, '跟进中');
  FVirtualList.AddItem('vl-6', 'g3', '长期维护', '吴研发 · 平台网关小组', '同步高分辨率多屏 DPI 适配回归结果', '上次互动 21 天前', btSuccess, '稳定');
  FVirtualList.AddItem('vl-7', 'g3', '长期维护', '刘采购 · 战略合作部', '计划一季度开展桌面端苹果质感外壳试点', '上次互动 26 天前', btNeutral, '关注');
  FVirtualList.AddItem('vl-8', 'g3', '长期维护', '郑顾问 · 行业生态委员会', '邀请参与开年智能化人机交互主题闭门沙龙', '上次互动 30 天前', btWarning, '待约见');
  FVirtualList.DataState := THbDataState.CreateHasData(THbQualifiedCount.Exact(8), 'demo:virtual_list');

  SetLength(FGridRows, 8);
  FGridRows[0] := ['R-001', 'DeepAxis.exe r13', 'Win64 VCL', '200% HiDPI 通过'];
  FGridRows[1] := ['R-002', 'hj.exe r8', '合规商业版', '350/350 合规通过'];
  FGridRows[2] := ['R-003', 'BSK2 盲索引', 'Core / DB1', '6,580 联系人对账 0 差'];
  FGridRows[3] := ['R-004', 'T12 纯文本分类', 'TodayObservations', 'XML 误报清零'];
  FGridRows[4] := ['R-005', 'HjReleaseGate', 'Python 工具', 'PE/DPAPI 门禁通过'];
  FGridRows[5] := ['R-006', 'HjPortablePackager', 'Python 工具', 'ZIP 防篡改回验通过'];
  FGridRows[6] := ['R-007', 'TFireDACConfigStorage', 'DeepBase C1', '16,143 ops/s (4.4x)'];
  FGridRows[7] := ['R-008', 'ILLMRowSet', 'DeepBase B1', '零 Data.DB 耦合'];

  FDataGrid := THbDataGrid.Create(Self);
  FDataGrid.Parent := LSplit;
  FDataGrid.Align := alClient;
  FDataGrid.Margins.Left := S(16);
  FDataGrid.AlignWithMargins := True;
  FDataGrid.FillColumnsToClientWidth := True;
  if THbTheme.CurrentDensity = hdCompact then
  begin
    FDataGrid.RowHeight := S(30);
    FDataGrid.HeaderHeight := S(32);
  end
  else
  begin
    FDataGrid.RowHeight := S(38);
    FDataGrid.HeaderHeight := S(38);
  end;
  FDataGrid.AddColumn('id', '编号', S(82), gctText, taLeftJustify, 0.7);
  FDataGrid.AddColumn('mod', '模块 / 组件', S(190), gctText, taLeftJustify, 1.5);
  FDataGrid.AddColumn('layer', '所属层', S(128), gctText, taLeftJustify, 1.0);
  FDataGrid.AddColumn('status', '验收实测结论', S(230), gctText, taLeftJustify, 1.8);
  FDataGrid.RowCount := Length(FGridRows);
  FDataGrid.OnGetCellText := OnGridGetCellText;
  FDataGrid.DataState := THbDataState.CreateHasData(THbQualifiedCount.Exact(Length(FGridRows)), 'demo:grid');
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
  LWF: THbFacetWaterfall;
begin
  LHost := CreateDirectPage(AIndex, 'cat_waterfall',
    '5. 分面瀑布流组件 (THbFacetWaterfall)',
    '左侧分面过滤导轨 + 中部嵌套卡片流（支持分类分段 / 时间轴流切换与展开折叠）+ 右侧检视面板');

  LHost.Padding.SetBounds(S(20), S(8), S(20), S(16));
  LWF := THbFacetWaterfall.Create(Self);
  LWF.Parent := LHost;
  LWF.Align := alClient;
  LWF.FacetWidth := 148;      // 传 96-DPI 逻辑 DIP（THbFacetWaterfall 内部自动按 DPI 缩放）
  LWF.InspectorWidth := 220;
  LWF.AddFacet('start', '起步步骤', 3);
  LWF.AddFacet('today', '今日重点', 2);
  LWF.AddFacet('audit', '合规审计', 1);

  LWF.AddCard('wf-1', 'start', '起步步骤', '1. 接入本地只读微信库',
    '安全建立临时快照并验证机主身份', '零侵入写入、全过程只读校验、支持 WAL 隔离副本。',
    '“先核验机主，再读入联系人。”', wisCompleted, btSuccess, '', 0);
  LWF.AddCard('wf-2', 'start', '起步步骤', '2. 生成 BSK2 密钥化盲索引',
    '6,580 联系人全字段秒级检索，重启后零掉失', '基于 Windows CNG BCryptGenRandom 生成随机主密钥。',
    '“密文检索与明文逐 ID 对账 100% 一致。”', wisActive, btBrand, '', 0);
  LWF.AddCard('wf-3', 'start', '起步步骤', '3. 本地 DPAPI 加密备份',
    '一键生成可校验的多版本加密快照', '恢复前自动留底，支持 --verify-backup 无窗验真。',
    '', wisNormal, btNeutral, '', 0);

  LWF.AddCard('wf-4', 'today', '今日重点', '陈架构师 · 纪念日临近',
    '11-28 重要节点，建议温和问候', '受助情境：杭州创业低谷期引荐投资人。', '', wisActive, btBrand, '', 0);
  LWF.AddCard('wf-5', 'today', '今日重点', '赵总监 · 华东仓扩建跟进',
    '近 7 天有互动，备好 30 秒小抄', '破冰递笔仅就位至剪贴板，最后一下由本人亲手发出。', '', wisNormal, btSuccess, '', 0);

  LWF.AddCard('wf-6', 'audit', '合规审计', 'V1–V6 六项否决线全绿',
    '零外发、零红点、零评分、零微信 Hook', '已由 HjReleaseGate.py 与 350 条合规单测双跑验证。', '', wisCompleted, btSuccess, '', 0);

  LWF.DataState := THbDataState.CreateHasData(THbQualifiedCount.Exact(6), 'gallery:waterfall');
  LWF.FocusFacet('start');
  LWF.SetCardDetailExpanded('wf-2', True);
end;

procedure TGalleryMainForm.BuildPageShell(AIndex: Integer);
var
  LHost, LLeft, LRight, LSec1Body, LSec2Body: TPanel;
  LTabs: THbPageControl;
  LSplit: THbSplitter;
  LSecHost: THbSectionHost;
  LSum1, LSum2, LSum3: THbSummaryBar;
  LTxt: THbText;
begin
  LHost := CreateDirectPage(AIndex, 'cat_shell',
    '6. 导航、分栏与壳层组件 (PageControl / SectionHost / Splitter / SummaryBar)',
    '顶部 THbPageControl 页签 + 左侧 THbSectionHost 折叠区 + 可拖拽 THbSplitter + 右侧 THbSummaryBar 向导步骤条');

  LHost.Padding.SetBounds(S(20), S(8), S(20), S(16));

  LTabs := THbPageControl.Create(Self);
  LTabs.Parent := LHost;
  LTabs.Align := alTop;
  LTabs.Height := S(42);
  LTabs.AddTab('t1', '今日工作台', 4, False);
  LTabs.AddTab('t2', '30秒记忆小抄', 12, False);
  LTabs.AddTab('t3', '恩情贵人簿', 2, True);
  LTabs.AddTab('t4', '合规审计日志', 0, True);
  LTabs.ActiveTabIndex := 0;

  LLeft := TPanel.Create(Self);
  LLeft.Parent := LHost;
  LLeft.Align := alLeft;
  LLeft.Width := S(440);
  LLeft.BevelOuter := bvNone;
  LLeft.ParentBackground := False;
  LLeft.Padding.Top := S(12);

  LSecHost := THbSectionHost.Create(Self);
  LSecHost.Parent := LLeft;
  LSecHost.Align := alClient;
  LSecHost.AddSection('sec_a', '可折叠分区 A · 布局与状态持久化', 32, 180);
  LSecHost.AddSection('sec_b', '可折叠分区 B · PerMonitorV2 缩放信息', 32, 160);

  LSec1Body := TPanel.Create(Self); LSec1Body.BevelOuter := bvNone; LSec1Body.ParentBackground := False;
  LTxt := THbText.Create(Self); LTxt.Parent := LSec1Body; LTxt.AutoSize := False; LTxt.WordWrap := True;
  LSec1Body.Padding.SetBounds(S(12), S(10), S(12), S(10)); LTxt.Align := alClient;
  LTxt.Caption := '点击标题栏可平滑折叠/展开。THbSectionHost 支持与 THbDisplayStateManager 联动，自动跨进程记忆展开高度。';
  LSecHost.AttachContent('sec_a', LSec1Body);

  LSec2Body := TPanel.Create(Self); LSec2Body.BevelOuter := bvNone; LSec2Body.ParentBackground := False;
  LTxt := THbText.Create(Self); LTxt.Parent := LSec2Body; LTxt.AutoSize := False; LTxt.WordWrap := True;
  LSec2Body.Padding.SetBounds(S(12), S(10), S(12), S(10)); LTxt.Align := alClient;
  LTxt.Caption := Format('当前窗体 CurrentPPI = %d (%d%% 缩放)。拖动中间的 THbSplitter 可实时调整左右分栏比例。',
    [CurrentPPI, Round(CurrentPPI * 100 / 96)]);
  LSecHost.AttachContent('sec_b', LSec2Body);

  LSplit := THbSplitter.Create(Self);
  LSplit.Parent := LHost;
  LSplit.Align := alLeft;
  LSplit.TargetControl := LLeft;

  LRight := TPanel.Create(Self);
  LRight.Parent := LHost;
  LRight.Align := alClient;
  LRight.BevelOuter := bvNone;
  LRight.ParentBackground := False;
  LRight.Padding.SetBounds(S(16), S(12), S(8), S(8));

  LSum1 := THbSummaryBar.Create(Self); LSum1.Parent := LRight; LSum1.Align := alTop;
  LSum1.CollapsedSize := 54; LSum1.ExpandedSize := 112; LSum1.Height := S(54);
  LSum1.StepIndex := 1; LSum1.Title := '步骤一：契约冻结与只读基线检查';
  LSum1.SummaryText := '已锁定允许写路径与保护测试集'; LSum1.StatusText := '已完成';
  LSum1.StatusTone := btSuccess; LSum1.State := DeepBase.HB.Dialogs.Types.ssCompleted;
  LSum1.Margins.Bottom := S(8); LSum1.AlignWithMargins := True;

  LSum2 := THbSummaryBar.Create(Self); LSum2.Parent := LRight; LSum2.Align := alTop;
  LSum2.CollapsedSize := 54; LSum2.ExpandedSize := 112; LSum2.Height := S(54);
  LSum2.StepIndex := 2; LSum2.Title := '步骤二：SPW 独立沙盒与反事实门禁';
  LSum2.SummaryText := '双跑一致、静态边界与复杂度检查进行中';
  LSum2.State := ssActive; LSum2.StatusText := '进行中'; LSum2.StatusTone := btBrand;
  LSum2.Margins.Bottom := S(8); LSum2.AlignWithMargins := True;

  LSum3 := THbSummaryBar.Create(Self); LSum3.Parent := LRight; LSum3.Align := alTop;
  LSum3.CollapsedSize := 54; LSum3.ExpandedSize := 112; LSum3.Height := S(54);
  LSum3.StepIndex := 3; LSum3.Title := '步骤三：异族模型复核与精确提交';
  LSum3.SummaryText := '待前序门禁通过后自动触发'; LSum3.StatusText := '等待中';
  LSum3.StatusTone := btNeutral; LSum3.State := ssPending;
end;

procedure TGalleryMainForm.BuildPageFlows(AIndex: Integer);
var
  LBox: TScrollBox;
  LChoice: THbChoiceDeck;
  LPal: THbCommandPalette;
  LGate: THbGatePanel;
  LSec: THbSectionHeader;
  LY: Integer;
begin
  LBox := CreateScrollPage(AIndex, 'cat_flows',
    '7. 交互流、命令面板与质量门禁 (ChoiceDeck / CommandPalette / GatePanel)',
    '涵盖 0-9 键盘快选流 THbChoiceDeck、实时模糊检索 THbCommandPalette、编译器风格门禁面板 THbGatePanel');

  LY := S(12);
  LSec := THbSectionHeader.Create(Self); LSec.Parent := LBox;
  LSec.SetBounds(S(20), LY, S(940), S(28)); LSec.Title := 'THbChoiceDeck · 0-9 数字键快选决策卡 & THbCommandPalette · 命令面板';
  Inc(LY, S(36));

  LChoice := THbChoiceDeck.Create(Self);
  LChoice.Parent := LBox;
  LChoice.SetBounds(S(20), LY, S(460), S(434));
  LChoice.ContextTitle := '破冰语气快选（支持点击或按 1-4）';
  LChoice.StepInfo := '第 2 / 3 步';
  LChoice.SetOptions(['自然家常 · 温和寒暄', '克制得体 · 商务问候', '温暖关切 · 纪念日致谢', '简明直达 · 分享线索'], 1);

  LPal := THbCommandPalette.Create(Self);
  LPal.Parent := LBox;
  LPal.SetBounds(S(500), LY, S(460), S(434));
  LPal.AddCommand('cmd.cue', '打开 30 秒记忆小抄搜索', '导航', 'Ctrl+Shift+M', 'search');
  LPal.AddCommand('cmd.patron', '切换至恩情贵人簿', '导航', 'Ctrl+2', 'star');
  LPal.AddCommand('cmd.backup', '立即执行 DPAPI 加密本地备份', '数据', 'Ctrl+B', 'shield');
  LPal.AddCommand('cmd.gate', '运行 V1–V6 合规门禁自检', '合规', 'F7', 'check');
  LPal.AddCommand('cmd.theme', '切换亮色/暗色主题', '外观', 'Ctrl+T', 'sun');
  LPal.ShowPalette;
  Inc(LY, S(452));

  LSec := THbSectionHeader.Create(Self); LSec.Parent := LBox;
  LSec.SetBounds(S(20), LY, S(940), S(28)); LSec.Title := 'THbGatePanel · 编译器风格合规与工程门禁面板';
  Inc(LY, S(36));

  LGate := THbGatePanel.Create(Self);
  LGate.Parent := LBox;
  LGate.SetBounds(S(20), LY, S(940), S(240));
  LGate.AddRule('V1-SEND', '零自动外发守卫通过', sePass, '全仓不含自动发送消息分支，最终由本人亲手发出。');
  LGate.AddRule('V6-ISOLATE', '商业版零微信 Hook 隔离通过', sePass, 'PE 二进制扫描零禁用词命中。');
  LGate.AddRule('DPI-02', '检测到历史窗体高度偏小', seWarning, '建议在 200% DPI 下钳制到显示器工作区。', '调用 Monitor.WorkareaRect 钳制');
  LGate.AddRule('DEBT-T13', '示例：互动指标快照滞后（模拟拦截项）', seError, 'Data.db 仍为旧快照，需触发一次增量重采。', '运行增量重采并复核 rows_outbound_gt0 > 0');
end;

procedure TGalleryMainForm.BuildPageAiVoice(AIndex: Integer);
var
  LBox: TScrollBox;
  LSec: THbSectionHeader;
  LAI: THbAIConsole;
  LKV1, LKV2: THbKeyValRow;
  LStream: THbStreamBlock;
  LBtnRec: THbButton;
  LVCard: THbVoiceFieldCard;
  LVItem: THbVoiceFieldItem;
  LY: Integer;
begin
  LBox := CreateScrollPage(AIndex, 'cat_ai_voice',
    '8. AI 控制台、终端流与语音抽取 (AI / Terminal / Voice)',
    '涵盖 THbAIConsole、THbKeyValRow (掩码/一键复制)、THbStreamBlock (思考折叠)、THbVoiceWaveform、THbVoiceFieldCard');

  LY := S(6);
  LSec := THbSectionHeader.Create(Self); LSec.Parent := LBox;
  LSec.SetBounds(S(20), LY, S(940), S(26)); LSec.Title := 'THbAIConsole · 思考链 + 结构化 Diff 提案交互台';
  Inc(LY, S(30));

  LAI := THbAIConsole.Create(Self);
  LAI.Parent := LBox;
  LAI.SetBounds(S(20), LY, S(940), S(328));
  LAI.TokenCount := 1842;
  LAI.AddThoughtStep('已读取本地 30 秒记忆小抄与近 30 天客观互动摘要', '零原始聊天正文外发，仅保留结构化要点。', 142, 3);
  LAI.AddThoughtStep('生成温和开场白草稿，通过 V1/V2 语气自检', '零感叹号、零催办词汇。', 218, 2);
  LAI.AddDiffProposal('prop-1', 'recent_concern', '最近关心事项', '筹备仓储方案', '年底华东仓扩建（12月初定址）', '依据刚刚记录的跟进纪要补全客观时间节点');
  Inc(LY, S(336));

  LSec := THbSectionHeader.Create(Self); LSec.Parent := LBox;
  LSec.SetBounds(S(20), LY, S(940), S(26)); LSec.Title := 'THbKeyValRow (脱敏与复制) & THbStreamBlock (流式思考折叠)';
  Inc(LY, S(30));

  LKV1 := THbKeyValRow.Create(Self); LKV1.Parent := LBox; LKV1.SetBounds(S(20), LY, S(455), S(38));
  LKV1.KeyText := '当前发布指纹'; LKV1.ValueText := 'sha256:20dbcb4b...047e17a8'; LKV1.IsMonospace := True;
  LKV1.BadgeText := '已签名'; LKV1.BadgeTone := btSuccess; LKV1.CanCopy := True;

  LKV2 := THbKeyValRow.Create(Self); LKV2.Parent := LBox; LKV2.SetBounds(S(495), LY, S(465), S(38));
  LKV2.KeyText := 'DPAPI 保护密钥'; LKV2.ValueText := 'dpapi:v1:local-machine-secret-token';
  LKV2.IsMasked := True; LKV2.BadgeText := '本机加密'; LKV2.BadgeTone := btBrand;
  Inc(LY, S(44));

  LStream := THbStreamBlock.Create(Self); LStream.Parent := LBox; LStream.SetBounds(S(20), LY, S(940), S(96));
  LStream.Stage := DeepBase.HB.Terminal.Types.ssCompleted;
  LStream.ThoughtDurationSec := 1.4;
  LStream.ThoughtText := '已核对 32 个 VCL HB 单元接口与 200% HiDPI 缩放比例，无二次缩放冲突。';
  LStream.ContentText := 'THbStreamBlock 输出示例：支持流式输出阶段切换（Thinking / Committed / Completed / Error）与点击折叠思考过程。';
  Inc(LY, S(104));

  LSec := THbSectionHeader.Create(Self); LSec.Parent := LBox;
  LSec.SetBounds(S(20), LY, S(940), S(26)); LSec.Title := 'THbVoiceWaveform (声波录制) & THbVoiceFieldCard (语音抽取确认卡)';
  Inc(LY, S(30));

  FVoiceWave := THbVoiceWaveform.Create(Self);
  FVoiceWave.Parent := LBox;
  FVoiceWave.SetBounds(S(20), LY, S(340), S(104));
  FVoiceWave.DurationSec := 18;

  LBtnRec := THbButton.Create(Self);
  LBtnRec.Parent := LBox;
  LBtnRec.SetBounds(S(374), LY + S(32), S(116), S(36));
  LBtnRec.Caption := '演示声波';
  LBtnRec.Kind := bkSoft;
  LBtnRec.OnClick := OnVoiceToggleClick;

  LVCard := THbVoiceFieldCard.Create(Self);
  LVCard.Parent := LBox;
  LVCard.SetBounds(S(506), LY, S(454), S(128));
  LVItem := Default(THbVoiceFieldItem);
  LVItem.FieldKey := 'milestone';
  LVItem.FieldLabel := '重要纪念日（语音抽取）';
  LVItem.OldValue := '未记录';
  LVItem.ExtractedValue := '11-28 杭州创业周年';
  LVItem.CurrentValue := '11-28 杭州创业周年';
  LVItem.OriginalQuote := '“下周四 11 月 28 号是陈老师帮我们牵线满三周年，记得寄盒茶。”';
  LVItem.Confidence := 0.94;
  LVItem.IsLowConfidence := False;
  LVItem.Status := vfsPending;
  LVCard.Item := LVItem;

  FLblFeedback := THbText.Create(Self);
  FLblFeedback.Parent := LBox;
  FLblFeedback.AutoSize := False;
  FLblFeedback.Role := trMuted;
  FLblFeedback.Caption := '提示：点击“演示声波”可切换动态波形动画，点击语音卡可直接就地编辑或确认。';
  FLblFeedback.SetBounds(S(20), LY + S(114), S(470), S(24));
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
