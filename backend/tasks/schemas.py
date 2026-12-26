from datetime import date, datetime, time, timedelta
from typing import Literal

from pydantic import BaseModel, Field, computed_field, field_validator, model_validator

from backend.schedule.schemas import ScheduleOccurrence


TaskStatus = Literal["todo", "in_progress", "done"]
TaskPriority = Literal["low", "medium", "high"]
MoscowCategory = Literal["must", "should", "could", "wont"]
SortBy = Literal["priority", "deadline"]


def check_task_time(start_date: date, deadline: date | None, start: time | None,
                    end: time | None) -> None:
    if start is None and end is None:
        return
    if end is not None and deadline is None:
        raise ValueError("end_time requires a deadline")
    if any(t.tzinfo is not None for t in (start, end) if t is not None):
        raise ValueError("Use local time without a timezone offset")
    if any(t.second or t.microsecond for t in (start, end) if t is not None):
        raise ValueError("Use minute precision for task time")
    if start_date == deadline and start is not None and end is not None and start >= end:
        raise ValueError("end_time must be later than start_time on the same day")


def clean_tags(tags: list[str]) -> list[str]:
    if len(tags) > 20:
        raise ValueError("A task can have at most 20 tags")
    result: list[str] = []
    seen: set[str] = set()
    for raw in tags:
        name = raw.strip()
        if not name or len(name) > 32:
            raise ValueError("Tag length must be between 1 and 32 characters")
        if name.casefold() in seen:
            raise ValueError("Duplicate tag")
        seen.add(name.casefold())
        result.append(name)
    return result


class TaskCreate(BaseModel):
    parent_id: int | None = Field(default=None, ge=1)
    title: str = Field(min_length=1, max_length=200)
    description: str = ""
    project_id: int | None = Field(default=None, ge=1)
    status: TaskStatus = "todo"
    start_date: date = Field(default_factory=date.today)
    deadline: date | None = None
    start_time: time | None = None
    end_time: time | None = None
    priority: TaskPriority = "medium"
    urgent: bool | None = None
    moscow: MoscowCategory | None = None
    tags: list[str] = Field(default_factory=list)

    @field_validator("tags")
    @classmethod
    def validate_tags(cls, tags: list[str]) -> list[str]:
        return clean_tags(tags)

    @model_validator(mode="after")
    def check_dates(self) -> "TaskCreate":
        if self.deadline is not None and self.deadline < self.start_date:
            raise ValueError("Deadline cannot be earlier than start date")
        if "start_time" not in self.model_fields_set and self.start_date == date.today():
            self.start_time = datetime.now().time().replace(second=0, microsecond=0)
        check_task_time(self.start_date, self.deadline, self.start_time, self.end_time)
        return self


class Task(TaskCreate):
    id: int
    attachment_count: int = 0
    deleted_at: datetime | None = None
    completed_at: datetime | None = None
    series_id: str | None = None

    @computed_field
    @property
    def is_overdue(self) -> bool:
        if self.status == "done" or self.deadline is None:
            return False
        if self.end_time is None:
            return self.deadline < date.today()
        return datetime.now() >= datetime.combine(self.deadline, self.end_time)

    @computed_field
    @property
    def is_urgent(self) -> bool:
        if self.urgent is not None:
            return self.urgent
        return self.deadline is not None and self.deadline <= date.today() + timedelta(days=2)

    @computed_field
    @property
    def matrix_quadrant(self) -> str:
        importance = "important" if self.priority == "high" else "not_important"
        return f"{'urgent' if self.is_urgent else 'not_urgent'}_{importance}"


class TaskUpdate(BaseModel):
    parent_id: int | None = Field(default=None, ge=1)
    title: str | None = Field(default=None, min_length=1, max_length=200)
    description: str | None = None
    status: TaskStatus | None = None
    project_id: int | None = Field(default=None, ge=1)
    start_date: date | None = None
    deadline: date | None = None
    start_time: time | None = None
    end_time: time | None = None
    priority: TaskPriority | None = None
    urgent: bool | None = None
    moscow: MoscowCategory | None = None
    tags: list[str] | None = None

    @field_validator("tags")
    @classmethod
    def validate_tags(cls, tags: list[str] | None) -> list[str] | None:
        return clean_tags(tags) if tags is not None else None

    @model_validator(mode="after")
    def check_fields(self) -> "TaskUpdate":
        changes = self.model_dump(exclude_unset=True)
        if not changes or any(
            value is None
            for field, value in changes.items()
            if field not in {"parent_id", "project_id", "deadline", "start_time", "end_time", "urgent", "moscow"}
        ):
            raise ValueError("Provide at least one non-null task field")
        return self


class CalendarDay(BaseModel):
    date: date
    tasks: list[Task]
    schedule: list[ScheduleOccurrence] = Field(default_factory=list)


class CalendarMonth(BaseModel):
    year: int
    month: int
    days: list[CalendarDay]


class TaskTimeline(BaseModel):
    start: date
    end: date
    days: list[CalendarDay]


class TaskMatrix(BaseModel):
    urgent_important: list[Task]
    not_urgent_important: list[Task]
    urgent_not_important: list[Task]
    not_urgent_not_important: list[Task]


class TaskMoscow(BaseModel):
    must: list[Task]
    should: list[Task]
    could: list[Task]
    wont: list[Task]
    unassigned: list[Task]


class TaskBatchCreate(BaseModel):
    tasks: list[TaskCreate] = Field(min_length=1, max_length=50)


class TaskSeriesCreate(TaskCreate):
    repeat_unit: Literal["day", "week", "month", "year"]
    repeat_interval: int = Field(default=1, ge=1, le=365)
    count: int | None = Field(default=None, ge=2, le=366)
    ends_on: date | None = None

    @model_validator(mode="after")
    def check_limit(self) -> "TaskSeriesCreate":
        if (self.count is None) == (self.ends_on is None):
            raise ValueError("Choose either count or ends_on")
        if self.ends_on is not None and self.ends_on <= self.start_date:
            raise ValueError("Series must extend beyond the first start date")
        return self
