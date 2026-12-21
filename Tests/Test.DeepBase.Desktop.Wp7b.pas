unit Test.DeepBase.Desktop.Wp7b;

{ ============================================================================
  Test.DeepBase.Desktop.Wp7b - L1-WP7B Headless Contract Tests

  Covers:
    1. Win64 DISPLAYCONFIG ABI struct sizes and MatchWindowClass modes
    2. Injected IScreenTopologyProvider: negative origin, dock-port swap,
       identical-model tiebreaker, clone group sorting, VM/RDP fallback,
       and distinct MonitorDpiPct / FrameRootDpiPct / WindowDpiAwarenessKind
    3. CaptureWindowGeometry, CaptureScreenScope, BindWindowLease and
       fail-closed ScanOcclusionAboveTarget
    4. WindowFinder static boundary (<= 500 lines, zero Vcl/FMX/Actor/WM_GETTEXT)
  ============================================================================ }

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Types,
  System.IOUtils,
  System.RegularExpressions,
  Winapi.Windows,
  Winapi.MultiMon,
  DeepBase.Platform.Win32.WindowFinder;

type
  [TestFixture]
  TTestDesktopWp7b = class
  public
    [Test]
    procedure Test_Wp7b_DisplayConfigStructSizes_AndClassMatch;
    [Test]
    procedure Test_Wp7b_ScreenTopology_MultiMonitorNegativeCloneMixedDpiDockSwap;
    [Test]
    procedure Test_Wp7b_CaptureGeometry_BindLease_OcclusionFailClosed;
    [Test]
    procedure Test_Wp7b_Boundary_LineLimitAndZeroVclOrWmGetText;
  end;

implementation

type
  TFakeTopologyProvider = class(TInterfacedObject, IScreenTopologyProvider)
  public
    Monitors: TArray<TScreenMonitorTopology>;
    SelectedIndex: Integer;
    OverrideSelected: Boolean;
    SelectedMonitor: TScreenMonitorTopology;
    function EnumerateTopology(out AMonitors: TArray<TScreenMonitorTopology>;
      out AErr: string): Boolean;
    function FindMonitorForWindow(AFrameRootHwnd: HWND;
      out AMonitor: TScreenMonitorTopology; out AErr: string): Boolean;
  end;

  TWp7bNativeSeqTopologyProvider = class(TWin32ScreenTopologyProvider)
  public
    CallCount: Integer;
    Snapshots: TArray<TArray<TScreenMonitorTopology>>;
  protected
    function QueryRawTopology(out AMonitors: TArray<TScreenMonitorTopology>;
      out AErr: string): Boolean; override;
  end;

function TFakeTopologyProvider.EnumerateTopology(
  out AMonitors: TArray<TScreenMonitorTopology>; out AErr: string): Boolean;
begin
  AErr := '';
  AMonitors := Copy(Monitors);
  Result := Length(AMonitors) > 0;
end;

function TFakeTopologyProvider.FindMonitorForWindow(AFrameRootHwnd: HWND;
  out AMonitor: TScreenMonitorTopology; out AErr: string): Boolean;
begin
  AErr := '';
  if OverrideSelected then
  begin
    AMonitor := SelectedMonitor;
    Result := True;
  end
  else if (SelectedIndex >= 0) and (SelectedIndex <= High(Monitors)) then
  begin
    AMonitor := Monitors[SelectedIndex];
    Result := True;
  end
  else
  begin
    AMonitor := Default(TScreenMonitorTopology);
    AErr := 'MISSING_FAKE_MONITOR';
    Result := False;
  end;
end;

function TWp7bNativeSeqTopologyProvider.QueryRawTopology(
  out AMonitors: TArray<TScreenMonitorTopology>; out AErr: string): Boolean;
var
  LIdx: Integer;
begin
  AErr := '';
  Inc(CallCount);
  if Length(Snapshots) = 0 then
  begin
    AMonitors := nil;
    AErr := 'NO_SNAPSHOTS';
    Result := False;
  end
  else
  begin
    LIdx := CallCount - 1;
    if LIdx > High(Snapshots) then
      LIdx := High(Snapshots);
    AMonitors := Copy(Snapshots[LIdx]);
    Result := True;
  end;
end;

function MakeTarget(AMfg, AProd: Word; const AName, APath: string;
  AValid: Boolean): TScreenTargetDescriptor;
begin
  Result.EdidManufactureId := AMfg;
  Result.EdidProductCodeId := AProd;
  Result.FriendlyName := AName;
  Result.MonitorDevicePath := APath;
  Result.EdidValid := AValid;
  Result.QueryFailed := False;
end;

function FindRepoRootLocal: string;
var
  LDir: string;
begin
  LDir := ExtractFileDir(ParamStr(0));
  while (LDir <> '') and (not TFile.Exists(TPath.Combine(LDir, 'DeepBasePlatform.dpk'))) do
    LDir := ExtractFileDir(ExcludeTrailingPathDelimiter(LDir));
  Result := LDir;
end;

function StripPasCommentsAndStrings(const ASrc: string): string;
begin
  Result := TRegEx.Replace(ASrc, '//[^\r\n]*|\{[^}]*\}|\(\*[\s\S]*?\*\)|''(?:''''|[^''\r\n])*''', ' ');
end;

procedure TTestDesktopWp7b.Test_Wp7b_DisplayConfigStructSizes_AndClassMatch;
begin
  Assert.AreEqual(Integer(72), Integer(SizeOf(TDisplayConfigPathInfo)));
  Assert.AreEqual(Integer(64), Integer(SizeOf(TDisplayConfigModeInfo)));
  Assert.AreEqual(Integer(84), Integer(SizeOf(TDisplayConfigSourceDeviceName)));
  Assert.AreEqual(Integer(420), Integer(SizeOf(TDisplayConfigTargetDeviceName)));

  Assert.IsTrue(MatchWindowClass('Qt672QWindowIcon', 'Qt672QWindowIcon', wcmmExact));
  Assert.IsFalse(MatchWindowClass('Qt672QWindowIcon2', 'Qt672QWindowIcon', wcmmExact));
  Assert.IsTrue(MatchWindowClass('Chrome_WidgetWin_1', 'chrome_widget', wcmmPrefix));
  Assert.IsFalse(MatchWindowClass('MozillaWindowClass', 'Chrome_', wcmmPrefix));
  Assert.IsTrue(MatchWindowClass('Qt672QWindowIcon', 'Qt*Window?', wcmmWildcard) = False);
  Assert.IsTrue(MatchWindowClass('Qt672QWindowIcon', 'Qt???QWindow*', wcmmWildcard));
  Assert.IsTrue(MatchWindowClass('Anything', '', wcmmExact));
end;

procedure TTestDesktopWp7b.Test_Wp7b_ScreenTopology_MultiMonitorNegativeCloneMixedDpiDockSwap;
var
  LPrimary, LSecondary, LDockSwapped, LDupA, LDupB, LClone1, LClone2, LRdp: TScreenMonitorTopology;
  LAll: TArray<TScreenMonitorTopology>;
  LInfo1, LInfo2, LInfoA, LInfoB, LInfoC1, LInfoC2, LInfoRdp: TScreenScopeInfo;
  LFake: TFakeTopologyProvider;
  LErr: string;
begin
  LPrimary := Default(TScreenMonitorTopology);
  LPrimary.MonitorHandle := 101;
  LPrimary.MonitorDeviceName := '\\.\DISPLAY1';
  LPrimary.BoundsPx := Rect(0, 0, 2560, 1440);
  LPrimary.WorkAreaPx := Rect(0, 0, 2560, 1400);
  LPrimary.MonitorDpiPct := 150;
  LPrimary.Targets := [MakeTarget($10AC, $A123, 'DELL U2723QE', '\\?\DISPLAY#DEL#port1', True)];

  LSecondary := Default(TScreenMonitorTopology);
  LSecondary.MonitorHandle := 102;
  LSecondary.MonitorDeviceName := '\\.\DISPLAY2';
  LSecondary.BoundsPx := Rect(-1920, 0, 0, 1080);
  LSecondary.WorkAreaPx := Rect(-1920, 0, 0, 1040);
  LSecondary.MonitorDpiPct := 100;
  LSecondary.Targets := [MakeTarget($1E6D, $5B11, 'LG 24', '\\?\DISPLAY#GSM#port2', True)];

  LAll := [LPrimary, LSecondary];
  LInfo1 := BuildScreenScopeKey(LPrimary, 125, wdakSystemAware, LAll);
  Assert.IsFalse(LInfo1.IsFallbackDeviceId);
  Assert.IsFalse(LInfo1.IsCloneGroup);
  Assert.AreEqual(150, LInfo1.MonitorDpiPct);
  Assert.AreEqual(125, LInfo1.FrameRootDpiPct);
  Assert.AreEqual(Ord(wdakSystemAware), Ord(LInfo1.WindowDpiAwarenessKind));
  Assert.IsFalse(LInfo1.ScreenScopeKey.Contains('port1'), 'unique EDID key must stay dock-port invariant');

  // Dock-port swap keeps identical ScreenScopeKey
  LDockSwapped := LPrimary;
  LDockSwapped.Targets := [MakeTarget($10AC, $A123, 'DELL U2723QE', '\\?\DISPLAY#DEL#port9', True)];
  LInfo2 := BuildScreenScopeKey(LDockSwapped, 150, wdakPerMonitorAware, [LDockSwapped, LSecondary]);
  Assert.AreEqual(LInfo1.ScreenScopeKey, LInfo2.ScreenScopeKey);

  // Two identical-model EDID monitors disambiguate via MonitorDevicePath
  LDupA := LPrimary;
  LDupB := LPrimary;
  LDupB.MonitorHandle := 103;
  LDupB.MonitorDeviceName := '\\.\DISPLAY3';
  LDupB.Targets := [MakeTarget($10AC, $A123, 'DELL U2723QE', '\\?\DISPLAY#DEL#port2', True)];
  LInfoA := BuildScreenScopeKey(LDupA, 150, wdakPerMonitorAware, [LDupA, LDupB]);
  LInfoB := BuildScreenScopeKey(LDupB, 150, wdakPerMonitorAware, [LDupA, LDupB]);
  Assert.AreNotEqual(LInfoA.ScreenScopeKey, LInfoB.ScreenScopeKey);

  // Clone/mirror group produces order-independent CLONE: key
  LClone1 := LPrimary;
  LClone1.Targets := [
    MakeTarget($1E6D, $5B11, 'LG 24', '\\?\DISPLAY#GSM#p2', True),
    MakeTarget($10AC, $A123, 'DELL U2723QE', '\\?\DISPLAY#DEL#p1', True)];
  LClone2 := LPrimary;
  LClone2.Targets := [
    MakeTarget($10AC, $A123, 'DELL U2723QE', '\\?\DISPLAY#DEL#p1', True),
    MakeTarget($1E6D, $5B11, 'LG 24', '\\?\DISPLAY#GSM#p2', True)];
  LInfoC1 := BuildScreenScopeKey(LClone1, 150, wdakPerMonitorAware, [LClone1]);
  LInfoC2 := BuildScreenScopeKey(LClone2, 150, wdakPerMonitorAware, [LClone2]);
  Assert.IsTrue(LInfoC1.IsCloneGroup);
  Assert.IsTrue(LInfoC1.ScreenScopeKey.StartsWith('CLONE:'));
  Assert.AreEqual(LInfoC1.ScreenScopeKey, LInfoC2.ScreenScopeKey);

  // R9-04: Mixed [valid, invalid] and all-invalid [invalid, invalid] clone groups stay distinct from single screens
  var LInvB := MakeTarget(0, 0, 'GhostB', '\\?\DISPLAY#Default_Monitor#2', False);
  var LInvB2 := MakeTarget(0, 0, 'GhostC', '\\?\DISPLAY#Default_Monitor#3', False);
  var LMix1 := LPrimary; LMix1.Targets := [LPrimary.Targets[0], LInvB];
  var LMix2 := LPrimary; LMix2.Targets := [LInvB, LPrimary.Targets[0]];
  var LInfoMix1 := BuildScreenScopeKey(LMix1, 150, wdakPerMonitorAware, [LMix1]);
  var LInfoMix2 := BuildScreenScopeKey(LMix2, 150, wdakPerMonitorAware, [LMix2]);
  Assert.IsTrue(LInfoMix1.IsCloneGroup); Assert.IsTrue(LInfoMix1.IsFallbackDeviceId);
  Assert.IsTrue(LInfoMix1.ScreenScopeKey.StartsWith('CLONE:'));
  Assert.AreEqual(LInfoMix1.ScreenScopeKey, LInfoMix2.ScreenScopeKey);
  Assert.AreNotEqual(LInfo1.ScreenScopeKey, LInfoMix1.ScreenScopeKey);

  // VM/RDP fallback without EDID
  LRdp := Default(TScreenMonitorTopology);
  LRdp.MonitorHandle := 201;
  LRdp.MonitorDeviceName := '\\.\DISPLAY65';
  LRdp.BoundsPx := Rect(0, 0, 1280, 720);
  LRdp.MonitorDpiPct := 100;
  LRdp.Targets := [MakeTarget(0, 0, '', '\\?\DISPLAY#Default_Monitor#1', False)];
  LInfoRdp := BuildScreenScopeKey(LRdp, 100, wdakPerMonitorAware, [LRdp]);
  Assert.IsTrue(LInfoRdp.IsFallbackDeviceId);
  Assert.IsTrue(LInfoRdp.ScreenScopeKey.StartsWith('DEV:'));
  var LInvClone1 := LRdp; LInvClone1.Targets := [LInvB, LInvB2];
  var LInvClone2 := LRdp; LInvClone2.Targets := [LInvB2, LInvB];
  var LInfoInvC1 := BuildScreenScopeKey(LInvClone1, 100, wdakPerMonitorAware, [LInvClone1]);
  var LInfoInvC2 := BuildScreenScopeKey(LInvClone2, 100, wdakPerMonitorAware, [LInvClone2]);
  Assert.IsTrue(LInfoInvC1.IsCloneGroup); Assert.IsTrue(LInfoInvC1.IsFallbackDeviceId);
  Assert.IsTrue(LInfoInvC1.ScreenScopeKey.StartsWith('CLONE:'));
  Assert.AreEqual(LInfoInvC1.ScreenScopeKey, LInfoInvC2.ScreenScopeKey);
  Assert.AreNotEqual(LInfoRdp.ScreenScopeKey, LInfoInvC1.ScreenScopeKey);

  // CaptureScreenScope delegates to injected IScreenTopologyProvider (negative-origin monitor)
  LFake := TFakeTopologyProvider.Create;
  LFake.Monitors := [LPrimary, LSecondary];
  LFake.SelectedIndex := 1;
  Assert.IsTrue(CaptureScreenScope(GetDesktopWindow, LInfo2, LErr, LFake), LErr);
  Assert.AreEqual(Integer(-1920), Integer(LInfo2.MonitorBoundsPx.Left));
  Assert.AreEqual(100, LInfo2.MonitorDpiPct);

  // R10-03: ApplyDisplayConfigPaths keeps failed target query as distinct CLONE target and fails closed on source query error
  var LPaths: TArray<TDisplayConfigPathInfo>;
  SetLength(LPaths, 2); LPaths[0] := Default(TDisplayConfigPathInfo); LPaths[1] := Default(TDisplayConfigPathInfo);
  LPaths[0].SourceInfo.Id := 1; LPaths[0].TargetInfo.Id := 10;
  LPaths[1].SourceInfo.Id := 2; LPaths[1].TargetInfo.Id := 20; LPaths[1].TargetInfo.AdapterId.LowPart := 7;
  var LMons := [LPrimary]; LMons[0].Targets := nil;
  Assert.IsTrue(ApplyDisplayConfigPaths(LMons, LPaths,
    function(APacket: Pointer): LONG
    var LHdr: ^TDisplayConfigDeviceInfoHeader; LSrc: ^TDisplayConfigSourceDeviceName; LTgt: ^TDisplayConfigTargetDeviceName;
    begin
      LHdr := APacket;
      if LHdr^.InfoType = DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME then
      begin
        LSrc := APacket; StrPCopy(LSrc^.ViewGdiDeviceName, '\\.\DISPLAY1'); Result := ERROR_SUCCESS;
      end else begin
        LTgt := APacket;
        if LHdr^.Id = 20 then Result := 31 // ERROR_GEN_FAILURE
        else begin
          LTgt^.Flags := DISPLAYCONFIG_TARGET_EDID_IDS_VALID;
          LTgt^.EdidManufactureId := $10AC; LTgt^.EdidProductCodeId := $A123;
          StrPCopy(LTgt^.MonitorFriendlyDeviceName, 'DELL U2723QE'); StrPCopy(LTgt^.MonitorDevicePath, '\\?\DISPLAY#DEL#p1');
          Result := ERROR_SUCCESS;
        end;
      end;
    end, LErr), LErr);
  Assert.AreEqual(Integer(2), Integer(Length(LMons[0].Targets)));
  var LInfoPart := BuildScreenScopeKey(LMons[0], 150, wdakPerMonitorAware, LMons);
  Assert.IsTrue(LInfoPart.IsCloneGroup); Assert.IsTrue(LInfoPart.IsFallbackDeviceId);
  Assert.IsTrue(LInfoPart.ScreenScopeKey.StartsWith('CLONE:'));
  Assert.AreNotEqual(LInfo1.ScreenScopeKey, LInfoPart.ScreenScopeKey);
  LMons := [LPrimary]; LMons[0].Targets := nil;
  Assert.IsFalse(ApplyDisplayConfigPaths(LMons, LPaths,
    function(APacket: Pointer): LONG
    var LHdr: ^TDisplayConfigDeviceInfoHeader; LSrc: ^TDisplayConfigSourceDeviceName;
    begin
      LHdr := APacket;
      if LHdr^.InfoType = DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME then
      begin
        if LHdr^.Id = 2 then Result := 31
        else begin LSrc := APacket; StrPCopy(LSrc^.ViewGdiDeviceName, '\\.\DISPLAY1'); Result := ERROR_SUCCESS; end;
      end else Result := ERROR_SUCCESS;
    end, LErr));
  Assert.AreEqual('DISPLAYCONFIG_SOURCE_QUERY_FAILED:31', LErr);
  Assert.AreEqual(Integer(0), Integer(Length(LMons[0].Targets)));

  // R11-01: Single failed target query uses QFAIL token (never DEV:) and CaptureScreenScope fails closed;
  // unmatched (0) or duplicate (2) source monitor attachments fail closed with exact match count.
  var LSinglePath: TArray<TDisplayConfigPathInfo>;
  SetLength(LSinglePath, 1); LSinglePath[0] := Default(TDisplayConfigPathInfo);
  LSinglePath[0].SourceInfo.Id := 1; LSinglePath[0].TargetInfo.Id := 99; LSinglePath[0].TargetInfo.AdapterId.LowPart := 5;
  LMons := [LPrimary]; LMons[0].Targets := nil;
  Assert.IsTrue(ApplyDisplayConfigPaths(LMons, LSinglePath,
    function(APacket: Pointer): LONG
    var LHdr: ^TDisplayConfigDeviceInfoHeader; LSrc: ^TDisplayConfigSourceDeviceName;
    begin
      LHdr := APacket;
      if LHdr^.InfoType = DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME then
      begin
        LSrc := APacket; StrPCopy(LSrc^.ViewGdiDeviceName, '\\.\DISPLAY1'); Result := ERROR_SUCCESS;
      end else Result := 31;
    end, LErr), LErr);
  Assert.AreEqual(Integer(1), Integer(Length(LMons[0].Targets)));
  Assert.IsTrue(LMons[0].Targets[0].QueryFailed);
  var LInfoQFail := BuildScreenScopeKey(LMons[0], 150, wdakPerMonitorAware, LMons);
  Assert.IsFalse(LInfoQFail.IsCloneGroup); Assert.IsTrue(LInfoQFail.IsFallbackDeviceId);
  Assert.IsTrue(LInfoQFail.ScreenScopeKey.StartsWith('QFAIL:'));
  Assert.AreNotEqual('DEV:\\.\DISPLAY1:2560x1440', LInfoQFail.ScreenScopeKey);
  Assert.AreNotEqual(LInfo1.ScreenScopeKey, LInfoQFail.ScreenScopeKey);
  var LFailProvObj := TFakeTopologyProvider.Create;
  var LFailProv: IScreenTopologyProvider := LFailProvObj;
  LFailProvObj.Monitors := LMons; LFailProvObj.SelectedIndex := 0;
  var LFailScope: TScreenScopeInfo;
  Assert.IsFalse(CaptureScreenScope(GetDesktopWindow, LFailScope, LErr, LFailProv));
  Assert.AreEqual('SCREEN_TARGET_QUERY_FAILED', LErr);
  LFailProvObj.Monitors := [LPrimary, LMons[0]]; LFailProvObj.SelectedIndex := 0;
  Assert.IsFalse(CaptureScreenScope(GetDesktopWindow, LFailScope, LErr, LFailProv));
  Assert.AreEqual('SCREEN_TARGET_QUERY_FAILED', LErr);

  LMons := [LPrimary]; LMons[0].Targets := nil;
  Assert.IsFalse(ApplyDisplayConfigPaths(LMons, LSinglePath,
    function(APacket: Pointer): LONG
    var LHdr: ^TDisplayConfigDeviceInfoHeader; LSrc: ^TDisplayConfigSourceDeviceName;
    begin
      LHdr := APacket;
      if LHdr^.InfoType = DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME then
      begin
        LSrc := APacket; StrPCopy(LSrc^.ViewGdiDeviceName, '\\.\DISPLAY99');
      end;
      Result := ERROR_SUCCESS;
    end, LErr));
  Assert.AreEqual('DISPLAYCONFIG_SOURCE_MATCH_COUNT:0', LErr);

  var LPrimaryDup := LPrimary; LPrimaryDup.Targets := nil;
  LMons := [LPrimary, LPrimaryDup]; LMons[0].Targets := nil;
  Assert.IsFalse(ApplyDisplayConfigPaths(LMons, LSinglePath,
    function(APacket: Pointer): LONG
    var LHdr: ^TDisplayConfigDeviceInfoHeader; LSrc: ^TDisplayConfigSourceDeviceName;
    begin
      LHdr := APacket;
      if LHdr^.InfoType = DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME then
      begin
        LSrc := APacket; StrPCopy(LSrc^.ViewGdiDeviceName, '\\.\DISPLAY1');
      end;
      Result := ERROR_SUCCESS;
    end, LErr));
  Assert.AreEqual('DISPLAYCONFIG_SOURCE_MATCH_COUNT:2', LErr);
  Assert.AreEqual(Integer(0), Integer(Length(LMons[0].Targets)));
  Assert.AreEqual(Integer(0), Integer(Length(LMons[1].Targets)));

  // R12-01: Native EnumerateTopology/FindMonitorForWindow rejects sibling QueryFailed across consecutive snapshots;
  // injected provider snapshot drift between EnumerateTopology and FindMonitorForWindow fails closed.
  var LDeskMon := LPrimary;
  LDeskMon.MonitorHandle := MonitorFromWindow(GetDesktopWindow, MONITOR_DEFAULTTONULL);
  Assert.IsTrue(LDeskMon.MonitorHandle <> 0);
  var LSibClean := LSecondary;
  var LSibFail := LSecondary;
  LSibFail.Targets := [MakeTarget(0, 0, 'TARGET_QUERY_FAILED', 'ERR:5:99:31', False)];
  LSibFail.Targets[0].QueryFailed := True;
  var LSeqObj := TWp7bNativeSeqTopologyProvider.Create;
  var LSeqProv: IScreenTopologyProvider := LSeqObj;
  LSeqObj.Snapshots := [[LDeskMon, LSibClean], [LDeskMon, LSibFail]];
  var LSeqAll: TArray<TScreenMonitorTopology>;
  var LFoundMon: TScreenMonitorTopology;
  LSeqObj.CallCount := 0;
  Assert.IsTrue(LSeqProv.EnumerateTopology(LSeqAll, LErr), LErr);
  Assert.IsFalse(LSeqProv.FindMonitorForWindow(GetDesktopWindow, LFoundMon, LErr));
  Assert.AreEqual('SCREEN_TARGET_QUERY_FAILED', LErr);
  LSeqObj.CallCount := 0;
  Assert.IsFalse(CaptureScreenScope(GetDesktopWindow, LFailScope, LErr, LSeqProv));
  Assert.AreEqual('SCREEN_TARGET_QUERY_FAILED', LErr);

  var LDriftMon := LPrimary;
  LDriftMon.BoundsPx := Rect(0, 0, 1920, 1080);
  LFailProvObj.Monitors := [LPrimary];
  LFailProvObj.SelectedIndex := 0;
  LFailProvObj.OverrideSelected := True;
  LFailProvObj.SelectedMonitor := LDriftMon;
  Assert.IsFalse(CaptureScreenScope(GetDesktopWindow, LFailScope, LErr, LFailProv));
  Assert.AreEqual('TOPOLOGY_SNAPSHOT_MISMATCH', LErr);
  LFailProvObj.OverrideSelected := False;

  // R12-02: Failed multi-path ApplyDisplayConfigPaths leaves caller AMonitors completely unmutated.
  var LPreTarget := MakeTarget($1111, $2222, 'PRE_SEEDED', '\\?\DISPLAY#PRE#0', True);
  LMons := [LPrimary];
  LMons[0].Targets := [LPreTarget];
  Assert.IsFalse(ApplyDisplayConfigPaths(LMons, LPaths,
    function(APacket: Pointer): LONG
    var LHdr: ^TDisplayConfigDeviceInfoHeader; LSrc: ^TDisplayConfigSourceDeviceName;
    begin
      LHdr := APacket;
      if LHdr^.InfoType = DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME then
      begin
        LSrc := APacket;
        if LHdr^.Id = 1 then StrPCopy(LSrc^.ViewGdiDeviceName, '\\.\DISPLAY1')
        else StrPCopy(LSrc^.ViewGdiDeviceName, '\\.\DISPLAY99');
      end;
      Result := ERROR_SUCCESS;
    end, LErr));
  Assert.AreEqual('DISPLAYCONFIG_SOURCE_MATCH_COUNT:0', LErr);
  Assert.AreEqual(Integer(1), Integer(Length(LMons[0].Targets)));
  Assert.AreEqual('PRE_SEEDED', LMons[0].Targets[0].FriendlyName);

  var LSecDup := LSecondary; LSecDup.Targets := nil;
  LMons := [LPrimary, LSecondary, LSecDup];
  LMons[0].Targets := [LPreTarget];
  LMons[1].Targets := nil;
  Assert.IsFalse(ApplyDisplayConfigPaths(LMons, LPaths,
    function(APacket: Pointer): LONG
    var LHdr: ^TDisplayConfigDeviceInfoHeader; LSrc: ^TDisplayConfigSourceDeviceName;
    begin
      LHdr := APacket;
      if LHdr^.InfoType = DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME then
      begin
        LSrc := APacket;
        if LHdr^.Id = 1 then StrPCopy(LSrc^.ViewGdiDeviceName, '\\.\DISPLAY1')
        else StrPCopy(LSrc^.ViewGdiDeviceName, '\\.\DISPLAY2');
      end;
      Result := ERROR_SUCCESS;
    end, LErr));
  Assert.AreEqual('DISPLAYCONFIG_SOURCE_MATCH_COUNT:2', LErr);
  Assert.AreEqual(Integer(1), Integer(Length(LMons[0].Targets)));
  Assert.AreEqual('PRE_SEEDED', LMons[0].Targets[0].FriendlyName);
  Assert.AreEqual(Integer(0), Integer(Length(LMons[1].Targets)));
  Assert.AreEqual(Integer(0), Integer(Length(LMons[2].Targets)));
end;

procedure TTestDesktopWp7b.Test_Wp7b_CaptureGeometry_BindLease_OcclusionFailClosed;
var
  LOuter, LClient, LFrame: TRect;
  LErr: string;
  LPrevCtx, LAfterCtx: DPI_AWARENESS_CONTEXT;
  LScope: TScreenScopeInfo;
  LId: TWindowTripleIdentity;
  LLease: IBoundWindowLease;
  LSpec: TWindowSearchSpec;
  LCands: TArray<TWindowTripleIdentity>;
  LOcc: TWindowOcclusionScanResult;
begin
  Assert.IsFalse(CaptureWindowGeometry(0, 0, LOuter, LClient, LFrame, LErr));
  LPrevCtx := GetThreadDpiAwarenessContext;
  Assert.IsTrue(CaptureWindowGeometry(GetDesktopWindow, GetDesktopWindow, LOuter, LClient, LFrame, LErr), LErr);
  LAfterCtx := GetThreadDpiAwarenessContext;
  Assert.AreEqual(NativeUInt(LPrevCtx), NativeUInt(LAfterCtx), 'thread DPI context must be restored');
  Assert.IsTrue(LClient.Width > 0);
  Assert.IsTrue(LClient.Height > 0);

  Assert.IsTrue(CaptureScreenScope(GetDesktopWindow, LScope, LErr), LErr);
  Assert.IsTrue(LScope.ScreenScopeKey <> '');
  Assert.IsTrue(LScope.MonitorDpiPct > 0);

  LId := Default(TWindowTripleIdentity);
  LId.IsUwpSuspended := True;
  Assert.AreEqual(wbvUwpSuspended, BindWindowLease(LId, LLease, LErr));
  LId.IsUwpSuspended := False;
  Assert.AreEqual(wbvInvalidWindow, BindWindowLease(LId, LLease, LErr));

  LSpec := Default(TWindowSearchSpec);
  LSpec.WindowClass := '__NoSuchWp7bWindowClass_XYZ__';
  Assert.AreEqual(wbvNotFound, FindWindowCandidates(LSpec, LCands));
  Assert.AreEqual(Integer(0), Integer(Length(LCands)));

  Assert.IsFalse(ScanOcclusionAboveTarget(0, nil, LOcc));
  Assert.IsTrue(LOcc.Outcome in [osoTargetNotSeen, osoEnumError]);
end;

procedure TTestDesktopWp7b.Test_Wp7b_Boundary_LineLimitAndZeroVclOrWmGetText;
const
  CForbidden: array[0..3] of string = (
    '\bVcl\.',
    '\bFMX\.',
    '\bDeepBase\.Desktop\.Actor\.',
    '\bWM_GETTEXT\b'
  );
var
  LPath, LRaw, LCode, LPat: string;
  LLines: TArray<string>;
begin
  LPath := TPath.Combine(FindRepoRootLocal, 'Features\DeepBase.Platform.Win32.WindowFinder.pas');
  Assert.IsTrue(TFile.Exists(LPath), 'WindowFinder.pas must exist');
  LLines := TFile.ReadAllLines(LPath, TEncoding.UTF8);
  Assert.IsTrue(Length(LLines) <= 500, Format('WindowFinder.pas line count %d > 500', [Length(LLines)]));
  LRaw := TFile.ReadAllText(LPath, TEncoding.UTF8);
  LCode := StripPasCommentsAndStrings(LRaw);
  for LPat in CForbidden do
    Assert.IsFalse(TRegEx.IsMatch(LCode, LPat, [roIgnoreCase]),
      'WindowFinder boundary violation: ' + LPat);
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDesktopWp7b);

end.
