{ ============================================================================
  DeepBase.Speech.ASR.SenseVoice
  ---------------------------------------------------------------------------
  Version     : 1.0
  Description : SenseVoice offline ASR backend. Loads the SenseVoice ONNX model
                via DeepBase.Inference and performs:
                  PCM16 → FBank 80-dim → LFR stacking (7/6 → 560-dim)
                  → CMVN normalization → ONNX inference → CTC greedy decode
                Supports batch recognition and simulated streaming (partial
                decode every configurable interval).
  Model       : model.int8.onnx + tokens.txt (sherpa-onnx format)
  Languages   : zh / en / yue / ja / ko / auto
  ============================================================================ }

unit DeepBase.Speech.ASR.SenseVoice;

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.Math,
  DeepBase.Inference.Types,
  DeepBase.Speech.Types,
  DeepBase.Speech.FBank,
  DeepBase.Speech.VAD;

type
  TDeepBaseSenseVoiceASR = class(TInterfacedObject, ISpeechRecognizerEx)
  private
    FFBank: TFBankExtractor;
    FSession: IInferenceSession;
    FModelDir: string;
    FTokens: TArray<string>;
    FNegMean: TArray<Single>;
    FInvStddev: TArray<Single>;
    FAvailable: Boolean;
    FStatusError: string;
    FLanguage: string;
    FUseITN: Boolean;

    procedure EnsureInitialized;
    function FindModelDir: string;
    procedure LoadTokens;
    procedure ParseCMVN;
    function LanguageToInt(const ALanguage: string): Integer;
    function ExtractFeatures(const APCM16: TBytes): TArray<TArray<Single>>;
    function ApplyLFR(const AFrames: TArray<TArray<Single>>): TArray<TArray<Single>>;
    procedure ApplyCMVN(var AFeatures: TArray<TArray<Single>>);
    function RunInference(const AFeatures: TArray<TArray<Single>>;
      ALanguage: Integer): TArray<Single>;
    function DecodeCTC(const ALogits: TArray<Single>;
      ATimeSteps, AVocabSize: Integer): string;
    function RecognizeInternal(const APCM16: TBytes): string;
  public
    constructor Create;
    destructor Destroy; override;

    { ISpeechRecognizer }
    function CheckStatus(out AError: string): Boolean;
    function Recognize(const AAudio: TSpeechAudioData;
      const AOptions: TSpeechRecognitionOptions): TSpeechRecognitionResult;

    { ISpeechRecognizerEx }
    function IsAvailable: Boolean;
    function Kind: TASRBackendKind;
    function SupportsBatch: Boolean;
    function SupportsStreaming: Boolean;
    procedure LoadGrammar(const AWords: TArray<string>);

    property ModelDir: string read FModelDir write FModelDir;
  end;

const
  SENSEVOICE_STREAM_SAMPLE_RATE = 16000;
  SENSEVOICE_STREAM_BYTES_PER_SAMPLE = SizeOf(SmallInt);
  SENSEVOICE_STREAM_BYTES_PER_SEC =
    SENSEVOICE_STREAM_SAMPLE_RATE * SENSEVOICE_STREAM_BYTES_PER_SAMPLE; // 32000
  SENSEVOICE_STREAM_DEFAULT_INTERVAL_MS = 500;
  SENSEVOICE_STREAM_DEFAULT_VAD_DB = -40.0;
  SENSEVOICE_STREAM_DEFAULT_VAD_FRAME_MS = 100.0;
  SENSEVOICE_STREAM_DEFAULT_SILENCE_SEC = 0.8;
  SENSEVOICE_STREAM_DEFAULT_MAX_SEGMENT_BYTES =
    15 * SENSEVOICE_STREAM_BYTES_PER_SEC; // 15s = 480000 bytes PCM16 mono

type
  TSenseVoiceDecodeFunc = reference to function(const APCM16: TBytes): string;

  TDeepBaseSenseVoiceStream = class(TInterfacedObject, IASRStream)
  private
    FOwner: TDeepBaseSenseVoiceASR;
    FDecoder: TSenseVoiceDecodeFunc;
    FLock: TCriticalSection;
    FVAD: TDeepBaseSpeechVAD;
    FOwnsVAD: Boolean;
    FVadFrameFloats: TArray<Single>;
    FVadCursorBytes: Integer;
    FMaxSegmentBytes: Integer;
    FBuffer: TBytes;
    FBufferLen: Integer;
    FTotalFedBytes: Int64;
    FCommittedBytes: Int64;
    FLastPreviewPos: Int64;
    FCommittedText: string;
    FOnPartial: TProc<TASRPartialResult>;
    FOnFinal: TProc<TSpeechRecognitionResult>;
    FRunning: Boolean;
    FStopping: Boolean;
    FStopped: Boolean;
    FStopThreadId: TThreadID;
    FSyncCallbackThreadId: TThreadID;
    FStopEvent: TEvent;
    FFinalizedEvent: TEvent;
    FWorker: TThread;
    FIntervalMs: Integer;

    function IsStopRequested: Boolean;
    function DecodeSlice(const APCM16: TBytes): string;
    procedure CompactBufferLocked(AConsumedBytes: Integer);
    procedure SnapshotPendingLocked(AFlushRemainingTail, APreviewEnabled: Boolean;
      out ACommittedSlices: TArray<TBytes>;
      out ATailSlice: TBytes;
      out AHasTailSlice: Boolean;
      out AHasAnyAudio: Boolean);
    procedure AppendCommittedTextLocked(const ASegmentText: string);
    function BuildCombinedTextLocked(const ATailText: string): string;
    procedure WaitForWorkerSafe;
    procedure DoWork;
  public
    constructor Create(AOwner: TDeepBaseSenseVoiceASR;
      AIntervalMs: Integer = SENSEVOICE_STREAM_DEFAULT_INTERVAL_MS;
      const ADecoder: TSenseVoiceDecodeFunc = nil;
      AVAD: TDeepBaseSpeechVAD = nil;
      AOwnsVAD: Boolean = True;
      AMaxSegmentBytes: Integer = SENSEVOICE_STREAM_DEFAULT_MAX_SEGMENT_BYTES);
    destructor Destroy; override;

    procedure FeedAudio(const AChunk: TBytes);
    procedure SetOnPartial(ACallback: TProc<TASRPartialResult>);
    procedure SetOnFinal(ACallback: TProc<TSpeechRecognitionResult>);
    procedure Stop;
    function Running: Boolean;
  end;

var
  GlobalSenseVoiceASR: TDeepBaseSenseVoiceASR = nil;

/// <summary>
/// 解析逗号分隔字符串（tokens/CMVN CSV）。T4 回归覆盖点：TArray&lt;string&gt;
/// 为托管数组，只能逐元素赋值，禁止 Move 批量拷贝；暴露供测试。
/// </summary>
function ParseCommaList(const AText: string): TArray<string>;

implementation

uses
  DeepBase.Inference.Session,
  DeepBase.Inference.Service,
  DeepBase.Speech.Config,
  DeepBase.Speech.Registry,
  DeepBase.Config,
  DeepBase.Logging;

const
  LFR_WINDOW_SIZE  = 7;
  LFR_WINDOW_SHIFT = 6;
  SENSEVOICE_FBANK_DIM  = 80;
  SENSEVOICE_FEATURE_DIM = SENSEVOICE_FBANK_DIM * LFR_WINDOW_SIZE; // 560
  SENSEVOICE_VOCAB_SIZE  = 25055;
  BLANK_TOKEN = '<blank>';

{ --- Helper: Comma-separated CSV parser (interface 声明含 T4 说明) --------- }

function ParseCommaList(const AText: string): TArray<string>;
var
  LStart, LPos, I: Integer;
  LList: TArray<string>;
  LCount: Integer;
begin
  if AText = '' then
  begin
    SetLength(Result, 0);
    Exit;
  end;
  LCount := 0;
  SetLength(LList, Length(AText));
  LStart := 1;
  for LPos := 1 to Length(AText) do
  begin
    if AText[LPos] = ',' then
    begin
      LList[LCount] := Copy(AText, LStart, LPos - LStart);
      Inc(LCount);
      LStart := LPos + 1;
    end;
  end;
  LList[LCount] := Copy(AText, LStart, Length(AText) - LStart + 1);
  Inc(LCount);
  SetLength(Result, LCount);
  for I := 0 to LCount - 1 do
    Result[I] := LList[I];
end;

{ --- TDeepBaseSenseVoiceASR ----------------------------------------------- }

constructor TDeepBaseSenseVoiceASR.Create;
begin
  inherited Create;
  FFBank := TFBankExtractor.Create(16000, SENSEVOICE_FBANK_DIM);
  FSession := nil;
  FTokens := nil;
  FNegMean := nil;
  FInvStddev := nil;
  FAvailable := False;
  FStatusError := 'Not initialized';
  FLanguage := SPEECH_DEFAULT_SV_LANGUAGE;
  FUseITN := SPEECH_DEFAULT_SV_USE_ITN = '1';
  FModelDir := '';
end;

destructor TDeepBaseSenseVoiceASR.Destroy;
begin
  if FSession <> nil then
    FSession.Dispose;
  FSession := nil;
  FreeAndNil(FFBank);
  inherited;
end;

procedure TDeepBaseSenseVoiceASR.EnsureInitialized;
var
  LModelPath: string;
begin
  if FAvailable then Exit;

  if FModelDir = '' then
    FModelDir := FindModelDir;
  if FModelDir = '' then
  begin
    FStatusError := 'SenseVoice model directory not found. ' +
      'Configure speech.sensevoice.model_dir or place model at D:\ProgramData\SenseVoice';
    Exit;
  end;

  LModelPath := IncludeTrailingPathDelimiter(FModelDir) + 'model.int8.onnx';
  if not FileExists(LModelPath) then
  begin
    FStatusError := 'SenseVoice model not found: ' + LModelPath;
    Exit;
  end;

  try
    if not TInferenceService.IsReady then
    begin
      FStatusError := 'Inference service not initialized';
      Exit;
    end;

    FSession := TInferenceService.CreateSession(LModelPath);
    LoadTokens;
    ParseCMVN;

    FAvailable := (FSession <> nil) and (Length(FTokens) > 0)
      and (Length(FNegMean) = SENSEVOICE_FEATURE_DIM);

    if FAvailable then
    begin
      FStatusError := '';
      // Smoke test: run inference on 0.5s silence to verify the full pipeline
      try
        var LSilence: TBytes;
        SetLength(LSilence, 16000); // 0.5s of 16kHz PCM16 silence
        FillChar(LSilence[0], 16000, 0);
        var LResult := RecognizeInternal(LSilence);
        Logger.InfoFmt('SenseVoice: smoke test OK (result="%s")', [LResult], 'Speech');
      except
        on E: Exception do
          Logger.WarnFmt('SenseVoice: smoke test failed: %s', [E.Message], 'Speech');
      end;
    end
    else
      FStatusError := 'SenseVoice initialization incomplete';
  except
    on E: Exception do
    begin
      FAvailable := False;
      FStatusError := 'SenseVoice init failed: ' + E.Message;
      Logger.ErrorFmt('SenseVoice: init failed: %s', [E.Message], 'Speech');
    end;
  end;
end;

function TDeepBaseSenseVoiceASR.FindModelDir: string;
var
  LConfigDir: string;
begin
  // 1. ConfigDB override
  LConfigDir := GetConfig(SPEECH_CFG_SV_MODEL_DIR, SPEECH_DEFAULT_SV_MODEL_DIR);
  if LConfigDir <> '' then
  begin
    if DirectoryExists(LConfigDir) then
      Exit(LConfigDir);
  end;

  // 2. Default location
  if DirectoryExists('D:\ProgramData\SenseVoice') then
    Exit('D:\ProgramData\SenseVoice');

  Result := '';
end;

procedure TDeepBaseSenseVoiceASR.LoadTokens;
var
  LTokenPath: string;
  LLines: TStringList;
  I, LPos: Integer;
  LLine: string;
begin
  LTokenPath := IncludeTrailingPathDelimiter(FModelDir) + 'tokens.txt';
  if not FileExists(LTokenPath) then
  begin
    SetLength(FTokens, 0);
    Exit;
  end;

  LLines := TStringList.Create;
  try
    LLines.LoadFromFile(LTokenPath, TEncoding.UTF8);
    SetLength(FTokens, LLines.Count);
    for I := 0 to LLines.Count - 1 do
    begin
      LLine := LLines[I];
      // tokens.txt format: "token index" — take only the part before the space
      LPos := Pos(' ', LLine);
      if LPos > 0 then
        FTokens[I] := Copy(LLine, 1, LPos - 1)
      else
        FTokens[I] := LLine;
    end;
  finally
    LLines.Free;
  end;
end;

procedure TDeepBaseSenseVoiceASR.ParseCMVN;
var
  LRaw: string;
  LParts: TArray<string>;
  I: Integer;
begin
  if FSession = nil then Exit;

  LRaw := FSession.GetCustomMetadata('neg_mean');
  if LRaw <> '' then
  begin
    LParts := ParseCommaList(LRaw);
    SetLength(FNegMean, Length(LParts));
    for I := 0 to High(LParts) do
      FNegMean[I] := StrToFloatDef(LParts[I], 0);
  end;

  LRaw := FSession.GetCustomMetadata('inv_stddev');
  if LRaw <> '' then
  begin
    LParts := ParseCommaList(LRaw);
    SetLength(FInvStddev, Length(LParts));
    for I := 0 to High(LParts) do
      FInvStddev[I] := StrToFloatDef(LParts[I], 1);
  end;
end;

function TDeepBaseSenseVoiceASR.LanguageToInt(
  const ALanguage: string): Integer;
var
  LLower: string;
begin
  LLower := LowerCase(ALanguage);
  if (LLower = 'auto') or (LLower = '') then
    Result := 0
  else if (LLower = 'zh') or (LLower = 'zh-cn') then
    Result := 3
  else if (LLower = 'en') or (LLower = 'en-us') then
    Result := 4
  else if (LLower = 'yue') then
    Result := 7
  else if (LLower = 'ja') or (LLower = 'ja-jp') then
    Result := 11
  else if (LLower = 'ko') or (LLower = 'ko-kr') then
    Result := 12
  else
    Result := 0;
end;

function TDeepBaseSenseVoiceASR.ExtractFeatures(
  const APCM16: TBytes): TArray<TArray<Single>>;
var
  LFBankFrames: TArray<TArray<Single>>;
begin
  LFBankFrames := FFBank.Extract(APCM16);
  if Length(LFBankFrames) = 0 then
  begin
    SetLength(Result, 0);
    Exit;
  end;

  Result := ApplyLFR(LFBankFrames);
  ApplyCMVN(Result);
end;

function TDeepBaseSenseVoiceASR.ApplyLFR(
  const AFrames: TArray<TArray<Single>>): TArray<TArray<Single>>;
var
  LNumFrames, LOutFrames, I, J, K, LStart: Integer;
begin
  LNumFrames := Length(AFrames);
  if LNumFrames < LFR_WINDOW_SIZE then
  begin
    // Pad with zeros if too short
    SetLength(Result, 1);
    SetLength(Result[0], SENSEVOICE_FEATURE_DIM);
    for J := 0 to SENSEVOICE_FEATURE_DIM - 1 do
    begin
      K := J div SENSEVOICE_FBANK_DIM;
      I := J mod SENSEVOICE_FBANK_DIM;
      if K < LNumFrames then
        Result[0][J] := AFrames[K][I]
      else
        Result[0][J] := 0;
    end;
    Exit;
  end;

  LOutFrames := (LNumFrames - LFR_WINDOW_SIZE) div LFR_WINDOW_SHIFT + 1;
  SetLength(Result, LOutFrames);

  for I := 0 to LOutFrames - 1 do
  begin
    SetLength(Result[I], SENSEVOICE_FEATURE_DIM);
    LStart := I * LFR_WINDOW_SHIFT;
    for J := 0 to LFR_WINDOW_SIZE - 1 do
      for K := 0 to SENSEVOICE_FBANK_DIM - 1 do
        Result[I][J * SENSEVOICE_FBANK_DIM + K] := AFrames[LStart + J][K];
  end;
end;

procedure TDeepBaseSenseVoiceASR.ApplyCMVN(
  var AFeatures: TArray<TArray<Single>>);
var
  I, J: Integer;
begin
  if Length(FNegMean) <> SENSEVOICE_FEATURE_DIM then Exit;
  if Length(FInvStddev) <> SENSEVOICE_FEATURE_DIM then Exit;

  for I := 0 to High(AFeatures) do
    for J := 0 to SENSEVOICE_FEATURE_DIM - 1 do
      AFeatures[I][J] := (AFeatures[I][J] - FNegMean[J]) * FInvStddev[J];
end;

function TDeepBaseSenseVoiceASR.RunInference(
  const AFeatures: TArray<TArray<Single>>;
  ALanguage: Integer): TArray<Single>;
var
  LNumFrames: Integer;
  LFlatData: TArray<Single>;
  LInputs: TArray<TInferenceInput>;
  LOutput: TInferenceOutput;
  LLogits: TArray<Single>;
  LShape: TArray<Int64>;
  I, J: Integer;
  LTimeSteps: Int64;
begin
  LNumFrames := Length(AFeatures);
  if LNumFrames = 0 then
  begin
    SetLength(Result, 0);
    Exit;
  end;

  // Flatten features to [1, T, 560]
  SetLength(LFlatData, LNumFrames * SENSEVOICE_FEATURE_DIM);
  for I := 0 to LNumFrames - 1 do
    for J := 0 to SENSEVOICE_FEATURE_DIM - 1 do
      LFlatData[I * SENSEVOICE_FEATURE_DIM + J] := AFeatures[I][J];

  SetLength(LInputs, 4);

  // x: [1, T, 560] float32
  LInputs[0] := TInferenceInput.Float('x', LFlatData,
    TArray<Int64>.Create(1, LNumFrames, SENSEVOICE_FEATURE_DIM));

  // x_length: [1] int32
  LInputs[1] := TInferenceInput.Int32('x_length', LNumFrames,
    TArray<Int64>.Create(1));

  // language: [1] int32
  LInputs[2] := TInferenceInput.Int32('language', ALanguage,
    TArray<Int64>.Create(1));

  // text_norm: [1] int32 (14 = with_itn, 15 = without_itn)
  if FUseITN then
    LInputs[3] := TInferenceInput.Int32('text_norm', 14,
      TArray<Int64>.Create(1))
  else
    LInputs[3] := TInferenceInput.Int32('text_norm', 15,
      TArray<Int64>.Create(1));

  LOutput := (FSession as TInferenceSession).RunTyped(LInputs);

  if not LOutput.Success then
  begin
    SetLength(Result, 0);
    Exit;
  end;

  // Find the logits output
  for I := 0 to High(LOutput.OutputNames) do
  begin
    if LOutput.OutputNames[I] = 'logits' then
    begin
      LShape := LOutput.OutputShapes[I];
      LTimeSteps := 1;
      for J := 0 to High(LShape) - 1 do
        LTimeSteps := LTimeSteps * LShape[J];
      LTimeSteps := LTimeSteps div SENSEVOICE_VOCAB_SIZE;

      // Copy float data
      SetLength(LLogits, Length(LOutput.OutputData[I]) div SizeOf(Single));
      if Length(LLogits) > 0 then
        Move(LOutput.OutputData[I][0], LLogits[0], Length(LLogits) * SizeOf(Single));
      Result := LLogits;
      Exit;
    end;
  end;

  SetLength(Result, 0);
end;

function TDeepBaseSenseVoiceASR.DecodeCTC(const ALogits: TArray<Single>;
  ATimeSteps, AVocabSize: Integer): string;
var
  I, T: Integer;
  LMaxIdx, LPrevIdx: Integer;
  LMaxVal: Single;
  LTokenIds: TArray<Integer>;
  LCount: Integer;
  LToken: string;
  LSB: TStringBuilder;
begin
  Result := '';
  if (ATimeSteps <= 0) or (AVocabSize <= 0) then Exit;
  if Length(ALogits) < ATimeSteps * AVocabSize then Exit;

  // Greedy: argmax per timestep
  SetLength(LTokenIds, ATimeSteps);
  for T := 0 to ATimeSteps - 1 do
  begin
    LMaxIdx := 0;
    LMaxVal := ALogits[T * AVocabSize];
    for I := 1 to AVocabSize - 1 do
    begin
      if ALogits[T * AVocabSize + I] > LMaxVal then
      begin
        LMaxVal := ALogits[T * AVocabSize + I];
        LMaxIdx := I;
      end;
    end;
    LTokenIds[T] := LMaxIdx;
  end;

  // CTC collapse: remove blanks and consecutive duplicates
  LPrevIdx := -1;
  LCount := 0;
  SetLength(LTokenIds, ATimeSteps); // reuse as collapsed output
  // First pass: count valid tokens
  var LValid: TArray<Integer>;
  SetLength(LValid, ATimeSteps);
  for T := 0 to ATimeSteps - 1 do
  begin
    if (LTokenIds[T] = LPrevIdx) then
    begin
      // duplicate, skip
    end
    else
    begin
      LValid[LCount] := LTokenIds[T];
      Inc(LCount);
      LPrevIdx := LTokenIds[T];
    end;
  end;

  // Build string, skipping blank and special tokens
  LSB := TStringBuilder.Create;
  try
    for T := 0 to LCount - 1 do
    begin
      if (LValid[T] >= 0) and (LValid[T] < Length(FTokens)) then
      begin
        LToken := FTokens[LValid[T]];
        // Skip CTC blank, BOS/EOS, unknown, and all SenseVoice special tokens
        if (LToken <> BLANK_TOKEN) and
           (LToken <> '<s>') and (LToken <> '</s>') and
           (LToken <> '<unk>') and
           not LToken.StartsWith('<|') then
          LSB.Append(LToken);
      end;
    end;
    Result := LSB.ToString;
    // Replace SentencePiece space marker (U+2581) with actual space
    Result := Result.Replace(#$2581, ' ');
    Result := Result.TrimLeft;
  finally
    LSB.Free;
  end;
end;

function TDeepBaseSenseVoiceASR.RecognizeInternal(
  const APCM16: TBytes): string;
var
  LFeatures: TArray<TArray<Single>>;
  LLogits: TArray<Single>;
  LTimeSteps: Integer;
  LLangInt: Integer;
begin
  Result := '';
  EnsureInitialized;
  if not FAvailable then Exit;

  LFeatures := ExtractFeatures(APCM16);
  if Length(LFeatures) = 0 then Exit;

  LLangInt := LanguageToInt(FLanguage);
  LLogits := RunInference(LFeatures, LLangInt);
  if Length(LLogits) = 0 then Exit;

  LTimeSteps := Length(LFeatures);
  Result := DecodeCTC(LLogits, LTimeSteps, SENSEVOICE_VOCAB_SIZE);
end;

{ --- ISpeechRecognizer ---------------------------------------------------- }

function TDeepBaseSenseVoiceASR.CheckStatus(out AError: string): Boolean;
begin
  EnsureInitialized;
  AError := FStatusError;
  Result := FAvailable;
end;

function TDeepBaseSenseVoiceASR.Recognize(const AAudio: TSpeechAudioData;
  const AOptions: TSpeechRecognitionOptions): TSpeechRecognitionResult;
var
  LText: string;
begin
  if AAudio.IsEmpty then
    Exit(TSpeechRecognitionResult.Failed(srsEmptyAudio, 'EMPTY',
      'No audio data provided'));

  EnsureInitialized;
  if not FAvailable then
    Exit(TSpeechRecognitionResult.Failed(srsProviderNotReady, 'NOT_READY',
      FStatusError));

  try
    LText := RecognizeInternal(AAudio.PCMData);
    Result := TSpeechRecognitionResult.Succeeded(LText, '');
  except
    on E: Exception do
      Result := TSpeechRecognitionResult.Failed(srsInternalError, 'INFERENCE_ERROR',
        E.Message);
  end;
end;

{ --- ISpeechRecognizerEx -------------------------------------------------- }

function TDeepBaseSenseVoiceASR.IsAvailable: Boolean;
begin
  EnsureInitialized;
  Result := FAvailable;
end;

function TDeepBaseSenseVoiceASR.Kind: TASRBackendKind;
begin
  Result := abkSenseVoice;
end;

function TDeepBaseSenseVoiceASR.SupportsBatch: Boolean;
begin
  Result := True;
end;

function TDeepBaseSenseVoiceASR.SupportsStreaming: Boolean;
begin
  Result := True;
end;

procedure TDeepBaseSenseVoiceASR.LoadGrammar(const AWords: TArray<string>);
begin
  // SenseVoice does not support grammar mode; silent no-op
end;

{ --- TDeepBaseSenseVoiceStream --------------------------------------------- }

function IsAsciiAlphaNumChar(ACh: Char): Boolean;
begin
  Result := ((ACh >= 'A') and (ACh <= 'Z')) or
    ((ACh >= 'a') and (ACh <= 'z')) or
    ((ACh >= '0') and (ACh <= '9'));
end;

function JoinRecognizedSegments(const ALeft, ARight: string): string;
begin
  if ALeft = '' then
    Exit(ARight);
  if ARight = '' then
    Exit(ALeft);
  if IsAsciiAlphaNumChar(ALeft[Length(ALeft)]) and IsAsciiAlphaNumChar(ARight[1]) then
    Result := ALeft + ' ' + ARight
  else
    Result := ALeft + ARight;
end;

constructor TDeepBaseSenseVoiceStream.Create(
  AOwner: TDeepBaseSenseVoiceASR; AIntervalMs: Integer;
  const ADecoder: TSenseVoiceDecodeFunc; AVAD: TDeepBaseSpeechVAD;
  AOwnsVAD: Boolean; AMaxSegmentBytes: Integer);
begin
  inherited Create;
  FOwner := AOwner;
  FDecoder := ADecoder;
  if AIntervalMs <= 0 then
    FIntervalMs := SENSEVOICE_STREAM_DEFAULT_INTERVAL_MS
  else
    FIntervalMs := AIntervalMs;

  if AMaxSegmentBytes > 0 then
    FMaxSegmentBytes := Max(SENSEVOICE_STREAM_BYTES_PER_SAMPLE,
      (AMaxSegmentBytes div SENSEVOICE_STREAM_BYTES_PER_SAMPLE) *
      SENSEVOICE_STREAM_BYTES_PER_SAMPLE)
  else
    FMaxSegmentBytes := 0;

  FLock := TCriticalSection.Create;
  if AVAD <> nil then
  begin
    FVAD := AVAD;
    FOwnsVAD := AOwnsVAD;
  end
  else
  begin
    FVAD := TDeepBaseSpeechVAD.Create(
      SENSEVOICE_STREAM_DEFAULT_VAD_DB,
      SENSEVOICE_STREAM_DEFAULT_VAD_FRAME_MS,
      SENSEVOICE_STREAM_SAMPLE_RATE,
      SENSEVOICE_STREAM_DEFAULT_SILENCE_SEC);
    FOwnsVAD := True;
  end;
  SetLength(FVadFrameFloats, FVAD.FrameSize);
  FVadCursorBytes := 0;

  SetLength(FBuffer, 0);
  FBufferLen := 0;
  FTotalFedBytes := 0;
  FCommittedBytes := 0;
  FLastPreviewPos := 0;
  FCommittedText := '';
  FRunning := True;
  FStopping := False;
  FStopped := False;
  FStopThreadId := 0;
  FSyncCallbackThreadId := 0;
  FStopEvent := TEvent.Create(nil, True, False, '');
  FFinalizedEvent := TEvent.Create(nil, True, False, '');

  FWorker := TThread.CreateAnonymousThread(
    procedure
    begin
      DoWork;
    end);
  FWorker.FreeOnTerminate := False;
  FWorker.Start;
end;

destructor TDeepBaseSenseVoiceStream.Destroy;
begin
  Stop;
  if Assigned(FWorker) then
  begin
    WaitForWorkerSafe;
    FreeAndNil(FWorker);
  end;
  if FOwnsVAD then
    FreeAndNil(FVAD)
  else
    FVAD := nil;
  FreeAndNil(FFinalizedEvent);
  FreeAndNil(FStopEvent);
  FreeAndNil(FLock);
  inherited;
end;

function TDeepBaseSenseVoiceStream.IsStopRequested: Boolean;
begin
  FLock.Enter;
  try
    Result := (not FRunning) or FStopping;
  finally
    FLock.Leave;
  end;
end;

function TDeepBaseSenseVoiceStream.DecodeSlice(const APCM16: TBytes): string;
begin
  if Length(APCM16) = 0 then
    Exit('');
  if Assigned(FDecoder) then
    Result := FDecoder(APCM16)
  else if Assigned(FOwner) then
    Result := FOwner.RecognizeInternal(APCM16)
  else
    Result := '';
end;

procedure TDeepBaseSenseVoiceStream.CompactBufferLocked(AConsumedBytes: Integer);
var
  LRemain: Integer;
begin
  if AConsumedBytes <= 0 then
    Exit;
  if AConsumedBytes >= FBufferLen then
  begin
    Inc(FCommittedBytes, FBufferLen);
    FBufferLen := 0;
    Exit;
  end;
  LRemain := FBufferLen - AConsumedBytes;
  if LRemain > 0 then
    Move(FBuffer[AConsumedBytes], FBuffer[0], LRemain);
  FBufferLen := LRemain;
  Inc(FCommittedBytes, AConsumedBytes);
end;

procedure TDeepBaseSenseVoiceStream.SnapshotPendingLocked(
  AFlushRemainingTail, APreviewEnabled: Boolean;
  out ACommittedSlices: TArray<TBytes>;
  out ATailSlice: TBytes;
  out AHasTailSlice: Boolean;
  out AHasAnyAudio: Boolean);
var
  LFrameSamples, LFrameBytes: Integer;
  LEvenLen, LEvenTailLen, LCutBytes, LCount, I: Integer;
  LCurrentEvenPos: Int64;
  LVadHit: Boolean;
  LSlice: TBytes;
begin
  SetLength(ACommittedSlices, 0);
  SetLength(ATailSlice, 0);
  AHasTailSlice := False;
  AHasAnyAudio := FTotalFedBytes > 0;

  if FVAD = nil then
    Exit;

  LFrameSamples := FVAD.FrameSize;
  LFrameBytes := LFrameSamples * SENSEVOICE_STREAM_BYTES_PER_SAMPLE;
  if Length(FVadFrameFloats) <> LFrameSamples then
    SetLength(FVadFrameFloats, LFrameSamples);

  while True do
  begin
    LEvenLen := (FBufferLen div SENSEVOICE_STREAM_BYTES_PER_SAMPLE) *
      SENSEVOICE_STREAM_BYTES_PER_SAMPLE;

    // 长度上限保护：防止无静音停顿的长句让未定稿缓冲无限增长，且保证切片不超过上限。
    if (FMaxSegmentBytes > 0) and (FVadCursorBytes + LFrameBytes > FMaxSegmentBytes) then
    begin
      if LEvenLen >= FMaxSegmentBytes then
      begin
        LCutBytes := FMaxSegmentBytes;
        SetLength(LSlice, LCutBytes);
        if LCutBytes > 0 then
          Move(FBuffer[0], LSlice[0], LCutBytes);
        LCount := Length(ACommittedSlices);
        SetLength(ACommittedSlices, LCount + 1);
        ACommittedSlices[LCount] := LSlice;
        CompactBufferLocked(LCutBytes);
        FVadCursorBytes := 0;
        FVAD.Reset;
        Continue;
      end;
      Break;
    end;

    if FVadCursorBytes + LFrameBytes > LEvenLen then
      Break;

    for I := 0 to LFrameSamples - 1 do
      FVadFrameFloats[I] :=
        PSmallInt(@FBuffer[FVadCursorBytes + I * SENSEVOICE_STREAM_BYTES_PER_SAMPLE])^ / 32768.0;

    LVadHit := FVAD.ProcessFrame(@FVadFrameFloats[0], LFrameSamples);
    Inc(FVadCursorBytes, LFrameBytes);
    if LVadHit or ((FMaxSegmentBytes > 0) and (FVadCursorBytes >= FMaxSegmentBytes)) then
    begin
      LCutBytes := FVadCursorBytes;
      SetLength(LSlice, LCutBytes);
      if LCutBytes > 0 then
        Move(FBuffer[0], LSlice[0], LCutBytes);
      // 托管数组 TArray<TBytes> 只做逐元素赋值，禁止裸 Move 拷贝。
      LCount := Length(ACommittedSlices);
      SetLength(ACommittedSlices, LCount + 1);
      ACommittedSlices[LCount] := LSlice;
      CompactBufferLocked(LCutBytes);
      FVadCursorBytes := 0;
      FVAD.Reset;
    end;
  end;

  LEvenTailLen := (FBufferLen div SENSEVOICE_STREAM_BYTES_PER_SAMPLE) *
    SENSEVOICE_STREAM_BYTES_PER_SAMPLE;
  LCurrentEvenPos := FCommittedBytes + LEvenTailLen;

  if AFlushRemainingTail then
  begin
    if LEvenTailLen > 0 then
    begin
      SetLength(ATailSlice, LEvenTailLen);
      Move(FBuffer[0], ATailSlice[0], LEvenTailLen);
      AHasTailSlice := True;
      Inc(FCommittedBytes, LEvenTailLen);
    end;
    FBufferLen := 0;
    SetLength(FBuffer, 0);
    FVadCursorBytes := 0;
    FVAD.Reset;
    FLastPreviewPos := FCommittedBytes;
  end
  else
  begin
    if APreviewEnabled and (LEvenTailLen > 0) and (LCurrentEvenPos > FLastPreviewPos) then
    begin
      SetLength(ATailSlice, LEvenTailLen);
      Move(FBuffer[0], ATailSlice[0], LEvenTailLen);
      AHasTailSlice := True;
      FLastPreviewPos := LCurrentEvenPos;
    end
    else if Length(ACommittedSlices) > 0 then
    begin
      if APreviewEnabled then
        FLastPreviewPos := LCurrentEvenPos
      else
        FLastPreviewPos := FCommittedBytes;
    end;
  end;
end;

procedure TDeepBaseSenseVoiceStream.AppendCommittedTextLocked(
  const ASegmentText: string);
begin
  if ASegmentText = '' then
    Exit;
  FCommittedText := JoinRecognizedSegments(FCommittedText, ASegmentText);
end;

function TDeepBaseSenseVoiceStream.BuildCombinedTextLocked(
  const ATailText: string): string;
begin
  Result := JoinRecognizedSegments(FCommittedText, ATailText);
end;

procedure TDeepBaseSenseVoiceStream.WaitForWorkerSafe;
var
  LCurrentThreadId: TThreadID;
begin
  if not Assigned(FWorker) then
    Exit;
  LCurrentThreadId := TThread.CurrentThread.ThreadID;
  if LCurrentThreadId = FWorker.ThreadID then
    Exit;
  FLock.Enter;
  try
    if (FSyncCallbackThreadId <> 0) and (LCurrentThreadId = FSyncCallbackThreadId) then
      Exit;
  finally
    FLock.Leave;
  end;
  FWorker.WaitFor;
end;

procedure TDeepBaseSenseVoiceStream.DoWork;
var
  LWaitResult: TWaitResult;
  LCommittedSlices: TArray<TBytes>;
  LPreviewSlice: TBytes;
  LHasPreviewSlice: Boolean;
  LHasAnyAudio: Boolean;
  LOnPartial: TProc<TASRPartialResult>;
  LSegText, LPreviewText: string;
  LPartial: TASRPartialResult;
  I: Integer;
  LStoppingNow: Boolean;
begin
  while not IsStopRequested do
  begin
    LWaitResult := FStopEvent.WaitFor(FIntervalMs);
    if LWaitResult = wrSignaled then
      Break;

    FLock.Enter;
    try
      if FStopping or (not FRunning) then
        Break;
      LOnPartial := FOnPartial;
      SnapshotPendingLocked(False, Assigned(LOnPartial),
        LCommittedSlices, LPreviewSlice, LHasPreviewSlice, LHasAnyAudio);
    finally
      FLock.Leave;
    end;

    if (Length(LCommittedSlices) = 0) and (not LHasPreviewSlice) then
      Continue;

    // 已被切离缓冲的定稿句必须在锁外完成二遍精修并落账，避免 Stop 期间丢句。
    for I := 0 to High(LCommittedSlices) do
    begin
      try
        LSegText := DecodeSlice(LCommittedSlices[I]);
      except
        LSegText := '';
      end;
      FLock.Enter;
      try
        if not FStopped then
          AppendCommittedTextLocked(LSegText);
      finally
        FLock.Leave;
      end;
    end;

    if IsStopRequested then
      Break;

    if LHasPreviewSlice and Assigned(LOnPartial) then
    begin
      try
        LPreviewText := DecodeSlice(LPreviewSlice);
      except
        LPreviewText := '';
      end;

      FLock.Enter;
      try
        LStoppingNow := FStopping or (not FRunning);
        LOnPartial := FOnPartial;
        if not LStoppingNow then
        begin
          LPartial.Text := BuildCombinedTextLocked(LPreviewText);
          LPartial.Confidence := 0.8;
          LPartial.IsFinal := False;
        end;
      finally
        FLock.Leave;
      end;

      if (not LStoppingNow) and Assigned(LOnPartial) then
      begin
        TThread.Synchronize(nil,
          procedure
          var
            LPrevSyncThreadId: TThreadID;
            LSelfPin: IASRStream;
            LDeferredPin: IASRStream;
          begin
            // 保护回调内释放最后一份 IASRStream 引用：先钉住引用，
            // 若回调结束仅剩本钉住引用则异步延迟到 Synchronize 返回后释放，避免 WaitFor 死锁。
            LSelfPin := nil;
            if RefCount > 0 then
              LSelfPin := Self;
            try
              FLock.Enter;
              try
                if FStopping or FStopped then
                  Exit;
                LPrevSyncThreadId := FSyncCallbackThreadId;
                FSyncCallbackThreadId := TThread.CurrentThread.ThreadID;
              finally
                FLock.Leave;
              end;
              try
                if Assigned(LOnPartial) then
                  LOnPartial(LPartial);
              finally
                FLock.Enter;
                try
                  FSyncCallbackThreadId := LPrevSyncThreadId;
                finally
                  FLock.Leave;
                end;
              end;
            finally
              if (LSelfPin <> nil) and (RefCount = 1) then
              begin
                LDeferredPin := LSelfPin;
                LSelfPin := nil;
                TThread.ForceQueue(nil,
                  procedure
                  begin
                    LDeferredPin := nil;
                  end);
              end
              else
                LSelfPin := nil;
            end;
          end);
      end;
    end;
  end;
end;

procedure TDeepBaseSenseVoiceStream.FeedAudio(const AChunk: TBytes);
var
  LChunkLen, LNeeded, LNewCap: Integer;
begin
  LChunkLen := Length(AChunk);
  if LChunkLen <= 0 then
    Exit;

  FLock.Enter;
  try
    if (not FRunning) or FStopping then
      Exit;
    LNeeded := FBufferLen + LChunkLen;
    if LNeeded > Length(FBuffer) then
    begin
      LNewCap := Max(LNeeded, Max(4096, Length(FBuffer) * 2));
      SetLength(FBuffer, LNewCap);
    end;
    Move(AChunk[0], FBuffer[FBufferLen], LChunkLen);
    FBufferLen := LNeeded;
    Inc(FTotalFedBytes, LChunkLen);
  finally
    FLock.Leave;
  end;
end;

procedure TDeepBaseSenseVoiceStream.SetOnPartial(
  ACallback: TProc<TASRPartialResult>);
begin
  FLock.Enter;
  try
    FOnPartial := ACallback;
  finally
    FLock.Leave;
  end;
end;

procedure TDeepBaseSenseVoiceStream.SetOnFinal(
  ACallback: TProc<TSpeechRecognitionResult>);
begin
  FLock.Enter;
  try
    FOnFinal := ACallback;
  finally
    FLock.Leave;
  end;
end;

procedure TDeepBaseSenseVoiceStream.Stop;
var
  LCurrentThreadId: TThreadID;
  LIsOwnerStopper: Boolean;
  LSelfPin: IASRStream;
  LOnFinal: TProc<TSpeechRecognitionResult>;
  LCommittedSlices: TArray<TBytes>;
  LTailSlice: TBytes;
  LHasTailSlice, LHasAnyAudio: Boolean;
  LSegText, LFinalText: string;
  LResult: TSpeechRecognitionResult;
  I: Integer;
begin
  if not Assigned(FLock) then
    Exit;

  // 若调用方以接口持有并在 OnFinal 中释放最后一个引用，钉住 Self 直至 Stop 收尾完成。
  LSelfPin := nil;
  if RefCount > 0 then
    LSelfPin := Self;
  try
    LCurrentThreadId := TThread.CurrentThread.ThreadID;
    LIsOwnerStopper := False;
    FLock.Enter;
    try
      if FStopped then
        Exit;
      if FStopping then
      begin
        if (LCurrentThreadId = FStopThreadId) or
          (Assigned(FWorker) and (LCurrentThreadId = FWorker.ThreadID)) or
          ((FSyncCallbackThreadId <> 0) and (LCurrentThreadId = FSyncCallbackThreadId)) then
          Exit;
      end
      else
      begin
        FRunning := False;
        FStopping := True;
        FStopThreadId := LCurrentThreadId;
        FStopEvent.SetEvent;
        LIsOwnerStopper := True;
      end;
    finally
      FLock.Leave;
    end;

    if not LIsOwnerStopper then
    begin
      if LCurrentThreadId = MainThreadID then
      begin
        while FFinalizedEvent.WaitFor(5) = wrTimeout do
          CheckSynchronize(5);
      end
      else
        FFinalizedEvent.WaitFor;
      Exit;
    end;

    try
      WaitForWorkerSafe;

      FLock.Enter;
      try
        LOnFinal := FOnFinal;
        SnapshotPendingLocked(True, True,
          LCommittedSlices, LTailSlice, LHasTailSlice, LHasAnyAudio);
      finally
        FLock.Leave;
      end;

      if Assigned(LOnFinal) and LHasAnyAudio then
      begin
        try
          for I := 0 to High(LCommittedSlices) do
          begin
            LSegText := DecodeSlice(LCommittedSlices[I]);
            FLock.Enter;
            try
              AppendCommittedTextLocked(LSegText);
            finally
              FLock.Leave;
            end;
          end;

          if LHasTailSlice then
          begin
            LSegText := DecodeSlice(LTailSlice);
            FLock.Enter;
            try
              AppendCommittedTextLocked(LSegText);
            finally
              FLock.Leave;
            end;
          end;

          FLock.Enter;
          try
            LFinalText := FCommittedText;
          finally
            FLock.Leave;
          end;
          LResult := TSpeechRecognitionResult.Succeeded(LFinalText, '');
        except
          on E: Exception do
            LResult := TSpeechRecognitionResult.Failed(srsInternalError,
              'INFERENCE_ERROR', E.Message);
        end;

        TThread.Synchronize(nil,
          procedure
          var
            LPrevSyncThreadId: TThreadID;
          begin
            FLock.Enter;
            try
              LPrevSyncThreadId := FSyncCallbackThreadId;
              FSyncCallbackThreadId := TThread.CurrentThread.ThreadID;
            finally
              FLock.Leave;
            end;
            try
              if Assigned(LOnFinal) then
                LOnFinal(LResult);
            finally
              FLock.Enter;
              try
                FSyncCallbackThreadId := LPrevSyncThreadId;
              finally
                FLock.Leave;
              end;
            end;
          end);
      end;
    finally
      FLock.Enter;
      try
        FCommittedText := '';
        FBufferLen := 0;
        SetLength(FBuffer, 0);
        FOnPartial := nil;
        FOnFinal := nil;
        FStopped := True;
        FStopThreadId := 0;
        FFinalizedEvent.SetEvent;
      finally
        FLock.Leave;
      end;
    end;
  finally
    LSelfPin := nil;
  end;
end;

function TDeepBaseSenseVoiceStream.Running: Boolean;
begin
  FLock.Enter;
  try
    Result := FRunning and (not FStopping) and (not FStopped);
  finally
    FLock.Leave;
  end;
end;

{ --- Registration ---------------------------------------------------------- }

procedure RegisterSenseVoiceBackend;
var
  LInfo: TSpeechBackendInfo;
begin
  FillChar(LInfo, SizeOf(LInfo), 0);
  LInfo.Kind := sbkASR;
  LInfo.Name := 'SenseVoice';
  LInfo.IsCloud := False;
  LInfo.RequiresMic := True;
  LInfo.SupportsBatch := True;
  LInfo.SupportsStreaming := True;
  LInfo.SupportsGrammar := False;
  LInfo.Enabled := True;
  LInfo.Priority := 5;
  LInfo.IsAvailableFunc :=
    function: Boolean
    begin
      if GlobalSenseVoiceASR = nil then
        GlobalSenseVoiceASR := TDeepBaseSenseVoiceASR.Create;
      Result := GlobalSenseVoiceASR.IsAvailable;
    end;
  // Reuse the same lazily-created singleton as IsAvailableFunc so WireFromRegistry
  // and availability checks share one instance (no double model load).
  LInfo.ASRFactory :=
    function: ISpeechRecognizerEx
    begin
      if GlobalSenseVoiceASR = nil then
        GlobalSenseVoiceASR := TDeepBaseSenseVoiceASR.Create;
      Result := GlobalSenseVoiceASR;
    end;
  TSpeechRegistry.Register(LInfo);
end;

initialization
  RegisterSenseVoiceBackend;
  GlobalSenseVoiceASR := TDeepBaseSenseVoiceASR.Create;

finalization
  FreeAndNil(GlobalSenseVoiceASR);

end.
