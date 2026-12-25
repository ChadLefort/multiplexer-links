#!/bin/sh
# Shared by install.sh and release.sh: the app's name and ID, the files it can open, and build_app.

APP_NAME="Multiplexer Links.app"
BUNDLE_ID="dev.visor.multiplexer-links"
VERSION="0.1.0"
EXTENSIONS="ts tsx js jsx mjs cjs json jsonc yaml yml toml md mdx css scss sass less html htm xml sh bash zsh py rb go rs lua vue svelte"
CUSTOM_EXTENSIONS="jsx cjs jsonc mdx scss sass less vue svelte"
CONTENT_TYPES="com.microsoft.typescript com.netscape.javascript-source net.daringfireball.markdown org.golang.go-script org.lua.lua-source org.rust-lang.rust-script public.bash-script public.css public.html public.json public.mpeg-2-transport-stream public.python-script public.ruby-script public.shell-script public.toml public.xml public.yaml public.zsh-script"

# build_app DIR [swift build options] builds an unsigned "Multiplexer Links.app" in DIR.
build_app() {
  BUILD_APP="$1/$APP_NAME"
  ICONSET="$1/AppIcon.iconset"
  shift

  swift build --package-path "$ROOT" -c release --product MultiplexerLinks "$@"
  mkdir -p "$BUILD_APP/Contents/MacOS" "$BUILD_APP/Contents/Resources" "$ICONSET"
  cp "$(swift build --package-path "$ROOT" -c release --show-bin-path "$@")/MultiplexerLinks" "$BUILD_APP/Contents/MacOS/MultiplexerLinks"

  for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$ROOT/Resources/AppIcon.png" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$ROOT/Resources/AppIcon.png" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$BUILD_APP/Contents/Resources/AppIcon.icns"

  VERSION="$VERSION" BUNDLE_ID="$BUNDLE_ID" EXTENSIONS="$EXTENSIONS" CUSTOM_EXTENSIONS="$CUSTOM_EXTENSIONS" \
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
    "CFBundleShortVersionString": os.environ["VERSION"],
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
  rm -rf "$ICONSET"
}
