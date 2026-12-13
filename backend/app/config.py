import os
from pathlib import Path


def _load_dotenv(env_path: Path) -> None:
    if not env_path.exists():
        return
    for line in env_path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, val = line.split("=", 1)
        os.environ.setdefault(key.strip(), val.strip())


_load_dotenv(Path(".env"))


class Settings:
    def __init__(self) -> None:
        self.api_token: str = os.getenv("API_TOKEN", "change-me-to-a-long-random-secret")
        self.data_dir: Path = Path(os.getenv("DATA_DIR", "./data"))
        self.poll_interval_seconds: int = int(os.getenv("POLL_INTERVAL_SECONDS", "300"))
        self.apns_key_path: str = os.getenv("APNS_KEY_PATH", "")
        self.apns_key_id: str = os.getenv("APNS_KEY_ID", "")
        self.apns_team_id: str = os.getenv("APNS_TEAM_ID", "")
        self.apns_bundle_id: str = os.getenv("APNS_BUNDLE_ID", "com.pronoteplus.app")
        self.apns_use_sandbox: bool = os.getenv("APNS_USE_SANDBOX", "true").lower() == "true"


settings = Settings()
settings.data_dir.mkdir(parents=True, exist_ok=True)
