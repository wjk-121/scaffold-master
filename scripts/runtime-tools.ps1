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
    foreach ($homeDir in @($env:MAVEN_HOME, $env:M2_HOME, 'D:\devtools\apache-maven-3.9.16')) {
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
