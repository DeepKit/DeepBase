unit DeepBase.Speech.ASR.Baidu;

interface

uses
  System.SysUtils,
  DeepBase.Speech.Baidu.Common,
  DeepBase.Speech.Types;

const
  BaiduTokenUrl = DeepBase.Speech.Baidu.Common.BaiduTokenUrl;
  BaiduRecognizeUrl = DeepBase.Speech.Baidu.Common.BaiduRecognizeUrl;

type
  TSpeechBaiduConfig = DeepBase.Speech.Baidu.Common.TSpeechBaiduConfig;
  TSpeechHttpResponse = DeepBase.Speech.Baidu.Common.TSpeechHttpResponse;
  ISpeechHttpTransport = DeepBase.Speech.Baidu.Common.ISpeechHttpTransport;
  TSpeechHttpClientTransport = DeepBase.Speech.Baidu.Common.TSpeechHttpClientTransport;
  TSpeechUnifiedHttpTransport = DeepBase.Speech.Baidu.Common.TSpeechUnifiedHttpTransport;

  TDeepBaseBaiduSpeechRecognizer = class(TInterfacedObject, ISpeechRecognizer)
  private
    FTokenClient: TBaiduSpeechTokenClient;
    FLastError: string;
    function ObtainToken: string;
  public
    constructor Create(const AConfig: TSpeechBaiduConfig;
      const ATransport: ISpeechHttpTransport = nil);
    destructor Destroy; override;
    function CheckStatus(out AError: string): Boolean;
    function Recognize(const AAudio: TSpeechAudioData;
      const AOptions: TSpeechRecognitionOptions): TSpeechRecognitionResult;
    property LastError: string read FLastError;
  end;

implementation

uses
  System.JSON,
  System.Net.URLClient,
  System.NetEncoding;

function HeaderContentTypeJson: TNetHeaders;
begin
  SetLength(Result, 1);
  Result[0] := TNameValuePair.Create('Content-Type', 'application/json');
end;

constructor TDeepBaseBaiduSpeechRecognizer.Create(
  const AConfig: TSpeechBaiduConfig; const ATransport: ISpeechHttpTransport);
begin
  inherited Create;
  FTokenClient := TBaiduSpeechTokenClient.Create(AConfig, ATransport);
  FLastError := '';
end;

destructor TDeepBaseBaiduSpeechRecognizer.Destroy;
begin
  FTokenClient.Free;
  inherited;
end;

function TDeepBaseBaiduSpeechRecognizer.ObtainToken: string;
begin
  Result := FTokenClient.ObtainToken;
  if Result = '' then
    FLastError := FTokenClient.LastError;
end;

function TDeepBaseBaiduSpeechRecognizer.CheckStatus(out AError: string): Boolean;
begin
  Result := ObtainToken <> '';
  AError := FLastError;
end;

function TDeepBaseBaiduSpeechRecognizer.Recognize(const AAudio: TSpeechAudioData;
  const AOptions: TSpeechRecognitionOptions): TSpeechRecognitionResult;
var
  Body: TJSONObject;
  Cuid: string;
  ErrNo: Integer;
  Json: TJSONObject;
  Response: TSpeechHttpResponse;
  ResultArray: TJSONArray;
  SpeechB64: string;
  Token: string;
  Value: TJSONValue;
begin
  FLastError := '';

  if AAudio.IsEmpty or (Length(AAudio.PCMData) < 3200) then
    Exit(TSpeechRecognitionResult.Failed(srsEmptyAudio, 'empty_audio',
      'Audio is empty or too short'));

  if (AAudio.Format.Encoding <> saePCM16) or
     (AAudio.Format.Channels <> 1) or
     (AAudio.Format.BitsPerSample <> 16) then
    Exit(TSpeechRecognitionResult.Failed(srsProviderNotReady,
      'unsupported_audio_format', 'Baidu ASR requires PCM16 mono audio'));

  Token := ObtainToken;
  if Token = '' then
    Exit(TSpeechRecognitionResult.Failed(srsProviderNotReady, 'token_failed',
      FLastError));

  Cuid := AOptions.Cuid;
  if Cuid = '' then
    Cuid := FTokenClient.Config.Cuid;
  if Cuid = '' then
    Cuid := 'DeepBase';

  Body := TJSONObject.Create;
  try
    SpeechB64 := TNetEncoding.Base64.EncodeBytesToString(
      @AAudio.PCMData[0], Length(AAudio.PCMData));
    SpeechB64 := SpeechB64.Replace(#13#10, '', [rfReplaceAll]);

    Body.AddPair('format', 'pcm');
    Body.AddPair('rate', TJSONNumber.Create(AAudio.Format.SampleRate));
    Body.AddPair('channel', TJSONNumber.Create(1));
    Body.AddPair('cuid', Cuid);
    Body.AddPair('token', Token);
    Body.AddPair('speech', SpeechB64);
    Body.AddPair('len', TJSONNumber.Create(Length(AAudio.PCMData)));
    Body.AddPair('pid', TJSONNumber.Create(FTokenClient.Config.Pid));

    try
      Response := FTokenClient.Transport.Send('POST', BaiduRecognizeUrl, Body.ToJSON,
        HeaderContentTypeJson);
    except
      on E: Exception do
        Exit(TSpeechRecognitionResult.Failed(srsHttpError, 'request_failed',
          E.Message));
    end;
  finally
    Body.Free;
  end;

  if not SpeechIsSuccessStatus(Response.StatusCode) then
    Exit(TSpeechRecognitionResult.Failed(srsHttpError, 'http_error',
      Format('Baidu ASR HTTP %d %s', [Response.StatusCode, Response.StatusText]),
      Response.Body));

  if not SpeechParseJsonObject(Response.Body, Json) then
    Exit(TSpeechRecognitionResult.Failed(srsParseError, 'invalid_json',
      'Baidu ASR returned invalid JSON', Copy(Response.Body, 1, 200)));

  try
    ErrNo := SpeechJsonInt(Json, 'err_no', -1);
    if ErrNo <> 0 then
      Exit(TSpeechRecognitionResult.Failed(srsServiceError,
        IntToStr(ErrNo), SpeechJsonString(Json, 'err_msg', 'Baidu ASR service error'),
        Response.Body));

    Value := Json.FindValue('result');
    if Value is TJSONArray then
      ResultArray := TJSONArray(Value)
    else
      ResultArray := nil;

    if (ResultArray = nil) or (ResultArray.Count = 0) then
      Exit(TSpeechRecognitionResult.Failed(srsServiceError, 'empty_result',
        'Baidu ASR returned empty result', Response.Body));

    Result := TSpeechRecognitionResult.Succeeded(ResultArray.Items[0].Value,
      Response.Body);
  finally
    Json.Free;
  end;
end;

end.
