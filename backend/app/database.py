import json
import sqlite3
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from .config import settings

DEFAULT_PREFERENCES: dict[str, bool] = {
    "grades": True,
    "averages": True,
    "timetable": True,
    "homework": True,
    "announcements": True,
    "school_life": True,
}


def get_connection(db_path: Path | None = None) -> sqlite3.Connection:
    path = db_path or (settings.data_dir / "pronote_plus.db")
    path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(path)
    conn.row_factory = sqlite3.Row
    return conn


def init_db(db_path: Path | None = None) -> None:
    with get_connection(db_path) as conn:
        conn.executescript(
            """
            CREATE TABLE IF NOT EXISTS notifications (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                dedup_key TEXT NOT NULL UNIQUE,
                category TEXT NOT NULL,
                title TEXT NOT NULL,
                body TEXT NOT NULL,
                payload_json TEXT,
                created_at TEXT NOT NULL,
                is_read INTEGER NOT NULL DEFAULT 0
            );

            CREATE TABLE IF NOT EXISTS preferences (
                category TEXT PRIMARY KEY,
                enabled INTEGER NOT NULL DEFAULT 1
            );

            CREATE TABLE IF NOT EXISTS device_tokens (
                token TEXT PRIMARY KEY,
                updated_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS snapshot_state (
                key TEXT PRIMARY KEY,
                value_json TEXT NOT NULL,
                updated_at TEXT NOT NULL
            );
            """
        )
        for category, enabled in DEFAULT_PREFERENCES.items():
            conn.execute(
                "INSERT OR IGNORE INTO preferences (category, enabled) VALUES (?, ?)",
                (category, int(enabled)),
            )


def add_notification(
    dedup_key: str,
    category: str,
    title: str,
    body: str,
    payload: dict[str, Any] | None = None,
    db_path: Path | None = None,
) -> bool:
    """Insert a notification if dedup_key is new. Returns True if inserted."""
    now = datetime.now(timezone.utc).isoformat()
    with get_connection(db_path) as conn:
        cursor = conn.execute(
            """
            INSERT OR IGNORE INTO notifications
            (dedup_key, category, title, body, payload_json, created_at, is_read)
            VALUES (?, ?, ?, ?, ?, ?, 0)
            """,
            (dedup_key, category, title, body, json.dumps(payload or {}), now),
        )
        return cursor.rowcount > 0


def list_notifications(limit: int = 100, db_path: Path | None = None) -> list[dict[str, Any]]:
    with get_connection(db_path) as conn:
        rows = conn.execute(
            """
            SELECT id, dedup_key, category, title, body, payload_json, created_at, is_read
            FROM notifications
            ORDER BY id DESC
            LIMIT ?
            """,
            (limit,),
        ).fetchall()
    return [
        {
            "id": row["id"],
            "category": row["category"],
            "title": row["title"],
            "body": row["body"],
            "payload": json.loads(row["payload_json"] or "{}"),
            "created_at": row["created_at"],
            "is_read": bool(row["is_read"]),
        }
        for row in rows
    ]


def mark_notifications_read(db_path: Path | None = None) -> None:
    with get_connection(db_path) as conn:
        conn.execute("UPDATE notifications SET is_read = 1 WHERE is_read = 0")


def get_preferences(db_path: Path | None = None) -> dict[str, bool]:
    with get_connection(db_path) as conn:
        rows = conn.execute("SELECT category, enabled FROM preferences").fetchall()
    prefs = dict(DEFAULT_PREFERENCES)
    for row in rows:
        prefs[row["category"]] = bool(row["enabled"])
    return prefs


def update_preferences(updates: dict[str, bool], db_path: Path | None = None) -> dict[str, bool]:
    with get_connection(db_path) as conn:
        for category, enabled in updates.items():
            if category in DEFAULT_PREFERENCES:
                conn.execute(
                    """
                    INSERT INTO preferences (category, enabled) VALUES (?, ?)
                    ON CONFLICT(category) DO UPDATE SET enabled = excluded.enabled
                    """,
                    (category, int(enabled)),
                )
    return get_preferences(db_path)


def register_device_token(token: str, db_path: Path | None = None) -> None:
    now = datetime.now(timezone.utc).isoformat()
    with get_connection(db_path) as conn:
        conn.execute(
            """
            INSERT INTO device_tokens (token, updated_at) VALUES (?, ?)
            ON CONFLICT(token) DO UPDATE SET updated_at = excluded.updated_at
            """,
            (token, now),
        )


def get_device_tokens(db_path: Path | None = None) -> list[str]:
    with get_connection(db_path) as conn:
        rows = conn.execute("SELECT token FROM device_tokens").fetchall()
    return [row["token"] for row in rows]


def remove_device_token(token: str, db_path: Path | None = None) -> None:
    with get_connection(db_path) as conn:
        conn.execute("DELETE FROM device_tokens WHERE token = ?", (token,))


def get_snapshot(key: str, db_path: Path | None = None) -> Any:
    with get_connection(db_path) as conn:
        row = conn.execute("SELECT value_json FROM snapshot_state WHERE key = ?", (key,)).fetchone()
    return json.loads(row["value_json"]) if row else None


def save_snapshot(key: str, value: Any, db_path: Path | None = None) -> None:
    now = datetime.now(timezone.utc).isoformat()
    with get_connection(db_path) as conn:
        conn.execute(
            """
            INSERT INTO snapshot_state (key, value_json, updated_at) VALUES (?, ?, ?)
            ON CONFLICT(key) DO UPDATE SET value_json = excluded.value_json, updated_at = excluded.updated_at
            """,
            (key, json.dumps(value), now),
        )
