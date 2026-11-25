# KOReader automatic statistics sync

## What the scripts do

- WinSCP downloads `statistics.sqlite3` and its `-wal` sidecar from `/mnt/us/koreader/settings/` into a staging folder.
- Sync first tries the saved Kindle address, then scans the laptop's active private IPv4 network(s) for the Kindle SSH service on port 2222 if the saved address fails.
- WinSCP verifies the explicitly pinned, previously trusted Kindle host-key fingerprint before accepting any discovered address. After a successful transfer and database validation, the discovered address is saved for the next sync.
- Python opens the staged database, runs SQLite integrity checks, uses SQLite's backup API to fold in any WAL data, and verifies the clean copy.
- Only after validation, the current database is copied to `data\backups` and the clean candidate atomically replaces `data\statistics.sqlite3`.
- Errors are recorded in `logs\koreader-sync.log`; a failed transfer or validation leaves the current database in place.

## Install the files

Create `R:\Projects\koreader-reading-room-windows\scripts` and put these files there:

- `Sync-KOReaderStats.ps1`
- `Sync-KOReaderStats.bat`
- `winscp-download.txt`
- `discover-kindle.py`
- `validate-and-install.py`
- `Install-KOReaderSyncTask.ps1`
- `kindle-connection.example.json`

The scripts already use the project data folder, WinSCP at `C:\Program Files (x86)\WinSCP\WinSCP.com`, and Python 3.14 at `C:\Users\andre\AppData\Local\Programs\Python\Python314\python.exe`.

## Configure the Kindle connection

Copy `kindle-connection.example.json` to `kindle-connection.local.json` in the same folder. The local file is ignored by Git; set its `Host` to a known Kindle IPv4 address (not the default gateway). This address is tried first for a quick sync; if it is unreachable or cannot be verified, the script searches active private networks and remembers the discovered address after a successful sync.

In WinSCP, save the working connection as a site named `Kindle`, with port `2222`, username, and authentication settings configured as usual. The tracked `winscp-download.txt` pins the Kindle host-key fingerprint already verified from a prior trusted connection, so address changes do not trigger an interactive trust prompt. If KOReader's SSH host key is intentionally regenerated, verify the new fingerprint on the Kindle before updating the pin in that template.

The sync script overrides only the saved site's host address, preserving its authentication and host-key settings. Do not commit `kindle-connection.local.json` or generated connection logs.

## Test and schedule

After the session check succeeds, run `Sync-KOReaderStats.bat` once. Confirm `data\statistics.sqlite3` is updated, a timestamped copy appears under `data\backups`, and `logs\koreader-sync.log` ends with `Sync completed successfully`.

Then open PowerShell in the `scripts` folder and run:

```powershell
 powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install-KOReaderSyncTask.ps1
```

This registers **KOReader Statistics Sync** in Task Scheduler. It runs every 30 minutes while you are signed in, so the mapped `R:` drive and WinSCP session are available. Windows Script Host launches the PowerShell sync with its window hidden, avoiding the console flash that can occur when PowerShell hides its own window after startup. Progress and errors are recorded in the project log. If the task is already installed, rerun the installer above once to update its action. In Task Scheduler, use **Run** on the task once and check the project log for success.

Keep KOReader's SSH server running on the Kindle and both devices connected to the same Wi-Fi or hotspot when a sync is due. Network discovery scans private local subnets (up to 1024 addresses per subnet; larger subnets are narrowed to a /24 around the laptop). Some phone hotspots block communication between connected devices; if discovery finds no SSH endpoint, check the hotspot's client-isolation setting or use USB. A failed or interrupted transfer leaves the existing database untouched; a later run retries.
