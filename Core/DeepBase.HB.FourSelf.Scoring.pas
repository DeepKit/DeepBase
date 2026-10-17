{ ============================================================================
  DeepBase.HB.FourSelf.Scoring - Four-Self Black Box Scoring & Engineering Gate Model

  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Four-Self Black Box Scoring Model and G0-G4 Engineering Gate:
               - Evaluates SM, SO, SG, LS scores (0, 1, 2 points per dimension, max 8.0)
               - Fail-closed rule: strictly rejects/fails when evidence count N < 5
               - Anti-dark patterns one-vote veto table (docs/31.hb-test.md §4.2)
               - G0-G4 gate classification: Existence -> Runnable -> Onboardable -> Verifiable -> Improvable
  ============================================================================ }

unit DeepBase.HB.FourSelf.Scoring;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  System.Generics.Collections,
  DeepBase.HB.Touchpoint.Types,
  DeepBase.HB.FourSelf.Metrics;

const
  // Anti-Dark Pattern Veto Flags (docs/31.hb-test.md §4.2)
  DARK_PATTERN_BEHAVIOR_MANIPULATION = $0001; // 行为操纵与诱导 (伪装默认勾选/限制退出途径)
  DARK_PATTERN_FORCED_PROMPT         = $0002; // 诱导型触点 (未主动触发反复弹窗/倒计时强推)
  DARK_PATTERN_FAKE_MARKETING        = $0004; // 假自营销 (商业广告伪装系统关键通知)
  DARK_PATTERN_FAKE_ONBOARDING       = $0008; // 假自承接 (堆砌无实质内容向导)
  DARK_PATTERN_FAKE_GROWTH           = $0010; // 假自成长 (表面替换用户名，未实质沉淀)
  DARK_PATTERN_FAKE_LOW_SERVICE      = $0020; // 假低客服 (隐藏客服入口导致客服量降但用户流失)
  DARK_PATTERN_METRIC_GAMING         = $0040; // 指标游戏 (诱导误触/极小浅色拒绝按钮)

type
  /// <summary>
  /// G0-G4 Engineering Gate tiers.
  /// </summary>
  THbGateLevel = (
    glRejected, // 0: 一票否决 (反暗黑/反操纵)
    glG0,       // 1: 契约存在 (Existence) - 样本不足或未达标
    glG1,       // 2: 事件可运行 (Runnable) - 单元测试通过但指标偏低
    glG2,       // 3: 流程可承接 (Onboardable) - 允许进入灰度
    glG3,       // 4: 指标可验证 (Verifiable) - 允许面向全量发布
    glG4        // 5: 产品可改善 (Improvable) - 获评四自标杆功能
  );

  /// <summary>
  /// Scoring evaluation result.
  /// </summary>
  TScoringResult = record
    GateLevel: THbGateLevel;
    TotalScore: Double;      // 0.0 .. 8.0 (4 dimensions * 2 points max)
    SMScore: Integer;        // 0, 1, 2
    SOScore: Integer;        // 0, 1, 2
    SGScore: Integer;        // 0, 1, 2
    LSScore: Integer;        // 0, 1, 2
    IsPassed: Boolean;
    FailClosedTriggered: Boolean;
    AntiDarkPatternTriggered: Boolean;
    VerdictSummary: string;
    ZeroScoreExplanations: TArray<string>;
  end;

/// <summary>
/// Evaluates Four-Self delivery metrics against G0-G4 engineering gate thresholds.
/// Pure function: strictly deterministic, zero external state, zero side effects.
/// </summary>
function EvaluateFourSelfScore(const AMetrics: TFourSelfMetrics;
  AAntiDarkPatternFlags: Cardinal = 0): TScoringResult;

/// <summary>
/// Returns standard string label for a gate tier.
/// </summary>
function GateLevelToString(AGate: THbGateLevel): string;

implementation

function GateLevelToString(AGate: THbGateLevel): string;
begin
  case AGate of
    glRejected: Result := 'Rejected (一票否决)';
    glG0:       Result := 'G0: 契约存在 (Existence)';
    glG1:       Result := 'G1: 事件可运行 (Runnable)';
    glG2:       Result := 'G2: 流程可承接 (Onboardable)';
    glG3:       Result := 'G3: 指标可验证 (Verifiable)';
    glG4:       Result := 'G4: 产品可改善 (Improvable)';
  else
    Result := 'Unknown';
  end;
end;

function EvaluateFourSelfScore(const AMetrics: TFourSelfMetrics;
  AAntiDarkPatternFlags: Cardinal): TScoringResult;
var
  ZeroReasons: TList<string>;
begin
  Result := Default(TScoringResult);
  ZeroReasons := TList<string>.Create;
  try
    // 1. Fail-closed check: N < 5 cannot make valid statistical inference
    if AMetrics.TotalEvidences < 5 then
    begin
      Result.GateLevel := glG0;
      Result.IsPassed := False;
      Result.FailClosedTriggered := True;
      Result.TotalScore := 0.0;
      Result.VerdictSummary := Format('证据不足 (N=%d < 5)，触发 fail-closed 门禁，禁止打出合格分。',
        [AMetrics.TotalEvidences]);
      ZeroReasons.Add('有效证据样本量不足 5 条，无法支持统计学有效置信度');
      Result.ZeroScoreExplanations := ZeroReasons.ToArray;
      Exit;
    end;

    // 2. Anti-dark pattern check: one-vote veto table (docs/31.hb-test.md §4.2)
    if AAntiDarkPatternFlags <> 0 then
    begin
      Result.GateLevel := glRejected;
      Result.IsPassed := False;
      Result.AntiDarkPatternTriggered := True;
      Result.TotalScore := 0.0;
      Result.VerdictSummary := '触发反暗黑/反操纵一票否决 (Anti-Dark Patterns Veto)，直接判定验收不合格。';
      if (AAntiDarkPatternFlags and DARK_PATTERN_BEHAVIOR_MANIPULATION) <> 0 then
        ZeroReasons.Add('检测到行为操纵与诱导设计（伪装默认选项或限制用户退出途径）');
      if (AAntiDarkPatternFlags and DARK_PATTERN_FORCED_PROMPT) <> 0 then
        ZeroReasons.Add('检测到诱导型触点（未主动触发强推弹窗或阻断工作流）');
      if (AAntiDarkPatternFlags and DARK_PATTERN_FAKE_MARKETING) <> 0 then
        ZeroReasons.Add('检测到假自营销（将商业广告包装为必备功能通知）');
      if (AAntiDarkPatternFlags and DARK_PATTERN_FAKE_ONBOARDING) <> 0 then
        ZeroReasons.Add('检测到假自承接（向导堆砌无实质解决问题能力）');
      if (AAntiDarkPatternFlags and DARK_PATTERN_FAKE_GROWTH) <> 0 then
        ZeroReasons.Add('检测到假自成长（未实质沉淀用户知识与纠错偏好）');
      if (AAntiDarkPatternFlags and DARK_PATTERN_FAKE_LOW_SERVICE) <> 0 then
        ZeroReasons.Add('检测到假低客服（故意隐藏客服入口虚降咨询量导致流失）');
      if (AAntiDarkPatternFlags and DARK_PATTERN_METRIC_GAMING) <> 0 then
        ZeroReasons.Add('检测到指标游戏（诱导误触或极小浅色拒绝按钮）');
      Result.ZeroScoreExplanations := ZeroReasons.ToArray;
      Exit;
    end;

    // 3. Dimension Scoring (0, 1, 2)
    // --- SM: 自营销 (价值显影) ---
    if (AMetrics.DiscoveryRate >= 0.85) and (AMetrics.TouchpointExitRate <= 0.15) then
      Result.SMScore := 2
    else if AMetrics.DiscoveryRate >= 0.60 then
      Result.SMScore := 1
    else
    begin
      Result.SMScore := 0;
      ZeroReasons.Add(Format('自营销 (SM) 得分 0: 探索发现率偏低 (%.1f%% < 60%%) 或退出率偏高 (%.1f%%)',
        [AMetrics.DiscoveryRate * 100.0, AMetrics.TouchpointExitRate * 100.0]));
    end;

    // --- SO: 自承接 ---
    if (AMetrics.CompletionRate >= 0.85) and (AMetrics.DropOffRate <= 0.15) then
      Result.SOScore := 2
    else if AMetrics.CompletionRate >= 0.60 then
      Result.SOScore := 1
    else
    begin
      Result.SOScore := 0;
      ZeroReasons.Add(Format('自承接 (SO) 得分 0: 任务完成率不足 (%.1f%% < 60%%)，流失率偏高 (%.1f%%)',
        [AMetrics.CompletionRate * 100.0, AMetrics.DropOffRate * 100.0]));
    end;

    // --- SG: 自成长 ---
    if AMetrics.HasPositiveLearningGain and (AMetrics.LearningGainRatio >= 0.15) then
      Result.SGScore := 2
    else if AMetrics.HasPositiveLearningGain then
      Result.SGScore := 1
    else
    begin
      Result.SGScore := 0;
      ZeroReasons.Add(Format('自成长 (SG) 得分 0: 学习增益未见正向衰减 (LG=%.0f ms <= 0)',
        [AMetrics.LearningGainMs]));
    end;

    // --- LS: 低客服 ---
    if (AMetrics.SupportDeflectionRate >= 0.80) and (AMetrics.UnresolvedWithoutSupportRate <= 0.05) then
      Result.LSScore := 2
    else if AMetrics.SupportDeflectionRate >= 0.60 then
      Result.LSScore := 1
    else
    begin
      Result.LSScore := 0;
      ZeroReasons.Add(Format('低客服 (LS) 得分 0: 自助化解率未达标 (SDR=%.1f%% < 60%%) 或未解决流失率偏高 (%.1f%%)',
        [AMetrics.SupportDeflectionRate * 100.0, AMetrics.UnresolvedWithoutSupportRate * 100.0]));
    end;

    Result.TotalScore := Result.SMScore + Result.SOScore + Result.SGScore + Result.LSScore;
    Result.ZeroScoreExplanations := ZeroReasons.ToArray;

    // 4. Gate Tier Mapping
    if (Result.TotalScore >= 7.0) and (AMetrics.CompletionRate >= 0.90) and
       (AMetrics.SupportDeflectionRate >= 0.85) and AMetrics.HasPositiveLearningGain then
    begin
      Result.GateLevel := glG4;
      Result.IsPassed := True;
      Result.VerdictSummary := Format('评级 G4 (四自标杆功能) · 总分 %.1f/8.0 · 任务完成率 %.1f%% · 自助化解率 %.1f%%',
        [Result.TotalScore, AMetrics.CompletionRate * 100.0, AMetrics.SupportDeflectionRate * 100.0]);
    end
    else if (Result.TotalScore >= 5.0) and (AMetrics.CompletionRate >= 0.80) and
            (AMetrics.SupportDeflectionRate >= 0.75) then
    begin
      Result.GateLevel := glG3;
      Result.IsPassed := True;
      Result.VerdictSummary := Format('评级 G3 (指标可验证) · 总分 %.1f/8.0 · 允许面向全量发布',
        [Result.TotalScore]);
    end
    else if (Result.TotalScore >= 4.0) and (AMetrics.CompletionRate >= 0.65) then
    begin
      Result.GateLevel := glG2;
      Result.IsPassed := True;
      Result.VerdictSummary := Format('评级 G2 (流程可承接) · 总分 %.1f/8.0 · 允许进入灰度发布',
        [Result.TotalScore]);
    end
    else if Result.TotalScore >= 2.0 then
    begin
      Result.GateLevel := glG1;
      Result.IsPassed := False;
      Result.VerdictSummary := Format('评级 G1 (事件可运行) · 总分 %.1f/8.0 · 仅允许在集成环境测试',
        [Result.TotalScore]);
    end
    else
    begin
      Result.GateLevel := glG0;
      Result.IsPassed := False;
      Result.VerdictSummary := Format('评级 G0 (契约存在但未达标) · 总分 %.1f/8.0 · 需返工优化',
        [Result.TotalScore]);
    end;

  finally
    ZeroReasons.Free;
  end;
end;

end.
