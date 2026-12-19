# Linux 和 WSL2 安装指南

[README](../README.md) 给出新机命令。推荐用 [bootstrap/bootstrap.sh](../bootstrap/bootstrap.sh) 进入，实际安装由 [bootstrap/linux.sh](../bootstrap/linux.sh) 完成。原有 `bash bootstrap/linux.sh` 和远程 `linux.sh` 入口仍可用。

两个远程入口都会先取得完整仓库。然后 `linux.sh` 负责预检、日志、构建和激活，并按需调用以下文件里的函数。

- [user.sh](../bootstrap/user.sh) 负责提权、用户切换和 WSL 默认用户设置。
- [nix.sh](../bootstrap/nix.sh) 负责安装模式、安装器、镜像信任、token 和 flakes。

辅助脚本只定义函数。单独运行它们不会安装环境。排查时仍用上述入口，以保留备份与恢复流程。

## 安装前

在仓库根运行 `bash bootstrap/bootstrap.sh --check`。也可在最后指定 `x86_64-linux` 或 `aarch64-linux`，必须与本机架构一致。预检不下载、不提权、不调用 Nix、不写日志。

- 检查平台、登录用户和目标家目录，确认锁文件存在并读取 [meta.json](../meta.json) 中的必需字段，报告工具路径、安装模式、磁盘空间和计划备份的普通文件。WSL1、NixOS 和非 Linux 系统会被拒绝。
- 有 `local.<架构>.json` 时，首次构建也会应用这份[选配](modules.md)。预检只报告文件是否存在。模块名、类型和 `host` 在 Nix 求值时验证。
- 预检通过仍需能访问安装器、flake 源码和缓存。预检不会测试密码，也不会估算构建所需空间。
- `path:./.` 会将本地检出复制进 Nix store。密钥、令牌等私有文件始终放在仓库外。

### 用户和仓库

建议以 `meta.json` 中的账号登录，家目录为 `/home/<用户名>`。使用自己的账号时先修改 `username`，再核对 [Git、SSH 和 Axon 账号](../home/personal.nix)、[操作别名](../home/common.nix)及[挂载账号](../packages/roam/mnt.sh)。这些个人设置独立于 `username`。

若目标账号已存在，请切换到它再运行。目标账号不存在时，正式安装可在 root 或能用 sudo 的交互终端询问是否建号、设密码、复制仓库并切换用户。WSL2 可另外选择合并 `/etc/wsl.conf` 的 `[user]` 默认用户，已有文件会备份。在 Windows 侧执行 `wsl --shutdown` 后重开生效。

远程入口默认取仓库到 `~/nix-roam`，可用 `CLONE_DIR` 指定其他目录。已有同仓库的 Git 克隆会直接复用，包括旧仓名克隆。请自行检查分支并按需 `git pull --ff-only`。其他同名路径会阻止安装。没有 Git 时用 curl 和 tar 解压 Gitee 的 master 压缩包。压缩包没有 Git 历史，重试时请进入解压目录运行本地脚本。

## 安装模式

`NIX_INSTALL_MODE` 默认值为 `auto`。若 PATH 中没有 Nix，脚本还会检查 `~/.nix-profile/bin/nix`。已有 Nix 时跳过安装器，检测到 daemon socket 优先选择 `multi`，否则当前用户可写 `/nix/store` 时选择 `single`。其余情况在有 systemd 和 sudo 时验证 `sudo -v`，通过则使用 `multi`，否则使用 `single`。

| 模式 | 首次安装 | 缓存信任 |
|---|---|---|
| `single` | 官方安装器 `--no-daemon` | 用户 `~/.config/nix/nix.conf` 和本次会话的 `NIX_CONFIG` |
| `multi` | Determinate 安装器，需要 systemd 和 sudo | `/etc/nix/nix.conf` 包含 `/etc/nix/nix.custom.conf` |

确定本机采用单用户模式时，可用 `NIX_INSTALL_MODE=single bash bootstrap/bootstrap.sh`。单用户模式若需要创建或修正 `/nix`，仍需一次管理员权限。有 sudo 时优先用它，否则可在交互终端用 `su -c`。远程执行时用 `bash <(curl …)` 保留终端输入。已有其他用户或系统维护的 Nix 时，请先确认安装模式和目录归属，不要直接修改属主。

## 一次引导做什么

1. 安装缺少的 Nix。
2. 从 `meta.json` 配置[国内镜像与社区缓存](mirrors.md)。
3. 可选输入 GitHub token。输入不回显，写入仓库外的 `~/.config/nix/github-access-tokens.conf`，权限为 `0600`。空输入或非交互运行会保留已有设置。
4. 启用 flakes。遇到已托管的 `nix.conf` 符号链接时跳过追加。激活后的设置及可选 `!include` 由 [nix-cn.nix](../home/nix-cn.nix) 管理。
5. 缺少 `home-manager` 命令时，用 `nix profile add` 安装本仓库锁定的 `homeConfigurations.<架构>.config.programs.home-manager.package`。已有命令会复用。
6. 用 `nix build --no-link` 构建本机 `activationPackage`。第 5、6 步都禁止更新锁文件。此时尚未移动下列四个用户文件。
7. 备份普通文件后执行 `home-manager switch -b backup --flake path:./.#<架构>`。最后在干净的 Bash 登录环境中检查 `nix` 是否可用。

### 备份与恢复

脚本将 `~/.bashrc`、`~/.gitconfig`、`~/.ssh/config` 和 `~/.profile` 中的普通文件移到同目录的 `.bak-年月日-时分秒` 文件。跳过符号链接，遇到重名备份就停止。Home Manager 另用 `.backup` 处理其他冲突，例如 `~/.config/nix/nix.conf`。

备份或激活失败时，脚本尝试恢复本次移动且原位置仍空的文件。新文件和悬空链接都会保留，原文件留在备份位置。已完成的安装、用户创建、Nix 设置和 Home Manager 世代可能仍然存在。激活成功后若仅登录自检失败，也会保留激活结果。详见[按阶段排障](troubleshooting.md)。

### 激活后

重开终端或执行 `exec bash -l`。Home Manager 管理 Bash，并通过 [session.nix](../home/session.nix) 的 `home.sessionPath` 保留 `~/.nix-profile/bin`。登录 shell 匹配或已有对应 rc 文件时，才会为 zsh、fish 追加会话加载段。请重开交互终端。fish 无 bass 时只加载 profile 路径。

日常使用 [roam](roam.md)。若只需手动切换且已装好 Home Manager，在仓库根运行 `home-manager switch --flake path:./.#x86_64-linux`，ARM64 换成 `aarch64-linux`。

## 旧版 Linux 迁移

从多系统版本的 **独立 Linux Home Manager** 迁移时，保留原有 `local.<架构>.json`，无需重装 Nix。原有九个模块名继续可用。注册表已升级到 v2，旧版 `roam module` 可能读不懂。取得新版仓库后，在仓库根使用检出中的命令完成一次过渡。

```bash
bash packages/roam.sh module list
bash packages/roam.sh check --build
bash packages/roam.sh switch
```

最后一条才会激活。重开终端后可直接使用 `roam`。通过当前引导安装的新机器可跳过这组命令。
