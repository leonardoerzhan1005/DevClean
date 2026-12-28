#!/bin/bash
# Builds the release disk images: Apple Silicon, Intel and universal.
#
#   ./Scripts/make-dmg.sh                                    without notarization
#   SIGN_ID="Developer ID Application: …" NOTARY_PROFILE=devclean ./Scripts/make-dmg.sh
#
# NOTARY_PROFILE is the profile name from `xcrun notarytool store-credentials`.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export VERSION="${VERSION:-1.1.0}"
export SIGN_ID="${SIGN_ID:--}"
DIST="$ROOT/dist"
mkdir -p "$DIST"

make_dmg() {
    local name="$1" archs="$2"
    local stage="$DIST/stage-$name" dmg="$DIST/DevClean-$VERSION-$name.dmg"
    ARCHS="$archs" BUILD_DIR="$stage/app" "$ROOT/Scripts/build-app.sh"
    mkdir -p "$stage/dmg"
    rm -rf "$stage/dmg/DevClean.app"
    ditto "$stage/app/DevClean.app" "$stage/dmg/DevClean.app"
    ln -sfn /Applications "$stage/dmg/Applications"
    hdiutil create -volname DevClean -srcfolder "$stage/dmg" -fs HFS+ -format UDZO -ov "$dmg" >/dev/null
    if [ "$SIGN_ID" != "-" ]; then
        codesign --force --timestamp --sign "$SIGN_ID" "$dmg"
    fi
    if [ -n "${NOTARY_PROFILE:-}" ]; then
        xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
        xcrun stapler staple "$dmg"
    fi
}

make_dmg apple-silicon "arm64"
make_dmg intel "x86_64"
make_dmg universal "arm64 x86_64"

(cd "$DIST" && shasum -a 256 DevClean-"$VERSION"-*.dmg > SHA256SUMS.txt && cat SHA256SUMS.txt)
