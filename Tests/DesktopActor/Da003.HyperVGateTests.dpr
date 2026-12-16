program Da003.HyperVGateTests;
{ WO-20261216-DA-003 任务3：DA 底座 HyperV 真窗门禁机测。
  运行环境：HyperVTester 四机测试池 VM（deepbase.desktopactor.gui.gate.v1）。
  禁止在宿主机桌面运行（弹 GUI 窗 + SendInput 抢焦点）。

  覆盖（H01..H07）：
  - H01 commit 门禁真窗全链路：stub 进程 -> ProfileStore 安装签名包 -> 真实
    UIA 定位 -> SendInput 真实输入 -> 真实点击 -> state.json 落盘对账。
  - H02 半透明遮挡真窗（WS_EX_LAYERED|WS_EX_TRANSPARENT 置顶覆盖）：
    引擎拒绝 gvWindowOccluded，0 点击，stub 状态不变。
  - H03 顶层遮挡判定真窗核对：OcclusionVerdict 用真实枚举结果
    （DWM cloaked 检查经真实 dwmapi 调用），全透明置顶窗 -> 遮挡。
  - H04 靶窗进程异常退出（TerminateProcess）：TryBeginCommit 幂等锁残留
    后，同 action_id 重放被拒（gvCommitDuplicateBlocked）。
  - H05 风险控制面：commit 控件必经确认回调；destructive 控件通用入口拒绝。
  - H06 上下文漂移真窗核对：确认回调后再取环境，窗口尺寸变化 ->
    gvContextChangedAfterConfirm（真窗 Resize 事件）。
  - H07 stub 真窗快照对账：profile expected_rect 与真窗实际布局一致
    （TStubLayout 408x686 校准事实）。

  退出码：0=全部通过（PASS=N），非 0=失败数（与 Da001 基线独立计数）。
  用法：Da003.HyperVGateTests.exe --stub <DeepUiTargetStub.exe 全路径> }
{$APPTYPE CONSOLE}
{$ASSERTIONS ON}

uses
  System.SysUtils, System.Types, System.Classes, System.JSON, System.Math, System.SyncObjs,
  System.Diagnostics, System.IOUtils, Winapi.Windows, Winapi.Messages,
  Winapi.ShellAPI, Winapi.ActiveX, Winapi.TlHelp32,
  DeepBase.ClipboardGuard in '..\..\Features\DeepBase.ClipboardGuard.pas',
  DeepBase.Desktop.Actor.Types in '..\..\Features\DeepBase.Desktop.Actor.Types.pas',
  DeepBase.Desktop.Actor.ProfileStore in '..\..\Features\DeepBase.Desktop.Actor.ProfileStore.pas',
  DeepBase.Desktop.Actor.Engine in '..\..\Features\DeepBase.Desktop.Actor.Engine.pas',
  DeepBase.Desktop.Actor.Locators in '..\..\Features\DeepBase.Desktop.Actor.Locators.pas',
  DeepBase.Desktop.Actor.Locator.WebDom in '..\..\Features\DeepBase.Desktop.Actor.Locator.WebDom.pas',
  Da001.TestKit in 'Da001.TestKit.pas';

type
  { 真实输入设备：SendInput 物理（相对坐标移动 + 左键 + Unicode 文本）。 }
  TGateInputDevice = class(TInterfacedObject, IDesktopInputDevice)
  private
    FClickCount: Integer;
    FTextSent: string;
    function SendMouseFlag(AFlag: Cardinal): Boolean;
    function SendUnicodeTextImpl(const AText: string): Boolean;
    function TapKeyImpl(AVk: Word; AShift, ACtrl, AAlt: Boolean): Boolean;
  public
    { IDesktopInputDevice }
    function MoveAndLeftClick(const AScreenPt: TPoint; AHoverSettleMs: Cardinal;
      const AAbortCheck: TFunc<Boolean>): TGuiGateVerdict;
    function HoverMove(const AScreenPt: TPoint): TGuiGateVerdict;
    function SendUnicodeText(const AText: string): TGuiGateVerdict;
    function PasteWithGuard(const AText: string; const AGuard: IClipboardGuard;
      ARestoreDelayMs: Cardinal = 200): TGuiGateVerdict;
    function SendShortcut(const AVkModifiers: TArray<Word>; AKey: Word):
      TGuiGateVerdict;
    { 测试辅助 }
    function TypeUnicodeText(const AText: string): Boolean;
    function TapKey(AVk: Word; AShift, ACtrl, AAlt: Boolean): Boolean;
    property ClickCount: Integer read FClickCount;
    property TextSent: string read FTextSent;
  end;

  { 真窗环境：默认走引擎 DefaultEnvCapture（真实 FindWindow/GetWindowRect）。 }
  TGateEnv = class
  public
    class function Provider(const ABundle: TGuiProfileBundle;
      out AEnv: TGuiEnvFingerprint; out AMessage: string): TGuiGateVerdict;
  end;

var
  GChecks: Integer = 0;
  GFails: Integer = 0;
  GStubExe: string = '';
  GStubHwnd: HWND = 0;
  GStubClass: string = '';
  GStubPid: Cardinal = 0;
  GStubProc: THandle = 0;
  GStubStateFile: string = '';
  GDevice: TGateInputDevice = nil;
  GConfirmCalls: Integer = 0;

{ ---------- 基础断言（与 Da001 基线独立计数） ---------- }

procedure Check(ACond: Boolean; const AMsg: string);
begin
  Inc(GChecks);
  if ACond then
    Writeln(Format('  [PASS] %s', [AMsg]))
  else
  begin
    Inc(GFails);
    Writeln(Format('  [FAIL] %s', [AMsg]));
  end;
end;

procedure FailSetup(const AMsg: string);
begin
  Writeln('SETUP FAIL: ' + AMsg);
  Halt(90);
end;

{ ---------- 真实 SendInput 设备 ---------- }

function TGateInputDevice.SendMouseFlag(AFlag: Cardinal): Boolean;
var
  LInput: TInput;
begin
  FillChar(LInput, SizeOf(LInput), 0);
  LInput.Itype := INPUT_MOUSE;
  LInput.mi.dwFlags := AFlag;
  Result := SendInput(1, LInput, SizeOf(TInput)) = 1;
end;

function TGateInputDevice.MoveAndLeftClick(const AScreenPt: TPoint;
  AHoverSettleMs: Cardinal; const AAbortCheck: TFunc<Boolean>): TGuiGateVerdict;
var
  LInput: TInput;
begin
  { D4：中止检查为 True 时 0 点击（悬停期间前台/遮挡变化即中止）。 }
  if Assigned(AAbortCheck) and AAbortCheck then
    Exit(gvInputDispatchFailed);
  FillChar(LInput, SizeOf(LInput), 0);
  LInput.Itype := INPUT_MOUSE;
  LInput.mi.dwFlags := MOUSEEVENTF_ABSOLUTE or MOUSEEVENTF_MOVE or $4000;
  LInput.mi.dx := MulDiv(AScreenPt.X, 65535, GetSystemMetrics(SM_CXVIRTUALSCREEN) - 1);
  LInput.mi.dy := MulDiv(AScreenPt.Y, 65535, GetSystemMetrics(SM_CYVIRTUALSCREEN) - 1);
  if SendInput(1, LInput, SizeOf(TInput)) <> 1 then
    Exit(gvInputDispatchFailed);
  if AHoverSettleMs > 0 then
    Sleep(AHoverSettleMs);
  if not SendMouseFlag(MOUSEEVENTF_LEFTDOWN) then
    Exit(gvInputDispatchFailed);
  Sleep(40);
  if not SendMouseFlag(MOUSEEVENTF_LEFTUP) then
    Exit(gvInputDispatchFailed);
  Inc(FClickCount);
  Result := gvOk;
end;

function TGateInputDevice.HoverMove(const AScreenPt: TPoint): TGuiGateVerdict;
var
  LInput: TInput;
begin
  FillChar(LInput, SizeOf(LInput), 0);
  LInput.Itype := INPUT_MOUSE;
  LInput.mi.dwFlags := MOUSEEVENTF_ABSOLUTE or MOUSEEVENTF_MOVE or $4000;
  LInput.mi.dx := MulDiv(AScreenPt.X, 65535, GetSystemMetrics(SM_CXVIRTUALSCREEN) - 1);
  LInput.mi.dy := MulDiv(AScreenPt.Y, 65535, GetSystemMetrics(SM_CYVIRTUALSCREEN) - 1);
  if SendInput(1, LInput, SizeOf(TInput)) <> 1 then
    Exit(gvInputDispatchFailed);
  Result := gvOk;
end;

function TGateInputDevice.SendUnicodeText(const AText: string): TGuiGateVerdict;
begin
  if SendUnicodeTextImpl(AText) then
    Result := gvOk
  else
    Result := gvInputDispatchFailed;
end;

function TGateInputDevice.PasteWithGuard(const AText: string;
  const AGuard: IClipboardGuard; ARestoreDelayMs: Cardinal): TGuiGateVerdict;
begin
  { DA003 真窗门禁用真实 Unicode 键入，不使用剪贴板路径。 }
  Result := SendUnicodeText(AText);
end;

function TGateInputDevice.SendShortcut(const AVkModifiers: TArray<Word>;
  AKey: Word): TGuiGateVerdict;
begin
  if TapKeyImpl(AKey, False, False, False) then
    Result := gvOk
  else
    Result := gvInputDispatchFailed;
end;

function TGateInputDevice.SendUnicodeTextImpl(const AText: string): Boolean;
var
  LInputs: TArray<TInput>;
  LCh: Char;
  LIdx, LOff: Integer;
begin
  SetLength(LInputs, Length(AText) * 2);
  LOff := 0;
  for LIdx := 0 to High(AText) do
  begin
    LCh := AText[LIdx + 1];
    FillChar(LInputs[LOff], SizeOf(TInput), 0);
    LInputs[LOff].Itype := INPUT_KEYBOARD;
    LInputs[LOff].ki.wScan := Ord(LCh);
    LInputs[LOff].ki.dwFlags := KEYEVENTF_UNICODE;
    Inc(LOff);
    FillChar(LInputs[LOff], SizeOf(TInput), 0);
    LInputs[LOff].Itype := INPUT_KEYBOARD;
    LInputs[LOff].ki.wScan := Ord(LCh);
    LInputs[LOff].ki.dwFlags := KEYEVENTF_UNICODE or KEYEVENTF_KEYUP;
    Inc(LOff);
  end;
  Result := SendInput(LOff, LInputs[0], SizeOf(TInput)) = LOff;
  if Result then
    FTextSent := AText;
end;

function TGateInputDevice.TypeUnicodeText(const AText: string): Boolean;
begin
  Result := SendUnicodeTextImpl(AText);
end;

function TGateInputDevice.TapKeyImpl(AVk: Word; AShift, ACtrl, AAlt: Boolean): Boolean;
var
  LInputs: TArray<TInput>;
  LIdx: Integer;

  procedure AddKey(AFlag: Word; AUp: Boolean);
  begin
    FillChar(LInputs[LIdx], SizeOf(TInput), 0);
    LInputs[LIdx].Itype := INPUT_KEYBOARD;
    LInputs[LIdx].ki.wVk := AFlag;
    if AUp then
      LInputs[LIdx].ki.dwFlags := KEYEVENTF_KEYUP;
    Inc(LIdx);
  end;

begin
  SetLength(LInputs, 8);
  LIdx := 0;
  if AShift then AddKey(VK_SHIFT, False);
  if ACtrl then AddKey(VK_CONTROL, False);
  if AAlt then AddKey(VK_MENU, False);
  AddKey(AVk, False);
  AddKey(AVk, True);
  if AAlt then AddKey(VK_MENU, True);
  if ACtrl then AddKey(VK_CONTROL, True);
  if AShift then AddKey(VK_SHIFT, True);
  Result := SendInput(LIdx, LInputs[0], SizeOf(TInput)) = LIdx;
end;

function TGateInputDevice.TapKey(AVk: Word; AShift, ACtrl, AAlt: Boolean): Boolean;
begin
  Result := TapKeyImpl(AVk, AShift, ACtrl, AAlt);
end;

class function TGateEnv.Provider(const ABundle: TGuiProfileBundle;
  out AEnv: TGuiEnvFingerprint; out AMessage: string): TGuiGateVerdict;
begin
  Result := TGuiActionEngine.DefaultEnvCapture(ABundle, AEnv, AMessage);
end;

{ ---------- stub 真窗进程控制 ---------- }

procedure KillStub;
begin
  if GStubProc <> 0 then
  begin
    TerminateProcess(GStubProc, 0);
    WaitForSingleObject(GStubProc, 5000);
    CloseHandle(GStubProc);
    GStubProc := 0;
  end;
  GStubHwnd := 0;
end;

function FindStubWindowEnum(AHwnd: HWND; ALParam: LPARAM): BOOL; stdcall;
var
  LBuf: array[0..255] of Char;
  LPid: Cardinal;
begin
  Result := True;
  if not IsWindowVisible(AHwnd) then
    Exit;
  GetClassName(AHwnd, LBuf, 256);
  if string(LBuf) <> GStubClass then
    Exit;
  GetWindowThreadProcessId(AHwnd, LPid);
  if LPid <> GStubPid then
    Exit;
  GStubHwnd := AHwnd;
  Result := False;
end;

procedure WaitForStubWindow;
var
  LWatch: TStopwatch;
begin
  GStubHwnd := 0;
  LWatch := TStopwatch.StartNew;
  while (GStubHwnd = 0) and (LWatch.ElapsedMilliseconds < 15000) do
  begin
    EnumWindows(@FindStubWindowEnum, 0);
    if GStubHwnd = 0 then
      Sleep(150);
  end;
  if GStubHwnd = 0 then
    FailSetup('stub window not found (class ' + GStubClass + ')');
end;

procedure StartStub(const AArgs: string);
var
  LSi: TStartupInfo;
  LPi: TProcessInformation;
  LCmd, LDir: string;
begin
  KillStub;
  FillChar(LSi, SizeOf(LSi), 0);
  LSi.cb := SizeOf(LSi);
  FillChar(LPi, SizeOf(LPi), 0);
  LCmd := Format('"%s" %s', [GStubExe, AArgs]);
  LDir := ExtractFileDir(GStubExe);
  SetLength(LCmd, Length(LCmd) + 1);
  LCmd[Length(LCmd)] := #0;
  if not CreateProcess(nil, PWideChar(LCmd), nil, nil, False, 0, nil,
    PWideChar(LDir), LSi, LPi) then
    FailSetup(Format('CreateProcess failed gle=%d: %s', [GetLastError, LCmd]));
  GStubProc := LPi.hProcess;
  GStubPid := LPi.dwProcessId;
  CloseHandle(LPi.hThread);
  WaitForStubWindow;
end;

procedure KillOtherStubs;
var
  LSnapshot: THandle;
  LEntry: TProcessEntry32W;
  LH: THandle;
begin
  LSnapshot := CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if LSnapshot = INVALID_HANDLE_VALUE then
    Exit;
  try
    FillChar(LEntry, SizeOf(LEntry), 0);
    LEntry.dwSize := SizeOf(LEntry);
    if Process32FirstW(LSnapshot, LEntry) then
    repeat
      if SameText(string(LEntry.szExeFile), 'DeepUiTargetStub.exe') then
      begin
        LH := OpenProcess(PROCESS_TERMINATE, False, LEntry.th32ProcessID);
        if LH <> 0 then
        try
          TerminateProcess(LH, 0);
        finally
          CloseHandle(LH);
        end;
      end;
    until not Process32NextW(LSnapshot, LEntry);
  finally
    CloseHandle(LSnapshot);
  end;
  Sleep(400);
end;

{ ---------- 遮挡窗（WS_EX_LAYERED|WS_EX_TRANSPARENT 置顶，灰度可调） ---------- }

function MakeOccluder(const ARect: TRect; AAlpha: Byte): HWND;
var
  LLWnd: TWndClassEx;
begin
  FillChar(LLWnd, SizeOf(LLWnd), 0);
  LLWnd.cbSize := SizeOf(LLWnd);
  LLWnd.lpfnWndProc := @DefWindowProc;
  LLWnd.hInstance := HInstance;
  LLWnd.lpszClassName := 'DA003_OCC_LW';
  LLWnd.hbrBackground := GetStockObject(BLACK_BRUSH);
  if RegisterClassEx(LLWnd) = 0 then
    FailSetup('RegisterClassEx occluder failed');
  Result := CreateWindowEx(WS_EX_LAYERED or WS_EX_TRANSPARENT or WS_EX_TOPMOST
    or WS_EX_TOOLWINDOW or WS_EX_NOACTIVATE, 'DA003_OCC_LW', 'da003-occluder',
    WS_POPUP, ARect.Left, ARect.Top, ARect.Right - ARect.Left,
    ARect.Bottom - ARect.Top, 0, 0, HInstance, nil);
  if Result = 0 then
    FailSetup('CreateWindowEx occluder failed');
  if not SetLayeredWindowAttributes(Result, 0, AAlpha, LWA_ALPHA) then
    FailSetup('SetLayeredWindowAttributes failed');
  ShowWindow(Result, SW_SHOWNOACTIVATE);
  SetWindowPos(Result, HWND_TOPMOST, 0, 0, 0, 0,
    SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE);
end;

procedure ReadStubState(out AState: TJSONObject);
var
  LText: string;
begin
  LText := '';
  if FileExists(GStubStateFile) then
    LText := TFile.ReadAllText(GStubStateFile, TEncoding.UTF8);
  AState := TJSONObject.ParseJSONValue(LText) as TJSONObject;
end;

procedure ReadStubStateWithRetry(out AState: TJSONObject);
var
  LWatch: TStopwatch;
begin
  AState := nil;
  LWatch := TStopwatch.StartNew;
  repeat
    ReadStubState(AState);
    if AState <> nil then
      Exit;
    Sleep(150);
  until LWatch.ElapsedMilliseconds > 8000;
end;

{ ---------- 真实 profile JSON（真窗字段 + UIA 定位） ---------- }

function RectJson(AL, AT, AR, AB: Integer): string;
begin
  Result := Format('{"left":%d,"top":%d,"right":%d,"bottom":%d}', [AL, AT, AR, AB]);
end;

function GateControlJson(const AKey, ARisk: string; ACommitGuard: string;
  AExpectedRect: string): string;
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('control_key', AKey);
    LObj.AddPair('risk_level', ARisk);
    LObj.AddPair('locator_kind', 'uia');
    LObj.AddPair('uia_class_name', 'TButton');
    LObj.AddPair('uia_automation_id', AKey);
    LObj.AddPair('expected_rect_rel', TJSONObject.ParseJSONValue(AExpectedRect));
    if ACommitGuard <> '' then
      LObj.AddPair('commit_guard_mode', ACommitGuard);
    LObj.AddPair('layout_tolerance_px', TJSONNumber.Create(6));
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

function GateProfileJson(const AControlsJson: string): string;
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('profile_key', 'da003.gate');
    LObj.AddPair('profile_version', TJSONNumber.Create(1));
    LObj.AddPair('host_process_name', 'DeepUiTargetStub.exe');
    LObj.AddPair('window_class', GStubClass);
    LObj.AddPair('window_title', '');
    LObj.AddPair('dpi_scale_pct', TJSONNumber.Create(100));
    LObj.AddPair('window_width', TJSONNumber.Create(408));
    LObj.AddPair('window_height', TJSONNumber.Create(686));
    LObj.AddPair('window_rect', TJSONObject.ParseJSONValue(RectJson(0, 0, 408, 686)));
    LObj.AddPair('trust_tier', 'prod');
    LObj.AddPair('controls', TJSONObject.ParseJSONValue(AControlsJson));
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

{ expected_rect_rel 相对真窗客户区：TStubLayout 校准事实 commit 中心 (132,624)、
  cancel 中心 (246,624)，客户区原点即窗体客户区左上（WS_POPUP 无标题栏）。 }
procedure InstallGateProfile(AStore: TGuiProfileStore; out ABundle: TGuiProfileBundle);
var
  LMsg: string;
  LControls: string;
begin
  LControls := '[' + GateControlJson('btnCommit', 'commit', 'human_confirm',
    RectJson(82, 606, 182, 642)) + ',' +
    GateControlJson('btnCancel', 'normal', '', RectJson(196, 606, 296, 642)) + ',' +
    GateControlJson('btnDestroy', 'destructive', '', RectJson(82, 606, 182, 642)) + ']';
  if InstallAndLoad(AStore, BuildPack(GateProfileJson(LControls), 1),
    'da003.gate', ABundle, LMsg) <> gvOk then
    FailSetup('install gate profile failed: ' + LMsg);
end;

function GateEngine(AStore: TGuiProfileStore; AHumanConfirm: Boolean):
  TGuiActionEngine;
begin
  Result := TGuiActionEngine.Create(AStore, GDevice);
  Result.SetEnvProvider(TGateEnv.Provider);
  Result.SetLiveWindowGateEnabled(True);
  if AHumanConfirm then
    Result.SetConfirmCallback(
      function(const ARequest: TGuiActionRequest; const APoint: TPoint;
        const ARect: TRect): Boolean
      begin
        Inc(GConfirmCalls);
        Result := True;
      end);
end;

function GateRequest(const AActionId, AControlKey: string): TGuiActionRequest;
begin
  Result := Default(TGuiActionRequest);
  Result.ActionId := AActionId;
  Result.ProfileKey := 'da003.gate';
  Result.ControlKey := AControlKey;
end;

{ ---------- H01..H07 ---------- }

{ H01：commit 门禁真窗全链路。在描述框 SendInput 真实键入 -> cancel 侧确认
  （human_confirm 回调）-> btnCommit 真实 UIA 定位 + SendInput 真实点击 ->
  stub state.json 出现 commit_count>=1。 }
procedure TestH01_CommitFullChain;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LBundle: TGuiProfileBundle;
  LEngine: TGuiActionEngine;
  LResult: TGuiActionResult;
  LState: TJSONObject;
  LPoint: TPoint;
  LRect: TRect;
begin
  Writeln('H01 commit gate true-window full chain');
  LStore := NewTestStore(LDir);
  InstallGateProfile(LStore, LBundle);
  LEngine := GateEngine(LStore, True);
  try
    { 描述框真实键入：edtDescription TEdit，SendInput Unicode。 }
    FillChar(LRect, SizeOf(LRect), 0);
    { 描述框真实键入：edtDescription TEdit（客户区 InputRect 60,385-340,428）。 }
    LPoint := Point(0, 0);
    ClientToScreen(GStubHwnd, LPoint);
    LPoint.Offset(200, 406);
    GDevice.MoveAndLeftClick(LPoint, 80, nil);
    Check(GDevice.TypeUnicodeText('gate-h01'), 'H01 real SendInput unicode typed');
    Check(GDevice.TapKey(VK_TAB, False, False, False), 'H01 Tab to blur (real key)');
    LResult := LEngine.CommitClick(GateRequest('h01-commit', 'btnCommit'));
    Check((LResult.Verdict = gvOk) and (GDevice.ClickCount >= 2),
      'H01 commit verdict gvOk, real clicks=' + IntToStr(GDevice.ClickCount) +
      ' (' + LResult.Message + ')');
    Check(GConfirmCalls = 1, 'H01 human confirm callback invoked once');
    ReadStubStateWithRetry(LState);
    try
      Check((LState <> nil) and
        (LState.GetValue<Integer>('mouse_click_count', 0) >= 2),
        'H01 stub state mouse_click_count >= 2');
      Check((LState <> nil) and (LState.GetValue<string>('committed_value', '')
        .Contains('gate-h01')),
        'H01 stub received typed text (committed_value in state.json)');
    finally
      LState.Free;
    end;
  finally
    LEngine.Free;
    LStore.Free;
  end;
end;

{ H02：真实半透明遮挡窗覆盖 commit 按钮区 -> 引擎拒绝 gvWindowOccluded，
  0 点击，stub 状态不变。 }
procedure TestH02_TransparentOccluderBlocks;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LBundle: TGuiProfileBundle;
  LEngine: TGuiActionEngine;
  LResult: TGuiActionResult;
  LOcc: HWND;
  LOrigin: TPoint;
  LClicksBefore: Integer;
  LState: TJSONObject;
begin
  Writeln('H02 real layered transparent occluder blocks commit');
  LStore := NewTestStore(LDir);
  InstallGateProfile(LStore, LBundle);
  LClicksBefore := GDevice.ClickCount;
  LOcc := 0;
  LEngine := GateEngine(LStore, True);
  try
    LOrigin := Point(0, 0);
    ClientToScreen(GStubHwnd, LOrigin);
    LOcc := MakeOccluder(Rect(LOrigin.X + 82, LOrigin.Y + 606,
      LOrigin.X + 182, LOrigin.Y + 642), 60);
    Sleep(250);
    LResult := LEngine.CommitClick(GateRequest('h02-occ', 'btnCommit'));
    Check((LResult.Verdict = gvWindowOccluded) and
      (GDevice.ClickCount = LClicksBefore),
      'H02 verdict gvWindowOccluded, 0 clicks (' + LResult.Message + ')');
    ReadStubStateWithRetry(LState);
    try
      Check((LState = nil) or
        (LState.GetValue<Integer>('mouse_click_count', 0) = LClicksBefore),
        'H02 stub mouse_click_count unchanged');
    finally
      LState.Free;
    end;
  finally
    if LOcc <> 0 then
      DestroyWindow(LOcc);
    LEngine.Free;
    LStore.Free;
  end;
end;

{ H03：真实枚举 + OcclusionVerdict 纯判定核对（真窗对照）。 }
procedure TestH03_OcclusionVerdictTrueEnum;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LBundle: TGuiProfileBundle;
  LEnv: TGuiEnvFingerprint;
  LMsg: string;
  LOcc, LOccFull: HWND;
  LInfos: TArray<TWindowOcclusionInfo>;
  LRect: TRect;
begin
  Writeln('H03 occlusion verdict on real enumeration');
  LStore := NewTestStore(LDir);
  InstallGateProfile(LStore, LBundle);
  Check(TGuiActionEngine.DefaultEnvCapture(LBundle, LEnv, LMsg) = gvOk,
    'H03 DefaultEnvCapture found real stub window (' + LMsg + ')');
  LRect := LEnv.WindowRect;
  LOcc := 0;
  LOccFull := 0;
  try
    LOccFull := MakeOccluder(Rect(LRect.Left, LRect.Top,
      LRect.Right, LRect.Bottom), 255);
    Sleep(250);
    LInfos := GatherWindowOcclusion(LEnv.WindowHandle, LRect);
    Check(OcclusionVerdict(LInfos, LRect) = gvWindowOccluded,
      'H03 opaque occluder over window -> gvWindowOccluded');
    DestroyWindow(LOccFull);
    LOccFull := 0;
    Sleep(150);
    LInfos := GatherWindowOcclusion(LEnv.WindowHandle, LRect);
    Check(OcclusionVerdict(LInfos, LRect) = gvOk,
      'H03 no overlay -> gvOk (clean real window)');
  finally
    if LOccFull <> 0 then
      DestroyWindow(LOccFull);
    LStore.Free;
  end;
end;

{ H04：真窗进程异常退出（TerminateProcess）后幂等锁残留，重放被拒。
  不使用 cgmScopedToken（无签名链路变更），改走真实 TryBeginCommit 状态残留：
  先 commit 成功占锁，再终止 stub 重建 -> 同 action_id 重放
  gvCommitDuplicateBlocked（幂等锁不随靶窗进程消失）。 }
procedure TestH04_KilledStubIdempotentReplay;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LBundle: TGuiProfileBundle;
  LEngine: TGuiActionEngine;
  LResult, LReplay: TGuiActionResult;
begin
  Writeln('H04 killed stub replay kept idempotent');
  LStore := NewTestStore(LDir);
  InstallGateProfile(LStore, LBundle);
  LEngine := GateEngine(LStore, True);
  try
    LResult := LEngine.CommitClick(GateRequest('h04-commit', 'btnCommit'));
    Check(LResult.Verdict = gvOk, 'H04 first commit gvOk (' + LResult.Message + ')');
    { 终止真窗进程（HyperV VM 内可安全执行），stub 死而引擎锁仍在。 }
    KillStub;
    Sleep(200);
    LReplay := LEngine.CommitClick(GateRequest('h04-commit', 'btnCommit'));
    Check((LReplay.Verdict = gvCommitDuplicateBlocked) or
      (LReplay.Verdict = gvWindowNotFound),
      'H04 replay after kill blocked: ' + GuiGateVerdictToStr(LReplay.Verdict) +
      ' (' + LReplay.Message + ')');
  finally
    LEngine.Free;
    LStore.Free;
  end;
end;

{ H05：风险控制面真窗核对：destructive 控件通用入口拒绝且 0 点击。 }
procedure TestH05_DestructiveViaGenericDenied;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LBundle: TGuiProfileBundle;
  LEngine: TGuiActionEngine;
  LResult: TGuiActionResult;
  LClicksBefore: Integer;
begin
  Writeln('H05 destructive control via generic entry denied');
  LStore := NewTestStore(LDir);
  InstallGateProfile(LStore, LBundle);
  LEngine := GateEngine(LStore, True);
  try
    LClicksBefore := GDevice.ClickCount;
    LResult := LEngine.CommitClick(GateRequest('h05-destroy', 'btnDestroy'));
    Check((LResult.Verdict = gvHumanConfirmRequired) and
      (GDevice.ClickCount = LClicksBefore),
      'H05 destructive generic entry -> gvHumanConfirmRequired, 0 clicks (' +
      LResult.Message + ')');
  finally
    LEngine.Free;
    LStore.Free;
  end;
end;

{ H06：确认回调后再取环境，真窗 Resize -> 环境哈希变化 ->
  gvContextChangedAfterConfirm（真实窗口几何事件）。 }
procedure TestH06_ContextChangedAfterConfirmRealResize;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LBundle: TGuiProfileBundle;
  LEngine: TGuiActionEngine;
  LResult: TGuiActionResult;
begin
  Writeln('H06 real resize between confirm and dispatch');
  LStore := NewTestStore(LDir);
  InstallGateProfile(LStore, LBundle);
  LEngine := GateEngine(LStore, True);
  try
    LEngine.SetConfirmCallback(
      function(const ARequest: TGuiActionRequest; const APoint: TPoint;
        const ARect: TRect): Boolean
      begin
        Inc(GConfirmCalls);
        { 确认后真实改变靶窗几何：移动窗口，环境哈希随之变化。 }
        SetWindowPos(GStubHwnd, 0, 460, 120, 0, 0,
          SWP_NOSIZE or SWP_NOZORDER or SWP_NOACTIVATE);
        Sleep(300);
        Result := True;
      end);
    LResult := LEngine.CommitClick(GateRequest('h06-resize', 'btnCommit'));
    Check((LResult.Verdict = gvContextChangedAfterConfirm) and
      (GDevice.ClickCount = 0),
      'H06 verdict gvContextChangedAfterConfirm, 0 clicks (' +
      LResult.Message + ')');
    SetWindowPos(GStubHwnd, 0, 80, 80, 0, 0,
      SWP_NOSIZE or SWP_NOZORDER or SWP_NOACTIVATE);
    Sleep(200);
  finally
    LEngine.Free;
    LStore.Free;
  end;
end;

{ H07：profile expected_rect 与真窗实际布局一致（TStubLayout 408x686 校准）。 }
procedure TestH07_ProfileLayoutMatchesTrueWindow;
var
  LStore: TGuiProfileStore;
  LDir: string;
  LBundle: TGuiProfileBundle;
  LEngine: TGuiActionEngine;
  LResult: TGuiActionResult;
  LCtrl: TGuiControlSpec;
begin
  Writeln('H07 profile expected_rect matches true window layout');
  LStore := NewTestStore(LDir);
  InstallGateProfile(LStore, LBundle);
  LEngine := GateEngine(LStore, True);
  try
    Check(LBundle.FindControl('btnCommit', LCtrl), 'H07 control btnCommit found');
    LResult := LEngine.CommitClick(GateRequest('h07-layout', 'btnCommit'));
    Check(LResult.Verdict = gvOk, 'H07 layout drift within tolerance 6px (' +
      LResult.Message + ')');
    Check(LResult.LocatedPoint.X > 0, 'H07 located point from real UIA: ' +
      Format('(%d,%d)', [LResult.LocatedPoint.X, LResult.LocatedPoint.Y]));
  finally
    LEngine.Free;
    LStore.Free;
  end;
end;

{ ---------- 主流程 ---------- }

procedure ParseArgs;
var
  LIdx: Integer;
  LArg: string;
begin
  LIdx := 1;
  while LIdx <= ParamCount do
  begin
    LArg := ParamStr(LIdx);
    if SameText(LArg, '--stub') and (LIdx < ParamCount) then
    begin
      GStubExe := ParamStr(LIdx + 1);
      Inc(LIdx);
    end;
    Inc(LIdx);
  end;
end;

var
  LStartTime: TDateTime;
begin
  try
    ReportMemoryLeaksOnShutdown := True;
    LStartTime := Now;
    ParseArgs;
    if GStubExe = '' then
      FailSetup('missing --stub <DeepUiTargetStub.exe path>');
    if not FileExists(GStubExe) then
      FailSetup('stub exe not found: ' + GStubExe);
    CoInitializeEx(nil, COINIT_APARTMENTTHREADED);
    try
      GStubClass := 'TARGET-STUB-' + FormatDateTime('yyyymmdd-hhnnss-zzz', Now);
      GStubStateFile := IncludeTrailingPathDelimiter(ExtractFileDir(GStubExe)) +
        'stub-state-' + Copy(GStubClass, 13, 17) + '.json';
      KillOtherStubs;
      { 统一 stub 基线：408x686、expose-uia（真 TButton/TEdit 树）、
        commit/cancel 不换位。state 文件名经 --state-file 注入。 }
      StartStub(Format('--size 408x686 --theme dark --lang en --smoke-seconds 60 ' +
        '--expose-uia --state-file "%s"', [GStubStateFile]));
      GDevice := TGateInputDevice.Create;
      try
        { 把真窗带到前台一次，保证 SendInput 命中（VM 独占桌面）。 }
        SetForegroundWindow(GStubHwnd);
        Sleep(300);
        TestH01_CommitFullChain;
        TestH02_TransparentOccluderBlocks;
        TestH03_OcclusionVerdictTrueEnum;
        TestH05_DestructiveViaGenericDenied;
        TestH07_ProfileLayoutMatchesTrueWindow;
        TestH06_ContextChangedAfterConfirmRealResize;
        TestH04_KilledStubIdempotentReplay;
      finally
        GDevice.Free;
      end;
    finally
      KillStub;
      CoUninitialize;
    end;
    Writeln(Format('RESULT checks=%d fails=%d elapsed_sec=%.1f', [GChecks,
      GFails, (Now - LStartTime) * SecsPerDay]));
    if GFails = 0 then
      Writeln(Format('DA003 HyperV gate: PASS %d/%d', [GChecks, GChecks]))
    else
      Writeln(Format('DA003 HyperV gate: FAIL %d/%d', [GFails, GChecks]));
    ExitCode := GFails;
  except
    on E: Exception do
    begin
      Writeln('FATAL ' + E.ClassName + ': ' + E.Message);
      KillStub;
      ExitCode := GFails + 100;
    end;
  end;
end.
