"""Make and verify a complete local project archive, including Git and build files.

Run from anywhere: .venv/Scripts/python.exe scripts/backup_project.py
Archives live under backups/, outside the archive itself. SQLite databases are
copied via the SQLite backup API so the snapshot remains valid while the server
is running.
"""

import hashlib
import os
import sqlite3
import tempfile
import zipfile
from contextlib import closing
from datetime import datetime, timedelta, timezone
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
DESTINATION = ROOT / "backups"
SQLITE_EXTENSIONS = {".db", ".sqlite", ".sqlite3"}


def snapshot_database(source: Path) -> Path:
    fd, filename = tempfile.mkstemp(prefix="sqlite-snapshot-", suffix=".db", dir=DESTINATION)
    os.close(fd)
    snapshot = Path(filename)
    try:
        with closing(sqlite3.connect(source, timeout=10)) as original:
            with closing(sqlite3.connect(snapshot)) as target:
                original.backup(target)
    except Exception:
        snapshot.unlink(missing_ok=True)
        raise
    return snapshot


def backup() -> Path:
    DESTINATION.mkdir(exist_ok=True)
    now = datetime.now(timezone(timedelta(hours=3)))
    name = f"project_full_{now:%Y-%m-%d_%H-%M-%S}.zip"
    output = DESTINATION / name
    pending = DESTINATION / f"{name}.partial"
    if output.exists() or pending.exists():
        raise FileExistsError(output)

    files: list[Path] = []
    for directory, subdirectories, names in os.walk(ROOT, followlinks=False):
        folder = Path(directory)
        if folder == ROOT:
            subdirectories[:] = [name for name in subdirectories if name != "backups"]
        files.extend(
            folder / filename for filename in names
            if not filename.endswith(("-wal", "-shm", "-journal"))
        )

    try:
        with zipfile.ZipFile(pending, "w", zipfile.ZIP_DEFLATED, compresslevel=6,
                             allowZip64=True) as archive:
            for index, path in enumerate(files, start=1):
                relative = path.relative_to(ROOT)
                if path.suffix.lower() in SQLITE_EXTENSIONS:
                    snapshot = snapshot_database(path)
                    try:
                        archive.write(snapshot, relative.as_posix())
                    finally:
                        snapshot.unlink(missing_ok=True)
                else:
                    archive.write(path, relative.as_posix())
                if index % 500 == 0:
                    print(f"Archived {index}/{len(files)} files", flush=True)

        with zipfile.ZipFile(pending) as archive:
            failed = archive.testzip()
            if failed is not None:
                raise ValueError(f"CRC verification failed: {failed}")
            if len(archive.namelist()) != len(files):
                raise ValueError("Archive file count does not match the source")

        with pending.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
        pending.rename(output)
        output.with_suffix(".sha256").write_text(f"{digest}  {name}\n", encoding="ascii")
        print(f"Backup: {output}")
        print(f"Files: {len(files)}; size: {output.stat().st_size:,} bytes")
        print(f"SHA256: {digest}")
        return output
    finally:
        pending.unlink(missing_ok=True)


if __name__ == "__main__":
    backup()
