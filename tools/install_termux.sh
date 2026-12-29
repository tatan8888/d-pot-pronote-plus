#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail
umask 077

archive="$HOME/storage/downloads/PronotePlus-backend-8765.zip"
target="$HOME/pronote-plus-8765"
if [ ! -f "$archive" ]; then
  echo "Archive introuvable. Autorisez le stockage avec termux-setup-storage."
  exit 1
fi

pkg update -y
pkg install -y python python-cryptography unzip
mkdir -p "$target"
if [ ! -f "$target/app/main.py" ]; then
  unzip -n "$archive" -d "$target"
fi
cd "$target"
if [ ! -d .venv ]; then
  python -m venv --system-site-packages .venv
fi
source .venv/bin/activate
python -m pip install -r requirements.txt
if [ ! -f .env ]; then
  python - <<'PY'
from pathlib import Path
import secrets
template = Path(".env.example").read_text()
Path(".env").write_text(template.replace("change-me-to-a-long-random-secret", secrets.token_urlsafe(32)))
PY
fi
echo
echo "Clé à saisir dans Pronote+ sur ton iPhone"
grep '^API_TOKEN=' .env
echo "Serveur sur le port 8765. Garde cette session ouverte."
exec uvicorn app.main:app --host 0.0.0.0 --port 8765
