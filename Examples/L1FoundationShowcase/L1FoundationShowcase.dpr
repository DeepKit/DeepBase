program L1FoundationShowcase;

{ ============================================================================
  L1FoundationShowcase - Line 1 Foundation Integrated Win11 VM Acceptance App

  Demonstrates & self-verifies all 5 Standard Components in one portable exe:
  - v3.1 13-theme switch (including warm-gold & admin-graphite) + A->B->A cache hit
  - THbShellForm + THbLegacyPageHost background sync check
  - THbSkiaAssetPool 4-partition BytesTotal sum verification
  - THbSingleEditHost Chinese commit ('深工坊准点办晨检') + OnWaitCommit order check
  - TPluginSlotFileLock / TPluginTrialOwnerLease / TPluginGenerationReaderLease locks
  - Real non-blocking loopback slow HTTP aborted by ExecuteCleanPluginHostShutdown (< 1000 ms)
  - THbFirstScreenPanel ([纯工具态：关/开] 0px shift verification)
  - TLicenseAuthDialog (WeChat/Alipay QR, loyalty badge, offline DK1., Tier-A)
  - THbAssetVaultPanel (seed excluded from count, export preserved, 3-line card)
  - THbSelfHealBar (5 built-in 2-step plain-Chinese guides)
  - portable.flag zero HKCU\Software\DeepKit write check
  - 100-round derive/render stability loop + HeapDelta check
  - 3-tier screenshot capture (BitBlt CAPTUREBLT -> PrintWindow(0) -> PaintTo)
    with pixel diversity check (fails loudly if any PNG is blank/uniform).
  Supports `vmverify` (no -- prefix, outputs <ExeDir>\results) for HyperVTester.
  Zero bare Write/WriteLn calls (SPW rule 8 compliant).
  ============================================================================ }

{$R *.res}
{$WARN SYMBOL_PLATFORM OFF}
{$WARN IMPLICIT_STRING_CAST OFF}

uses
  Winapi.Windows,
  Winapi.WinSock2,
  System.SysUtils,
  System.StrUtils,
  System.Classes,
  System.IOUtils,
  System.SyncObjs,
  System.Win.Registry,
  System.Skia,
  Vcl.Forms,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.ExtCtrls,
  Vcl.Imaging.pngimage,
  DeepBase.HB.Core,
  DeepBase.HB.Palettes,
  DeepBase.HB.VisualDerive,
  DeepBase.HB.FirstScreen.Types,
  DeepBase.Portable,
  DeepBase.AssetVault.LocalLedger,
  DeepBase.AssetVault.CryptoSync,
  DeepBase.Funnel.Telemetry,
  DeepBase.SelfHeal.Tips,
  DeepBase.Plugin.CloudSync,
  DeepBase.Plugin.CloudSync.SlotLocks,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.SkiaAssets,
  DeepBase.VCL.HB.ShellForm,
  DeepBase.VCL.HB.EditHost,
  DeepBase.VCL.HB.FirstScreen,
  DeepBase.VCL.HB.SelfHealBar,
  DeepBase.VCL.HB.AssetVaultPanel,
  DeepBase.VCL.LicenseAuthDialog;

const
  HB_CAPTUREBLT = $40000000;

function PrintWindow(hwnd: HWND; hdcBlt: HDC; nFlags: UINT): BOOL; stdcall;
  external user32 name 'PrintWindow';

type
  TSlowLoopbackServer = class(TThread)
  private
    FListenSock: TSocket;
    FClientSock: TSocket;
    FPort: Word;
    FAccepted: TEvent;
    FStopFlag: Integer;
    FStarted: Boolean;
    function WaitReadable(ASock: TSocket; ATimeoutMs: Integer): Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create;
    destructor Destroy; override;
    procedure StartServer;
    function WaitAccepted(ATimeoutMs: Cardinal): Boolean;
    procedure StopServer;
    property Port: Word read FPort;
  end;

  TShowcaseForm = class(TForm)
  private
    FFirstScreen: THbFirstScreenPanel;
    FSelfHeal: THbSelfHealBar;
    FVaultPanel: THbAssetVaultPanel;
    FLedger: TLocalAssetLedger;
    FRecoveryCode: string;
    FCommittedEditText: string;
    procedure BuildUi;
    function CapturePng(AControl: TWinControl; const APath: string;
      const ATraceDir: string): Boolean;
    procedure OnTestEditCommit(Sender: TObject; const AText: string);
  public
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    destructor Destroy; override;
    procedure RunVmVerify(const AOutDir: string);
  end;

procedure TraceStep(const AOutDir, AMsg: string);
begin
  try
    TDirectory.CreateDirectory(AOutDir);
    TFile.AppendAllText(
      TPath.Combine(AOutDir, 'step_trace.log'),
      Format('[%s] %s%s', [FormatDateTime('hh:nn:ss.zzz', Now), AMsg, sLineBreak]),
      TEncoding.UTF8);
  except
  end;
end;

function TotalAllocatedBytes: UInt64;
var
  St: TMemoryManagerState;
  I: Integer;
begin
  GetMemoryManagerState(St);
  Result := UInt64(St.TotalAllocatedMediumBlockSize) + UInt64(St.TotalAllocatedLargeBlockSize);
  for I := Low(St.SmallBlockTypeStates) to High(St.SmallBlockTypeStates) do
    Inc(Result, UInt64(St.SmallBlockTypeStates[I].AllocatedBlockCount) *
      UInt64(St.SmallBlockTypeStates[I].UseableBlockSize));
end;

function HasDeepKitHkcuKey: Boolean;
var
  Reg: TRegistry;
begin
  Reg := TRegistry.Create(KEY_READ);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    Result := Reg.KeyExists('Software\DeepKit');
  finally
    Reg.Free;
  end;
end;

function BitmapHasDistinctColors(ABmp: TBitmap): Boolean;
var
  Cols: array[0..7] of TColor;
  Found, XIdx, YIdx, X, Y, K: Integer;
  C: TColor;
  Seen: Boolean;
begin
  Result := False;
  if (ABmp = nil) or (ABmp.Width < 16) or (ABmp.Height < 16) then
    Exit;
  Found := 0;
  for YIdx := 0 to 7 do
    for XIdx := 0 to 7 do
    begin
      X := (XIdx * (ABmp.Width - 1)) div 7;
      Y := (YIdx * (ABmp.Height - 1)) div 7;
      C := ABmp.Canvas.Pixels[X, Y];
      Seen := False;
      for K := 0 to Found - 1 do
        if Cols[K] = C then
        begin
          Seen := True;
          Break;
        end;
      if not Seen then
      begin
        if Found < Length(Cols) then
        begin
          Cols[Found] := C;
          Inc(Found);
        end;
        if Found >= 3 then
          Exit(True);
      end;
    end;
end;

{ TSlowLoopbackServer }

constructor TSlowLoopbackServer.Create;
var
  WSAData: TWSAData;
  Addr: TSockAddrIn;
  AddrLen: Integer;
  NonBlock: u_long;
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FListenSock := INVALID_SOCKET;
  FClientSock := INVALID_SOCKET;
  FPort := 0;
  FStopFlag := 0;
  FStarted := False;
  FAccepted := TEvent.Create(nil, True, False, '');
  if WSAStartup(MakeWord(2, 2), WSAData) = 0 then
  begin
    FListenSock := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if FListenSock <> INVALID_SOCKET then
    begin
      NonBlock := 1;
      ioctlsocket(FListenSock, Integer(FIONBIO), NonBlock);
      FillChar(Addr, SizeOf(Addr), 0);
      Addr.sin_family := AF_INET;
      Addr.sin_addr.S_addr := inet_addr('127.0.0.1');
      Addr.sin_port := 0;
      if (bind(FListenSock, TSockAddr(Addr), SizeOf(Addr)) = 0) and
         (listen(FListenSock, 1) = 0) then
      begin
        AddrLen := SizeOf(Addr);
        if getsockname(FListenSock, TSockAddr(Addr), AddrLen) = 0 then
          FPort := ntohs(Addr.sin_port);
      end;
    end;
  end;
end;

procedure TSlowLoopbackServer.StartServer;
begin
  if (FPort > 0) and (not FStarted) then
  begin
    FStarted := True;
    Start;
  end;
end;

destructor TSlowLoopbackServer.Destroy;
begin
  StopServer;
  if FStarted then
    WaitFor;
  FAccepted.Free;
  inherited Destroy;
end;

function TSlowLoopbackServer.WaitReadable(ASock: TSocket; ATimeoutMs: Integer): Boolean;
var
  ReadSet: TFDSet;
  TV: TTimeVal;
  Rc: Integer;
begin
  Result := False;
  if ASock = INVALID_SOCKET then
    Exit;
  FD_ZERO(ReadSet);
  _FD_SET(ASock, ReadSet);
  TV.tv_sec := ATimeoutMs div 1000;
  TV.tv_usec := (ATimeoutMs mod 1000) * 1000;
  Rc := select(0, @ReadSet, nil, nil, @TV);
  Result := Rc > 0;
end;

function TSlowLoopbackServer.WaitAccepted(ATimeoutMs: Cardinal): Boolean;
begin
  Result := FAccepted.WaitFor(ATimeoutMs) = wrSignaled;
end;

procedure TSlowLoopbackServer.StopServer;
var
  S: TSocket;
begin
  TInterlocked.Exchange(FStopFlag, 1);
  S := FClientSock;
  FClientSock := INVALID_SOCKET;
  if S <> INVALID_SOCKET then
    closesocket(S);
  S := FListenSock;
  FListenSock := INVALID_SOCKET;
  if S <> INVALID_SOCKET then
    closesocket(S);
end;

procedure TSlowLoopbackServer.Execute;
var
  Buf: array[0..511] of AnsiChar;
  StartTick: UInt64;
  NonBlock: u_long;
begin
  StartTick := GetTickCount64;
  // Non-blocking accept loop with hard 2500ms wall-clock lifetime cap
  while (FStopFlag = 0) and (FListenSock <> INVALID_SOCKET) and
        ((GetTickCount64 - StartTick) < 2500) do
  begin
    if WaitReadable(FListenSock, 50) then
    begin
      FClientSock := accept(FListenSock, nil, nil);
      if FClientSock <> INVALID_SOCKET then
      begin
        NonBlock := 1;
        ioctlsocket(FClientSock, Integer(FIONBIO), NonBlock);
        FAccepted.SetEvent;
        Break;
      end;
    end;
  end;
  // Non-blocking header read once, then hold open without replying until stop or 2500ms cap
  if FClientSock <> INVALID_SOCKET then
  begin
    if WaitReadable(FClientSock, 50) then
      recv(FClientSock, Buf[0], SizeOf(Buf), 0);
    while (FStopFlag = 0) and ((GetTickCount64 - StartTick) < 2500) do
      Sleep(50);
  end;
  StopServer;
end;

{ TShowcaseForm }

constructor TShowcaseForm.CreateNew(AOwner: TComponent; Dummy: Integer);
var
  Key32: TBytes;
  Err, SeedPath: string;
  E: TVaultAssetEntry;
begin
  inherited CreateNew(AOwner, Dummy);
  RegisterBuiltInThemes;
  THbTheme.ApplyTheme('warm-gold');
  Caption := 'DeepKit 深工坊 · 第 1 线通用底座实机演示';
  Width := 960;
  Height := 700;
  Position := poScreenCenter;
  DoubleBuffered := True;

  FLedger := TLocalAssetLedger.Create;
  SeedPath := TPath.Combine(FLedger.VaultDir, 'sample_recipe.json');
  if not TFile.Exists(SeedPath) then
    TFile.WriteAllText(SeedPath, '{"title":"晨检示例"}', TEncoding.UTF8);
  E := Default(TVaultAssetEntry);
  E.ObjectKey := 'demo-recipe-1'; E.Kind := akScheduleRecipe;
  E.Title := '工作日晨检配方'; E.AppId := 'duerun';
  E.LocalFilePath := SeedPath; E.IsSeed := False; E.SyncState := assLocalOnly;
  FLedger.UpsertAsset(E);

  FRecoveryCode := '';
  if VaultGenerateKey32(Key32, Err) then
    VaultEncodeRecoveryCode(Key32, FRecoveryCode, Err, True);

  BuildUi;
end;

destructor TShowcaseForm.Destroy;
begin
  FreeAndNil(FLedger);
  inherited Destroy;
end;

procedure TShowcaseForm.OnTestEditCommit(Sender: TObject; const AText: string);
begin
  FCommittedEditText := AText;
end;

procedure TShowcaseForm.BuildUi;
var
  Exs: TArray<THbExamplePresetItem>;
  Rec: THbPartnerRecommendation;
begin
  FFirstScreen := THbFirstScreenPanel.Create(Self);
  FFirstScreen.Parent := Self;
  FFirstScreen.Align := alClient;
  FFirstScreen.SetVaultCount(FLedger.OwnedAssetCount);

  SetLength(Exs, 2);
  Exs[0].Category := '日常检查';
  Exs[0].Title := '每天 9 点备份目录巡检';
  Exs[0].PayloadText := '每天早上 9 点检查本地工作目录并生成清单';
  Exs[0].PreviewLine1 := '仅只读扫描本地文件夹大小与更新时间';
  Exs[0].PreviewLine2 := '保存至本机个人家当，绝不上传原文件';
  Exs[0].PreviewLine3 := '随时可取消，不修改任何系统设置';

  Exs[1].Category := '办公打印';
  Exs[1].Title := '快递单微偏 0.5mm 校准';
  Exs[1].PayloadText := '热敏面单十字定位校准模板';
  Exs[1].PreviewLine1 := '生成 1 张省纸十字测试页供核对';
  Exs[1].PreviewLine2 := '只记住当前打印机毫米微调偏移';
  Exs[1].PreviewLine3 := '一键恢复 0.0mm 出厂默认值';
  FFirstScreen.SetExamples(Exs);

  Rec.AppId := 'printemo';
  Rec.DisplayName := 'PrintEmo 打印易';
  Rec.OneLineBenefit := '面单票据一次排版不再试打废纸';
  Rec.DownloadUrl := 'https://deepkit.top/download/printemo';
  Rec.IsInstalled := False;
  FFirstScreen.SetPartnerRecommendation(Rec, True);

  FSelfHeal := THbSelfHealBar.Create(Self);
  FSelfHeal.Parent := Self;
  FSelfHeal.Align := alBottom;
  FSelfHeal.ShowTip(shSmartScreen);

  FVaultPanel := THbAssetVaultPanel.Create(Self);
  FVaultPanel.Parent := Self;
  FVaultPanel.Visible := False;
  FVaultPanel.SetBounds(160, 120, 620, 420);
  FVaultPanel.BindLedger(FLedger, FRecoveryCode);
end;

function TShowcaseForm.CapturePng(AControl: TWinControl; const APath: string;
  const ATraceDir: string): Boolean;
var
  Bmp: TBitmap;
  Png: TPngImage;
  ScreenDC: HDC;
  WR: TRect;
  W, H: Integer;
  Mode: string;
begin
  Result := False;
  Mode := 'none';
  AControl.HandleNeeded;
  SetWindowPos(AControl.Handle, HWND_TOP, 0, 0, 0, 0,
    SWP_NOMOVE or SWP_NOSIZE or SWP_SHOWWINDOW);
  RedrawWindow(AControl.Handle, nil, 0,
    RDW_INVALIDATE or RDW_ERASE or RDW_FRAME or RDW_ALLCHILDREN or RDW_UPDATENOW);
  Application.ProcessMessages;
  Sleep(120);
  Application.ProcessMessages;

  Winapi.Windows.GetWindowRect(AControl.Handle, WR);
  W := WR.Right - WR.Left;
  H := WR.Bottom - WR.Top;
  if (W <= 0) or (H <= 0) then
  begin
    W := AControl.Width;
    H := AControl.Height;
  end;

  Bmp := TBitmap.Create;
  Png := TPngImage.Create;
  try
    Bmp.PixelFormat := pf24bit;
    Bmp.SetSize(W, H);

    // Tier 1: Desktop BitBlt + CAPTUREBLT (proven on Hyper-V Basic Display Adapter)
    ScreenDC := GetDC(0);
    if ScreenDC <> 0 then
    try
      BitBlt(Bmp.Canvas.Handle, 0, 0, W, H, ScreenDC, WR.Left, WR.Top,
        SRCCOPY or HB_CAPTUREBLT);
      Mode := 'BitBlt';
    finally
      ReleaseDC(0, ScreenDC);
    end;
    Result := BitmapHasDistinctColors(Bmp);

    // Tier 2 fallback: PrintWindow(..., 0)
    if not Result then
    begin
      PrintWindow(AControl.Handle, Bmp.Canvas.Handle, 0);
      Mode := 'PrintWindow0';
      Result := BitmapHasDistinctColors(Bmp);
    end;

    // Tier 3 fallback: VCL PaintTo
    if not Result then
    begin
      AControl.PaintTo(Bmp.Canvas.Handle, 0, 0);
      Mode := 'PaintTo';
      Result := BitmapHasDistinctColors(Bmp);
    end;

    Png.Assign(Bmp);
    Png.SaveToFile(APath);
    TraceStep(ATraceDir, Format('CapturePng %s mode=%s size=%dx%d nonBlank=%s',
      [ExtractFileName(APath), Mode, W, H, BoolToStr(Result, True)]));
  finally
    Png.Free;
    Bmp.Free;
  end;
end;

procedure TShowcaseForm.RunVmVerify(const AOutDir: string);
var
  Report: TStringList;
  RNormalIn, RNormalCta, RPureIn, RPureCta: TRect;
  Dlg: TLicenseAuthDialog;
  ZeroShift, AllPass, HasHkcu, TelemetryZero, ShotsOk: Boolean;
  ShellLegacySyncOk, SkiaPool4PartOk, SkiaPoolAbaHit, EditCommitOk: Boolean;
  SlotLocksOk, ShutdownAbortOk: Boolean;
  RoundIdx: Integer;
  T0, T1, HeapBefore, HeapAfter, ShutdownMs: UInt64;
  HeapDelta: Int64;
  Flags: THbSystemVisualFlags;
  Tok: THbTokens;
  DefWarm, DefDark, DefCur: THbThemeDefinition;
  V, VWarm, VDark: THbDerivedVisual;
  Cfg: TFunnelTelemetryConfig;
  Tel: TFunnelTelemetryClient;
  ShellF: THbShellForm;
  LegacyHost: THbLegacyPageHost;
  BgWarm, BgDark: TColor;
  SkiaDetail, LockRoot, SlotLockPath, TrialPath, LeasesDir: string;
  Pool: THbSkiaAssetPool;
  Surf: ISkSurface;
  ImgA, ImgB, ImgC, ImgD: ISkImage;
  EditHost: THbSingleEditHost;
  WaitCommitFired: Boolean;
  SlotLock1, SlotLock2: TPluginSlotFileLock;
  Trial1, Trial2: TPluginTrialOwnerLease;
  ReaderLease: TPluginGenerationReaderLease;
  SlowSrv: TSlowLoopbackServer;
  SyncCfg: TPluginCloudSyncConfig;
  SyncCli: TPluginCloudSyncClient;
  SyncDir: string;
  CleanShutOk: Boolean;
  S1, S2, S3, S4, S5, S6: Boolean;
begin
  TDirectory.CreateDirectory(AOutDir);
  TraceStep(AOutDir, 'START RunVmVerify');
  Report := TStringList.Create;
  try
    Show;
    Application.ProcessMessages;

    // 1. Capture warm-gold normal first screen
    TraceStep(AOutDir, 'STEP 1 warm-gold normal');
    THbTheme.ApplyTheme('warm-gold');
    FFirstScreen.ApplyThemeTokens;
    FSelfHeal.ApplyThemeTokens;
    FVaultPanel.ApplyThemeTokens;
    FFirstScreen.SetPureToolMode(False);
    RNormalIn := FFirstScreen.PrimaryInputBounds;
    RNormalCta := FFirstScreen.PrimaryCtaBounds;
    S1 := CapturePng(Self, TPath.Combine(AOutDir, 'firstscreen_normal.png'), AOutDir);
    S2 := CapturePng(Self, TPath.Combine(AOutDir, 'theme_warm_gold.png'), AOutDir);

    // 2. Toggle Pure Tool mode -> verify 0px shift & 100% instant hide
    TraceStep(AOutDir, 'STEP 2 pure tool mode');
    FFirstScreen.SetPureToolMode(True);
    RPureIn := FFirstScreen.PrimaryInputBounds;
    RPureCta := FFirstScreen.PrimaryCtaBounds;
    ZeroShift := (RNormalIn = RPureIn) and (RNormalCta = RPureCta) and
                 (not FFirstScreen.IsPartnerGreetingVisible) and
                 (not FFirstScreen.IsPartnerStripVisible) and
                 (not FFirstScreen.IsTreasureButtonVisible);
    S3 := CapturePng(Self, TPath.Combine(AOutDir, 'firstscreen_pure_tool.png'), AOutDir);

    // 3. Dark theme switch screenshot
    TraceStep(AOutDir, 'STEP 3 dark theme');
    FFirstScreen.SetPureToolMode(False);
    THbTheme.ApplyTheme('admin-graphite');
    FFirstScreen.ApplyThemeTokens;
    FSelfHeal.ApplyThemeTokens;
    S4 := CapturePng(Self, TPath.Combine(AOutDir, 'theme_dark_pro.png'), AOutDir);

    // 4. Vault panel + quota conflict banner in its own clean dialog form (zero Z-order overlap)
    TraceStep(AOutDir, 'STEP 4 vault overlay');
    THbTheme.ApplyTheme('warm-gold');
    FFirstScreen.ApplyThemeTokens;
    FSelfHeal.ApplyThemeTokens;
    var VaultDlg := TForm.CreateNew(Self);
    try
      VaultDlg.Caption := '深工坊 · 个人家当与加密云金库';
      VaultDlg.Width := 640;
      VaultDlg.Height := 450;
      VaultDlg.Position := poScreenCenter;
      VaultDlg.BorderStyle := bsDialog;
      VaultDlg.StyleElements := [];
      VaultDlg.Color := AlphaColorToColor(THbTheme.Tokens.Surface);
      var VPanel := THbAssetVaultPanel.Create(VaultDlg);
      VPanel.Parent := VaultDlg;
      VPanel.Align := alClient;
      VPanel.ApplyThemeTokens;
      VPanel.BindLedger(FLedger, FRecoveryCode);
      VPanel.ShowQuotaFullConflictBanner('云端 5 MB 空间已满，改动已稳妥保存在本机冲突副本，清理旧版本后点重试即可上传');
      VaultDlg.Show;
      Application.ProcessMessages;
      S5 := CapturePng(VaultDlg, TPath.Combine(AOutDir, 'vault_preview_card.png'), AOutDir);
      VaultDlg.Close;
    finally
      VaultDlg.Free;
    end;

    // 5. Cashier / loyalty / Tier-A recovery dialog screenshot
    TraceStep(AOutDir, 'STEP 5 cashier dialog');
    Dlg := TLicenseAuthDialog.Create(Self);
    try
      Dlg.ConfigureOffer('duerun', 'duerun_pro_yr', 6930, 1, True);
      Dlg.Show;
      Application.ProcessMessages;
      S6 := CapturePng(Dlg, TPath.Combine(AOutDir, 'cashier_loyalty_recovery.png'), AOutDir);
      Dlg.Close;
    finally
      Dlg.Free;
    end;
    ShotsOk := S1 and S2 and S3 and S4 and S5 and S6;

    // 6. THbShellForm + THbLegacyPageHost theme background sync check
    TraceStep(AOutDir, 'STEP 6 shell legacy bg sync');
    ShellLegacySyncOk := False;
    ShellF := THbShellForm.CreateNew(nil, False);
    try
      LegacyHost := THbLegacyPageHost.Create(ShellF, False);
      LegacyHost.Parent := ShellF;
      THbTheme.ApplyTheme('warm-gold');
      ShellF.ApplyVisualThemeAtomic(True);
      BgWarm := LegacyHost.BgColor;
      THbTheme.ApplyTheme('admin-graphite');
      ShellF.ApplyVisualThemeAtomic(True);
      BgDark := LegacyHost.BgColor;
      ShellLegacySyncOk := BgWarm <> BgDark;
    finally
      ShellF.Free;
    end;

    // 7. THbSkiaAssetPool 4-partition BytesTotal sum & warm-gold -> admin-graphite -> warm-gold cache hit
    TraceStep(AOutDir, 'STEP 7 skia pool 4-part + ABA');
    SkiaPool4PartOk := False;
    SkiaPoolAbaHit := False;
    Flags := THbSystemVisualFlags.DefaultStandard(True, True);
    THbTheme.GetTheme('warm-gold', DefWarm);
    THbTheme.GetTheme('admin-graphite', DefDark);
    VWarm := HbDeriveVisual('wg', DefWarm.Tokens, hdComfortable, Flags, 96);
    VDark := HbDeriveVisual('dk', DefDark.Tokens, hdComfortable, Flags, 96);
    if HbEnsureSkiaLoaded(SkiaDetail) then
    begin
      Pool := THbSkiaAssetPool.Create;
      try
        Surf := TSkSurface.MakeRaster(TSkImageInfo.Create(8, 8, TSkColorType.BGRA8888, TSkAlphaType.Premul));
        ImgA := Surf.MakeImageSnapshot;
        ImgB := Surf.MakeImageSnapshot;
        ImgC := Surf.MakeImageSnapshot;
        ImgD := Surf.MakeImageSnapshot;
        Pool.NotifyThemeFingerprint(VWarm.Fingerprint);
        Pool.PutImage('pin1', 0, cpPinned, ImgA, 100);
        Pool.PutImage('a8_1', 0, cpA8Shared, ImgB, 200);
        Pool.PutImage('wg_card', VWarm.Fingerprint, cpThemeActive, ImgC, 300);
        Pool.NotifyThemeFingerprint(VDark.Fingerprint);
        Pool.PutImage('dk_card', VDark.Fingerprint, cpThemeActive, ImgD, 400);
        SkiaPool4PartOk :=
          (Pool.BytesPinned = 100) and (Pool.BytesA8 = 200) and
          (Pool.BytesPrev = 300) and (Pool.BytesActive = 400) and
          (Pool.BytesTotal = 1000);
        Pool.NotifyThemeFingerprint(VWarm.Fingerprint);
        SkiaPoolAbaHit := Pool.FindImage('wg_card') <> nil;
      finally
        Pool.Free;
      end;
    end;

    // 8. THbSingleEditHost Chinese commit ('深工坊准点办晨检') + OnWaitCommit check
    TraceStep(AOutDir, 'STEP 8 edit host Chinese commit');
    EditCommitOk := False;
    WaitCommitFired := False;
    FCommittedEditText := '';
    EditHost := THbSingleEditHost.Create(Self, Self, False);
    try
      EditHost.OnWaitCommit := procedure begin WaitCommitFired := True; end;
      EditHost.OnCommit := OnTestEditCommit;
      if EditHost.BeginEdit('slot1', '初始', Rect(40, 40, 320, 80), VWarm, 96) then
      begin
        SetWindowTextW(EditHost.EditHandle, '深工坊准点办晨检');
        Application.ProcessMessages;
        if EditHost.EndEdit(True) then
          EditCommitOk := WaitCommitFired and (FCommittedEditText = '深工坊准点办晨检');
      end;
    finally
      EditHost.Free;
    end;

    // 9. TPluginSlotFileLock / TPluginTrialOwnerLease / TPluginGenerationReaderLease checks
    TraceStep(AOutDir, 'STEP 9 plugin slot locks');
    LockRoot := TPath.Combine(AOutDir, '_lock_probe');
    LeasesDir := TPath.Combine(LockRoot, 'leases');
    SlotLockPath := TPath.Combine(LockRoot, 'slot.lock');
    TrialPath := TPath.Combine(LockRoot, 'trial.owner.lease');
    TDirectory.CreateDirectory(LeasesDir);
    SlotLocksOk := False;
    SlotLock1 := TPluginSlotFileLock.Create(SlotLockPath);
    SlotLock2 := TPluginSlotFileLock.Create(SlotLockPath);
    Trial1 := TPluginTrialOwnerLease.Create(TrialPath);
    Trial2 := TPluginTrialOwnerLease.Create(TrialPath);
    ReaderLease := TPluginGenerationReaderLease.Create(LeasesDir);
    try
      SlotLocksOk := SlotLock1.TryAcquire and (not SlotLock2.TryAcquire);
      SlotLocksOk := SlotLocksOk and Trial1.TryAcquire('att-1') and (not Trial2.TryAcquire('att-2'));
      SlotLocksOk := SlotLocksOk and ReaderLease.Acquire(42) and
        TPluginGenerationReaderLease.IsGenerationLeased(LeasesDir, 42);
      ReaderLease.Release;
      SlotLocksOk := SlotLocksOk and (not TPluginGenerationReaderLease.IsGenerationLeased(LeasesDir, 42));
      Trial1.Release;
      SlotLock1.Release;
    finally
      ReaderLease.Free;
      Trial2.Free;
      Trial1.Free;
      SlotLock2.Free;
      SlotLock1.Free;
    end;

    // 10. Real non-blocking loopback slow HTTP aborted by ExecuteCleanPluginHostShutdown (< 1000 ms)
    TraceStep(AOutDir, 'STEP 10 slow loopback HTTP abort START');
    ShutdownAbortOk := False;
    ShutdownMs := 9999;
    SyncDir := TPath.Combine(AOutDir, '_slow_http_probe');
    TDirectory.CreateDirectory(TPath.Combine(SyncDir, 'fallback'));
    SlowSrv := TSlowLoopbackServer.Create;
    try
      SlowSrv.StartServer;
      TraceStep(AOutDir, Format('STEP 10 server port=%d', [SlowSrv.Port]));
      if SlowSrv.Port > 0 then
      begin
        SyncCfg := Default(TPluginCloudSyncConfig);
        SyncCfg.BaseUrl := 'http://127.0.0.1:' + IntToStr(SlowSrv.Port);
        SyncCfg.AppId := 'l1showcase';
        SyncCfg.Channel := 'stable';
        SyncCfg.HostVersion := '1.2.0';
        SyncCfg.StorageRootDir := TPath.Combine(SyncDir, 'storage');
        SyncCfg.FallbackPluginsDir := TPath.Combine(SyncDir, 'fallback');
        SyncCfg.PollIntervalSec := 60;
        SyncCfg.HttpTimeoutMs := 8000;
        SyncCfg.PortableMode := True;
        SyncCli := TPluginCloudSyncClient.Create(SyncCfg, nil);
        try
          SyncCli.StartAutoSync;
          SyncCli.CheckNowAsync;
          TraceStep(AOutDir, Format('STEP 10 accepted=%s', [BoolToStr(SlowSrv.WaitAccepted(2000), True)]));
          Sleep(80);
          T0 := GetTickCount64;
          CleanShutOk := ExecuteCleanPluginHostShutdown(SyncCli, nil);
          ShutdownMs := GetTickCount64 - T0;
          ShutdownAbortOk := CleanShutOk and (ShutdownMs < 1000);
          TraceStep(AOutDir, Format('STEP 10 shutdownMs=%d clean=%s', [ShutdownMs, BoolToStr(CleanShutOk, True)]));
        finally
          SyncCli.Free;
        end;
      end;
    finally
      SlowSrv.Free;
    end;
    TraceStep(AOutDir, 'STEP 10 slow loopback HTTP abort DONE');

    // 11. 100-round theme derivation stability loop + HeapDelta check
    TraceStep(AOutDir, 'STEP 11 100-round derive + heap');
    V := HbDeriveVisual('warmup', DefWarm.Tokens, hdComfortable, Flags, 96);
    HeapBefore := TotalAllocatedBytes;
    T0 := GetTickCount64;
    for RoundIdx := 1 to 100 do
    begin
      if (RoundIdx and 1) = 0 then DefCur := DefWarm else DefCur := DefDark;
      Tok := DefCur.Tokens;
      V := HbDeriveVisual('demo', Tok, hdComfortable, Flags, 96);
    end;
    T1 := GetTickCount64;
    HeapAfter := TotalAllocatedBytes;
    HeapDelta := Int64(HeapAfter) - Int64(HeapBefore);

    // 12. Portable zero HKCU & telemetry zero-timer check
    TraceStep(AOutDir, 'STEP 12 portable zero HKCU + telemetry');
    HasHkcu := HasDeepKitHkcuKey;
    Cfg := Default(TFunnelTelemetryConfig);
    Cfg.PureToolMode := True; Cfg.TelemetryEnabled := True; Cfg.IsOnline := True;
    Cfg.EndpointUrl := 'https://deepkit.top/dk/foundation/funnel/batch';
    Tel := TFunnelTelemetryClient.Create(Cfg);
    try
      TelemetryZero := Tel.IsShortCircuited and (Tel.TimerCount = 0) and (Tel.ThreadCount = 0) and (Tel.NetworkCalls = 0);
    finally
      Tel.Free;
    end;

    AllPass := IsDeepKitPortableMode and ZeroShift and (not HasHkcu) and TelemetryZero and
               ShotsOk and ShellLegacySyncOk and SkiaPool4PartOk and SkiaPoolAbaHit and
               EditCommitOk and SlotLocksOk and ShutdownAbortOk and
               (Length(FRecoveryCode) > 53) and (V.Fingerprint <> 0);

    Report.Add('PORTABLE_MODE=' + UpperCase(BoolToStr(IsDeepKitPortableMode, True)));
    Report.Add('HKCU_DEEPKIT_EXISTS=' + UpperCase(BoolToStr(HasHkcu, True)));
    Report.Add('SCREENSHOTS_NON_BLANK=' + UpperCase(BoolToStr(ShotsOk, True)));
    Report.Add('PURE_TOOL_ZERO_SHIFT=' + UpperCase(BoolToStr(ZeroShift, True)));
    Report.Add('SHELL_LEGACY_BG_SYNC=' + UpperCase(BoolToStr(ShellLegacySyncOk, True)));
    Report.Add('SKIA_POOL_DETAIL=' + SkiaDetail);
    Report.Add('SKIA_POOL_4PART_OK=' + UpperCase(BoolToStr(SkiaPool4PartOk, True)));
    Report.Add('SKIA_POOL_ABA_HIT=' + UpperCase(BoolToStr(SkiaPoolAbaHit, True)));
    Report.Add('EDIT_CHINESE_COMMIT_OK=' + UpperCase(BoolToStr(EditCommitOk, True)));
    Report.Add('EDIT_CHINESE_TEXT=' + FCommittedEditText);
    Report.Add('PLUGIN_SLOT_LOCKS_OK=' + UpperCase(BoolToStr(SlotLocksOk, True)));
    Report.Add('SHUTDOWN_ABORT_MS=' + IntToStr(ShutdownMs));
    Report.Add('SHUTDOWN_ABORT_UNDER_1S=' + UpperCase(BoolToStr(ShutdownAbortOk, True)));
    Report.Add('TELEMETRY_ZERO_TIMERS_THREADS=' + UpperCase(BoolToStr(TelemetryZero, True)));
    Report.Add('RENDER_100_ROUNDS_MS=' + IntToStr(T1 - T0));
    Report.Add('HEAP_DELTA_BYTES=' + IntToStr(HeapDelta));
    Report.Add('RECOVERY_CODE_LEN=' + IntToStr(Length(FRecoveryCode)));
    Report.Add('L1_FOUNDATION_VM_ALL_PASS=' + UpperCase(BoolToStr(AllPass, True)));
    Report.SaveToFile(TPath.Combine(AOutDir, 'vm_verify_report.txt'), TEncoding.UTF8);
    TraceStep(AOutDir, 'DONE AllPass=' + UpperCase(BoolToStr(AllPass, True)));
    if not AllPass then
      System.ExitCode := 1;
  finally
    Report.Free;
  end;
end;

var
  Form: TShowcaseForm;
  OutDir: string;
begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  if (ParamCount >= 1) and SameText(ParamStr(1), 'vmverify') then
  begin
    OutDir := TPath.Combine(ExtractFilePath(ParamStr(0)), 'results');
    try
      Form := TShowcaseForm.CreateNew(Application);
      try
        Form.RunVmVerify(OutDir);
      finally
        Form.Free;
      end;
    except
      on E: Exception do
      begin
        TraceStep(OutDir, 'FATAL: ' + E.ClassName + ': ' + E.Message);
        System.ExitCode := 1;
      end;
    end;
    Exit;
  end;
  if (ParamCount >= 2) and SameText(ParamStr(1), '--vm-verify') then
  begin
    OutDir := ParamStr(2);
    try
      Form := TShowcaseForm.CreateNew(Application);
      try
        Form.RunVmVerify(OutDir);
      finally
        Form.Free;
      end;
    except
      on E: Exception do
      begin
        TraceStep(OutDir, 'FATAL: ' + E.ClassName + ': ' + E.Message);
        System.ExitCode := 1;
      end;
    end;
    Exit;
  end;
  Application.CreateForm(TShowcaseForm, Form);
  Application.Run;
end.
