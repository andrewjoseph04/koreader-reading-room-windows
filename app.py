from __future__ import annotations

import json
import sqlite3
from datetime import date, datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parent
DB_PATH = ROOT / "data" / "statistics.sqlite3"
HOST, PORT = "127.0.0.1", 8765


def connect_db():
    if not DB_PATH.is_file():
        return None
    # mode=ro guarantees this app cannot alter the Kindle database.
    return sqlite3.connect(f"file:{DB_PATH.as_posix()}?mode=ro", uri=True, timeout=2)


def dashboard_data():
    con = connect_db()
    if con is None:
        return {"ready": False, "message": "Copy statistics.sqlite3 into the data folder to see your reading stats."}
    try:
        con.execute("PRAGMA query_only=ON")
        version = con.execute("PRAGMA user_version").fetchone()[0]
        objects = {r[0]: r[1] for r in con.execute("SELECT name,type FROM sqlite_master")}
        if "book" not in objects:
            return {"ready": False, "message": "This file does not contain KOReader's statistics tables (book table missing)."}
        book_cols = {r[1] for r in con.execute("PRAGMA table_info(book)")}
        if not {"id", "title"}.issubset(book_cols):
            return {"ready": False, "message": "The book table has an unsupported layout."}
        stat_table = "page_stat" if objects.get("page_stat") in ("table", "view") else "page_stat_data" if objects.get("page_stat_data") == "table" else None
        if not stat_table:
            return {"ready": False, "message": "No supported KOReader reading-session table or view was found."}
        stat_cols = {r[1] for r in con.execute(f"PRAGMA table_info({stat_table})")}
        needed = {"id_book", "start_time", "duration"}
        if not needed.issubset(stat_cols):
            return {"ready": False, "message": "Reading-session columns do not match a supported KOReader schema."}
        # Ignore invalid and zero-length rows rather than presenting them as reading.
        rows = con.execute(f'''SELECT s.id_book, s.start_time, s.duration, b.title,
                   COALESCE(b.authors, '') {', s.page' if 'page' in stat_cols else ''}
                   FROM {stat_table} s LEFT JOIN book b ON b.id=s.id_book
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
            item = by_book.setdefault(str(bid), {"title": title or "Untitled", "author": author or "", "seconds": 0, "days": set(), "pages": set()})
            item["seconds"] += seconds
            item["days"].add(day)
            if "page" in stat_cols and row[5] is not None:
                item["pages"].add(int(row[5]))
        today = date.today()
        last30 = [(today - timedelta(days=i)).isoformat() for i in range(29, -1, -1)]
        total_seconds = sum(daily.values())
        active_days = sorted(daily)
        streak, cursor = 0, today
        if cursor.isoformat() not in daily:
            cursor -= timedelta(days=1)
        while cursor.isoformat() in daily:
            streak += 1
            cursor -= timedelta(days=1)
        books = sorted(({"title": v["title"], "author": v["author"], "seconds": v["seconds"], "days": len(v["days"]), "pages": len(v["pages"])} for v in by_book.values()), key=lambda b: b["seconds"], reverse=True)
        return {"ready": True, "schema": version, "totalSeconds": total_seconds, "totalBooks": len(by_book), "activeDays": len(active_days), "streak": streak,
                "days": [{"date": d, "seconds": daily.get(d, 0)} for d in last30], "books": books[:8],
                "lastUpdated": datetime.fromtimestamp(DB_PATH.stat().st_mtime).isoformat(timespec="minutes"), "sessionCount": len(rows)}
    except sqlite3.DatabaseError as e:
        return {"ready": False, "message": f"Could not read this SQLite database: {e}. Re-copy the file after safely ejecting the Kindle."}
    finally:
        con.close()


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if urlparse(self.path).path == "/api/stats":
            body = json.dumps(dashboard_data()).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if urlparse(self.path).path not in ("/", "/index.html"):
            self.send_error(404)
            return
        body = (ROOT / "index.html").read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):
        print(f"{self.log_date_time_string()} {fmt % args}")


if __name__ == "__main__":
    DB_PATH.parent.mkdir(exist_ok=True)
    print(f"KOReader dashboard: http://localhost:{PORT}")
    print(f"Database: {DB_PATH} (read-only)")
    ThreadingHTTPServer((HOST, PORT), Handler).serve_forever()
