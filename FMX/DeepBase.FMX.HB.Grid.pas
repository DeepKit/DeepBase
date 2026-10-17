{ ============================================================================
  DeepBase.FMX.HB.Grid - High-Performance Virtual Data Grid for FMX

  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform)
  Description: THbFmxDataGrid for FMX.
  ============================================================================ }

unit DeepBase.FMX.HB.Grid;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.Math,
  System.DateUtils,
  FMX.Types,
  FMX.Controls,
  FMX.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.Grid.Types,
  DeepBase.HB.Touchpoint.Types,
  DeepBase.HB.Touchpoint.Engine,
  DeepBase.FMX.HB.Theme;

type
  /// <summary>
  /// THbFmxDataGrid: Virtual Data Grid for FMX.
  /// </summary>
  THbFmxDataGrid = class(TControl, IHbTouchpoint)
  private
    FColumns: TList<THbGridColumnDef>;
    FRowCount: Integer;
    FSelectedRows: TList<Integer>;
    FTouchpointId: string;
    FSurfaceId: string;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure AddColumn(const AField, ATitle: string; AWidth: Integer = 120;
      AType: THbGridColumnType = gctText);
    procedure ClearColumns;

    function ComputeSelectionStats: THbGridStats;
    procedure SelectRow(ARowIndex: Integer; AAddToSelection: Boolean = False);
    procedure ClearSelection;

    // IHbTouchpoint methods
    function GetID: string;
    function GetLevel: THbTouchpointLevel;
    function GetBeforeState: string;
    function GetAction: string; reintroduce;
    function GetAfterState: string;
    function GetMeasure: TMetricDefinition;
    function EmitEvidence: TTouchEvidence;
    procedure ExecuteNextAction;
    procedure ExecuteFallbackAction;
    procedure RecordGridInteraction(const AAction: string; ARowIndex: Integer);

    property Columns: TList<THbGridColumnDef> read FColumns;
    property SelectedRows: TList<Integer> read FSelectedRows;
    property TouchpointId: string read FTouchpointId write FTouchpointId;
    property SurfaceId: string read FSurfaceId write FSurfaceId;
  published
    property Align;
    property RowCount: Integer read FRowCount write FRowCount default 0;
  end;

  THbGrid = THbFmxDataGrid;

implementation

{ THbFmxDataGrid }

constructor THbFmxDataGrid.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 600;
  Height := 350;
  FRowCount := 0;
  FColumns := TList<THbGridColumnDef>.Create;
  FSelectedRows := TList<Integer>.Create;
end;

destructor THbFmxDataGrid.Destroy;
begin
  FSelectedRows.Free;
  FColumns.Free;
  inherited;
end;

procedure THbFmxDataGrid.AddColumn(const AField, ATitle: string; AWidth: Integer; AType: THbGridColumnType);
var
  Col: THbGridColumnDef;
begin
  Col.Field := AField;
  Col.Title := ATitle;
  Col.Width := AWidth;
  Col.ColType := AType;
  Col.Alignment := taLeftJustify;
  Col.IsFrozen := False;
  Col.IsSortable := True;
  Col.IsFilterable := True;
  Col.SortOrder := gsoNone;
  Col.Visible := True;
  FColumns.Add(Col);
end;

procedure THbFmxDataGrid.ClearColumns;
begin
  FColumns.Clear;
end;

procedure THbFmxDataGrid.SelectRow(ARowIndex: Integer; AAddToSelection: Boolean);
begin
  if not AAddToSelection then
    FSelectedRows.Clear;

  if (ARowIndex >= 0) and (ARowIndex < FRowCount) then
  begin
    if not FSelectedRows.Contains(ARowIndex) then
      FSelectedRows.Add(ARowIndex);
  end;
  RecordGridInteraction('SelectRow', ARowIndex);
end;

procedure THbFmxDataGrid.ClearSelection;
begin
  FSelectedRows.Clear;
  RecordGridInteraction('ClearSelection', -1);
end;

function THbFmxDataGrid.ComputeSelectionStats: THbGridStats;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.SelectedRowCount := FSelectedRows.Count;
end;

function THbFmxDataGrid.GetID: string;
begin
  if FTouchpointId <> '' then
    Result := FTouchpointId
  else
    Result := 'tp_grid';
end;

function THbFmxDataGrid.GetLevel: THbTouchpointLevel;
begin
  Result := tlStandard;
end;

function THbFmxDataGrid.GetBeforeState: string;
begin
  Result := 'GridIdle';
end;

function THbFmxDataGrid.GetAction: string;
begin
  Result := 'SelectRow';
end;

function THbFmxDataGrid.GetAfterState: string;
begin
  Result := 'RowSelected';
end;

function THbFmxDataGrid.GetMeasure: TMetricDefinition;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.MetricKey := 'InteractionThroughput';
  Result.TargetValue := 1.0;
end;

function THbFmxDataGrid.EmitEvidence: TTouchEvidence;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.TouchpointId := GetID;
  Result.SurfaceId := FSurfaceId;
  Result.TimestampUtc := DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), False) * 1000;
  Result.DwellTimeMs := 0;
  Result.Success := True;
  Result.BeforeState := GetBeforeState;
  Result.AfterState := GetAfterState;
  Result.ActionType := GetAction;
  Result.ExitPosition := '';
  Result.ErrorCode := 0;
  Result.SupportDeflected := True;
end;

procedure THbFmxDataGrid.ExecuteNextAction;
begin
  if FRowCount > 0 then
  begin
    if FSelectedRows.Count > 0 then
      SelectRow(EnsureRange(FSelectedRows[0] + 1, 0, FRowCount - 1))
    else
      SelectRow(0);
  end;
end;

procedure THbFmxDataGrid.ExecuteFallbackAction;
begin
  ClearSelection;
end;

procedure THbFmxDataGrid.RecordGridInteraction(const AAction: string; ARowIndex: Integer);
var
  Ev: TTouchEvidence;
begin
  Ev := EmitEvidence;
  Ev.ActionType := AAction;
  Ev.ExitPosition := 'Row:' + IntToStr(ARowIndex);
  THbTouchpointEngine.RecordEvidence(Ev);
end;

end.
