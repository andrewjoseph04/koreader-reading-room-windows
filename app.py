from __future__ import annotations

import json
import re
import sqlite3
import subprocess
import threading
import time
from datetime import date, datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parent
DB_PATH = ROOT / "data" / "statistics.sqlite3"
SYNC_LOG = ROOT / "logs" / "koreader-sync.log"
SYNC_TASK = "KOReader Statistics Sync"
HOST, PORT = "127.0.0.1", 8765

_sync_lock = threading.Lock()
_sync_worker: threading.Thread | None = None
_sync_request: dict = {"at": None, "log_line_count": 0, "error": None}


def connect_db():
    if not DB_PATH.is_file():
        return None
    return sqlite3.connect(f"file:{DB_PATH.as_posix()}?mode=ro", uri=True, timeout=2)


def supported_stats_table(con):
    objects = {r[0]: r[1] for r in con.execute("SELECT name,type FROM sqlite_master")}
    table = "page_stat" if objects.get("page_stat") in ("table", "view") else "page_stat_data" if objects.get("page_stat_data") == "table" else None
    if not table:
        return None, objects
    cols = {r[1] for r in con.execute(f"PRAGMA table_info({table})")}
    if not {"id_book", "start_time", "duration"}.issubset(cols):
        return None, objects
    return (table, cols), objects


def dashboard_data():
    con = connect_db()
    if con is None:
        return {"ready": False, "message": "Copy statistics.sqlite3 into the data folder to see your reading stats.", "sync": sync_summary()}
    try:
        con.execute("PRAGMA query_only=ON")
        version = con.execute("PRAGMA user_version").fetchone()[0]
        layout, objects = supported_stats_table(con)
        if "book" not in objects or not layout:
            return {"ready": False, "message": "This file does not contain a supported KOReader statistics layout.", "sync": sync_summary()}
        table, cols = layout
        book_cols = {r[1] for r in con.execute("PRAGMA table_info(book)")}
        if not {"id", "title"}.issubset(book_cols):
            return {"ready": False, "message": "The book table has an unsupported layout.", "sync": sync_summary()}
        author_expr = "COALESCE(b.authors, '')" if "authors" in book_cols else "''"
        page_expr = ", s.page" if "page" in cols else ""
        rows = con.execute(f'''SELECT s.id_book, s.start_time, s.duration, b.title,
                   {author_expr}{page_expr}
                   FROM {table} s LEFT JOIN book b ON b.id=s.id_book
                   WHERE s.start_time > 0 AND s.duration > 0''').fetchall()
        daily, by_book = {}, {}
        for row in rows:
            bid, timestamp, seconds, title, author = row[:5]
            try:
                day = datetime.fromtimestamp(timestamp).date().isoformat()
            except (ValueError, OSError, OverflowError):
                continue
            seconds = int(seconds)
            daily[day] = daily.get(day, 0) + seconds
            item = by_book.setdefault(str(bid), {"id": int(bid), "title": title or "Untitled", "author": author or "", "seconds": 0, "days": set()})
            item["seconds"] += seconds
            item["days"].add(day)

        today = date.today()
        last30 = [(today - timedelta(days=i)).isoformat() for i in range(29, -1, -1)]
        active_days = sorted(daily)
        streak, cursor = 0, today
        if cursor.isoformat() not in daily:
            cursor -= timedelta(days=1)
        while cursor.isoformat() in daily:
            streak += 1
            cursor -= timedelta(days=1)
        books = sorted(({"id": v["id"], "title": v["title"], "author": v["author"], "seconds": v["seconds"], "days": len(v["days"])} for v in by_book.values()), key=lambda b: b["seconds"], reverse=True)
        total_pages = 0
        if "page" in cols:
            total_pages = con.execute(
                f"SELECT COUNT(*) FROM (SELECT id_book, page FROM {table} WHERE page IS NOT NULL GROUP BY id_book, page)"
            ).fetchone()[0]
        return {
            "ready": True, "schema": version, "totalSeconds": sum(daily.values()),
            "totalPages": total_pages,
            "totalBooks": len(by_book), "activeDays": len(active_days), "streak": streak,
            "days": [{"date": d, "seconds": daily.get(d, 0)} for d in last30],
            "books": books[:8],
            "lastUpdated": datetime.fromtimestamp(DB_PATH.stat().st_mtime).astimezone().isoformat(timespec="minutes"),
            "sessionCount": len(rows), "sync": sync_summary(),
        }
    except sqlite3.DatabaseError as e:
        return {"ready": False, "message": f"Could not read this SQLite database: {e}. Re-copy it after KOReader saves the latest sessions.", "sync": sync_summary()}
    finally:
        con.close()


def book_data(book_id: int):
    con = connect_db()
    if con is None:
        return None
    try:
        con.execute("PRAGMA query_only=ON")
        layout, objects = supported_stats_table(con)
        if "book" not in objects or not layout:
            return None
        table, _cols = layout
        book_cols = {r[1] for r in con.execute("PRAGMA table_info(book)")}
        author_expr = "COALESCE(authors, '')" if "authors" in book_cols else "''"
        book = con.execute(f"SELECT title, {author_expr} FROM book WHERE id=?", (book_id,)).fetchone()
        if not book:
            return None
        rows = con.execute(
            f"SELECT start_time, duration FROM {table} WHERE id_book=? AND start_time>0 AND duration>0 ORDER BY start_time DESC",
            (book_id,),
        ).fetchall()
        days = set()
        sessions = []
        total = 0
        for timestamp, seconds in rows:
            try:
                when = datetime.fromtimestamp(timestamp).astimezone()
            except (ValueError, OSError, OverflowError):
                continue
            seconds = int(seconds)
            total += seconds
            days.add(when.date().isoformat())
            if len(sessions) < 30:
                sessions.append({"date": when.strftime("%b %d, %Y"), "time": when.strftime("%I:%M %p").lstrip("0"), "seconds": seconds})
        return {"id": book_id, "title": book[0] or "Untitled", "author": book[1] or "", "seconds": total, "days": len(days), "sessionCount": len(rows), "sessions": sessions}
    except sqlite3.DatabaseError:
        return None
    finally:
        con.close()


def read_sync_events():
    if not SYNC_LOG.is_file():
        return []
    events = []
    try:
        for line in SYNC_LOG.read_text(encoding="utf-8", errors="replace").splitlines():
            match = re.match(r"^\[([^\]]+)\] (Starting KOReader sync|Sync completed successfully|ERROR: .+)$", line)
            if not match:
                continue
            try:
                stamp = datetime.strptime(match.group(1), "%Y-%m-%dT%H:%M:%S").astimezone().isoformat(timespec="seconds")
            except ValueError:
                stamp = match.group(1)
            event = match.group(2)
            events.append({"at": stamp, "event": event})
    except OSError:
        return []
    return events


def sync_summary():
    events = read_sync_events()
    last_success = next((e["at"] for e in reversed(events) if e["event"] == "Sync completed successfully"), None)
    latest = events[-1] if events else None
    with _sync_lock:
        request = dict(_sync_request)
    line_count = len(SYNC_LOG.read_text(encoding="utf-8", errors="replace").splitlines()) if SYNC_LOG.is_file() else 0
    if request.get("error"):
        state, message = "failed", request["error"]
    elif request.get("at") and line_count <= request.get("log_line_count", 0) and time.time() - request["at"] < 90:
        state, message = "starting", "Starting scheduled sync…"
    elif request.get("at") and line_count <= request.get("log_line_count", 0):
        state, message = "failed", "The scheduled task did not start. Check Task Scheduler."
    elif latest and latest["event"] == "Starting KOReader sync":
        try:
            started_at = datetime.fromisoformat(latest["at"])
            stale = (datetime.now().astimezone() - started_at).total_seconds() > 600
        except ValueError:
            stale = False
        state, message = ("failed", "The last sync appears to have stopped before finishing.") if stale else ("running", "Sync is running…")
    elif latest and latest["event"] == "Sync completed successfully":
        state, message = "success", "Last sync completed successfully."
    elif latest and latest["event"].startswith("ERROR:"):
        state, message = "failed", latest["event"][7:]
    else:
        state, message = "idle", "No sync has run yet."
    return {"state": state, "message": message, "lastSuccess": last_success, "lastAttempt": latest["at"] if latest else None}


def launch_scheduled_sync():
    global _sync_worker
    if sync_summary()["state"] == "running":
        return True, "A sync is already running."
    with _sync_lock:
        if _sync_worker and _sync_worker.is_alive():
            return False, "A Sync now request is already being started."
        count = len(SYNC_LOG.read_text(encoding="utf-8", errors="replace").splitlines()) if SYNC_LOG.is_file() else 0
        _sync_request.update({"at": time.time(), "log_line_count": count, "error": None})

        def start_task():
            try:
                result = subprocess.run(
                    ["powershell.exe", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-Command", f"Start-ScheduledTask -TaskName '{SYNC_TASK}'"],
                    capture_output=True, text=True, timeout=20,
                    creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
                )
                if result.returncode != 0:
                    detail = (result.stderr or result.stdout or "Task Scheduler did not start the sync.").strip()
                    with _sync_lock:
                        _sync_request["error"] = detail[-300:]
            except Exception as e:
                with _sync_lock:
                    _sync_request["error"] = str(e)[:300]

        _sync_worker = threading.Thread(target=start_task, daemon=True)
        _sync_worker.start()
        return True, "Sync request sent to Task Scheduler."


class Handler(BaseHTTPRequestHandler):
    def send_json(self, data, status=200):
        body = json.dumps(data).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = urlparse(self.path).path
        if path == "/api/stats":
            return self.send_json(dashboard_data())
        if path == "/api/sync/status":
            return self.send_json(sync_summary())
        match = re.fullmatch(r"/api/books/(\d+)", path)
        if match:
            data = book_data(int(match.group(1)))
            return self.send_json(data or {"error": "Book details are unavailable."}, 200 if data else 404)
        if path not in ("/", "/index.html"):
            return self.send_error(404)
        body = (ROOT / "index.html").read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        if urlparse(self.path).path != "/api/sync":
            return self.send_error(404)
        host = (self.headers.get("Host") or "").split(":", 1)[0].lower()
        if host not in ("localhost", "127.0.0.1"):
            return self.send_error(403)
        origin = self.headers.get("Origin")
        if not origin or urlparse(origin).hostname not in ("localhost", "127.0.0.1"):
            return self.send_error(403)
        started, message = launch_scheduled_sync()
        return self.send_json({"started": started, "message": message}, 202 if started else 409)

    def log_message(self, fmt, *args):
        print(f"{self.log_date_time_string()} {fmt % args}")


if __name__ == "__main__":
    DB_PATH.parent.mkdir(exist_ok=True)
    print(f"KOReader dashboard: http://localhost:{PORT}")
    print(f"Database: {DB_PATH} (read-only)")
    ThreadingHTTPServer((HOST, PORT), Handler).serve_forever()
