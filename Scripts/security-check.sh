#!/bin/zsh
set -euo pipefail

PROJECT_ROOT="${0:A:h:h}"
cd "$PROJECT_ROOT"

if rg -n -i --hidden \
  -g '!.git/**' \
  -g '!.build/**' \
  -g '!README.md' \
  -g '!Scripts/security-check.sh' \
  '(AKIA[0-9A-Z]{16}|-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY-----|Authorization:[[:space:]]*Bearer[[:space:]]+[A-Za-z0-9._-]{12,}|Cookie:[[:space:]]*[A-Za-z0-9._=-]{12,})' .; then
  echo "检测到疑似凭据，请移除后再提交。"
  exit 1
fi

credential_files=(
  **/*.cookies(N)
  **/*.session(N)
  **/*.keychain(N)
  **/secrets.json(N)
)

if (( ${#credential_files[@]} > 0 )); then
  echo "检测到禁止提交的凭据文件：${credential_files[*]}"
  exit 1
fi

echo "安全检查通过：未发现常见凭据模式或禁止文件。"
