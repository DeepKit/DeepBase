program ProbeOverlayACatch;
{$APPTYPE CONSOLE}
// 补充探针（非主判据）：捕获并打印异常类名/消息，给出「运行期抛」的实文。
// 主判据仍以 ProbeOverlayA/B 的不捕获版为准。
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
    Overlay := $FFFFFF10;
    Writeln('ASSIGN=OK OVERLAY_HEX=', IntToHex(Cardinal(Overlay), 8));
  except
    on E: Exception do
      Writeln('ASSIGN=EXCEPTION CLASS=', E.ClassName, ' MSG=', E.Message);
  end;
end.
