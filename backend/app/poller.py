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
    grade_snapshot = get_snapshot("grades")
    seen_grades: set[str] = set(grade_snapshot or [])
    previous_values = get_snapshot("grade_values")
    grade_values = {}
    current_grade_ids: list[str] = []
    for period in grades_data["periods"]:
        for g in period["grades"]:
            gid = g["id"]
            current_grade_ids.append(gid)
            grade_values[gid] = [g["grade"], g["out_of"], g["coefficient"]]
            if grade_snapshot is not None and gid not in seen_grades:
                await _notify(
                    category="grades",
                    dedup_key=f"grade:{gid}",
                    title=f"Nouvelle note en {g['subject']}",
                    body=f"{g['grade']}/{g['out_of']} (coeff. {g['coefficient']})",
                    payload=g,
                )
            elif previous_values is not None and gid in previous_values and previous_values[gid] != grade_values[gid]:
                await _notify(
                    category="grades",
                    dedup_key=f"grade-edit:{gid}:{grade_values[gid]}",
                    title=f"Note modifiée en {g['subject']}",
                    body=f"{g['grade']}/{g['out_of']}",
                    payload=g,
                )
    save_snapshot("grades", current_grade_ids)
    save_snapshot("grade_values", grade_values)

    averages = {
        f"{period['name']}:{avg['subject']}": avg["student"]
        for period in grades_data["periods"]
        for avg in period.get("averages", [])
    }
    previous_averages = get_snapshot("averages")
    if previous_averages is not None:
        for key, value in averages.items():
            if key in previous_averages and previous_averages[key] != value:
                await _notify(
                    category="averages",
                    dedup_key=f"average:{key}:{value}",
                    title=f"Moyenne modifiée · {key.split(':', 1)[-1]}",
                    body=f"Nouvelle moyenne : {value}",
                )
    save_snapshot("averages", averages)

    # 2. Timetable (cancellations / modifications)
    lessons = fetch_timetable_data(client)
    prev_lessons: dict[str, dict[str, Any]] = get_snapshot("timetable") or {}
    next_lessons: dict[str, dict[str, Any]] = {}
    for lesson in lessons:
        lid = lesson["id"]
        next_lessons[lid] = {key: lesson.get(key, "") for key in ("cancelled", "room", "status", "start", "end", "subject", "teacher")}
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
            elif old.get("start") and any(old.get(key, "") != lesson.get(key, "") for key in ("start", "end", "subject", "teacher")):
                await _notify(
                    category="timetable",
                    dedup_key=f"lesson-edit:{lid}:{lesson.get('start')}:{lesson.get('end')}:{lesson.get('subject')}:{lesson.get('teacher')}",
                    title=f"Cours modifié : {lesson['subject']}",
                    body=f"Horaire : {lesson['start'][:16].replace('T', ' ')}",
                    payload=lesson,
                )
    save_snapshot("timetable", next_lessons)

    # 3. Homework
    homeworks = fetch_homework_data(client)
    homework_snapshot = get_snapshot("homework")
    seen_hw: set[str] = set(homework_snapshot or [])
    current_hw_ids: list[str] = []
    for hw in homeworks:
        hid = hw["id"]
        current_hw_ids.append(hid)
        if homework_snapshot is not None and hid not in seen_hw:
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
    info_snapshot = get_snapshot("announcements")
    seen_infos: set[str] = set(info_snapshot or [])
    current_info_ids: list[str] = []
    for info in infos:
        iid = info["id"]
        current_info_ids.append(iid)
        if info_snapshot is not None and iid not in seen_infos:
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
    event_snapshot = get_snapshot("school_life")
    seen_events: set[str] = set(event_snapshot or [])
    current_event_ids: list[str] = []
    for ev in events:
        eid = ev["id"]
        current_event_ids.append(eid)
        if event_snapshot is not None and eid not in seen_events:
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
