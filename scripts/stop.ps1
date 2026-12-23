# 只按本目录的记录逐一请求正常退出。即使用户已经改过端口，也不按新端口找进程来杀。
$ErrorActionPreference='Stop'
. "$PSScriptRoot\runtime-process.ps1"
$guard=$null
$failed=$false
$keepRedis=$false
try {
    $guard=Enter-ProjectOperation
    Write-Host "正在安全停止本项目。停止日志  $(Get-LogFile stop)" -ForegroundColor Cyan
    Write-RunLog stop '开始停止当前项目，不操作 MySQL 和外部 Redis。'
    $cfg=@{}
    try { & "$PSScriptRoot\runtime-config.ps1" -ProjectRoot $runRoot -Settings $cfg -Problems @{} }
    catch { Write-Warning '本机配置无法读取，仅核对原有进程记录。' }
    foreach ($role in 'frontend','backend') {
        try {
            if (!(Test-Path -LiteralPath (Get-ServiceRecordPath $role))) {
                $port=$cfg[$role+'_PORT']
                if ($port -match '^[1-9]\d{0,4}$' -and (Get-LocalListener $port)) {
                    throw "$role 端口 $port 正在使用，缺少本项目进程记录，未关闭该程序。"
                }
            }
            Stop-OwnedService $role
        } catch {
            $failed=$true
            if ($role -eq 'backend') { $keepRedis=$true }
            $message=if ($_.FullyQualifiedErrorId -eq $_.Exception.Message) { $_.Exception.Message } else { "$role 记录异常或无法核实归属，保留现状。" }
            Write-Host "[异常] $message" -ForegroundColor Red
            Write-RunLog stop "$role 未确认停止，请核对端口、归属及程序路径。" -Failure
        }
    }
    # 后端仍可能访问缓存时不主动中断它。旧的手动启动记录同样交给 Redis 专用归属检查。
    if ($keepRedis) { Write-Warning '后端状态待核实，保留 Redis。' }
    elseif ($cfg.ExternalRedis) { Write-Host '外部 Redis 由提供者管理，已保留。' }
    elseif (Test-Path -LiteralPath (Get-ServiceRecordPath redis)) {
        & "$PSScriptRoot\redis.ps1" -ProjectRoot $runRoot -Stop
    } elseif ($cfg.LOCAL_REDIS_PORT -match '^[1-9]\d{0,4}$' -and (Get-LocalListener $cfg.LOCAL_REDIS_PORT)) {
        throw 'Redis 端口已在使用，但没有本项目归属记录，已保留该程序。'
    } else { Write-Host '没有本项目 Redis 记录，未操作任何缓存服务。' }
    Clear-FinishedBatches
    if (!$failed) {
        Write-RunLog stop '停止检查完成。'
        Write-Host '[正常] 停止检查完成，公共 MySQL 保持原状。' -ForegroundColor Green
    }
} catch {
    $failed=$true
    $advice=Get-RunAdvice $_.Exception.Message
    if ($_.FullyQualifiedErrorId -eq $_.Exception.Message) { Write-Warning $_.Exception.Message }
    Write-RunLog stop "停止未完成。$advice" -Failure
    Write-Host "[异常] 停止未完成。$advice 日志  $(Get-LogFile stop)" -ForegroundColor Red
} finally {
    if ($guard) { $guard.ReleaseMutex(); $guard.Dispose() }
}
if ($failed) { exit 1 }
exit 0
