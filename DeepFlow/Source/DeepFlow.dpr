program DeepFlow;

uses
  System.StartUpCopy,
  FMX.Forms,
  DeepFlow.Engine in 'Core\DeepFlow.Engine.pas',
  DeepFlow.Skill.Client in 'AI\DeepFlow.Skill.Client.pas';

{$R *.res}

var
  Form: TForm;

begin
  Application.Initialize;
  Application.CreateForm(TForm, Form); // Note: Actual Form class needs to be defined if UI is added
  Application.Run;
end.
