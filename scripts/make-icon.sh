#!/usr/bin/env bash
# Render assets/AppIcon.svg to Resources/AppIcon.icns and docs/images/icon.png.
# Needs Google Chrome (headless) for the SVG; the generated files are committed, so a normal build
# does not run this.
set -euo pipefail
cd "$(dirname "$0")/.."

chrome="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
[[ -x "$chrome" ]] || { echo "Google Chrome not found; set CHROME=/path/to/chrome" >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

cat >"$work/icon.html" <<HTML
<html><body style="margin:0;background:transparent">
<img src="file://$PWD/assets/AppIcon.svg" width="1024" height="1024" style="display:block">
</body></html>
HTML
"$chrome" --headless=new --disable-gpu --hide-scrollbars --default-background-color=00000000 \
  --window-size=1024,1024 --screenshot="$work/icon1024.png" "file://$work/icon.html" 2>/dev/null

iconset="$work/AppIcon.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$work/icon1024.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" "$work/icon1024.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
mkdir -p Resources docs/images
iconutil -c icns "$iconset" -o Resources/AppIcon.icns
sips -z 512 512 "$work/icon1024.png" --out docs/images/icon.png >/dev/null
echo "Wrote Resources/AppIcon.icns and docs/images/icon.png"
