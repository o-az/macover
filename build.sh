#!/usr/bin/env bash

set -euo pipefail

cd "$(dirname "$0")"

BOLD='\033[1;97m'
CYAN='\033[1;96m'
RESET='\033[0m'
OSC8_PREFIX='\033]8;;'
OSC8_SUFFIX=$'\033\\'
OSC8_END=$'\033]8;;\033\\'

APP_NAME="Macover"
BUILD_DIR="build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
APP_BUNDLE_ABS="$PWD/$APP_BUNDLE"

link_text() {
    local target="$1"
    local label="$2"
    if [[ "${CI:-}" == "true" ]]; then
        printf '%s' "$label"
    else
        printf '%b%s%b%s%b' "$OSC8_PREFIX" "$target" "$OSC8_SUFFIX" "$label" "$OSC8_END"
    fi
}

echo "🔨 Building $APP_NAME..."

mkdir -p "$BUILD_DIR"

# Compile main app
echo "  Compiling $APP_NAME..."
if [[ "${CI:-}" == "true" ]]; then
    SWIFTC=(xcrun swiftc)
else
    SWIFTC=(/usr/bin/swiftc)
fi
"${SWIFTC[@]}" \
    -swift-version 6 \
    -target arm64-apple-macosx14.0 \
    -parse-as-library \
    -o "$BUILD_DIR/$APP_NAME" \
    Sources/*.swift \
    -framework AppKit \
    -framework SwiftUI \
    -framework UniformTypeIdentifiers \
    -O

# Create app bundle
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"
cp "$BUILD_DIR/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/"
cp Resources/Info.plist "$APP_BUNDLE/Contents/"

# Ad-hoc code sign
codesign --force --deep --sign - "$APP_BUNDLE"

APP_LINK=$(link_text "file://$APP_BUNDLE_ABS" "$APP_BUNDLE")

printf '\n⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹\n'
printf '%b✅ Built: %s%b\n\n' "$BOLD" "$APP_LINK" "$RESET"
printf 'To run:\n\n'
printf '%bopen %s%b\n\n' "$CYAN" "$APP_LINK" "$RESET"
printf 'To install:\n\n'
printf '%bcp -R %s /Applications/%b\n' "$CYAN" "$APP_LINK" "$RESET"
printf '⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹⊹\n\n'
