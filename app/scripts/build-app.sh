#!/usr/bin/env bash
# Builds Notchpulse.app (universal: Apple Silicon + Intel) into app/dist/.
#
#   ./scripts/build-app.sh            # universal release build, ad-hoc signed
#   ARCHS=arm64 ./scripts/build-app.sh  # Apple Silicon only (faster)
#   SIGN_ID="Developer ID Application: ..." ./scripts/build-app.sh
set -euo pipefail

cd "$(dirname "$0")/.."
APP_NAME="Notchpulse"
DIST="dist"
APP="$DIST/$APP_NAME.app"
ARCHS="${ARCHS:-arm64 x86_64}"
SIGN_ID="${SIGN_ID:--}"

arch_flags=()
for a in $ARCHS; do arch_flags+=(--arch "$a"); done

echo "==> swift build (release, ${ARCHS})"
swift build -c release "${arch_flags[@]}"
BIN_DIR="$(swift build -c release "${arch_flags[@]}" --show-bin-path)"

echo "==> assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"
# Strip any extended attributes picked up during the build so the signature is clean.
xattr -cr "$APP"

echo "==> signing (${SIGN_ID})"
if [ "$SIGN_ID" = "-" ]; then
  # Ad-hoc signature for local use. Hardened runtime is skipped so the
  # app runs without notarization; macOS still asks for each permission.
  codesign --force --sign - --timestamp=none --entitlements Resources/Notchpulse.entitlements "$APP"
else
  codesign --force --options runtime --timestamp --sign "$SIGN_ID" \
    --entitlements Resources/Notchpulse.entitlements "$APP"
fi

echo "==> verifying signature"
codesign --verify --strict --verbose=2 "$APP"
codesign -dv "$APP" 2>&1 | grep -E "Identifier|Signature|Format" || true

echo "==> zipping"
(cd "$DIST" && rm -f "$APP_NAME.zip" && ditto -c -k --keepParent "$APP_NAME.app" "$APP_NAME.zip")
echo "Done: $APP and $DIST/$APP_NAME.zip"
