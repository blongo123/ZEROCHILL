#!/usr/bin/env bash
set -euo pipefail

# Builds an unsigned ZEROCHILL.ipa on macOS with Xcode 16 or newer.
# Usage: ios/scripts/build-unsigned-ipa.sh [output-ipa]
# Default output: ios/build/ZEROCHILL.ipa

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
PROJECT="$IOS_DIR/ZEROCHILL.xcodeproj"
SCHEME="ZEROCHILL"
BUILD_DIR="$IOS_DIR/build"
ARCHIVE="$BUILD_DIR/ZEROCHILL.xcarchive"
STAGING="$BUILD_DIR/ipa-staging"
OUTPUT="${1:-$BUILD_DIR/ZEROCHILL.ipa}"

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "error: xcodebuild not found. Run this script on macOS with Xcode 16 or newer." >&2
  exit 1
fi

mkdir -p "$BUILD_DIR"
rm -rf "$ARCHIVE" "$STAGING" "$OUTPUT"

echo "==> Archiving $SCHEME (Release, unsigned). The first build resolves Swift packages and needs internet."
xcodebuild archive \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE" \
  -derivedDataPath "$BUILD_DIR/DerivedData" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGN_ENTITLEMENTS="" \
  DEVELOPMENT_TEAM=""

APP="$ARCHIVE/Products/Applications/ZEROCHILL.app"
if [ ! -d "$APP" ]; then
  echo "error: $APP was not produced. Check the xcodebuild output above." >&2
  exit 1
fi

echo "==> Packaging Payload/ZEROCHILL.app into $OUTPUT"
mkdir -p "$STAGING/Payload"
cp -R "$APP" "$STAGING/Payload/"
(cd "$STAGING" && /usr/bin/zip -qry "$OUTPUT" Payload)
rm -rf "$STAGING"

echo "==> Done"
ls -lh "$OUTPUT"
shasum -a 256 "$OUTPUT"
