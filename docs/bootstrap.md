# Linux 初次引导

[bootstrap/linux.sh](../bootstrap/linux.sh) 可在普通 Linux 和 WSL2 上直接运行。[bootstrap/bootstrap.sh](../bootstrap/bootstrap.sh) 兼容旧入口。两个入口都拒绝非 Linux 和存在 `/etc/NIXOS` 的系统，Linux 脚本还会检查 WSL1 和目标架构。已有配置日常更新使用 [roam](roam.md)。

## 检出和用户

仓库外运行时，脚本默认取仓库到 `~/nix-roam`，可用 `CLONE_DIR` 指定目录。有 Git 时优先克隆，缺少 Git 时使用 Gitee 的 master 压缩包。检测到同仓库的已有克隆时直接复用，包括旧仓名克隆，更新需自行执行 `git pull --ff-only`。其他同名目录会触发退出。

登录用户必须与 [meta.json](../meta.json) 中的 `username` 一致。建议在首次运行前改为本机用户名。目标账号已存在时请登录该账号，脚本不改动已有账号。缺少目标账号时，有权限的交互终端可选择建号、设置密码、复制仓库并切换用户继续安装。WSL 可另外选择合并 `/etc/wsl.conf` 的 `[user]` 默认用户配置，原文件会备份，重启 WSL 后生效。

## 安装流程

1. **安装 Nix**。默认 `NIX_INSTALL_MODE=auto`，有 systemd 且 `sudo -v` 成功时采用 Determinate 多用户安装，否则使用官方单用户安装。可手动指定 `multi` 或 `single`。已有 Nix 时跳过安装，请确保选用的模式符合现有安装。
2. **配置镜像**。从 `meta.json` 读取缓存列表和公钥。单用户安装在安装器运行前就通过 `NIX_CONFIG` 设置镜像和连接超时。[缓存说明](mirrors.md) 记录了 daemon 和用户配置的分工。
3. **可选配置 GitHub token**。交互输入不回显，写入仓库外的 `~/.config/nix/github-access-tokens.conf`，权限 0600。空输入沿用旧值。
4. **开启 flakes**。已有 Home Manager 托管的 `nix.conf` 符号链接时跳过直接追加。由 [home/default.nix](../home/default.nix) 和 [home/nix-cn.nix](../home/nix-cn.nix) 维护选项和可选 include。
5. **备份冲突文件**。普通文件 `~/.bashrc`、`~/.gitconfig`、`~/.ssh/config`、`~/.profile` 会复制为带时间戳的备份并从原位置移除。已托管的符号链接跳过此步骤。激活后请核对原有 SSH 主机条目。
6. **安装 Home Manager**。缺少命令时通过 `nix profile install` 安装。
7. **激活并自检**。使用 `home-manager switch -b backup --flake path:./.#<架构>`，然后用干净的 Bash 登录环境检查 `nix` 能否从 PATH 找到。

单用户模式仍需一次 root 权限来创建或修正 `/nix`。优先使用 sudo，没有 sudo 时支持交互式 `su -c`。用 `bash <(curl …)` 可保留终端输入。无法提权时脚本给出手动处理命令。请先阅读输出，避免误改其他用户维护的 Nix 安装。

## Shell 和日志

Bash 由 Home Manager 管理。`home.sessionPath` 显式保留 `~/.nix-profile/bin`，避免覆盖登录脚本后丢失单用户 Nix。激活时仅在登录 shell 匹配或对应 rc 已存在时，为 zsh 和 fish 幂等追加会话加载段。fish 无 bass 时只保证 profile 路径，完整环境变量需配合 bass。

安装日志位于 `${XDG_STATE_HOME:-$HOME/.local/state}/nix-roam/linux-*.log`。脚本不会把 token 写入日志。
