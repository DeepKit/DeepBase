{ ============================================================================
  test_vl_profile - Profiling Fixture for THbVirtualList
  Measures product work breakdown (Scroll, Repaint, GdiFlush) across 1000 frames.
  Outputs raw CSV samples and statistical summary.
  ============================================================================ }
program test_vl_profile;

{$APPTYPE CONSOLE}

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Diagnostics,
  System.Math,
  Vcl.Forms,
  Vcl.Controls,
  DeepBase.HB.Core,
  DeepBase.HB.VirtualList.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.VirtualList;

type
  TNoActivateForm = class(TForm)
  protected
    procedure CreateParams(var P: TCreateParams); override;
  end;

procedure TNoActivateForm.CreateParams(var P: TCreateParams);
begin
  inherited;
  P.ExStyle := P.ExStyle or WS_EX_NOACTIVATE or WS_EX_TOOLWINDOW;
end;

var
  Iterations: Integer = 1000;
  CsvPath: string = '';
  I: Integer;
  F: TNoActivateForm;
  List: THbVirtualList;
  SWScroll, SWPaint, SWGdi, SWTotal: TStopwatch;
  ScrollMs, PaintMs, GdiMs, WorkMs: Double;
  TotalWorkList: TArray<Double>;
  CsvLines: TStringList;
  Arg: string;
  Sum, MinV, MaxV, MeanV, P50V, P75V, P90V, P95V, P99V: Double;
begin
  for I := 1 to ParamCount do
  begin
    Arg := ParamStr(I);
    if Arg.StartsWith('--iterations=') then
      Iterations := StrToIntDef(Arg.Substring(13), 1000)
    else if Arg.StartsWith('--csv=') then
      CsvPath := Arg.Substring(6);
  end;

  if CsvPath = '' then
    CsvPath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'vl_profile_1000_samples.csv');

  Application.Initialize;
  Application.ShowMainForm := False;
  THbTheme.Initialize;

  Writeln('================================================================');
  Writeln(' test_vl_profile - THbVirtualList 1000 Frames Work Breakdown   ');
  Writeln('================================================================');
  Writeln('Iterations: ', Iterations);
  Writeln('Output CSV: ', CsvPath);

  SetLength(TotalWorkList, Iterations);
  CsvLines := TStringList.Create;
  try
    CsvLines.Add('frame_index,scroll_ms,repaint_ms,gdiflush_ms,total_work_ms');

    F := TNoActivateForm.CreateNew(nil);
    try
      F.SetBounds(50, 50, 600, 500);
      List := THbVirtualList.Create(F);
      List.Parent := F;
      List.Align := alClient;
      List.VirtualItemCount := 20000;
      List.Density := ldCompact;

      F.Show;
      ShowWindow(F.Handle, SW_SHOWNOACTIVATE);
      Application.ProcessMessages;

      // Warmup 10 frames
      for I := 1 to 10 do
      begin
        List.ScrollTo((I * 19) mod (20000 * 28 - 500));
        List.Repaint;
        GdiFlush;
      end;

      for I := 1 to Iterations do
      begin
        SWScroll := TStopwatch.StartNew;
        List.ScrollTo((I * 19) mod (20000 * 28 - 500));
        SWScroll.Stop;
        ScrollMs := SWScroll.Elapsed.TotalMilliseconds;

        SWPaint := TStopwatch.StartNew;
        List.Repaint;
        SWPaint.Stop;
        PaintMs := SWPaint.Elapsed.TotalMilliseconds;

        SWGdi := TStopwatch.StartNew;
        GdiFlush;
        SWGdi.Stop;
        GdiMs := SWGdi.Elapsed.TotalMilliseconds;

        WorkMs := ScrollMs + PaintMs + GdiMs;
        TotalWorkList[I - 1] := WorkMs;

        CsvLines.Add(Format('%d,%.4f,%.4f,%.4f,%.4f', [I, ScrollMs, PaintMs, GdiMs, WorkMs]));
      end;

      ForceDirectories(ExtractFilePath(CsvPath));
      CsvLines.SaveToFile(CsvPath, TEncoding.UTF8);
      Writeln('Saved ', Iterations, ' raw profiling samples to: ', CsvPath);
    finally
      F.Free;
    end;
  finally
    CsvLines.Free;
  end;

  // Compute stats on TotalWorkList
  for I := 0 to High(TotalWorkList) - 1 do
    for var J := I + 1 to High(TotalWorkList) do
      if TotalWorkList[J] < TotalWorkList[I] then
      begin
        var Tmp := TotalWorkList[I];
        TotalWorkList[I] := TotalWorkList[J];
        TotalWorkList[J] := Tmp;
      end;

  Sum := 0.0;
  MinV := TotalWorkList[0];
  MaxV := TotalWorkList[High(TotalWorkList)];
  for I := 0 to High(TotalWorkList) do
    Sum := Sum + TotalWorkList[I];
  MeanV := Sum / Length(TotalWorkList);
  P50V := TotalWorkList[Floor(0.50 * Length(TotalWorkList))];
  P75V := TotalWorkList[Floor(0.75 * Length(TotalWorkList))];
  P90V := TotalWorkList[Floor(0.90 * Length(TotalWorkList))];
  P95V := TotalWorkList[Floor(0.95 * Length(TotalWorkList))];
  P99V := TotalWorkList[Floor(0.99 * Length(TotalWorkList))];

  Writeln('');
  Writeln('--- Work Breakdown Statistical Summary ---');
  Writeln(Format('  Samples: %d frames', [Length(TotalWorkList)]));
  Writeln(Format('  Min:     %.4f ms', [MinV]));
  Writeln(Format('  Mean:    %.4f ms', [MeanV]));
  Writeln(Format('  P50:     %.4f ms', [P50V]));
  Writeln(Format('  P75:     %.4f ms', [P75V]));
  Writeln(Format('  P90:     %.4f ms', [P90V]));
  Writeln(Format('  P95:     %.4f ms', [P95V]));
  Writeln(Format('  P99:     %.4f ms', [P99V]));
  Writeln(Format('  Max:     %.4f ms', [MaxV]));
  Writeln('');
  Writeln('test_vl_profile finished successfully.');
  ExitCode := 0;
end.
