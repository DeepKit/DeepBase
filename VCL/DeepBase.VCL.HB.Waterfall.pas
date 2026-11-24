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
  /// Card display order inside THbFacetWaterfall: ascending (1..N) or descending (N..1).
  /// </summary>
  THbWaterfallSortOrder = (wsoAscending, wsoDescending);

  /// <summary>
  /// Internal high-performance flicker-free subpanel with clipped children.
  /// </summary>
  THbWaterfallSubPanel = class(THbCustomControl, IHbSurfaceProvider)
  private
    FUseCustomBg: Boolean;
    FCustomBg: TAlphaColor;
    FCornerRadiusDip: Integer;
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure WMEraseBkgnd(var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure SetBadgeSurface(AColor: TAlphaColor; ARadiusDip: Integer = 6);
    function GetSurfaceColor: TAlphaColor; override;
    property UseCustomBg: Boolean read FUseCustomBg;
    property CustomBg: TAlphaColor read FCustomBg;
  end;

  /// <summary>
  /// Internal high-performance flicker-free scrollbox with clipped children.
  /// </summary>
  THbWaterfallScrollBox = class(TScrollBox, IHbSurfaceProvider)
  private
    FOnViewportScroll: TNotifyEvent;
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure WMEraseBkgnd(var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
    procedure WMVScroll(var Message: TWMVScroll); message WM_VSCROLL;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer;
      MousePos: TPoint): Boolean; override;
    procedure PaintWindow(DC: HDC); override;
  public
    constructor Create(AOwner: TComponent); override;
    function GetSurfaceColor: TAlphaColor;
    property OnViewportScroll: TNotifyEvent read FOnViewportScroll write FOnViewportScroll;
  end;

  /// <summary>
  /// Strongly-typed child card widget inside THbFacetWaterfall.
  /// </summary>
  THbWaterfallCard = class(THbCard)
  private
    FPnlBadge: THbWaterfallSubPanel;
    FLblBadge: TLabel;
    FBtnFold: THbButton;
    FBtnDetail: THbButton;
    FLblTitle: TLabel;
    FLblSummary: TLabel;
    FLblDetails: TLabel;
    FLblStateBadge: TLabel;
    FStateText: string;
    FStateColor: TColor;
    FStateWidth, FStateTextWidth, FStateRight: Integer;
    FLastPPI: Integer;
    FLastIsExpanded: Boolean;
    procedure RelayoutInnerControls;
  protected
    procedure Resize; override;
  public
    constructor Create(AOwner: TComponent); override;
    function GetStateSignal(out AText: string; out AColor: TColor;
      out AWidth, ATextWidth, ARight: Integer): Boolean;
    function GetLevelBadgeVisual(out ABgColor: TAlphaColor; out AFgColor: TColor): Boolean;
    procedure UpdateCard(const AItem: THbWaterfallCardData; AMode: THbWaterfallMode;
      const ATokens: THbTokens; APPI: Integer; AIndex: Integer;
      AOnFold, AOnDetail: TNotifyEvent);
  end;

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
    FFocusedCategoryId: string;
    FSelectedCardId: string;
    FGranularity: THbGranularity;
    FOnFilterChanged: THbFacetFilterEvent;
    FOnCardSelected: THbCardSelectEvent;
    FOnLinkClick: THbCardLinkEvent;
    FDataState: THbDataState;
    FDiagnostics: TList<string>;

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
    procedure SetGranularity(Value: THbGranularity);
    procedure RebuildLeftRail;
    procedure RebuildWaterfall;
    procedure SyncVisibleViewport(AForceUpdate: Boolean);
    procedure OnWaterfallScroll(Sender: TObject);
    procedure UpdateInspectorPanel;
    procedure OnFacetButtonClick(Sender: TObject);
    procedure OnModeSecClick(Sender: TObject);
    procedure OnModeTimeClick(Sender: TObject);
    procedure OnSortOrderClick(Sender: TObject);
    procedure OnCardClick(Sender: TObject);
    procedure OnCardDetailToggleClick(Sender: TObject);
    procedure OnCardFoldToggleClick(Sender: TObject);
    procedure OnOpenLinkClick(Sender: TObject);
    procedure OnFullscreenClick(Sender: TObject);
    function MaxDepthForGranularity(AGranularity: THbGranularity): Integer;
    procedure SetDataState(const Value: THbDataState);
    function GetStatusText: string;
    procedure UpdateStatusLabel;
    procedure AddDiagnostic(const ALine: string);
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
    procedure SelectCard(const ACardId: string);
    procedure PreviewFullscreen(const ACardId: string);

    function FindCard(const ACardId: string; out ACard: THbWaterfallCardData): Boolean;
    function IsCardVisible(const ACard: THbWaterfallCardData): Boolean;
    function IsCategoryVisible(const ACategoryId: string): Boolean;
    function GetVisibleCardCount: Integer;

    procedure ReplaceCards(const ACards: TArray<THbWaterfallCardData>);
    function SetCardState(const ACardId: string; AState: THbWaterfallItemState): Boolean;
    function DiagnosticLines: TArray<string>;
    function VisibleCardIds: TArray<string>;
    function CardStateSignals(const ACardId: string; out AText: string;
      out AColor: TColor; out AWidth, ATextWidth, ARight: Integer): Boolean;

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
    property Mode: THbWaterfallMode read FMode write SetMode default wmSectioned;
    property SortOrder: THbWaterfallSortOrder read FSortOrder write SetSortOrder default wsoAscending;
    property Granularity: THbGranularity read FGranularity write SetGranularity default gMedium;
    property OnFilterChanged: THbFacetFilterEvent read FOnFilterChanged write FOnFilterChanged;
    property OnCardSelected: THbCardSelectEvent read FOnCardSelected write FOnCardSelected;
    property OnLinkClick: THbCardLinkEvent read FOnLinkClick write FOnLinkClick;
  end;

implementation

uses
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  DeepBase.VCL.HB.RenderInfra;

function JsonStr(AObj: TJSONObject; const AName: string): string;
var
  V: TJSONValue;
begin
  Result := '';
  if AObj = nil then
    Exit;
  V := AObj.Values[AName];
  if V <> nil then
    Result := V.Value;
end;

function JsonBool(AObj: TJSONObject; const AName: string; ADefault: Boolean): Boolean;
var
  V: TJSONValue;
begin
  Result := ADefault;
  if AObj = nil then
    Exit;
  V := AObj.Values[AName];
  if V is TJSONBool then
    Result := TJSONBool(V).AsBoolean;
end;

function JsonInt64(AObj: TJSONObject; const AName: string; ADefault: Int64): Int64;
var
  V: TJSONValue;
begin
  Result := ADefault;
  if AObj = nil then
    Exit;
  V := AObj.Values[AName];
  if V is TJSONNumber then
    Result := TJSONNumber(V).AsInt64;
end;

function DataStateKindToText(AKind: THbDataStateKind): string;
begin
  case AKind of
    dskUnloaded: Result := 'dskUnloaded';
    dskEmptyRecords: Result := 'dskEmptyRecords';
    dskUnsupportedSource: Result := 'dskUnsupportedSource';
    dskFetchFailed: Result := 'dskFetchFailed';
    dskVerifiedEmpty: Result := 'dskVerifiedEmpty';
    dskUnknown: Result := 'dskUnknown';
    dskHasData: Result := 'dskHasData';
  else
    Result := 'dskUnknown';
  end;
end;

function TextToDataStateKind(const AStr: string): THbDataStateKind;
begin
  if AStr = 'dskUnloaded' then Result := dskUnloaded
  else if AStr = 'dskEmptyRecords' then Result := dskEmptyRecords
  else if AStr = 'dskUnsupportedSource' then Result := dskUnsupportedSource
  else if AStr = 'dskFetchFailed' then Result := dskFetchFailed
  else if AStr = 'dskVerifiedEmpty' then Result := dskVerifiedEmpty
  else if AStr = 'dskHasData' then Result := dskHasData
  else Result := dskUnknown;
end;

function QualificationToText(AQualification: THbCountQualification): string;
begin
  case AQualification of
    cqExact: Result := 'cqExact';
    cqEstimated: Result := 'cqEstimated';
    cqAtLeast: Result := 'cqAtLeast';
    cqUnknown: Result := 'cqUnknown';
  else
    Result := 'cqUnknown';
  end;
end;

function TextToQualification(const AStr: string): THbCountQualification;
begin
  if AStr = 'cqExact' then Result := cqExact
  else if AStr = 'cqEstimated' then Result := cqEstimated
  else if AStr = 'cqAtLeast' then Result := cqAtLeast
  else Result := cqUnknown;
end;

{ THbWaterfallSubPanel }

constructor THbWaterfallSubPanel.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  // Parent THbFacetWaterfall is already DoubleBuffered; nested DB bitmaps
  // realloc on every resize and dominate Gate #5 Form.Update cost.
  DoubleBuffered := False;
  ControlStyle := [csAcceptsControls, csCaptureMouse, csOpaque];
end;

procedure THbWaterfallSubPanel.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.Style := Params.Style or WS_CLIPCHILDREN or WS_CLIPSIBLINGS;
  Params.WindowClass.Style := Params.WindowClass.Style and not (CS_HREDRAW or CS_VREDRAW);
end;

procedure THbWaterfallSubPanel.WMEraseBkgnd(var Message: TWMEraseBkgnd);
begin
  Message.Result := 1;
end;

procedure THbWaterfallSubPanel.SetBadgeSurface(AColor: TAlphaColor; ARadiusDip: Integer);
begin
  FUseCustomBg := True;
  FCustomBg := AColor;
  FCornerRadiusDip := Max(0, ARadiusDip);
  Color := AlphaColorToColor(AColor);
  Invalidate;
end;

procedure THbWaterfallSubPanel.Paint;
var
  DC: HDC;
  Scope: THbPaintScope;
  ParentBg: TAlphaColor;
begin
  DC := Canvas.Handle;
  SelectObject(DC, GetStockObject(DC_BRUSH));
  if not FUseCustomBg then
  begin
    SetDCBrushColor(DC, ColorToRGB(AlphaColorToColor(THbTheme.Tokens.Surface)));
    Winapi.Windows.FillRect(DC, ClientRect, GetStockObject(DC_BRUSH));
    Exit;
  end;

  // Fill parent card surface first so rounded badge corners have zero rectangular bleed.
  ParentBg := GetContainerBgColor;
  SetDCBrushColor(DC, ColorToRGB(AlphaColorToColor(ParentBg)));
  Winapi.Windows.FillRect(DC, ClientRect, GetStockObject(DC_BRUSH));

  Scope := THbPaintScope.BeginPaint(Canvas, ClientRect);
  try
    HbDrawWebRoundedSurface(Scope.Graphics,
      MakeRect(0.5, 0.5, Max(1.0, Width - 1.0), Max(1.0, Height - 1.0)),
      ScaleDIP(FCornerRadiusDip), FCustomBg, TAlphaColors.Null, 0, THbTheme.IsDarkSurface);
  finally
    Scope.EndPaint;
  end;
end;

function THbWaterfallSubPanel.GetSurfaceColor: TAlphaColor;
begin
  if FUseCustomBg then
    Result := FCustomBg
  else
    Result := THbTheme.Tokens.Surface;
end;

{ THbWaterfallScrollBox }

constructor THbWaterfallScrollBox.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  // Nested double-buffer bitmaps realloc on resize; parent waterfall owns DB.
  DoubleBuffered := False;
  ControlStyle := ControlStyle + [csOpaque] - [csParentBackground];
  BorderStyle := bsNone;
end;

procedure THbWaterfallScrollBox.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.Style := Params.Style or WS_CLIPCHILDREN or WS_CLIPSIBLINGS;
  Params.WindowClass.Style := Params.WindowClass.Style and not (CS_HREDRAW or CS_VREDRAW);
end;

procedure THbWaterfallScrollBox.WMEraseBkgnd(var Message: TWMEraseBkgnd);
begin
  Message.Result := 1;
end;

procedure THbWaterfallScrollBox.WMVScroll(var Message: TWMVScroll);
begin
  inherited;
  if Assigned(FOnViewportScroll) then
    FOnViewportScroll(Self);
end;

function THbWaterfallScrollBox.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer;
  MousePos: TPoint): Boolean;
var
  NewPos: Integer;
begin
  Result := inherited DoMouseWheel(Shift, WheelDelta, MousePos);
  if not Result then
  begin
    NewPos := VertScrollBar.Position - (WheelDelta div 2);
    if NewPos < 0 then
      NewPos := 0
    else if NewPos > VertScrollBar.Range - ClientHeight then
      NewPos := Max(0, VertScrollBar.Range - ClientHeight);
    if NewPos <> VertScrollBar.Position then
    begin
      VertScrollBar.Position := NewPos;
      Result := True;
    end;
  end;
  if Assigned(FOnViewportScroll) then
    FOnViewportScroll(Self);
end;

procedure THbWaterfallScrollBox.PaintWindow(DC: HDC);
var
  R: TRect;
begin
  SelectObject(DC, GetStockObject(DC_BRUSH));
  SetDCBrushColor(DC, ColorToRGB(AlphaColorToColor(THbTheme.Tokens.Surface)));
  R := ClientRect;
  Winapi.Windows.FillRect(DC, R, GetStockObject(DC_BRUSH));
end;

function THbWaterfallScrollBox.GetSurfaceColor: TAlphaColor;
begin
  Result := THbTheme.Tokens.Surface;
end;

{ THbWaterfallCard }

constructor THbWaterfallCard.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  // Card base already DoubleBuffered; keep a single buffer layer under scroll host.
  DoubleBuffered := False;
  Align := alTop;
  AlignWithMargins := True;

  FPnlBadge := THbWaterfallSubPanel.Create(Self);
  FPnlBadge.Parent := Self;

  FLblBadge := TLabel.Create(FPnlBadge);
  FLblBadge.Parent := FPnlBadge;
  FLblBadge.Align := alClient;
  FLblBadge.Alignment := taCenter;
  FLblBadge.Layout := tlCenter;
  FLblBadge.Font.Style := [fsBold];
  FLblBadge.Transparent := True;

  FBtnFold := THbButton.Create(Self);
  FBtnFold.Parent := Self;
  FBtnFold.Kind := bkGhost;

  // Fixed compact top-right toggle button (never stretches vertically when card expands)
  FBtnDetail := THbButton.Create(Self);
  FBtnDetail.Parent := Self;
  FBtnDetail.Kind := bkSoft;
  FBtnDetail.Pill := True;
  FBtnDetail.Anchors := [akTop, akRight];

  FLblTitle := TLabel.Create(Self);
  FLblTitle.Parent := Self;
  FLblTitle.AutoSize := False;
  FLblTitle.Transparent := True;
  FLblTitle.EllipsisPosition := epEndEllipsis;
  FLblTitle.Font.Style := [fsBold];

  FLblSummary := TLabel.Create(Self);
  FLblSummary.Parent := Self;
  FLblSummary.AutoSize := False;
  FLblSummary.Transparent := True;
  FLblSummary.EllipsisPosition := epEndEllipsis;

  FLblDetails := TLabel.Create(Self);
  FLblDetails.Parent := Self;
  FLblDetails.AutoSize := False;
  FLblDetails.Transparent := True;
  FLblDetails.WordWrap := True;

  FLblStateBadge := TLabel.Create(Self);
  FLblStateBadge.Parent := Self;
  FLblStateBadge.AutoSize := False;
  FLblStateBadge.Alignment := taCenter;
  FLblStateBadge.Layout := tlCenter;
  FLblStateBadge.Font.Style := [fsBold];
  FLblStateBadge.Transparent := False;
  FLblStateBadge.Visible := False;
  FLastPPI := 96;
  FLastIsExpanded := False;
end;

function THbWaterfallCard.GetLevelBadgeVisual(out ABgColor: TAlphaColor; out AFgColor: TColor): Boolean;
begin
  Result := Assigned(FPnlBadge) and Assigned(FLblBadge) and FPnlBadge.UseCustomBg;
  if Result then
  begin
    ABgColor := FPnlBadge.CustomBg;
    AFgColor := FLblBadge.Font.Color;
  end
  else
  begin
    ABgColor := TAlphaColors.Null;
    AFgColor := clNone;
  end;
end;

procedure THbWaterfallCard.Resize;
begin
  inherited;
  RelayoutInnerControls;
end;

procedure THbWaterfallCard.RelayoutInnerControls;
var
  DpiScale: Double;
  CardW, BtnW, BtnH, PadR, TextLeft, TitleRightLimit, BodyW: Integer;
  BadgeW, BadgeH, BadgeLeft, ParentW: Integer;
  LFontStyle: Integer;
  LMeasured: TSize;
  DetailTop, DetailH: Integer;
begin
  if not Assigned(FBtnDetail) then
    Exit;
  DpiScale := Max(96, FLastPPI) / 96.0;
  ParentW := 0;
  if Parent <> nil then
    ParentW := Parent.ClientWidth;
  CardW := Width;
  if (CardW <= 0) and (ParentW > 0) then
    CardW := Max(240, ParentW - Margins.Left - Margins.Right);
  if CardW <= 0 then
    CardW := Round(480 * DpiScale);

  BtnW := Round(32 * DpiScale);
  BtnH := Round(26 * DpiScale);
  PadR := Round(12 * DpiScale);
  FBtnDetail.SetBounds(Max(Round(72 * DpiScale), CardW - BtnW - PadR), Round(11 * DpiScale), BtnW, BtnH);

  TextLeft := Round(46 * DpiScale);
  if Assigned(FBtnFold) and FBtnFold.Visible then
    TextLeft := Round(72 * DpiScale);

  TitleRightLimit := FBtnDetail.Left - Round(10 * DpiScale);
  if Assigned(FLblStateBadge) and FLblStateBadge.Visible then
  begin
    BadgeW := FLblStateBadge.Width;
    BadgeH := FLblStateBadge.Height;
    BadgeLeft := Max(TextLeft + Round(60 * DpiScale), FBtnDetail.Left - BadgeW - Round(8 * DpiScale));
    FLblStateBadge.SetBounds(BadgeLeft, Round(12 * DpiScale), BadgeW, BadgeH);
    FStateRight := Margins.Left + FLblStateBadge.Left + FLblStateBadge.Width;
    if (ParentW > 0) and (FStateRight > ParentW) then
    begin
      FLblStateBadge.Left := Max(0, FLblStateBadge.Left - (FStateRight - ParentW));
      FStateRight := Margins.Left + FLblStateBadge.Left + FLblStateBadge.Width;
    end;
    TitleRightLimit := FLblStateBadge.Left - Round(8 * DpiScale);
  end;

  if Assigned(FLblTitle) then
    FLblTitle.SetBounds(TextLeft, Round(12 * DpiScale), Max(Round(80 * DpiScale), TitleRightLimit - TextLeft), Round(24 * DpiScale));

  BodyW := Max(Round(100 * DpiScale), FBtnDetail.Left - TextLeft - Round(10 * DpiScale));
  if Assigned(FLblSummary) then
    FLblSummary.SetBounds(TextLeft, Round(44 * DpiScale), BodyW, Round(24 * DpiScale));

  if FLastIsExpanded and Assigned(FLblDetails) and FLblDetails.Visible then
  begin
    DetailTop := Round(76 * DpiScale);
    LFontStyle := 0;
    if fsBold in FLblDetails.Font.Style then LFontStyle := LFontStyle or 1;
    if fsItalic in FLblDetails.Font.Style then LFontStyle := LFontStyle or 2;
    LMeasured := THbTextMeasureCache.MeasureText(0, FLblDetails.Caption,
      FLblDetails.Font.Name, Abs(FLblDetails.Font.Height), LFontStyle, BodyW, True);
    DetailH := Max(Round(42 * DpiScale), LMeasured.cy + Round(12 * DpiScale));
    FLblDetails.SetBounds(TextLeft, DetailTop, BodyW, DetailH);
    var DesiredH := Max(Round(138 * DpiScale), DetailTop + DetailH + Round(16 * DpiScale));
    if Height <> DesiredH then
      Height := DesiredH;
  end;
end;

procedure THbWaterfallCard.UpdateCard(const AItem: THbWaterfallCardData;
  AMode: THbWaterfallMode; const ATokens: THbTokens; APPI: Integer; AIndex: Integer;
  AOnFold, AOnDetail: TNotifyEvent);
var
  DpiScale: Double;
  IndentPx, CardHeightPx: Integer;
  TitleStr, DetailTextStr: string;
  LStateText: string;
  LStateColor, LStateFg: TColor;
  LStateAlpha: TAlphaColor;
  LTextW, LBadgeW, LBadgeH, LBadgeRight, LBadgeLeft, LParentW: Integer;
  LFontStyle: Integer;
  LMeasured: TSize;
begin
  FLastPPI := Max(96, APPI);
  FLastIsExpanded := AItem.IsExpanded;
  DpiScale := FLastPPI / 96.0;
  Tag := AIndex;

  // 1. Exact 28px Indentation per depth level
  IndentPx := AItem.Depth * Round(28 * DpiScale);

  // 2. Dynamic card height when DetailText is expanded
  if AItem.IsExpanded then
    CardHeightPx := Round(142 * DpiScale)
  else
    CardHeightPx := Round(82 * DpiScale);

  Height := CardHeightPx;
  Margins.SetBounds(Round(8 * DpiScale) + IndentPx,
                    Round(5 * DpiScale),
                    Round(8 * DpiScale),
                    Round(5 * DpiScale));

  // 3. Setup 28px numeric level badge with real level color + luminance-adaptive contrast
  var LBadgeAlpha := ATokens.GetLevelColor(AItem.Depth);
  FPnlBadge.Left := Round(10 * DpiScale);
  FPnlBadge.Top := Round(12 * DpiScale);
  FPnlBadge.Width := Round(26 * DpiScale);
  FPnlBadge.Height := Round(26 * DpiScale);
  FPnlBadge.SetBadgeSurface(LBadgeAlpha, 6);
  FLblBadge.Caption := IntToStr(AItem.Depth);
  FLblBadge.Font.Name := ATokens.FontFamily;
  FLblBadge.Font.Height := -MulDiv(9, FLastPPI, 72);
  if RelativeLuminance(LBadgeAlpha) > 0.42 then
    FLblBadge.Font.Color := AlphaColorToColor($FF0F172A)
  else
    FLblBadge.Font.Color := clWhite;

  // 4. Setup fold button
  FBtnFold.Left := Round(42 * DpiScale);
  FBtnFold.Top := Round(13 * DpiScale);
  FBtnFold.Width := Round(24 * DpiScale);
  FBtnFold.Height := Round(24 * DpiScale);
  FBtnFold.Tag := AIndex;
  FBtnFold.OnClick := AOnFold;
  if AItem.HasChildren then
  begin
    FBtnFold.Visible := True;
    if AItem.Collapsed then
      FBtnFold.Caption := '▶'
    else
      FBtnFold.Caption := '▼';
  end
  else
    FBtnFold.Visible := False;

  // 5. Setup compact fixed-size detail toggle button (never stretches with card height)
  FBtnDetail.Tag := AIndex;
  FBtnDetail.OnClick := AOnDetail;
  FBtnDetail.Kind := bkSoft;
  if AItem.IsExpanded then
    FBtnDetail.Caption := '▴'
  else
    FBtnDetail.Caption := '▾';

  LStateAlpha := ATokens.Primary;
  case AItem.State of
    wisActive:
      begin
        LStateText := '当前';
        LStateAlpha := ATokens.Primary;
      end;
    wisCompleted:
      begin
        LStateText := '完成';
        LStateAlpha := ATokens.Success;
      end;
    wisWarning:
      begin
        LStateText := '警告';
        LStateAlpha := ATokens.Warning;
      end;
    wisBlocked:
      begin
        LStateText := '堵住';
        LStateAlpha := ATokens.Danger;
      end;
    wisDiscarded:
      begin
        LStateText := '丢弃';
        LStateAlpha := ATokens.InkMuted;
      end;
    wisNormal:
      begin
        LStateText := '';
        FStateText := '';
        FLblStateBadge.Visible := False;
      end;
  end;

  if LStateText <> '' then
  begin
    LStateColor := AlphaColorToColor(LStateAlpha);
    if RelativeLuminance(LStateAlpha) > 0.42 then
      LStateFg := AlphaColorToColor($FF0F172A)
    else
      LStateFg := clWhite;

    FLblStateBadge.Caption := LStateText;
    FLblStateBadge.Color := LStateColor;
    FLblStateBadge.Font.Name := ATokens.FontFamily;
    FLblStateBadge.Font.Color := LStateFg;
    FLblStateBadge.Font.Height := -MulDiv(9, FLastPPI, 72);

    LFontStyle := 0;
    if fsBold in FLblStateBadge.Font.Style then LFontStyle := LFontStyle or 1;
    if fsItalic in FLblStateBadge.Font.Style then LFontStyle := LFontStyle or 2;
    LMeasured := THbTextMeasureCache.MeasureText(0, LStateText,
      FLblStateBadge.Font.Name, Abs(FLblStateBadge.Font.Height), LFontStyle, 0, False);
    LTextW := LMeasured.cx;

    LBadgeW := Max(Round(44 * DpiScale), LTextW + Round(16 * DpiScale));
    LBadgeH := Round(22 * DpiScale);
    LParentW := 0;
    if Parent <> nil then
      LParentW := Parent.ClientWidth;
    if LParentW <= 0 then
      LParentW := Max(Width, 400);

    LBadgeRight := Max(LBadgeW + Round(8 * DpiScale),
      LParentW - Round(52 * DpiScale) - Margins.Left - Margins.Right);
    LBadgeLeft := Max(Round(68 * DpiScale), LBadgeRight - LBadgeW);
    FLblStateBadge.SetBounds(LBadgeLeft, Round(12 * DpiScale), LBadgeW, LBadgeH);

    FStateRight := Margins.Left + FLblStateBadge.Left + FLblStateBadge.Width;
    if FStateRight > LParentW then
    begin
      FLblStateBadge.Left := Max(0, FLblStateBadge.Left - (FStateRight - LParentW));
      FStateRight := Margins.Left + FLblStateBadge.Left + FLblStateBadge.Width;
    end;

    FLblStateBadge.Visible := True;
    FStateText := LStateText;
    FStateColor := LStateColor;
    FStateWidth := FLblStateBadge.Width;
    FStateTextWidth := LTextW;
  end;

  // 6. Title and Summary Text with theme-contrast ink & comfortable typography
  if AMode = wmTimeline then
  begin
    Kind := ckOutline;
    Radius := rsS;
    if AItem.TimestampStr <> '' then
      TitleStr := '• [' + AItem.TimestampStr + '] ' + AItem.Title
    else
      TitleStr := '• ' + AItem.Title;
  end
  else
  begin
    Kind := ckSurface;
    Radius := rsM;
    TitleStr := '[' + AItem.CategoryTitle + '] ' + AItem.Title;
  end;

  FLblTitle.Font.Name := ATokens.FontFamily;
  FLblTitle.Font.Height := -MulDiv(10, FLastPPI, 72);
  FLblTitle.Font.Style := [fsBold];
  FLblTitle.Font.Color := AlphaColorToColor(ATokens.Ink);
  FLblTitle.Caption := TitleStr;

  FLblSummary.Font.Name := ATokens.FontFamily;
  FLblSummary.Font.Height := -MulDiv(9, FLastPPI, 72);
  FLblSummary.Font.Style := [];
  FLblSummary.Font.Color := AlphaColorToColor(ATokens.InkMuted);
  FLblSummary.Caption := AItem.SummaryText;

  // 7. Expanded Details Area (wrapped, high-contrast ink, readable line break for quote)
  if AItem.IsExpanded then
  begin
    FLblDetails.Visible := True;
    FLblDetails.Font.Name := ATokens.FontFamily;
    FLblDetails.Font.Height := -MulDiv(9, FLastPPI, 72);
    FLblDetails.Font.Style := [];
    FLblDetails.Font.Color := AlphaColorToColor(ATokens.Ink);
    DetailTextStr := '详情：' + AItem.DetailText;
    if AItem.QuoteSource <> '' then
      DetailTextStr := DetailTextStr + sLineBreak + sLineBreak + '引用：' + AItem.QuoteSource;
    FLblDetails.Caption := DetailTextStr;
  end
  else
    FLblDetails.Visible := False;

  RelayoutInnerControls;
end;

function THbWaterfallCard.GetStateSignal(out AText: string; out AColor: TColor;
  out AWidth, ATextWidth, ARight: Integer): Boolean;
begin
  Result := FStateText <> '';
  AText := FStateText;
  AColor := FStateColor;
  AWidth := FStateWidth;
  ATextWidth := FStateTextWidth;
  ARight := FStateRight;
end;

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
var
  VisCount: Integer;
  LBase: string;
begin
  if not Assigned(FLblStatus) then
    Exit;

  VisCount := GetVisibleCardCount;
  if FFocusedCategoryId <> '' then
    LBase := '正向聚焦: ' + FFocusedCategoryId + ' (共 ' + IntToStr(VisCount) + ' 项)'
  else
    LBase := '瀑布信息流 (共 ' + IntToStr(VisCount) + ' 项有效)';

  case FDataState.Kind of
    dskUnloaded: FLblStatus.Caption := 'Unloaded | ' + LBase;
    dskEmptyRecords: FLblStatus.Caption := 'EmptyRecords | ' + LBase;
    dskUnsupportedSource: FLblStatus.Caption := 'UnsupportedSource | ' + FDataState.ErrorReason + ' | ' + LBase;
    dskFetchFailed: FLblStatus.Caption := 'FetchFailed: ' + FDataState.ErrorReason + ' | ' + LBase;
    dskVerifiedEmpty: FLblStatus.Caption := 'VerifiedEmpty (' + FDataState.VerifiedEmptyBasis + ') | ' + LBase;
    dskUnknown: FLblStatus.Caption := 'Unknown | ' + LBase;
    dskHasData: FLblStatus.Caption := LBase;
  end;
end;

procedure THbFacetWaterfall.AddDiagnostic(const ALine: string);
begin
  if FDiagnostics <> nil then
    FDiagnostics.Add(ALine);
end;

{ THbFacetWaterfall }

constructor THbFacetWaterfall.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 1024;
  Height := 580;
  FFacetWidth := 220;
  FInspectorWidth := 260;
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
  FCardPool := TList<THbWaterfallCard>.Create;
  FLastFirstVisIdx := -1;
  FLastLastVisIdx := -1;
  FUpdateCount := 0;
  FPendingLeftRailRebuild := False;
  FPendingWaterfallRebuild := False;
  FDataState := THbDataState.CreateUnloaded('waterfall');
  FDiagnostics := TList<string>.Create;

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
  FScrollWaterfall.VertScrollBar.Tracking := True;
  FScrollWaterfall.OnViewportScroll := OnWaterfallScroll;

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

  if Assigned(FPnlLeftRail) then
    FPnlLeftRail.Width := Round(FFacetWidth * LScale);

  if Assigned(FPnlRightInspector) then
    if FPnlRightInspector.Visible then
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

function THbFacetWaterfall.MaxDepthForGranularity(AGranularity: THbGranularity): Integer;
begin
  case AGranularity of
    gCoarsest: Result := 0;
    gCoarse:   Result := 1;
    gMedium:   Result := 2;
    gFine:     Result := 3;
    gFiner:    Result := 4;
    gFinest:   Result := 999;
  else
    Result := 2;
  end;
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
var
  Card: THbWaterfallCardData;
  ParentCard: THbWaterfallCardData;
  I: Integer;
  CalculatedDepth: Integer;
begin
  Card.Id := AId;
  Card.CategoryId := ACatId;
  Card.CategoryTitle := ACatTitle;
  Card.Title := ATitle;
  Card.SummaryText := ASummary;
  Card.DetailText := ADetails;
  Card.QuoteSource := AQuote;
  Card.TimestampStr := '';
  Card.State := AState;
  Card.BadgeTone := ABadgeTone;
  Card.IsExpanded := False;
  Card.ParentId := AParentId;
  Card.Collapsed := False;
  Card.HasChildren := False;
  Card.LinkKind := ALinkKind;
  Card.LinkTarget := ALinkTarget;
  SetLength(Card.Properties, Length(AProperties));
  for I := 0 to High(AProperties) do
    Card.Properties[I] := AProperties[I];
  Card.Tag := 0;

  // Resolve Depth
  if ADepth >= 0 then
    Card.Depth := ADepth
  else if AParentId <> '' then
  begin
    CalculatedDepth := 1;
    if FindCard(AParentId, ParentCard) then
      CalculatedDepth := ParentCard.Depth + 1;
    Card.Depth := CalculatedDepth;
  end
  else
    Card.Depth := 0;

  // Mark parent has children via O(1) hash lookup with fallback
  if AParentId <> '' then
  begin
    if (FCardIndexById <> nil) and FCardIndexById.TryGetValue(AParentId, I) and
       (I >= 0) and (I < FItems.Count) and (FItems[I].Id = AParentId) then
    begin
      ParentCard := FItems[I];
      ParentCard.HasChildren := True;
      FItems[I] := ParentCard;
    end
    else
    begin
      for I := 0 to FItems.Count - 1 do
      begin
        if FItems[I].Id = AParentId then
        begin
          ParentCard := FItems[I];
          ParentCard.HasChildren := True;
          FItems[I] := ParentCard;
          if FCardIndexById <> nil then
            FCardIndexById.AddOrSetValue(AParentId, I);
          Break;
        end;
      end;
    end;
  end;

  I := FItems.Add(Card);
  if FCardIndexById <> nil then
    FCardIndexById.AddOrSetValue(Card.Id, I);
  RebuildWaterfall;
end;

function THbFacetWaterfall.FindCard(const ACardId: string; out ACard: THbWaterfallCardData): Boolean;
var
  I: Integer;
begin
  if (FCardIndexById <> nil) and FCardIndexById.TryGetValue(ACardId, I) and
     (I >= 0) and (I < FItems.Count) and (FItems[I].Id = ACardId) then
  begin
    ACard := FItems[I];
    Exit(True);
  end;
  Result := False;
  for I := 0 to FItems.Count - 1 do
  begin
    if FItems[I].Id = ACardId then
    begin
      if FCardIndexById <> nil then
        FCardIndexById.AddOrSetValue(ACardId, I);
      ACard := FItems[I];
      Exit(True);
    end;
  end;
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
var
  Card: THbWaterfallCardData;
  I: Integer;
begin
  if (FSelectedCardId <> '') and FindCard(FSelectedCardId, Card) and
     ((Card.LinkTarget <> '') or (Length(Card.Properties) > 0)) then
  begin
    FPnlRightInspector.Visible := True;
    FPnlRightInspector.Width := Round(FInspectorWidth * (CurrentPPI / 96.0));
    FLblInspTitle.Caption := Card.Title;
    FLblInspDepth.Caption := Format('层级: L%d (深度 %d)', [Card.Depth, Card.Depth]);

    if Card.LinkTarget <> '' then
    begin
      FLblInspLink.Caption := '资源: ' + Card.LinkTarget;
      FBtnOpenLink.Visible := True;
    end
    else
    begin
      FLblInspLink.Caption := '资源链接: 无';
      FBtnOpenLink.Visible := False;
    end;

    FMemoProperties.Lines.Clear;
    for I := 0 to High(Card.Properties) do
      FMemoProperties.Lines.Add(Format('%s: %s', [Card.Properties[I].Key, Card.Properties[I].Value]));
  end
  else
  begin
    FPnlRightInspector.Width := 0; // Collapsed when no link or props
    FPnlRightInspector.Visible := False;
  end;
end;

procedure THbFacetWaterfall.PreviewFullscreen(const ACardId: string);
var
  Card: THbWaterfallCardData;
  PreviewForm: TForm;
  TitleLbl: TLabel;
  DetailMemo: TMemo;
begin
  if not FindCard(ACardId, Card) then
    Exit;

  PreviewForm := TForm.CreateNew(nil);
  try
    PreviewForm.Caption := '全屏预览 - ' + Card.Title;
    PreviewForm.Width := 800;
    PreviewForm.Height := 600;
    PreviewForm.Position := poScreenCenter;

    TitleLbl := TLabel.Create(PreviewForm);
    TitleLbl.Parent := PreviewForm;
    TitleLbl.Left := 20;
    TitleLbl.Top := 20;
    TitleLbl.Font.Size := 14;
    TitleLbl.Font.Style := [fsBold];
    TitleLbl.Caption := Format('[L%d] %s (%s)', [Card.Depth, Card.Title, Card.CategoryTitle]);

    DetailMemo := TMemo.Create(PreviewForm);
    DetailMemo.Parent := PreviewForm;
    DetailMemo.Left := 20;
    DetailMemo.Top := 60;
    DetailMemo.Width := 740;
    DetailMemo.Height := 460;
    DetailMemo.ReadOnly := True;
    DetailMemo.ScrollBars := ssVertical;

    DetailMemo.Lines.Add('=== 摘要 ===');
    DetailMemo.Lines.Add(Card.SummaryText);
    DetailMemo.Lines.Add('');
    DetailMemo.Lines.Add('=== 详情内容 ===');
    if Card.DetailText <> '' then
      DetailMemo.Lines.Add(Card.DetailText)
    else
      DetailMemo.Lines.Add('(无额外详情)');
    DetailMemo.Lines.Add('');

    if Card.LinkTarget <> '' then
    begin
      DetailMemo.Lines.Add('=== 链接资源 ===');
      DetailMemo.Lines.Add(Card.LinkTarget);
      DetailMemo.Lines.Add('');
    end;

    var NativeCloseBtn := TButton.Create(PreviewForm);
    NativeCloseBtn.Parent := PreviewForm;
    NativeCloseBtn.Left := 660;
    NativeCloseBtn.Top := 530;
    NativeCloseBtn.Width := 100;
    NativeCloseBtn.Caption := '关闭';
    NativeCloseBtn.ModalResult := mrOk;

    PreviewForm.ShowModal;
  finally
    PreviewForm.Free;
  end;
end;

function THbFacetWaterfall.IsCardVisible(const ACard: THbWaterfallCardData): Boolean;
var
  CurParentId: string;
  ParentCard: THbWaterfallCardData;
  MaxDepth: Integer;
begin
  // 1. Check category filter
  if not IsCategoryVisible(ACard.CategoryId) then
    Exit(False);

  // 2. Check Granularity Max Visible Depth
  MaxDepth := MaxDepthForGranularity(FGranularity);
  if ACard.Depth > MaxDepth then
    Exit(False);

  // 3. Check Ancestor Collapsed status in parent chain
  CurParentId := ACard.ParentId;
  while CurParentId <> '' do
  begin
    if FindCard(CurParentId, ParentCard) then
    begin
      if ParentCard.Collapsed then
        Exit(False);
      CurParentId := ParentCard.ParentId;
    end
    else
      Break;
  end;

  Result := True;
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
var
  I: Integer;
begin
  Result := True;
  if (FFocusedCategoryId <> '') and (FFocusedCategoryId <> ACategoryId) then
    Exit(False);

  if (FFacetIndexById <> nil) and FFacetIndexById.TryGetValue(ACategoryId, I) and
     (I >= 0) and (I < FFacets.Count) and (FFacets[I].Id = ACategoryId) then
    Exit(not FFacets[I].IsExcluded);

  for I := 0 to FFacets.Count - 1 do
  begin
    if FFacets[I].Id = ACategoryId then
    begin
      if FFacetIndexById <> nil then
        FFacetIndexById.AddOrSetValue(ACategoryId, I);
      if FFacets[I].IsExcluded then
        Exit(False);
      Break;
    end;
  end;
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
var
  I, K, LSteps, LParentIdx, LDepth: Integer;
  LId, LParentId: string;
  LIdMap: TDictionary<string, Integer>;
  LVisited: TDictionary<string, Boolean>;
  LDepths: TArray<Integer>;
  LHasChildren: TArray<Boolean>;
  LNewCard, LOldCard: THbWaterfallCardData;
  LExisting: TDictionary<string, THbWaterfallCardData>;
  LStateFacet: THbFacetCategory;
begin
  SetLength(LDepths, Length(ACards));
  SetLength(LHasChildren, Length(ACards));
  for I := 0 to High(ACards) do
  begin
    LDepths[I] := 0;
    LHasChildren[I] := False;
  end;

  LIdMap := TDictionary<string, Integer>.Create;
  LVisited := TDictionary<string, Boolean>.Create;
  try
    for I := 0 to High(ACards) do
    begin
      LId := ACards[I].Id;
      if Trim(LId) = '' then
      begin
        AddDiagnostic('replace-rejected reason=empty-id');
        Exit;
      end;
      if LIdMap.ContainsKey(LId) then
      begin
        AddDiagnostic('replace-rejected reason=duplicate-id');
        Exit;
      end;
      LIdMap.Add(LId, I);
    end;

    for I := 0 to High(ACards) do
    begin
      LParentId := ACards[I].ParentId;
      if (LParentId <> '') and (not LIdMap.ContainsKey(LParentId)) then
      begin
        AddDiagnostic('replace-rejected reason=orphan-parent');
        Exit;
      end;
    end;

    for I := 0 to High(ACards) do
    begin
      LVisited.Clear;
      LParentId := ACards[I].ParentId;
      LSteps := 0;
      LDepth := 0;
      while LParentId <> '' do
      begin
        Inc(LSteps);
        if (LSteps > Length(ACards)) or LVisited.ContainsKey(LParentId) then
        begin
          AddDiagnostic('replace-rejected reason=cycle');
          Exit;
        end;
        LVisited.Add(LParentId, True);
        LParentIdx := LIdMap[LParentId];
        Inc(LDepth);
        LParentId := ACards[LParentIdx].ParentId;
      end;
      LDepths[I] := LDepth;
    end;

    for I := 0 to High(ACards) do
      if ACards[I].ParentId <> '' then
        LHasChildren[LIdMap[ACards[I].ParentId]] := True;

    LExisting := TDictionary<string, THbWaterfallCardData>.Create;
    try
      for I := 0 to FItems.Count - 1 do
        if not LExisting.ContainsKey(FItems[I].Id) then
          LExisting.Add(FItems[I].Id, FItems[I]);

      if (FSelectedCardId <> '') and (not LIdMap.ContainsKey(FSelectedCardId)) then
        FSelectedCardId := '';

      FItems.Clear;
      if FCardIndexById <> nil then
        FCardIndexById.Clear;
      for I := 0 to High(ACards) do
      begin
        LNewCard := ACards[I];
        if LNewCard.Depth < 0 then
          LNewCard.Depth := LDepths[I];
        LNewCard.HasChildren := LHasChildren[I];
        if LExisting.TryGetValue(LNewCard.Id, LOldCard) then
        begin
          LNewCard.Collapsed := LOldCard.Collapsed;
          LNewCard.IsExpanded := LOldCard.IsExpanded;
        end;
        FItems.Add(LNewCard);
        if FCardIndexById <> nil then
          FCardIndexById.AddOrSetValue(LNewCard.Id, I);
      end;
    finally
      LExisting.Free;
    end;

    for K := 0 to FFacets.Count - 1 do
    begin
      LStateFacet := FFacets[K];
      LStateFacet.Count := 0;
      FFacets[K] := LStateFacet;
    end;
    for I := 0 to FItems.Count - 1 do
      for K := 0 to FFacets.Count - 1 do
        if FFacets[K].Id = FItems[I].CategoryId then
        begin
          LStateFacet := FFacets[K];
          Inc(LStateFacet.Count);
          FFacets[K] := LStateFacet;
          Break;
        end;

    RebuildLeftRail;
    RebuildWaterfall;
    UpdateInspectorPanel;
  finally
    LVisited.Free;
    LIdMap.Free;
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
              Card.UpdateCard(Item, FMode, THbTheme.Tokens, CurrentPPI, I,
                OnCardFoldToggleClick, OnCardDetailToggleClick);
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
      ToggleCardDetail(FItems[CardIdx].Id);
  end;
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

procedure THbFacetWaterfall.SyncVisibleViewport(AForceUpdate: Boolean);
var
  ViewportH, ScrollPos: Integer;
  FirstIdx, LastIdx, NeedCount, Slot, ItemIdx: Integer;
  Card: THbWaterfallCard;
  Tokens: THbTokens;
  LLockScroll: Boolean;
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

  ViewportH := Max(320, FScrollWaterfall.ClientHeight);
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

    for Slot := 0 to NeedCount - 1 do
    begin
      ItemIdx := FVisibleItemIndices[FirstIdx + Slot];
      Card := FCardPool[Slot];
      Card.Align := alNone;
      Card.UpdateCard(FItems[ItemIdx], FMode, Tokens, CurrentPPI, ItemIdx,
        OnCardFoldToggleClick, OnCardDetailToggleClick);
      Card.SetBounds(
        Card.Margins.Left,
        FViewportEngine.GetItemTop(FirstIdx + Slot) - ScrollPos + Card.Margins.Top,
        Max(200, FScrollWaterfall.ClientWidth - Card.Margins.Left - Card.Margins.Right),
        Card.Height);
      Card.Visible := True;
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
  Step, I, CardSlotHeight, TotalH: Integer;
  Item: THbWaterfallCardData;
  DpiScale: Double;
begin
  if FUpdateCount > 0 then
  begin
    FPendingWaterfallRebuild := True;
    Exit;
  end;
  FPendingWaterfallRebuild := False;
  UpdateStatusLabel;

  if (not Assigned(FScrollWaterfall)) or (FViewportEngine = nil) or (FVisibleItemIndices = nil) then
    Exit;

  DpiScale := Max(96, CurrentPPI) / 96.0;
  FVisibleItemIndices.Clear;
  FViewportEngine.BeginUpdate;
  FViewportEngine.Clear;
  try
    for Step := 0 to FItems.Count - 1 do
    begin
      if FSortOrder = wsoDescending then
        I := FItems.Count - 1 - Step
      else
        I := Step;

      Item := FItems[I];
      if not IsCardVisible(Item) then
        Continue;

      FVisibleItemIndices.Add(I);
      CardSlotHeight := Round(IfThen(Item.IsExpanded, 152, 92) * DpiScale);
      FViewportEngine.AddItem(Item.Id, CardSlotHeight);
    end;
  finally
    FViewportEngine.EndUpdate;
  end;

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
var
  Obj: TJSONObject;
  ExArr, ColArr, ExpArr: TJSONArray;
  CardStatesObj, DataObj: TJSONObject;
  I: Integer;
begin
  Obj := TJSONObject.Create;
  try
    Obj.AddPair('surface_id', GetSurfaceId);
    Obj.AddPair('control_id', GetControlId);
    Obj.AddPair('mode', TJSONNumber.Create(Ord(FMode)));
    Obj.AddPair('granularity', TJSONNumber.Create(Ord(FGranularity)));
    Obj.AddPair('focused_category', FFocusedCategoryId);
    Obj.AddPair('selected_card', FSelectedCardId);
    Obj.AddPair('timestamp_utc', TJSONNumber.Create(DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), False) * 1000));

    CardStatesObj := TJSONObject.Create;
    DataObj := TJSONObject.Create;
    Obj.AddPair('card_states', CardStatesObj);
    Obj.AddPair('data_state', DataObj);

    ExArr := TJSONArray.Create;
    for I := 0 to FFacets.Count - 1 do
      if FFacets[I].IsExcluded then
        ExArr.Add(FFacets[I].Id);
    Obj.AddPair('excluded_facets', ExArr);

    ColArr := TJSONArray.Create;
    ExpArr := TJSONArray.Create;
    for I := 0 to FItems.Count - 1 do
    begin
      CardStatesObj.AddPair(FItems[I].Id, TJSONNumber.Create(Ord(FItems[I].State)));
      if FItems[I].Collapsed then
        ColArr.Add(FItems[I].Id);
      if FItems[I].IsExpanded then
        ExpArr.Add(FItems[I].Id);
    end;
    Obj.AddPair('collapsed_cards', ColArr);
    Obj.AddPair('expanded_cards', ExpArr);

    DataObj.AddPair('kind', DataStateKindToText(FDataState.Kind));
    DataObj.AddPair('source_ref', FDataState.SourceRef);
    DataObj.AddPair('error_reason', FDataState.ErrorReason);
    DataObj.AddPair('verified_empty_basis', FDataState.VerifiedEmptyBasis);
    DataObj.AddPair('has_count', TJSONBool.Create(FDataState.QualifiedCount.HasCount));
    DataObj.AddPair('count', TJSONNumber.Create(FDataState.QualifiedCount.Count));
    DataObj.AddPair('qualification', QualificationToText(FDataState.QualifiedCount.Qualification));
    DataObj.AddPair('is_stale', TJSONBool.Create(FDataState.IsStale));

    Result := Obj.ToJSON;
  finally
    Obj.Free;
  end;
end;

procedure THbFacetWaterfall.RestoreSnapshot(const APayload: string);
var
  Val: TJSONValue;
  Obj: TJSONObject;
  ExArr, ColArr, ExpArr: TJSONArray;
  CardStatesObj, DataObj: TJSONObject;
  I, J: Integer;
  Cat: THbFacetCategory;
  Item: THbWaterfallCardData;
  LQCount: THbQualifiedCount;
  LDataState: THbDataState;
begin
  FRestoreNotice := '';
  if Trim(APayload) = '' then
    Exit;

  Val := TJSONObject.ParseJSONValue(APayload);
  if Val = nil then
    Exit;

  try
    if Val is TJSONObject then
    begin
      Obj := TJSONObject(Val);
      if Obj.Values['mode'] is TJSONNumber then
        FMode := THbWaterfallMode(TJSONNumber(Obj.Values['mode']).AsInt);
      if Obj.Values['granularity'] is TJSONNumber then
        FGranularity := THbGranularity(TJSONNumber(Obj.Values['granularity']).AsInt);
      if Obj.Values['focused_category'] <> nil then
        FFocusedCategoryId := Obj.Values['focused_category'].Value;
      if Obj.Values['selected_card'] <> nil then
        FSelectedCardId := Obj.Values['selected_card'].Value;

      // Excluded facets
      if Obj.Values['excluded_facets'] is TJSONArray then
      begin
        ExArr := TJSONArray(Obj.Values['excluded_facets']);
        for I := 0 to FFacets.Count - 1 do
        begin
          Cat := FFacets[I];
          Cat.IsExcluded := False;
          for J := 0 to ExArr.Count - 1 do
          begin
            if ExArr.Items[J].Value = Cat.Id then
            begin
              Cat.IsExcluded := True;
              Break;
            end;
          end;
          FFacets[I] := Cat;
        end;
      end;

      // Collapsed and expanded cards
      ColArr := nil;
      ExpArr := nil;
      CardStatesObj := nil;
      if Obj.Values['card_states'] is TJSONObject then
        CardStatesObj := TJSONObject(Obj.Values['card_states']);
      if Obj.Values['collapsed_cards'] is TJSONArray then
        ColArr := TJSONArray(Obj.Values['collapsed_cards']);
      if Obj.Values['expanded_cards'] is TJSONArray then
        ExpArr := TJSONArray(Obj.Values['expanded_cards']);

      for I := 0 to FItems.Count - 1 do
      begin
        Item := FItems[I];
        if Assigned(ColArr) then
        begin
          Item.Collapsed := False;
          for J := 0 to ColArr.Count - 1 do
            if ColArr.Items[J].Value = Item.Id then
            begin
              Item.Collapsed := True;
              Break;
            end;
        end;
        if Assigned(ExpArr) then
        begin
          Item.IsExpanded := False;
          for J := 0 to ExpArr.Count - 1 do
            if ExpArr.Items[J].Value = Item.Id then
            begin
              Item.IsExpanded := True;
              Break;
            end;
        end;
        if (CardStatesObj <> nil) and (CardStatesObj.Values[Item.Id] is TJSONNumber) then
          Item.State := THbWaterfallItemState(TJSONNumber(CardStatesObj.Values[Item.Id]).AsInt);
        FItems[I] := Item;
      end;

      if Obj.Values['data_state'] is TJSONObject then
      begin
        DataObj := TJSONObject(Obj.Values['data_state']);
        LQCount.HasCount := JsonBool(DataObj, 'has_count', False);
        LQCount.Count := JsonInt64(DataObj, 'count', 0);
        LQCount.Qualification := TextToQualification(JsonStr(DataObj, 'qualification'));
        if not LQCount.HasCount then
          LQCount := THbQualifiedCount.Unknown;

        case TextToDataStateKind(JsonStr(DataObj, 'kind')) of
          dskUnloaded:
            LDataState := THbDataState.CreateUnloaded(JsonStr(DataObj, 'source_ref'));
          dskEmptyRecords:
            begin
              if LQCount.HasCount then
                LDataState := THbDataState.CreateEmptyRecords(JsonStr(DataObj, 'source_ref'), LQCount)
              else
                LDataState := THbDataState.CreateEmptyRecords(JsonStr(DataObj, 'source_ref'));
            end;
          dskUnsupportedSource:
            LDataState := THbDataState.CreateUnsupportedSource(
              JsonStr(DataObj, 'source_ref'), JsonStr(DataObj, 'error_reason'));
          dskFetchFailed:
            begin
              if LQCount.HasCount then
                LDataState := THbDataState.CreateFetchFailed(
                  JsonStr(DataObj, 'source_ref'), JsonStr(DataObj, 'error_reason'),
                  LQCount, JsonBool(DataObj, 'is_stale', True))
              else
                LDataState := THbDataState.CreateFetchFailed(
                  JsonStr(DataObj, 'source_ref'), JsonStr(DataObj, 'error_reason'));
            end;
          dskVerifiedEmpty:
            LDataState := THbDataState.CreateVerifiedEmpty(
              JsonStr(DataObj, 'source_ref'), JsonStr(DataObj, 'verified_empty_basis'));
          dskHasData:
            LDataState := THbDataState.CreateHasData(LQCount, JsonStr(DataObj, 'source_ref'));
        else
          LDataState := THbDataState.CreateUnknown(JsonStr(DataObj, 'source_ref'));
        end;
        FDataState := LDataState;
      end;

      FRestoreNotice := '已为您恢复上次推演进度';
      RebuildLeftRail;
      RebuildWaterfall;
      UpdateInspectorPanel;
    end;
  finally
    Val.Free;
  end;
end;

end.
