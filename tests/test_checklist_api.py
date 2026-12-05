import sqlite3
import tempfile
import unittest
from contextlib import closing
from pathlib import Path
from unittest.mock import patch

from fastapi import HTTPException

from backend import database
from backend.tasks import checklist, repository, router


class ChecklistTests(unittest.TestCase):
    def test_checklist_migrates_and_survives_restart(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "old.db"
            with closing(sqlite3.connect(path)) as conn:
                conn.execute(
                    "CREATE TABLE tasks (id INTEGER PRIMARY KEY, title TEXT NOT NULL, "
                    "description TEXT NOT NULL, status TEXT NOT NULL)"
                )
                conn.execute(
                    "INSERT INTO tasks VALUES (1, 'Старая задача', '', 'todo')"
                )
                conn.commit()
            with patch.object(database, "DB_PATH", path), patch.object(repository, "DB_PATH", path):
                database.init_db()
                first = checklist.add_checklist_item(1, checklist.ChecklistCreate(text=" Шаг 1 "))
                second = checklist.add_checklist_item(1, checklist.ChecklistCreate(text="Шаг 2"))
                self.assertEqual((first.position, second.position, first.text), (0, 1, "Шаг 1"))
                updated = checklist.edit_checklist_item(
                    1, first.id, checklist.ChecklistUpdate(is_done=True)
                )
                self.assertTrue(updated.is_done)
                database.init_db()
                self.assertEqual([item.is_done for item in checklist.list_checklist(1)], [True, False])
                with self.assertRaises(HTTPException):
                    checklist.edit_checklist_item(1, second.id + 99,
                        checklist.ChecklistUpdate(is_done=True))
                checklist.remove_checklist_item(1, second.id)
                router.delete_task(1)
                with self.assertRaises(HTTPException):
                    checklist.list_checklist(1)
                router.delete_permanently(1)
                with closing(sqlite3.connect(path)) as conn:
                    self.assertEqual(conn.execute("SELECT count(*) FROM task_checklist").fetchone()[0], 0)


if __name__ == "__main__":
    unittest.main()
