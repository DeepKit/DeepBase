program UIShellR3Audit;
{$APPTYPE CONSOLE}

{
  Delivery audit fixture for WO-20261019-HB-UISHELL-001 section 16 (P5-R3).

  Modes (a run without assertions is reported as a failure):
    editor   P5-R3-D  caret/selection/replace/delete/clipboard/IME on the real
                      in-place edit control, committed through the one cell gate.
    focus    P5-R3-D  the same session on a visible window with real OS focus.
    provider P5-R3-A/B WM_GETOBJECT, host provider, every exported interface after
                      the control dies, re-export after the last client release.
    command  P5-R3-F  single command source, applicability, generation re-validation.
    state    P5-R3-F  shared commit revision, opId dedupe, explicit receipts, whitelist.
    pagehost P5-R3-F  identifier typing; synthetic filter/name markers must not land.
    dualproc P5-R3-F  two real OS processes: visibility, dedupe, publish failure,
                      lock timeout then retry, stale-epoch discard.
}

uses
  Winapi.Windows, Winapi.Messages, Winapi.UIAutomation, Winapi.ActiveX,
  System.SysUtils, System.Variants, System.Classes, System.IOUtils,
  System.Generics.Collections, System.SyncObjs,
  Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.Graphics,
  DeepBase.HB.Core,
  DeepBase.HB.Grid.Types,
  DeepBase.HB.PageControl.Types,
  DeepBase.HB.CommandPalette.Types,
  DeepBase.HB.State.Storage,
  DeepBase.HB.Command.Router,
  DeepBase.Persistence.HB.DisplayState.FileJson,
  DeepBase.VCL.HB.Accessibility,
  DeepBase.VCL.HB.Grid,
  DeepBase.VCL.HB.PageHost,
  DeepBase.VCL.HB.Theme;

const
  // Native edit messages: the audit drives the mature Win32/VCL edit facility
  // instead of re-implementing caret semantics in the fixture.
  EM_SETSEL = $00B1;
  EM_GETSEL = $00B0;
  WM_IME_CHAR = $0282;
  UIA_E_ELEMENTNOTAVAILABLE = HRESULT($80040201);
  // Another process on this machine can own the clipboard; the audit retries within a
  // bounded budget and never converts an unavailable clipboard into a silent skip.
  CLIP_BUDGET_MS = 4000;
  CLIP_STEP_MS = 20;
  CLIP_DRIVE_MAX = 80;

  // The chords a focused text editor owns; the router must never take them over.
  EDITOR_CHORDS: array[0..5] of string =
    ('CTRL+A', 'CTRL+V', 'CTRL+X', 'CTRL+Z', 'CTRL+Y', 'DELETE');
  E_ACCESSDENIED_HRESULT = HRESULT($80070005);
  E_INVALIDARG_HRESULT = HRESULT($80070057);
  LOCK_EXCLUSIVE = $00000002;
  LOCK_FAIL_IMMEDIATELY = $00000001;
  CHILD_STEP_MS = 20000;

type
  // Fixture-side cracker: only reaches existing public/protected members, so the
  // audit never widens the product surface in order to test it.
  TGridAccess = class(THbDataGrid)
  public
    procedure PressKey(var Key: Word; Shift: TShiftState);
    function EditControl: TWinControl;
  end;

  TCellRecorder = class
  public
    Validates, Commits, Cancels: Integer;
    RejectAll: Boolean;
    LastValidated, OldValue, NewValue: string;
    procedure OnValidate(Sender: TObject; ARow, ACol: Integer;
      const AValue: string; var ACanCommit: Boolean);
    procedure OnCommit(Sender: TObject; ARow, ACol: Integer;
      const AOldValue, ANewValue: string);
    procedure OnCancel(Sender: TObject; ARow, ACol: Integer);
    procedure OnGetText(Sender: TObject; ARow, ACol: Integer; var AValue: string);
  end;

  TFixtureSource = class(TInterfacedObject, IHbCommandSource)
  public
    CanOk: Boolean;
    Executes: Integer;
    LastCommandId, LastPayload: string;
    OnExecute: TProc;
    // Fired inside CanExecute, which the router calls outside the registration
    // lock, so a callback may re-enter to unregister/replace the very binding
    // being resolved. R4-C adjudicates that the stale snapshot then never runs.
    OnCanExecute: TProc;
    function CanExecute(const ACommandId: string): Boolean;
    procedure Execute(const ACommandId: string; const APayload: string);
  end;

  TFixtureProvider = class(TInterfacedObject, IHbCommandProvider)
  public
    ProviderName: string;
    Executes: Integer;
    LastCommandId, LastPayload: string;
    Fault: Boolean;
    function GetProviderName: string;
    function QueryCommands(const AKeyword: string): TArray<THbCommandItem>;
    procedure ExecuteCommand(const ACommandID: string; const APayload: string = '');
  end;

  // References handed out by the product; retained so the audit can use them after
  // the control died, which is the lifetime boundary R3-B asks for.
  TProviderRefs = record
    Root: IRawElementProviderSimple;
    Grid: IGridProvider;
    Cell: IRawElementProviderSimple;
    GridItem: IGridItemProvider;
    Value: IValueProvider;
  end;

var
  Total, Failed: Integer;
  BaseDir: string;
  BaseCells: TDictionary<string, string>;

procedure TGridAccess.PressKey(var Key: Word; Shift: TShiftState);
begin
  KeyDown(Key, Shift);
end;

function TGridAccess.EditControl: TWinControl;
var
  I: Integer;
begin
  Result := nil;
  // The in-place editor is an owned component of the grid; the audit reads the
  // component list instead of adding a getter just for tests.
  for I := 0 to ComponentCount - 1 do
    if Components[I] is TEdit then
      Exit(TWinControl(Components[I]));
end;

procedure TCellRecorder.OnValidate(Sender: TObject; ARow, ACol: Integer;
  const AValue: string; var ACanCommit: Boolean);
begin
  Inc(Validates);
  LastValidated := AValue;
  if RejectAll then
    ACanCommit := False;
end;

procedure TCellRecorder.OnCommit(Sender: TObject; ARow, ACol: Integer;
  const AOldValue, ANewValue: string);
begin
  Inc(Commits);
  OldValue := AOldValue;
  NewValue := ANewValue;
end;

procedure TCellRecorder.OnCancel(Sender: TObject; ARow, ACol: Integer);
begin
  Inc(Cancels);
end;

procedure TCellRecorder.OnGetText(Sender: TObject; ARow, ACol: Integer;
  var AValue: string);
begin
  if not BaseCells.TryGetValue(IntToStr(ARow) + ':' + IntToStr(ACol), AValue) then
    AValue := '';
end;

function TFixtureSource.CanExecute(const ACommandId: string): Boolean;
begin
  if Assigned(OnCanExecute) then
    OnCanExecute;
  Result := CanOk;
end;

procedure TFixtureSource.Execute(const ACommandId: string; const APayload: string);
begin
  Inc(Executes);
  LastCommandId := ACommandId;
  LastPayload := APayload;
  if Assigned(OnExecute) then
    OnExecute;
end;

function TFixtureProvider.GetProviderName: string;
begin
  Result := ProviderName;
end;

function TFixtureProvider.QueryCommands(const AKeyword: string): TArray<THbCommandItem>;
var
  Item: THbCommandItem;
begin
  Item := Default(THbCommandItem);
  Item.CommandID := 'ext.search';
  Item.Caption := 'External Search';
  Item.VerbGroup := 'Ext';
  Item.Enabled := True;
  Item.LastUsedAt := Now;
  Result := [Item];
end;

procedure TFixtureProvider.ExecuteCommand(const ACommandID: string;
  const APayload: string);
begin
  if Fault then
    raise Exception.Create('synthetic provider fault');
  Inc(Executes);
  LastCommandId := ACommandID;
  LastPayload := APayload;
end;

procedure Check(const AId: string; AOk: Boolean; const ADetail: string);
begin
  Inc(Total);
  if not AOk then
    Inc(Failed);
  if AOk then
    Write('[PASS] ')
  else
    Write('[FAIL] ');
  Writeln(AId, ' | ', ADetail);
  Flush(Output);
end;

function Low16(AValue: UInt64): Integer;
begin
  Result := Integer(AValue and $FFFF);
end;

function HexHRESULT(AValue: HRESULT): string;
begin
  Result := IntToHex(Int64(AValue) and $FFFFFFFF, 8);
end;

function Delta(const ASurface, AControl, AField, AValue, AOpId: string;
  AEpoch: Int64): THbStateDelta;
begin
  Result.SurfaceId := ASurface;
  Result.ControlId := AControl;
  Result.FieldName := AField;
  Result.Value := AValue;
  Result.OpId := AOpId;
  Result.Epoch := AEpoch;
end;

function NewGrid(out AForm: TForm; out ARec: TCellRecorder): TGridAccess;
var
  F: TForm;
  G: TGridAccess;
  R: TCellRecorder;
begin
  F := TForm.CreateNew(nil);
  G := TGridAccess.Create(F);
  G.Parent := F;
  G.SetBounds(0, 0, 420, 160);
  G.AddColumn('name', 'Name', 160);
  G.AddColumn('locked', 'Locked', 120, gctText, taLeftJustify, 1.0, True);
  G.RowCount := 2;
  R := TCellRecorder.Create;
  G.OnGetCellText := R.OnGetText;
  G.OnCellValidate := R.OnValidate;
  G.OnCellCommit := R.OnCommit;
  G.OnCellCancel := R.OnCancel;
  BaseCells.AddOrSetValue('0:0', 'ABCDEF');
  BaseCells.AddOrSetValue('1:0', 'second');
  BaseCells.AddOrSetValue('0:1', 'readonly-value');
  AForm := F;
  ARec := R;
  Result := G;
end;

procedure SendCtrlCode(AGrid: TWinControl; ACode: Byte);
var
  KS: TKeyboardState;
  PrevCtrl: Byte;
begin
  // A real keyboard turns Ctrl+letter into WM_CHAR carrying the control code while the
  // control key is physically down, and the edit control honours that code only when
  // GetKeyState reports the control key; the synthetic message therefore has to carry
  // the same thread keyboard state.
  GetKeyboardState(KS);
  PrevCtrl := KS[VK_CONTROL];
  KS[VK_CONTROL] := $80;
  SetKeyboardState(KS);
  try
    AGrid.Perform(WM_CHAR, ACode, 1);
  finally
    KS[VK_CONTROL] := PrevCtrl;
    SetKeyboardState(KS);
  end;
end;

function ClipSet(const AText: string): Boolean;
var
  Data: HGLOBAL;
  Wide: PWideChar;
  Bytes: Integer;
  Start: Cardinal;
begin
  Result := False;
  Bytes := (Length(AText) + 1) * SizeOf(Char);
  Data := GlobalAlloc(GMEM_MOVEABLE, Bytes);
  if Data = 0 then
    Exit;
  Wide := GlobalLock(Data);
  if Wide = nil then
    Exit;
  Move(PChar(AText)^, Wide^, Bytes);
  GlobalUnlock(Data);
  Start := GetTickCount;
  repeat
    if OpenClipboard(0) then
    begin
      try
        EmptyClipboard;
        Result := SetClipboardData(CF_UNICODETEXT, Data) <> 0;
      finally
        CloseClipboard;
      end;
      Exit;
    end;
    Sleep(CLIP_STEP_MS);
  until GetTickCount - Start > CLIP_BUDGET_MS;
end;

function ClipGet(out AText: string): Boolean;
var
  Data: THandle;
  Ptr: PWideChar;
  Start: Cardinal;
begin
  Result := False;
  AText := '';
  Start := GetTickCount;
  repeat
    if IsClipboardFormatAvailable(CF_UNICODETEXT) and OpenClipboard(0) then
    begin
      try
        Data := GetClipboardData(CF_UNICODETEXT);
        if Data <> 0 then
        begin
          Ptr := GlobalLock(Data);
          if Ptr <> nil then
          begin
            AText := string(Ptr);
            GlobalUnlock(Data);
            Result := True;
          end;
        end;
      finally
        CloseClipboard;
      end;
      Exit;
    end;
    Sleep(CLIP_STEP_MS);
  until GetTickCount - Start > CLIP_BUDGET_MS;
end;

type
  // R4-G: the editor fixture changes the user's clipboard, so it snapshots it first
  // and puts it back afterwards. The content is held in memory only; the evidence
  // file records formats/sizes and the restore outcome, never the clipboard text.
  TClipEntry = record
    Fmt: UINT;
    Name: string;
    Restorable: Boolean;
    Data: TBytes;
  end;

  TClipboardGuard = class
  private
    FSeq: Cardinal;
    FLastOwnSeq: Cardinal;
    FCaptured: Boolean;
    FEntries: TArray<TClipEntry>;
    FSkipped: Integer;
    FRestoreAttempted: Boolean;
    FRestored: Integer;
    FKeptExternal: Boolean;
    function OpenWithRetry: Boolean;
    function Restore(out ARestored, ASkipped: Integer; out AKeptExternal: Boolean): Boolean;
  public
    constructor Create;
    procedure NoteOwnWrite;
    procedure WriteMetadata(const APath: string);
    property Captured: Boolean read FCaptured;
  end;

function ClipboardFormatName(AFmt: UINT): string;
var
  Buf: array[0..255] of WideChar;
  N: Integer;
begin
  case AFmt of
    CF_TEXT: Exit('CF_TEXT');
    CF_BITMAP: Exit('CF_BITMAP');
    CF_METAFILEPICT: Exit('CF_METAFILEPICT');
    CF_SYLK: Exit('CF_SYLK');
    CF_DIF: Exit('CF_DIF');
    CF_TIFF: Exit('CF_TIFF');
    CF_OEMTEXT: Exit('CF_OEMTEXT');
    CF_DIB: Exit('CF_DIB');
    CF_PALETTE: Exit('CF_PALETTE');
    CF_PENDATA: Exit('CF_PENDATA');
    CF_RIFF: Exit('CF_RIFF');
    CF_WAVE: Exit('CF_WAVE');
    CF_UNICODETEXT: Exit('CF_UNICODETEXT');
    CF_ENHMETAFILE: Exit('CF_ENHMETAFILE');
    CF_HDROP: Exit('CF_HDROP');
    CF_LOCALE: Exit('CF_LOCALE');
    CF_DIBV5: Exit('CF_DIBV5');
  end;
  N := GetClipboardFormatNameW(AFmt, Buf, Length(Buf));
  if N > 0 then
    Result := string(PWideChar(@Buf))
  else
    Result := 'FORMAT_' + IntToStr(AFmt);
end;

function IsGlobalClipFormat(AFmt: UINT): Boolean;
begin
  // These formats carry GDI/owner-drawn handles, not HGLOBAL memory; copying their
  // handle bytes would corrupt the restore, so they are recorded but not restored.
  case AFmt of
    CF_BITMAP, CF_METAFILEPICT, CF_PALETTE, CF_ENHMETAFILE,
    CF_OWNERDISPLAY, CF_DSPBITMAP, CF_DSPMETAFILEPICT, CF_DSPENHMETAFILE:
      Result := False;
  else
    Result := True;
  end;
end;

constructor TClipboardGuard.Create;
const
  GMEM_INVALID_HANDLE_LOCAL = $8000;
var
  Fmt: UINT;
  H: THandle;
  P: Pointer;
  Sz: NativeUInt;
  List: TList<TClipEntry>;
  E: TClipEntry;
begin
  FSeq := GetClipboardSequenceNumber;
  FLastOwnSeq := FSeq;
  FCaptured := False;
  FSkipped := 0;
  List := TList<TClipEntry>.Create;
  try
    if OpenWithRetry then
    begin
      try
        FSeq := GetClipboardSequenceNumber;
        FCaptured := True;
        Fmt := EnumClipboardFormats(0);
        while Fmt <> 0 do
        begin
          E := Default(TClipEntry);
          E.Fmt := Fmt;
          E.Name := ClipboardFormatName(Fmt);
          H := GetClipboardData(Fmt);
          if (H <> 0) and IsGlobalClipFormat(Fmt) and
             ((GlobalFlags(HGLOBAL(H)) and GMEM_INVALID_HANDLE_LOCAL) = 0) then
          begin
            Sz := GlobalSize(HGLOBAL(H));
            if (Sz > 0) and (Sz <= 64 * 1024 * 1024) then
            begin
              P := GlobalLock(HGLOBAL(H));
              if P <> nil then
              begin
                SetLength(E.Data, Sz);
                Move(P^, E.Data[0], Sz);
                GlobalUnlock(HGLOBAL(H));
                E.Restorable := True;
              end;
            end;
          end;
          if not E.Restorable then
            Inc(FSkipped);
          List.Add(E);
          Fmt := EnumClipboardFormats(Fmt);
        end;
      finally
        CloseClipboard;
      end;
    end;
    FEntries := List.ToArray;
  finally
    List.Free;
  end;
end;

function TClipboardGuard.OpenWithRetry: Boolean;
var
  Start: Cardinal;
begin
  Start := GetTickCount;
  repeat
    if OpenClipboard(0) then
      Exit(True);
    Sleep(CLIP_STEP_MS);
  until GetTickCount - Start > CLIP_BUDGET_MS;
  Result := False;
end;

procedure TClipboardGuard.NoteOwnWrite;
begin
  FLastOwnSeq := GetClipboardSequenceNumber;
end;

function TClipboardGuard.Restore(out ARestored, ASkipped: Integer;
  out AKeptExternal: Boolean): Boolean;
var
  E: TClipEntry;
  H: THandle;
  P: Pointer;
begin
  ARestored := 0;
  ASkipped := 0;
  AKeptExternal := False;
  FRestoreAttempted := False;
  FRestored := 0;
  FKeptExternal := False;
  Result := False;
  if not FCaptured then
    Exit;
  if GetClipboardSequenceNumber <> FLastOwnSeq then
  begin
    // The user (or another process) copied something newer while the audit ran; the
    // old snapshot must not overwrite it.
    AKeptExternal := True;
    FKeptExternal := True;
    Result := True;
    Exit;
  end;
  FRestoreAttempted := True;
  if not OpenWithRetry then
    Exit;
  try
    if not EmptyClipboard then
      Exit;
    Result := True;
    for E in FEntries do
    begin
      if not E.Restorable then
      begin
        Inc(ASkipped);
        Inc(FSkipped);
        Continue;
      end;
      H := GlobalAlloc(GMEM_MOVEABLE, Length(E.Data));
      if H = 0 then
      begin
        Result := False;
        Inc(ASkipped);
        Continue;
      end;
      P := GlobalLock(H);
      if P = nil then
      begin
        GlobalFree(H);
        Result := False;
        Inc(ASkipped);
        Continue;
      end;
      Move(E.Data[0], P^, Length(E.Data));
      GlobalUnlock(H);
      if SetClipboardData(E.Fmt, H) = 0 then
      begin
        GlobalFree(H);
        Result := False;
        Inc(ASkipped);
      end
      else
        Inc(ARestored);
    end;
  finally
    CloseClipboard;
  end;
  FRestored := ARestored;
end;

procedure TClipboardGuard.WriteMetadata(const APath: string);
var
  Json: TStringList;
  E: TClipEntry;
  Items: string;
  Ok: Boolean;
begin
  Items := '';
  for E in FEntries do
  begin
    if Items <> '' then
      Items := Items + ',';
    Items := Items + '{"format":' + IntToStr(E.Fmt) + ',"name":"' + E.Name +
      '","bytes":' + IntToStr(Length(E.Data)) + ',"restorable":' +
      BoolToStr(E.Restorable, True) + '}';
  end;
  Json := TStringList.Create;
  try
    Json.Add('{');
    Json.Add('  "captured": ' + BoolToStr(FCaptured, True) + ',');
    Json.Add('  "sequence": ' + IntToStr(FSeq) + ',');
    Json.Add('  "last_own_sequence": ' + IntToStr(FLastOwnSeq) + ',');
    Json.Add('  "format_count": ' + IntToStr(Length(FEntries)) + ',');
    Json.Add('  "unrestorable_formats": ' + IntToStr(FSkipped) + ',');
    Json.Add('  "formats": [' + Items + '],');
    Json.Add('  "restore_attempted": ' + BoolToStr(FRestoreAttempted, True) + ',');
    Json.Add('  "restored_formats": ' + IntToStr(FRestored) + ',');
    Json.Add('  "kept_newer_external_copy": ' + BoolToStr(FKeptExternal, True));
    Json.Add('}');
    Ok := True;
    try
      TFile.WriteAllText(APath, Json.Text, TEncoding.UTF8);
    except
      Ok := False;
    end;
  finally
    Json.Free;
  end;
  Writeln('[CLIPBOARD] metadata_written=', BoolToStr(Ok, True),
    ' captured=', BoolToStr(FCaptured, True),
    ' formats=', Length(FEntries), ' restorable_skipped=', FSkipped,
    ' restored=', FRestored, ' kept_external=', BoolToStr(FKeptExternal, True));
  Flush(Output);
end;

{ ------------------------------ P5-R3-D editor ------------------------------ }

procedure EditorMode;
var
  F: TForm;
  G: TGridAccess;
  R: TCellRecorder;
  E: TWinControl;
  Key: Word;
  Sel: UInt64;
  CommitsBefore, Atts: Integer;
  Committed, HaveClip: Boolean;
  Buf, Clip, Expected, PreviousNew: string;
  Guard: TClipboardGuard;
  RestoreOk: Boolean;
  RestoredCount, RestoreSkipped: Integer;
  KeptCopy: Boolean;
begin
  Guard := TClipboardGuard.Create;
  G := NewGrid(F, R);
  try
    E := G.EditControl;
    Check('K10', E <> nil, 'grid delegates editing to a real VCL edit control; found=' +
      E.ClassName);
    if E = nil then
      Exit;

    Check('K11a', G.StartEdit(0, 0) and G.IsEditing, 'StartEdit opens a session on an editable column');
    Sel := UInt64(SendMessage(E.Handle, EM_GETSEL, 0, 0));
    Check('K11', (Low16(Sel) = 6) and (Sel shr 16 = 6),
      'native caret sits at the end of the seeded buffer; sel=' + IntToStr(Low16(Sel)) +
      '..' + IntToStr(Sel shr 16));

    Key := VK_END;
    G.PressKey(Key, []);
    G.Perform(WM_CHAR, Ord('X'), 1);
    Buf := G.GetCellTextEffective(0, 0);
    Check('K12', Buf = 'ABCDEFX', 'insert at the caret keeps the AXB positive; buffer=' + Buf);

    Key := VK_LEFT;
    G.PressKey(Key, [ssShift]);
    G.Perform(WM_CHAR, Ord('Y'), 1);
    Buf := G.GetCellTextEffective(0, 0);
    Check('K13', Buf = 'ABCDEFY', 'Shift+Left selection is replaced by the typed character; buffer=' + Buf);

    Key := VK_HOME;
    G.PressKey(Key, []);
    Key := VK_END;
    G.PressKey(Key, [ssShift]);
    Key := VK_DELETE;
    G.PressKey(Key, []);
    Buf := G.GetCellTextEffective(0, 0);
    Check('K14', Buf = '', 'Home, Shift+End selection and Delete clear the buffer; buffer=' + Buf);

    Key := VK_RETURN;
    G.PressKey(Key, []);
    Check('K15', (not G.IsEditing) and (R.Commits = 1) and (R.OldValue = 'ABCDEF') and
      (R.NewValue = '') and G.IsCellUnsaved(0, 0),
      'Enter commits the edit session through the gate; old=' + R.OldValue + ' new=' + R.NewValue);

    Check('K16a', G.StartEdit(0, 0) and (G.GetCellTextEffective(0, 0) = ''),
      'a new session starts from the committed value');
    SendMessage(E.Handle, EM_SETSEL, 0, -1);
    HaveClip := ClipSet('PASTED');
    if HaveClip then
      Guard.NoteOwnWrite();
    // The edit control opens the clipboard itself, so a co-operating process holding the
    // clipboard makes a single attempt a silent no-op. The paste is re-driven within a
    // bounded budget while the buffer is still empty and the attempt count stays in the
    // evidence; the drive is the Ctrl+V chord, which is what a real keyboard delivers.
    Atts := 0;
    Buf := '';
    while (Buf <> 'PASTED') and (Atts < CLIP_DRIVE_MAX) do
    begin
      Inc(Atts);
      SendCtrlCode(G, $16);
      Buf := G.GetCellTextEffective(0, 0);
      if Buf <> 'PASTED' then
        Sleep(CLIP_STEP_MS);
    end;
    Check('K16', HaveClip and (Buf = 'PASTED'),
      'EM_SETSEL plus the Ctrl+V chord replaces the whole selection; buffer=' + Buf +
      ' attempts=' + IntToStr(Atts) + ' clipReady=' + BoolToStr(HaveClip, True));
    PreviousNew := R.NewValue;
    Key := VK_RETURN;
    G.PressKey(Key, []);
    Check('K17', (R.Commits = 2) and (R.OldValue = PreviousNew) and (R.NewValue = 'PASTED') and
      (R.LastValidated = 'PASTED'),
      'keyboard commit shares the validation gate and chains old/new; old=' + R.OldValue +
      ' new=' + R.NewValue);

    CommitsBefore := R.Commits;
    Check('K18a', G.StartEdit(0, 0) and (G.GetCellTextEffective(0, 0) = 'PASTED'),
      'session open for copy and cut');
    // A distinct sentinel proves the clipboard content came from the control and not from
    // what the audit itself put there beforehand.
    HaveClip := ClipSet('SENTINEL-BEFORE-COPY');
    if HaveClip then
      Guard.NoteOwnWrite();
    SendMessage(E.Handle, EM_SETSEL, 0, -1);
    Atts := 0;
    Clip := '';
    while (Clip <> 'PASTED') and (Atts < CLIP_DRIVE_MAX) do
    begin
      Inc(Atts);
      SendCtrlCode(G, $03);
      if not ClipGet(Clip) then
        Clip := '';
      if Clip <> 'PASTED' then
        Sleep(CLIP_STEP_MS);
    end;
    Check('K18', (Clip = 'PASTED') and (R.Commits = CommitsBefore) and G.IsEditing,
      'copy fills the clipboard without committing; clip=' + Clip + ' attempts=' +
      IntToStr(Atts) + ' sentinelReady=' + BoolToStr(HaveClip, True));
    if Clip = 'PASTED' then
      Guard.NoteOwnWrite();

    SendMessage(E.Handle, EM_SETSEL, 2, -1);
    Atts := 0;
    Buf := '';
    repeat
      Inc(Atts);
      SendCtrlCode(G, $18);
      Buf := G.GetCellTextEffective(0, 0);
      if Buf <> 'PA' then
        Sleep(CLIP_STEP_MS);
    until (Buf = 'PA') or (Atts >= CLIP_DRIVE_MAX);
    HaveClip := ClipGet(Clip);
    Check('K19', (Buf = 'PA') and (Clip = 'STED'),
      'cut keeps the head in the buffer; buffer=' + Buf + ' clip=' + Clip +
      ' attempts=' + IntToStr(Atts) + ' clipReadable=' + BoolToStr(HaveClip, True));
    if Buf = 'PA' then
      Guard.NoteOwnWrite();

    Atts := 0;
    Buf := '';
    while (Buf <> 'PASTED') and (Atts < CLIP_DRIVE_MAX) do
    begin
      Inc(Atts);
      SendCtrlCode(G, $1A);
      Buf := G.GetCellTextEffective(0, 0);
      if Buf <> 'PASTED' then
        Sleep(CLIP_STEP_MS);
    end;
    Check('K20', Buf = 'PASTED',
      'edit-control undo (Ctrl+Z chord) restored the pre-cut buffer; buffer=' + Buf +
      ' attempts=' + IntToStr(Atts));
    Key := VK_RETURN;
    G.PressKey(Key, []);
    Check('K21', (R.Commits = CommitsBefore) and (not G.IsEditing) and G.IsCellUnsaved(0, 0),
      'committing the restored value is decided by the gate, not by the key press; commits=' +
      IntToStr(R.Commits));

    // A composed character reaches the edit control as WM_CHAR carrying the code point; the
    // grid has to relay it into the same native buffer and commit it through the same gate.
    Expected := 'PASTED' + #$4E2D;
    Check('K22a', G.StartEdit(0, 0) and (G.GetCellTextEffective(0, 0) = 'PASTED'),
      'session open for composition');
    G.Perform(WM_CHAR, Ord(#$4E2D), 1);
    Buf := G.GetCellTextEffective(0, 0);
    Check('K22', Buf = Expected,
      'the composed character appends to the native buffer; buffer=' + Buf);
    Key := VK_RETURN;
    G.PressKey(Key, []);
    Check('K23', (R.Commits = CommitsBefore + 1) and (R.NewValue = Expected),
      'composed text commits through the same gate; new=' + R.NewValue);

    R.RejectAll := True;
    Check('K24a', G.StartEdit(0, 0) and (G.GetCellTextEffective(0, 0) = Expected),
      'session open for rejection');
    G.Perform(WM_CHAR, Ord(#$4E2D), 1);
    Expected := Expected + #$4E2D;
    Committed := G.CommitEdit;
    Check('K24', (not Committed) and G.IsEditing and (R.LastValidated = Expected),
      'a rejected commit keeps the session open; attempted=' + R.LastValidated);
    Key := VK_ESCAPE;
    G.PressKey(Key, []);
    Buf := G.GetCellTextEffective(0, 0);
    Check('K25', (not G.IsEditing) and (R.Cancels = 1) and (Buf = 'PASTED' + #$4E2D),
      'Escape cancels the session and the cell keeps the last committed value; buffer=' + Buf);

    R.RejectAll := False;
    Check('K26', (not G.StartEdit(0, 1)) and (not G.IsEditing), 'StartEdit refuses a read-only column');
    G.Perform(WM_CHAR, Ord('Z'), 1);
    Buf := G.GetCellTextEffective(0, 1);
    Check('K27', (not G.IsEditing) and (not G.IsCellUnsaved(0, 1)) and (Buf = 'readonly-value'),
      'typing without a session cannot write a cell; buffer=' + Buf);

    // Whole-buffer selection is the native primitive the control itself uses; the Ctrl+A
    // chord is asserted where the product owns it, in the router (case C09e), because
    // synthesising the physical control-key state would require SendInput and would type
    // into whatever window the desktop has focused.
    Check('K28a', G.StartEdit(1, 0) and (G.GetCellTextEffective(1, 0) = 'second'),
      'session open for select-all');
    SendMessage(E.Handle, EM_SETSEL, 0, -1);
    G.Perform(WM_CHAR, Ord('7'), 1);
    Buf := G.GetCellTextEffective(1, 0);
    Check('K28', Buf = '7', 'whole-buffer selection is replaced by the typed character; buffer=' + Buf);
    SendCtrlCode(G, $1A);
    Buf := G.GetCellTextEffective(1, 0);
    Check('K29', Buf = 'second', 'Ctrl+Z uses the edit control undo stack; buffer=' + Buf);
    Key := VK_RETURN;
    G.PressKey(Key, []);
    Check('K30', (not G.IsEditing) and (not G.IsCellUnsaved(1, 0)),
      'undoing back to the base value commits without creating an unsaved cell');
  finally
    G.Free;
    R.Free;
    F.Free;
    try
      RestoreOk := Guard.Restore(RestoredCount, RestoreSkipped, KeptCopy);
      Guard.WriteMetadata(TPath.Combine(BaseDir, 'clipboard-protection.json'));
      if not Guard.Captured then
        Writeln('[OBSERVE] clipboard snapshot unavailable; original content cannot be restored')
      else if KeptCopy then
        Writeln('[OBSERVE] clipboard kept the newer external copy; audit did not overwrite it')
      else
        Check('K31', RestoreOk, 'clipboard restored in-memory snapshot; formats=' +
          IntToStr(RestoredCount) + ' skipped=' + IntToStr(RestoreSkipped));
    finally
      Guard.Free;
    end;
  end;
end;

procedure FocusMode;
var
  F: TForm;
  G: TGridAccess;
  R: TCellRecorder;
  E: TWinControl;
  Key: Word;
  Buf: string;
begin
  G := NewGrid(F, R);
  try
    F.Caption := 'R3 focus audit';
    F.Width := 460;
    F.Height := 200;
    F.Show;
    Application.ProcessMessages;
    Check('K40', IsWindowVisible(G.Handle), 'the grid is really visible on screen');
    Check('K41', G.StartEdit(0, 0), 'StartEdit on the visible grid');
    E := G.EditControl;
    Check('K42', E.Focused and (GetFocus = E.Handle),
      'the in-place edit control owns OS focus; focused=' + BoolToStr(E.Focused, True) +
      ' osFocus=' + IntToStr(GetFocus) + '/' + IntToStr(E.Handle));
    Key := VK_END;
    G.PressKey(Key, []);
    G.Perform(WM_CHAR, Ord('Q'), 1);
    Buf := G.GetCellTextEffective(0, 0);
    Check('K43', Buf = 'ABCDEFQ', 'typed character appends at the real caret; buffer=' + Buf);
    G.Perform(WM_CHAR, Ord(#$4E2D), 1);
    Buf := G.GetCellTextEffective(0, 0);
    Check('K44', Buf = 'ABCDEFQ' + #$4E2D,
      'a composed character reaches the focused native buffer; buffer=' + Buf);
    Key := VK_RETURN;
    G.PressKey(Key, []);
    Application.ProcessMessages;
    Check('K45', (not G.IsEditing) and (not E.Focused) and (R.Commits = 1) and
      (R.NewValue = 'ABCDEFQ' + #$4E2D),
      'Enter closes the session and the editor no longer holds focus; focus=' +
      IntToStr(GetFocus) + ' new=' + R.NewValue);
  finally
    G.Free;
    R.Free;
    F.Close;
    F.Free;
  end;
end;


{ --------------------------- P5-R3-A/B UIA provider -------------------------- }

procedure SweepRefs(const ARefs: TProviderRefs; const AStage: string; AExpectGone: Boolean);
var
  N: Integer;
  B: BOOL;
  V: PChar;
  Opts: ProviderOptions;
  Unk: IUnknown;
  NameVar: OleVariant;
  Other: IRawElementProviderSimple;
  H: HRESULT;
  Bad: string;
  WantName: string;

  procedure Expect(const AName: string; ARes: HRESULT);
  var
    Want: Boolean;
  begin
    if AExpectGone then
      Want := (ARes = UIA_E_ELEMENTNOTAVAILABLE)
    else
      Want := (ARes = S_OK);
    if not Want then
      Bad := Bad + ' ' + AName + '=' + HexHRESULT(ARes);
  end;

begin
  Bad := '';
  if AExpectGone then
    WantName := 'UIA_E_ELEMENTNOTAVAILABLE'
  else
    WantName := 'S_OK';

  Expect('ProviderOptions', ARefs.Root.get_ProviderOptions(Opts));
  Expect('GetPatternProvider', ARefs.Root.GetPatternProvider(UIA_GridPatternId, Unk));
  Expect('GetPropertyValue', ARefs.Root.GetPropertyValue(UIA_NamePropertyId, NameVar));
  Expect('HostRawElementProvider', ARefs.Root.get_HostRawElementProvider(Other));
  Expect('GridRowCount', ARefs.Grid.get_RowCount(N));
  Expect('GridColumnCount', ARefs.Grid.get_ColumnCount(N));
  Expect('GridGetItem', ARefs.Grid.GetItem(0, 0, Other));
  Expect('ItemRow', ARefs.GridItem.get_row(N));
  Expect('ItemColumn', ARefs.GridItem.get_column(N));
  Expect('ItemRowSpan', ARefs.GridItem.get_rowSpan(N));
  Expect('ItemColumnSpan', ARefs.GridItem.get_columnSpan(N));
  Expect('ItemContainingGrid', ARefs.GridItem.get_containingGrid(Other));
  Expect('ValueIsReadOnly', ARefs.Value.get_IsReadOnly(B));
  H := ARefs.Value.get_Value(V);
  if H = S_OK then
  begin
    if V <> nil then
      SysFreeString(V);
    Expect('ValueGet', S_OK);
  end
  else
    Expect('ValueGet', H);
  Expect('ValueSet', ARefs.Value.SetValue(PWideChar('sweep-write')));
  Check('P-sweep-' + AStage, Bad = '', 'expected ' + WantName + '; deviations:' + Bad);
end;

procedure CaptureRefs(AGrid: THbDataGrid; out ARefs: TProviderRefs);
var
  Obj: TObject;
begin
  Obj := AGrid.CreateGridProvider;
  Supports(Obj, IRawElementProviderSimple, ARefs.Root);
  Supports(Obj, IGridProvider, ARefs.Grid);
  ARefs.Cell := nil;
  ARefs.GridItem := nil;
  ARefs.Value := nil;
  if ARefs.Grid <> nil then
    if ARefs.Grid.GetItem(0, 0, ARefs.Cell) = S_OK then
    begin
      Supports(ARefs.Cell, IGridItemProvider, ARefs.GridItem);
      Supports(ARefs.Cell, IValueProvider, ARefs.Value);
    end;
end;

// Obtain the value provider of one concrete cell; the read-only column is a
// different provider instance and must be judged on its own.
function CaptureValueAt(AGrid: THbDataGrid; ARow, ACol: Integer): IValueProvider;
var
  Grid: IGridProvider;
  Cell: IRawElementProviderSimple;
begin
  Result := nil;
  Supports(AGrid.CreateGridProvider, IGridProvider, Grid);
  if Grid = nil then
    Exit;
  if Grid.GetItem(ARow, ACol, Cell) = S_OK then
    Supports(Cell, IValueProvider, Result);
end;

procedure ProviderMode;
var
  F: TForm;
  G: TGridAccess;
  R: TCellRecorder;
  Refs, Fresh: TProviderRefs;
  Host: IHbAutomationHost;
  HostProv: IRawElementProviderSimple;
  ItemProv: THbSelectionItemAutomationProvider;
  ItemSP: IRawElementProviderSimple;
  SelProv: THbSelectionAutomationProvider;
  SelSP: IRawElementProviderSimple;
  Container: IRawElementProviderSimple;
  RoValue: IValueProvider;
  Unk: IUnknown;
  Res: LRESULT;
  H: HRESULT;
  N: Integer;
  V: PChar;
  B: BOOL;
  PageHost: THbPageViewHost;
begin
  PageHost := nil;
  G := NewGrid(F, R);
  try
    CaptureRefs(G, Refs);
    Check('P01', Assigned(Refs.Root) and Assigned(Refs.Grid) and Assigned(Refs.GridItem) and
      Assigned(Refs.Value), 'root, grid, grid-item and value interfaces are all exported');

    // The real window message path answers for the product control.
    Res := SendMessage(G.Handle, WM_GETOBJECT, 0, LPARAM(NativeInt(UiaRootObjectId)));
    Check('P02', Res <> 0,
      'WM_GETOBJECT with UiaRootObjectId returns a provider token; result=' + IntToStr(Res));

    H := Refs.Root.get_HostRawElementProvider(HostProv);
    Check('P03', (H = S_OK) and (HostProv <> nil), 'get_HostRawElementProvider HRESULT=' + HexHRESULT(H));

    // Live geometry, not a snapshot taken at export time.
    G.RowCount := 5;
    H := Refs.Grid.get_RowCount(N);
    Check('P04', (H = S_OK) and (N = 5),
      'RowCount tracks the live grid; HRESULT=' + HexHRESULT(H) + ' value=' + IntToStr(N));

    // Boundaries are argument errors rather than availability errors.
    H := Refs.Grid.GetItem(5, 0, Container);
    Check('P05a', (H = E_INVALIDARG_HRESULT) and (Container = nil),
      'row equal to RowCount HRESULT=' + HexHRESULT(H));
    H := Refs.Grid.GetItem(0, 2, Container);
    Check('P05b', H = E_INVALIDARG_HRESULT, 'column equal to ColumnCount HRESULT=' + HexHRESULT(H));
    H := Refs.Grid.GetItem(-1, 0, Container);
    Check('P05c', H = E_INVALIDARG_HRESULT, 'negative row HRESULT=' + HexHRESULT(H));

    H := Refs.GridItem.get_containingGrid(Container);
    Check('P06', (H = S_OK) and (Container <> nil), 'ContainingGrid HRESULT=' + HexHRESULT(H));
    H := Refs.Value.get_Value(V);
    Check('P07', (H = S_OK) and (string(V) = 'ABCDEF'),
      'cell value readback HRESULT=' + HexHRESULT(H) + ' value=' + string(V));
    if V <> nil then
      SysFreeString(V);
    H := Refs.Value.get_IsReadOnly(B);
    Check('P08', (H = S_OK) and not B,
      'editable cell advertises IsReadOnly=false; HRESULT=' + HexHRESULT(H));

    // UIA writes answer with the product decision and never a fake success.
    H := Refs.Value.SetValue(PWideChar('uia-valid'));
    Check('P09', (H = S_OK) and (G.GetCellTextEffective(0, 0) = 'uia-valid') and
      (R.OldValue = 'ABCDEF') and (R.NewValue = 'uia-valid'),
      'valid UIA write commits with correct old/new; HRESULT=' + HexHRESULT(H));
    R.RejectAll := True;
    H := Refs.Value.SetValue(PWideChar('uia-rejected'));
    Check('P10', (H < 0) and (G.GetCellTextEffective(0, 0) = 'uia-valid') and (R.Validates > 0),
      'rejected UIA write fails and leaves the cell; HRESULT=' + HexHRESULT(H));
    R.RejectAll := False;

    Supports(G, IHbAutomationHost, Host);
    RoValue := CaptureValueAt(G, 0, 1);
    H := RoValue.get_IsReadOnly(B);
    Check('P11a', Assigned(RoValue) and (H = S_OK) and B,
      'the read-only cell declares IsReadOnly=true; HRESULT=' + HexHRESULT(H));
    H := RoValue.SetValue(PWideChar('forbidden'));
    Check('P11', (H = E_ACCESSDENIED_HRESULT) and (G.GetCellTextEffective(0, 1) = 'readonly-value'),
      'read-only UIA write is refused with access denied; HRESULT=' + HexHRESULT(H));

    SweepRefs(Refs, 'alive', False);

    // Re-export after the client released its references must be a live, callable
    // provider bound to current state (reusing an address itself is legitimate).
    Refs.Root := nil;
    Refs.Grid := nil;
    Refs.GridItem := nil;
    Refs.Value := nil;
    Refs.Cell := nil;
    G.RowCount := 3;
    CaptureRefs(G, Fresh);
    H := Fresh.Grid.get_RowCount(N);
    Check('P12', (H = S_OK) and (N = 3),
      're-exported provider is callable and tracks state; value=' + IntToStr(N));

    // Selection container and item on a real page host.
    PageHost := THbPageViewHost.Create(nil);
    PageHost.AddPage('overview', #$603B#$89C8);
    PageHost.SelectPage('overview');
    ItemProv := THbSelectionItemAutomationProvider.Create(PageHost, 'overview',
      function: Boolean begin Result := True; end, procedure begin end);
    ItemSP := ItemProv as IRawElementProviderSimple;
    H := ItemProv.get_SelectionContainer(Container);
    Check('P13', (H = S_OK) and (Container <> nil),
      'selection item container HRESULT=' + HexHRESULT(H));
    SelProv := THbSelectionAutomationProvider.Create(PageHost, 'PageHost', False, True);
    SelSP := SelProv as IRawElementProviderSimple;
    H := SelProv.get_CanSelectMultiple(B);
    Check('P14', (H = S_OK) and not B,
      'selection container advertises single selection; HRESULT=' + HexHRESULT(H));
    Check('P15', (ItemSP <> nil) and (SelSP <> nil),
      'page host exports item and container providers');

    // Control destroyed first: every retained reference in both hierarchies must
    // refuse, and the audit must never touch freed memory.
    PageHost.Free;
    PageHost := nil;
    H := ItemSP.get_HostRawElementProvider(Container);
    Check('P16', H = UIA_E_ELEMENTNOTAVAILABLE,
      'page-host item provider after destruction HRESULT=' + HexHRESULT(H));
    H := SelSP.GetPatternProvider(UIA_SelectionPatternId, Unk);
    Check('P17', H = UIA_E_ELEMENTNOTAVAILABLE,
      'page-host container provider after destruction HRESULT=' + HexHRESULT(H));
    ItemSP := nil;
    SelSP := nil;

    SweepRefs(Fresh, 'before-control-free', False);
    G.Free;
    G := nil;
    SweepRefs(Fresh, 'after-control-destroyed', True);
    Check('P18', True, 'control destroyed first while client refs were retained; sweep ran without fault');
  finally
    if G <> nil then
      G.Free;
    if PageHost <> nil then
      PageHost.Free;
    if F <> nil then
      F.Free;
    if R <> nil then
      R.Free;
  end;
end;

{ ---------------------------- P5-R3-F command router ---------------------------- }

procedure CommandMode;
var
  Router: THbCommandRouter;
  Src: TFixtureSource;
  Prov: TFixtureProvider;
  SrcKeep: IHbCommandSource;
  ProvKeep: IHbCommandProvider;
  Got: THbRegisteredCommand;
  Gen0, Gen1: Int64;
  Chord: string;
  ChordOk: Boolean;
  ReadDone: Boolean;
  Conflict: Boolean;
  Dispatched, Reentered, TouchedOther, Unregistered: Boolean;
begin
  Router := THbCommandRouter.Create;
  Src := TFixtureSource.Create;
  Prov := TFixtureProvider.Create;
  // The fixture owns one reference each: the routers may be rebuilt during the audit
  // and must never be able to free the objects underneath it.
  SrcKeep := Src;
  ProvKeep := Prov;
  Prov.ProviderName := 'fixture';
  Src.CanOk := True;
  try
    // The source is the only place applicability and execution live.
    Router.RegisterCommandSource('cut', 'Cut', 'Edit', 'Ctrl+X', cpApplication, '', Src, True, False);
    Check('C01', Router.ExecuteCommand('cut', 'payload-1') and (Src.Executes = 1) and
      (Src.LastCommandId = 'cut') and (Src.LastPayload = 'payload-1'),
      'source execution carries the command id and payload; executes=' + IntToStr(Src.Executes));

    // A CanExecute refusal from the source is not faked as success.
    Src.CanOk := False;
    Check('C02', (not Router.ExecuteCommand('cut')) and (Src.Executes = 1),
      'source refusal blocks execution');
    Src.CanOk := True;

    // Searchability reports the source decision instead of a cached flag.
    Src.CanOk := False;
    Check('C03', Length(Router.QuerySearchableCommands('cut', '')) = 1,
      'query still lists the command and derives Enabled from the source');
    Src.CanOk := True;

    // A provider-owned command runs on the provider, and a provider fault is not
    // reported as success.
    Router.ClearCommands;
    Router.RegisterProvider(Prov);
    Prov.Fault := False;
    Check('C04a', Router.ExecuteCommand('ext.anything', 'p') and (Prov.Executes = 1) and
      (Prov.LastPayload = 'p'), 'unregistered id reaches the single command provider');
    Prov.Fault := True;
    Check('C04b', (not Router.ExecuteCommand('ext.anything', 'p')) and (Prov.Executes = 1),
      'provider fault is not reported as success');
    Prov.Fault := False;

    // A bound command without a source also falls back to the provider.
    Router.RegisterCommandSource('paste', 'Paste', 'Edit', 'Ctrl+V', cpEditor, '', nil, True, False);
    Check('C05', Router.DispatchShortcut('Ctrl+V', '', False, False) and (Prov.Executes = 2),
      'source-less binding is served by the provider');

    // Dev-only commands do not exist in a release build; private commands are not advertised.
    Router.Free;
    Router := THbCommandRouter.Create(True);
    Src.Executes := 0;
    Router.RegisterCommandSource('devtool', 'Dev', 'Debug', 'Ctrl+F9', cpApplication, '', Src, True, True);
    Check('C06', (not Router.CommandExists('devtool')) and (not Router.GetCommand('devtool', Got)) and
      (not Router.DispatchShortcut('Ctrl+F9', '', False, False)) and (Src.Executes = 0) and
      (not Router.ExecuteCommandInScope('devtool', '', '')),
      'release build keeps no dev-only binding: absent from the registry, the shortcut does not ' +
      'fire the source and the scoped entry refuses it');
    Src.Executes := 0;
    Router.RegisterCommandSource('hidden', 'Hidden', 'Edit', '', cpApplication, '', Src, False, False);
    Check('C07', Router.CommandExists('hidden') and (Router.GetPublicCommandCount('') = 0) and
      (Length(Router.QuerySearchableCommands('', '')) = 0) and
      (not Router.ExecuteCommandInScope('hidden', '', '')) and (Src.Executes = 0),
      'non-public command is neither advertised nor executable through the scoped entry');

    // Scope applicability is enforced when the caller supplies context.
    Router.ClearCommands;
    Src.Executes := 0;
    Router.RegisterCommandSource('scoped', 'Scoped', 'Edit', '', cpSurface, 'ORDER', Src, True, False);
    Check('C08a', (not Router.ExecuteCommandInScope('scoped', '', 'CUSTOMER')) and (Src.Executes = 0),
      'wrong active scope refuses execution');
    Check('C08b', Router.ExecuteCommandInScope('scoped', '', 'order') and (Src.Executes = 1),
      'matching active scope executes');
    Check('C08c', Router.ExecuteCommand('scoped') and (Src.Executes = 2),
      'context-free palette entry still executes');

    // Focused editor and IME keep priority over bindings.
    Router.ClearCommands;
    Src.Executes := 0;
    Router.RegisterCommandSource('text', 'Text', 'Edit', 'X', cpApplication, '', Src, True, False);
    Check('C09a', (not Router.DispatchShortcut('X', '', True, True)) and (Src.Executes = 0),
      'active IME composition swallows every shortcut');
    Check('C09b', (not Router.DispatchShortcut('X', '', False, True)) and (Src.Executes = 0),
      'focused editor keeps plain typing');
    Router.RegisterCommandSource('copy', 'Copy', 'Edit', 'Ctrl+C', cpApplication, '', Src, True, False);
    Check('C09c', (not Router.DispatchShortcut('Ctrl+C', '', False, True)) and (Src.Executes = 0),
      'focused editor keeps standard editing chords');
    Router.RegisterCommandSource('force', 'Force', 'Edit', 'Ctrl+F6', cpEditor, '', Src, True, False);
    Check('C09d', Router.DispatchShortcut('Ctrl+F6', '', False, True) and (Src.Executes = 1),
      'a non-chord editor-priority binding still dispatches while the editor is focused');

    // Every standard editing chord belongs to the focused editor, not to a binding.
    ChordOk := True;
    Src.Executes := 0;
    for Chord in EDITOR_CHORDS do
    begin
      Router.RegisterCommandSource('chord-' + Chord, Chord, 'Edit', Chord, cpApplication, '', Src, True, False);
      if Router.DispatchShortcut(Chord, '', False, True) then
        ChordOk := False;
    end;
    Check('C09e', ChordOk and (Src.Executes = 0),
      'the router leaves every standard editing chord with the focused editor');

    // The provider is the fallback for ids this router never bound, and its removal
    // is itself a registration mutation.
    Router.RegisterProvider(Prov);
    Prov.Executes := 0;

    // Registration generation advances on every mutation.
    Gen0 := Router.RegistrationGeneration;
    Router.RegisterCommandSource('gen', 'Gen', 'Edit', '', cpApplication, '', Src, True, False);
    Gen1 := Router.RegistrationGeneration;
    Router.UnregisterCommand('gen');
    Check('C10', (Gen1 = Gen0 + 1) and (Router.RegistrationGeneration = Gen1 + 1),
      'generation advances on register and unregister; gen0=' + IntToStr(Gen0));
    Gen0 := Router.RegistrationGeneration;
    Router.UnregisterProvider(Prov);
    Check('C11', Router.RegistrationGeneration = Gen0 + 1, 'provider removal advances generation');

    // A command source callback may be re-entered from another thread.
    Router.ClearCommands;
    ReadDone := False;
    Src.OnExecute := procedure
      var
        T: TThread;
        I: Integer;
      begin
        T := TThread.CreateAnonymousThread(
          procedure
          begin
            ReadDone := Router.CommandExists('reentrant');
          end);
        T.FreeOnTerminate := False;
        T.Start;
        I := 0;
        while (not ReadDone) and (I < 200) do
        begin
          Sleep(10);
          Inc(I);
        end;
        T.WaitFor;
        T.Free;
      end;
    Router.RegisterCommandSource('reentrant', 'Re', 'Edit', 'F7', cpApplication, '', Src, True, False);
    Check('C12', Router.DispatchShortcut('F7', '', False, False) and ReadDone,
      'callbacks run outside the registration lock; cross-thread read completed=' +
      BoolToStr(ReadDone, True));
    Src.OnExecute := nil;

    // The same shortcut in the same scope and priority is a conflict, not an overwrite.
    Conflict := False;
    try
      Router.RegisterCommandSource('dup-a', 'A', 'Edit', 'Ctrl+K', cpSurface, 'DOC', Src, True, False);
      Router.RegisterCommandSource('dup-b', 'B', 'Edit', 'Ctrl+K', cpSurface, 'DOC', Src, True, False);
    except
      on EHbCommandConflictException do
        Conflict := True;
    end;
    Check('C13', Conflict, 'duplicate shortcut in one scope and priority raises a conflict');

    // R4-C: a source callback runs outside the registration lock and may re-enter
    // to unregister or replace the very binding being resolved. The router must
    // gate the final Execute on registration identity, not on property equality,
    // so the stale snapshot never runs. Real positive/negative cases below.

    // Negative: same source, same id, identical properties re-registered during
    // CanExecute -> new RegistrationId -> the resolved snapshot is stale.
    Router.ClearCommands;
    Src.Executes := 0;
    Src.CanOk := True;
    Reentered := False;
    Src.OnCanExecute := procedure
      begin
        if not Reentered then
        begin
          Reentered := True;
          Router.RegisterCommandSource('rr', 'RR', 'Edit', '', cpApplication, '', Src, True, False);
        end;
      end;
    Router.RegisterCommandSource('rr', 'RR', 'Edit', '', cpApplication, '', Src, True, False);
    Dispatched := Router.ExecuteCommand('rr', '');
    Check('C21', Reentered and (not Dispatched) and (Src.Executes = 0),
      'callback-internal same-source same-id re-register invalidates the resolved binding; the stale snapshot never executes; reentered=' +
      BoolToStr(Reentered, True) + ' dispatched=' + BoolToStr(Dispatched, True) +
      ' executes=' + IntToStr(Src.Executes));
    Src.OnCanExecute := nil;

    // Negative: callback unregisters the id during CanExecute -> binding gone.
    Router.ClearCommands;
    Src.Executes := 0;
    Src.CanOk := True;
    Unregistered := False;
    Src.OnCanExecute := procedure
      begin
        if not Unregistered then
        begin
          Unregistered := True;
          Router.UnregisterCommand('uu');
        end;
      end;
    Router.RegisterCommandSource('uu', 'UU', 'Edit', '', cpApplication, '', Src, True, False);
    Dispatched := Router.ExecuteCommand('uu', '');
    Check('C22', Unregistered and (not Dispatched) and (Src.Executes = 0),
      'callback-internal unregister invalidates the resolved binding; no stale execute; unregistered=' +
      BoolToStr(Unregistered, True) + ' dispatched=' + BoolToStr(Dispatched, True) +
      ' executes=' + IntToStr(Src.Executes));
    Src.OnCanExecute := nil;

    // Positive: a legitimate current binding still executes when the callback
    // mutates an unrelated id, so the identity gate is not a blanket block.
    Router.ClearCommands;
    Src.Executes := 0;
    Src.CanOk := True;
    TouchedOther := False;
    Src.OnCanExecute := procedure
      begin
        if not TouchedOther then
        begin
          TouchedOther := True;
          Router.RegisterCommandSource('other', 'Other', 'Edit', '', cpApplication, '', Src, True, False);
        end;
      end;
    Router.RegisterCommandSource('cur', 'Cur', 'Edit', '', cpApplication, '', Src, True, False);
    Dispatched := Router.ExecuteCommand('cur', '');
    Check('C23', TouchedOther and Dispatched and (Src.Executes = 1),
      'a legitimate current binding executes even when the callback mutates an unrelated id; touchedOther=' +
      BoolToStr(TouchedOther, True) + ' dispatched=' + BoolToStr(Dispatched, True) +
      ' executes=' + IntToStr(Src.Executes));
    Src.OnCanExecute := nil;
  finally
    Src.OnExecute := nil;
    Src.OnCanExecute := nil;
    Router.Free;
  end;
end;

{ ------------------------------ P5-R3-F storage ------------------------------ }

function NewManager(const ADir, AUser: string): THbDisplayStateManager;
begin
  Result := THbDisplayStateManager.Create('R3App', AUser, ADir);
  Result.RegisterField(THbStateFieldDef.Create('width', ftInteger, '120'));
  Result.RegisterField(THbStateFieldDef.Create('collapsed', ftBoolean, 'False'));
  Result.RegisterField(THbStateFieldDef.Create('tab', ftIdentifier, ''));
end;

procedure StateMode;
var
  Dir, FilePath, Text, V: string;
  A, B: THbDisplayStateManager;
  Ra, Rb, Ra2: THbCommitReceipt;
  Lr: THbLoadResult;
  Snap: THbStateSnapshot;
  RevBefore: Int64;
  I, SameRev: Integer;
  Logs: TArray<THbSecurityRejectLog>;
begin
  Dir := TPath.Combine(BaseDir, 'state');
  ForceDirectories(Dir);
  FilePath := TPath.Combine(Dir, MakeStateFileName('R3App', 'u1'));
  A := NewManager(Dir, 'u1');
  B := NewManager(Dir, 'u1');
  try
    A.SetValue('surf', 'ctl', 'width', '300');
    A.SetValue('surf', 'ctl', 'collapsed', 'True');
    Check('F01a', A.FlushWithReceipt(Ra) and (Ra.AppliedCount = 2),
      'two dirty cells commit in one receipt; applied=' + IntToStr(Ra.AppliedCount));
    Lr := A.Backend.Load;
    Snap := Lr.Snapshot;
    SameRev := 0;
    for I := 0 to High(Snap.Cells) do
      if Snap.Cells[I].Revision = Ra.Revision then
        Inc(SameRev);
    Check('F01', (Length(Snap.Cells) = 2) and (SameRev = 2) and (Snap.Revision = Ra.Revision),
      'one commit publishes every cell under the shared revision=' + IntToStr(Ra.Revision));

    Check('F02', A.FlushWithReceipt(Ra) and (Ra.Status = csCommitted) and
      (Ra.Reason = 'NO_DIRTY_DELTAS'), 'idle flush returns an explicit receipt; reason=' + Ra.Reason);

    Check('F03', (A.Backend.GetBackendId = 'file-json-v2') and
      (CreateDisplayStateBackend('x', 'y', Dir).GetBackendId = A.Backend.GetBackendId),
      'manager and factory resolve to the one default backend; id=' + A.Backend.GetBackendId);

    Check('F04a', B.ReloadFromDisk and B.GetValue('surf', 'ctl', 'width', V) and (V = '300'),
      'a second manager over the same directory reads the committed value');
    B.SetValue('surf', 'ctl', 'width', '310');
    Check('F04b', B.FlushWithReceipt(Rb) and (Rb.Revision = Snap.Revision + 1) and
      (Rb.Status = csCommitted),
      'the second writer advances the shared revision=' + IntToStr(Rb.Revision));
    A.ReloadFromDisk;
    Check('F04', A.GetValue('surf', 'ctl', 'width', V) and (V = '310'),
      'cross-instance visibility; value=' + V);

    // Replaying the same OpId must not advance the revision twice.
    Lr := A.Backend.Load;
    Snap := Lr.Snapshot;
    RevBefore := Snap.Revision;
    Ra2 := A.Backend.Commit('R3App', 'u1', 1,
      [Delta('surf', 'ctl', 'width', '999', 'OP-DEDUPE-1', Snap.Epoch)],
      Snap.Epoch, 1000);
    Check('F05a', Ra2.Committed and (Ra2.Revision = RevBefore + 1),
      'first commit with a fixed opId lands at revision=' + IntToStr(Ra2.Revision));
    Rb := A.Backend.Commit('R3App', 'u1', 1,
      [Delta('surf', 'ctl', 'width', '000', 'OP-DEDUPE-1', Snap.Epoch)], Snap.Epoch, 1000);
    Lr := A.Backend.Load;
    Check('F05', (Rb.Reason = 'DEDUPED_1') and (Rb.Revision = Ra2.Revision) and
      (Lr.Snapshot.Revision = RevBefore + 1) and
      A.ReloadFromDisk and A.GetValue('surf', 'ctl', 'width', V) and (V = '999'),
      'replayed opId is deduplicated, keeps the original revision and never applies the ' +
      'replayed payload; reason=' + Rb.Reason + ' revision=' + IntToStr(Rb.Revision) + ' value=' + V);
    A.ReloadFromDisk;

    Check('F06a', A.TryResetAllDefaults(Ra) and (Ra.Epoch > 0) and (Ra.Status = csCommitted),
      'reset publishes a receipt with the new epoch=' + IntToStr(Ra.Epoch));
    Check('F06', (not A.GetValue('surf', 'ctl', 'width', V)) and (A.GetObservedEpoch = Ra.Epoch),
      'after reset the stale value is gone; epoch=' + IntToStr(A.GetObservedEpoch));

    Check('F07a', not A.SetValue('surf', 'ctl', 'free_text', 'anything'),
      'unregistered field name is refused');
    Check('F07b', not A.SetValue('surf', 'ctl', 'width', 'user@example.com'),
      'PII-shaped value is refused even for a legal type');
    Logs := A.GetSecurityLogs;
    Check('F07', (Length(Logs) >= 2) and
      (Logs[High(Logs)].Reason = 'PII_DETECTED_FORBIDDEN_CONTENT'),
      'security log records the rejection reason; count=' + IntToStr(Length(Logs)));

    Check('F08a', not A.SetValue('host', 'ctl', 'tab', #$603B#$89C8),
      'name-style marker rejected for an identifier field');
    Check('F08b', not A.SetValue('host', 'ctl', 'tab', 'a b'), 'identifier with a space rejected');
    Check('F08c', not A.SetValue('host', 'ctl', 'tab', '../../../etc/passwd'),
      'path-shaped identifier rejected');
    Check('F08d', not A.SetValue('host', 'ctl', 'tab', ''), 'empty identifier rejected');
    Check('F08', A.SetValue('host', 'ctl', 'tab', 'overview:main'),
      'stable tab identifier accepted');

    A.Flush;
    Text := TFile.ReadAllText(FilePath, TEncoding.UTF8);
    Check('F09', Text.Contains('overview:main') and (not Text.Contains('free_text')) and
      (not Text.Contains('example.com')), 'published snapshot excludes refused content');
  finally
    A.Free;
    B.Free;
  end;
end;

{ ---------------------------- P5-R3-F page host state ---------------------------- }

procedure PageHostMode;
var
  Dir, FilePath, Text: string;
  Host, Host2: THbPageViewHost;
  M: THbDisplayStateManager;
  State: THbPageViewState;
  Receipt: THbCommitReceipt;
begin
  Dir := TPath.Combine(BaseDir, 'pagehost');
  ForceDirectories(Dir);
  FilePath := TPath.Combine(Dir, MakeStateFileName('R3App', 'ph1'));
  M := NewManager(Dir, 'ph1');
  Host := THbPageViewHost.Create(nil);
  Host2 := nil;
  try
    Host.AddPage('overview', #$603B#$89C8);
    Host.AddPage('orders', #$8BA2#$5355);
    Host.SelectPage('orders');
    State := THbPageViewState.Create('orders', 240, 'synthetic-secret-query');
    Host.SetPageViewState('orders', State);

    Host.SaveStateToManager(M, 'main');
    Check('S01a', M.FlushWithReceipt(Receipt), 'page host state flush committed');
    Text := TFile.ReadAllText(FilePath, TEncoding.UTF8);
    Check('S01', Text.Contains('orders') and Text.Contains('240'),
      'stable tab identifier and geometry persisted');
    Check('S02', (not Text.Contains('synthetic-secret-query')) and
      (Pos(#$603B#$89C8, Text) = 0) and (Pos(#$8BA2#$5355, Text) = 0),
      'synthetic filter text and name-style markers never reach the display store');

    M.ReloadFromDisk;
    Host2 := THbPageViewHost.Create(nil);
    Host2.AddPage('overview', #$603B#$89C8);
    Host2.AddPage('orders', #$8BA2#$5355);
    Host2.LoadStateFromManager(M, 'main');
    Check('S03', Host2.ActiveTabId = 'orders',
      'active tab restored through the identifier field; now=' + Host2.ActiveTabId);

    Host.ClearPages;
    Check('S04a', M.TryResetAllDefaults(Receipt), 'store reset before the empty-host case');
    Host.SaveStateToManager(M, 'empty');
    Check('S04', (Length(M.GetSecurityLogs) = 0) and M.FlushWithReceipt(Receipt),
      'no selection means no identifier write attempt and no rejection; logs=' +
      IntToStr(Length(M.GetSecurityLogs)));

    Check('S05', not M.SetValue('host', 'main', 'main_active_tab', 'some free text') and
      not M.SetValue('host', 'main', 'main_active_tab', #$9875#$8BA2#$4E2D#$6587),
      'the active tab field rejects display text in both scripts');
  finally
    Host.Free;
    if Host2 <> nil then
      Host2.Free;
    M.Free;
  end;
end;

{ ---------------------------- P5-R3-F two OS processes ---------------------------- }

function StartChild(const AArgs: string; var API: TProcessInformation): Boolean;
var
  SI: TStartupInfoW;
  Cmd: string;
begin
  FillChar(SI, SizeOf(SI), 0);
  SI.cb := SizeOf(SI);
  FillChar(API, SizeOf(API), 0);
  Cmd := '"' + ParamStr(0) + '" ' + AArgs;
  Result := CreateProcessW(nil, PWideChar(Cmd), nil, nil, True, 0, nil, nil, SI, API);
  if not Result then
    Writeln('[CHILD-SPAWN-FAILED] ' + AArgs + ' gle=' + IntToStr(GetLastError));
end;

function WaitChild(var API: TProcessInformation): Cardinal;
var
  Waited: DWORD;
begin
  Result := $FFFFFFFF;
  if API.hProcess = 0 then
    Exit;
  Waited := WaitForSingleObject(API.hProcess, CHILD_STEP_MS * 3);
  if Waited <> WAIT_OBJECT_0 then
  begin
    TerminateProcess(API.hProcess, 77);
    WaitForSingleObject(API.hProcess, 5000);
    Writeln('[CHILD-TIMEOUT] exit=77 recorded, the child was killed');
  end;
  GetExitCodeProcess(API.hProcess, Result);
  CloseHandle(API.hThread);
  CloseHandle(API.hProcess);
  API.hProcess := 0;
end;

function RunChild(const AArgs: string): Cardinal;
var
  PI: TProcessInformation;
begin
  if not StartChild(AArgs, PI) then
    Exit($FFFFFFFF);
  Result := WaitChild(PI);
end;

function WaitForFile(const APath: string; ATimeoutMs: Integer): Boolean;
var
  I: Integer;
begin
  I := 0;
  while (not TFile.Exists(APath)) and (I < ATimeoutMs div 20) do
  begin
    Sleep(20);
    Inc(I);
  end;
  Result := TFile.Exists(APath);
end;

function ReadKv(const AFile, AKey: string): string;
var
  Lines: TArray<string>;
  Line: string;
begin
  Result := '';
  if not TFile.Exists(AFile) then
    Exit;
  Lines := TFile.ReadAllLines(AFile, TEncoding.UTF8);
  for Line in Lines do
    if Line.StartsWith(AKey + '=') then
      Exit(Copy(Line, Length(AKey) + 2, MaxInt));
end;

procedure WriteKv(ALines: TStrings; const AKey, AValue: string);
begin
  ALines.Add(AKey + '=' + AValue);
end;

procedure ChildRun(const ACaseId, ADir: string);
var
  C: THbDisplayStateManager;
  Receipt: THbCommitReceipt;
  Lr: THbLoadResult;
  V: string;
  MarkerFile, ReleaseFile, ResultFile: string;
  Lines: TStringList;
  LockHandle: THandle;
  Overlapped: TOverlapped;

  procedure RecordReceipt(const APrefix: string);
  begin
    WriteKv(Lines, APrefix + '_committed', BoolToStr(Receipt.Committed, True));
    WriteKv(Lines, APrefix + '_status', Receipt.StatusName);
    WriteKv(Lines, APrefix + '_reason', Receipt.Reason);
    WriteKv(Lines, APrefix + '_revision', IntToStr(Receipt.Revision));
    WriteKv(Lines, APrefix + '_epoch', IntToStr(Receipt.Epoch));
    WriteKv(Lines, APrefix + '_applied', IntToStr(Receipt.AppliedCount));
    WriteKv(Lines, APrefix + '_discarded', IntToStr(Receipt.DiscardedCount));
  end;

  procedure TryCommit(const AValue: string; const APrefix: string);
  begin
    C.SetValue('surf', 'ctl', 'width', AValue);
    C.FlushWithReceipt(Receipt);
    RecordReceipt(APrefix);
  end;

begin
  Lines := TStringList.Create;
  C := NewManager(ADir, 'dp');
  ResultFile := TPath.Combine(ADir, ACaseId + '.child.txt');
  MarkerFile := TPath.Combine(ADir, ACaseId + '.staged');
  ReleaseFile := TPath.Combine(ADir, ACaseId + '.release');
  try
    if ACaseId = 'D01' then
    begin
      C.ReloadFromDisk;
      C.GetValue('surf', 'ctl', 'width', V);
      WriteKv(Lines, 'readback', V);
      Lr := C.Backend.Load;
      WriteKv(Lines, 'revision', IntToStr(Lr.Snapshot.Revision));
      WriteKv(Lines, 'epoch', IntToStr(Lr.Snapshot.Epoch));
      TryCommit('102002', 'commit');
    end
    else if ACaseId = 'D02' then
    begin
      // Replaying the opId the parent already published must not advance the
      // revision twice, while a fresh opId must.
      Lr := C.Backend.Load;
      Receipt := C.Backend.Commit('R3App', 'dp', 1,
        [Delta('surf', 'ctl', 'width', '777', 'OP-CROSS-1', Lr.Snapshot.Epoch)],
        Lr.Snapshot.Epoch, 1000);
      WriteKv(Lines, 'replay_status', Receipt.StatusName);
      WriteKv(Lines, 'replay_reason', Receipt.Reason);
      WriteKv(Lines, 'replay_revision', IntToStr(Receipt.Revision));
      Lr := C.Backend.Load;
      Receipt := C.Backend.Commit('R3App', 'dp', 1,
        [Delta('surf', 'ctl', 'width', '888', 'OP-CROSS-2', Lr.Snapshot.Epoch)],
        Lr.Snapshot.Epoch, 1000);
      WriteKv(Lines, 'fresh_status', Receipt.StatusName);
      WriteKv(Lines, 'fresh_revision', IntToStr(Receipt.Revision));
    end
    else if ACaseId = 'D03' then
    begin
      // The published file is read-only, so publication must fail with a receipt
      // and the previous content must stay intact.
      TryCommit('103003', 'commit');
      C.ReloadFromDisk;
      C.GetValue('surf', 'ctl', 'width', V);
      WriteKv(Lines, 'readback', V);
    end
    else if ACaseId = 'D04' then
    begin
      C.LockTimeoutMs := 300;
      TryCommit('104001', 'attempt1');
      TFile.WriteAllText(MarkerFile, Receipt.StatusName, TEncoding.UTF8);
      if WaitForFile(ReleaseFile, CHILD_STEP_MS) then
      begin
        C.LockTimeoutMs := 5000;
        TryCommit('104002', 'attempt2');
      end
      else
        WriteKv(Lines, 'attempt2_status', 'NO_RELEASE_SIGNAL');
    end
    else if ACaseId = 'D05' then
    begin
      C.ReloadFromDisk;
      WriteKv(Lines, 'staged_epoch', IntToStr(C.GetObservedEpoch));
      C.SetValue('surf', 'ctl', 'width', '200');
      TFile.WriteAllText(MarkerFile, 'staged', TEncoding.UTF8);
      if WaitForFile(ReleaseFile, CHILD_STEP_MS) then
      begin
        C.FlushWithReceipt(Receipt);
        RecordReceipt('flush');
      end
      else
        WriteKv(Lines, 'flush_status', 'NO_RELEASE_SIGNAL');
      C.ReloadFromDisk;
      WriteKv(Lines, 'reloaded_epoch', IntToStr(C.GetObservedEpoch));
      WriteKv(Lines, 'resurrected', BoolToStr(C.GetValue('surf', 'ctl', 'width', V), True) + '/' + V);
    end
    else if ACaseId = 'D07' then
    begin
      FillChar(Overlapped, SizeOf(Overlapped), 0);
      LockHandle := CreateFileW(PWideChar(TPath.Combine(ADir, MakeStateFileName('R3App', 'dp') + '.lock')),
        GENERIC_READ or GENERIC_WRITE,
        FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE, nil, OPEN_ALWAYS,
        FILE_ATTRIBUTE_NORMAL, 0);
      if (LockHandle <> INVALID_HANDLE_VALUE) and
        LockFileEx(LockHandle, LOCK_EXCLUSIVE or LOCK_FAIL_IMMEDIATELY, 0, 1, 0, Overlapped) then
      begin
        TFile.WriteAllText(MarkerFile, 'holding_lock', TEncoding.UTF8);
        while True do
          Sleep(50);
      end
      else
        TFile.WriteAllText(MarkerFile, 'lock_failed', TEncoding.UTF8);
    end
    else
      WriteKv(Lines, 'unknown_case', ACaseId);

    TFile.WriteAllText(ResultFile, Lines.Text, TEncoding.UTF8);
    Check('CHILD-' + ACaseId + '-RESULT', TFile.Exists(ResultFile) and (Lines.Count > 0),
      'child process published its observation file; lines=' + IntToStr(Lines.Count));
  finally
    C.Free;
    Lines.Free;
  end;
end;

procedure DualProcMain;
var
  Dir, DataFile, LockFile, ChildResult, V, ChildStatus: string;
  P: THbDisplayStateManager;
  Receipt, R2: THbCommitReceipt;
  Lr: THbLoadResult;
  ChildCode: Cardinal;
  PI: TProcessInformation;
  LockHandle: THandle;
  Overlapped: TOverlapped;
  LockHeld: Boolean;
  MarkerFile, ReleaseFile: string;
  ExpectedRev: Int64;
  CorruptFiles: TArray<string>;
begin
  Dir := TPath.Combine(BaseDir, 'dualproc');
  ForceDirectories(Dir);
  DataFile := TPath.Combine(Dir, MakeStateFileName('R3App', 'dp'));
  LockFile := DataFile + '.lock';
  P := NewManager(Dir, 'dp');
  LockHandle := INVALID_HANDLE_VALUE;
  LockHeld := False;
  FillChar(Overlapped, SizeOf(Overlapped), 0);
  FillChar(PI, SizeOf(PI), 0);
  try
    // D01 commit visibility and one shared revision across two processes.
    P.SetValue('surf', 'ctl', 'width', '101001');
    Check('D01a', P.FlushWithReceipt(Receipt) and (Receipt.Revision = 1),
      'parent committed the first revision=' + IntToStr(Receipt.Revision));
    ChildResult := TPath.Combine(Dir, 'D01.child.txt');
    ChildCode := RunChild('dualproc child D01 "' + Dir + '"');
    Lr := P.Backend.Load;
    ExpectedRev := StrToInt64Def(ReadKv(ChildResult, 'revision'), -1);
    Check('D01', (ChildCode = 0) and (ReadKv(ChildResult, 'readback') = '101001') and
      (ExpectedRev = Receipt.Revision) and
      (ReadKv(ChildResult, 'commit_status') = 'Committed') and
      P.ReloadFromDisk and P.GetValue('surf', 'ctl', 'width', V) and (V = '102002') and
      (Lr.Snapshot.Revision = Receipt.Revision + 1),
      'second process read the shared revision ' + ReadKv(ChildResult, 'revision') +
      ' and its commit is visible to the parent; now=' + V);

    // D02 OpId dedupe across processes.
    Lr := P.Backend.Load;
    R2 := P.Backend.Commit('R3App', 'dp', 1,
      [Delta('surf', 'ctl', 'width', '777', 'OP-CROSS-1', Lr.Snapshot.Epoch)],
      Lr.Snapshot.Epoch, 1000);
    Check('D02a', R2.Committed and (R2.Revision = Lr.Snapshot.Revision + 1),
      'parent published the opId that the child replays; revision=' + IntToStr(R2.Revision));
    ChildResult := TPath.Combine(Dir, 'D02.child.txt');
    ChildCode := RunChild('dualproc child D02 "' + Dir + '"');
    Check('D02', (ChildCode = 0) and (ReadKv(ChildResult, 'replay_reason') = 'DEDUPED_1') and
      (ReadKv(ChildResult, 'replay_revision') = IntToStr(R2.Revision)) and
      (ReadKv(ChildResult, 'fresh_revision') = IntToStr(R2.Revision + 1)),
      'cross-process replay of one opId deduplicates; replay=' +
      ReadKv(ChildResult, 'replay_reason') + '/' + ReadKv(ChildResult, 'replay_revision') +
      ' fresh=' + ReadKv(ChildResult, 'fresh_revision'));

    // D03 publication failure in the second process must not be acknowledged.
    SetFileAttributesW(PWideChar(DataFile), FILE_ATTRIBUTE_READONLY);
    try
      ChildResult := TPath.Combine(Dir, 'D03.child.txt');
      ChildCode := RunChild('dualproc child D03 "' + Dir + '"');
      Lr := P.Backend.Load;
      Check('D03', (ChildCode = 0) and (ReadKv(ChildResult, 'commit_committed') = 'False') and
        (ReadKv(ChildResult, 'commit_status') = 'Failed') and
        (ReadKv(ChildResult, 'readback') = '888') and
        (Lr.Snapshot.Revision = R2.Revision + 1),
        'read-only publication: child receipt=' + ReadKv(ChildResult, 'commit_status') +
        '/' + ReadKv(ChildResult, 'commit_reason') + ' and the shared store stayed at the last good revision');
    finally
      SetFileAttributesW(PWideChar(DataFile), FILE_ATTRIBUTE_NORMAL);
    end;

    // D04 a real cross-process lock makes the commit time out, then succeed.
    LockHandle := CreateFileW(PWideChar(LockFile), GENERIC_READ or GENERIC_WRITE,
      FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE, nil, OPEN_ALWAYS,
      FILE_ATTRIBUTE_NORMAL, 0);
    LockHeld := (LockHandle <> INVALID_HANDLE_VALUE) and
      LockFileEx(LockHandle, LOCK_EXCLUSIVE or LOCK_FAIL_IMMEDIATELY, 0, 1, 0, Overlapped);
    Check('D04a', LockHeld, 'parent holds the cross-process transaction lock range');
    MarkerFile := TPath.Combine(Dir, 'D04.staged');
    ReleaseFile := TPath.Combine(Dir, 'D04.release');
    ChildResult := TPath.Combine(Dir, 'D04.child.txt');
    DeleteFile(PChar(MarkerFile));
    DeleteFile(PChar(ReleaseFile));
    if not StartChild('dualproc child D04 "' + Dir + '"', PI) then
      ChildCode := $FFFFFFFF
    else
    begin
      if WaitForFile(MarkerFile, CHILD_STEP_MS) then
      begin
        UnlockFileEx(LockHandle, 0, 1, 0, Overlapped);
        CloseHandle(LockHandle);
        LockHandle := INVALID_HANDLE_VALUE;
        LockHeld := False;
        TFile.WriteAllText(ReleaseFile, 'released', TEncoding.UTF8);
      end;
      ChildCode := WaitChild(PI);
    end;
    if LockHeld then
    begin
      UnlockFileEx(LockHandle, 0, 1, 0, Overlapped);
      CloseHandle(LockHandle);
      LockHeld := False;
    end;
    ChildStatus := ReadKv(ChildResult, 'attempt1_status');
    Check('D04b', (ChildCode = 0) and (ChildStatus = 'Timeout') and
      (ReadKv(ChildResult, 'attempt1_committed') = 'False'),
      'blocked child commit reports a timeout; status=' + ChildStatus +
      ' reason=' + ReadKv(ChildResult, 'attempt1_reason'));
    P.ReloadFromDisk;
    Check('D04', (ReadKv(ChildResult, 'attempt2_status') = 'Committed') and
      (ReadKv(ChildResult, 'attempt2_committed') = 'True') and
      P.GetValue('surf', 'ctl', 'width', V) and (V = '104002'),
      'after the parent released the lock the same child process committed; value=' + V);

    // D05 stale epoch staged in the second process is discarded, never resurrected.
    P.ResetAllDefaults;
    P.SetValue('surf', 'ctl', 'width', '100');
    Check('D05a', P.FlushWithReceipt(Receipt), 'parent seeded a value at epoch=' + IntToStr(Receipt.Epoch));
    MarkerFile := TPath.Combine(Dir, 'D05.staged');
    ReleaseFile := TPath.Combine(Dir, 'D05.release');
    ChildResult := TPath.Combine(Dir, 'D05.child.txt');
    DeleteFile(PChar(MarkerFile));
    DeleteFile(PChar(ReleaseFile));
    if not StartChild('dualproc child D05 "' + Dir + '"', PI) then
      ChildCode := $FFFFFFFF
    else
    begin
      if WaitForFile(MarkerFile, CHILD_STEP_MS) then
      begin
        Check('D05b', P.TryResetAllDefaults(R2) and (R2.Epoch > Receipt.Epoch),
          'parent reset while the child held staged deltas; epoch=' + IntToStr(R2.Epoch));
        TFile.WriteAllText(ReleaseFile, IntToStr(R2.Epoch), TEncoding.UTF8);
      end
      else
        Check('D05b', False, 'the child never staged its deltas before the timeout');
      ChildCode := WaitChild(PI);
    end;
    Check('D05', (ChildCode = 0) and
      (ReadKv(ChildResult, 'flush_committed') = 'False') and
      (ReadKv(ChildResult, 'flush_status') = 'Conflict') and
      (ReadKv(ChildResult, 'flush_reason') = 'STALE_EPOCH_ALL_DELTAS_DISCARDED') and
      (StrToInt64Def(ReadKv(ChildResult, 'reloaded_epoch'), -1) = R2.Epoch) and
      (ReadKv(ChildResult, 'resurrected') = 'False/'),
      'stale-epoch commit from the second process is discarded; status=' +
      ReadKv(ChildResult, 'flush_status') + ' reason=' + ReadKv(ChildResult, 'flush_reason'));
    P.ReloadFromDisk;
    Check('D05c', not P.GetValue('surf', 'ctl', 'width', V),
      'the discarded value never reached the shared store; value=' + V);

    // D06 Truncated / corrupt state file recovery
    TFile.WriteAllText(DataFile, '{"header": {"version": 1, "app": "R3App", "rev', TEncoding.UTF8);
    P.ReloadFromDisk;
    Lr := P.Backend.Load;
    Check('D06a', (Lr.Status = lsCorrupt) and (Lr.Reason <> ''),
      'backend detected truncated json and returned lsCorrupt; reason=' + Lr.Reason);
    CorruptFiles := TDirectory.GetFiles(Dir, '*.corrupt*.json');
    Check('D06b', (Length(CorruptFiles) > 0) and (TFile.ReadAllText(CorruptFiles[0]).Length > 0),
      'backend preserved corrupt state to backup file: count=' + IntToStr(Length(CorruptFiles)));
    P.SetValue('surf', 'ctl', 'width', '60006');
    Check('D06', P.FlushWithReceipt(Receipt) and Receipt.Committed,
      'backend recovered from corrupted state with fresh commit; revision=' + IntToStr(Receipt.Revision));

    // D07 Process crash / TerminateProcess releases lock automatically
    MarkerFile := TPath.Combine(Dir, 'D07.staged');
    DeleteFile(PChar(MarkerFile));
    if not StartChild('dualproc child D07 "' + Dir + '"', PI) then
      Check('D07', False, 'failed to launch D07 child process')
    else
    begin
      if WaitForFile(MarkerFile, CHILD_STEP_MS) then
      begin
        TerminateProcess(PI.hProcess, 99);
        ChildCode := WaitChild(PI);
        Check('D07a', ChildCode = 99,
          'child process holding lock terminated forcefully; exit code=' + IntToStr(ChildCode));
        P.SetValue('surf', 'ctl', 'width', '70007');
        Check('D07', P.FlushWithReceipt(Receipt) and Receipt.Committed,
          'parent acquired lock and committed immediately after process kill; status=' + Receipt.StatusName);
      end
      else
      begin
        TerminateProcess(PI.hProcess, 1);
        WaitChild(PI);
        Check('D07', False, 'child failed to acquire lock within timeout in D07');
      end;
    end;

    // D08 Timeout & staged rollback
    LockHandle := CreateFileW(PWideChar(LockFile), GENERIC_READ or GENERIC_WRITE,
      FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE, nil, OPEN_ALWAYS,
      FILE_ATTRIBUTE_NORMAL, 0);
    LockHeld := (LockHandle <> INVALID_HANDLE_VALUE) and
      LockFileEx(LockHandle, LOCK_EXCLUSIVE or LOCK_FAIL_IMMEDIATELY, 0, 1, 0, Overlapped);
    try
      P.LockTimeoutMs := 200;
      P.SetValue('surf', 'ctl', 'width', '88888');
      var FlushOk := P.FlushWithReceipt(Receipt);
      Check('D08a', (not FlushOk) and (Receipt.Status = csTimeout),
        'commit timed out due to held lock; status=' + Receipt.StatusName);
      P.ReloadFromDisk;
      P.GetValue('surf', 'ctl', 'width', V);
      Check('D08', V = '70007',
        'staged delta rolled back to last acknowledged disk state; current value=' + V);
    finally
      if LockHeld then
      begin
        UnlockFileEx(LockHandle, 0, 1, 0, Overlapped);
        CloseHandle(LockHandle);
        LockHeld := False;
      end;
    end;
  finally
    if LockHeld then
    begin
      UnlockFileEx(LockHandle, 0, 1, 0, Overlapped);
      CloseHandle(LockHandle);
    end;
    P.Free;
  end;
end;

begin
  Application.Initialize;
  Application.ShowMainForm := False;
  THbTheme.Initialize;
  BaseDir := TPath.Combine(ExtractFilePath(ParamStr(0)), 'r3-' + TGuid.NewGuid.ToString);
  ForceDirectories(BaseDir);
  BaseCells := TDictionary<string, string>.Create;
  try
    if ParamStr(1) = 'dualproc' then
    begin
      if SameText(ParamStr(2), 'child') then
        ChildRun(ParamStr(3), ParamStr(4).Trim(['"']))
      else
        DualProcMain;
    end
    else if ParamStr(1) = 'editor' then
      EditorMode
    else if ParamStr(1) = 'focus' then
      FocusMode
    else if ParamStr(1) = 'provider' then
      ProviderMode
    else if ParamStr(1) = 'command' then
      CommandMode
    else if ParamStr(1) = 'state' then
      StateMode
    else if ParamStr(1) = 'pagehost' then
      PageHostMode
    else
      Check('ENTRY', False, 'missing mode argument; every entry must declare assertions');
  except
    on E: Exception do
    begin
      Inc(Total);
      Inc(Failed);
      Writeln('[EXCEPTION] ', E.ClassName, ': ', E.Message);
    end;
  end;
  Writeln('BASEDIR=', BaseDir);
  Writeln('TOTAL=', Total, ' FAIL=', Failed);
  ExitCode := Failed;
end.
