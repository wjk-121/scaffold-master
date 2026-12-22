# 默认只检查配置，不启动服务、不输出配置值。启动脚本用空哈希表接收检查通过的参数。
param(
    [string]$ProjectRoot = (Split-Path -Parent $PSScriptRoot),
    [switch]$NewProject,
    [switch]$RedisOnly,
    [hashtable]$Settings,
    # 仅供环境检查收集多项错误。正常启动未传此参数时仍遇错即停。
    [hashtable]$Problems
)
$ErrorActionPreference = 'Stop'
$example = Join-Path $ProjectRoot 'config\local.example.env'
$privateFile = Join-Path $ProjectRoot 'config\local.env'
$keys = 'JWT_SECRET','MFA_MASTER_KEY','BARK_MASTER_KEY'
$utf8 = New-Object System.Text.UTF8Encoding($false, $true)

function Add-ConfigProblem([string]$Field, [string]$Message) {
    if ($null -eq $Problems) { throw $Message }
    $Problems[$Field] = $Message
}

# 新项目配置开始。只有明确指定新项目时才生成密钥，正常启动绝不修改本机文件。
if ($NewProject) {
    if (Test-Path -LiteralPath $privateFile) { throw '本机配置已存在，已保留原文件，不会重新生成密钥。' }
    $content = [IO.File]::ReadAllText($example, $utf8)
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        foreach ($key in $keys) {
            if ([Environment]::GetEnvironmentVariable($key)) { throw "环境中已设置 $key，请保留原密钥并手工配置已有项目。" }
            $bytes = New-Object byte[] 32
            $rng.GetBytes($bytes)
            $content = $content -replace "(?m)^$key=(?=\r?$)", ($key + '=' + [Convert]::ToBase64String($bytes))
        }
    } finally { $rng.Dispose() }
    # 即使两个窗口同时操作，也只有第一个能创建文件。中途失败时不覆盖已有内容。
    $stream = [IO.File]::Open($privateFile, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
    try {
        $encoded = $utf8.GetBytes($content.Replace('公共示例。真实参数只写在 config/local.env，切勿把密码填到这份示例。','本机私有配置。请妥善备份，不要分享或提交。'))
        $stream.Write($encoded, 0, $encoded.Length)
    } finally { $stream.Dispose() }
    Write-Host '已创建 config/local.env。请填写 DB_USERNAME 和 DB_PASSWORD，再检查配置。'
    return
}
# 新项目配置结束。

# 读取开始。只把文件当作文本，密码中的等号、井号、美元符号和空格都不做命令或变量展开。
function Read-ConfigLines([string]$File, [hashtable]$Allowed) {
    $values = @{}
    $number = 0
    try { $lines = [IO.File]::ReadAllLines($File, $utf8) }
    catch { throw "无法读取 $File，请检查权限并使用 UTF-8 编码。" }
    foreach ($line in $lines) {
        $number++
        if ($line -match '^\s*(#|$)') { continue }
        if ($line -cnotmatch '^([A-Z][A-Z0-9_]*)=(.*)$') { throw "$File 第 $number 行格式错误，请按 名称=值 填写。" }
        $name = $Matches[1]
        if ($values.ContainsKey($name)) { throw "$File 第 $number 行重复设置了 $name。" }
        if ($null -ne $Allowed -and !$Allowed.ContainsKey($name)) { throw "$File 第 $number 行含未知配置名，请对照公共示例。" }
        $values[$name] = $Matches[2]
    }
    return $values
}
$config = Read-ConfigLines $example
$hasFile = Test-Path -LiteralPath $privateFile
if ($hasFile) {
    $local = Read-ConfigLines $privateFile $config
    foreach ($name in $local.Keys) { $config[$name] = $local[$name] }
}
# 手动管理专属 Redis 时只传递本机工具目录和端口，不依赖 MySQL 或 Java 的配置是否已经填好。
if ($RedisOnly) {
    if ($null -eq $Settings) { throw '请通过 scripts/redis.ps1 管理本机 Redis。' }
    foreach ($name in 'LOCAL_REDIS_PORT','SCAFFOLD_REDIS_BIN') {
        $value = [Environment]::GetEnvironmentVariable($name)
        $Settings[$name] = if ($value) { $value } else { $config[$name] }
    }
    return
}
# 只从当前进程读取示例中声明的变量，保留通过终端指定连接参数的用法。
$overrides = @()
foreach ($name in @($config.Keys)) {
    $value = [Environment]::GetEnvironmentVariable($name)
    if (![string]::IsNullOrEmpty($value)) {
        $config[$name] = $value
        $overrides += $name
    }
}
if ($overrides.Count) { Write-Host ('本次优先使用环境变量 ' + ($overrides -join '、')) -ForegroundColor Yellow }
if (!$hasFile -and !$config.JWT_SECRET) { Add-ConfigProblem 'file' '缺少 config/local.env。已有项目请恢复原配置，全新空库请按 README 创建配置。' }
# 读取结束。

# 启动前检查开始。出错时只说明字段和修复办法，不把原始值写进控制台。
foreach ($name in 'PROJECT_NAME','CONDA_ENV','DB_HOST','DB_USERNAME','DB_PASSWORD','DB_TIMEZONE') {
    if ([string]::IsNullOrWhiteSpace($config[$name])) { Add-ConfigProblem $name "请在 config/local.env 或环境中填写 $name。" }
}
if ($config.DB_NAME -notmatch '^[a-zA-Z0-9_]+$') { Add-ConfigProblem 'DB_NAME' 'DB_NAME 仅支持字母、数字和下划线。' }
if ($config.AUTO_OPEN_BROWSER -notin 'true','false') { Add-ConfigProblem 'AUTO_OPEN_BROWSER' 'AUTO_OPEN_BROWSER 仅支持 true 或 false。' }
foreach ($name in 'FRONTEND_HOST','BACKEND_HOST') {
    if ($config[$name] -notin '127.0.0.1','localhost') { Add-ConfigProblem $name "$name 仅允许 127.0.0.1 或 localhost。" }
    # 统一走 IPv4，避免 localhost 在浏览器和代理中分别指向不同地址。
    $config[$name] = '127.0.0.1'
}
$config.ExternalRedis = [bool]($config.REDIS_HOST -or $config.REDIS_PORT -or $config.REDIS_PASSWORD)
if (!$config.REDIS_HOST) { $config.REDIS_HOST = '127.0.0.1' }
if (!$config.REDIS_PORT) { $config.REDIS_PORT = if ($config.ExternalRedis) { '16379' } else { $config.LOCAL_REDIS_PORT } }
foreach ($name in 'FRONTEND_PORT','BACKEND_PORT','DB_PORT','LOCAL_REDIS_PORT','REDIS_PORT') {
    $value = $config[$name]
    if ($value -notmatch '^[1-9][0-9]{0,4}$' -or [int]$value -gt 65535) { Add-ConfigProblem $name "$name 必须在 1 到 65535 之间。" }
}
$ports = @($config.FRONTEND_PORT, $config.BACKEND_PORT)
foreach ($service in 'DB','REDIS') {
    if ($config[$service + '_HOST'] -in 'localhost','127.0.0.1','::1') { $ports += $config[$service + '_PORT'] }
}
if (@($ports | Select-Object -Unique).Count -ne $ports.Count) { Add-ConfigProblem 'ports' '本机服务端口重复，请检查前端、后端、MySQL 和 Redis 配置。' }
if ([string]::IsNullOrWhiteSpace($config.JWT_SECRET) -or $utf8.GetByteCount($config.JWT_SECRET) -lt 32) {
    Add-ConfigProblem 'JWT_SECRET' 'JWT_SECRET 至少需要 32 个 UTF-8 字节，请检查原配置。'
}
foreach ($name in 'MFA_MASTER_KEY','BARK_MASTER_KEY') {
    # 单独使用环境变量的老项目可以继续关闭可选功能。使用本机文件时防止误删密钥后静默启动。
    if (($hasFile -or $config[$name]) -and $config[$name].Trim().Length -lt 32) {
        Add-ConfigProblem $name "$name 至少需要 32 个字符，已有绑定请恢复原密钥。"
    }
}
$used = @()
foreach ($key in $keys) {
    if (!$config[$key]) { continue }
    if ($used -ccontains $config[$key]) { Add-ConfigProblem 'duplicateSecrets' '登录、验证器与 Bark 必须使用不同密钥。' }
    $used += $config[$key]
}
if ($null -ne $Settings) {
    foreach ($name in $config.Keys) { $Settings[$name] = $config[$name] }
}
if ($null -ne $Problems) { return }
$mode = if ($config.ExternalRedis) { '外部' } else { '项目专属' }
Write-Host "配置检查通过。前端 $($config.FRONTEND_PORT)，后端 $($config.BACKEND_PORT)，$mode Redis $($config.REDIS_PORT)。"
# 启动前检查结束。
