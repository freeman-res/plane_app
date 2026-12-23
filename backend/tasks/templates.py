"""Reusable ordered lists of task titles, independent of any project."""
import json
import sqlite3
from contextlib import closing
from typing import Annotated

from fastapi import APIRouter, HTTPException
from pydantic import BaseModel, Field, StringConstraints

from backend import database


router = APIRouter(prefix="/task-templates")
Label = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=200)]


class TemplateDraft(BaseModel):
    name: Label
    titles: list[Label] = Field(min_length=1, max_length=50)


class TaskTemplate(TemplateDraft):
    id: int


@router.get("")
def list_templates() -> list[TaskTemplate]:
    with closing(sqlite3.connect(database.DB_PATH)) as conn:
        return [TaskTemplate(id=key, name=name, titles=json.loads(titles))
                for key, name, titles in conn.execute(
                    "SELECT id, name, titles FROM task_templates ORDER BY id")]


@router.post("", status_code=201)
def create_template(payload: TemplateDraft) -> TaskTemplate:
    with closing(sqlite3.connect(database.DB_PATH)) as conn, conn:
        cursor = conn.execute("INSERT INTO task_templates (name, titles) VALUES (?, ?)",
                              (payload.name, json.dumps(payload.titles, ensure_ascii=False)))
        return TaskTemplate(id=cursor.lastrowid, **payload.model_dump())


@router.put("/{template_id}")
def update_template(template_id: int, payload: TemplateDraft) -> TaskTemplate:
    with closing(sqlite3.connect(database.DB_PATH)) as conn, conn:
        cursor = conn.execute("UPDATE task_templates SET name = ?, titles = ? WHERE id = ?",
                              (payload.name, json.dumps(payload.titles, ensure_ascii=False), template_id))
        if not cursor.rowcount:
            raise HTTPException(404, "Template not found")
        return TaskTemplate(id=template_id, **payload.model_dump())


@router.delete("/{template_id}", status_code=204)
def delete_template(template_id: int) -> None:
    with closing(sqlite3.connect(database.DB_PATH)) as conn, conn:
        if not conn.execute("DELETE FROM task_templates WHERE id = ?", (template_id,)).rowcount:
            raise HTTPException(404, "Template not found")
