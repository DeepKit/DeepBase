unit DeepBase.Speech.Baidu.Common;

{ ============================================================================
  DeepBase.Speech.Baidu.Common
  Shared Baidu Speech config, binary-safe HTTP transport, and thread-safe
  OAuth2 token cache living in DeepBaseSpeechCore so sibling packages
  DeepBaseSpeechASR and DeepBaseSpeechTTS share one implementation without
  cross-package dependency or E2199 duplicate-unit errors.
  ============================================================================ }

interface

uses
  System.JSON,
  System.Net.URLClient,
  System.SysUtils,
  DeepBase.Net.Transport,
  DeepBase.Speech.Types;

const
  BaiduTokenUrl = 'https://aip.baidubce.com/oauth/2.0/token';
  BaiduRecognizeUrl = 'https://vop.baidu.com/server_api';
  BaiduSynthesizeUrl = 'https://tsn.baidu.com/text2audio';

type
  TSpeechBaiduConfig = record
    ApiKey: string;
    SecretKey: string;
    Cuid: string;
    Pid: Integer;
    TimeoutMs: Integer;
    class function Create(const AApiKey, ASecretKey: string;
      const ACuid: string = 'DeepBase'; APid: Integer = 1537;
      ATimeoutMs: Integer = 30000): TSpeechBaiduConfig; static;
    class function FromEnvironment(const ACuid: string = 'DeepBase';
      APid: Integer = 1537; ATimeoutMs: Integer = 30000): TSpeechBaiduConfig; static;
    function HasCredentials: Boolean;
  end;

  TSpeechHttpResponse = record
    StatusCode: Integer;
    Body: string;
    StatusText: string;
    BodyBytes: TBytes;
    ContentType: string;
    class function Create(AStatusCode: Integer; const ABody: string;
      const AStatusText: string = ''): TSpeechHttpResponse; static;
    class function CreateBinary(AStatusCode: Integer; const ABytes: TBytes;
      const AContentType: string; const AStatusText: string = ''): TSpeechHttpResponse; static;
  end;

  ISpeechHttpTransport = interface
    ['{94D63528-83E5-4359-B52B-9E267DFE2BE1}']
    function Send(const AMethod, AUrl, ABody: string;
      const AHeaders: TNetHeaders): TSpeechHttpResponse;
  end;

  TSpeechHttpClientTransport = class(TInterfacedObject, ISpeechHttpTransport)
  private
    FHttpClient: TObject;
  public
    constructor Create(ATimeoutMs: Integer = 30000);
    destructor Destroy; override;
    function Send(const AMethod, AUrl, ABody: string;
      const AHeaders: TNetHeaders): TSpeechHttpResponse;
  end;

  TSpeechUnifiedHttpTransport = class(TInterfacedObject, ISpeechHttpTransport)
  private
    FTransport: IDeepBaseHttpTransport;
    FTimeoutMs: Integer;
  public
    constructor Create(const ATransport: IDeepBaseHttpTransport;
      ATimeoutMs: Integer = 30000);
    function Send(const AMethod, AUrl, ABody: string;
      const AHeaders: TNetHeaders): TSpeechHttpResponse;
  end;

  TBaiduSpeechTokenClient = class
  private
    FLock: TObject;
    FConfig: TSpeechBaiduConfig;
    FTransport: ISpeechHttpTransport;
    FAccessToken: string;
    FTokenExpireTime: TDateTime;
    FLastError: string;
    function RedactSecrets(const AText: string): string;
  public
    constructor Create(const AConfig: TSpeechBaiduConfig;
      const ATransport: ISpeechHttpTransport = nil);
    destructor Destroy; override;
    function ObtainToken(AForceRefresh: Boolean = False): string;
    procedure InvalidateToken;
    property Config: TSpeechBaiduConfig read FConfig;
    property Transport: ISpeechHttpTransport read FTransport;
    property LastError: string read FLastError;
  end;

function SpeechIsSuccessStatus(AStatusCode: Integer): Boolean;
function SpeechJsonString(AJson: TJSONObject; const AName, ADefault: string): string;
function SpeechJsonInt(AJson: TJSONObject; const AName: string; ADefault: Integer): Integer;
function SpeechParseJsonObject(const ABody: string; out AJson: TJSONObject): Boolean;

implementation

uses
  System.Classes,
  System.Net.HttpClient,
  System.NetEncoding;

function SpeechIsSuccessStatus(AStatusCode: Integer): Boolean;
begin
  Result := (AStatusCode >= 200) and (AStatusCode < 300);
end;

function SpeechJsonString(AJson: TJSONObject; const AName, ADefault: string): string;
var
  Value: TJSONValue;
begin
  Result := ADefault;
  if not Assigned(AJson) then
    Exit;
  Value := AJson.FindValue(AName);
  if Assigned(Value) and not (Value is TJSONNull) then
    Result := Value.Value;
end;

function SpeechJsonInt(AJson: TJSONObject; const AName: string;
  ADefault: Integer): Integer;
var
  Value: TJSONValue;
begin
  Result := ADefault;
  if not Assigned(AJson) then
    Exit;
  Value := AJson.FindValue(AName);
  if Value is TJSONNumber then
    Result := TJSONNumber(Value).AsInt
  else if Assigned(Value) and not (Value is TJSONNull) then
    Result := StrToIntDef(Value.Value, ADefault);
end;

function SpeechParseJsonObject(const ABody: string; out AJson: TJSONObject): Boolean;
var
  Value: TJSONValue;
begin
  AJson := nil;
  Value := TJSONObject.ParseJSONValue(ABody);
  if Value is TJSONObject then
  begin
    AJson := TJSONObject(Value);
    Exit(True);
  end;
  Value.Free;
  Result := False;
end;

function FirstEnvValue(const ANames: array of string): string;
var
  Name: string;
begin
  for Name in ANames do
  begin
    Result := Trim(GetEnvironmentVariable(Name));
    if Result <> '' then
      Exit;
  end;
  Result := '';
end;

function FindHeaderValue(const AHeaders: TNetHeaders; const AName: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(AHeaders) do
    if SameText(AHeaders[I].Name, AName) then
      Exit(AHeaders[I].Value);
end;

function ShouldDecodeAsText(const AContentType: string): Boolean;
var
  Lower: string;
begin
  Lower := LowerCase(Trim(AContentType));
  Result := (Lower = '') or (Pos('json', Lower) > 0) or (Pos('text/', Lower) = 1);
end;

{ TSpeechBaiduConfig }

class function TSpeechBaiduConfig.Create(const AApiKey, ASecretKey,
  ACuid: string; APid, ATimeoutMs: Integer): TSpeechBaiduConfig;
begin
  Result.ApiKey := Trim(AApiKey);
  Result.SecretKey := Trim(ASecretKey);
  Result.Cuid := ACuid;
  Result.Pid := APid;
  Result.TimeoutMs := ATimeoutMs;
end;

class function TSpeechBaiduConfig.FromEnvironment(const ACuid: string;
  APid, ATimeoutMs: Integer): TSpeechBaiduConfig;
begin
  Result := Create(
    FirstEnvValue(['DEEPBASE_BAIDU_API_KEY', 'BAIDU_SPEECH_API_KEY', 'DF_BAIDU_APIKEY']),
    FirstEnvValue(['DEEPBASE_BAIDU_SECRET_KEY', 'BAIDU_SPEECH_SECRET_KEY', 'DF_BAIDU_SECRET']),
    ACuid,
    APid,
    ATimeoutMs);
end;

function TSpeechBaiduConfig.HasCredentials: Boolean;
begin
  Result := (Trim(ApiKey) <> '') and (Trim(SecretKey) <> '');
end;

{ TSpeechHttpResponse }

class function TSpeechHttpResponse.Create(AStatusCode: Integer;
  const ABody, AStatusText: string): TSpeechHttpResponse;
begin
  Result.StatusCode := AStatusCode;
  Result.Body := ABody;
  Result.StatusText := AStatusText;
  Result.BodyBytes := TEncoding.UTF8.GetBytes(ABody);
  Result.ContentType := 'application/json';
end;

class function TSpeechHttpResponse.CreateBinary(AStatusCode: Integer;
  const ABytes: TBytes; const AContentType, AStatusText: string): TSpeechHttpResponse;
begin
  Result.StatusCode := AStatusCode;
  Result.StatusText := AStatusText;
  Result.BodyBytes := Copy(ABytes);
  Result.ContentType := AContentType;
  if ShouldDecodeAsText(AContentType) and (Length(ABytes) > 0) then
    Result.Body := TEncoding.UTF8.GetString(ABytes)
  else
    Result.Body := '';
end;

{ TSpeechHttpClientTransport }

constructor TSpeechHttpClientTransport.Create(ATimeoutMs: Integer);
var
  Client: THTTPClient;
begin
  inherited Create;
  if ATimeoutMs <= 0 then
    ATimeoutMs := 30000;
  Client := THTTPClient.Create;
  Client.ConnectionTimeout := ATimeoutMs;
  Client.ResponseTimeout := ATimeoutMs;
  FHttpClient := Client;
end;

destructor TSpeechHttpClientTransport.Destroy;
begin
  FHttpClient.Free;
  inherited;
end;

function TSpeechHttpClientTransport.Send(const AMethod, AUrl, ABody: string;
  const AHeaders: TNetHeaders): TSpeechHttpResponse;
var
  BodyStream: TStringStream;
  Client: THTTPClient;
  ContentType: string;
  RawBytes: TBytes;
  RespStream: TMemoryStream;
  Response: IHTTPResponse;
begin
  Client := THTTPClient(FHttpClient);
  BodyStream := nil;
  RespStream := TMemoryStream.Create;
  try
    ContentType := FindHeaderValue(AHeaders, 'Content-Type');
    if ContentType <> '' then
      Client.ContentType := ContentType
    else
      Client.ContentType := '';

    if SameText(AMethod, 'GET') then
      Response := Client.Get(AUrl, RespStream, AHeaders)
    else if SameText(AMethod, 'POST') then
    begin
      BodyStream := TStringStream.Create(ABody, TEncoding.UTF8);
      Response := Client.Post(AUrl, BodyStream, RespStream, AHeaders);
    end
    else
      raise EDeepBaseSpeechProviderError.Create('Unsupported HTTP method: ' + AMethod);

    if Assigned(Response) then
    begin
      if RespStream.Size > 0 then
      begin
        SetLength(RawBytes, RespStream.Size);
        RespStream.Position := 0;
        RespStream.ReadBuffer(RawBytes[0], RespStream.Size);
      end
      else
        RawBytes := nil;
      Result := TSpeechHttpResponse.CreateBinary(
        Response.StatusCode,
        RawBytes,
        Response.MimeType,
        UTF8ToString(RawByteString(Response.StatusText)));
    end
    else
      Result := TSpeechHttpResponse.Create(0, '', 'No response');
  finally
    RespStream.Free;
    BodyStream.Free;
  end;
end;

{ TSpeechUnifiedHttpTransport }

constructor TSpeechUnifiedHttpTransport.Create(
  const ATransport: IDeepBaseHttpTransport; ATimeoutMs: Integer);
begin
  inherited Create;
  if not Assigned(ATransport) then
    raise EDeepBaseSpeechProviderError.Create(
      'Speech unified transport requires IDeepBaseHttpTransport');
  if ATimeoutMs <= 0 then
    ATimeoutMs := 30000;
  FTransport := ATransport;
  FTimeoutMs := ATimeoutMs;
end;

function TSpeechUnifiedHttpTransport.Send(const AMethod, AUrl, ABody: string;
  const AHeaders: TNetHeaders): TSpeechHttpResponse;
var
  ContentType: string;
  Request: TDeepBaseHttpTransportRequest;
  Response: TDeepBaseHttpTransportResponse;
begin
  ContentType := FindHeaderValue(AHeaders, 'Content-Type');
  if ContentType = '' then
    ContentType := 'application/json';
  Request := TDeepBaseHttpTransportRequest.Create(
    DeepBaseHttpMethodFromString(AMethod), AUrl);
  Request.Body := ABody;
  Request.Headers := AHeaders;
  Request.ContentType := ContentType;
  Request.TimeoutMs := FTimeoutMs;

  Response := FTransport.Send(Request);
  Result := TSpeechHttpResponse.Create(Response.StatusCode, Response.Body,
    Response.StatusText);
end;

{ TBaiduSpeechTokenClient }

constructor TBaiduSpeechTokenClient.Create(const AConfig: TSpeechBaiduConfig;
  const ATransport: ISpeechHttpTransport);
begin
  inherited Create;
  FLock := TObject.Create;
  FConfig := AConfig;
  if FConfig.TimeoutMs <= 0 then
    FConfig.TimeoutMs := 30000;
  FAccessToken := '';
  FTokenExpireTime := 0;
  FLastError := '';
  FTransport := ATransport;
  if FTransport = nil then
    FTransport := TSpeechHttpClientTransport.Create(FConfig.TimeoutMs);
end;

destructor TBaiduSpeechTokenClient.Destroy;
begin
  FLock.Free;
  inherited;
end;

function TBaiduSpeechTokenClient.RedactSecrets(const AText: string): string;
begin
  Result := AText;
  if FConfig.ApiKey <> '' then
    Result := StringReplace(Result, FConfig.ApiKey, '[REDACTED]', [rfReplaceAll]);
  if FConfig.SecretKey <> '' then
    Result := StringReplace(Result, FConfig.SecretKey, '[REDACTED]', [rfReplaceAll]);
  if FAccessToken <> '' then
    Result := StringReplace(Result, FAccessToken, '[REDACTED]', [rfReplaceAll]);
end;

procedure TBaiduSpeechTokenClient.InvalidateToken;
begin
  TMonitor.Enter(FLock);
  try
    FAccessToken := '';
    FTokenExpireTime := 0;
  finally
    TMonitor.Exit(FLock);
  end;
end;

function TBaiduSpeechTokenClient.ObtainToken(AForceRefresh: Boolean): string;
var
  ErrorText: string;
  ExpiresIn: Integer;
  Json: TJSONObject;
  MarginSec: Integer;
  Response: TSpeechHttpResponse;
  Url: string;
begin
  TMonitor.Enter(FLock);
  try
    Result := '';
    FLastError := '';

    if not FConfig.HasCredentials then
    begin
      FLastError := 'Baidu speech api key or secret key is empty';
      Exit;
    end;

    if (not AForceRefresh) and (FAccessToken <> '') and (Now < FTokenExpireTime) then
      Exit(FAccessToken);

    Url := BaiduTokenUrl + '?grant_type=client_credentials' +
      '&client_id=' + TNetEncoding.URL.Encode(FConfig.ApiKey) +
      '&client_secret=' + TNetEncoding.URL.Encode(FConfig.SecretKey);

    try
      Response := FTransport.Send('GET', Url, '', nil);
    except
      on E: Exception do
      begin
        FLastError := RedactSecrets('Baidu speech token request failed: ' + E.Message);
        Exit;
      end;
    end;

    if not SpeechIsSuccessStatus(Response.StatusCode) then
    begin
      FLastError := RedactSecrets(Format('Baidu speech token HTTP %d %s',
        [Response.StatusCode, Response.StatusText]));
      Exit;
    end;

    if not SpeechParseJsonObject(Response.Body, Json) then
    begin
      FLastError := RedactSecrets('Baidu speech token returned invalid JSON: ' +
        Copy(Response.Body, 1, 200));
      Exit;
    end;

    try
      FAccessToken := SpeechJsonString(Json, 'access_token', '');
      if FAccessToken = '' then
      begin
        ErrorText := SpeechJsonString(Json, 'error_description', '');
        if ErrorText = '' then
          ErrorText := SpeechJsonString(Json, 'error', 'missing access_token');
        FLastError := RedactSecrets('Baidu speech token error: ' + ErrorText);
        Exit;
      end;

      ExpiresIn := SpeechJsonInt(Json, 'expires_in', 2592000);
      if ExpiresIn > 3600 then
        MarginSec := 3600
      else if ExpiresIn > 300 then
        MarginSec := 300
      else
        MarginSec := 0;
      FTokenExpireTime := Now + (ExpiresIn - MarginSec) / 86400.0;
      Result := FAccessToken;
    finally
      Json.Free;
    end;
  finally
    TMonitor.Exit(FLock);
  end;
end;

end.
