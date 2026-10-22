{ ============================================================================
  DeepBase.Judge.Types - Non-visual envelope for provider judging results

  Scope discipline (WO-20261018-HB-JUDGE-001 WP0 §4 / R-04):
  This unit is a TRANSPORT-AND-LIFECYCLE envelope only. It deliberately does
  NOT define any decision primitive schema, does not interpret probability,
  and does not model abstention semantics: the IDecisionModel language-neutral
  contract (Binary/Choice/Ordinal, selected_signal, evidence_refs) remains
  code-prohibited this round (EHAI-HACI-Implementation-Mapping §二 row 3).
  Model output is carried verbatim; judgement content stays with the provider,
  authorization stays with the product-side domain gate.

  No VCL/FMX dependency: Core layer, console-compilable.

  Time convention: every *Utc field is TRUE UTC (DbJudgeUtcNow), never the
  local wall clock. Tests must not fake this by changing the system timezone;
  they compare against TTimeZone.Local.ToUniversalTime(Readable now).
  ============================================================================ }

unit DeepBase.Judge.Types;

interface

uses
  System.SysUtils,
  System.Generics.Collections,
  System.DateUtils,
  DeepBase.EHAI.Types;

type
  /// Transport-level outcome only. Content-level "no reliable candidates" and
  /// similar states remain in HB/EHAI (csNoReliableCandidates /
  /// TEhaiCandidateSpace.SetNoReliableCandidates); not redefined here.
  TDbJudgeStatusCode = (
    jsOk,                // provider returned a result payload
    jsTimeout,           // provider did not answer within the request timeout
    jsCancelled,         // cancelled before completion (by generation supersede or explicit cancel)
    jsTransportError,    // transport/infrastructure failure (no judgement claim at all)
    jsProviderRejected   // provider refused; verbatim reason carried in ProviderReasonCode
  );

  /// Versioned identity of the judging question. All three parts are needed to
  /// make a historical conclusion re-checkable against what was actually asked.
  TDbJudgeQuestionRef = record
    QuestionId: string;
    QuestionVersion: string;
    CriteriaVersion: string;
    class function Create(const AQuestionId, AQuestionVersion, ACriteriaVersion: string): TDbJudgeQuestionRef; static;
    function IsValid: Boolean;
    function IsSameQuestion(const AOther: TDbJudgeQuestionRef): Boolean;
  end;

  /// Immutable (or versioned) reference to what was judged. A conclusion is
  /// only recoverable if the judged content can be pinned; an unversioned
  /// reference is flagged by IsResolvable = False so callers cannot silently
  /// treat it as pinned.
  /// Identity rule (BUG-475): BOTH legitimate locating modes count. Same
  /// object + same version token is NOT enough when a snapshot id is kept:
  /// a snapshot-only change must invalidate an in-flight answer too.
  TDbJudgeInputRef = record
    ObjectRef: string;    // stable object identity (NodeId / ChangeSetId / ContactId ...)
    VersionToken: string; // immutable version/snapshot token; '' = unversioned
    SnapshotId: string;   // resolvable snapshot reference; '' = none kept
    class function Create(const AObjectRef, AVersionToken, ASnapshotId: string): TDbJudgeInputRef; static;
    function IsResolvable: Boolean;
    function IsSameVersion(const AOther: TDbJudgeInputRef): Boolean;
  end;

  /// Opaque option label for the provider. Core never scores or ranks options.
  /// (Field is OptionLabel, not Label: `label` is a Delphi reserved word.)
  TDbJudgeOptionItem = record
    OptionId: string;
    OptionLabel: string;
    class function Create(const AOptionId, ALabel: string): TDbJudgeOptionItem; static;
  end;

  /// Full request snapshot. Correlation is by RequestId + Question + Input;
  /// everything needed to re-run the judgement later is inside this record.
  TDbJudgeRequest = record
    RequestId: string;
    Question: TDbJudgeQuestionRef;
    Options: TArray<TDbJudgeOptionItem>;
    Input: TDbJudgeInputRef;
    Context: TEhaiContextBinding;
    ActorIdentity: string;
    TimeoutMs: Integer;
    RequestedAtUtc: TDateTime;
    class function Create(const ARequestId: string;
      const AQuestion: TDbJudgeQuestionRef; const AOptions: TArray<TDbJudgeOptionItem>;
      const AInput: TDbJudgeInputRef; const AContext: TEhaiContextBinding;
      const AActorIdentity: string; ATimeoutMs: Integer = 0): TDbJudgeRequest; static;
    function IsValid: Boolean;
  end;

  /// Verbatim provider result. RawPayload is the provider-original response
  /// (caller is responsible for having desensitized inputs per R-07). Core
  /// must not parse, merge or re-score it.
  TDbJudgeRawResult = record
    Status: TDbJudgeStatusCode;
    ProviderReasonCode: string; // verbatim, only meaningful for jsProviderRejected
    ProviderId: string;
    ModelId: string;
    ModelVersion: string;
    PrimitiveTag: string;       // provider-declared tag; Core does not interpret
    RawPayload: string;
    PayloadMediaType: string;
    CapturedAtUtc: TDateTime;
    class function CreateOk(const AProviderId, AModelId, AModelVersion,
      APrimitiveTag, ARawPayload, APayloadMediaType: string): TDbJudgeRawResult; static;
    class function CreateFailure(AStatus: TDbJudgeStatusCode;
      const AProviderId, AModelId, AModelVersion, AReasonCode: string): TDbJudgeRawResult; static;
    function IsOk: Boolean;
  end;

  /// Independent, strong-typed observation record. Deliberately NOT converted
  /// into TEhaiTraceRecord: a machine observation is not a human interaction
  /// action and the frozen meta-action enum has no such member. Products
  /// reference ObservationId from their own records instead.
  TDbJudgeObservation = record
    ObservationId: string;
    Request: TDbJudgeRequest;    // full correlated request snapshot
    Result: TDbJudgeRawResult;
    Generation: Integer;         // service generation at completion time
    /// R4-B / S02: non-reusable per-service submit sequence of the submission
    /// that produced this observation. Generation alone is REUSABLE (it
    /// restarts at 1 once a request id's registry entries are evicted), so it
    /// cannot distinguish an old cached copy from a fresh retry of the same id.
    /// This sequence never repeats inside one service instance.
    SubmitSequence: Integer;
    /// R4-B / S01: identity of the service instance that produced this
    /// observation. Current applicability is a property of THAT service's
    /// registry, so a copy consulted by any other service must fail closed.
    ServiceInstanceId: Integer;
    RecordedAtUtc: TDateTime;
    Stale: Boolean;              // rejected as stale: kept for audit, never overwrites current
    StaleReason: string;
    class function Create(const AObservationId: string; const ARequest: TDbJudgeRequest;
      const AResult: TDbJudgeRawResult; AGeneration: Integer;
      ASubmitSequence: Integer = 0; AServiceInstanceId: Integer = 0): TDbJudgeObservation; static;
    function IsFresh: Boolean;
  end;

function DbJudgeStatusCodeToStr(AStatus: TDbJudgeStatusCode): string;

/// True UTC "now". The public contract of every *Utc field is UTC; local
/// wall clock (Now) must never be stored in them.
function DbJudgeUtcNow: TDateTime;

/// BUG-476: defensive deep copy of the only managed array (Request.Options).
/// Records copy by value, but a dynamic array field would otherwise be shared
/// by reference, so a caller mutating its original array (or an exported
/// audit record) could rewrite service history. Used at every boundary
/// where a request/observation crosses in or out of a component.
function CloneJudgeRequest(const ARequest: TDbJudgeRequest): TDbJudgeRequest;
function CloneJudgeObservation(const AObservation: TDbJudgeObservation): TDbJudgeObservation;

implementation

function DbJudgeUtcNow: TDateTime;
begin
  // DST-aware local -> UTC conversion; do not subtract a fixed offset.
  Result := TTimeZone.Local.ToUniversalTime(Now);
end;

function CloneJudgeRequest(const ARequest: TDbJudgeRequest): TDbJudgeRequest;
begin
  Result := ARequest;   // record copy (strings are immutable by value semantics)
  Result.Options := Copy(ARequest.Options, 0, Length(ARequest.Options));
end;

function CloneJudgeObservation(const AObservation: TDbJudgeObservation): TDbJudgeObservation;
begin
  Result := AObservation;
  Result.Request := CloneJudgeRequest(AObservation.Request);
end;

function DbJudgeStatusCodeToStr(AStatus: TDbJudgeStatusCode): string;
begin
  case AStatus of
    jsOk:               Result := 'jsOk';
    jsTimeout:          Result := 'jsTimeout';
    jsCancelled:        Result := 'jsCancelled';
    jsTransportError:   Result := 'jsTransportError';
    jsProviderRejected: Result := 'jsProviderRejected';
  else
    Result := 'jsUnknown';
  end;
end;

{ TDbJudgeQuestionRef }

class function TDbJudgeQuestionRef.Create(const AQuestionId, AQuestionVersion,
  ACriteriaVersion: string): TDbJudgeQuestionRef;
begin
  Result.QuestionId := AQuestionId;
  Result.QuestionVersion := AQuestionVersion;
  Result.CriteriaVersion := ACriteriaVersion;
end;

function TDbJudgeQuestionRef.IsValid: Boolean;
begin
  Result := (QuestionId <> '') and (QuestionVersion <> '');
end;

function TDbJudgeQuestionRef.IsSameQuestion(const AOther: TDbJudgeQuestionRef): Boolean;
begin
  Result := SameText(QuestionId, AOther.QuestionId);
end;

{ TDbJudgeInputRef }

class function TDbJudgeInputRef.Create(const AObjectRef, AVersionToken,
  ASnapshotId: string): TDbJudgeInputRef;
begin
  Result.ObjectRef := AObjectRef;
  Result.VersionToken := AVersionToken;
  Result.SnapshotId := ASnapshotId;
end;

function TDbJudgeInputRef.IsResolvable: Boolean;
begin
  Result := (VersionToken <> '') or (SnapshotId <> '');
end;

function TDbJudgeInputRef.IsSameVersion(const AOther: TDbJudgeInputRef): Boolean;
begin
  // BUG-475: the snapshot id is part of the identity, so a reference that is
  // located by snapshot only (no version token) still invalidates on change.
  Result := (ObjectRef = AOther.ObjectRef) and
            (VersionToken = AOther.VersionToken) and
            (SnapshotId = AOther.SnapshotId);
end;

{ TDbJudgeOptionItem }

class function TDbJudgeOptionItem.Create(const AOptionId, ALabel: string): TDbJudgeOptionItem;
begin
  Result.OptionId := AOptionId;
  Result.OptionLabel := ALabel;
end;

{ TDbJudgeRequest }

class function TDbJudgeRequest.Create(const ARequestId: string;
  const AQuestion: TDbJudgeQuestionRef; const AOptions: TArray<TDbJudgeOptionItem>;
  const AInput: TDbJudgeInputRef; const AContext: TEhaiContextBinding;
  const AActorIdentity: string; ATimeoutMs: Integer): TDbJudgeRequest;
begin
  Result.RequestId := ARequestId;
  Result.Question := AQuestion;
  Result.Input := AInput;
  Result.Context := AContext;
  Result.ActorIdentity := AActorIdentity;
  Result.TimeoutMs := ATimeoutMs;
  Result.Options := Copy(AOptions, 0, Length(AOptions));
  Result.RequestedAtUtc := DbJudgeUtcNow;
end;

function TDbJudgeRequest.IsValid: Boolean;
begin
  Result := (RequestId <> '') and Question.IsValid and (Input.ObjectRef <> '') and Context.IsValid;
end;

{ TDbJudgeRawResult }

class function TDbJudgeRawResult.CreateOk(const AProviderId, AModelId, AModelVersion,
  APrimitiveTag, ARawPayload, APayloadMediaType: string): TDbJudgeRawResult;
begin
  Result.Status := jsOk;
  Result.ProviderReasonCode := '';
  Result.ProviderId := AProviderId;
  Result.ModelId := AModelId;
  Result.ModelVersion := AModelVersion;
  Result.PrimitiveTag := APrimitiveTag;
  Result.RawPayload := ARawPayload;
  Result.PayloadMediaType := APayloadMediaType;
  Result.CapturedAtUtc := DbJudgeUtcNow;
end;

class function TDbJudgeRawResult.CreateFailure(AStatus: TDbJudgeStatusCode;
  const AProviderId, AModelId, AModelVersion, AReasonCode: string): TDbJudgeRawResult;
begin
  Result.Status := AStatus;
  Result.ProviderReasonCode := AReasonCode;
  Result.ProviderId := AProviderId;
  Result.ModelId := AModelId;
  Result.ModelVersion := AModelVersion;
  Result.PrimitiveTag := '';
  Result.RawPayload := '';
  Result.PayloadMediaType := '';
  Result.CapturedAtUtc := DbJudgeUtcNow;
end;

function TDbJudgeRawResult.IsOk: Boolean;
begin
  Result := Status = jsOk;
end;

{ TDbJudgeObservation }

class function TDbJudgeObservation.Create(const AObservationId: string;
  const ARequest: TDbJudgeRequest; const AResult: TDbJudgeRawResult;
  AGeneration: Integer; ASubmitSequence: Integer;
  AServiceInstanceId: Integer): TDbJudgeObservation;
begin
  Result.ObservationId := AObservationId;
  Result.Request := CloneJudgeRequest(ARequest);   // history owns its own copy
  Result.Result := AResult;
  Result.Generation := AGeneration;
  Result.SubmitSequence := ASubmitSequence;
  Result.ServiceInstanceId := AServiceInstanceId;
  Result.RecordedAtUtc := DbJudgeUtcNow;
  Result.Stale := False;
  Result.StaleReason := '';
end;

function TDbJudgeObservation.IsFresh: Boolean;
begin
  Result := not Stale;
end;

end.
