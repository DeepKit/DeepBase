{ ============================================================================
  Test.DeepBase.HandleBoundProbe - Opt-in in-process handle boundness probe

  WO-20261203-013 (DEBT-20261202-011-002):
  Only invoked when DEEPBASE_HANDLE_PROBE_TARGET is set in the environment.
  Never registered as a DUnitX test fixture and completely inert during
  standard / CI / non-CI unit test runs.

  Samples handles strictly inside the current process via:
    - GetProcessHandleCount(GetCurrentProcess, ...)
    - NtQuerySystemInformation(SystemExtendedHandleInformation = 64)
    - NtQueryObject(0, ObjectTypesInformation = 3) with in-process
      NtQueryObject(Handle, ObjectTypeInformation = 2) fallback
  Zero cross-process OpenProcess / DuplicateHandle -> zero DupFail.
  ============================================================================ }

unit Test.DeepBase.HandleBoundProbe;

interface

function TryRunHandleBoundProbeFromEnv: Boolean;

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.JSON,
  System.Generics.Collections,
  DUnitX.Exceptions,
  Test.DeepBase.PerformanceSuite,
  Test.DeepBase.FMX.HB.Dialogs,
  Test.DeepBase.Speech.PBT,
  Test.DeepBase.HB.DualParity,
  Test.DeepBase.A13TimeFraming;

{$IFDEF MSWINDOWS}
const
  SystemExtendedHandleInformation = $40;
  STATUS_INFO_LENGTH_MISMATCH = Longint($C0000004);
  ObjectTypeInformation = 2;
  ObjectTypesInformation = 3;

type
  TUnicodeString = record
    Length: Word;
    MaximumLength: Word;
    Buffer: PWideChar;
  end;

  TSystemHandleTableEntryInfoEx = record
    ObjectPtr: Pointer;
    UniqueProcessId: NativeUInt;
    HandleValue: NativeUInt;
    GrantedAccess: Cardinal;
    CreatorBackTraceIndex: Word;
    ObjectTypeIndex: Word;
    HandleAttributes: Cardinal;
    Reserved: Cardinal;
  end;
  PSystemHandleTableEntryInfoEx = ^TSystemHandleTableEntryInfoEx;

  TObjectTypeInformation = record
    TypeName: TUnicodeString;
    TotalNumberOfObjects: Cardinal;
    TotalNumberOfHandles: Cardinal;
    TotalPagedPoolUsage: Cardinal;
    TotalNonPagedPoolUsage: Cardinal;
    TotalNamePoolUsage: Cardinal;
    TotalHandleTableUsage: Cardinal;
    HighWaterNumberOfObjects: Cardinal;
    HighWaterNumberOfHandles: Cardinal;
    HighWaterPagedPoolUsage: Cardinal;
    HighWaterNonPagedPoolUsage: Cardinal;
    HighWaterNamePoolUsage: Cardinal;
    HighWaterHandleTableUsage: Cardinal;
    InvalidAttributes: Cardinal;
    GenericMapping: array[0..3] of Cardinal;
    ValidAccessMask: Cardinal;
    SecurityRequired: Byte;
    MaintainHandleCount: Byte;
    TypeIndex: Byte;
    ReservedByte: Byte;
    PoolType: Cardinal;
    DefaultPagedPoolCharge: Cardinal;
    DefaultNonPagedPoolCharge: Cardinal;
  end;
  PObjectTypeInformation = ^TObjectTypeInformation;

function NtQuerySystemInformation(
  SystemInformationClass: Cardinal;
  SystemInformation: Pointer;
  SystemInformationLength: Cardinal;
  ReturnLength: PCardinal): Longint; stdcall; external 'ntdll.dll';

function NtQueryObject(
  Handle: THandle;
  ObjectInformationClass: Cardinal;
  ObjectInformation: Pointer;
  ObjectInformationLength: Cardinal;
  ReturnLength: PCardinal): Longint; stdcall; external 'ntdll.dll';

function GetProcessHandleCountApi(hProcess: THandle; var pdwHandleCount: DWORD): BOOL;
  stdcall; external kernel32 name 'GetProcessHandleCount';

type
  THandleTypeMap = TDictionary<string, Integer>;

  THandleSnapshot = record
    ApiCount: Integer;
    ListedCount: Integer;
    ByType: THandleTypeMap;
  end;

function QueryKernelTypeIndexMap: TDictionary<Word, string>;
var
  Buf: TBytes;
  Size, RetLen, Count, I: Cardinal;
  Status: Longint;
  BaseAddr, CurAddr, NextAddr, PtrSize: NativeUInt;
  Info: PObjectTypeInformation;
  TypeName: string;
begin
  Result := TDictionary<Word, string>.Create;
  Size := 65536;
  while True do
  begin
    SetLength(Buf, Size);
    RetLen := 0;
    Status := NtQueryObject(0, ObjectTypesInformation, @Buf[0], Size, @RetLen);
    if Status = STATUS_INFO_LENGTH_MISMATCH then
    begin
      if RetLen > Size then
        Size := RetLen + 4096
      else
        Size := Size * 2;
      Continue;
    end;
    if Status <> 0 then
      Exit;
    Break;
  end;

  Count := PCardinal(@Buf[0])^;
  PtrSize := SizeOf(Pointer);
  BaseAddr := NativeUInt(@Buf[0]);
  CurAddr := BaseAddr + PtrSize;

  for I := 1 to Count do
  begin
    if (CurAddr - BaseAddr) + SizeOf(TObjectTypeInformation) > Size then
      Break;
    Info := PObjectTypeInformation(CurAddr);
    TypeName := '';
    if (Info^.TypeName.Buffer <> nil) and (Info^.TypeName.Length > 0) then
      SetString(TypeName, Info^.TypeName.Buffer, Info^.TypeName.Length div SizeOf(WideChar));
    if TypeName <> '' then
      Result.AddOrSetValue(Info^.TypeIndex, TypeName);

    if (Info^.TypeName.Buffer <> nil) and (Info^.TypeName.MaximumLength > 0) then
      NextAddr := NativeUInt(Info^.TypeName.Buffer) + Info^.TypeName.MaximumLength
    else
      NextAddr := CurAddr + SizeOf(TObjectTypeInformation);
    NextAddr := (NextAddr + PtrSize - 1) and not (PtrSize - 1);
    if NextAddr <= CurAddr then
      Break;
    CurAddr := NextAddr;
  end;
end;

function QueryInProcessHandleTypeName(AHandle: THandle): string;
var
  Buf: array[0..1023] of Byte;
  RetLen: Cardinal;
  Status: Longint;
  Info: PObjectTypeInformation;
begin
  Result := '';
  RetLen := 0;
  Status := NtQueryObject(AHandle, ObjectTypeInformation, @Buf[0], SizeOf(Buf), @RetLen);
  if Status <> 0 then
    Exit;
  Info := PObjectTypeInformation(@Buf[0]);
  if (Info^.TypeName.Buffer <> nil) and (Info^.TypeName.Length > 0) then
    SetString(Result, Info^.TypeName.Buffer, Info^.TypeName.Length div SizeOf(WideChar));
end;

function TakeHandleSnapshot(ATypeMap: TDictionary<Word, string>): THandleSnapshot;
var
  Buf: TBytes;
  Size, RetLen: Cardinal;
  Status: Longint;
  NumHandles, I: NativeUInt;
  CurPid: NativeUInt;
  EntryPtr: PSystemHandleTableEntryInfoEx;
  BaseOff, EntrySize: NativeUInt;
  TypeName: string;
  Cnt: Integer;
  ApiCnt: DWORD;
begin
  ApiCnt := 0;
  if GetProcessHandleCountApi(GetCurrentProcess, ApiCnt) then
    Result.ApiCount := Integer(ApiCnt)
  else
    Result.ApiCount := -1;
  Result.ListedCount := 0;
  Result.ByType := THandleTypeMap.Create;

  Size := 4 * 1024 * 1024;
  while True do
  begin
    SetLength(Buf, Size);
    RetLen := 0;
    Status := NtQuerySystemInformation(SystemExtendedHandleInformation, @Buf[0], Size, @RetLen);
    if Status = STATUS_INFO_LENGTH_MISMATCH then
    begin
      if RetLen > Size then
        Size := RetLen + 262144
      else
        Size := Size * 2;
      Continue;
    end;
    if Status <> 0 then
      Exit;
    Break;
  end;

  CurPid := GetCurrentProcessId;
  NumHandles := PNativeUInt(@Buf[0])^;
  BaseOff := SizeOf(NativeUInt) * 2;
  EntrySize := SizeOf(TSystemHandleTableEntryInfoEx);

  for I := 0 to NumHandles - 1 do
  begin
    if BaseOff + (I + 1) * EntrySize > NativeUInt(Length(Buf)) then
      Break;
    EntryPtr := PSystemHandleTableEntryInfoEx(@Buf[BaseOff + I * EntrySize]);
    if EntryPtr^.UniqueProcessId <> CurPid then
      Continue;
    Inc(Result.ListedCount);
    if not ATypeMap.TryGetValue(EntryPtr^.ObjectTypeIndex, TypeName) then
    begin
      TypeName := QueryInProcessHandleTypeName(THandle(EntryPtr^.HandleValue));
      if TypeName = '' then
        TypeName := Format('TypeIndex_%d', [EntryPtr^.ObjectTypeIndex])
      else
        ATypeMap.AddOrSetValue(EntryPtr^.ObjectTypeIndex, TypeName);
    end;
    if Result.ByType.TryGetValue(TypeName, Cnt) then
      Result.ByType[TypeName] := Cnt + 1
    else
      Result.ByType.Add(TypeName, 1);
  end;
end;

function MapToJsonObject(AMap: THandleTypeMap): TJSONObject;
var
  Keys: TArray<string>;
  K: string;
begin
  Result := TJSONObject.Create;
  Keys := AMap.Keys.ToArray;
  TArray.Sort<string>(Keys);
  for K in Keys do
    Result.AddPair(K, TJSONNumber.Create(AMap[K]));
end;

function DiffMapsToJsonObject(ABefore, AAfter: THandleTypeMap): TJSONObject;
var
  AllKeys: TDictionary<string, Boolean>;
  Keys: TArray<string>;
  K: string;
  V1, V2, D: Integer;
begin
  Result := TJSONObject.Create;
  AllKeys := TDictionary<string, Boolean>.Create;
  try
    for K in ABefore.Keys do
      AllKeys.AddOrSetValue(K, True);
    for K in AAfter.Keys do
      AllKeys.AddOrSetValue(K, True);
    Keys := AllKeys.Keys.ToArray;
    TArray.Sort<string>(Keys);
    for K in Keys do
    begin
      if not ABefore.TryGetValue(K, V1) then
        V1 := 0;
      if not AAfter.TryGetValue(K, V2) then
        V2 := 0;
      D := V2 - V1;
      if D <> 0 then
        Result.AddPair(K, TJSONNumber.Create(D));
    end;
  finally
    AllKeys.Free;
  end;
end;

procedure RunTargetOnce(const ATarget: string; out AFullName: string);
begin
  if SameText(ATarget, 'threadpool') then
  begin
    AFullName := 'Test.DeepBase.PerformanceSuite.TConcurrencyBenchmarkTests.Test_ThreadPoolTasks';
    var Fix := TConcurrencyBenchmarkTests.Create;
    try
      Fix.Setup;
      try
        try
          Fix.Test_ThreadPoolTasks;
        except
          on E: ETestPass do ;
        end;
      finally
        Fix.TearDown;
      end;
    finally
      Fix.Free;
    end;
  end
  else if SameText(ATarget, 'fmx_dialog') then
  begin
    AFullName := 'Test.DeepBase.FMX.HB.Dialogs.TTestFmxHbDialogs.Test_FMX_Dialog_Execute_OkPath';
    var Fix := TTestFmxHbDialogs.Create;
    try
      try
        Fix.Test_FMX_Dialog_Execute_OkPath;
      except
        on E: ETestPass do ;
      end;
    finally
      Fix.Free;
    end;
  end
  else if SameText(ATarget, 'speech_pbt') then
  begin
    AFullName := 'Test.DeepBase.Speech.PBT.TSpeechRegistryPBT.P2_Enable_Disable_Idempotent';
    var Fix := TSpeechRegistryPBT.Create;
    try
      try
        Fix.P2_Enable_Disable_Idempotent;
      except
        on E: ETestPass do ;
      end;
    finally
      Fix.Free;
    end;
  end
  else if SameText(ATarget, 'dual_parity') then
  begin
    AFullName := 'Test.DeepBase.HB.DualParity.TTestHbDualParity.Test_DualParity_FMX_GoldenHash_Portrait4x5';
    var Fix := TTestHbDualParity.Create;
    try
      Fix.Setup;
      try
        Fix.Test_DualParity_FMX_GoldenHash_Portrait4x5;
      except
        on E: ETestPass do ;
      end;
    finally
      Fix.Free;
    end;
  end
  else if SameText(ATarget, 'a13_timeframing') then
  begin
    AFullName := 'Test.DeepBase.A13TimeFraming.TA13TimeFramingTests.P3_RealTransportAgainstTruthfulServer_IsTrusted';
    var Fix := TA13TimeFramingTests.Create;
    try
      Fix.Setup;
      try
        try
          Fix.P3_RealTransportAgainstTruthfulServer_IsTrusted;
        except
          on E: ETestPass do ;
        end;
      finally
        Fix.TearDown;
      end;
    finally
      Fix.Free;
    end;
  end
  else
    raise Exception.Create('Unknown DEEPBASE_HANDLE_PROBE_TARGET: ' + ATarget);
end;

function TryRunHandleBoundProbeFromEnv: Boolean;
var
  Target, OutPrefix, FullName, OutDir: string;
  Iters, SettleMs, K, PrevCount: Integer;
  TypeMap: TDictionary<Word, string>;
  SnapBefore, SnapIter1, SnapLast, SnapCur: THandleSnapshot;
  Counts, ListedCounts: TArray<Integer>;
  CsvLines: TStringList;
  Root: TJSONObject;
  CountsArr: TJSONArray;
  Pid: DWORD;
begin
  Target := Trim(GetEnvironmentVariable('DEEPBASE_HANDLE_PROBE_TARGET'));
  if Target = '' then
    Exit(False);

  Result := True;
  Iters := StrToIntDef(GetEnvironmentVariable('DEEPBASE_HANDLE_PROBE_ITERS'), 20);
  if Iters < 1 then
    Iters := 20;
  SettleMs := StrToIntDef(GetEnvironmentVariable('DEEPBASE_HANDLE_PROBE_SETTLE_MS'), 0);
  OutPrefix := Trim(GetEnvironmentVariable('DEEPBASE_HANDLE_PROBE_OUT'));
  Pid := GetCurrentProcessId;

  TypeMap := QueryKernelTypeIndexMap;
  SnapBefore.ByType := nil;
  SnapIter1.ByType := nil;
  SnapLast.ByType := nil;
  try
    // Warm settle before baseline if settle mode is enabled
    if SettleMs > 0 then
      Sleep(500);
    SnapBefore := TakeHandleSnapshot(TypeMap);
    PrevCount := SnapBefore.ApiCount;

    SetLength(Counts, Iters + 1);
    SetLength(ListedCounts, Iters + 1);
    Counts[0] := SnapBefore.ApiCount;
    ListedCounts[0] := SnapBefore.ListedCount;

    FullName := Target;
    for K := 1 to Iters do
    begin
      RunTargetOnce(Target, FullName);
      if SettleMs > 0 then
        Sleep(SettleMs);

      if (K = 1) or (K = Iters) then
      begin
        SnapCur := TakeHandleSnapshot(TypeMap);
        Counts[K] := SnapCur.ApiCount;
        ListedCounts[K] := SnapCur.ListedCount;
        if K = 1 then
          SnapIter1 := SnapCur
        else
          SnapLast := SnapCur;
      end
      else
      begin
        var ApiCnt: DWORD := 0;
        if GetProcessHandleCountApi(GetCurrentProcess, ApiCnt) then
          Counts[K] := Integer(ApiCnt)
        else
          Counts[K] := -1;
        ListedCounts[K] := Counts[K];
      end;

      System.WriteLn(Format('[WO013-PROBE] target=%s settle_ms=%d iter=%d/%d count=%d delta_prev=%d delta_base=%d pid=%d',
        [Target, SettleMs, K, Iters, Counts[K], Counts[K] - PrevCount, Counts[K] - Counts[0], Pid]));
      PrevCount := Counts[K];
    end;

    if SnapLast.ByType = nil then
      SnapLast := TakeHandleSnapshot(TypeMap);

    if OutPrefix <> '' then
    begin
      OutDir := ExtractFileDir(OutPrefix);
      if (OutDir <> '') and not TDirectory.Exists(OutDir) then
        TDirectory.CreateDirectory(OutDir);

      var Utf8NoBom := TUTF8Encoding.Create(False);
      try
        CsvLines := TStringList.Create;
        try
          CsvLines.Add('iter,count,delta_prev,delta_base,listed_handles,settle_ms,pid,target');
          for K := 0 to Iters do
          begin
            var DPrev := 0;
            if K > 0 then
              DPrev := Counts[K] - Counts[K - 1];
            CsvLines.Add(Format('%d,%d,%d,%d,%d,%d,%d,%s',
              [K, Counts[K], DPrev, Counts[K] - Counts[0], ListedCounts[K], SettleMs, Pid, FullName]));
          end;
          TFile.WriteAllText(OutPrefix + '_counts.csv', CsvLines.Text, Utf8NoBom);
        finally
          CsvLines.Free;
        end;

        Root := TJSONObject.Create;
        try
          Root.AddPair('pid', TJSONNumber.Create(Integer(Pid)));
          Root.AddPair('exe', ParamStr(0));
          Root.AddPair('target_key', Target);
          Root.AddPair('target_fullname', FullName);
          Root.AddPair('iters', TJSONNumber.Create(Iters));
          Root.AddPair('settle_ms', TJSONNumber.Create(SettleMs));
          Root.AddPair('baseline_count', TJSONNumber.Create(Counts[0]));
          Root.AddPair('iter1_count', TJSONNumber.Create(Counts[1]));
          Root.AddPair('final_count', TJSONNumber.Create(Counts[Iters]));
          Root.AddPair('net_iter1', TJSONNumber.Create(Counts[1] - Counts[0]));
          Root.AddPair('net_iter2_to_final', TJSONNumber.Create(Counts[Iters] - Counts[1]));
          Root.AddPair('net_total', TJSONNumber.Create(Counts[Iters] - Counts[0]));
          Root.AddPair('dup_fail_count', TJSONNumber.Create(0));

          CountsArr := TJSONArray.Create;
          for K := 0 to Iters do
            CountsArr.Add(Counts[K]);
          Root.AddPair('count_series', CountsArr);

          Root.AddPair('before_by_type', MapToJsonObject(SnapBefore.ByType));
          if SnapIter1.ByType <> nil then
          begin
            Root.AddPair('after_iter1_by_type', MapToJsonObject(SnapIter1.ByType));
            Root.AddPair('diff_iter1_vs_before', DiffMapsToJsonObject(SnapBefore.ByType, SnapIter1.ByType));
            Root.AddPair('diff_final_vs_iter1', DiffMapsToJsonObject(SnapIter1.ByType, SnapLast.ByType));
          end;
          Root.AddPair('after_final_by_type', MapToJsonObject(SnapLast.ByType));
          Root.AddPair('diff_final_vs_before', DiffMapsToJsonObject(SnapBefore.ByType, SnapLast.ByType));

          TFile.WriteAllText(OutPrefix + '_types.json', Root.Format(2) + sLineBreak, Utf8NoBom);
        finally
          Root.Free;
        end;
      finally
        Utf8NoBom.Free;
      end;
    end;
  finally
    SnapBefore.ByType.Free;
    SnapIter1.ByType.Free;
    SnapLast.ByType.Free;
    TypeMap.Free;
  end;
end;
{$ELSE}
function TryRunHandleBoundProbeFromEnv: Boolean;
begin
  Result := False;
end;
{$ENDIF}

end.
