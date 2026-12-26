"""Preview and explicitly import a safe subset of iCalendar VEVENT records.

Unsupported calendar features are reported per event; they are never silently
reinterpreted as ordinary one-off appointments.
"""

import hashlib
import re
import sqlite3
from contextlib import closing
from datetime import date, datetime, timedelta, timezone
from typing import Literal

from fastapi import APIRouter, Body, HTTPException
from pydantic import BaseModel, Field, ValidationError

from backend.database import DB_PATH
from backend.schedule.schemas import ScheduleCreate, ScheduleEntry
from backend.schedule.service import is_occurrence
from backend.tasks.schemas import TaskCreate, clean_tags


router = APIRouter()
_MAX_BYTES = 2_000_000
_MAX_EVENTS = 500
_FREQUENCIES = {"DAILY": "day", "WEEKLY": "week", "MONTHLY": "month", "YEARLY": "year"}


def _unescape(value: str) -> str:
    return re.sub(r"\\([\\,;nN])", lambda match: "\n" if match[1] in "nN" else match[1], value)


def _categories(value: str) -> list[str]:
    parts: list[str] = []
    current = ""
    escaped = False
    for char in value:
        if char == "," and not escaped:
            parts.append(_unescape(current))
            current = ""
        else:
            current += char
        if char == "\\" and not escaped:
            escaped = True
        else:
            escaped = False
    parts.append(_unescape(current))
    return parts


def _lines(source: str) -> list[str]:
    result: list[str] = []
    for physical in source.lstrip("\ufeff").splitlines():
        if physical.startswith((" ", "\t")) and result:
            result[-1] += physical[1:]
        else:
            result.append(physical)
    return result


def _moment(raw: str, parameters: str) -> tuple[date | datetime, bool]:
    if "TZID=" in parameters.upper():
        raise ValueError("События с TZID пока не поддерживаются: часовой пояс нельзя терять")
    if "VALUE=DATE" in parameters.upper() or re.fullmatch(r"\d{8}", raw):
        return datetime.strptime(raw, "%Y%m%d").date(), False
    if not re.fullmatch(r"\d{8}T\d{6}Z?", raw):
        raise ValueError("Неверная дата или время события")
    moment = datetime.strptime(raw.rstrip("Z"), "%Y%m%dT%H%M%S")
    if raw.endswith("Z"):
        return moment.replace(tzinfo=timezone.utc).astimezone().replace(tzinfo=None), True
    return moment, False


def _rule(text: str, first: date) -> tuple[str, int, date | None]:
    values = dict(part.split("=", 1) for part in text.split(";") if "=" in part)
    allowed = {"FREQ", "INTERVAL", "UNTIL", "BYDAY", "BYMONTHDAY", "BYMONTH"}
    if set(values) - allowed or values.get("FREQ") not in _FREQUENCIES:
        raise ValueError("Это правило повтора пока не поддерживается")
    unit = _FREQUENCIES[values["FREQ"]]
    try:
        interval = int(values.get("INTERVAL", "1"))
    except ValueError:
        raise ValueError("Неверный интервал повтора") from None
    if not 1 <= interval <= 365:
        raise ValueError("Интервал повтора должен быть от 1 до 365")
    weekday = ("MO", "TU", "WE", "TH", "FR", "SA", "SU")[first.weekday()]
    supported_filters = {"day": set(), "week": {"BYDAY"},
                         "month": {"BYMONTHDAY"}, "year": {"BYMONTH", "BYMONTHDAY"}}[unit]
    if (set(values) & {"BYDAY", "BYMONTHDAY", "BYMONTH"}) - supported_filters:
        raise ValueError("Фильтры дней в этом правиле повтора пока не поддерживаются")
    if (values.get("BYDAY", weekday) != weekday or
        values.get("BYMONTHDAY", str(first.day)) != str(first.day) or
        values.get("BYMONTH", str(first.month)) != str(first.month)):
        raise ValueError("Повтор по нескольким дням или со сдвигом дня пока не поддерживается")
    until = None
    if "UNTIL" in values:
        until_value, _ = _moment(values["UNTIL"], "")
        until = until_value.date() if isinstance(until_value, datetime) else until_value
        if until < first:
            raise ValueError("Конец серии раньше первого события")
    return unit, interval, until


def _event(properties: list[str]) -> dict:
    data: dict[str, list[tuple[str, str]]] = {}
    for line in properties:
        if ":" not in line:
            continue
        key, value = line.split(":", 1)
        name, _, parameters = key.partition(";")
        data.setdefault(name.upper(), []).append((value, parameters))
    uid = data.get("UID", [("", "")])[0][0]
    if not uid:
        uid = "generated-" + hashlib.sha256("\n".join(properties).encode("utf-8")).hexdigest()
    result = {"uid": uid[:512], "title": _unescape(data.get("SUMMARY", [("Без названия", "")])[0][0]),
              "description": _unescape(data.get("DESCRIPTION", [("", "")])[0][0]),
              "issue": None, "duplicate": False, "repeat_unit": None,
              "repeat_interval": 1, "ends_on": None, "excluded_dates": [],
              "first_date": None, "last_date": None, "start_time": None, "end_time": None,
              "tags": []}
    try:
        if "RECURRENCE-ID" in data or "RDATE" in data or "STATUS" in data and data["STATUS"][0][0] == "CANCELLED":
            raise ValueError("Изменения отдельных экземпляров серии пока не поддерживаются")
        deadline_only = "X-WORKNOTES-START-DATE" in data and "DTEND" not in data
        if (len(data.get("RRULE", [])) > 1 or len(data.get("DTSTART", [])) != 1
                or (not deadline_only and len(data.get("DTEND", [])) != 1)):
            raise ValueError("Нужны одна дата начала и одна дата окончания")
        result["tags"] = clean_tags([
            tag for raw, _ in data.get("CATEGORIES", []) for tag in _categories(raw)
        ])
        if result["tags"] and ("RRULE" in data or "EXDATE" in data):
            raise ValueError("Категории повторяющегося занятия пока нельзя сохранить")
        start, utc_start = _moment(*data["DTSTART"][0])
        if not deadline_only:
            end, utc_end = _moment(*data["DTEND"][0])
        if deadline_only:
            first = datetime.strptime(data["X-WORKNOTES-START-DATE"][0][0], "%Y%m%d").date()
            if (not isinstance(start, datetime) or start.date() < first or start.second
                    or start.microsecond or "RRULE" in data or "EXDATE" in data):
                raise ValueError("Неверное время дедлайна")
            result.update(first_date=first.isoformat(), last_date=start.date().isoformat(),
                          end_time=start.strftime("%H:%M"))
        elif isinstance(start, date) and not isinstance(start, datetime):
            if not isinstance(end, date) or isinstance(end, datetime) or end <= start:
                raise ValueError("У события на весь день неверная дата окончания")
            if "X-WORKNOTES-START-TIME" in data:
                clock = datetime.strptime(data["X-WORKNOTES-START-TIME"][0][0], "%H%M")
                result["start_time"] = clock.strftime("%H:%M")
            result["first_date"] = start.isoformat()
            result["last_date"] = (end - timedelta(days=1)).isoformat()
            if "RRULE" in data or "EXDATE" in data:
                raise ValueError("Повтор событий на весь день пока нельзя сохранить как серию задач")
        else:
            task_span = "X-WORKNOTES-TASK" in data and "RRULE" not in data
            if (not isinstance(end, datetime) or end <= start
                    or (end.date() != start.date() and not task_span)):
                raise ValueError("Событие должно закончиться после начала в тот же день")
            if start.second or end.second or start.microsecond or end.microsecond:
                raise ValueError("Поддерживается время с точностью до минуты")
            result.update(first_date=start.date().isoformat(), last_date=end.date().isoformat(),
                          start_time=start.strftime("%H:%M"), end_time=end.strftime("%H:%M"))
            if "RRULE" in data:
                if utc_start or utc_end:
                    raise ValueError("Повтор в UTC пока нельзя сохранить без риска сдвига времени")
                unit, interval, until = _rule(data["RRULE"][0][0], start.date())
                result.update(repeat_unit=unit, repeat_interval=interval,
                              ends_on=until.isoformat() if until else None)
            if "EXDATE" in data:
                if not result["repeat_unit"]:
                    raise ValueError("EXDATE указан без правила повтора")
                for raw, parameters in data["EXDATE"]:
                    for part in raw.split(","):
                        exception, is_utc = _moment(part, parameters)
                        if is_utc or not isinstance(exception, datetime):
                            raise ValueError("EXDATE должен содержать местные дату и время")
                        if exception.time() != start.time():
                            raise ValueError("Время EXDATE не совпадает с началом серии")
                        result["excluded_dates"].append(exception.date().isoformat())
        if not result["title"].strip() or len(result["title"]) > 200 or len(result["description"]) > 5000:
            raise ValueError("Название или описание превышают допустимую длину")
        if result["repeat_unit"]:
            schema = ScheduleCreate(title=result["title"], description=result["description"],
                                    first_date=result["first_date"], ends_on=result["ends_on"],
                                    start_time=result["start_time"], end_time=result["end_time"],
                                    repeat_unit=result["repeat_unit"], repeat_interval=result["repeat_interval"])
            series = ScheduleEntry(id=0, **schema.model_dump())
            if any(not is_occurrence(series, date.fromisoformat(day)) for day in result["excluded_dates"]):
                raise ValueError("Дата исключения не входит в серию")
    except (ValueError, ValidationError) as error:
        result["issue"] = str(error)
    return result


def _parse(source: str) -> list[dict]:
    if len(source.encode("utf-8")) > _MAX_BYTES:
        raise HTTPException(status_code=413, detail="Файл ICS больше 2 МБ")
    lines = _lines(source)
    if "BEGIN:VCALENDAR" not in lines or "END:VCALENDAR" not in lines:
        raise HTTPException(status_code=422, detail="Это не календарь ICS")
    events: list[dict] = []
    current: list[str] | None = None
    depth = 0
    for line in lines:
        if line == "BEGIN:VEVENT":
            if current is not None:
                raise HTTPException(status_code=422, detail="Неверная вложенность VEVENT")
            current, depth = [], 0
        elif line == "END:VEVENT" and current is not None:
            events.append(_event(current))
            current = None
            if len(events) > _MAX_EVENTS:
                raise HTTPException(status_code=413, detail="Не более 500 событий за один импорт")
        elif current is not None:
            if line.startswith("BEGIN:"):
                depth += 1
            elif line.startswith("END:"):
                depth -= 1
            elif depth == 0:
                current.append(line)
    if current is not None:
        raise HTTPException(status_code=422, detail="Событие VEVENT не закрыто")
    if len({event["uid"] for event in events}) != len(events):
        raise HTTPException(status_code=422, detail="В файле повторяются UID событий")
    return events


def _existing(conn: sqlite3.Connection, event: dict) -> bool:
    uid = event["uid"]
    imported = conn.execute(
        "SELECT kind, target_id FROM calendar_imports WHERE source_uid = ?", (uid,)
    ).fetchone()
    if imported:
        table = "tasks" if imported[0] == "tasks" else "schedule_entries"
        if conn.execute(f"SELECT 1 FROM {table} WHERE id = ?", (imported[1],)).fetchone():
            return True
    match = re.fullmatch(r"(task|schedule)-(\d+)@worknotes\.local", uid)
    if match:
        table = "tasks" if match[1] == "task" else "schedule_entries"
        day_column = "start_date" if table == "tasks" else "first_date"
        row = conn.execute(
            f"SELECT title, {day_column}, start_time FROM {table} WHERE id = ?", (int(match[2]),)
        ).fetchone()
        if (row and row[0] == event["title"] and row[1] == event["first_date"]
                and (row[2] or None) == event["start_time"]):
            return True
    return False


def preview(source: str) -> list[dict]:
    events = _parse(source)
    with closing(sqlite3.connect(DB_PATH)) as conn:
        for event in events:
            event["duplicate"] = _existing(conn, event)
    return events


class ImportSelection(BaseModel):
    uid: str
    kind: Literal["tasks", "schedule"]


class ImportRequest(BaseModel):
    source: str = Field(max_length=_MAX_BYTES)
    items: list[ImportSelection] = Field(max_length=_MAX_EVENTS)


@router.post("/calendar/import/preview")
def preview_calendar(source: bytes = Body(media_type="text/calendar")) -> dict:
    if len(source) > _MAX_BYTES:
        raise HTTPException(status_code=413, detail="Файл ICS больше 2 МБ")
    try:
        content = source.decode("utf-8-sig")
    except UnicodeDecodeError:
        raise HTTPException(status_code=422, detail="Нужна кодировка UTF-8") from None
    return {"items": preview(content)}


@router.post("/calendar/import")
def import_calendar(request: ImportRequest) -> dict[str, int]:
    events = {event["uid"]: event for event in _parse(request.source)}
    selected = {item.uid: item.kind for item in request.items}
    if len(selected) != len(request.items) or selected.keys() - events.keys():
        raise HTTPException(status_code=422, detail="Некорректный выбор событий")
    imported = {"tasks": 0, "schedule": 0, "skipped": 0}
    with closing(sqlite3.connect(DB_PATH)) as conn:
        conn.execute("PRAGMA foreign_keys = ON")
        try:
            with conn:
                for uid, kind in selected.items():
                    event = events[uid]
                    if event["issue"]:
                        raise ValueError(f"{event['title']}: {event['issue']}")
                    if event["repeat_unit"] and kind == "tasks":
                        raise ValueError("Повторяющееся событие можно импортировать только в расписание")
                    if kind == "schedule" and (event["start_time"] is None or event["end_time"] is None
                                               or event["first_date"] != event["last_date"]):
                        raise ValueError("Событие на весь день можно импортировать только как задачу")
                    if event["tags"] and kind == "schedule":
                        raise ValueError("Категории можно сохранить только у задач")
                    if _existing(conn, event):
                        imported["skipped"] += 1
                        continue
                    if kind == "tasks":
                        task = TaskCreate(title=event["title"], description=event["description"],
                                          start_date=event["first_date"], deadline=event["last_date"],
                                          start_time=event["start_time"], end_time=event["end_time"],
                                          tags=event["tags"])
                        cur = conn.execute(
                            "INSERT INTO tasks (title, description, status, start_date, deadline, priority, start_time, end_time) "
                            "VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                            (task.title, task.description, task.status, task.start_date.isoformat(),
                             task.deadline.isoformat(), task.priority,
                             task.start_time.isoformat(timespec="minutes") if task.start_time else None,
                             task.end_time.isoformat(timespec="minutes") if task.end_time else None),
                        )
                        for position, name in enumerate(task.tags):
                            conn.execute("INSERT INTO task_tags (task_id, name, name_key, position) VALUES (?, ?, ?, ?)",
                                         (cur.lastrowid, name, name.casefold(), position))
                    else:
                        schedule = ScheduleCreate(
                            title=event["title"], description=event["description"],
                            first_date=event["first_date"], ends_on=event["ends_on"],
                            start_time=event["start_time"], end_time=event["end_time"],
                            repeat_every_weeks=0, repeat_unit=event["repeat_unit"] or "once",
                            repeat_interval=event["repeat_interval"],
                        )
                        cur = conn.execute(
                            "INSERT INTO schedule_entries (title, description, first_date, ends_on, start_time, end_time, "
                            "repeat_every_weeks, repeat_unit, repeat_interval) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                            (schedule.title, schedule.description, schedule.first_date.isoformat(),
                             schedule.ends_on.isoformat() if schedule.ends_on else None,
                             schedule.start_time.isoformat(timespec="minutes"),
                             schedule.end_time.isoformat(timespec="minutes"), 0,
                             schedule.repeat_unit, schedule.repeat_interval),
                        )
                        for day in event["excluded_dates"]:
                            conn.execute("INSERT INTO schedule_exceptions (entry_id, date) VALUES (?, ?)",
                                         (cur.lastrowid, day))
                    conn.execute("INSERT OR REPLACE INTO calendar_imports (source_uid, kind, target_id) VALUES (?, ?, ?)",
                                 (uid, kind, cur.lastrowid))
                    imported[kind] += 1
        except (ValueError, ValidationError, sqlite3.IntegrityError) as error:
            raise HTTPException(status_code=422, detail=str(error)) from None
    return imported
