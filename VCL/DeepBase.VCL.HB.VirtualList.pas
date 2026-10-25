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
    FRowHeight: Integer;
    FHeaderHeight: Integer;
    FScrollOffset: Integer;
    FVirtualItemCount: Integer;
    FDensity: THbListDensity;
    FFocusedIndex: Integer;
    FUpdateCount: Integer;

    // Selection & DataState Integration
    FSelectionManager: THbSelectionManager;
    FOwnsSelectionManager: Boolean;
    FDataState: THbDataState;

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
    FSearchDebounceTimer: TTimer;
    FSummaryHoverTimer: TTimer;
    FHoveredRowIndex: Integer;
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
    // 主题色到 GDI COLORREF 的换算结果。它与字体/画刷同寿，只在令牌修订号或 DPI 变化时
    // 重算；每帧现算会让 28 行路径的绘制时间多出一份与绘制无关的整数运算开销。
    FGdiInk: COLORREF;
    FGdiInkMuted: COLORREF;
    FGdiPrimary: COLORREF;
    FGdiSuccess: COLORREF;
    FGdiDanger: COLORREF;
    FGdiWarning: COLORREF;
    FGdiInfo: COLORREF;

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

    procedure OnSearchDebounceTimer(Sender: TObject);
    procedure OnSummaryHoverTimer(Sender: TObject);
    procedure OnBatchButtonClick(Sender: TObject);
    procedure OnSelectAllClick(Sender: TObject);
    procedure UpdateScrollBars;
    procedure EnsureIndexVisible(AIndex: Integer);
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure CreateWnd; override;
    procedure CreateParams(var Params: TCreateParams); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure WMVScroll(var Message: TWMVScroll); message WM_VSCROLL;
    procedure CMMouseWheel(var Message: TCMMouseWheel); message CM_MOUSEWHEEL;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
    procedure DrawStatusShape(ACanvas: TCanvas; AShape: THbStatusShape; ATone: THbBadgeTone;
      const ARect: TRect);
    procedure DrawStatusShapeDC(DC: HDC; AShape: THbStatusShape; ATone: THbBadgeTone;
      const ARect: TRect);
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

    property Items: TList<THbVirtualListItem> read FItems;
    property SearchFilter: string read FSearchFilter write SetSearchFilter;
    property SelectedIndices: TList<Integer> read FSelectedIndices;
    property FilteredCount: Integer read GetFilteredCount;
    property FocusedIndex: Integer read FFocusedIndex write SetFocusedIndex;
    property ScrollOffset: Integer read FScrollOffset;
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

{ THbVirtualList }

constructor THbVirtualList.Create(AOwner: TComponent);
var
  T: THbBadgeTone;
begin
  inherited Create(AOwner);
  Width := 750;
  Height := 520;
  FDensity := ldComfort;
  FRowHeight := 72;
  FHeaderHeight := 32;
  FScrollOffset := 0;
  FSearchFilter := '';
  FFocusedIndex := -1;
  FHoveredRowIndex := -1;

  FItems := TList<THbVirtualListItem>.Create;
  FFilteredIndices := TList<Integer>.Create;
  FSelectedIndices := TList<Integer>.Create;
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

  FLblBatchStats := TLabel.Create(FPnlBatchBar);
  FLblBatchStats.Align := alLeft;
  FLblBatchStats.Caption := '  已选中 0 项:';
  FLblBatchStats.Font.Style := [fsBold];
  FLblBatchStats.Parent := FPnlBatchBar;

  FBtnSelectAll := THbButton.Create(FPnlBatchBar);
  FBtnSelectAll.Align := alRight;
  FBtnSelectAll.Width := 90;
  FBtnSelectAll.Caption := '全选/反选';
  FBtnSelectAll.Kind := bkSoft;
  FBtnSelectAll.OnClick := OnSelectAllClick;
  FBtnSelectAll.Parent := FPnlBatchBar;

  RebuildBatchBarButtons;

  FSearchDebounceTimer := TTimer.Create(Self);
  FSearchDebounceTimer.Interval := 100;
  FSearchDebounceTimer.Enabled := False;
  FSearchDebounceTimer.OnTimer := OnSearchDebounceTimer;

  FSummaryHoverTimer := TTimer.Create(Self);
  FSummaryHoverTimer.Interval := 400; // 400ms default summary popup delay (US-03)
  FSummaryHoverTimer.Enabled := False;
  FSummaryHoverTimer.OnTimer := OnSummaryHoverTimer;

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
  FreeAndNil(FSummaryHoverTimer);
  FreeAndNil(FSearchDebounceTimer);
  FBatchActionButtons.Free;
  FDefaultItemActions.Free;
  FBatchActions.Free;
  FSelectedIndices.Free;
  FFilteredIndices.Free;
  FItems.Free;

  if FOwnsSelectionManager then
    FreeAndNil(FSelectionManager);

  inherited;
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

  // 绘制阶段只读取这里的结果，避免每帧重复做 ARGB→COLORREF 转换。
  FGdiInk := ColorToRGB(AlphaColorToColor(Tokens.Ink));
  FGdiInkMuted := ColorToRGB(AlphaColorToColor(Tokens.InkMuted));
  FGdiPrimary := ColorToRGB(AlphaColorToColor(Tokens.Primary));
  FGdiSuccess := ColorToRGB(AlphaColorToColor(Tokens.Success));
  FGdiDanger := ColorToRGB(AlphaColorToColor(Tokens.Danger));
  FGdiWarning := ColorToRGB(AlphaColorToColor(Tokens.Warning));
  FGdiInfo := ColorToRGB(AlphaColorToColor(Tokens.Info));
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

  for I := 0 to FBatchActions.Count - 1 do
  begin
    Act := FBatchActions[I];
    Btn := THbButton.Create(FPnlBatchBar);
    Btn.Align := alLeft;
    Btn.Width := 110;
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
  Item: THbVirtualListItem;
  Q: string;
begin
  FFilteredIndices.Clear;
  Q := LowerCase(Trim(FSearchFilter));
  for I := 0 to FItems.Count - 1 do
  begin
    Item := FItems[I];
    if (Q = '') or (Pos(Q, LowerCase(Item.Title + ' ' + Item.SummaryLine1 + ' ' + Item.GroupTitle)) > 0) then
      FFilteredIndices.Add(I);
  end;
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
    if Assigned(FSearchDebounceTimer) then
      FSearchDebounceTimer.Enabled := False;
    RebuildFilteredIndices;
    UpdateScrollBars;
    UpdateBatchBar;
    Invalidate;
  end;
end;

procedure THbVirtualList.OnSearchDebounceTimer(Sender: TObject);
begin
  FSearchDebounceTimer.Enabled := False;
  RebuildFilteredIndices;
  UpdateScrollBars;
  UpdateBatchBar;
  Invalidate;
end;

procedure THbVirtualList.OnSummaryHoverTimer(Sender: TObject);
var
  Item: THbVirtualListItem;
  PopupText: string;
begin
  FSummaryHoverTimer.Enabled := False;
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
  Tokens: THbTokens;
begin
  TotalSel := FSelectionManager.TotalSelectedCount;
  HiddenSel := FSelectionManager.HiddenSelectedCount;
  Tokens := THbTheme.Tokens;

  if Assigned(FPnlBatchBar) then
  begin
    FPnlBatchBar.Visible := (TotalSel > 0);
    FPnlBatchBar.Color := TColor(Tokens.SurfaceAlt and $00FFFFFF);
    FPnlBatchBar.ParentBackground := False;
    if Assigned(FLblBatchStats) then
    begin
      if HiddenSel > 0 then
        FLblBatchStats.Caption := Format('  已选中 %d 项 (隐藏 %d 项):', [TotalSel, HiddenSel])
      else
        FLblBatchStats.Caption := Format('  已选中 %d 项:', [TotalSel]);
      FLblBatchStats.Font.Color := TColor(Tokens.Ink and $00FFFFFF);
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

procedure THbVirtualList.UpdateScrollBars;
var
  SI: TScrollInfo;
  TopOffset, VisH, TotalCount: Integer;
begin
  if not HandleAllocated then
    Exit;
  if FPnlBatchBar.Visible then
    TopOffset := FPnlBatchBar.Height
  else
    TopOffset := 0;
  VisH := Max(1, Height - TopOffset);
  TotalCount := GetFilteredCount;

  SI := Default(TScrollInfo);
  SI.cbSize := SizeOf(SI);
  SI.fMask := SIF_RANGE or SIF_PAGE or SIF_POS;
  SI.nMin := 0;
  SI.nMax := Max(0, TotalCount * FRowHeight - 1);
  SI.nPage := VisH;
  SI.nPos := FScrollOffset;
  SetScrollInfo(Handle, SB_VERT, SI, False);
end;

procedure THbVirtualList.ScrollTo(AOffset: Integer);
var
  TopOffset, MaxOffset, TotalCount: Integer;
begin
  if FPnlBatchBar.Visible then
    TopOffset := FPnlBatchBar.Height
  else
    TopOffset := 0;
  TotalCount := GetFilteredCount;
  MaxOffset := Max(0, TotalCount * FRowHeight - (Height - TopOffset));
  FScrollOffset := EnsureRange(AOffset, 0, MaxOffset);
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
  Params.Style := Params.Style or WS_VSCROLL;
end;

procedure THbVirtualList.WMVScroll(var Message: TWMVScroll);
var
  TopOffset, PageH, TotalCount: Integer;
begin
  if FPnlBatchBar.Visible then
    TopOffset := FPnlBatchBar.Height
  else
    TopOffset := 0;
  PageH := Max(FRowHeight, Height - TopOffset);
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
  FSummaryHoverTimer.Enabled := False;
  FHoveredRowIndex := -1;
end;

procedure THbVirtualList.AddItem(const AId, AGroupKey, AGroupTitle, ATitle, ASummary1, ASummary2: string;
  ATone: THbBadgeTone; const AStatusText: string; const ATags: TArray<string>;
  AShape: THbStatusShape);
var
  Item: THbVirtualListItem;
  NewIdx: Integer;
  Q: string;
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

  NewIdx := FItems.Add(Item);

  // Incremental filter insertion
  Q := LowerCase(Trim(FSearchFilter));
  if (Q = '') or (Pos(Q, LowerCase(Item.Title + ' ' + Item.SummaryLine1 + ' ' + Item.GroupTitle)) > 0) then
    FFilteredIndices.Add(NewIdx);

  if FUpdateCount = 0 then
  begin
    SyncSelectionManagerContext;
    UpdateScrollBars;
    Invalidate;
  end;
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
      UpdateScrollBars;
      Invalidate;
    end;
  end;
end;

procedure THbVirtualList.ClearItems;
begin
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

procedure THbVirtualList.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  TopOffset, ClickedIdx, TotalCount: Integer;
begin
  inherited;
  if FPnlBatchBar.Visible then
    TopOffset := FPnlBatchBar.Height
  else
    TopOffset := 0;

  if Y < TopOffset then
  begin
    FSummaryHoverTimer.Enabled := False;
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
      FSummaryHoverTimer.Enabled := False;
      FSummaryHoverTimer.Interval := 400; // 400ms delay
      FSummaryHoverTimer.Enabled := True;
    end;
  end
  else
  begin
    FSummaryHoverTimer.Enabled := False;
    FHoveredRowIndex := -1;
  end;
end;

procedure THbVirtualList.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  TopOffset, ClickedIdx, ActualIdx, TotalCount: Integer;
  Item: THbVirtualListItem;
  ActionWidth, ActionIdx: Integer;
  ActionList: TList<THbVirtualListAction>;
begin
  inherited;
  SetFocus; // Gain keyboard focus

  if Button <> mbLeft then
    Exit;

  if FPnlBatchBar.Visible then
    TopOffset := FPnlBatchBar.Height
  else
    TopOffset := 0;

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
      // Check configurable row actions in trailer slot
      ActionList := FDefaultItemActions;
      if Length(Item.Actions) > 0 then
      begin
        // Custom per-item actions
        ActionWidth := Length(Item.Actions) * 75;
        if X > Width - ActionWidth - 16 then
        begin
          ActionIdx := (X - (Width - ActionWidth - 16)) div 75;
          if (ActionIdx >= 0) and (ActionIdx < Length(Item.Actions)) then
          begin
            if Assigned(FOnItemAction) then
              FOnItemAction(Self, Item.Id, Item.Actions[ActionIdx].ActionKey);
            Exit;
          end;
        end;
      end
      else if ActionList.Count > 0 then
      begin
        ActionWidth := ActionList.Count * 75;
        if X > Width - ActionWidth - 16 then
        begin
          ActionIdx := (X - (Width - ActionWidth - 16)) div 75;
          if (ActionIdx >= 0) and (ActionIdx < ActionList.Count) then
          begin
            if Assigned(FOnItemAction) then
              FOnItemAction(Self, Item.Id, ActionList[ActionIdx].ActionKey);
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
begin
  if AShape = ssNone then
    Exit;

  if FHFontNorm = 0 then
    EnsureGdiResources;
  SelectObject(DC, FHBrTone[ATone]);
  SelectObject(DC, FHPnTone[ATone]);

  MidX := (ARect.Left + ARect.Right) div 2;
  MidY := (ARect.Top + ARect.Bottom) div 2;
  R := Min(ARect.Width, ARect.Height) div 2;

  case AShape of
    ssCircle:
      Winapi.Windows.Ellipse(DC, MidX - R, MidY - R, MidX + R, MidY + R);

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
    StatusTone: THbBadgeTone;
    StatusShape: THbStatusShape;
    IsSel: Boolean;
    IsFoc: Boolean;
    // 整行数据随槽位一起保存，避免逐字段复制字符串带来的引用计数与分配开销
    RowSlot: THbVirtualListItem;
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
  RowRect, CheckRect, ShapeRect: TRect;
  HasCheckedItems, IsCtrlFocused: Boolean;
  TagX, TIdx, ActIdx, ActX: Integer;
  StatusColor: COLORREF;
  ActionList: TList<THbVirtualListAction>;
  ColInk, ColPrimary, ColSuccess, ColDanger, ColWarning, ColInfo, ColInkMuted: COLORREF;
  StatusStr, TagStr, ActCaption: string;
  Sz: TSize;
  VisRows: array[0..63] of THbVisRow;
begin
  inherited;
  Tokens := THbTheme.Tokens;
  DC := Canvas.Handle;
  EnsureGdiResources;

  ColInk := FGdiInk;
  ColInkMuted := FGdiInkMuted;
  ColPrimary := FGdiPrimary;
  ColSuccess := FGdiSuccess;
  ColDanger := FGdiDanger;
  ColWarning := FGdiWarning;
  ColInfo := FGdiInfo;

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
      // US-07 structured empty state presentation
      SelectObject(DC, FHFontBold);
      SetTextColor(DC, ColInk);
      ExtTextOutW(DC, 24, TopOffset + 30, 0, nil, PWideChar(FDataState.Title), Length(FDataState.Title), nil);

      SelectObject(DC, FHFontNorm);
      SetTextColor(DC, ColInkMuted);
      ExtTextOutW(DC, 24, TopOffset + 54, 0, nil, PWideChar(FDataState.Hint), Length(FDataState.Hint), nil);

      if FDataState.ActionCaption <> '' then
      begin
        ActCaption := '[' + FDataState.ActionCaption + ']';
        SetTextColor(DC, ColPrimary);
        ExtTextOutW(DC, 24, TopOffset + 76, 0, nil, PWideChar(ActCaption), Length(ActCaption), nil);
      end;
      Exit;
    end;

    // Phase 1: Collect visible rows in a single fast traversal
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
        // 行内容原地搬运（GetItem 每次给出新记录，直接整体赋值不额外复制字符串）
        VisRows[VisCount].RowSlot := Item;

        if HasCheckedItems then
          VisRows[VisCount].IsSel := FSelectionManager.IsChecked(ItemScopeKey(Item.Id))
        else
          VisRows[VisCount].IsSel := False;
        VisRows[VisCount].IsFoc := (I = FFocusedIndex);
        RowRect := Rect(6, CurY, Width - 6, CurY + FRowHeight - 2);
        VisRows[VisCount].RowRect := RowRect;
        CheckRect := Rect(RowRect.Left + 8, RowRect.Top + (FRowHeight - 14) div 2,
                          RowRect.Left + 22, RowRect.Top + (FRowHeight - 14) div 2 + 14);
        VisRows[VisCount].CheckRect := CheckRect;
        if Item.StatusShape <> ssNone then
        begin
          ShapeRect := Rect(CheckRect.Right + 8, RowRect.Top + (FRowHeight - 10) div 2,
                            CheckRect.Right + 18, RowRect.Top + (FRowHeight - 10) div 2 + 10);
          VisRows[VisCount].ShapeRect := ShapeRect;
          VisRows[VisCount].TextRect := Rect(ShapeRect.Right + 8, RowRect.Top + 4, RowRect.Right - 160, RowRect.Bottom - 4);
        end
        else
        begin
          VisRows[VisCount].ShapeRect := Rect(0, 0, 0, 0);
          VisRows[VisCount].TextRect := Rect(CheckRect.Right + 8, RowRect.Top + 4, RowRect.Right - 160, RowRect.Bottom - 4);
        end;
        Inc(VisCount);
      end;
      Inc(CurY, FRowHeight);
    end;

    if VisCount = 0 then
      Exit;

    // Phase 2 (Batched): Row backgrounds
    SelectObject(DC, FHBrRowAlt);
    SelectObject(DC, FHPnBorder);
    for K := 0 to VisCount - 1 do
    begin
      if (not VisRows[K].IsSel) and (not (VisRows[K].IsFoc and IsCtrlFocused)) then
        Winapi.Windows.Rectangle(DC, VisRows[K].RowRect.Left, VisRows[K].RowRect.Top,
          VisRows[K].RowRect.Right, VisRows[K].RowRect.Bottom);
    end;
    // Highlighted rows (selection / focus)
    for K := 0 to VisCount - 1 do
    begin
      if VisRows[K].IsSel then
      begin
        SelectObject(DC, FHBrSoft);
        if VisRows[K].IsFoc and IsCtrlFocused then
          SelectObject(DC, FHPnFocus)
        else
          SelectObject(DC, FHPnPrimary);
        Winapi.Windows.RoundRect(DC, VisRows[K].RowRect.Left, VisRows[K].RowRect.Top,
          VisRows[K].RowRect.Right, VisRows[K].RowRect.Bottom, 6, 6);
      end;
    end;
    // 焦点框单独遍历一遍：同一支画刷/画笔连用，避免逐行切换 GDI 对象
    for K := 0 to VisCount - 1 do
    begin
      if (not VisRows[K].IsSel) and VisRows[K].IsFoc and IsCtrlFocused then
      begin
        SelectObject(DC, FHBrRowAlt);
        SelectObject(DC, FHPnFocus);
        Winapi.Windows.RoundRect(DC, VisRows[K].RowRect.Left, VisRows[K].RowRect.Top,
          VisRows[K].RowRect.Right, VisRows[K].RowRect.Bottom, 6, 6);
      end;
    end;

    // Phase 3 (Batched): Checkboxes
    SelectObject(DC, FHBrSurface);
    SelectObject(DC, FHPnBorder);
    for K := 0 to VisCount - 1 do
    begin
      if not VisRows[K].IsSel then
        Winapi.Windows.Rectangle(DC, VisRows[K].CheckRect.Left, VisRows[K].CheckRect.Top,
          VisRows[K].CheckRect.Right, VisRows[K].CheckRect.Bottom);
    end;
    // Checked boxes
    if HasCheckedItems then
    begin
      SelectObject(DC, FHBrTone[btBrand]);
      SelectObject(DC, FHPnTone[btBrand]);
      for K := 0 to VisCount - 1 do
      begin
        if VisRows[K].IsSel then
          Winapi.Windows.RoundRect(DC, VisRows[K].CheckRect.Left, VisRows[K].CheckRect.Top,
            VisRows[K].CheckRect.Right, VisRows[K].CheckRect.Bottom, 3, 3);
      end;
      SelectObject(DC, FHPnWhite);
      for K := 0 to VisCount - 1 do
      begin
        if VisRows[K].IsSel then
        begin
          var Pts: array[0..2] of TPoint;
          Pts[0] := Point(VisRows[K].CheckRect.Left + 3, VisRows[K].CheckRect.Top + 7);
          Pts[1] := Point(VisRows[K].CheckRect.Left + 6, VisRows[K].CheckRect.Top + 10);
          Pts[2] := Point(VisRows[K].CheckRect.Left + 11, VisRows[K].CheckRect.Top + 4);
          Polyline(DC, Pts[0], 3);
        end;
      end;
    end;

    // Phase 4: Status Shapes (single pass with tone caching)
    var CurTone: Integer := -1;
    for K := 0 to VisCount - 1 do
    begin
      if VisRows[K].RowSlot.StatusShape <> ssNone then
      begin
        if Ord(VisRows[K].RowSlot.StatusTone) <> CurTone then
        begin
          CurTone := Ord(VisRows[K].RowSlot.StatusTone);
          SelectObject(DC, FHBrTone[VisRows[K].RowSlot.StatusTone]);
          SelectObject(DC, FHPnTone[VisRows[K].RowSlot.StatusTone]);
        end;
        var MidX := (VisRows[K].ShapeRect.Left + VisRows[K].ShapeRect.Right) div 2;
        var MidY := (VisRows[K].ShapeRect.Top + VisRows[K].ShapeRect.Bottom) div 2;
        var Rad := Min(VisRows[K].ShapeRect.Right - VisRows[K].ShapeRect.Left,
                       VisRows[K].ShapeRect.Bottom - VisRows[K].ShapeRect.Top) div 2;
        case VisRows[K].RowSlot.StatusShape of
          ssCircle:
            Winapi.Windows.Ellipse(DC, MidX - Rad, MidY - Rad, MidX + Rad, MidY + Rad);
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
        end;
      end;
    end;

    // Phase 5 (Batched): Titles
    SelectObject(DC, FHFontBold);
    SetTextColor(DC, ColInk);
    for K := 0 to VisCount - 1 do
    begin
      ExtTextOutW(DC, VisRows[K].TextRect.Left, VisRows[K].TextRect.Top + 2, 0, nil,
        PWideChar(VisRows[K].RowSlot.Title), Length(VisRows[K].RowSlot.Title), nil);
    end;

    // Phase 5b (Batched): Status Badges
    var LastTitleLen := -1;
    var LastBadgeRaw := '';
    var CachedBadgeStr := '';
    var LastTone: Integer := -1;
    for K := 0 to VisCount - 1 do
    begin
      if VisRows[K].RowSlot.StatusText <> '' then
      begin
        if Ord(VisRows[K].RowSlot.StatusTone) <> LastTone then
        begin
          LastTone := Ord(VisRows[K].RowSlot.StatusTone);
          case VisRows[K].RowSlot.StatusTone of
            btSuccess: StatusColor := ColSuccess;
            btDanger:  StatusColor := ColDanger;
            btWarning: StatusColor := ColWarning;
          else
            StatusColor := ColPrimary;
          end;
          SetTextColor(DC, StatusColor);
        end;
        if Length(VisRows[K].RowSlot.Title) <> LastTitleLen then
        begin
          GetTextExtentPoint32W(DC, PWideChar(VisRows[K].RowSlot.Title), Length(VisRows[K].RowSlot.Title), Sz);
          LastTitleLen := Length(VisRows[K].RowSlot.Title);
        end;
        if VisRows[K].RowSlot.StatusText = LastBadgeRaw then
          StatusStr := CachedBadgeStr
        else
        begin
          LastBadgeRaw := VisRows[K].RowSlot.StatusText;
          CachedBadgeStr := '[' + LastBadgeRaw + ']';
          StatusStr := CachedBadgeStr;
        end;
        ExtTextOutW(DC, VisRows[K].TextRect.Left + Sz.cx + 8, VisRows[K].TextRect.Top + 3, 0, nil,
          PWideChar(StatusStr), Length(StatusStr), nil);
      end;
    end;

    // Phase 6: Secondary text (Comfort / Standard density)
    if (FDensity = ldComfort) or (FRowHeight >= 50) then
    begin
      SelectObject(DC, FHFontSmall);
      // 摘要色整段不变，循环外设一次即可；tag 子分支自设 ColInfo 并在退出时还原
      SetTextColor(DC, ColInkMuted);
      for K := 0 to VisCount - 1 do
      begin
        ExtTextOutW(DC, VisRows[K].TextRect.Left, VisRows[K].TextRect.Top + 20, 0, nil,
          PWideChar(VisRows[K].RowSlot.SummaryLine1), Length(VisRows[K].RowSlot.SummaryLine1), nil);

        if Length(VisRows[K].RowSlot.Tags) > 0 then
        begin
          TagX := VisRows[K].TextRect.Left;
          SetTextColor(DC, ColInfo);
          for TIdx := 0 to High(VisRows[K].RowSlot.Tags) do
          begin
            if TagX > VisRows[K].RowRect.Right - 180 then
              Break;
            TagStr := '#' + VisRows[K].RowSlot.Tags[TIdx];
            ExtTextOutW(DC, TagX, VisRows[K].TextRect.Top + 36, 0, nil, PWideChar(TagStr), Length(TagStr), nil);
            GetTextExtentPoint32W(DC, PWideChar(TagStr), Length(TagStr), Sz);
            Inc(TagX, Sz.cx + 10);
          end;
          SetTextColor(DC, ColInkMuted);
        end;
      end;
    end
    else if (FDensity = ldStandard) or (FRowHeight >= 32) then
    begin
      SelectObject(DC, FHFontSmall);
      SetTextColor(DC, ColInkMuted);
      for K := 0 to VisCount - 1 do
      begin
        ExtTextOutW(DC, VisRows[K].TextRect.Left, VisRows[K].TextRect.Top + 16, 0, nil,
          PWideChar(VisRows[K].RowSlot.SummaryLine1), Length(VisRows[K].RowSlot.SummaryLine1), nil);
      end;
    end;

    // Phase 7 (Batched): Actions
    var HasCustomActions := False;
    for K := 0 to VisCount - 1 do
      if Length(VisRows[K].RowSlot.Actions) > 0 then
      begin
        HasCustomActions := True;
        Break;
      end;

    if FDefaultItemActions.Count > 0 then
    begin
      SelectObject(DC, FHFontSmallBold);
      // 默认动作只作用于没有自定义动作的行；逐层判断仅在全表都无自定义动作时才需要
      for ActIdx := 0 to FDefaultItemActions.Count - 1 do
      begin
        case FDefaultItemActions[ActIdx].Tone of
          btDanger:  SetTextColor(DC, ColDanger);
          btSuccess: SetTextColor(DC, ColSuccess);
          btWarning: SetTextColor(DC, ColWarning);
        else
          SetTextColor(DC, ColPrimary);
        end;
        ActCaption := FDefaultItemActions[ActIdx].Caption;
        for K := 0 to VisCount - 1 do
        begin
          if (not HasCustomActions) or (Length(VisRows[K].RowSlot.Actions) = 0) then
          begin
            ActX := VisRows[K].RowRect.Right - FDefaultItemActions.Count * 75 - 8 + ActIdx * 75;
            ExtTextOutW(DC, ActX, VisRows[K].RowRect.Top + (FRowHeight - 16) div 2, 0, nil,
              PWideChar(ActCaption), Length(ActCaption), nil);
          end;
        end;
      end;
    end;

    if HasCustomActions then
      SelectObject(DC, FHFontSmallBold);
    for K := 0 to VisCount - 1 do
    begin
      if Length(VisRows[K].RowSlot.Actions) > 0 then
      begin
        ActX := VisRows[K].RowRect.Right - Length(VisRows[K].RowSlot.Actions) * 75 - 8;
        for ActIdx := 0 to High(VisRows[K].RowSlot.Actions) do
        begin
          case VisRows[K].RowSlot.Actions[ActIdx].Tone of
            btDanger:  SetTextColor(DC, ColDanger);
            btSuccess: SetTextColor(DC, ColSuccess);
            btWarning: SetTextColor(DC, ColWarning);
          else
            SetTextColor(DC, ColPrimary);
          end;
          ActCaption := VisRows[K].RowSlot.Actions[ActIdx].Caption;
          ExtTextOutW(DC, ActX, VisRows[K].RowRect.Top + (FRowHeight - 16) div 2, 0, nil,
            PWideChar(ActCaption), Length(ActCaption), nil);
          Inc(ActX, 75);
        end;
      end;

      if Assigned(FOnDrawRowSlot) then
      begin
        GetItem(VisRows[K].ItemIdx, Item);
        FOnDrawRowSlot(Self, Item, VisRows[K].ItemIdx, VisRows[K].RowRect,
          VisRows[K].IsSel, VisRows[K].IsFoc and IsCtrlFocused);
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
