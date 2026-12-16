#!/usr/bin/env bash
# Give OrangeFox/TWRP theme glyphs a soft, circular modern backdrop while
# preserving the upstream icon artwork, filenames, and source image dimensions.
set -Eeuo pipefail

THEME_ROOT=${1:?Usage: round-recovery-icons.sh <bootable/recovery/gui/theme>}
command -v convert >/dev/null 2>&1 || {
  echo "::error::ImageMagick 'convert' is required to apply the rounded recovery icon style"
  exit 1
}

# Keep this allowlist to actual glyph assets. Do not alter logos, button
# backgrounds, progress bars, sliders, or animated progress frames.
ICON_NAMES=(
  back backspace console cursor enter fab_selectfolder file folder home
  kb_arrow_down kb_arrow_left kb_arrow_right kb_arrow_up kb_hide kb_show
  shift shift_fill shift_terminal shift_terminal_fill
  sort_asc sort_desc
  tab_display tab_general tab_language tab_timezone tab_vibration
  unlock_icon
)

changed=0
for image_dir in "$THEME_ROOT"/*/images; do
  [[ -d "$image_dir" ]] || continue
  for name in "${ICON_NAMES[@]}"; do
    image="$image_dir/$name.png"
    [[ -s "$image" ]] || continue
    dimensions=$(convert "$image" -format '%w %h' info:)
    read -r width height <<< "$dimensions"
    diameter=$(( width < height ? width : height ))
    [[ "$diameter" -ge 32 ]] || continue
    # Use a rounded cyan tile with enough breathing room for the original glyph.
    icon_limit=$(( diameter * 42 / 100 ))
    radius=$(( diameter * 43 / 100 ))
    cx=$(( width / 2 )); cy=$(( height / 2 ))
    temp="${image}.rounded.tmp.png"
    convert -size "${width}x${height}" xc:none \
      -fill '#B3E5FC' -draw "circle ${cx},${cy} $((cx + radius)),${cy}" \
      \( "$image" -trim +repage -resize "${icon_limit}x${icon_limit}" \) \
      -gravity center -compose over -composite "$temp"
    mv "$temp" "$image"
    changed=$((changed + 1))
  done
done

if [[ "$changed" -eq 0 ]]; then
  echo "::error::No supported recovery theme icon PNGs found under $THEME_ROOT"
  exit 1
fi
echo "Applied rounded icon treatment to $changed theme images across available layouts and densities."
