from fastapi import FastAPI
from fastapi.responses import JSONResponse

from backend.graph.router import router as graph_router
from backend.graph.storage import GraphConflict

from backend.calendar_export import router as calendar_export_router
from backend.calendar_import import router as calendar_import_router
from backend.database import init_db
from backend.notes.router import router as notes_router
from backend.projects.router import router as projects_router
from backend.schedule.router import router as schedule_router
from backend.tasks.router import router as tasks_router
from backend.tasks.templates import router as templates_router
from backend.tasks.checklist import router as checklist_router
from backend.tasks.attachments import router as attachments_router


app = FastAPI()
init_db()
app.include_router(graph_router)
app.include_router(tasks_router)
app.include_router(checklist_router)
app.include_router(attachments_router)
app.include_router(templates_router)
app.include_router(projects_router)
app.include_router(notes_router)
app.include_router(schedule_router)
app.include_router(calendar_export_router)
app.include_router(calendar_import_router)


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok"}


@app.exception_handler(GraphConflict)
async def graph_conflict(request, exc: GraphConflict):
    return JSONResponse(status_code=409, content={"detail": str(exc)})
