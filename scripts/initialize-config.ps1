# 原文件只补充缺失的非敏感字段，原来的注释、空行、密钥和连接设置保留。
function New-RandomValue {
    $rng=[Security.Cryptography.RandomNumberGenerator]::Create()
    $bytes=New-Object byte[] 36
    try { $rng.GetBytes($bytes); return [Convert]::ToBase64String($bytes) }
    finally { $rng.Dispose() }
}

function Initialize-LocalConfig($View,$Plan,$Tools) {
    $file=Join-Path $root 'config\local.env'
    $exists=Test-Path -LiteralPath $file
    if (Test-Path -LiteralPath '.git') {
        foreach ($item in 'config/local.env','runtime/project-identity.json','runtime/progress.json','runtime/redis/auth.conf') {
            git.exe check-ignore -q -- $item
            if ($LASTEXITCODE) { throw 'Git 没有忽略私有配置或运行目录' }
        }
    }
    $utf=[Text.UTF8Encoding]::new($false,$true)
    if (!$exists) {
        if ($Plan.legacy -or $View.Database) { throw '请恢复原配置及密钥' }
        $values=@{PROJECT_NAME=$Plan.name;PROJECT_ID=$Plan.id;CONDA_ENV=$Plan.conda;SCAFFOLD_NODE_ENV=$Plan.prefix
            SCAFFOLD_REDIS_BIN=$Tools.Redis;FRONTEND_PORT=$Plan.front;BACKEND_PORT=$Plan.back;LOCAL_REDIS_PORT=$Plan.redis
            DB_NAME=$Plan.db;DB_USERNAME=$Plan.user;DB_PORT=$Plan.mysql;DB_PASSWORD=('Aa1!'+(New-RandomValue))}
        foreach ($key in 'JWT_SECRET','MFA_MASTER_KEY','BARK_MASTER_KEY') { $values[$key]=New-RandomValue }
        $lines=foreach ($line in [IO.File]::ReadAllLines((Join-Path $root 'config\local.example.env'),$utf)) {
            if ($line -match '^([A-Z_]+)=' -and $values.ContainsKey($Matches[1])) {
                $key=$Matches[1]
                if ($values[$key] -match '[\r\n]') { throw '配置值不能跨行' }
                "$key=$($values[$key])"
            } else { $line }
        }
        $lines[0]='# 本机私有配置，妥善备份，不分享、不提交。'
        $content=($lines -join [Environment]::NewLine)+[Environment]::NewLine
    } else {
        $content=[IO.File]::ReadAllText($file,$utf)
        if ($content -match '(?m)^PROJECT_ID=') { return }
        $content+=[Environment]::NewLine+'PROJECT_ID='+$Plan.id+[Environment]::NewLine
    }
    $tmp="$file.$([guid]::NewGuid()).tmp"
    try {
        [IO.File]::WriteAllText($tmp,$content,$utf)
        if ($exists) { [IO.File]::Replace($tmp,$file,"$tmp.bak"); [IO.File]::Delete("$tmp.bak") }
        else { [IO.File]::Move($tmp,$file) }
    } finally { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } }
}

function Read-VerifiedConfig($Plan) {
    $cfg=@{}
    & "$PSScriptRoot\runtime-config.ps1" -Settings $cfg
    if (($cfg.PROJECT_ID -and $cfg.PROJECT_ID -ne $Plan.id) -or $cfg.DB_NAME -ne $Plan.db -or
        $cfg.DB_PORT -ne $Plan.mysql -or $cfg.DB_HOST -notin 'localhost','127.0.0.1' -or
        $cfg.FRONTEND_PORT -ne $Plan.front -or $cfg.BACKEND_PORT -ne $Plan.back -or $cfg.REDIS_PORT -ne $Plan.redis -or
        (Get-FrontendDirectory $cfg) -ne $Plan.prefix -or (!$Plan.legacy -and $cfg.DB_USERNAME -ne $Plan.user)) { throw '已有配置与登记不符，请核对原文件和环境变量' }
    return $cfg
}
