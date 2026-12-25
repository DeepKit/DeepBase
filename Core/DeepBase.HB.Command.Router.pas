{ ============================================================================
  DeepBase.HB.Command.Router - Universal Command & Input Routing Engine
  
  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Centralized command registry and input routing engine adhering
               to US-09 requirements:
               - Scope hierarchy: Application -> Window -> Active Surface -> Editor -> IME
               - Strict registration conflict detection (no silent overwrite)
               - IME & Editor text entry priority safeguards
               - Contextual CanExecute validation
               - 100% searchable command catalog for menus, palettes, and UIA
  Thread Safety: Main thread UI command dispatch with thread-safe registry.
  ============================================================================ }

unit DeepBase.HB.Command.Router;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.Generics.Collections,
  DeepBase.EHAI.Types,
  DeepBase.HB.Semantics.Types,
  DeepBase.HB.CommandPalette.Types;

type
  /// <summary>
  /// Input routing priority hierarchy.
  /// Higher numeric value takes precedence during dispatch.
  /// </summary>
  THbCommandPriority = (
    cpApplication = 0, // Global application defaults
    cpWindow      = 1, // Window/form level
    cpSurface     = 2, // Active surface / pane (e.g. Dock site, Panel)
    cpEditor      = 3, // Focused editor or input box
    cpIME         = 4  // Input Method Editor composition
  );

  /// <summary>
  /// Exception raised when conflicting shortcut registrations are detected.
  /// </summary>
  EHbCommandConflictException = class(Exception);

  /// <summary>
  /// Registered command binding: input identity (shortcut/scope/priority),
  /// visibility metadata and a reference to the single command source. The
  /// router holds no executable copy of the command itself.
  /// </summary>
  THbRegisteredCommand = record
    Item: THbCommandItem;
    Priority: THbCommandPriority;
    ScopeId: string;
    IsPublic: Boolean;
    IsDevOnly: Boolean;
    Source: IHbCommandSource;
    // 每次登记都拿一个新的注册身份（单调递增）。同 ID、同源、同属性重新登记
    // 也是另一次注册；执行前只认这个身份，不靠属性相等推断旧绑定仍有效。
    RegistrationId: Int64;
    class function Create(const AItem: THbCommandItem; APriority: THbCommandPriority;
      const AScopeId: string; APublic, ADevOnly: Boolean;
      ASource: IHbCommandSource; ARegistrationId: Int64): THbRegisteredCommand; static;
    function ScopeApplies(const AActiveScopeId: string): Boolean;
    function SourceApplies(AIsReleaseBuild: Boolean): Boolean;
  end;

  /// <summary>
  /// Adapter that lets a caller hand its existing CanExecute/Execute closures to
  /// the router as a command source. It is the only place delegates are stored,
  /// so execution stays behind the IHbCommandSource seam.
  /// </summary>
  THbDelegateCommandSource = class(TInterfacedObject, IHbCommandSource, IHbCommandDisableInfo)
  private
    FCanExecute: TFunc<Boolean>;
    FExecute: TProc;
    FGetDisabledReason: TFunc<string>;
  public
    constructor Create(ACanExecute: TFunc<Boolean>; AExecute: TProc;
      AGetDisabledReason: TFunc<string> = nil);
    function CanPreviewExecute(const ACommandId: string): Boolean;
    function TryExecute(const ACommandId, APayload: string;
      out AReceipt: THbCommandReceipt): Boolean;
    function GetDisabledReason(const ACommandId: string): string;
  end;

  /// <summary>
  /// Centralized command router.
  /// </summary>
  THbCommandRouter = class
  private
    FLock: TCriticalSection;
    FCommands: TDictionary<string, THbRegisteredCommand>;
    FShortcutMap: TDictionary<string, string>; // Normalized Shortcut -> CommandID
    FProviders: TList<IHbCommandProvider>;
    FIsReleaseBuild: Boolean;
    FAssistanceMode: TUserAssistanceMode;
    FPureToolDisabledReason: string;
    // 每次注册/注销/清理/提供者变更都推进代次，供调用方观察登记表是否变化。
    // 执行与否不靠计数器重试判定，而是在执行前核对登记的注册身份。
    FGeneration: Int64;
    FNextRegistrationId: Int64;

    function GetAssistanceMode: TUserAssistanceMode;
    procedure SetAssistanceMode(Value: TUserAssistanceMode);
    function GetPureToolMode: Boolean;
    procedure SetPureToolMode(Value: Boolean);
    function GetPureToolDisabledReason: string;
    procedure SetPureToolDisabledReason(const Value: string);
    function GetModeBlockReason(out AMode: TUserAssistanceMode; out AReason: string): Boolean;
    function IsItemBlockedByMode(const AItem: THbCommandItem; out AReason: string): Boolean;
    function NormalizeShortcut(const AShortcutText: string): string;
    function MakeConflictKey(const AShortcut, AScopeId: string; APriority: THbCommandPriority): string;
    function TryResolveShortcut(const ANormalizedShortcut: string; const AActiveScopeId: string;
      out ABinding: THbRegisteredCommand; out AProviders: TArray<IHbCommandProvider>): Boolean;
    function TryResolveCommand(const ACommandId: string; out ABinding: THbRegisteredCommand;
      out AProviders: TArray<IHbCommandProvider>): Boolean;
    // 执行的有效时点：即将调用 Execute 的那一刻，登记表里该命令必须仍然是解析
    // 快照捕获的那一次注册（按 RegistrationId 判定，属性相等不代表同一份注册）。
    function BindingStillCurrent(const ABinding: THbRegisteredCommand): Boolean;
    function ExecuteViaProviders(const ACommandId, APayload: string;
      const AProviders: TArray<IHbCommandProvider>;
      out AReceipt: THbCommandReceipt): Boolean;
    function ExecuteBinding(const ABinding: THbRegisteredCommand;
      const AProviders: TArray<IHbCommandProvider>; const APayload: string;
      const AActiveScopeId: string; out AReceipt: THbCommandReceipt): Boolean;
  public
    constructor Create(AIsRelease: Boolean = False);
    destructor Destroy; override;

    // Command Registration
    procedure RegisterCommand(const ACommandId, ACaption, AVerbGroup, AShortcutText: string;
      APriority: THbCommandPriority; const AScopeId: string;
      ACanExecute: TFunc<Boolean>; AExecute: TProc;
      AIsPublic: Boolean = True; AIsDevOnly: Boolean = False;
      AGetDisabledReason: TFunc<string> = nil;
      ARequiresAI: Boolean = False;
      AActionRole: THbActionRole = harStandardTool);
    procedure RegisterCommandSource(const ACommandId, ACaption, AVerbGroup,
      AShortcutText: string; APriority: THbCommandPriority; const AScopeId: string;
      ASource: IHbCommandSource; AIsPublic: Boolean = True; AIsDevOnly: Boolean = False;
      ARequiresAI: Boolean = False;
      AActionRole: THbActionRole = harStandardTool);
    procedure UnregisterCommand(const ACommandId: string);
    procedure ClearCommands;

    // Provider Integration
    procedure RegisterProvider(const AProvider: IHbCommandProvider);
    procedure UnregisterProvider(const AProvider: IHbCommandProvider);
    procedure MarkCommandUsed(const ACommandId: string; const AUsedAtUtc: TEhaiUtc);

    // Query & Verification
    function CommandExists(const ACommandId: string): Boolean;
    function GetCommand(const ACommandId: string; out ACmd: THbRegisteredCommand): Boolean;
    function QuerySearchableCommands(const AKeyword: string;
      const AActiveScopeId: string): TArray<THbCommandItem>;
    function GetPublicCommandCount(const AActiveScopeId: string): Integer;

    // Dispatch & Execution (atomic Try* returning THbCommandReceipt + Boolean wrappers)
    function TryDispatchShortcut(const AShortcutText, AActiveScopeId: string;
      AIsIMEActive, AIsEditorFocused: Boolean; out AReceipt: THbCommandReceipt): Boolean;
    function DispatchShortcut(const AShortcutText: string;
      const AActiveScopeId: string; AIsIMEActive: Boolean;
      AIsEditorFocused: Boolean): Boolean;
    function TryExecuteCommand(const ACommandId, APayload: string;
      out AReceipt: THbCommandReceipt): Boolean;
    function ExecuteCommand(const ACommandId: string;
      const APayload: string = ''): Boolean;
    function TryExecuteCommandInScope(const ACommandId, APayload, AActiveScopeId: string;
      out AReceipt: THbCommandReceipt): Boolean;
    function ExecuteCommandInScope(const ACommandId: string; const APayload: string;
      const AActiveScopeId: string): Boolean;

    function RegistrationGeneration: Int64;

    property IsReleaseBuild: Boolean read FIsReleaseBuild write FIsReleaseBuild;
    property AssistanceMode: TUserAssistanceMode read GetAssistanceMode write SetAssistanceMode;
    property PureToolMode: Boolean read GetPureToolMode write SetPureToolMode;
    property PureToolDisabledReason: string read GetPureToolDisabledReason write SetPureToolDisabledReason;
  end;

implementation

{ THbRegisteredCommand }

class function THbRegisteredCommand.Create(const AItem: THbCommandItem;
  APriority: THbCommandPriority; const AScopeId: string; APublic, ADevOnly: Boolean;
  ASource: IHbCommandSource; ARegistrationId: Int64): THbRegisteredCommand;
begin
  Result.Item := AItem;
  Result.Priority := APriority;
  Result.ScopeId := AScopeId;
  Result.IsPublic := APublic;
  Result.IsDevOnly := ADevOnly;
  Result.Source := ASource;
  Result.RegistrationId := ARegistrationId;
end;

function THbRegisteredCommand.ScopeApplies(const AActiveScopeId: string): Boolean;
begin
  Result := (ScopeId = '') or (AActiveScopeId = '') or SameText(ScopeId, AActiveScopeId);
end;

function THbRegisteredCommand.SourceApplies(AIsReleaseBuild: Boolean): Boolean;
begin
  Result := IsPublic and (not (AIsReleaseBuild and IsDevOnly));
end;

{ THbDelegateCommandSource }

constructor THbDelegateCommandSource.Create(ACanExecute: TFunc<Boolean>; AExecute: TProc;
  AGetDisabledReason: TFunc<string>);
begin
  inherited Create;
  FCanExecute := ACanExecute;
  FExecute := AExecute;
  FGetDisabledReason := AGetDisabledReason;
end;

function THbDelegateCommandSource.CanPreviewExecute(const ACommandId: string): Boolean;
begin
  if Assigned(FCanExecute) then
    Result := FCanExecute()
  else
    Result := True;
end;

function THbDelegateCommandSource.TryExecute(const ACommandId, APayload: string;
  out AReceipt: THbCommandReceipt): Boolean;
var
  LReason: string;
begin
  if not CanPreviewExecute(ACommandId) then
  begin
    LReason := GetDisabledReason(ACommandId);
    AReceipt := THbCommandReceipt.Rejected(ACommandId, croDisabled, LReason);
    Exit(False);
  end;
  try
    if Assigned(FExecute) then
      FExecute();
    AReceipt := THbCommandReceipt.Ok(ACommandId, eesReversibleCommit, '');
    Result := True;
  except
    on E: Exception do
    begin
      AReceipt := THbCommandReceipt.Rejected(ACommandId, croFailed,
        E.ClassName + ': ' + E.Message);
      Result := False;
    end;
  end;
end;

function THbDelegateCommandSource.GetDisabledReason(const ACommandId: string): string;
begin
  // Delegate source binds one command; command id is ignored by design.
  if Assigned(FGetDisabledReason) then
    Result := FGetDisabledReason()
  else
    Result := '';
end;

{ THbCommandRouter }

constructor THbCommandRouter.Create(AIsRelease: Boolean);
begin
  inherited Create;
  FIsReleaseBuild := AIsRelease;
  FAssistanceMode := uamFullCoShaping;
  FPureToolDisabledReason := HB_PURE_TOOL_DISABLED_REASON;
  FLock := TCriticalSection.Create;
  FCommands := TDictionary<string, THbRegisteredCommand>.Create;
  FShortcutMap := TDictionary<string, string>.Create;
  FProviders := TList<IHbCommandProvider>.Create;
  FNextRegistrationId := 0;
end;

function THbCommandRouter.GetAssistanceMode: TUserAssistanceMode;
begin
  FLock.Enter;
  try
    Result := FAssistanceMode;
  finally
    FLock.Leave;
  end;
end;

procedure THbCommandRouter.SetAssistanceMode(Value: TUserAssistanceMode);
begin
  FLock.Enter;
  try
    FAssistanceMode := Value;
  finally
    FLock.Leave;
  end;
end;

function THbCommandRouter.GetPureToolMode: Boolean;
begin
  Result := EhaiIsPureToolMode(GetAssistanceMode);
end;

procedure THbCommandRouter.SetPureToolMode(Value: Boolean);
begin
  if Value then
    SetAssistanceMode(uamPureTool)
  else
    SetAssistanceMode(uamFullCoShaping);
end;

function THbCommandRouter.GetPureToolDisabledReason: string;
begin
  FLock.Enter;
  try
    Result := FPureToolDisabledReason;
  finally
    FLock.Leave;
  end;
end;

procedure THbCommandRouter.SetPureToolDisabledReason(const Value: string);
begin
  FLock.Enter;
  try
    if Trim(Value) <> '' then
      FPureToolDisabledReason := Trim(Value)
    else
      FPureToolDisabledReason := HB_PURE_TOOL_DISABLED_REASON;
  finally
    FLock.Leave;
  end;
end;

function THbCommandRouter.GetModeBlockReason(out AMode: TUserAssistanceMode;
  out AReason: string): Boolean;
begin
  FLock.Enter;
  try
    AMode := FAssistanceMode;
    AReason := '';
    if EhaiAllowsExternalAI(AMode) then
      Exit(False);
    if AMode = uamPureTool then
      AReason := FPureToolDisabledReason
    else
      AReason := HB_DETERMINISTIC_AI_DISABLED_REASON;
    Result := True;
  finally
    FLock.Leave;
  end;
end;

function THbCommandRouter.IsItemBlockedByMode(const AItem: THbCommandItem;
  out AReason: string): Boolean;
var
  LMode: TUserAssistanceMode;
begin
  if not HbCommandRequiresAI(AItem) then
  begin
    AReason := '';
    Exit(False);
  end;
  Result := GetModeBlockReason(LMode, AReason);
end;

destructor THbCommandRouter.Destroy;
begin
  FProviders.Free;
  FShortcutMap.Free;
  FCommands.Free;
  FLock.Free;
  inherited Destroy;
end;

function THbCommandRouter.NormalizeShortcut(const AShortcutText: string): string;
begin
  Result := UpperCase(Trim(AShortcutText));
  Result := StringReplace(Result, ' ', '', [rfReplaceAll]);
end;

function THbCommandRouter.MakeConflictKey(const AShortcut, AScopeId: string;
  APriority: THbCommandPriority): string;
begin
  Result := Format('%s::%s::%d', [NormalizeShortcut(AShortcut), UpperCase(Trim(AScopeId)), Ord(APriority)]);
end;

procedure THbCommandRouter.RegisterCommand(const ACommandId, ACaption, AVerbGroup,
  AShortcutText: string; APriority: THbCommandPriority; const AScopeId: string;
  ACanExecute: TFunc<Boolean>; AExecute: TProc; AIsPublic: Boolean; AIsDevOnly: Boolean;
  AGetDisabledReason: TFunc<string>; ARequiresAI: Boolean; AActionRole: THbActionRole);
var
  Source: IHbCommandSource;
begin
  if Assigned(ACanExecute) or Assigned(AExecute) or Assigned(AGetDisabledReason) then
    Source := THbDelegateCommandSource.Create(ACanExecute, AExecute, AGetDisabledReason)
  else
    Source := nil;
  RegisterCommandSource(ACommandId, ACaption, AVerbGroup, AShortcutText, APriority,
    AScopeId, Source, AIsPublic, AIsDevOnly, ARequiresAI, AActionRole);
end;

/// <summary>
/// The only registration write path: the router stores the input binding plus a
/// reference to the caller's existing command source. It never keeps a second
/// executable copy, so state and execution stay defined in one place.
/// </summary>
procedure THbCommandRouter.RegisterCommandSource(const ACommandId, ACaption, AVerbGroup,
  AShortcutText: string; APriority: THbCommandPriority; const AScopeId: string;
  ASource: IHbCommandSource; AIsPublic: Boolean; AIsDevOnly: Boolean;
  ARequiresAI: Boolean; AActionRole: THbActionRole);
var
  Item: THbCommandItem;
  RegCmd: THbRegisteredCommand;
  NormShortcut: string;
  ConflictKey: string;
  ExistingId: string;
begin
  if (FIsReleaseBuild and AIsDevOnly) then
    Exit; // Disallow development commands in release builds

  NormShortcut := NormalizeShortcut(AShortcutText);

  FLock.Enter;
  try
    // 1. Conflict Check within the same scope and priority BEFORE modifying mappings (N05)
    ConflictKey := '';
    if NormShortcut <> '' then
    begin
      ConflictKey := MakeConflictKey(NormShortcut, AScopeId, APriority);
      if FShortcutMap.TryGetValue(ConflictKey, ExistingId) and (ExistingId <> ACommandId) then
      begin
        raise EHbCommandConflictException.CreateFmt(
          'Command shortcut conflict: "%s" is already registered to "%s" in scope "%s" priority %d',
          [AShortcutText, ExistingId, AScopeId, Ord(APriority)]
        );
      end;
    end;

    // 2. Only after validation succeeds, safely remove old shortcut mapping if changing
    if FCommands.TryGetValue(ACommandId, RegCmd) then
    begin
      if RegCmd.Item.ShortcutText <> '' then
      begin
        var OldConflictKey := MakeConflictKey(RegCmd.Item.ShortcutText, RegCmd.ScopeId, RegCmd.Priority);
        if OldConflictKey <> ConflictKey then
          FShortcutMap.Remove(OldConflictKey);
      end;
    end;

    // 3. Add new shortcut mapping
    if ConflictKey <> '' then
      FShortcutMap.AddOrSetValue(ConflictKey, ACommandId);

    Item.CommandID := ACommandId;
    Item.Caption := ACaption;
    Item.VerbGroup := AVerbGroup;
    Item.ShortcutText := AShortcutText;
    Item.IconName := '';
    Item.Enabled := True;
    Item.DisabledReason := '';
    Item.LastUsedAt := 0.0;
    Item.Payload := '';
    Item.RequiresAI := ARequiresAI or (AActionRole = harAiAssist);
    Item.ActionRole := AActionRole;

    Inc(FNextRegistrationId);
    RegCmd := THbRegisteredCommand.Create(
      Item, APriority, AScopeId, AIsPublic, AIsDevOnly, ASource, FNextRegistrationId
    );

    FCommands.AddOrSetValue(ACommandId, RegCmd);
    Inc(FGeneration);
  finally
    FLock.Leave;
  end;
end;

procedure THbCommandRouter.UnregisterCommand(const ACommandId: string);
var
  Cmd: THbRegisteredCommand;
  ConflictKey: string;
begin
  FLock.Enter;
  try
    if FCommands.TryGetValue(ACommandId, Cmd) then
    begin
      if Cmd.Item.ShortcutText <> '' then
      begin
        ConflictKey := MakeConflictKey(Cmd.Item.ShortcutText, Cmd.ScopeId, Cmd.Priority);
        FShortcutMap.Remove(ConflictKey);
      end;
      FCommands.Remove(ACommandId);
      Inc(FGeneration);
    end;
  finally
    FLock.Leave;
  end;
end;

procedure THbCommandRouter.ClearCommands;
begin
  FLock.Enter;
  try
    FShortcutMap.Clear;
    FCommands.Clear;
    Inc(FGeneration);
  finally
    FLock.Leave;
  end;
end;

procedure THbCommandRouter.RegisterProvider(const AProvider: IHbCommandProvider);
begin
  FLock.Enter;
  try
    if (AProvider <> nil) and (not FProviders.Contains(AProvider)) then
    begin
      FProviders.Add(AProvider);
      Inc(FGeneration);
    end;
  finally
    FLock.Leave;
  end;
end;

procedure THbCommandRouter.UnregisterProvider(const AProvider: IHbCommandProvider);
begin
  FLock.Enter;
  try
    if FProviders.Remove(AProvider) >= 0 then
      Inc(FGeneration);
  finally
    FLock.Leave;
  end;
end;

procedure THbCommandRouter.MarkCommandUsed(const ACommandId: string;
  const AUsedAtUtc: TEhaiUtc);
var
  Cmd: THbRegisteredCommand;
begin
  if not AUsedAtUtc.IsSet then
    Exit;
  FLock.Enter;
  try
    if FCommands.TryGetValue(ACommandId, Cmd) then
    begin
      Cmd.Item.LastUsedAt := AUsedAtUtc.ToUtcDateTime;
      FCommands.AddOrSetValue(ACommandId, Cmd);
    end;
  finally
    FLock.Leave;
  end;
end;

function THbCommandRouter.RegistrationGeneration: Int64;
begin
  FLock.Enter;
  try
    Result := FGeneration;
  finally
    FLock.Leave;
  end;
end;

function THbCommandRouter.CommandExists(const ACommandId: string): Boolean;
begin
  FLock.Enter;
  try
    Result := FCommands.ContainsKey(ACommandId);
  finally
    FLock.Leave;
  end;
end;

function THbCommandRouter.GetCommand(const ACommandId: string; out ACmd: THbRegisteredCommand): Boolean;
begin
  FLock.Enter;
  try
    Result := FCommands.TryGetValue(ACommandId, ACmd);
  finally
    FLock.Leave;
  end;
end;

function THbCommandRouter.QuerySearchableCommands(const AKeyword: string;
  const AActiveScopeId: string): TArray<THbCommandItem>;
type
  TCommandCandidate = record
    Item: THbCommandItem;
    Source: IHbCommandSource;
  end;
var
  List: TList<THbCommandItem>;
  Candidates: TList<TCommandCandidate>;
  ProvList: TArray<IHbCommandProvider>;
  LowerKey: string;
  UpperScope: string;
  Cand: TCommandCandidate;
  Item: THbCommandItem;
  DisableInfo: IHbCommandDisableInfo;
  Prov: IHbCommandProvider;
  ExtItems: TArray<THbCommandItem>;
  ExtItem: THbCommandItem;
begin
  List := TList<THbCommandItem>.Create;
  Candidates := TList<TCommandCandidate>.Create;
  LowerKey := LowerCase(Trim(AKeyword));
  UpperScope := UpperCase(Trim(AActiveScopeId));

  // Step 1: Snapshot matching candidate items and provider list inside FLock
  FLock.Enter;
  try
    for var Pair in FCommands do
    begin
      var Cmd := Pair.Value;
      if not Cmd.IsPublic then
        Continue;
      if FIsReleaseBuild and Cmd.IsDevOnly then
        Continue;

      // Scope match: empty scope = global, or matching active scope
      if (Cmd.ScopeId <> '') and (UpperScope <> '') and (not SameText(Cmd.ScopeId, UpperScope)) then
        Continue;

      // Keyword match (Caption, VerbGroup, CommandID)
      if (LowerKey = '') or
         (Pos(LowerKey, LowerCase(Cmd.Item.Caption)) > 0) or
         (Pos(LowerKey, LowerCase(Cmd.Item.VerbGroup)) > 0) or
         (Pos(LowerKey, LowerCase(Cmd.Item.CommandID)) > 0) then
      begin
        Cand.Item := Cmd.Item;
        Cand.Source := Cmd.Source;
        Candidates.Add(Cand);
      end;
    end;

    ProvList := FProviders.ToArray;
  finally
    FLock.Leave;
  end;

  // Step 2: Evaluate source CanExecute and call external providers OUTSIDE FLock
  // Prevents deadlocking concurrent readers (e.g. CommandExists / Q01)
  try
    for Cand in Candidates do
    begin
      Item := Cand.Item;
      var LModeReason: string;
      if IsItemBlockedByMode(Item, LModeReason) then
      begin
        Item.Enabled := False;
        Item.DisabledReason := LModeReason;
        List.Add(Item);
        Continue;
      end;

      if Assigned(Cand.Source) then
      begin
        try
          Item.Enabled := Cand.Source.CanPreviewExecute(Item.CommandID);
        except
          Item.Enabled := False;
        end;
      end
      else
        Item.Enabled := True;

      // Registration stores DisabledReason:=''; refresh live reason when disabled.
      if Item.Enabled then
        Item.DisabledReason := ''
      else if Supports(Cand.Source, IHbCommandDisableInfo, DisableInfo) then
      begin
        try
          Item.DisabledReason := DisableInfo.GetDisabledReason(Item.CommandID);
        except
          Item.DisabledReason := '';
        end;
      end
      else
        Item.DisabledReason := '';

      List.Add(Item);
    end;

    for Prov in ProvList do
    begin
      try
        ExtItems := Prov.QueryCommands(AKeyword);
        for ExtItem in ExtItems do
        begin
          var LExtModeReason: string;
          Item := ExtItem;
          if IsItemBlockedByMode(Item, LExtModeReason) then
          begin
            Item.Enabled := False;
            Item.DisabledReason := LExtModeReason;
          end;
          List.Add(Item);
        end;
      except
        // Fail-soft on external provider fault
      end;
    end;

    Result := List.ToArray;
  finally
    Candidates.Free;
    List.Free;
  end;
end;

function THbCommandRouter.GetPublicCommandCount(const AActiveScopeId: string): Integer;
begin
  var Arr := QuerySearchableCommands('', AActiveScopeId);
  Result := Length(Arr);
end;

function THbCommandRouter.TryResolveShortcut(const ANormalizedShortcut: string;
  const AActiveScopeId: string; out ABinding: THbRegisteredCommand;
  out AProviders: TArray<IHbCommandProvider>): Boolean;
var
  P: THbCommandPriority;
  CmdId: string;
begin
  Result := False;
  SetLength(AProviders, 0);
  FLock.Enter;
  try
    for P := High(THbCommandPriority) downto Low(THbCommandPriority) do
    begin
      if FShortcutMap.TryGetValue(
           MakeConflictKey(ANormalizedShortcut, AActiveScopeId, P), CmdId) and
         FCommands.TryGetValue(CmdId, ABinding) then
      begin
        AProviders := FProviders.ToArray;
        Exit(True);
      end;
      if FShortcutMap.TryGetValue(
           MakeConflictKey(ANormalizedShortcut, '', P), CmdId) and
         FCommands.TryGetValue(CmdId, ABinding) then
      begin
        AProviders := FProviders.ToArray;
        Exit(True);
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

function THbCommandRouter.TryResolveCommand(const ACommandId: string;
  out ABinding: THbRegisteredCommand;
  out AProviders: TArray<IHbCommandProvider>): Boolean;
begin
  SetLength(AProviders, 0);
  FLock.Enter;
  try
    Result := FCommands.TryGetValue(ACommandId, ABinding);
    AProviders := FProviders.ToArray;
  finally
    FLock.Leave;
  end;
end;

/// <summary>
/// 只读登记表核对，锁内不做任何外部回调：解析快照与当前注册必须是同一次登记。
/// 注销、同 ID 替换、甚至同源同 ID 同属性的重新登记都会拿到新的 RegistrationId，
/// 因此旧快照一律判失效；属性相等不作为旧绑定仍有效的证据。
/// </summary>
function THbCommandRouter.BindingStillCurrent(const ABinding: THbRegisteredCommand): Boolean;
var
  Current: THbRegisteredCommand;
begin
  FLock.Enter;
  try
    if not FCommands.TryGetValue(ABinding.Item.CommandID, Current) then
      Exit(False);
    Result := (Current.RegistrationId = ABinding.RegistrationId) and
              (ABinding.RegistrationId <> 0);
  finally
    FLock.Leave;
  end;
end;

function THbCommandRouter.ExecuteViaProviders(const ACommandId, APayload: string;
  const AProviders: TArray<IHbCommandProvider>;
  out AReceipt: THbCommandReceipt): Boolean;
var
  Prov: IHbCommandProvider;
  ProvReceipt: THbCommandReceipt;
  LMode: TUserAssistanceMode;
  LModeReason: string;
  LBlockExternalAi: Boolean;
  LExtItems: TArray<THbCommandItem>;
  LExtItem: THbCommandItem;
begin
  LBlockExternalAi := GetModeBlockReason(LMode, LModeReason);
  AReceipt := THbCommandReceipt.Rejected(ACommandId, croNotFound,
    'No provider claimed command ' + ACommandId);
  for Prov in AProviders do
  begin
    if LBlockExternalAi then
    begin
      try
        LExtItems := Prov.QueryCommands(ACommandId);
        for LExtItem in LExtItems do
          if SameText(LExtItem.CommandID, ACommandId) and HbCommandRequiresAI(LExtItem) then
          begin
            AReceipt := THbCommandReceipt.Rejected(ACommandId, croDisabled, LModeReason);
            Exit(False);
          end;
      except
        on E: Exception do
        begin
          AReceipt := THbCommandReceipt.Rejected(ACommandId, croFailed,
            E.ClassName + ': ' + E.Message);
          Exit(False);
        end;
      end;
    end;

    ProvReceipt := Default(THbCommandReceipt);
    try
      if Prov.TryExecuteCommand(ACommandId, APayload, ProvReceipt) then
      begin
        if not ProvReceipt.Accepted then
          ProvReceipt.Accepted := True;
        AReceipt := ProvReceipt;
        Exit(True);
      end;
      // Fail-Closed: continue ONLY when provider explicitly says croNotFound.
      // Any disabled, drifted, denied, or failed verdict immediately halts chain!
      if ProvReceipt.Outcome <> croNotFound then
      begin
        AReceipt := ProvReceipt;
        Exit(False);
      end;
    except
      on E: Exception do
      begin
        AReceipt := THbCommandReceipt.Rejected(ACommandId, croFailed,
          E.ClassName + ': ' + E.Message);
        Exit(False);
      end;
    end;
  end;
  Result := False;
end;

/// <summary>
/// The single atomic gate shared by all execution entry points:
/// scope check -> build check -> registration identity check -> atomic TryExecute.
/// Never splits CanExecute vs Execute around unlocked callbacks cleanly to avoid TOCTOU.
/// </summary>
function THbCommandRouter.ExecuteBinding(const ABinding: THbRegisteredCommand;
  const AProviders: TArray<IHbCommandProvider>; const APayload: string;
  const AActiveScopeId: string; out AReceipt: THbCommandReceipt): Boolean;
var
  Source: IHbCommandSource;
  LModeReason: string;
begin
  if not ABinding.ScopeApplies(AActiveScopeId) then
  begin
    AReceipt := THbCommandReceipt.Rejected(ABinding.Item.CommandID, croDisabled,
      'Command scope does not match active scope');
    Exit(False);
  end;
  if not ABinding.SourceApplies(FIsReleaseBuild) then
  begin
    AReceipt := THbCommandReceipt.Rejected(ABinding.Item.CommandID, croDisabled,
      'Command not permitted in current build mode');
    Exit(False);
  end;
  if IsItemBlockedByMode(ABinding.Item, LModeReason) then
  begin
    AReceipt := THbCommandReceipt.Rejected(ABinding.Item.CommandID, croDisabled,
      LModeReason);
    Exit(False);
  end;

  Source := ABinding.Source;
  if not Assigned(Source) then
  begin
    if not BindingStillCurrent(ABinding) then
    begin
      AReceipt := THbCommandReceipt.Rejected(ABinding.Item.CommandID, croStaleContext,
        'Command binding invalidated before provider dispatch');
      Exit(False);
    end;
    Exit(ExecuteViaProviders(ABinding.Item.CommandID, APayload, AProviders, AReceipt));
  end;

  // Preview availability outside lock first (allows reentrant inspection hooks without
  // executing side-effects while stale); then re-verify RegistrationId right before TryExecute.
  try
    if not Source.CanPreviewExecute(ABinding.Item.CommandID) then
    begin
      AReceipt := THbCommandReceipt.Rejected(ABinding.Item.CommandID, croDisabled,
        'Command cannot execute in current state');
      Exit(False);
    end;
  except
    on E: Exception do
    begin
      AReceipt := THbCommandReceipt.Rejected(ABinding.Item.CommandID, croFailed,
        E.ClassName + ': ' + E.Message);
      Exit(False);
    end;
  end;

  if (not BindingStillCurrent(ABinding)) or
     (not ABinding.SourceApplies(FIsReleaseBuild)) then
  begin
    AReceipt := THbCommandReceipt.Rejected(ABinding.Item.CommandID, croStaleContext,
      'Command binding changed concurrently before execution');
    Exit(False);
  end;

  try
    Result := Source.TryExecute(ABinding.Item.CommandID, APayload, AReceipt);
  except
    on E: Exception do
    begin
      AReceipt := THbCommandReceipt.Rejected(ABinding.Item.CommandID, croFailed,
        E.ClassName + ': ' + E.Message);
      Result := False;
    end;
  end;
end;

function THbCommandRouter.TryDispatchShortcut(const AShortcutText,
  AActiveScopeId: string; AIsIMEActive, AIsEditorFocused: Boolean;
  out AReceipt: THbCommandReceipt): Boolean;
var
  NormShortcut: string;
  Binding: THbRegisteredCommand;
  Providers: TArray<IHbCommandProvider>;
begin
  // Rule 1: Never intercept during active IME composition
  if AIsIMEActive then
  begin
    AReceipt := THbCommandReceipt.Rejected('', croDisabled, 'Blocked during active IME');
    Exit(False);
  end;

  NormShortcut := NormalizeShortcut(AShortcutText);
  if NormShortcut = '' then
  begin
    AReceipt := THbCommandReceipt.Rejected('', croNotFound, 'Empty shortcut');
    Exit(False);
  end;

  // Rule 2: When editor has focus, do not intercept typing or standard editing keys
  if AIsEditorFocused then
  begin
    if (not (NormShortcut.Contains('CTRL') or NormShortcut.Contains('ALT'))) and
       (Length(NormShortcut) = 1) then
    begin
      AReceipt := THbCommandReceipt.Rejected('', croDisabled, 'Editor owns bare key');
      Exit(False);
    end;

    if (NormShortcut = 'CTRL+X') or (NormShortcut = 'CTRL+C') or (NormShortcut = 'CTRL+V') or
       (NormShortcut = 'CTRL+A') or (NormShortcut = 'CTRL+Z') or (NormShortcut = 'CTRL+Y') or
       (NormShortcut = 'DELETE') or (NormShortcut = 'BACKSPACE') then
    begin
      AReceipt := THbCommandReceipt.Rejected('', croDisabled, 'Editor owns editing shortcut');
      Exit(False);
    end;
  end;

  if not TryResolveShortcut(NormShortcut, AActiveScopeId, Binding, Providers) then
  begin
    AReceipt := THbCommandReceipt.Rejected('', croNotFound, 'Shortcut not bound');
    Exit(False);
  end;

  Result := ExecuteBinding(Binding, Providers, '', AActiveScopeId, AReceipt);
end;

function THbCommandRouter.DispatchShortcut(const AShortcutText: string;
  const AActiveScopeId: string; AIsIMEActive: Boolean;
  AIsEditorFocused: Boolean): Boolean;
var
  LReceipt: THbCommandReceipt;
begin
  Result := TryDispatchShortcut(AShortcutText, AActiveScopeId,
    AIsIMEActive, AIsEditorFocused, LReceipt);
end;

function THbCommandRouter.TryExecuteCommand(const ACommandId, APayload: string;
  out AReceipt: THbCommandReceipt): Boolean;
var
  Binding: THbRegisteredCommand;
  Providers: TArray<IHbCommandProvider>;
begin
  if not TryResolveCommand(ACommandId, Binding, Providers) then
  begin
    Exit(ExecuteViaProviders(ACommandId, APayload, Providers, AReceipt));
  end;

  Result := ExecuteBinding(Binding, Providers, APayload, '', AReceipt);
end;

function THbCommandRouter.ExecuteCommand(const ACommandId: string;
  const APayload: string): Boolean;
var
  LReceipt: THbCommandReceipt;
begin
  Result := TryExecuteCommand(ACommandId, APayload, LReceipt);
end;

function THbCommandRouter.TryExecuteCommandInScope(const ACommandId, APayload,
  AActiveScopeId: string; out AReceipt: THbCommandReceipt): Boolean;
var
  Binding: THbRegisteredCommand;
  Providers: TArray<IHbCommandProvider>;
begin
  if not TryResolveCommand(ACommandId, Binding, Providers) then
  begin
    AReceipt := THbCommandReceipt.Rejected(ACommandId, croNotFound,
      'Command not registered in router');
    Exit(False);
  end;
  Result := ExecuteBinding(Binding, Providers, APayload, AActiveScopeId, AReceipt);
end;

function THbCommandRouter.ExecuteCommandInScope(const ACommandId: string;
  const APayload: string; const AActiveScopeId: string): Boolean;
var
  LReceipt: THbCommandReceipt;
begin
  Result := TryExecuteCommandInScope(ACommandId, APayload, AActiveScopeId, LReceipt);
end;

end.
