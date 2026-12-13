#!/bin/sh
# build-release-arm64-dmg.sh — build a Release arm64 NeoNoto.app and package it into a DMG.
#
# Usage:
#   ./scripts/build-release-arm64-dmg.sh [output_dir]
#
# Output:
#   <output_dir>/NeoNoto-<version>-arm64.dmg  (default output_dir: ./dist)
set -eu

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="${1:-${ROOT_DIR}/dist}"
DERIVED_DATA="${TMPDIR:-/tmp}/NeoNotoReleaseDerivedData"
STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/neonoto-dmg-staging.XXXXXX")"

cleanup() {
	rm -rf "$STAGING_DIR"
}
trap cleanup EXIT

if [ -z "${DEVELOPER_DIR:-}" ] && [ -d "/Applications/Xcode.app/Contents/Developer" ]; then
	export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi

echo "Building NeoNoto (Release, arm64)..."
xcodebuild \
	-project "${ROOT_DIR}/NeoNoto.xcodeproj" \
	-scheme "NeoNoto" \
	-configuration Release \
	-derivedDataPath "$DERIVED_DATA" \
	ARCHS=arm64 \
	ONLY_ACTIVE_ARCH=NO \
	build

APP_PATH="${DERIVED_DATA}/Build/Products/Release/NeoNoto.app"
if [ ! -d "$APP_PATH" ]; then
	echo "error: expected app bundle at ${APP_PATH}" >&2
	exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "${APP_PATH}/Contents/Info.plist" 2>/dev/null || echo "1.0.0")"
mkdir -p "$OUT_DIR"
DMG_PATH="${OUT_DIR}/NeoNoto-${VERSION}-arm64.dmg"
rm -f "$DMG_PATH"

echo "Staging DMG contents..."
cp -R "$APP_PATH" "${STAGING_DIR}/NeoNoto.app"
ln -s /Applications "${STAGING_DIR}/Applications"

echo "Creating ${DMG_PATH}..."
hdiutil create \
	-volname "NeoNoto ${VERSION}" \
	-srcfolder "$STAGING_DIR" \
	-ov \
	-format UDZO \
	"$DMG_PATH"

SHA256="$(shasum -a 256 "$DMG_PATH" | awk '{print $1}')"
echo "Done: ${DMG_PATH}"
echo "SHA-256: ${SHA256}"
