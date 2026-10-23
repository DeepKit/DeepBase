$ErrorActionPreference = 'Continue'
$RsVars = 'C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat'
$Bds    = 'C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\bds.exe'
$Dproj  = 'D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-20261023\build\w64test\W64Probe.dproj'
$OutExe = 'D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-20261023\build\w64test\out\W64Probe.exe'
$ErrFile= 'D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-20261023\build\w64test\W64Probe.err'

# Import rsvars environment into this PowerShell session
cmd /c "call `"$RsVars`" && set" | ForEach-Object {
    if ($_ -match '^([^=]+)=(.*)$') { Set-Item -Path "env:$($matches[1])" -Value $matches[2] }
}
Write-Host "BDS env = $env:BDS"

# Kill any stale bds
Get-Process bds -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Remove-Item $OutExe,$ErrFile -Force -ErrorAction SilentlyContinue

$argList = @('-b', "`"$Dproj`"", '-ns')
Write-Host "Launching: $Bds $($argList -join ' ')"
$proc = Start-Process -FilePath $Bds -ArgumentList $argList -PassThru -WindowStyle Hidden

$deadline = (Get-Date).AddSeconds(150)
$result = 'TIMEOUT'
while ((Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 1500
    if (Test-Path $ErrFile) {
        $txt = Get-Content $ErrFile -Raw -ErrorAction SilentlyContinue
        if ($txt -match 'Success|Error|Fatal') {
            if ($txt -match 'Success') { $result = 'BUILD_SUCCESS' } else { $result = 'BUILD_FAIL' }
            break
        }
    }
    if (Test-Path $OutExe) { $result = 'EXE_PRESENT'; break }
    if ($proc.HasExited) { $result = "PROC_EXITED_$($proc.ExitCode)"; break }
}

Get-Process bds -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 500

Write-Host "RESULT=$result"
if (Test-Path $ErrFile) {
    Write-Host "----- .err content -----"
    Get-Content $ErrFile | ForEach-Object { Write-Host $_ }
    Write-Host "----- end .err -----"
}
if (Test-Path $OutExe) {
    $sz = (Get-Item $OutExe).Length
    Write-Host "EXE: $OutExe size=$sz"
} else {
    Write-Host "EXE: NOT PRODUCED"
}
