#!/bin/zsh
set -euo pipefail

PROJECT_ROOT="${0:A:h:h}"
"$PROJECT_ROOT/Scripts/build-app.sh"

SOURCE_APP="$PROJECT_ROOT/.build/I Want.app"
APPLICATIONS_DIR="$HOME/Applications"
TARGET_APP="$APPLICATIONS_DIR/I Want.app"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
LAUNCH_AGENT="$LAUNCH_AGENTS_DIR/com.iwant.monitor.plist"

mkdir -p "$APPLICATIONS_DIR" "$LAUNCH_AGENTS_DIR"
running_pids=(${(f)"$(pgrep -f "$TARGET_APP/Contents/MacOS/IWantMenuBar" || true)"})
if (( ${#running_pids[@]} > 0 )); then
  kill "${running_pids[@]}"
fi
ditto "$SOURCE_APP" "$TARGET_APP"
sed "s|__APP_PATH__|$TARGET_APP|g" \
  "$PROJECT_ROOT/Resources/com.iwant.monitor.plist.in" > "$LAUNCH_AGENT"

launchctl bootout "gui/$(id -u)/com.iwant.monitor" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$LAUNCH_AGENT"
open "$TARGET_APP"

echo "已安装：$TARGET_APP"
