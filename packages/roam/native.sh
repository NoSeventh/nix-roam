#!/usr/bin/env bash
# A temporary host toolchain. Keep user files and IPC, drop shell startup
# hooks, language environments, PATH overrides and exported Bash functions.
native_path() { printf '%s' '/usr/sbin:/usr/bin:/sbin:/bin'; }

native_lookup() {
  local PATH
  PATH="$(native_path)"
  type -P -- "$1"
}

cmd_native() (
  local PATH shell tool key
  local -a keep
  case "${1:-}" in
    -h|--help) echo '用法：roam native [--] [命令 [参数...]]（默认进入不加载启动文件的宿主 Bash）'; return 0 ;;
    --) shift ;;
  esac
  PATH="$(native_path)"
  export PATH
  shell="$(type -P bash)" || die '宿主缺少 Bash'
  keep=("PATH=$PATH" "SHELL=$shell" "HOME=$HOME")
  for key in USER LOGNAME TERM COLORTERM LANG LANGUAGE TZ DISPLAY WAYLAND_DISPLAY \
    XDG_RUNTIME_DIR DBUS_SESSION_BUS_ADDRESS SSH_AUTH_SOCK WSL_DISTRO_NAME WSL_INTEROP \
    LC_ALL LC_CTYPE LC_MESSAGES LC_TIME LC_COLLATE LC_NUMERIC LC_MONETARY; do
    if [ -n "${!key:-}" ]; then keep+=("$key=${!key}"); fi
  done
  if [ "$#" -eq 0 ]; then set -- bash; fi
  case "$1" in -*|*/*|*=*|'') die 'native 请指定宿主命令名，例如 roam native gcc --version' ;; esac
  tool="$(type -P -- "$1")" || { printf 'roam: 宿主未找到 %s\n' "$1" >&2; exit 127; }
  shift
  if [ "$tool" = "$shell" ]; then set -- --noprofile --norc "$@"; fi
  exec env -i "${keep[@]}" "$tool" "$@"
)

# Compare actual PATH, the user profile and the distribution without
# starting any of the commands being examined.
doctor_path() {
  local name current profile host source
  if [ "$#" -eq 0 ]; then
    for profile in "$HOME"/.nix-profile/bin/*; do
      if [ -f "$profile" ] && [ -x "$profile" ]; then set -- "$@" "${profile##*/}"; fi
    done
    [ "$#" -gt 0 ] || die '用户 profile 下没有命令，可指定命令名检查'
  fi
  printf '命令\t来源\t当前 PATH\t宿主\n'
  for name in "$@"; do
    case "$name" in -*|*/*|'') die '用法：roam doctor --path [命令名...]' ;; esac
    profile="$HOME/.nix-profile/bin/$name"
    current="$(type -P -- "$name" || true)"
    host="$(native_lookup "$name" || true)"
    if [ -z "$current" ]; then source=缺失
    elif [ -n "$host" ] && [ "$current" -ef "$host" ]; then source=宿主
    elif [ "$current" -ef "$profile" ]; then
      if [ -n "$host" ]; then source=Nix覆盖宿主; else source=Nix; fi
    else source=其他路径
    fi
    printf '%s\t%s\t%s\t%s\n' "$name" "$source" "${current:--}" "${host:--}"
  done
}
