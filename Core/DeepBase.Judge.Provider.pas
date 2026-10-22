{ ============================================================================
  DeepBase.Judge.Provider - Replaceable judging provider boundary

  The boundary is transport-level: providers answer with verbatim raw results.
  No SDK, credential or vendor protocol lives here; adapters for real
  providers belong to a separately authorized WP (WP4/WP5) and are registered
  through IDbJudgeProvider, never hard-referenced.

  TDbSimulatedJudgeProvider is a deterministic offline fixture: it exists so
  tests can replay success/negative paths without network or model calls. It
  is NOT a production provider and must not be wired into products.
  ============================================================================ }

unit DeepBase.Judge.Provider;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.SyncObjs,
  DeepBase.Judge.Types;

type
  IDbJudgeProvider = interface
    ['{7B2E5A41-3C6D-4E8F-9A0B-1C2D3E4F5A6B}']
    function GetProviderId: string;
    function GetModelId: string;
    function GetModelVersion: string;
    /// Synchronous transport call. Implementations must return the provider
    /// response verbatim (see TDbJudgeRawResult) or a transport-level failure.
    function Submit(const ARequest: TDbJudgeRequest): TDbJudgeRawResult;
    /// Best-effort cancellation hint; results already returned are handled by
    /// the service generation check, not by this call.
    procedure Cancel(const ARequestId: string);
  end;

  /// Scripted one-shot response: what the simulated provider answers for a
  /// question id. Kept verbatim on purpose (test asserts no interpretation).
  TDbJudgeScriptedResponse = record
    Status: TDbJudgeStatusCode;
    ReasonCode: string;
    PrimitiveTag: string;
    RawPayload: string;
    PayloadMediaType: string;
  end;

  TDbJudgeSimulateEvent = reference to procedure(AContext: TDbJudgeRequest);
  TDbJudgeSimulateCancelEvent = reference to procedure(const ARequestId: string);

  TDbSimulatedJudgeProvider = class(TInterfacedObject, IDbJudgeProvider)
  private
    FProviderId: string;
    FModelId: string;
    FModelVersion: string;
    FScript: TDictionary<string, TDbJudgeScriptedResponse>;
    FRaises: TDictionary<string, string>;
    FSubmitted: TList<TDbJudgeRequest>;
    FCancelled: TStringList;
    FOnSubmit: TDbJudgeSimulateEvent;
    FOnCancel: TDbJudgeSimulateCancelEvent;
    FFixtureLock: TCriticalSection;
    function GetProviderId: string;
    function GetModelId: string;
    function GetModelVersion: string;
  public
    constructor Create(const AProviderId, AModelId, AModelVersion: string);
    destructor Destroy; override;

    procedure ScriptResponse(const AQuestionId: string;
      const APrimitiveTag, ARawPayload, APayloadMediaType: string);
    procedure ScriptFailure(const AQuestionId: string; AStatus: TDbJudgeStatusCode;
      const AReasonCode: string);
    /// Scripts a raise inside Submit: lets a test prove the service converts
    /// a provider crash into a transport-level failure observation instead
    /// of losing the lifecycle.
    procedure ScriptRaise(const AQuestionId: string; const AMessage: string);

    /// Fires inside Submit, before the scripted response is produced: lets a
    /// test mutate service state (context change / cancel) deterministically
    /// to emulate an in-flight race.
    property OnSubmit: TDbJudgeSimulateEvent read FOnSubmit write FOnSubmit;

    /// Fires inside Cancel: lets a test prove the service invokes the
    /// provider outside its own lock (a callback that re-enters the service
    /// must not deadlock, on the cancelling thread).
    property OnCancel: TDbJudgeSimulateCancelEvent read FOnCancel write FOnCancel;

    function Submit(const ARequest: TDbJudgeRequest): TDbJudgeRawResult;
    procedure Cancel(const ARequestId: string);

    function SubmittedCount: Integer;
    function WasCancelled(const ARequestId: string): Boolean;
  end;

implementation

{ TDbSimulatedJudgeProvider }

constructor TDbSimulatedJudgeProvider.Create(const AProviderId, AModelId,
  AModelVersion: string);
begin
  inherited Create;
  FProviderId := AProviderId;
  FModelId := AModelId;
  FModelVersion := AModelVersion;
  FScript := TDictionary<string, TDbJudgeScriptedResponse>.Create;
  FRaises := TDictionary<string, string>.Create;
  FSubmitted := TList<TDbJudgeRequest>.Create;
  FCancelled := TStringList.Create;
  // Guards the fixture's own mutable state so concurrency probes (real
  // threads calling Submit/Cancel simultaneously) cannot corrupt the lists.
  // Callback hooks are deliberately fired OUTSIDE this lock.
  FFixtureLock := TCriticalSection.Create;
end;

destructor TDbSimulatedJudgeProvider.Destroy;
begin
  FFixtureLock.Free;
  FScript.Free;
  FRaises.Free;
  FSubmitted.Free;
  FCancelled.Free;
  inherited;
end;

procedure TDbSimulatedJudgeProvider.ScriptResponse(const AQuestionId: string;
  const APrimitiveTag, ARawPayload, APayloadMediaType: string);
var LResp: TDbJudgeScriptedResponse;
begin
  LResp.Status := jsOk;
  LResp.ReasonCode := '';
  LResp.PrimitiveTag := APrimitiveTag;
  LResp.RawPayload := ARawPayload;
  LResp.PayloadMediaType := APayloadMediaType;
  FFixtureLock.Enter;
  try
    FScript.AddOrSetValue(AQuestionId, LResp);
  finally
    FFixtureLock.Leave;
  end;
end;

procedure TDbSimulatedJudgeProvider.ScriptFailure(const AQuestionId: string;
  AStatus: TDbJudgeStatusCode; const AReasonCode: string);
var LResp: TDbJudgeScriptedResponse;
begin
  LResp.Status := AStatus;
  LResp.ReasonCode := AReasonCode;
  LResp.PrimitiveTag := '';
  LResp.RawPayload := '';
  LResp.PayloadMediaType := '';
  FFixtureLock.Enter;
  try
    FScript.AddOrSetValue(AQuestionId, LResp);
  finally
    FFixtureLock.Leave;
  end;
end;

function TDbSimulatedJudgeProvider.GetProviderId: string;
begin
  Result := FProviderId;
end;

function TDbSimulatedJudgeProvider.GetModelId: string;
begin
  Result := FModelId;
end;

function TDbSimulatedJudgeProvider.GetModelVersion: string;
begin
  Result := FModelVersion;
end;

procedure TDbSimulatedJudgeProvider.ScriptRaise(const AQuestionId: string;
  const AMessage: string);
begin
  FFixtureLock.Enter;
  try
    FRaises.AddOrSetValue(AQuestionId, AMessage);
  finally
    FFixtureLock.Leave;
  end;
end;

function TDbSimulatedJudgeProvider.Submit(const ARequest: TDbJudgeRequest): TDbJudgeRawResult;
var
  LResp: TDbJudgeScriptedResponse;
  LRaiseMsg: string;
  LHasResp, LHasRaise: Boolean;
begin
  FFixtureLock.Enter;
  try
    FSubmitted.Add(ARequest);
  finally
    FFixtureLock.Leave;
  end;

  if Assigned(FOnSubmit) then
    FOnSubmit(ARequest);

  FFixtureLock.Enter;
  try
    LHasRaise := FRaises.TryGetValue(ARequest.Question.QuestionId, LRaiseMsg);
    LHasResp := FScript.TryGetValue(ARequest.Question.QuestionId, LResp);
  finally
    FFixtureLock.Leave;
  end;

  if LHasRaise then
    raise Exception.Create(LRaiseMsg);

  if not LHasResp then
    Exit(TDbJudgeRawResult.CreateFailure(jsTransportError, FProviderId, FModelId,
      FModelVersion, 'no-scripted-response'));

  if LResp.Status <> jsOk then
    Exit(TDbJudgeRawResult.CreateFailure(LResp.Status, FProviderId, FModelId,
      FModelVersion, LResp.ReasonCode));

  Result := TDbJudgeRawResult.CreateOk(FProviderId, FModelId, FModelVersion,
    LResp.PrimitiveTag, LResp.RawPayload, LResp.PayloadMediaType);
end;

procedure TDbSimulatedJudgeProvider.Cancel(const ARequestId: string);
begin
  FFixtureLock.Enter;
  try
    if FCancelled.IndexOf(ARequestId) < 0 then
      FCancelled.Add(ARequestId);
  finally
    FFixtureLock.Leave;
  end;
  // Hook fires outside the fixture lock so the callback may re-enter this
  // provider (and, in the probe, the service) without a fixture deadlock.
  if Assigned(FOnCancel) then
    FOnCancel(ARequestId);
end;

function TDbSimulatedJudgeProvider.SubmittedCount: Integer;
begin
  FFixtureLock.Enter;
  try
    Result := FSubmitted.Count;
  finally
    FFixtureLock.Leave;
  end;
end;

function TDbSimulatedJudgeProvider.WasCancelled(const ARequestId: string): Boolean;
begin
  FFixtureLock.Enter;
  try
    Result := FCancelled.IndexOf(ARequestId) >= 0;
  finally
    FFixtureLock.Leave;
  end;
end;

end.
