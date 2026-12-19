#!/usr/bin/env bash
# 检查注册表、roam 解析结果、Home Manager 模块目录三者一致。
set -u

REPO="${ROAM_TEST_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
PASS=0
FAIL=0

ok() { PASS=$((PASS + 1)); printf '  ok  %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  FAIL  %s\n' "$1" >&2; }

command -v jq >/dev/null 2>&1 \
  || { printf 'module-registry: 需要 jq\n' >&2; exit 1; }

REG="$REPO/modules/registry.json"
[ -f "$REG" ] || { printf 'module-registry: 缺 %s\n' "$REG" >&2; exit 1; }

# 1. roam 命令库解析结果 vs 注册表字段
# shellcheck source=/dev/null
. "$REPO/packages/roam.sh"
set +e
load_registry "$REG"
i=0
while [ "$i" -lt "${#REG_NAMES[@]}" ]; do
  name="${REG_NAMES[$i]}"
  if jq -e --argjson i "$i" --arg name "$name" --arg desc "${REG_DESC[$i]}" --arg group "${REG_GROUPS[$i]}" \
      '.modules[$i] == {name: $name, desc: $desc, group: $group}' "$REG" >/dev/null; then
    ok "注册表与 roam 解析一致：$name"
  else
    bad "注册表字段不符：$name"
  fi
  if [ -f "$REPO/modules/$name/home.nix" ]; then
    ok "$name：home.nix 在位"
  else
    bad "缺少 modules/$name/home.nix"
  fi
  i=$((i + 1))
done

# 3. 反向：层目录全数在册
for d in "$REPO"/modules/*/; do
  name="$(basename "$d")"
  if jq -e --arg n "$name" '.modules[] | select(.name==$n)' "$REG" >/dev/null; then
    ok "层目录在册：$name"
  else
    bad "层目录未入注册表：modules/$name/（无名额=roam/selection 两路都看不见）"
  fi
done

# 4. 配套钩子
if grep -q '^local\.\*\.json$' "$REPO/.gitignore"; then
  ok '.gitignore 收录 local.*.json'
else
  bad '.gitignore 缺 local.*.json 条目'
fi
printf 'module-registry: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
