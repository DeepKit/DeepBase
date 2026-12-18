{ ============================================================================
  DeepBase.HB.DataState.Types - Structured Data & Empty State Models (US-07)
  
  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Structured data states, qualified counts, verification bases,
               rejection rules (e.g. Unknown + valid 0), and recovery commands.
  ============================================================================ }

unit DeepBase.HB.DataState.Types;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes;

type
  /// <summary>
  /// Exception raised when an invalid data state combination is specified.
  /// </summary>
  EHbInvalidDataStateException = class(Exception);

  /// <summary>
  /// Discrete structural data states. HasData is explicitly represented and
  /// cannot be absorbed or swallowed by empty state enums.
  /// </summary>
  THbDataStateKind = (
    dskUnloaded,          // Data not yet loaded
    dskEmptyRecords,       // Source queried, returned empty
    dskUnsupportedSource,  // Data source capability or protocol not supported
    dskFetchFailed,        // Network / I/O / Query failed
    dskVerifiedEmpty,      // Authoritatively verified as zero records
    dskUnknown,            // Source or query state unknown
    dskHasData             // Normal valid data present
  );

  /// <summary>
  /// Orthogonal request lifecycle distinguishing in-flight loading and explicit user
  /// cancellation from structural empty or verified-empty states.
  /// </summary>
  THbRequestLifecycle = (
    hrlIdle,
    hrlLoading,
    hrlRefreshingWithStale,
    hrlSucceeded,
    hrlCancelled,
    hrlFailed
  );

  /// <summary>
  /// Structured transport / provider failure classification.
  /// </summary>
  THbFailureKind = (
    hfkNone,
    hfkOffline,
    hfkTimeout,
    hfkAuthExpired,
    hfkQuotaOrRateLimit,
    hfkUnsupported,
    hfkEngineError
  );

  /// <summary>
  /// Detailed failure envelope carried orthogonally by THbDataState.
  /// </summary>
  THbFailureDetail = record
    Kind: THbFailureKind;
    DiagnosticCode: string;
    UserMessage: string;
    Retryable: Boolean;
    class function None: THbFailureDetail; static;
    class function Create(AKind: THbFailureKind; const ADiagnosticCode,
      AUserMessage: string; ARetryable: Boolean = True): THbFailureDetail; static;
  end;

  /// <summary>
  /// Qualification category for counts (exact, estimated, bounded, unknown).
  /// </summary>
  THbCountQualification = (
    cqExact,      // Exact known count (including exact 0)
    cqEstimated,  // Approximate count (e.g. ~100)
    cqAtLeast,    // Lower-bound count (e.g. >500)
    cqUnknown     // Unknown count
  );

  /// <summary>
  /// Qualified count structure preserving exact zero, approximations, and unknown.
  /// </summary>
  THbQualifiedCount = record
    HasCount: Boolean;
    Count: Int64;
    Qualification: THbCountQualification;

    class function Exact(V: Int64): THbQualifiedCount; static;
    class function Estimated(V: Int64): THbQualifiedCount; static;
    class function AtLeast(V: Int64): THbQualifiedCount; static;
    class function Unknown: THbQualifiedCount; static;

    function IsZero: Boolean;
    function FormatDisplay: string;
  end;

  /// <summary>
  /// Structured representation of data state, origin references, error diagnosis,
  /// verification basis, and recovery action metadata.
  /// </summary>
  THbDataState = record
    Kind: THbDataStateKind;
    Lifecycle: THbRequestLifecycle;
    Failure: THbFailureDetail;
    QualifiedCount: THbQualifiedCount;
    SourceRef: string;
    Version: string;
    ErrorReason: string;
    VerifiedEmptyBasis: string;
    IsStale: Boolean;
    Title: string;
    Hint: string;
    ActionCaption: string;
    ActionCommandId: string;

    class function CreateUnloaded(const ASourceRef: string = ''): THbDataState; static;
    class function CreateCancelled(const ASourceRef: string = ''): THbDataState; overload; static;
    class function CreateCancelled(const ASourceRef: string;
      const AStaleCount: THbQualifiedCount;
      const AReason: string = ''): THbDataState; overload; static;
    class function CreateCancelled(const ASourceRef, AReason: string): THbDataState; overload; static;
    class function CreateEmptyRecords(const ASourceRef: string = ''): THbDataState; overload; static;
    class function CreateEmptyRecords(const ASourceRef: string;
      const ACount: THbQualifiedCount): THbDataState; overload; static;
    class function CreateUnsupportedSource(const ASourceRef, AReason: string): THbDataState; static;
    class function CreateFetchFailed(const ASourceRef, AReason: string): THbDataState; overload; static;
    class function CreateFetchFailed(const ASourceRef, AReason: string;
      const AStaleCount: THbQualifiedCount;
      AIsStale: Boolean = True): THbDataState; overload; static;
    class function CreateVerifiedEmpty(const ASourceRef, ABasis: string): THbDataState; static;
    class function CreateUnknown(const ASourceRef: string = ''): THbDataState; static;
    class function CreateHasData(const ACount: THbQualifiedCount;
      const ASourceRef: string = ''): THbDataState; static;

    function WithLifecycle(ALifecycle: THbRequestLifecycle): THbDataState;
    function WithFailure(const AFailure: THbFailureDetail): THbDataState;
    procedure Validate;
    function IsEmptyOrError: Boolean;
    function StatusSummary: string;
  end;

implementation

{ THbQualifiedCount }

class function THbQualifiedCount.Exact(V: Int64): THbQualifiedCount;
begin
  Result.HasCount := True;
  Result.Count := V;
  Result.Qualification := cqExact;
end;

class function THbQualifiedCount.Estimated(V: Int64): THbQualifiedCount;
begin
  Result.HasCount := True;
  Result.Count := V;
  Result.Qualification := cqEstimated;
end;

class function THbQualifiedCount.AtLeast(V: Int64): THbQualifiedCount;
begin
  Result.HasCount := True;
  Result.Count := V;
  Result.Qualification := cqAtLeast;
end;

class function THbQualifiedCount.Unknown: THbQualifiedCount;
begin
  Result.HasCount := False;
  Result.Count := 0;
  Result.Qualification := cqUnknown;
end;

function THbQualifiedCount.IsZero: Boolean;
begin
  Result := HasCount and (Count = 0) and (Qualification = cqExact);
end;

function THbQualifiedCount.FormatDisplay: string;
begin
  if not HasCount or (Qualification = cqUnknown) then
    Exit('?');
  case Qualification of
    cqExact:     Result := IntToStr(Count);
    cqEstimated: Result := '~' + IntToStr(Count);
    cqAtLeast:   Result := '>' + IntToStr(Count);
  else
    Result := IntToStr(Count);
  end;
end;

{ THbFailureDetail }

class function THbFailureDetail.None: THbFailureDetail;
begin
  Result := Default(THbFailureDetail);
  Result.Kind := hfkNone;
end;

class function THbFailureDetail.Create(AKind: THbFailureKind;
  const ADiagnosticCode, AUserMessage: string;
  ARetryable: Boolean): THbFailureDetail;
begin
  Result.Kind := AKind;
  Result.DiagnosticCode := ADiagnosticCode;
  Result.UserMessage := AUserMessage;
  Result.Retryable := ARetryable;
end;

{ THbDataState }

class function THbDataState.CreateUnloaded(const ASourceRef: string): THbDataState;
begin
  Result := Default(THbDataState);
  Result.Kind := dskUnloaded;
  Result.Lifecycle := hrlIdle;
  Result.Failure := THbFailureDetail.None;
  Result.QualifiedCount := THbQualifiedCount.Unknown;
  Result.SourceRef := ASourceRef;
  Result.Title := '未加载数据';
  Result.Hint := '点击加载或等待数据源连接';
  Result.ActionCaption := '立即加载';
  Result.ActionCommandId := 'cmd.data.load';
  Result.Validate;
end;

class function THbDataState.CreateCancelled(const ASourceRef: string): THbDataState;
begin
  Result := CreateCancelled(ASourceRef, THbQualifiedCount.Unknown, '');
end;

class function THbDataState.CreateCancelled(const ASourceRef: string;
  const AStaleCount: THbQualifiedCount; const AReason: string): THbDataState;
begin
  Result := Default(THbDataState);
  Result.Kind := dskUnknown;
  Result.Lifecycle := hrlCancelled;
  Result.Failure := THbFailureDetail.None;
  if AStaleCount.HasCount then
  begin
    Result.QualifiedCount := AStaleCount;
    Result.IsStale := True;
  end
  else
    Result.QualifiedCount := THbQualifiedCount.Unknown;
  Result.SourceRef := ASourceRef;
  Result.Title := '已取消加载';
  if Trim(AReason) <> '' then
    Result.Hint := AReason
  else
    Result.Hint := '用户或新请求已取消本次读取，非已核验为空';
  Result.ActionCaption := '重新加载';
  Result.ActionCommandId := 'cmd.data.retry';
  Result.Validate;
end;

class function THbDataState.CreateCancelled(const ASourceRef,
  AReason: string): THbDataState;
begin
  Result := CreateCancelled(ASourceRef, THbQualifiedCount.Unknown, AReason);
end;

class function THbDataState.CreateEmptyRecords(const ASourceRef: string): THbDataState;
begin
  Result := CreateEmptyRecords(ASourceRef, THbQualifiedCount.Exact(0));
end;

class function THbDataState.CreateEmptyRecords(const ASourceRef: string;
  const ACount: THbQualifiedCount): THbDataState;
begin
  Result := Default(THbDataState);
  Result.Kind := dskEmptyRecords;
  Result.Lifecycle := hrlSucceeded;
  Result.Failure := THbFailureDetail.None;
  if ACount.HasCount then
    Result.QualifiedCount := ACount
  else
    Result.QualifiedCount := THbQualifiedCount.Exact(0);
  Result.SourceRef := ASourceRef;
  Result.Title := '暂无记录';
  Result.Hint := '当前筛选或检索条件下没有找到匹配的数据';
  Result.ActionCaption := '刷新';
  Result.ActionCommandId := 'cmd.data.refresh';
  Result.Validate;
end;

class function THbDataState.CreateUnsupportedSource(const ASourceRef, AReason: string): THbDataState;
begin
  Result := Default(THbDataState);
  Result.Kind := dskUnsupportedSource;
  Result.Lifecycle := hrlFailed;
  Result.Failure := THbFailureDetail.Create(hfkUnsupported, 'unsupported_source', AReason, False);
  Result.QualifiedCount := THbQualifiedCount.Unknown;
  Result.SourceRef := ASourceRef;
  Result.ErrorReason := AReason;
  Result.Title := '来源不支持';
  Result.Hint := AReason;
  Result.ActionCaption := '配置数据源';
  Result.ActionCommandId := 'cmd.source.configure';
  Result.Validate;
end;

class function THbDataState.CreateFetchFailed(const ASourceRef, AReason: string): THbDataState;
begin
  Result := CreateFetchFailed(ASourceRef, AReason, THbQualifiedCount.Unknown, False);
end;

class function THbDataState.CreateFetchFailed(const ASourceRef, AReason: string;
  const AStaleCount: THbQualifiedCount; AIsStale: Boolean): THbDataState;
begin
  Result := Default(THbDataState);
  Result.Kind := dskFetchFailed;
  Result.Lifecycle := hrlFailed;
  Result.Failure := THbFailureDetail.Create(hfkEngineError, 'fetch_failed', AReason, True);
  Result.QualifiedCount := AStaleCount;
  Result.IsStale := AIsStale;
  Result.SourceRef := ASourceRef;
  Result.ErrorReason := AReason;
  Result.Title := '数据读取失败';
  Result.Hint := AReason;
  Result.ActionCaption := '重试';
  Result.ActionCommandId := 'cmd.data.retry';
  Result.Validate;
end;

class function THbDataState.CreateVerifiedEmpty(const ASourceRef, ABasis: string): THbDataState;
begin
  Result := Default(THbDataState);
  Result.Kind := dskVerifiedEmpty;
  Result.Lifecycle := hrlSucceeded;
  Result.Failure := THbFailureDetail.None;
  Result.QualifiedCount := THbQualifiedCount.Exact(0);
  Result.SourceRef := ASourceRef;
  Result.VerifiedEmptyBasis := ABasis;
  Result.Title := '已核验为空';
  Result.Hint := '经权威来源核验，确认该集合为 0 条记录 (' + ABasis + ')';
  Result.ActionCaption := '重新核验';
  Result.ActionCommandId := 'cmd.data.reverify';
  Result.Validate;
end;

class function THbDataState.CreateUnknown(const ASourceRef: string): THbDataState;
begin
  Result := Default(THbDataState);
  Result.Kind := dskUnknown;
  Result.Lifecycle := hrlIdle;
  Result.Failure := THbFailureDetail.None;
  Result.QualifiedCount := THbQualifiedCount.Unknown;
  Result.SourceRef := ASourceRef;
  Result.Title := '状态未知';
  Result.Hint := '尚未获取到有效状态或数据统计';
  Result.ActionCaption := '查询状态';
  Result.ActionCommandId := 'cmd.data.query';
  Result.Validate;
end;

class function THbDataState.CreateHasData(const ACount: THbQualifiedCount;
  const ASourceRef: string): THbDataState;
begin
  Result := Default(THbDataState);
  Result.Kind := dskHasData;
  Result.Lifecycle := hrlSucceeded;
  Result.Failure := THbFailureDetail.None;
  Result.QualifiedCount := ACount;
  Result.SourceRef := ASourceRef;
  Result.Title := '数据就绪';
  Result.Hint := Format('当前已包含 %s 条记录', [ACount.FormatDisplay]);
  Result.Validate;
end;

function THbDataState.WithLifecycle(ALifecycle: THbRequestLifecycle): THbDataState;
begin
  Result := Self;
  Result.Lifecycle := ALifecycle;
  Result.Validate;
end;

function THbDataState.WithFailure(const AFailure: THbFailureDetail): THbDataState;
begin
  Result := Self;
  Result.Failure := AFailure;
  if AFailure.Kind <> hfkNone then
    Result.Lifecycle := hrlFailed;
  Result.Validate;
end;

procedure THbDataState.Validate;
begin
  // Rule 1: Unknown + valid 0 is strictly forbidden
  if (Kind = dskUnknown) and QualifiedCount.HasCount and
     (QualifiedCount.Qualification = cqExact) and (QualifiedCount.Count = 0) then
  begin
    raise EHbInvalidDataStateException.Create(
      'Unknown data state cannot carry a valid/exact count of 0 (US-07 rule).');
  end;

  // Rule 2: VerifiedEmpty requires an explicit verification basis (Unloaded cannot impersonate)
  if (Kind = dskVerifiedEmpty) and (Trim(VerifiedEmptyBasis) = '') then
  begin
    raise EHbInvalidDataStateException.Create(
      'VerifiedEmpty requires an explicit VerifiedEmptyBasis; unverified empty is rejected.');
  end;

  // Rule 3: Residual counts on FetchFailed must be explicitly marked as stale
  if (Kind = dskFetchFailed) and QualifiedCount.HasCount and not IsStale then
  begin
    raise EHbInvalidDataStateException.Create(
      'Residual count on FetchFailed must be explicitly marked as stale (IsStale = True).');
  end;

  // Rule 4: HasData requires a valid count
  if (Kind = dskHasData) and not QualifiedCount.HasCount then
  begin
    raise EHbInvalidDataStateException.Create(
      'HasData state must provide a qualified count.');
  end;

  // Rule 5: HasData cannot have count of 0 (must use EmptyRecords or VerifiedEmpty)
  if (Kind = dskHasData) and QualifiedCount.IsZero then
  begin
    raise EHbInvalidDataStateException.Create(
      'HasData cannot carry count 0; use EmptyRecords or VerifiedEmpty instead.');
  end;

  // Rule 6: Cancelled or Failed or Idle/Loading lifecycle must never impersonate VerifiedEmpty
  if (Kind = dskVerifiedEmpty) and (Lifecycle <> hrlSucceeded) then
  begin
    raise EHbInvalidDataStateException.Create(
      'VerifiedEmpty requires hrlSucceeded lifecycle; cancelled/loading/failed cannot impersonate verified empty.');
  end;
end;

function THbDataState.IsEmptyOrError: Boolean;
begin
  Result := (Kind <> dskHasData);
end;

function THbDataState.StatusSummary: string;
begin
  case Kind of
    dskUnloaded:          Result := 'Unloaded';
    dskEmptyRecords:       Result := 'EmptyRecords (' + QualifiedCount.FormatDisplay + ')';
    dskUnsupportedSource:  Result := 'UnsupportedSource: ' + ErrorReason;
    dskFetchFailed:
    begin
      Result := 'FetchFailed: ' + ErrorReason;
      if QualifiedCount.HasCount then
        Result := Result + ' [Stale Count: ' + QualifiedCount.FormatDisplay + ']';
    end;
    dskVerifiedEmpty:      Result := 'VerifiedEmpty: ' + VerifiedEmptyBasis;
    dskUnknown:            Result := 'Unknown';
    dskHasData:            Result := 'HasData: ' + QualifiedCount.FormatDisplay;
  end;
end;

end.
