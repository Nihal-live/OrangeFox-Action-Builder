#!/sbin/sh
# Capture OrangeFox touchscreen diagnostics to /sdcard1 (external SD) and sample touch events.

PATH=/sbin:/system/bin:/system/xbin:/vendor/bin:$PATH
export PATH

STAMP=$(date '+%Y%m%d-%H%M%S' 2>/dev/null)
[ -n "$STAMP" ] || STAMP=unknown-time
OUT="/sdcard1/orangefox-touch-$STAMP"

if ! mkdir -p "$OUT" 2>/dev/null || ! : > "$OUT/.write-test" 2>/dev/null; then
    echo "Cannot write to /sdcard1. Mount the external SD card in OrangeFox, then retry."
    exit 1
fi
rm -f "$OUT/.write-test"

capture() {
    name=$1
    shift
    if command -v "$1" >/dev/null 2>&1; then
        "$@" > "$OUT/$name" 2>&1
        rc=$?
        if [ "$rc" -ne 0 ]; then
            echo "Command exited with status $rc: $*" >> "$OUT/$name"
        fi
    else
        echo "Required command not found: $1" > "$OUT/$name"
    fi
}

capture time.txt date
capture kernel-version.txt sh -c 'uname -a; cat /proc/version; echo; getprop ro.orangefox.kernel; getprop ro.build.version.incremental'
capture input-devices.txt getevent -lp
capture dmesg-before.txt dmesg

if ! command -v getevent >/dev/null 2>&1; then
    echo "getevent is missing; saved the other diagnostics to $OUT"
    exit 1
fi

getevent -lt > "$OUT/touch-events.txt" 2>&1 &
EVENT_PID=$!
echo "Touch event capture is running for 20 seconds. Tap and slowly swipe the screen now."
sleep 20
kill "$EVENT_PID" 2>/dev/null
wait "$EVENT_PID" 2>/dev/null
capture dmesg-after.txt dmesg

rm -f "$OUT/.write-test"
echo "Capture complete: $OUT"
echo "Files: kernel-version.txt, input-devices.txt, touch-events.txt, dmesg-before.txt, dmesg-after.txt"
