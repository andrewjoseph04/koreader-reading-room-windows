$ErrorActionPreference = 'Stop'
$ScriptPath = Join-Path $PSScriptRoot 'Sync-KOReaderStats.ps1'
if (-not (Test-Path -LiteralPath $ScriptPath)) { throw "Sync script not found: $ScriptPath" }

$TaskName = 'KOReader Statistics Sync'
$Action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$ScriptPath`""
$Trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 30) -RepetitionDuration (New-TimeSpan -Days 3650)
$Settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
$Principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited

Register-ScheduledTask -TaskName $TaskName -Action $Action -Trigger $Trigger -Settings $Settings -Principal $Principal -Description 'Downloads and validates KOReader reading statistics over the saved WinSCP KOReader session every 30 minutes.' -Force | Out-Null
Write-Host "Installed '$TaskName'. It runs every 30 minutes while you are signed in."
