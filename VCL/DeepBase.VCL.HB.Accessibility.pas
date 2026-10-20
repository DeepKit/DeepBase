{ ============================================================================
  DeepBase.VCL.HB.Accessibility - UI Automation Providers & Keyboard Baseline
  
  Version: 1.0 (Delphi 13.1 on Win64 / VCL)
  Description: Native UI Automation (UIA) providers and accessibility utilities
               adhering to US-10 requirements:
               - IRawElementProviderSimple base implementation
               - Pattern providers: RangeValue (Splitter), Invoke, Toggle, SelectionItem
               - UI thread scheduling and subscription lifecycle
               - WCAG AA contrast ratio verification (>= 4.5:1 text, >= 3.0:1 focus)
  Thread Safety: Main UI thread.
  ============================================================================ }

unit DeepBase.VCL.HB.Accessibility;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.ActiveX,
  Winapi.UIAutomation,
  System.SysUtils,
  System.Classes,
  System.UITypes,
  System.Variants,
  System.Math,
  Vcl.Controls,
  DeepBase.HB.Core;

// Contrast & Accessibility Math Helpers
function CalculateRelativeLuminance(AColor: TAlphaColor): Double;
function CalculateContrastRatio(AColor1, AColor2: TAlphaColor): Double;
function IsWCAG2AAMet(ATextColor, ABgColor: TAlphaColor; AIsLargeText: Boolean = False): Boolean;

type
  /// <summary>
  /// Host interface implemented by VCL controls that manage automation provider lifetimes.
  /// </summary>
  IHbAutomationHost = interface
    ['{84C5110E-044A-4835-B5A1-94F1286C325B}']
    procedure RegisterProvider(AProvider: TObject);
    procedure UnregisterProvider(AProvider: TObject);
    function GetAutomationProvider: IRawElementProviderSimple;
  end;

  /// <summary>
  /// Host interface implemented by Grid controls for cell automation access.
  /// SetCellText must go through the same read-only/validation/commit gate as
  /// ordinary editing and return the failure HRESULT instead of a fake success.
  /// </summary>
  IHbGridCellHost = interface
    ['{B910A9D2-3E8C-4D7F-8E5A-6F2A7B8C9D0F}']
    function GetCellText(ARow, ACol: Integer): string;
    function SetCellText(ARow, ACol: Integer; const AValue: string): HResult;
    function IsCellReadOnly(ARow, ACol: Integer): Boolean;
  end;

  THbControlObserver = class(TComponent)
  private
    FProvider: Pointer;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  end;

  /// <summary>
  /// Base RawElementProvider implementation for VCL controls.
  /// </summary>
  THbBaseAutomationProvider = class(TInterfacedObject, IRawElementProviderSimple)
  private
    FControl: TWinControl;
    FObserver: THbControlObserver;
    FName: string;
    FControlType: Integer;
  protected
    // IRawElementProviderSimple methods
    function get_ProviderOptions(out pRetVal: ProviderOptions): HRESULT; stdcall;
    function GetPatternProvider(patternId: UIA_PATTERN_ID; out pRetVal: IUnknown): HRESULT; virtual; stdcall;
    function GetPropertyValue(propertyId: UIA_PROPERTY_ID; out pRetVal: OleVariant): HRESULT; virtual; stdcall;
    function get_HostRawElementProvider(out pRetVal: IRawElementProviderSimple): HRESULT; stdcall;

    property Control: TWinControl read FControl;
  public
    constructor Create(AControl: TWinControl; const AName: string; AControlType: Integer);
    destructor Destroy; override;
    procedure Disconnect; virtual;

    property Name: string read FName write FName;
    property ControlType: Integer read FControlType write FControlType;
  end;

  /// <summary>
  /// UIA Provider for Splitters implementing RangeValuePattern.
  /// </summary>
  THbSplitterAutomationProvider = class(THbBaseAutomationProvider, IRangeValueProvider)
  private
    FGetValueFunc: TFunc<Double>;
    FSetValueProc: TProc<Double>;
    FGetMinFunc: TFunc<Double>;
    FGetMaxFunc: TFunc<Double>;
    FGetStepFunc: TFunc<Double>;
  protected
    // IRawElementProviderSimple overrides
    function GetPatternProvider(patternId: UIA_PATTERN_ID; out pRetVal: IUnknown): HRESULT; override; stdcall;
    function GetPropertyValue(propertyId: UIA_PROPERTY_ID; out pRetVal: OleVariant): HRESULT; override; stdcall;
  public
    // IRangeValueProvider methods
    function SetValue(val: Double): HRESULT; stdcall;
    function get_Value(out pRetVal: Double): HRESULT; stdcall;
    function get_IsReadOnly(out pRetVal: BOOL): HRESULT; stdcall;
    function get_Maximum(out pRetVal: Double): HRESULT; stdcall;
    function get_Minimum(out pRetVal: Double): HRESULT; stdcall;
    function get_LargeChange(out pRetVal: Double): HRESULT; stdcall;
    function get_SmallChange(out pRetVal: Double): HRESULT; stdcall;
    function Bound: Boolean;

    constructor Create(AControl: TWinControl; const AName: string;
      AGetValue: TFunc<Double>; ASetValue: TProc<Double>;
      AGetMin, AGetMax, AGetStep: TFunc<Double>);
    procedure Disconnect; override;
  end;

  /// <summary>
  /// UIA Provider for Action buttons implementing InvokePattern.
  /// </summary>
  THbInvokeAutomationProvider = class(THbBaseAutomationProvider, IInvokeProvider)
  private
    FInvokeAction: TProc;
  protected
    function GetPatternProvider(patternId: UIA_PATTERN_ID; out pRetVal: IUnknown): HRESULT; override; stdcall;
  public
    function Invoke: HRESULT; stdcall;
    constructor Create(AControl: TWinControl; const AName: string; AInvokeAction: TProc);
    procedure Disconnect; override;
  end;

  /// <summary>
  /// UIA Provider for Checkboxes & Toggles implementing TogglePattern.
  /// </summary>
  THbToggleAutomationProvider = class(THbBaseAutomationProvider, IToggleProvider)
  private
    FGetStateFunc: TFunc<ToggleState>;
    FToggleAction: TProc;
  protected
    function GetPatternProvider(patternId: UIA_PATTERN_ID; out pRetVal: IUnknown): HRESULT; override; stdcall;
  public
    function Toggle: HRESULT; stdcall;
    function get_ToggleState(out pRetVal: ToggleState): HRESULT; stdcall;
    constructor Create(AControl: TWinControl; const AName: string;
      AGetState: TFunc<ToggleState>; AToggleAction: TProc);
    procedure Disconnect; override;
  end;

  /// <summary>
  /// UIA Provider for Tabs & List Items implementing SelectionItemPattern.
  /// </summary>
  THbSelectionItemAutomationProvider = class(THbBaseAutomationProvider, ISelectionItemProvider)
  private
    FIsSelectedFunc: TFunc<Boolean>;
    FSelectProc: TProc;
  protected
    function GetPatternProvider(patternId: UIA_PATTERN_ID; out pRetVal: IUnknown): HRESULT; override; stdcall;
  public
    function Select: HRESULT; stdcall;
    function AddToSelection: HRESULT; stdcall;
    function RemoveFromSelection: HRESULT; stdcall;
    function get_IsSelected(out pRetVal: BOOL): HRESULT; stdcall;
    function get_SelectionContainer(out pRetVal: IRawElementProviderSimple): HRESULT; stdcall;
    constructor Create(AControl: TWinControl; const AName: string;
      AIsSelected: TFunc<Boolean>; ASelect: TProc);
    procedure Disconnect; override;
  end;

  /// <summary>
  /// UIA Provider for Collapsible Sections implementing ExpandCollapsePattern.
  /// </summary>
  THbExpandCollapseAutomationProvider = class(THbBaseAutomationProvider, IExpandCollapseProvider)
  private
    FGetStateFunc: TFunc<ExpandCollapseState>;
    FExpandProc: TProc;
    FCollapseProc: TProc;
  protected
    function GetPatternProvider(patternId: UIA_PATTERN_ID; out pRetVal: IUnknown): HRESULT; override; stdcall;
  public
    function Expand: HRESULT; stdcall;
    function Collapse: HRESULT; stdcall;
    function get_ExpandCollapseState(out pRetVal: ExpandCollapseState): HRESULT; stdcall;

    constructor Create(AControl: TWinControl; const AName: string;
      AGetState: TFunc<ExpandCollapseState>; AExpand, ACollapse: TProc);
    procedure Disconnect; override;
  end;

  /// <summary>
  /// UIA Provider for Selection Containers (Tab Bars, Lists) implementing SelectionPattern.
  /// </summary>
  THbSelectionAutomationProvider = class(THbBaseAutomationProvider, ISelectionProvider)
  private
    FCanSelectMultiple: Boolean;
    FIsSelectionRequired: Boolean;
    FGetSelectedItemsFunc: TFunc<TArray<IRawElementProviderSimple>>;
  protected
    function GetPatternProvider(patternId: UIA_PATTERN_ID; out pRetVal: IUnknown): HRESULT; override; stdcall;
  public
    function GetSelection(out pRetVal: SAFEARRAY): HRESULT; stdcall;
    function get_CanSelectMultiple(out pRetVal: BOOL): HRESULT; stdcall;
    function get_IsSelectionRequired(out pRetVal: BOOL): HRESULT; stdcall;

    constructor Create(AControl: TWinControl; const AName: string;
      ACanSelectMultiple, AIsSelectionRequired: Boolean;
      AGetSelectedItems: TFunc<TArray<IRawElementProviderSimple>> = nil);
    procedure Disconnect; override;
  end;

  /// <summary>
  /// UIA Provider for Data Grids implementing GridPattern.
  /// </summary>
  THbGridAutomationProvider = class(THbBaseAutomationProvider, IGridProvider)
  private
    FGetRowCountFunc: TFunc<Integer>;
    FGetColCountFunc: TFunc<Integer>;
  protected
    function GetPatternProvider(patternId: UIA_PATTERN_ID; out pRetVal: IUnknown): HRESULT; override; stdcall;
    function GetPropertyValue(propertyId: UIA_PROPERTY_ID; out pRetVal: OleVariant): HRESULT; override; stdcall;
  public
    function GetItem(row: Integer; column: Integer; out pRetVal: IRawElementProviderSimple): HRESULT; stdcall;
    function get_RowCount(out pRetVal: Integer): HRESULT; stdcall;
    function get_ColumnCount(out pRetVal: Integer): HRESULT; stdcall;

    constructor Create(AControl: TWinControl; const AName: string;
      AGetRowCount, AGetColCount: TFunc<Integer>);
    procedure Disconnect; override;
  end;

  /// <summary>
  /// UIA Provider for Data Grid cell items implementing GridItemPattern and ValuePattern.
  /// </summary>
  THbGridCellAutomationProvider = class(THbBaseAutomationProvider, IGridItemProvider, IValueProvider)
  private
    FRow, FCol: Integer;
  protected
    function GetPatternProvider(patternId: UIA_PATTERN_ID; out pRetVal: IUnknown): HRESULT; override; stdcall;
  public
    // IGridItemProvider
    function get_row(out pRetVal: Integer): HRESULT; stdcall;
    function get_column(out pRetVal: Integer): HRESULT; stdcall;
    function get_rowSpan(out pRetVal: Integer): HRESULT; stdcall;
    function get_columnSpan(out pRetVal: Integer): HRESULT; stdcall;
    function get_containingGrid(out pRetVal: IRawElementProviderSimple): HRESULT; stdcall;

    // IValueProvider
    function SetValue(val: PChar): HRESULT; stdcall;
    function get_Value(out pRetVal: PChar): HRESULT; stdcall;
    function get_IsReadOnly(out pRetVal: BOOL): HRESULT; stdcall;

    constructor Create(AControl: TWinControl; ARow, ACol: Integer);
  end;

implementation

{ Contrast & Accessibility Math }

function SRGBToLinear(AChannel: Byte): Double;
var
  C: Double;
begin
  C := AChannel / 255.0;
  if C <= 0.04045 then
    Result := C / 12.92
  else
    Result := Power((C + 0.055) / 1.055, 2.4);
end;

function CalculateRelativeLuminance(AColor: TAlphaColor): Double;
var
  R, G, B: Byte;
begin
  R := (AColor shr 16) and $FF;
  G := (AColor shr 8) and $FF;
  B := AColor and $FF;
  Result := (0.2126 * SRGBToLinear(R)) + (0.7152 * SRGBToLinear(G)) + (0.0722 * SRGBToLinear(B));
end;

function CalculateContrastRatio(AColor1, AColor2: TAlphaColor): Double;
var
  L1, L2: Double;
  Brighter, Darker: Double;
begin
  L1 := CalculateRelativeLuminance(AColor1);
  L2 := CalculateRelativeLuminance(AColor2);
  if L1 > L2 then
  begin
    Brighter := L1;
    Darker := L2;
  end
  else
  begin
    Brighter := L2;
    Darker := L1;
  end;
  Result := (Brighter + 0.05) / (Darker + 0.05);
end;

function IsWCAG2AAMet(ATextColor, ABgColor: TAlphaColor; AIsLargeText: Boolean): Boolean;
var
  Ratio: Double;
begin
  Ratio := CalculateContrastRatio(ATextColor, ABgColor);
  if AIsLargeText then
    Result := Ratio >= 3.0
  else
    Result := Ratio >= 4.5;
end;

{ THbControlObserver }

procedure THbControlObserver.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if (Operation = opRemove) and Assigned(FProvider) then
  begin
    THbBaseAutomationProvider(FProvider).Disconnect;
  end;
end;

{ THbBaseAutomationProvider }

constructor THbBaseAutomationProvider.Create(AControl: TWinControl;
  const AName: string; AControlType: Integer);
var
  Host: IHbAutomationHost;
begin
  inherited Create;
  FControl := AControl;
  FName := AName;
  FControlType := AControlType;
  FObserver := THbControlObserver.Create(nil);
  FObserver.FProvider := Self;
  if Assigned(FControl) then
  begin
    FControl.FreeNotification(FObserver);
    if Supports(FControl, IHbAutomationHost, Host) then
      Host.RegisterProvider(Self);
  end;
end;

destructor THbBaseAutomationProvider.Destroy;
var
  Host: IHbAutomationHost;
begin
  if Assigned(FObserver) then
    FObserver.FProvider := nil;
  if Assigned(FControl) then
  begin
    FControl.RemoveFreeNotification(FObserver);
    if Supports(FControl, IHbAutomationHost, Host) then
      Host.UnregisterProvider(Self);
  end;
  FControl := nil;
  FreeAndNil(FObserver);
  inherited Destroy;
end;

procedure THbBaseAutomationProvider.Disconnect;
begin
  if Assigned(FControl) and Assigned(FObserver) then
    FControl.RemoveFreeNotification(FObserver);
  FControl := nil;
end;

function THbBaseAutomationProvider.get_ProviderOptions(out pRetVal: ProviderOptions): HRESULT;
begin
  if FControl = nil then
  begin
    pRetVal := ProviderOptions_ServerSideProvider;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;
  pRetVal := ProviderOptions_ServerSideProvider;
  Result := S_OK;
end;

function THbBaseAutomationProvider.GetPatternProvider(patternId: UIA_PATTERN_ID;
  out pRetVal: IUnknown): HRESULT;
begin
  if FControl = nil then
  begin
    pRetVal := nil;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;
  pRetVal := nil;
  Result := S_OK;
end;

function THbBaseAutomationProvider.GetPropertyValue(propertyId: UIA_PROPERTY_ID;
  out pRetVal: OleVariant): HRESULT;
begin
  if FControl = nil then
  begin
    pRetVal := Null;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;
  pRetVal := Null;
  case propertyId of
    UIA_NamePropertyId:
      begin
        pRetVal := FName;
        Result := S_OK;
      end;
    UIA_ControlTypePropertyId:
      begin
        pRetVal := FControlType;
        Result := S_OK;
      end;
  else
    Result := S_OK;
  end;
end;

function THbBaseAutomationProvider.get_HostRawElementProvider(out pRetVal: IRawElementProviderSimple): HRESULT;
begin
  if FControl = nil then
  begin
    pRetVal := nil;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;
  if FControl.HandleAllocated then
    Result := UiaHostProviderFromHwnd(FControl.Handle, pRetVal)
  else
  begin
    pRetVal := nil;
    Result := S_OK;
  end;
end;

{ THbSplitterAutomationProvider }

constructor THbSplitterAutomationProvider.Create(AControl: TWinControl;
  const AName: string; AGetValue: TFunc<Double>; ASetValue: TProc<Double>;
  AGetMin, AGetMax, AGetStep: TFunc<Double>);
begin
  // UIA_ThumbControlTypeId = 50027 or UIA_SeparatorControlTypeId = 50038
  inherited Create(AControl, AName, 50038);
  FGetValueFunc := AGetValue;
  FSetValueProc := ASetValue;
  FGetMinFunc := AGetMin;
  FGetMaxFunc := AGetMax;
  FGetStepFunc := AGetStep;
end;

function THbSplitterAutomationProvider.Bound: Boolean;
begin
  // A released provider has no callbacks left; that is the one liveness test this class uses.
  // Gating some members on the control and others on the callbacks lets a dead provider answer
  // bounds while refusing values.
  Result := Assigned(FGetValueFunc) and Assigned(FSetValueProc);
end;

function THbSplitterAutomationProvider.GetPatternProvider(patternId: UIA_PATTERN_ID;
  out pRetVal: IUnknown): HRESULT;
begin
  if not Bound then
  begin
    pRetVal := nil;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;
  if patternId = UIA_RangeValuePatternId then
  begin
    pRetVal := Self as IRangeValueProvider;
    Result := S_OK;
  end
  else
    Result := inherited GetPatternProvider(patternId, pRetVal);
end;

function THbSplitterAutomationProvider.GetPropertyValue(propertyId: UIA_PROPERTY_ID;
  out pRetVal: OleVariant): HRESULT;
begin
  Result := inherited GetPropertyValue(propertyId, pRetVal);
end;

procedure THbSplitterAutomationProvider.Disconnect;
begin
  inherited Disconnect;
  FGetValueFunc := nil;
  FSetValueProc := nil;
  FGetMinFunc := nil;
  FGetMaxFunc := nil;
  FGetStepFunc := nil;
end;

function THbSplitterAutomationProvider.SetValue(val: Double): HRESULT;
begin
  if Assigned(FSetValueProc) then
  begin
    FSetValueProc(val);
    Result := S_OK;
  end
  else
    Result := HRESULT($80040201); // UIA_E_ELEMENTNOTAVAILABLE
end;

function THbSplitterAutomationProvider.get_Value(out pRetVal: Double): HRESULT;
begin
  if Assigned(FGetValueFunc) then
  begin
    pRetVal := FGetValueFunc();
    Result := S_OK;
  end
  else
  begin
    pRetVal := 0.0;
    Result := HRESULT($80040201);
  end;
end;

function THbSplitterAutomationProvider.get_IsReadOnly(out pRetVal: BOOL): HRESULT;
begin
  if not Bound then
  begin
    pRetVal := True;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;
  pRetVal := False;
  Result := S_OK;
end;

function THbSplitterAutomationProvider.get_Maximum(out pRetVal: Double): HRESULT;
begin
  if not Bound then
  begin
    pRetVal := 0.0;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;
  if Assigned(FGetMaxFunc) then
    pRetVal := FGetMaxFunc()
  else
    pRetVal := 1.0;
  Result := S_OK;
end;

function THbSplitterAutomationProvider.get_Minimum(out pRetVal: Double): HRESULT;
begin
  if not Bound then
  begin
    pRetVal := 0.0;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;
  if Assigned(FGetMinFunc) then
    pRetVal := FGetMinFunc()
  else
    pRetVal := 0.0;
  Result := S_OK;
end;

function THbSplitterAutomationProvider.get_LargeChange(out pRetVal: Double): HRESULT;
begin
  if not Bound then
  begin
    pRetVal := 0.0;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;
  pRetVal := 0.1;
  Result := S_OK;
end;

function THbSplitterAutomationProvider.get_SmallChange(out pRetVal: Double): HRESULT;
begin
  if not Bound then
  begin
    pRetVal := 0.0;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;
  if Assigned(FGetStepFunc) then
    pRetVal := FGetStepFunc()
  else
    pRetVal := 0.02;
  Result := S_OK;
end;

{ THbInvokeAutomationProvider }

constructor THbInvokeAutomationProvider.Create(AControl: TWinControl;
  const AName: string; AInvokeAction: TProc);
begin
  // UIA_ButtonControlTypeId = 50000
  inherited Create(AControl, AName, 50000);
  FInvokeAction := AInvokeAction;
end;

function THbInvokeAutomationProvider.GetPatternProvider(patternId: UIA_PATTERN_ID;
  out pRetVal: IUnknown): HRESULT;
begin
  if not Assigned(FInvokeAction) then
  begin
    pRetVal := nil;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;
  if patternId = UIA_InvokePatternId then
  begin
    pRetVal := Self as IInvokeProvider;
    Result := S_OK;
  end
  else
    Result := inherited GetPatternProvider(patternId, pRetVal);
end;

procedure THbInvokeAutomationProvider.Disconnect;
begin
  inherited Disconnect;
  FInvokeAction := nil;
end;

function THbInvokeAutomationProvider.Invoke: HRESULT;
begin
  if Assigned(FInvokeAction) then
  begin
    FInvokeAction();
    Result := S_OK;
  end
  else
    Result := HRESULT($80040201); // UIA_E_ELEMENTNOTAVAILABLE
end;

{ THbToggleAutomationProvider }

constructor THbToggleAutomationProvider.Create(AControl: TWinControl;
  const AName: string; AGetState: TFunc<ToggleState>; AToggleAction: TProc);
begin
  // UIA_CheckBoxControlTypeId = 50002
  inherited Create(AControl, AName, 50002);
  FGetStateFunc := AGetState;
  FToggleAction := AToggleAction;
end;

procedure THbToggleAutomationProvider.Disconnect;
begin
  inherited Disconnect;
  FGetStateFunc := nil;
  FToggleAction := nil;
end;

function THbToggleAutomationProvider.GetPatternProvider(patternId: UIA_PATTERN_ID;
  out pRetVal: IUnknown): HRESULT;
begin
  if not Assigned(FToggleAction) then
  begin
    pRetVal := nil;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;
  if patternId = UIA_TogglePatternId then
  begin
    pRetVal := Self as IToggleProvider;
    Result := S_OK;
  end
  else
    Result := inherited GetPatternProvider(patternId, pRetVal);
end;

function THbToggleAutomationProvider.Toggle: HRESULT;
begin
  if Assigned(FToggleAction) then
  begin
    FToggleAction();
    Result := S_OK;
  end
  else
    Result := HRESULT($80040201); // UIA_E_ELEMENTNOTAVAILABLE
end;

function THbToggleAutomationProvider.get_ToggleState(out pRetVal: ToggleState): HRESULT;
begin
  if not Assigned(FToggleAction) then
  begin
    pRetVal := ToggleState_Off;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;
  if Assigned(FGetStateFunc) then
    pRetVal := FGetStateFunc()
  else
    pRetVal := ToggleState_Off;
  Result := S_OK;
end;

{ THbSelectionItemAutomationProvider }

constructor THbSelectionItemAutomationProvider.Create(AControl: TWinControl;
  const AName: string; AIsSelected: TFunc<Boolean>; ASelect: TProc);
begin
  // UIA_TabItemControlTypeId = 50019
  inherited Create(AControl, AName, 50019);
  FIsSelectedFunc := AIsSelected;
  FSelectProc := ASelect;
end;

procedure THbSelectionItemAutomationProvider.Disconnect;
begin
  inherited Disconnect;
  FIsSelectedFunc := nil;
  FSelectProc := nil;
end;

function THbSelectionItemAutomationProvider.GetPatternProvider(patternId: UIA_PATTERN_ID;
  out pRetVal: IUnknown): HRESULT;
begin
  if Control = nil then
  begin
    pRetVal := nil;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;
  if patternId = UIA_SelectionItemPatternId then
  begin
    pRetVal := Self as ISelectionItemProvider;
    Result := S_OK;
  end
  else
    Result := inherited GetPatternProvider(patternId, pRetVal);
end;

function THbSelectionItemAutomationProvider.Select: HRESULT;
begin
  if (Control = nil) or not Assigned(FSelectProc) then
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  FSelectProc();
  Result := S_OK;
end;

function THbSelectionItemAutomationProvider.AddToSelection: HRESULT;
begin
  Result := Select;
end;

function THbSelectionItemAutomationProvider.RemoveFromSelection: HRESULT;
begin
  if Control = nil then
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  Result := S_OK;
end;

function THbSelectionItemAutomationProvider.get_IsSelected(out pRetVal: BOOL): HRESULT;
begin
  if (Control = nil) or not Assigned(FIsSelectedFunc) then
  begin
    pRetVal := False;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;
  pRetVal := FIsSelectedFunc();
  Result := S_OK;
end;

function THbSelectionItemAutomationProvider.get_SelectionContainer(out pRetVal: IRawElementProviderSimple): HRESULT;
var
  Host: IHbAutomationHost;
begin
  pRetVal := nil;
  if Control = nil then
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  // 容器就是承载该可选项的宿主控件本身；返回 nil+S_OK 会让客户端把
  // 「没有容器」误读成已验证的选择结构。
  if Supports(Control, IHbAutomationHost, Host) then
  begin
    pRetVal := Host.GetAutomationProvider;
    Result := S_OK;
  end
  else
    Result := HRESULT($80004001); // E_NOTIMPL
end;

{ THbExpandCollapseAutomationProvider }

constructor THbExpandCollapseAutomationProvider.Create(AControl: TWinControl;
  const AName: string; AGetState: TFunc<ExpandCollapseState>; AExpand, ACollapse: TProc);
begin
  // UIA_GroupControlTypeId = 50026
  inherited Create(AControl, AName, 50026);
  FGetStateFunc := AGetState;
  FExpandProc := AExpand;
  FCollapseProc := ACollapse;
end;

procedure THbExpandCollapseAutomationProvider.Disconnect;
begin
  inherited Disconnect;
  FGetStateFunc := nil;
  FExpandProc := nil;
  FCollapseProc := nil;
end;

function THbExpandCollapseAutomationProvider.GetPatternProvider(patternId: UIA_PATTERN_ID;
  out pRetVal: IUnknown): HRESULT;
begin
  if Control = nil then
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  if patternId = UIA_ExpandCollapsePatternId then
  begin
    pRetVal := Self as IExpandCollapseProvider;
    Result := S_OK;
  end
  else
    Result := inherited GetPatternProvider(patternId, pRetVal);
end;

function THbExpandCollapseAutomationProvider.Expand: HRESULT;
begin
  if Assigned(FExpandProc) then
  begin
    FExpandProc();
    Result := S_OK;
  end
  else
    Result := HRESULT($80040201); // UIA_E_ELEMENTNOTAVAILABLE
end;

function THbExpandCollapseAutomationProvider.Collapse: HRESULT;
begin
  if Assigned(FCollapseProc) then
  begin
    FCollapseProc();
    Result := S_OK;
  end
  else
    Result := HRESULT($80040201); // UIA_E_ELEMENTNOTAVAILABLE
end;

function THbExpandCollapseAutomationProvider.get_ExpandCollapseState(out pRetVal: ExpandCollapseState): HRESULT;
begin
  if Assigned(FGetStateFunc) then
  begin
    pRetVal := FGetStateFunc();
    Result := S_OK;
  end
  else
    Result := HRESULT($80040201);
end;

{ THbSelectionAutomationProvider }

constructor THbSelectionAutomationProvider.Create(AControl: TWinControl;
  const AName: string; ACanSelectMultiple, AIsSelectionRequired: Boolean;
  AGetSelectedItems: TFunc<TArray<IRawElementProviderSimple>>);
begin
  // UIA_TabControlTypeId = 50018
  inherited Create(AControl, AName, 50018);
  FCanSelectMultiple := ACanSelectMultiple;
  FIsSelectionRequired := AIsSelectionRequired;
  FGetSelectedItemsFunc := AGetSelectedItems;
end;

procedure THbSelectionAutomationProvider.Disconnect;
begin
  inherited Disconnect;
  FGetSelectedItemsFunc := nil;
end;

function THbSelectionAutomationProvider.GetPatternProvider(patternId: UIA_PATTERN_ID;
  out pRetVal: IUnknown): HRESULT;
begin
  if Control = nil then
  begin
    pRetVal := nil;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;

  if patternId = UIA_SelectionPatternId then
  begin
    pRetVal := Self as ISelectionProvider;
    Result := S_OK;
  end
  else
    Result := inherited GetPatternProvider(patternId, pRetVal);
end;

function THbSelectionAutomationProvider.GetSelection(out pRetVal: SAFEARRAY): HRESULT;
var
  PSA: PSAFEARRAY;
  Items: TArray<IRawElementProviderSimple>;
  I: Integer;
  Bound: TSafeArrayBound;
  ItemUnk: IUnknown;
begin
  if Control = nil then
  begin
    FillChar(pRetVal, SizeOf(pRetVal), 0);
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;

  if Assigned(FGetSelectedItemsFunc) then
    Items := FGetSelectedItemsFunc()
  else
    SetLength(Items, 0);

  Bound.lLbound := 0;
  Bound.cElements := Length(Items);
  PSA := SafeArrayCreate(VT_UNKNOWN, 1, @Bound);
  if PSA = nil then
  begin
    FillChar(pRetVal, SizeOf(pRetVal), 0);
    Exit(E_OUTOFMEMORY);
  end;

  if Length(Items) > 0 then
  begin
    var DataPtr: Pointer := nil;
    if S_OK = SafeArrayAccessData(PSA, DataPtr) then
    begin
      try
        for I := 0 to High(Items) do
        begin
          ItemUnk := Items[I];
          if ItemUnk <> nil then
            ItemUnk._AddRef;
          PPointer(PByte(DataPtr) + I * SizeOf(Pointer))^ := Pointer(ItemUnk);
        end;
      finally
        SafeArrayUnaccessData(PSA);
      end;
    end;
  end;

  pRetVal := PSA^;
  Result := S_OK;
end;

function THbSelectionAutomationProvider.get_CanSelectMultiple(out pRetVal: BOOL): HRESULT;
begin
  if Control = nil then
  begin
    pRetVal := False;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;
  pRetVal := FCanSelectMultiple;
  Result := S_OK;
end;

function THbSelectionAutomationProvider.get_IsSelectionRequired(out pRetVal: BOOL): HRESULT;
begin
  if Control = nil then
  begin
    pRetVal := False;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;
  pRetVal := FIsSelectionRequired;
  Result := S_OK;
end;

{ THbGridAutomationProvider }

constructor THbGridAutomationProvider.Create(AControl: TWinControl;
  const AName: string; AGetRowCount, AGetColCount: TFunc<Integer>);
begin
  // UIA_DataGridControlTypeId = 50028
  inherited Create(AControl, AName, 50028);
  FGetRowCountFunc := AGetRowCount;
  FGetColCountFunc := AGetColCount;
end;

procedure THbGridAutomationProvider.Disconnect;
begin
  inherited Disconnect;
  FGetRowCountFunc := nil;
  FGetColCountFunc := nil;
end;

function THbGridAutomationProvider.GetPatternProvider(patternId: UIA_PATTERN_ID;
  out pRetVal: IUnknown): HRESULT;
begin
  if Control = nil then
  begin
    pRetVal := nil;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;

  if patternId = UIA_GridPatternId then
  begin
    pRetVal := Self as IGridProvider;
    Result := S_OK;
  end
  else
    Result := inherited GetPatternProvider(patternId, pRetVal);
end;

function THbGridAutomationProvider.GetPropertyValue(propertyId: UIA_PROPERTY_ID;
  out pRetVal: OleVariant): HRESULT;
begin
  if Control = nil then
  begin
    pRetVal := Null;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;

  case propertyId of
    UIA_ControlTypePropertyId:
      begin
        pRetVal := UIA_DataGridControlTypeId; // 50028
        Result := S_OK;
      end;
    UIA_ClassNamePropertyId:
      begin
        pRetVal := 'THbDataGrid';
        Result := S_OK;
      end;
    UIA_IsGridPatternAvailablePropertyId:
      begin
        pRetVal := True;
        Result := S_OK;
      end;
  else
    Result := inherited GetPropertyValue(propertyId, pRetVal);
  end;
end;

function THbGridAutomationProvider.GetItem(row: Integer; column: Integer;
  out pRetVal: IRawElementProviderSimple): HRESULT;
begin
  if Control = nil then
  begin
    pRetVal := nil;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;

  if (row < 0) or (column < 0) then
  begin
    pRetVal := nil;
    Exit(E_INVALIDARG);
  end;

  if Assigned(FGetRowCountFunc) and (row >= FGetRowCountFunc()) then
  begin
    pRetVal := nil;
    Exit(E_INVALIDARG);
  end;

  if Assigned(FGetColCountFunc) and (column >= FGetColCountFunc()) then
  begin
    pRetVal := nil;
    Exit(E_INVALIDARG);
  end;

  pRetVal := THbGridCellAutomationProvider.Create(Control, row, column);
  Result := S_OK;
end;

function THbGridAutomationProvider.get_RowCount(out pRetVal: Integer): HRESULT;
begin
  if (Control = nil) or (not Assigned(FGetRowCountFunc)) then
  begin
    pRetVal := 0;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;

  pRetVal := FGetRowCountFunc();
  Result := S_OK;
end;

function THbGridAutomationProvider.get_ColumnCount(out pRetVal: Integer): HRESULT;
begin
  if (Control = nil) or (not Assigned(FGetColCountFunc)) then
  begin
    pRetVal := 0;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;

  pRetVal := FGetColCountFunc();
  Result := S_OK;
end;

{ THbGridCellAutomationProvider }

constructor THbGridCellAutomationProvider.Create(AControl: TWinControl; ARow, ACol: Integer);
begin
  // UIA_DataItemControlTypeId = 50034
  inherited Create(AControl, Format('Cell %d,%d', [ARow, ACol]), 50034);
  FRow := ARow;
  FCol := ACol;
end;

function THbGridCellAutomationProvider.GetPatternProvider(patternId: UIA_PATTERN_ID;
  out pRetVal: IUnknown): HRESULT;
begin
  if Control = nil then
  begin
    pRetVal := nil;
    Exit(HRESULT($80040201)); // UIA_E_ELEMENTNOTAVAILABLE
  end;

  if patternId = UIA_GridItemPatternId then
  begin
    pRetVal := Self as IGridItemProvider;
    Result := S_OK;
  end
  else if patternId = UIA_ValuePatternId then
  begin
    pRetVal := Self as IValueProvider;
    Result := S_OK;
  end
  else
    Result := inherited GetPatternProvider(patternId, pRetVal);
end;

function THbGridCellAutomationProvider.get_row(out pRetVal: Integer): HRESULT;
begin
  if Control = nil then
  begin
    pRetVal := 0;
    Exit(HRESULT($80040201));
  end;
  pRetVal := FRow;
  Result := S_OK;
end;

function THbGridCellAutomationProvider.get_column(out pRetVal: Integer): HRESULT;
begin
  if Control = nil then
  begin
    pRetVal := 0;
    Exit(HRESULT($80040201));
  end;
  pRetVal := FCol;
  Result := S_OK;
end;

function THbGridCellAutomationProvider.get_rowSpan(out pRetVal: Integer): HRESULT;
begin
  if Control = nil then
  begin
    pRetVal := 0;
    Exit(HRESULT($80040201));
  end;
  pRetVal := 1;
  Result := S_OK;
end;

function THbGridCellAutomationProvider.get_columnSpan(out pRetVal: Integer): HRESULT;
begin
  if Control = nil then
  begin
    pRetVal := 0;
    Exit(HRESULT($80040201));
  end;
  pRetVal := 1;
  Result := S_OK;
end;

function THbGridCellAutomationProvider.get_containingGrid(out pRetVal: IRawElementProviderSimple): HRESULT;
var
  Host: IHbAutomationHost;
begin
  if Control = nil then
  begin
    pRetVal := nil;
    Exit(HRESULT($80040201));
  end;
  if Supports(Control, IHbAutomationHost, Host) then
  begin
    pRetVal := Host.GetAutomationProvider;
    Result := S_OK;
  end
  else
  begin
    pRetVal := nil;
    Result := E_FAIL;
  end;
end;

function THbGridCellAutomationProvider.SetValue(val: PChar): HRESULT;
var
  CellHost: IHbGridCellHost;
begin
  if Control = nil then
    Exit(HRESULT($80040201));
  if not Supports(Control, IHbGridCellHost, CellHost) then
    Exit(HRESULT($80004001)); // E_NOTIMPL: 宿主未提供单元格写入口
  // UIA 写入必须走宿主的产品事务门：只读、校验拒绝、越界都原样回传失败 HRESULT，
  // provider 不得把拒绝翻译成 S_OK，否则 UIA 成为越过普通编辑校验的第二写口。
  Result := CellHost.SetCellText(FRow, FCol, string(val));
end;

function THbGridCellAutomationProvider.get_Value(out pRetVal: PChar): HRESULT;
var
  CellHost: IHbGridCellHost;
begin
  pRetVal := nil;
  if Control = nil then
    Exit(HRESULT($80040201));
  if not Supports(Control, IHbGridCellHost, CellHost) then
    Exit(HRESULT($80004001)); // E_NOTIMPL
  pRetVal := SysAllocString(PWideChar(CellHost.GetCellText(FRow, FCol)));
  if pRetVal = nil then
    Exit(E_OUTOFMEMORY);
  Result := S_OK;
end;

function THbGridCellAutomationProvider.get_IsReadOnly(out pRetVal: BOOL): HRESULT;
var
  CellHost: IHbGridCellHost;
begin
  if Control = nil then
  begin
    pRetVal := False;
    Exit(HRESULT($80040201));
  end;
  if not Supports(Control, IHbGridCellHost, CellHost) then
  begin
    // 无法判定可写性时按只读对外声明，禁止把未知当作可写。
    pRetVal := True;
    Exit(HRESULT($80004001)); // E_NOTIMPL
  end;
  pRetVal := CellHost.IsCellReadOnly(FRow, FCol);
  Result := S_OK;
end;

end.
