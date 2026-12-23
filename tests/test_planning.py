import tempfile
import unittest
from datetime import date
from pathlib import Path
from unittest.mock import patch

from fastapi import HTTPException
from pydantic import ValidationError

from backend import database
from backend.calendar_export import build_calendar
from backend.schedule import repository as schedule_repo, router as schedule
from backend.schedule.schemas import OccurrenceEdit, ScheduleCreate, ScheduleUpdate
from backend.tasks import repository, router as tasks, templates
from backend.tasks.schemas import TaskCreate, TaskSeriesCreate, TaskUpdate


class PlanningTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        for module in (database, repository, schedule_repo):
            self.enterContext(patch.object(module, "DB_PATH", Path(directory.name) / "test.db"))
        database.init_db()

    def test_calendar_series_keeps_duration_and_skips_missing_days(self):
        items = tasks.create_series(TaskSeriesCreate(
            title="Month end", start_date="2028-01-31", deadline="2028-02-02",
            repeat_unit="month", count=3, status="in_progress", tags=["study"],
            start_time="10:00", end_time="11:00",
        ))
        self.assertEqual([t.start_date.month for t in items], [1, 3, 5])
        self.assertEqual([t.deadline.day for t in items], [2, 2, 2])
        self.assertEqual([t.status for t in items], ["in_progress", "todo", "todo"])
        self.assertEqual(len({t.series_id for t in items}), 1)
        tasks.update_task(items[1].id, TaskUpdate(status="done"))
        tasks.delete_task(items[0].id)
        self.assertEqual([t.status for t in tasks.get_tasks()], ["done", "todo"])
        last = tasks.get_calendar(2028, 6).days[0].tasks[0]
        self.assertEqual((last.tags, last.start_time.hour, last.series_id),
                         (["study"], 10, items[0].series_id))

    def test_series_limits_and_leap_years(self):
        options = dict(title="Review", start_date="2028-02-29", repeat_unit="year")
        items = tasks.create_series(TaskSeriesCreate(**options, ends_on="2032-02-29"))
        self.assertEqual([t.deadline.year for t in items], [2028, 2032])
        with self.assertRaises(ValidationError):
            TaskSeriesCreate(**options, count=3, ends_on="2032-02-29")
        with self.assertRaises(HTTPException):
            tasks.create_series(TaskSeriesCreate(title="Too many", repeat_unit="day",
                               start_date="2028-01-01", ends_on="2029-01-01"))
        self.assertEqual(len(tasks.get_tasks()), 2)

    def test_completion_and_reopening(self):
        task = tasks.create_task(TaskCreate(title="Finish", status="done"))
        self.assertIsNotNone(task.completed_at)
        updated = tasks.update_task(task.id, TaskUpdate(status="done", title="Edited"))
        self.assertEqual(updated.completed_at, task.completed_at)
        self.assertIsNone(tasks.update_task(task.id, TaskUpdate(status="todo")).completed_at)
        tasks.update_task(task.id, TaskUpdate(status="done"))
        database.init_db()
        self.assertIsNotNone(tasks.get_tasks()[0].completed_at)

    def test_move_one_occurrence_across_months_and_restore(self):
        item = schedule.create_schedule(ScheduleCreate(title="Class", first_date="2028-01-24",
            start_time="09:00", end_time="10:00", repeat_unit="week"))
        day = date(2028, 1, 31)
        edit = OccurrenceEdit(title="Lab", date="2028-02-01", start_time="12:00", end_time="13:00")
        schedule.replace_occurrence(item.id, day, edit)
        schedule.update_schedule(item.id, ScheduleUpdate(first_date=item.first_date,
            repeat_unit="week", repeat_interval=1, title="Updated"))
        self.assertEqual(schedule.get_occurrences(day, day), [])
        slots = tasks.get_calendar(2028, 2, include_schedule=True).days
        self.assertEqual(slots[0].schedule[0].original_date, day)
        self.assertEqual([s.schedule[0].title for s in slots[:2]], ["Lab", "Updated"])
        exported = build_calendar("schedule").decode()
        self.assertIn("EXDATE:20280131T090000", exported)
        self.assertIn("DTSTART:20280201T120000", exported)
        schedule.skip_occurrence(item.id, day)
        self.assertEqual(schedule.get_occurrences(edit.date, edit.date), [])
        schedule.restore_occurrence(item.id, day)
        self.assertEqual(schedule.get_occurrences(edit.date, edit.date)[0].title, "Lab")
        schedule.reset_occurrence(item.id, day)
        self.assertEqual(schedule.get_occurrences(day, day)[0].title, "Updated")
        with self.assertRaises(HTTPException):
            schedule.replace_occurrence(item.id, edit.date, edit)

    def test_template_persistence_and_validation(self):
        draft = templates.TemplateDraft(name=" Trip ", titles=[" Book ", "Pack"])
        item = templates.create_template(draft)
        database.init_db()
        self.assertEqual(templates.list_templates()[0].titles, ["Book", "Pack"])
        templates.update_template(item.id, templates.TemplateDraft(name="New", titles=["Go"]))
        self.assertEqual(templates.list_templates()[0].titles, ["Go"])
        templates.delete_template(item.id)
        self.assertEqual(templates.list_templates(), [])
        with self.assertRaises(ValidationError):
            templates.TemplateDraft(name="Empty", titles=[" "])
