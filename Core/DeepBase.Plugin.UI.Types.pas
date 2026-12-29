{ ============================================================================
  DeepBase.Plugin.UI.Types - Declarative Standard Plugin UI Protocol (dbp-ui/1)

  Pure RTL unit (DeepBaseCore.dpk, zero VCL/FMX/OS I/O dependencies).
  Defines:
  - Strict bounded JSON validator with duplicate-key rejection and max depth
  - Strict HTTP/HTTPS URL validator and query-value encoder
  - Strongly-typed dbp-ui/1 contracts (Form, Picker, Dialog, Toast, Patch,
    Event, Command/Setting/Permission metadata snapshots)
  - JSON serializers/parsers for return-driven host-rendered plugin UI
  ============================================================================ }

unit DeepBase.Plugin.UI.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.Generics.Collections,
  DeepBase.Plugin;

const
  DBP_UI_PROTOCOL_V1        = 'dbp-ui/1';
  DBP_MAX_MANIFEST_BYTES    = 256 * 1024;
  DBP_MAX_DATA_PLUGIN_BYTES = 128 * 1024;
  DBP_MAX_UI_RESPONSE_BYTES = 512 * 1024;
  DBP_MAX_JSON_DEPTH        = 16;
  DBP_MAX_FORM_FIELDS       = 32;
  DBP_MAX_PICKER_ITEMS      = 500;
  DBP_MAX_COMMANDS          = 32;
  DBP_MAX_SETTINGS          = 64;
  DBP_DEFAULT_DEBOUNCE_MS   = 80;
  DBP_MIN_DEBOUNCE_MS       = 40;
  DBP_MAX_DEBOUNCE_MS       = 500;

type
  TPluginUiTone = (putNeutral, putInfo, putSuccess, putWarning, putDanger);

  TPluginFormFieldKind = (
    pffText,
    pffMultiline,
    pffSelect,
    pffCheckbox,
    pffToggle,
    pffStatusBanner,
    pffReadonlyText
  );

  TPluginUiResponseKind = (purNone, purForm, purPicker, purDialog, purToast);

  TPluginCommandDef = record
    Id: string;
    Title: string;
    Description: string;
    DefaultHotkey: string;
    PrefillClipboard: Boolean;
    Permissions: TArray<string>;
  end;

  TPluginSettingDef = record
    Key: string;
    LabelText: string;
    FieldType: string; // 'text' | 'password' | 'select' | 'checkbox' | 'toggle' | 'number'
    DefaultValue: string;
    Options: TArray<string>;
    Required: Boolean;
  end;

  /// <summary>Immutable snapshot of plugin UI metadata (commands, settings, permissions).</summary>
  TPluginUiMetaSnapshot = record
    PluginID: TGUID;
    Name: string;
    Version: string;
    Description: string;
    LoadKindStr: string;
    Permissions: TArray<string>;
    Commands: TArray<TPluginCommandDef>;
    Settings: TArray<TPluginSettingDef>;
    HasUiProtocol: Boolean;
  end;

  TPluginFormField = record
    Id: string;
    Kind: TPluginFormFieldKind;
    LabelText: string;
    Value: string;
    Placeholder: string;
    Options: TArray<string>;
    Tone: TPluginUiTone;
    MaxLength: Integer;
    Required: Boolean;
    Autofocus: Boolean;
    OnChange: Boolean;
    AllowAutoOverride: Boolean;
    Enabled: Boolean;
    Visible: Boolean;
  end;

  TPluginFormSpec = record
    SessionId: string;
    Title: string;
    Subtitle: string;
    SubmitText: string;
    CancelText: string;
    TopMost: Boolean;
    RestoreFocus: Boolean;
    DebounceMs: Integer;
    SubmitEnabled: Boolean;
    Fields: TArray<TPluginFormField>;
  end;

  TPluginPickerItem = record
    Id: string;
    Title: string;
    Subtitle: string;
    Badge: string;
    Tone: TPluginUiTone;
    Payload: string;
  end;

  TPluginPickerSpec = record
    SessionId: string;
    Title: string;
    Placeholder: string;
    TopMost: Boolean;
    RestoreFocus: Boolean;
    LiveSearch: Boolean;
    DebounceMs: Integer;
    Items: TArray<TPluginPickerItem>;
  end;

  TPluginDialogSpec = record
    SessionId: string;
    Title: string;
    Message: string;
    BoundaryNotice: string;
    ConfirmText: string;
    CancelText: string;
    Tone: TPluginUiTone;
    IsConfirm: Boolean;
  end;

  TPluginToastSpec = record
    Tone: TPluginUiTone;
    Title: string;
    Text: string;
    DurationMs: Integer;
  end;

  TPluginFieldPatch = record
    Id: string;
    HasValue: Boolean;
    Value: string;
    HasTone: Boolean;
    Tone: TPluginUiTone;
    HasText: Boolean;
    Text: string;
    HasEnabled: Boolean;
    Enabled: Boolean;
    HasVisible: Boolean;
    Visible: Boolean;
    HasOptions: Boolean;
    Options: TArray<string>;
  end;

  TPluginUiPatch = record
    HasSubmitEnabled: Boolean;
    SubmitEnabled: Boolean;
    HasSubmitText: Boolean;
    SubmitText: string;
    Fields: TArray<TPluginFieldPatch>;
    HasPickerItems: Boolean;
    PickerItems: TArray<TPluginPickerItem>;
  end;

  TPluginUiResponse = record
    Ok: Boolean;
    Error: string;
    UiKind: TPluginUiResponseKind;
    Form: TPluginFormSpec;
    Picker: TPluginPickerSpec;
    Dialog: TPluginDialogSpec;
    HasToast: Boolean;
    Toast: TPluginToastSpec;
    HasPatch: Boolean;
    Patch: TPluginUiPatch;
    CloseWindow: Boolean;
  end;

  TPluginNameValue = record
    Name: string;
    Value: string;
  end;

  TPluginUiEvent = record
    RequestId: UInt64;
    SessionId: string;
    CommandId: string;
    EventType: string; // 'change' | 'submit' | 'search' | 'select' | 'confirm' | 'cancel'
    Seq: UInt64;
    ChangedField: string;
    SelectedItemId: string;
    SearchQuery: string;
    Values: TArray<TPluginNameValue>;
    DirtyFields: TArray<string>;
  end;

function PluginLoadKindToStr(AKind: TPluginLoadKind): string;
function StrToPluginUiTone(const S: string): TPluginUiTone;
function PluginUiToneToStr(ATone: TPluginUiTone): string;
function StrToPluginFormFieldKind(const S: string; out AKind: TPluginFormFieldKind): Boolean;
function PluginFormFieldKindToStr(AKind: TPluginFormFieldKind): string;
function ClampDebounceMs(AMs: Integer): Integer;
function IsValidPluginIdentifier(const AId: string): Boolean;
function ValidateSafeHttpUrl(const AUrl: string; out AError: string): Boolean;
function UrlEncodeQueryValue(const AText: string): string;

/// <summary>
/// Strict JSON structural gate: enforces UTF-8 byte cap, max nesting depth,
/// and rejects duplicate keys inside any JSON object before downstream parsing.
/// </summary>
function ValidateJsonStrict(const AJsonText: string; AMaxBytes, AMaxDepth: Integer;
  out AError: string): Boolean;

function ParsePluginUiMetaFromJson(const AJsonText: string; const APluginID: TGUID;
  ALoadKind: TPluginLoadKind; out AMeta: TPluginUiMetaSnapshot; out AError: string): Boolean;

function BuildCommandRunRequestJson(ARequestId: UInt64; const ASessionId, ACommandId,
  AClipboardText: string; AIncludeClipboard: Boolean): string;

function BuildUiEventRequestJson(const AEvent: TPluginUiEvent): string;

function ParsePluginUiResponseJson(const AJsonText: string; out AResp: TPluginUiResponse;
  out AError: string): Boolean;

implementation

uses
  System.Math,
  System.NetEncoding;

function PluginLoadKindToStr(AKind: TPluginLoadKind): string;
begin
  case AKind of
    plkExternalBpl: Result := 'bpl';
    plkBuiltin:     Result := 'builtin';
    plkExternalDll: Result := 'dll';
    plkDataJson:    Result := 'data_json';
  else
    Result := 'unknown';
  end;
end;

function StrToPluginUiTone(const S: string): TPluginUiTone;
var
  L: string;
begin
  L := LowerCase(Trim(S));
  if L = 'info' then
    Result := putInfo
  else if L = 'success' then
    Result := putSuccess
  else if (L = 'warning') or (L = 'warn') then
    Result := putWarning
  else if (L = 'danger') or (L = 'error') then
    Result := putDanger
  else
    Result := putNeutral;
end;

function PluginUiToneToStr(ATone: TPluginUiTone): string;
begin
  case ATone of
    putInfo:    Result := 'info';
    putSuccess: Result := 'success';
    putWarning: Result := 'warning';
    putDanger:  Result := 'danger';
  else
    Result := 'neutral';
  end;
end;

function StrToPluginFormFieldKind(const S: string; out AKind: TPluginFormFieldKind): Boolean;
var
  L: string;
begin
  L := LowerCase(Trim(S));
  Result := True;
  if L = 'text' then
    AKind := pffText
  else if L = 'multiline' then
    AKind := pffMultiline
  else if L = 'select' then
    AKind := pffSelect
  else if L = 'checkbox' then
    AKind := pffCheckbox
  else if L = 'toggle' then
    AKind := pffToggle
  else if L = 'status_banner' then
    AKind := pffStatusBanner
  else if L = 'readonly_text' then
    AKind := pffReadonlyText
  else
  begin
    AKind := pffText;
    Result := False;
  end;
end;

function PluginFormFieldKindToStr(AKind: TPluginFormFieldKind): string;
begin
  case AKind of
    pffText:         Result := 'text';
    pffMultiline:    Result := 'multiline';
    pffSelect:       Result := 'select';
    pffCheckbox:     Result := 'checkbox';
    pffToggle:       Result := 'toggle';
    pffStatusBanner: Result := 'status_banner';
    pffReadonlyText: Result := 'readonly_text';
  else
    Result := 'text';
  end;
end;

function ClampDebounceMs(AMs: Integer): Integer;
begin
  if AMs <= 0 then
    Exit(DBP_DEFAULT_DEBOUNCE_MS);
  if AMs < DBP_MIN_DEBOUNCE_MS then
    Exit(DBP_MIN_DEBOUNCE_MS);
  if AMs > DBP_MAX_DEBOUNCE_MS then
    Exit(DBP_MAX_DEBOUNCE_MS);
  Result := AMs;
end;

function IsValidPluginIdentifier(const AId: string): Boolean;
var
  I: Integer;
  Ch: Char;
begin
  if (Length(AId) = 0) or (Length(AId) > 64) then
    Exit(False);
  for I := 1 to Length(AId) do
  begin
    Ch := AId[I];
    if not (((Ch >= 'a') and (Ch <= 'z')) or
            ((Ch >= 'A') and (Ch <= 'Z')) or
            ((Ch >= '0') and (Ch <= '9')) or
            (Ch = '_') or (Ch = '.') or (Ch = '-') or (Ch = ':')) then
      Exit(False);
  end;
  Result := True;
end;

function ValidateSafeHttpUrl(const AUrl: string; out AError: string): Boolean;
var
  S, LowerS, Rest, Authority, HostPart, PortStr: string;
  I, SlashPos, QPos, HashPos, EndAuth, ColonPos, PortNum: Integer;
  Ch: Char;
begin
  Result := False;
  AError := '';
  S := AUrl;
  if S = '' then
  begin
    AError := 'URL must not be empty';
    Exit;
  end;
  if Length(S) > 4096 then
  begin
    AError := 'URL exceeds maximum length (4096)';
    Exit;
  end;

  for I := 1 to Length(S) do
  begin
    Ch := S[I];
    if (Ord(Ch) <= 32) or (Ord(Ch) = 127) then
    begin
      AError := 'URL contains disallowed whitespace or control characters';
      Exit;
    end;
  end;

  LowerS := LowerCase(S);
  if LowerS.StartsWith('https://') then
    Rest := S.Substring(8)
  else if LowerS.StartsWith('http://') then
    Rest := S.Substring(7)
  else
  begin
    AError := 'Only http:// and https:// URLs are allowed';
    Exit;
  end;

  EndAuth := Length(Rest) + 1;
  SlashPos := Pos('/', Rest);
  if (SlashPos > 0) and (SlashPos < EndAuth) then
    EndAuth := SlashPos;
  QPos := Pos('?', Rest);
  if (QPos > 0) and (QPos < EndAuth) then
    EndAuth := QPos;
  HashPos := Pos('#', Rest);
  if (HashPos > 0) and (HashPos < EndAuth) then
    EndAuth := HashPos;

  Authority := Copy(Rest, 1, EndAuth - 1);
  if Authority = '' then
  begin
    AError := 'URL host is empty';
    Exit;
  end;
  if Pos('@', Authority) > 0 then
  begin
    AError := 'URL userinfo (@) is disallowed';
    Exit;
  end;

  // Separate optional port (supporting IPv6 bracketed hosts)
  if Authority[1] = '[' then
  begin
    ColonPos := Pos(']', Authority);
    if ColonPos <= 2 then
    begin
      AError := 'Malformed IPv6 host in URL';
      Exit;
    end;
    HostPart := Copy(Authority, 1, ColonPos);
    if ColonPos < Length(Authority) then
    begin
      if Authority[ColonPos + 1] <> ':' then
      begin
        AError := 'Malformed IPv6 authority in URL';
        Exit;
      end;
      PortStr := Copy(Authority, ColonPos + 2, MaxInt);
    end
    else
      PortStr := '';
  end
  else
  begin
    ColonPos := Pos(':', Authority);
    if ColonPos > 0 then
    begin
      HostPart := Copy(Authority, 1, ColonPos - 1);
      PortStr := Copy(Authority, ColonPos + 1, MaxInt);
    end
    else
    begin
      HostPart := Authority;
      PortStr := '';
    end;
  end;

  if HostPart = '' then
  begin
    AError := 'URL host is empty';
    Exit;
  end;

  for I := 1 to Length(HostPart) do
  begin
    Ch := HostPart[I];
    if not (((Ch >= 'a') and (Ch <= 'z')) or
            ((Ch >= 'A') and (Ch <= 'Z')) or
            ((Ch >= '0') and (Ch <= '9')) or
            (Ch = '.') or (Ch = '-') or (Ch = '[') or (Ch = ']') or (Ch = ':')) then
    begin
      AError := 'URL host contains illegal characters';
      Exit;
    end;
  end;

  if PortStr <> '' then
  begin
    if (not TryStrToInt(PortStr, PortNum)) or (PortNum < 1) or (PortNum > 65535) then
    begin
      AError := 'Invalid URL port number';
      Exit;
    end;
  end;

  Result := True;
end;

function UrlEncodeQueryValue(const AText: string): string;
var
  LBytes: TBytes;
  LSB: TStringBuilder;
  B: Byte;
begin
  if AText = '' then
    Exit('');
  LBytes := TEncoding.UTF8.GetBytes(AText);
  LSB := TStringBuilder.Create(Length(LBytes) * 3);
  try
    for B in LBytes do
    begin
      if ((B >= Ord('A')) and (B <= Ord('Z'))) or
         ((B >= Ord('a')) and (B <= Ord('z'))) or
         ((B >= Ord('0')) and (B <= Ord('9'))) or
         (B = Ord('-')) or (B = Ord('_')) or (B = Ord('.')) or (B = Ord('~')) then
        LSB.Append(Char(B))
      else
        LSB.AppendFormat('%%%2.2X', [B]);
    end;
    Result := LSB.ToString;
  finally
    LSB.Free;
  end;
end;

function ValidateJsonStrict(const AJsonText: string; AMaxBytes, AMaxDepth: Integer;
  out AError: string): Boolean;
type
  TContainerKind = (ckObject, ckArray);
  TJsonFrame = record
    Kind: TContainerKind;
    ExpectKeyOrEnd: Boolean;
    ExpectColon: Boolean;
    ExpectValue: Boolean;
    ExpectCommaOrEnd: Boolean;
    Keys: TDictionary<string, Boolean>;
  end;
var
  LUtf8Len, LPos, LLen, LDepth: Integer;
  LStack: array of TJsonFrame;
  LCh: Char;
  LStr: string;

  procedure SkipWs;
  begin
    while (LPos <= LLen) and CharInSet(AJsonText[LPos], [' ', #9, #10, #13]) do
      Inc(LPos);
  end;

  function ParseJsonString(out ADecoded: string): Boolean;
  var
    LSB: TStringBuilder;
    LEsc: Char;
    LHex: string;
    LCode: Integer;
  begin
    Result := False;
    ADecoded := '';
    if (LPos > LLen) or (AJsonText[LPos] <> '"') then
      Exit;
    Inc(LPos);
    LSB := TStringBuilder.Create;
    try
      while LPos <= LLen do
      begin
        if AJsonText[LPos] = '"' then
        begin
          Inc(LPos);
          ADecoded := LSB.ToString;
          Exit(True);
        end;
        if Ord(AJsonText[LPos]) < $20 then
        begin
          AError := 'Unescaped control character in JSON string';
          Exit;
        end;
        if AJsonText[LPos] = '\' then
        begin
          Inc(LPos);
          if LPos > LLen then
          begin
            AError := 'Unterminated escape sequence in JSON string';
            Exit;
          end;
          LEsc := AJsonText[LPos];
          Inc(LPos);
          case LEsc of
            '"': LSB.Append('"');
            '\': LSB.Append('\');
            '/': LSB.Append('/');
            'b': LSB.Append(#8);
            'f': LSB.Append(#12);
            'n': LSB.Append(#10);
            'r': LSB.Append(#13);
            't': LSB.Append(#9);
            'u':
              begin
                if LPos + 3 > LLen then
                begin
                  AError := 'Incomplete \u escape in JSON string';
                  Exit;
                end;
                LHex := Copy(AJsonText, LPos, 4);
                Inc(LPos, 4);
                if not TryStrToInt('$' + LHex, LCode) then
                begin
                  AError := 'Invalid \u hex escape in JSON string';
                  Exit;
                end;
                LSB.Append(Char(LCode));
              end;
          else
            AError := 'Invalid escape sequence in JSON string';
            Exit;
          end;
        end
        else
        begin
          LSB.Append(AJsonText[LPos]);
          Inc(LPos);
        end;
      end;
      AError := 'Unterminated JSON string';
    finally
      LSB.Free;
    end;
  end;

  function SkipLiteralOrNumber: Boolean;
  begin
    Result := False;
    if Copy(AJsonText, LPos, 4) = 'true' then
    begin
      Inc(LPos, 4);
      Exit(True);
    end;
    if Copy(AJsonText, LPos, 5) = 'false' then
    begin
      Inc(LPos, 5);
      Exit(True);
    end;
    if Copy(AJsonText, LPos, 4) = 'null' then
    begin
      Inc(LPos, 4);
      Exit(True);
    end;
    if CharInSet(AJsonText[LPos], ['-', '0'..'9']) then
    begin
      while (LPos <= LLen) and CharInSet(AJsonText[LPos], ['-', '+', '0'..'9', '.', 'e', 'E']) do
        Inc(LPos);
      Exit(True);
    end;
    AError := Format('Unexpected JSON token at offset %d', [LPos]);
  end;

  function PushFrame(AKind: TContainerKind): Boolean;
  begin
    if LDepth >= AMaxDepth then
    begin
      AError := Format('JSON nesting depth exceeds limit (%d)', [AMaxDepth]);
      Exit(False);
    end;
    Inc(LDepth);
    SetLength(LStack, LDepth);
    LStack[LDepth - 1].Kind := AKind;
    LStack[LDepth - 1].ExpectKeyOrEnd := (AKind = ckObject);
    LStack[LDepth - 1].ExpectColon := False;
    LStack[LDepth - 1].ExpectValue := (AKind = ckArray);
    LStack[LDepth - 1].ExpectCommaOrEnd := False;
    if AKind = ckObject then
      LStack[LDepth - 1].Keys := TDictionary<string, Boolean>.Create
    else
      LStack[LDepth - 1].Keys := nil;
    Result := True;
  end;

  procedure PopFrame;
  begin
    if LDepth > 0 then
    begin
      FreeAndNil(LStack[LDepth - 1].Keys);
      Dec(LDepth);
      SetLength(LStack, LDepth);
    end;
  end;

  procedure MarkValueCompleted;
  begin
    if LDepth > 0 then
    begin
      LStack[LDepth - 1].ExpectValue := False;
      LStack[LDepth - 1].ExpectKeyOrEnd := False;
      LStack[LDepth - 1].ExpectCommaOrEnd := True;
    end;
  end;

var
  LTopIdx: Integer;
  LRootValueDone: Boolean;
begin
  Result := False;
  AError := '';
  if AJsonText = '' then
  begin
    AError := 'JSON input is empty';
    Exit;
  end;

  LUtf8Len := TEncoding.UTF8.GetByteCount(AJsonText);
  if (AMaxBytes > 0) and (LUtf8Len > AMaxBytes) then
  begin
    AError := Format('JSON size (%d bytes) exceeds limit (%d bytes)', [LUtf8Len, AMaxBytes]);
    Exit;
  end;

  LLen := Length(AJsonText);
  LPos := 1;
  LDepth := 0;
  SetLength(LStack, 0);
  LRootValueDone := False;

  try
    SkipWs;
    while LPos <= LLen do
    begin
      SkipWs;
      if LPos > LLen then
        Break;

      if LDepth = 0 then
      begin
        if LRootValueDone then
        begin
          AError := 'Unexpected trailing tokens after root JSON value';
          Exit;
        end;
        LCh := AJsonText[LPos];
        if LCh = '{' then
        begin
          Inc(LPos);
          if not PushFrame(ckObject) then
            Exit;
        end
        else if LCh = '[' then
        begin
          Inc(LPos);
          if not PushFrame(ckArray) then
            Exit;
        end
        else if LCh = '"' then
        begin
          if not ParseJsonString(LStr) then
            Exit;
          LRootValueDone := True;
        end
        else
        begin
          if not SkipLiteralOrNumber then
            Exit;
          LRootValueDone := True;
        end;
        Continue;
      end;

      LTopIdx := LDepth - 1;
      LCh := AJsonText[LPos];

      if LStack[LTopIdx].Kind = ckObject then
      begin
        if LStack[LTopIdx].ExpectKeyOrEnd then
        begin
          if LCh = '}' then
          begin
            Inc(LPos);
            PopFrame;
            if LDepth = 0 then
              LRootValueDone := True
            else
              MarkValueCompleted;
            Continue;
          end;
          if LCh <> '"' then
          begin
            AError := Format('Expected object key string at offset %d', [LPos]);
            Exit;
          end;
          if not ParseJsonString(LStr) then
            Exit;
          if LStack[LTopIdx].Keys.ContainsKey(LStr) then
          begin
            AError := Format('Duplicate JSON key detected: "%s"', [LStr]);
            Exit;
          end;
          LStack[LTopIdx].Keys.Add(LStr, True);
          LStack[LTopIdx].ExpectKeyOrEnd := False;
          LStack[LTopIdx].ExpectColon := True;
          Continue;
        end;

        if LStack[LTopIdx].ExpectColon then
        begin
          if LCh <> ':' then
          begin
            AError := Format('Expected ":" after object key at offset %d', [LPos]);
            Exit;
          end;
          Inc(LPos);
          LStack[LTopIdx].ExpectColon := False;
          LStack[LTopIdx].ExpectValue := True;
          Continue;
        end;

        if LStack[LTopIdx].ExpectCommaOrEnd then
        begin
          if LCh = ',' then
          begin
            Inc(LPos);
            LStack[LTopIdx].ExpectCommaOrEnd := False;
            LStack[LTopIdx].ExpectKeyOrEnd := True;
            // Disallow trailing comma before '}'
            SkipWs;
            if (LPos <= LLen) and (AJsonText[LPos] = '}') then
            begin
              AError := 'Trailing comma in JSON object';
              Exit;
            end;
            Continue;
          end
          else if LCh = '}' then
          begin
            Inc(LPos);
            PopFrame;
            if LDepth = 0 then
              LRootValueDone := True
            else
              MarkValueCompleted;
            Continue;
          end
          else
          begin
            AError := Format('Expected "," or "}" in JSON object at offset %d', [LPos]);
            Exit;
          end;
        end;
      end
      else // ckArray
      begin
        if LStack[LTopIdx].ExpectValue and (LCh = ']') then
        begin
          Inc(LPos);
          PopFrame;
          if LDepth = 0 then
            LRootValueDone := True
          else
            MarkValueCompleted;
          Continue;
        end;

        if LStack[LTopIdx].ExpectCommaOrEnd then
        begin
          if LCh = ',' then
          begin
            Inc(LPos);
            LStack[LTopIdx].ExpectCommaOrEnd := False;
            LStack[LTopIdx].ExpectValue := True;
            SkipWs;
            if (LPos <= LLen) and (AJsonText[LPos] = ']') then
            begin
              AError := 'Trailing comma in JSON array';
              Exit;
            end;
            Continue;
          end
          else if LCh = ']' then
          begin
            Inc(LPos);
            PopFrame;
            if LDepth = 0 then
              LRootValueDone := True
            else
              MarkValueCompleted;
            Continue;
          end
          else
          begin
            AError := Format('Expected "," or "]" in JSON array at offset %d', [LPos]);
            Exit;
          end;
        end;
      end;

      // Expecting a value inside current object or array
      if not LStack[LTopIdx].ExpectValue then
      begin
        AError := Format('Unexpected token at offset %d', [LPos]);
        Exit;
      end;

      if LCh = '{' then
      begin
        Inc(LPos);
        if not PushFrame(ckObject) then
          Exit;
      end
      else if LCh = '[' then
      begin
        Inc(LPos);
        if not PushFrame(ckArray) then
          Exit;
      end
      else if LCh = '"' then
      begin
        if not ParseJsonString(LStr) then
          Exit;
        MarkValueCompleted;
      end
      else
      begin
        if not SkipLiteralOrNumber then
          Exit;
        MarkValueCompleted;
      end;
    end;

    if LDepth <> 0 then
    begin
      AError := 'Unclosed JSON object or array';
      Exit;
    end;
    if not LRootValueDone then
    begin
      AError := 'Empty JSON document';
      Exit;
    end;
    Result := True;
  finally
    while LDepth > 0 do
      PopFrame;
  end;
end;

function ReadStringArray(AObj: TJSONObject; const AKey: string; AMaxCount: Integer): TArray<string>;
var
  LVal: TJSONValue;
  LArr: TJSONArray;
  I, LCount: Integer;
begin
  SetLength(Result, 0);
  if AObj = nil then
    Exit;
  LVal := AObj.GetValue(AKey);
  if not (LVal is TJSONArray) then
    Exit;
  LArr := TJSONArray(LVal);
  LCount := Min(LArr.Count, AMaxCount);
  SetLength(Result, LCount);
  for I := 0 to LCount - 1 do
    Result[I] := LArr.Items[I].Value;
end;

function ParsePluginUiMetaFromJson(const AJsonText: string; const APluginID: TGUID;
  ALoadKind: TPluginLoadKind; out AMeta: TPluginUiMetaSnapshot; out AError: string): Boolean;
var
  LRootVal, LCmdsVal, LSetsVal: TJSONValue;
  LRoot, LItem: TJSONObject;
  LArr: TJSONArray;
  I: Integer;
  LCmd: TPluginCommandDef;
  LSet: TPluginSettingDef;
  LProtocol: string;
begin
  Result := False;
  AError := '';
  AMeta := Default(TPluginUiMetaSnapshot);
  AMeta.PluginID := APluginID;
  AMeta.LoadKindStr := PluginLoadKindToStr(ALoadKind);

  if Trim(AJsonText) = '' then
    Exit(True);

  if not ValidateJsonStrict(AJsonText, DBP_MAX_DATA_PLUGIN_BYTES, DBP_MAX_JSON_DEPTH, AError) then
    Exit;

  LRootVal := TJSONObject.ParseJSONValue(AJsonText);
  if not (LRootVal is TJSONObject) then
  begin
    LRootVal.Free;
    AError := 'Plugin metadata must be a JSON object';
    Exit;
  end;

  try
    LRoot := TJSONObject(LRootVal);
    LRoot.TryGetValue<string>('name', AMeta.Name);
    LRoot.TryGetValue<string>('version', AMeta.Version);
    LRoot.TryGetValue<string>('description', AMeta.Description);
    AMeta.Permissions := ReadStringArray(LRoot, 'permissions', 32);

    LProtocol := '';
    LRoot.TryGetValue<string>('ui_protocol', LProtocol);
    AMeta.HasUiProtocol := SameText(LProtocol, DBP_UI_PROTOCOL_V1);

    LCmdsVal := LRoot.GetValue('commands');
    if LCmdsVal is TJSONArray then
    begin
      LArr := TJSONArray(LCmdsVal);
      if LArr.Count > DBP_MAX_COMMANDS then
      begin
        AError := Format('Plugin commands exceed limit (%d)', [DBP_MAX_COMMANDS]);
        Exit;
      end;
      SetLength(AMeta.Commands, 0);
      for I := 0 to LArr.Count - 1 do
      begin
        if not (LArr.Items[I] is TJSONObject) then
          Continue;
        LItem := TJSONObject(LArr.Items[I]);
        LCmd := Default(TPluginCommandDef);
        LItem.TryGetValue<string>('id', LCmd.Id);
        if not IsValidPluginIdentifier(LCmd.Id) then
        begin
          AError := 'Invalid plugin command id: ' + LCmd.Id;
          Exit;
        end;
        LItem.TryGetValue<string>('title', LCmd.Title);
        if LCmd.Title = '' then
          LCmd.Title := LCmd.Id;
        LItem.TryGetValue<string>('description', LCmd.Description);
        LItem.TryGetValue<string>('default_hotkey', LCmd.DefaultHotkey);
        LItem.TryGetValue<Boolean>('prefill_clipboard', LCmd.PrefillClipboard);
        LCmd.Permissions := ReadStringArray(LItem, 'permissions', 16);
        AMeta.Commands := AMeta.Commands + [LCmd];
      end;
      if Length(AMeta.Commands) > 0 then
        AMeta.HasUiProtocol := True;
    end;

    LSetsVal := LRoot.GetValue('settings');
    if LSetsVal is TJSONArray then
    begin
      LArr := TJSONArray(LSetsVal);
      if LArr.Count > DBP_MAX_SETTINGS then
      begin
        AError := Format('Plugin settings exceed limit (%d)', [DBP_MAX_SETTINGS]);
        Exit;
      end;
      SetLength(AMeta.Settings, 0);
      for I := 0 to LArr.Count - 1 do
      begin
        if not (LArr.Items[I] is TJSONObject) then
          Continue;
        LItem := TJSONObject(LArr.Items[I]);
        LSet := Default(TPluginSettingDef);
        LItem.TryGetValue<string>('key', LSet.Key);
        if not IsValidPluginIdentifier(LSet.Key) then
        begin
          AError := 'Invalid plugin setting key: ' + LSet.Key;
          Exit;
        end;
        LItem.TryGetValue<string>('label', LSet.LabelText);
        if LSet.LabelText = '' then
          LSet.LabelText := LSet.Key;
        LItem.TryGetValue<string>('type', LSet.FieldType);
        if LSet.FieldType = '' then
          LSet.FieldType := 'text';
        LItem.TryGetValue<string>('default', LSet.DefaultValue);
        LItem.TryGetValue<Boolean>('required', LSet.Required);
        LSet.Options := ReadStringArray(LItem, 'options', 64);
        AMeta.Settings := AMeta.Settings + [LSet];
      end;
    end;

    Result := True;
  finally
    LRootVal.Free;
  end;
end;

function BuildCommandRunRequestJson(ARequestId: UInt64; const ASessionId, ACommandId,
  AClipboardText: string; AIncludeClipboard: Boolean): string;
var
  LRoot, LCtx: TJSONObject;
begin
  LRoot := TJSONObject.Create;
  try
    LRoot.AddPair('protocol', DBP_UI_PROTOCOL_V1);
    LRoot.AddPair('request_id', TJSONNumber.Create(Int64(ARequestId)));
    LRoot.AddPair('action', 'command.run');
    LRoot.AddPair('session_id', ASessionId);
    LRoot.AddPair('command_id', ACommandId);
    LCtx := TJSONObject.Create;
    if AIncludeClipboard then
      LCtx.AddPair('clipboard', AClipboardText);
    LRoot.AddPair('context', LCtx);
    Result := LRoot.ToJSON;
  finally
    LRoot.Free;
  end;
end;

function BuildUiEventRequestJson(const AEvent: TPluginUiEvent): string;
var
  LRoot, LVals: TJSONObject;
  LDirty: TJSONArray;
  LPair: TPluginNameValue;
  LS: string;
begin
  LRoot := TJSONObject.Create;
  try
    LRoot.AddPair('protocol', DBP_UI_PROTOCOL_V1);
    LRoot.AddPair('request_id', TJSONNumber.Create(Int64(AEvent.RequestId)));
    LRoot.AddPair('action', 'ui.event');
    LRoot.AddPair('session_id', AEvent.SessionId);
    if AEvent.CommandId <> '' then
      LRoot.AddPair('command_id', AEvent.CommandId);
    LRoot.AddPair('event', AEvent.EventType);
    LRoot.AddPair('seq', TJSONNumber.Create(Int64(AEvent.Seq)));
    if AEvent.ChangedField <> '' then
      LRoot.AddPair('changed_field', AEvent.ChangedField);
    if AEvent.SelectedItemId <> '' then
      LRoot.AddPair('selected_item_id', AEvent.SelectedItemId);
    if AEvent.SearchQuery <> '' then
      LRoot.AddPair('search_query', AEvent.SearchQuery);

    LVals := TJSONObject.Create;
    for LPair in AEvent.Values do
      LVals.AddPair(LPair.Name, LPair.Value);
    LRoot.AddPair('values', LVals);

    LDirty := TJSONArray.Create;
    for LS in AEvent.DirtyFields do
      LDirty.Add(LS);
    LRoot.AddPair('dirty_fields', LDirty);

    Result := LRoot.ToJSON;
  finally
    LRoot.Free;
  end;
end;

function ParsePickerItems(AObj: TJSONObject; const AKey: string;
  out AItems: TArray<TPluginPickerItem>; out AError: string): Boolean;
var
  LVal: TJSONValue;
  LArr: TJSONArray;
  LItemObj: TJSONObject;
  LItem: TPluginPickerItem;
  I: Integer;
  LToneStr: string;
begin
  Result := True;
  AError := '';
  SetLength(AItems, 0);
  LVal := AObj.GetValue(AKey);
  if not (LVal is TJSONArray) then
    Exit;
  LArr := TJSONArray(LVal);
  if LArr.Count > DBP_MAX_PICKER_ITEMS then
  begin
    AError := Format('Picker items exceed limit (%d)', [DBP_MAX_PICKER_ITEMS]);
    Exit(False);
  end;
  SetLength(AItems, 0);
  for I := 0 to LArr.Count - 1 do
  begin
    if not (LArr.Items[I] is TJSONObject) then
      Continue;
    LItemObj := TJSONObject(LArr.Items[I]);
    LItem := Default(TPluginPickerItem);
    LItemObj.TryGetValue<string>('id', LItem.Id);
    LItemObj.TryGetValue<string>('title', LItem.Title);
    LItemObj.TryGetValue<string>('subtitle', LItem.Subtitle);
    LItemObj.TryGetValue<string>('badge', LItem.Badge);
    LItemObj.TryGetValue<string>('payload', LItem.Payload);
    LToneStr := '';
    LItemObj.TryGetValue<string>('tone', LToneStr);
    LItem.Tone := StrToPluginUiTone(LToneStr);
    if LItem.Id = '' then
      LItem.Id := IntToStr(I);
    AItems := AItems + [LItem];
  end;
end;

function ParseToastObj(AObj: TJSONObject; out AToast: TPluginToastSpec): Boolean;
var
  LToneStr: string;
begin
  AToast := Default(TPluginToastSpec);
  if AObj = nil then
    Exit(False);
  LToneStr := '';
  AObj.TryGetValue<string>('tone', LToneStr);
  AToast.Tone := StrToPluginUiTone(LToneStr);
  AObj.TryGetValue<string>('title', AToast.Title);
  AObj.TryGetValue<string>('text', AToast.Text);
  if not AObj.TryGetValue<Integer>('duration_ms', AToast.DurationMs) then
    AToast.DurationMs := 2800;
  Result := (AToast.Text <> '') or (AToast.Title <> '');
end;

function ParsePluginUiResponseJson(const AJsonText: string; out AResp: TPluginUiResponse;
  out AError: string): Boolean;
var
  LRootVal, LUiVal, LToastVal, LPatchVal, LFieldsVal: TJSONValue;
  LRoot, LUiObj, LPatchObj, LFObj: TJSONObject;
  LArr: TJSONArray;
  LUiType, LKindStr, LToneStr: string;
  LField: TPluginFormField;
  LFPatch: TPluginFieldPatch;
  I: Integer;
  LDebounce: Integer;
  LBoolVal: Boolean;
begin
  Result := False;
  AError := '';
  AResp := Default(TPluginUiResponse);

  if not ValidateJsonStrict(AJsonText, DBP_MAX_UI_RESPONSE_BYTES, DBP_MAX_JSON_DEPTH, AError) then
    Exit;

  LRootVal := TJSONObject.ParseJSONValue(AJsonText);
  if not (LRootVal is TJSONObject) then
  begin
    LRootVal.Free;
    AError := 'Plugin UI response must be a JSON object';
    Exit;
  end;

  try
    LRoot := TJSONObject(LRootVal);
    if not LRoot.TryGetValue<Boolean>('ok', AResp.Ok) then
      AResp.Ok := True;
    LRoot.TryGetValue<string>('error', AResp.Error);
    LRoot.TryGetValue<Boolean>('close', AResp.CloseWindow);

    LToastVal := LRoot.GetValue('toast');
    if LToastVal is TJSONObject then
      AResp.HasToast := ParseToastObj(TJSONObject(LToastVal), AResp.Toast);

    LUiVal := LRoot.GetValue('ui');
    if LUiVal is TJSONObject then
    begin
      LUiObj := TJSONObject(LUiVal);
      LUiType := '';
      LUiObj.TryGetValue<string>('type', LUiType);
      LUiType := LowerCase(Trim(LUiType));

      if LUiType = 'form' then
      begin
        AResp.UiKind := purForm;
        LUiObj.TryGetValue<string>('session_id', AResp.Form.SessionId);
        LUiObj.TryGetValue<string>('title', AResp.Form.Title);
        LUiObj.TryGetValue<string>('subtitle', AResp.Form.Subtitle);
        if not LUiObj.TryGetValue<string>('submit_text', AResp.Form.SubmitText) then
          AResp.Form.SubmitText := '确定';
        if not LUiObj.TryGetValue<string>('cancel_text', AResp.Form.CancelText) then
          AResp.Form.CancelText := '取消';
        LUiObj.TryGetValue<Boolean>('topmost', AResp.Form.TopMost);
        if not LUiObj.TryGetValue<Boolean>('restore_focus', AResp.Form.RestoreFocus) then
          AResp.Form.RestoreFocus := True;
        if not LUiObj.TryGetValue<Integer>('debounce_ms', LDebounce) then
          LDebounce := DBP_DEFAULT_DEBOUNCE_MS;
        AResp.Form.DebounceMs := ClampDebounceMs(LDebounce);
        if not LUiObj.TryGetValue<Boolean>('submit_enabled', AResp.Form.SubmitEnabled) then
          AResp.Form.SubmitEnabled := True;

        LFieldsVal := LUiObj.GetValue('fields');
        if LFieldsVal is TJSONArray then
        begin
          LArr := TJSONArray(LFieldsVal);
          if LArr.Count > DBP_MAX_FORM_FIELDS then
          begin
            AError := Format('Form fields exceed limit (%d)', [DBP_MAX_FORM_FIELDS]);
            Exit;
          end;
          SetLength(AResp.Form.Fields, 0);
          for I := 0 to LArr.Count - 1 do
          begin
            if not (LArr.Items[I] is TJSONObject) then
              Continue;
            LFObj := TJSONObject(LArr.Items[I]);
            LField := Default(TPluginFormField);
            LFObj.TryGetValue<string>('id', LField.Id);
            if not IsValidPluginIdentifier(LField.Id) then
            begin
              AError := 'Invalid form field id: ' + LField.Id;
              Exit;
            end;
            LKindStr := '';
            LFObj.TryGetValue<string>('type', LKindStr);
            if not StrToPluginFormFieldKind(LKindStr, LField.Kind) then
            begin
              AError := 'Unsupported form field type: ' + LKindStr;
              Exit;
            end;
            LFObj.TryGetValue<string>('label', LField.LabelText);
            if not LFObj.TryGetValue<string>('value', LField.Value) then
              LFObj.TryGetValue<string>('text', LField.Value);
            LFObj.TryGetValue<string>('placeholder', LField.Placeholder);
            LField.Options := ReadStringArray(LFObj, 'options', 64);
            LToneStr := '';
            LFObj.TryGetValue<string>('tone', LToneStr);
            LField.Tone := StrToPluginUiTone(LToneStr);
            LFObj.TryGetValue<Integer>('max_length', LField.MaxLength);
            LFObj.TryGetValue<Boolean>('required', LField.Required);
            LFObj.TryGetValue<Boolean>('autofocus', LField.Autofocus);
            LFObj.TryGetValue<Boolean>('on_change', LField.OnChange);
            LFObj.TryGetValue<Boolean>('allow_auto_override', LField.AllowAutoOverride);
            if not LFObj.TryGetValue<Boolean>('enabled', LField.Enabled) then
              LField.Enabled := True;
            if not LFObj.TryGetValue<Boolean>('visible', LField.Visible) then
              LField.Visible := True;
            AResp.Form.Fields := AResp.Form.Fields + [LField];
          end;
        end;
      end
      else if LUiType = 'picker' then
      begin
        AResp.UiKind := purPicker;
        LUiObj.TryGetValue<string>('session_id', AResp.Picker.SessionId);
        LUiObj.TryGetValue<string>('title', AResp.Picker.Title);
        LUiObj.TryGetValue<string>('placeholder', AResp.Picker.Placeholder);
        LUiObj.TryGetValue<Boolean>('topmost', AResp.Picker.TopMost);
        if not LUiObj.TryGetValue<Boolean>('restore_focus', AResp.Picker.RestoreFocus) then
          AResp.Picker.RestoreFocus := True;
        LUiObj.TryGetValue<Boolean>('live_search', AResp.Picker.LiveSearch);
        if not LUiObj.TryGetValue<Integer>('debounce_ms', LDebounce) then
          LDebounce := DBP_DEFAULT_DEBOUNCE_MS;
        AResp.Picker.DebounceMs := ClampDebounceMs(LDebounce);
        if not ParsePickerItems(LUiObj, 'items', AResp.Picker.Items, AError) then
          Exit;
      end
      else if LUiType = 'dialog' then
      begin
        AResp.UiKind := purDialog;
        LUiObj.TryGetValue<string>('session_id', AResp.Dialog.SessionId);
        LUiObj.TryGetValue<string>('title', AResp.Dialog.Title);
        LUiObj.TryGetValue<string>('message', AResp.Dialog.Message);
        LUiObj.TryGetValue<string>('boundary_notice', AResp.Dialog.BoundaryNotice);
        if not LUiObj.TryGetValue<string>('confirm_text', AResp.Dialog.ConfirmText) then
          AResp.Dialog.ConfirmText := '确定';
        if not LUiObj.TryGetValue<string>('cancel_text', AResp.Dialog.CancelText) then
          AResp.Dialog.CancelText := '取消';
        LToneStr := '';
        LUiObj.TryGetValue<string>('tone', LToneStr);
        AResp.Dialog.Tone := StrToPluginUiTone(LToneStr);
        LUiObj.TryGetValue<Boolean>('is_confirm', AResp.Dialog.IsConfirm);
      end
      else if LUiType = 'toast' then
      begin
        AResp.UiKind := purToast;
        AResp.HasToast := ParseToastObj(LUiObj, AResp.Toast);
      end
      else
      begin
        AError := 'Unsupported UI type: ' + LUiType;
        Exit;
      end;
    end;

    LPatchVal := LRoot.GetValue('patch');
    if LPatchVal is TJSONObject then
    begin
      AResp.HasPatch := True;
      LPatchObj := TJSONObject(LPatchVal);
      if LPatchObj.TryGetValue<Boolean>('submit_enabled', LBoolVal) then
      begin
        AResp.Patch.HasSubmitEnabled := True;
        AResp.Patch.SubmitEnabled := LBoolVal;
      end;
      if LPatchObj.TryGetValue<string>('submit_text', AResp.Patch.SubmitText) then
        AResp.Patch.HasSubmitText := True;

      LFieldsVal := LPatchObj.GetValue('fields');
      if LFieldsVal is TJSONArray then
      begin
        LArr := TJSONArray(LFieldsVal);
        if LArr.Count > DBP_MAX_FORM_FIELDS then
        begin
          AError := Format('Patch fields exceed limit (%d)', [DBP_MAX_FORM_FIELDS]);
          Exit;
        end;
        SetLength(AResp.Patch.Fields, 0);
        for I := 0 to LArr.Count - 1 do
        begin
          if not (LArr.Items[I] is TJSONObject) then
            Continue;
          LFObj := TJSONObject(LArr.Items[I]);
          LFPatch := Default(TPluginFieldPatch);
          LFObj.TryGetValue<string>('id', LFPatch.Id);
          if not IsValidPluginIdentifier(LFPatch.Id) then
          begin
            AError := 'Invalid patch field id: ' + LFPatch.Id;
            Exit;
          end;
          if LFObj.TryGetValue<string>('value', LFPatch.Value) then
            LFPatch.HasValue := True;
          if LFObj.TryGetValue<string>('text', LFPatch.Text) then
            LFPatch.HasText := True;
          if LFObj.TryGetValue<string>('tone', LToneStr) then
          begin
            LFPatch.HasTone := True;
            LFPatch.Tone := StrToPluginUiTone(LToneStr);
          end;
          if LFObj.TryGetValue<Boolean>('enabled', LFPatch.Enabled) then
            LFPatch.HasEnabled := True;
          if LFObj.TryGetValue<Boolean>('visible', LFPatch.Visible) then
            LFPatch.HasVisible := True;
          if LFObj.GetValue('options') is TJSONArray then
          begin
            LFPatch.HasOptions := True;
            LFPatch.Options := ReadStringArray(LFObj, 'options', 64);
          end;
          AResp.Patch.Fields := AResp.Patch.Fields + [LFPatch];
        end;
      end;

      if LPatchObj.GetValue('picker_items') is TJSONArray then
      begin
        AResp.Patch.HasPickerItems := True;
        if not ParsePickerItems(LPatchObj, 'picker_items', AResp.Patch.PickerItems, AError) then
          Exit;
      end;
    end;

    Result := True;
  finally
    LRootVal.Free;
  end;
end;

end.
