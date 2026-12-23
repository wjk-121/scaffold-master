# 每个服务只由自己的后台窗口持有输入管道。启动器退出后继续收集日志，停止时通知程序自行收尾。
param([ValidateSet('frontend','backend','redis')]$Role,[ValidatePattern('^[a-f0-9]{32}$')]$Token,[int]$Port)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\runtime-process.ps1"
$exe=$env:SCAFFOLD_SERVICE_EXE
$batch=$env:SCAFFOLD_START_BATCH
if ($batch -and $batch -cnotmatch '^[a-f0-9]{32}$') { throw '启动批号无效' }
$parentId=[int]$env:SCAFFOLD_PARENT
$parentTime=$env:SCAFFOLD_PARENT_START
$info=[Diagnostics.ProcessStartInfo]::new()
$info.FileName=$exe
$info.UseShellExecute=$false
$info.CreateNoWindow=$true
$info.WindowStyle='Hidden'
$info.RedirectStandardInput=$true
$info.RedirectStandardOutput=$true
$info.RedirectStandardError=$true
$info.StandardOutputEncoding=$info.StandardErrorEncoding=[Text.UTF8Encoding]::new($false)
switch ($Role) {
    frontend {
        $info.WorkingDirectory="$runRoot\scaffold-vue"
        $info.Arguments='"'+$info.WorkingDirectory+'\managed-vite.mjs" '+$Port+' '+$Token
    }
    backend {
        $info.WorkingDirectory="$runRoot\scaffold-system"
        $info.Arguments='-Dfile.encoding=UTF-8 -Dscaffold.launch='+$Token+' -jar "'+$info.WorkingDirectory+
            '\scaffold-admin\target\scaffold-admin-0.1.0-SNAPSHOT.jar" --server.address=127.0.0.1 --server.port='+$Port
    }
    redis {
        $info.WorkingDirectory="$runRoot\runtime\redis"
        $info.Arguments='../../config/redis.local.conf --port '+$Port+' --logfile ""'
    }
}
$child=$null
$intent=$false
$pending=[bool]$batch
$stopFile=if ($Role -eq 'redis') { "$runRoot\runtime\redis\$Token.stop" } else { "$processDir\$Token.stop" }
try {
    $child=[Diagnostics.Process]::Start($info)
    $owner=@{role=$Role;root=$runRoot;token=$Token;port=$Port;exe=$child.Path;directory=$info.WorkingDirectory
        processId=$child.Id;started=$child.StartTime.ToUniversalTime().Ticks.ToString();worker=$PID
        workerStarted=(Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks.ToString();batch=$batch
        configTime=$env:SCAFFOLD_CONFIG_TIME;backendPort=$env:SCAFFOLD_SERVER_PORT;redisPort=$env:REDIS_PORT}
    Save-ProjectRecord (Get-ServiceRecordPath $Role) $owner
    $registered=$true
    Write-RunLog $Role "启动进程 $($child.Id)，本机端口 $Port。"

    # 同时排空两个输出流，防止其中一条管道写满导致服务卡死。退出后读完尾部再记结果。
    $streams=@($child.StandardOutput,$child.StandardError)
    $reads=@($streams[0].ReadLineAsync(),$streams[1].ReadLineAsync())
    while (!$child.HasExited -or $reads[0] -or $reads[1]) {
        foreach ($i in 0,1) {
            for ($n=0;$n -lt 100 -and $reads[$i] -and $reads[$i].IsCompleted;$n++) {
                $line=$reads[$i].Result
                if ($null -eq $line) { $reads[$i]=$null; break }
                Write-ServiceOutput $Role $line
                $reads[$i]=$streams[$i].ReadLineAsync()
            }
        }
        # 完整就绪后启动器撤销临时标记。中途关窗时，仅回收带本次批号的新进程。
        if ($pending -and !$intent -and !$child.HasExited) {
            $flag="$processDir\$batch.pending"
            if (![IO.File]::Exists($flag)) { $pending=$false }
            else {
                $parent=Get-Process -Id $parentId -ErrorAction SilentlyContinue
                if ((!$parent -or $parent.StartTime.ToUniversalTime().Ticks.ToString() -ne $parentTime) -and [IO.File]::Exists($flag)) {
                    Write-RunLog $Role '启动窗口中途关闭，撤销本次新服务。' -Failure
                    if ($Role -eq 'redis') {
                        & "$PSScriptRoot\redis.ps1" -ProjectRoot $runRoot -Port $Port -Stop
                    } else { $child.StandardInput.WriteLine('stop') }
                    $intent=$true
                }
            }
        }
        if (!$intent -and [IO.File]::Exists($stopFile)) {
            if ($Role -ne 'redis' -and !$child.HasExited) { $child.StandardInput.WriteLine('stop') }
            $intent=$true
        }
        Start-Sleep -Milliseconds 120
    }
    $intent=$intent -or [IO.File]::Exists($stopFile)
    if ($intent -and !$child.ExitCode) { Write-RunLog $Role '收到停止请求，服务正常退出。' }
    else { Write-RunLog $Role "程序意外退出，退出码 $($child.ExitCode)。请检查对应服务和端口，重新运行启动.bat 可补齐。" -Failure }
} catch {
    Write-RunLog $Role ('服务托管异常。'+(Get-RunAdvice $_.Exception.Message)) -Failure
    # 仅清理本窗口刚创建、还没有成功登记的子程序。已登记的 Redis 保留数据与管理记录。
    if ($child -and !$child.HasExited -and !$registered) { $child.Kill() }
    exit 1
} finally {
    if ($child) { $child.Dispose() }
    if ([IO.File]::Exists($stopFile)) { [IO.File]::Delete($stopFile) }
}
