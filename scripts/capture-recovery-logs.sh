#!/system/bin/sh
# Continuously capture OrangeFox recovery logs until Ctrl+C (SIGINT) or SIGTERM.
# Usage: sh capture-recovery-logs.sh [writable-storage-base]
# Example: sh /sdcard/capture-recovery-logs.sh /sdcard

set -u

STAMP="$(date '+%Y%m%d-%H%M%S' 2>/dev/null)"
[ -n "$STAMP" ] || STAMP="capture-$$"
BASE="${1:-/sdcard}"
OUT_DIR="${BASE%/}/OrangeFox-bootlog-${STAMP}"

if ! mkdir -p "$OUT_DIR" 2>/dev/null; then
    BASE=/tmp
    OUT_DIR="${BASE}/OrangeFox-bootlog-${STAMP}"
    mkdir -p "$OUT_DIR" || {
        echo "ERROR: cannot create a log directory on storage or /tmp" >&2
        exit 1
    }
    echo "WARNING: requested storage was unavailable; logs are in volatile /tmp." >&2
fi

PIDS=""
STOPPING=0

stop_capture() {
    [ "$STOPPING" -eq 1 ] && return
    STOPPING=1
    trap '' INT TERM
    echo "Stopping capture at $(date '+%Y-%m-%dT%H:%M:%S%z' 2>/dev/null)" >> "$OUT_DIR/session.txt"
    for pid in $PIDS; do
        kill "$pid" 2>/dev/null || true
    done
    for pid in $PIDS; do
        wait "$pid" 2>/dev/null || true
    done
    dmesg > "$OUT_DIR/dmesg-final.txt" 2>&1 || true
    sync 2>/dev/null || true
    echo "Logs saved in: $OUT_DIR"
    exit 0
}
trap stop_capture INT TERM

{
    echo "OrangeFox recovery log capture"
    echo "Started: $(date '+%Y-%m-%dT%H:%M:%S%z' 2>/dev/null)"
    echo "Output: $OUT_DIR"
    echo "Stop with Ctrl+C."
    echo
    echo "--- uptime ---"
    cat /proc/uptime 2>/dev/null || true
    echo "--- properties ---"
    getprop 2>/dev/null || true
    echo "--- kernel command line ---"
    cat /proc/cmdline 2>/dev/null || true
    echo "--- mounts ---"
    cat /proc/mounts 2>/dev/null || true
    echo "--- memory ---"
    cat /proc/meminfo 2>/dev/null || true
    echo "--- storage ---"
    df -h 2>/dev/null || df 2>/dev/null || true
    echo "--- pstore, if available ---"
    for f in /sys/fs/pstore/console-ramoops /sys/fs/pstore/console-ramoops-0 /sys/fs/pstore/pmsg-ramoops-0; do
        if [ -r "$f" ]; then
            echo "### $f"
            cat "$f"
        fi
    done
} > "$OUT_DIR/session.txt" 2>&1

dmesg > "$OUT_DIR/dmesg-at-start.txt" 2>&1 || true

# Kernel messages retain their kernel monotonic timestamps in dmesg output.
(
    dmesg -w 2>> "$OUT_DIR/capture-errors.txt"
) >> "$OUT_DIR/dmesg-live.txt" 2>&1 &
PIDS="$PIDS $!"

# Android logcat's epoch format provides wall-clock timestamps per record.
if command -v logcat >/dev/null 2>&1; then
    ( logcat -b all -v epoch 2>> "$OUT_DIR/capture-errors.txt" ) \
        >> "$OUT_DIR/logcat-live.txt" 2>&1 &
    PIDS="$PIDS $!"
else
    echo "logcat not available in this recovery build" >> "$OUT_DIR/capture-errors.txt"
fi

# Preserve the recovery log present at startup, then follow appended lines.
if [ -r /tmp/recovery.log ]; then
    cat /tmp/recovery.log > "$OUT_DIR/recovery-log-at-start.txt" 2>&1 || true
    ( tail -n 0 -f /tmp/recovery.log 2>> "$OUT_DIR/capture-errors.txt" ) \
        >> "$OUT_DIR/recovery-log-live.txt" 2>&1 &
    PIDS="$PIDS $!"
else
    echo "/tmp/recovery.log was not present at capture start" >> "$OUT_DIR/capture-errors.txt"
fi

# Sample boot uptime and resource/mount state periodically while capturing.
(
    while :; do
        {
            echo "=== $(date '+%Y-%m-%dT%H:%M:%S%z' 2>/dev/null) ==="
            printf 'uptime: '
            cat /proc/uptime 2>/dev/null || true
            echo "-- memory --"
            grep -E '^(MemTotal|MemFree|MemAvailable|Buffers|Cached|SwapTotal|SwapFree):' /proc/meminfo 2>/dev/null || true
            echo "-- mounts --"
            cat /proc/mounts 2>/dev/null || true
            echo "-- disk --"
            df -h 2>/dev/null || df 2>/dev/null || true
            echo "-- processes --"
            ps 2>/dev/null || true
        } >> "$OUT_DIR/system-samples.txt"
        sleep 15
    done
) &
PIDS="$PIDS $!"

echo "Capturing OrangeFox logs to: $OUT_DIR"
echo "Files: dmesg-at-start.txt, dmesg-live.txt, logcat-live.txt, recovery-log-at-start.txt, recovery-log-live.txt, system-samples.txt"
echo "Press Ctrl+C to stop and flush the logs."

# Stay in the foreground until interrupted; collectors run in the background.
while :; do
    sleep 60
    for pid in $PIDS; do
        if ! kill -0 "$pid" 2>/dev/null; then
            echo "Collector PID $pid exited at $(date '+%Y-%m-%dT%H:%M:%S%z' 2>/dev/null); inspect capture-errors.txt" >> "$OUT_DIR/session.txt"
        fi
    done
done
