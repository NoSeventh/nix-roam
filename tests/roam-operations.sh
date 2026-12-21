#!/usr/bin/env bash
# Shell 函数替身通过被测命令间接调用，子 shell 中的环境修改仅在该用例内有效。
# shellcheck disable=SC2030,SC2031,SC2329
# shellcheck source=/dev/null
source "$(dirname "$0")/helpers.sh" || exit 1

# --- cmd_gc（假 nix-collect-garbage / sudo 经 PATH 打桩，调用参数落 GC_LOG）---
STUBGC="$(mktemp -d)" || exit 1
GCLOG_FILE="$(mktemp)" || exit 1
# shellcheck disable=SC2016  # 单引号内 $* / $GC_LOG 系刻意字面量：stub 本体运行期展开
printf '#!%s\nprintf "%%s\\n" "$*" >> "$GC_LOG"\n' "$BASH" > "$STUBGC/nix-collect-garbage"
# shellcheck disable=SC2016  # 同上
printf '#!%s\nprintf "sudo %%s\\n" "$*" >> "$GC_LOG"\n' "$BASH" > "$STUBGC/sudo"
chmod +x "$STUBGC/nix-collect-garbage" "$STUBGC/sudo"
# Emulate a multi-user store in a copy of the script. All lookups including
# stat and sudo go to fixtures. The caller's PATH has different commands.
sys="$WORK/system"
mkdir -p "$sys/bin" "$sys/nix/var/nix/daemon-socket" "$sys/nix/store/pkg/bin" "$sys/nix/var/nix/profiles"
socket="$sys/nix/var/nix/daemon-socket/socket"
touch "$socket"
ln -s ../../../store/pkg "$sys/nix/var/nix/profiles/default"
admin="$sys/nix/var/nix/profiles/default/bin/nix-collect-garbage"
# Keep the final symlink target inside the fixture even if $BASH itself
# goes through a profile symlink. Inject ownership failures on that exact file.
gc_target="$sys/nix/store/pkg/gc-target"
cp "$STUBGC/nix-collect-garbage" "$gc_target" || exit 1
ln -s ../gc-target "$sys/nix/store/pkg/bin/nix-collect-garbage" || exit 1
ln -s "$(command -v readlink)" "$sys/bin/readlink"
mv "$STUBGC/sudo" "$sys/bin/sudo"
# shellcheck disable=SC2016
printf '#!%s\necho wrong-sudo >> "$GC_LOG"\n' "$BASH" > "$STUBGC/sudo"
printf '#!%s\n' "$BASH" > "$sys/bin/stat"
cat >> "$sys/bin/stat" <<'STUB'
if [ "${!#}" = "${BAD_PATH:-}" ]; then echo "${BAD_MODE:-1000:755}"; else echo 0:755; fi
STUB
chmod +x "$sys/bin/stat" "$STUBGC/sudo"
# shellcheck disable=SC2016
sed -e "s| /nix/| $sys/nix/|g" -e "s| /usr/bin/| $sys/usr/bin/|g" \
    -e "s| /bin/nix-| $sys/bin/nix-|g" -e 's/! -S /! -f /' \
    -e 's/"$EUID" -eq 0/"0" -eq 1/' "$REPO/packages/roam/gc.sh" > "$WORK/gc.sh"
# shellcheck source=/dev/null
source "$WORK/gc.sh" || exit 1
native_path() { printf '%s' "$sys/bin"; }
gcr() { # standalone 语义跑 cmd_gc，调用记录落 GCLOG_FILE
  (
    PATH="$STUBGC:$PATH"
    export GC_LOG="$GCLOG_FILE" XDG_STATE_HOME="$WORK/gc-state"
    : >"$GC_LOG"
    cmd_gc "$@"
  )
}
out="$(gcr --dry-run)"; rc=$?
expect_rc 'gc：--dry-run rc=0' 0 "$rc"
expect_sub 'gc：dry-run 打印命令（gc_bin 为桩路径）' "$out" 'nix-collect-garbage --delete-older-than 14d'
expect_eq 'gc：dry-run 不执行' "$(cat "$GCLOG_FILE")" ''
out="$(gcr)"; rc=$?
expect_rc 'gc：缺省 rc=0' 0 "$rc"
expect_contains 'gc：缺省 14d 用户侧' "$(cat "$GCLOG_FILE")" '--delete-older-than 14d'
expect_eq 'gc：无 --system 不调 sudo' "$(grep -c sudo "$GCLOG_FILE" || true)" '0'
out="$(gcr --older-than 30d)"; rc=$?
expect_rc 'gc：--older-than 30d rc=0' 0 "$rc"
expect_contains 'gc：期限透传' "$(cat "$GCLOG_FILE")" '--delete-older-than 30d'
out="$(gcr --all)"; rc=$?
expect_rc 'gc：--all rc=0' 0 "$rc"
expect_contains 'gc：--all → --delete-old' "$(cat "$GCLOG_FILE")" --delete-old
rm "$socket"
out="$(gcr --system 2>&1)"; rc=$?
expect_rc 'gc：拒绝单用户系统清理' 1 "$rc"
expect_eq 'gc：拒绝时未执行用户清理' "$(cat "$GCLOG_FILE")" ''
touch "$socket"
for part in "$sys/nix/store" "$sys/nix/var/nix/profiles/default" "$sys/nix/store/pkg/bin" \
  "$sys/nix/store/pkg/bin/nix-collect-garbage" "$gc_target" "$sys/bin/sudo"; do
  out="$(BAD_PATH="$part" gcr --system 2>&1)"; rc=$?
  expect_rc "gc：拒绝用户拥有的路径 $part" 1 "$rc"
  expect_eq 'gc：校验先于清理' "$(cat "$GCLOG_FILE")" ''
done
out="$(BAD_PATH="$sys/nix/store/pkg" BAD_MODE=0:775 gcr --system 2>&1)"; rc=$?
expect_rc 'gc：拒绝组可写的父目录' 1 "$rc"
out="$(gcr --system)"; rc=$?
expect_rc 'gc：--system rc=0' 0 "$rc"
expect_contains 'gc：--system 用户侧先清' "$(head -n 1 "$GCLOG_FILE")" '--delete-older-than 14d'
expect_eq 'gc：sudo 只接收系统安装的命令' "$(tail -n 1 "$GCLOG_FILE")" "sudo -H -- $admin --delete-older-than 14d"
out="$(gcr --system --dry-run)"; rc=$?
expect_rc 'gc：系统清理预览 rc=0' 0 "$rc"
expect_eq 'gc：系统清理预览不执行' "$(cat "$GCLOG_FILE")" ''
out="$(gcr --help)"; rc=$?
expect_rc 'gc：--help rc=0' 0 "$rc"
expect_contains 'gc：--help 出用法' "$out" '用法：roam gc'
# 拒绝路径（参数组刻意经词切分展开）
# shellcheck disable=SC2086
for badargs in '--older-than 0d' '--older-than x' '--all --older-than 30d' '--older-than' '--bogus'; do
  out="$(gcr $badargs 2>/dev/null)"; rc=$?
  expect_rc "gc：[$badargs] 须拒绝" 1 "$rc"
done

# --- cmd_check（多目标；nix 函数桩记录调用、失败按 FAIL_ATTR 注入；
# cd 仓库根满足 repo_check。宿主探测钉死：uname 桩——缺省目标的
# host_attr 走真实探测会随宿主漂移）---
CHECK_LOG="$(mktemp)" || exit 1
FAIL_ATTR=''
ckr() {
  (
    cd "$REPO" || exit 1
    : >"$CHECK_LOG"
    nix() {
      printf '%s\n' "$*" >>"$CHECK_LOG"
      # 失败注入仅在 FAIL_ATTR 非空时启用：空串作 case 模式等价 **（匹配一切），
      # 曾使全部桩调用假失败（本批新增用例首跑实测）
      if [ -n "$FAIL_ATTR" ]; then
        case "$*" in
          *"$FAIL_ATTR"*) return 4 ;;
        esac
      fi
      return 0
    }
    uname() {
      case "$1" in
        -m) printf '%s\n' x86_64 ;;
        *) command uname "$@" ;;
      esac
    }
    cmd_check "$@"
  )
}
out="$(ckr x86_64-linux aarch64-linux)"; rc=$?
expect_rc 'check：多目标 rc=0' 0 "$rc"
# 并行求值：nix 桩在后台子壳里竞争写日志，完成次序不定——排序比对
expect_eq 'check：多目标都求值（并行次序不定，排序比对）' "$(sort "$CHECK_LOG")" \
  'eval --raw path:./.#homeConfigurations.aarch64-linux.activationPackage.drvPath
eval --raw path:./.#homeConfigurations.x86_64-linux.activationPackage.drvPath'
# 汇报在全部完成后按输入次序打印（稳定可测），头行次序即输入次序
expect_eq 'check：汇报次序=输入次序' "$(printf '%s\n' "$out" | grep '^roam check: 求值')" \
  'roam check: 求值 path:./.#homeConfigurations.x86_64-linux.activationPackage
roam check: 求值 path:./.#homeConfigurations.aarch64-linux.activationPackage'
expect_sub 'check：多目标通过汇总行' "$out" '2 个目标全部通过'
expect_sub 'check：多目标并行预告行' "$out" '并行求值 2 个目标'
out="$(ckr x86_64-linux x86_64-linux)"; rc=$?
expect_rc 'check：重复目标去重 rc=0' 0 "$rc"
expect_eq 'check：重复目标只跑一次' "$(grep -c . "$CHECK_LOG" || true)" 1
expect_eq 'check：单目标不打汇总行' "$(printf '%s' "$out" | grep -c '个目标' || true)" 0
out="$(ckr x86_64-linux --build)"; rc=$?
expect_rc 'check：--build 可后置 rc=0' 0 "$rc"
expect_eq 'check：--build 走构建命令' "$(cat "$CHECK_LOG")" \
  'build --no-link path:./.#homeConfigurations.x86_64-linux.activationPackage'
out="$(ckr)"; rc=$?
expect_rc 'check：缺省目标 rc=0（standalone 桩）' 0 "$rc"
expect_contains 'check：缺省=当前宿主（x86_64-linux）' "$(cat "$CHECK_LOG")" \
  'eval --raw path:./.#homeConfigurations.x86_64-linux.activationPackage.drvPath'
out="$(ckr bogus 2>/dev/null)"; rc=$?
expect_rc 'check：未知目标须拒绝' 1 "$rc"
errout="$(ckr bogus 2>&1)"
expect_sub 'check：未知目标报错点名' "$errout" '未知目标：bogus'
out="$(ckr --bogus 2>/dev/null)"; rc=$?
expect_rc 'check：未知选项须拒绝' 1 "$rc"
FAIL_ATTR='homeConfigurations.x86_64-linux'
out="$(ckr x86_64-linux aarch64-linux 2>/dev/null)"; rc=$?
expect_rc 'check：任一目标失败 rc=1' 1 "$rc"
expect_eq 'check：失败不中断，两目标都跑' "$(grep -c . "$CHECK_LOG" || true)" 2
errout="$(ckr x86_64-linux aarch64-linux 2>&1)"
expect_sub 'check：失败汇总行' "$errout" '存在失败目标'
FAIL_ATTR=''

for target in nixos wsl aarch64-darwin myhost ../other; do
  out="$(ckr "$target" 2>/dev/null)"; rc=$?
  expect_rc "check：拒绝无效目标 $target" 1 "$rc"
done
# 对两个 Linux 输出均检查登录用户、选配视图、参数与退出码。
switch_stub() (
  cd "$FIX/meta-good" || exit 9
  export XDG_STATE_HOME="$WORK/switch-state"
  repo_check() { :; }
  standalone_target() { printf '%s' "$switch_target"; }
  id() { printf '%s' "$login_user"; }
  nh() { printf 'nh %s' "$*"; return 4; }
  run_logged() { shift; "$@"; }
  cmd_switch --dry
)
for switch_target in x86_64-linux aarch64-linux; do
  login_user=tester
  out="$(switch_stub)"; rc=$?
  expect_rc "switch：$switch_target nh 失败退出码透传" 4 "$rc"
  expect_eq "switch：$switch_target 保留本机选配与额外参数" "$out" \
    "nh home switch --diff always --configuration $switch_target path:./. --dry"
  login_user=other
  out="$(switch_stub 2>/dev/null)"; rc=$?
  expect_rc "switch：$switch_target 拒绝用户不符" 1 "$rc"
  expect_eq 'switch：守卫失败不调用 nh' "$out" ''
done


size_stub() (
  set -e
  cd "$REPO"
  standalone_target() { echo x86_64-linux; }
  git() { :; }
  nix() {
    case "$*" in
      'eval --offline --no-update-lock-file --raw .#homeConfigurations.x86_64-linux.activationPackage.outPath') echo "$WORK/default" ;;
      'eval --offline --no-update-lock-file --raw path:./.#homeConfigurations.x86_64-linux.activationPackage.outPath') echo "$WORK/local" ;;
      "path-info --offline -S $WORK/default") echo "$WORK/default 1073741824" ;;
      "path-info --offline -S $WORK/local") echo "$WORK/local 1610612736" ;;
      "path-info --offline -rs $WORK/local") printf 'small 1\nlarge 3\n' ;;
      *) exit 9 ;;
    esac
  }
  cmd_size "$@"
)
mkdir "$WORK/default"
out="$(size_stub 2>&1)"; rc=$?
expect_rc 'size：缺本机产物不构建' 1 "$rc"
expect_sub 'size：提示构建命令' "$out" 'roam check --build'
mkdir "$WORK/local"
out="$(size_stub --top)"; rc=$?
expect_rc 'size：比较两个已有闭包' 0 "$rc"
expect_sub 'size：按 GiB 展示差异' "$out" '差值 0.5'
expect_sub 'size：按路径体积降序展示' "$out" 'large 3
small 1'
out="$(size_stub --bad 2>/dev/null)"; rc=$?
expect_rc 'size：拒绝未知参数' 1 "$rc"

finish_tests
