program DeepFlow;

uses
  System.StartUpCopy,
  FMX.Forms,
  DeepFlow.Engine in 'Source\Core\DeepFlow.Engine.pas',
  DeepBase.VCL.HB.SystemAppearance,
  DeepFlow.Skill.Client in 'Source\AI\DeepFlow.Skill.Client.pas';

{$R *.res}

begin
  Application.Initialize;
  Application.CreateForm(TForm, Form); // Note: Actual Form class needs to be defined if UI is added
    THbSystemAppearance.MarkHostRunning;
Application.Run;
end.
