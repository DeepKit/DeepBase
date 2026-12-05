{ ============================================================================
  DeepBase.PluginManager.Context - Plugin Context & Scoped Config Guards

  Description: Provides TPluginContext (IDeepBasePluginContext,
               IDeepBasePluginServiceProvider, IDeepBaseStrictConfigReader)
               and strict/scoped plugin configuration key validation helpers.
  ============================================================================ }

unit DeepBase.PluginManager.Context;

interface

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  DeepBase.Plugin;

const
  PLUGIN_CONFIG_PREFIX = 'Plugin.';

type
  TPluginGetConfigFunc = reference to function(const Key, Default: string): string;
  TPluginSetConfigProc = reference to procedure(const Key, Value: string);
  TPluginTranslateFunc = reference to function(const Text: string): string;
  TPluginLogProc = reference to procedure(const Msg: string; Level: Integer);
  TPluginTryGetServiceFunc = reference to function(const AServiceId: string;
    out AService: IInterface): Boolean;

  /// <summary>
  /// Plugin context implementation providing access to framework services.
  /// </summary>
  TPluginContext = class(TInterfacedObject, IDeepBasePluginContext,
    IDeepBasePluginServiceProvider, IDeepBaseStrictConfigReader)
  private
    FGetConfigFunc: TPluginGetConfigFunc;
    FSetConfigProc: TPluginSetConfigProc;
    FTranslateFunc: TPluginTranslateFunc;
    FLogProc: TPluginLogProc;
    FTryGetServiceFunc: TPluginTryGetServiceFunc;
    FRootPath: string;
    FPluginID: TGUID;
    FHasPluginScope: Boolean;
    function ScopedPrefix: string;
  public
    constructor Create(
      AGetConfigFunc: TPluginGetConfigFunc;
      ASetConfigProc: TPluginSetConfigProc;
      ATranslateFunc: TPluginTranslateFunc;
      ALogProc: TPluginLogProc;
      const ARootPath: string); overload;
    constructor Create(
      AGetConfigFunc: TPluginGetConfigFunc;
      ASetConfigProc: TPluginSetConfigProc;
      ATranslateFunc: TPluginTranslateFunc;
      ALogProc: TPluginLogProc;
      const ARootPath: string;
      const APluginID: TGUID;
      ATryGetService: TPluginTryGetServiceFunc); overload;

    // IDeepBasePluginContext implementation
    function GetConfig(const Key: string; const Default: string = ''): string;
    /// <summary>Strict scoped read for external C-ABI DLLs: no cross-plugin or unscoped host fallback.</summary>
    function GetStrictScopedConfig(const Key: string; const Default: string = ''): string;
    procedure SetConfig(const Key, Value: string);
    function Translate(const Text: string): string;
    procedure Log(const Message: string; Level: Integer = 1);
    function GetRootPath: string;
    function GetPluginDataPath(const PluginID: TGUID): string;
    // IDeepBasePluginServiceProvider
    function TryGetService(const AServiceId: string; out AService: IInterface): Boolean;
  end;

function NormalizePluginConfigKey(const Key: string): string;
function IsSecurityConfigKey(const Key: string): Boolean;

implementation

function NormalizePluginConfigKey(const Key: string): string;
begin
  if Key.StartsWith(PLUGIN_CONFIG_PREFIX) then
    Exit(Key);

  if (Key <> '') and (not Key.Contains('.')) then
    Exit(PLUGIN_CONFIG_PREFIX + Key);

  raise EArgumentException.CreateFmt(
    'Plugin configuration keys must start with Plugin. Invalid key: %s',
    [Key]
  );
end;

function IsSecurityConfigKey(const Key: string): Boolean;
var
  LowerKey: string;
  Token: string;
  Tokens: TArray<string>;
begin
  LowerKey := Key.ToLower;

  if LowerKey.Contains('password') or LowerKey.Contains('secret') or
    LowerKey.Contains('token') or LowerKey.Contains('credential') or
    LowerKey.Contains('private') then
    Exit(True);

  Tokens := LowerKey.Split(['.', '_', '-', ' ', '/', #92, ':']);
  for Token in Tokens do
    if (Token = 'key') or (Token = 'auth') then
      Exit(True);

  Result := False;
end;

{ TPluginContext }

constructor TPluginContext.Create(
  AGetConfigFunc: TPluginGetConfigFunc;
  ASetConfigProc: TPluginSetConfigProc;
  ATranslateFunc: TPluginTranslateFunc;
  ALogProc: TPluginLogProc;
  const ARootPath: string);
begin
  inherited Create;
  FGetConfigFunc := AGetConfigFunc;
  FSetConfigProc := ASetConfigProc;
  FTranslateFunc := ATranslateFunc;
  FLogProc := ALogProc;
  FTryGetServiceFunc := nil;
  FRootPath := ARootPath;
  FPluginID := TGUID.Empty;
  FHasPluginScope := False;
end;

constructor TPluginContext.Create(
  AGetConfigFunc: TPluginGetConfigFunc;
  ASetConfigProc: TPluginSetConfigProc;
  ATranslateFunc: TPluginTranslateFunc;
  ALogProc: TPluginLogProc;
  const ARootPath: string;
  const APluginID: TGUID;
  ATryGetService: TPluginTryGetServiceFunc);
begin
  Create(AGetConfigFunc, ASetConfigProc, ATranslateFunc, ALogProc, ARootPath);
  FPluginID := APluginID;
  FHasPluginScope := True;
  FTryGetServiceFunc := ATryGetService;
end;

function TPluginContext.ScopedPrefix: string;
begin
  Result := PLUGIN_CONFIG_PREFIX + GUIDToShortString(FPluginID) + '.';
end;

function TPluginContext.GetConfig(const Key: string; const Default: string): string;
var
  NormalizedKey, ScopedKey: string;
begin
  if not Assigned(FGetConfigFunc) then
    Exit(Default);

  if FHasPluginScope then
  begin
    if Key.StartsWith(PLUGIN_CONFIG_PREFIX, True) then
      ScopedKey := Key
    else
      ScopedKey := ScopedPrefix + Key;
    Result := FGetConfigFunc(ScopedKey, Default);
    // Fallback to legacy bare / unscoped key for non-sensitive reads only.
    if (Result = Default) and (not IsSecurityConfigKey(ScopedKey)) then
    begin
      Result := FGetConfigFunc(Key, Default);
      if (Result = Default) and (Key <> '') and (not Key.Contains('.')) then
      begin
        NormalizedKey := PLUGIN_CONFIG_PREFIX + Key;
        Result := FGetConfigFunc(NormalizedKey, Default);
      end;
    end;
    Exit;
  end;

  Result := FGetConfigFunc(Key, Default);
  if (Result = Default) and (Key <> '') and (not Key.Contains('.')) then
  begin
    NormalizedKey := NormalizePluginConfigKey(Key);
    Result := FGetConfigFunc(NormalizedKey, Default);
  end;
end;

function TPluginContext.GetStrictScopedConfig(const Key: string;
  const Default: string): string;
var
  ScopedKey: string;
begin
  if not Assigned(FGetConfigFunc) then
    Exit(Default);
  if FHasPluginScope then
  begin
    if Key.StartsWith(PLUGIN_CONFIG_PREFIX, True) then
    begin
      if not Key.StartsWith(ScopedPrefix, True) then
        raise EInvalidOpException.CreateFmt(
          'Plugin cannot read another plugin''s configuration: %s', [Key]);
      ScopedKey := Key;
    end
    else
      ScopedKey := ScopedPrefix + Key;
    if IsSecurityConfigKey(ScopedKey) then
      raise EInvalidOpException.CreateFmt(
        'Plugin cannot read security-related configuration: %s', [Key]);
    Exit(FGetConfigFunc(ScopedKey, Default));
  end;
  Result := Default;
end;

procedure TPluginContext.SetConfig(const Key, Value: string);
var
  NormalizedKey, Prefix: string;
begin
  if FHasPluginScope then
  begin
    Prefix := ScopedPrefix;
    if Key.StartsWith(PLUGIN_CONFIG_PREFIX, True) then
    begin
      if not Key.StartsWith(Prefix, True) then
        raise EInvalidOpException.CreateFmt(
          'Plugin cannot write another plugin''s configuration: %s', [Key]);
      NormalizedKey := Key;
    end
    else
      NormalizedKey := Prefix + Key;

    if SameText(Key, 'Enabled') or NormalizedKey.EndsWith('.Enabled', True) then
      raise EInvalidOpException.CreateFmt(
        'Plugin cannot modify enable/disable control key: %s', [Key]);
  end
  else
    NormalizedKey := NormalizePluginConfigKey(Key);

  if IsSecurityConfigKey(NormalizedKey) then
    raise EInvalidOpException.CreateFmt(
      'Plugin cannot modify security-related configuration: %s', [Key]
    );

  if Assigned(FSetConfigProc) then
    FSetConfigProc(NormalizedKey, Value);
end;

function TPluginContext.Translate(const Text: string): string;
begin
  if Assigned(FTranslateFunc) then
    Result := FTranslateFunc(Text)
  else
    Result := Text;
end;

procedure TPluginContext.Log(const Message: string; Level: Integer);
begin
  if Assigned(FLogProc) then
    FLogProc(Message, Level);
end;

function TPluginContext.GetRootPath: string;
begin
  Result := FRootPath;
end;

function TPluginContext.GetPluginDataPath(const PluginID: TGUID): string;
begin
  Result := TPath.Combine(FRootPath, 'PluginData');
  Result := TPath.Combine(Result, GUIDToShortString(PluginID));

  if not TDirectory.Exists(Result) then
    TDirectory.CreateDirectory(Result);
end;

function TPluginContext.TryGetService(const AServiceId: string; out AService: IInterface): Boolean;
begin
  AService := nil;
  if Assigned(FTryGetServiceFunc) then
    Result := FTryGetServiceFunc(AServiceId, AService)
  else
    Result := False;
end;

end.
