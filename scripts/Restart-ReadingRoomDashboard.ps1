$ErrorActionPreference = 'Stop'
$TaskName = 'Reading Room Dashboard'
$Task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue

if (-not $Task) {
    throw "'$TaskName' is not installed. Install it with Set-ReadingRoomStartup.ps1 -Action Install."
}

if ($Task.State -eq 'Running') {
    Stop-ScheduledTask -TaskName $TaskName
}

$StopDeadline = (Get-Date).AddSeconds(30)
do {
    Start-Sleep -Milliseconds 500
    $Task = Get-ScheduledTask -TaskName $TaskName
} while ($Task.State -ne 'Ready' -and (Get-Date) -lt $StopDeadline)

if ($Task.State -ne 'Ready') {
    throw "Dashboard task did not stop within 30 seconds (state: $($Task.State))."
}

Start-ScheduledTask -TaskName $TaskName

$StartDeadline = (Get-Date).AddSeconds(30)
do {
    try {
        $Response = Invoke-WebRequest -Uri 'http://127.0.0.1:8765/' -UseBasicParsing -TimeoutSec 2
        if ($Response.StatusCode -eq 200) {
            Write-Host 'Reading Room dashboard restarted and is responding at http://localhost:8765.'
            exit 0
        }
    }
    catch {
        Start-Sleep -Milliseconds 500
    }
} while ((Get-Date) -lt $StartDeadline)

throw 'The dashboard did not respond within 30 seconds. Check the Reading Room Dashboard task in Task Scheduler.'
