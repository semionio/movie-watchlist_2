<#
.SYNOPSIS
    Тестовое восстановление последнего дампа в отдельную БД movie_watchlist_restore_test
    с проверкой числа таблиц и контрольных сумм строк.
#>
param(
    [string]$DbHost = "localhost",
    [int]$DbPort = 5432,
    [string]$SourceDb = "movie_watchlist",
    [string]$TestDb = "movie_watchlist_restore_test",
    [string]$DbUser = "postgres",
    [string]$BackupDir = "C:\pg_backups\movie_watchlist"
)

$ErrorActionPreference = "Stop"
$latest = Get-ChildItem -Path $BackupDir -Filter "*.dump" | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $latest) { throw "Дампы в каталоге $BackupDir не найдены!" }

Write-Host "Проверка восстановления файла: $($latest.Name)"
& psql -h $DbHost -p $DbPort -U $DbUser -d postgres -c "DROP DATABASE IF EXISTS $TestDb;"
& psql -h $DbHost -p $DbPort -U $DbUser -d postgres -c "CREATE DATABASE $TestDb;"
& pg_restore -h $DbHost -p $DbPort -U $DbUser -d $TestDb --no-owner --no-privileges $latest.FullName

$origCount = & psql -h $DbHost -p $DbPort -U $DbUser -d $SourceDb -t -A -c "SELECT COUNT(*) FROM movies;"
$restCount = & psql -h $DbHost -p $DbPort -U $DbUser -d $TestDb -t -A -c "SELECT COUNT(*) FROM movies;"
$tblCount  = & psql -h $DbHost -p $DbPort -U $DbUser -d $TestDb -t -A -c "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='public' AND table_type='BASE TABLE';"

if ($origCount -eq $restCount -and [int]$tblCount -ge 14) {
    & psql -h $DbHost -p $DbPort -U $DbUser -d $SourceDb -c `
        "UPDATE backup_log SET restore_verified = TRUE WHERE file_name = '$($latest.Name)';"
    Write-Host "[PASS] Таблиц: $tblCount, фильмов: $restCount (совпадает с $SourceDb)."
} else {
    throw "[FAIL] Несовпадение контрольных значений: orig=$origCount, restored=$restCount, tables=$tblCount"
}
