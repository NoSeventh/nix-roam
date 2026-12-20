#!/usr/bin/env bash
# shellcheck disable=SC2030,SC2031,SC2329,SC2016
# shellcheck source=/dev/null
source "$(dirname "$0")/helpers.sh" || exit 1
cd "$WORK" || exit 1
export HOME="$WORK"
host="$WORK/host"
profile="$HOME/.nix-profile/bin"
mkdir -p "$host" "$profile" project
native_path() { printf "%s" "$WORK/host"; }
ln -s "$BASH" "$host/bash"
ln -s "$(type -P env)" "$host/env"
printf '#!%s\nprintf "%%s\\n" "$@"\n' "$BASH" > "$host/gcc"
printf '#!%s\nexit 42\n' "$BASH" > "$host/failed"
chmod +x "$host/gcc" "$host/failed"
for tool in gcc bash env user-only; do
  printf '#!%s\necho wrong >> "%s/wrong"\n' "$BASH" "$WORK" > "$profile/$tool"
  chmod +x "$profile/$tool"
done
cp "$profile/gcc" project/bash
echo 'echo wrong >> "$HOME/wrong"' > .bashrc
echo 'echo wrong >> "$HOME/wrong"' > .bash_profile
run_native() (
  export PATH="$WORK/project:$profile:$PATH" NIX_PATH=nix NIX_CONFIG=override \
    BASH_ENV="$HOME/.bashrc" ENV="$HOME/.bashrc" VIRTUAL_ENV=venv \
    NPM_CONFIG_PREFIX=custom CC=custom LD_LIBRARY_PATH=custom __HM_SESS_VARS_SOURCED=1
  cmd_native "$@"
)
out="$(run_native gcc 'a b' '--version' 'c&&d')"; rc=$?
expect_rc 'native：外部命令可用' 0 "$rc"
expect_eq 'native：透传参数' "$out" $'a b\n--version\nc&&d'
out="$(run_native bash -c 'echo "$PATH:$HOME:${CC-}${NIX_PATH-}${NIX_CONFIG-}${BASH_ENV-}${ENV-}${VIRTUAL_ENV-}${NPM_CONFIG_PREFIX-}${LD_LIBRARY_PATH-}${__HM_SESS_VARS_SOURCED-}"')"
expect_eq 'native：清理开发变量并保留家目录' "$out" "$host:$HOME:"
out="$(run_native <<<'echo "$PATH"')"
expect_eq 'native：无参数进入宿主 Bash' "$out" "$host"
out="$(run_native bash -ic 'echo "$PATH"' 2>/dev/null)"
expect_eq 'native：交互 Bash 不加载用户启动文件' "$out" "$host"
run_native -- failed; rc=$?
expect_rc 'native：保留退出码' 42 "$rc"
run_native user-only 2>/dev/null; rc=$?
expect_rc 'native：不回退用户命令' 127 "$rc"
run_native PATH=custom 2>/dev/null; rc=$?
expect_rc 'native：拒绝变量赋值' 1 "$rc"
out="$(PATH="$WORK/project:$profile:$host:$PATH" cmd_doctor --path gcc bash user-only env missing failed)"
expect_sub 'doctor --path：覆盖' "$out" $'gcc\tNix覆盖宿主'
expect_sub 'doctor --path：项目优先' "$out" $'bash\t其他路径'
expect_sub 'doctor --path：缺失' "$out" $'missing\t缺失'
expect_sub 'doctor --path：宿主' "$out" $'failed\t宿主'
expect_sub 'doctor --path：默认逐个比较' "$(PATH="$profile:$host:$PATH" cmd_doctor --path)" $'user-only\tNix'
[ ! -e wrong ] || bad '意外执行了用户程序或 shell 启动文件'
finish_tests
