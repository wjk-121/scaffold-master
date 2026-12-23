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

function Initialize-FrontendPackages($Plan,[switch]$Running) {
    $previous=$env:Path
    Push-Location -LiteralPath (Join-Path $root 'scaffold-vue')
    try {
        $env:Path="$($Plan.prefix);$previous"
        $npm=Join-Path $Plan.prefix 'npm.cmd'
        $lock=(Get-SetupHash (Join-Path $PWD 'package-lock.json') 'SHA256')
        $manifest=Get-SetupHash (Join-Path $PWD 'package.json') 'SHA256'
        $stamp=Join-Path $root 'runtime\dependencies.json'
        $known=Test-Path -LiteralPath $stamp
        $bad=$false
        if (Test-Path -LiteralPath 'node_modules') {
            $tree=& $npm ls --all --json 2>$null
            $bad=$LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath 'node_modules\.bin\vite.cmd')
        }
        if ($known) {
            $saved=Read-ProjectRecord $stamp
            $bad=$bad -or $saved.lock -ne $lock -or ($saved.manifest -and $saved.manifest -ne $manifest)
        }
        if ($Running -and ($bad -or !(Test-Path -LiteralPath 'node_modules'))) {
            throw '前端正在运行，依赖有变化，请先停止项目再修复 npm 依赖。'
        }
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
        if (!$known -or $bad -or !$saved.manifest) { Save-ProjectRecord $stamp @{lock=$lock;manifest=$manifest} -Update:$known }
    } finally { $env:Path=$previous; Pop-Location }
}

# 同时核对文件相对路径和内容，识别源码删除、改名、资源及 Maven 配置变更。构建产物本身也要匹配。
function Get-BackendInputs {
    $base=Join-Path $root 'scaffold-system'
    $files=@(Get-Item -LiteralPath "$base\pom.xml")
    foreach ($dir in Get-ChildItem -LiteralPath $base -Directory -Force) {
        if ($dir.Name -eq '.mvn') { $files+=Get-ChildItem -LiteralPath $dir.FullName -File -Recurse; continue }
        $pom=Join-Path $dir.FullName 'pom.xml'
        if (!(Test-Path -LiteralPath $pom)) { continue }
        $files+=Get-Item -LiteralPath $pom
        $source=Join-Path $dir.FullName 'src'
        if (Test-Path -LiteralPath $source) { $files+=Get-ChildItem -LiteralPath $source -File -Recurse }
    }
    $entries=foreach ($file in $files | Sort-Object FullName) {
        $file.FullName.Substring($base.Length)+':'+(Get-SetupHash $file.FullName SHA256)
    }
    $hash=[Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes(($entries -join '|')))) }
    finally { $hash.Dispose() }
}
function Initialize-Dependencies($Plan,$Tools,[switch]$Launch,[switch]$FrontendRunning,[switch]$BackendRunning) {
    Initialize-FrontendPackages $Plan -Running:$FrontendRunning
    $jar=Join-Path $root 'scaffold-system\scaffold-admin\target\scaffold-admin-0.1.0-SNAPSHOT.jar'
    $stamp=Join-Path $root 'runtime\backend-build.json'
    $known=Test-Path -LiteralPath $stamp
    $inputs=Get-BackendInputs
    if ($Launch -and $known -and (Test-Path -LiteralPath $jar)) {
        $record=Read-ProjectRecord $stamp
        if ($record.inputs -eq $inputs -and $record.jar -eq (Get-SetupHash $jar SHA256)) {
            Write-Host '后端源码、依赖描述与程序一致，跳过编译。'
            return
        }
    }
    if ($BackendRunning) { throw '后端构建需要更新，请先停止项目，避免替换正在使用的程序。' }
    Write-Host '正在构建后端，首次准备依赖可能需要几分钟。'

    # 后端和独立迁移工具都走 Maven 缓存，构建时跳过业务测试，避免提前连接数据库。
    foreach ($module in 'scaffold-admin','scaffold-common','scaffold-framework','scaffold-generator','scaffold-system') {
        if (!(Test-Path -LiteralPath "$root\scaffold-system\$module\pom.xml")) { throw "缺少模块 $module" }
    }
    $argsList=@('-B','-ntp')
    if ($env:SCAFFOLD_OFFLINE -eq '1') { $argsList+='-o' }
    foreach ($job in 'app','migration') {
        $goal=if ($job -eq 'app') { @('-f','scaffold-system/pom.xml','-DskipTests','clean','package') }
              else { @('-f','scripts/migrations.xml','org.apache.maven.plugins:maven-dependency-plugin:3.8.1:copy-dependencies') }
        $output=& $Tools.Maven @argsList @goal 2>$null
        if ($LASTEXITCODE) {
            if ($output -match 'transfer|timeout|Unknown host') { throw 'Maven 网络失败，请核对网络和镜像' }
            if ($output -match 'COMPILATION ERROR') { throw '后端编译失败，请检查源码及 JDK' }
            throw 'Maven 依赖或插件缺失，请核对缓存和仓库'
        }
        if ($job -eq 'app') {
            if ((Get-BackendInputs) -ne $inputs) { throw '构建时源码已变化，请重新执行。' }
            Save-ProjectRecord $stamp @{inputs=$inputs;jar=(Get-SetupHash $jar SHA256)} -Update:$known
            if ($Launch) { return }
        }
    }
    if (!(Test-Path -LiteralPath 'scaffold-system\scaffold-admin\target\scaffold-admin-0.1.0-SNAPSHOT.jar') -or !(Get-MySqlDriver)) { throw '缺少后端程序或 JDBC 驱动' }
    $output=& (Get-BackendToolPath 'javac.exe') -encoding UTF-8 -cp 'scripts/target/dependency/*' -d scripts/target scripts/CheckDatabase.java scripts/Migrate.java 2>$null
    if ($LASTEXITCODE) { throw '迁移程序编译失败' }
}
