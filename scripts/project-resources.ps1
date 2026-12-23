# 端口需要同时避开正在运行的程序、模板预留值和已经停止的已登记项目。
function Get-ReservedPorts($View) {
    $ports = @(8080,5174,18081,16379,3306)
    $ports += [Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners().Port
    foreach ($item in $View.Registry) {
        if ($item.projectInstanceId -ne $View.Marker.projectInstanceId -and $item.resources) {
            $ports += @($item.resources.front,$item.resources.back,$item.resources.redis,$item.resources.mysql)
        }
    }
    return $ports
}

function Read-ProjectPort($Title, [int]$Start, $Used) {
    while ($Start -in $Used) { $Start++ }
    $answer = Read-SetupInput "$Title 端口，回车采用 $Start"
    if (!$answer) { return $Start }
    if ($answer -notmatch '^[1-9][0-9]{3,4}$' -or [int]$answer -notin (1024..65535) -or [int]$answer -in $Used) {
        throw '端口不可用或存在冲突'
    }
    return [int]$answer
}

function Get-ResourcePlan($View) {
    if ($View.Registration.resources) { return $View.Registration.resources }
    $id = $View.ProjectId
    if (!$View.Fresh) {
        if (!$View.Database) { throw '请先用菜单 2 确认原项目并绑定数据库' }
        $cfg=@{}
        & "$PSScriptRoot\runtime-config.ps1" -ProjectRoot $root -Settings $cfg
        return [pscustomobject]@{id=$id;name=$cfg.PROJECT_NAME;front=[int]$cfg.FRONTEND_PORT;back=[int]$cfg.BACKEND_PORT
            redis=[int]$cfg.REDIS_PORT;mysql=[int]$cfg.DB_PORT;db=$cfg.DB_NAME;user=$null;conda=$cfg.CONDA_ENV
            prefix=(Get-FrontendDirectory $cfg);legacy=$true;external=$cfg.ExternalRedis}
    }
    $name = Read-SetupInput '项目中文名'
    if (!$id) { $id = Read-SetupInput '英文标识，小写字母开头，最多 28 位，可含数字和下划线' }
    if ($id -cnotmatch '^[a-z][a-z0-9_]{0,27}$' -or $id -in 'scaffold','base','pytorch_gpu' -or
        [string]::IsNullOrWhiteSpace($name) -or $name -match '[\x00-\x1f]') { throw '名称无效或使用了保留标识' }
    $mysql = if ($env:SCAFFOLD_MYSQL_PORT) { [int]$env:SCAFFOLD_MYSQL_PORT } else { 3306 }
    $used = @(Get-ReservedPorts $View) + $mysql
    $front = Read-ProjectPort '前端' 5175 $used
    $back = Read-ProjectPort '后端' 18082 ($used + $front)
    $redis = Read-ProjectPort 'Redis' 16380 ($used + $front + $back)
    $dir = if ($env:SCAFFOLD_CONDA_DIR) { ConvertTo-ProjectPath $env:SCAFFOLD_CONDA_DIR } else { Join-Path $env:USERPROFILE 'anaconda3\envs' }
    return [pscustomobject]@{id=$id;name=$name;front=$front;back=$back;redis=$redis;mysql=$mysql;db="${id}_system";user="${id}_app"
        conda="${id}_frontend";prefix=(Join-Path $dir "${id}_frontend");legacy=$false;external=$false}
}

function Assert-Resources($View,$Plan) {
    if ($Plan.id -cnotmatch '^[a-z][a-z0-9_]{0,62}$' -or ($View.ProjectId -and $Plan.id -ne $View.ProjectId) -or
        $Plan.mysql -lt 1 -or $Plan.mysql -gt 65535 -or $Plan.mysql -eq 8080) { throw '请核对项目标识和 MySQL 端口' }
    $ports = @($Plan.front,$Plan.back)
    if (!$Plan.external) { $ports += $Plan.redis }
    if (($ports | Select-Object -Unique).Count -ne $ports.Count -or $Plan.mysql -in $ports) { throw '端口重复' }
    foreach ($other in $View.Registry) {
        if ($other.projectInstanceId -eq $View.Marker.projectInstanceId) { continue }
        $otherPlan=$other.resources
        if ($Plan.id -eq $other.projectId -or ($otherPlan -and ($Plan.db -eq $otherPlan.db -or ($Plan.user -and $Plan.user -eq $otherPlan.user) -or
            $Plan.conda -eq $otherPlan.conda -or $Plan.prefix -eq $otherPlan.prefix -or
            ($ports | Where-Object { $_ -in $otherPlan.front,$otherPlan.back,$otherPlan.redis })))) { throw '与本机已登记项目资源冲突' }
    }
    if (!$Plan.legacy) {
        # 既有环境即使名称匹配，也不能让另一个项目抢先占用。
        if (Test-Path -LiteralPath $Plan.prefix) {
            $owner=Join-Path $Plan.prefix 'conda-meta\scaffold-owner.json'
            if (!$View.Marker -or !(Test-Path -LiteralPath $owner) -or (Read-ProjectRecord $owner).id -ne $View.Marker.projectInstanceId) {
                throw '独立环境目录已经存在且无法确认归属，请更换标识或恢复登记'
            }
        }
        $used=Get-ReservedPorts $View
        foreach ($port in $ports) {
            if ($port -eq $Plan.redis -and $View.Database -and $port -in $used) {
                # 只有通过端口、进程和数据目录三项核验才能沿用正在运行的专属服务。
                $existing=@{}
                & "$PSScriptRoot\redis.ps1" -ProjectRoot $View.Root -Port $port -Inspect $existing
                if ($existing.Running) { continue }
            }
            if ($port -in $used -or $port -lt 1024 -or $port -gt 65535) { throw "端口 $port 已占用或预留，请先停止对应服务" }
        }
        if ($Plan.conda -ne ($Plan.id+'_frontend') -or (Split-Path -Leaf $Plan.prefix) -ne $Plan.conda -or
            $Plan.db -ne ($Plan.id+'_system') -or $Plan.user -ne ($Plan.id+'_app')) { throw '登记的资源名称不匹配' }
    }
}

# 与单独登记共用全局互斥锁，确认后再检查一遍，避免两个打开的菜单选到相同资源。
function Reserve-ProjectResources($View,$Plan) {
    $guard=[Threading.Mutex]::new($false,'Global\ScaffoldMasterIdentityRegistration')
    $held=$false
    try {
        try { $held=$guard.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held=$true }
        if (!$held) { throw '其他项目正在登记' }
        $current=Get-ProjectOverview $root
        if ($current.Blocked -or $current.Fresh -ne $View.Fresh -or $current.Target -ne $View.Target -or
            $current.Marker.projectInstanceId -ne $View.Marker.projectInstanceId) { throw '确认期间项目已变化，请重新预览' }
        Assert-Resources $current $Plan
        if (!$current.Marker) {
            if (!$current.Fresh) { throw '旧项目需要先登记' }
            New-ProjectMarker $current $Plan.id '' $Plan
        } elseif (!$current.Registration.resources) {
            $row=$current.Registration
            $row | Add-Member NoteProperty resources $Plan
            Save-ProjectRecord (Join-Path $current.Directory "$($row.projectInstanceId).json") $row -Update
        }
        $current=Get-ProjectOverview $root
        if ($current.Blocked -or !$current.Registration.resources) { throw '资源复核失败' }
        return $current
    } finally { if ($held) { $guard.ReleaseMutex() }; $guard.Dispose() }
}
