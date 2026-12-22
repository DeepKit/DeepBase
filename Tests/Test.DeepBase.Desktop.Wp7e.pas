unit Test.DeepBase.Desktop.Wp7e;

{ ============================================================================
  Test.DeepBase.Desktop.Wp7e - L1-WP7E CalibrationBar & VM GUI Contract Tests

  Covers:
    1. Static boundary check: CalibrationBar.pas <= 700 lines, zero
       DeepBase.Desktop.Actor.* imports, zero raw Win95 TPanel/TStatusBar/
       TStringGrid, zero Alpha=1 full-screen overlay
    2. Interactive GUI tests (executed strictly inside Hyper-V pool):
       Spy++ drag capture/fallback, right-click cancel, drop-back-on-origin
       cancel, WM_CAPTURECHANGED & WM_CANCELMODE idempotency,
       BeginOperationHide + DwmFlush + not IsWindowVisible +
       ScanOcclusionAboveTarget = osoClearAboveTarget across 300ms hold +
       EndOperationRestore, Ctrl+Shift+F8 register/unregister +
       cbsPausedTableEdit pause/resume
    3. Real-window Win32 engine Hover user-interrupt & LEFTUP-fail uncertain
       dispatch check on synthetic form
  ============================================================================ }

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.IOUtils,
  System.RegularExpressions,
  System.Diagnostics,
  Winapi.Windows,
  Winapi.Messages,
  Vcl.Forms,
  Vcl.Graphics,
  DeepBase.Platform.Win32.Focus,
  DeepBase.Platform.Win32.Input,
  DeepBase.Platform.Win32.WindowFinder,
  DeepBase.Desktop.Actor.Types,
  DeepBase.Desktop.Actor.InputWin32,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.CalibrationBar;

type
  [TestFixture]
  TTestDesktopWp7e = class
  public
    [Test]
    procedure Test_Wp7e_Boundary_LineLimitZeroActorAndZeroLegacyControls;
    [Test]
    procedure Test_Wp7e_CalibrationBar_DragCancelIdempotencyAndHotkeyPause;
    [Test]
    procedure Test_Wp7e_CalibrationBar_FullOperationHideAndOcclusionClear;
    [Test]
    procedure Test_Wp7e_CalibrationBar_InSituNoFallbackAndHotkeyFailRedAlert;
    [Test]
    procedure Test_Wp7e_RealWindow_UserInterruptAndDispatchUncertain;
  end;

implementation

type
  TFakeCalController = class(TInterfacedObject, IHbCalibrationController)
  public
    BoundCount: Integer;
    ProbeCount: Integer;
    OpBeginCount: Integer;
    OpEndCount: Integer;
    OffsetChangeCount: Integer;
    ItemDx: Integer;
    ItemDy: Integer;
    LastOpId: string;
    LastBoundHwnd: HWND;
    DenyWindowBound: Boolean;
    DenyOffsetChange: Boolean;
    ExtraItemCount: Integer;
    OnBeginHook: TFunc<string, Boolean>;
    OnEndHook: TProc<string>;
    function GetSnapshot: THbCalibrationSnapshotVm;
    function OnWindowBound(const AIdentity: TWindowTripleIdentity): Boolean;
    function OnProbeHoverRequested(const AControlKey: string;
      out AVerdictText: string): Boolean;
    function OnOffsetChanged(const AControlKey: string; ADx, ADy: Integer;
      out AErr: string): Boolean;
    function OnOperationBegin(const AOperationId: string): Boolean;
    procedure OnOperationEnd(const AOperationId: string);
  end;

  TWp7eFakeInputSink = class(TInterfacedObject, IWin32InputSink)
  public
    Bounds: TRect;
    MouseDownCount: Integer;
    FailMouseUp: Boolean;
    function GetVirtualDesktopBounds: TRect;
    function DispatchInputs(const AInputs: TArray<TInput>;
      out ASentCount: Cardinal; out ALastError: Cardinal): Boolean;
  end;

  TWp7eFakeFocusBackend = class(TInterfacedObject, IWin32FocusBackend)
  public
    function ProbeWindow(ATargetHwnd: HWND): TWin32FocusState;
    function RequestForeground(ATargetHwnd: HWND; out AError: string): Boolean;
  end;

  TWp7eBarAccess = class(THbCalibrationBarForm);

  TWp7eFallbackCalBarForm = class(THbCalibrationBarForm)
  public
    ForceCaptureFail: Boolean;
    ForceHotkeyFail: Boolean;
    ForcedHotkeyError: DWORD;
  protected
    function TryAcquireDragCapture: Boolean; override;
    function TryRegisterSystemHotKey(AHotkeyId: Integer; AMods, AVk: UINT; out AWinErr: DWORD): Boolean; override;
  end;

  TWp7eShowReentryHandler = class
  public
    Bar: THbCalibrationBarForm;
    ReentResult: Boolean;
    Triggered: Boolean;
    procedure HandleShow(Sender: TObject);
  end;

function TFakeCalController.GetSnapshot: THbCalibrationSnapshotVm;
var
  I: Integer;
begin
  Result := Default(THbCalibrationSnapshotVm);
  Result.SessionActive := True;
  Result.ProfileKey := 'prof.wp7e';
  if ExtraItemCount > 0 then
  begin
    SetLength(Result.Items, 2 + ExtraItemCount);
    for I := 0 to High(Result.Items) do
    begin
      Result.Items[I].ControlKey := Format('c-item-%d', [I]);
      Result.Items[I].LocatorText := 'uia';
      if I = High(Result.Items) then
      begin
        Result.Items[I].RiskText := 'commit';
        Result.Items[I].EligibleForCalibration := False;
        Result.Items[I].LockedReadOnly := True;
      end
      else
      begin
        Result.Items[I].RiskText := 'write';
        Result.Items[I].EligibleForCalibration := True;
        Result.Items[I].LockedReadOnly := False;
        Result.Items[I].OffsetDx := ItemDx;
        Result.Items[I].OffsetDy := ItemDy;
      end;
    end;
  end
  else
  begin
    SetLength(Result.Items, 2);
    Result.Items[0].ControlKey := 'c-write';
    Result.Items[0].RiskText := 'write';
    Result.Items[0].LocatorText := 'uia';
    Result.Items[0].OffsetDx := ItemDx;
    Result.Items[0].OffsetDy := ItemDy;
    Result.Items[0].EligibleForCalibration := True;
    Result.Items[0].LockedReadOnly := False;
    Result.Items[1].ControlKey := 'c-commit';
    Result.Items[1].RiskText := 'commit';
    Result.Items[1].LocatorText := 'uia';
    Result.Items[1].EligibleForCalibration := False;
    Result.Items[1].LockedReadOnly := True;
  end;
end;

function TFakeCalController.OnWindowBound(const AIdentity: TWindowTripleIdentity): Boolean;
begin
  Inc(BoundCount);
  LastBoundHwnd := AIdentity.FrameRoot.Hwnd;
  Result := not DenyWindowBound;
end;

function TFakeCalController.OnProbeHoverRequested(const AControlKey: string;
  out AVerdictText: string): Boolean;
begin
  Inc(ProbeCount);
  AVerdictText := 'gvOk';
  Result := True;
end;

function TFakeCalController.OnOffsetChanged(const AControlKey: string;
  ADx, ADy: Integer; out AErr: string): Boolean;
begin
  Inc(OffsetChangeCount);
  if DenyOffsetChange then
  begin
    AErr := 'OFFSET_DENIED';
    Result := False;
  end
  else
  begin
    ItemDx := ADx;
    ItemDy := ADy;
    AErr := '';
    Result := True;
  end;
end;

function TWp7eFallbackCalBarForm.TryAcquireDragCapture: Boolean;
begin
  if ForceCaptureFail then
    Result := False
  else
    Result := inherited TryAcquireDragCapture;
end;

function TWp7eFallbackCalBarForm.TryRegisterSystemHotKey(AHotkeyId: Integer;
  AMods, AVk: UINT; out AWinErr: DWORD): Boolean;
begin
  if ForceHotkeyFail then
  begin
    AWinErr := ForcedHotkeyError;
    Result := False;
  end
  else
    Result := inherited TryRegisterSystemHotKey(AHotkeyId, AMods, AVk, AWinErr);
end;

procedure WriteWp7eRawStdOut(const AText: string);
var
  LH: THandle;
  LBytes: TBytes;
  LWritten: DWORD;
begin
  LH := GetStdHandle(STD_OUTPUT_HANDLE);
  if (LH <> 0) and (LH <> INVALID_HANDLE_VALUE) then
  begin
    LBytes := TEncoding.UTF8.GetBytes(AText + sLineBreak);
    if Length(LBytes) > 0 then
      Winapi.Windows.WriteFile(LH, LBytes[0], DWORD(Length(LBytes)), LWritten, nil);
  end;
end;

function TFakeCalController.OnOperationBegin(const AOperationId: string): Boolean;
begin
  Inc(OpBeginCount);
  LastOpId := AOperationId;
  if Assigned(OnBeginHook) then
    Result := OnBeginHook(AOperationId)
  else
    Result := True;
end;

procedure TFakeCalController.OnOperationEnd(const AOperationId: string);
begin
  Inc(OpEndCount);
  if Assigned(OnEndHook) then
    OnEndHook(AOperationId);
end;

procedure TWp7eShowReentryHandler.HandleShow(Sender: TObject);
begin
  if (not Triggered) and (Bar <> nil) then
  begin
    Triggered := True;
    ReentResult := Bar.BeginOperationHide('op-reent-onshow');
  end;
end;

function TWp7eFakeInputSink.GetVirtualDesktopBounds: TRect;
begin
  Result := Bounds;
end;

function TWp7eFakeInputSink.DispatchInputs(const AInputs: TArray<TInput>;
  out ASentCount: Cardinal; out ALastError: Cardinal): Boolean;
var
  I: Integer;
begin
  ASentCount := 0;
  ALastError := 0;
  Result := True;
  for I := 0 to High(AInputs) do
  begin
    if (AInputs[I].Itype = INPUT_MOUSE) and
       ((AInputs[I].mi.dwFlags and MOUSEEVENTF_LEFTDOWN) <> 0) then
      Inc(MouseDownCount);
    if (AInputs[I].Itype = INPUT_MOUSE) and
       ((AInputs[I].mi.dwFlags and MOUSEEVENTF_LEFTUP) <> 0) and FailMouseUp then
    begin
      ALastError := 5;
      Result := False;
      Break;
    end;
  end;
  if Result then
    ASentCount := Cardinal(Length(AInputs));
end;

function TWp7eFakeFocusBackend.ProbeWindow(ATargetHwnd: HWND): TWin32FocusState;
begin
  Result := Default(TWin32FocusState);
  Result.TargetHwnd := ATargetHwnd;
  Result.IsValidWindow := True;
  Result.IsForegroundOrChild := True;
end;

function TWp7eFakeFocusBackend.RequestForeground(ATargetHwnd: HWND;
  out AError: string): Boolean;
begin
  AError := '';
  Result := True;
end;

function LocateRepoUnitPath(const ARelPath: string): string;
var
  LDir: string;
begin
  LDir := ExcludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  while LDir <> '' do
  begin
    Result := TPath.Combine(LDir, ARelPath);
    if TFile.Exists(Result) then
      Break;
    if ExtractFileDir(LDir) = LDir then
    begin
      Result := '';
      Break;
    end;
    LDir := ExtractFileDir(LDir);
  end;
end;

type
  TWp7eWtsSessionInfoW = record
    SessionId: DWORD;
    pWinStationName: PWideChar;
    State: DWORD;
  end;
  PTWp7eWtsSessionInfoW = ^TWp7eWtsSessionInfoW;

function Wp7eWtsEnumSessions(hServer: THandle; Reserved, Version: DWORD;
  var ppSessionInfo: Pointer; var pCount: DWORD): BOOL; stdcall;
  external 'wtsapi32.dll' name 'WTSEnumerateSessionsW';
function Wp7eWtsFreeMem(pMemory: Pointer): BOOL; stdcall;
  external 'wtsapi32.dll' name 'WTSFreeMemory';
function Wp7eWtsQuerySessionInfo(hServer: THandle; SessionId, InfoClass: DWORD;
  var ppBuffer: PWideChar; var pBytesReturned: DWORD): BOOL; stdcall;
  external 'wtsapi32.dll' name 'WTSQuerySessionInformationW';
function Wp7eCryptBinaryToStr(pbBinary: PByte; cbBinary, dwFlags: DWORD;
  pszString: PWideChar; var pcchString: DWORD): BOOL; stdcall;
  external 'crypt32.dll' name 'CryptBinaryToStringW';

function CurrentProcessSessionId: DWORD;
begin
  Result := 0;
  ProcessIdToSessionId(GetCurrentProcessId, Result);
end;

function FindInteractiveSessionId: Integer;
var
  LCount, LI: DWORD;
  LPtr: Pointer;
  LInfo: TWp7eWtsSessionInfoW;
begin
  Result := -1;
  LCount := 0;
  LPtr := nil;
  if Wp7eWtsEnumSessions(0, 0, 1, LPtr, LCount) and (LCount > 0) then
  begin
    for LI := 0 to LCount - 1 do
    begin
      LInfo := PTWp7eWtsSessionInfoW(NativeUInt(LPtr) +
        NativeUInt(LI) * NativeUInt(SizeOf(TWp7eWtsSessionInfoW)))^;
      if (LInfo.State = 0) and (LInfo.SessionId <> 0) then
        Result := Integer(LInfo.SessionId);
    end;
    Wp7eWtsFreeMem(LPtr);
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
  if Wp7eWtsQuerySessionInfo(0, ASessionId, 5, LBuf, LBytes) then
  begin
    Result := string(LBuf);
    Wp7eWtsFreeMem(LBuf);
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
  Wp7eCryptBinaryToStr(PByte(LBytes), DWORD(Length(LBytes)), 1, nil, LLen);
  GetMem(LBuf, (LLen + 1) * SizeOf(WideChar));
  try
    if Wp7eCryptBinaryToStr(PByte(LBytes), DWORD(Length(LBytes)), 1, LBuf, LLen) then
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
  if CreateProcessW(nil, PWideChar(LCmd), nil, nil, False, CREATE_NO_WINDOW,
    nil, PWideChar(AWorkDir), LSi, LPi) then
  begin
    LWait := WaitForSingleObject(LPi.hProcess, ATimeoutMs);
    if LWait = WAIT_OBJECT_0 then
      GetExitCodeProcess(LPi.hProcess, Result)
    else
      TerminateProcess(LPi.hProcess, 124);
    CloseHandle(LPi.hProcess);
    CloseHandle(LPi.hThread);
  end;
end;

function RunInInteractiveSessionIfSession0(const AFullTestName: string): Boolean;
var
  LBinDir, LSelfExe, LChildWorkDir, LChildExe, LTag, LChildXml, LChildLog, LDoneFile, LChildPs1: string;
  LSess: Integer;
  LUser, LRegScript, LPsCmd, LDoneText, LXmlText, LLogText: string;
  LPsRc, LDChildCode: DWORD;
  LWatch: TStopwatch;
begin
  if CurrentProcessSessionId <> 0 then
  begin
    Writeln('[WP7E-SESSION1] sessionId=' + IntToStr(CurrentProcessSessionId) + ' test=' + AFullTestName);
    Result := False;
  end
  else
  begin
    LBinDir := ExcludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
    LSelfExe := ParamStr(0);
    LTag := LowerCase(StringReplace(TGUID.NewGuid.ToString, '-', '', [rfReplaceAll]));
    LChildWorkDir := TPath.Combine(LBinDir, 'wp7e-s1-wd-' + LTag);
    TDirectory.CreateDirectory(LChildWorkDir);
    LChildExe := TPath.Combine(LChildWorkDir, ExtractFileName(LSelfExe));
    TFile.Copy(LSelfExe, LChildExe, True);
    if TFile.Exists(TPath.Combine(LBinDir, 'sqlite3.dll')) then
      TFile.Copy(TPath.Combine(LBinDir, 'sqlite3.dll'), TPath.Combine(LChildWorkDir, 'sqlite3.dll'), True);
    LChildXml := TPath.Combine(LChildWorkDir, 'result.xml');
    LChildLog := TPath.Combine(LChildWorkDir, 'run.log');
    LDoneFile := TPath.Combine(LChildWorkDir, 'run.done');
    LChildPs1 := TPath.Combine(LChildWorkDir, 'run.ps1');
    LSess := FindInteractiveSessionId;
    Assert.IsTrue(LSess > 0, 'active interactive Session 1 required from Session 0');
    LUser := GetSessionUserName(DWORD(LSess));
    Assert.IsTrue(LUser <> '', 'interactive session username empty for session ' + IntToStr(LSess));
    TFile.WriteAllText(LChildPs1,
      '& ''' + StringReplace(LChildExe, '''', '''''', [rfReplaceAll]) + ''' ' +
      '''--exitbehavior:Continue'' ''--xmlfile:' + LChildXml + ''' ''--run:' + AFullTestName + ''' ' +
      '*>&1 | Out-File -LiteralPath ''' + LChildLog + ''' -Encoding utf8' + sLineBreak +
      '$LASTEXITCODE | Set-Content -LiteralPath ''' + LDoneFile + ''' -Encoding ascii',
      TEncoding.UTF8);
    LRegScript :=
      '$ErrorActionPreference="Stop";' +
      '$act=New-ScheduledTaskAction -Execute "powershell.exe" -Argument ''-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' +
      LChildPs1 + '"'' -WorkingDirectory ''' + LChildWorkDir + ''';' +
      '$pr=New-ScheduledTaskPrincipal -UserId ''' + LUser + ''' -LogonType Interactive -RunLevel Highest;' +
      '$tr=New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(30);' +
      'Register-ScheduledTask -TaskName "Wp7eSession1Gate" -Action $act -Principal $pr -Trigger $tr -Force | Out-Null;' +
      'Start-ScheduledTask -TaskName "Wp7eSession1Gate";';
    LPsCmd := 'powershell.exe -NoProfile -ExecutionPolicy Bypass -EncodedCommand ' +
      EncodeUtf16Base64(LRegScript);
    try
      LPsRc := RunCmdAndWait(LPsCmd, LChildWorkDir, 60000);
      Assert.AreEqual(DWORD(0), LPsRc, 'scheduled task launch failed rc=' + IntToStr(LPsRc));
      LWatch := TStopwatch.StartNew;
      while (not TFile.Exists(LDoneFile)) and (LWatch.ElapsedMilliseconds < 90000) do
        Sleep(500);
      if TFile.Exists(LChildLog) then
      begin
        LLogText := TFile.ReadAllText(LChildLog, TEncoding.UTF8);
        Writeln(LLogText);
      end;
      Assert.IsTrue(TFile.Exists(LDoneFile), 'session 1 child timed out waiting for ' + LDoneFile);
      LDoneText := Trim(TFile.ReadAllText(LDoneFile, TEncoding.ASCII));
      LDChildCode := DWORD(StrToIntDef(LDoneText, 99));
      Assert.IsTrue(TFile.Exists(LChildXml), 'session 1 child xml missing');
      LXmlText := TFile.ReadAllText(LChildXml, TEncoding.UTF8);
      Assert.AreEqual(DWORD(0), LDChildCode, 'session 1 child rc=' + LDoneText + ' log=' + LLogText);
      Assert.IsTrue(Pos('total="1"', LXmlText) > 0, 'session 1 xml total=1 expected');
      Assert.IsTrue(Pos('failures="0"', LXmlText) > 0, 'session 1 xml failures=0 expected');
      Assert.IsTrue(Pos('errors="0"', LXmlText) > 0, 'session 1 xml errors=0 expected');
    finally
      RunCmdAndWait('powershell.exe -NoProfile -Command "Unregister-ScheduledTask -TaskName ''Wp7eSession1Gate'' -Confirm:$false -ErrorAction SilentlyContinue"',
        LBinDir, 15000);
      if TDirectory.Exists(LChildWorkDir) then
      try TDirectory.Delete(LChildWorkDir, True); except end;
    end;
    Result := True;
  end;
end;

procedure TTestDesktopWp7e.Test_Wp7e_Boundary_LineLimitZeroActorAndZeroLegacyControls;
var
  LPath, LText: string;
  LLines: TArray<string>;
begin
  LPath := LocateRepoUnitPath('VCL\DeepBase.VCL.HB.CalibrationBar.pas');
  Assert.IsTrue(TFile.Exists(LPath), 'CalibrationBar.pas found: ' + LPath);
  LLines := TFile.ReadAllLines(LPath, TEncoding.UTF8);
  Assert.IsTrue(Length(LLines) <= 700,
    'CalibrationBar.pas must be <= 700 lines, got ' + IntToStr(Length(LLines)));
  LText := TFile.ReadAllText(LPath, TEncoding.UTF8);
  Assert.IsFalse(TRegEx.IsMatch(LText, '\bDeepBase\.Desktop\.Actor\.', [roIgnoreCase]),
    'CalibrationBar must have zero DeepBase.Desktop.Actor.* imports');
  Assert.IsFalse(TRegEx.IsMatch(LText, '\b(TPanel|TStatusBar|TStringGrid)\b'),
    'CalibrationBar must have zero legacy Win95 panel/status/grid controls');
  Assert.IsFalse(TRegEx.IsMatch(LText, 'SetLayeredWindowAttributes\s*\([^)]*,\s*1\s*,\s*LWA_ALPHA'),
    'CalibrationBar must not create Alpha=1 full-screen overlay');
end;

procedure TTestDesktopWp7e.Test_Wp7e_CalibrationBar_DragCancelIdempotencyAndHotkeyPause;
var
  LCtrl: TFakeCalController;
  LBar: TWp7eFallbackCalBarForm;
  LTarget, LTarget2: TForm;
  LOriginPt, LTCenter, LTCenter2: TPoint;
  LStartedDrag: Boolean;
  LBeforeAbort, LBoundBefore: Integer;
  LR1, LR2: TRect;
  LErr: string;
begin
  if not RunInInteractiveSessionIfSession0(
    'Test.DeepBase.Desktop.Wp7e.TTestDesktopWp7e.Test_Wp7e_CalibrationBar_DragCancelIdempotencyAndHotkeyPause') then
  begin
    LCtrl := TFakeCalController.Create;
    LBar := TWp7eFallbackCalBarForm.CreateWithController(nil, LCtrl);
    LTarget := TForm.CreateNew(nil, 0);
    LTarget2 := TForm.CreateNew(nil, 0);
    try
      LTarget.Position := poDesigned; LTarget.SetBounds(100, 100, 260, 180); LTarget.Show;
      LTarget2.Position := poDesigned; LTarget2.SetBounds(420, 100, 260, 180); LTarget2.Show;
      SetWindowPos(LTarget.Handle, HWND_TOPMOST, 100, 100, 260, 180, SWP_SHOWWINDOW or SWP_NOACTIVATE);
      SetWindowPos(LTarget2.Handle, HWND_TOPMOST, 420, 100, 260, 180, SWP_SHOWWINDOW or SWP_NOACTIVATE);
      LBar.SetBounds(100, 340, 420, 48);
      Application.ProcessMessages;
      Assert.IsTrue(LBar.StartSession, 'StartSession');
      Assert.IsTrue(LBar.SessionActive, 'SessionActive');
      Assert.IsTrue(LBar.HotkeyRegistered,
        'Ctrl+Shift+F8 registered while session active (err=' + IntToStr(LBar.LastHotkeyError) + ')');

      // R8-09: Capture-denied fallback triggers real cursor hotkey pick via WM_HOTKEY
      LBar.ForceCaptureFail := True;
      Assert.IsFalse(LBar.BeginDragBind);
      Assert.IsTrue(LBar.HotkeyOnlyFallback);
      LBar.PickExcludePid := 1;
      Assert.IsTrue(GetWindowRect(LTarget.Handle, LR1));
      Assert.IsTrue(GetWindowRect(LTarget2.Handle, LR2));
      LTCenter := CenterPoint(LR1);
      LTCenter2 := CenterPoint(LR2);
      Assert.IsTrue(SetCursorPos(LTCenter.X, LTCenter.Y));
      Sleep(40);
      SendMessage(LBar.Handle, WM_HOTKEY, WPARAM(LBar.HotkeyId), 0);
      Assert.AreEqual(1, LCtrl.BoundCount);
      Assert.AreEqual(UInt64(LTarget.Handle), UInt64(LCtrl.LastBoundHwnd));
      Assert.IsTrue(LBar.HasBoundIdentity);
      Assert.IsTrue(LBar.HasLastHotkeyPick);
      Assert.AreEqual(UInt64(LTarget.Handle), UInt64(LBar.BoundIdentity.FrameRoot.Hwnd));
      Assert.AreEqual(Ord(cbsReady), Ord(LBar.BarState));

      // Controller denying hotkey bind on second target preserves first bound identity
      LCtrl.DenyWindowBound := True;
      Assert.IsTrue(SetCursorPos(LTCenter2.X, LTCenter2.Y));
      Sleep(40);
      SendMessage(LBar.Handle, WM_HOTKEY, WPARAM(LBar.HotkeyId), 0);
      Assert.AreEqual(2, LCtrl.BoundCount);
      Assert.AreEqual(UInt64(LTarget2.Handle), UInt64(LCtrl.LastBoundHwnd));
      Assert.AreEqual(UInt64(LTarget.Handle), UInt64(LBar.BoundIdentity.FrameRoot.Hwnd));
      LCtrl.DenyWindowBound := False;
      LBar.ForceCaptureFail := False;

      // R8-10: Pause state blocks hide/probe/drag/hotkey; table editor edits low-risk and locks high-risk
      Assert.IsTrue(LBar.OpenTableEditor, 'OpenTableEditor');
      Assert.AreEqual(Ord(cbsPausedTableEdit), Ord(LBar.BarState));
      Assert.IsTrue(LBar.TableForm.Visible);
      Assert.IsFalse(LBar.HotkeyRegistered, 'hotkey paused during table editing');
      Assert.IsFalse(LBar.BeginOperationHide('op-paused'));
      Assert.AreEqual(0, LCtrl.OpBeginCount);
      Assert.IsTrue(LBar.TableForm.Visible);
      LBar.TriggerHoverProbe('c-write');
      Assert.AreEqual(0, LCtrl.ProbeCount);
      Assert.AreEqual(Ord(cbsPausedTableEdit), Ord(LBar.BarState));
      Assert.IsFalse(LBar.BeginDragBind);
      LBoundBefore := LCtrl.BoundCount;
      SendMessage(LBar.Handle, WM_HOTKEY, WPARAM(LBar.HotkeyId), 0);
      Assert.AreEqual(LBoundBefore, LCtrl.BoundCount);

      LBar.TableForm.SelectRow(0);
      Assert.IsTrue(LBar.TableForm.CanEditSelected);
      Assert.IsTrue(LBar.TableForm.BtnDxInc.Enabled);
      Assert.IsTrue(LBar.TableForm.NudgeSelectedOffset(1, 0));
      Assert.AreEqual(1, LCtrl.OffsetChangeCount);
      Assert.AreEqual(1, LCtrl.ItemDx);
      LBar.TableForm.SelectRow(1);
      Assert.IsFalse(LBar.TableForm.CanEditSelected);
      Assert.IsFalse(LBar.TableForm.BtnDxInc.Enabled);
      Assert.IsFalse(LBar.TableForm.TryApplyOffsetEdit('c-commit', 5, 5, LErr));
      Assert.AreEqual('READONLY_HIGH_RISK_CONTROL', LErr);
      Assert.AreEqual(1, LCtrl.OffsetChangeCount);
      LBar.TableForm.SelectRow(0);
      LCtrl.DenyOffsetChange := True;
      Assert.IsFalse(LBar.TableForm.NudgeSelectedOffset(1, 0));
      Assert.AreEqual(1, LCtrl.ItemDx);
      LCtrl.DenyOffsetChange := False;

      LBar.CloseTableEditor(False);
      Assert.AreEqual(Ord(cbsReady), Ord(LBar.BarState));
      Assert.IsTrue(LBar.HotkeyRegistered,
        'hotkey re-registered after closing table editor (err=' + IntToStr(LBar.LastHotkeyError) + ')');
      Assert.IsTrue(LBar.BeginOperationHide('op-after-pause'));
      LBar.EndOperationRestore('op-after-pause');

      // Drag bind + right-click cancel / fallback + WM_CAPTURECHANGED/WM_CANCELMODE idempotency
      LStartedDrag := LBar.BeginDragBind;
      if LStartedDrag then
      begin
        Assert.IsTrue(LBar.IsDragActive);
        LBeforeAbort := LBar.AbortCount;
        SendMessage(LBar.Handle, WM_RBUTTONDOWN, MK_RBUTTON, 0);
        Assert.IsFalse(LBar.IsDragActive);
        Assert.AreEqual(LBeforeAbort + 1, LBar.AbortCount);
        // Repeated capture-changed & cancel-mode must be idempotent no-ops
        SendMessage(LBar.Handle, WM_CAPTURECHANGED, 0, 0);
        SendMessage(LBar.Handle, WM_CANCELMODE, 0, 0);
        Assert.AreEqual(LBeforeAbort + 1, LBar.AbortCount);

        // Drop-back on crosshair origin cancels cleanly
        Assert.IsTrue(LBar.BeginDragBind);
        LOriginPt := CenterPoint(LBar.CrosshairRectPx);
        LBar.CompleteDragAtPoint(Point(0, 0), LOriginPt, False);
        Assert.IsFalse(LBar.IsDragActive);
        Assert.AreEqual(LBeforeAbort + 2, LBar.AbortCount);
      end
      else
        Assert.IsTrue(LBar.HotkeyOnlyFallback, 'graceful fallback when desktop denies SetCapture');

      WriteWp7eRawStdOut('[WP7E-VM-R8] r8_09=ok r8_10=ok');
      LBar.StopSession;
      Assert.IsFalse(LBar.SessionActive);
      Assert.IsFalse(LBar.HotkeyRegistered);
    finally
      LBar.Free;
      LTarget2.Free;
      LTarget.Free;
    end;
  end;
end;

procedure TTestDesktopWp7e.Test_Wp7e_CalibrationBar_FullOperationHideAndOcclusionClear;
var
  LCtrl: TFakeCalController;
  LBar: THbCalibrationBarForm;
  LTarget: TForm;
  LScan: TWindowOcclusionScanResult;
begin
  if not RunInInteractiveSessionIfSession0(
    'Test.DeepBase.Desktop.Wp7e.TTestDesktopWp7e.Test_Wp7e_CalibrationBar_FullOperationHideAndOcclusionClear') then
  begin
    LTarget := TForm.CreateNew(nil, 0);
    LCtrl := TFakeCalController.Create;
    LBar := THbCalibrationBarForm.CreateWithController(nil, LCtrl);
    try
      LTarget.BorderStyle := bsSizeable;
      LTarget.SetBounds(100, 100, 480, 320);
      LTarget.Show;
      SetForegroundWindow(LTarget.Handle);
      Application.ProcessMessages;
      LBar.SetBounds(120, 120, 420, 48);
      Assert.IsTrue(LBar.StartSession, 'StartSession');
      LBar.HighlightForm.ShowAtRectPx(Rect(100, 100, 580, 420));
      Assert.IsTrue(IsWindowVisible(LBar.Handle), 'bar visible after StartSession');
      Assert.IsTrue(IsWindowVisible(LBar.HighlightForm.Handle), 'highlight visible after ShowAtRectPx');
      Assert.IsTrue(ScanOcclusionAboveTarget(LTarget.Handle, nil, LScan),
        'ScanOcclusionAboveTarget must succeed before hide');
      Assert.AreEqual(Ord(osoOccluded), Ord(LScan.Outcome),
        'visible overlapping bar must occlude target before hide');

      // Full-operation hide + DwmFlush clears both bar and highlight frame for >=300ms
      Assert.IsTrue(LBar.BeginOperationHide('op-ocr-1'), 'BeginOperationHide');
      Assert.IsFalse(IsWindowVisible(LBar.Handle), 'bar hidden during op');
      Assert.IsFalse(IsWindowVisible(LBar.HighlightForm.Handle), 'highlight hidden during op');
      Sleep(300);
      Assert.IsTrue(ScanOcclusionAboveTarget(LTarget.Handle, nil, LScan),
        'ScanOcclusionAboveTarget must succeed on visible Session-1 target');
      Assert.AreEqual(Ord(osoClearAboveTarget), Ord(LScan.Outcome),
        'target must be osoClearAboveTarget after hide');

      // Mismatched operation id must NOT restore prematurely
      LBar.EndOperationRestore('wrong-op-id');
      Assert.IsFalse(IsWindowVisible(LBar.Handle), 'bar stays hidden on mismatched op id');

      // Matching operation id restores bar with SW_SHOWNOACTIVATE
      LBar.EndOperationRestore('op-ocr-1');
      Assert.IsTrue(IsWindowVisible(LBar.Handle), 'bar restored on matching op id');
      Assert.AreEqual(1, LCtrl.OpBeginCount);
      Assert.AreEqual(1, LCtrl.OpEndCount);

      // R4-04a: Re-entrant BeginOperationHide inside synchronous OnShow during restore must fail
      var LShowHandler := TWp7eShowReentryHandler.Create;
      try
        LShowHandler.Bar := LBar;
        LShowHandler.ReentResult := True;
        LShowHandler.Triggered := False;
        TWp7eBarAccess(LBar).OnShow := LShowHandler.HandleShow;
        Assert.IsTrue(LBar.BeginOperationHide('op-r4-show'));
        LBar.EndOperationRestore('op-r4-show');
        TWp7eBarAccess(LBar).OnShow := nil;
        Assert.IsTrue(LShowHandler.Triggered, 'synchronous OnShow must fire during restore');
        Assert.IsFalse(LShowHandler.ReentResult, 're-entrant Begin during synchronous OnShow must return False');
        Assert.IsFalse(LBar.OperationHidden);
        Assert.IsTrue(IsWindowVisible(LBar.Handle));
      finally
        TWp7eBarAccess(LBar).OnShow := nil;
        LShowHandler.Free;
      end;

      // R4-04b: OnOperationEnd exception must still restore bar and release transition lock
      var LEndExcCaught: Boolean := False;
      LCtrl.OnEndHook :=
        procedure(AId: string)
        begin
          if AId = 'op-r4-end-exc' then
            raise Exception.Create('r4-04-end-boom');
        end;
      Assert.IsTrue(LBar.BeginOperationHide('op-r4-end-exc'));
      try
        LBar.EndOperationRestore('op-r4-end-exc');
      except
        on E: Exception do
          LEndExcCaught := E.Message = 'r4-04-end-boom';
      end;
      LCtrl.OnEndHook := nil;
      Assert.IsTrue(LEndExcCaught, 'OnOperationEnd exception must propagate');
      Assert.IsFalse(LBar.OperationHidden);
      Assert.IsTrue(IsWindowVisible(LBar.Handle), 'bar restored despite OnOperationEnd exception');
      Assert.IsTrue(LBar.BeginOperationHide('op-r4-after-end'));
      LBar.EndOperationRestore('op-r4-after-end');

      // R4-04c: StopSession inside OnOperationBegin returning True must flip BeginOperationHide to False
      LCtrl.OnBeginHook :=
        function(AId: string): Boolean
        begin
          LBar.StopSession;
          Result := True;
        end;
      Assert.IsFalse(LBar.BeginOperationHide('op-r4-stop'), 'StopSession during begin must return False');
      LCtrl.OnBeginHook := nil;
      Assert.IsFalse(LBar.SessionActive);
      Assert.IsFalse(LBar.OperationHidden);
      Assert.AreEqual('', LBar.ActiveOperationId);
      Assert.IsFalse(IsWindowVisible(LBar.Handle));
      Assert.IsTrue(LBar.StartSession);

      // R4-05: Controller rejecting OnWindowBound must leave UI identity unchanged (including distinct second target)
      var LOtherTarget := TForm.CreateNew(nil, 0);
      try
        LOtherTarget.Position := poDesigned;
        LOtherTarget.SetBounds(620, 100, 260, 200);
        LOtherTarget.Show;
        SetWindowPos(LOtherTarget.Handle, HWND_TOP, 620, 100, 260, 200, SWP_SHOWWINDOW or SWP_NOACTIVATE);
        SetWindowPos(LTarget.Handle, HWND_TOP, 100, 100, 480, 320, SWP_SHOWWINDOW);
        Application.ProcessMessages;
        var LTargetRect, LOtherRect: TRect;
        Assert.IsTrue(GetWindowRect(LTarget.Handle, LTargetRect));
        Assert.IsTrue(GetWindowRect(LOtherTarget.Handle, LOtherRect));
        var LTargetCenter := CenterPoint(LTargetRect);
        var LOtherCenter := CenterPoint(LOtherRect);
        Assert.IsFalse(PtInRect(LOtherRect, LTargetCenter), 'targets must not overlap at LTargetCenter');
        Assert.IsFalse(PtInRect(LTargetRect, LOtherCenter), 'targets must not overlap at LOtherCenter');
        LCtrl.DenyWindowBound := True;
        Assert.AreEqual(Ord(wbvNeedsRebind),
          Ord(LBar.CompleteDragAtPoint(LTargetCenter, Point(999, 999), False, 1)));
        Assert.IsFalse(LBar.HasBoundIdentity, 'rejected bind must not commit identity');
        Assert.IsFalse(LBar.StatusText.Contains('已绑定'), 'rejected bind must not claim bound');
        LCtrl.DenyWindowBound := False;
        Assert.AreEqual(Ord(wbvOk),
          Ord(LBar.CompleteDragAtPoint(LTargetCenter, Point(999, 999), False, 1)));
        Assert.IsTrue(LBar.HasBoundIdentity);
        Assert.AreEqual(UInt64(LTarget.Handle), UInt64(LBar.BoundIdentity.FrameRoot.Hwnd));
        LCtrl.DenyWindowBound := True;
        Assert.AreEqual(Ord(wbvNeedsRebind),
          Ord(LBar.CompleteDragAtPoint(LOtherCenter, Point(999, 999), False, 1)));
        Assert.AreEqual(UInt64(LOtherTarget.Handle), UInt64(LCtrl.LastBoundHwnd),
          'controller must receive the second distinct target HWND');
        Assert.IsTrue(LBar.HasBoundIdentity);
        Assert.AreEqual(UInt64(LTarget.Handle), UInt64(LBar.BoundIdentity.FrameRoot.Hwnd),
          'second rejected bind on distinct target must preserve prior accepted identity');
      finally
        LOtherTarget.Free;
      end;
      // R9-09: Block OpenTableEditor during hide/transition and reject BeginOperationHide if bar reappears
      Assert.IsTrue(LBar.BeginOperationHide('op-r9-hide'));
      Assert.IsFalse(LBar.OpenTableEditor, 'OpenTableEditor blocked while hidden');
      Assert.IsFalse((LBar.TableForm <> nil) and LBar.TableForm.Visible);
      LBar.EndOperationRestore('op-r9-hide');
      var LReentTableOpen := True;
      LCtrl.OnBeginHook := function(AId: string): Boolean
        begin LReentTableOpen := LBar.OpenTableEditor; Result := True; end;
      Assert.IsTrue(LBar.BeginOperationHide('op-r9-reent-tbl'));
      LCtrl.OnBeginHook := nil;
      Assert.IsFalse(LReentTableOpen, 'OpenTableEditor blocked inside OnOperationBegin');
      LBar.EndOperationRestore('op-r9-reent-tbl');
      LCtrl.OnBeginHook := function(AId: string): Boolean
        begin ShowWindow(LBar.Handle, SW_SHOWNOACTIVATE); Result := True; end;
      Assert.IsFalse(LBar.BeginOperationHide('op-r9-resurface'), 'bar resurfaced during begin must reject');
      LCtrl.OnBeginHook := nil;
      Assert.IsFalse(LBar.OperationHidden); Assert.AreEqual('', LBar.ActiveOperationId);
      // R10-09: OnOperationBegin showing HighlightForm and returning True rolls back highlight, restores bar, pairs OnOperationEnd
      var LR10BegBefore := LCtrl.OpBeginCount; var LR10EndBefore := LCtrl.OpEndCount;
      LCtrl.OnBeginHook := function(AId: string): Boolean
        begin LBar.HighlightForm.ShowAtRectPx(Rect(100, 100, 300, 200)); Result := True; end;
      Assert.IsFalse(LBar.BeginOperationHide('op-r10-hl'), 'highlight resurfaced during begin must reject');
      LCtrl.OnBeginHook := nil;
      Assert.IsFalse(LBar.OperationHidden);
      Assert.IsFalse(IsWindowVisible(LBar.HighlightForm.Handle), 'highlight rolled back');
      Assert.IsTrue(IsWindowVisible(LBar.Handle), 'bar restored after rollback');
      Assert.AreEqual(LR10BegBefore + 1, LCtrl.OpBeginCount);
      Assert.AreEqual(LR10EndBefore + 1, LCtrl.OpEndCount);

      // R9-10 & R10-10: 12-item scrollable table rejects blank below-list click & blocks editing off-screen selection
      LCtrl.ExtraItemCount := 10; LCtrl.OffsetChangeCount := 0; LCtrl.ItemDx := 0;
      Assert.IsTrue(LBar.OpenTableEditor);
      Assert.IsTrue(LBar.TableForm.VisibleRows > 0);
      Assert.IsTrue(LBar.TableForm.VisibleRows < 12);
      Assert.AreEqual(0, LBar.TableForm.ScrollOffset);
      Assert.AreEqual(0, LBar.TableForm.SelectedIndex);
      var LVp := LBar.TableForm.ListViewportPx;
      var LBelowY := LVp.Top + LBar.TableForm.VisibleRows * LBar.TableForm.RowHeightPx + 10;
      SendMessage(LBar.TableForm.Handle, WM_LBUTTONDOWN, MK_LBUTTON, MAKELPARAM(LVp.Left + 20, LBelowY));
      Assert.AreEqual(0, LBar.TableForm.SelectedIndex, 'below-list click must leave selection unchanged');
      var LVisY := LVp.Top + 2 * LBar.TableForm.RowHeightPx + 4;
      SendMessage(LBar.TableForm.Handle, WM_LBUTTONDOWN, MK_LBUTTON, MAKELPARAM(LVp.Left + 20, LVisY));
      Assert.AreEqual(2, LBar.TableForm.SelectedIndex);
      LBar.TableForm.ScrollBy(6);
      Assert.IsTrue(LBar.TableForm.ScrollOffset > 0);
      Assert.IsFalse(LBar.TableForm.CanEditSelected, 'off-screen selected row cannot be edited');
      Assert.IsFalse(LBar.TableForm.BtnDxInc.Enabled, 'nudge button disabled for off-screen selection');
      Assert.IsFalse(LBar.TableForm.NudgeSelectedOffset(1, 0), 'nudge rejected for off-screen selection');
      Assert.AreEqual(0, LCtrl.OffsetChangeCount, 'zero offset callbacks for off-screen row');
      var LTargetRow := 10 - LBar.TableForm.ScrollOffset;
      Assert.IsTrue((LTargetRow >= 0) and (LTargetRow < LBar.TableForm.VisibleRows));
      SendMessage(LBar.TableForm.Handle, WM_LBUTTONDOWN, MK_LBUTTON, MAKELPARAM(LVp.Left + 20, LVp.Top + LTargetRow * LBar.TableForm.RowHeightPx + 4));
      Assert.AreEqual(10, LBar.TableForm.SelectedIndex);
      Assert.IsTrue(LBar.TableForm.NudgeSelectedOffset(1, 0));
      Assert.AreEqual(1, LCtrl.ItemDx);
      Assert.AreEqual(1, LCtrl.OffsetChangeCount);
      LBar.TableForm.SelectRow(11);
      var LR9Err := '';
      Assert.IsFalse(LBar.TableForm.CanEditSelected);
      Assert.IsFalse(LBar.TableForm.TryApplyOffsetEdit('c-item-11', 5, 5, LR9Err));
      Assert.AreEqual('READONLY_HIGH_RISK_CONTROL', LR9Err);
      LCtrl.ExtraItemCount := 0;
      LBar.CloseTableEditor(False);
      Writeln('[WP7E-VM-R4] r4_04=ok r4_05=ok');
      Flush(Output);
      WriteWp7eRawStdOut('[WP7E-VM-R10] r9_09=ok r9_10=ok r10_09=ok r10_10=ok');
      LBar.StopSession;
    finally
      LBar.Free;
      LTarget.Free;
    end;
  end;
end;

procedure TTestDesktopWp7e.Test_Wp7e_CalibrationBar_InSituNoFallbackAndHotkeyFailRedAlert;
var
  LCtrl: TFakeCalController;
  LBar: TWp7eFallbackCalBarForm;
begin
  if not RunInInteractiveSessionIfSession0(
    'Test.DeepBase.Desktop.Wp7e.TTestDesktopWp7e.Test_Wp7e_CalibrationBar_InSituNoFallbackAndHotkeyFailRedAlert') then
  begin
    LCtrl := TFakeCalController.Create;
    LBar := TWp7eFallbackCalBarForm.CreateWithController(nil, LCtrl);
    try
      LBar.SetBounds(100, 340, 420, 48);
      Assert.AreEqual(Ord(cmInSitu), Ord(LBar.CalibrationMode));
      Assert.IsTrue(LBar.StartSession, 'StartSession');

      LBar.SelectedControlKey := '';
      LBar.TriggerHoverProbe('');
      Assert.AreEqual(0, LCtrl.ProbeCount, 'in-situ mode must not fall back to Items[0]');
      Assert.AreEqual(0, LCtrl.OpBeginCount, 'in-situ rejection must not hide bar');
      Assert.IsTrue(LBar.StatusText.Contains('事中校准'));

      LBar.SelectedControlKey := 'c-write';
      LBar.TriggerHoverProbe('');
      Assert.AreEqual(1, LCtrl.ProbeCount, 'explicit selection must probe in cmInSitu');

      LBar.SelectedControlKey := '';
      LBar.CalibrationMode := cmAuthoring;
      LBar.TriggerHoverProbe('');
      Assert.AreEqual(2, LCtrl.ProbeCount, 'authoring mode allows Items[0] convenience fallback');

      LBar.StopSession;
      LBar.CalibrationMode := cmInSitu;
      LBar.ForceHotkeyFail := True;
      LBar.ForcedHotkeyError := ERROR_HOTKEY_ALREADY_REGISTERED;
      Assert.IsTrue(LBar.StartSession, 'RegisterHotKey failure must not crash StartSession');
      Assert.IsFalse(LBar.HotkeyRegistered);
      Assert.AreEqual(DWORD(ERROR_HOTKEY_ALREADY_REGISTERED), LBar.LastHotkeyError);
      Assert.IsTrue(LBar.HotkeyAlertActive);
      Assert.IsTrue(LBar.StatusText.Contains('1409'));
      Assert.IsTrue(LBar.HotkeyAlertText.Contains('Ctrl+Shift+F8'));
      Assert.IsTrue(TAlphaColorRec(LBar.StatusTextColor).R > TAlphaColorRec(LBar.StatusTextColor).B,
        'hotkey failure alert color must be red');
      Assert.AreNotEqual(Cardinal(THbTheme.Tokens.Ink), Cardinal(LBar.StatusTextColor));
      LBar.Invalidate;
      Application.ProcessMessages;

      LBar.ForceCaptureFail := True;
      Assert.IsFalse(LBar.BeginDragBind);
      Assert.IsFalse(LBar.HotkeyOnlyFallback);
      Assert.IsTrue(LBar.HotkeyAlertActive);

      LBar.ForceHotkeyFail := False;
      LBar.ForceCaptureFail := False;
      Assert.IsTrue(LBar.RegisterHoverHotkey);
      Assert.IsFalse(LBar.HotkeyAlertActive);
      Assert.AreEqual(DWORD(0), LBar.LastHotkeyError);
      LBar.StopSession;
    finally
      LBar.Free;
    end;
  end;
end;

// Deterministic sink/focus/cursor-probe guard test on a real TForm.
// Real OS SetCursorPos / GetCursorPos / WindowFromPoint and occlusion checks live in Wp7f.
procedure TTestDesktopWp7e.Test_Wp7e_RealWindow_UserInterruptAndDispatchUncertain;
var
  LTarget: TForm;
  LSink: TWp7eFakeInputSink;
  LFocus: TWin32FocusGuard;
  LDriver: TWin32InputDriver;
  LDev: TWin32DesktopInputDevice;
  LCliRect, LLocRect: TRect;
  LState: TGuiDispatchState;
  LVerdict: TGuiGateVerdict;
begin
  LTarget := TForm.CreateNew(nil, 0);
  LSink := TWp7eFakeInputSink.Create;
  LSink.Bounds := Rect(0, 0, 1920, 1080);
  LFocus := TWin32FocusGuard.Create(TWp7eFakeFocusBackend.Create);
  LDriver := TWin32InputDriver.Create(LSink, LFocus, nil, nil);
  LDev := TWin32DesktopInputDevice.Create(LDriver, False);
  try
    LTarget.SetBounds(120, 120, 320, 220);
    LTarget.Show;
    LCliRect := Rect(120, 120, 440, 340);
    LLocRect := Rect(160, 160, 240, 200);

    // User moved mouse away before LEFTDOWN -> gvUserInterrupted, gdsNotDispatched, 0 LEFTDOWN
    LDriver.SetCursorProbe(
      function(out ACursorPt: TPoint; out APointRootHwnd: HWND): Boolean
      begin
        ACursorPt := Point(600, 600);
        APointRootHwnd := LTarget.Handle;
        Result := True;
      end);
    LVerdict := LDev.MoveAndLeftClickEx(Point(200, 180), 0, nil,
      LTarget.Handle, LCliRect, LLocRect, LState);
    Assert.AreEqual(Ord(gvUserInterrupted), Ord(LVerdict));
    Assert.AreEqual(Ord(gdsNotDispatched), Ord(LState));
    Assert.AreEqual(0, LSink.MouseDownCount);

    // Cursor inside inner rect & target root, LEFTDOWN ok + LEFTUP fail -> gdsDispatchUncertain
    LDriver.SetCursorProbe(
      function(out ACursorPt: TPoint; out APointRootHwnd: HWND): Boolean
      begin
        ACursorPt := Point(200, 180);
        APointRootHwnd := LTarget.Handle;
        Result := True;
      end);
    LSink.FailMouseUp := True;
    LVerdict := LDev.MoveAndLeftClickEx(Point(200, 180), 0, nil,
      LTarget.Handle, LCliRect, LLocRect, LState);
    Assert.AreEqual(Ord(gvCommitUncertain), Ord(LVerdict));
    Assert.AreEqual(Ord(gdsDispatchUncertain), Ord(LState));
    Assert.AreEqual(1, LSink.MouseDownCount);
  finally
    LDev.Free;
    LDriver.Free;
    LFocus.Free;
    LTarget.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDesktopWp7e);

end.
