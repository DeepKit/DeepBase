{ ============================================================================
  DeepBase.VCL.HB.Choice - Modern Token-Driven 0-9 Choice Deck Component

  Version: 2.1 (Delphi 13.1 on Win64)
  Description: THbChoiceDeck - Universal AI Choice Interaction Standard Control:
               - 1-7 Contextual options (Key 1 can be Recommended)
               - 8 Fixed control: Regenerate (Contextual re-generation)
               - 9 Fixed control: Human Override / Free Input (Frame Rejection)
               - 0 Fixed control: Navigate Back (Pure navigation)
                - Decision Cardinality: ecSingle, ecMultiple (L4 §5.5, CSV-003)
               - Frame Rejection Tri-State: eokCandidateReject, eokAlternativeExpression, eokFrameRejection
               - Multi-modal action abstraction: THbChoiceAction & THbChoiceInputSource
               - 4 Layout modes: clmDeck, clmRow, clmNumberedList, clmInline
               - Truthful State Machine: csReady, csChoosing, csRegenerating,
                 csFreeInput, csLoading, csNoReliableCandidates, csDisabled, csError
               - Active Choice Surface arbitration & Text Entry Owns Keyboard rule
               - High-DPI GDI+ vector rendering, WCAG AA contrast
               - Verified 100% backward-compatible with v1.0 & v2.0 callers
  ============================================================================ }

unit DeepBase.VCL.HB.Choice;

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
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Winapi.GDIPAPI,
  Winapi.GDIPOBJ,
  DeepBase.HB.Core,
  DeepBase.EHAI.Types,
  DeepBase.HB.Semantics.Types,
  DeepBase.HB.Choice.Types,
  System.DateUtils,
  DeepBase.HB.Touchpoint.Types,
  DeepBase.HB.Touchpoint.Engine,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.RenderInfra,
  DeepBase.VCL.HB.Controls;

type
  /// <summary>N 方案条预览事件（WP3）：Alt+数字/悬停只预览不落选，回调供宿主预渲染舞台。</summary>
  THbChoiceVariantPreviewEvent = procedure(Sender: TObject; AIndex: Integer;
    const AItem: THbChoiceItem; APreview: Boolean) of object;

  /// <summary>
  /// THbChoiceDeck: Universal AI Choice Interaction Standard Component for VCL.
  /// </summary>
  THbChoiceDeck = class(THbCustomControl)
  private
    FItems: TList<THbChoiceItem>;
    FSelectedIndex: Integer;
    FHoverIndex: Integer;
    FPressedIndex: Integer;
    FItemHeight: Integer;
    FItemSpacing: Integer;
    FLayoutMode: THbChoiceLayoutMode;
    FState: THbChoiceState;
    FFreeInputMode: THbChoiceFreeInputMode;
    FCardinality: TEhaiCardinality;
    FDefaultProfile: TEhaiInvolvementProfile;
    FContextBinding: TEhaiContextBinding;
    FContextTitle: string;
    FStepInfo: string;
    FStatusMessage: string;
    FIsActiveChoiceSurface: Boolean;
    // CIAO N 方案条快捷键（WP2）：Alt+1..6/9 绑定位图；0=未绑定
    FCiaoAltBoundMask: Integer;
    // WP3 N 方案条：Alt 允许在编辑器焦点时消费的开关 + 预览索引（-1=无预览）
    FAllowAltWhenEditorFocused: Boolean;
    FPreviewIndex: Integer;
    FOnVariantPreview: THbChoiceVariantPreviewEvent;
    FValidityGuard: THbValidityGuard;
    FAssumptionsExpanded: Boolean;
    FDefaultFreeInputOverrideKind: TEhaiOverrideKind;

    // Built-in Free Input components
    FInlineEdit: TEdit;
    FBtnSubmit: THbButton;
    FBtnFrameReject: THbButton;
    FBtnCancel: THbButton;

    // Events
    FOnChoice: THbChoiceEvent;
    FOnCustomInput: THbChoiceInputEvent;
    FOnAction: THbChoiceActionEvent;
    FOnFreeInputRequested: THbChoiceFreeInputRequestEvent;
    FOnStateChanged: TNotifyEvent;
    FOnMultiSelect: THbChoiceMultiSelectEvent;

    procedure SetSelectedIndex(Value: Integer);
    procedure SetLayoutMode(Value: THbChoiceLayoutMode);
    procedure SetState(Value: THbChoiceState);
    procedure SetCardinality(Value: TEhaiCardinality);
    procedure SetContextTitle(const Value: string);
    procedure SetStepInfo(const Value: string);
    procedure SetStatusMessage(const Value: string);
    procedure SetIsActiveChoiceSurface(Value: Boolean);

    function ItemIndexAt(X, Y: Integer): Integer;
    function GetItemCount: Integer;
    function GetItem(Index: Integer): THbChoiceItem;
    procedure SetItem(Index: Integer; const Value: THbChoiceItem);

    function GetHeaderHeight: Integer;
    procedure UpdateInlineEditLayout;
    procedure OnInlineEditKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure OnSubmitClick(Sender: TObject);
    procedure OnFrameRejectClick(Sender: TObject);
    procedure OnCancelClick(Sender: TObject);
  protected
    procedure Paint; override;
    procedure PaintDeckLayout(Graphics: TGPGraphics; const Tokens: THbTokens; TopOffset: Integer);
    procedure PaintRowLayout(Graphics: TGPGraphics; const Tokens: THbTokens; TopOffset: Integer);
    procedure PaintNumberedListLayout(Graphics: TGPGraphics; const Tokens: THbTokens; TopOffset: Integer);
    procedure PaintInlineLayout(Graphics: TGPGraphics; const Tokens: THbTokens; TopOffset: Integer);
    procedure PaintVariantStripLayout(Graphics: TGPGraphics; const Tokens: THbTokens; TopOffset: Integer);
    procedure NotifyVariantPreview(AIndex: Integer; APreview: Boolean);
    function FocusedControlIsEditor: Boolean;
    procedure PaintStatusOverlay(Graphics: TGPGraphics; const Tokens: THbTokens; TopOffset: Integer);

    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure CMMouseLeave(var Message: TMessage); message CM_MOUSELEAVE;
    procedure WMKeyDown(var Message: TWMKeyDown); message WM_KEYDOWN;
    procedure WMSetFocus(var Message: TWMSetFocus); message WM_SETFOCUS;
    procedure WMKillFocus(var Message: TWMKillFocus); message WM_KILLFOCUS;
    procedure Resize; override;
    procedure UpdateDpiMetrics(ANewPPI: Integer); override;
    procedure ThemeChanged; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    // Item manipulation
    procedure Clear;
    procedure AddOption(AKey: Integer; const AText: string;
      const ADesc: string = ''; AIsRecommended: Boolean = False;
      APayload: NativeInt = 0; AIsSelected: Boolean = False;
      AOverrideKind: TEhaiOverrideKind = eokNone;
      ASource: TEhaiSource = esHuman;
      const AConsequenceHint: string = '');
    procedure AddStandardControls(AHasRegenerate: Boolean = True;
      AHasInput: Boolean = True; AHasBack: Boolean = True);
    procedure SetOptions(const AOptions: array of string; ARecommendedKey: Integer = 1);
    procedure SetCandidates(const ACandidates: array of THbChoiceItem;
      AAddStandardControls: Boolean = True);

    // Key selection & trigger
    procedure SelectKey(AKey: Integer; ASource: THbChoiceInputSource = cisProgrammatic);
    procedure TriggerAction(AKind: THbChoiceActionKind; AKey: Integer;
      const AText: string; APayload: NativeInt; ASource: THbChoiceInputSource);
    procedure TriggerActionWithOverride(AKind: THbChoiceActionKind; AKey: Integer;
      const AText: string; APayload: NativeInt; ASource: THbChoiceInputSource;
      AOverrideKind: TEhaiOverrideKind; ASemanticSource: TEhaiSource = esHuman;
      AProfile: TEhaiInvolvementProfile = eipJudge);
    procedure TriggerOverrideAction(AOverrideKind: TEhaiOverrideKind;
      const AText: string; APayload: NativeInt; ASource: THbChoiceInputSource);
    procedure TriggerMultiAction(const ASelectedKeys: array of Integer;
      APayload: NativeInt; ASource: THbChoiceInputSource);
    function HandleExternalKey(var Key: Word; Shift: TShiftState): Boolean;
    /// <summary>绑定 Alt+数字快捷键到方案席位（仅 1..6 与 9 可绑）；双绑/非法数字返回 False。</summary>
    function BindCiaoAltShortcut(ADigit: Integer): Boolean;
    /// <summary>当前 Alt 快捷绑定位图（Bit[D] 表示 Alt+D 已绑）。</summary>
    property CiaoAltBoundMask: Integer read FCiaoAltBoundMask;
    procedure SetItemEnabled(AKey: Integer; AEnabled: Boolean);
    function FindItemByKey(AKey: Integer; out AItem: THbChoiceItem): Boolean;
    function IndexOfKey(AKey: Integer): Integer;
    function ItemRect(AIndex: Integer): TRect;

    // Multi-choice operations (L4 §5.5, CSV-003)
    function GetSelectedKeys: TArray<Integer>;
    procedure SetItemChecked(AKey: Integer; AChecked: Boolean);
    procedure ToggleItemChecked(AKey: Integer);
    procedure SubmitMultiChoice(ASource: THbChoiceInputSource = cisProgrammatic);

    // State management
    procedure BeginRegenerate;
    procedure EndRegenerate;
    procedure SetNoReliableCandidates(const AMessage: string = '');
    procedure SetError(const AErrorMessage: string);
    procedure ResetToReady;
    procedure EnterFreeInput(const APrefillText: string = '');
    procedure CancelFreeInput;
    procedure SubmitFreeInput(const AText: string);
    procedure SubmitFreeInputWithKind(const AText: string; AOverrideKind: TEhaiOverrideKind);
    procedure SubmitFrameRejection(const AText: string);
    procedure SimulateFreeInputSubmit(const AText: string; AFrameRejection: Boolean = False);
    procedure ToggleAssumptionsExpanded;
    procedure SetAssumptionsExpanded(AExpanded: Boolean);
    function HasAnyAssumptions: Boolean;

    // IHbTouchpoint overrides
    function GetID: string; override;
    function GetLevel: THbTouchpointLevel; override;
    function GetBeforeState: string; override;
    function GetAction: string; override;
    function GetAfterState: string; override;
    function EmitEvidence: TTouchEvidence; override;
    procedure ExecuteNextAction; override;
    procedure ExecuteFallbackAction; override;

    // Properties
    property Items[Index: Integer]: THbChoiceItem read GetItem write SetItem;
    property ItemCount: Integer read GetItemCount;
    property SelectedIndex: Integer read FSelectedIndex write SetSelectedIndex;
    property SelectedKeys: TArray<Integer> read GetSelectedKeys;
    property ValidityGuard: THbValidityGuard read FValidityGuard write FValidityGuard;
    property AssumptionsExpanded: Boolean read FAssumptionsExpanded write SetAssumptionsExpanded;
    property DefaultFreeInputOverrideKind: TEhaiOverrideKind
      read FDefaultFreeInputOverrideKind write FDefaultFreeInputOverrideKind;
    property FrameRejectButton: THbButton read FBtnFrameReject;
    property SubmitButton: THbButton read FBtnSubmit;
  published
    property Align;
    property Anchors;
    property Enabled;
    property TabStop default True;
    property Visible;
    property LayoutMode: THbChoiceLayoutMode read FLayoutMode write SetLayoutMode default clmDeck;
    property State: THbChoiceState read FState write SetState default csReady;
    property FreeInputMode: THbChoiceFreeInputMode read FFreeInputMode write FFreeInputMode default fimBuiltIn;
    property Cardinality: TEhaiCardinality read FCardinality write SetCardinality default ecSingle;
    property DefaultProfile: TEhaiInvolvementProfile read FDefaultProfile write FDefaultProfile default eipJudge;
    property ContextBinding: TEhaiContextBinding read FContextBinding write FContextBinding;
    property ContextTitle: string read FContextTitle write SetContextTitle;
    property StepInfo: string read FStepInfo write SetStepInfo;
    property StatusMessage: string read FStatusMessage write SetStatusMessage;
    property IsActiveChoiceSurface: Boolean read FIsActiveChoiceSurface write SetIsActiveChoiceSurface default True;
    property ItemHeight: Integer read FItemHeight write FItemHeight default 46;
    property ItemSpacing: Integer read FItemSpacing write FItemSpacing default 8;

    property OnAction: THbChoiceActionEvent read FOnAction write FOnAction;
    property OnChoice: THbChoiceEvent read FOnChoice write FOnChoice;
    property OnCustomInput: THbChoiceInputEvent read FOnCustomInput write FOnCustomInput;
    property OnFreeInputRequested: THbChoiceFreeInputRequestEvent read FOnFreeInputRequested write FOnFreeInputRequested;
    property OnStateChanged: TNotifyEvent read FOnStateChanged write FOnStateChanged;
    property OnMultiSelect: THbChoiceMultiSelectEvent read FOnMultiSelect write FOnMultiSelect;
    /// <summary>WP3：编辑器（外部文本框）持焦时，Alt+数字是否允许本条消费（默认 False，守 Text Entry Owns Keyboard）。
    /// 仅 VariantStrip 布局下生效；本控件自身自由输入态（csFreeInput）永远不消费。</summary>
    property AllowAltWhenEditorFocused: Boolean read FAllowAltWhenEditorFocused write FAllowAltWhenEditorFocused default False;
    /// <summary>WP3：当前预览方案索引（-1=无预览；Alt 悬停/Alt+数字设置，落选或失焦清除）。</summary>
    property PreviewIndex: Integer read FPreviewIndex;
    /// <summary>WP3：预览变化事件（APreview=False 表示预览取消）。</summary>
    property OnVariantPreview: THbChoiceVariantPreviewEvent read FOnVariantPreview write FOnVariantPreview;

    property OnClick;
    property OnEnter;
    property OnExit;
  end;

implementation

function CreateRoundRectPath(const Rect: TGPRectF; Radius: Single): TGPGraphicsPath;
var
  D: Single;
begin
  Result := TGPGraphicsPath.Create;
  D := Radius * 2.0;

  if (D > Rect.Width) or (D > Rect.Height) then
    D := Min(Rect.Width, Rect.Height);

  if D <= 0 then
  begin
    Result.AddRectangle(Rect);
    Exit;
  end;

  Result.AddArc(Rect.X, Rect.Y, D, D, 180, 90);
  Result.AddArc(Rect.X + Rect.Width - D, Rect.Y, D, D, 270, 90);
  Result.AddArc(Rect.X + Rect.Width - D, Rect.Y + Rect.Height - D, D, D, 0, 90);
  Result.AddArc(Rect.X, Rect.Y + Rect.Height - D, D, D, 90, 90);
  Result.CloseFigure;
end;

{ THbChoiceDeck }

constructor THbChoiceDeck.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FItems := TList<THbChoiceItem>.Create;
  FSelectedIndex := -1;
  FHoverIndex := -1;
  FAllowAltWhenEditorFocused := False;
  FPreviewIndex := -1;
  FValidityGuard := Default(THbValidityGuard);
  FAssumptionsExpanded := False;
  FDefaultFreeInputOverrideKind := eokAlternativeExpression;
  FPressedIndex := -1;
  FLayoutMode := clmDeck;
  FState := csReady;
  FFreeInputMode := fimBuiltIn;
  FCardinality := ecSingle;
  FDefaultProfile := eipJudge;
  FillChar(FContextBinding, SizeOf(FContextBinding), 0);
  FContextTitle := '';
  FStepInfo := '';
  FStatusMessage := '';
  FIsActiveChoiceSurface := True;
  FItemHeight := ScalePixels(46);
  FItemSpacing := ScalePixels(8);
  Width := ScalePixels(440);
  Height := ScalePixels(380);
  TabStop := True;
  DoubleBuffered := True;

  // Create built-in inline editor child controls
  FInlineEdit := TEdit.Create(Self);
  FInlineEdit.Parent := Self;
  FInlineEdit.Visible := False;
  FInlineEdit.OnKeyDown := OnInlineEditKeyDown;

  FBtnSubmit := THbButton.Create(Self);
  FBtnSubmit.Parent := Self;
  FBtnSubmit.Caption := '同框改写';
  FBtnSubmit.Kind := bkPrimary;
  FBtnSubmit.Visible := False;
  FBtnSubmit.OnClick := OnSubmitClick;

  FBtnFrameReject := THbButton.Create(Self);
  FBtnFrameReject.Parent := Self;
  FBtnFrameReject.Caption := '推翻前提';
  FBtnFrameReject.Kind := bkDanger;
  FBtnFrameReject.Visible := False;
  FBtnFrameReject.OnClick := OnFrameRejectClick;

  FBtnCancel := THbButton.Create(Self);
  FBtnCancel.Parent := Self;
  FBtnCancel.Caption := '取消';
  FBtnCancel.Kind := bkGhost;
  FBtnCancel.Visible := False;
  FBtnCancel.OnClick := OnCancelClick;
end;

destructor THbChoiceDeck.Destroy;
begin
  FItems.Free;
  inherited Destroy;
end;

procedure THbChoiceDeck.Resize;
begin
  inherited;
  if FState = csFreeInput then
    UpdateInlineEditLayout;
  Invalidate;
end;

procedure THbChoiceDeck.UpdateDpiMetrics(ANewPPI: Integer);
begin
  FItemHeight := Max(36, Round(46.0 * Max(96, ANewPPI) / 96.0));
  FItemSpacing := Max(4, Round(7.0 * Max(96, ANewPPI) / 96.0));
  if FState = csFreeInput then
    UpdateInlineEditLayout;
  inherited UpdateDpiMetrics(ANewPPI);
end;

procedure THbChoiceDeck.ThemeChanged;
var
  Tokens: THbTokens;
begin
  Tokens := GetTokens;
  if Assigned(FInlineEdit) then
  begin
    FInlineEdit.Color := AlphaColorToColor(Tokens.SurfaceAlt);
    FInlineEdit.Font.Color := AlphaColorToColor(Tokens.Ink);
    FInlineEdit.Font.Name := Tokens.FontFamily;
    FInlineEdit.Font.Height := -MulDiv(9, Max(96, GetControlPPI), 72);
  end;
  inherited ThemeChanged;
end;

procedure THbChoiceDeck.Clear;
begin
  FItems.Clear;
  FSelectedIndex := -1;
  FHoverIndex := -1;
  FPressedIndex := -1;
  if FState = csFreeInput then
    CancelFreeInput;
  FState := csReady;
  Invalidate;
end;

function THbChoiceDeck.GetItemCount: Integer;
begin
  Result := FItems.Count;
end;

function THbChoiceDeck.GetItem(Index: Integer): THbChoiceItem;
begin
  Result := FItems[Index];
end;

procedure THbChoiceDeck.SetItem(Index: Integer; const Value: THbChoiceItem);
begin
  FItems[Index] := Value;
  Invalidate;
end;

procedure THbChoiceDeck.SetSelectedIndex(Value: Integer);
begin
  if (Value >= -1) and (Value < FItems.Count) and (FSelectedIndex <> Value) then
  begin
    FSelectedIndex := Value;
    Invalidate;
  end;
end;

procedure THbChoiceDeck.SetLayoutMode(Value: THbChoiceLayoutMode);
begin
  if FLayoutMode <> Value then
  begin
    FLayoutMode := Value;
    Invalidate;
  end;
end;

procedure THbChoiceDeck.SetCardinality(Value: TEhaiCardinality);
begin
  if FCardinality <> Value then
  begin
    FCardinality := Value;
    Invalidate;
  end;
end;

procedure THbChoiceDeck.SetState(Value: THbChoiceState);
begin
  if FState <> Value then
  begin
    FState := Value;
    if FState = csFreeInput then
    begin
      UpdateInlineEditLayout;
      FInlineEdit.Visible := True;
      FBtnSubmit.Visible := True;
      FBtnFrameReject.Visible := True;
      FBtnCancel.Visible := True;
      if FInlineEdit.CanFocus and FInlineEdit.Showing then
      try
        FInlineEdit.SetFocus;
      except
      end;
    end
    else
    begin
      FInlineEdit.Visible := False;
      FBtnSubmit.Visible := False;
      FBtnFrameReject.Visible := False;
      FBtnCancel.Visible := False;
    end;

    if Assigned(FOnStateChanged) then
      FOnStateChanged(Self);
    Invalidate;
  end;
end;

procedure THbChoiceDeck.SetContextTitle(const Value: string);
begin
  if FContextTitle <> Value then
  begin
    FContextTitle := Value;
    FContextBinding.ContextTitle := Value;
    Invalidate;
  end;
end;

procedure THbChoiceDeck.SetStepInfo(const Value: string);
begin
  if FStepInfo <> Value then
  begin
    FStepInfo := Value;
    FContextBinding.StepInfo := Value;
    Invalidate;
  end;
end;

procedure THbChoiceDeck.SetStatusMessage(const Value: string);
begin
  if FStatusMessage <> Value then
  begin
    FStatusMessage := Value;
    Invalidate;
  end;
end;

procedure THbChoiceDeck.SetIsActiveChoiceSurface(Value: Boolean);
begin
  if FIsActiveChoiceSurface <> Value then
  begin
    FIsActiveChoiceSurface := Value;
    Invalidate;
  end;
end;

function THbChoiceDeck.GetHeaderHeight: Integer;
begin
  Result := 0;
  if (FContextTitle <> '') or (FStepInfo <> '') then
    Result := ScalePixels(38);
end;

procedure THbChoiceDeck.AddOption(AKey: Integer; const AText, ADesc: string;
  AIsRecommended: Boolean; APayload: NativeInt; AIsSelected: Boolean;
  AOverrideKind: TEhaiOverrideKind; ASource: TEhaiSource;
  const AConsequenceHint: string);
var
  Item: THbChoiceItem;
begin
  Item := THbChoiceItem.Create(AKey, AText, ADesc, AIsRecommended, True, APayload,
    AIsSelected, AOverrideKind, ASource, AConsequenceHint);
  FItems.Add(Item);
  if (FSelectedIndex = -1) and (FItems.Count = 1) then
    FSelectedIndex := 0;
  Invalidate;
end;

procedure THbChoiceDeck.AddStandardControls(AHasRegenerate, AHasInput, AHasBack: Boolean);
begin
  if AHasRegenerate and (IndexOfKey(8) < 0) then
    AddOption(8, GetDefaultKeyLabel(8), '在当前上下文换一组候选');
  if AHasInput and (IndexOfKey(9) < 0) then
    AddOption(9, GetDefaultKeyLabel(9), '手动输入或打破预设框架');
  if AHasBack and (IndexOfKey(0) < 0) then
    AddOption(0, GetDefaultKeyLabel(0), '返回上一步');
end;

procedure THbChoiceDeck.SetOptions(const AOptions: array of string; ARecommendedKey: Integer);
var
  I, Key: Integer;
begin
  Clear;
  for I := 0 to High(AOptions) do
  begin
    Key := I + 1;
    if Key <= 7 then
      AddOption(Key, AOptions[I], '', Key = ARecommendedKey);
  end;
  AddStandardControls(True, True, True);
end;

procedure THbChoiceDeck.SetCandidates(const ACandidates: array of THbChoiceItem;
  AAddStandardControls: Boolean);
var
  I: Integer;
begin
  Clear;
  for I := 0 to High(ACandidates) do
    FItems.Add(ACandidates[I]);

  if AAddStandardControls then
    AddStandardControls(True, True, True);

  if (FSelectedIndex = -1) and (FItems.Count > 0) then
    FSelectedIndex := 0;
  Invalidate;
end;

function THbChoiceDeck.IndexOfKey(AKey: Integer): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to FItems.Count - 1 do
    if FItems[I].Key = AKey then
      Exit(I);
end;

function THbChoiceDeck.FindItemByKey(AKey: Integer; out AItem: THbChoiceItem): Boolean;
var
  Idx: Integer;
begin
  Idx := IndexOfKey(AKey);
  if Idx >= 0 then
  begin
    AItem := FItems[Idx];
    Result := True;
  end
  else
    Result := False;
end;

procedure THbChoiceDeck.SetItemEnabled(AKey: Integer; AEnabled: Boolean);
var
  Idx: Integer;
  Item: THbChoiceItem;
begin
  Idx := IndexOfKey(AKey);
  if Idx >= 0 then
  begin
    Item := FItems[Idx];
    if Item.Enabled <> AEnabled then
    begin
      Item.Enabled := AEnabled;
      FItems[Idx] := Item;
      Invalidate;
    end;
  end;
end;

function THbChoiceDeck.GetSelectedKeys: TArray<Integer>;
var
  I, Count: Integer;
begin
  Count := 0;
  for I := 0 to FItems.Count - 1 do
    if FItems[I].IsSelected and (FItems[I].Kind = ckOption) then
      Inc(Count);

  SetLength(Result, Count);
  Count := 0;
  for I := 0 to FItems.Count - 1 do
    if FItems[I].IsSelected and (FItems[I].Kind = ckOption) then
    begin
      Result[Count] := FItems[I].Key;
      Inc(Count);
    end;
end;

procedure THbChoiceDeck.SetItemChecked(AKey: Integer; AChecked: Boolean);
var
  Idx: Integer;
  Item: THbChoiceItem;
begin
  Idx := IndexOfKey(AKey);
  if (Idx >= 0) and (FItems[Idx].Kind = ckOption) then
  begin
    Item := FItems[Idx];
    if Item.IsSelected <> AChecked then
    begin
      Item.IsSelected := AChecked;
      FItems[Idx] := Item;
      Invalidate;
      if Assigned(FOnMultiSelect) then
        FOnMultiSelect(Self, GetSelectedKeys);
    end;
  end;
end;

procedure THbChoiceDeck.ToggleItemChecked(AKey: Integer);
var
  Idx: Integer;
begin
  Idx := IndexOfKey(AKey);
  if (Idx >= 0) and (FItems[Idx].Kind = ckOption) then
    SetItemChecked(AKey, not FItems[Idx].IsSelected);
end;

procedure THbChoiceDeck.SubmitMultiChoice(ASource: THbChoiceInputSource);
var
  Keys: TArray<Integer>;
  Action: THbChoiceAction;
begin
  Keys := GetSelectedKeys;
  if Length(Keys) = 0 then
    Exit;

  Action := THbChoiceAction.CreateMulti(Keys, 0, ASource, FDefaultProfile, FContextBinding.ContextId);
  Action.ValidityGuard := FValidityGuard;
  if Assigned(FOnAction) then
    FOnAction(Self, Action);
  if Assigned(FOnMultiSelect) then
    FOnMultiSelect(Self, Keys);
end;

procedure THbChoiceDeck.TriggerAction(AKind: THbChoiceActionKind; AKey: Integer;
  const AText: string; APayload: NativeInt; ASource: THbChoiceInputSource);
begin
  TriggerActionWithOverride(AKind, AKey, AText, APayload, ASource, eokNone, esHuman, FDefaultProfile);
end;

procedure THbChoiceDeck.TriggerActionWithOverride(AKind: THbChoiceActionKind; AKey: Integer;
  const AText: string; APayload: NativeInt; ASource: THbChoiceInputSource;
  AOverrideKind: TEhaiOverrideKind; ASemanticSource: TEhaiSource;
  AProfile: TEhaiInvolvementProfile);
var
  Action: THbChoiceAction;
  Handled: Boolean;
  MatchedItem: THbChoiceItem;
begin
  // External free-input mode: entering Key 9 delegates to host without prematurely firing OnAction
  if (AKey = 9) and (FFreeInputMode = fimExternal) and (AProfile <> eipProvide) then
  begin
    Handled := False;
    if Assigned(FOnFreeInputRequested) then
      FOnFreeInputRequested(Self, Handled);
    if Handled then
      Exit;
  end;

  Action := THbChoiceAction.Create(AKind, AKey, AText, APayload, ASource,
    AOverrideKind, ASemanticSource, AProfile, FContextBinding.ContextId);
  Action.ValidityGuard := FValidityGuard;
  if FindItemByKey(AKey, MatchedItem) then
    Action.ConsequenceHint := MatchedItem.ConsequenceHint;

  // Emit Touchpoint evidence
  if not THbTouchpointEngine.Instance.IsRegistered(GetID) then
    THbTouchpointEngine.Instance.RegisterTouchpoint(GetID, GetLevel, SurfaceId, 'ChoiceCommitted');
  THbTouchpointEngine.Instance.RecordTouchpoint(Self);

  // 1. Dispatch Unified Action Event
  if Assigned(FOnAction) then
    FOnAction(Self, Action);

  // 2. Dispatch Backward-Compatible Events
  if Assigned(FOnChoice) then
    FOnChoice(Self, AKey);

  // 3. Key 9 free-input: OnCustomInput fires on submit text too (eipProvide).
  // EnterFreeInput / OnFreeInputRequested only for the "enter mode" path.
  if AKey = 9 then
  begin
    if Assigned(FOnCustomInput) and (AText <> '') then
      FOnCustomInput(Self, AText);

    if AProfile <> eipProvide then
    begin
      Handled := False;
      if Assigned(FOnFreeInputRequested) then
        FOnFreeInputRequested(Self, Handled);

      if not Handled and (FFreeInputMode = fimBuiltIn) then
        EnterFreeInput;
    end;
  end;
end;

procedure THbChoiceDeck.TriggerOverrideAction(AOverrideKind: TEhaiOverrideKind;
  const AText: string; APayload: NativeInt; ASource: THbChoiceInputSource);
begin
  TriggerActionWithOverride(cakFreeInput, 9, AText, APayload, ASource,
    AOverrideKind, esHuman, eipProvide);
end;

procedure THbChoiceDeck.TriggerMultiAction(const ASelectedKeys: array of Integer;
  APayload: NativeInt; ASource: THbChoiceInputSource);
var
  Action: THbChoiceAction;
  KeysArray: TArray<Integer>;
  I: Integer;
begin
  Action := THbChoiceAction.CreateMulti(ASelectedKeys, APayload, ASource,
    FDefaultProfile, FContextBinding.ContextId);
  Action.ValidityGuard := FValidityGuard;

  if Assigned(FOnAction) then
    FOnAction(Self, Action);

  if Assigned(FOnMultiSelect) then
  begin
    SetLength(KeysArray, Length(ASelectedKeys));
    for I := 0 to High(ASelectedKeys) do
      KeysArray[I] := ASelectedKeys[I];
    FOnMultiSelect(Self, KeysArray);
  end;
end;

procedure THbChoiceDeck.SelectKey(AKey: Integer; ASource: THbChoiceInputSource);
var
  Idx: Integer;
  Item: THbChoiceItem;
begin
  Idx := IndexOfKey(AKey);
  if (Idx >= 0) and FItems[Idx].Enabled then
  begin
    Item := FItems[Idx];
    FSelectedIndex := Idx;

    if (FCardinality = ecMultiple) and (Item.Kind = ckOption) then
    begin
      ToggleItemChecked(AKey);
    end
    else
    begin
      Invalidate;
      TriggerAction(ChoiceKindToActionKind(Item.Kind), Item.Key, Item.Text, Item.Payload, ASource);
    end;
  end;
end;

procedure THbChoiceDeck.BeginRegenerate;
begin
  SetState(csRegenerating);
end;

procedure THbChoiceDeck.EndRegenerate;
begin
  SetState(csReady);
end;

procedure THbChoiceDeck.SetNoReliableCandidates(const AMessage: string);
begin
  if AMessage <> '' then
    FStatusMessage := AMessage
  else
    FStatusMessage := '当前信息还不足以给出可靠候选。';
  SetState(csNoReliableCandidates);
end;

procedure THbChoiceDeck.SetError(const AErrorMessage: string);
begin
  FStatusMessage := AErrorMessage;
  SetState(csError);
end;

procedure THbChoiceDeck.ResetToReady;
begin
  FStatusMessage := '';
  SetState(csReady);
end;

procedure THbChoiceDeck.EnterFreeInput(const APrefillText: string);
begin
  FInlineEdit.Text := APrefillText;
  SetState(csFreeInput);
end;

procedure THbChoiceDeck.CancelFreeInput;
begin
  SetState(csReady);
  if CanFocus and Showing then
  try
    SetFocus;
  except
  end;
end;

procedure THbChoiceDeck.SubmitFreeInputWithKind(const AText: string; AOverrideKind: TEhaiOverrideKind);
var
  Trimmed: string;
begin
  Trimmed := Trim(AText);
  SetState(csReady);
  if CanFocus and Showing then
  try
    SetFocus;
  except
  end;
  if Trimmed <> '' then
    TriggerActionWithOverride(cakFreeInput, 9, Trimmed, 0, cisKeyboard,
      AOverrideKind, esHuman, eipProvide);
end;

procedure THbChoiceDeck.SubmitFreeInput(const AText: string);
begin
  SubmitFreeInputWithKind(AText, eokNone);
end;

procedure THbChoiceDeck.SubmitFrameRejection(const AText: string);
begin
  SubmitFreeInputWithKind(AText, eokFrameRejection);
end;

procedure THbChoiceDeck.SimulateFreeInputSubmit(const AText: string;
  AFrameRejection: Boolean);
begin
  if AFrameRejection then
    SubmitFreeInputWithKind(AText, eokFrameRejection)
  else
    SubmitFreeInputWithKind(AText, FDefaultFreeInputOverrideKind);
end;

procedure THbChoiceDeck.ToggleAssumptionsExpanded;
begin
  SetAssumptionsExpanded(not FAssumptionsExpanded);
end;

procedure THbChoiceDeck.SetAssumptionsExpanded(AExpanded: Boolean);
begin
  if FAssumptionsExpanded <> AExpanded then
  begin
    FAssumptionsExpanded := AExpanded;
    Invalidate;
  end;
end;

function THbChoiceDeck.HasAnyAssumptions: Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to FItems.Count - 1 do
    if FItems[I].HasAssumptions then
      Exit(True);
end;

procedure THbChoiceDeck.UpdateInlineEditLayout;
var
  HdrH, Y, GapPx, SubmitW, RejectW, CancelW, InputW: Integer;
  Tokens: THbTokens;
begin
  Tokens := GetTokens;
  HdrH := GetHeaderHeight;
  Y := HdrH + ScalePixels(6);
  GapPx := ScalePixels(6);
  SubmitW := ScalePixels(76);
  RejectW := ScalePixels(76);
  CancelW := ScalePixels(56);
  InputW := Max(ScalePixels(90), Width - ScalePixels(20) - GapPx * 3 - SubmitW - RejectW - CancelW);

  FInlineEdit.Color := AlphaColorToColor(Tokens.SurfaceAlt);
  FInlineEdit.Font.Color := AlphaColorToColor(Tokens.Ink);
  FInlineEdit.Font.Name := Tokens.FontFamily;
  FInlineEdit.Font.Height := -MulDiv(9, Max(96, GetControlPPI), 72);
  FInlineEdit.SetBounds(ScalePixels(10), Y, InputW, ScalePixels(30));
  FBtnSubmit.SetBounds(FInlineEdit.Left + InputW + GapPx, Y, SubmitW, ScalePixels(30));
  FBtnFrameReject.SetBounds(FBtnSubmit.Left + SubmitW + GapPx, Y, RejectW, ScalePixels(30));
  FBtnCancel.SetBounds(FBtnFrameReject.Left + RejectW + GapPx, Y, CancelW, ScalePixels(30));
end;

procedure THbChoiceDeck.OnInlineEditKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_ESCAPE then
  begin
    Key := 0;
    CancelFreeInput;
  end
  else if Key = VK_RETURN then
  begin
    Key := 0;
    SubmitFreeInputWithKind(FInlineEdit.Text, FDefaultFreeInputOverrideKind);
  end;
end;

procedure THbChoiceDeck.OnSubmitClick(Sender: TObject);
begin
  SubmitFreeInputWithKind(FInlineEdit.Text, FDefaultFreeInputOverrideKind);
end;

procedure THbChoiceDeck.OnFrameRejectClick(Sender: TObject);
begin
  SubmitFreeInputWithKind(FInlineEdit.Text, eokFrameRejection);
end;

procedure THbChoiceDeck.OnCancelClick(Sender: TObject);
begin
  CancelFreeInput;
end;

function THbChoiceDeck.ItemRect(AIndex: Integer): TRect;
var
  HdrH, Y, X, ItemW, Col, Row, ColCount, RowH: Integer;
begin
  if (AIndex < 0) or (AIndex >= FItems.Count) then
    Exit(Rect(0, 0, 0, 0));

  HdrH := GetHeaderHeight;
  // Reserve dedicated vertical slot for inline edit bar so it never obscures option #1
  if FState = csFreeInput then
    Inc(HdrH, ScalePixels(40));

  case FLayoutMode of
    clmDeck:
    begin
      var AccY := HdrH + ScalePixels(6);
      var J, RowHDeck: Integer;
      for J := 0 to AIndex do
      begin
        RowHDeck := FItemHeight;
        if (FItems[J].Description <> '') or FItems[J].HasAssumptions then
          RowHDeck := Max(FItemHeight, ScalePixels(52));
        if FAssumptionsExpanded and FItems[J].HasAssumptions then
          RowHDeck := Max(RowHDeck, ScalePixels(64));
        if J = AIndex then
          Exit(Rect(ScalePixels(8), AccY, Width - ScalePixels(8), AccY + RowHDeck));
        Inc(AccY, RowHDeck + FItemSpacing);
      end;
      Result := Rect(0, 0, 0, 0);
    end;

    clmRow, clmVariantStrip:
    begin
      ColCount := Max(1, (Width - ScalePixels(16)) div ScalePixels(96));
      Col := AIndex mod ColCount;
      Row := AIndex div ColCount;
      ItemW := (Width - ScalePixels(16) - (ColCount - 1) * FItemSpacing) div ColCount;
      RowH := ScalePixels(38);
      if FAssumptionsExpanded and HasAnyAssumptions then
        RowH := ScalePixels(50);
      X := ScalePixels(8) + Col * (ItemW + FItemSpacing);
      Y := HdrH + ScalePixels(6) + Row * (RowH + FItemSpacing);
      Result := Rect(X, Y, X + ItemW, Y + RowH);
    end;

    clmNumberedList:
    begin
      RowH := ScalePixels(32);
      if FAssumptionsExpanded and HasAnyAssumptions then
        RowH := ScalePixels(48);
      Y := HdrH + ScalePixels(4) + AIndex * (RowH + ScalePixels(4));
      Result := Rect(ScalePixels(6), Y, Width - ScalePixels(6), Y + RowH);
    end;

    clmInline:
    begin
      ItemW := ScalePixels(80);
      X := ScalePixels(6) + AIndex * (ItemW + ScalePixels(6));
      Y := HdrH + ScalePixels(4);
      Result := Rect(X, Y, X + ItemW, Y + ScalePixels(30));
    end;
  else
    Result := Rect(0, 0, 0, 0);
  end;
end;

function THbChoiceDeck.ItemIndexAt(X, Y: Integer): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to FItems.Count - 1 do
    if PtInRect(ItemRect(I), Point(X, Y)) then
      Exit(I);
end;

procedure THbChoiceDeck.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Idx: Integer;
begin
  inherited;
  if CanFocus and Showing then
  try
    SetFocus;
  except
  end;

  if Button = mbLeft then
  begin
    Idx := ItemIndexAt(X, Y);
    if (Idx >= 0) and FItems[Idx].Enabled then
    begin
      FPressedIndex := Idx;
      FSelectedIndex := Idx;
      Invalidate;
    end;
  end;
end;

procedure THbChoiceDeck.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  Idx: Integer;
begin
  inherited;
  Idx := ItemIndexAt(X, Y);
  if FHoverIndex <> Idx then
  begin
    FHoverIndex := Idx;
    Invalidate;
  end;
  // WP3 VariantStrip：悬停预览（仅预览不动落选）；移出清除
  if FLayoutMode = clmVariantStrip then
  begin
    if (Idx >= 0) and (Idx < FItems.Count) and FItems[Idx].Enabled then
      NotifyVariantPreview(Idx, True)
    else if FPreviewIndex >= 0 then
      NotifyVariantPreview(FPreviewIndex, False);
  end;
end;

procedure THbChoiceDeck.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Idx: Integer;
  Item: THbChoiceItem;
begin
  inherited;
  if Button = mbLeft then
  begin
    Idx := ItemIndexAt(X, Y);
    if (FPressedIndex >= 0) and (FPressedIndex = Idx) and FItems[Idx].Enabled then
    begin
      Item := FItems[Idx];
      FPressedIndex := -1;

      if (FCardinality = ecMultiple) and (Item.Kind = ckOption) then
      begin
        ToggleItemChecked(Item.Key);
      end
      else
      begin
        Invalidate;
        TriggerAction(ChoiceKindToActionKind(Item.Kind), Item.Key, Item.Text, Item.Payload, cisMouse);
      end;
    end
    else
    begin
      FPressedIndex := -1;
      Invalidate;
    end;
  end;
end;

procedure THbChoiceDeck.CMMouseLeave(var Message: TMessage);
begin
  inherited;
  if FHoverIndex <> -1 then
  begin
    FHoverIndex := -1;
    FPressedIndex := -1;
    Invalidate;
  end;
end;

procedure THbChoiceDeck.WMSetFocus(var Message: TWMSetFocus);
begin
  inherited;
  Invalidate;
end;

procedure THbChoiceDeck.WMKillFocus(var Message: TWMKillFocus);
begin
  inherited;
  if FPreviewIndex >= 0 then
    NotifyVariantPreview(FPreviewIndex, False);
  Invalidate;
end;

procedure THbChoiceDeck.WMKeyDown(var Message: TWMKeyDown);
var
  DigitKey: Integer;
  InputSrc: THbChoiceInputSource;
  Idx: Integer;
  Item: THbChoiceItem;
begin
  // Rule: Text Entry Owns Keyboard (suspend choice shortcuts if free text entry active)
  if FState = csFreeInput then
  begin
    inherited;
    Exit;
  end;

  // Active Choice Surface Check
  if not FIsActiveChoiceSurface then
  begin
    inherited;
    Exit;
  end;

  DigitKey := -1;
  InputSrc := cisKeyboard;

  // 1. Direct Number Key Mappings (0..9) on Main Keyboard
  case Message.CharCode of
    Ord('0'): DigitKey := 0;
    Ord('1'): DigitKey := 1;
    Ord('2'): DigitKey := 2;
    Ord('3'): DigitKey := 3;
    Ord('4'): DigitKey := 4;
    Ord('5'): DigitKey := 5;
    Ord('6'): DigitKey := 6;
    Ord('7'): DigitKey := 7;
    Ord('8'): DigitKey := 8;
    Ord('9'): DigitKey := 9;

    // 2. NumPad Mappings (When NumLock is active, equivalent to 0..9)
    VK_NUMPAD0: begin DigitKey := 0; InputSrc := cisNumPad; end;
    VK_NUMPAD1: begin DigitKey := 1; InputSrc := cisNumPad; end;
    VK_NUMPAD2: begin DigitKey := 2; InputSrc := cisNumPad; end;
    VK_NUMPAD3: begin DigitKey := 3; InputSrc := cisNumPad; end;
    VK_NUMPAD4: begin DigitKey := 4; InputSrc := cisNumPad; end;
    VK_NUMPAD5: begin DigitKey := 5; InputSrc := cisNumPad; end;
    VK_NUMPAD6: begin DigitKey := 6; InputSrc := cisNumPad; end;
    VK_NUMPAD7: begin DigitKey := 7; InputSrc := cisNumPad; end;
    VK_NUMPAD8: begin DigitKey := 8; InputSrc := cisNumPad; end;
    VK_NUMPAD9: begin DigitKey := 9; InputSrc := cisNumPad; end;

    VK_UP, VK_LEFT:
    begin
      if FSelectedIndex > 0 then
        SelectedIndex := FSelectedIndex - 1
      else if (FSelectedIndex = -1) and (FItems.Count > 0) then
        SelectedIndex := 0;
      Exit;
    end;

    VK_DOWN, VK_RIGHT:
    begin
      if FSelectedIndex < FItems.Count - 1 then
        SelectedIndex := FSelectedIndex + 1
      else if (FSelectedIndex = -1) and (FItems.Count > 0) then
        SelectedIndex := 0;
      Exit;
    end;

    VK_SPACE:
    begin
      if (FSelectedIndex >= 0) and (FSelectedIndex < FItems.Count) and FItems[FSelectedIndex].Enabled then
        DigitKey := FItems[FSelectedIndex].Key;
    end;

    VK_RETURN:
    begin
      if FCardinality = ecMultiple then
      begin
        if Length(GetSelectedKeys) > 0 then
        begin
          SubmitMultiChoice(cisKeyboard);
          Exit;
        end
        else if (FSelectedIndex >= 0) and (FSelectedIndex < FItems.Count) and FItems[FSelectedIndex].Enabled then
          DigitKey := FItems[FSelectedIndex].Key;
      end
      else
      begin
        if (FSelectedIndex >= 0) and (FSelectedIndex < FItems.Count) and FItems[FSelectedIndex].Enabled then
          DigitKey := FItems[FSelectedIndex].Key;
      end;
    end;
  end;

  if DigitKey >= 0 then
  begin
    Idx := IndexOfKey(DigitKey);
    // WP3：本控件持焦时 Alt+数字在 VariantStrip 下为预览（Win32 Alt 需 GetKeyState 判读）
    if (FLayoutMode = clmVariantStrip) and (GetKeyState(VK_MENU) < 0) then
    begin
      if (Idx >= 0) and FItems[Idx].Enabled then
        NotifyVariantPreview(Idx, True);
      Exit;
    end;
    // 非 VariantStrip 时 Alt+数字不得落选（Alt 为修饰语义，裸数字落选分支只认无 Alt）
    if GetKeyState(VK_MENU) < 0 then
      Exit;
    if FPreviewIndex >= 0 then
      NotifyVariantPreview(FPreviewIndex, False);
    if (Idx >= 0) and FItems[Idx].Enabled then
    begin
      Item := FItems[Idx];
      FSelectedIndex := Idx;

      if (FCardinality = ecMultiple) and (Item.Kind = ckOption) then
      begin
        ToggleItemChecked(DigitKey);
      end
      else
      begin
        Invalidate;
        TriggerAction(ChoiceKindToActionKind(Item.Kind), Item.Key, Item.Text, Item.Payload, InputSrc);
      end;
    end;
  end
  else
    inherited;
end;

function THbChoiceDeck.FocusedControlIsEditor: Boolean;
var
  Fc: TWinControl;
begin
  // 屏幕焦点落在外部编辑控件（TEdit/TMemo/THb* 编辑系）且非本控件时视为「编辑器持焦」。
  // 判定口径：Screen.ActiveControl 非 nil、非 Self、且其类为编辑类或拥有文本输入焦点（TCustomEdit 后代）。
  Fc := Screen.ActiveControl;
  if (Fc = nil) or (Fc = Self) or (Fc = FInlineEdit) then Exit(False);
  Result := (Fc is TCustomEdit) or (Fc.ClassName = 'THbEdit') or
            (Fc.ClassName = 'THbMemo') or (Fc.ClassName = 'THbRichEdit');
end;

procedure THbChoiceDeck.NotifyVariantPreview(AIndex: Integer; APreview: Boolean);
var
  Prev: Integer;
  Idx: Integer;
begin
  if APreview then
  begin
    if FPreviewIndex = AIndex then Exit;
    Prev := FPreviewIndex;
    FPreviewIndex := AIndex;
    if (Prev >= 0) and (Prev < FItems.Count) and Assigned(FOnVariantPreview) then
      FOnVariantPreview(Self, Prev, FItems[Prev], False);
    if (AIndex >= 0) and (AIndex < FItems.Count) and Assigned(FOnVariantPreview) then
      FOnVariantPreview(Self, AIndex, FItems[AIndex], True);
  end
  else
  begin
    Idx := FPreviewIndex;
    FPreviewIndex := -1;
    if (Idx >= 0) and (Idx < FItems.Count) and Assigned(FOnVariantPreview) then
      FOnVariantPreview(Self, Idx, FItems[Idx], False);
  end;
  Invalidate;
end;

procedure THbChoiceDeck.PaintVariantStripLayout(Graphics: TGPGraphics; const Tokens: THbTokens; TopOffset: Integer);
var
  SavedHover: Integer;
begin
  // N 方案条复用 Row 几何；预览态以 Hover 高亮呈现（预览≠落选，FSelectedIndex 不动）
  SavedHover := FHoverIndex;
  try
    if FPreviewIndex >= 0 then FHoverIndex := FPreviewIndex;
    PaintRowLayout(Graphics, Tokens, TopOffset);
  finally
    FHoverIndex := SavedHover;
  end;
end;

function THbChoiceDeck.BindCiaoAltShortcut(ADigit: Integer): Boolean;
begin
  Result := CanBindAltDigit(FCiaoAltBoundMask, ADigit);
  if Result then
    FCiaoAltBoundMask := BindAltDigit(FCiaoAltBoundMask, ADigit);
end;

function THbChoiceDeck.HandleExternalKey(var Key: Word; Shift: TShiftState): Boolean;
var
  Msg: TWMKeyDown;
  DigitKey: Integer;
  Item: THbChoiceItem;
  CanHandle: Boolean;
begin
  Result := False;
  if (not Visible) or (not Enabled) or (not FIsActiveChoiceSurface) then
    Exit;
  if FState in [THbChoiceState.csFreeInput, THbChoiceState.csLoading, THbChoiceState.csRegenerating, THbChoiceState.csDisabled] then
    Exit;
  // WP3 编辑器焦点门：外部编辑器持焦时，仅当 AllowAltWhenEditorFocused 且 VariantStrip 才接管 Alt+数字；
  // 否则不消费（守 Text Entry Owns Keyboard；本控件自身 csFreeInput 已在上行拦截）。
  // 宿主未把 Alt 路由到本控件（如聚焦在编辑器上、未经 HandleExternalKey 调用）时本门自然不触发，行为等同默认。
  // 非编辑器焦点门径（含控件自持焦）不拦截：宿主主动转发 Alt+数字时按默认选择语义处理，
  // AllowAltWhenEditorFocused 只 gate 编辑器持焦这一条径，避免 clmDeck 路由被误吞。
  if ssAlt in Shift then
  begin
    if (FocusedControlIsEditor) and (not FAllowAltWhenEditorFocused) then Exit;
    if (FocusedControlIsEditor) and (FLayoutMode <> clmVariantStrip) then Exit;
    DigitKey := -1;
    if ResolveCiaoShortcut(Key, True, FCiaoAltBoundMask, DigitKey) =
      THbCiaoShortcutVerdict.csvBound then
    begin
      if FindItemByKey(DigitKey, Item) and Item.Enabled then
      begin
        // WP3 N 方案条（037 WP3 语义）：Alt+数字 = 预览（不落选、不触发 OnAction）；
        // 裸数字仍走 WMKeyDown 落选路径（默认行为不变，归宿主 WMKeyDown/裸数字分支）。
        if FLayoutMode = clmVariantStrip then
        begin
          NotifyVariantPreview(IndexOfKey(DigitKey), True);
          Key := 0;
          Result := True;
        end
        else
        begin
          FillChar(Msg, SizeOf(Msg), 0);
          Msg.Msg := WM_KEYDOWN;
          Msg.CharCode := Key;
          Msg.KeyData := 1;
          WMKeyDown(Msg);
          Key := 0;
          Result := True;
        end;
      end;
    end;
    Exit;
  end;
  if Shift <> [] then
    Exit;
  // Avoid double-dispatch when this control already holds Win32 keyboard focus
  if Focused then
    Exit;

  CanHandle := False;
  DigitKey := -1;
  if (Key >= Ord('0')) and (Key <= Ord('9')) then
    DigitKey := Key - Ord('0')
  else if (Key >= VK_NUMPAD0) and (Key <= VK_NUMPAD9) then
    DigitKey := Key - VK_NUMPAD0;

  if DigitKey >= 0 then
    CanHandle := FindItemByKey(DigitKey, Item) and Item.Enabled
  else if Key = VK_SPACE then
    CanHandle := (FSelectedIndex >= 0) and (FSelectedIndex < FItems.Count) and FItems[FSelectedIndex].Enabled
  else if Key = VK_RETURN then
    CanHandle := ((FCardinality = ecMultiple) and (Length(GetSelectedKeys) > 0))
      or ((FSelectedIndex >= 0) and (FSelectedIndex < FItems.Count) and FItems[FSelectedIndex].Enabled);

  if not CanHandle then
    Exit;

  FillChar(Msg, SizeOf(Msg), 0);
  Msg.Msg := WM_KEYDOWN;
  Msg.CharCode := Key;
  Msg.KeyData := 1;
  WMKeyDown(Msg);
  Key := 0;
  Result := True;
end;

procedure THbChoiceDeck.Paint;
var
  Graphics: TGPGraphics;
  Tokens: THbTokens;
  HdrH: Integer;
  FontFam: TGPFontFamily;
  TitleFont, StepFont: TGPFont;
  FormatLeft, FormatRight: TGPStringFormat;
  TitleR, StepR: TGPRectF;
begin
  Tokens := GetTokens;
  Graphics := TGPGraphics.Create(Canvas.Handle);
  try
    Graphics.SetSmoothingMode(SmoothingModeAntiAlias);
    Graphics.SetTextRenderingHint(TextRenderingHintClearTypeGridFit);

    EraseBackground(Graphics);

    HdrH := GetHeaderHeight;

    // 1. Draw Context Title & Step Header if present
    if HdrH > 0 then
    begin
      FontFam := TGPFontFamily.Create(PWideChar(Tokens.FontFamily));
      try
        TitleFont := TGPFont.Create(FontFam, ScaleDIP(Tokens.SizeM), FontStyleBold, UnitPixel);
        StepFont := TGPFont.Create(FontFam, ScaleDIP(Tokens.SizeXS), FontStyleRegular, UnitPixel);
        FormatLeft := TGPStringFormat.Create;
        FormatLeft.SetAlignment(StringAlignmentNear);
        FormatLeft.SetLineAlignment(StringAlignmentCenter);
        FormatLeft.SetFormatFlags(StringFormatFlagsNoWrap);

        FormatRight := TGPStringFormat.Create;
        FormatRight.SetAlignment(StringAlignmentFar);
        FormatRight.SetLineAlignment(StringAlignmentCenter);
        try
          if FContextTitle <> '' then
          begin
            TitleR := MakeRect(ScaleDIP(8), ScaleDIP(4), Single(Width) - ScaleDIP(80), ScaleDIP(28));
            Graphics.DrawString(PWideChar(FContextTitle), Length(FContextTitle), TitleFont, TitleR, FormatLeft,
              THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Ink)));
          end;

          if FStepInfo <> '' then
          begin
            StepR := MakeRect(Single(Width) - ScaleDIP(80), ScaleDIP(4), ScaleDIP(72), ScaleDIP(28));
            Graphics.DrawString(PWideChar(FStepInfo), Length(FStepInfo), StepFont, StepR, FormatRight,
              THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.InkMuted)));
          end;
        finally
          FormatLeft.Free;
          FormatRight.Free;
          TitleFont.Free;
          StepFont.Free;
        end;
      finally
        FontFam.Free;
      end;
    end;

    // 2. Draw Items based on Layout Mode
    case FLayoutMode of
      clmDeck:         PaintDeckLayout(Graphics, Tokens, HdrH);
      clmRow:          PaintRowLayout(Graphics, Tokens, HdrH);
      clmNumberedList: PaintNumberedListLayout(Graphics, Tokens, HdrH);
      clmInline:       PaintInlineLayout(Graphics, Tokens, HdrH);
      clmVariantStrip: PaintVariantStripLayout(Graphics, Tokens, HdrH);
    end;

    // 3. Draw State Overlay (Regenerating / NoReliableCandidates / Error)
    if FState in [csRegenerating, csNoReliableCandidates, csError, csLoading] then
      PaintStatusOverlay(Graphics, Tokens, HdrH);

  finally
    Graphics.Free;
  end;
end;

procedure THbChoiceDeck.PaintDeckLayout(Graphics: TGPGraphics; const Tokens: THbTokens; TopOffset: Integer);
var
  I: Integer;
  Item: THbChoiceItem;
  R: TRect;
  ItemBox, BadgeBox, RecBadgeBox: TGPRectF;
  ItemPath, BadgePath, RecBadgePath: TGPGraphicsPath;
  BorderPen: TGPPen;
  FontFam: TGPFontFamily;
  MainFont, KeyFont, DescFont, BadgeFont: TGPFont;
  FormatLeft, FormatCenter: TGPStringFormat;
  KeyStr, RecStr: string;
  AccentColor, BorderColor, FillColor: TAlphaColor;
  IsItemHover, IsItemPressed, IsItemFocused: Boolean;
  Rad, DimAlphaFactor: Single;
begin
  FontFam := TGPFontFamily.Create(PWideChar(Tokens.FontFamily));
  try
    MainFont := TGPFont.Create(FontFam, ScaleDIP(Tokens.SizeS), FontStyleRegular, UnitPixel);
    KeyFont := TGPFont.Create(FontFam, ScaleDIP(Tokens.SizeS), FontStyleBold, UnitPixel);
    DescFont := TGPFont.Create(FontFam, ScaleDIP(Tokens.SizeXS * 0.92), FontStyleRegular, UnitPixel);
    BadgeFont := TGPFont.Create(FontFam, ScaleDIP(Tokens.SizeXS * 0.9), FontStyleBold, UnitPixel);
    FormatLeft := TGPStringFormat.Create;
    FormatLeft.SetAlignment(StringAlignmentNear);
    FormatLeft.SetLineAlignment(StringAlignmentCenter);
    FormatLeft.SetFormatFlags(StringFormatFlagsNoWrap);
    FormatLeft.SetTrimming(StringTrimmingEllipsisCharacter);

    FormatCenter := TGPStringFormat.Create;
    FormatCenter.SetAlignment(StringAlignmentCenter);
    FormatCenter.SetLineAlignment(StringAlignmentCenter);
    try
      Rad := ScaleDIP(Tokens.RadiusM);
      DimAlphaFactor := 1.0;
      if FState = csRegenerating then
        DimAlphaFactor := 0.45;

      for I := 0 to FItems.Count - 1 do
      begin
        Item := FItems[I];
        R := ItemRect(I);
        ItemBox := MakeRect(Single(R.Left), Single(R.Top), Single(R.Width), Single(R.Height));

        IsItemHover := (FHoverIndex = I) and (FState = csReady);
        IsItemPressed := (FPressedIndex = I) and (FState = csReady);
        IsItemFocused := (FSelectedIndex = I) and Focused and FIsActiveChoiceSurface;

        // Resolve Accent
        case Item.Kind of
          ckOption:
          begin
            AccentColor := Tokens.ChoiceOption;
            BorderColor := Tokens.Border;
            if Item.IsRecommended then
              BorderColor := Tokens.ChoiceRecommended;
            if Item.IsSelected then
              BorderColor := Tokens.Primary;
          end;
          ckRegenerate:
          begin
            AccentColor := Tokens.ChoiceRegenerate;
            BorderColor := Tokens.ChoiceRegenerate;
          end;
          ckInput:
          begin
            AccentColor := Tokens.ChoiceInput;
            BorderColor := Tokens.ChoiceInput;
          end;
          ckBack:
          begin
            AccentColor := Tokens.ChoiceBack;
            BorderColor := Tokens.ChoiceBack;
          end;
        else
          AccentColor := Tokens.ChoiceOption;
          BorderColor := Tokens.Border;
        end;

        // Fill color calculation
        if not Item.Enabled then
        begin
          FillColor := ColorToARGB(Tokens.Sunken, Round(160 * DimAlphaFactor));
          BorderColor := ColorToARGB(Tokens.Border, Round(100 * DimAlphaFactor));
        end
        else if IsItemPressed then
          FillColor := ColorToARGB(AccentColor, Round(60 * DimAlphaFactor))
        else if IsItemHover then
          FillColor := ColorToARGB(AccentColor, Round(35 * DimAlphaFactor))
        else if Item.IsSelected and (Item.Kind = ckOption) then
          FillColor := ColorToARGB(AccentColor, Round(25 * DimAlphaFactor))
        else
          FillColor := ColorToARGB(Tokens.Surface, Round(255 * DimAlphaFactor));

        // Draw Container Card
        ItemPath := CreateRoundRectPath(ItemBox, Rad);
        try
          Graphics.FillPath(THbGdiPlusScratchpad.SolidBrush(FillColor), ItemPath);

          if IsItemFocused then
            BorderPen := TGPPen.Create(ColorToARGB(Tokens.FocusRing), 2.0)
          else if Item.IsSelected and (Item.Kind = ckOption) then
            BorderPen := TGPPen.Create(ColorToARGB(Tokens.Primary, Round(220 * DimAlphaFactor)), 2.0)
          else
            BorderPen := TGPPen.Create(ColorToARGB(BorderColor, Round(180 * DimAlphaFactor)), 1.0);

          try
            Graphics.DrawPath(BorderPen, ItemPath);
          finally
            BorderPen.Free;
          end;
        finally
          ItemPath.Free;
        end;

        // Key Badge [1..7, 8, 9, 0] or Checkbox badge in multi-choice
        var BadgeBgEffective := BlendAlphaColor(Tokens.Surface, AccentColor, 35.0 / 255.0);
        var BadgeTextColor := HbEnsureContrastColor(AccentColor, BadgeBgEffective, Tokens.Ink, 4.5);

        BadgeBox := MakeRect(ItemBox.X + ScaleDIP(8),
                             ItemBox.Y + (ItemBox.Height - ScaleDIP(26)) * 0.5,
                             ScaleDIP(28), ScaleDIP(26));
        BadgePath := CreateRoundRectPath(BadgeBox, ScaleDIP(Tokens.RadiusS));
        try
          if (FCardinality = ecMultiple) and (Item.Kind = ckOption) and Item.IsSelected then
          begin
            Graphics.FillPath(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(AccentColor, Round(220 * DimAlphaFactor))), BadgePath);
            KeyStr := '✓ ' + IntToStr(Item.Key);
            Graphics.DrawString(PWideChar(KeyStr), Length(KeyStr), KeyFont, BadgeBox, FormatCenter,
              THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Surface, Round(255 * DimAlphaFactor))));
          end
          else
          begin
            Graphics.FillPath(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(AccentColor, Round(35 * DimAlphaFactor))), BadgePath);
            BorderPen := TGPPen.Create(ColorToARGB(BorderColor, Round(160 * DimAlphaFactor)), 1.0);
            try Graphics.DrawPath(BorderPen, BadgePath); finally BorderPen.Free; end;
            KeyStr := IntToStr(Item.Key);
            Graphics.DrawString(PWideChar(KeyStr), Length(KeyStr), KeyFont, BadgeBox, FormatCenter,
              THbGdiPlusScratchpad.SolidBrush(ColorToARGB(BadgeTextColor, Round(255 * DimAlphaFactor))));
          end;
        finally
          BadgePath.Free;
        end;

        // Text & Description (clean vertical proportions for crisp readability at any DPI)
        var TextLeft := ItemBox.X + ScaleDIP(46);
        var TextRight := ItemBox.Width - ScaleDIP(56);
        if Item.IsRecommended then
          TextRight := TextRight - ScaleDIP(58);
        if Item.ContentKind <> hckUnspecified then
          TextRight := TextRight - ScaleDIP(58);
        if TextRight < ScaleDIP(60) then
          TextRight := ScaleDIP(60);

        var SubText := Item.FormatDisplaySubText;
        if Item.HasAssumptions then
        begin
          var AssumptionNote: string;
          if FAssumptionsExpanded then
            AssumptionNote := '前提: ' + Item.FormatAssumptionsSummary
          else
            AssumptionNote := Format('前提(%d)', [Length(Item.Assumptions)]);
          if SubText <> '' then
            SubText := SubText + ' · ' + AssumptionNote
          else
            SubText := AssumptionNote;
        end;
        var TextRect := MakeRect(TextLeft, ItemBox.Y + ScaleDIP(4), TextRight, ItemBox.Height - ScaleDIP(8));
        if SubText <> '' then
        begin
          var PadTop := ScaleDIP(5.0);
          var PadGap := ScaleDIP(3.0);
          var InnerH := Max(ScaleDIP(26.0), ItemBox.Height - PadTop * 2.0);
          var TitleH := (InnerH - PadGap) * 0.50;
          var DescH := InnerH - PadGap - TitleH;
          var TitleR := MakeRect(TextLeft, ItemBox.Y + PadTop, TextRight, TitleH);
          var DescR := MakeRect(TextLeft, ItemBox.Y + PadTop + TitleH + PadGap, TextRight, DescH);

          Graphics.DrawString(PWideChar(Item.Text), Length(Item.Text), MainFont, TitleR, FormatLeft,
            THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Ink, Round(255 * DimAlphaFactor))));
          Graphics.DrawString(PWideChar(SubText), Length(SubText), DescFont, DescR, FormatLeft,
            THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.InkMuted, Round(255 * DimAlphaFactor))));
        end
        else
          Graphics.DrawString(PWideChar(Item.Text), Length(Item.Text), MainFont, TextRect, FormatLeft,
            THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Ink, Round(255 * DimAlphaFactor))));

        // ContentKind Badge
        if Item.ContentKind <> hckUnspecified then
        begin
          var KindRightOffset := ScaleDIP(54);
          if Item.IsRecommended then
            KindRightOffset := KindRightOffset + ScaleDIP(54);
          var KindBox := MakeRect(ItemBox.X + ItemBox.Width - KindRightOffset,
            ItemBox.Y + (ItemBox.Height - ScaleDIP(20)) * 0.5,
            ScaleDIP(48), ScaleDIP(20));
          var KindPath := CreateRoundRectPath(KindBox, ScaleDIP(Tokens.RadiusS));
          try
            Graphics.FillPath(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Primary, Round(24 * DimAlphaFactor))), KindPath);
            BorderPen := TGPPen.Create(ColorToARGB(Tokens.Primary, Round(120 * DimAlphaFactor)), 1.0);
            try
              Graphics.DrawPath(BorderPen, KindPath);
            finally
              BorderPen.Free;
            end;
            var KindStr := HbContentKindToLabel(Item.ContentKind);
            Graphics.DrawString(PWideChar(KindStr), Length(KindStr), BadgeFont, KindBox, FormatCenter,
              THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Ink, Round(255 * DimAlphaFactor))));
          finally
            KindPath.Free;
          end;
        end;

        // Recommended Badge
        if Item.IsRecommended then
        begin
          RecBadgeBox := MakeRect(ItemBox.X + ItemBox.Width - ScaleDIP(54),
                                  ItemBox.Y + (ItemBox.Height - ScaleDIP(20)) * 0.5,
                                  ScaleDIP(46), ScaleDIP(20));
          RecBadgePath := CreateRoundRectPath(RecBadgeBox, ScaleDIP(Tokens.RadiusS));
          try
            Graphics.FillPath(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.ChoiceRecommended, Round(30 * DimAlphaFactor))), RecBadgePath);

            BorderPen := TGPPen.Create(ColorToARGB(Tokens.ChoiceRecommended, Round(160 * DimAlphaFactor)), 1.0);
            try
              Graphics.DrawPath(BorderPen, RecBadgePath);
            finally
              BorderPen.Free;
            end;

            RecStr := '推荐';
            var RecBgEffective := BlendAlphaColor(Tokens.Surface, Tokens.ChoiceRecommended, 30.0 / 255.0);
            var RecTextColor := HbEnsureContrastColor(Tokens.ChoiceRecommended, RecBgEffective, Tokens.Ink, 4.5);
            Graphics.DrawString(PWideChar(RecStr), Length(RecStr), BadgeFont, RecBadgeBox, FormatCenter,
              THbGdiPlusScratchpad.SolidBrush(ColorToARGB(RecTextColor, Round(255 * DimAlphaFactor))));
          finally
            RecBadgePath.Free;
          end;
        end;
      end;
    finally
      FormatLeft.Free;
      FormatCenter.Free;
      MainFont.Free;
      KeyFont.Free;
      DescFont.Free;
      BadgeFont.Free;
    end;
  finally
    FontFam.Free;
  end;
end;

procedure THbChoiceDeck.PaintRowLayout(Graphics: TGPGraphics; const Tokens: THbTokens; TopOffset: Integer);
var
  I: Integer;
  Item: THbChoiceItem;
  R: TRect;
  ItemBox: TGPRectF;
  ItemPath: TGPGraphicsPath;
  BorderPen: TGPPen;
  FontFam: TGPFontFamily;
  MainFont: TGPFont;
  FormatCenter: TGPStringFormat;
  LabelStr: string;
  AccentColor, BorderColor, FillColor: TAlphaColor;
  IsItemHover, IsItemFocused: Boolean;
begin
  FontFam := TGPFontFamily.Create(PWideChar(Tokens.FontFamily));
  try
    MainFont := TGPFont.Create(FontFam, ScaleDIP(Tokens.SizeS), FontStyleBold, UnitPixel);
    FormatCenter := TGPStringFormat.Create;
    FormatCenter.SetAlignment(StringAlignmentCenter);
    FormatCenter.SetLineAlignment(StringAlignmentCenter);
    try
      for I := 0 to FItems.Count - 1 do
      begin
        Item := FItems[I];
        R := ItemRect(I);
        ItemBox := MakeRect(Single(R.Left), Single(R.Top), Single(R.Width), Single(R.Height));

        IsItemHover := (FHoverIndex = I) and (FState = csReady);
        IsItemFocused := (FSelectedIndex = I) and Focused and FIsActiveChoiceSurface;

        case Item.Kind of
          ckRegenerate: AccentColor := Tokens.ChoiceRegenerate;
          ckInput:      AccentColor := Tokens.ChoiceInput;
          ckBack:       AccentColor := Tokens.ChoiceBack;
        else
          if Item.IsRecommended then
            AccentColor := Tokens.ChoiceRecommended
          else
            AccentColor := Tokens.ChoiceOption;
        end;

        BorderColor := AccentColor;
        if IsItemHover then
          FillColor := ColorToARGB(AccentColor, 40)
        else if Item.IsSelected and (Item.Kind = ckOption) then
          FillColor := ColorToARGB(AccentColor, 60)
        else
          FillColor := Tokens.Surface;

        ItemPath := CreateRoundRectPath(ItemBox, ScaleDIP(Tokens.RadiusS));
        try
          Graphics.FillPath(THbGdiPlusScratchpad.SolidBrush(FillColor), ItemPath);

          if IsItemFocused then
            BorderPen := TGPPen.Create(ColorToARGB(Tokens.FocusRing), 2.0)
          else
            BorderPen := TGPPen.Create(ColorToARGB(BorderColor, 180), 1.0);

          try
            Graphics.DrawPath(BorderPen, ItemPath);
          finally
            BorderPen.Free;
          end;

          if (FCardinality = ecMultiple) and (Item.Kind = ckOption) and Item.IsSelected then
            LabelStr := '✓ ' + IntToStr(Item.Key) + ' ' + Item.Text
          else
            LabelStr := IntToStr(Item.Key) + ' ' + Item.Text;
          if Item.ContentKind <> hckUnspecified then
            LabelStr := '[' + HbContentKindToLabel(Item.ContentKind) + '] ' + LabelStr;
          if Item.HasAssumptions then
          begin
            if FAssumptionsExpanded then
              LabelStr := LabelStr + ' · 前提: ' + Item.FormatAssumptionsSummary
            else
              LabelStr := LabelStr + Format(' · 前提(%d)', [Length(Item.Assumptions)]);
          end;

          Graphics.DrawString(PWideChar(LabelStr), Length(LabelStr), MainFont, ItemBox, FormatCenter,
            THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Ink)));
        finally
          ItemPath.Free;
        end;
      end;
    finally
      FormatCenter.Free;
      MainFont.Free;
    end;
  finally
    FontFam.Free;
  end;
end;

procedure THbChoiceDeck.PaintNumberedListLayout(Graphics: TGPGraphics; const Tokens: THbTokens; TopOffset: Integer);
var
  I: Integer;
  Item: THbChoiceItem;
  R: TRect;
  ItemBox, TextR: TGPRectF;
  FontFam: TGPFontFamily;
  MainFont, KeyFont: TGPFont;
  FormatLeft, FormatCenter: TGPStringFormat;
  LabelStr: string;
begin
  FontFam := TGPFontFamily.Create(PWideChar(Tokens.FontFamily));
  try
    MainFont := TGPFont.Create(FontFam, ScaleDIP(Tokens.SizeS), FontStyleRegular, UnitPixel);
    KeyFont := TGPFont.Create(FontFam, ScaleDIP(Tokens.SizeS), FontStyleBold, UnitPixel);
    FormatLeft := TGPStringFormat.Create;
    FormatLeft.SetAlignment(StringAlignmentNear);
    FormatLeft.SetLineAlignment(StringAlignmentCenter);
    FormatCenter := TGPStringFormat.Create;
    FormatCenter.SetAlignment(StringAlignmentCenter);
    FormatCenter.SetLineAlignment(StringAlignmentCenter);
    try
      for I := 0 to FItems.Count - 1 do
      begin
        Item := FItems[I];
        R := ItemRect(I);
        ItemBox := MakeRect(Single(R.Left), Single(R.Top), Single(R.Width), Single(R.Height));

        if (FHoverIndex = I) or (FSelectedIndex = I) then
          Graphics.FillRectangle(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Primary, 30)), ItemBox);

        // Key Prefix
        var KeyR := MakeRect(ItemBox.X, ItemBox.Y, ScaleDIP(32), ItemBox.Height);
        if (FCardinality = ecMultiple) and (Item.Kind = ckOption) and Item.IsSelected then
          LabelStr := '✓' + IntToStr(Item.Key) + '.'
        else
          LabelStr := IntToStr(Item.Key) + '.';

        Graphics.DrawString(PWideChar(LabelStr), Length(LabelStr), KeyFont, KeyR, FormatCenter,
          THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Primary)));

        // Content
        var DisplayTitle := Item.Text;
        if Item.ContentKind <> hckUnspecified then
          DisplayTitle := '[' + HbContentKindToLabel(Item.ContentKind) + '] ' + DisplayTitle;
        if Item.HasAssumptions then
        begin
          var AssumptionLine: string;
          if FAssumptionsExpanded then
            AssumptionLine := '前提: ' + Item.FormatAssumptionsSummary
          else
            AssumptionLine := Format('前提(%d)', [Length(Item.Assumptions)]);
          var TitleR := MakeRect(ItemBox.X + ScaleDIP(36), ItemBox.Y + ScaleDIP(2),
            ItemBox.Width - ScaleDIP(40), (ItemBox.Height - ScaleDIP(4)) * 0.54);
          var SubR := MakeRect(ItemBox.X + ScaleDIP(36), TitleR.Y + TitleR.Height,
            ItemBox.Width - ScaleDIP(40), (ItemBox.Height - ScaleDIP(4)) * 0.46);
          Graphics.DrawString(PWideChar(DisplayTitle), Length(DisplayTitle), MainFont, TitleR, FormatLeft,
            THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Ink)));
          Graphics.DrawString(PWideChar(AssumptionLine), Length(AssumptionLine), MainFont, SubR, FormatLeft,
            THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.InkMuted)));
        end
        else
        begin
          TextR := MakeRect(ItemBox.X + ScaleDIP(36), ItemBox.Y, ItemBox.Width - ScaleDIP(40), ItemBox.Height);
          Graphics.DrawString(PWideChar(DisplayTitle), Length(DisplayTitle), MainFont, TextR, FormatLeft,
            THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Ink)));
        end;
      end;
    finally
      FormatLeft.Free;
      FormatCenter.Free;
      MainFont.Free;
      KeyFont.Free;
    end;
  finally
    FontFam.Free;
  end;
end;

procedure THbChoiceDeck.PaintInlineLayout(Graphics: TGPGraphics; const Tokens: THbTokens; TopOffset: Integer);
var
  I: Integer;
  Item: THbChoiceItem;
  R: TRect;
  ItemBox: TGPRectF;
  ItemPath: TGPGraphicsPath;
  BorderPen: TGPPen;
  FontFam: TGPFontFamily;
  MainFont: TGPFont;
  FormatCenter: TGPStringFormat;
  LabelStr: string;
begin
  FontFam := TGPFontFamily.Create(PWideChar(Tokens.FontFamily));
  try
    MainFont := TGPFont.Create(FontFam, ScaleDIP(Tokens.SizeS), FontStyleBold, UnitPixel);
    FormatCenter := TGPStringFormat.Create;
    FormatCenter.SetAlignment(StringAlignmentCenter);
    FormatCenter.SetLineAlignment(StringAlignmentCenter);
    try
      for I := 0 to FItems.Count - 1 do
      begin
        Item := FItems[I];
        R := ItemRect(I);
        ItemBox := MakeRect(Single(R.Left), Single(R.Top), Single(R.Width), Single(R.Height));

        ItemPath := CreateRoundRectPath(ItemBox, ScaleDIP(Tokens.RadiusS));
        try
          if (FHoverIndex = I) or (FSelectedIndex = I) or (Item.IsSelected and (Item.Kind = ckOption)) then
            Graphics.FillPath(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.ChoiceOption, 40)), ItemPath)
          else
            Graphics.FillPath(THbGdiPlusScratchpad.SolidBrush(Tokens.Surface), ItemPath);

          BorderPen := TGPPen.Create(ColorToARGB(Tokens.ChoiceOption, 160), 1.0);
          try
            Graphics.DrawPath(BorderPen, ItemPath);
          finally
            BorderPen.Free;
          end;

          if (FCardinality = ecMultiple) and (Item.Kind = ckOption) and Item.IsSelected then
            LabelStr := '✓' + IntToStr(Item.Key) + ':' + Item.Text
          else
            LabelStr := IntToStr(Item.Key) + ':' + Item.Text;
          if Item.ContentKind <> hckUnspecified then
            LabelStr := '[' + HbContentKindToLabel(Item.ContentKind) + '] ' + LabelStr;

          Graphics.DrawString(PWideChar(LabelStr), Length(LabelStr), MainFont, ItemBox, FormatCenter,
            THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Ink)));
        finally
          ItemPath.Free;
        end;
      end;
    finally
      FormatCenter.Free;
      MainFont.Free;
    end;
  finally
    FontFam.Free;
  end;
end;

procedure THbChoiceDeck.PaintStatusOverlay(Graphics: TGPGraphics; const Tokens: THbTokens; TopOffset: Integer);
var
  BoxR: TGPRectF;
  BoxPath: TGPGraphicsPath;
  FontFam: TGPFontFamily;
  FontMsg: TGPFont;
  FormatCenter: TGPStringFormat;
  DisplayMsg: string;
begin
  if FStatusMessage <> '' then
    DisplayMsg := FStatusMessage
  else if FState = csRegenerating then
    DisplayMsg := '正在换一组候选...'
  else if FState = csNoReliableCandidates then
    DisplayMsg := '当前信息不足，暂无可靠建议。'
  else if FState = csError then
    DisplayMsg := '加载失败，请重试。'
  else
    DisplayMsg := '处理中...';

  BoxR := MakeRect(ScaleDIP(16), Single(Height - ScaleDIP(42)), Single(Width - ScaleDIP(32)), ScaleDIP(34));
  BoxPath := CreateRoundRectPath(BoxR, ScaleDIP(Tokens.RadiusM));
  try
    Graphics.FillPath(THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.SurfaceAlt, 240)), BoxPath);
  finally
    BoxPath.Free;
  end;

  FontFam := TGPFontFamily.Create(PWideChar(Tokens.FontFamily));
  try
    FontMsg := TGPFont.Create(FontFam, Tokens.SizeS, FontStyleBold, UnitPoint);
    FormatCenter := TGPStringFormat.Create;
    FormatCenter.SetAlignment(StringAlignmentCenter);
    FormatCenter.SetLineAlignment(StringAlignmentCenter);
    try
      Graphics.DrawString(PWideChar(DisplayMsg), Length(DisplayMsg), FontMsg, BoxR, FormatCenter,
        THbGdiPlusScratchpad.SolidBrush(ColorToARGB(Tokens.Primary)));
    finally
      FormatCenter.Free;
      FontMsg.Free;
    end;
  finally
    FontFam.Free;
  end;
end;

function THbChoiceDeck.GetID: string;
begin
  if TouchpointId <> '' then
    Result := TouchpointId
  else
    Result := 'tp_choice_deck';
end;

function THbChoiceDeck.GetLevel: THbTouchpointLevel;
begin
  Result := tlStandard;
end;

function THbChoiceDeck.GetBeforeState: string;
begin
  Result := 'csReady';
end;

function THbChoiceDeck.GetAction: string;
begin
  Result := 'SelectChoice';
end;

function THbChoiceDeck.GetAfterState: string;
begin
  Result := 'ChoiceCommitted';
end;

function THbChoiceDeck.EmitEvidence: TTouchEvidence;
begin
  Result := Default(TTouchEvidence);
  Result.TouchpointId := GetID;
  Result.SurfaceId := SurfaceId;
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

procedure THbChoiceDeck.ExecuteNextAction;
begin
  if (FSelectedIndex >= 0) and (FSelectedIndex < FItems.Count) then
    TriggerAction(cakCandidate, FItems[FSelectedIndex].Key, FItems[FSelectedIndex].Text,
      FItems[FSelectedIndex].Payload, cisProgrammatic);
end;

procedure THbChoiceDeck.ExecuteFallbackAction;
begin
  TriggerOverrideAction(eokFrameRejection, 'Frame Rejected', 0, cisProgrammatic);
end;

end.
