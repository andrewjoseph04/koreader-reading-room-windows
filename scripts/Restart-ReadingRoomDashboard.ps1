$ErrorActionPreference = 'Stop'
$Project = Split-Path -Parent $PSScriptRoot
$App = Join-Path $Project 'app.py'
$Url = 'http://127.0.0.1:8765/'
$Pythonw = Join-Path $Project '.venv\Scripts\pythonw.exe'

function Test-Dashboard {
    try {
        $Request = [System.Net.WebRequest]::Create($Url)
        $Request.Timeout = 1500
        $Response = $Request.GetResponse()
        $Response.Close()
        return $true
    }
    catch {
        return $false
    }
}

if (-not (Test-Path -LiteralPath $App -PathType Leaf)) {
    throw "Dashboard application not found: $App"
}

$Listener = Get-NetTCPConnection -LocalPort 8765 -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
if ($Listener) {
    $Process = Get-CimInstance Win32_Process -Filter "ProcessId=$($Listener.OwningProcess)" -ErrorAction SilentlyContinue
    if ($Process -and $Process.CommandLine -like '*app.py*') {
        Stop-Process -Id $Listener.OwningProcess -Force
        Start-Sleep -Milliseconds 500
    }
}

if (-not (Test-Path -LiteralPath $Pythonw -PathType Leaf)) {
    $Pythonw = Join-Path $Project '.venv\Scripts\python.exe'
}
if (-not (Test-Path -LiteralPath $Pythonw -PathType Leaf)) {
    throw "Project Python interpreter not found: $Pythonw"
}

Start-Process -FilePath $Pythonw -ArgumentList ('"' + $App + '"') -WorkingDirectory $Project -WindowStyle Hidden
$Deadline = (Get-Date).AddSeconds(30)
do {
    if (Test-Dashboard) {
        Write-Host 'Reading Room dashboard restarted and is responding at http://localhost:8765.'
        exit 0
    }
    Start-Sleep -Milliseconds 500
} while ((Get-Date) -lt $Deadline)

throw 'The dashboard did not respond within 30 seconds. Check logs\reading-room-launcher.log.'
