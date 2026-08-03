#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
SOURCE="$ROOT/Resources/AppIcon-source.png"
MASTER="$ROOT/Resources/AppIcon.png"
ICNS="$ROOT/Resources/AppIcon.icns"

SDK="$(xcrun --sdk macosx --show-sdk-path)"
CACHE="${TMPDIR:-/tmp}/localshot-icon-module-cache"
if [[ "$(xcode-select -p)" == "/Library/Developer/CommandLineTools" && -d "/Library/Developer/CommandLineTools/SDKs/MacOSX14.5.sdk" ]]; then
    SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX14.5.sdk"
fi

swiftc -sdk "$SDK" -module-cache-path "$CACHE" "$ROOT/scripts/make-icon.swift" -o "${TMPDIR:-/tmp}/localshot-make-icon"
"${TMPDIR:-/tmp}/localshot-make-icon" "$SOURCE" "$MASTER" "$ICNS"
