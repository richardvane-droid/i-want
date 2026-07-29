#!/bin/zsh
set -euo pipefail

PROJECT_ROOT="${0:A:h:h}"

if ! command -v node >/dev/null 2>&1; then
  if command -v brew >/dev/null 2>&1; then
    brew install node
  else
    echo "缺少 Node.js，且未找到 Homebrew，无法安装闲鱼浏览器助手环境。" >&2
    exit 1
  fi
fi

if [[ ! -d "$PROJECT_ROOT/Automation/node_modules/playwright-core" ]]; then
  (
    cd "$PROJECT_ROOT/Automation"
    npm ci --no-audit --no-fund
  )
fi

echo "闲鱼浏览器助手环境已就绪"
