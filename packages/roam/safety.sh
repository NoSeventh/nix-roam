#!/usr/bin/env bash
# Read-only. Reuse lifecycle validators in a subshell: life_error exits, and
# neither a checker diagnostic nor stripped rc bytes belong in this report.
# shellcheck disable=SC2154,SC2016  # Shared variables and jq filters.
safety_try() ( "$@" ) >/dev/null 2>&1

# Only the guarded, read-only scan uses this change detector. It never
# replaces content verification or supplies paths for a write.
safety_backup_stamp() {
  local dir
  local -a paths
  safety_try life_private snapshots 700 || return 1
  # Empty snapshot sets use the original baseline-only check.
  set -- snapshots/*
  [ "$#" -gt 0 ] || return 1
  life_present "$1" || return 1
  if life_present transactions/initial || life_present transactions/writer.lock; then return 1; fi
  for dir in transactions/prune-*; do
    if life_present "$dir"; then return 1; fi
  done
  paths=(snapshots)
  if life_present baseline; then paths+=(baseline); fi
  if life_present installation.json; then paths+=(installation.json); fi
  find -P "${paths[@]}" -xdev -maxdepth 3 -printf '%p\0%D:%i:%y:%m:%U:%G:%n:%s:%C@:%T@\0' |
    sha256sum
}

# Reuse the default retention plans. Keep paths, IDs and checker output out
# of the report, even when the history is incomplete or cannot be parsed.
safety_prune_counts() (
  local now logs journals migrations before after reuse=false
  export LC_ALL=C
  prune_mount_guard
  cd -P -- "$life_root" || exit 1
  [ -r . ] && [ . -ef "$life_root" ] || exit 1
  now="$(date +%s)" || die "无法读取时间"
  logs="$(prune_plan "$now" '' '' | awk '$1=="delete"{n++; b+=$8*512} END{printf "%d %.0f",n,b}')" || exit 1
  # history_plan validates every current snapshot and the installation before
  # resolving references. Only share a complete, unchanged scan with this report.
  before="$(safety_backup_stamp)" || before=''
  journals="$(history_plan transactions "$now" '' '')" || journals=null
  migrations="$(history_plan migrations "$now" '' '')" || migrations=null
  if [ -n "$before" ] && [ "$journals" != null ]; then
    prune_mount_guard
    [ . -ef "$life_root" ] || exit 1
    if after="$(safety_backup_stamp)" && [ -n "$after" ]; then
      if [ "$before" = "$after" ]; then reuse=true; else journals=null; fi
    fi
  fi
  printf '%s\n%s\n' "${journals:-null}" "${migrations:-null}" |
    jq -ser --arg log "$logs" --argjson reuse "$reuse" '
    select(length==2) |
    def candidates: if .==null then "-" else [.rows[]|select(.reason=="清理")]|length end;
    ($log|split(" ")|map(tonumber)) as $l |
    (if $reuse and (.[0].rows|type=="array") and (.[0].snapshots.refs|type=="array")
        and (.[0].snapshots.rows|type=="array")
     then (.[0].snapshots.rows|length) else "-" end) as $verified |
    [$l[0], (.[0].snapshots|candidates), (.[0]|candidates), (.[1]|candidates),
     ($l[1]+([.[0].snapshots, .[]]|map(.rows[]?|select(.reason=="清理")|.bytes)|add // 0)),
     $verified] | @tsv'
)

safety_history() {
  local summary='' logs snaps journals migrations bytes verified='' dir
  if life_present "$life_root" && command -v jq >/dev/null; then
    summary="$(safety_prune_counts 2>/dev/null)" || summary=''
  fi
  read -r logs snaps journals migrations bytes verified <<< "$summary"
  safety_backups "$verified"
  life_present "$life_root" || return 0
  for dir in "$life_tx"/prune-*; do
    life_present "$dir" || continue
    warn '发现清理暂存，请先核对 transactions/prune-*，不要直接删除'
    break
  done
  if [ -z "$verified" ]; then
    warn '无法统计历史清理候选，请核对 jq、状态目录和挂载边界'
    return
  fi
  if [ "$journals" = - ]; then warn '快照或恢复记录无法统计，请核对 roam prune --transactions --list'; fi
  if [ "$migrations" = - ]; then warn '迁移备份无法统计，请核对 roam prune --migrations --list'; fi
  out "  默认清理候选（份） 日志 $logs  快照 $snaps  恢复记录 $journals  迁移备份 $migrations  预计释放 $bytes B"
  if [[ "$logs$snaps$journals$migrations" = *[1-9]* ]]; then
    warn '有过期历史数据，可用 roam prune 分别加 --logs、--snapshots、--transactions 或 --migrations 及 --dry-run 预览'
  fi
}


safety_logs() {
  local dir="$1" file mode shared=0 unsafe=0
  if ! safety_try life_path "$dir"; then fail '日志目录经过链接或路径异常'; return; fi
  life_present "$dir" || return 0
  if ! safety_try life_state_dir "$dir" read || [ ! -r "$dir" ] || [ ! -x "$dir" ]; then
    fail '日志目录不可访问、属主或权限异常'
    return
  fi
  for file in "$dir"/*.log "$dir/mnt.lock"; do
    life_present "$file" || continue
    if [ -L "$file" ] || [ ! -f "$file" ] || [ ! -O "$file" ] ||
      ! mode="$(stat -c '%a:%h' "$file" 2>/dev/null)" || [[ "$mode" != *:1 ]]; then
      unsafe=$((unsafe+1))
    elif (( (8#${mode%:*} & 0022) != 0 )); then
      unsafe=$((unsafe+1))
    elif [ "$mode" != 600:1 ]; then
      shared=$((shared+1))
    fi
  done
  if [ "$unsafe" -gt 0 ]; then fail "日志或 mnt.lock 类型、属主、写权限异常 $unsafe 项"; fi
  if [ "$shared" -gt 0 ]; then warn "历史日志或 mnt.lock 权限非 0600 共 $shared 项，请核对"; fi
  if [ "$unsafe" -eq 0 ] && [ "$shared" -eq 0 ]; then ok '日志及挂载锁权限'; fi
}

# Only expose categories. Unknown names may contain private information.
safety_stages() {
  local dir name empty=0 unknown=0 builds=0 snapshots=0 plans=0
  for dir in "$life_tx/"* "$life_tx"/.[!.]* "$life_tx"/..?*; do
    life_present "$dir" || continue
    name="${dir##*/}"
    case "$name" in
      writer.lock|initial|restore.pending|uninstall.pending|uninstalled) continue ;;
      prune-*) continue ;; # Reported separately by safety_history.
      restore-complete.*|restore-cancelled.*|uninstall-complete.*)
        if safety_try life_empty_archive "$dir"; then
          empty=$((empty+1))
        elif ! safety_try life_private "$dir" 700 || ! safety_try life_private "$dir/record" 700; then
          unknown=$((unknown+1))
        fi
        continue ;;
    esac
    if [[ "$name" =~ ^record\.[a-zA-Z0-9]{8}$ ]] && safety_try life_private "$dir" 600; then
      builds=$((builds+1))
    elif ! safety_try life_private "$dir" 700; then
      unknown=$((unknown+1))
    elif [[ "$name" =~ ^build\.[a-zA-Z0-9]{8}$ ]]; then
      builds=$((builds+1))
    elif [[ "$name" =~ ^[0-9]{8}-[0-9]{6}\.[a-zA-Z0-9]{8}$ ]]; then
      snapshots=$((snapshots+1))
    elif [[ "$name" =~ ^(restore|uninstall)\.[a-zA-Z0-9]{8}$ ]]; then
      plans=$((plans+1))
    else
      unknown=$((unknown+1))
    fi
  done
  if [ "$empty" -gt 0 ]; then warn "空归档目录 $empty 项，可能在归档时中断，续做同类操作可复用"; fi
  if [ "$builds" -gt 0 ]; then warn "未发布的基线或安装记录 $builds 项，请保留暂存并核对引导日志"; fi
  if [ "$snapshots" -gt 0 ]; then warn "未发布快照 $snapshots 项，请保留暂存并运行 roam backup --verify 核对已发布备份"; fi
  if [ "$plans" -gt 0 ]; then warn "未发布的恢复或卸载计划 $plans 项，请核对操作进度，不要自行改名或删除"; fi
  if [ "$unknown" -gt 0 ]; then fail "未知或异常事务 $unknown 项，请保留现场并检查 transactions/，不要直接删除"; fi
}

safety_transactions() {
  local lock="$life_tx/writer.lock"
  if life_present "$lock"; then
    if safety_try life_private "$lock" 700; then
      warn 'writer.lock 存在，可能正在写入或锁已残留，请确认进程结束后复查'
    else
      fail 'writer.lock 类型、属主或权限异常'
    fi
  fi
  if life_present "$life_pending"; then fail '恢复未完成，请在仓库预览 bash packages/roam.sh restore --resume --dry-run'; fi
  if life_present "$life_removal"; then fail '卸载未完成，请在仓库预览 bash packages/roam.sh uninstall --resume --dry-run'; fi
  if life_present "$life_tx/initial"; then
    if life_present "$life_root/baseline"; then
      if ! command -v jq >/dev/null; then warn '已有基线和初始暂存，缺少 jq，无法核对'
      elif safety_try backup_initial_remainder check; then
        warn '基线已生成，初始暂存待收尾，请核对后重新运行 bash bootstrap/bootstrap.sh'
      else fail '首次引导暂存异常或与基线不符，请保留现场'; fi
    elif safety_try life_check_initial; then warn '首次引导暂存仍在，请核对日志后重新运行 bash bootstrap/bootstrap.sh'
    else fail '首次引导暂存异常，请保留现场'; fi
  fi
  safety_stages
  if life_present "$life_removed"; then
    if safety_try life_check_removed; then
      removed=true
      if life_present "$life_removed/installation.json"; then
        warn '重装归档未完成，请核对日志后重新运行 bash bootstrap/bootstrap.sh'
      else
        ok '已有完整卸载回执，保留备份'
      fi
    else fail '卸载回执与安装记录不符'; fi
  fi
}

safety_backups() {
  local verified="$1" dir count=0
  for dir in "$life_root/snapshots/"*; do
    if life_present "$dir"; then count=$((count+1)); fi
  done
  if ! life_present "$life_install"; then
    if life_present "$life_root/baseline"; then
      warn '已有基线但缺少安装记录，请核对首次激活结果'
    elif [ "$active" = true ]; then
      warn '当前世代无安装记录，旧安装可在仓库预览 bash packages/roam.sh backup --adopt --dry-run'
    else
      out '  暂无安装记录或基线'
    fi
    if [ "$count" = 0 ] && ! life_present "$life_root/baseline"; then return 0; fi
  fi
  if ! command -v jq >/dev/null; then warn '缺少 jq，跳过安装记录及备份校验'; return; fi
  if [ "$count" = 0 ] || [ "$verified" != "$count" ] ||
     life_present "$life_tx/initial" || life_present "$life_tx/writer.lock"; then
    if ! safety_try backup_read verify ''; then
      fail '安装记录或备份校验失败，请检查 roam backup --verify'
      return
    fi
  fi
  if life_present "$life_install"; then
    local reference dir_ref
    if ! reference="$(jq -er .reference "$life_install" 2>/dev/null)" ||
      ! dir_ref="$(restore_dir "$reference" 2>/dev/null)" || ! safety_try backup_check_record "$dir_ref"; then
      fail '安装记录与原始环境不一致'
    elif safety_try jq -e '.origin=="adopted"' "$life_install"; then
      ok '已接管旧安装，接管快照不代表安装前原件'
    else
      ok '安装记录与首次基线匹配'
      if safety_try jq -e '.previousGeneration != null' "$life_install"; then
        warn '安装前已有独立 Home Manager，请先核对 roam rollback --list'
      fi
    fi
    if [ "$removed" = false ] && [ "$active" = false ]; then warn '有安装记录但当前未激活 nix-roam，请核对回滚或卸载状态'; fi
  fi
  ok "备份完整性校验通过，快照 $count 份"
}

safety_loaders() {
  local rel file
  for rel in .bashrc .zshrc .config/fish/config.fish; do
    file="$HOME/$rel"
    if ! safety_try life_path "${file%/*}" || [ -L "$file" ]; then
      warn "$rel 经过链接，跳过加载段检查"
    elif life_present "$file"; then
      if ! safety_try life_plain "$file"; then
        warn "$rel 文件类型、权限或链接数异常，跳过加载段检查"
      elif grep -Eq 'nix-roam session|appended by nix-roam' "$file"; then
        if ! command -v jq >/dev/null; then warn "缺少 jq，跳过 $rel 加载段校验"
        elif ! safety_try uninstall_strip "$rel"; then warn "$rel 加载段重复、残缺或被修改，卸载将保留"
        elif [ "$removed" = true ]; then warn "$rel 卸载后仍有加载段"
        else ok "$rel 加载段完整"; fi
      elif grep -qF hm-session-vars.sh "$file" || { [ "$rel" = .bashrc ] && grep -qF nix-roam/bashrc "$file"; }; then
        warn "$rel 存在自定义会话加载，请自行核对"
      fi
    fi
  done
}

safety_credentials() {
  local file="$HOME/.config/nix/github-access-tokens.conf"
  if ! safety_try life_path "${file%/*}" || { life_present "$file" && ! safety_try life_private "$file" 600; }; then
    fail 'github-access-tokens.conf 路径或权限异常，应为本人独占的 0600 普通文件'
  else
    ok 'GitHub token 文件未设置或权限正常'
  fi
}

# Read only known profile pointers. Do not resolve arbitrary user links or
# compare against the installation-time generation (switch and GC are normal).
safety_profile() {
  local link root manifest
  if ! life_present "$HOME/.nix-profile"; then
    fail '缺少用户 profile ~/.nix-profile'
    return
  fi
  if [ ! -L "$HOME/.nix-profile" ] || [ "$(readlink "$HOME/.nix-profile")" != "$profiles/profile" ]; then
    warn '非标准用户 profile 路径，无法确认 home-manager-path'
    return
  fi
  link="$(readlink "$profiles/profile" || true)"
  if [[ ! "$link" =~ ^profile-[0-9]+-link$ ]]; then fail '用户 profile 登记异常'; return; fi
  root="$(readlink "$profiles/$link" || true)"
  if [[ ! "$root" =~ ^/nix/store/[a-z0-9]{32}-profile$ ]] || [ ! -d "$root" ]; then
    fail '用户 profile 世代无效'
    return
  fi
  manifest="$root/manifest.json"
  if ! command -v jq >/dev/null || [ ! -f "$manifest" ] || [ -L "$manifest" ]; then
    warn '需要 jq 和 JSON profile 才能核对 home-manager-path'
  elif ! safety_try jq -se 'length==1 and (.[0].elements|type=="object")' "$manifest"; then
    fail 'profile 清单损坏或格式异常'
  elif ! safety_try jq -e '.version==3' "$manifest"; then
    warn '非 v3 profile，请手动核对'
  elif safety_try jq -e --arg pkg "$package" '.elements."home-manager-path" | .active==true and .storePaths==[$pkg]' "$manifest"; then
    ok '用户 profile 的 home-manager-path 与激活世代一致'
  else
    fail 'profile 中 home-manager-path 缺失、未启用或与激活世代不符'
  fi
}

safety_links() {
  local names rel dest matched=0 changed=0 missing=0
  if ! names="$(cd "$tree" && find . \( -type f -o -type l \) -printf '%P\n')"; then
    fail '无法列出世代托管文件'
    return
  fi
  while IFS= read -r rel; do
    dest="$HOME/$rel"
    if [[ ! "$rel" =~ ^[a-zA-Z0-9_./@+-]+$ || "$rel" = *..* || "$rel" = mnt/* ||
          "$dest" = "$mnt_mount_point" || "$dest" = "$mnt_mount_point/"* ]] ||
      ! safety_try life_path "${dest%/*}"; then
      changed=$((changed+1))
    elif uninstall_link "$rel"; then
      matched=$((matched+1))
    elif life_present "$dest"; then
      changed=$((changed+1))
    else
      missing=$((missing+1))
    fi
  done <<< "$names"
  out "  托管链接匹配 $matched 项"
  if [ "$missing" -gt 0 ]; then warn "托管链接缺失 $missing 项"; fi
  if [ "$changed" -gt 0 ]; then warn "托管路径已被接管、目标不同或无法安全核对 $changed 项"; fi
}

safety_generation() {
  local current="$state/home-manager/gcroots/current-home" gen link package tree
  if ! safety_try life_path "${current%/*}" || ! safety_try life_path "$profiles"; then
    fail 'Home Manager 或 Nix profile 父目录异常'
    return
  fi
  if ! life_present "$current"; then
    if life_present "$profiles/home-manager"; then warn '有 Home Manager 登记但缺少 current-home'
    else out '  无当前 Home Manager 世代'; fi
    return
  fi
  gen="$(readlink "$current" || true)"
  if [[ ! "$gen" =~ ^/nix/store/[a-z0-9]{32}-home-manager-generation$ ]] || [ ! -x "$gen/activate" ]; then
    fail 'current-home 指向无效世代'
    return
  fi
  package="$(readlink "$gen/home-path" || true)"
  if [[ ! "$package" =~ ^/nix/store/[a-z0-9]{32}-home-manager-path$ ]] || [ ! -d "$package" ]; then
    fail '世代 home-path 异常'
    return
  fi
  if [ ! -x "$package/bin/roam" ]; then
    warn '当前为其他 Home Manager 配置，跳过 nix-roam 文件和 profile 比对'
    return
  fi
  active=true
  link="$(readlink "$profiles/home-manager" || true)"
  if [[ ! "$link" =~ ^home-manager-[0-9]+-link$ ]] || [ "$(readlink "$profiles/$link" || true)" != "$gen" ]; then
    fail 'Home Manager 登记与 current-home 不符'
  else
    ok 'Home Manager 登记与当前世代一致'
  fi
  tree="$(readlink "$gen/home-files" || true)"
  if [[ ! "$tree" =~ ^/nix/store/[a-z0-9]{32}-home-manager-files$ ]] || [ ! -d "$tree" ]; then
    fail '世代 home-files 异常'
    return
  fi
  safety_profile
  safety_links
}

safety_mounts() {
  local mounts target row found=false
  if ! mounts="$(findmnt -rn --nocanonicalize --output TARGET,FSTYPE 2>/dev/null)"; then
    warn '无法读取挂载表，跳过 SSHFS 检查'
    return
  fi
  for target in "$HOME/mnt/juno" "$mnt_mount_point"; do
    if [[ "$target" = *[[:space:]]* || "$target" = *\\* ]]; then
      warn '挂载点名称含特殊字符，无法核对'
      return
    fi
    while IFS= read -r row; do
      case "$row" in
        "$target fuse.sshfs") found=true; ok 'SSHFS 已挂载，卸载前请单独核对 roam mnt status' ;;
        "$target "*) found=true; warn '挂载点被非 SSHFS 文件系统占用' ;;
      esac
    done <<< "$mounts"
    if [ "$target" = "$mnt_mount_point" ]; then break; fi
  done
  if [ "$found" = false ]; then ok '未发现 SSHFS 挂载'; fi
}

doctor_safety() {
  local state="${XDG_STATE_HOME:-$HOME/.local/state}" active=false removed=false profiles
  profiles="$state/nix/profiles"
  out 'roam doctor --safety（只读）'
  life_paths "$(standalone_target)"
  safety_generation
  safety_logs "$life_root"
  if [ "$mnt_state_dir" != "$life_root" ]; then safety_logs "$mnt_state_dir"; fi
  if safety_try life_init "$life_host" read; then
    safety_transactions
    safety_history
  else
    fail '状态目录、备份目录或 installation.json 路径、属主或权限异常，跳过事务与备份校验'
  fi
  safety_credentials
  safety_loaders
  safety_mounts
}
