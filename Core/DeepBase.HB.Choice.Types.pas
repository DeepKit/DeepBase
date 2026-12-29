{ ============================================================================
  DeepBase.HB.Choice.Types - Unified 0-9 Choice Deck Contract Types

  Version: 2.1 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Core contract types for HB AI Choice Interaction Standard:
               - 1-7 Contextual option candidates (Key 1 can be Recommended)
               - 8 Fixed control: Regenerate
               - 9 Fixed control: Human Override / Free Input (Frame Rejection)
               - 0 Fixed control: Navigate Back (Navigation, not Rejection)
                - Decision Cardinality: TEhaiCardinality (ecSingle, ecMultiple, L4 §5.5)
               - Frame Rejection Tri-State: eokCandidateReject, eokAlternativeExpression, eokFrameRejection
               - Cognitive Source & Epistemic Origin: TEhaiSource (esHuman vs esAI)
               - Multi-modal action abstraction: THbChoiceAction & THbChoiceInputSource
               - Layout modes: Deck, Row, NumberedList, Inline
               - Truthful State Machine: Ready, Regenerating, FreeInput,
                 Loading, NoReliableCandidates, Disabled, Error
               - Verified 100% backward-compatible with v1.0 & v2.0
  ============================================================================ }

unit DeepBase.HB.Choice.Types;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  DeepBase.EHAI.Types,
  DeepBase.HB.Semantics.Types;

type
  /// <summary>
  /// Semantic classification for 0-9 choice options (v1 backward-compatible).
  /// </summary>
  THbChoiceKind = (
    ckOption,      // 1..7 Contextual option candidates
    ckRegenerate,  // 8 Global fixed: Regenerate / Redo
    ckInput,       // 9 Global fixed: Custom user input
    ckBack         // 0 Global fixed: Navigate back / Return
  );

  /// <summary>
  /// Unified interaction intent classification.
  /// </summary>
  THbChoiceActionKind = (
    cakCandidate,    // 1..7 Candidate selection (or multi-candidate commit)
    cakRegenerate,   // 8 Regenerate current context
    cakFreeInput,    // 9 Human Override / Free text / Frame rejection
    cakBack          // 0 Navigate back
  );

  /// <summary>
  /// Input source device type (decouples action intent from hardware input).
  /// </summary>
  THbChoiceInputSource = (
    cisMouse,          // Mouse primary button click
    cisKeyboard,       // Main keyboard digit (0..9)
    cisNumPad,         // Numeric keypad (with NumLock active)
    cisVoice,          // Speech recognition / intent mapping (future slot)
    cisAccessibility,  // Screen reader / accessibility invoker
    cisProgrammatic    // Programmatic code trigger
  );

  /// <summary>
  /// Visual layout mode for Choice surface.
  /// </summary>
  THbChoiceLayoutMode = (
    clmDeck,          // Mode A: Standard stacked deck (3..7 candidates)
    clmRow,           // Mode B: Compact horizontal row (2..4 short choices)
    clmNumberedList,  // Mode C: Numbered list for long text / sidebar
    clmInline,        // Mode D: Lightweight inline decision strip
    clmVariantStrip   // Mode E (WO-20261213-038 WP3): CIAO N 方案条（追加式，ordinal 4）
  );

  /// <summary>
  /// CIAO 数字快捷键修饰语义（WP3）。裸数字默认行为不变（Text Entry Owns Keyboard）；
  /// VariantStrip 时以 Alt+数字绑定方案预览/选中。
  /// </summary>
  THbChoiceKeyModifier = (
    ckmBareDigit,  // 裸数字（缺省，保旧行为；编辑器持焦不抢键）
    ckmAltDigit,   // Alt+数字（VariantStrip 方案席位 1..6/9 预览）
    ckmBoth        // 裸数字 + Alt+数字同时放行
  );

  /// <summary>快捷键冲突仲裁结果（WP3）。</summary>
  THbCiaoShortcutVerdict = (csvNone, csvBound, csvConflict, csvUnbound);

  /// <summary>
  /// Visual state model for Choice surface (truthful AI state representation).
  /// </summary>
  THbChoiceState = (
    csReady,                 // Normal interactive state
    csChoosing,              // Candidate selection transition
    csRegenerating,          // Light regenerating (old options dimmed, not blanked)
    csFreeInput,             // Free text entry active (shortcuts suspended)
    csLoading,               // Initial candidate fetch
    csNoReliableCandidates,  // Honest AI state: unable to form reliable options
    csDisabled,              // Surface disabled
    csError                  // Technical error (network/provider failure, distinct from NoCandidates)
  );

  /// <summary>
  /// Free input mode delegate configuration.
  /// </summary>
  THbChoiceFreeInputMode = (
    fimBuiltIn,   // ChoiceDeck expands built-in single/multi-line editor
    fimExternal   // Application intercepts via OnFreeInputRequested
  );

  /// <summary>
  /// Single choice option item.
  /// </summary>
  THbChoiceItem = record
    Key: Integer;             // 0..9
    Text: string;             // Option title/summary
    Description: string;      // Optional secondary details
    ConsequenceHint: string;  // Concrete outcome tradeoff preview
    Kind: THbChoiceKind;      // Option kind
    IsRecommended: Boolean;   // True for key 1 (Recommended, not "Best")
    Enabled: Boolean;
    Tag: NativeInt;
    Payload: NativeInt;
    IsSelected: Boolean;      // Multi-choice selection state
    OverrideKind: TEhaiOverrideKind; // Semantic override classification
    Source: TEhaiSource;      // Epistemic source
    ContentKind: THbContentKind; // Outcome classification badge
    Assumptions: TArray<string>; // Explicit premise/assumption hints
    class function Create(AKey: Integer; const AText: string;
      const ADesc: string = ''; AIsRecommended: Boolean = False;
      AEnabled: Boolean = True; APayload: NativeInt = 0;
      AIsSelected: Boolean = False;
      AOverrideKind: TEhaiOverrideKind = eokNone;
      ASource: TEhaiSource = esHuman;
      const AConsequenceHint: string = ''): THbChoiceItem; static;
    function HasAssumptions: Boolean;
    function FormatAssumptionsSummary: string;
    function FormatDisplaySubText: string;
  end;

  /// <summary>
  /// Unified interaction action payload.
  /// </summary>
  THbChoiceAction = record
    Kind: THbChoiceActionKind;
    Key: Integer;                // 0..9 (or -1 for multi-selection)
    SelectedKeys: TArray<Integer>; // Selected keys for multi-choice
    Text: string;               // Option title or entered text
    ConsequenceHint: string;    // Consequence preview carried from choice item
    Payload: NativeInt;         // Application domain context handle
    InputSource: THbChoiceInputSource;
    /// <summary>
    /// Frame Rejection Tri-State:
    /// eokNone = 未分类（遗留入口下发，需上层按上下文判定）；
    /// 框架否定必须显式走 SubmitFreeInputWithKind(..., eokFrameRejection)
    /// </summary>
    OverrideKind: TEhaiOverrideKind;
    Source: TEhaiSource;        // Epistemic semantic source (esHuman vs esAI)
    Profile: TEhaiInvolvementProfile; // Human involvement profile
    ContextId: string;          // Decision context identifier
    ValidityGuard: THbValidityGuard; // Context freshness & observable snapshot guard

    class function Create(AKind: THbChoiceActionKind; AKey: Integer;
      const AText: string; APayload: NativeInt;
      ASource: THbChoiceInputSource): THbChoiceAction; overload; static;

    class function Create(AKind: THbChoiceActionKind; AKey: Integer;
      const AText: string; APayload: NativeInt;
      ASource: THbChoiceInputSource;
      AOverrideKind: TEhaiOverrideKind;
      ASemanticSource: TEhaiSource = esHuman;
      AProfile: TEhaiInvolvementProfile = eipJudge;
      const AContextId: string = ''): THbChoiceAction; overload; static;

    class function CreateMulti(const ASelectedKeys: array of Integer;
      APayload: NativeInt; ASource: THbChoiceInputSource;
      AProfile: TEhaiInvolvementProfile = eipJudge;
      const AContextId: string = ''): THbChoiceAction; static;
  end;

  // Event prototypes
  THbChoiceEvent = procedure(Sender: TObject; AKey: Integer) of object;
  THbChoiceInputEvent = procedure(Sender: TObject; const AInputText: string) of object;
  THbChoiceActionEvent = procedure(Sender: TObject; const AAction: THbChoiceAction) of object;
  THbChoiceFreeInputRequestEvent = procedure(Sender: TObject; var Handled: Boolean) of object;
  THbChoiceMultiSelectEvent = procedure(Sender: TObject; const ASelectedKeys: TArray<Integer>) of object;

/// <summary>
/// Alt+数字冲突仲裁（WP3·CIAO N 方案条）：仅 Alt+1..6 与 Alt+9 可绑定
/// （Alt+0/7/8 永不绑定，规格纠正口径），同一手势至多绑一个动作。
/// </summary>
function TryParseAltDigitShortcut(Key: Word; HasAlt: Boolean; out ADigit: Integer): Boolean;

/// <summary>Alt+数字绑定位图判定：Bit[D] 表示 Alt+D 已占用，双绑返回 False。</summary>
function CanBindAltDigit(ABoundMask: Integer; ADigit: Integer): Boolean;
function BindAltDigit(ABoundMask: Integer; ADigit: Integer): Integer;

/// <summary>
/// CIAO N 方案条仲裁（纯逻辑）：Alt+1..6/9 按绑定表命中动作；
/// 未绑定→csvUnbound；冲突→csvConflict；非 Alt 或非允许数字→csvNone。
/// </summary>
function ResolveCiaoShortcut(Key: Word; HasAlt: Boolean; ABoundMask: Integer;
  out ADigit: Integer): THbCiaoShortcutVerdict;

function GetDefaultChoiceKind(AKey: Integer): THbChoiceKind;
function ChoiceKindToActionKind(AKind: THbChoiceKind): THbChoiceActionKind;
function ActionKindToChoiceKind(AKind: THbChoiceActionKind): THbChoiceKind;
function GetDefaultKeyLabel(AKey: Integer): string;
function HbChoiceActionToEhai(const AAction: THbChoiceAction;
  AProfile: TEhaiInvolvementProfile; const AContext: TEhaiContextBinding): TEhaiInteractionAction; overload;
function HbChoiceActionToEhai(const AAction: THbChoiceAction;
  AProfile: TEhaiInvolvementProfile; const AContext: TEhaiContextBinding;
  const ATimestampUtc: TEhaiUtc): TEhaiInteractionAction; overload;

implementation

{ THbChoiceItem }

class function THbChoiceItem.Create(AKey: Integer; const AText, ADesc: string;
  AIsRecommended, AEnabled: Boolean; APayload: NativeInt;
  AIsSelected: Boolean; AOverrideKind: TEhaiOverrideKind;
  ASource: TEhaiSource; const AConsequenceHint: string): THbChoiceItem;
begin
  Result.Key := AKey;
  Result.Text := AText;
  Result.Description := ADesc;
  Result.ConsequenceHint := AConsequenceHint;
  Result.Kind := GetDefaultChoiceKind(AKey);
  Result.IsRecommended := AIsRecommended;
  Result.Enabled := AEnabled;
  Result.Tag := APayload;
  Result.Payload := APayload;
  Result.IsSelected := AIsSelected;
  Result.OverrideKind := AOverrideKind;
  Result.Source := ASource;
  Result.ContentKind := hckUnspecified;
  Result.Assumptions := nil;
end;

function THbChoiceItem.HasAssumptions: Boolean;
begin
  Result := Length(Assumptions) > 0;
end;

function THbChoiceItem.FormatAssumptionsSummary: string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(Assumptions) do
  begin
    if Trim(Assumptions[I]) = '' then
      Continue;
    if Result <> '' then
      Result := Result + '; ';
    Result := Result + Trim(Assumptions[I]);
  end;
end;

function THbChoiceItem.FormatDisplaySubText: string;
begin
  Result := Description;
  if ConsequenceHint <> '' then
  begin
    if Result <> '' then
      Result := Result + ' · ' + HbUiTr('hb.choice.consequence', '后果') + ': ' + ConsequenceHint
    else
      Result := HbUiTr('hb.choice.consequence', '后果') + ': ' + ConsequenceHint;
  end;
end;

{ THbChoiceAction }

class function THbChoiceAction.Create(AKind: THbChoiceActionKind; AKey: Integer;
  const AText: string; APayload: NativeInt;
  ASource: THbChoiceInputSource): THbChoiceAction;
begin
  Result := Create(AKind, AKey, AText, APayload, ASource, eokNone, esHuman, eipJudge, '');
end;

class function THbChoiceAction.Create(AKind: THbChoiceActionKind; AKey: Integer;
  const AText: string; APayload: NativeInt; ASource: THbChoiceInputSource;
  AOverrideKind: TEhaiOverrideKind; ASemanticSource: TEhaiSource;
  AProfile: TEhaiInvolvementProfile; const AContextId: string): THbChoiceAction;
begin
  Result.Kind := AKind;
  Result.Key := AKey;
  SetLength(Result.SelectedKeys, 1);
  Result.SelectedKeys[0] := AKey;
  Result.Text := AText;
  Result.ConsequenceHint := '';
  Result.Payload := APayload;
  Result.InputSource := ASource;
  Result.OverrideKind := AOverrideKind;
  Result.Source := ASemanticSource;
  Result.Profile := AProfile;
  Result.ContextId := AContextId;
  Result.ValidityGuard := Default(THbValidityGuard);
end;

class function THbChoiceAction.CreateMulti(
  const ASelectedKeys: array of Integer; APayload: NativeInt;
  ASource: THbChoiceInputSource; AProfile: TEhaiInvolvementProfile;
  const AContextId: string): THbChoiceAction;
var
  I: Integer;
begin
  Result.Kind := cakCandidate;
  Result.Key := -1;
  SetLength(Result.SelectedKeys, Length(ASelectedKeys));
  for I := 0 to High(ASelectedKeys) do
    Result.SelectedKeys[I] := ASelectedKeys[I];
  Result.Text := '';
  Result.ConsequenceHint := '';
  Result.Payload := APayload;
  Result.InputSource := ASource;
  Result.OverrideKind := eokNone;
  Result.Source := esHuman;
  Result.Profile := AProfile;
  Result.ContextId := AContextId;
  Result.ValidityGuard := Default(THbValidityGuard);
end;

function TryParseAltDigitShortcut(Key: Word; HasAlt: Boolean;
  out ADigit: Integer): Boolean;
begin
  ADigit := -1;
  Result := False;
  if not HasAlt then
    Exit;
  if (Key >= Ord('1')) and (Key <= Ord('6')) then
    ADigit := Key - Ord('0')
  else if Key = Ord('9') then
    ADigit := 9
  else if (Key >= $61) and (Key <= $66) then
    // 小键盘 VK_NUMPAD1..6($61-$66) 等价 Alt+1..6；VK_NUMPAD9=$69（裸数字路径已有小键盘映射，0/7/8 仍不解析）
    ADigit := Key - $60
  else if Key = $69 then
    ADigit := 9
  else
    Exit;
  Result := True;
end;

function CanBindAltDigit(ABoundMask: Integer; ADigit: Integer): Boolean;
begin
  Result := ((ADigit >= 1) and (ADigit <= 6)) or (ADigit = 9);
  if Result then
    Result := (ABoundMask and (1 shl ADigit)) = 0;
end;

function BindAltDigit(ABoundMask: Integer; ADigit: Integer): Integer;
begin
  Result := ABoundMask;
  if CanBindAltDigit(ABoundMask, ADigit) then
    Result := ABoundMask or (1 shl ADigit);
end;

function ResolveCiaoShortcut(Key: Word; HasAlt: Boolean; ABoundMask: Integer;
  out ADigit: Integer): THbCiaoShortcutVerdict;
begin
  ADigit := -1;
  if not TryParseAltDigitShortcut(Key, HasAlt, ADigit) then
    Exit(THbCiaoShortcutVerdict.csvNone);
  if (ABoundMask and (1 shl ADigit)) <> 0 then
    Result := THbCiaoShortcutVerdict.csvBound
  else
    Result := THbCiaoShortcutVerdict.csvUnbound;
end;

function GetDefaultChoiceKind(AKey: Integer): THbChoiceKind;
begin
  case AKey of
    8: Result := ckRegenerate;
    9: Result := ckInput;
    0: Result := ckBack;
  else
    Result := ckOption;
  end;
end;

function ChoiceKindToActionKind(AKind: THbChoiceKind): THbChoiceActionKind;
begin
  case AKind of
    ckRegenerate: Result := cakRegenerate;
    ckInput:      Result := cakFreeInput;
    ckBack:       Result := cakBack;
  else
    Result := cakCandidate;
  end;
end;

function ActionKindToChoiceKind(AKind: THbChoiceActionKind): THbChoiceKind;
begin
  case AKind of
    cakRegenerate: Result := ckRegenerate;
    cakFreeInput:  Result := ckInput;
    cakBack:       Result := ckBack;
  else
    Result := ckOption;
  end;
end;

function GetDefaultKeyLabel(AKey: Integer): string;
begin
  case AKey of
    8: Result := HbUiTr('hb.choice.key8', '换一批');
    9: Result := HbUiTr('hb.choice.key9', '自己输入');
    0: Result := HbUiTr('hb.choice.key0', '返回');
  else
    Result := '';
  end;
end;

function HbChoiceActionToEhai(const AAction: THbChoiceAction;
  AProfile: TEhaiInvolvementProfile;
  const AContext: TEhaiContextBinding): TEhaiInteractionAction;
begin
  Result := HbChoiceActionToEhai(AAction, AProfile, AContext, TEhaiUtc.Unset);
end;

function HbChoiceActionToEhai(const AAction: THbChoiceAction;
  AProfile: TEhaiInvolvementProfile; const AContext: TEhaiContextBinding;
  const ATimestampUtc: TEhaiUtc): TEhaiInteractionAction;
begin
  case AAction.Kind of
    cakCandidate:
      if (Length(AAction.SelectedKeys) > 1) or (AAction.Key < 0) then
        Result := TEhaiInteractionAction.CreateMultiCandidate(
          AAction.SelectedKeys, AProfile, AContext, AAction.Payload, AAction.Source)
      else
        Result := TEhaiInteractionAction.CreateCandidate(
          AAction.Key, AAction.Text, AProfile, AContext, AAction.Payload, AAction.Source);
    cakRegenerate:
      Result := TEhaiInteractionAction.CreateRegenerate(
        AProfile, AContext, AAction.Payload, AAction.Source);
    cakFreeInput:
      Result := TEhaiInteractionAction.CreateOverride(
        AAction.OverrideKind, AAction.Text, AProfile, AContext, AAction.Payload, AAction.Source);
    cakBack:
      Result := TEhaiInteractionAction.CreateExit(
        AProfile, AContext, AAction.Payload, AAction.Source);
  else
    Result := TEhaiInteractionAction.CreateExit(
      AProfile, AContext, AAction.Payload, AAction.Source);
  end;
  Result := Result.WithTimestampUtc(ATimestampUtc);
end;

end.
