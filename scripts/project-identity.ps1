# 只读识别和明确确认后的身份登记共用这里的规则。加载本文件不会访问数据库或创建文件。

# 本机线索开始。只接受本地磁盘绝对路径，避免跟随记录中的网络地址探测其他机器。
function ConvertTo-ProjectPath($Value) {
    if ($Value -isnot [string] -or $Value -notmatch '^[a-z]:[\\/]' -or $Value -match '[\x00-\x1f]') {
        throw '项目路径无效'
    }
    return [IO.Path]::GetFullPath($Value).TrimEnd([char[]]'\/')
}

function Read-ProjectRecord([string]$File) {
    $item = Get-Item -LiteralPath $File -Force
    if ($item.PSIsContainer -or $item.Length -gt 1MB -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw '身份文件无效'
    }
    $json = [IO.File]::ReadAllText($File, [Text.UTF8Encoding]::new($false, $true))
    if (!$json.TrimStart().StartsWith('{')) { throw '记录应为单个对象' }
    return ConvertFrom-Json -InputObject $json
}

function Get-ProjectSource([string]$ProjectRoot) {
    if (!(Test-Path -LiteralPath (Join-Path $ProjectRoot '.git'))) { return '无 Git 元数据，可能是源码压缩包' }
    if (!(Get-Command git.exe -ErrorAction SilentlyContinue)) { return '有 Git 元数据，未找到 Git 工具' }
    # 仅读取本仓库配置。远程 URL 可能包含访问令牌，只显示来源类别，不输出或保存原文。
    try {
        $urls = @(& git.exe -C $ProjectRoot config --local --get-regexp '^remote\..*\.url$' 2>$null)
        if ($LASTEXITCODE -eq 1) { return '本地 Git 仓库，未配置远程地址' }
        if ($LASTEXITCODE -ne 0) { return 'Git 配置无法核对' }
        if ($urls -match '\s(?:(?:https?|ssh|git)://(?:[^/\s@]+@)?|git@)github\.com[/:]') {
            return 'Git 仓库，检测到 GitHub 远程地址'
        }
        return 'Git 仓库，已配置其他远程地址'
    } catch { return 'Git 配置无法核对' }
}

function Get-DatabaseTarget([hashtable]$Settings) {
    # 同一个本机地址可以有几种常见写法。摘要只用于连接前发现重复目标，不包含用户名和密码。
    $address = $Settings.DB_HOST.ToLowerInvariant()
    if ($address -in 'localhost','::1','[::1]') { $address = '127.0.0.1' }
    $text = "$address|$($Settings.DB_PORT)|$($Settings.DB_NAME.ToLowerInvariant())"
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($text))).Replace('-','') }
    finally { $sha.Dispose() }
}

function Assert-ProjectMarker($Record) {
    if ($Record.version -ne 1 -or $Record.projectId -isnot [string] -or
        $Record.projectId -cnotmatch '^[a-z][a-z0-9_]{0,62}\z' -or
        $Record.projectInstanceId -isnot [string] -or $Record.projectInstanceId -notmatch '^[a-f0-9]{32}\z' -or
        !(ConvertTo-ProjectPath $Record.firstRoot)) { throw '项目身份记录不完整' }
}

function Get-ProjectRegistrations([string]$Directory) {
    if (!(Test-Path -LiteralPath $Directory)) { return }
    $folder = Get-Item -LiteralPath $Directory -Force
    if (!$folder.PSIsContainer -or ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw '登记目录无效' }
    foreach ($file in Get-ChildItem -LiteralPath $Directory -Filter '*.json' -Force) {
        $row = Read-ProjectRecord $file.FullName
        Assert-ProjectMarker $row
        $row.projectRoot = ConvertTo-ProjectPath $row.projectRoot
        if ($file.BaseName -ne $row.projectInstanceId -or
            $row.databaseTarget -isnot [string] -or $row.databaseIdentity -isnot [string] -or
            ($row.databaseTarget -and ($row.databaseTarget -notmatch '^[a-f0-9]{64}\z' -or $row.databaseIdentity -notmatch '^[a-f0-9]{64}\z')) -or
            (!$row.databaseTarget -and $row.databaseIdentity)) { throw '本机登记无效' }
        $row
    }
}
# 本机线索结束。

# 身份判定开始。遇到矛盾先停止，不能只凭目录名或 Git 地址认定是原项目。
function Get-ProjectOverview([string]$ProjectRoot, [hashtable]$Settings) {
    $view = @{
        Fresh=$false; Blocked=$true; Action=''; Description='无法确认项目身份，请保留现有文件。'
        Root=$ProjectRoot; Source='未核对'; Config='未发现 config/local.env'; Target=''; Database=''
        Marker=$null; Registration=$null; Registry=@(); Runtime='未发现'; ProjectId=''
    }
    try {
        $ProjectRoot = ConvertTo-ProjectPath $ProjectRoot
        $view.Source = Get-ProjectSource $ProjectRoot
        $runtime = Join-Path $ProjectRoot 'runtime'
        $local = Join-Path $ProjectRoot 'config\local.env'
        $view.File = Join-Path $runtime 'project-identity.json'
        $view.Directory = Join-Path $env:LOCALAPPDATA 'ScaffoldMaster\projects'
        $historyFile = Join-Path $runtime 'initialization.json'
        $hasLocal = Test-Path -LiteralPath $local
        # 启动入口读取完配置会清理进程中的密钥，此时以传入的有效配置为准。
        $hasConfig = $hasLocal -or $Settings.DB_USERNAME -or $Settings.JWT_SECRET -or $env:DB_USERNAME -or $env:DB_PASSWORD -or $env:JWT_SECRET -or
                     $env:MFA_MASTER_KEY -or $env:BARK_MASTER_KEY -or $env:REDIS_PASSWORD -or $env:DB_NAME -or $env:DB_HOST
        if ($hasLocal) { $view.Config = '已发现 config/local.env' }
        elseif ($hasConfig) { $view.Config = '发现进程环境配置，未发现 config/local.env' }
        $hasData = $false
        if (Test-Path -LiteralPath $runtime) {
            $folder = Get-Item -LiteralPath $runtime -Force
            if (!$folder.PSIsContainer -or ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw '运行目录异常' }
            # 日志和构建摘要可能在新项目尚未生成配置时就存在，不能因此阻止恢复初始化。
            $hasData = @(Get-ChildItem -LiteralPath $runtime -Force | Where-Object { $_.Name -notin 'project-identity.json','progress.json','dependencies.json','initialization.log','logs','backend-build.json' }).Count -gt 0
            $view.Runtime = if ($hasData) { '发现运行数据或历史记录' } else { '已有目录，无其他运行数据' }
        }
        $view.Registry = @(Get-ProjectRegistrations $view.Directory)
        $here = @($view.Registry | Where-Object projectRoot -eq $ProjectRoot)
        $history = $null
        if (Test-Path -LiteralPath $historyFile) {
            $history = Read-ProjectRecord $historyFile
            foreach ($field in 'projectId','projectInstanceId','projectRoot','status') {
                if ($history.$field -isnot [string] -or [string]::IsNullOrWhiteSpace($history.$field)) { throw '记录不完整' }
            }
            $history.projectRoot = ConvertTo-ProjectPath $history.projectRoot
            if ($history.status -ne 'completed') {
                $view.Description = '已有初始化记录，未确认完成。请先核对上一次执行结果。'
                return $view
            }
        }
        if (Test-Path -LiteralPath $view.File) {
            $marker = Read-ProjectRecord $view.File
            Assert-ProjectMarker $marker
            $view.Marker = $marker
            $view.ProjectId = $marker.projectId
            $match = @($view.Registry | Where-Object projectInstanceId -eq $marker.projectInstanceId)
            if ($match.Count -ne 1) {
                $view.Description = '已有项目编号，但当前用户没有对应登记。可能来自其他电脑，请核对原项目及备份。'
                return $view
            }
            $row = $match[0]
            $view.Registration = $row
            if ($row.projectId -cne $marker.projectId -or $row.firstRoot -ne $marker.firstRoot -or
                ($history -and ($history.projectInstanceId -ne $marker.projectInstanceId -or
                 $history.projectId -cne $marker.projectId -or $history.projectRoot -notin $row.firstRoot,$row.projectRoot -and $history.format -ne 'scaffold-1'))) {
                $view.Description = '项目编号、首次目录或历史记录与本机登记不一致，请核对来源。'
                return $view
            }
            $view.Database = $row.databaseIdentity
        } elseif ($here.Count) {
            $view.Description = '当前目录已有本机登记，但缺少项目身份文件。请恢复原记录，不能重复登记。'
            return $view
        }
        if ($here.Count -gt 1 -or ($here.Count -and $here[0].projectInstanceId -ne $view.Marker.projectInstanceId)) {
            $view.Description = '当前目录被其他项目登记占用，请核对本机登记。'
            return $view
        }

        # 旧项目和未登记副本都可能带有完整配置。先对照已登记的目标，整个识别过程不发起数据库连接。
        if ($hasConfig) {
            if ($null -eq $Settings) {
                $Settings = @{}
                & (Join-Path $ProjectRoot 'scripts\runtime-config.ps1') -ProjectRoot $ProjectRoot -Settings $Settings -Problems @{}
            }
            $view.Target = Get-DatabaseTarget $Settings
            $view.Endpoint = @{DB_HOST=$Settings.DB_HOST; DB_PORT=$Settings.DB_PORT; DB_NAME=$Settings.DB_NAME}
        }
        $other = @($view.Registry | Where-Object { $_.projectInstanceId -ne $view.Marker.projectInstanceId })
        if ($other | Where-Object { ($view.Target -and $_.databaseTarget -eq $view.Target) -or
            ($view.Database -and $_.databaseIdentity -eq $view.Database) -or ($view.ProjectId -and $_.projectId -eq $view.ProjectId) }) {
            $view.Description = '身份冲突。项目标识或数据库目标已由其他项目登记，可能为复制副本。请核对来源。'
            return $view
        }
        if ($view.Database -and !$hasLocal) {
            $view.Description = '已登记项目缺少原配置，请先找回配置和密钥。'
            return $view
        }
        if ($view.Database -and $view.Target -ne $view.Registration.databaseTarget) {
            $view.Description = '数据库连接目标与登记不一致，已阻止连接。请核对原配置。'
            return $view
        }
        $oldRoot = if ($view.Registration) { $view.Registration.projectRoot } elseif ($history) { $history.projectRoot }
        $owner = Join-Path $runtime 'redis\owner.json'
        if (Test-Path -LiteralPath $owner) {
            $redisPath = ConvertTo-ProjectPath (Read-ProjectRecord $owner).directory
            if ($redisPath -ne (Join-Path $runtime 'redis')) {
                $view.Description = 'Redis 进程记录属于其他目录。请先在原项目核对服务和数据，勿删除记录。'
                return $view
            }
        }
        if ($oldRoot -and $oldRoot -ne $ProjectRoot) {
            $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($oldRoot))
            if ($drive.DriveType -ne 'Fixed' -or !$drive.IsReady) {
                $view.Description = '无法可靠核对原磁盘，请先确认原目录是否可用。'
            } elseif (Test-Path -LiteralPath $oldRoot) {
                $view.Description = '疑似复制副本，原目录仍存在。请确认是否要创建独立新项目，使用不含配置和运行数据的干净源码。'
            } elseif ($view.Registration -and (!$history -or $history.format -eq 'scaffold-1') -and ($hasConfig -or !$hasData)) {
                $view.Description = '疑似同机目录迁移，原目录未找到。请确认移动的是原项目，未确认前禁止启动。'
                $view.Action = 'Move'
            } else {
                $view.Description = '历史目录发生变化，可能是迁移。请核对原始初始化记录，不自动改写历史。'
            }
            return $view
        }
        if (!$hasConfig -and ($hasData -or $history)) {
            $view.Description = '已有运行数据或初始化记录，但缺少配置。请先找回原配置和密钥。'
            return $view
        }
        if ($view.Marker) {
            $view.Description = '已登记项目，唯一编号和当前目录一致。'
            if (!$view.Database) {
                $view.Fresh = !$hasConfig
                $view.Description += ' 尚未绑定数据库。'
                if ($hasLocal) { $view.Action = 'Bind' }
            } else { $view.Action = 'Verify' }
        } elseif ($history) {
            $view.Description = '已有完成记录和配置，目录一致。请保留历史身份，等待核对本机登记。'
        } elseif ($hasConfig) {
            $view.Description = '旧项目兼容模式。已有配置但无身份记录，不能据此区分原件与未登记副本。'
            if ($hasLocal) { $view.Action = 'Register' }
        } else {
            $view.Description = '干净源码，按全新项目准备。同一远程地址不代表同一项目。'
            $view.Fresh = $true
            $view.Action = 'Register'
        }
        $view.Blocked = $false
    } catch {
        $view.Description = '无法核对项目记录。请保留原文件，检查 runtime、配置文件和本机登记的格式及权限。'
    }
    return $view
}
# 身份判定结束。

# 数据库归属开始。只在明确选择核验或已登记项目启动时调用。沿用已有 JDK、驱动和只读检查程序。
function Get-InstallationIdentity([string]$ProjectRoot, [hashtable]$Settings) {
    if ($Settings.DB_HOST -notmatch '^[a-z0-9_.-]+$|^\[[0-9a-f:]+\]$' -or $Settings.DB_NAME -notmatch '^[a-z0-9_]+$' -or
        $Settings.DB_PORT -notmatch '^[1-9][0-9]{0,4}$' -or [int]$Settings.DB_PORT -gt 65535) { throw '请先核对数据库地址。' }
    $driver = Get-MySqlDriver
    $java = Get-BackendToolPath 'java.exe'
    if (!$java -or !$driver) { throw '需要 JDK 17+ 和已缓存的 MySQL 驱动。' }
    $variables = @{DB_PROJECT_INSTANCE=''}
    $file = Join-Path $ProjectRoot 'runtime\project-identity.json'
    if (Test-Path -LiteralPath $file) { $variables.DB_PROJECT_INSTANCE = (Read-ProjectRecord $file).projectInstanceId }
    foreach ($key in 'DB_HOST','DB_PORT','DB_NAME','DB_USERNAME','DB_PASSWORD','DB_TIMEZONE') { $variables[$key] = $Settings[$key] }
    $arguments = '-Dfile.encoding=UTF-8 --class-path "' + $driver.FullName + '" scripts\CheckDatabase.java --identity'
    $reply = Invoke-Probe $java $arguments $variables 20000 $ProjectRoot
    if ($reply -notmatch '^IDENTITY ([0-9a-f]{64})$') { throw '无法核实数据库安装记录。' }
    return $Matches[1]
}

function Assert-ProjectLaunch([string]$ProjectRoot, [hashtable]$Settings) {
    $view = Get-ProjectOverview $ProjectRoot $Settings
    if ($view.Blocked) { throw $view.Description }
    if (!$view.Marker) {
        # 没有任何登记时，两份连配置一起复制的旧项目无法区分。禁止静默启动副本。
        Write-Host "旧项目尚未登记身份。当前目录 $ProjectRoot" -ForegroundColor Yellow
        Write-Host '确认这是原项目才可连接原数据库。复制副本请取消。可在首次初始化中登记，之后免除此提示。'
        if ((Read-SetupInput '输入大写 YES 仅允许本次启动，其他输入取消') -cne 'YES') { throw '已取消，未连接数据库。' }
        return
    }
    $progress=Join-Path $ProjectRoot 'runtime\progress.json'
    if (Test-Path -LiteralPath $progress) {
        $last=Read-ProjectRecord $progress
        if ($last.projectInstanceId -ne $view.Marker.projectInstanceId -or ($last.step -eq 9 -and $last.status -in 'running','failed')) {
            throw '数据库步骤可能中断，请先通过首次初始化复核迁移状态。'
        }
    }
    if (!$view.Database) { throw '当前身份尚未绑定数据库。请先通过首次初始化核验原库。' }
    try { $actual = Get-InstallationIdentity $ProjectRoot $Settings }
    catch { throw '无法核实安装身份，请核对 JDK、MySQL 驱动、数据库及安装记录。已停止启动。' }
    if ($actual -ne $view.Database) { throw '数据库安装身份与本机登记不一致，已停止启动。' }
}
# 数据库归属结束。

# 记录保存开始。先在同一目录写好完整文件，再一次换入，首次登记不能覆盖其他记录。
function Save-ProjectRecord([string]$File, $Record, [switch]$Update) {
    $directory = Split-Path -Parent $File
    [void][IO.Directory]::CreateDirectory($directory)
    $temp = Join-Path $directory ([guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::WriteAllText($temp, ($Record | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
        if ($Update) {
            # Windows PowerShell 5.1 可能将空备份路径转为空字符串，因此给替换操作指定独立备份名。
            $backup = "$temp.bak"
            [IO.File]::Replace($temp, $File, $backup)
            [IO.File]::Delete($backup)
        }
        else { [IO.File]::Move($temp, $File) }
    } finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
}

function New-ProjectMarker($view,$projectId,$database,$resources) {
    $id = [guid]::NewGuid().ToString('N')
    $marker = [ordered]@{version=1; projectId=$projectId; projectInstanceId=$id; firstRoot=$view.Root}
    $row = [ordered]@{version=1; projectId=$projectId; projectInstanceId=$id; firstRoot=$view.Root
        projectRoot=$view.Root; databaseTarget=$view.Target; databaseIdentity=$database}
    if ($resources) { $row.resources=$resources }
    $entry = Join-Path $view.Directory "$id.json"
    Save-ProjectRecord $entry $row
    try { Save-ProjectRecord $view.File $marker }
    catch {
        # 只撤销刚刚新建的唯一编号，不删除已有项目文件。
        [IO.File]::Delete($entry)
        throw
    }
    return $id
}

function Invoke-IdentityAction([hashtable]$Overview) {
    $action = $Overview.Action
    $projectId = $Overview.ProjectId
    if ($action -eq 'Register') {
        $projectId = Read-SetupInput '项目英文标识用于区分业务，例如 warehouse。小写字母开头，可含数字和下划线，最多 63 位。回车取消'
        if (!$projectId) { return 4 }
        if ($projectId -cnotmatch '^[a-z][a-z0-9_]{0,62}\z') {
            Write-Host '英文标识格式不符，本次未登记。' -ForegroundColor Red
            return 1
        }
    }
    Write-Host "当前项目    $projectId    $($Overview.Root)"
    switch ($action) {
        'Register' { Write-Host '确认这是原项目或干净源码后，将新建 runtime/project-identity.json 和本机登记。复制副本请取消。' }
        'Bind' { Write-Host '保留原编号，将已有数据库安装摘要绑定到本机登记。' }
        'Verify' { Write-Host '只读核对已登记的数据库安装身份，不修改登记。' }
        'Move' {
            Write-Host "原登记目录  $($Overview.Registration.projectRoot)"
            Write-Host '请确认是原项目整体移动，且旧目录确实已移走。本次只更新本机登记目录，保留编号、配置和密钥。'
        }
        default { return 1 }
    }
    $online = $action -ne 'Move' -and !$Overview.Fresh
    if ($online) {
        $config = $Overview.Endpoint
        if ($config.DB_HOST -notmatch '^[a-z0-9_.-]+$|^\[[0-9a-f:]+\]$' -or $config.DB_NAME -notmatch '^[a-z0-9_]+$' -or
            $config.DB_PORT -notmatch '^[0-9]+$') { Write-Host '请先修复数据库配置。'; return 1 }
        Write-Host "将只读连接 MySQL    $($config.DB_HOST)  端口 $($config.DB_PORT)  数据库 $($config.DB_NAME)"
    } else { Write-Host '本次不连接数据库。' }
    Write-Host '不会改动 Git 地址、业务数据或 Redis。只有输入大写 YES 才继续，其他输入均取消。' -ForegroundColor Yellow
    if ((Read-SetupInput '确认操作') -cne 'YES') { Write-Host '已取消。'; return 4 }

    # 两个不同项目可以同时预览，但不能同时抢占同一个英文标识或数据库。拿锁后重新读取最新记录。
    $guard = [Threading.Mutex]::new($false,'Global\ScaffoldMasterIdentityRegistration')
    $held = $false
    try {
        try { $held = $guard.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held = $true }
        if (!$held) { Write-Host '其他项目正在登记，请稍后重试。'; return 3 }
        $view = Get-ProjectOverview $Overview.Root
        if ($view.Action -ne $action -or $view.Fresh -ne $Overview.Fresh -or $view.Target -ne $Overview.Target -or
            $view.Marker.projectInstanceId -ne $Overview.Marker.projectInstanceId -or
            $view.Registration.projectRoot -ne $Overview.Registration.projectRoot -or $view.Database -ne $Overview.Database -or
            $view.ProjectId -ne $Overview.ProjectId -or $view.Root -ne $Overview.Root) {
            Write-Host '确认期间项目状态发生变化，请重新预览。'; return 1
        }
        $other = @($view.Registry | Where-Object { $_.projectInstanceId -ne $view.Marker.projectInstanceId })
        if ($other | Where-Object projectId -eq $projectId) { Write-Host '英文标识已登记，请核对是否为同一项目。'; return 1 }

        $database = $view.Database
        if ($online) {
            try {
                $settings = @{}
                & (Join-Path $view.Root 'scripts\runtime-config.ps1') -ProjectRoot $view.Root -Settings $settings
                if ((Get-DatabaseTarget $settings) -ne $view.Target) { throw '目标改变' }
                Set-BackendToolPath
                $actual = Get-InstallationIdentity $view.Root $settings
            } catch {
                Write-Host '未能核对数据库。请检查原配置、JDK、缓存驱动和 sys_installation 安装记录。未写入身份。' -ForegroundColor Red
                return 1
            }
            if (($database -and $database -ne $actual) -or ($other | Where-Object databaseIdentity -eq $actual)) {
                Write-Host '安装身份与登记不符或已被其他项目使用，已阻止登记。' -ForegroundColor Red
                return 1
            }
            if ($action -eq 'Verify') { Write-Host '数据库安装身份与本机登记一致。' -ForegroundColor Green; return 0 }
            $database = $actual
        }

        if ($action -eq 'Register') {
            $id = New-ProjectMarker $view $projectId $database $null
            Write-Host "已登记项目，唯一编号 $id" -ForegroundColor Green
        } else {
            $row = $view.Registration
            if ($action -eq 'Move') { $row.projectRoot = $view.Root }
            else { $row.databaseTarget = $view.Target; $row.databaseIdentity = $database }
            Save-ProjectRecord (Join-Path $view.Directory "$($row.projectInstanceId).json") $row -Update
            Write-Host '已更新本机登记，保留原项目编号。' -ForegroundColor Green
        }
        Write-Host '本次只处理项目身份，未执行完整初始化。'
        return 0
    } catch {
        Write-Host '登记未完成，请核对本机登记和项目目录权限，保留现有文件。' -ForegroundColor Red
        return 1
    } finally {
        if ($held) { $guard.ReleaseMutex() }
        $guard.Dispose()
    }
}
# 记录保存结束。
