program UIShellR1BoundaryAudit;
{$APPTYPE CONSOLE}
uses Winapi.Windows,System.SysUtils,System.Classes,System.IOUtils,System.SyncObjs,
  DeepBase.HB.State.Storage,DeepBase.HB.Command.Router,
  DeepBase.Persistence.HB.DisplayState.FileJson;
var Total,Failed:Integer;RootDir:string;
procedure Check(const Id:string;Ok:Boolean;const Detail:string);
begin
 Inc(Total);if not Ok then Inc(Failed);
 if Ok then Write('[PASS] ') else Write('[FAIL] ');
 Writeln(Id,' | ',Detail);
end;
procedure RegisterWidth(M:THbDisplayStateManager);
begin M.RegisterField(THbStateFieldDef.Create('width',ftInteger,'120'));end;
procedure DirtyReset;
var A,B:THbDisplayStateManager;D,V:string;Found:Boolean;
begin
 D:=TPath.Combine(RootDir,'dirty-reset');A:=THbDisplayStateManager.Create('App','User',D);B:=THbDisplayStateManager.Create('App','User',D);
 try
  RegisterWidth(A);RegisterWidth(B);A.SetValue('s','c','width','111');A.Flush;
  B.ReloadFromDisk;B.SetValue('s','c','width','222');A.ResetAllDefaults;B.Flush;
  A.ReloadFromDisk;Found:=A.GetValue('s','c','width',V);
  Check('N01',not Found,'pre-reset dirty queue cannot resurrect state; resurrected='+BoolToStr(Found,True)+' value='+V);
 finally A.Free;B.Free;end;
end;
procedure CanExecuteLock;
var R:THbCommandRouter;Worker:TThread;Entered,Done:TEvent;Observed:Boolean;
begin
 R:=THbCommandRouter.Create;Entered:=TEvent.Create(nil,True,False,'');Done:=TEvent.Create(nil,True,False,'');Observed:=False;
 Worker:=TThread.CreateAnonymousThread(procedure begin Entered.SetEvent;R.CommandExists('callback');Done.SetEvent;end);Worker.FreeOnTerminate:=False;
 try
  R.RegisterCommand('callback','Callback','Edit','F8',cpApplication,'',
   function:Boolean
   begin Worker.Start;if Entered.WaitFor(1000)=wrSignaled then Observed:=Done.WaitFor(300)=wrSignaled;Result:=True;end,
   procedure begin end);
  R.DispatchShortcut('F8','',False,False);Worker.WaitFor;
  Check('N02',Observed,'CanExecute callback must run without router lock; readCompleted='+BoolToStr(Observed,True));
 finally Worker.Free;Entered.Free;Done.Free;R.Free;end;
end;
procedure TupleIsolation;
var A,B:THbDisplayStateManager;D,V:string;Found:Boolean;
begin
 D:=TPath.Combine(RootDir,'tuple');A:=THbDisplayStateManager.Create('app_one','user',D);B:=THbDisplayStateManager.Create('app','one_user',D);
 try RegisterWidth(A);RegisterWidth(B);A.SetValue('s','c','width','123');A.Flush;
  B.ReloadFromDisk;Found:=B.GetValue('s','c','width',V);
  Check('N04',not Found,'application/user tuple must not alias file; unrelatedStoreLoaded='+BoolToStr(Found,True));
 finally A.Free;B.Free;end;
end;
procedure RegistrationAtomicity;
var R:THbCommandRouter;Count:Integer;Rejected,Delivered:Boolean;
begin
 R:=THbCommandRouter.Create;Count:=0;Rejected:=False;
 try
  R.RegisterCommand('one','One','Edit','F5',cpSurface,'A',nil,procedure begin Inc(Count);end);
  R.RegisterCommand('two','Two','Edit','F6',cpSurface,'A',nil,procedure begin end);
  try R.RegisterCommand('one','Changed','Edit','F6',cpSurface,'A',nil,procedure begin Inc(Count);end);
  except on E:EHbCommandConflictException do Rejected:=True;end;
  Delivered:=R.DispatchShortcut('F5','A',False,False);
  Check('N05',Rejected and Delivered and (Count=1),'rejected replacement preserves original mapping; rejected='+BoolToStr(Rejected,True)+' originalDelivered='+BoolToStr(Delivered,True));
 finally R.Free;end;
end;
procedure HoldLockChild;
var H,Ready,ReleaseEvent:THandle;O:TOverlapped;
begin
 H:=CreateFile(PChar(ParamStr(2)),GENERIC_READ or GENERIC_WRITE,FILE_SHARE_READ or FILE_SHARE_WRITE,nil,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,0);
 if H=INVALID_HANDLE_VALUE then Halt(21);
 FillChar(O,SizeOf(O),0);
 if not LockFileEx(H,LOCKFILE_EXCLUSIVE_LOCK or LOCKFILE_FAIL_IMMEDIATELY,0,1,0,O) then Halt(22);
 Ready:=OpenEvent(EVENT_MODIFY_STATE,False,PChar(ParamStr(3)));ReleaseEvent:=OpenEvent(SYNCHRONIZE,False,PChar(ParamStr(4)));
 if (Ready=0) or (ReleaseEvent=0) then Halt(23);
 SetEvent(Ready);if WaitForSingleObject(ReleaseEvent,5000)<>WAIT_OBJECT_0 then Halt(24);
 UnlockFileEx(H,0,1,0,O);CloseHandle(H);CloseHandle(Ready);CloseHandle(ReleaseEvent);Halt(0);
end;
procedure ResetUnderOtherProcessLock;
var M:THbDisplayStateManager;D,F,ReadyName,ReleaseName,Cmd,Desktop:string;
 Ready,ReleaseEvent:TEvent;SI:TStartupInfo;PI:TProcessInformation;Started,Seen:Boolean;ChildExit:Cardinal;
begin
 D:=TPath.Combine(RootDir,'lock-timeout');M:=THbDisplayStateManager.Create('App','User',D);M.LockTimeoutMs:=40;
 ReadyName:='Local\HB_AUDIT_READY_'+TGuid.NewGuid.ToString;ReleaseName:='Local\HB_AUDIT_RELEASE_'+TGuid.NewGuid.ToString;
 Ready:=TEvent.Create(nil,True,False,ReadyName);ReleaseEvent:=TEvent.Create(nil,True,False,ReleaseName);Started:=False;
 try
  RegisterWidth(M);M.SetValue('s','c','width','123');M.Flush;F:=TPath.Combine(D,'state_App_User.json');
  FillChar(SI,SizeOf(SI),0);SI.cb:=SizeOf(SI);SI.dwFlags:=STARTF_USESHOWWINDOW;SI.wShowWindow:=SW_HIDE;Desktop:='winsta0\default';SI.lpDesktop:=PChar(Desktop);
  Cmd:='"'+ParamStr(0)+'" hold-lock "'+F+'.lock" "'+ReadyName+'" "'+ReleaseName+'"';UniqueString(Cmd);
  Started:=CreateProcess(nil,PChar(Cmd),nil,nil,False,CREATE_NO_WINDOW,nil,nil,SI,PI);
  if not Started then raise Exception.CreateFmt('child launch error %d',[GetLastError]);
  Seen:=Ready.WaitFor(2000)=wrSignaled;
  if Seen then M.ResetAllDefaults;
  Check('N03',Seen and FileExists(F),'Reset lock timeout must preserve file owned by another process; lockReady='+BoolToStr(Seen,True)+' stateExists='+BoolToStr(FileExists(F),True));
 finally
  ReleaseEvent.SetEvent;
  if Started then begin WaitForSingleObject(PI.hProcess,2000);GetExitCodeProcess(PI.hProcess,ChildExit);Writeln('[CHILD] exit=',ChildExit);CloseHandle(PI.hThread);CloseHandle(PI.hProcess);end;
  Ready.Free;ReleaseEvent.Free;M.Free;
 end;
end;
begin
 if ParamStr(1)='hold-lock' then HoldLockChild;
 RootDir:=TPath.Combine(ExtractFilePath(ParamStr(0)),'boundary-'+TGuid.NewGuid.ToString);
 DirtyReset;CanExecuteLock;TupleIsolation;RegistrationAtomicity;ResetUnderOtherProcessLock;
 Writeln('TOTAL=',Total,' FAIL=',Failed);ExitCode:=Failed;
end.
