{ ============================================================================
  DeepBase.FMX.HB.VirtualList - High-Performance Virtual Review List for FMX

  Version: 2.0 (Delphi 13.1 on Win64 / Cross-Platform FMX)
  Description: Upgraded FMX twin of THbVirtualList preserving 100% existing
               public API while adding:
               - THbSelectionManager focus/checked separation (SelectedIds)
               - THbDataState honest empty/loading/error/unloaded states
               - Atomic BeginReplaceItems/EndReplaceItems/AbortReplaceItems/
                 ReplaceItems batch staging (FReplaceStaging + LastReplaceFault)
               - 28/36/72 DIP density presets (ldCompact/ldStandard/ldComfort)
               - Full keyboard nav (Up/Down/PgUp/PgDn/Home/End/Space/Escape)
  ============================================================================ }

unit DeepBase.FMX.HB.VirtualList;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.Generics.Collections,
  FMX.Types,
  FMX.Controls,
  FMX.Graphics,
  DeepBase.HB.Core,
  DeepBase.HB.VirtualList.Types,
  DeepBase.HB.Selection.Types,
  DeepBase.HB.DataState.Types,
  DeepBase.FMX.HB.Theme,
  DeepBase.FMX.HB.Controls,
  DeepBase.FMX.HB.Controls.Primitives;

type
  /// <summary>
  /// THbVirtualList (FMX): Virtual review list component with selection
  /// manager separation, atomic replace staging, honest data states, and
  /// 28/36/72 DIP density presets.
  /// </summary>
  THbVirtualList = class(THbFmxControl)
  private
    FItems: TList<THbVirtualListItem>;
    FFilteredIndices: TList<Integer>;
    FSelectedIndices: TList<Integer>;
    FSelectionManager: THbSelectionManager;
    FOwnsSelectionManager: Boolean;
    FDataState: THbDataState;
    FDensity: THbListDensity;
    FFocusedIndex: Integer;
    FHoverIndex: Integer;
    FScrollOffset: Single;
    FSearchFilter: string;
    FReplaceStaging: TList<THbVirtualListItem>;
    FReplaceDepth: Integer;
    FLastReplaceFault: string;
    FOnItemAction: THbVirtualListItemActionEvent;
    FOnSelectionChange: THbVirtualListSelectionEvent;

    function GetFilteredCount: Integer;
    function GetRowHeightDip: Single;
    procedure SetSearchFilter(const Value: string);
    procedure SetDensity(Value: THbListDensity);
    procedure SetDataState(const Value: THbDataState);
    procedure SetFocusedIndex(Value: Integer);
    procedure SetSelectionManager(const Value: THbSelectionManager);
    procedure RebuildFilteredIndices;
    function ItemMatchesFilter(const AItem: THbVirtualListItem; const AQ: string): Boolean;
    function ItemScopeKey(const AItemId: string): THbScopeKey;
    procedure SyncSelectionManagerContext;
    procedure CommitReplaceItems(const AStaging: TList<THbVirtualListItem>);
    procedure DiscardReplaceStaging;
    procedure EnsureIndexVisible(AIndex: Integer);
    function GetMaxScrollOffset: Single;
    procedure EmitSelectionChanged;
  protected
    procedure DrawHbControl(const Canvas: TCanvas; const ARect: TRectF;
      const Tokens: THbTokens); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Single); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState;
      X, Y: Single); override;
    procedure MouseWheel(Shift: TShiftState; WheelDelta: Integer;
      var Handled: Boolean); override;
    procedure DoMouseLeave; override;
    procedure KeyDown(var Key: Word; var KeyChar: WideChar;
      Shift: TShiftState); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure AddItem(const AId, AGroupKey, AGroupTitle, ATitle, ASummary1, ASummary2: string;
      ATone: THbBadgeTone = btBrand; const AStatusText: string = '';
      const ATags: TArray<string> = nil);
    procedure AppendItem(const AItem: THbVirtualListItem);
    procedure ClearItems;

    // Atomic batch replacement staging
    procedure BeginReplaceItems;
    procedure EndReplaceItems;
    procedure AbortReplaceItems;
    procedure ReplaceItems(const AItems: TArray<THbVirtualListItem>);
    function InReplaceTransaction: Boolean;

    // Focus vs Checked separation
    procedure SelectItem(AIndex: Integer; AAccumulate: Boolean = False);
    procedure DeselectAll;
    function GetSelectedIds: TArray<string>;
    function SelectedIds: TArray<string>;
    function HandleNavigationKey(AKey: Word): Boolean;

    property Items: TList<THbVirtualListItem> read FItems;
    property SearchFilter: string read FSearchFilter write SetSearchFilter;
    property SelectedIndices: TList<Integer> read FSelectedIndices;
    property FilteredCount: Integer read GetFilteredCount;
    property SelectionManager: THbSelectionManager read FSelectionManager write SetSelectionManager;
    property DataState: THbDataState read FDataState write SetDataState;
    property Density: THbListDensity read FDensity write SetDensity default ldComfort;
    property RowHeightDip: Single read GetRowHeightDip;
    property FocusedIndex: Integer read FFocusedIndex write SetFocusedIndex;
    property LastReplaceFault: string read FLastReplaceFault;
  published
    property Align;
    property Anchors;
    property Enabled;
    property TabOrder;
    property TabStop;
    property Visible;
    property OnItemAction: THbVirtualListItemActionEvent read FOnItemAction write FOnItemAction;
    property OnSelectionChange: THbVirtualListSelectionEvent read FOnSelectionChange write FOnSelectionChange;
  end;

implementation

{ THbVirtualList }

constructor THbVirtualList.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Width := 750;
  Height := 520;
  CanFocus := True;
  TabStop := True;
  Cursor := crHandPoint;
  FItems := TList<THbVirtualListItem>.Create;
  FFilteredIndices := TList<Integer>.Create;
  FSelectedIndices := TList<Integer>.Create;
  FSelectionManager := THbSelectionManager.Create('virtuallist');
  FOwnsSelectionManager := True;
  FDataState := THbDataState.CreateUnloaded('virtuallist');
  FDensity := ldComfort;
  FFocusedIndex := -1;
  FHoverIndex := -1;
  FScrollOffset := 0.0;
  FSearchFilter := '';
  FReplaceStaging := nil;
  FReplaceDepth := 0;
  FLastReplaceFault := '';
end;

destructor THbVirtualList.Destroy;
begin
  FreeAndNil(FReplaceStaging);
  if FOwnsSelectionManager then
    FreeAndNil(FSelectionManager);
  FreeAndNil(FItems);
  FreeAndNil(FFilteredIndices);
  FreeAndNil(FSelectedIndices);
  inherited Destroy;
end;

function THbVirtualList.GetRowHeightDip: Single;
begin
  case FDensity of
    ldCompact:  Result := 28.0;
    ldStandard: Result := 36.0;
    ldComfort:  Result := 72.0;
  else
    Result := 72.0;
  end;
end;

function THbVirtualList.GetFilteredCount: Integer;
begin
  Result := FFilteredIndices.Count;
end;

function THbVirtualList.ItemScopeKey(const AItemId: string): THbScopeKey;
begin
  if Trim(AItemId) = '' then
    Exit(Default(THbScopeKey));
  Result := THbScopeKey.Create('virtuallist', 'local', AItemId);
end;

function THbVirtualList.ItemMatchesFilter(const AItem: THbVirtualListItem;
  const AQ: string): Boolean;
begin
  Result := (AQ = '') or
    (Pos(AQ, LowerCase(AItem.Title + ' ' + AItem.SummaryLine1 + ' ' + AItem.GroupTitle)) > 0);
end;

procedure THbVirtualList.RebuildFilteredIndices;
var
  I: Integer;
  Q: string;
begin
  FFilteredIndices.Clear;
  Q := LowerCase(Trim(FSearchFilter));
  for I := 0 to FItems.Count - 1 do
    if ItemMatchesFilter(FItems[I], Q) then
      FFilteredIndices.Add(I);
  SyncSelectionManagerContext;
end;

procedure THbVirtualList.SyncSelectionManagerContext;
var
  I: Integer;
  VisKeys, LoadKeys: TArray<THbScopeKey>;
begin
  if FSelectionManager = nil then
    Exit;
  SetLength(VisKeys, FFilteredIndices.Count);
  for I := 0 to FFilteredIndices.Count - 1 do
    VisKeys[I] := ItemScopeKey(FItems[FFilteredIndices[I]].Id);
  SetLength(LoadKeys, FItems.Count);
  for I := 0 to FItems.Count - 1 do
    LoadKeys[I] := ItemScopeKey(FItems[I].Id);
  FSelectionManager.SetVisibleKeys(VisKeys);
  FSelectionManager.SetLoadedKeys(LoadKeys);
  FSelectionManager.SetTotalSourceCount(FItems.Count);
end;

procedure THbVirtualList.SetSearchFilter(const Value: string);
begin
  if FSearchFilter <> Value then
  begin
    FSearchFilter := Value;
    RebuildFilteredIndices;
    FScrollOffset := Min(FScrollOffset, GetMaxScrollOffset);
    Repaint;
  end;
end;

procedure THbVirtualList.SetDensity(Value: THbListDensity);
begin
  if FDensity <> Value then
  begin
    FDensity := Value;
    FScrollOffset := Min(FScrollOffset, GetMaxScrollOffset);
    Repaint;
  end;
end;

procedure THbVirtualList.SetDataState(const Value: THbDataState);
begin
  Value.Validate;
  FDataState := Value;
  Repaint;
end;

procedure THbVirtualList.SetFocusedIndex(Value: Integer);
var
  LMax: Integer;
  LKey: THbScopeKey;
begin
  LMax := FFilteredIndices.Count - 1;
  if LMax < 0 then
    Value := -1
  else
    Value := EnsureRange(Value, 0, LMax);
  if FFocusedIndex <> Value then
  begin
    FFocusedIndex := Value;
    if (Value >= 0) and (Value < FFilteredIndices.Count) then
    begin
      LKey := ItemScopeKey(FItems[FFilteredIndices[Value]].Id);
      if LKey.IsValid then
        FSelectionManager.SetFocus(Value, LKey)
      else
        FSelectionManager.ClearFocus;
    end
    else
      FSelectionManager.ClearFocus;
    Repaint;
  end;
end;

procedure THbVirtualList.SetSelectionManager(const Value: THbSelectionManager);
begin
  if FSelectionManager = Value then
    Exit;
  if FOwnsSelectionManager then
    FreeAndNil(FSelectionManager);
  if Value <> nil then
  begin
    FSelectionManager := Value;
    FOwnsSelectionManager := False;
  end
  else
  begin
    FSelectionManager := THbSelectionManager.Create('virtuallist');
    FOwnsSelectionManager := True;
  end;
  SyncSelectionManagerContext;
  Repaint;
end;

procedure THbVirtualList.AddItem(const AId, AGroupKey, AGroupTitle, ATitle,
  ASummary1, ASummary2: string; ATone: THbBadgeTone; const AStatusText: string;
  const ATags: TArray<string>);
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
  Item.StatusShape := ssNone;
  Item.StatusText := AStatusText;
  Item.Tags := Copy(ATags);
  Item.TimestampStr := FormatDateTime('hh:nn:ss', Now);
  AppendItem(Item);
end;

procedure THbVirtualList.AppendItem(const AItem: THbVirtualListItem);
begin
  if FReplaceDepth > 0 then
  begin
    FReplaceStaging.Add(AItem);
    Exit;
  end;
  FItems.Add(AItem);
  FDataState := THbDataState.CreateHasData(THbQualifiedCount.Exact(FItems.Count), 'virtuallist');
  RebuildFilteredIndices;
  Repaint;
end;

procedure THbVirtualList.ClearItems;
begin
  if FReplaceDepth > 0 then
  begin
    FLastReplaceFault := 'ClearItems cannot be called inside a replace transaction.';
    raise EHbVirtualListReplaceException.Create(FLastReplaceFault);
  end;
  FItems.Clear;
  FFilteredIndices.Clear;
  FSelectedIndices.Clear;
  FSelectionManager.ClearChecked;
  FSelectionManager.ClearFocus;
  FFocusedIndex := -1;
  FScrollOffset := 0.0;
  FDataState := THbDataState.CreateEmptyRecords('virtuallist');
  Repaint;
end;

procedure THbVirtualList.DiscardReplaceStaging;
begin
  FreeAndNil(FReplaceStaging);
  FReplaceDepth := 0;
end;

function THbVirtualList.InReplaceTransaction: Boolean;
begin
  Result := FReplaceDepth > 0;
end;

procedure THbVirtualList.BeginReplaceItems;
begin
  if FReplaceStaging = nil then
    FReplaceStaging := TList<THbVirtualListItem>.Create;
  Inc(FReplaceDepth);
end;

procedure THbVirtualList.CommitReplaceItems(const AStaging: TList<THbVirtualListItem>);
var
  Seen: TDictionary<string, Integer>;
  NewItems: TArray<THbVirtualListItem>;
  NewFiltered: TList<Integer>;
  I: Integer;
  Q, LFocusId: string;
  It: THbVirtualListItem;
  CheckedKeys: TArray<THbScopeKey>;
  K: THbScopeKey;
  NewFocus: Integer;
begin
  Seen := TDictionary<string, Integer>.Create;
  NewFiltered := TList<Integer>.Create;
  try
    SetLength(NewItems, AStaging.Count);
    Q := LowerCase(Trim(FSearchFilter));
    for I := 0 to AStaging.Count - 1 do
    begin
      It := AStaging[I];
      if Trim(It.Id) = '' then
      begin
        FLastReplaceFault := Format('Staging item[%d] has empty Id.', [I]);
        raise EHbVirtualListReplaceException.Create(FLastReplaceFault);
      end;
      if Seen.ContainsKey(It.Id) then
      begin
        FLastReplaceFault := Format('Duplicate item Id "%s" in replace batch.', [It.Id]);
        raise EHbVirtualListReplaceException.Create(FLastReplaceFault);
      end;
      Seen.Add(It.Id, I);
      NewItems[I] := It;
      if ItemMatchesFilter(It, Q) then
        NewFiltered.Add(I);
    end;

    LFocusId := '';
    if (FFocusedIndex >= 0) and (FFocusedIndex < FFilteredIndices.Count) then
      LFocusId := FItems[FFilteredIndices[FFocusedIndex]].Id;

    NewFocus := -1;
    if (LFocusId <> '') and Seen.ContainsKey(LFocusId) then
      for I := 0 to NewFiltered.Count - 1 do
        if NewFiltered[I] = Seen[LFocusId] then
        begin
          NewFocus := I;
          Break;
        end;

    FItems.Clear;
    FItems.AddRange(NewItems);
    FFilteredIndices.Clear;
    FFilteredIndices.AddRange(NewFiltered.ToArray);

    CheckedKeys := FSelectionManager.GetCheckedKeys;
    for K in CheckedKeys do
      if (K.ScopeRef = 'virtuallist') and (not Seen.ContainsKey(K.ObjectRef)) then
        FSelectionManager.SetChecked(K, False);

    FSelectedIndices.Clear;
    for I := 0 to FFilteredIndices.Count - 1 do
      if FSelectionManager.IsChecked(ItemScopeKey(FItems[FFilteredIndices[I]].Id)) then
        FSelectedIndices.Add(FFilteredIndices[I]);

    FFocusedIndex := NewFocus;
    if FFocusedIndex >= 0 then
      FSelectionManager.SetFocus(FFocusedIndex, ItemScopeKey(LFocusId))
    else
      FSelectionManager.ClearFocus;

    if FItems.Count = 0 then
      FDataState := THbDataState.CreateEmptyRecords('virtuallist')
    else
      FDataState := THbDataState.CreateHasData(THbQualifiedCount.Exact(FItems.Count), 'virtuallist');
    FLastReplaceFault := '';
    FScrollOffset := Min(FScrollOffset, GetMaxScrollOffset);
    SyncSelectionManagerContext;
    EmitSelectionChanged;
    Repaint;
  finally
    NewFiltered.Free;
    Seen.Free;
  end;
end;

procedure THbVirtualList.EndReplaceItems;
begin
  if FReplaceDepth <= 0 then
  begin
    FLastReplaceFault := 'EndReplaceItems called without matching BeginReplaceItems.';
    raise EHbVirtualListReplaceException.Create(FLastReplaceFault);
  end;
  Dec(FReplaceDepth);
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
    Exit;
  DiscardReplaceStaging;
end;

procedure THbVirtualList.ReplaceItems(const AItems: TArray<THbVirtualListItem>);
var
  It: THbVirtualListItem;
begin
  BeginReplaceItems;
  try
    for It in AItems do
      AppendItem(It);
    EndReplaceItems;
  except
    DiscardReplaceStaging;
    raise;
  end;
end;

procedure THbVirtualList.EmitSelectionChanged;
begin
  if Assigned(FOnSelectionChange) then
    FOnSelectionChange(Self, GetSelectedIds);
end;

procedure THbVirtualList.SelectItem(AIndex: Integer; AAccumulate: Boolean);
var
  K: THbScopeKey;
begin
  if (AIndex < 0) or (AIndex >= FItems.Count) then
    Exit;
  K := ItemScopeKey(FItems[AIndex].Id);
  if not K.IsValid then
    Exit;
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
  EmitSelectionChanged;
  Repaint;
end;

procedure THbVirtualList.DeselectAll;
begin
  FSelectedIndices.Clear;
  FSelectionManager.DeselectAll;
  EmitSelectionChanged;
  Repaint;
end;

function THbVirtualList.GetSelectedIds: TArray<string>;
var
  Keys: TArray<THbScopeKey>;
  I: Integer;
begin
  Keys := FSelectionManager.GetCheckedKeys;
  SetLength(Result, Length(Keys));
  for I := 0 to High(Keys) do
    Result[I] := Keys[I].ObjectRef;
end;

function THbVirtualList.SelectedIds: TArray<string>;
begin
  Result := GetSelectedIds;
end;

function THbVirtualList.GetMaxScrollOffset: Single;
var
  TotalH: Single;
begin
  TotalH := FFilteredIndices.Count * GetRowHeightDip + 12.0;
  Result := Max(0.0, TotalH - Max(1.0, Height));
end;

procedure THbVirtualList.EnsureIndexVisible(AIndex: Integer);
var
  RowH, RowTop, RowBottom: Single;
begin
  if AIndex < 0 then
    Exit;
  RowH := GetRowHeightDip;
  RowTop := AIndex * RowH;
  RowBottom := RowTop + RowH;
  if RowTop < FScrollOffset then
    FScrollOffset := RowTop
  else if RowBottom > FScrollOffset + Height - 12.0 then
    FScrollOffset := Max(0.0, RowBottom - Height + 12.0);
end;

function THbVirtualList.HandleNavigationKey(AKey: Word): Boolean;
var
  Total, PageRows, ActualIdx: Integer;
begin
  Result := False;
  Total := FFilteredIndices.Count;
  if Total <= 0 then
    Exit;
  PageRows := Max(1, Floor(Height / Max(1.0, GetRowHeightDip)));
  case AKey of
    vkUp:
      begin
        SetFocusedIndex(Max(0, FFocusedIndex - 1));
        EnsureIndexVisible(FFocusedIndex);
        Result := True;
      end;
    vkDown:
      begin
        SetFocusedIndex(Min(Total - 1, FFocusedIndex + 1));
        EnsureIndexVisible(FFocusedIndex);
        Result := True;
      end;
    vkPrior:
      begin
        SetFocusedIndex(Max(0, FFocusedIndex - PageRows));
        EnsureIndexVisible(FFocusedIndex);
        Result := True;
      end;
    vkNext:
      begin
        SetFocusedIndex(Min(Total - 1, FFocusedIndex + PageRows));
        EnsureIndexVisible(FFocusedIndex);
        Result := True;
      end;
    vkHome:
      begin
        SetFocusedIndex(0);
        EnsureIndexVisible(0);
        Result := True;
      end;
    vkEnd:
      begin
        SetFocusedIndex(Total - 1);
        EnsureIndexVisible(Total - 1);
        Result := True;
      end;
    vkSpace:
      if (FFocusedIndex >= 0) and (FFocusedIndex < Total) then
      begin
        ActualIdx := FFilteredIndices[FFocusedIndex];
        SelectItem(ActualIdx, True);
        Result := True;
      end;
    vkEscape:
      if FSelectionManager.TotalSelectedCount > 0 then
      begin
        DeselectAll;
        Result := True;
      end;
  end;
end;

procedure THbVirtualList.KeyDown(var Key: Word; var KeyChar: WideChar;
  Shift: TShiftState);
begin
  if Enabled and HandleNavigationKey(Key) then
    Key := 0
  else
    inherited;
end;

procedure THbVirtualList.MouseMove(Shift: TShiftState; X, Y: Single);
var
  RowH: Single;
  Idx: Integer;
begin
  inherited;
  if not Enabled then
    Exit;
  RowH := GetRowHeightDip;
  Idx := Trunc((Y - 6.0 + FScrollOffset) / RowH);
  if (Idx < 0) or (Idx >= FFilteredIndices.Count) then
    Idx := -1;
  if Idx <> FHoverIndex then
  begin
    FHoverIndex := Idx;
    Repaint;
  end;
end;

procedure THbVirtualList.MouseDown(Button: TMouseButton; Shift: TShiftState;
  X, Y: Single);
var
  ClickedRow, ActualIdx: Integer;
begin
  inherited;
  if (not Enabled) or (Button <> TMouseButton.mbLeft) then
    Exit;
  if CanFocus then
    SetFocus;
  if FFilteredIndices.Count > 0 then
  begin
    ClickedRow := Trunc((Y - 6.0 + FScrollOffset) / GetRowHeightDip);
    if (ClickedRow >= 0) and (ClickedRow < FFilteredIndices.Count) then
    begin
      SetFocusedIndex(ClickedRow);
      ActualIdx := FFilteredIndices[ClickedRow];
      SelectItem(ActualIdx, (ssShift in Shift) or (ssCtrl in Shift));
    end;
  end;
end;

procedure THbVirtualList.MouseWheel(Shift: TShiftState; WheelDelta: Integer;
  var Handled: Boolean);
begin
  inherited;
  FScrollOffset := EnsureRange(FScrollOffset - Sign(WheelDelta) * GetRowHeightDip * 2.0,
    0.0, GetMaxScrollOffset);
  Handled := True;
  Repaint;
end;

procedure THbVirtualList.DoMouseLeave;
begin
  inherited;
  if FHoverIndex <> -1 then
  begin
    FHoverIndex := -1;
    Repaint;
  end;
end;

procedure THbVirtualList.DrawHbControl(const Canvas: TCanvas;
  const ARect: TRectF; const Tokens: THbTokens);
var
  I, ItemIdx: Integer;
  CurY, RowH: Single;
  Item: THbVirtualListItem;
  RowR, CheckR: TRectF;
  IsSel, IsFoc: Boolean;
  LState: THbControlState;
begin
  LState := GetEffectiveState;
  Canvas.Font.Family := Tokens.FontFamily;
  Canvas.Fill.Kind := TBrushKind.Solid;
  Canvas.Fill.Color := Tokens.Surface;
  Canvas.FillRect(ARect, Tokens.RadiusS, Tokens.RadiusS, AllCorners, 1.0);
  Canvas.Stroke.Kind := TBrushKind.Solid;
  Canvas.Stroke.Color := Tokens.Border;
  Canvas.Stroke.Thickness := 1.0;
  Canvas.DrawRect(ARect, Tokens.RadiusS, Tokens.RadiusS, AllCorners, 1.0);

  if FFilteredIndices.Count = 0 then
  begin
    Canvas.Fill.Color := Tokens.Ink;
    Canvas.Font.Size := 13.0;
    Canvas.Font.Style := [TFontStyle.fsBold];
    Canvas.FillText(RectF(ARect.Left + 16, ARect.Top + ARect.Height * 0.36,
      ARect.Right - 16, ARect.Top + ARect.Height * 0.50),
      FDataState.Title, False, 1.0, [], TTextAlign.Center, TTextAlign.Center);
    Canvas.Fill.Color := Tokens.InkMuted;
    Canvas.Font.Size := 11.5;
    Canvas.Font.Style := [];
    Canvas.FillText(RectF(ARect.Left + 16, ARect.Top + ARect.Height * 0.50,
      ARect.Right - 16, ARect.Top + ARect.Height * 0.64),
      FDataState.StatusSummary, False, 1.0, [], TTextAlign.Center, TTextAlign.Center);
    Exit;
  end;

  RowH := GetRowHeightDip;
  CurY := ARect.Top + 6.0 - FScrollOffset;
  for I := 0 to FFilteredIndices.Count - 1 do
  begin
    if CurY + RowH < ARect.Top then
    begin
      CurY := CurY + RowH;
      Continue;
    end;
    if CurY > ARect.Bottom then
      Break;

    ItemIdx := FFilteredIndices[I];
    Item := FItems[ItemIdx];
    IsSel := FSelectionManager.IsChecked(ItemScopeKey(Item.Id));
    IsFoc := (I = FFocusedIndex);
    RowR := RectF(ARect.Left + 6.0, CurY + 1.0, ARect.Right - 6.0, CurY + RowH - 2.0);

    if IsSel then
      Canvas.Fill.Color := Tokens.Soft
    else if I = FHoverIndex then
      Canvas.Fill.Color := HbScaleAlpha(Tokens.Primary, 0.08)
    else
      Canvas.Fill.Color := Tokens.SurfaceAlt;
    Canvas.FillRect(RowR, Tokens.RadiusS, Tokens.RadiusS, AllCorners, 1.0);

    if IsFoc and (LState = stFocused) then
    begin
      Canvas.Stroke.Color := Tokens.FocusRing;
      Canvas.Stroke.Thickness := 2.0;
    end
    else
    begin
      Canvas.Stroke.Color := Tokens.Border;
      Canvas.Stroke.Thickness := 1.0;
    end;
    Canvas.DrawRect(RowR, Tokens.RadiusS, Tokens.RadiusS, AllCorners, 1.0);

    // Checkbox glyph separating checked state from focus
    CheckR := RectF(RowR.Left + 8, (RowR.Top + RowR.Bottom) * 0.5 - 7,
      RowR.Left + 22, (RowR.Top + RowR.Bottom) * 0.5 + 7);
    if IsSel then
      Canvas.Fill.Color := Tokens.Primary
    else
      Canvas.Fill.Color := Tokens.Surface;
    Canvas.FillRect(CheckR, 3, 3, AllCorners, 1.0);
    if IsSel then
      Canvas.Stroke.Color := Tokens.Primary
    else
      Canvas.Stroke.Color := Tokens.Border;
    Canvas.Stroke.Thickness := 1.2;
    Canvas.DrawRect(CheckR, 3, 3, AllCorners, 1.0);

    if FDensity = ldComfort then
    begin
      Canvas.Fill.Color := Tokens.Ink;
      Canvas.Font.Size := 12.5;
      Canvas.Font.Style := [TFontStyle.fsBold];
      Canvas.FillText(RectF(CheckR.Right + 10, RowR.Top + 10, RowR.Right - 14, RowR.Top + 32),
        Item.Title, False, 1.0, [], TTextAlign.Leading, TTextAlign.Center);
      Canvas.Fill.Color := Tokens.InkMuted;
      Canvas.Font.Size := 11.0;
      Canvas.Font.Style := [];
      Canvas.FillText(RectF(CheckR.Right + 10, RowR.Top + 34, RowR.Right - 14, RowR.Bottom - 8),
        Item.SummaryLine1, False, 1.0, [], TTextAlign.Leading, TTextAlign.Center);
    end
    else
    begin
      Canvas.Fill.Color := Tokens.Ink;
      Canvas.Font.Size := IfThen(FDensity = ldCompact, 11.0, 12.0);
      Canvas.Font.Style := [];
      Canvas.FillText(RectF(CheckR.Right + 10, RowR.Top, RowR.Right - 14, RowR.Bottom),
        Item.Title, False, 1.0, [], TTextAlign.Leading, TTextAlign.Center);
    end;

    CurY := CurY + RowH;
  end;
end;

end.
