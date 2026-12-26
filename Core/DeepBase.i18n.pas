{ ============================================================================
  DeepBase.i18n - Internationalization Module

  Version: 0.3
  Description: Provides i18n translation with LRU cache and thread-safe
               protection.
  Thread Safety: All public methods are thread-safe.
  ============================================================================ }

unit DeepBase.i18n;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.SyncObjs,
  DeepBase.Types,
  DeepBase.Consts,
  DeepBase.Interfaces,
  DeepBase.Storage.Interfaces,
  DeepBase.StorageFactory;

const
  DEFAULT_CACHE_CAPACITY = 10000;

type
  /// <summary>
  /// LRU cache node (doubly-linked list for O(1) eviction)
  /// </summary>
  TCacheNode = class
  public
    Key: string;
    Value: string;
    LastAccess: TDateTime;
    Prev: TCacheNode;
    Next: TCacheNode;
  end;

  /// <summary>
  /// I18n manager with LRU cache and multicast language change notifications.
  /// Implements IDeepBaseI18n for dependency injection and testing.
  /// </summary>
  TDeepBaseI18n = class(TInterfacedObject, IDeepBaseI18n)
  private
    FConnection: TObject;
    FStorage: II18nStorage;
    FLock: TCriticalSection;
    FCache: TDictionary<string, TCacheNode>;
    FCacheCapacity: Integer;
    FLRUHead: TCacheNode;  // LRU sentinel (most-recent end)
    FLRUTail: TCacheNode;  // LRU sentinel (least-recent end)
    FCurrentLanguage: string;
    FOnLanguageChanged: TNotifyEvent;
    FLanguageChangeListeners: TList<TNotifyEvent>;
    FPackTranslations: TObjectDictionary<string, TDictionary<string, string>>;

    function MakeCacheKey(const SourceText, LangCode: string): string;
    function ReadFromDB(const SourceText, LangCode: string): string;
    procedure EvictOldestIfNeeded;
    procedure RecordMissingTranslation(const SourceText, LangCode: string);
    procedure LRUAdd(const ANode: TCacheNode);
    procedure LRURemove(const ANode: TCacheNode);
    procedure LRUAccess(const ANode: TCacheNode);
    procedure ClearLRUList;
    function GetCurrentLanguage: string;
    procedure SetCurrentLanguage(const Value: string);
    procedure SetPackTranslation(const ALangCode, ASourceText, ATranslatedText: string);
    function TryGetPackTranslation(const ASourceText, ALangCode: string; out AValue: string): Boolean;
    procedure ClearCacheUnlocked;

  public
    constructor Create(AConnection: TObject;
      ALock: TObject = nil); overload;
    constructor Create(const AStorage: II18nStorage;
      ALock: TObject = nil); overload;
    destructor Destroy; override;

    class procedure SetConnectionStorageFactory(
      const AFactory: TFunc<TObject, II18nStorage>); static;

    /// <summary>Clear cache</summary>
    procedure ClearCache;

    /// <summary>Preload translations for specified language</summary>
    procedure PreloadCache(const LangCode: string);

    // ========================================
    // Translation Methods
    // ========================================

    /// <summary>
    /// Translate text using current language
    /// </summary>
    function Translate(const Text: string): string;

    /// <summary>
    /// Translate text to specified language
    /// </summary>
    function TranslateTo(const Text, LangCode: string): string;

    /// <summary>
    /// Format and translate text
    /// </summary>
    function TranslateFormat(const Text: string; const Args: array of const): string;

    /// <summary>
    /// Plural form translation
    /// </summary>
    function TranslatePlural(const Singular, Plural: string; Count: Integer): string;

    // ========================================
    // Language Management
    // ========================================

    /// <summary>
    /// Get all available languages
    /// </summary>
    function GetAvailableLanguages: TLanguageInfoArray;

    /// <summary>
    /// Get enabled languages
    /// </summary>
    function GetEnabledLanguages: TLanguageInfoArray;

    /// <summary>
    /// Get default language
    /// </summary>
    function GetDefaultLanguage: string;

    /// <summary>
    /// Add or update a translation (useful for demos and runtime additions)
    /// </summary>
    procedure AddTranslation(const SourceText, LangCode, TranslatedText: string);

    // ========================================
    // Properties
    // ========================================

    /// <summary>Current language code</summary>
    property CurrentLanguage: string read GetCurrentLanguage write SetCurrentLanguage;

    /// <summary>Cache capacity</summary>
    property CacheCapacity: Integer read FCacheCapacity write FCacheCapacity;

    /// <summary>Language changed event (single-cast, for backward compatibility)</summary>
    property OnLanguageChanged: TNotifyEvent read FOnLanguageChanged write FOnLanguageChanged;

    /// <summary>Subscribe to language change notifications (multicast)</summary>
    procedure SubscribeLanguageChange(AHandler: TNotifyEvent);

    /// <summary>Unsubscribe from language change notifications</summary>
    procedure UnsubscribeLanguageChange(AHandler: TNotifyEvent);

    /// <summary>Notify all subscribers of language change</summary>
    procedure NotifyLanguageChanged;

    /// <summary>Load UTF-8 .ini or .json language pack file into memory (0-DB friendly)</summary>
    function LoadLanguageFile(const AFilePath: string; const AExplicitLangCode: string = ''): Integer;

    /// <summary>Load all recognized language pack files (*.ini, *.json) from a directory</summary>
    function LoadLanguageDirectory(const ADirPath: string): Integer;

    /// <summary>Load packs from standard sibling subfolders (langs, i18n, ini)</summary>
    function LoadDefaultLanguagePacks(const ABaseDir: string = ''): Integer;
  end;

/// <summary>
/// Global translate function (shorthand)
/// </summary>
function T(const Text: string): string;

/// <summary>
/// Global format and translate function
/// </summary>
function TFmt(const Text: string; const Args: array of const): string;

/// <summary>
/// Global plural translation function
/// </summary>
function TN(const Singular, Plural: string; Count: Integer): string;

type
  /// <summary>
  /// Translate callback function type
  /// </summary>
  TTranslateCallback = reference to function(const Text: string): string;

/// <summary>
/// Set the global translate callback (called by TDeepBaseManager during init).
/// This decouples i18n from Manager to avoid circular references.
/// </summary>
procedure SetGlobalTranslateCallback(ACallback: TTranslateCallback);

/// <summary>
/// Check if global translate callback is set
/// </summary>
function IsTranslateCallbackSet: Boolean;

type
  /// <summary>
  /// Language getter callback for plural rules
  /// </summary>
  TGetCurrentLanguageFunc = reference to function: string;

/// <summary>
/// Set the global language getter callback
/// </summary>
procedure SetGlobalLanguageCallback(ACallback: TGetCurrentLanguageFunc);

/// <summary>Normalize raw Windows/BCP-47 locale tag to one of the 16 canonical DeepBase codes (fallback en-US)</summary>
function NormalizeLanguageCode(const ARawLocale: string): string;

/// <summary>Detect preferred UI language (DEEPBASE_LANG -> UI lang -> locale name -> ACP -> en-US)</summary>
function DetectSystemLanguageCode: string;

/// <summary>True for right-to-left scripts (Arabic, Hebrew, Persian, Urdu)</summary>
function IsRightToLeftLanguage(const ALangCode: string): Boolean;

/// <summary>Recommended Windows UI font family for a given language code</summary>
function RecommendedFontForLanguage(const ALangCode: string): string;

/// <summary>Canonical metadata array for all 16 supported DeepBase languages</summary>
function GetStandard16LanguageInfos: TLanguageInfoArray;

implementation

uses
  System.DateUtils,
  System.IOUtils,
  System.JSON,
  System.StrUtils,
  System.Generics.Defaults,
  DeepBase.i18n.Plural,
  DeepBase.Exceptions
  {$IFDEF MSWINDOWS}
  , Winapi.Windows
  {$ENDIF}
  ;

var
  GTranslateCallback: TTranslateCallback = nil;
  GLanguageCallback: TGetCurrentLanguageFunc = nil;

procedure SetGlobalTranslateCallback(ACallback: TTranslateCallback);
begin
  GTranslateCallback := ACallback;
end;

function IsTranslateCallbackSet: Boolean;
begin
  Result := Assigned(GTranslateCallback);
end;

procedure SetGlobalLanguageCallback(ACallback: TGetCurrentLanguageFunc);
begin
  GLanguageCallback := ACallback;
end;

function GetCurrentLanguageCode: string;
begin
  if Assigned(GLanguageCallback) then
    Result := GLanguageCallback
  else
    // BUG EXP-P1-009 FIX: use BCP 47 tag consistent with
    // `TDeepBaseI18n.GetDefaultLanguage` ('en-US'). Downstream lookups
    // (plural rules, translation store) already fall back from 'en-US' to
    // 'en' when the regional variant is not registered, so this change is
    // behaviour-preserving while making the two default values identical.
    Result := 'en-US';
end;

{ Global function implementations }

/// <summary>
/// Translate text using global callback.
/// IMPORTANT: This function uses a volatile pattern to prevent constant folding.
/// The compiler may otherwise optimize T('literal') to a constant at compile time,
/// which would bypass runtime translation lookup.
/// </summary>
{$OPTIMIZATION OFF}
function T(const Text: string): string;
var
  LText: string;  // Local copy prevents compile-time evaluation
begin
  LText := Text;  // Force runtime copy
  if Assigned(GTranslateCallback) then
    Result := GTranslateCallback(LText)
  else
    Result := LText;  // Fallback: return original text
end;
{$OPTIMIZATION ON}

function TFmt(const Text: string; const Args: array of const): string;
begin
  Result := Format(T(Text), Args);
end;

function TN(const Singular, Plural: string; Count: Integer): string;
var
  LangCode: string;
  Forms: array of string;
begin
  LangCode := GetCurrentLanguageCode;

  // Use CLDR plural rules for proper localization
  // Most languages use [singular, plural] forms
  // Some languages (like Russian) need more forms
  SetLength(Forms, 2);
  Forms[0] := T(Singular);  // for 'one' category
  Forms[1] := T(Plural);    // for 'other' category

  Result := PluralSelect(LangCode, Count, Forms);
end;

function NormalizeLanguageCode(const ARawLocale: string): string;
var
  S, LowerS, Prefix: string;
  DashPos: Integer;
begin
  S := Trim(StringReplace(ARawLocale, '_', '-', [rfReplaceAll]));
  if (S = '') or SameText(S, SLangCodeAuto) then
    Exit(SLangCodeEnUS);

  LowerS := LowerCase(S);
  if SameText(LowerS, 'zh-cn') or SameText(LowerS, 'zh-sg') or
     LowerS.StartsWith('zh-hans') then
    Exit(SLangCodeZhCN);
  if SameText(LowerS, 'zh-tw') or SameText(LowerS, 'zh-hk') or
     SameText(LowerS, 'zh-mo') or LowerS.StartsWith('zh-hant') then
    Exit(SLangCodeZhTW);

  DashPos := Pos('-', LowerS);
  if DashPos > 0 then
    Prefix := Copy(LowerS, 1, DashPos - 1)
  else
    Prefix := LowerS;

  if Prefix = 'zh' then Exit(SLangCodeZhCN);
  if Prefix = 'en' then Exit(SLangCodeEnUS);
  if Prefix = 'ja' then Exit(SLangCodeJaJP);
  if Prefix = 'ko' then Exit(SLangCodeKoKR);
  if Prefix = 'de' then Exit(SLangCodeDeDE);
  if Prefix = 'fr' then Exit(SLangCodeFrFR);
  if Prefix = 'es' then Exit(SLangCodeEsES);
  if Prefix = 'it' then Exit(SLangCodeItIT);
  if Prefix = 'pt' then Exit(SLangCodePtBR);
  if Prefix = 'ru' then Exit(SLangCodeRuRU);
  if Prefix = 'nl' then Exit(SLangCodeNlNL);
  if Prefix = 'pl' then Exit(SLangCodePlPL);
  if Prefix = 'ar' then Exit(SLangCodeArSA);
  if Prefix = 'th' then Exit(SLangCodeThTH);
  if Prefix = 'vi' then Exit(SLangCodeViVN);

  Result := SLangCodeEnUS;
end;

function DetectSystemLanguageCode: string;
{$IFDEF MSWINDOWS}
const
  LOCALE_NAME_MAX_LENGTH = 85;
var
  LOverride: string;
  LBuffer: array[0..LOCALE_NAME_MAX_LENGTH - 1] of WideChar;
  LLen: Integer;
  LLangId: LANGID;
  LAcp: UINT;
begin
  LOverride := Trim(GetEnvironmentVariable('DEEPBASE_LANG'));
  if LOverride <> '' then
    Exit(NormalizeLanguageCode(LOverride));

  LLangId := GetUserDefaultUILanguage;
  LLen := GetLocaleInfoW(LLangId, LOCALE_SNAME, LBuffer, LOCALE_NAME_MAX_LENGTH);
  if LLen > 1 then
  begin
    Result := NormalizeLanguageCode(string(PWideChar(@LBuffer[0])));
    if (Result <> SLangCodeEnUS) or LowerCase(string(PWideChar(@LBuffer[0]))).StartsWith('en') then
      Exit;
  end;

  LLen := GetUserDefaultLocaleName(LBuffer, LOCALE_NAME_MAX_LENGTH);
  if LLen > 1 then
  begin
    Result := NormalizeLanguageCode(string(PWideChar(@LBuffer[0])));
    if (Result <> SLangCodeEnUS) or LowerCase(string(PWideChar(@LBuffer[0]))).StartsWith('en') then
      Exit;
  end;

  LAcp := GetACP;
  case LAcp of
    936:  Exit(SLangCodeZhCN);
    950:  Exit(SLangCodeZhTW);
    932:  Exit(SLangCodeJaJP);
    949:  Exit(SLangCodeKoKR);
    1256: Exit(SLangCodeArSA);
    874:  Exit(SLangCodeThTH);
    1258: Exit(SLangCodeViVN);
  end;

  Result := SLangCodeEnUS;
end;
{$ELSE}
var
  LOverride: string;
begin
  LOverride := Trim(GetEnvironmentVariable('DEEPBASE_LANG'));
  if LOverride <> '' then
    Exit(NormalizeLanguageCode(LOverride));
  Result := SLangCodeEnUS;
end;
{$ENDIF}

function IsRightToLeftLanguage(const ALangCode: string): Boolean;
var
  L: string;
begin
  L := LowerCase(Trim(StringReplace(ALangCode, '_', '-', [rfReplaceAll])));
  Result := L.StartsWith('ar') or L.StartsWith('he') or
            L.StartsWith('fa') or L.StartsWith('ur');
end;

function RecommendedFontForLanguage(const ALangCode: string): string;
var
  Norm: string;
begin
  Norm := NormalizeLanguageCode(ALangCode);
  if Norm = SLangCodeZhCN then Result := 'Microsoft YaHei UI'
  else if Norm = SLangCodeZhTW then Result := 'Microsoft JhengHei UI'
  else if Norm = SLangCodeJaJP then Result := 'Yu Gothic UI'
  else if Norm = SLangCodeKoKR then Result := 'Malgun Gothic'
  else if Norm = SLangCodeThTH then Result := 'Leelawadee UI'
  else Result := 'Segoe UI';
end;

function GetStandard16LanguageInfos: TLanguageInfoArray;
  procedure Fill(Index: Integer; const Code, Name, Native: string; IsDef: Boolean);
  begin
    Result[Index].LangCode := Code;
    Result[Index].LangName := Name;
    Result[Index].NativeName := Native;
    Result[Index].FlagIcon := '';
    Result[Index].IsEnabled := True;
    Result[Index].IsDefault := IsDef;
  end;
begin
  SetLength(Result, 16);
  Fill(0,  'en-US', 'English (US)',          'English',            True);
  Fill(1,  'zh-CN', 'Chinese (Simplified)',  '简体中文',           False);
  Fill(2,  'zh-TW', 'Chinese (Traditional)', '繁體中文',           False);
  Fill(3,  'ja-JP', 'Japanese',              '日本語',             False);
  Fill(4,  'ko-KR', 'Korean',                '한국어',             False);
  Fill(5,  'de-DE', 'German',                'Deutsch',            False);
  Fill(6,  'fr-FR', 'French',                'Français',           False);
  Fill(7,  'es-ES', 'Spanish',               'Español',            False);
  Fill(8,  'it-IT', 'Italian',               'Italiano',           False);
  Fill(9,  'pt-BR', 'Portuguese (Brazil)',   'Português (Brasil)', False);
  Fill(10, 'ru-RU', 'Russian',               'Русский',            False);
  Fill(11, 'nl-NL', 'Dutch',                 'Nederlands',         False);
  Fill(12, 'pl-PL', 'Polish',                'Polski',             False);
  Fill(13, 'ar-SA', 'Arabic',                'العربية',            False);
  Fill(14, 'th-TH', 'Thai',                  'ไทย',                False);
  Fill(15, 'vi-VN', 'Vietnamese',            'Tiếng Việt',         False);
end;

function UnescapePackValue(const ARaw: string): string;
var
  I, Len: Integer;
  SB: TStringBuilder;
  NextCh: Char;
begin
  if Pos('\', ARaw) = 0 then
    Exit(ARaw);
  Len := Length(ARaw);
  SB := TStringBuilder.Create(Len);
  try
    I := 1;
    while I <= Len do
    begin
      if (ARaw[I] = '\') and (I < Len) then
      begin
        NextCh := ARaw[I + 1];
        case NextCh of
          'n': begin SB.Append(sLineBreak); Inc(I, 2); Continue; end;
          'r': begin Inc(I, 2); Continue; end;
          't': begin SB.Append(#9); Inc(I, 2); Continue; end;
          '\': begin SB.Append('\'); Inc(I, 2); Continue; end;
        end;
      end;
      SB.Append(ARaw[I]);
      Inc(I);
    end;
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

function IsRecognizedPackFileName(const AFileStem: string): Boolean;
var
  S, LowerS: string;
  I: Integer;
begin
  S := Trim(StringReplace(AFileStem, '_', '-', [rfReplaceAll]));
  for I := Low(DEEPBASE_STANDARD_16_LANGS) to High(DEEPBASE_STANDARD_16_LANGS) do
    if SameText(S, DEEPBASE_STANDARD_16_LANGS[I]) then
      Exit(True);
  LowerS := LowerCase(S);
  // Accept standard BCP-47 ll-CC stems for known languages (e.g. hi-IN, sv-SE, tr-TR, id-ID, en-GB)
  if (Length(LowerS) = 5) and (LowerS[3] = '-') then
  begin
    for I := Low(DEEPBASE_STANDARD_16_LANGS) to High(DEEPBASE_STANDARD_16_LANGS) do
      if LowerCase(Copy(DEEPBASE_STANDARD_16_LANGS[I], 1, 2)) = Copy(LowerS, 1, 2) then
        Exit(True);
  end;
  Result := False;
end;

{ TDeepBaseI18n }

function TDeepBaseI18n.GetCurrentLanguage: string;
begin
  FLock.Enter;
  try
    Result := FCurrentLanguage;
  finally
    FLock.Leave;
  end;
end;

procedure TDeepBaseI18n.SetCurrentLanguage(const Value: string);
var
  LChanged: Boolean;
begin
  FLock.Enter;
  try
    LChanged := FCurrentLanguage <> Value;
    FCurrentLanguage := Value;
  finally
    FLock.Leave;
  end;
  if LChanged then
    NotifyLanguageChanged;
end;

procedure TDeepBaseI18n.SetPackTranslation(const ALangCode, ASourceText, ATranslatedText: string);
var
  LBucket: TDictionary<string, string>;
begin
  if (ALangCode = '') or (ASourceText = '') then
    Exit;
  if not FPackTranslations.TryGetValue(ALangCode, LBucket) then
  begin
    LBucket := TDictionary<string, string>.Create;
    FPackTranslations.Add(ALangCode, LBucket);
  end;
  LBucket.AddOrSetValue(ASourceText, ATranslatedText);
end;

function TDeepBaseI18n.TryGetPackTranslation(const ASourceText, ALangCode: string; out AValue: string): Boolean;
var
  LBucket: TDictionary<string, string>;
begin
  AValue := '';
  if (ALangCode = '') or (ASourceText = '') then
    Exit(False);
  Result := FPackTranslations.TryGetValue(ALangCode, LBucket) and
            LBucket.TryGetValue(ASourceText, AValue) and
            (AValue <> '');
end;

procedure TDeepBaseI18n.ClearCacheUnlocked;
var
  LNode, LNext: TCacheNode;
begin
  LNode := FLRUHead.Next;
  while LNode <> FLRUTail do
  begin
    LNext := LNode.Next;
    LNode.Free;
    LNode := LNext;
  end;
  FLRUHead.Next := FLRUTail;
  FLRUTail.Prev := FLRUHead;
  FCache.Clear;
end;

constructor TDeepBaseI18n.Create(AConnection: TObject; ALock: TObject);
var
  LStorage: II18nStorage;
begin
  LStorage := TConnectionStorageFactory<II18nStorage>.Create(AConnection);
  if (LStorage = nil) and Assigned(AConnection) then
    raise EInvalidOperationException.Create(
      'No i18n storage factory registered for connection-backed constructor. ' +
      'Include DeepBase.Persistence.I18n.FireDAC or DeepBase.Persistence.Manager.FireDAC.');
  Create(LStorage, ALock);
  FConnection := AConnection;
end;

constructor TDeepBaseI18n.Create(const AStorage: II18nStorage; ALock: TObject);
begin
  inherited Create;
  FStorage := AStorage;
  FLock := TCriticalSection.Create;
  FCache := TDictionary<string, TCacheNode>.Create;
  FLanguageChangeListeners := TList<TNotifyEvent>.Create;
  FPackTranslations := TObjectDictionary<string, TDictionary<string, string>>.Create(
    [doOwnsValues], TIStringComparer.Ordinal);
  FCacheCapacity := DEFAULT_CACHE_CAPACITY;
  FCurrentLanguage := SDefaultLanguage;
  // Initialize LRU doubly-linked list sentinels
  FLRUHead := TCacheNode.Create;
  FLRUTail := TCacheNode.Create;
  FLRUHead.Next := FLRUTail;
  FLRUTail.Prev := FLRUHead;
end;

destructor TDeepBaseI18n.Destroy;
begin
  FreeAndNil(FLock);
  FreeAndNil(FLanguageChangeListeners);
  ClearLRUList;
  FreeAndNil(FCache);
  FreeAndNil(FPackTranslations);
  FLRUHead.Free;
  FLRUTail.Free;
  inherited;
end;

class procedure TDeepBaseI18n.SetConnectionStorageFactory(
  const AFactory: TFunc<TObject, II18nStorage>);
begin
  TConnectionStorageFactory<II18nStorage>.SetFactory(AFactory);
end;

procedure TDeepBaseI18n.SubscribeLanguageChange(AHandler: TNotifyEvent);
begin
  FLock.Enter;
  try
    if not FLanguageChangeListeners.Contains(AHandler) then
      FLanguageChangeListeners.Add(AHandler);
  finally
    FLock.Leave;
  end;
end;

procedure TDeepBaseI18n.UnsubscribeLanguageChange(AHandler: TNotifyEvent);
begin
  FLock.Enter;
  try
    FLanguageChangeListeners.Remove(AHandler);
  finally
    FLock.Leave;
  end;
end;

procedure TDeepBaseI18n.NotifyLanguageChanged;
var
  Handler: TNotifyEvent;
  Listeners: TArray<TNotifyEvent>;
  I: Integer;
begin
  // Copy listeners to avoid lock during notification
  FLock.Enter;
  try
    Listeners := FLanguageChangeListeners.ToArray;
  finally
    FLock.Leave;
  end;

  // Notify all multicast listeners
  for I := 0 to High(Listeners) do
  begin
    Handler := Listeners[I];
    if Assigned(Handler) then
      Handler(Self);
  end;

  // Also call the single-cast event for backward compatibility
  if Assigned(FOnLanguageChanged) then
    FOnLanguageChanged(Self);
end;

function TDeepBaseI18n.MakeCacheKey(const SourceText, LangCode: string): string;
begin
  Result := LangCode + #1 + SourceText;
end;

function TDeepBaseI18n.LoadLanguageFile(const AFilePath: string;
  const AExplicitLangCode: string): Integer;
var
  Ext, RawText, LangCode, FileStem, Line, Section, K, V: string;
  Lines: TArray<string>;
  I, EqPos: Integer;
  JVal, SubVal: TJSONValue;
  JObj, StringsObj: TJSONObject;
  Pair: TJSONPair;
  LoadedPairs: TList<TPair<string, string>>;
  Entry: TPair<string, string>;
begin
  Result := 0;
  if not TFile.Exists(AFilePath) then
    Exit;

  Ext := LowerCase(TPath.GetExtension(AFilePath));
  FileStem := TPath.GetFileNameWithoutExtension(AFilePath);
  LangCode := Trim(AExplicitLangCode);
  RawText := TFile.ReadAllText(AFilePath, TEncoding.UTF8);
  LoadedPairs := TList<TPair<string, string>>.Create;
  try
    if Ext = '.ini' then
    begin
      Lines := RawText.Replace(#13#10, #10).Replace(#13, #10).Split([#10]);
      Section := '';
      for I := 0 to High(Lines) do
      begin
        Line := Trim(Lines[I]);
        if (Line = '') or Line.StartsWith('#') or Line.StartsWith(';') then
          Continue;
        if Line.StartsWith('[') and Line.EndsWith(']') then
        begin
          Section := Trim(Copy(Line, 2, Length(Line) - 2));
          Continue;
        end;
        EqPos := Pos('=', Line);
        if EqPos <= 1 then
          Continue;
        K := Trim(Copy(Line, 1, EqPos - 1));
        V := UnescapePackValue(Copy(Line, EqPos + 1, MaxInt));
        if SameText(Section, 'Meta') then
        begin
          if (LangCode = '') and SameText(K, 'LanguageCode') then
            LangCode := Trim(V);
          Continue;
        end;
        if (K <> '') and (V <> '') then
          LoadedPairs.Add(TPair<string, string>.Create(K, V));
      end;
      if (LangCode = '') and IsRecognizedPackFileName(FileStem) then
        LangCode := FileStem;
    end
    else if Ext = '.json' then
    begin
      JVal := TJSONObject.ParseJSONValue(RawText);
      try
        if JVal is TJSONObject then
        begin
          JObj := TJSONObject(JVal);
          if (LangCode = '') and (JObj.GetValue('LanguageCode') <> nil) then
            LangCode := Trim(JObj.GetValue('LanguageCode').Value);
          if (LangCode = '') and (JObj.GetValue('meta') is TJSONObject) then
          begin
            SubVal := TJSONObject(JObj.GetValue('meta')).GetValue('LanguageCode');
            if SubVal <> nil then
              LangCode := Trim(SubVal.Value);
          end;
          if JObj.GetValue('strings') is TJSONObject then
            StringsObj := TJSONObject(JObj.GetValue('strings'))
          else
            StringsObj := JObj;
          for Pair in StringsObj do
          begin
            K := Pair.JsonString.Value;
            if SameText(K, 'meta') or SameText(K, 'LanguageCode') then
              Continue;
            if Pair.JsonValue is TJSONString then
            begin
              V := Pair.JsonValue.Value;
              if (K <> '') and (V <> '') then
                LoadedPairs.Add(TPair<string, string>.Create(K, V));
            end
            else if Pair.JsonValue is TJSONObject then
            begin
              for var SubPair in TJSONObject(Pair.JsonValue) do
                if SubPair.JsonValue is TJSONString then
                begin
                  V := SubPair.JsonValue.Value;
                  if (SubPair.JsonString.Value <> '') and (V <> '') then
                    LoadedPairs.Add(TPair<string, string>.Create(SubPair.JsonString.Value, V));
                end;
            end;
          end;
        end;
      finally
        JVal.Free;
      end;
      if (LangCode = '') and IsRecognizedPackFileName(FileStem) then
        LangCode := FileStem;
    end;

    if (LangCode = '') or (LoadedPairs.Count = 0) then
      Exit(0);

    LangCode := NormalizeLanguageCode(LangCode);
    FLock.Enter;
    try
      for Entry in LoadedPairs do
        SetPackTranslation(LangCode, Entry.Key, Entry.Value);
      ClearCacheUnlocked;
    finally
      FLock.Leave;
    end;
    Result := LoadedPairs.Count;
  finally
    LoadedPairs.Free;
  end;
end;

function TDeepBaseI18n.LoadLanguageDirectory(const ADirPath: string): Integer;
var
  Files: TArray<string>;
  F, Ext, Stem: string;
begin
  Result := 0;
  if (ADirPath = '') or (not TDirectory.Exists(ADirPath)) then
    Exit;

  Files := TDirectory.GetFiles(ADirPath);
  TArray.Sort<string>(Files);
  for F in Files do
  begin
    Ext := LowerCase(TPath.GetExtension(F));
    if (Ext <> '.ini') and (Ext <> '.json') then
      Continue;
    Stem := TPath.GetFileNameWithoutExtension(F);
    // Avoid parsing non-language config files like ui.ini / codes.ini / DeepCharset.ini
    if not IsRecognizedPackFileName(Stem) then
      Continue;
    Inc(Result, LoadLanguageFile(F, ''));
  end;
end;

function TDeepBaseI18n.LoadDefaultLanguagePacks(const ABaseDir: string): Integer;
var
  Root, Sub: string;
  Dirs: array[0..2] of string;
begin
  Result := 0;
  Root := Trim(ABaseDir);
  if Root = '' then
    Root := ExtractFilePath(ParamStr(0));
  if Root = '' then
    Exit;

  Dirs[0] := TPath.Combine(Root, 'langs');
  Dirs[1] := TPath.Combine(Root, 'i18n');
  Dirs[2] := TPath.Combine(Root, 'ini');
  for Sub in Dirs do
    if TDirectory.Exists(Sub) then
      Inc(Result, LoadLanguageDirectory(Sub));
end;

procedure TDeepBaseI18n.ClearCache;
begin
  FLock.Enter;
  try
    ClearCacheUnlocked;
  finally
    FLock.Leave;
  end;
end;

procedure TDeepBaseI18n.PreloadCache(const LangCode: string);
var
  Translations: TDictionary<string, string>;
  Pair: TPair<string, string>;
  CacheKey: string;
  LNode: TCacheNode;
  LExisting: TCacheNode;
begin
  if not Assigned(FStorage) then
    Exit;

  Translations := FStorage.ReadTranslations(LangCode);
  try
    FLock.Enter;
    try
      for Pair in Translations do
      begin
        CacheKey := MakeCacheKey(Pair.Key, LangCode);
        if FCache.TryGetValue(CacheKey, LExisting) then
        begin
          LExisting.Value := Pair.Value;
          LExisting.LastAccess := Now;
          LRUAccess(LExisting);
        end
        else
        begin
          EvictOldestIfNeeded;
          LNode := TCacheNode.Create;
          LNode.Key := CacheKey;
          LNode.Value := Pair.Value;
          LNode.LastAccess := Now;
          FCache.Add(CacheKey, LNode);
          LRUAdd(LNode);
        end;
      end;
    finally
      FLock.Leave;
    end;
  finally
    Translations.Free;
  end;
end;

procedure TDeepBaseI18n.EvictOldestIfNeeded;
var
  LNode: TCacheNode;
begin
  // Called within lock. O(1) eviction via LRU tail.
  while FCache.Count >= FCacheCapacity do
  begin
    // Evict least-recently used (node before tail sentinel)
    LNode := FLRUTail.Prev;
    if LNode = FLRUHead then
      Break;  // List empty (shouldn't happen if Count > 0)
    LRURemove(LNode);
    FCache.Remove(LNode.Key);
    LNode.Free;
  end;
end;

function TDeepBaseI18n.ReadFromDB(const SourceText, LangCode: string): string;
begin
  if Assigned(FStorage) then
    Result := FStorage.ReadTranslation(SourceText, LangCode)
  else
    Result := '';
end;

procedure TDeepBaseI18n.RecordMissingTranslation(const SourceText, LangCode: string);
begin
  // Record missing translation for later processing
  if not Assigned(FStorage) then
    Exit;

  try
    FStorage.RecordMissingTranslation(SourceText, LangCode);
  except
    on E: Exception do
    begin
      // 记录缺失翻译失败（非关键操作），使用OutputDebugString避免循环依赖
      {$IFDEF DEBUG}
      OutputDebugString(PChar('DeepBase.i18n RecordMissingTranslation failed: ' + E.Message));
      {$ENDIF}
    end;
  end;
end;

function TDeepBaseI18n.Translate(const Text: string): string;
begin
  Result := TranslateTo(Text, FCurrentLanguage);
end;

function TDeepBaseI18n.TranslateTo(const Text, LangCode: string): string;
var
  NormLang, CacheKey, PackVal: string;
  LNode: TCacheNode;
  CacheHit: Boolean;
begin
  NormLang := NormalizeLanguageCode(LangCode);
  CacheKey := MakeCacheKey(Text, NormLang);
  CacheHit := False;
  Result := '';

  // Tier 1a: fast in-memory LRU cache or loaded pack dictionary
  FLock.Enter;
  try
    if FCache.TryGetValue(CacheKey, LNode) then
    begin
      CacheHit := True;
      LNode.LastAccess := Now;
      LRUAccess(LNode);
      if LNode.Value <> '' then
        Result := LNode.Value;
    end
    else if TryGetPackTranslation(Text, LangCode, PackVal) or
            TryGetPackTranslation(Text, NormLang, PackVal) then
    begin
      CacheHit := True;
      Result := PackVal;
    end;
  finally
    FLock.Leave;
  end;

  if CacheHit and (Result <> '') then
    Exit;

  // English fast path: keep plain English literals O(1) without DB round-trips
  if SameText(NormLang, SLangCodeEnUS) then
  begin
    Result := Text;
    Exit;
  end;

  // Tier 1b: DB lookup for target language
  Result := ReadFromDB(Text, LangCode);
  if (Result = '') and (not SameText(LangCode, NormLang)) then
    Result := ReadFromDB(Text, NormLang);

  if Result <> '' then
  begin
    FLock.Enter;
    try
      if FCache.TryGetValue(CacheKey, LNode) then
      begin
        LNode.Value := Result;
        LNode.LastAccess := Now;
        LRURemove(LNode);
        LRUAdd(LNode);
      end
      else
      begin
        EvictOldestIfNeeded;
        LNode := TCacheNode.Create;
        LNode.Key := CacheKey;
        LNode.Value := Result;
        LNode.LastAccess := Now;
        FCache.Add(CacheKey, LNode);
        LRUAdd(LNode);
      end;
    finally
      FLock.Leave;
    end;
    Exit;
  end;

  // Tier 2: English fallback (pack -> DB) so missing translations stay readable
  FLock.Enter;
  try
    if TryGetPackTranslation(Text, SLangCodeEnUS, PackVal) then
      Result := PackVal;
  finally
    FLock.Leave;
  end;
  if Result = '' then
    Result := ReadFromDB(Text, SLangCodeEnUS);

  if Result <> '' then
    Exit;

  // Tier 3: Original text/key fallback (never blank or crashing)
  Result := Text;
  RecordMissingTranslation(Text, LangCode);
end;

function TDeepBaseI18n.TranslateFormat(const Text: string; const Args: array of const): string;
begin
  Result := Format(Translate(Text), Args);
end;

function TDeepBaseI18n.TranslatePlural(const Singular, Plural: string; Count: Integer): string;
var
  Forms: array of string;
  Selected: string;
begin
  // Use CLDR plural rules for proper localization
  SetLength(Forms, 2);
  Forms[0] := Translate(Singular);  // for 'one' category
  Forms[1] := Translate(Plural);    // for 'other' category

  Selected := PluralSelect(FCurrentLanguage, Count, Forms);
  Result := Format(Selected, [Count]);
end;

function TDeepBaseI18n.GetAvailableLanguages: TLanguageInfoArray;
begin
  SetLength(Result, 0);
  if Assigned(FStorage) then
  begin
    FLock.Enter;
    try
      Result := FStorage.ReadLanguages(False);
    finally
      FLock.Leave;
    end;
  end;
  if Length(Result) = 0 then
    Result := GetStandard16LanguageInfos;
end;

function TDeepBaseI18n.GetEnabledLanguages: TLanguageInfoArray;
begin
  SetLength(Result, 0);
  if Assigned(FStorage) then
  begin
    FLock.Enter;
    try
      Result := FStorage.ReadLanguages(True);
    finally
      FLock.Leave;
    end;
  end;
  if Length(Result) = 0 then
    Result := GetStandard16LanguageInfos;
end;

function TDeepBaseI18n.GetDefaultLanguage: string;
begin
  Result := 'en-US'; // Default to English
  if not Assigned(FStorage) then
    Exit;

  FLock.Enter;
  try
    Result := FStorage.ReadDefaultLanguage(Result);
  finally
    FLock.Leave;
  end;
end;

procedure TDeepBaseI18n.AddTranslation(const SourceText, LangCode, TranslatedText: string);
var
  CacheKey: string;
  LNode: TCacheNode;
  LExisting: TCacheNode;
begin
  FLock.Enter;
  try
    SetPackTranslation(LangCode, SourceText, TranslatedText);
    if Assigned(FStorage) then
      FStorage.UpsertTranslation(SourceText, LangCode, TranslatedText);

    // Update cache under normalized code so TranslateTo hits immediately
    CacheKey := MakeCacheKey(SourceText, NormalizeLanguageCode(LangCode));
    if FCache.TryGetValue(CacheKey, LExisting) then
    begin
      LExisting.Value := TranslatedText;
      LExisting.LastAccess := Now;
      LRUAccess(LExisting);
    end
    else
    begin
      EvictOldestIfNeeded;
      LNode := TCacheNode.Create;
      LNode.Key := CacheKey;
      LNode.Value := TranslatedText;
      LNode.LastAccess := Now;
      FCache.Add(CacheKey, LNode);
      LRUAdd(LNode);
    end;
  finally
    FLock.Leave;
  end;
end;

// BUG-003 FIX: 清理全局回调引用，防止循环引用导致内存泄漏
procedure TDeepBaseI18n.LRUAdd(const ANode: TCacheNode);
begin
  // Insert at head (most-recently-used end)
  ANode.Prev := FLRUHead;
  ANode.Next := FLRUHead.Next;
  FLRUHead.Next.Prev := ANode;
  FLRUHead.Next := ANode;
end;

procedure TDeepBaseI18n.LRURemove(const ANode: TCacheNode);
begin
  ANode.Prev.Next := ANode.Next;
  ANode.Next.Prev := ANode.Prev;
end;

procedure TDeepBaseI18n.LRUAccess(const ANode: TCacheNode);
begin
  // Move to head (most-recently-used end)
  LRURemove(ANode);
  LRUAdd(ANode);
end;

procedure TDeepBaseI18n.ClearLRUList;
var
  LNode: TCacheNode;
  LNext: TCacheNode;
begin
  LNode := FLRUHead.Next;
  while LNode <> FLRUTail do
  begin
    LNext := LNode.Next;
    LNode.Free;
    LNode := LNext;
  end;
  FLRUHead.Next := FLRUTail;
  FLRUTail.Prev := FLRUHead;
end;

initialization

finalization
  GTranslateCallback := nil;
  GLanguageCallback := nil;

end.
