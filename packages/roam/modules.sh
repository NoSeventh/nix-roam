#!/usr/bin/env bash
# Sourced by packages/roam.sh; globals are shared across command files.
# shellcheck disable=SC2034
# 模块选择：注册表与 local 文件均使用 jq，路径约定与 lib/selection.nix 一致。
registry_path() { printf '%s' "${ROAM_REGISTRY_PATH:-modules/registry.json}"; }
local_file() { printf '%s/local.%s.json' "${ROAM_LOCAL_DIR:-.}" "$1"; }

load_registry() {
  require_jq
  REG_NAMES=()
  REG_DESC=()
  REG_GROUPS=()
  local f="$1" rows name desc group
  [ -f "$f" ] || die "未找到注册表 $f（须在仓库检出目录运行）"
  rows="$(jq -ser 'if length == 1 then .[0] else error("expected one JSON document") end |
    if type == "object" and .version == 2 and
       (.modules | type == "array" and length > 0) and
       all(.modules[];
         (.name | type == "string" and test("^[a-z][a-z0-9-]*$")) and
         (.desc | type == "string" and length > 0) and
         (if has("group") then (.group | type == "string" and length > 0) else true end)) and
       ([.modules[].name] | length == (unique | length))
    then .modules[] | [.name, .desc, (.group // "模块")] | @tsv
    else error("invalid module registry") end
  ' "$f")" || die "注册表 $f 格式无效（version=2、非空模块列表、唯一合法名字与说明）"
  while IFS=$'\t' read -r name desc group; do
    REG_NAMES+=("$name")
    REG_DESC+=("$desc")
    REG_GROUPS+=("$group")
  done <<EOF
$rows
EOF
}

# 模块名 → REG_* 下标；找不到返回 1（调用方给文案）
module_lookup() {
  local i=0
  while [ "$i" -lt "${#REG_NAMES[@]}" ]; do
    if [ "${REG_NAMES[$i]}" = "$1" ]; then
      REG_IDX=$i
      return 0
    fi
    i=$((i + 1))
  done
  return 1
}

# 接受合法 JSON 的任意排版；写入前拒绝坏文件和错机文件，避免静默覆盖。
local_selection_read() {
  local f names
  f="$(local_file "$1")"
  [ -f "$f" ] || return 1
  require_jq
  names="$(jq -ser --arg key "$1" 'if length == 1 then .[0] else error("expected one JSON document") end |
    if type == "object" and
       (if has("host") then .host == $key else true end) and
       (if has("layout") then .layout == "scenarios-v1" else true end) and
       (.modules | type == "array") and
       all(.modules[]; type == "string" and test("^[a-z][a-z0-9-]*$"))
    then .modules | join("\n")
    else error("invalid selection or host mismatch") end
  ' "$f")" || die "选配文件 $f 无效（modules 须为模块名数组，host 须与 $1 一致）"
  printf '%s' "$names"
}

# 临时文件与目标同目录，写入成功再原子替换。
local_selection_write() {
  local k="$1" f tmp input=/dev/null migrate=false
  shift
  if [ "${1:-}" = --migrate ]; then migrate=true; shift; fi
  f="$(local_file "$k")"
  life_plain "$f"
  if [ -f "$f" ]; then input="$f"; fi
  tmp="$(mktemp "${f}.tmp.XXXXXX")" || return 1
  if ! jq -s --arg host "$k" --arg updated "$(date '+%F %T')" --argjson migrate "$migrate" --args '
    (.[0] // {}) + {host: $host, updated: $updated, modules: $ARGS.positional}
    | if $migrate then .layout = "scenarios-v1" else . end
  ' "$@" <"$input" >"$tmp" || ! mv -T -- "$tmp" "$f"; then
    rm -f "$tmp"
    die "无法写入 $f"
  fi
}

# 当前有效选择（local 缺席时 = 入库默认集）：一次轻求值，每行一个名字。
# 求值失败（如 local 文件本身坏）原样透传 rc，调用方给文案。
effective_selection() {
  life_check_inputs
  nix eval --raw --apply 'xs: builtins.concatStringsSep "\n" xs' \
    "path:./.#homeConfigurations.$1.config.roam.selectedModules"
}

sel_has() { printf '%s\n' "$1" | grep -qxF "$2"; }

# 只补齐旧基础环境实际提供的工具。完整 AI、媒体模块已经包含各自的 CLI。
migrate_selection() {
  local key="$1" preview="$2" keep="$3" f cur='' add='' name backup dir
  f="$(local_file "$key")"
  if [ -L "$f" ] || { [ -e "$f" ] && [ ! -f "$f" ]; }; then
    die "拒绝迁移非常规文件 $f"
  fi
  if [ -f "$f" ]; then
    cur="$(local_selection_read "$key")" || die "无法读取 $f，未修改选配"
    for name in $cur; do
      module_lookup "$name" || die "旧选配包含未知模块 $name，未修改 $f"
    done
    if jq -e '.layout == "scenarios-v1"' "$f" >/dev/null; then
      echo "roam: $f 已迁移，无变化"
      return 0
    fi
  fi
  printf '当前 %s\n' "$(printf '%s' "${cur:-（无选配）}" | tr '\n' ' ')"
  if [ "$keep" = false ]; then
    add='science cpp rust go writing'
    if ! sel_has "$cur" agents; then add="$add agents-cli"; fi
    if sel_has "$cur" media; then add="$add creative engineering"; else add="$add media-cli"; fi
  fi
  for name in $add; do
    module_lookup "$name" || die "注册表缺少 $name，未修改 $f"
    if ! sel_has "$cur" "$name"; then
      printf '  + %s\n' "$name"
      cur="$(printf '%s\n%s\n' "$cur" "$name")"
    fi
  done
  if [ "$preview" = true ]; then
    printf '预览结束，未写入 %s，也未激活。\n' "$f"
    return 0
  fi
  if [ -f "$f" ]; then
    life_plain "$f"
    if life_sensitive "$f"; then life_error '选配文件含敏感字段，拒绝复制到迁移备份'; fi
    dir="$(state_dir)/backups"
    life_state_dir "$dir"
    backup="$(mktemp "$dir/local.$key.json.XXXXXXXX")" || die '无法创建备份'
    cat "$f" >"$backup" || die "备份失败，未修改 $f"
    printf '原文件备份 %s\n' "$backup"
  fi
  # shellcheck disable=SC2086  # 名称均通过格式和注册表校验。
  local_selection_write "$key" --migrate $cur || die "无法迁移 $f"
  printf '已迁移 %s，尚未激活。请先运行 roam check --build。\n' "$f"
}

module_usage() {
  cat <<'EOF'
用法：roam module <动作> [名...] [--host K]

  init               生成 local.<主机键>.json（以当前有效选择为种子，首次零行为变化）
  list               注册表目录 + 该机 on/off（--host K 看其它主机键）
  migrate            升级旧版选配，补齐原有工具（--dry-run 预览，--keep-selection 只保留原名单）
  enable <名...>     启用模块（拒绝未知名称）
  disable <名...>    停用模块（未启用为幂等 no-op）
  -h, --help         显示本帮助

主机键为输出名（x86_64-linux / aarch64-linux），缺省为当前宿主。
选配文件 gitignored、只记本机；git 求值视图（CI/远端）见入库默认集。
改完 roam check <K> 验证，roam switch 生效。
EOF
}

cmd_module() (
  local action='' host_key='' names='' n f seed cur changed new_name preview=false keep=false
  [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ] && { module_usage; return 0; }
  [ "$#" -ge 1 ] || { module_usage >&2; die 'module: 缺少动作（init / list / enable / disable）'; }
  action="$1"
  shift
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --dry-run|--keep-selection)
        [ "$action" = migrate ] || die "$1 仅用于 module migrate"
        if [ "$1" = --dry-run ]; then preview=true; else keep=true; fi
        shift
        continue ;;
      --host)
        [ "$#" -ge 2 ] && [ -n "$2" ] || die 'module: --host 需要参数（主机键）'
        host_key="$2"
        shift 2
        continue
        ;;
      -h | --help) module_usage; return 0 ;;
      -*) die "module: 未知选项：$1" ;;
      *)
        [[ "$1" =~ ^[a-z][a-z0-9-]*$ ]] || die "非法模块名：$1"
        names="$names $1"
        ;;
    esac
    shift
  done
  names="${names# }"
  [ -n "${ROAM_REGISTRY_PATH:-}" ] || repo_check
  load_registry "$(registry_path)"
  [ -n "$host_key" ] || host_key="$(standalone_target)"
  check_attr "$host_key" >/dev/null
  if [ "$action" != list ] && [ "$preview" = false ]; then
    life_init "$host_key"
    life_lock
  fi
  f="$(local_file "$host_key")"
  case "$action" in
    migrate)
      [ -z "$names" ] || die 'module migrate 不接受模块名'
      migrate_selection "$host_key" "$preview" "$keep"
      ;;
    init)
      [ -z "$names" ] || die 'module init 不接受模块名（种子 = 当前有效选择）'
      [ -f "$f" ] && die "已存在 $f（要调整用 enable/disable；要重来先删文件）"
      seed="$(effective_selection "$host_key")" \
        || die "当前有效选择求值失败（$host_key 输出不可求值？修好后再 init）"
      # shellcheck disable=SC2086
      local_selection_write "$host_key" $seed
      printf 'roam: 已生成 %s（%s 层，种子 = 当前有效选择，行为无变化）\n' "$f" "$(printf '%s\n' "$seed" | grep -c . || true)"
      ;;
    list)
      local on eff group=''
      eff="$(effective_selection "$host_key")" || die "无法读取 $host_key 的有效选择，请检查 $f"
      if [ -f "$f" ]; then
        printf '主机键 %s · 本机选配 %s（%s 层启用）\n' "$host_key" "$f" "$(printf '%s\n' "$eff" | grep -c . || true)"
      else
        printf '主机键 %s · 无本机选配（入库默认集）\n' "$host_key"
      fi
      printf '%-4s %-18s %s\n' 'on?' '模块' '说明'
      n=0
      while [ "$n" -lt "${#REG_NAMES[@]}" ]; do
        if [ "$group" != "${REG_GROUPS[$n]}" ]; then
          group="${REG_GROUPS[$n]}"
          printf '\n[%s]\n' "$group"
        fi
        if sel_has "$eff" "${REG_NAMES[$n]}"; then on='✓'; else on='·'; fi
        printf '%-4s %-18s %s\n' "$on" "${REG_NAMES[$n]}" "${REG_DESC[$n]}"
        n=$((n + 1))
      done
      printf '通用开发环境始终启用。勾选表示显式选择，完整模块也可包含轻量模块的工具。\n'
      ;;
    enable | disable)
      [ -n "$names" ] || die "module $action: 至少给一个模块名（roam module list 查看）"
      # 校验全部名字后再动文件（要么全成、要么不动）
      # shellcheck disable=SC2086
      for new_name in $names; do
        module_lookup "$new_name" \
          || die "模块 $new_name 不在注册表（roam module list 查看；名字以 modules/registry.json 为准）"
      done
      if [ ! -f "$f" ]; then
        seed="$(effective_selection "$host_key")" \
          || die "当前有效选择求值失败（$host_key 输出不可求值？修好后再操作）"
        # shellcheck disable=SC2086
        local_selection_write "$host_key" $seed
        printf 'roam: 已生成 %s（种子 = 当前有效选择）\n' "$f"
      fi
      cur="$(local_selection_read "$host_key")" || die "无法读取 $f，未修改选配"
      changed=false
      # shellcheck disable=SC2086
      for new_name in $names; do
        if [ "$action" = enable ]; then
          if sel_has "$cur" "$new_name"; then
            printf 'roam: %s 已启用，跳过\n' "$new_name"
          else
            cur="$(printf '%s\n%s\n' "$cur" "$new_name")"
            changed=true
          fi
        else
          if sel_has "$cur" "$new_name"; then
            # grep -v 滤空输出时 rc=1，赋值在 set -e 下会静默中止——|| true 兜住
            cur="$(printf '%s\n' "$cur" | grep -vxF "$new_name" || true)"
            changed=true
          else
            printf 'roam: %s 未启用，无需停用\n' "$new_name"
          fi
        fi
      done
      if [ "$changed" = true ]; then
        cur="$(printf '%s\n' "$cur" | sed '/^$/d')"
        # shellcheck disable=SC2086
        local_selection_write "$host_key" $cur
        printf 'roam: 选配已更新（%s 层启用）。差异：\n' "$(printf '%s\n' "$cur" | grep -c . || true)"
        # shellcheck disable=SC2086
        for new_name in $names; do
          if [ "$action" = enable ]; then printf '  + %s\n' "$new_name"; else printf '  - %s\n' "$new_name"; fi
        done
        printf 'roam: 验证 roam check %s，生效 roam switch\n' "$host_key"
      else
        printf 'roam: 无变化\n'
      fi
      ;;
    *)
      module_usage >&2
      die "module: 未知动作：$action（init / list / migrate / enable / disable）"
      ;;
  esac
)
