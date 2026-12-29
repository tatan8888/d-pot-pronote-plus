import asyncio
from pathlib import Path
from unittest.mock import AsyncMock, patch

from app.database import (
    get_device_tokens,
    init_db,
    list_notifications,
    register_device_token,
    remove_device_token,
    save_snapshot,
)
from app.poller import poll_once


def test_poller_detects_new_grade_and_deduplicates(tmp_path: Path, monkeypatch) -> None:
    db = tmp_path / "pronote_plus.db"
    init_db(db)

    monkeypatch.setattr("app.database.settings.data_dir", tmp_path)
    # Seed initial snapshot so new grade triggers a notification
    save_snapshot("grades", ["g-old"], db_path=db)
    save_snapshot("timetable", {"l-1": {"cancelled": False, "room": "101", "status": ""}}, db_path=db)
    save_snapshot("homework", [], db_path=db)
    save_snapshot("announcements", [], db_path=db)
    save_snapshot("school_life", [], db_path=db)

    fake_grades = {
        "current_period": "Trimestre 1",
        "periods": [
            {
                "name": "Trimestre 1",
                "grades": [
                    {"id": "g-old", "subject": "Maths", "grade": "15", "out_of": "20", "coefficient": 1.0},
                    {"id": "g-new", "subject": "Physique", "grade": "18", "out_of": "20", "coefficient": 2.0},
                ],
            }
        ],
    }
    fake_lessons = [
        {"id": "l-1", "subject": "Maths", "room": "101", "start": "2026-12-14T08:00:00", "cancelled": True, "status": "Prof absent"}
    ]

    with (
        patch("app.poller.get_client", return_value=object()),
        patch("app.poller.fetch_grades_data", return_value=fake_grades),
        patch("app.poller.fetch_timetable_data", return_value=fake_lessons),
        patch("app.poller.fetch_homework_data", return_value=[]),
        patch("app.poller.fetch_announcements_data", return_value=[]),
        patch("app.poller.fetch_school_life_data", return_value=[]),
        patch("app.poller.send_push_notification", new_callable=AsyncMock) as mock_push,
    ):
        asyncio.run(poll_once())
        # Second run with identical data must not emit duplicates
        asyncio.run(poll_once())

    items = list_notifications(db_path=db)
    assert len(items) == 2
    assert mock_push.await_count == 2


def test_device_token_removal(tmp_path: Path) -> None:
    db = tmp_path / "tokens.db"
    init_db(db)
    register_device_token("tok-1", db_path=db)
    assert get_device_tokens(db_path=db) == ["tok-1"]
    remove_device_token("tok-1", db_path=db)
    assert get_device_tokens(db_path=db) == []


def test_first_grade_after_empty_baseline(tmp_path: Path, monkeypatch) -> None:
    db = tmp_path / "pronote_plus.db"
    init_db(db)
    monkeypatch.setattr("app.database.settings.data_dir", tmp_path)
    save_snapshot("grades", [], db_path=db)
    grades = {
        "periods": [{"name": "Période", "grades": [
            {"id": "g1", "subject": "Maths", "grade": "14", "out_of": "20", "coefficient": 1.0}
        ]}]
    }
    with (
        patch("app.poller.get_client", return_value=object()),
        patch("app.poller.fetch_grades_data", return_value=grades),
        patch("app.poller.fetch_timetable_data", return_value=[]),
        patch("app.poller.fetch_homework_data", return_value=[]),
        patch("app.poller.fetch_announcements_data", return_value=[]),
        patch("app.poller.fetch_school_life_data", return_value=[]),
        patch("app.poller.send_push_notification", new_callable=AsyncMock),
    ):
        asyncio.run(poll_once())
    assert [item["category"] for item in list_notifications(db_path=db)] == ["grades"]
