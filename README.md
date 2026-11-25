# Reading Room — KOReader dashboard for Windows

A small local dashboard for your Kindle 10th-generation Basic. It reads a **copied** `statistics.sqlite3` database and never writes to it. It uses Python's built-in SQLite and HTTP libraries; no packages or cloud account are needed. It binds only to `127.0.0.1` (this computer).

## Tech stack

- **Backend:** Python 3.10+ and its standard library. `app.py` uses `http.server` for the local web server, `sqlite3` to read KOReader statistics, and JSON files for locally saved completion dates. No third-party Python packages are required.
- **Frontend:** A single page in `index.html`, built with HTML, CSS, and vanilla JavaScript. It calls the backend's local JSON endpoints with `fetch()`; there is no frontend framework or build step.
- **Reading data:** KOReader's SQLite `statistics.sqlite3` database. The dashboard opens a copied database in read-only mode and listens only on `127.0.0.1:8765`.
- **Windows integration:** Batch files launch or restart the dashboard. PowerShell and VBScript scripts support startup with Firefox and scheduled data syncs through Windows Task Scheduler.
- **Automatic Kindle sync:** PowerShell coordinates WinSCP SFTP transfers, while Python helpers discover the Kindle on a private network and validate, back up, and install the downloaded SQLite database.

In short, the dashboard runs locally on Windows: Python serves data to a plain HTML/CSS/JavaScript page, and Windows scripts handle startup and optional Kindle syncing.

## 1. Install Python

Install Python 3.10 or newer from [python.org](https://www.python.org/downloads/windows/). In the installer, check **Add python.exe to PATH** (the Windows Python launcher `py` is also supported).

## 2. Start the dashboard

Unzip this folder somewhere convenient, then double-click `run-dashboard.bat`. Leave its black window open. Visit **http://localhost:8765** in Firefox. The page starts with a clear copy-the-database message; no reading data is included in this package.

## 3. Copy statistics from Kindle over USB

1. Safely eject the Kindle from the computer if it is currently connected, then reconnect it by USB and choose the Kindle's USB drive mode.
2. In File Explorer, open the Kindle drive and locate `koreader\settings\statistics.sqlite3`. On some installations, the KOReader folder may be nested under another folder; search the Kindle drive for the exact filename if needed.
3. Copy `statistics.sqlite3` (do not move it) into this project's `data` folder. Create `data` if it is missing. The final path must be `data\statistics.sqlite3` beside `app.py`.
4. Safely eject the Kindle, then refresh the dashboard. For a current snapshot, close KOReader on the Kindle before connecting/copying when practical, because recent in-memory sessions may not yet be saved. Repeat the copy after reading to refresh the dashboard.

Never point this dashboard at the Kindle's live drive file. Always copy it first. The program opens the copy with SQLite `mode=ro`, and uses read-only queries.

## Firefox homepage and new tab

**Homepage:** Firefox Settings → Home → Homepage and new windows → Custom URLs… → enter `http://localhost:8765`.

**New tab:** Firefox does not provide a built-in setting for a custom new-tab URL. Install [New Tab Override from Mozilla Add-ons](https://addons.mozilla.org/en-US/firefox/addon/new-tab-override/), open its settings, and set the new-tab URL to `http://localhost:8765`. Check its current compatibility and permissions on the add-on page before installing. You can also bookmark the local page and pin it to the toolbar without an extension.

Reading Room can start automatically when you open Firefox. A small hidden watcher starts after sign-in; when Firefox opens, it starts the local dashboard if needed and opens the page in Firefox. The dashboard process remains available until sign-out. In PowerShell, run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\Set-ReadingRoomStartup.ps1 -Action Install
```

This adds a shortcut to your per-user Windows Startup folder to launch the watcher in your sign-in session. The watcher uses the project's `.venv` when available, so it does not require `py.exe` on `PATH`. To remove the Firefox integration, run the same command with `-Action Uninstall`. You can still use `run-dashboard.bat` to start the dashboard manually.

After updating the dashboard code, double-click `Restart-ReadingRoomDashboard.bat` to restart the dashboard and verify that it responds at `http://localhost:8765`.

## What the figures mean

The current KOReader upstream schema uses `book`, `page_stat_data` and a `page_stat` view; `page_stat` rescales page counts to the book's current pagination. This app sums valid positive session durations by local calendar day, and ranks books by recorded session time. “Books” counts books with sessions in the copied database. Read-day streaks are computed from recorded local dates; session time includes any durations KOReader recorded, not a live timer. The app accepts the current database layout and older layouts exposing the `page_stat` table. Unknown layouts produce a message instead of guessed stats. The dashboard also shows historical pages read as distinct book/page records in the saved statistics database. It counts the full available history, independent of session timestamp and duration checks. KOReader normalizes current page statistics to current book pagination.

The browser refreshes the dashboard every minute, but the database itself changes only when you copy a fresh file. Stats are private to this PC and are not uploaded.

## Track completed books

Open a book from the dashboard and choose **Mark completed** to save its completion date. The finished-books section shows active reading days (your challenge score) and elapsed calendar days. Completion records are stored locally in `data\completed-books.json`, separate from KOReader's read-only statistics database. You can update or undo a completion from the book details.

To DO/Future Ideas

- Mask the sample Kindle IP address in `scripts/kindle-connection.example.json` with a non-specific placeholder, and make clear that users must replace it with their Kindle's address.

## Future idea: Sync new books to HighlightAggregator

- Keep the Reading Room and HighlightAggregator repositories separate.
- After a successful KOReader stats sync, detect newly read books and send each title/author pair to a small Google Apps Script endpoint maintained with HighlightAggregator.
- Have the endpoint add missing title/author choices to the existing Google Form; do not create a fake form response.
- Make the transfer idempotent, retain unsent books for retry when Google is unavailable, and keep endpoint credentials out of both repositories.

## Future idea: vocabulary shelf

KOReader's `lookup_history.lua` records words looked up while reading. A future dashboard feature could use it for an optional, local-only vocabulary shelf: show recent lookups, allow searching and filtering by book or date, and group repeated lookups. A later review list could let you save words to revisit and mark them learned or hide them.

Treat lookup counts as activity, not proof that a word was unfamiliar or learned. The history can include repeated taps, common words, phrases, or definition text, so avoid presenting vocabulary scores, reading difficulty estimates, or automatically generated quizzes as facts. Revisit this feature after the history can be imported and refreshed reliably.
