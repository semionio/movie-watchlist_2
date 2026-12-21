<#
.SYNOPSIS
    Резервное копирование PostgreSQL 16 (movie_watchlist) через pg_dump
    с логированием в таблицу backup_log и ротацией архивов старше 14 дней.
.NOTES
    Настройте переменную окружения PGPASSWORD или файл %APPDATA%\postgresql\pgpass.conf
#>
param(
    [string]$DbHost = "localhost",
    [int]$DbPort = 5432,
    [string]$DbName = "movie_watchlist",
    [string]$DbUser = "postgres",
    [string]$BackupDir = "C:\pg_backups\movie_watchlist",
    [int]$RetentionDays = 14
)

$ErrorActionPreference = "Stop"
if (!(Test-Path $BackupDir)) { New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null }

$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$fileName = "${DbName}_full_${stamp}.dump"
$fullPath = Join-Path $BackupDir $fileName
$logPath = Join-Path $BackupDir "backup_history.log"
$sw = [System.Diagnostics.Stopwatch]::StartNew()

# Регистрация начала операции в таблице backup_log
$logId = & psql -h $DbHost -p $DbPort -U $DbUser -d $DbName -t -A -c `
    "INSERT INTO backup_log (backup_type, file_name, status, initiated_by) VALUES ('full', '$fileName', 'running', '$env:USERNAME') RETURNING id;"

try {
    & pg_dump -h $DbHost -p $DbPort -U $DbUser -d $DbName -F c -Z 6 -f $fullPath
    if ($LASTEXITCODE -ne 0) { throw "pg_dump завершился с кодом $LASTEXITCODE" }

    $sw.Stop()
    $sizeBytes = (Get-Item $fullPath).Length
    $durationMs = [int]$sw.ElapsedMilliseconds

    & psql -h $DbHost -p $DbPort -U $DbUser -d $DbName -c `
        "UPDATE backup_log SET status='success', file_size_bytes=$sizeBytes, duration_ms=$durationMs, finished_at=NOW() WHERE id=$logId;"

    # Ротация устаревших архивов
    Get-ChildItem -Path $BackupDir -Filter "*.dump" |
        Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$RetentionDays) } |
        Remove-Item -Force

    Add-Content -Path $logPath -Value "$(Get-Date -Format 's') [OK] $fileName ($sizeBytes bytes, ${durationMs} ms)"
}
catch {
    $sw.Stop()
    $err = $_.Exception.Message.Replace("'", "''")
    & psql -h $DbHost -p $DbPort -U $DbUser -d $DbName -c `
        "UPDATE backup_log SET status='failed', duration_ms=$([int]$sw.ElapsedMilliseconds), finished_at=NOW(), error_message='$err' WHERE id=$logId;"
    Add-Content -Path $logPath -Value "$(Get-Date -Format 's') [ERROR] $fileName : $err"
    throw
}
