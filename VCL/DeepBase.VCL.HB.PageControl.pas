{ ============================================================================
  DeepBase.VCL.HB.PageControl - Modern 4-Style Tab & PageControl for VCL

  Version: 1.1 (Delphi 13.1 on Win64)
  Description: THbPageControl (US-02 pure tab strip baseline):
               - 4 Modern Tab Styles (tsUnderline, tsSegmented, tsCard, tsChrome)
               - Closable tabs (Chrome style 'x' button)
               - Dynamic Badge counts per tab
               - Smooth active indicator rendering
               - MaxVisibleTabs overflow management ("更多 (N)" tab)
               - Full keyboard navigation (VK_LEFT, VK_RIGHT, VK_HOME, VK_END)
               - Dynamic CurrentPPI high-DPI scaling
               - High-contrast focus ring rendering
  ============================================================================ }

unit DeepBase.VCL.HB.PageControl;

interface

uses
  Winapi.Windows,
  Winapi.Messages,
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
  System.Math,
  DeepBase.HB.Core,
  DeepBase.HB.PageControl.Types,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Theme;

type
  THbTabChangeEvent = procedure(Sender: TObject; ANewIndex: Integer) of object;
  { 关闭询问。处理器内不得同步销毁本控件：需要重建时请延迟执行（如 THbDockSite.DeferTabClose），
    否则 RemoveTab 在回调返回后还要动标签表。 }
  THbTabCloseEvent = procedure(Sender: TObject; ATabIndex: Integer; var CanClose: Boolean) of object;

  /// <summary>
  /// 标签拖拽会话阶段：按下即 Press，越过阈值才 Begin，此后每次位移 Move，松手 Drop，
  /// 按下期间鼠标捕获被外部夺走 Cancel（自己松手触发的捕获释放不算）。
  /// 坐标一律为屏幕坐标，由停靠站点换算引导区。
  /// </summary>
  THbTabDragPhase = (tdpPress, tdpBegin, tdpMove, tdpDrop, tdpCancel);
  THbTabDragEvent = procedure(Sender: TObject; ATabIndex: Integer; APhase: THbTabDragPhase;
    const AScreenPt: TPoint) of object;
  THbTabPopOutEvent = procedure(Sender: TObject; ATabIndex: Integer; const ATabId: string;
    const AScreenPt: TPoint) of object;

  /// <summary>
  /// THbPageControl: Modern 4-Style Tab Control for VCL.
  /// </summary>
  THbPageControl = class(TCustomControl, IHbSurfaceProvider)
  private
    FTabs: TList<THbTabItemData>;
    FTabStyle: THbTabStyle;
    FActiveTabIndex: Integer;
    FHoverIndex: Integer;
    FCloseHoverIndex: Integer;
    FHideCloseWhenSingleTab: Boolean;
    FShowPopOutButton: Boolean;
    FTabHeight: Integer;
    FTabHeightDip: Single;
    FMaxVisibleTabs: Integer;
    FOnTabChange: THbTabChangeEvent;
    FOnTabClose: THbTabCloseEvent;
    FOnOverflowClick: THbTabOverflowEvent;
    FOnTabDrag: THbTabDragEvent;
    FOnTabPopOut: THbTabPopOutEvent;
    FDragTabIndex: Integer;
    FDraggingTabIndex: Integer;
    FDragStartScreenPt: TPoint;
    FLastDragScreenPt: TPoint;
    FDropInsertIndex: Integer;
    // 自己的 WM_LBUTTONUP 正在放鼠标捕获：此刻的 WM_CAPTURECHANGED 是松手本身，不是外部抢捕获
    FReleasingOnButtonUp: Boolean;
    function DragThresholdPx: Integer;
    procedure SetDropInsertIndex(Value: Integer);
    procedure EndTabDrag(APhase: THbTabDragPhase);
    procedure WMCaptureChanged(var Message: TMessage); message WM_CAPTURECHANGED;
    procedure WMLButtonUp(var Message: TWMLButtonUp); message WM_LBUTTONUP;
    function ScaleDIP(APixels: Single): Single;
    procedure SetTabStyle(Value: THbTabStyle);
    procedure SetActiveTabIndex(Value: Integer);
    procedure SetMaxVisibleTabs(Value: Integer);
    procedure SetTabHeight(Value: Integer);
    procedure SetHideCloseWhenSingleTab(Value: Boolean);
    function IsTabCloseVisible(Index: Integer): Boolean;
    function HasOverflow: Boolean;
    function GetOverflowRect: TRect;
  protected
    procedure Paint; override;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    function GetSurfaceColor: TAlphaColor;

    function AddTab(const AId, ATitle: string; ABadgeCount: Integer = 0; AClosable: Boolean = False): Integer;
    procedure RemoveTab(Index: Integer);
    procedure ClearTabs;
    procedure SetTabAccentColor(Index: Integer; AColor: TAlphaColor);

    function GetTabRect(Index: Integer): TRect;
    function GetCloseButtonRect(Index: Integer): TRect;
    function GetPopOutButtonRect(Index: Integer): TRect;
    function HitTestTab(X, Y: Integer): Integer;
    function GetTabAt(X, Y: Integer): Integer;
    function GetTabById(const AId: string; out AIndex: Integer): Boolean;
    function GetEffectiveVisibleCount: Integer;

    property Tabs: TList<THbTabItemData> read FTabs;
  published
    property Align;
    property Anchors;
    property TabStyle: THbTabStyle read FTabStyle write SetTabStyle default tsUnderline;
    property ActiveTabIndex: Integer read FActiveTabIndex write SetActiveTabIndex default 0;
    property TabHeight: Integer read FTabHeight write SetTabHeight default 38;
    property MaxVisibleTabs: Integer read FMaxVisibleTabs write SetMaxVisibleTabs default 0;
    property HideCloseWhenSingleTab: Boolean read FHideCloseWhenSingleTab write SetHideCloseWhenSingleTab default False;
    property ShowPopOutButton: Boolean read FShowPopOutButton write FShowPopOutButton default False;
    property OnTabChange: THbTabChangeEvent read FOnTabChange write FOnTabChange;
    property OnTabClose: THbTabCloseEvent read FOnTabClose write FOnTabClose;
    property OnTabPopOut: THbTabPopOutEvent read FOnTabPopOut write FOnTabPopOut;
    /// <summary>
    /// 标签拖拽通知。Begin/Move 的处理器不得同步销毁本控件；Drop/Cancel 之后本控件不再被触碰，
    /// 处理器可以同步重建。未接线时标签拖拽完全不产生副作用。
    /// </summary>
    property OnTabDrag: THbTabDragEvent read FOnTabDrag write FOnTabDrag;
    /// <summary>正在拖拽的标签序号，空闲时为 -1。</summary>
    property DraggingTabIndex: Integer read FDraggingTabIndex;
    /// <summary>外部拖放落在标签条上的插入位（画一条主色竖线）；-1 = 不显示。</summary>
    property DropInsertIndex: Integer read FDropInsertIndex write SetDropInsertIndex default -1;
    /// <summary>标签行矩形（控件坐标）。</summary>
    function TabStripRect: TRect;
    /// <summary>
    /// 把标签条坐标换算成插入位：落在某标签前半段 = 它的下标，后半段 = 下标 + 1，
    /// 行内空白处或"更多"钮 = 追加到末尾；不在标签行上返回 -1。
    /// </summary>
    function TabStripDropIndexAt(X, Y: Integer): Integer;
    property OnOverflowClick: THbTabOverflowEvent read FOnOverflowClick write FOnOverflowClick;
    property Enabled;
    property Visible;
    property TabStop default True;
  end;

implementation

{ THbPageControl }

function THbPageControl.ScaleDIP(APixels: Single): Single;
begin
  Result := APixels * (CurrentPPI / 96.0);
end;

procedure THbPageControl.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited ChangeScale(M, D, isDpiChange);
  if isDpiChange then
  begin
    FTabHeight := Max(24, Round(FTabHeightDip * Max(96, CurrentPPI) / 96.0));
    Invalidate;
  end;
end;

function THbPageControl.GetSurfaceColor: TAlphaColor;
begin
  Result := THbTheme.Tokens.Surface;
end;

constructor THbPageControl.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 500;
  Height := 300;
  FTabStyle := tsUnderline;
  FActiveTabIndex := 0;
  FHoverIndex := -1;
  FCloseHoverIndex := -1;
  FHideCloseWhenSingleTab := False;
  FTabHeight := 38;
  FTabHeightDip := 38.0;
  FMaxVisibleTabs := 0;
  FTabs := TList<THbTabItemData>.Create;
  FDropInsertIndex := -1;
  FDragTabIndex := -1;
  FDraggingTabIndex := -1;

  DoubleBuffered := True;
  TabStop := True;
end;

destructor THbPageControl.Destroy;
begin
  FTabs.Free;
  inherited;
end;

procedure THbPageControl.SetTabStyle(Value: THbTabStyle);
begin
  if FTabStyle <> Value then
  begin
    FTabStyle := Value;
    Invalidate;
  end;
end;

procedure THbPageControl.SetTabHeight(Value: Integer);
begin
  FTabHeight := Value;
  FTabHeightDip := Value * 96.0 / Max(96, CurrentPPI);
  Invalidate;
end;

procedure THbPageControl.SetMaxVisibleTabs(Value: Integer);
begin
  if Value < 0 then
    Value := 0;
  if FMaxVisibleTabs <> Value then
  begin
    FMaxVisibleTabs := Value;
    Invalidate;
  end;
end;

procedure THbPageControl.SetHideCloseWhenSingleTab(Value: Boolean);
begin
  if FHideCloseWhenSingleTab <> Value then
  begin
    FHideCloseWhenSingleTab := Value;
    FCloseHoverIndex := -1;
    Invalidate;
  end;
end;

function THbPageControl.IsTabCloseVisible(Index: Integer): Boolean;
begin
  Result := (Index >= 0) and (Index < FTabs.Count) and FTabs[Index].IsClosable and
    (not (FHideCloseWhenSingleTab and (FTabs.Count <= 1)));
end;

function THbPageControl.HasOverflow: Boolean;
begin
  Result := (FMaxVisibleTabs > 0) and (FTabs.Count > FMaxVisibleTabs);
end;

function THbPageControl.GetEffectiveVisibleCount: Integer;
begin
  if HasOverflow then
    Result := FMaxVisibleTabs
  else
    Result := FTabs.Count;
end;

procedure THbPageControl.SetActiveTabIndex(Value: Integer);
begin
  if (Value >= 0) and (Value < FTabs.Count) and (FActiveTabIndex <> Value) then
  begin
    FActiveTabIndex := Value;
    Invalidate;
    if Assigned(FOnTabChange) then
      FOnTabChange(Self, FActiveTabIndex);
  end;
end;

function THbPageControl.AddTab(const AId, ATitle: string; ABadgeCount: Integer; AClosable: Boolean): Integer;
var
  T: THbTabItemData;
begin
  T.Id := AId;
  T.Title := ATitle;
  T.IconSvg := '';
  T.BadgeCount := ABadgeCount;
  T.IsClosable := AClosable;
  T.IsEnabled := True;
  T.IsVisible := True;
  T.AccentColor := 0;
  T.Tag := 0;
  Result := FTabs.Add(T);
  if FTabs.Count = 1 then
    FActiveTabIndex := 0;
  Invalidate;
end;

procedure THbPageControl.SetTabAccentColor(Index: Integer; AColor: TAlphaColor);
var
  Item: THbTabItemData;
begin
  if (Index >= 0) and (Index < FTabs.Count) then
  begin
    Item := FTabs[Index];
    if Item.AccentColor <> AColor then
    begin
      Item.AccentColor := AColor;
      FTabs[Index] := Item;
      Invalidate;
    end;
  end;
end;

procedure THbPageControl.RemoveTab(Index: Integer);
var
  CanClose: Boolean;
begin
  FDragTabIndex := -1;
  FDraggingTabIndex := -1;
  if (Index >= 0) and (Index < FTabs.Count) then
  begin
    CanClose := True;
    if Assigned(FOnTabClose) then
      FOnTabClose(Self, Index, CanClose);

    if CanClose and (Index >= 0) and (Index < FTabs.Count) then
    begin
      FTabs.Delete(Index);
      if FActiveTabIndex > Index then
        Dec(FActiveTabIndex)
      else if FActiveTabIndex >= FTabs.Count then
        FActiveTabIndex := FTabs.Count - 1;
      FHoverIndex := -1;
      FCloseHoverIndex := -1;
      Invalidate;
    end;
  end;
end;

procedure THbPageControl.ClearTabs;
begin
  FDragTabIndex := -1;
  FDraggingTabIndex := -1;
  FTabs.Clear;
  FActiveTabIndex := -1;
  FHoverIndex := -1;
  FCloseHoverIndex := -1;
  Invalidate;
end;

function THbPageControl.GetTabById(const AId: string; out AIndex: Integer): Boolean;
var
  I: Integer;
begin
  for I := 0 to FTabs.Count - 1 do
  begin
    if SameText(FTabs[I].Id, AId) then
    begin
      AIndex := I;
      Exit(True);
    end;
  end;
  AIndex := -1;
  Result := False;
end;

function THbPageControl.GetTabRect(Index: Integer): TRect;
var
  I: Integer;
  CurX, TabW, TextW: Integer;
  Tokens: THbTokens;
  EffCount: Integer;
begin
  if (Index < 0) or (Index >= FTabs.Count) then
    Exit(Rect(0, 0, 0, 0));

  EffCount := GetEffectiveVisibleCount;
  if HasOverflow and (Index >= EffCount) then
    Exit(GetOverflowRect);

  Tokens := THbTheme.Tokens;
  Canvas.Font.Name := Tokens.FontFamily;
  Canvas.Font.Size := Round(Tokens.SizeS);
  Canvas.Font.Style := [fsBold];

  CurX := Round(ScaleDIP(8.0));
  for I := 0 to Index do
  begin
    TextW := Canvas.TextWidth(FTabs[I].Title);
    TabW := TextW + Round(ScaleDIP(Tokens.SpaceM * 2));
    if FTabs[I].BadgeCount > 0 then
    begin
      var BdgChars := Length(IntToStr(FTabs[I].BadgeCount));
      TabW := TabW + Round(ScaleDIP(Max(24.0, 14.0 + BdgChars * 8.0)));
    end;
    if IsTabCloseVisible(I) then
      TabW := TabW + Round(ScaleDIP(18.0));
    if FShowPopOutButton then TabW := TabW + Round(ScaleDIP(18.0));
    if TabW < Round(ScaleDIP(60.0)) then
      TabW := Round(ScaleDIP(60.0));

    if I = Index then
      Exit(Rect(CurX, 0, CurX + TabW, FTabHeight));
    Inc(CurX, TabW + Round(ScaleDIP(6.0)));
  end;
  Result := Rect(0, 0, 0, 0);
end;

function THbPageControl.GetCloseButtonRect(Index: Integer): TRect;
var
  TabR: TRect;
  BtnSize, RightPad, TopY: Integer;
begin
  if (Index < 0) or (Index >= GetEffectiveVisibleCount) or (not IsTabCloseVisible(Index)) then
    Exit(TRect.Empty);
  TabR := GetTabRect(Index);
  if TabR.IsEmpty then
    Exit(TRect.Empty);
  BtnSize := Max(12, Round(ScaleDIP(16.0)));
  RightPad := Round(ScaleDIP(4.0));
  TopY := TabR.Top + Max(1, (TabR.Height - BtnSize) div 2);
  Result := Rect(TabR.Right - RightPad - BtnSize, TopY, TabR.Right - RightPad, TopY + BtnSize);
end;

function THbPageControl.GetPopOutButtonRect(Index: Integer): TRect;
var TabR: TRect; BtnSize, RightOffset, TopY: Integer;
begin
  if (not FShowPopOutButton) or (Index < 0) or (Index >= GetEffectiveVisibleCount) then Exit(TRect.Empty);
  TabR := GetTabRect(Index);
  if TabR.IsEmpty then Exit(TRect.Empty);
  BtnSize := Max(12, Round(ScaleDIP(16.0)));
  RightOffset := Round(ScaleDIP(4.0));
  if IsTabCloseVisible(Index) then Inc(RightOffset, BtnSize + Round(ScaleDIP(2.0)));
  TopY := TabR.Top + Max(1, (TabR.Height - BtnSize) div 2);
  Result := Rect(TabR.Right - RightOffset - BtnSize, TopY, TabR.Right - RightOffset, TopY + BtnSize);
end;

function THbPageControl.GetOverflowRect: TRect;
var
  EffCount, I: Integer;
  CurX, TabW, TextW: Integer;
  Tokens: THbTokens;
  OverflowW: Integer;
begin
  if not HasOverflow then
    Exit(Rect(0, 0, 0, 0));

  EffCount := FMaxVisibleTabs;
  Tokens := THbTheme.Tokens;
  Canvas.Font.Name := Tokens.FontFamily;
  Canvas.Font.Size := Round(Tokens.SizeS);
  Canvas.Font.Style := [fsBold];

  CurX := Round(ScaleDIP(8.0));
  for I := 0 to EffCount - 1 do
  begin
    TextW := Canvas.TextWidth(FTabs[I].Title);
    TabW := TextW + Round(ScaleDIP(Tokens.SpaceM * 2));
    if FTabs[I].BadgeCount > 0 then
    begin
      var BdgChars := Length(IntToStr(FTabs[I].BadgeCount));
      TabW := TabW + Round(ScaleDIP(Max(24.0, 14.0 + BdgChars * 8.0)));
    end;
    if IsTabCloseVisible(I) then
      TabW := TabW + Round(ScaleDIP(18.0));
    if FShowPopOutButton then TabW := TabW + Round(ScaleDIP(18.0));
    if TabW < Round(ScaleDIP(60.0)) then
      TabW := Round(ScaleDIP(60.0));

    Inc(CurX, TabW + Round(ScaleDIP(6.0)));
  end;

  OverflowW := Round(ScaleDIP(80.0));
  Result := Rect(CurX, 0, CurX + OverflowW, FTabHeight);
end;

function THbPageControl.HitTestTab(X, Y: Integer): Integer;
var
  I, EffCount: Integer;
  R: TRect;
begin
  Result := -1;
  if (Y >= 0) and (Y <= FTabHeight) then
  begin
    EffCount := GetEffectiveVisibleCount;
    for I := 0 to EffCount - 1 do
    begin
      R := GetTabRect(I);
      if PtInRect(R, Point(X, Y)) then
        Exit(I);
    end;

    if HasOverflow then
    begin
      R := GetOverflowRect;
      if PtInRect(R, Point(X, Y)) then
      begin
        if FActiveTabIndex >= EffCount then
          Exit(FActiveTabIndex)
        else
          Exit(EffCount);
      end;
    end;
  end;
end;

function THbPageControl.GetTabAt(X, Y: Integer): Integer;
begin
  Result := HitTestTab(X, Y);
end;

procedure THbPageControl.SetDropInsertIndex(Value: Integer);
begin
  Value := EnsureRange(Value, -1, FTabs.Count);
  if FDropInsertIndex <> Value then
  begin
    FDropInsertIndex := Value;
    Invalidate;
  end;
end;

function THbPageControl.TabStripRect: TRect;
begin
  Result := Rect(0, 0, Width, FTabHeight);
end;

function THbPageControl.TabStripDropIndexAt(X, Y: Integer): Integer;
var
  R: TRect;
begin
  Result := -1;
  if (FTabs.Count = 0) or (Y < 0) or (Y > FTabHeight) then
    Exit;
  Result := HitTestTab(X, Y);
  if (Result < 0) or (Result >= GetEffectiveVisibleCount) then
    Exit(FTabs.Count);
  R := GetTabRect(Result);
  if X > R.Left + (R.Width div 2) then
    Inc(Result);
end;

function THbPageControl.DragThresholdPx: Integer;
begin
  Result := Max(6, Round(6.0 * Max(96, CurrentPPI) / 96.0));
end;

procedure THbPageControl.EndTabDrag(APhase: THbTabDragPhase);
var
  Idx: Integer;
  WasDragging: Boolean;
begin
  Idx := FDragTabIndex;
  WasDragging := FDraggingTabIndex >= 0;
  FDragTabIndex := -1;
  FDraggingTabIndex := -1;
  if Idx < 0 then
    Exit;
  Cursor := crDefault;
  if WasDragging then
    Invalidate;
  // 先清空状态再放捕获：ReleaseCapture 会同步送来 WM_CAPTURECHANGED，此时不得再触发 Cancel
  MouseCapture := False;
  if Assigned(FOnTabDrag) then
    FOnTabDrag(Self, Idx, APhase, FLastDragScreenPt);
end;

procedure THbPageControl.WMLButtonUp(var Message: TWMLButtonUp);
begin
  // VCL 基类的 WM_LBUTTONUP 先释放鼠标捕获、再调 MouseUp，ReleaseCapture 会同步送来 WM_CAPTURECHANGED。
  // 那是松手本身，不是外部抢捕获：会话必须活到 MouseUp 收成 Drop，否则真实鼠标拖放永远落不了点
  // （直接调 MouseUp 的调用方不经过这条路径，测不出来）。
  FReleasingOnButtonUp := True;
  try
    inherited;
  finally
    FReleasingOnButtonUp := False;
  end;
end;

procedure THbPageControl.WMCaptureChanged(var Message: TMessage);
begin
  inherited;
  // 只按下未成拖的会话同样要收：宿主在 Press 时已登记了会话
  if (FDragTabIndex >= 0) and (not FReleasingOnButtonUp) then
    EndTabDrag(tdpCancel);
end;

procedure THbPageControl.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  I, EffCount, NewHover, NewCloseHover: Integer;
  Pt, ScreenPt: TPoint;
  Threshold: Integer;
begin
  inherited;
  Pt := Point(X, Y);
  // 按住标签移动：越过阈值才成拖（按下本身不算拖，单击仍只是切换标签）
  if (FDragTabIndex >= 0) and (FDragTabIndex < FTabs.Count) then
  begin
    ScreenPt := ClientToScreen(Pt);
    FLastDragScreenPt := ScreenPt;
    if FDraggingTabIndex < 0 then
    begin
      Threshold := DragThresholdPx;
      if (Abs(ScreenPt.X - FDragStartScreenPt.X) >= Threshold) or
         (Abs(ScreenPt.Y - FDragStartScreenPt.Y) >= Threshold) then
      begin
        FDraggingTabIndex := FDragTabIndex;
        Cursor := crDrag;
        Invalidate;
        if Assigned(FOnTabDrag) then
          FOnTabDrag(Self, FDraggingTabIndex, tdpBegin, ScreenPt);
        Exit;
      end;
    end
    else
    begin
      // 拖拽通知放在最后：处理器同步重建后本方法不得再触碰 Self
      if Assigned(FOnTabDrag) then
        FOnTabDrag(Self, FDraggingTabIndex, tdpMove, ScreenPt);
      Exit;
    end;
  end;
  NewHover := HitTestTab(X, Y);
  NewCloseHover := -1;
  EffCount := GetEffectiveVisibleCount;
  for I := 0 to EffCount - 1 do
  begin
    if IsTabCloseVisible(I) and PtInRect(GetCloseButtonRect(I), Pt) then
    begin
      NewCloseHover := I;
      Break;
    end;
  end;

  if (NewHover >= 0) or (NewCloseHover >= 0) then
    Cursor := crHandPoint
  else
    Cursor := crDefault;

  if (FHoverIndex <> NewHover) or (FCloseHoverIndex <> NewCloseHover) then
  begin
    FHoverIndex := NewHover;
    FCloseHoverIndex := NewCloseHover;
    Invalidate;
  end;
end;

procedure THbPageControl.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  if (FHoverIndex >= 0) or (FCloseHoverIndex >= 0) then
  begin
    FHoverIndex := -1;
    FCloseHoverIndex := -1;
    Cursor := crDefault;
    Invalidate;
  end;
end;

procedure THbPageControl.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  I, ClickedTab, EffCount, NextOverflowIdx: Integer;
  Pt: TPoint;
begin
  inherited;
  if CanFocus and Showing then SetFocus;
  if Button = mbLeft then
  begin
    FDragTabIndex := -1;
    FDraggingTabIndex := -1;
    Pt := Point(X, Y);
    EffCount := GetEffectiveVisibleCount;
    if HasOverflow and PtInRect(GetOverflowRect, Pt) then
    begin
      if FActiveTabIndex < EffCount then
        NextOverflowIdx := EffCount
      else
      begin
        NextOverflowIdx := FActiveTabIndex + 1;
        if NextOverflowIdx >= FTabs.Count then
          NextOverflowIdx := EffCount;
      end;
      SetActiveTabIndex(NextOverflowIdx);
      if Assigned(FOnOverflowClick) and (NextOverflowIdx >= 0) and (NextOverflowIdx < FTabs.Count) then
        FOnOverflowClick(Self, NextOverflowIdx, FTabs[NextOverflowIdx].Id);
      Exit;
    end;

    // Close / PopOut micro-buttons run before tab activation
    for I := 0 to EffCount - 1 do
    begin
      if IsTabCloseVisible(I) and PtInRect(GetCloseButtonRect(I), Pt) then
      begin
        RemoveTab(I); // 询问 OnTabClose 恰好一次，同意才移除
        Exit;
      end;
      if FShowPopOutButton and PtInRect(GetPopOutButtonRect(I), Pt) then
      begin if Assigned(FOnTabPopOut) and (I < FTabs.Count) then FOnTabPopOut(Self, I, FTabs[I].Id, ClientToScreen(Pt)); Exit; end;
    end;

    ClickedTab := HitTestTab(X, Y);
    if (ClickedTab >= 0) and (ClickedTab < FTabs.Count) then
    begin
      SetActiveTabIndex(ClickedTab);
      // 按下只武装拖拽；是否成拖由后续位移是否越过阈值决定。通知放最后：处理器可同步重建
      FDragTabIndex := ClickedTab;
      FDragStartScreenPt := ClientToScreen(Pt);
      FLastDragScreenPt := FDragStartScreenPt;
      if Assigned(FOnTabDrag) then
        FOnTabDrag(Self, ClickedTab, tdpPress, FDragStartScreenPt);
    end;
  end;
end;

procedure THbPageControl.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  // 未成拖的按下也以 Drop 收尾：是否真的落点由宿主按"是否移动过"决定
  if (Button = mbLeft) and (FDragTabIndex >= 0) then
    EndTabDrag(tdpDrop);
end;

procedure THbPageControl.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  case Key of
    VK_LEFT:
      begin
        if FActiveTabIndex > 0 then
          SetActiveTabIndex(FActiveTabIndex - 1);
      end;
    VK_RIGHT:
      begin
        if FActiveTabIndex < FTabs.Count - 1 then
          SetActiveTabIndex(FActiveTabIndex + 1);
      end;
    VK_HOME:
      begin
        if FTabs.Count > 0 then
          SetActiveTabIndex(0);
      end;
    VK_END:
      begin
        if FTabs.Count > 0 then
          SetActiveTabIndex(FTabs.Count - 1);
      end;
  end;
end;

procedure THbPageControl.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  PenBorder, PenActive, PenCard, PenFocus: TGPPen;
  FontFamily: TGPFontFamily;
  FontNormal, FontBold, FontBadge: TGPFont;
  StrFmtCenter: TGPStringFormat;
  I, EffCount: Integer;
  TabRect, OFRect: TRect;
  TabRects, CloseRects: TArray<TRect>;
  RTab: TGPRectF;
  IsActive: Boolean;
  OFTitle: string;
  BrushDrag: TGPSolidBrush;
begin
  Tokens := THbTheme.Tokens;

  // Pre-compute all tab/close/overflow geometry BEFORE creating TGPGraphics on Canvas.Handle:
  // calling GDI Canvas.Font / Canvas.TextWidth while a GDI+ Graphics owns the HDC causes
  // corrupt text width measurements and misaligned tab/accent rectangles.
  EffCount := GetEffectiveVisibleCount;
  SetLength(TabRects, EffCount);
  SetLength(CloseRects, EffCount);
  for I := 0 to EffCount - 1 do
  begin
    TabRects[I] := GetTabRect(I);
    if IsTabCloseVisible(I) then
      CloseRects[I] := GetCloseButtonRect(I)
    else
      CloseRects[I] := TRect.Empty;
  end;
  if HasOverflow then
    OFRect := GetOverflowRect
  else
    OFRect := TRect.Empty;

  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);

    // Background
    PenBorder := TGPPen.Create(ColorToARGB(Tokens.Border), 1.0);
    try
      Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Surface)),
        MakeRect(0.0, 0.0, Single(Width), Single(Height)));
      // Header dividing line
      Graphics.DrawLine(PenBorder, 0.0, Single(FTabHeight), Single(Width), Single(FTabHeight));
    finally
      PenBorder.Free;
    end;

    FontFamily := TGPFontFamily.Create(Tokens.FontFamily);
    try
      FontNormal := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeS), FontStyleRegular, UnitPixel);
      FontBold := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeS), FontStyleBold, UnitPixel);
      FontBadge := TGPFont.Create(FontFamily, ScaleDIP(Tokens.SizeXS), FontStyleBold, UnitPixel);
      PenActive := TGPPen.Create(ColorToARGB(Tokens.Primary), 2.5);
      PenFocus := TGPPen.Create(ColorToARGB(Tokens.FocusRing), 2.0);
      StrFmtCenter := TGPStringFormat.Create;
      try
        StrFmtCenter.SetAlignment(StringAlignmentCenter);
        StrFmtCenter.SetLineAlignment(StringAlignmentCenter);
        StrFmtCenter.SetFormatFlags(StringFormatFlagsNoWrap);
        StrFmtCenter.SetTrimming(StringTrimmingEllipsisCharacter);

        for I := 0 to EffCount - 1 do
        begin
          TabRect := TabRects[I];
          RTab := MakeRect(Single(TabRect.Left), Single(TabRect.Top), Single(TabRect.Width), Single(TabRect.Height));
          IsActive := (I = FActiveTabIndex);

          // 被拖起的标签只留半透明底影，视觉上表示"已离位"
          if I = FDraggingTabIndex then
          begin
            BrushDrag := TGPSolidBrush.Create(ColorToARGB(HbColorWithAlpha(Tokens.Surface, 140)));
            try
              Graphics.FillRectangle(BrushDrag, RTab);
            finally
              BrushDrag.Free;
            end;
            Continue;
          end;

          case FTabStyle of
            tsSegmented:
            begin
              if IsActive then
              begin
                Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Primary)),
                  MakeRect(Single(TabRect.Left), Single(TabRect.Top) + 4.0, Single(TabRect.Width), Single(TabRect.Height) - 8.0));
              end;
            end;

            tsCard:
            begin
              if IsActive then
              begin
                PenCard := TGPPen.Create(ColorToARGB(Tokens.Border), 1.0);
                try
                  Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Surface)),
                    MakeRect(Single(TabRect.Left), Single(TabRect.Top) + 2.0, Single(TabRect.Width), Single(TabRect.Height) - 2.0));
                  Graphics.DrawLine(PenCard, Single(TabRect.Left), Single(TabRect.Top) + 2.0, Single(TabRect.Left), Single(TabRect.Bottom));
                  Graphics.DrawLine(PenCard, Single(TabRect.Left), Single(TabRect.Top) + 2.0, Single(TabRect.Right), Single(TabRect.Top) + 2.0);
                  Graphics.DrawLine(PenCard, Single(TabRect.Right), Single(TabRect.Top) + 2.0, Single(TabRect.Right), Single(TabRect.Bottom));
                finally
                  PenCard.Free;
                end;
              end
              else
              begin
                Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.SurfaceAlt)),
                  MakeRect(Single(TabRect.Left), Single(TabRect.Top) + 4.0, Single(TabRect.Width), Single(TabRect.Height) - 4.0));
              end;
            end;

            tsChrome:
            begin
              if IsActive then
              begin
                Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.SurfaceAlt)),
                  MakeRect(Single(TabRect.Left), Single(TabRect.Top) + 2.0, Single(TabRect.Width), Single(TabRect.Height) - 2.0));
              end;
            end;
          end;

          // Draw Optional Top Accent Bar per Tab
          if FTabs[I].AccentColor <> 0 then
          begin
            var AccArgb: TAlphaColor := FTabs[I].AccentColor;
            if (AccArgb and $FF000000) = 0 then
              AccArgb := AccArgb or $FF000000;
            if not IsActive then
            begin
              var AByte: Byte := (AccArgb shr 24) and $FF;
              AByte := Byte((Integer(AByte) * 60) div 100);
              AccArgb := (AccArgb and $00FFFFFF) or (TAlphaColor(AByte) shl 24);
            end;
            var AccTop: Single := RTab.Y;
            if FTabStyle = tsCard then
            begin
              if IsActive then
                AccTop := RTab.Y + 2.0
              else
                AccTop := RTab.Y + 4.0;
            end
            else if (FTabStyle = tsChrome) and IsActive then
              AccTop := RTab.Y + 2.0;
            Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(AccArgb),
              MakeRect(RTab.X + ScaleDIP(4.0), AccTop, Max(ScaleDIP(4.0), RTab.Width - ScaleDIP(8.0)), ScaleDIP(2.5)));
          end;

          // Draw Dynamic Badge Count & Close Button Slots
          var BdgText := '';
          var BdgW: Single := 0.0;
          var BdgH: Single := ScaleDIP(16.0);
          var CloseVisible := IsTabCloseVisible(I);
          var CloseReserve: Single := 0.0;
          if CloseVisible then
            CloseReserve := ScaleDIP(18.0);
          if FShowPopOutButton then CloseReserve := CloseReserve + ScaleDIP(18.0);
          var RightReserved: Single := CloseReserve;
          if FTabs[I].BadgeCount > 0 then
          begin
            BdgText := IntToStr(FTabs[I].BadgeCount);
            BdgW := Max(ScaleDIP(20.0), ScaleDIP(10.0 + Length(BdgText) * 7.5));
            RightReserved := RightReserved + BdgW + ScaleDIP(8.0);
          end;

          var RText := MakeRect(RTab.X + ScaleDIP(6.0), RTab.Y,
            Max(ScaleDIP(16.0), RTab.Width - ScaleDIP(10.0) - RightReserved), RTab.Height);

          // Draw Caption
          if IsActive then
          begin
            if FTabStyle = tsSegmented then
            begin
              Graphics.DrawString(FTabs[I].Title, Length(FTabs[I].Title), FontBold, RText, StrFmtCenter,
                THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.OnPrimary)));
            end
            else
            begin
              Graphics.DrawString(FTabs[I].Title, Length(FTabs[I].Title), FontBold, RText, StrFmtCenter,
                THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Ink)));
              if FTabStyle = tsUnderline then
                Graphics.DrawLine(PenActive, Single(TabRect.Left) + 8.0, Single(FTabHeight) - 1.0, Single(TabRect.Right) - 8.0, Single(FTabHeight) - 1.0);
            end;

            // Draw Focus Ring if Focused
            if Focused then
              Graphics.DrawRectangle(PenFocus, Single(TabRect.Left) + 2.0, Single(TabRect.Top) + 2.0, Single(TabRect.Width) - 4.0, Single(TabRect.Height) - 4.0);
          end
          else
          begin
            Graphics.DrawString(FTabs[I].Title, Length(FTabs[I].Title), FontNormal, RText, StrFmtCenter,
              THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.InkMuted)));
          end;

          // Draw Pill Badge Count to the left of close button (if any)
          if FTabs[I].BadgeCount > 0 then
          begin
            var BdgRect := MakeRect(Single(TabRect.Right) - CloseReserve - BdgW - ScaleDIP(6.0),
              Single(TabRect.Top) + (FTabHeight - BdgH) * 0.5, BdgW, BdgH);
            var BdgPath := HbCreateRoundRectPath(BdgRect, BdgH * 0.5);
            try
              Graphics.FillPath(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Primary)), BdgPath);
            finally
              BdgPath.Free;
            end;
            Graphics.DrawString(BdgText, Length(BdgText), FontBadge, BdgRect, StrFmtCenter,
              THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.OnPrimary)));
          end;

          if FShowPopOutButton then
          begin
            var PR := GetPopOutButtonRect(I);
            var PenPop := TGPPen.Create(ColorToARGB(Tokens.InkMuted), Max(1.1, ScaleDIP(1.2)));
            try
              var PX := Single(PR.Left) + ScaleDIP(3.0); var PY := Single(PR.Top) + ScaleDIP(3.0);
              var PW := Max(ScaleDIP(8.0), Single(PR.Width) - ScaleDIP(6.0));
              Graphics.DrawRectangle(PenPop, PX, PY + ScaleDIP(2.0), PW - ScaleDIP(2.0), PW - ScaleDIP(2.0));
              Graphics.DrawLine(PenPop, PX + ScaleDIP(3.0), PY + PW - ScaleDIP(3.0), PX + PW, PY);
            finally PenPop.Free; end;
          end;

          // Draw Vector Close ('x') Button
          if CloseVisible then
          begin
            var CR := CloseRects[I];
            var CRF := MakeRect(Single(CR.Left), Single(CR.Top), Single(CR.Width), Single(CR.Height));
            if I = FCloseHoverIndex then
            begin
              var HoverBg := HbCreateRoundRectPath(CRF, CRF.Width * 0.5);
              try
                Graphics.FillPath(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Border)), HoverBg);
              finally
                HoverBg.Free;
              end;
            end;
            // 令牌是 alpha=FF 的 TAlphaColor；经 TColor 中转会在 {$R+} 下越界（ERangeError 中止 Paint）
            var CrossColor: TAlphaColor;
            if IsActive and (FTabStyle = tsSegmented) then
              CrossColor := Tokens.OnPrimary
            else if I = FCloseHoverIndex then
              CrossColor := Tokens.Ink
            else
              CrossColor := Tokens.InkMuted;
            var PenCross := TGPPen.Create(ColorToARGB(CrossColor), Max(1.2, ScaleDIP(1.4)));
            try
              PenCross.SetStartCap(LineCapRound);
              PenCross.SetEndCap(LineCapRound);
              var CX := CRF.X + CRF.Width * 0.5;
              var CY := CRF.Y + CRF.Height * 0.5;
              var HalfArm := ScaleDIP(3.5);
              Graphics.DrawLine(PenCross, CX - HalfArm, CY - HalfArm, CX + HalfArm, CY + HalfArm);
              Graphics.DrawLine(PenCross, CX - HalfArm, CY + HalfArm, CX + HalfArm, CY - HalfArm);
            finally
              PenCross.Free;
            end;
          end;
        end;

        // Draw Overflow Tab if configured
        if HasOverflow then
        begin
          RTab := MakeRect(Single(OFRect.Left), Single(OFRect.Top), Single(OFRect.Width), Single(OFRect.Height));
          IsActive := (FActiveTabIndex >= EffCount);

          if IsActive then
            OFTitle := '更多: ' + FTabs[FActiveTabIndex].Title
          else
            OFTitle := '更多 (' + IntToStr(FTabs.Count - EffCount) + ')';

          if IsActive then
          begin
            Graphics.DrawString(OFTitle, Length(OFTitle), FontBold, RTab, StrFmtCenter,
              THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Ink)));
            if FTabStyle = tsUnderline then
              Graphics.DrawLine(PenActive, Single(OFRect.Left) + 8.0, Single(FTabHeight) - 1.0, Single(OFRect.Right) - 8.0, Single(FTabHeight) - 1.0);

            if Focused then
              Graphics.DrawRectangle(PenFocus, Single(OFRect.Left) + 2.0, Single(OFRect.Top) + 2.0, Single(OFRect.Width) - 4.0, Single(OFRect.Height) - 4.0);
          end
          else
          begin
            Graphics.DrawString(OFTitle, Length(OFTitle), FontNormal, RTab, StrFmtCenter,
              THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.InkMuted)));
          end;
        end;

        // 外部拖放的插入位：标签间隙里一条主色竖线
        if (FDropInsertIndex >= 0) and (FDropInsertIndex <= EffCount) then
        begin
          var MarkerX: Single;
          if FDropInsertIndex < EffCount then
            MarkerX := Single(TabRects[FDropInsertIndex].Left) - ScaleDIP(3.0)
          else if EffCount > 0 then
            MarkerX := Single(TabRects[EffCount - 1].Right) + ScaleDIP(3.0)
          else
            MarkerX := ScaleDIP(8.0);
          var PenMarker := TGPPen.Create(ColorToARGB(Tokens.Primary), Max(2.0, ScaleDIP(2.0)));
          try
            Graphics.DrawLine(PenMarker, MarkerX, ScaleDIP(6.0), MarkerX, Single(FTabHeight) - ScaleDIP(6.0));
          finally
            PenMarker.Free;
          end;
        end;

      finally
        StrFmtCenter.Free;
        PenFocus.Free;
        PenActive.Free;
        FontBadge.Free;
        FontBold.Free;
        FontNormal.Free;
      end;
    finally
      FontFamily.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

end.
