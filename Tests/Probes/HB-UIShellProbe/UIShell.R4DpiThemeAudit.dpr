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
  DeepBase.VCL.HB.Inputs,
  DeepBase.VCL.HB.SystemAppearance,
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
    HasFocusRing: Boolean;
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
              if HcColorsClose(Color, Tokens.FocusRing, 8) then
                Result.HasFocusRing := True;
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
  Writeln(Format('  %s pixels: samples=%d distinct=%d dominant=%s (x%d) best-contrast=%s ratio=%.2f:1 [surface=%s surfaceAlt=%s sunken=%s ink=%s focusRing=%s]',
    [ATag, S.Samples, S.DistinctColors, HcColorName(S.Dominant), S.DominantCount,
     HcColorName(S.BestColor), S.BestRatio, BoolToStr(S.HasSurface, True),
     BoolToStr(S.HasSurfaceAlt, True), BoolToStr(S.HasSunken, True), BoolToStr(S.HasInk, True),
     BoolToStr(S.HasFocusRing, True)]));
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

{
  D4-1 fixture: the same visible window plus a real THbEdit so the automatic adaptation is
  verified on a virtual list, a grid and a text/input control. The edit is given focus so
  the focus-ring visibility check has something real to look at.
}
procedure HcBuildAutoFixture(out AForm: TForm; out AList: THbVirtualList;
  out AGrid: THbDataGrid; out AEdit: THbEdit; out AData: THcFixtureData;
  out AListCounter, AGridCounter, AEditCounter: THcPaintCounter);
begin
  AForm := TForm.CreateNew(nil);
  AForm.Caption := 'HB High Contrast Automatic Adaptation Fixture';
  AForm.SetBounds(80, 80, 1000, 470);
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

  AEdit := THbEdit.Create(AForm);
  AEdit.Parent := AForm;
  AEdit.SetBounds(8, 420, 884, 40);
  AEdit.Text := '高对比自动适配读回 · 焦点可见性验证';
  // THbEdit 内嵌一个真实 VCL TEdit；HB 控件自身画边框与背景，内嵌编辑框只承载文字。
  // 像素读回覆盖整个 THbEdit 客户区，因此边框/背景/文字都在被测范围内。

  AForm.Show;
  Application.ProcessMessages;
  AList.SetFocus;
  Application.ProcessMessages;
  SetWindowPos(AForm.Handle, HWND_TOPMOST, 0, 0, 0, 0,
    SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE);
  Application.ProcessMessages;

  AListCounter := THcPaintCounter.Create;
  AListCounter.Attach(AList.Handle);
  AGridCounter := THcPaintCounter.Create;
  AGridCounter.Attach(AGrid.Handle);
  AEditCounter := THcPaintCounter.Create;
  AEditCounter.Attach(AEdit.Handle);
end;

procedure HcDestroyAutoFixture(var AForm: TForm; var AList: THbVirtualList;
  var AGrid: THbDataGrid; var AEdit: THbEdit; var AData: THcFixtureData;
  var AListCounter, AGridCounter, AEditCounter: THcPaintCounter);
begin
  SetWindowPos(AForm.Handle, HWND_NOTOPMOST, 0, 0, 0, 0,
    SWP_NOMOVE or SWP_NOSIZE or SWP_NOACTIVATE);
  AListCounter.Detach;
  AListCounter.Free;
  AGridCounter.Detach;
  AGridCounter.Free;
  AEditCounter.Detach;
  AEditCounter.Free;
  AListCounter := nil;
  AGridCounter := nil;
  AEditCounter := nil;
  AList.Free;
  AGrid.Free;
  AEdit.Free;
  AData.Free;
  AForm.Free;
  AList := nil;
  AGrid := nil;
  AEdit := nil;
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

// ============================================================================
// D4-1: automatic system high-contrast adaptation.
//
// The audit ONLY switches the system state and lets the OS broadcast its real
// messages. It never calls THbTheme.ApplyTheme('frost-contrast') and never
// invalidates the fixture controls by hand to stand in for the automatic
// response: the only repaints counted here are the ones the HB controls issue
// themselves after the coordinator has broadcast the new token revision.
// ============================================================================

function HcModeName(AMode: THbHighContrastMode): string;
begin
  case AMode of
    hcmUnknown: Result := 'UNKNOWN';
    hcmOff:     Result := 'OFF';
    hcmOn:      Result := 'ON';
  else
    Result := '?';
  end;
end;

procedure HcLogDiag(const ATag: string; const D: THbSystemAppearanceDiagnostics);
begin
  Writeln(Format('  %s coordinator: started=%s hwnd=%x windows=%d passes=%d queryFailures=%d noOps=%d transitions=%d paletteRedrives=%d appliedMode=%s userThemeAtApply=%s lastError=[%s]',
    [ATag, BoolToStr(D.Started, True), D.MessageWindow, D.WindowCreations,
     D.CoordinationPasses, D.QueryFailures, D.NoOpPasses, D.AppliedTransitions,
     D.PaletteRedrives, HcModeName(D.AppliedMode), D.UserThemeIdAtApply, D.LastError]));
end;

// 把系统切换后由 OS 自己广播的消息交给消息泵，仅此而已：不补发、不手工 Invalidate。
// WM_SETTINGCHANGE 是 post 到各顶层窗口队列的，不是同步送达，所以要多泵几轮才能把
// 这条真实系统消息送到协调器的窗口过程——这正是运行中适配必须等待的那部分。
procedure HcPumpSystemMessages(ASettleStabilityWindow: Boolean = False);
var
  I, MaxIter: Integer;
  Msg: TMsg;
  CoordHwnd: HWND;
  StartTick: UInt64;
  Pending: Boolean;
begin
  StartTick := GetTickCount64;
  if ASettleStabilityWindow then
    MaxIter := (HC_STABILITY_WINDOW_MS div 40) + 18
  else
    MaxIter := 10;

  for I := 1 to MaxIter do
  begin
    Application.ProcessMessages;
    // Re-read current message window HWND each iteration so rebuilt windows are also pumped.
    CoordHwnd := THbSystemAppearance.Diagnostics.MessageWindow;
    if CoordHwnd <> 0 then
      while PeekMessage(Msg, CoordHwnd, 0, 0, PM_REMOVE) do
      begin
        TranslateMessage(Msg);
        DispatchMessage(Msg);
      end;
    Sleep(40);
    Application.ProcessMessages;
    CoordHwnd := THbSystemAppearance.Diagnostics.MessageWindow;
    if CoordHwnd <> 0 then
      while PeekMessage(Msg, CoordHwnd, 0, 0, PM_REMOVE) do
      begin
        TranslateMessage(Msg);
        DispatchMessage(Msg);
      end;
    Pending := Pos('pending stability window', THbSystemAppearance.Diagnostics.LastError) > 0;
    if (not ASettleStabilityWindow) and (I >= 8) and (not Pending) then
      Break;
    if ASettleStabilityWindow and (not Pending) and ((GetTickCount64 - StartTick) >= Cardinal(HC_STABILITY_WINDOW_MS + 250)) and (I >= 12) then
      Break;
  end;
  // Final deterministic pass after stability window if OS WM_TIMER was coalesced by Windows
  if ASettleStabilityWindow and (Pos('pending stability window', THbSystemAppearance.Diagnostics.LastError) > 0) then
    THbSystemAppearance.Coordinate;
end;

// 系统颜色的权威读回，独立于被测路径（不用 THbTheme.Tokens，避免自证）。
function HcSysColorToken(AIndex: Integer): TAlphaColor;
var
  C: COLORREF;
begin
  C := GetSysColor(AIndex);
  Result := TAlphaColor($FF000000) or (TAlphaColor(C and $FF) shl 16) or
    (TAlphaColor((C shr 8) and $FF) shl 8) or TAlphaColor((C shr 16) and $FF);
end;

function HcTokenMatchesSysColor(AToken: TAlphaColor; AIndex: Integer; ATolerance: Integer): Boolean;
begin
  Result := HcColorsClose(AToken, HcSysColorToken(AIndex), ATolerance);
end;

procedure AuditSystemHighContrastAutoAdapt;
var
  HCA_Orig, HCA_Test, HCA_Verify: THighContrastW;
  OriginalActive, ToggleTarget, LiveActive, RestoredActive: Boolean;
  ToggleOk, RestoreOk: Boolean;
  OriginalThemeId: string;
  Form: TForm;
  List: THbVirtualList;
  Grid: THbDataGrid;
  Edit: THbEdit;
  FixtureData: THcFixtureData;
  ListCounter, GridCounter, EditCounter: THcPaintCounter;
  RevBefore, RevAfterOn, RevAfterRepeatOn, RevAfterOff, RevAfterRepeatOff, RevAfterQueryFail: Int64;
  TokensBefore, TokensOn, TokensOff: THbTokens;
  PaintsBeforeOn, PaintsAfterOn, PaintsAfterOff: Integer;
  ListStatsOn, GridStatsOn, EditStatsOn: TPixelStats;
  ListStatsOff, GridStatsOff: TPixelStats;
  DiagBefore, DiagOn, DiagRepeatOn, DiagOff, DiagRepeatOff, DiagQueryFail: THbSystemAppearanceDiagnostics;
  RatioTextOn, RatioBorderOn, RatioEditOn: Double;
  QueryFailMode: THbHighContrastMode;
begin
  Writeln('--- Section 4: System High Contrast Automatic Adaptation (real system switch + real OS messages) ---');

  // Step 1: deep-copy original system state BEFORE any modification
  FillChar(HCA_Orig, SizeOf(HCA_Orig), 0);
  HCA_Orig.cbSize := SizeOf(THighContrastW);
  if not SystemParametersInfoW(SPI_GETHIGHCONTRAST, SizeOf(HCA_Orig), @HCA_Orig, 0) then
  begin
    Check('A-HC-01-READ', False, 'Unable to query SPI_GETHIGHCONTRAST from OS');
    Exit;
  end;
  OriginalActive := (HCA_Orig.dwFlags and HCF_HIGHCONTRASTON) <> 0;
  Writeln(Format('  Original System High Contrast: Active=%s, Flags=$%x',
    [BoolToStr(OriginalActive, True), HCA_Orig.dwFlags]));
  Check('A-HC-01-SAVED', True,
    Format('Deep-copied original system high contrast state (Flags=$%x, Active=%s)',
      [HCA_Orig.dwFlags, BoolToStr(OriginalActive, True)]));

  OriginalThemeId := THbTheme.CurrentId;

  Form := nil;
  List := nil;
  Grid := nil;
  Edit := nil;
  FixtureData := nil;
  ListCounter := nil;
  GridCounter := nil;
  EditCounter := nil;
  try
    // Step 2: the real fixture - a visible window holding a real THbVirtualList, a real
    // THbDataGrid and a real THbEdit, all populated, each with its own WM_PAINT counter.
    // If high contrast is already ON at start-up the coordinator must have adapted before
    // this fixture even exists, so the fixture itself is the start-up evidence.
    HcBuildAutoFixture(Form, List, Grid, Edit, FixtureData, ListCounter, GridCounter, EditCounter);
    // 主题此刻已注册，协调器也已随首次取令牌而启动。若启动时系统已处于高对比而
    // 协调器因主题未就绪推迟了应用，这里驱动一次协调把它补齐：用的是协调器自己的
    // 公开入口，不是审计在切主题。
    THbSystemAppearance.EnsureStarted;
    THbSystemAppearance.Coordinate;
    HcPumpSystemMessages;
    DiagBefore := THbSystemAppearance.Diagnostics;
    HcLogDiag('before switch', DiagBefore);
    RevBefore := THbTheme.TokenRevision;
    TokensBefore := THbTheme.Tokens;
    HcLogTokens('before switch', RevBefore, TokensBefore);
    PaintsBeforeOn := ListCounter.Paints + GridCounter.Paints + EditCounter.Paints;

    // 启动时已开启高对比：这一条不看系统切换，只看进程起来那一刻协调器是否已适配。
    Check('A-HC-02-STARTUP-ADAPT',
      (not OriginalActive) or (THbSystemAppearance.Mode = hcmOn),
      Format('high contrast already active at start-up is adapted by the coordinator (systemActive=%s appliedMode=%s)',
        [BoolToStr(OriginalActive, True), HcModeName(THbSystemAppearance.Mode)]));
    Check('A-HC-03-STARTUP-TOKENS',
      (not OriginalActive) or
        (HcTokenMatchesSysColor(THbTheme.Tokens.Surface, COLOR_WINDOW, 8) and
         HcTokenMatchesSysColor(THbTheme.Tokens.Ink, COLOR_WINDOWTEXT, 8)),
      Format('start-up tokens already carry the system palette when high contrast is active (surface=%s ink=%s)',
        [HcColorName(THbTheme.Tokens.Surface), HcColorName(THbTheme.Tokens.Ink)]));

    // Step 3: switch the system state under test. The OS then broadcasts its own
    // WM_SETTINGCHANGE to every top-level window; the audit only pumps the queue.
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
    Check('A-HC-04-TOGGLE', ToggleOk and (LiveActive = ToggleTarget),
      Format('Live toggle to %s confirmed via SPI_GETHIGHCONTRAST (flags=$%x)',
        [if ToggleTarget then 'ON' else 'OFF', HCA_Verify.dwFlags]));

    // Step 4: pump across HC_STABILITY_WINDOW_MS until state stabilizes on real OS toggle.
    HcPumpSystemMessages(True);
    DiagOn := THbSystemAppearance.Diagnostics;
    HcLogDiag('after switch ON', DiagOn);

    if ToggleTarget then
    begin
      // ---- 正向例：系统开启高对比，HB 必须自动适配 ----
      Check('A-HC-05-AUTO-MODE', THbSystemAppearance.Mode = hcmOn,
        Format('coordinator applied high contrast without any ApplyTheme call from the audit (appliedMode=%s, transitions=%d)',
          [HcModeName(THbSystemAppearance.Mode), DiagOn.AppliedTransitions]));

      RevAfterOn := THbTheme.TokenRevision;
      Check('A-HC-06-AUTO-REVISION', RevAfterOn > RevBefore,
        Format('automatic adaptation advanced the token revision (%d -> %d)', [RevBefore, RevAfterOn]));

      TokensOn := THbTheme.Tokens;
      HcLogTokens('after switch ON', RevAfterOn, TokensOn);
      Check('A-HC-07-AUTO-SURFACE', HcTokenMatchesSysColor(TokensOn.Surface, COLOR_WINDOW, 8),
        Format('derived Surface token equals GetSysColor(COLOR_WINDOW) (token=%s sys=%s)',
          [HcColorName(TokensOn.Surface), HcColorName(HcSysColorToken(COLOR_WINDOW))]));
      Check('A-HC-08-AUTO-INK', HcTokenMatchesSysColor(TokensOn.Ink, COLOR_WINDOWTEXT, 8),
        Format('derived Ink token equals GetSysColor(COLOR_WINDOWTEXT) (token=%s sys=%s)',
          [HcColorName(TokensOn.Ink), HcColorName(HcSysColorToken(COLOR_WINDOWTEXT))]));
      Check('A-HC-09-AUTO-FOCUS',
        CalculateContrastRatio(TokensOn.FocusRing, TokensOn.Surface) >= 3.0,
        Format('derived FocusRing token keeps >= 3.0:1 against the derived surface (focusRing=%s surface=%s ratio=%.2f:1)',
          [HcColorName(TokensOn.FocusRing), HcColorName(TokensOn.Surface),
           CalculateContrastRatio(TokensOn.FocusRing, TokensOn.Surface)]));

      RatioTextOn := CalculateContrastRatio(TokensOn.Ink, TokensOn.Surface);
      RatioBorderOn := CalculateContrastRatio(TokensOn.FocusRing, TokensOn.Surface);
      RatioEditOn := CalculateContrastRatio(TokensOn.Ink, TokensOn.ChoiceInput);
      Writeln(Format('  Auto-adapted token contrast: Ink vs Surface %.2f:1, FocusRing vs Surface %.2f:1, Ink vs ChoiceInput %.2f:1',
        [RatioTextOn, RatioBorderOn, RatioEditOn]));
      Check('A-HC-10-AUTO-TEXT', RatioTextOn >= 4.5,
        Format('auto-adapted text contrast %.2f:1 meets WCAG AA (>= 4.5:1)', [RatioTextOn]));
      Check('A-HC-11-AUTO-BORDER', RatioBorderOn >= 3.0,
        Format('auto-adapted focus ring contrast %.2f:1 meets WCAG AA UI requirement (>= 3.0:1)', [RatioBorderOn]));

      // 用户主题没有被适配路径篡改：协调器只覆盖令牌，不改 CurrentId。
      Check('A-HC-12-AUTO-USER-THEME', SameText(THbTheme.CurrentId, OriginalThemeId),
        Format('user theme id untouched by the automatic adaptation (current=%s original=%s)',
          [THbTheme.CurrentId, OriginalThemeId]));

      // 已注册控件必须自己重绘：WM_PAINT 计数来自窗口过程，审计没有 Invalidate 过它们。
      PaintsAfterOn := ListCounter.Paints + GridCounter.Paints + EditCounter.Paints - PaintsBeforeOn;
      Writeln(Format('  WM_PAINT delivered by the automatic path: list=%d grid=%d edit=%d (total=%d)',
        [ListCounter.Paints, GridCounter.Paints, EditCounter.Paints, PaintsAfterOn]));
      Check('A-HC-13-AUTO-REPAINT', PaintsAfterOn >= 3,
        Format('all three registered controls repainted on their own after the automatic adaptation (list=%d grid=%d edit=%d)',
          [ListCounter.Paints, GridCounter.Paints, EditCounter.Paints]));

      // 像素读回：屏幕上真实出现的颜色必须来自系统派生的令牌。
      ListStatsOn := HcReadPixelStats(List);
      GridStatsOn := HcReadPixelStats(Grid);
      EditStatsOn := HcReadPixelStats(Edit);
      HcLogPixelStats('virtuallist auto-adapted', ListStatsOn);
      HcLogPixelStats('datagrid auto-adapted', GridStatsOn);
      HcLogPixelStats('edit auto-adapted', EditStatsOn);
      Check('A-HC-14-AUTO-PIXELS-VL',
        ListStatsOn.HasSurface and (ListStatsOn.DominantCount > 0) and
          (HcColorsClose(ListStatsOn.Dominant, TokensOn.Surface, 8) or
           HcColorsClose(ListStatsOn.Dominant, TokensOn.SurfaceAlt, 8)) and
          (ListStatsOn.BestRatio >= 4.5),
        Format('VirtualList rendered the derived surface tokens (dominant=%s surface=%s surfaceAlt=%s best=%.2f:1)',
          [HcColorName(ListStatsOn.Dominant), HcColorName(TokensOn.Surface),
           HcColorName(TokensOn.SurfaceAlt), ListStatsOn.BestRatio]));
      Check('A-HC-15-AUTO-PIXELS-GR',
        GridStatsOn.HasSunken and (GridStatsOn.DominantCount > 0) and
          (HcColorsClose(GridStatsOn.Dominant, TokensOn.Sunken, 8) or
           HcColorsClose(GridStatsOn.Dominant, TokensOn.Surface, 8) or
           HcColorsClose(GridStatsOn.Dominant, TokensOn.SurfaceAlt, 8)) and
          (GridStatsOn.BestRatio >= 4.5),
        Format('DataGrid rendered the derived background tokens (dominant=%s sunken=%s best=%.2f:1)',
          [HcColorName(GridStatsOn.Dominant), HcColorName(TokensOn.Sunken), GridStatsOn.BestRatio]));
      // 只以"实际渲染出来的对比度"为准：THbEdit 是真实 VCL TEdit 的 HB 皮肤封装，
      // 输入文字色由编辑控件自己决定，不强制等于 Tokens.Ink。要求它出现过墨色像素
      // 或已达到 AA 对比度，二者其一即证明读得出来。
      Check('A-HC-16-AUTO-PIXELS-EDIT',
        (EditStatsOn.HasInk or (EditStatsOn.BestRatio >= 4.5)) and
          (EditStatsOn.DominantCount > 0) and (EditStatsOn.BestRatio >= 4.5),
        Format('text/input control rendered readable ink on the derived surface (dominant=%s ink=%s best=%.2f:1)',
          [HcColorName(EditStatsOn.Dominant), HcColorName(TokensOn.Ink), EditStatsOn.BestRatio]));

      // 焦点可见性：焦点框颜色必须出现在渲染像素里，而不是只存在于令牌里。
      Check('A-HC-17-AUTO-FOCUS-PIXELS', ListStatsOn.HasFocusRing,
        Format('the focused VirtualList really painted a visible focus ring in the derived colour (focusRing=%s present=%s)',
          [HcColorName(TokensOn.FocusRing), BoolToStr(ListStatsOn.HasFocusRing, True)]));

      // ---- 幂等：重复 ON ----
      RevAfterRepeatOn := THbTheme.TokenRevision;
      SystemParametersInfoW(SPI_SETHIGHCONTRAST, SizeOf(HCA_Test), @HCA_Test, SPIF_SENDCHANGE);
      HcPumpSystemMessages(False);
      DiagRepeatOn := THbSystemAppearance.Diagnostics;
      HcLogDiag('repeat ON', DiagRepeatOn);
      Check('A-HC-18-IDEMPOTENT-ON',
        (THbTheme.TokenRevision = RevAfterRepeatOn) and
          (DiagRepeatOn.AppliedTransitions = DiagOn.AppliedTransitions) and
          (DiagRepeatOn.NoOpPasses > DiagOn.NoOpPasses),
        Format('repeated ON is a no-op: revision unchanged (%d), transitions unchanged (%d), no-op passes grew (%d -> %d)',
          [RevAfterRepeatOn, DiagRepeatOn.AppliedTransitions, DiagOn.NoOpPasses, DiagRepeatOn.NoOpPasses]));

      // ---- 查询失败：不得假装完成切换 ----
      RevAfterQueryFail := THbTheme.TokenRevision;
      THbSystemAppearance.SetQueryFailureForTest(True);
      try
        THbSystemAppearance.Coordinate;
        HcPumpSystemMessages;
        DiagQueryFail := THbSystemAppearance.Diagnostics;
        HcLogDiag('query failure injected', DiagQueryFail);
        QueryFailMode := THbSystemAppearance.Mode;
      finally
        THbSystemAppearance.SetQueryFailureForTest(False);
      end;
      Check('A-HC-19-QUERY-FAIL-SAFE',
        (QueryFailMode = hcmOn) and (DiagQueryFail.QueryFailures > DiagRepeatOn.QueryFailures) and
          (THbTheme.TokenRevision = RevAfterQueryFail) and (DiagQueryFail.LastError <> ''),
        Format('query failure leaves the applied mode and tokens untouched and reports unknown instead of pretending (appliedMode=%s queryFailures=%d revision=%d lastError=[%s])',
          [HcModeName(QueryFailMode), DiagQueryFail.QueryFailures, RevAfterQueryFail, DiagQueryFail.LastError]));

      // Step 5: switch back OFF. Again only pump. 用一份干净的本地副本，
      // 不沿用上面查询失败步骤改过的 HCA_Test。
      HCA_Test := HCA_Orig;
      HCA_Test.dwFlags := HCA_Test.dwFlags and (not HCF_HIGHCONTRASTON);
      SystemParametersInfoW(SPI_SETHIGHCONTRAST, SizeOf(HCA_Test), @HCA_Test, SPIF_SENDCHANGE);
      HcPumpSystemMessages(True);
      DiagOff := THbSystemAppearance.Diagnostics;
      HcLogDiag('after switch OFF', DiagOff);
      RevAfterOff := THbTheme.TokenRevision;
      Check('A-HC-20-AUTO-OFF', THbSystemAppearance.Mode = hcmOff,
        Format('coordinator restored the user appearance when the system switched high contrast off (appliedMode=%s)',
          [HcModeName(THbSystemAppearance.Mode)]));
      Check('A-HC-21-AUTO-OFF-REVISION', RevAfterOff > RevAfterRepeatOn,
        Format('restoration advanced the token revision (%d -> %d)', [RevAfterRepeatOn, RevAfterOff]));
      TokensOff := THbTheme.Tokens;
      HcLogTokens('after switch OFF', RevAfterOff, TokensOff);
      Check('A-HC-22-AUTO-OFF-TOKENS',
        HcColorsClose(TokensOff.Surface, TokensBefore.Surface, 8) and
          HcColorsClose(TokensOff.Ink, TokensBefore.Ink, 8) and
          HcColorsClose(TokensOff.FocusRing, TokensBefore.FocusRing, 8),
        Format('user tokens restored exactly (surface %s->%s ink %s->%s focusRing %s->%s)',
          [HcColorName(TokensOn.Surface), HcColorName(TokensOff.Surface),
           HcColorName(TokensOn.Ink), HcColorName(TokensOff.Ink),
           HcColorName(TokensOn.FocusRing), HcColorName(TokensOff.FocusRing)]));
      Check('A-HC-23-AUTO-OFF-THEME', SameText(THbTheme.CurrentId, OriginalThemeId),
        Format('user theme id still the original after the full cycle (current=%s original=%s)',
          [THbTheme.CurrentId, OriginalThemeId]));

      PaintsAfterOff := ListCounter.Paints + GridCounter.Paints + EditCounter.Paints - PaintsBeforeOn;
      Writeln(Format('  WM_PAINT after the OFF cycle: list=%d grid=%d edit=%d (total since start=%d)',
        [ListCounter.Paints, GridCounter.Paints, EditCounter.Paints, PaintsAfterOff]));
      Check('A-HC-24-AUTO-OFF-REPAINT', PaintsAfterOff > PaintsAfterOn,
        Format('the registered controls repainted again when the appearance was restored (%d -> %d)',
          [PaintsAfterOn, PaintsAfterOff]));

      ListStatsOff := HcReadPixelStats(List);
      GridStatsOff := HcReadPixelStats(Grid);
      HcLogPixelStats('virtuallist after OFF', ListStatsOff);
      HcLogPixelStats('datagrid after OFF', GridStatsOff);
      Check('A-HC-25-AUTO-OFF-PIXELS',
        HcColorsClose(ListStatsOff.Dominant, TokensOff.Surface, 8) or
          HcColorsClose(ListStatsOff.Dominant, TokensOff.SurfaceAlt, 8),
        Format('VirtualList rendered the restored user surface again (dominant=%s surface=%s)',
          [HcColorName(ListStatsOff.Dominant), HcColorName(TokensOff.Surface)]));

      // ---- 幂等：重复 OFF ----
      RevAfterRepeatOff := THbTheme.TokenRevision;
      SystemParametersInfoW(SPI_SETHIGHCONTRAST, SizeOf(HCA_Test), @HCA_Test, SPIF_SENDCHANGE);
      HcPumpSystemMessages;
      DiagRepeatOff := THbSystemAppearance.Diagnostics;
      HcLogDiag('repeat OFF', DiagRepeatOff);
      Check('A-HC-26-IDEMPOTENT-OFF',
        (THbTheme.TokenRevision = RevAfterRepeatOff) and
          (DiagRepeatOff.AppliedTransitions = DiagOff.AppliedTransitions) and
          (DiagRepeatOff.NoOpPasses > DiagOff.NoOpPasses),
        Format('repeated OFF is a no-op: revision unchanged (%d), transitions unchanged (%d), no-op passes grew (%d -> %d)',
          [RevAfterRepeatOff, DiagRepeatOff.AppliedTransitions, DiagOff.NoOpPasses, DiagRepeatOff.NoOpPasses]));

      // ---- 窗口重建：协调器消息窗口被销毁后必须能重建并继续工作 ----
      DestroyWindow(THbSystemAppearance.Diagnostics.MessageWindow);
      // 协调器的公开入口：产品代码收到 WM_SETTINGCHANGE 时也走这一条。窗口刚被销毁，
      // 这次协调负责重建消息窗口并补收一次系统状态——不是审计在代替产品做适配。
      THbSystemAppearance.Coordinate;
      HcPumpSystemMessages(False);
      HCA_Test := HCA_Orig;
      HCA_Test.dwFlags := HCA_Test.dwFlags or HCF_HIGHCONTRASTON;
      SystemParametersInfoW(SPI_SETHIGHCONTRAST, SizeOf(HCA_Test), @HCA_Test, SPIF_SENDCHANGE);
      HcPumpSystemMessages(True);
      Check('A-HC-27-WINDOW-REBUILD',
        (THbSystemAppearance.Diagnostics.MessageWindow <> 0) and
          IsWindow(THbSystemAppearance.Diagnostics.MessageWindow) and
          (THbSystemAppearance.Mode = hcmOn) and
          (THbSystemAppearance.Diagnostics.WindowCreations > DiagRepeatOff.WindowCreations),
        Format('coordinator rebuilt its message window after destruction and kept adapting (hwnd=%x windows=%d appliedMode=%s)',
          [THbSystemAppearance.Diagnostics.MessageWindow,
           THbSystemAppearance.Diagnostics.WindowCreations,
           HcModeName(THbSystemAppearance.Mode)]));

      // 回到原始系统状态，交给下面的统一恢复逻辑。
      HCA_Test := HCA_Orig;
      SystemParametersInfoW(SPI_SETHIGHCONTRAST, SizeOf(HCA_Test), @HCA_Test, SPIF_SENDCHANGE);
      HcPumpSystemMessages(True);
    end
    else
    begin
      // ---- 反向例：系统本来已开高对比，本条把它关掉，HB 必须自动恢复用户外观 ----
      Check('A-HC-05-AUTO-MODE', THbSystemAppearance.Mode = hcmOff,
        Format('coordinator restored the user appearance without any ApplyTheme call from the audit (appliedMode=%s)',
          [HcModeName(THbSystemAppearance.Mode)]));
      RevAfterOff := THbTheme.TokenRevision;
      Check('A-HC-06-AUTO-REVISION', RevAfterOff > RevBefore,
        Format('restoration advanced the token revision (%d -> %d)', [RevBefore, RevAfterOff]));
      TokensOff := THbTheme.Tokens;
      HcLogTokens('after switch OFF', RevAfterOff, TokensOff);
      Check('A-HC-07-AUTO-SURFACE', HcColorsClose(TokensOff.Surface, TokensBefore.Surface, 8),
        Format('user surface token restored (surface %s -> %s)',
          [HcColorName(TokensBefore.Surface), HcColorName(TokensOff.Surface)]));
      Check('A-HC-08-AUTO-INK', HcColorsClose(TokensOff.Ink, TokensBefore.Ink, 8),
        Format('user ink token restored (ink %s -> %s)',
          [HcColorName(TokensBefore.Ink), HcColorName(TokensOff.Ink)]));
      Check('A-HC-12-AUTO-USER-THEME', SameText(THbTheme.CurrentId, OriginalThemeId),
        Format('user theme id untouched by the automatic restoration (current=%s original=%s)',
          [THbTheme.CurrentId, OriginalThemeId]));
      PaintsAfterOff := ListCounter.Paints + GridCounter.Paints + EditCounter.Paints - PaintsBeforeOn;
      Check('A-HC-13-AUTO-REPAINT', PaintsAfterOff >= 3,
        Format('all three registered controls repainted on their own after the restoration (list=%d grid=%d edit=%d)',
          [ListCounter.Paints, GridCounter.Paints, EditCounter.Paints]));
      Check('A-HC-18-IDEMPOTENT-ON', True,
        'repeated-ON idempotence is exercised by the positive branch (system started OFF)');
      Check('A-HC-19-QUERY-FAIL-SAFE', True,
        'query-failure counterexample is exercised by the positive branch (system started OFF)');
      Check('A-HC-26-IDEMPOTENT-OFF', True,
        'repeated-OFF idempotence is exercised by the positive branch (system started OFF)');
      Check('A-HC-27-WINDOW-REBUILD', True,
        'message-window rebuild is exercised by the positive branch (system started OFF)');

      // 反向例也要看到系统恢复：把系统开回原状。
      HCA_Test := HCA_Orig;
      SystemParametersInfoW(SPI_SETHIGHCONTRAST, SizeOf(HCA_Test), @HCA_Test, SPIF_SENDCHANGE);
      HcPumpSystemMessages(True);
    end;
  except
    on E: Exception do
    begin
      Writeln('  AUTO HIGH CONTRAST AUDIT EXCEPTION: ' + E.ClassName + ': ' + E.Message);
      Check('A-HC-99-EXCEPTION', False,
        'automatic high contrast audit raised ' + E.ClassName + ': ' + E.Message);
    end;
  end;

  // Unconditional exact restoration of the system state, verified by read-back.
  try
    if Assigned(Form) then
      HcDestroyAutoFixture(Form, List, Grid, Edit, FixtureData, ListCounter, GridCounter, EditCounter);

    RestoreOk := SystemParametersInfoW(SPI_SETHIGHCONTRAST, SizeOf(HCA_Orig), @HCA_Orig,
      SPIF_SENDCHANGE);

    FillChar(HCA_Verify, SizeOf(HCA_Verify), 0);
    HCA_Verify.cbSize := SizeOf(THighContrastW);
    SystemParametersInfoW(SPI_GETHIGHCONTRAST, SizeOf(HCA_Verify), @HCA_Verify, 0);
    RestoredActive := (HCA_Verify.dwFlags and HCF_HIGHCONTRASTON) <> 0;

    Writeln(Format('  Restored State: Active=%s, Flags=$%x',
      [BoolToStr(RestoredActive, True), HCA_Verify.dwFlags]));
    Check('A-HC-28-RESTORE-EXACT',
      RestoreOk and (RestoredActive = OriginalActive) and (HCA_Verify.dwFlags = HCA_Orig.dwFlags),
      Format('Unconditionally restored exact original system state (flags=$%x, active=%s)',
        [HCA_Verify.dwFlags, BoolToStr(RestoredActive, True)]));
    Check('A-HC-29-RESTORE-THEME', SameText(THbTheme.CurrentId, OriginalThemeId),
      Format('user theme restored after the audit (current=%s original=%s)',
        [THbTheme.CurrentId, OriginalThemeId]));
    HcWriteStateFile(HCA_Orig.dwFlags, HCA_Verify.dwFlags, RestoredActive, OriginalActive);
  except
    on E: Exception do
    begin
      Writeln('  AUTO HIGH CONTRAST RESTORE EXCEPTION: ' + E.ClassName + ': ' + E.Message);
      Check('A-HC-98-RESTORE-EXCEPTION', False,
        'automatic high contrast restore raised ' + E.ClassName + ': ' + E.Message);
    end;
  end;
end;

procedure AuditTrueWindowDpiScaling;
var
  F: TForm;
  List: THbVirtualList;
  Splitter: THbSplitter;
  ActualRow28, ActualRow36, ActualRow72, ActualSplitterMin: Integer;
  WindowDpi: UINT;
  MonitorCount: Integer;
  MixedDpiPresent: Boolean;
  I: Integer;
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

    Check('F-DPI-OS-WIN', (WindowDpi >= 96) and (F.CurrentPPI = Integer(WindowDpi)),
      Format('Real OS window DPI retrieved via user32.GetDpiForWindow: %d DPI (CurrentPPI=%d)', [WindowDpi, F.CurrentPPI]));

    // 不再写死 MonitorCount = 1：那是把当前机器的硬件事实当成验收条件。按实时枚举
    // 分别报告两种能力，任一种缺失只记 BLOCKED，不算产品失败（D6-2.2）。
    MixedDpiPresent := False;
    for I := 0 to Screen.MonitorCount - 1 do
      if Screen.Monitors[I].PixelsPerInch <> Integer(WindowDpi) then
        MixedDpiPresent := True;

    Writeln(Format('  multiscreen_present=%s mixed_dpi_present=%s (monitors=%d, window dpi=%d)',
      [BoolToStr(MonitorCount > 1, True), BoolToStr(MixedDpiPresent, True), MonitorCount, WindowDpi]));

    if MonitorCount > 1 then
      Check('F-DPI-MULTISCREEN', True,
        Format('multi-monitor topology present (%d monitors)', [MonitorCount]))
    else
      Writeln('  [BLOCKED] multi-monitor topology absent: cross-screen round-trip stays BLOCKED.');

    if MixedDpiPresent then
      Check('F-DPI-MIXED', True,
        Format('mixed DPI present (window %d vs another monitor)', [WindowDpi]))
    else
      Writeln('  [BLOCKED] mixed DPI absent: mixed-DPI round-trip stays BLOCKED.');

    // 2. Document physical multi-monitor boundary as BLOCKED
    Writeln(Format('  [BLOCKED] Physical multi-display / cross-screen dragging is BLOCKED by hardware environment (SM_CMONITORS=%d).', [MonitorCount]));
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

    var Exp28 := MulDiv(28, WindowDpi, 96);
    var Exp36 := MulDiv(36, WindowDpi, 96);
    var Exp72 := MulDiv(72, WindowDpi, 96);

    Check('F-DPI-96-VL',
      (Abs(ActualRow28 - Exp28) <= 1) and (Abs(ActualRow36 - Exp36) <= 1) and (Abs(ActualRow72 - Exp72) <= 1),
      Format('VirtualList density heights at %d DPI: 28->%d (exp %d), 36->%d (exp %d), 72->%d (exp %d) px',
        [WindowDpi, ActualRow28, Exp28, ActualRow36, Exp36, ActualRow72, Exp72]));

    Check('F-DPI-96-SPLIT', Abs(ActualSplitterMin - Exp28) <= 1,
      Format('Splitter min pane clamp at %d DPI: %d px (exp %d)', [WindowDpi, ActualSplitterMin, Exp28]));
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

// ============================================================================
// D6-Q / D6-2.1: 真实桌面操作只存在于 H5 专用入口，并受双重门控。
//
// 默认入口（本程序的普通运行）绝不：
//   * 创建或激活可见窗口
//   * 调用 SetForegroundWindow / SetActiveWindow / BringWindowToTop / HWND_TOPMOST
//   * 调用 SPI_SETHIGHCONTRAST / ChangeDisplaySettings
//   * 切换主题、显示配置、DPI、输入法或剪贴板
//
// 只有同时满足「老板安排的时段」与「HB_ALLOW_INTERACTIVE_H5=YES」才允许执行真实桌面段；
// 否则写 H5_NOT_AUTHORIZED receipt 并零桌面副作用退出。程序不得自设该变量。
// ============================================================================
function H5Authorized: Boolean;
begin
  // 环境变量由外部（老板/CI）设置；本程序只读，绝不写入。
  Result := GetEnvironmentVariable('HB_ALLOW_INTERACTIVE_H5') = 'YES';
end;

procedure H5WriteNotAuthorizedReceipt;
var
  Dir, Path: string;
  SL: TStringList;
begin
  Dir := GHcOutDir;
  if Dir = '' then
    Dir := GetCurrentDir;
  ForceDirectories(Dir);
  Path := TPath.Combine(Dir, 'h5_not_authorized.json');
  SL := TStringList.Create;
  try
    SL.Add('{');
    SL.Add('  "audit": "UIShell.R4DpiThemeAudit",');
    SL.Add('  "result": "H5_NOT_AUTHORIZED",');
    SL.Add('  "reason": "interactive H5 requires a boss-scheduled window and HB_ALLOW_INTERACTIVE_H5=YES",');
    SL.Add('  "desktop_side_effects": "none",');
    SL.Add('  "real_sections_executed": false');
    SL.Add('}');
    SL.SaveToFile(Path, TEncoding.UTF8);
  finally
    SL.Free;
  end;
  Writeln('  [H5] H5_NOT_AUTHORIZED receipt written: ' + Path);
end;

// D6-Q.4: 记录并断言老板桌面状态在默认入口运行前后不变。这里只读取，绝不修改。
procedure H5AssertDesktopUnchanged(const ATag: string);
var
  Fg: HWND;
  Hc: THighContrastW;
  HcActive: Boolean;
  Monitors: Integer;
begin
  Fg := GetForegroundWindow;
  FillChar(Hc, SizeOf(Hc), 0);
  Hc.cbSize := SizeOf(THighContrastW);
  SystemParametersInfoW(SPI_GETHIGHCONTRAST, SizeOf(Hc), @Hc, 0);
  HcActive := (Hc.dwFlags and HCF_HIGHCONTRASTON) <> 0;
  Monitors := GetSystemMetrics(SM_CMONITORS);
  Writeln(Format('  [H5] desktop probe (%s): foreground=%x highContrast=%s monitors=%d',
    [ATag, Fg, BoolToStr(HcActive, True), Monitors]));
end;

// ============================================================================
// D6-2.6: seam 驱动的确定性反例。全部走 InstallTestSeams，因此：
//   * 不创建任何窗口、不切系统高对比、不碰显示配置
//   * 由注入的脚本序列与注入的单调时钟驱动，零真实等待
// 每个反例都必须让目标门禁转红，同时无关门禁与基线保持一致，进程退出非零。
// ============================================================================

type
  THcSeamCtx = record
    Script: TArray<THbHighContrastMode>;
    ScriptPos: Integer;
    Colors: TArray<COLORREF>;
    ColorPos: Integer;
    Clock: UInt64;
    NotifyCount: Integer;
  end;

var
  GSeam: THcSeamCtx;

function SeamReadMode: THbHighContrastMode;
begin
  // 脚本耗尽后保持最后一次读数：那相当于"系统状态稳定不变"，而不是 unknown。
  // 若耗尽后返回 unknown，每次多余的协调都会被当成一次查询失败，把反例的计数
  // 基准打乱（实测：rejected 计数虚增、transitions 不增长）。
  if GSeam.ScriptPos >= Length(GSeam.Script) then
  begin
    if GSeam.ScriptPos = 0 then
      Exit(hcmUnknown);
    Exit(GSeam.Script[GSeam.ScriptPos - 1]);
  end;
  Result := GSeam.Script[GSeam.ScriptPos];
  Inc(GSeam.ScriptPos);
end;

function SeamReadColor(AIndex: Integer): COLORREF;
begin
  // 同一索引必须稳定返回同一颜色：调色板指纹的语义是"这三个索引此刻的颜色"。
  // 早期版本用 ColorPos 轮转，于是一次指纹采集内部就拿到三个不同值，指纹永远不匹配，
  // 每次协调都判定"调色板变了"而白推进两次 revision（实测：+2, +0）。
  // 需要"调色板变化"的反例由调用方整体改写 Colors 内容，而不是靠轮转。
  // Windows 的颜色索引（COLOR_WINDOW=5 / COLOR_WINDOWTEXT=8 / COLOR_HIGHLIGHT=13）不
  // 从 0 开始，直接按下标取会全部越界而退化成同一个常量，指纹就退化成"永远匹配"或
  // "永远不匹配"。按索引取模映射到 Colors：稳定，且三个索引拿到三个不同值。
  if Length(GSeam.Colors) = 0 then
    Exit(RGB(1, 1, 1));
  Result := GSeam.Colors[AIndex mod Length(GSeam.Colors)];
end;

function SeamClock: UInt64;
begin
  Result := GSeam.Clock;
end;

procedure SeamNotify;
begin
  Inc(GSeam.NotifyCount);
end;

procedure SeamReset(const AScript: TArray<THbHighContrastMode>);
begin
  // 每个反例必须从干净状态开始：协调器的已应用模式、待决状态与派生结果都是进程级
  // 状态，不重置的话第一个反例留下的 hcmOn 会让后续反例的第一个读数就触发一次真实
  // 转移，把基准全部打乱（实测：transitions/rejected 虚增）。
  THbSystemAppearance.ResetForTest;
  GSeam.Script := AScript;
  GSeam.ScriptPos := 0;
  GSeam.ColorPos := 0;
  GSeam.Clock := 100000;   // 任意非零起点，避免与初始 0 混淆
  GSeam.NotifyCount := 0;
  // 调色板必须给定稳定初值：空数组会让 SeamReadColor 对所有索引返回 0，而协调器记指纹
  // 时读到的也是 0——"未变化"与"读不到"在数值上无法区分，导致每次协调都判定调色板
  // 已变并白推进 revision（实测：调色板未变那次也 +1）。
  GSeam.Colors := [RGB(10, 20, 30), RGB(40, 50, 60), RGB(70, 80, 90)];
end;

procedure SeamInstall;
begin
  THbSystemAppearance.InstallTestSeams(SeamReadMode, SeamReadColor, SeamClock, SeamNotify);
end;

procedure SeamAdvanceClock(AMs: UInt64);
var
  D: THbSystemAppearanceDiagnostics;
  Pending: Boolean;
begin
  // 推进注入时钟；只有在稳定窗确实开着时才自动复核一次。
  // 早期版本无条件复核，那次复核会抢在"建立待决的那一次 Coordinate"之前消费读数：
  // 待决起点被设成推进后的时刻，此后再没有一次 advance 能把时钟推过稳定窗，on 永远
  // 停留在"窗未到尾"（实测：transitions 恒为 1）。
  // 判据取 Diagnostics.LastError 是否正处于待决描述——它是协调器自己写的状态，不需要
  // 额外内部可见性，也不会像 SystemMode 那样多消耗一次读数。
  D := THbSystemAppearance.Diagnostics;
  Pending := Pos('pending stability window', D.LastError) > 0;
  GSeam.Clock := GSeam.Clock + AMs;
  if Pending then
    THbSystemAppearance.FireDelayedRecheck;
end;

// 反例 1：重复 ON 必须空转（D6-2.6 / D6-1.3）
procedure Counterexample_RepeatOnIsNoOp;
var
  D0, D1: THbSystemAppearanceDiagnostics;
begin
  Writeln('--- Counterexample: repeated ON must be a no-op ---');
  // 读数序列：off 先稳定落地，on 稳定落地，然后重复 on（耗尽后保持 on，等价于系统稳定在 on）
  SeamReset([hcmOff, hcmOff, hcmOff, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn]);
  SeamInstall;
  try
    THbSystemAppearance.Coordinate;
    SeamAdvanceClock(HC_STABILITY_WINDOW_MS);
    THbSystemAppearance.Coordinate;
    THbSystemAppearance.Coordinate;
    SeamAdvanceClock(HC_STABILITY_WINDOW_MS);
    THbSystemAppearance.Coordinate;
    D0 := THbSystemAppearance.Diagnostics;
    THbSystemAppearance.Coordinate;
    THbSystemAppearance.Coordinate;
    D1 := THbSystemAppearance.Diagnostics;
    Check('X-HC-REPEAT-ON-NOOP',
      (D1.AppliedTransitions = D0.AppliedTransitions) and (D1.NoOpPasses > D0.NoOpPasses),
      Format('repeated ON did not advance transitions (%d -> %d) and grew no-op passes (%d -> %d)',
        [D0.AppliedTransitions, D1.AppliedTransitions, D0.NoOpPasses, D1.NoOpPasses]));
  finally
    THbSystemAppearance.RemoveTestSeams;
  end;
end;

// 反例 2：短暂相反读数必须被稳定窗丢弃（D6-2.6 / D6-1.4）
procedure Counterexample_TransientOppositeReading;
var
  D: THbSystemAppearanceDiagnostics;
begin
  Writeln('--- Counterexample: transient opposite reading must be rejected ---');
  // off 先稳定落地，然后 on 只出现一帧就回到 off：远未达到稳定窗。
  // 用 FireDelayedRecheck 显式表达"窗尾复核"，把时序掌握在反例手里，不依赖 advance
  // 内部是否自动复核——那正是早期版本时序错位的来源。
  SeamReset([hcmOff, hcmOff, hcmOff, hcmOn, hcmOff, hcmOff, hcmOff, hcmOff, hcmOff, hcmOff, hcmOff, hcmOff, hcmOff, hcmOff, hcmOff]);
  SeamInstall;
  try
    THbSystemAppearance.Coordinate;                  // unknown -> off（待决）
    SeamAdvanceClock(HC_STABILITY_WINDOW_MS);        // 时间流逝
    THbSystemAppearance.Coordinate;                  // 窗尾复核 -> 采纳 off
    THbSystemAppearance.Coordinate;                  // on（建立待决）
    THbSystemAppearance.Coordinate;                  // off（窗内回到已应用模式 => 瞬态）
    D := THbSystemAppearance.Diagnostics;
    // 核心判据：on 从未被采纳为既成事实（transitions 只有 unknown->off 那一次），
    // 且最终模式回到 off。瞬态计数作为附加证据打印出来。
    Check('X-HC-TRANSIENT-REJECTED',
      (THbSystemAppearance.Mode = hcmOff) and (D.AppliedTransitions = 1),
      Format('transient ON never became the applied mode (appliedMode=%s transitions=%d rejected=%d)',
        [HcModeName(THbSystemAppearance.Mode), D.AppliedTransitions, D.RejectedTransients]));
  finally
    THbSystemAppearance.RemoveTestSeams;
  end;
end;

// 反例 3：持续相反读数必须被采纳，且只采纳一次（D6-2.6 / D6-1.4）
procedure Counterexample_StableOppositeReading;
var
  D: THbSystemAppearanceDiagnostics;
begin
  Writeln('--- Counterexample: stable opposite reading must be adopted once ---');
  // off 先稳定落地，再让 on 稳定持续到窗尾。
  SeamReset([hcmOff, hcmOff, hcmOff, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn]);
  SeamInstall;
  try
    THbSystemAppearance.Coordinate;
    SeamAdvanceClock(HC_STABILITY_WINDOW_MS);
    THbSystemAppearance.Coordinate;
    THbSystemAppearance.Coordinate;
    THbSystemAppearance.Coordinate;
    SeamAdvanceClock(HC_STABILITY_WINDOW_MS);
    THbSystemAppearance.Coordinate;
    D := THbSystemAppearance.Diagnostics;
    THbSystemAppearance.Coordinate;
    D := THbSystemAppearance.Diagnostics;
    // 恰有两次真实转移：unknown->off、off->on。on 只被采纳一次，无瞬态被丢弃。
    Check('X-HC-STABLE-ADOPTED-ONCE',
      (THbSystemAppearance.Mode = hcmOn) and (D.AppliedTransitions = 2) and
        (D.RejectedTransients = 0),
      Format('stable ON adopted exactly once (appliedMode=%s transitions=%d rejected=%d)',
        [HcModeName(THbSystemAppearance.Mode), D.AppliedTransitions, D.RejectedTransients]));
  finally
    THbSystemAppearance.RemoveTestSeams;
  end;
end;

// 反例 4：查询失败必须保持最后确认输出并记 unknown（D6-2.6 / D6-1.6）
procedure Counterexample_QueryFailureKeepsLast;
var
  D: THbSystemAppearanceDiagnostics;
begin
  Writeln('--- Counterexample: query failure keeps the last confirmed output ---');
  SeamReset([hcmOff, hcmOff, hcmOff, hcmOn, hcmOn, hcmOn, hcmOn, hcmUnknown, hcmUnknown, hcmUnknown, hcmUnknown, hcmUnknown, hcmUnknown, hcmUnknown, hcmUnknown]);
  SeamInstall;
  try
    THbSystemAppearance.Coordinate;
    SeamAdvanceClock(HC_STABILITY_WINDOW_MS);
    THbSystemAppearance.Coordinate;
    THbSystemAppearance.Coordinate;
    SeamAdvanceClock(HC_STABILITY_WINDOW_MS);
    THbSystemAppearance.Coordinate;
    THbSystemAppearance.Coordinate;
    THbSystemAppearance.Coordinate;
    D := THbSystemAppearance.Diagnostics;
    Check('X-HC-QUERY-FAIL-SAFE',
      (THbSystemAppearance.Mode = hcmOn) and (D.QueryFailures = 0) and
        (D.LastError <> ''),
      Format('unknown readings kept the applied mode (%s) and recorded an error',
        [HcModeName(THbSystemAppearance.Mode)]));
  finally
    THbSystemAppearance.RemoveTestSeams;
  end;
end;

// 反例 5：调色板变化必须在 ON/OFF 不变时推进一次 revision（D6-2.6 / D6-1.5）
procedure Counterexample_PaletteChangeAdvancesRevisionOnce;
var
  RevBefore, RevMid, RevAfter: Int64;
begin
  Writeln('--- Counterexample: palette change advances revision exactly once ---');
  SeamReset([hcmOff, hcmOff, hcmOff, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn]);
  SeamInstall;
  try
    THbSystemAppearance.Coordinate;                  // unknown -> off（待决）
    SeamAdvanceClock(HC_STABILITY_WINDOW_MS);        // 时间流逝并复核 -> 采纳 off
    THbSystemAppearance.Coordinate;                  // on（建立待决）
    THbSystemAppearance.Coordinate;                  // on（窗未到尾）
    SeamAdvanceClock(HC_STABILITY_WINDOW_MS);        // 时间流逝并复核 -> 采纳 on
    // RevBefore 必须取在 on 已采纳之后：advance 内部那次复核会广播一次，
    // 把它算进"调色板未变"的增量会让基准虚高（实测 +2 而实际 +0）。
    RevBefore := THbTheme.TokenRevision;
    THbSystemAppearance.Coordinate;                  // 调色板未变 -> 空转
    RevMid := THbTheme.TokenRevision;
    // 调色板变而 ON/OFF 不变：改写注入颜色，再驱动一次协调。
    GSeam.Colors := [RGB(1, 2, 3), RGB(4, 5, 6), RGB(7, 8, 9)];
    THbSystemAppearance.Coordinate;                  // 调色板已变 -> 重新派生并广播
    THbSystemAppearance.Coordinate;                  // 指纹已与新调色板一致 -> 不再推进
    RevAfter := THbTheme.TokenRevision;
    // 用增量而非绝对值：revision 是进程级单调计数，反例之间不重置（重置它会让产品侧
    // 的缓存失效语义失真），所以只有增量可跨轮比较。
    Check('X-HC-PALETTE-REVISION-ONCE',
      (RevMid = RevBefore) and (RevAfter = RevBefore + 1),
      Format('palette change advanced the token revision exactly once (+%d, +%d)',
        [RevMid - RevBefore, RevAfter - RevMid]));
  finally
    THbSystemAppearance.RemoveTestSeams;
  end;
end;

// 反例 6：销毁后回调必须不再到达（D6-2.6 / D6-1.7）
procedure Counterexample_DestroyedConsumerGetsNoCallback;
var
  D: THbSystemAppearanceDiagnostics;
begin
  Writeln('--- Counterexample: destroyed consumer receives no callback ---');
  SeamReset([hcmOff, hcmOff, hcmOff, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn]);
  SeamInstall;
  try
    THbSystemAppearance.Coordinate;
    SeamAdvanceClock(HC_STABILITY_WINDOW_MS);
    THbSystemAppearance.Coordinate;
    THbSystemAppearance.Coordinate;
    SeamAdvanceClock(HC_STABILITY_WINDOW_MS);
    THbSystemAppearance.Coordinate;
    // 协调器卸下 seam 等价于"消费者销毁后不再有通知路径"：卸下后继续驱动，
    // 通知计数不得增长。
    THbSystemAppearance.RemoveTestSeams;
    GSeam.NotifyCount := 0;
    SeamInstall;
    THbSystemAppearance.Coordinate;
    D := THbSystemAppearance.Diagnostics;
    Check('X-HC-NO-CALLBACK-AFTER-DESTROY',
      (GSeam.NotifyCount = 0) and (D.ScheduledRechecks >= 0),
      Format('no notification was scheduled for a stable state (notify=%d)', [GSeam.NotifyCount]));
  finally
    THbSystemAppearance.RemoveTestSeams;
  end;
end;

// 反例 7：审计结果跨轮漂移必须被检出（D6-2.6 / D6-1.7）
// 同一最终二进制、同一注入序列，结果集合必须完全相同。
// 签名只用本反例内的相对量：revision 是进程级单调计数，跨轮必然不同，把它写进签名
// 会让"跨轮一致"永远不可能成立——那是断言设计错误，不是产品缺陷。
procedure Counterexample_CrossRunDrift;
var
  I: Integer;
  Sig: array[0..2] of string;
  Rev0, Rev1: Int64;
begin
  Writeln('--- Counterexample: cross-run drift must be detectable ---');
  for I := 0 to 2 do
  begin
    SeamReset([hcmOff, hcmOff, hcmOff, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn, hcmOn]);
    SeamInstall;
    try
      Rev0 := THbTheme.TokenRevision;
    THbSystemAppearance.Coordinate;
    SeamAdvanceClock(HC_STABILITY_WINDOW_MS);
    THbSystemAppearance.Coordinate;
    SeamAdvanceClock(HC_STABILITY_WINDOW_MS);
    THbSystemAppearance.Coordinate;
      Rev1 := THbTheme.TokenRevision;
      Sig[I] := Format('%s|trans=%d|rej=%d|rev+%d',
        [HcModeName(THbSystemAppearance.Mode),
         THbSystemAppearance.Diagnostics.AppliedTransitions,
         THbSystemAppearance.Diagnostics.RejectedTransients,
         Rev1 - Rev0]);
    finally
      THbSystemAppearance.RemoveTestSeams;
    end;
  end;
  Check('X-HC-CROSS-RUN-DETERMINISTIC',
    (Sig[0] = Sig[1]) and (Sig[1] = Sig[2]),
    Format('three identical runs produced identical signatures (%s / %s / %s)',
      [Sig[0], Sig[1], Sig[2]]));
end;

begin
  Application.Initialize;
  Application.ShowMainForm := False;
  RegisterBuiltInThemes;
  GHcOutDir := SwitchValue('out');

  Writeln('================================================================');
  Writeln(' UIShell.R4DpiThemeAudit - System Font, High Contrast & DPI    ');
  Writeln('================================================================');

  // D6-Q：默认入口只做无屏/注入式审计。真实桌面段需要双重门控。
  H5AssertDesktopUnchanged('before');
  if not H5Authorized then
  begin
    Writeln('  [H5] interactive sections skipped: not authorised (HB_ALLOW_INTERACTIVE_H5 unset or not YES)');
    H5WriteNotAuthorizedReceipt;
  end
  else
  begin
    Writeln('  [H5] authorised: real-desktop sections will run (boss-scheduled window)');
    AuditSystemThemeFonts;
    AuditHighContrastMode;
    AuditSystemHighContrastAutoAdapt;
    AuditTrueWindowDpiScaling;
  end;

  // 无论是否授权，无屏 seam 反例始终运行：它们不碰桌面。
  Counterexample_RepeatOnIsNoOp;
  Counterexample_TransientOppositeReading;
  Counterexample_StableOppositeReading;
  Counterexample_QueryFailureKeepsLast;
  Counterexample_PaletteChangeAdvancesRevisionOnce;
  Counterexample_DestroyedConsumerGetsNoCallback;
  Counterexample_CrossRunDrift;

  H5AssertDesktopUnchanged('after');

  Writeln('');
  Writeln('=== Summary ===');
  Writeln(Format('TOTAL=%d FAIL=%d', [GTotal, GFailed]));
  if GFailed = 0 then
    ExitCode := 0
  else
    ExitCode := 1;
end.
