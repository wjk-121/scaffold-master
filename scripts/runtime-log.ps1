# 统一日志只收程序生成的状态。外部工具的原文可能包含凭据、路径、请求参数和 SQL，
# 只提取已知事件、错误类别和处置建议，不把原文或完整异常堆栈传给日志和诊断报告。
$logRoot=Join-Path (Split-Path -Parent $PSScriptRoot) 'runtime\logs'
$logChannels='start|stop|frontend|backend|redis|initialization|check|diagnostic'
$logAdvice=[ordered]@{
    '权限不足|拒绝访问|Access is denied|UnauthorizedAccess|No space|磁盘|路径无效|文件系统'='文件系统异常，请核对目录、读写权限及剩余空间。'
    'UnknownHost|transfer failed|ETIMEDOUT|ECONNRESET|ENOTFOUND|网络|下载超时'='网络连接失败，请检查网络、代理、软件源及离线缓存。'
    'Conda|前端环境'='请核对独立 Conda 环境是否存在、归属及完整性。'
    'Node|node.exe'='请检查 Node.js 路径及版本，需 22 或更高。'
    'npm|锁文件|依赖树'='请检查 npm、依赖与锁文件，必要时用首次初始化修复依赖。'
    'Maven|编译|构建|BUILD FAILURE'='请检查 Maven 仓库、依赖、源码及 JDK，修复后重新构建。'
    'JDK|JAVA_HOME|javac|java.exe'='请核对 JAVA_HOME 和 JDK 17+ 的可执行文件。'
    '1045|Access denied for user|拒绝登录'='MySQL 认证失败，请核对账号、密码和来源授权。'
    '1049|Unknown database|找不到指定数据库'='MySQL 目标库不存在，请核对库名和初始化进度。'
    '表结构|迁移|SQLSyntax|Flyway|SQL 脚本'='SQL 结构或版本异常，请核对备份和迁移历史，勿重建原库。'
    'Redis|WRONGPASS|NOAUTH|MISCONF|append only|RDB'='请核对 Redis 端口、密码、进程归属、磁盘与持久化目录。'
    'MySQL|datasource|JDBC|数据库|HikariPool'='请检查 MySQL 服务、地址、账号和目标库。'
    '前端|frontend|Vite|proxy error|ECONNREFUSED'='请检查前端端口、依赖和代理目标，确认后端接口可用。'
    '后端|backend|Tomcat|APPLICATION FAILED'='请检查后端端口、启动耗时、数据库和安装状态接口。'
    '初始化|身份|登记'='请先核对原件和首次初始化进度，勿覆盖已有数据。'
    '归属|进程|端口'='请核对服务记录及端口归属，勿按进程名称批量停止。'
}
function Get-RunAdvice([string]$Text) {
    foreach ($pattern in $logAdvice.Keys) { if ($Text -match $pattern) { return $logAdvice[$pattern] } }
    return '请核对本次操作的配置、运行日志和环境检查结果。'
}

# 只维护本工具命名的文件，不递归，不跟随链接清理。不同项目各自保存最近 14 天的日志。
function Initialize-LogFolder {
    foreach ($folder in (Split-Path -Parent $logRoot),$logRoot) {
        if ([IO.File]::Exists($folder) -or ([IO.Directory]::Exists($folder) -and
            ([IO.File]::GetAttributes($folder) -band [IO.FileAttributes]::ReparsePoint))) { throw '日志路径无效' }
        [void][IO.Directory]::CreateDirectory($folder)
    }
    foreach ($file in Get-ChildItem -LiteralPath $logRoot -File) {
        if (($file.Name -eq 'last-error.txt' -or $file.Name -match "^($logChannels)-\d{4}-\d\d-\d\d-\d+\.log$") -and
            $file.LastWriteTime -lt (Get-Date).Date.AddDays(-13) -and !($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            [IO.File]::Delete($file.FullName)
        }
    }
}
function Get-LogFile($Channel) {
    if ($Channel -notmatch "^($logChannels)$") { throw '未知日志类型' }
    $date=Get-Date -Format 'yyyy-MM-dd'
    $prefix=Join-Path $logRoot "$Channel-$date"
    $part=0
    while ([IO.File]::Exists("$prefix-$part.log") -and [IO.FileInfo]::new("$prefix-$part.log").Length -ge 2MB) { $part++ }
    return "$prefix-$part.log"
}
function Write-RunLog($Channel,[string]$Message,[switch]$Failure) {
    # 日志写入故障不能阻止正常退出或 Redis 保存。只接受调用方拼装的固定文字与数字。
    try {
        $date=Get-Date -Format 'yyyy-MM-dd'
        if ($script:lastLogDate -ne $date) { Initialize-LogFolder; $script:lastLogDate=$date }
        $file=Get-LogFile $Channel
        $level=if ($Failure) { '异常' } else { '记录' }
        $line="$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff zzz') [$Channel] [$level] $Message"+[Environment]::NewLine
        [IO.File]::AppendAllText($file,$line,[Text.Encoding]::UTF8)
        if ($Failure) { [IO.File]::WriteAllText((Join-Path $logRoot 'last-error.txt'),$line,[Text.Encoding]::UTF8) }
    } catch { Write-Warning '日志写入失败，请检查 runtime/logs 的路径、权限和剩余空间。' }
}
function Write-ServiceOutput($Channel,[string]$Line) {
    # 以白名单记录第三方输出，不保存业务内容。日志中即使出现口令也不会转存。
    if ($Channel -eq 'redis' -and $Line -match 'can.t set maximum open files') {
        Write-RunLog redis '系统限制了最大打开文件数，Redis 将按本机上限运行。'
    } elseif ($Line -match '\b(ERROR|FATAL|Exception|failed|panic)\b|Exception:|proxy error|MISCONF|WRONGPASS|NOAUTH|Can.t (open|save)') {
        Write-RunLog $Channel (Get-RunAdvice "$Line $Channel") -Failure
    } elseif ($Line -match 'Started ScaffoldAdminApplication|ready to accept connections|Local:\s+http') {
        Write-RunLog $Channel '服务报告启动完成。'
    } elseif ($Line -match 'DB saved on disk|DB loaded from|Background saving terminated with success|append only file') {
        Write-RunLog $Channel 'Redis 已处理持久化文件。'
    } elseif ($Line -match 'Graceful shutdown complete|Shutdown completed|ready to exit') {
        Write-RunLog $Channel '服务报告正常关闭。'
    } elseif ($Line -match '\bWARN\b|WARNING') { Write-RunLog $Channel '服务报告警告，请留意环境检查结果。' }
}

function Export-RunDiagnosis {
    # 重新生成摘要，绝不复制日志原文、配置、主机名、账号和进程命令行。
    Initialize-LogFolder
    $file=Get-LogFile diagnostic
    Write-RunLog diagnostic "本机诊断  Windows PowerShell $($PSVersionTable.PSVersion)  仅汇总最近 14 天的事件。"
    foreach ($channel in 'initialization','check','start','backend','frontend','redis','stop') {
        $issues=0
        $count=0
        $advice=''
        $last=''
        $files=Get-ChildItem -LiteralPath $logRoot -File -Filter "$channel-*.log" |
            Where-Object { $_.Name -match "^$channel-\d{4}-\d\d-\d\d-\d+\.log$" -and !($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } |
            Sort-Object LastWriteTime
        foreach ($item in $files) {
            foreach ($line in [IO.File]::ReadLines($item.FullName)) {
                $count++
                if ($line -match '^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d).*\[异常\]') {
                    $issues++
                    $last="最近异常 $($Matches[1])。"
                    $advice='请核对本机对应服务的日志。'
                    foreach ($known in $logAdvice.Values) { if ($line.Contains($known)) { $advice=$known; break } }
                }
            }
        }
        Write-RunLog diagnostic "$channel 共 $count 条，异常 $issues 条。$last$advice"
    }
    Write-Host "脱敏诊断报告  $file"
}
