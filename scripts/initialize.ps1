# 首次初始化主入口。当前批次只有预览和只读预检，任何入口都不能启动写入步骤。
[CmdletBinding(DefaultParameterSetName='Interactive')]
param(
    [Parameter(ParameterSetName='Preview')][switch]$PreviewOnly,
    [Parameter(ParameterSetName='Check')][switch]$CheckOnly,
    [Parameter(ParameterSetName='Help')][switch]$Usage
)
$ErrorActionPreference = 'Stop'
# 中文提示集中在带编码标记的脚本中，避免无控制台时批处理误读中文。
if ($Usage) {
    Write-Host '请直接双击，或仅指定 --preview 预览、--check 只读预检。'
    exit 1
}
if (![Console]::IsOutputRedirected) { $Host.UI.RawUI.WindowTitle = '通用后台管理系统 - 首次初始化' }
$root = [IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))

# 项目概况开始。这里只读本地线索，不能仅凭配置或一份旧记录判断数据库归属。
function Get-ProjectOverview {
    $local = Test-Path -LiteralPath (Join-Path $root 'config\local.env')
    $runtime = Test-Path -LiteralPath (Join-Path $root 'runtime')
    $record = Join-Path $root 'runtime\initialization.json'
    $hasOverrides = $env:DB_USERNAME -or $env:DB_PASSWORD -or $env:JWT_SECRET -or
                    $env:MFA_MASTER_KEY -or $env:BARK_MASTER_KEY -or $env:REDIS_PASSWORD
    $overview = @{
        Fresh = $false
        Blocked = $false
        Description = ''
        Config = if ($local) { '已发现 config/local.env' } else { '未发现 config/local.env' }
    }
    if (!(Test-Path -LiteralPath $record)) {
        if ($local -or $hasOverrides) {
            $overview.Description = '检测到已有配置，尚无初始化记录。请保留原有配置和密钥。'
        } elseif ($runtime) {
            $overview.Description = '已有运行目录，缺少本机配置和初始化记录。请先核对原项目。'
            $overview.Blocked = $true
        } else {
            $overview.Description = '未发现本机配置或运行记录，按首次准备检查。尚未确认项目身份。'
            $overview.Fresh = $true
        }
        return $overview
    }

    # 记录格式沿用执行计划中的示例。只读状态和目录，不输出原文，也不跟随记录中的路径访问其他项目。
    try {
        $file = Get-Item -LiteralPath $record -Force
        if ($file.PSIsContainer -or $file.Length -gt 1MB) { throw '记录格式异常' }
        $json = [IO.File]::ReadAllText($record, [Text.UTF8Encoding]::new($false, $true))
        if (!$json.TrimStart().StartsWith('{')) { throw '记录应为单个对象' }
        $data = ConvertFrom-Json -InputObject $json
        foreach ($field in 'projectId','projectInstanceId','projectRoot','status') {
            if ($data.$field -isnot [string] -or [string]::IsNullOrWhiteSpace($data.$field)) { throw '记录不完整' }
        }
        if ($data.projectRoot -notmatch '^(?:[A-Za-z]:[\\/]|\\\\)') { throw '记录路径不完整' }
        if ([IO.Path]::GetFullPath($data.projectRoot).TrimEnd([char[]]'\/') -ne $root.TrimEnd([char[]]'\/')) {
            $overview.Description = '记录中的项目位置与当前目录不同，可能是复制或迁移。请先核对项目来源。'
            $overview.Blocked = $true
        } elseif ($data.status -ne 'completed') {
            $overview.Description = '已有初始化记录，未确认完成。请保留现场，核对上次执行结果。'
            $overview.Blocked = $true
        } elseif (!$local -and !$hasOverrides) {
            $overview.Description = '记录显示曾完成初始化，但本机配置缺失。请先找回原配置和密钥。'
            $overview.Blocked = $true
        } else {
            $overview.Description = '记录显示曾完成初始化，目录一致。当前资源仍待核实。'
        }
    } catch {
        $overview.Description = '无法读取或识别 runtime/initialization.json。请保留原文件，核对格式和权限。'
        $overview.Blocked = $true
    }
    return $overview
}
# 项目概况结束。

# 步骤接入开始。每个处理函数接收同一份项目概况，只返回一个步骤状态。详细检查项单独计数。
function Invoke-LocalInspection([hashtable]$Overview) {
    $report = @{ Fresh = $Overview.Fresh }
    $checker = Join-Path $PSScriptRoot 'check-environment.ps1'
    if (!(Test-Path -LiteralPath $checker -PathType Leaf)) {
        Write-Host '缺少 scripts/check-environment.ps1，请恢复同一版本的检查脚本。' -ForegroundColor Red
        return '失败'
    }
    & $checker -InitializationReport $report
    $counts = $report.Counts
    if (!$counts) { throw '缺少检查结果' }
    Write-Host ''
    Write-Host "预检明细    正常 $($counts['正常'])    提示 $($counts['提示'])    待准备 $($counts['待准备'])    已跳过 $($counts['已跳过'])    异常 $($counts['异常'])    未验 $($counts['未验'])"
    if ($counts['异常']) { return '失败' }
    if ($counts['未验']) { return '未验' }
    if ($counts['待准备']) { return '待准备' }
    return '已完成'
}

# 预览与执行共用同一张步骤表。接入新步骤时指定处理函数，正式写入还需单独开放确认流程。
$steps = @(
    @{ Name='检查项目文件和本机环境'; Phase='只检查'; Handler=${function:Invoke-LocalInspection} }
    @{ Name='识别项目身份和运行状态'; Phase='只检查' }
    @{ Name='检查端口和项目资源';     Phase='只检查' }
    @{ Name='准备公共运行工具';       Phase='正式写入' }
    @{ Name='准备独立 Conda 环境';    Phase='正式写入' }
    @{ Name='准备前后端项目依赖';     Phase='正式写入' }
    @{ Name='准备配置文件及安全密钥'; Phase='正式写入' }
    @{ Name='检查数据库版本';         Phase='只检查' }
    @{ Name='初始化或升级数据库';     Phase='正式写入' }
    @{ Name='准备 Redis 专属环境';    Phase='正式写入' }
    @{ Name='准备运行目录和状态记录'; Phase='正式写入' }
    @{ Name='执行最终环境检查';       Phase='只检查' }
)
for ($i = 0; $i -lt $steps.Count; $i++) {
    $steps[$i].Number = '[{0:00}/{1:00}]' -f ($i + 1), $steps.Count
}
# 步骤接入结束。

function Show-InitializationPlan([hashtable]$Overview) {
    Write-Host '============ 通用后台管理系统 · 首次初始化 ============' -ForegroundColor Cyan
    Write-Host "项目文件夹  $(Split-Path -Leaf $root)"
    Write-Host "项目目录    $root"
    Write-Host "本机配置    $($Overview.Config)"
    $color = if ($Overview.Blocked) { 'Red' } else { 'Yellow' }
    Write-Host "当前状态    $($Overview.Description)" -ForegroundColor $color
    Write-Host ''
    Write-Host '执行预览    T00-08-01 仅开放只读预检，正式写入未开放。' -ForegroundColor Cyan
    foreach ($step in $steps) {
        $state = if (!$step.Handler) { '未接入' } elseif ($step.Phase -ne '只检查') { '未开放' }
                 elseif ($Overview.Blocked) { '已阻止' } else { '待检查' }
        Write-Host "$($step.Number) [$state] $($step.Name)（$($step.Phase)）"
    }
    Write-Host '复用 T00-07 的本地检查，不连接 MySQL 或 Redis，不安装、不写入项目、不启停服务。'
}

# 执行流程开始。预览后才允许调用检查函数，取消或出现异常都不进入后续步骤。
function Invoke-Initialization {
    $overview = Get-ProjectOverview
    Show-InitializationPlan $overview
    if ($overview.Blocked) {
        Write-Host '已停止，未执行预检。请先核对上述项目记录，再重新打开。' -ForegroundColor Red
        return 1
    }
    if ($PreviewOnly) {
        Write-Host '仅显示计划，尚未执行预检。'
        return 0
    }
    if (!$CheckOnly) {
        do {
            $choice = Read-Host '输入 1 执行只读预检，输入 0 或直接回车取消'
            if (!$choice -or $choice -eq '0') {
                Write-Host '已取消，未执行预检。'
                return 4
            }
            if ($choice -ne '1') { Write-Host '请输入 1 或 0。' -ForegroundColor Yellow }
        } until ($choice -eq '1')
    }

    $totals = @{ '已完成'=0; '已复用'=0; '已跳过'=0; '待准备'=0; '未验'=0; '失败'=0; '未接入'=0 }
    foreach ($step in $steps) {
        if (!$step.Handler) { $totals['未接入']++; continue }
        if ($step.Phase -ne '只检查' -or $totals['失败']) { $totals['已跳过']++; continue }
        Write-Host ''
        Write-Host "$($step.Number) 正在$($step.Name)……" -ForegroundColor Cyan
        try {
            $state = & $step.Handler $overview
            if ($state -isnot [string] -or !$totals.ContainsKey($state)) { throw '步骤未返回有效结果' }
        } catch {
            Write-Host '步骤执行中断，请核对 scripts 目录中的检查脚本和访问权限。' -ForegroundColor Red
            $state = '失败'
        }
        $totals[$state]++
        Write-Host "$($step.Number) [$state] $($step.Name)"
    }
    Write-Host "步骤汇总    已完成 $($totals['已完成'])    已复用 $($totals['已复用'])    已跳过 $($totals['已跳过'])    待准备 $($totals['待准备'])    未验 $($totals['未验'])    失败 $($totals['失败'])    未接入 $($totals['未接入'])"
    Write-Host '本次仅做本机预检，未执行正式初始化。'
    if ($totals['失败']) { Write-Host '请先处理上方异常，再重新检查。' -ForegroundColor Red; return 1 }
    if ($totals['未验'] -or $totals['待准备']) {
        Write-Host '仍有待准备或未验项目，请查看上方明细。本批不会自动补齐。' -ForegroundColor Yellow
        return 2
    }
    return 0
}
# 执行流程结束。

# 并发保护开始。按项目绝对路径区分不同目录，从显示菜单前一直锁到退出，不在磁盘留下锁文件。
$mutex = $null
$owned = $false
$result = 1
try {
    $hash = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($root.ToUpperInvariant())
        $id = [BitConverter]::ToString($hash.ComputeHash($bytes)).Replace('-', '')
    } finally { $hash.Dispose() }
    $mutex = [Threading.Mutex]::new($false, "Global\ScaffoldInit_$id")
    try { $owned = $mutex.WaitOne(0) }
    catch [Threading.AbandonedMutexException] {
        # 上个进程意外关闭时，系统已将锁交给当前进程。仍从头读取本地状态。
        $owned = $true
    }
    if ($owned) { $result = Invoke-Initialization }
    else {
        Write-Host '本项目已有初始化窗口正在运行，请回到原窗口继续或取消。' -ForegroundColor Yellow
        $result = 3
    }
} catch {
    Write-Host '无法继续初始化。请核对项目目录、文件读取权限和系统并发锁权限。' -ForegroundColor Red
} finally {
    if ($owned) { $mutex.ReleaseMutex() }
    if ($mutex) { $mutex.Dispose() }
}
exit $result
# 并发保护结束。
