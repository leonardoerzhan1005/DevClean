#!/bin/bash
# Builds DevClean.app, a ready-to-run bundle.
#
#   ./Scripts/build-app.sh                          for this Mac's processor
#   ARCHS="arm64 x86_64" ./Scripts/build-app.sh     universal build
#   SIGN_ID="Developer ID Application: …" …         sign with a certificate
#   BUILD_DIR=… VERSION=1.1.0                       output folder and version
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CONFIG="${1:-release}"
BUILD_DIR="${BUILD_DIR:-$ROOT/build}"
ARCHS="${ARCHS:-$(uname -m)}"
VERSION="${VERSION:-1.1.0}"
SIGN_ID="${SIGN_ID:--}"
APP="$BUILD_DIR/DevClean.app"

BINS=()
for ARCH in $ARCHS; do
    echo "▸ Compiling ($CONFIG, $ARCH)…"
    # One folder per processor: in a shared one the second build overwrites the first.
    OPTS=(-c "$CONFIG" --triple "$ARCH-apple-macosx14.0" --scratch-path "$ROOT/.build/$ARCH"
          -Xswiftc -file-prefix-map -Xswiftc "$ROOT=.")
    swift build "${OPTS[@]}" --product DevClean
    BINS+=("$(swift build "${OPTS[@]}" --show-bin-path)/DevClean")
done

echo "▸ Drawing the icon…"
mkdir -p "$BUILD_DIR"
swift "$ROOT/Scripts/make-icon.swift" "$BUILD_DIR" >/dev/null || echo "  (icon skipped)"

echo "▸ Assembling the bundle…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "${BINS[@]}" -output "$APP/Contents/MacOS/DevClean"
# Debug tables keep the build machine's paths; a release does not need them.
strip -S -x "$APP/Contents/MacOS/DevClean"
[ -f "$BUILD_DIR/AppIcon.icns" ] && cp "$BUILD_DIR/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>                 <string>DevClean</string>
    <key>CFBundleDisplayName</key>          <string>DevClean</string>
    <key>CFBundleExecutable</key>           <string>DevClean</string>
    <key>CFBundleIdentifier</key>           <string>com.devclean.app</string>
    <key>CFBundlePackageType</key>          <string>APPL</string>
    <key>CFBundleDevelopmentRegion</key>    <string>en</string>
    <key>CFBundleShortVersionString</key>   <string>$VERSION</string>
    <key>CFBundleVersion</key>              <string>1</string>
    <key>CFBundleIconFile</key>             <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>       <string>14.0</string>
    <key>LSApplicationCategoryType</key>    <string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key>      <true/>
    <key>NSPrincipalClass</key>             <string>NSApplication</string>
    <key>NSHumanReadableCopyright</key>     <string>© 2026 DevClean</string>
</dict>
</plist>
PLIST

if [ "$SIGN_ID" = "-" ]; then
    echo "▸ Signing (ad-hoc)…"
    codesign --force --sign - --timestamp=none "$APP"
else
    # Hardened Runtime and a timestamp are required for notarization.
    echo "▸ Signing: $SIGN_ID"
    codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP"
fi

echo "✓ Done: $APP"
echo "  Run: open \"$APP\""
