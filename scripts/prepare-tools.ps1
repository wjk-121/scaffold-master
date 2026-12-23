function Get-SetupHash($File,$Algorithm) {
    $hash=[Security.Cryptography.HashAlgorithm]::Create($Algorithm)
    $stream=[IO.File]::OpenRead($File)
    try { return [BitConverter]::ToString($hash.ComputeHash($stream)).Replace('-','') }
    finally { $stream.Dispose(); $hash.Dispose() }
}

# 只在用户目录准备固定版本的便携程序，不覆盖现有安装。缓存和离线包走同一套校验。
function Install-PortableTool($Name) {
    $base=Join-Path $env:LOCALAPPDATA 'ScaffoldMaster\tools'
    [void][IO.Directory]::CreateDirectory($base)
    if ($Name -eq 'maven') {
        $file='apache-maven-3.9.11-bin.zip'
        $url="https://repo.maven.apache.org/maven2/org/apache/maven/apache-maven/3.9.11/$file"
        $algorithm='SHA512'
        $digest='03e2d65d4483a3396980629f260e25cac0d8b6f7f2791e4dc20bc83f9514db8d0f05b0479e699a5f34679250c49c8e52e961262ded468a20de0be254d8207076'
        $program='mvn.cmd'
    } else {
        $file='Redis-8.10.2-Windows-x64-msys2.zip'
        $url="https://github.com/redis-windows/redis-windows/releases/download/8.10.2/$file"
        $algorithm='SHA256'
        $digest='7c8cebd50347eaa1d9e784da842ed47a4f33394637835531d6614777b950ee85'
        $program='redis-server.exe'
    }
    $zip=Join-Path $base $file
    if (!(Test-Path -LiteralPath $zip)) {
        if ($env:SCAFFOLD_OFFLINE -eq '1') { throw "离线模式缺少 $file，请放入 $base" }
        $tmp="$zip.$([guid]::NewGuid()).tmp"
        try {
            foreach ($attempt in 1..3) {
                try { Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $tmp -TimeoutSec 120; break }
                catch { if ($attempt -eq 3) { throw }; Start-Sleep -Seconds 2 }
            }
            if ((Get-SetupHash $tmp $algorithm) -ne $digest) { throw '下载校验失败' }
            [IO.File]::Move($tmp,$zip)
        } finally { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } }
    }
    if ((Get-SetupHash $zip $algorithm) -ne $digest) { throw '缓存校验失败' }
    $dest=Join-Path $base "$Name-$($digest.Substring(0,12))"
    if (!(Test-Path -LiteralPath $dest)) { Expand-Archive -LiteralPath $zip -DestinationPath $dest }
    $exe=Get-ChildItem -LiteralPath $dest -Filter $program -File -Recurse | Select-Object -First 1
    if (!$exe) { throw '解压不完整，请核对工具目录' }
    return $exe.DirectoryName
}

function Initialize-Tools($Plan) {
    Set-BackendToolPath
    $conda=(Get-Command conda.exe -ErrorAction SilentlyContinue).Source
    if ($env:SCAFFOLD_CONDA_EXE) { $conda=$env:SCAFFOLD_CONDA_EXE }
    if (!$conda) {
        foreach ($dir in 'anaconda3','miniconda3','miniforge3') {
            $candidate=Join-Path $env:USERPROFILE "$dir\Scripts\conda.exe"
            if (Test-Path -LiteralPath $candidate) { $conda=$candidate; break }
        }
    }
    if (!$conda) { throw '请从 conda.io 安装 Miniconda，或设置 SCAFFOLD_CONDA_EXE' }
    $version=Invoke-Probe $conda '--version' @{} 30000
    Write-Host "Conda    $version    $conda"
    foreach ($tool in 'java.exe','javac.exe') {
        $path=Get-BackendToolPath $tool
        if (!$path -or (Invoke-Probe $path '-version' @{}) -notmatch '(?m)(?:version "|javac )(\d+)' -or [int]$Matches[1] -lt 17) {
            throw '请从 Adoptium 安装 JDK 17+ 或设置 JAVA_HOME 后重试'
        }
        Write-Host "$tool    $path"
    }
    if (!(Get-Command git.exe -ErrorAction SilentlyContinue)) { Write-Host '未安装 Git，可从 git-scm.com 安装。' }
    $maven=Get-BackendToolPath 'mvn.cmd'
    if (!$maven) { $env:Path="$(Install-PortableTool maven);$env:Path"; $maven=Get-BackendToolPath 'mvn.cmd' }
    $version=(& $maven -v 2>&1) -join ' '
    if ($LASTEXITCODE -or $version -notmatch 'Apache Maven (\d+\.\d+\.\d+)' -or [version]$Matches[1] -lt [version]'3.6.3') { throw '请核对 Maven 3.6.3+ 及 JAVA_HOME' }
    Write-Host "Maven    $maven"
    $redis=$env:SCAFFOLD_REDIS_BIN
    if (!$Plan.external) {
        if (!$redis -and (Test-Path -LiteralPath $redisDefaultDirectory)) { $redis=$redisDefaultDirectory }
        if (!$redis) { $cmd=Get-Command redis-server.exe -ErrorAction SilentlyContinue; if ($cmd) { $redis=Split-Path -Parent $cmd.Source } }
        if (!$redis) { $redis=Install-PortableTool redis }
        foreach ($tool in 'redis-server.exe','redis-cli.exe') {
            $version=Invoke-Probe (Join-Path $redis $tool) '--version' @{}
            if ($version -notmatch '(\d+)\.(\d+)\.\d+' -or [version]$Matches[0] -lt [version]'6.2') { throw '请核对 Redis 6.2+ 安装目录' }
        }
    }
    if (!(Test-ServicePort '127.0.0.1' $Plan.mysql)) { throw 'MySQL 未监听，请通过 MySQL Configurator 配置并启动服务，核对端口' }
    return @{Conda=$conda; Redis=$redis; Maven=$maven}
}
