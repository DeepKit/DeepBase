{ ============================================================================
  DeepBase.HB.Grid.Types - High-Performance Data Grid Contract Types

  Version: 1.1 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Shared contracts for Excel-like virtual grid (US-11):
               - Column definitions with FillWeight, MinWidth, IsReadOnly
               - Cell coordinate, selection, editing and unsaved change models
               - Multi-cell statistical aggregations
               - Cell validation, commit, cancel & sorting callbacks
  ============================================================================ }

unit DeepBase.HB.Grid.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.Math,
  System.UITypes,
  System.Generics.Collections,
  DeepBase.HB.Core;

type
  /// <summary>
  /// Visual cell display type in the data grid.
  /// </summary>
  THbGridColumnType = (
    gctText,        // Standard string
    gctInteger,     // Integer number
    gctFloat,       // Floating number / Currency
    gctHeatBar,     // Horizontal progress / heatmap data bar
    gctBadge,       // Pill badge with tone
    gctButton,      // Clickable action button in cell
    gctCheckbox,    // Boolean toggle
    gctToggleSwitch // Inline pill toggle switch for instant activation
  );

  /// <summary>
  /// Column sort order.
  /// </summary>
  THbGridSortOrder = (gsoNone, gsoAscending, gsoDescending);

  /// <summary>
  /// Column definition in the grid.
  /// </summary>
  THbGridColumnDef = record
    Field: string;
    Title: string;
    Width: Integer;
    MinWidth: Integer;
    FillWeight: Single;       // Relative weight for FillColumnsToClientWidth (0 = fixed Width)
    ColType: THbGridColumnType;
    Alignment: TAlignment;
    IsFrozen: Boolean;
    IsSortable: Boolean;
    IsFilterable: Boolean;
    IsReadOnly: Boolean;
    SortOrder: THbGridSortOrder;
    Visible: Boolean;
    class function Create(const AField, ATitle: string; AWidth: Integer = 120;
      AType: THbGridColumnType = gctText; AAlign: TAlignment = taLeftJustify): THbGridColumnDef; static;
  end;

  /// <summary>
  /// Discrete 2D grid cell coordinate.
  /// </summary>
  THbCellCoord = record
    Row: Integer;
    Col: Integer;
    class function Create(ARow, ACol: Integer): THbCellCoord; static;
    function IsValid: Boolean;
    function Equals(const Other: THbCellCoord): Boolean;
  end;

  /// <summary>
  /// Active cell editing session state.
  /// </summary>
  /// <summary>
  /// Editing session identity only: which cell is open and what its committed
  /// value was when the session started. Live text, caret and selection belong
  /// to the in-place editor control, not to this record.
  /// </summary>
  THbCellEditState = record
    Row: Integer;
    Col: Integer;
    OriginalText: string;
    IsEditing: Boolean;
    // 会话仍开着而最近一次提交被拒时，这里保存唯一提交门给出的原因；
    // 调用方据此知道草稿为什么留下，而不是靠猜。
    FailureReason: string;
    class function Idle: THbCellEditState; static;
    class function Start(ARow, ACol: Integer; const ACurrentText: string): THbCellEditState; static;
  end;

  /// <summary>
  /// Cell selection rectangle (Row/Col indices).
  /// </summary>
  THbGridSelection = record
    StartRow: Integer;
    EndRow: Integer;
    StartCol: Integer;
    EndCol: Integer;
    function Contains(ARow, ACol: Integer): Boolean;
    function IsEmpty: Boolean;
    procedure Clear;
  end;

  /// <summary>
  /// Aggregated statistics computed on the current cell selection.
  /// </summary>
  THbGridStats = record
    SelectedRowCount: Integer;
    SelectedCellCount: Integer;
    NumericCount: Integer;
    SumValue: Double;
    AvgValue: Double;
    MinValue: Double;
    MaxValue: Double;
  end;

  /// <summary>
  /// Cell validation callback before commit.
  /// </summary>
  THbCellValidateEvent = procedure(Sender: TObject; ARow, ACol: Integer;
    const ANewValue: string; var CanCommit: Boolean) of object;

  /// <summary>
  /// Cell committed callback.
  /// </summary>
  THbCellCommitEvent = procedure(Sender: TObject; ARow, ACol: Integer;
    const AOldValue, ANewValue: string) of object;

  /// <summary>
  /// Cell edit cancelled callback.
  /// </summary>
  THbCellCancelEvent = procedure(Sender: TObject; ARow, ACol: Integer) of object;

  /// <summary>
  /// Column sort requested event.
  /// </summary>
  THbGridSortEvent = procedure(Sender: TObject; ACol: Integer; ASortOrder: THbGridSortOrder) of object;

  /// <summary>
  /// Row identity callback: the data owner answers which stable object a view row
  /// currently stands for. Leaving AObjectRef empty means the row has no object
  /// identity, so it is excluded from stable selection instead of being given a
  /// disguised row index.
  /// </summary>
  THbGetRowIdentityEvent = procedure(Sender: TObject; ARow: Integer;
    var AObjectRef: string) of object;

  /// <summary>
  /// Row-level semantic state for conditional warning/error row highlighting.
  /// </summary>
  THbGridRowState = (
    grsNormal,
    grsWarning,
    grsError
  );

  /// <summary>
  /// Callback to query semantic highlight state for a virtual row.
  /// </summary>
  THbGetRowStateEvent = procedure(Sender: TObject; ARow: Integer;
    var AState: THbGridRowState) of object;

  /// <summary>
  /// Callback invoked on non-editing Ctrl+V paste with clipboard text and anchor cell.
  /// </summary>
  THbGridPasteTextEvent = procedure(Sender: TObject; const AText: string;
    AStartRow, AStartCol: Integer; var Handled: Boolean) of object;

  /// <summary>
  /// Semantic draw state flags passed to THbDataGrid.OnDrawCell.
  /// </summary>
  THbCellDrawStateItem = (
    cdsSelected,
    cdsFocused,
    cdsEditing,
    cdsUnsaved,
    cdsRowWarning,
    cdsRowError
  );
  THbCellDrawState = set of THbCellDrawStateItem;

  /// <summary>
  /// Context record delivered to THbDataGrid.OnDrawCell for custom vector cell painting.
  /// </summary>
  THbDrawCellContext = record
    Row: Integer;
    Col: Integer;
    Bounds: TRect;
    State: THbCellDrawState;
    Tokens: THbTokens;
    DPI: Integer;
    Text: string;
    class function Create(ARow, ACol: Integer; const ABounds: TRect;
      AState: THbCellDrawState; const ATokens: THbTokens; ADPI: Integer;
      const AText: string): THbDrawCellContext; static;
  end;

  /// <summary>
  /// Exception for data grid operations.
  /// </summary>
  EHbGridException = class(Exception);

implementation

{ THbGridColumnDef }

class function THbGridColumnDef.Create(const AField, ATitle: string; AWidth: Integer;
  AType: THbGridColumnType; AAlign: TAlignment): THbGridColumnDef;
begin
  Result := Default(THbGridColumnDef);
  Result.Field := AField;
  Result.Title := ATitle;
  Result.Width := AWidth;
  Result.MinWidth := 40;
  Result.FillWeight := 1.0;
  Result.ColType := AType;
  Result.Alignment := AAlign;
  Result.IsFrozen := False;
  Result.IsSortable := True;
  Result.IsFilterable := True;
  Result.IsReadOnly := False;
  Result.SortOrder := gsoNone;
  Result.Visible := True;
end;

{ THbCellCoord }

class function THbCellCoord.Create(ARow, ACol: Integer): THbCellCoord;
begin
  Result.Row := ARow;
  Result.Col := ACol;
end;

function THbCellCoord.IsValid: Boolean;
begin
  Result := (Row >= 0) and (Col >= 0);
end;

function THbCellCoord.Equals(const Other: THbCellCoord): Boolean;
begin
  Result := (Row = Other.Row) and (Col = Other.Col);
end;

{ THbCellEditState }

class function THbCellEditState.Idle: THbCellEditState;
begin
  Result := Default(THbCellEditState);
  Result.Row := -1;
  Result.Col := -1;
  Result.IsEditing := False;
end;

class function THbCellEditState.Start(ARow, ACol: Integer; const ACurrentText: string): THbCellEditState;
begin
  Result.Row := ARow;
  Result.Col := ACol;
  Result.OriginalText := ACurrentText;
  Result.IsEditing := True;
end;

{ THbGridSelection }

function THbGridSelection.Contains(ARow, ACol: Integer): Boolean;
var
  MinR, MaxR, MinC, MaxC: Integer;
begin
  if IsEmpty then
    Exit(False);

  MinR := System.Math.Min(StartRow, EndRow);
  MaxR := System.Math.Max(StartRow, EndRow);
  MinC := System.Math.Min(StartCol, EndCol);
  MaxC := System.Math.Max(StartCol, EndCol);

  Result := (ARow >= MinR) and (ARow <= MaxR) and (ACol >= MinC) and (ACol <= MaxC);
end;

function THbGridSelection.IsEmpty: Boolean;
begin
  Result := (StartRow < 0) or (EndRow < 0) or (StartCol < 0) or (EndCol < 0);
end;

procedure THbGridSelection.Clear;
begin
  StartRow := -1;
  EndRow := -1;
  StartCol := -1;
  EndCol := -1;
end;

{ THbDrawCellContext }

class function THbDrawCellContext.Create(ARow, ACol: Integer; const ABounds: TRect;
  AState: THbCellDrawState; const ATokens: THbTokens; ADPI: Integer;
  const AText: string): THbDrawCellContext;
begin
  Result.Row := ARow;
  Result.Col := ACol;
  Result.Bounds := ABounds;
  Result.State := AState;
  Result.Tokens := ATokens;
  Result.DPI := ADPI;
  Result.Text := AText;
end;

end.
