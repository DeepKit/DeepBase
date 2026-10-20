program UIShellP1Audit;
{$APPTYPE CONSOLE}
uses Winapi.Windows, System.SysUtils, System.IOUtils, System.Classes,System.SyncObjs,
  DeepBase.HB.State.Storage, DeepBase.HB.Command.Router,
  DeepBase.Persistence.HB.DisplayState.FileJson;
var Total, Failed:Integer; BaseDir:string;
procedure Check(const Id:string;Ok:Boolean;const Detail:string);
begin
  Inc(Total);if not Ok then Inc(Failed);
  if Ok then Write('[PASS] ') else Write('[FAIL] ');
  Writeln(Id,' | ',Detail);
end;
procedure StateCases;
var A,B:THbDisplayStateManager; D,F,V,Text:string;Ok:Boolean;
begin
  D:=TPath.Combine(BaseDir,'state');ForceDirectories(D);
  A:=THbDisplayStateManager.Create('App','User',D);
  B:=THbDisplayStateManager.Create('App','User',D);
  try
    A.RegisterField(THbStateFieldDef.Create('width',ftInteger,'120'));
    B.RegisterField(THbStateFieldDef.Create('width',ftInteger,'120'));
    A.SetValue('s','c','width','123');A.Flush;
    F:=TPath.Combine(D,'state_App_User.json');
    Text:=TFile.ReadAllText(F,TEncoding.UTF8);
    Text:=StringReplace(Text,'"schema_version":1','"schema_version":999',[]);
    TFile.WriteAllText(F,Text,TEncoding.UTF8);
    A.SetValue('s','c','width','456');Ok:=A.Flush;
    V:=TFile.ReadAllText(F,TEncoding.UTF8);
    Check('U01',(not Ok) and (V=Text),'future schema write refused without overwriting: Flush='+BoolToStr(Ok,True));
    A.ResetAllDefaults;
    A.SetValue('s','c','width','123');A.Flush;
    Text:=TFile.ReadAllText(F,TEncoding.UTF8);
    Text:=StringReplace(Text,'"field":"width"','"field":"arbitrary_secret"',[]);
    Text:=StringReplace(Text,'"value":"123"','"value":"SYNTHETIC_PRIVATE_NOTE"',[]);
    TFile.WriteAllText(F,Text,TEncoding.UTF8);
    B.ReloadFromDisk;Ok:=B.GetValue('s','c','arbitrary_secret',V);
    Check('U02',not Ok,'disk hydration enforces whitelist; loaded='+BoolToStr(Ok,True)+' value='+V);
    A.ResetAllDefaults;A.SetValue('s','c','width','111');A.Flush;
    B.ReloadFromDisk;A.ResetAllDefaults;B.Flush;
    A.ReloadFromDisk;Ok:=A.GetValue('s','c','width',V);
    Check('U03',not Ok,'reset epoch prevents stale process resurrection; resurrected='+BoolToStr(Ok,True));
    A.ResetAllDefaults;A.SetValue('s','c','width','111');A.Flush;
    Text:=TFile.ReadAllText(F,TEncoding.UTF8);
    SetFileAttributes(PChar(F),FILE_ATTRIBUTE_READONLY);
    try
      A.SetValue('s','c','width','999');Ok:=A.Flush;
      V:=TFile.ReadAllText(F,TEncoding.UTF8);
      Check('U09',(not Ok) and (V=Text),'failed publication must not acknowledge commit; Flush='+BoolToStr(Ok,True)+' oldFilePreserved='+BoolToStr(V=Text,True));
    finally SetFileAttributes(PChar(F),FILE_ATTRIBUTE_NORMAL);end;
    A.ResetAllDefaults;A.SetValue('a::b','c','width','111');A.SetValue('a','b::c','width','222');
    A.GetValue('a::b','c','width',V);
    Check('U04',V='111','distinct surface/control tuple must not alias; first='+V);
  finally A.Free;B.Free;end;
  D:=TPath.Combine(BaseDir,'scope');ForceDirectories(D);
  A:=THbDisplayStateManager.Create('App','acct:a',D);
  B:=THbDisplayStateManager.Create('App','acct/a',D);
  try
    A.RegisterField(THbStateFieldDef.Create('width',ftInteger,'120'));
    B.RegisterField(THbStateFieldDef.Create('width',ftInteger,'120'));
    A.SetValue('s','c','width','123');A.Flush;
    B.ReloadFromDisk;Ok:=B.GetValue('s','c','width',V);
    Check('U05',not Ok,'sanitizing account IDs must not merge account stores; other account loaded='+BoolToStr(Ok,True));
  finally A.Free;B.Free;end;
end;
procedure RouterCases;
var R:THbCommandRouter; N:Integer; Delivered:Boolean;
    Worker:TThread;Entered,Done:TEvent;CallbackObserved:Boolean;
begin
  R:=THbCommandRouter.Create;N:=0;
  try
    R.RegisterCommand('cut','Cut','Edit','Ctrl+X',cpApplication,'',nil,procedure begin Inc(N);end);
    Delivered:=R.DispatchShortcut('Ctrl+X','editing',False,True);
    Check('U06',(not Delivered) and (N=0),'focused editor owns Ctrl+X before application; executed='+IntToStr(N));
    R.ClearCommands;N:=0;
    R.RegisterCommand('save','Save','Edit','F5',cpSurface,'A',nil,procedure begin Inc(N);end);
    Delivered:=R.ExecuteCommand('save');
    Writeln('[OBSERVE] U07 | direct execution has no active-scope input; executed=',N,'; adapter context contract needs verification');
    R.ClearCommands;N:=0;
    R.RegisterCommand('same','First','Edit','F5',cpSurface,'A',nil,procedure begin Inc(N);end);
    R.RegisterCommand('same','Moved','Edit','F6',cpSurface,'B',nil,procedure begin Inc(N);end);
    Delivered:=R.DispatchShortcut('F5','A',False,False);
    Check('U08',(not Delivered) and (N=0),'re-register removes old shortcut/scope mapping; oldShortcutExecuted='+IntToStr(N));
    R.ClearCommands;Entered:=TEvent.Create(nil,True,False,'');Done:=TEvent.Create(nil,True,False,'');
    Worker:=TThread.CreateAnonymousThread(procedure begin Entered.SetEvent;R.CommandExists('callback');Done.SetEvent;end);
    Worker.FreeOnTerminate:=False;CallbackObserved:=False;
    try
      R.RegisterCommand('callback','Callback','Edit','F8',cpApplication,'',nil,
        procedure begin Worker.Start;if Entered.WaitFor(1000)=wrSignaled then CallbackObserved:=Done.WaitFor(300)=wrSignaled;end);
      R.DispatchShortcut('F8','',False,False);Worker.WaitFor;
      Check('U10',CallbackObserved,'external command callback permits service read from another thread; completedDuringCallback='+BoolToStr(CallbackObserved,True));
    finally Worker.Free;Entered.Free;Done.Free;end;
  finally R.Free;end;
end;
begin
  BaseDir:=TPath.Combine(ExtractFilePath(ParamStr(0)),'audit-'+TGuid.NewGuid.ToString);
  StateCases;RouterCases;
  Writeln('TOTAL=',Total,' FAIL=',Failed);ExitCode:=Failed;
end.
