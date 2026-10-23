{ ============================================================================
  UIShell.UiaHost - Out-of-Process UI Automation Host Window
  Hosts THbDataGrid in a dedicated OS process for external UIA client testing.
  Responds to command files to trigger focus, property, structure changes,
  and handles post-client-detachment continuous execution.
  ============================================================================ }
program UIShellUiaHost;

{$APPTYPE CONSOLE}

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.UIAutomation,
  System.SysUtils,
  System.Variants,
  System.Classes,
  System.IOUtils,
  System.Diagnostics,
  Vcl.Forms,
  Vcl.Controls,
  DeepBase.HB.Core,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Grid;

function UiaRaiseStructureChangedEventRaw(pProvider: IRawElementProviderSimple;
  structureChangeType: StructureChangeType; pRuntimeId: PInteger; cRuntimeIdLen: Integer): HRESULT;
  stdcall; external 'UIAutomationCore.dll' name 'UiaRaiseStructureChangedEvent';

type
  THbDataGridAccess = class(THbDataGrid);

var
  F: TForm;
  Grid: THbDataGrid;
  GridProvider: IRawElementProviderSimple;
  ScratchDir, RunId: string;
  HwndFile, StopFile, FocusCmdFile, ValueCmdFile, StructCmdFile, ReadyFile, DetachCmdFile: string;
  SW: TStopwatch;
  I: Integer;
begin
  Application.Initialize;
  Application.ShowMainForm := False;
  THbTheme.Initialize;

  ScratchDir := ParamStr(1);
  if ScratchDir = '' then
    ScratchDir := TPath.Combine(ExtractFilePath(ParamStr(0)), 'uia-scratch');
  ForceDirectories(ScratchDir);

  RunId := ParamStr(2);
  if RunId = '' then
    RunId := TGUID.NewGuid.ToString;

  HwndFile := TPath.Combine(ScratchDir, 'uia-host-hwnd.txt');
  ReadyFile := TPath.Combine(ScratchDir, 'uia-host-ready.txt');
  StopFile := TPath.Combine(ScratchDir, 'uia-stop.txt');
  FocusCmdFile := TPath.Combine(ScratchDir, 'cmd-focus.txt');
  ValueCmdFile := TPath.Combine(ScratchDir, 'cmd-value.txt');
  StructCmdFile := TPath.Combine(ScratchDir, 'cmd-struct.txt');
  DetachCmdFile := TPath.Combine(ScratchDir, 'cmd-client-detached.txt');

  DeleteFile(PChar(StopFile));
  DeleteFile(PChar(FocusCmdFile));
  DeleteFile(PChar(ValueCmdFile));
  DeleteFile(PChar(StructCmdFile));
  DeleteFile(PChar(DetachCmdFile));

  Writeln('=== UIShell.UiaHost Starting ===');
  Writeln('RunID: ', RunId);
  Writeln('PID: ', GetCurrentProcessId);
  Writeln('Scratch: ', ScratchDir);
  Flush(Output);

  TFile.WriteAllText(TPath.Combine(ScratchDir, 'host.pid'), IntToStr(GetCurrentProcessId), TEncoding.UTF8);
  TFile.WriteAllText(TPath.Combine(ScratchDir, 'host.runid'), RunId, TEncoding.UTF8);

  F := TForm.CreateNew(nil);
  try
    F.Caption := 'HB UIA Independent Host';
    F.SetBounds(50, 50, 500, 300);

    Grid := THbDataGrid.Create(F);
    Grid.Parent := F;
    Grid.Align := alClient;
    Grid.AddColumn('col_id', 'Product ID', 100);
    Grid.AddColumn('col_name', 'Product Name', 200);
    Grid.AddColumn('col_status', 'Status', 100);
    Grid.RowCount := 10;

    for I := 0 to 9 do
    begin
      THbDataGridAccess(Grid).SetCellText(I, 0, Format('ID-%04d', [I + 1]));
      THbDataGridAccess(Grid).SetCellText(I, 1, Format('Product Name #%d', [I + 1]));
      THbDataGridAccess(Grid).SetCellText(I, 2, 'Active');
    end;

    Supports(Grid.CreateGridProvider, IRawElementProviderSimple, GridProvider);

    F.Show;
    Application.ProcessMessages;

    TFile.WriteAllText(HwndFile, Format('%d:%d', [GetCurrentProcessId, Grid.Handle]), TEncoding.UTF8);
    TFile.WriteAllText(ReadyFile, 'READY', TEncoding.UTF8);
    Writeln('READY: HWND=', Grid.Handle, ' Showing=', Grid.Showing);
    Flush(Output);

    SW := TStopwatch.StartNew;
    while (SW.ElapsedMilliseconds < 30000) and (not FileExists(StopFile)) do
    begin
      Application.ProcessMessages;

      // Handle focus command
      if FileExists(FocusCmdFile) then
      begin
        DeleteFile(PChar(FocusCmdFile));
        SetForegroundWindow(F.Handle);
        Winapi.Windows.SetFocus(Grid.Handle);
        Grid.SelectRow(3);
        Grid.SelectedCol := 1;
        Grid.SetFocus;
        var ForeWnd := GetForegroundWindow;
        var FocusWnd := GetFocus;
        Writeln(Format('HOST FOCUS DIAG: ForeHWND=%x (F.HWND=%x), FocusHWND=%x (Grid.HWND=%x)',
          [ForeWnd, F.Handle, FocusWnd, Grid.Handle]));
        if GridProvider <> nil then
        begin
          var VOld: OleVariant := VarAsType(False, varBoolean);
          var VNew: OleVariant := VarAsType(True, varBoolean);
          UiaRaiseAutomationPropertyChangedEvent(GridProvider, UIA_HasKeyboardFocusPropertyId, VOld, VNew);
          var HR_Focus := UiaRaiseAutomationEvent(GridProvider, UIA_AutomationFocusChangedEventId);
          Writeln('ACTION: Focus changed to (3, 1), HR=', IntToHex(HR_Focus, 8));
        end;
        Flush(Output);
      end;

      // Handle value command
      if FileExists(ValueCmdFile) then
      begin
        DeleteFile(PChar(ValueCmdFile));
        THbDataGridAccess(Grid).SetCellText(0, 1, 'UPDATED_FROM_HOST');
        if GridProvider <> nil then
        begin
          var HR_Prop := UiaRaiseAutomationPropertyChangedEvent(GridProvider, UIA_ValueValuePropertyId, 'Product Name #1', 'UPDATED_FROM_HOST');
          Writeln('ACTION: Value updated at (0, 1), HR=', IntToHex(HR_Prop, 8));
        end;
        Flush(Output);
      end;

      // Handle structure command
      if FileExists(StructCmdFile) then
      begin
        DeleteFile(PChar(StructCmdFile));
        Grid.RowCount := Grid.RowCount + 1;
        THbDataGridAccess(Grid).SetCellText(Grid.RowCount - 1, 0, Format('ID-%04d', [Grid.RowCount]));
        THbDataGridAccess(Grid).SetCellText(Grid.RowCount - 1, 1, 'Appended Item');
        THbDataGridAccess(Grid).SetCellText(Grid.RowCount - 1, 2, 'New');
        if GridProvider <> nil then
        begin
          var HR_Struct := UiaRaiseStructureChangedEventRaw(GridProvider, StructureChangeType_ChildrenInvalidated, nil, 0);
          Writeln('ACTION: Row count incremented to ', Grid.RowCount, ', HR=', IntToHex(HR_Struct, 8));
        end;
        Flush(Output);
      end;

      // Handle client-detached command (Reverse Interleaving verification)
      if FileExists(DetachCmdFile) then
      begin
        DeleteFile(PChar(DetachCmdFile));
        Grid.RowCount := Grid.RowCount + 1;
        THbDataGridAccess(Grid).SetCellText(Grid.RowCount - 1, 0, Format('ID-%04d', [Grid.RowCount]));
        THbDataGridAccess(Grid).SetCellText(Grid.RowCount - 1, 1, 'Post-Detach Item');
        THbDataGridAccess(Grid).SetCellText(Grid.RowCount - 1, 2, 'PostDetach');
        Writeln('HOST: Client detached; host continuing execution normally. RowCount=', Grid.RowCount);
        TFile.WriteAllText(TPath.Combine(ScratchDir, 'host-alive-after-client.txt'), 'ALIVE', TEncoding.UTF8);
        Flush(Output);
      end;

      Sleep(20);
    end;

    Writeln('EXITING: Stop signal received or timeout');
    Writeln('=== UIShell.UiaHost Finished ===');
    Flush(Output);
  finally
    GridProvider := nil;
    F.Free;
  end;
end.