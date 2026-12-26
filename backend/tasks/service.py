from datetime import date, timedelta
from itertools import islice
from uuid import uuid4

from backend.projects.repository import project_exists
from backend.schedule.service import occurrences, repeat_dates
from backend.tasks import repository
from backend.tasks.schemas import (
    CalendarDay, CalendarMonth, SortBy, Task, TaskCreate, TaskMatrix, TaskMoscow, TaskPriority,
    TaskSeriesCreate, TaskStatus, TaskTimeline, TaskUpdate, check_task_time,
)


class ProjectNotFound(Exception):
    pass


class InvalidDateRange(Exception):
    pass


def list_tasks(
    project_id: int | None = None,
    sort_by: SortBy | None = None,
    descending: bool | None = None,
    status: TaskStatus | None = None,
    priority: TaskPriority | None = None,
    tag: str | None = None,
    overdue: bool | None = None,
) -> list[Task]:
    return repository.list_tasks(
        project_id, sort_by, descending, status, priority, tag, overdue
    )


def task_matrix(project_id: int | None = None) -> TaskMatrix:
    groups: dict[str, list[Task]] = {
        "urgent_important": [], "not_urgent_important": [],
        "urgent_not_important": [], "not_urgent_not_important": [],
    }
    for task in repository.list_tasks(project_id=project_id, sort_by="priority"):
        if task.status != "done":
            groups[task.matrix_quadrant].append(task)
    return TaskMatrix(**groups)


def task_moscow(project_id: int | None = None) -> TaskMoscow:
    groups: dict[str, list[Task]] = {
        "must": [], "should": [], "could": [], "wont": [], "unassigned": [],
    }
    for task in repository.list_tasks(project_id=project_id, sort_by="priority"):
        if task.status != "done":
            groups[task.moscow or "unassigned"].append(task)
    return TaskMoscow(**groups)


def calendar_month(
    year: int, month: int, project_id: int | None = None,
    include_schedule: bool = False,
) -> CalendarMonth:
    from calendar import monthrange

    days: dict[date, list[Task]] = {}
    for task in repository.calendar_tasks(year, month, project_id):
        assert task.deadline is not None
        days.setdefault(task.deadline, []).append(task)
    scheduled = {}
    if include_schedule:
        first = date(year, month, 1)
        last = date(year, month, monthrange(year, month)[1])
        for item in occurrences(first, last, project_id):
            scheduled.setdefault(item.date, []).append(item)
    return CalendarMonth(
        year=year,
        month=month,
        days=[CalendarDay(
            date=day, tasks=days.get(day, []), schedule=scheduled.get(day, []),
        ) for day in sorted(days.keys() | scheduled.keys())],
    )


def timeline_period(start: date, end: date, project_id: int | None = None,
                    include_schedule: bool = False) -> TaskTimeline:
    if end < start or (end - start).days > 30:
        raise InvalidDateRange("Timeline range must contain 1 to 31 days")
    days: dict[date, list[Task]] = {}
    for task in repository.timeline_tasks(start, end, project_id):
        days.setdefault(task.deadline, []).append(task)
    scheduled: dict[date, list] = {}
    if include_schedule:
        for item in occurrences(start, end, project_id):
            scheduled.setdefault(item.date, []).append(item)
    return TaskTimeline(
        start=start, end=end,
        days=[CalendarDay(date=day, tasks=days.get(day, []), schedule=scheduled.get(day, []))
              for day in (start + timedelta(days=offset)
                          for offset in range((end - start).days + 1))],
    )


def create_task(task: TaskCreate) -> Task:
    if task.project_id is not None and not project_exists(task.project_id):
        raise ProjectNotFound
    return repository.create_task(task)


def create_tasks_batch(items: list[TaskCreate]) -> list[Task]:
    project_ids = {item.project_id for item in items if item.project_id is not None}
    if any(not project_exists(project_id) for project_id in project_ids):
        raise ProjectNotFound
    return repository.create_tasks_batch(items)


def update_task(task_id: int, update: TaskUpdate) -> Task | None:
    if update.project_id is not None and not project_exists(update.project_id):
        raise ProjectNotFound
    current = repository.get_task(task_id)
    if current is None:
        return None
    changes = update.model_dump(exclude_unset=True)
    start_date = changes.get("start_date", current.start_date)
    deadline = changes.get("deadline", current.deadline)
    if deadline is not None and deadline < start_date:
        raise InvalidDateRange
    try:
        check_task_time(start_date, deadline,
                        changes.get("start_time", current.start_time),
                        changes.get("end_time", current.end_time))
    except ValueError as exc:
        raise InvalidDateRange(str(exc)) from exc
    return repository.update_task(task_id, changes)


def delete_task(task_id: int) -> bool:
    return repository.delete_task(task_id)


def list_trash() -> list[Task]:
    return repository.list_trash()


def restore_task(task_id: int) -> Task | None:
    if not repository.restore_task(task_id):
        return None
    return repository.get_task(task_id)


def delete_permanently(task_id: int) -> bool:
    return repository.delete_permanently(task_id)


def create_series(payload: TaskSeriesCreate) -> list[Task]:
    if payload.project_id is not None and not project_exists(payload.project_id):
        raise ProjectNotFound
    first = payload.start_date
    duration = (payload.deadline or first) - first
    dates = repeat_dates(first, payload.repeat_unit, payload.repeat_interval,
                         first, payload.ends_on or date.max)
    starts = list(islice(dates, payload.count or 367))
    if not 2 <= len(starts) <= 366 or (payload.count and len(starts) != payload.count):
        raise InvalidDateRange("Series must contain 2 to 366 valid dates")
    if starts[-1] > date.max - duration:
        raise InvalidDateRange("Deadline exceeds the supported date range")
    task = TaskCreate.model_validate(payload.model_dump(include=set(TaskCreate.model_fields)))
    items = [
        task.model_copy(update={
            "start_date": start, "deadline": start + duration,
            "status": "todo" if index else task.status,
        })
        for index, start in enumerate(starts)
    ]
    return repository.create_tasks_batch(items, series_id=uuid4().hex)
