unit Test.DeepBase.Browser.CDP;

{ ============================================================================
  Test.DeepBase.Browser.CDP
  ---------------------------------------------------------------------------
  H9 fix: previously this 36-method class had zero coverage. Tests use a
  TFakeBrowserSession to verify that command-shape JSON is well formed and
  that Detach properly nulls the stored session.
  ============================================================================ }

interface

uses
  DUnitX.TestFramework,
  System.JSON,
  DeepBase.Browser.Types,
  DeepBase.Browser.CDP;

type
  [TestFixture]
  TCDPStrategyTests = class
  public
    [Test] procedure Test_Construct_Holds_Session;
    [Test] procedure Test_Detach_Clears_Session;
    [Test] procedure Test_Send_With_Nil_Session_Reports_Error;
    [Test] procedure Test_GetDocument_Sends_DOM_GetDocument;
    [Test] procedure Test_TypeText_Sends_Insert_Text;
    [Test] procedure Test_Subscribe_Then_HandleEvent_Dispatches;
    [Test] procedure Test_Unsubscribe_Stops_Dispatch;
    [Test] procedure Test_HandleResult_Routes_To_Pending_Callback;
    { #12: multi-listener route (IBrowserDevToolsEventListener) }
    [Test] procedure Test_AddListener_ReceivesEvent;
    [Test] procedure Test_MultipleListeners_AllReceive;
    [Test] procedure Test_OldSubscribe_StillWorks_AfterListenerAdded;
    [Test] procedure Test_RemoveListener_StopsReceiving;
    [Test] procedure Test_ListenerCallback_Remove_NoDeadlock;
  end;

  [TestFixture]
  TAutomationCDPLifecycleTests = class
  public
    [Test] procedure TestWaitForSelector_DetachDuringPoll_CancelsWorkerSilently;
    [Test] procedure TestWaitForSelector_DestroyDuringPoll_DoesNotCrash;
    [Test] procedure TestWaitForSelector_AlreadyDetached_ReturnsErrorImmediately;
    [Test] procedure TestWaitForSelector_StartThenImmediateDestroy_JoinsWithinTwoSeconds;
  end;

implementation

uses
  System.SysUtils,
  System.Diagnostics,
  System.Generics.Collections;

type
  TCallLog = record
    Method: string;
    Params: string;
  end;

  TFakeCDPSession = class(TInterfacedObject, IBrowserSession)
  public
    Calls: TList<TCallLog>;
    SessionId: TBrowserSessionId;
    constructor Create;
    destructor Destroy; override;
    function GetSessionId: TBrowserSessionId;
    function GetState: TBrowserSessionState;
    function GetCurrentUrl: string;
    function GetLastError: string;
    function Navigate(const AUrl: string; ATimeoutMs: Integer;
      out AError: string): Boolean;
    function ExecuteScript(const AScript: string;
      out AError: string): Boolean;
    function EvaluateScript(const AScript: string; ATimeoutMs: Integer;
      out AJsonResult, AError: string): Boolean;
    function CallDevToolsProtocol(const AMethod, AParams: string;
      ATimeoutMs: Integer; out AJsonResult, AError: string): Boolean;
    function CaptureScreenshot(out AImage: TBytes;
      out AError: string): Boolean;
    function IsReady: Boolean;
    function AsAutomationSession: IBrowserAutomationSession;
  end;

constructor TFakeCDPSession.Create;
begin
  Calls := TList<TCallLog>.Create;
  SessionId := 'fake-cdp';
end;

destructor TFakeCDPSession.Destroy;
begin
  Calls.Free;
  inherited;
end;

function TFakeCDPSession.GetSessionId: TBrowserSessionId;
begin
  Result := SessionId;
end;

function TFakeCDPSession.GetState: TBrowserSessionState;
begin
  Result := bssReady;
end;

function TFakeCDPSession.GetCurrentUrl: string;
begin
  Result := 'about:blank';
end;

function TFakeCDPSession.GetLastError: string;
begin
  Result := '';
end;

function TFakeCDPSession.Navigate(const AUrl: string;
  ATimeoutMs: Integer; out AError: string): Boolean;
begin
  AError := '';
  Result := True;
end;

function TFakeCDPSession.ExecuteScript(const AScript: string;
  out AError: string): Boolean;
begin
  AError := '';
  Result := True;
end;

function TFakeCDPSession.EvaluateScript(const AScript: string;
  ATimeoutMs: Integer; out AJsonResult, AError: string): Boolean;
begin
  AJsonResult := '';
  AError := '';
  Result := True;
end;

function TFakeCDPSession.CallDevToolsProtocol(
  const AMethod, AParams: string; ATimeoutMs: Integer;
  out AJsonResult, AError: string): Boolean;
var
  LCall: TCallLog;
begin
  LCall.Method := AMethod;
  LCall.Params := AParams;
  Calls.Add(LCall);
  AJsonResult := '{"ok":true}';
  AError := '';
  Result := True;
end;

function TFakeCDPSession.CaptureScreenshot(out AImage: TBytes;
  out AError: string): Boolean;
begin
  AImage := nil;
  AError := '';
  Result := True;
end;

function TFakeCDPSession.AsAutomationSession: IBrowserAutomationSession;
begin
  Result := nil;
end;

function TFakeCDPSession.IsReady: Boolean;
begin
  Result := True;
end;

type
  { #12: fake IBrowserDevToolsEventListener. Records every dispatched event so
    tests can assert receipt / multiplicity. Supports an optional
    OnReceived hook so the deadlock test can call RemoveDevToolsEventListener
    from inside its own callback. }
  TFakeDevToolsListener = class(TInterfacedObject, IBrowserDevToolsEventListener)
  public
    ReceivedMethods: TList<string>;
    ReceivedParams: TList<string>;
    OnReceived: TProc<string, string>;
    constructor Create;
    destructor Destroy; override;
    procedure OnDevToolsEvent(const AMethod, AParams: string);
  end;

constructor TFakeDevToolsListener.Create;
begin
  inherited Create;
  ReceivedMethods := TList<string>.Create;
  ReceivedParams := TList<string>.Create;
end;

destructor TFakeDevToolsListener.Destroy;
begin
  ReceivedMethods.Free;
  ReceivedParams.Free;
  inherited;
end;

procedure TFakeDevToolsListener.OnDevToolsEvent(
  const AMethod, AParams: string);
begin
  ReceivedMethods.Add(AMethod);
  ReceivedParams.Add(AParams);
  if Assigned(OnReceived) then
    OnReceived(AMethod, AParams);
end;

{ TCDPStrategyTests }

procedure TCDPStrategyTests.Test_Construct_Holds_Session;
var
  LFake: IBrowserSession;
  LCDP: TCDPStrategy;
begin
  LFake := TFakeCDPSession.Create;
  LCDP := TCDPStrategy.Create(LFake);
  try
    Assert.AreSame(LFake, LCDP.Session);
  finally
    LCDP.Free;
  end;
end;

procedure TCDPStrategyTests.Test_Detach_Clears_Session;
var
  LCDP: TCDPStrategy;
begin
  LCDP := TCDPStrategy.Create(TFakeCDPSession.Create);
  try
    LCDP.Detach;
    Assert.IsNull(LCDP.Session);
  finally
    LCDP.Free;
  end;
end;

procedure TCDPStrategyTests.Test_Send_With_Nil_Session_Reports_Error;
var
  LCDP: TCDPStrategy;
  LResult: string;
begin
  LCDP := TCDPStrategy.Create(nil);
  try
    LCDP.SendCommandSync('Anything', nil, LResult);
    // Should not crash; should produce no_session error JSON
    Assert.IsTrue(Pos('no_session', LResult) > 0,
      'Expected no_session error: ' + LResult);
  finally
    LCDP.Free;
  end;
end;

procedure TCDPStrategyTests.Test_GetDocument_Sends_DOM_GetDocument;
var
  LFake: TFakeCDPSession;
  LCDP: TCDPStrategy;
  LCallback: TCDPCallback;
  LCalled: Boolean;
begin
  LFake := TFakeCDPSession.Create;
  LCDP := TCDPStrategy.Create(LFake);
  try
    LCalled := False;
    LCallback :=
      procedure(ASuccess: Boolean; const AResult: string)
      begin
        LCalled := True;
      end;
    LCDP.GetDocument(LCallback);

    Assert.AreEqual<Integer>(1, LFake.Calls.Count);
    Assert.AreEqual<string>('DOM.getDocument', LFake.Calls[0].Method);
    Assert.IsTrue(LCalled, 'Callback should have fired');
  finally
    LCDP.Free;
  end;
end;

procedure TCDPStrategyTests.Test_TypeText_Sends_Insert_Text;
var
  LFake: TFakeCDPSession;
  LCDP: TCDPStrategy;
begin
  LFake := TFakeCDPSession.Create;
  LCDP := TCDPStrategy.Create(LFake);
  try
    LCDP.TypeText('hello world', nil);

    Assert.AreEqual<Integer>(1, LFake.Calls.Count);
    Assert.AreEqual<string>('Input.insertText', LFake.Calls[0].Method);
    Assert.IsTrue(Pos('"text":"hello world"', LFake.Calls[0].Params) > 0,
      'Params should carry the text payload: ' + LFake.Calls[0].Params);
  finally
    LCDP.Free;
  end;
end;

procedure TCDPStrategyTests.Test_Subscribe_Then_HandleEvent_Dispatches;
var
  LCDP: TCDPStrategy;
  LMethodSeen, LParamsSeen: string;
begin
  LCDP := TCDPStrategy.Create(TFakeCDPSession.Create);
  try
    LMethodSeen := '';
    LParamsSeen := '';
    LCDP.Subscribe('Network.requestWillBeSent',
      procedure(const AMethod, AParams: string)
      begin
        LMethodSeen := AMethod;
        LParamsSeen := AParams;
      end);

    LCDP.HandleDevToolsEvent('Network.requestWillBeSent',
      '{"requestId":"123"}');

    Assert.AreEqual<string>('Network.requestWillBeSent', LMethodSeen);
    Assert.AreEqual<string>('{"requestId":"123"}', LParamsSeen);
  finally
    LCDP.Free;
  end;
end;

procedure TCDPStrategyTests.Test_Unsubscribe_Stops_Dispatch;
var
  LCDP: TCDPStrategy;
  LCalled: Boolean;
begin
  LCDP := TCDPStrategy.Create(TFakeCDPSession.Create);
  try
    LCalled := False;
    LCDP.Subscribe('Page.loadEventFired',
      procedure(const AMethod, AParams: string)
      begin
        LCalled := True;
      end);

    LCDP.Unsubscribe('Page.loadEventFired');
    LCDP.HandleDevToolsEvent('Page.loadEventFired', '{}');

    Assert.IsFalse(LCalled,
      'Handler should not run after Unsubscribe');
  finally
    LCDP.Free;
  end;
end;

procedure TCDPStrategyTests.Test_AddListener_ReceivesEvent;
var
  LCDP: TCDPStrategy;
  L: TFakeDevToolsListener;
begin
  LCDP := TCDPStrategy.Create(TFakeCDPSession.Create);
  try
    L := TFakeDevToolsListener.Create;
    LCDP.AddDevToolsEventListener(L);
    LCDP.HandleDevToolsEvent('Network.requestWillBeSent', '{"r":"1"}');
    Assert.AreEqual<Integer>(1, L.ReceivedMethods.Count,
      'Listener should receive exactly one event');
    Assert.AreEqual<string>('Network.requestWillBeSent',
      L.ReceivedMethods[0]);
    Assert.AreEqual<string>('{"r":"1"}', L.ReceivedParams[0]);
  finally
    LCDP.Free;
  end;
end;

procedure TCDPStrategyTests.Test_MultipleListeners_AllReceive;
var
  LCDP: TCDPStrategy;
  LA, LB: TFakeDevToolsListener;
begin
  LCDP := TCDPStrategy.Create(TFakeCDPSession.Create);
  try
    LA := TFakeDevToolsListener.Create;
    LB := TFakeDevToolsListener.Create;
    LCDP.AddDevToolsEventListener(LA);
    LCDP.AddDevToolsEventListener(LB);
    LCDP.HandleDevToolsEvent('Page.frameNavigated', '{}');
    Assert.AreEqual<Integer>(1, LA.ReceivedMethods.Count,
      'Listener A should receive the event');
    Assert.AreEqual<Integer>(1, LB.ReceivedMethods.Count,
      'Listener B should also receive the event (no clobbering)');
  finally
    LCDP.Free;
  end;
end;

procedure TCDPStrategyTests.Test_OldSubscribe_StillWorks_AfterListenerAdded;
var
  LCDP: TCDPStrategy;
  L: TFakeDevToolsListener;
  LMethodSeen: string;
begin
  LCDP := TCDPStrategy.Create(TFakeCDPSession.Create);
  try
    L := TFakeDevToolsListener.Create;
    LCDP.AddDevToolsEventListener(L);
    LMethodSeen := '';
    LCDP.Subscribe('Network.responseReceived',
      procedure(const AMethod, AParams: string)
      begin
        LMethodSeen := AMethod;
      end);
    LCDP.HandleDevToolsEvent('Network.responseReceived', '{"x":1}');
    // Both paths should fire for the same event.
    Assert.AreEqual<string>('Network.responseReceived', LMethodSeen,
      'Old Subscribe path must still fire alongside listeners');
    Assert.AreEqual<Integer>(1, L.ReceivedMethods.Count,
      'Listener path must also fire for the same event');
  finally
    LCDP.Free;
  end;
end;

procedure TCDPStrategyTests.Test_RemoveListener_StopsReceiving;
var
  LCDP: TCDPStrategy;
  L: TFakeDevToolsListener;
begin
  LCDP := TCDPStrategy.Create(TFakeCDPSession.Create);
  try
    L := TFakeDevToolsListener.Create;
    LCDP.AddDevToolsEventListener(L);
    LCDP.RemoveDevToolsEventListener(L);
    LCDP.HandleDevToolsEvent('Network.loadingFinished', '{}');
    Assert.AreEqual<Integer>(0, L.ReceivedMethods.Count,
      'Removed listener should receive nothing');
  finally
    LCDP.Free;
  end;
end;

procedure TCDPStrategyTests.Test_ListenerCallback_Remove_NoDeadlock;
var
  LCDP: TCDPStrategy;
  L: TFakeDevToolsListener;
  LRemovedSelf: Boolean;
begin
  // A listener that removes itself from inside its own callback. Because
  // HandleDevToolsEvent copies the listener array OUTSIDE the lock before
  // dispatching, this re-entry into RemoveDevToolsEventListener (which takes
  // FLock) must not deadlock and the current dispatch completes for all.
  // The ToArray snapshot holds an extra interface ref, so removing from the
  // live list mid-dispatch does not free the listener before dispatch ends.
  LCDP := TCDPStrategy.Create(TFakeCDPSession.Create);
  try
    LRemovedSelf := False;
    L := TFakeDevToolsListener.Create;
    L.OnReceived :=
      procedure(AMethod: string; AParams: string)
      begin
        LCDP.RemoveDevToolsEventListener(L);
        LRemovedSelf := True;
      end;
    LCDP.AddDevToolsEventListener(L);
    LCDP.HandleDevToolsEvent('Network.loadingFailed', '{}');
    Assert.IsTrue(LRemovedSelf,
      'Listener callback should have run and removed itself without deadlock');
    // Note: we deliberately do NOT touch L after HandleDevToolsEvent returns.
    // The self-removal (RemoveDevToolsEventListener inside the callback) drops
    // the list's interface ref; the ToArray snapshot held the only other ref
    // and is released when HandleDevToolsEvent returns -> the listener object
    // is freed at that point. Asserting on L afterwards would be a dangling
    // access. LRemovedSelf already proves the event was delivered and the
    // callback completed (i.e. the re-entrant Remove did not deadlock).
  finally
    LCDP.Free;
  end;
end;

procedure TCDPStrategyTests.Test_HandleResult_Routes_To_Pending_Callback;
var
  LCDP: TCDPStrategy;
  LSawSuccess: Boolean;
  LSawResult: string;
begin
  LCDP := TCDPStrategy.Create(TFakeCDPSession.Create);
  try
    LSawSuccess := False;
    LSawResult := '';
    // Issue a command that registers a pending callback (id=1)
    LCDP.SendCommand('DOM.getDocument', nil,
      procedure(ASuccess: Boolean; const AResult: string)
      begin
        LSawSuccess := ASuccess;
        LSawResult := AResult;
      end);

    Assert.IsTrue(LSawSuccess,
      'Expected the immediate fake-session response to succeed');
    Assert.IsTrue(Pos('"ok":true', LSawResult) > 0,
      'Expected echo from fake session: ' + LSawResult);
  finally
    LCDP.Free;
  end;
end;

{ TAutomationCDPLifecycleTests }

procedure TAutomationCDPLifecycleTests.TestWaitForSelector_DetachDuringPoll_CancelsWorkerSilently;
var
  LFake: TFakeCDPSession;
  LCDP: TCDPStrategy;
  LAutoCDP: TAutomationCDP;
  LSession: IBrowserSession;
  LCalls1: Integer;
  LCalls2: Integer;
  LCalls3: Integer;
  LCalls4: Integer;
begin
  LFake := TFakeCDPSession.Create;
  // 留一份接口引用把假 session 钉住：宿主与 strategy 释放之后仍要查 Calls，
  // 否则唯一能证明「轮询线程还活着没有」的可观测量会跟着一起没了。
  LSession := LFake;
  LCDP := TCDPStrategy.Create(LFake);
  LAutoCDP := TAutomationCDP.Create(LCDP);
  try
    LAutoCDP.RootNodeId := 1;

    // 假 session 的 CallDevToolsProtocol 返回 {"ok":true}（没有 nodeId），
    // 所以轮询不会提前结束，会一直转到超时，且每轮往 Calls 追加一条。
    // 于是 Calls.Count 的增量就是「轮询线程还在不在跑」的直接读数。
    LAutoCDP.WaitForSelector('#test', 5000, nil);
    Sleep(300);
    LCalls1 := LFake.Calls.Count;
    Sleep(200);
    LCalls2 := LFake.Calls.Count;
    Assert.IsTrue(LCalls2 > LCalls1,
      '前置条件不成立：轮询线程未在持续发 CDP 命令（200ms 内 ' + IntToStr(LCalls1) +
      ' → ' + IntToStr(LCalls2) + '），本用例就验不到任何东西');

    // 被测：轮询进行中 Detach。
    // 契约（Features/DeepBase.Browser.CDP.pas:718-726）：Detach 只 Cancel 不 WaitFor，
    // 收敛（join）统一留到 Destroy；但 Cancel 必须让在途 worker 停止发命令。
    LAutoCDP.Detach;
    Sleep(300); // 一个轮询间隔（CancelEvent.WaitFor(100)）足够让取消被观察到
    LCalls3 := LFake.Calls.Count;
    Sleep(300);
    LCalls4 := LFake.Calls.Count;
    Assert.AreEqual(LCalls3, LCalls4,
      'Detach 后轮询线程仍在发 CDP 命令（' + IntToStr(LCalls3) + ' → ' +
      IntToStr(LCalls4) + '）：说明 Cancel 没有收敛在途 worker');
  finally
    LAutoCDP.Free;
    LCDP.Free;
    LSession := nil; // 解除保活，否则假 session 会活到进程结束（自身泄漏）
  end;
end;

procedure TAutomationCDPLifecycleTests.TestWaitForSelector_DestroyDuringPoll_DoesNotCrash;
var
  LFake: TFakeCDPSession;
  LCDP: TCDPStrategy;
  LAutoCDP: TAutomationCDP;
  LSession: IBrowserSession;
  LCallsAtFree: Integer;
  LCallsAfterFree: Integer;
begin
  LFake := TFakeCDPSession.Create;
  // 留一份接口引用把假 session 钉住：strategy 释放之后仍要读 Calls，
  // 否则唯一能证明「轮询线程还活着没有」的可观测量会跟着一起没了。
  LSession := LFake;
  LCDP := TCDPStrategy.Create(LFake);
  LAutoCDP := TAutomationCDP.Create(LCDP);
  try
    LAutoCDP.RootNodeId := 1;

    // 假 session 的 CallDevToolsProtocol 返回 {"ok":true}（没有 nodeId），
    // 所以轮询不会提前结束，会一直转到超时，且每轮往 Calls 追加一条。
    // 于是 Calls.Count 的增量就是「轮询线程还在不在跑」的直接读数。
    LAutoCDP.WaitForSelector('#test', 5000, nil);
    Sleep(300);
    Assert.IsTrue(LFake.Calls.Count > 0,
      '前置条件不成立：销毁前必须已发出过至少一条 CDP 命令（实测 ' +
      IntToStr(LFake.Calls.Count) + '），本用例就验不到任何东西');

    // 被测：轮询进行中销毁**自动化宿主**，strategy/会话保持存活。
    // 这才是生产形态 —— TCDPStrategy 是会话级对象，TAutomationCDP 是挂在它上面的
    // 单次操作对象，宿主销毁不该带走会话。
    //
    // 保持会话存活是本断言能判别的前提：会话一旦被释放，SendCommandSync 立刻返回
    // no_session（Features/DeepBase.Browser.CDP.pas:316-320），Calls 就不再增长，
    // 那时「命令数没涨」既可能是线程停了、也可能是会话没了 —— 分不出来（假绿）。
    //
    // 被验的契约：销毁必须让在途轮询停止。TAutomationCDP.Destroy
    // （同文件 :690-710）先 Detach 取消、再逐个 W.Free（TManagedWorker.Destroy
    // 内聚 Cancel→WaitFor），宿主释放后不可能还有轮询线程在跑。
    LCallsAtFree := LFake.Calls.Count;
    LAutoCDP.Free;
    LAutoCDP := nil;

    // 原用例在这里等线程收尾；这段时间正好用来测「线程是否真的停了」。
    Sleep(500);
    LCallsAfterFree := LFake.Calls.Count;
    Assert.AreEqual(LCallsAtFree, LCallsAfterFree,
      '宿主销毁后轮询线程仍在发 CDP 命令（销毁前 ' + IntToStr(LCallsAtFree) +
      ' → 销毁后 ' + IntToStr(LCallsAfterFree) + '）：说明 Destroy 没有让在途 worker 停下来');
  finally
    LAutoCDP.Free;
    LCDP.Free;
    LSession := nil; // 解除保活，否则假 session 会活到进程结束（自身泄漏）
  end;
end;

procedure TAutomationCDPLifecycleTests.TestWaitForSelector_AlreadyDetached_ReturnsErrorImmediately;
var
  LCDP: TCDPStrategy;
  LAutoCDP: TAutomationCDP;
  LCallbackCalled: Boolean;
  LCallbackResult: string;
begin
  LCDP := TCDPStrategy.Create(TFakeCDPSession.Create);
  LAutoCDP := TAutomationCDP.Create(LCDP);
  try
    LAutoCDP.RootNodeId := 1;

    // Detach first
    LAutoCDP.Detach;

    LCallbackCalled := False;
    LCallbackResult := '';

    // Call WaitForSelector after detach
    LAutoCDP.WaitForSelector('#test', 1000,
      procedure(ASuccess: Boolean; const AResult: string)
      begin
        LCallbackCalled := True;
        LCallbackResult := AResult;
      end);

    // Should return immediately with error
    Assert.IsTrue(LCallbackCalled, 'Callback should be called immediately when already detached');
    Assert.IsTrue(Pos('detached', LCallbackResult) > 0,
      'Expected detached error: ' + LCallbackResult);
  finally
    LAutoCDP.Free;
    LCDP.Free;
  end;
end;

procedure TAutomationCDPLifecycleTests.TestWaitForSelector_StartThenImmediateDestroy_JoinsWithinTwoSeconds;
var
  LFake: TFakeCDPSession;
  LCDP: TCDPStrategy;
  LAutoCDP: TAutomationCDP;
  LSession: IBrowserSession;
  Sw: TStopwatch;
begin
  LFake := TFakeCDPSession.Create;
  LSession := LFake;
  LCDP := TCDPStrategy.Create(LFake);
  LAutoCDP := TAutomationCDP.Create(LCDP);
  try
    LAutoCDP.RootNodeId := 1;
    LAutoCDP.WaitForSelector('#test', 30000, nil);
    Sw := TStopwatch.StartNew;
    LAutoCDP.Free;
    LAutoCDP := nil;
    Sw.Stop;
    Assert.IsTrue(Sw.ElapsedMilliseconds < 2000,
      Format('TAutomationCDP Free during WaitForSelector took %d ms (bound 2000)',
        [Sw.ElapsedMilliseconds]));
  finally
    LAutoCDP.Free;
    LCDP.Free;
    LSession := nil;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TCDPStrategyTests);
  TDUnitX.RegisterTestFixture(TAutomationCDPLifecycleTests);

end.
