program WO022SplashShot;

{ WO-20261210-022 real-screen screenshot harness (throwaway tool, NOT shipped).
  Drives the real THbSplashForm on screen and PrintWindow-captures it:
    01 = ssLarge + live clock + open-main icon (bottom-right)
    02 = ssSmall + clock + open-main icon (top-left)
    03 = ssMedium multi-scroll queue 1/3 (bottom-right)
  Usage: WO022SplashShot <outDir> }
{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.UITypes,
  Winapi.Windows,
  Winapi.Messages,
  Vcl.Forms,
  Vcl.Graphics,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Splash,
  DeepBase.VCL.HB.ToastStack;

function PrintWindow(hwnd: HWND; hdcBlt: HDC; nFlags: UINT): BOOL; stdcall; external 'user32.dll';
const
  PW_RENDERFULLCONTENT = 2;

type
  TShotApp = class
  public
    OpenedMain: Boolean;
    procedure OnOpenMain(Sender: TObject);
  end;

procedure TShotApp.OnOpenMain(Sender: TObject);
begin
  OpenedMain := True;
end;

procedure Pump(const AMs: Integer); forward;

procedure ClickViaMessages(AForm: THbSplashForm; const ARect: TRect);
var
  P: TPoint;
begin
  P := Point((ARect.Left + ARect.Right) div 2, (ARect.Top + ARect.Bottom) div 2);
  SendMessage(AForm.Handle, WM_LBUTTONDOWN, MK_LBUTTON, MAKELPARAM(P.X, P.Y));
  SendMessage(AForm.Handle, WM_LBUTTONUP, 0, MAKELPARAM(P.X, P.Y));
  Pump(300);
end;

procedure Pump(const AMs: Integer);
var
  Tick: Cardinal;
begin
  Tick := GetTickCount;
  while GetTickCount - Tick < Cardinal(AMs) do
  begin
    Application.ProcessMessages;
    Sleep(15);
  end;
end;

procedure CaptureViaPrintWindow(AForm: TCustomForm; const AFileName: string);
var
  Bmp: TBitmap;
begin
  if (AForm = nil) or not AForm.HandleAllocated or (AForm.Width <= 0) then
    Exit;
  Bmp := TBitmap.Create;
  try
    Bmp.PixelFormat := pf32bit;
    Bmp.SetSize(AForm.Width, AForm.Height);
    if PrintWindow(AForm.Handle, Bmp.Canvas.Handle, PW_RENDERFULLCONTENT) then
    begin
      Bmp.SaveToFile(AFileName);
      Writeln('captured ', AFileName, ' ', AForm.Width, 'x', AForm.Height);
    end
    else
      Writeln('FAILED capture ', AFileName);
  finally
    Bmp.Free;
  end;
end;

function MakeOpts(const ATitle, AHighlight, ADesc: string;
  APreset: THbSplashSizePreset; ASeverity: THbSplashSeverity;
  AAnchor: THbSplashAnchor; AClock, AOpenMain, AMulti: Boolean): THbSplashOptions;
begin
  Result := THbSplashOptions.Create(ATitle, AHighlight, ADesc);
  Result.SizePreset := APreset;
  Result.Severity := ASeverity;
  Result.Anchor := AAnchor;
  Result.FollowActiveMonitor := True;
  Result.ShowLiveClock := AClock;
  Result.ShowProgress := True;
  Result.AutoCloseSec := 0;
  if AOpenMain then
    Result.OnOpenMainClick := nil; // icon renders when handler assigned by caller hook below
  Result.MultiScroll := AMulti;
end;

var
  OutDir: string;
  Splash: THbSplashForm;
  Opts: THbSplashOptions;
  Q1, Q2, Q3: THbSplashOptions;
  App1: TShotApp;

begin
  if ParamCount < 1 then
  begin
    Writeln('usage: WO022SplashShot <outDir>');
    Halt(2);
  end;
  OutDir := ParamStr(1);
  ForceDirectories(OutDir);
  Application.Initialize;
  THbTheme.Initialize;
  App1 := TShotApp.Create;
  Splash := THbSplashForm.CreateNew(nil);

  // 01: ssLarge + clock + open-main (handler assigned so the icon renders)
  Opts := MakeOpts('构建完成', 'Win64 14 包零警告', '全量 Unit 门禁已通过，等待主控审核。',
    ssLarge, ssSuccess, saBottomRight, True, True, False);
  Opts.OnOpenMainClick := App1.OnOpenMain;
  Splash.ShowSplash(Opts);
  Pump(1400);
  CaptureViaPrintWindow(Splash, IncludeTrailingPathDelimiter(OutDir) + '01_splash_large_clock_openmain.png');
  if not Splash.OpenMainRect.IsEmpty then
    ClickViaMessages(Splash, Splash.OpenMainRect);
  Splash.DismissSplash;
  Pump(300);

  // 02: ssSmall + clock + open-main (top-left corner of the nine-grid)
  Opts := MakeOpts('提醒', '短文本小尺寸', 'ssSmall 约 300 DIP，左上角定位验证。',
    ssSmall, ssInfo, saTopLeft, True, True, False);
  Opts.OnOpenMainClick := App1.OnOpenMain;
  Splash.ShowSplash(Opts);
  Pump(1400);
  CaptureViaPrintWindow(Splash, IncludeTrailingPathDelimiter(OutDir) + '02_splash_small_topleft.png');
  Splash.DismissSplash;
  Pump(300);

  // 03: ssMedium multi-scroll queue (3 items, counter 1/3, bottom-right)
  Q1 := MakeOpts('提醒 1', '第一条队列提醒', '队列滚动验证：当前 1/3，可上下切换。',
    ssMedium, ssInfo, saBottomRight, True, True, True);
  Q2 := MakeOpts('提醒 2', '第二条队列提醒', '切换后序号应变为 2/3。', ssMedium, ssWarn, saBottomRight, False, False, True);
  Q3 := MakeOpts('提醒 3', '第三条队列提醒', '确认当前条后应自动前进。', ssMedium, ssDanger, saBottomRight, False, False, True);
  Q1.OnOpenMainClick := App1.OnOpenMain;
  Opts := Q1;
  SetLength(Opts.QueueItems, 3);
  Opts.QueueItems[0] := Q1;
  Opts.QueueItems[1] := Q2;
  Opts.QueueItems[2] := Q3;
  Splash.ShowSplash(Opts);
  Pump(1400);
  CaptureViaPrintWindow(Splash, IncludeTrailingPathDelimiter(OutDir) + '03_splash_queue_1of3.png');

  Splash.DismissSplash;
  Pump(200);
  Splash.Free;
  Writeln('done openmain=', App1.OpenedMain);
  App1.Free;
end.
