#!/usr/bin/env bash
set -Eeuo pipefail

# Controlled performance incident generator for a disposable Ubuntu Server VM.
# Creates a temporary systemd service with four persistent CPU-bound workers.
# It does not alter user data, networking, storage, or boot configuration.

SERVICE_NAME="performance-lab.service"
UNIT_PATH="/etc/systemd/system/${SERVICE_NAME}"
WORKER_PATH="/usr/local/sbin/performance-lab-workers"

if [[ "${EUID}" -ne 0 ]]; then
    echo "[ERROR] Run this script with sudo."
    exit 1
fi

if ! command -v systemctl >/dev/null 2>&1 || ! systemctl is-system-running >/dev/null 2>&1; then
    echo "[ERROR] systemd does not appear to be running. No changes made."
    exit 1
fi

if [[ -e "${UNIT_PATH}" || -e "${WORKER_PATH}" ]]; then
    echo "[ERROR] A previous performance-lab artifact already exists. Refusing to overwrite it."
    exit 1
fi

cleanup_on_failure() {
    local status=$?
    if [[ ${status} -ne 0 ]]; then
        systemctl stop "${SERVICE_NAME}" >/dev/null 2>&1 || true
        rm -f "${UNIT_PATH}" "${WORKER_PATH}"
        systemctl daemon-reload >/dev/null 2>&1 || true
    fi
    exit "${status}"
}
trap cleanup_on_failure EXIT

cat > "${WORKER_PATH}" <<'WORKERS'
#!/usr/bin/env bash
set -Eeuo pipefail

# Four persistent workers with a distinctive argv marker for reliable validation.
for worker in 1 2 3 4; do
    bash -c '
        worker_id="$1"
        while :; do
            printf "%s-performance-lab-payload" "$worker_id" | sha256sum >/dev/null
        done
    ' performance-lab-worker "${worker}" &
done

wait
WORKERS
chmod 0755 "${WORKER_PATH}"

cat > "${UNIT_PATH}" <<UNIT
[Unit]
Description=Temporary performance troubleshooting lab workload
After=multi-user.target

[Service]
Type=simple
ExecStart=${WORKER_PATH}
Restart=always
RestartSec=2
Nice=0

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl start "${SERVICE_NAME}"
sleep 4

active="$(systemctl is-active "${SERVICE_NAME}" || true)"
worker_count="$(pgrep -fc 'performance-lab-worker' || true)"
worker_count="${worker_count:-0}"

if [[ "${active}" == "active" && "${worker_count}" -ge 4 ]]; then
    echo "[READY] Performance incident created successfully."
    echo "Service state: ${active}"
    echo "Detected CPU worker processes: ${worker_count}"
    echo
    echo "The VM is ready for troubleshooting."
    trap - EXIT
    exit 0
fi

echo "[MISMATCH] The generated state differs from the expected incident."
echo "Service state: ${active}"
echo "Detected CPU worker processes: ${worker_count}"
exit 1
