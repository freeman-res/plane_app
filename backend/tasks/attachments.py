"""Task files follow the task on project moves, trash and restore."""

import sqlite3
from contextlib import closing
from pathlib import PureWindowsPath
from urllib.parse import quote

from fastapi import APIRouter, HTTPException, Request, Response
from fastapi.concurrency import run_in_threadpool
from pydantic import BaseModel

from backend import database

router = APIRouter(prefix="/tasks/{task_id}/attachments")
MAX_BYTES = 20 * 1024 * 1024
EXTENSIONS = {".doc", ".docx", ".txt", ".png", ".ppt", ".pptx", ".pdf", ".xls", ".xlsx", ".md"}


class Attachment(BaseModel):
    id: int
    filename: str
    size: int


def _connect() -> sqlite3.Connection:
    conn = sqlite3.connect(database.DB_PATH)
    conn.execute("PRAGMA foreign_keys = ON")
    conn.row_factory = sqlite3.Row
    return conn


def _require_active(conn: sqlite3.Connection, task_id: int) -> None:
    if not conn.execute(
        "SELECT 1 FROM tasks WHERE id = ? AND deleted_at IS NULL", (task_id,)
    ).fetchone():
        raise HTTPException(404, "Задача не найдена или находится в корзине")


@router.get("")
def list_files(task_id: int) -> list[Attachment]:
    with closing(_connect()) as conn:
        _require_active(conn, task_id)
        rows = conn.execute(
            "SELECT id, filename, length(data) AS size FROM task_attachments "
            "WHERE task_id = ? ORDER BY id", (task_id,),
        )
        return [Attachment(**row) for row in rows]


def _store(task_id: int, filename: str, data: bytearray) -> Attachment:
    with closing(_connect()) as conn, conn:
        conn.execute("BEGIN IMMEDIATE")
        _require_active(conn, task_id)
        cursor = conn.execute(
            "INSERT INTO task_attachments(task_id, filename, data) VALUES (?, ?, ?)",
            (task_id, filename, data),
        )
        return Attachment(id=cursor.lastrowid, filename=filename, size=len(data))


@router.post("", status_code=201)
async def upload_file(task_id: int, filename: str, request: Request) -> Attachment:
    name = PureWindowsPath(filename)
    if (
        len(filename) > 200 or filename != filename.strip()
        or any(ord(c) < 32 or c in '<>:"/\\|?*' for c in filename)
        or name.suffix.lower() not in EXTENSIONS
        or name.stem.split(".")[0].upper() in {
            "CON", "NUL", "AUX", "PRN", *(f"COM{i}" for i in range(1, 10)),
            *(f"LPT{i}" for i in range(1, 10)),
        }
    ):
        raise HTTPException(422, "Проверьте имя и расширение файла")
    data = bytearray()
    async for chunk in request.stream():
        if len(data) + len(chunk) > MAX_BYTES:
            raise HTTPException(413, "Файл больше 20 МБ")
        data.extend(chunk)
    if not data:
        raise HTTPException(422, "Нельзя прикрепить пустой файл")
    return await run_in_threadpool(_store, task_id, filename, data)


@router.get("/{file_id}")
def download_file(task_id: int, file_id: int) -> Response:
    with closing(_connect()) as conn:
        row = conn.execute(
            "SELECT a.filename, a.data FROM task_attachments a JOIN tasks t ON t.id=a.task_id "
            "WHERE a.id=? AND t.id=? AND t.deleted_at IS NULL", (file_id, task_id),
        ).fetchone()
        if row is None:
            raise HTTPException(404, "Файл не найден")
        return Response(
            row["data"], media_type="application/octet-stream",
            headers={
                "Content-Disposition": "attachment; filename*=UTF-8''" + quote(row["filename"]),
                "X-Content-Type-Options": "nosniff",
                "Cache-Control": "no-store",
            },
        )


@router.delete("/{file_id}", status_code=204)
def remove_file(task_id: int, file_id: int) -> None:
    with closing(_connect()) as conn, conn:
        cursor = conn.execute(
            "DELETE FROM task_attachments WHERE id=? AND task_id=? "
            "AND EXISTS (SELECT 1 FROM tasks WHERE id=? AND deleted_at IS NULL)",
            (file_id, task_id, task_id),
        )
        if not cursor.rowcount:
            raise HTTPException(404, "Файл не найден")
