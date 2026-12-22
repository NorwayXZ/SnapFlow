#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_BUNDLE="/Applications/SnapFlow.app"
EXECUTABLE_NAME="SnapFlow"
ICON_SRC="$PROJECT_DIR/Resources/AppIcon.icns"

echo "[1/5] Building release binary..."
cd "$PROJECT_DIR"
swift build -c release

BIN_PATH="$PROJECT_DIR/.build/release/$EXECUTABLE_NAME"
if [[ ! -x "$BIN_PATH" ]]; then
  echo "ERROR: Built binary not found at $BIN_PATH"
  exit 1
fi

echo "[2/5] Stopping existing SnapFlow / legacy SnapTranslate if running..."
pkill -x "$EXECUTABLE_NAME" 2>/dev/null || true
pkill -x "SnapTranslate" 2>/dev/null || true
sleep 0.3

echo "[3/5] Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$EXECUTABLE_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$EXECUTABLE_NAME"

if [[ -f "$ICON_SRC" ]]; then
  cp "$ICON_SRC" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

cat > "$APP_BUNDLE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>SnapFlow</string>
    <key>CFBundleExecutable</key>
    <string>SnapFlow</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.norwayx.snapflow</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>SnapFlow</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>SnapFlow 需要录屏权限以实现区域截图、滚动长截图、屏幕取色与离线文字识别。</string>
</dict>
</plist>
PLIST

printf "APPL????" > "$APP_BUNDLE/Contents/PkgInfo"

echo "[4/5] Signing $APP_BUNDLE..."
if codesign --force --deep --sign "Local Code Sign" "$APP_BUNDLE" 2>/dev/null; then
  echo "Signed with identity: Local Code Sign"
else
  echo "Fallback to ad-hoc codesign (-)"
  codesign --force --deep --sign - "$APP_BUNDLE"
fi

echo "[5/5] Linking workspace shortcut..."
rm -f "$PROJECT_DIR/SnapTranslate.app"
ln -sfn "$APP_BUNDLE" "$PROJECT_DIR/SnapFlow.app"

echo "Done: $APP_BUNDLE"
