import logging
import time
from pathlib import Path
from typing import Any

import httpx
import jwt

from .config import settings
from .database import get_device_tokens, remove_device_token

logger = logging.getLogger("pronote_plus.apns")


def _build_apns_jwt() -> str | None:
    if not (settings.apns_key_path and settings.apns_key_id and settings.apns_team_id):
        return None
    key_file = Path(settings.apns_key_path)
    if not key_file.exists():
        return None
    private_key = key_file.read_text(encoding="utf-8")
    now = int(time.time())
    return jwt.encode(
        {"iss": settings.apns_team_id, "iat": now},
        private_key,
        algorithm="ES256",
        headers={"alg": "ES256", "kid": settings.apns_key_id},
    )


async def send_push_notification(title: str, body: str, category: str, data: dict[str, Any] | None = None) -> None:
    """Send an APNs push notification to all registered iOS devices."""
    token_jwt = _build_apns_jwt()
    device_tokens = get_device_tokens()
    if not token_jwt or not device_tokens:
        return

    host = "https://api.sandbox.push.apple.com" if settings.apns_use_sandbox else "https://api.push.apple.com"
    headers = {
        "authorization": f"bearer {token_jwt}",
        "apns-topic": settings.apns_bundle_id,
        "apns-push-type": "alert",
        "apns-priority": "10",
    }
    payload = {
        "aps": {
            "alert": {"title": title, "body": body},
            "sound": "default",
            "category": category,
        },
        "data": data or {},
    }

    async with httpx.AsyncClient(http2=True, timeout=10.0) as client:
        for device_token in device_tokens:
            try:
                resp = await client.post(
                    f"{host}/3/device/{device_token}",
                    headers=headers,
                    json=payload,
                )
                if resp.status_code == 410 or (resp.status_code == 400 and "BadDeviceToken" in resp.text):
                    logger.info("Removing invalid APNs device token")
                    remove_device_token(device_token)
                elif resp.status_code >= 400:
                    logger.warning("APNs error %s: %s", resp.status_code, resp.text)
            except Exception as exc:
                logger.warning("APNs request failed: %s", exc)
