#!/usr/bin/env bash
# Shell 函数替身通过被测命令间接调用，子 shell 中的环境修改仅在该用例内有效。
# shellcheck disable=SC2030,SC2031,SC2329
# shellcheck source=/dev/null
source "$(dirname "$0")/helpers.sh" || exit 1

# --- 模块选配（load_registry / local 读写 / cmd_module 守卫）---
# registry 解析用夹具（真实注册表另由 tests/module-registry.sh 做一致性门禁）；
# local 读写与 cmd_module 用临时目录经 ROAM_LOCAL_DIR / ROAM_REGISTRY_PATH 重定向，
# nix 以函数桩供给 effective_selection 的种子求值（cmd_check 同款手法）。
MODDIR="$(mktemp -d)" || exit 1

load_registry "$FIX/registry-good.json"
expect_eq 'registry：名字齐全' "${REG_NAMES[*]}" 'alpha beta gamma'
expect_eq 'registry：desc 提取' "$REG_DESC" '测试模块 alpha'
module_lookup beta
expect_eq 'registry：module_lookup 命中下标' "$REG_IDX" 1
module_lookup nonexistent; rc=$?
expect_rc 'registry：module_lookup 未命中 rc=1' 1 "$rc"
out="$(load_registry "$FIX/registry-empty.json" 2>/dev/null)"; rc=$?
expect_rc 'registry：0 模块须中止（fail-loud）' 1 "$rc"
out="$(load_registry "$FIX/registry-missing.json" 2>/dev/null)"; rc=$?
expect_rc 'registry：文件缺失须中止' 1 "$rc"

# local 选配读写往返（自持格式：host 字段 + 每模块一行）
(
  ROAM_LOCAL_DIR="$MODDIR"
  export ROAM_LOCAL_DIR
  local_selection_write x86_64-linux alpha gamma
)
out="$(ROAM_LOCAL_DIR="$MODDIR" local_selection_read x86_64-linux)"
expect_eq 'local：写读往返' "$out" 'alpha
gamma'
expect_sub 'local：host 自校验字段在' "$(cat "$MODDIR/local.x86_64-linux.json")" '"host": "x86_64-linux"'
jq -e . "$MODDIR/local.x86_64-linux.json" >/dev/null 2>&1
expect_rc 'local：多元素文件是严格合法 JSON（无尾逗号）' 0 "$?"
(
  ROAM_LOCAL_DIR="$MODDIR"
  export ROAM_LOCAL_DIR
  local_selection_write aarch64-linux alpha
)
jq -e '.modules == ["alpha"]' "$MODDIR/local.aarch64-linux.json" >/dev/null 2>&1
expect_rc 'local：单元素文件是严格合法 JSON（尾逗号回归）' 0 "$?"
(
  ROAM_LOCAL_DIR="$MODDIR"
  export ROAM_LOCAL_DIR
  local_selection_write x86_64-linux
)
jq -e '.modules == []' "$MODDIR/local.x86_64-linux.json" >/dev/null 2>&1
expect_rc 'local：空集文件是严格合法 JSON' 0 "$?"
rm -f "$MODDIR/local.aarch64-linux.json"
ROAM_LOCAL_DIR="$MODDIR" local_selection_read aarch64-linux; rc=$?
expect_rc 'local：文件缺失 rc=1' 1 "$rc"

# cmd_module：守卫与幂等（nix 桩供种子求值；ROAM_REGISTRY_PATH 走夹具、
# ROAM_LOCAL_DIR 走临时目录；--host 显式指定避开宿主探测）
MODLOG="$(mktemp)" || exit 1
MOD_SEED_FILE="$(mktemp)" || exit 1
: >"$MOD_SEED_FILE"
modr() { # 参数 = cmd_module 的参数；种子内容经 MOD_SEED_FILE 传给 nix 桩
  (
    cd "$MODDIR" || exit 1
    export XDG_STATE_HOME="$WORK/module-state"
    ROAM_REGISTRY_PATH="$FIX/registry-good.json"
    ROAM_LOCAL_DIR="$MODDIR"
    export ROAM_REGISTRY_PATH ROAM_LOCAL_DIR
    standalone_target() { printf '%s' x86_64-linux; }
    nix() {
      printf '%s\n' "$*" >>"$MODLOG"
      cat "$MOD_SEED_FILE" 2>/dev/null || true
      return 0
    }
    # 生产语义是 set -e：桩内还原，管道赋值类静默中止（disable 滤空 rc=1 一族）
    # 才会被下面的 rc 断言抓住，而非 set +e 下假通过
    set -e
    cmd_module "$@"
  )
}
rm -f "$MODDIR"/local.*.json

out="$(modr enable bogus 2>/dev/null)"; rc=$?
expect_rc 'module：未知名须拒绝' 1 "$rc"
errout="$(modr enable bogus 2>&1)"
expect_sub 'module：未知名报错点名注册表' "$errout" '不在注册表'
for target in nixos wsl aarch64-darwin myhost ../other; do
  out="$(modr enable alpha --host "$target" 2>/dev/null)"; rc=$?
  expect_rc "module：拒绝无效主机键 $target" 1 "$rc"
done
out="$(modr enable alpha --host x86_64-linux)"; rc=$?
expect_rc 'module：合法启用 rc=0' 0 "$rc"
expect_eq 'module：启用后选配内容' "$(ROAM_LOCAL_DIR="$MODDIR" local_selection_read x86_64-linux)" 'alpha'
out="$(modr enable alpha --host x86_64-linux)"; rc=$?
expect_rc 'module：重复启用幂等 rc=0' 0 "$rc"
expect_sub 'module：重复启用提示跳过' "$out" '已启用，跳过'
out="$(modr enable gamma --host x86_64-linux)"; rc=$?
expect_rc 'module：追加第二层 rc=0' 0 "$rc"
expect_eq 'module：追加后两项都在（次序=追加序）' "$(ROAM_LOCAL_DIR="$MODDIR" local_selection_read x86_64-linux)" 'alpha
gamma'
out="$(modr disable alpha --host x86_64-linux)"; rc=$?
expect_rc 'module：停用 rc=0' 0 "$rc"
expect_eq 'module：停用后剩 gamma' "$(ROAM_LOCAL_DIR="$MODDIR" local_selection_read x86_64-linux)" 'gamma'
out="$(modr disable alpha --host x86_64-linux)"; rc=$?
expect_rc 'module：停用未启用层幂等 rc=0' 0 "$rc"
expect_sub 'module：停用未启用层提示' "$out" '未启用，无需停用'

# --host 在名字之前/之间/之后均须保留全部名字；坏参数不得改文件。
for position in before middle after; do
  rm -f "$MODDIR/local.x86_64-linux.json"
  case "$position" in
    before) out="$(modr enable --host x86_64-linux alpha gamma)"; rc=$? ;;
    middle) out="$(modr enable alpha --host x86_64-linux gamma)"; rc=$? ;;
    after) out="$(modr enable alpha gamma --host x86_64-linux)"; rc=$? ;;
  esac
  expect_rc "module：--host $position 启用 rc=0" 0 "$rc"
  expect_eq 'module：所有模块均启用，无参数被跳过' \
    "$(ROAM_LOCAL_DIR="$MODDIR" local_selection_read x86_64-linux)" 'alpha
gamma'
  case "$position" in
    before) out="$(modr disable --host x86_64-linux alpha gamma)"; rc=$? ;;
    middle) out="$(modr disable alpha --host x86_64-linux gamma)"; rc=$? ;;
    after) out="$(modr disable alpha gamma --host x86_64-linux)"; rc=$? ;;
  esac
  expect_rc "module：--host $position 停用 rc=0" 0 "$rc"
  expect_eq 'module：所有模块均停用' \
    "$(ROAM_LOCAL_DIR="$MODDIR" local_selection_read x86_64-linux)" ''
done
before="$(cat "$MODDIR/local.x86_64-linux.json")"
out="$(modr enable alpha --host 2>/dev/null)"; rc=$?
expect_rc 'module：--host 缺参数须拒绝' 1 "$rc"
out="$(modr enable --host x86_64-linux alpha bogus 2>/dev/null)"; rc=$?
expect_rc 'module：--host 后的未知模块须拒绝，不能被跳过' 1 "$rc"
expect_eq 'module：参数校验失败时选配原样保留' \
  "$(cat "$MODDIR/local.x86_64-linux.json")" "$before"

# init：已有文件拒绝；无文件以种子生成（nix 桩回种子一行）
printf 'beta\n' >"$MOD_SEED_FILE"
rm -f "$MODDIR/local.aarch64-linux.json"
out="$(modr init --host aarch64-linux)"; rc=$?
expect_rc 'module：init rc=0' 0 "$rc"
expect_eq 'module：init 种子落文件' "$(ROAM_LOCAL_DIR="$MODDIR" local_selection_read aarch64-linux)" 'beta'
out="$(modr init --host aarch64-linux 2>/dev/null)"; rc=$?
expect_rc 'module：init 已有文件须拒绝' 1 "$rc"
# disable 无文件时先种子化再操作（保留默认集语义）
rm -f "$MODDIR/local.x86_64-linux.json"
out="$(modr disable gamma --host x86_64-linux)"; rc=$?
expect_rc 'module：无文件 disable 先种子化 rc=0' 0 "$rc"
expect_sub 'module：无文件 disable 提示已生成种子' "$out" '种子 = 当前有效选择'
expect_eq 'module：种子化后停用，剩 beta' "$(ROAM_LOCAL_DIR="$MODDIR" local_selection_read x86_64-linux)" 'beta'
out="$(modr bogus --host x86_64-linux 2>/dev/null)"; rc=$?
expect_rc 'module：未知动作须拒绝' 1 "$rc"
out="$(modr 2>/dev/null)"; rc=$?
expect_rc 'module：缺动作须拒绝' 1 "$rc"
# JSON interoperability: external formatters and compact CI files are valid inputs.
jq -c . "$FIX/registry-good.json" >"$WORK/registry.json"
out="$(load_registry "$WORK/registry.json"; printf '%s' "${REG_NAMES[*]}")"; rc=$?
expect_rc 'registry：紧凑 JSON 可读' 0 "$rc"
expect_eq 'registry：紧凑 JSON 模块不丢失' "$out" 'alpha beta gamma'
jq '.modules += [.modules[0]]' "$FIX/registry-good.json" >"$WORK/registry.json"
out="$(load_registry "$WORK/registry.json" 2>/dev/null)"; rc=$?
expect_rc 'registry：重复名字须拒绝' 1 "$rc"
jq '.modules[0].desc = true' "$FIX/registry-good.json" >"$WORK/registry.json"
out="$(load_registry "$WORK/registry.json" 2>/dev/null)"; rc=$?
expect_rc 'registry：非字符串描述须拒绝' 1 "$rc"
printf '%s\n' '{"host":"x86_64-linux","modules":["alpha","gamma"]}' >"$MODDIR/local.x86_64-linux.json"
out="$(ROAM_LOCAL_DIR="$MODDIR" local_selection_read x86_64-linux)"; rc=$?
expect_rc 'local：紧凑 JSON 可读' 0 "$rc"
expect_eq 'local：只读取数组，不混入 host/字段名' "$out" 'alpha
gamma'
printf '%s\n' '{"modules":[],"host":"x86_64-linux"}' >"$MODDIR/local.x86_64-linux.json"
out="$(ROAM_LOCAL_DIR="$MODDIR" local_selection_read x86_64-linux)"; rc=$?
expect_rc 'local：字段换序及空集可读' 0 "$rc"
expect_eq 'local：空集为空输出' "$out" ''
for invalid in '{"modules":["alpha"]} {"modules":["gamma"]}' '{"host":"other","modules":["alpha"]}' '{"modules":"alpha"}' '{"modules":[7]}' '{"modules":['; do
  printf '%s\n' "$invalid" >"$MODDIR/local.x86_64-linux.json"
  out="$(modr enable gamma --host x86_64-linux 2>/dev/null)"; rc=$?
  expect_rc "module：坏选配须拒绝 [$invalid]" 1 "$rc"
  expect_eq 'module：坏选配原样保留' "$(cat "$MODDIR/local.x86_64-linux.json")" "$invalid"
done
cat "$FIX/registry-good.json" "$FIX/registry-good.json" >"$WORK/registry.json"
out="$(load_registry "$WORK/registry.json" 2>/dev/null)"; rc=$?
expect_rc 'registry：多个 JSON 文档须拒绝' 1 "$rc"

# 升级的是工作副本，不接触用户的选配文件和备份目录。
MODDIR="$(mktemp -d)" || exit 1
migration() (
  set -e
  cd "$REPO"
  export ROAM_REGISTRY_PATH="$REPO/modules/registry.json" ROAM_LOCAL_DIR="$MODDIR"
  export XDG_STATE_HOME="$WORK/state"
  standalone_target() { echo x86_64-linux; }
  nix() { echo 'unexpected nix call' >&2; exit 9; }
  cmd_module "$@"
)
file="$MODDIR/local.x86_64-linux.json"
backups="$WORK/state/nix-roam/backups"
echo '{"host":"x86_64-linux","modules":["mnt","android"],"note":"keep"}' > "$file"
cp "$file" "$WORK/before"
out="$(migration migrate --dry-run)"; rc=$?
expect_rc 'migrate：只读预览成功' 0 "$rc"
expect_sub 'migrate：预览显示新增项' "$out" '+ science'
cmp "$file" "$WORK/before" && [ ! -e "$backups" ]
expect_rc 'migrate：预览不写入' 0 "$?"
out="$(migration migrate)"; rc=$?
expect_rc 'migrate：已有机器成功升级' 0 "$rc"
cmp "$file" "$WORK/before" >/dev/null
expect_rc 'migrate：升级写入新文件' 1 "$?"
cmp "$backups"/local.x86_64-linux.json.* "$WORK/before"
expect_rc 'migrate：原文件逐字节备份' 0 "$?"
jq -e '.layout=="scenarios-v1" and .note=="keep" and
  .modules==["mnt","android","science","cpp","rust","go","writing","agents-cli","media-cli"]' "$file" >/dev/null
expect_rc 'migrate：保留用户选择和额外字段，补齐旧工具' 0 "$?"
migration disable science >/dev/null
cp "$file" "$WORK/changed"
migration migrate >/dev/null
cmp "$file" "$WORK/changed" && jq -e '(.modules | index("science")) == null' "$file" >/dev/null
expect_rc 'migrate：重复迁移不撤销用户后续调整' 0 "$?"
echo '{"modules":["media","agents","creative","office"]}' > "$file"
migration migrate >/dev/null
jq -e '.modules==["media","agents","creative","office","science","cpp","rust","go","writing","engineering"]' "$file" >/dev/null
expect_rc 'migrate：旧媒体补回工程工具，完整模块和已有选择不重复' 0 "$?"
rm "$file"
migration migrate --host aarch64-linux >/dev/null
jq -e '.host=="aarch64-linux" and .modules==["science","cpp","rust","go","writing","agents-cli","media-cli"]' "$MODDIR/local.aarch64-linux.json" >/dev/null
expect_rc 'migrate：无旧选配可显式恢复旧基础工具，不预设 Android' 0 "$?"
[ ! -e "$file" ]
expect_rc 'migrate：不写入另一架构' 0 "$?"
echo '{"modules":["mnt"]}' > "$file"
migration migrate --keep-selection >/dev/null
jq -e '.layout=="scenarios-v1" and .modules==["mnt"]' "$file" >/dev/null
expect_rc 'migrate：允许明确选择新基础环境' 0 "$?"
for badfile in '{"modules":["bad"]}' '{"layout":"other","modules":[]}' '{"host":"other","modules":[]}' '{"modules":' '{"modules":"cpp"}'; do
  echo "$badfile" > "$file"
  migration migrate >/dev/null 2>&1
  expect_rc "migrate：拒绝异常数据 $badfile" 1 "$?"
  expect_eq 'migrate：错误不覆盖旧文件' "$(cat "$file")" "$badfile"
done
rm "$file"
ln -s "$WORK/before" "$file"
migration migrate >/dev/null 2>&1
expect_rc 'migrate：拒绝替换符号链接' 1 "$?"
[ -L "$file" ]
expect_rc 'migrate：链接保留' 0 "$?"

finish_tests
