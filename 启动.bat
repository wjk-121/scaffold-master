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

Write-Host '正在完整启动通用后台管理系统，请保留这个窗口。' -ForegroundColor Cyan

# 环境检查开始。只使用指定 Conda 环境里的 Node 和 npm，不依赖系统安装的版本。
$root = Get-Location
$front = Join-Path $root 'scaffold-vue'
$back = Join-Path $root 'scaffold-system'
$envDir = Join-Path $env:USERPROFILE 'anaconda3\envs\scaffold_frontend'
if ($env:SCAFFOLD_NODE_ENV) { $envDir = $env:SCAFFOLD_NODE_ENV }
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
$port = 5174
if (Test-ServicePort '127.0.0.1' $port) {
    throw "前端端口 $port 已占用。若本项目已经运行，请直接访问 http://127.0.0.1:$port/ ，否则先检查占用程序。"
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
if (Test-ServicePort '127.0.0.1' 18081) { $missing += '18081 端口已占用。请先确认并停止重复运行的后端，再双击启动。' }
$dbHost = if ($env:DB_HOST) { $env:DB_HOST } else { 'localhost' }
$dbPort = if ($env:DB_PORT) { [int]$env:DB_PORT } else { 3306 }
# 未指定外部服务时，统一使用本项目自己的 Redis。外部服务只检查连通性，绝不替其启停。
$externalRedis = $env:REDIS_HOST -or $env:REDIS_PORT -or $env:REDIS_PASSWORD
$redisHost = if ($env:REDIS_HOST) { $env:REDIS_HOST } else { '127.0.0.1' }
$redisPort = if ($env:REDIS_PORT) { [int]$env:REDIS_PORT } else { 16379 }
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
    & ([scriptblock]::Create([IO.File]::ReadAllText($redisScript))) -ProjectRoot $root.Path
}

# 优先沿用已配置的密钥。临时开发密钥只传给本次后端，不打印也不写入文件。
if (!$env:JWT_SECRET) {
    $bytes = New-Object byte[] 32
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
    $env:JWT_SECRET = [Convert]::ToBase64String($bytes)
    Write-Host '本次使用临时登录签名密钥，下次重启需重新登录。' -ForegroundColor Yellow
}
$env:VITE_API_PROXY_TARGET = 'http://127.0.0.1:18081'
$server = Start-Process -FilePath 'java.exe' -ArgumentList '-jar',$jar,'--server.address=127.0.0.1','--server.port=18081' -WorkingDirectory $back -PassThru
Write-Host '正在等待后端启动。请保留新打开的后端窗口。'
$ready = $false
for ($i = 0; $i -lt 90; $i++) {
    if ($server.HasExited) { throw '后端提前退出。请检查数据库是否已按 README 初始化，以及账号、密码和服务配置。' }
    if (Test-ServicePort '127.0.0.1' 18081) { $ready = $true; break }
    Start-Sleep -Seconds 1
}
if (!$ready) { throw '后端仍未监听 18081，请查看后端窗口。请先确认后端状态再重新启动。' }
# 后端启动结束

# 前端启动开始。仅监听本机，浏览器由 Vite 打开。清除子进程不需要的后端密钥，不影响系统环境变量。
foreach ($key in 'JWT_SECRET','DB_PASSWORD','REDIS_PASSWORD','BARK_MASTER_KEY','MFA_MASTER_KEY') {
    Remove-Item "Env:$key" -ErrorAction SilentlyContinue
}
Set-Location -LiteralPath $front
$env:Path = "$envDir;$envDir\Library\bin;$envDir\Scripts;$originalPath"
$page = '/login'
Write-Host "访问地址 http://127.0.0.1:$port$page" -ForegroundColor Green
Write-Host '运行期间保留窗口。在对应窗口按 Ctrl+C 可停止服务。'
& $node 'node_modules\vite\bin\vite.js' --host 127.0.0.1 --port $port --strictPort --open $page
if ($LASTEXITCODE -ne 0) { throw '前端启动失败，请查看上方提示。' }
# 前端启动结束