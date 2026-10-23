{ ============================================================================
  DwmFlushBaseline - OS DWM Composition Boundary Characterization Tool
  Measures 1000 pure DwmFlush() iterations under high-resolution timer.
  Outputs raw CSV samples and statistical summary.
  ============================================================================ }
program DwmFlushBaseline;

{$APPTYPE CONSOLE}

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Diagnostics,
  System.Math;

function timeBeginPeriod(uPeriod: Cardinal): Cardinal; stdcall; external 'winmm.dll';
function timeEndPeriod(uPeriod: Cardinal): Cardinal; stdcall; external 'winmm.dll';
function DwmFlush: HRESULT; stdcall; external 'dwmapi.dll';

type
  TDoubleArray = TArray<Double>;

function Percentile(const AValues: TDoubleArray; APercent: Double): Double;
var
  Idx: Integer;
begin
  if Length(AValues) = 0 then Exit(0.0);
  Idx := Min(High(AValues), Max(0, Ceil(APercent * Length(AValues)) - 1));
  Result := AValues[Idx];
end;

procedure SortDoubles(var AValues: TDoubleArray);
var
  I, J: Integer;
  Temp: Double;
begin
  for I := 0 to High(AValues) - 1 do
    for J := I + 1 to High(AValues) do
      if AValues[J] < AValues[I] then
      begin
        Temp := AValues[I];
        AValues[I] := AValues[J];
        AValues[J] := Temp;
      end;
end;

var
  Iterations: Integer = 1000;
  CsvPath: string = '';
  I: Integer;
  SW: TStopwatch;
  Durations: TDoubleArray;
  Sorted: TDoubleArray;
  CsvLines: TStringList;
  Sum, MinV, MaxV, MeanV, P50V, P75V, P90V, P95V, P99V: Double;
  Arg: string;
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
    CsvPath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'dwm_flush_1000_samples.csv');

  Writeln('================================================================');
  Writeln(' DwmFlushBaseline - 1000 Pure DwmFlush() Hardware Characterization');
  Writeln('================================================================');
  Writeln('Iterations: ', Iterations);
  Writeln('Output CSV: ', CsvPath);

  timeBeginPeriod(1);
  try
    SetLength(Durations, Iterations);
    CsvLines := TStringList.Create;
    try
      CsvLines.Add('sample_index,dwm_flush_duration_ms');

      // Warmup 5 iterations
      for I := 1 to 5 do
        DwmFlush;

      for I := 1 to Iterations do
      begin
        SW := TStopwatch.StartNew;
        DwmFlush;
        SW.Stop;
        Durations[I - 1] := SW.Elapsed.TotalMilliseconds;
        CsvLines.Add(Format('%d,%.4f', [I, Durations[I - 1]]));
      end;

      ForceDirectories(ExtractFilePath(CsvPath));
      CsvLines.SaveToFile(CsvPath, TEncoding.UTF8);
      Writeln('Saved ', Iterations, ' raw samples to: ', CsvPath);
    finally
      CsvLines.Free;
    end;
  finally
    timeEndPeriod(1);
  end;

  Sorted := Copy(Durations);
  SortDoubles(Sorted);

  Sum := 0.0;
  MinV := Sorted[0];
  MaxV := Sorted[High(Sorted)];
  for I := 0 to High(Sorted) do
    Sum := Sum + Sorted[I];
  MeanV := Sum / Length(Sorted);
  P50V := Percentile(Sorted, 0.50);
  P75V := Percentile(Sorted, 0.75);
  P90V := Percentile(Sorted, 0.90);
  P95V := Percentile(Sorted, 0.95);
  P99V := Percentile(Sorted, 0.99);

  Writeln('');
  Writeln('--- Statistical Summary ---');
  Writeln(Format('  Count: %d samples', [Length(Sorted)]));
  Writeln(Format('  Min:   %.4f ms', [MinV]));
  Writeln(Format('  Mean:  %.4f ms', [MeanV]));
  Writeln(Format('  P50:   %.4f ms', [P50V]));
  Writeln(Format('  P75:   %.4f ms', [P75V]));
  Writeln(Format('  P90:   %.4f ms', [P90V]));
  Writeln(Format('  P95:   %.4f ms', [P95V]));
  Writeln(Format('  P99:   %.4f ms', [P99V]));
  Writeln(Format('  Max:   %.4f ms', [MaxV]));
  Writeln('');
  Writeln('DwmFlushBaseline finished successfully.');
  ExitCode := 0;
end.
