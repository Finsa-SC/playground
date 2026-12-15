#!/usr/bin/env bash
#
# Filesystem troubleshooting lab: isolated ext4 space-exhaustion scenario.
# All changes are confined to:
#   /var/lib/filesystem-lab.img
#   /srv/app-data
#
# If setup or validation fails, the script rolls back only resources
# created by this run.

set -Eeuo pipefail

IMAGE="/var/lib/filesystem-lab.img"
MOUNTPOINT="/srv/app-data"
SIZE="256M"

image_created=0
mountpoint_created=0
mounted=0
keep_lab=0

rollback() {
    local failed=0

    echo "[ROLLBACK] Removing resources created by this run..."

    if (( mounted )) && mountpoint -q "$MOUNTPOINT"; then
        if ! umount "$MOUNTPOINT"; then
            echo "[ROLLBACK ERROR] Could not unmount $MOUNTPOINT"
            failed=1
        fi
    fi

    if (( image_created )); then
        if mountpoint -q "$MOUNTPOINT"; then
            echo "[ROLLBACK ERROR] Image is still mounted; refusing to remove it."
            failed=1
        else
            rm -f -- "$IMAGE" || failed=1
        fi
    fi

    if (( mountpoint_created )) && ! mountpoint -q "$MOUNTPOINT"; then
        rmdir "$MOUNTPOINT" 2>/dev/null || true
    fi

    if (( failed )); then
        echo "[ROLLBACK INCOMPLETE] Manual cleanup may be required."
        return 1
    fi

    echo "[ROLLBACK] Created resources removed."
    return 0
}

finish() {
    local rc=$?
    trap - EXIT

    if (( rc != 0 )) && (( ! keep_lab )); then
        rollback || true
    fi

    exit "$rc"
}
trap finish EXIT

fail() {
    echo "[ERROR] $*" >&2
    exit 1
}

if (( EUID != 0 )); then
    fail "Run with sudo: sudo ./script.sh"
fi

for cmd in truncate mkfs.ext4 mount umount mountpoint dd df awk; do
    command -v "$cmd" >/dev/null 2>&1 || fail "Required command not found: $cmd"
done

if [[ -e "$IMAGE" ]]; then
    fail "$IMAGE already exists. Refusing to overwrite it."
fi

if mountpoint -q "$MOUNTPOINT"; then
    fail "$MOUNTPOINT is already a mountpoint. Refusing to touch it."
fi

if [[ -e "$MOUNTPOINT" ]] && [[ -n "$(find "$MOUNTPOINT" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]]; then
    fail "$MOUNTPOINT is not empty. Refusing to use it."
fi

if [[ ! -d "$MOUNTPOINT" ]]; then
    mkdir -p "$MOUNTPOINT" || fail "Could not create mountpoint."
    mountpoint_created=1
fi

truncate -s "$SIZE" "$IMAGE" || fail "Could not create filesystem image."
image_created=1

mkfs.ext4 -F -m 0 "$IMAGE" >/dev/null || fail "Could not format filesystem image."

mount -o loop "$IMAGE" "$MOUNTPOINT" || fail "Could not mount filesystem image."
mounted=1

echo "[INFO] Filling the isolated filesystem..."

# ENOSPC is expected here, so handle dd's non-zero exit explicitly.
dd if=/dev/zero of="$MOUNTPOINT/fill.bin" bs=1M conv=fsync status=none \
    2>/dev/null || true

echo
echo "===== VALIDATION ====="
df -h "$MOUNTPOINT"

# Accept a small range rather than requiring an exact percentage.
# The intended condition is: filesystem nearly full AND a 1 MiB write fails.
usage_ok=0
if df -P -B1 "$MOUNTPOINT" | awk '
    NR == 2 {
        size = $2 + 0
        used = $3 + 0
        if (size > 0 && used / size >= 0.90) exit 0
        exit 1
    }
'; then
    usage_ok=1
fi

write_ok=0
if dd if=/dev/zero of="$MOUNTPOINT/.validation-probe" \
      bs=1M count=1 conv=fsync status=none 2>/dev/null; then
    write_ok=1
fi
rm -f "$MOUNTPOINT/.validation-probe" 2>/dev/null || true

if (( usage_ok == 1 && write_ok == 0 )); then
    keep_lab=1
    echo "[SUCCESS] Filesystem is sufficiently full and a 1 MiB write fails."
    echo "[SUCCESS] Problem is ready to be repaired."
    exit 0
fi

echo "[MISMATCH] The intended failure condition was not reproduced."
echo "[MISMATCH] Usage threshold reached: $usage_ok"
echo "[MISMATCH] 1 MiB write succeeded: $write_ok"
echo "[MISMATCH] Rolling back this run."
exit 2
