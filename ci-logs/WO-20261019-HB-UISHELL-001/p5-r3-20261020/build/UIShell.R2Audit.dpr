program UIShellR2Audit;
{$APPTYPE CONSOLE}
uses Winapi.Windows,Winapi.Messages,Winapi.UIAutomation,System.SysUtils,System.Classes,Vcl.Forms,Vcl.Controls,Vcl.Graphics,
 DeepBase.HB.Core,DeepBase.HB.VirtualList.Types,DeepBase.HB.Selection.Types,DeepBase.HB.Grid.Types,DeepBase.VCL.HB.Grid,DeepBase.VCL.HB.VirtualList,DeepBase.VCL.HB.Theme;
type
 TGridAccess=class(THbDataGrid) public procedure Press(K:Word;S:TShiftState);end;
 TRenderList=class(THbVirtualList) public procedure RenderTo(DC:HDC);end;
 TEvents=class
 public Calls:Integer;OldValue,NewValue:string;
 procedure Validate(Sender:TObject;R,C:Integer;const V:string;var OK:Boolean);
 procedure Commit(Sender:TObject;R,C:Integer;const O,N:string);
 end;
procedure TGridAccess.Press(K:Word;S:TShiftState);begin KeyDown(K,S);end;
procedure TRenderList.RenderTo(DC:HDC);begin PaintWindow(DC);end;
procedure TEvents.Validate(Sender:TObject;R,C:Integer;const V:string;var OK:Boolean);begin Inc(Calls);OK:=False;end;
procedure TEvents.Commit(Sender:TObject;R,C:Integer;const O,N:string);begin OldValue:=O;NewValue:=N;end;
var Total,Failed:Integer;OldMM:TMemoryManagerEx;Tracked:Pointer;Freed:Boolean;AllocCount:Integer;Allocations:array[0..1023] of Pointer;
function ObserveFree(P:Pointer):Integer;begin if P=Tracked then Freed:=True;Result:=OldMM.FreeMem(P);end;
function ObserveAlloc(N:NativeInt):Pointer;begin Result:=OldMM.GetMem(N);if AllocCount<Length(Allocations) then begin Allocations[AllocCount]:=Result;Inc(AllocCount);end;end;
procedure Check(const ID:string;OK:Boolean;const Detail:string);
begin Inc(Total);if not OK then Inc(Failed);if OK then Write('[PASS] ') else Write('[FAIL] ');Writeln(ID,' | ',Detail);Flush(Output);end;
procedure Seed(G:THbDataGrid;const V:string);begin G.StartEdit(0,0);G.SetEditText(V);G.CommitEdit;end;
procedure UIAEdit;
var F:TForm;G:THbDataGrid;GP:IGridProvider;Cell:IRawElementProviderSimple;VP:IValueProvider;C:THbGridColumnDef;HR:HRESULT;RO:BOOL;E:TEvents;
begin
 F:=TForm.CreateNew(nil);E:=TEvents.Create;
 try
  G:=THbDataGrid.Create(F);G.Parent:=F;G.AddColumn('name','Name',160);G.RowCount:=1;Seed(G,'original');Supports(G.CreateGridProvider,IGridProvider,GP);GP.GetItem(0,0,Cell);Supports(Cell,IValueProvider,VP);
  C:=G.Columns[0];C.IsReadOnly:=True;G.Columns[0]:=C;VP.get_IsReadOnly(RO);Check('U00',RO,'UIA advertises read-only column');HR:=VP.SetValue('forbidden');
  Check('U01',(HR<0) and (G.GetCellTextEffective(0,0)='original'),'read-only UIA write must reject; HRESULT='+IntToHex(HR,8)+' actual='+G.GetCellTextEffective(0,0));
  C.IsReadOnly:=False;G.Columns[0]:=C;Seed(G,'original');G.OnCellValidate:=E.Validate;E.Calls:=0;HR:=VP.SetValue('rejected');
  Check('U02',(E.Calls>0) and (G.GetCellTextEffective(0,0)='original'),'UIA must share validation; calls='+IntToStr(E.Calls)+' actual='+G.GetCellTextEffective(0,0));
  G.OnCellValidate:=nil;Seed(G,'before');G.OnCellCommit:=E.Commit;HR:=VP.SetValue('after');
  Check('U03',Succeeded(HR) and (E.OldValue='before') and (E.NewValue='after'),'commit callback old/new must preserve transaction; old='+E.OldValue+' new='+E.NewValue);
  G.Free;VP:=nil;Cell:=nil;GP:=nil;
 finally E.Free;F.Free;end;
end;
procedure ThemeOther;
var F:TForm;L:TRenderList;B:TBitmap;T:THbTokens;Actual,Expected:TColor;
begin
 F:=TForm.CreateNew(nil);B:=TBitmap.Create;
 try
  THbTheme.ApplyTheme('huanjin-gold');T:=THbTheme.Tokens;L:=TRenderList.Create(F);L.Parent:=F;L.SetBounds(0,0,420,180);B.SetSize(420,180);
  L.AddItem('one','g','G','Row','Summary','',btBrand,'',nil,ssSquare);L.RenderTo(B.Canvas.Handle);L.RenderTo(B.Canvas.Handle);Actual:=ColorToRGB(B.Canvas.Pixels[300,12]);Expected:=ColorToRGB(AlphaColorToColor(T.SurfaceAlt));
  Check('T00',Actual=Expected,'initial actual row fill expected='+IntToHex(Expected,6)+' actual='+IntToHex(Actual,6));
  T.SurfaceAlt:=$FF654321;THbTheme.RegisterOverride('huanjin-gold',T);THbTheme.ApplyTheme('huanjin-gold');L.RenderTo(B.Canvas.Handle);Actual:=ColorToRGB(B.Canvas.Pixels[300,12]);Expected:=ColorToRGB(AlphaColorToColor(THbTheme.Tokens.SurfaceAlt));
  Check('T01',Actual=Expected,'same DPI SurfaceAlt-only change expected='+IntToHex(Expected,6)+' actual='+IntToHex(Actual,6));
 finally B.Free;F.Free;end;
end;
procedure SelectionInput;
var F:TForm;G:TGridAccess;
begin
 F:=TForm.CreateNew(nil);
 try
  G:=TGridAccess.Create(F);G.Parent:=F;G.AddColumn('name','Name',160);G.RowCount:=1;G.StartEdit(0,0);G.Perform(WM_CHAR,Ord('A'),0);G.Perform(WM_CHAR,Ord('B'),0);G.Press(VK_LEFT,[ssShift]);G.Perform(WM_CHAR,Ord('X'),0);G.Perform(WM_KEYDOWN,VK_RETURN,0);
  Check('K02',G.GetCellTextEffective(0,0)='AX','Shift+Left must select and replace last character; actual='+G.GetCellTextEffective(0,0));
 finally F.Free;end;
end;
procedure CacheLifetimeV2;
var G:THbDataGrid;GP:IGridProvider;O1,O2:TObject;MM:TMemoryManagerEx;FreshAllocation:Boolean;I,N:Integer;HR:HRESULT;
begin
 G:=THbDataGrid.Create(nil);G.RowCount:=7;O1:=G.CreateGridProvider;Supports(O1,IGridProvider,GP);Tracked:=Pointer(O1);Freed:=False;GetMemoryManager(OldMM);MM:=OldMM;MM.FreeMem:=ObserveFree;SetMemoryManager(MM);try GP:=nil;finally SetMemoryManager(OldMM);end;
 AllocCount:=0;MM:=OldMM;MM.GetMem:=ObserveAlloc;SetMemoryManager(MM);try O2:=G.CreateGridProvider;finally SetMemoryManager(OldMM);end;
 FreshAllocation:=False;for I:=0 to AllocCount-1 do if Allocations[I]=Pointer(O2) then FreshAllocation:=True;
 Check('L01',Freed and FreshAllocation,'new provider must be freshly allocated; sameAddress='+BoolToStr(O1=O2,True)+' newAllocation='+BoolToStr(FreshAllocation,True));
 if FreshAllocation then begin Supports(O2,IGridProvider,GP);HR:=GP.get_RowCount(N);Check('L02',(HR=S_OK) and (N=7),'re-exported provider is valid for live grid');G.Free;GP:=nil;end;
end;
begin
 Application.Initialize;Application.ShowMainForm:=False;THbTheme.Initialize;
 try if ParamStr(1)='uiaedit' then UIAEdit else if ParamStr(1)='theme' then ThemeOther else if ParamStr(1)='selection' then SelectionInput else if ParamStr(1)='cachev2' then CacheLifetimeV2;
 except on E:Exception do begin Inc(Failed);Writeln('[EXCEPTION] ',E.ClassName,': ',E.Message);end;end;
 Writeln('TOTAL=',Total,' FAIL=',Failed);ExitCode:=Failed;
end.
