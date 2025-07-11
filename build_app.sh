#!/bin/bash

# Build script for EVCCMenuBar.app

set -e

echo "Building EVCCMenuBar..."

# Build the Swift package
swift build -c release

# Create app bundle structure
APP_NAME="EVCCMenuBar"
APP_BUNDLE="${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

# Clean and create directories
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}"
mkdir -p "${RESOURCES_DIR}"

# Copy executable
cp ".build/arm64-apple-macosx/release/${APP_NAME}" "${MACOS_DIR}/"

# Copy Info.plist
cp Info.plist "${CONTENTS_DIR}/"

# Copy icon if it exists
if [ -f "Sources/Resources/evcc_favicon.png" ]; then
    cp "Sources/Resources/evcc_favicon.png" "${RESOURCES_DIR}/"
fi

echo "App bundle created: ${APP_BUNDLE}"
echo "To install: cp -R ${APP_BUNDLE} /Applications/"