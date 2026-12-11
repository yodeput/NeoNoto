#!/bin/sh
# generate-cask.sh — print a Homebrew cask for a NeoNoto release.
#
# Usage:
#   ./generate-cask.sh <version> [variant]
#
#   <version>   release version without the leading "v", e.g. 1.0.0
#   [variant]   arm64 | intel | universal   (default: universal)
#
# Downloads the DMG from the GitHub Release to compute its sha256, then writes
# the cask to stdout. Redirect to a file to save it:
#
#   ./generate-cask.sh 1.0.0 > Casks/neonoto.rb
#
# To install directly from a generated cask file:
#   brew install --cask ./Casks/neonoto.rb
set -eu

REPO="yodeput/NeoNoto"
OWNER="yodeput"

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
	echo "usage: $0 <version> [arm64|intel|universal]" >&2
	exit 1
fi

VERSION="$1"
VARIANT="${2:-universal}"
case "$VARIANT" in
	arm64|intel|universal) ;;
	*) echo "error: variant must be arm64, intel or universal" >&2; exit 1 ;;
esac

URL="https://github.com/${REPO}/releases/download/v${VERSION}/NeoNoto-${VERSION}-${VARIANT}.dmg"
TMP="$(mktemp -t neonoto-cask).dmg"
trap 'rm -f "$TMP"' EXIT

echo "downloading ${URL} ..." >&2
curl -fsSL -o "$TMP" "$URL"
SHA256="$(shasum -a 256 "$TMP" | awk '{print $1}')"
echo "sha256: ${SHA256}" >&2

cat <<CASK
cask "neonoto" do
  version "${VERSION}"
  sha256 "${SHA256}"

  url "https://github.com/${REPO}/releases/download/v#{version}/NeoNoto-#{version}-${VARIANT}.dmg"
  name "NeoNoto"
  desc "Plain-text editor"
  homepage "https://github.com/${REPO}/"

  livecheck do
    url "https://github.com/${REPO}/releases/latest"
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: :monterey

  app "NeoNoto.app"

  zap trash: [
    "~/Library/Application Support/NeoNoto",
    "~/Library/Preferences/com.neonoto.NeoNoto.plist",
    "~/Library/Saved Application State/com.neonoto.NeoNoto.savedState",
  ]
end
CASK
