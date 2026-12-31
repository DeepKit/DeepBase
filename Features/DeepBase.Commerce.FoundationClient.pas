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

  TCashierCartItem = record
    AppId: string;
    ProductId: string;
    class function Create(const AAppId, AProductId: string): TCashierCartItem; static;
  end;

  TCashierCatalogSku = record
    AppId: string;
    ProductId: string;
    Name: string;
    Description: string;
    PerksNote: string;
    SectionKind: string; // base / plugin / cloud
    AmountMinor: Int64;
    DurationDays: Integer;
    Recommended: Boolean;
    RequiresMinBundle: Boolean;
    AllowedHosts: TArray<string>;
    class function Create(const AAppId, AProductId, AName, ADescription, APerksNote,
      ASectionKind: string; AAmountMinor: Int64; ADurationDays: Integer = 0;
      ARecommended: Boolean = False; ARequiresMinBundle: Boolean = False): TCashierCatalogSku; static;
  end;

  TCashierTicketWallet = record
    Supported: Boolean;
    CanRedeemNow: Boolean;
    PoolName: string;
    PoolLabel: string;
    CampaignDayHint: string;
    GiftDays: Integer;
    PurchasedDays: Integer;
    TotalDays: Integer;
    AvailableCards: Integer;
  end;

  TCashierHostCatalog = record
    HostAppId: string;
    DiscountBadge: string;
    ExpiryHonestyPromise: string;
    FreeTierHonestyNote: string;
    WebStorefrontHint: string;
    SeatUpgradeHint: string;
    ErrorMessage: string;
    CashierEnabled: Boolean;
    FreeForever: Boolean;
    IsOfflineFallback: Boolean;
    Ok: Boolean;
    PriorOwnedApps: Integer;
    MaturedPoolApps: Integer;
    MinCheckoutMinor: Integer;
    ManualInvoiceMinMinor: Integer;
    BasePlans: TArray<TCashierCatalogSku>;
    PluginsAndTemplates: TArray<TCashierCatalogSku>;
    CloudSyncPlans: TArray<TCashierCatalogSku>;
    TicketWallet: TCashierTicketWallet;
  end;

  TCashierMultiQuoteInfo = record
    AmountMinor: Int64;
    ListAmountMinor: Int64;
    DiscountMinor: Int64;
    ShortfallMinor: Int64;
    ReverseOrderTopupMinor: Int64;
    PriorOwnedApps: Integer;
    BelowMinCheckout: Boolean;
    ManualInvoiceEligible: Boolean;
    Ok: Boolean;
    DiscountBadge: string;
    FreeTierHonestyNote: string;
    MinCheckoutHint: string;
    TwoChoiceNote: string;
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
    AppId: string;
    OfflineCode: string;
    PaidAt: string;
    Message: string;
    RetryAfterSec: Integer;
    Ok: Boolean;
    ErrorMessage: string;
  end;

  TTicketRedeemInfo = record
    PoolName: string;
    AppId: string;
    OfflineCode: string;
    Message: string;
    ErrorMessage: string;
    RemainingTotalDays: Integer;
    RemainingCards: Integer;
    Ok: Boolean;
  end;

  TWebHandoffInfo = record
    HandoffToken: string;
    HandoffUrl: string;
    Intent: string;
    ErrorMessage: string;
    ExpiresInSec: Integer;
    Ok: Boolean;
  end;

  TPendingCashierOrder = record
    OrderId: string;
    OutTradeNo: string;
    Provider: string;
    QrCodeData: string;
    PayUrl: string;
    HostAppId: string;
    AmountMinor: Int64;
    Items: TArray<TCashierCartItem>;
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

  TApplySignedEnvelopeFunc = reference to function(const ADk1OrJson: string;
    out AMessage: string): Boolean;

  THostCashierConfig = record
    HostAppId: string;
    HostDisplayName: string;
    BaseUrl: string;
    DeviceId: string;
    DeviceFingerprint: string;
    CurrentStatusLine: string;
    FreeVsPaidPlainLine: string;
    HighlightProductId: string;
    IsExpiredGrace: Boolean;
    SuppressExternalBrowser: Boolean;
    OfflineReferenceSkus: TArray<TCashierCatalogSku>;
    Transport: IFoundationHttpTransport;
    OnApplySignedEnvelope: TApplySignedEnvelopeFunc;
  end;

  TCoffeeDonateConfig = record
    PolicyId: string;
    Title: string;
    Currency: string;
    DefaultTarget: string;
    DefaultTargetLabel: string;
    SelectedTarget: string;
    UrlTemplate: string;
    ErrorMessage: string;
    PresetAmountsMinor: TArray<Int64>;
    SelectableApps: TArray<string>;
    MinMinor: Int64;
    MaxMinor: Int64;
    AllowCustomAmount: Boolean;
    WechatEnabled: Boolean;
    AlipayEnabled: Boolean;
    IsOfflineFallback: Boolean;
    Ok: Boolean;
  end;

  TCoffeeDonateOrderInfo = record
    DonationId: string;
    OutTradeNo: string;
    Provider: string;
    TargetAppId: string;
    QrCodeData: string;
    PayUrl: string;
    ErrorMessage: string;
    AmountMinor: Int64;
    IsCustomAmount: Boolean;
    Ok: Boolean;
  end;

  TCoffeeDonatePollInfo = record
    DonationId: string;
    Status: string;
    PaidAt: string;
    ErrorMessage: string;
    AmountMinor: Int64;
    Ok: Boolean;
  end;

  TCoffeeDonateDialogConfig = record
    HostAppId: string;
    HostDisplayName: string;
    BaseUrl: string;
    DefaultAmountMinor: Int64;
    PureToolMode: Boolean;
    IsAmbientTrigger: Boolean;
    SuppressExternalBrowser: Boolean;
    Transport: IFoundationHttpTransport;
  end;

  TFoundationCommerceClient = class
  private
    FBaseUrl: string;
    FTransport: IFoundationHttpTransport;
    function FullUrl(const APath: string): string;
    function DoJson(const AMethod, APath, ABearer, ABodyJson, AIdemKey: string): TFoundationHttpResult;
  public
    constructor Create(const ABaseUrl: string; ATransport: IFoundationHttpTransport = nil);

    function EnsureDeviceAuthToken(const AAppId, ADeviceId, ADeviceFingerprint: string;
      out ABearerToken, AErrorMsg: string): Boolean;
    function BindOrLoginPassport(const APhone, APin4, ADeviceId: string;
      out ASession: TPassportSession; out AErrorMsg: string): Boolean;
    function FetchHostCatalog(const ABearerToken, AHostAppId: string): TCashierHostCatalog;
    function QuoteCart(const ABearerToken, AAppId, AProductId: string): TCashierQuoteInfo;
    function QuoteCartItems(const ABearerToken, AHostAppId: string;
      const AItems: TArray<TCashierCartItem>; APreviewOnly: Boolean = True): TCashierMultiQuoteInfo;
    function Checkout(const ABearerToken, AProvider, AAppId, AProductId,
      AIdempotencyKey: string): TCashierCheckoutInfo;
    function CheckoutItems(const ABearerToken, AProvider: string;
      const AItems: TArray<TCashierCartItem>; const AIdempotencyKey: string;
      const ATitle: string = ''; const AHostAppId: string = ''): TCashierCheckoutInfo;
    { Strictly read-only local server poll; never triggers duplicate outbound payment. }
    function PollOrderReadOnly(const ABearerToken, AOrderId, ADeviceId,
      ADeviceFingerprint: string): TCashierPollInfo;
    function PollOrderForHostReadOnly(const ABearerToken, AOrderId, AHostAppId,
      ADeviceId, ADeviceFingerprint: string): TCashierPollInfo;
    function RedeemTicket(const ABearerToken, AHostAppId, ADeviceId,
      ADeviceFingerprint: string; const ATemplateId: string = ''): TTicketRedeemInfo;
    function CreateWebHandoff(const ABearerToken, AHostAppId, ADeviceId, AIntent: string;
      const AItems: TArray<TCashierCartItem>): TWebHandoffInfo;
    { Tier A SMS-free recovery: ONLY returns seat-bounded DK1. offline license code. }
    function RecoverLicenseTierA(const APhone, ATradeNoTail4: string;
      AAmountMinor: Int64; const AAppId, ADeviceId, ADeviceFingerprint: string): TTierARecoverInfo;
    { Anonymous voluntary coffee donation (matrix.coffee_donation_v1); zero entitlement coupling. }
    function FetchCoffeeDonateConfig(const AHostAppId: string): TCoffeeDonateConfig;
    function CreateCoffeeDonationOrder(const ATargetAppId, AProvider: string;
      AAmountMinor: Int64; const ANote: string;
      const AConfig: TCoffeeDonateConfig): TCoffeeDonateOrderInfo;
    function PollCoffeeDonationReadOnly(const ADonationId: string): TCoffeeDonatePollInfo;

    { Plain-Chinese license persistence respecting portable.flag (zero HKCU writes). }
    class function SaveOfflineCodeLocal(const AAppId, ACode: string): Boolean; static;
    class function LoadOfflineCodeLocal(const AAppId: string): string; static;
    class function SavePassportSessionLocal(const ASession: TPassportSession): Boolean; static;
    class function LoadPassportSessionLocal(out ASession: TPassportSession): Boolean; static;
    class function SavePendingOrderLocal(const AAppId: string;
      const AOrder: TPendingCashierOrder): Boolean; static;
    class function LoadPendingOrderLocal(const AAppId: string;
      out AOrder: TPendingCashierOrder): Boolean; static;
    class procedure ClearPendingOrderLocal(const AAppId: string); static;
    class function IsFreeForeverAppId(const AAppId: string): Boolean; static;
    class function IsSafeCashierExternalUrl(const AUrl: string): Boolean; static;
    class function ValidateOfflineCodeEnvelopeSyntax(const ACode: string;
      out AAppId, AExpiresAt, AErrorMsg: string): Boolean; static;
    class function IsGraceExpiredReadOnly(const AExpiresIso: string;
      ANowUtc: TDateTime): Boolean; static;
    class function PlainChinesePaybackLine(AAmountMinor: Int64;
      ASavedHoursPerMonth: Double = 3.0): string; static;
    class function GentleBackoffMs(APollAttempt: Integer): Integer; static;
    class function PlainChineseLoyaltyBadge(APriorOwnedApps: Integer): string; static;
    class function DefaultExpiryHonestyPromise: string; static;
    class procedure SanitizeHostCatalogForApp(var ACatalog: TCashierHostCatalog;
      const AHostAppId: string); static;
    class function OfficialProductDisplayName(const AAppId: string): string; static;
    class function CoffeePresetTierLabel(AAmountMinor: Int64): string; static;
    class function BuildCoffeeWebUrl(const ABaseUrl, AAppId: string): string; static;
    class function ShouldShowAmbientCoffeeEntry(APureToolMode: Boolean;
      const AHostAppId: string): Boolean; static;
  end;

implementation

uses
  System.StrUtils,
  System.IOUtils,
  System.DateUtils,
  System.Math,
  System.Generics.Collections,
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

function ParseSkuArray(AObj: TJSONObject; const AField, ASectionKind: string): TArray<TCashierCatalogSku>;
var
  Arr, HostsArr: TJSONArray;
  I, J: Integer;
  Item: TJSONObject;
  PolicyVal, HostsVal: TJSONValue;
  Sku: TCashierCatalogSku;
begin
  SetLength(Result, 0);
  if (AObj = nil) or not (AObj.GetValue(AField) is TJSONArray) then
    Exit;
  Arr := TJSONArray(AObj.GetValue(AField));
  SetLength(Result, Arr.Count);
  for I := 0 to Arr.Count - 1 do
  begin
    Sku := Default(TCashierCatalogSku);
    Sku.SectionKind := ASectionKind;
    if Arr.Items[I] is TJSONObject then
    begin
      Item := TJSONObject(Arr.Items[I]);
      Item.TryGetValue<string>('app_id', Sku.AppId);
      Item.TryGetValue<string>('product_id', Sku.ProductId);
      Item.TryGetValue<string>('name', Sku.Name);
      Item.TryGetValue<string>('description', Sku.Description);
      Item.TryGetValue<string>('perks_note', Sku.PerksNote);
      Item.TryGetValue<Int64>('amount_minor', Sku.AmountMinor);
      Item.TryGetValue<Integer>('duration_days', Sku.DurationDays);
      Item.TryGetValue<Boolean>('recommended', Sku.Recommended);
      Item.TryGetValue<Boolean>('requires_min_bundle', Sku.RequiresMinBundle);
      PolicyVal := Item.GetValue('policy_json');
      if PolicyVal is TJSONObject then
        HostsVal := TJSONObject(PolicyVal).GetValue('allowed_hosts')
      else
        HostsVal := Item.GetValue('allowed_hosts');
      if HostsVal is TJSONArray then
      begin
        HostsArr := TJSONArray(HostsVal);
        SetLength(Sku.AllowedHosts, HostsArr.Count);
        for J := 0 to HostsArr.Count - 1 do
          Sku.AllowedHosts[J] := LowerCase(Trim(HostsArr.Items[J].Value));
      end;
    end;
    Result[I] := Sku;
  end;
end;

function BuildItemsJsonArray(const AItems: TArray<TCashierCartItem>): TJSONArray;
var
  I: Integer;
  Obj: TJSONObject;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(AItems) do
  begin
    Obj := TJSONObject.Create;
    Obj.AddPair('app_id', LowerCase(Trim(AItems[I].AppId)));
    Obj.AddPair('product_id', LowerCase(Trim(AItems[I].ProductId)));
    Result.AddElement(Obj);
  end;
end;

{ TCashierCartItem }

class function TCashierCartItem.Create(const AAppId, AProductId: string): TCashierCartItem;
begin
  Result.AppId := LowerCase(Trim(AAppId));
  Result.ProductId := LowerCase(Trim(AProductId));
end;

{ TCashierCatalogSku }

class function TCashierCatalogSku.Create(const AAppId, AProductId, AName, ADescription,
  APerksNote, ASectionKind: string; AAmountMinor: Int64; ADurationDays: Integer;
  ARecommended, ARequiresMinBundle: Boolean): TCashierCatalogSku;
begin
  Result.AppId := LowerCase(Trim(AAppId));
  Result.ProductId := LowerCase(Trim(AProductId));
  Result.Name := AName;
  Result.Description := ADescription;
  Result.PerksNote := APerksNote;
  Result.SectionKind := ASectionKind;
  Result.AmountMinor := AAmountMinor;
  Result.DurationDays := ADurationDays;
  Result.Recommended := ARecommended;
  Result.RequiresMinBundle := ARequiresMinBundle;
  Result.AllowedHosts := nil;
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

function TFoundationCommerceClient.EnsureDeviceAuthToken(const AAppId, ADeviceId,
  ADeviceFingerprint: string; out ABearerToken, AErrorMsg: string): Boolean;
var
  Sess: TPassportSession;
  Req, Obj: TJSONObject;
  Res: TFoundationHttpResult;
  V: TJSONValue;
begin
  ABearerToken := '';
  AErrorMsg := '';
  if LoadPassportSessionLocal(Sess) and Sess.IsValid then
  begin
    ABearerToken := Sess.AccessToken;
    Exit(True);
  end;
  Result := False;
  Req := TJSONObject.Create;
  try
    Req.AddPair('login_type', 'device_anonymous');
    Req.AddPair('app_id', LowerCase(Trim(AAppId)));
    Req.AddPair('device_id', Trim(ADeviceId));
    if Trim(ADeviceFingerprint) <> '' then
      Req.AddPair('device_fingerprint', Trim(ADeviceFingerprint));
    Res := DoJson('POST', '/dk/auth/login', '', Req.ToJSON, '');
  finally
    Req.Free;
  end;
  if Res.StatusCode <> 200 then
  begin
    AErrorMsg := ExtractJsonDetail(Res.Body, IfThen(Res.ErrorMessage <> '', Res.ErrorMessage, '设备会话初始化失败'));
    Exit;
  end;
  V := TJSONObject.ParseJSONValue(Res.Body);
  try
    if not (V is TJSONObject) then Exit;
    Obj := TJSONObject(V);
    Obj.TryGetValue<string>('access_token', ABearerToken);
    Result := ABearerToken <> '';
  finally
    V.Free;
  end;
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
    if Result then
      SavePassportSessionLocal(ASession);
  finally
    V.Free;
  end;
end;

function TFoundationCommerceClient.FetchHostCatalog(const ABearerToken,
  AHostAppId: string): TCashierHostCatalog;
var
  Path: string;
  Res: TFoundationHttpResult;
  V, LVal, WVal: TJSONValue;
  Obj, LObj, WObj: TJSONObject;
begin
  Result := Default(TCashierHostCatalog);
  Result.HostAppId := LowerCase(Trim(AHostAppId));
  Result.ExpiryHonestyPromise := DefaultExpiryHonestyPromise;
  Result.MinCheckoutMinor := 100;
  Result.ManualInvoiceMinMinor := 2000;
  Path := '/dk/foundation/cashier/catalog?host_app_id=' + TNetEncoding.URL.Encode(Result.HostAppId);
  Res := DoJson('GET', Path, ABearerToken, '', '');
  if Res.StatusCode <> 200 then
  begin
    Result.ErrorMessage := ExtractJsonDetail(Res.Body, IfThen(Res.ErrorMessage <> '', Res.ErrorMessage, '暂时无法读取实时价格目录'));
    Exit;
  end;
  V := TJSONObject.ParseJSONValue(Res.Body);
  try
    if not (V is TJSONObject) then
    begin
      Result.ErrorMessage := '价格目录格式无效';
      Exit;
    end;
    Obj := TJSONObject(V);
    Obj.TryGetValue<string>('host_app_id', Result.HostAppId);
    Obj.TryGetValue<Boolean>('cashier_enabled', Result.CashierEnabled);
    Obj.TryGetValue<Boolean>('free_forever', Result.FreeForever);
    Obj.TryGetValue<Integer>('min_checkout_minor', Result.MinCheckoutMinor);
    Obj.TryGetValue<Integer>('manual_invoice_min_minor', Result.ManualInvoiceMinMinor);
    Obj.TryGetValue<string>('expiry_honesty_promise', Result.ExpiryHonestyPromise);
    Obj.TryGetValue<string>('free_tier_honesty_note', Result.FreeTierHonestyNote);
    Obj.TryGetValue<string>('web_storefront_hint', Result.WebStorefrontHint);
    Obj.TryGetValue<string>('seat_upgrade_hint', Result.SeatUpgradeHint);
    Result.BasePlans := ParseSkuArray(Obj, 'base_plans', 'base');
    Result.PluginsAndTemplates := ParseSkuArray(Obj, 'plugins_and_templates', 'plugin');
    Result.CloudSyncPlans := ParseSkuArray(Obj, 'cloud_sync_plans', 'cloud');
    LVal := Obj.GetValue('loyalty_status');
    if LVal is TJSONObject then
    begin
      LObj := TJSONObject(LVal);
      LObj.TryGetValue<Integer>('prior_owned_apps_count', Result.PriorOwnedApps);
      LObj.TryGetValue<Integer>('matured_pool_apps_count', Result.MaturedPoolApps);
      LObj.TryGetValue<string>('discount_badge', Result.DiscountBadge);
    end;
    WVal := Obj.GetValue('ticket_wallet');
    if WVal is TJSONObject then
    begin
      WObj := TJSONObject(WVal);
      WObj.TryGetValue<Boolean>('supported', Result.TicketWallet.Supported);
      WObj.TryGetValue<Boolean>('can_redeem_now', Result.TicketWallet.CanRedeemNow);
      WObj.TryGetValue<string>('pool_name', Result.TicketWallet.PoolName);
      WObj.TryGetValue<string>('pool_label', Result.TicketWallet.PoolLabel);
      WObj.TryGetValue<string>('campaign_day_hint', Result.TicketWallet.CampaignDayHint);
      WObj.TryGetValue<Integer>('gift_days', Result.TicketWallet.GiftDays);
      WObj.TryGetValue<Integer>('purchased_days', Result.TicketWallet.PurchasedDays);
      WObj.TryGetValue<Integer>('total_days', Result.TicketWallet.TotalDays);
      WObj.TryGetValue<Integer>('available_cards', Result.TicketWallet.AvailableCards);
    end;
    if Result.ExpiryHonestyPromise = '' then
      Result.ExpiryHonestyPromise := DefaultExpiryHonestyPromise;
    SanitizeHostCatalogForApp(Result, AHostAppId);
    Result.Ok := True;
  finally
    V.Free;
  end;
end;

function TFoundationCommerceClient.QuoteCart(const ABearerToken, AAppId,
  AProductId: string): TCashierQuoteInfo;
var
  MQ: TCashierMultiQuoteInfo;
  Items: TArray<TCashierCartItem>;
begin
  Result := Default(TCashierQuoteInfo);
  SetLength(Items, 1);
  Items[0] := TCashierCartItem.Create(AAppId, AProductId);
  MQ := QuoteCartItems(ABearerToken, AAppId, Items, False);
  Result.Ok := MQ.Ok;
  Result.AmountMinor := MQ.AmountMinor;
  Result.ListAmountMinor := MQ.ListAmountMinor;
  Result.DiscountMinor := MQ.DiscountMinor;
  Result.PriorOwnedApps := MQ.PriorOwnedApps;
  Result.DiscountBadge := MQ.DiscountBadge;
  Result.FreeTierHonestyNote := MQ.FreeTierHonestyNote;
  Result.ErrorMessage := MQ.ErrorMessage;
end;

function TFoundationCommerceClient.QuoteCartItems(const ABearerToken, AHostAppId: string;
  const AItems: TArray<TCashierCartItem>; APreviewOnly: Boolean): TCashierMultiQuoteInfo;
var
  Req, RespObj: TJSONObject;
  Res: TFoundationHttpResult;
  V: TJSONValue;
begin
  Result := Default(TCashierMultiQuoteInfo);
  if Length(AItems) = 0 then
  begin
    Result.ErrorMessage := '请至少勾选一项要开通的项目';
    Exit;
  end;
  Req := TJSONObject.Create;
  try
    Req.AddPair('items', BuildItemsJsonArray(AItems));
    if Trim(AHostAppId) <> '' then
      Req.AddPair('host_app_id', LowerCase(Trim(AHostAppId)));
    Req.AddPair('preview_only', TJSONBool.Create(APreviewOnly));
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
    RespObj.TryGetValue<Int64>('shortfall_minor', Result.ShortfallMinor);
    RespObj.TryGetValue<Int64>('reverse_order_topup_minor', Result.ReverseOrderTopupMinor);
    RespObj.TryGetValue<Integer>('prior_owned_apps_count', Result.PriorOwnedApps);
    RespObj.TryGetValue<Boolean>('below_min_checkout', Result.BelowMinCheckout);
    RespObj.TryGetValue<Boolean>('manual_invoice_eligible', Result.ManualInvoiceEligible);
    RespObj.TryGetValue<string>('discount_badge', Result.DiscountBadge);
    RespObj.TryGetValue<string>('free_tier_honesty_note', Result.FreeTierHonestyNote);
    RespObj.TryGetValue<string>('min_checkout_hint', Result.MinCheckoutHint);
    RespObj.TryGetValue<string>('two_choice_note', Result.TwoChoiceNote);
    Result.Ok := True;
  finally
    V.Free;
  end;
end;

function TFoundationCommerceClient.Checkout(const ABearerToken, AProvider, AAppId,
  AProductId, AIdempotencyKey: string): TCashierCheckoutInfo;
var
  Items: TArray<TCashierCartItem>;
begin
  SetLength(Items, 1);
  Items[0] := TCashierCartItem.Create(AAppId, AProductId);
  Result := CheckoutItems(ABearerToken, AProvider, Items, AIdempotencyKey, '');
end;

function TFoundationCommerceClient.CheckoutItems(const ABearerToken, AProvider: string;
  const AItems: TArray<TCashierCartItem>; const AIdempotencyKey, ATitle,
  AHostAppId: string): TCashierCheckoutInfo;
var
  Req, RespObj: TJSONObject;
  Res: TFoundationHttpResult;
  V: TJSONValue;
begin
  Result := Default(TCashierCheckoutInfo);
  if Length(AItems) = 0 then
  begin
    Result.ErrorMessage := '请至少勾选一项要结算的项目';
    Exit;
  end;
  Req := TJSONObject.Create;
  try
    Req.AddPair('provider', AProvider);
    Req.AddPair('channel', 'native');
    Req.AddPair('items', BuildItemsJsonArray(AItems));
    if Trim(ATitle) <> '' then
      Req.AddPair('title', Copy(Trim(ATitle), 1, 120));
    if Trim(AHostAppId) <> '' then
      Req.AddPair('host_app_id', LowerCase(Trim(AHostAppId)));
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
begin
  Result := PollOrderForHostReadOnly(ABearerToken, AOrderId, '', ADeviceId, ADeviceFingerprint);
end;

function TFoundationCommerceClient.PollOrderForHostReadOnly(const ABearerToken,
  AOrderId, AHostAppId, ADeviceId, ADeviceFingerprint: string): TCashierPollInfo;
var
  Path, CleanHost: string;
  Res: TFoundationHttpResult;
  V, ByAppVal, EntryVal: TJSONValue;
  Obj, ByAppObj, EntryObj: TJSONObject;
begin
  Result := Default(TCashierPollInfo);
  CleanHost := LowerCase(Trim(AHostAppId));
  Path := Format('/dk/foundation/cashier/orders/%s/poll?device_id=%s&device_fingerprint=%s',
    [TNetEncoding.URL.Encode(AOrderId), TNetEncoding.URL.Encode(ADeviceId),
     TNetEncoding.URL.Encode(ADeviceFingerprint)]);
  if CleanHost <> '' then
    Path := Path + '&host_app_id=' + TNetEncoding.URL.Encode(CleanHost);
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
    Obj.TryGetValue<string>('app_id', Result.AppId);
    Obj.TryGetValue<string>('code', Result.OfflineCode);
    Obj.TryGetValue<string>('paid_at', Result.PaidAt);
    Obj.TryGetValue<string>('message', Result.Message);
    Obj.TryGetValue<Integer>('retry_after_s', Result.RetryAfterSec);
    if (CleanHost <> '') then
    begin
      ByAppVal := Obj.GetValue('envelopes_by_app');
      if ByAppVal is TJSONObject then
      begin
        ByAppObj := TJSONObject(ByAppVal);
        EntryVal := ByAppObj.GetValue(CleanHost);
        if EntryVal is TJSONObject then
        begin
          EntryObj := TJSONObject(EntryVal);
          EntryObj.TryGetValue<string>('code', Result.OfflineCode);
          Result.AppId := CleanHost;
        end;
      end;
    end;
    Result.Ok := True;
  finally
    V.Free;
  end;
end;

function TFoundationCommerceClient.RedeemTicket(const ABearerToken, AHostAppId,
  ADeviceId, ADeviceFingerprint, ATemplateId: string): TTicketRedeemInfo;
var
  Req, Obj, WObj: TJSONObject;
  Res: TFoundationHttpResult;
  V, WVal: TJSONValue;
begin
  Result := Default(TTicketRedeemInfo);
  Req := TJSONObject.Create;
  try
    Req.AddPair('host_app_id', LowerCase(Trim(AHostAppId)));
    Req.AddPair('device_id', ADeviceId);
    Req.AddPair('device_fingerprint', ADeviceFingerprint);
    if Trim(ATemplateId) <> '' then
      Req.AddPair('template_id', Trim(ATemplateId));
    Res := DoJson('POST', '/dk/foundation/cashier/tickets/redeem', ABearerToken, Req.ToJSON, '');
  finally
    Req.Free;
  end;
  if Res.StatusCode <> 200 then
  begin
    Result.ErrorMessage := ExtractJsonDetail(Res.Body, IfThen(Res.ErrorMessage <> '', Res.ErrorMessage, '兑换失败'));
    Exit;
  end;
  V := TJSONObject.ParseJSONValue(Res.Body);
  try
    if not (V is TJSONObject) then Exit;
    Obj := TJSONObject(V);
    Obj.TryGetValue<string>('pool_name', Result.PoolName);
    Obj.TryGetValue<string>('app_id', Result.AppId);
    Obj.TryGetValue<string>('code', Result.OfflineCode);
    Obj.TryGetValue<string>('message', Result.Message);
    WVal := Obj.GetValue('wallet');
    if WVal is TJSONObject then
    begin
      WObj := TJSONObject(WVal);
      WObj.TryGetValue<Integer>('total_days', Result.RemainingTotalDays);
      WObj.TryGetValue<Integer>('available_cards', Result.RemainingCards);
    end;
    Result.Ok := True;
  finally
    V.Free;
  end;
end;

function TFoundationCommerceClient.CreateWebHandoff(const ABearerToken, AHostAppId,
  ADeviceId, AIntent: string; const AItems: TArray<TCashierCartItem>): TWebHandoffInfo;
var
  Req, Obj: TJSONObject;
  Res: TFoundationHttpResult;
  V: TJSONValue;
begin
  Result := Default(TWebHandoffInfo);
  Req := TJSONObject.Create;
  try
    Req.AddPair('host_app_id', LowerCase(Trim(AHostAppId)));
    Req.AddPair('device_id', ADeviceId);
    Req.AddPair('intent', LowerCase(Trim(IfThen(AIntent <> '', AIntent, 'bundle'))));
    Req.AddPair('items', BuildItemsJsonArray(AItems));
    Res := DoJson('POST', '/dk/foundation/cashier/web-handoff', ABearerToken, Req.ToJSON, '');
  finally
    Req.Free;
  end;
  if Res.StatusCode <> 200 then
  begin
    Result.ErrorMessage := ExtractJsonDetail(Res.Body, IfThen(Res.ErrorMessage <> '', Res.ErrorMessage, '无法生成官网跳转凭证'));
    Exit;
  end;
  V := TJSONObject.ParseJSONValue(Res.Body);
  try
    if not (V is TJSONObject) then Exit;
    Obj := TJSONObject(V);
    Obj.TryGetValue<string>('handoff_token', Result.HandoffToken);
    Obj.TryGetValue<string>('handoff_url', Result.HandoffUrl);
    Obj.TryGetValue<string>('intent', Result.Intent);
    Obj.TryGetValue<Integer>('expires_in', Result.ExpiresInSec);
    if not IsSafeCashierExternalUrl(Result.HandoffUrl) then
    begin
      Result.HandoffUrl := '';
      Result.ErrorMessage := '官网跳转地址安全校验未通过';
      Exit;
    end;
    Result.Ok := Result.HandoffUrl <> '';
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

class function TFoundationCommerceClient.SavePassportSessionLocal(
  const ASession: TPassportSession): Boolean;
var
  Path: string;
  Obj: TJSONObject;
begin
  Result := False;
  if not ASession.IsValid then Exit;
  Path := TPath.Combine(ResolveDeepKitAppDataDir('passport'), 'passport_session.json');
  Obj := TJSONObject.Create;
  try
    Obj.AddPair('user_id', ASession.UserId);
    Obj.AddPair('access_token', ASession.AccessToken);
    Obj.AddPair('prior_owned_apps_count', TJSONNumber.Create(ASession.PriorOwnedApps));
    Obj.AddPair('discount_badge', ASession.DiscountBadge);
    Obj.AddPair('vault_key_note', ASession.VaultKeyNote);
    try
      TFile.WriteAllText(Path, Obj.ToJSON, TEncoding.UTF8);
      Result := True;
    except
      Result := False;
    end;
  finally
    Obj.Free;
  end;
end;

class function TFoundationCommerceClient.LoadPassportSessionLocal(
  out ASession: TPassportSession): Boolean;
var
  Path: string;
  V: TJSONValue;
  Obj: TJSONObject;
begin
  ASession := Default(TPassportSession);
  Result := False;
  Path := TPath.Combine(ResolveDeepKitAppDataDir('passport'), 'passport_session.json');
  if not TFile.Exists(Path) then Exit;
  try
    V := TJSONObject.ParseJSONValue(TFile.ReadAllText(Path, TEncoding.UTF8));
    try
      if not (V is TJSONObject) then Exit;
      Obj := TJSONObject(V);
      Obj.TryGetValue<string>('user_id', ASession.UserId);
      Obj.TryGetValue<string>('access_token', ASession.AccessToken);
      Obj.TryGetValue<Integer>('prior_owned_apps_count', ASession.PriorOwnedApps);
      Obj.TryGetValue<string>('discount_badge', ASession.DiscountBadge);
      Obj.TryGetValue<string>('vault_key_note', ASession.VaultKeyNote);
      ASession.IsValid := (ASession.UserId <> '') and (ASession.AccessToken <> '');
      Result := ASession.IsValid;
    finally
      V.Free;
    end;
  except
    Result := False;
  end;
end;

class function TFoundationCommerceClient.SavePendingOrderLocal(const AAppId: string;
  const AOrder: TPendingCashierOrder): Boolean;
var
  Path: string;
  Obj: TJSONObject;
begin
  Result := False;
  if Trim(AOrder.OrderId) = '' then Exit;
  Path := TPath.Combine(ResolveDeepKitAppDataDir(AAppId), 'pending_cashier_order.json');
  Obj := TJSONObject.Create;
  try
    Obj.AddPair('order_id', AOrder.OrderId);
    Obj.AddPair('out_trade_no', AOrder.OutTradeNo);
    Obj.AddPair('provider', AOrder.Provider);
    Obj.AddPair('qr_code_data', AOrder.QrCodeData);
    Obj.AddPair('pay_url', AOrder.PayUrl);
    Obj.AddPair('host_app_id', LowerCase(Trim(AOrder.HostAppId)));
    Obj.AddPair('amount_minor', TJSONNumber.Create(AOrder.AmountMinor));
    Obj.AddPair('items', BuildItemsJsonArray(AOrder.Items));
    try
      TFile.WriteAllText(Path, Obj.ToJSON, TEncoding.UTF8);
      Result := True;
    except
      Result := False;
    end;
  finally
    Obj.Free;
  end;
end;

class function TFoundationCommerceClient.LoadPendingOrderLocal(const AAppId: string;
  out AOrder: TPendingCashierOrder): Boolean;
var
  Path: string;
  V, ArrVal: TJSONValue;
  Obj, ItemObj: TJSONObject;
  Arr: TJSONArray;
  I: Integer;
begin
  AOrder := Default(TPendingCashierOrder);
  Result := False;
  Path := TPath.Combine(ResolveDeepKitAppDataDir(AAppId), 'pending_cashier_order.json');
  if not TFile.Exists(Path) then Exit;
  try
    V := TJSONObject.ParseJSONValue(TFile.ReadAllText(Path, TEncoding.UTF8));
    try
      if not (V is TJSONObject) then Exit;
      Obj := TJSONObject(V);
      Obj.TryGetValue<string>('order_id', AOrder.OrderId);
      Obj.TryGetValue<string>('out_trade_no', AOrder.OutTradeNo);
      Obj.TryGetValue<string>('provider', AOrder.Provider);
      Obj.TryGetValue<string>('qr_code_data', AOrder.QrCodeData);
      Obj.TryGetValue<string>('pay_url', AOrder.PayUrl);
      Obj.TryGetValue<string>('host_app_id', AOrder.HostAppId);
      Obj.TryGetValue<Int64>('amount_minor', AOrder.AmountMinor);
      ArrVal := Obj.GetValue('items');
      if ArrVal is TJSONArray then
      begin
        Arr := TJSONArray(ArrVal);
        SetLength(AOrder.Items, Arr.Count);
        for I := 0 to Arr.Count - 1 do
          if Arr.Items[I] is TJSONObject then
          begin
            ItemObj := TJSONObject(Arr.Items[I]);
            ItemObj.TryGetValue<string>('app_id', AOrder.Items[I].AppId);
            ItemObj.TryGetValue<string>('product_id', AOrder.Items[I].ProductId);
          end;
      end;
      Result := AOrder.OrderId <> '';
    finally
      V.Free;
    end;
  except
    Result := False;
  end;
end;

class procedure TFoundationCommerceClient.ClearPendingOrderLocal(const AAppId: string);
var
  Path: string;
begin
  Path := TPath.Combine(ResolveDeepKitAppDataDir(AAppId), 'pending_cashier_order.json');
  try
    if TFile.Exists(Path) then
      TFile.Delete(Path);
  except
  end;
end;

class function TFoundationCommerceClient.IsFreeForeverAppId(const AAppId: string): Boolean;
var
  Clean: string;
begin
  Clean := LowerCase(Trim(AAppId));
  Result := (Clean = 'deepinput') or (Clean = 'reset_board') or
    (Clean = 'deepmovec') or (Clean = 'deepfetch') or
    (Clean = 'deepcharset') or (Clean = 'deepsvg');
end;

class function TFoundationCommerceClient.IsSafeCashierExternalUrl(const AUrl: string): Boolean;
var
  Clean, Lower: string;
  Ch: Char;
begin
  Result := False;
  Clean := Trim(AUrl);
  if Clean = '' then Exit;
  for Ch in Clean do
    if Ord(Ch) < 32 then Exit;
  Lower := LowerCase(Clean);
  if Lower.StartsWith('https://') then
    Exit(Length(Clean) > 8);
  {$IFDEF DEBUG}
  if Lower.StartsWith('http://127.0.0.1') or Lower.StartsWith('http://localhost') then
    Exit(True);
  {$ENDIF}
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

class function TFoundationCommerceClient.DefaultExpiryHonestyPromise: string;
begin
  Result := '不买或到期停续，本机已有资料、票样、文稿与基础导出永久免费可用，绝不锁死。';
end;

function HostListAllowsApp(const AAllowedHosts: TArray<string>; const AHost: string): Boolean;
var
  I: Integer;
begin
  if Length(AAllowedHosts) = 0 then
    Exit(True);
  Result := False;
  for I := 0 to High(AAllowedHosts) do
    if SameText(Trim(AAllowedHosts[I]), AHost) then
      Exit(True);
end;

function FilterSkusForHost(const ASkus: TArray<TCashierCatalogSku>;
  const AHost: string; AFilterDeepRwCloud: Boolean): TArray<TCashierCatalogSku>;
var
  I, N: Integer;
  ProdLower, NameLower, DescLower: string;
  Keep: Boolean;
begin
  SetLength(Result, Length(ASkus));
  N := 0;
  for I := 0 to High(ASkus) do
  begin
    Keep := HostListAllowsApp(ASkus[I].AllowedHosts, AHost);
    if Keep and AFilterDeepRwCloud then
    begin
      ProdLower := LowerCase(Trim(ASkus[I].ProductId));
      NameLower := LowerCase(ASkus[I].Name);
      DescLower := LowerCase(ASkus[I].Description);
      if ProdLower.StartsWith('cloud_deeprw_') or
         (Pos('deeprw', NameLower) > 0) or (Pos('deeprw', DescLower) > 0) or
         (Pos('毕业论文', ASkus[I].Name) > 0) or (Pos('毕业论文', ASkus[I].Description) > 0) then
        Keep := False;
    end;
    if Keep then
    begin
      Result[N] := ASkus[I];
      Inc(N);
    end;
  end;
  SetLength(Result, N);
end;

class procedure TFoundationCommerceClient.SanitizeHostCatalogForApp(
  var ACatalog: TCashierHostCatalog; const AHostAppId: string);
var
  HostId: string;
begin
  HostId := LowerCase(Trim(AHostAppId));
  if HostId = '' then
    HostId := LowerCase(Trim(ACatalog.HostAppId));
  if HostId <> 'deeprw' then
  begin
    ACatalog.BasePlans := FilterSkusForHost(ACatalog.BasePlans, HostId, False);
    ACatalog.PluginsAndTemplates := FilterSkusForHost(ACatalog.PluginsAndTemplates, HostId, False);
    ACatalog.CloudSyncPlans := FilterSkusForHost(ACatalog.CloudSyncPlans, HostId, True);
    if (Trim(ACatalog.ExpiryHonestyPromise) = '') or
       (Pos('论文', ACatalog.ExpiryHonestyPromise) > 0) or
       (Pos('证据卡片', ACatalog.ExpiryHonestyPromise) > 0) then
      ACatalog.ExpiryHonestyPromise := DefaultExpiryHonestyPromise;
    if (Pos('查稿', ACatalog.FreeTierHonestyNote) > 0) or
       (Pos('论文', ACatalog.FreeTierHonestyNote) > 0) then
      ACatalog.FreeTierHonestyNote := '若您只需单机基础功能与读导出历史资产，免费版已足够使用。';
  end;
end;

function IsCanonicalCoffeeAppId(const S: string): Boolean;
var
  I: Integer;
begin
  Result := (S <> '') and (Length(S) <= 64);
  if not Result then Exit;
  for I := 1 to Length(S) do
    if not CharInSet(S[I], ['a'..'z', '0'..'9', '_']) then
      Exit(False);
end;

function SanitizeCoffeeNote(const ARaw: string): string;
var
  I: Integer;
  Ch: Char;
  SB: TStringBuilder;
begin
  SB := TStringBuilder.Create;
  try
    for I := 1 to Length(ARaw) do
    begin
      Ch := ARaw[I];
      if (Ch = #13) or (Ch = #10) or (Ch = #9) then
        SB.Append(' ')
      else if Ord(Ch) >= 32 then
        SB.Append(Ch);
    end;
    Result := Copy(Trim(SB.ToString), 1, 200);
  finally
    SB.Free;
  end;
end;

function ContainsCoffeeAppId(const AApps: TArray<string>; const ATarget: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to High(AApps) do
    if AApps[I] = ATarget then
      Exit(True);
end;

function ContainsCoffeeAmount(const AAmounts: TArray<Int64>; AValue: Int64): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to High(AAmounts) do
    if AAmounts[I] = AValue then
      Exit(True);
end;

procedure FillDefaultCoffeeConfig(var ACfg: TCoffeeDonateConfig; const AHostAppId: string);
var
  CleanHost: string;
begin
  CleanHost := LowerCase(Trim(AHostAppId));
  ACfg := Default(TCoffeeDonateConfig);
  ACfg.PolicyId := 'matrix.coffee_donation_v1';
  ACfg.Title := '请开发人员喝一杯咖啡';
  ACfg.Currency := 'CNY';
  ACfg.DefaultTarget := 'deep_team';
  ACfg.DefaultTargetLabel := 'Deep 全家桶团队';
  ACfg.UrlTemplate := 'https://deepkit.top/coffee?app={app_id}';
  ACfg.PresetAmountsMinor := [98, 498, 1680, 4980, 9800, 19800, 49800];
  ACfg.SelectableApps := ['deepinput', 'deeplaunch', 'deepsync', 'deepmovec'];
  ACfg.MinMinor := 98;
  ACfg.MaxMinor := 999900;
  ACfg.AllowCustomAmount := True;
  ACfg.WechatEnabled := True;
  ACfg.AlipayEnabled := False;
  if ContainsCoffeeAppId(ACfg.SelectableApps, CleanHost) then
    ACfg.SelectedTarget := CleanHost
  else
    ACfg.SelectedTarget := ACfg.DefaultTarget;
end;

function TFoundationCommerceClient.FetchCoffeeDonateConfig(
  const AHostAppId: string): TCoffeeDonateConfig;
var
  CleanHost, Path, ItemStr: string;
  Res, ProvRes: TFoundationHttpResult;
  V, ArrVal, PVal, WVal, AVal: TJSONValue;
  Obj, PObj, WObj, AObj: TJSONObject;
  Arr: TJSONArray;
  I: Integer;
  Amt: Int64;
begin
  CleanHost := LowerCase(Trim(AHostAppId));
  FillDefaultCoffeeConfig(Result, CleanHost);
  if IsCanonicalCoffeeAppId(CleanHost) then
    Path := '/dk/donate/config?app=' + TNetEncoding.URL.Encode(CleanHost)
  else
    Path := '/dk/donate/config';
  Res := DoJson('GET', Path, '', '', '');
  if Res.StatusCode <> 200 then
  begin
    Result.IsOfflineFallback := True;
    Result.Ok := False;
    Result.ErrorMessage := ExtractJsonDetail(Res.Body,
      IfThen(Res.ErrorMessage <> '', Res.ErrorMessage, '当前离线，档位仅供参考，请联网后扫码支持'));
    Exit;
  end;
  V := TJSONObject.ParseJSONValue(Res.Body);
  try
    if not (V is TJSONObject) then
    begin
      Result.IsOfflineFallback := True;
      Result.Ok := False;
      Result.ErrorMessage := '咖啡打赏配置格式无效';
      Exit;
    end;
    Obj := TJSONObject(V);
    Obj.TryGetValue<string>('policy_id', Result.PolicyId);
    Obj.TryGetValue<string>('title', Result.Title);
    Obj.TryGetValue<string>('currency', Result.Currency);
    Obj.TryGetValue<string>('default_target', Result.DefaultTarget);
    Obj.TryGetValue<string>('default_target_label', Result.DefaultTargetLabel);
    Obj.TryGetValue<string>('selected_target', Result.SelectedTarget);
    Obj.TryGetValue<string>('url_template', Result.UrlTemplate);
    Obj.TryGetValue<Int64>('min_minor', Result.MinMinor);
    Obj.TryGetValue<Int64>('max_minor', Result.MaxMinor);
    Obj.TryGetValue<Boolean>('allow_custom_amount', Result.AllowCustomAmount);
    ArrVal := Obj.GetValue('preset_amounts_minor');
    if ArrVal is TJSONArray then
    begin
      Arr := TJSONArray(ArrVal);
      if Arr.Count > 0 then
      begin
        SetLength(Result.PresetAmountsMinor, Arr.Count);
        for I := 0 to Arr.Count - 1 do
        begin
          Amt := 0;
          if Arr.Items[I] is TJSONNumber then
            Amt := TJSONNumber(Arr.Items[I]).AsInt64;
          Result.PresetAmountsMinor[I] := Amt;
        end;
      end;
    end;
    ArrVal := Obj.GetValue('selectable_apps');
    if ArrVal is TJSONArray then
    begin
      Arr := TJSONArray(ArrVal);
      SetLength(Result.SelectableApps, Arr.Count);
      for I := 0 to Arr.Count - 1 do
      begin
        ItemStr := LowerCase(Trim(Arr.Items[I].Value));
        Result.SelectableApps[I] := ItemStr;
      end;
    end;
    if Result.DefaultTarget = '' then
      Result.DefaultTarget := 'deep_team';
    if Result.DefaultTargetLabel = '' then
      Result.DefaultTargetLabel := 'Deep 全家桶团队';
    if Result.SelectedTarget = '' then
    begin
      if ContainsCoffeeAppId(Result.SelectableApps, CleanHost) then
        Result.SelectedTarget := CleanHost
      else
        Result.SelectedTarget := Result.DefaultTarget;
    end;
    if Result.Title = '' then
      Result.Title := '请开发人员喝一杯咖啡';
    if Result.MinMinor <= 0 then
      Result.MinMinor := 98;
    if Result.MaxMinor < Result.MinMinor then
      Result.MaxMinor := 999900;
    Result.Ok := True;
  finally
    V.Free;
  end;

  ProvRes := DoJson('GET', '/dk/commerce/payments/providers', '', '', '');
  if ProvRes.StatusCode = 200 then
  begin
    V := TJSONObject.ParseJSONValue(ProvRes.Body);
    try
      if V is TJSONObject then
      begin
        PVal := TJSONObject(V).GetValue('providers');
        if PVal is TJSONObject then
        begin
          PObj := TJSONObject(PVal);
          WVal := PObj.GetValue('wechat_pay');
          if WVal is TJSONObject then
          begin
            WObj := TJSONObject(WVal);
            WObj.TryGetValue<Boolean>('enabled', Result.WechatEnabled);
          end;
          AVal := PObj.GetValue('alipay');
          if AVal is TJSONObject then
          begin
            AObj := TJSONObject(AVal);
            AObj.TryGetValue<Boolean>('enabled', Result.AlipayEnabled);
          end;
        end;
      end;
    finally
      V.Free;
    end;
  end;
end;

function TFoundationCommerceClient.CreateCoffeeDonationOrder(
  const ATargetAppId, AProvider: string; AAmountMinor: Int64; const ANote: string;
  const AConfig: TCoffeeDonateConfig): TCoffeeDonateOrderInfo;
var
  EffMin, EffMax: Int64;
  CleanTarget, CleanProvider, CleanNote: string;
  Req, RespObj, DonObj: TJSONObject;
  DonVal: TJSONValue;
  Res: TFoundationHttpResult;
  V: TJSONValue;
begin
  Result := Default(TCoffeeDonateOrderInfo);
  if AConfig.IsOfflineFallback then
  begin
    Result.ErrorMessage := '当前离线，无法生成打赏收款码，请联网后再试';
    Exit;
  end;
  CleanProvider := LowerCase(Trim(AProvider));
  if (CleanProvider <> 'wechat_pay') and (CleanProvider <> 'alipay') then
  begin
    Result.ErrorMessage := '不支持的支付方式，请选用微信支付或支付宝';
    Exit;
  end;
  if (CleanProvider = 'alipay') and (not AConfig.AlipayEnabled) then
  begin
    Result.ErrorMessage := '支付宝渠道暂未开通，请使用微信支付';
    Exit;
  end;
  EffMin := Max(1, AConfig.MinMinor);
  if AConfig.MaxMinor > 0 then EffMax := AConfig.MaxMinor else EffMax := 999900;
  if (AAmountMinor < EffMin) or (AAmountMinor > EffMax) then
  begin
    Result.ErrorMessage := Format('金额须在 %.2f 元至 %.2f 元之间',
      [EffMin / 100.0, EffMax / 100.0]);
    Exit;
  end;
  if (not AConfig.AllowCustomAmount) and
     (not ContainsCoffeeAmount(AConfig.PresetAmountsMinor, AAmountMinor)) then
  begin
    Result.ErrorMessage := '请选择当前开放的预设档位金额';
    Exit;
  end;
  CleanTarget := LowerCase(Trim(ATargetAppId));
  if (not IsCanonicalCoffeeAppId(CleanTarget)) or
     ((CleanTarget <> AConfig.DefaultTarget) and
      (not ContainsCoffeeAppId(AConfig.SelectableApps, CleanTarget))) then
    CleanTarget := IfThen(AConfig.DefaultTarget <> '', AConfig.DefaultTarget, 'deep_team');
  CleanNote := SanitizeCoffeeNote(ANote);

  Req := TJSONObject.Create;
  try
    Req.AddPair('target_app_id', CleanTarget);
    Req.AddPair('amount_minor', TJSONNumber.Create(AAmountMinor));
    Req.AddPair('channel', 'native');
    Req.AddPair('provider', CleanProvider);
    if CleanNote <> '' then
      Req.AddPair('note', CleanNote);
    Res := DoJson('POST', '/dk/donate/orders', '', Req.ToJSON, '');
  finally
    Req.Free;
  end;
  if Res.StatusCode <> 200 then
  begin
    Result.ErrorMessage := ExtractJsonDetail(Res.Body,
      IfThen(Res.ErrorMessage <> '', Res.ErrorMessage, '创建打赏单失败，请稍后重试'));
    Exit;
  end;
  V := TJSONObject.ParseJSONValue(Res.Body);
  try
    if not (V is TJSONObject) then
    begin
      Result.ErrorMessage := '打赏单响应格式无效';
      Exit;
    end;
    RespObj := TJSONObject(V);
    Result.Provider := CleanProvider;
    Result.TargetAppId := CleanTarget;
    Result.AmountMinor := AAmountMinor;
    RespObj.TryGetValue<string>('donation_id', Result.DonationId);
    RespObj.TryGetValue<string>('out_trade_no', Result.OutTradeNo);
    RespObj.TryGetValue<Int64>('amount_minor', Result.AmountMinor);
    RespObj.TryGetValue<string>('qr_code_data', Result.QrCodeData);
    RespObj.TryGetValue<string>('pay_url', Result.PayUrl);
    DonVal := RespObj.GetValue('donation');
    if DonVal is TJSONObject then
    begin
      DonObj := TJSONObject(DonVal);
      DonObj.TryGetValue<string>('target_app_id', Result.TargetAppId);
      DonObj.TryGetValue<Boolean>('is_custom_amount', Result.IsCustomAmount);
    end;
    Result.Ok := Result.DonationId <> '';
    if not Result.Ok then
      Result.ErrorMessage := '未收到有效的打赏单编号';
  finally
    V.Free;
  end;
end;

function TFoundationCommerceClient.PollCoffeeDonationReadOnly(
  const ADonationId: string): TCoffeeDonatePollInfo;
var
  CleanId: string;
  Res: TFoundationHttpResult;
  V: TJSONValue;
  Obj: TJSONObject;
begin
  Result := Default(TCoffeeDonatePollInfo);
  CleanId := Trim(ADonationId);
  if (CleanId = '') or (Pos('/', CleanId) > 0) or (Pos('\', CleanId) > 0) or
     (Pos('..', CleanId) > 0) or (Length(CleanId) > 128) then
  begin
    Result.ErrorMessage := '打赏单编号无效';
    Exit;
  end;
  Res := DoJson('GET', '/dk/donate/orders/' + TNetEncoding.URL.Encode(CleanId), '', '', '');
  if Res.StatusCode <> 200 then
  begin
    Result.ErrorMessage := ExtractJsonDetail(Res.Body,
      IfThen(Res.ErrorMessage <> '', Res.ErrorMessage, '查询打赏状态失败'));
    Exit;
  end;
  V := TJSONObject.ParseJSONValue(Res.Body);
  try
    if not (V is TJSONObject) then Exit;
    Obj := TJSONObject(V);
    Obj.TryGetValue<string>('donation_id', Result.DonationId);
    Obj.TryGetValue<string>('status', Result.Status);
    Obj.TryGetValue<Int64>('amount_minor', Result.AmountMinor);
    Obj.TryGetValue<string>('paid_at', Result.PaidAt);
    Result.Ok := Result.Status <> '';
  finally
    V.Free;
  end;
end;

class function TFoundationCommerceClient.OfficialProductDisplayName(
  const AAppId: string): string;
var
  Clean: string;
begin
  Clean := LowerCase(Trim(AAppId));
  if Clean = 'deep_team' then Result := 'Deep 全家桶团队'
  else if Clean = 'duerun' then Result := 'DueRun 准点办'
  else if Clean = 'printemo' then Result := 'PrintEmo 打印易'
  else if Clean = 'deepwebgw' then Result := 'deepWebGW 轮渡'
  else if Clean = 'deepprism' then Result := 'DeepPrism 深比'
  else if Clean = 'hj' then Result := '唤金'
  else if Clean = 'deepmovec' then Result := 'DeepMoveC 深腾'
  else if Clean = 'deeplaunch' then Result := 'DeepLaunch 深启'
  else if Clean = 'deepsync' then Result := 'DeepSync 全能同步'
  else if Clean = 'deepfetch' then Result := 'DeepFetch 顺存'
  else if Clean = 'deepcharset' then Result := 'DeepCharset 码到成功'
  else if Clean = 'deepsvg' then Result := 'DeepSVG 深矢'
  else if Clean = 'deepinput' then Result := 'DeepInput 深触'
  else if Clean = 'deeprw' then Result := 'DeepRW 深研'
  else if Clean = 'astold' then Result := 'AsTold 照办'
  else if Clean = 'deepuimap' then Result := 'DeepUiMap 复径'
  else if Clean = 'aswish' then Result := 'AsWish 如愿'
  else if Clean = 'reset_board' then Result := 'AI 额度重置实时看板'
  else Result := Clean;
end;

class function TFoundationCommerceClient.CoffeePresetTierLabel(
  AAmountMinor: Int64): string;
begin
  case AAmountMinor of
    98: Result := '0.98 元 · 挂耳';
    498: Result := '4.98 元 · 美式';
    1680: Result := '16.80 元 · 拿铁';
    4980: Result := '49.80 元 · 手冲';
    9800: Result := '98.00 元 · 双份';
    19800: Result := '198.00 元 · 一壶';
    49800: Result := '498.00 元 · 一台';
  else
    Result := Format('%.2f 元', [AAmountMinor / 100.0]);
  end;
end;

class function TFoundationCommerceClient.BuildCoffeeWebUrl(
  const ABaseUrl, AAppId: string): string;
var
  Base, CleanApp: string;
begin
  Base := Trim(ABaseUrl);
  if Base = '' then Base := 'https://deepkit.top';
  while Base.EndsWith('/') do
    Delete(Base, Length(Base), 1);
  CleanApp := LowerCase(Trim(AAppId));
  if IsCanonicalCoffeeAppId(CleanApp) then
    Result := Base + '/coffee?app=' + CleanApp
  else
    Result := Base + '/coffee';
end;

class function TFoundationCommerceClient.ShouldShowAmbientCoffeeEntry(
  APureToolMode: Boolean; const AHostAppId: string): Boolean;
begin
  Result := (not APureToolMode) and (LowerCase(Trim(AHostAppId)) <> 'deepinput');
end;

end.
