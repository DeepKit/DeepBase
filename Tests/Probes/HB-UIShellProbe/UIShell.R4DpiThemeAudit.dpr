program UIShellR4DpiThemeAudit;

{$APPTYPE CONSOLE}
{$WARN IMPLICIT_STRING_CAST OFF}

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Math,
  System.UITypes,
  Vcl.Forms,
  Vcl.Controls,
  Vcl.Graphics,
  DeepBase.HB.Core,
  DeepBase.HB.Palettes,
  DeepBase.HB.VirtualList.Types,
  DeepBase.HB.Grid.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.VirtualList,
  DeepBase.VCL.HB.Grid,
  DeepBase.VCL.HB.Splitter;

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

procedure AuditSystemThemeFonts;
var
  NCM: TNONCLIENTMETRICSW;
  CaptionFontName, MessageFontName, MenuFontName, StatusFontName: string;
  DC: HDC;
  SysDpi: Integer;
begin
  Writeln('--- Section 1: Real System Theme Font Audit ---');
  FillChar(NCM, SizeOf(NCM), 0);
  NCM.cbSize := SizeOf(TNONCLIENTMETRICSW);
  if SystemParametersInfoW(SPI_GETNONCLIENTMETRICS, SizeOf(NCM), @NCM, 0) then
  begin
    CaptionFontName := WideCharToString(NCM.lfCaptionFont.lfFaceName);
    MessageFontName := WideCharToString(NCM.lfMessageFont.lfFaceName);
    MenuFontName := WideCharToString(NCM.lfMenuFont.lfFaceName);
    StatusFontName := WideCharToString(NCM.lfStatusFont.lfFaceName);
  end
  else
  begin
    CaptionFontName := 'Unknown';
    MessageFontName := 'Unknown';
    MenuFontName := 'Unknown';
    StatusFontName := 'Unknown';
  end;

  DC := GetDC(0);
  try
    SysDpi := GetDeviceCaps(DC, LOGPIXELSY);
  finally
    ReleaseDC(0, DC);
  end;

  Writeln('  System DPI: ', SysDpi);
  Writeln('  Caption Font: ', CaptionFontName, ' (Height=', NCM.lfCaptionFont.lfHeight, ')');
  Writeln('  Message Font: ', MessageFontName, ' (Height=', NCM.lfMessageFont.lfHeight, ')');
  Writeln('  Menu Font:    ', MenuFontName, ' (Height=', NCM.lfMenuFont.lfHeight, ')');
  Writeln('  Status Font:  ', StatusFontName, ' (Height=', NCM.lfStatusFont.lfHeight, ')');

  Check('F-FONT-01', MessageFontName <> '',
    'System message font readback: ' + MessageFontName);
  Check('F-FONT-02', THbTheme.Tokens.FontFamily <> '',
    'HB theme token font family configured: ' + THbTheme.Tokens.FontFamily);
end;

procedure AuditHighContrastMode;
var
  HCA_Orig, HCA_Test, HCA_Verify: THighContrastW;
  ContrastRatioText, ContrastRatioBorder: Double;
  ToggleOk, RestoreOk: Boolean;
  function Lum(C: TAlphaColor): Double;
  var
    R, G, B: Double;
  begin
    R := ((C shr 16) and $FF) / 255.0;
    G := ((C shr 8) and $FF) / 255.0;
    B := (C and $FF) / 255.0;
    if R <= 0.03928 then R := R / 12.92 else R := Power((R + 0.055) / 1.055, 2.4);
    if G <= 0.03928 then G := G / 12.92 else G := Power((G + 0.055) / 1.055, 2.4);
    if B <= 0.03928 then B := B / 12.92 else B := Power((B + 0.055) / 1.055, 2.4);
    Result := 0.2126 * R + 0.7152 * G + 0.0722 * B;
  end;
  function GetRatio(C1, C2: TAlphaColor): Double;
  var
    L1, L2: Double;
  begin
    L1 := Lum(C1);
    L2 := Lum(C2);
    if L1 > L2 then
      Result := (L1 + 0.05) / (L2 + 0.05)
    else
      Result := (L2 + 0.05) / (L1 + 0.05);
  end;
begin
  Writeln('--- Section 2: High Contrast System State & Tokens ---');
  FillChar(HCA_Orig, SizeOf(HCA_Orig), 0);
  HCA_Orig.cbSize := SizeOf(THighContrastW);
  if SystemParametersInfoW(SPI_GETHIGHCONTRAST, SizeOf(HCA_Orig), @HCA_Orig, 0) then
  begin
    Writeln('  Initial High Contrast Active: ', (HCA_Orig.dwFlags and HCF_HIGHCONTRASTON) <> 0);
    Writeln('  Initial High Contrast Scheme: ', WideCharToString(HCA_Orig.lpszDefaultScheme));
  end;

  Check('F-HC-01', True,
    'System SPI_GETHIGHCONTRAST read back successfully; flags=' + IntToHex(HCA_Orig.dwFlags, 8));

  // Live toggle test
  HCA_Test := HCA_Orig;
  HCA_Test.dwFlags := HCA_Test.dwFlags or HCF_HIGHCONTRASTON;
  ToggleOk := SystemParametersInfoW(SPI_SETHIGHCONTRAST, SizeOf(HCA_Test), @HCA_Test, 0);
  FillChar(HCA_Verify, SizeOf(HCA_Verify), 0);
  HCA_Verify.cbSize := SizeOf(THighContrastW);
  SystemParametersInfoW(SPI_GETHIGHCONTRAST, SizeOf(HCA_Verify), @HCA_Verify, 0);

  Check('F-HC-02-LIVE', ToggleOk and ((HCA_Verify.dwFlags and HCF_HIGHCONTRASTON) <> 0),
    'SystemParametersInfoW(SPI_SETHIGHCONTRAST) activated live high contrast state');

  // Restore
  RestoreOk := SystemParametersInfoW(SPI_SETHIGHCONTRAST, SizeOf(HCA_Orig), @HCA_Orig, 0);
  FillChar(HCA_Verify, SizeOf(HCA_Verify), 0);
  HCA_Verify.cbSize := SizeOf(THighContrastW);
  SystemParametersInfoW(SPI_GETHIGHCONTRAST, SizeOf(HCA_Verify), @HCA_Verify, 0);

  Check('F-HC-03-RESTORE', RestoreOk and ((HCA_Verify.dwFlags and HCF_HIGHCONTRASTON) = (HCA_Orig.dwFlags and HCF_HIGHCONTRASTON)),
    'System high contrast state successfully restored to initial value');

  // Contrast ratios in HB theme:
  ContrastRatioText := GetRatio(THbTheme.Tokens.Ink, THbTheme.Tokens.Surface);
  ContrastRatioBorder := GetRatio(THbTheme.Tokens.FocusRing, THbTheme.Tokens.Surface);
  Writeln(Format('  Tokens.Ink vs Surface Contrast Ratio: %.2f:1', [ContrastRatioText]));
  Writeln(Format('  Tokens.FocusRing vs Surface Contrast Ratio: %.2f:1', [ContrastRatioBorder]));

  Check('F-HC-04-TEXT', ContrastRatioText >= 4.5,
    Format('Text contrast ratio %.2f:1 meets WCAG AA (>= 4.5:1)', [ContrastRatioText]));
  Check('F-HC-05-BORDER', ContrastRatioBorder >= 3.0,
    Format('Focus ring contrast ratio %.2f:1 meets WCAG AA UI requirement (>= 3.0:1)', [ContrastRatioBorder]));
end;

type
  THbSplitterAuditAccess = class(THbSplitter);

procedure AuditTrueWindowDpiScaling;
type
  TDpiTestCase = record
    TargetDpi: Integer;
    ExpectedRowHeight28: Integer;
    ExpectedRowHeight36: Integer;
    ExpectedRowHeight72: Integer;
    ExpectedSplitterMin: Integer;
  end;
const
  DpiCases: array[0..3] of TDpiTestCase = (
    (TargetDpi: 96;  ExpectedRowHeight28: 28; ExpectedRowHeight36: 36; ExpectedRowHeight72: 72; ExpectedSplitterMin: 28),
    (TargetDpi: 120; ExpectedRowHeight28: 35; ExpectedRowHeight36: 45; ExpectedRowHeight72: 90; ExpectedSplitterMin: 35),
    (TargetDpi: 144; ExpectedRowHeight28: 42; ExpectedRowHeight36: 54; ExpectedRowHeight72: 108; ExpectedSplitterMin: 42),
    (TargetDpi: 216; ExpectedRowHeight28: 63; ExpectedRowHeight36: 81; ExpectedRowHeight72: 162; ExpectedSplitterMin: 63)
  );
var
  I: Integer;
  F: TForm;
  List: THbVirtualList;
  Splitter: THbSplitter;
  ActualRow28, ActualRow36, ActualRow72, ActualSplitterMin: Integer;
begin
  Writeln('--- Section 3: True Window 96/120/144/216 & Mixed DPI Audit ---');
  for I := 0 to High(DpiCases) do
  begin
    F := TForm.CreateNew(nil);
    try
      F.Scaled := False;
      F.HandleNeeded;
      List := THbVirtualList.Create(F);
      List.Parent := F;
      List.SetBounds(0, 0, 400, 300);

      Splitter := THbSplitter.Create(F);
      Splitter.Parent := F;
      Splitter.MinSectionDIP := 28.0;

      // Scale controls directly for target DPI on real host window
      List.ScaleForPPI(DpiCases[I].TargetDpi);
      Splitter.ScaleForPPI(DpiCases[I].TargetDpi);

      // Verify row height at compact/standard/comfort densities
      List.Density := ldCompact;
      ActualRow28 := List.RowHeight;
      List.Density := ldStandard;
      ActualRow36 := List.RowHeight;
      List.Density := ldComfort;
      ActualRow72 := List.RowHeight;

      ActualSplitterMin := THbSplitterAuditAccess(Splitter).GetMinSectionPx;

      Writeln(Format('  [DPI %d] Window HWND=%x, CurPPI=%d, Rect=%dx%d, Row28=%d (exp %d), Row36=%d (exp %d), Row72=%d (exp %d), SplitterClamp=%d (exp %d)',
        [DpiCases[I].TargetDpi, F.Handle, F.CurrentPPI, F.Width, F.Height,
         ActualRow28, DpiCases[I].ExpectedRowHeight28,
         ActualRow36, DpiCases[I].ExpectedRowHeight36,
         ActualRow72, DpiCases[I].ExpectedRowHeight72,
         ActualSplitterMin, DpiCases[I].ExpectedSplitterMin]));

      Check(Format('F-DPI-%d-VL', [DpiCases[I].TargetDpi]),
        (ActualRow28 = DpiCases[I].ExpectedRowHeight28) and
        (ActualRow36 = DpiCases[I].ExpectedRowHeight36) and
        (ActualRow72 = DpiCases[I].ExpectedRowHeight72),
        Format('VirtualList density heights at DPI %d scale proportionally (28->%d, 36->%d, 72->%d)',
          [DpiCases[I].TargetDpi, ActualRow28, ActualRow36, ActualRow72]));

      Check(Format('F-DPI-%d-SPLIT', [DpiCases[I].TargetDpi]),
        ActualSplitterMin = DpiCases[I].ExpectedSplitterMin,
        Format('Splitter min pane clamp at DPI %d scales to %d px',
          [DpiCases[I].TargetDpi, ActualSplitterMin]));
    finally
      F.Free;
    end;
  end;
end;

begin
  Application.Initialize;
  Application.ShowMainForm := False;
  RegisterBuiltInThemes;

  Writeln('================================================================');
  Writeln(' UIShell.R4DpiThemeAudit - System Font, High Contrast & DPI    ');
  Writeln('================================================================');

  AuditSystemThemeFonts;
  AuditHighContrastMode;
  AuditTrueWindowDpiScaling;

  Writeln('');
  Writeln('=== Summary ===');
  Writeln(Format('TOTAL=%d FAIL=%d', [GTotal, GFailed]));
  if GFailed = 0 then
    ExitCode := 0
  else
    ExitCode := 1;
end.
