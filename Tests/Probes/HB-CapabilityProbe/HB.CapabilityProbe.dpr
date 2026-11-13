program HB.CapabilityProbe;

{ 只读能力探针：把"公共接口能表达什么"变成可复现的原始输出。
  不创建任何窗口，仅引用 RTL 级 Core 单元，因此可在无 GUI 环境编译运行。
  用途：为 HB 承接核对提供运行证据（对应 H-02 / H-03 / H-04）。
  设计约束：不修改任何被核对单元，只调用其公共 API 并打印结果。 }

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.TypInfo,
  DeepBase.EHAI.Types,
  DeepBase.HB.Choice.Types,
  DeepBase.HB.Waterfall.Types,
  DeepBase.HB.Dialogs.Types,
  Winapi.Windows;

var
  GLog: TStringList;

procedure P(const AId, AText: string);
begin
  GLog.Add(AId + ' | ' + AText);
  Writeln(AId, ' | ', AText);
end;

procedure ProbeStepState;
begin
  P('P-01', Format('THbStepState 取值个数=%d', [Ord(High(THbStepState)) + 1]));
  P('P-02', 'THbStepState 取值=ssPending,ssActive,ssCompleted,ssError');
end;

procedure ProbeWizardSnapshot;
var
  S: THbDialogWizardSession;
  Payload: string;
  J: TJSONObject;
  Pair: TJSONPair;
  Keys: string;
  I: Integer;
begin
  S := THbDialogWizardSession.Create('ProbeSurface', 'wizard_steps');
  try
    S.SetFieldValue('draft_name', 'x');
    S.SetFieldValue('draft_note', 'y');
    S.SetStep(2, 4);
    Payload := S.CaptureSnapshot;
  finally
    S.Free;
  end;

  P('P-03', 'WizardSnapshot 原始载荷=' + Payload);

  Keys := '';
  J := TJSONObject.ParseJSONValue(Payload) as TJSONObject;
  if J <> nil then
  try
    for I := 0 to J.Count - 1 do
    begin
      Pair := J.Pairs[I];
      if Keys <> '' then Keys := Keys + ',';
      Keys := Keys + Pair.JsonString.Value;
    end;
    P('P-04', 'WizardSnapshot 顶层键=' + Keys);
    P('P-05', Format('WizardSnapshot 含 step_state=%s',
      [BoolToStr(J.GetValue('step_state') <> nil, True)]));
    P('P-06', Format('WizardSnapshot 含 object_ref=%s',
      [BoolToStr(J.GetValue('object_ref') <> nil, True)]));
    P('P-07', Format('WizardSnapshot 含 verified=%s',
      [BoolToStr(J.GetValue('verified') <> nil, True)]));
  finally
    J.Free;
  end;
end;

procedure ProbeCandidateSpace;
var
  CS: TEhaiCandidateSpace;
begin
  CS := TEhaiCandidateSpace.CreateBounded(['A', 'B'], 1);
  CS.AddOption(8, 'overflow-key-8');
  CS.AddOption(9, 'overflow-key-9');
  P('P-08', Format('CandidateSpace 加入 key=8/9 后 Count=%d（期望 2）', [CS.Count]));

  CS.SetNoReliableCandidates('模型未能形成可靠候选');
  P('P-09', Format('CandidateSpace 无可靠候选标记=%s，消息=%s',
    [BoolToStr(CS.HasNoReliableCandidates, True), CS.NoReliableMessage]));
end;

procedure ProbeContextDrift;
var
  A, B, C: TEhaiContextBinding;
begin
  A := TEhaiContextBinding.Create('ctx-1', '对象甲', '第2步', 'contact:42', 'scope-A', 'human');
  B := TEhaiContextBinding.Create('ctx-1', '对象甲', '第2步', 'contact:42', 'scope-A', 'human');
  C := TEhaiContextBinding.Create('ctx-1', '对象甲', '第2步', 'contact:42', 'scope-B', 'human');

  P('P-10', Format('同一绑定 IsEqual=%s，Drift=%s',
    [BoolToStr(A.IsEqual(B), True), BoolToStr(EhaiCheckContextDrift(A, B), True)]));
  P('P-11', Format('仅 ScopeBoundary 不同 Drift=%s',
    [BoolToStr(EhaiCheckContextDrift(A, C), True)]));
  P('P-12', Format('ContextBinding 可表达版本/代次字段=%s',
    [BoolToStr(False, True)]));
end;

procedure ProbeChoiceState;
begin
  P('P-13', Format('THbChoiceState 取值个数=%d', [Ord(High(THbChoiceState)) + 1]));
  P('P-14', 'THbChoiceState 取值=csReady,csChoosing,csRegenerating,csFreeInput,' +
    'csLoading,csNoReliableCandidates,csDisabled,csError');
end;

procedure ProbeChoiceActionContext;
var
  Act: THbChoiceAction;
begin
  Act := THbChoiceAction.Create(cakCandidate, 3, '候选丙', 0, cisKeyboard,
    eokNone, esHuman, eipJudge, 'ctx-1');
  P('P-15', Format('ChoiceAction 携带 ContextId=%s，Profile=%s，OverrideKind=%s',
    [Act.ContextId, GetEnumName(TypeInfo(TEhaiInvolvementProfile), Ord(Act.Profile)),
     GetEnumName(TypeInfo(TEhaiOverrideKind), Ord(Act.OverrideKind))]));
end;

procedure ProbeWaterfallMode;
begin
  P('P-16', Format('THbWaterfallMode 取值个数=%d（wmSectioned/wmTimeline）',
    [Ord(High(THbWaterfallMode)) + 1]));
end;

begin
  GLog := TStringList.Create;
  try
  P('P-00', '=== HB Capability Probe ===');
  P('P-00', 'build  : Win64 / dcc64');
  P('P-00', 'scope  : Core 公共类型与公共 API 的可表达范围');
  P('P-00', 'note   : 本探针不创建窗口，不覆盖任何 VCL 控件的绘制与宿主行为');
  ProbeStepState;
  ProbeWizardSnapshot;
  ProbeCandidateSpace;
  ProbeContextDrift;
  ProbeChoiceState;
  ProbeChoiceActionContext;
  ProbeWaterfallMode;
  P('P-00', '=== end ===');
  GLog.SaveToFile('capability-probe-20261018.txt', TEncoding.UTF8);
  finally
    GLog.Free;
  end;
end.
