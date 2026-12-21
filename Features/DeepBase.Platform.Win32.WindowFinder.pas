unit DeepBase.Platform.Win32.WindowFinder;

{ ============================================================================
  DeepBase.Platform.Win32.WindowFinder - 纯 Win32 双模找窗、防复用绑定与屏指纹
  约束：<= 500 行；零 Vcl/FMX/Actor 依赖；严禁 WM_GETTEXT；全几何采集走 PMv2。
  ============================================================================ }

interface

uses
  System.SysUtils, System.Classes, System.Types, System.StrUtils, System.SyncObjs,
  System.Generics.Collections, System.Generics.Defaults,
  Winapi.Windows, Winapi.MultiMon, Winapi.DwmApi, Winapi.ShellScaling;

const
  QDC_ONLY_ACTIVE_PATHS = 2;
  DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME = 1;
  DISPLAYCONFIG_DEVICE_INFO_GET_TARGET_NAME = 2;
  DISPLAYCONFIG_TARGET_EDID_IDS_VALID = $4;
  PROCESS_QUERY_LIMITED_INFORMATION_WF = $1000;

type
  TWindowClassMatchMode = (wcmmExact, wcmmPrefix, wcmmWildcard);
  TWindowBindVerdict = (wbvOk, wbvNotFound, wbvAmbiguousMultiMatch, wbvUwpSuspended,
    wbvProtectedOrAccessDenied, wbvNeedsRebind, wbvInvalidWindow, wbvDpiContextFailed);
  TOcclusionScanOutcome = (osoClearAboveTarget, osoOccluded, osoTargetNotSeen, osoEnumError);
  TWindowDpiAwarenessKind = (wdakUnknown, wdakUnaware, wdakSystemAware, wdakPerMonitorAware);
  TWindowCloakQueryStatus = (wcqNotCloaked, wcqCloaked, wcqQueryFailed);
  TWindowCloakProbeFunc = reference to function(AWnd: HWND): TWindowCloakQueryStatus;
  TWindowFrameProbeFunc = reference to function(AWnd: HWND; out ARect: TRect): Boolean;
  TDisplayConfigDeviceInfoFunc = reference to function(ARequestPacket: Pointer): LONG;

  TDisplayConfigRational = record Numerator, Denominator: UINT; end;
  TDisplayConfigPathSourceInfo = record AdapterId: TLuid; Id, ModeInfoIdx, StatusFlags: UINT; end;
  TDisplayConfigPathTargetInfo = record AdapterId: TLuid; Id, ModeInfoIdx, OutputTechnology, Rotation, Scaling: UINT; RefreshRate: TDisplayConfigRational; ScanLineOrdering: UINT; TargetAvailable: BOOL; StatusFlags: UINT; end;
  TDisplayConfigPathInfo = record SourceInfo: TDisplayConfigPathSourceInfo; TargetInfo: TDisplayConfigPathTargetInfo; Flags: UINT; end;
  TDisplayConfigModeInfo = record InfoType, Id: UINT; AdapterId: TLuid; Payload: array[0..47] of Byte; end;
  TDisplayConfigDeviceInfoHeader = record InfoType, Size: UINT; AdapterId: TLuid; Id: UINT; end;
  TDisplayConfigSourceDeviceName = record Header: TDisplayConfigDeviceInfoHeader; ViewGdiDeviceName: array[0..31] of WideChar; end;
  TDisplayConfigTargetDeviceName = record Header: TDisplayConfigDeviceInfoHeader; Flags, OutputTechnology: UINT; EdidManufactureId, EdidProductCodeId: WORD; ConnectorInstance: UINT; MonitorFriendlyDeviceName: array[0..63] of WideChar; MonitorDevicePath: array[0..127] of WideChar; end;

  TWindowRoleIdentity = record Hwnd: HWND; Pid, Tid: Cardinal; RealClass: string; end;
  TWindowTripleIdentity = record FrameRoot, Geometry, Content: TWindowRoleIdentity; FrameRootOwnerHwnd: HWND; HasOwnerSnapshot: Boolean; ProcessExeName, Title: string; IsUwpSuspended: Boolean; end;
  TWindowSearchSpec = record ProcessExeName, WindowClass, TitleContains: string; ClassMatchMode: TWindowClassMatchMode; ExcludePid: Cardinal; end;
  TScreenTargetDescriptor = record EdidManufactureId, EdidProductCodeId: Word; FriendlyName, MonitorDevicePath: string; EdidValid, QueryFailed: Boolean; end;
  TScreenMonitorTopology = record MonitorHandle: HMONITOR; MonitorDeviceName: string; BoundsPx, WorkAreaPx: TRect; MonitorDpiPct: Integer; Targets: TArray<TScreenTargetDescriptor>; end;
  TScreenScopeInfo = record ScreenScopeKey, MonitorDeviceName: string; MonitorBoundsPx, WorkAreaPx: TRect; MonitorDpiPct, FrameRootDpiPct: Integer; WindowDpiAwarenessKind: TWindowDpiAwarenessKind; IsFallbackDeviceId, IsCloneGroup: Boolean; end;
  TWindowOcclusionCandidate = record WindowHandle: HWND; WindowRect: TRect; IsLayered, IsTransparent, IsCloaked: Boolean; end;
  TWindowOcclusionScanResult = record Outcome: TOcclusionScanOutcome; WindowsAbove: TArray<TWindowOcclusionCandidate>; end;

  IScreenTopologyProvider = interface ['{6E4B9D12-8A3F-4C21-B5E7-2D90A1F4C301}']
    function EnumerateTopology(out AMonitors: TArray<TScreenMonitorTopology>; out AErr: string): Boolean;
    function FindMonitorForWindow(AFrameRootHwnd: HWND; out AMonitor: TScreenMonitorTopology; out AErr: string): Boolean;
  end;
  IBoundWindowLease = interface ['{6E4B9D12-8A3F-4C21-B5E7-2D90A1F4C302}']
    function GetIdentity: TWindowTripleIdentity; function GetBindingInstanceGuid: string;
    function GetProcessLocalEpoch: Int64; function GetProcessHandle: THandle;
    function Verify(out AVerdict: TWindowBindVerdict; out AErr: string): Boolean;
  end;
  TWin32ScreenTopologyProvider = class(TInterfacedObject, IScreenTopologyProvider)
  protected
    function QueryRawTopology(out AMonitors: TArray<TScreenMonitorTopology>; out AErr: string): Boolean; virtual;
  public
    function EnumerateTopology(out AMonitors: TArray<TScreenMonitorTopology>; out AErr: string): Boolean;
    function FindMonitorForWindow(AFrameRootHwnd: HWND; out AMonitor: TScreenMonitorTopology; out AErr: string): Boolean;
  end;
function CaptureWindowGeometry(AGeometryHwnd, AFrameRootHwnd: HWND; out AOuter, AClient, AVisibleFrame: TRect; out AErr: string): Boolean;
function ApplyDisplayConfigPaths(var AMonitors: TArray<TScreenMonitorTopology>; const APaths: TArray<TDisplayConfigPathInfo>; const AGetDeviceInfo: TDisplayConfigDeviceInfoFunc; out AErr: string): Boolean;
function BuildScreenScopeKey(const AMonitor: TScreenMonitorTopology; AFrameRootDpiPct: Integer; AAwareness: TWindowDpiAwarenessKind; const AAllMonitors: TArray<TScreenMonitorTopology>): TScreenScopeInfo;
function CaptureScreenScope(AFrameRootHwnd: HWND; out AInfo: TScreenScopeInfo; out AErr: string; const AProvider: IScreenTopologyProvider = nil): Boolean;
function MatchWindowClass(const AActualClass, APattern: string; AMode: TWindowClassMatchMode): Boolean;
function FindWindowCandidates(const ASpec: TWindowSearchSpec; out ACandidates: TArray<TWindowTripleIdentity>): TWindowBindVerdict;
function ResolveWindowAtPoint(const AScreenPtPx: TPoint; AIncludeSubControlGeometry: Boolean; AExcludePid: Cardinal; out AIdentity: TWindowTripleIdentity; out AVerdict: TWindowBindVerdict): Boolean;
function BindWindowLease(const AIdentity: TWindowTripleIdentity; out ALease: IBoundWindowLease; out AErr: string): TWindowBindVerdict;
function QueryWindowCloakStatus(AWnd: HWND): TWindowCloakQueryStatus;
procedure SetWindowCloakProbeForTest(const AProbe: TWindowCloakProbeFunc);
procedure SetWindowFrameProbeForTest(const AProbe: TWindowFrameProbeFunc);
function ScanOcclusionAboveTarget(AFrameRootHwnd: HWND; const ALease: IBoundWindowLease; out AResult: TWindowOcclusionScanResult): Boolean;

implementation

function QueryFullProcessImageNameW(hProcess: THandle; dwFlags: DWORD; lpExeName: PWideChar; var lpdwSize: DWORD): BOOL; stdcall; external kernel32 name 'QueryFullProcessImageNameW';
function GetDisplayConfigBufferSizes(Flags: UINT; var NumPathArrayElements, NumModeInfoArrayElements: UINT): LONG; stdcall; external user32 name 'GetDisplayConfigBufferSizes';
function QueryDisplayConfig(Flags: UINT; var NumPathArrayElements: UINT; PathArray: Pointer; var NumModeInfoArrayElements: UINT; ModeInfoArray: Pointer; CurrentTopologyId: Pointer): LONG; stdcall; external user32 name 'QueryDisplayConfig';
function DisplayConfigGetDeviceInfo(RequestPacket: Pointer): LONG; stdcall; external user32 name 'DisplayConfigGetDeviceInfo';

var GProcessEpoch: Int64 = 0; GCloakProbe: TWindowCloakProbeFunc = nil; GFrameProbe: TWindowFrameProbeFunc = nil;

function ReadRealClass(AWnd: HWND): string;
var LBuf: array[0..255] of WideChar; LLen: UINT;
begin
  Result := ''; if AWnd = 0 then Exit; LBuf[0] := #0;
  LLen := RealGetWindowClassW(AWnd, @LBuf[0], Length(LBuf));
  if LLen > 0 then SetString(Result, PWideChar(@LBuf[0]), LLen);
end;
function ReadRole(AWnd: HWND): TWindowRoleIdentity;
begin
  Result := Default(TWindowRoleIdentity); Result.Hwnd := AWnd; if AWnd = 0 then Exit;
  Result.Tid := GetWindowThreadProcessId(AWnd, @Result.Pid); Result.RealClass := ReadRealClass(AWnd);
end;
function ReadProcessExe(APid: Cardinal): string;
var LProc: THandle; LBuf: array[0..511] of WideChar; LNeed: DWORD;
begin
  Result := ''; if APid = 0 then Exit;
  LProc := OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION_WF, False, APid); if LProc = 0 then Exit;
  try
    LNeed := Length(LBuf); if QueryFullProcessImageNameW(LProc, 0, @LBuf[0], LNeed) then Result := ExtractFileName(string(PWideChar(@LBuf[0])));
  finally CloseHandle(LProc); end;
end;
function ReadWindowTitle(AWnd: HWND): string;
var LBuf: array[0..511] of WideChar; LLen: Integer;
begin
  LBuf[0] := #0; LLen := GetWindowTextW(AWnd, @LBuf[0], Length(LBuf)); // 严禁跨进程发送 WM_GETTEXT（防挂起窗死锁）。
  if LLen > 0 then SetString(Result, PWideChar(@LBuf[0]), LLen) else Result := '';
end;
procedure SetWindowCloakProbeForTest(const AProbe: TWindowCloakProbeFunc); begin GCloakProbe := AProbe; end;
procedure SetWindowFrameProbeForTest(const AProbe: TWindowFrameProbeFunc); begin GFrameProbe := AProbe; end;
function QueryWindowCloakStatus(AWnd: HWND): TWindowCloakQueryStatus;
var LCloak: DWORD;
begin
  if Assigned(GCloakProbe) then Exit(GCloakProbe(AWnd));
  LCloak := 0;
  if DwmGetWindowAttribute(AWnd, DWMWA_CLOAKED, @LCloak, SizeOf(LCloak)) <> S_OK then Result := wcqQueryFailed
  else if LCloak <> 0 then Result := wcqCloaked else Result := wcqNotCloaked;
end;
function IsWindowCloaked(AWnd: HWND): Boolean; begin Result := QueryWindowCloakStatus(AWnd) <> wcqNotCloaked; end;
function ReadVisibleFrame(AFrameRootHwnd: HWND; out ARect: TRect): Boolean;
begin
  if Assigned(GFrameProbe) then Exit(GFrameProbe(AFrameRootHwnd, ARect));
  ARect := Default(TRect); Result := DwmGetWindowAttribute(AFrameRootHwnd, DWMWA_EXTENDED_FRAME_BOUNDS, @ARect, SizeOf(ARect)) = S_OK;
  if not Result then Result := GetWindowRect(AFrameRootHwnd, ARect);
end;
function MatchWindowClass(const AActualClass, APattern: string; AMode: TWindowClassMatchMode): Boolean;
var LA, LP: string; LI, LJ, LStar, LMatch: Integer;
begin
  if APattern = '' then Exit(True);
  LA := LowerCase(AActualClass); LP := LowerCase(APattern);
  if AMode = wcmmExact then Exit(LA = LP);
  if AMode = wcmmPrefix then Exit(LA.StartsWith(LP));
  LI := 1; LJ := 1; LStar := 0; LMatch := 0;
  while LI <= Length(LA) do
    if (LJ <= Length(LP)) and ((LP[LJ] = '?') or (LP[LJ] = LA[LI])) then begin Inc(LI); Inc(LJ); end
    else if (LJ <= Length(LP)) and (LP[LJ] = '*') then begin LStar := LJ; LMatch := LI; Inc(LJ); end
    else if LStar > 0 then begin LJ := LStar + 1; Inc(LMatch); LI := LMatch; end
    else Exit(False);
  while (LJ <= Length(LP)) and (LP[LJ] = '*') do Inc(LJ);
  Result := LJ > Length(LP);
end;
function CaptureWindowGeometry(AGeometryHwnd, AFrameRootHwnd: HWND; out AOuter, AClient, AVisibleFrame: TRect; out AErr: string): Boolean;
var LPrevCtx: DPI_AWARENESS_CONTEXT; LCli: TRect; LMap: Integer;
begin
  Result := False; AErr := ''; AOuter := Default(TRect); AClient := Default(TRect); AVisibleFrame := Default(TRect);
  LPrevCtx := SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  if NativeUInt(LPrevCtx) = 0 then begin AErr := 'PMV2_CONTEXT_UNAVAILABLE'; Exit; end;
  try
    if (not IsWindow(AGeometryHwnd)) or (not IsWindow(AFrameRootHwnd)) or ((AGeometryHwnd <> AFrameRootHwnd) and (not IsChild(AFrameRootHwnd, AGeometryHwnd))) then begin AErr := 'INVALID_WINDOW_GEOMETRY_PAIR'; Exit; end;
    if not GetWindowRect(AGeometryHwnd, AOuter) then begin AErr := 'GET_WINDOW_RECT_FAILED'; Exit; end;
    if not GetClientRect(AGeometryHwnd, LCli) then begin AErr := 'GET_CLIENT_RECT_FAILED'; Exit; end;
    SetLastError(0); LMap := MapWindowPoints(AGeometryHwnd, 0, LCli, 2);
    if (LMap = 0) and (GetLastError <> 0) then begin AErr := 'MAP_WINDOW_POINTS_FAILED'; Exit; end;
    AClient := LCli;
    if not ReadVisibleFrame(AFrameRootHwnd, AVisibleFrame) then begin AErr := 'GET_VISIBLE_FRAME_FAILED'; Exit; end;
    Result := True;
  finally SetThreadDpiAwarenessContext(LPrevCtx); end;
end;
function FormatTargetToken(const ATgt: TScreenTargetDescriptor; const AMonName: string; const ARect: TRect): string;
var LId: string;
begin
  if ATgt.QueryFailed then begin LId := Trim(ATgt.MonitorDevicePath); if LId = '' then LId := AMonName; Exit(Format('QFAIL:%s:%dx%d', [LId, ARect.Width, ARect.Height])); end;
  if ATgt.EdidValid then Exit(Format('EDID:%4.4X-%4.4X:%s:%dx%d', [ATgt.EdidManufactureId, ATgt.EdidProductCodeId, Trim(ATgt.FriendlyName), ARect.Width, ARect.Height]));
  LId := Trim(ATgt.MonitorDevicePath); if LId = '' then LId := AMonName;
  Result := Format('NOEDID:%s:%s:%dx%d', [Trim(ATgt.FriendlyName), LId, ARect.Width, ARect.Height]);
end;
function SortAndBaseKey(const ATargets: TArray<TScreenTargetDescriptor>; const AMonName: string; const ARect: TRect; out AValidCount: Integer; out ASorted: TArray<TScreenTargetDescriptor>): string;
var I: Integer; LParts: TStringList;
begin
  ASorted := Copy(ATargets);
  TArray.Sort<TScreenTargetDescriptor>(ASorted, TComparer<TScreenTargetDescriptor>.Construct(
    function(const A, B: TScreenTargetDescriptor): Integer
    begin
      Result := Ord(B.EdidValid) - Ord(A.EdidValid);
      if Result = 0 then Result := Ord(A.QueryFailed) - Ord(B.QueryFailed);
      if Result = 0 then Result := Integer(A.EdidManufactureId) - Integer(B.EdidManufactureId);
      if Result = 0 then Result := Integer(A.EdidProductCodeId) - Integer(B.EdidProductCodeId);
      if Result = 0 then Result := CompareStr(A.FriendlyName, B.FriendlyName);
      if Result = 0 then Result := CompareStr(A.MonitorDevicePath, B.MonitorDevicePath);
    end));
  AValidCount := 0; LParts := TStringList.Create;
  try
    for I := 0 to High(ASorted) do begin if ASorted[I].EdidValid and (not ASorted[I].QueryFailed) then Inc(AValidCount); LParts.Add(FormatTargetToken(ASorted[I], AMonName, ARect)); end;
    if Length(ASorted) > 1 then Result := 'CLONE:' + String.Join('+', LParts.ToStringArray)
    else if (AValidCount = 1) or ((Length(ASorted) = 1) and ASorted[0].QueryFailed) then Result := LParts[0] else Result := '';
  finally LParts.Free; end;
end;
function BuildScreenScopeKey(const AMonitor: TScreenMonitorTopology; AFrameRootDpiPct: Integer; AAwareness: TWindowDpiAwarenessKind; const AAllMonitors: TArray<TScreenMonitorTopology>): TScreenScopeInfo;
var LValid, LOtherValid, I: Integer; LSorted, LOtherSorted: TArray<TScreenTargetDescriptor>; LBase, LOtherBase, LDisamb: string; LDup: Boolean;
begin
  Result := Default(TScreenScopeInfo); Result.MonitorDeviceName := AMonitor.MonitorDeviceName;
  Result.MonitorBoundsPx := AMonitor.BoundsPx; Result.WorkAreaPx := AMonitor.WorkAreaPx;
  Result.MonitorDpiPct := AMonitor.MonitorDpiPct; Result.FrameRootDpiPct := AFrameRootDpiPct;
  Result.WindowDpiAwarenessKind := AAwareness;
  LBase := SortAndBaseKey(AMonitor.Targets, AMonitor.MonitorDeviceName, AMonitor.BoundsPx, LValid, LSorted);
  LDup := False; for I := 0 to High(LSorted) do if LSorted[I].QueryFailed then begin LDup := True; Break; end;
  Result.IsCloneGroup := Length(AMonitor.Targets) > 1;
  if (not Result.IsCloneGroup) and (LValid = 0) and (not LDup) then begin Result.IsFallbackDeviceId := True; Result.ScreenScopeKey := Format('DEV:%s:%dx%d', [AMonitor.MonitorDeviceName, AMonitor.BoundsPx.Width, AMonitor.BoundsPx.Height]); Exit; end;
  Result.IsFallbackDeviceId := LValid < Length(AMonitor.Targets); LDup := False;
  for I := 0 to High(AAllMonitors) do
    if (AAllMonitors[I].MonitorHandle <> AMonitor.MonitorHandle) or (not SameText(AAllMonitors[I].MonitorDeviceName, AMonitor.MonitorDeviceName)) then
    begin
      LOtherBase := SortAndBaseKey(AAllMonitors[I].Targets, AAllMonitors[I].MonitorDeviceName, AAllMonitors[I].BoundsPx, LOtherValid, LOtherSorted);
      if (LOtherBase <> '') and (LOtherBase = LBase) then begin LDup := True; Break; end;
    end;
  // 仅两台同型号显示器并存时才附 devicePath 消歧，换扩展坞接口不掉租约。
  LDisamb := ''; if (Length(LSorted) > 0) and (LSorted[0].MonitorDevicePath <> '') then LDisamb := LSorted[0].MonitorDevicePath else LDisamb := AMonitor.MonitorDeviceName;
  if LDup and (LDisamb <> '') then Result.ScreenScopeKey := LBase + ':' + LDisamb else Result.ScreenScopeKey := LBase;
end;
function MonEnumProc(AMon: HMONITOR; ADc: HDC; ARect: PRect; AData: LPARAM): BOOL; stdcall;
var LList: TList<TScreenMonitorTopology>; LInfo: TMonitorInfoExW; LItem: TScreenMonitorTopology; LDx, LDy: UINT;
begin
  LList := TList<TScreenMonitorTopology>(AData); LInfo := Default(TMonitorInfoExW); LInfo.cbSize := SizeOf(LInfo);
  if GetMonitorInfoW(AMon, @LInfo) then
  begin
    LItem := Default(TScreenMonitorTopology); LItem.MonitorHandle := AMon; LItem.MonitorDeviceName := PWideChar(@LInfo.szDevice[0]);
    LItem.BoundsPx := LInfo.rcMonitor; LItem.WorkAreaPx := LInfo.rcWork; LDx := 96; LDy := 96;
    if GetDpiForMonitor(AMon, MDT_EFFECTIVE_DPI, LDx, LDy) = S_OK then LItem.MonitorDpiPct := Integer((LDx * 100) div 96) else LItem.MonitorDpiPct := 100;
    LList.Add(LItem);
  end;
  Result := True;
end;
function ApplyDisplayConfigPaths(var AMonitors: TArray<TScreenMonitorTopology>; const APaths: TArray<TDisplayConfigPathInfo>; const AGetDeviceInfo: TDisplayConfigDeviceInfoFunc; out AErr: string): Boolean;
var I, J, LMatched, LMatchIdx: Integer; LSrc: TDisplayConfigSourceDeviceName; LTgt: TDisplayConfigTargetDeviceName; LDesc: TScreenTargetDescriptor; LTargets: TArray<TScreenTargetDescriptor>; LWork: TArray<TScreenMonitorTopology>; LSrcErr, LTgtErr: LONG;
begin
  Result := False; AErr := ''; SetLength(LWork, Length(AMonitors));
  for J := 0 to High(AMonitors) do begin LWork[J] := AMonitors[J]; LWork[J].Targets := Copy(AMonitors[J].Targets); end;
  for I := 0 to High(APaths) do begin
    LSrc := Default(TDisplayConfigSourceDeviceName); LSrc.Header.InfoType := DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME; LSrc.Header.Size := SizeOf(LSrc); LSrc.Header.AdapterId := APaths[I].SourceInfo.AdapterId; LSrc.Header.Id := APaths[I].SourceInfo.Id;
    if Assigned(AGetDeviceInfo) then LSrcErr := AGetDeviceInfo(@LSrc) else LSrcErr := DisplayConfigGetDeviceInfo(@LSrc);
    if LSrcErr <> ERROR_SUCCESS then begin AErr := Format('DISPLAYCONFIG_SOURCE_QUERY_FAILED:%d', [LSrcErr]); Exit; end;
    LTgt := Default(TDisplayConfigTargetDeviceName); LTgt.Header.InfoType := DISPLAYCONFIG_DEVICE_INFO_GET_TARGET_NAME; LTgt.Header.Size := SizeOf(LTgt); LTgt.Header.AdapterId := APaths[I].TargetInfo.AdapterId; LTgt.Header.Id := APaths[I].TargetInfo.Id;
    if Assigned(AGetDeviceInfo) then LTgtErr := AGetDeviceInfo(@LTgt) else LTgtErr := DisplayConfigGetDeviceInfo(@LTgt);
    LDesc := Default(TScreenTargetDescriptor);
    if LTgtErr <> ERROR_SUCCESS then begin LDesc.QueryFailed := True; LDesc.FriendlyName := 'TARGET_QUERY_FAILED'; LDesc.MonitorDevicePath := Format('ERR:%u:%u:%d', [APaths[I].TargetInfo.AdapterId.LowPart, APaths[I].TargetInfo.Id, LTgtErr]); end
    else begin LDesc.EdidManufactureId := LTgt.EdidManufactureId; LDesc.EdidProductCodeId := LTgt.EdidProductCodeId; LDesc.FriendlyName := PWideChar(@LTgt.MonitorFriendlyDeviceName[0]); LDesc.MonitorDevicePath := PWideChar(@LTgt.MonitorDevicePath[0]); LDesc.EdidValid := ((LTgt.Flags and DISPLAYCONFIG_TARGET_EDID_IDS_VALID) <> 0) and ((LTgt.EdidManufactureId <> 0) or (LTgt.EdidProductCodeId <> 0)); end;
    LMatched := 0; LMatchIdx := -1; for J := 0 to High(LWork) do if SameText(LWork[J].MonitorDeviceName, PWideChar(@LSrc.ViewGdiDeviceName[0])) then begin Inc(LMatched); LMatchIdx := J; end;
    if LMatched <> 1 then begin AErr := Format('DISPLAYCONFIG_SOURCE_MATCH_COUNT:%d', [LMatched]); Exit; end;
    LTargets := LWork[LMatchIdx].Targets; SetLength(LTargets, Length(LTargets) + 1); LTargets[High(LTargets)] := LDesc; LWork[LMatchIdx].Targets := LTargets;
  end;
  AMonitors := LWork; Result := True;
end;
function TWin32ScreenTopologyProvider.QueryRawTopology(out AMonitors: TArray<TScreenMonitorTopology>; out AErr: string): Boolean;
var LPrevCtx: DPI_AWARENESS_CONTEXT; LList: TList<TScreenMonitorTopology>; LNumPaths, LNumModes: UINT;
  LPaths: TArray<TDisplayConfigPathInfo>; LModes: TArray<TDisplayConfigModeInfo>; LQErr: LONG; LRetry: Integer;
begin
  Result := False; AMonitors := nil; AErr := '';
  LPrevCtx := SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  if NativeUInt(LPrevCtx) = 0 then begin AErr := 'PMV2_CONTEXT_UNAVAILABLE'; Exit; end;
  LList := TList<TScreenMonitorTopology>.Create;
  try try
    EnumDisplayMonitors(0, nil, @MonEnumProc, LPARAM(LList)); AMonitors := LList.ToArray;
    if Length(AMonitors) = 0 then begin AErr := 'NO_MONITORS_ENUMERATED'; Exit; end;
    LQErr := ERROR_SUCCESS;
    for LRetry := 0 to 1 do begin
      LNumPaths := 0; LNumModes := 0; LQErr := GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, LNumPaths, LNumModes);
      if (LQErr <> ERROR_SUCCESS) or (LNumPaths = 0) then Break;
      SetLength(LPaths, LNumPaths); SetLength(LModes, LNumModes);
      LQErr := QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, LNumPaths, @LPaths[0], LNumModes, @LModes[0], nil);
      if LQErr <> ERROR_INSUFFICIENT_BUFFER then begin SetLength(LPaths, LNumPaths); Break; end;
    end;
    if LQErr <> ERROR_SUCCESS then begin AErr := Format('DISPLAYCONFIG_QUERY_FAILED:%d', [LQErr]); AMonitors := nil; Exit; end;
    if (Length(LPaths) > 0) and (not ApplyDisplayConfigPaths(AMonitors, LPaths, nil, AErr)) then begin AMonitors := nil; Exit; end;
    Result := True;
  finally LList.Free; end; finally SetThreadDpiAwarenessContext(LPrevCtx); end;
end;
function TWin32ScreenTopologyProvider.EnumerateTopology(out AMonitors: TArray<TScreenMonitorTopology>; out AErr: string): Boolean;
var I, J: Integer;
begin
  Result := False; if not QueryRawTopology(AMonitors, AErr) then begin AMonitors := nil; Exit; end;
  for I := 0 to High(AMonitors) do for J := 0 to High(AMonitors[I].Targets) do if AMonitors[I].Targets[J].QueryFailed then begin AErr := 'SCREEN_TARGET_QUERY_FAILED'; AMonitors := nil; Exit; end;
  Result := True;
end;
function TargetsEqual(const A, B: TArray<TScreenTargetDescriptor>): Boolean;
var I: Integer;
begin
  if Length(A) <> Length(B) then Exit(False);
  for I := 0 to High(A) do
    if (A[I].EdidManufactureId <> B[I].EdidManufactureId) or (A[I].EdidProductCodeId <> B[I].EdidProductCodeId) or (A[I].FriendlyName <> B[I].FriendlyName) or (A[I].MonitorDevicePath <> B[I].MonitorDevicePath) or (A[I].EdidValid <> B[I].EdidValid) or (A[I].QueryFailed <> B[I].QueryFailed) then Exit(False);
  Result := True;
end;
function TWin32ScreenTopologyProvider.FindMonitorForWindow(AFrameRootHwnd: HWND; out AMonitor: TScreenMonitorTopology; out AErr: string): Boolean;
var LAll: TArray<TScreenMonitorTopology>; LHMon: HMONITOR; I: Integer;
begin
  Result := False; AMonitor := Default(TScreenMonitorTopology); AErr := ''; LHMon := MonitorFromWindow(AFrameRootHwnd, MONITOR_DEFAULTTONULL);
  if LHMon = 0 then begin AErr := 'WINDOW_OFF_SCREEN'; Exit; end;
  if not EnumerateTopology(LAll, AErr) then Exit;
  for I := 0 to High(LAll) do if LAll[I].MonitorHandle = LHMon then begin AMonitor := LAll[I]; Exit(True); end;
  AErr := 'MONITOR_NOT_IN_TOPOLOGY';
end;

function CaptureScreenScope(AFrameRootHwnd: HWND; out AInfo: TScreenScopeInfo; out AErr: string; const AProvider: IScreenTopologyProvider): Boolean;
var LProv: IScreenTopologyProvider; LAll: TArray<TScreenMonitorTopology>; LMon: TScreenMonitorTopology; LHMon: HMONITOR; LDpi: UINT; LDpiPct, I, J: Integer; LAware: TWindowDpiAwarenessKind; LSnapOk: Boolean;
begin
  Result := False; AInfo := Default(TScreenScopeInfo); AErr := '';
  if not IsWindow(AFrameRootHwnd) then begin AErr := 'INVALID_WINDOW'; Exit; end;
  if AProvider = nil then begin
    LHMon := MonitorFromWindow(AFrameRootHwnd, MONITOR_DEFAULTTONULL); if LHMon = 0 then begin AErr := 'WINDOW_OFF_SCREEN'; Exit; end;
    LProv := TWin32ScreenTopologyProvider.Create; if not LProv.EnumerateTopology(LAll, AErr) then Exit;
    LSnapOk := False; for I := 0 to High(LAll) do if LAll[I].MonitorHandle = LHMon then begin LMon := LAll[I]; LSnapOk := True; Break; end;
    if not LSnapOk then begin AErr := 'MONITOR_NOT_IN_TOPOLOGY'; Exit; end;
  end else begin
    if (not AProvider.EnumerateTopology(LAll, AErr)) or (not AProvider.FindMonitorForWindow(AFrameRootHwnd, LMon, AErr)) then Exit;
    LSnapOk := False;
    for I := 0 to High(LAll) do if (LAll[I].MonitorHandle = LMon.MonitorHandle) and SameText(LAll[I].MonitorDeviceName, LMon.MonitorDeviceName) and (LAll[I].BoundsPx = LMon.BoundsPx) and (LAll[I].WorkAreaPx = LMon.WorkAreaPx) and (LAll[I].MonitorDpiPct = LMon.MonitorDpiPct) and TargetsEqual(LAll[I].Targets, LMon.Targets) then begin LSnapOk := True; Break; end;
    if not LSnapOk then begin AErr := 'TOPOLOGY_SNAPSHOT_MISMATCH'; Exit; end;
  end;
  for I := 0 to High(LMon.Targets) do if LMon.Targets[I].QueryFailed then begin AErr := 'SCREEN_TARGET_QUERY_FAILED'; Exit; end;
  for I := 0 to High(LAll) do for J := 0 to High(LAll[I].Targets) do if LAll[I].Targets[J].QueryFailed then begin AErr := 'SCREEN_TARGET_QUERY_FAILED'; Exit; end;
  LDpi := GetDpiForWindow(AFrameRootHwnd); if LDpi > 0 then LDpiPct := Integer((LDpi * 100) div 96) else LDpiPct := 100;
  case GetAwarenessFromDpiAwarenessContext(GetWindowDpiAwarenessContext(AFrameRootHwnd)) of
    DPI_AWARENESS_UNAWARE: LAware := wdakUnaware; DPI_AWARENESS_SYSTEM_AWARE: LAware := wdakSystemAware; DPI_AWARENESS_PER_MONITOR_AWARE: LAware := wdakPerMonitorAware;
  else LAware := wdakUnknown; end;
  AInfo := BuildScreenScopeKey(LMon, LDpiPct, LAware, LAll); Result := True;
end;

type TCoreFindState = record Found: HWND; end; PCoreFindState = ^TCoreFindState;
function CoreChildProc(AWnd: HWND; LParam: LPARAM): BOOL; stdcall;
begin
  if ReadRealClass(AWnd) = 'Windows.UI.Core.CoreWindow' then begin PCoreFindState(LParam)^.Found := AWnd; Exit(False); end;
  Result := True;
end;

function BuildTriple(AFrameRoot, AGeometry: HWND): TWindowTripleIdentity;
var LCore: TCoreFindState;
begin
  Result := Default(TWindowTripleIdentity); Result.FrameRoot := ReadRole(AFrameRoot);
  if AGeometry = 0 then AGeometry := AFrameRoot;
  Result.Geometry := ReadRole(AGeometry); Result.Content := Result.FrameRoot;
  if Result.FrameRoot.RealClass = 'ApplicationFrameWindow' then
  begin
    LCore.Found := 0; EnumChildWindows(AFrameRoot, @CoreChildProc, LPARAM(@LCore));
    if (LCore.Found = 0) or IsWindowCloaked(LCore.Found) then Result.IsUwpSuspended := True else Result.Content := ReadRole(LCore.Found);
  end;
  Result.FrameRootOwnerHwnd := GetWindow(AFrameRoot, GW_OWNER); Result.HasOwnerSnapshot := True;
  Result.ProcessExeName := ReadProcessExe(Result.Content.Pid); Result.Title := ReadWindowTitle(AFrameRoot);
end;

type TFindCtx = record Spec: TWindowSearchSpec; SelfPid: Cardinal; Hits: TList<TWindowTripleIdentity>; end; PFindCtx = ^TFindCtx;
function FindEnumProc(AWnd: HWND; LParam: LPARAM): BOOL; stdcall;
var LCtx: PFindCtx; LPid, LEx, LFlags: DWORD; LKey: COLORREF; LRect: TRect; LAlpha: Byte; LId: TWindowTripleIdentity;
begin
  Result := True; LCtx := PFindCtx(LParam); GetWindowThreadProcessId(AWnd, @LPid);
  if (LPid = 0) or (LPid = LCtx^.SelfPid) or (not IsWindowVisible(AWnd)) or IsIconic(AWnd) or (GetWindow(AWnd, GW_OWNER) <> 0) then Exit;
  LEx := DWORD(GetWindowLongPtr(AWnd, GWL_EXSTYLE)); if (LEx and WS_EX_TOOLWINDOW) <> 0 then Exit;
  if (LEx and WS_EX_LAYERED) <> 0 then begin LKey := 0; LAlpha := 255; LFlags := 0; if GetLayeredWindowAttributes(AWnd, LKey, LAlpha, LFlags) and ((LFlags and LWA_ALPHA) <> 0) and (LAlpha = 0) then Exit; end;
  if IsWindowCloaked(AWnd) or (MonitorFromWindow(AWnd, MONITOR_DEFAULTTONULL) = 0) or (not GetWindowRect(AWnd, LRect)) or (LRect.Width <= 1) or (LRect.Height <= 1) then Exit;
  if (LCtx^.Spec.WindowClass <> '') and (not MatchWindowClass(ReadRealClass(AWnd), LCtx^.Spec.WindowClass, LCtx^.Spec.ClassMatchMode)) then Exit;
  LId := BuildTriple(AWnd, AWnd); if LId.IsUwpSuspended then Exit;
  if (LCtx^.Spec.ProcessExeName <> '') and (not SameText(LId.ProcessExeName, LCtx^.Spec.ProcessExeName)) then Exit;
  if (LCtx^.Spec.TitleContains <> '') and (not ContainsText(LId.Title, LCtx^.Spec.TitleContains)) then Exit;
  LCtx^.Hits.Add(LId);
end;

function FindWindowCandidates(const ASpec: TWindowSearchSpec; out ACandidates: TArray<TWindowTripleIdentity>): TWindowBindVerdict;
var LCtx: TFindCtx;
begin
  ACandidates := nil; LCtx.Spec := ASpec;
  if ASpec.ExcludePid <> 0 then LCtx.SelfPid := ASpec.ExcludePid else LCtx.SelfPid := GetCurrentProcessId;
  LCtx.Hits := TList<TWindowTripleIdentity>.Create;
  try EnumWindows(@FindEnumProc, LPARAM(@LCtx)); ACandidates := LCtx.Hits.ToArray; finally LCtx.Hits.Free; end;
  if Length(ACandidates) = 0 then Result := wbvNotFound else if Length(ACandidates) = 1 then Result := wbvOk else Result := wbvAmbiguousMultiMatch;
end;

function ResolveWindowAtPoint(const AScreenPtPx: TPoint; AIncludeSubControlGeometry: Boolean; AExcludePid: Cardinal; out AIdentity: TWindowTripleIdentity; out AVerdict: TWindowBindVerdict): Boolean;
var LPrevCtx: DPI_AWARENESS_CONTEXT; LHit, LRoot, LGeom: HWND; LPid, LSkip: DWORD;
begin
  Result := False; AIdentity := Default(TWindowTripleIdentity); AVerdict := wbvNotFound;
  if AExcludePid <> 0 then LSkip := AExcludePid else LSkip := GetCurrentProcessId;
  LPrevCtx := SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  if NativeUInt(LPrevCtx) = 0 then begin AVerdict := wbvDpiContextFailed; Exit; end;
  try
    LHit := WindowFromPoint(AScreenPtPx); if (LHit = 0) or (not IsWindow(LHit)) then Exit;
    GetWindowThreadProcessId(LHit, @LPid); if LPid = LSkip then Exit;
    LRoot := GetAncestor(LHit, GA_ROOT); if (LRoot = 0) or (not IsWindow(LRoot)) then Exit;
    if AIncludeSubControlGeometry and IsChild(LRoot, LHit) then LGeom := LHit else LGeom := LRoot;
    AIdentity := BuildTriple(LRoot, LGeom);
    if AIdentity.IsUwpSuspended then begin AVerdict := wbvUwpSuspended; Exit; end;
    AVerdict := wbvOk; Result := True;
  finally SetThreadDpiAwarenessContext(LPrevCtx); end;
end;

type
  TBoundWindowLease = class(TInterfacedObject, IBoundWindowLease)
  private FIdentity: TWindowTripleIdentity; FGuid: string; FEpoch: Int64; FProcHandle: THandle;
  public
    constructor Create(const AId: TWindowTripleIdentity; AProc: THandle);
    destructor Destroy; override;
    function GetIdentity: TWindowTripleIdentity; function GetBindingInstanceGuid: string;
    function GetProcessLocalEpoch: Int64; function GetProcessHandle: THandle;
    function Verify(out AVerdict: TWindowBindVerdict; out AErr: string): Boolean;
  end;

constructor TBoundWindowLease.Create(const AId: TWindowTripleIdentity; AProc: THandle);
begin inherited Create; FIdentity := AId; FGuid := TGUID.NewGuid.ToString; FEpoch := TInterlocked.Increment(GProcessEpoch); FProcHandle := AProc; end;
destructor TBoundWindowLease.Destroy;
begin if FProcHandle <> 0 then CloseHandle(FProcHandle); inherited; end;
function TBoundWindowLease.GetIdentity: TWindowTripleIdentity; begin Result := FIdentity; end;
function TBoundWindowLease.GetBindingInstanceGuid: string; begin Result := FGuid; end;
function TBoundWindowLease.GetProcessLocalEpoch: Int64; begin Result := FEpoch; end;
function TBoundWindowLease.GetProcessHandle: THandle; begin Result := FProcHandle; end;

function RoleMatches(const AExpected: TWindowRoleIdentity): Boolean;
var LCur: TWindowRoleIdentity;
begin
  if (AExpected.Hwnd = 0) or (not IsWindow(AExpected.Hwnd)) then Exit(False);
  LCur := ReadRole(AExpected.Hwnd);
  Result := (LCur.Pid = AExpected.Pid) and (LCur.Tid = AExpected.Tid) and (LCur.RealClass = AExpected.RealClass);
end;

function TBoundWindowLease.Verify(out AVerdict: TWindowBindVerdict; out AErr: string): Boolean;
begin
  Result := False; AErr := ''; AVerdict := wbvNeedsRebind;
  if (FProcHandle = 0) or (WaitForSingleObject(FProcHandle, 0) <> WAIT_TIMEOUT) then begin AErr := 'CONTENT_PROCESS_EXITED'; Exit; end;
  if FIdentity.IsUwpSuspended then begin AVerdict := wbvUwpSuspended; AErr := 'UWP_SUSPENDED'; Exit; end;
  if (not RoleMatches(FIdentity.FrameRoot)) or (not RoleMatches(FIdentity.Geometry)) or (not RoleMatches(FIdentity.Content)) then begin AErr := 'ROLE_IDENTITY_CHANGED'; Exit; end;
  if (FIdentity.Geometry.Hwnd <> FIdentity.FrameRoot.Hwnd) and (not IsChild(FIdentity.FrameRoot.Hwnd, FIdentity.Geometry.Hwnd)) then begin AErr := 'GEOMETRY_PARENT_BROKEN'; Exit; end;
  if (FIdentity.Content.Hwnd <> FIdentity.FrameRoot.Hwnd) and (not IsChild(FIdentity.FrameRoot.Hwnd, FIdentity.Content.Hwnd)) then begin AErr := 'CONTENT_PARENT_BROKEN'; Exit; end;
  if GetWindow(FIdentity.FrameRoot.Hwnd, GW_OWNER) <> FIdentity.FrameRootOwnerHwnd then begin AErr := 'OWNER_CHANGED'; Exit; end;
  AVerdict := wbvOk; Result := True;
end;

function BindWindowLease(const AIdentity: TWindowTripleIdentity; out ALease: IBoundWindowLease; out AErr: string): TWindowBindVerdict;
var LProc: THandle; LOwner: HWND; LBoundId: TWindowTripleIdentity;
begin
  ALease := nil; AErr := '';
  if AIdentity.IsUwpSuspended then begin AErr := 'UWP_SUSPENDED'; Exit(wbvUwpSuspended); end;
  if (not IsWindow(AIdentity.FrameRoot.Hwnd)) or (not IsWindow(AIdentity.Geometry.Hwnd)) or (not IsWindow(AIdentity.Content.Hwnd))
    or ((AIdentity.Geometry.Hwnd <> AIdentity.FrameRoot.Hwnd) and (not IsChild(AIdentity.FrameRoot.Hwnd, AIdentity.Geometry.Hwnd)))
    or ((AIdentity.Content.Hwnd <> AIdentity.FrameRoot.Hwnd) and (not IsChild(AIdentity.FrameRoot.Hwnd, AIdentity.Content.Hwnd))) then begin AErr := 'INVALID_WINDOW_TRIPLE'; Exit(wbvInvalidWindow); end;
  LOwner := GetWindow(AIdentity.FrameRoot.Hwnd, GW_OWNER);
  if (AIdentity.HasOwnerSnapshot or (AIdentity.FrameRootOwnerHwnd <> 0)) and (AIdentity.FrameRootOwnerHwnd <> LOwner) then begin AErr := 'OWNER_MISMATCH'; Exit(wbvInvalidWindow); end;
  LProc := OpenProcess(SYNCHRONIZE or PROCESS_QUERY_LIMITED_INFORMATION_WF, False, AIdentity.Content.Pid);
  if LProc = 0 then begin AErr := 'OPEN_PROCESS_DENIED'; Exit(wbvProtectedOrAccessDenied); end;
  LBoundId := AIdentity; LBoundId.FrameRootOwnerHwnd := LOwner; LBoundId.HasOwnerSnapshot := True;
  ALease := TBoundWindowLease.Create(LBoundId, LProc); Result := wbvOk;
end;

type TOccState = record TargetHwnd: HWND; TargetRect: TRect; SeenTarget, QueryError: Boolean; Hits: TList<TWindowOcclusionCandidate>; end; POccState = ^TOccState;
function OccEnumProc(AWnd: HWND; LParam: LPARAM): BOOL; stdcall;
var LS: POccState; LR, LI: TRect; LEx: DWORD; LC: TWindowOcclusionCandidate; LCloak: TWindowCloakQueryStatus;
begin
  LS := POccState(LParam);
  if (not IsWindowVisible(AWnd)) or IsIconic(AWnd) or (GetAncestor(AWnd, GA_ROOT) <> AWnd) then Exit(True);
  LCloak := QueryWindowCloakStatus(AWnd);
  if LCloak = wcqQueryFailed then
  begin
    if (AWnd = LS^.TargetHwnd) or (not ReadVisibleFrame(AWnd, LR)) or IntersectRect(LI, LR, LS^.TargetRect) then begin LS^.QueryError := True; Exit(False); end;
    Exit(True);
  end;
  if LCloak = wcqCloaked then Exit(True);
  if AWnd = LS^.TargetHwnd then begin LS^.SeenTarget := True; Exit(False); end;
  if not ReadVisibleFrame(AWnd, LR) then begin LS^.QueryError := True; Exit(False); end;
  if IntersectRect(LI, LR, LS^.TargetRect) then
  begin
    LEx := DWORD(GetWindowLongPtr(AWnd, GWL_EXSTYLE)); LC.WindowHandle := AWnd; LC.WindowRect := LR;
    LC.IsLayered := (LEx and WS_EX_LAYERED) <> 0; LC.IsTransparent := (LEx and WS_EX_TRANSPARENT) <> 0;
    LC.IsCloaked := False; LS^.Hits.Add(LC);
  end;
  Result := True;
end;

function ScanOcclusionAboveTarget(AFrameRootHwnd: HWND; const ALease: IBoundWindowLease; out AResult: TWindowOcclusionScanResult): Boolean;
var LS: TOccState; LV: TWindowBindVerdict; LErr: string; LEnumOk: BOOL; LCloak: TWindowCloakQueryStatus;
begin
  Result := False; AResult := Default(TWindowOcclusionScanResult); AResult.Outcome := osoTargetNotSeen;
  if (AFrameRootHwnd = 0) or (not IsWindow(AFrameRootHwnd)) then Exit;
  if (not IsWindowVisible(AFrameRootHwnd)) or IsIconic(AFrameRootHwnd) or (GetAncestor(AFrameRootHwnd, GA_ROOT) <> AFrameRootHwnd) then Exit;
  LCloak := QueryWindowCloakStatus(AFrameRootHwnd);
  if LCloak = wcqQueryFailed then begin AResult.Outcome := osoEnumError; Exit; end;
  if LCloak = wcqCloaked then Exit;
  if (ALease <> nil) and (not ALease.Verify(LV, LErr)) then begin AResult.Outcome := osoEnumError; Exit; end;
  LS := Default(TOccState); LS.TargetHwnd := AFrameRootHwnd;
  if not ReadVisibleFrame(AFrameRootHwnd, LS.TargetRect) then begin AResult.Outcome := osoEnumError; Exit; end;
  LS.Hits := TList<TWindowOcclusionCandidate>.Create;
  try
    LEnumOk := EnumWindows(@OccEnumProc, LPARAM(@LS));
    if LS.QueryError then begin AResult.Outcome := osoEnumError; Exit; end;
    if (not LS.SeenTarget) and (not LEnumOk) then begin AResult.Outcome := osoEnumError; Exit; end;
    if not LS.SeenTarget then begin AResult.Outcome := osoTargetNotSeen; Exit; end;
    if (ALease <> nil) and (not ALease.Verify(LV, LErr)) then begin AResult.Outcome := osoEnumError; Exit; end;
    AResult.WindowsAbove := LS.Hits.ToArray;
    if Length(AResult.WindowsAbove) > 0 then AResult.Outcome := osoOccluded else AResult.Outcome := osoClearAboveTarget;
    Result := True;
  finally LS.Hits.Free; end;
end;

end.
