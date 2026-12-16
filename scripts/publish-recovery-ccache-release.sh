#!/usr/bin/env bash
set -Eeuo pipefail

: "${RECOVERY_CCACHE_DIR:?RECOVERY_CCACHE_DIR is required}"
: "${CCACHE_RELEASE_TAG:?CCACHE_RELEASE_TAG is required}"
: "${CACHE_SOURCE_RUN_ID:?CACHE_SOURCE_RUN_ID is required}"
: "${GH_TOKEN:?GH_TOKEN is required for publishing the fallback release asset}"

if [ ! -d "${RECOVERY_CCACHE_DIR}" ]; then
  echo "::error::Recovery ccache directory is missing: ${RECOVERY_CCACHE_DIR}"
  exit 1
fi

cache_bytes="$(du -sb "${RECOVERY_CCACHE_DIR}" | awk '{print $1}')"
if [ "${cache_bytes:-0}" -le 0 ]; then
  echo "::error::Recovery ccache directory is empty; refusing to publish an empty backup."
  exit 1
fi

archive_dir="${RUNNER_TEMP:-/tmp}"
archive="${archive_dir}/recovery-ccache.tar"
source_marker="${archive_dir}/recovery-ccache-source-run.txt"
free_bytes="$(df -PB1 --output=avail "${archive_dir}" | tail -n1 | tr -dc '0-9')"
free_bytes="${free_bytes:-0}"
reserve_bytes=$((128 * 1024 * 1024))
if [ "$free_bytes" -lt $((cache_bytes + reserve_bytes)) ]; then
  echo "::error::Not enough temp disk to package ccache safely (cache=${cache_bytes} bytes, free=${free_bytes} bytes)."
  exit 1
fi

rm -f "$archive" "$source_marker"
tar -cf "$archive" -C "${RECOVERY_CCACHE_DIR}" .
archive_bytes="$(stat -c '%s' "$archive")"
if [ "$archive_bytes" -ge 2147483648 ]; then
  echo "::error::Release fallback archive is at least 2 GiB and exceeds GitHub's per-asset limit."
  exit 1
fi
printf '%s\n' "$CACHE_SOURCE_RUN_ID" > "$source_marker"

title="Recovery ccache backup (${DEVICE_NAME:-miatoll}/${MANIFEST_BRANCH:-16.0})"
notes="Emergency recovery ccache backup. Source workflow run: ${CACHE_SOURCE_RUN_ID}. This is a reusable compiler cache, not a recovery image."
if gh release view "$CCACHE_RELEASE_TAG" >/dev/null 2>&1; then
  gh release upload "$CCACHE_RELEASE_TAG" "$archive" "$source_marker" --clobber
else
  gh release create "$CCACHE_RELEASE_TAG" "$archive" "$source_marker" \
    --title "$title" --notes "$notes" --prerelease --target "${GITHUB_SHA:?GITHUB_SHA is required}"
fi

echo "Published release-asset ccache fallback for source run ${CACHE_SOURCE_RUN_ID} (${archive_bytes} bytes)."
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    echo "### 🗄️ Recovery ccache release fallback saved"
    echo "- Source run: \`${CACHE_SOURCE_RUN_ID}\`"
    echo "- Release tag: \`${CCACHE_RELEASE_TAG}\`"
    echo "- Archive size: ${archive_bytes} bytes"
  } >> "$GITHUB_STEP_SUMMARY"
fi
rm -f "$archive" "$source_marker"
