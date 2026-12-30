{ ============================================================================
  DeepBase.VCL.CloudDataSync.Cards - dbp-ui/1 Declarative Cloud Sync UI Cards

  Gate 0:
  1. 复用检查：直接复用 Core/DeepBase.Plugin.UI.Types.pas（dbp-ui/1 声明式协议，
     由 VCL/DeepBase.VCL.PluginUI.pas 宿主渲染，零跨 DLL HWND 传递）。
  2. 不复用理由：现有 PluginUI 仅提供通用协议与窗口宿主，无云同步专属的恢复码核验卡、
     80/90/100% 四分项空间条、下载配额加购卡、冲突副本双留引导、课题组撤权诚实披露
     及点对点直连隐私开关声明式规格生成器。
  3. 落位：DeepBase/VCL/DeepBase.VCL.CloudDataSync.Cards.pas（Layout 清单 VCL/）。
  ============================================================================ }

unit DeepBase.VCL.CloudDataSync.Cards;

interface

uses
  System.SysUtils,
  System.JSON,
  DeepBase.Plugin.UI.Types,
  DeepBase.CloudDataSync.Types;

function BuildCloudDataSyncPluginUiMetaJson: string;

function BuildRecoveryCodeCardSpec(const ASessionId, ARecoveryCode: string;
  AVerified: Boolean): TPluginFormSpec;
function BuildRecoveryCodeCardJson(const ASessionId, ARecoveryCode: string;
  AVerified: Boolean): string;

function BuildSpaceStatusCardSpec(const ASessionId: string;
  const ASpace: TCdsSpaceBreakdown; const AUpgradeHint: string = ''): TPluginFormSpec;
function BuildSpaceStatusCardJson(const ASessionId: string;
  const ASpace: TCdsSpaceBreakdown; const AUpgradeHint: string = ''): string;

function BuildConflictCopyGuideSpec(const ASessionId: string;
  const AConflict: TCdsConflictCopyInfo): TPluginFormSpec;
function BuildConflictCopyGuideJson(const ASessionId: string;
  const AConflict: TCdsConflictCopyInfo): string;

function BuildGroupRevocationDialogSpec(const ASessionId, ASubGroupName: string;
  AEstimatedMigrationBytes: Int64; AEstimatedCostCents: Integer): TPluginDialogSpec;
function BuildGroupRevocationDialogJson(const ASessionId, ASubGroupName: string;
  AEstimatedMigrationBytes: Int64; AEstimatedCostCents: Integer): string;

function BuildP2PPrivacyToggleSpec(const ASessionId: string;
  AEnabled: Boolean): TPluginFormSpec;
function BuildP2PPrivacyToggleJson(const ASessionId: string;
  AEnabled: Boolean): string;

function BuildGraceExportCardSpec(const ASessionId: string;
  const APlan: TCdsGracePackPlan; AOccupiedBytes: Int64): TPluginFormSpec;
function BuildGraceExportCardJson(const ASessionId: string;
  const APlan: TCdsGracePackPlan; AOccupiedBytes: Int64): string;

implementation

function ToneToStr(ATone: TPluginUiTone): string;
begin
  Result := PluginUiToneToStr(ATone);
end;

function FormSpecToResponseJson(const ASpec: TPluginFormSpec): string;
var
  LRoot, LUi, LFObj: TJSONObject;
  LFields, LOpts: TJSONArray;
  LF: TPluginFormField;
  LOpt: string;
begin
  LRoot := TJSONObject.Create;
  try
    LRoot.AddPair('ok', TJSONBool.Create(True));
    LUi := TJSONObject.Create;
    LUi.AddPair('type', 'form');
    LUi.AddPair('session_id', ASpec.SessionId);
    LUi.AddPair('title', ASpec.Title);
    LUi.AddPair('subtitle', ASpec.Subtitle);
    LUi.AddPair('submit_text', ASpec.SubmitText);
    LUi.AddPair('cancel_text', ASpec.CancelText);
    LUi.AddPair('topmost', TJSONBool.Create(ASpec.TopMost));
    LUi.AddPair('restore_focus', TJSONBool.Create(ASpec.RestoreFocus));
    LUi.AddPair('debounce_ms', TJSONNumber.Create(ASpec.DebounceMs));
    LUi.AddPair('submit_enabled', TJSONBool.Create(ASpec.SubmitEnabled));
    LFields := TJSONArray.Create;
    for LF in ASpec.Fields do
    begin
      LFObj := TJSONObject.Create;
      LFObj.AddPair('id', LF.Id);
      LFObj.AddPair('type', PluginFormFieldKindToStr(LF.Kind));
      LFObj.AddPair('label', LF.LabelText);
      LFObj.AddPair('value', LF.Value);
      if LF.Placeholder <> '' then
        LFObj.AddPair('placeholder', LF.Placeholder);
      LFObj.AddPair('tone', ToneToStr(LF.Tone));
      if LF.MaxLength > 0 then
        LFObj.AddPair('max_length', TJSONNumber.Create(LF.MaxLength));
      if LF.Required then
        LFObj.AddPair('required', TJSONBool.Create(True));
      if LF.Autofocus then
        LFObj.AddPair('autofocus', TJSONBool.Create(True));
      if LF.OnChange then
        LFObj.AddPair('on_change', TJSONBool.Create(True));
      if Length(LF.Options) > 0 then
      begin
        LOpts := TJSONArray.Create;
        for LOpt in LF.Options do
          LOpts.Add(LOpt);
        LFObj.AddPair('options', LOpts);
      end;
      LFObj.AddPair('enabled', TJSONBool.Create(LF.Enabled));
      LFObj.AddPair('visible', TJSONBool.Create(LF.Visible));
      LFields.AddElement(LFObj);
    end;
    LUi.AddPair('fields', LFields);
    LRoot.AddPair('ui', LUi);
    Result := LRoot.ToJSON;
    CdsAssertNoBrandLeak(Result, 'BuildCloudDataSyncFormJson');
  finally
    LRoot.Free;
  end;
end;

function DialogSpecToResponseJson(const ASpec: TPluginDialogSpec): string;
var
  LRoot, LUi: TJSONObject;
begin
  LRoot := TJSONObject.Create;
  try
    LRoot.AddPair('ok', TJSONBool.Create(True));
    LUi := TJSONObject.Create;
    LUi.AddPair('type', 'dialog');
    LUi.AddPair('session_id', ASpec.SessionId);
    LUi.AddPair('title', ASpec.Title);
    LUi.AddPair('message', ASpec.Message);
    LUi.AddPair('boundary_notice', ASpec.BoundaryNotice);
    LUi.AddPair('confirm_text', ASpec.ConfirmText);
    LUi.AddPair('cancel_text', ASpec.CancelText);
    LUi.AddPair('tone', ToneToStr(ASpec.Tone));
    LUi.AddPair('is_confirm', TJSONBool.Create(ASpec.IsConfirm));
    LRoot.AddPair('ui', LUi);
    Result := LRoot.ToJSON;
    CdsAssertNoBrandLeak(Result, 'BuildCloudDataSyncDialogJson');
  finally
    LRoot.Free;
  end;
end;

function MakeField(const AId: string; AKind: TPluginFormFieldKind;
  const ALabel, AValue: string; ATone: TPluginUiTone = putNeutral;
  ARequired: Boolean = False; const APlaceholder: string = ''): TPluginFormField;
begin
  Result := Default(TPluginFormField);
  Result.Id := AId;
  Result.Kind := AKind;
  Result.LabelText := ALabel;
  Result.Value := AValue;
  Result.Placeholder := APlaceholder;
  Result.Tone := ATone;
  Result.Required := ARequired;
  Result.Enabled := True;
  Result.Visible := True;
end;

function BuildCloudDataSyncPluginUiMetaJson: string;
var
  LRoot, LCmd, LSet: TJSONObject;
  LCmds, LSets, LPerms: TJSONArray;
  procedure AddCmd(const AId, ATitle, ADesc: string);
  begin
    LCmd := TJSONObject.Create;
    LCmd.AddPair('id', AId);
    LCmd.AddPair('title', ATitle);
    LCmd.AddPair('description', ADesc);
    LCmds.AddElement(LCmd);
  end;
begin
  LRoot := TJSONObject.Create;
  try
    LRoot.AddPair('id', CDS_PLUGIN_GUID_STR);
    LRoot.AddPair('name', CDS_PLUGIN_DISPLAY_ZH);
    LRoot.AddPair('version', CDS_PLUGIN_VERSION);
    LRoot.AddPair('description', '统一加密云同步与云端防丢备份（按宿主独立授权）');
    LRoot.AddPair('ui_protocol', DBP_UI_PROTOCOL_V1);

    LPerms := TJSONArray.Create;
    LPerms.Add('host.service:' + CDS_SVC_EXPORT_SNAPSHOT);
    LPerms.Add('host.service:' + CDS_SVC_APPLY_SNAPSHOT);
    LPerms.Add('host.service:' + CDS_SVC_GET_ENTITLEMENT);
    LRoot.AddPair('permissions', LPerms);

    LCmds := TJSONArray.Create;
    AddCmd(CDS_ACT_VAULT_STATUS, '查看云同步空间与额度', '查看四分项空间、下载额度与未决冲突');
    AddCmd(CDS_ACT_SETUP_RECOVERY, '设置并核验恢复码', '生成 53 位 DKVK1: 离线恢复码并完成核验');
    AddCmd(CDS_ACT_SYNC_NOW, '立即加密同步', '导出一致快照并执行云端权威增量同步');
    AddCmd(CDS_ACT_TEAM_MANAGE, '课题组与团队密钥管理', '管理成员席位、世代轮换与防误删回收区');
    AddCmd(CDS_ACT_GRACE_EXPORT, '宽限期只读导出', '按固定只读恢复清单导出本机与云端资料');
    LRoot.AddPair('commands', LCmds);

    LSets := TJSONArray.Create;
    LSet := TJSONObject.Create;
    LSet.AddPair('key', 'p2p_enabled');
    LSet.AddPair('label', '允许同账号在线设备静默直连省流');
    LSet.AddPair('type', 'toggle');
    LSet.AddPair('default', 'true');
    LSets.AddElement(LSet);
    LRoot.AddPair('settings', LSets);

    Result := LRoot.ToJSON;
    CdsAssertNoBrandLeak(Result, 'BuildCloudDataSyncPluginUiMetaJson');
  finally
    LRoot.Free;
  end;
end;

function BuildRecoveryCodeCardSpec(const ASessionId, ARecoveryCode: string;
  AVerified: Boolean): TPluginFormSpec;
var
  LTone: TPluginUiTone;
  LBanner: string;
begin
  Result := Default(TPluginFormSpec);
  Result.SessionId := ASessionId;
  Result.Title := '离线恢复码保存与核验';
  Result.Subtitle := '独立恢复码仅用于解密您的云端资料，与通行证 4 位查单口令彻底隔离';
  Result.SubmitText := '确认已离线保存并核验';
  Result.CancelText := '稍后处理';
  Result.RestoreFocus := True;
  Result.DebounceMs := DBP_DEFAULT_DEBOUNCE_MS;
  Result.SubmitEnabled := True;

  if AVerified then
  begin
    LTone := putSuccess;
    LBanner := '恢复码核验已通过。请继续妥善离线保管纸面或硬件副本。';
  end
  else
  begin
    LTone := putWarning;
    LBanner := CDS_RECOVERY_LOSS_NOTICE_ZH;
  end;

  Result.Fields := [
    MakeField('loss_notice', pffStatusBanner, '重要提示', LBanner, LTone),
    MakeField('recovery_code', pffReadonlyText, '您的 53 位恢复码（DKVK1:）', ARecoveryCode, putInfo),
    MakeField('verify_input', pffText, '再次输入恢复码完成核验', '', putNeutral,
      not AVerified, '请输入或粘贴完整的 DKVK1:... 恢复码')
  ];
end;

function BuildRecoveryCodeCardJson(const ASessionId, ARecoveryCode: string;
  AVerified: Boolean): string;
begin
  Result := FormSpecToResponseJson(
    BuildRecoveryCodeCardSpec(ASessionId, ARecoveryCode, AVerified));
end;

function BuildSpaceStatusCardSpec(const ASessionId: string;
  const ASpace: TCdsSpaceBreakdown; const AUpgradeHint: string): TPluginFormSpec;
var
  LLevel: Integer;
  LTone: TPluginUiTone;
  LAlertText, LBreakdown, LDlText: string;
  LFields: TArray<TPluginFormField>;
begin
  Result := Default(TPluginFormSpec);
  Result.SessionId := ASessionId;
  Result.Title := '云端空间与下载额度';
  Result.Subtitle := '计费口径：十进制 1 GB = 1000 MB；所有历史版本与回收区共同计入购买容量';
  Result.SubmitText := '查看加购包';
  Result.CancelText := '关闭';
  Result.RestoreFocus := True;
  Result.DebounceMs := DBP_DEFAULT_DEBOUNCE_MS;
  Result.SubmitEnabled := True;

  LLevel := ASpace.AlertLevel;
  if LLevel >= CDS_ALERT_100 then
  begin
    LTone := putDanger;
    LAlertText := Format('空间已达 %d%%（已满），新改动将稳妥留在本地，请清理回收区或扩容。',
      [ASpace.UsagePercent]);
  end
  else if LLevel >= CDS_ALERT_90 then
  begin
    LTone := putWarning;
    LAlertText := Format('空间已使用 %d%%（90%% 预警），建议尽快清理过期版本或加购扩容包。',
      [ASpace.UsagePercent]);
  end
  else if LLevel >= CDS_ALERT_80 then
  begin
    LTone := putInfo;
    LAlertText := Format('空间已使用 %d%%（80%% 提醒），预计释放日如下。',
      [ASpace.UsagePercent]);
  end
  else
  begin
    LTone := putSuccess;
    LAlertText := Format('空间充足：已用 %s / %s（%d%%）。',
      [CdsFormatDecimalGb(ASpace.TotalUsedBytes),
       CdsFormatDecimalGb(ASpace.QuotaBytes), ASpace.UsagePercent]);
  end;

  LBreakdown := Format(
    '当前资料：%s' + sLineBreak +
    '历史版本：%s（预计释放：%s）' + sLineBreak +
    '回收区：%s（预计释放：%s）' + sLineBreak +
    '上传中分片：%s（超时清理：%s）',
    [CdsFormatDecimalGb(ASpace.CurrentDataBytes),
     CdsFormatDecimalGb(ASpace.HistoryBytes), ASpace.NextHistoryReleaseUtc,
     CdsFormatDecimalGb(ASpace.TrashBytes), ASpace.NextTrashReleaseUtc,
     CdsFormatDecimalGb(ASpace.PendingUploadBytes), ASpace.NextPendingCleanupUtc]);

  LDlText := Format(
    '本月已用 %s / %s（余 %s）' + sLineBreak +
    '本年已用 %s / %s（余 %s）' + sLineBreak +
    '独立流量加购包（当年有效）：10 GB = 9.90 元｜30 GB = 24.90 元｜100 GB = 79.00 元',
    [CdsFormatDecimalGb(ASpace.MonthDownloadUsedBytes),
     CdsFormatDecimalGb(ASpace.MonthDownloadLimitBytes),
     CdsFormatDecimalGb(ASpace.RemainingMonthDownloadBytes),
     CdsFormatDecimalGb(ASpace.YearDownloadUsedBytes),
     CdsFormatDecimalGb(ASpace.YearDownloadLimitBytes),
     CdsFormatDecimalGb(ASpace.RemainingYearDownloadBytes)]);

  LFields := [
    MakeField('space_alert', pffStatusBanner, '容量提醒', LAlertText, LTone),
    MakeField('space_breakdown', pffReadonlyText, '四分项空间占比', LBreakdown, putNeutral),
    MakeField('download_quota', pffReadonlyText, '下载额度与加购入口', LDlText, putInfo),
    MakeField('mirror_note', pffStatusBanner, '灾备说明', CDS_DAILY_SNAPSHOT_NOTICE_ZH + ' ' + CDS_MIRROR_DISCLOSURE_ZH, putNeutral)
  ];
  if Trim(AUpgradeHint) <> '' then
    LFields := LFields + [MakeField('upgrade_hint', pffStatusBanner, '更省升档提示', AUpgradeHint, putInfo)];

  Result.Fields := LFields;
end;

function BuildSpaceStatusCardJson(const ASessionId: string;
  const ASpace: TCdsSpaceBreakdown; const AUpgradeHint: string): string;
begin
  Result := FormSpecToResponseJson(
    BuildSpaceStatusCardSpec(ASessionId, ASpace, AUpgradeHint));
end;

function BuildConflictCopyGuideSpec(const ASessionId: string;
  const AConflict: TCdsConflictCopyInfo): TPluginFormSpec;
var
  LDetail: string;
  LChoice: TPluginFormField;
begin
  Result := Default(TPluginFormSpec);
  Result.SessionId := ASessionId;
  Result.Title := '检测到双机离线冲突副本';
  Result.Subtitle := '系统绝不依据易错电脑时钟覆盖稿件，已完整保留两份副本供您亲手选择';
  Result.SubmitText := '确认处理方式';
  Result.CancelText := '暂不处理（保留双份）';
  Result.RestoreFocus := True;
  Result.DebounceMs := DBP_DEFAULT_DEBOUNCE_MS;
  Result.SubmitEnabled := True;

  LDetail := Format(
    '资料对象：%s（主写软件：%s）' + sLineBreak +
    '共同起点版本：%d｜对端最新：%d｜本机版本：%d' + sLineBreak +
    '冲突副本设备：%s｜单调递增序号：#%d｜显示时间：%s',
    [AConflict.ObjectKey, AConflict.PrimaryWriterAppId,
     AConflict.CommonBaseVer, AConflict.RemoteVer, AConflict.LocalVer,
     AConflict.DeviceName, AConflict.MonotonicSeq, AConflict.DisplayTime]);

  LChoice := MakeField('resolve_choice', pffSelect, '请选择处理方式', '保留两份副本稍后核对', putWarning);
  LChoice.Options := [
    '保留两份副本稍后核对',
    '以云端最新版为主本（保留冲突副本备查）',
    '手动导出冲突副本比对后再合并'
  ];

  Result.Fields := [
    MakeField('conflict_banner', pffStatusBanner, '导出与打印前提醒',
      '请先核对未决冲突副本，避免导出旧版本内容。', putWarning),
    MakeField('conflict_detail', pffReadonlyText, '冲突副本详情', LDetail, putNeutral),
    LChoice
  ];
end;

function BuildConflictCopyGuideJson(const ASessionId: string;
  const AConflict: TCdsConflictCopyInfo): string;
begin
  Result := FormSpecToResponseJson(
    BuildConflictCopyGuideSpec(ASessionId, AConflict));
end;

function BuildGroupRevocationDialogSpec(const ASessionId, ASubGroupName: string;
  AEstimatedMigrationBytes: Int64; AEstimatedCostCents: Integer): TPluginDialogSpec;
begin
  Result := Default(TPluginDialogSpec);
  Result.SessionId := ASessionId;
  Result.Title := '移除成员并切换分组世代密钥：' + ASubGroupName;
  Result.Message := Format(
    '确认后将立即阻止该成员继续上传新资料或领取现有云端资料，并自动切换至新世代分组密钥（旧块零重传、零重加密）。' +
    sLineBreak + '如您后续希望将旧资料也彻底隔绝迁移，预计需临时空间 %s，预计费用 %s。',
    [CdsFormatDecimalGb(AEstimatedMigrationBytes), CdsFormatYuan(AEstimatedCostCents)]);
  Result.BoundaryNotice := CDS_GROUP_REVOCATION_NOTICE_ZH;
  Result.ConfirmText := '确认撤权并换代';
  Result.CancelText := '取消';
  Result.Tone := putWarning;
  Result.IsConfirm := True;
end;

function BuildGroupRevocationDialogJson(const ASessionId, ASubGroupName: string;
  AEstimatedMigrationBytes: Int64; AEstimatedCostCents: Integer): string;
begin
  Result := DialogSpecToResponseJson(
    BuildGroupRevocationDialogSpec(ASessionId, ASubGroupName,
      AEstimatedMigrationBytes, AEstimatedCostCents));
end;

function BuildP2PPrivacyToggleSpec(const ASessionId: string;
  AEnabled: Boolean): TPluginFormSpec;
var
  LToggle: TPluginFormField;
begin
  Result := Default(TPluginFormSpec);
  Result.SessionId := ASessionId;
  Result.Title := '直连省流与隐私设置';
  Result.Subtitle := '直连旁路仅作下载省流加速，不决定版本真伪、无权删除云端数据';
  Result.SubmitText := '保存设置';
  Result.CancelText := '取消';
  Result.RestoreFocus := True;
  Result.DebounceMs := DBP_DEFAULT_DEBOUNCE_MS;
  Result.SubmitEnabled := True;

  if AEnabled then
    LToggle := MakeField('p2p_enabled', pffToggle, '开启同账号在线设备静默直连省流', 'true', putInfo)
  else
    LToggle := MakeField('p2p_enabled', pffToggle, '开启同账号在线设备静默直连省流', 'false', putNeutral);

  Result.Fields := [
    MakeField('privacy_notice', pffStatusBanner, '网络与隐私告知', CDS_P2P_PRIVACY_NOTICE_ZH, putInfo),
    LToggle
  ];
end;

function BuildP2PPrivacyToggleJson(const ASessionId: string;
  AEnabled: Boolean): string;
begin
  Result := FormSpecToResponseJson(BuildP2PPrivacyToggleSpec(ASessionId, AEnabled));
end;

function BuildGraceExportCardSpec(const ASessionId: string;
  const APlan: TCdsGracePackPlan; AOccupiedBytes: Int64): TPluginFormSpec;
var
  LTone: TPluginUiTone;
begin
  Result := Default(TPluginFormSpec);
  Result.SessionId := ASessionId;
  Result.Title := '30 天到期宽限只读导出';
  Result.Subtitle := '已停新增写入与重置起点；您本机硬盘已保存的全部资料永久可读可导';
  Result.SubmitText := '生成恢复清单并导出';
  Result.CancelText := '关闭';
  Result.RestoreFocus := True;
  Result.DebounceMs := DBP_DEFAULT_DEBOUNCE_MS;
  Result.SubmitEnabled := True;

  if APlan.ShortfallBytes = 0 then
    LTone := putSuccess
  else
    LTone := putWarning;

  Result.Fields := [
    MakeField('grace_summary', pffStatusBanner, '取回费用说明', APlan.SummaryTextZh, LTone),
    MakeField('grace_detail', pffReadonlyText, '额度核对明细',
      Format('到期实占空间：%s' + sLineBreak +
             '可用免费剩余年下载额度：%s' + sLineBreak +
             '待补差缺口：%s' + sLineBreak +
             '总计应付恢复流量费：%s',
             [CdsFormatDecimalGb(AOccupiedBytes),
              CdsFormatDecimalGb(APlan.FreeAllowedBytes),
              CdsFormatDecimalGb(APlan.ShortfallBytes),
              CdsFormatYuan(APlan.TotalPriceCents)]), putNeutral)
  ];
end;

function BuildGraceExportCardJson(const ASessionId: string;
  const APlan: TCdsGracePackPlan; AOccupiedBytes: Int64): string;
begin
  Result := FormSpecToResponseJson(
    BuildGraceExportCardSpec(ASessionId, APlan, AOccupiedBytes));
end;

end.
