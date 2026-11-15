$ErrorActionPreference = 'Stop'

$Project = 'R:\Projects\koreader-reading-room-windows'
$Data = Join-Path $Project 'data'
$ObservatoryProject = 'R:\Projects\FirefoxDashboard_KO_Reader\koreader-reading-room-windows\koreader-reading-room-windows'
$ObservatoryDatabase = Join-Path $ObservatoryProject 'data\statistics.sqlite3'
$ObservatoryBackups = Join-Path $ObservatoryProject 'data\backups'
$Stage = Join-Path $Data '.sync-staging'
$Backups = Join-Path $Data 'backups'
$WinScp = 'C:\Program Files (x86)\WinSCP\WinSCP.com'
$Python = 'C:\Users\andre\AppData\Local\Programs\Python\Python314\python.exe'
$WinScpTemplate = Join-Path $PSScriptRoot 'winscp-download.txt'
$ConnectionConfig = Join-Path $PSScriptRoot 'kindle-connection.local.json'
$WinScpScript = Join-Path $Stage 'winscp-download.txt'
$Validator = Join-Path $PSScriptRoot 'validate-and-install.py'
$LogDir = Join-Path $Project 'logs'
$Log = Join-Path $LogDir 'koreader-sync.log'

New-Item -ItemType Directory -Force -Path $Stage, $Backups, $LogDir | Out-Null
Add-Content -LiteralPath $Log -Value "[$(Get-Date -Format s)] Starting KOReader sync"

try {
    if (-not (Test-Path -LiteralPath $WinScp)) { throw "WinSCP console not found: $WinScp" }
    if (-not (Test-Path -LiteralPath $Python)) { throw "Python not found: $Python" }
    if (-not (Test-Path -LiteralPath $WinScpTemplate)) { throw "WinSCP script template not found: $WinScpTemplate" }
    if (-not (Test-Path -LiteralPath $ConnectionConfig)) {
        throw "Local Kindle connection config not found: $ConnectionConfig. Copy kindle-connection.example.json to kindle-connection.local.json and configure it."
    }
    if (-not (Test-Path -LiteralPath $Validator)) { throw "Validator not found: $Validator" }

    $Connection = Get-Content -LiteralPath $ConnectionConfig -Raw | ConvertFrom-Json
    $ParsedAddress = $null
    if (-not [System.Net.IPAddress]::TryParse([string]$Connection.Host, [ref]$ParsedAddress) -or
        $ParsedAddress.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) {
        throw "Invalid Kindle IPv4 address in $ConnectionConfig"
    }

    Get-ChildItem -LiteralPath $Stage -Force -ErrorAction SilentlyContinue | Remove-Item -Force
    $WinScpScriptContent = Get-Content -LiteralPath $WinScpTemplate -Raw
    $WinScpScriptContent = $WinScpScriptContent.Replace('__HOST__', [string]$Connection.Host)
    Set-Content -LiteralPath $WinScpScript -Value $WinScpScriptContent -Encoding UTF8

    & $WinScp "/script=$WinScpScript" "/log=$LogDir\winscp.log" '/loglevel=1'
    if ($LASTEXITCODE -ne 0) { throw "WinSCP download failed (exit code $LASTEXITCODE)" }

    & $Python $Validator --source (Join-Path $Stage 'statistics.sqlite3') --target (Join-Path $Data 'statistics.sqlite3') --backup-dir $Backups --mirror-target $ObservatoryDatabase --mirror-backup-dir $ObservatoryBackups
    if ($LASTEXITCODE -ne 0) { throw "SQLite validation/install failed (exit code $LASTEXITCODE)" }
    Add-Content -LiteralPath $Log -Value "[$(Get-Date -Format s)] Sync completed successfully"
}
catch {
    Add-Content -LiteralPath $Log -Value "[$(Get-Date -Format s)] ERROR: $($_.Exception.Message)"
    exit 1
}
