{ ============================================================================
  DeepBase.SelfHeal.Tips - Five Built-in 2-Step Plain-Chinese Self-Heal Guides

  Gate 0:
  1. 复用检查：现有最近邻是 Core/DeepBase.AutoFix.pas（崩溃栈与异常记录），
     无面向最终用户的 5 类两步大白话自助排障贴士或零代码签名热更新解析器。
  2. 不复用理由：本单元提供开箱即用的 5 类自愈贴士与 pack-v1-selfheal-tips
     JSON 热更入口，纯 RTL 零 VCL/网络依赖。
  3. 落位：DeepBase/Core/DeepBase.SelfHeal.Tips.pas（登记入 DeepBaseCore.dpk）。
  ============================================================================ }

unit DeepBase.SelfHeal.Tips;

interface

uses
  System.SysUtils,
  System.JSON;

type
  TSelfHealTipKind = (
    shSmartScreen,
    shPrintOffset,
    shProxyCheck,
    shEncodingFix,
    shPaymentDelay
  );

  TSelfHealTip = record
    Kind: TSelfHealTipKind;
    TipId: string;
    Title: string;
    Step1: string;
    Step2: string;
    ActionLabel: string;
  end;

function BuiltInSelfHealTips: TArray<TSelfHealTip>;
function ParseSelfHealTipsPackJson(const AJson: string;
  out ATips: TArray<TSelfHealTip>): Boolean;
function FindSelfHealTip(const ATips: TArray<TSelfHealTip>;
  AKind: TSelfHealTipKind; out ATip: TSelfHealTip): Boolean;

implementation

function BuiltInSelfHealTips: TArray<TSelfHealTip>;
begin
  SetLength(Result, 5);

  Result[0].Kind := shSmartScreen;
  Result[0].TipId := 'tip_smartscreen';
  Result[0].Title := '首次双击弹出系统安全提示怎么办？';
  Result[0].Step1 := '1. 点提示框里不太起眼的「更多信息」文字';
  Result[0].Step2 := '2. 再点右下角「仍要运行」，以后不会再弹';
  Result[0].ActionLabel := '我知道了';

  Result[1].Kind := shPrintOffset;
  Result[1].TipId := 'tip_print_offset';
  Result[1].Title := '打印出来偏了 1 毫米？';
  Result[1].Step1 := '1. 点「打印偏移校准」先打一张省纸十字标尺页';
  Result[1].Step2 := '2. 填上下/左右微调毫米数，自动记住下次直接准';
  Result[1].ActionLabel := '去校准';

  Result[2].Kind := shProxyCheck;
  Result[2].TipId := 'tip_proxy_check';
  Result[2].Title := '开了海外代理导致连不上深工坊？';
  Result[2].Step1 := '1. 检查代理规则是否误拦截了 deepkit.top';
  Result[2].Step2 := '2. 把 deepkit.top 与本机地址加入直连白名单后重试';
  Result[2].ActionLabel := '重新连接';

  Result[3].Kind := shEncodingFix;
  Result[3].TipId := 'tip_encoding_fix';
  Result[3].Title := '打开文件出现乱码？';
  Result[3].Step1 := '1. 我们已自动保留原文件只读备份，绝不直接覆盖';
  Result[3].Step2 := '2. 点「预览转码结果」确认文字正常后再另存新文件';
  Result[3].ActionLabel := '预览转码';

  Result[4].Kind := shPaymentDelay;
  Result[4].TipId := 'tip_payment_delay';
  Result[4].Title := '付完款还没立刻解锁？';
  Result[4].Step1 := '1. 请不要重复扫码付款，通道通知偶尔会慢 2~10 秒';
  Result[4].Step2 := '2. 点「立即刷新订单」重新查一次本地账单即可秒开';
  Result[4].ActionLabel := '立即刷新订单';
end;

function StrToTipKind(const AId: string; out AKind: TSelfHealTipKind): Boolean;
begin
  Result := True;
  if SameText(AId, 'tip_smartscreen') then AKind := shSmartScreen
  else if SameText(AId, 'tip_print_offset') then AKind := shPrintOffset
  else if SameText(AId, 'tip_proxy_check') then AKind := shProxyCheck
  else if SameText(AId, 'tip_encoding_fix') then AKind := shEncodingFix
  else if SameText(AId, 'tip_payment_delay') then AKind := shPaymentDelay
  else Result := False;
end;

function ParseSelfHealTipsPackJson(const AJson: string;
  out ATips: TArray<TSelfHealTip>): Boolean;
var
  LVal: TJSONValue;
  LArr: TJSONArray;
  LObj: TJSONObject;
  I: Integer;
  Tip: TSelfHealTip;
  Kind: TSelfHealTipKind;
begin
  Result := False;
  SetLength(ATips, 0);
  if Trim(AJson) = '' then Exit;
  LVal := TJSONObject.ParseJSONValue(AJson);
  if not (LVal is TJSONObject) then
  begin
    LVal.Free;
    Exit;
  end;
  try
    if not TJSONObject(LVal).TryGetValue<TJSONArray>('tips', LArr) then Exit;
    for I := 0 to LArr.Count - 1 do
    begin
      if not (LArr.Items[I] is TJSONObject) then Continue;
      LObj := TJSONObject(LArr.Items[I]);
      Tip := Default(TSelfHealTip);
      LObj.TryGetValue<string>('tip_id', Tip.TipId);
      if not StrToTipKind(Tip.TipId, Kind) then Continue;
      Tip.Kind := Kind;
      LObj.TryGetValue<string>('title', Tip.Title);
      LObj.TryGetValue<string>('step1', Tip.Step1);
      LObj.TryGetValue<string>('step2', Tip.Step2);
      LObj.TryGetValue<string>('action_label', Tip.ActionLabel);
      if (Tip.Title <> '') and (Tip.Step1 <> '') and (Tip.Step2 <> '') then
        ATips := ATips + [Tip];
    end;
    Result := Length(ATips) > 0;
  finally
    LVal.Free;
  end;
end;

function FindSelfHealTip(const ATips: TArray<TSelfHealTip>;
  AKind: TSelfHealTipKind; out ATip: TSelfHealTip): Boolean;
var
  I: Integer;
begin
  Result := False;
  ATip := Default(TSelfHealTip);
  for I := 0 to High(ATips) do
    if ATips[I].Kind = AKind then
    begin
      ATip := ATips[I];
      Exit(True);
    end;
end;

end.
