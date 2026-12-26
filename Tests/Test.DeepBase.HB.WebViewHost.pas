{ ============================================================================
  Test.DeepBase.HB.WebViewHost - Unit Tests for WP1 THbWebViewHost & EnvPool

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64)
  ============================================================================ }

unit Test.DeepBase.HB.WebViewHost;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  Vcl.Forms,
  Vcl.Controls,
  Vcl.ExtCtrls,
  DeepBase.HB.Core,
  DeepBase.HB.Dock.Types,
  DeepBase.HB.Semantics.Types,
  DeepBase.HB.WebView.Types,
  DeepBase.EHAI.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.WebViewHost,
  Winapi.Windows,
  System.IOUtils,
  DeepBase.Browser.ProfileLock,
  DeepBase.Browser.WebView2Loader;

type
  [TestFixture]
  TTestHbWebViewHost = class
  private
    FMsgType: string;
    FMsgPayload: string;
    FLastSel: THbWebSelection;
    FSelCount: Integer;
    FProcFailedCalled: Boolean;
    FProcFailedKind: TWebView2ProcessFailedKind;
    FDevToolsMethod: string;
    FDevToolsParams: string;
    FAccelIntercept: Boolean;
    FAccelLastVk: Word;
    FAccelCount: Integer;
    procedure HandleWebMessage(Sender: TObject; const AType, APayloadJson: string);
    procedure HandleTextSelection(Sender: TObject; const ASelection: THbWebSelection);
    procedure HandleProcFailed(Sender: TObject; AKind: TWebView2ProcessFailedKind;
      const AReason: string);
    procedure HandleDevTools(Sender: TObject; const AMethod, AParamsJson: string);
    procedure HandleAcceleratorKey(Sender: TObject; AVirtualKey: Word;
      AKeyDown: Boolean; var AHandled: Boolean);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_EnvPool_SharedAndIsolatedKeys;

    [Test]
    procedure Test_MapVirtualHost_ValidationAndStorage;

    [Test]
    procedure Test_TokenCssInjection_AllNineVarsAndDpiScale;

    [Test]
    procedure Test_PostJson_And_IncomingWebMessageDispatch;

    [Test]
    procedure Test_TextSelection_DeserializationAndCallback;

    [Test]
    procedure Test_ScrollToAnchor_ScriptGenerationAndInvalidGuard;

    [Test]
    procedure Test_DegradedFallback_NoExceptionAndSafeState;

    [Test]
    procedure Test_Reparenting_PreservesInstanceAndLifecycle;

    [Test]
    procedure Test_ProcessFailed_TransitionsToDegradedAndFiresCallback;

    [Test]
    procedure Test_ProfileLock_Delegate_DetectsHeldLock;

    [Test]
    procedure Test_DevToolsProtocol_EventDispatch_And_DegradedGuard;

    [Test]
    procedure Test_OnEnvironmentReady_PropagatesErrorDetailToDegradedReason;

    [Test]
    procedure Test_AcceleratorKey_Dispatch_And_EscDeterministicFocusReturn;
  end;

implementation

procedure TTestHbWebViewHost.Setup;
begin
  FMsgType := '';
  FMsgPayload := '';
  FLastSel := THbWebSelection.Empty;
  FSelCount := 0;
  THbWebViewEnvPool.Instance.ResetForTest;
end;

procedure TTestHbWebViewHost.TearDown;
begin
  THbWebViewEnvPool.Instance.ResetForTest;
end;

procedure TTestHbWebViewHost.HandleWebMessage(Sender: TObject; const AType, APayloadJson: string);
begin
  FMsgType := AType;
  FMsgPayload := APayloadJson;
end;

procedure TTestHbWebViewHost.HandleTextSelection(Sender: TObject; const ASelection: THbWebSelection);
begin
  FLastSel := ASelection;
  Inc(FSelCount);
end;

procedure TTestHbWebViewHost.Test_EnvPool_SharedAndIsolatedKeys;
var
  LCfg, LIsoCfg: THbWebViewEnvConfig;
  H1, H2, H3, H4: THbWebViewHost;
begin
  LCfg := THbWebViewEnvConfig.Default;
  LCfg.UserDataFolder := 'C:\Temp\HBSharedPool\';
  LCfg.SharedEnvironment := True;
  THbWebViewEnvPool.Instance.Configure(LCfg);

  H1 := THbWebViewHost.Create(nil);
  H2 := THbWebViewHost.Create(nil);
  H3 := THbWebViewHost.Create(nil);
  H4 := THbWebViewHost.Create(nil);
  try
    Assert.AreEqual(H1.PoolKey, H2.PoolKey);
    Assert.AreEqual(H1.PoolKey, H3.PoolKey);
    Assert.AreEqual(4, THbWebViewEnvPool.Instance.ActiveHostCount(H1.PoolKey));
    Assert.AreEqual(1, THbWebViewEnvPool.Instance.EnvironmentCount);

    LIsoCfg := LCfg;
    LIsoCfg.SharedEnvironment := False;
    H4.EnvConfig := LIsoCfg;
    Assert.AreNotEqual(H1.PoolKey, H4.PoolKey);
    Assert.AreEqual(3, THbWebViewEnvPool.Instance.ActiveHostCount(H1.PoolKey));
    Assert.AreEqual(2, THbWebViewEnvPool.Instance.EnvironmentCount);
  finally
    H4.Free;
    H3.Free;
    H2.Free;
    H1.Free;
  end;
  Assert.AreEqual(0, THbWebViewEnvPool.Instance.ActiveHostCount);
end;

procedure TTestHbWebViewHost.Test_MapVirtualHost_ValidationAndStorage;
var
  LHost: THbWebViewHost;
  LMaps: TArray<THbWebVirtualHostMapping>;
begin
  LHost := THbWebViewHost.Create(nil);
  try
    Assert.IsFalse(LHost.MapVirtualHost('', 'D:\assets\webview'));
    Assert.IsFalse(LHost.MapVirtualHost('https://assets.hb.local', 'D:\assets\webview'));
    Assert.IsFalse(LHost.MapVirtualHost('bad host', 'D:\assets\webview'));
    Assert.IsFalse(LHost.MapVirtualHost('assets.hb.local', ''));

    Assert.IsTrue(LHost.MapVirtualHost('assets.hb.local', 'D:\assets\webview', whakAllow));
    Assert.AreEqual(1, LHost.VirtualHostCount);
    Assert.IsTrue(LHost.MapVirtualHost('assets.hb.local', 'D:\assets\webview_v2', whakDenyCors));
    Assert.AreEqual(1, LHost.VirtualHostCount);

    LMaps := LHost.GetVirtualHostMappings;
    Assert.AreEqual(Integer(1), Integer(Length(LMaps)));
    Assert.AreEqual('D:\assets\webview_v2', LMaps[0].FolderPath);
    Assert.IsTrue(LMaps[0].AccessKind = whakDenyCors);
  finally
    LHost.Free;
  end;
end;

procedure TTestHbWebViewHost.Test_TokenCssInjection_AllNineVarsAndDpiScale;
var
  LTokens: THbTokens;
  LJs96, LJs144, LJs192: string;
begin
  LTokens := THbTokens.DefaultIOSLight;
  LJs96 := THbWebViewTokenCssBuilder.BuildCssVariablesScript(LTokens, 1.0);
  LJs144 := THbWebViewTokenCssBuilder.BuildCssVariablesScript(LTokens, 1.5);
  LJs192 := THbWebViewTokenCssBuilder.BuildCssVariablesScript(LTokens, 2.0);

  Assert.IsTrue(Pos('--hb-canvas', LJs96) > 0);
  Assert.IsTrue(Pos('--hb-surface', LJs96) > 0);
  Assert.IsTrue(Pos('--hb-ink', LJs96) > 0);
  Assert.IsTrue(Pos('--hb-primary', LJs96) > 0);
  Assert.IsTrue(Pos('--hb-border', LJs96) > 0);
  Assert.IsTrue(Pos('--hb-danger', LJs96) > 0);
  Assert.IsTrue(Pos('--hb-warning', LJs96) > 0);
  Assert.IsTrue(Pos('--hb-success', LJs96) > 0);
  Assert.IsTrue(Pos('--hb-dpi-scale'',''1''', LJs96) > 0);
  Assert.IsTrue(Pos('--hb-dpi-scale'',''1.5''', LJs144) > 0);
  Assert.IsTrue(Pos('--hb-dpi-scale'',''2''', LJs192) > 0);
end;

procedure TTestHbWebViewHost.Test_PostJson_And_IncomingWebMessageDispatch;
var
  LHost: THbWebViewHost;
  LType, LPayload: string;
begin
  LHost := THbWebViewHost.Create(nil);
  try
    LHost.OnWebMessage := HandleWebMessage;
    Assert.IsFalse(LHost.PostJson('', '{}'));
    Assert.IsTrue(LHost.PostJson('hb.render', '{"formula":"E=mc^2"}'));
    Assert.IsTrue(THbWebMessageEnvelope.TryDecode(LHost.LastPostedJson, LType, LPayload));
    Assert.AreEqual('hb.render', LType);
    Assert.IsTrue(Pos('E=mc^2', LPayload) > 0);

    Assert.IsFalse(LHost.DispatchIncomingWebMessage('not-json'));
    Assert.IsTrue(LHost.DispatchIncomingWebMessage('{"type":"hb.ping","payload":{"ok":true}}'));
    Assert.AreEqual('hb.ping', FMsgType);
    Assert.IsTrue(Pos('true', FMsgPayload) > 0);
  finally
    LHost.Free;
  end;
end;

procedure TTestHbWebViewHost.Test_TextSelection_DeserializationAndCallback;
var
  LHost: THbWebViewHost;
  LSelJson, LMsg: string;
begin
  LHost := THbWebViewHost.Create(nil);
  try
    LHost.OnTextSelection := HandleTextSelection;
    LSelJson := '{"text":"核心论据","startAnchor":"p3:10","endAnchor":"p3:24","pageNumber":3,"screenX":420,"screenY":260}';
    LMsg := THbWebMessageEnvelope.Encode('hb.selection', LSelJson);

    Assert.IsTrue(LHost.DispatchIncomingWebMessage(LMsg));
    Assert.AreEqual(1, FSelCount);
    Assert.AreEqual('核心论据', FLastSel.Text);
    Assert.AreEqual('p3:10', FLastSel.StartAnchor);
    Assert.AreEqual('p3:24', FLastSel.EndAnchor);
    Assert.AreEqual(3, FLastSel.PageNumber);
    Assert.AreEqual(420, FLastSel.ScreenX);
    Assert.AreEqual(260, FLastSel.ScreenY);
  finally
    LHost.Free;
  end;
end;

procedure TTestHbWebViewHost.Test_ScrollToAnchor_ScriptGenerationAndInvalidGuard;
var
  LHost: THbWebViewHost;
begin
  LHost := THbWebViewHost.Create(nil);
  try
    Assert.IsFalse(LHost.ScrollToAnchor(''));
    Assert.IsTrue(LHost.ScrollToAnchor('sec-proof-01', 1800));
    Assert.IsTrue(Pos('sec-proof-01', LHost.LastExecutedScript) > 0);
    Assert.IsTrue(Pos('1800', LHost.LastExecutedScript) > 0);
  finally
    LHost.Free;
  end;
end;

procedure TTestHbWebViewHost.Test_DegradedFallback_NoExceptionAndSafeState;
var
  LHost: THbWebViewHost;
begin
  LHost := THbWebViewHost.Create(nil);
  try
    LHost.FallbackText := '离线原文摘录预览';
    LHost.InitializeWebView;
    Assert.IsTrue(LHost.State = wvsDegraded);
    Assert.AreEqual('离线原文摘录预览', LHost.FallbackText);
    Assert.IsTrue(LHost.LastInjectedCssScript <> '');
  finally
    LHost.Free;
  end;
end;

procedure TTestHbWebViewHost.Test_Reparenting_PreservesInstanceAndLifecycle;
var
  LForm: TCustomForm;
  LP1, LP2: TPanel;
  LHost: THbWebViewHost;
  LOrigPtr: Pointer;
  LCanClose: Boolean;
begin
  LForm := TForm.CreateNew(nil);
  try
    LP1 := TPanel.Create(LForm);
    LP1.Parent := LForm;
    LP2 := TPanel.Create(LForm);
    LP2.Parent := LForm;

    LHost := THbWebViewHost.Create(nil);
    try
      LOrigPtr := Pointer(LHost);
      LHost.Title := '证据源文台';
      LHost.FallbackText := '保持状态不丢';
      LHost.Parent := LP1;
      LHost.Parent := LP2;
      LHost.OnBeforeReparent(dpFloatWindow);
      LHost.OnAfterReparent(dpFloatWindow);
      LHost.Parent := LP1;

      Assert.AreEqual(LOrigPtr, Pointer(LHost));
      Assert.AreEqual('保持状态不丢', LHost.FallbackText);
      Assert.IsTrue(LHost.ReparentCount >= 3);
      Assert.AreEqual(0, LHost.ControllerCreateCount);
      LCanClose := False;
      LHost.OnBeforeClose(LCanClose);
      Assert.IsTrue(LCanClose);
    finally
      LHost.Free;
    end;
  finally
    LForm.Free;
  end;
end;

procedure TTestHbWebViewHost.HandleProcFailed(Sender: TObject;
  AKind: TWebView2ProcessFailedKind; const AReason: string);
begin
  FProcFailedCalled := True;
  FProcFailedKind := AKind;
end;

procedure TTestHbWebViewHost.HandleDevTools(Sender: TObject;
  const AMethod, AParamsJson: string);
begin
  FDevToolsMethod := AMethod;
  FDevToolsParams := AParamsJson;
end;

procedure TTestHbWebViewHost.Test_ProcessFailed_TransitionsToDegradedAndFiresCallback;
var
  LHost: THbWebViewHost;
begin
  FProcFailedCalled := False;
  FProcFailedKind := w2pfUnknownProcessExited;
  LHost := THbWebViewHost.Create(nil);
  try
    LHost.OnProcessFailed := HandleProcFailed;
    LHost.HandleProcessFailed(w2pfRenderProcessExited, 'renderer_crash_test');
    Assert.IsTrue(FProcFailedCalled);
    Assert.AreEqual(Ord(w2pfRenderProcessExited), Ord(FProcFailedKind));
    Assert.AreEqual(Ord(w2pfRenderProcessExited), Ord(LHost.LastProcessFailedKind));
    Assert.AreEqual(1, LHost.ProcessFailureCount);
    Assert.IsTrue(LHost.State = wvsDegraded);
  finally
    LHost.Free;
  end;
end;

procedure TTestHbWebViewHost.Test_ProfileLock_Delegate_DetectsHeldLock;
var
  LDir: string;
  LLockFile: string;
  LHandle: THandle;
begin
  LDir := TPath.Combine(TPath.GetTempPath, 'hb_wv_lock_' + TGUID.NewGuid.ToString.Replace('{', '').Replace('}', ''));
  LLockFile := TPath.Combine(LDir, 'EBWebView\Default\LOCK');
  ForceDirectories(ExtractFilePath(LLockFile));
  try
    LHandle := CreateFileW(PWideChar(LLockFile), GENERIC_READ or GENERIC_WRITE,
      0, nil, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, 0);
    Assert.IsTrue(LHandle <> INVALID_HANDLE_VALUE);
    try
      Assert.IsTrue(THbWebViewEnvPool.Instance.ProbeProfileLock(LDir) = wplHeld);
      Assert.IsFalse(THbWebViewEnvPool.Instance.WaitProfileReleased(LDir, 120));
    finally
      CloseHandle(LHandle);
    end;
    Assert.IsTrue(THbWebViewEnvPool.Instance.ProbeProfileLock(LDir) = wplReleased);
  finally
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestHbWebViewHost.Test_DevToolsProtocol_EventDispatch_And_DegradedGuard;
var
  LHost: THbWebViewHost;
  LErr: string;
begin
  FDevToolsMethod := '';
  FDevToolsParams := '';
  LHost := THbWebViewHost.Create(nil);
  try
    Assert.IsFalse(LHost.CallDevToolsProtocolMethod('Page.getFrameTree', '{}', LErr));
    Assert.IsTrue(LErr <> '');
    Assert.IsFalse(LHost.SubscribeDevToolsEvent('Network.responseReceived', LErr));
    Assert.IsTrue(LErr <> '');

    LHost.OnDevToolsEvent := HandleDevTools;
    LHost.DispatchDevToolsEvent('Page.loadEventFired', '{"timestamp":1.5}');
    Assert.AreEqual('Page.loadEventFired', FDevToolsMethod);
    Assert.AreEqual('{"timestamp":1.5}', FDevToolsParams);
  finally
    LHost.Free;
  end;
end;

type
  THbWebViewHostCracker = class(THbWebViewHost);

procedure TTestHbWebViewHost.Test_OnEnvironmentReady_PropagatesErrorDetailToDegradedReason;
var
  LHost: THbWebViewHost;
begin
  LHost := THbWebViewHost.Create(nil);
  try
    {$IFDEF MSWINDOWS}
    THbWebViewHostCracker(LHost).OnEnvironmentReady(
      E_ACCESSDENIED, nil, 'PROFILE_LOCK_HELD: C:\tmp\udf');
    Assert.IsTrue(LHost.State = wvsDegraded);
    Assert.IsTrue(Pos('PROFILE_LOCK_HELD', LHost.LastError) > 0,
      'LastError missing PROFILE_LOCK_HELD: ' + LHost.LastError);
    Assert.IsTrue(Pos('PROFILE_LOCK_HELD', LHost.DegradedReason) > 0,
      'DegradedReason missing PROFILE_LOCK_HELD: ' + LHost.DegradedReason);
    {$ELSE}
    Assert.Pass('MSWINDOWS only');
    {$ENDIF}
  finally
    LHost.Free;
  end;
end;

procedure TTestHbWebViewHost.HandleAcceleratorKey(Sender: TObject;
  AVirtualKey: Word; AKeyDown: Boolean; var AHandled: Boolean);
begin
  Inc(FAccelCount);
  FAccelLastVk := AVirtualKey;
  if FAccelIntercept and AKeyDown then
    AHandled := True;
end;

procedure TTestHbWebViewHost.Test_AcceleratorKey_Dispatch_And_EscDeterministicFocusReturn;
var
  LForm: TForm;
  LHost: THbWebViewHost;
  LTarget: TWinControl;
  LHandled: Boolean;
begin
  FAccelIntercept := False;
  FAccelLastVk := 0;
  FAccelCount := 0;
  LForm := TForm.CreateNew(nil);
  try
    LForm.SetBounds(0, 0, 480, 320);
    LHost := THbWebViewHost.Create(LForm);
    LHost.Parent := LForm;
    LTarget := TPanel.Create(LForm);
    LTarget.Parent := LForm;
    LTarget.TabStop := True;
    LForm.Show;
    Application.ProcessMessages;

    LHost.SetFocus;
    LHost.FocusReturnTarget := LTarget;
    LHost.FocusAnchor := THbFocusAnchor.Create('web-a1', 'webview', False,
      TEhaiUtc.FromUnixMs(1766700000000));
    Assert.IsFalse(LHost.DispatchAcceleratorKey(VK_ESCAPE, True, LHandled));
    Assert.IsFalse(LHandled);
    Assert.IsFalse(LTarget.Focused, 'RestoreOnEscape=False must keep focus on host');

    LHost.FocusAnchor := THbFocusAnchor.Create('web-a1', 'webview', True,
      TEhaiUtc.FromUnixMs(1766700000000));
    Assert.IsTrue(LHost.DispatchAcceleratorKey(VK_ESCAPE, True, LHandled));
    Assert.IsTrue(LHandled);
    Assert.IsTrue(LTarget.Focused, 'Esc with RestoreOnEscape=True must return focus deterministically');

    LHost.SetFocus;
    LHost.OnAcceleratorKey := HandleAcceleratorKey;
    FAccelIntercept := True;
    Assert.IsTrue(LHost.DispatchAcceleratorKey(VK_ESCAPE, True, LHandled));
    Assert.AreEqual(1, FAccelCount);
    Assert.AreEqual(Integer(VK_ESCAPE), Integer(FAccelLastVk));
    Assert.IsFalse(LTarget.Focused, 'handled accelerator callback must prevent fallback focus jump');

    LTarget.Free;
    Assert.IsNull(LHost.FocusReturnTarget, 'FreeNotification must clear destroyed FocusReturnTarget');
  finally
    LForm.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbWebViewHost);

end.
