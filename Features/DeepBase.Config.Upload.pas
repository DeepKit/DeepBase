unit DeepBase.Config.Upload;

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.Net.URLClient,
  DeepBase.Net.Transport,
  DeepBase.Crypto.JCS;

type
  EConfigUploadError = class(Exception)
  private
    FStatusCode: Integer;
    FResponseBody: string;
  public
    constructor Create(AStatusCode: Integer; const AMessage,
      AResponseBody: string);
    property StatusCode: Integer read FStatusCode;
    property ResponseBody: string read FResponseBody;
  end;

  TConfigUploadResult = record
    StatusCode: Integer;
    ResponseBody: string;
    ProviderId: Int64;
    ProviderKey: string;
    Version: string;
    WasPublished: Boolean;
    Idempotent: Boolean;
    IdempotencyKey: string;
    ConfigSha256: string;
    ExistingSha256: string;
    Attempts: Integer;
    function IsSuccess: Boolean;
  end;

  TConfigUploadSleepProc = reference to procedure(AMilliseconds: Cardinal);

  TConfigUploader = class
  private
    FBaseUrl: string;
    FApiKey: string;
    FTimeoutMs: Integer;
    FMaxRetries: Integer;
    FTransport: IDeepBaseHttpTransport;
    FSleepProc: TConfigUploadSleepProc;
    function BuildUrl: string;
    function NewIdempotencyKey: string;
    function BuildRequestBody(const AProviderKey, AVersion,
      ACanonicalConfig, AConfigSha256, ANote: string;
      APublish: Boolean): string;
    procedure ParseResponse(var AResult: TConfigUploadResult);
    function RetryDelayMs(AAttempt: Integer;
      const AResponse: TDeepBaseHttpTransportResponse): Cardinal;
  public
    constructor Create(const ABaseUrl, AApiKey: string;
      const ATransport: IDeepBaseHttpTransport = nil);
    class function CreateFromEnvironment(const ABaseUrl: string;
      const AEnvironmentName: string = 'DK_PUBLISH_KEY';
      const ATransport: IDeepBaseHttpTransport = nil): TConfigUploader; static;
    function Upload(const AProviderKey, AVersion: string;
      AConfigJson: TJSONObject; const ANote: string; APublish: Boolean;
      out AResponse: string): Boolean; overload;
    function Upload(const AProviderKey, AVersion: string;
      AConfigJson: TJSONObject; const ANote: string; APublish: Boolean;
      out AResult: TConfigUploadResult;
      const AIdempotencyKey: string = ''): Boolean; overload;
    property TimeoutMs: Integer read FTimeoutMs write FTimeoutMs;
    property MaxRetries: Integer read FMaxRetries write FMaxRetries;
    property SleepProc: TConfigUploadSleepProc read FSleepProc write FSleepProc;
  end;

  { RFC 8785 JCS 规范化器的真相源在 Core\DeepBase.Crypto.JCS.pas。
    本单元不再声明第二套 TJsonCanonicalizer —— 直接 uses 引用，
    不留兼容层、不留双写。 }

implementation

uses
  DeepBase.Crypto.Hash;

const
  SConfigUploadPath = '/dk/providers/configs';
  SJsonContentType = 'application/json';
  CMaxConfigBytes = 512 * 1024;

function HeaderValue(const AHeaders: TNetHeaders; const AName: string): string;
var
  Header: TNameValuePair;
begin
  Result := '';
  for Header in AHeaders do
    if SameText(Header.Name, AName) then
      Exit(Header.Value);
end;

procedure AddHeader(var AHeaders: TNetHeaders; const AName, AValue: string);
var
  Index: Integer;
begin
  if AValue = '' then
    Exit;
  Index := Length(AHeaders);
  SetLength(AHeaders, Index + 1);
  AHeaders[Index] := TNameValuePair.Create(AName, AValue);
end;

{ EConfigUploadError }

constructor EConfigUploadError.Create(AStatusCode: Integer;
  const AMessage, AResponseBody: string);
begin
  inherited Create(AMessage);
  FStatusCode := AStatusCode;
  FResponseBody := AResponseBody;
end;

{ TConfigUploadResult }

function TConfigUploadResult.IsSuccess: Boolean;
begin
  Result := (StatusCode >= 200) and (StatusCode < 300);
end;

{ TConfigUploader }

constructor TConfigUploader.Create(const ABaseUrl, AApiKey: string;
  const ATransport: IDeepBaseHttpTransport);
begin
  inherited Create;
  FBaseUrl := ABaseUrl.TrimRight(['/']);
  FApiKey := AApiKey.Trim;
  if FBaseUrl = '' then
    raise EArgumentException.Create('Config uploader base URL is required');
  if not FBaseUrl.StartsWith('https://', True) and
     not FBaseUrl.StartsWith('http://localhost', True) and
     not FBaseUrl.StartsWith('http://127.0.0.1', True) then
    raise EArgumentException.Create('Config uploader requires HTTPS (except localhost tests)');
  if FApiKey = '' then
    raise EArgumentException.Create('Config uploader API key is required');
  FTimeoutMs := 30000;
  FMaxRetries := 3;
  if ATransport <> nil then
    FTransport := ATransport
  else
    FTransport := TDeepBaseSystemNetTransport.Create;
  FSleepProc :=
    procedure(AMilliseconds: Cardinal)
    begin
      TThread.Sleep(AMilliseconds);
    end;
end;

class function TConfigUploader.CreateFromEnvironment(const ABaseUrl,
  AEnvironmentName: string; const ATransport: IDeepBaseHttpTransport): TConfigUploader;
var
  ApiKey: string;
begin
  ApiKey := GetEnvironmentVariable(AEnvironmentName);
  if ApiKey.Trim = '' then
    raise EConfigUploadError.Create(0,
      Format('Required environment variable %s is empty', [AEnvironmentName]), '');
  Result := TConfigUploader.Create(ABaseUrl, ApiKey, ATransport);
end;

function TConfigUploader.BuildUrl: string;
begin
  Result := FBaseUrl + SConfigUploadPath;
end;

function TConfigUploader.NewIdempotencyKey: string;
var
  Guid: TGUID;
begin
  if CreateGUID(Guid) <> S_OK then
    raise EConfigUploadError.Create(0, 'Failed to generate Idempotency-Key', '');
  Result := GUIDToString(Guid).Trim(['{', '}']).ToLower;
end;

function TConfigUploader.BuildRequestBody(const AProviderKey, AVersion,
  ACanonicalConfig, AConfigSha256, ANote: string; APublish: Boolean): string;
begin
  Result := '{' +
    '"provider_key":' + JsonString(AProviderKey) + ',' +
    '"version":' + JsonString(AVersion) + ',' +
    '"config_json":' + ACanonicalConfig + ',' +
    '"sha256":' + JsonString(AConfigSha256) + ',' +
    '"note":' + JsonString(ANote) + ',' +
    '"publish":' + LowerCase(BoolToStr(APublish, True)) + '}';
end;

procedure TConfigUploader.ParseResponse(var AResult: TConfigUploadResult);
var
  Value: TJSONValue;
  Obj: TJSONObject;
begin
  if AResult.ResponseBody.Trim = '' then Exit;
  Value := TJSONObject.ParseJSONValue(AResult.ResponseBody);
  try
    if not (Value is TJSONObject) then Exit;
    Obj := TJSONObject(Value);
    if Obj.Values['id'] is TJSONNumber then
      AResult.ProviderId := TJSONNumber(Obj.Values['id']).AsInt64;
    if Obj.Values['provider_key'] <> nil then
      AResult.ProviderKey := Obj.Values['provider_key'].Value;
    if Obj.Values['version'] <> nil then
      AResult.Version := Obj.Values['version'].Value;
    if Obj.Values['published'] is TJSONBool then
      AResult.WasPublished := TJSONBool(Obj.Values['published']).AsBoolean;
    if Obj.Values['idempotent'] is TJSONBool then
      AResult.Idempotent := TJSONBool(Obj.Values['idempotent']).AsBoolean;
    if Obj.Values['existing_sha256'] <> nil then
      AResult.ExistingSha256 := Obj.Values['existing_sha256'].Value;
  finally
    Value.Free;
  end;
end;

function TConfigUploader.RetryDelayMs(AAttempt: Integer;
  const AResponse: TDeepBaseHttpTransportResponse): Cardinal;
var
  RetryAfter: string;
  Seconds: Integer;
begin
  RetryAfter := HeaderValue(AResponse.Headers, 'Retry-After');
  if TryStrToInt(RetryAfter, Seconds) and (Seconds >= 0) then
    Exit(Cardinal(Seconds) * 1000);
  Result := Cardinal(1 shl AAttempt) * 2000;
end;

function TConfigUploader.Upload(const AProviderKey, AVersion: string;
  AConfigJson: TJSONObject; const ANote: string; APublish: Boolean;
  out AResponse: string): Boolean;
var
  UploadResult: TConfigUploadResult;
begin
  Result := Upload(AProviderKey, AVersion, AConfigJson, ANote, APublish,
    UploadResult);
  AResponse := UploadResult.ResponseBody;
end;

function TConfigUploader.Upload(const AProviderKey, AVersion: string;
  AConfigJson: TJSONObject; const ANote: string; APublish: Boolean;
  out AResult: TConfigUploadResult; const AIdempotencyKey: string): Boolean;
var
  Canonical, Body, Key: string;
  Request: TDeepBaseHttpTransportRequest;
  Response: TDeepBaseHttpTransportResponse;
  Attempt: Integer;
begin
  AResult := Default(TConfigUploadResult);
  if AProviderKey.Trim = '' then
    raise EArgumentException.Create('provider_key is required');
  if AVersion.Trim = '' then
    raise EArgumentException.Create('version is required');
  if AConfigJson = nil then
    raise EArgumentNilException.Create('config_json is required');

  Canonical := TJsonCanonicalizer.Canonicalize(AConfigJson);
  if Length(TEncoding.UTF8.GetBytes(Canonical)) > CMaxConfigBytes then
    raise EConfigUploadError.Create(413, 'config_json exceeds 512KB', '');
  AResult.ConfigSha256 := THashUtils.SHA256(Canonical);
  Key := AIdempotencyKey.Trim;
  if Key = '' then Key := NewIdempotencyKey;
  AResult.IdempotencyKey := Key;
  Body := BuildRequestBody(AProviderKey, AVersion, Canonical,
    AResult.ConfigSha256, ANote, APublish);

  for Attempt := 0 to FMaxRetries do
  begin
    AResult.Attempts := Attempt + 1;
    Request := TDeepBaseHttpTransportRequest.Create(dbhmPost, BuildUrl);
    Request.Body := Body;
    Request.BodyBytes := TEncoding.UTF8.GetBytes(Body);
    Request.ContentType := SJsonContentType;
    Request.TimeoutMs := FTimeoutMs;
    AddHeader(Request.Headers, 'Authorization', 'Bearer ' + FApiKey);
    AddHeader(Request.Headers, 'Idempotency-Key', Key);
    AddHeader(Request.Headers, 'Content-Type', SJsonContentType);
    try
      Response := FTransport.Send(Request);
    except
      on E: EDeepBaseNetTransportError do
      begin
        if Attempt >= FMaxRetries then
          raise EConfigUploadError.Create(0,
            Format('Config upload failed after %d attempts: %s',
              [Attempt + 1, E.Message]), '');
        FSleepProc(RetryDelayMs(Attempt, Default(TDeepBaseHttpTransportResponse)));
        Continue;
      end;
    end;

    AResult.StatusCode := Response.StatusCode;
    AResult.ResponseBody := Response.Body;
    ParseResponse(AResult);
    if AResult.IsSuccess then Exit(True);

    if ((Response.StatusCode = 429) or (Response.StatusCode >= 500)) and
       (Attempt < FMaxRetries) then
    begin
      FSleepProc(RetryDelayMs(Attempt, Response));
      Continue;
    end;

    if Response.StatusCode = 409 then
      raise EConfigUploadError.Create(409,
        Format('Config version conflict (existing_sha256=%s)',
          [AResult.ExistingSha256]), Response.Body);
    raise EConfigUploadError.Create(Response.StatusCode,
      Format('Config upload rejected with HTTP %d', [Response.StatusCode]),
      Response.Body);
  end;
  Result := False;
end;

end.
















