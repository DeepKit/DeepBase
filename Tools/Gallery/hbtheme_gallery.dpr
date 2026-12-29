program hbtheme_gallery;

uses
  Winapi.Windows,
  Vcl.Forms,
  Gallery.SampleBuilders in 'Gallery.SampleBuilders.pas',
  Gallery.MainForm in 'Gallery.MainForm.pas' {GalleryMainForm},
  DeepBase.VCL.HB.Theme in '..\..\VCL\DeepBase.VCL.HB.Theme.pas',
  DeepBase.VCL.HB.Palettes in '..\..\VCL\DeepBase.VCL.HB.Palettes.pas',
  DeepBase.VCL.HB.Controls.Base in '..\..\VCL\DeepBase.VCL.HB.Controls.Base.pas',
  DeepBase.VCL.HB.Controls in '..\..\VCL\DeepBase.VCL.HB.Controls.pas',
  DeepBase.VCL.HB.Cards in '..\..\VCL\DeepBase.VCL.HB.Cards.pas',
  DeepBase.VCL.HB.Inputs in '..\..\VCL\DeepBase.VCL.HB.Inputs.pas',
  DeepBase.VCL.HB.Text in '..\..\VCL\DeepBase.VCL.HB.Text.pas',
  DeepBase.VCL.HB.Status in '..\..\VCL\DeepBase.VCL.HB.Status.pas',
  DeepBase.VCL.HB.Glass in '..\..\VCL\DeepBase.VCL.HB.Glass.pas',
  DeepBase.VCL.HB.NavTree in '..\..\VCL\DeepBase.VCL.HB.NavTree.pas',
  DeepBase.VCL.HB.PageControl in '..\..\VCL\DeepBase.VCL.HB.PageControl.pas',
  DeepBase.VCL.HB.SectionHost in '..\..\VCL\DeepBase.VCL.HB.SectionHost.pas',
  DeepBase.VCL.HB.Splitter in '..\..\VCL\DeepBase.VCL.HB.Splitter.pas',
  DeepBase.VCL.HB.VirtualList.Painter in '..\..\VCL\DeepBase.VCL.HB.VirtualList.Painter.pas',
  DeepBase.VCL.HB.VirtualList in '..\..\VCL\DeepBase.VCL.HB.VirtualList.pas',
  DeepBase.VCL.HB.Grid in '..\..\VCL\DeepBase.VCL.HB.Grid.pas',
  DeepBase.VCL.HB.Waterfall.State in '..\..\VCL\DeepBase.VCL.HB.Waterfall.State.pas',
  DeepBase.VCL.HB.Waterfall in '..\..\VCL\DeepBase.VCL.HB.Waterfall.pas',
  DeepBase.VCL.HB.Dialogs in '..\..\VCL\DeepBase.VCL.HB.Dialogs.pas',
  DeepBase.VCL.HB.Choice in '..\..\VCL\DeepBase.VCL.HB.Choice.pas',
  DeepBase.VCL.HB.CommandPalette in '..\..\VCL\DeepBase.VCL.HB.CommandPalette.pas',
  DeepBase.VCL.HB.Gate in '..\..\VCL\DeepBase.VCL.HB.Gate.pas',
  DeepBase.VCL.HB.AI in '..\..\VCL\DeepBase.VCL.HB.AI.pas',
  DeepBase.VCL.HB.Terminal in '..\..\VCL\DeepBase.VCL.HB.Terminal.pas',
  DeepBase.VCL.HB.Voice in '..\..\VCL\DeepBase.VCL.HB.Voice.pas',
  DeepBase.VCL.HB.WebViewHost in '..\..\VCL\DeepBase.VCL.HB.WebViewHost.pas',
  DeepBase.VCL.HB.StatusStrip in '..\..\VCL\DeepBase.VCL.HB.StatusStrip.pas',
  DeepBase.VCL.HB.Breadcrumb in '..\..\VCL\DeepBase.VCL.HB.Breadcrumb.pas',
  DeepBase.VCL.HB.Drawer in '..\..\VCL\DeepBase.VCL.HB.Drawer.pas',
  DeepBase.VCL.HB.WorkspacePreset in '..\..\VCL\DeepBase.VCL.HB.WorkspacePreset.pas',
  DeepBase.VCL.HB.Menu in '..\..\VCL\DeepBase.VCL.HB.Menu.pas',
  DeepBase.VCL.HB.Timeline in '..\..\VCL\DeepBase.VCL.HB.Timeline.pas',
  DeepBase.VCL.HB.ResponsiveHost in '..\..\VCL\DeepBase.VCL.HB.ResponsiveHost.pas',
  DeepBase.VCL.HB.Filmstrip in '..\..\VCL\DeepBase.VCL.HB.Filmstrip.pas',
  DeepBase.VCL.HB.Splash.Painter in '..\..\VCL\DeepBase.VCL.HB.Splash.Painter.pas',
  DeepBase.VCL.HB.Floating in '..\..\VCL\DeepBase.VCL.HB.Floating.pas';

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
  Application.CreateForm(TGalleryMainForm, GalleryMainForm);
  Application.Run;
end.
