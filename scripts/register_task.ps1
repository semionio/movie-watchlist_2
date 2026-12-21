<#
.SYNOPSIS
    Регистрация задания резервного копирования в Планировщике заданий Windows
    (ежедневно в 02:00 от учётной записи администратора).
#>
$action = New-ScheduledTaskAction -Execute "powershell.exe" `
    -Argument "-NoProfile -ExecutionPolicy Bypass -File C:\pg_backups\scripts\backup_pg.ps1"
$trigger = New-ScheduledTaskTrigger -Daily -At 02:00
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -RestartCount 2 -RestartInterval (New-TimeSpan -Minutes 10)

Register-ScheduledTask -TaskName "MovieWatchlist_PG_Backup" `
    -Action $action -Trigger $trigger -Settings $settings `
    -Description "Ежедневное полное резервное копирование PostgreSQL 16 (movie_watchlist)" `
    -Force
