# 唯一完整启动流程。先核对归属和运行条件，再补齐服务。失败只回收本次创建的进程。
$ErrorActionPreference='Stop'
. "$PSScriptRoot\runtime-process.ps1"
. "$PSScriptRoot\prepare-tools.ps1"
. "$PSScriptRoot\prepare-dependencies.ps1"
$root=$runRoot
Set-Location -LiteralPath $root
$settings=@{}
$services=@{}
$batch=[guid]::NewGuid().ToString('N')
$flag="$processDir\$batch.pending"
$guard=$null
$complete=$false
$step=0

function Read-SetupInput([string]$Prompt) {
    if ([Console]::IsInputRedirected) { Write-Host $Prompt; return [Console]::ReadLine() }
    return Read-Host $Prompt
}
function Show-LaunchStep([int]$Number,$Message) {
    $script:step=$Number
    Write-Host "[$Number/6] $Message" -ForegroundColor Cyan
    Write-RunLog start "[$Number/6] $Message"
}

# 仅访问已核对归属的回环服务。禁用代理和重定向，防止系统代理或错误页被误当成可用页面。
function Read-LocalPage($Url) {
    $request=[Net.HttpWebRequest]::Create($Url)
    $request.Proxy=$null
    $request.AllowAutoRedirect=$false
    $request.Timeout=$request.ReadWriteTimeout=2500
    $response=$request.GetResponse()
    try {
        if ([int]$response.StatusCode -ne 200) { throw '状态异常' }
        $reader=[IO.StreamReader]::new($response.GetResponseStream())
        try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
    } finally { $response.Dispose() }
}
function Wait-Application($Role,$Record) {
    $base="http://127.0.0.1:$($Record.port)"
    $limit=if ($Role -eq 'backend') { 90 } else { 35 }
    $end=(Get-Date).AddSeconds($limit)
    while ((Get-Date) -lt $end) {
        $process=Get-Process -Id $Record.processId -ErrorAction SilentlyContinue
        if (!$process -or $process.StartTime.ToUniversalTime().Ticks.ToString() -ne $Record.started) {
            throw "$Role 程序意外退出，请检查服务日志。"
        }
        if (Test-ServicePort '127.0.0.1' $Record.port) {
            $checked=Get-OwnedService $Role
            if ($checked.token -ne $Record.token) { throw "$Role 进程归属变化，已停止启动。" }
            try {
                # 登录页本身和经过 Vite 转发的安装状态都必须有效。新库 ready=false 也是正常业务结果。
                if ($Role -eq 'frontend' -and (Read-LocalPage "$base/login") -notmatch 'id="app"') { throw '页面异常' }
                $result=Read-LocalPage "$base/api/auth/setup" | ConvertFrom-Json
                if ($result.code -eq 200 -and $result.data.ready -is [bool] -and $result.data.local -is [bool]) {
                    Write-RunLog $Role '业务接口已就绪。'
                    return
                }
            } catch { <# 启动过程中可能暂时返回错误，等待到截止时间再统一报告。 #> }
        }
        Start-Sleep -Milliseconds 500
    }
    if ($Role -eq 'backend') { throw '后端安装状态接口未就绪，请检查 MySQL、表结构与后端日志。' }
    throw '前端页面或代理未就绪，请核对 Vite 配置、登录页及后端地址。'
}
function Start-Application($Role,$Exe,$Variables) {
    $port=[int]$settings[$Role+'_PORT']
    if (!$services[$Role]) {
        $Variables.SCAFFOLD_CONFIG_TIME=$configTime
        $Variables.SCAFFOLD_SERVER_PORT=$settings.BACKEND_PORT
        $services[$Role]=Start-ServiceWorker $Role $Exe $port $Variables
        Write-RunLog start "新建 $Role 进程 $($services[$Role].processId)。"
    } else {
        Write-Host "复用已运行的 $Role 进程 $($services[$Role].processId)。"
        Write-RunLog start "复用 $Role 进程 $($services[$Role].processId)。"
    }
    Wait-Application $Role $services[$Role]
}

try {
    $guard=Enter-ProjectOperation
    Clear-FinishedBatches
    Show-LaunchStep 1 '核对首次初始化状态、项目目录和配置'
    if (!(Test-Path -LiteralPath "$root\config\local.env") -and !$env:JWT_SECRET) {
        throw '缺少本机配置。新项目请运行首次初始化.bat，已有项目请恢复原配置和密钥。'
    }
    & "$PSScriptRoot\runtime-config.ps1" -ProjectRoot $root -Settings $settings
    $configTime=[IO.File]::GetLastWriteTimeUtc("$root\config\local.env").Ticks.ToString()
    $backendKeys='DB_HOST','DB_PORT','DB_NAME','DB_USERNAME','DB_PASSWORD','DB_TIMEZONE',
        'REDIS_HOST','REDIS_PORT','REDIS_PASSWORD','JWT_SECRET','MFA_MASTER_KEY','BARK_MASTER_KEY'
    foreach ($key in $backendKeys) { [Environment]::SetEnvironmentVariable($key,$null,'Process') }
    $view=Get-ProjectOverview $root $settings
    if ($view.Blocked) { throw $view.Description }
    $progress="$root\runtime\progress.json"
    if ((Test-Path -LiteralPath $progress) -and (Read-ProjectRecord $progress).status -ne 'completed') {
        throw '上次初始化未完成，请先运行首次初始化.bat 选择 3 恢复。'
    }
    if ($view.Registration.resources -and (!(Test-Path -LiteralPath $progress) -or
        !(Test-Path -LiteralPath "$root\runtime\initialization.json"))) { throw '初始化记录不完整，请先运行首次初始化.bat 核对。' }
    Set-BackendToolPath
    Assert-ProjectLaunch $root $settings
    Write-Host "正在完整启动 $($settings.PROJECT_NAME)"

    Show-LaunchStep 2 '检查工具、数据库、端口及已有进程'
    $envDir=Get-FrontendDirectory $settings
    $node=Join-Path $envDir 'node.exe'
    if (!(Test-Path -LiteralPath "$envDir\conda-meta") -or !(Test-Path -LiteralPath "$envDir\npm.cmd") -or
        !(Test-Path -LiteralPath $node) -or (Test-Path -LiteralPath "$envDir\Scripts\conda.exe") -or
        (Split-Path -Leaf $envDir) -in 'base','PyTorch_GPU') { throw '请核对前端独立 Conda 环境及 npm。' }
    $ownerFile=Join-Path $envDir 'conda-meta\scaffold-owner.json'
    if ((Test-Path -LiteralPath $ownerFile) -and (Read-ProjectRecord $ownerFile).id -ne $view.Marker.projectInstanceId) {
        throw 'Conda 环境属于其他项目，请核对原配置。'
    }
    if ((Invoke-Probe $node '--version' @{}) -notmatch '^v(\d+)\.' -or [int]$Matches[1] -lt 22) { throw '请使用 Node.js 22 或更高版本。' }
    $java=Get-BackendToolPath java.exe
    $maven=Get-BackendToolPath mvn.cmd
    if (!$maven) { throw '找不到 Maven，请核对 Path 和 MAVEN_HOME。' }
    foreach ($tool in 'java.exe','javac.exe') {
        $path=Get-BackendToolPath $tool
        if (!$path -or (Invoke-Probe $path '-version' @{}) -notmatch '(?:version "|javac )(\d+)' -or [int]$Matches[1] -lt 17) { throw '请核对 JDK 17+ 和 JAVA_HOME。' }
    }
    if (!(Test-ServicePort $settings.DB_HOST $settings.DB_PORT)) { throw 'MySQL 服务不可达，请核对端口与服务状态。' }
    foreach ($role in 'backend','frontend') {
        $port=[int]$settings[$role+'_PORT']
        $services[$role]=Get-OwnedService $role
        if ($services[$role]) {
            $owned=$services[$role]
            $expected=if ($role -eq 'backend') { $java } else { $node }
            if ($owned.port -ne $port -or $owned.exe -ne $expected -or $owned.configTime -ne $configTime -or
                $owned.backendPort -ne $settings.BACKEND_PORT -or ($role -eq 'backend' -and $owned.redisPort -ne $settings.REDIS_PORT)) {
                throw "$role 程序、配置或端口已改变，请先停止原服务。"
            }
            if ($owned.batch -and [IO.File]::Exists("$processDir\$($owned.batch).pending")) { throw '上次启动中断，请先用停止.bat 核对。' }
        } elseif (Get-LocalListener $port) { throw "$role 端口 $port 被其他程序占用，已保留原进程。" }
    }
    Show-LaunchStep 3 '核对前端依赖和后端构建'
    Initialize-Dependencies @{prefix=$envDir} @{Maven=$maven} -Launch -FrontendRunning:([bool]$services.frontend) -BackendRunning:([bool]$services.backend)

    Show-LaunchStep 4 '核对或启动 Redis'
    [void][IO.Directory]::CreateDirectory($processDir)
    [IO.File]::WriteAllText($flag,'pending')
    $env:SCAFFOLD_START_BATCH=$batch
    $env:SCAFFOLD_REDIS_BIN=$settings.SCAFFOLD_REDIS_BIN
    if ($settings.ExternalRedis) {
        if ($settings.REDIS_HOST -notmatch '^[a-z0-9:][a-z0-9_.:-]*$' -or !(Test-ServicePort $settings.REDIS_HOST $settings.REDIS_PORT)) { throw '外部 Redis 地址无效或不可达。' }
        $bin=if ($settings.SCAFFOLD_REDIS_BIN) { $settings.SCAFFOLD_REDIS_BIN } else { $redisDefaultDirectory }
        $cli=Join-Path $bin 'redis-cli.exe'
        if (!(Test-Path -LiteralPath $cli)) { $cli=(Get-Command redis-cli.exe -ErrorAction SilentlyContinue).Source }
        try {
            $auth=@{}
            if ($settings.REDIS_PASSWORD) { $auth.REDISCLI_AUTH=$settings.REDIS_PASSWORD }
            if (!$cli -or (Invoke-Probe $cli "-h $($settings.REDIS_HOST) -p $($settings.REDIS_PORT) --raw PING" $auth 5000) -ne 'PONG') { throw '认证失败' }
        } catch { throw '请核对外部 Redis 密码和 redis-cli.exe。外部服务保持原状。' }
        Write-RunLog start '外部 Redis 已就绪，仅检查连接。'
    } else {
        & "$PSScriptRoot\redis.ps1" -ProjectRoot $root -Port $settings.REDIS_PORT
        $settings.REDIS_PASSWORD=$env:REDIS_PASSWORD
        $env:REDIS_HOST=$env:REDIS_PORT=$env:REDIS_PASSWORD=$null
    }
    Show-LaunchStep 5 '等待后端安装状态接口实际返回'
    $vars=@{}
    foreach ($key in $backendKeys) { $vars[$key]=$settings[$key] }
    Start-Application backend $java $vars
    Show-LaunchStep 6 '检查登录页面和前端代理'
    Start-Application frontend $node @{VITE_API_PROXY_TARGET="http://127.0.0.1:$($settings.BACKEND_PORT)";AUTO_OPEN_BROWSER='false';Path="$envDir;$envDir\Library\bin;$envDir\Scripts;$env:Path"}
    [IO.File]::Delete($flag)
    $complete=$true
    $url="http://127.0.0.1:$($settings.FRONTEND_PORT)/login"
    Write-Host "[正常] 启动完成  $url" -ForegroundColor Green
    Write-Host "服务在后台运行，可以关闭此窗口。结束时双击停止.bat。日志目录  $logRoot"
    Write-RunLog start '前后端及 Redis 已就绪。'
    if ($settings.AUTO_OPEN_BROWSER -eq 'true') {
        try { Start-Process -FilePath $url } catch { Write-Warning "请手动访问 $url" }
    }
} catch {
    $message=$_.Exception.Message
    $hint=if (!$guard) { '请等待其他操作完成，并核对项目目录的访问权限。' } else { Get-RunAdvice $message }
    if ($_.FullyQualifiedErrorId -eq $message -and $message -notmatch '[\r\n]') { Write-Host $message -ForegroundColor Yellow }
    Write-Host "启动未完成。$hint 日志  $(Get-LogFile start)" -ForegroundColor Red
    if ($guard) { Write-RunLog start "第 $step 步未完成。$hint" -Failure }
    else { Write-RunLog start "未取得目录锁。$hint" -Failure }
} finally {
    try {
        if (!$complete -and [IO.File]::Exists($flag)) {
            foreach ($role in 'frontend','backend','redis') {
                try {
                    $file=Get-ServiceRecordPath $role
                    if (![IO.File]::Exists($file)) { continue }
                    $r=Read-ProjectRecord $file
                    if ($r.batch -ne $batch) { continue }
                    if ($role -eq 'redis') { & "$PSScriptRoot\redis.ps1" -ProjectRoot $root -Port $r.port -Stop }
                    else { Stop-OwnedService $role $r.token }
                } catch { Write-Warning "请用停止.bat 复核 $role 的退出状态。" }
            }
        }
    } finally { if ($guard) { $guard.ReleaseMutex(); $guard.Dispose() } }
}
if (!$complete) { exit 1 }
exit 0
