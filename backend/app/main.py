import asyncio
import datetime
import secrets
from contextlib import asynccontextmanager
from typing import Any

from fastapi import Depends, FastAPI, Header, HTTPException, status
from pydantic import BaseModel

from .config import settings
from .database import (
    get_preferences,
    init_db,
    list_notifications,
    mark_notifications_read,
    register_device_token,
    remove_device_token,
    update_preferences,
)
from .poller import poller_loop
from .pronote_service import (
    fetch_announcements_data,
    fetch_grades_data,
    fetch_homework_data,
    fetch_school_life_data,
    fetch_timetable_data,
    get_client,
    load_credentials,
    login_with_qr,
)


def verify_token(authorization: str = Header(default="")) -> None:
    expected = f"Bearer {settings.api_token}"
    if not secrets.compare_digest(authorization, expected):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or missing API token",
        )


@asynccontextmanager
async def lifespan(_: FastAPI):
    if len(settings.api_token) < 24 or settings.api_token == "change-me-to-a-long-random-secret":
        raise RuntimeError("Définissez un API_TOKEN aléatoire d’au moins 24 caractères dans .env.")
    init_db()
    task = asyncio.create_task(poller_loop())
    try:
        yield
    finally:
        task.cancel()


app = FastAPI(title="Pronote+ API", version="1.0.0", lifespan=lifespan)


class QRLoginRequest(BaseModel):
    qr_data: dict[str, Any]
    pin: str


class DeviceTokenRequest(BaseModel):
    device_token: str


class PreferencesUpdateRequest(BaseModel):
    preferences: dict[str, bool]


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok"}


@app.post("/auth/qr", dependencies=[Depends(verify_token)])
def auth_qr(body: QRLoginRequest) -> dict[str, Any]:
    try:
        return login_with_qr(body.qr_data, body.pin)
    except Exception as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@app.get("/auth/status", dependencies=[Depends(verify_token)])
def auth_status() -> dict[str, Any]:
    creds = load_credentials()
    if not creds:
        return {"connected": False}
    try:
        client = get_client()
        return {
            "connected": True,
            "student_name": client.info.name,
            "school_name": getattr(client.info, "establishment", ""),
            "class_name": getattr(client.info, "class_name", ""),
        }
    except Exception as exc:
        return {"connected": False, "error": str(exc)}


@app.get("/dashboard", dependencies=[Depends(verify_token)])
def dashboard() -> dict[str, Any]:
    try:
        client = get_client()
    except Exception as exc:
        raise HTTPException(status_code=401, detail=str(exc)) from exc

    grades = fetch_grades_data(client)
    today = datetime.date.today()
    lessons = fetch_timetable_data(client, from_date=today, to_date=today + datetime.timedelta(days=1))
    homework = fetch_homework_data(client, from_date=today)
    notifications = list_notifications(limit=20)
    unread_count = sum(1 for n in notifications if not n["is_read"])

    current_period = next(
        (p for p in grades["periods"] if p["name"] == grades["current_period"]),
        grades["periods"][0] if grades["periods"] else None,
    )

    return {
        "student_name": client.info.name,
        "overall_average": current_period["overall_average"] if current_period else "",
        "next_lessons": lessons[:5],
        "upcoming_homework": homework[:5],
        "unread_notifications": unread_count,
    }


@app.get("/grades", dependencies=[Depends(verify_token)])
def grades() -> dict[str, Any]:
    try:
        client = get_client()
        return fetch_grades_data(client)
    except Exception as exc:
        raise HTTPException(status_code=401, detail=str(exc)) from exc


@app.get("/timetable", dependencies=[Depends(verify_token)])
def timetable(days: int = 7) -> dict[str, Any]:
    try:
        client = get_client()
        today = datetime.date.today()
        lessons = fetch_timetable_data(client, from_date=today, to_date=today + datetime.timedelta(days=days))
        return {"lessons": lessons}
    except Exception as exc:
        raise HTTPException(status_code=401, detail=str(exc)) from exc


@app.get("/homework", dependencies=[Depends(verify_token)])
def homework() -> dict[str, Any]:
    try:
        client = get_client()
        return {"homework": fetch_homework_data(client)}
    except Exception as exc:
        raise HTTPException(status_code=401, detail=str(exc)) from exc


@app.get("/announcements", dependencies=[Depends(verify_token)])
def announcements() -> dict[str, Any]:
    try:
        client = get_client()
        return {"announcements": fetch_announcements_data(client)}
    except Exception as exc:
        raise HTTPException(status_code=401, detail=str(exc)) from exc


@app.get("/school-life", dependencies=[Depends(verify_token)])
def school_life() -> dict[str, Any]:
    try:
        client = get_client()
        return {"events": fetch_school_life_data(client)}
    except Exception as exc:
        raise HTTPException(status_code=401, detail=str(exc)) from exc


@app.get("/notifications", dependencies=[Depends(verify_token)])
def notifications(limit: int = 100) -> dict[str, Any]:
    return {"notifications": list_notifications(limit=limit)}


@app.post("/notifications/read", dependencies=[Depends(verify_token)])
def notifications_read() -> dict[str, str]:
    mark_notifications_read()
    return {"status": "ok"}


@app.get("/notifications/preferences", dependencies=[Depends(verify_token)])
def notifications_preferences() -> dict[str, bool]:
    return get_preferences()


@app.put("/notifications/preferences", dependencies=[Depends(verify_token)])
def update_notifications_preferences(body: PreferencesUpdateRequest) -> dict[str, bool]:
    return update_preferences(body.preferences)


@app.post("/devices/register", dependencies=[Depends(verify_token)])
def register_device(body: DeviceTokenRequest) -> dict[str, str]:
    register_device_token(body.device_token)
    return {"status": "registered"}


@app.post("/devices/unregister", dependencies=[Depends(verify_token)])
def unregister_device(body: DeviceTokenRequest) -> dict[str, str]:
    remove_device_token(body.device_token)
    return {"status": "unregistered"}
