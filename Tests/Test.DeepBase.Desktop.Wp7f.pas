unit Test.DeepBase.Desktop.Wp7f;

{ ============================================================================
  Test.DeepBase.Desktop.Wp7f - L1-WP7F R1 Blind-Review Remediation Regressions

  Covers all 9 P1 + 3 P2 findings from SPW H5 Blind Review R1:
    - P1-1: Mandatory FPostHook pre-dispatch & post-verify exception -> uncertain
    - P1-2: ABI 1.0 with explicit geometry_origin denied calibration eligibility
    - P1-3: ProfileSha256 binds verified profile.json bytes (not metadata tuple)
    - P1-4: ScanOcclusionAboveTarget fails closed on hidden/minimized/child/cloaked
    - P1-5: Key-input focus check fails closed (injected seam + real Win32 probe)
    - P1-6: clmShift12h 12h cap & non-zero expiry enforced on save and load
    - P1-7: Empty expected_rect_rel rejected before locator in calibration/ABI 1.1
    - P1-8: CalibrationBar honors OnOperationBegin=False and aborts probe
    - P2-1: QueryTombstoneMaxRev frees TFDConnection on missing revocations table
    - P2-2/P2-3: Hyper-V Session-1 real SetCursorPos/GetCursorPos/WindowFromPoint,
      strict osoClearAboveTarget, and real Session-1 occlusion benchmark (N=20)
  ============================================================================ }

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.IOUtils,
  System.JSON,
  System.Zip,
  System.DateUtils,
  System.Diagnostics,
  System.Generics.Collections,
  System.Rtti,
  Winapi.Windows,
  Winapi.DwmApi,
  Vcl.Forms,
  Vcl.StdCtrls,
  Vcl.ExtCtrls,
  Vcl.Graphics,
  FireDAC.Comp.Client,
  FireDAC.Stan.Def,
  FireDAC.Stan.Param,
  FireDAC.Phys.SQLite,
  FireDAC.Phys.SQLiteDef,
  DeepBase.EHAI.Types,
  DeepBase.ICS.Contracts,
  DeepBase.Crypto.Hash,
  DeepBase.Crypto.RSA,
  DeepBase.Crypto.JCS,
  DeepBase.Manifest.Verifier,
  DeepBase.ClipboardGuard,
  DeepBase.Platform.Win32.Ime,
  DeepBase.Platform.Win32.Focus,
  DeepBase.Platform.Win32.Input,
  DeepBase.Platform.Win32.WindowFinder,
  DeepBase.Desktop.Perception.ColorMatch,
  DeepBase.Desktop.Actor.Types,
  DeepBase.Desktop.Actor.ProfileStore,
  DeepBase.Desktop.Actor.Calibration,
  DeepBase.Desktop.Actor.Locators,
  DeepBase.Desktop.Actor.InputWin32,
  DeepBase.Desktop.Actor.Engine,
  DeepBase.VCL.HB.CalibrationBar,
  Da001.TestKit;

type
  [TestFixture]
  TTestDesktopWp7f = class
  public
    [Test]
    procedure Test_Wp7f_P1_PostVerifyMandatoryAndExceptionUncertain;
    [Test]
    procedure Test_Wp7f_P1_Abi10ExplicitOriginAndProfileSha256;
    [Test]
    procedure Test_Wp7f_P1_LeaseExpiryCapKeyFocusAndEmptyRoi;
    [Test]
    procedure Test_Wp7f_Session1_RealCursorOcclusionBarRejectAndBench;
  end;

implementation

type
  TWp7fFakeInputSink = class(TInterfacedObject, IWin32InputSink)
  public
    Bounds: TRect;
    TotalDispatchCount: Integer;
    MouseDownCount: Integer;
    KeyDispatchCount: Integer;
    FailMouseUp: Boolean;
    function GetVirtualDesktopBounds: TRect;
    function DispatchInputs(const AInputs: TArray<TInput>;
      out ASentCount: Cardinal; out ALastError: Cardinal): Boolean;
  end;

  TWp7fFakeFocusBackend = class(TInterfacedObject, IWin32FocusBackend)
  public
    State: TWin32FocusState;
    function ProbeWindow(ATargetHwnd: HWND): TWin32FocusState;
    function RequestForeground(ATargetHwnd: HWND; out AError: string): Boolean;
  end;

  TWp7fDropFocusImeGuard = class(TInterfacedObject, IWin32ImeGuard)
  public
    OnSuspend: TProc;
    function ProbeSnapshot(ATargetHwnd: HWND): TWin32ImeSnapshot;
    function IsComposing(ATargetHwnd: HWND): Boolean;
    function TrySuspendForDirectInput(ATargetHwnd: HWND; AAbortIfComposing: Boolean;
      out ASnapshot: TWin32ImeSnapshot; out AError: string): Boolean;
    procedure Restore(const ASnapshot: TWin32ImeSnapshot);
  end;

  TWp7fValidClipboardGuard = class(TInterfacedObject, IClipboardGuard)
  public
    SetCalls: Integer;
    RestoreCalls: Integer;
    procedure Save;
    procedure SetContent(const Text: string);
    procedure SetContentBytes(const Fmt: Integer; const Data: TBytes);
    procedure DoPaste;
    procedure Restore;
    function GetOriginalContent: string;
    function IsSaved: Boolean;
  end;

  TWp7fOkWebDomExecutor = class(TInterfacedObject, IWebDomExecutor)
  public
    DispatchCalls: Integer;
    OnBeforeDispatch: TProc;
    function ExecuteScript(const AScript: string;
      const AArgs: TArray<TValue>): TValue;
    function ExecuteDispatch(const APayloadJson: string): Boolean;
  end;

  TWp7fDenyOpCalController = class(TInterfacedObject, IHbCalibrationController)
  public
    ProbeCount, OpBeginCount, OpEndCount: Integer;
    DenyOpBegin: Boolean;
    OnBeginHook: TFunc<string, Boolean>; OnEndHook: TProc<string>;
    function GetSnapshot: THbCalibrationSnapshotVm;
    function OnWindowBound(const AIdentity: TWindowTripleIdentity): Boolean;
    function OnProbeHoverRequested(const AControlKey: string; out AVerdictText: string): Boolean;
    function OnOffsetChanged(const AControlKey: string; ADx, ADy: Integer; out AErr: string): Boolean;
    function OnOperationBegin(const AOperationId: string): Boolean;
    procedure OnOperationEnd(const AOperationId: string);
  end;
  TWp7fShiftHoverDevice = class(TInterfacedObject, IDesktopInputDevice, IDesktopInputTargetBindable)
  public
    HoverCalls: Integer; OnBind: TProc;
    constructor Create(const AOnBind: TProc);
    procedure BindTargetWindow(ATargetHwnd: HWND);
    function MoveAndLeftClick(const AScreenPt: TPoint; AHoverSettleMs: Cardinal; const AAbortCheck: TFunc<Boolean>): TGuiGateVerdict;
    function HoverMove(const AScreenPt: TPoint): TGuiGateVerdict;
    function SendUnicodeText(const AText: string): TGuiGateVerdict;
    function PasteWithGuard(const AText: string; const AGuard: IClipboardGuard; ARestoreDelayMs: Cardinal = 200): TGuiGateVerdict;
    function SendShortcut(const AVkModifiers: TArray<Word>; AKey: Word): TGuiGateVerdict;
  end;

  TWp7fWtsSessionInfoW = record
    SessionId: DWORD;
    pWinStationName: PWideChar;
    State: DWORD;
  end;
  PTWp7fWtsSessionInfoW = ^TWp7fWtsSessionInfoW;

function Wp7fWtsEnumSessions(hServer: THandle; Reserved, Version: DWORD;
  var ppSessionInfo: Pointer; var pCount: DWORD): BOOL; stdcall;
  external 'wtsapi32.dll' name 'WTSEnumerateSessionsW';
function Wp7fWtsFreeMem(pMemory: Pointer): BOOL; stdcall;
  external 'wtsapi32.dll' name 'WTSFreeMemory';
function Wp7fWtsQuerySessionInfo(hServer: THandle; SessionId, InfoClass: DWORD;
  var ppBuffer: PWideChar; var pBytesReturned: DWORD): BOOL; stdcall;
  external 'wtsapi32.dll' name 'WTSQuerySessionInformationW';
function Wp7fCryptBinaryToStr(pbBinary: PByte; cbBinary, dwFlags: DWORD;
  pszString: PWideChar; var pcchString: DWORD): BOOL; stdcall;
  external 'crypt32.dll' name 'CryptBinaryToStringW';

function TWp7fFakeInputSink.GetVirtualDesktopBounds: TRect;
begin
  Result := Bounds;
end;

function TWp7fFakeInputSink.DispatchInputs(const AInputs: TArray<TInput>;
  out ASentCount: Cardinal; out ALastError: Cardinal): Boolean;
var
  I: Integer;
begin
  ASentCount := 0;
  ALastError := 0;
  Result := True;
  for I := 0 to High(AInputs) do
  begin
    Inc(TotalDispatchCount);
    if AInputs[I].Itype = INPUT_KEYBOARD then
      Inc(KeyDispatchCount);
    if (AInputs[I].Itype = INPUT_MOUSE) and
       ((AInputs[I].mi.dwFlags and MOUSEEVENTF_LEFTDOWN) <> 0) then
      Inc(MouseDownCount);
    if (AInputs[I].Itype = INPUT_MOUSE) and
       ((AInputs[I].mi.dwFlags and MOUSEEVENTF_LEFTUP) <> 0) and FailMouseUp then
    begin
      ALastError := 5;
      Result := False;
      Break;
    end;
  end;
  if Result then
    ASentCount := Cardinal(Length(AInputs));
end;

function TWp7fFakeFocusBackend.ProbeWindow(ATargetHwnd: HWND): TWin32FocusState;
begin
  Result := State;
  Result.TargetHwnd := ATargetHwnd;
end;

function TWp7fFakeFocusBackend.RequestForeground(ATargetHwnd: HWND;
  out AError: string): Boolean;
begin
  AError := '';
  Result := True;
end;

function TWp7fDropFocusImeGuard.ProbeSnapshot(ATargetHwnd: HWND): TWin32ImeSnapshot;
begin
  Result := Default(TWin32ImeSnapshot);
  Result.TargetHwnd := ATargetHwnd;
end;

function TWp7fDropFocusImeGuard.IsComposing(ATargetHwnd: HWND): Boolean;
begin
  Result := False;
end;

function TWp7fDropFocusImeGuard.TrySuspendForDirectInput(ATargetHwnd: HWND;
  AAbortIfComposing: Boolean; out ASnapshot: TWin32ImeSnapshot;
  out AError: string): Boolean;
begin
  AError := '';
  ASnapshot := Default(TWin32ImeSnapshot);
  ASnapshot.TargetHwnd := ATargetHwnd;
  ASnapshot.Captured := True;
  if Assigned(OnSuspend) then
    OnSuspend();
  Result := True;
end;

procedure TWp7fDropFocusImeGuard.Restore(const ASnapshot: TWin32ImeSnapshot);
begin
end;

procedure TWp7fValidClipboardGuard.Save;
begin
end;

procedure TWp7fValidClipboardGuard.SetContent(const Text: string); begin Inc(SetCalls); end;
procedure TWp7fValidClipboardGuard.SetContentBytes(const Fmt: Integer; const Data: TBytes); begin end;
procedure TWp7fValidClipboardGuard.DoPaste; begin end;
procedure TWp7fValidClipboardGuard.Restore; begin Inc(RestoreCalls); end;
function TWp7fValidClipboardGuard.GetOriginalContent: string; begin Result := 'orig'; end;
function TWp7fValidClipboardGuard.IsSaved: Boolean; begin Result := True; end;
function TWp7fOkWebDomExecutor.ExecuteScript(const AScript: string; const AArgs: TArray<TValue>): TValue; begin Result := TValue.Empty; end;
function TWp7fOkWebDomExecutor.ExecuteDispatch(const APayloadJson: string): Boolean; begin if Assigned(OnBeforeDispatch) then OnBeforeDispatch(); Inc(DispatchCalls); Result := True; end;
function TWp7fDenyOpCalController.GetSnapshot: THbCalibrationSnapshotVm;
begin
  Result := Default(THbCalibrationSnapshotVm); Result.SessionActive := True; Result.ProfileKey := 'prof.wp7f';
  SetLength(Result.Items, 1); Result.Items[0].ControlKey := 'btn-1'; Result.Items[0].RiskText := 'write';
  Result.Items[0].LocatorText := 'uia'; Result.Items[0].EligibleForCalibration := True;
end;
function TWp7fDenyOpCalController.OnWindowBound(const AIdentity: TWindowTripleIdentity): Boolean; begin Result := True; end;
function TWp7fDenyOpCalController.OnProbeHoverRequested(const AControlKey: string; out AVerdictText: string): Boolean; begin Inc(ProbeCount); AVerdictText := 'gvOk'; Result := True; end;
function TWp7fDenyOpCalController.OnOffsetChanged(const AControlKey: string; ADx, ADy: Integer; out AErr: string): Boolean; begin AErr := ''; Result := True; end;
function TWp7fDenyOpCalController.OnOperationBegin(const AOperationId: string): Boolean; begin Inc(OpBeginCount); if Assigned(OnBeginHook) then Result := OnBeginHook(AOperationId) else Result := not DenyOpBegin; end;
procedure TWp7fDenyOpCalController.OnOperationEnd(const AOperationId: string); begin Inc(OpEndCount); if Assigned(OnEndHook) then OnEndHook(AOperationId); end;
constructor TWp7fShiftHoverDevice.Create(const AOnBind: TProc); begin inherited Create; OnBind := AOnBind; end;
procedure TWp7fShiftHoverDevice.BindTargetWindow(ATargetHwnd: HWND); begin if Assigned(OnBind) then OnBind(); end;
function TWp7fShiftHoverDevice.MoveAndLeftClick(const AScreenPt: TPoint; AHoverSettleMs: Cardinal; const AAbortCheck: TFunc<Boolean>): TGuiGateVerdict; begin Result := gvOk; end;
function TWp7fShiftHoverDevice.HoverMove(const AScreenPt: TPoint): TGuiGateVerdict; begin Inc(HoverCalls); Result := gvOk; end;
function TWp7fShiftHoverDevice.SendUnicodeText(const AText: string): TGuiGateVerdict; begin Result := gvOk; end;
function TWp7fShiftHoverDevice.PasteWithGuard(const AText: string; const AGuard: IClipboardGuard; ARestoreDelayMs: Cardinal): TGuiGateVerdict; begin Result := gvOk; end;
function TWp7fShiftHoverDevice.SendShortcut(const AVkModifiers: TArray<Word>; AKey: Word): TGuiGateVerdict; begin Result := gvOk; end;

function MakeWp7fControl(const AKey, ARisk, ALocatorKind: string;
  AIncludeRect: Boolean; AX, AY, AW, AH: Integer;
  const ACommitMode: string = 'human_confirm'): string;
var
  LObj, LRect: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('control_key', AKey);
    LObj.AddPair('risk_level', ARisk);
    LObj.AddPair('locator_kind', ALocatorKind);
    LObj.AddPair('commit_guard_mode', ACommitMode);
    LObj.AddPair('layout_tolerance_px', TJSONNumber.Create(4));
    LObj.AddPair('hover_settle_ms', TJSONNumber.Create(0));
    if AIncludeRect then
    begin
      LRect := TJSONObject.Create;
      LRect.AddPair('x', TJSONNumber.Create(AX));
      LRect.AddPair('y', TJSONNumber.Create(AY));
      LRect.AddPair('w', TJSONNumber.Create(AW));
      LRect.AddPair('h', TJSONNumber.Create(AH));
      LObj.AddPair('expected_rect_rel', LRect);
    end;
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

function MakeWp7fProfileJson(const AProfileKey: string; AGeneration: Int64;
  const AControlsArrayJson: string; AAbiMinor: Integer;
  const AOrigin: string): string;
var
  LObj, LAbi: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.AddPair('profile_key', AProfileKey);
    LObj.AddPair('app_id', 'wp7f-app');
    LObj.AddPair('version', '1.0');
    LObj.AddPair('generation', TJSONNumber.Create(AGeneration));
    LObj.AddPair('locator_strategy', 'uia');
    LObj.AddPair('process_exe_name', 'wp7f-host.exe');
    LObj.AddPair('window_class', 'Wp7fHostWnd');
    LObj.AddPair('dpi_scale_pct', TJSONNumber.Create(100));
    LObj.AddPair('expected_w', TJSONNumber.Create(800));
    LObj.AddPair('expected_h', TJSONNumber.Create(600));
    LObj.AddPair('os_major', TJSONNumber.Create(10));
    LObj.AddPair('trust_tier', 'prod');
    LObj.AddPair('promotion_stage', 'prod');
    LObj.AddPair('calibrator_id', 'wp7f-cal');
    LObj.AddPair('approver_id', 'wp7f-app');
    if AOrigin <> '' then
      LObj.AddPair('geometry_origin', AOrigin);
    LAbi := TJSONObject.Create;
    LAbi.AddPair('major', TJSONNumber.Create(1));
    LAbi.AddPair('minor', TJSONNumber.Create(AAbiMinor));
    LObj.AddPair('abi', LAbi);
    LObj.AddPair('controls', TJSONObject.ParseJSONValue(AControlsArrayJson));
    Result := LObj.ToJSON;
  finally
    LObj.Free;
  end;
end;

function BuildWp7fPack(const AProfileJson: string; AGeneration: Int64;
  AAbiMinor: Integer): TBytes;
var
  LManifest, LSigning, LFile, LAbi: TJSONObject;
  LFiles: TJSONArray;
  LSigner: TRSASigner;
  LSignature, LCanon: string;
  LZip: TZipFile;
  LMs, LTmp: TMemoryStream;
  LProfileBytes, LManifestBytes: TBytes;
  LPair: TJSONPair;
begin
  LProfileBytes := FakeText(AProfileJson);
  LManifest := TJSONObject.Create;
  try
    LManifest.AddPair('signing_key_id', Da001TestKeyId);
    LManifest.AddPair('algorithm', CManifestAlgorithmRsaSha256);
    LManifest.AddPair('generation', TJSONNumber.Create(AGeneration));
    LManifest.AddPair('issued_at',
      DateToISO8601(IncMinute(TTimeZone.Local.ToUniversalTime(Now), -2), True));
    LManifest.AddPair('expires_at',
      DateToISO8601(IncDay(TTimeZone.Local.ToUniversalTime(Now), 365), True));
    LAbi := TJSONObject.Create;
    LAbi.AddPair('major', TJSONNumber.Create(1));
    LAbi.AddPair('minor', TJSONNumber.Create(AAbiMinor));
    LManifest.AddPair('abi', LAbi);
    LFiles := TJSONArray.Create;
    LFile := TJSONObject.Create;
    LFile.AddPair('path', 'profile.json');
    LFile.AddPair('sha256', Sha256HexOf(LProfileBytes));
    LFiles.AddElement(LFile);
    LManifest.AddPair('files', LFiles);
    LSigning := TJSONObject.Create;
    try
      for LPair in LManifest do
        if not SameText(LPair.JsonString.Value, 'signature') then
          LSigning.AddPair(LPair.Clone as TJSONPair);
      LCanon := TJsonCanonicalizer.Canonicalize(LSigning);
    finally
      LSigning.Free;
    end;
    LSigner := TRSASigner.Create;
    try
      if not LSigner.LoadPrivateKeyPEM(TEST_PRIVATE_PEM) then
        raise Exception.Create('wp7f signer load failed');
      LSignature := LSigner.Sign(LCanon);
    finally
      LSigner.Free;
    end;
    LManifest.AddPair('signature', LSignature);
    LManifestBytes := FakeText(LManifest.ToJSON);
  finally
    LManifest.Free;
  end;
  LMs := TMemoryStream.Create;
  try
    LZip := TZipFile.Create;
    try
      LZip.Open(LMs, zmWrite);
      LTmp := TMemoryStream.Create;
      try
        LTmp.WriteBuffer(LProfileBytes, Length(LProfileBytes));
        LTmp.Position := 0;
        LZip.Add(LTmp, 'profile.json');
      finally
        LTmp.Free;
      end;
      LTmp := TMemoryStream.Create;
      try
        LTmp.WriteBuffer(LManifestBytes, Length(LManifestBytes));
        LTmp.Position := 0;
        LZip.Add(LTmp, 'manifest.json');
      finally
        LTmp.Free;
      end;
      LZip.Close;
    finally
      LZip.Free;
    end;
    LMs.Position := 0;
    SetLength(Result, LMs.Size);
    LMs.ReadBuffer(Result, LMs.Size);
  finally
    LMs.Free;
  end;
end;

function MakeEnvAt(AW, AH, ADpi: Integer): TGuiEnvFingerprint;
begin
  Result := Default(TGuiEnvFingerprint);
  Result.WindowHandle := HWND(1001);
  Result.FrameRootHwnd := HWND(1001);
  Result.ForegroundHwnd := HWND(1001);
  Result.WindowRect := Rect(0, 0, AW, AH);
  Result.OuterWindowRectPx := Rect(0, 0, AW, AH);
  Result.ClientScreenRectPx := Rect(0, 0, AW, AH);
  Result.VisibleFrameRectPx := Rect(0, 0, AW, AH);
  Result.ProcessExeName := 'wp7f-host.exe';
  Result.WindowClass := 'Wp7fHostWnd';
  Result.Title := 'Wp7f';
  Result.DpiScalePct := ADpi;
  Result.ScreenScopeKey := 'mon-edid-1';
  Result.MonitorDpiPct := ADpi;
end;

function MakeReq(const AId, AProf, ACtrl: string): TGuiActionRequest;
begin
  Result := Default(TGuiActionRequest);
  Result.ActionId := AId;
  Result.ProfileKey := AProf;
  Result.ControlKey := ACtrl;
end;

function UtcIso(AUtc: TDateTime): string;
var
  LFmt: TFormatSettings;
begin
  LFmt := TFormatSettings.Create;
  LFmt.DateSeparator := '-';
  LFmt.TimeSeparator := ':';
  LFmt.ShortDateFormat := 'yyyy-mm-dd';
  LFmt.ShortTimeFormat := 'hh:nn:ss';
  Result := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', AUtc, LFmt) + 'Z';
end;

function PercentileMs(const ASamples: TArray<Double>; APct: Double): Double;
var
  LCopy: TArray<Double>;
  LIdx: Integer;
begin
  if Length(ASamples) = 0 then
    Result := 0.0
  else
  begin
    LCopy := Copy(ASamples);
    TArray.Sort<Double>(LCopy);
    LIdx := Round((Length(LCopy) - 1) * APct);
    if LIdx < 0 then LIdx := 0;
    if LIdx > High(LCopy) then LIdx := High(LCopy);
    Result := LCopy[LIdx];
  end;
end;

function CurrentProcessSessionId: DWORD;
begin
  Result := 0;
  ProcessIdToSessionId(GetCurrentProcessId, Result);
end;

function FindInteractiveSessionId: Integer;
var
  LCount, LI: DWORD;
  LPtr: Pointer;
  LInfo: TWp7fWtsSessionInfoW;
begin
  Result := -1;
  LCount := 0;
  LPtr := nil;
  if Wp7fWtsEnumSessions(0, 0, 1, LPtr, LCount) and (LCount > 0) then
  begin
    for LI := 0 to LCount - 1 do
    begin
      LInfo := PTWp7fWtsSessionInfoW(NativeUInt(LPtr) +
        NativeUInt(LI) * NativeUInt(SizeOf(TWp7fWtsSessionInfoW)))^;
      if (LInfo.State = 0) and (LInfo.SessionId <> 0) then
        Result := Integer(LInfo.SessionId);
    end;
    Wp7fWtsFreeMem(LPtr);
  end;
end;

function GetSessionUserName(ASessionId: DWORD): string;
var
  LBuf: PWideChar;
  LBytes: DWORD;
begin
  Result := '';
  LBuf := nil;
  LBytes := 0;
  if Wp7fWtsQuerySessionInfo(0, ASessionId, 5, LBuf, LBytes) then
  begin
    Result := string(LBuf);
    Wp7fWtsFreeMem(LBuf);
  end;
end;

function EncodeUtf16Base64(const AStr: string): string;
var
  LBytes: TBytes;
  LLen: DWORD;
  LBuf: PWideChar;
begin
  LBytes := TEncoding.Unicode.GetBytes(AStr);
  LLen := 0;
  Wp7fCryptBinaryToStr(PByte(LBytes), DWORD(Length(LBytes)), 1, nil, LLen);
  GetMem(LBuf, (LLen + 1) * SizeOf(WideChar));
  try
    if Wp7fCryptBinaryToStr(PByte(LBytes), DWORD(Length(LBytes)), 1, LBuf, LLen) then
      Result := StringReplace(StringReplace(string(LBuf), #13, '', [rfReplaceAll]),
        #10, '', [rfReplaceAll])
    else
      Result := '';
  finally
    FreeMem(LBuf);
  end;
end;

function RunCmdAndWait(const ACmdLine, AWorkDir: string; ATimeoutMs: Cardinal): DWORD;
var
  LSi: TStartupInfoW;
  LPi: TProcessInformation;
  LCmd: string;
  LWait: DWORD;
begin
  Result := Cardinal(-1);
  FillChar(LSi, SizeOf(LSi), 0);
  LSi.cb := SizeOf(LSi);
  FillChar(LPi, SizeOf(LPi), 0);
  LCmd := ACmdLine;
  UniqueString(LCmd);
  if CreateProcessW(nil, PWideChar(LCmd), nil, nil, False, CREATE_NO_WINDOW,
    nil, PWideChar(AWorkDir), LSi, LPi) then
  begin
    LWait := WaitForSingleObject(LPi.hProcess, ATimeoutMs);
    if LWait = WAIT_OBJECT_0 then
      GetExitCodeProcess(LPi.hProcess, Result)
    else
      TerminateProcess(LPi.hProcess, 124);
    CloseHandle(LPi.hProcess);
    CloseHandle(LPi.hThread);
  end;
end;

procedure WriteRawStdOut(const AText: string);
var
  LH: THandle;
  LBytes: TBytes;
  LWritten: DWORD;
begin
  LH := GetStdHandle(STD_OUTPUT_HANDLE);
  if (LH <> 0) and (LH <> INVALID_HANDLE_VALUE) then
  begin
    LBytes := TEncoding.UTF8.GetBytes(AText + sLineBreak);
    if Length(LBytes) > 0 then
      Winapi.Windows.WriteFile(LH, LBytes[0], DWORD(Length(LBytes)), LWritten, nil);
  end;
end;

function RunInInteractiveSessionIfSession0(const AFullTestName: string): Boolean;
var
  LBinDir, LSelfExe, LChildWorkDir, LChildExe, LTag, LChildXml, LChildLog, LDoneFile, LChildPs1: string;
  LSess: Integer;
  LUser, LRegScript, LPsCmd, LDoneText, LXmlText, LLogText: string;
  LPsRc, LDChildCode: DWORD;
  LWatch: TStopwatch;
begin
  if CurrentProcessSessionId <> 0 then
  begin
    WriteRawStdOut('[WP7F-SESSION1] sessionId=' + IntToStr(CurrentProcessSessionId) + ' test=' + AFullTestName);
    Result := False;
  end
  else
  begin
    LBinDir := ExcludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
    LSelfExe := ParamStr(0);
    LTag := LowerCase(StringReplace(TGUID.NewGuid.ToString, '-', '', [rfReplaceAll]));
    LChildWorkDir := TPath.Combine(LBinDir, 'wp7f-s1-wd-' + LTag);
    TDirectory.CreateDirectory(LChildWorkDir);
    LChildExe := TPath.Combine(LChildWorkDir, ExtractFileName(LSelfExe));
    TFile.Copy(LSelfExe, LChildExe, True);
    if TFile.Exists(TPath.Combine(LBinDir, 'sqlite3.dll')) then
      TFile.Copy(TPath.Combine(LBinDir, 'sqlite3.dll'), TPath.Combine(LChildWorkDir, 'sqlite3.dll'), True);
    LChildXml := TPath.Combine(LChildWorkDir, 'result.xml');
    LChildLog := TPath.Combine(LChildWorkDir, 'run.log');
    LDoneFile := TPath.Combine(LChildWorkDir, 'run.done');
    LChildPs1 := TPath.Combine(LChildWorkDir, 'run.ps1');
    LSess := FindInteractiveSessionId;
    Assert.IsTrue(LSess > 0, 'active interactive Session 1 required from Session 0');
    LUser := GetSessionUserName(DWORD(LSess));
    Assert.IsTrue(LUser <> '', 'interactive session username empty for session ' + IntToStr(LSess));
    TFile.WriteAllText(LChildPs1,
      '& ''' + StringReplace(LChildExe, '''', '''''', [rfReplaceAll]) + ''' ' +
      '''--exitbehavior:Continue'' ''--xmlfile:' + LChildXml + ''' ''--run:' + AFullTestName + ''' ' +
      '*>&1 | Out-File -LiteralPath ''' + LChildLog + ''' -Encoding utf8' + sLineBreak +
      '$LASTEXITCODE | Set-Content -LiteralPath ''' + LDoneFile + ''' -Encoding ascii',
      TEncoding.UTF8);
    LRegScript :=
      '$ErrorActionPreference="Stop";' +
      '$act=New-ScheduledTaskAction -Execute "powershell.exe" -Argument ''-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' +
      LChildPs1 + '"'' -WorkingDirectory ''' + LChildWorkDir + ''';' +
      '$pr=New-ScheduledTaskPrincipal -UserId ''' + LUser + ''' -LogonType Interactive -RunLevel Highest;' +
      '$tr=New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(30);' +
      'Register-ScheduledTask -TaskName "Wp7fSession1Gate" -Action $act -Principal $pr -Trigger $tr -Force | Out-Null;' +
      'Start-ScheduledTask -TaskName "Wp7fSession1Gate";';
    LPsCmd := 'powershell.exe -NoProfile -ExecutionPolicy Bypass -EncodedCommand ' +
      EncodeUtf16Base64(LRegScript);
    try
      LPsRc := RunCmdAndWait(LPsCmd, LChildWorkDir, 60000);
      Assert.AreEqual(DWORD(0), LPsRc, 'scheduled task launch failed rc=' + IntToStr(LPsRc));
      LWatch := TStopwatch.StartNew;
      while (not TFile.Exists(LDoneFile)) and (LWatch.ElapsedMilliseconds < 90000) do
        Sleep(500);
      if TFile.Exists(LChildLog) then
      begin
        LLogText := TFile.ReadAllText(LChildLog, TEncoding.UTF8);
        WriteRawStdOut(LLogText);
      end;
      Assert.IsTrue(TFile.Exists(LDoneFile), 'session 1 child timed out waiting for ' + LDoneFile);
      LDoneText := Trim(TFile.ReadAllText(LDoneFile, TEncoding.ASCII));
      LDChildCode := DWORD(StrToIntDef(LDoneText, 99));
      Assert.IsTrue(TFile.Exists(LChildXml), 'session 1 child xml missing');
      LXmlText := TFile.ReadAllText(LChildXml, TEncoding.UTF8);
      Assert.AreEqual(DWORD(0), LDChildCode, 'session 1 child rc=' + LDoneText + ' log=' + LLogText);
      Assert.IsTrue(Pos('total="1"', LXmlText) > 0, 'session 1 xml total=1 expected');
      Assert.IsTrue(Pos('failures="0"', LXmlText) > 0, 'session 1 xml failures=0 expected');
      Assert.IsTrue(Pos('errors="0"', LXmlText) > 0, 'session 1 xml errors=0 expected');
    finally
      RunCmdAndWait('powershell.exe -NoProfile -Command "Unregister-ScheduledTask -TaskName ''Wp7fSession1Gate'' -Confirm:$false -ErrorAction SilentlyContinue"',
        LBinDir, 15000);
      if TDirectory.Exists(LChildWorkDir) then
      try TDirectory.Delete(LChildWorkDir, True); except end;
    end;
    Result := True;
  end;
end;

procedure TTestDesktopWp7f.Test_Wp7f_P1_PostVerifyMandatoryAndExceptionUncertain;
var
  LDir, LMsg, LCtrls: string;
  LStore: TGuiProfileStore;
  LDev: TFakeDevice;
  LLoc: TFakeLocator;
  LEngine: TGuiActionEngine;
  LEnvNow: TGuiEnvFingerprint;
  LRes: TGuiActionResult;
  LFrame: TIcsPreviewEnvFrame;
  LHuman: TEhaiInteractionAction;
  LConfirmCalls: Integer;
begin
  LStore := NewTestStore(LDir);
  try
    LCtrls := '[' +
      MakeWp7fControl('c-commit', 'commit', 'uia', True, 100, 100, 80, 30, 'human_confirm') + ',' +
      MakeWp7fControl('c-del', 'destructive', 'uia', True, 100, 150, 80, 30, 'human_confirm') +
      ']';
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(
      BuildWp7fPack(MakeWp7fProfileJson('prof.wp7f.pv', 1, LCtrls, 1, 'client_physical_px'), 1, 1), LMsg)), LMsg);
    LDev := TFakeDevice.Create;
    LLoc := TFakeLocator.Create(glkUia);
    LLoc.Point := Point(140, 115);
    LLoc.Rect := Rect(100, 100, 180, 130);
    LEngine := TGuiActionEngine.Create(LStore, LDev);
    LConfirmCalls := 0;
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.RegisterLocator(glkUia, LLoc);
      LEnvNow := MakeEnvAt(800, 600, 100);
      LEngine.SetEnvProvider(
        function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin
          AEnv := LEnvNow;
          AMsg := '';
          Result := gvOk;
        end);
      LEngine.SetConfirmCallback(
        function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin
          Inc(LConfirmCalls);
          Result := True;
        end);
      LEngine.SetDestructiveConfirmCallback(
        function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin
          Inc(LConfirmCalls);
          Result := True;
        end);

      // 1) FPostHook = nil -> fail closed BEFORE confirm callback, lock, or click
      LRes := LEngine.CommitClick(MakeReq('pv-c-nil', 'prof.wp7f.pv', 'c-commit'));
      Assert.AreEqual(Ord(gvHumanConfirmRequired), Ord(LRes.Verdict));
      Assert.AreEqual(Ord(gdsNotDispatched), Ord(LRes.DispatchState));
      Assert.AreEqual(0, LDev.ClickCount);
      Assert.AreEqual(0, LConfirmCalls);
      Assert.AreEqual('', LStore.GetCommitState('pv-c-nil'));

      LLoc.Point := Point(140, 165);
      LLoc.Rect := Rect(100, 150, 180, 180);
      Assert.IsTrue(LEngine.BuildPreviewFrame(MakeReq('pv-d-nil', 'prof.wp7f.pv', 'c-del'), LFrame, LRes), LRes.Message);
      LHuman := TEhaiInteractionAction.CreateCandidate(1, 'op', eipAuthorize, LFrame.ContextBinding, 0, esHuman)
        .WithTimestampUtc(TEhaiUtc.CaptureSystemUtcNow);
      LRes := LEngine.ExecuteDestructive(MakeReq('pv-d-nil', 'prof.wp7f.pv', 'c-del'), LHuman);
      Assert.AreEqual(Ord(gvHumanConfirmRequired), Ord(LRes.Verdict));
      Assert.AreEqual(Ord(gdsNotDispatched), Ord(LRes.DispatchState));
      Assert.AreEqual(0, LDev.ClickCount);
      Assert.AreEqual(0, LConfirmCalls);
      Assert.AreEqual('', LStore.GetCommitState('pv-d-nil'));

      // 2) FPostHook raises -> caught cleanly, marked uncertain
      LEngine.SetPostVerifyHook(
        function(const ABundle: TGuiProfileBundle; const AControl: TGuiControlSpec;
          const AEnv: TGuiEnvFingerprint; const APoint: TPoint; out AMessage: string): TGuiGateVerdict
        begin
          raise Exception.Create('simulated post-verify boom');
        end);
      LLoc.Point := Point(140, 115);
      LLoc.Rect := Rect(100, 100, 180, 130);
      LRes := LEngine.CommitClick(MakeReq('pv-c-exc', 'prof.wp7f.pv', 'c-commit'));
      Assert.AreEqual(Ord(gvCommitUncertain), Ord(LRes.Verdict));
      Assert.AreEqual(Ord(gdsPostVerifyFailedAfterDispatch), Ord(LRes.DispatchState));
      Assert.IsTrue(LRes.ClickDispatched);
      Assert.AreEqual('uncertain', LStore.GetCommitState('pv-c-exc'));

      LLoc.Point := Point(140, 165);
      LLoc.Rect := Rect(100, 150, 180, 180);
      Assert.IsTrue(LEngine.BuildPreviewFrame(MakeReq('pv-d-exc', 'prof.wp7f.pv', 'c-del'), LFrame, LRes), LRes.Message);
      LHuman := TEhaiInteractionAction.CreateCandidate(1, 'op', eipAuthorize, LFrame.ContextBinding, 0, esHuman)
        .WithTimestampUtc(TEhaiUtc.CaptureSystemUtcNow);
      LRes := LEngine.ExecuteDestructive(MakeReq('pv-d-exc', 'prof.wp7f.pv', 'c-del'), LHuman);
      Assert.AreEqual(Ord(gvCommitUncertain), Ord(LRes.Verdict));
      Assert.AreEqual(Ord(gdsPostVerifyFailedAfterDispatch), Ord(LRes.DispatchState));
      Assert.IsTrue(LRes.ClickDispatched);
      Assert.AreEqual('uncertain', LStore.GetCommitState('pv-d-exc'));

      // 3) FPostHook returns gvOk -> confirmed on both paths
      LEngine.SetPostVerifyHook(
        function(const ABundle: TGuiProfileBundle; const AControl: TGuiControlSpec;
          const AEnv: TGuiEnvFingerprint; const APoint: TPoint; out AMessage: string): TGuiGateVerdict
        begin
          AMessage := 'verified';
          Result := gvOk;
        end);
      LLoc.Point := Point(140, 115);
      LLoc.Rect := Rect(100, 100, 180, 130);
      LRes := LEngine.CommitClick(MakeReq('pv-c-ok', 'prof.wp7f.pv', 'c-commit'));
      Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message);
      Assert.AreEqual('confirmed', LStore.GetCommitState('pv-c-ok'));

      LLoc.Point := Point(140, 165);
      LLoc.Rect := Rect(100, 150, 180, 180);
      Assert.IsTrue(LEngine.BuildPreviewFrame(MakeReq('pv-d-ok', 'prof.wp7f.pv', 'c-del'), LFrame, LRes), LRes.Message);
      LHuman := TEhaiInteractionAction.CreateCandidate(1, 'op', eipAuthorize, LFrame.ContextBinding, 0, esHuman)
        .WithTimestampUtc(TEhaiUtc.CaptureSystemUtcNow);
      LRes := LEngine.ExecuteDestructive(MakeReq('pv-d-ok', 'prof.wp7f.pv', 'c-del'), LHuman);
      Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message);
      Assert.AreEqual('confirmed', LStore.GetCommitState('pv-d-ok'));

      // 4) R2-01: Clearing FPostHook inside confirm callback MUST fail closed before lock/dispatch
      var LClicksBefore: Integer := LDev.ClickCount;
      LEngine.SetConfirmCallback(
        function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin
          LEngine.SetPostVerifyHook(nil);
          Result := True;
        end);
      LLoc.Point := Point(140, 115);
      LLoc.Rect := Rect(100, 100, 180, 130);
      LRes := LEngine.CommitClick(MakeReq('pv-c-clear', 'prof.wp7f.pv', 'c-commit'));
      Assert.AreEqual(Ord(gvHumanConfirmRequired), Ord(LRes.Verdict));
      Assert.AreEqual(Ord(gdsNotDispatched), Ord(LRes.DispatchState));
      Assert.AreEqual(LClicksBefore, LDev.ClickCount);
      Assert.AreEqual('', LStore.GetCommitState('pv-c-clear'));

      LEngine.SetPostVerifyHook(
        function(const ABundle: TGuiProfileBundle; const AControl: TGuiControlSpec;
          const AEnv: TGuiEnvFingerprint; const APoint: TPoint; out AMessage: string): TGuiGateVerdict
        begin
          AMessage := 'verified';
          Result := gvOk;
        end);
      LEngine.SetDestructiveConfirmCallback(
        function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin
          LEngine.SetPostVerifyHook(nil);
          Result := True;
        end);
      LLoc.Point := Point(140, 165);
      LLoc.Rect := Rect(100, 150, 180, 180);
      Assert.IsTrue(LEngine.BuildPreviewFrame(MakeReq('pv-d-clear', 'prof.wp7f.pv', 'c-del'), LFrame, LRes), LRes.Message);
      LHuman := TEhaiInteractionAction.CreateCandidate(1, 'op', eipAuthorize, LFrame.ContextBinding, 0, esHuman)
        .WithTimestampUtc(TEhaiUtc.CaptureSystemUtcNow);
      LRes := LEngine.ExecuteDestructive(MakeReq('pv-d-clear', 'prof.wp7f.pv', 'c-del'), LHuman);
      Assert.AreEqual(Ord(gvHumanConfirmRequired), Ord(LRes.Verdict));
      Assert.AreEqual(Ord(gdsNotDispatched), Ord(LRes.DispatchState));
      Assert.AreEqual(LClicksBefore, LDev.ClickCount);
      Assert.AreEqual('', LStore.GetCommitState('pv-d-clear'));

      // 5) R3-01: Mutating caller request inside confirm callbacks must not alter locked ActionId or payload
      var LMutReq: TGuiActionRequest := MakeReq('r3-01-c-orig', 'prof.wp7f.pv', 'c-commit');
      LMutReq.Text := 'orig-text';
      LMutReq.UseClipboardPaste := False;
      var LPasteBefore: Integer := LDev.PasteCount;
      var LTypedBefore: Integer := Length(LDev.TypedTexts);
      LEngine.SetPostVerifyHook(
        function(const ABundle: TGuiProfileBundle; const AControl: TGuiControlSpec;
          const AEnv: TGuiEnvFingerprint; const APoint: TPoint; out AMessage: string): TGuiGateVerdict
        begin
          AMessage := 'verified';
          Result := gvOk;
        end);
      LEngine.SetConfirmCallback(
        function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin
          LMutReq.ActionId := 'r3-01-c-tampered';
          LMutReq.Text := 'evil-text';
          LMutReq.UseClipboardPaste := True;
          Result := True;
        end);
      LLoc.Point := Point(140, 115);
      LLoc.Rect := Rect(100, 100, 180, 130);
      LRes := LEngine.CommitClick(LMutReq);
      Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message);
      Assert.AreEqual(LPasteBefore, LDev.PasteCount, 'caller mutation must not switch to clipboard paste');
      Assert.AreEqual(Integer(LTypedBefore + 1), Integer(Length(LDev.TypedTexts)), 'original unicode text must be dispatched');
      Assert.AreEqual('orig-text', LDev.TypedTexts[High(LDev.TypedTexts)]);
      Assert.AreEqual('confirmed', LStore.GetCommitState('r3-01-c-orig'));
      Assert.AreEqual('', LStore.GetCommitState('r3-01-c-tampered'));

      LLoc.Point := Point(140, 165);
      LLoc.Rect := Rect(100, 150, 180, 180);
      LMutReq := MakeReq('r3-01-d-orig', 'prof.wp7f.pv', 'c-del');
      Assert.IsTrue(LEngine.BuildPreviewFrame(LMutReq, LFrame, LRes), LRes.Message);
      LHuman := TEhaiInteractionAction.CreateCandidate(1, 'op', eipAuthorize, LFrame.ContextBinding, 0, esHuman)
        .WithTimestampUtc(TEhaiUtc.CaptureSystemUtcNow);
      LEngine.SetDestructiveConfirmCallback(
        function(const AReq: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean
        begin
          LMutReq.ActionId := 'r3-01-d-tampered';
          LMutReq.Text := 'evil-del';
          LMutReq.UseClipboardPaste := True;
          Result := True;
        end);
      LRes := LEngine.ExecuteDestructive(LMutReq, LHuman);
      Assert.AreEqual(Ord(gvOk), Ord(LRes.Verdict), LRes.Message);
      Assert.AreEqual('confirmed', LStore.GetCommitState('r3-01-d-orig'));
      Assert.AreEqual('', LStore.GetCommitState('r3-01-d-tampered'));
    finally
      LEngine.Free;
    end;
  finally
    LStore.Free;
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopWp7f.Test_Wp7f_P1_Abi10ExplicitOriginAndProfileSha256;
var
  LDir, LDirA, LDirB, LCalDb, LMsg, LGuid, LErr, LReason: string;
  LStore, LStoreA, LStoreB: TGuiProfileStore;
  LCal: TGuiCalibrationStore;
  LBundle, LBundleA, LBundleB: TGuiProfileBundle;
  LCtrl, LEffCtrl: TGuiControlSpec;
  LLease: TGuiCalibrationLease;
  LOffX, LOffY: Integer;
  LNow: TDateTime;
  LJsonA, LJsonB: string;
  LDev: TFakeDevice;
  LLoc: TFakeLocator;
  LEngine: TGuiActionEngine;
  LEnvNow: TGuiEnvFingerprint;
  LFrameA, LFrameB: TIcsPreviewEnvFrame;
  LRes: TGuiActionResult;
begin
  // P1-2: ABI 1.0 with explicit geometry_origin MUST stay ineligible for calibration & relax
  LStore := NewTestStore(LDir);
  LCalDb := TPath.Combine(LDir, 'gui_calibration.db');
  LCal := TGuiCalibrationStore.Create(LCalDb, LStore.ConsumerDbPath);
  LCal.EnsureSchema;
  LCal.GetDbInstanceGuid(LGuid);
  LNow := TTimeZone.Local.ToUniversalTime(Now);
  try
    LJsonA := MakeWp7fProfileJson('prof.wp7f.abi10', 1,
      '[' + MakeWp7fControl('c-w', 'write', 'uia', True, 100, 100, 80, 30) + ']',
      0, 'client_physical_px');
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(BuildWp7fPack(LJsonA, 1, 0), LMsg)), LMsg);
    LBundle := Default(TGuiProfileBundle);
    Assert.AreEqual(Ord(gvOk), Ord(LStore.VerifyProfileReadOnly('prof.wp7f.abi10', LNow, LBundle, LMsg)), LMsg);
    try
      Assert.IsTrue(LBundle.FindControl('c-w', LCtrl));
      Assert.IsFalse(IsControlCalibrationEligible(LBundle, LCtrl, LReason));
      Assert.IsTrue(Pos('1.1', LReason) > 0, LReason);
      LLease := Default(TGuiCalibrationLease);
      LLease.DbInstanceGuid := LGuid;
      LLease.LeaseId := 'lease-abi10';
      LLease.ConsumerId := 'cons-10';
      LLease.ProfileKey := 'prof.wp7f.abi10';
      LLease.ProfileGeneration := 1;
      LLease.ControlKey := 'c-w';
      LLease.ScreenScopeKey := 'mon-edid-1';
      LLease.ScopeKey := MakeCalibrationScopeKey('cons-10', 'prof.wp7f.abi10', 1, 'c-w', 'mon-edid-1');
      LLease.AnchorCorner := acTopLeft;
      LLease.BaseClientW := 800;
      LLease.BaseClientH := 600;
      LLease.AllowSizeOrDpiRelax := True;
      LLease.LeaseMode := clmShift12h;
      LLease.LogonLuidHex := '000000000000abcd';
      LLease.ExpiresAtUtc := IncHour(LNow, 4);
      LLease.State := 'active';
      Assert.IsFalse(IsSizeOrDpiLeaseExemptionAllowed(LBundle, LCtrl, LLease, True));
      Assert.AreEqual(Ord(gvCalibrationRejected), Ord(ApplyCalibrationPrior(
        LBundle, LCtrl, LLease, 900, 650, LEffCtrl, LOffX, LOffY, LReason)));
      Assert.IsTrue(LCal.TrySaveLease(LLease, 0, LNow, LErr), LErr);
    finally
      FreeAndNil(LBundle.Templates);
    end;

    LDev := TFakeDevice.Create;
    LLoc := TFakeLocator.Create(glkUia);
    LEngine := TGuiActionEngine.Create(LStore, LDev);
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.SetCalibrationStore(LCal, 'cons-10');
      LEngine.SetLogonLuidProvider(function: string begin Result := '000000000000abcd'; end);
      LEngine.RegisterLocator(glkUia, LLoc);
      LEngine.SetEnvProvider(
        function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin
          AEnv := LEnvNow;
          AMsg := '';
          Result := gvOk;
        end);
      LEnvNow := MakeEnvAt(900, 650, 125);
      LRes := LEngine.WriteText(MakeReq('abi10-sz', 'prof.wp7f.abi10', 'c-w'));
      Assert.AreEqual(Ord(gvWindowSizeOrDpiMismatch), Ord(LRes.Verdict));
      Assert.AreEqual(0, LDev.ClickCount);

      LEnvNow := MakeEnvAt(800, 600, 100);
      LRes := LEngine.WriteText(MakeReq('abi10-eq', 'prof.wp7f.abi10', 'c-w'));
      Assert.AreEqual(Ord(gvCalibrationRejected), Ord(LRes.Verdict));
      Assert.AreEqual(0, LDev.ClickCount);
    finally
      LEngine.Free;
    end;
  finally
    LCal.Free;
    LStore.Free;
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;

  // P1-3 / R2-05: Identical c-r control, env, locator rect, and metadata; only unrelated c-aux differs
  LStoreA := NewTestStore(LDirA);
  LStoreB := NewTestStore(LDirB);
  try
    LJsonA := MakeWp7fProfileJson('prof.wp7f.sha', 1,
      '[' + MakeWp7fControl('c-r', 'read', 'uia', True, 100, 100, 80, 30) + ',' +
      MakeWp7fControl('c-aux', 'read', 'uia', True, 10, 10, 20, 20) + ']',
      1, 'client_physical_px');
    LJsonB := MakeWp7fProfileJson('prof.wp7f.sha', 1,
      '[' + MakeWp7fControl('c-r', 'read', 'uia', True, 100, 100, 80, 30) + ',' +
      MakeWp7fControl('c-aux', 'read', 'uia', True, 30, 30, 20, 20) + ']',
      1, 'client_physical_px');
    Assert.AreEqual(Ord(gvOk), Ord(LStoreA.InstallPack(BuildWp7fPack(LJsonA, 1, 1), LMsg)), LMsg);
    Assert.AreEqual(Ord(gvOk), Ord(LStoreB.InstallPack(BuildWp7fPack(LJsonB, 1, 1), LMsg)), LMsg);
    LNow := TTimeZone.Local.ToUniversalTime(Now);
    Assert.AreEqual(Ord(gvOk), Ord(LStoreA.VerifyProfileReadOnly('prof.wp7f.sha', LNow, LBundleA, LMsg)), LMsg);
    Assert.AreEqual(Ord(gvOk), Ord(LStoreB.VerifyProfileReadOnly('prof.wp7f.sha', LNow, LBundleB, LMsg)), LMsg);
    try
      Assert.AreEqual(LowerCase(Sha256HexOf(FakeText(LJsonA))), LBundleA.ProfileSha256);
      Assert.AreEqual(LowerCase(Sha256HexOf(FakeText(LJsonB))), LBundleB.ProfileSha256);
      Assert.AreNotEqual(LBundleA.ProfileSha256, LBundleB.ProfileSha256);
    finally
      FreeAndNil(LBundleA.Templates);
      FreeAndNil(LBundleB.Templates);
    end;

    LEnvNow := MakeEnvAt(800, 600, 100);
    LLoc := TFakeLocator.Create(glkUia);
    LLoc.Point := Point(140, 115);
    LLoc.Rect := Rect(100, 100, 180, 130);
    LEngine := TGuiActionEngine.Create(LStoreA, TFakeDevice.Create);
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.RegisterLocator(glkUia, LLoc);
      LEngine.SetEnvProvider(
        function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin
          AEnv := LEnvNow; AMsg := ''; Result := gvOk;
        end);
      Assert.IsTrue(LEngine.BuildPreviewFrame(MakeReq('sha-1', 'prof.wp7f.sha', 'c-r'), LFrameA, LRes), LRes.Message);
    finally
      LEngine.Free;
    end;

    LLoc := TFakeLocator.Create(glkUia);
    LLoc.Point := Point(140, 115);
    LLoc.Rect := Rect(100, 100, 180, 130);
    LEngine := TGuiActionEngine.Create(LStoreB, TFakeDevice.Create);
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.RegisterLocator(glkUia, LLoc);
      LEngine.SetEnvProvider(
        function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin
          AEnv := LEnvNow; AMsg := ''; Result := gvOk;
        end);
      Assert.IsTrue(LEngine.BuildPreviewFrame(MakeReq('sha-1', 'prof.wp7f.sha', 'c-r'), LFrameB, LRes), LRes.Message);
    finally
      LEngine.Free;
    end;
    Assert.AreNotEqual(LFrameA.ContextBinding.InputRevision, LFrameB.ContextBinding.InputRevision);
  finally
    LStoreA.Free;
    LStoreB.Free;
    if TDirectory.Exists(LDirA) then TDirectory.Delete(LDirA, True);
    if TDirectory.Exists(LDirB) then TDirectory.Delete(LDirB, True);
  end;
end;

procedure TTestDesktopWp7f.Test_Wp7f_P1_LeaseExpiryCapKeyFocusAndEmptyRoi;
var
  LDir, LCalDb, LNoRevDb, LGuid, LErr, LMsg: string;
  LStore: TGuiProfileStore;
  LCal, LCalNoRev: TGuiCalibrationStore;
  LLease, LLoaded: TGuiCalibrationLease;
  LNow: TDateTime;
  LConn: TFDConnection;
  LLink: TFDPhysSQLiteDriverLink;
  LQ: TFDQuery;
  LTomb: Int64;
  I: Integer;
  LSink: TWp7fFakeInputSink;
  LFocusBack: TWp7fFakeFocusBackend;
  LFocus: TWin32FocusGuard;
  LDriver: TWin32InputDriver;
  LDev: TFakeDevice;
  LLoc: TFakeLocator;
  LEngine: TGuiActionEngine;
  LEnvNow: TGuiEnvFingerprint;
  LFrame: TIcsPreviewEnvFrame;
  LRes: TGuiActionResult;
  LTrackWarn: Boolean;
  LVisLoc: TVisualMapLocator;
  LProf: TGuiProfileBundle;
  LCtrl: TGuiControlSpec;
  LPt: TPoint;
  LRect: TRect;
begin
  LStore := NewTestStore(LDir);
  LCalDb := TPath.Combine(LDir, 'gui_calibration.db');
  LNoRevDb := TPath.Combine(LDir, 'no_revocations.db');
  LCal := TGuiCalibrationStore.Create(LCalDb, LStore.ConsumerDbPath);
  LCalNoRev := TGuiCalibrationStore.Create(LCalDb, LNoRevDb);
  LCal.EnsureSchema;
  LCal.GetDbInstanceGuid(LGuid);
  LNow := TTimeZone.Local.ToUniversalTime(Now);
  try
    // P1-6: TrySaveLease rejects clmShift12h with zero, expired, and >12h expiry; rejects blank LogonLuidHex
    LLease := Default(TGuiCalibrationLease);
    LLease.DbInstanceGuid := LGuid;
    LLease.LeaseId := 'lease-exp';
    LLease.ConsumerId := 'cons-e';
    LLease.ProfileKey := 'prof.exp';
    LLease.ProfileGeneration := 1;
    LLease.ControlKey := 'c-w';
    LLease.ScreenScopeKey := 'mon-edid-1';
    LLease.ScopeKey := MakeCalibrationScopeKey('cons-e', 'prof.exp', 1, 'c-w', 'mon-edid-1');
    LLease.BaseClientW := 800;
    LLease.BaseClientH := 600;
    LLease.LeaseMode := clmShift12h;
    LLease.LogonLuidHex := '000000000000abcd';
    LLease.ExpiresAtUtc := 0;
    LLease.State := 'active';
    Assert.IsFalse(LCal.TrySaveLease(LLease, 0, LNow, LErr));
    Assert.AreEqual('SHIFT_EXPIRY_REQUIRED', LErr);

    LLease.ExpiresAtUtc := IncMinute(LNow, -1);
    Assert.IsFalse(LCal.TrySaveLease(LLease, 0, LNow, LErr));
    Assert.AreEqual('LEASE_EXPIRED', LErr);

    LLease.ExpiresAtUtc := IncHour(LNow, 13);
    Assert.IsFalse(LCal.TrySaveLease(LLease, 0, LNow, LErr));
    Assert.AreEqual('SHIFT_EXPIRY_EXCEEDS_12H', LErr);

    LLease.LeaseMode := clmLogonSession;
    LLease.LogonLuidHex := '';
    LLease.ExpiresAtUtc := 0;
    Assert.IsFalse(LCal.TrySaveLease(LLease, 0, LNow, LErr));
    Assert.AreEqual('LOGON_LUID_REQUIRED', LErr);

    // P1-6: Direct SQLite insert of valid-SHA256 clmShift12h rows (empty expiry & +24h) -> clsRevokedOrExpired
    LConn := TFDConnection.Create(nil);
    try
      LLink := TFDPhysSQLiteDriverLink.Create(LConn);
      LLink.DriverID := 'SQLite';
      LConn.DriverName := 'SQLite';
      LConn.Params.Database := LCalDb;
      LConn.Params.Add('OpenMode=ReadWrite');
      LConn.Params.Add('JournalMode=DELETE');
      LConn.Connected := True;
      LQ := TFDQuery.Create(nil);
      try
        LQ.Connection := LConn;
        LLease := Default(TGuiCalibrationLease);
        LLease.DbInstanceGuid := LGuid;
        LLease.LeaseId := 'lease-bad-empty';
        LLease.LeaseRev := 1;
        LLease.ConsumerId := 'cons-e';
        LLease.ProfileKey := 'prof.exp';
        LLease.ProfileGeneration := 1;
        LLease.ControlKey := 'c-w';
        LLease.ScreenScopeKey := 'mon-edid-1';
        LLease.ScopeKey := MakeCalibrationScopeKey('cons-e', 'prof.exp', 1, 'c-w', 'mon-edid-1');
        LLease.BaseClientW := 800;
        LLease.BaseClientH := 600;
        LLease.LeaseMode := clmShift12h;
        LLease.LogonLuidHex := '000000000000abcd';
        LLease.ExpiresAtUtc := 0;
        LLease.State := 'active';
        LLease.RowSha256 := ComputeLeaseRowSha256(LLease);
        LQ.SQL.Text := 'INSERT INTO gui_calibration_leases(' +
          'scope_key,db_instance_guid,lease_id,lease_rev,consumer_id,profile_key,profile_generation,' +
          'control_key,screen_scope_key,anchor_corner,base_client_w,base_client_h,offset_dx,offset_dy,' +
          'layout_tolerance_override_px,allow_size_or_dpi_relax,lease_mode,logon_luid_hex,' +
          'expires_at_utc,state,row_sha256,updated_at_utc) VALUES(' +
          ':sk,:dg,:lid,1,''cons-e'',''prof.exp'',1,''c-w'',''mon-edid-1'',0,800,600,0,0,0,0,:lm,:luid,:exp,''active'',:sha,:upd)';
        LQ.ParamByName('sk').AsString := LLease.ScopeKey;
        LQ.ParamByName('dg').AsString := LGuid;
        LQ.ParamByName('lid').AsString := LLease.LeaseId;
        LQ.ParamByName('lm').AsInteger := Ord(clmShift12h);
        LQ.ParamByName('luid').AsString := LLease.LogonLuidHex;
        LQ.ParamByName('exp').AsString := '';
        LQ.ParamByName('sha').AsString := LLease.RowSha256;
        LQ.ParamByName('upd').AsString := UtcIso(LNow);
        LQ.ExecSQL;

        LLease.LeaseId := 'lease-bad-24h';
        LLease.ControlKey := 'c-w2';
        LLease.ScopeKey := MakeCalibrationScopeKey('cons-e', 'prof.exp', 1, 'c-w2', 'mon-edid-1');
        LLease.ExpiresAtUtc := IncHour(LNow, 24);
        LLease.RowSha256 := ComputeLeaseRowSha256(LLease);
        LQ.SQL.Text := 'INSERT INTO gui_calibration_leases(' +
          'scope_key,db_instance_guid,lease_id,lease_rev,consumer_id,profile_key,profile_generation,' +
          'control_key,screen_scope_key,anchor_corner,base_client_w,base_client_h,offset_dx,offset_dy,' +
          'layout_tolerance_override_px,allow_size_or_dpi_relax,lease_mode,logon_luid_hex,' +
          'expires_at_utc,state,row_sha256,updated_at_utc) VALUES(' +
          ':sk,:dg,:lid,1,''cons-e'',''prof.exp'',1,''c-w2'',''mon-edid-1'',0,800,600,0,0,0,0,:lm,:luid,:exp,''active'',:sha,:upd)';
        LQ.ParamByName('sk').AsString := LLease.ScopeKey;
        LQ.ParamByName('dg').AsString := LGuid;
        LQ.ParamByName('lid').AsString := LLease.LeaseId;
        LQ.ParamByName('lm').AsInteger := Ord(clmShift12h);
        LQ.ParamByName('luid').AsString := LLease.LogonLuidHex;
        LQ.ParamByName('exp').AsString := UtcIso(LLease.ExpiresAtUtc);
        LQ.ParamByName('sha').AsString := LLease.RowSha256;
        LQ.ParamByName('upd').AsString := UtcIso(LNow);
        LQ.ExecSQL;
      finally
        LQ.Free;
      end;
    finally
      LConn.Free;
    end;
    Assert.AreEqual(Ord(clsRevokedOrExpired), Ord(LCal.TryLoadActiveLease(
      MakeCalibrationScopeKey('cons-e', 'prof.exp', 1, 'c-w', 'mon-edid-1'), '000000000000abcd', LNow, LLoaded, LTomb, LErr)));
    Assert.AreEqual(Ord(clsRevokedOrExpired), Ord(LCal.TryLoadActiveLease(
      MakeCalibrationScopeKey('cons-e', 'prof.exp', 1, 'c-w2', 'mon-edid-1'), '000000000000abcd', LNow, LLoaded, LTomb, LErr)));

    // P2-1: 20 repeated missing-table QueryTombstoneMaxRev calls leak zero handles (file deletable immediately)
    LConn := TFDConnection.Create(nil);
    try
      LLink := TFDPhysSQLiteDriverLink.Create(LConn);
      LLink.DriverID := 'SQLite';
      LConn.DriverName := 'SQLite';
      LConn.Params.Database := LNoRevDb;
      LConn.Params.Add('OpenMode=CreateUTF8');
      LConn.Connected := True;
      LConn.ExecSQL('CREATE TABLE dummy (id INTEGER PRIMARY KEY)');
    finally
      LConn.Free;
    end;
    for I := 1 to 20 do
    begin
      Assert.IsFalse(LCalNoRev.QueryTombstoneMaxRev(LGuid, 'lease-x', LTomb, LErr));
      Assert.AreEqual('REVOCATIONS_TABLE_MISSING', LErr);
    end;
    TFile.Delete(LNoRevDb);
    Assert.IsFalse(TFile.Exists(LNoRevDb));

    // P1-5: Key-input focus guard fails closed without probe, on false, on 0, and on foreign handle
    // R3-02: Clipboard factory must remain at zero calls when target readiness rejects PasteWithGuard
    var LFactoryCalls: Integer := 0;
    LSink := TWp7fFakeInputSink.Create;
    LSink.Bounds := Rect(0, 0, 1920, 1080);
    LFocusBack := TWp7fFakeFocusBackend.Create;
    LFocusBack.State.IsValidWindow := True;
    LFocusBack.State.IsForegroundOrChild := True;
    LFocus := TWin32FocusGuard.Create(LFocusBack);
    LDriver := TWin32InputDriver.Create(LSink, LFocus, nil,
      function: IClipboardGuard
      begin
        Inc(LFactoryCalls);
        Result := TWp7fValidClipboardGuard.Create;
      end);
    try
      // R2-03: Unbound driver (FTargetHwnd=0) MUST fail closed on SendUnicodeText, SendShortcut, PasteWithGuard
      LDriver.BindTargetWindow(0);
      LDriver.SetKeyFocusProbe(nil);
      LSink.TotalDispatchCount := 0;
      Assert.AreEqual(Ord(wioAborted), Ord(LDriver.SendUnicodeText('z')));
      Assert.AreEqual(Ord(wioAborted), Ord(LDriver.SendShortcut(TArray<Word>.Create(VK_CONTROL), Ord('A'))));
      Assert.AreEqual(Ord(wioAborted), Ord(LDriver.PasteWithGuard('z-nil', nil, 0)));
      Assert.AreEqual(0, LFactoryCalls, 'factory must not be called when FTargetHwnd=0');
      var LValidClip: TWp7fValidClipboardGuard := TWp7fValidClipboardGuard.Create;
      var LClipIntf: IClipboardGuard := LValidClip;
      Assert.AreEqual(Ord(wioAborted), Ord(LDriver.PasteWithGuard('z', LClipIntf, 0)));
      Assert.AreEqual(0, LValidClip.SetCalls);
      Assert.AreEqual(0, LSink.TotalDispatchCount);

      LDriver.BindTargetWindow(HWND(111));
      Assert.AreEqual(Ord(wioAborted), Ord(LDriver.PasteWithGuard('a-nil', nil, 0)));
      Assert.AreEqual(0, LFactoryCalls, 'factory must not be called when key focus probe missing');
      Assert.AreEqual(Ord(wioAborted), Ord(LDriver.SendUnicodeText('a')));
      Assert.AreEqual(0, LSink.TotalDispatchCount);

      LDriver.SetKeyFocusProbe(
        function(ATargetHwnd: HWND; out AFocusHwnd: HWND): Boolean
        begin
          AFocusHwnd := ATargetHwnd;
          Result := False;
        end);
      Assert.AreEqual(Ord(wioAborted), Ord(LDriver.SendUnicodeText('b')));
      Assert.AreEqual(0, LSink.TotalDispatchCount);

      LDriver.SetKeyFocusProbe(
        function(ATargetHwnd: HWND; out AFocusHwnd: HWND): Boolean
        begin
          AFocusHwnd := 0;
          Result := True;
        end);
      Assert.AreEqual(Ord(wioAborted), Ord(LDriver.SendUnicodeText('c')));
      Assert.AreEqual(0, LSink.TotalDispatchCount);

      LDriver.SetKeyFocusProbe(
        function(ATargetHwnd: HWND; out AFocusHwnd: HWND): Boolean
        begin
          AFocusHwnd := HWND(999);
          Result := True;
        end);
      Assert.AreEqual(Ord(wioAborted), Ord(LDriver.SendUnicodeText('d')));
      Assert.AreEqual(0, LSink.TotalDispatchCount);

      LDriver.SetKeyFocusProbe(
        function(ATargetHwnd: HWND; out AFocusHwnd: HWND): Boolean
        begin
          AFocusHwnd := ATargetHwnd;
          Result := True;
        end);
      Assert.AreEqual(Ord(wioOk), Ord(LDriver.SendUnicodeText('e')));
      Assert.IsTrue(LSink.TotalDispatchCount > 0);
    finally
      LDriver.Free;
      LFocus.Free;
    end;

    // P1-7: Calibration mode rejects empty expected_rect_rel BEFORE calling locator
    // R2-03: CDP click + native text input binds FrameRoot before SendUnicodeText and fails closed on zero target
    var LCdpCtrl: string := MakeWp7fControl('c-cdp', 'write', 'web_dom', True, 100, 100, 80, 30);
    LCdpCtrl := Copy(LCdpCtrl, 1, Length(LCdpCtrl) - 1) + ',"web_selector":"#btn","action_mode":"cdp_dom_dispatch"}';
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(
      BuildWp7fPack(MakeWp7fProfileJson('prof.wp7f.cdp', 1, '[' + LCdpCtrl + ']', 1, 'client_physical_px'), 1, 1), LMsg)), LMsg);
    LSink := TWp7fFakeInputSink.Create;
    LSink.Bounds := Rect(0, 0, 1920, 1080);
    LFocusBack := TWp7fFakeFocusBackend.Create;
    LFocusBack.State.IsValidWindow := True;
    LFocusBack.State.IsForegroundOrChild := True;
    LFocus := TWin32FocusGuard.Create(LFocusBack);
    LDriver := TWin32InputDriver.Create(LSink, LFocus, nil, nil);
    var LRealDev: TWin32DesktopInputDevice := TWin32DesktopInputDevice.Create(LDriver, False);
    var LCdpExec: TWp7fOkWebDomExecutor := TWp7fOkWebDomExecutor.Create;
    LLoc := TFakeLocator.Create(glkWebDom);
    LLoc.Point := Point(140, 115);
    LLoc.Rect := Rect(100, 100, 180, 130);
    LEngine := TGuiActionEngine.Create(LStore, LRealDev);
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.SetWebDomExecutor(LCdpExec);
      LEngine.RegisterLocator(glkWebDom, LLoc);
      LEnvNow := MakeEnvAt(800, 600, 100);
      // R3-05: Distinguish WindowHandle vs FrameRootHwnd and verify target bound during CDP ExecuteDispatch
      LEnvNow.WindowHandle := HWND(1002);
      LEnvNow.FrameRootHwnd := HWND(2001);
      LEnvNow.ForegroundHwnd := HWND(2001);
      LDriver.BindTargetWindow(HWND(9999));
      var LBoundDuringCdp: HWND := 0;
      LCdpExec.DispatchCalls := 0;
      LCdpExec.OnBeforeDispatch :=
        procedure
        begin
          LBoundDuringCdp := LDriver.TargetHwnd;
        end;
      LEngine.SetEnvProvider(
        function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin
          AEnv := LEnvNow; AMsg := ''; Result := gvOk;
        end);
      var LReqTxt: TGuiActionRequest := MakeReq('cdp-txt-1', 'prof.wp7f.cdp', 'c-cdp');
      LReqTxt.Text := 'hello';
      LRes := LEngine.WriteText(LReqTxt);
      Assert.AreEqual(1, LCdpExec.DispatchCalls, 'CDP ExecuteDispatch must run once');
      Assert.AreEqual(UInt64(2001), UInt64(LBoundDuringCdp), 'Engine must bind FrameRoot before CDP ExecuteDispatch');
      Assert.AreEqual(UInt64(2001), UInt64(LDriver.TargetHwnd), 'Engine must bind FrameRoot before CDP text input');
      Assert.AreEqual(Ord(gvWindowOccluded), Ord(LRes.Verdict));
      Assert.AreEqual(0, LSink.TotalDispatchCount);

      LEnvNow.FrameRootHwnd := 0;
      LEnvNow.WindowHandle := 0;
      LRes := LEngine.WriteText(MakeReq('cdp-txt-2', 'prof.wp7f.cdp', 'c-cdp'));
      Assert.IsTrue(LRes.Verdict = gvOk);
      LReqTxt := MakeReq('cdp-txt-3', 'prof.wp7f.cdp', 'c-cdp');
      LReqTxt.Text := 'hello';
      LRes := LEngine.WriteText(LReqTxt);
      Assert.AreEqual(Ord(gvWindowNotFound), Ord(LRes.Verdict));
      Assert.AreEqual(0, LSink.TotalDispatchCount);
    finally
      LEngine.Free;
      LDriver.Free;
      LFocus.Free;
    end;

    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(
      BuildWp7fPack(MakeWp7fProfileJson('prof.wp7f.roi', 1,
        '[' + MakeWp7fControl('c-empty', 'read', 'uia', False, 0, 0, 0, 0) + ']',
        1, 'client_physical_px'), 1, 1), LMsg)), LMsg);
    LDev := TFakeDevice.Create;
    LLoc := TFakeLocator.Create(glkUia);
    LEngine := TGuiActionEngine.Create(LStore, LDev);
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.RegisterLocator(glkUia, LLoc);
      LEnvNow := MakeEnvAt(800, 600, 100);
      LEngine.SetEnvProvider(
        function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin
          AEnv := LEnvNow; AMsg := ''; Result := gvOk;
        end);
      Assert.IsFalse(LEngine.BuildPreviewFrame(MakeReq('roi-1', 'prof.wp7f.roi', 'c-empty'), LFrame, LRes));
      Assert.AreEqual(Ord(gvCalibrationRejected), Ord(LRes.Verdict));
      Assert.AreEqual(0, LLoc.CallCount);
      Assert.IsFalse(LEngine.ProbeAndHoverStep(MakeReq('roi-2', 'prof.wp7f.roi', 'c-empty'), LFrame, LRes, LTrackWarn));
      Assert.AreEqual(Ord(gvCalibrationRejected), Ord(LRes.Verdict));
      Assert.AreEqual(0, LLoc.CallCount);
      Assert.AreEqual(0, LDev.HoverCount);
    finally
      LEngine.Free;
    end;

    // P1-7: Direct TVisualMapLocator rejects empty expected_rect_rel for ABI 1.1 on EdgeZncc & ColorMulti
    // R4-07 E2E: Out-of-bounds window_fixed guard ROI under shrunk client + AllowSizeOrDpiRelax returns gvCalibrationRejected,
    // writes a revocation tombstone, and leaves the circuit breaker closed.
    var LR407Ctrl: string := MakeWp7fControl('c-wf', 'write', 'uia', True, 10, 10, 40, 20);
    LR407Ctrl := Copy(LR407Ctrl, 1, Length(LR407Ctrl) - 1) +
      ',"guard_rois":[{"name":"fixed_far","anchor_mode":"window_fixed","verify_mode":"hash","rect_rel":{"x":420,"y":10,"w":40,"h":20}}]}';
    Assert.AreEqual(Ord(gvOk), Ord(LStore.InstallPack(
      BuildWp7fPack(MakeWp7fProfileJson('prof.wp7f.r407', 1, '[' + LR407Ctrl + ']', 1, 'client_physical_px'), 1, 1), LMsg)), LMsg);
    var LR407Lease: TGuiCalibrationLease := Default(TGuiCalibrationLease);
    LR407Lease.DbInstanceGuid := LGuid;
    LR407Lease.LeaseId := 'lease-r407';
    LR407Lease.ConsumerId := 'cons-r407';
    LR407Lease.ProfileKey := 'prof.wp7f.r407';
    LR407Lease.ProfileGeneration := 1;
    LR407Lease.ControlKey := 'c-wf';
    LR407Lease.ScreenScopeKey := 'mon-edid-1';
    LR407Lease.ScopeKey := MakeCalibrationScopeKey('cons-r407', 'prof.wp7f.r407', 1, 'c-wf', 'mon-edid-1');
    LR407Lease.AnchorCorner := acTopLeft;
    LR407Lease.BaseClientW := 800;
    LR407Lease.BaseClientH := 600;
    LR407Lease.AllowSizeOrDpiRelax := True;
    LR407Lease.LeaseMode := clmShift12h;
    LR407Lease.LogonLuidHex := '000000000000abcd';
    LR407Lease.ExpiresAtUtc := IncHour(LNow, 4);
    LR407Lease.State := 'active';
    Assert.IsTrue(LCal.TrySaveLease(LR407Lease, 0, LNow, LErr), LErr);
    LDev := TFakeDevice.Create;
    LLoc := TFakeLocator.Create(glkUia);
    LEngine := TGuiActionEngine.Create(LStore, LDev);
    try
      LEngine.SetLiveWindowGateEnabled(False);
      LEngine.SetCalibrationStore(LCal, 'cons-r407');
      LEngine.SetLogonLuidProvider(function: string begin Result := '000000000000abcd'; end);
      LEngine.RegisterLocator(glkUia, LLoc);
      LEnvNow := MakeEnvAt(400, 300, 100);
      LEngine.SetEnvProvider(
        function(const ABundle: TGuiProfileBundle; out AEnv: TGuiEnvFingerprint; out AMsg: string): TGuiGateVerdict
        begin
          AEnv := LEnvNow; AMsg := ''; Result := gvOk;
        end);
      LRes := LEngine.WriteText(MakeReq('r407-1', 'prof.wp7f.r407', 'c-wf'));
      Assert.AreEqual(Ord(gvCalibrationRejected), Ord(LRes.Verdict), LRes.Message);
      Assert.IsFalse(LStore.IsCircuitOpen('prof.wp7f.r407', 1, 'c-wf', TTimeZone.Local.ToUniversalTime(Now)),
        'gvCalibrationRejected must never open circuit');
      var LR407Tomb: Int64 := -1;
      Assert.IsTrue(LCal.QueryTombstoneMaxRev(LGuid, 'lease-r407', LR407Tomb, LErr), LErr);
      Assert.IsTrue(LR407Tomb >= 1, 'tombstone revision must be recorded');
      Assert.AreEqual(0, LDev.ClickCount);
    finally
      LEngine.Free;
    end;

    LVisLoc := TVisualMapLocator.Create(nil, nil);
    try
      LVisLoc.SetSnapshotProvider(
        function(const AEnv: TGuiEnvFingerprint): TPixelBuffer
        begin
          Result := Default(TPixelBuffer);
          Result.OriginX := 0;
          Result.OriginY := 0;
          Result.Bitmap := TBitmap.Create;
          Result.Bitmap.PixelFormat := pf32bit;
          Result.Bitmap.Width := 32;
          Result.Bitmap.Height := 32;
        end);
      LProf := Default(TGuiProfileBundle);
      LProf.AbiMajor := 1;
      LProf.AbiMinor := 1;
      LCtrl := Default(TGuiControlSpec);
      LCtrl.LocatorKind := glkVisualMap;
      LCtrl.ExpectedRectRel := Default(TGuiRectRel);
      LCtrl.VisualMatch := gvmEdgeZncc;
      Assert.AreEqual(Ord(gvCalibrationRejected), Ord(LVisLoc.Locate(LProf, LCtrl, LEnvNow, LPt, LRect, LMsg)));
      LCtrl.VisualMatch := gvmColorMulti;
      Assert.AreEqual(Ord(gvCalibrationRejected), Ord(LVisLoc.Locate(LProf, LCtrl, LEnvNow, LPt, LRect, LMsg)));
    finally
      LVisLoc.Free;
    end;
  finally
    LCalNoRev.Free;
    LCal.Free;
    LStore.Free;
    if TDirectory.Exists(LDir) then
      TDirectory.Delete(LDir, True);
  end;
end;

procedure TTestDesktopWp7f.Test_Wp7f_Session1_RealCursorOcclusionBarRejectAndBench;
const
  CN = 20;
var
  LTarget, LOccluder, LUnfocused: TForm;
  LBtn: TButton;
  LSink: TWp7fFakeInputSink;
  LFocusBack: TWp7fFakeFocusBackend;
  LFocus: TWin32FocusGuard;
  LDriver: TWin32InputDriver;
  LDev: TWin32DesktopInputDevice;
  LCtrl: TWp7fDenyOpCalController;
  LBar: THbCalibrationBarForm;
  LPrevCtx: DPI_AWARENESS_CONTEXT;
  LCliTL, LCliBR, LCurPt, LInsidePt: TPoint;
  LCliRect, LLocRect: TRect;
  LState: TGuiDispatchState;
  LVerdict: TGuiGateVerdict;
  LScan: TWindowOcclusionScanResult;
  LCloak, LCloaked: DWORD;
  LSamplesOcc: TArray<Double>;
  LSW: TStopwatch;
  I: Integer;
begin
  if not RunInInteractiveSessionIfSession0(
    'Test.DeepBase.Desktop.Wp7f.TTestDesktopWp7f.Test_Wp7f_Session1_RealCursorOcclusionBarRejectAndBench') then
  begin
    LTarget := TForm.CreateNew(nil, 0);
    LOccluder := TForm.CreateNew(nil, 0);
    LUnfocused := TForm.CreateNew(nil, 0);
    LBtn := TButton.Create(LTarget);
    LSink := TWp7fFakeInputSink.Create;
    LSink.Bounds := Rect(0, 0, 3840, 2160);
    LFocusBack := TWp7fFakeFocusBackend.Create;
    LFocusBack.State.IsValidWindow := True;
    LFocusBack.State.IsForegroundOrChild := True;
    LFocus := TWin32FocusGuard.Create(LFocusBack);
    LDriver := TWin32InputDriver.Create(LSink, LFocus, nil, nil);
    LDev := TWin32DesktopInputDevice.Create(LDriver, False);
    LCtrl := TWp7fDenyOpCalController.Create;
    LBar := THbCalibrationBarForm.CreateWithController(nil, LCtrl);
    try
      LTarget.BorderStyle := bsSizeable;
      LTarget.SetBounds(120, 120, 420, 300);
      LBtn.Parent := LTarget;
      LBtn.SetBounds(20, 20, 100, 30);
      LTarget.Show;
      SetWindowPos(LTarget.Handle, HWND_TOPMOST, 120, 120, 420, 300, SWP_SHOWWINDOW);
      SetForegroundWindow(LTarget.Handle);
      Application.ProcessMessages;
      Sleep(80);

      // P2-3: Real OS cursor guard (NO SetCursorProbe override)
      LPrevCtx := SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
      try
        LCliTL := Point(0, 0); LCliBR := Point(LTarget.ClientWidth, LTarget.ClientHeight);
        ClientToScreen(LTarget.Handle, LCliTL); ClientToScreen(LTarget.Handle, LCliBR);
        LCliRect := Rect(LCliTL.X, LCliTL.Y, LCliBR.X, LCliBR.Y);
        LLocRect := Rect(LCliRect.Left + 80, LCliRect.Top + 80, LCliRect.Left + 220, LCliRect.Top + 160);
        LInsidePt := Point((LLocRect.Left + LLocRect.Right) div 2, (LLocRect.Top + LLocRect.Bottom) div 2);
        Assert.IsTrue(SetCursorPos(LCliRect.Right + 120, LCliRect.Bottom + 80), 'SetCursorPos outside');
        Sleep(40); Assert.IsTrue(GetCursorPos(LCurPt));
        LVerdict := LDev.MoveAndLeftClickEx(LInsidePt, 0, nil, LTarget.Handle, LCliRect, LLocRect, LState);
        Assert.AreEqual(Ord(gvUserInterrupted), Ord(LVerdict));
        Assert.AreEqual(Ord(gdsNotDispatched), Ord(LState)); Assert.AreEqual(0, LSink.MouseDownCount);
        Assert.IsTrue(SetCursorPos(LInsidePt.X, LInsidePt.Y), 'SetCursorPos inside');
        Sleep(40); Assert.IsTrue(GetCursorPos(LCurPt));
        Assert.AreEqual(LInsidePt.X, LCurPt.X); Assert.AreEqual(LInsidePt.Y, LCurPt.Y);
        Assert.AreEqual(UInt64(LTarget.Handle), UInt64(GetAncestor(WindowFromPoint(LCurPt), GA_ROOT)));
        LSink.FailMouseUp := True;
        LVerdict := LDev.MoveAndLeftClickEx(LInsidePt, 0, nil, LTarget.Handle, LCliRect, LLocRect, LState);
        Assert.AreEqual(Ord(gvCommitUncertain), Ord(LVerdict));
        Assert.AreEqual(Ord(gdsDispatchUncertain), Ord(LState)); Assert.AreEqual(1, LSink.MouseDownCount);
      finally if NativeUInt(LPrevCtx) <> 0 then SetThreadDpiAwarenessContext(LPrevCtx); end;

      // P1-4: Real occlusion checks + hidden / minimized / child / cloaked target fail-closed
      SetWindowPos(LTarget.Handle, HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE or SWP_NOSIZE);
      SetForegroundWindow(LTarget.Handle); Application.ProcessMessages; Sleep(50);
      Assert.IsTrue(ScanOcclusionAboveTarget(LTarget.Handle, nil, LScan), 'visible clear');
      Assert.AreEqual(Ord(osoClearAboveTarget), Ord(LScan.Outcome));
      LOccluder.SetBounds(160, 160, 300, 200); LOccluder.Show;
      SetWindowPos(LOccluder.Handle, HWND_TOPMOST, 160, 160, 300, 200, SWP_SHOWWINDOW or SWP_NOACTIVATE);
      Application.ProcessMessages; Sleep(50);
      Assert.IsTrue(ScanOcclusionAboveTarget(LTarget.Handle, nil, LScan), 'visible occluded');
      Assert.AreEqual(Ord(osoOccluded), Ord(LScan.Outcome));
      LOccluder.Hide; Application.ProcessMessages; Sleep(50);
      Assert.IsTrue(ScanOcclusionAboveTarget(LTarget.Handle, nil, LScan), 'clear after hide');
      Assert.AreEqual(Ord(osoClearAboveTarget), Ord(LScan.Outcome));
      SetLength(LSamplesOcc, CN);
      for I := 0 to CN - 1 do
      begin
        LSW := TStopwatch.StartNew; Assert.IsTrue(ScanOcclusionAboveTarget(LTarget.Handle, nil, LScan)); LSW.Stop;
        Assert.AreEqual(Ord(osoClearAboveTarget), Ord(LScan.Outcome)); LSamplesOcc[I] := LSW.Elapsed.TotalMilliseconds;
      end;
      WriteRawStdOut(Format('[WP7F-VM-BENCH] occlusion_session1_ms: N=%d P50=%.2f P95=%.2f P99=%.2f',
        [CN, PercentileMs(LSamplesOcc, 0.50), PercentileMs(LSamplesOcc, 0.95), PercentileMs(LSamplesOcc, 0.99)]));
      Assert.IsFalse(ScanOcclusionAboveTarget(LBtn.Handle, nil, LScan));
      Assert.AreEqual(Ord(osoTargetNotSeen), Ord(LScan.Outcome));
      ShowWindow(LTarget.Handle, SW_HIDE); Application.ProcessMessages;
      Assert.IsFalse(ScanOcclusionAboveTarget(LTarget.Handle, nil, LScan));
      Assert.AreEqual(Ord(osoTargetNotSeen), Ord(LScan.Outcome));
      ShowWindow(LTarget.Handle, SW_SHOW); ShowWindow(LTarget.Handle, SW_MINIMIZE);
      Application.ProcessMessages;
      Assert.IsFalse(ScanOcclusionAboveTarget(LTarget.Handle, nil, LScan));
      Assert.AreEqual(Ord(osoTargetNotSeen), Ord(LScan.Outcome));

      ShowWindow(LTarget.Handle, SW_RESTORE);
      Application.ProcessMessages;
      LCloak := 1;
      var LSetHr: HRESULT := DwmSetWindowAttribute(LTarget.Handle, 13, @LCloak, SizeOf(LCloak));
      var LGetHr: HRESULT := HRESULT($80004005);
      LCloaked := 0;
      if Succeeded(LSetHr) then
      try
        LGetHr := DwmGetWindowAttribute(LTarget.Handle, 14, @LCloaked, SizeOf(LCloaked));
        if Succeeded(LGetHr) and (LCloaked <> 0) then
        begin
          Assert.IsFalse(ScanOcclusionAboveTarget(LTarget.Handle, nil, LScan));
          Assert.AreEqual(Ord(osoTargetNotSeen), Ord(LScan.Outcome));
        end;
      finally
        LCloak := 0;
        DwmSetWindowAttribute(LTarget.Handle, 13, @LCloak, SizeOf(LCloak));
      end;
      WriteRawStdOut(Format('[WP7F-VM-CLOAK] set_hr=0x%x get_hr=0x%x cloaked=%d',
        [Cardinal(LSetHr), Cardinal(LGetHr), LCloaked]));

      // R2-02: DWM cloak query failure MUST fail closed (osoEnumError), never clear
      try
        SetWindowCloakProbeForTest(function(AWnd: HWND): TWindowCloakQueryStatus
          begin if AWnd = LTarget.Handle then Result := wcqQueryFailed else Result := wcqNotCloaked; end);
        Assert.IsFalse(ScanOcclusionAboveTarget(LTarget.Handle, nil, LScan));
        Assert.AreEqual(Ord(osoEnumError), Ord(LScan.Outcome));
        SetWindowCloakProbeForTest(function(AWnd: HWND): TWindowCloakQueryStatus
          begin if AWnd = LTarget.Handle then Result := wcqCloaked else Result := wcqNotCloaked; end);
        Assert.IsFalse(ScanOcclusionAboveTarget(LTarget.Handle, nil, LScan));
        Assert.AreEqual(Ord(osoTargetNotSeen), Ord(LScan.Outcome));
        LOccluder.Show;
        SetWindowPos(LOccluder.Handle, HWND_TOPMOST, 160, 160, 300, 200, SWP_SHOWWINDOW or SWP_NOACTIVATE);
        Application.ProcessMessages;
        SetWindowCloakProbeForTest(function(AWnd: HWND): TWindowCloakQueryStatus
          begin if AWnd = LOccluder.Handle then Result := wcqQueryFailed else Result := wcqNotCloaked; end);
        Assert.IsFalse(ScanOcclusionAboveTarget(LTarget.Handle, nil, LScan));
        Assert.AreEqual(Ord(osoEnumError), Ord(LScan.Outcome));
        // R3-04: Dual frame-query failure on visible root above target must fail closed (osoEnumError)
        SetWindowCloakProbeForTest(nil);
        SetWindowFrameProbeForTest(function(AWnd: HWND; out ARect: TRect): Boolean
          begin ARect := Default(TRect); if AWnd = LOccluder.Handle then Result := False else Result := GetWindowRect(AWnd, ARect); end);
        Assert.IsFalse(ScanOcclusionAboveTarget(LTarget.Handle, nil, LScan), 'R3-04 frame query failure alone');
        Assert.AreEqual(Ord(osoEnumError), Ord(LScan.Outcome));
        SetWindowCloakProbeForTest(function(AWnd: HWND): TWindowCloakQueryStatus
          begin if AWnd = LOccluder.Handle then Result := wcqQueryFailed else Result := wcqNotCloaked; end);
        Assert.IsFalse(ScanOcclusionAboveTarget(LTarget.Handle, nil, LScan), 'R3-04 cloak+frame query failure');
        Assert.AreEqual(Ord(osoEnumError), Ord(LScan.Outcome));
      finally SetWindowFrameProbeForTest(nil); SetWindowCloakProbeForTest(nil); LOccluder.Hide; Application.ProcessMessages; end;

      // P1-5 & R3-02: Real Win32 GetGUIThreadInfo fail-closed & clipboard sequence unchanged
      LUnfocused.SetBounds(620, 120, 260, 180); LUnfocused.Show;
      SetForegroundWindow(LTarget.Handle); Application.ProcessMessages;
      LDriver.BindTargetWindow(LUnfocused.Handle); LDriver.SetKeyFocusProbe(nil); LSink.TotalDispatchCount := 0;
      var LClipSeqBefore: DWORD := GetClipboardSequenceNumber;
      Assert.AreEqual(Ord(wioAborted), Ord(LDriver.PasteWithGuard('no-touch', nil, 0)));
      var LClipSeqAfter: DWORD := GetClipboardSequenceNumber;
      Assert.AreEqual(LClipSeqBefore, LClipSeqAfter, 'rejected PasteWithGuard must not modify clipboard sequence');
      Assert.AreEqual(Ord(wioAborted), Ord(LDriver.SendUnicodeText('x')));
      Assert.AreEqual(0, LSink.TotalDispatchCount);
      var LClipSeqOk: Integer := Ord(LClipSeqBefore = LClipSeqAfter);

      // R5-01: Default TClipboardGuard created, focus lost during IME suspend before SetContent -> seq unchanged
      var LPrepSinkIntf: IWin32InputSink := TWp7fFakeInputSink.Create; var LPrepSink := LPrepSinkIntf as TWp7fFakeInputSink;
      LPrepSink.Bounds := Rect(0, 0, 3840, 2160);
      var LPrepFocusBackIntf: IWin32FocusBackend := TWp7fFakeFocusBackend.Create; var LPrepFocusBack := LPrepFocusBackIntf as TWp7fFakeFocusBackend;
      LPrepFocusBack.State.IsValidWindow := True; LPrepFocusBack.State.IsForegroundOrChild := True;
      var LPrepFocus := TWin32FocusGuard.Create(LPrepFocusBackIntf);
      var LPrepImeIntf: IWin32ImeGuard := TWp7fDropFocusImeGuard.Create;
      (LPrepImeIntf as TWp7fDropFocusImeGuard).OnSuspend := procedure begin LPrepFocusBack.State.IsForegroundOrChild := False; end;
      var LPrepDriver := TWin32InputDriver.Create(LPrepSinkIntf, LPrepFocus, LPrepImeIntf, nil);
      try
        LPrepDriver.BindTargetWindow(LTarget.Handle);
        LPrepDriver.SetKeyFocusProbe(function(ATargetHwnd: HWND; out AFocusHwnd: HWND): Boolean begin AFocusHwnd := ATargetHwnd; Result := True; end);
        var LPrepSeqBefore: DWORD := GetClipboardSequenceNumber;
        Assert.AreEqual(Ord(wioAborted), Ord(LPrepDriver.PasteWithGuard('prep-abort', nil, 0)));
        Assert.AreEqual(LPrepSeqBefore, GetClipboardSequenceNumber, 'default TClipboardGuard must not modify clipboard on prep abort');
        Assert.AreEqual(0, LPrepSink.TotalDispatchCount);
      finally LPrepDriver.Free; LPrepFocus.Free; end;

      // R5-01b: Explicit Restore followed by Destroy must not call EmptyClipboard again
      var LRealGuard := TClipboardGuard.Create; Assert.IsTrue(LRealGuard.IsSaved);
      LRealGuard.SetContent('r5-01-x'); LRealGuard.Restore; var LSeqAfterRestore: DWORD := GetClipboardSequenceNumber;
      LRealGuard.Free; Assert.AreEqual(LSeqAfterRestore, GetClipboardSequenceNumber, 'Destroy after Restore must not alter clipboard');

      // P1-8: CalibrationBar honors OnOperationBegin=False and aborts TriggerHoverProbe
      LBar.SetBounds(120, 440, 420, 48); Assert.IsTrue(LBar.StartSession, 'StartSession'); Assert.IsTrue(IsWindowVisible(LBar.Handle));
      LCtrl.DenyOpBegin := True; Assert.IsFalse(LBar.BeginOperationHide('op-deny'));
      Assert.IsTrue(IsWindowVisible(LBar.Handle), 'bar restored when OnOperationBegin rejects');
      LBar.TriggerHoverProbe('btn-1');
      Assert.AreEqual(0, LCtrl.ProbeCount); Assert.AreEqual(0, LCtrl.OpEndCount);
      Assert.IsFalse(LBar.OperationHidden); Assert.IsTrue(LBar.BarState <> cbsProbing); Assert.IsTrue(IsWindowVisible(LBar.Handle));

      // R2-06: Re-entrant BeginOperationHide MUST fail without clearing outer op or restoring bar
      LCtrl.DenyOpBegin := False; Assert.IsTrue(LBar.BeginOperationHide('op-outer'));
      Assert.IsFalse(IsWindowVisible(LBar.Handle)); Assert.IsTrue(LBar.OperationHidden); Assert.AreEqual('op-outer', LBar.ActiveOperationId);
      var LOpBeginBefore: Integer := LCtrl.OpBeginCount; LCtrl.DenyOpBegin := True;
      Assert.IsFalse(LBar.BeginOperationHide('op-inner'));
      Assert.IsFalse(IsWindowVisible(LBar.Handle)); Assert.IsTrue(LBar.OperationHidden); Assert.AreEqual('op-outer', LBar.ActiveOperationId);
      Assert.AreEqual(LOpBeginBefore, LCtrl.OpBeginCount); LBar.EndOperationRestore('op-outer'); Assert.IsTrue(IsWindowVisible(LBar.Handle));

      // R3-03: Re-entrancy inside OnOperationBegin/OnOperationEnd and exception recovery
      var LReentBeginResult := True; var LReentEndResult := True; LCtrl.DenyOpBegin := False;
      LCtrl.OnBeginHook := function(AId: string): Boolean
        begin if AId = 'op-r3-begin' then LReentBeginResult := LBar.BeginOperationHide('op-reent-begin'); Result := True; end;
      LCtrl.OnEndHook := procedure(AId: string)
        begin if AId = 'op-r3-begin' then LReentEndResult := LBar.BeginOperationHide('op-reent-end'); end;
      Assert.IsTrue(LBar.BeginOperationHide('op-r3-begin'));
      Assert.IsFalse(LReentBeginResult); Assert.IsTrue(LBar.OperationHidden);
      Assert.AreEqual('op-r3-begin', LBar.ActiveOperationId); Assert.IsFalse(IsWindowVisible(LBar.Handle));
      LBar.EndOperationRestore('op-r3-begin');
      Assert.IsFalse(LReentEndResult); Assert.IsFalse(LBar.OperationHidden); Assert.IsTrue(IsWindowVisible(LBar.Handle));
      var LExcCaught := False; LCtrl.OnEndHook := nil;
      LCtrl.OnBeginHook := function(AId: string): Boolean begin raise Exception.Create('r3-03-boom'); end;
      try LBar.BeginOperationHide('op-r3-exc'); except on E: Exception do LExcCaught := E.Message = 'r3-03-boom'; end;
      Assert.IsTrue(LExcCaught); Assert.IsFalse(LBar.OperationHidden); Assert.AreEqual('', LBar.ActiveOperationId);
      Assert.IsTrue(IsWindowVisible(LBar.Handle)); LCtrl.OnBeginHook := nil;
      Assert.IsTrue(LBar.BeginOperationHide('op-after-exc')); LBar.EndOperationRestore('op-after-exc');
      Assert.IsTrue(IsWindowVisible(LBar.Handle));

      // R4-06 & R5-04: Bound lease owner change and pre-bind 0->non-0 transition
      var LOwnerId: TWindowTripleIdentity := Default(TWindowTripleIdentity);
      var LOwnerLease: IBoundWindowLease := nil; var LOwnerErr := ''; var LOwnerVerdict := wbvOk;
      var LOwnerPid: DWORD := 0; var LOwnerBuf: array[0..255] of WideChar;
      LOwnerId.FrameRoot.Hwnd := LTarget.Handle;
      LOwnerId.FrameRoot.Tid := GetWindowThreadProcessId(LTarget.Handle, @LOwnerPid); LOwnerId.FrameRoot.Pid := LOwnerPid;
      LOwnerBuf[0] := #0;
      var LOwnerClsLen: UINT := RealGetWindowClassW(LTarget.Handle, @LOwnerBuf[0], Length(LOwnerBuf));
      if LOwnerClsLen > 0 then SetString(LOwnerId.FrameRoot.RealClass, PWideChar(@LOwnerBuf[0]), LOwnerClsLen);
      LOwnerId.Geometry := LOwnerId.FrameRoot; LOwnerId.Content := LOwnerId.FrameRoot;
      LOwnerId.FrameRootOwnerHwnd := GetWindow(LTarget.Handle, GW_OWNER);
      Assert.AreEqual(Ord(wbvOk), Ord(BindWindowLease(LOwnerId, LOwnerLease, LOwnerErr)), LOwnerErr);
      Assert.IsTrue(LOwnerLease.Verify(LOwnerVerdict, LOwnerErr), LOwnerErr);
      try
        SetWindowLongPtr(LTarget.Handle, GWL_HWNDPARENT, LONG_PTR(LUnfocused.Handle));
        Assert.AreEqual(UInt64(LUnfocused.Handle), UInt64(GetWindow(LTarget.Handle, GW_OWNER)));
        Assert.IsFalse(LOwnerLease.Verify(LOwnerVerdict, LOwnerErr));
        Assert.AreEqual(Ord(wbvNeedsRebind), Ord(LOwnerVerdict)); Assert.AreEqual('OWNER_CHANGED', LOwnerErr);
      finally SetWindowLongPtr(LTarget.Handle, GWL_HWNDPARENT, LONG_PTR(LOwnerId.FrameRootOwnerHwnd)); LOwnerLease := nil; end;
      SetWindowPos(LTarget.Handle, HWND_TOPMOST, LTarget.Left, LTarget.Top, LTarget.Width, LTarget.Height, SWP_SHOWWINDOW);
      Application.ProcessMessages;
      var LPreOwnerId: TWindowTripleIdentity := Default(TWindowTripleIdentity);
      var LPreOwnerV := wbvNotFound; var LPreOwnerLease: IBoundWindowLease := nil; var LPreOwnerErr := '';
      var LTargetCenter := Point(LTarget.Left + LTarget.Width div 2, LTarget.Top + LTarget.Height div 2);
      Assert.IsTrue(ResolveWindowAtPoint(LTargetCenter, False, 1, LPreOwnerId, LPreOwnerV));
      Assert.AreEqual(UInt64(LTarget.Handle), UInt64(LPreOwnerId.FrameRoot.Hwnd));
      Assert.IsTrue(LPreOwnerId.HasOwnerSnapshot); Assert.AreEqual(UInt64(0), UInt64(LPreOwnerId.FrameRootOwnerHwnd));
      try
        SetWindowLongPtr(LTarget.Handle, GWL_HWNDPARENT, LONG_PTR(LUnfocused.Handle));
        Assert.AreEqual(Ord(wbvInvalidWindow), Ord(BindWindowLease(LPreOwnerId, LPreOwnerLease, LPreOwnerErr)));
        Assert.AreEqual('OWNER_MISMATCH', LPreOwnerErr); Assert.IsNull(LPreOwnerLease);
      finally SetWindowLongPtr(LTarget.Handle, GWL_HWNDPARENT, 0); SetWindowPos(LTarget.Handle, HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE or SWP_NOSIZE); end;

      // R8-02 (VM real child panels) & R8-05 (VM live foreground + injected FOcclusionProvider)
      LBar.StopSession;
      var LR8Dir, LR8Msg: string;
      var LR8Store := NewTestStore(LR8Dir);
      var LPanelA := TPanel.Create(LTarget); var LPanelB := TPanel.Create(LTarget);
      var LR8SinkIntf: IWin32InputSink := TWp7fFakeInputSink.Create; var LR8Sink := LR8SinkIntf as TWp7fFakeInputSink;
      LR8Sink.Bounds := Rect(0, 0, 3840, 2160);
      var LR8FocusBackIntf: IWin32FocusBackend := TWp7fFakeFocusBackend.Create;
      (LR8FocusBackIntf as TWp7fFakeFocusBackend).State.IsValidWindow := True;
      (LR8FocusBackIntf as TWp7fFakeFocusBackend).State.IsForegroundOrChild := True;
      var LR8Focus := TWin32FocusGuard.Create(LR8FocusBackIntf);
      var LR8Driver := TWin32InputDriver.Create(LR8SinkIntf, LR8Focus, nil, nil);
      var LR8DevIntf: IDesktopInputDevice := TWin32DesktopInputDevice.Create(LR8Driver, False);
      var LR8Dev := LR8DevIntf as TWin32DesktopInputDevice;
      var LR8Engine := TGuiActionEngine.Create(LR8Store, LR8DevIntf);
      try
        LPanelA.Parent := LTarget; LPanelA.SetBounds(10, 60, 140, 120);
        LPanelB.Parent := LTarget; LPanelB.SetBounds(180, 60, 140, 120);
        LTarget.Show; SetWindowPos(LTarget.Handle, HWND_TOPMOST, 120, 120, 420, 300, SWP_SHOWWINDOW);
        SetForegroundWindow(LTarget.Handle); Application.ProcessMessages; Sleep(50);
        var LR8Exe := ExtractFileName(ParamStr(0));
        var LR8Json := MakeWp7fProfileJson('prof.wp7f.r8', 1,
          '[' + MakeWp7fControl('c-r', 'read', 'uia', True, 10, 10, 80, 40, 'human_confirm') + ',' +
          MakeWp7fControl('c-hc', 'commit', 'uia', True, 10, 10, 80, 40, 'human_confirm') + ',' +
          MakeWp7fControl('c-del', 'destructive', 'uia', True, 10, 10, 80, 40, 'human_confirm') + ']',
          1, 'client_physical_px');
        var LR8Obj := TJSONObject.ParseJSONValue(LR8Json) as TJSONObject;
        try
          LR8Obj.RemovePair('process_exe_name').Free; LR8Obj.AddPair('process_exe_name', LR8Exe);
          LR8Obj.RemovePair('window_class').Free; LR8Obj.AddPair('window_class', LOwnerId.FrameRoot.RealClass);
          LR8Obj.RemovePair('expected_w').Free; LR8Obj.AddPair('expected_w', TJSONNumber.Create(0));
          LR8Obj.RemovePair('expected_h').Free; LR8Obj.AddPair('expected_h', TJSONNumber.Create(0));
          LR8Obj.RemovePair('dpi_scale_pct').Free; LR8Obj.AddPair('dpi_scale_pct', TJSONNumber.Create(0));
          LR8Json := LR8Obj.ToJSON;
        finally LR8Obj.Free; end;
        Assert.AreEqual(Ord(gvOk), Ord(LR8Store.InstallPack(BuildWp7fPack(LR8Json, 1, 1), LR8Msg)), LR8Msg);
        var LPId: TWindowTripleIdentity := Default(TWindowTripleIdentity);
        var LPidA: DWORD; var LBufR8: array[0..255] of WideChar;
        LPId.FrameRoot := LOwnerId.FrameRoot; LPId.Content := LOwnerId.FrameRoot; LPId.ProcessExeName := LR8Exe;
        LPId.Geometry.Hwnd := LPanelA.Handle; LPId.Geometry.Tid := GetWindowThreadProcessId(LPanelA.Handle, @LPidA); LPId.Geometry.Pid := LPidA;
        LBufR8[0] := #0; var LLnA := RealGetWindowClassW(LPanelA.Handle, @LBufR8[0], Length(LBufR8));
        if LLnA > 0 then SetString(LPId.Geometry.RealClass, PWideChar(@LBufR8[0]), LLnA);
        var LR8Lease: IBoundWindowLease := nil; var LR8Err := '';
        Assert.AreEqual(Ord(wbvOk), Ord(BindWindowLease(LPId, LR8Lease, LR8Err)), LR8Err);
        var LOutA, LCliA, LVisA, LOutB, LCliB, LVisB: TRect;
        Assert.IsTrue(CaptureWindowGeometry(LPanelA.Handle, LTarget.Handle, LOutA, LCliA, LVisA, LR8Err), LR8Err);
        Assert.IsTrue(CaptureWindowGeometry(LPanelB.Handle, LTarget.Handle, LOutB, LCliB, LVisB, LR8Err), LR8Err);
        Assert.IsTrue(LCliA <> LCliB, 'sibling panels must have distinct client rects');
        var LR8Loc := TFakeLocator.Create(glkUia);
        LR8Loc.Point := Point(LCliA.Left + 40, LCliA.Top + 30); LR8Loc.Rect := Rect(LCliA.Left + 10, LCliA.Top + 10, LCliA.Left + 90, LCliA.Top + 50);
        LR8Engine.RegisterLocator(glkUia, LR8Loc); LR8Engine.SetBoundWindowLease(LR8Lease);
        LR8Engine.SetLiveWindowGateEnabled(False);
        LR8Engine.SetConfirmCallback(function(const AR: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean begin Result := True; end);
        LR8Engine.SetDestructiveConfirmCallback(function(const AR: TGuiActionRequest; const APt: TPoint; const ARect: TRect): Boolean begin Result := True; end);
        LR8Engine.SetPostVerifyHook(function(const AB: TGuiProfileBundle; const AC: TGuiControlSpec; const AE: TGuiEnvFingerprint; const APt: TPoint; out AM: string): TGuiGateVerdict begin AM := 'ok'; Result := gvOk; end);
        LR8Engine.SetEnvProvider(function(const AB: TGuiProfileBundle; out AE: TGuiEnvFingerprint; out AM: string): TGuiGateVerdict
          begin
            AE := Default(TGuiEnvFingerprint); AE.WindowHandle := LTarget.Handle; AE.FrameRootHwnd := LTarget.Handle; AE.ForegroundHwnd := LTarget.Handle;
            AE.GeometryHwnd := 0; AE.WindowRect := LOutB; AE.OuterWindowRectPx := LOutB; AE.ClientScreenRectPx := LCliB; AE.VisibleFrameRectPx := LVisB;
            AE.ProcessExeName := LR8Exe; AE.WindowClass := LOwnerId.FrameRoot.RealClass; AM := ''; Result := gvOk;
          end);
        var LR8Res := LR8Engine.CommitClick(MakeReq('r8-02-vm-c', 'prof.wp7f.r8', 'c-hc'));
        Assert.AreEqual(Ord(gvWindowNotFound), Ord(LR8Res.Verdict)); Assert.AreEqual(0, LR8Sink.MouseDownCount);
        var LR8Bind := TEhaiContextBinding.CreateVersioned('desktop', 'r8-02-vm-d', 'prof.wp7f.r8', 'c-del', LR8Exe, 'desktop.w4b', 'gui_scope_v2:x', 1);
        var LR8Human := TEhaiInteractionAction.CreateCandidate(1, 'op', eipAuthorize, LR8Bind, 0, esHuman).WithTimestampUtc(TEhaiUtc.CaptureSystemUtcNow);
        LR8Res := LR8Engine.ExecuteDestructive(MakeReq('r8-02-vm-d', 'prof.wp7f.r8', 'c-del'), LR8Human);
        Assert.AreEqual(Ord(gvWindowNotFound), Ord(LR8Res.Verdict)); Assert.AreEqual(0, LR8Sink.MouseDownCount);
        var LR8Frame: TIcsPreviewEnvFrame; var LR8Warn := False;
        Assert.IsFalse(LR8Engine.ProbeAndHoverStep(MakeReq('r8-02-vm-h', 'prof.wp7f.r8', 'c-r'), LR8Frame, LR8Res, LR8Warn));
        Assert.AreEqual(Ord(gvWindowNotFound), Ord(LR8Res.Verdict));

        // Overlapping sibling panel B over panel A rejects real OS cursor hit via BindGeometryWindow
        LPanelB.SetBounds(10, 60, 140, 120); LPanelB.BringToFront; Application.ProcessMessages;
        Assert.IsTrue(SetCursorPos(LR8Loc.Point.X, LR8Loc.Point.Y)); Sleep(40);
        var LR8State: TGuiDispatchState;
        LR8Dev.BindTargetWindow(LTarget.Handle); LR8Dev.BindGeometryWindow(LPanelA.Handle);
        Assert.AreEqual(Ord(gvUserInterrupted), Ord(LR8Dev.MoveAndLeftClickEx(LR8Loc.Point, 0, nil, LTarget.Handle, LCliA, LR8Loc.Rect, LR8State)));
        Assert.AreEqual(Ord(gdsNotDispatched), Ord(LR8State)); Assert.AreEqual(0, LR8Sink.MouseDownCount);

        // R8-05: Injected clear FOcclusionProvider with FLiveWindowGate=True now aborts at O2 before move (gvWindowOccluded)
        LPanelB.SetBounds(180, 60, 140, 120);
        LOccluder.SetBounds(580, 120, 260, 180); LOccluder.Show;
        SetWindowPos(LTarget.Handle, HWND_NOTOPMOST, 120, 120, 420, 300, SWP_SHOWWINDOW);
        SetForegroundWindow(LTarget.Handle); Application.ProcessMessages; Sleep(50);
        Assert.IsTrue(SetCursorPos(LR8Loc.Point.X, LR8Loc.Point.Y)); Sleep(40);
        LR8Engine.SetEnvProvider(nil); LR8Engine.SetLiveWindowGateEnabled(True);
        var LOccCall := 0;
        LR8Engine.SetOcclusionProvider(function(const AB: TGuiProfileBundle; const AE: TGuiEnvFingerprint): TArray<TWindowOcclusionInfo>
          begin Inc(LOccCall); if LOccCall = 2 then begin SetForegroundWindow(LOccluder.Handle); Application.ProcessMessages; Sleep(30); end; Result := nil; end);
        LR8Res := LR8Engine.CommitClick(MakeReq('r8-05-vm', 'prof.wp7f.r8', 'c-hc'));
        LR8Engine.SetOcclusionProvider(nil);
        Assert.AreEqual(2, LOccCall);
        Assert.AreEqual(Ord(gvWindowOccluded), Ord(LR8Res.Verdict));
        Assert.AreEqual(Ord(gdsNotDispatched), Ord(LR8Res.DispatchState));
        Assert.AreEqual(0, LR8Sink.MouseDownCount);
        Assert.AreEqual(UInt64(LOccluder.Handle), UInt64(GetForegroundWindow));

        // R9-01: O4-only foreground switch to non-overlapping window + direct Input.pas live foreground gate
        SetForegroundWindow(LTarget.Handle); Application.ProcessMessages; Sleep(40);
        Assert.IsTrue(SetCursorPos(LR8Loc.Point.X, LR8Loc.Point.Y)); Sleep(40);
        LOccCall := 0; LR8Sink.MouseDownCount := 0;
        LR8Engine.SetOcclusionProvider(function(const AB: TGuiProfileBundle; const AE: TGuiEnvFingerprint): TArray<TWindowOcclusionInfo>
          begin Inc(LOccCall); if LOccCall = 4 then begin SetForegroundWindow(LOccluder.Handle); Application.ProcessMessages; Sleep(30); end; Result := nil; end);
        LR8Res := LR8Engine.CommitClick(MakeReq('r9-01-o4', 'prof.wp7f.r8', 'c-hc'));
        LR8Engine.SetOcclusionProvider(nil);
        Assert.AreEqual(4, LOccCall); Assert.AreEqual(Ord(gvUserInterrupted), Ord(LR8Res.Verdict));
        Assert.AreEqual(Ord(gdsNotDispatched), Ord(LR8Res.DispatchState)); Assert.AreEqual(0, LR8Sink.MouseDownCount);
        Assert.AreEqual(UInt64(LOccluder.Handle), UInt64(GetForegroundWindow));
        SetForegroundWindow(LTarget.Handle); Application.ProcessMessages; Sleep(40);
        Assert.IsTrue(SetCursorPos(LR8Loc.Point.X, LR8Loc.Point.Y)); Sleep(40);
        LR8Dev.BindTargetWindow(LTarget.Handle); LR8Dev.BindGeometryWindow(LPanelA.Handle); LR8Dev.BindLiveForegroundGate(True);
        Assert.AreEqual(Ord(gvUserInterrupted), Ord(LR8Dev.MoveAndLeftClickEx(LR8Loc.Point, 0,
          function: Boolean begin SetForegroundWindow(LOccluder.Handle); Application.ProcessMessages; Sleep(20); Result := False; end,
          LTarget.Handle, LCliA, LR8Loc.Rect, LR8State)));
        Assert.AreEqual(Ord(gdsNotDispatched), Ord(LR8State)); Assert.AreEqual(0, LR8Sink.MouseDownCount);
        LR8Dev.BindLiveForegroundGate(False); LOccluder.Hide;

        // R9-02: Real TEdit focus in sibling LPanelB blocks post-click SendUnicodeText & PasteWithGuard
        var LEditA := TEdit.Create(LTarget); var LEditB := TEdit.Create(LTarget);
        try
          LEditA.Parent := LPanelA; LEditA.SetBounds(8, 8, 80, 24);
          LEditB.Parent := LPanelB; LEditB.SetBounds(8, 8, 80, 24);
          SetForegroundWindow(LTarget.Handle); Application.ProcessMessages; Sleep(40);
          Assert.IsTrue(SetCursorPos(LR8Loc.Point.X, LR8Loc.Point.Y)); Sleep(40);
          LEditB.SetFocus; Application.ProcessMessages;
          LR8Sink.KeyDispatchCount := 0; LR8Engine.SetLiveWindowGateEnabled(True);
          var LR9Req := MakeReq('r9-02-k1', 'prof.wp7f.r8', 'c-hc'); LR9Req.Text := 'r9-secret';
          LR8Res := LR8Engine.CommitClick(LR9Req);
          Assert.AreEqual(Ord(gvWindowOccluded), Ord(LR8Res.Verdict)); Assert.IsTrue(LR8Res.ClickDispatched);
          Assert.AreEqual(0, LR8Sink.KeyDispatchCount);
          var LR9Seq := GetClipboardSequenceNumber;
          LR9Req := MakeReq('r9-02-k2', 'prof.wp7f.r8', 'c-hc'); LR9Req.Text := 'r9-secret'; LR9Req.UseClipboardPaste := True;
          LR8Res := LR8Engine.CommitClick(LR9Req);
          Assert.AreEqual(Ord(gvWindowOccluded), Ord(LR8Res.Verdict)); Assert.IsTrue(LR8Res.ClickDispatched);
          Assert.AreEqual(0, LR8Sink.KeyDispatchCount); Assert.AreEqual(LR9Seq, GetClipboardSequenceNumber);
          LEditA.SetFocus; Application.ProcessMessages;
          Assert.AreEqual(Ord(gvOk), Ord(LR8Dev.SendUnicodeText('ok'))); Assert.IsTrue(LR8Sink.KeyDispatchCount > 0);
          // R10-01 (VM): re-entrant BindTargetWindow clearing GeometryHwnd during probe rejects sibling focus
          var LR10Probe := 0; LR8Sink.KeyDispatchCount := 0;
          LR8Dev.BindTargetWindow(LTarget.Handle); LR8Dev.BindGeometryWindow(LPanelA.Handle);
          LR8Driver.SetKeyFocusProbe(function(ATargetHwnd: HWND; out AFocusHwnd: HWND): Boolean
            begin
              Inc(LR10Probe);
              if LR10Probe = 2 then begin LR8Driver.BindTargetWindow(LTarget.Handle); AFocusHwnd := LPanelB.Handle; end
              else AFocusHwnd := LPanelA.Handle;
              Result := True;
            end);
          Assert.AreEqual(Ord(gvWindowOccluded), Ord(LR8Dev.SendUnicodeText('x')));
          Assert.AreEqual('TARGET_CHANGED_DURING_PREP', LR8Driver.LastError);
          Assert.AreEqual(0, LR8Sink.KeyDispatchCount);
          LR8Driver.SetKeyFocusProbe(nil);
        finally LEditB.Free; LEditA.Free; end;

        // R9-03 & R10-02: Live bound window rejects mismatched/case-flipped ScreenScopeKey, MonitorDpiPct, DpiScalePct, and DpiScalePct=0
        LR8Engine.SetLiveWindowGateEnabled(False);
        var LAuthScope: TScreenScopeInfo; Assert.IsTrue(CaptureScreenScope(LTarget.Handle, LAuthScope, LR8Err), LR8Err);
        var LFlipScope := '';
        for var LCh in LAuthScope.ScreenScopeKey do
          if (LCh >= 'A') and (LCh <= 'Z') then LFlipScope := LFlipScope + LowerCase(LCh)
          else if (LCh >= 'a') and (LCh <= 'z') then LFlipScope := LFlipScope + UpperCase(LCh)
          else LFlipScope := LFlipScope + LCh;
        Assert.IsTrue((LFlipScope <> LAuthScope.ScreenScopeKey) and SameText(LFlipScope, LAuthScope.ScreenScopeKey));
        var LLiveDpi := Integer(GetDpiForWindow(LTarget.Handle) * 100 div 96); if LLiveDpi <= 0 then LLiveDpi := 100;
        var LR9DpiJson := StringReplace(LR8Json, '"dpi_scale_pct":0', '"dpi_scale_pct":' + IntToStr(LLiveDpi + 25), []);
        LR9DpiJson := StringReplace(LR9DpiJson, 'prof.wp7f.r8', 'prof.wp7f.r9dpi', []);
        Assert.AreEqual(Ord(gvOk), Ord(LR8Store.InstallPack(BuildWp7fPack(LR9DpiJson, 1, 1), LR8Msg)), LR8Msg);
        var LBadScope := 'FAKE-SCOPE'; var LBadMonDpi := 0; var LBadDpi := 0;
        LR8Engine.SetEnvProvider(function(const AB: TGuiProfileBundle; out AE: TGuiEnvFingerprint; out AM: string): TGuiGateVerdict
          begin
            AE := Default(TGuiEnvFingerprint); AE.WindowHandle := LTarget.Handle; AE.FrameRootHwnd := LTarget.Handle; AE.ForegroundHwnd := LTarget.Handle;
            AE.GeometryHwnd := LPanelA.Handle; AE.WindowRect := LOutA; AE.OuterWindowRectPx := LOutA; AE.ClientScreenRectPx := LCliA; AE.VisibleFrameRectPx := LVisA;
            AE.ProcessExeName := LR8Exe; AE.WindowClass := LOwnerId.FrameRoot.RealClass;
            AE.ScreenScopeKey := LBadScope; AE.MonitorDpiPct := LBadMonDpi; AE.DpiScalePct := LBadDpi; AM := ''; Result := gvOk;
          end);
        LR8Res := LR8Engine.CommitClick(MakeReq('r9-03-s', 'prof.wp7f.r8', 'c-hc')); Assert.AreEqual(Ord(gvWindowNotFound), Ord(LR8Res.Verdict));
        LBadScope := LFlipScope;
        LR8Res := LR8Engine.CommitClick(MakeReq('r10-02-c', 'prof.wp7f.r8', 'c-hc')); Assert.AreEqual(Ord(gvWindowNotFound), Ord(LR8Res.Verdict));
        LBadScope := ''; LBadMonDpi := 999;
        LR8Res := LR8Engine.CommitClick(MakeReq('r9-03-m', 'prof.wp7f.r8', 'c-hc')); Assert.AreEqual(Ord(gvWindowNotFound), Ord(LR8Res.Verdict));
        LBadMonDpi := 0; LBadDpi := 999;
        LR8Res := LR8Engine.CommitClick(MakeReq('r9-03-d', 'prof.wp7f.r8', 'c-hc')); Assert.AreEqual(Ord(gvWindowNotFound), Ord(LR8Res.Verdict));
        LBadDpi := 0;
        LR8Res := LR8Engine.CommitClick(MakeReq('r9-03-d0', 'prof.wp7f.r9dpi', 'c-hc')); Assert.AreEqual(Ord(gvWindowSizeOrDpiMismatch), Ord(LR8Res.Verdict));

        // R10-04: O4 shifts LPanelA while cursor remains over shifted LPanelA & foreground stays LTarget -> zero DOWN
        LR8Engine.SetEnvProvider(nil); LR8Engine.SetLiveWindowGateEnabled(True);
        SetForegroundWindow(LTarget.Handle); Application.ProcessMessages; Sleep(40);
        Assert.IsTrue(SetCursorPos(LR8Loc.Point.X, LR8Loc.Point.Y)); Sleep(40);
        LOccCall := 0; LR8Sink.MouseDownCount := 0;
        LR8Engine.SetOcclusionProvider(function(const AB: TGuiProfileBundle; const AE: TGuiEnvFingerprint): TArray<TWindowOcclusionInfo>
          begin Inc(LOccCall); if LOccCall = 4 then begin LPanelA.Left := LPanelA.Left + 8; Application.ProcessMessages; Sleep(20); end; Result := nil; end);
        LR8Res := LR8Engine.CommitClick(MakeReq('r10-04-o4', 'prof.wp7f.r8', 'c-hc'));
        LR8Engine.SetOcclusionProvider(nil); LPanelA.Left := 10; Application.ProcessMessages;
        Assert.AreEqual(4, LOccCall); Assert.AreEqual(Ord(gvUserInterrupted), Ord(LR8Res.Verdict));
        Assert.AreEqual(Ord(gdsNotDispatched), Ord(LR8Res.DispatchState)); Assert.AreEqual(0, LR8Sink.MouseDownCount);

        // R11-02: Unbound live window with only WindowRect set rejects O4 outer-rect shift
        var LOutT, LCliT, LVisT, LSavedRect: TRect; var LSavedPt: TPoint;
        Assert.IsTrue(CaptureWindowGeometry(LTarget.Handle, LTarget.Handle, LOutT, LCliT, LVisT, LR8Err), LR8Err);
        LSavedPt := LR8Loc.Point; LSavedRect := LR8Loc.Rect;
        LR8Loc.Rect := Rect(LOutT.Left + 10, LOutT.Top + 10, LOutT.Left + 90, LOutT.Top + 50);
        LR8Loc.Point := Point(LOutT.Left + 50, LOutT.Top + 30);
        LR8Engine.SetBoundWindowLease(nil);
        LR8Engine.SetEnvProvider(function(const AB: TGuiProfileBundle; out AE: TGuiEnvFingerprint; out AM: string): TGuiGateVerdict
          begin
            AE := Default(TGuiEnvFingerprint); AE.WindowHandle := LTarget.Handle; AE.FrameRootHwnd := LTarget.Handle; AE.ForegroundHwnd := LTarget.Handle;
            AE.WindowRect := LOutT; AE.ProcessExeName := LR8Exe; AE.WindowClass := LOwnerId.FrameRoot.RealClass; AM := ''; Result := gvOk;
          end);
        SetForegroundWindow(LTarget.Handle); Application.ProcessMessages; Sleep(40);
        Assert.IsTrue(SetCursorPos(LR8Loc.Point.X, LR8Loc.Point.Y)); Sleep(40);
        LOccCall := 0; LR8Sink.MouseDownCount := 0;
        LR8Engine.SetOcclusionProvider(function(const AB: TGuiProfileBundle; const AE: TGuiEnvFingerprint): TArray<TWindowOcclusionInfo>
          begin Inc(LOccCall); if LOccCall = 4 then begin LTarget.Left := LTarget.Left + 8; Application.ProcessMessages; Sleep(20); end; Result := nil; end);
        LR8Res := LR8Engine.CommitClick(MakeReq('r11-02-o4', 'prof.wp7f.r8', 'c-hc'));
        LR8Engine.SetOcclusionProvider(nil); LR8Engine.SetEnvProvider(nil); LR8Engine.SetBoundWindowLease(LR8Lease);
        LR8Loc.Point := LSavedPt; LR8Loc.Rect := LSavedRect; LTarget.Left := 120; Application.ProcessMessages;
        Assert.AreEqual(4, LOccCall, LR8Res.Message); Assert.AreEqual(Ord(gvUserInterrupted), Ord(LR8Res.Verdict), LR8Res.Message);
        Assert.AreEqual(Ord(gdsNotDispatched), Ord(LR8Res.DispatchState)); Assert.AreEqual(0, LR8Sink.MouseDownCount);

        // R9-07 & R10-07: LPanelA moved during bind rejects hover; overlapping LPanelB without moving LPanelA also rejects hover
        var LR9HoverMock := TWp7fShiftHoverDevice.Create(procedure begin LPanelA.Left := LPanelA.Left + 12; Application.ProcessMessages; end);
        var LR9HoverIntf: IDesktopInputDevice := LR9HoverMock;
        var LR9HoverEng := TGuiActionEngine.Create(LR8Store, LR9HoverIntf);
        try
          LR9HoverEng.RegisterLocator(glkUia, LR8Loc); LR9HoverEng.SetBoundWindowLease(LR8Lease);
          LR9HoverEng.SetLiveWindowGateEnabled(False);
          Assert.IsFalse(LR9HoverEng.ProbeAndHoverStep(MakeReq('r9-07-h', 'prof.wp7f.r8', 'c-r'), LR8Frame, LR8Res, LR8Warn));
          Assert.AreEqual(Ord(gvContextChangedAfterConfirm), Ord(LR8Res.Verdict)); Assert.AreEqual(0, LR9HoverMock.HoverCalls);
          LPanelA.Left := 10; LR9HoverMock.OnBind := nil;
          LPanelB.SetBounds(10, 60, 140, 120); LPanelB.BringToFront; Application.ProcessMessages;
          Assert.IsFalse(LR9HoverEng.ProbeAndHoverStep(MakeReq('r10-07-ov', 'prof.wp7f.r8', 'c-r'), LR8Frame, LR8Res, LR8Warn));
          Assert.AreEqual(Ord(gvWindowOccluded), Ord(LR8Res.Verdict)); Assert.AreEqual(0, LR9HoverMock.HoverCalls);
        finally LR9HoverEng.Free; LR9HoverIntf := nil; LPanelB.SetBounds(180, 60, 140, 120); LPanelA.Left := 10; Application.ProcessMessages; end;
        LR8Engine.SetEnvProvider(nil);
      finally
        LR8Engine.Free; LR8DevIntf := nil; LR8Driver.Free; LR8Focus.Free;
        LPanelB.Free; LPanelA.Free; LR8Store.Free;
        if TDirectory.Exists(LR8Dir) then TDirectory.Delete(LR8Dir, True);
      end;

      WriteRawStdOut(Format('[WP7F-VM-SUMMARY] s=%d occ_ms_n%d=%.2f/%.2f/%.2f cloak=0x%x/0x%x/%d clip_seq_ok=%d r3_03=ok r3_04=ok r4_06=ok r5_01=ok r5_04=ok r8_02=ok r8_05=ok r9_01=ok r9_02=ok r9_03=ok r9_07=ok r10_01=ok r10_02=ok r10_04=ok r10_07=ok r11_02=ok',
        [CurrentProcessSessionId, CN, PercentileMs(LSamplesOcc, 0.50),
         PercentileMs(LSamplesOcc, 0.95), PercentileMs(LSamplesOcc, 0.99),
         Cardinal(LSetHr), Cardinal(LGetHr), LCloaked, LClipSeqOk]));
    finally
      LBar.Free;
      LDev.Free;
      LDriver.Free;
      LFocus.Free;
      LUnfocused.Free;
      LOccluder.Free;
      LTarget.Free;
    end;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDesktopWp7f);

end.
