#!/usr/bin/env bash
# check-no-secrets.sh — 防泄漏检查：节点配置 / 订阅 / 密钥不进仓库。
#
# 用法：./scripts/check-no-secrets.sh            （在仓库根目录跑）
# CI 里两个 workflow 都会在构建前跑它，不通过则构建失败。
#
# 查三样东西：
#   1. 禁止入仓库的文件名（密钥库、本地配置、订阅与用户配置文件）。
#   2. PEM 私钥块（任何文件里出现都算泄漏）。
#   3. 代理订阅链接（vless:// 等）——只扫文档与配置类文件（*.md/*.yml/
#      *.yaml/*.json/*.txt），不扫 windows/ 与 android/ 的源码：
#      源码里的协议前缀是代码常量，不是用户订阅。
#
# 注意：误提交后只删文件不够。密钥一旦进过 git 历史就必须作废重换，
# 并用 git filter-repo 清历史。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

FAIL=0
say() { printf '%s\n' "$*"; }

# ---- 文件清单：在 git 仓库里用已跟踪文件，否则用 find（排除 .git） ----
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  mapfile -t FILES < <(git ls-files)
else
  mapfile -t FILES < <(find . -path ./.git -prune -o -type f -print | sed 's|^\./||')
fi

# ---- 1. 禁止的文件名 ----
FORBIDDEN_RE='(^|/)(local\.properties|key\.properties|signing\.properties|keystore\.properties|guiNConfig\.json|servers\.json|nodes\.json)$|\.(jks|keystore|pem|key|p12|pfx|vmess|vless|trojan|ss|hysteria2|tuic|subscription)$|(^|/)(secrets|subscriptions|profiles|user-config|exported-config|guiConfigs)/'
for f in "${FILES[@]}"; do
  if [[ "$f" =~ $FORBIDDEN_RE ]]; then
    say "FORBIDDEN FILE: $f"
    FAIL=1
  fi
done

# ---- 2. PEM 私钥块 ----
if grep -rInE --exclude-dir=.git --exclude='check-no-secrets.sh' \
    'BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY' . 2>/dev/null; then
  say "FOUND: PEM private key block (see matches above)"
  FAIL=1
fi

# ---- 3. 代理订阅链接：只扫文档与配置类文件 ----
mapfile -t DOCS < <(printf '%s\n' "${FILES[@]}" | grep -E '\.(md|yml|yaml|json|txt)$' || true)
for f in "${DOCS[@]}"; do
  # 跳过 workflow 与源码目录下的文件（协议前缀是代码常量时不扫）
  case "$f" in
    windows/*|android/*) continue ;;
  esac
  if grep -nE '(vless|vmess|trojan|ss|hysteria2|tuic|wireguard)://' "$f" 2>/dev/null; then
    say "FOUND: proxy subscription link in $f"
    FAIL=1
  fi
done

if [ "$FAIL" -ne 0 ]; then
  say "check-no-secrets: FAILED — 上面列出的文件/内容绝不能进仓库，先移走再提交。"
  exit 1
fi
say "check-no-secrets: OK"
