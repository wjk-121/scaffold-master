# 完整启动和环境检查共用这份工具定位规则。只影响当前 PowerShell 进程，不设置系统环境变量。

# 只复用已安装的 Redis 程序，不读取该目录里的旧配置或业务数据。
$redisDefaultDirectory = 'D:\devtools\redis\Redis-8.10.2-Windows-x64-msys2'

# 优先使用手动指定的 Conda 环境目录，否则按环境名称在默认目录中查找。不要回退到系统 Node。
function Get-FrontendDirectory([hashtable]$Config) {
    if ($Config.SCAFFOLD_NODE_ENV) { return $Config.SCAFFOLD_NODE_ENV }
    return Join-Path $env:USERPROFILE "anaconda3\envs\$($Config.CONDA_ENV)"
}

# 沿用原来的 Java 和 Maven 查找顺序。环境检查和双击启动应找到同一套开发工具。
function Set-BackendToolPath {
    if (!$env:JAVA_HOME -and (Test-Path -LiteralPath 'C:\Program Files\Java\jdk-21\bin\javac.exe')) {
        $env:JAVA_HOME = 'C:\Program Files\Java\jdk-21'
    }
    if ($env:JAVA_HOME) { $env:Path = "$env:JAVA_HOME\bin;$env:Path" }
    if (Get-Command mvn.cmd -ErrorAction SilentlyContinue) { return }
    $portable = Join-Path $env:LOCALAPPDATA 'ScaffoldMaster\tools\maven-03e2d65d4483\apache-maven-3.9.11'
    foreach ($homeDir in @($env:MAVEN_HOME, $env:M2_HOME, 'D:\devtools\apache-maven-3.9.16',$portable)) {
        if ($homeDir -and (Test-Path -LiteralPath "$homeDir\bin\mvn.cmd")) {
            $env:Path = "$homeDir\bin;$env:Path"
            break
        }
    }
}

# 检查和启动都只取一个实际程序路径。Windows 可能同时列出 JDK 目录和 Oracle 公共入口，
# 若把多个结果直接转成字符串，两个路径会拼在一起，导致明明已安装却无法执行。
function Get-BackendToolPath([ValidateSet('java.exe','javac.exe','mvn.cmd')][string]$Name) {
    if ($Name -ne 'mvn.cmd' -and $env:JAVA_HOME) {
        # 明确指定了 JDK 时不混用另一套编译器，路径不对由调用方提示修正。
        $file = [IO.Path]::Combine($env:JAVA_HOME, 'bin', $Name)
        if ([IO.File]::Exists($file)) { return [IO.Path]::GetFullPath($file) }
        return
    }
    $command = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }
}

# 两秒内仅尝试一次连接。能建立连接还不能说明账号、权限或表结构正确。
function Test-ServicePort([string]$Address, [int]$Port) {
    $client = New-Object Net.Sockets.TcpClient
    try { return ($client.ConnectAsync($Address,$Port).Wait(2000) -and $client.Connected) }
    catch { return $false }
    finally { $client.Dispose() }
}

# 外部检查开始。仅在指定的检查进程中注入需要的连接参数。原始错误可能包含账号，不直接输出。
# 同时接收两个输出流并设置最长等待时间。超时只结束自己刚创建的检查工具。
function Invoke-Probe([string]$Program, [string]$Arguments, [hashtable]$Variables, [int]$Timeout = 10000, [string]$WorkingDirectory = $root) {
    $process = New-Object Diagnostics.Process
    try {
        $info = $process.StartInfo
        $info.FileName = $Program
        $info.Arguments = $Arguments
        $info.WorkingDirectory = $WorkingDirectory
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $info.RedirectStandardOutput = $true
        $info.RedirectStandardError = $true
        # 从初始化菜单单独调用时也要隔离终端已有的密钥，再按本次检查需要传入参数。
        foreach ($name in 'DB_USERNAME','DB_PASSWORD','JWT_SECRET','MFA_MASTER_KEY','BARK_MASTER_KEY','REDIS_PASSWORD','REDISCLI_AUTH','MYSQL_PWD') {
            $info.EnvironmentVariables.Remove($name)
        }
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
# 外部检查结束

# 检查和身份登记都只用本机已缓存的驱动，不触发下载。
function Get-MySqlDriver {
    $repository = Join-Path $env:USERPROFILE '.m2\repository\com\mysql\mysql-connector-j'
    return Get-ChildItem -LiteralPath $repository -File -Recurse -Filter 'mysql-connector-j-*.jar' -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^mysql-connector-j-\d+\.\d+\.\d+\.jar$' -and $_.Directory.Name -match '^\d+\.\d+\.\d+$' } |
        Sort-Object { [version]$_.Directory.Name } -Descending | Select-Object -First 1
}
