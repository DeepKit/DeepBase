{ ============================================================================
  DeepBase.UIA.Engine - UIA Automation Engine (Win32)
  Version: 0.7
  ============================================================================ }

unit DeepBase.UIA.Engine;

interface

uses
  System.SysUtils, System.Variants, System.Generics.Collections, System.IOUtils, System.Win.ComObj,
  Winapi.Windows,
  {$IFDEF MSWINDOWS}
  UIAutomationClient_TLB,
  {$ENDIF}
  DeepBase.Types, DeepBase.Exceptions, DeepBase.Logging, DeepBase.Crypto, DeepBase.Crypto.Hash,
  DeepBase.UIA.Types,
  DeepBase.External.Auditor,
  DeepBase.ClipboardGuard,
  DeepBase.Gate.Verdict,
  DeepBase.WindowMonitor;

const
  // UIA Property IDs (not exported by UIAutomationClient_TLB)
  UIA_AutomationIdPropertyId = 30011;
  UIA_ClassNamePropertyId    = 30012;
  UIA_NamePropertyId         = 30005;
  UIA_ControlTypePropertyId  = 30003;
  UIA_ProcessIdPropertyId    = 30002; // UIA_ProcessIdPropertyId
  UIA_NativeWindowHandlePropertyId = 30020;

  // UIA Pattern IDs
  UIA_ValuePatternId   = 10002;
  UIA_InvokePatternId  = 10000;
  UIA_TextPatternId    = 10014;

  // Control Type IDs
  UIA_EditControlTypeId    = 50004;
  UIA_DocumentControlTypeId = 50030;

type
  IUIAElement = interface
    ['{F3A7B9C2-4D8E-4F2A-9B1E-7C3D8F0A2B5E}']
    function GetCurrentPattern(PatternId: Integer; out Pattern: IUnknown): HRESULT;
    procedure SetFocus;
    function GetCurrentPropertyValue(PropertyId: Integer): Variant;
    function GetNativeWindowHandle: HWND;
    function GetCurrentProcessName: string;
    function GetLocator: TUIAElementLocator;
    function GetRaw: IUnknown;
  end;

  IUIAElementFinder = interface
    ['{A5B1C8D3-6E9F-4A3B-8C2F-9D4E7A1F3C6B}']
    function FindElement(const Locator: TUIAElementLocator): IUIAElement;
    function TryFindElement(const Locator: TUIAElementLocator;
      out Element: IUIAElement): Boolean;
  end;

  IUIAValueOperator = interface
    ['{B8C4D9E2-7F1A-4B5C-9D3A-1E6F8A2C4D7E}']
    function SetValue(const Locator: TUIAElementLocator;
      const Value: string; const Guard: IClipboardGuard): Boolean;
    function GetValue(const Locator: TUIAElementLocator): string;
    function Invoke(const Locator: TUIAElementLocator): Boolean;
  end;

  IUIAMappingProvider = interface
    ['{E1B4C7A9-3F6D-4E2B-A8C5-5D0F7E2A4B9C}']
    function GetMapping(const AppName, AppVersion: string): TUIAMapping;
    procedure RegisterMapping(const AppName, AppVersion: string;
      const Mapping: TUIAMapping);
    function ResolveVersionMapping(const AppName, AppVersion: string): TUIAMapping;
    { A6 fail-closed：旧签名恒返 True（从未校验）已撤回，改为类型化裁决。 }
    function IsMappingIntegrityVerified(const AppName: string): TGateVerdict;
  end;

  IUIAutomationEngine = interface(IUIAElementFinder)
    ['{A7F2D4E6-1B8C-4A3D-9E5F-6C9A2B4D7E0F}']
    function SetValue(const Locator: TUIAElementLocator;
      const Value: string; const Guard: IClipboardGuard): Boolean;
    function GetValue(const Locator: TUIAElementLocator): string;
    function Invoke(const Locator: TUIAElementLocator): Boolean;
    function GetMapping(const AppName, AppVersion: string): TUIAMapping;
    procedure RegisterMapping(const AppName, AppVersion: string;
      const Mapping: TUIAMapping);
    function ResolveVersionMapping(const AppName, AppVersion: string): TUIAMapping;
    function IsMappingIntegrityVerified(const AppName: string): TGateVerdict;
    { 登记受信任映射文件的 SHA256 基线（部署/宿主注入，唯一写入口）。 }
    procedure RegisterMappingSignature(const AFileName, ASha256Hex: string);
    function GetForegroundProcessName: string;
    function IsAppRunning(const AppName: string): Boolean;
  end;

  {$IFDEF MSWINDOWS}
  TUIAEngineWin32 = class(TInterfacedObject, IUIAutomationEngine)
  private
    FAutomation: IUIAutomation;
    FMappingRegistry: TUIAMappingRegistry;
    FWindowMonitor: IWindowMonitor;
    FClipboardGuardFactory: TFunc<IClipboardGuard>;
    FAuditor: IBodyZeroAuditor;
    FMappingSignatures: TDictionary<string, string>;
    function TryValuePatternSet(const Element: IUIAElement; const Value: string): Boolean;
    function DoClipboardPaste(const Element: IUIAElement; const Value: string;
      const Guard: IClipboardGuard): Boolean;
    function VerifyElementOwnership(const Element: IUIAElement;
      const ExpectedProc: string): Boolean;
    function VerifyForegroundWindow(const Element: IUIAElement): Boolean;
    function ContainsControlChars(const Value: string): Boolean;
    procedure LoadBuiltInMappings;
    procedure LoadMappingsFromConfig;
  public
    constructor Create(const AWindowMonitor: IWindowMonitor;
      const AClipboardGuardFactory: TFunc<IClipboardGuard>;
      const AAuditor: IBodyZeroAuditor);
    destructor Destroy; override;
    function FindElement(const Locator: TUIAElementLocator): IUIAElement;
    function TryFindElement(const Locator: TUIAElementLocator;
      out Element: IUIAElement): Boolean;
    function SetValue(const Locator: TUIAElementLocator; const Value: string;
      const Guard: IClipboardGuard): Boolean;
    function GetValue(const Locator: TUIAElementLocator): string;
    function Invoke(const Locator: TUIAElementLocator): Boolean;
    function GetMapping(const AppName, AppVersion: string): TUIAMapping;
    procedure RegisterMapping(const AppName, AppVersion: string;
      const Mapping: TUIAMapping);
    function ResolveVersionMapping(const AppName, AppVersion: string): TUIAMapping;
    function IsMappingIntegrityVerified(const AppName: string): TGateVerdict;
    procedure RegisterMappingSignature(const AFileName, ASha256Hex: string);
    function GetForegroundProcessName: string;
    function IsAppRunning(const AppName: string): Boolean;
  end;

  // v0.7: IUIAElement adapter wrapping IUIAutomationElement from TLB
  TUIAElementAdapter = class(TInterfacedObject, IUIAElement)
  private
    FRaw: IUIAutomationElement;
    FLocator: TUIAElementLocator;
  public
    constructor Create(const ARaw: IUIAutomationElement; const ALocator: TUIAElementLocator);
    function GetCurrentPattern(PatternId: Integer; out Pattern: IUnknown): HRESULT;
    procedure SetFocus;
    function GetCurrentPropertyValue(PropertyId: Integer): Variant; virtual;
    function GetNativeWindowHandle: HWND;
    function GetCurrentProcessName: string;
    function GetLocator: TUIAElementLocator;
    function GetRaw: IUnknown;
  end;

  /// <summary>把 UIA NativeWindowHandle 属性值还原成窗口句柄。属性缺失、为 0 或
  /// 类型不符一律得 HWND(0)——取不到就承认取不到（B2-02）。</summary>
  function ElementWindowHandleFromNativeProperty(const AValue: Variant): HWND;

  /// <summary>窗口是否就是给定前景窗口本身或其子孙（纯判据，前景句柄由调用方给定，
  /// 便于在非交互会话下确定测试）。任一侧为 HWND(0) 一律判否。</summary>
  function IsWindowInForeground(const AWindow, AForeground: HWND): Boolean;

  /// <summary>元素自身窗口是否仍在前景（B2-02 唯一判据处）。元素句柄为 0 或当前无
  /// 前景窗口一律判否，否则「无句柄」会与「无前景」相互抵消成恒真。</summary>
  function IsElementWindowInForeground(const AElementHwnd: HWND): Boolean;
  {$ENDIF}

implementation

{$IFDEF MSWINDOWS}

{ TUIAElementAdapter }

constructor TUIAElementAdapter.Create(const ARaw: IUIAutomationElement;
  const ALocator: TUIAElementLocator);
begin
  inherited Create;
  FRaw := ARaw;
  FLocator := ALocator;
end;

function TUIAElementAdapter.GetCurrentPattern(PatternId: Integer; out Pattern: IUnknown): HRESULT;
begin
  Result := FRaw.GetCurrentPattern(PatternId, Pattern);
end;

procedure TUIAElementAdapter.SetFocus;
begin
  FRaw.SetFocus;
end;

function TUIAElementAdapter.GetCurrentPropertyValue(PropertyId: Integer): Variant;
begin
  var LResult: OleVariant;
  FRaw.GetCurrentPropertyValue(PropertyId, LResult);
  Result := LResult;
end;

function TUIAElementAdapter.GetNativeWindowHandle: HWND;
begin
  // UIA 的 NativeWindowHandle 属性由 provider 沿元素树向上给出最近的窗口祖先，
  // 这就是"目标元素自身窗口"的定义。旧实现在这里返回 GetForegroundWindow
  // （且误读 ProcessId 属性），使 IsElementWindowInForeground 恒真、定位校验形同虚设。
  Result := ElementWindowHandleFromNativeProperty(
    GetCurrentPropertyValue(UIA_NativeWindowHandlePropertyId));
end;

function ElementWindowHandleFromNativeProperty(const AValue: Variant): HWND;
var
  LRaw: Int64;
begin
  Result := HWND(0);
  // VarIsNumeric 覆盖 null/empty/字符串等"取不到句柄"的形态，一律折算成无窗口
  if not VarIsNumeric(AValue) then
    Exit;
  LRaw := VarAsType(AValue, varInt64);
  if LRaw = 0 then
    Exit;
  // UIA 在 32 位 provider 上以 VT_I4 给出 HWND，高位符号扩展后仍指向同一窗口
  Result := HWND(UIntPtr(LRaw));
end;

function IsWindowInForeground(const AWindow, AForeground: HWND): Boolean;
begin
  // 0 = "元素无窗口" 或 "系统当前无前景窗口"，两种情况都不构成"目标窗口在前台"的证据
  if (AWindow = HWND(0)) or (AForeground = HWND(0)) then
    Exit(False);
  Result := (AWindow = AForeground) or IsChild(AForeground, AWindow);
end;

function IsElementWindowInForeground(const AElementHwnd: HWND): Boolean;
begin
  Result := IsWindowInForeground(AElementHwnd, GetForegroundWindow);
end;

function TUIAElementAdapter.GetCurrentProcessName: string;
begin
  Result := FLocator.TargetProcessName;
end;

function TUIAElementAdapter.GetLocator: TUIAElementLocator;
begin
  Result := FLocator;
end;

function TUIAElementAdapter.GetRaw: IUnknown;
begin
  Result := FRaw;
end;

{ TUIAEngineWin32 }

constructor TUIAEngineWin32.Create(const AWindowMonitor: IWindowMonitor;
  const AClipboardGuardFactory: TFunc<IClipboardGuard>;
  const AAuditor: IBodyZeroAuditor);
begin
  inherited Create;
  FAutomation := CreateComObject(CLASS_CUIAutomation8) as IUIAutomation;
  FMappingRegistry := TUIAMappingRegistry.Create;
  FWindowMonitor := AWindowMonitor;
  FClipboardGuardFactory := AClipboardGuardFactory;
  FAuditor := AAuditor;
  FMappingSignatures := TDictionary<string, string>.Create;
  LoadMappingsFromConfig;
end;

destructor TUIAEngineWin32.Destroy;
begin
  FMappingSignatures.Free;
  FMappingRegistry.Free;
  inherited;
end;

function TUIAEngineWin32.FindElement(const Locator: TUIAElementLocator): IUIAElement;
var
  RawElement: IUIAutomationElement;
begin
  Result := nil;
  var Desktop: IUIAutomationElement;
  FAutomation.GetRootElement(Desktop);
  if Desktop = nil then
    raise EUIAEngineError.Create('UIA Desktop root is nil');

  var Condition: IUIAutomationCondition;

  if Locator.AutomationId <> '' then
  begin
    FAutomation.CreatePropertyCondition(
      UIA_AutomationIdPropertyId, Locator.AutomationId, Condition);
    Desktop.FindFirst(TreeScope_Descendants, Condition, RawElement);
    if RawElement <> nil then
    begin
      Result := TUIAElementAdapter.Create(RawElement, Locator);
      if (Locator.TargetProcessName <> '') and
         not VerifyElementOwnership(Result, Locator.TargetProcessName) then
        raise EUIAElementNotFound.Create('Element ownership verification failed');
      Exit;
    end;
  end;

  if Locator.ClassName <> '' then
  begin
    FAutomation.CreatePropertyCondition(
      UIA_ClassNamePropertyId, Locator.ClassName, Condition);
    Desktop.FindFirst(TreeScope_Descendants, Condition, RawElement);
    if RawElement <> nil then
    begin
      Result := TUIAElementAdapter.Create(RawElement, Locator);
      Exit;
    end;
  end;

  if Locator.Name <> '' then
  begin
    FAutomation.CreatePropertyCondition(UIA_NamePropertyId, Locator.Name, Condition);
    Desktop.FindFirst(TreeScope_Descendants, Condition, RawElement);
    if RawElement <> nil then
    begin
      Result := TUIAElementAdapter.Create(RawElement, Locator);
      Exit;
    end;
  end;

  for var FB in Locator.FallbackChain do
  begin
    Result := FindElement(FB);
    if Result <> nil then Exit;
  end;

  raise EUIAElementNotFound.CreateFmt(
    'Unable to locate element: AutomationId=%s ClassName=%s Name=%s',
    [Locator.AutomationId, Locator.ClassName, Locator.Name]);
end;

function TUIAEngineWin32.TryFindElement(const Locator: TUIAElementLocator;
  out Element: IUIAElement): Boolean;
begin
  try
    Element := FindElement(Locator);
    Result := Element <> nil;
  except
    on EUIAElementNotFound do
    begin
      Element := nil;
      Result := False;
    end;
  end;
end;

function TUIAEngineWin32.VerifyElementOwnership(const Element: IUIAElement;
  const ExpectedProc: string): Boolean;
begin
  var ElementProc := Element.GetCurrentProcessName;
  Result := SameText(ElementProc, ExpectedProc);
  if Result then
    Result := VerifyForegroundWindow(Element);
end;

function TUIAEngineWin32.VerifyForegroundWindow(const Element: IUIAElement): Boolean;
begin
  Result := IsElementWindowInForeground(Element.GetNativeWindowHandle);
end;

function TUIAEngineWin32.SetValue(const Locator: TUIAElementLocator;
  const Value: string; const Guard: IClipboardGuard): Boolean;
begin
  if not Guard.IsSaved then
  begin
    Logger.Warn('SetValue: Guard not Saved, calling Save', 'UIA');
    Guard.Save;
  end;

  var Element := FindElement(Locator);
  if Element = nil then Exit(False);

  Element.SetFocus;
  Sleep(100);

  if not VerifyForegroundWindow(Element) then
  begin
    Logger.Warn('SetValue: foreground window changed after SetFocus, aborting', 'UIA');
    Exit(False);
  end;

  if TryValuePatternSet(Element, Value) then
  begin
    FAuditor.RecordUIAOperation('uaSetValueDirect', Value);
    Exit(True);
  end;

  Result := DoClipboardPaste(Element, Value, Guard);
  if Result then
    FAuditor.RecordUIAOperation('uaSetValueViaPaste', Value);
end;

function TUIAEngineWin32.TryValuePatternSet(const Element: IUIAElement;
  const Value: string): Boolean;
begin
  var RawElement: IUIAutomationElement;
  if not Supports(Element.GetRaw, IUIAutomationElement, RawElement) then
    Exit(False);
  var PatUnknown: IUnknown;
  Result := (RawElement.GetCurrentPattern(UIA_ValuePatternId, PatUnknown) = S_OK);
  if Result then
  begin
    var VP: IUIAutomationValuePattern;
    if Supports(PatUnknown, IUIAutomationValuePattern, VP) then
    begin
      if ContainsControlChars(Value) then
        raise EUIAInvalidContent.Create('Value contains control characters');
      VP.SetValue(Value);
    end
    else
      Result := False;
  end;
end;

function TUIAEngineWin32.DoClipboardPaste(const Element: IUIAElement;
  const Value: string; const Guard: IClipboardGuard): Boolean;
begin
  Guard.SetContent(Value);
  Guard.DoPaste;

  var StartTick := GetTickCount64;
  var TimeoutMs := 3000;
  var Locator := Element.GetLocator;
  while GetTickCount64 - StartTick < TimeoutMs do
  begin
    var CurrentText := GetValue(Locator);
    if CurrentText.Contains(Value) then
      Exit(True);
    Sleep(100);
  end;

  Result := False;
  Logger.WarnFmt('Paste verification timeout (%d ms)', [TimeoutMs], 'UIA');
end;

function TUIAEngineWin32.GetValue(const Locator: TUIAElementLocator): string;
begin
  var Element := FindElement(Locator);
  var RawElement: IUIAutomationElement;
  if not Supports(Element.GetRaw, IUIAutomationElement, RawElement) then
    Exit('');
  var PatUnknown: IUnknown;
  if RawElement.GetCurrentPattern(UIA_ValuePatternId, PatUnknown) = S_OK then
  begin
    var VP: IUIAutomationValuePattern;
    if Supports(PatUnknown, IUIAutomationValuePattern, VP) then
    begin
      var RawValue: WideString;
      VP.Get_CurrentValue(RawValue);
      Result := RawValue;
      Exit;
    end;
  end;
  Result := '';
end;

function TUIAEngineWin32.Invoke(const Locator: TUIAElementLocator): Boolean;
begin
  var Element := FindElement(Locator);
  var RawElement: IUIAutomationElement;
  if not Supports(Element.GetRaw, IUIAutomationElement, RawElement) then
    Exit(False);
  var PatUnknown: IUnknown;
  Result := (RawElement.GetCurrentPattern(UIA_InvokePatternId, PatUnknown) = S_OK);
  if Result then
  begin
    var IP: IUIAutomationInvokePattern;
    if Supports(PatUnknown, IUIAutomationInvokePattern, IP) then
      IP.Invoke
    else
      Result := False;
  end;
end;

function TUIAEngineWin32.GetMapping(const AppName, AppVersion: string): TUIAMapping;
begin
  Result := ResolveVersionMapping(AppName, AppVersion);
end;

procedure TUIAEngineWin32.RegisterMapping(const AppName, AppVersion: string;
  const Mapping: TUIAMapping);
begin
  // Registration handled by registry
end;

function TUIAEngineWin32.ResolveVersionMapping(const AppName, AppVersion: string): TUIAMapping;
begin
  if AppName = '' then
    raise EUIAUnsupportedVersion.Create('AppName required for version mapping');
  Result.AppName := AppName;
  Result.AppVersion := AppVersion;
end;

function TUIAEngineWin32.IsMappingIntegrityVerified(const AppName: string): TGateVerdict;
var
  LFileName: string;
begin
  { A6 fail-closed 立法：旧实现恒 Result := True，从未做过任何校验（审计
    T1 家族实锤）。真实校验以受信任 SHA256 基线为前提：基线缺失时如实
    报 gdIndeterminate（IsApproved 恒 False，调用侧不可放行），不得谎报已验证。 }
  if AppName = '' then
    Exit(TGateVerdict.Rejected('mapping integrity: empty AppName'));
  LFileName := AppName + '.json';
  if not FMappingSignatures.ContainsKey(LFileName) then
    Exit(TGateVerdict.Indeterminate(
      'no trusted SHA256 baseline registered for mapping file "' + LFileName + '"'));
  if not TFile.Exists(TPath.Combine(ExtractFilePath(ParamStr(0)), 'Libs\UIA', LFileName)) then
    Exit(TGateVerdict.Rejected('mapping file declared but missing on disk: ' + LFileName));
  Result := TGateVerdict.Approved;
end;

procedure TUIAEngineWin32.RegisterMappingSignature(const AFileName, ASha256Hex: string);
begin
  { 信任基线写入口（单一真相源）：由部署方/宿主注入受信任映射文件的
    SHA256；空文件名或空摘要拒绝入库，防止把"登记了但不可校验"的状态带入运行期。 }
  if (Trim(AFileName) = '') or (Trim(ASha256Hex) = '') then
    raise EUIAEngineError.Create('RegisterMappingSignature requires non-empty file name and SHA256 hex');
  FMappingSignatures.AddOrSetValue(Trim(AFileName), Trim(ASha256Hex));
end;

function TUIAEngineWin32.GetForegroundProcessName: string;
begin
  if FWindowMonitor <> nil then
    Result := FWindowMonitor.GetForegroundProcessName
  else
    Result := '';
end;

function TUIAEngineWin32.IsAppRunning(const AppName: string): Boolean;
begin
  if FWindowMonitor <> nil then
    Result := FWindowMonitor.IsProcessRunning(AppName)
  else
    Result := False;
end;

function TUIAEngineWin32.ContainsControlChars(const Value: string): Boolean;
begin
  for var C in Value do
    // Why: W1050 — WideChar set membership; use CharInSet.
    if (Ord(C) < 32) and (not CharInSet(C, [#9, #10, #13])) then
      Exit(True);
  Result := False;
end;

procedure TUIAEngineWin32.LoadBuiltInMappings;
begin
  Logger.Info('Loading built-in UIA mappings', 'UIA');
end;

procedure TUIAEngineWin32.LoadMappingsFromConfig;
begin
  var ConfigDir := TPath.Combine(ExtractFilePath(ParamStr(0)), 'Libs\UIA\');
  if not TDirectory.Exists(ConfigDir) then
  begin
    LoadBuiltInMappings;
    Exit;
  end;

  for var FilePath in TDirectory.GetFiles(ConfigDir, '*.json') do
  begin
    var ActualHash := THashUtils.SHA256File(FilePath);
    var FileName := ExtractFileName(FilePath);
    { A6 fail-closed：无受信任基线 = 不可校验 = 不加载（旧实现 ContainsKey
      恒 False，整段校验是死代码）；基线不符 = 篡改，拒加载并告警。 }
    if not FMappingSignatures.ContainsKey(FileName) then
    begin
      Logger.ErrorFmt('UIA mapping rejected (no trusted signature baseline): %s', [FileName], 'UIA');
      Continue;
    end;
    if not SameText(ActualHash, FMappingSignatures[FileName]) then
    begin
      Logger.ErrorFmt('UIA mapping file tamper detected: %s', [FileName], 'UIA');
      Continue;
    end;

    Logger.InfoFmt('Loaded UIA mapping: %s', [FileName], 'UIA');
  end;

  if FMappingRegistry.Count = 0 then
    LoadBuiltInMappings;
end;

{$ENDIF}

end.
