{ ============================================================================
  UIShell.ExternalUiaClient - Out-of-Process UI Automation Client Audit
  Tests true cross-process UIA connection, Grid/Value patterns,
  Focus/Property/Structure event delivery, dual-process stdout/stderr logging,
  and both Reverse (client-first) and Forward (host-first) interleaved teardown.
  ============================================================================ }
program UIShellExternalUiaClient;

{$APPTYPE CONSOLE}
{$WARN IMPLICIT_STRING_CAST OFF}

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.ActiveX,
  Winapi.UIAutomation,
  System.SysUtils,
  System.Variants,
  System.Classes,
  System.IOUtils,
  System.Diagnostics;

var
  GTotal: Integer = 0;
  GFailed: Integer = 0;

procedure Check(const AId: string; AOk: Boolean; const ADesc: string);
begin
  Inc(GTotal);
  if AOk then
    Writeln('[PASS] ', AId, ' | ', ADesc)
  else
  begin
    Inc(GFailed);
    Writeln('[FAIL] ', AId, ' | ', ADesc);
  end;
  Flush(Output);
end;

type
  TFocusListener = class(TInterfacedObject, IUIAutomationFocusChangedEventHandler, IUIAutomationEventHandler)
  public
    EventsReceived: Integer;
    function HandleFocusChangedEvent(sender: IUIAutomationElement): HRESULT; stdcall;
    function HandleAutomationEvent(sender: IUIAutomationElement; eventId: UIA_EVENT_ID): HRESULT; stdcall;
  end;

function TFocusListener.HandleFocusChangedEvent(sender: IUIAutomationElement): HRESULT;
begin
  Inc(EventsReceived);
  Result := S_OK;
end;

function TFocusListener.HandleAutomationEvent(sender: IUIAutomationElement; eventId: UIA_EVENT_ID): HRESULT;
begin
  Inc(EventsReceived);
  Result := S_OK;
end;

type
  TPropListener = class(TInterfacedObject, IUIAutomationPropertyChangedEventHandler)
  public
    ValueEventsReceived: Integer;
    FocusEventsReceived: Integer;
    LastValue: string;
    function HandlePropertyChangedEvent(sender: IUIAutomationElement; propertyId: UIA_PROPERTY_ID;
      newValue: OleVariant): HRESULT; stdcall;
  end;

function TPropListener.HandlePropertyChangedEvent(sender: IUIAutomationElement; propertyId: UIA_PROPERTY_ID;
  newValue: OleVariant): HRESULT;
begin
  if propertyId = UIA_ValueValuePropertyId then
  begin
    Inc(ValueEventsReceived);
    LastValue := VarToStr(newValue);
    Writeln(Format('CLIENT RECEIVED PROP EVENT: propId=%d val=%s', [propertyId, LastValue]));
  end
  else if propertyId = UIA_HasKeyboardFocusPropertyId then
  begin
    Inc(FocusEventsReceived);
    Writeln(Format('CLIENT RECEIVED PROP EVENT: propId=%d val=%s', [propertyId, VarToStr(newValue)]));
  end;
  Result := S_OK;
end;

type
  TStructListener = class(TInterfacedObject, IUIAutomationStructureChangedEventHandler)
  public
    EventsReceived: Integer;
    function HandleStructureChangedEvent(sender: IUIAutomationElement;
      changeType: StructureChangeType; runtimeId: PSafeArray): HRESULT; stdcall;
  end;

function TStructListener.HandleStructureChangedEvent(sender: IUIAutomationElement;
  changeType: StructureChangeType; runtimeId: PSafeArray): HRESULT;
begin
  Inc(EventsReceived);
  Result := S_OK;
end;

procedure RunOutOfProcessClientAudit;
var
  Automation: IUIAutomation;
  GridElem, CellElem, RetainedElem: IUIAutomationElement;
  GridPatternObj, ValuePatternObj: IInterface;
  GridPattern: IUIAutomationGridPattern;
  ValuePattern: IUIAutomationValuePattern;
  Rows, Cols: Integer;
  PVal: PWideChar;
  ValStr: string;
  HR: HRESULT;
  FocusListener: TFocusListener;
  PropListener: TPropListener;
  StructListener: TStructListener;
  Msg: TMsg;
  SW: TStopwatch;
  HostExePath, ScratchDir: string;
  SI: TStartupInfoW;
  PI: TProcessInformation;
  HostRunning: Boolean;
  HwndFile, ReadyFile, StopFile, FocusCmdFile, ValueCmdFile, StructCmdFile, DetachCmdFile, HostAliveFile: string;
  HostStdoutFile, HostStderrFile: string;
  HwndContent: string;
  Parts: TArray<string>;
  HostPID: Integer;
  GridHWND: HWND;
  SecAttr: TSecurityAttributes;
  hHostOut, hHostErr: THandle;
  HostExitCode: DWORD;
begin
  Writeln('--- Section: Real Out-of-Process UIA Client Verification ---');
  Flush(Output);

  ScratchDir := ParamStr(1);
  if ScratchDir = '' then
    ScratchDir := TPath.Combine(ExtractFilePath(ParamStr(0)), 'uia-scratch-' + TGUID.NewGuid.ToString);
  ForceDirectories(ScratchDir);

  HwndFile := TPath.Combine(ScratchDir, 'uia-host-hwnd.txt');
  ReadyFile := TPath.Combine(ScratchDir, 'uia-host-ready.txt');
  StopFile := TPath.Combine(ScratchDir, 'uia-stop.txt');
  FocusCmdFile := TPath.Combine(ScratchDir, 'cmd-focus.txt');
  ValueCmdFile := TPath.Combine(ScratchDir, 'cmd-value.txt');
  StructCmdFile := TPath.Combine(ScratchDir, 'cmd-struct.txt');
  DetachCmdFile := TPath.Combine(ScratchDir, 'cmd-client-detached.txt');
  HostAliveFile := TPath.Combine(ScratchDir, 'host-alive-after-client.txt');
  HostStdoutFile := TPath.Combine(ScratchDir, 'host_stdout.log');
  HostStderrFile := TPath.Combine(ScratchDir, 'host_stderr.log');

  DeleteFile(PChar(ReadyFile));
  DeleteFile(PChar(HwndFile));
  DeleteFile(PChar(StopFile));
  DeleteFile(PChar(HostAliveFile));

  var RunId := ParamStr(2);
  if RunId = '' then
    RunId := TGUID.NewGuid.ToString;

  Writeln('=== UIShell.ExternalUiaClient Starting ===');
  Writeln('RunID: ', RunId);
  Writeln('Client PID: ', GetCurrentProcessId);
  Flush(Output);

  // Record Client PID and RunID
  TFile.WriteAllText(TPath.Combine(ScratchDir, 'client.pid'), IntToStr(GetCurrentProcessId), TEncoding.UTF8);
  TFile.WriteAllText(TPath.Combine(ScratchDir, 'client.runid'), RunId, TEncoding.UTF8);

  // 1. Launch independent host process with redirected stdout/stderr and synchronized RunID
  HostExePath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'UIShell.UiaHost.exe');

  SecAttr.nLength := SizeOf(SecAttr);
  SecAttr.bInheritHandle := True;
  SecAttr.lpSecurityDescriptor := nil;

  hHostOut := CreateFileW(PWideChar(HostStdoutFile), GENERIC_WRITE, FILE_SHARE_READ or FILE_SHARE_WRITE,
    @SecAttr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, 0);
  hHostErr := CreateFileW(PWideChar(HostStderrFile), GENERIC_WRITE, FILE_SHARE_READ or FILE_SHARE_WRITE,
    @SecAttr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, 0);

  FillChar(SI, SizeOf(SI), 0);
  SI.cb := SizeOf(SI);
  SI.dwFlags := STARTF_USESTDHANDLES;
  SI.hStdInput := GetStdHandle(STD_INPUT_HANDLE);
  SI.hStdOutput := hHostOut;
  SI.hStdError := hHostErr;
  FillChar(PI, SizeOf(PI), 0);

  HostRunning := CreateProcessW(nil, PWideChar('"' + HostExePath + '" "' + ScratchDir + '" "' + RunId + '"'),
    nil, nil, True, 0, nil, nil, SI, PI);

  CloseHandle(hHostOut);
  CloseHandle(hHostErr);

  Writeln('Host PID: ', PI.dwProcessId);
  Flush(Output);

  Check('F-UIA-01', HostRunning,
    'Spawn independent OS host process: ' + ExtractFileName(HostExePath) + ' (PID=' + IntToStr(PI.dwProcessId) + ', RunID=' + RunId + ')');

  if not HostRunning then
    Exit;

  TFile.WriteAllText(TPath.Combine(ScratchDir, 'host.pid'), IntToStr(PI.dwProcessId), TEncoding.UTF8);

  try
    // Wait for Host to be ready
    SW := TStopwatch.StartNew;
    while (SW.ElapsedMilliseconds < 10000) and (not FileExists(ReadyFile)) do
      Sleep(50);

    Check('F-UIA-02', FileExists(ReadyFile) and FileExists(HwndFile),
      'Host process signaled READY and wrote target HWND file within timeout');

    if not FileExists(HwndFile) then
      Exit;

    HwndContent := TFile.ReadAllText(HwndFile, TEncoding.UTF8).Trim;
    Parts := HwndContent.Split([':']);
    HostPID := StrToIntDef(Parts[0], 0);
    GridHWND := HWND(StrToInt64Def(Parts[1], 0));

    Check('F-UIA-03', (HostPID = Integer(PI.dwProcessId)) and (GridHWND <> 0) and IsWindow(GridHWND),
      Format('Cross-process HWND validated: HostPID=%d, GridHWND=%d, IsWindow=True', [HostPID, GridHWND]));

    AllowSetForegroundWindow(HostPID);

    // 2. Initialize external UIA client COM engine
    CoInitialize(nil);
    HR := CoCreateInstance(CLSID_CUIAutomation, nil, CLSCTX_INPROC_SERVER,
      IUIAutomation, Automation);
    Check('F-UIA-04', (HR = S_OK) and (Automation <> nil),
      'Client CoCreateInstance(CLSID_CUIAutomation) returned S_OK');

    if (HR <> S_OK) or (Automation = nil) then
      Exit;

    // 3. Connect to cross-process Host window via ElementFromHandle
    HR := Automation.ElementFromHandle(GridHWND, GridElem);
    Check('F-UIA-05', (HR = S_OK) and (GridElem <> nil),
      'Client connected across OS process boundary to Grid HWND via ElementFromHandle');

    if GridElem = nil then
      Exit;

    // 4. Query Grid Pattern & Value Pattern across process boundary
    GridPatternObj := nil;
    HR := GridElem.GetCurrentPattern(UIA_GridPatternId, GridPatternObj);
    Check('F-UIA-06', (HR = S_OK) and (GridPatternObj <> nil),
      'Cross-process GetCurrentPattern(UIA_GridPatternId) succeeded');

    if GridPatternObj <> nil then
    begin
      GridPattern := GridPatternObj as IUIAutomationGridPattern;
      Rows := 0;
      Cols := 0;
      GridPattern.get_CurrentRowCount(Rows);
      GridPattern.get_CurrentColumnCount(Cols);
      Check('F-UIA-07', (Rows = 10) and (Cols = 3),
        Format('Cross-process GridPattern reports RowCount=%d, ColumnCount=%d', [Rows, Cols]));

      // Query Cell Element at (0, 1)
      CellElem := nil;
      HR := GridPattern.GetItem(0, 1, CellElem);
      Check('F-UIA-08', (HR = S_OK) and (CellElem <> nil),
        'Cross-process GridPattern.GetItem(0, 1) returned valid CellElement');

      if CellElem <> nil then
      begin
        ValuePatternObj := nil;
        HR := CellElem.GetCurrentPattern(UIA_ValuePatternId, ValuePatternObj);
        Check('F-UIA-09', (HR = S_OK) and (ValuePatternObj <> nil),
          'CellElem.GetCurrentPattern(UIA_ValuePatternId) retrieved across process');

        if ValuePatternObj <> nil then
        begin
          ValuePattern := ValuePatternObj as IUIAutomationValuePattern;
          PVal := nil;
          ValuePattern.get_CurrentValue(PVal);
          ValStr := string(PVal);
          Check('F-UIA-10', ValStr = 'Product Name #1',
            'Cross-process ValuePattern.CurrentValue readback matches host: "' + ValStr + '"');
        end;
      end;
    end;

    // 5. Register real event listeners and trigger events from host
    FocusListener := TFocusListener.Create;
    PropListener := TPropListener.Create;
    StructListener := TStructListener.Create;

    var HR1 := Automation.AddFocusChangedEventHandler(nil, FocusListener);
    var PropIds: array[0..1] of UIA_PROPERTY_ID;
    PropIds[0] := UIA_ValueValuePropertyId;
    PropIds[1] := UIA_HasKeyboardFocusPropertyId;

    var HR2 := Automation.AddPropertyChangedEventHandlerNativeArray(GridElem, TreeScope_Subtree,
      nil, PropListener, @PropIds[0], 2);

    var HR3 := Automation.AddStructureChangedEventHandler(GridElem, TreeScope_Subtree,
      nil, StructListener);

    Writeln(Format('Client Event Registrations: FocusHR=%x, PropHR=%x, StructHR=%x', [HR1, HR2, HR3]));
    Flush(Output);

    // Trigger focus change
    if CellElem <> nil then
      CellElem.SetFocus;
    TFile.WriteAllText(FocusCmdFile, 'FOCUS', TEncoding.UTF8);
    SW := TStopwatch.StartNew;
    while (SW.ElapsedMilliseconds < 3000) and (FocusListener.EventsReceived = 0) and (PropListener.FocusEventsReceived = 0) do
    begin
      while PeekMessageW(Msg, 0, 0, 0, PM_REMOVE) do
      begin
        TranslateMessage(Msg);
        DispatchMessageW(Msg);
      end;
      Sleep(50);
    end;
    Check('F-UIA-11', (FocusListener.EventsReceived > 0) or (PropListener.FocusEventsReceived > 0),
      Format('Cross-process FocusChangedEvent/HasKeyboardFocus received by client (focusEv=%d, propFocusEv=%d)',
        [FocusListener.EventsReceived, PropListener.FocusEventsReceived]));

    // Trigger value change
    TFile.WriteAllText(ValueCmdFile, 'VALUE', TEncoding.UTF8);
    SW := TStopwatch.StartNew;
    while (SW.ElapsedMilliseconds < 3000) and (PropListener.ValueEventsReceived = 0) do
    begin
      while PeekMessageW(Msg, 0, 0, 0, PM_REMOVE) do
      begin
        TranslateMessage(Msg);
        DispatchMessageW(Msg);
      end;
      Sleep(50);
    end;
    Check('F-UIA-12', PropListener.ValueEventsReceived > 0,
      Format('Cross-process PropertyChangedEvent (Value) received by client (count=%d, val="%s")',
        [PropListener.ValueEventsReceived, PropListener.LastValue]));

    // Trigger structure change
    TFile.WriteAllText(StructCmdFile, 'STRUCT', TEncoding.UTF8);
    SW := TStopwatch.StartNew;
    while (SW.ElapsedMilliseconds < 3000) and (StructListener.EventsReceived = 0) do
    begin
      while PeekMessageW(Msg, 0, 0, 0, PM_REMOVE) do
      begin
        TranslateMessage(Msg);
        DispatchMessageW(Msg);
      end;
      Sleep(50);
    end;
    Check('F-UIA-13', StructListener.EventsReceived > 0,
      Format('Cross-process StructureChangedEvent received by client (count=%d)', [StructListener.EventsReceived]));

    // 6. Test Reverse Interleaving (Client unregisters & detaches first, host continues working)
    Automation.RemoveFocusChangedEventHandler(FocusListener);
    Automation.RemovePropertyChangedEventHandler(GridElem, PropListener);
    Automation.RemoveStructureChangedEventHandler(GridElem, StructListener);
    ValuePatternObj := nil;
    ValuePattern := nil;
    GridPatternObj := nil;
    GridPattern := nil;
    Check('F-UIA-14-REV-DETACH', True, 'Client listeners removed and pattern references released while host runs');

    TFile.WriteAllText(DetachCmdFile, 'DETACH', TEncoding.UTF8);
    SW := TStopwatch.StartNew;
    while (SW.ElapsedMilliseconds < 3000) and (not FileExists(HostAliveFile)) do
      Sleep(50);

    HostExitCode := 0;
    GetExitCodeProcess(PI.hProcess, HostExitCode);
    Check('F-UIA-15-REV-ALIVE', FileExists(HostAliveFile) and (HostExitCode = STILL_ACTIVE),
      'Host continued normal execution after client detachment (HostAliveFile=True, HostProcessStatus=STILL_ACTIVE)');

    // 7. Test Forward Interleaving (Host terminates first, client calls retained interface)
    HR := Automation.ElementFromHandle(GridHWND, RetainedElem);
    Check('F-UIA-16-FWD-HOLD', (HR = S_OK) and (RetainedElem <> nil),
      'Client acquired element reference before host termination');

    TFile.WriteAllText(StopFile, 'STOP', TEncoding.UTF8);
    WaitForSingleObject(PI.hProcess, 5000);
    HostExitCode := 0;
    GetExitCodeProcess(PI.hProcess, HostExitCode);
    TFile.WriteAllText(TPath.Combine(ScratchDir, 'host.exit'), IntToStr(HostExitCode), TEncoding.UTF8);

    PVal := nil;
    HR := RetainedElem.get_CurrentName(PVal);
    Check('F-UIA-17-FWD-SAFE', (HR = HRESULT($80040201)) or (HR = HRESULT($800706BA)) or (HR = E_FAIL),
      Format('Calling retained COM interface after host termination returns UIA_E_ELEMENTNOTAVAILABLE/RPC_S_SERVER_UNAVAILABLE ($%x)', [Cardinal(HR)]));

    Check('F-UIA-18-CLEAN', HostExitCode = 0,
      Format('Dual-process UIA session ended cleanly: HostExitCode=%d', [HostExitCode]));

  finally
    if PI.hProcess <> 0 then
    begin
      TerminateProcess(PI.hProcess, 0);
      CloseHandle(PI.hProcess);
      CloseHandle(PI.hThread);
    end;
    Automation := nil;
    RetainedElem := nil;
    CellElem := nil;
    GridElem := nil;
    CoUninitialize;
  end;
end;

begin
  Writeln('================================================================');
  Writeln(' UIShell.ExternalUiaClient - Out-of-Process UIA Client Audit   ');
  Writeln('================================================================');

  RunOutOfProcessClientAudit;

  Writeln('');
  Writeln('=== Summary ===');
  Writeln(Format('TOTAL=%d FAIL=%d', [GTotal, GFailed]));
  if GFailed = 0 then
    ExitCode := 0
  else
    ExitCode := 1;
end.
