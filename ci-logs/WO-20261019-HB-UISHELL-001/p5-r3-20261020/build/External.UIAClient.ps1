param([string]$HandleFile)
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$nativeHandle=[IntPtr]::new([long](Get-Content -LiteralPath $HandleFile -Raw).Trim([char]0xFEFF).Trim())
$element=[System.Windows.Automation.AutomationElement]::FromHandle($nativeHandle)
$pattern=$null
$available=$element.TryGetCurrentPattern([System.Windows.Automation.GridPattern]::Pattern,[ref]$pattern)
$result=[ordered]@{Handle=$nativeHandle.ToInt64();ClassName=$element.Current.ClassName;ControlType=$element.Current.ControlType.ProgrammaticName;IsOffscreen=$element.Current.IsOffscreen;GridPatternAvailable=$available}
try {
 if(-not $available){throw 'No GridPattern'}
 $grid=[System.Windows.Automation.GridPattern]$pattern
 $result.RowCount=$grid.Current.RowCount
 $cell=$grid.GetItem(0,0)
 $value=[System.Windows.Automation.ValuePattern]$cell.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
 $result.ValueBefore=$value.Current.Value
 $value.SetValue('EXTERNAL_UIA_FIXTURE')
 $result.ValueAfter=$value.Current.Value
 $ok=($result.RowCount -eq 3 -and $result.ValueAfter -eq 'EXTERNAL_UIA_FIXTURE')
} catch { $result.Error=$_.Exception.Message; $ok=$false }
$result | ConvertTo-Json -Depth 4
if($ok){exit 0}else{exit 1}
