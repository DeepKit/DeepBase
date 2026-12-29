{ ============================================================================
  DeepBase.Commerce.FoundationClient - Unified Passport, Cashier & Recovery Client

  Gate 0:
  1. 复用检查：现有最近邻是 Features/DeepBase.Commerce.SafeClient.pas（旧版单商品
     下单客户端，不含通行证绑定、跨产品去重老客折扣、只读轮询秒开及 A 档免短信找回）。
  2. 不复用理由：本单元面向 /dk/foundation/* 契约，支持离线可替换 Transport 注入
     与 portable.flag 无注册表隔离存储，且严格区分 A 档仅授权恢复与通行证会话。
  3. 落位：DeepBase/Features/DeepBase.Commerce.FoundationClient.pas（登记入 DeepBaseCommerce.dpk）。
  ============================================================================ }

unit DeepBase.Commerce.FoundationClient;

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.NetEncoding,
  DeepBase.Portable;

type
  TFoundationHttpResult = record
    StatusCode: Integer;
    Body: string;
    ErrorMessage: string;
    RetryAfterSec: Integer;
  end;

  IFoundationHttpTransport = interface
    ['{C85D9031-7A2E-4D1F-9B64-2E8C0117A4F2}']
    function Execute(const AMethod, AUrl, ABearerToken, ABodyJson: string;
      const AIdempotencyKey: string = ''): TFoundationHttpResult;
  end;

  TPassportSession = record
    UserId: string;
    AccessToken: string;
    PriorOwnedApps: Integer;
    DiscountBadge: string;
    VaultKeyNote: string;
    IsValid: Boolean;
  end;

  TCashierQuoteInfo = record
    AmountMinor: Int64;
    ListAmountMinor: Int64;
    DiscountMinor: Int64;
    PriorOwnedApps: Integer;
    DiscountBadge: string;
    FreeTierHonestyNote: string;
    Ok: Boolean;
    ErrorMessage: string;
  end;

  TCashierCheckoutInfo = record
    OrderId: string;
    OutTradeNo: string;
    Provider: string;
    AmountMinor: Int64;
    DiscountBadge: string;
    QrCodeData: string;
    PayUrl: string;
    RetryAfterSec: Integer;
    Ok: Boolean;
    ErrorMessage: string;
  end;

  TCashierPollInfo = record
    Status: string; // pending / paid / refunded / closed
    OfflineCode: string;
    PaidAt: string;
    Message: string;
    RetryAfterSec: Integer;
    Ok: Boolean;
    ErrorMessage: string;
  end;

  TTierARecoverInfo = record
    Mode: string; // tier_a_license_only
    AppId: string;
    OrderId: string;
    ValidUntil: string;
    OfflineCode: string;
    Notice: string;
    ThrottledRetrySec: Integer;
    Ok: Boolean;
    ErrorMessage: string;
  end;

  TFoundationCommerceClient = class
  private
    FBaseUrl: string;
    FTransport: IFoundationHttpTransport;
    function FullUrl(const APath: string): string;
    function DoJson(const AMethod, APath, ABearer, ABodyJson, AIdemKey: string): TFoundationHttpResult;
  public
    constructor Create(const ABaseUrl: string; ATransport: IFoundationHttpTransport = nil);

    function BindOrLoginPassport(const APhone, APin4, ADeviceId: string;
      out ASession: TPassportSession; out AErrorMsg: string): Boolean;
    function QuoteCart(const ABearerToken, AAppId, AProductId: string): TCashierQuoteInfo;
    function Checkout(const ABearerToken, AProvider, AAppId, AProductId,
      AIdempotencyKey: string): TCashierCheckoutInfo;
    { Strictly read-only local server poll; never triggers duplicate outbound payment. }
    function PollOrderReadOnly(const ABearerToken, AOrderId, ADeviceId,
      ADeviceFingerprint: string): TCashierPollInfo;
    { Tier A SMS-free recovery: ONLY returns seat-bounded DK1. offline license code. }
    function RecoverLicenseTierA(const APhone, ATradeNoTail4: string;
      AAmountMinor: Int64; const AAppId, ADeviceId, ADeviceFingerprint: string): TTierARecoverInfo;

    { Plain-Chinese license persistence respecting portable.flag (zero HKCU writes). }
    class function SaveOfflineCodeLocal(const AAppId, ACode: string): Boolean; static;
    class function LoadOfflineCodeLocal(const AAppId: string): string; static;
    class function ValidateOfflineCodeEnvelopeSyntax(const ACode: string;
      out AAppId, AExpiresAt, AErrorMsg: string): Boolean; static;
    class function IsGraceExpiredReadOnly(const AExpiresIso: string;
      ANowUtc: TDateTime): Boolean; static;
    class function PlainChinesePaybackLine(AAmountMinor: Int64;
      ASavedHoursPerMonth: Double = 3.0): string; static;
    class function GentleBackoffMs(APollAttempt: Integer): Integer; static;
    class function PlainChineseLoyaltyBadge(APriorOwnedApps: Integer): string; static;
  end;

implementation

uses
  System.StrUtils,
  System.IOUtils,
  System.DateUtils,
  System.Math,
  System.Net.HttpClient,
  System.Net.URLClient;

type
  TDefaultFoundationHttpTransport = class(TInterfacedObject, IFoundationHttpTransport)
  public
    function Execute(const AMethod, AUrl, ABearerToken, ABodyJson: string;
      const AIdempotencyKey: string): TFoundationHttpResult;
  end;

function TDefaultFoundationHttpTransport.Execute(const AMethod, AUrl, ABearerToken,
  ABodyJson, AIdempotencyKey: string): TFoundationHttpResult;
var
  Client: THTTPClient;
  Resp: IHTTPResponse;
  Headers: TNetHeaders;
  BodyStream: TStringStream;
  RetryStr: string;
begin
  Result := Default(TFoundationHttpResult);
  Client := THTTPClient.Create;
  BodyStream := nil;
  try
    Client.ConnectionTimeout := 8000;
    Client.ResponseTimeout := 12000;
    SetLength(Headers, 0);
    Headers := Headers + [TNameValuePair.Create('Accept', 'application/json')];
    if ABearerToken <> '' then
      Headers := Headers + [TNameValuePair.Create('Authorization', 'Bearer ' + ABearerToken)];
    if AIdempotencyKey <> '' then
      Headers := Headers + [TNameValuePair.Create('Idempotency-Key', AIdempotencyKey)];
    if SameText(AMethod, 'POST') then
    begin
      Headers := Headers + [TNameValuePair.Create('Content-Type', 'application/json; charset=utf-8')];
      BodyStream := TStringStream.Create(ABodyJson, TEncoding.UTF8);
      Resp := Client.Post(AUrl, BodyStream, nil, Headers);
    end
    else
      Resp := Client.Get(AUrl, nil, Headers);
    if Resp = nil then
    begin
      Result.ErrorMessage := '网络连接失败，请稍后重试';
      Exit;
    end;
    Result.StatusCode := Resp.StatusCode;
    Result.Body := Resp.ContentAsString(TEncoding.UTF8);
    RetryStr := Trim(Resp.HeaderValue['Retry-After']);
    if RetryStr <> '' then
      Result.RetryAfterSec := StrToIntDef(RetryStr, 0);
  except
    on E: Exception do
      Result.ErrorMessage := E.Message;
  end;
  BodyStream.Free;
  Client.Free;
end;

function ExtractJsonDetail(const AJson, AFallback: string): string;
var
  V: TJSONValue;
begin
  Result := AFallback;
  if Trim(AJson) = '' then Exit;
  V := TJSONObject.ParseJSONValue(AJson);
  try
    if (V is TJSONObject) and TJSONObject(V).TryGetValue<string>('detail', Result) then
      Exit;
  finally
    V.Free;
  end;
end;

function Base64UrlDecodeBytes(const S: string): TBytes;
var
  Padded: string;
begin
  Padded := StringReplace(StringReplace(S, '-', '+', [rfReplaceAll]), '_', '/', [rfReplaceAll]);
  while (Length(Padded) mod 4) <> 0 do
    Padded := Padded + '=';
  Result := TNetEncoding.Base64.DecodeStringToBytes(Padded);
end;

{ TFoundationCommerceClient }

constructor TFoundationCommerceClient.Create(const ABaseUrl: string;
  ATransport: IFoundationHttpTransport);
begin
  inherited Create;
  FBaseUrl := Trim(ABaseUrl);
  while FBaseUrl.EndsWith('/') do
    Delete(FBaseUrl, Length(FBaseUrl), 1);
  if ATransport <> nil then
    FTransport := ATransport
  else
    FTransport := TDefaultFoundationHttpTransport.Create;
end;

function TFoundationCommerceClient.FullUrl(const APath: string): string;
begin
  Result := FBaseUrl + APath;
end;

function TFoundationCommerceClient.DoJson(const AMethod, APath, ABearer,
  ABodyJson, AIdemKey: string): TFoundationHttpResult;
begin
  Result := FTransport.Execute(AMethod, FullUrl(APath), ABearer, ABodyJson, AIdemKey);
end;

function TFoundationCommerceClient.BindOrLoginPassport(const APhone, APin4,
  ADeviceId: string; out ASession: TPassportSession; out AErrorMsg: string): Boolean;
var
  Req, RespObj: TJSONObject;
  Res: TFoundationHttpResult;
  V: TJSONValue;
begin
  Result := False;
  ASession := Default(TPassportSession);
  AErrorMsg := '';
  Req := TJSONObject.Create;
  try
    Req.AddPair('phone', Trim(APhone));
    Req.AddPair('pin4', Trim(APin4));
    Req.AddPair('device_id', Trim(ADeviceId));
    Res := DoJson('POST', '/dk/foundation/passport/bind-or-login', '', Req.ToJSON, '');
  finally
    Req.Free;
  end;
  if Res.StatusCode <> 200 then
  begin
    AErrorMsg := ExtractJsonDetail(Res.Body, IfThen(Res.ErrorMessage <> '', Res.ErrorMessage, '登录失败'));
    Exit;
  end;
  V := TJSONObject.ParseJSONValue(Res.Body);
  try
    if not (V is TJSONObject) then Exit;
    RespObj := TJSONObject(V);
    RespObj.TryGetValue<string>('user_id', ASession.UserId);
    RespObj.TryGetValue<string>('access_token', ASession.AccessToken);
    RespObj.TryGetValue<Integer>('prior_owned_apps_count', ASession.PriorOwnedApps);
    RespObj.TryGetValue<string>('discount_badge', ASession.DiscountBadge);
    RespObj.TryGetValue<string>('vault_key_note', ASession.VaultKeyNote);
    ASession.IsValid := (ASession.UserId <> '') and (ASession.AccessToken <> '');
    Result := ASession.IsValid;
  finally
    V.Free;
  end;
end;

function TFoundationCommerceClient.QuoteCart(const ABearerToken, AAppId,
  AProductId: string): TCashierQuoteInfo;
var
  Req, Item, RespObj: TJSONObject;
  Arr: TJSONArray;
  Res: TFoundationHttpResult;
  V: TJSONValue;
begin
  Result := Default(TCashierQuoteInfo);
  Req := TJSONObject.Create;
  try
    Arr := TJSONArray.Create;
    Item := TJSONObject.Create;
    Item.AddPair('app_id', AAppId);
    Item.AddPair('product_id', AProductId);
    Arr.AddElement(Item);
    Req.AddPair('items', Arr);
    Res := DoJson('POST', '/dk/foundation/cashier/quote', ABearerToken, Req.ToJSON, '');
  finally
    Req.Free;
  end;
  if Res.StatusCode <> 200 then
  begin
    Result.ErrorMessage := ExtractJsonDetail(Res.Body, Res.ErrorMessage);
    Exit;
  end;
  V := TJSONObject.ParseJSONValue(Res.Body);
  try
    if not (V is TJSONObject) then Exit;
    RespObj := TJSONObject(V);
    RespObj.TryGetValue<Int64>('amount_minor', Result.AmountMinor);
    RespObj.TryGetValue<Int64>('list_amount_minor', Result.ListAmountMinor);
    RespObj.TryGetValue<Int64>('discount_minor', Result.DiscountMinor);
    RespObj.TryGetValue<Integer>('prior_owned_apps_count', Result.PriorOwnedApps);
    RespObj.TryGetValue<string>('discount_badge', Result.DiscountBadge);
    RespObj.TryGetValue<string>('free_tier_honesty_note', Result.FreeTierHonestyNote);
    Result.Ok := True;
  finally
    V.Free;
  end;
end;

function TFoundationCommerceClient.Checkout(const ABearerToken, AProvider, AAppId,
  AProductId, AIdempotencyKey: string): TCashierCheckoutInfo;
var
  Req, Item, RespObj: TJSONObject;
  Arr: TJSONArray;
  Res: TFoundationHttpResult;
  V: TJSONValue;
begin
  Result := Default(TCashierCheckoutInfo);
  Req := TJSONObject.Create;
  try
    Req.AddPair('provider', AProvider);
    Req.AddPair('channel', 'native');
    Arr := TJSONArray.Create;
    Item := TJSONObject.Create;
    Item.AddPair('app_id', AAppId);
    Item.AddPair('product_id', AProductId);
    Arr.AddElement(Item);
    Req.AddPair('items', Arr);
    Res := DoJson('POST', '/dk/foundation/cashier/checkout', ABearerToken, Req.ToJSON, AIdempotencyKey);
  finally
    Req.Free;
  end;
  if Res.StatusCode <> 200 then
  begin
    Result.ErrorMessage := ExtractJsonDetail(Res.Body, Res.ErrorMessage);
    Exit;
  end;
  V := TJSONObject.ParseJSONValue(Res.Body);
  try
    if not (V is TJSONObject) then Exit;
    RespObj := TJSONObject(V);
    RespObj.TryGetValue<string>('order_id', Result.OrderId);
    RespObj.TryGetValue<string>('out_trade_no', Result.OutTradeNo);
    RespObj.TryGetValue<string>('provider', Result.Provider);
    RespObj.TryGetValue<Int64>('amount_minor', Result.AmountMinor);
    RespObj.TryGetValue<string>('discount_badge', Result.DiscountBadge);
    RespObj.TryGetValue<string>('qr_code_data', Result.QrCodeData);
    RespObj.TryGetValue<string>('pay_url', Result.PayUrl);
    RespObj.TryGetValue<Integer>('retry_after_s', Result.RetryAfterSec);
    Result.Ok := Result.OrderId <> '';
  finally
    V.Free;
  end;
end;

function TFoundationCommerceClient.PollOrderReadOnly(const ABearerToken, AOrderId,
  ADeviceId, ADeviceFingerprint: string): TCashierPollInfo;
var
  Path: string;
  Res: TFoundationHttpResult;
  V: TJSONValue;
  Obj: TJSONObject;
begin
  Result := Default(TCashierPollInfo);
  Path := Format('/dk/foundation/cashier/orders/%s/poll?device_id=%s&device_fingerprint=%s',
    [TNetEncoding.URL.Encode(AOrderId), TNetEncoding.URL.Encode(ADeviceId),
     TNetEncoding.URL.Encode(ADeviceFingerprint)]);
  Res := DoJson('GET', Path, ABearerToken, '', '');
  if Res.StatusCode <> 200 then
  begin
    Result.ErrorMessage := ExtractJsonDetail(Res.Body, Res.ErrorMessage);
    Exit;
  end;
  V := TJSONObject.ParseJSONValue(Res.Body);
  try
    if not (V is TJSONObject) then Exit;
    Obj := TJSONObject(V);
    Obj.TryGetValue<string>('status', Result.Status);
    Obj.TryGetValue<string>('code', Result.OfflineCode);
    Obj.TryGetValue<string>('paid_at', Result.PaidAt);
    Obj.TryGetValue<string>('message', Result.Message);
    Obj.TryGetValue<Integer>('retry_after_s', Result.RetryAfterSec);
    Result.Ok := True;
  finally
    V.Free;
  end;
end;

function TFoundationCommerceClient.RecoverLicenseTierA(const APhone,
  ATradeNoTail4: string; AAmountMinor: Int64; const AAppId, ADeviceId,
  ADeviceFingerprint: string): TTierARecoverInfo;
var
  Req, Obj: TJSONObject;
  Res: TFoundationHttpResult;
  V: TJSONValue;
begin
  Result := Default(TTierARecoverInfo);
  Req := TJSONObject.Create;
  try
    Req.AddPair('phone', Trim(APhone));
    Req.AddPair('trade_no_tail4', Trim(ATradeNoTail4));
    Req.AddPair('amount_minor', TJSONNumber.Create(AAmountMinor));
    Req.AddPair('app_id', LowerCase(Trim(AAppId)));
    Req.AddPair('device_id', ADeviceId);
    Req.AddPair('device_fingerprint', ADeviceFingerprint);
    Res := DoJson('POST', '/dk/foundation/licenses/recover', '', Req.ToJSON, '');
  finally
    Req.Free;
  end;
  if Res.StatusCode <> 200 then
  begin
    Result.ThrottledRetrySec := Res.RetryAfterSec;
    Result.ErrorMessage := ExtractJsonDetail(Res.Body, Res.ErrorMessage);
    Exit;
  end;
  V := TJSONObject.ParseJSONValue(Res.Body);
  try
    if not (V is TJSONObject) then Exit;
    Obj := TJSONObject(V);
    // Strict Tier-A isolation: client intentionally ignores any token field if ever sent.
    Obj.TryGetValue<string>('mode', Result.Mode);
    Obj.TryGetValue<string>('app_id', Result.AppId);
    Obj.TryGetValue<string>('order_id', Result.OrderId);
    Obj.TryGetValue<string>('valid_until', Result.ValidUntil);
    Obj.TryGetValue<string>('code', Result.OfflineCode);
    Obj.TryGetValue<string>('notice', Result.Notice);
    Result.Ok := (Result.Mode = 'tier_a_license_only') and Result.OfflineCode.StartsWith('DK1.');
  finally
    V.Free;
  end;
end;

class function TFoundationCommerceClient.SaveOfflineCodeLocal(const AAppId,
  ACode: string): Boolean;
var
  Path: string;
begin
  Path := TPath.Combine(ResolveDeepKitAppDataDir(AAppId), 'license_dk1.txt');
  try
    TFile.WriteAllText(Path, Trim(ACode), TEncoding.UTF8);
    Result := True;
  except
    Result := False;
  end;
end;

class function TFoundationCommerceClient.LoadOfflineCodeLocal(const AAppId: string): string;
var
  Path: string;
begin
  Result := '';
  Path := TPath.Combine(ResolveDeepKitAppDataDir(AAppId), 'license_dk1.txt');
  if TFile.Exists(Path) then
    Result := Trim(TFile.ReadAllText(Path, TEncoding.UTF8));
end;

class function TFoundationCommerceClient.ValidateOfflineCodeEnvelopeSyntax(
  const ACode: string; out AAppId, AExpiresAt, AErrorMsg: string): Boolean;
var
  Clean, JsonText: string;
  Raw: TBytes;
  V: TJSONValue;
  Obj: TJSONObject;
begin
  Result := False;
  AAppId := '';
  AExpiresAt := '';
  AErrorMsg := '';
  Clean := Trim(ACode);
  if not Clean.StartsWith('DK1.') then
  begin
    AErrorMsg := '离线授权码必须以 DK1. 开头';
    Exit;
  end;
  try
    Raw := Base64UrlDecodeBytes(Copy(Clean, 5, MaxInt));
    JsonText := TEncoding.UTF8.GetString(Raw);
  except
    AErrorMsg := '离线授权码格式损坏，请重新完整粘贴';
    Exit;
  end;
  V := TJSONObject.ParseJSONValue(JsonText);
  try
    if not (V is TJSONObject) then
    begin
      AErrorMsg := '离线授权码内容无效';
      Exit;
    end;
    Obj := TJSONObject(V);
    Obj.TryGetValue<string>('app_id', AAppId);
    Obj.TryGetValue<string>('expires_at', AExpiresAt);
    if (AAppId = '') or (AExpiresAt = '') or
       (Obj.GetValue('signature') = nil) or (Obj.GetValue('payload') = nil) then
    begin
      AErrorMsg := '离线授权码缺少关键签名字段';
      Exit;
    end;
    Result := True;
  finally
    V.Free;
  end;
end;

class function TFoundationCommerceClient.IsGraceExpiredReadOnly(
  const AExpiresIso: string; ANowUtc: TDateTime): Boolean;
var
  Exp: TDateTime;
begin
  Result := False;
  if Trim(AExpiresIso) = '' then Exit;
  try
    Exp := ISO8601ToDate(AExpiresIso, True);
    Result := Exp < ANowUtc;
  except
    Result := False;
  end;
end;

class function TFoundationCommerceClient.PlainChinesePaybackLine(
  AAmountMinor: Int64; ASavedHoursPerMonth: Double): string;
var
  Yuan: Double;
begin
  Yuan := AAmountMinor / 100.0;
  Result := Format('实付 %.2f 元（约少买两杯咖啡），每月大约省下 %.1f 小时重复手工活',
    [Yuan, ASavedHoursPerMonth]);
end;

class function TFoundationCommerceClient.GentleBackoffMs(APollAttempt: Integer): Integer;
begin
  if APollAttempt <= 1 then Result := 2000
  else if APollAttempt <= 3 then Result := 3000
  else Result := 5000;
end;

class function TFoundationCommerceClient.PlainChineseLoyaltyBadge(
  APriorOwnedApps: Integer): string;
var
  NextIdx: Integer;
begin
  NextIdx := APriorOwnedApps + 1;
  if NextIdx <= 1 then Result := '首款原价'
  else if NextIdx = 2 then Result := '老客第 2 款 7 折'
  else if NextIdx = 3 then Result := '老客第 3 款 6 折'
  else if NextIdx = 4 then Result := '老客第 4 款 5 折'
  else Result := '老客第 5 款起 4 折封顶';
end;

end.
