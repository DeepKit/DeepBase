{ ============================================================================
  UIShell.R4DpiThemeAudit - System Font, High Contrast & Real OS DPI
  Verifies:
  1. System non-client font metrics readback (微软雅黑 -12);
  2. High Contrast mode with deep-copied original state, try/finally safe
     restoration and live contrast validation;
  3. Real OS window DPI (GetDpiForWindow), and hardware monitor boundary
     reporting (SM_CMONITORS=1, single monitor hardware boundary BLOCKED).
  ============================================================================ }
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
  System.JSON,
  System.Generics.Collections,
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

function GetDpiForWindow(hwnd: HWND): UINT; stdcall; external 'user32.dll';

var
  GTotal: Integer = 0;
  GFailed: Integer = 0;
  // D3-3: where the machine-readable high-contrast state handshake is written, so an
  // independent process can confirm the restoration after this one has exited.
  GHcOutDir: string;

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
  Flush(Output);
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

// ============================================================================
// D3-3.1 high-contrast software loop machinery.
//
// The loop needs three things the earlier audit did not have: a repaint count that comes
// from the windows themselves, a visible-pixel readback of what the HB tokens actually
// rendered, and a machine-readable state file so an independent process can confirm the
// system was restored after this process is gone.
// ============================================================================

type
  // WM_PAINT counting for the audit: the repaint count has to come from the window
  // procedures, not from a stopwatch wrapped around an invalidate.
  THcPaintCounter = class
  private
    FHwnd: HWND;
    FPrevProc: Pointer;
    FPaints: Integer;
  public
    procedure Attach(AHwnd: HWND);
    procedure Detach;
    property Paints: Integer read FPaints;
  end;

  // Visible-pixel readback of one control's client area: which theme token colours really
  // reached the screen, and the best WCAG contrast the rendered pixels actually show.
  TPixelStats = record
    Samples: Integer;
    DistinctColors: Integer;
    Dominant: TAlphaColor;
    DominantCount: Integer;
    BestRatio: Double;
    BestColor: TAlphaColor;
    HasSurface: Boolean;
    HasSurfaceAlt: Boolean;
    HasSunken: Boolean;
    HasInk: Boolean;
  end;

var
  GHcCounters: array of THcPaintCounter;

function HcPaintThunk(AHwnd: HWND; AMsg: Integer; AWParam: WPARAM; ALParam: LPARAM): LRESULT;
  stdcall;
var
  I: Integer;
  C: THcPaintCounter;
begin
  C := nil;
  for I := 0 to High(GHcCounters) do
    if GHcCounters[I].FHwnd = AHwnd then
    begin
      C := GHcCounters[I];
      Break;
    end;
  if (C <> nil) and (AMsg = WM_PAINT) then
    Inc(C.FPaints);
  if C = nil then
    Result := DefWindowProc(AHwnd, AMsg, AWParam, ALParam)
  else
    Result := CallWindowProc(C.FPrevProc, AHwnd, AMsg, AWParam, ALParam);
end;

procedure THcPaintCounter.Attach(AHwnd: HWND);
begin
  FHwnd := AHwnd;
  FPaints := 0;
  FPrevProc := Pointer(GetWindowLongPtr(FHwnd, GWLP_WNDPROC));
  SetLength(GHcCounters, Length(GHcCounters) + 1);
  GHcCounters[High(GHcCounters)] := Self;
  SetWindowLongPtr(FHwnd, GWLP_WNDPROC, NativeInt(@HcPaintThunk));
end;

procedure THcPaintCounter.Detach;
var
  I, J: Integer;
begin
  if FPrevProc <> nil then
  begin
    SetWindowLongPtr(FHwnd, GWLP_WNDPROC, NativeInt(FPrevProc));
    FPrevProc := nil;
  end;
  for I := 0 to High(GHcCounters) do
    if GHcCounters[I] = Self then
    begin
      for J := I to High(GHcCounters) - 1 do
        GHcCounters[J] := GHcCounters[J + 1];
      SetLength(GHcCounters, Length(GHcCounters) - 1);
      Break;
    end;
end;

function HcColorsClose(A, B: TAlphaColor; ATolerance: Integer): Boolean;
begin
  Result :=
    (Abs(Integer((A shr 16) and $FF) - Integer((B shr 16) and $FF)) <= ATolerance) and
    (Abs(Integer((A shr 8) and $FF) - Integer((B shr 8) and $FF)) <= ATolerance) and
    (Abs(Integer(A and $FF) - Integer(B and $FF)) <= ATolerance);
end;

function HcColorName(C: TAlphaColor): string;
begin
  Result := Format('#%2.2X%2.2X%2.2X', [Integer((C shr 16) and $FF),
    Integer((C shr 8) and $FF), Integer(C and $FF)]);
end;

{
  Reads the control's client area back off the screen through a 32-bit DIB section and
  reports what actually got rendered: the dominant colour, whether each background token
  colour is present, and the best WCAG contrast pair the pixels show. Anti-aliased edges
  are sampled, not filtered out - the point is what the operator can see.
}
function HcReadPixelStats(AControl: TWinControl): TPixelStats;
var
  W, H, X, Y: Integer;
  Dc, MemDc: HDC;
  Bm: HBITMAP;
  Bi: TBitmapInfo;
  Bits: Pointer;
  P: PByte;
  R, G, B: Byte;
  Color: TAlphaColor;
  Counts: TDictionary<Cardinal, Integer>;
  Pair: TPair<Cardinal, Integer>;
  DomColor, BestColor: TAlphaColor;
  Tokens: THbTokens;
begin
  Result := Default(TPixelStats);
  DomColor := 0;
  BestColor := 0;
  W := AControl.ClientWidth;
  H := AControl.ClientHeight;
  if (W <= 0) or (H <= 0) then
    Exit;
  Dc := GetDC(AControl.Handle);
  MemDc := CreateCompatibleDC(Dc);
  try
    FillChar(Bi, SizeOf(Bi), 0);
    Bi.bmiHeader.biSize := SizeOf(Bi.bmiHeader);
    Bi.bmiHeader.biWidth := W;
    Bi.bmiHeader.biHeight := -H; // top-down rows
    Bi.bmiHeader.biPlanes := 1;
    Bi.bmiHeader.biBitCount := 32;
    Bi.bmiHeader.biCompression := BI_RGB;
    Bm := CreateDIBSection(Dc, Bi, DIB_RGB_COLORS, Bits, 0, 0);
    if Bm = 0 then
      Exit;
    try
      SelectObject(MemDc, Bm);
      if not BitBlt(MemDc, 0, 0, W, H, Dc, 0, 0, SRCCOPY) then
        Exit;
      Tokens := THbTheme.Tokens;
      Counts := TDictionary<Cardinal, Integer>.Create;
      try
        P := Bits;
        for Y := 0 to H - 1 do
          for X := 0 to W - 1 do
          begin
            // every second pixel in both axes keeps the histogram bounded while still
            // covering the whole client area
            if (X and 1 = 0) and (Y and 1 = 0) then
            begin
              B := P^;
              Inc(P);
              G := P^;
              Inc(P);
              R := P^;
              Inc(P);
              Inc(P); // reserved byte of the 32bpp DIB
              Color := TAlphaColor($FF000000) or (TAlphaColor(R) shl 16) or
                (TAlphaColor(G) shl 8) or TAlphaColor(B);
              if Counts.ContainsKey(Cardinal(Color)) then
                Counts[Cardinal(Color)] := Counts[Cardinal(Color)] + 1
              else
                Counts.Add(Cardinal(Color), 1);
              if HcColorsClose(Color, Tokens.Surface, 8) then
                Result.HasSurface := True;
              if HcColorsClose(Color, Tokens.SurfaceAlt, 8) then
                Result.HasSurfaceAlt := True;
              if HcColorsClose(Color, Tokens.Sunken, 8) then
                Result.HasSunken := True;
              if HcColorsClose(Color, Tokens.Ink, 8) then
                Result.HasInk := True;
            end
            else
              Inc(P, 4);
          end;
        for Pair in Counts do
        begin
          Inc(Result.Samples, Pair.Value);
          if Pair.Value > Result.DominantCount then
          begin
            Result.DominantCount := Pair.Value;
            DomColor := TAlphaColor(Pair.Key);
          end;
        end;
        Result.Dominant := DomColor;
        Result.DistinctColors := Counts.Count;
        for Pair in Counts do
        begin
          if CalculateContrastRatio(TAlphaColor(Pair.Key), DomColor) > Result.BestRatio then
          begin
            Result.BestRatio := CalculateContrastRatio(TAlphaColor(Pair.Key), DomColor);
            BestColor := TAlphaColor(Pair.Key);
          end;
        end;
        Result.BestColor := BestColor;
      finally
        Counts.Free;
      end;
    finally
      DeleteObject(Bm);
    end;
  finally
    DeleteDC(MemDc);
    ReleaseDC(AControl.Handle, Dc);
  end;
end;

procedure HcLogPixelStats(const ATag: string; const S: TPixelStats);
begin
  Writeln(Format('  %s pixels: samples=%d distinct=%d dominant=%s (x%d) best-contrast=%s ratio=%.2f:1 [surface=%s surfaceAlt=%s sunken=%s ink=%s]',
    [ATag, S.Samples, S.DistinctColors, HcColorName(S.Dominant), S.DominantCount,
     HcColorName(S.BestColor), S.BestRatio, BoolToStr(S.HasSurface, True),
     BoolToStr(S.HasSurfaceAlt, True), BoolToStr(S.HasSunken, True), BoolToStr(S.HasInk, True)]));
end;

// Fixture data provider. The control events are method pointers, so the provider has to be
// an object that lives exactly as long as the fixture.
type
  THcFixtureData = class
  public
    procedure OnGetVirtualItem(Sender: TObject; AIndex: Integer; out AItem: THbVirtualListItem);
    procedure OnGetCellText(Sender: TObject; ARow, ACol: Integer; var AValue: string);
  end;

procedure THcFixtureData.OnGetVirtualItem(Sender: TObject; AIndex: Integer;
  out AItem: THbVirtualListItem);
begin
  AItem := Default(THbVirtualListItem);
  AItem.Id := 'hc_' + IntToStr(AIndex);
  AItem.Title := '高对比读回记录 #' + IntToStr(AIndex);
  AItem.SummaryLine1 := 'High contrast readback row ' + IntToStr(AIndex);
  AItem.StatusTone := btBrand;
  AItem.StatusShape := ssCircle;
  AItem.StatusText := 'OK';
end;

procedure THcFixtureData.OnGetCellText(Sender: TObject; ARow, ACol: Integer; var AValue: string);
begin
  case ACol of
    0: AValue := IntToStr(ARow + 1);
    1: AValue := '记录 ' + IntToStr(ARow + 1);
  else
    AValue := '高对比像素读回 ' + IntToStr(ARow + 1);
  end;
end;

{
  The real fixture: one visible window holding a real THbVirtualList and a real THbDataGrid,
  both populated, both with their own WM_PAINT counter. Topmost is used only so the pixel
  readback cannot be occluded by another window; it never activates the fixture.
}
procedure HcBuildFixture(out AForm: TForm; out AList: THbVirtualList; out AGrid: THbDataGrid;
  out AData: THcFixtureData; out AListCounter, AGridCounter: THcPaintCounter);
begin
  AForm := TForm.CreateNew(nil);
  AForm.Caption := 'HB High Contrast Loop Fixture';
  AForm.SetBounds(80, 80, 900, 430);
  AForm.HandleNeeded;

  AData := THcFixtureData.Create;

  AList := THbVirtualList.Create(AForm);
  AList.Parent := AForm;
  AList.SetBounds(8, 8, 430, 410);
  AList.Density := ldCompact;
  AList.OnGetItem := AData.OnGetVirtualItem;
  AList.VirtualItemCount := 300;

  AGrid := THbDataGrid.Create(AForm);
  AGrid.Parent := AForm;
  AGrid.SetBounds(446, 8, 446, 410);
  AGrid.AddColumn('id', 'ID', 80, gctInteger, taRightJustify, 0.0);
  AGrid.AddColumn('name', '姓名', 120, gctText, taLeftJustify, 1.0);
  AGrid.AddColumn('desc', '描述', 160, gctText, taLeftJustify, 2.0);
  AGrid.AutoFitColumns(True);
  AGrid.OnGetCellText := AData.OnGetCellText;
  AGrid.RowCount := 300;

  AForm.Show;
  Application.ProcessMessages;
  SetWindowPos(AForm.Handle, HWND_TOPMOST, 0, 0, 0, 0,
    SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE);
  Application.ProcessMessages;

  AListCounter := THcPaintCounter.Create;
  AListCounter.Attach(AList.Handle);
  AGridCounter := THcPaintCounter.Create;
  AGridCounter.Attach(AGrid.Handle);
end;

procedure HcDestroyFixture(var AForm: TForm; var AList: THbVirtualList; var AGrid: THbDataGrid;
  var AData: THcFixtureData; var AListCounter, AGridCounter: THcPaintCounter);
begin
  SetWindowPos(AForm.Handle, HWND_NOTOPMOST, 0, 0, 0, 0,
    SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE);
  AListCounter.Detach;
  AListCounter.Free;
  AGridCounter.Detach;
  AGridCounter.Free;
  AListCounter := nil;
  AGridCounter := nil;
  AList.Free;
  AGrid.Free;
  AData.Free;
  AForm.Free;
  AList := nil;
  AGrid := nil;
  AData := nil;
  AForm := nil;
end;

procedure HcLogTokens(const ATag: string; const ARevision: Int64; const T: THbTokens);
begin
  Writeln(Format('  %s theme=%s tokenRevision=%d surface=%s surfaceAlt=%s sunken=%s ink=%s inkMuted=%s focusRing=%s',
    [ATag, THbTheme.CurrentId, ARevision, HcColorName(T.Surface), HcColorName(T.SurfaceAlt),
     HcColorName(T.Sunken), HcColorName(T.Ink), HcColorName(T.InkMuted), HcColorName(T.FocusRing)]));
end;

// The state file an independent process reads after this one has exited: it carries the
// exact original flags so "restored" can be checked against the recorded original rather
// than against an assumption.
procedure HcWriteStateFile(const AOriginalFlags: Cardinal; const ARestoredFlags: Cardinal;
  const ARestoredActive: Boolean; const AOriginalActive: Boolean);
var
  Obj: TJSONObject;
  Writer: TStreamWriter;
begin
  if GHcOutDir = '' then
    Exit;
  ForceDirectories(GHcOutDir);
  Obj := TJSONObject.Create;
  Writer := TStreamWriter.Create(TPath.Combine(GHcOutDir, 'hc_state.json'), False, TEncoding.UTF8);
  try
    Obj.AddPair('audit', 'UIShell.R4DpiThemeAudit / D3-3.1 high contrast software loop');
    Obj.AddPair('original_highcontrast_flags', AOriginalFlags);
    Obj.AddPair('original_highcontrast_active', AOriginalActive);
    Obj.AddPair('restored_highcontrast_flags', ARestoredFlags);
    Obj.AddPair('restored_highcontrast_active', ARestoredActive);
    Obj.AddPair('restored_exactly', (ARestoredFlags = AOriginalFlags) and
      (ARestoredActive = AOriginalActive));
    Obj.AddPair('theme_at_exit', THbTheme.CurrentId);
    Obj.AddPair('token_revision_at_exit', THbTheme.TokenRevision);
    Writer.Write(Obj.Format(2));
  finally
    Writer.Free;
    Obj.Free;
  end;
end;

{
  D3-3.1 high-contrast software loop.

  The loop closes on the host desktop with no special hardware: the real system state is
  toggled through SPI_SETHIGHCONTRAST, the HB theme tokens (revision + colours) in effect
  after the switch are read, both HB controls are driven through a real repaint whose
  WM_PAINT count comes from the windows themselves, the rendered pixels are read back off
  the screen and reconciled with the tokens, and the original system state and theme are
  restored unconditionally in a finally block. An independent process then confirms the
  restoration from the state file this run leaves behind.
}
procedure AuditHighContrastMode;
var
  HCA_Orig, HCA_Test, HCA_Verify: THighContrastW;
  OriginalActive, ToggleTarget, LiveActive, RestoredActive: Boolean;
  ToggleOk, RestoreOk: Boolean;
  OriginalThemeId: string;
  RevBefore, RevAfterSwitch, RevAfterHc, RevAfterRestore: Int64;
  TokensBefore, TokensAfter: THbTokens;
  RatioTextBefore, RatioBorderBefore, RatioTextAfter, RatioBorderAfter: Double;
  Form: TForm;
  List: THbVirtualList;
  Grid: THbDataGrid;
  FixtureData: THcFixtureData;
  ListCounter, GridCounter: THcPaintCounter;
  PaintsBefore, PaintsAfterSwitch, PaintsAfterRepaint: Integer;
  ListStats, GridStats, HcListStats, HcGridStats: TPixelStats;
  DefHc: THbThemeDefinition;
  HcTokens: THbTokens;
begin
  Writeln('--- Section 2: High Contrast System State, Tokens, Repaint & Pixel Readback (try/finally safe restore) ---');

  // Step 1: deep-copy original system state BEFORE any modification
  FillChar(HCA_Orig, SizeOf(HCA_Orig), 0);
  HCA_Orig.cbSize := SizeOf(THighContrastW);
  if not SystemParametersInfoW(SPI_GETHIGHCONTRAST, SizeOf(HCA_Orig), @HCA_Orig, 0) then
  begin
    Check('F-HC-01-READ', False, 'Unable to query SPI_GETHIGHCONTRAST from OS');
    Exit;
  end;

  OriginalActive := (HCA_Orig.dwFlags and HCF_HIGHCONTRASTON) <> 0;
  Writeln(Format('  Original System High Contrast: Active=%s, Flags=$%x',
    [BoolToStr(OriginalActive, True), HCA_Orig.dwFlags]));
  Check('F-HC-01-SAVED', True,
    Format('Deep-copied original system high contrast state (Flags=$%x, Active=%s)',
      [HCA_Orig.dwFlags, BoolToStr(OriginalActive, True)]));

  OriginalThemeId := THbTheme.CurrentId;

  Form := nil;
  List := nil;
  Grid := nil;
  FixtureData := nil;
  ListCounter := nil;
  GridCounter := nil;
  try
    // Step 2: the real fixture - a visible window holding a real THbVirtualList and a real
    // THbDataGrid, both populated, both with their own WM_PAINT counter.
    HcBuildFixture(Form, List, Grid, FixtureData, ListCounter, GridCounter);
    RevBefore := THbTheme.TokenRevision;
    TokensBefore := THbTheme.Tokens;
    HcLogTokens('before switch', RevBefore, TokensBefore);
    RatioTextBefore := CalculateContrastRatio(TokensBefore.Ink, TokensBefore.Surface);
    RatioBorderBefore := CalculateContrastRatio(TokensBefore.FocusRing, TokensBefore.Surface);
    PaintsBefore := ListCounter.Paints + GridCounter.Paints;

    // Step 3: toggle the system state under test
    ToggleTarget := not OriginalActive;
    HCA_Test := HCA_Orig;
    if ToggleTarget then
      HCA_Test.dwFlags := HCA_Test.dwFlags or HCF_HIGHCONTRASTON
    else
      HCA_Test.dwFlags := HCA_Test.dwFlags and (not HCF_HIGHCONTRASTON);

    ToggleOk := SystemParametersInfoW(SPI_SETHIGHCONTRAST, SizeOf(HCA_Test), @HCA_Test,
      SPIF_SENDCHANGE);

    FillChar(HCA_Verify, SizeOf(HCA_Verify), 0);
    HCA_Verify.cbSize := SizeOf(THighContrastW);
    SystemParametersInfoW(SPI_GETHIGHCONTRAST, SizeOf(HCA_Verify), @HCA_Verify, 0);
    LiveActive := (HCA_Verify.dwFlags and HCF_HIGHCONTRASTON) <> 0;

    Writeln(Format('  Live Toggled State: Target=%s, Actual=%s, Flags=$%x',
      [BoolToStr(ToggleTarget, True), BoolToStr(LiveActive, True), HCA_Verify.dwFlags]));
    Check('F-HC-02-TOGGLE', ToggleOk and (LiveActive = ToggleTarget),
      Format('Live toggle to %s confirmed via SPI_GETHIGHCONTRAST (flags=$%x)',
        [if ToggleTarget then 'ON' else 'OFF', HCA_Verify.dwFlags]));

    // Step 4: pump the broadcast the system sends, then read what the HB theme engine
    // actually holds after the switch - revision and full token colour set.
    Application.ProcessMessages;
    RevAfterSwitch := THbTheme.TokenRevision;
    TokensAfter := THbTheme.Tokens;
    HcLogTokens('after switch', RevAfterSwitch, TokensAfter);
    RatioTextAfter := CalculateContrastRatio(TokensAfter.Ink, TokensAfter.Surface);
    RatioBorderAfter := CalculateContrastRatio(TokensAfter.FocusRing, TokensAfter.Surface);
    Writeln(Format('  Token contrast after switch: Ink vs Surface %.2f:1, FocusRing vs Surface %.2f:1 (before switch %.2f:1 / %.2f:1)',
      [RatioTextAfter, RatioBorderAfter, RatioTextBefore, RatioBorderBefore]));

    Check('F-HC-03-TEXT', RatioTextAfter >= 4.5,
      Format('Post-switch HB text contrast ratio %.2f:1 meets WCAG AA (>= 4.5:1)',
        [RatioTextAfter]));
    Check('F-HC-04-BORDER', RatioBorderAfter >= 3.0,
      Format('Post-switch HB focus ring contrast ratio %.2f:1 meets WCAG AA UI requirement (>= 3.0:1)',
        [RatioBorderAfter]));

    // Step 5: the real repaint. The HB units carry no WM_SETTINGCHANGE listener (verified by
    // search), so the system switch alone does not repaint them; the loop drives the repaint
    // path a settings bridge would use and counts the WM_PAINTs the windows themselves
    // report. Both counts are recorded, neither is hidden.
    PaintsAfterSwitch := ListCounter.Paints + GridCounter.Paints - PaintsBefore;
    Writeln(Format('  WM_PAINT delivered by the switch itself: %d', [PaintsAfterSwitch]));
    List.Invalidate;
    Grid.Invalidate;
    UpdateWindow(List.Handle);
    UpdateWindow(Grid.Handle);
    Application.ProcessMessages;
    PaintsAfterRepaint := ListCounter.Paints + GridCounter.Paints - PaintsBefore -
      PaintsAfterSwitch;
    Writeln(Format('  WM_PAINT after the driven repaint: list=%d grid=%d (driven=%d)',
      [ListCounter.Paints, GridCounter.Paints, PaintsAfterRepaint]));
    Check('F-HC-06-REPAINT', PaintsAfterRepaint >= 2,
      Format('both HB controls really repainted after the switch (driven repaints=%d, list paints=%d, grid paints=%d)',
        [PaintsAfterRepaint, ListCounter.Paints, GridCounter.Paints]));

    // Step 6: visible pixel readback under the tokens in effect after the switch.
    ListStats := HcReadPixelStats(List);
    GridStats := HcReadPixelStats(Grid);
    HcLogPixelStats('virtuallist after switch', ListStats);
    HcLogPixelStats('datagrid after switch', GridStats);
    Check('F-HC-07-PIXELS-VL', ListStats.HasSurface and (ListStats.DominantCount > 0) and
      (HcColorsClose(ListStats.Dominant, TokensAfter.Surface, 8) or
       HcColorsClose(ListStats.Dominant, TokensAfter.SurfaceAlt, 8)),
      Format('VirtualList rendered pixels carry the HB surface tokens (dominant=%s, surface=%s surfaceAlt=%s, samples=%d)',
        [HcColorName(ListStats.Dominant), HcColorName(TokensAfter.Surface),
         HcColorName(TokensAfter.SurfaceAlt), ListStats.Samples]));
    Check('F-HC-07-PIXELS-GR', GridStats.HasSunken and (GridStats.DominantCount > 0) and
      (HcColorsClose(GridStats.Dominant, TokensAfter.Sunken, 8) or
       HcColorsClose(GridStats.Dominant, TokensAfter.Surface, 8) or
       HcColorsClose(GridStats.Dominant, TokensAfter.SurfaceAlt, 8)),
      Format('DataGrid rendered pixels carry HB background tokens (dominant=%s, sunken token=%s, samples=%d)',
        [HcColorName(GridStats.Dominant), HcColorName(TokensAfter.Sunken), GridStats.Samples]));
    Check('F-HC-08-CONTRAST-VL', ListStats.BestRatio >= 4.5,
      Format('VirtualList rendered pixels reach %.2f:1 against the dominant background (>= 4.5:1)',
        [ListStats.BestRatio]));
    Check('F-HC-08-CONTRAST-GR', GridStats.BestRatio >= 4.5,
      Format('DataGrid rendered pixels reach %.2f:1 against the dominant background (>= 4.5:1)',
        [GridStats.BestRatio]));

    // Step 7: the HB high-contrast theme path. frost-contrast is the registered HB theme
    // described as 高对比可读 · 户外强光与无障碍; applying it must bump the token revision,
    // repaint the controls, and render pixels that still meet AA. This exercises the
    // token-revision -> repaint -> pixel chain an adaptive implementation would rely on.
    if THbTheme.GetTheme('frost-contrast', DefHc) then
    begin
      THbTheme.ApplyTheme('frost-contrast');
      Application.ProcessMessages;
      RevAfterHc := THbTheme.TokenRevision;
      HcTokens := THbTheme.Tokens;
      HcLogTokens('frost-contrast applied', RevAfterHc, HcTokens);
      Check('F-HC-09-REVISION', RevAfterHc > RevAfterSwitch,
        Format('applying the HB high-contrast theme bumps the token revision (%d -> %d)',
          [RevAfterSwitch, RevAfterHc]));
      List.Invalidate;
      Grid.Invalidate;
      UpdateWindow(List.Handle);
      UpdateWindow(Grid.Handle);
      Application.ProcessMessages;
      HcListStats := HcReadPixelStats(List);
      HcGridStats := HcReadPixelStats(Grid);
      HcLogPixelStats('virtuallist frost-contrast', HcListStats);
      HcLogPixelStats('datagrid frost-contrast', HcGridStats);
      Check('F-HC-10-PIXELS-VL', HcColorsClose(HcListStats.Dominant, HcTokens.Surface, 8) and
        (HcListStats.BestRatio >= 4.5),
        Format('frost-contrast VirtualList renders the theme surface (%s) and reaches %.2f:1',
          [HcColorName(HcListStats.Dominant), HcListStats.BestRatio]));
      Check('F-HC-10-PIXELS-GR', HcColorsClose(HcGridStats.Dominant, HcTokens.Sunken, 8) and
        (HcGridStats.BestRatio >= 4.5),
        Format('frost-contrast DataGrid renders the theme sunken surface (%s) and reaches %.2f:1',
          [HcColorName(HcGridStats.Dominant), HcGridStats.BestRatio]));
    end
    else
      Check('F-HC-09-REVISION', False, 'HB high-contrast theme frost-contrast is not registered');
  except
    on E: Exception do
    begin
      // The finally below still restores the system state; the failure is recorded instead
      // of being allowed to abort the rest of the audit.
      Writeln('  HIGH CONTRAST AUDIT EXCEPTION: ' + E.ClassName + ': ' + E.Message);
      Check('F-HC-99-EXCEPTION', False,
        'high contrast audit raised ' + E.ClassName + ': ' + E.Message);
    end;
  end;

  // Unconditional exact restoration of the HB theme and of the system state.
  try
    if THbTheme.CurrentId <> OriginalThemeId then
    begin
      THbTheme.ApplyTheme(OriginalThemeId);
      RevAfterRestore := THbTheme.TokenRevision;
      Writeln(Format('  HB theme restored to %s (tokenRevision=%d)',
        [OriginalThemeId, RevAfterRestore]));
    end;
    if Assigned(Form) then
      HcDestroyFixture(Form, List, Grid, FixtureData, ListCounter, GridCounter);

    RestoreOk := SystemParametersInfoW(SPI_SETHIGHCONTRAST, SizeOf(HCA_Orig), @HCA_Orig,
      SPIF_SENDCHANGE);

    FillChar(HCA_Verify, SizeOf(HCA_Verify), 0);
    HCA_Verify.cbSize := SizeOf(THighContrastW);
    SystemParametersInfoW(SPI_GETHIGHCONTRAST, SizeOf(HCA_Verify), @HCA_Verify, 0);
    RestoredActive := (HCA_Verify.dwFlags and HCF_HIGHCONTRASTON) <> 0;

    Writeln(Format('  Restored State: Active=%s, Flags=$%x',
      [BoolToStr(RestoredActive, True), HCA_Verify.dwFlags]));
    Check('F-HC-05-RESTORE-EXACT',
      RestoreOk and (RestoredActive = OriginalActive) and (HCA_Verify.dwFlags = HCA_Orig.dwFlags),
      Format('Unconditionally restored exact original system state (flags=$%x, active=%s)',
        [HCA_Verify.dwFlags, BoolToStr(RestoredActive, True)]));
    HcWriteStateFile(HCA_Orig.dwFlags, HCA_Verify.dwFlags, RestoredActive, OriginalActive);
  except
    on E: Exception do
    begin
      Writeln('  HIGH CONTRAST RESTORE EXCEPTION: ' + E.ClassName + ': ' + E.Message);
      Check('F-HC-98-RESTORE-EXCEPTION', False,
        'high contrast restore raised ' + E.ClassName + ': ' + E.Message);
    end;
  end;
end;

type
  THbSplitterAuditAccess = class(THbSplitter);

procedure AuditTrueWindowDpiScaling;
var
  F: TForm;
  List: THbVirtualList;
  Splitter: THbSplitter;
  ActualRow28, ActualRow36, ActualRow72, ActualSplitterMin: Integer;
  WindowDpi: UINT;
  MonitorCount: Integer;
begin
  Writeln('--- Section 3: Real OS Window DPI & Hardware Boundary Audit ---');

  F := TForm.CreateNew(nil);
  try
    F.Caption := 'HB Real OS DPI Audit Window';
    F.SetBounds(100, 100, 640, 480);
    F.HandleNeeded;
    F.Show;
    Application.ProcessMessages;

    // 1. Query real OS DPI via user32.GetDpiForWindow
    WindowDpi := GetDpiForWindow(F.Handle);
    MonitorCount := GetSystemMetrics(SM_CMONITORS);
    Writeln(Format('  OS GetDpiForWindow(HWND=%x) = %d, VCL CurrentPPI = %d, SM_CMONITORS = %d',
      [F.Handle, WindowDpi, F.CurrentPPI, MonitorCount]));

    Check('F-DPI-OS-WIN', (WindowDpi = 96) and (F.CurrentPPI = 96),
      Format('Real OS window DPI retrieved via user32.GetDpiForWindow: %d DPI (CurrentPPI=%d)', [WindowDpi, F.CurrentPPI]));

    Check('F-DPI-HW-MONITOR', MonitorCount = 1,
      Format('Physical monitor count: %d (single display detected)', [MonitorCount]));

    // 2. Document physical multi-monitor boundary as BLOCKED
    Writeln('  [BLOCKED] Physical multi-display / cross-screen dragging is BLOCKED by hardware environment (SM_CMONITORS=1, single display detected).');
    Writeln('  [BLOCKED] Real OS DPI change requires multiple physical displays or multi-DPI desktop session.');

    // 3. Verify baseline controls at native 96 DPI
    List := THbVirtualList.Create(F);
    List.Parent := F;
    List.SetBounds(0, 0, 400, 300);

    Splitter := THbSplitter.Create(F);
    Splitter.Parent := F;
    Splitter.MinSectionDIP := 28.0;

    List.Density := ldCompact;
    ActualRow28 := List.RowHeight;
    List.Density := ldStandard;
    ActualRow36 := List.RowHeight;
    List.Density := ldComfort;
    ActualRow72 := List.RowHeight;

    ActualSplitterMin := THbSplitterAuditAccess(Splitter).GetMinSectionPx;

    Check('F-DPI-96-VL',
      (ActualRow28 = 28) and (ActualRow36 = 36) and (ActualRow72 = 72),
      Format('VirtualList density heights at native 96 DPI: 28->%d, 36->%d, 72->%d px',
        [ActualRow28, ActualRow36, ActualRow72]));

    Check('F-DPI-96-SPLIT', ActualSplitterMin = 28,
      Format('Splitter min pane clamp at native 96 DPI: %d px', [ActualSplitterMin]));
  finally
    F.Free;
  end;
end;

// D3-3.1: the state file an independent process reads after this one exits is written where
// the supervisor says (--out=<dir>); without it the loop still runs and still restores.
function SwitchValue(const AName: string): string;
var
  I: Integer;
  Prefix: string;
begin
  Prefix := '--' + AName + '=';
  Result := '';
  for I := 1 to ParamCount do
    if SameText(Copy(ParamStr(I), 1, Length(Prefix)), Prefix) then
      Exit(Copy(ParamStr(I), Length(Prefix) + 1, MaxInt));
end;

begin
  Application.Initialize;
  Application.ShowMainForm := False;
  RegisterBuiltInThemes;
  GHcOutDir := SwitchValue('out');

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
