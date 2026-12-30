program hbtheme_fmx_gallery;

uses
  System.StartUpCopy,
  FMX.Forms,
  Gallery.FMXMainForm in 'Gallery.FMXMainForm.pas' {FMXGalleryMainForm},
  DeepBase.HB.Core in '..\..\Core\DeepBase.HB.Core.pas',
  DeepBase.HB.Palettes in '..\..\Core\DeepBase.HB.Palettes.pas',
  DeepBase.FMX.HB.Theme in '..\..\FMX\DeepBase.FMX.HB.Theme.pas',
  DeepBase.FMX.HB.Palettes in '..\..\FMX\DeepBase.FMX.HB.Palettes.pas',
  DeepBase.FMX.HB.Controls in '..\..\FMX\DeepBase.FMX.HB.Controls.pas',
  DeepBase.FMX.HB.Cards in '..\..\FMX\DeepBase.FMX.HB.Cards.pas',
  DeepBase.FMX.HB.Choice in '..\..\FMX\DeepBase.FMX.HB.Choice.pas',
  DeepBase.FMX.HB.StatusStrip in '..\..\FMX\DeepBase.FMX.HB.StatusStrip.pas',
  DeepBase.FMX.HB.Breadcrumb in '..\..\FMX\DeepBase.FMX.HB.Breadcrumb.pas',
  DeepBase.FMX.HB.DiffBasket in '..\..\FMX\DeepBase.FMX.HB.DiffBasket.pas',
  DeepBase.FMX.HB.CommitmentGate in '..\..\FMX\DeepBase.FMX.HB.CommitmentGate.pas',
  DeepBase.FMX.HB.SectionHost in '..\..\FMX\DeepBase.FMX.HB.SectionHost.pas',
  DeepBase.FMX.HB.Waterfall in '..\..\FMX\DeepBase.FMX.HB.Waterfall.pas',
  DeepBase.FMX.HB.GuidedFlow in '..\..\FMX\DeepBase.FMX.HB.GuidedFlow.pas';

begin
  Application.Initialize;
  Application.CreateForm(TFMXGalleryMainForm, FMXGalleryMainForm);
  Application.Run;
end.
