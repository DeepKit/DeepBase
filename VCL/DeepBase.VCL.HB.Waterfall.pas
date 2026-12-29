{ ============================================================================
  DeepBase.VCL.HB.Waterfall - Modern Token-Driven Faceted Waterfall Component

  Version: 1.3 (Delphi 13.1 on Win64)
  Description: THbFacetWaterfall:
               - Left Facet Rail: Categories, Count Badges, Exclude Non-A, Focus
               - Right Waterfall: Dual Modes (wmSectioned, wmTimeline),
                 Summary + Expandable Details, Diff/Quote badges.
               - Nested Hierarchy: ParentId, Depth (28px Indent per level)
               - Fixed 28px Numeric Color Badge for L0-L5 Levels
               - Right-side Detail Expander (▾ / ▸) & IsExpanded state
               - Right-side Property / Inspector Panel (Key-Value metadata & Links)
               - Fullscreen Modal Preview
               - Information Granularity: 6 levels (gCoarsest..gFinest)
               - Strongly-typed THbWaterfallCard for 100% crash-proof lifecycle
  ============================================================================ }

unit DeepBase.VCL.HB.Waterfall;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Generics.Collections,
  System.DateUtils,
  System.Math,
  System.JSON,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  Vcl.ExtCtrls,
  Vcl.StdCtrls,
  DeepBase.HB.Core,
  DeepBase.HB.DataState.Types,
  DeepBase.HB.Touchpoint.Types,
  DeepBase.HB.Touchpoint.Engine,
  DeepBase.HB.ViewportEngine,
  DeepBase.HB.Waterfall.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Cards,
  DeepBase.VCL.HB.Waterfall.Card,
  DeepBase.VCL.HB.Waterfall.State,
  DeepBase.VCL.HB.Dialogs;

type
  /// <summary>
  /// Event fired when user excludes or focuses a facet category.
  /// </summary>
  THbFacetFilterEvent = procedure(Sender: TObject; const ACategoryId: string; AIsExcluded: Boolean) of object;

  /// <summary>
  /// Event fired when a card is selected in the waterfall.
  /// </summary>
  THbCardSelectEvent = procedure(Sender: TObject; const ACardId: string) of object;

  /// <summary>
  /// Event fired when user clicks an external resource link on a card.
  /// </summary>
  THbCardLinkEvent = procedure(Sender: TObject; const ACardId: string;
    AKind: THbWaterfallLinkKind; const ATarget: string) of object;

  /// <summary>
  /// Event fired when user clicks one of the 2 custom action buttons (ASlotIndex: 0 or 1)
  /// located to the left of the first-row expand button.
  /// </summary>
  THbCardActionEvent = procedure(Sender: TObject; const ACardId: string;
    ASlotIndex: Integer; const AActionId: string) of object;

  /// <summary>
  /// Card display order inside THbFacetWaterfall: ascending (1..N) or descending (N..1).
  /// </summary>
  THbWaterfallSortOrder = DeepBase.VCL.HB.Waterfall.State.THbWaterfallSortOrder;

const
  wsoAscending = DeepBase.VCL.HB.Waterfall.State.wsoAscending;
  wsoDescending = DeepBase.VCL.HB.Waterfall.State.wsoDescending;

type

  // Backward-compatible type aliases (extracted to DeepBase.VCL.HB.Waterfall.Card)
  THbWaterfallSubPanel = DeepBase.VCL.HB.Waterfall.Card.THbWaterfallSubPanel;
  THbWaterfallScrollBox = DeepBase.VCL.HB.Waterfall.Card.THbWaterfallScrollBox;
  THbWaterfallRowVisual = DeepBase.VCL.HB.Waterfall.Card.THbWaterfallRowVisual;
  THbWaterfallCard = DeepBase.VCL.HB.Waterfall.Card.THbWaterfallCard;

  /// <summary>
  /// THbFacetWaterfall: Modern Faceted Waterfall Container for VCL.
  /// </summary>
  THbFacetWaterfall = class(THbCustomControl, IHbSnapshotProvider, IHbSurfaceProvider, IHbTouchpoint)
  private
    FSurfaceId: string;
    FControlId: string;
    FRestoreNotice: string;
    FFacets: TList<THbFacetCategory>;
    FItems: TList<THbWaterfallCardData>;
    FCardIndexById: TDictionary<string, Integer>;
    FFacetIndexById: TDictionary<string, Integer>;
    FViewportEngine: THbViewportEngine;
    FVisibleItemIndices: TList<Integer>;
    FVisibleRowVisuals: TList<THbWaterfallRowVisual>;
    FCardPool: TList<THbWaterfallCard>;
    FLastFirstVisIdx: Integer;
    FLastLastVisIdx: Integer;
    FUpdateCount: Integer;
    FPendingLeftRailRebuild: Boolean;
    FPendingWaterfallRebuild: Boolean;
    FMode: THbWaterfallMode;
    FSortOrder: THbWaterfallSortOrder;
    FFacetWidth: Integer;
    FInspectorWidth: Integer;
    FShowToolbar: Boolean;
    FShowInspector: Boolean;
    FShowLeftRail: Boolean;
    FFocusedCategoryId: string;
    FSelectedCardId: string;
    FGranularity: THbGranularity;
    FOnFilterChanged: THbFacetFilterEvent;
    FOnCardSelected: THbCardSelectEvent;
    FOnLinkClick: THbCardLinkEvent;
    FOnCardActionClick: THbCardActionEvent;
    FDefaultCustomActions: THbWaterfallCardActions;
    FHasCustomActions: Boolean;
    FDataState: THbDataState;
    FDiagnostics: TList<string>;
    FHasHierarchy: Boolean;

    // UI layout sub-panels
    FPnlLeftRail: THbWaterfallSubPanel;
    FPnlCenterArea: THbWaterfallSubPanel;
    FPnlToolbar: THbWaterfallSubPanel;
    FScrollWaterfall: THbWaterfallScrollBox;
    FPnlRightInspector: THbWaterfallSubPanel;
    FBtnModeSec: THbButton;
    FBtnModeTime: THbButton;
    FBtnSortOrder: THbButton;
    FLblStatus: TLabel;

    // Inspector controls
    FLblInspTitle: TLabel;
    FLblInspDepth: TLabel;
    FLblInspLink: TLabel;
    FBtnOpenLink: THbButton;
    FBtnFullscreen: THbButton;
    FMemoProperties: TMemo;

    procedure SetMode(Value: THbWaterfallMode);
    procedure SetSortOrder(Value: THbWaterfallSortOrder);
    procedure SetFacetWidth(Value: Integer);
    procedure SetInspectorWidth(Value: Integer);
    procedure SetShowToolbar(Value: Boolean);
    procedure SetShowInspector(Value: Boolean);
    procedure SetShowLeftRail(Value: Boolean);
    procedure SetGranularity(Value: THbGranularity);
    procedure RebuildLeftRail;
    procedure RebuildWaterfall;
    procedure SyncVisibleViewport(AForceUpdate: Boolean);
    procedure OnWaterfallScroll(Sender: TObject);
    procedure OnWaterfallResize(Sender: TObject);
    function FindVisiblePoolCard(const ACardId: string): THbWaterfallCard;
    procedure UpdateInspectorPanel;
    procedure OnFacetButtonClick(Sender: TObject);
    procedure OnModeSecClick(Sender: TObject);
    procedure OnModeTimeClick(Sender: TObject);
    procedure OnSortOrderClick(Sender: TObject);
    procedure OnCardClick(Sender: TObject);
    procedure OnCardDetailToggleClick(Sender: TObject);
    procedure OnCardFoldToggleClick(Sender: TObject);
    procedure OnCardAction0Click(Sender: TObject);
    procedure OnCardAction1Click(Sender: TObject);
    procedure HandleCardActionClick(ACardIdx, ASlotIndex: Integer);
    function ResolveCardActions(const AItem: THbWaterfallCardData): THbWaterfallCardActions;
    procedure UpdateCustomActionsFlag;
    procedure OnOpenLinkClick(Sender: TObject);
    procedure OnFullscreenClick(Sender: TObject);
    function MaxDepthForGranularity(AGranularity: THbGranularity): Integer;
    procedure SetDataState(const Value: THbDataState);
    function GetStatusText: string;
    procedure UpdateStatusLabel;
    procedure AddDiagnostic(const ALine: string);
    procedure UpdateHierarchyFlag;
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure WMEraseBkgnd(var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
    procedure Paint; override;
    procedure Resize; override;
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure ThemeChanged; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    function GetSurfaceColor: TAlphaColor; override;

    procedure AddFacet(const AId, ATitle: string; ACount: Integer = 0);
    procedure AddCard(const AId, ACatId, ACatTitle, ATitle, ASummary: string;
      const ADetails: string = ''; const AQuote: string = '';
      AState: THbWaterfallItemState = wisNormal; ABadgeTone: THbBadgeTone = btBrand;
      const AParentId: string = ''; ADepth: Integer = -1;
      ALinkKind: THbWaterfallLinkKind = wlkNone; const ALinkTarget: string = '';
      const AProperties: TArray<THbCardProperty> = nil);
    procedure BeginUpdate;
    procedure EndUpdate;
    procedure Clear;
    procedure ClearCards;

    procedure ExcludeFacet(const ACategoryId: string; AExclude: Boolean = True);
    procedure FocusFacet(const ACategoryId: string);
    procedure ResetFilter;
    procedure ToggleSortOrder;

    procedure ToggleCardCollapse(const ACardId: string);
    procedure SetCardCollapsed(const ACardId: string; ACollapsed: Boolean);
    procedure ToggleCardDetail(const ACardId: string);
    procedure SetCardDetailExpanded(const ACardId: string; AExpanded: Boolean);
    procedure SetCardCustomAction(const ACardId: string; ASlotIndex: Integer;
      const AAction: THbWaterfallCardAction); overload;
    procedure SetCardCustomAction(const ACardId: string; ASlotIndex: Integer;
      const AActionId, ACaption, AHint: string; const AIconName: string = ''); overload;
    procedure ClearCardCustomAction(const ACardId: string; ASlotIndex: Integer);
    procedure SetDefaultCustomAction(ASlotIndex: Integer; const AAction: THbWaterfallCardAction); overload;
    procedure SetDefaultCustomAction(ASlotIndex: Integer; const AActionId, ACaption, AHint: string;
      const AIconName: string = ''); overload;
    procedure ClearDefaultCustomAction(ASlotIndex: Integer);
    procedure SelectCard(const ACardId: string);
    procedure PreviewFullscreen(const ACardId: string);

    function FindCard(const ACardId: string; out ACard: THbWaterfallCardData): Boolean;
    function IsCardVisible(const ACard: THbWaterfallCardData): Boolean;
    function IsCategoryVisible(const ACategoryId: string): Boolean;
    function GetVisibleCardCount: Integer;

    procedure ReplaceCards(const ACards: TArray<THbWaterfallCardData>);
    function SetCardState(const ACardId: string; AState: THbWaterfallItemState): Boolean;
    function UpdateCard(const ACard: THbWaterfallCardData): Boolean;
    function UpdateCardTitleAndState(const ACardId, ATitle: string; AState: THbWaterfallItemState): Boolean;
    procedure ScrollToCard(const ACardId: string);
    function DiagnosticLines: TArray<string>;
    function VisibleCardIds: TArray<string>;
    function CardStateSignals(const ACardId: string; out AText: string;
      out AColor: TColor; out AWidth, ATextWidth, ARight: Integer): Boolean;
    function HasHierarchy: Boolean;
    function TryGetCardVisualMetrics(const ACardId: string; out AHeight: Integer;
      out ALevelBadgeVisible: Boolean; out AExpanded: Boolean;
      out ACardKind: THbCardKind; out AElevation: Integer;
      out ATextLeft: Integer): Boolean;
    function TryGetCardBounds(const ACardId: string; out ABounds: TRect): Boolean;
    function TryGetCardContainment(const ACardId: string; out AFrameRect: TRect;
      out ABadgeLeft: Integer): Boolean;
    function TryGetCardCustomActionMetrics(const ACardId: string; ASlotIndex: Integer;
      out AVisible, AEnabled: Boolean; out ACaption, AIconName, AHint: string;
      out ABounds: TRect): Boolean;
    function TriggerCardCustomAction(const ACardId: string; ASlotIndex: Integer): Boolean;

    property DataState: THbDataState read FDataState write SetDataState;
    property StatusText: string read GetStatusText;

    // IHbSnapshotProvider
    function GetSurfaceId: string;
    function GetControlId: string;
    function CaptureSnapshot: string;
    procedure RestoreSnapshot(const APayload: string);

    // IHbTouchpoint overrides
    function GetID: string; override;
    function GetLevel: THbTouchpointLevel; override;
    function GetBeforeState: string; override;
    function GetAction: string; override;
    function GetAfterState: string; override;
    function EmitEvidence: TTouchEvidence; override;
    procedure ExecuteNextAction; override;
    procedure ExecuteFallbackAction; override;

    property SurfaceId: string read FSurfaceId write FSurfaceId;
    property ControlId: string read FControlId write FControlId;
    property RestoreNotice: string read FRestoreNotice;
    property Facets: TList<THbFacetCategory> read FFacets;
    property Items: TList<THbWaterfallCardData> read FItems;
    property FocusedCategoryId: string read FFocusedCategoryId;
    property SelectedCardId: string read FSelectedCardId;
  published
    property Align;
    property Anchors;
    property FacetWidth: Integer read FFacetWidth write SetFacetWidth default 220;
    property InspectorWidth: Integer read FInspectorWidth write SetInspectorWidth default 260;
    property ShowToolbar: Boolean read FShowToolbar write SetShowToolbar default True;
    property ShowInspector: Boolean read FShowInspector write SetShowInspector default True;
    property ShowLeftRail: Boolean read FShowLeftRail write SetShowLeftRail default True;
    property Mode: THbWaterfallMode read FMode write SetMode default wmSectioned;
    property SortOrder: THbWaterfallSortOrder read FSortOrder write SetSortOrder default wsoAscending;
    property Granularity: THbGranularity read FGranularity write SetGranularity default gMedium;
    property OnFilterChanged: THbFacetFilterEvent read FOnFilterChanged write FOnFilterChanged;
    property OnCardSelected: THbCardSelectEvent read FOnCardSelected write FOnCardSelected;
    property OnLinkClick: THbCardLinkEvent read FOnLinkClick write FOnLinkClick;
    property OnCardActionClick: THbCardActionEvent read FOnCardActionClick write FOnCardActionClick;
  end;

implementation

procedure THbFacetWaterfall.SetDataState(const Value: THbDataState);
var
  LValue: THbDataState;
begin
  LValue := Value;
  LValue.Validate;
  FDataState := LValue;
  UpdateStatusLabel;
end;

function THbFacetWaterfall.GetStatusText: string;
begin
  if Assigned(FLblStatus) then
    Result := FLblStatus.Caption
  else
    Result := '';
end;

procedure THbFacetWaterfall.UpdateStatusLabel;
begin
  if not Assigned(FLblStatus) then
    Exit;
  FLblStatus.Caption := HbWaterfallFormatStatusText(
    FDataState, FFocusedCategoryId, GetVisibleCardCount);
end;

procedure THbFacetWaterfall.AddDiagnostic(const ALine: string);
begin
  if FDiagnostics <> nil then
    FDiagnostics.Add(ALine);
end;

procedure THbFacetWaterfall.UpdateHierarchyFlag;
begin
  FHasHierarchy := HbWaterfallHasHierarchy(FItems);
end;

function THbFacetWaterfall.HasHierarchy: Boolean;
begin
  Result := FHasHierarchy;
end;

{ THbFacetWaterfall }

constructor THbFacetWaterfall.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 1024;
  Height := 580;
  FFacetWidth := 220;
  FInspectorWidth := 260;
  FShowToolbar := True;
  FShowInspector := True;
  FShowLeftRail := True;
  FMode := wmSectioned;
  FSortOrder := wsoAscending;
  FGranularity := gMedium;
  FFocusedCategoryId := '';
  FSelectedCardId := '';
  FSurfaceId := 'HbFacetWaterfall';
  FControlId := 'waterfall_main';
  FRestoreNotice := '';
  FFacets := TList<THbFacetCategory>.Create;
  FItems := TList<THbWaterfallCardData>.Create;
  FCardIndexById := TDictionary<string, Integer>.Create;
  FFacetIndexById := TDictionary<string, Integer>.Create;
  FViewportEngine := THbViewportEngine.Create;
  FVisibleItemIndices := TList<Integer>.Create;
  FVisibleRowVisuals := TList<THbWaterfallRowVisual>.Create;
  FCardPool := TList<THbWaterfallCard>.Create;
  FLastFirstVisIdx := -1;
  FLastLastVisIdx := -1;
  FUpdateCount := 0;
  FPendingLeftRailRebuild := False;
  FPendingWaterfallRebuild := False;
  FDataState := THbDataState.CreateUnloaded('waterfall');
  FDiagnostics := TList<string>.Create;

  ShowHint := True;
  FHasCustomActions := False;
  for var S := 0 to HB_WF_CUSTOM_ACTION_COUNT - 1 do
    FDefaultCustomActions[S] := THbWaterfallCardAction.Empty;
  DoubleBuffered := True;
  ControlStyle := ControlStyle + [csAcceptsControls, csOpaque] - [csParentBackground];

  // 1. Left Rail Panel
  FPnlLeftRail := THbWaterfallSubPanel.Create(Self);
  FPnlLeftRail.Parent := Self;
  FPnlLeftRail.Align := alLeft;
  FPnlLeftRail.Width := FFacetWidth;

  // 2. Center Viewport Area
  FPnlCenterArea := THbWaterfallSubPanel.Create(Self);
  FPnlCenterArea.Parent := Self;
  FPnlCenterArea.Align := alClient;

  // 3. Center Toolbar
  FPnlToolbar := THbWaterfallSubPanel.Create(FPnlCenterArea);
  FPnlToolbar.Parent := FPnlCenterArea;
  FPnlToolbar.Align := alTop;
  FPnlToolbar.Height := Round(42 * (CurrentPPI / 96.0));

  FLblStatus := TLabel.Create(FPnlToolbar);
  FLblStatus.Parent := FPnlToolbar;
  FLblStatus.Align := alClient;
  FLblStatus.AlignWithMargins := True;
  FLblStatus.Margins.SetBounds(Round(12 * (CurrentPPI / 96.0)), 0, Round(8 * (CurrentPPI / 96.0)), 0);
  FLblStatus.Layout := tlCenter;
  FLblStatus.AutoSize := False;
  FLblStatus.EllipsisPosition := epEndEllipsis;
  FLblStatus.Font.Name := THbTheme.Tokens.FontFamily;
  FLblStatus.Font.Height := -MulDiv(9, Max(96, CurrentPPI), 72);
  FLblStatus.Font.Style := [fsBold];
  FLblStatus.Font.Color := AlphaColorToColor(THbTheme.Tokens.Ink);
  FLblStatus.Caption := '瀑布信息流';
  FLblStatus.Transparent := True;

  FBtnModeTime := THbButton.Create(FPnlToolbar);
  FBtnModeTime.Parent := FPnlToolbar;
  FBtnModeTime.Align := alRight;
  FBtnModeTime.Width := Round(90 * (CurrentPPI / 96.0));
  FBtnModeTime.Caption := '时间轴流';
  FBtnModeTime.Kind := bkGhost;
  FBtnModeTime.OnClick := OnModeTimeClick;
  FBtnModeTime.Margins.SetBounds(Round(4 * (CurrentPPI / 96.0)), Round(4 * (CurrentPPI / 96.0)), Round(8 * (CurrentPPI / 96.0)), Round(4 * (CurrentPPI / 96.0)));
  FBtnModeTime.AlignWithMargins := True;

  FBtnModeSec := THbButton.Create(FPnlToolbar);
  FBtnModeSec.Parent := FPnlToolbar;
  FBtnModeSec.Align := alRight;
  FBtnModeSec.Width := Round(90 * (CurrentPPI / 96.0));
  FBtnModeSec.Caption := '分类分段';
  FBtnModeSec.Kind := bkPrimary;
  FBtnModeSec.OnClick := OnModeSecClick;
  FBtnModeSec.Margins.SetBounds(Round(4 * (CurrentPPI / 96.0)), Round(4 * (CurrentPPI / 96.0)), Round(4 * (CurrentPPI / 96.0)), Round(4 * (CurrentPPI / 96.0)));
  FBtnModeSec.AlignWithMargins := True;

  FBtnSortOrder := THbButton.Create(FPnlToolbar);
  FBtnSortOrder.Parent := FPnlToolbar;
  FBtnSortOrder.Align := alRight;
  FBtnSortOrder.Width := Round(88 * (CurrentPPI / 96.0));
  FBtnSortOrder.Caption := '正序 ↑';
  FBtnSortOrder.Kind := bkSoft;
  FBtnSortOrder.OnClick := OnSortOrderClick;
  FBtnSortOrder.Margins.SetBounds(Round(4 * (CurrentPPI / 96.0)), Round(4 * (CurrentPPI / 96.0)), Round(4 * (CurrentPPI / 96.0)), Round(4 * (CurrentPPI / 96.0)));
  FBtnSortOrder.AlignWithMargins := True;

  // 4. Scrollable Content Area
  FScrollWaterfall := THbWaterfallScrollBox.Create(FPnlCenterArea);
  FScrollWaterfall.Parent := FPnlCenterArea;
  FScrollWaterfall.Align := alClient;
  FScrollWaterfall.ShowHint := True;
  FScrollWaterfall.VertScrollBar.Tracking := True;
  FScrollWaterfall.OnViewportScroll := OnWaterfallScroll;
  FScrollWaterfall.OnViewportResize := OnWaterfallResize;

  // 5. Right Inspector Panel
  FPnlRightInspector := THbWaterfallSubPanel.Create(Self);
  FPnlRightInspector.Parent := Self;
  FPnlRightInspector.Align := alRight;
  FPnlRightInspector.Width := 0; // Hidden initially
  FPnlRightInspector.Visible := False;

  FLblInspTitle := TLabel.Create(FPnlRightInspector);
  FLblInspTitle.Parent := FPnlRightInspector;
  FLblInspTitle.Left := Round(12 * (CurrentPPI / 96.0));
  FLblInspTitle.Top := Round(12 * (CurrentPPI / 96.0));
  FLblInspTitle.Font.Style := [fsBold];
  FLblInspTitle.Caption := '卡片属性检查器';
  FLblInspTitle.Transparent := True;

  FLblInspDepth := TLabel.Create(FPnlRightInspector);
  FLblInspDepth.Parent := FPnlRightInspector;
  FLblInspDepth.Left := Round(12 * (CurrentPPI / 96.0));
  FLblInspDepth.Top := Round(36 * (CurrentPPI / 96.0));
  FLblInspDepth.Caption := '层级: -';
  FLblInspDepth.Transparent := True;

  FLblInspLink := TLabel.Create(FPnlRightInspector);
  FLblInspLink.Parent := FPnlRightInspector;
  FLblInspLink.Left := Round(12 * (CurrentPPI / 96.0));
  FLblInspLink.Top := Round(56 * (CurrentPPI / 96.0));
  FLblInspLink.Caption := '资源链接: 无';
  FLblInspLink.Transparent := True;

  FBtnOpenLink := THbButton.Create(FPnlRightInspector);
  FBtnOpenLink.Parent := FPnlRightInspector;
  FBtnOpenLink.Left := Round(12 * (CurrentPPI / 96.0));
  FBtnOpenLink.Top := Round(80 * (CurrentPPI / 96.0));
  FBtnOpenLink.Width := Round(110 * (CurrentPPI / 96.0));
  FBtnOpenLink.Caption := '↗ 打开链接';
  FBtnOpenLink.Kind := bkSoft;
  FBtnOpenLink.OnClick := OnOpenLinkClick;
  FBtnOpenLink.Visible := False;

  FBtnFullscreen := THbButton.Create(FPnlRightInspector);
  FBtnFullscreen.Parent := FPnlRightInspector;
  FBtnFullscreen.Left := Round(130 * (CurrentPPI / 96.0));
  FBtnFullscreen.Top := Round(80 * (CurrentPPI / 96.0));
  FBtnFullscreen.Width := Round(110 * (CurrentPPI / 96.0));
  FBtnFullscreen.Caption := '⤢ 全屏预览';
  FBtnFullscreen.Kind := bkGhost;
  FBtnFullscreen.OnClick := OnFullscreenClick;

  FMemoProperties := TMemo.Create(FPnlRightInspector);
  FMemoProperties.Parent := FPnlRightInspector;
  FMemoProperties.Left := Round(12 * (CurrentPPI / 96.0));
  FMemoProperties.Top := Round(120 * (CurrentPPI / 96.0));
  FMemoProperties.Width := Round(236 * (CurrentPPI / 96.0));
  FMemoProperties.Height := Round(200 * (CurrentPPI / 96.0));
  FMemoProperties.ReadOnly := True;
  FMemoProperties.ScrollBars := ssVertical;

  // Initialize view
  RebuildLeftRail;
  RebuildWaterfall;
  UpdateStatusLabel;
end;

destructor THbFacetWaterfall.Destroy;
begin
  FCardPool.Free;
  FVisibleRowVisuals.Free;
  FVisibleItemIndices.Free;
  FViewportEngine.Free;
  FCardIndexById.Free;
  FFacetIndexById.Free;
  FItems.Free;
  FFacets.Free;
  FDiagnostics.Free;
  inherited;
end;

procedure THbFacetWaterfall.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.Style := Params.Style or WS_CLIPCHILDREN or WS_CLIPSIBLINGS;
  Params.WindowClass.Style := Params.WindowClass.Style and not (CS_HREDRAW or CS_VREDRAW);
end;

procedure THbFacetWaterfall.WMEraseBkgnd(var Message: TWMEraseBkgnd);
begin
  Message.Result := 1;
end;

procedure THbFacetWaterfall.Paint;
begin
  if (FPnlLeftRail = nil) or (FPnlCenterArea = nil) then
  begin
    Canvas.Brush.Color := AlphaColorToColor(THbTheme.Tokens.Surface);
    Canvas.FillRect(ClientRect);
  end;
end;

function THbFacetWaterfall.GetSurfaceColor: TAlphaColor;
begin
  Result := THbTheme.Tokens.Surface;
end;

procedure THbFacetWaterfall.Resize;
begin
  inherited;
  var LScaledW := Round(FFacetWidth * Max(96, GetControlPPI) / 96.0);
  if Assigned(FPnlLeftRail) and (FPnlLeftRail.Width <> LScaledW) then
    FPnlLeftRail.Width := LScaledW;
  SyncVisibleViewport(True);
end;

procedure THbFacetWaterfall.UpdateDpiMetrics(ANewPPI: Integer);
var
  LScale: Double;
begin
  LScale := Max(96, ANewPPI) / 96.0;

  if Assigned(FPnlToolbar) then
    FPnlToolbar.Height := Round(42 * LScale);

  if Assigned(FLblStatus) then
  begin
    FLblStatus.Font.Height := -MulDiv(9, Max(96, ANewPPI), 72);
    FLblStatus.Margins.SetBounds(Round(12 * LScale), 0, Round(8 * LScale), 0);
  end;

  if Assigned(FBtnModeTime) then
  begin
    FBtnModeTime.Width := Round(90 * LScale);
    FBtnModeTime.Margins.SetBounds(Round(4 * LScale), Round(4 * LScale),
      Round(8 * LScale), Round(4 * LScale));
  end;

  if Assigned(FBtnModeSec) then
  begin
    FBtnModeSec.Width := Round(90 * LScale);
    FBtnModeSec.Margins.SetBounds(Round(4 * LScale), Round(4 * LScale),
      Round(4 * LScale), Round(4 * LScale));
  end;

  if Assigned(FBtnSortOrder) then
  begin
    FBtnSortOrder.Width := Round(88 * LScale);
    FBtnSortOrder.Margins.SetBounds(Round(4 * LScale), Round(4 * LScale),
      Round(4 * LScale), Round(4 * LScale));
  end;

  if Assigned(FLblInspTitle) then
    FLblInspTitle.SetBounds(Round(12 * LScale), Round(12 * LScale),
      Round(236 * LScale), Round(20 * LScale));

  if Assigned(FLblInspDepth) then
    FLblInspDepth.SetBounds(Round(12 * LScale), Round(36 * LScale),
      Round(236 * LScale), Round(20 * LScale));

  if Assigned(FLblInspLink) then
    FLblInspLink.SetBounds(Round(12 * LScale), Round(56 * LScale),
      Round(236 * LScale), Round(20 * LScale));

  if Assigned(FBtnOpenLink) then
    FBtnOpenLink.SetBounds(Round(12 * LScale), Round(80 * LScale),
      Round(110 * LScale), Round(28 * LScale));

  if Assigned(FBtnFullscreen) then
    FBtnFullscreen.SetBounds(Round(130 * LScale), Round(80 * LScale),
      Round(110 * LScale), Round(28 * LScale));

  if Assigned(FMemoProperties) then
    FMemoProperties.SetBounds(Round(12 * LScale), Round(120 * LScale),
      Round(236 * LScale), Round(200 * LScale));

  if Assigned(FPnlLeftRail) and FShowLeftRail then
    FPnlLeftRail.Width := Round(FFacetWidth * LScale);

  if Assigned(FPnlRightInspector) then
    if FShowInspector and FPnlRightInspector.Visible then
      FPnlRightInspector.Width := Round(FInspectorWidth * LScale);

  RebuildLeftRail;
  RebuildWaterfall;
  inherited UpdateDpiMetrics(ANewPPI);
end;

procedure THbFacetWaterfall.ThemeChanged;
var
  Tokens: THbTokens;
  LInk, LMuted, LSunken: TColor;
begin
  Tokens := THbTheme.Tokens;
  LInk := AlphaColorToColor(Tokens.Ink);
  LMuted := AlphaColorToColor(Tokens.InkMuted);
  LSunken := AlphaColorToColor(Tokens.Sunken);

  if Assigned(FLblStatus) then FLblStatus.Font.Color := LInk;
  if Assigned(FLblInspTitle) then FLblInspTitle.Font.Color := LInk;
  if Assigned(FLblInspDepth) then FLblInspDepth.Font.Color := LMuted;
  if Assigned(FLblInspLink) then FLblInspLink.Font.Color := LMuted;
  if Assigned(FMemoProperties) then
  begin
    FMemoProperties.Color := LSunken;
    FMemoProperties.Font.Color := LInk;
  end;

  RebuildWaterfall;
  if Assigned(FPnlLeftRail) then FPnlLeftRail.Invalidate;
  if Assigned(FPnlToolbar) then FPnlToolbar.Invalidate;
  if Assigned(FScrollWaterfall) then FScrollWaterfall.Invalidate;
  if Assigned(FPnlRightInspector) then FPnlRightInspector.Invalidate;
  inherited ThemeChanged;
end;

procedure THbFacetWaterfall.SetMode(Value: THbWaterfallMode);
begin
  if FMode <> Value then
  begin
    FMode := Value;
    if FMode = wmSectioned then
    begin
      FBtnModeSec.Kind := bkPrimary;
      FBtnModeTime.Kind := bkGhost;
    end
    else
    begin
      FBtnModeSec.Kind := bkGhost;
      FBtnModeTime.Kind := bkPrimary;
    end;
    RebuildWaterfall;
  end;
end;

procedure THbFacetWaterfall.SetSortOrder(Value: THbWaterfallSortOrder);
begin
  if FSortOrder <> Value then
  begin
    FSortOrder := Value;
    if Assigned(FBtnSortOrder) then
    begin
      if FSortOrder = wsoAscending then
        FBtnSortOrder.Caption := '正序 ↑'
      else
        FBtnSortOrder.Caption := '倒序 ↓';
    end;
    RebuildWaterfall;
  end;
end;

procedure THbFacetWaterfall.ToggleSortOrder;
begin
  if FSortOrder = wsoAscending then
    SetSortOrder(wsoDescending)
  else
    SetSortOrder(wsoAscending);
end;

procedure THbFacetWaterfall.OnSortOrderClick(Sender: TObject);
begin
  ToggleSortOrder;
end;

procedure THbFacetWaterfall.SetFacetWidth(Value: Integer);
begin
  if FFacetWidth <> Value then
  begin
    FFacetWidth := Value;
    if Assigned(FPnlLeftRail) then
      FPnlLeftRail.Width := Round(FFacetWidth * Max(96, GetControlPPI) / 96.0);
  end;
end;

procedure THbFacetWaterfall.SetInspectorWidth(Value: Integer);
begin
  if FInspectorWidth <> Value then
  begin
    FInspectorWidth := Value;
    UpdateInspectorPanel;
  end;
end;

procedure THbFacetWaterfall.SetShowToolbar(Value: Boolean);
begin
  if FShowToolbar <> Value then
  begin
    FShowToolbar := Value;
    if Assigned(FPnlToolbar) then
      FPnlToolbar.Visible := FShowToolbar;
    Realign;
    RebuildWaterfall;
  end;
end;

procedure THbFacetWaterfall.SetShowInspector(Value: Boolean);
begin
  if FShowInspector <> Value then
  begin
    FShowInspector := Value;
    UpdateInspectorPanel;
    Realign;
    RebuildWaterfall;
  end;
end;

procedure THbFacetWaterfall.SetShowLeftRail(Value: Boolean);
begin
  if FShowLeftRail <> Value then
  begin
    FShowLeftRail := Value;
    if Assigned(FPnlLeftRail) then
    begin
      FPnlLeftRail.Visible := FShowLeftRail;
      if FShowLeftRail then
        FPnlLeftRail.Width := Round(FFacetWidth * Max(96, GetControlPPI) / 96.0);
    end;
    Realign;
    RebuildWaterfall;
  end;
end;

function THbFacetWaterfall.MaxDepthForGranularity(AGranularity: THbGranularity): Integer;
begin
  Result := HbWaterfallMaxDepthForGranularity(AGranularity);
end;

procedure THbFacetWaterfall.SetGranularity(Value: THbGranularity);
begin
  if FGranularity <> Value then
  begin
    FGranularity := Value;
    RebuildWaterfall;
  end;
end;

procedure THbFacetWaterfall.AddFacet(const AId, ATitle: string; ACount: Integer);
var
  Facet: THbFacetCategory;
  NewIdx: Integer;
begin
  Facet.Id := AId;
  Facet.Title := ATitle;
  Facet.Count := ACount;
  Facet.IconSvg := '';
  Facet.IsExcluded := False;
  Facet.IsFocused := False;
  NewIdx := FFacets.Add(Facet);
  if FFacetIndexById <> nil then
    FFacetIndexById.AddOrSetValue(AId, NewIdx);
  RebuildLeftRail;
end;

procedure THbFacetWaterfall.AddCard(const AId, ACatId, ACatTitle, ATitle, ASummary,
  ADetails, AQuote: string; AState: THbWaterfallItemState; ABadgeTone: THbBadgeTone;
  const AParentId: string; ADepth: Integer; ALinkKind: THbWaterfallLinkKind;
  const ALinkTarget: string; const AProperties: TArray<THbCardProperty>);
begin
  HbWaterfallAddCardToStore(FItems, FCardIndexById, AId, ACatId, ACatTitle, ATitle,
    ASummary, ADetails, AQuote, AState, ABadgeTone, AParentId, ADepth, ALinkKind,
    ALinkTarget, AProperties);
  RebuildWaterfall;
end;

function THbFacetWaterfall.FindCard(const ACardId: string; out ACard: THbWaterfallCardData): Boolean;
begin
  Result := HbWaterfallFindCard(FItems, FCardIndexById, ACardId, ACard);
end;

procedure THbFacetWaterfall.ToggleCardCollapse(const ACardId: string);
var
  I: Integer;
  Card: THbWaterfallCardData;
begin
  for I := 0 to FItems.Count - 1 do
  begin
    if FItems[I].Id = ACardId then
    begin
      Card := FItems[I];
      Card.Collapsed := not Card.Collapsed;
      FItems[I] := Card;
      RebuildWaterfall;
      Break;
    end;
  end;
end;

procedure THbFacetWaterfall.SetCardCollapsed(const ACardId: string; ACollapsed: Boolean);
var
  I: Integer;
  Card: THbWaterfallCardData;
begin
  for I := 0 to FItems.Count - 1 do
  begin
    if FItems[I].Id = ACardId then
    begin
      Card := FItems[I];
      if Card.Collapsed <> ACollapsed then
      begin
        Card.Collapsed := ACollapsed;
        FItems[I] := Card;
        RebuildWaterfall;
      end;
      Break;
    end;
  end;
end;

procedure THbFacetWaterfall.ToggleCardDetail(const ACardId: string);
var
  I: Integer;
  Card: THbWaterfallCardData;
begin
  for I := 0 to FItems.Count - 1 do
  begin
    if FItems[I].Id = ACardId then
    begin
      Card := FItems[I];
      Card.IsExpanded := not Card.IsExpanded;
      FItems[I] := Card;
      RebuildWaterfall;
      Break;
    end;
  end;
end;

procedure THbFacetWaterfall.SetCardDetailExpanded(const ACardId: string; AExpanded: Boolean);
var
  I: Integer;
  Card: THbWaterfallCardData;
begin
  for I := 0 to FItems.Count - 1 do
  begin
    if FItems[I].Id = ACardId then
    begin
      Card := FItems[I];
      if Card.IsExpanded <> AExpanded then
      begin
        Card.IsExpanded := AExpanded;
        FItems[I] := Card;
        RebuildWaterfall;
      end;
      Break;
    end;
  end;
end;

function THbFacetWaterfall.ResolveCardActions(const AItem: THbWaterfallCardData): THbWaterfallCardActions;
var
  S: Integer;
begin
  for S := 0 to HB_WF_CUSTOM_ACTION_COUNT - 1 do
  begin
    if AItem.CustomActions[S].Suppressed then
      Result[S] := THbWaterfallCardAction.Empty
    else if AItem.CustomActions[S].HasVisualContent then
      Result[S] := AItem.CustomActions[S]
    else if FDefaultCustomActions[S].HasVisualContent then
      Result[S] := FDefaultCustomActions[S]
    else
      Result[S] := THbWaterfallCardAction.Empty;
  end;
end;

procedure THbFacetWaterfall.UpdateCustomActionsFlag;
var
  I, S: Integer;
  Resolved: THbWaterfallCardActions;
begin
  FHasCustomActions := False;
  for S := 0 to HB_WF_CUSTOM_ACTION_COUNT - 1 do
    if FDefaultCustomActions[S].HasVisualContent then
    begin
      FHasCustomActions := True;
      Exit;
    end;
  if FItems = nil then
    Exit;
  for I := 0 to FItems.Count - 1 do
  begin
    Resolved := ResolveCardActions(FItems[I]);
    for S := 0 to HB_WF_CUSTOM_ACTION_COUNT - 1 do
      if Resolved[S].HasVisualContent then
      begin
        FHasCustomActions := True;
        Exit;
      end;
  end;
end;

procedure THbFacetWaterfall.SetCardCustomAction(const ACardId: string; ASlotIndex: Integer;
  const AAction: THbWaterfallCardAction);
var
  I: Integer;
  Card: THbWaterfallCardData;
begin
  if (ASlotIndex < 0) or (ASlotIndex >= HB_WF_CUSTOM_ACTION_COUNT) then
    Exit;
  for I := 0 to FItems.Count - 1 do
  begin
    if FItems[I].Id = ACardId then
    begin
      Card := FItems[I];
      Card.CustomActions[ASlotIndex] := AAction;
      FItems[I] := Card;
      RebuildWaterfall;
      Break;
    end;
  end;
end;

procedure THbFacetWaterfall.SetCardCustomAction(const ACardId: string; ASlotIndex: Integer;
  const AActionId, ACaption, AHint: string; const AIconName: string);
begin
  SetCardCustomAction(ACardId, ASlotIndex,
    THbWaterfallCardAction.Create(AActionId, ACaption, AHint, AIconName, True));
end;

procedure THbFacetWaterfall.ClearCardCustomAction(const ACardId: string; ASlotIndex: Integer);
var
  EmptyAct: THbWaterfallCardAction;
begin
  EmptyAct := THbWaterfallCardAction.Empty;
  EmptyAct.Suppressed := True;
  SetCardCustomAction(ACardId, ASlotIndex, EmptyAct);
end;

procedure THbFacetWaterfall.SetDefaultCustomAction(ASlotIndex: Integer;
  const AAction: THbWaterfallCardAction);
begin
  if (ASlotIndex < 0) or (ASlotIndex >= HB_WF_CUSTOM_ACTION_COUNT) then
    Exit;
  FDefaultCustomActions[ASlotIndex] := AAction;
  RebuildWaterfall;
end;

procedure THbFacetWaterfall.SetDefaultCustomAction(ASlotIndex: Integer;
  const AActionId, ACaption, AHint: string; const AIconName: string);
begin
  SetDefaultCustomAction(ASlotIndex,
    THbWaterfallCardAction.Create(AActionId, ACaption, AHint, AIconName, True));
end;

procedure THbFacetWaterfall.ClearDefaultCustomAction(ASlotIndex: Integer);
begin
  SetDefaultCustomAction(ASlotIndex, THbWaterfallCardAction.Empty);
end;

procedure THbFacetWaterfall.SelectCard(const ACardId: string);
begin
  FSelectedCardId := ACardId;
  UpdateInspectorPanel;
  if not THbTouchpointEngine.Instance.IsRegistered(GetID) then
    THbTouchpointEngine.Instance.RegisterTouchpoint(GetID, GetLevel, FSurfaceId, 'CardSelected');
  THbTouchpointEngine.Instance.RecordTouchpoint(Self);
  if Assigned(FOnCardSelected) then
    FOnCardSelected(Self, ACardId);
end;

function THbFacetWaterfall.GetID: string;
begin
  if TouchpointId <> '' then
    Result := TouchpointId
  else
    Result := 'tp_facet_waterfall';
end;

function THbFacetWaterfall.GetLevel: THbTouchpointLevel;
begin
  Result := tlStandard;
end;

function THbFacetWaterfall.GetBeforeState: string;
begin
  Result := 'Browsing';
end;

function THbFacetWaterfall.GetAction: string;
begin
  if FSelectedCardId <> '' then
    Result := 'SelectCard'
  else if FFocusedCategoryId <> '' then
    Result := 'FocusFacet'
  else
    Result := 'BrowseWaterfall';
end;

function THbFacetWaterfall.GetAfterState: string;
begin
  if FSelectedCardId <> '' then
    Result := 'CardSelected'
  else
    Result := 'Filtered';
end;

function THbFacetWaterfall.EmitEvidence: TTouchEvidence;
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

procedure THbFacetWaterfall.ExecuteNextAction;
var
  I: Integer;
begin
  for I := 0 to FItems.Count - 1 do
  begin
    if (FSelectedCardId = '') or (FItems[I].Id = FSelectedCardId) then
    begin
      if (I + 1 < FItems.Count) and IsCardVisible(FItems[I + 1]) then
      begin
        SelectCard(FItems[I + 1].Id);
        Break;
      end;
    end;
  end;
end;

procedure THbFacetWaterfall.ExecuteFallbackAction;
begin
  ResetFilter;
end;

procedure THbFacetWaterfall.UpdateInspectorPanel;
begin
  HbWaterfallPopulateInspector(FShowInspector, FHasHierarchy, FInspectorWidth,
    CurrentPPI, FSelectedCardId, FItems, FCardIndexById, FPnlRightInspector,
    FLblInspTitle, FLblInspDepth, FLblInspLink, FBtnOpenLink, FMemoProperties);
end;

procedure THbFacetWaterfall.PreviewFullscreen(const ACardId: string);
var
  Card: THbWaterfallCardData;
begin
  if not FindCard(ACardId, Card) then
    Exit;
  HbWaterfallShowFullscreenDialog(Card);
end;

function THbFacetWaterfall.IsCardVisible(const ACard: THbWaterfallCardData): Boolean;
begin
  Result := HbWaterfallIsCardVisible(FFacets, FFacetIndexById, FItems, FCardIndexById,
    FFocusedCategoryId, FGranularity, ACard);
end;

procedure THbFacetWaterfall.BeginUpdate;
begin
  Inc(FUpdateCount);
end;

procedure THbFacetWaterfall.EndUpdate;
begin
  if FUpdateCount > 0 then
  begin
    Dec(FUpdateCount);
    if FUpdateCount = 0 then
    begin
      if FPendingLeftRailRebuild then
        RebuildLeftRail;
      if FPendingWaterfallRebuild then
        RebuildWaterfall;
    end;
  end;
end;

procedure THbFacetWaterfall.Clear;
begin
  FFacets.Clear;
  FItems.Clear;
  if FFacetIndexById <> nil then
    FFacetIndexById.Clear;
  if FCardIndexById <> nil then
    FCardIndexById.Clear;
  FFocusedCategoryId := '';
  FSelectedCardId := '';
  UpdateInspectorPanel;
  RebuildLeftRail;
  RebuildWaterfall;
end;

procedure THbFacetWaterfall.ClearCards;
begin
  FItems.Clear;
  if FCardIndexById <> nil then
    FCardIndexById.Clear;
  FSelectedCardId := '';
  UpdateInspectorPanel;
  RebuildWaterfall;
end;

procedure THbFacetWaterfall.ExcludeFacet(const ACategoryId: string; AExclude: Boolean);
var
  I: Integer;
  F: THbFacetCategory;
begin
  for I := 0 to FFacets.Count - 1 do
  begin
    if FFacets[I].Id = ACategoryId then
    begin
      F := FFacets[I];
      F.IsExcluded := AExclude;
      FFacets[I] := F;
      Break;
    end;
  end;
  RebuildLeftRail;
  RebuildWaterfall;
  if Assigned(FOnFilterChanged) then
    FOnFilterChanged(Self, ACategoryId, AExclude);
end;

procedure THbFacetWaterfall.FocusFacet(const ACategoryId: string);
var
  I: Integer;
  F: THbFacetCategory;
begin
  if FFocusedCategoryId = ACategoryId then
    FFocusedCategoryId := ''
  else
    FFocusedCategoryId := ACategoryId;

  for I := 0 to FFacets.Count - 1 do
  begin
    F := FFacets[I];
    F.IsFocused := (F.Id = FFocusedCategoryId);
    FFacets[I] := F;
  end;
  RebuildLeftRail;
  RebuildWaterfall;
  if Assigned(FOnFilterChanged) then
    FOnFilterChanged(Self, ACategoryId, False);
end;

procedure THbFacetWaterfall.ResetFilter;
var
  I: Integer;
  F: THbFacetCategory;
begin
  FFocusedCategoryId := '';
  for I := 0 to FFacets.Count - 1 do
  begin
    F := FFacets[I];
    F.IsExcluded := False;
    F.IsFocused := False;
    FFacets[I] := F;
  end;
  RebuildLeftRail;
  RebuildWaterfall;
  if Assigned(FOnFilterChanged) then
    FOnFilterChanged(Self, '', False);
end;

function THbFacetWaterfall.IsCategoryVisible(const ACategoryId: string): Boolean;
begin
  Result := HbWaterfallIsCategoryVisible(FFacets, FFacetIndexById, FFocusedCategoryId, ACategoryId);
end;

function THbFacetWaterfall.GetVisibleCardCount: Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to FItems.Count - 1 do
  begin
    if IsCardVisible(FItems[I]) then
      Inc(Result);
  end;
end;

procedure THbFacetWaterfall.ReplaceCards(const ACards: TArray<THbWaterfallCardData>);
begin
  if HbWaterfallReplaceCards(FFacets, FItems, FCardIndexById, ACards,
       FSelectedCardId, AddDiagnostic) then
  begin
    RebuildLeftRail;
    RebuildWaterfall;
    UpdateInspectorPanel;
  end;
end;

function THbFacetWaterfall.SetCardState(const ACardId: string;
  AState: THbWaterfallItemState): Boolean;
var
  I, J: Integer;
  Item: THbWaterfallCardData;
  Card: THbWaterfallCard;
  LFound: Boolean;
begin
  Result := False;
  for I := 0 to FItems.Count - 1 do
  begin
    if FItems[I].Id = ACardId then
    begin
      Item := FItems[I];
      Item.State := AState;
      FItems[I] := Item;

      LFound := False;
      if Assigned(FScrollWaterfall) then
        for J := 0 to FScrollWaterfall.ControlCount - 1 do
          if FScrollWaterfall.Controls[J] is THbWaterfallCard then
          begin
            Card := THbWaterfallCard(FScrollWaterfall.Controls[J]);
            if Card.Visible and (Card.Tag = I) then
            begin
              var LVisIdx := FVisibleItemIndices.IndexOf(I);
              if (LVisIdx >= 0) and (LVisIdx < FVisibleRowVisuals.Count) then
                Card.UpdateCard(Item, FMode, THbTheme.Tokens, CurrentPPI, I,
                  OnCardFoldToggleClick, OnCardDetailToggleClick, FVisibleRowVisuals[LVisIdx])
              else
                Card.UpdateCard(Item, FMode, THbTheme.Tokens, CurrentPPI, I,
                  OnCardFoldToggleClick, OnCardDetailToggleClick, FHasHierarchy);
              LFound := True;
              Break;
            end;
          end;
      if not LFound then
        RebuildWaterfall;
      Exit(True);
    end;
  end;
  AddDiagnostic('set-state-miss id=' + ACardId);
end;

function THbFacetWaterfall.UpdateCardTitleAndState(const ACardId, ATitle: string;
  AState: THbWaterfallItemState): Boolean;
var
  I, J, LVisIdx: Integer;
  Item: THbWaterfallCardData;
  Card: THbWaterfallCard;
begin
  I := -1;
  if (FCardIndexById <> nil) and FCardIndexById.TryGetValue(ACardId, I) and
     (I >= 0) and (I < FItems.Count) and (FItems[I].Id = ACardId) then
  else
  begin
    I := -1;
    for J := 0 to FItems.Count - 1 do
      if FItems[J].Id = ACardId then
      begin
        I := J;
        Break;
      end;
  end;
  if I < 0 then
    Exit(False);
  Item := FItems[I];
  if (Item.Title = ATitle) and (Item.State = AState) then
    Exit(True);
  Item.Title := ATitle;
  Item.State := AState;
  FItems[I] := Item;
  if Assigned(FScrollWaterfall) then
    for J := 0 to FScrollWaterfall.ControlCount - 1 do
      if FScrollWaterfall.Controls[J] is THbWaterfallCard then
      begin
        Card := THbWaterfallCard(FScrollWaterfall.Controls[J]);
        if Card.Visible and (Card.Tag = I) then
        begin
          LVisIdx := FVisibleItemIndices.IndexOf(I);
          if (LVisIdx >= 0) and (LVisIdx < FVisibleRowVisuals.Count) then
            Card.UpdateCard(Item, FMode, THbTheme.Tokens, CurrentPPI, I,
              OnCardFoldToggleClick, OnCardDetailToggleClick, FVisibleRowVisuals[LVisIdx])
          else
            Card.UpdateCard(Item, FMode, THbTheme.Tokens, CurrentPPI, I,
              OnCardFoldToggleClick, OnCardDetailToggleClick, FHasHierarchy);
          Exit(True);
        end;
      end;
  Result := True;
end;

function THbFacetWaterfall.UpdateCard(const ACard: THbWaterfallCardData): Boolean;
var
  Idx: Integer;
begin
  Result := False;
  if (FCardIndexById = nil) or (not FCardIndexById.TryGetValue(ACard.Id, Idx)) then
    Exit;
  if (Idx < 0) or (Idx >= FItems.Count) then
    Exit;
  FItems[Idx] := ACard;
  RebuildWaterfall;
  if FSelectedCardId = ACard.Id then
    UpdateInspectorPanel;
  Result := True;
end;

procedure THbFacetWaterfall.ScrollToCard(const ACardId: string);
var
  LTop, LMaxScroll: Integer;
begin
  if (not Assigned(FScrollWaterfall)) or (FViewportEngine = nil) or (Trim(ACardId) = '') then
    Exit;
  if not FViewportEngine.TryGetItemTop(ACardId, LTop) then
    Exit;
  LMaxScroll := Max(0, FViewportEngine.TotalHeight - FScrollWaterfall.ClientHeight);
  FScrollWaterfall.VertScrollBar.Position := EnsureRange(LTop, 0, LMaxScroll);
  SyncVisibleViewport(True);
end;

function THbFacetWaterfall.DiagnosticLines: TArray<string>;
begin
  if FDiagnostics <> nil then
    Result := FDiagnostics.ToArray
  else
    Result := nil;
end;

function THbFacetWaterfall.VisibleCardIds: TArray<string>;
var
  Step, I, K: Integer;
begin
  K := 0;
  SetLength(Result, FItems.Count);
  for Step := 0 to FItems.Count - 1 do
  begin
    if FSortOrder = wsoDescending then
      I := FItems.Count - 1 - Step
    else
      I := Step;
    if IsCardVisible(FItems[I]) then
    begin
      Result[K] := FItems[I].Id;
      Inc(K);
    end;
  end;
  SetLength(Result, K);
end;

function THbFacetWaterfall.CardStateSignals(const ACardId: string;
  out AText: string; out AColor: TColor;
  out AWidth, ATextWidth, ARight: Integer): Boolean;
var
  I, LRight, LOrigin, LAvail: Integer;
  Card: THbWaterfallCard;
begin
  Result := False;
  AText := '';
  AColor := clBlack;
  AWidth := 0;
  ATextWidth := 0;
  ARight := 0;
  if not Assigned(FScrollWaterfall) then
    Exit;

  for I := 0 to FScrollWaterfall.ControlCount - 1 do
  begin
    if not (FScrollWaterfall.Controls[I] is THbWaterfallCard) then
      Continue;
    Card := THbWaterfallCard(FScrollWaterfall.Controls[I]);
    if not Card.Visible then
      Continue;
    if (Card.Tag >= 0) and (Card.Tag < FItems.Count) and
       (FItems[Card.Tag].Id = ACardId) and IsCardVisible(FItems[Card.Tag]) then
    begin
      if Card.GetStateSignal(AText, AColor, AWidth, ATextWidth, LRight) then
      begin
        LOrigin := 0;
        if Assigned(FPnlCenterArea) then
          LOrigin := LOrigin + FPnlCenterArea.Left
        else if Assigned(FPnlLeftRail) then
          LOrigin := LOrigin + FPnlLeftRail.Width;
        if Assigned(FScrollWaterfall) then
          LOrigin := LOrigin + FScrollWaterfall.Left;

        LAvail := Max(120, ClientWidth - LOrigin);
        ARight := LOrigin + Min(LRight, LAvail);
        if (ClientWidth > 0) and (ARight > ClientWidth) then
          ARight := ClientWidth;
        Result := True;
        Exit;
      end;
    end;
  end;
end;

function THbFacetWaterfall.FindVisiblePoolCard(const ACardId: string): THbWaterfallCard;
var
  I: Integer;
  Card: THbWaterfallCard;
begin
  Result := nil;
  if not Assigned(FScrollWaterfall) then
    Exit;
  for I := 0 to FScrollWaterfall.ControlCount - 1 do
  begin
    if not (FScrollWaterfall.Controls[I] is THbWaterfallCard) then
      Continue;
    Card := THbWaterfallCard(FScrollWaterfall.Controls[I]);
    if Card.Visible and (Card.Tag >= 0) and (Card.Tag < FItems.Count) and (FItems[Card.Tag].Id = ACardId) then
      Exit(Card);
  end;
end;

function THbFacetWaterfall.TryGetCardVisualMetrics(const ACardId: string;
  out AHeight: Integer; out ALevelBadgeVisible: Boolean; out AExpanded: Boolean;
  out ACardKind: THbCardKind; out AElevation: Integer;
  out ATextLeft: Integer): Boolean;
var
  Card: THbWaterfallCard;
begin
  Card := FindVisiblePoolCard(ACardId);
  Result := Card <> nil;
  if Result then
  begin
    AHeight := Card.Height;
    ALevelBadgeVisible := Card.IsLevelBadgeVisible;
    AExpanded := FItems[Card.Tag].IsExpanded;
    ACardKind := Card.Kind;
    AElevation := Card.Elevation;
    ATextLeft := Card.TextLeft;
  end
  else
  begin
    AHeight := 0; ALevelBadgeVisible := False; AExpanded := False;
    ACardKind := ckSurface; AElevation := 0; ATextLeft := 0;
  end;
end;

function THbFacetWaterfall.TryGetCardBounds(const ACardId: string;
  out ABounds: TRect): Boolean;
var
  Card: THbWaterfallCard;
begin
  Card := FindVisiblePoolCard(ACardId);
  Result := Card <> nil;
  if Result then ABounds := Card.BoundsRect else ABounds := TRect.Empty;
end;

function THbFacetWaterfall.TryGetCardContainment(const ACardId: string;
  out AFrameRect: TRect; out ABadgeLeft: Integer): Boolean;
var
  Card: THbWaterfallCard;
begin
  AFrameRect := TRect.Empty;
  ABadgeLeft := 0;
  Card := FindVisiblePoolCard(ACardId);
  Result := Assigned(Card);
  if Result then
  begin
    AFrameRect := Card.ContainmentRect;
    ABadgeLeft := Card.BadgeLeft;
  end;
end;

function THbFacetWaterfall.TryGetCardCustomActionMetrics(const ACardId: string;
  ASlotIndex: Integer; out AVisible, AEnabled: Boolean;
  out ACaption, AIconName, AHint: string; out ABounds: TRect): Boolean;
var
  Card: THbWaterfallCard;
begin
  AVisible := False;
  AEnabled := False;
  ACaption := '';
  AIconName := '';
  AHint := '';
  ABounds := TRect.Empty;
  Card := FindVisiblePoolCard(ACardId);
  Result := Assigned(Card) and
    Card.TryGetCustomActionMetrics(ASlotIndex, AVisible, AEnabled, ACaption, AIconName, AHint, ABounds);
end;

function THbFacetWaterfall.TriggerCardCustomAction(const ACardId: string;
  ASlotIndex: Integer): Boolean;
var
  Card: THbWaterfallCard;
begin
  Card := FindVisiblePoolCard(ACardId);
  Result := Assigned(Card) and Card.TriggerCustomAction(ASlotIndex);
end;

procedure THbFacetWaterfall.RebuildLeftRail;
var
  I: Integer;
  Btn: THbButton;
  Facet: THbFacetCategory;
begin
  if FUpdateCount > 0 then
  begin
    FPendingLeftRailRebuild := True;
    Exit;
  end;
  FPendingLeftRailRebuild := False;
  if not Assigned(FPnlLeftRail) then
    Exit;

  var LLockRail := FPnlLeftRail.HandleAllocated;
  if LLockRail then
    FPnlLeftRail.LockDrawing;
  FPnlLeftRail.DisableAlign;
  try
    while FPnlLeftRail.ControlCount > 0 do
      FPnlLeftRail.Controls[0].Free;

    for I := 0 to FFacets.Count - 1 do
    begin
      Facet := FFacets[I];
      Btn := THbButton.Create(FPnlLeftRail);
      Btn.Parent := FPnlLeftRail;
      Btn.Align := alTop;
      Btn.Height := Round(36 * (CurrentPPI / 96.0));
      Btn.Margins.SetBounds(Round(4 * (CurrentPPI / 96.0)), Round(2 * (CurrentPPI / 96.0)), Round(4 * (CurrentPPI / 96.0)), Round(2 * (CurrentPPI / 96.0)));
      Btn.AlignWithMargins := True;

      if Facet.IsFocused then
        Btn.Kind := bkPrimary
      else if Facet.IsExcluded then
        Btn.Kind := bkDanger
      else
        Btn.Kind := bkSoft;

      Btn.Caption := Format('%s (%d)', [Facet.Title, Facet.Count]);
      Btn.Tag := I;
      Btn.Top := I * 1000;
      Btn.OnClick := OnFacetButtonClick;
    end;
  finally
    FPnlLeftRail.EnableAlign;
    if LLockRail then
      FPnlLeftRail.UnlockDrawing;
  end;
end;

procedure THbFacetWaterfall.OnFacetButtonClick(Sender: TObject);
var
  Btn: THbButton;
  Idx: Integer;
begin
  if Sender is THbButton then
  begin
    Btn := THbButton(Sender);
    Idx := Btn.Tag;
    if (Idx >= 0) and (Idx < FFacets.Count) then
      FocusFacet(FFacets[Idx].Id);
  end;
end;

procedure THbFacetWaterfall.OnCardClick(Sender: TObject);
var
  CardIdx: Integer;
begin
  if Sender is THbWaterfallCard then
  begin
    CardIdx := THbWaterfallCard(Sender).Tag;
    if (CardIdx >= 0) and (CardIdx < FItems.Count) then
      SelectCard(FItems[CardIdx].Id);
  end;
end;

procedure THbFacetWaterfall.OnCardFoldToggleClick(Sender: TObject);
var
  CardIdx: Integer;
begin
  if Sender is THbButton then
  begin
    CardIdx := THbButton(Sender).Tag;
    if (CardIdx >= 0) and (CardIdx < FItems.Count) then
      ToggleCardCollapse(FItems[CardIdx].Id);
  end;
end;

procedure THbFacetWaterfall.OnCardDetailToggleClick(Sender: TObject);
var
  CardIdx: Integer;
begin
  if Sender is THbButton then
  begin
    CardIdx := THbButton(Sender).Tag;
    if (CardIdx >= 0) and (CardIdx < FItems.Count) then
    begin
      if FItems[CardIdx].HasChildren then
        ToggleCardCollapse(FItems[CardIdx].Id)
      else
        ToggleCardDetail(FItems[CardIdx].Id);
    end;
  end;
end;

procedure THbFacetWaterfall.HandleCardActionClick(ACardIdx, ASlotIndex: Integer);
var
  Resolved: THbWaterfallCardActions;
begin
  if (ACardIdx < 0) or (ACardIdx >= FItems.Count) then
    Exit;
  if (ASlotIndex < 0) or (ASlotIndex >= HB_WF_CUSTOM_ACTION_COUNT) then
    Exit;
  Resolved := ResolveCardActions(FItems[ACardIdx]);
  if not Resolved[ASlotIndex].IsClickable then
    Exit;
  if Assigned(FOnCardActionClick) then
    FOnCardActionClick(Self, FItems[ACardIdx].Id, ASlotIndex, Resolved[ASlotIndex].ActionId);
end;

procedure THbFacetWaterfall.OnCardAction0Click(Sender: TObject);
begin
  if Sender is THbButton then
    HandleCardActionClick(THbButton(Sender).Tag, 0);
end;

procedure THbFacetWaterfall.OnCardAction1Click(Sender: TObject);
begin
  if Sender is THbButton then
    HandleCardActionClick(THbButton(Sender).Tag, 1);
end;

procedure THbFacetWaterfall.OnOpenLinkClick(Sender: TObject);
var
  Card: THbWaterfallCardData;
begin
  if (FSelectedCardId <> '') and FindCard(FSelectedCardId, Card) and (Card.LinkTarget <> '') then
  begin
    if Assigned(FOnLinkClick) then
      FOnLinkClick(Self, Card.Id, Card.LinkKind, Card.LinkTarget);
  end;
end;

procedure THbFacetWaterfall.OnFullscreenClick(Sender: TObject);
begin
  if FSelectedCardId <> '' then
    PreviewFullscreen(FSelectedCardId);
end;

procedure THbFacetWaterfall.OnWaterfallScroll(Sender: TObject);
begin
  SyncVisibleViewport(False);
end;

procedure THbFacetWaterfall.OnWaterfallResize(Sender: TObject);
begin
  RebuildWaterfall;
end;

procedure THbFacetWaterfall.SyncVisibleViewport(AForceUpdate: Boolean);
var
  ViewportH, ScrollPos: Integer;
  FirstIdx, LastIdx, NeedCount, Slot, ItemIdx: Integer;
  Card: THbWaterfallCard;
  Tokens: THbTokens;
  LLockScroll, HeightAdjusted: Boolean;
  ActualSlotH: Integer;
begin
  if (not Assigned(FScrollWaterfall)) or (FViewportEngine = nil) or (FVisibleItemIndices = nil) then
    Exit;

  if FVisibleItemIndices.Count = 0 then
  begin
    FLastFirstVisIdx := 0;
    FLastLastVisIdx := -1;
    for Slot := 0 to FCardPool.Count - 1 do
      FCardPool[Slot].Visible := False;
    Exit;
  end;

  if FScrollWaterfall.HandleAllocated then
    ViewportH := Max(320, FScrollWaterfall.ClientHeight)
  else
    ViewportH := Max(320, FScrollWaterfall.Height);
  ScrollPos := FScrollWaterfall.VertScrollBar.Position;
  FViewportEngine.GetVisibleRange(ScrollPos, ViewportH, 2, FirstIdx, LastIdx);

  if (not AForceUpdate) and (FirstIdx = FLastFirstVisIdx) and (LastIdx = FLastLastVisIdx) then
    Exit;

  FLastFirstVisIdx := FirstIdx;
  FLastLastVisIdx := LastIdx;
  NeedCount := Max(0, LastIdx - FirstIdx + 1);
  Tokens := THbTheme.Tokens;

  LLockScroll := FScrollWaterfall.HandleAllocated;
  if LLockScroll then
    FScrollWaterfall.LockDrawing;
  FScrollWaterfall.DisableAlign;
  try
    while FCardPool.Count < NeedCount do
    begin
      Card := THbWaterfallCard.Create(FScrollWaterfall);
      Card.Align := alNone;
      Card.Parent := FScrollWaterfall;
      Card.OnClick := OnCardClick;
      FCardPool.Add(Card);
    end;

    HeightAdjusted := False;
    for Slot := 0 to NeedCount - 1 do
    begin
      ItemIdx := FVisibleItemIndices[FirstIdx + Slot];
      Card := FCardPool[Slot];
      Card.Align := alNone;
      var LRowVis: THbWaterfallRowVisual;
      if (FirstIdx + Slot >= 0) and (FirstIdx + Slot < FVisibleRowVisuals.Count) then
        LRowVis := FVisibleRowVisuals[FirstIdx + Slot]
      else
        LRowVis := THbWaterfallRowVisual.DefaultFor(FItems[ItemIdx].Depth, FHasHierarchy);
      Card.UpdateCard(FItems[ItemIdx], FMode, Tokens, CurrentPPI, ItemIdx,
        OnCardFoldToggleClick, OnCardDetailToggleClick, LRowVis);
      Card.UpdateCustomActions(ResolveCardActions(FItems[ItemIdx]), ItemIdx,
        OnCardAction0Click, OnCardAction1Click, FHasCustomActions);
      var LScrollW: Integer;
      if FScrollWaterfall.HandleAllocated then
        LScrollW := FScrollWaterfall.ClientWidth
      else
        LScrollW := FScrollWaterfall.Width;
      var LCardW := Max(200, LScrollW - Card.Margins.Left - Card.Margins.Right);
      Card.SetBounds(
        Card.Margins.Left,
        FViewportEngine.GetItemTop(FirstIdx + Slot) - ScrollPos + Card.Margins.Top,
        LCardW,
        Card.Height);
      Card.RelayoutInnerControls;
      ActualSlotH := Card.Height + Card.Margins.Top + Card.Margins.Bottom;
      if ActualSlotH <> FViewportEngine.GetItemHeight(FirstIdx + Slot) then
      begin
        FViewportEngine.SetItemHeight(FItems[ItemIdx].Id, ActualSlotH);
        HeightAdjusted := True;
      end;
      Card.Visible := True;
    end;
    if HeightAdjusted then
    begin
      for Slot := 0 to NeedCount - 1 do
      begin
        Card := FCardPool[Slot];
        Card.Top := FViewportEngine.GetItemTop(FirstIdx + Slot) - ScrollPos + Card.Margins.Top;
      end;
      FScrollWaterfall.VertScrollBar.Range := FViewportEngine.TotalHeight;
    end;

    for Slot := NeedCount to FCardPool.Count - 1 do
      FCardPool[Slot].Visible := False;
  finally
    FScrollWaterfall.EnableAlign;
    if LLockScroll then
      FScrollWaterfall.UnlockDrawing;
  end;
end;

procedure THbFacetWaterfall.RebuildWaterfall;
var
  TotalH, BaseAvailW: Integer;
  DpiScale: Double;
begin
  if FUpdateCount > 0 then
  begin
    FPendingWaterfallRebuild := True;
    Exit;
  end;
  FPendingWaterfallRebuild := False;
  UpdateHierarchyFlag;
  UpdateCustomActionsFlag;
  UpdateStatusLabel;

  if (not Assigned(FScrollWaterfall)) or (FViewportEngine = nil) or (FVisibleItemIndices = nil) then
    Exit;

  DpiScale := Max(96, CurrentPPI) / 96.0;
  if FScrollWaterfall.HandleAllocated then
    BaseAvailW := FScrollWaterfall.ClientWidth
  else if FScrollWaterfall.Width > 0 then
    BaseAvailW := FScrollWaterfall.Width
  else
    BaseAvailW := Round(640 * DpiScale);

  HbWaterfallBuildRowVisuals(FFacets, FFacetIndexById, FItems, FCardIndexById,
    FVisibleItemIndices, FVisibleRowVisuals, FViewportEngine, FSortOrder,
    FFocusedCategoryId, FGranularity, FHasHierarchy, FHasCustomActions,
    BaseAvailW, CurrentPPI, THbTheme.Tokens);

  TotalH := FViewportEngine.TotalHeight;
  FScrollWaterfall.VertScrollBar.Range := TotalH;
  if FScrollWaterfall.VertScrollBar.Position > TotalH then
    FScrollWaterfall.VertScrollBar.Position := Max(0, TotalH - FScrollWaterfall.ClientHeight);

  SyncVisibleViewport(True);
end;

procedure THbFacetWaterfall.OnModeSecClick(Sender: TObject);
begin
  SetMode(wmSectioned);
end;

procedure THbFacetWaterfall.OnModeTimeClick(Sender: TObject);
begin
  SetMode(wmTimeline);
end;

function THbFacetWaterfall.GetSurfaceId: string;
begin
  if FSurfaceId <> '' then
    Result := FSurfaceId
  else
    Result := 'HbFacetWaterfall';
end;

function THbFacetWaterfall.GetControlId: string;
begin
  if FControlId <> '' then
    Result := FControlId
  else if Name <> '' then
    Result := Name
  else
    Result := 'waterfall_main';
end;

function THbFacetWaterfall.CaptureSnapshot: string;
begin
  Result := HbWaterfallCaptureSnapshot(GetSurfaceId, GetControlId, FMode,
    FGranularity, FFocusedCategoryId, FSelectedCardId, FFacets, FItems, FDataState);
end;

procedure THbFacetWaterfall.RestoreSnapshot(const APayload: string);
begin
  FRestoreNotice := '';
  if HbWaterfallRestoreSnapshot(APayload, FMode, FGranularity,
       FFocusedCategoryId, FSelectedCardId, FFacets, FItems, FDataState) then
  begin
    FRestoreNotice := '已为您恢复上次推演进度';
    RebuildLeftRail;
    RebuildWaterfall;
    UpdateInspectorPanel;
  end;
end;

end.
