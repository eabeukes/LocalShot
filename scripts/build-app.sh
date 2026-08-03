#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
CONFIGURATION="${1:-release}"
ARCH="arm64"
OUTPUT_APP="$ROOT/build/Localshot.app"
ZIP="$ROOT/build/Localshot-arm64.zip"
STAGING="$(mktemp -d "${TMPDIR:-/private/tmp}/localshot-app.XXXXXX")"
APP="$STAGING/Localshot.app"
CONTENTS="$APP/Contents"
SIGNING_IDENTITY="${LOCALSHOT_SIGNING_IDENTITY:--}"
trap 'rm -rf "$STAGING"' EXIT

if [[ "$(xcode-select -p)" == "/Library/Developer/CommandLineTools" && -d "/Library/Developer/CommandLineTools/SDKs/MacOSX14.5.sdk" ]]; then
    export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX14.5.sdk"
fi
export CLANG_MODULE_CACHE_PATH="${TMPDIR:-/tmp}/localshot-clang-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="${TMPDIR:-/tmp}/localshot-swiftpm-cache"

swift build --disable-sandbox --package-path "$ROOT" -c "$CONFIGURATION" --arch "$ARCH"
"$ROOT/.build/$ARCH-apple-macosx/$CONFIGURATION/Localshot" --self-test
"$ROOT/.build/$ARCH-apple-macosx/$CONFIGURATION/Localshot" --overlay-smoke-test

rm -rf "$OUTPUT_APP"
rm -f "$ZIP"
mkdir -p "$ROOT/build"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$ROOT/.build/$ARCH-apple-macosx/$CONFIGURATION/Localshot" "$CONTENTS/MacOS/Localshot"
cp "$ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"
chmod +x "$CONTENTS/MacOS/Localshot"

xattr -cr "$APP"
codesign --force --deep --sign "$SIGNING_IDENTITY" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

(
    cd "$STAGING"
    zip -qry -X "$ZIP" "${APP:t}"
)
ditto --noextattr --noqtn "$APP" "$OUTPUT_APP"
xattr -d com.apple.FinderInfo "$OUTPUT_APP" 2>/dev/null || true

if [[ "$SIGNING_IDENTITY" == "-" ]]; then
    echo "Note: ad-hoc signed. Set LOCALSHOT_SIGNING_IDENTITY to a stable certificate for persistent Screen Recording permission across rebuilds."
fi
echo "$OUTPUT_APP"
echo "$ZIP"
