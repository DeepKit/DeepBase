{ ============================================================================
  TestUtil.GuardHeap - 测试页堆（释放后访问 / 重复释放 = 当场 AV）

  版本：1.0（Delphi 13.1 Win64）
  说明：
    悬垂指针读 freed 内存时，FastMM 的空闲块内容通常"看起来还好"，错误只在小概率下
    以 AV 冒头（见 THbPageViewHost.Destroy 悬垂页表：线上偶发关窗即崩）。页堆把受测
    代码期间的每一次分配放到独立页上，释放即 decommit 且地址永不复用，于是：
      - 释放后再读/写该块 → 立刻 EAccessViolation（确定性红测）
      - 重复释放 → 读块头即 AV
      - 越界进入下一页（尚未提交）→ AV
    用法：
      Guard := GuardHeap;                        // 开始接管（接口引用即作用域）
      try  ...受测代码...  finally Guard := nil;  // 离开即恢复原分配器
    接管前后的分配走原分配器，互不干扰；接管期间由其它线程分配的块同样落在页堆。
  ============================================================================ }

unit TestUtil.GuardHeap;

interface

uses
  System.SysUtils;

type
  /// <summary>
  /// 页堆作用域：持有期间新分配落在页堆；最后一个引用释放即恢复原分配器。
  /// </summary>
  IGuardHeapScope = interface
    ['{3D9B2F6E-6C2B-4E1D-9A55-2B85D7B14EF2}']
  end;

  /// <summary>页堆块头校验失败（传入了块内指针，或块头被越界写坏）。</summary>
  EGuardHeap = class(Exception);

/// <summary>开始页堆接管。返回的接口引用就是作用域，置 nil 即恢复。</summary>
function GuardHeap: IGuardHeapScope;

/// <summary>当前仍存活、落在页堆里的块数（诊断用）。</summary>
function GuardHeapLiveBlocks: Integer;

implementation

uses
  Winapi.Windows,
  System.Math,
  System.SyncObjs;

const
  HeaderBytes = 16;
  BlockMagic = UInt64($47554152_44485031); // 'GUARDHP1'
  RegionSize = NativeUInt(2048) shl 20;    // 2 GB 虚拟地址：只保留不提交，不占物理内存

type
  TGuardHeapScope = class(TInterfacedObject, IGuardHeapScope)
  public
    destructor Destroy; override;
  end;

var
  GOld: TMemoryManagerEx;
  GInstalled: Boolean = False;
  GDepth: Integer = 0;
  GRegionBase: NativeUInt = 0;
  GRegionEnd: NativeUInt = 0;
  GCursor: NativeInt = 0;
  GLive: Integer = 0;
  GPages: NativeUInt = 0; // 提交粒度 = 系统页大小

function InRegion(P: Pointer): Boolean; inline;
begin
  Result := (GRegionBase <> 0) and (NativeUInt(P) >= GRegionBase) and (NativeUInt(P) < GRegionEnd);
end;

function PagesFor(Size: NativeUInt): NativeUInt; inline;
begin
  Result := ((Size + HeaderBytes + GPages - 1) div GPages) * GPages;
end;

function GuardGetMem(Size: NativeInt): Pointer;
var
  Need, Base: NativeUInt;
begin
  if (GDepth = 0) or (GRegionBase = 0) then
    Exit(GOld.GetMem(Size));
  if Size <= 0 then
    Size := 1;
  Need := PagesFor(NativeUInt(Size));
  Base := NativeUInt(TInterlocked.Add(GCursor, NativeInt(Need))) - Need;
  // 页堆用不完也留退路：耗尽或提交失败就落回原分配器，绝不让测试因页堆本身失败。
  if (Base + Need > GRegionEnd) or
    (VirtualAlloc(Pointer(Base), Need, MEM_COMMIT, PAGE_READWRITE) = nil) then
    Exit(GOld.GetMem(Size));
  PUInt64(Base)^ := BlockMagic;
  PNativeUInt(Base + 8)^ := NativeUInt(Size);
  TInterlocked.Increment(GLive);
  Result := Pointer(Base + HeaderBytes);
end;

function GuardFreeMem(P: Pointer): Integer;
var
  Base: NativeUInt;
begin
  if (P = nil) or not InRegion(P) then
    Exit(GOld.FreeMem(P));
  Base := NativeUInt(P) - HeaderBytes;
  if PUInt64(Base)^ <> BlockMagic then
    raise EGuardHeap.CreateFmt(
      '页堆块头校验失败：传给 FreeMem 的不是块首地址（%p），疑似块内指针或越界写坏。', [P]);
  // decommit 后该地址范围永久 NOACCESS：任何释放后访问都会立刻 AV。
  VirtualFree(Pointer(Base), PagesFor(PNativeUInt(Base + 8)^), MEM_DECOMMIT);
  TInterlocked.Decrement(GLive);
  Result := 0;
end;

function GuardReallocMem(P: Pointer; Size: NativeInt): Pointer;
var
  OldSize: NativeUInt;
begin
  if P = nil then
    Exit(GuardGetMem(Size));
  if not InRegion(P) then
    Exit(GOld.ReallocMem(P, Size));
  if Size <= 0 then
    Size := 1;
  OldSize := PNativeUInt(NativeUInt(P) - 8)^;
  Result := GuardGetMem(Size);
  Move(P^, Result^, Min(NativeUInt(Size), OldSize));
  GuardFreeMem(P);
end;

function GuardAllocMem(Size: NativeInt): Pointer;
begin
  Result := GuardGetMem(Size);
  // 页堆块来自全新提交页，天然清零；落回原分配器的块才需要自己清。
  if (Result <> nil) and not InRegion(Result) then
    FillChar(Result^, Size, 0);
end;

function GuardRegisterLeak(P: Pointer): Boolean;
begin
  Result := GOld.RegisterExpectedMemoryLeak(P);
end;

function GuardUnregisterLeak(P: Pointer): Boolean;
begin
  Result := GOld.UnregisterExpectedMemoryLeak(P);
end;

procedure EnsureInstalled;
var
  Trampoline: TMemoryManagerEx;
  SI: TSystemInfo;
begin
  if GInstalled then
    Exit;
  Winapi.Windows.GetSystemInfo(SI);
  GPages := SI.dwPageSize;
  GRegionBase := NativeUInt(VirtualAlloc(nil, RegionSize, MEM_RESERVE, PAGE_NOACCESS));
  if GRegionBase = 0 then
    raise EGuardHeap.CreateFmt('页堆保留 2GB 虚拟地址失败（Win32 错误 %d）。', [GetLastError]);
  GRegionEnd := GRegionBase + RegionSize;
  GCursor := NativeInt(GRegionBase);
  GetMemoryManager(GOld);
  // 常驻的"转接器"：按地址识别页堆块，所以接管结束后再释放页堆块也安全。
  Trampoline.GetMem := GuardGetMem;
  Trampoline.FreeMem := GuardFreeMem;
  Trampoline.ReallocMem := GuardReallocMem;
  Trampoline.AllocMem := GuardAllocMem;
  Trampoline.RegisterExpectedMemoryLeak := GuardRegisterLeak;
  Trampoline.UnregisterExpectedMemoryLeak := GuardUnregisterLeak;
  SetMemoryManager(Trampoline);
  GInstalled := True;
end;

destructor TGuardHeapScope.Destroy;
begin
  TInterlocked.Decrement(GDepth);
  inherited;
end;

function GuardHeap: IGuardHeapScope;
begin
  EnsureInstalled;
  TInterlocked.Increment(GDepth);
  Result := TGuardHeapScope.Create;
end;

function GuardHeapLiveBlocks: Integer;
begin
  Result := GLive;
end;

end.
