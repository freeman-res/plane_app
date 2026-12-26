import sqlite3
import tempfile
import unittest
from contextlib import closing
from datetime import date, datetime, time
from pathlib import Path
from unittest.mock import patch

from fastapi import HTTPException
from pydantic import ValidationError

from backend import database
from backend.projects import repository as projects
from backend.projects.schemas import ProjectCreate
from backend.projects import router as project_routes
from backend.schedule import repository as schedule
from backend.schedule.schemas import ScheduleCreate
from backend.schedule import router as schedule_routes
from backend.tasks import repository as tasks
from backend.tasks import router as task_routes
from backend.tasks.schemas import TaskCreate, TaskUpdate


class TaskTimelineTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.path = Path(self.temp.name) / "tasks.db"
        self.patches = [patch.object(module, "DB_PATH", self.path) for module in
                        (database, projects, schedule, tasks)]
        for item in self.patches:
            item.start()
        database.init_db()

    def tearDown(self):
        for item in reversed(self.patches):
            item.stop()
        self.temp.cleanup()

    def test_tasks_and_schedule_across_months_with_project_filter(self):
        group = project_routes.create_project(ProjectCreate(name="A"))
        other = project_routes.create_project(ProjectCreate(name="B"))
        task = task_routes.create_task(TaskCreate(
            title="Report", project_id=group.id, start_date=date(2027, 1, 28),
            deadline=date(2027, 2, 1), start_time=time(10), end_time=time(12, 30),
        ))
        all_day = task_routes.create_task(TaskCreate(
            title="Deadline only", project_id=group.id,
            start_date=date(2027, 1, 28), deadline=date(2027, 1, 31),
        ))
        task_routes.create_task(TaskCreate(
            title="Other", project_id=other.id,
            start_date=date(2027, 1, 28), deadline=date(2027, 2, 1),
        ))
        schedule_routes.create_schedule(ScheduleCreate(
            title="Class", project_id=group.id, first_date=date(2027, 1, 30),
            start_time=time(9), end_time=time(10), repeat_every_weeks=0,
        ))
        result = task_routes.get_timeline(date(2027, 1, 30), date(2027, 2, 2),
                                           group.id, include_schedule=True)
        self.assertEqual([day.date.isoformat() for day in result.days],
                         ["2027-01-30", "2027-01-31", "2027-02-01", "2027-02-02"])
        self.assertEqual([item.id for item in result.days[1].tasks], [all_day.id])
        self.assertEqual([item.id for item in result.days[2].tasks], [task.id])
        self.assertEqual(result.days[2].tasks[0].end_time, time(12, 30))
        self.assertEqual([item.title for item in result.days[0].schedule], ["Class"])
        self.assertEqual(task_routes.get_timeline(date(2027, 1, 30), date(2027, 2, 2),
                                                  group.id).days[0].schedule, [])
        database.init_db()
        self.assertEqual(tasks.get_task(task.id).start_time, time(10))

    def test_deadline_time_without_start_sort_filter_and_calendar(self):
        from backend.calendar_export import build_calendar
        from backend.calendar_import import _parse

        day = date.today()
        full = task_routes.create_task(TaskCreate(title="Full day", deadline=day))
        late = task_routes.create_task(TaskCreate(title="16:00", deadline=day, start_time=None, end_time="16:00"))
        noon = task_routes.create_task(TaskCreate(title="Noon", deadline=day, start_time=None, end_time="12:00"))
        database.init_db()
        self.assertEqual(tasks.get_task(noon.id).end_time, time(12))
        self.assertEqual([t.id for t in tasks.list_tasks(sort_by="deadline")],
                         [noon.id, late.id, full.id])

        class Clock(datetime):
            @classmethod
            def now(cls, tz=None):
                return datetime.combine(day, time(12, 0))

        with patch("backend.tasks.schemas.datetime", Clock), patch.object(tasks, "datetime", Clock):
            self.assertTrue(tasks.get_task(noon.id).is_overdue)
            self.assertFalse(tasks.get_task(late.id).is_overdue)
            self.assertEqual([t.id for t in tasks.list_tasks(overdue=True)], [noon.id])
            self.assertEqual({t.id for t in tasks.list_tasks(overdue=False)}, {late.id, full.id})
        events = _parse(build_calendar("tasks").decode("utf-8-sig"))
        deadline = next(event for event in events if event["title"] == "16:00")
        self.assertIsNone(deadline["issue"])
        self.assertIsNone(deadline["start_time"])
        self.assertEqual(deadline["end_time"], "16:00")
        self.assertEqual(deadline["last_date"], day.isoformat())
        for fields in (dict(end_time="12:00"), dict(deadline=day, end_time="12:00:30")):
            with self.assertRaises(ValidationError):
                TaskCreate(title="Bad", **fields)

    def test_partial_update_and_invalid_ranges(self):
        task = task_routes.create_task(TaskCreate(title="Untimed"))
        self.assertIsNotNone(task.start_time)
        self.assertEqual(task.start_time.second, 0)
        self.assertEqual(tasks.get_task(task.id).start_time, task.start_time)
        task_routes.update_task(task.id, TaskUpdate(start_time=time(9)))
        self.assertEqual(tasks.get_task(task.id).start_time, time(9))
        with self.assertRaises(HTTPException):
            task_routes.update_task(task.id, TaskUpdate(end_time=time(10)))
        task_routes.update_task(task.id, TaskUpdate(
            start_date=date(2027, 2, 1), deadline=date(2027, 2, 1), start_time=time(9), end_time=time(10)))
        changed = task_routes.update_task(task.id, TaskUpdate(end_time=time(11)))
        self.assertEqual(changed.end_time, time(11))
        for update in (TaskUpdate(end_time=time(8)), TaskUpdate(deadline=None),
                       TaskUpdate(end_time="10:00:10")):
            with self.assertRaises(HTTPException) as raised:
                task_routes.update_task(task.id, update)
            self.assertEqual(raised.exception.status_code, 422)
        changed = task_routes.update_task(task.id, TaskUpdate(start_time=None))
        self.assertIsNone(changed.start_time)
        self.assertEqual(changed.end_time, time(11))
        changed = task_routes.update_task(task.id, TaskUpdate(
            deadline=None, start_time=None, end_time=None))
        self.assertIsNone(changed.deadline)
        self.assertIsNone(changed.start_time)

    def test_evening_to_next_morning(self):
        task = task_routes.create_task(TaskCreate(
            title="Night", start_date="2027-01-31", start_time="19:45",
            deadline="2027-02-01", end_time="08:15"))
        from backend.graph.service import duration
        from backend.calendar_export import build_calendar
        from backend.calendar_import import _parse
        self.assertEqual(duration(dict(start_date="2027-01-31", deadline="2027-02-01",
                                       start_time="19:45", end_time="08:15")), 750)
        event = _parse(build_calendar("tasks").decode("utf-8-sig"))[0]
        self.assertIsNone(event["issue"])
        self.assertEqual((event["first_date"], event["start_time"]), ("2027-01-31", "19:45"))
        self.assertEqual((event["last_date"], event["end_time"]), ("2027-02-01", "08:15"))
        self.assertEqual(tasks.get_task(task.id).start_time, time(19, 45))
        self.assertEqual(tasks.get_task(task.id).end_time, time(8, 15))
        with self.assertRaises(HTTPException):
            task_routes.update_task(task.id, TaskUpdate(deadline="2027-01-31"))
        self.assertIsNone(task_routes.update_task(task.id, TaskUpdate(end_time=None)).end_time)

    def test_create_validation_and_migration(self):
        for fields in (
            dict(start_time="10:00", end_time="11:00"),
            dict(start_date="2027-02-01", deadline="2027-02-01", start_time="11:00", end_time="10:00"),
            dict(start_time="10:00:59"),
            dict(deadline="2027-02-01", start_time="10:00:30", end_time="11:00"),
        ):
            with self.assertRaises(ValidationError):
                TaskCreate(title="Bad", **fields)
        with self.assertRaises(HTTPException):
            task_routes.get_timeline(date(2027, 2, 2), date(2027, 2, 1))
        with self.assertRaises(HTTPException):
            task_routes.get_timeline(date(2027, 1, 1), date(2027, 3, 1))
        with closing(sqlite3.connect(self.path)) as conn:
            conn.execute("INSERT INTO tasks (title, description, status, start_date) "
                         "VALUES ('Old', '', 'todo', '2027-01-01')")
            conn.commit()
        database.init_db()
        self.assertIsNone(tasks.list_tasks()[0].start_time)


if __name__ == "__main__":
    unittest.main()
