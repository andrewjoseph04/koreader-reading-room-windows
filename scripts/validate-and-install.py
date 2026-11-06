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


def make_backup(target: Path, backup_dir: Path, stamp: str):
    if not target.exists():
        return None
    backup_dir.mkdir(parents=True, exist_ok=True)
    backup = backup_dir / f"statistics-{stamp}.sqlite3"
    shutil.copy2(target, backup)
    connection = sqlite3.connect(str(backup), timeout=10)
    try:
        result = connection.execute("PRAGMA integrity_check").fetchone()
        if not result or result[0] != "ok":
            raise RuntimeError(f"Existing database backup failed verification: {result!r} ({backup})")
    finally:
        connection.close()
    return backup


def staged_copy(source: Path, target: Path) -> Path:
    fd, name = tempfile.mkstemp(prefix="statistics-verified-", suffix=".sqlite3", dir=target.parent)
    os.close(fd)
    temp = Path(name)
    try:
        shutil.copy2(source, temp)
        connection = sqlite3.connect(str(temp), timeout=10)
        try:
            result = connection.execute("PRAGMA integrity_check").fetchone()
            if not result or result[0] != "ok":
                raise RuntimeError(f"Staged copy failed integrity_check: {result!r} ({temp})")
        finally:
            connection.close()
        return temp
    except Exception:
        if temp.exists():
            temp.unlink()
        raise


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", required=True, type=Path)
    parser.add_argument("--target", required=True, type=Path)
    parser.add_argument("--backup-dir", required=True, type=Path)
    parser.add_argument("--mirror-target", type=Path, help="Optional second dashboard database to update from the same verified snapshot")
    parser.add_argument("--mirror-backup-dir", type=Path, help="Backup folder for the optional second database")
    args = parser.parse_args()

    source, target, backup_dir = args.source, args.target, args.backup_dir
    mirror_target = args.mirror_target
    mirror_backup_dir = args.mirror_backup_dir or (mirror_target.parent / "backups" if mirror_target else None)
    if mirror_target and target.resolve() == mirror_target.resolve():
        raise RuntimeError("Primary and mirror targets must be different files")
    if not source.is_file() or source.stat().st_size < 4096:
        raise RuntimeError("Downloaded database is missing or implausibly small")
    # The shared-memory file is a transient WAL index, not database content.
    # Never reuse a copy of it transferred from the Kindle.
    source_shm = Path(str(source) + "-shm")
    if source_shm.exists():
        source_shm.unlink()
    targets = [(target, backup_dir)]
    if mirror_target:
        targets.append((mirror_target, mirror_backup_dir))
    for path, _backup in targets:
        path.parent.mkdir(parents=True, exist_ok=True)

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

        stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S")
        backups = {path: make_backup(path, backups_dir, stamp) for path, backups_dir in targets}
        staged = [(candidate, target)]
        if mirror_target:
            staged.append((staged_copy(candidate, mirror_target), mirror_target))

        replaced = []
        try:
            for temp, path in staged:
                os.replace(temp, path)
                replaced.append(path)
        except Exception as install_error:
            rollback_errors = []
            for path in reversed(replaced):
                backup = backups[path]
                try:
                    if backup:
                        rollback = staged_copy(backup, path)
                        os.replace(rollback, path)
                    else:
                        path.unlink(missing_ok=True)
                except Exception as rollback_error:
                    rollback_errors.append(f"{path}: {rollback_error}")
            if rollback_errors:
                raise RuntimeError(f"Install failed ({install_error}); rollback also failed: {'; '.join(rollback_errors)}") from install_error
            raise RuntimeError(f"Install failed and previous file(s) were restored: {install_error}") from install_error

        for _temp, path in staged:
            print(f"Installed verified KOReader database: {path}")
        return 0
    finally:
        for temp, _path in locals().get("staged", [(candidate, target)]):
            if temp.exists():
                temp.unlink()


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as error:
        print(f"ERROR: {error}", file=sys.stderr)
        raise SystemExit(1)
