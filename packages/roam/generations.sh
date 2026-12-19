#!/usr/bin/env bash
# Sourced by packages/roam.sh; globals are shared across command files.
# shellcheck disable=SC2034
# --- 2. home-manager 世代解析（standalone 侧 status/rollback 共用）---
# 行样例：`2026-09-28 01:17 : id 21 -> /nix/store/xxx-home-manager-generation (current)`
# 新→旧排列；填平行数组 GEN_DATES/GEN_IDS/GEN_PATHS 与当前下标 GEN_CURRENT；
# 无世代或找不到 (current) 标记时返回 1。
load_hm_generations() {
  GEN_DATES=()
  GEN_IDS=()
  GEN_PATHS=()
  GEN_CURRENT=''
  local line seg date id path i=0
  while read -r line; do
    [ -n "$line" ] || continue
    date="${line%% : id*}"
    seg="${line#* : id }"
    id="${seg%% ->*}"
    path="${seg##* -> }"
    case "$path" in
      *" (current)")
        path="${path% (current)}"
        GEN_CURRENT=$i
        ;;
    esac
    GEN_DATES[i]="$date"
    GEN_IDS[i]="$id"
    GEN_PATHS[i]="$path"
    i=$((i + 1))
  done <<EOF
$(home-manager generations 2>/dev/null)
EOF
  [ -n "$GEN_CURRENT" ] || return 1
}

# 调用者先 load_hm_generations，确保诊断和漂移比较使用同一组世代。
# 填 DRIFT_EXPECTED / DRIFT_CURRENT / DRIFT_VERDICT，standalone 另附 DRIFT_DETAIL。
compute_drift() {
  DRIFT_EXPECTED=''
  DRIFT_CURRENT=''
  DRIFT_VERDICT=''
  DRIFT_DETAIL=''
  local j seen_hist=false attr active_link active
  attr="$(host_attr)" || return 1
  DRIFT_EXPECTED="$(nix eval "$@" --raw "path:./.#$attr.outPath")" || return 1
  DRIFT_CURRENT="${GEN_PATHS[$GEN_CURRENT]}"
  DRIFT_DETAIL="世代 id ${GEN_IDS[$GEN_CURRENT]}（${GEN_DATES[$GEN_CURRENT]}）"
  # HM CLI 可先登记世代，再运行激活脚本。迁移检查失败时，登记与实际激活会分离。
  active_link="${XDG_STATE_HOME:-$HOME/.local/state}/home-manager/gcroots/current-home"
  if [ -L "$active_link" ]; then
    active="$(readlink -f "$active_link")" || return 1
    if [ "$active" != "$DRIFT_CURRENT" ]; then
      DRIFT_CURRENT="$active"
      DRIFT_DETAIL="与登记的 $DRIFT_DETAIL 不同"
      DRIFT_VERDICT='激活记录不一致，请检查上次切换的日志和迁移提示'
      return 0
    fi
  fi
  # 注意：rollback 的 activate 会把旧内容登记为新世代号，因此「检出是否激活过」
  # 要看它是否等于任一世代路径，而不是只比最新一条。
  j=0
  while [ "$j" -lt "${#GEN_PATHS[@]}" ]; do
    if [ "${GEN_PATHS[$j]}" = "$DRIFT_EXPECTED" ]; then
      seen_hist=true
      break
    fi
    j=$((j + 1))
  done
  if [ "$DRIFT_EXPECTED" = "$DRIFT_CURRENT" ]; then
    DRIFT_VERDICT='一致（运行环境 = 检出）'
  elif [ "$seen_hist" = true ]; then
    DRIFT_VERDICT="已回滚或检出已回退（检出对应历史世代 id ${GEN_IDS[$j]}；roam switch 可前进回检出）"
  else
    DRIFT_VERDICT='漂移（检出有未激活的变化；roam switch 生效）'
  fi
}
