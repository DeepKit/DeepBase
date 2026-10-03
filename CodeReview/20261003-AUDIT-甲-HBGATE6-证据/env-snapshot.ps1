$Evid = 'D:\_ProgData\DeepBase-1003\wt-hbgate6\CodeReview\20261003-AUDIT-甲-HBGATE6-证据'
$Tree = 'D:\_ProgData\DeepBase-1003\wt-hbgate6'
$out = @()
$out += 'WO-20261003-MC-甲-HBGATE6 环境快照'
$out += "captured_local=$(Get-Date -Format o)"
$out += "captured_utc=$((Get-Date).ToUniversalTime().ToString('o'))"
$out += "tree=$Tree"
$out += "branch=$(git -C $Tree rev-parse --abbrev-ref HEAD)"
$out += "head=$(git -C $Tree rev-parse HEAD)"
$out += '--- worktree status ---'
$out += (git -C $Tree status --short | Out-String)
$out += '--- CPU ---'
$out += (Get-CimInstance Win32_Processor | Select-Object Name, NumberOfCores, NumberOfLogicalProcessors, MaxClockSpeed | Format-List | Out-String)
$out += '--- RAM (KB) ---'
$out += (Get-CimInstance Win32_OperatingSystem | Select-Object TotalVisibleMemorySize, FreePhysicalMemory, LastBootUpTime | Format-List | Out-String)
$out += '--- session / interactive ---'
$out += "UserInteractive=$([Environment]::UserInteractive)"
$out += "SessionId=$((Get-Process -Id $PID).SessionId)"
$out += "user=$env:USERNAME computername=$env:COMPUTERNAME"
$out += "explorer_count=$((Get-Process -Name explorer -ErrorAction SilentlyContinue | Measure-Object).Count)"
$out += '--- process GDI/USER census ---'
$procs = Get-Process | ForEach-Object {
  $g = $null; $u = $null
  try { $g = [int]$_.GDIObjects } catch { $g = $null }
  try { $u = [int]$_.UserObjects } catch { $u = $null }
  [pscustomobject]@{ Name = $_.Name; Id = $_.Id; WSMB = [math]::Round($_.WorkingSet64 / 1MB, 1); GDI = $g; USER = $u }
}
$out += "total_processes=$($procs.Count)"
$out += ($procs | Sort-Object GDI -Descending | Select-Object -First 15 | Format-Table -AutoSize | Out-String)
$out += ($procs | Sort-Object USER -Descending | Select-Object -First 15 | Format-Table -AutoSize | Out-String)
$out += '--- dcc64 ---'
$out += (Get-Item 'D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe' | Select-Object FullName, Length, LastWriteTime | Format-List | Out-String)
$out | Set-Content -LiteralPath (Join-Path $Evid '00-环境快照.txt') -Encoding UTF8
Write-Host 'snapshot written'
