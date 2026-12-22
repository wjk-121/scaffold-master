# Windows PowerShell 5.1 与 PowerShell 7 共用。只检查当前项目，不安装依赖、不建库、不启动或关闭服务。
# 首次初始化传入一张空白报告表和是否为新目录的判断。单独运行时仍执行全部七组检查。
param([hashtable]$InitializationReport)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$originalDirectory = Get-Location
$front = Join-Path $root 'scaffold-vue'
$config = @{}
$problems = @{}
$counts = @{ '正常'=0; '提示'=0; '异常'=0; '未验'=0 }
$preflight = $null -ne $InitializationReport
$fresh = $preflight -and $InitializationReport.Fresh
if ($preflight) {
    $counts['待准备'] = 0
    $counts['已跳过'] = 0
}
$tools = @{}

# 输出开始。未验表示还缺检查条件，不能把“跳过”计作通过。每组失败后继续检查下一组。
function Show-Result([string]$State, [string]$Text) {
    $colors = @{ '正常'='Green'; '提示'='Cyan'; '异常'='Red'; '未验'='Yellow'; '待准备'='Yellow'; '已跳过'='DarkCyan' }
    $counts[$State]++
    Write-Host "  [$State] $Text" -ForegroundColor $colors[$State]
}
function Invoke-Section([string]$Title, [scriptblock]$Check) {
    Write-Host ""
    Write-Host $Title -ForegroundColor Cyan
    try { & $Check }
    catch { Show-Result '异常' '检查未能完成，请核对这一组的工具、文件路径和访问权限。' }
}
function Test-ProjectFiles([string[]]$Paths) {
    foreach ($relative in $Paths) {
        if (!(Test-Path -LiteralPath (Join-Path $root $relative) -PathType Leaf)) {
            Show-Result '异常' "缺少 $relative，请从完整项目恢复。"
        }
    }
}
# 输出结束。

# 外部检查开始。仅在指定的检查进程中注入需要的连接参数。原始错误可能包含账号，不直接输出。
# 同时接收两个输出流并设置最长等待时间。超时只结束自己刚创建的检查工具。
function Invoke-Probe([string]$Program, [string]$Arguments, [hashtable]$Variables, [int]$Timeout = 10000) {
    $process = New-Object Diagnostics.Process
    try {
        $info = $process.StartInfo
        $info.FileName = $Program
        $info.Arguments = $Arguments
        $info.WorkingDirectory = $root
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $info.RedirectStandardOutput = $true
        $info.RedirectStandardError = $true
        foreach ($key in $Variables.Keys) { $info.EnvironmentVariables[$key] = $Variables[$key] }
        [void]$process.Start()
        $output = $process.StandardOutput.ReadToEndAsync()
        $errors = $process.StandardError.ReadToEndAsync()
        if (!$process.WaitForExit($Timeout)) {
            $process.Kill()
            throw '检查工具超时。'
        }
        if ($process.ExitCode -ne 0) { throw '检查工具返回错误。' }
        # java -version 通常写到标准错误流，javac 可能写到标准输出。只在查版本时合并，
        # 由调用方提取版本号，数据库与 Redis 的原始错误仍不返回。
        if ($Arguments -eq '-version') { return ($output.Result + [Environment]::NewLine + $errors.Result).Trim() }
        return $output.Result.Trim()
    } finally { $process.Dispose() }
}
# 外部检查结束。

# 统一配置开始。文件格式无法解析时不能猜测地址。能读取的配置则按字段分组，互不影响。
Write-Host '============ 通用后台管理系统 · 环境检查 ============' -ForegroundColor Cyan
Write-Host '仅检查，不安装、不修改数据、不启停服务。'
try {
    & (Join-Path $PSScriptRoot 'runtime-config.ps1') -ProjectRoot $root -Settings $config -Problems $problems
} catch {
    $reason = $_.Exception.Message
    if ($reason -notmatch '第 \d+ 行|无法读取 .+请检查权限') { $reason = '无法加载配置，请核对公共示例、本机配置和 scripts 目录。' }
    $problems['file'] = $reason
}
# 防止终端里预设的密钥传给版本查询工具。直接运行 ps1 时也要在退出前恢复原终端设置。
$saved = @{}
$privateNames = 'DB_USERNAME','DB_PASSWORD','JWT_SECRET','MFA_MASTER_KEY','BARK_MASTER_KEY','REDIS_PASSWORD','REDISCLI_AUTH','MYSQL_PWD'
foreach ($name in ($privateNames + @('Path','JAVA_HOME','SCAFFOLD_REDIS_BIN'))) {
    $saved[$name] = [Environment]::GetEnvironmentVariable($name)
}
try {
    Set-Location -LiteralPath $root
    foreach ($name in $privateNames) {
        [Environment]::SetEnvironmentVariable($name, $null, 'Process')
    }
    if (!(Test-Path -LiteralPath (Join-Path $PSScriptRoot 'runtime-tools.ps1') -PathType Leaf)) {
        Show-Result '异常' '缺少 scripts/runtime-tools.ps1，请从同一版本的项目中恢复。'
    } else {
        . (Join-Path $PSScriptRoot 'runtime-tools.ps1')
    }
    # 统一配置结束。

    Invoke-Section '[01] 系统和项目目录' {
        Show-Result '正常' "Windows · PowerShell $($PSVersionTable.PSVersion)"
        Show-Result '正常' "项目根目录 $root"
        Test-ProjectFiles @('启动.bat','scripts\redis.ps1','scripts\CheckDatabase.java','config\local.example.env')
        if ([IO.File]::Exists((Join-Path $root '启动.bat'))) { Show-Result '正常' '可以读取中文路径下的启动入口。' }
        if ((Get-Command conda.exe -ErrorAction SilentlyContinue) -or (Test-Path -LiteralPath "$env:USERPROFILE\anaconda3\Scripts\conda.exe")) {
            Show-Result '正常' '已找到 Conda 环境管理工具。'
        } elseif ($fresh) { Show-Result '待准备' '未找到 Conda 管理工具，新建独立环境前需要准备。' }
        else { Show-Result '提示' '未找到 Conda 管理工具。已有独立环境可直接使用，安装或新建环境时请检查 Conda。' }
    }

    Invoke-Section '[02] 前端运行环境' {
        Test-ProjectFiles @('scaffold-vue\package.json','scaffold-vue\package-lock.json','scaffold-vue\vite.config.ts')
        if (!$config.Count -or $problems.CONDA_ENV) {
            Show-Result '未验' '请先修复本机配置，再核对前端环境。'
        } else {
            $dir = Get-FrontendDirectory $config
            $node = Join-Path $dir 'node.exe'
            $isConda = Test-Path -LiteralPath (Join-Path $dir 'conda-meta') -PathType Container
            if ($isConda) {
                Show-Result '正常' "Conda 环境 $dir"
            } elseif ($fresh -and !$config.SCAFFOLD_NODE_ENV -and !$env:CONDA_ENV) {
                Show-Result '待准备' '尚未创建项目 Conda 环境，本次不检查 Node.js 和 npm 版本。'
            } else {
                Show-Result '异常' '没有找到独立 Conda 环境，请检查 CONDA_ENV 或 SCAFFOLD_NODE_ENV。'
                Show-Result '未验' '无法确认 Conda 环境，不运行该目录中的 Node.js 和 npm。'
            }
            if ($isConda -and !(Test-Path -LiteralPath $node -PathType Leaf)) {
                Show-Result '异常' '环境中缺少 node.exe，请在指定 Conda 环境安装 Node.js 22 或更高版本。'
            } elseif ($isConda) {
                try {
                    $version = Invoke-Probe $node '--version' @{}
                    if ($version -match '^v(\d+)\.\d+\.\d+$' -and [int]$Matches[1] -ge 22) {
                        Show-Result '正常' "Node.js $version"
                    } else { Show-Result '异常' 'Node.js 版本不符合要求，请升级到 22 或更高版本。' }
                } catch { Show-Result '异常' '无法运行指定环境的 node.exe，请检查安装是否完整。' }
                try {
                    if (!(Test-Path -LiteralPath (Join-Path $dir 'npm.cmd') -PathType Leaf)) { throw '缺少 npm。' }
                    # 用环境内的 Node 调用 npm 的版本命令，关闭更新提示和日志。
                    $cli = Join-Path $dir 'node_modules\npm\bin\npm-cli.js'
                    $version = Invoke-Probe $node ('"' + $cli + '" --version') @{npm_config_update_notifier='false'; npm_config_logs_max='0'}
                    if ($version -notmatch '^\d+\.\d+\.\d+$') { throw '版本未知。' }
                    Show-Result '正常' "npm $version"
                } catch { Show-Result '异常' '指定环境的 npm 不可用，请核对 npm.cmd、npm 包和 Node.js。' }
            }
        }

        # 逐个核对 package.json 的直接依赖，区分启动脚本会自动补齐和需要手动修复的情况。
        $manifest = Get-Content -LiteralPath (Join-Path $front 'package.json') -Raw -Encoding UTF8 | ConvertFrom-Json
        $packages = @($manifest.dependencies.PSObject.Properties.Name) + @($manifest.devDependencies.PSObject.Properties.Name)
        $missing = @($packages | Where-Object { !(Test-Path -LiteralPath (Join-Path $front "node_modules\$_\package.json")) })
        if ($fresh -and !(Test-Path -LiteralPath (Join-Path $front 'node_modules'))) {
            Show-Result '待准备' '前端依赖尚未安装。'
        } elseif (!(Test-Path -LiteralPath (Join-Path $front 'node_modules\.bin\vite.cmd')) -or $missing -contains '@floating-ui/dom') {
            Show-Result '提示' '前端依赖尚不完整，双击启动会尝试按锁文件安装，请保证网络可用。'
        } elseif ($missing.Count) {
            Show-Result '异常' "缺少前端依赖 $($missing -join '、')。请在指定 Conda 环境的 scaffold-vue 目录运行 npm ci。"
        } else { Show-Result '正常' "前端直接依赖 $($packages.Count) 项及 Vite 入口均存在。" }
    }

    Invoke-Section '[03] 后端运行环境' {
        Test-ProjectFiles @('scaffold-system\pom.xml','scaffold-system\scaffold-admin\pom.xml',
            'scaffold-system\scaffold-admin\src\main\resources\application.yml',
            'scaffold-system\scaffold-admin\src\main\resources\application-dev.yml')
        $fromEnvironment = [bool]$env:JAVA_HOME
        Set-BackendToolPath
        $javaSource = if ($fromEnvironment) { '已设置的 JAVA_HOME' }
                      elseif ($env:JAVA_HOME) { '本机自动识别的 JDK' }
                      else { 'Path 搜索顺序' }
        Write-Host "  Java 查找来源：$javaSource"
        # 运行时和编译器都需要 17+，不能只凭 JAVA_HOME 目录存在就认定可用。
        foreach ($program in 'java.exe','javac.exe') {
            $path = Get-BackendToolPath $program
            if (!$path) {
                if ($env:JAVA_HOME) { Show-Result '异常' "JAVA_HOME 下找不到 bin\$program，请指定 JDK 根目录，路径末尾不要加 bin。" }
                elseif ($fresh) { Show-Result '待准备' "未找到 $program，需要准备 JDK 17+。" }
                else { Show-Result '异常' "未找到 $program，请安装 JDK 17+ 并设置 JAVA_HOME 或 Path。" }
                continue
            }
            Write-Host "  $program 路径：$path"
            try { $version = Invoke-Probe $path '-version' @{} }
            catch { Show-Result '异常' "$program 已找到但运行失败，请检查执行权限和安装是否完整。"; continue }
            # 兼容 java version "21.0.1"、openjdk version "17"、javac 21.0.1 和旧版 1.8。
            if ($version -notmatch '(?m)^\s*(?:java|openjdk|javac)\s+(?:version\s+)?"?((?:1\.)?(\d+)(?:[._]\d+)*)') {
                Show-Result '异常' "$program 可执行，但无法识别版本，请核对以上程序路径。"
                continue
            }
            $number = $Matches[1]
            if ([int]$Matches[2] -lt 17) {
                Show-Result '异常' "$program 版本 $number 低于 17，请改用 JDK 17 或更高版本。"
                continue
            }
            Show-Result '正常' "$program 版本 $number"
            $tools[$program] = $path
        }
        $maven = Get-BackendToolPath 'mvn.cmd'
        if (!$maven -and $fresh -and !$env:MAVEN_HOME -and !$env:M2_HOME) { Show-Result '待准备' '尚未找到 Maven。' }
        elseif (!$maven) { Show-Result '异常' '未找到 mvn.cmd，请检查 MAVEN_HOME、M2_HOME 和 Path。' }
        elseif ($fresh -and !$tools['java.exe']) { Show-Result '已跳过' '找到 Maven，待 Java 可用后再检查版本。' }
        else {
            Write-Host "  Maven 路径：$maven"
            try {
                $version = (& $maven -v 2>$null) -join ' '
                if ($LASTEXITCODE -ne 0) { throw '版本命令执行失败。' }
                if ($version -match 'Apache Maven (\d+\.\d+\.\d+)') { Show-Result '正常' "Maven $($Matches[1])" }
                else { Show-Result '异常' 'Maven 可执行，但无法识别版本，请核对以上程序路径。' }
            } catch { Show-Result '异常' '已找到 Maven 但运行失败，请核对 JAVA_HOME 与 Maven 安装目录。' }
        }
        if (!(Test-Path -LiteralPath 'scaffold-system\scaffold-admin\src\main\resources\application-dev.yml')) { return }
        Show-Result '正常' '已找到后端开发配置。'
    }

    Invoke-Section '[04] MySQL 服务、数据库和表结构' {
        Test-ProjectFiles @('scaffold-system\sql\V1__init_schema.sql','scaffold-system\sql\V2__system_defaults.sql',
            'scaffold-system\sql\V3__access.sql','scaffold-system\sql\V4__auth_factor.sql')
        # 初始化还没有确认资源归属。只核对仓库内的文件，不向配置中的目标发起连接。
        if ($preflight) {
            Show-Result '已跳过' '项目身份尚未核实，未连接 MySQL，未检查数据库内容。'
            return
        }
        if (!$config.Count -or ($problems.Keys -match '^DB_') -or ($problems.ports -and $config.DB_PORT -in $config.FRONTEND_PORT,$config.BACKEND_PORT,$config.REDIS_PORT)) {
            Show-Result '未验' '请先修复数据库配置或本机端口冲突，再检查 MySQL。'
            return
        }
        # 不允许把连接串选项混入主机字段。只连接配置指定的单一服务。
        if ($config.DB_HOST -notmatch '^[a-z0-9_.-]+$|^\[[0-9a-f:]+\]$') {
            Show-Result '异常' 'DB_HOST 应为主机名或 IP 地址，不要填写连接串。'
            return
        }
        if (!(Test-ServicePort $config.DB_HOST $config.DB_PORT)) {
            Show-Result '异常' "MySQL 端口 $($config.DB_PORT) 无法连接，请检查 MySQL 服务、DB_HOST 和 DB_PORT。"
            return
        }
        Show-Result '正常' "MySQL 配置端口 $($config.DB_PORT) 可连接。"
        if (!$tools['java.exe'] -or !$tools['javac.exe']) {
            Show-Result '未验' '请先修复 JDK，再核对数据库账号和表结构。'
            return
        }
        # 从常用 Maven 缓存选取已下载的数字版本驱动，不下载软件，不调用数据库初始化工具。
        $repository = Join-Path $env:USERPROFILE '.m2\repository\com\mysql\mysql-connector-j'
        $driver = Get-ChildItem -LiteralPath $repository -File -Recurse -Filter 'mysql-connector-j-*.jar' -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^mysql-connector-j-\d+\.\d+\.\d+\.jar$' -and $_.Directory.Name -match '^\d+\.\d+\.\d+$' } |
            Sort-Object { [version]$_.Directory.Name } -Descending | Select-Object -First 1
        if (!$driver) {
            Show-Result '未验' '默认 Maven 缓存中没有 MySQL 驱动。请先准备后端依赖，再检查数据库。'
            return
        }
        $dbEnv = @{}
        foreach ($key in 'DB_HOST','DB_PORT','DB_NAME','DB_USERNAME','DB_PASSWORD','DB_TIMEZONE') { $dbEnv[$key] = $config[$key] }
        try {
            $argsText = '-Dfile.encoding=UTF-8 --class-path "' + $driver.FullName + '" scripts\CheckDatabase.java'
            $result = Invoke-Probe $tools['java.exe'] $argsText $dbEnv 20000
        } catch {
            Show-Result '未验' '数据库检查程序无法运行或超时，请核对 JDK、MySQL 驱动及 scripts/CheckDatabase.java。'
            return
        }
        # Java 只回传固定状态。按编号区分认证失败、库不存在和缺少读取权限。
        foreach ($line in ($result -split '\r?\n')) {
            switch -Regex ($line) {
                '^VERSION (\d+\.\d+)$' {
                    $version = $Matches[1]
                    if ([version]$version -lt [version]'5.7') { Show-Result '异常' 'MySQL 版本低于 5.7，请升级。' }
                    else { Show-Result '正常' "MySQL $version，已连接数据库 $($config.DB_NAME)。" }
                }
                '^SCHEMA (\d+) (\d+)$' { Show-Result '正常' "模板所需的 $($Matches[1]) 张表和 $($Matches[2]) 个字段名称、基本类型符合要求。" }
                '^DIFF (\d+) ([a-z0-9_.]+)$' { Show-Result '异常' "缺少字段或类型不符共 $($Matches[1]) 处，首项为 $($Matches[2])。请核对目标库、读取权限和升级记录。" }
                '^BOUND$' { Show-Result '正常' '安装记录与当前库名和 MySQL 实例一致。' }
                '^WRONG_INSTANCE$' { Show-Result '异常' '安装记录缺失或与当前库不符，请先核对 DB_NAME 和数据库来源，勿直接重建。' }
                '^DEFAULTS$' { Show-Result '正常' '内置超级管理员角色与菜单均存在。' }
                '^NO_DEFAULTS$' { Show-Result '异常' '缺少超级管理员角色或菜单，请核对 V2 系统基础数据。' }
                '^SQL 1045$' { Show-Result '异常' 'MySQL 拒绝登录，请检查 DB_USERNAME、DB_PASSWORD 和账号允许的来源。' }
                '^SQL 1049$' { Show-Result '异常' '找不到指定数据库，请核对 DB_NAME 和首次初始化进度。' }
                '^SQL (1044|1142)$' { Show-Result '异常' '当前 MySQL 账号缺少目标库或相关表的读取权限。' }
                '^SQL (?!1045$|1049$|1044$|1142$)(\d+)$' { Show-Result '异常' "数据库检查失败，MySQL 编号 $($Matches[1])。请检查服务、连接参数和表结构。" }
                default { Show-Result '未验' '无法完成数据库检查，请核对 MySQL 驱动和项目建表脚本。' }
            }
        }
    }

    Invoke-Section '[05] Redis 服务和持久化配置' {
        if ($preflight) {
            Test-ProjectFiles @('config\redis.local.conf')
            Show-Result '已跳过' '项目身份尚未核实，未访问 Redis 实例或密码文件。'
            return
        }
        if (!$config.Count -or ($problems.Keys -match '^(LOCAL_)?REDIS_') -or ($problems.ports -and $config.REDIS_PORT -in $config.FRONTEND_PORT,$config.BACKEND_PORT,$config.DB_PORT)) {
            Show-Result '未验' '请先修复 Redis 配置或端口冲突。'
            return
        }
        $port = [int]$config.REDIS_PORT
        $address = $config.REDIS_HOST
        $env:SCAFFOLD_REDIS_BIN = $config.SCAFFOLD_REDIS_BIN
        if ($config.ExternalRedis) {
            if ($address -notmatch '^[a-z0-9:][a-z0-9_.:-]*$') { Show-Result '异常' '请核对 REDIS_HOST，仅填写主机名或 IP。'; return }
            if (!(Test-ServicePort $address $port)) {
                Show-Result '异常' "外部 Redis 端口 $port 不可达，请检查服务和连接配置，项目不会代为启动。"
                return
            }
            Show-Result '正常' "外部 Redis 端口 $port 可连接。"
            $cli = if ($config.SCAFFOLD_REDIS_BIN) { Join-Path $config.SCAFFOLD_REDIS_BIN 'redis-cli.exe' }
                   elseif (Test-Path -LiteralPath $redisDefaultDirectory) { Join-Path $redisDefaultDirectory 'redis-cli.exe' }
                   else { (Get-Command redis-cli.exe -ErrorAction SilentlyContinue).Source }
            if (!$cli -or !(Test-Path -LiteralPath $cli -PathType Leaf)) {
                Show-Result '未验' '缺少 redis-cli.exe，请设置 SCAFFOLD_REDIS_BIN 后再核对外部 Redis 认证与角色。'
                return
            }
            $password = $config.REDIS_PASSWORD
        } else {
            # 只读分支会先核对端口归属、工具路径及已有密码文件。未运行时绝不向未知进程发送密码。
            $file = Join-Path $root 'config\redis.local.conf'
            if (!(Test-Path -LiteralPath $file -PathType Leaf)) { Show-Result '异常' '请恢复 config/redis.local.conf。'; return }
            $lines = Get-Content -LiteralPath $file -Encoding UTF8
            foreach ($rule in 'bind 127.0.0.1','protected-mode yes','include ./auth.conf','dir ./','appendonly yes','appendfsync everysec') {
                $directive = ($rule -split ' ')[0]
                $found = @($lines | Where-Object { $_ -match "^\s*$directive\s+" })
                if ($found.Count -ne 1 -or ($found[0].Trim() -replace '\s+', ' ') -ne $rule) {
                    Show-Result '异常' "请对照项目模板核对 redis.local.conf 中的 $directive 设置。"
                }
            }
            $inspect = @{}
            try { & (Join-Path $PSScriptRoot 'redis.ps1') -ProjectRoot $root -Port $port -Inspect $inspect }
            catch {
                # 仅显示管理脚本主动给出的固定提示，系统异常可能带有文件内容。
                if ($_.Exception.Message -match '^(找不到 Redis|请核对 Redis|请先停止原端口|无法确认该 Redis|数据目录中|本机 Redis 密码文件|[0-9]+ 端口被其他服务占用)') {
                    Show-Result '异常' $_.Exception.Message
                } else { Show-Result '异常' '请核对项目 Redis 的进程记录、工具目录及端口归属，不要删除已有数据。' }
                return
            }
            Show-Result '正常' "项目专属 Redis 工具已找到，端口 $port。"
            if (!$inspect.Running) {
                Show-Result '提示' '专属 Redis 待启动，启动.bat 会自动处理。本次只检查配置，不验证在线读写。'
                return
            }
            $cli = $inspect.Cli
            $password = $inspect.Password
        }

        # 只读 PING 和 INFO。只报告能确认的连接、角色及持久化状态，不用写入测试键来推断权限。
        $auth = @{}
        if ($password) { $auth.REDISCLI_AUTH = $password }
        $options = "-h $address -p $port --raw"
        try {
            $answer = Invoke-Probe $cli "$options PING" $auth 5000
            if ($answer -ne 'PONG') { throw '无有效响应。' }
            Show-Result '正常' 'Redis 已响应 PONG。'
        } catch { Show-Result '异常' 'Redis 未正常响应，请检查服务、认证和命令权限。'; return }
        try {
            $role = Invoke-Probe $cli "$options INFO replication" $auth 5000
            if ($role -match '(?m)^role:master\r?$') { Show-Result '正常' '已连接 Redis 主节点，未执行写入。' }
            elseif ($role -match '(?m)^role:(slave|replica)\r?$') { Show-Result '异常' '当前为副本，请核对是否配置了可写主节点。' }
            else { Show-Result '未验' '无法读取 Redis 角色，请核对 INFO 权限。' }
            if (!$config.ExternalRedis) {
                $info = Invoke-Probe $cli "$options INFO persistence" $auth 5000
                if ($info -match '(?m)^aof_enabled:1\r?$' -and $info -match '(?m)^aof_last_write_status:ok\r?$') {
                    Show-Result '正常' 'Redis 追加持久化已开启，最近写入状态正常。'
                } else { Show-Result '异常' '请核对项目 Redis 的持久化状态与 redis.log。' }
            }
        } catch { Show-Result '未验' '无法读取 Redis 运行状态，请核对 INFO 权限和服务状态。' }
    }

    Invoke-Section '[06] 前后端运行端口' {
        # 只检查本机监听记录，不把正在运行的程序误判成可用端口，也不结束任何已有进程。
        $listeners = [Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners()
        foreach ($field in 'FRONTEND_PORT','BACKEND_PORT') {
            $label = if ($field -eq 'FRONTEND_PORT') { '前端' } else { '后端' }
            if (!$config.Count -or $problems[$field]) { Show-Result '未验' "请先核对 $field。"; continue }
            $port = [int]$config[$field]
            if ($listeners | Where-Object { $_.Port -eq $port -and $_.Address.ToString() -in '127.0.0.1','0.0.0.0','::' }) {
                Show-Result '异常' "$label 端口 $port 已占用。若项目已运行请勿重复启动，否则请核对占用程序或调整 $field。"
            } elseif ($problems.ports) {
                Show-Result '提示' "$label 端口 $port 未监听，仍需先解决配置中的端口重复。"
            } else { Show-Result '正常' "$label 端口 $port 当前可用。" }
        }
    }

    Invoke-Section '[07] 本机配置、密钥和运行目录' {
        foreach ($key in ($problems.Keys | Sort-Object)) {
            # 只放宽新目录中确实缺失的字段。示例损坏、已有密钥过短等仍须原样报错。
            if ($fresh -and $config.Count -and $key -eq 'file' -and !(Test-Path -LiteralPath 'config\local.env')) {
                Show-Result '待准备' '尚无 config/local.env，本次不会创建。'
            } elseif ($fresh -and $key -in 'DB_USERNAME','DB_PASSWORD','JWT_SECRET' -and !$config[$key]) {
                Show-Result '待准备' "$key 尚未设置。"
            } else { Show-Result '异常' $problems[$key] }
        }
        if ($config.Count) {
            if (Test-Path -LiteralPath 'config\local.env' -PathType Leaf) { Show-Result '正常' '已读取 config/local.env。' }
            elseif (!$problems.file) { Show-Result '提示' '未使用本机文件，已读取进程环境变量。' }
            foreach ($key in 'JWT_SECRET','MFA_MASTER_KEY','BARK_MASTER_KEY') {
                if ($problems[$key] -or $problems.duplicateSecrets) { continue }
                if ($config[$key]) { Show-Result '正常' "$key 已配置，长度符合要求。" }
                else { Show-Result '提示' "$key 未启用，请确认没有需保留的旧绑定。" }
            }
        }
        if (Test-Path -LiteralPath '.git') {
            if (Get-Command git.exe -ErrorAction SilentlyContinue) {
                & git.exe check-ignore -q -- config/local.env
                if ($LASTEXITCODE -eq 0) { Show-Result '正常' 'Git 已忽略本机私有配置。' }
                else { Show-Result '异常' '请检查 Git 跟踪状态及 .gitignore，确认私有配置未纳入版本管理。' }
            } else { Show-Result '未验' '未找到 Git，无法确认私有配置是否受保护。' }
        }
        foreach ($directory in 'runtime','runtime\redis') {
            if ((Test-Path -LiteralPath $directory) -and !(Test-Path -LiteralPath $directory -PathType Container)) {
                Show-Result '异常' "$directory 被同名文件占用，请先核对原文件。"
                return
            }
        }
        if (Test-Path -LiteralPath 'runtime' -PathType Container) { Show-Result '正常' '运行目录已存在，本次未写入文件。' }
        else { Show-Result '提示' '运行目录尚未创建，首次启动项目专属 Redis 时自动创建。' }
    }

    # 汇总开始。退出码供后续脚本使用，双击时由批处理保留窗口。
    if ($preflight) {
        # 仅回传数字，配置值留在当前脚本作用域。由初始化主入口统一处理结果与退出码。
        $InitializationReport.Counts = $counts
        return
    }
    Write-Host ''
    Write-Host "检查完成    正常 $($counts['正常'])    提示 $($counts['提示'])    异常 $($counts['异常'])    未验 $($counts['未验'])"
    if ($counts['异常']) {
        Write-Host '请按上方异常提示处理后再检查。正在运行的项目无需重复启动。' -ForegroundColor Red
        exit 1
    }
    if ($counts['未验']) {
        Write-Host '部分项目尚未确认，请补齐检查条件后重试。' -ForegroundColor Yellow
        exit 2
    }
    Write-Host '未发现阻止启动的问题。请留意上方提示，可双击启动.bat。' -ForegroundColor Green
    exit 0
    # 汇总结束。
} finally {
    foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name], 'Process') }
    Set-Location -LiteralPath $originalDirectory.Path
}
