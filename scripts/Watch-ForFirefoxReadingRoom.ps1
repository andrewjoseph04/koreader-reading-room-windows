$ErrorActionPreference = 'Stop'
$Project = Split-Path -Parent $PSScriptRoot
$App = Join-Path $Project 'app.py'
$LogDirectory = Join-Path $Project 'logs'
$LogPath = Join-Path $LogDirectory 'reading-room-launcher.log'
$Url = 'http://127.0.0.1:8765'

function Write-LauncherLog([string]$Message) {
    try {
        New-Item -ItemType Directory -Path $LogDirectory -Force | Out-Null
        Add-Content -LiteralPath $LogPath -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $Message" -Encoding UTF8
    }
    catch {
        # Logging must not prevent the dashboard from starting.
    }
}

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

function Get-Pythonw {
    $Candidates = @(
        (Join-Path $Project '.venv\Scripts\pythonw.exe'),
        (Join-Path $env:LOCALAPPDATA 'Programs\Python\Python314\pythonw.exe'),
        (Join-Path $env:LOCALAPPDATA 'Programs\Python\Python313\pythonw.exe'),
        (Join-Path $env:LOCALAPPDATA 'Programs\Python\Python312\pythonw.exe')
    )
    foreach ($Candidate in $Candidates) {
        if (Test-Path -LiteralPath $Candidate -PathType Leaf) { return $Candidate }
    }

    $Launcher = Get-Command 'py.exe' -ErrorAction SilentlyContinue
    if ($Launcher) {
        $Python = (& $Launcher.Source -3 -c 'import sys; print(sys.executable)' 2>$null | Out-String).Trim()
        if ($Python) {
            $Candidate = Join-Path (Split-Path -Parent $Python) 'pythonw.exe'
            if (Test-Path -LiteralPath $Candidate -PathType Leaf) { return $Candidate }
        }
    }
    return $null
}

function Get-FirefoxPath {
    $Process = Get-Process -Name firefox -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($Process) {
        try { if ($Process.Path) { return $Process.Path } } catch { }
    }
    foreach ($Candidate in @(
        (Join-Path $env:ProgramFiles 'Mozilla Firefox\firefox.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Mozilla Firefox\firefox.exe'),
        (Join-Path $env:LOCALAPPDATA 'Mozilla Firefox\firefox.exe')
    )) {
        if ($Candidate -and (Test-Path -LiteralPath $Candidate -PathType Leaf)) { return $Candidate }
    }
    $Command = Get-Command 'firefox.exe' -ErrorAction SilentlyContinue
    if ($Command) { return $Command.Source }
    return $null
}

if (-not (Test-Path -LiteralPath $App -PathType Leaf)) {
    Write-LauncherLog "ERROR dashboard script not found: $App"
    exit 1
}

Write-LauncherLog 'Waiting for Firefox.'
while (-not (Get-Process -Name firefox -ErrorAction SilentlyContinue | Select-Object -First 1)) {
    Start-Sleep -Seconds 2
}

if (-not (Test-Dashboard)) {
    $Pythonw = Get-Pythonw
    if (-not $Pythonw) {
        Write-LauncherLog 'ERROR no pythonw.exe found; checked project .venv and installed Python locations.'
        exit 1
    }
    try {
        Start-Process -FilePath $Pythonw -ArgumentList ('"' + $App + '"') -WorkingDirectory $Project -WindowStyle Hidden
        Write-LauncherLog "Started dashboard with $Pythonw."
    }
    catch {
        Write-LauncherLog "ERROR failed to start dashboard: $($_.Exception.Message)"
        exit 1
    }

    $Ready = $false
    for ($Attempt = 0; $Attempt -lt 30; $Attempt++) {
        if (Test-Dashboard) { $Ready = $true; break }
        Start-Sleep -Seconds 1
    }
    if (-not $Ready) {
        Write-LauncherLog 'ERROR dashboard did not respond within 30 seconds.'
        exit 1
    }
}

$Firefox = Get-FirefoxPath
if (-not $Firefox) {
    Write-LauncherLog 'ERROR Firefox is running but firefox.exe could not be located to open Reading Room.'
    exit 1
}

try {
    Start-Process -FilePath $Firefox -ArgumentList $Url
    Write-LauncherLog "Opened $Url in Firefox."
}
catch {
    Write-LauncherLog "ERROR failed to open Reading Room in Firefox: $($_.Exception.Message)"
    exit 1
}
