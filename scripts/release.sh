#!/bin/sh
# Builds Multiplexer Links.app for Apple silicon and Intel, signs it with your Developer ID, has Apple
# notarize it, and puts the zip and its checksum in dist/. Needs Xcode and a notary profile, saved once
# with: xcrun notarytool store-credentials PROFILE
#
#   scripts/release.sh
#
# Then publish it, and copy dist/multiplexer-links.rb into the Homebrew tap:
#
#   gh release create vVERSION dist/*.zip dist/*.sha256 --title "Multiplexer Links VERSION" --notes "..."

set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
. "$ROOT/scripts/app.sh"
IDENTITY="${MULTIPLEXER_LINKS_IDENTITY:-Developer ID Application}"
PROFILE="${MULTIPLEXER_LINKS_NOTARY_PROFILE:-visor-notary}"
DIST="$ROOT/dist"
ZIP="Multiplexer-Links-$VERSION.zip"

TMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/multiplexer-links.XXXXXX")
trap 'rm -rf "$TMP_DIR"' EXIT INT TERM
build_app "$TMP_DIR" --arch arm64 --arch x86_64
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$BUILD_APP"
codesign --verify --strict "$BUILD_APP"

ditto -c -k --keepParent "$BUILD_APP" "$TMP_DIR/$ZIP"
xcrun notarytool submit "$TMP_DIR/$ZIP" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$BUILD_APP"
spctl -a -vv "$BUILD_APP"

rm -rf "$DIST"
mkdir -p "$DIST"
# Zip it again, now that Apple's approval is stapled to the app.
ditto -c -k --keepParent "$BUILD_APP" "$DIST/$ZIP"
cd "$DIST"
shasum -a 256 "$ZIP" >"$ZIP.sha256"

cat >multiplexer-links.rb <<EOF
cask "multiplexer-links" do
  version "$VERSION"
  sha256 "$(cut -d ' ' -f 1 "$ZIP.sha256")"

  url "https://github.com/ChadLefort/multiplexer-links/releases/download/v#{version}/Multiplexer-Links-#{version}.zip"
  name "Multiplexer Links"
  desc "Opens links to files in Neovim, in your terminal multiplexer"
  homepage "https://github.com/ChadLefort/multiplexer-links"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sonoma

  app "$APP_NAME"

  uninstall quit: "$BUNDLE_ID"

  zap trash: [
    "~/.config/multiplexer-links",
    "~/Library/Caches/Multiplexer Links",
  ]
end
EOF

printf '%s\n' "Built $DIST/$ZIP"
