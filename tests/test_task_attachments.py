import sqlite3
import tempfile
import unittest
from contextlib import closing
from pathlib import Path
from unittest.mock import patch

from fastapi.testclient import TestClient

from backend import database
from backend.main import app
from backend.projects import repository as projects
from backend.tasks import attachments, repository


class TaskAttachmentTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / "tasks.db"
        for module in (database, repository, projects):
            self.enterContext(patch.object(module, "DB_PATH", self.path))
        database.init_db()
        self.client = self.enterContext(TestClient(app))
        project = self.client.post("/projects", json={"name": "Курс"}).json()
        self.task = self.client.post(
            "/tasks", json={"title": "Сдать", "project_id": project["id"]}
        ).json()["id"]
        self.path_task = f"/tasks/{self.task}"
        self.url = self.path_task + "/attachments"

    def upload(self, name="Глава 1.PDF", data=b"test"):
        return self.client.post(self.url, params={"filename": name}, content=data)

    def test_move_restore_and_permanent_delete(self):
        res = self.upload()
        self.assertEqual(res.status_code, 201, res.text)
        file_url = self.url + "/" + str(res.json()["id"])
        database.init_db()
        self.assertEqual(self.client.get(self.url).json(), [res.json()])
        second = self.client.post("/projects", json={"name": "Архив"}).json()
        self.client.patch(self.path_task, json={"project_id": second["id"]}).raise_for_status()
        tasks = self.client.get("/tasks", params={"project_id": second["id"]}).json()
        self.assertEqual(tasks[0]["attachment_count"], 1)
        self.client.delete(self.path_task).raise_for_status()
        self.assertEqual(self.client.get(file_url).status_code, 404)
        self.assertEqual(self.upload().status_code, 404)
        self.client.post(self.path_task + "/restore").raise_for_status()
        download = self.client.get(file_url)
        self.assertEqual(download.content, b"test")
        self.assertIn("filename*=UTF-8", download.headers["Content-Disposition"])
        self.client.delete(self.path_task).raise_for_status()
        self.client.delete(self.path_task + "/permanent").raise_for_status()
        with closing(sqlite3.connect(self.path)) as conn:
            self.assertEqual(conn.execute("SELECT COUNT(*) FROM task_attachments").fetchone()[0], 0)

    def test_formats_and_task_isolation(self):
        other = self.client.post("/tasks", json={"title": "Другая"}).json()["id"]
        for ext in "doc docx txt png ppt pptx pdf xls xlsx md".split():
            result = self.upload("материал." + ext)
            self.assertEqual(result.status_code, 201)
            fid = result.json()["id"]
            wrong = f"/tasks/{other}/attachments/{fid}"
            self.assertEqual(self.client.get(wrong).status_code, 404)
            self.assertEqual(self.client.delete(wrong).status_code, 404)
            self.assertEqual(self.client.delete(f"{self.url}/{fid}").status_code, 204)
        self.assertEqual(self.client.get(self.url).json(), [])

    def test_invalid_uploads(self):
        for name in ("../a.pdf", "dir\\a.xls", "run.exe", "CON.txt", "a.pdf.exe"):
            self.assertEqual(self.upload(name).status_code, 422)
        self.assertEqual(self.upload(data=b"").status_code, 422)
        with patch.object(attachments, "MAX_BYTES", 3):
            self.assertEqual(self.upload().status_code, 413)
        self.assertEqual(self.client.get(self.url).json(), [])
