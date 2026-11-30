{ ============================================================================
  DeepBase.VCL.HB.VirtualTree - High-Performance Collapsible Virtual Tree for VCL

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: THbVirtualTree (WO-20261127-HB-TREE-001):
               - Multi-level collapsible tree (Root -> Category -> SubCategory -> Group)
               - O(visible rows) virtual flat-index rendering & native Win32 scrolling
               - Vector chevrons, tree guide lines, checkboxes / radio / exclude states
               - Multi-skin semantic accent support (Standard / Assign / Filter modes)
               - Right-click HitTestAt + OnNodeContextMenu CRUD hook
               - Instant FilterText search preserving & expanding ancestor paths
               - Full PerMonitorV2 DPI scaling & HB Theme live synchronization
  ============================================================================ }

unit DeepBase.VCL.HB.VirtualTree;

{$WARN IMPLICIT_STRING_CAST OFF}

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
  DeepBase.HB.Core,
  DeepBase.HB.VirtualTree.Types,
  DeepBase.VCL.HB.Theme;

type
  THbVirtualTree = class(TCustomControl)
  private
    FRoots: TObjectList<THbTreeNode>;
    FVisibleNodes: TList<THbTreeNode>;
    FSelectedNode: THbTreeNode;
    FHoverNode: THbTreeNode;
    FScrollTop: Integer;
    FUpdateCount: Integer;
    FRowHeightDip: Integer;
    FIndentDip: Integer;
    FFilterText: string;
    FShowCheckBoxes: Boolean;
    FShowTreeLines: Boolean;
    FCheckOnRowClick: Boolean;
    FVisualMode: THbTreeVisualMode;
    FCustomAccentColor: TColor;
    FCustomAccentInk: TColor;

    FOnNodeSelect: THbTreeNodeEvent;
    FOnNodeDblClick: THbTreeNodeEvent;
    FOnNodeCheck: THbTreeNodeCheckEvent;
    FOnNodeContextMenu: THbTreeNodeContextMenuEvent;

    function ScaleDip(ADip: Integer): Integer;
    function IsSameOrDescendant(ACand, AAncestor: THbTreeNode): Boolean;
    function RowHeightPx: Integer;
    function IndentPx: Integer;
    function VisibleRowCount: Integer;
    procedure UpdateScrollBar;
    procedure ClampScrollTop;
    function NodeMatchesFilter(ANode: THbTreeNode; const ALowerFilter: string): Boolean;
    procedure CollectVisible(ANode: THbTreeNode; const ALowerFilter: string);
    procedure RebuildVisibleList;
    function EffectiveAccentColor: TColor;
    function EffectiveAccentInk: TColor;
    function BlendClr(ABase, AOver: TColor; AAlpha: Single): TColor;
    procedure DrawExpander(ACanvas: TCanvas; const AR: TRect; AExpanded: Boolean; AColor: TColor);
    procedure DrawCheckGlyph(ACanvas: TCanvas; const AR: TRect; AState: THbTreeCheckState;
      AExclusive: Boolean; AAccent, ABorder, ASurface, ADanger: TColor);
    procedure DrawLockGlyph(ACanvas: TCanvas; const AR: TRect; AColor: TColor);
    procedure SetFilterText(const Value: string);
    procedure SetShowCheckBoxes(Value: Boolean);
    procedure SetShowTreeLines(Value: Boolean);
    procedure SetVisualMode(Value: THbTreeVisualMode);
    procedure SetCustomAccentColor(Value: TColor);
    procedure SetCustomAccentInk(Value: TColor);
    procedure SetRowHeightDip(Value: Integer);
    procedure SetSelectedNode(Value: THbTreeNode);
    procedure HandleThemeChanged(Sender: TObject);
  protected
    procedure CreateParams(var Params: TCreateParams); override;
    procedure Paint; override;
    procedure Resize; override;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure DblClick; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
    procedure WMVScroll(var Message: TWMVScroll); message WM_VSCROLL;
    procedure WMEraseBkgnd(var Message: TWMEraseBkgnd); message WM_ERASEBKGND;
    procedure WMHbThemeChanged(var Message: TMessage); message WM_HB_THEME_CHANGED;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure BeginUpdate;
    procedure EndUpdate;
    procedure Clear;

    function AddRootNode(const AId, AText: string; AKind: THbTreeNodeKind = tnkRoot;
      const ABadge: string = ''; ABadgeTone: THbBadgeTone = btNeutral): THbTreeNode;
    function AddChildNode(AParent: THbTreeNode; const AId, AText: string;
      AKind: THbTreeNodeKind = tnkItem; const ABadge: string = '';
      ABadgeTone: THbBadgeTone = btNeutral): THbTreeNode;
    function RemoveNode(ANode: THbTreeNode): Boolean;
    function FindNodeById(const AId: string): THbTreeNode;

    procedure ExpandAll;
    procedure CollapseAll(AKeepRootsExpanded: Boolean = True);
    procedure SetNodeExpanded(ANode: THbTreeNode; AExpanded: Boolean);
    procedure SelectNode(ANode: THbTreeNode; AEnsureVisible: Boolean = True);
    procedure EnsureNodeVisible(ANode: THbTreeNode);
    procedure ToggleNodeCheck(ANode: THbTreeNode; AForceExclude: Boolean = False);
    function HitTestAt(X, Y: Integer; out AZone: THbTreeHitZone): THbTreeNode;
    function GetVisibleNodeCount: Integer;

    property Roots: TObjectList<THbTreeNode> read FRoots;
    property SelectedNode: THbTreeNode read FSelectedNode write SetSelectedNode;
    property CustomAccentColor: TColor read FCustomAccentColor write SetCustomAccentColor;
    property CustomAccentInk: TColor read FCustomAccentInk write SetCustomAccentInk;
  published
    property Align;
    property Anchors;
    property Enabled;
    property Visible;
    property TabStop default True;
    property DragMode;
    property OnDragOver;
    property OnDragDrop;
    property OnStartDrag;
    property OnEndDrag;
    property FilterText: string read FFilterText write SetFilterText;
    property ShowCheckBoxes: Boolean read FShowCheckBoxes write SetShowCheckBoxes default False;
    property ShowTreeLines: Boolean read FShowTreeLines write SetShowTreeLines default True;
    property CheckOnRowClick: Boolean read FCheckOnRowClick write FCheckOnRowClick default False;
    property VisualMode: THbTreeVisualMode read FVisualMode write SetVisualMode default tvmStandard;
    property RowHeightDip: Integer read FRowHeightDip write SetRowHeightDip default 28;
    property OnNodeSelect: THbTreeNodeEvent read FOnNodeSelect write FOnNodeSelect;
    property OnNodeDblClick: THbTreeNodeEvent read FOnNodeDblClick write FOnNodeDblClick;
    property OnNodeCheck: THbTreeNodeCheckEvent read FOnNodeCheck write FOnNodeCheck;
    property OnNodeContextMenu: THbTreeNodeContextMenuEvent read FOnNodeContextMenu write FOnNodeContextMenu;
  end;

implementation

{ THbVirtualTree }

constructor THbVirtualTree.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque, csClickEvents, csDoubleClicks];
  DoubleBuffered := True;
  TabStop := True;
  Width := 280;
  Height := 420;
  FRoots := TObjectList<THbTreeNode>.Create(True);
  FVisibleNodes := TList<THbTreeNode>.Create;
  FRowHeightDip := 28;
  FIndentDip := 16;
  FShowTreeLines := True;
  FShowCheckBoxes := False;
  FCheckOnRowClick := False;
  FVisualMode := tvmStandard;
  FCustomAccentColor := clNone;
  FCustomAccentInk := clNone;
  FScrollTop := 0;
  FUpdateCount := 0;
  THbTheme.AddListener(HandleThemeChanged);
end;

destructor THbVirtualTree.Destroy;
begin
  THbTheme.RemoveListener(HandleThemeChanged);
  FSelectedNode := nil;
  FHoverNode := nil;
  FVisibleNodes.Free;
  FRoots.Free;
  inherited Destroy;
end;

procedure THbVirtualTree.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.Style := Params.Style or WS_VSCROLL;
end;

function THbVirtualTree.ScaleDip(ADip: Integer): Integer;
var
  LPpi: Integer;
begin
  LPpi := 0;
  if HandleAllocated then
    LPpi := Integer(GetDpiForWindow(Handle));
  if LPpi <= 0 then
    LPpi := CurrentPPI;
  if LPpi <= 0 then
    LPpi := 96;
  Result := MulDiv(ADip, LPpi, 96);
end;

function THbVirtualTree.IsSameOrDescendant(ACand, AAncestor: THbTreeNode): Boolean;
var
  LP: THbTreeNode;
begin
  Result := False;
  if (ACand = nil) or (AAncestor = nil) then Exit;
  LP := ACand;
  while LP <> nil do
  begin
    if LP = AAncestor then Exit(True);
    LP := LP.Parent;
  end;
end;

function THbVirtualTree.RowHeightPx: Integer;
begin
  Result := Max(20, ScaleDip(FRowHeightDip));
end;

function THbVirtualTree.IndentPx: Integer;
begin
  Result := Max(12, ScaleDip(FIndentDip));
end;

function THbVirtualTree.VisibleRowCount: Integer;
begin
  Result := Max(1, ClientHeight div RowHeightPx);
end;

function THbVirtualTree.BlendClr(ABase, AOver: TColor; AAlpha: Single): TColor;
var
  C1, C2: LongInt;
begin
  C1 := ColorToRGB(ABase);
  C2 := ColorToRGB(AOver);
  Result := RGB(
    Round(GetRValue(C1) * (1.0 - AAlpha) + GetRValue(C2) * AAlpha),
    Round(GetGValue(C1) * (1.0 - AAlpha) + GetGValue(C2) * AAlpha),
    Round(GetBValue(C1) * (1.0 - AAlpha) + GetBValue(C2) * AAlpha));
end;

function THbVirtualTree.EffectiveAccentColor: TColor;
var
  LTok: THbTokens;
begin
  if FCustomAccentColor <> clNone then
    Exit(FCustomAccentColor);
  LTok := THbTheme.Tokens;
  if FVisualMode = tvmFilterAccent then
    Result := AlphaColorToColor(LTok.Warning)
  else
    Result := AlphaColorToColor(LTok.Primary);
end;

function THbVirtualTree.EffectiveAccentInk: TColor;
begin
  if FCustomAccentInk <> clNone then
    Exit(FCustomAccentInk);
  Result := EffectiveAccentColor;
end;

procedure THbVirtualTree.HandleThemeChanged(Sender: TObject);
begin
  if not (csDestroying in ComponentState) then
    Invalidate;
end;

procedure THbVirtualTree.WMHbThemeChanged(var Message: TMessage);
begin
  Invalidate;
end;

procedure THbVirtualTree.WMEraseBkgnd(var Message: TWMEraseBkgnd);
begin
  Message.Result := 1;
end;

procedure THbVirtualTree.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited ChangeScale(M, D, isDpiChange);
  if isDpiChange then
  begin
    UpdateScrollBar;
    Invalidate;
  end;
end;

procedure THbVirtualTree.Resize;
begin
  inherited Resize;
  ClampScrollTop;
  UpdateScrollBar;
  Invalidate;
end;

procedure THbVirtualTree.ClampScrollTop;
var
  LMaxTop: Integer;
begin
  LMaxTop := Max(0, FVisibleNodes.Count - VisibleRowCount);
  if FScrollTop > LMaxTop then
    FScrollTop := LMaxTop;
  if FScrollTop < 0 then
    FScrollTop := 0;
end;

procedure THbVirtualTree.UpdateScrollBar;
var
  LSI: TScrollInfo;
  LMaxTop: Integer;
begin
  if (not HandleAllocated) or (csDestroying in ComponentState) then
    Exit;
  ClampScrollTop;
  FillChar(LSI, SizeOf(LSI), 0);
  LSI.cbSize := SizeOf(LSI);
  LSI.fMask := SIF_ALL;
  LSI.nMin := 0;
  LMaxTop := Max(0, FVisibleNodes.Count - 1);
  LSI.nMax := LMaxTop;
  LSI.nPage := VisibleRowCount;
  LSI.nPos := FScrollTop;
  SetScrollInfo(Handle, SB_VERT, LSI, True);
  ShowScrollBar(Handle, SB_VERT, FVisibleNodes.Count > VisibleRowCount);
end;

function THbVirtualTree.NodeMatchesFilter(ANode: THbTreeNode;
  const ALowerFilter: string): Boolean;
var
  I: Integer;
begin
  if ALowerFilter = '' then
    Exit(True);
  if Pos(ALowerFilter, AnsiLowerCase(ANode.Text)) > 0 then
    Exit(True);
  for I := 0 to ANode.Children.Count - 1 do
    if NodeMatchesFilter(ANode.Children[I], ALowerFilter) then
      Exit(True);
  Result := False;
end;

procedure THbVirtualTree.CollectVisible(ANode: THbTreeNode; const ALowerFilter: string);
var
  I: Integer;
begin
  if (ALowerFilter <> '') and (not NodeMatchesFilter(ANode, ALowerFilter)) then
    Exit;
  FVisibleNodes.Add(ANode);
  if ANode.HasChildren and (ANode.Expanded or (ALowerFilter <> '')) then
    for I := 0 to ANode.Children.Count - 1 do
      CollectVisible(ANode.Children[I], ALowerFilter);
end;

procedure THbVirtualTree.RebuildVisibleList;
var
  I: Integer;
  LLower: string;
begin
  FVisibleNodes.Clear;
  LLower := Trim(AnsiLowerCase(FFilterText));
  for I := 0 to FRoots.Count - 1 do
    CollectVisible(FRoots[I], LLower);
  ClampScrollTop;
  UpdateScrollBar;
  if FUpdateCount = 0 then
    Invalidate;
end;

procedure THbVirtualTree.BeginUpdate;
begin
  Inc(FUpdateCount);
end;

procedure THbVirtualTree.EndUpdate;
begin
  if FUpdateCount > 0 then
    Dec(FUpdateCount);
  if FUpdateCount = 0 then
    RebuildVisibleList;
end;

procedure THbVirtualTree.Clear;
begin
  FSelectedNode := nil;
  FHoverNode := nil;
  FScrollTop := 0;
  FRoots.Clear;
  FVisibleNodes.Clear;
  UpdateScrollBar;
  Invalidate;
end;

function THbVirtualTree.AddRootNode(const AId, AText: string; AKind: THbTreeNodeKind;
  const ABadge: string; ABadgeTone: THbBadgeTone): THbTreeNode;
begin
  Result := THbTreeNode.Create(AId, AText, AKind, nil);
  Result.BadgeText := ABadge;
  Result.BadgeTone := ABadgeTone;
  FRoots.Add(Result);
  if FUpdateCount = 0 then
    RebuildVisibleList;
end;

function THbVirtualTree.AddChildNode(AParent: THbTreeNode; const AId, AText: string;
  AKind: THbTreeNodeKind; const ABadge: string; ABadgeTone: THbBadgeTone): THbTreeNode;
begin
  if AParent = nil then
    Result := AddRootNode(AId, AText, AKind, ABadge, ABadgeTone)
  else
  begin
    Result := AParent.AddChild(AId, AText, AKind, ABadge, ABadgeTone);
    if FUpdateCount = 0 then
      RebuildVisibleList;
  end;
end;

function THbVirtualTree.RemoveNode(ANode: THbTreeNode): Boolean;
var
  I: Integer;
  LParent: THbTreeNode;
begin
  Result := False;
  if ANode = nil then Exit;
  LParent := ANode.Parent;
  // P0-1: 先校验归属并清理所有指向被删子树的悬空引用（含 FSelectedNode / FHoverNode / FVisibleNodes）
  if LParent = nil then
  begin
    if FRoots.IndexOf(ANode) < 0 then Exit;
  end
  else if LParent.Children.IndexOf(ANode) < 0 then
    Exit;

  if IsSameOrDescendant(FSelectedNode, ANode) then
    FSelectedNode := LParent;
  if IsSameOrDescendant(FHoverNode, ANode) then
    FHoverNode := nil;
  for I := FVisibleNodes.Count - 1 downto 0 do
    if IsSameOrDescendant(FVisibleNodes[I], ANode) then
      FVisibleNodes.Delete(I);

  if LParent = nil then
    Result := FRoots.Remove(ANode) >= 0
  else
    Result := LParent.Children.Remove(ANode) >= 0;

  if Result and (FUpdateCount = 0) then
    RebuildVisibleList;
end;

function THbVirtualTree.FindNodeById(const AId: string): THbTreeNode;
var
  I: Integer;
begin
  for I := 0 to FRoots.Count - 1 do
  begin
    Result := FRoots[I].FindById(AId);
    if Result <> nil then Exit;
  end;
  Result := nil;
end;

procedure THbVirtualTree.ExpandAll;
  procedure Walk(N: THbTreeNode);
  var I: Integer;
  begin
    N.Expanded := True;
    for I := 0 to N.Children.Count - 1 do Walk(N.Children[I]);
  end;
var
  I: Integer;
begin
  for I := 0 to FRoots.Count - 1 do Walk(FRoots[I]);
  RebuildVisibleList;
end;

procedure THbVirtualTree.CollapseAll(AKeepRootsExpanded: Boolean);
  procedure Walk(N: THbTreeNode; AIsRoot: Boolean);
  var I: Integer;
  begin
    N.Expanded := AIsRoot and AKeepRootsExpanded;
    for I := 0 to N.Children.Count - 1 do Walk(N.Children[I], False);
  end;
var
  I: Integer;
begin
  for I := 0 to FRoots.Count - 1 do Walk(FRoots[I], True);
  RebuildVisibleList;
end;

procedure THbVirtualTree.SetNodeExpanded(ANode: THbTreeNode; AExpanded: Boolean);
begin
  if (ANode = nil) or (not ANode.HasChildren) then Exit;
  if ANode.Expanded <> AExpanded then
  begin
    ANode.Expanded := AExpanded;
    RebuildVisibleList;
  end;
end;

procedure THbVirtualTree.EnsureNodeVisible(ANode: THbTreeNode);
var
  LP: THbTreeNode;
  LIdx, LVis: Integer;
begin
  if ANode = nil then Exit;
  LP := ANode.Parent;
  while LP <> nil do
  begin
    LP.Expanded := True;
    LP := LP.Parent;
  end;
  RebuildVisibleList;
  LIdx := FVisibleNodes.IndexOf(ANode);
  if LIdx < 0 then Exit;
  LVis := VisibleRowCount;
  if LIdx < FScrollTop then
    FScrollTop := LIdx
  else if LIdx >= FScrollTop + LVis then
    FScrollTop := Max(0, LIdx - LVis + 1);
  UpdateScrollBar;
  Invalidate;
end;

procedure THbVirtualTree.SetSelectedNode(Value: THbTreeNode);
begin
  SelectNode(Value, True);
end;

procedure THbVirtualTree.SelectNode(ANode: THbTreeNode; AEnsureVisible: Boolean);
begin
  FSelectedNode := ANode;
  if AEnsureVisible and (ANode <> nil) then
    EnsureNodeVisible(ANode)
  else
    Invalidate;
  if Assigned(FOnNodeSelect) then
    FOnNodeSelect(Self, FSelectedNode);
end;

procedure THbVirtualTree.ToggleNodeCheck(ANode: THbTreeNode; AForceExclude: Boolean);
var
  LNext: THbTreeCheckState;
  I: Integer;
begin
  if (ANode = nil) or (ANode.CheckState = tcsNone) then Exit;
  if AForceExclude and (FVisualMode = tvmFilterAccent) then
  begin
    if ANode.CheckState = tcsExcluded then
      LNext := tcsUnchecked
    else
      LNext := tcsExcluded;
  end
  else
  begin
    if ANode.CheckState = tcsChecked then
      LNext := tcsUnchecked
    else
      LNext := tcsChecked;
  end;

  // 单选互斥组（如销售进程）：选中当前项时自动清除同父级其它兄弟选中态
  if (LNext = tcsChecked) and ANode.ExclusiveGroup and (FVisualMode <> tvmFilterAccent) and
     (ANode.Parent <> nil) then
  begin
    for I := 0 to ANode.Parent.Children.Count - 1 do
      if (ANode.Parent.Children[I] <> ANode) and (ANode.Parent.Children[I].CheckState = tcsChecked) then
        ANode.Parent.Children[I].CheckState := tcsUnchecked;
  end;

  ANode.CheckState := LNext;
  Invalidate;
  if Assigned(FOnNodeCheck) then
    FOnNodeCheck(Self, ANode, LNext);
end;

function THbVirtualTree.HitTestAt(X, Y: Integer; out AZone: THbTreeHitZone): THbTreeNode;
var
  LRowIdx, LDepth, LExpLeft, LExpRight, LChkLeft, LChkRight: Integer;
begin
  Result := nil;
  AZone := thzNowhere;
  if (FUpdateCount > 0) or (Y < 0) or (Y >= ClientHeight) or (X < 0) or (X >= ClientWidth) then Exit;
  LRowIdx := FScrollTop + (Y div RowHeightPx);
  if (LRowIdx < 0) or (LRowIdx >= FVisibleNodes.Count) then Exit;
  Result := FVisibleNodes[LRowIdx];
  LDepth := Result.Depth;
  LExpLeft := ScaleDip(6) + LDepth * IndentPx;
  LExpRight := LExpLeft + ScaleDip(16);
  if Result.HasChildren and (X >= LExpLeft - 2) and (X <= LExpRight + 2) then
  begin
    AZone := thzExpander;
    Exit;
  end;
  if FShowCheckBoxes and (Result.CheckState <> tcsNone) then
  begin
    LChkLeft := LExpRight + ScaleDip(2);
    LChkRight := LChkLeft + ScaleDip(18);
    if (X >= LChkLeft - 2) and (X <= LChkRight + 2) then
    begin
      AZone := thzCheckbox;
      Exit;
    end;
  end;
  AZone := thzLabel;
end;

function THbVirtualTree.GetVisibleNodeCount: Integer;
begin
  Result := FVisibleNodes.Count;
end;

procedure THbVirtualTree.DrawExpander(ACanvas: TCanvas; const AR: TRect;
  AExpanded: Boolean; AColor: TColor);
var
  LCx, LCy, LSz: Integer;
  LPts: array[0..2] of TPoint;
begin
  LCx := (AR.Left + AR.Right) div 2;
  LCy := (AR.Top + AR.Bottom) div 2;
  LSz := Max(3, ScaleDip(3));
  ACanvas.Brush.Style := bsSolid;
  ACanvas.Brush.Color := AColor;
  ACanvas.Pen.Style := psSolid;
  ACanvas.Pen.Color := AColor;
  if AExpanded then
  begin
    LPts[0] := Point(LCx - LSz, LCy - LSz div 2);
    LPts[1] := Point(LCx + LSz, LCy - LSz div 2);
    LPts[2] := Point(LCx, LCy + LSz);
  end
  else
  begin
    LPts[0] := Point(LCx - LSz div 2, LCy - LSz);
    LPts[1] := Point(LCx + LSz, LCy);
    LPts[2] := Point(LCx - LSz div 2, LCy + LSz);
  end;
  ACanvas.Polygon(LPts);
end;

procedure THbVirtualTree.DrawCheckGlyph(ACanvas: TCanvas; const AR: TRect;
  AState: THbTreeCheckState; AExclusive: Boolean; AAccent, ABorder, ASurface, ADanger: TColor);
var
  LSz, LX, LY, LRad: Integer;
  LR: TRect;
begin
  LSz := Max(12, ScaleDip(13));
  LX := AR.Left + (AR.Width - LSz) div 2;
  LY := AR.Top + (AR.Height - LSz) div 2;
  LR := Rect(LX, LY, LX + LSz, LY + LSz);
  LRad := Max(2, ScaleDip(3));

  if AExclusive and (FVisualMode <> tvmFilterAccent) then
  begin
    ACanvas.Brush.Style := bsSolid;
    ACanvas.Brush.Color := ASurface;
    ACanvas.Pen.Style := psSolid;
    ACanvas.Pen.Width := 1;
    if AState = tcsChecked then
      ACanvas.Pen.Color := AAccent
    else
      ACanvas.Pen.Color := ABorder;
    ACanvas.Ellipse(LR);
    if AState = tcsChecked then
    begin
      var LInset := Max(2, ScaleDip(3));
      ACanvas.Brush.Color := AAccent;
      ACanvas.Ellipse(LR.Left + LInset, LR.Top + LInset, LR.Right - LInset, LR.Bottom - LInset);
    end;
    Exit;
  end;

  ACanvas.Brush.Style := bsSolid;
  ACanvas.Pen.Style := psSolid;
  ACanvas.Pen.Width := 1;
  case AState of
    tcsUnchecked:
      begin
        ACanvas.Brush.Color := ASurface;
        ACanvas.Pen.Color := ABorder;
        ACanvas.RoundRect(LR.Left, LR.Top, LR.Right, LR.Bottom, LRad, LRad);
      end;
    tcsChecked:
      begin
        ACanvas.Brush.Color := AAccent;
        ACanvas.Pen.Color := AAccent;
        ACanvas.RoundRect(LR.Left, LR.Top, LR.Right, LR.Bottom, LRad, LRad);
        ACanvas.Pen.Color := clWhite;
        ACanvas.Pen.Width := Max(1, ScaleDip(2));
        ACanvas.MoveTo(LR.Left + LSz div 4, LR.Top + LSz div 2);
        ACanvas.LineTo(LR.Left + (LSz * 5) div 11, LR.Bottom - LSz div 4);
        ACanvas.LineTo(LR.Right - LSz div 5, LR.Top + LSz div 4);
        ACanvas.Pen.Width := 1;
      end;
    tcsMixed:
      begin
        ACanvas.Brush.Color := AAccent;
        ACanvas.Pen.Color := AAccent;
        ACanvas.RoundRect(LR.Left, LR.Top, LR.Right, LR.Bottom, LRad, LRad);
        ACanvas.Pen.Color := clWhite;
        ACanvas.Pen.Width := Max(1, ScaleDip(2));
        var LInM := Max(2, ScaleDip(3));
        ACanvas.MoveTo(LR.Left + LInM, (LR.Top + LR.Bottom) div 2);
        ACanvas.LineTo(LR.Right - LInM, (LR.Top + LR.Bottom) div 2);
        ACanvas.Pen.Width := 1;
      end;
    tcsExcluded:
      begin
        ACanvas.Brush.Color := ADanger;
        ACanvas.Pen.Color := ADanger;
        ACanvas.RoundRect(LR.Left, LR.Top, LR.Right, LR.Bottom, LRad, LRad);
        ACanvas.Pen.Color := clWhite;
        ACanvas.Pen.Width := Max(1, ScaleDip(2));
        var LInX := Max(2, ScaleDip(3));
        ACanvas.MoveTo(LR.Left + LInX, LR.Top + LInX);
        ACanvas.LineTo(LR.Right - LInX, LR.Bottom - LInX);
        ACanvas.MoveTo(LR.Right - LInX, LR.Top + LInX);
        ACanvas.LineTo(LR.Left + LInX, LR.Bottom - LInX);
        ACanvas.Pen.Width := 1;
      end;
  end;
end;

procedure THbVirtualTree.DrawLockGlyph(ACanvas: TCanvas; const AR: TRect; AColor: TColor);
var
  LBx, LBy, LBw, LBh: Integer;
begin
  LBw := Max(8, ScaleDip(8));
  LBh := Max(6, ScaleDip(6));
  LBx := AR.Left + (AR.Width - LBw) div 2;
  LBy := AR.Top + (AR.Height - LBh) div 2 + ScaleDip(2);
  ACanvas.Pen.Style := psSolid;
  ACanvas.Pen.Color := AColor;
  ACanvas.Brush.Style := bsClear;
  ACanvas.Arc(LBx + 1, LBy - ScaleDip(5), LBx + LBw - 1, LBy + ScaleDip(3), LBx + LBw - 1, LBy, LBx + 1, LBy);
  ACanvas.Brush.Style := bsSolid;
  ACanvas.Brush.Color := AColor;
  ACanvas.Rectangle(LBx, LBy, LBx + LBw, LBy + LBh);
end;

procedure THbVirtualTree.Paint;
var
  LTok: THbTokens;
  LSurface, LSurfaceAlt, LBorder, LInk, LMuted, LAccent, LAccentInk, LDanger, LWarning, LSuccess, LInfo: TColor;
  LRowH, LIndent, LFirst, LLast, I, LY, LDepth, LX, LRightX, LBadgeW, LBarW, D: Integer;
  LNode: THbTreeNode;
  LRowR, LExpR, LChkR, LLockR, LTextR, LBadgeR: TRect;
  LIsSel, LIsHover, LIsExcl, LIsChecked: Boolean;
  LBadgeBg, LBadgeFg: TColor;
begin
  if FUpdateCount > 0 then Exit;
  LTok := THbTheme.Tokens;
  LSurface := AlphaColorToColor(LTok.Surface);
  LSurfaceAlt := AlphaColorToColor(LTok.SurfaceAlt);
  LBorder := AlphaColorToColor(LTok.Border);
  LInk := AlphaColorToColor(LTok.Ink);
  LMuted := AlphaColorToColor(LTok.InkMuted);
  LDanger := AlphaColorToColor(LTok.Danger);
  LWarning := AlphaColorToColor(LTok.Warning);
  LSuccess := AlphaColorToColor(LTok.Success);
  LInfo := AlphaColorToColor(LTok.Info);
  LAccent := EffectiveAccentColor;
  LAccentInk := EffectiveAccentInk;

  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := LSurface;
  Canvas.FillRect(ClientRect);

  LRowH := RowHeightPx;
  LIndent := IndentPx;
  LBarW := Max(2, ScaleDip(3));

  Canvas.Font.Name := LTok.FontFamily;
  Canvas.Font.Height := -ScaleDip(13);

  LFirst := FScrollTop;
  LLast := Min(FVisibleNodes.Count - 1, FScrollTop + VisibleRowCount + 1);

  for I := LFirst to LLast do
  begin
    LNode := FVisibleNodes[I];
    LY := (I - FScrollTop) * LRowH;
    LRowR := Rect(0, LY, ClientWidth, LY + LRowH);
    LDepth := LNode.Depth;
    LIsSel := (LNode = FSelectedNode);
    LIsHover := (LNode = FHoverNode) and (not LIsSel);
    LIsExcl := (LNode.CheckState = tcsExcluded);
    LIsChecked := (LNode.CheckState = tcsChecked);

    Canvas.Brush.Style := bsSolid;
    if LIsExcl then
      Canvas.Brush.Color := BlendClr(LSurface, LDanger, 0.11)
    else if LIsSel then
      Canvas.Brush.Color := BlendClr(LSurface, LAccent, IfThen(THbTheme.IsDarkSurface, 0.22, 0.12))
    else if (FVisualMode = tvmFilterAccent) and LIsChecked then
      Canvas.Brush.Color := BlendClr(LSurface, LAccent, IfThen(THbTheme.IsDarkSurface, 0.16, 0.09))
    else if LIsHover then
      Canvas.Brush.Color := LSurfaceAlt
    else
      Canvas.Brush.Color := LSurface;
    Canvas.FillRect(LRowR);

    if LIsSel then
    begin
      Canvas.Brush.Color := LAccent;
      Canvas.FillRect(Rect(0, LY + 2, LBarW, LY + LRowH - 2));
    end;

    if FShowTreeLines and (LDepth > 0) then
    begin
      Canvas.Pen.Style := psSolid;
      Canvas.Pen.Color := BlendClr(LSurface, LBorder, 0.65);
      for D := 0 to LDepth - 1 do
      begin
        LX := ScaleDip(14) + D * LIndent;
        Canvas.MoveTo(LX, LY);
        Canvas.LineTo(LX, LY + LRowH);
      end;
    end;

    LX := ScaleDip(6) + LDepth * LIndent;
    LExpR := Rect(LX, LY, LX + ScaleDip(16), LY + LRowH);
    if LNode.HasChildren then
      DrawExpander(Canvas, LExpR, LNode.Expanded, LMuted);
    Inc(LX, ScaleDip(18));

    if FShowCheckBoxes and (LNode.CheckState <> tcsNone) then
    begin
      LChkR := Rect(LX, LY, LX + ScaleDip(18), LY + LRowH);
      DrawCheckGlyph(Canvas, LChkR, LNode.CheckState, LNode.ExclusiveGroup,
        LAccent, LBorder, LSurface, LDanger);
      Inc(LX, ScaleDip(20));
    end;

    if LNode.IsLocked then
    begin
      LLockR := Rect(LX, LY, LX + ScaleDip(14), LY + LRowH);
      DrawLockGlyph(Canvas, LLockR, LAccentInk);
      Inc(LX, ScaleDip(16));
    end;

    LRightX := ClientWidth - ScaleDip(8);
    if LNode.BadgeText <> '' then
    begin
      Canvas.Font.Height := -ScaleDip(11);
      Canvas.Font.Style := [];
      LBadgeW := Canvas.TextWidth(LNode.BadgeText) + ScaleDip(12);
      LBadgeR := Rect(Max(LX + ScaleDip(24), LRightX - LBadgeW), LY + ScaleDip(5),
        LRightX, LY + LRowH - ScaleDip(5));
      case LNode.BadgeTone of
        btDanger:
          begin
            LBadgeBg := BlendClr(LSurface, LDanger, 0.16);
            LBadgeFg := LDanger;
          end;
        btWarning:
          begin
            LBadgeBg := BlendClr(LSurface, LWarning, 0.18);
            LBadgeFg := LWarning;
          end;
        btBrand:
          begin
            LBadgeBg := BlendClr(LSurface, LAccent, 0.14);
            LBadgeFg := LAccentInk;
          end;
        btSuccess:
          begin
            LBadgeBg := BlendClr(LSurface, LSuccess, 0.16);
            LBadgeFg := LSuccess;
          end;
        btNotice:
          begin
            LBadgeBg := BlendClr(LSurface, LInfo, 0.16);
            LBadgeFg := LInfo;
          end;
      else
        LBadgeBg := LSurfaceAlt;
        LBadgeFg := LMuted;
      end;
      Canvas.Brush.Style := bsSolid;
      Canvas.Brush.Color := LBadgeBg;
      Canvas.Pen.Style := psClear;
      Canvas.RoundRect(LBadgeR.Left, LBadgeR.Top, LBadgeR.Right, LBadgeR.Bottom,
        ScaleDip(6), ScaleDip(6));
      Canvas.Brush.Style := bsClear;
      Canvas.Font.Color := LBadgeFg;
      DrawTextW(Canvas.Handle, PWideChar(LNode.BadgeText), Length(LNode.BadgeText),
        LBadgeR, DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
      LRightX := LBadgeR.Left - ScaleDip(6);
    end;

    Canvas.Font.Height := -ScaleDip(13);
    if LIsExcl then
    begin
      Canvas.Font.Style := [fsStrikeOut];
      Canvas.Font.Color := LDanger;
    end
    else if LIsSel or ((FVisualMode = tvmFilterAccent) and LIsChecked) then
    begin
      Canvas.Font.Style := [fsBold];
      Canvas.Font.Color := LAccentInk;
    end
    else if LNode.Kind in [tnkRoot, tnkCategory] then
    begin
      Canvas.Font.Style := [fsBold];
      Canvas.Font.Color := LInk;
    end
    else if LNode.Kind = tnkSubCategory then
    begin
      Canvas.Font.Style := [];
      Canvas.Font.Color := BlendClr(LMuted, LInk, 0.72);
    end
    else if LNode.IsSuggested then
    begin
      Canvas.Font.Style := [fsItalic];
      Canvas.Font.Color := BlendClr(LMuted, LInfo, IfThen(THbTheme.IsDarkSurface, 0.78, 0.85));
    end
    else if LNode.Kind = tnkGroup then
    begin
      Canvas.Font.Style := [fsBold];
      Canvas.Font.Color := LInk;
    end
    else
    begin
      Canvas.Font.Style := [];
      Canvas.Font.Color := LInk;
    end;

    Canvas.Brush.Style := bsClear;
    LTextR := Rect(LX, LY, Max(LX + 10, LRightX), LY + LRowH);
    DrawTextW(Canvas.Handle, PWideChar(LNode.Text), Length(LNode.Text), LTextR,
      DT_LEFT or DT_VCENTER or DT_SINGLELINE or DT_END_ELLIPSIS or DT_NOPREFIX);
  end;
end;

procedure THbVirtualTree.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  LZone: THbTreeHitZone;
  LNode: THbTreeNode;
begin
  inherited MouseMove(Shift, X, Y);
  LNode := HitTestAt(X, Y, LZone);
  if LNode <> FHoverNode then
  begin
    FHoverNode := LNode;
    Invalidate;
  end;
end;

procedure THbVirtualTree.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  if FHoverNode <> nil then
  begin
    FHoverNode := nil;
    Invalidate;
  end;
end;

procedure THbVirtualTree.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  LZone: THbTreeHitZone;
  LNode: THbTreeNode;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if CanFocus then SetFocus;
  LNode := HitTestAt(X, Y, LZone);

  if Button = mbRight then
  begin
    if LNode <> nil then
      SelectNode(LNode, False);
    if Assigned(FOnNodeContextMenu) then
      FOnNodeContextMenu(Self, LNode, ClientToScreen(Point(X, Y)));
    Exit;
  end;

  if (Button = mbLeft) and (LNode <> nil) then
  begin
    if LZone = thzExpander then
    begin
      SetNodeExpanded(LNode, not LNode.Expanded);
      Exit;
    end;
    SelectNode(LNode, False);
    if (LZone = thzCheckbox) or (FCheckOnRowClick and (LNode.CheckState <> tcsNone)) then
      ToggleNodeCheck(LNode, False)
    else if (LZone = thzLabel) and Assigned(OnStartDrag) then
      BeginDrag(False, Max(4, ScaleDip(6)));
  end;
end;

procedure THbVirtualTree.DblClick;
var
  LPt: TPoint;
  LZone: THbTreeHitZone;
  LNode: THbTreeNode;
begin
  inherited DblClick;
  LPt := ScreenToClient(Mouse.CursorPos);
  LNode := HitTestAt(LPt.X, LPt.Y, LZone);
  if LNode = nil then Exit;
  if LNode.HasChildren then
    SetNodeExpanded(LNode, not LNode.Expanded);
  if Assigned(FOnNodeDblClick) then
    FOnNodeDblClick(Self, LNode);
end;

procedure THbVirtualTree.KeyDown(var Key: Word; Shift: TShiftState);
var
  LIdx: Integer;
begin
  inherited KeyDown(Key, Shift);
  if FVisibleNodes.Count = 0 then Exit;
  LIdx := FVisibleNodes.IndexOf(FSelectedNode);
  case Key of
    VK_DOWN:
      begin
        if LIdx < FVisibleNodes.Count - 1 then
          SelectNode(FVisibleNodes[LIdx + 1], True)
        else if LIdx < 0 then
          SelectNode(FVisibleNodes[0], True);
        Key := 0;
      end;
    VK_UP:
      begin
        if LIdx > 0 then
          SelectNode(FVisibleNodes[LIdx - 1], True)
        else if LIdx < 0 then
          SelectNode(FVisibleNodes[0], True);
        Key := 0;
      end;
    VK_RIGHT:
      begin
        if (FSelectedNode <> nil) and FSelectedNode.HasChildren then
        begin
          if not FSelectedNode.Expanded then
            SetNodeExpanded(FSelectedNode, True)
          else if FSelectedNode.Children.Count > 0 then
            SelectNode(FSelectedNode.Children[0], True);
        end;
        Key := 0;
      end;
    VK_LEFT:
      begin
        if FSelectedNode <> nil then
        begin
          if FSelectedNode.HasChildren and FSelectedNode.Expanded then
            SetNodeExpanded(FSelectedNode, False)
          else if FSelectedNode.Parent <> nil then
            SelectNode(FSelectedNode.Parent, True);
        end;
        Key := 0;
      end;
    VK_SPACE:
      begin
        if (FSelectedNode <> nil) and FShowCheckBoxes and (FSelectedNode.CheckState <> tcsNone) then
          ToggleNodeCheck(FSelectedNode, False);
        Key := 0;
      end;
  end;
end;

function THbVirtualTree.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer;
  MousePos: TPoint): Boolean;
begin
  Result := True;
  if WheelDelta > 0 then
    Dec(FScrollTop, 3)
  else
    Inc(FScrollTop, 3);
  ClampScrollTop;
  UpdateScrollBar;
  Invalidate;
end;

procedure THbVirtualTree.WMVScroll(var Message: TWMVScroll);
var
  LSI: TScrollInfo;
begin
  case Message.ScrollCode of
    SB_LINEUP: Dec(FScrollTop);
    SB_LINEDOWN: Inc(FScrollTop);
    SB_PAGEUP: Dec(FScrollTop, VisibleRowCount);
    SB_PAGEDOWN: Inc(FScrollTop, VisibleRowCount);
    SB_TOP: FScrollTop := 0;
    SB_BOTTOM: FScrollTop := Max(0, FVisibleNodes.Count - VisibleRowCount);
    SB_THUMBTRACK, SB_THUMBPOSITION:
      begin
        FillChar(LSI, SizeOf(LSI), 0);
        LSI.cbSize := SizeOf(LSI);
        LSI.fMask := SIF_TRACKPOS;
        if GetScrollInfo(Handle, SB_VERT, LSI) then
          FScrollTop := LSI.nTrackPos;
      end;
  end;
  ClampScrollTop;
  UpdateScrollBar;
  Invalidate;
end;

procedure THbVirtualTree.SetFilterText(const Value: string);
begin
  if FFilterText <> Value then
  begin
    FFilterText := Value;
    RebuildVisibleList;
  end;
end;

procedure THbVirtualTree.SetShowCheckBoxes(Value: Boolean);
begin
  if FShowCheckBoxes <> Value then
  begin
    FShowCheckBoxes := Value;
    Invalidate;
  end;
end;

procedure THbVirtualTree.SetShowTreeLines(Value: Boolean);
begin
  if FShowTreeLines <> Value then
  begin
    FShowTreeLines := Value;
    Invalidate;
  end;
end;

procedure THbVirtualTree.SetVisualMode(Value: THbTreeVisualMode);
begin
  if FVisualMode <> Value then
  begin
    FVisualMode := Value;
    Invalidate;
  end;
end;

procedure THbVirtualTree.SetCustomAccentColor(Value: TColor);
begin
  if FCustomAccentColor <> Value then
  begin
    FCustomAccentColor := Value;
    Invalidate;
  end;
end;

procedure THbVirtualTree.SetCustomAccentInk(Value: TColor);
begin
  if FCustomAccentInk <> Value then
  begin
    FCustomAccentInk := Value;
    Invalidate;
  end;
end;

procedure THbVirtualTree.SetRowHeightDip(Value: Integer);
begin
  Value := Max(20, Min(64, Value));
  if FRowHeightDip <> Value then
  begin
    FRowHeightDip := Value;
    UpdateScrollBar;
    Invalidate;
  end;
end;

end.
