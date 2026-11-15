# KOReader automatic statistics sync

## What the scripts do

- WinSCP downloads `statistics.sqlite3` and its `-wal` sidecar from `/mnt/us/koreader/settings/` into a staging folder.
- Python opens the staged database, runs SQLite integrity checks, uses SQLite's backup API to fold in any WAL data, and verifies the clean copy.
- Only after validation, the current database is copied to `data\backups` and the clean candidate atomically replaces `data\statistics.sqlite3`.
- Errors are recorded in `logs\koreader-sync.log`; a failed transfer or validation leaves the current database in place.

## Install the files

Create `R:\Projects\koreader-reading-room-windows\scripts` and put these files there:

- `Sync-KOReaderStats.ps1`
- `Sync-KOReaderStats.bat`
- `winscp-download.txt`
- `validate-and-install.py`
- `Install-KOReaderSyncTask.ps1`
- `kindle-connection.example.json`

The scripts already use the project data folder, WinSCP at `C:\Program Files (x86)\WinSCP\WinSCP.com`, and Python 3.14 at `C:\Users\andre\AppData\Local\Programs\Python\Python314\python.exe`.

## Configure the Kindle connection

Copy `kindle-connection.example.json` to `kindle-connection.local.json` in the same folder. The local file is ignored by Git; set its `Host` to the Kindle's current **IPv4 address** (not the default gateway). The Kindle's address can change when it joins a different Wi-Fi network or receives a new DHCP lease, so update this file if the address changes.

In WinSCP, save the working connection as a site named `Kindle`, with its port, username, host-key verification, and authentication settings configured as usual.

The sync script overrides only the saved site's host address with the `Host` value from this local file. This lets you keep the site's authentication settings in WinSCP while changing networks/IPs without editing tracked code. The sync script builds a temporary WinSCP script from the local address and tracked template. Do not commit `kindle-connection.local.json` or generated connection logs.

## Test and schedule

After the session check succeeds, run `Sync-KOReaderStats.bat` once. Confirm `data\statistics.sqlite3` is updated, a timestamped copy appears under `data\backups`, and `logs\koreader-sync.log` ends with `Sync completed successfully`.

Then open PowerShell in the `scripts` folder and run:

```powershell
 powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install-KOReaderSyncTask.ps1
```

This registers **KOReader Statistics Sync** in Task Scheduler. It runs every 30 minutes while you are signed in, so the mapped `R:` drive and WinSCP session are available. Windows Script Host launches the PowerShell sync with its window hidden, avoiding the console flash that can occur when PowerShell hides its own window after startup. Progress and errors are recorded in the project log. If the task is already installed, rerun the installer above once to update its action. In Task Scheduler, use **Run** on the task once and check the project log for success.

Keep the Kindle reachable on the network when a sync is due. If it is asleep or unreachable, the run logs an error and leaves the existing database untouched; a later run retries.
