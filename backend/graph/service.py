from collections import defaultdict, deque
from contextlib import closing
from datetime import date, datetime
import json
import sqlite3

from backend import database
from backend.graph.storage import GraphConflict


def add_link(source: int, target: int, kind: str) -> int:
    if source == target:
        raise GraphConflict("Выберите две разные задачи")
    if kind == "related":
        source, target = sorted((source, target))
    with closing(sqlite3.connect(database.DB_PATH)) as conn, conn:
        conn.execute("PRAGMA foreign_keys=ON")
        conn.execute("BEGIN IMMEDIATE")
        count = conn.execute("SELECT COUNT(*) FROM tasks WHERE id IN (?,?) AND deleted_at IS NULL",
                             (source, target)).fetchone()[0]
        if count != 2:
            raise GraphConflict("Одна из задач удалена или недоступна")
        if conn.execute('''SELECT 1 FROM task_links WHERE source=? AND target=?
            AND (kind='related')=(?='related')''', (source, target, kind)).fetchone():
            raise GraphConflict("Такая связь уже есть")
        # Include trashed tasks so restoring them cannot introduce cycles.
        if kind != "related" and conn.execute('''
            WITH RECURSIVE reachable(id) AS (
                SELECT ? UNION SELECT l.target FROM task_links l
                JOIN reachable r ON r.id=l.source WHERE l.kind!='related')
            SELECT 1 FROM reachable WHERE id=?''', (target, source)).fetchone():
            raise GraphConflict("Возникнет замкнутая цепочка зависимостей")
        return conn.execute("INSERT INTO task_links(source,target,kind) VALUES(?,?,?)",
                            (source, target, kind)).lastrowid


def remove_link(link_id: int) -> bool:
    with closing(sqlite3.connect(database.DB_PATH)) as conn, conn:
        return bool(conn.execute("DELETE FROM task_links WHERE id=?", (link_id,)).rowcount)


def duration(task):
    if not task["deadline"]:
        return 1440  # Keep the one-day estimate for tasks without a deadline.

    def minutes(value):
        return int(value[:2]) * 60 + int(value[3:5])

    start = date.fromisoformat(task["start_date"])
    end = date.fromisoformat(task["deadline"])
    first = minutes(task["start_time"]) if task["start_time"] else 0
    last = minutes(task["end_time"]) if task["end_time"] else 1440
    return (end - start).days * 1440 + last - first


def critical_path(tasks, links, project_id=None):
    '''Longest unfinished precedence chain, weighted by planned duration.'''
    active = {k for k, t in tasks.items() if t["status"] != "done"}
    next_ids = defaultdict(list)
    degree = dict.fromkeys(active, 0)
    for link in links:
        a, b = link["source"], link["target"]
        if link["kind"] != "related" and a in active and b in active:
            next_ids[a].append(b)
            degree[b] += 1
    queue = deque(sorted(k for k in active if not degree[k]))
    best = {k: duration(tasks[k]) for k in active}
    previous = {}
    while queue:
        node = queue.popleft()
        for child in next_ids[node]:
            cost = best[node] + duration(tasks[child])
            if cost > best[child]:
                previous[child] = node
                best[child] = cost
            degree[child] -= 1
            if not degree[child]:
                queue.append(child)
    candidates = [k for k in previous if project_id is None or tasks[k]["project_id"] == project_id]
    if not candidates:
        return [], 0
    last = max(candidates, key=lambda k: (best[k], -k))
    path = [last]
    while path[-1] in previous:
        path.append(previous[path[-1]])
    return path[::-1], best[last]


def graph(day: date | None = None, project_id: int | None = None):
    today = date.today()
    day = day or today
    with closing(sqlite3.connect(database.DB_PATH)) as conn:
        first = conn.execute("SELECT day FROM graph_start").fetchone()[0]
        if day > today or day.isoformat() < first:
            raise GraphConflict(f"История доступна с {first} по {today}")
        rows = conn.execute('''
            SELECT entity,data FROM (
                SELECT entity, data, row_number() OVER (
                    PARTITION BY entity,item ORDER BY day DESC) AS position
                FROM graph_history WHERE day<=?
            ) WHERE position=1 AND data IS NOT NULL''', (day.isoformat(),))
        groups = defaultdict(list)
        for entity, payload in rows:
            groups[entity].append(json.loads(payload))
    tasks = {t["id"]: t for t in groups["tasks"] if not t["deleted_at"]}
    clock = datetime.now().strftime("%H:%M") if day == today else "23:59"
    for task in tasks.values():
        due = task["deadline"]
        task["is_overdue"] = bool(due and task["status"] != "done" and (
            due < day.isoformat() or
            (due == day.isoformat() and task["end_time"] and task["end_time"] <= clock)
        ))
        if task["parent_id"] not in tasks:
            task["parent_id"] = None
    links = [l for l in groups["task_links"] if l["source"] in tasks and l["target"] in tasks]
    path, minutes = critical_path(tasks, links, project_id)
    return dict(first_day=first, today=today, day=day, projects=groups["projects"],
                tasks=list(tasks.values()), notes=groups["notes"], links=links,
                note_tasks=[l for l in groups["note_tasks"] if l["task_id"] in tasks],
                critical_path=path, critical_minutes=minutes)
