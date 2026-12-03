#!/bin/sh
# Builds Multiplexer Links.app, installs it in ~/Applications and registers it
# for multiplexer-links:// URLs. Pass --associate-files to also make it the
# default app for source files, which then open in Neovim in your multiplexer.

set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
APP_NAME="Multiplexer Links.app"
APP_ROOT="${MULTIPLEXER_LINKS_APP_DIR:-$HOME/Applications}"
APP_PATH="$APP_ROOT/$APP_NAME"
BUNDLE_ID="dev.visor.multiplexer-links"
CONFIG="$HOME/.config/multiplexer-links/config.json"
EXTENSIONS="ts tsx js jsx mjs cjs json jsonc yaml yml toml md mdx css scss sass less html htm xml sh bash zsh py rb go rs lua vue svelte"
CUSTOM_EXTENSIONS="jsx cjs jsonc mdx scss sass less vue svelte"
CONTENT_TYPES="com.microsoft.typescript com.netscape.javascript-source net.daringfireball.markdown org.golang.go-script org.lua.lua-source org.rust-lang.rust-script public.bash-script public.css public.html public.json public.mpeg-2-transport-stream public.python-script public.ruby-script public.shell-script public.toml public.xml public.yaml public.zsh-script"

swift build --package-path "$ROOT" -c release --product MultiplexerLinks

TMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/multiplexer-links.XXXXXX")
trap 'rm -rf "$TMP_DIR"' EXIT INT TERM
BUILD_APP="$TMP_DIR/$APP_NAME"
ICONSET="$TMP_DIR/AppIcon.iconset"
mkdir -p "$BUILD_APP/Contents/MacOS" "$BUILD_APP/Contents/Resources" "$ICONSET"
cp "$(swift build --package-path "$ROOT" -c release --show-bin-path)/MultiplexerLinks" "$BUILD_APP/Contents/MacOS/MultiplexerLinks"

for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$ROOT/Resources/AppIcon.png" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" "$ROOT/Resources/AppIcon.png" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$BUILD_APP/Contents/Resources/AppIcon.icns"

BUNDLE_ID="$BUNDLE_ID" EXTENSIONS="$EXTENSIONS" CUSTOM_EXTENSIONS="$CUSTOM_EXTENSIONS" \
  CONTENT_TYPES="$CONTENT_TYPES" PLIST="$BUILD_APP/Contents/Info.plist" /usr/bin/python3 <<'PY'
import os
import plistlib

bundle_id = os.environ["BUNDLE_ID"]
custom = os.environ["CUSTOM_EXTENSIONS"].split()
plist = {
    "CFBundleIdentifier": bundle_id,
    "CFBundleName": "Multiplexer Links",
    "CFBundleDisplayName": "Multiplexer Links",
    "CFBundleExecutable": "MultiplexerLinks",
    "CFBundlePackageType": "APPL",
    "CFBundleShortVersionString": "0.1.0",
    "CFBundleVersion": "1",
    "CFBundleIconFile": "AppIcon.icns",
    "LSMinimumSystemVersion": "14.0",
    "LSUIElement": True,
    "CFBundleURLTypes": [{"CFBundleURLName": "Multiplexer Links", "CFBundleURLSchemes": ["multiplexer-links"]}],
    "CFBundleDocumentTypes": [
        {
            "CFBundleTypeName": "Developer source file",
            "CFBundleTypeExtensions": os.environ["EXTENSIONS"].split(),
            "CFBundleTypeRole": "Editor",
            "LSHandlerRank": "Alternate",
            "LSItemContentTypes": [
                *os.environ["CONTENT_TYPES"].split(),
                *(f"{bundle_id}.source.{extension}" for extension in custom),
            ],
        }
    ],
    "UTExportedTypeDeclarations": [
        {
            "UTTypeConformsTo": ["public.source-code", "public.text"],
            "UTTypeDescription": f"{extension.upper()} source file",
            "UTTypeIdentifier": f"{bundle_id}.source.{extension}",
            "UTTypeTagSpecification": {"public.filename-extension": [extension]},
        }
        for extension in custom
    ],
}
with open(os.environ["PLIST"], "wb") as file:
    plistlib.dump(plist, file)
PY

codesign --force --deep --sign - "$BUILD_APP" >/dev/null
mkdir -p "$APP_ROOT"
rm -rf "$APP_PATH"
mv "$BUILD_APP" "$APP_PATH"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_PATH"

if [ ! -f "$CONFIG" ]; then
  mkdir -p "$(dirname "$CONFIG")"
  printf '%s\n' '{' '  "multiplexer": "auto",' '  "remoteHosts": {}' '}' > "$CONFIG"
fi

ASSOCIATE_FILES=0
[ "${1:-}" = "--associate-files" ] && ASSOCIATE_FILES=1

# Point the URL scheme, and optionally source files, at the app.
DOMAIN="com.apple.LaunchServices/com.apple.launchservices.secure"
PREFERENCES="$TMP_DIR/launchservices.plist"
defaults export "$DOMAIN" "$PREFERENCES" >/dev/null
BUNDLE_ID="$BUNDLE_ID" CONTENT_TYPES="$CONTENT_TYPES" CUSTOM_EXTENSIONS="$CUSTOM_EXTENSIONS" \
  ASSOCIATE_FILES="$ASSOCIATE_FILES" PREFERENCES="$PREFERENCES" /usr/bin/python3 <<'PY'
import os
import plistlib

path = os.environ["PREFERENCES"]
bundle_id = os.environ["BUNDLE_ID"]
with open(path, "rb") as file:
    preferences = plistlib.load(file)

handlers = preferences.setdefault("LSHandlers", [])

def handler_for(key, value):
    for handler in handlers:
        if handler.get(key) == value:
            return handler
    handler = {key: value}
    handlers.append(handler)
    return handler

handler_for("LSHandlerURLScheme", "multiplexer-links")["LSHandlerRoleAll"] = bundle_id

if os.environ["ASSOCIATE_FILES"] == "1":
    content_types = set(os.environ["CONTENT_TYPES"].split())
    content_types.update(f"{bundle_id}.source.{extension}" for extension in os.environ["CUSTOM_EXTENSIONS"].split())
    for content_type in content_types:
        handler = handler_for("LSHandlerContentType", content_type)
        handler["LSHandlerRoleAll"] = bundle_id
        handler["LSHandlerRoleEditor"] = bundle_id
        handler.pop("LSHandlerModificationDate", None)
        handler.pop("LSHandlerPreferredVersions", None)

with open(path, "wb") as file:
    plistlib.dump(preferences, file)
PY
defaults import "$DOMAIN" "$PREFERENCES" >/dev/null
killall cfprefsd lsd 2>/dev/null || true
# Restarting lsd can drop the fresh registration, so register again.
sleep 1
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_PATH"

printf '%s\n' "Installed $APP_PATH"
