#!/usr/bin/env bash
# Exercise the installed command outside a checkout with disposable state.
set -euo pipefail
repo="${ROAM_TEST_REPO:-$(cd "$(dirname "$0")/.." && pwd)}"
cli="$repo/packages/roam.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
trap 'echo "roam-safety: failed at line $LINENO" >&2' ERR
umask 077
export HOME="$work/home" XDG_STATE_HOME="$work/状态 dir" ROAM_LIB_DIR="$work/lib"
unset ROAM_MNT_MOUNT_POINT ROAM_MNT_STATE_DIR
cd "$work"
root="$XDG_STATE_HOME/nix-roam"
tx="$root/transactions"
current="$XDG_STATE_HOME/home-manager/gcroots/current-home"
profiles="$XDG_STATE_HOME/nix/profiles"
prefix="$work/store/01234567890123456789012345678901"
gen="$prefix-home-manager-generation"
pkg="$prefix-home-manager-path"
tree="$prefix-home-manager-files"
manifest="$prefix-profile/manifest.json"
token="$HOME/.config/nix/github-access-tokens.conf"
mkdir -p "$HOME" tools "$ROAM_LIB_DIR"
for file in "$repo"/packages/roam/*.sh; do
  sed "s|/nix/store/|$work/store/|g" "$file" > "$ROAM_LIB_DIR/${file##*/}"
done
for tool in nix nix-env git sudo curl ssh ssh-keygen sshfs nh home-manager mountpoint mktemp; do
  printf '#!%s\ntouch forbidden\nexit 91\n' "$BASH" > "tools/$tool"
done
printf '#!%s\n' "$BASH" > tools/findmnt
cat >> tools/findmnt <<'STUB'
[ "$*" = '-rn --nocanonicalize --output TARGET,FSTYPE' ] || exit 92
echo '/ ext4'
if [ -n "${MOUNT:-}" ]; then echo "$HOME/mnt/juno $MOUNT"; fi
STUB
chmod +x tools/*
count=0
canary="private$RANDOM$RANDOM"
check() {
  local rc=0 expected="$1" message="$2"
  shift 2
  PATH="$work/tools:$PATH" bash "$cli" doctor --safety "$@" > report 2>&1 || rc=$?
  test ! -e forbidden
  if grep -qF "$canary" report; then echo 'private fixture disclosed' >&2; exit 1; fi
  if [ "$rc" != "$expected" ] || ! grep -qF -- "$message" report; then
    cat report >&2
    echo "expected $expected $message" >&2
    exit 1
  fi
  count=$((count+1))
}
check 0 '0 项失败 / 0 项提醒'
check 1 '用法' --offline
check 1 '用法' --path
check 0 '未发现 SSHFS'
MOUNT=autofs check 0 '非 SSHFS'
MOUNT=fuse.sshfs check 0 'SSHFS 已挂载'
test ! -e "$XDG_STATE_HOME"
mkdir -p "$tx" "${token%/*}" "$HOME/.config/fish"
echo "$canary" > "$token"
check 0 '权限正常'
chmod 644 "$token"
check 1 'github-access-tokens.conf'
chmod 600 "$token"
ln "$token" alias
check 1 'github-access-tokens.conf'
unlink alias
mv "$token" private
mkfifo "$token"
check 1 'github-access-tokens.conf'
unlink "$token"
ln -s "$work/private" "$token"
check 1 'github-access-tokens.conf'
unlink "$token"
echo "$canary" > "$root/test.log"
chmod 644 "$root/test.log"
check 0 '非 0600 共 1 项'
chmod 666 "$root/test.log"
check 1 '写权限异常'
ln -s "$work/private" "$root/mnt.lock"
check 1 '写权限异常 2 项'
unlink "$root/test.log"
unlink "$root/mnt.lock"
mkdir "$tx/writer.lock"
check 0 'writer.lock 存在'
mkdir "$tx/restore.pending" "$tx/uninstall.pending"
check 1 'restore --resume --dry-run'
check 1 'uninstall --resume --dry-run'
rmdir "$tx/writer.lock" "$tx/restore.pending" "$tx/uninstall.pending"
mkdir "$tx/initial"
check 1 '首次引导暂存异常'
rmdir "$tx/initial"
# Classify interrupted publishing without printing names or modifying them.
mkdir "$tx/build.ABCDEFGH" "$tx/20260203-040506.12345678" "$tx/uninstall.00000000"
touch "$tx/record.12345678"
check 0 '未发布的基线或安装记录 2 项'
grep -q '未发布快照 1 项' report
grep -q '未发布的恢复或卸载计划 1 项' report
rmdir "$tx/build.ABCDEFGH" "$tx/20260203-040506.12345678" "$tx/uninstall.00000000"
unlink "$tx/record.12345678"
empty="$tx/restore-cancelled.12345678"
mkdir "$empty"
check 0 '空归档目录 1 项'
test -d "$empty"
echo private > "$empty/.$canary"
check 1 '未知或异常事务'
unlink "$empty/.$canary"
chmod 755 "$empty"
check 1 '未知或异常事务'
rmdir "$empty"
ln -s "$work" "$empty"
check 1 '未知或异常事务'
unlink "$empty"
mkdir "$tx/.$canary"
check 1 '未知或异常事务'
rmdir "$tx/.$canary"
mkdir "$tx/uninstalled"
check 1 '卸载回执与安装记录不符'
rmdir "$tx/uninstalled"
ln -s "$work" "$root/baseline"
check 1 '跳过事务与备份校验'
unlink "$root/baseline"
echo "$canary" > "$root/installation.json"
check 1 '安装记录或备份校验失败'
unlink "$root/installation.json"
printf '%s\n# >>> nix-roam session >>>\n' "$canary" > "$HOME/.zshrc"
check 0 '.zshrc 加载段重复、残缺或被修改'
echo '# <<< nix-roam session <<<' >> "$HOME/.zshrc"
cp "$HOME/.zshrc" "$HOME/.config/fish/config.fish"
cat "$HOME/.zshrc" >> "$HOME/.config/fish/config.fish"
check 0 'config.fish 加载段重复'
unlink "$HOME/.zshrc"
unlink "$HOME/.config/fish/config.fish"
mkdir -p "${current%/*}" "$profiles" "$gen" "$pkg/bin" "$tree" "${manifest%/*}"
ln -s "$work/$canary" "$current"
check 1 'current-home 指向无效世代'
ln -sfn "$gen" "$current"
ln -s "$pkg" "$gen/home-path"
ln -s "$tree" "$gen/home-files"
ln -s "$BASH" "$gen/activate"
check 0 '其他 Home Manager'
ln -s "$BASH" "$pkg/bin/roam"
ln -s "$profiles/profile" "$HOME/.nix-profile"
ln -s profile-4-link "$profiles/profile"
ln -s "$prefix-profile" "$profiles/profile-4-link"
ln -s home-manager-2-link "$profiles/home-manager"
touch "$tree/.bashrc"
ln -s "$tree/.bashrc" "$HOME/.bashrc"
jq -n --arg pkg "$pkg" --arg url "$canary" \
  '{version:3,elements:{"home-manager-path":{active:true,storePaths:[$pkg]},other:{url:$url}}}' > "$manifest"
check 1 'Home Manager 登记与 current-home 不符'
ln -s "$gen" "$profiles/home-manager-2-link"
check 0 '托管链接匹配 1 项'
check 0 'backup --adopt --dry-run'
# A real adoption followed by independent changes to the record and snapshot.
mkdir checkout
(
  cd checkout
  touch flake.nix meta.json flake.lock
  bash "$cli" backup --adopt >/dev/null
)
record="$root/installation.json"
snap="$root/snapshots/$(jq -er .reference "$record")"
check 0 '已接管旧安装'
cp "$record" saved
jq '.generation="invalid"' saved > "$record"
check 1 '安装记录与原始环境不一致'
jq '.user="not the login user"' saved > "$record"
check 1 '安装记录与原始环境不一致'
jq '.manifestSha256="invalid"' saved > "$record"
check 1 '安装记录或备份校验失败'
mv saved "$record"
mv "$snap" saved
check 1 '安装记录或备份校验失败'
mv saved "$snap"
mv "$snap/files/0" blob
ln -s "$work/private" "$snap/files/0"
check 1 '安装记录或备份校验失败'
unlink "$snap/files/0"
mv blob "$snap/files/0"
check 0 '快照 1 份'
unlink "$HOME/.bashrc"
check 0 '托管链接缺失 1 项'
ln -s "$work/$canary" "$HOME/.bashrc"
check 0 '目标不同'
echo '{"version":3,"elements":{}}' > "$manifest"
check 1 'home-manager-path 缺失'
echo "$canary" > "$manifest"
check 1 'profile 清单损坏'
ln -sfn "$work/$canary" "$profiles/profile"
check 1 '用户 profile 登记异常'
echo "roam-safety: $count passed, 0 failed"
