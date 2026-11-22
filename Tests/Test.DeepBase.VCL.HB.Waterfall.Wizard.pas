unit Test.DeepBase.VCL.HB.Waterfall.Wizard;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.JSON,
  Vcl.Controls,
  Vcl.Graphics,
  Vcl.Forms,
  DeepBase.HB.Core,
  DeepBase.HB.DataState.Types,
  DeepBase.HB.Waterfall.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Waterfall;

type
  [TestFixture]
  TWaterfallWizardTests = class
  private
    FForm: TForm;
    FWF: THbFacetWaterfall;
    function MakeCard(const AId, AParent, ATitle: string; ADepth: Integer): THbWaterfallCardData;
    function DiagHas(const APart: string): Boolean;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure ReplaceCards_KeepsInteractionAndRejectsBadInput;
    [Test] procedure ReplaceCards_RejectsDuplicateOrphanAndCycle;
    [Test] procedure SetCardState_IsObservableAndNotSelection;
    [Test] procedure SetCardState_BadgeTextFitsAt96And144;
    [Test] procedure DataState_FourStatesStayDistinct;
    [Test] procedure Snapshot_RestoresStateAndInteraction;
    [Test] procedure ReplaceCards_TwoHundredCardsMatchOrderAndDepth;
  end;

implementation

function TWaterfallWizardTests.MakeCard(const AId, AParent, ATitle: string;
  ADepth: Integer): THbWaterfallCardData;
begin
  Result := Default(THbWaterfallCardData);
  Result.Id := AId;
  Result.ParentId := AParent;
  Result.Title := ATitle;
  Result.Depth := ADepth;
  Result.CategoryId := 'today';
  Result.CategoryTitle := '今天';
  Result.SummaryText := '摘要';
  Result.State := wisNormal;
end;

function TWaterfallWizardTests.DiagHas(const APart: string): Boolean;
var
  LLine: string;
begin
  Result := False;
  for LLine in FWF.DiagnosticLines do
    if LLine.Contains(APart) then
      Exit(True);
end;

procedure TWaterfallWizardTests.Setup;
begin
  FForm := TForm.CreateNew(nil);
  FForm.Position := poDesigned;
  FForm.Left := -32000;
  FForm.Top := -32000;
  FForm.ClientWidth := 1400;
  FForm.ClientHeight := 900;
  FForm.Visible := False;
  FWF := THbFacetWaterfall.Create(FForm);
  FWF.Parent := FForm;
  FWF.Align := alClient;
  FWF.AddFacet('today', '今天');
end;

procedure TWaterfallWizardTests.TearDown;
begin
  FForm.Free;
  FForm := nil;
  FWF := nil;
end;

procedure TWaterfallWizardTests.ReplaceCards_KeepsInteractionAndRejectsBadInput;
var
  LCards: TArray<THbWaterfallCardData>;
  LCard: THbWaterfallCardData;
  LSnap: TJSONValue;
begin
  FWF.AddCard('p', 'today', '今天', '父', '摘要', '', '', wisNormal, btBrand, '', 0);
  FWF.AddCard('c', 'today', '今天', '子', '摘要', '', '', wisNormal, btBrand, 'p', -1);
  FWF.FocusFacet('today');
  FWF.SelectCard('p');
  FWF.SetCardCollapsed('p', True);
  FWF.SetCardDetailExpanded('c', True);

  SetLength(LCards, 2);
  LCards[0] := MakeCard('p', '', '父-新', -1);
  LCards[1] := MakeCard('c', 'p', '子-新', -1);
  FWF.ReplaceCards(LCards);

  Assert.IsTrue(FWF.FindCard('p', LCard));
  Assert.IsTrue(LCard.Collapsed, 'collapse follows the stable id');
  Assert.IsTrue(LCard.HasChildren, 'parent link is resolved');
  Assert.AreEqual(0, LCard.Depth);
  Assert.IsTrue(FWF.FindCard('c', LCard));
  Assert.IsTrue(LCard.IsExpanded, 'expand follows the stable id');
  Assert.AreEqual('p', LCard.ParentId);
  Assert.AreEqual(1, LCard.Depth);
  Assert.AreEqual('子-新', LCard.Title);

  LSnap := TJSONObject.ParseJSONValue(FWF.CaptureSnapshot);
  try
    Assert.AreEqual('today', TJSONObject(LSnap).GetValue('focused_category').Value);
    Assert.AreEqual('p', TJSONObject(LSnap).GetValue('selected_card').Value);
  finally
    LSnap.Free;
  end;

  SetLength(LCards, 1);
  LCards[0] := MakeCard('x', 'missing', '坏', -1);
  FWF.ReplaceCards(LCards);
  Assert.IsTrue(FWF.FindCard('p', LCard), 'rejected batch must keep the previous set');
  Assert.IsFalse(FWF.FindCard('x', LCard));
  Assert.IsTrue(DiagHas('replace-rejected reason=orphan-parent'));
end;

procedure TWaterfallWizardTests.ReplaceCards_RejectsDuplicateOrphanAndCycle;
var
  LCards: TArray<THbWaterfallCardData>;
  LCard: THbWaterfallCardData;
begin
  FWF.AddCard('keep', 'today', '今天', '旧', '摘要');
  SetLength(LCards, 2);
  LCards[0] := MakeCard('a', '', '甲', 0);
  LCards[1] := MakeCard('a', '', '甲二', 0);
  FWF.ReplaceCards(LCards);
  Assert.IsTrue(FWF.FindCard('keep', LCard));
  Assert.IsFalse(FWF.FindCard('a', LCard));
  Assert.IsTrue(DiagHas('replace-rejected reason=duplicate-id'));

  SetLength(LCards, 1);
  LCards[0] := MakeCard('', '', '空', 0);
  FWF.ReplaceCards(LCards);
  Assert.IsTrue(FWF.FindCard('keep', LCard));
  Assert.IsTrue(DiagHas('replace-rejected reason=empty-id'));

  SetLength(LCards, 2);
  LCards[0] := MakeCard('a', 'b', '甲', -1);
  LCards[1] := MakeCard('b', 'a', '乙', -1);
  FWF.ReplaceCards(LCards);
  Assert.IsTrue(FWF.FindCard('keep', LCard));
  Assert.IsFalse(FWF.FindCard('a', LCard));
  Assert.IsTrue(DiagHas('replace-rejected reason=cycle'));
end;

procedure TWaterfallWizardTests.SetCardState_IsObservableAndNotSelection;
var
  LText: string;
  LColor: TColor;
  LWidth, LTextWidth, LRight: Integer;
  LCard: THbWaterfallCardData;
begin
  FWF.AddCard('s', 'today', '今天', '步骤', '摘要');
  FWF.AddCard('other', 'today', '今天', '另一', '摘要');
  Assert.IsFalse(FWF.SetCardState('missing', wisActive));
  Assert.IsTrue(DiagHas('set-state-miss id=missing'));
  Assert.IsTrue(FWF.SetCardState('s', wisActive));
  FWF.SelectCard('other');
  Assert.IsTrue(FWF.CardStateSignals('s', LText, LColor, LWidth, LTextWidth, LRight));
  Assert.AreEqual('当前', LText);
  Assert.AreEqual(AlphaColorToColor(THbTheme.Tokens.Primary), LColor);
  Assert.IsTrue(FWF.FindCard('s', LCard));
  Assert.AreEqual(Ord(wisActive), Ord(LCard.State));
  Assert.IsTrue(FWF.SetCardState('s', wisCompleted));
  Assert.IsTrue(FWF.CardStateSignals('s', LText, LColor, LWidth, LTextWidth, LRight));
  Assert.AreEqual('完成', LText);
  Assert.AreEqual(AlphaColorToColor(THbTheme.Tokens.Success), LColor);
  Assert.AreNotEqual(AlphaColorToColor(THbTheme.Tokens.Primary), LColor);
end;

procedure TWaterfallWizardTests.SetCardState_BadgeTextFitsAt96And144;
var
  LText: string;
  LColor: TColor;
  LWidth, LTextWidth, LRight: Integer;
begin
  FWF.AddCard('s', 'today', '今天', '步骤', '摘要');
  // Scaled 窗体的 CurrentPPI 读的是窗口 DPI，本机窗口仍是 96，144 那一支不会发生。
  // 关掉 Scaled 后 CurrentPPI 才等于 ScaleForPPI 写入的值，徽标才能按 144 排。
  FForm.Scaled := False;
  FWF.ScaleForPPI(96);
  Assert.IsTrue(FWF.SetCardState('s', wisActive));
  Assert.AreEqual(96, FWF.CurrentPPI);
  Assert.IsTrue(FWF.CardStateSignals('s', LText, LColor, LWidth, LTextWidth, LRight));
  Assert.AreEqual('当前', LText);
  Assert.IsTrue(LWidth >= LTextWidth, '96 DPI state text is clipped');
  Assert.IsTrue(LRight <= FWF.ClientWidth, '96 DPI state text leaves the waterfall');

  FWF.ScaleForPPI(144);
  Assert.IsTrue(FWF.SetCardState('s', wisCompleted));
  Assert.AreEqual(144, FWF.CurrentPPI);
  Assert.IsTrue(FWF.CardStateSignals('s', LText, LColor, LWidth, LTextWidth, LRight));
  Assert.AreEqual('完成', LText);
  Assert.IsTrue(LWidth >= LTextWidth, '144 DPI state text is clipped');
  Assert.IsTrue(LRight <= FWF.ClientWidth, '144 DPI state text leaves the waterfall');
end;

procedure TWaterfallWizardTests.DataState_FourStatesStayDistinct;
var
  LBad: THbDataState;
  LCard: THbWaterfallCardData;
begin
  Assert.AreEqual(Ord(dskUnloaded), Ord(FWF.DataState.Kind));
  Assert.IsTrue(FWF.StatusText.Contains('Unloaded'));
  Assert.IsFalse(FWF.StatusText.Contains('VerifiedEmpty'));

  FWF.DataState := THbDataState.CreateEmptyRecords('probe');
  Assert.AreEqual(Ord(dskEmptyRecords), Ord(FWF.DataState.Kind));
  Assert.IsTrue(FWF.StatusText.Contains('EmptyRecords'));
  Assert.IsFalse(FWF.StatusText.Contains('Unloaded |'));

  FWF.DataState := THbDataState.CreateFetchFailed('probe', 'read failed');
  Assert.AreEqual(Ord(dskFetchFailed), Ord(FWF.DataState.Kind));
  Assert.IsTrue(FWF.StatusText.Contains('FetchFailed'));
  Assert.IsTrue(FWF.StatusText.Contains('read failed'));

  FWF.DataState := THbDataState.CreateVerifiedEmpty('probe', 'db-count');
  Assert.AreEqual(Ord(dskVerifiedEmpty), Ord(FWF.DataState.Kind));
  Assert.IsTrue(FWF.StatusText.Contains('VerifiedEmpty'));
  Assert.IsTrue(FWF.StatusText.Contains('db-count'));
  Assert.IsFalse(FWF.StatusText.Contains('EmptyRecords'));

  FWF.DataState := THbDataState.CreateHasData(THbQualifiedCount.Exact(4), 'probe');
  Assert.AreEqual(Ord(dskHasData), Ord(FWF.DataState.Kind));
  Assert.IsTrue(FWF.DataState.StatusSummary.Contains('HasData'));
  Assert.IsFalse(FWF.StatusText.Contains('Unloaded'));

  FWF.AddCard('keep', 'today', '今天', '旧', '摘要');
  LBad := Default(THbDataState);
  LBad.Kind := dskHasData;
  LBad.QualifiedCount := THbQualifiedCount.Exact(0);
  var LAssignBad: TProc :=
    procedure
    begin
      FWF.DataState := LBad;
    end;
  Assert.WillRaise(LAssignBad, EHbInvalidDataStateException);
  Assert.AreEqual(Ord(dskHasData), Ord(FWF.DataState.Kind));
  Assert.IsTrue(FWF.FindCard('keep', LCard));
end;

procedure TWaterfallWizardTests.Snapshot_RestoresStateAndInteraction;
var
  LSnap: string;
  LCard: THbWaterfallCardData;
  LObj: TJSONValue;
begin
  FWF.AddCard('p', 'today', '今天', '父', '摘要', '', '', wisNormal, btBrand, '', 0);
  FWF.AddCard('c', 'today', '今天', '子', '摘要', '', '', wisActive, btBrand, 'p', 1);
  FWF.FocusFacet('today');
  FWF.SelectCard('c');
  FWF.SetCardCollapsed('p', True);
  FWF.SetCardDetailExpanded('c', True);
  FWF.DataState := THbDataState.CreateVerifiedEmpty('probe', 'snapshot-basis');
  LSnap := FWF.CaptureSnapshot;

  LObj := TJSONObject.ParseJSONValue(LSnap);
  try
    Assert.IsNotNull(TJSONObject(LObj).Values['card_states']);
  finally
    LObj.Free;
  end;

  FWF.SetCardState('c', wisBlocked);
  FWF.SetCardCollapsed('p', False);
  FWF.SetCardDetailExpanded('c', False);
  FWF.FocusFacet('');
  FWF.SelectCard('p');
  FWF.DataState := THbDataState.CreateUnloaded('changed');
  FWF.RestoreSnapshot(LSnap);

  Assert.IsTrue(FWF.FindCard('c', LCard));
  Assert.AreEqual(Ord(wisActive), Ord(LCard.State));
  Assert.IsTrue(LCard.IsExpanded);
  Assert.IsTrue(FWF.FindCard('p', LCard));
  Assert.IsTrue(LCard.Collapsed);
  LObj := TJSONObject.ParseJSONValue(FWF.CaptureSnapshot);
  try
    Assert.AreEqual('today', TJSONObject(LObj).GetValue('focused_category').Value);
    Assert.AreEqual('c', TJSONObject(LObj).GetValue('selected_card').Value);
  finally
    LObj.Free;
  end;
  Assert.AreEqual(Ord(dskVerifiedEmpty), Ord(FWF.DataState.Kind));
  Assert.IsTrue(FWF.DataState.StatusSummary.Contains('snapshot-basis'));
end;

procedure TWaterfallWizardTests.ReplaceCards_TwoHundredCardsMatchOrderAndDepth;
var
  LCards: TArray<THbWaterfallCardData>;
  LIds: TArray<string>;
  LCard: THbWaterfallCardData;
  I: Integer;
begin
  SetLength(LCards, 200);
  LCards[0] := MakeCard('c000', '', '根', 0);
  for I := 1 to 199 do
  begin
    if I <= 10 then
      LCards[I] := MakeCard(Format('c%.3d', [I]), 'c000', '子', -1)
    else
      LCards[I] := MakeCard(Format('c%.3d', [I]), '', '卡', 0);
  end;
  FWF.ReplaceCards(LCards);
  LIds := FWF.VisibleCardIds;
  Assert.AreEqual(200, Integer(Length(LIds)));
  Assert.AreEqual(200, FWF.GetVisibleCardCount);
  for I := 0 to 199 do
  begin
    Assert.AreEqual(Format('c%.3d', [I]), LIds[I]);
    Assert.IsTrue(FWF.FindCard(LIds[I], LCard));
    if (I >= 1) and (I <= 10) then
    begin
      Assert.AreEqual(1, LCard.Depth);
      Assert.AreEqual('c000', LCard.ParentId);
    end
    else
      Assert.AreEqual(0, LCard.Depth);
  end;
  Assert.IsTrue(FWF.FindCard('c000', LCard));
  Assert.IsTrue(LCard.HasChildren);
end;

initialization
  TDUnitX.RegisterTestFixture(TWaterfallWizardTests);

end.
