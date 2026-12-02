#!/bin/zsh
# KeyLight installer.
#
#   ./install.sh               install (uses a prebuilt KeyLight.app next to this
#                              script if there is one, otherwise builds from source)
#   ./install.sh --uninstall   remove KeyLight and its login item
#   ./install.sh --package     build a universal release zip into dist/
set -euo pipefail
cd "${0:A:h}"

VERSION="1.0.0"
LABEL="local.keylight"
APP="$HOME/Applications/KeyLight.app"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

# Build a universal (Apple silicon + Intel), ad-hoc signed KeyLight.app at $1.
build_app() {
  local dest="$1"
  rm -rf "$dest"
  mkdir -p "$dest/Contents/MacOS"
  clang -Os -Wall -arch arm64 -arch x86_64 -mmacosx-version-min=11.0 \
    -framework ApplicationServices -framework CoreFoundation \
    -o "$dest/Contents/MacOS/KeyLight" keylight.c
  cat > "$dest/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$LABEL</string>
  <key>CFBundleName</key><string>KeyLight</string>
  <key>CFBundleExecutable</key><string>KeyLight</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>11.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
EOF
  codesign --force --sign - --identifier "$LABEL" "$dest"
}

if [[ "${1:-}" == "--package" ]]; then
  stage="dist/KeyLight-$VERSION"
  rm -rf dist && mkdir -p "$stage"
  build_app "$stage/KeyLight.app"
  cp install.sh README.md LICENSE "$stage/"
  (cd dist && ditto -c -k --norsrc --noextattr --keepParent "KeyLight-$VERSION" "KeyLight-$VERSION.zip")
  echo "Built dist/KeyLight-$VERSION.zip"
  exit 0
fi

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true

if [[ "${1:-}" == "--uninstall" ]]; then
  rm -rf "$APP" "$PLIST"
  echo "KeyLight removed. You can also delete its entry in System Settings → Privacy & Security → Accessibility."
  exit 0
fi

mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents"
if [[ -d KeyLight.app ]]; then
  echo "Installing prebuilt KeyLight.app…"
  rm -rf "$APP"
  ditto KeyLight.app "$APP"
  xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true
else
  echo "Building KeyLight from source…"
  build_app "$APP"
fi

cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$APP/Contents/MacOS/KeyLight</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ProcessType</key><string>Interactive</string>
  <key>StandardErrorPath</key><string>/tmp/keylight.log</string>
</dict></plist>
EOF

launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "KeyLight installed and running."
echo "Now enable KeyLight in System Settings → Privacy & Security → Accessibility."
open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility" 2>/dev/null || true
