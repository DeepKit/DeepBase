# Standalone Win64 build + static closure verification for DeepIndexSvc.exe
# Verifies BOTH .map unit list and PE import table contain ZERO:
#   Vcl.*, Indy / Id*, DeepBase.Commerce*, DeepBase.Everything*, DeepBase.FileWatcher
param(
    [string]$OutputDir = '',
    [string]$ReportPath = ''
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
if (-not $OutputDir) { $OutputDir = Join-Path $RepoRoot 'BuildOutput\index-service' }
if (-not $ReportPath) { $ReportPath = Join-Path $OutputDir 'static-closure-report.json' }
$DcuDir = Join-Path $OutputDir 'dcu64'
New-Item -ItemType Directory -Force -Path $OutputDir, $DcuDir | Out-Null

$BdsRoot = if ($env:BDS) { $env:BDS } else { 'D:\Program Files (x86)\Embarcadero\Studio\37.0' }
$Dcc64 = Join-Path $BdsRoot 'bin\dcc64.exe'
if (-not (Test-Path $Dcc64)) { throw "dcc64.exe not found: $Dcc64" }

$DprPath = Join-Path $RepoRoot 'Tools\IndexService\DeepIndexSvc.dpr'
$ExePath = Join-Path $OutputDir 'DeepIndexSvc.exe'
$MapPath = Join-Path $OutputDir 'DeepIndexSvc.map'

# Clean stale outputs for deterministic verification
Get-ChildItem -Path $DcuDir -Filter *.dcu -ErrorAction SilentlyContinue | Remove-Item -Force
Remove-Item -LiteralPath $ExePath, $MapPath -Force -ErrorAction SilentlyContinue

Write-Host "Checking UTF-8 BOM on DeepIndexSvc closure sources..."
& python -X utf8 (Join-Path $RepoRoot 'Scripts\check_pas_bom.py') `
    (Join-Path $RepoRoot 'Core\DeepBase.FS.IndexContract.pas') | Out-Null

Write-Host "Compiling DeepIndexSvc.dpr (Win64 Release + detailed .map)..."
$UnitPaths = (@(
    (Join-Path $RepoRoot 'Core'),
    (Join-Path $RepoRoot 'Features'),
    (Join-Path $RepoRoot 'Tools\IndexService')
) -join ';')
$CompileOut = & $Dcc64 -B -Q -GD "-U$UnitPaths" "-N0$DcuDir" "-E$OutputDir" "-LN$DcuDir" $DprPath 2>&1
$DccExit = $LASTEXITCODE
$CompileOut | ForEach-Object { Write-Host $_ }
if ($DccExit -ne 0) { throw "DeepIndexSvc compile failed (exit $DccExit)" }

$Warnings = @($CompileOut | Where-Object { $_ -match '\bWarning:\s*W\d+' })
if ($Warnings.Count -gt 0) {
    throw "DeepIndexSvc compile emitted $($Warnings.Count) warnings"
}
if (-not (Test-Path $ExePath)) { throw "Missing executable: $ExePath" }
if (-not (Test-Path $MapPath)) { throw "Missing linker map: $MapPath" }

# Inspect BOTH .map units and PE import directory using stdlib Python
$PyAudit = @'
import json, re, struct, sys

exe_path, map_path, report_path = sys.argv[1], sys.argv[2], sys.argv[3]
map_text = open(map_path, 'r', encoding='utf-8', errors='replace').read()

# Extract unit names from segment table lines (M=<unit>)
units = sorted(set(re.findall(r'\bM=([A-Za-z0-9_.]+)', map_text)))
bad_unit_patterns = [
    r'^Vcl\.',
    r'^Id[A-Z]',
    r'^Indy',
    r'^DeepBase\.Commerce',
    r'^DeepBase\.Everything',
    r'^DeepBase\.FileWatcher',
    r'^FMX\.',
]
unit_violations = []
for u in units:
    for pat in bad_unit_patterns:
        if re.search(pat, u):
            unit_violations.append({'unit': u, 'pattern': pat})

# Minimal PE64 import directory parser (zero third-party deps)
data = open(exe_path, 'rb').read()
pe_off = struct.unpack_from('<I', data, 0x3C)[0]
assert data[pe_off:pe_off+4] == b'PE\x00\x00'
num_sections = struct.unpack_from('<H', data, pe_off + 6)[0]
opt_size = struct.unpack_from('<H', data, pe_off + 20)[0]
opt_off = pe_off + 24
magic = struct.unpack_from('<H', data, opt_off)[0]
assert magic == 0x20B, f'Expected PE32+, got {hex(magic)}'
imp_rva, imp_size = struct.unpack_from('<II', data, opt_off + 120)
sec_off = opt_off + opt_size
sections = []
for i in range(num_sections):
    s = sec_off + i * 40
    vsize, vaddr, rsize, rptr = struct.unpack_from('<IIII', data, s + 8)
    sections.append((vaddr, max(vsize, rsize), rptr))

def rva_to_off(rva):
    for vaddr, span, rptr in sections:
        if vaddr <= rva < vaddr + span:
            return rptr + (rva - vaddr)
    return None

def read_cstr(off):
    end = data.find(b'\x00', off)
    return data[off:end].decode('ascii', errors='replace') if end >= 0 else ''

dlls = []
if imp_rva != 0:
    cur = rva_to_off(imp_rva)
    while cur is not None:
        ilt, ts, fwd, name_rva, iat = struct.unpack_from('<IIIII', data, cur)
        if name_rva == 0:
            break
        noff = rva_to_off(name_rva)
        if noff is not None:
            dlls.append(read_cstr(noff))
        cur += 20
dlls = sorted(set(dlls))
bad_dll_patterns = [r'vcl', r'indy', r'everything', r'gdiplus', r'wininet', r'winhttp', r'ws2_32']
dll_violations = []
for d in dlls:
    dl = d.lower()
    for pat in bad_dll_patterns:
        if re.search(pat, dl):
            dll_violations.append({'dll': d, 'pattern': pat})

report = {
    'ok': (len(unit_violations) == 0 and len(dll_violations) == 0),
    'exe_path': exe_path,
    'exe_bytes': len(data),
    'map_path': map_path,
    'unit_count': len(units),
    'units': units,
    'pe_imports': dlls,
    'unit_violations': unit_violations,
    'dll_violations': dll_violations,
}
with open(report_path, 'w', encoding='utf-8') as f:
    json.dump(report, f, indent=2)
print(f"CLOSURE_OK={report['ok']} UNITS={len(units)} DLLS={dlls} VIOLATIONS={len(unit_violations)+len(dll_violations)}")
sys.exit(0 if report['ok'] else 1)
'@

& python -X utf8 -c $PyAudit $ExePath $MapPath $ReportPath
if ($LASTEXITCODE -ne 0) {
    throw "Static closure audit failed! Inspect $ReportPath"
}
Write-Host "PASS: $ExePath built with 0 warnings and clean static closure ($ReportPath)."
