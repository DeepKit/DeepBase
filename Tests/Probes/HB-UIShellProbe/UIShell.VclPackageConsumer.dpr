{ ============================================================================
  UIShell.VclPackageConsumer - Public Runtime Package Consumer Probe
  Consumes DeepBaseVCL runtime package (BPL/DCP), executes UIShell public
  control behaviors, and records loaded module path and SHA-256 hash.
  ============================================================================ }
program UIShellVclPackageConsumer;

{$APPTYPE CONSOLE}
{$WARN IMPLICIT_STRING_CAST OFF}

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Hash,
  System.UITypes,
  Vcl.Forms,
  Vcl.Controls,
  DeepBase.HB.Core,
  DeepBase.HB.VirtualList.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Grid,
  DeepBase.VCL.HB.VirtualList,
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
  Flush(Output);
end;

procedure RunConsumerTests;
var
  HMod: HMODULE;
  ModPathBuf: array[0..MAX_PATH] of Char;
  ModPath: string;
  ModHash: string;
  Grid: THbDataGrid;
  VL: THbVirtualList;
  Splitter: THbSplitter;
  DensityH: Integer;
  Contrast: Double;
begin
  Writeln('================================================================');
  Writeln(' UIShell.VclPackageConsumer - DeepBaseVCL Runtime Package Consumer');
  Writeln('================================================================');

  // 1. Verify DeepBaseVCL package is loaded in process memory
  HMod := GetModuleHandle('DeepBaseVCL.bpl');
  Check('C-PKG-01', HMod <> 0,
    Format('DeepBaseVCL.bpl loaded as dynamic runtime package; ModuleHandle=$%p', [Pointer(HMod)]));

  if HMod <> 0 then
  begin
    FillChar(ModPathBuf, SizeOf(ModPathBuf), 0);
    GetModuleFileName(HMod, ModPathBuf, MAX_PATH);
    ModPath := string(ModPathBuf);
    Check('C-PKG-02', FileExists(ModPath), 'Loaded module physical path verified: ' + ModPath);

    if FileExists(ModPath) then
    begin
      ModHash := THashSHA2.GetHashStringFromFile(ModPath);
      Check('C-PKG-03', Length(ModHash) = 64, 'Loaded module SHA-256 computed: ' + ModHash);
    end;
  end;

  // 2. Consume UIShell Control: THbDataGrid
  Grid := THbDataGrid.Create(nil);
  try
    Grid.RowCount := 15;
    Check('C-GRID-01', Grid.RowCount = 15,
      Format('THbDataGrid consumed from DeepBaseVCL package: RowCount=%d, ColCount=%d',
        [Grid.RowCount, Grid.Columns.Count]));
  finally
    Grid.Free;
  end;

  // 3. Consume UIShell Control: THbVirtualList
  VL := THbVirtualList.Create(nil);
  try
    VL.Density := ldComfort;
    DensityH := VL.RowHeight;
    Check('C-VL-01', DensityH = 72,
      Format('THbVirtualList consumed from DeepBaseVCL package: Density=ldComfort, RowHeight=%d px', [DensityH]));
  finally
    VL.Free;
  end;

  // 4. Consume UIShell Control: THbSplitter
  Splitter := THbSplitter.Create(nil);
  try
    Splitter.MinSectionDIP := 28.0;
    Check('C-SPLIT-01', Splitter.MinSectionDIP = 28.0,
      Format('THbSplitter consumed from DeepBaseVCL package: MinSectionDIP=%.1f DIP clamp', [Splitter.MinSectionDIP]));
  finally
    Splitter.Free;
  end;

  // 5. Consume UIShell Theme Service function
  Contrast := CalculateContrastRatio(TAlphaColors.Black, TAlphaColors.White);
  Check('C-THEME-01', Contrast > 20.0,
    Format('DeepBase.VCL.HB.Theme service consumed from DeepBaseVCL package: Contrast Black/White=%.2f:1', [Contrast]));

  Writeln('');
  Writeln('=== Summary ===');
  Writeln(Format('TOTAL=%d FAIL=%d', [GTotal, GFailed]));
end;

begin
  try
    RunConsumerTests;
  except
    on E: Exception do
    begin
      Writeln('[ERROR] Fatal exception: ', E.ClassName, ': ', E.Message);
      Inc(GFailed);
    end;
  end;
  Halt(GFailed);
end.
