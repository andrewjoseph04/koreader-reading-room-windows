param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('Install', 'Uninstall')]
    [string]$Action
)

$ErrorActionPreference = 'Stop'
$TaskName = 'Reading Room Dashboard'
$Project = Split-Path -Parent $PSScriptRoot

if ($Action -eq 'Uninstall') {
    $Task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    if ($Task) {
        if ($Task.State -eq 'Running') {
            Stop-ScheduledTask -TaskName $TaskName
        }
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
        Write-Host "Removed '$TaskName' from Windows sign-in."
    }
    else {
        Write-Host "'$TaskName' is not installed."
    }
    exit 0
}

$Watcher = Join-Path $PSScriptRoot 'Watch-ForFirefoxReadingRoom.ps1'
if (-not (Test-Path -LiteralPath $Watcher -PathType Leaf)) {
    throw "Firefox watcher not found: $Watcher"
}

$User = "$env:USERDOMAIN\$env:USERNAME"
$PowerShell = Join-Path $PSHOME 'powershell.exe'
$ActionDefinition = New-ScheduledTaskAction -Execute $PowerShell -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$Watcher`"" -WorkingDirectory $Project
$Trigger = New-ScheduledTaskTrigger -AtLogOn -User $User
$Settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
$Principal = New-ScheduledTaskPrincipal -UserId $User -LogonType Interactive -RunLevel Limited

Register-ScheduledTask -TaskName $TaskName -Action $ActionDefinition -Trigger $Trigger -Settings $Settings -Principal $Principal -Description 'Waits for Firefox, then starts and opens the local Reading Room dashboard.' -Force | Out-Null
Write-Host "Installed '$TaskName'. It will start Reading Room when Firefox opens after sign-in."
Write-Host 'The current dashboard session is unchanged.'
