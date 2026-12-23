import sqlite3
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from datetime import date, timedelta
from contextlib import closing

from backend import database
from backend.graph import service
from backend.graph.storage import GraphConflict
from backend.tasks import repository as tasks
from backend.tasks.schemas import TaskCreate
from backend.notes import repository as notes
from backend.notes.schemas import NoteCreate
from backend.projects import repository as projects
from backend.projects.schemas import ProjectCreate


class GraphTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.db = Path(folder.name) / "graph.db"
        for module in (database, tasks, notes, projects):
            self.enterContext(patch.object(module, "DB_PATH", self.db))
        database.init_db()

    def task(self, name, **options):
        return tasks.create_task(TaskCreate(title=name, **options)).id

    def test_parent_cycle_trash_and_permanent_delete(self):
        a = self.task("A")
        b = self.task("B", parent_id=a)
        c = self.task("C", parent_id=b)
        with self.assertRaises(GraphConflict):
            tasks.update_task(a, {"parent_id": c})
        tasks.delete_task(b)
        parents = {t["id"]: t["parent_id"] for t in service.graph()["tasks"]}
        self.assertEqual(parents, {a: None, c: None})
        with self.assertRaises(GraphConflict):
            self.task("D", parent_id=b)
        tasks.restore_task(b)
        self.assertEqual(tasks.get_task(c).parent_id, b)
        tasks.delete_task(b)
        tasks.delete_permanently(b)
        self.assertIsNone(tasks.get_task(c).parent_id)
        self.assertEqual(len(service.graph()["tasks"]), 2)

    def test_very_deep_tree(self):
        with closing(sqlite3.connect(self.db)) as conn, conn:
            conn.executemany("INSERT INTO tasks(id,parent_id,title,description,start_date) "
                             "VALUES(?,?,?,'','2026-01-01')",
                             [(i, i-1 if i>1 else None, str(i)) for i in range(1, 1502)])
        with self.assertRaises(GraphConflict):
            tasks.update_task(1, {"parent_id": 1501})
        self.assertEqual(len(service.graph()["tasks"]), 1501)

    def test_dependencies_blocking_and_longest_path(self):
        project = projects.create_project(ProjectCreate(name="Release"))
        a = self.task("A", start_date="2026-01-01", deadline="2026-01-02")
        b = self.task("B")
        c = self.task("C", project_id=project.id)
        d = self.task("D")
        service.add_link(a, b, "blocks")
        service.add_link(b, c, "depends")
        service.add_link(d, c, "depends")
        edge = service.add_link(a, c, "related")
        with self.assertRaises(GraphConflict):
            service.add_link(c, a, "related")
        self.assertTrue(service.remove_link(edge))
        for status in ("in_progress", "done"):
            with self.assertRaises(GraphConflict):
                tasks.update_task(b, {"status": status})
        self.assertEqual(service.graph(project_id=project.id)["critical_path"], [a, b, c])
        self.assertEqual(service.graph()["critical_minutes"], 4*1440)
        tasks.delete_task(b)
        with self.assertRaises(GraphConflict):
            service.add_link(c, a, "depends")
        tasks.restore_task(b)
        tasks.update_task(a, {"status": "done"})
        self.assertEqual(tasks.update_task(b, {"status": "in_progress"}).status, "in_progress")
        self.assertNotIn(a, service.graph()["critical_path"])

    def test_daily_history_including_notes_and_edges(self):
        a = self.task("Review")
        b = self.task("Publish")
        link = service.add_link(a, b, "depends")
        note = notes.create_note(NoteCreate(title="Draft"))
        notes.link_task(note.id, a)
        yesterday = date.today() - timedelta(days=1)
        with closing(sqlite3.connect(self.db)) as conn, conn:
            conn.execute("UPDATE graph_start SET day=?", (yesterday.isoformat(),))
            conn.execute("UPDATE graph_history SET day=?", (yesterday.isoformat(),))
        tasks.update_task(a, {"title": "Changed"})
        service.remove_link(link)
        notes.unlink_task(note.id, a)
        database.init_db()
        old = service.graph(yesterday)
        self.assertEqual(old["links"][0]["id"], link)
        self.assertEqual(old["note_tasks"][0]["task_id"], a)
        self.assertIn("Review", [t["title"] for t in old["tasks"]])
        self.assertFalse(service.graph()["note_tasks"])
        self.assertFalse(service.graph()["links"])
        with self.assertRaises(GraphConflict):
            service.graph(yesterday - timedelta(days=1))
