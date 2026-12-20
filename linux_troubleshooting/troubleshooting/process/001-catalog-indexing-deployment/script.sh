#!/usr/bin/env bash
set -Eeuo pipefail

SERVICE_NAME="catalog-indexer.service"
APP_DIR="/opt/catalog-indexer"
STATE_DIR="/var/lib/catalog-indexer"
LOG_DIR="/var/log/catalog-indexer"
WORKER="${APP_DIR}/worker.py"
UNIT_FILE="/etc/systemd/system/${SERVICE_NAME}"

if [[ "${EUID}" -ne 0 ]]; then
    echo "ERROR: run this script as root (sudo)."
    exit 1
fi

# Resume a previously suspended challenge worker so systemd can stop it cleanly.
previous_pid="$(systemctl show -p MainPID --value "${SERVICE_NAME}" 2>/dev/null || true)"
if [[ "${previous_pid}" =~ ^[1-9][0-9]*$ ]] && [[ -r "/proc/${previous_pid}/stat" ]]; then
    previous_state="$(ps -o stat= -p "${previous_pid}" 2>/dev/null | awk '{print substr($1,1,1)}' || true)"
    if [[ "${previous_state}" == "T" ]]; then
        kill -CONT "${previous_pid}" 2>/dev/null || true
    fi
fi

# Stop the previous challenge instance before replacing its files.
systemctl stop "${SERVICE_NAME}" >/dev/null 2>&1 || true

install -d -m 0755 "${APP_DIR}" "${STATE_DIR}" "${LOG_DIR}"

cat > "${WORKER}" <<'PYTHON'
#!/usr/bin/env python3
import os
import signal
import time
from datetime import datetime, timezone
from pathlib import Path

STATE_DIR = Path('/var/lib/catalog-indexer')
LOG_FILE = Path('/var/log/catalog-indexer/worker.log')
HEARTBEAT_FILE = STATE_DIR / 'last_progress'


def log(message: str) -> None:
    timestamp = datetime.now(timezone.utc).isoformat(timespec='seconds')
    with LOG_FILE.open('a', encoding='utf-8') as stream:
        stream.write(f'{timestamp} pid={os.getpid()} {message}\n')


def process_catalog_batch(batch_number: int) -> None:
    # A small, harmless workload representing an indexing batch.
    time.sleep(2)
    HEARTBEAT_FILE.write_text(
        datetime.now(timezone.utc).isoformat(timespec='seconds') + '\n',
        encoding='utf-8',
    )
    log(f'completed indexing batch {batch_number}')


def main() -> None:
    signal.signal(signal.SIGTERM, lambda *_: raise_system_exit())
    log('catalog indexing worker started')
    batch_number = 0
    while True:
        batch_number += 1
        process_catalog_batch(batch_number)


def raise_system_exit() -> None:
    raise SystemExit(0)


if __name__ == '__main__':
    main()
PYTHON
chmod 0755 "${WORKER}"

cat > "${UNIT_FILE}" <<EOF_UNIT
[Unit]
Description=Catalog Indexing Worker
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=${APP_DIR}
ExecStart=/usr/bin/python3 ${WORKER}
Restart=on-failure
RestartSec=3
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
EOF_UNIT
chmod 0644 "${UNIT_FILE}"

# Reset the simulated progress marker and start a fresh worker instance.
rm -f "${STATE_DIR}/last_progress"
systemctl daemon-reload
systemctl enable "${SERVICE_NAME}" >/dev/null
systemctl start "${SERVICE_NAME}"

# Wait for the worker to initialize and publish its first progress update.
worker_pid=""
for _ in $(seq 1 20); do
    worker_pid="$(systemctl show -p MainPID --value "${SERVICE_NAME}" 2>/dev/null || true)"
    if [[ "${worker_pid}" =~ ^[1-9][0-9]*$ ]] && [[ -s "${STATE_DIR}/last_progress" ]]; then
        break
    fi
    sleep 1
done

if [[ ! "${worker_pid}" =~ ^[1-9][0-9]*$ ]] || [[ ! -s "${STATE_DIR}/last_progress" ]]; then
    echo "VALIDATION FAILED: worker did not initialize as expected."
    systemctl status "${SERVICE_NAME}" --no-pager || true
    exit 1
fi

# Reproduce the incident: the worker remains alive but is suspended.
kill -STOP "${worker_pid}"
sleep 1

unit_state="$(systemctl is-active "${SERVICE_NAME}" 2>/dev/null || true)"
process_state="$(ps -o stat= -p "${worker_pid}" 2>/dev/null | awk '{print substr($1,1,1)}' || true)"
progress_before="$(cat "${STATE_DIR}/last_progress" 2>/dev/null || true)"
sleep 4
progress_after="$(cat "${STATE_DIR}/last_progress" 2>/dev/null || true)"

if [[ "${unit_state}" == "active" ]] && [[ "${process_state}" == "T" ]] && [[ -n "${progress_before}" ]] && [[ "${progress_before}" == "${progress_after}" ]]; then
    echo "CHALLENGE READY: incident reproduced and validation passed."
    echo "The deployment worker is present, the unit is active, and indexing progress is stalled."
else
    echo "VALIDATION MISMATCH: the resulting system differs from the expected incident state."
    echo "unit_state=${unit_state:-unknown} process_state=${process_state:-unknown}"
    echo "progress_before=${progress_before:-missing}"
    echo "progress_after=${progress_after:-missing}"
    exit 1
fi
