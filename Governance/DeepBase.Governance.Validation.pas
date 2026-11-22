// AI-GENERATED
// DeepBase.Governance.Validation.pas
// 第六层：GateValidationEngine
// P0 修复：实现 7 条核心规则（之前为空壳）
//   INV-1: 裸奔 Action（无 Gate + 无 DueRef）
//   INV-2: L2/L3 Action 缺 DuePolicy
//   INV-3: L1+ Action 缺 EvidencePolicy
//   INV-4: L2+ Action 缺 Accountability
//   INV-5: Gate 无 Action（孤立门禁）
//   INV-6: Action 有 BridgeKey 但 Bridge 未注册
//   INV-7: Key 命名非法或重复
// P1 修复：实现 8 条治理规则（INV-8 至 INV-15），通过 RegisterExtendedRules 显式注册。

unit DeepBase.Governance.Validation;

interface

uses
  System.SysUtils,
  System.StrUtils,
  System.RegularExpressions,
  System.Generics.Collections,
  DeepBase.Governance.Types,
  DeepBase.Governance.Interfaces,
  DeepBase.Governance.Model,
  DeepBase.Governance.KeyResolver;

type
  /// 验证严重级别
  TValidationSeverity = (
    vsSevere,    // 严重：必须修复（阻断封版）
    vsWarning,   // 警告：建议修复
    vsInfo       // 信息：可忽略
  );

  /// 验证结果项
  TValidationIssue = record
    RuleId: string;
    Severity: TValidationSeverity;
    Message: string;
    TargetKey: string;
    Suggestion: string;
  end;

  /// 验证规则接口
  TValidationRule = reference to function(
    AKeyResolver: TKeyResolver): TArray<TValidationIssue>;

  /// 门禁验证引擎
  TGateValidationEngine = class
  private
    FKeyResolver: TKeyResolver;
    FRules: TList<TPair<string, TValidationRule>>;
    // GOV-023: cache Validate results so CountBySeverity / CanRelease /
    // ValidateSevere don't re-run the full O(rules*items) validation.
    FCachedResult: TArray<TValidationIssue>;
    FCacheValid: Boolean;
    FRouteRules: TList<TRouteRule>;
    FExtendedRulesRegistered: Boolean;
    procedure RegisterBuiltinRules;
    procedure InvalidateCache;

    // 辅助
    function MakeIssue(const ARuleId: string; ASeverity: TValidationSeverity;
      const AMessage, ATargetKey, ASuggestion: string): TValidationIssue;
    function IsValidKeyFormat(const AKey: string): Boolean;

    // P0 实现的 7 条核心规则
    function RuleINV1_NakedAction: TArray<TValidationIssue>;
    function RuleINV2_MissingDue: TArray<TValidationIssue>;
    function RuleINV3_MissingEvidence: TArray<TValidationIssue>;
    function RuleINV4_MissingAccountability: TArray<TValidationIssue>;
    function RuleINV5_OrphanGate: TArray<TValidationIssue>;
    function RuleINV6_UnregisteredBridge: TArray<TValidationIssue>;
    function RuleINV7_InvalidKey: TArray<TValidationIssue>;

    // P1 规则（通过 RegisterExtendedRules 显式注册）
    function RuleINV8_DuplicateKey: TArray<TValidationIssue>;
    function RuleINV9_CircularRoute: TArray<TValidationIssue>;
    function RuleINV10_UnreachableGate: TArray<TValidationIssue>;
    function RuleINV11_MissingFeedback: TArray<TValidationIssue>;
    function RuleINV12_L3NoSeal: TArray<TValidationIssue>;
    function RuleINV13_MissingProjection: TArray<TValidationIssue>;
    function RuleINV14_RiskMismatch: TArray<TValidationIssue>;
    function RuleINV15_EmptyField: TArray<TValidationIssue>;
  public
    constructor Create(AKeyResolver: TKeyResolver);
    destructor Destroy; override;

    procedure RegisterRule(const ARuleId: string; ARule: TValidationRule);
    procedure RegisterExtendedRules;
    procedure AddRouteRule(ARule: TRouteRule);
    procedure ClearRouteRules;

    function Validate: TArray<TValidationIssue>;
    function ValidateSevere: TArray<TValidationIssue>;
    function CountBySeverity(ASeverity: TValidationSeverity): Integer;

    /// PassGate 检查：SEVERE=0 即可封版
    function CanRelease: Boolean;

    /// <summary>Force the next Validate() call to re-run rules from scratch.</summary>
    procedure ResetCache;

    property ExtendedRulesRegistered: Boolean read FExtendedRulesRegistered;
  end;

implementation

{ TGateValidationEngine }

constructor TGateValidationEngine.Create(AKeyResolver: TKeyResolver);
begin
  inherited Create;
  FKeyResolver := AKeyResolver;
  FRules := TList<TPair<string, TValidationRule>>.Create;
  FCachedResult := nil;
  FCacheValid := False;
  FRouteRules := TList<TRouteRule>.Create;
  FExtendedRulesRegistered := False;
  RegisterBuiltinRules;
end;

destructor TGateValidationEngine.Destroy;
begin
  FRouteRules.Free;
  FRules.Free;
  inherited;
end;

procedure TGateValidationEngine.RegisterBuiltinRules;
begin
  // P0 实现（7 条核心规则）
  RegisterRule('INV-1', function(AKR: TKeyResolver): TArray<TValidationIssue>
    begin Result := RuleINV1_NakedAction; end);
  RegisterRule('INV-2', function(AKR: TKeyResolver): TArray<TValidationIssue>
    begin Result := RuleINV2_MissingDue; end);
  RegisterRule('INV-3', function(AKR: TKeyResolver): TArray<TValidationIssue>
    begin Result := RuleINV3_MissingEvidence; end);
  RegisterRule('INV-4', function(AKR: TKeyResolver): TArray<TValidationIssue>
    begin Result := RuleINV4_MissingAccountability; end);
  RegisterRule('INV-5', function(AKR: TKeyResolver): TArray<TValidationIssue>
    begin Result := RuleINV5_OrphanGate; end);
  RegisterRule('INV-6', function(AKR: TKeyResolver): TArray<TValidationIssue>
    begin Result := RuleINV6_UnregisteredBridge; end);
  RegisterRule('INV-7', function(AKR: TKeyResolver): TArray<TValidationIssue>
    begin Result := RuleINV7_InvalidKey; end);

  // P1 rules INV-8..INV-15 are intentionally opt-in. Existing callers keep the
  // P0-only rule set; call RegisterExtendedRules to add them.
end;

procedure TGateValidationEngine.RegisterExtendedRules;
begin
  if not FExtendedRulesRegistered then
  begin
    RegisterRule('INV-8', function(AKR: TKeyResolver): TArray<TValidationIssue>
      begin Result := RuleINV8_DuplicateKey; end);
    RegisterRule('INV-9', function(AKR: TKeyResolver): TArray<TValidationIssue>
      begin Result := RuleINV9_CircularRoute; end);
    RegisterRule('INV-10', function(AKR: TKeyResolver): TArray<TValidationIssue>
      begin Result := RuleINV10_UnreachableGate; end);
    RegisterRule('INV-11', function(AKR: TKeyResolver): TArray<TValidationIssue>
      begin Result := RuleINV11_MissingFeedback; end);
    RegisterRule('INV-12', function(AKR: TKeyResolver): TArray<TValidationIssue>
      begin Result := RuleINV12_L3NoSeal; end);
    RegisterRule('INV-13', function(AKR: TKeyResolver): TArray<TValidationIssue>
      begin Result := RuleINV13_MissingProjection; end);
    RegisterRule('INV-14', function(AKR: TKeyResolver): TArray<TValidationIssue>
      begin Result := RuleINV14_RiskMismatch; end);
    RegisterRule('INV-15', function(AKR: TKeyResolver): TArray<TValidationIssue>
      begin Result := RuleINV15_EmptyField; end);
    FExtendedRulesRegistered := True;
  end;
  InvalidateCache;
end;

procedure TGateValidationEngine.AddRouteRule(ARule: TRouteRule);
begin
  if ARule <> nil then
    FRouteRules.Add(ARule);
  InvalidateCache;
end;

procedure TGateValidationEngine.ClearRouteRules;
begin
  FRouteRules.Clear;
  InvalidateCache;
end;

procedure TGateValidationEngine.RegisterRule(const ARuleId: string;
  ARule: TValidationRule);
begin
  FRules.Add(TPair<string, TValidationRule>.Create(ARuleId, ARule));
  // New rule may produce new issues -> invalidate cache.
  InvalidateCache;
end;

procedure TGateValidationEngine.InvalidateCache;
begin
  FCachedResult := nil;
  FCacheValid := False;
end;

procedure TGateValidationEngine.ResetCache;
begin
  InvalidateCache;
end;

function TGateValidationEngine.MakeIssue(const ARuleId: string;
  ASeverity: TValidationSeverity;
  const AMessage, ATargetKey, ASuggestion: string): TValidationIssue;
begin
  Result.RuleId := ARuleId;
  Result.Severity := ASeverity;
  Result.Message := AMessage;
  Result.TargetKey := ATargetKey;
  Result.Suggestion := ASuggestion;
end;

function TGateValidationEngine.IsValidKeyFormat(const AKey: string): Boolean;
begin
  // Key 命名规范：小写字母 + 数字 + 下划线 + 点
  // 格式：[a-z_][a-z0-9_]*(\.[a-z_][a-z0-9_]*)*
  if AKey = '' then Exit(False);
  Result := TRegEx.IsMatch(AKey, '^[a-z_][a-z0-9_]*(\.[a-z_][a-z0-9_]*)*$');
end;

// ========== P0 规则实现 ==========

function TGateValidationEngine.RuleINV1_NakedAction: TArray<TValidationIssue>;
var
  LIssues: TList<TValidationIssue>;
  LAction: TAction;
  LSeverity: TValidationSeverity;
begin
  // INV-1: 裸奔 Action — Action 无 GateKey 且无 DueRef
  // L0：Info（可不治理）；L1+：Severe
  LIssues := TList<TValidationIssue>.Create;
  try
    for LAction in FKeyResolver.GetAllActions do
    begin
      if (LAction.GateKey = '') and (LAction.DueRef = '') then
      begin
        if LAction.RiskLevel >= rlL1 then
          LSeverity := vsSevere
        else
          LSeverity := vsInfo;

        LIssues.Add(MakeIssue('INV-1', LSeverity,
          Format('Naked Action: "%s" (L%d) has no GateKey and no DueRef',
            [LAction.Key, Ord(LAction.RiskLevel)]),
          LAction.Key,
          'Assign a GateKey or DueRef to bring this action under governance'));
      end;
    end;
    Result := LIssues.ToArray;
  finally
    LIssues.Free;
  end;
end;

function TGateValidationEngine.RuleINV2_MissingDue: TArray<TValidationIssue>;
var
  LIssues: TList<TValidationIssue>;
  LAction: TAction;
begin
  // INV-2: L2/L3 Action 必须有 DueRef
  LIssues := TList<TValidationIssue>.Create;
  try
    for LAction in FKeyResolver.GetAllActions do
    begin
      if (LAction.RiskLevel >= rlL2) and (LAction.DueRef = '') then
      begin
        LIssues.Add(MakeIssue('INV-2', vsSevere,
          Format('L%d Action "%s" has no DueRef',
            [Ord(LAction.RiskLevel), LAction.Key]),
          LAction.Key,
          'L2+ Actions must declare DueRef for compliance judgment'));
      end;
    end;
    Result := LIssues.ToArray;
  finally
    LIssues.Free;
  end;
end;

function TGateValidationEngine.RuleINV3_MissingEvidence: TArray<TValidationIssue>;
var
  LIssues: TList<TValidationIssue>;
  LAction: TAction;
  LSeverity: TValidationSeverity;
begin
  // INV-3: L1+ Action 应有 EvidencePolicy（当前 Model 未建 EvidencePolicyRef 字段，
  // 用 DueRef 作为存在代理；真正的 EvidencePolicy 在 P10 封存补救层引入）
  // L1：Warning；L2+：Severe
  LIssues := TList<TValidationIssue>.Create;
  try
    for LAction in FKeyResolver.GetAllActions do
    begin
      if (LAction.RiskLevel >= rlL1) and (LAction.DueRef = '') then
      begin
        if LAction.RiskLevel >= rlL2 then
          LSeverity := vsSevere
        else
          LSeverity := vsWarning;

        LIssues.Add(MakeIssue('INV-3', LSeverity,
          Format('L%d Action "%s" lacks EvidencePolicy (proxied via DueRef in P01)',
            [Ord(LAction.RiskLevel), LAction.Key]),
          LAction.Key,
          'Declare DueRef or EvidencePolicyRef to enable evidence recording'));
      end;
    end;
    Result := LIssues.ToArray;
  finally
    LIssues.Free;
  end;
end;

function TGateValidationEngine.RuleINV4_MissingAccountability: TArray<TValidationIssue>;
var
  LIssues: TList<TValidationIssue>;
  LAction: TAction;
begin
  // INV-4: L2+ Action 应有 Accountability
  // P01 阶段：用 DueRef 包含 'accountability' 关键字作为代理
  // 真正的 Accountability 对象在 P03 主体责任层引入
  LIssues := TList<TValidationIssue>.Create;
  try
    for LAction in FKeyResolver.GetAllActions do
    begin
      if LAction.RiskLevel >= rlL2 then
      begin
        if (LAction.DueRef = '') or
           (not ContainsText(LAction.DueRef, 'accountability')) then
        begin
          LIssues.Add(MakeIssue('INV-4', vsWarning,
            Format('L%d Action "%s" may lack Accountability binding',
              [Ord(LAction.RiskLevel), LAction.Key]),
            LAction.Key,
            'Ensure DueRef includes accountability (P03 will add proper Actor objects)'));
        end;
      end;
    end;
    Result := LIssues.ToArray;
  finally
    LIssues.Free;
  end;
end;

function TGateValidationEngine.RuleINV5_OrphanGate: TArray<TValidationIssue>;
var
  LIssues: TList<TValidationIssue>;
  LGate: TAccessGate;
begin
  // INV-5: Gate 无任何 Action 关联（孤立门禁）
  LIssues := TList<TValidationIssue>.Create;
  try
    for LGate in FKeyResolver.GetAllGates do
    begin
      // Entry 类型的 Gate 可以不直接关联 Action（用于纯导航）
      // 但 Action 类型的 Gate 必须有 Action
      if (LGate.GateType = gtAction) and (LGate.ActionKeys.Count = 0) then
      begin
        LIssues.Add(MakeIssue('INV-5', vsSevere,
          Format('Orphan Gate: "%s" (type=Action) has no ActionKey linked', [LGate.Key]),
          LGate.Key,
          'Add at least one ActionKey or change GateType to Entry'));
      end;
    end;
    Result := LIssues.ToArray;
  finally
    LIssues.Free;
  end;
end;

function TGateValidationEngine.RuleINV6_UnregisteredBridge: TArray<TValidationIssue>;
var
  LIssues: TList<TValidationIssue>;
  LAction: TAction;
  LBridgeKey: string;
begin
  // INV-6: Action 的 BridgeKey 必须已注册
  LIssues := TList<TValidationIssue>.Create;
  try
    for LAction in FKeyResolver.GetAllActions do
    begin
      for LBridgeKey in LAction.BridgeKeys do
      begin
        if not FKeyResolver.IsBridgeRegistered(LBridgeKey) then
        begin
          LIssues.Add(MakeIssue('INV-6', vsSevere,
            Format('Action "%s" references unregistered Bridge "%s"',
              [LAction.Key, LBridgeKey]),
            LAction.Key,
            'Register the Bridge before binding it to an Action'));
        end;
      end;
    end;
    Result := LIssues.ToArray;
  finally
    LIssues.Free;
  end;
end;

function TGateValidationEngine.RuleINV7_InvalidKey: TArray<TValidationIssue>;
var
  LIssues: TList<TValidationIssue>;
  LAction: TAction;
  LGate: TAccessGate;
  LAbility: TAbility;
  LField: TContextField;
begin
  // INV-7: Key 命名必须符合规范（小写 + 点 + 下划线 + 数字）
  LIssues := TList<TValidationIssue>.Create;
  try
    for LAction in FKeyResolver.GetAllActions do
      if not IsValidKeyFormat(LAction.Key) then
        LIssues.Add(MakeIssue('INV-7', vsSevere,
          Format('Invalid Action Key format: "%s"', [LAction.Key]),
          LAction.Key,
          'Use lowercase letters, digits, underscores, and dots (e.g. customer.save)'));

    for LGate in FKeyResolver.GetAllGates do
      if not IsValidKeyFormat(LGate.Key) then
        LIssues.Add(MakeIssue('INV-7', vsSevere,
          Format('Invalid Gate Key format: "%s"', [LGate.Key]),
          LGate.Key,
          'Use lowercase letters, digits, underscores, and dots'));

    for LAbility in FKeyResolver.GetAllAbilities do
      if not IsValidKeyFormat(LAbility.Key) then
        LIssues.Add(MakeIssue('INV-7', vsSevere,
          Format('Invalid Ability Key format: "%s"', [LAbility.Key]),
          LAbility.Key,
          'Use lowercase letters, digits, underscores, and dots'));

    for LField in FKeyResolver.GetAllFields do
      if not IsValidKeyFormat(LField.Key) then
        LIssues.Add(MakeIssue('INV-7', vsSevere,
          Format('Invalid Field Key format: "%s"', [LField.Key]),
          LField.Key,
          'Use lowercase letters, digits, underscores, and dots'));

    Result := LIssues.ToArray;
  finally
    LIssues.Free;
  end;
end;

// ========== P1 规则实现（INV-8 至 INV-15，需显式注册） ==========

function TGateValidationEngine.RuleINV8_DuplicateKey: TArray<TValidationIssue>;
var
  LIssues: TList<TValidationIssue>;
  LNamespaces: TDictionary<string, string>;
  LGate: TAccessGate;
  LAction: TAction;
  LAbility: TAbility;
  LField: TContextField;

  procedure AddKey(const AKey, ANamespace: string);
  var
    LExisting: string;
  begin
    if AKey = '' then
      Exit;

    if LNamespaces.TryGetValue(AKey, LExisting) then
      LIssues.Add(MakeIssue('INV-8', vsSevere,
        Format('Duplicate key "%s" across namespaces: %s and %s',
          [AKey, LExisting, ANamespace]),
        AKey,
        'Use a globally unique key or add an explicit namespace prefix'))
    else
      LNamespaces.Add(AKey, ANamespace);
  end;

begin
  LIssues := TList<TValidationIssue>.Create;
  LNamespaces := TDictionary<string, string>.Create;
  try
    for LGate in FKeyResolver.GetAllGates do
      if LGate <> nil then
        AddKey(LGate.Key, 'Gate');

    for LAction in FKeyResolver.GetAllActions do
      if LAction <> nil then
        AddKey(LAction.Key, 'Action');

    for LAbility in FKeyResolver.GetAllAbilities do
      if LAbility <> nil then
        AddKey(LAbility.Key, 'Ability');

    for LField in FKeyResolver.GetAllFields do
      if LField <> nil then
        AddKey(LField.Key, 'Field');

    Result := LIssues.ToArray;
  finally
    LNamespaces.Free;
    LIssues.Free;
  end;
end;

function TGateValidationEngine.RuleINV9_CircularRoute: TArray<TValidationIssue>;
var
  LIssues: TList<TValidationIssue>;
  LParentColor: TDictionary<string, Integer>;
  LRouteColor: TDictionary<string, Integer>;
  LRouteGraph: TObjectDictionary<string, TList<string>>;
  LGate: TAccessGate;
  LRule: TRouteRule;
  LVertex: string;

  procedure VisitParent(const AKey: string);
  var
    LNode: TAccessGate;
    LParentNode: TAccessGate;
    LParentKey: string;
  begin
    if not LParentColor.ContainsKey(AKey) then
      LParentColor.Add(AKey, 0);
    if LParentColor[AKey] <> 0 then
      Exit;

    LParentColor[AKey] := 1;
    LNode := FKeyResolver.ResolveGateKey(AKey);
    if LNode <> nil then
    begin
      LParentKey := LNode.ParentKey;
      if LParentKey <> '' then
      begin
        LParentNode := FKeyResolver.ResolveGateKey(LParentKey);
        if LParentNode <> nil then
        begin
          if not LParentColor.ContainsKey(LParentKey) then
            LParentColor.Add(LParentKey, 0);
          case LParentColor[LParentKey] of
            0: VisitParent(LParentKey);
            1: LIssues.Add(MakeIssue('INV-9', vsSevere,
              Format('Circular gate parent hierarchy detected: "%s" -> "%s"',
                [AKey, LParentKey]),
              AKey,
              'Break the ParentKey cycle between access gates'));
          end;
        end;
      end;
    end;
    LParentColor[AKey] := 2;
  end;

  procedure EnsureRouteVertex(const AKey: string);
  begin
    if not LRouteGraph.ContainsKey(AKey) then
      LRouteGraph.Add(AKey, TList<string>.Create);
    if not LRouteColor.ContainsKey(AKey) then
      LRouteColor.Add(AKey, 0);
  end;

  procedure AddRouteEdge(const ASource, ATarget: string);
  var
    LList: TList<string>;
  begin
    EnsureRouteVertex(ASource);
    EnsureRouteVertex(ATarget);
    if LRouteGraph.TryGetValue(ASource, LList) then
      LList.Add(ATarget);
  end;

  procedure VisitRoute(const AKey: string);
  var
    LList: TList<string>;
    LNextKey: string;
  begin
    if not LRouteColor.ContainsKey(AKey) then
      LRouteColor.Add(AKey, 0);
    if LRouteColor[AKey] <> 0 then
      Exit;

    LRouteColor[AKey] := 1;
    if LRouteGraph.TryGetValue(AKey, LList) then
    begin
      for LNextKey in LList do
      begin
        if not LRouteColor.ContainsKey(LNextKey) then
          LRouteColor.Add(LNextKey, 0);
        case LRouteColor[LNextKey] of
          0: VisitRoute(LNextKey);
          1: LIssues.Add(MakeIssue('INV-9', vsSevere,
            Format('Circular route graph detected: "%s" -> "%s"',
              [AKey, LNextKey]),
            AKey,
            'Remove or disable route rules that form a cycle'));
        end;
      end;
    end;
    LRouteColor[AKey] := 2;
  end;

begin
  LIssues := TList<TValidationIssue>.Create;
  LParentColor := TDictionary<string, Integer>.Create;
  LRouteColor := TDictionary<string, Integer>.Create;
  LRouteGraph := TObjectDictionary<string, TList<string>>.Create([doOwnsValues]);
  try
    for LGate in FKeyResolver.GetAllGates do
    begin
      if LGate = nil then
        Continue;
      if not LParentColor.ContainsKey(LGate.Key) then
        LParentColor.Add(LGate.Key, 0);
      if LParentColor[LGate.Key] = 0 then
        VisitParent(LGate.Key);
    end;

    for LRule in FRouteRules do
      if (LRule <> nil) and LRule.Enabled and (LRule.TargetType = rttGate) then
        AddRouteEdge(LRule.SourceGateKey, LRule.TargetKey);

    for LVertex in LRouteGraph.Keys do
      if LRouteColor[LVertex] = 0 then
        VisitRoute(LVertex);

    Result := LIssues.ToArray;
  finally
    LRouteGraph.Free;
    LRouteColor.Free;
    LParentColor.Free;
    LIssues.Free;
  end;
end;

function TGateValidationEngine.RuleINV10_UnreachableGate: TArray<TValidationIssue>;
var
  LIssues: TList<TValidationIssue>;
  LReferenced: TDictionary<string, Boolean>;
  LGate: TAccessGate;
  LAction: TAction;
  LField: TContextField;
  LKey: string;
  LRule: TRouteRule;
begin
  LIssues := TList<TValidationIssue>.Create;
  LReferenced := TDictionary<string, Boolean>.Create;
  try
    for LAction in FKeyResolver.GetAllActions do
      if (LAction <> nil) and (LAction.GateKey <> '') then
        LReferenced.AddOrSetValue(LAction.GateKey, True);

    for LField in FKeyResolver.GetAllFields do
      if LField <> nil then
        for LKey in LField.GateKeys do
          if LKey <> '' then
            LReferenced.AddOrSetValue(LKey, True);

    for LRule in FRouteRules do
      if (LRule <> nil) and LRule.Enabled and (LRule.TargetType = rttGate) then
        LReferenced.AddOrSetValue(LRule.TargetKey, True);

    for LGate in FKeyResolver.GetAllGates do
    begin
      if LGate = nil then
        Continue;

      if (LGate.GateType <> gtEntry) and (LGate.ParentKey = '') and
         (not LReferenced.ContainsKey(LGate.Key)) then
        LIssues.Add(MakeIssue('INV-10', vsWarning,
          Format('Unreachable Gate: "%s" has no parent, action, field, or enabled route reference',
            [LGate.Key]),
          LGate.Key,
          'Add an entry path, link an action/field, or target this gate with an enabled route rule'));

      if (LGate.ParentKey <> '') and
         (FKeyResolver.ResolveGateKey(LGate.ParentKey) = nil) then
        LIssues.Add(MakeIssue('INV-10', vsWarning,
          Format('Gate "%s" references missing parent gate "%s"',
            [LGate.Key, LGate.ParentKey]),
          LGate.Key,
          'Register the parent gate or clear the broken ParentKey'));
    end;

    Result := LIssues.ToArray;
  finally
    LReferenced.Free;
    LIssues.Free;
  end;
end;

function TGateValidationEngine.RuleINV11_MissingFeedback: TArray<TValidationIssue>;
var
  LIssues: TList<TValidationIssue>;
  LGate: TAccessGate;
  LCond: TGateCondition;
  LAction: TAction;
begin
  LIssues := TList<TValidationIssue>.Create;
  try
    for LGate in FKeyResolver.GetAllGates do
      if LGate <> nil then
        for LCond in LGate.Conditions do
          if (LCond <> nil) and (Trim(LCond.BlockedMessage) = '') then
            LIssues.Add(MakeIssue('INV-11', vsWarning,
              Format('Gate "%s" condition kind=%d has no BlockedMessage',
                [LGate.Key, Ord(LCond.Kind)]),
              LGate.Key,
              'Provide a BlockedMessage so blocked users receive actionable feedback'));

    for LAction in FKeyResolver.GetAllActions do
      if (LAction <> nil) and (not LAction.Enabled) and
         (Trim(LAction.DisabledReason) = '') then
        LIssues.Add(MakeIssue('INV-11', vsWarning,
          Format('Disabled Action "%s" has no DisabledReason', [LAction.Key]),
          LAction.Key,
          'Explain why this action is disabled'));

    Result := LIssues.ToArray;
  finally
    LIssues.Free;
  end;
end;

function TGateValidationEngine.RuleINV12_L3NoSeal: TArray<TValidationIssue>;
var
  LIssues: TList<TValidationIssue>;
  LAction: TAction;
  LGate: TAccessGate;
  LCond: TGateCondition;
  LHasSeal: Boolean;
begin
  LIssues := TList<TValidationIssue>.Create;
  try
    for LAction in FKeyResolver.GetAllActions do
    begin
      if (LAction = nil) or (LAction.RiskLevel <> rlL3) then
        Continue;

      LGate := nil;
      LHasSeal := False;
      if LAction.GateKey <> '' then
      begin
        LGate := FKeyResolver.ResolveGateKey(LAction.GateKey);
        if LGate <> nil then
          for LCond in LGate.Conditions do
            if (LCond <> nil) and (LCond.Kind = gckSeal) then
            begin
              LHasSeal := True;
              Break;
            end;
      end;

      if (LGate = nil) or (not LHasSeal) then
        LIssues.Add(MakeIssue('INV-12', vsSevere,
          Format('L3 Action "%s" must be guarded by a registered gate with a gckSeal condition',
            [LAction.Key]),
          LAction.Key,
          'Bind this L3 action to a registered gate that includes a seal condition'));
    end;

    Result := LIssues.ToArray;
  finally
    LIssues.Free;
  end;
end;

function TGateValidationEngine.RuleINV13_MissingProjection: TArray<TValidationIssue>;
var
  LIssues: TList<TValidationIssue>;
  LFields: TArray<TContextField>;
  LGate: TAccessGate;
  LField: TContextField;
  LKey: string;
  LProblem: string;
  LListed: Boolean;
begin
  LIssues := TList<TValidationIssue>.Create;
  try
    LFields := FKeyResolver.GetAllFields;
    for LGate in FKeyResolver.GetAllGates do
    begin
      if LGate = nil then
        Continue;

      LProblem := '';
      if Trim(LGate.DisplayName) = '' then
        LProblem := 'empty DisplayName'
      else if LGate.FieldKey <> '' then
      begin
        if FKeyResolver.ResolveField(LGate.FieldKey) = nil then
          LProblem := Format('missing ContextField "%s"', [LGate.FieldKey]);
      end
      else if Length(LFields) > 0 then
      begin
        LListed := False;
        for LField in LFields do
        begin
          if LField <> nil then
            for LKey in LField.GateKeys do
              if LKey = LGate.Key then
              begin
                LListed := True;
                Break;
              end;
          if LListed then
            Break;
        end;

        if not LListed then
          LProblem := 'no ContextField projection';
      end;

      if LProblem <> '' then
        LIssues.Add(MakeIssue('INV-13', vsWarning,
          Format('Missing gate projection for "%s": %s', [LGate.Key, LProblem]),
          LGate.Key,
          'Set DisplayName and bind the gate through FieldKey or ContextField.GateKeys'));
    end;

    Result := LIssues.ToArray;
  finally
    LIssues.Free;
  end;
end;

function TGateValidationEngine.RuleINV14_RiskMismatch: TArray<TValidationIssue>;
var
  LIssues: TList<TValidationIssue>;
  LAction: TAction;
  LGate: TAccessGate;
  LRule: TRouteRule;
  LTargetAction: TAction;
begin
  LIssues := TList<TValidationIssue>.Create;
  try
    for LAction in FKeyResolver.GetAllActions do
    begin
      if (LAction = nil) or (LAction.RiskLevel < rlL2) or
         (LAction.GateKey = '') then
        Continue;

      LGate := FKeyResolver.ResolveGateKey(LAction.GateKey);
      if (LGate <> nil) and (LGate.GateType in [gtAction, gtRoute]) and
         (LGate.Conditions.Count = 0) then
        LIssues.Add(MakeIssue('INV-14', vsSevere,
          Format('High-risk Action "%s" is guarded by empty gate "%s"',
            [LAction.Key, LAction.GateKey]),
          LAction.Key,
          'Add conditions to the gate before executing this L2+ action'));
    end;

    for LRule in FRouteRules do
    begin
      if (LRule = nil) or (not LRule.Enabled) or
         (LRule.TargetType <> rttAction) then
        Continue;

      LTargetAction := FKeyResolver.ResolveActionKey(LRule.TargetKey);
      if (LTargetAction <> nil) and
         (Ord(LRule.RiskLevel) < Ord(LTargetAction.RiskLevel)) then
        LIssues.Add(MakeIssue('INV-14', vsSevere,
          Format('Route rule "%s" risk L%d is lower than target Action "%s" risk L%d',
            [LRule.Id, Ord(LRule.RiskLevel), LTargetAction.Key,
             Ord(LTargetAction.RiskLevel)]),
          LTargetAction.Key,
          'Raise the route rule risk level to match or exceed the target action risk'));
    end;

    Result := LIssues.ToArray;
  finally
    LIssues.Free;
  end;
end;

function TGateValidationEngine.RuleINV15_EmptyField: TArray<TValidationIssue>;
var
  LIssues: TList<TValidationIssue>;
  LField: TContextField;
  LAbility: TAbility;
begin
  LIssues := TList<TValidationIssue>.Create;
  try
    for LField in FKeyResolver.GetAllFields do
      if (LField <> nil) and
         ((Trim(LField.DisplayName) = '') or
          ((LField.GateKeys.Count = 0) and (LField.ActionKeys.Count = 0))) then
        LIssues.Add(MakeIssue('INV-15', vsWarning,
          Format('ContextField "%s" has an empty DisplayName or no GateKey/ActionKey projection',
            [LField.Key]),
          LField.Key,
          'Provide a DisplayName and link at least one gate or action'));

    for LAbility in FKeyResolver.GetAllAbilities do
      if (LAbility <> nil) and (Trim(LAbility.DisplayName) = '') then
        LIssues.Add(MakeIssue('INV-15', vsWarning,
          Format('Ability "%s" has an empty DisplayName', [LAbility.Key]),
          LAbility.Key,
          'Provide a DisplayName for this ability'));

    Result := LIssues.ToArray;
  finally
    LIssues.Free;
  end;
end;

// ========== 执行与统计 ==========

function TGateValidationEngine.Validate: TArray<TValidationIssue>;
var
  LAllIssues: TList<TValidationIssue>;
  LPair: TPair<string, TValidationRule>;
  LIssues: TArray<TValidationIssue>;
  LIssue: TValidationIssue;
begin
  // GOV-023: return cached result on subsequent calls. Callers that mutate
  // the underlying KeyResolver should call ResetCache.
  if FCacheValid then
    Exit(FCachedResult);

  LAllIssues := TList<TValidationIssue>.Create;
  try
    for LPair in FRules do
    begin
      LIssues := LPair.Value(FKeyResolver);
      for LIssue in LIssues do
        LAllIssues.Add(LIssue);
    end;
    Result := LAllIssues.ToArray;
  finally
    LAllIssues.Free;
  end;

  FCachedResult := Result;
  FCacheValid := True;
end;

function TGateValidationEngine.ValidateSevere: TArray<TValidationIssue>;
var
  LAll: TArray<TValidationIssue>;
  LFiltered: TList<TValidationIssue>;
  LIssue: TValidationIssue;
begin
  LAll := Validate; // cached after first call
  LFiltered := TList<TValidationIssue>.Create;
  try
    for LIssue in LAll do
      if LIssue.Severity = vsSevere then
        LFiltered.Add(LIssue);
    Result := LFiltered.ToArray;
  finally
    LFiltered.Free;
  end;
end;

function TGateValidationEngine.CountBySeverity(
  ASeverity: TValidationSeverity): Integer;
var
  LAll: TArray<TValidationIssue>;
  LIssue: TValidationIssue;
begin
  Result := 0;
  LAll := Validate; // cached after first call
  for LIssue in LAll do
    if LIssue.Severity = ASeverity then
      Inc(Result);
end;

function TGateValidationEngine.CanRelease: Boolean;
begin
  // PassGate：SEVERE=0 即可封版
  Result := CountBySeverity(vsSevere) = 0;
end;

end.
