{ ============================================================================
  DeepBase.HB.FourSelf.Evolution - Evidence-Driven UI Evolution & Diff Engine

  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Evidence-Driven UI Evolution closed-loop module:
               - Version difference comparison between two evidence sets (A vs B)
               - Root cause breakpoint locator (Top-N drop-off clustering)
               - Negative sample handling: identical or negligible diff outputs
                 explicit "无显著变化" (No Significant Change)
               - Markdown and plain-text structured diagnostic reporting
  ============================================================================ }

unit DeepBase.HB.FourSelf.Evolution;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  System.StrUtils,
  System.Generics.Collections,
  System.Generics.Defaults,
  DeepBase.HB.Touchpoint.Types,
  DeepBase.HB.FourSelf.Metrics;

type
  /// <summary>
  /// A single breakpoint / drop-off cluster entry.
  /// </summary>
  TBreakpointItem = record
    ExitPosition: string;
    Count: Integer;
    Percentage: Double;
  end;

  /// <summary>
  /// Differences between Version A and Version B for a specific touchpoint.
  /// </summary>
  TTouchpointDiff = record
    TouchpointId: string;
    VersionACount: Integer;
    VersionBCount: Integer;
    VersionACompletionRate: Double;
    VersionBCompletionRate: Double;
    DeltaCompletionRate: Double;
    VersionADwellTimeAvgMs: Double;
    VersionBDwellTimeAvgMs: Double;
    DeltaDwellTimeMs: Double;
    IsSignificant: Boolean;
    TopBreakpoints: TArray<TBreakpointItem>;
  end;

  /// <summary>
  /// Evolution report summarizing the comparison and top breakpoints.
  /// </summary>
  TEvolutionReport = record
    HasSignificantChange: Boolean;
    SummaryText: string;
    VersionATotal: Integer;
    VersionBTotal: Integer;
    GlobalDeltaCompletionRate: Double;
    TouchpointDiffs: TArray<TTouchpointDiff>;
    GlobalTopBreakpoints: TArray<TBreakpointItem>;
    MarkdownReport: string;
  end;

/// <summary>
/// Compares two versions of evidence datasets and produces an evolution report.
/// If difference is below threshold or identical, outputs "无显著变化".
/// </summary>
function CompareEvidenceVersions(const AVersionA, AVersionB: TArray<TTouchEvidence>;
  const ASignificanceThreshold: Double = 0.02): TEvolutionReport;

/// <summary>
/// Clusters drop-off / exit positions across evidences and returns Top-N breakpoints.
/// </summary>
function LocateTopBreakpoints(const AEvidences: TArray<TTouchEvidence>; ATopN: Integer = 5): TArray<TBreakpointItem>;

implementation

function LocateTopBreakpoints(const AEvidences: TArray<TTouchEvidence>; ATopN: Integer): TArray<TBreakpointItem>;
var
  Counts: TDictionary<string, Integer>;
  I, TotalDrops, TakeN: Integer;
  PosKey: string;
  Items: TList<TBreakpointItem>;
  Item: TBreakpointItem;
  Pair: TPair<string, Integer>;
begin
  Counts := TDictionary<string, Integer>.Create;
  Items := TList<TBreakpointItem>.Create;
  try
    TotalDrops := 0;
    for I := 0 to High(AEvidences) do
    begin
      if (not AEvidences[I].Success) or (AEvidences[I].ExitPosition <> '') then
      begin
        PosKey := AEvidences[I].ExitPosition.Trim;
        if PosKey = '' then
          PosKey := 'UnspecifiedExit';

        if Counts.ContainsKey(PosKey) then
          Counts[PosKey] := Counts[PosKey] + 1
        else
          Counts.Add(PosKey, 1);
        Inc(TotalDrops);
      end;
    end;

    for Pair in Counts do
    begin
      Item.ExitPosition := Pair.Key;
      Item.Count := Pair.Value;
      if TotalDrops > 0 then
        Item.Percentage := (Pair.Value / TotalDrops) * 100.0
      else
        Item.Percentage := 0.0;
      Items.Add(Item);
    end;

    // Sort descending by count
    Items.Sort(TComparer<TBreakpointItem>.Construct(
      function(const Left, Right: TBreakpointItem): Integer
      begin
        Result := Right.Count - Left.Count;
      end
    ));

    TakeN := Min(ATopN, Items.Count);
    SetLength(Result, TakeN);
    for I := 0 to TakeN - 1 do
      Result[I] := Items[I];
  finally
    Items.Free;
    Counts.Free;
  end;
end;

function CompareEvidenceVersions(const AVersionA, AVersionB: TArray<TTouchEvidence>;
  const ASignificanceThreshold: Double): TEvolutionReport;
var
  MetricsA, MetricsB: TFourSelfMetrics;
  UniqueTps: TList<string>;
  Tp: string;
  I, CountA, CountB, SuccA, SuccB: Integer;
  DwellSumA, DwellSumB: Double;
  SubEvsA, SubEvsB: TList<TTouchEvidence>;
  DiffList: TList<TTouchpointDiff>;
  TpDiff: TTouchpointDiff;
  SB: TStringBuilder;
  Bp: TBreakpointItem;
begin
  Result := Default(TEvolutionReport);
  Result.VersionATotal := Length(AVersionA);
  Result.VersionBTotal := Length(AVersionB);

  MetricsA := CalculateFourSelfMetrics(AVersionA);
  MetricsB := CalculateFourSelfMetrics(AVersionB);

  Result.GlobalDeltaCompletionRate := MetricsB.CompletionRate - MetricsA.CompletionRate;
  Result.GlobalTopBreakpoints := LocateTopBreakpoints(AVersionB, 5);

  UniqueTps := TList<string>.Create;
  DiffList := TList<TTouchpointDiff>.Create;
  SubEvsA := TList<TTouchEvidence>.Create;
  SubEvsB := TList<TTouchEvidence>.Create;
  try
    for I := 0 to High(AVersionA) do
      if not UniqueTps.Contains(AVersionA[I].TouchpointId) then
        UniqueTps.Add(AVersionA[I].TouchpointId);

    for I := 0 to High(AVersionB) do
      if not UniqueTps.Contains(AVersionB[I].TouchpointId) then
        UniqueTps.Add(AVersionB[I].TouchpointId);

    Result.HasSignificantChange := False;

    for Tp in UniqueTps do
    begin
      SubEvsA.Clear;
      SubEvsB.Clear;
      CountA := 0; CountB := 0;
      SuccA := 0; SuccB := 0;
      DwellSumA := 0; DwellSumB := 0;

      for I := 0 to High(AVersionA) do
      begin
        if AVersionA[I].TouchpointId = Tp then
        begin
          SubEvsA.Add(AVersionA[I]);
          Inc(CountA);
          if AVersionA[I].Success then Inc(SuccA);
          DwellSumA := DwellSumA + AVersionA[I].DwellTimeMs;
        end;
      end;

      for I := 0 to High(AVersionB) do
      begin
        if AVersionB[I].TouchpointId = Tp then
        begin
          SubEvsB.Add(AVersionB[I]);
          Inc(CountB);
          if AVersionB[I].Success then Inc(SuccB);
          DwellSumB := DwellSumB + AVersionB[I].DwellTimeMs;
        end;
      end;

      TpDiff := Default(TTouchpointDiff);
      TpDiff.TouchpointId := Tp;
      TpDiff.VersionACount := CountA;
      TpDiff.VersionBCount := CountB;

      if CountA > 0 then
      begin
        TpDiff.VersionACompletionRate := SuccA / CountA;
        TpDiff.VersionADwellTimeAvgMs := DwellSumA / CountA;
      end;

      if CountB > 0 then
      begin
        TpDiff.VersionBCompletionRate := SuccB / CountB;
        TpDiff.VersionBDwellTimeAvgMs := DwellSumB / CountB;
      end;

      TpDiff.DeltaCompletionRate := TpDiff.VersionBCompletionRate - TpDiff.VersionACompletionRate;
      TpDiff.DeltaDwellTimeMs := TpDiff.VersionBDwellTimeAvgMs - TpDiff.VersionADwellTimeAvgMs;

      // Significant change threshold check
      if (Abs(TpDiff.DeltaCompletionRate) >= ASignificanceThreshold) or
         (Abs(TpDiff.DeltaDwellTimeMs) >= 1500.0) then
      begin
        TpDiff.IsSignificant := True;
        Result.HasSignificantChange := True;
      end
      else
        TpDiff.IsSignificant := False;

      TpDiff.TopBreakpoints := LocateTopBreakpoints(SubEvsB.ToArray, 3);
      DiffList.Add(TpDiff);
    end;

    if Abs(Result.GlobalDeltaCompletionRate) >= ASignificanceThreshold then
      Result.HasSignificantChange := True;

    Result.TouchpointDiffs := DiffList.ToArray;

    // Generate Summary
    if not Result.HasSignificantChange then
      Result.SummaryText := '无显著变化（两版本证据指标在容差阈值以内，未见显著漂移）'
    else
      Result.SummaryText := Format('检测到显著变化：整体任务完成率变化 %+.2f%% (A: %.1f%% -> B: %.1f%%)',
        [Result.GlobalDeltaCompletionRate * 100.0,
         MetricsA.CompletionRate * 100.0,
         MetricsB.CompletionRate * 100.0]);

    // Build Markdown Report
    SB := TStringBuilder.Create;
    try
      SB.AppendLine('# HB 证据驱动 UI 闭环差异分析报告');
      SB.AppendLine('');
      SB.AppendLine(Format('- **分析状态**: %s', [Result.SummaryText]));
      SB.AppendLine(Format('- **基线样本 (Version A)**: %d 条证据', [Result.VersionATotal]));
      SB.AppendLine(Format('- **对比样本 (Version B)**: %d 条证据', [Result.VersionBTotal]));
      SB.AppendLine(Format('- **显著性阈值**: %.1f%%', [ASignificanceThreshold * 100.0]));
      SB.AppendLine('');

      if not Result.HasSignificantChange then
      begin
        SB.AppendLine('> **结论**：无显著变化。两版证据集行为模式一致，未观察到统计显著的任务完成率或停顿时长漂移。');
      end
      else
      begin
        SB.AppendLine('## 触点级差异对比');
        SB.AppendLine('');
        SB.AppendLine('| 触点 ID | A完成率 | B完成率 | 差异 (Δ) | A耗时 (ms) | B耗时 (ms) | 显著性 |');
        SB.AppendLine('|---|---|---|---|---|---|:---:|');
        for TpDiff in Result.TouchpointDiffs do
        begin
          SB.AppendLine(Format('| `%s` | %.1f%% | %.1f%% | %+.1f%% | %.0f | %.0f | %s |',
            [TpDiff.TouchpointId,
             TpDiff.VersionACompletionRate * 100.0,
             TpDiff.VersionBCompletionRate * 100.0,
             TpDiff.DeltaCompletionRate * 100.0,
             TpDiff.VersionADwellTimeAvgMs,
             TpDiff.VersionBDwellTimeAvgMs,
             IfThen(TpDiff.IsSignificant, '🔴 显著', '⚪ 平稳')]));
        end;
        SB.AppendLine('');

        SB.AppendLine('## Top 断点卡点聚类定位 (Version B)');
        SB.AppendLine('');
        if Length(Result.GlobalTopBreakpoints) = 0 then
          SB.AppendLine('未检测到明显退出卡点（全量任务顺利完成）。')
        else
        begin
          SB.AppendLine('| 排名 | 退出卡点位置 (ExitPosition) | 发生次数 | 占比 |');
          SB.AppendLine('|:---:|---|:---:|:---:|');
          for I := 0 to High(Result.GlobalTopBreakpoints) do
          begin
            Bp := Result.GlobalTopBreakpoints[I];
            SB.AppendLine(Format('| %d | `%s` | %d | %.1f%% |', [I + 1, Bp.ExitPosition, Bp.Count, Bp.Percentage]));
          end;
        end;
      end;

      Result.MarkdownReport := SB.ToString;
    finally
      SB.Free;
    end;

  finally
    SubEvsB.Free;
    SubEvsA.Free;
    DiffList.Free;
    UniqueTps.Free;
  end;
end;

end.
