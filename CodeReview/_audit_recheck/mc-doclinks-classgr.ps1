$docs = @(
  'docs/ui/work-orders/WO-20261004-MC-甲-CLASSG-R-漏改类G与零断言死用例收尾.md',
  'docs/ui/work-orders/00-主控派单总表.md'
)
$fail = 0
foreach ($d in $docs) {
  & 'Scripts/check_doc_links.ps1' -Path $d | Out-Null
  # 注意：被调者是 .ps1 时 $LASTEXITCODE 不填，必须用 $?
  $ok = $?
  $ec = if ($ok) { 0 } else { 1 }
  Write-Output ("dl {0} OK={1}" -f $d, $ok)
  if ($ec -ne 0) { $fail++ }
}
$gates = @(
  '09_工程脚本/eol-gate/check_eol.js',
  '09_工程脚本/encoding-gate/check_pas_encoding.js',
  '09_工程脚本/mojibake-gate/check_mojibake.js',
  '09_工程脚本/evidence-encoding-gate/check_evidence_encoding.js'
)
foreach ($g in $gates) {
  & node $g > $null 2>&1
  $ec = $LASTEXITCODE
  Write-Output ("gate {0} EXIT={1}" -f (Split-Path $g -Leaf), $ec)
  if ($ec -ne 0) { $fail++ }
}
Write-Output ("TOTAL_FAIL={0}" -f $fail)
exit $fail
