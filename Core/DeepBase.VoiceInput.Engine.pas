{ ============================================================================
  DeepBase.VoiceInput.Engine - Pure Core Offline Speech State Machine

  Gate 0:
  1. 复用检查：现有最近邻是 DeepLaunch/src/Core/VoiceInputEngine.pas:TVoiceInputEngine、
     Features/DeepBase.Speech.VAD.pas:TDeepBaseSpeechVAD 与 Features/DeepBase.Speech.Audio.WinMM.pas。
  2. 不复用理由：原 VoiceInputEngine.pas 耦合在 DeepLaunch 单品仓内且直接引用 Features 层
     WinMM/SAPI/Inference 单元；为遵守 DeepBaseCore 零 VCL/FMX/Winapi/FireDAC/Features
     分层纪律并同时供给商业宿主插件与开源 DeepInput 深触直编，须提炼纯 RTL 核心状态机。
  3. 落位：DeepBase/Core/DeepBase.VoiceInput.Engine.pas（核心纯逻辑层，供 DeepBaseCore.dpk
     集成与跨端复用）。
  ============================================================================ }

unit DeepBase.VoiceInput.Engine;

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs;

const
  DEEP_VOICE_PLUGIN_ID: TGUID = '{4C8E2F1A-7B63-4D52-9E0A-1F3B5D7C9A2E}';
  DEEP_VOICE_PLUGIN_NAME = 'DeepVoiceInput';
  DEEP_VOICE_PLUGIN_VERSION = '1.0.0';
  DEEP_VOICE_DEFAULT_HOTKEY = '0+113'; // F2
  VOICE_SAMPLE_RATE = 16000;
  VOICE_MIN_PCM_BYTES = 8000;          // 0.25s @ 16kHz PCM16 mono
  VOICE_DEFAULT_MAX_SECONDS = 60;
  VOICE_VAD_THRESHOLD_DB = -40.0;
  VOICE_VAD_FRAME_MS = 100.0;
  VOICE_VAD_SILENCE_SECONDS = 1.8;
  VOICE_MIN_MODEL_FILE_BYTES = 1024;

type
  TVoiceEngineState = (vesIdle, vesRecording, vesRecognizing);

  TVoiceRecognitionOutcome = record
    Success: Boolean;
    Text: string;
    EngineName: string;
    ErrorMessage: string;
    TooShort: Boolean;
    UsedFallback: Boolean;
  end;

  /// <summary>
  /// Pure Core audio capture contract (WinMM / mock / cross-platform adapters implement this).
  /// </summary>
  IVoiceAudioCapture = interface
    ['{8F4D2A19-6C3E-4B71-A0D2-5E9C7B1F4382}']
    function StartRecording: Boolean;
    procedure StopRecording;
    function GetPCMData: TBytes;
    function GetFloatSamples: TArray<Single>;
    function IsRecording: Boolean;
    function LastError: string;
    function SampleRate: Integer;
  end;

  TVoiceDoneCallback = reference to procedure(const AOutcome: TVoiceRecognitionOutcome);
  TVoiceCaptureFactory = reference to function: IVoiceAudioCapture;
  TVoiceRecognizeHook = reference to function(const APCM16: TBytes;
    out AEngineName, AError: string): string;
  TVoiceBackendRecognizeFunc = reference to function(const APCM16: TBytes;
    out AEngineName, AError: string): Boolean;
  TVoiceOnnxLoader = reference to function: Boolean;

  /// <summary>
  /// Pure-math frame VAD detector (zero external Dependencies).
  /// Triggers True once speech exceeds threshold and then stays silent for ASilenceSeconds.
  /// </summary>
  TVoiceVadDetector = class
  private
    FThreshold: Double;
    FSilenceFrames: Integer;
    FFrameSize: Integer;
    FMaxSilenceFrames: Integer;
    FTriggered: Boolean;
  public
    constructor Create(AThresholdDb: Double = VOICE_VAD_THRESHOLD_DB;
      AFrameMs: Double = VOICE_VAD_FRAME_MS;
      ASampleRate: Integer = VOICE_SAMPLE_RATE;
      ASilenceSeconds: Double = VOICE_VAD_SILENCE_SECONDS);
    function ProcessFrame(const ASamples: TArray<Single>;
      AOffset, ACount: Integer): Boolean;
    procedure Reset;
    property FrameSize: Integer read FFrameSize;
    property Triggered: Boolean read FTriggered;
  end;

  /// <summary>
  /// Thread-safe, pure Core offline speech state machine with lazy warmup,
  /// SenseVoice -> SAPI fallback, D1 entitlement gating, and safe cancellation.
  /// </summary>
  TVoiceInputEngine = class
  private
    FLock: TCriticalSection;
    FState: TVoiceEngineState;
    FCapture: IVoiceAudioCapture;
    FVAD: TVoiceVadDetector;
    FVadProcessedSamples: Integer;
    FRecordStartAt: TDateTime;
    FMaxRecordSeconds: Integer;
    FAutoStopSilence: Boolean;
    FAllowHighAccuracy: Boolean;
    FModelDirOverride: string;
    FSessionGen: Integer;
    FActiveWorkers: Integer;
    FShuttingDown: Boolean;
    FWarmupStarted: Boolean;
    FCaptureFactory: TVoiceCaptureFactory;
    FRecognizeHook: TVoiceRecognizeHook;
    FPrimaryRecognizer: TVoiceRecognizeHook;
    FFallbackRecognizer: TVoiceRecognizeHook;
    FOnWarmUp: TProc;
    FOnnxLoader: TVoiceOnnxLoader;

    function GetState: TVoiceEngineState;
    function RecognizeWithFallback(const APCM16: TBytes): TVoiceRecognitionOutcome;
    procedure WaitActiveWorkers(ATimeoutMs: Cardinal);
  public
    constructor Create;
    destructor Destroy; override;

    class function ComputeRmsLevel(const ASamples: TArray<Single>): Single; static;
    class function BuildWavBytes(const APCM16: TBytes;
      ASampleRate: Integer = VOICE_SAMPLE_RATE): TBytes; static;
    class function IsPortableModeActive(const AExeDir: string = ''): Boolean; static;
    class function ResolveSharedModelDir(const AExeDir: string = '';
      const ACustomRoot: string = ''): string; static;
    class function HasValidSenseVoiceDir(const ADir: string;
      AMinModelBytes: Int64 = VOICE_MIN_MODEL_FILE_BYTES): Boolean; static;
    class function FindSenseVoiceModelDir(const AExeDir: string = '';
      const AOverrideDir: string = ''): string; static;
    class function FindOnnxRuntimePath(const AExeDir: string = '';
      const AModelDir: string = ''): string; static;

    procedure WarmUpAsync;
    function StartRecording(out AError: string): Boolean;
    function PollAudio(out ALevel: Single; out AElapsedSec: Integer;
      out AShouldAutoStop: Boolean): Boolean;
    procedure StopAndRecognizeAsync(const AOnDone: TVoiceDoneCallback);
    procedure CancelRecording;
    procedure Shutdown;

    property State: TVoiceEngineState read GetState;
    property MaxRecordSeconds: Integer read FMaxRecordSeconds write FMaxRecordSeconds;
    property AutoStopSilence: Boolean read FAutoStopSilence write FAutoStopSilence;
    property AllowHighAccuracy: Boolean read FAllowHighAccuracy write FAllowHighAccuracy;
    property ModelDirOverride: string read FModelDirOverride write FModelDirOverride;
    property CaptureFactory: TVoiceCaptureFactory read FCaptureFactory write FCaptureFactory;
    property RecognizeHook: TVoiceRecognizeHook read FRecognizeHook write FRecognizeHook;
    property PrimaryRecognizer: TVoiceRecognizeHook read FPrimaryRecognizer write FPrimaryRecognizer;
    property FallbackRecognizer: TVoiceRecognizeHook read FFallbackRecognizer write FFallbackRecognizer;
    property OnWarmUp: TProc read FOnWarmUp write FOnWarmUp;
    property OnnxLoader: TVoiceOnnxLoader read FOnnxLoader write FOnnxLoader;
  end;

implementation

uses
  System.Math,
  System.IOUtils;

type
  TWavHeader = packed record
    RiffTag: Cardinal;
    RiffSize: Cardinal;
    WaveTag: Cardinal;
    FmtTag: Cardinal;
    FmtSize: Cardinal;
    AudioFormat: Word;
    NumChannels: Word;
    SampleRate: Cardinal;
    ByteRate: Cardinal;
    BlockAlign: Word;
    BitsPerSample: Word;
    DataTag: Cardinal;
    DataSize: Cardinal;
  end;

{ TVoiceVadDetector }

constructor TVoiceVadDetector.Create(AThresholdDb, AFrameMs: Double;
  ASampleRate: Integer; ASilenceSeconds: Double);
begin
  inherited Create;
  FThreshold := Power(10.0, AThresholdDb / 20.0);
  FFrameSize := Max(1, Round(ASampleRate * AFrameMs / 1000.0));
  FMaxSilenceFrames := Max(1, Round(ASilenceSeconds / (AFrameMs / 1000.0)));
  Reset;
end;

function TVoiceVadDetector.ProcessFrame(const ASamples: TArray<Single>;
  AOffset, ACount: Integer): Boolean;
var
  I, LEnd: Integer;
  LSum, LRms: Double;
begin
  Result := False;
  if (ACount <= 0) or (AOffset < 0) or (AOffset >= Length(ASamples)) then
    Exit;
  LEnd := Min(Length(ASamples), AOffset + ACount);
  if LEnd <= AOffset then
    Exit;

  LSum := 0.0;
  for I := AOffset to LEnd - 1 do
    LSum := LSum + ASamples[I] * ASamples[I];
  LRms := Sqrt(LSum / (LEnd - AOffset));

  if LRms >= FThreshold then
  begin
    FTriggered := True;
    FSilenceFrames := 0;
  end
  else if FTriggered then
  begin
    Inc(FSilenceFrames);
    Result := FSilenceFrames >= FMaxSilenceFrames;
  end;
end;

procedure TVoiceVadDetector.Reset;
begin
  FSilenceFrames := 0;
  FTriggered := False;
end;

{ TVoiceInputEngine }

constructor TVoiceInputEngine.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FState := vesIdle;
  FMaxRecordSeconds := VOICE_DEFAULT_MAX_SECONDS;
  FAutoStopSilence := True;
  FAllowHighAccuracy := True;
end;

destructor TVoiceInputEngine.Destroy;
begin
  Shutdown;
  FreeAndNil(FLock);
  inherited Destroy;
end;

function TVoiceInputEngine.GetState: TVoiceEngineState;
begin
  FLock.Enter;
  try
    Result := FState;
  finally
    FLock.Leave;
  end;
end;

class function TVoiceInputEngine.ComputeRmsLevel(const ASamples: TArray<Single>): Single;
var
  I, N, LCount: Integer;
  LSum, LRms: Double;
begin
  LCount := Length(ASamples);
  N := Min(800, LCount);
  if N <= 0 then
    Exit(0.0);
  LSum := 0.0;
  for I := LCount - N to LCount - 1 do
    LSum := LSum + ASamples[I] * ASamples[I];
  LRms := Sqrt(LSum / N);
  if LRms < 1e-6 then
    Exit(0.0);
  LRms := 20.0 * Log10(LRms);
  if LRms <= -52.0 then
    Result := 0.0
  else if LRms >= -6.0 then
    Result := 1.0
  else
    Result := Power((LRms + 52.0) / 46.0, 0.85);
end;

class function TVoiceInputEngine.BuildWavBytes(const APCM16: TBytes;
  ASampleRate: Integer): TBytes;
var
  LHeader: TWavHeader;
begin
  LHeader.RiffTag := $46464952; // 'RIFF'
  LHeader.RiffSize := 36 + Cardinal(Length(APCM16));
  LHeader.WaveTag := $45564157; // 'WAVE'
  LHeader.FmtTag := $20746D66;  // 'fmt '
  LHeader.FmtSize := 16;
  LHeader.AudioFormat := 1;     // PCM
  LHeader.NumChannels := 1;     // Mono
  LHeader.SampleRate := Cardinal(ASampleRate);
  LHeader.ByteRate := Cardinal(ASampleRate * 2);
  LHeader.BlockAlign := 2;
  LHeader.BitsPerSample := 16;
  LHeader.DataTag := $61746164; // 'data'
  LHeader.DataSize := Cardinal(Length(APCM16));

  SetLength(Result, SizeOf(LHeader) + Length(APCM16));
  Move(LHeader, Result[0], SizeOf(LHeader));
  if Length(APCM16) > 0 then
    Move(APCM16[0], Result[SizeOf(LHeader)], Length(APCM16));
end;

class function TVoiceInputEngine.IsPortableModeActive(const AExeDir: string): Boolean;
var
  LDir: string;
begin
  LDir := Trim(AExeDir);
  if LDir = '' then
    LDir := ExtractFileDir(ParamStr(0));
  Result := (LDir <> '') and TFile.Exists(TPath.Combine(LDir, 'portable.flag'));
end;

class function TVoiceInputEngine.ResolveSharedModelDir(const AExeDir,
  ACustomRoot: string): string;
var
  LBaseDir, LLocalApp: string;
begin
  if Trim(ACustomRoot) <> '' then
    Exit(ExcludeTrailingPathDelimiter(Trim(ACustomRoot)));

  LBaseDir := Trim(AExeDir);
  if LBaseDir = '' then
    LBaseDir := ExtractFileDir(ParamStr(0));
  if IsPortableModeActive(LBaseDir) then
    Exit(TPath.Combine(LBaseDir, 'data\models\sensevoice'));

  if TDirectory.Exists('D:\ProgramData\SenseVoice') then
    Exit('D:\ProgramData\SenseVoice');

  LLocalApp := Trim(GetEnvironmentVariable('LOCALAPPDATA'));
  if LLocalApp <> '' then
    Exit(TPath.Combine(LLocalApp, 'DeepKit\SharedModels\SenseVoice'));

  Result := TPath.Combine(LBaseDir, 'data\models\sensevoice');
end;

class function TVoiceInputEngine.HasValidSenseVoiceDir(const ADir: string;
  AMinModelBytes: Int64): Boolean;
var
  LModelPath, LTokensPath: string;
  LModelSize, LTokensSize: Int64;
begin
  Result := False;
  if (Trim(ADir) = '') or (not TDirectory.Exists(ADir)) then
    Exit;
  LModelPath := TPath.Combine(ADir, 'model.int8.onnx');
  LTokensPath := TPath.Combine(ADir, 'tokens.txt');
  if (not TFile.Exists(LModelPath)) or (not TFile.Exists(LTokensPath)) then
    Exit;
  try
    LModelSize := TFile.GetSize(LModelPath);
    LTokensSize := TFile.GetSize(LTokensPath);
  except
    Exit(False);
  end;
  Result := (LModelSize >= Max(1, AMinModelBytes)) and (LTokensSize > 0);
end;

class function TVoiceInputEngine.FindSenseVoiceModelDir(const AExeDir,
  AOverrideDir: string): string;
var
  LBaseDir, LParentDir, LLocalApp, LDir: string;
  LCandidates: TArray<string>;
begin
  Result := '';
  if HasValidSenseVoiceDir(AOverrideDir) then
    Exit(ExcludeTrailingPathDelimiter(Trim(AOverrideDir)));

  LBaseDir := Trim(AExeDir);
  if LBaseDir = '' then
    LBaseDir := ExtractFileDir(ParamStr(0));

  if IsPortableModeActive(LBaseDir) then
  begin
    LDir := TPath.Combine(LBaseDir, 'data\models\sensevoice');
    if HasValidSenseVoiceDir(LDir) then
      Exit(LDir);
    LDir := TPath.Combine(LBaseDir, 'models\sensevoice');
    if HasValidSenseVoiceDir(LDir) then
      Exit(LDir);
    Exit('');
  end;

  LParentDir := '';
  if LBaseDir <> '' then
    LParentDir := TPath.GetDirectoryName(ExcludeTrailingPathDelimiter(LBaseDir));
  LLocalApp := Trim(GetEnvironmentVariable('LOCALAPPDATA'));

  LCandidates := TArray<string>.Create(
    TPath.Combine(LBaseDir, 'data\models\sensevoice'),
    TPath.Combine(LBaseDir, 'models\sensevoice'),
    'D:\ProgramData\SenseVoice');

  if LLocalApp <> '' then
    LCandidates := LCandidates + [TPath.Combine(LLocalApp, 'DeepKit\SharedModels\SenseVoice')];
  if LParentDir <> '' then
    LCandidates := LCandidates + [TPath.Combine(LParentDir, 'DeepInput\models\sensevoice')];
  LCandidates := LCandidates + [
    'D:\Programs\DeepInput\models\sensevoice',
    'D:\_Progs\02Business\DeepInput\bin\models\sensevoice'
  ];

  for LDir in LCandidates do
    if HasValidSenseVoiceDir(LDir) then
      Exit(LDir);
end;

class function TVoiceInputEngine.FindOnnxRuntimePath(const AExeDir,
  AModelDir: string): string;
var
  LBaseDir, LParentDir, LLocalApp, LCand: string;
  LCandidates: TArray<string>;
begin
  Result := '';
  LBaseDir := Trim(AExeDir);
  if LBaseDir = '' then
    LBaseDir := ExtractFileDir(ParamStr(0));

  LCandidates := nil;
  if Trim(AModelDir) <> '' then
    LCandidates := LCandidates + [TPath.Combine(Trim(AModelDir), 'onnxruntime.dll')];
  LCandidates := LCandidates + [TPath.Combine(LBaseDir, 'onnxruntime.dll')];

  if not IsPortableModeActive(LBaseDir) then
  begin
    LParentDir := '';
    if LBaseDir <> '' then
      LParentDir := TPath.GetDirectoryName(ExcludeTrailingPathDelimiter(LBaseDir));
    LLocalApp := Trim(GetEnvironmentVariable('LOCALAPPDATA'));
    LCandidates := LCandidates + ['D:\ProgramData\SenseVoice\onnxruntime.dll'];
    if LLocalApp <> '' then
      LCandidates := LCandidates + [TPath.Combine(LLocalApp, 'DeepKit\SharedModels\SenseVoice\onnxruntime.dll')];
    if LParentDir <> '' then
      LCandidates := LCandidates + [TPath.Combine(LParentDir, 'DeepInput\onnxruntime.dll')];
    LCandidates := LCandidates + [
      'D:\Programs\DeepInput\onnxruntime.dll',
      'D:\_Progs\02Business\DeepInput\bin\onnxruntime.dll'
    ];
  end;

  for LCand in LCandidates do
    if (Trim(LCand) <> '') and TFile.Exists(LCand) then
      Exit(LCand);
end;

procedure TVoiceInputEngine.WarmUpAsync;
var
  LShouldStart: Boolean;
  LWarmProc: TProc;
begin
  FLock.Enter;
  try
    LShouldStart := (not FShuttingDown) and (not FWarmupStarted) and
      FAllowHighAccuracy and (not Assigned(FRecognizeHook)) and Assigned(FOnWarmUp);
    LWarmProc := FOnWarmUp;
    if LShouldStart then
    begin
      FWarmupStarted := True;
      TInterlocked.Increment(FActiveWorkers);
    end;
  finally
    FLock.Leave;
  end;
  if not LShouldStart then
    Exit;

  TThread.CreateAnonymousThread(
    procedure
    begin
      try
        try
          if Assigned(LWarmProc) then
            LWarmProc();
        except
        end;
      finally
        TInterlocked.Decrement(FActiveWorkers);
      end;
    end).Start;
end;

function TVoiceInputEngine.StartRecording(out AError: string): Boolean;
var
  LCapture: IVoiceAudioCapture;
  LVad: TVoiceVadDetector;
  LFactory: TVoiceCaptureFactory;
begin
  Result := False;
  AError := '';
  FLock.Enter;
  try
    if FShuttingDown then
    begin
      AError := '语音引擎正在关闭';
      Exit;
    end;
    if FState <> vesIdle then
    begin
      AError := '语音会话进行中';
      Exit;
    end;
    LFactory := FCaptureFactory;
  finally
    FLock.Leave;
  end;

  if not Assigned(LFactory) then
  begin
    AError := '未绑定录音采集设备';
    Exit;
  end;

  LCapture := LFactory();
  if not Assigned(LCapture) then
  begin
    AError := '无法初始化录音设备';
    Exit;
  end;
  if not LCapture.StartRecording then
  begin
    AError := Trim(LCapture.LastError);
    if AError = '' then
      AError := '无法打开麦克风，请检查系统录音权限';
    Exit;
  end;

  FLock.Enter;
  try
    if FShuttingDown or (FState <> vesIdle) then
    begin
      LCapture.StopRecording;
      AError := '语音会话状态已变更';
      Exit;
    end;
    LVad := TVoiceVadDetector.Create(
      VOICE_VAD_THRESHOLD_DB, VOICE_VAD_FRAME_MS, VOICE_SAMPLE_RATE, VOICE_VAD_SILENCE_SECONDS);
    FreeAndNil(FVAD);
    FVAD := LVad;
    FCapture := LCapture;
    FVadProcessedSamples := 0;
    FRecordStartAt := Now;
    FState := vesRecording;
    Inc(FSessionGen);
    Result := True;
  finally
    FLock.Leave;
  end;

  if Result then
    WarmUpAsync;
end;

function TVoiceInputEngine.PollAudio(out ALevel: Single; out AElapsedSec: Integer;
  out AShouldAutoStop: Boolean): Boolean;
var
  LSamples: TArray<Single>;
  LCount: Integer;
  LElapsed: Double;
begin
  ALevel := 0.0;
  AElapsedSec := 0;
  AShouldAutoStop := False;
  Result := False;

  FLock.Enter;
  try
    if (FState <> vesRecording) or (not Assigned(FCapture)) then
      Exit;
    Result := True;
    LElapsed := (Now - FRecordStartAt) * 86400.0;
    if LElapsed < 0.0 then
      LElapsed := 0.0;
    AElapsedSec := Round(LElapsed);
    if (FMaxRecordSeconds > 0) and (LElapsed >= FMaxRecordSeconds) then
    begin
      AShouldAutoStop := True;
      Exit;
    end;

    LSamples := FCapture.GetFloatSamples;
    LCount := Length(LSamples);
    if FAutoStopSilence and Assigned(FVAD) and (LCount >= FVadProcessedSamples + FVAD.FrameSize) then
    begin
      while FVadProcessedSamples + FVAD.FrameSize <= LCount do
      begin
        if FVAD.ProcessFrame(LSamples, FVadProcessedSamples, FVAD.FrameSize) then
        begin
          AShouldAutoStop := True;
          Break;
        end;
        Inc(FVadProcessedSamples, FVAD.FrameSize);
      end;
    end;
    ALevel := ComputeRmsLevel(LSamples);
  finally
    FLock.Leave;
  end;
end;

function TVoiceInputEngine.RecognizeWithFallback(const APCM16: TBytes): TVoiceRecognitionOutcome;
var
  LHook, LPrimary, LFallback: TVoiceRecognizeHook;
  LAllowHi: Boolean;
  LEngineName, LPrimaryErr, LFallbackErr, LText: string;
begin
  Result := Default(TVoiceRecognitionOutcome);
  FLock.Enter;
  try
    LHook := FRecognizeHook;
    LPrimary := FPrimaryRecognizer;
    LFallback := FFallbackRecognizer;
    LAllowHi := FAllowHighAccuracy;
  finally
    FLock.Leave;
  end;

  if Assigned(LHook) then
  begin
    LText := Trim(LHook(APCM16, LEngineName, LPrimaryErr));
    Result.EngineName := LEngineName;
    if LPrimaryErr <> '' then
    begin
      Result.Success := False;
      Result.ErrorMessage := LPrimaryErr;
    end
    else
    begin
      Result.Success := True;
      Result.Text := LText;
    end;
    Exit;
  end;

  LPrimaryErr := '';
  if LAllowHi and Assigned(LPrimary) then
  begin
    try
      LText := Trim(LPrimary(APCM16, LEngineName, LPrimaryErr));
      if (LPrimaryErr = '') and (LText <> '') then
      begin
        Result.Success := True;
        Result.Text := LText;
        if LEngineName <> '' then
          Result.EngineName := LEngineName
        else
          Result.EngineName := 'SenseVoice';
        Result.UsedFallback := False;
        Exit;
      end;
      if (LPrimaryErr = '') and (LText = '') then
      begin
        Result.Success := True;
        Result.Text := '';
        Result.EngineName := 'SenseVoice';
        Exit;
      end;
    except
      on E: Exception do
        LPrimaryErr := E.Message;
    end;
  end;

  if Assigned(LFallback) then
  begin
    try
      LFallbackErr := '';
      LText := Trim(LFallback(APCM16, LEngineName, LFallbackErr));
      if (LFallbackErr = '') and (LText <> '') then
      begin
        Result.Success := True;
        Result.Text := LText;
        if LEngineName <> '' then
          Result.EngineName := LEngineName
        else
          Result.EngineName := 'SAPI';
        Result.UsedFallback := True;
        Exit;
      end;
      if (not LAllowHi) and (LFallbackErr = '') then
      begin
        Result.Success := True;
        Result.Text := '';
        Result.EngineName := 'SAPI';
        Result.UsedFallback := True;
        Exit;
      end;
    except
      on E: Exception do
        LFallbackErr := E.Message;
    end;
  end
  else
    LFallbackErr := '未配置可用的离线或系统语音识别后端';

  Result.Success := False;
  Result.UsedFallback := not LAllowHi;
  if (not LAllowHi) then
    Result.ErrorMessage := LFallbackErr
  else if LPrimaryErr <> '' then
    Result.ErrorMessage := '离线识别失败：' + LPrimaryErr
  else
    Result.ErrorMessage := LFallbackErr;
end;

procedure TVoiceInputEngine.StopAndRecognizeAsync(const AOnDone: TVoiceDoneCallback);
var
  LPcm: TBytes;
  LCapture: IVoiceAudioCapture;
  LGen: Integer;
  LOutcome: TVoiceRecognitionOutcome;
begin
  LCapture := nil;
  FLock.Enter;
  try
    if FState <> vesRecording then
      Exit;
    LCapture := FCapture;
    FCapture := nil;
    FreeAndNil(FVAD);
    Inc(FSessionGen);
    LGen := FSessionGen;
    FState := vesIdle;
  finally
    FLock.Leave;
  end;

  LPcm := nil;
  if Assigned(LCapture) then
  begin
    LCapture.StopRecording;
    LPcm := LCapture.GetPCMData;
    LCapture := nil;
  end;

  if Length(LPcm) < VOICE_MIN_PCM_BYTES then
  begin
    LOutcome := Default(TVoiceRecognitionOutcome);
    LOutcome.TooShort := True;
    if Assigned(AOnDone) then
      AOnDone(LOutcome);
    Exit;
  end;

  FLock.Enter;
  try
    if FShuttingDown then
      Exit;
    FState := vesRecognizing;
    TInterlocked.Increment(FActiveWorkers);
  finally
    FLock.Leave;
  end;

  TThread.CreateAnonymousThread(
    procedure
    var
      LRes: TVoiceRecognitionOutcome;
      LShouldDeliver: Boolean;
    begin
      try
        try
          LRes := RecognizeWithFallback(LPcm);
        except
          on E: Exception do
          begin
            LRes := Default(TVoiceRecognitionOutcome);
            LRes.Success := False;
            LRes.ErrorMessage := '识别异常：' + E.Message;
          end;
        end;

        LShouldDeliver := False;
        FLock.Enter;
        try
          if (not FShuttingDown) and (FSessionGen = LGen) then
          begin
            FState := vesIdle;
            LShouldDeliver := True;
          end;
        finally
          FLock.Leave;
        end;

        if LShouldDeliver and Assigned(AOnDone) then
          TThread.Queue(nil,
            procedure
            var
              LStillAlive: Boolean;
            begin
              FLock.Enter;
              try
                LStillAlive := (not FShuttingDown) and (FSessionGen = LGen);
              finally
                FLock.Leave;
              end;
              if LStillAlive then
                AOnDone(LRes);
            end);
      finally
        TInterlocked.Decrement(FActiveWorkers);
      end;
    end).Start;
end;

procedure TVoiceInputEngine.CancelRecording;
var
  LCapture: IVoiceAudioCapture;
begin
  LCapture := nil;
  FLock.Enter;
  try
    Inc(FSessionGen);
    LCapture := FCapture;
    FCapture := nil;
    FreeAndNil(FVAD);
    FState := vesIdle;
  finally
    FLock.Leave;
  end;

  if Assigned(LCapture) then
    LCapture.StopRecording;
end;

procedure TVoiceInputEngine.WaitActiveWorkers(ATimeoutMs: Cardinal);
var
  LDeadline: UInt64;
begin
  LDeadline := TThread.GetTickCount64 + ATimeoutMs;
  while (TInterlocked.CompareExchange(FActiveWorkers, 0, 0) > 0) and
        (TThread.GetTickCount64 < LDeadline) do
    Sleep(10);
end;

procedure TVoiceInputEngine.Shutdown;
begin
  FLock.Enter;
  try
    if FShuttingDown then
      Exit;
    FShuttingDown := True;
  finally
    FLock.Leave;
  end;

  CancelRecording;
  WaitActiveWorkers(2000);

  FLock.Enter;
  try
    FreeAndNil(FVAD);
    FCapture := nil;
  finally
    FLock.Leave;
  end;
end;

end.
