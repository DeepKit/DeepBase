program HB.UIShellGallery;

uses
  Winapi.Windows,
  Vcl.Forms,
  DeepBase.Persistence.HB.DisplayState.FileJson,
  HB.UIShellGallery.MainForm in 'HB.UIShellGallery.MainForm.pas';

{ *.res}

procedure EnablePerMonitorV2Dpi;
type
  TSetProcessDpiAwarenessContext = function(Value: THandle): BOOL; stdcall;
var
  LUser32: HMODULE;
  LProc: TSetProcessDpiAwarenessContext;
begin
  LUser32 := GetModuleHandle('user32.dll');
  if LUser32 <> 0 then
  begin
    @LProc := GetProcAddress(LUser32, 'SetProcessDpiAwarenessContext');
    if Assigned(LProc) then
      LProc(THandle(-4)); // DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2
  end;
end;

begin
  EnablePerMonitorV2Dpi;
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(THbUIShellGalleryForm, HbUIShellGalleryForm);
  Application.Run;
end.
