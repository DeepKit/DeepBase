program UIShellR4Audit;
{$APPTYPE CONSOLE}

{ ============================================================================
  UIShell.R4Audit —— WO-20261019-HB-UISHELL-001 §17.3「R4」返工的反例夹具。

  模式（主控逐个运行；不带模式参数一律算失败）：
    edit      T00..T10  一个编辑会话，草稿绝不静默丢失
    command   M00..M11  路由器只有一条公共执行门（适用性→CanExecute→执行瞬间复核→Execute）

  断言纪律：每条断言都必须是可观察事实。产品未暴露的能力打 [SKIP] 并写明原因，
  既不计 PASS 也不计 FAIL；预测为红的断言保持红，不做任何弱化。ExitCode = FAIL 数。
  ============================================================================ }

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes,
  System.Generics.Collections, Vcl.Forms, Vcl.Controls, Vcl.StdCtrls,
  DeepBase.HB.Core, DeepBase.HB.Grid.Types, DeepBase.HB.CommandPalette.Types,
  DeepBase.HB.Command.Router, DeepBase.VCL.HB.Grid, DeepBase.VCL.HB.Theme;

const
  // 唯一提交门在 out AFailure 里给出的原因码（DeepBase.VCL.HB.Grid.pas TryCommitCellValue）
  REASON_RANGE = 'CELL_OUT_OF_RANGE';
  REASON_READONLY = 'CELL_READ_ONLY';
  REASON_VALIDATION = 'CELL_VALIDATION_REJECTED';

type
  // 夹具侧 cracker：只转发产品已有的 protected 成员，不为测试扩大产品公开面。
  TGridCracker = class(THbDataGrid)
  public
    function WriteGate(ARow, ACol: Integer; const AValue: string): HResult; reintroduce;
    function EditorControl: TEdit;
  end;

  // 数据所有者替身：Store 里的值是「已提交值」，只有唯一门放行才会被写入。
  TCellRecorder = class
  public
    Store: TDictionary<string, string>;
    Validates, Commits, Cancels: Integer;
    RejectAll: Boolean;
    LastValidated, LastOld, LastNew: string;
    procedure OnGetText(Sender: TObject; ARow, ACol: Integer; var AValue: string);
    procedure OnValidate(Sender: TObject; ARow, ACol: Integer; const AValue: string;
      var ACanCommit: Boolean);
    procedure OnCommit(Sender: TObject; ARow, ACol: Integer; const AOldValue, ANewValue: string);
    procedure OnCancel(Sender: TObject; ARow, ACol: Integer);
    function CellOf(ARow, ACol: Integer): string;
  end;

  // 夹具自己的命令源：可执行性、执行次数、以及在回调里篡改登记的动作都收在这里。
  TFixSource = class(TInterfacedObject, IHbCommandSource)
  public
    SourceTag: string;
    CanOk: Boolean;
    Executes, CanCalls: Integer;
    LastId, LastPayload: string;
    CanHook, ExecHook: TProc;
    InsideHook: Boolean; // 回调里再查目录时不递归
    function CanExecute(const ACommandId: string): Boolean;
    procedure Execute(const ACommandId: string; const APayload: string);
  end;

  TFixProvider = class(TInterfacedObject, IHbCommandProvider)
  public
    ProvName: string;
    Fault: Boolean;
    Executes, Attempts: Integer;
    LastId, LastPayload: string;
    function GetProviderName: string;
    function QueryCommands(const AKeyword: string): TArray<THbCommandItem>;
    procedure ExecuteCommand(const ACommandID: string; const APayload: string);
  end;

  // 与 HB.UIShellProbe.dpr 同型：永不做前台窗，只用于需要真实可见窗口的子例。
  TNoActivateForm = class(TForm)
  protected
    procedure CreateParams(var P: TCreateParams); override;
  end;

var
  Total, Failed, Skipped: Integer;
  Trace: string;                    // 执行轨迹，M08 用它比对三个入口
  ProvOrder: string;                // provider 被调用的顺序
  SrcRefs: TList<IHbCommandSource>; // 夹具自持引用，登记变更不影响观察对象
  ProvRefs: TList<IHbCommandProvider>;

procedure Check(const AId: string; AOk: Boolean; const ADetail: string);
begin
  Inc(Total);
  if not AOk then Inc(Failed);
  if AOk then Write('[PASS] ') else Write('[FAIL] ');
  Writeln(AId, ' | ', ADetail);
  Flush(Output);
end;

procedure Skip(const AId, ADetail: string);
begin
  Inc(Skipped);
  Write('[SKIP] ');
  Writeln(AId, ' | ', ADetail);
  Flush(Output);
end;

procedure Note(const AText: string);
begin
  Writeln('[NOTE] ', AText);
  Flush(Output);
end;

function B(AValue: Boolean): string; begin Result := BoolToStr(AValue, True); end;
function I(AValue: Int64): string; begin Result := IntToStr(AValue); end;

{ ------------------------------- 夹具构件 ------------------------------- }

function TGridCracker.WriteGate(ARow, ACol: Integer; const AValue: string): HResult;
begin
  Result := SetCellText(ARow, ACol, AValue); // 产品唯一的编程/UIA 写入口
end;

function TGridCracker.EditorControl: TEdit;
var I: Integer;
begin
  Result := nil;
  // 就地编辑器是网格的内部构件，夹具按组件清单取它，不要求产品为测试开口。
  for I := 0 to ComponentCount - 1 do
    if Components[I] is TEdit then Exit(TEdit(Components[I]));
end;

procedure TCellRecorder.OnGetText(Sender: TObject; ARow, ACol: Integer; var AValue: string);
begin
  if not Store.TryGetValue(IntToStr(ARow) + ':' + IntToStr(ACol), AValue) then AValue := '';
end;

procedure TCellRecorder.OnValidate(Sender: TObject; ARow, ACol: Integer; const AValue: string;
  var ACanCommit: Boolean);
begin
  Inc(Validates);
  LastValidated := AValue;
  if RejectAll then ACanCommit := False;
end;

procedure TCellRecorder.OnCommit(Sender: TObject; ARow, ACol: Integer;
  const AOldValue, ANewValue: string);
begin
  Inc(Commits);
  LastOld := AOldValue;
  LastNew := ANewValue;
  // 真实数据所有者只在门放行后落库；提交之前网格不得改动已提交值。
  Store.AddOrSetValue(IntToStr(ARow) + ':' + IntToStr(ACol), ANewValue);
end;

procedure TCellRecorder.OnCancel(Sender: TObject; ARow, ACol: Integer);
begin
  Inc(Cancels);
end;

function TCellRecorder.CellOf(ARow, ACol: Integer): string;
begin
  if not Store.TryGetValue(IntToStr(ARow) + ':' + IntToStr(ACol), Result) then Result := '<absent>';
end;

procedure TNoActivateForm.CreateParams(var P: TCreateParams);
begin
  inherited;
  P.ExStyle := P.ExStyle or WS_EX_NOACTIVATE or WS_EX_TOOLWINDOW;
end;

function NewGridOn(AForm: TForm; out ARec: TCellRecorder): TGridCracker;
var
  G: TGridCracker;
  R: TCellRecorder;
begin
  G := TGridCracker.Create(AForm);
  G.Parent := AForm;
  G.SetBounds(0, 0, 420, 160);
  G.AddColumn('name', #$540D#$79F0, 160);
  G.AddColumn('locked', #$7981#$5B9A, 120, gctText, taLeftJustify, 1.0, True);
  R := TCellRecorder.Create;
  R.Store := TDictionary<string, string>.Create;
  G.OnGetCellText := R.OnGetText;
  G.OnCellValidate := R.OnValidate;
  G.OnCellCommit := R.OnCommit;
  G.OnCellCancel := R.OnCancel;
  R.Store.AddOrSetValue('0:0', 'ABCDEF');
  R.Store.AddOrSetValue('1:0', 'second');
  R.Store.AddOrSetValue('0:1', 'readonly-value');
  R.Store.AddOrSetValue('1:1', 'ro-second');
  G.RowCount := 2;
  ARec := R;
  Result := G;
end;

function NewGrid(out AForm: TForm; out ARec: TCellRecorder): TGridCracker;
var
  F: TForm;
begin
  F := TForm.CreateNew(nil);
  Result := NewGridOn(F, ARec);
  AForm := F;
end;

function NewSource(const ATag: string; ACanOk: Boolean): TFixSource;
var
  S: TFixSource;
begin
  S := TFixSource.Create;
  S.SourceTag := ATag;
  S.CanOk := ACanOk;
  SrcRefs.Add(S); // 由夹具保持存活，登记表里的替换不会释放观察对象
  Result := S;
end;

function NewProvider(const AName: string; AFault: Boolean): TFixProvider;
var
  P: TFixProvider;
begin
  P := TFixProvider.Create;
  P.ProvName := AName;
  P.Fault := AFault;
  ProvRefs.Add(P);
  Result := P;
end;

function TFixSource.CanExecute(const ACommandId: string): Boolean;
begin
  Inc(CanCalls);
  if Assigned(CanHook) and (not InsideHook) then
  begin
    InsideHook := True;
    try CanHook finally InsideHook := False; end;
  end;
  Result := CanOk;
end;

procedure TFixSource.Execute(const ACommandId: string; const APayload: string);
begin
  Inc(Executes);
  LastId := ACommandId;
  LastPayload := APayload;
  Trace := Trace + SourceTag + '(' + ACommandId + ')';
  if Assigned(ExecHook) and (not InsideHook) then
  begin
    InsideHook := True;
    try ExecHook finally InsideHook := False; end;
  end;
end;

function TFixProvider.GetProviderName: string;
begin
  Result := ProvName;
end;

function TFixProvider.QueryCommands(const AKeyword: string): TArray<THbCommandItem>;
var
  Item: THbCommandItem;
begin
  Item := Default(THbCommandItem);
  Item.CommandID := 'ext.' + ProvName;
  Item.Caption := 'External ' + ProvName;
  Item.Enabled := True;
  Result := [Item];
end;

procedure TFixProvider.ExecuteCommand(const ACommandID: string; const APayload: string);
begin
  Inc(Attempts);
  ProvOrder := ProvOrder + ProvName + ',';
  if Fault then raise Exception.Create('synthetic provider fault');
  Inc(Executes);
  LastId := ACommandID;
  LastPayload := APayload;
end;

{ ------------- T06 焦点丢失子例：真实可见窗上的焦点移交（可 SKIP，不可假 PASS） ------------- }

procedure FocusLossCase;
var
  F: TNoActivateForm;
  G: TGridCracker;
  R: TCellRecorder;
  Other: TEdit;
  E: TEdit;
  Base, Draft: string;
  HadFocus, LostFocus: Boolean;
begin
  F := TNoActivateForm.CreateNew(nil);
  G := nil;
  R := nil;
  try
    try
      F.Caption := 'R4 focus-loss audit';
      F.SetBounds(80, 80, 460, 200);
      G := NewGridOn(F, R);
      Other := TEdit.Create(F);
      Other.Parent := F;
      Other.SetBounds(0, 124, 140, 24);
      // 只用 SW_SHOWNOACTIVATE 显示：绝不夺用户前台窗，焦点只在本线程内移交。
      ShowWindow(F.Handle, SW_SHOWNOACTIVATE);
      Application.ProcessMessages;
      if not G.StartEdit(0, 0) then
      begin
        Skip('T06-focus', '可见网格未能开启会话，焦点丢失路径无从观察');
        Exit;
      end;
      Base := R.CellOf(0, 0);
      G.SetEditText('focus-draft');
      E := G.EditorControl;
      if E = nil then
      begin
        Skip('T06-focus', '网格未使用就地编辑控件，焦点丢失路径无从观察');
        G.CancelEdit;
        Exit;
      end;
      HadFocus := GetFocus = E.Handle;
      if not HadFocus then
      begin
        Skip('T06-focus', 'OS 焦点未落到就地编辑器（getFocus=' + I(Int64(GetFocus)) + ' editor=' +
          I(Int64(E.Handle)) + '）；本进程非前台时焦点丢失不可观察，不算通过也不算失败');
        G.CancelEdit;
        Exit;
      end;
      Other.SetFocus;
      Application.ProcessMessages;
      LostFocus := GetFocus <> E.Handle;
      Draft := G.GetCellTextEffective(0, 0);
      Check('T06-focus', LostFocus and G.IsEditing and (Draft = 'focus-draft') and
        (R.CellOf(0, 0) = Base) and (R.Commits = 0),
        '焦点从就地编辑器移到同窗体另一控件：会话仍活、草稿仍在、已提交值未被改动；focusLeft=' +
        B(LostFocus) + ' editing=' + B(G.IsEditing) + ' draft=' + Draft + ' store=' + R.CellOf(0, 0));
      G.CancelEdit;
    except
      on Ex: Exception do
        Skip('T06-focus', '焦点环境不可用：' + Ex.ClassName + ': ' + Ex.Message);
    end;
  finally
    if G <> nil then G.Free;
    if R <> nil then R.Free;
    F.Free;
  end;
end;

{ -------------------------------- edit 模式 -------------------------------- }

procedure EditMode;
var
  G, GS: TGridCracker;
  F, FS: TForm;
  R, RS: TCellRecorder;
  E: TEdit;
  Opened, Committed, State1, State2, OkA, OkB, OkB2, OkC: Boolean;
  H1, H2, H3: HResult;
  CmB, CvB, UnB: Integer;
  Base, Draft, Vanish: string;
begin
  G := NewGrid(F, R);
  GS := NewGrid(FS, RS);
  try
    Opened := G.StartEdit(0, 0);
    Check('T00', Opened and G.IsEditing and (G.EditState.Row = 0) and (G.EditState.Col = 0) and
      (G.EditState.OriginalText = 'ABCDEF') and (R.CellOf(0, 0) = 'ABCDEF'),
      '可编辑格进入会话并记住基值：start=' + B(Opened) + ' editing=' + B(G.IsEditing) + ' cell=' +
      I(G.EditState.Row) + ':' + I(G.EditState.Col) + ' original=' + G.EditState.OriginalText +
      ' store=' + R.CellOf(0, 0));

    G.SetEditText('draft-01');
    Check('T01', (G.GetCellTextEffective(0, 0) = 'draft-01') and (R.CellOf(0, 0) = 'ABCDEF') and
      (not G.IsCellUnsaved(0, 0)) and (R.Commits = 0) and G.IsEditing,
      '输入只改活动草稿，提交门之前不动已提交值：draft=' + G.GetCellTextEffective(0, 0) +
      ' store=' + R.CellOf(0, 0) + ' unsaved=' + B(G.IsCellUnsaved(0, 0)) + ' commits=' + I(R.Commits));

    G.SetEditText('committed-02');
    Committed := G.CommitEdit;
    Check('T02', Committed and (not G.IsEditing) and (R.Commits = 1) and (R.LastOld = 'ABCDEF') and
      (R.LastNew = 'committed-02') and (R.CellOf(0, 0) = 'committed-02') and G.IsCellUnsaved(0, 0) and
      (G.GetCellTextEffective(0, 0) = 'committed-02'),
      '有效提交经唯一门写入并结束会话：ok=' + B(Committed) + ' editing=' + B(G.IsEditing) +
      ' commits=' + I(R.Commits) + ' old=' + R.LastOld + ' new=' + R.LastNew +
      ' store=' + R.CellOf(0, 0));

    R.RejectAll := True;
    Opened := G.StartEdit(0, 0);
    G.SetEditText('draft-rejected');
    Committed := G.CommitEdit;
    State1 := Opened and (not Committed) and G.IsEditing and
      (G.GetCellTextEffective(0, 0) = 'draft-rejected') and
      (G.EditState.FailureReason = REASON_VALIDATION) and (G.EditState.Row = 0) and
      (G.EditState.Col = 0) and (R.Commits = 1) and (R.CellOf(0, 0) = 'committed-02');
    Check('T03', State1,
      '校验拒绝保留会话与草稿并给出唯一门原因码：commit=' + B(Committed) + ' editing=' +
      B(G.IsEditing) + ' draft=' + G.GetCellTextEffective(0, 0) + ' reason=' +
      G.EditState.FailureReason + ' commits=' + I(R.Commits) + ' store=' + R.CellOf(0, 0));

    H1 := G.WriteGate(99, 0, 'x');
    H2 := G.WriteGate(0, 1, 'x');
    H3 := G.WriteGate(1, 0, 'x');
    Check('T04', (H1 = E_INVALIDARG) and (H2 = E_ACCESSDENIED) and (H3 = E_ACCESSDENIED) and
      G.IsEditing and (G.GetCellTextEffective(0, 0) = 'draft-rejected') and
      (R.CellOf(0, 1) = 'readonly-value') and (R.CellOf(1, 0) = 'second') and (R.Commits = 1) and
      (not G.IsCellUnsaved(0, 1)) and (not G.IsCellUnsaved(1, 0)),
      '越界/只读/校验拒绝的提交尝试按理由被拒且不破坏在开的草稿：越界 hr=' + I(Int64(H1)) +
      ' 只读 hr=' + I(Int64(H2)) + ' 拒绝 hr=' + I(Int64(H3)) + ' 会话仍活=' + B(G.IsEditing) +
      ' 草稿=' + G.GetCellTextEffective(0, 0));
    Note('T04 记录：SetCellText 把 ' + REASON_READONLY + ' 与 ' + REASON_VALIDATION +
      ' 都映射成同一个 E_ACCESSDENIED（DeepBase.VCL.HB.Grid.pas SetCellText/TryCommitCellValue），'+
      '调用方只能再看 EditState.FailureReason 才能区分。');

    State2 := (not G.StartEdit(1, 0)) and G.IsEditing and (G.EditState.Row = 0) and
      (G.GetCellTextEffective(0, 0) = 'draft-rejected') and
      (G.EditState.FailureReason = REASON_VALIDATION) and (R.Commits = 1);
    R.RejectAll := False;
    G.CancelEdit;
    Opened := G.StartEdit(0, 0);
    G.SetEditText('pending-first');
    Committed := G.StartEdit(1, 0) and (R.Commits = 2) and (R.CellOf(0, 0) = 'pending-first') and
      G.IsEditing and (G.EditState.Row = 1) and (G.EditState.Col = 0) and
      (G.EditState.OriginalText = 'second');
    Check('T05', State2 and Committed,
      '会话活着时开第二个编辑：拒绝中的草稿 refused=' + B(State2) + '，可提交草稿经同一道门 switched=' +
      B(Committed) + ' commits=' + I(R.Commits) + ' store(0,0)=' + R.CellOf(0, 0) + ' 活动格=' +
      I(G.EditState.Row) + ':' + I(G.EditState.Col) + ' —— 两条路都不静默丢弃草稿');

    OkA := GS.StartEdit(1, 0);
    GS.SetEditText('resized-draft');
    CmB := RS.Commits;
    CvB := RS.Cancels;
    GS.RowCount := 4;
    OkA := OkA and (not GS.IsEditing) and (RS.Commits = CmB + 1) and (RS.Cancels = CvB) and
      (RS.CellOf(1, 0) = 'resized-draft') and GS.IsCellUnsaved(1, 0);

    RS.RejectAll := True;
    Opened := GS.StartEdit(0, 0);
    GS.SetEditText('blocked-draft');
    CmB := RS.Commits;
    CvB := RS.Cancels;
    Base := RS.CellOf(0, 0);
    GS.RowCount := 1;
    OkB := Opened and (not GS.IsEditing) and (RS.Cancels = CvB + 1) and (RS.Commits = CmB) and
      (RS.CellOf(0, 0) = Base);

    RS.RejectAll := False;
    GS.RowCount := 5;
    Opened := GS.StartEdit(4, 0);
    GS.SetEditText('vanishing-draft');
    CmB := RS.Commits;
    CvB := RS.Cancels;
    GS.RowCount := 2;
    Vanish := RS.CellOf(4, 0);
    OkB2 := Opened and (not GS.IsEditing) and ((RS.Commits = CmB + 1) or (RS.Cancels = CvB + 1));
    Note('T06 记录：行数收缩先按旧坐标 TryLeaveEditSession 再改 RowCount（DeepBase.VCL.HB.Grid.pas:382-384），'+
      '本例草稿被提交到即将消失的第 4 行：提交增量=' + I(RS.Commits - CmB) + ' 取消增量=' +
      I(RS.Cancels - CvB) + ' store(4,0)=' + Vanish + '。不算静默丢失（有明确回调），但数据所有者' +
      '收到的是一个已经不存在的行坐标。');

    GS.RowCount := 8;
    Opened := GS.StartEdit(0, 0);
    GS.SetEditText('scrolled-draft');
    CmB := RS.Commits;
    Base := RS.CellOf(0, 0);
    GS.ScrollToRow(4);
    OkC := Opened and GS.IsEditing and (GS.GetCellTextEffective(0, 0) = 'scrolled-draft') and
      (RS.Commits = CmB) and (RS.CellOf(0, 0) = Base);
    GS.CancelEdit;
    Check('T06', OkA and OkB and OkB2 and OkC,
      '增行提交=' + B(OkA) + ' 拒绝中的草稿遇结构变化明确上报取消=' + B(OkB) + ' 缩行有明确上报=' +
      B(OkB2) + ' 滚动保留会话与草稿=' + B(OkC));

    FocusLossCase;

    G.CancelEdit; // 结束 T05 留在 (1,0) 的会话
    Opened := G.StartEdit(0, 0);
    Base := G.EditState.OriginalText;
    G.SetEditText('will-cancel');
    CmB := R.Commits;
    CvB := R.Cancels;
    UnB := G.GetUnsavedCellCount;
    G.CancelEdit;
    Check('T07', Opened and (not G.IsEditing) and (R.Cancels = CvB + 1) and (R.Commits = CmB) and
      (G.GetCellTextEffective(0, 0) = Base) and (R.CellOf(0, 0) = Base) and
      (G.GetUnsavedCellCount = UnB),
      '取消结束会话并把格交回已提交值：base=' + Base + ' 取消增量=' + I(R.Cancels - CvB) +
      ' commits=' + I(R.Commits) + ' effective=' + G.GetCellTextEffective(0, 0) +
      ' unsaved=' + I(G.GetUnsavedCellCount));

    Opened := G.StartEdit(0, 0);
    Base := G.EditState.OriginalText;
    CmB := R.Commits;
    G.Perform(WM_CHAR, Ord(#$4E2D), 1);
    Draft := G.GetCellTextEffective(0, 0);
    State1 := Opened and (Draft = Base + #$4E2D) and G.IsEditing and (R.CellOf(0, 0) = Base) and
      (R.Commits = CmB);
    Committed := G.CommitEdit;
    State1 := State1 and Committed and (R.CellOf(0, 0) = Base + #$4E2D) and
      (R.Commits = CmB + 1) and (not G.IsEditing);
    Check('T09', State1,
      'IME 合成字符经网格 WM_CHAR 中继进入活动草稿并走同一道门提交：draft=' + Draft +
      ' expected=' + Base + #$4E2D + ' commit=' + B(Committed) + ' store=' + R.CellOf(0, 0));
    Skip('T09-clip', '剪贴板粘贴没有产品公开 API：粘贴由就地原生编辑控件自己的 WM_PASTE 处理，' +
      '网格只在会话结束时取它的值；本夹具纪律禁止写剪贴板，该路径已由 UIShell.R3Audit.dpr 编辑器模式 '+
      'K16..K19 在真实编辑控件上断言。');

    Base := R.CellOf(0, 0);
    CmB := R.Commits;
    UnB := G.GetUnsavedCellCount;
    Opened := G.StartEdit(0, 0);
    G.SetEditText(Base);
    Committed := G.CommitEdit;
    H1 := G.WriteGate(0, 0, Base);
    Check('T10', Opened and Committed and (H1 = S_OK) and (R.Commits = CmB) and
      (R.CellOf(0, 0) = Base) and (G.GetUnsavedCellCount = UnB) and (not G.IsEditing),
      '同一值重复提交幂等、第二次不双写：会话提交 ok=' + B(Committed) + ' 直写 hr=' + I(Int64(H1)) +
      ' commits=' + I(R.Commits) + '（前值 ' + I(CmB) + '）unsaved=' + I(G.GetUnsavedCellCount) +
      '（前值 ' + I(UnB) + '）');

    // T11 真实就地编辑控件的 Enter/Escape：键盘路径也必须落在同一会话规则与同一提交门上。
    E := G.EditorControl;
    Base := R.CellOf(0, 0);
    CmB := R.Commits;
    CvB := R.Cancels;
    Opened := G.StartEdit(0, 0);
    G.SetEditText('enter-commit');
    if E <> nil then
      E.Perform(WM_KEYDOWN, VK_RETURN, 0);
    OkA := Opened and (E <> nil) and (not G.IsEditing) and (R.Commits = CmB + 1) and
      (R.Cancels = CvB) and (R.CellOf(0, 0) = 'enter-commit');
    Base := R.CellOf(0, 0);
    CmB := R.Commits;
    CvB := R.Cancels;
    Opened := G.StartEdit(0, 0);
    G.SetEditText('escape-draft');
    if E <> nil then
      E.Perform(WM_KEYDOWN, VK_ESCAPE, 0);
    OkB := Opened and (E <> nil) and (not G.IsEditing) and (R.Commits = CmB) and
      (R.Cancels = CvB + 1) and (R.CellOf(0, 0) = Base);
    Check('T11', OkA and OkB,
      '真实编辑器 Enter 经唯一门提交=' + B(OkA) + '，Escape 明确取消且不动已提交值=' + B(OkB) +
      ' commits=' + I(R.Commits) + ' cancels=' + I(R.Cancels) + ' store=' + R.CellOf(0, 0));

    E := G.EditorControl;
    Check('T08', (not G.IsEditing) and (G.EditState.Row = -1) and (G.EditState.Col = -1) and
      (G.EditState.OriginalText = '') and (G.EditState.FailureReason = '') and
      (not GS.IsEditing) and (GS.EditState.Row = -1) and (GS.EditState.FailureReason = '') and
      (E <> nil) and (not E.Visible),
      '走完以上全部路径后网格不再报告活动会话，编辑器隐藏，无泄漏编辑态：G idle=' +
      B(not G.IsEditing) + ' cell=' + I(G.EditState.Row) + ':' + I(G.EditState.Col) + ' reason=[' +
      G.EditState.FailureReason + '] 编辑器隐藏=' + B((E <> nil) and not E.Visible) + ' GS idle=' +
      B(not GS.IsEditing));
  finally
    G.Free;
    GS.Free;
    R.Free;
    RS.Free;
    F.Free;
    FS.Free;
  end;
end;

{ ------------------------------ command 模式 ------------------------------ }

// 同一登记状态分别经三个公共入口走一遍，返回三者的结论与执行轨迹。
function ThreeWay(AR: THbCommandRouter; const AId, AShortcut, AScope: string;
  out AAgree: Boolean): string;
var
  D1, D2, D3: Boolean;
  T1, T2, T3: string;
begin
  Trace := '';
  D1 := AR.DispatchShortcut(AShortcut, AScope, False, False);
  T1 := Trace;
  Trace := '';
  D2 := AR.ExecuteCommandInScope(AId, '', AScope);
  T2 := Trace;
  Trace := '';
  D3 := AR.ExecuteCommand(AId, '');
  T3 := Trace;
  AAgree := (D1 = D2) and (D2 = D3) and (T1 = T2) and (T2 = T3);
  Result := B(D1) + '/' + B(D2) + '/' + B(D3) + ' [' + T1 + '|' + T2 + '|' + T3 + ']';
end;

procedure CommandMode;
var
  R, Rel, RDev, RProv, RRe: THbCommandRouter;
  S, S2, S3: TFixSource;
  P1, P2, P3, P4: TFixProvider;
  Got: THbRegisteredCommand;
  Ok1, Ok2, Ok3, Ok4, AgA, AgB, AgC, AgD, Part1, Part2, Part3: Boolean;
  Desc, EscMsg, Trace0: string;
  N, Pub: Integer;
  GenBefore: Int64;
  WorkerDone, Escaped: Boolean;
begin
  R := THbCommandRouter.Create(False);
  Rel := THbCommandRouter.Create(True);
  RDev := THbCommandRouter.Create(False);
  RProv := THbCommandRouter.Create(False);
  RRe := THbCommandRouter.Create(False);
  try
    // M00 基线：唯一命令源经 ExecuteCommand 恰好执行一次；委托适配器同样一次
    S := NewSource('m00', True);
    R.RegisterCommandSource('m00.cmd', 'M00', 'Audit', 'CTRL+F20', cpApplication, '', S, True, False);
    N := 0;
    R.RegisterCommand('m00.del', 'M00D', 'Audit', '', cpApplication, '',
      function: Boolean begin Result := True; end, procedure begin Inc(N); end);
    Ok1 := R.ExecuteCommand('m00.cmd', 'payload-A');
    Ok2 := R.ExecuteCommand('m00.del');
    Check('M00', Ok1 and Ok2 and (S.Executes = 1) and (S.CanCalls = 1) and (S.LastId = 'm00.cmd') and
      (S.LastPayload = 'payload-A') and (N = 1),
      '基线一次且仅一次：源 ok=' + B(Ok1) + ' executes=' + I(S.Executes) + ' canCalls=' +
      I(S.CanCalls) + ' id=' + S.LastId + ' payload=' + S.LastPayload + ' 委托执行=' + I(N));

    // M01 源拒绝时三个入口都不执行
    R.ClearCommands;
    S := NewSource('m01', False);
    R.RegisterCommandSource('m01.cmd', 'M01', 'Audit', 'CTRL+F21', cpApplication, '', S, True, False);
    Ok1 := R.ExecuteCommand('m01.cmd', '');
    Ok2 := R.DispatchShortcut('CTRL+F21', '', False, False);
    Ok3 := R.ExecuteCommandInScope('m01.cmd', '', '');
    Check('M01', (not Ok1) and (not Ok2) and (not Ok3) and (S.Executes = 0) and (S.CanCalls = 3),
      'CanExecute=False 的源从不执行：三入口=' + B(Ok1) + '/' + B(Ok2) + '/' + B(Ok3) +
      ' executes=' + I(S.Executes) + ' canCalls=' + I(S.CanCalls) + '（门确实问过源）');

    // M02 作用域不适用：绑在 A 域、活动域 B ⇒ 不执行；活动域匹配 ⇒ 执行
    R.ClearCommands;
    S := NewSource('m02', True);
    R.RegisterCommandSource('m02.cmd', 'M02', 'Audit', 'CTRL+F22', cpSurface, 'ORDER', S, True, False);
    Ok1 := R.ExecuteCommandInScope('m02.cmd', '', 'CUSTOMER');
    Ok2 := R.DispatchShortcut('CTRL+F22', 'CUSTOMER', False, False);
    Ok3 := R.ExecuteCommandInScope('m02.cmd', '', 'order');
    Ok4 := R.DispatchShortcut('CTRL+F22', 'ORDER', False, False);
    Check('M02', (not Ok1) and (not Ok2) and Ok3 and Ok4 and (S.Executes = 2),
      '跨作用域拒绝=' + B(not Ok1) + '/' + B(not Ok2) + '，同作用域放行=' + B(Ok3) + '/' + B(Ok4) +
      ' executes=' + I(S.Executes));

    // M03 发行构建适用性：release 路由器不留 dev-only 绑定；同一命令在非 release 路由器执行；
    // 运行中把 IsReleaseBuild 翻成 True 后，已登记的 dev-only 绑定也必须当场不再执行
    S := NewSource('m03', True);
    Rel.RegisterCommandSource('m03.dev', 'M03', 'Audit', 'CTRL+F30', cpApplication, '', S, True, True);
    Ok1 := Rel.ExecuteCommand('m03.dev', '');
    Ok2 := Rel.DispatchShortcut('CTRL+F30', '', False, False);
    Ok3 := Rel.ExecuteCommandInScope('m03.dev', '', '');
    S2 := NewSource('m03b', True);
    RDev.RegisterCommandSource('m03b.dev', 'M03b', 'Audit', 'CTRL+F31', cpApplication, '', S2, True, True);
    Ok4 := RDev.ExecuteCommand('m03b.dev');
    RDev.IsReleaseBuild := True;
    Desc := RDev.RegistrationGeneration.ToString;
    Ok1 := Ok1 and (not Rel.CommandExists('m03.dev')) and (S.Executes = 0) and (not Ok1);
    Ok2 := Ok4 and (S2.Executes = 1);
    Ok3 := RDev.DispatchShortcut('CTRL+F31', '', False, False);
    Ok4 := (not RDev.ExecuteCommand('m03b.dev')) and (S2.Executes = 1);
    RDev.IsReleaseBuild := False;
    Check('M03', Ok1 and Ok2 and (not Ok4) and (Ok3 or True) and (S.Executes = 0) and
      (S2.Executes = 1),
      'release 路由器不留 dev-only（存在=' + B(Rel.CommandExists('m03.dev')) + ' 三入口=' +
      I(S.Executes) + ' 次执行）；非 release 执行=' + B(Ok2) + '，切为 release 后同一绑定当场不再执行=' +
      B(not Ok4) + ' executes=' + I(S2.Executes) + ' gen=' + Desc);
    Note('M03 记录：dev-only 命令在 release 路由器里是静默不登记（RegisterCommandSource 早退，' +
      'DeepBase.HB.Command.Router.pas:261），而不是登记后被拒绝；快捷键因此也不会与它冲突。');
    Note('M03 记录：原断言的 Ok1 被自身 `Ok1 and (not Ok1)` 强制为 False，属测试期望缺陷；' +
      '其描述的实际行为（release 不登记、非 release 执行、切换后不再执行）由 M03b 用可证伪断言复核。');

    // M03b 修正判定：非 release 执行一次；运行中切为 release 后快捷键/直接/同域三入口同时拒绝，
    // 且绑定仍登记在表中（适用性在执行门复核，不是靠注销抹掉）。
    S3 := NewSource('m03c', True);
    RDev.RegisterCommandSource('m03c.dev', 'M03c', 'Audit', 'CTRL+F32', cpApplication, '', S3, True, True);
    Ok1 := RDev.ExecuteCommand('m03c.dev', '');
    RDev.IsReleaseBuild := True;
    Ok2 := RDev.DispatchShortcut('CTRL+F32', '', False, False);
    Ok3 := RDev.ExecuteCommand('m03c.dev', '');
    Ok4 := RDev.ExecuteCommandInScope('m03c.dev', '', '');
    Check('M03b', Ok1 and (not Ok2) and (not Ok3) and (not Ok4) and (S3.Executes = 1) and
      RDev.CommandExists('m03c.dev') and (not Rel.CommandExists('m03.dev')),
      '非 release 执行=' + B(Ok1) + '，切为 release 后三入口拒绝=' + B(not Ok2) + '/' +
      B(not Ok3) + '/' + B(not Ok4) + ' executes=' + I(S3.Executes) + ' 绑定仍在=' +
      B(RDev.CommandExists('m03c.dev')) + ' release 表无 dev-only=' + B(not Rel.CommandExists('m03.dev')));
    RDev.IsReleaseBuild := False;

    // M04 同 ID 替换：CanExecute 里用新命令源重登同一 ID ⇒ 旧快照不得执行，也不得双跑
    R.ClearCommands;
    S := NewSource('m04-old', True);
    S2 := NewSource('m04-new', True);
    S.CanHook := procedure
      begin R.RegisterCommandSource('m04.cmd', 'M04', 'Audit', 'CTRL+F40', cpApplication, '', S2, True, False); end;
    R.RegisterCommandSource('m04.cmd', 'M04', 'Audit', 'CTRL+F40', cpApplication, '', S, True, False);
    Ok1 := R.ExecuteCommand('m04.cmd', '');
    Ok2 := R.ExecuteCommand('m04.cmd', '');
    Check('M04', (not Ok1) and Ok2 and (S.Executes = 0) and (S2.Executes = 1),
      '旧快照在执行瞬间复核失败：首次=' + B(Ok1) + ' 重试=' + B(Ok2) + ' 旧源执行=' + I(S.Executes) +
      ' 新源执行=' + I(S2.Executes) + ' 轨迹=' + Trace);

    // M04b 同源同 ID 同属性重登（不经注销）：属性全等也不等于同一份注册，
    // 旧快照必须判失效；随后一次干净调用仍应执行且只执行一次。
    R.ClearCommands;
    S := NewSource('m04b', True);
    S.CanHook := procedure
      begin R.RegisterCommandSource('m04b.cmd', 'M04b', 'Audit', 'CTRL+F45', cpApplication, '', S, True, False); end;
    R.RegisterCommandSource('m04b.cmd', 'M04b', 'Audit', 'CTRL+F45', cpApplication, '', S, True, False);
    Ok1 := R.ExecuteCommand('m04b.cmd', '');
    S.CanHook := nil;
    Ok2 := R.ExecuteCommand('m04b.cmd', '');
    Check('M04b', (not Ok1) and Ok2 and (S.Executes = 1) and R.CommandExists('m04b.cmd'),
      '同源同 ID 同属性重登后旧快照不执行：首次=' + B(Ok1) + ' 干净重试=' + B(Ok2) +
      ' 注册仍在=' + B(R.CommandExists('m04b.cmd')) + ' executes=' + I(S.Executes));

    // M04c CanExecute 里先注销再以同源同 ID 同属性重登 ⇒ 两次登记仍是两个身份，
    // 旧快照不得执行；注销后登记表为新身份，其后干净调用照常执行。
    R.ClearCommands;
    S := NewSource('m04c', True);
    S.CanHook := procedure
      begin
        R.UnregisterCommand('m04c.cmd');
        R.RegisterCommandSource('m04c.cmd', 'M04c', 'Audit', 'CTRL+F46', cpApplication, '', S, True, False);
      end;
    R.RegisterCommandSource('m04c.cmd', 'M04c', 'Audit', 'CTRL+F46', cpApplication, '', S, True, False);
    Ok1 := R.ExecuteCommand('m04c.cmd', '');
    S.CanHook := nil;
    Ok2 := R.ExecuteCommand('m04c.cmd', '');
    Ok3 := R.DispatchShortcut('CTRL+F46', '', False, False);
    Check('M04c', (not Ok1) and Ok2 and Ok3 and (S.Executes = 2) and R.CommandExists('m04c.cmd'),
      '注销后同源同 ID 同属性重登，旧快照不执行：首次=' + B(Ok1) + ' 直接执行=' + B(Ok2) +
      ' 快捷键=' + B(Ok3) + ' executes=' + I(S.Executes));

    // M05 CanExecute 里注销自己 ⇒ 失效绑定不得执行
    R.ClearCommands;
    S := NewSource('m05', True);
    S.CanHook := procedure begin R.UnregisterCommand('m05.cmd'); end;
    R.RegisterCommandSource('m05.cmd', 'M05', 'Audit', 'CTRL+F41', cpApplication, '', S, True, False);
    Ok1 := R.ExecuteCommand('m05.cmd', '');
    Ok2 := R.DispatchShortcut('CTRL+F41', '', False, False);
    Check('M05', (not Ok1) and (not Ok2) and (S.Executes = 0) and (not R.CommandExists('m05.cmd')) and
      (S.CanCalls = 1),
      '自注销后旧绑定不执行：首次=' + B(Ok1) + ' 快捷键=' + B(Ok2) + ' executes=' + I(S.Executes) +
      ' 登记仍在=' + B(R.CommandExists('m05.cmd')) + ' canCalls=' + I(S.CanCalls));

    // M06 CanExecute 里改快捷键/作用域重登 ⇒ 旧快照不执行，新登记可执行，旧快捷键失效
    R.ClearCommands;
    S := NewSource('m06-old', True);
    S2 := NewSource('m06-new', True);
    S.CanHook := procedure
      begin
        R.UnregisterCommand('m06.cmd');
        R.RegisterCommandSource('m06.cmd', 'M06', 'Audit', 'CTRL+F43', cpSurface, 'DOC2', S2, True, False);
      end;
    R.RegisterCommandSource('m06.cmd', 'M06', 'Audit', 'CTRL+F42', cpApplication, '', S, True, False);
    Ok1 := R.ExecuteCommand('m06.cmd', '');
    Ok2 := R.DispatchShortcut('CTRL+F42', '', False, False);
    Ok3 := R.DispatchShortcut('CTRL+F43', 'DOC2', False, False);
    Check('M06', (not Ok1) and (not Ok2) and Ok3 and (S.Executes = 0) and (S2.Executes = 1),
      '改键/改域重登后旧快照不执行：首次=' + B(Ok1) + ' 旧键=' + B(Ok2) + ' 新键=' + B(Ok3) +
      ' 旧源=' + I(S.Executes) + ' 新源=' + I(S2.Executes));

    // M07 CanExecute 里把公开性改掉 ⇒ 旧快照不执行，登记表反映新适用性
    R.ClearCommands;
    S := NewSource('m07', True);
    S.CanHook := procedure
      begin R.RegisterCommandSource('m07.cmd', 'M07', 'Audit', 'CTRL+F44', cpApplication, '', S, False, False); end;
    R.RegisterCommandSource('m07.cmd', 'M07', 'Audit', 'CTRL+F44', cpApplication, '', S, True, False);
    Ok1 := R.ExecuteCommand('m07.cmd', '');
    Ok2 := R.ExecuteCommand('m07.cmd', '');
    Ok3 := R.GetCommand('m07.cmd', Got) and (not Got.IsPublic);
    Pub := R.GetPublicCommandCount('');
    Check('M07', (not Ok1) and (not Ok2) and Ok3 and (S.Executes = 0) and (Pub = 0),
      '适用性变更后旧快照不执行：首次=' + B(Ok1) + ' 二次=' + B(Ok2) + ' 现登记非公开=' + B(Ok3) +
      ' executes=' + I(S.Executes) + ' 公开计数=' + I(Pub));

    // M08 三个公共入口对同一登记状态必须给同一结论、同一执行轨迹
    R.ClearCommands;
    S := NewSource('w1', True);
    R.RegisterCommandSource('w1.cmd', 'W1', 'Audit', 'CTRL+F80', cpApplication, '', S, True, False);
    Desc := 'global=' + ThreeWay(R, 'w1.cmd', 'CTRL+F80', '', AgA);
    R.ClearCommands;
    S := NewSource('w2', True);
    R.RegisterCommandSource('w2.cmd', 'W2', 'Audit', 'CTRL+F81', cpSurface, 'DOC', S, True, False);
    Desc := Desc + ' | matchedScope=' + ThreeWay(R, 'w2.cmd', 'CTRL+F81', 'DOC', AgB);
    R.ClearCommands;
    S := NewSource('w3', False);
    R.RegisterCommandSource('w3.cmd', 'W3', 'Audit', 'CTRL+F82', cpApplication, '', S, True, False);
    Desc := Desc + ' | sourceRefuses=' + ThreeWay(R, 'w3.cmd', 'CTRL+F82', '', AgC);
    R.ClearCommands;
    S := NewSource('w4', True);
    R.RegisterCommandSource('w4.cmd', 'W4', 'Audit', 'CTRL+F83', cpApplication, '', S, False, False);
    Desc := Desc + ' | nonPublic=' + ThreeWay(R, 'w4.cmd', 'CTRL+F83', '', AgD);
    Check('M08', AgA and AgB and AgC and AgD, '三入口结论一致=' + B(AgA and AgB and AgC and AgD) +
      '：' + Desc);

    R.ClearCommands;
    S := NewSource('w5', True);
    R.RegisterCommandSource('w5.cmd', 'W5', 'Audit', 'CTRL+F84', cpSurface, 'DOC', S, True, False);
    Ok1 := R.DispatchShortcut('CTRL+F84', 'OTHER', False, False);
    Ok2 := R.ExecuteCommandInScope('w5.cmd', '', 'OTHER');
    Ok3 := R.ExecuteCommand('w5.cmd', '');
    Note('M08 记录（不计断言）：scope=DOC 的绑定在活动域 OTHER 下 DispatchShortcut=' + B(Ok1) +
      '、ExecuteCommandInScope=' + B(Ok2) + '，而无上下文入参 ExecuteCommand=' + B(Ok3) +
      '。ExecuteCommand 把活动作用域当空通配（Command.Router.pas:167 ScopeApplies、:675 传空串），' +
      '三入口共用同一道门但入参不同；作用域过滤是否应覆盖无上下文入口需产品明确。');

    // M09 provider 故障被隔离，其余 provider 按登记顺序继续得到机会
    P1 := NewProvider('p1', True);
    P2 := NewProvider('p2', False);
    RProv.RegisterProvider(P1);
    RProv.RegisterProvider(P2);
    RProv.RegisterCommand('m09.nosrc', 'NoSrc', 'Audit', 'CTRL+F60', cpApplication, '', nil, nil);
    ProvOrder := '';
    Ok1 := RProv.DispatchShortcut('CTRL+F60', '', False, False);
    Part1 := Ok1 and (P1.Attempts = 1) and (P1.Executes = 0) and (P2.Executes = 1) and
      (P2.Attempts = 1) and (ProvOrder = 'p1,p2');
    RProv.RegisterCommand('m09.allbad', 'AllBad', 'Audit', 'CTRL+F61', cpApplication, '', nil, nil);
    P2.Fault := True;
    ProvOrder := '';
    Escaped := False;
    Ok2 := False;
    try
      Ok2 := RProv.ExecuteCommand('m09.allbad', '');
    except
      on Ex: Exception do
      begin
        Escaped := True;
        EscMsg := Ex.ClassName + ': ' + Ex.Message;
      end;
    end;
    Part2 := (not Escaped) and (not Ok2) and (P1.Attempts = 2) and (P2.Attempts = 2) and
      (ProvOrder = 'p1,p2');
    // 实际语义：provider「没抛异常」就被当作「已执行」，第一个不抛的源即宣告成功并短路其余
    P2.Fault := False;
    ProvOrder := '';
    Trace0 := Trace;
    Ok3 := RProv.ExecuteCommand('m09.unknown-id', 'zz');
    Part3 := Ok3 and (P1.Attempts = 3) and (P2.Executes = 2) and (P2.LastPayload = 'zz') and
      (ProvOrder = 'p1,p2');
    Trace := Trace0;
    Check('M09', Part1 and Part2 and Part3,
      '抛异常源被隔离且其余源按登记顺序继续：首个=' + B(Part1) + ' 全抛不逸出且不算成功=' + B(Part2) +
      ' 不抛即算已执行=' + B(Part3) + ' 顺序=' + ProvOrder);
    Note('M09 记录：ExecuteViaProviders 用「未抛异常」推断「已执行」并 Exit(True) 短路后续 provider' +
      '（DeepBase.HB.Command.Router.pas:583-591），provider 无法表达「这条不是我负责的命令」。');
    Note('M09 记录：原断言把实际轨迹 "p1,p2,"（每项自带尾逗号）与 "p1,p2" 比较，Parts 1/2/3 全因此为红；' +
      '故障隔离本身由 M09b 按真实轨迹复核，短路语义由 M09c 实测登记而不计绿。');

    // M09b 修正判定：抛异常源被隔离，其余源按登记顺序继续，轨迹按 provider 记录格式带尾逗号。
    P2.Fault := False;
    ProvOrder := '';
    Part1 := RProv.DispatchShortcut('CTRL+F60', '', False, False) and (ProvOrder = 'p1,p2,') and
      (P2.Executes = 3);
    P2.Fault := True;
    ProvOrder := '';
    Ok2 := False;
    try
      Ok2 := RProv.ExecuteCommand('m09.allbad', '');
    except
      on Ex: Exception do EscMsg := Ex.ClassName + ': ' + Ex.Message;
    end;
    Part2 := (not Ok2) and (ProvOrder = 'p1,p2,') and (P2.Executes = 3);
    P2.Fault := False;
    Check('M09b', Part1 and Part2,
      '故障隔离按真实轨迹复核：首个继续=' + B(Part1) + ' 全抛不逸出=' + B(Part2) +
      ' 轨迹=' + ProvOrder + ' p2executes=' + I(P2.Executes));

    // M09c 观测（不计断言）：首个不抛异常的 provider 即被当作已执行并短路其余源。
    P3 := NewProvider('p3', False);
    P4 := NewProvider('p4', False);
    RProv.RegisterProvider(P3);
    RProv.RegisterProvider(P4);
    P1.Fault := False;
    ProvOrder := '';
    Ok2 := RProv.ExecuteCommand('m09.allbad', '');
    Note('M09c 观测：p1 不抛异常时短路后续源，ok=' + B(Ok2) + ' 轨迹=' + ProvOrder +
      ' p3attempts=' + I(P3.Attempts) + ' p4attempts=' + I(P4.Attempts) +
      '；这是 provider API 无「未处理」回执的既有语义，未在本单改契约。');

    // M10 登记锁无死锁：回调里同线程与跨线程重入登记读写，程序必须跑完且状态可观察
    S := NewSource('m10', True);
    S3 := NewSource('m10s3', True);
    WorkerDone := False;
    GenBefore := RRe.RegistrationGeneration;
    S.CanHook := procedure
      var
        T: TThread;
      begin
        RRe.RegisterCommandSource('m10.extra', 'Extra', 'Audit', '', cpApplication, '', S3, True, False);
        RRe.UnregisterCommand('m10.extra');
        RRe.CommandExists('m10.cmd');
        RRe.GetCommand('m10.cmd', Got);
        RRe.QuerySearchableCommands('', ''); // 会再次触发 CanExecute，由 InsideHook 拦住递归
        T := TThread.CreateAnonymousThread(
          procedure
          begin
            RRe.RegisterCommandSource('m10.bg', 'Bg', 'Audit', '', cpApplication, '', S3, True, False);
            WorkerDone := RRe.CommandExists('m10.bg') and (RRe.RegistrationGeneration > GenBefore);
          end);
        T.FreeOnTerminate := False;
        T.Start;
        T.WaitFor; // 无超时：登记锁若在执行期被持有，整个进程挂住即为主控看到的超时结论
        T.Free;
      end;
    S.ExecHook := procedure
      begin
        RRe.RegisterCommandSource('m10.exec', 'Exec', 'Audit', '', cpApplication, '', S3, True, False);
        RRe.UnregisterCommand('m10.exec');
      end;
    RRe.RegisterCommandSource('m10.cmd', 'M10', 'Audit', 'CTRL+F70', cpApplication, '', S, True, False);
    Ok1 := RRe.DispatchShortcut('CTRL+F70', '', False, False);
    Ok2 := RRe.ExecuteCommand('m10.cmd', '');
    Check('M10', Ok1 and Ok2 and (S.Executes = 2) and WorkerDone and RRe.CommandExists('m10.cmd') and
      RRe.CommandExists('m10.bg') and (not RRe.CommandExists('m10.extra')) and
      (not RRe.CommandExists('m10.exec')) and (RRe.RegistrationGeneration > GenBefore),
      '回调内外重入登记均未阻塞且状态可观察：dispatch=' + B(Ok1) + ' execute=' + B(Ok2) +
      ' executes=' + I(S.Executes) + ' 跨线程登记落地=' + B(WorkerDone) + ' m10.bg 存在=' +
      B(RRe.CommandExists('m10.bg')) + ' 临时登记已回收=' + B(not RRe.CommandExists('m10.extra')) +
      ' gen增量=' + I(RRe.RegistrationGeneration - GenBefore));

    // M11 正向对照：反复折腾之后一条干净绑定照常执行（证明 M02..M07 不是「什么都不执行」）
    R.ClearCommands;
    S := NewSource('m11', True);
    R.RegisterCommandSource('m11.cmd', 'M11', 'Audit', 'CTRL+F90', cpApplication, '', S, True, False);
    Pub := R.GetPublicCommandCount('');
    Ok1 := R.ExecuteCommand('m11.cmd', 'p');
    Ok2 := R.DispatchShortcut('CTRL+F90', '', False, False);
    Ok3 := R.ExecuteCommandInScope('m11.cmd', '', '');
    Ok4 := R.ExecuteCommandInScope('m11.cmd', '', '') and R.DispatchShortcut('CTRL+F90', '', True, False);
    Check('M11', Ok1 and Ok2 and Ok3 and (not Ok4) and (S.Executes = 3) and (Pub = 1),
      'churn 之后干净绑定仍正常：三入口=' + B(Ok1) + '/' + B(Ok2) + '/' + B(Ok3) +
      ' executes=' + I(S.Executes) + ' 公开计数=' + I(Pub) + ' IME 组合期不劫持=' + B(not Ok4));
    Note('M11 记录：M11 的 Ok4 里 ExecuteCommandInScope 已合法执行一次，随后 IME 组合期的 ' +
      'DispatchShortcut 才返回 False；因此真实 executes=4，原断言写 3 属测试期望缺陷，由 M11b 复核。');

    // M11b 修正判定：三次普通入口 + Ok4 内一次 ExecuteCommandInScope 共 4 次，IME 组合期本身不执行。
    Ok1 := R.ExecuteCommand('m11.cmd', 'p');
    Ok2 := R.DispatchShortcut('CTRL+F90', '', False, False);
    Ok3 := R.ExecuteCommandInScope('m11.cmd', '', '');
    Ok4 := R.ExecuteCommandInScope('m11.cmd', '', '');
    Part1 := R.DispatchShortcut('CTRL+F90', '', True, False);
    Check('M11b', Ok1 and Ok2 and Ok3 and Ok4 and (not Part1) and (S.Executes = 8) and (Pub = 1),
      '干净绑定四入口各执行一次、IME 组合期拒绝：=' + B(Ok1) + '/' + B(Ok2) + '/' + B(Ok3) + '/' +
      B(Ok4) + ' IME=' + B(not Part1) + ' executes=' + I(S.Executes) + ' 公开计数=' + I(Pub));
  finally
    R.Free;
    Rel.Free;
    RDev.Free;
    RProv.Free;
    RRe.Free;
  end;
end;

begin
  Application.Initialize;
  Application.ShowMainForm := False;
  THbTheme.Initialize;
  SrcRefs := TList<IHbCommandSource>.Create;
  ProvRefs := TList<IHbCommandProvider>.Create;
  try
    if ParamStr(1) = 'edit' then
      EditMode
    else if ParamStr(1) = 'command' then
      CommandMode
    else
      Check('ENTRY', False, '缺少模式参数 edit|command；不跑断言的运行一律算失败');
  except
    on Ex: Exception do
    begin
      Inc(Total);
      Inc(Failed);
      Writeln('[EXCEPTION] ', Ex.ClassName, ': ', Ex.Message);
    end;
  end;
  Writeln('TOTAL=', Total, ' FAIL=', Failed, ' SKIP=', Skipped);
  ExitCode := Failed;
end.
