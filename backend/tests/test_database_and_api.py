from pathlib import Path
from fastapi.testclient import TestClient

from app.config import settings
from app.database import (
    add_notification,
    get_device_tokens,
    get_preferences,
    init_db,
    list_notifications,
    register_device_token,
    update_preferences,
)
from app.main import app


def test_notification_deduplication(tmp_path: Path) -> None:
    db = tmp_path / "test.db"
    init_db(db)

    first = add_notification("grade:1", "grades", "Nouvelle note", "18/20 en Maths", db_path=db)
    duplicate = add_notification("grade:1", "grades", "Nouvelle note", "18/20 en Maths", db_path=db)

    assert first is True
    assert duplicate is False
    items = list_notifications(db_path=db)
    assert len(items) == 1
    assert items[0]["title"] == "Nouvelle note"


def test_preferences_and_device_tokens(tmp_path: Path) -> None:
    db = tmp_path / "test.db"
    init_db(db)

    prefs = update_preferences({"homework": False}, db_path=db)
    assert prefs["homework"] is False
    assert get_preferences(db_path=db)["grades"] is True

    register_device_token("apns-token-123", db_path=db)
    assert "apns-token-123" in get_device_tokens(db_path=db)


def test_api_auth_and_health() -> None:
    client = TestClient(app)

    res = client.get("/health")
    assert res.status_code == 200
    assert res.json() == {"status": "ok"}

    unauth = client.get("/auth/status")
    assert unauth.status_code == 401

    auth = client.get("/auth/status", headers={"Authorization": f"Bearer {settings.api_token}"})
    assert auth.status_code == 200
