{ ============================================================================
  DeepBase.VCL.HB.VirtualList - High-Performance Virtual List Component for VCL
  
  Version: 2.0 (Delphi 13.1 on Win64)
  Description: High-performance virtual list supporting generic public row slots,
               configurable item and batch actions, density presets (28/36/72 DIP),
               400ms summary popups, full keyboard navigation, US-08 selection
               scope integration (focus/checked separation), and US-07 data state.
  ============================================================================ }

unit DeepBase.VCL.HB.VirtualList;

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.Generics.Collections,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  Vcl.ExtCtrls,
  Vcl.StdCtrls,
  DeepBase.HB.Core,
  DeepBase.HB.VirtualList.Types,
  DeepBase.HB.Selection.Types,
  DeepBase.HB.DataState.Types,
  DeepBase.HB.State.Storage,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls;

type
  /// <summary>
  /// THbVirtualList: High-performance virtual list component with generic slots.
  /// </summary>
  THbVirtualList = class(THbCustomControl)
  private
    FItems: TList<THbVirtualListItem>;
    FFilteredIndices: TList<Integer>;
    FSelectedIndices: TList<Integer>;
    FSearchFilter: string;
    FSearchFilterLower: string;
    FRowHeight: Integer;
    FHeaderHeight: Integer;
    FScrollOffset: Integer;
    FVirtualItemCount: Integer;
    FDensity: THbListDensity;
    FFocusedIndex: Integer;
    FUpdateCount: Integer;

    // 批量替换事务（D3A-1）。替换期间新条目只进 FReplaceStaging，正式列表、勾选、焦点、
    // 滚动在提交前一律保持替换前的样子；FReplaceDepth 是嵌套深度，只有最外层结束才提交。
    FReplaceDepth: Integer;
    FReplaceStaging: TList<THbVirtualListItem>;
    // 最近一次替换事务异常的诊断文本。作用域令牌在析构里结束事务，异常不能穿过析构函数，
    // 所以落到这里供调用方读取，而不是被静默吞掉。
    FReplaceFault: string;

    // Selection & DataState Integration
    FSelectionManager: THbSelectionManager;
    FOwnsSelectionManager: Boolean;
    FDataState: THbDataState;
    FEmptyTitleRect: TRect;
    FEmptyHintRect: TRect;
    FEmptyActionRect: TRect;

    // Configurable Actions
    FBatchActions: TList<THbVirtualListAction>;
    FDefaultItemActions: TList<THbVirtualListAction>;

    // Events
    FOnGetItem: THbVirtualListGetItemEvent;
    FOnItemAction: THbVirtualListItemActionEvent;
    FOnBatchAction: THbVirtualBatchActionEvent;
    FOnSelectionChange: THbVirtualListSelectionEvent;
    FOnDrawRowSlot: THbDrawRowSlotEvent;
    FOnGetSummaryPopupText: THbGetSummaryPopupTextEvent;

    // Subcomponents
    FPnlBatchBar: TPanel;
    FLblBatchStats: TLabel;
    FBtnSelectAll: THbButton;
    FBatchActionButtons: TList<THbButton>;
    FSearchDebounceAnimId: Integer;
    FSummaryHoverAnimId: Integer;
    FHoveredRowIndex: Integer;
    FScrollHovered: Boolean;
    FScrollDragging: Boolean;
    FScrollDragStartY: Integer;
    FScrollDragStartOffset: Integer;
    FHFontNorm: HFONT;
    FHFontBold: HFONT;
    FHFontSmall: HFONT;
    FHFontSmallBold: HFONT;
    FHBrSurface: HBRUSH;
    FHBrRowAlt: HBRUSH;
    FHBrSoft: HBRUSH;
    FHPnBorder: HPEN;
    FHPnPrimary: HPEN;
    FHPnFocus: HPEN;
    FHPnWhite: HPEN;
    FHBrTone: array[THbBadgeTone] of HBRUSH;
    FHPnTone: array[THbBadgeTone] of HPEN;
    FGdiPPI: Integer;
    FGdiTokenRevision: Int64;

    procedure EnsureGdiResources;
    procedure ReleaseGdiResources;

    procedure SetSearchFilter(const Value: string);
    procedure SetVirtualItemCount(Value: Integer);
    procedure SetOnGetItem(Value: THbVirtualListGetItemEvent);
    procedure SetDensity(Value: THbListDensity);
    procedure SetFocusedIndex(Value: Integer);
    procedure SetDataState(const Value: THbDataState);
    procedure SetSelectionManager(const Value: THbSelectionManager);
    function GetDensityDIP: Integer;
    procedure RecalculateRowHeight;

    function GetFilteredCount: Integer;
    procedure RebuildFilteredIndices;
    function ItemScopeKey(const AItemId: string): THbScopeKey;
    procedure SyncSelectionManagerContext;
    procedure UpdateBatchBar;
    procedure RebuildBatchBarButtons;

    // 过滤判据单一真相源：AddItem 的增量插入、RebuildFilteredIndices 的全量重建和批量
    // 替换提交后的重建必须用同一个谓词，否则刷新一次就会让可见集合和三处索引漂移。
    function ItemMatchesFilter(const AItem: THbVirtualListItem): Boolean;
    // 条目落点：替换事务进行中只进暂存集合，否则进正式列表并增量维护过滤索引。
    procedure AppendItem(const AItem: THbVirtualListItem);
    procedure DiscardReplaceStaging;
    procedure ValidateReplaceStaging(const AStaging: TList<THbVirtualListItem>);
    procedure CommitReplaceItems(const AStaging: TList<THbVirtualListItem>);
    procedure ApplyCommittedFocus(AIndex: Integer; const AItemId: string);
    function GetInReplaceTransaction: Boolean;

    procedure CancelSearchDebounce;
    procedure CancelSummaryHover;
    procedure OnSearchDebounceTick(ADeltaMs: Double);
    procedure OnSummaryHoverTick(ADeltaMs: Double);
    procedure OnBatchButtonClick(Sender: TObject);
    procedure OnSelectAllClick(Sender: TObject);
    function GetViewportTopOffset: Integer;
    function GetMaxScrollOffset: Integer;
    function GetScrollbarGeometry(out ATrackRect, AThumbRect: TRect;
      out AMaxOffset: Integer): Boolean;
    function GetEffectiveRowActions(const AItemActions: TArray<THbVirtualListAction>): TArray<THbVirtualListAction>;
    procedure ComputeRowGeometry(ATopY: Integer; AHasShape: Boolean;
      const AActions: TArray<THbVirtualListAction>; AHasScrollbar: Boolean; ADC: HDC;
      out ARowRect, ACheckRect, AShapeRect, ATextRect, AActionsRect: TRect;
      out ASlotRects: TArray<TRect>);
    procedure UpdateScrollBars;
    procedure EnsureIndexVisible(AIndex: Integer);
    procedure CancelScrollbarDrag;
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure CreateWnd; override;
    procedure CreateParams(var Params: TCreateParams); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure WMCancelMode(var Message: TWMCancelMode); message WM_CANCELMODE;
    procedure WMCaptureChanged(var Message: TMessage); message WM_CAPTURECHANGED;
    procedure WMVScroll(var Message: TWMVScroll); message WM_VSCROLL;
    procedure CMMouseWheel(var Message: TCMMouseWheel); message CM_MOUSEWHEEL;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
    procedure DrawStatusShape(ACanvas: TCanvas; AShape: THbStatusShape; ATone: THbBadgeTone;
      const ARect: TRect);
    procedure DrawStatusShapeDC(DC: HDC; AShape: THbStatusShape; ATone: THbBadgeTone;
      const ARect: TRect);
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure ThemeChanged; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure BeginUpdate;
    procedure EndUpdate;

    procedure ScrollTo(AOffset: Integer);
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;

    procedure AddItem(const AId, AGroupKey, AGroupTitle, ATitle, ASummary1, ASummary2: string;
      ATone: THbBadgeTone = btBrand; const AStatusText: string = '';
      const ATags: TArray<string> = nil;
      AShape: THbStatusShape = ssNone);
    procedure ClearItems;
    /// <summary>
    /// 批量替换事务。开始后新条目只进暂存集合：正式列表、勾选、焦点、滚动在提交前对外
    /// 完全不变，任何一方都看不到半成品。可嵌套，只有最外层 EndReplaceItems 提交。
    /// </summary>
    procedure BeginReplaceItems;
    /// <summary>
    /// 提交批量替换。校验（Item.Id 非空且一次替换内唯一）在任何正式状态被改动之前完成；
    /// 失败抛 EHbVirtualListReplaceException，旧列表与交互状态保持原样。成功时一次性换入
    /// 新集合并同步选择、批次栏、滚动条与重绘。没有打开的事务时调用它同样抛异常——
    /// 重复结束与漏结束都必须是可诊断的，不能被静默当成空操作。
    /// </summary>
    procedure EndReplaceItems;
    /// <summary>
    /// 放弃已开始的替换事务并丢弃暂存集合，正式列表与交互状态保持原样。用于"开始后又
    /// 决定不替换"——否则只能靠 EndReplaceItems 提交一个可能并不想要的集合。
    /// </summary>
    procedure AbortReplaceItems;
    /// <summary>
    /// 作用域令牌：释放最后一个引用即结束事务，漏写 EndReplaceItems 也不会把列表永久留在
    /// 暂存态。仍建议用 try/finally 显式配对，令牌只是第二道保险。
    /// </summary>
    function BeginReplaceScope: IHbVirtualListReplaceScope;
    /// <summary>
    /// 一次调用完成整批替换：等价于 BeginReplaceItems + 逐条 AppendItem + EndReplaceItems，
    /// 但没有对外可见的中间态。条目记录按原样入列，TimestampStr / IsPinned / IsSelected /
    /// Payload / Actions 全部由调用方给定，不由组件覆盖。
    /// </summary>
    procedure ReplaceItems(const AItems: TArray<THbVirtualListItem>);
    procedure SelectItem(AIndex: Integer; AAccumulate: Boolean = False);
    procedure DeselectAll;
    function GetItem(AIndex: Integer; out AItem: THbVirtualListItem): Boolean;
    function GetSelectedIds: TArray<string>;

    // Configurable Actions API
    procedure SetBatchActions(const AActions: TArray<THbVirtualListAction>);
    procedure SetDefaultItemActions(const AActions: TArray<THbVirtualListAction>);

    procedure SaveStateToManager(AManager: THbDisplayStateManager; const AListId: string);
    procedure LoadStateFromManager(AManager: THbDisplayStateManager; const AListId: string);
    function CreateSelectionProvider: TObject;
    procedure GetEmptyStateRects(out ATitleRect, AHintRect, AActionRect: TRect);
    function GetScrollbarTrackRect: TRect;
    function GetScrollbarThumbRect: TRect;
    function GetRowTextAndActionRects(AVisibleRowIndex: Integer;
      out ATextRect, AActionsRect: TRect): Boolean;

    property Items: TList<THbVirtualListItem> read FItems;
    property SearchFilter: string read FSearchFilter write SetSearchFilter;
    property SelectedIndices: TList<Integer> read FSelectedIndices;
    property FilteredCount: Integer read GetFilteredCount;
    property FocusedIndex: Integer read FFocusedIndex write SetFocusedIndex;
    property ScrollOffset: Integer read FScrollOffset;
    /// <summary>替换事务是否处于打开状态。漏结束时它为 True，是可观测的诊断位。</summary>
    property InReplaceTransaction: Boolean read GetInReplaceTransaction;
    /// <summary>最近一次替换事务失败的诊断文本（作用域令牌在析构中结束事务时写入）。</summary>
    property ReplaceFault: string read FReplaceFault;
    property SelectionManager: THbSelectionManager read FSelectionManager write SetSelectionManager;
    property DataState: THbDataState read FDataState write SetDataState;
  published
    property Align;
    property Anchors;
    property Density: THbListDensity read FDensity write SetDensity default ldComfort;
    property RowHeight: Integer read FRowHeight write FRowHeight default 72;
    property VirtualItemCount: Integer read FVirtualItemCount write SetVirtualItemCount default 0;
    property OnGetItem: THbVirtualListGetItemEvent read FOnGetItem write SetOnGetItem;
    property OnItemAction: THbVirtualListItemActionEvent read FOnItemAction write FOnItemAction;
    property OnBatchAction: THbVirtualBatchActionEvent read FOnBatchAction write FOnBatchAction;
    property OnSelectionChange: THbVirtualListSelectionEvent read FOnSelectionChange write FOnSelectionChange;
    property OnDrawRowSlot: THbDrawRowSlotEvent read FOnDrawRowSlot write FOnDrawRowSlot;
    property OnGetSummaryPopupText: THbGetSummaryPopupTextEvent read FOnGetSummaryPopupText write FOnGetSummaryPopupText;
  end;

implementation

uses
  DeepBase.VCL.HB.Accessibility;

{$WARN IMPLICIT_STRING_CAST OFF}

type
  /// <summary>
  /// IHbVirtualListReplaceScope 的实现。析构即结束事务：调用方漏写 EndReplaceItems 时，
  /// 引用计数归零会把列表从暂存态放出来，不会永久停在"开始后不发布"的中间状态。
  /// 异常不能穿过析构函数（会在栈展开时终止进程），所以失败原因落到属主的
  /// ReplaceFault 上供读取，而不是被吞掉。
  /// </summary>
  THbVirtualListReplaceScope = class(TInterfacedObject, IHbVirtualListReplaceScope)
  private
    FOwner: THbVirtualList;
    FCommitted: Boolean;
  public
    constructor Create(AOwner: THbVirtualList);
    destructor Destroy; override;
  end;

constructor THbVirtualListReplaceScope.Create(AOwner: THbVirtualList);
begin
  inherited Create;
  FOwner := AOwner;
  FCommitted := False;
end;

destructor THbVirtualListReplaceScope.Destroy;
begin
  if (not FCommitted) and (FOwner <> nil) and FOwner.InReplaceTransaction then
  try
    FOwner.EndReplaceItems;
  except
    on E: Exception do
      // private（非 strict private）成员在同单元内可见，令牌类直接落诊断文本。
      FOwner.FReplaceFault := E.Message;
  end;
  FCommitted := True;
  inherited;
end;

{ THbVirtualList }

constructor THbVirtualList.Create(AOwner: TComponent);
var
  T: THbBadgeTone;
  NewCol: TColor;
begin
  inherited Create(AOwner);
  Width := 750;
  Height := 520;
  FDensity := ldComfort;
  FRowHeight := 72;
  FHeaderHeight := 32;
  FScrollOffset := 0;
  FSearchFilter := '';
  FSearchFilterLower := '';
  FFocusedIndex := -1;
  FHoveredRowIndex := -1;
  FScrollHovered := False;
  FScrollDragging := False;
  FScrollDragStartY := 0;
  FScrollDragStartOffset := 0;
  FSearchDebounceAnimId := 0;
  FSummaryHoverAnimId := 0;

  FItems := TList<THbVirtualListItem>.Create;
  FFilteredIndices := TList<Integer>.Create;
  FSelectedIndices := TList<Integer>.Create;
  FReplaceDepth := 0;
  FReplaceStaging := nil;
  FReplaceFault := '';
  FBatchActions := TList<THbVirtualListAction>.Create;
  FDefaultItemActions := TList<THbVirtualListAction>.Create;
  FBatchActionButtons := TList<THbButton>.Create;

  FSelectionManager := THbSelectionManager.Create('virtuallist');
  FOwnsSelectionManager := True;

  FDataState := THbDataState.CreateEmptyRecords('virtuallist', THbQualifiedCount.Exact(0));

  DoubleBuffered := True;
  TabStop := True;

  // Setup default actions (backward compatible with review queue)
  FBatchActions.Add(THbVirtualListAction.Create('approve', '✓ 批量采纳', btSuccess));
  FBatchActions.Add(THbVirtualListAction.Create('reject', '✕ 批量驳回', btDanger));

  FDefaultItemActions.Add(THbVirtualListAction.Create('reject', '驳回', btDanger));
  FDefaultItemActions.Add(THbVirtualListAction.Create('approve', '采纳', btSuccess));

  // Top Batch Operation Bar (Visible when >= 1 items selected)
  FPnlBatchBar := TPanel.Create(Self);
  FPnlBatchBar.Align := alTop;
  FPnlBatchBar.Height := 44;
  FPnlBatchBar.BevelOuter := bvNone;
  FPnlBatchBar.Visible := False;
  FPnlBatchBar.Parent := Self;
  if Assigned(FPnlBatchBar) then
  begin
    NewCol := AlphaColorToColor(THbTheme.Tokens.SurfaceAlt);
    if FPnlBatchBar.ParentBackground then
      FPnlBatchBar.ParentBackground := False;
    if FPnlBatchBar.Color <> NewCol then
      FPnlBatchBar.Color := NewCol;
  end;

  FLblBatchStats := TLabel.Create(FPnlBatchBar);
  FLblBatchStats.Align := alLeft;
  FLblBatchStats.Layout := tlCenter;
  FLblBatchStats.AlignWithMargins := True;
  FLblBatchStats.Margins.SetBounds(ScalePixels(10), 0, ScalePixels(12), 0);
  FLblBatchStats.Caption := '已选中 0 项:';
  FLblBatchStats.Font.Name := THbTheme.Tokens.FontFamily;
  FLblBatchStats.Font.Style := [fsBold];
  FLblBatchStats.Font.Height := -MulDiv(9, Max(96, CurrentPPI), 72);
  FLblBatchStats.Parent := FPnlBatchBar;
  if Assigned(FLblBatchStats) then
  begin
    NewCol := AlphaColorToColor(THbTheme.Tokens.Ink);
    if FLblBatchStats.Font.Color <> NewCol then
      FLblBatchStats.Font.Color := NewCol;
    FLblBatchStats.Transparent := True;
  end;

  FBtnSelectAll := THbButton.Create(FPnlBatchBar);
  FBtnSelectAll.Align := alRight;
  FBtnSelectAll.AlignWithMargins := True;
  FBtnSelectAll.Margins.SetBounds(ScalePixels(6), ScalePixels(6), ScalePixels(10), ScalePixels(6));
  FBtnSelectAll.Width := ScalePixels(100);
  FBtnSelectAll.Caption := '全选/反选';
  FBtnSelectAll.Kind := bkSoft;
  FBtnSelectAll.OnClick := OnSelectAllClick;
  FBtnSelectAll.Parent := FPnlBatchBar;

  RebuildBatchBarButtons;

  FHFontNorm := 0;
  FHFontBold := 0;
  FHFontSmall := 0;
  FHFontSmallBold := 0;
  FHBrSurface := 0;
  FHBrRowAlt := 0;
  FHBrSoft := 0;
  FHPnBorder := 0;
  FHPnPrimary := 0;
  FHPnFocus := 0;
  FHPnWhite := 0;
  for T := Low(THbBadgeTone) to High(THbBadgeTone) do
  begin
    FHBrTone[T] := 0;
    FHPnTone[T] := 0;
  end;
  FGdiPPI := 0;
  FGdiTokenRevision := 0;
end;

destructor THbVirtualList.Destroy;
begin
  ReleaseGdiResources;
  CancelSummaryHover;
  CancelSearchDebounce;
  FBatchActionButtons.Free;
  FDefaultItemActions.Free;
  FBatchActions.Free;
  FSelectedIndices.Free;
  FFilteredIndices.Free;
  FItems.Free;
  // 漏结束的替换事务：暂存集合是记录列表，没有对象所有权，直接释放即不留悬空。
  FReplaceStaging.Free;
  FReplaceStaging := nil;
  FReplaceDepth := 0;

  if FOwnsSelectionManager then
    FreeAndNil(FSelectionManager);

  inherited;
end;

procedure THbVirtualList.CancelSearchDebounce;
begin
  if FSearchDebounceAnimId <> 0 then
  begin
    THbAnimationScheduler.Instance.Unsubscribe(FSearchDebounceAnimId);
    FSearchDebounceAnimId := 0;
  end;
end;

procedure THbVirtualList.CancelSummaryHover;
begin
  if FSummaryHoverAnimId <> 0 then
  begin
    THbAnimationScheduler.Instance.Unsubscribe(FSummaryHoverAnimId);
    FSummaryHoverAnimId := 0;
  end;
end;

procedure THbVirtualList.EnsureGdiResources;
var
  LF: TLogFontW;
  Tokens: THbTokens;
  T: THbBadgeTone;
  ToneColor: COLORREF;
  Revision: Int64;
  I, FaceLen: Integer;
begin
  // 句柄集合的输入是整个令牌集（Surface/SurfaceAlt/Soft/Border/Primary/FocusRing/
  // 全部 tone 色 + 字体族 + PPI）。逐个颜色比较必然会漏掉未列出的那些令牌，
  // 因此以主题令牌代次为唯一失效键：任何令牌变更（含 override、密度、注册表）
  // 都会推进代次，下一次绘制即用新令牌重建句柄。
  Revision := THbTheme.TokenRevision;
  if (FHFontNorm <> 0) and (FGdiTokenRevision = Revision) and (FGdiPPI = CurrentPPI) then
    Exit;
  ReleaseGdiResources;
  Tokens := THbTheme.Tokens;
  FGdiPPI := CurrentPPI;
  FGdiTokenRevision := Revision;

  LF := Default(TLogFontW);
  LF.lfCharSet := DEFAULT_CHARSET;
  LF.lfHeight := -MulDiv(9, FGdiPPI, 72);
  LF.lfWeight := FW_NORMAL;
  FaceLen := Min(Length(Tokens.FontFamily), 31);
  for I := 1 to FaceLen do
    LF.lfFaceName[I - 1] := Tokens.FontFamily[I];
  FHFontNorm := CreateFontIndirectW(LF);

  LF.lfWeight := FW_BOLD;
  FHFontBold := CreateFontIndirectW(LF);

  LF.lfHeight := -MulDiv(8, FGdiPPI, 72);
  LF.lfWeight := FW_NORMAL;
  FHFontSmall := CreateFontIndirectW(LF);

  LF.lfWeight := FW_BOLD;
  FHFontSmallBold := CreateFontIndirectW(LF);

  FHBrSurface := CreateSolidBrush(ColorToRGB(AlphaColorToColor(Tokens.Surface)));
  FHBrRowAlt := CreateSolidBrush(ColorToRGB(AlphaColorToColor(Tokens.SurfaceAlt)));
  FHBrSoft := CreateSolidBrush(ColorToRGB(AlphaColorToColor(Tokens.Soft)));
  FHPnBorder := CreatePen(PS_SOLID, 1, ColorToRGB(AlphaColorToColor(Tokens.Border)));
  FHPnPrimary := CreatePen(PS_SOLID, 1, ColorToRGB(AlphaColorToColor(Tokens.Primary)));
  FHPnFocus := CreatePen(PS_SOLID, 2, ColorToRGB(AlphaColorToColor(Tokens.FocusRing)));
  FHPnWhite := CreatePen(PS_SOLID, 2, RGB(255, 255, 255));

  for T := Low(THbBadgeTone) to High(THbBadgeTone) do
  begin
    case T of
      btBrand, btChange: ToneColor := ColorToRGB(AlphaColorToColor(Tokens.Primary));
      btSuccess:         ToneColor := ColorToRGB(AlphaColorToColor(Tokens.Success));
      btWarning, btUnresolved: ToneColor := ColorToRGB(AlphaColorToColor(Tokens.Warning));
      btDanger:          ToneColor := ColorToRGB(AlphaColorToColor(Tokens.Danger));
      btNotice:          ToneColor := ColorToRGB(AlphaColorToColor(Tokens.Info));
    else
      ToneColor := ColorToRGB(AlphaColorToColor(Tokens.InkMuted));
    end;
    FHBrTone[T] := CreateSolidBrush(ToneColor);
    FHPnTone[T] := CreatePen(PS_SOLID, 1, ToneColor);
  end;

end;

procedure THbVirtualList.ReleaseGdiResources;
var
  T: THbBadgeTone;
begin
  if FHFontNorm <> 0 then begin DeleteObject(FHFontNorm); FHFontNorm := 0; end;
  if FHFontBold <> 0 then begin DeleteObject(FHFontBold); FHFontBold := 0; end;
  if FHFontSmall <> 0 then begin DeleteObject(FHFontSmall); FHFontSmall := 0; end;
  if FHFontSmallBold <> 0 then begin DeleteObject(FHFontSmallBold); FHFontSmallBold := 0; end;
  if FHBrSurface <> 0 then begin DeleteObject(FHBrSurface); FHBrSurface := 0; end;
  if FHBrRowAlt <> 0 then begin DeleteObject(FHBrRowAlt); FHBrRowAlt := 0; end;
  if FHBrSoft <> 0 then begin DeleteObject(FHBrSoft); FHBrSoft := 0; end;
  if FHPnBorder <> 0 then begin DeleteObject(FHPnBorder); FHPnBorder := 0; end;
  if FHPnPrimary <> 0 then begin DeleteObject(FHPnPrimary); FHPnPrimary := 0; end;
  if FHPnFocus <> 0 then begin DeleteObject(FHPnFocus); FHPnFocus := 0; end;
  if FHPnWhite <> 0 then begin DeleteObject(FHPnWhite); FHPnWhite := 0; end;
  for T := Low(THbBadgeTone) to High(THbBadgeTone) do
  begin
    if FHBrTone[T] <> 0 then begin DeleteObject(FHBrTone[T]); FHBrTone[T] := 0; end;
    if FHPnTone[T] <> 0 then begin DeleteObject(FHPnTone[T]); FHPnTone[T] := 0; end;
  end;
  FGdiTokenRevision := 0;
end;

function THbVirtualList.GetDensityDIP: Integer;
begin
  case FDensity of
    ldCompact:  Result := 28;
    ldStandard: Result := 36;
    ldComfort:  Result := 72;
  else
    Result := 72;
  end;
end;

procedure THbVirtualList.RecalculateRowHeight;
var
  DIP: Integer;
begin
  DIP := GetDensityDIP;
  FRowHeight := MulDiv(DIP, CurrentPPI, 96);
  UpdateScrollBars;
  Invalidate;
end;

procedure THbVirtualList.UpdateDpiMetrics(ANewPPI: Integer);
var
  LScale: Double;
  Btn: THbButton;
  I: Integer;
begin
  LScale := Max(96, ANewPPI) / 96.0;
  RecalculateRowHeight;
  ReleaseGdiResources;
  if Assigned(FPnlBatchBar) then
    FPnlBatchBar.Height := Max(36, Round(46.0 * LScale));
  if Assigned(FLblBatchStats) then
  begin
    FLblBatchStats.Font.Height := -MulDiv(9, Max(96, ANewPPI), 72);
    FLblBatchStats.Margins.SetBounds(Round(10 * LScale), 0, Round(12 * LScale), 0);
  end;
  if Assigned(FBtnSelectAll) then
  begin
    FBtnSelectAll.Width := Round(100 * LScale);
    FBtnSelectAll.Margins.SetBounds(Round(6 * LScale), Round(6 * LScale), Round(10 * LScale), Round(6 * LScale));
  end;
  for I := 0 to FBatchActionButtons.Count - 1 do
  begin
    Btn := FBatchActionButtons[I];
    Btn.Margins.SetBounds(Round(4 * LScale), Round(6 * LScale), Round(4 * LScale), Round(6 * LScale));
    if I < FBatchActions.Count then
      Btn.Width := Max(Round(96 * LScale), Round((Length(FBatchActions[I].Caption) * 14 + 34) * LScale));
  end;
  UpdateScrollBars;
  inherited UpdateDpiMetrics(ANewPPI);
end;

procedure THbVirtualList.ThemeChanged;
begin
  ReleaseGdiResources;
  UpdateBatchBar;
  inherited ThemeChanged;
end;

procedure THbVirtualList.SetDensity(Value: THbListDensity);
begin
  if FDensity <> Value then
  begin
    FDensity := Value;
    RecalculateRowHeight;
  end;
end;

procedure THbVirtualList.SetFocusedIndex(Value: Integer);
var
  TotalCount: Integer;
  Item: THbVirtualListItem;
  Key: THbScopeKey;
begin
  TotalCount := GetFilteredCount;
  if TotalCount <= 0 then
    Value := -1
  else
    Value := EnsureRange(Value, 0, TotalCount - 1);

  if FFocusedIndex <> Value then
  begin
    FFocusedIndex := Value;
    if (FFocusedIndex >= 0) and GetItem(FFocusedIndex, Item) then
    begin
      Key := ItemScopeKey(Item.Id);
      if Key.IsValid then
        FSelectionManager.SetFocus(FFocusedIndex, Key)
      else
        FSelectionManager.ClearFocus;
    end
    else
      FSelectionManager.ClearFocus;
    Invalidate;
  end;
end;

procedure THbVirtualList.SetDataState(const Value: THbDataState);
begin
  Value.Validate;
  FDataState := Value;
  Invalidate;
end;

procedure THbVirtualList.GetEmptyStateRects(out ATitleRect, AHintRect, AActionRect: TRect);
begin
  ATitleRect := FEmptyTitleRect;
  AHintRect := FEmptyHintRect;
  AActionRect := FEmptyActionRect;
end;

procedure THbVirtualList.SetSelectionManager(const Value: THbSelectionManager);
begin
  if FSelectionManager <> Value then
  begin
    if FOwnsSelectionManager then
    begin
      FSelectionManager.Free;
      FOwnsSelectionManager := False;
    end;
    FSelectionManager := Value;
    if FSelectionManager = nil then
    begin
      FSelectionManager := THbSelectionManager.Create('virtuallist');
      FOwnsSelectionManager := True;
    end;
    SyncSelectionManagerContext;
    UpdateBatchBar;
    Invalidate;
  end;
end;

procedure THbVirtualList.SetBatchActions(const AActions: TArray<THbVirtualListAction>);
var
  Act: THbVirtualListAction;
begin
  FBatchActions.Clear;
  for Act in AActions do
    FBatchActions.Add(Act);
  RebuildBatchBarButtons;
  UpdateBatchBar;
end;

procedure THbVirtualList.SetDefaultItemActions(const AActions: TArray<THbVirtualListAction>);
var
  Act: THbVirtualListAction;
begin
  FDefaultItemActions.Clear;
  for Act in AActions do
    FDefaultItemActions.Add(Act);
  Invalidate;
end;

procedure THbVirtualList.RebuildBatchBarButtons;
var
  I: Integer;
  Btn: THbButton;
  Act: THbVirtualListAction;
begin
  for Btn in FBatchActionButtons do
    Btn.Free;
  FBatchActionButtons.Clear;

  if Assigned(FLblBatchStats) then
    FLblBatchStats.Left := 0;

  for I := 0 to FBatchActions.Count - 1 do
  begin
    Act := FBatchActions[I];
    Btn := THbButton.Create(FPnlBatchBar);
    Btn.Align := alLeft;
    Btn.AlignWithMargins := True;
    Btn.Margins.SetBounds(ScalePixels(4), ScalePixels(6), ScalePixels(4), ScalePixels(6));
    Btn.Width := Max(ScalePixels(96), ScalePixels(Length(Act.Caption) * 14 + 34));
    Btn.Left := 10000 + I;
    Btn.Caption := Act.Caption;
    case Act.Tone of
      btBrand, btChange: Btn.Kind := bkPrimary;
      btSuccess:         Btn.Kind := bkPrimary;
      btDanger:          Btn.Kind := bkDanger;
      btWarning, btNotice: Btn.Kind := bkSoft;
    else
      Btn.Kind := bkSoft;
    end;
    Btn.Tag := I;
    Btn.OnClick := OnBatchButtonClick;
    Btn.Parent := FPnlBatchBar;
    FBatchActionButtons.Add(Btn);
  end;
end;

procedure THbVirtualList.OnBatchButtonClick(Sender: TObject);
var
  Btn: THbButton;
  Act: THbVirtualListAction;
  Ids: TArray<string>;
  I: Integer;
begin
  if Sender is THbButton then
  begin
    Btn := THbButton(Sender);
    if (Btn.Tag >= 0) and (Btn.Tag < FBatchActions.Count) then
    begin
      Act := FBatchActions[Btn.Tag];
      Ids := GetSelectedIds;

      if Assigned(FOnBatchAction) then
        FOnBatchAction(Self, Act.ActionKey, Ids);

      // Also trigger legacy OnItemAction for compatibility
      if Assigned(FOnItemAction) then
      begin
        for I := 0 to High(Ids) do
          FOnItemAction(Self, Ids[I], Act.ActionKey);
      end;
    end;
  end;
end;

procedure THbVirtualList.SetVirtualItemCount(Value: Integer);
begin
  if FVirtualItemCount <> Value then
  begin
    FVirtualItemCount := Max(0, Value);
    if FVirtualItemCount > 0 then
    begin
      FItems.Clear;
      FFilteredIndices.Clear;
      FSelectedIndices.Clear;
      FFocusedIndex := -1;
    end;
    SyncSelectionManagerContext;
    UpdateScrollBars;
    UpdateBatchBar;
    Invalidate;
  end;
end;

procedure THbVirtualList.SetOnGetItem(Value: THbVirtualListGetItemEvent);
begin
  if @FOnGetItem <> @Value then
  begin
    FOnGetItem := Value;
    if Assigned(FOnGetItem) then
    begin
      FItems.Clear;
      FFilteredIndices.Clear;
      FSelectedIndices.Clear;
      FFocusedIndex := -1;
    end
    else
    begin
      FVirtualItemCount := 0;
      FFilteredIndices.Clear;
      FSelectedIndices.Clear;
      FFocusedIndex := -1;
    end;
    RebuildFilteredIndices;
    SyncSelectionManagerContext;
    UpdateScrollBars;
    UpdateBatchBar;
    Invalidate;
  end;
end;

function THbVirtualList.GetFilteredCount: Integer;
begin
  if FVirtualItemCount > 0 then
    Result := FVirtualItemCount
  else if FSearchFilter <> '' then
    Result := FFilteredIndices.Count
  else
    Result := FItems.Count;
end;

function THbVirtualList.GetItem(AIndex: Integer; out AItem: THbVirtualListItem): Boolean;
begin
  AItem := Default(THbVirtualListItem);
  if Assigned(FOnGetItem) then
  begin
    if (AIndex >= 0) and (AIndex < FVirtualItemCount) then
    begin
      FOnGetItem(Self, AIndex, AItem);
      Result := True;
    end
    else
      Result := False;
  end
  else
  begin
    if (AIndex >= 0) and (AIndex < FItems.Count) then
    begin
      AItem := FItems[AIndex];
      Result := True;
    end
    else
      Result := False;
  end;
end;

procedure THbVirtualList.RebuildFilteredIndices;
var
  I: Integer;
begin
  FFilteredIndices.Clear;
  for I := 0 to FItems.Count - 1 do
    if ItemMatchesFilter(FItems[I]) then
      FFilteredIndices.Add(I);
  SyncSelectionManagerContext;
end;

/// <summary>
/// 列表条目的稳定身份只来自条目自带的 Id。空 Id 就是没有身份，返回无效键让
/// 选择模型跳过它，而不是造一个行号键冒充对象。
/// </summary>
function THbVirtualList.ItemScopeKey(const AItemId: string): THbScopeKey;
begin
  if Trim(AItemId) = '' then
    Exit(Default(THbScopeKey));
  Result := THbScopeKey.Create('virtuallist', 'local', AItemId);
end;

procedure THbVirtualList.SyncSelectionManagerContext;
var
  TotalCount, I, ActualIdx: Integer;
  VisKeys, LoadKeys: TArray<THbScopeKey>;
  Item: THbVirtualListItem;
begin
  TotalCount := GetFilteredCount;
  SetLength(VisKeys, TotalCount);
  for I := 0 to TotalCount - 1 do
  begin
    if Assigned(FOnGetItem) and (FVirtualItemCount > 0) then
      ActualIdx := I
    else if FSearchFilter <> '' then
      ActualIdx := FFilteredIndices[I]
    else
      ActualIdx := I;

    if GetItem(ActualIdx, Item) then
      VisKeys[I] := ItemScopeKey(Item.Id)
    else
      VisKeys[I] := Default(THbScopeKey);
  end;
  FSelectionManager.SetVisibleKeys(VisKeys);

  // Loaded keys
  if Assigned(FOnGetItem) and (FVirtualItemCount > 0) then
    FSelectionManager.SetLoadedKeys(VisKeys)
  else
  begin
    SetLength(LoadKeys, FItems.Count);
    for I := 0 to FItems.Count - 1 do
      LoadKeys[I] := ItemScopeKey(FItems[I].Id);
    FSelectionManager.SetLoadedKeys(LoadKeys);
  end;
end;

procedure THbVirtualList.SetSearchFilter(const Value: string);
begin
  if FSearchFilter <> Value then
  begin
    FSearchFilter := Value;
    FSearchFilterLower := LowerCase(Trim(Value));
    CancelSearchDebounce;
    RebuildFilteredIndices;
    UpdateScrollBars;
    UpdateBatchBar;
    Invalidate;
  end;
end;

/// <summary>
/// 过滤判据的单一真相源。AddItem 的增量插入、RebuildFilteredIndices 的全量重建和批量
/// 替换提交后的重建共用它；三处各写一遍谓词，刷新一次就会让可见集合与索引互相漂移。
/// </summary>
function THbVirtualList.ItemMatchesFilter(const AItem: THbVirtualListItem): Boolean;
begin
  if FSearchFilterLower = '' then
    Exit(True);
  Result := (Pos(FSearchFilterLower, LowerCase(AItem.Title)) > 0) or
            (Pos(FSearchFilterLower, LowerCase(AItem.SummaryLine1)) > 0) or
            (Pos(FSearchFilterLower, LowerCase(AItem.GroupTitle)) > 0);
end;

/// <summary>
/// 条目的唯一落点。替换事务进行中只进暂存集合——正式列表、勾选、焦点、滚动在提交前
/// 完全不变，因此事务中途没有任何一方能观察到半成品。否则进正式列表并增量维护过滤索引，
/// 与原有 BeginUpdate/EndUpdate 语义一致。
/// </summary>
procedure THbVirtualList.AppendItem(const AItem: THbVirtualListItem);
var
  NewIdx: Integer;
begin
  if FReplaceDepth > 0 then
  begin
    FReplaceStaging.Add(AItem);
    Exit;
  end;

  NewIdx := FItems.Add(AItem);
  if ItemMatchesFilter(AItem) then
    FFilteredIndices.Add(NewIdx);

  if FUpdateCount = 0 then
  begin
    SyncSelectionManagerContext;
    UpdateScrollBars;
    Invalidate;
  end;
end;

function THbVirtualList.GetInReplaceTransaction: Boolean;
begin
  Result := FReplaceDepth > 0;
end;

procedure THbVirtualList.DiscardReplaceStaging;
begin
  FreeAndNil(FReplaceStaging);
  FReplaceDepth := 0;
end;

procedure THbVirtualList.BeginReplaceItems;
begin
  // 显式拒绝：虚拟回调行由 OnGetItem 拥有，不是可暂存/整批替换的本地集合。
  if Assigned(FOnGetItem) or (FVirtualItemCount > 0) then
    raise EHbVirtualListReplaceException.Create(
      'THbVirtualList.BeginReplaceItems: bulk replacement is not available for a virtual ' +
      'callback data source (OnGetItem / VirtualItemCount). Detach the callback first.');
  if FReplaceStaging = nil then
    FReplaceStaging := TList<THbVirtualListItem>.Create;
  Inc(FReplaceDepth);
end;

procedure THbVirtualList.EndReplaceItems;
begin
  if FReplaceDepth <= 0 then
    raise EHbVirtualListReplaceException.Create(
      'THbVirtualList.EndReplaceItems: no replacement transaction is open (a duplicated end, ' +
      'or an end without a matching BeginReplaceItems). InReplaceTransaction=' +
      BoolToStr(GetInReplaceTransaction, True));
  Dec(FReplaceDepth);
  // 嵌套替换：只有最外层结束才提交，内层结束不发布任何东西。
  if FReplaceDepth > 0 then
    Exit;
  try
    CommitReplaceItems(FReplaceStaging);
  finally
    DiscardReplaceStaging;
  end;
end;

procedure THbVirtualList.AbortReplaceItems;
begin
  if FReplaceDepth <= 0 then
    raise EHbVirtualListReplaceException.Create(
      'THbVirtualList.AbortReplaceItems: no replacement transaction is open.');
  // 丢弃暂存集合即回滚：正式列表与交互状态自始至终没被碰过。
  DiscardReplaceStaging;
end;

procedure THbVirtualList.ReplaceItems(const AItems: TArray<THbVirtualListItem>);
var
  It: THbVirtualListItem;
begin
  BeginReplaceItems;
  try
    // 记录按原样入列：TimestampStr / IsPinned / IsSelected / Payload / Actions 由调用方给定。
    for It in AItems do
      AppendItem(It);
    EndReplaceItems;
  except
    DiscardReplaceStaging;
    raise;
  end;
end;

function THbVirtualList.BeginReplaceScope: IHbVirtualListReplaceScope;
begin
  BeginReplaceItems;
  Result := THbVirtualListReplaceScope.Create(Self);
end;

/// <summary>
/// ID 校验，在任何正式状态被改动之前完成。空 Id 没有稳定身份，重复 Id 让勾选/焦点/滚动
/// 的迁移出现歧义；两者都必须在提交前失败，而不是在提交后把歧义留给用户。
/// </summary>
procedure THbVirtualList.ValidateReplaceStaging(const AStaging: TList<THbVirtualListItem>);
var
  I: Integer;
  Seen: TDictionary<string, Integer>;
  It: THbVirtualListItem;
begin
  if AStaging = nil then
    raise EHbVirtualListReplaceException.Create(
      'THbVirtualList: replacement transaction has no staged items.');
  Seen := TDictionary<string, Integer>.Create;
  try
    for I := 0 to AStaging.Count - 1 do
    begin
      It := AStaging[I];
      if Trim(It.Id) = '' then
        raise EHbVirtualListReplaceException.CreateFmt(
          'THbVirtualList: staged item %d has an empty Id. Item.Id is the stable identity that ' +
          'selection, focus and scroll state migrate by; an item without one cannot take part ' +
          'in a bulk replacement.', [I]);
      if Seen.ContainsKey(It.Id) then
        raise EHbVirtualListReplaceException.CreateFmt(
          'THbVirtualList: staged item %d repeats Id [%s] (first seen at staged index %d). ' +
          'Ids must be unique within one replacement.', [I, It.Id, Seen[It.Id]]);
      Seen.Add(It.Id, I);
    end;
  finally
    Seen.Free;
  end;
end;

/// <summary>
/// 提交批量替换。所有可能失败的步骤（校验、锚点读取、迁移计算）都在改动正式状态之前完成；
/// 之后的 Clear/AddRange 只搬已经算好的数据。因此任何异常都留在旧列表与旧交互状态上。
/// </summary>
procedure THbVirtualList.CommitReplaceItems(const AStaging: TList<THbVirtualListItem>);
var
  OldIds, NewIds: TDictionary<string, Integer>;
  NewItems: TArray<THbVirtualListItem>;
  NewFiltered: TArray<Integer>;
  CheckedKeys: TArray<THbScopeKey>;
  TopRowIndex, RowOffset, NewTopIndex, NewFocusIndex, NewScrollOffset: Integer;
  FocusId, AnchorId: string;
  HasFocusAnchor: Boolean;
  I, N, NewFilteredCount, MaxOffset, VisH, TopOffset: Integer;
  K: THbScopeKey;
  It: THbVirtualListItem;
begin
  ValidateReplaceStaging(AStaging);
  if Assigned(FOnGetItem) or (FVirtualItemCount > 0) then
    raise EHbVirtualListReplaceException.Create(
      'THbVirtualList: a virtual callback data source was attached during the replacement ' +
      'transaction. Bulk replacement cannot be committed against a virtual data source.');

  N := AStaging.Count;
  SetLength(NewItems, N);
  SetLength(NewFiltered, N);
  NewIds := TDictionary<string, Integer>.Create;
  OldIds := TDictionary<string, Integer>.Create;
  try
    // ---- 新集合与 Id -> 新下标 映射 ----
    NewFilteredCount := 0;
    for I := 0 to N - 1 do
    begin
      It := AStaging[I];
      NewItems[I] := It;
      NewIds.Add(It.Id, I);
      if ItemMatchesFilter(It) then
      begin
        NewFiltered[NewFilteredCount] := I;
        Inc(NewFilteredCount);
      end;
    end;
    SetLength(NewFiltered, NewFilteredCount);

    // ---- 迁移源：提交前一刻的正式列表 ----
    for I := 0 to FItems.Count - 1 do
    begin
      It := FItems[I];
      // 旧集合自身不保证 Id 唯一（历史数据由 AddItem 逐条加入，未做唯一性约束）。锚点以
      // 第一次出现者为凭：确定性优先，不做静默猜测。
      if not OldIds.ContainsKey(It.Id) then
        OldIds.Add(It.Id, I);
    end;

    // 焦点锚点是稳定 Id，不是行号。
    FocusId := '';
    HasFocusAnchor := False;
    if (FFocusedIndex >= 0) and (FFocusedIndex < FItems.Count) then
    begin
      FocusId := FItems[FFocusedIndex].Id;
      HasFocusAnchor := Trim(FocusId) <> '';
    end;

    // 滚动锚点：替换前顶部行的稳定 Id + 行内像素偏移。
    TopRowIndex := 0;
    RowOffset := FScrollOffset;
    if FRowHeight > 0 then
    begin
      TopRowIndex := FScrollOffset div FRowHeight;
      RowOffset := FScrollOffset mod FRowHeight;
    end;
    if FItems.Count = 0 then
      TopRowIndex := 0
    else
      TopRowIndex := EnsureRange(TopRowIndex, 0, FItems.Count - 1);
    AnchorId := '';
    if TopRowIndex < FItems.Count then
      AnchorId := FItems[TopRowIndex].Id;

    // ---- 焦点：按稳定 Id 落到新集合中的过滤位置；行号本身从不作为身份传递 ----
    NewFocusIndex := -1;
    if HasFocusAnchor and NewIds.ContainsKey(FocusId) then
      for I := 0 to NewFilteredCount - 1 do
        if NewFiltered[I] = NewIds[FocusId] then
        begin
          NewFocusIndex := I;
          Break;
        end;

    // ---- 滚动：顶部 Id 存活即原位恢复；消失则先前再后找最近存活项；全灭回 0 ----
    NewTopIndex := -1;
    if (AnchorId <> '') and NewIds.ContainsKey(AnchorId) then
      NewTopIndex := NewIds[AnchorId]
    else
    begin
      for I := TopRowIndex + 1 to FItems.Count - 1 do
        if NewIds.ContainsKey(FItems[I].Id) then
        begin
          NewTopIndex := NewIds[FItems[I].Id];
          Break;
        end;
      if NewTopIndex < 0 then
        for I := TopRowIndex - 1 downto 0 do
          if NewIds.ContainsKey(FItems[I].Id) then
          begin
            NewTopIndex := NewIds[FItems[I].Id];
            Break;
          end;
      if NewTopIndex < 0 then
        NewTopIndex := 0;
    end;
    // 行内偏移按提交后的行高钳制：密度/DPI 变化后不会把偏移送出新行高。
    if FRowHeight > 0 then
      RowOffset := EnsureRange(RowOffset, 0, FRowHeight - 1)
    else
      RowOffset := 0;
    NewScrollOffset := NewTopIndex * FRowHeight + RowOffset;

    // ---- 到这里才动正式状态 ----
    FItems.Clear;
    FItems.Capacity := N;
    FItems.AddRange(NewItems);
    FFilteredIndices.Clear;
    FFilteredIndices.AddRange(NewFiltered);

    // 已删除的 key 必须从选择模型移除；仅被过滤但仍在已加载集合中的 key 才会被
    // SyncSelectionManagerContext 算成 hidden selected。
    CheckedKeys := FSelectionManager.GetCheckedKeys;
    for K in CheckedKeys do
    begin
      if K.ScopeRef <> 'virtuallist' then
        Continue; // 不是本列表的键，不代他人清理
      if not NewIds.ContainsKey(K.ObjectRef) then
        FSelectionManager.SetChecked(K, False);
    end;

    // 勾选索引按稳定键重算，而不是沿用旧行号。先清再填：旧行号对新集合毫无意义，
    // 累积下去会让 SelectedIndices 指向替换后并不存在的行。
    FSelectedIndices.Clear;
    for I := 0 to NewFilteredCount - 1 do
    begin
      It := NewItems[NewFiltered[I]];
      if FSelectionManager.IsChecked(ItemScopeKey(It.Id)) then
        FSelectedIndices.Add(I);
    end;

    ApplyCommittedFocus(NewFocusIndex, FocusId);

    // 数据缩短、零行、DPI/密度变化后不得越界。
    if FPnlBatchBar.Visible then
      TopOffset := FPnlBatchBar.Height
    else
      TopOffset := 0;
    VisH := Max(1, Height - TopOffset);
    MaxOffset := Max(0, NewFilteredCount * FRowHeight - VisH);
    FScrollOffset := EnsureRange(NewScrollOffset, 0, MaxOffset);
  finally
    NewIds.Free;
    OldIds.Free;
  end;

  if FUpdateCount = 0 then
  begin
    SyncSelectionManagerContext;
    UpdateBatchBar;
    UpdateScrollBars;
    Invalidate;
  end;
end;

procedure THbVirtualList.ApplyCommittedFocus(AIndex: Integer; const AItemId: string);
var
  Key: THbScopeKey;
begin
  // 焦点项消失时清焦点：禁止把行号焦点转给另一个对象。
  FFocusedIndex := AIndex;
  if AIndex >= 0 then
  begin
    Key := ItemScopeKey(AItemId);
    if Key.IsValid then
      FSelectionManager.SetFocus(AIndex, Key)
    else
      FSelectionManager.ClearFocus;
  end
  else
    FSelectionManager.ClearFocus;
end;

procedure THbVirtualList.OnSearchDebounceTick(ADeltaMs: Double);
begin
  CancelSearchDebounce;
  RebuildFilteredIndices;
  UpdateScrollBars;
  UpdateBatchBar;
  Invalidate;
end;

procedure THbVirtualList.OnSummaryHoverTick(ADeltaMs: Double);
var
  Item: THbVirtualListItem;
  PopupText: string;
begin
  CancelSummaryHover;
  if (FHoveredRowIndex >= 0) and GetItem(FHoveredRowIndex, Item) then
  begin
    PopupText := Item.Title + #13#10 + Item.SummaryLine1;
    if Item.SummaryLine2 <> '' then
      PopupText := PopupText + #13#10 + Item.SummaryLine2;

    if Assigned(FOnGetSummaryPopupText) then
      FOnGetSummaryPopupText(Self, Item, PopupText);

    Hint := PopupText;
    Application.ActivateHint(Mouse.CursorPos);
  end;
end;

procedure THbVirtualList.UpdateBatchBar;
var
  TotalSel, HiddenSel: Integer;
  NewCol: TColor;
begin
  TotalSel := FSelectionManager.TotalSelectedCount;
  HiddenSel := FSelectionManager.HiddenSelectedCount;

  if Assigned(FPnlBatchBar) then
  begin
    FPnlBatchBar.Visible := (TotalSel > 0);
    if Assigned(FPnlBatchBar) then
    begin
      NewCol := AlphaColorToColor(THbTheme.Tokens.SurfaceAlt);
      if FPnlBatchBar.ParentBackground then
        FPnlBatchBar.ParentBackground := False;
      if FPnlBatchBar.Color <> NewCol then
        FPnlBatchBar.Color := NewCol;
    end;
    if Assigned(FLblBatchStats) then
    begin
      if HiddenSel > 0 then
        FLblBatchStats.Caption := Format('  已选中 %d 项 (隐藏 %d 项):', [TotalSel, HiddenSel])
      else
        FLblBatchStats.Caption := Format('  已选中 %d 项:', [TotalSel]);
      NewCol := AlphaColorToColor(THbTheme.Tokens.Ink);
      if FLblBatchStats.Font.Color <> NewCol then
        FLblBatchStats.Font.Color := NewCol;
      FLblBatchStats.Transparent := True;
    end;
  end;

  if Assigned(FOnSelectionChange) then
    FOnSelectionChange(Self, GetSelectedIds);
end;

procedure THbVirtualList.OnSelectAllClick(Sender: TObject);
var
  LTotal: Integer;
begin
  LTotal := GetFilteredCount;
  if LTotal <= 0 then
    FSelectionManager.DeselectAll
  else if FSelectionManager.VisibleSelectedCount >= LTotal then
    FSelectionManager.DeselectAll
  else
    FSelectionManager.SelectAll(sasVisible);

  // Sync back to FSelectedIndices for backward compatibility
  FSelectedIndices.Clear;
  for var I := 0 to LTotal - 1 do
  begin
    var Item: THbVirtualListItem;
    if GetItem(I, Item) then
    begin
      var K := ItemScopeKey(Item.Id);
      if FSelectionManager.IsChecked(K) then
        FSelectedIndices.Add(I);
    end;
  end;

  UpdateBatchBar;
  Invalidate;
end;

function THbVirtualList.GetViewportTopOffset: Integer;
begin
  if Assigned(FPnlBatchBar) and FPnlBatchBar.Visible then
    Result := FPnlBatchBar.Height
  else
    Result := 0;
end;

function THbVirtualList.GetMaxScrollOffset: Integer;
var
  VisH, TotalH: Integer;
begin
  VisH := Max(1, Height - GetViewportTopOffset);
  TotalH := GetFilteredCount * FRowHeight;
  Result := Max(0, TotalH - VisH);
end;

function THbVirtualList.GetScrollbarGeometry(out ATrackRect, AThumbRect: TRect;
  out AMaxOffset: Integer): Boolean;
var
  TopOffset, VisH, TotalCount, TotalH: Integer;
  ThumbW, RightMargin, TrackH, MinThumbH, ThumbH, Travel, ThumbY: Integer;
begin
  ATrackRect := TRect.Empty;
  AThumbRect := TRect.Empty;
  TopOffset := GetViewportTopOffset;
  VisH := Height - TopOffset;
  TotalCount := GetFilteredCount;
  TotalH := TotalCount * FRowHeight;
  AMaxOffset := Max(0, TotalH - Max(1, VisH));
  if (TotalCount <= 0) or (VisH <= 0) or (AMaxOffset <= 0) or (Width <= 0) then
    Exit(False);

  ThumbW := Max(4, ScalePixels(6));
  RightMargin := Max(2, ScalePixels(3));
  ATrackRect := Rect(Width - RightMargin - ThumbW, TopOffset + ScalePixels(4),
    Width - RightMargin, Height - ScalePixels(4));
  TrackH := ATrackRect.Height;
  if TrackH < ScalePixels(12) then
  begin
    ATrackRect := TRect.Empty;
    Exit(False);
  end;

  MinThumbH := Min(TrackH, Max(ScalePixels(24), ThumbW * 3));
  ThumbH := EnsureRange(MulDiv(VisH, TrackH, TotalH), MinThumbH, TrackH);
  Travel := Max(0, TrackH - ThumbH);
  ThumbY := ATrackRect.Top + MulDiv(EnsureRange(FScrollOffset, 0, AMaxOffset), Travel, AMaxOffset);
  AThumbRect := Rect(ATrackRect.Left, ThumbY, ATrackRect.Right, ThumbY + ThumbH);
  Result := True;
end;

function THbVirtualList.GetScrollbarTrackRect: TRect;
var
  ThumbR: TRect;
  MaxOffset: Integer;
begin
  if not GetScrollbarGeometry(Result, ThumbR, MaxOffset) then
    Result := TRect.Empty;
end;

function THbVirtualList.GetScrollbarThumbRect: TRect;
var
  TrackR: TRect;
  MaxOffset: Integer;
begin
  if not GetScrollbarGeometry(TrackR, Result, MaxOffset) then
    Result := TRect.Empty;
end;

function THbVirtualList.GetEffectiveRowActions(
  const AItemActions: TArray<THbVirtualListAction>): TArray<THbVirtualListAction>;
var
  I: Integer;
begin
  if Length(AItemActions) > 0 then
    Exit(AItemActions);
  if FDefaultItemActions.Count > 0 then
  begin
    SetLength(Result, FDefaultItemActions.Count);
    for I := 0 to FDefaultItemActions.Count - 1 do
      Result[I] := FDefaultItemActions[I];
  end
  else
    SetLength(Result, 0);
end;

procedure THbVirtualList.ComputeRowGeometry(ATopY: Integer; AHasShape: Boolean;
  const AActions: TArray<THbVirtualListAction>; AHasScrollbar: Boolean; ADC: HDC;
  out ARowRect, ACheckRect, AShapeRect, ATextRect, AActionsRect: TRect;
  out ASlotRects: TArray<TRect>);
var
  PadX, GapY, RightInset, RowInnerH, ChkSz, ShpSz, TextLeft, TextRight: Integer;
  ActRightPad, ActGap, SafeGap, CurRight, I, SlotW: Integer;
  TempDC, MeasureDC: HDC;
  OldFont: HFONT;
  Sz: TSize;
begin
  PadX := ScalePixels(6);
  GapY := Max(2, ScalePixels(3));
  RightInset := PadX;
  if AHasScrollbar then
    RightInset := Max(PadX, Max(2, ScalePixels(3)) + Max(4, ScalePixels(6)) + ScalePixels(5));

  ARowRect := Rect(PadX, ATopY, Max(PadX + 1, Width - RightInset), ATopY + FRowHeight - GapY);
  RowInnerH := Max(1, ARowRect.Height);
  ChkSz := ScalePixels(15);
  ShpSz := ScalePixels(10);

  ACheckRect := Rect(ARowRect.Left + ScalePixels(10), ARowRect.Top + (RowInnerH - ChkSz) div 2,
    ARowRect.Left + ScalePixels(10) + ChkSz, ARowRect.Top + (RowInnerH - ChkSz) div 2 + ChkSz);
  if AHasShape then
  begin
    AShapeRect := Rect(ACheckRect.Right + ScalePixels(8), ARowRect.Top + (RowInnerH - ShpSz) div 2,
      ACheckRect.Right + ScalePixels(8) + ShpSz, ARowRect.Top + (RowInnerH - ShpSz) div 2 + ShpSz);
    TextLeft := AShapeRect.Right + ScalePixels(10);
  end
  else
  begin
    AShapeRect := TRect.Empty;
    TextLeft := ACheckRect.Right + ScalePixels(10);
  end;

  SafeGap := ScalePixels(12);
  if Length(AActions) > 0 then
  begin
    ActRightPad := ScalePixels(8);
    ActGap := ScalePixels(6);
    SetLength(ASlotRects, Length(AActions));
    TempDC := 0;
    MeasureDC := ADC;
    OldFont := 0;
    try
      if (MeasureDC = 0) and HandleAllocated then
      begin
        EnsureGdiResources;
        TempDC := GetDC(Handle);
        MeasureDC := TempDC;
      end;
      if (MeasureDC <> 0) and (FHFontSmallBold <> 0) then
        OldFont := SelectObject(MeasureDC, FHFontSmallBold);

      CurRight := ARowRect.Right - ActRightPad;
      for I := High(AActions) downto 0 do
      begin
        if MeasureDC <> 0 then
        begin
          Sz.cx := 0;
          GetTextExtentPoint32W(MeasureDC, PWideChar(AActions[I].Caption), Length(AActions[I].Caption), Sz);
          SlotW := Max(ScalePixels(36), Sz.cx + ScalePixels(10));
        end
        else
          SlotW := Max(ScalePixels(36), Length(AActions[I].Caption) * ScalePixels(11) + ScalePixels(12));
        ASlotRects[I] := Rect(CurRight - SlotW, ARowRect.Top + ScalePixels(4),
          CurRight, ARowRect.Bottom - ScalePixels(4));
        CurRight := ASlotRects[I].Left - ActGap;
      end;
    finally
      if OldFont <> 0 then
        SelectObject(MeasureDC, OldFont);
      if TempDC <> 0 then
        ReleaseDC(Handle, TempDC);
    end;
    AActionsRect := Rect(ASlotRects[0].Left, ARowRect.Top + ScalePixels(4),
      ARowRect.Right - ActRightPad, ARowRect.Bottom - ScalePixels(4));
    TextRight := Max(TextLeft, AActionsRect.Left - SafeGap);
  end
  else
  begin
    SetLength(ASlotRects, 0);
    AActionsRect := TRect.Empty;
    TextRight := Max(TextLeft, ARowRect.Right - SafeGap);
  end;

  ATextRect := Rect(TextLeft, ARowRect.Top + ScalePixels(2), TextRight, ARowRect.Bottom - ScalePixels(2));
end;

function THbVirtualList.GetRowTextAndActionRects(AVisibleRowIndex: Integer;
  out ATextRect, AActionsRect: TRect): Boolean;
var
  TotalCount, StartIdx, RowIdx, ItemIdx, CurY, MaxOffset: Integer;
  Item: THbVirtualListItem;
  TrackR, ThumbR, RowR, CheckR, ShapeR: TRect;
  SlotRects: TArray<TRect>;
  EffActions: TArray<THbVirtualListAction>;
  HasScroll: Boolean;
begin
  ATextRect := TRect.Empty;
  AActionsRect := TRect.Empty;
  TotalCount := GetFilteredCount;
  if (TotalCount <= 0) or (AVisibleRowIndex < 0) then
    Exit(False);

  StartIdx := EnsureRange(FScrollOffset div FRowHeight, 0, Max(0, TotalCount - 1));
  RowIdx := StartIdx + AVisibleRowIndex;
  if RowIdx >= TotalCount then
    Exit(False);

  CurY := GetViewportTopOffset + 2 - (FScrollOffset mod FRowHeight) + AVisibleRowIndex * FRowHeight;
  if CurY > Height then
    Exit(False);

  if Assigned(FOnGetItem) and (FVirtualItemCount > 0) then
    ItemIdx := RowIdx
  else if FSearchFilter <> '' then
    ItemIdx := FFilteredIndices[RowIdx]
  else
    ItemIdx := RowIdx;

  if not GetItem(ItemIdx, Item) then
    Exit(False);

  HasScroll := GetScrollbarGeometry(TrackR, ThumbR, MaxOffset);
  EffActions := GetEffectiveRowActions(Item.Actions);
  ComputeRowGeometry(CurY, Item.StatusShape <> ssNone, EffActions, HasScroll, 0,
    RowR, CheckR, ShapeR, ATextRect, AActionsRect, SlotRects);
  Result := True;
end;

procedure THbVirtualList.UpdateScrollBars;
begin
  // 屏蔽 Win32 原生非客户区滚动条，完全改由 Paint 自绘 6px 细圆角滚动条。
  FScrollOffset := EnsureRange(FScrollOffset, 0, GetMaxScrollOffset);
  if HandleAllocated and ((GetWindowLongPtr(Handle, GWL_STYLE) and WS_VSCROLL) <> 0) then
    ShowScrollBar(Handle, SB_VERT, False);
end;

procedure THbVirtualList.ScrollTo(AOffset: Integer);
begin
  FScrollOffset := EnsureRange(AOffset, 0, GetMaxScrollOffset);
  UpdateScrollBars;
  Invalidate;
end;

procedure THbVirtualList.EnsureIndexVisible(AIndex: Integer);
var
  TopOffset, VisH, RowTop, RowBottom: Integer;
begin
  if AIndex < 0 then
    Exit;
  if FPnlBatchBar.Visible then
    TopOffset := FPnlBatchBar.Height
  else
    TopOffset := 0;
  VisH := Max(1, Height - TopOffset);

  RowTop := AIndex * FRowHeight;
  RowBottom := RowTop + FRowHeight;

  if RowTop < FScrollOffset then
    ScrollTo(RowTop)
  else if RowBottom > FScrollOffset + VisH then
    ScrollTo(RowBottom - VisH);
end;

procedure THbVirtualList.Resize;
begin
  inherited;
  RecalculateRowHeight;
  UpdateScrollBars;
  Invalidate;
end;

procedure THbVirtualList.CreateWnd;
begin
  inherited;
  RecalculateRowHeight;
  UpdateScrollBars;
end;

procedure THbVirtualList.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  // 不注入 WS_VSCROLL，彻底隐藏 Win32 17px 灰粗滚动条。
  Params.Style := Params.Style and (not WS_VSCROLL);
end;

procedure THbVirtualList.WMVScroll(var Message: TWMVScroll);
var
  PageH, TotalCount: Integer;
begin
  PageH := Max(FRowHeight, Height - GetViewportTopOffset);
  TotalCount := GetFilteredCount;

  case Message.ScrollCode of
    SB_LINEUP:   ScrollTo(FScrollOffset - FRowHeight);
    SB_LINEDOWN: ScrollTo(FScrollOffset + FRowHeight);
    SB_PAGEUP:   ScrollTo(FScrollOffset - PageH);
    SB_PAGEDOWN: ScrollTo(FScrollOffset + PageH);
    SB_THUMBPOSITION, SB_THUMBTRACK: ScrollTo(Message.Pos);
    SB_TOP:      ScrollTo(0);
    SB_BOTTOM:   ScrollTo(TotalCount * FRowHeight);
  end;
end;

procedure THbVirtualList.CMMouseWheel(var Message: TCMMouseWheel);
begin
  inherited;
  if Message.WheelDelta > 0 then
    ScrollTo(FScrollOffset - FRowHeight * 2)
  else
    ScrollTo(FScrollOffset + FRowHeight * 2);
  Message.Result := 1;
end;

procedure THbVirtualList.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  CancelSummaryHover;
  FHoveredRowIndex := -1;
  if (not FScrollDragging) and FScrollHovered then
  begin
    FScrollHovered := False;
    Invalidate;
  end;
end;

procedure THbVirtualList.AddItem(const AId, AGroupKey, AGroupTitle, ATitle, ASummary1, ASummary2: string;
  ATone: THbBadgeTone; const AStatusText: string; const ATags: TArray<string>;
  AShape: THbStatusShape);
var
  Item: THbVirtualListItem;
begin
  Item := Default(THbVirtualListItem);
  Item.Id := AId;
  Item.GroupKey := AGroupKey;
  Item.GroupTitle := AGroupTitle;
  Item.Title := ATitle;
  Item.SummaryLine1 := ASummary1;
  Item.SummaryLine2 := ASummary2;
  Item.StatusTone := ATone;
  Item.StatusShape := AShape;
  Item.StatusText := AStatusText;
  Item.Tags := Copy(ATags);
  Item.TimestampStr := FormatDateTime('hh:nn:ss', Now);
  Item.IsSelected := False;

  AppendItem(Item);
end;

procedure THbVirtualList.BeginUpdate;
begin
  Inc(FUpdateCount);
end;

procedure THbVirtualList.EndUpdate;
begin
  if FUpdateCount > 0 then
  begin
    Dec(FUpdateCount);
    if FUpdateCount = 0 then
    begin
      SyncSelectionManagerContext;
      // 批次栏必须一起同步：批量替换契约要求"成功时一次性同步选择、批次栏、滚动条与重绘"，
      // 而 DeepAxis 的刷新是 BeginUpdate 包住 BeginReplaceItems 的，缺这一步批次栏会停在
      // 替换前的文案上。
      UpdateBatchBar;
      UpdateScrollBars;
      Invalidate;
    end;
  end;
end;

procedure THbVirtualList.ClearItems;
begin
  if FReplaceDepth > 0 then
    raise EHbVirtualListReplaceException.Create(
      'THbVirtualList.ClearItems cannot be called inside a replacement transaction. ' +
      'ClearItems is a total clear (selection, focus and scroll included); mixing it into a ' +
      'staged replacement would silently discard the staged set. Call AbortReplaceItems ' +
      'first, or stage an empty set to replace with nothing.');
  FItems.Clear;
  FFilteredIndices.Clear;
  FSelectedIndices.Clear;
  FFocusedIndex := -1;
  FScrollOffset := 0;
  FSelectionManager.ClearChecked;
  FSelectionManager.ClearFocus;
  if FUpdateCount = 0 then
  begin
    SyncSelectionManagerContext;
    UpdateBatchBar;
    UpdateScrollBars;
    Invalidate;
  end;
end;

procedure THbVirtualList.SelectItem(AIndex: Integer; AAccumulate: Boolean);
var
  Item: THbVirtualListItem;
  K: THbScopeKey;
begin
  if not GetItem(AIndex, Item) then
    Exit;

  K := ItemScopeKey(Item.Id);
  if not K.IsValid then
    Exit; // 无身份条目不参与稳定勾选，等价的行号键只会让选择串到别的条目上

  if not AAccumulate then
  begin
    FSelectionManager.ClearChecked;
    FSelectedIndices.Clear;
  end;

  FSelectionManager.ToggleChecked(K);

  if FSelectedIndices.Contains(AIndex) then
    FSelectedIndices.Remove(AIndex)
  else
    FSelectedIndices.Add(AIndex);

  UpdateBatchBar;
  Invalidate;
end;

procedure THbVirtualList.DeselectAll;
begin
  FSelectedIndices.Clear;
  FSelectionManager.DeselectAll;
  UpdateBatchBar;
  Invalidate;
end;

function THbVirtualList.GetSelectedIds: TArray<string>;
var
  CheckedKeys: TArray<THbScopeKey>;
  I: Integer;
begin
  CheckedKeys := FSelectionManager.GetCheckedKeys;
  SetLength(Result, Length(CheckedKeys));
  for I := 0 to High(CheckedKeys) do
    Result[I] := CheckedKeys[I].ObjectRef;
end;

procedure THbVirtualList.CancelScrollbarDrag;
begin
  if not FScrollDragging then
    Exit;
  FScrollDragging := False;
  if MouseCapture then
    MouseCapture := False;
  Invalidate;
end;

procedure THbVirtualList.WMCancelMode(var Message: TWMCancelMode);
begin
  inherited;
  CancelScrollbarDrag;
end;

procedure THbVirtualList.WMCaptureChanged(var Message: TMessage);
begin
  inherited;
  if FScrollDragging and (HWND(Message.LParam) <> Handle) then
    CancelScrollbarDrag;
end;

procedure THbVirtualList.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  TopOffset, ClickedIdx, TotalCount, MaxOffset, Travel, DeltaY: Integer;
  TrackR, ThumbR, HitTrackR: TRect;
  NewScrollHovered: Boolean;
begin
  inherited;
  if FScrollDragging then
  begin
    if not (ssLeft in Shift) then
    begin
      CancelScrollbarDrag;
      Exit;
    end;
    if GetScrollbarGeometry(TrackR, ThumbR, MaxOffset) and (MaxOffset > 0) then
    begin
      Travel := TrackR.Height - ThumbR.Height;
      if Travel > 0 then
      begin
        DeltaY := Y - FScrollDragStartY;
        ScrollTo(FScrollDragStartOffset + MulDiv(DeltaY, MaxOffset, Travel));
      end;
    end
    else
      CancelScrollbarDrag;
    Exit;
  end;

  NewScrollHovered := False;
  if GetScrollbarGeometry(TrackR, ThumbR, MaxOffset) then
  begin
    HitTrackR := Rect(TrackR.Left - ScalePixels(4), TrackR.Top, Width, TrackR.Bottom);
    NewScrollHovered := PtInRect(HitTrackR, Point(X, Y));
  end;
  if NewScrollHovered <> FScrollHovered then
  begin
    FScrollHovered := NewScrollHovered;
    Invalidate;
  end;
  if FScrollHovered then
  begin
    CancelSummaryHover;
    FHoveredRowIndex := -1;
    Exit;
  end;

  TopOffset := GetViewportTopOffset;
  if Y < TopOffset then
  begin
    CancelSummaryHover;
    FHoveredRowIndex := -1;
    Exit;
  end;

  TotalCount := GetFilteredCount;
  ClickedIdx := (Y - TopOffset + FScrollOffset) div FRowHeight;
  if (ClickedIdx >= 0) and (ClickedIdx < TotalCount) then
  begin
    if FHoveredRowIndex <> ClickedIdx then
    begin
      FHoveredRowIndex := ClickedIdx;
      CancelSummaryHover;
      FSummaryHoverAnimId := THbAnimationScheduler.Instance.Subscribe(OnSummaryHoverTick, 400.0);
    end;
  end
  else
  begin
    CancelSummaryHover;
    FHoveredRowIndex := -1;
  end;
end;

procedure THbVirtualList.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if Button = mbLeft then
    CancelScrollbarDrag;
end;

procedure THbVirtualList.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  TopOffset, ClickedIdx, ActualIdx, TotalCount, StartIdx, RowTopY, MaxOffset, ActionIdx: Integer;
  Item: THbVirtualListItem;
  TrackR, ThumbR, HitTrackR, HitThumbR, RowR, CheckR, ShapeR, TextR, ActionsR: TRect;
  SlotRects: TArray<TRect>;
  EffActions: TArray<THbVirtualListAction>;
  HasScroll: Boolean;
begin
  inherited;
  if CanFocus and Showing then
    SetFocus; // Gain keyboard focus without failing on hidden/unshown owners

  if Button <> mbLeft then
    Exit;

  HasScroll := GetScrollbarGeometry(TrackR, ThumbR, MaxOffset);
  if HasScroll then
  begin
    HitTrackR := Rect(TrackR.Left - ScalePixels(4), TrackR.Top, Width, TrackR.Bottom);
    if PtInRect(HitTrackR, Point(X, Y)) then
    begin
      HitThumbR := Rect(HitTrackR.Left, ThumbR.Top, HitTrackR.Right, ThumbR.Bottom);
      if PtInRect(HitThumbR, Point(X, Y)) then
      begin
        FScrollDragging := True;
        FScrollDragStartY := Y;
        FScrollDragStartOffset := FScrollOffset;
        FScrollHovered := True;
        MouseCapture := True;
        Invalidate;
      end
      else if Y < ThumbR.Top then
        ScrollTo(FScrollOffset - Max(FRowHeight, Height - GetViewportTopOffset))
      else
        ScrollTo(FScrollOffset + Max(FRowHeight, Height - GetViewportTopOffset));
      Exit;
    end;
  end;

  TopOffset := GetViewportTopOffset;
  if Y < TopOffset then
    Exit;

  TotalCount := GetFilteredCount;
  ClickedIdx := (Y - TopOffset + FScrollOffset) div FRowHeight;
  if (ClickedIdx >= 0) and (ClickedIdx < TotalCount) then
  begin
    if Assigned(FOnGetItem) and (FVirtualItemCount > 0) then
      ActualIdx := ClickedIdx
    else if FSearchFilter <> '' then
      ActualIdx := FFilteredIndices[ClickedIdx]
    else
      ActualIdx := ClickedIdx;

    SetFocusedIndex(ClickedIdx);

    if GetItem(ActualIdx, Item) then
    begin
      EffActions := GetEffectiveRowActions(Item.Actions);
      if Length(EffActions) > 0 then
      begin
        StartIdx := EnsureRange(FScrollOffset div FRowHeight, 0, Max(0, TotalCount - 1));
        RowTopY := TopOffset + 2 - (FScrollOffset mod FRowHeight) + (ClickedIdx - StartIdx) * FRowHeight;
        ComputeRowGeometry(RowTopY, Item.StatusShape <> ssNone, EffActions, HasScroll, 0,
          RowR, CheckR, ShapeR, TextR, ActionsR, SlotRects);
        for ActionIdx := 0 to High(SlotRects) do
        begin
          if PtInRect(SlotRects[ActionIdx], Point(X, Y)) then
          begin
            if Assigned(FOnItemAction) then
              FOnItemAction(Self, Item.Id, EffActions[ActionIdx].ActionKey);
            Exit;
          end;
        end;
      end;

      // Selection toggle
      SelectItem(ActualIdx, (ssShift in Shift) or (ssCtrl in Shift));
    end;
  end;
end;

procedure THbVirtualList.KeyDown(var Key: Word; Shift: TShiftState);
var
  TotalCount, VisRows: Integer;
  Item: THbVirtualListItem;
begin
  inherited;
  TotalCount := GetFilteredCount;
  if TotalCount <= 0 then
    Exit;

  VisRows := Max(1, (Height - IfThen(FPnlBatchBar.Visible, FPnlBatchBar.Height, 0)) div FRowHeight);

  case Key of
    VK_UP:
    begin
      SetFocusedIndex(Max(0, FFocusedIndex - 1));
      EnsureIndexVisible(FFocusedIndex);
      Key := 0;
    end;

    VK_DOWN:
    begin
      SetFocusedIndex(Min(TotalCount - 1, FFocusedIndex + 1));
      EnsureIndexVisible(FFocusedIndex);
      Key := 0;
    end;

    VK_PRIOR: // PageUp
    begin
      SetFocusedIndex(Max(0, FFocusedIndex - VisRows));
      EnsureIndexVisible(FFocusedIndex);
      Key := 0;
    end;

    VK_NEXT: // PageDown
    begin
      SetFocusedIndex(Min(TotalCount - 1, FFocusedIndex + VisRows));
      EnsureIndexVisible(FFocusedIndex);
      Key := 0;
    end;

    VK_HOME:
    begin
      SetFocusedIndex(0);
      EnsureIndexVisible(0);
      Key := 0;
    end;

    VK_END:
    begin
      SetFocusedIndex(TotalCount - 1);
      EnsureIndexVisible(TotalCount - 1);
      Key := 0;
    end;

    VK_SPACE:
    begin
      if (FFocusedIndex >= 0) and (FFocusedIndex < TotalCount) then
      begin
        SelectItem(FFocusedIndex, True);
        Key := 0;
      end;
    end;

    VK_RETURN:
    begin
      if (FFocusedIndex >= 0) and (FFocusedIndex < TotalCount) and GetItem(FFocusedIndex, Item) then
      begin
        // Trigger first available item action or default
        if Length(Item.Actions) > 0 then
        begin
          if Assigned(FOnItemAction) then
            FOnItemAction(Self, Item.Id, Item.Actions[0].ActionKey);
        end
        else if FDefaultItemActions.Count > 0 then
        begin
          if Assigned(FOnItemAction) then
            FOnItemAction(Self, Item.Id, FDefaultItemActions[0].ActionKey);
        end;
        Key := 0;
      end;
    end;

    VK_ESCAPE:
    begin
      if FSelectionManager.TotalSelectedCount > 0 then
      begin
        DeselectAll;
        Key := 0;
      end;
    end;
  end;
end;

procedure THbVirtualList.DrawStatusShape(ACanvas: TCanvas; AShape: THbStatusShape;
  ATone: THbBadgeTone; const ARect: TRect);
begin
  DrawStatusShapeDC(ACanvas.Handle, AShape, ATone, ARect);
end;

procedure THbVirtualList.DrawStatusShapeDC(DC: HDC; AShape: THbStatusShape;
  ATone: THbBadgeTone; const ARect: TRect);
var
  MidX, MidY, R: Integer;
  Tokens: THbTokens;
  ToneColor: TColor;
  Graphics: TGPGraphics;
  Brush: TGPSolidBrush;
begin
  if AShape = ssNone then
    Exit;

  if FHFontNorm = 0 then
    EnsureGdiResources;
  Tokens := THbTheme.Tokens;
  case ATone of
    btNeutral: ToneColor := AlphaColorToColor(Tokens.InkMuted);
    btBrand: ToneColor := AlphaColorToColor(Tokens.Primary);
    btSuccess: ToneColor := AlphaColorToColor(Tokens.Success);
    btWarning: ToneColor := AlphaColorToColor(Tokens.Warning);
    btDanger: ToneColor := AlphaColorToColor(Tokens.Danger);
    btChange: ToneColor := AlphaColorToColor(Tokens.Change);
    btNotice: ToneColor := AlphaColorToColor(Tokens.Notice);
    btUnresolved: ToneColor := AlphaColorToColor(Tokens.Unresolved);
  else
    ToneColor := AlphaColorToColor(Tokens.InkMuted);
  end;
  SelectObject(DC, FHBrTone[ATone]);
  SelectObject(DC, FHPnTone[ATone]);

  MidX := (ARect.Left + ARect.Right) div 2;
  MidY := (ARect.Top + ARect.Bottom) div 2;
  R := Min(ARect.Width, ARect.Height) div 2;

  case AShape of
    ssCircle:
    begin
      Graphics := TGPGraphics.Create(DC);
      try
        Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
        Graphics.SetPixelOffsetMode(PixelOffsetModeHalf);
        Brush := TGPSolidBrush.Create(ColorToARGB(ToneColor));
        try
          Graphics.FillEllipse(Brush, Single(MidX - R), Single(MidY - R),
            Single(R * 2), Single(R * 2));
        finally
          Brush.Free;
        end;
      finally
        Graphics.Free;
      end;
    end;

    ssSquare:
      Winapi.Windows.Rectangle(DC, MidX - R, MidY - R, MidX + R, MidY + R);

    ssTriangle:
    begin
      var Pts: array[0..2] of TPoint;
      Pts[0] := Point(MidX, MidY - R);
      Pts[1] := Point(MidX + R, MidY + R);
      Pts[2] := Point(MidX - R, MidY + R);
      Winapi.Windows.Polygon(DC, Pts[0], 3);
    end;

    ssDiamond:
    begin
      var Pts: array[0..3] of TPoint;
      Pts[0] := Point(MidX, MidY - R);
      Pts[1] := Point(MidX + R, MidY);
      Pts[2] := Point(MidX, MidY + R);
      Pts[3] := Point(MidX - R, MidY);
      Winapi.Windows.Polygon(DC, Pts[0], 4);
    end;
  end;
end;

type
  THbVisRow = record
    Idx: Integer;
    ItemIdx: Integer;
    RowRect: TRect;
    CheckRect: TRect;
    ShapeRect: TRect;
    TextRect: TRect;
    ActionsRect: TRect;
    StatusTone: THbBadgeTone;
    StatusShape: THbStatusShape;
    IsSel: Boolean;
    IsFoc: Boolean;
    Title: string;
    StatusText: string;
    SummaryLine1: string;
    Tags: TArray<string>;
    EffectiveActions: TArray<THbVirtualListAction>;
    ActionSlotRects: TArray<TRect>;
  end;

procedure THbVirtualList.Paint;
var
  Tokens: THbTokens;
  DC: HDC;
  OldFont: HFONT;
  OldBr: HBRUSH;
  OldPn: HPEN;
  TopOffset, StartIdx, I, ItemIdx, CurY, TotalCount, VisCount, K: Integer;
  Item: THbVirtualListItem;
  HasCheckedItems, IsCtrlFocused, IsDark, HasScrollbar: Boolean;
  TagX, TIdx, ActIdx, MaxOffset: Integer;
  StatusColor, BaseRGB: COLORREF;
  NewCol: TColor;
  BgColor, BorderColor, ToneColor: ARGB;
  Graphics: TGPGraphics;
  Brush, ThumbBrush: TGPSolidBrush;
  ThumbPath: TGPGraphicsPath;
  ThumbAlpha: Byte;
  ColInk, ColPrimary, ColSuccess, ColDanger, ColWarning, ColInfo, ColInkMuted: COLORREF;
  StatusStr, TagStr, ActCaption: string;
  Sz, BadgeSz: TSize;
  TrackR, ThumbR, TitleR, BadgeR, SumR, TagR, SlotR: TRect;
  VisRows: array[0..63] of THbVisRow;
begin
  inherited;
  Tokens := THbTheme.Tokens;
  DC := Canvas.Handle;
  EnsureGdiResources;

  if Assigned(FPnlBatchBar) then
  begin
    NewCol := AlphaColorToColor(THbTheme.Tokens.SurfaceAlt);
    if FPnlBatchBar.ParentBackground then
      FPnlBatchBar.ParentBackground := False;
    if FPnlBatchBar.Color <> NewCol then
      FPnlBatchBar.Color := NewCol;
  end;
  if Assigned(FLblBatchStats) then
  begin
    NewCol := AlphaColorToColor(THbTheme.Tokens.Ink);
    if FLblBatchStats.Font.Color <> NewCol then
      FLblBatchStats.Font.Color := NewCol;
    FLblBatchStats.Transparent := True;
  end;

  ColInk := ColorToRGB(AlphaColorToColor(Tokens.Ink));
  ColInkMuted := ColorToRGB(AlphaColorToColor(Tokens.InkMuted));
  ColPrimary := ColorToRGB(AlphaColorToColor(Tokens.Primary));
  ColSuccess := ColorToRGB(AlphaColorToColor(Tokens.Success));
  ColDanger := ColorToRGB(AlphaColorToColor(Tokens.Danger));
  ColWarning := ColorToRGB(AlphaColorToColor(Tokens.Warning));
  ColInfo := ColorToRGB(AlphaColorToColor(Tokens.Info));

  if FPnlBatchBar.Visible then
    TopOffset := FPnlBatchBar.Height
  else
    TopOffset := 0;

  // Background
  OldBr := SelectObject(DC, FHBrSurface);
  OldPn := SelectObject(DC, FHPnBorder);
  OldFont := SelectObject(DC, FHFontNorm);
  SetBkMode(DC, TRANSPARENT);
  try
    Winapi.Windows.Rectangle(DC, 0, TopOffset, Width, Height);

    TotalCount := GetFilteredCount;
    if TotalCount = 0 then
    begin
      // US-07 structured empty state presentation: DPI-scaled & word-wrapped to prevent overlap on narrow/HiDPI columns
      var LPadX := ScalePixels(24);
      var LGapY := ScalePixels(8);
      var LRight := Max(LPadX + ScalePixels(100), Width - LPadX);
      var LEmptyY := TopOffset + ScalePixels(28);
      FEmptyTitleRect := TRect.Empty;
      FEmptyHintRect := TRect.Empty;
      FEmptyActionRect := TRect.Empty;

      if FDataState.Title <> '' then
      begin
        SelectObject(DC, FHFontBold);
        SetTextColor(DC, ColInk);
        var RTitle := Rect(LPadX, LEmptyY, LRight, LEmptyY);
        DrawTextW(DC, PWideChar(FDataState.Title), Length(FDataState.Title), RTitle,
          DT_LEFT or DT_WORDBREAK or DT_NOPREFIX or DT_CALCRECT);
        RTitle.Right := LRight;
        DrawTextW(DC, PWideChar(FDataState.Title), Length(FDataState.Title), RTitle,
          DT_LEFT or DT_WORDBREAK or DT_NOPREFIX);
        FEmptyTitleRect := RTitle;
        LEmptyY := RTitle.Bottom + LGapY;
      end;

      if FDataState.Hint <> '' then
      begin
        SelectObject(DC, FHFontNorm);
        SetTextColor(DC, ColInkMuted);
        var RHint := Rect(LPadX, LEmptyY, LRight, LEmptyY);
        DrawTextW(DC, PWideChar(FDataState.Hint), Length(FDataState.Hint), RHint,
          DT_LEFT or DT_WORDBREAK or DT_NOPREFIX or DT_CALCRECT);
        RHint.Right := LRight;
        DrawTextW(DC, PWideChar(FDataState.Hint), Length(FDataState.Hint), RHint,
          DT_LEFT or DT_WORDBREAK or DT_NOPREFIX);
        FEmptyHintRect := RHint;
        LEmptyY := RHint.Bottom + LGapY;
      end;

      if FDataState.ActionCaption <> '' then
      begin
        ActCaption := '[' + FDataState.ActionCaption + ']';
        SelectObject(DC, FHFontNorm);
        SetTextColor(DC, ColPrimary);
        var RAct := Rect(LPadX, LEmptyY, LRight, LEmptyY);
        DrawTextW(DC, PWideChar(ActCaption), Length(ActCaption), RAct,
          DT_LEFT or DT_WORDBREAK or DT_NOPREFIX or DT_CALCRECT);
        RAct.Right := LRight;
        DrawTextW(DC, PWideChar(ActCaption), Length(ActCaption), RAct,
          DT_LEFT or DT_WORDBREAK or DT_NOPREFIX);
        FEmptyActionRect := RAct;
      end;
      Exit;
    end;

    // Phase 1: Collect visible rows in a single fast traversal
    HasScrollbar := GetScrollbarGeometry(TrackR, ThumbR, MaxOffset);
    VisCount := 0;
    StartIdx := EnsureRange(FScrollOffset div FRowHeight, 0, Max(0, TotalCount - 1));
    CurY := TopOffset + 2 - (FScrollOffset mod FRowHeight);
    HasCheckedItems := (FSelectionManager.TotalSelectedCount > 0);
    IsCtrlFocused := Focused;

    for I := StartIdx to TotalCount - 1 do
    begin
      if CurY > Height then
        Break;

      if Assigned(FOnGetItem) and (FVirtualItemCount > 0) then
        ItemIdx := I
      else if FSearchFilter <> '' then
        ItemIdx := FFilteredIndices[I]
      else
        ItemIdx := I;

      if not GetItem(ItemIdx, Item) then
      begin
        Inc(CurY, FRowHeight);
        Continue;
      end;

      if VisCount <= High(VisRows) then
      begin
        VisRows[VisCount].Idx := I;
        VisRows[VisCount].ItemIdx := ItemIdx;
        VisRows[VisCount].Title := Item.Title;
        VisRows[VisCount].StatusText := Item.StatusText;
        VisRows[VisCount].StatusTone := Item.StatusTone;
        VisRows[VisCount].StatusShape := Item.StatusShape;
        VisRows[VisCount].SummaryLine1 := Item.SummaryLine1;
        VisRows[VisCount].Tags := Item.Tags;
        VisRows[VisCount].EffectiveActions := GetEffectiveRowActions(Item.Actions);

        if HasCheckedItems then
          VisRows[VisCount].IsSel := FSelectionManager.IsChecked(ItemScopeKey(Item.Id))
        else
          VisRows[VisCount].IsSel := False;
        VisRows[VisCount].IsFoc := (I = FFocusedIndex);

        ComputeRowGeometry(CurY, Item.StatusShape <> ssNone, VisRows[VisCount].EffectiveActions,
          HasScrollbar, DC, VisRows[VisCount].RowRect, VisRows[VisCount].CheckRect,
          VisRows[VisCount].ShapeRect, VisRows[VisCount].TextRect, VisRows[VisCount].ActionsRect,
          VisRows[VisCount].ActionSlotRects);
        Inc(VisCount);
      end;
      Inc(CurY, FRowHeight);
    end;

    if VisCount = 0 then
      Exit;

    // Pass A (GDI): outer background and unselected / unfocused row backgrounds only.
    SelectObject(DC, FHBrRowAlt);
    SelectObject(DC, FHPnBorder);
    for K := 0 to VisCount - 1 do
      if (not VisRows[K].IsSel) and (not (VisRows[K].IsFoc and IsCtrlFocused)) then
        Winapi.Windows.Rectangle(DC, VisRows[K].RowRect.Left, VisRows[K].RowRect.Top,
          VisRows[K].RowRect.Right, VisRows[K].RowRect.Bottom);

    // Pass B (GDI+): highlighted backgrounds, checked boxes and circle status dots.
    IsDark := THbTheme.IsDarkSurface;
    Graphics := TGPGraphics.Create(DC);
    try
      Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
      Graphics.SetPixelOffsetMode(PixelOffsetModeHalf);

      for K := 0 to VisCount - 1 do
      begin
        if VisRows[K].IsSel then
        begin
          BgColor := ColorToARGB(AlphaColorToColor(Tokens.Soft));
          if VisRows[K].IsFoc and IsCtrlFocused then
            BorderColor := ColorToARGB(AlphaColorToColor(Tokens.FocusRing))
          else
            BorderColor := ColorToARGB(AlphaColorToColor(Tokens.Primary));
        end
        else if VisRows[K].IsFoc and IsCtrlFocused then
        begin
          BgColor := ColorToARGB(AlphaColorToColor(Tokens.SurfaceAlt));
          BorderColor := ColorToARGB(AlphaColorToColor(Tokens.FocusRing));
        end
        else
          Continue;

        DrawWebRoundedSurface(Graphics,
          MakeRect(Single(VisRows[K].RowRect.Left), Single(VisRows[K].RowRect.Top),
            Single(VisRows[K].RowRect.Width), Single(VisRows[K].RowRect.Height)),
          6.0, BgColor, BorderColor, 0, IsDark);
      end;

      if HasCheckedItems then
      begin
        for K := 0 to VisCount - 1 do
          if VisRows[K].IsSel then
            DrawWebRoundedSurface(Graphics,
              MakeRect(Single(VisRows[K].CheckRect.Left), Single(VisRows[K].CheckRect.Top),
                Single(VisRows[K].CheckRect.Width), Single(VisRows[K].CheckRect.Height)),
              3.0, ColorToARGB(AlphaColorToColor(Tokens.Primary)),
              ColorToARGB(AlphaColorToColor(Tokens.Primary)), 0, IsDark);
      end;

      Brush := nil;
      try
        for K := 0 to VisCount - 1 do
        begin
          if VisRows[K].StatusShape <> ssCircle then
            Continue;

          ToneColor := AlphaColorToColor(Tokens.InkMuted);
          case VisRows[K].StatusTone of
            btBrand, btChange: ToneColor := AlphaColorToColor(Tokens.Primary);
            btSuccess: ToneColor := AlphaColorToColor(Tokens.Success);
            btWarning: ToneColor := AlphaColorToColor(Tokens.Warning);
            btDanger: ToneColor := AlphaColorToColor(Tokens.Danger);
            btNotice: ToneColor := AlphaColorToColor(Tokens.Notice);
            btUnresolved: ToneColor := AlphaColorToColor(Tokens.Unresolved);
          end;
          if Brush = nil then
            Brush := TGPSolidBrush.Create(ColorToARGB(ToneColor))
          else
            Brush.SetColor(ColorToARGB(ToneColor));
          Graphics.FillEllipse(Brush,
            Single(VisRows[K].ShapeRect.Left), Single(VisRows[K].ShapeRect.Top),
            Single(VisRows[K].ShapeRect.Width), Single(VisRows[K].ShapeRect.Height));
        end;
      finally
        Brush.Free;
      end;
    finally
      Graphics.Free;
    end;

    // Pass C (GDI, after GDI+): unchecked boxes, checkmarks and non-circle status shapes.
    SelectObject(DC, FHBrSurface);
    SelectObject(DC, FHPnBorder);
    for K := 0 to VisCount - 1 do
      if not VisRows[K].IsSel then
        Winapi.Windows.Rectangle(DC, VisRows[K].CheckRect.Left, VisRows[K].CheckRect.Top,
          VisRows[K].CheckRect.Right, VisRows[K].CheckRect.Bottom);

    if HasCheckedItems then
    begin
      SelectObject(DC, FHPnWhite);
      for K := 0 to VisCount - 1 do
      begin
        if VisRows[K].IsSel then
        begin
          var CR := VisRows[K].CheckRect;
          var Pts: array[0..2] of TPoint;
          Pts[0] := Point(CR.Left + MulDiv(CR.Width, 22, 100), CR.Top + MulDiv(CR.Height, 50, 100));
          Pts[1] := Point(CR.Left + MulDiv(CR.Width, 44, 100), CR.Top + MulDiv(CR.Height, 72, 100));
          Pts[2] := Point(CR.Left + MulDiv(CR.Width, 80, 100), CR.Top + MulDiv(CR.Height, 28, 100));
          Polyline(DC, Pts[0], 3);
        end;
      end;
    end;

    var CurTone: Integer := -1;
    for K := 0 to VisCount - 1 do
    begin
      if (VisRows[K].StatusShape <> ssNone) and (VisRows[K].StatusShape <> ssCircle) then
      begin
        if Ord(VisRows[K].StatusTone) <> CurTone then
        begin
          CurTone := Ord(VisRows[K].StatusTone);
          SelectObject(DC, FHBrTone[VisRows[K].StatusTone]);
          SelectObject(DC, FHPnTone[VisRows[K].StatusTone]);
        end;
        var MidX := (VisRows[K].ShapeRect.Left + VisRows[K].ShapeRect.Right) div 2;
        var MidY := (VisRows[K].ShapeRect.Top + VisRows[K].ShapeRect.Bottom) div 2;
        var Rad := Min(VisRows[K].ShapeRect.Right - VisRows[K].ShapeRect.Left,
                       VisRows[K].ShapeRect.Bottom - VisRows[K].ShapeRect.Top) div 2;
        case VisRows[K].StatusShape of
          ssSquare:
            Winapi.Windows.Rectangle(DC, MidX - Rad, MidY - Rad, MidX + Rad, MidY + Rad);
          ssTriangle:
          begin
            var Pts: array[0..2] of TPoint;
            Pts[0] := Point(MidX, MidY - Rad);
            Pts[1] := Point(MidX + Rad, MidY + Rad);
            Pts[2] := Point(MidX - Rad, MidY + Rad);
            Winapi.Windows.Polygon(DC, Pts[0], 3);
          end;
          ssDiamond:
          begin
            var Pts: array[0..3] of TPoint;
            Pts[0] := Point(MidX, MidY - Rad);
            Pts[1] := Point(MidX + Rad, MidY);
            Pts[2] := Point(MidX, MidY + Rad);
            Pts[3] := Point(MidX - Rad, MidY);
            Winapi.Windows.Polygon(DC, Pts[0], 4);
          end;
        end;
      end;
    end;

    // Compute DPI-aware line Y offsets strictly from logical density (never raw physical FRowHeight >= 50)
    var DipRowH := MulDiv(FRowHeight, 96, Max(96, CurrentPPI));
    var TitleYOffset, SummaryYOffset, TagsYOffset: Integer;
    var ShowSummary, ShowTags: Boolean;
    var BoldTm, SmallTm: TTextMetricW;
    SelectObject(DC, FHFontBold);
    GetTextMetricsW(DC, BoldTm);
    SelectObject(DC, FHFontSmall);
    GetTextMetricsW(DC, SmallTm);

    if (FDensity = ldComfort) or (DipRowH >= 60) then
    begin
      ShowSummary := True;
      ShowTags := True;
      TitleYOffset := ScalePixels(5);
      SummaryYOffset := TitleYOffset + BoldTm.tmHeight + ScalePixels(3);
      TagsYOffset := SummaryYOffset + SmallTm.tmHeight + ScalePixels(3);
    end
    else if (FDensity = ldStandard) or (DipRowH >= 34) then
    begin
      ShowSummary := True;
      ShowTags := False;
      var PairH := BoldTm.tmHeight + SmallTm.tmHeight + ScalePixels(1);
      TitleYOffset := Max(ScalePixels(1), (FRowHeight - ScalePixels(4) - PairH) div 2);
      SummaryYOffset := TitleYOffset + BoldTm.tmHeight + ScalePixels(1);
      TagsYOffset := 0;
    end
    else
    begin
      ShowSummary := False;
      ShowTags := False;
      TitleYOffset := Max(0, (FRowHeight - ScalePixels(4) - BoldTm.tmHeight) div 2);
      SummaryYOffset := 0;
      TagsYOffset := 0;
    end;

    // Phase 5 (Batched): Titles + inline Status Badges (DT_END_ELLIPSIS clipped strictly inside TextRect)
    var LastBadgeRaw := '';
    var CachedBadgeStr := '';
    var BadgeGap := ScalePixels(8);
    for K := 0 to VisCount - 1 do
    begin
      var ClipR := VisRows[K].TextRect;
      if ClipR.Right <= ClipR.Left + ScalePixels(4) then
        Continue;
      var TitleY := VisRows[K].TextRect.Top + TitleYOffset;
      var BadgeW := 0;
      StatusStr := '';
      if VisRows[K].StatusText <> '' then
      begin
        if VisRows[K].StatusText = LastBadgeRaw then
          StatusStr := CachedBadgeStr
        else
        begin
          LastBadgeRaw := VisRows[K].StatusText;
          CachedBadgeStr := '[' + LastBadgeRaw + ']';
          StatusStr := CachedBadgeStr;
        end;
        SelectObject(DC, FHFontSmallBold);
        BadgeSz.cx := 0;
        GetTextExtentPoint32W(DC, PWideChar(StatusStr), Length(StatusStr), BadgeSz);
        BadgeW := BadgeSz.cx;
      end;

      var ShowBadge := (BadgeW > 0) and (ClipR.Width > BadgeW + BadgeGap + ScalePixels(36));
      var TitleAvailW: Integer;
      if ShowBadge then
        TitleAvailW := ClipR.Width - BadgeGap - BadgeW
      else
        TitleAvailW := ClipR.Width;

      SelectObject(DC, FHFontBold);
      SetTextColor(DC, ColInk);
      TitleR := Rect(ClipR.Left, TitleY, ClipR.Left + TitleAvailW, TitleY + BoldTm.tmHeight + ScalePixels(2));
      DrawTextW(DC, PWideChar(VisRows[K].Title), Length(VisRows[K].Title), TitleR,
        DT_LEFT or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX);

      if ShowBadge then
      begin
        Sz.cx := 0;
        GetTextExtentPoint32W(DC, PWideChar(VisRows[K].Title), Length(VisRows[K].Title), Sz);
        case VisRows[K].StatusTone of
          btSuccess: StatusColor := ColSuccess;
          btDanger:  StatusColor := ColDanger;
          btWarning: StatusColor := ColWarning;
        else
          StatusColor := ColPrimary;
        end;
        var BadgeX := ClipR.Left + Min(Sz.cx, TitleAvailW) + BadgeGap;
        BadgeR := Rect(BadgeX, TitleY + Max(0, (BoldTm.tmHeight - SmallTm.tmHeight) div 2),
          Min(ClipR.Right, BadgeX + BadgeW + ScalePixels(2)), TitleY + BoldTm.tmHeight + ScalePixels(2));
        if BadgeR.Right > BadgeR.Left then
        begin
          SelectObject(DC, FHFontSmallBold);
          SetTextColor(DC, StatusColor);
          DrawTextW(DC, PWideChar(StatusStr), Length(StatusStr), BadgeR,
            DT_LEFT or DT_SINGLELINE or DT_NOPREFIX);
        end;
      end;
    end;

    // Phase 6: Secondary text (Summary & Tags truncated cleanly inside TextRect)
    if ShowSummary then
    begin
      SelectObject(DC, FHFontSmall);
      for K := 0 to VisCount - 1 do
      begin
        var ClipR := VisRows[K].TextRect;
        if ClipR.Right <= ClipR.Left + ScalePixels(4) then
          Continue;
        if VisRows[K].SummaryLine1 <> '' then
        begin
          SetTextColor(DC, ColInkMuted);
          SumR := Rect(ClipR.Left, VisRows[K].TextRect.Top + SummaryYOffset,
            ClipR.Right, VisRows[K].TextRect.Top + SummaryYOffset + SmallTm.tmHeight + ScalePixels(2));
          DrawTextW(DC, PWideChar(VisRows[K].SummaryLine1), Length(VisRows[K].SummaryLine1), SumR,
            DT_LEFT or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX);
        end;

        if ShowTags and (Length(VisRows[K].Tags) > 0) then
        begin
          TagX := ClipR.Left;
          SetTextColor(DC, ColInfo);
          for TIdx := 0 to High(VisRows[K].Tags) do
          begin
            if TagX > ClipR.Right - ScalePixels(28) then
              Break;
            TagStr := '#' + VisRows[K].Tags[TIdx];
            Sz.cx := 0;
            GetTextExtentPoint32W(DC, PWideChar(TagStr), Length(TagStr), Sz);
            TagR := Rect(TagX, VisRows[K].TextRect.Top + TagsYOffset,
              Min(ClipR.Right, TagX + Sz.cx + ScalePixels(2)),
              VisRows[K].TextRect.Top + TagsYOffset + SmallTm.tmHeight + ScalePixels(2));
            DrawTextW(DC, PWideChar(TagStr), Length(TagStr), TagR,
              DT_LEFT or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX);
            Inc(TagX, Sz.cx + ScalePixels(10));
          end;
        end;
      end;
    end;

    // Phase 7: Actions aligned strictly to ComputeRowGeometry slots + custom slot callback
    for K := 0 to VisCount - 1 do
    begin
      if Length(VisRows[K].EffectiveActions) > 0 then
      begin
        SelectObject(DC, FHFontSmallBold);
        for ActIdx := 0 to High(VisRows[K].EffectiveActions) do
        begin
          case VisRows[K].EffectiveActions[ActIdx].Tone of
            btDanger:  SetTextColor(DC, ColDanger);
            btSuccess: SetTextColor(DC, ColSuccess);
            btWarning: SetTextColor(DC, ColWarning);
          else
            SetTextColor(DC, ColPrimary);
          end;
          ActCaption := VisRows[K].EffectiveActions[ActIdx].Caption;
          SlotR := VisRows[K].ActionSlotRects[ActIdx];
          DrawTextW(DC, PWideChar(ActCaption), Length(ActCaption), SlotR,
            DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX);
        end;
      end;

      if Assigned(FOnDrawRowSlot) then
      begin
        GetItem(VisRows[K].ItemIdx, Item);
        FOnDrawRowSlot(Self, Item, VisRows[K].ItemIdx, VisRows[K].RowRect,
          VisRows[K].IsSel, VisRows[K].IsFoc and IsCtrlFocused);
      end;
    end;

    // Phase 8: Self-drawn 6px slim rounded translucent scrollbar (auto-hidden when content fits)
    if HasScrollbar and (ThumbR.Width > 0) and (ThumbR.Height > 0) then
    begin
      BaseRGB := ColorToRGB(AlphaColorToColor(Tokens.InkMuted));
      if FScrollDragging then
        ThumbAlpha := 172
      else if FScrollHovered then
        ThumbAlpha := 124
      else
        ThumbAlpha := 68;
      Graphics := TGPGraphics.Create(DC);
      ThumbBrush := nil;
      ThumbPath := nil;
      try
        Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
        Graphics.SetPixelOffsetMode(PixelOffsetModeHalf);
        ThumbPath := HbCreateRoundRectPath(
          MakeRect(Single(ThumbR.Left), Single(ThumbR.Top),
            Single(ThumbR.Width), Single(ThumbR.Height)),
          Single(ThumbR.Width) * 0.5);
        ThumbBrush := TGPSolidBrush.Create(
          MakeColor(ThumbAlpha, GetRValue(BaseRGB), GetGValue(BaseRGB), GetBValue(BaseRGB)));
        Graphics.FillPath(ThumbBrush, ThumbPath);
      finally
        ThumbPath.Free;
        ThumbBrush.Free;
        Graphics.Free;
      end;
    end;
  finally
    SelectObject(DC, OldFont);
    SelectObject(DC, OldBr);
    SelectObject(DC, OldPn);
  end;
end;

procedure THbVirtualList.SaveStateToManager(AManager: THbDisplayStateManager; const AListId: string);
var
  Prefix: string;
begin
  if AManager = nil then Exit;
  Prefix := AListId;
  if Prefix = '' then Prefix := 'VirtualList';
  AManager.RegisterField(THbStateFieldDef.Create(Prefix + '_scroll_row', ftInteger, '0'));
  AManager.SetValue('list', Prefix, Prefix + '_scroll_row', IntToStr(FScrollOffset));
  AManager.RegisterField(THbStateFieldDef.Create(Prefix + '_density', ftInteger, '2'));
  AManager.SetValue('list', Prefix, Prefix + '_density', IntToStr(Ord(FDensity)));
end;

procedure THbVirtualList.LoadStateFromManager(AManager: THbDisplayStateManager; const AListId: string);
var
  Prefix, ValStr: string;
  DVal: Integer;
begin
  if AManager = nil then Exit;
  Prefix := AListId;
  if Prefix = '' then Prefix := 'VirtualList';
  if AManager.GetValue('list', Prefix, Prefix + '_scroll_row', ValStr) then
    ScrollTo(StrToIntDef(ValStr, 0));
  if AManager.GetValue('list', Prefix, Prefix + '_density', ValStr) then
  begin
    DVal := StrToIntDef(ValStr, 2);
    if (DVal >= Ord(Low(THbListDensity))) and (DVal <= Ord(High(THbListDensity))) then
      SetDensity(THbListDensity(DVal));
  end;
end;

function THbVirtualList.CreateSelectionProvider: TObject;
begin
  Result := THbSelectionAutomationProvider.Create(Self, 'VirtualList', True, False);
end;

end.
