import argparse
import datetime as dt
import os
from pathlib import Path
import shutil
import sqlite3
import sys
import tempfile


def integrity_check(path: Path) -> None:
    connection = sqlite3.connect(str(path), timeout=10)
    try:
        result = connection.execute("PRAGMA integrity_check").fetchone()
        if not result or result[0] != "ok":
            raise RuntimeError(f"SQLite integrity_check failed: {result!r}")
        # Confirm this is a KOReader statistics database rather than an empty or unrelated file.
        tables = {row[0] for row in connection.execute(
            "SELECT name FROM sqlite_master WHERE type='table'"
        )}
        if not tables:
            raise RuntimeError("Database contains no tables")
        # Backup API folds any downloaded WAL into a clean standalone SQLite file.
        return connection
    except Exception:
        connection.close()
        raise


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", required=True, type=Path)
    parser.add_argument("--target", required=True, type=Path)
    parser.add_argument("--backup-dir", required=True, type=Path)
    args = parser.parse_args()

    source, target, backup_dir = args.source, args.target, args.backup_dir
    if not source.is_file() or source.stat().st_size < 4096:
        raise RuntimeError("Downloaded database is missing or implausibly small")
    # The shared-memory file is a transient WAL index, not database content.
    # Never reuse a copy of it transferred from the Kindle.
    source_shm = Path(str(source) + "-shm")
    if source_shm.exists():
        source_shm.unlink()
    target.parent.mkdir(parents=True, exist_ok=True)
    backup_dir.mkdir(parents=True, exist_ok=True)

    fd, candidate_name = tempfile.mkstemp(prefix="statistics-verified-", suffix=".sqlite3", dir=target.parent)
    os.close(fd)
    candidate = Path(candidate_name)
    try:
        src = integrity_check(source)
        try:
            dst = sqlite3.connect(str(candidate))
            try:
                src.backup(dst)
                result = dst.execute("PRAGMA integrity_check").fetchone()
                if not result or result[0] != "ok":
                    raise RuntimeError(f"Verified copy failed integrity_check: {result!r}")
                if dst.execute("SELECT COUNT(*) FROM sqlite_master WHERE type='table'").fetchone()[0] == 0:
                    raise RuntimeError("Verified copy contains no tables")
            finally:
                dst.close()
        finally:
            src.close()

        if target.exists():
            stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S")
            backup = backup_dir / f"statistics-{stamp}.sqlite3"
            shutil.copy2(target, backup)
            # Verify the backup before the live file can be replaced.
            old = sqlite3.connect(str(backup))
            try:
                result = old.execute("PRAGMA integrity_check").fetchone()
                if not result or result[0] != "ok":
                    raise RuntimeError(f"Existing database backup failed verification: {result!r}")
            finally:
                old.close()

        os.replace(candidate, target)
        print(f"Installed verified KOReader database: {target}")
        return 0
    finally:
        if candidate.exists():
            candidate.unlink()


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as error:
        print(f"ERROR: {error}", file=sys.stderr)
        raise SystemExit(1)
