# 启停和首次初始化共用同一把目录锁，避免两次双击同时创建或清理相同服务。
$runRoot=Split-Path -Parent $PSScriptRoot
$processDir=Join-Path $runRoot 'runtime\processes'
. "$PSScriptRoot\runtime-log.ps1"
. "$PSScriptRoot\project-identity.ps1"
. "$PSScriptRoot\runtime-tools.ps1"

function Enter-ProjectOperation {
    $hash=[Security.Cryptography.SHA256]::Create()
    try { $id=[BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($runRoot.ToUpperInvariant()))).Replace('-','') }
    finally { $hash.Dispose() }
    $guard=[Threading.Mutex]::new($false,"Global\ScaffoldInit_$id")
    try { $held=$guard.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held=$true }
    if (!$held) { $guard.Dispose(); throw '已有初始化、启动或停止操作正在执行，请稍后重试。' }
    return $guard
}
function Get-ServiceRecordPath($Role) {
    if ($Role -eq 'redis') { return Join-Path $runRoot 'runtime\redis\owner.json' }
    return Join-Path $processDir "$Role.json"
}
function Get-LocalListener([int]$Port) {
    Get-NetTCPConnection -State Listen -ErrorAction Stop | Where-Object {
        $_.LocalPort -eq $Port -and $_.LocalAddress -in '127.0.0.1','0.0.0.0','::'
    }
}

# 强制关窗可能留下上次的待完成标记。持有目录锁后，仅清理已无服务引用的本工具标记。
function Clear-FinishedBatches {
    if (![IO.Directory]::Exists($processDir)) { return }
    $active=foreach ($role in 'frontend','backend','redis') {
        $file=Get-ServiceRecordPath $role
        if ([IO.File]::Exists($file)) {
            try { (Read-ProjectRecord $file).batch } catch { return }
        }
    }
    foreach ($item in Get-ChildItem -LiteralPath $processDir -File -Filter '*.pending') {
        if ($item.BaseName -cmatch '^[a-f0-9]{32}$' -and $item.BaseName -notin $active -and
            !($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -and $item.Length -eq 7 -and
            [IO.File]::ReadAllText($item.FullName) -ceq 'pending') { [IO.File]::Delete($item.FullName) }
    }
}

# 仅当记录中的程序已消失时清理。PID 被复用、目录变动、控制程序缺失时一律保留现场。
function Get-OwnedService($Role,[switch]$Starting,[switch]$InspectOnly) {
    $file=Get-ServiceRecordPath $Role
    if (!(Test-Path -LiteralPath $file)) { return }
    $r=Read-ProjectRecord $file
    $expected=if ($Role -eq 'frontend') { 'node.exe' } else { 'java.exe' }
    if ($r.root -ne $runRoot -or $r.role -ne $Role -or $r.token -cnotmatch '^[a-f0-9]{32}$' -or
        $r.processId -notmatch '^[1-9]\d*$' -or $r.port -notmatch '^[1-9]\d{0,4}$' -or [int]$r.port -gt 65535 -or
        [IO.Path]::GetFileName($r.exe) -ne $expected) { throw "$Role 进程记录与项目不符，已保留，请核对原目录。" }
    $service=Get-Process -Id $r.processId -ErrorAction SilentlyContinue
    if (!$service) {
        if ($InspectOnly) { return }
        Remove-Item -LiteralPath $file
        Remove-Item -LiteralPath "$processDir\$($r.token).stop" -ErrorAction SilentlyContinue
        Write-RunLog $Role '进程已退出，清理失效记录。'
        return
    }
    $child=Get-CimInstance Win32_Process -Filter "ProcessId=$($service.Id)"
    $worker=Get-Process -Id $r.worker -ErrorAction SilentlyContinue
    if (!$worker -or $service.StartTime.ToUniversalTime().Ticks.ToString() -ne $r.started -or
        $service.Path -ne $r.exe -or $worker.StartTime.ToUniversalTime().Ticks.ToString() -ne $r.workerStarted -or
        $child.ParentProcessId -ne $worker.Id -or !$child.CommandLine.Contains($r.token) -or
        !$child.CommandLine.Contains($runRoot)) { throw "$Role 进程归属无法核实，已保留。请核对程序路径、启动时间和进程编号。" }
    $listeners=@(Get-LocalListener $r.port)
    if ($listeners.Count -gt 0 -and ($listeners.Count -ne 1 -or $listeners[0].OwningProcess -ne $service.Id -or
        $listeners[0].LocalAddress -ne '127.0.0.1')) { throw "$Role 端口归属不符，未操作其他进程。" }
    if (!$Starting -and !$listeners.Count) { throw "$Role 已登记但没有监听，请先用停止.bat 核对后重试。" }
    return $r
}

# 密钥仅通过专属子进程的环境传递。工作进程独占服务的标准输入，停止请求无需开放任何网络管理接口。
function Start-ServiceWorker($Role,$Exe,$Port,[hashtable]$Variables) {
    $token=[guid]::NewGuid().ToString('N')
    $file=Get-ServiceRecordPath $Role
    $info=[Diagnostics.ProcessStartInfo]::new()
    $info.FileName="$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $info.Arguments='-NoProfile -NonInteractive -File "'+$PSScriptRoot+'\runtime-worker.ps1" '+$Role+' '+$token+' '+$Port
    $info.WorkingDirectory=$runRoot
    $info.UseShellExecute=$false
    $info.CreateNoWindow=$true
    $info.WindowStyle='Hidden'
    foreach ($key in 'DB_USERNAME','DB_PASSWORD','REDIS_PASSWORD','REDISCLI_AUTH','MYSQL_PWD','JWT_SECRET','MFA_MASTER_KEY','BARK_MASTER_KEY') {
        $info.EnvironmentVariables.Remove($key)
    }
    foreach ($key in $Variables.Keys) { $info.EnvironmentVariables[$key]=$Variables[$key] }
    $info.EnvironmentVariables['SCAFFOLD_SERVICE_EXE']=$Exe
    $info.EnvironmentVariables['SCAFFOLD_PARENT']=[string]$PID
    $info.EnvironmentVariables['SCAFFOLD_PARENT_START']=(Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks.ToString()
    $worker=[Diagnostics.Process]::Start($info)
    try {
        for ($i=0;$i -lt 120;$i++) {
            if ($worker.HasExited) { throw "$Role 启动进程提前退出，请查看该服务日志。" }
            if ([IO.File]::Exists($file)) {
                $record=Read-ProjectRecord $file
                if ($record.token -ne $token) { throw "$Role 进程记录发生冲突。" }
                return $record
            }
            Start-Sleep -Milliseconds 100
        }
        throw "$Role 进程登记超时。"
    } finally { $worker.Dispose() }
}
function Stop-OwnedService($Role,[string]$OnlyToken) {
    $r=Get-OwnedService $Role -Starting
    if (!$r) { Write-Host "$Role 未运行。"; return }
    if ($OnlyToken -and $OnlyToken -ne $r.token) { throw "$Role 归属已变化，保留当前服务。" }
    $process=Get-Process -Id $r.processId
    $request="$processDir\$($r.token).stop"
    [IO.File]::WriteAllText($request,'stop')
    if (!$process.WaitForExit(40000)) { throw "$Role 正常关闭超时，已保留进程及记录，请核对日志。" }
    if (Get-LocalListener $r.port) { throw "$Role 已退出，但原端口仍被占用，请核对其他程序。" }
    $null=Get-OwnedService $Role -Starting
    $reason=if ($OnlyToken) { '启动未完成，已撤回本次新服务' } else { '用户主动停止服务' }
    Write-Host "[正常] $reason $Role，端口 $($r.port) 已释放。"
    Write-RunLog stop "$reason $Role，端口 $([int]$r.port) 已释放。"
}
