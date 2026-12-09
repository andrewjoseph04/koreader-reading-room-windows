# KOReader automatic statistics sync

## What the scripts do

- WinSCP downloads `statistics.sqlite3` and its `-wal` sidecar from `/mnt/us/koreader/settings/` into a staging folder.
- Sync first tries the saved Kindle address, then scans the laptop's active private IPv4 network(s) for the Kindle SSH service on port 2222 if the saved address fails.
- WinSCP verifies the explicitly pinned, previously trusted Kindle host-key fingerprint before accepting any discovered address. After a successful transfer and database validation, the discovered address is saved for the next sync.
- Python opens the staged database, runs SQLite integrity checks, uses SQLite's backup API to fold in any WAL data, and verifies the clean copy.
- Only after validation, the current database is copied to `data\backups` and the clean candidate atomically replaces `data\statistics.sqlite3`.
- Errors are recorded in `logs\koreader-sync.log`; a failed transfer or validation leaves the current database in place.

## Install the files

Keep the `scripts` folder in the project directory. The sync script finds the project root relative to itself, so you can place the project anywhere.

- `Sync-KOReaderStats.ps1`
- `Sync-KOReaderStats.bat`
- `winscp-download.txt`
- `discover-kindle.py`
- `validate-and-install.py`
- `Install-KOReaderSyncTask.ps1`
- `kindle-connection.example.json`

Install WinSCP and Python 3.10 or newer. The script uses the standard WinSCP installation path and the Python launcher (`py.exe`), falling back to `python.exe` on `PATH`.

## Configure the Kindle connection

Copy `kindle-connection.example.json` to `kindle-connection.local.json` in the same folder. The local file is ignored by Git; set `Host` to a known Kindle IPv4 address (not the default gateway), and set `HostKey` to the SSH host-key fingerprint verified in WinSCP. The address is tried first for a quick sync; if it is unreachable or cannot be verified, the script searches active private networks and remembers the discovered address after a successful sync.

In WinSCP, save the working connection as a site named `Kindle`, with port `2222`, username, and authentication settings configured as usual. Verify the Kindle's SSH host-key fingerprint through a trusted channel and put it in the ignored local config. This pins the device identity while allowing its IP address to change. If KOReader's SSH host key is intentionally regenerated, verify the new fingerprint before updating the local config.

The sync script overrides the saved site's host address and supplies the verified host key from the ignored local config, preserving the site's authentication settings. Do not commit `kindle-connection.local.json`, databases, backups, or generated connection logs. An optional `MirrorDatabase` path in the local config can direct the verified database to a second dashboard; an optional `MirrorBackupDirectory` sets that copy's backup folder.

## Test and schedule

After the session check succeeds, run `Sync-KOReaderStats.bat` once. Confirm `data\statistics.sqlite3` is updated, a timestamped copy appears under `data\backups`, and `logs\koreader-sync.log` ends with `Sync completed successfully`.

Then open PowerShell in the `scripts` folder and run:

```powershell
 powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install-KOReaderSyncTask.ps1
```

This registers **KOReader Statistics Sync** in Task Scheduler. It runs every 30 minutes while you are signed in, so the mapped `R:` drive and WinSCP session are available. Windows Script Host launches the PowerShell sync with its window hidden, avoiding the console flash that can occur when PowerShell hides its own window after startup. Progress and errors are recorded in the project log. If the task is already installed, rerun the installer above once to update its action. In Task Scheduler, use **Run** on the task once and check the project log for success.

Keep KOReader's SSH server running on the Kindle and both devices connected to the same Wi-Fi or hotspot when a sync is due. Network discovery scans private local subnets (up to 1024 addresses per subnet; larger subnets are narrowed to a /24 around the laptop). Some phone hotspots block communication between connected devices; if discovery finds no SSH endpoint, check the hotspot's client-isolation setting or use USB. A failed or interrupted transfer leaves the existing database untouched; a later run retries.
