#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="IconSwap"
BUILD_DIR="build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"

echo "🔨 Building $APP_NAME..."

mkdir -p "$BUILD_DIR"

# Compile main app
echo "  Compiling $APP_NAME..."
swiftc \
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

echo "✅ Built: $APP_BUNDLE"
echo ""
echo "To run:     open $APP_BUNDLE"
echo "To install: cp -r $APP_BUNDLE /Applications/"
