from datetime import date

from backend.projects.repository import project_exists
from backend.schedule import repository
from backend.schedule.schemas import (
    OccurrenceEdit, ScheduleCreate, ScheduleEntry, ScheduleOccurrence, ScheduleUpdate, check_interval,
)


class ProjectNotFound(Exception):
    pass


class InvalidInterval(Exception):
    pass


class InvalidOccurrence(Exception):
    pass


def list_entries(project_id: int | None = None) -> list[ScheduleEntry]:
    return repository.list_entries(project_id)


def get_entry(entry_id: int) -> ScheduleEntry | None:
    return repository.get_entry(entry_id)


def create_entry(payload: ScheduleCreate) -> ScheduleEntry:
    if payload.project_id is not None and not project_exists(payload.project_id):
        raise ProjectNotFound
    return repository.create_entry(payload)


def update_entry(entry_id: int, payload: ScheduleUpdate) -> ScheduleEntry | None:
    current = repository.get_entry(entry_id)
    if current is None:
        return None
    changes = payload.model_dump(exclude_unset=True)
    if "repeat_every_weeks" in changes and "repeat_unit" not in changes:
        # Older clients update the legacy weekly setting without a unit.
        changes["repeat_unit"] = None
        changes["repeat_interval"] = 1
    elif "repeat_interval" in changes and "repeat_unit" not in changes and current.repeat_unit is None:
        changes["repeat_unit"] = "once" if current.repeat_every_weeks == 0 else "week"
    if changes.get("project_id") is not None and not project_exists(changes["project_id"]):
        raise ProjectNotFound
    merged = current.model_dump(exclude={"id", "excluded_dates"}) | changes
    try:
        check_interval(merged["first_date"], merged["ends_on"],
                       merged["start_time"], merged["end_time"])
        if merged["repeat_unit"] == "once" and merged["repeat_interval"] != 1:
            raise ValueError("A one-time event has no repeat interval")
    except ValueError:
        raise InvalidInterval from None
    updated = current.model_copy(update=changes)
    reset = (updated.first_date != current.first_date or updated.ends_on != current.ends_on
             or repeat_rule(updated) != repeat_rule(current))
    return repository.update_entry(entry_id, changes, reset)


def delete_entry(entry_id: int) -> bool:
    return repository.delete_entry(entry_id)


def is_occurrence(entry: ScheduleEntry, day: date) -> bool:
    if day < entry.first_date or (entry.ends_on is not None and day > entry.ends_on):
        return False
    unit, interval = repeat_rule(entry)
    if unit == "once":
        return day == entry.first_date
    if unit in ("day", "week"):
        return (day - entry.first_date).days % (interval * (7 if unit == "week" else 1)) == 0
    months = (day.year - entry.first_date.year) * 12 + day.month - entry.first_date.month
    step = interval * (12 if unit == "year" else 1)
    return months % step == 0 and day.day == entry.first_date.day


def repeat_rule(entry: ScheduleEntry) -> tuple[str, int]:
    if entry.repeat_unit is not None:
        return entry.repeat_unit, entry.repeat_interval
    return ("once", 1) if entry.repeat_every_weeks == 0 else ("week", entry.repeat_every_weeks)


def dates_in_range(entry: ScheduleEntry, start: date, end: date) -> list[date]:
    if entry.first_date > end or (entry.ends_on is not None and entry.ends_on < start):
        return []
    last = min(end, entry.ends_on) if entry.ends_on else end
    unit, interval = repeat_rule(entry)
    return list(repeat_dates(entry.first_date, unit, interval, start, last))


def repeat_dates(first: date, unit: str, interval: int, start: date, last: date):
    """Yield matching dates without scanning every day or drifting after short months."""
    if unit == "once":
        if start <= first <= last:
            yield first
        return
    if unit in ("day", "week"):
        step = interval * (7 if unit == "week" else 1)
        offset = max(0, (start - first).days)
        index = (offset + step - 1) // step
        first_ordinal = first.toordinal() + index * step
        for day in range(first_ordinal, last.toordinal() + 1, step):
            yield date.fromordinal(day)
        return
    step = interval * (12 if unit == "year" else 1)
    base = first.year * 12 + first.month - 1
    start_month = start.year * 12 + start.month - 1
    index = max(0, (start_month - base) // step)
    while base + index * step <= last.year * 12 + last.month - 1:
        month_index = base + index * step
        year, month = divmod(month_index, 12)
        try:
            day = date(year, month + 1, first.day)
        except ValueError:  # The 31st and February 29 are skipped if absent.
            pass
        else:
            if start <= day <= last:
                yield day
        index += 1


def exclude_occurrence(entry_id: int, day: date, excluded: bool) -> ScheduleEntry | None:
    entry = repository.get_entry(entry_id)
    if entry is None:
        return None
    if not is_occurrence(entry, day):
        raise InvalidOccurrence
    return repository.set_exception(entry_id, day, excluded)


def occurrences(start: date, end: date, project_id: int | None = None) -> list[ScheduleOccurrence]:
    result: list[ScheduleOccurrence] = []
    for entry in repository.list_entries(project_id):
        days = dates_in_range(entry, start, end)
        skipped = set(entry.excluded_dates)
        for edit in entry.overrides:
            if edit.original_date not in skipped and start <= edit.date <= end:
                result.append(ScheduleOccurrence(
                    schedule_id=entry.id, project_id=entry.project_id, **edit.model_dump(),
                ))
            skipped.add(edit.original_date)
        result.extend(ScheduleOccurrence(
            schedule_id=entry.id, title=entry.title, description=entry.description,
            project_id=entry.project_id, date=day,
            start_time=entry.start_time, end_time=entry.end_time,
        ) for day in days if day not in skipped and
            (entry.ends_on is None or day <= entry.ends_on))
    return sorted(result, key=lambda item: (item.date, item.start_time, item.schedule_id))


def edit_occurrence(entry_id: int, day: date, edit: OccurrenceEdit | None) -> bool:
    entry = repository.get_entry(entry_id)
    if entry is None:
        return False
    if not is_occurrence(entry, day) or day in entry.excluded_dates:
        raise InvalidOccurrence
    repository.save_override(entry_id, day, edit)
    return True
