#!/usr/bin/env bash
# Sourced by packages/roam.sh; globals are shared across command files.
# shellcheck disable=SC2034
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

cmd_info() {
  local target u current pretty
  pretty="$(os_pretty_name)"
  [ -n "$pretty" ] || pretty="$(uname -s) $(uname -r)"
  target="$(standalone_target)"
  printf '系统        : %s\n' "$pretty"
  printf '内核        : %s\n' "$(uname -r)"
  printf 'WSL         : %s\n' "$(if is_wsl; then printf 是; else printf 否; fi)"
  printf '宿主类型    : %s\n' 'standalone Home Manager'
  printf '架构        : %s\n' "$(uname -m)"
  current="$(id -un)"
  printf '当前用户    : %s\n' "$current"
  if [ -f flake.nix ] && [ -f meta.json ]; then
    u="$(meta_username)"
    if [ "$current" = "$u" ]; then
      printf '用户守卫    : 通过（meta.json username=%s）\n' "$u"
    else
      printf '用户守卫    : 不通过（当前 %s ≠ meta.json %s，switch 将拒绝）\n' "$current" "$u"
    fi
  else
    printf '用户守卫    : 跳过（cwd 非本仓库检出）\n'
  fi
  printf 'switch 目标 : nh home switch --diff always --configuration %s path:./.\n' "$target"
  printf 'check 目标  : %s\n' "$(check_attr "$target")"
  if command -v nh >/dev/null 2>&1; then
    printf 'nh          : 可用\n'
  else
    printf 'nh          : 缺失（switch 将拒绝；由 packages/cli-dev.nix 提供）\n'
  fi
  if command -v home-manager >/dev/null 2>&1; then
    printf 'home-manager: 可用（status/rollback 世代枚举用）\n'
  else
    printf 'home-manager: 缺失（status/rollback 世代枚举将不可用；由 bootstrap 安装）\n'
  fi
  printf '检出目录    : %s\n' "$PWD"
}

cmd_status() {
  local git_line dirty_n mkey mfile mn
  repo_check
  life_check_inputs
  { load_hm_generations && compute_drift; } || die '漂移计算失败（求值或世代读取不成功）'
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git_line="$(git log -1 --format='%h %s' 2>/dev/null || printf '(无提交)')"
    dirty_n="$(git status --porcelain 2>/dev/null | grep -c . || true)"
    if [ "${dirty_n:-0}" -gt 0 ]; then
      git_line="${git_line}（${dirty_n} 个未提交变更）"
    else
      git_line="${git_line}（工作树干净）"
    fi
  else
    git_line='(非 git 检出)'
  fi
  printf '运行世代  : %s%s\n' "${DRIFT_CURRENT##*/}" "${DRIFT_DETAIL:+  ${DRIFT_DETAIL}}"
  printf '检出求值  : %s\n' "${DRIFT_EXPECTED##*/}"
  printf 'Git       : %s\n' "$git_line"
  # 模块选配一行速览（选配机制存在与否不影响 status 本体；探测失败静默省略）
  mkey="$(standalone_target 2>/dev/null || true)"
  if [ -n "$mkey" ]; then
    mfile="$(local_file "$mkey")"
    if [ -f "$mfile" ]; then
      mn="$(local_selection_read "$mkey" | grep -c . || true)"
      printf '模块选配  : %s（%s 层启用）\n' "${mfile#./}" "${mn:-0}"
    else
      printf '模块选配  : 无 local.%s.json（入库默认集）\n' "$mkey"
    fi
  fi
  printf '状态      : %s\n' "$DRIFT_VERDICT"
}

# 使用调用者的报告函数，检查当前 PATH 实际命中的命令，允许用户主动覆盖。
doctor_profile() {
  local cmd found expected
  for cmd in bash git ssh curl jq gcc uname grep sed awk mktemp; do
    expected="$HOME/.nix-profile/bin/$cmd"
    if ! found="$(type -P "$cmd")"; then
      fail "缺少 $cmd，检查 Home Manager 激活结果和 PATH"
    elif [ ! -x "$expected" ]; then
      warn "$cmd 来自 $found，用户 profile 中未找到，检查是否已切换新版配置"
    elif [ "$found" -ef "$expected" ]; then
      ok "$cmd → $found"
    else
      warn "$cmd → $found，覆盖 $expected（如为项目环境可忽略）"
    fi
  done
  for cmd in axon-cli distrobox npm; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      out "  · 可选外部命令 $cmd 未找到，相关别名需要自行提供该命令"
    fi
  done
}

# 仅读取选择和本地条件，不调用 ssh、访问挂载目录或建立连接。
doctor_mount() {
  local device="$1" target file selected host cmd
  target="$(standalone_target)" || return 1
  file="$(local_file "$target")"
  [ -f "$file" ] || return 0
  selected="$(local_selection_read "$target")" || { fail "无法读取 $file"; return 0; }
  sel_has "$selected" mnt || return 0
  for cmd in sshfs ssh-keygen findmnt flock mountpoint; do
    command -v "$cmd" >/dev/null 2>&1 || fail "mnt 缺少 $cmd，请检查用户 profile"
  done
  if [ -c "$device" ] && [ -r "$device" ] && [ -w "$device" ]; then
    ok "mnt 当前用户可读写 $device"
  else
    warn "mnt 需要宿主提供 FUSE 字符设备 $device 和读写权限"
  fi
  if ! command -v fusermount3 >/dev/null 2>&1 && ! command -v fusermount >/dev/null 2>&1; then
    warn 'mnt 需要宿主提供可用的 fusermount3 或 fusermount'
  fi
  # shellcheck disable=SC2154  # mnt.sh 定义远程地址，包含用户覆盖值。
  host="${mnt_remote#*@}"
  host="${host%%:/*}"
  if ssh-keygen -F "$host" -f "$HOME/.ssh/known_hosts" >/dev/null 2>&1; then
    ok "mnt 已在用户 known_hosts 找到 $host"
  else
    warn "mnt 未在 ~/.ssh/known_hosts 找到 $host，请核对主机指纹或自定义 SSH 设置"
  fi
}

cmd_doctor() (
  if [ "${1:-}" = --path ]; then shift; doctor_path "$@"; return; fi
  local log fails=0 warns=0 have_generations=false u parts avail_k avail_g subs s code gens oldest
  [ "$#" -eq 0 ] || { [ "$#" -eq 1 ] && [[ "$1" = --offline || "$1" = --safety ]]; } ||
    die '用法：roam doctor [--offline | --safety | --path [命令名...]]'
  log=''
  out() {
    if [ -z "$log" ]; then printf '%s\n' "$*"; else printf '%s\n' "$*" | life_redact | tee -a "$log"; fi
  }
  ok() {
    out "  ✓ $*"
  }
  warn() {
    out "  ! $*"
    warns=$((warns + 1))
  }
  fail() {
    out "  ✗ $*"
    fails=$((fails + 1))
  }
  if [ "${1:-}" = --safety ]; then
    doctor_safety
    out "结果：$fails 项失败 / $warns 项提醒（只读，未写日志）"
    [ "$fails" -eq 0 ]
    return
  fi
  repo_check
  life_check_inputs
  log="$(new_log doctor)" || return 1
  out "roam doctor — $(date '+%F %T')（Home Manager，$(uname -srm)）"
  doctor_profile
  doctor_mount /dev/fuse

  # 1. 用户守卫
  u="$(meta_username)"
  if [ "$(id -un)" = "$u" ]; then
    ok "用户守卫：$(id -un) = meta.json ${u}"
  else
    fail "用户守卫：当前 $(id -un) ≠ meta.json ${u}（switch 将拒绝）"
  fi

  # 2. /nix 磁盘余量（满盘是 Nix 最经典故障）
  parts=()
  read -r -a parts <<<"$(df -Pk /nix 2>/dev/null | tail -1)"
  if [ "${#parts[@]}" -ge 5 ]; then
    avail_k="${parts[3]}"
    avail_g=$((avail_k / 1024 / 1024))
    if [ "$avail_g" -lt 5 ]; then
      fail "/nix 余量仅 ${avail_g}G（<5G，构建/切换可能失败；roam gc 清理）"
    elif [ "$avail_g" -lt 20 ]; then
      warn "/nix 余量 ${avail_g}G（<20G，建议 roam gc）"
    else
      ok "/nix 余量 ${avail_g}G"
    fi
  else
    warn "无法读取 df /nix，跳过磁盘检查"
  fi

  # 3. 世代健康
  if load_hm_generations; then
    have_generations=true
    gens="${#GEN_PATHS[@]}"
    oldest="${GEN_DATES[$((gens - 1))]}"
    if [ "$gens" -gt 30 ]; then
      warn "home-manager 世代 ${gens} 个（>30，建议 roam gc），最老 ${oldest%% *}"
    else
      ok "home-manager 世代 ${gens} 个，最老 ${oldest%% *}"
    fi
  else
    fail "无法解析 home-manager 世代"
  fi

  # 4. 镜像可达性（meta.json 单点定义的 substituters；任何 HTTP 码=服务器应答）
  require_jq
  subs="$(jq -ser 'if length == 1 then .[0] else error("expected one JSON document") end | .substituters | select(type == "string" and length > 0)' meta.json)" || die 'meta.json 缺有效 substituters'
  if [ "${1:-}" = --offline ]; then
    out '  · 离线检查，跳过镜像探测'
  elif command -v curl >/dev/null 2>&1 && [ -n "$subs" ]; then
    # shellcheck disable=SC2086
    for s in $subs; do
      code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 "$s" 2>/dev/null || true)"
      if [ "$code" = 000 ] || [ -z "$code" ]; then
        fail "镜像不可达：${s}"
      else
        ok "镜像可达：${s}（HTTP ${code}）"
      fi
    done
  else
    warn "无 curl 或未配置 substituters，跳过镜像检查"
  fi

  # 5. 漂移
  if [ "$have_generations" = true ] && compute_drift "$@"; then
    case "$DRIFT_VERDICT" in
      一致*) ok "${DRIFT_VERDICT}" ;;
      激活记录不一致*) fail "${DRIFT_VERDICT}" ;;
      *) warn "${DRIFT_VERDICT}" ;;
    esac
  else
    fail "漂移计算失败（求值或世代读取不成功）"
  fi

  out "----------------------------------------"
  out "结果：$((fails)) 项失败 / ${warns} 项提醒；日志 ${log}"
  [ "$fails" -eq 0 ]
)

# 只查询已存在的激活包。传入 store 路径，避免 path-info 解析其他 flake。
closure_bytes() {
  local line
  if [ ! -d "$1" ]; then
    printf 'roam: 未找到构建产物 %s，请先运行 %s\n' "$1" "$2" >&2
    return 1
  fi
  line="$(nix path-info --offline -S "$1")" || return 1
  printf '%s\n' "${line##*[[:space:]]}"
}

cmd_size() {
  local attr base selected baseline current
  [ "$#" -eq 0 ] || { [ "$#" -eq 1 ] && [ "$1" = --top ]; } || die '用法：roam size [--top]'
  repo_check
  life_check_inputs
  require_jq
  git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die '比较入库默认值需要 Git 检出'
  attr="$(host_attr)" || return 1
  base="$(nix eval --offline --no-update-lock-file --raw ".#$attr.outPath")" || return 1
  selected="$(nix eval --offline --no-update-lock-file --raw "path:./.#$attr.outPath")" || return 1
  baseline="$(closure_bytes "$base" "nix build --no-link .#$attr")" || return 1
  current="$(closure_bytes "$selected" 'roam check --build')" || return 1
  jq -nr --argjson b "$baseline" --argjson c "$current" '
    def gib: . / 1073741824 * 100 | round / 100;
    "运行闭包（GiB）  默认 \($b|gib)  本机 \($c|gib)  差值 \(($c-$b)|gib)"'
  if [ "${1:-}" = --top ]; then
    echo '本机最大的 10 个单独 store 路径（NAR 字节）'
    nix path-info --offline -rs "$selected" | sort -k2nr | sed -n '1,10p'
  fi
}
