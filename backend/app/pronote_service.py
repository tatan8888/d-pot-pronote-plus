import datetime
import json
import os
import uuid
from pathlib import Path
from typing import Any

import pronotepy

from .config import settings


def _credentials_path() -> Path:
    return settings.data_dir / "credentials.json"


def _save_credentials(client: pronotepy.Client) -> None:
    creds = client.export_credentials()
    target = _credentials_path()
    tmp = target.with_suffix(".tmp")
    tmp.write_text(json.dumps(creds, indent=2), encoding="utf-8")
    tmp.replace(target)
    if os.name == "posix":
        os.chmod(target, 0o600)


def load_credentials() -> dict[str, Any] | None:
    path = _credentials_path()
    if not path.exists():
        return None
    return json.loads(path.read_text(encoding="utf-8"))


def login_with_qr(qr_data: dict[str, Any], pin: str) -> dict[str, Any]:
    """Authenticate with Pronote using QR code JSON payload and 4-digit PIN."""
    existing = load_credentials()
    app_uuid = (existing or {}).get("uuid") or str(uuid.uuid4())

    client = pronotepy.Client.qrcode_login(
        qr_code=qr_data,
        pin=pin,
        uuid=app_uuid,
    )
    if not client.logged_in:
        raise RuntimeError("Pronote QR login failed")

    _save_credentials(client)
    return {
        "connected": True,
        "student_name": client.info.name,
        "school_name": getattr(client.info, "establishment", ""),
        "class_name": getattr(client.info, "class_name", ""),
    }


def get_client() -> pronotepy.Client:
    """Return an authenticated pronotepy Client using stored token credentials."""
    creds = load_credentials()
    if not creds:
        raise RuntimeError("No Pronote credentials found. Please scan a QR code first.")

    client = pronotepy.Client.token_login(
        pronote_url=creds["pronote_url"],
        username=creds["username"],
        password=creds["password"],
        uuid=creds["uuid"],
        client_identifier=creds.get("client_identifier"),
    )
    if not client.logged_in:
        raise RuntimeError("Pronote session expired. Please reconnect with QR code.")

    _save_credentials(client)
    return client


def _safe_float(val: Any) -> float | None:
    if val is None:
        return None
    try:
        return float(str(val).replace(",", "."))
    except (ValueError, TypeError):
        return None


def fetch_grades_data(client: pronotepy.Client) -> dict[str, Any]:
    periods_out = []
    for period in client.periods:
        grades_out = []
        for g in period.grades:
            grades_out.append(
                {
                    "id": str(getattr(g, "id", f"{g.subject.name}-{g.date}-{g.grade}")),
                    "subject": g.subject.name,
                    "grade": str(g.grade),
                    "grade_num": _safe_float(g.grade),
                    "out_of": str(g.out_of),
                    "out_of_num": _safe_float(g.out_of) or 20.0,
                    "coefficient": _safe_float(getattr(g, "coefficient", 1.0)) or 1.0,
                    "average": str(getattr(g, "average", "")),
                    "max": str(getattr(g, "max", "")),
                    "min": str(getattr(g, "min", "")),
                    "comment": getattr(g, "comment", "") or "",
                    "date": g.date.isoformat() if getattr(g, "date", None) else "",
                }
            )

        averages_out = []
        for avg in getattr(period, "averages", []):
            averages_out.append(
                {
                    "subject": avg.subject.name,
                    "student": str(getattr(avg, "student", "")),
                    "student_num": _safe_float(getattr(avg, "student", None)),
                    "class_average": str(getattr(avg, "class_average", "")),
                    "min": str(getattr(avg, "min", "")),
                    "max": str(getattr(avg, "max", "")),
                }
            )

        periods_out.append(
            {
                "id": str(getattr(period, "id", period.name)),
                "name": period.name,
                "overall_average": str(getattr(period, "overall_average", "")),
                "class_overall_average": str(getattr(period, "class_overall_average", "")),
                "grades": grades_out,
                "averages": averages_out,
            }
        )

    current_name = client.current_period.name if getattr(client, "current_period", None) else ""
    return {"current_period": current_name, "periods": periods_out}


def fetch_timetable_data(
    client: pronotepy.Client,
    from_date: datetime.date | None = None,
    to_date: datetime.date | None = None,
) -> list[dict[str, Any]]:
    start = from_date or datetime.date.today()
    end = to_date or (start + datetime.timedelta(days=7))
    lessons = client.lessons(from_date=start, to_date=end)
    result = []
    for lesson in lessons:
        subject_name = lesson.subject.name if getattr(lesson, "subject", None) else "Cours"
        result.append(
            {
                "id": str(getattr(lesson, "id", f"{lesson.start.isoformat()}-{subject_name}")),
                "subject": subject_name,
                "teacher": getattr(lesson, "teacher_name", "") or "",
                "room": getattr(lesson, "classroom", "") or "",
                "start": lesson.start.isoformat(),
                "end": lesson.end.isoformat(),
                "cancelled": bool(getattr(lesson, "canceled", False) or getattr(lesson, "cancelled", False)),
                "status": getattr(lesson, "status", "") or "",
            }
        )
    result.sort(key=lambda x: x["start"])
    return result


def fetch_homework_data(
    client: pronotepy.Client,
    from_date: datetime.date | None = None,
) -> list[dict[str, Any]]:
    start = from_date or datetime.date.today()
    items = client.homework(start)
    result = []
    for hw in items:
        result.append(
            {
                "id": str(getattr(hw, "id", f"{hw.date.isoformat()}-{hw.subject.name}")),
                "subject": hw.subject.name if getattr(hw, "subject", None) else "Devoir",
                "description": getattr(hw, "description", "") or "",
                "date": hw.date.isoformat() if getattr(hw, "date", None) else "",
                "done": bool(getattr(hw, "done", False)),
            }
        )
    result.sort(key=lambda x: x["date"])
    return result


def fetch_announcements_data(client: pronotepy.Client) -> list[dict[str, Any]]:
    infos = client.information_and_surveys()
    result = []
    for info in infos:
        result.append(
            {
                "id": str(getattr(info, "id", f"{getattr(info, 'date', '')}-{info.title}")),
                "title": getattr(info, "title", "") or "Information",
                "author": getattr(info, "author", "") or "",
                "date": info.creation_date.isoformat() if getattr(info, "creation_date", None) else "",
                "content": getattr(info, "content", "") or "",
                "read": bool(getattr(info, "read", False)),
            }
        )
    return result


def fetch_school_life_data(client: pronotepy.Client) -> list[dict[str, Any]]:
    events: list[dict[str, Any]] = []
    period = getattr(client, "current_period", None)
    if not period:
        return events

    for absence in getattr(period, "absences", []):
        events.append(
            {
                "id": f"abs-{getattr(absence, 'id', absence.from_date.isoformat())}",
                "type": "absence",
                "date": absence.from_date.isoformat() if getattr(absence, "from_date", None) else "",
                "justified": bool(getattr(absence, "justified", False)),
                "reason": ", ".join(getattr(absence, "reasons", []) or []),
            }
        )

    for delay in getattr(period, "delays", []):
        events.append(
            {
                "id": f"del-{getattr(delay, 'id', delay.date.isoformat())}",
                "type": "delay",
                "date": delay.date.isoformat() if getattr(delay, "date", None) else "",
                "justified": bool(getattr(delay, "justified", False)),
                "reason": getattr(delay, "justification", "") or "",
            }
        )

    return events
