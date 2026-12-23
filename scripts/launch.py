"""Запуск Windows-клиента с локальным API из start.cmd."""

import errno
import json
import shutil
import socket
import subprocess
import sys
import threading
import time
from contextlib import contextmanager
from http.client import HTTPConnection, HTTPException
from pathlib import Path

import uvicorn

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "app"
HOST = "127.0.0.1"
PORT = 8000


def request_json(path):
    connection = HTTPConnection(HOST, PORT, timeout=2)
    try:
        connection.request("GET", path)
        response = connection.getresponse()
        if response.status != 200:
            raise RuntimeError(f"{path} вернул HTTP {response.status}")
        return json.loads(response.read())
    finally:
        connection.close()


def verify_backend():
    health = request_json("/health")
    if health != {"status": "ok"}:
        raise RuntimeError("Неожиданный ответ на /health")
    # Другие приложения FastAPI тоже могут отвечать «ok» на /health.
    schema = request_json("/openapi.json")
    routes = {"/projects", "/tasks", "/notes", "/graph"}
    paths = schema.get("paths") if isinstance(schema, dict) else None
    if not isinstance(paths, dict) or not routes.issubset(paths):
        raise RuntimeError("Не найдены маршруты WorkNotes")


@contextmanager
def backend():
    with socket.socket() as listener:
        try:
            listener.bind((HOST, PORT))
        except OSError as error:
            if error.errno != errno.EADDRINUSE:
                raise
            try:
                verify_backend()
            except (OSError, HTTPException, ValueError, RuntimeError) as reason:
                raise RuntimeError(f"Порт {PORT} занят. Проверьте сервер WorkNotes. {reason}") from reason
            print("Подключаюсь к уже запущенному серверу WorkNotes.")
            yield
            return
        with local_server(listener):
            yield


@contextmanager
def local_server(listener):
    # Сервер работает внутри процесса запуска и завершается вместе с ним.
    server = uvicorn.Server(uvicorn.Config(
        "backend.main:app", host=HOST, port=PORT, access_log=False, use_colors=False,
    ))
    worker = threading.Thread(target=server.run, kwargs={"sockets": [listener]}, daemon=True)
    worker.start()
    try:
        deadline = time.monotonic() + 30
        while not server.started:
            if not worker.is_alive():
                raise RuntimeError("Сервер остановился при запуске. Проверьте сообщения выше.")
            if time.monotonic() >= deadline:
                raise RuntimeError("Сервер не запустился за 30 секунд.")
            time.sleep(0.1)
        if request_json("/health") != {"status": "ok"}:
            raise RuntimeError("Сервер не прошёл проверку /health.")
        yield
    finally:
        server.should_exit = True
        worker.join(timeout=10)


def main():
    flutter = shutil.which("flutter.bat")
    if not flutter:
        raise RuntimeError("Добавьте папку flutter\\bin в Path и повторите запуск.")
    command = [flutter, "run", "-d", "windows"]
    packages = APP / ".dart_tool" / "package_config.json"
    manifests = [APP / "pubspec.yaml", APP / "pubspec.lock"]
    if packages.is_file() and all(
        path.is_file() and path.stat().st_mtime <= packages.stat().st_mtime
        for path in manifests
    ):
        command.append("--no-pub")
    with backend():
        print("Запускаю WorkNotes. Первичная сборка может занять несколько минут.", flush=True)
        return subprocess.run(command, cwd=APP).returncode


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(0)
    except (OSError, HTTPException, ValueError, RuntimeError) as error:
        sys.exit(f"WorkNotes: {error}")
