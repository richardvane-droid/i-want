#!/bin/zsh
set -euo pipefail

PROJECT_ROOT="${0:A:h:h}"
cd "$PROJECT_ROOT"

echo "运行可移植规则测试（不依赖完整 Xcode）"
swift run i-want-checks

if [[ -d "/Applications/Xcode.app" ]]; then
    echo "检测到完整 Xcode，继续运行 Swift Testing 测试"
    DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer" swift test
else
    echo "提示：未检测到 /Applications/Xcode.app；已执行规则测试，Swift Testing 测试需完整 Xcode。"
fi
