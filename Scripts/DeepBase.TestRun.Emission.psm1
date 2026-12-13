<#
.SYNOPSIS
    WO-20261212-030 GB1: 测试跑可归档/可归因的自检与排放（emission）逻辑。

.DESCRIPTION
    本模块承载 WO-20261212-030 GB1 的纯逻辑部分，供 Scripts/run_tests.ps1
    点用，并被 Tests/Test.RunnerEmission.pas（GB4）以只读方式反向观测：
      - New-TestRunId / Set-TestRunIdUnique：run_id 生成与追加前唯一性；
      - ConvertTo-TestRunManifestLine：manifest.jsonl 单行序列化（禁绝对路径）；
      - Get-TestRunSelfCheckVerdicts / Test-TestRunXmlTruncated：
        SILENT-TERMINATION / XML-TRUNCATED 两个自检判定（不并入通过数）；
      - Get-TestRunFailedCaseNames（WO-20261213-039 WP-C）：失败/Error 用例名提取，供收尾 [FAILED-CASE] 落日志；
      - Initialize-TestRunLock / Get-TestRunLockHolder / Remove-TestRunLock：
        开跑前检查 + 全程持锁 + 持锁者身份（PID/branch/HEAD/run_id）。

    约束：manifest JSON 行内不得出现已解析的绝对路径（见工单 §3.5-2）。
#>

Set-StrictMode -Version Latest

function Read-TestRunFileText {
    <#
    .SYNOPSIS
        读取本模块自身写出的无 BOM UTF-8 文本（lock/XML/manifest）。
    .DESCRIPTION
        Windows PowerShell 5.1 的 Get-Content 对无 BOM 文件按 ANSI(GBK) 解码，
        会把 run_id 里的中文（历史口径 "非CI"，WO-20261213-039 WP-B 起已改 ASCII "NONCI"）读成乱码，进而让持锁者身份比对失败、
        误报 LOCK-NOT-OWNED（WO-20261212-030 GB4 返修）。这里按 UTF-8 显式读取，
        同时对带/不带 BOM 两种情况都成立（BOM 由 [char]0xFEFF 显现，需剔除）。
    #>
    param([Parameter(Mandatory = $true)][string]$Path)
    $raw = [System.IO.File]::ReadAllText($Path, (New-Object System.Text.UTF8Encoding($false)))
    return $raw.TrimStart([char]0xFEFF)
}

function New-TestRunId {
    <#
    .SYNOPSIS
        生成 run_id：`yyyyMMdd-HHmmss-<模式>`（UTC+8，中国标准时间，工单 §3.5-1 口径）。
        时间戳取 UTC+8 以便与本机日志/证据目录时间对齐；入参 $Stamp 若为 UTC
        时间则先 +8 小时再格式化。$StampKind=Local 时按本地时间直接格式化
        （本机即 UTC+8）。模式为 CI 或 NONCI（纯 ASCII，WO-20261213-039 WP-B：中文段在 PS5.1 ANSI 读取/跨工具链下易乱码，run_id 只作机器标识），两种口径均带秒，避免同一分钟
        内斜杠型连续跑测只能靠 -rN 后缀区分的不便。
    .EXAMPLE
        20261212-133450-CI  /  20261212-133450-NONCI
    #>
    param(
        [switch]$CI,
        [datetime]$Stamp = [datetime]::UtcNow,
        [ValidateSet('Utc', 'Local')][string]$StampKind = 'Utc'
    )
    if ($StampKind -eq 'Utc') {
        $Stamp = $Stamp.ToUniversalTime().AddHours(8)
    }
    $mode = if ($CI) { 'CI' } else { 'NONCI' }
    return ('{0}-{1}' -f $Stamp.ToString('yyyyMMdd-HHmmss'), $mode)
}

function Set-TestRunIdUnique {
    <#
    .SYNOPSIS
        同一 run_id 落盘即视为唯一：若已在 manifest/XML 归档中存在，
        在重号前追加 `-r2`/`-r3`…，保证追加前不重号。
    #>
    param(
        [Parameter(Mandatory = $true)][string]$RunId,
        [string[]]$ExistingRunIds = @()
    )
    $taken = @{}
    foreach ($id in $ExistingRunIds) { if ($id) { $taken[$id] = $true } }
    if (-not $taken.ContainsKey($RunId)) { return $RunId }
    $n = 2
    while ($taken.ContainsKey(('{0}-r{1}' -f $RunId, $n))) { $n++ }
    return ('{0}-r{1}' -f $RunId, $n)
}

function Get-TestRunXmlFileName {
    <#
    .SYNOPSIS
        run_id 与 XML 文件名同源（工单 §3.5-1/2）：Unit 归档名为
        `UnitTestResults-<run_id>.xml`，run_id 形如 `20261212-1333-CI`。
        manifest 的 xml 字段即 `TestResults/<本文件名>`（相对路径，禁绝对路径）。
    #>
    param(
        [Parameter(Mandatory = $true)][string]$RunId,
        [Parameter(Mandatory = $true)][ValidateSet('Unit', 'Integration')][string]$Suite
    )
    if ($Suite -eq 'Unit') { return ('UnitTestResults-{0}.xml' -f $RunId) }
    return ('IntegrationTestResults-{0}.xml' -f $RunId)
}

function ConvertTo-TestRunManifestLine {
    <#
    .SYNOPSIS
        将一次跑测归档为 manifest.jsonl 的一行 JSON（Compress 单行）。
    .DESCRIPTION
        行内字段：run_id/start_utc/end_utc/script/mode/ci/platform/branch/head/
        dcu_clean/tests/passed/failed/errors/failures/ignored/skipped/runner_exit/
        xml/verdict/log（可选 has_timeout/has_refused）。xml 与 log 只允许
        仓库相对路径，script 只允许仓库相对路径；任何解析后的绝对路径一律
        不得写入（工单 §3.5-2）。runner_exit 与工单字段名一致，exit_code 为
        兼容别名（同值），两者并存时 runner_exit 优先。
    #>
    param(
        [Parameter(Mandatory = $true)][hashtable]$Entry,
        [string[]]$RelativeOnlyKeys = @('script', 'xml', 'log')
    )
    foreach ($k in $RelativeOnlyKeys) {
        if ($Entry.ContainsKey($k) -and $null -ne $Entry[$k] -and $Entry[$k]) {
            $value = [string]$Entry[$k]
            if ([System.IO.Path]::IsPathRooted($value)) {
                throw ("manifest field '{0}' must be repo-relative or a bare file name, got a rooted path" -f $k)
            }
        }
    }
    $ordered = [ordered]@{}
    foreach ($k in @('run_id', 'start_utc', 'end_utc', 'script', 'mode', 'ci', 'platform',
                     'branch', 'head', 'dcu_clean', 'tests', 'passed', 'failed', 'errors',
                     'failures', 'ignored', 'skipped', 'exit_code', 'runner_exit', 'xml', 'verdict',
                     'log', 'has_timeout', 'has_refused', 'log_stub', 'leaked', 'elapsed_s')) {
        if ($Entry.ContainsKey($k)) { $ordered[$k] = $Entry[$k] }
    }
    # 工单 §3.5-2 字段名为 runner_exit；exit_code 为兼容别名，二者同值并存。
    if ($ordered.Contains('runner_exit') -and -not $ordered.Contains('exit_code')) {
        $ordered['exit_code'] = $ordered['runner_exit']
    } elseif ($ordered.Contains('exit_code') -and -not $ordered.Contains('runner_exit')) {
        $ordered['runner_exit'] = $ordered['exit_code']
    }
    foreach ($k in $Entry.Keys) {
        if (-not $ordered.Contains($k)) { $ordered[$k] = $Entry[$k] }
    }
    return (ConvertTo-Json -InputObject $ordered -Compress -Depth 4)
}

function Add-TestRunManifestLine {
    <#
    .SYNOPSIS
        向 manifest.jsonl 追加一行（无 BOM UTF-8），文件不存在则先创建。
    .DESCRIPTION
        Windows PowerShell 5.1 的 `Add-Content -Encoding UTF8` 每次追加都写一个
        BOM，导致 manifest 中间嵌 BOM、查重/自检读取口径不一。这里统一用
        StreamWriter + UTF8Encoding($false)，pwsh 7 与 5.1 行为一致。
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Line
    )
    $dir = Split-Path -Path $Path -Parent
    if ($dir -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $sw = New-Object System.IO.StreamWriter($Path, $true, $utf8NoBom)
    try { $sw.WriteLine($Line) } finally { $sw.Dispose() }
}

function Test-TestRunXmlTruncated {
    <#
    .SYNOPSIS
        XML-TRUNCATED 判定：结尾缺少 `</TestResults>`，或 test-case 数少于门禁下限。
    #>
    param(
        [string]$Path,
        [int]$MinimumCaseCount = 1
    )
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return $true }
    $raw = Read-TestRunFileText -Path $Path
    # DUnitX NUnit 记 XML 根元素是 <test-results>（不是 <TestResults>）；
    # 用根元素名做闭合判定，避免把合法 XML 误判为截断。
    $rootTag = $null
    try {
        [xml]$doc = $raw
        if ($null -ne $doc -and $null -ne $doc.DocumentElement) {
            # 必须用 LocalName：PowerShell 的 XML 适配器会把 name 属性（如 name="DeepBaseTests"）
            # 暴露为 .Name，从而遮蔽 XmlElement.Name，导致闭合标签判定永远失败、误判 XML-TRUNCATED。
            $rootTag = $doc.DocumentElement.LocalName
        }
    } catch {
        return $true
    }
    if (-not $rootTag) { return $true }
    if ($raw -notmatch ("</{0}>\s*$" -f [regex]::Escape($rootTag))) { return $true }
    $caseCount = ([regex]::Matches($raw, '<test-case')).Count
    if ($caseCount -lt $MinimumCaseCount) { return $true }
    return $false
}

function Get-TestRunFailedCaseNames {
    <#
    .SYNOPSIS
        WO-20261213-039 WP-C：从归档 XML 逐行提取失败/Error 用例全名。

        DUnitX NUnit 记 XML 里失败用例为 `<test-case name="..." result="Failure">`
        或 result="Error"；本函数按行正则提取 name 属性并按出现顺序返回。
        不做 DOM 解析：增量重写中的 XML 可能未闭合，逐行提取与根元素闭合判定解耦。
        文件缺失返回空数组；Ignored 不是失败，不提取。
    #>
    param([string]$Path)
    $names = New-Object System.Collections.Generic.List[string]
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return $names.ToArray() }
    $raw = Read-TestRunFileText -Path $Path
    foreach ($m in [regex]::Matches($raw, '<test-case\s+name="([^"]+)"[^>]*?result="(Failure|Error)"')) {
        $names.Add($m.Groups[1].Value)
    }
    return $names.ToArray()
}

function Get-TestRunSelfCheckVerdicts {
    <#
    .SYNOPSIS
        返回自检判定序列（有序）。判定顺序（工单 §3.5-4）：
        SILENT-TERMINATION -> CONCURRENT-RUN-REFUSED -> XML-TRUNCATED -> 产品失败统计。
    .DESCRIPTION
        自检判定为环境/归因失败，不并入测试通过数：
          SILENT-TERMINATION      ：退出码非 0，或退出码 0 但测试数 < MinimumTests
                                    且未打印 TIMEOUT:/REFUSED；
          CONCURRENT-RUN-REFUSED  ：开跑前持锁检查拒绝（持锁者为另一活跃跑）；
          XML-TRUNCATED           ：XML 结尾缺 </TestResults> 或 test-case 数低于下限。
    #>
    param(
        [int]$ExitCode = 0,
        [int]$TestsFound = 0,
        [int]$MinimumTests = 1,
        [bool]$HasTimeout = $false,
        [bool]$HasConcurrentRefusal = $false,
        [bool]$XmlTruncated = $false,
        [int]$ProductFailures = 0
    )
    $verdicts = New-Object System.Collections.Generic.List[string]

    $silent = $false
    # SILENT-TERMINATION 仅指"退出码非 0 且未打印失败统计"（如 AV / 进程被强杀），
    # 有真实失败计数（ProductFailures > 0）的一律按产品失败归因，不重复计入环境/归因失败。
    if ($ExitCode -ne 0 -and $ProductFailures -le 0 -and (-not $HasTimeout) -and (-not $HasConcurrentRefusal)) {
        $silent = $true
    }
    elseif ($ExitCode -eq 0 -and $TestsFound -lt $MinimumTests -and (-not $HasTimeout) -and (-not $HasConcurrentRefusal)) {
        $silent = $true
    }
    if ($silent) { $verdicts.Add('SILENT-TERMINATION') }
    if ($HasConcurrentRefusal) { $verdicts.Add('CONCURRENT-RUN-REFUSED') }
    if ($XmlTruncated) { $verdicts.Add('XML-TRUNCATED') }
    if ($ProductFailures -gt 0) { $verdicts.Add('PRODUCT-FAILURE') }
    return ,$verdicts
}

function Initialize-TestRunLock {
    <#
    .SYNOPSIS
        开跑前检查并全程持锁：写入持锁者身份（PID/branch/HEAD/run_id/start_utc）。
    .OUTPUTS
        @{ Acquired = 是否取得锁; Holder = 既有持锁者（拒绝时）; LockPath }
    #>
    param(
        [Parameter(Mandatory = $true)][string]$WitnessDir,
        [Parameter(Mandatory = $true)][string]$RunId,
        [string]$Branch = '',
        [string]$Head = '',
        [int]$Pid = $PID
    )
    $lockPath = Join-Path $WitnessDir 'run-tests.lock'
    if (-not (Test-Path -LiteralPath $WitnessDir)) {
        New-Item -ItemType Directory -Force -Path $WitnessDir | Out-Null
    }
    if (Test-Path -LiteralPath $lockPath) {
        $holder = Get-TestRunLockHolder -LockPath $lockPath
        if ($holder -and $holder.Alive) {
            return @{ Acquired = $false; Holder = $holder; LockPath = $lockPath }
        }
        if ($null -eq $holder) {
            Write-Host ("STALE-LOCK-RECLAIMED: unparseable lock file at {0} (reclaimed by run {1})" -f $lockPath, $RunId) -ForegroundColor Yellow
        } else {
            Write-Host ("STALE-LOCK-RECLAIMED: holder pid={0} run_id={1} branch={2} head={3} (pid not alive; reclaimed by run {4})" -f `
                $holder.pid, $holder.run_id, $holder.branch, $holder.head, $RunId) -ForegroundColor Yellow
        }
    }
    $entry = [ordered]@{
        pid       = $Pid
        run_id    = $RunId
        branch    = $Branch
        head      = $Head
        start_utc = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
    }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $sw = New-Object System.IO.StreamWriter($lockPath, $false, $utf8NoBom)
    try { $sw.Write((ConvertTo-Json -InputObject $entry -Compress)) } finally { $sw.Dispose() }
    return @{ Acquired = $true; Holder = $entry; LockPath = $lockPath }
}

function Get-TestRunLockHolder {
    <#
    .SYNOPSIS
        读取持锁者身份，并判断持锁进程是否存活（Alive）。
    #>
    param([Parameter(Mandatory = $true)][string]$LockPath)
    if (-not (Test-Path -LiteralPath $LockPath)) { return $null }
    try {
        $obj = (Read-TestRunFileText -Path $LockPath) | ConvertFrom-Json
    } catch {
        return $null
    }
    $pidValue = 0
    if ($null -ne $obj.pid) { $pidValue = [int]$obj.pid }
    $alive = $false
    if ($pidValue -gt 0) {
        $alive = $null -ne (Get-Process -Id $pidValue -ErrorAction SilentlyContinue)
    }
    return @{
        pid      = $pidValue
        run_id   = [string]$obj.run_id
        branch   = [string]$obj.branch
        head     = [string]$obj.head
        start_utc = [string]$obj.start_utc
        Alive    = $alive
    }
}

function Remove-TestRunLock {
    <#
    .SYNOPSIS
        释放本 run 持有的锁（仅当锁内 run_id/pid 与本 run 一致才删，避免误删他人锁）。
    #>
    param(
        [Parameter(Mandatory = $true)][string]$LockPath,
        [Parameter(Mandatory = $true)][string]$RunId,
        [int]$Pid = $PID
    )
    if (-not (Test-Path -LiteralPath $LockPath)) { return }
    $holder = Get-TestRunLockHolder -LockPath $LockPath
    if ($null -eq $holder) { return }
    if ($holder.run_id -ne $RunId -or $holder.pid -ne $Pid) {
        Write-Host ("LOCK-NOT-OWNED: refusing to remove lock held by pid={0} run_id={1} (ours pid={2} run_id={3})" -f `
            $holder.pid, $holder.run_id, $Pid, $RunId) -ForegroundColor Yellow
        return
    }
    Remove-Item -LiteralPath $LockPath -Force -ErrorAction SilentlyContinue
}

Export-ModuleMember -Function *
