{ ============================================================================
  DeepBase.VCL.VoiceInput.Bridge - One-Line Host Bridge for DeepVoiceInput Plugin

  Gate 0:
  1. 复用检查：现有最近邻是 DeepLaunch/src/UI/VoiceInputController.pas:TVoiceInputController
     与 Core/DeepBase.PluginManager.pas:TDeepBasePluginManager。
  2. 不复用理由：原 VoiceInputController.pas 绑定在 DeepLaunch 单品仓，直接本地加载
     onnxruntime.dll 与私有 FormVoiceOverlay，未接入官方签名 DeepVoiceInput.dll、
     未提供 D1 收费权益回调钩子与全系宿主复用的零启动开销懒加载桥接器。
  3. 落位：DeepBase/VCL/DeepBase.VCL.VoiceInput.Bridge.pas（VCL 宿主桥接层）。
  ============================================================================ }

unit DeepBase.VCL.VoiceInput.Bridge;

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.Generics.Collections,
  Vcl.ExtCtrls,
  DeepBase.VoiceInput.Engine,
  DeepBase.VCL.VoiceInput.Overlay;

const
  VOICE_BRIDGE_DEFAULT_HOTKEY = DEEP_VOICE_DEFAULT_HOTKEY; // '0+113' (F2)
  ID_VOICE_BRIDGE_ESC = 2001;
  ID_VOICE_BRIDGE_HOTKEY = 2002;
  VOICE_D1_FALLBACK_TOAST = '当前使用免费系统识别（高精离线语音插件 1.00 元，月票/年费/买断已含）';
  VOICE_D1_QUIET_TOAST = '当前使用免费系统识别';

type
  TVoiceInjectTestHook = reference to function(ATargetWnd: HWND;
    const AText: string): Boolean;
  TVoicePluginInvokeHook = reference to function(const AActionJson: string;
    out ARespJson, AError: string): Boolean;
  TVoiceClipboardGuardProc = reference to procedure(AIgnoreNext: Boolean);

  /// <summary>
  /// One-line VCL host attachment for DeepBase Universal Offline Voice Input:
  /// - Zero startup threads, timers, overlays, or DLL calls until first hotkey press.
  /// - Default F2 hotkey (customizable / disableable), conflict-safe reserved VK helper.
  /// - Calls signed DeepVoiceInput.dll via UBPlugins.InvokePluginJson when entitled.
  /// - D1 pricing hook (OnCanUseOfflineHighAccuracy): false => free SAPI fallback + toast.
  /// - Temporary Esc cancel hotkey guaranteed released on stop / cancel / error / shutdown.
  /// - Captures foreground HWND, injects Unicode via SendInput/WM_CHAR, clipboard fallback.
  /// </summary>
  TDeepBaseVoicePluginBridge = class
  private
    FOwner: TComponent;
    FVoiceHotKey: string;
    FVoiceHotKeyEnabled: Boolean;
    FPureToolMode: Boolean;
    FFreeHostApp: Boolean;
    FTriggerVk: Word;
    FLazyReady: Boolean;
    FShuttingDown: Boolean;
    FEngine: TVoiceInputEngine;
    FOverlay: TDeepBaseVoiceOverlay;
    FPollTimer: TTimer;
    FCancelWnd: HWND;
    FCancelRegistered: Boolean;
    FGlobalHotKeyRegistered: Boolean;
    FTargetWnd: HWND;
    FD1ToastShownThisSession: Boolean;

    FOnCanUseOfflineHighAccuracy: TFunc<Boolean>;
    FOnCaptureTargetWnd: TFunc<HWND>;
    FCaptureFactory: TVoiceCaptureFactory;
    FOnBeforeClipboardWrite: TVoiceClipboardGuardProc;
    FOnPluginInvokeHook: TVoicePluginInvokeHook;
    FOnStatusMessage: TProc<string>;

    procedure EnsureLazyComponents;
    procedure CancelWndProc(var Msg: TMessage);
    procedure RegisterCancelKey;
    procedure UnregisterCancelKey;
    procedure PollTimerTick(Sender: TObject);
    procedure HandleOverlayStop(Sender: TObject);
    procedure HandleOverlayCancel(Sender: TObject);
    procedure HandleRecognitionDone(const AOutcome: TVoiceRecognitionOutcome);
    function DefaultCaptureExternalForegroundWnd: HWND;
    function RecognizeViaPluginDll(const APCM16: TBytes;
      out AEngineName, AError: string): string;
    function RecognizeViaLocalSapi(const APCM16: TBytes;
      out AEngineName, AError: string): string;
    function FallbackCopyTextToClipboard(const AText: string): Boolean;
    function EvaluateHighAccuracyEntitlement: Boolean;
    function ParsePrimaryVk(const AHotKey: string): Word;
    procedure NotifyStatus(const AText: string);
  public
    constructor Create(AOwner: TComponent = nil);
    destructor Destroy; override;

    class function CollectReservedSingleKeyVks(
      const AHotKeys: TArray<string>): TArray<Word>; static;
    class function TryParseHotKeyChord(const AChord: string;
      out AModifiers, AVk: UINT): Boolean; static;
    class function TryInjectVoiceTextToWnd(AWnd: HWND; const AText: string;
      AReleaseVk: Word = VK_F2): Boolean; static;

    function RegisterGlobalHotKey(const AHotKey: string = ''): Boolean;
    procedure UnregisterGlobalHotKey;
    procedure ToggleVoiceInput;
    procedure StopAndRecognize;
    procedure CancelVoiceInput;
    procedure Shutdown;

    function IsLazyInitialized: Boolean;
    function IsCancelKeyRegistered: Boolean;

    property VoiceHotKey: string read FVoiceHotKey write FVoiceHotKey;
    property VoiceHotKeyEnabled: Boolean read FVoiceHotKeyEnabled write FVoiceHotKeyEnabled;
    property PureToolMode: Boolean read FPureToolMode write FPureToolMode;
    property FreeHostApp: Boolean read FFreeHostApp write FFreeHostApp default False;
    property Engine: TVoiceInputEngine read FEngine;
    property Overlay: TDeepBaseVoiceOverlay read FOverlay;
    property OnCanUseOfflineHighAccuracy: TFunc<Boolean>
      read FOnCanUseOfflineHighAccuracy write FOnCanUseOfflineHighAccuracy;
    property OnCaptureTargetWnd: TFunc<HWND>
      read FOnCaptureTargetWnd write FOnCaptureTargetWnd;
    property CaptureFactory: TVoiceCaptureFactory
      read FCaptureFactory write FCaptureFactory;
    property OnBeforeClipboardWrite: TVoiceClipboardGuardProc
      read FOnBeforeClipboardWrite write FOnBeforeClipboardWrite;
    property OnPluginInvokeHook: TVoicePluginInvokeHook
      read FOnPluginInvokeHook write FOnPluginInvokeHook;
    property OnStatusMessage: TProc<string>
      read FOnStatusMessage write FOnStatusMessage;
  end;

procedure SetVoiceBridgeInjectTestHook(const AHook: TVoiceInjectTestHook);
procedure ClearVoiceBridgeInjectTestHook;

implementation

uses
  System.IOUtils,
  System.JSON,
  System.NetEncoding,
  DeepBase.Manager,
  DeepBase.PluginManager,
  DeepBase.Speech.Types,
  DeepBase.Speech.Audio.WinMM,
  DeepBase.Speech.ASR.SAPI;

type
  TVoiceWinMMCaptureAdapter = class(TInterfacedObject, IVoiceAudioCapture)
  private
    FInner: ISpeechAudioCapture;
  public
    constructor Create(ASampleRate: Integer = VOICE_SAMPLE_RATE);
    function StartRecording: Boolean;
    procedure StopRecording;
    function GetPCMData: TBytes;
    function GetFloatSamples: TArray<Single>;
    function IsRecording: Boolean;
    function LastError: string;
    function SampleRate: Integer;
  end;

var
  GVoiceBridgeInjectTestHook: TVoiceInjectTestHook = nil;

procedure SetVoiceBridgeInjectTestHook(const AHook: TVoiceInjectTestHook);
begin
  GVoiceBridgeInjectTestHook := AHook;
end;

procedure ClearVoiceBridgeInjectTestHook;
begin
  GVoiceBridgeInjectTestHook := nil;
end;

{ TVoiceWinMMCaptureAdapter }

constructor TVoiceWinMMCaptureAdapter.Create(ASampleRate: Integer);
begin
  inherited Create;
  FInner := TDeepBaseWinMMAudioCapture.CreateLowLatency(ASampleRate);
end;

function TVoiceWinMMCaptureAdapter.StartRecording: Boolean;
begin
  Result := Assigned(FInner) and FInner.StartRecording;
end;

procedure TVoiceWinMMCaptureAdapter.StopRecording;
begin
  if Assigned(FInner) then
    FInner.StopRecording;
end;

function TVoiceWinMMCaptureAdapter.GetPCMData: TBytes;
begin
  if Assigned(FInner) then
    Result := FInner.GetPCMData
  else
    Result := nil;
end;

function TVoiceWinMMCaptureAdapter.GetFloatSamples: TArray<Single>;
begin
  if Assigned(FInner) then
    Result := FInner.GetFloatSamples
  else
    Result := nil;
end;

function TVoiceWinMMCaptureAdapter.IsRecording: Boolean;
begin
  Result := Assigned(FInner) and FInner.IsRecording;
end;

function TVoiceWinMMCaptureAdapter.LastError: string;
begin
  if Assigned(FInner) then
    Result := FInner.LastError
  else
    Result := '未初始化录音采集设备';
end;

function TVoiceWinMMCaptureAdapter.SampleRate: Integer;
begin
  if Assigned(FInner) then
    Result := FInner.SampleRate
  else
    Result := VOICE_SAMPLE_RATE;
end;

function TryInjectViaCharMessages(AWnd: HWND; const AText: string): Boolean;
var
  LThreadId: DWORD;
  LGuiInfo: TGUITHREADINFO;
  LFocusWnd: HWND;
  I: Integer;
  LMsgResult: ULONG_PTR;
begin
  if AText = '' then
    Exit(True);
  if (AWnd = 0) or (not IsWindow(AWnd)) then
    Exit(False);

  LThreadId := GetWindowThreadProcessId(AWnd, nil);
  FillChar(LGuiInfo, SizeOf(LGuiInfo), 0);
  LGuiInfo.cbSize := SizeOf(LGuiInfo);
  if GetGUIThreadInfo(LThreadId, LGuiInfo) and (LGuiInfo.hwndFocus <> 0) then
    LFocusWnd := LGuiInfo.hwndFocus
  else
    LFocusWnd := AWnd;

  for I := 1 to Length(AText) do
    if SendMessageTimeout(LFocusWnd, WM_CHAR, Ord(AText[I]), 0,
      SMTO_BLOCK or SMTO_ABORTIFHUNG, 1000, @LMsgResult) = 0 then
      Exit(False);
  Result := True;
end;

procedure WaitForTriggerKeyReleased(AVk: Word; AMaxWaitMs: Cardinal = 120);
var
  LStart: UInt64;
begin
  LStart := GetTickCount64;
  while (GetTickCount64 - LStart) < AMaxWaitMs do
  begin
    if ((AVk = 0) or ((GetAsyncKeyState(AVk) and $8000) = 0)) and
       ((GetAsyncKeyState(VK_CONTROL) and $8000) = 0) and
       ((GetAsyncKeyState(VK_MENU) and $8000) = 0) then
      Break;
    Sleep(5);
  end;
end;

{ TDeepBaseVoicePluginBridge }

constructor TDeepBaseVoicePluginBridge.Create(AOwner: TComponent);
begin
  inherited Create;
  FOwner := AOwner;
  FVoiceHotKey := VOICE_BRIDGE_DEFAULT_HOTKEY;
  FVoiceHotKeyEnabled := True;
  FPureToolMode := False;
  FTriggerVk := VK_F2;
  FLazyReady := False;
  FShuttingDown := False;
end;

destructor TDeepBaseVoicePluginBridge.Destroy;
begin
  Shutdown;
  inherited Destroy;
end;

function TDeepBaseVoicePluginBridge.IsLazyInitialized: Boolean;
begin
  Result := FLazyReady;
end;

function TDeepBaseVoicePluginBridge.IsCancelKeyRegistered: Boolean;
begin
  Result := FCancelRegistered;
end;

procedure TDeepBaseVoicePluginBridge.NotifyStatus(const AText: string);
begin
  if Assigned(FOnStatusMessage) then
    FOnStatusMessage(AText);
end;

class function TDeepBaseVoicePluginBridge.TryParseHotKeyChord(const AChord: string;
  out AModifiers, AVk: UINT): Boolean;
var
  LParts: TArray<string>;
  LModInt, LVkInt: Integer;
begin
  Result := False;
  AModifiers := 0;
  AVk := 0;
  LParts := Trim(AChord).Split(['+']);
  if Length(LParts) <> 2 then
    Exit;
  LModInt := StrToIntDef(Trim(LParts[0]), -1);
  LVkInt := StrToIntDef(Trim(LParts[1]), 0);
  if (LModInt < 0) or (LVkInt <= 0) or (LVkInt > High(Word)) then
    Exit;
  AModifiers := UINT(LModInt);
  AVk := UINT(LVkInt);
  Result := True;
end;

class function TDeepBaseVoicePluginBridge.CollectReservedSingleKeyVks(
  const AHotKeys: TArray<string>): TArray<Word>;
var
  LList: TList<Word>;
  LValue, LChord: string;
  LMod, LVk: UINT;
  LW: Word;
begin
  LList := TList<Word>.Create;
  try
    for LValue in AHotKeys do
      for LChord in LValue.Split(['|']) do
        if TryParseHotKeyChord(LChord, LMod, LVk) and (LMod = 0) then
        begin
          LW := Word(LVk);
          if not LList.Contains(LW) then
            LList.Add(LW);
        end;
    Result := LList.ToArray;
  finally
    LList.Free;
  end;
end;

function TDeepBaseVoicePluginBridge.ParsePrimaryVk(const AHotKey: string): Word;
var
  LMod, LVk: UINT;
  LChords: TArray<string>;
begin
  Result := VK_F2;
  LChords := AHotKey.Split(['|']);
  if (Length(LChords) > 0) and TryParseHotKeyChord(LChords[0], LMod, LVk) then
    Result := Word(LVk);
end;

class function TDeepBaseVoicePluginBridge.TryInjectVoiceTextToWnd(AWnd: HWND;
  const AText: string; AReleaseVk: Word): Boolean;
var
  LThreadId, LCurThread: DWORD;
  LGuiInfo: TGUITHREADINFO;
  LFocusWnd, LRootWnd, LForeRoot: HWND;
  LInputs: array of TInput;
  I, N: Integer;
  LSent: UINT;
  LAttached: Boolean;
begin
  if AText = '' then
    Exit(True);

  if Assigned(GVoiceBridgeInjectTestHook) then
    Exit(GVoiceBridgeInjectTestHook(AWnd, AText));

  WaitForTriggerKeyReleased(AReleaseVk);

  if (AWnd = 0) or (not IsWindow(AWnd)) then
  begin
    AWnd := GetForegroundWindow;
    if AWnd = 0 then
      Exit(False);
  end;

  LRootWnd := GetAncestor(AWnd, GA_ROOT);
  if LRootWnd = 0 then
    LRootWnd := AWnd;
  LForeRoot := GetAncestor(GetForegroundWindow, GA_ROOT);
  if LForeRoot <> LRootWnd then
    SetForegroundWindow(AWnd);
  LForeRoot := GetAncestor(GetForegroundWindow, GA_ROOT);
  if LForeRoot <> LRootWnd then
    Exit(TryInjectViaCharMessages(AWnd, AText));

  LThreadId := GetWindowThreadProcessId(AWnd, nil);
  FillChar(LGuiInfo, SizeOf(LGuiInfo), 0);
  LGuiInfo.cbSize := SizeOf(LGuiInfo);
  if GetGUIThreadInfo(LThreadId, LGuiInfo) and (LGuiInfo.hwndFocus <> 0) then
    LFocusWnd := LGuiInfo.hwndFocus
  else
    LFocusWnd := AWnd;

  LCurThread := GetCurrentThreadId;
  LAttached := (LThreadId <> LCurThread) and
    AttachThreadInput(LCurThread, LThreadId, True);
  try
    if GetFocus <> LFocusWnd then
      SetFocus(LFocusWnd);
    if GetFocus = 0 then
      Exit(TryInjectViaCharMessages(AWnd, AText));

    N := Length(AText);
    SetLength(LInputs, N * 2);
    FillChar(LInputs[0], SizeOf(TInput) * N * 2, 0);
    for I := 0 to N - 1 do
    begin
      LInputs[I * 2].Itype := INPUT_KEYBOARD;
      LInputs[I * 2].ki.wVk := 0;
      LInputs[I * 2].ki.wScan := Word(AText[I + 1]);
      LInputs[I * 2].ki.dwFlags := KEYEVENTF_UNICODE;

      LInputs[I * 2 + 1].Itype := INPUT_KEYBOARD;
      LInputs[I * 2 + 1].ki.wVk := 0;
      LInputs[I * 2 + 1].ki.wScan := Word(AText[I + 1]);
      LInputs[I * 2 + 1].ki.dwFlags := KEYEVENTF_UNICODE or KEYEVENTF_KEYUP;
    end;
    LSent := SendInput(UINT(N * 2), LInputs[0], SizeOf(TInput));
    if LSent = UINT(N * 2) then
      Exit(True);
    if LSent <> 0 then
      Exit(False);
  finally
    if LAttached then
      AttachThreadInput(LCurThread, LThreadId, False);
  end;

  Result := TryInjectViaCharMessages(AWnd, AText);
end;

procedure TDeepBaseVoicePluginBridge.EnsureLazyComponents;
begin
  if FLazyReady or FShuttingDown then
    Exit;
  FEngine := TVoiceInputEngine.Create;
  if Assigned(FCaptureFactory) then
    FEngine.CaptureFactory := FCaptureFactory
  else
    FEngine.CaptureFactory :=
      function: IVoiceAudioCapture
      begin
        Result := TVoiceWinMMCaptureAdapter.Create(VOICE_SAMPLE_RATE);
      end;
  FEngine.PrimaryRecognizer := RecognizeViaPluginDll;
  FEngine.FallbackRecognizer := RecognizeViaLocalSapi;

  FOverlay := TDeepBaseVoiceOverlay.Create(FOwner);
  FOverlay.OnStopClick := HandleOverlayStop;
  FOverlay.OnCancelClick := HandleOverlayCancel;

  FPollTimer := TTimer.Create(FOwner);
  FPollTimer.Enabled := False;
  FPollTimer.Interval := 50;
  FPollTimer.OnTimer := PollTimerTick;

  if FCancelWnd = 0 then
    FCancelWnd := AllocateHWnd(CancelWndProc);

  FLazyReady := True;
end;

procedure TDeepBaseVoicePluginBridge.CancelWndProc(var Msg: TMessage);
begin
  if Msg.Msg = WM_HOTKEY then
  begin
    if Msg.WParam = ID_VOICE_BRIDGE_ESC then
    begin
      CancelVoiceInput;
      Msg.Result := 0;
      Exit;
    end;
    if Msg.WParam = ID_VOICE_BRIDGE_HOTKEY then
    begin
      ToggleVoiceInput;
      Msg.Result := 0;
      Exit;
    end;
  end;
  Msg.Result := DefWindowProc(FCancelWnd, Msg.Msg, Msg.WParam, Msg.LParam);
end;

procedure TDeepBaseVoicePluginBridge.RegisterCancelKey;
begin
  if FCancelRegistered or (FCancelWnd = 0) then
    Exit;
  FCancelRegistered := RegisterHotKey(FCancelWnd, ID_VOICE_BRIDGE_ESC, MOD_NOREPEAT, VK_ESCAPE);
end;

procedure TDeepBaseVoicePluginBridge.UnregisterCancelKey;
begin
  if FCancelRegistered and (FCancelWnd <> 0) then
    UnregisterHotKey(FCancelWnd, ID_VOICE_BRIDGE_ESC);
  FCancelRegistered := False;
end;

function TDeepBaseVoicePluginBridge.RegisterGlobalHotKey(const AHotKey: string): Boolean;
var
  LMod, LVk: UINT;
begin
  Result := False;
  if FShuttingDown then
    Exit;
  if Trim(AHotKey) <> '' then
    FVoiceHotKey := Trim(AHotKey);
  if not FVoiceHotKeyEnabled then
    Exit;
  if not TryParseHotKeyChord(FVoiceHotKey.Split(['|'])[0], LMod, LVk) then
    Exit;
  FTriggerVk := Word(LVk);
  if FCancelWnd = 0 then
    FCancelWnd := AllocateHWnd(CancelWndProc);
  UnregisterGlobalHotKey;
  FGlobalHotKeyRegistered := RegisterHotKey(FCancelWnd, ID_VOICE_BRIDGE_HOTKEY,
    LMod or MOD_NOREPEAT, LVk);
  Result := FGlobalHotKeyRegistered;
end;

procedure TDeepBaseVoicePluginBridge.UnregisterGlobalHotKey;
begin
  if FGlobalHotKeyRegistered and (FCancelWnd <> 0) then
    UnregisterHotKey(FCancelWnd, ID_VOICE_BRIDGE_HOTKEY);
  FGlobalHotKeyRegistered := False;
end;

function TDeepBaseVoicePluginBridge.DefaultCaptureExternalForegroundWnd: HWND;
var
  LWnd: HWND;
  LPid: DWORD;
begin
  LWnd := GetForegroundWindow;
  if LWnd = 0 then
    Exit(0);
  LPid := 0;
  GetWindowThreadProcessId(LWnd, @LPid);
  if LPid = GetCurrentProcessId then
    Exit(0);
  Result := LWnd;
end;

function TDeepBaseVoicePluginBridge.EvaluateHighAccuracyEntitlement: Boolean;
begin
  if Assigned(FOnCanUseOfflineHighAccuracy) then
    Result := FOnCanUseOfflineHighAccuracy()
  else
    Result := FFreeHostApp; // Fail-closed: defaults to False unless explicitly opted in.
end;

function TDeepBaseVoicePluginBridge.RecognizeViaPluginDll(const APCM16: TBytes;
  out AEngineName, AError: string): string;
var
  LReqObj, LRespObj: TJSONObject;
  LRoot: TJSONValue;
  LReqJson, LRespJson, LInvokeErr: string;
  LCallOk, LJsonOk, LUsedFb: Boolean;
begin
  Result := '';
  AEngineName := 'SenseVoice';
  AError := '';

  LReqObj := TJSONObject.Create;
  try
    LReqObj.AddPair('action', 'voice.transcribe_pcm16');
    LReqObj.AddPair('pcm16_b64', TNetEncoding.Base64.EncodeBytesToString(APCM16));
    LReqObj.AddPair('sample_rate', TJSONNumber.Create(VOICE_SAMPLE_RATE));
    LReqObj.AddPair('allow_high_accuracy', TJSONBool.Create(EvaluateHighAccuracyEntitlement));
    LReqJson := LReqObj.ToJSON;
  finally
    LReqObj.Free;
  end;

  LRespJson := '';
  LInvokeErr := '';
  if Assigned(FOnPluginInvokeHook) then
    LCallOk := FOnPluginInvokeHook(LReqJson, LRespJson, LInvokeErr)
  else if (UBPlugins <> nil) and UBPlugins.IsPluginLoaded(DEEP_VOICE_PLUGIN_ID) then
    LCallOk := UBPlugins.InvokePluginJson(DEEP_VOICE_PLUGIN_ID, LReqJson, LRespJson, LInvokeErr)
  else
  begin
    AError := '官方语音插件未加载，将退回系统识别';
    Exit;
  end;

  if not LCallOk then
  begin
    if LInvokeErr <> '' then
      AError := LInvokeErr
    else
      AError := '官方语音插件调用失败';
    Exit;
  end;

  LRoot := TJSONObject.ParseJSONValue(LRespJson);
  if (LRoot = nil) or (not (LRoot is TJSONObject)) then
  begin
    LRoot.Free;
    AError := '官方语音插件返回无效响应';
    Exit;
  end;
  try
    LRespObj := TJSONObject(LRoot);
    LJsonOk := False;
    LRespObj.TryGetValue<Boolean>('ok', LJsonOk);
    LRespObj.TryGetValue<string>('engine', AEngineName);
    LUsedFb := False;
    LRespObj.TryGetValue<Boolean>('fallback_used', LUsedFb);
    if not LJsonOk then
    begin
      LRespObj.TryGetValue<string>('error', AError);
      if AError = '' then
        AError := '离线语音识别失败';
      Exit;
    end;
    LRespObj.TryGetValue<string>('text', Result);
    Result := Trim(Result);
    if AEngineName = '' then
    begin
      if LUsedFb then
        AEngineName := 'SAPI'
      else
        AEngineName := 'SenseVoice';
    end;
  finally
    LRoot.Free;
  end;
end;

function TDeepBaseVoicePluginBridge.RecognizeViaLocalSapi(const APCM16: TBytes;
  out AEngineName, AError: string): string;
var
  LWavPath: string;
  LWavBytes: TBytes;
  LSapi: TDeepBaseSAPIASR;
begin
  Result := '';
  AEngineName := 'SAPI';
  AError := '';
  LWavPath := TPath.Combine(TPath.GetTempPath,
    Format('deepbase_voice_%d_%d.wav', [TThread.CurrentThread.ThreadID, TThread.GetTickCount64]));
  LSapi := nil;
  try
    try
      LWavBytes := TVoiceInputEngine.BuildWavBytes(APCM16, VOICE_SAMPLE_RATE);
      TFile.WriteAllBytes(LWavPath, LWavBytes);
      LSapi := TDeepBaseSAPIASR.Create;
      Result := Trim(LSapi.RecognizeWavFile(LWavPath, 15000));
      if Result = '' then
        AError := '系统语音识别未返回内容';
    except
      on E: Exception do
        AError := '系统语音识别不可用：' + E.Message;
    end;
  finally
    FreeAndNil(LSapi);
    try
      if TFile.Exists(LWavPath) then
        TFile.Delete(LWavPath);
    except
    end;
  end;
end;

procedure TDeepBaseVoicePluginBridge.ToggleVoiceInput;
var
  LErr: string;
  LAllowHi: Boolean;
begin
  if FShuttingDown or (not FVoiceHotKeyEnabled) then
    Exit;

  EnsureLazyComponents;
  if not Assigned(FEngine) then
    Exit;

  FTriggerVk := ParsePrimaryVk(FVoiceHotKey);
  case FEngine.State of
    vesIdle:
      begin
        LAllowHi := EvaluateHighAccuracyEntitlement;
        FEngine.AllowHighAccuracy := LAllowHi;
        if LAllowHi then
          FOverlay.SetEngineBadge('本地 · SenseVoice')
        else
          FOverlay.SetEngineBadge('系统 · SAPI 免费');

        if Assigned(FOnCaptureTargetWnd) then
          FTargetWnd := FOnCaptureTargetWnd()
        else
        begin
          FTargetWnd := DefaultCaptureExternalForegroundWnd;
          if FTargetWnd = 0 then
            FTargetWnd := GetForegroundWindow;
        end;

        if FEngine.StartRecording(LErr) then
        begin
          RegisterCancelKey;
          FPollTimer.Enabled := True;
          if (not LAllowHi) and (not FD1ToastShownThisSession) then
          begin
            FD1ToastShownThisSession := True;
            if FPureToolMode then
              NotifyStatus(VOICE_D1_QUIET_TOAST)
            else
              NotifyStatus(VOICE_D1_FALLBACK_TOAST);
          end;
          FOverlay.ShowRecording(FTargetWnd);
        end
        else
          FOverlay.ShowErrorToast(LErr);
      end;

    vesRecording:
      StopAndRecognize;

    vesRecognizing:
      ;
  end;
end;

procedure TDeepBaseVoicePluginBridge.StopAndRecognize;
var
  LBadge: string;
begin
  if FShuttingDown or (not Assigned(FEngine)) then
    Exit;
  if FEngine.State <> vesRecording then
    Exit;
  try
    UnregisterCancelKey;
    if Assigned(FPollTimer) then
      FPollTimer.Enabled := False;
    if FEngine.AllowHighAccuracy then
      LBadge := '本地 · SenseVoice'
    else
      LBadge := '系统 · SAPI 免费';
    if Assigned(FOverlay) then
      FOverlay.ShowRecognizing(LBadge);
    FEngine.StopAndRecognizeAsync(HandleRecognitionDone);
  except
    UnregisterCancelKey;
    raise;
  end;
end;

procedure TDeepBaseVoicePluginBridge.CancelVoiceInput;
begin
  UnregisterCancelKey;
  if Assigned(FPollTimer) then
    FPollTimer.Enabled := False;
  if Assigned(FEngine) then
    FEngine.CancelRecording;
  if Assigned(FOverlay) and (not FShuttingDown) then
    FOverlay.ShowInfoToast('已取消语音输入');
end;

procedure TDeepBaseVoicePluginBridge.PollTimerTick(Sender: TObject);
var
  LLevel: Single;
  LElapsed: Integer;
  LAutoStop: Boolean;
begin
  if FShuttingDown or (not Assigned(FEngine)) then
  begin
    UnregisterCancelKey;
    if Assigned(FPollTimer) then
      FPollTimer.Enabled := False;
    Exit;
  end;
  if not FEngine.PollAudio(LLevel, LElapsed, LAutoStop) then
  begin
    UnregisterCancelKey;
    FPollTimer.Enabled := False;
    Exit;
  end;
  FOverlay.UpdateAudio(LLevel, LElapsed);
  if LAutoStop then
    StopAndRecognize;
end;

procedure TDeepBaseVoicePluginBridge.HandleOverlayStop(Sender: TObject);
begin
  StopAndRecognize;
end;

procedure TDeepBaseVoicePluginBridge.HandleOverlayCancel(Sender: TObject);
begin
  CancelVoiceInput;
end;

function TDeepBaseVoicePluginBridge.FallbackCopyTextToClipboard(const AText: string): Boolean;
var
  I: Integer;
  LOpened: Boolean;
  LMem: HGLOBAL;
  LPtr: Pointer;
begin
  Result := False;
  if AText = '' then
    Exit;
  if Assigned(FOnBeforeClipboardWrite) then
    FOnBeforeClipboardWrite(True);
  LOpened := False;
  for I := 1 to 12 do
  begin
    if OpenClipboard(0) then
    begin
      LOpened := True;
      Break;
    end;
    Sleep(10);
  end;
  if not LOpened then
  begin
    if Assigned(FOnBeforeClipboardWrite) then
      FOnBeforeClipboardWrite(False);
    Exit;
  end;
  try
    EmptyClipboard;
    LMem := GlobalAlloc(GMEM_MOVEABLE, (Length(AText) + 1) * SizeOf(Char));
    if LMem = 0 then
      Exit;
    LPtr := GlobalLock(LMem);
    if LPtr = nil then
    begin
      GlobalFree(LMem);
      Exit;
    end;
    Move(AText[1], LPtr^, Length(AText) * SizeOf(Char));
    PWideChar(LPtr)[Length(AText)] := #0;
    GlobalUnlock(LMem);
    Result := SetClipboardData(CF_UNICODETEXT, LMem) <> 0;
    if not Result then
      GlobalFree(LMem);
  finally
    CloseClipboard;
    if (not Result) and Assigned(FOnBeforeClipboardWrite) then
      FOnBeforeClipboardWrite(False);
  end;
end;

procedure TDeepBaseVoicePluginBridge.HandleRecognitionDone(
  const AOutcome: TVoiceRecognitionOutcome);
var
  LText: string;
  LTarget: HWND;
begin
  if FShuttingDown then
    Exit;
  if AOutcome.TooShort then
  begin
    FOverlay.ShowInfoToast('按键时间太短，请按快捷键开始说话');
    Exit;
  end;
  if not AOutcome.Success then
  begin
    FOverlay.ShowErrorToast(AOutcome.ErrorMessage);
    Exit;
  end;
  LText := Trim(AOutcome.Text);
  if LText = '' then
  begin
    FOverlay.ShowInfoToast('未识别到语音内容');
    Exit;
  end;

  LTarget := FTargetWnd;
  if (LTarget <> 0) and (not IsWindow(LTarget)) then
    LTarget := 0;

  if TryInjectVoiceTextToWnd(LTarget, LText, FTriggerVk) then
  begin
    if (not FEngine.AllowHighAccuracy) and (not FPureToolMode) then
      FOverlay.ShowInfoToast(Format('已用系统识别输入 %d 字（离线高精 1.00 元）', [Length(LText)]))
    else
      FOverlay.ShowSuccessToast(Length(LText));
  end
  else if FallbackCopyTextToClipboard(LText) then
    FOverlay.ShowInfoToast(Format('已复制 %d 字，按 Ctrl+V 粘贴', [Length(LText)]))
  else
    FOverlay.ShowErrorToast('无法写入目标输入框');
end;

procedure TDeepBaseVoicePluginBridge.Shutdown;
begin
  if FShuttingDown then
    Exit;
  FShuttingDown := True;
  UnregisterCancelKey;
  UnregisterGlobalHotKey;
  if Assigned(FPollTimer) then
  begin
    FPollTimer.Enabled := False;
    FPollTimer.OnTimer := nil;
  end;
  if FCancelWnd <> 0 then
  begin
    DeallocateHWnd(FCancelWnd);
    FCancelWnd := 0;
  end;
  if Assigned(FEngine) then
    FEngine.Shutdown;
  if Assigned(FOverlay) then
  begin
    FOverlay.OnStopClick := nil;
    FOverlay.OnCancelClick := nil;
    FOverlay.HideOverlay;
  end;
  FreeAndNil(FEngine);
  if Assigned(FOverlay) and (FOwner = nil) then
    FreeAndNil(FOverlay)
  else
    FOverlay := nil;
  if Assigned(FPollTimer) and (FOwner = nil) then
    FreeAndNil(FPollTimer)
  else
    FPollTimer := nil;
  FLazyReady := False;
end;

end.
