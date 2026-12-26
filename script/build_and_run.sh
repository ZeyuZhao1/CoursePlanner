#!/usr/bin/env bash
set -euo pipefail
MODE="${1:-run}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
NAME="CoursePlanner"
VERSION="4.1.0"
BUILD_NUMBER=410
APP="$ROOT/.build/local-app/$NAME.app"
EXECUTABLE="CoursePlanner"
ID="app.local.CoursePlanner"
CONFIG="${CONFIGURATION:-debug}"
case "$MODE" in
  run|--debug|debug|--logs|logs|--telemetry|telemetry|--verify|verify|--preview|--package) ;;
  *) echo "Usage: $0 [run|--debug|--logs|--telemetry|--verify|--preview|--package]"; exit 2;;
esac
if [[ "$MODE" == "--debug" || "$MODE" == "debug" ]]; then CONFIG=debug; fi
if [[ "$MODE" == "--package" ]]; then
  CONFIG=release
  APP="$ROOT/.build/package-app/$NAME.app"
elif [[ "$MODE" == "--preview" ]]; then
  CONFIG=debug
  NAME="CoursePlanner Preview"
  ID="$ID.Preview"
  APP="$ROOT/.build/preview-app/$NAME.app"
fi
BIN="$APP/Contents/MacOS/$EXECUTABLE"
stop_local_app() {
  local pid
  while read -r pid; do
    if [[ "$(ps -p "$pid" -o command=)" == "$BIN"* ]]; then kill -TERM "$pid" || true; fi
  done < <(pgrep -x "$EXECUTABLE" || true)
}
stop_local_app
swift build --configuration "$CONFIG"
BUILD="$(swift build --configuration "$CONFIG" --show-bin-path)"
mkdir -p "$(dirname "$APP")" .build/Planner.iconset
if [[ ! -f .build/Planner.icns || script/Icon.swift -nt .build/Planner.icns ]]; then
  swiftc script/Icon.swift -o .build/draw-planner-icon
  .build/draw-planner-icon .build/Planner.iconset
  /usr/bin/iconutil -c icns .build/Planner.iconset -o .build/Planner.icns
fi
STAGE="$(mktemp -d "$ROOT/.build/stage.XXXXXX")"
BUNDLE="$STAGE/$NAME.app"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources/zh-Hans.lproj"
cp "$BUILD/$EXECUTABLE" "$BUNDLE/Contents/MacOS/$EXECUTABLE"
cp .build/Planner.icns "$BUNDLE/Contents/Resources/"
cat > "$BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>$EXECUTABLE</string>
  <key>CFBundleIdentifier</key><string>$ID</string>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleIconFile</key><string>Planner.icns</string>
  <key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
  <key>CFBundleLocalizations</key><array><string>zh-Hans</string></array>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.education</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
plutil -lint "$BUNDLE/Contents/Info.plist"
if [[ "$MODE" == "--package" ]]; then
  # Swift's debug map can contain absolute source and build paths.
  /usr/bin/xcrun strip -S "$BUNDLE/Contents/MacOS/$EXECUTABLE"
fi
codesign --force --options runtime --sign - --timestamp=none "$BUNDLE"
codesign --verify --deep --strict "$BUNDLE"
if [[ -e "$APP" ]]; then
  test "$(plutil -extract CFBundleIdentifier raw "$APP/Contents/Info.plist")" = "$ID"
  mv "$APP" "$STAGE/previous-build"
fi
mv "$BUNDLE" "$APP"
open_app() { /usr/bin/open -n "$APP"; }
case "$MODE" in
  --preview) /usr/bin/open -n "$APP" --args --preview-session ;;
  --package)
    "$ROOT/script/installer.sh" "$APP" "$VERSION" "$ID"
    ;;
  --verify|verify) open_app; sleep 2; pgrep -x "$EXECUTABLE" >/dev/null ;;
  --debug|debug) lldb -- "$BIN" ;;
  --logs|logs) open_app; /usr/bin/log stream --info --style compact --predicate "process == \"$EXECUTABLE\"" ;;
  --telemetry|telemetry) open_app; /usr/bin/log stream --info --style compact --predicate "subsystem == \"$ID\"" ;;
  *) open_app ;;
esac
