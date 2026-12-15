#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$PWD"
FOX_DIR="$ROOT/OrangeFox/fox_${MANIFEST_BRANCH:-12.1}"
DEVICE_TREE="${DEVICE_TREE:-https://gitlab.com/OrangeFox/device/miatoll.git}"
DEVICE_TREE_BRANCH="${DEVICE_TREE_BRANCH:-fox_12.1}"
DEVICE_PATH="${DEVICE_PATH:-device/xiaomi/miatoll}"
DEVICE_NAME="${DEVICE_NAME:-miatoll}"
FIX_SHA="fd98f33a722bd0bd52034f170bb91e2862654d6b"
FIX_REMOTE="https://gitlab.com/OrangeFox/bootable/Recovery.git"
LOG="$ROOT/recovery_build.log"
exec > >(tee -a "$LOG") 2>&1
trap 'rc=$?; echo "Recovery job failed at line ${LINENO} (exit ${rc})"; df -h /; exit "$rc"' ERR

echo "Building OrangeFox ${MANIFEST_BRANCH:-12.1} for $DEVICE_NAME"
df -h /
sudo apt-get update -qq
sudo apt-get install -y -qq aria2 ccache python3 git-lfs
sudo apt-get clean
sudo rm -rf /var/lib/apt/lists/*
df -h /

# OrangeFox build environment setup (same upstream helper used by the GHA job).
mkdir -p "$ROOT/OrangeFox"
cd "$ROOT/OrangeFox"
for try in 1 2 3; do
  if git clone --depth 1 --branch master https://gitlab.com/OrangeFox/misc/scripts.git build-scripts; then break; fi
  rm -rf build-scripts
  [ "$try" -lt 3 ] || { echo 'Unable to fetch OrangeFox build scripts'; exit 1; }
  sleep $((try * 10))
done
[ -f build-scripts/setup/android_build_env.sh ]
sudo bash -x build-scripts/setup/android_build_env.sh
rm -rf build-scripts
sudo apt-get clean
sudo rm -rf /var/lib/apt/lists/*

# Fetch manifest and cap each attempt to leave time for the compilation phase.
for try in 1 2 3; do
  if git clone --depth 1 --branch master https://gitlab.com/OrangeFox/sync.git sync; then break; fi
  rm -rf sync
  [ "$try" -lt 3 ] || { echo 'Unable to fetch OrangeFox sync helper'; exit 1; }
  sleep $((try * 10))
done
mkdir -p "$FOX_DIR"
cd "$ROOT/OrangeFox/sync"
git config --global user.name "CircleCI"
git config --global user.email "circleci@users.noreply.github.com"
sync_rc=1
for attempt in 1 2; do
  timeout --foreground --signal=TERM --kill-after=30 12m ./orangefox_sync.sh --branch "${MANIFEST_BRANCH:-12.1}" --path "$FOX_DIR" 2>&1 | tee -a "$ROOT/manifest_sync.log"
  sync_rc=${PIPESTATUS[0]}
  [ "$sync_rc" -eq 0 ] && break
  df -h /
  tail -n 50 "$ROOT/manifest_sync.log" || true
done
[ "$sync_rc" -eq 0 ] || { echo "Manifest sync failed ($sync_rc)"; exit "$sync_rc"; }

cd "$FOX_DIR"
git clone --depth 1 --branch "$DEVICE_TREE_BRANCH" "$DEVICE_TREE" "$DEVICE_PATH"
TREE="$FOX_DIR/$DEVICE_PATH"
PRE="$TREE/prebuilt/fbev2"
[ -s "$ROOT/kernel_out/Image.gz-dtb" ] || { echo 'Kernel artifact not present from preceding job'; exit 1; }
[ -d "$PRE" ] || { echo "Expected kernel prebuilt folder missing: $PRE"; exit 1; }
cp -fv "$ROOT/kernel_out/Image.gz-dtb" "$PRE/Image.gz-dtb"
if [ -d "$TREE/prebuilt/fbev2/dtbs" ]; then echo 'Keeping device-tree dtbs with new Image.gz-dtb'; fi

# Apply the same keyboard hardware-control fix as the existing GHA build.
cd "$FOX_DIR/bootable/recovery"
F=gui/pages.cpp
if ! grep -q 'NotifyTouch(TOUCH_START, centerX, centerY)' "$F"; then
  git remote add fix "$FIX_REMOTE" 2>/dev/null || true
  set +e
  git fetch --no-tags fix "$FIX_SHA" && git cherry-pick -x "$FIX_SHA"
  rc=$?
  set -e
  if [ "$rc" -ne 0 ]; then
    git cherry-pick --abort 2>/dev/null || true
    git checkout -- . 2>/dev/null || true
    python3 - <<'PY'
import re, sys
p='gui/pages.cpp'; s=open(p).read()
fn=re.search(r'void\s+Page::SelectFocusedElement\s*\(\s*bool\s+longPressed\s*\)\s*\{',s)
if not fn: sys.exit('SelectFocusedElement not found')
tail=s[fn.end():]; m=re.search(r'\n([ \t]*)if\s*\(\s*longPressed\s*\)',tail)
if not m: sys.exit("anchor 'if (longPressed)' not found")
i=m.group(1)
b=("\n"+i+"GUIKeyboard* keyboard = dynamic_cast<GUIKeyboard*>(focusedElement);\n"+i+"if (keyboard) {\n"+i+"\tfocusedElement->NotifyTouch(TOUCH_START, centerX, centerY);\n"+i+"\tif (longPressed)\n"+i+"\t\tfocusedElement->NotifyTouch(TOUCH_HOLD, centerX, centerY);\n"+i+"\telse\n"+i+"\t\tfocusedElement->NotifyTouch(TOUCH_RELEASE, centerX, centerY);\n"+i+"\treturn;\n"+i+"}\n")
pos=fn.end()+m.start(); open(p,'w').write(s[:pos]+b+s[pos:])
PY
  fi
fi
grep -q 'NotifyTouch(TOUCH_START, centerX, centerY)' "$F"

cd "$FOX_DIR"
source build/envsetup.sh
export ALLOW_MISSING_DEPENDENCIES=true USE_CCACHE=1 CCACHE_EXEC="$(command -v ccache)" CCACHE_DIR="$HOME/.ccache"
ccache --set-config=max_size=2G
ccache --set-config=compression=true
ccache --set-config=sloppiness=include_file_mtime,time_macros
ccache -z
lunch "twrp_${DEVICE_NAME}-eng" || lunch "fox_${DEVICE_NAME}-eng"
# Keep parallelism low for the small hosted worker; CircleCI may enforce a
# one-hour job ceiling on free plans, so this is an experimental first attempt.
set +e
mka -j2 adbd recoveryimage 2>&1 | tee "$ROOT/build.log"
rc=${PIPESTATUS[0]}
set -e
[ "$rc" -eq 0 ] || exit "$rc"

OUT="$FOX_DIR/out/target/product/$DEVICE_NAME"
mkdir -p "$ROOT/artifacts"
for f in "$OUT"/OrangeFox*.img "$OUT"/OrangeFox*.zip "$OUT"/recovery.img; do [ -f "$f" ] && cp -v "$f" "$ROOT/artifacts/"; done
cp -v "$ROOT/build.log" "$ROOT/artifacts/" || true
cp -v "$ROOT/manifest_sync.log" "$ROOT/artifacts/" || true
ccache -s | tee "$ROOT/artifacts/ccache-stats.txt"
[ -n "$(find "$ROOT/artifacts" -maxdepth 1 -type f ! -name '*.log' -print -quit)" ] || { echo 'No recovery image artifact produced'; exit 1; }

echo 'Build passed output checks; cleaning source trees before artifact upload.'
rm -rf "$FOX_DIR" "$ROOT/OrangeFox" "$ROOT/kernel_out"
sudo apt-get clean
sudo rm -rf /var/lib/apt/lists/*
df -h /
