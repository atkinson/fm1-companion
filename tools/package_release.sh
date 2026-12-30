#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${1:-}"

if [[ -z "$VERSION" ]]; then
  echo "usage: $0 <marketing-version>   # e.g. 1.1.0" >&2
  exit 2
fi

BUILD_DIR="$ROOT/.build/release-$VERSION"
DIST_DIR="$ROOT/dist"
APP="$BUILD_DIR/Build/Products/Release/FM1Companion.app"
STAGE="$DIST_DIR/FM1Companion-$VERSION"
ZIP="$DIST_DIR/FM1Companion-$VERSION-macOS.zip"

rm -rf "$BUILD_DIR"
xcodebuild \
  -project "$ROOT/FirmwareHub.xcodeproj" \
  -scheme FM1Companion \
  -configuration Release \
  -destination 'platform=macOS' \
  -derivedDataPath "$BUILD_DIR" \
  CODE_SIGNING_ALLOWED=NO \
  build

BUILT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
if [[ "$BUILT_VERSION" != "$VERSION" ]]; then
  echo "App version $BUILT_VERSION does not match requested $VERSION; update MARKETING_VERSION first." >&2
  exit 1
fi

# The release is intentionally ad-hoc signed and not notarized.
SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
codesign --force --sign "$SIGN_IDENTITY" --timestamp=none "$APP/Contents/Resources/m-flasher"
codesign --force --sign "$SIGN_IDENTITY" --identifier local.fm1companion.FM1Companion --timestamp=none "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

mkdir -p "$DIST_DIR"
rm -rf "$STAGE" "$ZIP" "$ZIP.sha256"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/FM1Companion.app"
cp "$ROOT/README.md" "$ROOT/LICENSE" "$ROOT/THIRD_PARTY.md" "$STAGE/"
cp "$ROOT/FirmwareHub/Resources/QUICKSTART.txt" "$STAGE/"
cp "$ROOT/FirmwareHub/Resources/MANUALS-NOTICE.md" "$STAGE/"

COPYFILE_DISABLE=1 ditto -c -k --norsrc --keepParent "$STAGE" "$ZIP"
(
  cd "$DIST_DIR"
  shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256"
)

echo
echo "Release folder: $STAGE"
echo "Release zip:    $ZIP"
cat "$ZIP.sha256"
