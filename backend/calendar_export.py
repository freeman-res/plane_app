"""Generate interoperable iCalendar files from the stored tasks and lessons."""

from datetime import date, datetime, timedelta, timezone
from typing import Annotated, Literal

from fastapi import APIRouter, Query
from fastapi.responses import Response

from backend.schedule.repository import list_entries
from backend.schedule.service import repeat_rule
from backend.tasks.repository import list_tasks


router = APIRouter()
ExportKind = Literal["all", "tasks", "schedule"]


def _escape(value: str) -> str:
    return (value.replace("\\", "\\\\").replace("\r\n", "\n")
            .replace("\r", "\n").replace("\n", "\\n")
            .replace(",", "\\,").replace(";", "\\;"))


def _stamp(day: date, clock) -> str:
    return f"{day:%Y%m%d}T{clock.hour:02d}{clock.minute:02d}00"


def _fold(line: str) -> str:
    """Fold physical lines to at most 75 UTF-8 octets (RFC 5545)."""
    output: list[str] = []
    part = ""
    length = 0
    for character in line:
        width = len(character.encode("utf-8"))
        if length + width > 75:
            output.append(part)
            part, length = " " + character, 1 + width
        else:
            part += character
            length += width
    output.append(part)
    return "\r\n".join(output)


def build_calendar(kind: ExportKind = "all", project_id: int | None = None,
                   without_project: bool = False) -> bytes:
    now = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//WorkNotes//Calendar//RU", "CALSCALE:GREGORIAN", "METHOD:PUBLISH"]
    if kind in ("all", "tasks"):
        for task in list_tasks(project_id=project_id):
            if without_project and task.project_id is not None:
                continue
            lines += ["BEGIN:VEVENT", f"UID:task-{task.id}@worknotes.local", f"DTSTAMP:{now}",
                      f"SUMMARY:{_escape(task.title)}", f"DESCRIPTION:{_escape(task.description)}"]
            if task.deadline is not None and task.start_time is not None and task.end_time is not None:
                lines += [f"DTSTART:{_stamp(task.start_date, task.start_time)}",
                          "X-WORKNOTES-TASK:TRUE",
                          f"DTEND:{_stamp(task.deadline, task.end_time)}"]
            elif task.deadline is not None and task.end_time is not None:
                # A deadline is a point in time. Preserve its planning start on re-import.
                lines += [f"DTSTART:{_stamp(task.deadline, task.end_time)}",
                          f"X-WORKNOTES-START-DATE:{task.start_date:%Y%m%d}"]
            else:
                first = task.start_date
                if task.start_time is not None:
                    lines.append(f"X-WORKNOTES-START-TIME:{task.start_time:%H%M}")
                last = task.deadline or first
                lines += [f"DTSTART;VALUE=DATE:{first:%Y%m%d}",
                          f"DTEND;VALUE=DATE:{last + timedelta(days=1):%Y%m%d}"]
            if task.tags:
                lines.append("CATEGORIES:" + ",".join(_escape(tag) for tag in task.tags))
            lines.append("END:VEVENT")
    if kind in ("all", "schedule"):
        for entry in list_entries(project_id):
            if without_project and entry.project_id is not None:
                continue
            unit, interval = repeat_rule(entry)
            skipped = set(entry.excluded_dates)
            for edit in entry.overrides:
                if edit.original_date not in skipped:
                    lines += ["BEGIN:VEVENT",
                              f"UID:override-{entry.id}-{edit.original_date}@worknotes.local",
                              f"DTSTAMP:{now}", f"SUMMARY:{_escape(edit.title)}",
                              f"DESCRIPTION:{_escape(edit.description)}",
                              f"DTSTART:{_stamp(edit.date, edit.start_time)}",
                              f"DTEND:{_stamp(edit.date, edit.end_time)}", "END:VEVENT"]
                skipped.add(edit.original_date)
            if unit == "once" and entry.first_date in skipped:
                continue
            lines += ["BEGIN:VEVENT", f"UID:schedule-{entry.id}@worknotes.local", f"DTSTAMP:{now}",
                      f"SUMMARY:{_escape(entry.title)}", f"DESCRIPTION:{_escape(entry.description)}",
                      f"DTSTART:{_stamp(entry.first_date, entry.start_time)}",
                      f"DTEND:{_stamp(entry.first_date, entry.end_time)}"]
            if unit != "once":
                rule = f"FREQ={unit.upper()}LY;INTERVAL={interval}" if unit != "day" else f"FREQ=DAILY;INTERVAL={interval}"
                if unit == "week":
                    rule = f"FREQ=WEEKLY;INTERVAL={interval}"
                if entry.ends_on is not None:
                    rule += f";UNTIL={_stamp(entry.ends_on, entry.start_time)}"
                lines.append("RRULE:" + rule)
                for day in sorted(skipped):
                    lines.append(f"EXDATE:{_stamp(day, entry.start_time)}")
            lines.append("END:VEVENT")
    lines.append("END:VCALENDAR")
    return ("\r\n".join(_fold(line) for line in lines) + "\r\n").encode("utf-8")


@router.get("/calendar/export")
def export_calendar(kind: ExportKind = "all", project_id: Annotated[int | None, Query(ge=1)] = None,
                    without_project: bool = False) -> Response:
    filename = {"all": "worknotes-all.ics", "tasks": "worknotes-tasks.ics",
                "schedule": "worknotes-schedule.ics"}[kind]
    return Response(build_calendar(kind, project_id, without_project), media_type="text/calendar; charset=utf-8",
                    headers={"Content-Disposition": f'attachment; filename="{filename}"'})
