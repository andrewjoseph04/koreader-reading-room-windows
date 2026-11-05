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

The scripts already use the project data folder, WinSCP at `C:\Program Files (x86)\WinSCP\WinSCP.com`, and Python 3.14 at `C:\Users\andre\AppData\Local\Programs\Python\Python314\python.exe`.

## Important: make the saved session available to WinSCP.com

On this computer, WinSCP is open in the desktop app, but its command-line program currently reports `Host "KOReader" does not exist` (and the same for `Kindle`). It cannot see a saved session in the configuration it is using, so don't install the scheduled task until this check succeeds.

In WinSCP, open **Preferences → Storage** and make sure the session is saved in the Windows registry or in the INI configuration that WinSCP.com uses. Then save the connected site with the exact name `KOReader`. Keep the existing key-authentication settings; the scripts do not contain credentials.

Open PowerShell and check:

```powershell
& 'C:\Program Files (x86)\WinSCP\WinSCP.com' /command 'open KOReader' 'exit'
```

It should connect and exit without a host-not-found error. If WinSCP uses an INI file, add its full path to the command as `/ini="C:\path\WinSCP.ini"`, and use that same `/ini=...` option in `Sync-KOReaderStats.ps1` before `/script=...`.

## Test and schedule

After the session check succeeds, run `Sync-KOReaderStats.bat` once. Confirm `data\statistics.sqlite3` is updated, a timestamped copy appears under `data\backups`, and `logs\koreader-sync.log` ends with `Sync completed successfully`.

Then open PowerShell in the `scripts` folder and run:

```powershell
 powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install-KOReaderSyncTask.ps1
```

This registers **KOReader Statistics Sync** in Task Scheduler. It runs every 30 minutes while you are signed in, so the mapped `R:` drive and WinSCP session are available. In Task Scheduler, use **Run** on the task once and check the project log for success.

Keep the Kindle reachable on the network when a sync is due. If it is asleep or unreachable, the run logs an error and leaves the existing database untouched; a later run retries.
