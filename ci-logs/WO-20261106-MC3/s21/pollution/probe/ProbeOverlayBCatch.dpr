program ProbeOverlayBCatch;
{$APPTYPE CONSOLE}
// 补充探针（非主判据）：新式 + 异常捕获，作为 A 的对照。
uses
  System.SysUtils,
  System.UITypes;

var
  Overlay: TColor;
begin
  {$IFOPT R+}
  Writeln('COMPILER_RANGE_CHECK=ON');
  {$ELSE}
  Writeln('COMPILER_RANGE_CHECK=OFF');
  {$ENDIF}
  try
    Overlay := TColor(-$F0);
    Writeln('ASSIGN=OK OVERLAY_HEX=', IntToHex(Cardinal(Overlay), 8));
  except
    on E: Exception do
      Writeln('ASSIGN=EXCEPTION CLASS=', E.ClassName, ' MSG=', E.Message);
  end;
end.
