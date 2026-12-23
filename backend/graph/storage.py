'''Graph schema and daily change log. Triggers cover imports and bulk writes too.'''
import sqlite3

# Only store fields used for drawing and planning, never note bodies or attachments.
_SOURCES = {
    "projects": ("id", "name"),
    "tasks": ("id", "title", "project_id", "parent_id", "status", "start_date", "deadline",
              "start_time", "end_time", "deleted_at"),
    "notes": ("id", "title"),
    "note_tasks": ("note_id", "task_id"),
    "task_links": ("id", "source", "target", "kind"),
}


def init_graph(conn: sqlite3.Connection) -> None:
    if "parent_id" not in {row[1] for row in conn.execute("PRAGMA table_info(tasks)")}:
        conn.execute("ALTER TABLE tasks ADD COLUMN parent_id INTEGER REFERENCES tasks(id) ON DELETE SET NULL")
    conn.execute("CREATE INDEX IF NOT EXISTS idx_parent ON tasks(parent_id)")
    conn.execute('''CREATE TABLE IF NOT EXISTS task_links (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        source INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
        target INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
        kind TEXT NOT NULL CHECK(kind IN ('related','depends','blocks')),
        CHECK(source != target), UNIQUE(source,target,kind))''')
    conn.execute("CREATE INDEX IF NOT EXISTS idx_links_target ON task_links(target)")
    conn.execute('''CREATE TABLE IF NOT EXISTS graph_history (
        entity TEXT NOT NULL, item TEXT NOT NULL, day TEXT NOT NULL, data TEXT,
        PRIMARY KEY(entity,item,day))''')
    conn.execute("CREATE TABLE IF NOT EXISTS graph_start (day TEXT PRIMARY KEY)")
    if conn.execute("SELECT 1 FROM graph_start").fetchone():
        return
    conn.execute("INSERT INTO graph_start VALUES(date('now','localtime'))")
    for table, fields in _SOURCES.items():
        key = "note_id || ':' || task_id" if table == "note_tasks" else "id"
        payload = ", ".join(f"'{field}', {field}" for field in fields)
        conn.execute(f'''INSERT INTO graph_history
            SELECT '{table}', {key}, date('now','localtime'), json_object({payload}) FROM {table}''')
        for event in ("INSERT", "UPDATE", "DELETE"):
            prefix = "OLD" if event == "DELETE" else "NEW"
            item = f"{prefix}.id" if key == "id" else f"{prefix}.note_id || ':' || {prefix}.task_id"
            cols = ", ".join(f"'{field}', NEW.{field}" for field in fields)
            data = "NULL" if event == "DELETE" else f"json_object({cols})"
            # Drop identifying titles after permanent deletion, including in history.
            erase = ""
            if event == "DELETE" and table in ("notes", "projects", "tasks"):
                label = "name" if table == "projects" else "title"
                erase = f'''UPDATE graph_history SET data=json_set(data,'$.{label}','Удалено #' || OLD.id)
                    WHERE entity='{table}' AND item=CAST(OLD.id AS TEXT) AND data IS NOT NULL;'''
            conn.execute(f'''CREATE TRIGGER graph_{table}_{event} AFTER {event} ON {table}
                BEGIN
                {erase}
                INSERT INTO graph_history VALUES('{table}', {item}, date('now','localtime'), {data})
                ON CONFLICT(entity,item,day) DO UPDATE SET data=excluded.data;
                END''')


class GraphConflict(ValueError):
    pass


def check_parent(conn, parent: int | None, child: int | None = None):
    if parent is None:
        return
    if not conn.execute("SELECT 1 FROM tasks WHERE id=? AND deleted_at IS NULL", (parent,)).fetchone():
        raise GraphConflict("Родительская задача удалена или не найдена")
    if child is not None and conn.execute('''
        WITH RECURSIVE ancestors(id) AS (
            SELECT ? UNION SELECT t.parent_id FROM tasks t JOIN ancestors a ON t.id=a.id
            WHERE t.parent_id IS NOT NULL)
        SELECT 1 FROM ancestors WHERE id=?''', (parent, child)).fetchone():
        raise GraphConflict("Нельзя вложить задачу в себя или в свою подзадачу")


def check_status(conn, task_id, status):
    if status not in ("in_progress", "done"):
        return
    row = conn.execute('''SELECT p.title FROM task_links l
        JOIN tasks p ON p.id=l.source JOIN tasks t ON t.id=l.target
        WHERE l.target=? AND l.kind='blocks' AND t.status!=? AND p.status!='done'
        AND p.deleted_at IS NULL LIMIT 1''', (task_id, status)).fetchone()
    if row:
        raise GraphConflict(f"Сначала завершите задачу «{row[0]}»")
