{ ============================================================================
  DeepBase.HB.Gate.Types - Core Types for Compiler-Style Gate & ICS ODD Panel

  Version: 1.1 (DEEPBASE-ICS-HB-V1, Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Framework-agnostic gate models:
               - THbFinding (mandatory FindingId, sanitized LocationLabel, zero raw ContextSnippet)
               - THbTrafficLight (Green Auto-Reversible / Yellow Co-Shape / Red Hard Gate)
               - Fail-closed THbWaiverPolicy (hwpForbidden = ordinal 0 default)
               - Bounded cluster stretch (L1 <-> L2) & reversible undo token
               - Honest THbGateSummaryStats exposing blind spots, auto-fixes & deferred yellow debt
  ============================================================================ }

unit DeepBase.HB.Gate.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  DeepBase.HB.DataState.Types;

type
  /// <summary>
  /// Gate check rule severity levels.
  /// </summary>
  THbGateSeverity = (sePass, seNotice, seWarning, seError);

  /// <summary>
  /// Three-state traffic light semantics for ICS review & ODD gates.
  /// </summary>
  THbTrafficLight = (
    htlGreenAutoReversible,  // Auto-remediated with 1-click UndoToken
    htlYellowCoShape,        // Requires human judgment or L1<->L2 stretch confirmation
    htlRedHardGate           // Blocking error or unverified blind spot
  );

  /// <summary>
  /// Fail-Closed exemption policy. Ordinal 0 (default) forbids waiver.
  /// </summary>
  THbWaiverPolicy = (
    hwpForbidden,
    hwpAcknowledgeKeepBlocked,
    hwpWaivable
  );

  /// <summary>
  /// Bounded scope level for clustered findings (L1 current <-> L2 cluster).
  /// </summary>
  THbGateScopeLevel = (
    gslCurrentOccurrence,
    gslClusterStretch
  );

  /// <summary>
  /// Unified compiler-style gate finding record.
  /// Replaces legacy THbGateRowItem and drops PII-leaking ContextSnippet.
  /// </summary>
  THbFinding = record
    FindingId: string;               // Mandatory unique instance identity (never empty fallback)
    RuleID: string;                  // Rule identifier (e.g. 'R01', 'INV-12')
    Severity: THbGateSeverity;       // Pass, Notice, Warning, Error
    TrafficLight: THbTrafficLight;
    WaiverPolicy: THbWaiverPolicy;   // Ordinal 0 = hwpForbidden (Fail-Closed)
    ClusterKey: string;              // Similar-issue cluster identifier for L1<->L2 co-shaping
    ScopeLevel: THbGateScopeLevel;
    IsPolishCandidate: Boolean;      // Eligible for SprintDefer collapse ONLY when non-blocking
    IsAutoFixedReversible: Boolean;
    ReversibleFixSummary: string;
    UndoToken: string;
    Title: string;                   // One-line summary conclusion
    TargetText: string;              // Sanitized target object summary / ref
    LocationLabel: string;           // Logical anchor label (e.g. 'Clause 4.2'), zero raw body text
    ReasonText: string;              // Detailed explanation of why finding triggered
    FixHint: string;                 // Recommended remediation steps
    JumpRef: string;                 // Navigation reference string (e.g. 'claim:c12#anchor3')
    IsExpanded: Boolean;             // Accordion expanded state in UI
    WaiverStatus: string;            // Optional exemption status string
    class function Create(const AFindingId, ARuleID: string;
      ASeverity: THbGateSeverity; const ATitle, AReasonText: string;
      const AFixHint: string = ''; const AJumpRef: string = '';
      AWaiverPolicy: THbWaiverPolicy = hwpForbidden): THbFinding; static;
    function CanWaive: Boolean;
    function IsBlocking: Boolean;
  end;

  /// <summary>
  /// Honest statistical summary across all gate findings and coverage blind spots.
  /// </summary>
  THbGateSummaryStats = record
    DataState: THbDataState;
    TotalCount: Integer;
    PassCount: Integer;
    NoticeCount: Integer;
    WarningCount: Integer;
    ErrorCount: Integer;
    UnverifiedBlindSpotCount: Integer;
    AutoFixedReversibleCount: Integer;
    SilentEliminatedCandidateCount: Integer;
    DeferredDebtCount: Integer;
    function IsAllPassed: Boolean;
    function HasBlockingErrors: Boolean;
    function BuildHonestHeadline: string;
  end;

  /// <summary>
  /// Event fired when a user clicks jump navigation link.
  /// </summary>
  THbGateJumpEvent = procedure(Sender: TObject; const AJumpRef: string) of object;

  /// <summary>
  /// Event fired when a user executes a finding-scoped remedy / waiver action.
  /// </summary>
  THbGateActionEvent = procedure(Sender: TObject; const AFindingId, ARuleID, AActionKey: string) of object;

  /// <summary>
  /// Event fired when a user clicks single-step undo on a green auto-reversible fix.
  /// </summary>
  THbGateUndoAutoFixEvent = procedure(Sender: TObject; const AUndoToken, AFindingId: string) of object;

  /// <summary>
  /// Event fired after explicit user confirmation on L1 <-> L2 cluster stretch.
  /// </summary>
  THbGateClusterStretchEvent = procedure(Sender: TObject; const AClusterKey: string;
    ATargetScope: THbGateScopeLevel; AConfirmed: Boolean) of object;

implementation

{ THbFinding }

class function THbFinding.Create(const AFindingId, ARuleID: string;
  ASeverity: THbGateSeverity; const ATitle, AReasonText: string;
  const AFixHint, AJumpRef: string;
  AWaiverPolicy: THbWaiverPolicy): THbFinding;
begin
  Result := Default(THbFinding);
  if Trim(AFindingId) = '' then
    raise EArgumentException.Create('THbFinding.Create: FindingId is mandatory and cannot be empty.');
  Result.FindingId := Trim(AFindingId);
  Result.RuleID := Trim(ARuleID);
  Result.Severity := ASeverity;
  Result.WaiverPolicy := AWaiverPolicy;
  Result.ScopeLevel := gslCurrentOccurrence;
  case ASeverity of
    seError:   Result.TrafficLight := htlRedHardGate;
    seWarning: Result.TrafficLight := htlYellowCoShape;
  else
    Result.TrafficLight := htlGreenAutoReversible;
  end;
  Result.Title := ATitle;
  Result.ReasonText := AReasonText;
  Result.FixHint := AFixHint;
  Result.JumpRef := AJumpRef;
end;

function THbFinding.CanWaive: Boolean;
begin
  Result := (WaiverPolicy = hwpWaivable) and (Severity <> seError);
end;

function THbFinding.IsBlocking: Boolean;
begin
  Result := (Severity = seError) or (TrafficLight = htlRedHardGate);
end;

{ THbGateSummaryStats }

function THbGateSummaryStats.IsAllPassed: Boolean;
begin
  if DataState.Kind in [dskUnloaded, dskUnsupportedSource, dskFetchFailed, dskUnknown] then
    Exit(False);
  if DataState.Lifecycle in [hrlLoading, hrlCancelled, hrlFailed] then
    Exit(False);
  Result := (ErrorCount = 0) and
            (WarningCount = 0) and
            (UnverifiedBlindSpotCount = 0) and
            (DeferredDebtCount = 0);
end;

function THbGateSummaryStats.HasBlockingErrors: Boolean;
begin
  if DataState.Kind in [dskFetchFailed, dskUnsupportedSource] then
    Exit(True);
  Result := (ErrorCount > 0) or (UnverifiedBlindSpotCount > 0);
end;

function THbGateSummaryStats.BuildHonestHeadline: string;
begin
  if DataState.Lifecycle = hrlLoading then
    Exit('核验进行中：尚不能宣称通过');
  if DataState.Lifecycle = hrlCancelled then
    Exit('核验已取消：非零问题结论');
  if DataState.Kind in [dskFetchFailed, dskUnsupportedSource] then
    Exit(Format('核验受阻：%s（未完成全量检验）', [DataState.Title]));
  if (ErrorCount > 0) or (UnverifiedBlindSpotCount > 0) then
    Exit(Format('阻断 %d · 未检盲区 %d · 待裁黄灯 %d · 显性待审差异债务: %d',
      [ErrorCount, UnverifiedBlindSpotCount, WarningCount, DeferredDebtCount]));
  if DeferredDebtCount > 0 then
    Exit(Format('存在延迟差异 | 显性待审差异债务: %d · 警告 %d · 已自动优化 %d',
      [DeferredDebtCount, WarningCount, AutoFixedReversibleCount]));
  if WarningCount > 0 then
    Exit(Format('共 %d 项待人工拍板 · 已可逆自动优化 %d',
      [WarningCount, AutoFixedReversibleCount]));
  if AutoFixedReversibleCount > 0 then
    Exit(Format('全部门禁通过 · 已可逆自动优化 %d 项（均支持单键撤销）',
      [AutoFixedReversibleCount]));
  Result := Format('全部 %d 项门禁核验通过', [PassCount]);
end;

end.
