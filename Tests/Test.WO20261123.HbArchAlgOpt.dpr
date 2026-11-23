program Test.WO20261123.HbArchAlgOpt;

{$APPTYPE CONSOLE}

uses
  Winapi.Windows,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  System.SysUtils,
  System.StrUtils,
  System.Classes,
  System.Diagnostics,
  System.Generics.Collections,
  Vcl.Forms,
  Vcl.Controls,
  DeepBase.HB.Core,
  DeepBase.HB.Palettes,
  DeepBase.HB.PerfTier,
  DeepBase.HB.Selection.Types,
  DeepBase.HB.Waterfall.Types,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Waterfall,
  DeepBase.VCL.HB.VirtualList;

type
  TBenchListener = class
  public
    Hits: Integer;
    procedure OnThemeChange(Sender: TObject);
  end;

procedure TBenchListener.OnThemeChange(Sender: TObject);
begin
  Inc(Hits);
end;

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

procedure Test1_ThemeTokenSnapshotAndIsDarkSurface;
var
  I: Integer;
  T1, T2: THbTokens;
  Sw: TStopwatch;
begin
  RegisterBuiltInThemes;
  THbTheme.ApplyTheme('huanjin-gold', hdComfortable);
  T1 := THbTheme.Tokens;
  Check(not THbTheme.IsDarkSurface, 'T1a_LightTheme_IsDarkSurface_False', 'huanjin-gold surface is light');
  Check(Abs(T1.RowHeightScale - 1.0) < 0.001, 'T1b_Comfortable_RowHeightScale', FloatToStr(T1.RowHeightScale));

  THbTheme.SetDensity(hdCompact);
  T2 := THbTheme.Tokens;
  Check(Abs(T2.RowHeightScale - 0.85) < 0.001, 'T1c_Compact_Invalidates_Cache', FloatToStr(T2.RowHeightScale));

  THbTheme.ApplyTheme('ocean-deep', hdComfortable);
  Check(THbTheme.IsDarkSurface, 'T1d_DarkTheme_IsDarkSurface_True', 'ocean-deep surface is dark');

  Sw := TStopwatch.StartNew;
  for I := 1 to 100000 do
  begin
    T1 := THbTheme.Tokens;
    if not THbTheme.IsDarkSurface then
      Halt(2);
  end;
  Sw.Stop;
  Check(Sw.Elapsed.TotalMilliseconds < 120.0, 'T1e_100k_Tokens_And_IsDarkSurface_Cached',
    Format('%.2f ms', [Sw.Elapsed.TotalMilliseconds]));
  THbTheme.ApplyTheme('huanjin-gold', hdComfortable);
end;

procedure Test2_O1ListenerHashIndexAndBroadcast;
const
  N = 1200;
var
  Arr: array[0..N - 1] of TBenchListener;
  I, TotalHits: Integer;
  Sw: TStopwatch;
begin
  for I := 0 to N - 1 do
    Arr[I] := TBenchListener.Create;
  try
    Sw := TStopwatch.StartNew;
    for I := 0 to N - 1 do
    begin
      THbTheme.AddListener(Arr[I].OnThemeChange);
      // Duplicate registration must be O(1) deduped
      THbTheme.AddListener(Arr[I].OnThemeChange);
    end;
    for I := 0 to (N div 2) - 1 do
      THbTheme.RemoveListener(Arr[I].OnThemeChange);

    THbTheme.BroadcastChange;
    Sw.Stop;

    TotalHits := 0;
    for I := 0 to N - 1 do
      Inc(TotalHits, Arr[I].Hits);

    Check(TotalHits = (N - (N div 2)), 'T2a_O1Listener_ExactSurvivingNotified',
      Format('hits=%d expected=%d', [TotalHits, N - (N div 2)]));
    Check(Sw.Elapsed.TotalMilliseconds < 150.0, 'T2b_O1Listener_BatchAddRemoveBroadcast_Fast',
      Format('%.2f ms', [Sw.Elapsed.TotalMilliseconds]));
  finally
    for I := 0 to N - 1 do
    begin
      THbTheme.RemoveListener(Arr[I].OnThemeChange);
      Arr[I].Free;
    end;
  end;
end;

procedure Test3_PerfTierIdleGapProtection;
var
  I: Integer;
begin
  THbPerfTier.Reset;
  for I := 1 to 9 do
    THbPerfTier.RecordFrameInterval(12.0);
  // Start stopwatch via RecordTick, then sleep > IDLE_GAP_RESET_MS (260ms)
  THbPerfTier.RecordTick;
  Sleep(270);
  THbPerfTier.RecordTick;
  Check(THbPerfTier.SampleCount = 9, 'T3a_IdleGap_DoesNotRecordBogusLagSample',
    Format('SampleCount=%d', [THbPerfTier.SampleCount]));
  Check(THbPerfTier.Current = pfFull, 'T3b_IdleGap_Preserves_pfFull',
    Format('Tier=%d', [Ord(THbPerfTier.Current)]));
  THbPerfTier.Reset;
end;

procedure Test4_WaterfallHashIndexAndBeginEndUpdate;
var
  Form: TForm;
  WF: THbFacetWaterfall;
  I: Integer;
  ParentId: string;
  Card: THbWaterfallCardData;
  Sw: TStopwatch;
begin
  Form := TForm.CreateNew(nil);
  try
    Form.SetBounds(0, 0, 960, 640);
    WF := THbFacetWaterfall.Create(Form);
    WF.Parent := Form;
    WF.Align := alClient;
    WF.Granularity := gFinest;

    Sw := TStopwatch.StartNew;
    WF.BeginUpdate;
    try
      WF.AddFacet('cat_a', '核心推进', 150);
      WF.AddFacet('cat_b', '常规观察', 150);
      for I := 1 to 300 do
      begin
        if I <= 10 then
          ParentId := ''
        else
          ParentId := 'c_' + IntToStr(((I - 1) div 10));
        WF.AddCard(
          'c_' + IntToStr(I),
          IfThen(I mod 2 = 0, 'cat_a', 'cat_b'),
          IfThen(I mod 2 = 0, '核心推进', '常规观察'),
          '卡片 #' + IntToStr(I),
          '摘要 #' + IntToStr(I),
          '详情 #' + IntToStr(I),
          '',
          wisNormal,
          btBrand,
          ParentId
        );
      end;
    finally
      WF.EndUpdate;
    end;

    for I := 1 to 300 do
    begin
      if not WF.FindCard('c_' + IntToStr(I), Card) then
        Halt(3);
      if not WF.IsCardVisible(Card) then
        Halt(4);
    end;
    Sw.Stop;

    Check(WF.GetVisibleCardCount = 300, 'T4a_Waterfall_300Cards_Visible',
      Format('visible=%d', [WF.GetVisibleCardCount]));
    Check(Sw.Elapsed.TotalMilliseconds < 350.0, 'T4b_Waterfall_BeginEndUpdate_And_O1Lookup_Fast',
      Format('%.2f ms', [Sw.Elapsed.TotalMilliseconds]));

    WF.SetCardCollapsed('c_1', True);
    Check(WF.FindCard('c_11', Card) and (not WF.IsCardVisible(Card)),
      'T4c_Waterfall_AncestorCollapse_PropagatesViaHashIndex', 'c_11 hidden when c_1 collapsed');
  finally
    Form.Free;
  end;
end;

procedure Test5_SelectionManagerFastPathAndVirtualListFilter;
var
  Form: TForm;
  VL: THbVirtualList;
  I: Integer;
  Sw: TStopwatch;
begin
  Form := TForm.CreateNew(nil);
  try
    Form.SetBounds(0, 0, 800, 600);
    VL := THbVirtualList.Create(Form);
    VL.Parent := Form;
    VL.Align := alClient;

    VL.BeginUpdate;
    try
      for I := 1 to 2000 do
        VL.AddItem('id_' + IntToStr(I), 'g1', '分组A',
          '联系人_' + IntToStr(I),
          IfThen(I mod 25 = 0, '华东仓扩建专项', '日常跟进摘要'),
          '次行信息');
    finally
      VL.EndUpdate;
    end;

    Sw := TStopwatch.StartNew;
    for I := 1 to 2000 do
      if VL.SelectionManager.VisibleSelectedCount <> 0 then
        Halt(5);
    Sw.Stop;
    Check(Sw.Elapsed.TotalMilliseconds < 15.0, 'T5a_SelectionManager_EmptyFastPath_O1',
      Format('%.2f ms for 2000 calls', [Sw.Elapsed.TotalMilliseconds]));

    Sw := TStopwatch.StartNew;
    VL.SearchFilter := '华东仓扩建';
    Sw.Stop;
    Check(VL.FilteredCount = 80, 'T5b_VirtualList_FastFilter_ExactCount',
      Format('filtered=%d in %.2f ms', [VL.FilteredCount, Sw.Elapsed.TotalMilliseconds]));
  finally
    Form.Free;
  end;
end;

procedure Test6_CachedFontEmptyNameDedup;
var
  F1, F2: TGPFont;
begin
  F1 := GetCachedFont('', 14.0, FontStyleRegular);
  F2 := GetCachedFont(THbTheme.Tokens.FontFamily, 14.0, FontStyleRegular);
  Check(F1 = F2, 'T6_GetCachedFont_EmptyName_SharesDefaultFamilyEntry',
    Format('ptr1=%p ptr2=%p', [Pointer(F1), Pointer(F2)]));
end;

begin
  try
    Application.Initialize;
    Test1_ThemeTokenSnapshotAndIsDarkSurface;
    Test2_O1ListenerHashIndexAndBroadcast;
    Test3_PerfTierIdleGapProtection;
    Test4_WaterfallHashIndexAndBeginEndUpdate;
    Test5_SelectionManagerFastPathAndVirtualListFilter;
    Test6_CachedFontEmptyNameDedup;
    Writeln(Format('=== ALL %d/%d HB ARCH/ALG/IMPL OPTIMIZATION TESTS PASSED ===', [GPassed, GTotal]));
    ExitCode := 0;
  except
    on E: Exception do
    begin
      Writeln('[EXCEPTION] ' + E.ClassName + ': ' + E.Message);
      ExitCode := 1;
    end;
  end;
end.
