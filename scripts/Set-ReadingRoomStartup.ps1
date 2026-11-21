param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('Install', 'Uninstall')]
    [string]$Action
)

$ErrorActionPreference = 'Stop'
$TaskName = 'Reading Room Dashboard'
$Project = Split-Path -Parent $PSScriptRoot
$Watcher = Join-Path $PSScriptRoot 'Watch-ForFirefoxReadingRoom.ps1'
$HiddenRunner = Join-Path $PSScriptRoot 'Run-Hidden.vbs'
$StartupDirectory = [Environment]::GetFolderPath('Startup')
$ShortcutPath = Join-Path $StartupDirectory 'Reading Room Firefox Watcher.lnk'

function Remove-PreviousTask {
    $Task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    if ($Task) {
        if ($Task.State -eq 'Running') {
            Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
        }
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
    }
}

function Stop-ExistingWatcher {
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -like '*Watch-ForFirefoxReadingRoom.ps1*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}

if ($Action -eq 'Uninstall') {
    Remove-PreviousTask
    Stop-ExistingWatcher
    if (Test-Path -LiteralPath $ShortcutPath) { Remove-Item -LiteralPath $ShortcutPath -Force }
    Write-Host 'Removed Reading Room Firefox startup integration.'
    exit 0
}

$Watcher = Join-Path $PSScriptRoot 'Watch-ForFirefoxReadingRoom.ps1'
if (-not (Test-Path -LiteralPath $Watcher -PathType Leaf) -or -not (Test-Path -LiteralPath $HiddenRunner -PathType Leaf)) {
    throw "Firefox watcher not found: $Watcher"
}

New-Item -ItemType Directory -Path $StartupDirectory -Force | Out-Null
$WScript = Join-Path $env:WINDIR 'System32\wscript.exe'
$Shell = New-Object -ComObject WScript.Shell
$Shortcut = $Shell.CreateShortcut($ShortcutPath)
$Shortcut.TargetPath = $WScript
$Shortcut.Arguments = '"' + $HiddenRunner + '" "' + $Watcher + '"'
$Shortcut.WorkingDirectory = $Project
$Shortcut.Description = 'Starts Reading Room when Firefox opens.'
$Shortcut.Save()
Remove-PreviousTask
Stop-ExistingWatcher
Write-Host "Installed '$ShortcutPath'. Reading Room will start when Firefox opens after sign-in."
