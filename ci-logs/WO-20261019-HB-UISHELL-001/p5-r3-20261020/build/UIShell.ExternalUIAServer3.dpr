program UIShellExternalUIAServer3;
{$APPTYPE CONSOLE}
uses Winapi.Windows,Winapi.Messages,Winapi.Imm,System.SysUtils,System.Classes,System.IOUtils,System.Diagnostics,
 Vcl.Forms,Vcl.Controls,DeepBase.HB.Core,DeepBase.VCL.HB.Theme,DeepBase.VCL.HB.Grid;
type TNoActivateForm=class(TForm) protected procedure CreateParams(var P:TCreateParams);override;end;
procedure TNoActivateForm.CreateParams(var P:TCreateParams);
begin inherited;P.ExStyle:=P.ExStyle or WS_EX_NOACTIVATE or WS_EX_TOOLWINDOW;end;
function ImmDisableTextFrameService(idThread: DWORD): BOOL; stdcall; external 'imm32.dll' name 'ImmDisableTextFrameService';
function ImmDisableIME(idThread: DWORD): BOOL; stdcall; external 'imm32.dll' name 'ImmDisableIME';
var F:TNoActivateForm;G:THbDataGrid;SW:TStopwatch;D:string;
begin
 Application.Initialize;Application.ShowMainForm:=False;THbTheme.Initialize;D:=ParamStr(1);
 Writeln('ImmDisableIME=',ImmDisableIME(0),' ImmDisableTSF=',ImmDisableTextFrameService(GetCurrentThreadId));Flush(Output);
 F:=TNoActivateForm.CreateNew(nil);
 try
  F.Caption:='HB UIA independent audit';F.SetBounds(36,36,420,200);
  G:=THbDataGrid.Create(F);G.Parent:=F;G.Align:=alClient;G.AddColumn('name','Name',200);G.RowCount:=3;
  F.Show;ShowWindow(F.Handle,SW_SHOWNOACTIVATE);
  Application.ProcessMessages;
  TFile.WriteAllText(TPath.Combine(D,'uia-grid-hwnd.txt'),UIntToStr(G.Handle),TEncoding.UTF8);
  Writeln('READY Showing=',BoolToStr(G.Showing,True),' Handle=',G.Handle);Flush(Output);
  SW:=TStopwatch.StartNew;
  while (SW.ElapsedMilliseconds<20000) and not TFile.Exists(TPath.Combine(D,'uia-stop.txt')) do begin Application.ProcessMessages;Sleep(10);end;
 finally Writeln('ENTER_FORM_FREE');Flush(Output);F.Free;Writeln('FORM_FREED');Flush(Output);end;
end.
