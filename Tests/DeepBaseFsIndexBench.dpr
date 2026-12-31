program DeepBaseFsIndexBench;

{$APPTYPE CONSOLE}

{ ============================================================================
  DeepBaseFsIndexBench - Headless 1M/5M Synthetic Benchmark & 500k Stream RSS

  Measures:
    - Process WorkingSet (RSS) and PrivateUsage before/after build (K32GetProcessMemoryInfo)
    - Cold build duration (ms)
    - Hot Top-50 search P50/P95/P99 across all 4 sorts & CJK polyphone pinyin
    - 500k slow-stream scan_tree RSS delta (proves bounded streaming memory)
  ============================================================================ }

uses
  System.SysUtils,
  System.IOUtils,
  System.Generics.Collections,
  Winapi.Windows,
  DeepBase.FS.IndexContract in '..\Core\DeepBase.FS.IndexContract.pas',
  DeepBase.Text.Pinyin in '..\Features\DeepBase.Text.Pinyin.pas',
  DeepBase.FS.NtfsIndex in '..\Features\DeepBase.FS.NtfsIndex.pas',
  IndexSvc.Visibility in '..\Tools\IndexService\IndexSvc.Visibility.pas',
  IndexSvc.MmapStore in '..\Tools\IndexService\IndexSvc.MmapStore.pas',
  IndexSvc.DeltaOverlay in '..\Tools\IndexService\IndexSvc.DeltaOverlay.pas',
  IndexSvc.Engine in '..\Tools\IndexService\IndexSvc.Engine.pas',
  IndexSvc.Snapshot in '..\Tools\IndexService\IndexSvc.Snapshot.pas';

type
  TProcessMemoryCountersEx = record
    cb: DWORD;
    PageFaultCount: DWORD;
    PeakWorkingSetSize: NativeUInt;
    WorkingSetSize: NativeUInt;
    QuotaPeakPagedPoolUsage: NativeUInt;
    QuotaPagedPoolUsage: NativeUInt;
    QuotaPeakNonPagedPoolUsage: NativeUInt;
    QuotaNonPagedPoolUsage: NativeUInt;
    PagefileUsage: NativeUInt;
    PeakPagefileUsage: NativeUInt;
    PrivateUsage: NativeUInt;
  end;

  TAllowAllChecker = class(TInterfacedObject, IDbVisibilityChecker)
  public
    function CheckPathChain(const Caller: TDbCallerVisContext;
      const VolumeRoot: string; VolumeSerial: UInt64;
      const ChainFileIds: TArray<TDbFileId128>;
      const ChainNames: TArray<string>;
      RequireListOnLast: Boolean): TDbVisibilityCheckResult;
  end;

function K32GetProcessMemoryInfo(Process: THandle;
  out ppsmemCounters: TProcessMemoryCountersEx; cb: DWORD): BOOL; stdcall;
  external 'kernel32.dll' name 'K32GetProcessMemoryInfo';

function TAllowAllChecker.CheckPathChain(const Caller: TDbCallerVisContext;
  const VolumeRoot: string; VolumeSerial: UInt64;
  const ChainFileIds: TArray<TDbFileId128>; const ChainNames: TArray<string>;
  RequireListOnLast: Boolean): TDbVisibilityCheckResult;
begin
  Result := vrAllowed;
end;

procedure QueryMemMB(out RssMB, PrivateMB: Double);
var
  MC: TProcessMemoryCountersEx;
begin
  MC := System.Default(TProcessMemoryCountersEx);
  MC.cb := SizeOf(MC);
  if K32GetProcessMemoryInfo(GetCurrentProcess, MC, SizeOf(MC)) then
  begin
    RssMB := MC.WorkingSetSize / (1024.0 * 1024.0);
    PrivateMB := MC.PrivateUsage / (1024.0 * 1024.0);
  end
  else
  begin
    RssMB := 0;
    PrivateMB := 0;
  end;
end;

function Percentile(const Samples: TArray<Double>; P: Double): Double;
var
  Idx: Integer;
begin
  if Length(Samples) = 0 then
    Exit(0);
  Idx := Round((Length(Samples) - 1) * P);
  if Idx < 0 then Idx := 0;
  if Idx > High(Samples) then Idx := High(Samples);
  Result := Samples[Idx];
end;

procedure RunBenchmark(ObjTotal, StreamLimit: Integer);
const
  CExtList: array[0..7] of string = (
    '.txt', '.pas', '.py', '.json', '.md', '.log', '.bin', '.csv'
  );
var
  Eng: TDbVolumeIndexEngine;
  Vis: IDbVisibilityChecker;
  Caller: TDbCallerVisContext;
  RootId, DirId: TDbFileId128;
  DirCount, UniquePool, I, Q, BatchN: Integer;
  NamesPool: TArray<string>;
  Rss0, Priv0, Rss1, Priv1, RssStreamBefore, RssStreamPeak, RssNow, PrivNow: Double;
  T0, T1, QT0, QT1, Freq: Int64;
  BuildMs: Double;
  SReq: TDbFsSearchRequest;
  SRes: TDbFsSearchResult;
  Lats: TArray<Double>;
  SortOrder: TDbFsSearchSort;
  Queries: array[0..4] of string;
  TReq: TDbFsScanTreeRequest;
  TRes: TDbFsScanTreeResult;
  StreamCount: Integer;
  HanPrefix, MmapDir, VolSafe, Err: string;
  RssMmap, PrivMmap, MmapCommitMs, StatsMs: Double;
  EngMmap: TDbVolumeIndexEngine;
  View: IDbMmapSnapshotView;
  LoadedGen: UInt64;
  DummyJ: TDbUsnJournalInfo;
  StRes: TDbFsStatsResult;
  MmapHotLats: TArray<Double>;
begin
  QueryPerformanceFrequency(Freq);
  EnsurePinyinReady;
  QueryMemMB(Rss0, Priv0);

  DirCount := ObjTotal div 20;
  if DirCount < 10 then DirCount := 10;
  UniquePool := 150000;
  if UniquePool > ObjTotal then UniquePool := ObjTotal;
  SetLength(NamesPool, UniquePool);
  // U+91CD U+5E86 = chongqing (polyphone)
  HanPrefix := Char($91CD) + Char($5E86) + '_';
  for I := 0 to UniquePool - 1 do
  begin
    if (I mod 10) = 0 then
      NamesPool[I] := HanPrefix + IntToStr(I) + CExtList[I and 7]
    else
      NamesPool[I] := 'file_' + IntToStr(I) + CExtList[I and 7];
  end;

  Eng := TDbVolumeIndexEngine.Create('\\?\Volume{bench}\', 'Z:\', 999, 4096);
  Vis := TAllowAllChecker.Create;
  Caller := System.Default(TDbCallerVisContext);
  Caller.ContextId := 'bench-ctx';
  try
    Eng.ReserveCapacity(UInt32(ObjTotal + 16), UInt32(ObjTotal + 16));
    RootId := TDbFileId128.Create(5);
    Eng.SetRootFileId(RootId);
    QueryPerformanceCounter(T0);
    for I := 1 to DirCount do
    begin
      DirId := TDbFileId128.Create(UInt64(100 + I));
      Eng.UpsertObject(DirId, RootId, 'd_' + IntToStr(I), FILE_ATTRIBUTE_DIRECTORY,
        0, 0, UInt64(I), msHydrated, esAuthoritative);
    end;
    for I := 1 to ObjTotal - DirCount - 1 do
    begin
      DirId := TDbFileId128.Create(UInt64(100 + (I mod DirCount) + 1));
      Eng.UpsertObject(TDbFileId128.Create(UInt64(1000000 + I)), DirId,
        NamesPool[I mod UniquePool], FILE_ATTRIBUTE_ARCHIVE,
        UInt64((I mod 100000) * 10), UInt64(((I mod 100000) * 10 + 4095) and not 4095),
        UInt64(I), msHydrated, esAuthoritative);
    end;
    Eng.SetVolumeState(vsReady);
    QueryPerformanceCounter(T1);
    BuildMs := (T1 - T0) * 1000.0 / Freq;
    NamesPool := nil; // release generator pool before measuring engine RSS
    QueryMemMB(Rss1, Priv1);

    Writeln(Format('{"objects":%d,"edges":%d,"unique_names":%d,"build_ms":%.1f,' +
      '"rss_before_mb":%.2f,"rss_after_mb":%.2f,"rss_delta_mb":%.2f,' +
      '"private_delta_mb":%.2f,"rss_bytes_per_obj":%.1f',
      [Eng.ObjectCount, Eng.EdgeCount, Eng.NameCount, BuildMs,
       Rss0, Rss1, Rss1 - Rss0, Priv1 - Priv0,
       (Rss1 - Rss0) * 1024.0 * 1024.0 / Eng.ObjectCount]));

    // Hot Top-50 latency matrix (4 sorts + polyphone pinyin)
    Queries[0] := 'file_1234';
    Queries[1] := 'chongqing';
    Queries[2] := 'report';
    Queries[3] := 'file_99';
    Queries[4] := 'zq_';
    SetLength(Lats, 20);
    Write(',"search_latencies":{');
    for SortOrder := Low(TDbFsSearchSort) to High(TDbFsSearchSort) do
    begin
      for Q := 0 to High(Lats) do
      begin
        SReq := TDbFsSearchRequest.Default(Queries[Q mod Length(Queries)]);
        SReq.Limit := 50;
        SReq.Sort := SortOrder;
        SReq.UsePinyin := True;
        QueryPerformanceCounter(QT0);
        SRes := Eng.Search(SReq, Caller, Vis);
        QueryPerformanceCounter(QT1);
        Lats[Q] := (QT1 - QT0) * 1000.0 / Freq;
        if not SRes.Ok then
          Writeln(ErrOutput, 'Search failed');
      end;
      TArray.Sort<Double>(Lats);
      if SortOrder > Low(TDbFsSearchSort) then
        Write(',');
      Write(Format('"%s":{"p50_ms":%.2f,"p95_ms":%.2f,"p99_ms":%.2f}',
        [FsSearchSortToStr(SortOrder), Percentile(Lats, 0.5),
         Percentile(Lats, 0.95), Percentile(Lats, 0.99)]));
    end;
    Write('}');

    // 500k slow-stream scan_tree RSS delta check
    if StreamLimit > 0 then
    begin
      QueryMemMB(RssStreamBefore, PrivNow);
      RssStreamPeak := RssStreamBefore;
      StreamCount := 0;
      BatchN := 0;
      TReq := TDbFsScanTreeRequest.Default('Z:\');
      TReq.IncludeDirs := False;
      TRes := Eng.ScanTree(TReq, Caller, Vis,
        function(const Items: TArray<TDbFsTreeItem>): Boolean
        begin
          Inc(StreamCount, Length(Items));
          Inc(BatchN);
          if (BatchN mod 200) = 0 then
          begin
            QueryMemMB(RssNow, PrivNow);
            if RssNow > RssStreamPeak then
              RssStreamPeak := RssNow;
          end;
          Result := StreamCount < StreamLimit;
        end);
      QueryMemMB(RssNow, PrivNow);
      if RssNow > RssStreamPeak then
        RssStreamPeak := RssNow;
      Writeln(Format(',"stream_items":%d,"stream_rss_before_mb":%.2f,' +
        '"stream_rss_peak_mb":%.2f,"stream_rss_delta_mb":%.2f,"stream_ok":%s',
        [StreamCount, RssStreamBefore, RssStreamPeak,
         RssStreamPeak - RssStreamBefore, LowerCase(BoolToStr(TRes.Ok, True))]));
    end;

    // v2 Mmap commit + clean remount Private Commit & cold/hot/stats benchmark (zero EmptyWorkingSet!)
    MmapDir := TPath.Combine(TPath.GetTempPath, 'db_bench_mmap_' + IntToStr(GetCurrentProcessId));
    ForceDirectories(MmapDir);
    EngMmap := nil;
    DummyJ := System.Default(TDbUsnJournalInfo);
    try
      QueryPerformanceCounter(T0);
      if Eng.CommitToMmapSnapshot(MmapDir, Err) then
      begin
        QueryPerformanceCounter(T1);
        MmapCommitMs := (T1 - T0) * 1000.0 / Freq;
        VolSafe := VolumeSafeToken(Eng.VolumeGuid);
        FreeAndNil(Eng);
        HeapCompact(GetProcessHeap, 0);
        if OpenBestSnapshotView(MmapDir, VolSafe, DummyJ, False, View, LoadedGen, Err) then
        begin
          EngMmap := TDbVolumeIndexEngine.Create('\\?\Volume{bench}\', 'Z:\', 999, 4096);
          EngMmap.MountMmapSnapshot(View, LoadedGen);
          View := nil;
          EngMmap.SetVolumeState(vsReady);
          QueryMemMB(RssMmap, PrivMmap);

          SetLength(MmapHotLats, 10);
          for Q := 0 to High(MmapHotLats) do
          begin
            SReq := TDbFsSearchRequest.Default(Queries[Q mod Length(Queries)]);
            SReq.Limit := 50;
            SReq.Sort := ssRelevance;
            SReq.UsePinyin := True;
            QueryPerformanceCounter(QT0);
            SRes := EngMmap.Search(SReq, Caller, Vis);
            QueryPerformanceCounter(QT1);
            MmapHotLats[Q] := (QT1 - QT0) * 1000.0 / Freq;
          end;
          TArray.Sort<Double>(MmapHotLats);

          QueryPerformanceCounter(QT0);
          StRes := EngMmap.Stats(TDbFsStatsRequest.Default('Z:\'), Caller, Vis);
          QueryPerformanceCounter(QT1);
          StatsMs := (QT1 - QT0) * 1000.0 / Freq;

          Writeln(Format(',"mmap_v2":{"commit_ms":%.1f,"rss_mb":%.2f,"private_mb":%.2f,' +
            '"private_delta_mb":%.2f,"search_p50_ms":%.2f,"search_p95_ms":%.2f,' +
            '"stats_ms":%.2f,"stats_ok":%s}}',
            [MmapCommitMs, RssMmap, PrivMmap, PrivMmap - Priv0,
             Percentile(MmapHotLats, 0.5), Percentile(MmapHotLats, 0.95),
             StatsMs, LowerCase(BoolToStr(StRes.Ok, True))]));
        end
        else
          Writeln(',"mmap_v2":{"error":"mount_failed"}}');
      end
      else
        Writeln(',"mmap_v2":{"error":"commit_failed"}}');
    finally
      EngMmap.Free;
      if TDirectory.Exists(MmapDir) then
        TDirectory.Delete(MmapDir, True);
    end;
  finally
    Eng.Free;
  end;
end;

var
  Count, StreamLim: Integer;
begin
  Count := 1000000;
  StreamLim := 500000;
  if ParamCount >= 1 then
    Count := StrToIntDef(ParamStr(1), 1000000);
  if ParamCount >= 2 then
    StreamLim := StrToIntDef(ParamStr(2), 500000);
  RunBenchmark(Count, StreamLim);
end.
