program ProbeOverlayA;
{$APPTYPE CONSOLE}
// A-1 四格探针 / 探针 A = 原式（HEAD blob c5ffc47d）
// 对应 ThirdParty/UI/DeepBase.UI.Themes.pas :248 与 :656 的原始写法。
// 本文件不含任何 {$R...} 指令，范围检查状态完全由 dcc64 命令行决定，
// 以便分别复现「门禁面」与「.dproj DCC_RangeChecking=true 面」。
uses
  System.SysUtils,
  System.UITypes;

var
  Overlay: TColor;
begin
  // 编译期自证：命令行开关到底有没有真的打开 {$R+}。
  // 若 ②a（-VR+）下仍打印 OFF，即证明 -VR+ 与范围检查无关。
  {$IFOPT R+}
  Writeln('COMPILER_RANGE_CHECK=ON');
  {$ELSE}
  Writeln('COMPILER_RANGE_CHECK=OFF');
  {$ENDIF}
  Overlay := $FFFFFF10;
  Writeln('ASSIGN=OK');
  Writeln('OVERLAY_HEX=', IntToHex(Cardinal(Overlay), 8));
end.
