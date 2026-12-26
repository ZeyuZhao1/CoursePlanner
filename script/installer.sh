#!/usr/bin/env bash
# Build a native Installer distribution without install scripts or network downloads.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="${1:?app bundle required}"
VERSION="${2:?version required}"
ID="${3:?bundle ID required}"
PKGID="$ID.application"
STAGE="$(mktemp -d "$ROOT/.build/installer.XXXXXX")"
mkdir -p "$STAGE/payload" "$ROOT/outputs"
FINAL="$ROOT/outputs/CoursePlanner-$VERSION.pkg"
codesign --verify --deep --strict "$APP"
test "$(plutil -extract CFBundleIdentifier raw "$APP/Contents/Info.plist")" = "$ID"
test "$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")" = "$VERSION"
# Never relocate the app into an old development copy identified by Launch Services.
ditto "$APP" "$STAGE/payload/CoursePlanner.app"
pkgbuild --analyze --root "$STAGE/payload" "$STAGE/components.plist"
plutil -replace '0.BundleIsRelocatable' -bool false "$STAGE/components.plist"
plutil -replace '0.BundleOverwriteAction' -string upgrade "$STAGE/components.plist"
pkgbuild --root "$STAGE/payload" --component-plist "$STAGE/components.plist" \
  --identifier "$PKGID" --version "$VERSION" --install-location /Applications --ownership recommended "$STAGE/Planner.pkg"
cat > "$STAGE/Distribution.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>排课助手 $VERSION</title>
  <welcome file="Welcome.txt" mime-type="text/plain"/>
  <conclusion file="Conclusion.txt" mime-type="text/plain"/>
  <options customize="never" require-scripts="false" hostArchitectures="arm64"/>
  <domains enable_anywhere="false" enable_localSystem="true" enable_currentUserHome="true"/>
  <volume-check>
    <allowed-os-versions><os-version min="26.0"/></allowed-os-versions>
  </volume-check>
  <choices-outline><line choice="planner"/></choices-outline>
  <choice id="planner" title="排课助手" visible="false"><pkg-ref id="$PKGID"/></choice>
  <pkg-ref id="$PKGID" version="$VERSION" onConclusion="none">Planner.pkg</pkg-ref>
</installer-gui-script>
XML
productbuild --distribution "$STAGE/Distribution.xml" --resources "$ROOT/Installer/Resources" \
  --package-path "$STAGE" "$STAGE/Product.pkg"

# productbuild may record the build user's name and UID on Bom and Payload.
# Repack the unsigned outer container only. Keep the inner payload compressed
# exactly once so Installer can stream it, and never touch the signed app.
pkgutil --expand "$STAGE/Product.pkg" "$STAGE/flat"
(
  cd "$STAGE/flat"
  /usr/bin/xar --distribution --compression=none -cf "$STAGE/Release.pkg" Distribution Resources Planner.pkg
)
# Fail closed if the outer archive still contains builder-specific properties.
/usr/bin/xar --dump-toc="$STAGE/toc.xml" -f "$STAGE/Release.pkg"
if grep -Eq '<(user|group|uid|gid|ea)([ >])' "$STAGE/toc.xml"; then
  echo "Unexpected owner or extended metadata in the distribution package" >&2
  exit 1
fi
pkgutil --expand-full "$STAGE/Release.pkg" "$STAGE/inspect"
EXTRACTED="$STAGE/inspect/Planner.pkg/Payload/CoursePlanner.app"
codesign --verify --deep --strict "$EXTRACTED"
test "$(find "$EXTRACTED/Contents/Resources" -type f -print)" = "$EXTRACTED/Contents/Resources/Planner.icns"
test "$(plutil -extract CFBundleIdentifier raw "$EXTRACTED/Contents/Info.plist")" = "$ID"
test "$(plutil -extract CFBundleShortVersionString raw "$EXTRACTED/Contents/Info.plist")" = "$VERSION"
cmp "$EXTRACTED/Contents/MacOS/CoursePlanner" "$APP/Contents/MacOS/CoursePlanner"
mv "$STAGE/Release.pkg" "$FINAL"
/usr/sbin/installer -dominfo -pkg "$FINAL"
echo "已生成 $FINAL"
