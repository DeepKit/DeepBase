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
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.VirtualList.Painter;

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
    FGdiCache: THbVirtualListGdiCache;

    procedure EnsureGdiResources;
    procedure ReleaseGdiResources;
    procedure InvokeDrawRowSlot(AItemIdx: Integer; const ARowRect: TRect;
      AIsSel, AIsFoc: Boolean);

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

  FGdiCache.Init;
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

procedure THbVirtualList.EnsureGdiResources; begin FGdiCache.Ensure(CurrentPPI); end;

procedure THbVirtualList.ReleaseGdiResources; begin FGdiCache.Release; end;

procedure THbVirtualList.InvokeDrawRowSlot(AItemIdx: Integer; const ARowRect: TRect;
  AIsSel, AIsFoc: Boolean);
var
  Item: THbVirtualListItem;
begin
  if Assigned(FOnDrawRowSlot) then
  begin
    GetItem(AItemIdx, Item);
    FOnDrawRowSlot(Self, Item, AItemIdx, ARowRect, AIsSel, AIsFoc);
  end;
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
var TopOffset, VisH, MaxOffset, LPadX: Integer;
begin
  inherited UpdateDpiMetrics(ANewPPI);
  RecalculateRowHeight;
  if Assigned(FPnlBatchBar) then
    FPnlBatchBar.Height := Max(ScalePixels(36), THbTheme.GetScaledPixels(38, CurrentPPI));
  if Assigned(FLblBatchStats) then
  begin
    FLblBatchStats.Font.Name := THbTheme.Tokens.FontFamily;
    FLblBatchStats.Font.Height := -MulDiv(9, Max(96, CurrentPPI), 72);
    LPadX := ScalePixels(8);
    FLblBatchStats.Margins.SetBounds(LPadX, 0, LPadX, 0);
  end;
  if Assigned(FBtnSelectAll) then
  begin
    FBtnSelectAll.Width := ScalePixels(68);
    FBtnSelectAll.Height := ScalePixels(26);
    FBtnSelectAll.Top := ScalePixels(5);
  end;
  RebuildBatchBarButtons;
  if FPnlBatchBar.Visible then TopOffset := FPnlBatchBar.Height else TopOffset := 0;
  VisH := Max(1, Height - TopOffset);
  MaxOffset := Max(0, GetFilteredCount * FRowHeight - VisH);
  FScrollOffset := EnsureRange(FScrollOffset, 0, MaxOffset);
  UpdateScrollBars;
  ReleaseGdiResources;
  Invalidate;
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
function THbVirtualList.ItemScopeKey(const AItemId: string): THbScopeKey; begin Result := HbVirtualListItemScopeKey(AItemId); end;

procedure THbVirtualList.SyncSelectionManagerContext;
var LoadedCount: Integer;
begin
  if Assigned(FOnGetItem) and (FVirtualItemCount > 0) then LoadedCount := FVirtualItemCount
  else LoadedCount := FItems.Count;
  HbVirtualListSyncSelectionContext(FSelectionManager, GetFilteredCount, LoadedCount,
    Assigned(FOnGetItem) and (FVirtualItemCount > 0), FSearchFilter <> '',
    FFilteredIndices, GetItem);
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
  Result := HbVirtualListItemMatchesFilter(AItem, FSearchFilterLower);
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

function THbVirtualList.GetInReplaceTransaction: Boolean; begin Result := FReplaceDepth > 0; end;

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
begin
  HbVirtualListValidateStaging(AStaging);
end;

/// <summary>
/// 提交批量替换。所有可能失败的步骤（校验、锚点读取、迁移计算）都在改动正式状态之前完成；
/// 之后的 Clear/AddRange 只搬已经算好的数据。因此任何异常都留在旧列表与旧交互状态上。
/// </summary>
procedure THbVirtualList.CommitReplaceItems(const AStaging: TList<THbVirtualListItem>);
var
  LPlan: THbVirtualListReplacePlan;
  K: THbScopeKey;
  TopOffset: Integer;
begin
  ValidateReplaceStaging(AStaging);
  if Assigned(FOnGetItem) or (FVirtualItemCount > 0) then
    raise EHbVirtualListReplaceException.Create(
      'THbVirtualList: a virtual callback data source was attached during the replacement ' +
      'transaction. Bulk replacement cannot be committed against a virtual data source.');

  if FPnlBatchBar.Visible then TopOffset := FPnlBatchBar.Height else TopOffset := 0;
  HbVirtualListComputeReplacePlan(AStaging, FItems, LowerCase(Trim(FSearchFilter)),
    FFocusedIndex, FScrollOffset, FRowHeight, Height, TopOffset, FSelectionManager, LPlan);

  FItems.Clear;
  FItems.Capacity := Length(LPlan.NewItems);
  FItems.AddRange(LPlan.NewItems);
  FFilteredIndices.Clear;
  FFilteredIndices.AddRange(LPlan.NewFiltered);
  for K in LPlan.RemovedKeys do
    FSelectionManager.SetChecked(K, False);
  FSelectedIndices.Clear;
  FSelectedIndices.AddRange(LPlan.NewSelectedIndices);
  ApplyCommittedFocus(LPlan.NewFocusIndex, LPlan.FocusId);
  FScrollOffset := LPlan.NewScrollOffset;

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
begin
  Result := HbVirtualListGetScrollbarGeometry(Width, Height, GetViewportTopOffset,
    GetFilteredCount, FRowHeight, FScrollOffset, CurrentPPI, ATrackRect, AThumbRect, AMaxOffset);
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
begin
  Result := HbVirtualListResolveEffectiveActions(AItemActions, FDefaultItemActions);
end;

function THbVirtualList.GetRowTextAndActionRects(AVisibleRowIndex: Integer;
  out ATextRect, AActionsRect: TRect): Boolean;
var LHwnd: HWND;
begin
  if HandleAllocated then LHwnd := Handle else LHwnd := 0;
  Result := HbVirtualListGetRowTextAndActionRects(AVisibleRowIndex, Width, Height,
    GetViewportTopOffset, FRowHeight, FScrollOffset, GetFilteredCount, CurrentPPI,
    Assigned(FOnGetItem) and (FVirtualItemCount > 0), FSearchFilter <> '',
    FFilteredIndices, LHwnd, FGdiCache, GetItem, GetEffectiveRowActions, ATextRect, AActionsRect);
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

procedure THbVirtualList.Resize; begin inherited; RecalculateRowHeight; UpdateScrollBars; Invalidate; end;

procedure THbVirtualList.CreateWnd; begin inherited; RecalculateRowHeight; UpdateScrollBars; end;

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
  Item.Id := AId; Item.GroupKey := AGroupKey; Item.GroupTitle := AGroupTitle;
  Item.Title := ATitle; Item.SummaryLine1 := ASummary1; Item.SummaryLine2 := ASummary2;
  Item.StatusTone := ATone; Item.StatusShape := AShape; Item.StatusText := AStatusText;
  Item.Tags := Copy(ATags);
  Item.TimestampStr := FormatDateTime('hh:nn:ss', Now);
  Item.IsSelected := False;

  AppendItem(Item);
end;

procedure THbVirtualList.BeginUpdate; begin Inc(FUpdateCount); end;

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
  FItems.Clear; FFilteredIndices.Clear; FSelectedIndices.Clear;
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
  MaxOffset, Travel, HoverRow: Integer;
  TrackR, ThumbR: TRect;
  NewScrollHovered: Boolean;
begin
  inherited;
  if FScrollDragging then
  begin
    if not (ssLeft in Shift) then begin CancelScrollbarDrag; Exit; end;
    if GetScrollbarGeometry(TrackR, ThumbR, MaxOffset) and (MaxOffset > 0) then
    begin
      Travel := TrackR.Height - ThumbR.Height;
      if Travel > 0 then
        ScrollTo(FScrollDragStartOffset + MulDiv(Y - FScrollDragStartY, MaxOffset, Travel));
    end
    else CancelScrollbarDrag;
    Exit;
  end;
  if HbVirtualListComputeMouseMove(X, Y, Width, Height, GetViewportTopOffset, FRowHeight,
    FScrollOffset, GetFilteredCount, CurrentPPI, NewScrollHovered, HoverRow) then
  begin
    if NewScrollHovered <> FScrollHovered then begin FScrollHovered := NewScrollHovered; Invalidate; end;
    if FHoveredRowIndex <> HoverRow then
    begin
      FHoveredRowIndex := HoverRow;
      CancelSummaryHover;
      FSummaryHoverAnimId := THbAnimationScheduler.Instance.Subscribe(OnSummaryHoverTick, 400.0);
    end;
  end
  else
  begin
    if NewScrollHovered <> FScrollHovered then begin FScrollHovered := NewScrollHovered; Invalidate; end;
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
  LRes: THbVirtualListMouseDownResult;
  LHwnd: HWND;
begin
  inherited;
  if CanFocus and Showing then
    SetFocus;
  if Button <> mbLeft then
    Exit;
  if HandleAllocated then LHwnd := Handle else LHwnd := 0;
  LRes := HbVirtualListHitTestMouseDown(X, Y, Width, Height, GetViewportTopOffset,
    FRowHeight, FScrollOffset, GetFilteredCount, CurrentPPI,
    Assigned(FOnGetItem) and (FVirtualItemCount > 0), FSearchFilter <> '',
    FFilteredIndices, LHwnd, FGdiCache, GetItem, GetEffectiveRowActions);
  case LRes.Kind of
    vmaStartDrag:
      begin
        FScrollDragging := True;
        FScrollDragStartY := Y;
        FScrollDragStartOffset := FScrollOffset;
        FScrollHovered := True;
        MouseCapture := True;
        Invalidate;
      end;
    vmaScrollTo:
      ScrollTo(LRes.ScrollTarget);
    vmaItemAction:
      begin
        SetFocusedIndex(LRes.ClickedRow);
        if Assigned(FOnItemAction) then
          FOnItemAction(Self, LRes.ItemId, LRes.ActionKey);
      end;
    vmaSelectRow:
      begin
        SetFocusedIndex(LRes.ClickedRow);
        SelectItem(LRes.ActualIdx, (ssShift in Shift) or (ssCtrl in Shift));
      end;
  end;
end;

procedure THbVirtualList.KeyDown(var Key: Word; Shift: TShiftState);
var TotalCount, VisRows, NewFocus: Integer; Item: THbVirtualListItem;
begin
  inherited;
  TotalCount := GetFilteredCount;
  VisRows := Max(1, (Height - IfThen(FPnlBatchBar.Visible, FPnlBatchBar.Height, 0)) div FRowHeight);
  case HbVirtualListResolveKeyNav(Key, TotalCount, VisRows, FFocusedIndex,
    FSelectionManager.TotalSelectedCount, NewFocus) of
    vkaFocus: begin SetFocusedIndex(NewFocus); EnsureIndexVisible(FFocusedIndex); Key := 0; end;
    vkaToggleSelect: begin SelectItem(FFocusedIndex, True); Key := 0; end;
    vkaActivate:
      if GetItem(FFocusedIndex, Item) then
      begin
        if (Length(Item.Actions) > 0) and Assigned(FOnItemAction) then
          FOnItemAction(Self, Item.Id, Item.Actions[0].ActionKey)
        else if (FDefaultItemActions.Count > 0) and Assigned(FOnItemAction) then
          FOnItemAction(Self, Item.Id, FDefaultItemActions[0].ActionKey);
        Key := 0;
      end;
    vkaDeselectAll: begin DeselectAll; Key := 0; end;
  end;
end;

procedure THbVirtualList.DrawStatusShape(ACanvas: TCanvas; AShape: THbStatusShape;
  ATone: THbBadgeTone; const ARect: TRect);
begin
  DrawStatusShapeDC(ACanvas.Handle, AShape, ATone, ARect);
end;

procedure THbVirtualList.DrawStatusShapeDC(DC: HDC; AShape: THbStatusShape;
  ATone: THbBadgeTone; const ARect: TRect);
begin
  HbVirtualListDrawStatusShapeDC(DC, CurrentPPI, FGdiCache, AShape, ATone, ARect);
end;

procedure THbVirtualList.Paint;
var LIn: THbVirtualListPaintInput; NewCol: TColor;
begin
  inherited;
  EnsureGdiResources;
  if Assigned(FPnlBatchBar) then
  begin
    NewCol := AlphaColorToColor(THbTheme.Tokens.SurfaceAlt);
    if FPnlBatchBar.ParentBackground then FPnlBatchBar.ParentBackground := False;
    if FPnlBatchBar.Color <> NewCol then FPnlBatchBar.Color := NewCol;
  end;
  if Assigned(FLblBatchStats) then
  begin
    NewCol := AlphaColorToColor(THbTheme.Tokens.Ink);
    if FLblBatchStats.Font.Color <> NewCol then FLblBatchStats.Font.Color := NewCol;
    FLblBatchStats.Transparent := True;
  end;
  LIn := Default(THbVirtualListPaintInput);
  LIn.DC := Canvas.Handle;
  if HandleAllocated then LIn.Handle := Handle else LIn.Handle := 0;
  LIn.CtrlWidth := Width; LIn.CtrlHeight := Height;
  if FPnlBatchBar.Visible then LIn.TopOffset := FPnlBatchBar.Height else LIn.TopOffset := 0;
  LIn.RowHeight := FRowHeight; LIn.ScrollOffset := FScrollOffset;
  LIn.TotalCount := GetFilteredCount; LIn.FocusedIndex := FFocusedIndex;
  LIn.Ppi := CurrentPPI; LIn.Density := FDensity;
  LIn.IsVirtual := Assigned(FOnGetItem) and (FVirtualItemCount > 0);
  LIn.HasFilter := FSearchFilter <> ''; LIn.FilteredIndices := FFilteredIndices;
  LIn.SelectionManager := FSelectionManager; LIn.IsCtrlFocused := Focused;
  LIn.ScrollDragging := FScrollDragging; LIn.ScrollHovered := FScrollHovered;
  LIn.DataState := FDataState; LIn.OnGetItem := GetItem;
  LIn.OnGetActions := GetEffectiveRowActions; LIn.OnDrawRowSlot := InvokeDrawRowSlot;
  HbVirtualListBuildAndPaint(LIn, FGdiCache, FEmptyTitleRect, FEmptyHintRect, FEmptyActionRect);
end;

procedure THbVirtualList.SaveStateToManager(AManager: THbDisplayStateManager; const AListId: string);
begin
  HbVirtualListSaveState(AManager, AListId, FScrollOffset, FDensity);
end;

procedure THbVirtualList.LoadStateFromManager(AManager: THbDisplayStateManager; const AListId: string);
var
  HasScroll, HasDensity: Boolean;
  LoadedScroll: Integer;
  LoadedDensity: THbListDensity;
begin
  HbVirtualListLoadState(AManager, AListId, HasScroll, LoadedScroll, HasDensity, LoadedDensity);
  if HasScroll then
    ScrollTo(LoadedScroll);
  if HasDensity then
    SetDensity(LoadedDensity);
end;

function THbVirtualList.CreateSelectionProvider: TObject;
begin
  Result := THbSelectionAutomationProvider.Create(Self, 'VirtualList', True, False);
end;

end.
