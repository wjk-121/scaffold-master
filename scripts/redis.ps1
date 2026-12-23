# 此脚本只管理模板自己的 Redis。启动入口传入项目目录，手工停止时也可以直接从脚本位置找到它。
param(
    [string]$ProjectRoot = (Split-Path -Parent $PSScriptRoot),
    [switch]$Stop,
    [ValidateRange(1,65535)][int]$Port = 16379,
    # 环境检查只读取归属和连接信息。传入此表时，禁止生成文件、启停进程或改变数据。
    [hashtable]$Inspect
)
$ErrorActionPreference = 'Stop'
if ($Stop -and $null -ne $Inspect) { throw '检查模式不能停止服务。' }
$data = Join-Path $ProjectRoot 'runtime\redis'
$identity = Join-Path $data 'owner.json'
$auth = Join-Path $data 'auth.conf'
. (Join-Path $ProjectRoot 'scripts\runtime-process.ps1')

# 双击启动时已传好端口和工具路径。手动启停也沿用同一份配置，不把数据库和业务密钥传给 Redis。
$bin = $env:SCAFFOLD_REDIS_BIN
if (!$PSBoundParameters.ContainsKey('Port')) {
    $redisOptions = @{}
    $loader = Join-Path $ProjectRoot 'scripts\runtime-config.ps1'
    & ([scriptblock]::Create([IO.File]::ReadAllText($loader))) -ProjectRoot $ProjectRoot -RedisOnly -Settings $redisOptions
    $bin = $redisOptions.SCAFFOLD_REDIS_BIN
    if (!$Stop) {
        $requested = $redisOptions.LOCAL_REDIS_PORT
        if ($requested -notmatch '^[1-9][0-9]{0,4}$' -or [int]$requested -gt 65535) { throw '请检查 LOCAL_REDIS_PORT。' }
        $port = [int]$requested
    }
}

# 停止时按上次启动的记录找服务。换端口前先停旧实例，不能让两个进程同时写同一份数据。
# 兼容 T00-05 已有记录，当时项目专属服务固定使用 16379。
if (Test-Path -LiteralPath $identity) {
    $record = Get-Content -LiteralPath $identity -Raw -Encoding UTF8 | ConvertFrom-Json
    $previousPort = if ($record.port) { [int]$record.port } else { 16379 }
    if ($Stop) {
        $port = $previousPort
    } elseif ($port -ne $previousPort -and (Get-Process -Id $record.processId -ErrorAction SilentlyContinue)) {
        throw "请先停止原端口 $previousPort 的项目 Redis，再切换端口。"
    }
}

# 程序定位开始。安装在其他位置时可指定程序所在文件夹，不能从旧项目读取数据或配置。
if (!$bin) {
    . ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $ProjectRoot 'scripts\runtime-tools.ps1'))))
    $bin = $redisDefaultDirectory
    if (!(Test-Path -LiteralPath $bin)) {
        $command = Get-Command redis-server.exe -ErrorAction SilentlyContinue
        if (!$command) { throw '找不到 Redis，请将 SCAFFOLD_REDIS_BIN 设为 Redis 程序目录。' }
        $bin = Split-Path -Parent $command.Source
    }
}
$exe = Join-Path $bin 'redis-server.exe'
$cli = Join-Path $bin 'redis-cli.exe'
if (!(Test-Path -LiteralPath $exe) -or !(Test-Path -LiteralPath $cli)) { throw '请核对 Redis 服务端及命令行工具的安装目录。' }
# 程序定位结束。

# 服务归属检查开始。进程号可能被重复使用，需同时匹配程序路径、进程启动时间和监听端口。
function Get-RedisListener {
    Get-NetTCPConnection -State Listen -ErrorAction Stop | Where-Object {
        $_.LocalPort -eq $port -and $_.LocalAddress -in '127.0.0.1','0.0.0.0','::'
    }
}
function Assert-ProjectRedis($listener) {
    if (!(Test-Path -LiteralPath $identity)) { throw "$port 端口被其他服务占用，未连接或关闭该服务。" }
    $owner = Get-Content -LiteralPath $identity -Raw -Encoding UTF8 | ConvertFrom-Json
    $process = Get-Process -Id $owner.processId -ErrorAction Stop
    if (@($listener).Count -ne 1 -or $listener.OwningProcess -ne $process.Id -or
        $listener.LocalAddress -ne '127.0.0.1' -or $process.Path -ne $exe -or
        $process.StartTime.ToUniversalTime().Ticks.ToString() -ne $owner.started -or
        $owner.directory -ne $data) {
        throw '无法确认该 Redis 属于当前项目，已停止操作。'
    }
    return $process
}
# 服务归属检查结束。

# 先判断是否有已有服务，停止操作不会创建目录或生成新密码。
$listener = Get-RedisListener
if ($listener) {
    $server = Assert-ProjectRedis $listener
} elseif ($Stop) {
    if ($record -and $record.directory -eq $data -and $record.processId -match '^[1-9]\d*$' -and
        !(Get-Process -Id $record.processId -ErrorAction SilentlyContinue)) {
        Remove-Item -LiteralPath $identity
        Write-RunLog redis '清理已退出的 Redis 记录，保留持久化文件。'
    } elseif ($record) { throw 'Redis 进程记录仍在，无法确认端口归属，已保留。' }
    Write-Host '本项目 Redis 未运行。'
    return
}

# 数据目录开始。意外丢失密码时不要覆盖原配置，先让用户确认已有数据的归属。
if (!(Test-Path -LiteralPath $auth)) {
    if ($listener -or ((Test-Path -LiteralPath $data) -and (Get-ChildItem -LiteralPath $data -Force))) {
        throw '数据目录中已有文件但缺少本机密码配置，请先检查 runtime\redis。'
    }
    # 第一次运行时还没有目录和密码，这是正常的待启动状态。
    if ($null -ne $Inspect) { $Inspect.Running = $false; return }
    [void][IO.Directory]::CreateDirectory($data)
    $bytes = New-Object byte[] 32
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
    # 首次写入只允许创建新文件，防止两个启动窗口同时改写密码。
    $stream = [IO.File]::Open($auth, [IO.FileMode]::CreateNew)
    try {
        $line = [Text.Encoding]::ASCII.GetBytes('requirepass ' + [Convert]::ToBase64String($bytes) + [Environment]::NewLine)
        $stream.Write($line, 0, $line.Length)
    } finally { $stream.Dispose() }
}
$setting = [IO.File]::ReadAllText($auth).Trim()
if ($setting -notmatch '^requirepass ([A-Za-z0-9+/]{43}=)$') { throw '本机 Redis 密码文件格式异常，请检查 auth.conf。' }
$password = $Matches[1]
if ($null -ne $Inspect) {
    $Inspect.Running = [bool]$listener
    if ($listener) {
        # 端口归属已通过上面的路径、进程号和启动时间核对。仅交给本次连接检查，不写到控制台。
        $Inspect.Cli = $cli
        $Inspect.Password = $password
    }
    return
}
# 数据目录结束。

# 服务启动开始。传入相对路径适配当前 Windows 版 Redis，数据库文件全部留在本项目。
if (!$listener) {
    # 失效记录只在原目录且原进程已消失时清理。新服务的控制台输出交给统一日志过滤。
    if ($record) {
        if ($record.directory -ne $data -or $record.processId -notmatch '^[1-9]\d*$' -or
            (Get-Process -Id $record.processId -ErrorAction SilentlyContinue)) { throw 'Redis 进程归属不明，已保留原记录。' }
        Remove-Item -LiteralPath $identity
    }
    $record=Start-ServiceWorker redis $exe $port @{SCAFFOLD_REDIS_BIN=$bin}
    $server=Get-Process -Id $record.processId -ErrorAction Stop
    for ($i = 0; $i -lt 15; $i++) {
        if ($server.HasExited) { throw 'Redis 提前退出，请查看 runtime\logs 下的 redis 日志。' }
        $listener = Get-RedisListener
        if ($listener) { break }
        Start-Sleep -Milliseconds 300
    }
    if (!$listener -or $server.HasExited -or $listener.OwningProcess -ne $server.Id) { throw "Redis 没有按预期监听本机 $port 端口。" }
    $server = Assert-ProjectRedis $listener
}
# 服务启动结束。

# 健康检查和停止开始。密码仅在调用期间通过进程环境传递，不打印到窗口或命令行。
$originalAuth = $env:REDISCLI_AUTH
try {
    $env:REDISCLI_AUTH = $password
    $answer = & $cli -h 127.0.0.1 -p $port --raw PING
    if ($LASTEXITCODE -ne 0 -or $answer -ne 'PONG') { throw '本项目 Redis 暂未就绪，请核对密码及 runtime\logs 下的 redis 日志。' }
    if ($Stop) {
        $server = Assert-ProjectRedis (Get-RedisListener)
        if ($record.token -cmatch '^[a-f0-9]{32}$') { [IO.File]::WriteAllText("$data\$($record.token).stop",'stop') }
        & $cli -h 127.0.0.1 -p $port SHUTDOWN SAVE
        if (!$server.WaitForExit(15000)) { throw 'Redis 未完成保存和退出，已保留进程记录。' }
        if (Get-RedisListener) { throw 'Redis 原端口仍被占用，请核对其他程序。' }
        Remove-Item -LiteralPath $identity
        Write-RunLog stop "本项目 Redis 已保存并停止，端口 $port 已释放。"
        Write-Host '本项目 Redis 已停止。'
    } else {
        $env:REDIS_HOST = '127.0.0.1'
        $env:REDIS_PORT = [string]$port
        $env:REDIS_PASSWORD = $password
        Write-Host "本机 Redis 已就绪，端口 $port。"
    }
} finally { $env:REDISCLI_AUTH = $originalAuth }
# 健康检查和停止结束。
