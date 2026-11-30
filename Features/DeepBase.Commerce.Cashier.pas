unit DeepBase.Commerce.Cashier;

{ ============================================================================
  DeepBase.Commerce.Cashier - Thinnest desktop cashier protocol

  Description:
    One place for the desktop checkout interaction every Deep-series product
    repeats: create the order, show the WeChat Native QR code, poll the order
    until the phone finishes paying, survive a restart in the middle, and take
    an offline activation code when the network is unavailable.

    What this unit deliberately does NOT do:
      - It never decides whether a payment succeeded. The server is the only
        party that can turn a payment into an order status; the client just
        reads the order. A local boolean, file or screenshot can never produce
        a paid state (DC-COLLECT C04).
      - It never decides whether an entitlement is usable. That is the signed
        snapshot's job (see DeepBase.Commerce.EntitlementGate).

    Pending-order recovery:
      An order created but not paid is written to a small JSON file next to the
      host's other state. On the next start, ResumePendingOrders re-polls each
      entry so a user who paid on the phone and then closed the app still gets
      the entitlement without handing back any receipt file (C05).

    Order-creation idempotency:
      The backend order route carries no Idempotency-Key, so a second click
      would open a second order. StartPurchase therefore reuses a still-open
      order recorded for the same (app, user, product) inside the pending
      window, and stamps a deterministic request_key into the record. The
      payment-intent route does accept an idempotency key, so the same key is
      reused there.

  Version: 1.0
  Date: 2026-11-27
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  System.DateUtils,
  System.Generics.Collections,
  DeepBase.Commerce.Types,
  DeepBase.Commerce.SafeClient,
  DeepBase.Commerce.JsonUtil,
  DeepBase.Crypto.Hash,
  DeepBase.Unlock;

type
  /// <summary>
  /// Cashier-visible state. Mirrors the states the customer must be able to
  /// tell apart in the UI: waiting, in-flight, paid-but-not-yet-granted,
  /// granted, failed, refunded. ccsPendingConfirmation is for unknown provider
  /// states:核实中, never prompt the user to pay again (WO-DC-20261130-183).
  /// </summary>
  TCommerceCashierState = (
    ccsIdle,
    ccsPendingPayment,
    ccsPaying,
    ccsPendingConfirmation,
    ccsPaidPendingDelivery,
    ccsDelivered,
    ccsFailed,
    ccsRefunded,
    ccsCancelled
  );

  /// <summary>
  /// A single checkout attempt. Ok is False for any refusal (server error,
  /// network loss, unknown order) and then State stays ccsIdle while
  /// ErrorCode/ErrorMessage carry the reason.
  /// </summary>
  TCommerceCashierResult = record
    Ok: Boolean;
    State: TCommerceCashierState;
    OrderId: string;
    ProductId: string;
    AmountMinor: Int64;
    Currency: string;
    QRCodeData: string;
    PayUrl: string;
    /// <summary>True when this result came from a pending order, not a new one.</summary>
    Reused: Boolean;
    ErrorCode: string;
    ErrorMessage: string;
  end;

  TCommerceCashierConfig = record
    AppId: string;
    UserId: string;
    DeviceId: string;
    /// <summary>Where unfinished orders are remembered. Empty disables persistence.</summary>
    PendingStorePath: string;
    /// <summary>How long an unpaid order stays reusable before a new one is opened.</summary>
    PendingTtlMinutes: Integer;
    PollIntervalMs: Integer;
    PollTimeoutMs: Integer;
    /// <summary>Unlock product code for offline activation codes. Empty disables redemption.</summary>
    UnlockProductCode: string;
    class function Create(const AAppId, AUserId, ADeviceId: string): TCommerceCashierConfig; static;
  end;

  /// <summary>
  /// Resolves whether a paid order's entitlement is already usable. Receives the
  /// purchased product id, not an entitlement code: only the host knows how its
  /// SKUs map to entitlement codes (deepinput_1y -> deepinput_pro). The host
  /// wires this to the signed-snapshot gate, so the cashier can move an order
  /// from paid-pending-delivery to delivered without reading any unsigned API.
  /// </summary>
  TCommerceEntitlementProbe = reference to function(
    const AProductId: string): Boolean;

  /// <summary>
  /// Host hook invoked when an order reaches paid state, before the entitlement
  /// probe: refresh the signed snapshot so the probe judges fresh data.
  /// </summary>
  TCommerceSnapshotRefresher = reference to procedure;

  TCommerceCashier = class
  private
    FSafeClient: TDeepKitSafeClient;
    FConfig: TCommerceCashierConfig;
    FProbe: TCommerceEntitlementProbe;
    FRefreshSnapshot: TCommerceSnapshotRefresher;
    FPending: TList<TJSONObject>;
    FLastQRCodeData: string;
    FLastPayUrl: string;

    function LoadPending: Boolean;
    procedure SavePending;
    function FindReusablePending(const AProductId: string;
      out AIndex: Integer): Boolean;
    function FindPendingIndexByRequestKey(const ARequestKey: string): Integer;
    procedure BindPendingOrder(const ARequestKey, AOrderId: string);
    procedure RemovePending(AIndex: Integer);
    procedure UpsertPending(const AOrderId, AProductId, ARequestKey: string;
      AState: TCommerceCashierState);
    procedure TouchPending(const AOrderId: string; AState: TCommerceCashierState);
    function RequestKeyFor(const AProductId: string): string;
    function MapOrderState(const AOrder: TDeepKitOrder;
      const AProductId: string): TCommerceCashierState;
    function PendingIndex(const AOrderId: string): Integer;
  public
    constructor Create(ASafeClient: TDeepKitSafeClient;
      const AConfig: TCommerceCashierConfig);
    destructor Destroy; override;

    /// <summary>
    /// Open (or reuse) an order and obtain a Native QR code for it. On success
    /// LastQRCodeData holds the string the QR renderer must encode.
    /// </summary>
    function StartPurchase(const AProductId: string;
      out AResult: TCommerceCashierResult): Boolean;

    /// <summary>Read the order once and translate it into a cashier state.</summary>
    function PollOnce(const AOrderId: string;
      out AResult: TCommerceCashierResult): Boolean;

    /// <summary>
    /// Poll until the order reaches a terminal state or PollTimeoutMs elapses.
    /// Returns False on timeout with State still non-terminal - the caller keeps
    /// the pending record and may resume later.
    /// </summary>
    function AwaitPayment(const AOrderId: string;
      out AResult: TCommerceCashierResult): Boolean;

    /// <summary>
    /// Re-poll every unfinished order left by a previous run. Returns how many
    /// reached a terminal state; failures stay in the store for the next start.
    /// </summary>
    function ResumePendingOrders(out AResults: TArray<TCommerceCashierResult>): Integer;

    /// <summary>
    /// Redeem a pasted offline activation code. Validation is local and never
    /// raises: an unparsable or expired code comes back as Ok=False.
    /// </summary>
    function RedeemOfflineCode(const ACode: string;
      out AResult: TCommerceCashierResult): Boolean;

    /// <summary>Number of unfinished orders currently remembered.</summary>
    function PendingCount: Integer;

    /// <summary>Drops the pending record for an order (used after delivery).</summary>
    procedure Forget(const AOrderId: string);

    property LastQRCodeData: string read FLastQRCodeData;
    property LastPayUrl: string read FLastPayUrl;
    /// <summary>
    /// Host-supplied check that an order's entitlement is already usable. Without
    /// it a paid order stays in paid-pending-delivery instead of claiming delivery.
    /// </summary>
    property EntitlementProbe: TCommerceEntitlementProbe read FProbe write FProbe;
    /// <summary>Host hook refreshing the signed snapshot before a paid-order probe.</summary>
    property SnapshotRefresher: TCommerceSnapshotRefresher
      read FRefreshSnapshot write FRefreshSnapshot;
  end;

/// <summary>
/// Opens the unified matrix donation page for an app id. The app id must
/// already be canonical lowercase [a-z0-9_] — no normalization, so a host
/// bug fails fast here instead of silently hitting the wrong page; returns
/// False (no shell call) on any invalid input.
/// </summary>
function OpenCoffeeDonatePage(const AAppId: string): Boolean;

/// <summary>Stable string form of a cashier state, for logs and UI switch.</summary>
function CommerceCashierStateToStr(AState: TCommerceCashierState): string;

implementation

uses
{$IFDEF MSWINDOWS}
  Winapi.Windows, Winapi.ShellAPI;
{$ENDIF}

const
  SStoreSchemaVersion = 1;
  SStoreOrders = 'orders';
  SStoreSchema = 'schema_version';
  SFieldOrderId = 'order_id';
  SFieldProductId = 'product_id';
  SFieldRequestKey = 'request_key';
  SFieldState = 'state';
  SFieldCreatedAt = 'created_at';
  SFieldLastPolledAt = 'last_polled_at';
  SFieldPollAttempts = 'poll_attempts';
  SFieldAppId = 'app_id';
  SFieldUserId = 'user_id';
  SFieldDeviceId = 'device_id';

  SCoffeeDonateUrl = 'https://deepkit.top/coffee?app=%s';

  SErrNoClient = 'cashier_no_client';
  SErrOrderFailed = 'order_create_failed';
  SErrIntentFailed = 'payment_intent_failed';
  SErrOrderUnknown = 'order_unknown';
  SErrTimeout = 'payment_timeout';
  SErrUnlockDisabled = 'offline_code_disabled';
  SErrUnlockRejected = 'offline_code_rejected';

class function TCommerceCashierConfig.Create(const AAppId, AUserId,
  ADeviceId: string): TCommerceCashierConfig;
begin
  Result.AppId := AAppId;
  Result.UserId := AUserId;
  Result.DeviceId := ADeviceId;
  Result.PendingStorePath := '';
  // 24h: long enough that a user who pays hours later still lands on the same
  // order, short enough that an abandoned QR never blocks a fresh price.
  Result.PendingTtlMinutes := 24 * 60;
  Result.PollIntervalMs := 1500;
  Result.PollTimeoutMs := 120000;
  Result.UnlockProductCode := '';
end;

function CommerceCashierStateToStr(AState: TCommerceCashierState): string;
begin
  case AState of
    ccsPendingPayment: Result := 'pending_payment';
    ccsPaying: Result := 'paying';
    ccsPendingConfirmation: Result := 'pending_confirmation';
    ccsPaidPendingDelivery: Result := 'paid_pending_delivery';
    ccsDelivered: Result := 'delivered';
    ccsFailed: Result := 'failed';
    ccsRefunded: Result := 'refunded';
    ccsCancelled: Result := 'cancelled';
  else
    Result := 'idle';
  end;
end;

function CashierStateFromStr(const AValue: string): TCommerceCashierState;
begin
  if AValue = 'pending_payment' then
    Result := ccsPendingPayment
  else if AValue = 'paying' then
    Result := ccsPaying
  else if AValue = 'pending_confirmation' then
    Result := ccsPendingConfirmation
  else if AValue = 'paid_pending_delivery' then
    Result := ccsPaidPendingDelivery
  else if AValue = 'delivered' then
    Result := ccsDelivered
  else if AValue = 'failed' then
    Result := ccsFailed
  else if AValue = 'refunded' then
    Result := ccsRefunded
  else if AValue = 'cancelled' then
    Result := ccsCancelled
  else
    Result := ccsIdle;
end;

function IsTerminalState(AState: TCommerceCashierState): Boolean;
begin
  Result := AState in [ccsDelivered, ccsFailed, ccsRefunded];
end;

{ TCommerceCashier }

constructor TCommerceCashier.Create(ASafeClient: TDeepKitSafeClient;
  const AConfig: TCommerceCashierConfig);
begin
  inherited Create;
  FSafeClient := ASafeClient;
  FConfig := AConfig;
  FPending := TList<TJSONObject>.Create;
  LoadPending;
end;

destructor TCommerceCashier.Destroy;
var
  Item: TJSONObject;
begin
  for Item in FPending do
    Item.Free;
  FPending.Free;
  inherited;
end;

function TCommerceCashier.PendingCount: Integer;
begin
  Result := FPending.Count;
end;

function TCommerceCashier.RequestKeyFor(const AProductId: string): string;
begin
  // Deterministic per (app, user, product): a retried click inside the pending
  // window resolves to the same key, so the record is reused rather than
  // duplicated. The window itself is what bounds reuse in time.
  Result := 'ord_' + Copy(THashUtils.SHA256(
    FConfig.AppId + '|' + FConfig.UserId + '|' + AProductId), 1, 32);
end;

function TCommerceCashier.LoadPending: Boolean;
var
  Data: TJSONValue;
  Root: TJSONObject;
  Arr: TJSONArray;
  Item: TJSONValue;
  Rec: TJSONObject;
  CopyObj: TJSONObject;
begin
  Result := False;
  if (FConfig.PendingStorePath = '') or (not FileExists(FConfig.PendingStorePath)) then
    Exit;
  try
    Data := TJSONObject.ParseJSONValue(TFile.ReadAllText(FConfig.PendingStorePath));
  except
    // A corrupt store must not stop the host from starting: forget it and
    // carry on with an empty pending list.
    Exit;
  end;
  if not (Data is TJSONObject) then
  begin
    Data.Free;
    Exit;
  end;
  Root := TJSONObject(Data);
  try
    Arr := Root.GetValue<TJSONArray>(SStoreOrders);
    if Arr = nil then
      Exit;
    for Item in Arr do
    begin
      if not (Item is TJSONObject) then
        Continue;
      Rec := TJSONObject(Item);
      // 记录按 (app, user, device) 绑定：换身份启动时旧记录不参与补领；
      // 终态记录上次已呈现，也不再次自动补领。
      if (JsonValueAsString(Rec, SFieldAppId, '') <> '') and
        (JsonValueAsString(Rec, SFieldAppId, '') <> FConfig.AppId) then
        Continue;
      if (JsonValueAsString(Rec, SFieldUserId, '') <> '') and
        (JsonValueAsString(Rec, SFieldUserId, '') <> FConfig.UserId) then
        Continue;
      if (JsonValueAsString(Rec, SFieldDeviceId, '') <> '') and
        (JsonValueAsString(Rec, SFieldDeviceId, '') <> FConfig.DeviceId) then
        Continue;
      if IsTerminalState(CashierStateFromStr(JsonValueAsString(Rec, SFieldState, ''))) then
        Continue;
      CopyObj := TJSONObject(Rec.Clone);
      FPending.Add(CopyObj);
    end;
    Result := True;
  finally
    Root.Free;
  end;
end;

procedure TCommerceCashier.SavePending;
var
  Root: TJSONObject;
  Arr: TJSONArray;
  Item: TJSONObject;
begin
  if FConfig.PendingStorePath = '' then
    Exit;
  Root := TJSONObject.Create;
  try
    Root.AddPair(SStoreSchema, TJSONNumber.Create(SStoreSchemaVersion));
    Arr := TJSONArray.Create;
    for Item in FPending do
      Arr.AddElement(TJSONObject(Item.Clone));
    Root.AddPair(SStoreOrders, Arr);
    // 原子落盘：半截 JSON 会被 LoadPending 整体丢弃，等于丢失付费恢复线索。
    AtomicWriteText(FConfig.PendingStorePath, Root.ToJSON);
  finally
    Root.Free;
  end;
end;

function TCommerceCashier.PendingIndex(const AOrderId: string): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to FPending.Count - 1 do
    if JsonValueAsString(FPending[I], SFieldOrderId, '') = AOrderId then
      Exit(I);
end;

function TCommerceCashier.FindReusablePending(const AProductId: string;
  out AIndex: Integer): Boolean;
var
  I: Integer;
  Item: TJSONObject;
  CreatedAt: TDateTime;
  State: TCommerceCashierState;
begin
  Result := False;
  AIndex := -1;
  for I := 0 to FPending.Count - 1 do
  begin
    Item := FPending[I];
    if JsonValueAsString(Item, SFieldProductId, '') <> AProductId then
      Continue;
    State := CashierStateFromStr(JsonValueAsString(Item, SFieldState, ''));
    if IsTerminalState(State) then
      Continue;
    if not TryISO8601ToDate(JsonValueAsString(Item, SFieldCreatedAt, ''),
      CreatedAt, True) then
      Continue;
    // Stored timestamps are UTC instants; compare against the same frame.
    if IncMinute(CreatedAt, FConfig.PendingTtlMinutes) < CommerceNowUtc then
      Continue;
    AIndex := I;
    Exit(True);
  end;
end;

procedure TCommerceCashier.UpsertPending(const AOrderId, AProductId,
  ARequestKey: string; AState: TCommerceCashierState);
var
  Index: Integer;
  Item: TJSONObject;
begin
  Index := PendingIndex(AOrderId);
  if Index < 0 then
  begin
    Item := TJSONObject.Create;
    Item.AddPair(SFieldOrderId, AOrderId);
    Item.AddPair(SFieldProductId, AProductId);
    Item.AddPair(SFieldRequestKey, ARequestKey);
    Item.AddPair(SFieldAppId, FConfig.AppId);
    Item.AddPair(SFieldUserId, FConfig.UserId);
    Item.AddPair(SFieldDeviceId, FConfig.DeviceId);
    Item.AddPair(SFieldState, CommerceCashierStateToStr(AState));
    Item.AddPair(SFieldCreatedAt, DateToISO8601(CommerceNowUtc, True));
    Item.AddPair(SFieldLastPolledAt, '');
    Item.AddPair(SFieldPollAttempts, TJSONNumber.Create(0));
    FPending.Add(Item);
  end
  else
    TouchPending(AOrderId, AState);
  SavePending;
end;

procedure TCommerceCashier.TouchPending(const AOrderId: string;
  AState: TCommerceCashierState);
var
  Index: Integer;
  Item: TJSONObject;
  Attempts: Integer;
begin
  Index := PendingIndex(AOrderId);
  if Index < 0 then
    Exit;
  Item := FPending[Index];
  Attempts := JsonValueAsInt(Item, SFieldPollAttempts, 0) + 1;
  Item.RemovePair(SFieldState).Free;
  Item.AddPair(SFieldState, CommerceCashierStateToStr(AState));
  Item.RemovePair(SFieldLastPolledAt).Free;
  Item.AddPair(SFieldLastPolledAt,
    DateToISO8601(CommerceNowUtc, True));
  Item.RemovePair(SFieldPollAttempts).Free;
  Item.AddPair(SFieldPollAttempts, TJSONNumber.Create(Attempts));
  SavePending;
end;

procedure TCommerceCashier.RemovePending(AIndex: Integer);
begin
  if (AIndex < 0) or (AIndex >= FPending.Count) then
    Exit;
  FPending[AIndex].Free;
  FPending.Delete(AIndex);
  SavePending;
end;

procedure TCommerceCashier.Forget(const AOrderId: string);
begin
  RemovePending(PendingIndex(AOrderId));
end;

function TCommerceCashier.MapOrderState(const AOrder: TDeepKitOrder;
  const AProductId: string): TCommerceCashierState;
begin
  case AOrder.Status of
    cosCreated:
      Result := ccsPendingPayment;
    cosPaying:
      Result := ccsPaying;
    cosPaid:
      begin
        // 先让宿主刷新已签快照（可能离线缓存仍旧），再问探针；探针只认签名数据。
        if Assigned(FRefreshSnapshot) then
        try
          FRefreshSnapshot;
        except
        end;
        if Assigned(FProbe) and (AProductId <> '') and FProbe(AProductId) then
          Result := ccsDelivered
        else
          Result := ccsPaidPendingDelivery;
      end;
    cosClosed, cosFailed:
      Result := ccsFailed;
    cosRefunded:
      Result := ccsRefunded;
  else
    Result := ccsPendingPayment;
  end;
end;

function TCommerceCashier.FindPendingIndexByRequestKey(
  const ARequestKey: string): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to FPending.Count - 1 do
    if JsonValueAsString(FPending[I], SFieldRequestKey, '') = ARequestKey then
      Exit(I);
end;

procedure TCommerceCashier.BindPendingOrder(const ARequestKey,
  AOrderId: string);
var
  Index: Integer;
  Item: TJSONObject;
begin
  if (ARequestKey = '') or (AOrderId = '') then
    Exit;
  Index := FindPendingIndexByRequestKey(ARequestKey);
  if Index < 0 then
    Exit;
  Item := FPending[Index];
  Item.RemovePair(SFieldOrderId).Free;
  Item.AddPair(SFieldOrderId, AOrderId);
  SavePending;
end;

function TCommerceCashier.StartPurchase(const AProductId: string;
  out AResult: TCommerceCashierResult): Boolean;
var
  Index: Integer;
  Item: TJSONObject;
  RequestKey, OrderId: string;
  Intent: TCommercePaymentIntent;
  Reused: Boolean;
begin
  AResult := Default(TCommerceCashierResult);
  AResult.ProductId := AProductId;
  Result := False;
  if FSafeClient = nil then
  begin
    AResult.ErrorCode := SErrNoClient;
    AResult.ErrorMessage := 'cashier requires a SafeClient';
    Exit;
  end;

  Reused := FindReusablePending(AProductId, Index);
  if Reused then
  begin
    Item := FPending[Index];
    OrderId := JsonValueAsString(Item, SFieldOrderId, '');
    RequestKey := JsonValueAsString(Item, SFieldRequestKey, '');
    // 空 order_id 的记录是上次创建中途断掉的尝试：用同一 request_key 重新下单，
    // 服务端幂等键保证拿回同一张订单而不是开出第二张。
    if OrderId = '' then
    begin
      try
        var Order := FSafeClient.CreateOrder(FConfig.UserId, FConfig.AppId,
          AProductId, RequestKey);
        OrderId := Order.OrderId;
        AResult.AmountMinor := Order.AmountMinor;
        AResult.Currency := Order.Currency;
      except
        on E: Exception do
        begin
          AResult.ErrorCode := SErrOrderFailed;
          AResult.ErrorMessage := E.Message;
          Exit;
        end;
      end;
      if OrderId = '' then
      begin
        AResult.ErrorCode := SErrOrderFailed;
        AResult.ErrorMessage := 'server returned no order_id';
        Exit;
      end;
      BindPendingOrder(RequestKey, OrderId);
    end;
  end
  else
  begin
    RequestKey := RequestKeyFor(AProductId);
    // 网络下单前先落 request_key：进程若在「服务端已建单、客户端未记下」之间
    // 崩溃，下次启动仍能用同一幂等键找回同一张订单。
    UpsertPending('', AProductId, RequestKey, ccsPendingPayment);
    try
      var Order := FSafeClient.CreateOrder(FConfig.UserId, FConfig.AppId,
        AProductId, RequestKey);
      OrderId := Order.OrderId;
      AResult.AmountMinor := Order.AmountMinor;
      AResult.Currency := Order.Currency;
      BindPendingOrder(RequestKey, OrderId);
    except
      on E: Exception do
      begin
        // 没拿到订单号就无恢复线索可言：撤掉预落记录，错误交给 UI。
        RemovePending(FindPendingIndexByRequestKey(RequestKey));
        AResult.ErrorCode := SErrOrderFailed;
        AResult.ErrorMessage := E.Message;
        Exit;
      end;
    end;
    if OrderId = '' then
    begin
      RemovePending(FindPendingIndexByRequestKey(RequestKey));
      AResult.ErrorCode := SErrOrderFailed;
      AResult.ErrorMessage := 'server returned no order_id';
      Exit;
    end;
  end;

  try
    Intent := FSafeClient.CreatePaymentIntent(OrderId, cppWeChatPay, cpcNative,
      '', 'pay_' + OrderId);
  except
    on E: Exception do
    begin
      // The order exists but has no intent yet: keep it pending so a retry
      // reuses it instead of opening a second order.
      UpsertPending(OrderId, AProductId, RequestKey, ccsPendingPayment);
      AResult.OrderId := OrderId;
      AResult.ErrorCode := SErrIntentFailed;
      AResult.ErrorMessage := E.Message;
      Exit;
    end;
  end;

  if not Intent.Success then
  begin
    UpsertPending(OrderId, AProductId, RequestKey, ccsPendingPayment);
    AResult.OrderId := OrderId;
    AResult.ErrorCode := SErrIntentFailed;
    AResult.ErrorMessage := Intent.ErrorMessage;
    Exit;
  end;

  FLastQRCodeData := Intent.QRCodeData;
  FLastPayUrl := Intent.PayUrl;
  AResult.Ok := True;
  AResult.OrderId := OrderId;
  AResult.QRCodeData := Intent.QRCodeData;
  AResult.PayUrl := Intent.PayUrl;
  AResult.Reused := Reused;
  AResult.State := ccsPendingPayment;
  UpsertPending(OrderId, AProductId, RequestKey, ccsPendingPayment);
  Result := True;
end;

function TCommerceCashier.PollOnce(const AOrderId: string;
  out AResult: TCommerceCashierResult): Boolean;
var
  Index: Integer;
  ProductId: string;
  Order: TDeepKitOrder;
  State: TCommerceCashierState;
begin
  AResult := Default(TCommerceCashierResult);
  AResult.OrderId := AOrderId;
  Result := False;
  if FSafeClient = nil then
  begin
    AResult.ErrorCode := SErrNoClient;
    Exit;
  end;
  try
    Order := FSafeClient.GetOrder(AOrderId);
  except
    on E: Exception do
    begin
      AResult.ErrorCode := SErrOrderUnknown;
      AResult.ErrorMessage := E.Message;
      Exit;
    end;
  end;

  Index := PendingIndex(AOrderId);
  ProductId := '';
  if Index >= 0 then
    ProductId := JsonValueAsString(FPending[Index], SFieldProductId, '');

  State := MapOrderState(Order, ProductId);
  AResult.Ok := True;
  AResult.State := State;
  AResult.ProductId := ProductId;
  AResult.AmountMinor := Order.AmountMinor;
  AResult.Currency := Order.Currency;

  if Index >= 0 then
  begin
    if State = ccsDelivered then
      RemovePending(Index)
    else
      TouchPending(AOrderId, State);
  end;
  Result := True;
end;

function TCommerceCashier.AwaitPayment(const AOrderId: string;
  out AResult: TCommerceCashierResult): Boolean;
var
  Waited: Integer;
  SleepMs: Integer;
begin
  Waited := 0;
  AResult := Default(TCommerceCashierResult);
  while Waited < FConfig.PollTimeoutMs do
  begin
    if PollOnce(AOrderId, AResult) and IsTerminalState(AResult.State) then
      Exit(True);
    SleepMs := FConfig.PollIntervalMs;
    if SleepMs <= 0 then
      SleepMs := 1000;
    Sleep(SleepMs);
    Inc(Waited, SleepMs);
  end;
  if AResult.OrderId = '' then
    AResult.OrderId := AOrderId;
  AResult.Ok := False;
  AResult.ErrorCode := SErrTimeout;
  AResult.ErrorMessage := 'payment not confirmed before timeout';
  Result := False;
end;

function TCommerceCashier.ResumePendingOrders(
  out AResults: TArray<TCommerceCashierResult>): Integer;
var
  Snapshot: TArray<string>;
  I, Resolved: Integer;
  Item: TJSONObject;
  One: TCommerceCashierResult;
begin
  SetLength(AResults, 0);
  Resolved := 0;
  // Snapshot the ids first: PollOnce mutates the pending list on delivery.
  SetLength(Snapshot, FPending.Count);
  for I := 0 to FPending.Count - 1 do
  begin
    Item := FPending[I];
    // 终态记录（上次已呈现的失败/退款）不再重复补领。
    if IsTerminalState(CashierStateFromStr(JsonValueAsString(Item, SFieldState, ''))) then
      Continue;
    Snapshot[I] := JsonValueAsString(Item, SFieldOrderId, '');
  end;
  for I := 0 to Length(Snapshot) - 1 do
  begin
    if Snapshot[I] = '' then
      Continue;
    if not PollOnce(Snapshot[I], One) then
      Continue;
    AResults := AResults + [One];
    if IsTerminalState(One.State) then
      Inc(Resolved);
  end;
  Result := Resolved;
end;

function TCommerceCashier.RedeemOfflineCode(const ACode: string;
  out AResult: TCommerceCashierResult): Boolean;
var
  Unlock: TDeepBaseUnlock;
  Info: TUnlockInfo;
begin
  AResult := Default(TCommerceCashierResult);
  AResult.State := ccsIdle;
  Result := False;
  if FConfig.UnlockProductCode = '' then
  begin
    AResult.ErrorCode := SErrUnlockDisabled;
    AResult.ErrorMessage := 'offline activation codes are not configured for this product';
    Exit;
  end;
  if Trim(ACode) = '' then
  begin
    AResult.ErrorCode := SErrUnlockRejected;
    AResult.ErrorMessage := 'empty activation code';
    Exit;
  end;

  Unlock := TDeepBaseUnlock.Create(FConfig.UnlockProductCode);
  try
    // ApplyCode both validates and persists the level, and refuses to lower an
    // already higher level. Nothing here touches the commerce ledger: an
    // offline code grants a local unlock level, never a paid order.
    if not Unlock.ApplyCode(Trim(ACode), Info) then
    begin
      AResult.ErrorCode := SErrUnlockRejected;
      AResult.ErrorMessage := 'activation code rejected or already superseded';
      Exit;
    end;
  finally
    Unlock.Free;
  end;

  AResult.Ok := True;
  AResult.State := ccsDelivered;
  AResult.ProductId := FConfig.AppId;
  Result := True;
end;

function OpenCoffeeDonatePage(const AAppId: string): Boolean;
var
  AppId: string;
  I: Integer;
begin
  Result := False;
  AppId := Trim(AAppId);
  if (AppId = '') or (Length(AppId) > 64) then
    Exit;
  for I := 1 to Length(AppId) do
    if not CharInSet(AppId[I], ['a'..'z', '0'..'9', '_']) then
      Exit;
{$IFDEF MSWINDOWS}
  Result := ShellExecute(0, 'open',
    PChar(Format(SCoffeeDonateUrl, [AppId])), nil, nil, SW_SHOWNORMAL) > 32;
{$ENDIF}
end;

end.
