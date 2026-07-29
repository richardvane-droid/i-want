#!/bin/zsh
set -euo pipefail

PROJECT_ROOT="${0:A:h:h}"
cd "$PROJECT_ROOT"

"$PROJECT_ROOT/Scripts/setup-automation.sh"
swift build -c release --product IWantMenuBar

APP_ROOT="$PROJECT_ROOT/.build/I Want.app"
MACOS_DIR="$APP_ROOT/Contents/MacOS"
RESOURCES_DIR="$APP_ROOT/Contents/Resources"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$PROJECT_ROOT/.build/release/IWantMenuBar" "$MACOS_DIR/IWantMenuBar"
cp "$PROJECT_ROOT/Resources/Info.plist" "$APP_ROOT/Contents/Info.plist"
mkdir -p "$RESOURCES_DIR/Automation"
ditto "$PROJECT_ROOT/Automation" "$RESOURCES_DIR/Automation"
codesign --force --deep --sign - "$APP_ROOT"

echo "已构建：$APP_ROOT"
