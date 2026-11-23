program Test.WO20261123.HbP0P2Full;

{$APPTYPE CONSOLE}

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  System.SysUtils,
  System.StrUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.Diagnostics,
  System.Generics.Collections,
  Vcl.Forms,
  Vcl.Controls,
  Vcl.Graphics,
  DeepBase.HB.Core,
  DeepBase.HB.Palettes,
  DeepBase.HB.PerfTier,
  DeepBase.HB.StyleResolver,
  {$IFDEF TEST_P2}
  DeepBase.HB.ViewportEngine,
  DeepBase.HB.Waterfall.Types,
  DeepBase.VCL.HB.Waterfall,
  {$ENDIF}
  DeepBase.VCL.HB.RenderInfra,
  {$IFDEF TEST_P1}
  DeepBase.VCL.HB.GraphicControl,
  DeepBase.VCL.HB.Cards,
  {$ENDIF}
  DeepBase.VCL.HB.Controls;

var
  GTotal: Integer = 0;
  GPassed: Integer = 0;

procedure Check(ACond: Boolean; const AName, ADetail: string);
begin
  Inc(GTotal);
  if ACond then
  begin
    Inc(GPassed);
    Writeln(Format('[PASS] %s (%s)', [AName, ADetail]));
  end
  else
  begin
    Writeln(Format('[FAIL] %s (%s)', [AName, ADetail]));
    Halt(1);
  end;
end;

function GetProcessGdiCount: DWORD;
begin
  Result := GetGuiResources(GetCurrentProcess, GR_GDIOBJECTS);
end;

function GetProcessUserCount: DWORD;
begin
  Result := GetGuiResources(GetCurrentProcess, GR_USEROBJECTS);
end;

function GetAllocatedBlockCount: Int64;
var
  State: TMemoryManagerState;
  I: Integer;
begin
  GetMemoryManagerState(State);
  Result := State.AllocatedMediumBlockCount + State.AllocatedLargeBlockCount;
  for I := Low(State.SmallBlockTypeStates) to High(State.SmallBlockTypeStates) do
    Inc(Result, State.SmallBlockTypeStates[I].AllocatedBlockCount);
end;

{ --- P0 Tests --- }

type
  TSelfUnsubTarget = class
  public
    Ticks: Integer;
    LastDelta: Double;
    HandleId: Integer;
    procedure OnTick(ADeltaMs: Double);
  end;

procedure TSelfUnsubTarget.OnTick(ADeltaMs: Double);
begin
  Inc(Ticks);
  LastDelta := ADeltaMs;
  if Ticks = 1 then
    THbAnimationScheduler.Instance.Unsubscribe(HandleId);
end;

procedure RunP0Tests;
var
  Sched: THbAnimationScheduler;
  T1, T2: TSelfUnsubTarget;
  Tokens: THbTokens;
  BtnStyle: THbResolvedButtonStyle;
  BdgStyle: THbResolvedBadgeStyle;
  Bmp: TBitmap;
  Scope: THbPaintScope;
  Br: TGPSolidBrush;
  Pn: TGPPen;
begin
  RegisterBuiltInThemes;
  THbTheme.ApplyTheme('huanjin-gold', hdComfortable);
  Tokens := THbTheme.Tokens;

  // P0-1: AnimationScheduler single timer, tombstone re-entrancy & DeltaMs clamp <= 50ms
  Sched := THbAnimationScheduler.Instance;
  Sched.ClearAll;
  Check(not Sched.IsRunning, 'P0_AnimSched_IdleStopped', 'timer disabled when 0 active');

  T1 := TSelfUnsubTarget.Create;
  T2 := TSelfUnsubTarget.Create;
  try
    T1.HandleId := Sched.Subscribe(T1.OnTick);
    T2.HandleId := Sched.Subscribe(T2.OnTick);
    Check(Sched.ActiveCount = 2, 'P0_AnimSched_ActiveCount2', IntToStr(Sched.ActiveCount));
    Check(Sched.IsRunning, 'P0_AnimSched_Running', 'single timer enabled');

    // Step with huge 500ms delta (simulating modal/drag stall) -> must clamp to 50ms
    // Both T1 and T2 self-unsubscribe inside callback -> tombstone compaction must not crash
    Sched.StepForTest(500.0);
    Check((T1.Ticks = 1) and (T2.Ticks = 1), 'P0_AnimSched_ReentrantSelfUnsubSafe',
      Format('t1=%d t2=%d', [T1.Ticks, T2.Ticks]));
    Check(T1.LastDelta <= 50.001, 'P0_AnimSched_DeltaClamped50ms', Format('delta=%.2f', [T1.LastDelta]));
    Check((Sched.ActiveCount = 0) and (not Sched.IsRunning), 'P0_AnimSched_AutoStopAtZero',
      Format('active=%d running=%s', [Sched.ActiveCount, BoolToStr(Sched.IsRunning, True)]));
  finally
    T1.Free;
    T2.Free;
  end;

  // P0-2: GDI+ Lock-Free Scratchpad + THbPaintScope rcPaint clipping
  Bmp := TBitmap.Create;
  try
    Bmp.SetSize(160, 48);
    Scope := THbPaintScope.BeginPaint(Bmp.Canvas, Rect(4, 4, 156, 44));
    try
      Br := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Primary));
      Pn := THbGdiPlusScratchpad.Pen(ColorToARGB(Tokens.Border), 1.0);
      Check((Br <> nil) and (Pn <> nil), 'P0_Scratchpad_BrushAndPenValid', 'reused main-thread instances');
      Check(Br = THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Danger)),
        'P0_Scratchpad_SingleBrushReusedInPlace', 'same TGPSolidBrush instance mutated via SetColor');
      Scope.Graphics.FillRectangle(Br, 0.0, 0.0, 100.0, 30.0);
      Scope.Graphics.DrawRectangle(Pn, 0.5, 0.5, 99.0, 29.0);
    finally
      Scope.EndPaint;
    end;
  finally
    Bmp.Free;
  end;

  // P0-3: Core THbStyleResolver pure functional SSOT
  BtnStyle := THbStyleResolver.ResolveButton(Tokens, hbkPrimary, hbsNormal, 0.0, Tokens.Surface);
  Check((BtnStyle.BgColor = Tokens.Primary) and (BtnStyle.TextColor = Tokens.OnPrimary) and (BtnStyle.Elevation = 1),
    'P0_StyleResolver_PrimaryNormal', Format('elev=%d', [BtnStyle.Elevation]));
  BtnStyle := THbStyleResolver.ResolveButton(Tokens, hbkPrimary, hbsDisabled, 0.0, Tokens.Surface);
  Check(BtnStyle.Elevation = 0, 'P0_StyleResolver_DisabledZeroElevation', Format('elev=%d', [BtnStyle.Elevation]));
  BdgStyle := THbStyleResolver.ResolveBadge(Tokens, btSuccess);
  Check(BdgStyle.TextColor = Tokens.Success, 'P0_StyleResolver_BadgeSuccess', 'matches Tokens.Success');
end;

{ --- P1 Tests --- }
{$IFDEF TEST_P1}

type
  TTestGraphicChip = class(THbGraphicControl)
  public
    RelayoutHits: Integer;
  protected
    procedure RelayoutMetrics(ANewPPI: Integer); override;
    procedure Paint; override;
  end;

procedure TTestGraphicChip.RelayoutMetrics(ANewPPI: Integer);
begin
  Inc(RelayoutHits);
  inherited;
end;

procedure TTestGraphicChip.Paint;
var
  Scope: THbPaintScope;
  Br: TGPSolidBrush;
begin
  inherited;
  Scope := THbPaintScope.BeginPaint(Canvas, ClientRect);
  try
    Br := THbGdiPlusScratchpad.SolidBrush(ColorToARGB(GetContainerBgColor));
    Scope.Graphics.FillRectangle(Br, 0.0, 0.0, Width, Height);
  finally
    Scope.EndPaint;
  end;
end;

procedure RunP1Tests;
var
  Form: TForm;
  Card: THbCard;
  GChip: TTestGraphicChip;
  UserBefore, UserAfter: DWORD;
  I: Integer;
  S1, S2: TSize;
  Bmp: TBitmap;
  Flex: THbFlexPanel;
  Btn1, Btn2: THbButton;
begin
  RegisterBuiltInThemes;
  THbTheme.ApplyTheme('huanjin-gold', hdComfortable);

  // P1-1: THbGraphicControl zero-HWND + Parent-chain surface + RelayoutMetrics
  Form := TForm.CreateNew(nil);
  try
    Form.SetBounds(0, 0, 640, 480);
    Card := THbCard.Create(Form);
    Card.Parent := Form;
    Card.SetBounds(16, 16, 400, 200);
    Form.HandleNeeded;
    Card.HandleNeeded;

    UserBefore := GetProcessUserCount;
    for I := 1 to 50 do
    begin
      GChip := TTestGraphicChip.Create(Card);
      GChip.Parent := Card;
      GChip.SetBounds((I mod 5) * 70, (I div 5) * 18, 64, 16);
    end;
    UserAfter := GetProcessUserCount;
    Check(UserAfter = UserBefore, 'P1_GraphicControl_50Instances_ZeroUserHandles',
      Format('before=%d after=%d', [UserBefore, UserAfter]));

    GChip := TTestGraphicChip(Card.Controls[0]);
    Check(GChip.GetContainerBgColor = Card.GetSurfaceColor, 'P1_GraphicControl_ParentChainSurface',
      'resolved surface via Parent without HWND');
    GChip.NotifyDpiChanged(192);
    Check(GChip.RelayoutHits >= 1, 'P1_GraphicControl_RelayoutMetricsHook',
      Format('hits=%d', [GChip.RelayoutHits]));

    // P1-2: 9-Slice Shadow Cache
    THbShadowCache.Clear;
    Bmp := TBitmap.Create;
    try
      Bmp.SetSize(200, 100);
      THbShadowCache.DrawShadow(Bmp.Canvas.Handle, Rect(10, 10, 190, 90), 12, 1, False, 96);
      Check(THbShadowCache.CacheCount = 1, 'P1_ShadowCache_BakedAndCached', IntToStr(THbShadowCache.CacheCount));
      THbShadowCache.DrawShadow(Bmp.Canvas.Handle, Rect(10, 10, 190, 90), 12, 1, False, 96);
      Check(THbShadowCache.CacheCount = 1, 'P1_ShadowCache_HitNoDup', IntToStr(THbShadowCache.CacheCount));
    finally
      Bmp.Free;
    end;

    // P1-3: Text Measure LRU Cache
    THbTextMeasureCache.Clear;
    Bmp := TBitmap.Create;
    try
      Bmp.SetSize(16, 16);
      S1 := THbTextMeasureCache.MeasureText(Bmp.Canvas.Handle, '杭州创业三周年纪念日卡片标题', 'Microsoft YaHei UI', 14.0, 0, 240, True);
      S2 := THbTextMeasureCache.MeasureText(Bmp.Canvas.Handle, '杭州创业三周年纪念日卡片标题', 'Microsoft YaHei UI', 14.0, 0, 240, True);
      Check((S1.cx = S2.cx) and (S1.cy = S2.cy) and (S1.cx > 0) and (THbTextMeasureCache.CacheCount = 1),
        'P1_TextMeasureCache_HitExact', Format('%dx%d count=%d', [S1.cx, S1.cy, THbTextMeasureCache.CacheCount]));
    finally
      Bmp.Free;
    end;

    // P1-4: THbFlexPanel BeginDeferWindowPos layout + Gate #10 offscreen geometry check
    Flex := THbFlexPanel.Create(Form);
    Flex.Parent := Form;
    Flex.SetBounds(16, 230, 500, 60);
    Btn1 := THbButton.Create(Flex); Btn1.Parent := Flex; Btn1.Caption := '确认提交'; Btn1.SetBounds(0, 0, 120, 36);
    Btn2 := THbButton.Create(Flex); Btn2.Parent := Flex; Btn2.Caption := '取消返回'; Btn2.SetBounds(0, 0, 120, 36);
    Flex.Reflow;
    Check(Btn2.Left >= Btn1.Left + Btn1.Width, 'P1_Gate10_FlexNoOverlap',
      Format('btn1=[%d..%d] btn2=[%d..%d]', [Btn1.Left, Btn1.Left + Btn1.Width, Btn2.Left, Btn2.Left + Btn2.Width]));
  finally
    Form.Free;
  end;
end;

{$ENDIF}

{ --- P2 Tests (ViewportEngine + Waterfall Virtualization + Gates #8 & #9) --- }
{$IFDEF TEST_P2}

procedure RunP2Tests;
var
  VE: THbViewportEngine;
  I, FirstIdx, LastIdx, AnchorOffset: Integer;
  Sw: TStopwatch;
  Form: TForm;
  WF: THbFacetWaterfall;
  UserPeak, GdiPeak: DWORD;
  Btn: THbButton;
  Bmp: TBitmap;
  Gdi0, Gdi1, User0, User1: DWORD;
  Blk0, Blk1: Int64;
  FrameMs: TList<Double>;
  P95Ms: Double;
begin
  // P2-1: THbViewportEngine 10,000 variable-height items O(log N) lookup & anchor preservation
  VE := THbViewportEngine.Create;
  try
    VE.BeginUpdate;
    try
      for I := 0 to 9999 do
        VE.AddItem('item_' + IntToStr(I), 72 + (I mod 5) * 18);
    finally
      VE.EndUpdate;
    end;
    Sw := TStopwatch.StartNew;
    for I := 0 to 4999 do
      VE.GetVisibleRange(I * 150, 800, 2, FirstIdx, LastIdx);
    Sw.Stop;
    Check((FirstIdx >= 0) and (LastIdx >= FirstIdx) and (Sw.Elapsed.TotalMilliseconds < 30.0),
      'P2_ViewportEngine_10k_5000RangeQueries',
      Format('range=[%d..%d] %.2f ms', [FirstIdx, LastIdx, Sw.Elapsed.TotalMilliseconds]));

    // Update item height and verify stable ID anchor offset recalculates cleanly
    VE.SetItemHeight('item_500', 220);
    Check(VE.TryGetItemTop('item_501', AnchorOffset) and (AnchorOffset > 0),
      'P2_ViewportEngine_AnchorUpdate', Format('item_501.top=%d', [AnchorOffset]));
  finally
    VE.Free;
  end;

  // P2-2: Gate #8 — 1,000-card Virtualized THbFacetWaterfall USER < 250, GDI < 150
  Form := TForm.CreateNew(nil);
  try
    Form.SetBounds(0, 0, 1024, 680);
    WF := THbFacetWaterfall.Create(Form);
    WF.Parent := Form;
    WF.Align := alClient;
    WF.Granularity := gFinest;
    Form.HandleNeeded;
    WF.HandleNeeded;

    Sw := TStopwatch.StartNew;
    WF.BeginUpdate;
    try
      WF.AddFacet('cat_1', '核心推进', 500);
      WF.AddFacet('cat_2', '常规观察', 500);
      for I := 1 to 1000 do
        WF.AddCard('wc_' + IntToStr(I), IfThen(I mod 2 = 0, 'cat_1', 'cat_2'),
          '分类', '瀑布卡片 #' + IntToStr(I), '摘要行 #' + IntToStr(I));
    finally
      WF.EndUpdate;
    end;
    Sw.Stop;

    UserPeak := GetProcessUserCount;
    GdiPeak := GetProcessGdiCount;
    Check((WF.GetVisibleCardCount = 1000) and (UserPeak < 250) and (GdiPeak < 150),
      'P2_Gate8_1000CardWaterfall_HandleBudget',
      Format('visible=%d USER=%d(<250) GDI=%d(<150) build=%.2fms',
        [WF.GetVisibleCardCount, UserPeak, GdiPeak, Sw.Elapsed.TotalMilliseconds]));
  finally
    Form.Free;
  end;

  // P2-3: Gate #9 — 500 Steady-State Frames: GDI/USER delta == 0, Heap Block delta == 0, P95 < 4.0ms
  Form := TForm.CreateNew(nil);
  Bmp := TBitmap.Create;
  FrameMs := TList<Double>.Create;
  try
    Form.SetBounds(0, 0, 320, 120);
    Btn := THbButton.Create(Form);
    Btn.Parent := Form;
    Btn.SetBounds(20, 20, 180, 40);
    Btn.Caption := '稳态零泄漏压测';
    Btn.Kind := bkPrimary;
    Form.HandleNeeded;
    Btn.HandleNeeded;
    Bmp.SetSize(180, 40);

    // Warmup 100 frames
    for I := 1 to 100 do
      Btn.PaintTo(Bmp.Canvas.Handle, 0, 0);

    FrameMs.Capacity := 500;
    Gdi0 := GetProcessGdiCount;
    User0 := GetProcessUserCount;
    Blk0 := GetAllocatedBlockCount;

    for I := 1 to 500 do
    begin
      Sw := TStopwatch.StartNew;
      Btn.PaintTo(Bmp.Canvas.Handle, 0, 0);
      Sw.Stop;
      FrameMs.Add(Sw.Elapsed.TotalMilliseconds);
    end;

    Gdi1 := GetProcessGdiCount;
    User1 := GetProcessUserCount;
    Blk1 := GetAllocatedBlockCount;

    FrameMs.Sort;
    P95Ms := FrameMs[Round((FrameMs.Count - 1) * 0.95)];

    Check((Gdi1 = Gdi0) and (User1 = User0), 'P2_Gate9_500Frames_ZeroHandleLeak',
      Format('GDI:%d->%d USER:%d->%d', [Gdi0, Gdi1, User0, User1]));
    Check(Blk1 <= Blk0, 'P2_Gate9_500Frames_ZeroHeapBlockGrowth',
      Format('blocks:%d->%d', [Blk0, Blk1]));
    Check(P95Ms < 4.0, 'P2_Gate9_500Frames_P95Under4ms',
      Format('P95=%.3f ms', [P95Ms]));
  finally
    FrameMs.Free;
    Bmp.Free;
    Form.Free;
  end;
end;

{$ENDIF}

var
  Phase: string;
begin
  try
    Application.Initialize;
    Phase := 'all';
    if ParamCount >= 1 then
      Phase := LowerCase(ParamStr(1));

    if (Phase = 'p0') or (Phase = 'all') then
      RunP0Tests;
    {$IFDEF TEST_P1}
    if (Phase = 'p1') or (Phase = 'all') then
      RunP1Tests;
    {$ENDIF}
    {$IFDEF TEST_P2}
    if (Phase = 'p2') or (Phase = 'all') then
      RunP2Tests;
    {$ENDIF}

    Writeln(Format('=== ALL %d/%d HB P0-P2 TESTS PASSED (phase=%s) ===', [GPassed, GTotal, Phase]));
    ExitCode := 0;
  except
    on E: Exception do
    begin
      Writeln('[EXCEPTION] ' + E.ClassName + ': ' + E.Message);
      ExitCode := 1;
    end;
  end;
end.
