#!/bin/zsh
# Builds the release binary and wraps it into "SmallCap Scanner.app"
# (ad-hoc signed, no icon), ready to be copied into /Applications (design §13).
#
# Usage: scripts/make-app.sh

set -euo pipefail

APP_NAME="SmallCap Scanner"
EXECUTABLE="SmallCapScanner"
RESOURCE_BUNDLE="SmallCapScanner_SmallCapScannerCore.bundle"
VERSION="0.1.0"

cd "$(dirname "$0")/.."

swift build -c release

APP_DIR="build/${APP_NAME}.app"
CONTENTS="$APP_DIR/Contents"
rm -rf "$APP_DIR"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"

BINARY=".build/out/Products/Release/$EXECUTABLE"
cp "$BINARY" "$CONTENTS/MacOS/$EXECUTABLE"

# The core's String Catalog resource bundle lands in Contents/Resources; the
# Localization resolver checks main.resourceURL first (design §15).
ditto ".build/out/Products/Release/$RESOURCE_BUNDLE" "$CONTENTS/Resources/$RESOURCE_BUNDLE"

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${EXECUTABLE}</string>
    <key>CFBundleIdentifier</key>
    <string>com.smallcapscanner.app</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>CFBundleDevelopmentRegion</key>
    <string>ru</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>ru</string>
    </array>
</dict>
</plist>
PLIST

# A real signing identity whenever one is in the keychain, ad-hoc otherwise.
# The Keychain ties access to the app's code signature: an ad-hoc one is a bare
# cdhash that changes on every rebuild, so a stored cookie needs a permission
# prompt on each read. A development certificate keeps the identity stable.
IDENTITY=$(security find-identity -v -p codesigning | sed -nE 's/^ *[0-9]+\) ([0-9A-F]+) ".*(Development|Developer ID).*/\1/p' | head -1)
if [[ -n "$IDENTITY" ]]; then
    echo "signing with identity $IDENTITY"
    codesign --force --sign "$IDENTITY" "$APP_DIR"
else
    echo "warning: no code-signing identity found, signing ad-hoc; Keychain will prompt for the cookie" >&2
    codesign --force --sign - "$APP_DIR"
fi

echo "--- verification ---"
codesign --verify --verbose=1 "$APP_DIR"
plutil -lint "$CONTENTS/Info.plist"
test -d "$CONTENTS/Resources/$RESOURCE_BUNDLE" && echo "resource bundle: present"
find "$CONTENTS/Resources/$RESOURCE_BUNDLE" -name "Localizable.strings" -o -name "Localizable.loctable" | head -2
echo "done: $APP_DIR"
