{ ============================================================================
  Test.DeepBase.HB.PageHost - THbPageViewHost 生命周期与悬垂访问回归

  版本：1.0（Delphi 13.1 on Win64）
  说明：
    THbPageViewHost 是"非拥有式"页面宿主（poCallerOwned 内容归调用方），生命周期靠
    FreeNotification 纪律维持。Destroy 里 FPages.Free 之后没有置 nil，紧接着
    inherited Destroy 销毁 TabBar/容器时 VCL 回调 Notification(opRemove)，它读到的是
    已释放的页表——悬垂读平时靠"freed 内存恰好没被改写"蒙混，线上表现为关窗/换面
    偶发 AV（DeepShineStudio 关窗崩溃链的根因）。
    这组用例把宿主的完整生命周期（建→用→销）全部跑在页堆（TestUtil.GuardHeap）上：
    页表等对象必须建在页堆里，释放后访问才会当场 AV，成为确定性红测。
  ============================================================================ }

unit Test.DeepBase.HB.PageHost;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.UITypes,
  Vcl.Forms,
  Vcl.Controls,
  Vcl.ExtCtrls,
  DeepBase.HB.Core,
  DeepBase.HB.PageControl.Types,
  DeepBase.VCL.HB.PageControl,
  DeepBase.VCL.HB.PageHost,
  TestUtil.GuardHeap;

type
  [TestFixture]
  TTestHbPageViewHostLifetime = class
  public
    [Test]
    procedure Test_Destroy_WithCallerOwnedPages_NoUseAfterFree;

    [Test]
    procedure Test_Destroy_WithHostOwnedPages_FreesContent_NoUseAfterFree;

    [Test]
    procedure Test_OwnerFormDestroy_WithHostedPages_NoUseAfterFree;

    [Test]
    procedure Test_Destroy_ReleasesCallerOwnedContent_NeverFreesIt;

    [Test]
    procedure Test_ContentMovedToSecondHost_BothDestroyCleanly;

    [Test]
    procedure Test_ContentFreedExternally_DetachesFromPage_NoCrash;

    [Test]
    procedure Test_RebuildCycles_UnderGuardHeap_Stable;
  end;

implementation

function NewForm: TCustomForm;
begin
  Result := TForm.CreateNew(nil);
  TForm(Result).Position := poDesigned;
  Result.SetBounds(0, 0, 640, 480);
end;

function NewContent(AOwner: TComponent; const AName: string): TPanel;
begin
  // Dock/DeepShell 里的真实用法：内容无 Owner 或归窗体，绝不归宿主
  Result := TPanel.Create(AOwner);
  Result.Name := AName;
  Result.BevelOuter := bvNone;
end;

procedure PumpMessages(Times: Integer = 3);
var
  I: Integer;
begin
  for I := 1 to Times do
    Application.ProcessMessages;
end;

{ 建一个带 3 页的宿主并出句柄 }
procedure BuildHostedPages(AHost: THbPageViewHost; AOwnership: THbPageOwnership;
  out C1, C2, C3: TPanel);
begin
  C1 := NewContent(nil, 'pcOne');
  C2 := NewContent(nil, 'pcTwo');
  C3 := NewContent(nil, 'pcThree');
  AHost.AddPage('t1', '一', C1, AOwnership);
  AHost.AddPage('t2', '二', C2, AOwnership);
  AHost.AddPage('t3', '三', C3, AOwnership);
  AHost.SelectPage('t2');
  AHost.Parent.HandleNeeded;
  PumpMessages;
  Assert.AreEqual(3, AHost.PageCount);
end;

{ TTestHbPageViewHostLifetime }

procedure TTestHbPageViewHostLifetime.Test_Destroy_WithCallerOwnedPages_NoUseAfterFree;
var
  Form: TCustomForm;
  Host: THbPageViewHost;
  Guard: IGuardHeapScope;
  C1, C2, C3: TPanel;
begin
  Form := NewForm;
  try
    Guard := GuardHeap;
    try
      Host := THbPageViewHost.Create(Form);
      Host.Parent := Form;
      Host.Align := alClient;
      BuildHostedPages(Host, poCallerOwned, C1, C2, C3);
      Host.Free;

      // 调用方内容必须完好：已脱离宿主，且仍可正常挂到别处使用
      Assert.IsNull(C1.Parent);
      Assert.IsNull(C2.Parent);
      Assert.IsNull(C3.Parent);
      Form.InsertControl(C1);
      Assert.IsTrue(C1.Parent = Form);
    finally
      Guard := nil;
    end;
    FreeAndNil(C1);
    FreeAndNil(C2);
    FreeAndNil(C3);
  finally
    Form.Free;
  end;
end;

procedure TTestHbPageViewHostLifetime.Test_Destroy_WithHostOwnedPages_FreesContent_NoUseAfterFree;
var
  Form: TCustomForm;
  Host: THbPageViewHost;
  Guard: IGuardHeapScope;
  C1, C2, C3: TPanel;
begin
  Form := NewForm;
  try
    Guard := GuardHeap;
    try
      Host := THbPageViewHost.Create(Form);
      Host.Parent := Form;
      BuildHostedPages(Host, poHostOwned, C1, C2, C3);
      Host.Free; // 宿主拥有的内容随之销毁；页堆上任何释放后访问都会在这里 AV
    finally
      Guard := nil;
    end;
  finally
    Form.Free;
  end;
end;

procedure TTestHbPageViewHostLifetime.Test_OwnerFormDestroy_WithHostedPages_NoUseAfterFree;
var
  Form: TCustomForm;
  Host: THbPageViewHost;
  Guard: IGuardHeapScope;
  C1, C2, C3: TPanel;
begin
  Form := NewForm;
  try
    Guard := GuardHeap;
    try
      // 内容归窗体且先于宿主创建：窗体销毁时宿主先死（Owner 已 csDestroying），内容后死
      C1 := NewContent(Form, 'pcOne');
      C2 := NewContent(Form, 'pcTwo');
      C3 := NewContent(Form, 'pcThree');
      Host := THbPageViewHost.Create(Form);
      Host.Parent := Form;
      Host.AddPage('t1', '一', C1, poCallerOwned);
      Host.AddPage('t2', '二', C2, poCallerOwned);
      Host.AddPage('t3', '三', C3, poCallerOwned);
      Form.HandleNeeded;
      Form.Free;
      Form := nil;
    finally
      Guard := nil;
    end;
  finally
    Form.Free;
  end;
end;

procedure TTestHbPageViewHostLifetime.Test_Destroy_ReleasesCallerOwnedContent_NeverFreesIt;
var
  Form: TCustomForm;
  Host: THbPageViewHost;
  Guard: IGuardHeapScope;
  C1: TPanel;
begin
  Form := NewForm;
  try
    Guard := GuardHeap;
    try
      Host := THbPageViewHost.Create(Form);
      Host.Parent := Form;
      C1 := NewContent(nil, 'pcKeep');
      Host.AddPage('t1', '一', C1, poCallerOwned);
      Form.HandleNeeded;
      Host.Free;
      Assert.IsNull(C1.Parent);
      Assert.AreEqual('pcKeep', C1.Name);
      C1.Free; // 调用方自己释放，不能出任何问题
    finally
      Guard := nil;
    end;
  finally
    Form.Free;
  end;
end;

procedure TTestHbPageViewHostLifetime.Test_ContentMovedToSecondHost_BothDestroyCleanly;
var
  Form: TCustomForm;
  HostA, HostB: THbPageViewHost;
  Guard: IGuardHeapScope;
  C1: TPanel;
begin
  // Dock 换面：内容先停进第二个宿主，第一个宿主随后销毁
  Form := NewForm;
  try
    Guard := GuardHeap;
    try
      HostA := THbPageViewHost.Create(Form);
      HostA.Parent := Form;
      C1 := NewContent(nil, 'pcMove');
      HostA.AddPage('t1', '一', C1, poCallerOwned);
      Form.HandleNeeded;

      HostB := THbPageViewHost.Create(Form);
      HostB.Parent := Form;
      HostB.AddPage('t1', '一', C1, poCallerOwned);

      HostA.Free;
      HostB.Free;
      Assert.IsNull(C1.Parent);
      C1.Free;
    finally
      Guard := nil;
    end;
  finally
    Form.Free;
  end;
end;

procedure TTestHbPageViewHostLifetime.Test_ContentFreedExternally_DetachesFromPage_NoCrash;
var
  Form: TCustomForm;
  Host: THbPageViewHost;
  Guard: IGuardHeapScope;
  C1, C2: TPanel;
begin
  Form := NewForm;
  try
    Guard := GuardHeap;
    try
      Host := THbPageViewHost.Create(Form);
      Host.Parent := Form;
      C1 := NewContent(nil, 'pcGone');
      C2 := NewContent(nil, 'pcStay');
      Host.AddPage('t1', '一', C1, poCallerOwned);
      Host.AddPage('t2', '二', C2, poCallerOwned);
      Form.HandleNeeded;
      C1.Free; // FreeNotification 纪律：宿主必须摘掉悬垂引用
      Assert.IsNull(Host.GetPageContent('t1'));
      Assert.AreEqual(2, Host.PageCount);
      Assert.IsTrue(Host.GetPageContent('t2') = C2);
      Host.Free; // 若宿主仍握着已释放的 C1，这里会在页堆上 AV
      Assert.IsNull(C2.Parent);
      C2.Free;
    finally
      Guard := nil;
    end;
  finally
    Form.Free;
  end;
end;

procedure TTestHbPageViewHostLifetime.Test_RebuildCycles_UnderGuardHeap_Stable;
var
  Form: TCustomForm;
  Guard: IGuardHeapScope;
  Host: THbPageViewHost;
  C1, C2: TPanel;
  I: Integer;
begin
  // RebuildFromModel 的形态：同一批调用方内容在多个宿主之间反复"建-换-销"
  Form := NewForm;
  try
    Guard := GuardHeap;
    try
      C1 := NewContent(nil, 'pcR1');
      C2 := NewContent(nil, 'pcR2');
      for I := 1 to 12 do
      begin
        Host := THbPageViewHost.Create(Form);
        Host.Parent := Form;
        Host.AddPage('t1', '一', C1, poCallerOwned);
        Host.AddPage('t2', '二', C2, poCallerOwned);
        if I mod 4 = 0 then
          Form.HandleNeeded;
        Host.Free;
      end;
      Assert.IsNull(C1.Parent);
      Assert.IsNull(C2.Parent);
      C1.Free;
      C2.Free;
    finally
      Guard := nil;
    end;
  finally
    Form.Free;
  end;
end;

end.
