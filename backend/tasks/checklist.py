"""Small, independently editable checklists attached to existing tasks."""

import sqlite3
from contextlib import closing

from fastapi import APIRouter, HTTPException
from pydantic import BaseModel, Field

from backend import database


router = APIRouter()


class ChecklistItem(BaseModel):
    id: int
    task_id: int
    text: str
    is_done: bool
    position: int


class ChecklistCreate(BaseModel):
    text: str = Field(min_length=1, max_length=500)


class ChecklistUpdate(BaseModel):
    text: str | None = Field(default=None, min_length=1, max_length=500)
    is_done: bool | None = None


def _connection() -> sqlite3.Connection:
    conn = sqlite3.connect(database.DB_PATH)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys = ON")
    return conn


def _require_task(conn: sqlite3.Connection, task_id: int) -> None:
    if conn.execute(
        "SELECT 1 FROM tasks WHERE id = ? AND deleted_at IS NULL", (task_id,)
    ).fetchone() is None:
        raise HTTPException(status_code=404, detail="Task not found")


def _item(row: sqlite3.Row) -> ChecklistItem:
    return ChecklistItem(**dict(row))


@router.get("/tasks/{task_id}/checklist", response_model=list[ChecklistItem])
def list_checklist(task_id: int) -> list[ChecklistItem]:
    with closing(_connection()) as conn:
        _require_task(conn, task_id)
        rows = conn.execute(
            "SELECT * FROM task_checklist WHERE task_id = ? ORDER BY position, id",
            (task_id,),
        ).fetchall()
        return [_item(row) for row in rows]


@router.post("/tasks/{task_id}/checklist", response_model=ChecklistItem, status_code=201)
def add_checklist_item(task_id: int, payload: ChecklistCreate) -> ChecklistItem:
    text = payload.text.strip()
    if not text:
        raise HTTPException(status_code=422, detail="Checklist text cannot be empty")
    with closing(_connection()) as conn:
        _require_task(conn, task_id)
        position = conn.execute(
            "SELECT COALESCE(MAX(position) + 1, 0) FROM task_checklist WHERE task_id = ?",
            (task_id,),
        ).fetchone()[0]
        cursor = conn.execute(
            "INSERT INTO task_checklist(task_id, text, position) VALUES (?, ?, ?)",
            (task_id, text, position),
        )
        row = conn.execute(
            "SELECT * FROM task_checklist WHERE id = ?", (cursor.lastrowid,)
        ).fetchone()
        conn.commit()
        return _item(row)


@router.patch("/tasks/{task_id}/checklist/{item_id}", response_model=ChecklistItem)
def edit_checklist_item(
    task_id: int, item_id: int, payload: ChecklistUpdate
) -> ChecklistItem:
    fields = payload.model_fields_set
    if not fields or ("text" in fields and (payload.text is None or not payload.text.strip())) \
            or ("is_done" in fields and payload.is_done is None):
        raise HTTPException(status_code=422, detail="Invalid checklist update")
    with closing(_connection()) as conn:
        _require_task(conn, task_id)
        row = conn.execute(
            "SELECT * FROM task_checklist WHERE id = ? AND task_id = ?",
            (item_id, task_id),
        ).fetchone()
        if row is None:
            raise HTTPException(status_code=404, detail="Checklist item not found")
        conn.execute(
            "UPDATE task_checklist SET text = ?, is_done = ? WHERE id = ?",
            (payload.text.strip() if "text" in fields else row["text"],
             int(payload.is_done) if "is_done" in fields else row["is_done"], item_id),
        )
        updated = conn.execute(
            "SELECT * FROM task_checklist WHERE id = ?", (item_id,)
        ).fetchone()
        conn.commit()
        return _item(updated)


@router.delete("/tasks/{task_id}/checklist/{item_id}", status_code=204)
def remove_checklist_item(task_id: int, item_id: int) -> None:
    with closing(_connection()) as conn:
        _require_task(conn, task_id)
        cursor = conn.execute(
            "DELETE FROM task_checklist WHERE id = ? AND task_id = ?", (item_id, task_id)
        )
        if cursor.rowcount == 0:
            raise HTTPException(status_code=404, detail="Checklist item not found")
        conn.commit()
