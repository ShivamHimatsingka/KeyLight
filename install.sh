#!/bin/zsh
# Builds KeyLight.app into ~/Applications and starts it at login via launchd.
# Run with --uninstall to remove everything.
set -euo pipefail
cd "${0:A:h}"

APP="$HOME/Applications/KeyLight.app"
LABEL="local.keylight"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true

if [[ "${1:-}" == "--uninstall" ]]; then
  rm -rf "$APP" "$PLIST"
  echo "KeyLight removed. (You can also delete it from System Settings → Privacy & Security → Accessibility.)"
  exit 0
fi

mkdir -p "$APP/Contents/MacOS" "$HOME/Library/LaunchAgents"
clang -Os -Wall -framework ApplicationServices -framework CoreFoundation -o "$APP/Contents/MacOS/KeyLight" keylight.c

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$LABEL</string>
  <key>CFBundleName</key><string>KeyLight</string>
  <key>CFBundleExecutable</key><string>KeyLight</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSUIElement</key><true/>
</dict></plist>
EOF
codesign --force --sign - --identifier "$LABEL" "$APP"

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
echo "If prompted, enable KeyLight in System Settings → Privacy & Security → Accessibility."
