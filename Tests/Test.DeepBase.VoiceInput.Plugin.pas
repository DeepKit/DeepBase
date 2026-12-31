{ ============================================================================
  Test.DeepBase.VoiceInput.Plugin - DUnitX Suite for Universal Voice Plugin

  Gate 0:
  1. 复用检查：现有最近邻是 Tests/Test.DeepBase.DllPlugin.pas（C-ABI DLL 验收测试）
     与 Tests/Test.DeepBase.Speech.ASR.SenseVoice.pas。
  2. 不复用理由：需集中覆盖 WO-20261230-DEEPBASE-VOICE-PLUGIN 新增纯核心状态机、
     HTTP-Range 断点续传模型下载器、D1 收费权益门禁、Esc 热键释放、剪贴板兜底、
     DeepVoiceInput.dll 验签防篡改与 96/192 DPI 浮窗 PNG 导出。
  3. 落位：DeepBase/Tests/Test.DeepBase.VoiceInput.Plugin.pas（匹配 Tests/ 目录）。
  ============================================================================ }

unit Test.DeepBase.VoiceInput.Plugin;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Hash,
  System.NetEncoding,
  System.JSON,
  System.Types,
  System.UITypes,
  Winapi.Windows,
  Winapi.Messages,
  Vcl.Controls,
  Vcl.Forms,
  DeepBase.VoiceInput.Engine,
  DeepBase.VoiceInput.ModelFetcher,
  DeepBase.VCL.VoiceInput.Overlay,
  DeepBase.VCL.VoiceInput.Bridge,
  DeepBase.Plugin,
  DeepBase.PluginManager,
  DeepBase.Plugins.Verifier,
  DeepBase.Plugin.OfficialKeys;

type
  [TestFixture]
  TTestDeepBaseVoiceInputPlugin = class
  private
    FTempDir: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_Engine_RmsWavAndVadSilenceAutoStop;
    [Test]
    procedure Test_Engine_MissingMicAndCorruptModelRejected;
    [Test]
    procedure Test_Engine_MissingModelFallbackToSapi;
    [Test]
    procedure Test_Engine_D1EntitlementSkipsHighAccuracy;
    [Test]
    procedure Test_ModelFetcher_RangeResumeAtomicReplaceAndCorruptReject;
    [Test]
    procedure Test_ModelFetcher_PortableIsolationAndPathTraversalReject;
    [Test]
    procedure Test_ModelFetcher_PartPathReparsePoint_Rejected;
    [Test]
    procedure Test_ModelFetcher_AbortStopsCleanly;
    [Test]
    procedure Test_Bridge_LazyInitEscCleanupInjectAndClipboardFallback;
    [Test]
    procedure Test_Bridge_ReservedKeysAndD1Toast;
    [Test]
    procedure Test_Overlay_NonActivatingFlagsDpiClampAndPngExport;
    [Test]
    procedure Test_SignedDll_FailClosedOnTamperedManifestOrBytes;
    [Test]
    procedure Test_VoicePlugin_UnsignedOnnxDll_RejectedFailClosed;
  end;

implementation

type
  TMockVoiceCapture = class(TInterfacedObject, IVoiceAudioCapture)
  private
    FPcm: TBytes;
    FFloats: TArray<Single>;
    FFailStart: Boolean;
    FRecording: Boolean;
    FLastErr: string;
  public
    constructor Create(const APcm: TBytes; const AFloats: TArray<Single> = nil;
      AFailStart: Boolean = False; const AErr: string = '');
    function StartRecording: Boolean;
    procedure StopRecording;
    function GetPCMData: TBytes;
    function GetFloatSamples: TArray<Single>;
    function IsRecording: Boolean;
    function LastError: string;
    function SampleRate: Integer;
  end;

{ TMockVoiceCapture }

constructor TMockVoiceCapture.Create(const APcm: TBytes;
  const AFloats: TArray<Single>; AFailStart: Boolean; const AErr: string);
begin
  inherited Create;
  FPcm := Copy(APcm);
  FFloats := Copy(AFloats);
  FFailStart := AFailStart;
  FLastErr := AErr;
end;

function TMockVoiceCapture.StartRecording: Boolean;
begin
  if FFailStart then
    Result := False
  else
  begin
    FRecording := True;
    Result := True;
  end;
end;

procedure TMockVoiceCapture.StopRecording;
begin
  FRecording := False;
end;

function TMockVoiceCapture.GetPCMData: TBytes;
begin
  Result := Copy(FPcm);
end;

function TMockVoiceCapture.GetFloatSamples: TArray<Single>;
begin
  Result := Copy(FFloats);
end;

function TMockVoiceCapture.IsRecording: Boolean;
begin
  Result := FRecording;
end;

function TMockVoiceCapture.LastError: string;
begin
  Result := FLastErr;
end;

function TMockVoiceCapture.SampleRate: Integer;
begin
  Result := VOICE_SAMPLE_RATE;
end;

procedure WaitFlag(var AFlag: Boolean; ATimeoutMs: Cardinal = 3000);
var
  LStart: UInt64;
begin
  LStart := GetTickCount64;
  while (not AFlag) and ((GetTickCount64 - LStart) < ATimeoutMs) do
  begin
    CheckSynchronize(10);
    Application.ProcessMessages;
    Sleep(5);
  end;
end;

function ReadClipText: string;
var
  LMem: HGLOBAL;
  LPtr: PWideChar;
  I: Integer;
  LDone: Boolean;
begin
  Result := '';
  LDone := False;
  I := 1;
  while (not LDone) and (I <= 20) do
  begin
    if OpenClipboard(0) then
    begin
      try
        LMem := GetClipboardData(CF_UNICODETEXT);
        if LMem <> 0 then
        begin
          LPtr := GlobalLock(LMem);
          if LPtr <> nil then
          try
            Result := string(LPtr);
          finally
            GlobalUnlock(LMem);
          end;
        end;
        LDone := True;
      finally
        CloseClipboard;
      end;
    end
    else
      Sleep(10);
    Inc(I);
  end;
end;

{ TTestDeepBaseVoiceInputPlugin }

procedure TTestDeepBaseVoiceInputPlugin.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetTempPath,
    'deepbase_voice_test_' + IntToStr(GetCurrentProcessId) + '_' + IntToStr(GetTickCount64));
  ForceDirectories(FTempDir);
end;

procedure TTestDeepBaseVoiceInputPlugin.TearDown;
begin
  ClearVoiceBridgeInjectTestHook;
  if (FTempDir <> '') and TDirectory.Exists(FTempDir) then
  try
    TDirectory.Delete(FTempDir, True);
  except
  end;
end;

procedure TTestDeepBaseVoiceInputPlugin.Test_Engine_RmsWavAndVadSilenceAutoStop;
var
  LSilence, LSine, LVadBuf: TArray<Single>;
  LPcm, LWav: TBytes;
  LVad: TVoiceVadDetector;
  I: Integer;
  LAutoStop: Boolean;
begin
  SetLength(LSilence, 800);
  SetLength(LSine, 800);
  for I := 0 to High(LSine) do
    LSine[I] := 0.5 * Sin(I * 0.25);
  Assert.AreEqual(Single(0.0), TVoiceInputEngine.ComputeRmsLevel(LSilence));
  Assert.IsTrue(TVoiceInputEngine.ComputeRmsLevel(LSine) > 0.3);

  SetLength(LPcm, 16000);
  LWav := TVoiceInputEngine.BuildWavBytes(LPcm, VOICE_SAMPLE_RATE);
  Assert.AreEqual(44 + Length(LPcm), Length(LWav));
  Assert.AreEqual(Ord('R'), Integer(LWav[0]));
  Assert.AreEqual(Ord('F'), Integer(LWav[3]));
  Assert.AreEqual(Ord('W'), Integer(LWav[8]));
  Assert.AreEqual(Ord('d'), Integer(LWav[36]));

  LVad := TVoiceVadDetector.Create(-40.0, 100.0, 16000, 0.3);
  try
    // 1 loud frame followed by 3 silent frames -> auto-stop = True
    SetLength(LVadBuf, LVad.FrameSize * 4);
    for I := 0 to LVad.FrameSize - 1 do
      LVadBuf[I] := 0.4;
    Assert.IsFalse(LVad.ProcessFrame(LVadBuf, 0, LVad.FrameSize));
    Assert.IsFalse(LVad.ProcessFrame(LVadBuf, LVad.FrameSize, LVad.FrameSize));
    Assert.IsFalse(LVad.ProcessFrame(LVadBuf, LVad.FrameSize * 2, LVad.FrameSize));
    LAutoStop := LVad.ProcessFrame(LVadBuf, LVad.FrameSize * 3, LVad.FrameSize);
    Assert.IsTrue(LAutoStop);
  finally
    LVad.Free;
  end;
end;

procedure TTestDeepBaseVoiceInputPlugin.Test_Engine_MissingMicAndCorruptModelRejected;
var
  LEngine: TVoiceInputEngine;
  LErr, LBadDir: string;
begin
  LEngine := TVoiceInputEngine.Create;
  try
    LEngine.CaptureFactory :=
      function: IVoiceAudioCapture
      begin
        Result := TMockVoiceCapture.Create(nil, nil, True, '未检测到麦克风');
      end;
    Assert.IsFalse(LEngine.StartRecording(LErr));
    Assert.IsTrue(Pos('麦克风', LErr) > 0);
    Assert.AreEqual(vesIdle, LEngine.State);
  finally
    LEngine.Free;
  end;

  LBadDir := TPath.Combine(FTempDir, 'corrupt_model');
  ForceDirectories(LBadDir);
  TFile.WriteAllText(TPath.Combine(LBadDir, 'model.int8.onnx'), 'tiny-bad');
  TFile.WriteAllText(TPath.Combine(LBadDir, 'tokens.txt'), 'a');
  Assert.IsFalse(TVoiceInputEngine.HasValidSenseVoiceDir(LBadDir));
end;

procedure TTestDeepBaseVoiceInputPlugin.Test_Engine_MissingModelFallbackToSapi;
var
  LEngine: TVoiceInputEngine;
  LPcm: TBytes;
  LDone: Boolean;
  LOut: TVoiceRecognitionOutcome;
  LErr: string;
begin
  SetLength(LPcm, 16000);
  LEngine := TVoiceInputEngine.Create;
  try
    LEngine.CaptureFactory :=
      function: IVoiceAudioCapture
      begin
        Result := TMockVoiceCapture.Create(LPcm);
      end;
    LEngine.PrimaryRecognizer :=
      function(const APCM16: TBytes; out AEngineName, AError: string): string
      begin
        AEngineName := 'SenseVoice';
        AError := '未找到离线 SenseVoice 模型';
        Result := '';
      end;
    LEngine.FallbackRecognizer :=
      function(const APCM16: TBytes; out AEngineName, AError: string): string
      begin
        AEngineName := 'SAPI';
        AError := '';
        Result := '系统识别兜底';
      end;
    LDone := False;
    Assert.IsTrue(LEngine.StartRecording(LErr));
    LEngine.StopAndRecognizeAsync(
      procedure(const ARes: TVoiceRecognitionOutcome)
      begin
        LOut := ARes;
        LDone := True;
      end);
    WaitFlag(LDone, 3000);
    Assert.IsTrue(LDone and LOut.Success and LOut.UsedFallback);
    Assert.AreEqual('SAPI', LOut.EngineName);
    Assert.AreEqual('系统识别兜底', LOut.Text);
  finally
    LEngine.Free;
  end;
end;

procedure TTestDeepBaseVoiceInputPlugin.Test_Engine_D1EntitlementSkipsHighAccuracy;
var
  LEngine: TVoiceInputEngine;
  LPcm: TBytes;
  LDone, LPrimaryCalled: Boolean;
  LOut: TVoiceRecognitionOutcome;
  LErr: string;
begin
  SetLength(LPcm, 16000);
  LPrimaryCalled := False;
  LEngine := TVoiceInputEngine.Create;
  try
    LEngine.AllowHighAccuracy := False;
    LEngine.CaptureFactory :=
      function: IVoiceAudioCapture
      begin
        Result := TMockVoiceCapture.Create(LPcm);
      end;
    LEngine.PrimaryRecognizer :=
      function(const APCM16: TBytes; out AEngineName, AError: string): string
      begin
        LPrimaryCalled := True;
        AEngineName := 'SenseVoice';
        AError := '';
        Result := '不应被调用';
      end;
    LEngine.FallbackRecognizer :=
      function(const APCM16: TBytes; out AEngineName, AError: string): string
      begin
        AEngineName := 'SAPI';
        AError := '';
        Result := '免费系统模式';
      end;
    LDone := False;
    Assert.IsTrue(LEngine.StartRecording(LErr));
    LEngine.StopAndRecognizeAsync(
      procedure(const ARes: TVoiceRecognitionOutcome)
      begin
        LOut := ARes;
        LDone := True;
      end);
    WaitFlag(LDone, 3000);
    Assert.IsFalse(LPrimaryCalled);
    Assert.IsTrue(LDone and LOut.Success and LOut.UsedFallback);
    Assert.AreEqual('免费系统模式', LOut.Text);
  finally
    LEngine.Free;
  end;
end;

procedure TTestDeepBaseVoiceInputPlugin.Test_ModelFetcher_RangeResumeAtomicReplaceAndCorruptReject;
var
  LFetcher: TDeepBaseSharedModelFetcher;
  LPayload, LPart: TBytes;
  LSpec: TModelAssetSpec;
  LRes: TModelFetchResult;
  LTargetDir: string;
begin
  LTargetDir := TPath.Combine(FTempDir, 'shared_models');
  ForceDirectories(LTargetDir);
  LPayload := TEncoding.UTF8.GetBytes('0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ');
  LPart := Copy(LPayload, 0, 10);
  TFile.WriteAllBytes(TPath.Combine(LTargetDir, 'model.int8.onnx.part'), LPart);

  LSpec.FileName := 'model.int8.onnx';
  LSpec.Url := 'https://deepkit.top/models/model.int8.onnx';
  LSpec.ExpectedSha256 := LowerCase(THashSHA2.GetHashString(TEncoding.UTF8.GetString(LPayload),
    THashSHA2.TSHA2Version.SHA256));
  LSpec.ExpectedBytes := Length(LPayload);

  LFetcher := TDeepBaseSharedModelFetcher.Create(5000, 2);
  try
    LFetcher.RangeTransport :=
      function(const AUrl: string; AStartByte: Int64; AOutStream: TStream;
        const AIsAborted: TFunc<Boolean>; const AOnBytes: TProc<Int64, Int64>;
        out AStatusCode: Integer; out ATotalBytes: Int64; out AError: string): Boolean
      begin
        Assert.AreEqual(Int64(10), AStartByte);
        AStatusCode := 206;
        ATotalBytes := Length(LPayload);
        AOutStream.WriteBuffer(LPayload[10], Length(LPayload) - 10);
        AError := '';
        Result := True;
      end;
    LRes := LFetcher.FetchAssets(LTargetDir, [LSpec]);
    Assert.IsTrue(LRes.Success);
    Assert.AreEqual(Int64(10), LRes.ResumedBytes);
    Assert.AreEqual(1, LRes.FilesVerified);
    Assert.IsTrue(TFile.Exists(TPath.Combine(LTargetDir, 'model.int8.onnx')));
    Assert.IsFalse(TFile.Exists(TPath.Combine(LTargetDir, 'model.int8.onnx.part')));

    // Corrupt update must reject and leave existing valid target untouched.
    LSpec.ExpectedSha256 := StringOfChar('a', 64);
    LSpec.FileName := 'tokens.txt';
    LSpec.ExpectedBytes := 5;
    LFetcher.RangeTransport :=
      function(const AUrl: string; AStartByte: Int64; AOutStream: TStream;
        const AIsAborted: TFunc<Boolean>; const AOnBytes: TProc<Int64, Int64>;
        out AStatusCode: Integer; out ATotalBytes: Int64; out AError: string): Boolean
      var
        LBad: TBytes;
      begin
        LBad := TEncoding.UTF8.GetBytes('WRONG');
        AStatusCode := 200;
        ATotalBytes := Length(LBad);
        AOutStream.WriteBuffer(LBad[0], Length(LBad));
        AError := '';
        Result := True;
      end;
    LRes := LFetcher.FetchAssets(LTargetDir, [LSpec]);
    Assert.IsFalse(LRes.Success);
    Assert.IsFalse(TFile.Exists(TPath.Combine(LTargetDir, 'tokens.txt')));
    Assert.IsFalse(TFile.Exists(TPath.Combine(LTargetDir, 'tokens.txt.part')));
    Assert.IsTrue(TFile.Exists(TPath.Combine(LTargetDir, 'model.int8.onnx')));
  finally
    LFetcher.Free;
  end;
end;

procedure TTestDeepBaseVoiceInputPlugin.Test_ModelFetcher_PortableIsolationAndPathTraversalReject;
var
  LPortDir: string;
begin
  LPortDir := TPath.Combine(FTempDir, 'portable_app');
  ForceDirectories(LPortDir);
  TFile.WriteAllText(TPath.Combine(LPortDir, 'portable.flag'), '1');
  Assert.AreEqual(
    TPath.Combine(LPortDir, 'data\models\sensevoice'),
    TDeepBaseSharedModelFetcher.ResolveModelTargetDir(LPortDir));

  Assert.IsFalse(TDeepBaseSharedModelFetcher.IsSafeAssetFileName('../evil.onnx'));
  Assert.IsFalse(TDeepBaseSharedModelFetcher.IsSafeAssetFileName('sub/model.onnx'));
  Assert.IsFalse(TDeepBaseSharedModelFetcher.IsSafeAssetFileName('NUL'));
  Assert.IsFalse(TDeepBaseSharedModelFetcher.IsSafeAssetFileName('CON.txt'));
  Assert.IsFalse(TDeepBaseSharedModelFetcher.IsSafeAssetFileName('COM1.onnx'));
  Assert.IsFalse(TDeepBaseSharedModelFetcher.IsSafeAssetFileName('model.onnx.'));
  Assert.IsFalse(TDeepBaseSharedModelFetcher.IsSafeAssetFileName('model.onnx '));
  Assert.IsTrue(TDeepBaseSharedModelFetcher.IsSafeAssetFileName('model.int8.onnx'));
  Assert.IsFalse(TDeepBaseSharedModelFetcher.IsAllowedDownloadUrl('http://example.com/a.onnx'));
  Assert.IsTrue(TDeepBaseSharedModelFetcher.IsAllowedDownloadUrl('https://deepkit.top/a.onnx'));

  // Junction/reparse-point guard on AtomicReplaceFile and FetchAssets
  var LRealDir := TPath.Combine(FTempDir, 'real_target');
  var LJuncDir := TPath.Combine(FTempDir, 'junc_target');
  ForceDirectories(LRealDir);
  if not CreateSymbolicLink(PChar(LJuncDir), PChar(LRealDir), 1) then
  begin
    // Fallback: NTFS junction via mklink /J (requires no admin!)
    var LSi: TStartupInfo;
    var LPi: TProcessInformation;
    var LCmd: string;
    ZeroMemory(@LSi, SizeOf(LSi));
    LSi.cb := SizeOf(LSi);
    LSi.dwFlags := STARTF_USESHOWWINDOW;
    LSi.wShowWindow := SW_HIDE;
    LCmd := Format('cmd.exe /c mklink /J "%s" "%s"', [LJuncDir, LRealDir]);
    if CreateProcessW(nil, PChar(LCmd), nil, nil, False, CREATE_NO_WINDOW, nil, nil, LSi, LPi) then
    begin
      WaitForSingleObject(LPi.hProcess, 5000);
      CloseHandle(LPi.hThread);
      CloseHandle(LPi.hProcess);
    end;
  end;
  if TDirectory.Exists(LJuncDir) then
  begin
    Assert.IsTrue(TDeepBaseSharedModelFetcher.HasReparsePointOnPathOrAncestors(LJuncDir),
      'Junction directory must be detected as reparse point');
    var LStage := TPath.Combine(FTempDir, 'stage.bin');
    TFile.WriteAllText(LStage, 'data');
    var LErrStr: string := '';
    Assert.IsFalse(TDeepBaseSharedModelFetcher.AtomicReplaceFile(LStage, TPath.Combine(LJuncDir, 'a.onnx'), LErrStr),
      'AtomicReplaceFile must reject junction target');
  end;
end;

procedure TTestDeepBaseVoiceInputPlugin.Test_ModelFetcher_PartPathReparsePoint_Rejected;
var
  LTargetDir, LOutsideDir, LPartPath, LVictimFile, LCmd: string;
  LSi: TStartupInfo;
  LPi: TProcessInformation;
  LFetcher: TDeepBaseSharedModelFetcher;
  LSpec: TModelAssetSpec;
  LRes: TModelFetchResult;
begin
  LTargetDir := TPath.Combine(FTempDir, 'part_reparse_target');
  LOutsideDir := TPath.Combine(FTempDir, 'part_reparse_outside');
  ForceDirectories(LTargetDir);
  ForceDirectories(LOutsideDir);
  LVictimFile := TPath.Combine(LOutsideDir, 'victim.txt');
  TFile.WriteAllText(LVictimFile, 'keep');
  LPartPath := TPath.Combine(LTargetDir, 'tokens.txt.part');

  ZeroMemory(@LSi, SizeOf(LSi));
  LSi.cb := SizeOf(LSi);
  LSi.dwFlags := STARTF_USESHOWWINDOW;
  LSi.wShowWindow := SW_HIDE;
  LCmd := Format('cmd.exe /c mklink /J "%s" "%s"', [LPartPath, LOutsideDir]);
  if CreateProcessW(nil, PChar(LCmd), nil, nil, False, CREATE_NO_WINDOW, nil, nil, LSi, LPi) then
  begin
    WaitForSingleObject(LPi.hProcess, 5000);
    CloseHandle(LPi.hThread);
    CloseHandle(LPi.hProcess);
  end;
  Assert.IsTrue(TDeepBaseSharedModelFetcher.HasReparsePointOnPathOrAncestors(LPartPath),
    'Pre-planted .part junction must be created and detected');

  LSpec.FileName := 'tokens.txt';
  LSpec.Url := 'https://deepkit.top/models/tokens.txt';
  LSpec.ExpectedSha256 := LowerCase(THashSHA2.GetHashString('hello'));
  LSpec.ExpectedBytes := 5;
  LFetcher := TDeepBaseSharedModelFetcher.Create(2000, 1);
  try
    LFetcher.RangeTransport :=
      function(const AUrl: string; AStartByte: Int64; AOutStream: TStream;
        const AIsAborted: TFunc<Boolean>; const AOnBytes: TProc<Int64, Int64>;
        out AStatusCode: Integer; out ATotalBytes: Int64; out AError: string): Boolean
      var
        LB: TBytes;
      begin
        LB := TEncoding.UTF8.GetBytes('hello');
        AStatusCode := 200;
        ATotalBytes := Length(LB);
        AOutStream.WriteBuffer(LB[0], Length(LB));
        AError := '';
        Result := True;
      end;
    LRes := LFetcher.FetchAssets(LTargetDir, [LSpec]);
    Assert.IsFalse(LRes.Success, 'FetchAssets must fail closed on .part reparse point');
    Assert.AreEqual('keep', TFile.ReadAllText(LVictimFile));
  finally
    LFetcher.Free;
  end;
end;

procedure TTestDeepBaseVoiceInputPlugin.Test_ModelFetcher_AbortStopsCleanly;
var
  LFetcher: TDeepBaseSharedModelFetcher;
  LSpec: TModelAssetSpec;
  LRes: TModelFetchResult;
begin
  LSpec.FileName := 'model.int8.onnx';
  LSpec.Url := 'https://deepkit.top/models/model.int8.onnx';
  LSpec.ExpectedSha256 := StringOfChar('0', 64);
  LSpec.ExpectedBytes := 100;

  LFetcher := TDeepBaseSharedModelFetcher.Create(2000, 1);
  try
    LFetcher.Abort;
    LRes := LFetcher.FetchAssets(TPath.Combine(FTempDir, 'abort_dir'), [LSpec]);
    Assert.IsFalse(LRes.Success);
    Assert.IsTrue(LRes.Aborted);
  finally
    LFetcher.Free;
  end;
end;

procedure TTestDeepBaseVoiceInputPlugin.Test_Bridge_LazyInitEscCleanupInjectAndClipboardFallback;
var
  LBridge: TDeepBaseVoicePluginBridge;
  LPcm: TBytes;
  LInjected: string;
  LDone: Boolean;
begin
  SetLength(LPcm, 16000);
  LBridge := TDeepBaseVoicePluginBridge.Create(nil);
  try
    Assert.IsFalse(LBridge.IsLazyInitialized);
    Assert.IsFalse(LBridge.FreeHostApp, 'FreeHostApp must default to False (fail-closed)');
    // Unassigned callback with FreeHostApp=False must fail closed (allow_high_accuracy=False)
    LBridge.CaptureFactory :=
      function: IVoiceAudioCapture
      begin
        Result := TMockVoiceCapture.Create(LPcm);
      end;
    LBridge.ToggleVoiceInput;
    Assert.IsTrue(LBridge.IsLazyInitialized);
    Assert.IsFalse(LBridge.Engine.AllowHighAccuracy, 'Unassigned entitlement callback must fail closed');
    LBridge.CancelVoiceInput;
    Assert.IsFalse(LBridge.IsCancelKeyRegistered);
    LBridge.FreeHostApp := True;
    LBridge.OnPluginInvokeHook :=
      function(const AActionJson: string; out ARespJson, AError: string): Boolean
      begin
        ARespJson := '{"ok":true,"text":"插件直输成功","engine":"SenseVoice","fallback_used":false}';
        AError := '';
        Result := True;
      end;

    LInjected := '';
    LDone := False;
    SetVoiceBridgeInjectTestHook(
      function(ATargetWnd: HWND; const AText: string): Boolean
      begin
        LInjected := AText;
        LDone := True;
        Result := True;
      end);
    try
      LBridge.ToggleVoiceInput;
      Assert.AreEqual(vesRecording, LBridge.Engine.State);
      LBridge.ToggleVoiceInput;
      WaitFlag(LDone, 3000);
      Assert.IsFalse(LBridge.IsCancelKeyRegistered);
      Assert.AreEqual('插件直输成功', LInjected);
      Assert.AreEqual(vosToastSuccess, LBridge.Overlay.State);
    finally
      ClearVoiceBridgeInjectTestHook;
    end;

    LDone := False;
    SetVoiceBridgeInjectTestHook(
      function(ATargetWnd: HWND; const AText: string): Boolean
      begin
        LDone := True;
        Result := False;
      end);
    try
      LBridge.ToggleVoiceInput;
      LBridge.ToggleVoiceInput;
      WaitFlag(LDone, 3000);
      Assert.AreEqual(vosToastInfo, LBridge.Overlay.State);
      Assert.AreEqual('插件直输成功', ReadClipText);
    finally
      ClearVoiceBridgeInjectTestHook;
    end;
  finally
    LBridge.Free;
  end;
end;

procedure TTestDeepBaseVoiceInputPlugin.Test_Bridge_ReservedKeysAndD1Toast;
var
  LVks: TArray<Word>;
  LBridge: TDeepBaseVoicePluginBridge;
  LStatusMsg: string;
begin
  LVks := TDeepBaseVoicePluginBridge.CollectReservedSingleKeyVks(['0+113', '2+192', '0+115']);
  Assert.AreEqual(Integer(2), Integer(Length(LVks)));
  Assert.AreEqual(Word(113), LVks[0]);
  Assert.AreEqual(Word(115), LVks[1]);

  LStatusMsg := '';
  LBridge := TDeepBaseVoicePluginBridge.Create(nil);
  try
    LBridge.CaptureFactory :=
      function: IVoiceAudioCapture
      begin
        Result := TMockVoiceCapture.Create(nil);
      end;
    LBridge.OnCanUseOfflineHighAccuracy :=
      function: Boolean
      begin
        Result := False;
      end;
    LBridge.OnStatusMessage :=
      procedure(AMsg: string)
      begin
        LStatusMsg := AMsg;
      end;
    LBridge.ToggleVoiceInput;
    LBridge.CancelVoiceInput;
    Assert.IsFalse(LBridge.Engine.AllowHighAccuracy);
    Assert.IsTrue(Pos('1.00 元', LStatusMsg) > 0);
  finally
    LBridge.Free;
  end;
end;

procedure TTestDeepBaseVoiceInputPlugin.Test_Overlay_NonActivatingFlagsDpiClampAndPngExport;
const
  CDpis: array[0..3] of Integer = (96, 144, 192, 240);
  CThemes: array[0..1] of string = ('deeparw-indigo', 'admin-graphite');
  CThemeTags: array[0..1] of string = ('light', 'dark');
var
  LOverlay: TDeepBaseVoiceOverlay;
  LR96, LR192: TRect;
  LSize: TSize;
  LPng, LEvidDir: string;
  LBytes: TBytes;
  I, J, LDpi: Integer;
  LPx: TAlphaColor;
begin
  LEvidDir := TPath.Combine(ExtractFilePath(ParamStr(0)), 'evidence_ui');
  ForceDirectories(LEvidDir);
  LOverlay := TDeepBaseVoiceOverlay.Create(nil);
  try
    Assert.IsFalse(csOpaque in LOverlay.ControlStyle, 'Overlay must NOT have csOpaque');
    Assert.AreEqual(NativeInt(1), NativeInt(LOverlay.Perform(WM_ERASEBKGND, 0, 0)));
    Assert.AreEqual(NativeInt(MA_NOACTIVATE), NativeInt(LOverlay.Perform(WM_MOUSEACTIVATE, 0, 0)));
    Assert.IsTrue((GetWindowLongPtr(LOverlay.Handle, GWL_EXSTYLE) and WS_EX_NOACTIVATE) <> 0);
    Assert.IsTrue((GetWindowLongPtr(LOverlay.Handle, GWL_EXSTYLE) and WS_EX_LAYERED) <> 0,
      Format('Overlay must have WS_EX_LAYERED (exStyle=0x%x)', [GetWindowLongPtr(LOverlay.Handle, GWL_EXSTYLE)]));
    Assert.AreEqual(NativeUInt(0), NativeUInt(GetClassLongPtr(LOverlay.Handle, GCL_STYLE) and CS_DROPSHADOW),
      'Overlay must NOT have CS_DROPSHADOW');

    LR96 := LOverlay.ComputeOverlayRectForWorkarea(Rect(0, 0, 1920, 1040), Rect(0, 0, 1920, 1040), 96);
    Assert.AreEqual(328, LR96.Width);
    Assert.AreEqual(62, LR96.Height);

    LR192 := LOverlay.ComputeOverlayRectForWorkarea(Rect(0, 0, 3840, 2080), Rect(0, 0, 3840, 2080), 192);
    Assert.AreEqual(656, LR192.Width);
    Assert.AreEqual(124, LR192.Height);

    for I := 0 to High(CThemes) do
      for J := 0 to High(CDpis) do
      begin
        LDpi := CDpis[J];
        LSize := LOverlay.GetOverlaySize(LDpi);
        LOverlay.SetThemeOverride(CThemes[I]);
        LPng := TPath.Combine(LEvidDir, Format('voice_%s_%ddpi.png', [CThemeTags[I], LDpi]));
        Assert.IsTrue(LOverlay.RenderShowcaseToPng(LPng, CThemes[I], LDpi, vosRecording, '', 5, 0.7));
        LBytes := TFile.ReadAllBytes(LPng);
        Assert.IsTrue((Length(LBytes) > 2000) and (LBytes[0] = $89) and (LBytes[1] = $50));

        // Verify live DIBSection back-buffer 4 corners are strictly (0,0,0,0) (Alpha=0)
        LPx := LOverlay.SampleBackBufferPixel(0, 0, LDpi);
        Assert.AreEqual<Cardinal>(0, Cardinal(LPx),
          Format('%s %d dpi TL corner must be 0x00000000', [CThemeTags[I], LDpi]));
        LPx := LOverlay.SampleBackBufferPixel(LSize.cx - 1, 0, LDpi);
        Assert.AreEqual<Cardinal>(0, Cardinal(LPx),
          Format('%s %d dpi TR corner must be 0x00000000', [CThemeTags[I], LDpi]));
        LPx := LOverlay.SampleBackBufferPixel(0, LSize.cy - 1, LDpi);
        Assert.AreEqual<Cardinal>(0, Cardinal(LPx),
          Format('%s %d dpi BL corner must be 0x00000000', [CThemeTags[I], LDpi]));
        LPx := LOverlay.SampleBackBufferPixel(LSize.cx - 1, LSize.cy - 1, LDpi);
        Assert.AreEqual<Cardinal>(0, Cardinal(LPx),
          Format('%s %d dpi BR corner must be 0x00000000', [CThemeTags[I], LDpi]));

        // Hit-test button rects must be positive and strictly inside layered bounds
        Assert.IsTrue((LOverlay.StopButtonRect.Width > 0) and (LOverlay.StopButtonRect.Left >= 0) and
          (LOverlay.StopButtonRect.Right <= LSize.cx) and (LOverlay.StopButtonRect.Bottom <= LSize.cy));
        Assert.IsTrue((LOverlay.CancelButtonRect.Width > 0) and (LOverlay.CancelButtonRect.Left >= 0) and
          (LOverlay.CancelButtonRect.Right <= LSize.cx) and (LOverlay.CancelButtonRect.Bottom <= LSize.cy));
      end;

    // Exercise live UpdateLayeredWindow submission path without stealing focus
    LOverlay.ShowRecording(0);
    Assert.AreEqual<Cardinal>(0, Cardinal(LOverlay.SampleBackBufferPixel(0, 0, LOverlay.CurrentPPI)));
    LOverlay.HideOverlay;
  finally
    LOverlay.Free;
  end;
end;

procedure TTestDeepBaseVoiceInputPlugin.Test_SignedDll_FailClosedOnTamperedManifestOrBytes;
var
  LPluginsDir, LDllPath, LManifestPath, LReason: string;
  LVerifier: TSignedManifestDllTrustVerifier;
begin
  LPluginsDir := TPath.Combine(FTempDir, 'Plugins');
  ForceDirectories(LPluginsDir);
  LDllPath := TPath.Combine(LPluginsDir, 'DeepVoiceInput.dll');
  LManifestPath := TPath.Combine(LPluginsDir, 'plugins.manifest.json');
  TFile.WriteAllText(LDllPath, 'not-a-signed-dll');
  TFile.WriteAllText(LManifestPath, '{"schema_version":1,"plugins":{},"signature":"BAD"}');

  LVerifier := TSignedManifestDllTrustVerifier.Create(LManifestPath, 1);
  LVerifier.AddTrustedKey(DEEPKIT_OFFICIAL_PLUGIN_KEY_ID, DEEPKIT_OFFICIAL_PLUGIN_PUB_PEM);
  Assert.IsFalse(LVerifier.VerifyDllTrust(LDllPath, LReason));
  Assert.IsTrue(LReason <> '');
end;

procedure TTestDeepBaseVoiceInputPlugin.Test_VoicePlugin_UnsignedOnnxDll_RejectedFailClosed;
var
  LPluginsSrc, LSharedDir, LFakeOnnx, LFakeModel, LFakeTokens: string;
  LCreatedShared, LCreatedOnnx, LCreatedModel, LCreatedTokens: Boolean;
  LMgr: TDeepBasePluginManager;
  LVerifier: TSignedManifestDllTrustVerifier;
  LPcm: TBytes;
  LReqJson, LRespJson, LErr: string;
  LPluginId: TGUID;
begin
  LPluginsSrc := TPath.Combine(ExtractFilePath(ParamStr(0)), 'Plugins\Win64\VoiceInput');
  Assert.IsTrue(TFile.Exists(TPath.Combine(LPluginsSrc, 'DeepVoiceInput.dll')),
    'DeepVoiceInput.dll fixture must be present in Plugins\Win64\VoiceInput');
  Assert.AreEqual(NativeUInt(0), NativeUInt(GetModuleHandleW('onnxruntime.dll')),
    'onnxruntime.dll must not be preloaded before unsigned-DLL rejection test');

  LSharedDir := TVoiceInputEngine.ResolveSharedModelDir;
  LCreatedShared := not TDirectory.Exists(LSharedDir);
  LFakeOnnx := TPath.Combine(LSharedDir, 'onnxruntime.dll');
  LFakeModel := TPath.Combine(LSharedDir, 'model.int8.onnx');
  LFakeTokens := TPath.Combine(LSharedDir, 'tokens.txt');
  Assert.IsFalse(TFile.Exists(LFakeOnnx),
    'Shared model dir must not already contain onnxruntime.dll during isolated VM test');

  LCreatedOnnx := False;
  LCreatedModel := False;
  LCreatedTokens := False;
  ForceDirectories(LSharedDir);
  try
    // Copy an unsigned valid Win64 DLL (DeepVoiceInput.dll) without any manifest entry for onnxruntime.dll.
    TFile.Copy(TPath.Combine(LPluginsSrc, 'DeepVoiceInput.dll'), LFakeOnnx, False);
    LCreatedOnnx := True;
    if not TFile.Exists(LFakeModel) then
    begin
      TFile.WriteAllText(LFakeModel, 'dummy-model');
      LCreatedModel := True;
    end;
    if not TFile.Exists(LFakeTokens) then
    begin
      TFile.WriteAllText(LFakeTokens, 'a 0');
      LCreatedTokens := True;
    end;

    LPluginId := StringToGUID('{4C8E2F1A-7B63-4D52-9E0A-1F3B5D7C9A2E}');
    LMgr := TDeepBasePluginManager.Create(LPluginsSrc, nil);
    try
      LVerifier := TSignedManifestDllTrustVerifier.Create(
        TPath.Combine(LPluginsSrc, 'plugins.manifest.json'), 1);
      LVerifier.AddTrustedKey(DEEPKIT_OFFICIAL_PLUGIN_KEY_ID, DEEPKIT_OFFICIAL_PLUGIN_PUB_PEM);
      LMgr.DllTrustVerifier := LVerifier;
      LMgr.LoadAllPlugins;
      Assert.IsTrue(LMgr.IsPluginLoaded(LPluginId), 'DeepVoiceInput.dll must load');

      SetLength(LPcm, 3200);
      LReqJson := Format(
        '{"action":"voice.transcribe_pcm16","pcm16_b64":"%s","sample_rate":16000,"allow_high_accuracy":true}',
        [TNetEncoding.Base64.EncodeBytesToString(LPcm)]);
      LMgr.InvokePluginJson(LPluginId, LReqJson, LRespJson, LErr);
      Assert.AreEqual(NativeUInt(0), NativeUInt(GetModuleHandleW('onnxruntime.dll')),
        'Unsigned onnxruntime.dll without signed manifest MUST NOT be loaded');
    finally
      LMgr.Free;
    end;
  finally
    if LCreatedOnnx and TFile.Exists(LFakeOnnx) then
      TFile.Delete(LFakeOnnx);
    if LCreatedModel and TFile.Exists(LFakeModel) then
      TFile.Delete(LFakeModel);
    if LCreatedTokens and TFile.Exists(LFakeTokens) then
      TFile.Delete(LFakeTokens);
    if LCreatedShared and TDirectory.Exists(LSharedDir) then
      TDirectory.Delete(LSharedDir, True);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDeepBaseVoiceInputPlugin);

end.
