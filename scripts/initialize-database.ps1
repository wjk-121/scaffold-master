# 管理凭据只保留到数据库步骤结束，不进入配置、参数、日志和登记。普通检查不调用此入口。
function Invoke-SchemaTool($View,$Config,$Credential,$Mode) {
    $vars=@{DB_ADMIN=$Credential.UserName;DB_ADMIN_PASSWORD=$Credential.GetNetworkCredential().Password
        EXPECTED_DB=[string]$View.Database;INSTANCE_ID=$View.Marker.projectInstanceId}
    foreach ($field in 'DB_NAME','DB_USERNAME','DB_PASSWORD','DB_PORT') { $vars[$field]=$Config[$field] }
    try {
        $reply=Invoke-Probe (Get-BackendToolPath 'java.exe') ('-cp "scripts/target/dependency/*;scripts/target" Migrate '+$Mode) $vars 180000 $root
    } finally { $vars.Clear() }
    switch -Regex ($reply) {
        '^(NEW|EMPTY|CURRENT|MIGRATED|BASELINE \d+|UPGRADE [0-9.]+)$' { return $reply }
        '^SQL 1045$' { throw 'MySQL 身份验证失败，请核对管理账号和密码' }
        '^SQL (1044|1142|1227|1410|1370)$' { throw 'MySQL 权限不足，请核对建库、表结构、创建用户与授权权限' }
        '^STOP OWNER' { throw '数据库归属不符或数据库丢失，请核对安装记录和实例' }
        '^STOP (SCHEMA|DEFAULTS)' { throw '结构或系统基础记录异常，禁止接管' }
        '^STOP (HISTORY|PARTIAL|MIGRATION)' { throw '迁移失败、历史校验异常或有更高版本。请先备份并核对 flyway_schema_history，禁止盲目重复执行' }
        '^SQL (\d+)$' { throw "MySQL 错误编号 $($Matches[1])，请核对账号、服务和权限" }
        default { throw '迁移工具未确认成功，请检查 JDK、驱动、账号和迁移历史' }
    }
}

function Initialize-Database($View,$Config,$Credential) {
    $mode=Invoke-SchemaTool $View $Config $Credential plan
    Show-Step 9
    switch -Regex ($mode) {
        '^(EMPTY|NEW)$' {
            Write-Host "目标 $($Config.DB_NAME) 为空或不存在。将执行模板迁移、创建独立运行账号并授予本库读写权限。"
            if ((Read-SetupInput '输入 CREATE 确认，其他输入取消') -cne 'CREATE') { throw '取消' }
            $result=Invoke-SchemaTool $View $Config $Credential create
        }
        '^(UPGRADE|BASELINE)' {
            Write-Host "已有库 $($Config.DB_NAME) 计划 $mode。请先单独备份并验证恢复。MySQL DDL 失败可能留下部分变更。" -ForegroundColor Yellow
            if ((Read-SetupInput '已完成备份且确认执行时输入 BACKED_UP，其他输入取消') -cne 'BACKED_UP') { throw '取消' }
            $result=Invoke-SchemaTool $View $Config $Credential upgrade
        }
        '^CURRENT$' {
            if (!$View.Database) { $result=Invoke-SchemaTool $View $Config $Credential create }
            else { Write-Host '已复用，数据库版本与脚本校验一致。' }
        }
    }
    $actual=Get-InstallationIdentity $root $Config
    if ($View.Database -and $actual -ne $View.Database) { throw '安装身份不符' }
    if (!$View.Database) {
        $guard=[Threading.Mutex]::new($false,'Global\ScaffoldMasterIdentityRegistration')
        $held=$false
        try {
            try { $held=$guard.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held=$true }
            if (!$held) { throw '其他项目正在登记，请重试' }
            $latest=Get-ProjectOverview $root $Config
            if ($latest.Blocked -or $latest.Marker.projectInstanceId -ne $View.Marker.projectInstanceId -or
                ($latest.Registry | Where-Object databaseIdentity -eq $actual)) { throw '数据库登记存在冲突' }
            $row=$latest.Registration
            $row.databaseTarget=$latest.Target
            $row.databaseIdentity=$actual
            Save-ProjectRecord (Join-Path $latest.Directory "$($row.projectInstanceId).json") $row -Update
        } finally { if ($held) { $guard.ReleaseMutex() }; $guard.Dispose() }
    }
}
