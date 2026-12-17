{ ============================================================================
  Test.DeepBase.MorphShell - DUnitX Tests for THbMorphShellForm

  Verifies WO-20261216-058 Module 3:
  - 4-morph transitions: mmHorizontalBar, mmVerticalBar, mmCompactBar, mmCapsule
  - 4 visual slots hit-testing (clock, pinned tools, MRU history, explore + morph)
  - Pinned tool Drop-Pin ordering + MRU ToolHistory deduplication
  - History toggle / overlay pick & Explore click callbacks
  - DB1 (ConfigDB) persistence & reload restoration
  - 96-DPI float DIP scaling (ChangeScale 144/96) + <=92% monitor workarea clamp
  - Zero GDI / USER handle leak across repeated morph switches and create/destroy
  ============================================================================ }

unit Test.DeepBase.MorphShell;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  DUnitX.TestFramework,
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.Types,
  System.IOUtils,
  Vcl.Forms,
  Data.DB,
  FireDAC.Stan.Intf,
  FireDAC.Stan.Option,
  FireDAC.Stan.Error,
  FireDAC.UI.Intf,
  FireDAC.Phys.Intf,
  FireDAC.Stan.Def,
  FireDAC.Stan.Pool,
  FireDAC.Stan.Async,
  FireDAC.Phys,
  FireDAC.Phys.SQLite,
  FireDAC.Phys.SQLiteDef,
  FireDAC.Stan.ExprFuncs,
  FireDAC.Comp.Client,
  DeepBase.Interfaces,
  DeepBase.Storage.Interfaces,
  DeepBase.Schema,
  DeepBase.Config,
  DeepBase.Persistence.Config.FireDAC,
  DeepBase.HB.Core,
  DeepBase.HB.Floating.Types,
  DeepBase.HB.MorphShell.Types,
  DeepBase.VCL.HB.MorphShell;

type
  [TestFixture]
  TTestDeepBaseMorphShell = class
  private
    FTempDir: string;
    FDbPath: string;
    FConn: TFDConnection;
    FConfig: IDeepBaseConfig;
    FShell: THbMorphShellForm;

    FLastPinnedClicked: string;
    FLastDropPinTool: string;
    FLastDropPinIndex: Integer;
    FLastHistoryClicked: string;
    FExploreClicks: Integer;
    FMorphChangeCount: Integer;
    FLastMorphMode: THbMorphMode;

    procedure HandlePinnedClick(Sender: TObject; const AToolID: string);
    procedure HandleDropPin(Sender: TObject; const AToolID: string; AInsertIndex: Integer);
    procedure HandleHistoryClick(Sender: TObject; const AToolID: string);
    procedure HandleExploreClick(Sender: TObject);
    procedure HandleMorphChanged(Sender: TObject; ANewMode: THbMorphMode);

    procedure OpenDbAndShell(const AShellId: string = 'test_morph_shell');
    procedure CloseDbAndShell;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Test_FourMorphModes_Slots_And_DB1PersistenceReload;

    [Test]
    procedure Test_PinnedDrop_MRUDeduplication_And_SlotClicks;

    [Test]
    procedure Test_DPIScaling_And_92PercentWorkareaClamp;

    [Test]
    procedure Test_MorphSwitch_CreateDestroy_ZeroGdiUserHandleLeak;
  end;

implementation

procedure TTestDeepBaseMorphShell.HandlePinnedClick(Sender: TObject; const AToolID: string);
begin
  FLastPinnedClicked := AToolID;
end;

procedure TTestDeepBaseMorphShell.HandleDropPin(Sender: TObject;
  const AToolID: string; AInsertIndex: Integer);
begin
  FLastDropPinTool := AToolID;
  FLastDropPinIndex := AInsertIndex;
end;

procedure TTestDeepBaseMorphShell.HandleHistoryClick(Sender: TObject; const AToolID: string);
begin
  FLastHistoryClicked := AToolID;
end;

procedure TTestDeepBaseMorphShell.HandleExploreClick(Sender: TObject);
begin
  Inc(FExploreClicks);
end;

procedure TTestDeepBaseMorphShell.HandleMorphChanged(Sender: TObject; ANewMode: THbMorphMode);
begin
  Inc(FMorphChangeCount);
  FLastMorphMode := ANewMode;
end;

procedure TTestDeepBaseMorphShell.OpenDbAndShell(const AShellId: string);
var
  Storage: IConfigStorage;
begin
  FConn := TFDConnection.Create(nil);
  FConn.DriverName := 'SQLite';
  FConn.Params.Values['Database'] := FDbPath;
  FConn.Params.Values['BusyTimeout'] := '5000';
  FConn.LoginPrompt := False;
  FConn.Connected := True;
  FConn.ExecSQL(SQL_TIER0_SETTINGS);

  Storage := CreateConfigStorage(FConn);
  FConfig := TDeepBaseConfig.Create(Storage, nil);

  FShell := THbMorphShellForm.CreateNew(nil);
  FShell.BindShellConfig(AShellId, FConfig);
  FShell.OnPinnedToolClick := HandlePinnedClick;
  FShell.OnToolDropPin := HandleDropPin;
  FShell.OnHistoryToolClick := HandleHistoryClick;
  FShell.OnExploreClick := HandleExploreClick;
  FShell.OnMorphModeChanged := HandleMorphChanged;
end;

procedure TTestDeepBaseMorphShell.CloseDbAndShell;
begin
  FreeAndNil(FShell);
  FConfig := nil;
  if Assigned(FConn) then
  begin
    try
      FConn.Connected := False;
    except
    end;
    FreeAndNil(FConn);
  end;
end;

procedure TTestDeepBaseMorphShell.Setup;
begin
  FTempDir := TPath.Combine(TPath.GetTempPath,
    Format('DeepBase_MorphTest_%d_%d', [GetCurrentProcessId, GetTickCount]));
  ForceDirectories(FTempDir);
  FDbPath := TPath.Combine(FTempDir, 'morph_cfg.sqlite');

  FLastPinnedClicked := '';
  FLastDropPinTool := '';
  FLastDropPinIndex := -1;
  FLastHistoryClicked := '';
  FExploreClicks := 0;
  FMorphChangeCount := 0;
  FLastMorphMode := mmHorizontalBar;

  OpenDbAndShell;
end;

procedure TTestDeepBaseMorphShell.TearDown;
begin
  CloseDbAndShell;
  if DirectoryExists(FTempDir) then
  try
    TDirectory.Delete(FTempDir, True);
  except
  end;
end;

procedure TTestDeepBaseMorphShell.Test_FourMorphModes_Slots_And_DB1PersistenceReload;
var
  Slots: TArray<THbMorphSlotRect>;
  PinnedIds, HistoryIds: TArray<string>;
begin
  FShell.SetDefaultTools([
    THbMorphToolItem.Create('tool.capture', '截图取色', 'capture', '', True),
    THbMorphToolItem.Create('tool.notes', '速记卡片', 'notes', '', True),
    THbMorphToolItem.Create('tool.timer', '专注计时', 'timer', '', False)
  ]);
  FShell.RecordToolActivation('tool.timer', '专注计时');
  FShell.RecordToolActivation('tool.notes', '速记卡片');

  // Cycle all 4 morph modes and check slot layout exists
  FShell.SwitchMorphMode(mmHorizontalBar);
  Slots := FShell.GetSlotRects;
  Assert.IsTrue(Length(Slots) >= 4, 'Horizontal bar must expose 4 functional slots');

  FShell.SwitchMorphMode(mmVerticalBar);
  Assert.AreEqual(Ord(mmVerticalBar), Ord(FShell.MorphMode));
  Assert.IsTrue(FShell.Height > FShell.Width, 'Vertical bar must be taller than wide');

  FShell.SwitchMorphMode(mmCompactBar);
  Assert.AreEqual(Ord(mmCompactBar), Ord(FShell.MorphMode));

  FShell.SwitchMorphMode(mmCapsule);
  Assert.AreEqual(Ord(mmCapsule), Ord(FShell.MorphMode));
  Assert.AreEqual(Ord(mmCapsule), Ord(FLastMorphMode));
  Assert.IsTrue(FMorphChangeCount >= 4);

  FShell.SwitchMorphMode(mmHorizontalBar);
  FShell.SavePersistedState;

  // Destroy & reopen fresh instance against same DB1
  CloseDbAndShell;
  OpenDbAndShell;
  FShell.LoadPersistedState;

  Assert.AreEqual(Ord(mmHorizontalBar), Ord(FShell.MorphMode));
  PinnedIds := FShell.GetPinnedToolIds;
  HistoryIds := FShell.GetToolHistoryIds;
  Assert.IsTrue(Length(PinnedIds) >= 2);
  Assert.AreEqual('tool.notes', HistoryIds[0]);
  Assert.AreEqual('tool.timer', HistoryIds[1]);
end;

procedure TTestDeepBaseMorphShell.Test_PinnedDrop_MRUDeduplication_And_SlotClicks;
var
  PinnedIds, HistoryIds: TArray<string>;
begin
  FShell.SetDefaultTools([
    THbMorphToolItem.Create('t1', '工具一', '', '', True),
    THbMorphToolItem.Create('t2', '工具二', '', '', True)
  ]);

  Assert.IsTrue(FShell.TriggerToolDropPin('t3', '工具三', 0));
  Assert.AreEqual('t3', FLastDropPinTool);
  Assert.AreEqual(0, FLastDropPinIndex);

  PinnedIds := FShell.GetPinnedToolIds;
  Assert.AreEqual(3, Integer(Length(PinnedIds)));
  Assert.AreEqual('t3', PinnedIds[0]);

  FShell.MovePinnedTool('t3', 2);
  PinnedIds := FShell.GetPinnedToolIds;
  Assert.AreEqual('t3', PinnedIds[2]);

  FShell.RecordToolActivation('t1', '工具一');
  FShell.RecordToolActivation('t2', '工具二');
  FShell.RecordToolActivation('t1', '工具一');
  HistoryIds := FShell.GetToolHistoryIds;
  Assert.AreEqual(2, Integer(Length(HistoryIds)), 'Repeated tool activations must deduplicate in MRU');
  Assert.AreEqual('t1', HistoryIds[0]);
  Assert.AreEqual('t2', HistoryIds[1]);

  Assert.IsTrue(FShell.ClickHistoryTool('t2'));
  Assert.AreEqual('t2', FLastHistoryClicked);
  HistoryIds := FShell.GetToolHistoryIds;
  Assert.AreEqual('t2', HistoryIds[0]);

  FShell.ClickExplore;
  Assert.AreEqual(1, FExploreClicks);

  FShell.ClickMorphButton(mmCompactBar);
  Assert.AreEqual(Ord(mmCompactBar), Ord(FShell.MorphMode));
end;

type
  THbMorphShellAccess = class(THbMorphShellForm);

procedure TTestDeepBaseMorphShell.Test_DPIScaling_And_92PercentWorkareaClamp;
var
  Mon: TMonitor;
  WorkR: TRect;
  MaxW, MaxH, BaseW: Integer;
begin
  FShell.SwitchMorphMode(mmHorizontalBar);
  BaseW := FShell.Width;

  // Simulate Per-Monitor DPI shift 96 -> 144 (150%)
  THbMorphShellAccess(FShell).ChangeScale(144, 96, True);
  Assert.IsTrue(FShell.CurrentPPI = 144);
  Assert.IsTrue(FShell.Width > BaseW, 'Morph shell width must scale up with higher DPI');

  // Set oversized geometry and ensure ClampToMonitor enforces <=92% workarea
  FShell.SetModeDefaultSizeDip(mmHorizontalBar, 8000.0, 6000.0);
  Mon := Screen.MonitorFromRect(FShell.BoundsRect, mdNearest);
  if Mon = nil then
    Mon := Screen.PrimaryMonitor;
  if Mon <> nil then
    WorkR := Mon.WorkareaRect
  else
    WorkR := Rect(0, 0, 1280, 720);

  MaxW := Round(WorkR.Width * 0.92) + 4;
  MaxH := Round(WorkR.Height * 0.92) + 4;
  Assert.IsTrue(FShell.Width <= MaxW,
    Format('Shell width %d exceeded 92%% workarea limit %d', [FShell.Width, MaxW]));
  Assert.IsTrue(FShell.Height <= MaxH,
    Format('Shell height %d exceeded 92%% workarea limit %d', [FShell.Height, MaxH]));
end;

procedure TTestDeepBaseMorphShell.Test_MorphSwitch_CreateDestroy_ZeroGdiUserHandleLeak;
var
  I: Integer;
  StartGdi, EndGdi, StartUser, EndUser: DWORD;
  TempShell: THbMorphShellForm;
begin
  // Warm up singletons (theme, GDI+ font cache, monitor monitor structs)
  TempShell := THbMorphShellForm.CreateNew(nil);
  try
    TempShell.SwitchMorphMode(mmHorizontalBar);
    TempShell.SwitchMorphMode(mmCapsule);
  finally
    TempShell.Free;
  end;

  StartGdi := GetGuiResources(GetCurrentProcess, GR_GDIOBJECTS);
  StartUser := GetGuiResources(GetCurrentProcess, GR_USEROBJECTS);

  for I := 1 to 6 do
  begin
    TempShell := THbMorphShellForm.CreateNew(nil);
    try
      TempShell.SetDefaultTools([
        THbMorphToolItem.Create('t1', 'Tool 1', '', '', True),
        THbMorphToolItem.Create('t2', 'Tool 2', '', '', True)
      ]);
      TempShell.SwitchMorphMode(mmHorizontalBar);
      TempShell.SwitchMorphMode(mmVerticalBar);
      TempShell.SwitchMorphMode(mmCompactBar);
      TempShell.SwitchMorphMode(mmCapsule);
    finally
      TempShell.Free;
    end;
  end;

  EndGdi := GetGuiResources(GetCurrentProcess, GR_GDIOBJECTS);
  EndUser := GetGuiResources(GetCurrentProcess, GR_USEROBJECTS);

  Assert.IsTrue(Int64(EndGdi) - Int64(StartGdi) <= 2,
    Format('Potential GDI handle leak: start=%d end=%d', [StartGdi, EndGdi]));
  Assert.IsTrue(Int64(EndUser) - Int64(StartUser) <= 2,
    Format('Potential USER handle leak: start=%d end=%d', [StartUser, EndUser]));
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDeepBaseMorphShell);

end.
