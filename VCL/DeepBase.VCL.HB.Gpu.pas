{ ============================================================================
  DeepBase.VCL.HB.Gpu - Dual-Engine B' Compositor Backend (v3.1)

  Gate 0:
  1. 复用检查：现有最近邻是 VCL/DeepBase.VCL.HB.RenderInfra.pas（仅 GDI+），
     经 actual read 核实无 D3D11/DXGI/D2D/DirectComposition 合成后端。
  2. 不复用理由：本单元实现 Round 1-4 定稿的五级降级梯子（Win11 DComp+Mica ->
     Win10 DComp 渐变 -> WARP 60Hz -> DIB BitBlt -> 无 Skia 纯 D2D）、按 256px
     台阶 + 25% 余量超额分配防拖边黑边、SwapChain 帧延迟同步及托盘 8x8 Trim。
  3. 落位：DeepBase/VCL/DeepBase.VCL.HB.Gpu.pas（已登记入 DeepBaseVCL.dpk）。
  ============================================================================ }

unit DeepBase.VCL.HB.Gpu;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  Winapi.Windows,
  Winapi.D3D11,
  Winapi.D3DCommon,
  Winapi.DXGI,
  Winapi.DXGI1_2,
  Winapi.DXGI1_3,
  Winapi.DxgiFormat,
  Winapi.DxgiType,
  Winapi.D2D1,
  System.SysUtils,
  System.UITypes,
  System.Math,
  System.Types,
  DeepBase.HB.VisualDerive,
  DeepBase.VCL.HB.Gpu.Api;

type
  THbBackendTier = (
    btWin11DCompMica,     // Win11 22621+ 硬件 D3D11 + DComp + 真 Mica
    btWin10DCompSolid,    // Win10 / 关闭透明 硬件 D3D11 + DComp 柔和渐变
    btWarp60Hz,           // Hyper-V / 软件渲染 WARP（封顶 60Hz，关实时模糊）
    btHwndFallback,       // D2D HwndRenderTarget 保底
    btSoftwareDib         // 无 D3D/D2D 时 DIB + BitBlt 保底
  );

  THbPremulBitmap = record
    Width: Integer;
    Height: Integer;
    Stride: Integer;
    Pixels: TArray<Byte>; // BGRA8888 premultiplied sRGB
    function IsValid: Boolean;
    function ByteCount: Int64;
  end;

  IHbRenderBackend = interface
    ['{D74A1C28-23B8-4F90-90F5-1C948DE80A11}']
    function GetTier: THbBackendTier;
    function GetIsMicaActive: Boolean;
    function GetTargetRefreshCapHz: Integer;
    function GetWaitableObject: THandle;
    function InitializeForWindow(AWnd: HWND; AWidthPx, AHeightPx, ADpi: Integer;
      const AVisual: THbDerivedVisual; AUseTopmostTarget: Boolean = False): Boolean;
    procedure Shutdown;
    function EnsureSize(AWidthPx, AHeightPx, ADpi: Integer; AIsInteractiveResize: Boolean;
      const AVisual: THbDerivedVisual): Boolean;
    function PresentPremulFrame(const AFrame: THbPremulBitmap; ADstW, ADstH: Integer;
      const AVisual: THbDerivedVisual; AWaitVSync: Boolean = True): Boolean;
    function WaitForCommit: Boolean;
    procedure TrimForTrayHide;
    function RecoverIfNeeded(AWnd: HWND; AWidthPx, AHeightPx, ADpi: Integer;
      const AVisual: THbDerivedVisual): Boolean;
    property Tier: THbBackendTier read GetTier;
    property IsMicaActive: Boolean read GetIsMicaActive;
    property TargetRefreshCapHz: Integer read GetTargetRefreshCapHz;
    property WaitableObject: THandle read GetWaitableObject;
  end;

  THbGpuBackend = class(TInterfacedObject, IHbRenderBackend)
  private
    FWnd: HWND;
    FTier: THbBackendTier;
    FIsMicaActive: Boolean;
    FUseTopmostTarget: Boolean;
    FIsWarpAdapter: Boolean;
    FClientW: Integer;
    FClientH: Integer;
    FAllocW: Integer;
    FAllocH: Integer;
    FDpi: Integer;
    FCapHz: Integer;

    FD3DDevice: ID3D11Device;
    FD3DContext: ID3D11DeviceContext;
    FDxgiDevice: IDXGIDevice;
    FSwapChain1: IDXGISwapChain1;
    FSwapChain2: IDXGISwapChain2;
    FWaitableObj: THandle;
    FD2DFactory: ID2D1Factory;
    FD2DRenderTarget: ID2D1RenderTarget;
    FDCompDevice: IDCompositionDesktopDevice;
    FDCompTarget: IDCompositionTarget;
    FDCompRoot: IDCompositionVisual2;
    FHwndRT: ID2D1HwndRenderTarget;
    FUploadBitmap: ID2D1Bitmap;
    FUploadW: Integer;
    FUploadH: Integer;

    // 软件 DIB 退路缓存
    FDibDC: HDC;
    FDibBmp: HBITMAP;
    FDibBits: Pointer;
    FDibW: Integer;
    FDibH: Integer;

    function CreateD3DDevice(AForceWarp: Boolean): Boolean;
    function CreateSwapChainAndDComp(AWidth, AHeight: Integer): Boolean;
    function BindSwapChainTarget: Boolean;
    procedure ReleaseSwapChainTarget;
    procedure ReleaseUploadBitmap;
    procedure ReleaseDib;
    function EnsureDib(AW, AH: Integer): Boolean;
    function PresentViaSwapChain(const AFrame: THbPremulBitmap; ADstW, ADstH: Integer;
      const AVisual: THbDerivedVisual; AWaitVSync: Boolean): Boolean;
    function PresentViaHwndRT(const AFrame: THbPremulBitmap; ADstW, ADstH: Integer;
      const AVisual: THbDerivedVisual): Boolean;
    function PresentViaDib(const AFrame: THbPremulBitmap; ADstW, ADstH: Integer): Boolean;
    function StepAllocDim(ANeed, ACurAlloc: Integer; AInteractive: Boolean): Integer;
    function UploadOrUpdateBitmap(ART: ID2D1RenderTarget; const AFrame: THbPremulBitmap): ID2D1Bitmap;
    class function ToD2DColorF(C: TAlphaColor; AAlpha: Single = 1.0): TD2D1ColorF; static;
  public
    constructor Create;
    destructor Destroy; override;
    class function SmokeTestDCompAndD3D(out AAdapterDesc: string; out AIsWarp: Boolean;
      out ADetail: string): Boolean; static;
    class function CanUseDirectComposition: Boolean; static;

    function GetTier: THbBackendTier;
    function GetIsMicaActive: Boolean;
    function GetTargetRefreshCapHz: Integer;
    function GetWaitableObject: THandle;
    function InitializeForWindow(AWnd: HWND; AWidthPx, AHeightPx, ADpi: Integer;
      const AVisual: THbDerivedVisual; AUseTopmostTarget: Boolean = False): Boolean;
    procedure Shutdown;
    function EnsureSize(AWidthPx, AHeightPx, ADpi: Integer; AIsInteractiveResize: Boolean;
      const AVisual: THbDerivedVisual): Boolean;
    function PresentPremulFrame(const AFrame: THbPremulBitmap; ADstW, ADstH: Integer;
      const AVisual: THbDerivedVisual; AWaitVSync: Boolean = True): Boolean;
    function WaitForCommit: Boolean;
    procedure TrimForTrayHide;
    function RecoverIfNeeded(AWnd: HWND; AWidthPx, AHeightPx, ADpi: Integer;
      const AVisual: THbDerivedVisual): Boolean;
  end;

function HbAllocPremulBitmap(AWidth, AHeight: Integer): THbPremulBitmap;

implementation

const
  HB_DXGI_SWAP_CHAIN_FLAG_WAITABLE = $00000040; // DXGI_SWAP_CHAIN_FLAG_FRAME_LATENCY_WAITABLE_OBJECT
  HB_SWAP_CHAIN_FLAGS = HB_DXGI_SWAP_CHAIN_FLAG_WAITABLE;
  HB_DXGI_ERROR_DEVICE_REMOVED = HRESULT($887A0005);
  HB_DXGI_ERROR_DEVICE_RESET   = HRESULT($887A0007);
  HB_D2DERR_RECREATE_TARGET    = HRESULT($8899000C);
  HB_WARP_VENDOR_ID            = $1414;

function HbAllocPremulBitmap(AWidth, AHeight: Integer): THbPremulBitmap;
begin
  Result.Width := Max(0, AWidth);
  Result.Height := Max(0, AHeight);
  Result.Stride := Result.Width * 4;
  if (Result.Width > 0) and (Result.Height > 0) then
    SetLength(Result.Pixels, Result.Stride * Result.Height)
  else
    SetLength(Result.Pixels, 0);
end;

function THbPremulBitmap.IsValid: Boolean;
begin
  Result := (Width > 0) and (Height > 0) and (Stride >= Width * 4) and
            (Length(Pixels) >= Stride * Height);
end;

function THbPremulBitmap.ByteCount: Int64;
begin
  Result := Int64(Length(Pixels));
end;

{ THbGpuBackend }

constructor THbGpuBackend.Create;
begin
  inherited Create;
  FDpi := 96;
  FCapHz := 60;
  FTier := btSoftwareDib;
end;

destructor THbGpuBackend.Destroy;
begin
  Shutdown;
  inherited Destroy;
end;

class function THbGpuBackend.ToD2DColorF(C: TAlphaColor; AAlpha: Single): TD2D1ColorF;
begin
  Result.r := TAlphaColorRec(C).R / 255.0;
  Result.g := TAlphaColorRec(C).G / 255.0;
  Result.b := TAlphaColorRec(C).B / 255.0;
  Result.a := AAlpha;
end;

class function THbGpuBackend.SmokeTestDCompAndD3D(out AAdapterDesc: string;
  out AIsWarp: Boolean; out ADetail: string): Boolean;
var
  FL: D3D_FEATURE_LEVEL;
  Dev: ID3D11Device;
  Ctx: ID3D11DeviceContext;
  DxgiDev: IDXGIDevice;
  Adapter: IDXGIAdapter;
  Desc: DXGI_ADAPTER_DESC;
  DComp: IDCompositionDesktopDevice;
  Vis: IDCompositionVisual2;
  ClipRect: TD2DRectF;
  HR: HRESULT;
  D2DFac: ID2D1Factory;
begin
  HbMaskFpuExceptions;
  AAdapterDesc := '';
  AIsWarp := False;
  ADetail := '';
  Result := False;

  HR := D3D11CreateDevice(nil, D3D_DRIVER_TYPE_HARDWARE, 0,
    Ord(D3D11_CREATE_DEVICE_BGRA_SUPPORT), nil, 0, D3D11_SDK_VERSION,
    Dev, FL, Ctx);
  if Failed(HR) or (Dev = nil) then
  begin
    AIsWarp := True;
    HR := D3D11CreateDevice(nil, D3D_DRIVER_TYPE_WARP, 0,
      Ord(D3D11_CREATE_DEVICE_BGRA_SUPPORT), nil, 0, D3D11_SDK_VERSION,
      Dev, FL, Ctx);
  end;
  if Failed(HR) or (Dev = nil) then
  begin
    ADetail := Format('D3D11CreateDevice failed HR=$%.8x', [HR]);
    Exit;
  end;

  if Succeeded(Dev.QueryInterface(IDXGIDevice, DxgiDev)) and (DxgiDev <> nil) then
  begin
    if Succeeded(DxgiDev.GetAdapter(Adapter)) and (Adapter <> nil) then
    begin
      FillChar(Desc, SizeOf(Desc), 0);
      if Succeeded(Adapter.GetDesc(Desc)) then
      begin
        AAdapterDesc := WideCharToString(Desc.Description);
        if Desc.VendorId = HB_WARP_VENDOR_ID then
          AIsWarp := True;
      end;
    end;
  end;

  HR := D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, IID_ID2D1Factory, nil, D2DFac);
  if Failed(HR) or (D2DFac = nil) then
  begin
    ADetail := Format('D2D1CreateFactory failed HR=$%.8x', [HR]);
    Exit;
  end;

  // DComp COM 虚表冒烟校验（逐项验证重载倒序函数 SetOffsetX/SetClip/SetContent）
  HR := HbDCompositionCreateDevice2(DxgiDev, IID_IDCompositionDesktopDevice, DComp);
  if Failed(HR) or (DComp = nil) then
  begin
    ADetail := Format('DCompositionCreateDevice2 failed HR=$%.8x', [HR]);
    Exit;
  end;
  HR := DComp.CreateVisual(Vis);
  if Failed(HR) or (Vis = nil) then
  begin
    ADetail := Format('DComp.CreateVisual failed HR=$%.8x', [HR]);
    Exit;
  end;
  HR := Vis.SetOffsetX(12.5);
  if Failed(HR) then
  begin
    ADetail := Format('DComp.SetOffsetX failed HR=$%.8x', [HR]);
    Exit;
  end;
  HR := Vis.SetOffsetY(6.0);
  if Failed(HR) then
  begin
    ADetail := Format('DComp.SetOffsetY failed HR=$%.8x', [HR]);
    Exit;
  end;
  ClipRect.left := 0;
  ClipRect.top := 0;
  ClipRect.right := 320;
  ClipRect.bottom := 200;
  HR := Vis.SetClip(ClipRect);
  if Failed(HR) then
  begin
    ADetail := Format('DComp.SetClip failed HR=$%.8x', [HR]);
    Exit;
  end;
  HR := Vis.SetContent(nil);
  if Failed(HR) then
  begin
    ADetail := Format('DComp.SetContent failed HR=$%.8x', [HR]);
    Exit;
  end;

  ADetail := Format('D3D11+D2D1+DComp OK (warp=%d, FL=$%x)', [Ord(AIsWarp), Ord(FL)]);
  Result := True;
end;

var
  GDCompProbeDone: Boolean = False;
  GDCompProbeOk: Boolean = False;

class function THbGpuBackend.CanUseDirectComposition: Boolean;
var
  AdapterDesc, Detail: string;
  IsWarp: Boolean;
begin
  if not GDCompProbeDone then
  begin
    GDCompProbeOk := SmokeTestDCompAndD3D(AdapterDesc, IsWarp, Detail);
    GDCompProbeDone := True;
  end;
  Result := GDCompProbeOk;
end;

function THbGpuBackend.CreateD3DDevice(AForceWarp: Boolean): Boolean;
var
  FL: D3D_FEATURE_LEVEL;
  DriverType: D3D_DRIVER_TYPE;
  Adapter: IDXGIAdapter;
  Desc: DXGI_ADAPTER_DESC;
  HR: HRESULT;
begin
  FIsWarpAdapter := AForceWarp;
  if AForceWarp then
    DriverType := D3D_DRIVER_TYPE_WARP
  else
    DriverType := D3D_DRIVER_TYPE_HARDWARE;

  HR := D3D11CreateDevice(nil, DriverType, 0,
    Ord(D3D11_CREATE_DEVICE_BGRA_SUPPORT), nil, 0, D3D11_SDK_VERSION,
    FD3DDevice, FL, FD3DContext);
  if Failed(HR) and (not AForceWarp) then
  begin
    FIsWarpAdapter := True;
    HR := D3D11CreateDevice(nil, D3D_DRIVER_TYPE_WARP, 0,
      Ord(D3D11_CREATE_DEVICE_BGRA_SUPPORT), nil, 0, D3D11_SDK_VERSION,
      FD3DDevice, FL, FD3DContext);
  end;
  if Failed(HR) or (FD3DDevice = nil) then
    Exit(False);

  if Failed(FD3DDevice.QueryInterface(IDXGIDevice, FDxgiDevice)) or (FDxgiDevice = nil) then
    Exit(False);

  if Succeeded(FDxgiDevice.GetAdapter(Adapter)) and (Adapter <> nil) then
  begin
    FillChar(Desc, SizeOf(Desc), 0);
    if Succeeded(Adapter.GetDesc(Desc)) then
      if Desc.VendorId = HB_WARP_VENDOR_ID then
        FIsWarpAdapter := True;
  end;

  if FD2DFactory = nil then
  begin
    HR := D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, IID_ID2D1Factory, nil, FD2DFactory);
    if Failed(HR) or (FD2DFactory = nil) then
      Exit(False);
  end;
  Result := True;
end;

function THbGpuBackend.CreateSwapChainAndDComp(AWidth, AHeight: Integer): Boolean;
var
  Adapter: IDXGIAdapter;
  Factory2: IDXGIFactory2;
  SCDesc: DXGI_SWAP_CHAIN_DESC1;
  HR: HRESULT;
begin
  Result := False;
  if (FDxgiDevice = nil) or (FWnd = 0) then
    Exit;
  if Failed(FDxgiDevice.GetAdapter(Adapter)) or (Adapter = nil) then
    Exit;
  if Failed(Adapter.GetParent(IDXGIFactory2, Factory2)) or (Factory2 = nil) then
    Exit;

  FillChar(SCDesc, SizeOf(SCDesc), 0);
  SCDesc.Width := Cardinal(Max(8, AWidth));
  SCDesc.Height := Cardinal(Max(8, AHeight));
  SCDesc.Format := DXGI_FORMAT_B8G8R8A8_UNORM;
  SCDesc.Stereo := False;
  SCDesc.SampleDesc.Count := 1;
  SCDesc.SampleDesc.Quality := 0;
  SCDesc.BufferUsage := DXGI_USAGE_RENDER_TARGET_OUTPUT;
  SCDesc.BufferCount := 2;
  SCDesc.Scaling := DXGI_SCALING_STRETCH;
  SCDesc.SwapEffect := DXGI_SWAP_EFFECT_FLIP_SEQUENTIAL;
  SCDesc.AlphaMode := DXGI_ALPHA_MODE_PREMULTIPLIED;
  SCDesc.Flags := HB_SWAP_CHAIN_FLAGS;

  HR := Factory2.CreateSwapChainForComposition(FD3DDevice, @SCDesc, nil, FSwapChain1);
  if Failed(HR) or (FSwapChain1 = nil) then
    Exit;

  if Succeeded(FSwapChain1.QueryInterface(IDXGISwapChain2, FSwapChain2)) and (FSwapChain2 <> nil) then
  begin
    FSwapChain2.SetMaximumFrameLatency(1);
    FWaitableObj := FSwapChain2.GetFrameLatencyWaitableObject;
  end;

  HR := HbDCompositionCreateDevice2(FDxgiDevice, IID_IDCompositionDesktopDevice, FDCompDevice);
  if Failed(HR) or (FDCompDevice = nil) then
    Exit;
  HR := FDCompDevice.CreateTargetForHwnd(FWnd, FUseTopmostTarget, FDCompTarget);
  if Failed(HR) or (FDCompTarget = nil) then
    Exit;
  HR := FDCompDevice.CreateVisual(FDCompRoot);
  if Failed(HR) or (FDCompRoot = nil) then
    Exit;
  if Failed(FDCompRoot.SetContent(FSwapChain1)) then
    Exit;
  if Failed(FDCompTarget.SetRoot(FDCompRoot)) then
    Exit;
  if Failed(FDCompDevice.Commit) then
    Exit;

  FAllocW := Integer(SCDesc.Width);
  FAllocH := Integer(SCDesc.Height);
  Result := BindSwapChainTarget;
end;

function THbGpuBackend.BindSwapChainTarget: Boolean;
var
  DxgiSurf: IDXGISurface;
  Props: TD2D1RenderTargetProperties;
  HR: HRESULT;
begin
  ReleaseSwapChainTarget;
  Result := False;
  if (FSwapChain1 = nil) or (FD2DFactory = nil) then
    Exit;
  HR := FSwapChain1.GetBuffer(0, IDXGISurface, DxgiSurf);
  if Failed(HR) or (DxgiSurf = nil) then
    Exit;
  Props.&type := D2D1_RENDER_TARGET_TYPE_DEFAULT;
  Props.pixelFormat.format := DXGI_FORMAT_B8G8R8A8_UNORM;
  Props.pixelFormat.alphaMode := D2D1_ALPHA_MODE_PREMULTIPLIED;
  Props.dpiX := 96.0;
  Props.dpiY := 96.0;
  Props.usage := D2D1_RENDER_TARGET_USAGE_NONE;
  Props.minLevel := D2D1_FEATURE_LEVEL_DEFAULT;

  HR := FD2DFactory.CreateDxgiSurfaceRenderTarget(DxgiSurf, Props, FD2DRenderTarget);
  Result := Succeeded(HR) and (FD2DRenderTarget <> nil);
end;

procedure THbGpuBackend.ReleaseUploadBitmap;
begin
  FUploadBitmap := nil;
  FUploadW := 0;
  FUploadH := 0;
end;

procedure THbGpuBackend.ReleaseSwapChainTarget;
begin
  ReleaseUploadBitmap;
  FD2DRenderTarget := nil;
end;

procedure THbGpuBackend.ReleaseDib;
begin
  if FDibBmp <> 0 then
  begin
    DeleteObject(FDibBmp);
    FDibBmp := 0;
  end;
  if FDibDC <> 0 then
  begin
    DeleteDC(FDibDC);
    FDibDC := 0;
  end;
  FDibBits := nil;
  FDibW := 0;
  FDibH := 0;
end;

function THbGpuBackend.EnsureDib(AW, AH: Integer): Boolean;
var
  BI: TBitmapInfo;
begin
  if (AW <= 0) or (AH <= 0) then
    Exit(False);
  if (FDibBmp <> 0) and (FDibW = AW) and (FDibH = AH) then
    Exit(True);
  ReleaseDib;
  FDibDC := CreateCompatibleDC(0);
  if FDibDC = 0 then
    Exit(False);
  FillChar(BI, SizeOf(BI), 0);
  BI.bmiHeader.biSize := SizeOf(TBitmapInfoHeader);
  BI.bmiHeader.biWidth := AW;
  BI.bmiHeader.biHeight := -AH; // top-down BGRA
  BI.bmiHeader.biPlanes := 1;
  BI.bmiHeader.biBitCount := 32;
  BI.bmiHeader.biCompression := BI_RGB;
  FDibBmp := CreateDIBSection(FDibDC, BI, DIB_RGB_COLORS, FDibBits, 0, 0);
  if (FDibBmp = 0) or (FDibBits = nil) then
  begin
    ReleaseDib;
    Exit(False);
  end;
  SelectObject(FDibDC, FDibBmp);
  FDibW := AW;
  FDibH := AH;
  Result := True;
end;

function THbGpuBackend.InitializeForWindow(AWnd: HWND; AWidthPx, AHeightPx, ADpi: Integer;
  const AVisual: THbDerivedVisual; AUseTopmostTarget: Boolean): Boolean;
var
  HwndProps: TD2D1HwndRenderTargetProperties;
  RTProps: TD2D1RenderTargetProperties;
  MonitorHz: Integer;
begin
  HbMaskFpuExceptions;
  Shutdown;
  FWnd := AWnd;
  FDpi := Max(96, ADpi);
  FClientW := Max(8, AWidthPx);
  FClientH := Max(8, AHeightPx);
  FUseTopmostTarget := AUseTopmostTarget;

  MonitorHz := HbGetMonitorRefreshHz(AWnd);
  FCapHz := HbComputeTargetRefreshHz(MonitorHz, HbIsPowerSaverOrBattery);

  if CreateD3DDevice(False) then
  begin
    if CreateSwapChainAndDComp(FClientW, FClientH) then
    begin
      if FIsWarpAdapter then
      begin
        FTier := btWarp60Hz;
        FIsMicaActive := False;
        FCapHz := Min(60, FCapHz);
      end
      else if AVisual.UseMica and HbIsWin11MicaCapable then
      begin
        FTier := btWin11DCompMica;
        FIsMicaActive := True;
      end
      else
      begin
        FTier := btWin10DCompSolid;
        FIsMicaActive := False;
      end;
      Exit(True);
    end;
  end;

  // DComp 不可用时退回 ID2D1HwndRenderTarget
  if FD2DFactory = nil then
    D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, IID_ID2D1Factory, nil, FD2DFactory);
  if (FD2DFactory <> nil) and (FWnd <> 0) then
  begin
    RTProps.&type := D2D1_RENDER_TARGET_TYPE_DEFAULT;
    RTProps.pixelFormat.format := DXGI_FORMAT_B8G8R8A8_UNORM;
    RTProps.pixelFormat.alphaMode := D2D1_ALPHA_MODE_IGNORE;
    RTProps.dpiX := 96.0;
    RTProps.dpiY := 96.0;
    RTProps.usage := D2D1_RENDER_TARGET_USAGE_NONE;
    RTProps.minLevel := D2D1_FEATURE_LEVEL_DEFAULT;
    HwndProps.hwnd := FWnd;
    HwndProps.pixelSize.width := Cardinal(FClientW);
    HwndProps.pixelSize.height := Cardinal(FClientH);
    HwndProps.presentOptions := D2D1_PRESENT_OPTIONS_NONE;
    if Succeeded(FD2DFactory.CreateHwndRenderTarget(RTProps, HwndProps, FHwndRT)) and (FHwndRT <> nil) then
    begin
      FTier := btHwndFallback;
      FIsMicaActive := False;
      FCapHz := Min(60, FCapHz);
      Exit(True);
    end;
  end;

  FTier := btSoftwareDib;
  FIsMicaActive := False;
  FCapHz := 60;
  Result := True;
end;

procedure THbGpuBackend.Shutdown;
begin
  ReleaseSwapChainTarget;
  FHwndRT := nil;
  if FWaitableObj <> 0 then
  begin
    CloseHandle(FWaitableObj);
    FWaitableObj := 0;
  end;
  FDCompRoot := nil;
  FDCompTarget := nil;
  FDCompDevice := nil;
  FSwapChain2 := nil;
  FSwapChain1 := nil;
  FDxgiDevice := nil;
  FD3DContext := nil;
  FD3DDevice := nil;
  ReleaseDib;
  FAllocW := 0;
  FAllocH := 0;
end;

function THbGpuBackend.StepAllocDim(ANeed, ACurAlloc: Integer; AInteractive: Boolean): Integer;
var
  Rounded: Integer;
begin
  ANeed := Max(8, ANeed);
  if AInteractive then
  begin
    if ANeed <= ACurAlloc then
      Exit(ACurAlloc);
    // 向上取整到 256px 且至少多留 25% 余量，拖边缩放不频繁 ResizeBuffers
    Rounded := Ceil(ANeed * 1.25 / 256.0) * 256;
    Result := Max(ANeed, Rounded);
  end
  else
  begin
    if (ACurAlloc >= ANeed) and (ACurAlloc <= Round(ANeed * 1.25) + 64) then
      Exit(ACurAlloc);
    Result := ANeed;
  end;
end;

function THbGpuBackend.EnsureSize(AWidthPx, AHeightPx, ADpi: Integer;
  AIsInteractiveResize: Boolean; const AVisual: THbDerivedVisual): Boolean;
var
  NewAllocW, NewAllocH: Integer;
  Sz: TD2D1SizeU;
  HR: HRESULT;
  ClipRect: TD2DRectF;
begin
  if (AWidthPx <= 0) or (AHeightPx <= 0) then
    Exit(False);
  FClientW := AWidthPx;
  FClientH := AHeightPx;
  FDpi := Max(96, ADpi);
  Result := True;

  if FTier in [btWin11DCompMica, btWin10DCompSolid, btWarp60Hz] then
  begin
    NewAllocW := StepAllocDim(AWidthPx, FAllocW, AIsInteractiveResize);
    NewAllocH := StepAllocDim(AHeightPx, FAllocH, AIsInteractiveResize);
    if (FSwapChain1 <> nil) and ((NewAllocW <> FAllocW) or (NewAllocH <> FAllocH)) then
    begin
      ReleaseSwapChainTarget;
      HR := FSwapChain1.ResizeBuffers(0, Cardinal(NewAllocW), Cardinal(NewAllocH),
        DXGI_FORMAT_UNKNOWN, HB_SWAP_CHAIN_FLAGS);
      if Failed(HR) then
        Exit(False);
      FAllocW := NewAllocW;
      FAllocH := NewAllocH;
      if not BindSwapChainTarget then
        Exit(False);
    end;
    if FDCompRoot <> nil then
    begin
      ClipRect.left := 0;
      ClipRect.top := 0;
      ClipRect.right := AWidthPx;
      ClipRect.bottom := AHeightPx;
      FDCompRoot.SetClip(ClipRect);
    end;
  end
  else if (FTier = btHwndFallback) and (FHwndRT <> nil) then
  begin
    Sz.width := Cardinal(AWidthPx);
    Sz.height := Cardinal(AHeightPx);
    FHwndRT.Resize(Sz);
  end;
  if AVisual.IsHighContrastMode then
    FIsMicaActive := False;
end;

function THbGpuBackend.UploadOrUpdateBitmap(ART: ID2D1RenderTarget;
  const AFrame: THbPremulBitmap): ID2D1Bitmap;
var
  BmpProps: TD2D1BitmapProperties;
  Sz: TD2D1SizeU;
  DstRect: TD2D1RectU;
  HR: HRESULT;
begin
  Result := nil;
  if (ART = nil) or (not AFrame.IsValid) then
    Exit;
  if (FUploadBitmap <> nil) and (FUploadW = AFrame.Width) and (FUploadH = AFrame.Height) then
  begin
    DstRect.left := 0;
    DstRect.top := 0;
    DstRect.right := Cardinal(AFrame.Width);
    DstRect.bottom := Cardinal(AFrame.Height);
    if Succeeded(FUploadBitmap.CopyFromMemory(DstRect, @AFrame.Pixels[0], Cardinal(AFrame.Stride))) then
      Exit(FUploadBitmap);
    ReleaseUploadBitmap;
  end;

  Sz.width := Cardinal(AFrame.Width);
  Sz.height := Cardinal(AFrame.Height);
  BmpProps.pixelFormat.format := DXGI_FORMAT_B8G8R8A8_UNORM;
  BmpProps.pixelFormat.alphaMode := D2D1_ALPHA_MODE_PREMULTIPLIED;
  BmpProps.dpiX := 96.0;
  BmpProps.dpiY := 96.0;
  HR := ART.CreateBitmap(Sz, @AFrame.Pixels[0], Cardinal(AFrame.Stride), BmpProps, FUploadBitmap);
  if Succeeded(HR) and (FUploadBitmap <> nil) then
  begin
    FUploadW := AFrame.Width;
    FUploadH := AFrame.Height;
    Result := FUploadBitmap;
  end;
end;

function THbGpuBackend.PresentViaSwapChain(const AFrame: THbPremulBitmap;
  ADstW, ADstH: Integer; const AVisual: THbDerivedVisual; AWaitVSync: Boolean): Boolean;
var
  Bmp: ID2D1Bitmap;
  DstR, SrcR: TD2DRectF;
  HR: HRESULT;
  SyncInt: Cardinal;
begin
  Result := False;
  if (FD2DRenderTarget = nil) or (FSwapChain1 = nil) then
    Exit;
  if AWaitVSync and (FWaitableObj <> 0) then
    WaitForSingleObject(FWaitableObj, 18);

  Bmp := UploadOrUpdateBitmap(FD2DRenderTarget, AFrame);
  if Bmp = nil then
    Exit;

  FD2DRenderTarget.BeginDraw;
  if AVisual.UseMica and FIsMicaActive then
    // 真 Mica：全透明清屏 + 主题色柔和染色，保留壁纸层次
    FD2DRenderTarget.Clear(ToD2DColorF(AVisual.MicaTintColor, AVisual.MicaTintAlpha))
  else
    // 超额分配余量先填主题底色 S0，杜绝拖边黑边
    FD2DRenderTarget.Clear(ToD2DColorF(AVisual.S0, 1.0));

  DstR.left := 0; DstR.top := 0; DstR.right := ADstW; DstR.bottom := ADstH;
  SrcR.left := 0; SrcR.top := 0; SrcR.right := AFrame.Width; SrcR.bottom := AFrame.Height;
  FD2DRenderTarget.DrawBitmap(Bmp, @DstR, 1.0, D2D1_BITMAP_INTERPOLATION_MODE_LINEAR, @SrcR);
  HR := FD2DRenderTarget.EndDraw;
  if HR = HB_D2DERR_RECREATE_TARGET then
  begin
    BindSwapChainTarget;
    Exit(False);
  end;
  if Failed(HR) then
    Exit(False);

  if AWaitVSync then SyncInt := 1 else SyncInt := 0;
  HR := FSwapChain1.Present(SyncInt, 0);
  if (HR = HB_DXGI_ERROR_DEVICE_REMOVED) or (HR = HB_DXGI_ERROR_DEVICE_RESET) then
    Exit(False);
  if FDCompDevice <> nil then
    FDCompDevice.Commit;
  Result := Succeeded(HR);
end;

function THbGpuBackend.PresentViaHwndRT(const AFrame: THbPremulBitmap;
  ADstW, ADstH: Integer; const AVisual: THbDerivedVisual): Boolean;
var
  Bmp: ID2D1Bitmap;
  DstR, SrcR: TD2DRectF;
  HR: HRESULT;
begin
  Result := False;
  if FHwndRT = nil then
    Exit;
  Bmp := UploadOrUpdateBitmap(FHwndRT, AFrame);
  if Bmp = nil then
    Exit;
  FHwndRT.BeginDraw;
  FHwndRT.Clear(ToD2DColorF(AVisual.S0, 1.0));
  DstR.left := 0; DstR.top := 0; DstR.right := ADstW; DstR.bottom := ADstH;
  SrcR.left := 0; SrcR.top := 0; SrcR.right := AFrame.Width; SrcR.bottom := AFrame.Height;
  FHwndRT.DrawBitmap(Bmp, @DstR, 1.0, D2D1_BITMAP_INTERPOLATION_MODE_LINEAR, @SrcR);
  HR := FHwndRT.EndDraw;
  if HR = HB_D2DERR_RECREATE_TARGET then
    ReleaseUploadBitmap;
  Result := Succeeded(HR);
end;

function THbGpuBackend.PresentViaDib(const AFrame: THbPremulBitmap;
  ADstW, ADstH: Integer): Boolean;
var
  WinDC: HDC;
  CopyH, RowBytes, Y: Integer;
  SrcP, DstP: PByte;
begin
  Result := False;
  if (FWnd = 0) or (not AFrame.IsValid) then
    Exit;
  if not EnsureDib(AFrame.Width, AFrame.Height) then
    Exit;
  CopyH := Min(FDibH, AFrame.Height);
  RowBytes := Min(FDibW * 4, AFrame.Stride);
  SrcP := @AFrame.Pixels[0];
  DstP := PByte(FDibBits);
  for Y := 0 to CopyH - 1 do
  begin
    Move(SrcP^, DstP^, RowBytes);
    Inc(SrcP, AFrame.Stride);
    Inc(DstP, FDibW * 4);
  end;
  WinDC := GetDC(FWnd);
  if WinDC <> 0 then
  begin
    try
      if (ADstW = AFrame.Width) and (ADstH = AFrame.Height) then
        BitBlt(WinDC, 0, 0, ADstW, ADstH, FDibDC, 0, 0, SRCCOPY)
      else
        StretchBlt(WinDC, 0, 0, ADstW, ADstH, FDibDC, 0, 0,
          AFrame.Width, AFrame.Height, SRCCOPY);
      Result := True;
    finally
      ReleaseDC(FWnd, WinDC);
    end;
  end;
end;

function THbGpuBackend.PresentPremulFrame(const AFrame: THbPremulBitmap;
  ADstW, ADstH: Integer; const AVisual: THbDerivedVisual; AWaitVSync: Boolean): Boolean;
begin
  HbMaskFpuExceptions;
  case FTier of
    btWin11DCompMica, btWin10DCompSolid, btWarp60Hz:
      Result := PresentViaSwapChain(AFrame, ADstW, ADstH, AVisual, AWaitVSync);
    btHwndFallback:
      Result := PresentViaHwndRT(AFrame, ADstW, ADstH, AVisual);
  else
    Result := PresentViaDib(AFrame, ADstW, ADstH);
  end;
end;

function THbGpuBackend.WaitForCommit: Boolean;
begin
  Result := True;
  if FDCompDevice <> nil then
    Result := Succeeded(FDCompDevice.WaitForCommitCompletion);
end;

procedure THbGpuBackend.TrimForTrayHide;
var
  DxgiDev3: IDXGIDevice3;
begin
  ReleaseUploadBitmap;
  if (FSwapChain1 <> nil) and (FTier in [btWin11DCompMica, btWin10DCompSolid, btWarp60Hz]) then
  begin
    ReleaseSwapChainTarget;
    if Succeeded(FSwapChain1.ResizeBuffers(0, 8, 8, DXGI_FORMAT_UNKNOWN, HB_SWAP_CHAIN_FLAGS)) then
    begin
      FAllocW := 8;
      FAllocH := 8;
    end;
  end;
  if (FDxgiDevice <> nil) and Succeeded(FDxgiDevice.QueryInterface(IDXGIDevice3, DxgiDev3)) and
     (DxgiDev3 <> nil) then
    DxgiDev3.Trim;
end;

function THbGpuBackend.RecoverIfNeeded(AWnd: HWND; AWidthPx, AHeightPx, ADpi: Integer;
  const AVisual: THbDerivedVisual): Boolean;
begin
  Result := InitializeForWindow(AWnd, AWidthPx, AHeightPx, ADpi, AVisual, FUseTopmostTarget);
end;

function THbGpuBackend.GetTier: THbBackendTier;
begin
  Result := FTier;
end;

function THbGpuBackend.GetIsMicaActive: Boolean;
begin
  Result := FIsMicaActive;
end;

function THbGpuBackend.GetTargetRefreshCapHz: Integer;
begin
  Result := FCapHz;
end;

function THbGpuBackend.GetWaitableObject: THandle;
begin
  Result := FWaitableObj;
end;

end.
