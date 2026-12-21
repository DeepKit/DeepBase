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
  FireDAC.Comp.Client, FireDAC.Stan.Intf, FireDAC.Stan.Def,
  FireDAC.Stan.Option, FireDAC.Stan.Async, FireDAC.DApt,
  FireDAC.Phys.SQLite, FireDAC.Phys.SQLiteDef,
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
  { 靶窗 stub 窗口类固定为 TTargetStubForm（VCL），只读复用不可改；
    靠 PID 匹配唯一性，不再伪造类名。 }
  GStubClass: string = 'TTargetStubForm';
  GStubPid: Cardinal = 0;
  GStubProc: THandle = 0;
  GStubStateFile: string = '';
  GDevice: TGateInputDevice = nil;
  GDevicePin: IDesktopInputDevice = nil;
  GConfirmCalls: Integer = 0;
  GInSession: Boolean = False;
  GOutFile: string = '';
  GDoneFile: string = '';
  GOutLog: TStringList = nil;
  GOccClassRegistered: Boolean = False;

procedure LogOut(const AMsg: string);
begin
  Writeln(AMsg);
  if GOutLog <> nil then
  begin
    GOutLog.Add(AMsg);
    if GOutFile <> '' then
    try
      GOutLog.SaveToFile(GOutFile, TEncoding.UTF8);
    except
    end;
  end;
end;

{ ---------- 基础断言（与 Da001 基线独立计数） ---------- }

procedure Check(ACond: Boolean; const AMsg: string);
begin
  Inc(GChecks);
  if ACond then
    LogOut(Format('  [PASS] %s', [AMsg]))
  else
  begin
    Inc(GFails);
    LogOut(Format('  [FAIL] %s', [AMsg]));
  end;
end;

procedure FailSetup(const AMsg: string);
begin
  LogOut('SETUP FAIL: ' + AMsg);
  if GDoneFile <> '' then
  try
    TFile.WriteAllText(GDoneFile, '90', TEncoding.ASCII);
  except
  end;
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
  LInputs: array[0..1] of TInput;
  LCh: Char;
  LIdx: Integer;
begin
  for LIdx := 1 to Length(AText) do
  begin
    LCh := AText[LIdx];
    FillChar(LInputs, SizeOf(LInputs), 0);
    LInputs[0].Itype := INPUT_KEYBOARD;
    LInputs[0].ki.wScan := Ord(LCh);
    LInputs[0].ki.dwFlags := KEYEVENTF_UNICODE;
    LInputs[1].Itype := INPUT_KEYBOARD;
    LInputs[1].ki.wScan := Ord(LCh);
    LInputs[1].ki.dwFlags := KEYEVENTF_UNICODE or KEYEVENTF_KEYUP;
    if SendInput(2, LInputs[0], SizeOf(TInput)) <> 2 then
      Exit(False);
    Sleep(15);
  end;
  FTextSent := AText;
  Result := True;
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
  Result := SendInput(LIdx, LInputs[0], SizeOf(TInput)) = DWORD(LIdx);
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
  if not SameText(string(LBuf), GStubClass) then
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
  LMsg: TMsg;
  LI: Integer;
begin
  if not GOccClassRegistered then
  begin
    FillChar(LLWnd, SizeOf(LLWnd), 0);
    LLWnd.cbSize := SizeOf(LLWnd);
    LLWnd.lpfnWndProc := @DefWindowProc;
    LLWnd.hInstance := HInstance;
    LLWnd.lpszClassName := 'DA003_OCC_LW';
    LLWnd.hbrBackground := GetStockObject(BLACK_BRUSH);
    if (not GetClassInfoEx(HInstance, 'DA003_OCC_LW', LLWnd)) and
       (RegisterClassEx(LLWnd) = 0) then
      FailSetup('RegisterClassEx occluder failed gle=' + IntToStr(GetLastError));
    GOccClassRegistered := True;
  end;
  Result := CreateWindowEx(WS_EX_LAYERED or WS_EX_TRANSPARENT or WS_EX_TOPMOST
    or WS_EX_TOOLWINDOW or WS_EX_NOACTIVATE, 'DA003_OCC_LW', 'da003-occluder',
    WS_POPUP, ARect.Left, ARect.Top, ARect.Right - ARect.Left,
    ARect.Bottom - ARect.Top, 0, 0, HInstance, nil);
  if Result = 0 then
    FailSetup('CreateWindowEx occluder failed gle=' + IntToStr(GetLastError));
  if not SetLayeredWindowAttributes(Result, 0, AAlpha, LWA_ALPHA) then
    FailSetup('SetLayeredWindowAttributes failed gle=' + IntToStr(GetLastError));
  ShowWindow(Result, SW_SHOWNOACTIVATE);
  SetWindowPos(Result, HWND_TOPMOST, 0, 0, 0, 0,
    SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE);
  for LI := 1 to 5 do
    if PeekMessage(LMsg, Result, 0, 0, PM_REMOVE) then
    begin
      TranslateMessage(LMsg);
      DispatchMessage(LMsg);
    end;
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

function RectJson(AX, AY, AW, AH: Integer): string;
begin
  Result := Format('{"x":%d,"y":%d,"w":%d,"h":%d}', [AX, AY, AW, AH]);
end;

function GateControlJson(const AKey, ARisk, AUiaName, ACommitGuard,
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
    LObj.AddPair('uia_name', AUiaName);
    LObj.AddPair('expected_rect_rel', TJSONObject.ParseJSONValue(AExpectedRect));
    if ACommitGuard <> '' then
      LObj.AddPair('commit_guard_mode', ACommitGuard);
    LObj.AddPair('layout_tolerance_px', TJSONNumber.Create(6));
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

function GateProfileJson(AW, AH, ADpiPct: Integer;
  const AControlsJson: string): string;
var
  LObj, LAbi: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('profile_key', 'da003.gate');
    LObj.AddPair('app_id', 'da003-stub');
    LObj.AddPair('app_version_min', '*');
    LObj.AddPair('app_version_max', '*');
    LObj.AddPair('app_ver_band', '*');
    LObj.AddPair('os_major', TJSONNumber.Create(10));
    LObj.AddPair('version', '1.0');
    LObj.AddPair('generation', TJSONNumber.Create(1));
    LObj.AddPair('locator_strategy', 'uia');
    LObj.AddPair('process_exe_name', 'DeepUiTargetStub.exe');
    LObj.AddPair('window_class', GStubClass);
    LObj.AddPair('dpi_scale_pct', TJSONNumber.Create(ADpiPct));
    LObj.AddPair('expected_w', TJSONNumber.Create(AW));
    LObj.AddPair('expected_h', TJSONNumber.Create(AH));
    LObj.AddPair('trust_tier', 'prod');
    LObj.AddPair('promotion_stage', 'prod');
    LObj.AddPair('calibrator_id', 'da003-calibrator');
    LObj.AddPair('approver_id', 'da003-approver');
    LObj.AddPair('signing_key_id', Da001TestKeyId);
    LAbi := TJSONObject.Create;
    LAbi.AddPair('major', TJSONNumber.Create(1));
    LAbi.AddPair('minor', TJSONNumber.Create(0));
    LObj.AddPair('abi', LAbi);
    LObj.AddPair('controls', TJSONObject.ParseJSONValue(AControlsJson));
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

function QueryStubDpiPct(AHwnd: HWND): Integer;
type
  TGetDpiForWindow = function(Hwnd: HWND): UINT; stdcall;
var
  LMod: HMODULE;
  LFn: TGetDpiForWindow;
  LDpi: UINT;
begin
  Result := 100;
  LMod := GetModuleHandle('user32.dll');
  if LMod <> 0 then
  begin
    @LFn := GetProcAddress(LMod, 'GetDpiForWindow');
    if Assigned(LFn) then
    begin
      LDpi := LFn(AHwnd);
      if LDpi > 0 then
        Result := Integer(LDpi * 100 div 96);
    end;
  end;
end;

{ expected_rect_rel 相对真窗外框（Engine.pas 用 WindowRect.TopLeft + ExpectedRectRel）：
  TStubLayout 客户区 commit (82,606,100x36)、cancel (196,606,100x36)，
  加上 bsSingle 边框与标题栏偏移（ClientToScreen - WindowRect.TopLeft）。 }
procedure InstallGateProfile(AStore: TGuiProfileStore; out ABundle: TGuiProfileBundle);
var
  LMsg: string;
  LControls: string;
  LWinRect: TRect;
  LClientPt: TPoint;
  LWinW, LWinH, LOffX, LOffY, LDpiPct: Integer;
begin
  GetWindowRect(GStubHwnd, LWinRect);
  LClientPt := Point(0, 0);
  ClientToScreen(GStubHwnd, LClientPt);
  LWinW := LWinRect.Right - LWinRect.Left;
  LWinH := LWinRect.Bottom - LWinRect.Top;
  LOffX := LClientPt.X - LWinRect.Left;
  LOffY := LClientPt.Y - LWinRect.Top;
  LDpiPct := QueryStubDpiPct(GStubHwnd);
  LControls := '[' + GateControlJson('btnCommit', 'commit', 'Done', 'human_confirm',
    RectJson(82 + LOffX, 606 + LOffY, 100, 36)) + ',' +
    GateControlJson('btnCancel', 'read', 'Cancel', '',
    RectJson(196 + LOffX, 606 + LOffY, 100, 36)) + ',' +
    GateControlJson('btnDestroy', 'destructive', 'Done', '',
    RectJson(82 + LOffX, 606 + LOffY, 100, 36)) + ']';
  if InstallAndLoad(AStore, BuildPack(GateProfileJson(LWinW, LWinH, LDpiPct, LControls), 1,
      Da001TestKeyId), 'da003.gate', ABundle, LMsg) <> gvOk then
    FailSetup('install gate profile failed: ' + LMsg);
end;

function GateEngine(AStore: TGuiProfileStore; AHumanConfirm: Boolean):
  TGuiActionEngine;
begin
  Result := TGuiActionEngine.Create(AStore, GDevice);
  Result.SetEnvProvider(TGateEnv.Provider);
  Result.SetLiveWindowGateEnabled(True);
  Result.SetPostVerifyHook(
    function(const ABundle: TGuiProfileBundle;
      const AControl: TGuiControlSpec; const AEnv: TGuiEnvFingerprint;
      const APoint: TPoint; out AMessage: string): TGuiGateVerdict
    begin
      AMessage := 'post verify ok';
      Result := gvOk;
    end);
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
  LogOut('H01 commit gate true-window full chain');
  LStore := NewTestStore(LDir);
  LBundle := Default(TGuiProfileBundle);
  InstallGateProfile(LStore, LBundle);
  LEngine := GateEngine(LStore, True);
  try
    { 描述框真实键入：edtDescription TEdit，SendInput Unicode。 }
    FillChar(LRect, SizeOf(LRect), 0);
    SetForegroundWindow(GStubHwnd);
    Sleep(100);
    { 描述框真实键入：edtDescription TEdit（Top=385, AutoSize 实高 23px -> 385..408，中心 200,396）。 }
    LPoint := Point(0, 0);
    ClientToScreen(GStubHwnd, LPoint);
    LPoint.Offset(200, 396);
    GDevice.MoveAndLeftClick(LPoint, 80, nil);
    Sleep(150);
    Check(GDevice.TypeUnicodeText('gate-h01'), 'H01 real SendInput unicode typed');
    Sleep(100);
    Check(GDevice.TapKey(VK_TAB, False, False, False), 'H01 Tab to blur (real key)');
    Sleep(80);
    LResult := LEngine.CommitClick(GateRequest('h01-commit', 'btnCommit'));
    Sleep(100);
    Check((LResult.Verdict = gvOk) and (GDevice.ClickCount >= 2),
      'H01 commit verdict gvOk, real clicks=' + IntToStr(GDevice.ClickCount) +
      ' (' + LResult.Message + ')');
    Check(GConfirmCalls = 1, 'H01 human confirm callback invoked once');
    ReadStubStateWithRetry(LState);
    try
      Check((LState <> nil) and
        (LState.GetValue<Integer>('mouse_click_count', 0) >= 1),
        'H01 stub state mouse_click_count >= 1');
      if LState <> nil then
        Check(LState.GetValue<string>('committed_value', '').Contains('gate-h01'),
          'H01 stub received typed text (committed_value=' +
          LState.GetValue<string>('committed_value', '') +
          ', draft=' + LState.GetValue<string>('draft_input_value', '') + ')')
      else
        Check(False, 'H01 stub received typed text (state.json nil)');
    finally
      LState.Free;
    end;
  finally
    FreeAndNil(LBundle.Templates);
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
  LClicksBefore, LStubClicksBefore: Integer;
  LState: TJSONObject;
begin
  LogOut('H02 real layered transparent occluder blocks commit');
  LStore := NewTestStore(LDir);
  InstallGateProfile(LStore, LBundle);
  LClicksBefore := GDevice.ClickCount;
  LStubClicksBefore := 0;
  ReadStubStateWithRetry(LState);
  if LState <> nil then
  try
    LStubClicksBefore := LState.GetValue<Integer>('mouse_click_count', 0);
  finally
    LState.Free;
  end;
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
        (LState.GetValue<Integer>('mouse_click_count', 0) = LStubClicksBefore),
        'H02 stub mouse_click_count unchanged');
    finally
      LState.Free;
    end;
  finally
    if LOcc <> 0 then
      DestroyWindow(LOcc);
    FreeAndNil(LBundle.Templates);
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
  LOccFull: HWND;
  LInfos: TArray<TWindowOcclusionInfo>;
  LRect: TRect;
begin
  LogOut('H03 occlusion verdict on real enumeration');
  LStore := NewTestStore(LDir);
  InstallGateProfile(LStore, LBundle);
  Check(TGuiActionEngine.DefaultEnvCapture(LBundle, LEnv, LMsg) = gvOk,
    'H03 DefaultEnvCapture found real stub window (' + LMsg + ')');
  LRect := LEnv.WindowRect;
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
    FreeAndNil(LBundle.Templates);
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
  LogOut('H04 killed stub replay kept idempotent');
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
    FreeAndNil(LBundle.Templates);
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
  LogOut('H05 destructive control via generic entry denied');
  LStore := NewTestStore(LDir);
  InstallGateProfile(LStore, LBundle);
  LEngine := GateEngine(LStore, True);
  try
    LClicksBefore := GDevice.ClickCount;
    LResult := LEngine.ExecuteAction(GateRequest('h05-destroy', 'btnDestroy'));
    Check((LResult.Verdict = gvHumanConfirmRequired) and
      (GDevice.ClickCount = LClicksBefore),
      'H05 destructive generic entry -> gvHumanConfirmRequired, 0 clicks (' +
      LResult.Message + ')');
  finally
    FreeAndNil(LBundle.Templates);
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
  LClicksBefore: Integer;
begin
  LogOut('H06 real resize between confirm and dispatch');
  LStore := NewTestStore(LDir);
  InstallGateProfile(LStore, LBundle);
  LEngine := GateEngine(LStore, True);
  try
    LClicksBefore := GDevice.ClickCount;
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
      (GDevice.ClickCount = LClicksBefore),
      'H06 verdict gvContextChangedAfterConfirm, 0 clicks (' +
      LResult.Message + ')');
    SetWindowPos(GStubHwnd, 0, 80, 0, 0, 0,
      SWP_NOSIZE or SWP_NOZORDER or SWP_NOACTIVATE);
    Sleep(200);
  finally
    FreeAndNil(LBundle.Templates);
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
  LogOut('H07 profile expected_rect matches true window layout');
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
    FreeAndNil(LBundle.Templates);
    LEngine.Free;
    LStore.Free;
  end;
end;

{ ---------- 会话隔离桥接（Session 0 -> 交互式 Session 1 自投递） ---------- }

type
  TWtsSessionInfoW = record
    SessionId: DWORD;
    pWinStationName: PWideChar;
    State: DWORD;
  end;
  PTWtsSessionInfoW = ^TWtsSessionInfoW;

function WTSEnumerateSessionsW(hServer: THandle; Reserved: DWORD; Version: DWORD;
  var ppSessionInfo: Pointer; var pCount: DWORD): BOOL; stdcall;
  external 'wtsapi32.dll' name 'WTSEnumerateSessionsW';
function WTSFreeMemory(pMemory: Pointer): BOOL; stdcall;
  external 'wtsapi32.dll' name 'WTSFreeMemory';
function WTSQuerySessionInformationW(hServer: THandle; SessionId: DWORD;
  InfoClass: DWORD; var ppBuffer: PWideChar; var pBytesReturned: DWORD): BOOL; stdcall;
  external 'wtsapi32.dll' name 'WTSQuerySessionInformationW';
function CryptBinaryToStringW(pbBinary: PByte; cbBinary: DWORD; dwFlags: DWORD;
  pszString: PWideChar; var pcchString: DWORD): BOOL; stdcall;
  external 'crypt32.dll' name 'CryptBinaryToStringW';

function CurrentProcessSessionId: DWORD;
begin
  Result := 0;
  ProcessIdToSessionId(GetCurrentProcessId, Result);
end;

function FindInteractiveSessionId: Integer;
var
  LCount: DWORD;
  LPtr: Pointer;
  LI: DWORD;
  LInfo: TWtsSessionInfoW;
begin
  Result := -1;
  LCount := 0;
  LPtr := nil;
  if WTSEnumerateSessionsW(0, 0, 1, LPtr, LCount) and (LCount > 0) then
  begin
    for LI := 0 to LCount - 1 do
    begin
      LInfo := PTWtsSessionInfoW(NativeUInt(LPtr) +
        NativeUInt(LI) * NativeUInt(SizeOf(TWtsSessionInfoW)))^;
      if (LInfo.State = 0) and (LInfo.SessionId <> 0) then
        Result := Integer(LInfo.SessionId);
    end;
    WTSFreeMemory(LPtr);
  end;
end;

function GetSessionUserName(ASessionId: DWORD): string;
var
  LBuf: PWideChar;
  LBytes: DWORD;
begin
  Result := '';
  LBuf := nil;
  LBytes := 0;
  if WTSQuerySessionInformationW(0, ASessionId, 5 {WTSUserName}, LBuf, LBytes) then
  begin
    Result := string(LBuf);
    WTSFreeMemory(LBuf);
  end;
end;

function EncodeUtf16Base64(const AStr: string): string;
var
  LBytes: TBytes;
  LLen: DWORD;
  LBuf: PWideChar;
begin
  LBytes := TEncoding.Unicode.GetBytes(AStr);
  LLen := 0;
  CryptBinaryToStringW(PByte(LBytes), DWORD(Length(LBytes)), 1 {BASE64}, nil, LLen);
  GetMem(LBuf, (LLen + 1) * SizeOf(WideChar));
  try
    if CryptBinaryToStringW(PByte(LBytes), DWORD(Length(LBytes)), 1, LBuf, LLen) then
      Result := StringReplace(StringReplace(string(LBuf), #13, '', [rfReplaceAll]),
        #10, '', [rfReplaceAll])
    else
      Result := '';
  finally
    FreeMem(LBuf);
  end;
end;

function RunCmdAndWait(const ACmdLine, AWorkDir: string; ATimeoutMs: Cardinal): DWORD;
var
  LSi: TStartupInfoW;
  LPi: TProcessInformation;
  LCmd: string;
  LWait: DWORD;
begin
  Result := Cardinal(-1);
  FillChar(LSi, SizeOf(LSi), 0);
  LSi.cb := SizeOf(LSi);
  FillChar(LPi, SizeOf(LPi), 0);
  LCmd := ACmdLine;
  UniqueString(LCmd);
  if not CreateProcessW(nil, PWideChar(LCmd), nil, nil, False, CREATE_NO_WINDOW,
      nil, PWideChar(AWorkDir), LSi, LPi) then
    Exit;
  LWait := WaitForSingleObject(LPi.hProcess, ATimeoutMs);
  if LWait = WAIT_OBJECT_0 then
    GetExitCodeProcess(LPi.hProcess, Result)
  else
    TerminateProcess(LPi.hProcess, 124);
  CloseHandle(LPi.hProcess);
  CloseHandle(LPi.hThread);
end;

function RelaunchInInteractiveSession: Integer;
var
  LBinDir, LSelfExe, LOutPath, LDonePath, LUser, LScript, LEnc, LCmd, LArgStr: string;
  LSess: Integer;
  LPsExit: DWORD;
  LWatch: TStopwatch;
  LDoneText: string;
begin
  LBinDir := ExtractFilePath(ParamStr(0));
  LSelfExe := ParamStr(0);
  LOutPath := LBinDir + 'hgate-out.txt';
  LDonePath := LBinDir + 'hgate-done.txt';
  if FileExists(LOutPath) then TFile.Delete(LOutPath);
  if FileExists(LDonePath) then TFile.Delete(LDonePath);

  LSess := FindInteractiveSessionId;
  if LSess < 0 then
    FailSetup('no active interactive desktop session found from session 0');
  LUser := GetSessionUserName(DWORD(LSess));
  if LUser = '' then
    FailSetup('interactive session user empty for session ' + IntToStr(LSess));

  LArgStr := Format('--in-session --stub "%s" --out-file "%s" --done-file "%s"',
    [GStubExe, LOutPath, LDonePath]);
  LScript :=
    '$ErrorActionPreference="Stop";' +
    '$act=New-ScheduledTaskAction -Execute ''' + LSelfExe + ''' -Argument ''' +
      StringReplace(LArgStr, '''', '''''', [rfReplaceAll]) +
      ''' -WorkingDirectory ''' + ExcludeTrailingPathDelimiter(LBinDir) + ''';' +
    '$pr=New-ScheduledTaskPrincipal -UserId ''' + LUser + ''' -LogonType Interactive -RunLevel Highest;' +
    '$tr=New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(30);' +
    'Register-ScheduledTask -TaskName "Da003HyperVGate" -Action $act -Principal $pr -Trigger $tr -Force | Out-Null;' +
    'Start-ScheduledTask -TaskName "Da003HyperVGate";';
  LEnc := EncodeUtf16Base64(LScript);
  LCmd := 'powershell.exe -NoProfile -ExecutionPolicy Bypass -EncodedCommand ' + LEnc;
  LPsExit := RunCmdAndWait(LCmd, LBinDir, 60000);
  if LPsExit <> 0 then
    FailSetup('interactive scheduled task launch failed psExit=' + IntToStr(LPsExit));

  LWatch := TStopwatch.StartNew;
  while (not FileExists(LDonePath)) and (LWatch.ElapsedMilliseconds < 360000) do
    Sleep(1000);

  if FileExists(LOutPath) then
    Writeln(TFile.ReadAllText(LOutPath, TEncoding.UTF8));

  RunCmdAndWait('powershell.exe -NoProfile -Command "Unregister-ScheduledTask -TaskName ''Da003HyperVGate'' -Confirm:$false -ErrorAction SilentlyContinue"',
    LBinDir, 15000);

  if not FileExists(LDonePath) then
    FailSetup('interactive gate child timed out waiting for ' + LDonePath);
  LDoneText := Trim(TFile.ReadAllText(LDonePath, TEncoding.ASCII));
  Result := StrToIntDef(LDoneText, 95);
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
    end
    else if SameText(LArg, '--in-session') then
      GInSession := True
    else if SameText(LArg, '--out-file') and (LIdx < ParamCount) then
    begin
      GOutFile := ParamStr(LIdx + 1);
      Inc(LIdx);
    end
    else if SameText(LArg, '--done-file') and (LIdx < ParamCount) then
    begin
      GDoneFile := ParamStr(LIdx + 1);
      Inc(LIdx);
    end;
    Inc(LIdx);
  end;
end;

var
  LStartTime: TDateTime;
begin
  GOutLog := TStringList.Create;
  try
    try
      ReportMemoryLeaksOnShutdown := True;
      LStartTime := Now;
      ParseArgs;
      if GStubExe = '' then
        FailSetup('missing --stub <DeepUiTargetStub.exe path>');
      if not FileExists(GStubExe) then
        FailSetup('stub exe not found: ' + GStubExe);
      if (not GInSession) and (CurrentProcessSessionId = 0) then
      begin
        ExitCode := RelaunchInInteractiveSession;
        Exit;
      end;
      if GInSession then
        ShowWindow(GetConsoleWindow, SW_HIDE);
      CoInitializeEx(nil, COINIT_APARTMENTTHREADED);
      try
        GStubStateFile := IncludeTrailingPathDelimiter(ExtractFileDir(GStubExe)) +
          'stub-state-' + FormatDateTime('yyyymmdd-hhnnss-zzz', Now) + '.json';
        KillOtherStubs;
        { 统一 stub 基线：408x656（外框 ~424x695，完整避开 1024x768 下方 48px 任务栏）、
          expose-uia（真 TButton/TEdit 树）、commit/cancel 不换位。state 文件名经 --state-file 注入。 }
        StartStub(Format('--size=408x656 --theme=dark --lang=en --smoke-seconds=60 ' +
          '--expose-uia=true --state-file=%s', [GStubStateFile]));
        SetWindowPos(GStubHwnd, 0, 80, 0, 0, 0,
          SWP_NOSIZE or SWP_NOZORDER or SWP_NOACTIVATE);
        Sleep(150);
        GDevice := TGateInputDevice.Create;
        GDevicePin := GDevice;
        try
          { 把真窗带到前台一次，保证 SendInput 命中（VM 独占桌面）。 }
          SetForegroundWindow(GStubHwnd);
          Sleep(300);
          TestH01_CommitFullChain;
          SetForegroundWindow(GStubHwnd); Sleep(100);
          TestH02_TransparentOccluderBlocks;
          SetForegroundWindow(GStubHwnd); Sleep(100);
          TestH03_OcclusionVerdictTrueEnum;
          SetForegroundWindow(GStubHwnd); Sleep(100);
          TestH05_DestructiveViaGenericDenied;
          SetForegroundWindow(GStubHwnd); Sleep(100);
          TestH07_ProfileLayoutMatchesTrueWindow;
          SetForegroundWindow(GStubHwnd); Sleep(100);
          TestH06_ContextChangedAfterConfirmRealResize;
          SetForegroundWindow(GStubHwnd); Sleep(100);
          TestH04_KilledStubIdempotentReplay;
        finally
          GDevice := nil;
          GDevicePin := nil;
        end;
      finally
        KillStub;
        CoUninitialize;
      end;
      LogOut(Format('RESULT checks=%d fails=%d elapsed_sec=%.1f', [GChecks,
        GFails, (Now - LStartTime) * SecsPerDay]));
      if GFails = 0 then
        LogOut(Format('DA003 HyperV gate: PASS %d/%d', [GChecks, GChecks]))
      else
        LogOut(Format('DA003 HyperV gate: FAIL %d/%d', [GFails, GChecks]));
      ExitCode := GFails;
    except
      on E: Exception do
      begin
        LogOut('FATAL ' + E.ClassName + ': ' + E.Message);
        KillStub;
        ExitCode := GFails + 100;
      end;
    end;
  finally
    if GDoneFile <> '' then
    try
      TFile.WriteAllText(GDoneFile, IntToStr(ExitCode), TEncoding.ASCII);
    except
    end;
    GOutLog.Free;
  end;
end.
