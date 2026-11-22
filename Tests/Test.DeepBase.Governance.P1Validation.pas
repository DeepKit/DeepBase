unit Test.DeepBase.Governance.P1Validation;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  DeepBase.Governance.Types,
  DeepBase.Governance.Model,
  DeepBase.Governance.KeyResolver,
  DeepBase.Governance.Validation;

type
  [TestFixture]
  TGovernanceP1ValidationTests = class
  private
    FKR: TKeyResolver;
    FEngine: TGateValidationEngine;
    function HasRule(const AIssues: TArray<TValidationIssue>; const ARuleId: string): Boolean;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure INV8_DetectsCrossNamespaceDuplicateKey;
    [Test] procedure INV9_DetectsGateParentCycleAndRouteCycle;
    [Test] procedure INV10_DetectsUnreachableGate;
    [Test] procedure INV11_DetectsMissingFeedbackAndDisabledReason;
    [Test] procedure INV12_DetectsL3ActionWithoutSealCondition;
    [Test] procedure INV13_DetectsMissingProjectionDisplayNameOrBrokenField;
    [Test] procedure INV14_DetectsRiskMismatchOnEmptyGateOrLowerRiskRoute;
    [Test] procedure INV15_DetectsEmptyFieldAndAbilityDisplayName;
    [Test] procedure CleanExtendedConfigPassesCanRelease;
  end;

implementation

function TGovernanceP1ValidationTests.HasRule(const AIssues: TArray<TValidationIssue>;
  const ARuleId: string): Boolean;
var
  I: TValidationIssue;
begin
  Result := False;
  for I in AIssues do
    if I.RuleId = ARuleId then
      Exit(True);
end;

procedure TGovernanceP1ValidationTests.Setup;
begin
  FKR := TKeyResolver.Create;
  FEngine := TGateValidationEngine.Create(FKR);
  FEngine.RegisterExtendedRules;
  // Idempotent second call must not fail or duplicate rules
  FEngine.RegisterExtendedRules;
end;

procedure TGovernanceP1ValidationTests.TearDown;
begin
  FEngine.Free;
  FKR.Free;
end;

procedure TGovernanceP1ValidationTests.INV8_DetectsCrossNamespaceDuplicateKey;
begin
  FKR.RegisterGate(TAccessGate.Create('dup.key', 'G', gtEntry));
  FKR.RegisterAction(TAction.Create('dup.key', 'A', rlL0, 'dup.key'));
  Assert.IsTrue(HasRule(FEngine.Validate, 'INV-8'));
end;

procedure TGovernanceP1ValidationTests.INV9_DetectsGateParentCycleAndRouteCycle;
var
  R1, R2: TRouteRule;
begin
  FKR.RegisterGate(TAccessGate.Create('g.a', 'GA', gtAction, 'g.b'));
  FKR.RegisterGate(TAccessGate.Create('g.b', 'GB', gtAction, 'g.a'));
  Assert.IsTrue(HasRule(FEngine.Validate, 'INV-9'));

  FEngine.Free;
  FKR.Free;
  FKR := TKeyResolver.Create;
  FEngine := TGateValidationEngine.Create(FKR);
  FEngine.RegisterExtendedRules;
  FKR.RegisterGate(TAccessGate.Create('r.a', 'RA', gtRoute));
  FKR.RegisterGate(TAccessGate.Create('r.b', 'RB', gtRoute));
  R1 := TRouteRule.Create('rr1', 'r.a', 'true', rttGate, 'r.b');
  R2 := TRouteRule.Create('rr2', 'r.b', 'true', rttGate, 'r.a');
  try
    FEngine.AddRouteRule(R1);
    FEngine.AddRouteRule(R2);
    Assert.IsTrue(HasRule(FEngine.Validate, 'INV-9'));
  finally
    FEngine.ClearRouteRules;
    R2.Free;
    R1.Free;
  end;
end;

procedure TGovernanceP1ValidationTests.INV10_DetectsUnreachableGate;
begin
  FKR.RegisterGate(TAccessGate.Create('orphan.route', 'Orphan', gtRoute));
  Assert.IsTrue(HasRule(FEngine.Validate, 'INV-10'));
end;

procedure TGovernanceP1ValidationTests.INV11_DetectsMissingFeedbackAndDisabledReason;
var
  G: TAccessGate;
  A: TAction;
begin
  G := TAccessGate.Create('g.nofb', 'NoFB', gtAction);
  G.AddCondition(TGateCondition.Create(gckPermission, 'true', 'desc', ''));
  G.AddActionKey('a.dis');
  FKR.RegisterGate(G);
  A := TAction.Create('a.dis', 'Disabled', rlL0, 'g.nofb');
  A.Enabled := False;
  A.DisabledReason := '';
  FKR.RegisterAction(A);
  Assert.IsTrue(HasRule(FEngine.Validate, 'INV-11'));
end;

procedure TGovernanceP1ValidationTests.INV12_DetectsL3ActionWithoutSealCondition;
var
  G: TAccessGate;
begin
  G := TAccessGate.Create('g.l3', 'L3Gate', gtAction);
  G.AddCondition(TGateCondition.Create(gckPermission, 'true', 'perm', 'blocked'));
  G.AddActionKey('a.l3');
  FKR.RegisterGate(G);
  FKR.RegisterAction(TAction.Create('a.l3', 'HighRisk', rlL3, 'g.l3', 'due.l3', 'p.l3'));
  Assert.IsTrue(HasRule(FEngine.Validate, 'INV-12'));
end;

procedure TGovernanceP1ValidationTests.INV13_DetectsMissingProjectionDisplayNameOrBrokenField;
begin
  FKR.RegisterGate(TAccessGate.Create('g.noproj', '', gtEntry, '', 'missing.field'));
  Assert.IsTrue(HasRule(FEngine.Validate, 'INV-13'));
end;

procedure TGovernanceP1ValidationTests.INV14_DetectsRiskMismatchOnEmptyGateOrLowerRiskRoute;
var
  G: TAccessGate;
begin
  G := TAccessGate.Create('g.empty', 'EmptyGate', gtAction);
  G.AddActionKey('a.l2');
  FKR.RegisterGate(G);
  FKR.RegisterAction(TAction.Create('a.l2', 'MidRisk', rlL2, 'g.empty', 'due.l2', 'p.l2'));
  Assert.IsTrue(HasRule(FEngine.Validate, 'INV-14'));
end;

procedure TGovernanceP1ValidationTests.INV15_DetectsEmptyFieldAndAbilityDisplayName;
begin
  FKR.RegisterField(TContextField.Create('f.empty', ''));
  FKR.RegisterAbility(TAbility.Create('ab.empty', ''));
  Assert.IsTrue(HasRule(FEngine.Validate, 'INV-15'));
end;

procedure TGovernanceP1ValidationTests.CleanExtendedConfigPassesCanRelease;
var
  F: TContextField;
  G: TAccessGate;
begin
  F := TContextField.Create('field.main', 'Main Field');
  F.AddGateKey('gate.l3');
  F.AddActionKey('act.l3');
  FKR.RegisterField(F);

  G := TAccessGate.Create('gate.l3', 'Sealed L3 Gate', gtAction, '', 'field.main');
  G.AddCondition(TGateCondition.Create(gckSeal, 'true', 'seal', 'Seal required'));
  G.AddActionKey('act.l3');
  FKR.RegisterGate(G);

  FKR.RegisterAction(TAction.Create('act.l3', 'Sealed Action', rlL3, 'gate.l3', 'due.l3', 'purpose.l3'));
  Assert.IsTrue(FEngine.CanRelease, 'Clean sealed L3 config must pass CanRelease with P1 rules enabled');
end;

initialization
  TDUnitX.RegisterTestFixture(TGovernanceP1ValidationTests);

end.
