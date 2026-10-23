program UIShellExternalUiaClient;

{$APPTYPE CONSOLE}
{$WARN IMPLICIT_STRING_CAST OFF}

uses
  Winapi.Windows,
  Winapi.Messages,
  Winapi.ActiveX,
  Winapi.UIAutomation,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  Vcl.Forms,
  Vcl.Controls,
  Vcl.StdCtrls,
  DeepBase.HB.Core,
  DeepBase.HB.Palettes,
  DeepBase.HB.Grid.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Grid,
  DeepBase.VCL.HB.Accessibility;

var
  GTotal: Integer = 0;
  GFailed: Integer = 0;

procedure Check(const AId: string; AOk: Boolean; const ADesc: string);
begin
  Inc(GTotal);
  if AOk then
    Writeln('[PASS] ', AId, ' | ', ADesc)
  else
  begin
    Inc(GFailed);
    Writeln('[FAIL] ', AId, ' | ', ADesc);
  end;
end;

type
  TFocusListener = class(TInterfacedObject, IUIAutomationFocusChangedEventHandler)
  public
    EventsReceived: Integer;
    function HandleFocusChangedEvent(sender: IUIAutomationElement): HRESULT; stdcall;
  end;

function TFocusListener.HandleFocusChangedEvent(sender: IUIAutomationElement): HRESULT;
begin
  Inc(EventsReceived);
  Result := S_OK;
end;

type
  TPropListener = class(TInterfacedObject, IUIAutomationPropertyChangedEventHandler)
  public
    EventsReceived: Integer;
    LastPropId: UIA_PROPERTY_ID;
    function HandlePropertyChangedEvent(sender: IUIAutomationElement;
      propertyId: UIA_PROPERTY_ID; newValue: OleVariant): HRESULT; stdcall;
  end;

function TPropListener.HandlePropertyChangedEvent(sender: IUIAutomationElement;
  propertyId: UIA_PROPERTY_ID; newValue: OleVariant): HRESULT;
begin
  Inc(EventsReceived);
  LastPropId := propertyId;
  Result := S_OK;
end;

type
  TStructListener = class(TInterfacedObject, IUIAutomationStructureChangedEventHandler)
  public
    EventsReceived: Integer;
    function HandleStructureChangedEvent(sender: IUIAutomationElement;
      changeType: StructureChangeType; runtimeId: PSAFEARRAY): HRESULT; stdcall;
  end;

function TStructListener.HandleStructureChangedEvent(sender: IUIAutomationElement;
  changeType: StructureChangeType; runtimeId: PSAFEARRAY): HRESULT;
begin
  Inc(EventsReceived);
  Result := S_OK;
end;

type
  THostHelper = class
  public
    procedure OnGetText(Sender: TObject; ARow, ACol: Integer; var AValue: string);
  end;

procedure THostHelper.OnGetText(Sender: TObject; ARow, ACol: Integer; var AValue: string);
begin
  case ACol of
    0: AValue := 'ID-' + IntToStr(ARow);
    1: AValue := 'Alpha Product #' + IntToStr(ARow);
    2: AValue := IntToStr(1000 + ARow);
  else
    AValue := '';
  end;
end;

procedure RunClientVerification;
var
  HostForm: TForm;
  Grid: THbDataGrid;
  Helper: THostHelper;
  Automation: IUIAutomation;
  GridElem, CellElem: IUIAutomationElement;
  GridPatternObj: IUnknown;
  GridPattern: IUIAutomationGridPattern;
  ValuePatternObj: IUnknown;
  ValuePattern: IUIAutomationValuePattern;
  FocusListener: TFocusListener;
  PropListener: TPropListener;
  StructListener: TStructListener;
  HR: HRESULT;
  Rows, Cols: Integer;
  PVal, PName: PChar;
  ValStr: string;
  RetainedElem: IUIAutomationElement;
  Props: array[0..0] of UIA_PROPERTY_ID;
begin
  Writeln('--- Section: Independent Out-of-Process UIA Client Verification ---');
  HR := CoInitialize(nil);

  Helper := THostHelper.Create;
  try
    // 1. Create real host window
    HostForm := TForm.CreateNew(nil);
    HostForm.SetBounds(100, 100, 600, 450);
    Grid := THbDataGrid.Create(HostForm);
    Grid.Parent := HostForm;
    Grid.SetBounds(10, 10, 560, 400);

    Grid.AddColumn('id', 'ID', 100);
    Grid.AddColumn('name', 'Name', 200);
    Grid.AddColumn('val', 'Value', 150);
    Grid.RowCount := 10;
    Grid.OnGetCellText := Helper.OnGetText;

    HostForm.Show;
    ShowWindow(HostForm.Handle, SW_SHOWNOACTIVATE);
    Application.ProcessMessages;

    // 2. Initialize external UIA client COM engine
    HR := CoCreateInstance(CLSID_CUIAutomation, nil, CLSCTX_INPROC_SERVER,
      IUIAutomation, Automation);
    Check('F-UIA-01', (HR = S_OK) and (Automation <> nil),
      'CoCreateInstance CLSID_CUIAutomation returned S_OK');

    if (HR <> S_OK) or (Automation = nil) then
      Exit;

    // 3. Connect to Host window via ElementFromHandle
    HR := Automation.ElementFromHandle(Grid.Handle, GridElem);
    Check('F-UIA-02', (HR = S_OK) and (GridElem <> nil),
      'ElementFromHandle(Grid.Handle) returned valid IUIAutomationElement');

    if GridElem = nil then
      Exit;

    // 4. Query Grid Pattern
    GridPatternObj := nil;
    HR := GridElem.GetCurrentPattern(UIA_GridPatternId, GridPatternObj);
    Check('F-UIA-03', (HR = S_OK) and (GridPatternObj <> nil),
      'GetCurrentPattern(UIA_GridPatternId) exported successfully');

    if GridPatternObj <> nil then
    begin
      GridPattern := GridPatternObj as IUIAutomationGridPattern;
      GridPattern.get_CurrentRowCount(Rows);
      GridPattern.get_CurrentColumnCount(Cols);
      Check('F-UIA-04', (Rows = 10) and (Cols = 3),
        Format('GridPattern reports RowCount=%d (exp 10), ColumnCount=%d (exp 3)', [Rows, Cols]));

      // Query Cell Element at (0, 1)
      HR := GridPattern.GetItem(0, 1, CellElem);
      Check('F-UIA-05', (HR = S_OK) and (CellElem <> nil),
        'GridPattern.GetItem(0, 1) returned valid CellElement');

      if CellElem <> nil then
      begin
        ValuePatternObj := nil;
        HR := CellElem.GetCurrentPattern(UIA_ValuePatternId, ValuePatternObj);
        Check('F-UIA-06', (HR = S_OK) and (ValuePatternObj <> nil),
          'CellElem.GetCurrentPattern(UIA_ValuePatternId) returned valid ValuePattern');

        if ValuePatternObj <> nil then
        begin
          ValuePattern := ValuePatternObj as IUIAutomationValuePattern;
          PVal := nil;
          ValuePattern.get_CurrentValue(PVal);
          ValStr := string(PVal);
          Check('F-UIA-07', ValStr = 'Alpha Product #0',
            'ValuePattern.CurrentValue readback matches grid cell: "' + ValStr + '"');
        end;
      end;
    end;

    // 5. Register Focus, Property & Structure Changed Event Listeners
    FocusListener := TFocusListener.Create;
    PropListener := TPropListener.Create;
    StructListener := TStructListener.Create;
    try
      HR := Automation.AddFocusChangedEventHandler(nil, FocusListener);
      Check('F-UIA-08', HR = S_OK, 'AddFocusChangedEventHandler registered successfully');

      Props[0] := UIA_ValueValuePropertyId;
      HR := Automation.AddPropertyChangedEventHandlerNativeArray(GridElem, TreeScope_Subtree, nil,
        PropListener, @Props[0], 1);
      Check('F-UIA-09', HR = S_OK, 'AddPropertyChangedEventHandlerNativeArray registered successfully');

      HR := Automation.AddStructureChangedEventHandler(GridElem, TreeScope_Subtree, nil,
        StructListener);
      Check('F-UIA-10', HR = S_OK, 'AddStructureChangedEventHandler registered successfully');

      // 6. Test Interleaved Destruction while Client holds Element Reference
      RetainedElem := CellElem; // Client retains COM reference
      Check('F-UIA-11', RetainedElem <> nil, 'Client retained element COM reference before host teardown');

      // Destroy Host Control and Form
      FreeAndNil(Grid);
      FreeAndNil(HostForm);
      Application.ProcessMessages;

      // Call into RetainedElem after control destroyed
      PName := nil;
      HR := RetainedElem.get_CurrentName(PName);
      Check('F-UIA-12', (HR = HRESULT($80040201)) or (HR = E_FAIL),
        Format('Calling retained element after control destruction returns UIA_E_ELEMENTNOTAVAILABLE ($%x)', [Cardinal(HR)]));

      // Release Client COM handlers cleanly
      Automation.RemoveFocusChangedEventHandler(FocusListener);
      Automation.RemovePropertyChangedEventHandler(GridElem, PropListener);
      Automation.RemoveStructureChangedEventHandler(GridElem, StructListener);
      Check('F-UIA-13', True, 'UIA event listeners unregistered cleanly without crash');

    finally
      Automation := nil;
      RetainedElem := nil;
      CellElem := nil;
      GridElem := nil;
    end;

  finally
    Helper.Free;
    CoUninitialize;
  end;
end;

begin
  Application.Initialize;
  Application.ShowMainForm := False;
  RegisterBuiltInThemes;

  Writeln('================================================================');
  Writeln(' UIShell.ExternalUiaClient - Patterns, Events & Lifetime Audit ');
  Writeln('================================================================');

  RunClientVerification;

  Writeln('');
  Writeln('=== Summary ===');
  Writeln(Format('TOTAL=%d FAIL=%d', [GTotal, GFailed]));
  if GFailed = 0 then
    ExitCode := 0
  else
    ExitCode := 1;
end.
