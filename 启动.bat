@echo off
chcp 65001 >nul
setlocal EnableExtensions DisableDelayedExpansion
cd /d "%~dp0" || exit /b 1
title 通用后台管理系统 - 启动
rem 使用脚本所在目录，双击或从其他路径调用都能找到项目。脚本正文按 UTF-8 读取。
set "SCAFFOLD_LAUNCHER=%~f0"
powershell.exe -NoLogo -NoProfile -Command "$src=[IO.File]::ReadAllText($env:SCAFFOLD_LAUNCHER); & ([scriptblock]::Create(($src -split '(?m)^# POWERSHELL_START',2)[1]))"
if errorlevel 1 pause
exit /b
# POWERSHELL_START
$ErrorActionPreference = 'Stop'

# 统一配置开始。仅读取项目自带的脚本，local.env 的内容始终按普通文本处理。
$root = Get-Location
$settings = @{}
$configScript = Join-Path $root 'scripts\runtime-config.ps1'
& ([scriptblock]::Create([IO.File]::ReadAllText($configScript))) -ProjectRoot $root.Path -Settings $settings
# 先收起当前进程继承的后端配置，让 npm、编译工具和 Redis 子进程拿不到数据库密码和业务密钥。
$backendKeys = 'DB_HOST','DB_PORT','DB_NAME','DB_USERNAME','DB_PASSWORD','DB_TIMEZONE',
               'REDIS_HOST','REDIS_PORT','REDIS_PASSWORD','JWT_SECRET','MFA_MASTER_KEY','BARK_MASTER_KEY'
foreach ($key in $backendKeys) { [Environment]::SetEnvironmentVariable($key, $null, 'Process') }
$env:SCAFFOLD_REDIS_BIN = $settings.SCAFFOLD_REDIS_BIN
$port = [int]$settings.FRONTEND_PORT
$backPort = [int]$settings.BACKEND_PORT
$frontHost = $settings.FRONTEND_HOST
$backHost = $settings.BACKEND_HOST
Write-Host "正在完整启动$($settings.PROJECT_NAME)，请保留这个窗口。" -ForegroundColor Cyan
# 统一配置结束。

# 环境检查开始。只使用指定 Conda 环境里的 Node 和 npm，不依赖系统安装的版本。
$front = Join-Path $root 'scaffold-vue'
$back = Join-Path $root 'scaffold-system'
$envDir = Join-Path $env:USERPROFILE "anaconda3\envs\$($settings.CONDA_ENV)"
if ($settings.SCAFFOLD_NODE_ENV) { $envDir = $settings.SCAFFOLD_NODE_ENV }
$node = Join-Path $envDir 'node.exe'
$npm = Join-Path $envDir 'npm.cmd'
if (!(Test-Path -LiteralPath $node) -or !(Test-Path -LiteralPath $npm)) {
    throw "找不到前端环境 $envDir 。请将 SCAFFOLD_NODE_ENV 指向装有 Node.js 22+ 和 npm 的 Conda 环境目录。"
}
if ([int](& $node -p 'parseInt(process.versions.node)') -lt 22) { throw '请使用 Node.js 22 或更高版本的 Conda 环境。' }

# 只检查连接能否建立，不创建数据库、不执行 SQL，也不强制关闭占用端口的进程。
function Test-ServicePort([string]$Address, [int]$Port) {
    $client = New-Object Net.Sockets.TcpClient
    try { return ($client.ConnectAsync($Address,$Port).Wait(2000) -and $client.Connected) }
    catch { return $false }
    finally { $client.Dispose() }
}
if (Test-ServicePort $frontHost $port) {
    throw "前端端口 $port 已占用。若本项目已经运行，请直接访问 http://${frontHost}:$port/ ，否则先检查占用程序。"
}
$missing = @()
if (!$env:JAVA_HOME -and (Test-Path 'C:\Program Files\Java\jdk-21\bin\javac.exe')) {
    $env:JAVA_HOME = 'C:\Program Files\Java\jdk-21'
}
if ($env:JAVA_HOME) { $env:Path = "$env:JAVA_HOME\bin;$env:Path" }
if (!(Get-Command javac.exe -ErrorAction SilentlyContinue)) { $missing += '请配置 JDK 17 或更高版本的 JAVA_HOME。' }
# 优先沿用现有 Maven。只在本次启动窗口补充工具路径，不修改系统配置，也不载入旧项目的脚本。
if (!(Get-Command mvn.cmd -ErrorAction SilentlyContinue)) {
    foreach ($homeDir in @($env:MAVEN_HOME, $env:M2_HOME, 'D:\devtools\apache-maven-3.9.16')) {
        if ($homeDir -and (Test-Path -LiteralPath "$homeDir\bin\mvn.cmd")) {
            $env:Path = "$homeDir\bin;$env:Path"
            break
        }
    }
}
if (!(Get-Command mvn.cmd -ErrorAction SilentlyContinue)) { $missing += '请安装 Maven 并把 bin 目录加入 Path。' }
if (Test-ServicePort $backHost $backPort) { $missing += "$backPort 端口已占用。请先确认并停止重复运行的后端，再双击启动。" }
$dbHost = $settings.DB_HOST
$dbPort = [int]$settings.DB_PORT
# 未指定外部服务时，统一使用本项目自己的 Redis。外部服务只检查连通性，绝不替其启停。
$externalRedis = $settings.ExternalRedis
$redisHost = $settings.REDIS_HOST
$redisPort = [int]$settings.REDIS_PORT
if (!(Test-ServicePort $dbHost $dbPort)) { $missing += "无法连接 MySQL ${dbHost}:$dbPort，请先启动或检查配置。" }
if ($externalRedis -and !(Test-ServicePort $redisHost $redisPort)) { $missing += "无法连接 Redis ${redisHost}:$redisPort，请先启动或检查配置。" }
if ($missing.Count) { $missing | ForEach-Object { Write-Host $_ -ForegroundColor Yellow }; throw '请按上方提示补齐启动条件，再双击启动。' }
# 环境检查结束

# 前端依赖开始。首次使用或缺少关键依赖时按锁文件安装，正常启动不重复下载。
Set-Location -LiteralPath $front
$originalPath = $env:Path
$env:Path = "$envDir;$envDir\Library\bin;$envDir\Scripts;$originalPath"
if (!(Test-Path 'node_modules\.bin\vite.cmd') -or !(Test-Path 'node_modules\@floating-ui\dom\package.json')) {
    Write-Host '正在安装前端依赖，请稍候...'
    & $npm ci
    if ($LASTEXITCODE -ne 0) { throw '安装前端依赖失败，请检查网络和上方 npm 提示。' }
}
# 前端依赖结束

# 后端启动开始。单独开一个控制台显示日志，用户可以在该窗口按 Ctrl+C 停止后端。
Set-Location -LiteralPath $back
$env:Path = $originalPath
Write-Host '正在编译后端，首次下载依赖可能较慢...'
& mvn.cmd -pl scaffold-admin -am package '-DskipTests'
if ($LASTEXITCODE -ne 0) { throw '后端编译失败，请查看上方 Maven 提示。' }
$jar = 'scaffold-admin\target\scaffold-admin-0.1.0-SNAPSHOT.jar'
if (!(Test-Path $jar)) { throw "没有找到后端程序 $jar" }

# 编译成功后再启动专属 Redis，防止依赖下载失败时留下无用的服务。
if (!$externalRedis) {
    $redisScript = Join-Path $root 'scripts\redis.ps1'
    & ([scriptblock]::Create([IO.File]::ReadAllText($redisScript))) -ProjectRoot $root.Path -Port $redisPort
    $settings.REDIS_PASSWORD = $env:REDIS_PASSWORD
}

# 仅在创建后端进程时传入数据库、缓存和密钥。即使启动报错，也立即清除当前窗口中的副本。
try {
    foreach ($key in $backendKeys) { [Environment]::SetEnvironmentVariable($key, $settings[$key], 'Process') }
    $server = Start-Process -FilePath 'java.exe' -ArgumentList '-jar',$jar,"--server.address=$backHost","--server.port=$backPort" -WorkingDirectory $back -PassThru
} finally {
    foreach ($key in $backendKeys) {
        [Environment]::SetEnvironmentVariable($key, $null, 'Process')
        $settings.Remove($key)
    }
}
Write-Host '正在等待后端启动。请保留新打开的后端窗口。'
$ready = $false
for ($i = 0; $i -lt 90; $i++) {
    if ($server.HasExited) { throw '后端提前退出。请检查数据库是否已按 README 初始化，以及账号、密码和服务配置。' }
    if (Test-ServicePort $backHost $backPort) { $ready = $true; break }
    Start-Sleep -Seconds 1
}
if (!$ready) { throw "后端仍未监听 $backPort，请查看后端窗口。请先确认后端状态再重新启动。" }
# 后端启动结束

# 前端启动开始。仅传递开发代理地址和打开浏览器的偏好，前后端端口从同一份配置读取。
$env:VITE_API_PROXY_TARGET = "http://${backHost}:$backPort"
$env:AUTO_OPEN_BROWSER = $settings.AUTO_OPEN_BROWSER.ToLowerInvariant()
Set-Location -LiteralPath $front
$env:Path = "$envDir;$envDir\Library\bin;$envDir\Scripts;$originalPath"
$page = '/login'
Write-Host "访问地址 http://${frontHost}:$port$page" -ForegroundColor Green
Write-Host '运行期间保留窗口。在对应窗口按 Ctrl+C 可停止服务。'
$viteArgs = @('node_modules\vite\bin\vite.js','--host',$frontHost,'--port',$port,'--strictPort')
if ($env:AUTO_OPEN_BROWSER -eq 'true') { $viteArgs += @('--open',$page) }
& $node @viteArgs
if ($LASTEXITCODE -ne 0) { throw '前端启动失败，请查看上方提示。' }
# 前端启动结束
