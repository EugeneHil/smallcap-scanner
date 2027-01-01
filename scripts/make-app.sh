#!/bin/zsh
# Builds the release binary and wraps it into "SmallCap Scanner.app"
# (no icon), ready to be copied into /Applications (design §13). It is signed
# with the Apple Development identity when the keychain holds one — a stable
# identity, so the Keychain lets the app read the stored cookie without a
# prompt on each rebuild — and ad-hoc otherwise.
#
# Usage: scripts/make-app.sh
#   SCANNER_E2E=1     also compile the offline e2e harness into the bundle
#                     (what scripts/e2e-test.sh launches); the normal build
#                     leaves it out and checks that it is absent

set -euo pipefail

APP_NAME="SmallCap Scanner"
EXECUTABLE="SmallCapScanner"
RESOURCE_BUNDLE="SmallCapScanner_SmallCapScannerCore.bundle"
VERSION="0.1.0"

cd "$(dirname "$0")/.."

flags=()
if [[ -n "${SCANNER_E2E:-}" ]]; then
  echo "building with the e2e harness (-D SCANNER_E2E)"
  flags=(-Xswiftc -DSCANNER_E2E)
fi
swift build -c release $flags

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
if [[ -z "${SCANNER_E2E:-}" ]]; then
  if strings "$BINARY" | grep -q "e2eReportPath"; then
    echo "error: the e2e harness is compiled into the release binary" >&2
    exit 1
  fi
  echo "e2e harness: absent"
fi
plutil -lint "$CONTENTS/Info.plist"
test -d "$CONTENTS/Resources/$RESOURCE_BUNDLE" && echo "resource bundle: present"
find "$CONTENTS/Resources/$RESOURCE_BUNDLE" -name "Localizable.strings" -o -name "Localizable.loctable" | head -2
echo "done: $APP_DIR"
