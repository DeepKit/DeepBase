program CuWp1.DualCliConcurrencyProbe;

{ ============================================================================
  CuWp1.DualCliConcurrencyProbe - CU-WP1 真双进程并发与硬崩围栏控制台探针
  零 GUI、零鼠标键盘输入、零写业务库。
  验证：
  1. 双独立 OS 子进程并发竞态 TryAcquireDispatch -> 严格 1 Acquired / 1 AlreadyDispatching
  2. 硬崩（Halt(99)）后 TTL 未过仍阻塞；TTL 过期后转 uncertain（零第二次 dispatching）
  3. 旧 (owner_token, fencing_epoch) 围栏写拒绝
  4. payload_mismatch 拒收 + human_pending + 裁决 #2 人工接管续跑/停机判定
  5. 笔记本安全急停键 Ctrl+Alt+F12 自检、仅读高位 $8000、仅释放本引擎按下的修饰键
  ============================================================================ }

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.DateUtils,
  Winapi.Windows,
  FireDAC.Comp.Client, FireDAC.Stan.Intf, FireDAC.Stan.Def,
  FireDAC.Stan.Option, FireDAC.Stan.Async, FireDAC.DApt,
  FireDAC.Phys.SQLite, FireDAC.Phys.SQLiteDef,
  DeepBase.Desktop.Actor.Types,
  DeepBase.Desktop.Actor.Binding,
  DeepBase.Desktop.Actor.DispatchLedger;

var
  GFailCount: Integer;

procedure Check(ACond: Boolean; const ALabel: string; const ADetail: string = '');
begin
  if ACond then
    Writeln('[PASS] ' + ALabel)
  else
  begin
    Inc(GFailCount);
    Writeln('[FAIL] ' + ALabel + ' | ' + ADetail);
  end;
end;

function AcquireResultToStr(ARes: TDispatchAcquireResult): string;
begin
  case ARes of
    dlrAcquired: Result := 'dlrAcquired';
    dlrAlreadyDispatching: Result := 'dlrAlreadyDispatching';
    dlrAlreadyConfirmed: Result := 'dlrAlreadyConfirmed';
    dlrUncertainBlocked: Result := 'dlrUncertainBlocked';
    dlrHumanPendingBlocked: Result := 'dlrHumanPendingBlocked';
    dlrPayloadMismatch: Result := 'dlrPayloadMismatch';
    dlrInvalidInput: Result := 'dlrInvalidInput';
    dlrStorageError: Result := 'dlrStorageError';
  else
    Result := 'unknown';
  end;
end;

function MakeIntent(const AInstanceId: string): TDispatchIntentKey;
begin
  Result := Default(TDispatchIntentKey);
  Result.Domain := 'cu_wp1_probe';
  Result.TenantOrAccount := 'tenant_a';
  Result.EntityId := 'entity_001';
  Result.ActionVerb := 'submit';
  Result.IntentInstanceId := AInstanceId;
end;

function MakeEvidence(const APayloadSha: string): TDispatchEvidence;
begin
  Result := Default(TDispatchEvidence);
  Result.BindingSha256 := 'bind-sha-001';
  Result.StepKey := 'btn_submit';
  Result.PayloadSha256 := APayloadSha;
  Result.PublisherNs := 'official';
  Result.SlotKey := '{"app_ver_band":"1.x","dpi_scale_pct":100,"expected_h":600,"expected_w":800,"profile_key":"probe.p1","publisher_ns":"official"}';
  Result.ProfileKey := 'probe.p1';
  Result.ProfileGen := 1;
  Result.ProfileSha256 := 'prof-sha-001';
  Result.EnvHash := 'env-hash-001';
end;

procedure RunWorkerMode;
var
  LDbPath, LInstanceId, LPayloadSha, LOutFile, LReadyFile, LGoFile, LErr: string;
  LTtlSec: Integer;
  LCrashAfterAcquire: Boolean;
  LLedger: TCuDispatchLedger;
  LRec: TDispatchRecord;
  LRes: TDispatchAcquireResult;
  LNow: TDateTime;
begin
  LDbPath := ParamStr(2);
  LInstanceId := ParamStr(3);
  LPayloadSha := ParamStr(4);
  LTtlSec := StrToIntDef(ParamStr(5), 30);
  LCrashAfterAcquire := SameText(ParamStr(6), 'crash');
  LOutFile := ParamStr(7);
  LReadyFile := ParamStr(8);
  LGoFile := ParamStr(9);

  if (LReadyFile <> '') and (LReadyFile <> '-') and (LGoFile <> '') and (LGoFile <> '-') then
  begin
    TFile.WriteAllText(LReadyFile, 'ready', TEncoding.UTF8);
    while not TFile.Exists(LGoFile) do
      Sleep(5);
  end;

  LLedger := TCuDispatchLedger.Create(LDbPath);
  try
    LNow := TTimeZone.Local.ToUniversalTime(Now);
    LRes := LLedger.TryAcquireDispatch(MakeIntent(LInstanceId), MakeEvidence(LPayloadSha),
      LTtlSec, LNow, LRec, LErr);
    TFile.WriteAllText(LOutFile,
      AcquireResultToStr(LRes) + '|' + DispatchStateToStr(LRec.State) + '|' +
      LRec.OwnerToken + '|' + IntToStr(LRec.FencingEpoch) + '|' + LErr,
      TEncoding.UTF8);
    if LCrashAfterAcquire and (LRes = dlrAcquired) then
      Halt(99);
    if LRes = dlrStorageError then
      Halt(2);
  finally
    LLedger.Free;
  end;
  Halt(0);
end;

function LaunchWorker(const AExePath, ADbPath, AInstanceId, APayloadSha: string;
  ATtlSec: Integer; ACrash: Boolean; const AOutFile, AReadyFile, AGoFile: string;
  out AProcHandle: THandle): Boolean;
var
  LCmd: string;
  LSI: TStartupInfo;
  LPI: TProcessInformation;
  LCrashArg, LReadyArg, LGoArg: string;
begin
  AProcHandle := 0;
  if ACrash then LCrashArg := 'crash' else LCrashArg := 'normal';
  if AReadyFile <> '' then LReadyArg := '"' + AReadyFile + '"' else LReadyArg := '-';
  if AGoFile <> '' then LGoArg := '"' + AGoFile + '"' else LGoArg := '-';
  LCmd := Format('"%s" --worker "%s" "%s" "%s" %d %s "%s" %s %s',
    [AExePath, ADbPath, AInstanceId, APayloadSha, ATtlSec, LCrashArg, AOutFile, LReadyArg, LGoArg]);
  UniqueString(LCmd);
  FillChar(LSI, SizeOf(LSI), 0);
  LSI.cb := SizeOf(LSI);
  FillChar(LPI, SizeOf(LPI), 0);
  Result := CreateProcessW(nil, PChar(LCmd), nil, nil, False, CREATE_NO_WINDOW, nil, nil, LSI, LPI);
  if Result then
  begin
    CloseHandle(LPI.hThread);
    AProcHandle := LPI.hProcess;
  end;
end;

function WaitProcExitCode(AHandle: THandle; ATimeoutMs: DWORD): DWORD;
begin
  Result := $FFFFFFFF;
  if WaitForSingleObject(AHandle, ATimeoutMs) = WAIT_OBJECT_0 then
    GetExitCodeProcess(AHandle, Result);
  CloseHandle(AHandle);
end;

function ReadToken(const AText: string; AIndex: Integer): string;
var
  LParts: TArray<string>;
begin
  LParts := AText.Split(['|']);
  if (AIndex >= 0) and (AIndex < Length(LParts)) then
    Result := LParts[AIndex]
  else
    Result := '';
end;

procedure RunMainSuite;
var
  LDir, LDbPath, LExe, LErr: string;
  LR1, LR2, LG, LO1, LO2, LO3, LO4: string;
  LH1, LH2, LH3, LH4: THandle;
  LC1, LC2, LC3, LC4: DWORD;
  LS1, LS2, LS3, LS4: string;
  LLedger: TCuDispatchLedger;
  LRec, LRecPending: TDispatchRecord;
  LRes: TDispatchAcquireResult;
  LStaleToken: string;
  LStaleEpoch: Int64;
  LCanResume: Boolean;
  LReceipt: THumanTakeoverReceipt;
  LCfg: TEmergencyStopConfig;
  LGuard: TUnifiedCancellationGuard;
  LLowBitOnly, LHighBitDown, LIsEmerg: Boolean;
  LReason: string;
  LReleaseInputs: TArray<TInput>;
  LIntent: TDispatchIntentKey;
  LNow: TDateTime;
begin
  LExe := ParamStr(0);
  LDir := TPath.Combine(TPath.GetTempPath, 'cu-wp1-conc-' + FormatDateTime('yyyymmddhhnnsszzz', Now));
  TDirectory.CreateDirectory(LDir);
  LDbPath := TPath.Combine(LDir, 'cu_dispatch_ledger.db');
  try
    // Pre-create schema cleanly
    LLedger := TCuDispatchLedger.Create(LDbPath);
    try
      LLedger.EnsureSchema;
    finally
      LLedger.Free;
    end;

    // 1. Real dual-process race on identical intent key
    LR1 := TPath.Combine(LDir, 'r1.flag');
    LR2 := TPath.Combine(LDir, 'r2.flag');
    LG := TPath.Combine(LDir, 'go.flag');
    LO1 := TPath.Combine(LDir, 'o1.txt');
    LO2 := TPath.Combine(LDir, 'o2.txt');
    Check(LaunchWorker(LExe, LDbPath, 'race-001', 'pay-sha-1', 30, False, LO1, LR1, LG, LH1),
      'spawn_worker_1');
    Check(LaunchWorker(LExe, LDbPath, 'race-001', 'pay-sha-1', 30, False, LO2, LR2, LG, LH2),
      'spawn_worker_2');
    while (not TFile.Exists(LR1)) or (not TFile.Exists(LR2)) do
      Sleep(5);
    TFile.WriteAllText(LG, 'go', TEncoding.UTF8);
    LC1 := WaitProcExitCode(LH1, 15000);
    LC2 := WaitProcExitCode(LH2, 15000);
    LS1 := Trim(TFile.ReadAllText(LO1, TEncoding.UTF8));
    LS2 := Trim(TFile.ReadAllText(LO2, TEncoding.UTF8));
    Check((LC1 = 0) and (LC2 = 0), 'dual_process_exit_zero', Format('c1=%d c2=%d', [LC1, LC2]));
    Check(
      ((ReadToken(LS1, 0) = 'dlrAcquired') and (ReadToken(LS2, 0) = 'dlrAlreadyDispatching')) or
      ((ReadToken(LS2, 0) = 'dlrAcquired') and (ReadToken(LS1, 0) = 'dlrAlreadyDispatching')),
      'dual_process_strict_one_winner', 's1=' + LS1 + ' s2=' + LS2);

    // 2. Hard-crash simulation + TTL fencing
    LO3 := TPath.Combine(LDir, 'o3.txt');
    LO4 := TPath.Combine(LDir, 'o4.txt');
    Check(LaunchWorker(LExe, LDbPath, 'crash-001', 'pay-sha-crash', 1, True, LO3, '', '', LH3),
      'spawn_crash_worker');
    LC3 := WaitProcExitCode(LH3, 15000);
    LS3 := Trim(TFile.ReadAllText(LO3, TEncoding.UTF8));
    Check((LC3 = 99) and (ReadToken(LS3, 0) = 'dlrAcquired'), 'hard_crash_worker_halt_99',
      Format('code=%d out=%s', [LC3, LS3]));
    LStaleToken := ReadToken(LS3, 2);
    LStaleEpoch := StrToInt64Def(ReadToken(LS3, 3), 0);

    // Immediately before TTL expires -> blocked as AlreadyDispatching
    LLedger := TCuDispatchLedger.Create(LDbPath);
    try
      LNow := TTimeZone.Local.ToUniversalTime(Now);
      LRes := LLedger.TryAcquireDispatch(MakeIntent('crash-001'), MakeEvidence('pay-sha-crash'),
        30, LNow, LRec, LErr);
      Check(LRes = dlrAlreadyDispatching, 'crash_before_ttl_blocked_dispatching', AcquireResultToStr(LRes));

      // Wait past 1s TTL -> child #4 MUST convert row to uncertain, zero second dispatching
      Sleep(1400);
      Check(LaunchWorker(LExe, LDbPath, 'crash-001', 'pay-sha-crash', 30, False, LO4, '', '', LH4),
        'spawn_post_ttl_worker');
      LC4 := WaitProcExitCode(LH4, 15000);
      LS4 := Trim(TFile.ReadAllText(LO4, TEncoding.UTF8));
      Check((LC4 = 0) and (ReadToken(LS4, 0) = 'dlrUncertainBlocked') and (ReadToken(LS4, 1) = 'uncertain'),
        'crash_after_ttl_fenced_uncertain', Format('code=%d out=%s', [LC4, LS4]));

      // Stale (owner_token, fencing_epoch) from crashed worker must fail fenced update
      LIntent := MakeIntent('crash-001');
      Check(not LLedger.TryMarkConfirmed(LIntent.IntentSha256, LStaleToken, LStaleEpoch,
        'fake-receipt', 'stale-write', TTimeZone.Local.ToUniversalTime(Now), LErr),
        'stale_owner_token_fenced_out', LErr);

      // 3. Payload mismatch rejection
      LRes := LLedger.TryAcquireDispatch(MakeIntent('race-001'), MakeEvidence('pay-sha-TAMPERED'),
        30, TTimeZone.Local.ToUniversalTime(Now), LRec, LErr);
      Check(LRes = dlrPayloadMismatch, 'payload_mismatch_blocked', AcquireResultToStr(LRes));

      // 4. Decision #2 human_pending resolution matrix
      LIntent := MakeIntent('human-001');
      LNow := TTimeZone.Local.ToUniversalTime(Now);
      Check(LLedger.TryEnterHumanPending(LIntent, MakeEvidence('pay-h1'), '', 0, 'drift', LNow, LRecPending, LErr),
        'enter_human_pending_ok', LErr);
      LReceipt := Default(THumanTakeoverReceipt);
      Check(LLedger.ResolveHumanPending(LIntent.IntentSha256, htoBusinessStateSatisfiedButUnattributed,
        LReceipt, 'unattributed', IncSecond(LNow, 1), LCanResume, LErr) and (not LCanResume),
        'decision2_unattributed_halts', LErr);

      LIntent := MakeIntent('human-002');
      Check(LLedger.TryEnterHumanPending(LIntent, MakeEvidence('pay-h2'), '', 0, 'drift', LNow, LRecPending, LErr),
        'enter_human_pending_2_ok', LErr);
      Check((not LLedger.ResolveHumanPending(LIntent.IntentSha256, htoHumanOutcomeUnknown,
        LReceipt, 'unknown', IncSecond(LNow, 1), LCanResume, LErr) or (not LCanResume)) and (not LCanResume),
        'decision2_unknown_halts', LErr);

      LIntent := MakeIntent('human-003');
      Check(LLedger.TryEnterHumanPending(LIntent, MakeEvidence('pay-h3'), '', 0, 'drift', LNow, LRecPending, LErr),
        'enter_human_pending_3_ok', LErr);
      Check(LLedger.ResolveHumanPending(LIntent.IntentSha256, htoHumanCompletedVerified,
        LReceipt, 'incomplete', IncSecond(LNow, 1), LCanResume, LErr) and (not LCanResume),
        'decision2_verified_incomplete_receipt_halts', LErr);
      Check(LLedger.TryGetRecord(LIntent.IntentSha256, LRecPending) and (LRecPending.State = dlsHalted),
        'decision2_incomplete_receipt_state_halted');

      LIntent := MakeIntent('human-004');
      Check(LLedger.TryEnterHumanPending(LIntent, MakeEvidence('pay-h4'), '', 0, 'drift', LNow, LRecPending, LErr),
        'enter_human_pending_4_ok', LErr);
      LReceipt.SessionId := 1;
      LReceipt.ProcessPid := 4321;
      LReceipt.ProcessCreateTimeUtc := IncHour(LNow, -1);
      LReceipt.WindowHwnd := HWND($2222);
      LReceipt.TabOrPageId := 'tab-main';
      LReceipt.BusinessObjectId := 'order-7788';
      LReceipt.ReceiptSha256 := 'rcpt-sha-7788';
      Check(LLedger.ResolveHumanPending(LIntent.IntentSha256, htoHumanCompletedVerified,
        LReceipt, 'verified', IncSecond(LNow, 2), LCanResume, LErr) and LCanResume,
        'decision2_verified_complete_receipt_resumes', LErr);
    finally
      LLedger.Free;
    end;

    // 5. Laptop-safe emergency stop Ctrl+Alt+F12, high-bit $8000 only, tracked-modifier-only release
    LCfg := TEmergencyStopConfig.DefaultLaptopSafe;
    Check(SelfTestEmergencyStopConfig(LCfg, LErr), 'estop_default_laptop_safe_selftest', LErr);
    Check((LCfg.KeyVk = VK_F12) and (Length(LCfg.Modifiers) = 2), 'estop_default_is_ctrl_alt_f12');
    LLowBitOnly := IsEmergencyStopComboDown(LCfg,
      function(AVk: Integer): SmallInt begin Result := $0001; end);
    LHighBitDown := IsEmergencyStopComboDown(LCfg,
      function(AVk: Integer): SmallInt begin Result := SmallInt($8000); end);
    Check((not LLowBitOnly) and LHighBitDown, 'estop_checks_high_bit_8000_only');

    LGuard := TUnifiedCancellationGuard.Create(LCfg,
      function(AVk: Integer): SmallInt begin Result := SmallInt($8000); end);
    try
      Check(LGuard.IsCancelled(LReason, LIsEmerg) and LIsEmerg, 'estop_guard_triggers_emergency', LReason);
      LGuard.ModifierReleaser.MarkModifierDown(VK_CONTROL);
      LGuard.ModifierReleaser.MarkModifierDown(VK_MENU);
      LGuard.ModifierReleaser.MarkModifierUp(VK_MENU);
      LReleaseInputs := LGuard.ModifierReleaser.BuildReleaseInputs;
      Check((Length(LReleaseInputs) = 1) and (LReleaseInputs[0].ki.wVk = VK_CONTROL),
        'tracked_modifier_releaser_only_pressed');
    finally
      LGuard.Free;
    end;
  finally
    if TDirectory.Exists(LDir) then
    try
      TDirectory.Delete(LDir, True);
    except
    end;
  end;
end;

begin
  GFailCount := 0;
  if (ParamCount >= 9) and SameText(ParamStr(1), '--worker') then
    RunWorkerMode
  else
  begin
    Writeln('CuWp1.DualCliConcurrencyProbe');
    RunMainSuite;
    Writeln(Format('SUMMARY fail=%d', [GFailCount]));
    if GFailCount > 0 then
      Halt(1);
  end;
end.
