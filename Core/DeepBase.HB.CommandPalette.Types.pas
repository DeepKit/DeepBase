{ ============================================================================
  DeepBase.HB.CommandPalette.Types - Core Types for Universal Command Palette

  Version: 1.1 (DEEPBASE-ICS-HB-V1, Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Framework-agnostic types and Fail-Closed command source interfaces
               carrying THbCommandReceipt and TEhaiExecutionStage without
               colliding with DeepBase.HB.Selection.Types.THbExecutionReceipt.
  ============================================================================ }

unit DeepBase.HB.CommandPalette.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  DeepBase.EHAI.Types,
  DeepBase.HB.Semantics.Types;

const
  HB_PURE_TOOL_DISABLED_REASON = '纯工具模式已开启，AI 增强命令已禁用';
  HB_DETERMINISTIC_AI_DISABLED_REASON = '当前处于确定性辅助模式，外部 AI 命令已禁用';

type
  /// <summary>
  /// Single command item entry for universal command palette.
  /// </summary>
  THbCommandItem = record
    CommandID: string;        // Unique Command ID (e.g. 'cmd.deeprw.audit.gate_run')
    Caption: string;          // Action display text
    VerbGroup: string;        // Grouping category
    ShortcutText: string;     // Shortcut key hint (e.g. 'Ctrl+Shift+G')
    IconName: string;         // Icon identifier
    Enabled: Boolean;         // UI preview availability hint only
    DisabledReason: string;   // Tooltip reason when disabled
    LastUsedAt: TDateTime;    // UTC TDateTime recorded strictly AFTER execution succeeds
    Payload: string;          // Optional custom parameter string
    RequiresAI: Boolean;      // True when command invokes AI/LLM assistance
    ActionRole: THbActionRole; // Orthogonal role classification (ordinal 0 = harStandardTool)
  end;

  /// <summary>
  /// Category group containing a list of command items.
  /// </summary>
  THbCommandGroup = record
    GroupName: string;
    Items: TArray<THbCommandItem>;
  end;

  /// <summary>
  /// Fail-Closed command routing outcome. Anything other than croNotFound stops
  /// provider chain fallthrough immediately.
  /// </summary>
  THbCommandRouteOutcome = (
    croExecuted,
    croNotFound,
    croDisabled,
    croStaleContext,
    croDeniedAuthority,
    croFailed
  );

  /// <summary>
  /// Authoritative receipt returned by IHbCommandSource.TryExecute and
  /// IHbCommandProvider.TryExecuteCommand. Distinct from Selection.THbExecutionReceipt.
  /// </summary>
  THbCommandReceipt = record
    Accepted: Boolean;
    Outcome: THbCommandRouteOutcome;
    ExecutionStage: TEhaiExecutionStage;
    CommandID: string;
    MessageText: string;
    CommittedRevision: Int64;
    TimestampUtc: TEhaiUtc;
    class function Ok(const ACommandID: string;
      AStage: TEhaiExecutionStage = eesReversibleCommit;
      const AMessage: string = ''; ARevision: Int64 = 0): THbCommandReceipt; overload; static;
    class function Ok(const ACommandID: string; AStage: TEhaiExecutionStage;
      const ATimestampUtc: TEhaiUtc; const AMessage: string = '';
      ARevision: Int64 = 0): THbCommandReceipt; overload; static;
    class function Rejected(const ACommandID: string;
      AOutcome: THbCommandRouteOutcome; const AMessage: string = ''): THbCommandReceipt; overload; static;
    class function Rejected(const ACommandID: string;
      AOutcome: THbCommandRouteOutcome; const AMessage: string;
      const ATimestampUtc: TEhaiUtc): THbCommandReceipt; overload; static;
  end;

  /// <summary>
  /// Interface for host application to plug external command providers.
  /// </summary>
  IHbCommandProvider = interface
    ['{F8A21C94-3E5B-4B7A-9D12-8E4C71A03B55}']
    function GetProviderName: string;
    function QueryCommands(const AKeyword: string): TArray<THbCommandItem>;
    function TryExecuteCommand(const ACommandID, APayload: string;
      out AReceipt: THbCommandReceipt): Boolean;
  end;

  /// <summary>
  /// Single authoritative execution owner for registered commands.
  /// CanPreviewExecute is read-only for UI projection; TryExecute is atomic.
  /// </summary>
  IHbCommandSource = interface
    ['{9B4E7D21-6C8A-43F0-B5E9-1F7A2D4C8E62}']
    function CanPreviewExecute(const ACommandId: string): Boolean;
    function TryExecute(const ACommandId, APayload: string;
      out AReceipt: THbCommandReceipt): Boolean;
  end;

  /// <summary>
  /// Optional companion to IHbCommandSource: live DisabledReason for searchable
  /// catalog refresh without expanding IHbCommandSource.
  /// </summary>
  IHbCommandDisableInfo = interface
    ['{B7E4C2A1-9F30-4D6E-8A15-6C2D9E0F4B71}']
    function GetDisabledReason(const ACommandId: string): string;
  end;

  /// <summary>
  /// Event callback when a command item is triggered.
  /// </summary>
  THbCommandExecuteEvent = procedure(Sender: TObject; const AItem: THbCommandItem) of object;

function HbCommandRequiresAI(const AItem: THbCommandItem): Boolean;

implementation

function HbCommandRequiresAI(const AItem: THbCommandItem): Boolean;
begin
  Result := AItem.RequiresAI or (AItem.ActionRole = harAiAssist);
end;

{ THbCommandReceipt }

class function THbCommandReceipt.Ok(const ACommandID: string;
  AStage: TEhaiExecutionStage; const AMessage: string;
  ARevision: Int64): THbCommandReceipt;
begin
  Result := Ok(ACommandID, AStage, TEhaiUtc.Unset, AMessage, ARevision);
end;

class function THbCommandReceipt.Ok(const ACommandID: string;
  AStage: TEhaiExecutionStage; const ATimestampUtc: TEhaiUtc;
  const AMessage: string; ARevision: Int64): THbCommandReceipt;
begin
  Result.Accepted := True;
  Result.Outcome := croExecuted;
  Result.ExecutionStage := AStage;
  Result.CommandID := ACommandID;
  Result.MessageText := AMessage;
  Result.CommittedRevision := ARevision;
  Result.TimestampUtc := ATimestampUtc;
end;

class function THbCommandReceipt.Rejected(const ACommandID: string;
  AOutcome: THbCommandRouteOutcome; const AMessage: string): THbCommandReceipt;
begin
  Result := Rejected(ACommandID, AOutcome, AMessage, TEhaiUtc.Unset);
end;

class function THbCommandReceipt.Rejected(const ACommandID: string;
  AOutcome: THbCommandRouteOutcome; const AMessage: string;
  const ATimestampUtc: TEhaiUtc): THbCommandReceipt;
begin
  if AOutcome = croExecuted then
    AOutcome := croFailed;
  Result.Accepted := False;
  Result.Outcome := AOutcome;
  Result.ExecutionStage := eesExploratory;
  Result.CommandID := ACommandID;
  Result.MessageText := AMessage;
  Result.CommittedRevision := 0;
  Result.TimestampUtc := ATimestampUtc;
end;

end.
