import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from fastapi import HTTPException
from pydantic import ValidationError

from backend import database
from backend.projects import repository as projects
from backend.projects import router as project_routes
from backend.projects.schemas import ProjectCreate
from backend.tasks import repository as tasks
from backend.tasks import router as task_routes
from backend.tasks.schemas import TaskBatchCreate, TaskCreate


class TaskTemplatesTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        db = Path(self.temp.name) / "tasks.db"
        self.patches = [
            patch.object(database, "DB_PATH", db),
            patch.object(projects, "DB_PATH", db),
            patch.object(tasks, "DB_PATH", db),
        ]
        for item in self.patches:
            item.start()
        database.init_db()

    def tearDown(self):
        for item in reversed(self.patches):
            item.stop()
        self.temp.cleanup()

    def test_create_pack_in_project_and_keep_titles(self):
        project = project_routes.create_project(ProjectCreate(name="Trip"))
        batch = TaskBatchCreate(tasks=[
            TaskCreate(title="Паспорт", project_id=project.id),
            TaskCreate(title="Билеты", project_id=project.id),
        ])
        created = task_routes.create_tasks_batch(batch)
        self.assertEqual([item.title for item in created], ["Паспорт", "Билеты"])
        self.assertEqual([item.project_id for item in created], [project.id] * 2)
        self.assertEqual([item.title for item in task_routes.get_tasks(project_id=project.id)],
                         ["Паспорт", "Билеты"])

    def test_invalid_project_rejects_all_and_transaction_rolls_back(self):
        batch = TaskBatchCreate(tasks=[TaskCreate(title="One"), TaskCreate(title="Two", project_id=999)])
        with self.assertRaises(HTTPException) as raised:
            task_routes.create_tasks_batch(batch)
        self.assertEqual(raised.exception.status_code, 404)
        self.assertEqual(tasks.list_tasks(), [])

        valid = TaskBatchCreate(tasks=[TaskCreate(title="One"), TaskCreate(title="Two")])
        original = tasks._save_tags
        calls = 0

        def fail_on_second(conn, task_id, tags):
            nonlocal calls
            calls += 1
            if calls == 2:
                raise RuntimeError("write interrupted")
            return original(conn, task_id, tags)

        with patch.object(tasks, "_save_tags", side_effect=fail_on_second):
            with self.assertRaises(RuntimeError):
                task_routes.create_tasks_batch(valid)
        self.assertEqual(tasks.list_tasks(), [])

    def test_batch_rejects_empty_and_oversized(self):
        with self.assertRaises(ValidationError):
            TaskBatchCreate(tasks=[])
        with self.assertRaises(ValidationError):
            TaskBatchCreate(tasks=[TaskCreate(title="X")] * 51)


if __name__ == "__main__":
    unittest.main()
