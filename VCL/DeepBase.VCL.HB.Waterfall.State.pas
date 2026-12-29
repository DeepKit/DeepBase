{ ============================================================================
  DeepBase.VCL.HB.Waterfall.State - Sort Order Type, JSON/DataState Snapshot
  Codecs, Hierarchy & Visibility Rules, Bulk Replacement Validator, Fullscreen
  Preview Dialog, Inspector Population, and Row Visual Layout Builder.

  Belongs to: DeepBaseVCL (sibling unit of DeepBase.VCL.HB.Waterfall).
  Extracted verbatim to keep DeepBase.VCL.HB.Waterfall.pas below 2,000 lines.
  ============================================================================ }

unit DeepBase.VCL.HB.Waterfall.State;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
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
  DeepBase.HB.ViewportEngine,
  DeepBase.HB.Waterfall.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Waterfall.Card;

type
  THbWaterfallSortOrder = (wsoAscending, wsoDescending);
  THbWaterfallDiagnosticProc = procedure(const ALine: string) of object;

function HbWaterfallJsonStr(AObj: TJSONObject; const AName: string): string;
function HbWaterfallJsonBool(AObj: TJSONObject; const AName: string; ADefault: Boolean): Boolean;
function HbWaterfallJsonInt64(AObj: TJSONObject; const AName: string; ADefault: Int64): Int64;
function HbWaterfallDataStateKindToText(AKind: THbDataStateKind): string;
function HbWaterfallTextToDataStateKind(const AStr: string): THbDataStateKind;
function HbWaterfallQualificationToText(AQualification: THbCountQualification): string;
function HbWaterfallTextToQualification(const AStr: string): THbCountQualification;

function HbWaterfallMaxDepthForGranularity(AGranularity: THbGranularity): Integer;
function HbWaterfallFormatStatusText(const ADataState: THbDataState;
  const AFocusedCategoryId: string; AVisibleCount: Integer): string;
function HbWaterfallHasHierarchy(AItems: TList<THbWaterfallCardData>): Boolean;
function HbWaterfallFindCard(AItems: TList<THbWaterfallCardData>;
  ACardIndexById: TDictionary<string, Integer>; const ACardId: string;
  out ACard: THbWaterfallCardData): Boolean;
function HbWaterfallIsCategoryVisible(AFacets: TList<THbFacetCategory>;
  AFacetIndexById: TDictionary<string, Integer>;
  const AFocusedCategoryId, ACategoryId: string): Boolean;
function HbWaterfallIsCardVisible(AFacets: TList<THbFacetCategory>;
  AFacetIndexById: TDictionary<string, Integer>;
  AItems: TList<THbWaterfallCardData>;
  ACardIndexById: TDictionary<string, Integer>;
  const AFocusedCategoryId: string; AGranularity: THbGranularity;
  const ACard: THbWaterfallCardData): Boolean;
function HbWaterfallResolveCardActions(const AItem: THbWaterfallCardData;
  const ADefaults: THbWaterfallCardActions): THbWaterfallCardActions;
function HbWaterfallHasAnyCustomActions(AItems: TList<THbWaterfallCardData>;
  const ADefaults: THbWaterfallCardActions): Boolean;
procedure HbWaterfallAddCardToStore(AItems: TList<THbWaterfallCardData>;
  ACardIndexById: TDictionary<string, Integer>;
  const AId, ACatId, ACatTitle, ATitle, ASummary, ADetails, AQuote: string;
  AState: THbWaterfallItemState; ABadgeTone: THbBadgeTone;
  const AParentId: string; ADepth: Integer; ALinkKind: THbWaterfallLinkKind;
  const ALinkTarget: string; const AProperties: TArray<THbCardProperty>);
function HbWaterfallReplaceCards(AFacets: TList<THbFacetCategory>;
  AItems: TList<THbWaterfallCardData>;
  ACardIndexById: TDictionary<string, Integer>;
  const ACards: TArray<THbWaterfallCardData>;
  var ASelectedCardId: string;
  AOnDiagnostic: THbWaterfallDiagnosticProc): Boolean;
procedure HbWaterfallPopulateInspector(AShowInspector, AHasHierarchy: Boolean;
  AInspectorWidth, APpi: Integer; const ASelectedCardId: string;
  AItems: TList<THbWaterfallCardData>;
  ACardIndexById: TDictionary<string, Integer>;
  APnlRightInspector: TWinControl; ALblInspTitle, ALblInspDepth, ALblInspLink: TLabel;
  ABtnOpenLink: THbButton; AMemoProperties: TMemo);
procedure HbWaterfallShowFullscreenDialog(const ACard: THbWaterfallCardData);
procedure HbWaterfallBuildRowVisuals(AFacets: TList<THbFacetCategory>;
  AFacetIndexById: TDictionary<string, Integer>;
  AItems: TList<THbWaterfallCardData>;
  ACardIndexById: TDictionary<string, Integer>;
  AVisibleItemIndices: TList<Integer>;
  AVisibleRowVisuals: TList<THbWaterfallRowVisual>;
  AViewportEngine: THbViewportEngine;
  FSortOrder: THbWaterfallSortOrder;
  const AFocusedCategoryId: string; AGranularity: THbGranularity;
  AHasHierarchy, AHasCustomActions: Boolean;
  ABaseAvailW, APpi: Integer; const ATokens: THbTokens);
function HbWaterfallCaptureSnapshot(const ASurfaceId, AControlId: string;
  AMode: THbWaterfallMode; AGranularity: THbGranularity;
  const AFocusedCategoryId, ASelectedCardId: string;
  AFacets: TList<THbFacetCategory>; AItems: TList<THbWaterfallCardData>;
  const ADataState: THbDataState): string;
function HbWaterfallRestoreSnapshot(const APayload: string;
  var AMode: THbWaterfallMode; var AGranularity: THbGranularity;
  var AFocusedCategoryId, ASelectedCardId: string;
  AFacets: TList<THbFacetCategory>; AItems: TList<THbWaterfallCardData>;
  var ADataState: THbDataState): Boolean;

implementation

function HbWaterfallJsonStr(AObj: TJSONObject; const AName: string): string;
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

function HbWaterfallJsonBool(AObj: TJSONObject; const AName: string; ADefault: Boolean): Boolean;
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

function HbWaterfallJsonInt64(AObj: TJSONObject; const AName: string; ADefault: Int64): Int64;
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

function HbWaterfallDataStateKindToText(AKind: THbDataStateKind): string;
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

function HbWaterfallTextToDataStateKind(const AStr: string): THbDataStateKind;
begin
  if AStr = 'dskUnloaded' then Result := dskUnloaded
  else if AStr = 'dskEmptyRecords' then Result := dskEmptyRecords
  else if AStr = 'dskUnsupportedSource' then Result := dskUnsupportedSource
  else if AStr = 'dskFetchFailed' then Result := dskFetchFailed
  else if AStr = 'dskVerifiedEmpty' then Result := dskVerifiedEmpty
  else if AStr = 'dskHasData' then Result := dskHasData
  else Result := dskUnknown;
end;

function HbWaterfallQualificationToText(AQualification: THbCountQualification): string;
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

function HbWaterfallTextToQualification(const AStr: string): THbCountQualification;
begin
  if AStr = 'cqExact' then Result := cqExact
  else if AStr = 'cqEstimated' then Result := cqEstimated
  else if AStr = 'cqAtLeast' then Result := cqAtLeast
  else Result := cqUnknown;
end;

function HbWaterfallMaxDepthForGranularity(AGranularity: THbGranularity): Integer;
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

function HbWaterfallFormatStatusText(const ADataState: THbDataState;
  const AFocusedCategoryId: string; AVisibleCount: Integer): string;
var
  LBase: string;
begin
  if AFocusedCategoryId <> '' then
    LBase := '正向聚焦: ' + AFocusedCategoryId + ' (共 ' + IntToStr(AVisibleCount) + ' 项)'
  else
    LBase := '瀑布信息流 (共 ' + IntToStr(AVisibleCount) + ' 项有效)';

  case ADataState.Kind of
    dskUnloaded: Result := 'Unloaded | ' + LBase;
    dskEmptyRecords: Result := 'EmptyRecords | ' + LBase;
    dskUnsupportedSource: Result := 'UnsupportedSource | ' + ADataState.ErrorReason + ' | ' + LBase;
    dskFetchFailed: Result := 'FetchFailed: ' + ADataState.ErrorReason + ' | ' + LBase;
    dskVerifiedEmpty: Result := 'VerifiedEmpty (' + ADataState.VerifiedEmptyBasis + ') | ' + LBase;
    dskUnknown: Result := 'Unknown | ' + LBase;
    dskHasData: Result := LBase;
  else
    Result := LBase;
  end;
end;

function HbWaterfallHasHierarchy(AItems: TList<THbWaterfallCardData>): Boolean;
var
  I: Integer;
begin
  Result := False;
  if AItems = nil then
    Exit;
  for I := 0 to AItems.Count - 1 do
  begin
    if (AItems[I].Depth > 0) or (AItems[I].ParentId <> '') or AItems[I].HasChildren then
    begin
      Result := True;
      Exit;
    end;
  end;
end;

function HbWaterfallFindCard(AItems: TList<THbWaterfallCardData>;
  ACardIndexById: TDictionary<string, Integer>; const ACardId: string;
  out ACard: THbWaterfallCardData): Boolean;
var
  I: Integer;
begin
  if (ACardIndexById <> nil) and ACardIndexById.TryGetValue(ACardId, I) and
     (I >= 0) and (I < AItems.Count) and (AItems[I].Id = ACardId) then
  begin
    ACard := AItems[I];
    Exit(True);
  end;
  Result := False;
  for I := 0 to AItems.Count - 1 do
  begin
    if AItems[I].Id = ACardId then
    begin
      if ACardIndexById <> nil then
        ACardIndexById.AddOrSetValue(ACardId, I);
      ACard := AItems[I];
      Exit(True);
    end;
  end;
end;

function HbWaterfallIsCategoryVisible(AFacets: TList<THbFacetCategory>;
  AFacetIndexById: TDictionary<string, Integer>;
  const AFocusedCategoryId, ACategoryId: string): Boolean;
var
  I: Integer;
begin
  Result := True;
  if (AFocusedCategoryId <> '') and (AFocusedCategoryId <> ACategoryId) then
    Exit(False);

  if (AFacetIndexById <> nil) and AFacetIndexById.TryGetValue(ACategoryId, I) and
     (I >= 0) and (I < AFacets.Count) and (AFacets[I].Id = ACategoryId) then
    Exit(not AFacets[I].IsExcluded);

  for I := 0 to AFacets.Count - 1 do
  begin
    if AFacets[I].Id = ACategoryId then
    begin
      if AFacetIndexById <> nil then
        AFacetIndexById.AddOrSetValue(ACategoryId, I);
      if AFacets[I].IsExcluded then
        Exit(False);
      Break;
    end;
  end;
end;

function HbWaterfallIsCardVisible(AFacets: TList<THbFacetCategory>;
  AFacetIndexById: TDictionary<string, Integer>;
  AItems: TList<THbWaterfallCardData>;
  ACardIndexById: TDictionary<string, Integer>;
  const AFocusedCategoryId: string; AGranularity: THbGranularity;
  const ACard: THbWaterfallCardData): Boolean;
var
  CurParentId: string;
  ParentCard: THbWaterfallCardData;
  MaxDepth: Integer;
begin
  if not HbWaterfallIsCategoryVisible(AFacets, AFacetIndexById, AFocusedCategoryId, ACard.CategoryId) then
    Exit(False);

  MaxDepth := HbWaterfallMaxDepthForGranularity(AGranularity);
  if ACard.Depth > MaxDepth then
    Exit(False);

  CurParentId := ACard.ParentId;
  while CurParentId <> '' do
  begin
    if HbWaterfallFindCard(AItems, ACardIndexById, CurParentId, ParentCard) then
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

function HbWaterfallResolveCardActions(const AItem: THbWaterfallCardData;
  const ADefaults: THbWaterfallCardActions): THbWaterfallCardActions;
var
  S: Integer;
begin
  for S := 0 to HB_WF_CUSTOM_ACTION_COUNT - 1 do
  begin
    if AItem.CustomActions[S].Suppressed then
      Result[S] := THbWaterfallCardAction.Empty
    else if AItem.CustomActions[S].HasVisualContent then
      Result[S] := AItem.CustomActions[S]
    else if ADefaults[S].HasVisualContent then
      Result[S] := ADefaults[S]
    else
      Result[S] := THbWaterfallCardAction.Empty;
  end;
end;

function HbWaterfallHasAnyCustomActions(AItems: TList<THbWaterfallCardData>;
  const ADefaults: THbWaterfallCardActions): Boolean;
var
  I, S: Integer;
  Resolved: THbWaterfallCardActions;
begin
  for S := 0 to HB_WF_CUSTOM_ACTION_COUNT - 1 do
    if ADefaults[S].HasVisualContent then
      Exit(True);
  if AItems = nil then
    Exit(False);
  for I := 0 to AItems.Count - 1 do
  begin
    Resolved := HbWaterfallResolveCardActions(AItems[I], ADefaults);
    for S := 0 to HB_WF_CUSTOM_ACTION_COUNT - 1 do
      if Resolved[S].HasVisualContent then
        Exit(True);
  end;
  Result := False;
end;

procedure HbWaterfallAddCardToStore(AItems: TList<THbWaterfallCardData>;
  ACardIndexById: TDictionary<string, Integer>;
  const AId, ACatId, ACatTitle, ATitle, ASummary, ADetails, AQuote: string;
  AState: THbWaterfallItemState; ABadgeTone: THbBadgeTone;
  const AParentId: string; ADepth: Integer; ALinkKind: THbWaterfallLinkKind;
  const ALinkTarget: string; const AProperties: TArray<THbCardProperty>);
var
  Card, ParentCard: THbWaterfallCardData;
  I, CalculatedDepth: Integer;
begin
  Card := Default(THbWaterfallCardData);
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

  if ADepth >= 0 then
    Card.Depth := ADepth
  else if AParentId <> '' then
  begin
    CalculatedDepth := 1;
    if HbWaterfallFindCard(AItems, ACardIndexById, AParentId, ParentCard) then
      CalculatedDepth := ParentCard.Depth + 1;
    Card.Depth := CalculatedDepth;
  end
  else
    Card.Depth := 0;

  if AParentId <> '' then
  begin
    if (ACardIndexById <> nil) and ACardIndexById.TryGetValue(AParentId, I) and
       (I >= 0) and (I < AItems.Count) and (AItems[I].Id = AParentId) then
    begin
      ParentCard := AItems[I];
      ParentCard.HasChildren := True;
      AItems[I] := ParentCard;
    end
    else
    begin
      for I := 0 to AItems.Count - 1 do
      begin
        if AItems[I].Id = AParentId then
        begin
          ParentCard := AItems[I];
          ParentCard.HasChildren := True;
          AItems[I] := ParentCard;
          if ACardIndexById <> nil then
            ACardIndexById.AddOrSetValue(AParentId, I);
          Break;
        end;
      end;
    end;
  end;

  I := AItems.Add(Card);
  if ACardIndexById <> nil then
    ACardIndexById.AddOrSetValue(Card.Id, I);
end;

function HbWaterfallReplaceCards(AFacets: TList<THbFacetCategory>;
  AItems: TList<THbWaterfallCardData>;
  ACardIndexById: TDictionary<string, Integer>;
  const ACards: TArray<THbWaterfallCardData>;
  var ASelectedCardId: string;
  AOnDiagnostic: THbWaterfallDiagnosticProc): Boolean;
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
  Result := False;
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
        if Assigned(AOnDiagnostic) then AOnDiagnostic('replace-rejected reason=empty-id');
        Exit;
      end;
      if LIdMap.ContainsKey(LId) then
      begin
        if Assigned(AOnDiagnostic) then AOnDiagnostic('replace-rejected reason=duplicate-id');
        Exit;
      end;
      LIdMap.Add(LId, I);
    end;

    for I := 0 to High(ACards) do
    begin
      LParentId := ACards[I].ParentId;
      if (LParentId <> '') and (not LIdMap.ContainsKey(LParentId)) then
      begin
        if Assigned(AOnDiagnostic) then AOnDiagnostic('replace-rejected reason=orphan-parent');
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
          if Assigned(AOnDiagnostic) then AOnDiagnostic('replace-rejected reason=cycle');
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
      for I := 0 to AItems.Count - 1 do
        if not LExisting.ContainsKey(AItems[I].Id) then
          LExisting.Add(AItems[I].Id, AItems[I]);

      if (ASelectedCardId <> '') and (not LIdMap.ContainsKey(ASelectedCardId)) then
        ASelectedCardId := '';

      AItems.Clear;
      if ACardIndexById <> nil then
        ACardIndexById.Clear;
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
        AItems.Add(LNewCard);
        if ACardIndexById <> nil then
          ACardIndexById.AddOrSetValue(LNewCard.Id, I);
      end;
    finally
      LExisting.Free;
    end;

    for K := 0 to AFacets.Count - 1 do
    begin
      LStateFacet := AFacets[K];
      LStateFacet.Count := 0;
      AFacets[K] := LStateFacet;
    end;
    for I := 0 to AItems.Count - 1 do
      for K := 0 to AFacets.Count - 1 do
        if AFacets[K].Id = AItems[I].CategoryId then
        begin
          LStateFacet := AFacets[K];
          Inc(LStateFacet.Count);
          AFacets[K] := LStateFacet;
          Break;
        end;

    Result := True;
  finally
    LVisited.Free;
    LIdMap.Free;
  end;
end;

procedure HbWaterfallPopulateInspector(AShowInspector, AHasHierarchy: Boolean;
  AInspectorWidth, APpi: Integer; const ASelectedCardId: string;
  AItems: TList<THbWaterfallCardData>;
  ACardIndexById: TDictionary<string, Integer>;
  APnlRightInspector: TWinControl; ALblInspTitle, ALblInspDepth, ALblInspLink: TLabel;
  ABtnOpenLink: THbButton; AMemoProperties: TMemo);
var
  Card: THbWaterfallCardData;
  I: Integer;
begin
  if AShowInspector and (ASelectedCardId <> '') and
     HbWaterfallFindCard(AItems, ACardIndexById, ASelectedCardId, Card) and
     ((Card.LinkTarget <> '') or (Length(Card.Properties) > 0)) then
  begin
    APnlRightInspector.Visible := True;
    APnlRightInspector.Width := Round(AInspectorWidth * (Max(96, APpi) / 96.0));
    ALblInspTitle.Caption := Card.Title;
    ALblInspDepth.Visible := AHasHierarchy;
    if AHasHierarchy then
      ALblInspDepth.Caption := Format('层级: L%d (深度 %d)', [Card.Depth, Card.Depth]);

    if Card.LinkTarget <> '' then
    begin
      ALblInspLink.Caption := '资源: ' + Card.LinkTarget;
      ABtnOpenLink.Visible := True;
    end
    else
    begin
      ALblInspLink.Caption := '资源链接: 无';
      ABtnOpenLink.Visible := False;
    end;

    AMemoProperties.Lines.Clear;
    for I := 0 to High(Card.Properties) do
      AMemoProperties.Lines.Add(Format('%s: %s', [Card.Properties[I].Key, Card.Properties[I].Value]));
  end
  else
  begin
    APnlRightInspector.Width := 0;
    APnlRightInspector.Visible := False;
  end;
end;

procedure HbWaterfallShowFullscreenDialog(const ACard: THbWaterfallCardData);
var
  PreviewForm: TForm;
  TitleLbl: TLabel;
  DetailMemo: TMemo;
  NativeCloseBtn: TButton;
begin
  PreviewForm := TForm.CreateNew(nil);
  try
    PreviewForm.Caption := '全屏预览 - ' + ACard.Title;
    PreviewForm.Width := 800;
    PreviewForm.Height := 600;
    PreviewForm.Position := poScreenCenter;

    TitleLbl := TLabel.Create(PreviewForm);
    TitleLbl.Parent := PreviewForm;
    TitleLbl.Left := 20;
    TitleLbl.Top := 20;
    TitleLbl.Font.Size := 14;
    TitleLbl.Font.Style := [fsBold];
    TitleLbl.Caption := Format('[L%d] %s (%s)', [ACard.Depth, ACard.Title, ACard.CategoryTitle]);

    DetailMemo := TMemo.Create(PreviewForm);
    DetailMemo.Parent := PreviewForm;
    DetailMemo.Left := 20;
    DetailMemo.Top := 60;
    DetailMemo.Width := 740;
    DetailMemo.Height := 460;
    DetailMemo.ReadOnly := True;
    DetailMemo.ScrollBars := ssVertical;

    DetailMemo.Lines.Add('=== 摘要 ===');
    DetailMemo.Lines.Add(ACard.SummaryText);
    DetailMemo.Lines.Add('');
    DetailMemo.Lines.Add('=== 详情内容 ===');
    if ACard.DetailText <> '' then
      DetailMemo.Lines.Add(ACard.DetailText)
    else
      DetailMemo.Lines.Add('(无额外详情)');
    DetailMemo.Lines.Add('');

    if ACard.LinkTarget <> '' then
    begin
      DetailMemo.Lines.Add('=== 链接资源 ===');
      DetailMemo.Lines.Add(ACard.LinkTarget);
      DetailMemo.Lines.Add('');
    end;

    NativeCloseBtn := TButton.Create(PreviewForm);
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

procedure HbWaterfallBuildRowVisuals(AFacets: TList<THbFacetCategory>;
  AFacetIndexById: TDictionary<string, Integer>;
  AItems: TList<THbWaterfallCardData>;
  ACardIndexById: TDictionary<string, Integer>;
  AVisibleItemIndices: TList<Integer>;
  AVisibleRowVisuals: TList<THbWaterfallRowVisual>;
  AViewportEngine: THbViewportEngine;
  FSortOrder: THbWaterfallSortOrder;
  const AFocusedCategoryId: string; AGranularity: THbGranularity;
  AHasHierarchy, AHasCustomActions: Boolean;
  ABaseAvailW, APpi: Integer; const ATokens: THbTokens);
var
  Step, I, K, VisCount, CurDepth, ClosingAncestors, CardSlotHeight, CardW: Integer;
  Item: THbWaterfallCardData;
  RowVis: THbWaterfallRowVisual;
  DpiScale: Double;
begin
  DpiScale := Max(96, APpi) / 96.0;
  AVisibleItemIndices.Clear;
  AVisibleRowVisuals.Clear;
  for Step := 0 to AItems.Count - 1 do
  begin
    if FSortOrder = wsoDescending then
      I := AItems.Count - 1 - Step
    else
      I := Step;
    if HbWaterfallIsCardVisible(AFacets, AFacetIndexById, AItems, ACardIndexById,
         AFocusedCategoryId, AGranularity, AItems[I]) then
      AVisibleItemIndices.Add(I);
  end;

  VisCount := AVisibleItemIndices.Count;
  CardW := Max(200, ABaseAvailW - Round(20 * DpiScale));
  AViewportEngine.BeginUpdate;
  AViewportEngine.Clear;
  try
    for K := 0 to VisCount - 1 do
    begin
      Item := AItems[AVisibleItemIndices[K]];
      CurDepth := Max(0, Item.Depth);
      RowVis.ShowLevelBadge := AHasHierarchy;
      RowVis.ReserveCustomActions := AHasCustomActions;
      RowVis.IsFirstVisible := (K = 0);
      RowVis.IsLastVisible := (K = VisCount - 1);
      if K > 0 then
        RowVis.PrevDepth := Max(0, AItems[AVisibleItemIndices[K - 1]].Depth)
      else
        RowVis.PrevDepth := -1;
      if K + 1 < VisCount then
        RowVis.NextDepth := Max(0, AItems[AVisibleItemIndices[K + 1]].Depth)
      else
        RowVis.NextDepth := -1;

      if AHasHierarchy and (K > 0) and (CurDepth = 0) then
        RowVis.TopGapPx := Round(HB_WF_ROOT_GAP_DIP * DpiScale)
      else
        RowVis.TopGapPx := 0;

      if AHasHierarchy then
      begin
        if RowVis.NextDepth < 0 then
          ClosingAncestors := CurDepth
        else
          ClosingAncestors := Max(0, CurDepth - RowVis.NextDepth);
        RowVis.BottomNestPadPx := ClosingAncestors * Round(HB_WF_CLOSE_PAD_DIP * DpiScale);
      end
      else
        RowVis.BottomNestPadPx := 0;

      AVisibleRowVisuals.Add(RowVis);
      CardSlotHeight := THbWaterfallCard.EstimateSlotHeight(Item, CardW, APpi, RowVis, ATokens);
      AViewportEngine.AddItem(Item.Id, CardSlotHeight);
    end;
  finally
    AViewportEngine.EndUpdate;
  end;
end;

function HbWaterfallCaptureSnapshot(const ASurfaceId, AControlId: string;
  AMode: THbWaterfallMode; AGranularity: THbGranularity;
  const AFocusedCategoryId, ASelectedCardId: string;
  AFacets: TList<THbFacetCategory>; AItems: TList<THbWaterfallCardData>;
  const ADataState: THbDataState): string;
var
  Obj, CardStatesObj, DataObj: TJSONObject;
  ExArr, ColArr, ExpArr: TJSONArray;
  I: Integer;
begin
  Obj := TJSONObject.Create;
  try
    Obj.AddPair('surface_id', ASurfaceId);
    Obj.AddPair('control_id', AControlId);
    Obj.AddPair('mode', TJSONNumber.Create(Ord(AMode)));
    Obj.AddPair('granularity', TJSONNumber.Create(Ord(AGranularity)));
    Obj.AddPair('focused_category', AFocusedCategoryId);
    Obj.AddPair('selected_card', ASelectedCardId);
    Obj.AddPair('timestamp_utc', TJSONNumber.Create(DateTimeToUnix(TTimeZone.Local.ToUniversalTime(Now), False) * 1000));

    CardStatesObj := TJSONObject.Create;
    DataObj := TJSONObject.Create;
    Obj.AddPair('card_states', CardStatesObj);
    Obj.AddPair('data_state', DataObj);

    ExArr := TJSONArray.Create;
    for I := 0 to AFacets.Count - 1 do
      if AFacets[I].IsExcluded then
        ExArr.Add(AFacets[I].Id);
    Obj.AddPair('excluded_facets', ExArr);

    ColArr := TJSONArray.Create;
    ExpArr := TJSONArray.Create;
    for I := 0 to AItems.Count - 1 do
    begin
      CardStatesObj.AddPair(AItems[I].Id, TJSONNumber.Create(Ord(AItems[I].State)));
      if AItems[I].Collapsed then
        ColArr.Add(AItems[I].Id);
      if AItems[I].IsExpanded then
        ExpArr.Add(AItems[I].Id);
    end;
    Obj.AddPair('collapsed_cards', ColArr);
    Obj.AddPair('expanded_cards', ExpArr);

    DataObj.AddPair('kind', HbWaterfallDataStateKindToText(ADataState.Kind));
    DataObj.AddPair('source_ref', ADataState.SourceRef);
    DataObj.AddPair('error_reason', ADataState.ErrorReason);
    DataObj.AddPair('verified_empty_basis', ADataState.VerifiedEmptyBasis);
    DataObj.AddPair('has_count', TJSONBool.Create(ADataState.QualifiedCount.HasCount));
    DataObj.AddPair('count', TJSONNumber.Create(ADataState.QualifiedCount.Count));
    DataObj.AddPair('qualification', HbWaterfallQualificationToText(ADataState.QualifiedCount.Qualification));
    DataObj.AddPair('is_stale', TJSONBool.Create(ADataState.IsStale));

    Result := Obj.ToJSON;
  finally
    Obj.Free;
  end;
end;

function HbWaterfallRestoreSnapshot(const APayload: string;
  var AMode: THbWaterfallMode; var AGranularity: THbGranularity;
  var AFocusedCategoryId, ASelectedCardId: string;
  AFacets: TList<THbFacetCategory>; AItems: TList<THbWaterfallCardData>;
  var ADataState: THbDataState): Boolean;
var
  Val: TJSONValue;
  Obj, CardStatesObj, DataObj: TJSONObject;
  ExArr, ColArr, ExpArr: TJSONArray;
  I, J: Integer;
  Cat: THbFacetCategory;
  Item: THbWaterfallCardData;
  LQCount: THbQualifiedCount;
  LDataState: THbDataState;
begin
  Result := False;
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
        AMode := THbWaterfallMode(TJSONNumber(Obj.Values['mode']).AsInt);
      if Obj.Values['granularity'] is TJSONNumber then
        AGranularity := THbGranularity(TJSONNumber(Obj.Values['granularity']).AsInt);
      if Obj.Values['focused_category'] <> nil then
        AFocusedCategoryId := Obj.Values['focused_category'].Value;
      if Obj.Values['selected_card'] <> nil then
        ASelectedCardId := Obj.Values['selected_card'].Value;

      if Obj.Values['excluded_facets'] is TJSONArray then
      begin
        ExArr := TJSONArray(Obj.Values['excluded_facets']);
        for I := 0 to AFacets.Count - 1 do
        begin
          Cat := AFacets[I];
          Cat.IsExcluded := False;
          for J := 0 to ExArr.Count - 1 do
          begin
            if ExArr.Items[J].Value = Cat.Id then
            begin
              Cat.IsExcluded := True;
              Break;
            end;
          end;
          AFacets[I] := Cat;
        end;
      end;

      ColArr := nil;
      ExpArr := nil;
      CardStatesObj := nil;
      if Obj.Values['card_states'] is TJSONObject then
        CardStatesObj := TJSONObject(Obj.Values['card_states']);
      if Obj.Values['collapsed_cards'] is TJSONArray then
        ColArr := TJSONArray(Obj.Values['collapsed_cards']);
      if Obj.Values['expanded_cards'] is TJSONArray then
        ExpArr := TJSONArray(Obj.Values['expanded_cards']);

      for I := 0 to AItems.Count - 1 do
      begin
        Item := AItems[I];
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
        AItems[I] := Item;
      end;

      if Obj.Values['data_state'] is TJSONObject then
      begin
        DataObj := TJSONObject(Obj.Values['data_state']);
        LQCount.HasCount := HbWaterfallJsonBool(DataObj, 'has_count', False);
        LQCount.Count := HbWaterfallJsonInt64(DataObj, 'count', 0);
        LQCount.Qualification := HbWaterfallTextToQualification(HbWaterfallJsonStr(DataObj, 'qualification'));
        if not LQCount.HasCount then
          LQCount := THbQualifiedCount.Unknown;

        case HbWaterfallTextToDataStateKind(HbWaterfallJsonStr(DataObj, 'kind')) of
          dskUnloaded:
            LDataState := THbDataState.CreateUnloaded(HbWaterfallJsonStr(DataObj, 'source_ref'));
          dskEmptyRecords:
            if LQCount.HasCount then
              LDataState := THbDataState.CreateEmptyRecords(HbWaterfallJsonStr(DataObj, 'source_ref'), LQCount)
            else
              LDataState := THbDataState.CreateEmptyRecords(HbWaterfallJsonStr(DataObj, 'source_ref'));
          dskUnsupportedSource:
            LDataState := THbDataState.CreateUnsupportedSource(
              HbWaterfallJsonStr(DataObj, 'source_ref'), HbWaterfallJsonStr(DataObj, 'error_reason'));
          dskFetchFailed:
            if LQCount.HasCount then
              LDataState := THbDataState.CreateFetchFailed(
                HbWaterfallJsonStr(DataObj, 'source_ref'), HbWaterfallJsonStr(DataObj, 'error_reason'),
                LQCount, HbWaterfallJsonBool(DataObj, 'is_stale', True))
            else
              LDataState := THbDataState.CreateFetchFailed(
                HbWaterfallJsonStr(DataObj, 'source_ref'), HbWaterfallJsonStr(DataObj, 'error_reason'));
          dskVerifiedEmpty:
            LDataState := THbDataState.CreateVerifiedEmpty(
              HbWaterfallJsonStr(DataObj, 'source_ref'), HbWaterfallJsonStr(DataObj, 'verified_empty_basis'));
          dskHasData:
            LDataState := THbDataState.CreateHasData(LQCount, HbWaterfallJsonStr(DataObj, 'source_ref'));
        else
          LDataState := THbDataState.CreateUnknown(HbWaterfallJsonStr(DataObj, 'source_ref'));
        end;
        ADataState := LDataState;
      end;

      Result := True;
    end;
  finally
    Val.Free;
  end;
end;

end.
