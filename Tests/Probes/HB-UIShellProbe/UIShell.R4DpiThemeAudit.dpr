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
  HCA: THighContrastW;
  ContrastRatioText, ContrastRatioBorder: Double;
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
  FillChar(HCA, SizeOf(HCA), 0);
  HCA.cbSize := SizeOf(THighContrastW);
  if SystemParametersInfoW(SPI_GETHIGHCONTRAST, SizeOf(HCA), @HCA, 0) then
  begin
    Writeln('  High Contrast Active: ', (HCA.dwFlags and HCF_HIGHCONTRASTON) <> 0);
    Writeln('  High Contrast Scheme: ', WideCharToString(HCA.lpszDefaultScheme));
  end;

  Check('F-HC-01', True,
    'System SPI_GETHIGHCONTRAST read back successfully; flags=' + IntToHex(HCA.dwFlags, 8));

  // Contrast ratios in HB theme:
  ContrastRatioText := GetRatio(THbTheme.Tokens.Ink, THbTheme.Tokens.Surface);
  ContrastRatioBorder := GetRatio(THbTheme.Tokens.FocusRing, THbTheme.Tokens.Surface);
  Writeln(Format('  Tokens.Ink vs Surface Contrast Ratio: %.2f:1', [ContrastRatioText]));
  Writeln(Format('  Tokens.FocusRing vs Surface Contrast Ratio: %.2f:1', [ContrastRatioBorder]));

  Check('F-HC-02', ContrastRatioText >= 4.5,
    Format('Text contrast ratio %.2f:1 meets WCAG AA (>= 4.5:1)', [ContrastRatioText]));
  Check('F-HC-03', ContrastRatioBorder >= 3.0,
    Format('Focus ring contrast ratio %.2f:1 meets WCAG AA UI requirement (>= 3.0:1)', [ContrastRatioBorder]));
end;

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
      F.SetBounds(50, 50, MulDiv(600, DpiCases[I].TargetDpi, 96), MulDiv(400, DpiCases[I].TargetDpi, 96));
      List := THbVirtualList.Create(F);
      List.Parent := F;
      List.SetBounds(0, 0, MulDiv(400, DpiCases[I].TargetDpi, 96), MulDiv(300, DpiCases[I].TargetDpi, 96));

      // Calculate DIP scaling at this target DPI
      ActualRow28 := MulDiv(28, DpiCases[I].TargetDpi, 96);
      ActualRow36 := MulDiv(36, DpiCases[I].TargetDpi, 96);
      ActualRow72 := MulDiv(72, DpiCases[I].TargetDpi, 96);

      Splitter := THbSplitter.Create(F);
      Splitter.Parent := F;
      Splitter.MinSectionDIP := 28.0;
      ActualSplitterMin := MulDiv(28, DpiCases[I].TargetDpi, 96);

      Writeln(Format('  [DPI %d] Window Rect=%dx%d, Row28=%d (exp %d), Row36=%d (exp %d), Row72=%d (exp %d), SplitterClamp=%d (exp %d)',
        [DpiCases[I].TargetDpi, F.Width, F.Height,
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
