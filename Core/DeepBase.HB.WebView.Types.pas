{ ============================================================================
  DeepBase.HB.WebView.Types - Framework-Agnostic WebView Host Contract Types

  License: Apache-2.0
  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Pure RTL contracts for THbWebViewHost (WO-20261215-053 WP1):
               - Shared environment config & virtual host mapping validation
               - HB Design Token CSS variable injection script builder
               - Strongly typed Delphi <-> JS message envelope & text selection
  ============================================================================ }

unit DeepBase.HB.WebView.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  System.Math,
  System.JSON,
  System.Generics.Collections,
  DeepBase.HB.Core;

type
  EHbWebViewException = class(Exception);

  THbWebHostAccessKind = (
    whakDeny,
    whakAllow,
    whakDenyCors
  );

  THbWebViewState = (
    wvsUninitialized,
    wvsInitializing,
    wvsReady,
    wvsDegraded,
    wvsDisposed
  );

  THbWebVirtualHostMapping = record
    HostName: string;
    FolderPath: string;
    AccessKind: THbWebHostAccessKind;
    class function Create(const AHostName, AFolderPath: string;
      AAccessKind: THbWebHostAccessKind = whakAllow): THbWebVirtualHostMapping; static;
    function IsValid(out AReason: string): Boolean;
  end;

  THbWebSelection = record
    Text: string;
    StartAnchor: string;
    EndAnchor: string;
    PageNumber: Integer;
    ScreenX: Integer;
    ScreenY: Integer;
    class function Empty: THbWebSelection; static;
    class function FromJson(const AJson: string; out ASelection: THbWebSelection): Boolean; static;
    function ToJson: string;
  end;

  THbWebViewEnvConfig = record
    UserDataFolder: string;
    ProfileName: string;
    SharedEnvironment: Boolean;
    AdditionalBrowserArgs: string;
    Language: string;
    class function Default: THbWebViewEnvConfig; static;
  end;

  THbWebViewTokenCssBuilder = record
    class function ColorToCssHex(AColor: TAlphaColor): string; static;
    class function BuildCssVariablesScript(const ATokens: THbTokens; ADpiScale: Single): string; static;
    class function BuildScrollToAnchorScript(const AAnchorId: string; AHighlightMs: Integer): string; static;
  end;

  THbWebMessageEnvelope = record
    MsgType: string;
    PayloadJson: string;
    class function Encode(const AType, APayloadJson: string): string; static;
    class function TryDecode(const ARawJson: string; out AType, APayloadJson: string): Boolean; static;
  end;

  THbWebMessageEvent = procedure(Sender: TObject; const AType, APayloadJson: string) of object;
  THbWebSelectionEvent = procedure(Sender: TObject; const ASelection: THbWebSelection) of object;
  THbWebStateChangedEvent = procedure(Sender: TObject; AState: THbWebViewState; const AReason: string) of object;

implementation

function ParseJsonObj(const AJson: string): TJSONObject;
var
  LVal: TJSONValue;
begin
  Result := nil;
  if Trim(AJson) = '' then
    Exit;
  LVal := TJSONObject.ParseJSONValue(AJson);
  if LVal is TJSONObject then
    Result := TJSONObject(LVal)
  else
    LVal.Free;
end;

{ THbWebVirtualHostMapping }

class function THbWebVirtualHostMapping.Create(const AHostName, AFolderPath: string;
  AAccessKind: THbWebHostAccessKind): THbWebVirtualHostMapping;
begin
  Result.HostName := Trim(AHostName);
  Result.FolderPath := Trim(AFolderPath);
  Result.AccessKind := AAccessKind;
end;

function THbWebVirtualHostMapping.IsValid(out AReason: string): Boolean;
var
  I: Integer;
  LH, LF: string;
begin
  Result := False;
  LH := Trim(HostName);
  LF := Trim(FolderPath);
  if LH = '' then
  begin
    AReason := '虚拟主机名不能为空';
    Exit;
  end;
  if Pos('://', LH) > 0 then
  begin
    AReason := '虚拟主机名不得包含协议头 (://)';
    Exit;
  end;
  for I := 1 to Length(LH) do
  begin
    if CharInSet(LH[I], [#0..#32, '/', '\', '?', '#']) then
    begin
      AReason := '虚拟主机名包含非法空白或路径字符';
      Exit;
    end;
  end;
  if LF = '' then
  begin
    AReason := '本地映射目录路径不能为空';
    Exit;
  end;
  AReason := '';
  Result := True;
end;

{ THbWebSelection }

class function THbWebSelection.Empty: THbWebSelection;
begin
  Result := Default(THbWebSelection);
end;

class function THbWebSelection.FromJson(const AJson: string;
  out ASelection: THbWebSelection): Boolean;
var
  LObj: TJSONObject;
begin
  ASelection := Empty;
  LObj := ParseJsonObj(AJson);
  if LObj = nil then
    Exit(False);
  try
    try
      ASelection.Text := LObj.GetValue<string>('text', '');
      ASelection.StartAnchor := LObj.GetValue<string>('startAnchor', '');
      ASelection.EndAnchor := LObj.GetValue<string>('endAnchor', '');
      ASelection.PageNumber := LObj.GetValue<Integer>('pageNumber', 0);
      ASelection.ScreenX := LObj.GetValue<Integer>('screenX', 0);
      ASelection.ScreenY := LObj.GetValue<Integer>('screenY', 0);
      Result := (ASelection.Text <> '') or (ASelection.StartAnchor <> '') or (ASelection.EndAnchor <> '');
    except
      on EJSONException do
      begin
        ASelection := Empty;
        Result := False;
      end;
      on EConvertError do
      begin
        ASelection := Empty;
        Result := False;
      end;
    end;
  finally
    LObj.Free;
  end;
end;

function THbWebSelection.ToJson: string;
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('text', Text);
    LObj.AddPair('startAnchor', StartAnchor);
    LObj.AddPair('endAnchor', EndAnchor);
    LObj.AddPair('pageNumber', TJSONNumber.Create(PageNumber));
    LObj.AddPair('screenX', TJSONNumber.Create(ScreenX));
    LObj.AddPair('screenY', TJSONNumber.Create(ScreenY));
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

{ THbWebViewEnvConfig }

class function THbWebViewEnvConfig.Default: THbWebViewEnvConfig;
begin
  Result.UserDataFolder := '';
  Result.ProfileName := '';
  Result.SharedEnvironment := True;
  Result.AdditionalBrowserArgs := '';
  Result.Language := 'zh-CN';
end;

{ THbWebViewTokenCssBuilder }

class function THbWebViewTokenCssBuilder.ColorToCssHex(AColor: TAlphaColor): string;
var
  LRec: TAlphaColorRec;
begin
  LRec.Color := AColor;
  if LRec.A = 255 then
    Result := Format('#%.2x%.2x%.2x', [LRec.R, LRec.G, LRec.B])
  else
    Result := Format('#%.2x%.2x%.2x%.2x', [LRec.R, LRec.G, LRec.B, LRec.A]);
end;

class function THbWebViewTokenCssBuilder.BuildCssVariablesScript(const ATokens: THbTokens;
  ADpiScale: Single): string;
var
  LFmt: TFormatSettings;
  LScale: Single;
  SB: TStringBuilder;

  procedure AppendProp(const AVar, AVal: string);
  begin
    SB.Append('r.setProperty(''').Append(AVar).Append(''',''').Append(AVal).Append(''');');
  end;

begin
  LFmt := TFormatSettings.Invariant;
  LScale := Max(0.5, ADpiScale);
  SB := TStringBuilder.Create(384);
  try
    // Incremental CSS variable update via style.setProperty without reloading the page.
    SB.Append('(function(){var r=document.documentElement.style;');
    AppendProp('--hb-canvas', ColorToCssHex(ATokens.SurfaceAlt));
    AppendProp('--hb-surface', ColorToCssHex(ATokens.Surface));
    AppendProp('--hb-ink', ColorToCssHex(ATokens.Ink));
    AppendProp('--hb-primary', ColorToCssHex(ATokens.Primary));
    AppendProp('--hb-border', ColorToCssHex(ATokens.Border));
    AppendProp('--hb-danger', ColorToCssHex(ATokens.Danger));
    AppendProp('--hb-warning', ColorToCssHex(ATokens.Warning));
    AppendProp('--hb-success', ColorToCssHex(ATokens.Success));
    AppendProp('--hb-dpi-scale', FormatFloat('0.###', RoundTo(LScale, -3), LFmt));
    SB.Append('})();');
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

class function THbWebViewTokenCssBuilder.BuildScrollToAnchorScript(const AAnchorId: string;
  AHighlightMs: Integer): string;
var
  LEsc: string;
begin
  LEsc := StringReplace(Trim(AAnchorId), '\', '\\', [rfReplaceAll]);
  LEsc := StringReplace(LEsc, '''', '\''', [rfReplaceAll]);
  LEsc := StringReplace(LEsc, #13, '\r', [rfReplaceAll]);
  LEsc := StringReplace(LEsc, #10, '\n', [rfReplaceAll]);
  Result := Format(
    '(function(){var el=document.getElementById(''%s'');if(!el)return false;' +
    'el.scrollIntoView({behavior:''smooth'',block:''center''});el.dataset.hbHighlight=''1'';' +
    'setTimeout(function(){delete el.dataset.hbHighlight;},%d);return true;})();',
    [LEsc, Max(100, AHighlightMs)]);
end;

{ THbWebMessageEnvelope }

class function THbWebMessageEnvelope.Encode(const AType, APayloadJson: string): string;
var
  LObj: TJSONObject;
  LPayload: TJSONValue;
begin
  if Trim(AType) = '' then
    raise EHbWebViewException.Create('WebView 消息类型不能为空');
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('type', AType);
    LPayload := nil;
    if Trim(APayloadJson) <> '' then
      LPayload := TJSONObject.ParseJSONValue(APayloadJson);
    if LPayload = nil then
      LPayload := TJSONObject.Create;
    LObj.AddPair('payload', LPayload);
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

class function THbWebMessageEnvelope.TryDecode(const ARawJson: string;
  out AType, APayloadJson: string): Boolean;
var
  LObj: TJSONObject;
  LTypeVal, LPayload: TJSONValue;
begin
  AType := '';
  APayloadJson := '';
  LObj := ParseJsonObj(ARawJson);
  if LObj = nil then
    Exit(False);
  try
    LTypeVal := LObj.GetValue('type');
    Result := (LTypeVal is TJSONString) and (Trim(LTypeVal.Value) <> '');
    if Result then
    begin
      AType := LTypeVal.Value;
      LPayload := LObj.GetValue('payload');
      if (LPayload <> nil) and not (LPayload is TJSONNull) then
        APayloadJson := LPayload.ToJSON
      else
        APayloadJson := '{}';
    end;
  finally
    LObj.Free;
  end;
end;

end.
