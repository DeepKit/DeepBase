program HB.UIShellGallery;

uses
  Vcl.Forms,
  DeepBase.Persistence.HB.DisplayState.FileJson,
  HB.UIShellGallery.MainForm in 'HB.UIShellGallery.MainForm.pas';

{ *.res}

begin
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(THbUIShellGalleryForm, HbUIShellGalleryForm);
  Application.Run;
end.
