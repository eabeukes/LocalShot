#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
CONFIGURATION="${1:-release}"
ARCH="arm64"
BUILD_PRODUCTS="$ROOT/.build/$ARCH-apple-macosx/$CONFIGURATION"
OUTPUT_APP="$ROOT/build/Localshot.app"
ZIP="$ROOT/build/Localshot-arm64.zip"
STAGING="$(mktemp -d "${TMPDIR:-/private/tmp}/localshot-app.XXXXXX")"
APP="$STAGING/Localshot.app"
CONTENTS="$APP/Contents"
SIGNING_IDENTITY="${LOCALSHOT_SIGNING_IDENTITY:--}"
SPARKLE_PUBLIC_KEY="${LOCALSHOT_SPARKLE_PUBLIC_KEY:-}"
REQUIRE_SPARKLE_KEY="${LOCALSHOT_REQUIRE_SPARKLE_KEY:-0}"
trap 'rm -rf "$STAGING"' EXIT

if [[ "$(xcode-select -p)" == "/Library/Developer/CommandLineTools" && -d "/Library/Developer/CommandLineTools/SDKs/MacOSX14.5.sdk" ]]; then
    export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX14.5.sdk"
fi
export CLANG_MODULE_CACHE_PATH="${TMPDIR:-/tmp}/localshot-clang-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="${TMPDIR:-/tmp}/localshot-swiftpm-cache"

swift build --disable-sandbox --package-path "$ROOT" -c "$CONFIGURATION" --arch "$ARCH"
"$BUILD_PRODUCTS/Localshot" --self-test
"$BUILD_PRODUCTS/Localshot" --overlay-smoke-test

rm -rf "$OUTPUT_APP"
rm -f "$ZIP"
mkdir -p "$ROOT/build"
mkdir -p "$CONTENTS/Frameworks" "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$BUILD_PRODUCTS/Localshot" "$CONTENTS/MacOS/Localshot"
cp "$ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"
cp "$ROOT/.build/artifacts/sparkle/Sparkle/LICENSE" "$CONTENTS/Resources/Sparkle-LICENSE"
ditto "$BUILD_PRODUCTS/Sparkle.framework" "$CONTENTS/Frameworks/Sparkle.framework"
chmod +x "$CONTENTS/MacOS/Localshot"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$CONTENTS/MacOS/Localshot"

if [[ -n "$SPARKLE_PUBLIC_KEY" ]]; then
    /usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string $SPARKLE_PUBLIC_KEY" "$CONTENTS/Info.plist"
elif [[ "$REQUIRE_SPARKLE_KEY" == "1" ]]; then
    echo "LOCALSHOT_SPARKLE_PUBLIC_KEY is required for release builds." >&2
    exit 1
fi

xattr -cr "$APP"
if [[ "$SIGNING_IDENTITY" != "-" ]]; then
    SPARKLE="$CONTENTS/Frameworks/Sparkle.framework"
    codesign --force --sign "$SIGNING_IDENTITY" --options runtime --timestamp \
        "$SPARKLE/Versions/B/XPCServices/Installer.xpc"
    codesign --force --sign "$SIGNING_IDENTITY" --options runtime --timestamp \
        --preserve-metadata=entitlements \
        "$SPARKLE/Versions/B/XPCServices/Downloader.xpc"
    codesign --force --sign "$SIGNING_IDENTITY" --options runtime --timestamp \
        "$SPARKLE/Versions/B/Autoupdate"
    codesign --force --sign "$SIGNING_IDENTITY" --options runtime --timestamp \
        "$SPARKLE/Versions/B/Updater.app"
    codesign --force --sign "$SIGNING_IDENTITY" --options runtime --timestamp "$SPARKLE"
    codesign --force --sign "$SIGNING_IDENTITY" --options runtime --timestamp "$APP"
else
    codesign --force --sign - "$APP"
fi
codesign --verify --deep --strict --verbose=2 "$APP"

ditto --noextattr --noqtn "$APP" "$OUTPUT_APP"
xattr -d com.apple.FinderInfo "$OUTPUT_APP" 2>/dev/null || true
ditto --norsrc --noextattr --noacl -c -k --keepParent "$OUTPUT_APP" "$ZIP"

if [[ "$SIGNING_IDENTITY" == "-" ]]; then
    echo "Note: ad-hoc signed. Set LOCALSHOT_SIGNING_IDENTITY to a stable certificate for persistent Screen Recording permission across rebuilds."
fi
echo "$OUTPUT_APP"
echo "$ZIP"
