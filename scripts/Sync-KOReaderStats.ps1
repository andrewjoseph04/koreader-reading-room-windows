$ErrorActionPreference = 'Stop'

$Project = Split-Path -Parent $PSScriptRoot
$Data = Join-Path $Project 'data'
$Stage = Join-Path $Data '.sync-staging'
$Backups = Join-Path $Data 'backups'
$WinScp = 'C:\Program Files (x86)\WinSCP\WinSCP.com'
$Python = (Get-Command py.exe -ErrorAction SilentlyContinue).Source
if (-not $Python) { $Python = (Get-Command python.exe -ErrorAction Stop).Source }
$WinScpTemplate = Join-Path $PSScriptRoot 'winscp-download.txt'
$Discoverer = Join-Path $PSScriptRoot 'discover-kindle.py'
$ConnectionConfig = Join-Path $PSScriptRoot 'kindle-connection.local.json'
$WinScpScript = Join-Path $Stage 'winscp-download.txt'
$Validator = Join-Path $PSScriptRoot 'validate-and-install.py'
$LogDir = Join-Path $Project 'logs'
$Log = Join-Path $LogDir 'koreader-sync.log'

function Write-SyncLog {
    param([Parameter(Mandatory)][string]$Message)
    $Existing = if (Test-Path -LiteralPath $Log) { [System.IO.File]::ReadAllLines($Log) } else { @() }
    [System.IO.File]::WriteAllLines($Log, @($Message) + $Existing, [System.Text.UTF8Encoding]::new($false))
}
$Port = 2222

function Test-KindlePort([string]$Address, [int]$Port) {
    $Client = [System.Net.Sockets.TcpClient]::new()
    try {
        $Task = $Client.ConnectAsync($Address, $Port)
        return $Task.Wait(1200) -and $Client.Connected
    }
    catch { return $false }
    finally { $Client.Dispose() }
}

function Invoke-VerifiedTransfer([string[]]$Addresses) {
    foreach ($Address in $Addresses) {
        Get-ChildItem -LiteralPath $Stage -Force -ErrorAction SilentlyContinue | Remove-Item -Force
        $StagePath = $Stage
        $ScriptContent = $WinScpTemplateContent.Replace('__HOST__', $Address).Replace('__HOSTKEY__', [string]$Connection.HostKey).Replace('__STAGE__', $StagePath)
        Set-Content -LiteralPath $WinScpScript -Value $ScriptContent -Encoding UTF8
        Write-SyncLog "[$(Get-Date -Format s)] Attempting verified SFTP connection to $Address."
        $null = & $WinScp "/script=$WinScpScript" "/log=$LogDir\winscp.log" '/loglevel=1' 2>&1
        if ($LASTEXITCODE -eq 0) { return $Address }
        Write-SyncLog "[$(Get-Date -Format s)] SFTP attempt to $Address failed; checking any other candidates."
    }
    return $null
}

New-Item -ItemType Directory -Force -Path $Stage, $Backups, $LogDir | Out-Null
Write-SyncLog "[$(Get-Date -Format s)] Starting KOReader sync"

try {
    if (-not (Test-Path -LiteralPath $WinScp)) { throw "WinSCP console not found: $WinScp" }
    if (-not (Test-Path -LiteralPath $Python)) { throw "Python not found: $Python" }
    if (-not (Test-Path -LiteralPath $WinScpTemplate)) { throw "WinSCP script template not found: $WinScpTemplate" }
    if (-not (Test-Path -LiteralPath $Discoverer)) { throw "Kindle network discovery helper not found: $Discoverer" }
    if (-not (Test-Path -LiteralPath $ConnectionConfig)) {
        throw "Local Kindle connection config not found: $ConnectionConfig. Copy kindle-connection.example.json to kindle-connection.local.json and configure it."
    }
    if (-not (Test-Path -LiteralPath $Validator)) { throw "Validator not found: $Validator" }

    $Connection = Get-Content -LiteralPath $ConnectionConfig -Raw | ConvertFrom-Json
    if (-not $Connection.HostKey -or [string]$Connection.HostKey -notmatch '^[A-Za-z0-9.+/=_ -]+$') {
        throw "Set HostKey in $ConnectionConfig to the Kindle SSH fingerprint verified in WinSCP."
    }
    $ParsedAddress = $null
    if (-not [System.Net.IPAddress]::TryParse([string]$Connection.Host, [ref]$ParsedAddress) -or
        $ParsedAddress.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) {
        throw "Invalid Kindle IPv4 address in $ConnectionConfig"
    }
    Write-SyncLog "[$(Get-Date -Format s)] Saved Kindle target address: $($Connection.Host):$Port."

    $Networks = @(
        Get-NetIPAddress -AddressFamily IPv4 -AddressState Preferred -ErrorAction Stop |
            Where-Object {
                $_.IPAddress -match '^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)' -and
                $_.PrefixLength -ge 16 -and $_.PrefixLength -le 30
            } |
            ForEach-Object { "$($_.IPAddress)/$($_.PrefixLength)" } |
            Select-Object -Unique
    )
    $SystemAddresses = if ($Networks.Count -gt 0) { $Networks -join ', ' } else { 'none detected on active private networks' }
    Write-SyncLog "[$(Get-Date -Format s)] Current system private IPv4 address(es): $SystemAddresses."

    Get-ChildItem -LiteralPath $Stage -Force -ErrorAction SilentlyContinue | Remove-Item -Force
    $WinScpTemplateContent = Get-Content -LiteralPath $WinScpTemplate -Raw
    $DownloadedFrom = $null

    if (Test-KindlePort -Address ([string]$Connection.Host) -Port $Port) {
        Write-SyncLog "[$(Get-Date -Format s)] Saved Kindle address responds on port $Port; trying it first."
        $DownloadedFrom = Invoke-VerifiedTransfer -Addresses @([string]$Connection.Host)
    }
    else {
        Write-SyncLog "[$(Get-Date -Format s)] Saved address is unreachable; discovering Kindle on active private networks."
    }

    if (-not $DownloadedFrom) {
        if ($Networks.Count -eq 0) {
            throw "No active private IPv4 network was found. Connect the laptop and Kindle to the same Wi-Fi or hotspot, then retry."
        }

        Write-SyncLog "[$(Get-Date -Format s)] Scanning $($Networks.Count) active private network(s) for SSH on port $Port."
        $DiscoveryOutput = @(& $Python $Discoverer --port $Port --timeout 2.0 @Networks 2>> $Log)
        if ($LASTEXITCODE -ne 0) {
            throw "Could not scan the active network for the Kindle. See logs\koreader-sync.log for details."
        }
        $Discovered = [System.Collections.Generic.List[string]]::new()
        foreach ($Address in $DiscoveryOutput) {
            $CandidateAddress = $null
            if ([System.Net.IPAddress]::TryParse([string]$Address, [ref]$CandidateAddress) -and
                $CandidateAddress.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork -and
                [string]$Address -ne [string]$Connection.Host -and
                -not $Discovered.Contains([string]$Address)) {
                $Discovered.Add([string]$Address)
            }
        }
        if ($Discovered.Count -gt 0) {
            Write-SyncLog "[$(Get-Date -Format s)] Discovered possible Kindle SSH address(es): $($Discovered -join ', ')."
        }
        else {
            Write-SyncLog "[$(Get-Date -Format s)] Kindle discovery returned no SSH addresses on the current system network(s)."
        }
        if ($Discovered.Count -eq 0) {
            throw "No Kindle SSH service was found on the connected private networks. Confirm KOReader's SSH server is running and that the Wi-Fi or hotspot allows devices to communicate with each other."
        }
        Write-SyncLog "[$(Get-Date -Format s)] Found $($Discovered.Count) possible SSH endpoint(s); verifying the saved Kindle identity."
        $DownloadedFrom = Invoke-VerifiedTransfer -Addresses $Discovered.ToArray()
        if (-not $DownloadedFrom) {
            throw "SSH endpoints were found, but none matched the saved Kindle identity or accepted the saved credentials. Check logs\winscp.log and the WinSCP Kindle site settings."
        }
    }

    $ValidatorArguments = @('--source', (Join-Path $Stage 'statistics.sqlite3'), '--target', (Join-Path $Data 'statistics.sqlite3'), '--backup-dir', $Backups)
    if ($Connection.MirrorDatabase) {
        $ValidatorArguments += @('--mirror-target', [string]$Connection.MirrorDatabase)
        if ($Connection.MirrorBackupDirectory) {
            $ValidatorArguments += @('--mirror-backup-dir', [string]$Connection.MirrorBackupDirectory)
        }
    }
    & $Python $Validator @ValidatorArguments
    if ($LASTEXITCODE -ne 0) { throw "SQLite validation/install failed (exit code $LASTEXITCODE)" }
    if ([string]$Connection.Host -ne $DownloadedFrom) {
        $Connection.Host = $DownloadedFrom
        $Connection | ConvertTo-Json | Set-Content -LiteralPath $ConnectionConfig -Encoding UTF8
        Write-SyncLog "[$(Get-Date -Format s)] Saved the discovered Kindle address for the next sync."
    }
    Write-SyncLog "[$(Get-Date -Format s)] Sync completed successfully"
}
catch {
    Write-SyncLog "[$(Get-Date -Format s)] ERROR: $($_.Exception.Message)"
    exit 1
}
