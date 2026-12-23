# 不调用系统 Node，不向基础环境装包。旧项目沿用原配置，新环境只认与当前编号一致的归属文件。
function Initialize-FrontendEnvironment($Plan,$Tools,$Id) {
    $dir=ConvertTo-ProjectPath $Plan.prefix
    $owner=Join-Path $dir 'conda-meta\scaffold-owner.json'
    if ((Split-Path -Leaf $dir) -in 'base','PyTorch_GPU' -or (Test-Path -LiteralPath (Join-Path $dir 'Scripts\conda.exe'))) {
        throw '禁止使用基础环境'
    }
    if (!(Test-Path -LiteralPath $dir)) {
        $options=@('create','--yes','--no-default-packages','--prefix',$dir,'nodejs=22')
        if ($env:SCAFFOLD_OFFLINE -eq '1') { $options+='--offline' }
        $options[4]='"'+$dir+'"'
        $null=Invoke-Probe $Tools.Conda ($options -join ' ') @{PYTHONIOENCODING='utf-8'} 600000
        Save-ProjectRecord $owner @{id=$Id}
    }
    if (!(Test-Path -LiteralPath (Join-Path $dir 'conda-meta'))) { throw '目标目录并非独立 Conda 环境' }
    if ((!$Plan.legacy -or (Test-Path -LiteralPath $owner)) -and (!(Test-Path -LiteralPath $owner) -or (Read-ProjectRecord $owner).id -ne $Id)) {
        throw '环境归属不符，请核对已有环境，禁止覆盖'
    }
    $node=Join-Path $dir 'node.exe'
    $npm=Join-Path $dir 'node_modules\npm\bin\npm-cli.js'
    if ((Invoke-Probe $node '--version' @{}) -notmatch '^v(\d+)\.' -or [int]$Matches[1] -lt 22 -or
        (Invoke-Probe $node ('"'+$npm+'" --version') @{npm_config_update_notifier='false'}) -notmatch '^\d+\.') { throw 'Node 22+ 或 npm 版本异常' }
    Write-Host "独立环境可用    $node    $npm"
}

function Initialize-Dependencies($Plan,$Tools) {
    $previous=$env:Path
    Push-Location -LiteralPath (Join-Path $root 'scaffold-vue')
    try {
        $env:Path="$($Plan.prefix);$previous"
        $npm=Join-Path $Plan.prefix 'npm.cmd'
        $lock=(Get-SetupHash (Join-Path $PWD 'package-lock.json') 'SHA256')
        $stamp=Join-Path $root 'runtime\dependencies.json'
        $known=Test-Path -LiteralPath $stamp
        $bad=$false
        if (Test-Path -LiteralPath 'node_modules') {
            $tree=& $npm ls --all --json 2>$null
            $bad=$LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath 'node_modules\.bin\vite.cmd')
        }
        $bad=$bad -or ($known -and (Read-ProjectRecord $stamp).lock -ne $lock)
        if ($bad) {
            if ((Read-SetupInput '依赖损坏或锁文件变化。输入 REPAIR 按锁文件重装 node_modules，其他输入取消') -cne 'REPAIR') { throw '取消' }
        }
        if ($bad -or !(Test-Path -LiteralPath 'node_modules')) {
            $flags=@('ci','--no-audit','--no-fund','--prefer-offline')
            if ($env:SCAFFOLD_OFFLINE -eq '1') { $flags+='--offline' }
            $output=& $npm @flags 2>$null
            if ($LASTEXITCODE) { throw 'npm ci 失败，请检查网络和锁文件一致性' }
            if ((Get-SetupHash (Join-Path $PWD 'package-lock.json') 'SHA256') -ne $lock) { throw '依赖锁文件发生变化' }
        }
        if (!(Test-Path -LiteralPath 'node_modules\.bin\vite.cmd')) { throw '缺少 Vite' }
        Save-ProjectRecord $stamp @{lock=$lock} -Update:$known
    } finally { $env:Path=$previous; Pop-Location }

    # 后端和独立迁移工具都走 Maven 缓存，构建时跳过业务测试，避免提前连接数据库。
    foreach ($module in 'scaffold-admin','scaffold-common','scaffold-framework','scaffold-generator','scaffold-system') {
        if (!(Test-Path -LiteralPath "$root\scaffold-system\$module\pom.xml")) { throw "缺少模块 $module" }
    }
    $argsList=@('-B','-ntp')
    if ($env:SCAFFOLD_OFFLINE -eq '1') { $argsList+='-o' }
    foreach ($job in 'app','migration') {
        $goal=if ($job -eq 'app') { @('-f','scaffold-system/pom.xml','-DskipTests','package') }
              else { @('-f','scripts/migrations.xml','org.apache.maven.plugins:maven-dependency-plugin:3.8.1:copy-dependencies') }
        $output=& $Tools.Maven @argsList @goal 2>$null
        if ($LASTEXITCODE) {
            if ($output -match 'transfer|timeout|Unknown host') { throw 'Maven 网络失败，请核对网络和镜像' }
            if ($output -match 'COMPILATION ERROR') { throw '后端编译失败，请检查源码及 JDK' }
            throw 'Maven 依赖或插件缺失，请核对缓存和仓库'
        }
    }
    if (!(Test-Path -LiteralPath 'scaffold-system\scaffold-admin\target\scaffold-admin-0.1.0-SNAPSHOT.jar') -or !(Get-MySqlDriver)) { throw '缺少后端程序或 JDBC 驱动' }
    $output=& (Get-BackendToolPath 'javac.exe') -encoding UTF-8 -cp 'scripts/target/dependency/*' -d scripts/target scripts/CheckDatabase.java scripts/Migrate.java 2>$null
    if ($LASTEXITCODE) { throw '迁移程序编译失败' }
}
