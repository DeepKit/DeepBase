{ ============================================================================
  DeepBase.VCL.HB.Grid - High-Performance Virtual Data Grid for VCL

  Version: 1.2 (Delphi 13.1 on Win64)
  Description: THbDataGrid (US-11 Table Hosting Enhancements):
               - Virtual row rendering (constant memory & 60fps scrolling)
               - Column definitions (Heatbars, Badges, ToggleSwitch, Checkbox, Sort)
               - AutoFit & FillColumnsToClientWidth (deducts scrollbars and borders)
               - Cell editing session (StartEdit, CommitEdit, CancelEdit, OnCellValidate)
               - Unsaved change tracking with visual indicator
               - Sorting chevrons and interactive column header sort click
               - Structured empty state display when RowCount = 0
               - Selection range stats (Sum, Avg, Count, Min, Max)
               - Dynamic CurrentPPI scaling
  ============================================================================ }

unit DeepBase.VCL.HB.Grid;

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.UIAutomation,
  Winapi.GDIPOBJ,
  Winapi.GDIPAPI,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vcl.Clipbrd,
  System.Math,
  System.DateUtils,
  DeepBase.HB.Core,
  DeepBase.HB.Grid.Types,
  DeepBase.HB.DataState.Types,
  DeepBase.HB.Selection.Types,
  DeepBase.HB.Command.Router,
  DeepBase.HB.State.Storage,
  DeepBase.HB.Touchpoint.Types,
  DeepBase.HB.Touchpoint.Engine,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Accessibility;

type
  THbDataGrid = class;
  THbGridRowState = DeepBase.HB.Grid.Types.THbGridRowState;
  THbGetRowStateEvent = DeepBase.HB.Grid.Types.THbGetRowStateEvent;
  THbGridPasteTextEvent = DeepBase.HB.Grid.Types.THbGridPasteTextEvent;

  /// <summary>
  /// Callback to retrieve cell text for virtual rows.
  /// </summary>
  THbGetCellTextEvent = procedure(Sender: TObject; ARow, ACol: Integer; var AValue: string) of object;

  /// <summary>
  /// Callback to retrieve cell numeric float value for heatbars and stats.
  /// </summary>
  THbGetCellFloatEvent = procedure(Sender: TObject; ARow, ACol: Integer; var AValue: Double) of object;

  /// <summary>
  /// Callback to retrieve cell boolean value for toggle switch and checkbox.
  /// </summary>
  THbGetCellBoolEvent = procedure(Sender: TObject; ARow, ACol: Integer; var AValue: Boolean) of object;

  /// <summary>
  /// Callback fired when an inline toggle or checkbox in a cell is toggled by user click.
  /// </summary>
  THbCellToggleEvent = procedure(Sender: TObject; ARow, ACol: Integer; ANewValue: Boolean) of object;
  THbDrawCellEvent = procedure(Sender: TObject; AGraphics: TGPGraphics;
    const ACtx: THbDrawCellContext; var AHandled: Boolean) of object;

  /// <summary>
  /// THbDataGrid: Modern Virtual Data Grid Component for VCL.
  /// </summary>
  THbDataGrid = class(TCustomControl, IHbTouchpoint, IHbAutomationHost, IHbGridCellHost)
  private
    FColumns: TList<THbGridColumnDef>;
    FRowCount: Integer;
    FRowHeight: Integer;
    FHeaderHeight: Integer;
    FRowHeightDip: Single;
    FHeaderHeightDip: Single;
    FSelection: THbGridSelection;
    FSelectedRows: TList<Integer>;
    FSelectedCol: Integer;
    FOnGetCellText: THbGetCellTextEvent;
    FOnGetCellFloat: THbGetCellFloatEvent;
    FOnGetCellBool: THbGetCellBoolEvent;
    FOnCellToggle: THbCellToggleEvent;
    FOnCellValidate: THbCellValidateEvent;
    FOnCellCommit: THbCellCommitEvent;
    FOnCellCancel: THbCellCancelEvent;
    FOnColumnSort: THbGridSortEvent;
    FOnGetRowIdentity: THbGetRowIdentityEvent;
    FOnGetRowState: THbGetRowStateEvent;
    FOnPasteText: THbGridPasteTextEvent;
    FOnDrawCell: THbDrawCellEvent;
    FRowScopeRef: string;
    FRowDataSourceRef: string;
    FScrollTopRow: Integer;
    FTouchpointId: string;
    FSurfaceId: string;

    // Editing & Unsaved Changes
    // 编辑缓冲、光标、选区、剪贴板与 IME 组合全部由真实 VCL 编辑控件承担，
    // 网格只在会话结束时把该控件的值交给唯一提交门。
    FEditState: THbCellEditState;
    FEditor: TEdit;
    FUnsavedCells: TDictionary<Int64, string>;

    // Empty state & Fill
    FEmptyStateTitle: string;
    FEmptyStateHint: string;
    FDataState: THbDataState;
    FFillColumnsToClientWidth: Boolean;
    FSelectionManager: THbSelectionManager;
    FCommandRouter: THbCommandRouter;
    FExportedGridProvider: TObject;
    FRegisteredProviders: TList<TObject>;

    // GDI+ Resources Cache
    FGdiResourcesValid: Boolean;
    FLastThemeRevision: Int64;
    FLastDPI: Integer;
    FBrushBg: TGPSolidBrush;
    FPenBorder: TGPPen;
    FFontFamily: TGPFontFamily;
    FFontHdr: TGPFont;
    FFontCell: TGPFont;
    FFontEmptyTitle: TGPFont;
    FFontEmptyHint: TGPFont;
    FBrushHdr: TGPSolidBrush;
    FBrushRowAlt: TGPSolidBrush;
    FBrushSel: TGPSolidBrush;
    FBrushInk: TGPSolidBrush;
    FBrushMuted: TGPSolidBrush;
    FBrushWarning: TGPSolidBrush;
    FBrushPrimary: TGPSolidBrush;
    FBrushSurface: TGPSolidBrush;
    FBrushSunken: TGPSolidBrush;
    FBrushRowWarnTint: TGPSolidBrush;
    FBrushRowWarnStrip: TGPSolidBrush;
    FBrushRowErrTint: TGPSolidBrush;
    FBrushRowErrStrip: TGPSolidBrush;
    FPenFocus: TGPPen;
    FPenOnPrimary: TGPPen;
    FStrFmtNear: TGPStringFormat;
    FStrFmtFar: TGPStringFormat;
    FStrFmtCenter: TGPStringFormat;
    FSharedPath: TGPGraphicsPath;
    procedure SetRoundRectPath(APath: TGPGraphicsPath; const ARect: TGPRectF; ARadius: Single);
    procedure EnsureGdiPlusResources;
    procedure FreeGdiPlusResources;

    procedure SetDataState(const Value: THbDataState);
    function MakeCellKey(ARow, ACol: Integer): Int64; inline;
    function CellBounds(ARow, ACol: Integer): TRect;
    function BaseCellText(ARow, ACol: Integer): string;
    procedure PositionEditor;
    procedure EndEditSession;
    function TryCommitCellValue(ARow, ACol: Integer; const ANewValue: string;
      out AFailure: string): Boolean;
    function TryLeaveEditSession: Boolean;
    procedure RelayKeyToEditor(var Key: Word; Shift: TShiftState);
    procedure EditorKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    function ScaleDIP(APixels: Single): Single;
    procedure SetRowCount(Value: Integer);
    procedure SetRowHeight(Value: Integer);
    procedure SetHeaderHeight(Value: Integer);
    procedure UpdateScrollBars;
    // 令牌变化统一通知：THbDataGrid 是已注册控件，必须和 THbCustomControl 一样
    // 在系统外观/主题变化时重绘，否则高对比自动适配后网格仍是旧配色。
    procedure OnThemeChangedNotification(Sender: TObject);
  protected
    procedure Paint; override;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure Resize; override;
    procedure CreateWnd; override;
    procedure WMVScroll(var Message: TWMVScroll); message WM_VSCROLL;
    procedure CMMouseWheel(var Message: TCMMouseWheel); message CM_MOUSEWHEEL;
    procedure WMLButtonDblClk(var Message: TWMLButtonDblClk); message WM_LBUTTONDBLCLK;
    procedure WMChar(var Message: TWMChar); message WM_CHAR;
    procedure WMGetObject(var Message: TMessage); message WM_GETOBJECT;
    {$IF COMPILERVERSION >= 37.0}
    function InitUIAutomationProvider: IRawElementProviderSimple; override;
    {$ELSE}
    function InitUIAutomationProvider: IRawElementProviderSimple; virtual;
    {$IFEND}

    // IHbAutomationHost
    procedure RegisterProvider(AProvider: TObject);
    procedure UnregisterProvider(AProvider: TObject);
    function GetAutomationProvider: IRawElementProviderSimple;

    // IHbGridCellHost
    function GetCellText(ARow, ACol: Integer): string;
    function SetCellText(ARow, ACol: Integer; const AValue: string): HResult;
    function IsCellReadOnly(ARow, ACol: Integer): Boolean;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure AddColumn(const AField, ATitle: string; AWidth: Integer = 120;
      AType: THbGridColumnType = gctText; AAlign: TAlignment = taLeftJustify;
      AFillWeight: Single = 1.0; AIsReadOnly: Boolean = False);
    procedure ClearColumns;

    function ComputeSelectionStats: THbGridStats;
    procedure SelectRow(ARowIndex: Integer; AAddToSelection: Boolean = False);
    procedure SelectRange(AStartRow, AEndRow: Integer);
    procedure ClearSelection;
    procedure ScrollToRow(ARow: Integer); overload;
    procedure ScrollToRow(ARow: Integer; ASelect: Boolean); overload;

    /// <summary>
    /// Stable identity of the object a view row currently stands for. Never built
    /// from the row index: without an OnGetRowIdentity answer the key is invalid
    /// and the row is left out of the selection model.
    /// </summary>
    function RowScopeKey(ARow: Integer): THbScopeKey;

    // Layout & Fill
    procedure AutoFitColumns(AFillClientWidth: Boolean = True);

    // Cell Editing
    function StartEdit(ARow, ACol: Integer): Boolean;
    procedure SetEditText(const ANewText: string);
    function CommitEdit: Boolean;
    procedure CancelEdit;
    function IsEditing: Boolean;
    property EditState: THbCellEditState read FEditState;

    // Unsaved Changes
    function HasUnsavedChanges: Boolean;
    function IsCellUnsaved(ARow, ACol: Integer): Boolean;
    function GetUnsavedCellCount: Integer;
    procedure ClearUnsavedChanges;
    function GetCellTextEffective(ARow, ACol: Integer): string;

    // Coordinates & Hit Testing
    function GetCellAt(X, Y: Integer; out ARow, ACol: Integer): Boolean;
    function InvokeDrawCellForTest(ARow, ACol: Integer; AGraphics: TGPGraphics;
      out AHandled: Boolean): THbDrawCellContext;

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

    procedure SaveStateToManager(AManager: THbDisplayStateManager; const AGridId: string);
    procedure LoadStateFromManager(AManager: THbDisplayStateManager; const AGridId: string);
    function CreateGridProvider: TObject;

    property Columns: TList<THbGridColumnDef> read FColumns;
    property SelectedRows: TList<Integer> read FSelectedRows;
    property SelectedCol: Integer read FSelectedCol write FSelectedCol;
    property Selection: THbGridSelection read FSelection write FSelection;
    property ScrollTopRow: Integer read FScrollTopRow write ScrollToRow;
    property TouchpointId: string read FTouchpointId write FTouchpointId;
    property SurfaceId: string read FSurfaceId write FSurfaceId;
    property DataState: THbDataState read FDataState write SetDataState;
    property SelectionManager: THbSelectionManager read FSelectionManager write FSelectionManager;
    property CommandRouter: THbCommandRouter read FCommandRouter write FCommandRouter;
  published
    property Align;
    property Anchors;
    property RowCount: Integer read FRowCount write SetRowCount default 0;
    property RowHeight: Integer read FRowHeight write SetRowHeight default 34;
    property HeaderHeight: Integer read FHeaderHeight write SetHeaderHeight default 36;
    property FillColumnsToClientWidth: Boolean read FFillColumnsToClientWidth write FFillColumnsToClientWidth default False;
    property EmptyStateTitle: string read FEmptyStateTitle write FEmptyStateTitle;
    property EmptyStateHint: string read FEmptyStateHint write FEmptyStateHint;
    property OnGetCellText: THbGetCellTextEvent read FOnGetCellText write FOnGetCellText;
    property OnGetCellFloat: THbGetCellFloatEvent read FOnGetCellFloat write FOnGetCellFloat;
    property OnGetCellBool: THbGetCellBoolEvent read FOnGetCellBool write FOnGetCellBool;
    property OnCellToggle: THbCellToggleEvent read FOnCellToggle write FOnCellToggle;
    property OnCellValidate: THbCellValidateEvent read FOnCellValidate write FOnCellValidate;
    property OnCellCommit: THbCellCommitEvent read FOnCellCommit write FOnCellCommit;
    property OnCellCancel: THbCellCancelEvent read FOnCellCancel write FOnCellCancel;
    property OnColumnSort: THbGridSortEvent read FOnColumnSort write FOnColumnSort;
    property OnGetRowIdentity: THbGetRowIdentityEvent read FOnGetRowIdentity write FOnGetRowIdentity;
    property OnGetRowState: THbGetRowStateEvent read FOnGetRowState write FOnGetRowState;
    property OnPasteText: THbGridPasteTextEvent read FOnPasteText write FOnPasteText;
    property OnDrawCell: THbDrawCellEvent read FOnDrawCell write FOnDrawCell;
    property RowScopeRef: string read FRowScopeRef write FRowScopeRef;
    property RowDataSourceRef: string read FRowDataSourceRef write FRowDataSourceRef;
    property OnClick;
    property OnDblClick;
    property Enabled;
    property Visible;
    property TabStop default True;
  end;

  THbGrid = THbDataGrid;

implementation

function THbDataGrid.MakeCellKey(ARow, ACol: Integer): Int64;
begin
  Result := (Int64(ARow) shl 32) or (Cardinal(ACol));
end;

function THbDataGrid.ScaleDIP(APixels: Single): Single;
begin
  Result := APixels * (CurrentPPI / 96.0);
end;

{ THbDataGrid }

constructor THbDataGrid.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 700;
  Height := 400;
  FRowCount := 0;
  FRowHeight := 34;
  FHeaderHeight := 36;
  FRowHeightDip := 34.0;
  FHeaderHeightDip := 36.0;
  FScrollTopRow := 0;
  FSelectedCol := 0;
  FColumns := TList<THbGridColumnDef>.Create;
  FSelectedRows := TList<Integer>.Create;
  FUnsavedCells := TDictionary<Int64, string>.Create;
  FEditState := THbCellEditState.Idle;
  FRowScopeRef := 'grid';
  FRowDataSourceRef := 'local';
  FSelection.StartRow := -1;
  FSelection.EndRow := -1;
  FSelection.StartCol := -1;
  FSelection.EndCol := -1;

  FEmptyStateTitle := '暂无数据';
  FEmptyStateHint := '当前筛选或查询结果为空';
  FFillColumnsToClientWidth := False;

  DoubleBuffered := True;
  TabStop := True;
  FRegisteredProviders := TList<TObject>.Create;

  THbTheme.AddListener(OnThemeChangedNotification);

  FEditor := TEdit.Create(Self);
  FEditor.Parent := Self;
  FEditor.BorderStyle := bsNone;
  FEditor.Ctl3D := False;
  FEditor.Visible := False;
  FEditor.OnKeyDown := EditorKeyDown;
end;

destructor THbDataGrid.Destroy;
var
  Prov: TObject;
begin
  FreeGdiPlusResources;
  THbTheme.RemoveListener(OnThemeChangedNotification);
  if Assigned(FRegisteredProviders) then
  begin
    for Prov in FRegisteredProviders.ToArray do
    begin
      if Prov is THbBaseAutomationProvider then
        THbBaseAutomationProvider(Prov).Disconnect;
    end;
    FRegisteredProviders.Free;
    FRegisteredProviders := nil;
  end;
  FExportedGridProvider := nil;
  FUnsavedCells.Free;
  FSelectedRows.Free;
  FColumns.Free;
  inherited Destroy;
end;

procedure THbDataGrid.OnThemeChangedNotification(Sender: TObject);
begin
  Invalidate;
end;

procedure THbDataGrid.FreeGdiPlusResources;
begin
  FreeAndNil(FStrFmtCenter);
  FreeAndNil(FStrFmtFar);
  FreeAndNil(FStrFmtNear);
  FreeAndNil(FPenOnPrimary);
  FreeAndNil(FPenFocus);
  FreeAndNil(FBrushRowErrStrip);
  FreeAndNil(FBrushRowErrTint);
  FreeAndNil(FBrushRowWarnStrip);
  FreeAndNil(FBrushRowWarnTint);
  FreeAndNil(FBrushSunken);
  FreeAndNil(FBrushSurface);
  FreeAndNil(FBrushPrimary);
  FreeAndNil(FBrushWarning);
  FreeAndNil(FBrushMuted);
  FreeAndNil(FBrushInk);
  FreeAndNil(FBrushSel);
  FreeAndNil(FBrushRowAlt);
  FreeAndNil(FBrushHdr);
  FreeAndNil(FFontEmptyHint);
  FreeAndNil(FFontEmptyTitle);
  FreeAndNil(FFontCell);
  FreeAndNil(FFontHdr);
  FreeAndNil(FFontFamily);
  FreeAndNil(FPenBorder);
  FreeAndNil(FSharedPath);
  FreeAndNil(FBrushBg);
  FGdiResourcesValid := False;
end;

procedure THbDataGrid.EnsureGdiPlusResources;
var
  Tokens: THbTokens;
  CurrentDPI: Integer;
  Rev: Int64;
begin
  Tokens := THbTheme.Tokens;
  Rev := THbTheme.TokenRevision;
  CurrentDPI := CurrentPPI;
  if FGdiResourcesValid and (FLastThemeRevision = Rev) and (FLastDPI = CurrentDPI) then
    Exit;

  FreeGdiPlusResources;

  FBrushBg := TGPSolidBrush.Create(ColorToARGB(Tokens.Sunken));
  FPenBorder := TGPPen.Create(ColorToARGB(Tokens.Border), 1.0);
  FFontFamily := TGPFontFamily.Create(Tokens.FontFamily);
  FFontHdr := TGPFont.Create(FFontFamily, ScaleDIP(Tokens.SizeS), FontStyleBold, UnitPixel);
  FFontCell := TGPFont.Create(FFontFamily, ScaleDIP(Tokens.SizeS), FontStyleRegular, UnitPixel);
  FFontEmptyTitle := TGPFont.Create(FFontFamily, ScaleDIP(Tokens.SizeM), FontStyleBold, UnitPixel);
  FFontEmptyHint := TGPFont.Create(FFontFamily, ScaleDIP(Tokens.SizeS), FontStyleRegular, UnitPixel);

  FBrushHdr := TGPSolidBrush.Create(ColorToARGB(Tokens.SurfaceAlt));
  FBrushRowAlt := TGPSolidBrush.Create(ColorToARGB(Tokens.Surface));
  FBrushSel := TGPSolidBrush.Create(ColorToARGB(Tokens.Primary, 40));
  FBrushInk := TGPSolidBrush.Create(ColorToARGB(Tokens.Ink));
  FBrushMuted := TGPSolidBrush.Create(ColorToARGB(Tokens.InkMuted));
  FBrushWarning := TGPSolidBrush.Create(MakeColor(255, 245, 158, 11));
  FBrushPrimary := TGPSolidBrush.Create(ColorToARGB(Tokens.Primary));
  FBrushSurface := TGPSolidBrush.Create(ColorToARGB(Tokens.Surface));
  FBrushSunken := TGPSolidBrush.Create(ColorToARGB(Tokens.Sunken));
  FBrushRowWarnTint := TGPSolidBrush.Create(ColorToARGB(BlendAlphaColor(Tokens.Surface, Tokens.Warning, 0.12)));
  FBrushRowWarnStrip := TGPSolidBrush.Create(ColorToARGB(Tokens.Warning));
  FBrushRowErrTint := TGPSolidBrush.Create(ColorToARGB(BlendAlphaColor(Tokens.Surface, Tokens.Danger, 0.12)));
  FBrushRowErrStrip := TGPSolidBrush.Create(ColorToARGB(Tokens.Danger));

  FPenFocus := TGPPen.Create(ColorToARGB(Tokens.FocusRing), 2.0);
  FPenOnPrimary := TGPPen.Create(ColorToARGB(Tokens.OnPrimary), 1.6);

  FStrFmtNear := TGPStringFormat.Create;
  FStrFmtNear.SetAlignment(StringAlignmentNear);
  FStrFmtNear.SetLineAlignment(StringAlignmentCenter);
  FStrFmtNear.SetFormatFlags(FStrFmtNear.GetFormatFlags or StringFormatFlagsNoWrap);
  FStrFmtNear.SetTrimming(StringTrimmingEllipsisCharacter);

  FStrFmtFar := TGPStringFormat.Create;
  FStrFmtFar.SetAlignment(StringAlignmentFar);
  FStrFmtFar.SetLineAlignment(StringAlignmentCenter);
  FStrFmtFar.SetFormatFlags(FStrFmtFar.GetFormatFlags or StringFormatFlagsNoWrap);
  FStrFmtFar.SetTrimming(StringTrimmingEllipsisCharacter);

  FStrFmtCenter := TGPStringFormat.Create;
  FStrFmtCenter.SetAlignment(StringAlignmentCenter);
  FStrFmtCenter.SetLineAlignment(StringAlignmentCenter);
  FStrFmtCenter.SetFormatFlags(FStrFmtCenter.GetFormatFlags or StringFormatFlagsNoWrap);
  FStrFmtCenter.SetTrimming(StringTrimmingEllipsisCharacter);
  FSharedPath := TGPGraphicsPath.Create;

  FLastThemeRevision := Rev;
  FLastDPI := CurrentDPI;
  FGdiResourcesValid := True;
end;

/// <summary>
/// Value as it stands outside the open edit buffer: the pending (unsaved) overlay
/// if one exists, otherwise the source value. The commit gate compares against
/// this, never against the live editor text, otherwise a session that re-types
/// the same value would compare a cell against itself.
/// </summary>
function THbDataGrid.BaseCellText(ARow, ACol: Integer): string;
var
  Key: Int64;
begin
  Key := MakeCellKey(ARow, ACol);
  if FUnsavedCells.TryGetValue(Key, Result) then
    Exit;
  Result := '';
  if Assigned(FOnGetCellText) then
    FOnGetCellText(Self, ARow, ACol, Result);
end;

function THbDataGrid.CellBounds(ARow, ACol: Integer): TRect;
var
  C, CurX: Integer;
begin
  Result := Rect(0, 0, 0, 0);
  if (ARow < 0) or (ARow >= FRowCount) or (ACol < 0) or (ACol >= FColumns.Count) then
    Exit;
  CurX := 0;
  for C := 0 to ACol - 1 do
    if FColumns[C].Visible then
      Inc(CurX, FColumns[C].Width);
  Result := Rect(CurX + 2, FHeaderHeight + (ARow - FScrollTopRow) * FRowHeight + 2,
    CurX + FColumns[ACol].Width - 2,
    FHeaderHeight + (ARow - FScrollTopRow + 1) * FRowHeight - 2);
end;

procedure THbDataGrid.PositionEditor;
var
  B: TRect;
  Tokens: THbTokens;
begin
  if not FEditState.IsEditing then
    Exit;
  B := CellBounds(FEditState.Row, FEditState.Col);
  Tokens := THbTheme.Tokens;
  FEditor.SetBounds(B.Left, B.Top, B.Right - B.Left, B.Bottom - B.Top);
  FEditor.Color := ColorToRGB(AlphaColorToColor(Tokens.Surface));
  FEditor.Font.Name := Tokens.FontFamily;
  FEditor.Font.Color := ColorToRGB(AlphaColorToColor(Tokens.Ink));
  FEditor.Font.Height := -Round(ScaleDIP(Tokens.SizeS));
  FEditor.Visible := True;
  FEditor.BringToFront;
end;

procedure THbDataGrid.SetRowCount(Value: Integer);
begin
  if FRowCount <> Value then
  begin
    if not TryLeaveEditSession then
      CancelEdit; // 结构变化后草稿在旧坐标无处可留，按明确取消回调通知，不静默覆盖
    FRowCount := Value;
    if FRowCount = 0 then
      FSelectedRows.Clear;
    UpdateScrollBars;
    Invalidate;
  end;
end;

procedure THbDataGrid.SetRowHeight(Value: Integer);
begin
  FRowHeightDip := Value * 96.0 / Max(96, CurrentPPI);
  if FRowHeight <> Value then
  begin
    FRowHeight := Value;
    UpdateScrollBars;
    Invalidate;
  end;
end;

procedure THbDataGrid.SetHeaderHeight(Value: Integer);
begin
  FHeaderHeightDip := Value * 96.0 / Max(96, CurrentPPI);
  if FHeaderHeight <> Value then
  begin
    FHeaderHeight := Value;
    UpdateScrollBars;
    Invalidate;
  end;
end;

procedure THbDataGrid.UpdateScrollBars;
var
  SI: TScrollInfo;
  VisRows: Integer;
begin
  if not HandleAllocated then
    Exit;
  VisRows := Max(1, (Height - FHeaderHeight) div Max(1, FRowHeight));
  if (FRowCount <= VisRows) or (FRowCount <= 0) then
  begin
    ShowScrollBar(Handle, SB_VERT, False);
    Exit;
  end;
  SI := Default(TScrollInfo);
  SI.cbSize := SizeOf(SI);
  SI.fMask := SIF_RANGE or SIF_PAGE or SIF_POS;
  SI.nMin := 0;
  SI.nMax := Max(0, FRowCount - 1);
  SI.nPage := VisRows;
  SI.nPos := FScrollTopRow;
  SetScrollInfo(Handle, SB_VERT, SI, False);
end;

procedure THbDataGrid.ScrollToRow(ARow: Integer);
var
  MaxTop: Integer;
  VisRows: Integer;
begin
  VisRows := Max(1, (Height - FHeaderHeight) div Max(1, FRowHeight));
  MaxTop := Max(0, FRowCount - VisRows);
  FScrollTopRow := EnsureRange(ARow, 0, MaxTop);
  UpdateScrollBars;
  PositionEditor;
  Invalidate;
end;

procedure THbDataGrid.ScrollToRow(ARow: Integer; ASelect: Boolean);
var
  TargetRow: Integer;
begin
  if FRowCount <= 0 then
    Exit;
  TargetRow := EnsureRange(ARow, 0, FRowCount - 1);
  ScrollToRow(TargetRow);
  if ASelect then
    SelectRow(TargetRow, False);
end;

procedure THbDataGrid.Resize;
begin
  inherited Resize;
  if FFillColumnsToClientWidth then
    AutoFitColumns(True);
  UpdateScrollBars;
  PositionEditor;
end;

procedure THbDataGrid.WMLButtonDblClk(var Message: TWMLButtonDblClk);
var
  R, C: Integer;
begin
  inherited;
  if GetCellAt(Message.XPos, Message.YPos, R, C) then
    StartEdit(R, C);
  DblClick;
end;

procedure THbDataGrid.CreateWnd;
begin
  inherited CreateWnd;
  FRowHeight := Round(ScaleDIP(34.0));
  FHeaderHeight := Round(ScaleDIP(36.0));
  UpdateScrollBars;
end;

procedure THbDataGrid.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited ChangeScale(M, D, isDpiChange);
  if isDpiChange then
  begin
    var LPPI := Max(96, CurrentPPI);
    FRowHeight := Max(20, Round(FRowHeightDip * LPPI / 96.0));
    FHeaderHeight := Max(24, Round(FHeaderHeightDip * LPPI / 96.0));
    FGdiResourcesValid := False;
    Invalidate;
  end;
end;

procedure THbDataGrid.WMVScroll(var Message: TWMVScroll);
var
  VisRows: Integer;
  SI: TScrollInfo;
begin
  VisRows := Max(1, (Height - FHeaderHeight) div Max(1, FRowHeight));
  case Message.ScrollCode of
    SB_LINEUP:   ScrollToRow(FScrollTopRow - 1);
    SB_LINEDOWN: ScrollToRow(FScrollTopRow + 1);
    SB_PAGEUP:   ScrollToRow(FScrollTopRow - VisRows);
    SB_PAGEDOWN: ScrollToRow(FScrollTopRow + VisRows);
    SB_THUMBPOSITION, SB_THUMBTRACK:
    begin
      SI := Default(TScrollInfo);
      SI.cbSize := SizeOf(SI);
      SI.fMask := SIF_TRACKPOS;
      if GetScrollInfo(Handle, SB_VERT, SI) then
        ScrollToRow(SI.nTrackPos)
      else
        ScrollToRow(Message.Pos);
    end;
    SB_TOP:      ScrollToRow(0);
    SB_BOTTOM:   ScrollToRow(FRowCount - 1);
  end;
end;

procedure THbDataGrid.CMMouseWheel(var Message: TCMMouseWheel);
begin
  inherited;
  if Message.WheelDelta > 0 then
    ScrollToRow(FScrollTopRow - 3)
  else
    ScrollToRow(FScrollTopRow + 3);
  Message.Result := 1;
end;

procedure THbDataGrid.AddColumn(const AField, ATitle: string; AWidth: Integer;
  AType: THbGridColumnType; AAlign: TAlignment; AFillWeight: Single; AIsReadOnly: Boolean);
var
  Col: THbGridColumnDef;
begin
  Col := THbGridColumnDef.Create(AField, ATitle, AWidth, AType, AAlign);
  Col.FillWeight := AFillWeight;
  Col.IsReadOnly := AIsReadOnly;
  FColumns.Add(Col);
  Invalidate;
end;

procedure THbDataGrid.ClearColumns;
begin
  if not TryLeaveEditSession then
    CancelEdit;
  FColumns.Clear;
  Invalidate;
end;

procedure THbDataGrid.AutoFitColumns(AFillClientWidth: Boolean);
var
  TotalFixedW, TotalWeight: Single;
  AvailW, RemainW: Single;
  C, VisCount: Integer;
  Col: THbGridColumnDef;
  AllocW: Integer;
  VScrollW: Integer;
begin
  if FColumns.Count = 0 then
    Exit;

  VScrollW := 0;
  if FRowCount * FRowHeight > Height - FHeaderHeight then
    VScrollW := GetSystemMetrics(SM_CXVSCROLL);

  if (Parent = nil) and not HandleAllocated then
    AvailW := Width - VScrollW - 2
  else
    AvailW := ClientWidth - VScrollW - 2;
  if AvailW <= 0 then
    Exit;

  TotalFixedW := 0;
  TotalWeight := 0;
  VisCount := 0;

  for C := 0 to FColumns.Count - 1 do
  begin
    if FColumns[C].Visible then
    begin
      Inc(VisCount);
      if FColumns[C].FillWeight > 0 then
        TotalWeight := TotalWeight + FColumns[C].FillWeight
      else
        TotalFixedW := TotalFixedW + FColumns[C].Width;
    end;
  end;

  if (TotalWeight > 0) and AFillClientWidth then
  begin
    RemainW := AvailW - TotalFixedW;
    if RemainW < VisCount * 40 then
      RemainW := VisCount * 40;

    for C := 0 to FColumns.Count - 1 do
    begin
      if FColumns[C].Visible and (FColumns[C].FillWeight > 0) then
      begin
        Col := FColumns[C];
        AllocW := Round((Col.FillWeight / TotalWeight) * RemainW);
        if AllocW < Col.MinWidth then
          AllocW := Col.MinWidth;
        Col.Width := AllocW;
        FColumns[C] := Col;
      end;
    end;
  end;

  Invalidate;
end;

function THbDataGrid.GetCellAt(X, Y: Integer; out ARow, ACol: Integer): Boolean;
var
  C: Integer;
  CurX: Integer;
begin
  ARow := -1;
  ACol := -1;
  if (Y > FHeaderHeight) and (FRowHeight > 0) then
  begin
    ARow := FScrollTopRow + (Y - FHeaderHeight) div FRowHeight;
    if (ARow >= 0) and (ARow < FRowCount) then
    begin
      CurX := 0;
      for C := 0 to FColumns.Count - 1 do
      begin
        if FColumns[C].Visible then
        begin
          if (X >= CurX) and (X < CurX + FColumns[C].Width) then
          begin
            ACol := C;
            Exit(True);
          end;
          Inc(CurX, FColumns[C].Width);
        end;
      end;
    end;
  end;
  Result := False;
end;

function THbDataGrid.StartEdit(ARow, ACol: Integer): Boolean;
begin
  Result := False;
  if (ARow < 0) or (ARow >= FRowCount) or (ACol < 0) or (ACol >= FColumns.Count) then
    Exit;
  if FColumns[ACol].IsReadOnly then
    Exit;
  // 唯一编辑会话规则：旧格没有成功提交时，切格、双击、回车或同格重开都不得
  // 覆盖它的草稿；会话连同草稿、拒绝原因和归属格留在原处。
  if not TryLeaveEditSession then
    Exit;

  FEditState := THbCellEditState.Start(ARow, ACol, GetCellTextEffective(ARow, ACol));
  FSelectedCol := ACol;
  SelectRow(ARow, False);
  FEditor.Text := FEditState.OriginalText;
  PositionEditor;
  if IsWindowVisible(Handle) and FEditor.CanFocus then
    FEditor.SetFocus;
  FEditor.SelStart := Length(FEditor.Text);
  FEditor.SelLength := 0;
  Invalidate;
  Result := True;
end;

procedure THbDataGrid.SetEditText(const ANewText: string);
begin
  if FEditState.IsEditing then
    FEditor.Text := ANewText;
end;

/// <summary>
/// The single domain gate every cell write must pass: UIA ValuePattern,
/// programmatic SetCellText and the keyboard commit path all call this and get
/// the same decision. The previous value is read before the write, so a commit
/// callback can never observe new-as-old.
/// </summary>
function THbDataGrid.TryCommitCellValue(ARow, ACol: Integer; const ANewValue: string;
  out AFailure: string): Boolean;
var
  OldValue: string;
  CanCommit: Boolean;
begin
  AFailure := '';
  if (ARow < 0) or (ARow >= FRowCount) or (ACol < 0) or (ACol >= FColumns.Count) then
  begin
    AFailure := 'CELL_OUT_OF_RANGE';
    Exit(False);
  end;
  if FColumns[ACol].IsReadOnly then
  begin
    AFailure := 'CELL_READ_ONLY';
    Exit(False);
  end;

  CanCommit := True;
  if Assigned(FOnCellValidate) then
    FOnCellValidate(Self, ARow, ACol, ANewValue, CanCommit);
  if not CanCommit then
  begin
    AFailure := 'CELL_VALIDATION_REJECTED';
    Exit(False);
  end;

  OldValue := BaseCellText(ARow, ACol);
  if OldValue = ANewValue then
    Exit(True);

  FUnsavedCells.AddOrSetValue(MakeCellKey(ARow, ACol), ANewValue);
  if Assigned(FOnCellCommit) then
    FOnCellCommit(Self, ARow, ACol, OldValue, ANewValue);
  Invalidate;
  Result := True;
end;

procedure THbDataGrid.EndEditSession;
begin
  FEditor.Visible := False;
  FEditState := THbCellEditState.Idle;
  Invalidate;
end;

function THbDataGrid.CommitEdit: Boolean;
var
  Reason: string;
begin
  if not FEditState.IsEditing then
    Exit(False);
  Result := TryCommitCellValue(FEditState.Row, FEditState.Col, FEditor.Text, Reason);
  if Result then
    EndEditSession
  else
    FEditState.FailureReason := Reason;
end;

/// <summary>
/// The one rule every entry point uses before it would end or replace the open
/// session: commit through the single gate, and only leave when the gate accepted.
/// A rejected session stays live with its draft, reason and owning cell intact,
/// so no entry point can silently drop what the user has not committed.
/// </summary>
function THbDataGrid.TryLeaveEditSession: Boolean;
begin
  if not FEditState.IsEditing then
    Exit(True);
  Result := CommitEdit;
end;

procedure THbDataGrid.CancelEdit;
begin
  if FEditState.IsEditing then
  begin
    if Assigned(FOnCellCancel) then
      FOnCellCancel(Self, FEditState.Row, FEditState.Col);
    EndEditSession;
  end;
end;

function THbDataGrid.IsEditing: Boolean;
begin
  Result := FEditState.IsEditing;
end;

function THbDataGrid.HasUnsavedChanges: Boolean;
begin
  Result := (FUnsavedCells.Count > 0);
end;

function THbDataGrid.IsCellUnsaved(ARow, ACol: Integer): Boolean;
begin
  Result := FUnsavedCells.ContainsKey(MakeCellKey(ARow, ACol));
end;

function THbDataGrid.GetUnsavedCellCount: Integer;
begin
  Result := FUnsavedCells.Count;
end;

procedure THbDataGrid.ClearUnsavedChanges;
begin
  FUnsavedCells.Clear;
  Invalidate;
end;

function THbDataGrid.GetCellTextEffective(ARow, ACol: Integer): string;
begin
  if FEditState.IsEditing and (FEditState.Row = ARow) and (FEditState.Col = ACol) then
    Exit(FEditor.Text);
  Result := BaseCellText(ARow, ACol);
end;

function THbDataGrid.RowScopeKey(ARow: Integer): THbScopeKey;
var
  ObjectRef: string;
begin
  Result := Default(THbScopeKey);
  if (ARow < 0) or (ARow >= FRowCount) then
    Exit;
  ObjectRef := '';
  if Assigned(FOnGetRowIdentity) then
    FOnGetRowIdentity(Self, ARow, ObjectRef);
  if Trim(ObjectRef) = '' then
    Exit; // 数据所有者没给身份就没有身份：宁可少选，也不用行号伪装对象ID
  Result := THbScopeKey.Create(FRowScopeRef, FRowDataSourceRef, ObjectRef);
end;

procedure THbDataGrid.SelectRow(ARowIndex: Integer; AAddToSelection: Boolean);
var
  Key: THbScopeKey;
begin
  if not AAddToSelection then
    FSelectedRows.Clear;

  if (ARowIndex >= 0) and (ARowIndex < FRowCount) then
  begin
    if not FSelectedRows.Contains(ARowIndex) then
      FSelectedRows.Add(ARowIndex);
    FSelection.StartRow := ARowIndex;
    FSelection.EndRow := ARowIndex;

    if Assigned(FSelectionManager) then
    begin
      if not AAddToSelection then
        FSelectionManager.DeselectAll;
      Key := RowScopeKey(ARowIndex);
      if Key.IsValid then
      begin
        FSelectionManager.SetChecked(Key, True);
        FSelectionManager.SetFocus(ARowIndex, Key);
      end;
    end;
  end;
  Invalidate;
  RecordGridInteraction('SelectRow', ARowIndex);
end;

procedure THbDataGrid.SelectRange(AStartRow, AEndRow: Integer);
var
  LowRow, HighRow, R: Integer;
  RangeKeys: TArray<THbScopeKey>;
begin
  FSelectedRows.Clear;
  if FRowCount <= 0 then
    Exit;
  LowRow := Max(0, Min(AStartRow, AEndRow));
  HighRow := Min(FRowCount - 1, Max(AStartRow, AEndRow));
  for R := LowRow to HighRow do
    FSelectedRows.Add(R);
  FSelection.StartRow := LowRow;
  FSelection.EndRow := HighRow;

  if Assigned(FSelectionManager) then
  begin
    SetLength(RangeKeys, HighRow - LowRow + 1);
    for R := LowRow to HighRow do
      RangeKeys[R - LowRow] := RowScopeKey(R);
    FSelectionManager.SelectRange(LowRow, HighRow, RangeKeys, False);
  end;

  Invalidate;
  RecordGridInteraction('SelectRange', LowRow);
end;

procedure THbDataGrid.ClearSelection;
begin
  FSelectedRows.Clear;
  FSelection.StartRow := -1;
  FSelection.EndRow := -1;
  if Assigned(FSelectionManager) then
    FSelectionManager.DeselectAll;
  Invalidate;
  RecordGridInteraction('ClearSelection', -1);
end;

function THbDataGrid.ComputeSelectionStats: THbGridStats;
var
  R, C: Integer;
  ValStr: string;
  ValFloat: Double;
begin
  Result := Default(THbGridStats);
  Result.SelectedRowCount := FSelectedRows.Count;

  if FSelectedRows.Count = 0 then
    Exit;

  for R in FSelectedRows do
  begin
    for C := 0 to FColumns.Count - 1 do
    begin
      Inc(Result.SelectedCellCount);
      if FColumns[C].ColType in [gctFloat, gctInteger] then
      begin
        ValFloat := 0.0;
        if Assigned(FOnGetCellFloat) then
        begin
          FOnGetCellFloat(Self, R, C, ValFloat);
          Inc(Result.NumericCount);
          Result.SumValue := Result.SumValue + ValFloat;
          if (Result.NumericCount = 1) or (ValFloat < Result.MinValue) then
            Result.MinValue := ValFloat;
          if (Result.NumericCount = 1) or (ValFloat > Result.MaxValue) then
            Result.MaxValue := ValFloat;
        end
        else
        begin
          ValStr := GetCellTextEffective(R, C);
          if TryStrToFloat(ValStr, ValFloat) then
          begin
            Inc(Result.NumericCount);
            Result.SumValue := Result.SumValue + ValFloat;
            if (Result.NumericCount = 1) or (ValFloat < Result.MinValue) then
              Result.MinValue := ValFloat;
            if (Result.NumericCount = 1) or (ValFloat > Result.MaxValue) then
              Result.MaxValue := ValFloat;
          end;
        end;
      end;
    end;
  end;

  if Result.NumericCount > 0 then
    Result.AvgValue := Result.SumValue / Result.NumericCount;
end;

procedure THbDataGrid.SetRoundRectPath(APath: TGPGraphicsPath; const ARect: TGPRectF; ARadius: Single);
var
  Diameter: Single;
begin
  APath.Reset;
  Diameter := ARadius * 2.0;
  if Diameter > ARect.Width then Diameter := ARect.Width;
  if Diameter > ARect.Height then Diameter := ARect.Height;

  if Diameter <= 0.1 then
  begin
    APath.AddRectangle(ARect);
    Exit;
  end;

  APath.AddArc(ARect.X, ARect.Y, Diameter, Diameter, 180, 90);
  APath.AddArc(ARect.X + ARect.Width - Diameter, ARect.Y, Diameter, Diameter, 270, 90);
  APath.AddArc(ARect.X + ARect.Width - Diameter, ARect.Y + ARect.Height - Diameter, Diameter, Diameter, 0, 90);
  APath.AddArc(ARect.X, ARect.Y + ARect.Height - Diameter, Diameter, Diameter, 90, 90);
  APath.CloseFigure;
end;

procedure THbDataGrid.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  ClickedRow, ClickedCol, C: Integer;
  CurX: Single;
  CurVal: Boolean;
  ValStr: string;
  Col: THbGridColumnDef;
  NewSort: THbGridSortOrder;
begin
  try
    if CanFocus then
      SetFocus;
  except
  end;
  if Assigned(OnMouseDown) then
    OnMouseDown(Self, Button, Shift, X, Y);

  // 1. Column Header Click (Sort)
  if Y <= FHeaderHeight then
  begin
    NewSort := gsoNone;
    CurX := 0.0;
    for C := 0 to FColumns.Count - 1 do
    begin
      if FColumns[C].Visible then
      begin
        if (X >= CurX) and (X < CurX + FColumns[C].Width) then
        begin
          if FColumns[C].IsSortable then
          begin
            Col := FColumns[C];
            case Col.SortOrder of
              gsoNone:      NewSort := gsoAscending;
              gsoAscending: NewSort := gsoDescending;
              gsoDescending: NewSort := gsoNone;
            end;
            Col.SortOrder := NewSort;
            FColumns[C] := Col;

            if Assigned(FOnColumnSort) then
              FOnColumnSort(Self, C, NewSort);

            Invalidate;
          end;
          Exit;
        end;
        CurX := CurX + FColumns[C].Width;
      end;
    end;
    Exit;
  end;

  // 2. Cell Click
  if (Y > FHeaderHeight) and (FRowHeight > 0) then
  begin
    if not TryLeaveEditSession then
      Exit;

    if GetCellAt(X, Y, ClickedRow, ClickedCol) then
    begin
      FSelectedCol := ClickedCol;

      // Toggle switch / checkbox
      if FColumns[ClickedCol].ColType in [gctToggleSwitch, gctCheckbox] then
      begin
        CurVal := False;
        if Assigned(FOnGetCellBool) then
          FOnGetCellBool(Self, ClickedRow, ClickedCol, CurVal)
        else
        begin
          ValStr := GetCellTextEffective(ClickedRow, ClickedCol);
          CurVal := SameText(ValStr, '1') or SameText(ValStr, 'true') or SameText(ValStr, 'on');
        end;

        if Assigned(FOnCellToggle) then
          FOnCellToggle(Self, ClickedRow, ClickedCol, not CurVal);

        Invalidate;
        Exit;
      end;

      if (ssShift in Shift) and (FSelection.StartRow >= 0) then
        SelectRange(FSelection.StartRow, ClickedRow)
      else
        SelectRow(ClickedRow, ssCtrl in Shift);
    end;
  end;
end;

procedure THbDataGrid.KeyDown(var Key: Word; Shift: TShiftState);
var
  FirstRow, LastRow, StartRow, StartCol: Integer;
  PasteText: string;
  Handled: Boolean;
begin
  inherited KeyDown(Key, Shift);

  if FEditState.IsEditing then
  begin
    // 编辑会话期间网格不再模拟光标/选区/删除：按键原样交给就地编辑控件，
    // 由 Windows 编辑控件维护真实光标、选区、删除与剪贴板语义。
    RelayKeyToEditor(Key, Shift);
    Key := 0;
    Exit;
  end;

  if (Key = Ord('V')) and (ssCtrl in Shift) and (not (ssAlt in Shift)) and (not (ssShift in Shift)) then
  begin
    if Assigned(FOnPasteText) then
    begin
      PasteText := '';
      try
        if Clipboard.HasFormat(CF_TEXT) then
          PasteText := Clipboard.AsText;
      except
        PasteText := '';
      end;
      if FSelectedRows.Count > 0 then
        StartRow := FSelectedRows[0]
      else
        StartRow := 0;
      StartCol := EnsureRange(FSelectedCol, 0, Max(0, FColumns.Count - 1));
      Handled := False;
      FOnPasteText(Self, PasteText, StartRow, StartCol, Handled);
      if Handled then
      begin
        Key := 0;
        Invalidate;
        Exit;
      end;
    end;
  end;

  case Key of
    VK_DOWN:
      begin
        if FSelectedRows.Count > 0 then
        begin
          LastRow := FSelectedRows[FSelectedRows.Count - 1];
          if LastRow < FRowCount - 1 then
            SelectRow(LastRow + 1, ssShift in Shift);
        end
        else if FRowCount > 0 then
          SelectRow(0, False);
      end;

    VK_UP:
      begin
        if FSelectedRows.Count > 0 then
        begin
          FirstRow := FSelectedRows[0];
          if FirstRow > 0 then
            SelectRow(FirstRow - 1, ssShift in Shift);
        end;
      end;

    VK_LEFT:
      begin
        if FSelectedCol > 0 then
        begin
          Dec(FSelectedCol);
          Invalidate;
        end;
      end;

    VK_RIGHT:
      begin
        if FSelectedCol < FColumns.Count - 1 then
        begin
          Inc(FSelectedCol);
          Invalidate;
        end;
      end;

    VK_RETURN, VK_F2:
      begin
        if (FSelectedRows.Count > 0) and (FSelectedCol >= 0) and (FSelectedCol < FColumns.Count) then
          StartEdit(FSelectedRows[0], FSelectedCol);
      end;
  end;
end;

procedure THbDataGrid.RelayKeyToEditor(var Key: Word; Shift: TShiftState);
var
  KS: TKeyboardState;
  PrevShift, PrevCtrl, PrevMenu: Byte;
begin
  if not FEditor.HandleAllocated then
    Exit;
  // 合成按键（父级转发、自动化夹具）不携带真实键盘状态，而 Windows 编辑控件靠
  // GetKeyState 判定是否扩展选区，故按参数声明的修饰键临时写入线程键盘状态。
  GetKeyboardState(KS);
  PrevShift := KS[VK_SHIFT];
  PrevCtrl := KS[VK_CONTROL];
  PrevMenu := KS[VK_MENU];
  if ssShift in Shift then
    KS[VK_SHIFT] := $80
  else
    KS[VK_SHIFT] := KS[VK_SHIFT] and $7F;
  if ssCtrl in Shift then
    KS[VK_CONTROL] := $80
  else
    KS[VK_CONTROL] := KS[VK_CONTROL] and $7F;
  if ssAlt in Shift then
    KS[VK_MENU] := $80
  else
    KS[VK_MENU] := KS[VK_MENU] and $7F;
  SetKeyboardState(KS);
  try
    SendMessage(FEditor.Handle, WM_KEYDOWN, Key, 1);
    // 0xC0000001 是 WM_KEYUP 的“重复1次+前次按下+释放转移”位组合，超出 32 位有符号
    // LPARAM 的正数范围；显式按位宽转换，避免 Debug 范围检查把正常按键变成 ERangeError。
    SendMessage(FEditor.Handle, WM_KEYUP, Key, LPARAM(Int32($C0000001)));
  finally
    KS[VK_SHIFT] := PrevShift;
    KS[VK_CONTROL] := PrevCtrl;
    KS[VK_MENU] := PrevMenu;
    SetKeyboardState(KS);
  end;
end;

procedure THbDataGrid.EditorKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if not FEditState.IsEditing then
    Exit;
  case Key of
    VK_RETURN: CommitEdit;
    VK_ESCAPE: CancelEdit;
  else
    Exit;
  end;
  Key := 0;
end;

procedure THbDataGrid.WMChar(var Message: TWMChar);
begin
  if not FEditState.IsEditing then
  begin
    inherited;
    Exit;
  end;
  case Message.CharCode of
    13: CommitEdit;
    27: CancelEdit;
  else
    if FEditor.HandleAllocated then
      // repeat count 非零，否则 Windows 编辑控件会忽略该字符
      SendMessage(FEditor.Handle, WM_CHAR, Message.CharCode, 1);
  end;
  Message.Result := 0;
end;

procedure THbDataGrid.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  CurX, CurY, FillW: Single;
  C, R, VisibleRows: Integer;
  Col: THbGridColumnDef;
  CellText: string;
  CellFloat: Double;
  CellBool: Boolean;
  HdrRect, ColRect, RowRect, BarTrack, CellRect, PillR, BoxR: TGPRectF;
  KnobDiameter, KnobX, KnobY, BoxSz: Single;
  SortSymbol: string;
  EmptyRect: TGPRectF;
  Pts: array[0..2] of TGPPointF;
  RowState: THbGridRowState;
begin
  EnsureGdiPlusResources;
  Tokens := THbTheme.Tokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);

    // Background (use Surface in body below Header so dark-mode empty zone does not fuse into #000000)
    Graphics.FillRectangle(FBrushSurface, 0, 0, Width, Height);

    // 1. Draw Header
    HdrRect := MakeRect(0.0, 0.0, Single(Width), Single(FHeaderHeight));
    Graphics.FillRectangle(FBrushHdr, HdrRect);
    Graphics.DrawLine(FPenBorder, 0.0, Single(FHeaderHeight), Single(Width), Single(FHeaderHeight));

    CurX := 0.0;
    for C := 0 to FColumns.Count - 1 do
    begin
      if not FColumns[C].Visible then
        Continue;

      Col := FColumns[C];
      ColRect := MakeRect(CurX + 8.0, 0.0, Single(Col.Width) - 16.0, Single(FHeaderHeight));

      // Draw Title & Sort Arrow
      SortSymbol := '';
      if Col.SortOrder = gsoAscending then
        SortSymbol := ' ▲'
      else if Col.SortOrder = gsoDescending then
        SortSymbol := ' ▼';

      Graphics.DrawString(Col.Title + SortSymbol, Length(Col.Title + SortSymbol),
        FFontHdr, ColRect, FStrFmtNear, FBrushInk);

      Graphics.DrawLine(FPenBorder, CurX + Col.Width, 0.0, CurX + Col.Width, Single(FHeaderHeight));
      CurX := CurX + Col.Width;
    end;

    // 2. Draw Empty State if RowCount = 0
    if FRowCount = 0 then
    begin
      EmptyRect := MakeRect(0.0, Single(FHeaderHeight) + 40.0, Single(Width), 60.0);
      Graphics.DrawString(FEmptyStateTitle, Length(FEmptyStateTitle),
        FFontEmptyTitle, EmptyRect, FStrFmtCenter, FBrushInk);

      EmptyRect.Y := EmptyRect.Y + 28.0;
      Graphics.DrawString(FEmptyStateHint, Length(FEmptyStateHint),
        FFontEmptyHint, EmptyRect, FStrFmtCenter, FBrushMuted);
      Exit;
    end;

    // 3. Draw Virtual Rows
    if FRowHeight > 0 then
      VisibleRows := (Height - FHeaderHeight) div FRowHeight + 2
    else
      VisibleRows := 0;

    for R := FScrollTopRow to FScrollTopRow + VisibleRows do
    begin
      if R >= FRowCount then
        Break;

      CurY := FHeaderHeight + (R - FScrollTopRow) * FRowHeight;
      RowRect := MakeRect(0.0, CurY, Single(Width), Single(FRowHeight));

      RowState := THbGridRowState.grsNormal;
      if Assigned(FOnGetRowState) then
        FOnGetRowState(Self, R, RowState);

      // Semantic row background / alternating background / Selection
      if RowState = THbGridRowState.grsError then
        Graphics.FillRectangle(FBrushRowErrTint, RowRect)
      else if RowState = THbGridRowState.grsWarning then
        Graphics.FillRectangle(FBrushRowWarnTint, RowRect)
      else if (R mod 2 = 1) then
        Graphics.FillRectangle(FBrushRowAlt, RowRect);

      if FSelectedRows.Contains(R) then
        Graphics.FillRectangle(FBrushSel, RowRect);

      if RowState = THbGridRowState.grsError then
        Graphics.FillRectangle(FBrushRowErrStrip, MakeRect(0.0, CurY, ScaleDIP(3.0), Single(FRowHeight)))
      else if RowState = THbGridRowState.grsWarning then
        Graphics.FillRectangle(FBrushRowWarnStrip, MakeRect(0.0, CurY, ScaleDIP(3.0), Single(FRowHeight)));

      // Cells
      CurX := 0.0;
      for C := 0 to FColumns.Count - 1 do
      begin
        if not FColumns[C].Visible then
          Continue;

        Col := FColumns[C];
        CellText := GetCellTextEffective(R, C);
        CellFloat := 0.0;
        CellBool := False;

        if Assigned(FOnGetCellBool) then
          FOnGetCellBool(Self, R, C, CellBool)
        else if CellText <> '' then
          CellBool := SameText(CellText, '1') or SameText(CellText, 'true') or SameText(CellText, 'on');

        var CustomHandled := False;
        if Assigned(FOnDrawCell) then
        begin
          var DrawState: THbCellDrawState := [];
          if FSelectedRows.Contains(R) then Include(DrawState, cdsSelected);
          if Focused and (FSelectedCol = C) and FSelectedRows.Contains(R) then Include(DrawState, cdsFocused);
          if FEditState.IsEditing and (FEditState.Row = R) and (FEditState.Col = C) then Include(DrawState, cdsEditing);
          if IsCellUnsaved(R, C) then Include(DrawState, cdsUnsaved);
          if RowState = THbGridRowState.grsWarning then Include(DrawState, cdsRowWarning);
          if RowState = THbGridRowState.grsError then Include(DrawState, cdsRowError);
          var DrawCtx := THbDrawCellContext.Create(R, C,
            Rect(Round(CurX), Round(CurY), Round(CurX) + Col.Width, Round(CurY) + FRowHeight),
            DrawState, THbTheme.Tokens, Max(96, CurrentPPI), CellText);
          FOnDrawCell(Self, Graphics, DrawCtx, CustomHandled);
        end;

        if not CustomHandled then
        case Col.ColType of
          gctToggleSwitch:
          begin
            PillR := MakeRect(CurX + 8.0, CurY + (FRowHeight - 18.0) * 0.5, 32.0, 18.0);
            SetRoundRectPath(FSharedPath, PillR, 9.0);
            if CellBool then
              Graphics.FillPath(FBrushPrimary, FSharedPath)
            else
            begin
              Graphics.FillPath(FBrushSunken, FSharedPath);
              Graphics.DrawPath(FPenBorder, FSharedPath);
            end;

            KnobDiameter := 14.0;
            KnobY := PillR.Y + 2.0;
            if CellBool then
              KnobX := PillR.X + PillR.Width - KnobDiameter - 2.0
            else
              KnobX := PillR.X + 2.0;

            Graphics.FillEllipse(FBrushSurface, KnobX, KnobY, KnobDiameter, KnobDiameter);

            if CellText <> '' then
            begin
              CellRect := MakeRect(CurX + 46.0, CurY, Single(Col.Width) - 50.0, Single(FRowHeight));
              Graphics.DrawString(CellText, Length(CellText), FFontCell, CellRect, FStrFmtNear, FBrushInk);
            end;
          end;

          gctCheckbox:
          begin
            BoxSz := 16.0;
            BoxR := MakeRect(CurX + 8.0, CurY + (FRowHeight - BoxSz) * 0.5, BoxSz, BoxSz);
            SetRoundRectPath(FSharedPath, BoxR, 3.0);
            if CellBool then
            begin
              Graphics.FillPath(FBrushPrimary, FSharedPath);
              Graphics.DrawLine(FPenOnPrimary, BoxR.X + 3.5, BoxR.Y + 8.5, BoxR.X + 7.0, BoxR.Y + 12.0);
              Graphics.DrawLine(FPenOnPrimary, BoxR.X + 7.0, BoxR.Y + 12.0, BoxR.X + 12.5, BoxR.Y + 4.5);
            end
            else
            begin
              Graphics.FillPath(FBrushSurface, FSharedPath);
              Graphics.DrawPath(FPenBorder, FSharedPath);
            end;

            if CellText <> '' then
            begin
              CellRect := MakeRect(CurX + 30.0, CurY, Single(Col.Width) - 34.0, Single(FRowHeight));
              Graphics.DrawString(CellText, Length(CellText), FFontCell, CellRect, FStrFmtNear, FBrushInk);
            end;
          end;

          gctHeatBar:
          begin
            if Assigned(FOnGetCellFloat) then
              FOnGetCellFloat(Self, R, C, CellFloat);

            BarTrack := MakeRect(CurX + 8.0, CurY + FRowHeight - 8.0, Single(Col.Width) - 16.0, 4.0);
            Graphics.FillRectangle(FBrushSunken, BarTrack);
            FillW := (Single(Col.Width) - 16.0) * (EnsureRange(CellFloat, 0.0, 100.0) / 100.0);
            if FillW > 0 then
              Graphics.FillRectangle(FBrushPrimary, CurX + 8.0, CurY + FRowHeight - 8.0, FillW, 4.0);

            CellRect := MakeRect(CurX + 8.0, CurY, Single(Col.Width) - 16.0, Single(FRowHeight));
            Graphics.DrawString(CellText, Length(CellText), FFontCell, CellRect, FStrFmtNear, FBrushInk);
          end;

          else
          begin
            CellRect := MakeRect(CurX + 8.0, CurY, Single(Col.Width) - 16.0, Single(FRowHeight));
            if not (FEditor.Visible and FEditState.IsEditing and
                    (FEditState.Row = R) and (FEditState.Col = C)) then
              Graphics.DrawString(CellText, Length(CellText), FFontCell, CellRect, FStrFmtNear, FBrushInk);
          end;
        end;

        // Draw Unsaved Changes Marker (Amber Corner Triangle)
        if IsCellUnsaved(R, C) then
        begin
          Pts[0] := MakePoint(CurX + Col.Width - 7.0, CurY);
          Pts[1] := MakePoint(CurX + Col.Width - 1.0, CurY);
          Pts[2] := MakePoint(CurX + Col.Width - 1.0, CurY + 6.0);
          Graphics.FillPolygon(FBrushWarning, PGPPointF(@Pts[0]), 3);
        end;

        // Draw Active Editing Focus Ring
        if FEditState.IsEditing and (FEditState.Row = R) and (FEditState.Col = C) then
        begin
          Graphics.DrawRectangle(FPenFocus, CurX + 1.0, CurY + 1.0, Single(Col.Width) - 2.0, Single(FRowHeight) - 2.0);
        end;

        CurX := CurX + Col.Width;
      end;

      // Bottom border
      Graphics.DrawLine(FPenBorder, 0.0, CurY + FRowHeight, Single(Width), CurY + FRowHeight);
    end;

    // Outer frame drawn last so borders never get overpainted by header/row fills
    Graphics.DrawRectangle(FPenBorder, 0.5, 0.5, Single(Width) - 1.0, Single(Height) - 1.0);

  finally
    Graphics.Free;
  end;
end;

function THbDataGrid.GetID: string;
begin
  if FTouchpointId <> '' then
    Result := FTouchpointId
  else
    Result := 'tp_grid';
end;

function THbDataGrid.GetLevel: THbTouchpointLevel;
begin
  Result := tlStandard;
end;

function THbDataGrid.GetBeforeState: string;
begin
  Result := 'GridIdle';
end;

function THbDataGrid.GetAction: string;
begin
  Result := 'SelectRow';
end;

function THbDataGrid.GetAfterState: string;
begin
  Result := 'RowSelected';
end;

function THbDataGrid.GetMeasure: TMetricDefinition;
begin
  Result := Default(TMetricDefinition);
  Result.MetricKey := 'InteractionThroughput';
  Result.TargetValue := 1.0;
end;

function THbDataGrid.EmitEvidence: TTouchEvidence;
begin
  Result := Default(TTouchEvidence);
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

procedure THbDataGrid.ExecuteNextAction;
begin
  if FRowCount > 0 then
    SelectRow(EnsureRange(FSelection.StartRow + 1, 0, FRowCount - 1));
end;

procedure THbDataGrid.ExecuteFallbackAction;
begin
  ClearSelection;
end;

procedure THbDataGrid.RecordGridInteraction(const AAction: string; ARowIndex: Integer);
var
  Ev: TTouchEvidence;
begin
  Ev := EmitEvidence;
  Ev.ActionType := AAction;
  Ev.ExitPosition := 'Row:' + IntToStr(ARowIndex);
  THbTouchpointEngine.RecordEvidence(Ev);
end;

procedure THbDataGrid.SetDataState(const Value: THbDataState);
begin
  FDataState := Value;
  if FDataState.Title <> '' then
    FEmptyStateTitle := FDataState.Title;
  if FDataState.Hint <> '' then
    FEmptyStateHint := FDataState.Hint;
  Invalidate;
end;

procedure THbDataGrid.SaveStateToManager(AManager: THbDisplayStateManager; const AGridId: string);
var
  Prefix: string;
  I: Integer;
begin
  if AManager = nil then Exit;
  Prefix := AGridId;
  if Prefix = '' then Prefix := 'DataGrid';
  AManager.RegisterField(THbStateFieldDef.Create(Prefix + '_scroll_top_row', ftInteger, '0'));
  AManager.SetValue('grid', Prefix, Prefix + '_scroll_top_row', IntToStr(FScrollTopRow));
  for I := 0 to FColumns.Count - 1 do
  begin
    AManager.RegisterField(THbStateFieldDef.Create(Prefix + '_' + FColumns[I].Field + '_width', ftInteger, '120'));
    AManager.SetValue('grid', Prefix, Prefix + '_' + FColumns[I].Field + '_width', IntToStr(FColumns[I].Width));
    AManager.RegisterField(THbStateFieldDef.Create(Prefix + '_' + FColumns[I].Field + '_sort', ftInteger, '0'));
    AManager.SetValue('grid', Prefix, Prefix + '_' + FColumns[I].Field + '_sort', IntToStr(Ord(FColumns[I].SortOrder)));
  end;
end;

procedure THbDataGrid.LoadStateFromManager(AManager: THbDisplayStateManager; const AGridId: string);
var
  Prefix, ValStr: string;
  I, SortOrdVal: Integer;
  Col: THbGridColumnDef;
begin
  if AManager = nil then Exit;
  Prefix := AGridId;
  if Prefix = '' then Prefix := 'DataGrid';
  if AManager.GetValue('grid', Prefix, Prefix + '_scroll_top_row', ValStr) then
    ScrollToRow(StrToIntDef(ValStr, 0));
  for I := 0 to FColumns.Count - 1 do
  begin
    Col := FColumns[I];
    if AManager.GetValue('grid', Prefix, Prefix + '_' + Col.Field + '_width', ValStr) then
      Col.Width := StrToIntDef(ValStr, Col.Width);
    if AManager.GetValue('grid', Prefix, Prefix + '_' + Col.Field + '_sort', ValStr) then
    begin
      SortOrdVal := StrToIntDef(ValStr, 0);
      if (SortOrdVal >= Ord(Low(THbGridSortOrder))) and (SortOrdVal <= Ord(High(THbGridSortOrder))) then
        Col.SortOrder := THbGridSortOrder(SortOrdVal);
    end;
    FColumns[I] := Col;
  end;
  Invalidate;
end;

procedure THbDataGrid.RegisterProvider(AProvider: TObject);
begin
  if Assigned(FRegisteredProviders) and Assigned(AProvider) and (not FRegisteredProviders.Contains(AProvider)) then
    FRegisteredProviders.Add(AProvider);
end;

procedure THbDataGrid.UnregisterProvider(AProvider: TObject);
begin
  if AProvider = FExportedGridProvider then
    FExportedGridProvider := nil;
  if Assigned(FRegisteredProviders) then
    FRegisteredProviders.Remove(AProvider);
end;

function THbDataGrid.GetAutomationProvider: IRawElementProviderSimple;
var
  O: TObject;
begin
  O := CreateGridProvider;
  Supports(O, IRawElementProviderSimple, Result);
end;

function THbDataGrid.GetCellText(ARow, ACol: Integer): string;
begin
  Result := GetCellTextEffective(ARow, ACol);
end;

function THbDataGrid.IsCellReadOnly(ARow, ACol: Integer): Boolean;
begin
  if (ACol >= 0) and (ACol < FColumns.Count) then
    Result := FColumns[ACol].IsReadOnly
  else
    Result := False;
end;

function THbDataGrid.SetCellText(ARow, ACol: Integer; const AValue: string): HResult;
var
  Reason: string;
begin
  if TryCommitCellValue(ARow, ACol, AValue, Reason) then
    Exit(S_OK);
  if Reason = 'CELL_OUT_OF_RANGE' then
    Exit(HRESULT($80070057)); // E_INVALIDARG
  // 只读与校验拒绝都必须回传失败，UIA 写入不能被翻译成成功
  Exit(HRESULT($80070005)); // E_ACCESSDENIED
end;

function THbDataGrid.InitUIAutomationProvider: IRawElementProviderSimple;
begin
  Result := GetAutomationProvider;
end;

procedure THbDataGrid.WMGetObject(var Message: TMessage);
var
  SimpleProv: IRawElementProviderSimple;
begin
  if (DWORD(Message.LParam) = DWORD(UiaRootObjectId)) or (Message.LParam = -25) then
  begin
    SimpleProv := GetAutomationProvider;
    if Assigned(SimpleProv) then
      Message.Result := UiaReturnRawElementProvider(Handle, Message.WParam, Message.LParam, SimpleProv)
    else
      Message.Result := 0;
  end
  else
    inherited;
end;

function THbDataGrid.CreateGridProvider: TObject;
begin
  if FExportedGridProvider = nil then
  begin
    FExportedGridProvider := THbGridAutomationProvider.Create(
      Self,
      'DataGrid',
      function: Integer
      begin
        Result := FRowCount;
      end,
      function: Integer
      begin
        Result := FColumns.Count;
      end
    );
  end;
  Result := FExportedGridProvider;
end;

function THbDataGrid.InvokeDrawCellForTest(ARow, ACol: Integer;
  AGraphics: TGPGraphics; out AHandled: Boolean): THbDrawCellContext;
var
  LState: THbCellDrawState;
begin
  AHandled := False;
  LState := [];
  if FSelectedRows.Contains(ARow) then Include(LState, cdsSelected);
  if IsCellUnsaved(ARow, ACol) then Include(LState, cdsUnsaved);
  Result := THbDrawCellContext.Create(ARow, ACol, CellBounds(ARow, ACol),
    LState, THbTheme.Tokens, Max(96, CurrentPPI), GetCellTextEffective(ARow, ACol));
  if Assigned(FOnDrawCell) then
    FOnDrawCell(Self, AGraphics, Result, AHandled);
end;

end.
