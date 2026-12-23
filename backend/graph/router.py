from datetime import date
from typing import Literal

from fastapi import APIRouter, HTTPException
from pydantic import BaseModel, Field

from backend.graph import service

router = APIRouter(tags=["graph"])


class Link(BaseModel):
    source: int = Field(ge=1)
    target: int = Field(ge=1)
    kind: Literal["related", "depends", "blocks"]


@router.get("/graph")
def get_graph(day: date | None = None, project_id: int | None = None):
    return service.graph(day, project_id)


@router.post("/task-links", status_code=201)
def create_link(link: Link):
    return {"id": service.add_link(link.source, link.target, link.kind)}


@router.delete("/task-links/{link_id}", status_code=204)
def delete_link(link_id: int) -> None:
    if not service.remove_link(link_id):
        raise HTTPException(404, "Связь уже удалена")
