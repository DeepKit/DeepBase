{ ============================================================================
  DeepBase.VCL.HB.NavTree - Multi-Tree Navigation & Collapsible Mini Rail for VCL

  Version: 1.0 (Delphi 13.1 on Win64)
  Description: THbNavTree:
               - Multi-level tree navigation with Section Group Headers
               - Instant search & fuzzy filter box
               - 240px expanded ⇄ 48px Mini Rail smooth toggle
               - Badge counts, shortcuts, and token-driven focus feedback
  ============================================================================ }

unit DeepBase.VCL.HB.NavTree;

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
  Vcl.ExtCtrls,
  Vcl.StdCtrls,
  DeepBase.HB.Core,
  DeepBase.HB.NavTree.Types,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Theme;

type
  THbNavNodeSelectEvent = procedure(Sender: TObject; const ANodeId: string) of object;

  /// <summary>
  /// THbNavTree: Modern Sidebar Multi-Tree Navigation Component for VCL.
  /// </summary>
  THbNavTree = class(TCustomControl)
  private
    FItems: TList<THbNavItemData>;
    FSelectedId: string;
    FHoverIndex: Integer;
    FIsCollapsed: Boolean;
    FExpandedWidth: Integer;
    FCollapsedWidth: Integer;
    FMiniRailShowCaption: Boolean;
    FSearchFilter: string;
    FThemeRefreshCount: Integer;
    FOnNodeSelect: THbNavNodeSelectEvent;

    // Cached GDI+ format objects
    FFontFamily: TGPFontFamily;
    FStrFmtNear: TGPStringFormat;
    FStrFmtFar: TGPStringFormat;
    FStrFmtCenter: TGPStringFormat;

    procedure SetIsCollapsed(Value: Boolean);
    procedure SetMiniRailShowCaption(Value: Boolean);
    procedure SetSearchFilter(const Value: string);
    procedure HandleThemeChanged(Sender: TObject);
    function IsItemDisplayed(const AItem: THbNavItemData; const AQuery: string): Boolean;
    function GetItemHeightPx(const AItem: THbNavItemData): Integer;
    function GetItemAt(X, Y: Integer): Integer;
    function ScaleDIP(APixels: Single): Single;
  protected
    procedure Paint; override;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure AddSection(const ATitle: string);
    procedure AddItem(const AId, ATitle: string; const ABadge: string = '';
      const AShortcut: string = ''; const AParentId: string = '');
    procedure AddFooterItem(const AId, ATitle: string; const ABadge: string = '';
      const AShortcut: string = '');
    procedure AddDivider;
    procedure Clear;

    function GetItemRect(Index: Integer): TRect;
    function GetFooterDividerY: Integer;
    procedure SelectNode(const AId: string);
    procedure ActivateNode(const AId: string);
    procedure ToggleRail;

    property Items: TList<THbNavItemData> read FItems;
    property SelectedId: string read FSelectedId write SelectNode;
    property ThemeRefreshCount: Integer read FThemeRefreshCount;
  published
    property Align;
    property Anchors;
    property IsCollapsed: Boolean read FIsCollapsed write SetIsCollapsed default False;
    property ExpandedWidth: Integer read FExpandedWidth write FExpandedWidth default 230;
    property CollapsedWidth: Integer read FCollapsedWidth write FCollapsedWidth default 52;
    property MiniRailShowCaption: Boolean read FMiniRailShowCaption write SetMiniRailShowCaption default False;
    property SearchFilter: string read FSearchFilter write SetSearchFilter;
    property OnNodeSelect: THbNavNodeSelectEvent read FOnNodeSelect write FOnNodeSelect;
  end;

implementation

{ THbNavTree }

function THbNavTree.ScaleDIP(APixels: Single): Single;
begin
  var LPPI := CurrentPPI;
  if LPPI <= 0 then
    LPPI := 96;
  Result := APixels * (LPPI / 96.0);
end;

procedure THbNavTree.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited ChangeScale(M, D, isDpiChange);
  if isDpiChange then
    Invalidate;
end;

constructor THbNavTree.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FExpandedWidth := 230;
  FCollapsedWidth := 52;
  Width := FExpandedWidth;
  Height := 500;
  FIsCollapsed := False;
  FMiniRailShowCaption := False;
  FSelectedId := '';
  FHoverIndex := -1;
  FSearchFilter := '';
  FThemeRefreshCount := 0;
  FItems := TList<THbNavItemData>.Create;

  FFontFamily := TGPFontFamily.Create(THbTheme.Tokens.FontFamily);
  FStrFmtNear := TGPStringFormat.Create;
  FStrFmtNear.SetAlignment(StringAlignmentNear);
  FStrFmtNear.SetLineAlignment(StringAlignmentCenter);
  FStrFmtFar := TGPStringFormat.Create;
  FStrFmtFar.SetAlignment(StringAlignmentFar);
  FStrFmtFar.SetLineAlignment(StringAlignmentCenter);
  FStrFmtCenter := TGPStringFormat.Create;
  FStrFmtCenter.SetAlignment(StringAlignmentCenter);
  FStrFmtCenter.SetLineAlignment(StringAlignmentCenter);

  DoubleBuffered := True;
  TabStop := True;
  THbTheme.AddListener(HandleThemeChanged);
end;

destructor THbNavTree.Destroy;
begin
  THbTheme.RemoveListener(HandleThemeChanged);
  FreeAndNil(FStrFmtCenter);
  FreeAndNil(FStrFmtFar);
  FreeAndNil(FStrFmtNear);
  FreeAndNil(FFontFamily);
  FItems.Free;
  inherited;
end;

procedure THbNavTree.HandleThemeChanged(Sender: TObject);
begin
  if csDestroying in ComponentState then
    Exit;
  FreeAndNil(FFontFamily);
  FFontFamily := TGPFontFamily.Create(THbTheme.Tokens.FontFamily);
  Inc(FThemeRefreshCount);
  Invalidate;
end;

procedure THbNavTree.SetIsCollapsed(Value: Boolean);
begin
  if FIsCollapsed <> Value then
  begin
    FIsCollapsed := Value;
    if FIsCollapsed then
      Width := FCollapsedWidth
    else
      Width := FExpandedWidth;
    Invalidate;
  end;
end;

procedure THbNavTree.SetMiniRailShowCaption(Value: Boolean);
begin
  if FMiniRailShowCaption <> Value then
  begin
    FMiniRailShowCaption := Value;
    if FMiniRailShowCaption and (FCollapsedWidth < 56) then
    begin
      FCollapsedWidth := 56;
      if FIsCollapsed then
        Width := FCollapsedWidth;
    end;
    Invalidate;
  end;
end;

procedure THbNavTree.SetSearchFilter(const Value: string);
begin
  if FSearchFilter <> Value then
  begin
    FSearchFilter := Value;
    Invalidate;
  end;
end;

procedure THbNavTree.AddSection(const ATitle: string);
var
  N: THbNavItemData;
begin
  N := Default(THbNavItemData);
  N.Title := ATitle;
  N.Kind := nnSectionHeader;
  N.BadgeTone := btNeutral;
  N.IsExpanded := True;
  N.IsVisible := True;
  FItems.Add(N);
  Invalidate;
end;

procedure THbNavTree.AddItem(const AId, ATitle, ABadge, AShortcut, AParentId: string);
var
  N: THbNavItemData;
begin
  N := Default(THbNavItemData);
  N.Id := AId;
  N.ParentId := AParentId;
  N.Title := ATitle;
  N.Kind := nnItem;
  N.BadgeText := ABadge;
  N.BadgeTone := btBrand;
  N.ShortcutText := AShortcut;
  N.IsExpanded := True;
  N.IsVisible := True;
  N.IsFooter := False;
  FItems.Add(N);
  Invalidate;
end;

procedure THbNavTree.AddFooterItem(const AId, ATitle, ABadge, AShortcut: string);
var
  N: THbNavItemData;
begin
  N := Default(THbNavItemData);
  N.Id := AId;
  N.Title := ATitle;
  N.Kind := nnItem;
  N.BadgeText := ABadge;
  N.BadgeTone := btNeutral;
  N.ShortcutText := AShortcut;
  N.IsExpanded := True;
  N.IsVisible := True;
  N.IsFooter := True;
  FItems.Add(N);
  Invalidate;
end;

procedure THbNavTree.AddDivider;
var
  N: THbNavItemData;
begin
  N := Default(THbNavItemData);
  N.Kind := nnDivider;
  N.BadgeTone := btNeutral;
  N.IsExpanded := True;
  N.IsVisible := True;
  FItems.Add(N);
  Invalidate;
end;

procedure THbNavTree.Clear;
begin
  FItems.Clear;
  FSelectedId := '';
  FHoverIndex := -1;
  Invalidate;
end;

procedure THbNavTree.SelectNode(const AId: string);
begin
  // 只同步选中项：没变化就不通知，供程序化恢复选中态使用。
  if FSelectedId <> AId then
    ActivateNode(AId);
end;

procedure THbNavTree.ActivateNode(const AId: string);
begin
  // 用户点击每次都通知：页脚"设置"这类动作型入口没有"目的地"，对话框关掉后节点仍是选中态，
  // 再点一次必须能再次触发，否则设置只打得开一次。
  if FSelectedId <> AId then
  begin
    FSelectedId := AId;
    Invalidate;
  end;
  if Assigned(FOnNodeSelect) then
    FOnNodeSelect(Self, AId);
end;

procedure THbNavTree.ToggleRail;
begin
  SetIsCollapsed(not FIsCollapsed);
end;

procedure THbNavTree.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  if FHoverIndex <> -1 then
  begin
    FHoverIndex := -1;
    Invalidate;
  end;
end;

function THbNavTree.IsItemDisplayed(const AItem: THbNavItemData; const AQuery: string): Boolean;
begin
  if not AItem.IsVisible then
    Exit(False);
  if (not AItem.IsFooter) and (AQuery <> '') and (AItem.Kind = nnItem) and
     (Pos(AQuery, LowerCase(AItem.Title)) = 0) then
    Exit(False);
  Result := True;
end;

function THbNavTree.GetItemHeightPx(const AItem: THbNavItemData): Integer;
begin
  if AItem.Kind = nnSectionHeader then
    Result := Round(ScaleDIP(28.0))
  else if AItem.Kind = nnDivider then
    Result := Round(ScaleDIP(9.0))
  else if FIsCollapsed and FMiniRailShowCaption then
    Result := Round(ScaleDIP(48.0))
  else
    Result := Round(ScaleDIP(36.0));
end;

function THbNavTree.GetFooterDividerY: Integer;
var
  I, TotalFooterH: Integer;
  Q: string;
begin
  Q := LowerCase(Trim(FSearchFilter));
  TotalFooterH := 0;
  for I := 0 to FItems.Count - 1 do
    if FItems[I].IsFooter and IsItemDisplayed(FItems[I], Q) then
      Inc(TotalFooterH, GetItemHeightPx(FItems[I]));
  if TotalFooterH <= 0 then
    Exit(-1);
  Result := Height - Round(ScaleDIP(8.0)) - TotalFooterH - Round(ScaleDIP(9.0));
end;

function THbNavTree.GetItemRect(Index: Integer): TRect;
var
  I, CurY, FooterY, H: Integer;
  Q: string;
begin
  if (Index < 0) or (Index >= FItems.Count) then
    Exit(TRect.Empty);
  Q := LowerCase(Trim(FSearchFilter));
  if not IsItemDisplayed(FItems[Index], Q) then
    Exit(TRect.Empty);

  if not FItems[Index].IsFooter then
  begin
    CurY := Round(ScaleDIP(8.0));
    for I := 0 to FItems.Count - 1 do
    begin
      if FItems[I].IsFooter or (not IsItemDisplayed(FItems[I], Q)) then
        Continue;
      H := GetItemHeightPx(FItems[I]);
      if I = Index then
        Exit(Rect(Round(ScaleDIP(4.0)), CurY, Width - Round(ScaleDIP(4.0)), CurY + H));
      Inc(CurY, H);
    end;
  end
  else
  begin
    FooterY := GetFooterDividerY;
    if FooterY < 0 then
      Exit(TRect.Empty);
    CurY := FooterY + Round(ScaleDIP(9.0));
    for I := 0 to FItems.Count - 1 do
    begin
      if (not FItems[I].IsFooter) or (not IsItemDisplayed(FItems[I], Q)) then
        Continue;
      H := GetItemHeightPx(FItems[I]);
      if I = Index then
        Exit(Rect(Round(ScaleDIP(4.0)), CurY, Width - Round(ScaleDIP(4.0)), CurY + H));
      Inc(CurY, H);
    end;
  end;
  Result := TRect.Empty;
end;

function THbNavTree.GetItemAt(X, Y: Integer): Integer;
var
  I: Integer;
  R: TRect;
begin
  Result := -1;
  if (X < 0) or (X >= Width) then
    Exit;
  for I := 0 to FItems.Count - 1 do
  begin
    R := GetItemRect(I);
    if (not R.IsEmpty) and PtInRect(R, Point(X, Y)) then
      Exit(I);
  end;
end;

procedure THbNavTree.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  NewHover: Integer;
begin
  inherited;
  NewHover := GetItemAt(X, Y);
  if (NewHover >= 0) and (FItems[NewHover].Kind = nnItem) then
    Cursor := crHandPoint
  else
    Cursor := crDefault;

  if FHoverIndex <> NewHover then
  begin
    FHoverIndex := NewHover;
    Invalidate;
  end;
end;

procedure THbNavTree.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Idx: Integer;
begin
  inherited;
  if CanFocus and Showing then SetFocus;
  if Button = mbLeft then
  begin
    Idx := GetItemAt(X, Y);
    if (Idx >= 0) and (Idx < FItems.Count) then
    begin
      if (FItems[Idx].Kind = nnItem) and (FItems[Idx].Id <> '') then
        ActivateNode(FItems[Idx].Id);
    end;
  end;
end;

procedure THbNavTree.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  PenBorder, PenDiv: TGPPen;
  FontSection, FontItem, FontBold, FontBadge, FontMini: TGPFont;
  StrFmtMini: TGPStringFormat;
  R: TRect;
  I, FooterDivY: Integer;
  Item: THbNavItemData;
  IsSel: Boolean;
  SecRect, ItemRect, TitleRect, BadgeRect, MiniIconRect, MiniCapRect: TGPRectF;
  InitialChar, ShortText: string;
  CurY, ItemH: Single;
begin
  Tokens := THbTheme.Tokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);

    // Outer Background
    PenBorder := TGPPen.Create(ColorToARGB(Tokens.Border), 1.0);
    try
      Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Surface)), 0, 0, Width, Height);
      Graphics.DrawRectangle(PenBorder, 0.5, 0.5, Width - 1.0, Height - 1.0);
    finally
      PenBorder.Free;
    end;

    FontSection := TGPFont.Create(FFontFamily, ScaleDIP(Tokens.SizeXS), FontStyleBold, UnitPixel);
    FontItem := TGPFont.Create(FFontFamily, ScaleDIP(Tokens.SizeS), FontStyleRegular, UnitPixel);
    FontBold := TGPFont.Create(FFontFamily, ScaleDIP(Tokens.SizeS), FontStyleBold, UnitPixel);
    FontBadge := TGPFont.Create(FFontFamily, ScaleDIP(Tokens.SizeXS), FontStyleBold, UnitPixel);
    FontMini := TGPFont.Create(FFontFamily, ScaleDIP(9.5), FontStyleRegular, UnitPixel);
    StrFmtMini := TGPStringFormat.Create;
    StrFmtMini.SetAlignment(StringAlignmentCenter);
    StrFmtMini.SetLineAlignment(StringAlignmentCenter);
    StrFmtMini.SetTrimming(StringTrimmingEllipsisCharacter);
    StrFmtMini.SetFormatFlags(StringFormatFlagsNoWrap);
    PenDiv := TGPPen.Create(ColorToARGB(Tokens.Border), 1.0);
    try
      FooterDivY := GetFooterDividerY;
      if FooterDivY >= 0 then
        Graphics.DrawLine(PenDiv, ScaleDIP(8.0), Single(FooterDivY) + ScaleDIP(4.0),
          Single(Width) - ScaleDIP(8.0), Single(FooterDivY) + ScaleDIP(4.0));

      for I := 0 to FItems.Count - 1 do
      begin
        R := GetItemRect(I);
        if R.IsEmpty then
          Continue;
        Item := FItems[I];
        CurY := Single(R.Top);
        ItemH := Single(R.Height);

        if Item.Kind = nnSectionHeader then
        begin
          if not FIsCollapsed then
          begin
            SecRect := MakeRect(ScaleDIP(12.0), CurY, Single(Width) - ScaleDIP(24.0), ItemH);
            Graphics.DrawString(UpperCase(Item.Title), Length(Item.Title), FontSection, SecRect, FStrFmtNear,
              THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.InkMuted)));
          end;
        end
        else if Item.Kind = nnDivider then
        begin
          Graphics.DrawLine(PenDiv, ScaleDIP(8.0), CurY + ScaleDIP(4.0),
            Single(Width) - ScaleDIP(8.0), CurY + ScaleDIP(4.0));
        end
        else
        begin
          IsSel := (Item.Id <> '') and (Item.Id = FSelectedId);
          ItemRect := MakeRect(Single(R.Left), CurY, Single(R.Width), ItemH);

          if IsSel then
          begin
            Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.SurfaceAlt)), ItemRect);
            Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Primary)),
              ItemRect.X, CurY + ScaleDIP(4.0), ScaleDIP(3.0), ItemH - ScaleDIP(8.0));
          end
          else if I = FHoverIndex then
          begin
            Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.SurfaceAlt)), ItemRect);
          end;

          if FIsCollapsed then
          begin
            if FMiniRailShowCaption then
            begin
              InitialChar := Item.Title.Substring(0, 1);
              MiniIconRect := MakeRect(ItemRect.X, CurY + ScaleDIP(4.0), ItemRect.Width, ScaleDIP(20.0));
              if IsSel then
                Graphics.DrawString(InitialChar, Length(InitialChar), FontBold, MiniIconRect, FStrFmtCenter,
                  THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Primary)))
              else
                Graphics.DrawString(InitialChar, Length(InitialChar), FontItem, MiniIconRect, FStrFmtCenter,
                  THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Ink)));

              if Item.ShortCaption <> '' then
                ShortText := Item.ShortCaption
              else
                ShortText := Item.Title;
              MiniCapRect := MakeRect(ItemRect.X + ScaleDIP(2.0), CurY + ScaleDIP(25.0),
                ItemRect.Width - ScaleDIP(4.0), ScaleDIP(16.0));
              if IsSel then
                Graphics.DrawString(ShortText, Length(ShortText), FontMini, MiniCapRect, StrFmtMini,
                  THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Primary)))
              else
                Graphics.DrawString(ShortText, Length(ShortText), FontMini, MiniCapRect, StrFmtMini,
                  THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.InkMuted)));
            end
            else if Item.Title <> '' then
            begin
              InitialChar := Item.Title.Substring(0, 1);
              MiniIconRect := MakeRect(ItemRect.X, CurY, ItemRect.Width, ItemH);
              if IsSel then
                Graphics.DrawString(InitialChar, Length(InitialChar), FontBold, MiniIconRect, FStrFmtCenter,
                  THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Primary)))
              else
                Graphics.DrawString(InitialChar, Length(InitialChar), FontItem, MiniIconRect, FStrFmtCenter,
                  THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Ink)));
            end;
          end
          else
          begin
            var DotD := ScaleDIP(6.0);
            var DotPath := HbCreateRoundRectPath(
              MakeRect(ScaleDIP(18.0), CurY + (ItemH - DotD) * 0.5, DotD, DotD), DotD * 0.5);
            try
              Graphics.FillPath(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Primary)), DotPath);
            finally
              DotPath.Free;
            end;

            TitleRect := MakeRect(ScaleDIP(34.0), CurY, Single(Width) - ScaleDIP(90.0), ItemH);
            if IsSel then
              Graphics.DrawString(Item.Title, Length(Item.Title), FontBold, TitleRect, FStrFmtNear,
                THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Ink)))
            else
              Graphics.DrawString(Item.Title, Length(Item.Title), FontItem, TitleRect, FStrFmtNear,
                THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Ink)));

            if Item.BadgeText <> '' then
            begin
              BadgeRect := MakeRect(Single(Width) - ScaleDIP(48.0), CurY + (ItemH - ScaleDIP(18.0)) * 0.5,
                ScaleDIP(36.0), ScaleDIP(18.0));
              Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Sunken)), BadgeRect);
              Graphics.DrawRectangle(PenDiv, BadgeRect);
              Graphics.DrawString(Item.BadgeText, Length(Item.BadgeText), FontBadge, BadgeRect, FStrFmtCenter,
                THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Primary)));
            end;
          end;
        end;
      end;

    finally
      PenDiv.Free;
      StrFmtMini.Free;
      FontMini.Free;
      FontBadge.Free;
      FontBold.Free;
      FontItem.Free;
      FontSection.Free;
    end;
  finally
    Graphics.Free;
  end;
end;

end.
