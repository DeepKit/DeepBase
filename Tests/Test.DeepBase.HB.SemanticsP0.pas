{ ============================================================================
  Test.DeepBase.HB.SemanticsP0 - DUnitX Suite for P0 Semantics, PureToolMode
                                 Router Filtering & Commitment Gate UI
  ============================================================================ }

unit Test.DeepBase.HB.SemanticsP0;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  DUnitX.TestFramework,
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.UITypes,
  Vcl.Forms,
  Vcl.Controls,
  Vcl.ExtCtrls,
  DeepBase.EHAI.Types,
  DeepBase.Gate.Verdict,
  DeepBase.ICS.Provenance,
  DeepBase.ICS.Dependency,
  DeepBase.HB.Semantics.Types,
  DeepBase.HB.CommandPalette.Types,
  DeepBase.HB.Command.Router,
  DeepBase.VCL.HB.CommitmentGate;

type
  TTestRiskBarCracker = class(THbRiskConfirmBar)
  public
    procedure TriggerUpdateDpiMetrics(ANewPPI: Integer);
  end;

  TTestAiProvider = class(TInterfacedObject, IHbCommandProvider)
  public
    ExecCount: Integer;
    function GetProviderName: string;
    function QueryCommands(const AKeyword: string): TArray<THbCommandItem>;
    function TryExecuteCommand(const ACommandID, APayload: string;
      out AReceipt: THbCommandReceipt): Boolean;
  end;

  [TestFixture]
  TTestHbSemanticsP0 = class
  public
    [Test]
    procedure Test_SemanticsTypes_Defaults_Alias_And_ValidityGuard;

    [Test]
    procedure Test_EvaluateCommitmentGate_RiskFloor_Reason_And_BareHotkey;

    [Test]
    procedure Test_CommandRouter_PureToolMode_FiltersAndBlocksAiCommands;

    [Test]
    procedure Test_RiskConfirmBar_HighRisk_BlocksBareHotkey_EmptyReason_And_StaleHash;

    [Test]
    procedure Test_CommitmentGateDialog_ZeroPanel_FocusSafety_And_VerdictContract;
  end;

implementation

procedure TTestRiskBarCracker.TriggerUpdateDpiMetrics(ANewPPI: Integer);
begin
  UpdateDpiMetrics(ANewPPI);
end;

function TTestAiProvider.GetProviderName: string;
begin
  Result := 'test-ai-provider';
end;

function TTestAiProvider.QueryCommands(const AKeyword: string): TArray<THbCommandItem>;
var
  LAiItem, LToolItem: THbCommandItem;
begin
  LAiItem := Default(THbCommandItem);
  LAiItem.CommandID := 'prov.ai.draft';
  LAiItem.Caption := '外部 AI 起草';
  LAiItem.VerbGroup := 'AI';
  LAiItem.Enabled := True;
  LAiItem.RequiresAI := True;
  LAiItem.ActionRole := harAiAssist;

  LToolItem := Default(THbCommandItem);
  LToolItem.CommandID := 'prov.tool.export';
  LToolItem.Caption := '导出纯数据';
  LToolItem.VerbGroup := '工具';
  LToolItem.Enabled := True;
  LToolItem.RequiresAI := False;
  LToolItem.ActionRole := harStandardTool;

  SetLength(Result, 2);
  Result[0] := LAiItem;
  Result[1] := LToolItem;
end;

function TTestAiProvider.TryExecuteCommand(const ACommandID, APayload: string;
  out AReceipt: THbCommandReceipt): Boolean;
begin
  Inc(ExecCount);
  AReceipt := THbCommandReceipt.Ok(ACommandID, eesReversibleCommit, 'ok');
  Result := True;
end;

procedure TTestHbSemanticsP0.Test_SemanticsTypes_Defaults_Alias_And_ValidityGuard;
var
  LDefaultVerdict, LVerdict: TGateVerdict;
  LDefaultProv, LFact, LSugg: THbEpistemicProvenance;
  LNow, LExp: TEhaiUtc;
  LGuard: THbValidityGuard;
  LStatus: THbVerificationStatus;
begin
  LDefaultVerdict := Default(TGateVerdict);
  Assert.IsFalse(LDefaultVerdict.IsApproved, 'zero TGateVerdict must fail closed');
  Assert.AreEqual(Ord(gdRejected), Ord(LDefaultVerdict.Decision));

  LStatus := vrTrue;
  Assert.AreEqual(Ord(DeepBase.ICS.Dependency.vrTrue), Ord(LStatus),
    'THbVerificationStatus must alias TIcsVerifyResult');

  LNow := TEhaiUtc.FromUnixMs(1766600000000);
  LExp := LNow.AddSeconds(60);

  LDefaultProv := Default(THbEpistemicProvenance);
  Assert.AreEqual(Ord(hckUnspecified), Ord(LDefaultProv.ContentKind));
  Assert.IsFalse(LDefaultProv.HasAssumptions);

  LFact := THbEpistemicProvenance.CreateHumanFact('ev://doc/1#L10', LNow, 'prev-0');
  Assert.IsTrue(LFact.IsHumanConfirmed);
  Assert.AreEqual(Ord(hckFact), Ord(LFact.ContentKind));
  Assert.AreEqual('prev-0', LFact.SupersedesId);

  LSugg := THbEpistemicProvenance.CreateAiSuggestion(['前提A', '前提B'], 'ev://ai/2', LNow);
  Assert.IsTrue(LSugg.HasAssumptions);
  Assert.AreEqual(2, Integer(Length(LSugg.CloneAssumptions)));
  Assert.IsFalse(LSugg.IsHumanConfirmed);
  Assert.AreEqual(Ord(vrUnknown), Ord(LSugg.Verification));

  LGuard := THbValidityGuard.Create('sess-1', 12, 'hash-abc', 3, LExp);
  Assert.IsTrue(LGuard.IsWellFormed);

  LVerdict := LGuard.ValidateAgainst('sess-1', 12, 'hash-abc', 3, LNow);
  Assert.IsTrue(LVerdict.IsApproved);

  LVerdict := LGuard.ValidateAgainst('sess-2', 12, 'hash-abc', 3, LNow);
  Assert.IsFalse(LVerdict.IsApproved);
  Assert.AreEqual('VALIDITY_SESSION_MISMATCH', LVerdict.Reason);

  LVerdict := LGuard.ValidateAgainst('sess-1', 13, 'hash-abc', 3, LNow);
  Assert.IsFalse(LVerdict.IsApproved);
  Assert.AreEqual('VALIDITY_REVISION_STALE', LVerdict.Reason);

  LVerdict := LGuard.ValidateAgainst('sess-1', 12, 'hash-xyz', 3, LNow);
  Assert.IsFalse(LVerdict.IsApproved);
  Assert.AreEqual('VALIDITY_OBSERVABLE_HASH_MISMATCH', LVerdict.Reason);

  LVerdict := LGuard.ValidateAgainst('sess-1', 12, '', 3, LNow);
  Assert.IsFalse(LVerdict.IsApproved);
  Assert.AreEqual('VALIDITY_OBSERVABLE_HASH_MISMATCH', LVerdict.Reason);

  LVerdict := LGuard.ValidateAgainst('sess-1', 12, 'hash-abc', 4, LNow);
  Assert.IsFalse(LVerdict.IsApproved);
  Assert.AreEqual('VALIDITY_REQUEST_GEN_STALE', LVerdict.Reason);

  LVerdict := LGuard.ValidateAgainst('sess-1', 12, 'hash-abc', 3, LExp.AddSeconds(1));
  Assert.IsFalse(LVerdict.IsApproved);
  Assert.AreEqual('VALIDITY_EXPIRED', LVerdict.Reason);

  LVerdict := LGuard.ValidateAgainst('sess-1', 12, 'hash-abc', 3, TEhaiUtc.Unset);
  Assert.IsFalse(LVerdict.IsApproved);
  Assert.AreEqual('VALIDITY_EXPIRY_UNSET', LVerdict.Reason);
end;

procedure TTestHbSemanticsP0.Test_EvaluateCommitmentGate_RiskFloor_Reason_And_BareHotkey;
var
  LNow: TEhaiUtc;
  LGuard: THbValidityGuard;
  LReq: THbCommitmentRequest;
  LSub: THbCommitmentSubmission;
  LVerdict: TGateVerdict;
begin
  LNow := TEhaiUtc.FromUnixMs(1766600000000);
  LGuard := THbValidityGuard.Create('sess-g', 7, 'obs-001', 2, LNow.AddSeconds(120));

  // Unspecified risk must fail closed
  LReq := THbCommitmentRequest.Create('act.x', 'Title', 'Sum', hrlUnspecified, hcrNone, LGuard);
  LSub := Default(THbCommitmentSubmission);
  LSub.UserConfirmed := True;
  LSub.ReasonText := 'explicit reason';
  LSub.CurrentSessionId := 'sess-g';
  LSub.CurrentRevision := 7;
  LSub.CurrentObservableHash := 'obs-001';
  LSub.MinRequestGen := 2;
  LSub.EvaluatedAtUtc := LNow;
  LVerdict := EvaluateCommitmentGate(LReq, LSub);
  Assert.IsFalse(LVerdict.IsApproved);
  Assert.AreEqual('COMMITMENT_RISK_UNSPECIFIED', LVerdict.Reason);

  // High risk cannot be downgraded by declaring hcrNone
  LReq := THbCommitmentRequest.Create('act.del', 'Delete', 'Remove file', hrlHigh, hcrNone, LGuard, '', 4);
  Assert.IsTrue(HbRequiresReason(hrlHigh, hcrNone));
  Assert.IsTrue(HbForbidsBareHotkey(hrlHigh, hcrNone));

  LSub.TriggeredByBareHotkey := True;
  LVerdict := EvaluateCommitmentGate(LReq, LSub);
  Assert.IsFalse(LVerdict.IsApproved);
  Assert.AreEqual('COMMITMENT_BARE_HOTKEY_FORBIDDEN', LVerdict.Reason);

  LSub.TriggeredByBareHotkey := False;
  LSub.ReasonText := '   ';
  LVerdict := EvaluateCommitmentGate(LReq, LSub);
  Assert.IsFalse(LVerdict.IsApproved);
  Assert.AreEqual('COMMITMENT_REASON_REQUIRED', LVerdict.Reason);

  LSub.ReasonText := '短';
  LVerdict := EvaluateCommitmentGate(LReq, LSub);
  Assert.IsFalse(LVerdict.IsApproved);
  Assert.AreEqual('COMMITMENT_REASON_REQUIRED', LVerdict.Reason);

  LSub.ReasonText := '已核对并同意删除';
  LSub.CurrentObservableHash := 'obs-stale';
  LVerdict := EvaluateCommitmentGate(LReq, LSub);
  Assert.IsFalse(LVerdict.IsApproved);
  Assert.AreEqual('VALIDITY_OBSERVABLE_HASH_MISMATCH', LVerdict.Reason);

  LSub.CurrentObservableHash := 'obs-001';
  LVerdict := EvaluateCommitmentGate(LReq, LSub);
  Assert.IsTrue(LVerdict.IsApproved);
  Assert.AreEqual(Ord(gdApproved), Ord(LVerdict.Decision));
end;

procedure TTestHbSemanticsP0.Test_CommandRouter_PureToolMode_FiltersAndBlocksAiCommands;
var
  LRouter: THbCommandRouter;
  LProvObj: TTestAiProvider;
  LProv: IHbCommandProvider;
  LAiExecCount, LToolExecCount, LGateExecCount: Integer;
  LItems: TArray<THbCommandItem>;
  LItem: THbCommandItem;
  LReceipt: THbCommandReceipt;
  LFoundAi, LFoundRoleAi, LFoundTool, LFoundGate, LFoundProvAi, LFoundProvTool: Boolean;
begin
  LAiExecCount := 0;
  LToolExecCount := 0;
  LGateExecCount := 0;
  LProvObj := TTestAiProvider.Create;
  LProv := LProvObj;
  LRouter := THbCommandRouter.Create(False);
  try
    LRouter.RegisterCommand('cmd.ai.flag', 'AI 建议', 'AI', 'Ctrl+Alt+A', cpApplication, '',
      nil, procedure begin Inc(LAiExecCount); end, True, False, nil, True, harStandardTool);
    LRouter.RegisterCommand('cmd.ai.role', 'AI 改写', 'AI', 'Ctrl+Alt+R', cpApplication, '',
      nil, procedure begin Inc(LAiExecCount); end, True, False, nil, False, harAiAssist);
    LRouter.RegisterCommand('cmd.tool.save', '保存', '工具', 'Ctrl+S', cpApplication, '',
      nil, procedure begin Inc(LToolExecCount); end, True, False, nil, False, harStandardTool);
    LRouter.RegisterCommand('cmd.gate.check', '安全门检查', '门禁', 'Ctrl+G', cpApplication, '',
      nil, procedure begin Inc(LGateExecCount); end, True, False, nil, False, harSafetyGate);
    LRouter.RegisterProvider(LProv);

    LRouter.PureToolMode := True;
    Assert.IsTrue(LRouter.PureToolMode);
    Assert.AreEqual(Ord(uamPureTool), Ord(LRouter.AssistanceMode));

    LItems := LRouter.QuerySearchableCommands('', '');
    LFoundAi := False;
    LFoundRoleAi := False;
    LFoundTool := False;
    LFoundGate := False;
    LFoundProvAi := False;
    LFoundProvTool := False;
    for LItem in LItems do
    begin
      if LItem.CommandID = 'cmd.ai.flag' then
      begin
        LFoundAi := True;
        Assert.IsFalse(LItem.Enabled);
        Assert.AreEqual(HB_PURE_TOOL_DISABLED_REASON, LItem.DisabledReason);
      end
      else if LItem.CommandID = 'cmd.ai.role' then
      begin
        LFoundRoleAi := True;
        Assert.IsFalse(LItem.Enabled);
        Assert.AreEqual(HB_PURE_TOOL_DISABLED_REASON, LItem.DisabledReason);
      end
      else if LItem.CommandID = 'cmd.tool.save' then
      begin
        LFoundTool := True;
        Assert.IsTrue(LItem.Enabled);
      end
      else if LItem.CommandID = 'cmd.gate.check' then
      begin
        LFoundGate := True;
        Assert.IsTrue(LItem.Enabled);
      end
      else if LItem.CommandID = 'prov.ai.draft' then
      begin
        LFoundProvAi := True;
        Assert.IsFalse(LItem.Enabled);
        Assert.AreEqual(HB_PURE_TOOL_DISABLED_REASON, LItem.DisabledReason);
      end
      else if LItem.CommandID = 'prov.tool.export' then
      begin
        LFoundProvTool := True;
        Assert.IsTrue(LItem.Enabled);
      end;
    end;
    Assert.IsTrue(LFoundAi and LFoundRoleAi and LFoundTool and LFoundGate and
      LFoundProvAi and LFoundProvTool, 'all registered and provider commands must remain listed');

    Assert.IsFalse(LRouter.TryExecuteCommand('cmd.ai.flag', '', LReceipt));
    Assert.AreEqual(Ord(croDisabled), Ord(LReceipt.Outcome));
    Assert.AreEqual(HB_PURE_TOOL_DISABLED_REASON, LReceipt.MessageText);
    Assert.IsFalse(LRouter.TryExecuteCommandInScope('cmd.ai.role', '', '', LReceipt));
    Assert.AreEqual(Ord(croDisabled), Ord(LReceipt.Outcome));
    Assert.IsFalse(LRouter.TryDispatchShortcut('Ctrl+Alt+A', '', False, False, LReceipt));
    Assert.AreEqual(Ord(croDisabled), Ord(LReceipt.Outcome));
    Assert.IsFalse(LRouter.TryExecuteCommand('prov.ai.draft', '', LReceipt));
    Assert.AreEqual(Ord(croDisabled), Ord(LReceipt.Outcome));
    Assert.AreEqual(0, LAiExecCount);
    Assert.AreEqual(0, LProvObj.ExecCount);

    Assert.IsTrue(LRouter.TryExecuteCommand('cmd.tool.save', '', LReceipt));
    Assert.IsTrue(LRouter.TryExecuteCommand('cmd.gate.check', '', LReceipt));
    Assert.IsTrue(LRouter.TryExecuteCommand('prov.tool.export', '', LReceipt));
    Assert.AreEqual(1, LToolExecCount);
    Assert.AreEqual(1, LGateExecCount);
    Assert.AreEqual(1, LProvObj.ExecCount);

    LRouter.AssistanceMode := uamDeterministicAssist;
    Assert.IsFalse(LRouter.TryExecuteCommand('cmd.ai.flag', '', LReceipt));
    Assert.AreEqual(HB_DETERMINISTIC_AI_DISABLED_REASON, LReceipt.MessageText);

    LRouter.PureToolMode := False;
    Assert.IsTrue(LRouter.TryExecuteCommand('cmd.ai.flag', '', LReceipt));
    Assert.IsTrue(LRouter.TryExecuteCommand('prov.ai.draft', '', LReceipt));
    Assert.AreEqual(1, LAiExecCount);
    Assert.AreEqual(2, LProvObj.ExecCount);
  finally
    LRouter.Free;
  end;
end;

procedure TTestHbSemanticsP0.Test_RiskConfirmBar_HighRisk_BlocksBareHotkey_EmptyReason_And_StaleHash;
var
  LForm: TForm;
  LBar: TTestRiskBarCracker;
  LNow: TEhaiUtc;
  LGuard: THbValidityGuard;
  LReq: THbCommitmentRequest;
  LVerdict: TGateVerdict;
  LH96: Integer;
begin
  LNow := TEhaiUtc.FromUnixMs(1766600000000);
  LGuard := THbValidityGuard.Create('s-ui', 5, 'snap-hash-1', 1, LNow.AddSeconds(60));
  LReq := THbCommitmentRequest.Create('act.purge', '高危清理', '将执行不可逆清理',
    hrlCritical, hcrNone, LGuard, '本操作不可撤销', 2);

  LForm := TForm.CreateNew(nil);
  try
    LForm.ClientWidth := 600;
    LForm.ClientHeight := 400;
    LBar := TTestRiskBarCracker.Create(LForm);
    LBar.Parent := LForm;
    LBar.UtcNowProvider := function: TEhaiUtc begin Result := LNow; end;
    LBar.SetLiveContext('s-ui', 5, 'snap-hash-1', 1);
    LBar.Configure(LReq);

    Assert.IsTrue(LBar.IsReasonInputVisible);
    Assert.IsTrue(LBar.IsBareHotkeyBlocked);
    Assert.IsFalse(LBar.LastVerdict.IsApproved);

    LVerdict := LBar.SimulateBareHotkeyConfirm(VK_RETURN);
    Assert.IsFalse(LVerdict.IsApproved);
    Assert.AreEqual('COMMITMENT_BARE_HOTKEY_FORBIDDEN', LVerdict.Reason);

    LVerdict := LBar.SimulateBareHotkeyConfirm(VK_SPACE);
    Assert.IsFalse(LVerdict.IsApproved);
    Assert.AreEqual('COMMITMENT_BARE_HOTKEY_FORBIDDEN', LVerdict.Reason);

    LVerdict := LBar.SimulateConfirmClick('');
    Assert.IsFalse(LVerdict.IsApproved);
    Assert.AreEqual('COMMITMENT_REASON_REQUIRED', LVerdict.Reason);

    LBar.SetLiveContext('s-ui', 5, 'snap-hash-changed', 1);
    LVerdict := LBar.SimulateConfirmClick('确认风险');
    Assert.IsFalse(LVerdict.IsApproved);
    Assert.AreEqual('VALIDITY_OBSERVABLE_HASH_MISMATCH', LVerdict.Reason);

    LBar.SetLiveContext('s-ui', 5, 'snap-hash-1', 1);
    LVerdict := LBar.SimulateConfirmClick('确认风险');
    Assert.IsTrue(LVerdict.IsApproved);

    LH96 := LBar.Height;
    LBar.TriggerUpdateDpiMetrics(144);
    Assert.IsTrue(LBar.Height > LH96, 'UpdateDpiMetrics(144) must scale height up');
  finally
    LForm.Free;
  end;
end;

procedure TTestHbSemanticsP0.Test_CommitmentGateDialog_ZeroPanel_FocusSafety_And_VerdictContract;
var
  LNow: TEhaiUtc;
  LGuard: THbValidityGuard;
  LReq: THbCommitmentRequest;
  LReasonOut: string;
  LVerdict: TGateVerdict;
  LPanelCount: Integer;
  LActiveNotConfirm: Boolean;
  LResolver: THbCommitmentContextResolver;
  LUtcFn: TFunc<TEhaiUtc>;
begin
  LNow := TEhaiUtc.FromUnixMs(1766600000000);
  LGuard := THbValidityGuard.Create('s-dlg', 9, 'dlg-hash-ok', 4, LNow.AddSeconds(60));
  LReq := THbCommitmentRequest.Create('act.publish', '发布确认', '向外部推送变更',
    hrlHigh, hcrReasonRequired, LGuard, '发布后不可撤回', 3);
  LResolver := procedure(out ASessionId: string; out ARevision: Int64;
    out AObservableHash: string; out AMinRequestGen: Int64)
  begin
    ASessionId := 's-dlg';
    ARevision := 9;
    AObservableHash := 'dlg-hash-ok';
    AMinRequestGen := 4;
  end;
  LUtcFn := function: TEhaiUtc begin Result := LNow; end;

  LPanelCount := -1;
  LActiveNotConfirm := False;
  try
    THbCommitmentGateDialog.ModalRunner := function(AForm: TForm;
      ABar: THbRiskConfirmBar): TModalResult
    var
      I: Integer;
    begin
      LPanelCount := 0;
      for I := 0 to AForm.ComponentCount - 1 do
        if AForm.Components[I] is TPanel then
          Inc(LPanelCount);
      LActiveNotConfirm := AForm.ActiveControl <> ABar.ConfirmButton;
      Result := mrCancel;
    end;

    LVerdict := THbCommitmentGateDialog.Execute(LReq, LResolver, LReasonOut, LUtcFn);
    Assert.AreEqual(0, LPanelCount, 'commitment dialog must contain zero TPanel controls');
    Assert.IsTrue(LActiveNotConfirm, 'initial focus must not land on Confirm button');
    Assert.IsFalse(LVerdict.IsApproved);

    THbCommitmentGateDialog.ModalRunner := function(AForm: TForm;
      ABar: THbRiskConfirmBar): TModalResult
    begin
      ABar.SimulateBareHotkeyConfirm(VK_RETURN);
      Result := mrOk;
    end;
    LVerdict := THbCommitmentGateDialog.Execute(LReq, LResolver, LReasonOut, LUtcFn);
    Assert.IsFalse(LVerdict.IsApproved, 'mrOk without approved bar verdict must fail closed');

    THbCommitmentGateDialog.ModalRunner := function(AForm: TForm;
      ABar: THbRiskConfirmBar): TModalResult
    begin
      ABar.SimulateConfirmClick('人工复核通过');
      Result := AForm.ModalResult;
    end;
    LVerdict := THbCommitmentGateDialog.Execute(LReq, LResolver, LReasonOut, LUtcFn);
    Assert.IsTrue(LVerdict.IsApproved);
    Assert.AreEqual('人工复核通过', LReasonOut);
  finally
    THbCommitmentGateDialog.ModalRunner := nil;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestHbSemanticsP0);

end.
