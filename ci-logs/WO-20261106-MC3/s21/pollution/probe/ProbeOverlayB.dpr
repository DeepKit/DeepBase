program ProbeOverlayB;
{$APPTYPE CONSOLE}
// A-1 四格探针 / 探针 B = 新式（工作树 blob 185c2592，外部写入者 23:23 直写主树）
// 对应 TColor(-$F0) 与 TColor(-$40) 的写法（此处取 :248 那处做代表）。
// 与 A 唯一差异就是赋值表达式；其余逐字相同。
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
  Overlay := TColor(-$F0);
  Writeln('ASSIGN=OK');
  Writeln('OVERLAY_HEX=', IntToHex(Cardinal(Overlay), 8));
end.
