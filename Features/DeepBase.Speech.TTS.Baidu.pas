unit DeepBase.Speech.TTS.Baidu;

{ ============================================================================
  DeepBase.Speech.TTS.Baidu — Baidu commercial TTS backend (text2audio).
  Uses shared TBaiduSpeechTokenClient in DeepBaseSpeechCore (zero E2199).
  Defaults to voice '4176' (度有为, verified 24kHz) and lossless WAV (aue=6).
  Never advertises duplicate fallback IDs 4118/4119.
  Self-registers to TSpeechRegistry with nil TTSFactory (API-key gated).
  ============================================================================ }

interface

uses
  System.SysUtils,
  DeepBase.Speech.Baidu.Common,
  DeepBase.Speech.Registry,
  DeepBase.Speech.Types;

const
  BAIDU_DEFAULT_VOICE_ID = '4176';

type
  TBaiduTTSBackend = class(TInterfacedObject, ITTSBackend, ITTSByteBackend)
  private
    FTokenClient: TBaiduSpeechTokenClient;
    FLastError: string;
    FOnDone: TProc;
    function MapVoiceId(const AVoiceId: string): string;
    function MapOutputFormat(const AFormat: string; out AAue: string; out AExt: string): Boolean;
    function MapSpeed(ARate: Integer): Integer;
    function MapPitch(APitch: Integer): Integer;
    function MapVolume(AVolume: Integer): Integer;
    function RedactText(const AText: string): string;
  public
    constructor Create(const AConfig: TSpeechBaiduConfig;
      const ATransport: ISpeechHttpTransport = nil); overload;
    constructor Create(const AApiKey, ASecretKey: string;
      const ACuid: string = 'DeepBase'); overload;
    destructor Destroy; override;

    class function CreateFromEnvironment(const ACuid: string = 'DeepBase'): TBaiduTTSBackend; static;

    function IsAvailable: Boolean;
    function SupportedVoices(const ALanguage: string): TArray<TTTSVoice>;
    procedure Speak(const AText: string; const AOptions: TTTSOptions);
    procedure SpeakAsync(const AText: string; const AOptions: TTTSOptions;
      AOnDone: TProc);
    procedure Stop;

    function SynthesizeToBytes(const AText: string;
      const AOptions: TTTSOptions): TBytes;
    function SynthesizeWithMeta(const AText: string;
      const AOptions: TTTSOptions): TTTSSynthesisResult;
    function GetLastError: string;
    property LastError: string read GetLastError;
  end;

implementation

uses
  System.Classes,
  System.JSON,
  System.Math,
  System.Net.URLClient,
  System.NetEncoding;

type
  TBaiduVoiceEntry = record
    Id: string;
    Name: string;
    Gender: string;
  end;

const
  // Verified distinct voices from live Baidu text2audio probe (4118/4119 excluded: identical fallback bytes).
  VERIFIED_BAIDU_VOICES: array[0..15] of TBaiduVoiceEntry = (
    (Id: '4176'; Name: '度有为 (24kHz)'; Gender: 'male'),
    (Id: '4129'; Name: '度小彦 (24kHz)'; Gender: 'male'),
    (Id: '4140'; Name: '度小新 (24kHz)'; Gender: 'female'),
    (Id: '4100'; Name: '度小雯'; Gender: 'female'),
    (Id: '4105'; Name: '度灵儿'; Gender: 'female'),
    (Id: '4106'; Name: '度博文臻品'; Gender: 'male'),
    (Id: '4115'; Name: '度小贤'; Gender: 'male'),
    (Id: '4003'; Name: '度逍遥臻品'; Gender: 'male'),
    (Id: '5118'; Name: '度小鹿'; Gender: 'female'),
    (Id: '5003'; Name: '度逍遥精品'; Gender: 'male'),
    (Id: '106';  Name: '度博文'; Gender: 'male'),
    (Id: '5';    Name: '度小娇'; Gender: 'female'),
    (Id: '0';    Name: '度小美'; Gender: 'female'),
    (Id: '1';    Name: '度小宇'; Gender: 'male'),
    (Id: '3';    Name: '度逍遥'; Gender: 'male'),
    (Id: '4';    Name: '度丫丫'; Gender: 'female')
  );

function ClampInt(AValue, AMin, AMax: Integer): Integer;
begin
  if AValue < AMin then
    Result := AMin
  else if AValue > AMax then
    Result := AMax
  else
    Result := AValue;
end;

function FormHeaders: TNetHeaders;
begin
  SetLength(Result, 1);
  Result[0] := TNameValuePair.Create('Content-Type', 'application/x-www-form-urlencoded');
end;

function IsJsonPayload(const AResponse: TSpeechHttpResponse): Boolean;
var
  LowerType: string;
  Idx: Integer;
begin
  LowerType := LowerCase(Trim(AResponse.ContentType));
  if Pos('json', LowerType) > 0 then
    Exit(True);
  Idx := 0;
  while (Idx < Length(AResponse.BodyBytes)) and
        (AResponse.BodyBytes[Idx] in [9, 10, 13, 32]) do
    Inc(Idx);
  Result := (Idx < Length(AResponse.BodyBytes)) and (AResponse.BodyBytes[Idx] = Ord('{'));
end;

{ TBaiduTTSBackend }

constructor TBaiduTTSBackend.Create(const AConfig: TSpeechBaiduConfig;
  const ATransport: ISpeechHttpTransport);
begin
  inherited Create;
  FTokenClient := TBaiduSpeechTokenClient.Create(AConfig, ATransport);
  FLastError := '';
end;

constructor TBaiduTTSBackend.Create(const AApiKey, ASecretKey, ACuid: string);
begin
  Create(TSpeechBaiduConfig.Create(AApiKey, ASecretKey, ACuid));
end;

destructor TBaiduTTSBackend.Destroy;
begin
  FTokenClient.Free;
  inherited;
end;

class function TBaiduTTSBackend.CreateFromEnvironment(
  const ACuid: string): TBaiduTTSBackend;
begin
  Result := TBaiduTTSBackend.Create(TSpeechBaiduConfig.FromEnvironment(ACuid));
end;

function TBaiduTTSBackend.GetLastError: string;
begin
  Result := FLastError;
end;

function TBaiduTTSBackend.RedactText(const AText: string): string;
var
  Cfg: TSpeechBaiduConfig;
begin
  Result := AText;
  Cfg := FTokenClient.Config;
  if Cfg.ApiKey <> '' then
    Result := StringReplace(Result, Cfg.ApiKey, '[REDACTED]', [rfReplaceAll]);
  if Cfg.SecretKey <> '' then
    Result := StringReplace(Result, Cfg.SecretKey, '[REDACTED]', [rfReplaceAll]);
end;

function TBaiduTTSBackend.IsAvailable: Boolean;
begin
  Result := FTokenClient.Config.HasCredentials;
end;

procedure TBaiduTTSBackend.Stop;
begin
  // Synchronous REST API — nothing to abort in flight.
end;

function TBaiduTTSBackend.MapVoiceId(const AVoiceId: string): string;
var
  Clean: string;
begin
  Clean := LowerCase(Trim(AVoiceId));
  if (Clean = '') or (Clean = 'putongnansheng') or (Clean = 'default') then
    Result := BAIDU_DEFAULT_VOICE_ID
  else if Clean = 'putongnvsheng' then
    Result := '4140'
  else if Clean = 'cixingnansheng' then
    Result := '106'
  else
    Result := Trim(AVoiceId);
end;

function TBaiduTTSBackend.MapOutputFormat(const AFormat: string;
  out AAue, AExt: string): Boolean;
var
  Clean: string;
begin
  Clean := LowerCase(Trim(AFormat));
  if (Clean = '') or (Clean = 'wav') then
  begin
    AAue := '6';
    AExt := 'wav';
    Exit(True);
  end;
  if Clean = 'mp3' then
  begin
    AAue := '3';
    AExt := 'mp3';
    Exit(True);
  end;
  if Clean = 'pcm' then
  begin
    AAue := '4';
    AExt := 'pcm';
    Exit(True);
  end;
  AAue := '';
  AExt := '';
  Result := False;
end;

function TBaiduTTSBackend.MapSpeed(ARate: Integer): Integer;
begin
  Result := ClampInt(5 + Round(ClampInt(ARate, -100, 100) / 20.0), 0, 15);
end;

function TBaiduTTSBackend.MapPitch(APitch: Integer): Integer;
begin
  Result := ClampInt(5 + Round(ClampInt(APitch, -100, 100) / 20.0), 0, 15);
end;

function TBaiduTTSBackend.MapVolume(AVolume: Integer): Integer;
var
  Clamped: Integer;
begin
  // Both 0 (DeepInput TrackBar center) and 100 (TTTSOptions.Default) map to Baidu
  // neutral vol=5 because voice 4176 peaks near -0.4 dBFS at vol=5 already.
  Clamped := ClampInt(AVolume, -100, 100);
  if (Clamped = 0) or (Clamped = 100) then
    Result := 5
  else
    Result := ClampInt(5 + Round(Clamped * 5.0 / 100.0), 0, 15);
end;

function TBaiduTTSBackend.SupportedVoices(const ALanguage: string): TArray<TTTSVoice>;
var
  I: Integer;
  Lang: string;
begin
  Lang := LowerCase(Trim(ALanguage));
  if (Lang <> '') and (Pos('zh', Lang) <> 1) then
  begin
    SetLength(Result, 0);
    Exit;
  end;

  SetLength(Result, Length(VERIFIED_BAIDU_VOICES));
  for I := 0 to High(VERIFIED_BAIDU_VOICES) do
  begin
    Result[I].Id := VERIFIED_BAIDU_VOICES[I].Id;
    Result[I].Name := VERIFIED_BAIDU_VOICES[I].Name;
    Result[I].Language := 'zh-CN';
    Result[I].Gender := VERIFIED_BAIDU_VOICES[I].Gender;
  end;
end;

procedure TBaiduTTSBackend.Speak(const AText: string; const AOptions: TTTSOptions);
begin
  SynthesizeToBytes(AText, AOptions);
end;

procedure TBaiduTTSBackend.SpeakAsync(const AText: string;
  const AOptions: TTTSOptions; AOnDone: TProc);
begin
  FOnDone := AOnDone;
  TThread.CreateAnonymousThread(
    procedure
    begin
      Speak(AText, AOptions);
      if Assigned(AOnDone) then
        TThread.ForceQueue(nil,
          TThreadProcedure(procedure
          begin
            AOnDone();
          end));
    end).Start;
end;

function TBaiduTTSBackend.SynthesizeToBytes(const AText: string;
  const AOptions: TTTSOptions): TBytes;
var
  Res: TTTSSynthesisResult;
begin
  Res := SynthesizeWithMeta(AText, AOptions);
  if Res.Success then
    Result := Res.AudioBytes
  else
    Result := nil;
end;

function TBaiduTTSBackend.SynthesizeWithMeta(const AText: string;
  const AOptions: TTTSOptions): TTTSSynthesisResult;
var
  Attempt: Integer;
  Aue, Ext, Body, Cuid, ErrMsg, JsonBody, Token, VoiceId: string;
  BitsPerSample, Channels, ErrNo, SampleRate, Spd, Pit, Vol: Integer;
  DataBytes: Int64;
  DurationSec: Double;
  JsonErr: TJSONObject;
  Response: TSpeechHttpResponse;
begin
  FLastError := '';

  if Trim(AText) = '' then
  begin
    FLastError := 'Baidu TTS text is empty';
    Exit(TTTSSynthesisResult.Failed('EMPTY_TEXT', FLastError));
  end;

  if not MapOutputFormat(AOptions.OutputFormat, Aue, Ext) then
  begin
    FLastError := 'Unsupported Baidu TTS output format: ' + AOptions.OutputFormat;
    Exit(TTTSSynthesisResult.Failed('UNSUPPORTED_FORMAT', FLastError));
  end;

  Token := FTokenClient.ObtainToken;
  if Token = '' then
  begin
    FLastError := FTokenClient.LastError;
    Exit(TTTSSynthesisResult.Failed('TOKEN_FAILED', FLastError));
  end;

  VoiceId := MapVoiceId(AOptions.VoiceId);
  Spd := MapSpeed(AOptions.Rate);
  Pit := MapPitch(AOptions.Pitch);
  Vol := MapVolume(AOptions.Volume);
  Cuid := FTokenClient.Config.Cuid;
  if Trim(Cuid) = '' then
    Cuid := 'DeepBase';

  for Attempt := 0 to 1 do
  begin
    Body := 'tex=' + TNetEncoding.URL.Encode(AText) +
      '&tok=' + TNetEncoding.URL.Encode(Token) +
      '&cuid=' + TNetEncoding.URL.Encode(Cuid) +
      '&lan=zh' +
      '&ctp=1' +
      '&per=' + TNetEncoding.URL.Encode(VoiceId) +
      '&spd=' + IntToStr(Spd) +
      '&pit=' + IntToStr(Pit) +
      '&vol=' + IntToStr(Vol) +
      '&aue=' + Aue;

    try
      Response := FTokenClient.Transport.Send('POST', BaiduSynthesizeUrl, Body, FormHeaders);
    except
      on E: Exception do
      begin
        FLastError := RedactText('Baidu TTS request failed: ' + E.Message);
        if Attempt = 0 then
          Continue;
        Exit(TTTSSynthesisResult.Failed('REQUEST_FAILED', FLastError));
      end;
    end;

    if (Response.StatusCode >= 500) and (Attempt = 0) then
      Continue;

    if IsJsonPayload(Response) then
    begin
      if Length(Response.BodyBytes) > 0 then
        JsonBody := TEncoding.UTF8.GetString(Response.BodyBytes)
      else
        JsonBody := Response.Body;

      if SpeechParseJsonObject(JsonBody, JsonErr) then
      begin
        try
          ErrNo := SpeechJsonInt(JsonErr, 'err_no', -1);
          ErrMsg := RedactText(SpeechJsonString(JsonErr, 'err_msg', 'Baidu TTS service error'));
        finally
          JsonErr.Free;
        end;
        if (ErrNo = 502) and (Attempt = 0) then
          Continue;
        FLastError := Format('BAIDU_%d: %s', [ErrNo, ErrMsg]);
        Exit(TTTSSynthesisResult.Failed(Format('BAIDU_%d', [ErrNo]), ErrMsg));
      end;

      FLastError := RedactText('Baidu TTS returned unparseable JSON error');
      Exit(TTTSSynthesisResult.Failed('INVALID_ERROR_JSON', FLastError));
    end;

    if not SpeechIsSuccessStatus(Response.StatusCode) then
    begin
      FLastError := RedactText(Format('Baidu TTS HTTP %d %s',
        [Response.StatusCode, Response.StatusText]));
      Exit(TTTSSynthesisResult.Failed('HTTP_ERROR', FLastError));
    end;

    if Length(Response.BodyBytes) = 0 then
    begin
      FLastError := 'Baidu TTS returned empty audio payload';
      Exit(TTTSSynthesisResult.Failed('EMPTY_AUDIO', FLastError));
    end;

    if Ext = 'wav' then
    begin
      if not TSpeechAudioUtils.TryParseWavHeader(
        Response.BodyBytes, SampleRate, Channels, BitsPerSample, DataBytes, DurationSec) then
      begin
        FLastError := 'Baidu TTS WAV response missing valid RIFF WAVE header';
        Exit(TTTSSynthesisResult.Failed('INVALID_WAV', FLastError));
      end;
      Exit(TTTSSynthesisResult.Succeeded(
        Response.BodyBytes, Ext, SampleRate, Channels, BitsPerSample, DurationSec, VoiceId));
    end;

    if Ext = 'pcm' then
    begin
      if (Length(Response.BodyBytes) mod 2) <> 0 then
      begin
        FLastError := 'Baidu TTS PCM payload has odd byte count';
        Exit(TTTSSynthesisResult.Failed('INVALID_PCM', FLastError));
      end;
      DurationSec := Length(Response.BodyBytes) / 32000.0;
      Exit(TTTSSynthesisResult.Succeeded(
        Response.BodyBytes, Ext, 16000, 1, 16, DurationSec, VoiceId));
    end;

    // MP3: exact duration requires decoding downstream (do not fabricate char-count duration).
    Exit(TTTSSynthesisResult.Succeeded(
      Response.BodyBytes, Ext, 16000, 1, 0, 0.0, VoiceId));
  end;

  FLastError := 'Baidu TTS synthesis exhausted retries';
  Result := TTTSSynthesisResult.Failed('RETRY_EXHAUSTED', FLastError);
end;

initialization
  var Info: TSpeechBackendInfo;
  Info.Kind := sbkTTS;
  Info.Name := 'Baidu';
  Info.IsCloud := True;
  Info.RequiresMic := False;
  Info.SupportsBatch := True;
  Info.SupportsStreaming := False;
  Info.SupportsGrammar := False;
  Info.IsAvailableFunc := function: Boolean
    begin
      Result := TSpeechBaiduConfig.FromEnvironment.HasCredentials;
    end;
  Info.Enabled := True;
  Info.Priority := 25;
  Info.TTSFactory := nil; // Config-gated: caller injects credentials explicitly.
  TSpeechRegistry.Register(Info);

finalization
  TSpeechRegistry.Disable('Baidu', sbkTTS);

end.
