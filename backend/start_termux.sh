#!/data/data/com.termux/files/usr/bin/bash
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR" || exit 1

if [ -d "venv" ]; then
  # shellcheck disable=SC1091
  source venv/bin/activate
fi

while true; do
  echo "[Pronote+] Starting API server..."
  uvicorn app.main:app --host 0.0.0.0 --port "${PORT:-8765}"
  echo "[Pronote+] Server exited with code $?. Restarting in 5s..."
  sleep 5
done
