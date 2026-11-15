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

$App = Join-Path $Project 'app.py'
if (-not (Test-Path -LiteralPath $App -PathType Leaf)) {
    throw "Dashboard application not found: $App"
}

$PythonLauncher = Get-Command 'py.exe' -ErrorAction SilentlyContinue
if (-not $PythonLauncher) {
    throw 'Python launcher (py.exe) was not found. Install Python 3 and enable the Python launcher.'
}
$PythonPathOutput = & $PythonLauncher.Source -3 -c 'import sys; print(sys.executable)'
$PythonExitCode = $LASTEXITCODE
$PythonPath = [string]::Join('', @($PythonPathOutput)).Trim()
if ($PythonExitCode -ne 0 -or -not $PythonPath) {
    throw 'Could not find a Python 3 interpreter using py -3.'
}
$Pythonw = Join-Path (Split-Path -Parent $PythonPath.Trim()) 'pythonw.exe'
if (-not (Test-Path -LiteralPath $Pythonw -PathType Leaf)) {
    throw "Python windowless interpreter not found: $Pythonw"
}

$User = "$env:USERDOMAIN\$env:USERNAME"
$ActionDefinition = New-ScheduledTaskAction -Execute $Pythonw -Argument "`"$App`"" -WorkingDirectory $Project
$Trigger = New-ScheduledTaskTrigger -AtLogOn -User $User
$Settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) -StartWhenAvailable
$Principal = New-ScheduledTaskPrincipal -UserId $User -LogonType Interactive -RunLevel Limited

Register-ScheduledTask -TaskName $TaskName -Action $ActionDefinition -Trigger $Trigger -Settings $Settings -Principal $Principal -Description 'Starts the local Reading Room dashboard when this user signs in.' -Force | Out-Null
Write-Host "Installed '$TaskName'. It will start at your next Windows sign-in."
Write-Host 'The current dashboard session is unchanged; use run-dashboard.bat if you need to start it before signing out.'
