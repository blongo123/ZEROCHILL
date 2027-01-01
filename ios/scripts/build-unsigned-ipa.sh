#!/usr/bin/env bash
set -euo pipefail

# Builds an unsigned ZEROCHILL.ipa on macOS with Xcode 16 or newer.
# Usage: ios/scripts/build-unsigned-ipa.sh [output-ipa]
# Default output: ios/build/ZEROCHILL.ipa
#
# xcodebuild output is written to ios/build/xcodebuild.log. On failure the
# compiler errors are printed (and emitted as GitHub annotations when running
# in Actions) so the cause is visible without the full build log.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
PROJECT="$IOS_DIR/ZEROCHILL.xcodeproj"
SCHEME="ZEROCHILL"
BUILD_DIR="$IOS_DIR/build"
ARCHIVE="$BUILD_DIR/ZEROCHILL.xcarchive"
STAGING="$BUILD_DIR/ipa-staging"
OUTPUT="${1:-$BUILD_DIR/ZEROCHILL.ipa}"
LOG="$BUILD_DIR/xcodebuild.log"
# Every build gets a new, higher build number so a new IPA replaces an old install.
BUILD_NUMBER="${BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "error: xcodebuild not found. Run this script on macOS with Xcode 16 or newer." >&2
  exit 1
fi

mkdir -p "$BUILD_DIR"
printf '%s' "$BUILD_NUMBER" > "$BUILD_DIR/build-number.txt"
rm -rf "$ARCHIVE" "$STAGING" "$OUTPUT"

echo "==> Archiving $SCHEME (Release, unsigned, build $BUILD_NUMBER). The first build resolves Swift packages and needs internet."
set +e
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
  DEVELOPMENT_TEAM="" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" >"$LOG" 2>&1
STATUS=$?
set -e

if [ "$STATUS" -ne 0 ]; then
  echo "==> xcodebuild failed (exit $STATUS). Error lines:"
  grep -n -E "error:|fatal error|BUILD FAILED|The following build commands failed" "$LOG" | tail -n 80 || true
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    grep -E "(^|: )(error|fatal error):" "$LOG" | tail -n 40 | while IFS= read -r line; do
      msg="${line//%/%25}"
      msg="${msg//$'\r'/}"
      echo "::error::${msg:0:900}"
    done
  fi
  echo "==> Last lines of the build log:"
  tail -n 40 "$LOG" || true
  exit "$STATUS"
fi

echo "==> xcodebuild succeeded."

APP="$ARCHIVE/Products/Applications/ZEROCHILL.app"
if [ ! -d "$APP" ]; then
  echo "error: $APP was not produced. Check the xcodebuild output above." >&2
  exit 1
fi

echo "==> Packaging Payload/ZEROCHILL.app into $OUTPUT"
mkdir -p "$STAGING/Payload"
cp -R "$APP" "$STAGING/Payload/"
# Keep the Mac zip command: it writes the folder entries that older working
# IPA files have. package_ipa.py then checks the archive layout and app.
(cd "$STAGING" && /usr/bin/zip -qry "$OUTPUT" Payload)
python3 "$SCRIPT_DIR/package_ipa.py" verify "$OUTPUT"
rm -rf "$STAGING"

echo "==> Done (build $BUILD_NUMBER)"
ls -lh "$OUTPUT"
shasum -a 256 "$OUTPUT"
