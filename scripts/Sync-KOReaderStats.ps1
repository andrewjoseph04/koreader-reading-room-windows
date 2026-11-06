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
$WinScpScript = Join-Path $PSScriptRoot 'winscp-download.txt'
$Validator = Join-Path $PSScriptRoot 'validate-and-install.py'
$LogDir = Join-Path $Project 'logs'
$Log = Join-Path $LogDir 'koreader-sync.log'

New-Item -ItemType Directory -Force -Path $Stage, $Backups, $LogDir | Out-Null
Add-Content -LiteralPath $Log -Value "[$(Get-Date -Format s)] Starting KOReader sync"

try {
    if (-not (Test-Path -LiteralPath $WinScp)) { throw "WinSCP console not found: $WinScp" }
    if (-not (Test-Path -LiteralPath $Python)) { throw "Python not found: $Python" }
    if (-not (Test-Path -LiteralPath $WinScpScript)) { throw "WinSCP script not found: $WinScpScript" }
    if (-not (Test-Path -LiteralPath $Validator)) { throw "Validator not found: $Validator" }

    Get-ChildItem -LiteralPath $Stage -Force -ErrorAction SilentlyContinue | Remove-Item -Force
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
