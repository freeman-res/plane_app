import sqlite3
import tempfile
import unittest
from contextlib import closing
from datetime import date
from pathlib import Path
from unittest.mock import patch

from fastapi import HTTPException

from backend import calendar_export, calendar_import, database
from backend.schedule import repository as schedule_repository, service as schedule_service
from backend.schedule.schemas import ScheduleCreate
from backend.tasks import repository as task_repository
from backend.tasks.schemas import TaskCreate
from datetime import time


SOURCE = "\r\n".join([
    "BEGIN:VCALENDAR", "VERSION:2.0",
    "BEGIN:VEVENT", "UID:lecture@external", "SUMMARY:Матан\\, семинар",
    "DESCRIPTION:Аудитория\\n101", "DTSTART:20261102T100000", "DTEND:20261102T110000",
    "RRULE:FREQ=DAILY;INTERVAL=21;UNTIL=20270101T100000",
    "EXDATE:20261123T100000", "END:VEVENT",
    "BEGIN:VEVENT", "UID:task@external", "SUMMARY:Диплом",
    "DTSTART;VALUE=DATE:20261104", "DTEND;VALUE=DATE:20261107", "END:VEVENT",
    "END:VCALENDAR", "",
])


class CalendarImportTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        path = Path(self.temp.name) / "tasks.db"
        self.patches = [patch.object(module, "DB_PATH", path) for module in (
            database, calendar_import, task_repository, schedule_repository,
        )]
        for item in self.patches:
            item.start()
        database.init_db()

    def tearDown(self):
        for item in reversed(self.patches):
            item.stop()
        self.temp.cleanup()

    def test_preview_choose_import_skip_duplicates_and_keep_exceptions(self):
        preview = calendar_import.preview_calendar(SOURCE.encode("utf-8"))['items']
        self.assertEqual(len(preview), 2)
        self.assertEqual(preview[0]['title'], 'Матан, семинар')
        self.assertEqual(preview[0]['description'], 'Аудитория\n101')
        self.assertIsNone(preview[0]['issue'])
        self.assertEqual(preview[0]['repeat_interval'], 21)
        self.assertFalse(preview[1]['duplicate'])
        selection = calendar_import.ImportRequest(source=SOURCE, items=[
            calendar_import.ImportSelection(uid='lecture@external', kind='schedule'),
            calendar_import.ImportSelection(uid='task@external', kind='tasks'),
        ])
        self.assertEqual(calendar_import.import_calendar(selection),
                         {'tasks': 1, 'schedule': 1, 'skipped': 0})
        self.assertEqual(calendar_import.import_calendar(selection),
                         {'tasks': 0, 'schedule': 0, 'skipped': 2})
        self.assertTrue(all(item['duplicate'] for item in calendar_import.preview(SOURCE)))
        self.assertEqual([item.date for item in schedule_service.occurrences(
            date(2026, 11, 1), date(2026, 12, 31))],
            [date(2026, 11, 2), date(2026, 12, 14)])
        self.assertEqual(task_repository.list_tasks()[0].deadline, date(2026, 11, 6))
        with closing(sqlite3.connect(database.DB_PATH)) as conn:
            self.assertEqual(conn.execute("SELECT COUNT(*) FROM calendar_imports").fetchone()[0], 2)

    def test_unsupported_rules_and_invalid_selection_do_not_write_anything(self):
        unsupported = SOURCE.replace("RRULE:FREQ=DAILY;INTERVAL=21", "RRULE:FREQ=WEEKLY;BYDAY=MO,WE")
        self.assertIsNotNone(calendar_import.preview(unsupported)[0]['issue'])
        filtered_daily = SOURCE.replace("RRULE:FREQ=DAILY;INTERVAL=21",
                                        "RRULE:FREQ=DAILY;INTERVAL=21;BYDAY=MO")
        self.assertIsNotNone(calendar_import.preview(filtered_daily)[0]['issue'])
        with self.assertRaises(HTTPException) as error:
            calendar_import.import_calendar(calendar_import.ImportRequest(
                source=unsupported, items=[
                    calendar_import.ImportSelection(uid='task@external', kind='tasks'),
                    calendar_import.ImportSelection(uid='lecture@external', kind='schedule'),
                ]))
        self.assertEqual(error.exception.status_code, 422)

        self.assertEqual(task_repository.list_tasks(), [])
        self.assertEqual(schedule_repository.list_entries(), [])
        self.assertIn('TZID', calendar_import.preview(SOURCE.replace(
            'DTSTART:20261102T100000',
            'DTSTART;TZID=Europe/Moscow:20261102T100000'))[0]['issue'])
        with self.assertRaises(HTTPException):
            calendar_import.import_calendar(calendar_import.ImportRequest(
                source=SOURCE, items=[calendar_import.ImportSelection(
                    uid='lecture@external', kind='tasks')]))
        with self.assertRaises(HTTPException) as error:
            calendar_import.preview_calendar(b'not a calendar')
        self.assertEqual(error.exception.status_code, 422)

    def test_exported_file_can_be_read_back_into_an_empty_calendar(self):
        task_repository.create_task(TaskCreate(
            title='Важная задача', start_date=date(2026, 11, 2),
            deadline=date(2026, 11, 4), tags=['учёба', 'экзамен, осень'],
        ))
        entry = schedule_repository.create_entry(ScheduleCreate(
            title='Матан', first_date=date(2026, 11, 2),
            start_time=time(10), end_time=time(11),
            repeat_unit='day', repeat_interval=21,
        ))
        schedule_repository.set_exception(entry.id, date(2026, 11, 23), True)
        content = calendar_export.build_calendar().decode('utf-8')
        with closing(sqlite3.connect(database.DB_PATH)) as conn:
            conn.execute('DELETE FROM schedule_exceptions')
            conn.execute('DELETE FROM schedule_entries')
            conn.execute('DELETE FROM tasks')
            conn.commit()
        events = calendar_import.preview(content)
        self.assertEqual(len(events), 2)
        self.assertTrue(all(item['issue'] is None and not item['duplicate'] for item in events))
        result = calendar_import.import_calendar(calendar_import.ImportRequest(
            source=content, items=[calendar_import.ImportSelection(
                uid=item['uid'], kind='tasks' if item['uid'].startswith('task-') else 'schedule',
            ) for item in events],
        ))
        self.assertEqual(result['tasks'], 1)
        self.assertEqual(result['schedule'], 1)
        self.assertEqual(schedule_repository.list_entries()[0].excluded_dates,
                         [date(2026, 11, 23)])
        self.assertEqual(task_repository.list_tasks()[0].deadline, date(2026, 11, 4))
        self.assertEqual(task_repository.list_tasks()[0].tags,
                         ['учёба', 'экзамен, осень'])


if __name__ == '__main__':
    unittest.main()
