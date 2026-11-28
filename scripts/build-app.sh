#!/usr/bin/env bash
# Build dist/Underlid.app (universal: Apple silicon and Intel, ad-hoc signed) and the release zip
# dist/Underlid-<version>.zip with its SHA-256 file.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source-path=SCRIPTDIR/..
source ./version.env

name=Underlid
bundle_id=io.github.espenjd.underlid
dist=dist
app="$dist/$name.app"
arch_flags=(--arch arm64 --arch x86_64)

swift build -c release "${arch_flags[@]}"
# --show-bin-path only prints the path and does not build, so it must come second.
bin_dir=$(swift build -c release "${arch_flags[@]}" --show-bin-path)

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 0755 "$bin_dir/$name" "$app/Contents/MacOS/$name"
for arch in arm64 x86_64; do
  lipo "$app/Contents/MacOS/$name" -verify_arch "$arch"
done
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"

cat >"$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleDisplayName</key><string>$name</string>
  <key>CFBundleExecutable</key><string>$name</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>$bundle_id</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>$name</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$MARKETING_VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>Copyright © 2026 EspenJD. MIT License.</string>
</dict>
</plist>
PLIST
plutil -lint "$app/Contents/Info.plist" >/dev/null

# Ad-hoc signature: no Apple Developer ID, so no notarization (see README, "First launch").
xattr -cr "$app"
codesign --force --sign - "$app"
codesign --verify --strict "$app"

zip="$dist/$name-$MARKETING_VERSION.zip"
rm -f "$zip" "$zip.sha256"
ditto -c -k --norsrc --keepParent "$app" "$zip"
(cd "$dist" && shasum -a 256 "$(basename "$zip")" >"$(basename "$zip").sha256")
echo "Built $app ($MARKETING_VERSION, build $BUILD_NUMBER) and $zip"
