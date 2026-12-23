# 每次只保存固定阶段名和编号。重试时复核实际资源，不依赖上次记录直接跳过。
. "$PSScriptRoot\runtime-log.ps1"
function Set-ProgressState($Status) {
    if (!$context.file) { return }
    $data=@{projectInstanceId=$context.id;step=$context.step;status=$Status;time=[DateTimeOffset]::Now.ToString('o')}
    Save-ProjectRecord $context.file $data -Update:(Test-Path -LiteralPath $context.file)
    $hint=if ($Status -eq 'failed') { Get-RunAdvice $reason } else { '' }
    Write-RunLog initialization "第 $($data.step) 步 $Status $hint" -Failure:($Status -eq 'failed')
}
function Show-Step([int]$Index) {
    $context.step=$Index
    Set-ProgressState 'running'
    $step=$steps[$Index-1]
    Write-Host "$($step.Number) $($step.Name)" -ForegroundColor Cyan
}

function Invoke-FullSetup($View) {
    $context=@{step=1;file=$null}
    $started=$false
    $previousRedisBin=$env:SCAFFOLD_REDIS_BIN
    $redisScript=Join-Path $PSScriptRoot 'redis.ps1'
    try {
        Set-Location -LiteralPath $root
        Show-Step 1
        foreach ($item in 'config/local.example.env','scaffold-vue/package.json','scaffold-vue/package-lock.json','scaffold-system/pom.xml','scripts/Migrate.java','scripts/migrations.xml','scripts/CheckDatabase.java','config/redis.local.conf','启动.bat') {
            if (!(Test-Path -LiteralPath $item -PathType Leaf)) { throw "缺少 $item" }
        }
        foreach ($key in 'DB_USERNAME','DB_PASSWORD','DB_HOST','DB_NAME','DB_PORT','JWT_SECRET','MFA_MASTER_KEY','BARK_MASTER_KEY','REDIS_HOST','REDIS_PORT','REDIS_PASSWORD','PROJECT_ID','FRONTEND_PORT','BACKEND_PORT') {
            if ([Environment]::GetEnvironmentVariable($key)) { throw "请先关闭终端中的配置覆盖 $key" }
        }
        Show-Step 2
        if (!$View.Fresh -and !$View.Database -and !$View.Registration.resources) { throw '请先用菜单 2 核对已有项目身份' }
        Show-Step 3
        $plan=Get-ResourcePlan $View
        Assert-Resources $View $plan
        Write-Host "项目 $($plan.name)  标识 $($plan.id)  环境 $($plan.prefix)"
        Write-Host "前端 $($plan.front)  后端 $($plan.back)  Redis $($plan.redis)  本机 MySQL $($plan.mysql)  库 $($plan.db)"
        Write-Host '将登记资源，按需下载校验 Maven、Redis Windows 社区版及项目依赖，准备独立环境和配置。数据库变更另行确认。'
        Write-Host '已存在的密钥、数据和配置保留。缺少 PROJECT_ID 时会补充。临时启动的专属 Redis 在检查后关闭。'
        if ((Read-SetupInput '确认完整准备请输入 YES，其他输入取消') -cne 'YES') { throw '取消' }
        $view=Reserve-ProjectResources $View $plan
        $plan=$view.Registration.resources
        $context.id=$view.Marker.projectInstanceId
        $context.file=Join-Path $root 'runtime\progress.json'
        Write-Host "初始化日志  $(Get-LogFile initialization)"
        if (Test-Path -LiteralPath $context.file) {
            $prior=Read-ProjectRecord $context.file
            if ($prior.projectInstanceId -ne $context.id) { $context.file=$null; throw '进度归属不一致' }
            if ($prior.status -ne 'completed') { Write-Host "上次在第 $($prior.step) 步中断，正在重新核对资源。" }
        }
        if (Test-Path -LiteralPath 'config/local.env') {
            $cfg=Read-VerifiedConfig $plan
            if ($cfg.SCAFFOLD_REDIS_BIN) { $env:SCAFFOLD_REDIS_BIN=$cfg.SCAFFOLD_REDIS_BIN }
        }
        Show-Step 4
        $tools=Initialize-Tools $plan
        Show-Step 5
        Initialize-FrontendEnvironment $plan $tools $context.id
        Show-Step 6
        Initialize-Dependencies $plan $tools
        Show-Step 7
        Initialize-LocalConfig $view $plan $tools
        $cfg=Read-VerifiedConfig $plan
        Show-Step 8
        $admin=Read-SetupInput '本机 MySQL 管理用户名，仅本次使用，回车取消'
        if (!$admin) { throw '取消' }
        # 控制台隐藏输入。自动化管道不使用交互式按键读取，以免等待不存在的键盘。
        if ([Console]::IsInputRedirected) {
            $value=[Console]::ReadLine()
            if (!$value) { throw '取消' }
            $password=[Security.SecureString]::new()
            foreach ($letter in $value.ToCharArray()) { $password.AppendChar($letter) }
            $value=$null
        } else { $password=Read-Host '管理密码（隐藏输入）' -AsSecureString }
        try {
            $credential=[pscredential]::new($admin,$password)
            Initialize-Database $view $cfg $credential
        } finally { $password.Dispose(); $credential=$null }

        Show-Step 10
        if (!$cfg.ExternalRedis) {
            $env:SCAFFOLD_REDIS_BIN=$cfg.SCAFFOLD_REDIS_BIN
            $inspect=@{}
            & $redisScript -ProjectRoot $root -Port $plan.redis -Inspect $inspect
            if (!$inspect.Running) {
                & $redisScript -ProjectRoot $root -Port $plan.redis
                $started=$true
                # 管理脚本为启动器导出的连接变量会让下一次配置解析误判为外部 Redis。
                # 本流程已排除外部覆盖，清除三个临时变量，交由 Inspect 读取专属实例密码。
                $env:REDIS_HOST=$null
                $env:REDIS_PORT=$null
                $env:REDIS_PASSWORD=$null
            }
        }
        Show-Step 11
        $history=Join-Path $root 'runtime\initialization.json'
        $summary=@{projectId=$plan.id;projectInstanceId=$context.id;projectRoot=$root;status='completed';format='scaffold-1'
            frontendPort=$plan.front;backendPort=$plan.back;redisPort=$plan.redis;initializedAt=[DateTimeOffset]::Now.ToString('o')}
        Show-Step 12
        & "$PSScriptRoot\check-environment.ps1"
        if ($LASTEXITCODE) { throw '最终环境检查未通过，请核对以上明细' }
        # 只更新本工具管理的状态，保留旧版本自定义历史文件。
        if (!(Test-Path -LiteralPath $history)) { Save-ProjectRecord $history $summary }
        elseif ((Read-ProjectRecord $history).format -eq 'scaffold-1') { Save-ProjectRecord $history $summary -Update }
        Set-ProgressState 'completed'
        Write-Host "初始化完成。前端 http://127.0.0.1:$($plan.front)  后端 http://127.0.0.1:$($plan.back)  请双击启动.bat。" -ForegroundColor Green
        return 0
    } catch {
        $reason=$_.Exception.Message
        $cancel=$reason -eq '取消'
        if ($cancel) { Set-ProgressState 'cancelled'; Write-Host '已取消，保留已完成的资源。'; return 4 }
        Set-ProgressState 'failed'
        if ($_.FullyQualifiedErrorId -eq $reason -and $reason -notmatch '[\r\n]') { Write-Host $reason -ForegroundColor Red }
        Write-Host "第 $($context.step) 步失败。请核对该步骤的配置、权限及网络后重新运行，勿删除原数据。" -ForegroundColor Red
        return 1
    } finally {
        try { if ($started) { & $redisScript -ProjectRoot $root -Port $plan.redis -Stop } }
        finally { $env:SCAFFOLD_REDIS_BIN=$previousRedisBin }
    }
}
