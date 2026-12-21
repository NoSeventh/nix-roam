#!/usr/bin/env bash
# Sourced by packages/roam.sh; globals are shared across command files.
usage() {
  cat <<'EOF'
用法：roam <子命令> [参数]

本仓库统一 CLI；标有 [仓库外可用] 的操作无需检出目录。
详细参数与安全边界见 docs/roam.md、docs/backup.md、docs/uninstall.md、docs/host-safety.md。

日常使用
  status                 比较检出求值与运行世代（一致/已回滚/漂移）
  switch [args...]       校验 meta.json 用户后执行 nh home switch（额外参数透传）
  doctor [--offline]     检查工具来源、挂载、磁盘、世代、镜像与用户；--offline 跳过镜像探测
  doctor --safety        [仓库外可用] 只读检查安装、备份、事务、权限、链接、挂载与清理候选
  doctor --path [名...]  [仓库外可用] 对比当前与宿主命令路径（不运行被查程序）
  info                   [仓库外可用] 显示系统、内核、WSL、架构与工具状态

软件与模块
  module <动作> [名...]  管理 local.<架构>.json：init / list / enable / disable [--host K]
                         migrate 为显式旧版迁移（--dry-run 预览，--keep-selection 保留原名单）
  update [输入...|--all] 更新 flake.lock（--all、回车或非交互 EOF 均更新全部输入）
                         检查差异后手动提交和切换
  flake [-a|--all]       本地查看 flake.lock 输入版本（--all 含传递节点）
  check [--build] [目标...] 求值或构建 x86_64-linux / aarch64-linux（默认本机；可多选）
  size [--top]           对比已构建的默认与本机运行闭包体积（--top 列前十路径）

备份与恢复
  backup [--dry-run] [--adopt]
                         备份配置或接管旧安装（--dry-run 只读预览，不写入状态目录）
  backup --list | --verify [编号]
                         [仓库外可用] 列出或校验备份快照
  restore <编号|baseline> [--dry-run] [--replace 相对路径]... [--yes]
                         默认只补齐缺失普通文件；替换已有文件须点名 --replace
  restore --list | --resume | --cancel
                         --list [仓库外可用]；--resume/--cancel 处理中断的恢复事务
  rollback [N|--list]    [仓库外可用] 回滚至旧世代（默认上一份不同内容，y/N 确认或 --yes）
  uninstall [--dry-run] [--resume] [--yes]
                         解除当前用户的 nix-roam 管理，保留 Nix、独立软件与历史备份

环境维护
  gc [--dry-run] [--older-than Nd | --all] [--system]
                         [仓库外可用] 清理旧世代与无引用路径，默认用户环境 14 天
                         删除的世代无法直接回滚，--system 仅限多用户安装
  prune [--list | --dry-run] [--logs | --snapshots | --transactions | --migrations]
                         [仓库外可用] 默认只读预览日志，实际清理须显式指定单类
                         --older-than Nd 和 --keep N 调整保留策略，--yes 跳过交互确认
  native [命令 [参数...]] [仓库外可用] 以宿主 PATH 启动命令，默认打开干净 Bash
  mnt [start|stop|status] [仓库外可用] 管理 Juno SSHFS 挂载（默认 status，只查挂载表）

帮助
  help | -h | --help     [仓库外可用] 显示本帮助。以下子命令支持单独加 --help
                         backup、restore、uninstall、gc、prune、module、mnt、native
EOF
}

die() { printf 'roam: 错误：%s\n' "$*" >&2; exit 1; }

# --- 宿主与仓库探测 ---
kernel="$(uname -s)"

is_wsl() { uname -r | grep -qi microsoft; }

# os-release permits single/double quotes.
os_pretty_name() {
  local label
  label="$(sed -n 's/^PRETTY_NAME=//p' "${1:-/etc/os-release}" 2>/dev/null | head -n 1)" || return 0
  label="${label#\"}"
  label="${label%\"}"
  label="${label#\'}"
  label="${label%\'}"
  printf '%s' "$label"
}

repo_check() {
  [ -f flake.nix ] && [ -f meta.json ] \
    || die "当前目录不是本仓库检出（缺 flake.nix / meta.json）；请 cd 到检出目录（flake 位置参数 '.' 按 cwd 解析）"
}

# JSON 解析仅用于安装后的 roam；bootstrap 保持安装前的轻量读取。
require_jq() {
  command -v jq >/dev/null 2>&1 || die '需要 jq（由 packages/cli-dev.nix 提供）'
}

meta_username() {
  require_jq
  local u
  u="$(jq -ser 'if length == 1 then .[0] else error("expected one JSON document") end | .username | select(type == "string" and length > 0)' meta.json)" \
    || die '无法从 meta.json 解析 username（须为非空字符串）'
  printf '%s' "$u"
}

# standalone 输出名即系统名（flake.nix 显式输出，不随用户名变化）
standalone_target() {
  [ "$kernel" = Linux ] || die "不支持的系统：$kernel"
  case "$(uname -m)" in
    x86_64) printf '%s' x86_64-linux ;;
    aarch64 | arm64) printf '%s' aarch64-linux ;;
    *) die "不支持的架构：$(uname -m)" ;;
  esac
}

# check、module 和当前宿主共用的目标校验与属性映射。
check_attr() {
  case "$1" in
    x86_64-linux | aarch64-linux)
      printf 'homeConfigurations.%s.activationPackage' "$1"
      ;;
    *) die "未知目标：$1（可用：x86_64-linux aarch64-linux，缺省=当前宿主）" ;;
  esac
}

host_attr() {
  local target
  target="$(standalone_target)" || return 1
  check_attr "$target"
}

# 状态目录（与 bootstrap 链 tee 日志同源）；switch/rollback/doctor 的日志都落这里
state_dir() { printf '%s/nix-roam' "${XDG_STATE_HOME:-$HOME/.local/state}"; }

new_log() {
  life_new_log "$(state_dir)" "$1" "$(date +%Y%m%d-%H%M%S)"
}

# Preserve the command status. If it succeeded but recording failed,
# report the partial success rather than suggesting activation failed.
logged_status() {
  if [ "$2" != 0 ] || [ "$3" != 0 ]; then
    printf 'roam: 日志写入不完整，命令退出码 %s。请核对当前状态和剩余空间。\n' "$1" >&2
    if [ "$1" = 0 ]; then return 74; fi
  fi
  return 0
}

run_logged() {
  local prefix log rc
  prefix="$1"
  shift
  log="$(new_log "$prefix")" || return 1
  {
    printf 'roam %s\n' "$prefix"
    printf 'date : %s\n' "$(date '+%F %T')"
    # Arguments passed to nh can include credentials.
    printf 'cmd  : %s\n' "$1"
    printf -- '----------------------------------------\n'
  } >"$log" || return 74
  local -a result
  set +e
  "$@" 2>&1 | life_redact | tee -a "$log"
  result=("${PIPESTATUS[@]}")
  set -e
  logged_status "${result[@]}" || return $?
  rc="${result[0]}"
  if [ "$rc" -eq 0 ]; then
    printf 'roam: 完成，日志 %s\n' "$log"
  else
    printf 'roam: 失败（rc=%s），日志 %s\n' "$rc" "$log" >&2
  fi
  return "$rc"
}
