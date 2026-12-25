#!/bin/sh
# Builds Multiplexer Links.app, installs it in ~/Applications and registers it
# for multiplexer-links:// URLs. Pass --associate-files to also make it the
# default app for source files, which then open in Neovim in your multiplexer.

set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
. "$ROOT/scripts/app.sh"
APP_ROOT="${MULTIPLEXER_LINKS_APP_DIR:-$HOME/Applications}"
APP_PATH="$APP_ROOT/$APP_NAME"
CONFIG="$HOME/.config/multiplexer-links/config.json"

TMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/multiplexer-links.XXXXXX")
trap 'rm -rf "$TMP_DIR"' EXIT INT TERM
build_app "$TMP_DIR"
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
