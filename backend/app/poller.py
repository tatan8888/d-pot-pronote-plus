import asyncio
import logging
from typing import Any

from .apns import send_push_notification
from .config import settings
from .database import add_notification, get_preferences, get_snapshot, save_snapshot
from .pronote_service import (
    fetch_announcements_data,
    fetch_grades_data,
    fetch_homework_data,
    fetch_school_life_data,
    fetch_timetable_data,
    get_client,
)

logger = logging.getLogger("pronote_plus.poller")


async def _notify(category: str, dedup_key: str, title: str, body: str, payload: dict[str, Any] | None = None) -> None:
    prefs = get_preferences()
    if not prefs.get(category, True):
        return
    inserted = add_notification(dedup_key=dedup_key, category=category, title=title, body=body, payload=payload)
    if inserted:
        await send_push_notification(title=title, body=body, category=category, data=payload)


async def poll_once() -> None:
    """Run a single Pronote sync and emit notifications for new or changed items."""
    try:
        client = get_client()
    except Exception as exc:
        logger.debug("Skipping poll (not connected): %s", exc)
        return

    # 1. Grades
    grades_data = fetch_grades_data(client)
    seen_grades: set[str] = set(get_snapshot("grades") or [])
    current_grade_ids: list[str] = []
    for period in grades_data["periods"]:
        for g in period["grades"]:
            gid = g["id"]
            current_grade_ids.append(gid)
            if seen_grades and gid not in seen_grades:
                await _notify(
                    category="grades",
                    dedup_key=f"grade:{gid}",
                    title=f"Nouvelle note en {g['subject']}",
                    body=f"{g['grade']}/{g['out_of']} (coeff. {g['coefficient']})",
                    payload=g,
                )
    save_snapshot("grades", current_grade_ids)

    # 2. Timetable (cancellations / modifications)
    lessons = fetch_timetable_data(client)
    prev_lessons: dict[str, dict[str, Any]] = get_snapshot("timetable") or {}
    next_lessons: dict[str, dict[str, Any]] = {}
    for lesson in lessons:
        lid = lesson["id"]
        next_lessons[lid] = {"cancelled": lesson["cancelled"], "room": lesson["room"], "status": lesson["status"]}
        if prev_lessons and lid in prev_lessons:
            old = prev_lessons[lid]
            if not old.get("cancelled") and lesson["cancelled"]:
                await _notify(
                    category="timetable",
                    dedup_key=f"lesson-cancel:{lid}",
                    title=f"Cours annulé : {lesson['subject']}",
                    body=f"{lesson['start'][:16].replace('T', ' ')} — {lesson['status'] or 'Annulé'}",
                    payload=lesson,
                )
            elif old.get("room") != lesson["room"] and lesson["room"]:
                await _notify(
                    category="timetable",
                    dedup_key=f"lesson-room:{lid}:{lesson['room']}",
                    title=f"Changement de salle : {lesson['subject']}",
                    body=f"Nouvelle salle : {lesson['room']}",
                    payload=lesson,
                )
    save_snapshot("timetable", next_lessons)

    # 3. Homework
    homeworks = fetch_homework_data(client)
    seen_hw: set[str] = set(get_snapshot("homework") or [])
    current_hw_ids: list[str] = []
    for hw in homeworks:
        hid = hw["id"]
        current_hw_ids.append(hid)
        if seen_hw and hid not in seen_hw:
            await _notify(
                category="homework",
                dedup_key=f"hw:{hid}",
                title=f"Nouveau devoir en {hw['subject']}",
                body=f"Pour le {hw['date']} : {hw['description'][:100]}",
                payload=hw,
            )
    save_snapshot("homework", current_hw_ids)

    # 4. Announcements
    infos = fetch_announcements_data(client)
    seen_infos: set[str] = set(get_snapshot("announcements") or [])
    current_info_ids: list[str] = []
    for info in infos:
        iid = info["id"]
        current_info_ids.append(iid)
        if seen_infos and iid not in seen_infos:
            await _notify(
                category="announcements",
                dedup_key=f"info:{iid}",
                title=f"Annonce : {info['title']}",
                body=info["author"] or "Nouvelle information de l'établissement",
                payload=info,
            )
    save_snapshot("announcements", current_info_ids)

    # 5. School life (absences / delays)
    events = fetch_school_life_data(client)
    seen_events: set[str] = set(get_snapshot("school_life") or [])
    current_event_ids: list[str] = []
    for ev in events:
        eid = ev["id"]
        current_event_ids.append(eid)
        if seen_events and eid not in seen_events:
            label = "Absence" if ev["type"] == "absence" else "Retard"
            await _notify(
                category="school_life",
                dedup_key=f"life:{eid}",
                title=f"Vie scolaire : {label}",
                body=f"Date : {ev['date']}",
                payload=ev,
            )
    save_snapshot("school_life", current_event_ids)


async def poller_loop() -> None:
    consecutive_errors = 0
    while True:
        try:
            await poll_once()
            consecutive_errors = 0
            delay = settings.poll_interval_seconds
        except Exception as exc:
            consecutive_errors += 1
            delay = min(settings.poll_interval_seconds, 15 * (2 ** min(consecutive_errors - 1, 5)))
            logger.exception("Error during Pronote polling (retry in %ss): %s", delay, exc)
        await asyncio.sleep(delay)
