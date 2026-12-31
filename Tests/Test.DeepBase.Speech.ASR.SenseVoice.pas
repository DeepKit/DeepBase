{ ============================================================================
  Test.DeepBase.Speech.ASR.SenseVoice - Unit Tests
  
  Test Coverage:
    - ParseCommaList (T4 regression: managed TArray<string> copy safety,
      WO-20260919-AUDIT-乙-R2 E7)
    - TDeepBaseSenseVoiceStream (sliding window + two-pass refinement,
      idle-tick skip, max segment cap, idempotent/re-entrant Stop,
      concurrent FeedAudio/DoWork/Stop stress)
  ============================================================================ }

unit Test.DeepBase.Speech.ASR.SenseVoice;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.StrUtils,
  DeepBase.Speech.Types,
  DeepBase.Speech.VAD,
  DeepBase.Speech.ASR.SenseVoice;

type
  [TestFixture]
  TTestParseCommaList = class
  public
    [Test]
    procedure Test_EmptyText_ReturnsEmpty;
    [Test]
    procedure Test_SingleToken_NoComma;
    [Test]
    procedure Test_ThreeTokens;
    [Test]
    procedure Test_EmptySegments_Preserved;
    [Test]
    procedure Test_ChineseTokens;
    [Test]
    procedure Test_LargeList_ManagedCopySafe;
  end;

  [TestFixture]
  TTestSenseVoiceStream = class
  public
    [Test]
    procedure Test_NoNewAudio_SkipsDuplicatePreviewDecode;
    [Test]
    procedure Test_SilencePause_FreezesFirstSentence_AndConcatenatesMultiSentenceOnFinal;
    [Test]
    procedure Test_LongContinuousSpeech_ForceCommitsAtMaxSegmentBytes;
    [Test]
    procedure Test_Stop_IdempotentAndReEntrant_FiresOnFinalOnce;
    [Test]
    procedure Test_ReleaseLastRefInsideCallbacks_NoCrashNoDeadlock;
    [Test]
    procedure Test_ConcurrentFeedDoWorkAndStop_Stress_NoCrashNoLostTail;
  end;

implementation

procedure TTestParseCommaList.Test_EmptyText_ReturnsEmpty;
begin
  Assert.AreEqual(0, Integer(Length(ParseCommaList(''))));
end;

procedure TTestParseCommaList.Test_SingleToken_NoComma;
var
  L: TArray<string>;
begin
  L := ParseCommaList('hello');
  Assert.AreEqual(1, Integer(Length(L)));
  Assert.AreEqual('hello', L[0]);
end;

procedure TTestParseCommaList.Test_ThreeTokens;
var
  L: TArray<string>;
begin
  L := ParseCommaList('a,bb,ccc');
  Assert.AreEqual(3, Integer(Length(L)));
  Assert.AreEqual('a', L[0]);
  Assert.AreEqual('bb', L[1]);
  Assert.AreEqual('ccc', L[2]);
end;

procedure TTestParseCommaList.Test_EmptySegments_Preserved;
var
  L: TArray<string>;
begin
  L := ParseCommaList('a,,b');
  Assert.AreEqual(3, Integer(Length(L)));
  Assert.AreEqual('a', L[0]);
  Assert.AreEqual('', L[1]);
  Assert.AreEqual('b', L[2]);
end;

procedure TTestParseCommaList.Test_ChineseTokens;
var
  L: TArray<string>;
begin
  L := ParseCommaList('你好,世界, DeepBase');
  Assert.AreEqual(3, Integer(Length(L)));
  Assert.AreEqual('你好', L[0]);
  Assert.AreEqual('世界', L[1]);
  // 段保留分隔符后原样（含前导空格），与 tokens.csv 逐段语义一致
  Assert.AreEqual(' DeepBase', L[2]);
end;

procedure TTestParseCommaList.Test_LargeList_ManagedCopySafe;
const
  N = 500;
var
  LParts: TArray<string>;
  LText, LExpect: string;
  L: TArray<string>;
  I: Integer;
begin
  SetLength(LParts, N);
  for I := 0 to N - 1 do
    LParts[I] := 'tok' + I.ToString + '-' + StringOfChar('x', 40);
  LText := string.Join(',', LParts);
  L := ParseCommaList(LText);
  Assert.AreEqual(N, Integer(Length(L)));
  LExpect := 'tok499-' + StringOfChar('x', 40);
  Assert.AreEqual(LExpect, L[N - 1]);
  Assert.AreEqual('tok0-' + StringOfChar('x', 40), L[0]);
  // 回归点：历史上此处为按 SizeOf(string) 的裸内存批量拷贝（审计 T4.2），
  // 托管数组拷贝须走引用计数；函数退出释放 LList/L/LParts 时若曾裸 Move
  // 则 double-free，进程在此崩溃而非断言失败——能跑完即证明拷贝正确。
end;

function MakeTonePcm(ASampleValue: SmallInt; ADurationMs: Integer): TBytes;
var
  LSampleCount, I: Integer;
  LSamples: PSmallInt;
begin
  LSampleCount := (SENSEVOICE_STREAM_SAMPLE_RATE * ADurationMs) div 1000;
  SetLength(Result, LSampleCount * SizeOf(SmallInt));
  if LSampleCount > 0 then
  begin
    LSamples := PSmallInt(@Result[0]);
    for I := 0 to LSampleCount - 1 do
    begin
      LSamples^ := ASampleValue;
      Inc(LSamples);
    end;
  end;
end;

function MakeByteFilledTone(ASampleValue: SmallInt; AByteCount: Integer): TBytes;
var
  I, LPairCount: Integer;
  LSamples: PSmallInt;
begin
  SetLength(Result, AByteCount);
  LPairCount := AByteCount div SizeOf(SmallInt);
  if LPairCount > 0 then
  begin
    LSamples := PSmallInt(@Result[0]);
    for I := 0 to LPairCount - 1 do
    begin
      LSamples^ := ASampleValue;
      Inc(LSamples);
    end;
  end;
  if (AByteCount mod SizeOf(SmallInt)) <> 0 then
    Result[AByteCount - 1] := Byte(ASampleValue and $FF);
end;

procedure PumpSync(ADurationMs: Cardinal);
var
  LStart: UInt64;
begin
  LStart := TThread.GetTickCount64;
  while (TThread.GetTickCount64 - LStart) < ADurationMs do
  begin
    CheckSynchronize(5);
    Sleep(5);
  end;
  CheckSynchronize(0);
end;

function PumpSyncUntil(const ACondition: TFunc<Boolean>;
  ATimeoutMs: Cardinal): Boolean;
var
  LStart: UInt64;
begin
  Result := False;
  LStart := TThread.GetTickCount64;
  while (TThread.GetTickCount64 - LStart) < ATimeoutMs do
  begin
    CheckSynchronize(5);
    if ACondition() then
    begin
      Result := True;
      Break;
    end;
    Sleep(5);
  end;
  if not Result then
  begin
    CheckSynchronize(0);
    Result := ACondition();
  end;
end;

procedure WaitForThreadsWithSync(var AThreads: TArray<TThread>);
var
  I: Integer;
  LAllDone: Boolean;
begin
  while True do
  begin
    CheckSynchronize(5);
    LAllDone := True;
    for I := 0 to High(AThreads) do
    begin
      if Assigned(AThreads[I]) and (not AThreads[I].Finished) then
      begin
        LAllDone := False;
        Break;
      end;
    end;
    if LAllDone then
      Break;
    Sleep(1);
  end;
  for I := 0 to High(AThreads) do
  begin
    if Assigned(AThreads[I]) then
    begin
      AThreads[I].WaitFor;
      FreeAndNil(AThreads[I]);
    end;
  end;
  CheckSynchronize(0);
end;

procedure RecordThreadError(ALock: TCriticalSection; AErr: PString;
  const AMsg: string);
begin
  ALock.Enter;
  try
    if AErr^ = '' then
      AErr^ := AMsg;
  finally
    ALock.Leave;
  end;
end;

function MakeProducerThread(const AStream: IASRStream;
  AIterations: Integer; AErrLock: TCriticalSection;
  AErr: PString): TThread;
begin
  Result := TThread.CreateAnonymousThread(
    procedure
    var
      I: Integer;
      LFull, LPartA, LPartB: TBytes;
      LSample: SmallInt;
    begin
      try
        for I := 1 to AIterations do
        begin
          if (I mod 4) = 0 then
            LSample := 0
          else
            LSample := 7000;
          LFull := MakeByteFilledTone(LSample, 640);
          LPartA := Copy(LFull, 0, 321);
          LPartB := Copy(LFull, 321, 319);
          AStream.FeedAudio(LPartA);
          AStream.FeedAudio(LPartB);
          if (I mod 10) = 0 then
            Sleep(1);
        end;
      except
        on E: Exception do
          RecordThreadError(AErrLock, AErr, E.ClassName + ': ' + E.Message);
      end;
    end);
  Result.FreeOnTerminate := False;
end;

function MakeStopperThread(const AStream: IASRStream; ADelayMs: Integer;
  AErrLock: TCriticalSection; AErr: PString): TThread;
begin
  Result := TThread.CreateAnonymousThread(
    procedure
    begin
      try
        if ADelayMs > 0 then
          Sleep(ADelayMs);
        AStream.Stop;
      except
        on E: Exception do
          RecordThreadError(AErrLock, AErr, E.ClassName + ': ' + E.Message);
      end;
    end);
  Result.FreeOnTerminate := False;
end;

{ TTestSenseVoiceStream }

procedure TTestSenseVoiceStream.Test_NoNewAudio_SkipsDuplicatePreviewDecode;
var
  LStream: IASRStream;
  LDecodeCalls, LPartialCount, LFinalCount: Integer;
  LPartialText: string;
  LPartialIsFinal: Boolean;
  LFinalResult: TSpeechRecognitionResult;
begin
  LDecodeCalls := 0;
  LPartialCount := 0;
  LFinalCount := 0;
  LPartialText := '';
  LPartialIsFinal := True;
  LFinalResult := Default(TSpeechRecognitionResult);

  LStream := TDeepBaseSenseVoiceStream.Create(nil, 20,
    function(const APCM16: TBytes): string
    begin
      TInterlocked.Increment(LDecodeCalls);
      Result := '你好';
    end);
  try
    LStream.SetOnPartial(
      procedure(ARes: TASRPartialResult)
      begin
        TInterlocked.Increment(LPartialCount);
        LPartialText := ARes.Text;
        LPartialIsFinal := ARes.IsFinal;
      end);
    LStream.SetOnFinal(
      procedure(ARes: TSpeechRecognitionResult)
      begin
        TInterlocked.Increment(LFinalCount);
        LFinalResult := ARes;
      end);

    LStream.FeedAudio(MakeTonePcm(5000, 100));
    Assert.IsTrue(PumpSyncUntil(
      function: Boolean
      begin
        Result := TInterlocked.CompareExchange(LPartialCount, 0, 0) >= 1;
      end, 500), 'Expected initial partial callback');

    // 约 8 个后台轮询周期内不再喂入新音频，不得重复预览解码。
    PumpSync(160);
    Assert.AreEqual(1, TInterlocked.CompareExchange(LPartialCount, 0, 0));
    Assert.AreEqual('你好', LPartialText);
    Assert.IsFalse(LPartialIsFinal);
    Assert.AreEqual(1, TInterlocked.CompareExchange(LDecodeCalls, 0, 0));

    LStream.Stop;
    Assert.AreEqual(1, TInterlocked.CompareExchange(LFinalCount, 0, 0));
    Assert.IsTrue(LFinalResult.Success);
    Assert.AreEqual('你好', LFinalResult.Text);
  finally
    LStream := nil;
  end;
end;

procedure TTestSenseVoiceStream.Test_SilencePause_FreezesFirstSentence_AndConcatenatesMultiSentenceOnFinal;
var
  LVad: TDeepBaseSpeechVAD;
  LStream: IASRStream;
  LDecodeCalls, LFirstCommitDecoded, LPhaseAfterS1Commit: Integer;
  LSawS1Again, LCallsAfterCommit, LFinalCount: Integer;
  LPartialText: string;
  LFinalResult: TSpeechRecognitionResult;
  LStateLock: TCriticalSection;
begin
  LDecodeCalls := 0;
  LFirstCommitDecoded := 0;
  LPhaseAfterS1Commit := 0;
  LSawS1Again := 0;
  LFinalCount := 0;
  LPartialText := '';
  LFinalResult := Default(TSpeechRecognitionResult);
  LStateLock := TCriticalSection.Create;
  try
    // 20ms 一帧（320 采样 / 640 字节），连续 3 帧静音（60ms）判定句尾。
    LVad := TDeepBaseSpeechVAD.Create(-40, 20, SENSEVOICE_STREAM_SAMPLE_RATE, 0.06);
    LStream := TDeepBaseSenseVoiceStream.Create(nil, 40,
      function(const APCM16: TBytes): string
      var
        I, LCount, LSilentSamples: Integer;
        LSample: SmallInt;
        LHas6000, LHas12000: Boolean;
        LSamples: PSmallInt;
      begin
        TInterlocked.Increment(LDecodeCalls);
        LCount := Length(APCM16) div SizeOf(SmallInt);
        LHas6000 := False;
        LHas12000 := False;
        LSilentSamples := 0;
        if LCount > 0 then
        begin
          LSamples := PSmallInt(@APCM16[0]);
          for I := 0 to LCount - 1 do
          begin
            LSample := LSamples^;
            if LSample = 6000 then
              LHas6000 := True
            else if LSample = 12000 then
              LHas12000 := True
            else if LSample = 0 then
              Inc(LSilentSamples);
            Inc(LSamples);
          end;
        end;

        if (TInterlocked.CompareExchange(LPhaseAfterS1Commit, 0, 0) <> 0) and LHas6000 then
          TInterlocked.Exchange(LSawS1Again, 1);

        if LHas6000 and (LSilentSamples >= 3 * 320) then
          TInterlocked.Exchange(LFirstCommitDecoded, 1);

        if LHas6000 then
          Result := '第一句'
        else if LHas12000 then
          Result := '第二句'
        else
          Result := '';
      end,
      LVad, True);
    try
      LStream.SetOnPartial(
        procedure(ARes: TASRPartialResult)
        begin
          LStateLock.Enter;
          try
            LPartialText := ARes.Text;
          finally
            LStateLock.Leave;
          end;
        end);
      LStream.SetOnFinal(
        procedure(ARes: TSpeechRecognitionResult)
        begin
          TInterlocked.Increment(LFinalCount);
          LFinalResult := ARes;
        end);

      LStream.FeedAudio(MakeTonePcm(6000, 80));
      LStream.FeedAudio(MakeTonePcm(0, 80));
      Assert.IsTrue(PumpSyncUntil(
        function: Boolean
        begin
          LStateLock.Enter;
          try
            Result := (TInterlocked.CompareExchange(LFirstCommitDecoded, 0, 0) = 1) and
              (LPartialText = '第一句');
          finally
            LStateLock.Leave;
          end;
        end, 1000), 'Expected first sentence to commit on silence pause');

      TInterlocked.Exchange(LPhaseAfterS1Commit, 1);
      LCallsAfterCommit := TInterlocked.CompareExchange(LDecodeCalls, 0, 0);
      PumpSync(120);
      Assert.AreEqual(LCallsAfterCommit, TInterlocked.CompareExchange(LDecodeCalls, 0, 0));

      LStream.FeedAudio(MakeTonePcm(12000, 80));
      Assert.IsTrue(PumpSyncUntil(
        function: Boolean
        begin
          LStateLock.Enter;
          try
            Result := LPartialText = '第一句第二句';
          finally
            LStateLock.Leave;
          end;
        end, 1000), 'Expected partial text to combine committed prefix and tail');

      LStream.Stop;
      Assert.AreEqual(0, TInterlocked.CompareExchange(LSawS1Again, 0, 0),
        'Committed first sentence audio must not be re-decoded');
      Assert.AreEqual(1, TInterlocked.CompareExchange(LFinalCount, 0, 0));
      Assert.IsTrue(LFinalResult.Success);
      Assert.AreEqual('第一句第二句', LFinalResult.Text);
    finally
      LStream := nil;
    end;
  finally
    LStateLock.Free;
  end;
end;

procedure TTestSenseVoiceStream.Test_LongContinuousSpeech_ForceCommitsAtMaxSegmentBytes;
var
  LStream: IASRStream;
  LMaxSliceBytes, LFinalCount: Integer;
  LPartialText: string;
  LFinalResult: TSpeechRecognitionResult;
begin
  LMaxSliceBytes := 0;
  LFinalCount := 0;
  LPartialText := '';
  LFinalResult := Default(TSpeechRecognitionResult);

  LStream := TDeepBaseSenseVoiceStream.Create(nil, 30,
    function(const APCM16: TBytes): string
    var
      LLen, LCur: Integer;
    begin
      LLen := Length(APCM16);
      repeat
        LCur := TInterlocked.CompareExchange(LMaxSliceBytes, 0, 0);
        if LLen <= LCur then
          Break;
      until TInterlocked.CompareExchange(LMaxSliceBytes, LLen, LCur) = LCur;
      Result := Format('[%d]', [LLen]);
    end,
    nil, True, 3840);
  try
    LStream.SetOnPartial(
      procedure(ARes: TASRPartialResult)
      begin
        LPartialText := ARes.Text;
      end);
    LStream.SetOnFinal(
      procedure(ARes: TSpeechRecognitionResult)
      begin
        TInterlocked.Increment(LFinalCount);
        LFinalResult := ARes;
      end);

    // 300ms 连续有声 = 9600 字节（上限 3840 字节的 2.5 倍）。
    LStream.FeedAudio(MakeTonePcm(8000, 300));
    Assert.IsTrue(PumpSyncUntil(
      function: Boolean
      begin
        Result := LPartialText = '[3840][3840][1920]';
      end, 500), 'Expected DoWork to force-commit capped slices before Stop');
    LStream.Stop;

    Assert.IsTrue(LMaxSliceBytes <= 3840,
      'Decoded slice exceeded configured max segment bytes: ' + IntToStr(LMaxSliceBytes));
    Assert.AreEqual(1, TInterlocked.CompareExchange(LFinalCount, 0, 0));
    Assert.IsTrue(LFinalResult.Success);
    Assert.AreEqual('[3840][3840][1920]', LFinalResult.Text);
  finally
    LStream := nil;
  end;
end;

procedure TTestSenseVoiceStream.Test_Stop_IdempotentAndReEntrant_FiresOnFinalOnce;
var
  LStream: IASRStream;
  LFinalCount: Integer;
  LFinalResult: TSpeechRecognitionResult;
begin
  LFinalCount := 0;
  LFinalResult := Default(TSpeechRecognitionResult);

  LStream := TDeepBaseSenseVoiceStream.Create(nil, 30,
    function(const APCM16: TBytes): string
    begin
      Result := '测试';
    end);
  try
    LStream.SetOnFinal(
      procedure(ARes: TSpeechRecognitionResult)
      begin
        TInterlocked.Increment(LFinalCount);
        LFinalResult := ARes;
        // 回调内重入调用 Stop，不得死锁也不得重复触发 OnFinal。
        LStream.Stop;
      end);

    LStream.FeedAudio(MakeTonePcm(5000, 100));
    LStream.Stop;
    LStream.Stop;
    LStream.Stop;
    LStream.FeedAudio(MakeTonePcm(5000, 100));
    LStream.Stop;

    Assert.AreEqual(1, TInterlocked.CompareExchange(LFinalCount, 0, 0));
    Assert.IsTrue(LFinalResult.Success);
    Assert.AreEqual('测试', LFinalResult.Text);
    Assert.IsFalse(LStream.Running);
  finally
    LStream := nil;
  end;
end;

procedure TTestSenseVoiceStream.Test_ReleaseLastRefInsideCallbacks_NoCrashNoDeadlock;
var
  LStream: IASRStream;
  LFinalCount, LPartialCount: Integer;
  LFinalText: string;
begin
  // 场景 A：OnFinal 内将外部最后一个 IASRStream 引用置空，不得崩溃。
  LFinalCount := 0;
  LFinalText := '';
  LStream := TDeepBaseSenseVoiceStream.Create(nil, 30,
    function(const APCM16: TBytes): string
    begin
      Result := '收尾';
    end);
  LStream.SetOnFinal(
    procedure(ARes: TSpeechRecognitionResult)
    begin
      TInterlocked.Increment(LFinalCount);
      LFinalText := ARes.Text;
      LStream := nil;
    end);
  LStream.FeedAudio(MakeTonePcm(5000, 100));
  LStream.Stop;
  Assert.IsNull(LStream);
  Assert.AreEqual(1, TInterlocked.CompareExchange(LFinalCount, 0, 0));
  Assert.AreEqual('收尾', LFinalText);

  // 场景 B：OnPartial 内重入 Stop 并释放最后一个引用，不得死锁且仅触发一次 OnFinal。
  LPartialCount := 0;
  LFinalCount := 0;
  LFinalText := '';
  LStream := TDeepBaseSenseVoiceStream.Create(nil, 20,
    function(const APCM16: TBytes): string
    begin
      Result := '半句';
    end);
  LStream.SetOnFinal(
    procedure(ARes: TSpeechRecognitionResult)
    begin
      TInterlocked.Increment(LFinalCount);
      LFinalText := ARes.Text;
    end);
  LStream.SetOnPartial(
    procedure(ARes: TASRPartialResult)
    begin
      TInterlocked.Increment(LPartialCount);
      LStream.Stop;
      LStream := nil;
    end);
  LStream.FeedAudio(MakeTonePcm(5000, 100));
  Assert.IsTrue(PumpSyncUntil(
    function: Boolean
    begin
      Result := (TInterlocked.CompareExchange(LPartialCount, 0, 0) = 1) and
        (TInterlocked.CompareExchange(LFinalCount, 0, 0) = 1);
    end, 1000), 'Expected partial-triggered re-entrant Stop and final callback');
  // 泵一次消息队列，让 ForceQueue 延迟释放的最后一个引用完成析构。
  PumpSync(50);
  Assert.IsNull(LStream);
  Assert.AreEqual(1, TInterlocked.CompareExchange(LPartialCount, 0, 0));
  Assert.AreEqual(1, TInterlocked.CompareExchange(LFinalCount, 0, 0));
  Assert.AreEqual('半句', LFinalText);
end;

procedure TTestSenseVoiceStream.Test_ConcurrentFeedDoWorkAndStop_Stress_NoCrashNoLostTail;
const
  PRODUCER_COUNT = 4;
  ITER_PER_PRODUCER = 60;
  EXPECTED_TOTAL_BYTES = PRODUCER_COUNT * ITER_PER_PRODUCER * 640;
var
  LStream: IASRStream;
  LVad: TDeepBaseSpeechVAD;
  LProducers, LStoppers: TArray<TThread>;
  LErrLock: TCriticalSection;
  LErrorMsg: string;
  LFinalCount, LRound, I: Integer;
  LFinalResult: TSpeechRecognitionResult;
  LParts: TArray<string>;
  LSumBytes, LVal: Int64;
begin
  LErrLock := TCriticalSection.Create;
  try
    // 子测试 A：多线程交错喂入（含奇偶拆包）+ DoWork 切句预览 + 并发 Stop，验证总字节守恒无丢失。
    LErrorMsg := '';
    LFinalCount := 0;
    LFinalResult := Default(TSpeechRecognitionResult);
    LVad := TDeepBaseSpeechVAD.Create(-40, 20, SENSEVOICE_STREAM_SAMPLE_RATE, 0.04);
    LStream := TDeepBaseSenseVoiceStream.Create(nil, 5,
      function(const APCM16: TBytes): string
      begin
        Result := IntToStr(Length(APCM16)) + ';';
      end,
      LVad, True, 3840);
    try
      LStream.SetOnPartial(
        procedure(ARes: TASRPartialResult)
        begin
        end);
      LStream.SetOnFinal(
        procedure(ARes: TSpeechRecognitionResult)
        begin
          TInterlocked.Increment(LFinalCount);
          LFinalResult := ARes;
        end);

      SetLength(LProducers, PRODUCER_COUNT);
      for I := 0 to High(LProducers) do
      begin
        LProducers[I] := MakeProducerThread(LStream, ITER_PER_PRODUCER,
          LErrLock, @LErrorMsg);
        LProducers[I].Start;
      end;
      WaitForThreadsWithSync(LProducers);

      SetLength(LStoppers, 3);
      for I := 0 to High(LStoppers) do
      begin
        LStoppers[I] := MakeStopperThread(LStream, 0, LErrLock, @LErrorMsg);
        LStoppers[I].Start;
      end;
      LStream.Stop;
      WaitForThreadsWithSync(LStoppers);

      Assert.AreEqual('', LErrorMsg);
      Assert.AreEqual(1, TInterlocked.CompareExchange(LFinalCount, 0, 0));
      Assert.IsTrue(LFinalResult.Success);
      Assert.IsFalse(LStream.Running);

      LSumBytes := 0;
      LParts := SplitString(LFinalResult.Text, ';');
      for I := 0 to High(LParts) do
      begin
        if LParts[I] <> '' then
        begin
          Assert.IsTrue(TryStrToInt64(LParts[I], LVal),
            'Unexpected slice length token: ' + LParts[I]);
          Inc(LSumBytes, LVal);
        end;
      end;
      Assert.AreEqual<Int64>(EXPECTED_TOTAL_BYTES, LSumBytes);
    finally
      LStream := nil;
    end;

    // 子测试 B：连续 8 轮并发 Feed + DoWork + 半途双线程竞态 Stop，验证无崩溃/无死锁/不重发 OnFinal。
    for LRound := 1 to 8 do
    begin
      LErrorMsg := '';
      LFinalCount := 0;
      LVad := TDeepBaseSpeechVAD.Create(-40, 20, SENSEVOICE_STREAM_SAMPLE_RATE, 0.04);
      LStream := TDeepBaseSenseVoiceStream.Create(nil, 5,
        function(const APCM16: TBytes): string
        begin
          Result := '段;';
        end,
        LVad, True, 3840);
      try
        LStream.SetOnPartial(
          procedure(ARes: TASRPartialResult)
          begin
          end);
        LStream.SetOnFinal(
          procedure(ARes: TSpeechRecognitionResult)
          begin
            TInterlocked.Increment(LFinalCount);
          end);

        SetLength(LProducers, 3);
        for I := 0 to High(LProducers) do
        begin
          LProducers[I] := MakeProducerThread(LStream, 40, LErrLock, @LErrorMsg);
          LProducers[I].Start;
        end;

        SetLength(LStoppers, 2);
        LStoppers[0] := MakeStopperThread(LStream, 15, LErrLock, @LErrorMsg);
        LStoppers[1] := MakeStopperThread(LStream, 20, LErrLock, @LErrorMsg);
        LStoppers[0].Start;
        LStoppers[1].Start;

        WaitForThreadsWithSync(LStoppers);
        WaitForThreadsWithSync(LProducers);

        Assert.AreEqual('', LErrorMsg, 'Round ' + IntToStr(LRound));
        Assert.IsTrue(TInterlocked.CompareExchange(LFinalCount, 0, 0) <= 1,
          'OnFinal fired more than once in round ' + IntToStr(LRound));
        Assert.IsFalse(LStream.Running);
      finally
        LStream := nil;
      end;
    end;
  finally
    LErrLock.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestParseCommaList);
  TDUnitX.RegisterTestFixture(TTestSenseVoiceStream);

end.
