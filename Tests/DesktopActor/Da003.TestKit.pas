unit Da003.TestKit;

{ Da003 共享测试工具 (WO-20261216-DA-003-甲 任务2/任务3)

  仅放 CLI 机测与 HyperV 真窗门禁都需要的最小公共件：UTC ISO 时间。
  假件 Pin 全局变量留在 Da003.WebDomAndStressTests.dpr 内部
  （TFakeDevice/TFakeWebDomExecutor 为 TInterfacedObject：接口引用归零自毁，
  机测用局部 var + Pin 过程钉住引用，不得手动 .Free）。}

interface

uses
  System.SysUtils, System.DateUtils;

function Da003IsoNow: string;
function Da003IsoLater(ASecondsAhead: Int64): string;

implementation

function Da003IsoNow: string;
begin
  Result := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss',
    TTimeZone.Local.ToUniversalTime(Now));
end;

function Da003IsoLater(ASecondsAhead: Int64): string;
begin
  Result := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss',
    IncSecond(TTimeZone.Local.ToUniversalTime(Now), ASecondsAhead));
end;

end.
