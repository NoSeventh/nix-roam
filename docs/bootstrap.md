# Linux 和 WSL2 安装指南

[README](../README.md) 给出新机命令。推荐用 [bootstrap/bootstrap.sh](../bootstrap/bootstrap.sh) 进入，实际安装由 [bootstrap/linux.sh](../bootstrap/linux.sh) 完成。原有 `bash bootstrap/linux.sh` 和远程 `linux.sh` 入口仍可用。

两个远程入口都会先取得完整仓库。然后 `linux.sh` 负责预检、日志、构建和激活，并按需调用以下文件里的函数。

- [user.sh](../bootstrap/user.sh) 负责提权、用户切换和 WSL 默认用户设置。
- [nix.sh](../bootstrap/nix.sh) 负责安装模式、安装器、镜像信任、token 和 flakes。

辅助脚本只定义函数。单独运行它们不会安装环境。排查时仍用上述入口，以保留备份与恢复流程。

## 安装前

在仓库根运行 `bash bootstrap/bootstrap.sh --check`。也可在最后指定 `x86_64-linux` 或 `aarch64-linux`，必须与本机架构一致。预检不下载、不提权、不调用 Nix、不写日志。

- 检查平台、登录用户和目标家目录，确认锁文件存在并读取 [meta.json](../meta.json) 中的必需字段，报告工具路径、安装模式、磁盘空间和计划备份的普通文件。WSL1、NixOS 和非 Linux 系统会被拒绝。
- 有 `local.<架构>.json` 时，首次构建也会应用这份[选配](modules.md)。预检检查文件类型及常见敏感字段。模块名、类型和 `host` 在 Nix 求值时验证。
- 预检通过后，缺失的安装器、flake 源码和构建依赖仍需联网获取。详见[宿主要求](portability.md)。预检不会测试密码，也不会估算构建所需空间。
- `path:./.` 会将本地检出复制进 Nix store。密钥、令牌等私有文件始终放在仓库外。引导会在调用 Nix 前检查[常见凭据及用户配置路径](host-safety.md)。

### 用户和仓库

建议以 `meta.json` 中的账号登录，家目录默认是 `/home/<用户名>`。家目录在别处时，在同一 JSON 对象中增加一行，例如 `"homeDirectory": "/srv/users/alice",`（放在其他字段前）。用绝对路径，每段仅允许英文字母、数字和 `_@.+-`，避开空段、`.` 和 `..`。配置要与登录时的 `$HOME` 一致。引导和 flake 共用此值，切换前无需通过环境变量传参。使用自己的账号时先修改 `username`，再核对 [Git、SSH 和 Axon 账号](../home/personal.nix)、[操作别名](../home/common.nix)及[挂载账号](../packages/roam/mnt.sh)。这些个人设置独立于 `username`。

若目标账号已存在，请切换到它再运行。账号不匹配时，默认入口在写日志或请求提权前退出。不要用 sudo 启动普通用户的 Home Manager 安装。

远程入口默认取仓库到 `~/nix-roam`，可用 `CLONE_DIR` 指定其他目录。已有同仓库的 Git 克隆会直接复用，包括旧仓名克隆。请自行检查分支并按需 `git pull --ff-only`。其他同名路径会阻止安装。没有 Git 时用 curl 和 tar 解压 Gitee 的 master 压缩包。压缩包没有 Git 历史，重试时请进入解压目录运行本地脚本。

## 管理员选项

在可信的本地检出操作，先核对 `meta.json` 中的账号、家目录、缓存地址和公钥。所有选项写在架构参数前。以下命令用于不同场景，按需选择。

| 命令 | 效果 |
|---|---|
| `bash bootstrap/bootstrap.sh --check --create-user` | 预览建号计划。只检查当前可见条件，无法代替新账号的登录检查 |
| `bash bootstrap/bootstrap.sh --create-user` | 在交互终端确认后创建普通账号、设置密码、尝试复制检出并切换用户继续安装 |
| `bash bootstrap/bootstrap.sh --create-user --grant-admin` | 建号时额外尝试加入 sudo 和 wheel 组。实际权限取决于宿主策略 |
| `bash bootstrap/bootstrap.sh --create-user --wsl-default` | 仅 WSL2 可用。建号时备份并合并 `/etc/wsl.conf` 的默认用户，Windows 侧执行 `wsl --shutdown` 后重开生效 |
| `bash bootstrap/bootstrap.sh --configure-daemon` | 允许引导流程为已有多用户安装补充系统缓存信任。后续仍会构建并激活 |

建号需要 root 或系统 sudo。目标用户或家目录已存在时拒绝建号，包括悬空链接。`--grant-admin` 和 `--wsl-default` 可以一起使用，都需要 `--create-user`。WSL 配置为链接或备份路径已占用时跳过修改并提示。新用户缺少提权能力时，引导可在建号阶段为单用户安装创建缺失的 `/nix`。

建号、设置密码、管理组和系统配置调整独立于 Home Manager 世代。后续步骤失败时不会自动删除账号或撤销系统设置。账号已经创建时请以新账号登录，检查现有状态后从普通入口继续。

## 安装模式

`NIX_INSTALL_MODE` 默认值为 `auto`。若 PATH 中没有 Nix，依次检查 `~/.nix-profile/bin` 和 `/nix/var/nix/profiles/default/bin`。

- 发现 Nix 时，daemon socket 存在或现有 `/nix/store` 不可写会选 `multi`，其余选 `single`。正式引导先验证 store 连接。已有 store 却找不到 Nix 或连接失败时停止，请先恢复原安装。
- 复用可用的 daemon 无需 systemd 或 sudo。默认沿用已有信任设置。只有显式指定 `--configure-daemon` 且配置不完整时才尝试用 sudo 补充。无法提权时保留原设置，部分镜像可能被忽略。
- 全新安装时，存在管理员预先准备的空 `/nix` 会选择 `single`。目录不存在时，有 systemd 和 sudo 才在正式引导时验证 `sudo -v`。通过选择 `multi`，否则选择 `single`。全新多用户安装会配置 daemon 缓存信任。

| 模式 | 首次安装 | 缓存信任 |
|---|---|---|
| `single` | 官方安装器 `--no-daemon` | 用户 `~/.config/nix/nix.conf` 和本次会话的 `NIX_CONFIG` |
| `multi` | Determinate 安装器，需要 systemd 和 sudo | `/etc/nix/nix.conf` 包含 `/etc/nix/nix.custom.conf` |

确定使用单用户模式时，可用 `NIX_INSTALL_MODE=single bash bootstrap/bootstrap.sh`。目录缺失时，脚本优先用宿主 sudo 创建 `/nix`，无 sudo 时可在交互终端使用 su。远程执行时用 `bash <(curl …)` 保留终端输入。首次安装仅复用当前账号拥有、可读写且可进入的真实空目录。已有文件、符号链接、其他用户的目录或非空目录都会阻止新装，脚本不会替已有目录更改属主。遇到旧安装先恢复 Nix 命令或联系管理员核对。

## 一次引导做什么

1. 新机先暂存[首次安装前的配置](backup.md#新机首次安装)，再安装缺少的 Nix。
2. 从 `meta.json` 配置[国内镜像与社区缓存](mirrors.md)。
3. 可选输入 GitHub token。输入不回显，写入仓库外的 `~/.config/nix/github-access-tokens.conf`，权限为 `0600`。空输入或非交互运行会保留已有设置。更新时在同目录写入私有临时文件，更名成功后生效。
4. 启用 flakes。遇到已托管的 `nix.conf` 符号链接时跳过追加。激活后的设置及可选 `!include` 由 [nix-cn.nix](../home/nix-cn.nix) 管理。
5. 缺少 `home-manager` 命令时，用 `nix profile add` 安装本仓库锁定的 `homeConfigurations.<架构>.config.programs.home-manager.package`。已有命令会复用。
6. 用 `nix build --no-link` 构建本机 `activationPackage`。第 5、6 步都禁止更新锁文件。从产物中取得 jq、GNU mv、Bash 和 env，用 jq 核对引导阶段解析的字段。生成并校验首次安装的基线清单。此时尚未移动下列三个用户文件。
7. 备份普通文件后执行 `home-manager switch -b backup --flake path:./.#<架构>`。首次激活成功后写入安装记录，最后在干净的 Bash 登录环境中检查 `nix` 是否可用。

### 备份与恢复

[基线和手动快照](backup.md)保存在检出外，重复引导不会刷新基线。原有的同目录备份机制继续保留。[安全卸载后重装](uninstall.md#完成和重装)会归档上一轮基线并采集新的原始配置。

若在发布基线后中断，先用 `bash packages/roam.sh doctor --safety` 核对[事务状态](host-safety.md#中断后的事务判断)。正式重试在构建后、移动用户文件前[核验并完成收尾](backup.md#初始暂存收尾)，保留原始基线。不要删除 `transactions/initial/` 来绕过校验。

脚本将 `~/.gitconfig`、`~/.ssh/config` 和 `~/.profile` 中的普通文件移到同目录的 `.bak-年月日-时分秒` 文件。跳过符号链接，遇到重名备份就停止。`~/.bashrc` 原地保留（不移走），激活后只在末尾追加带标记的加载段。Home Manager 另用 `.backup` 处理其他冲突，例如 `~/.config/nix/nix.conf`。存在卸载归档时会用 `.backup-年月日-时分秒`，避免与原有 `.backup` 重名。

备份或激活失败时，脚本尝试恢复本次移动且原位置仍空的文件。新文件和悬空链接都会保留，原文件留在备份位置。已完成的安装、用户创建、Nix 设置和 Home Manager 世代可能仍然存在。激活成功后若仅登录自检失败，也会保留激活结果。详见[按阶段排障](troubleshooting.md)。

### 激活后

重开终端或执行 `exec bash -l`。Home Manager 托管 `~/.profile`、`~/.bash_profile` 与 `~/.config/nix-roam/bashrc`，并通过 [session.nix](../home/session.nix) 和[路径排序](portability.md#命令由谁提供)让用户 profile 优先于常见系统目录。激活时 [加载脚本](../home/session-loader.bash)在 `~/.bashrc` 末尾幂等追加守卫加载段（缺失时安全创建；保留原有内容、符号链接、硬链接和不适合追加的文件）。登录 shell 匹配或已有对应 rc 文件时，才会为 zsh、fish 追加会话加载段。新的加载段有成对的 nix-roam 标记。请重开交互终端。fish 无 bass 时只加载 profile 路径。

日常使用 [roam](roam.md)。若只需手动切换且已装好 Home Manager，在仓库根运行 `home-manager switch --flake path:./.#x86_64-linux`，ARM64 换成 `aarch64-linux`。

## 旧版 Linux 迁移

适用于已通过旧版 nix-roam 管理的独立 Linux 或 WSL2，包括从多平台版本升级的独立 Home Manager 环境。新机器直接安装即可。**每台旧机器使用自己的检出迁移一次**，先保留原来的 `local.<架构>.json`，即使原先没有此文件也可迁移。

先更新仓库，在仓库根运行新版脚本。已安装的旧 `roam` 可能还没有 `migrate` 命令。

```bash
bash packages/roam.sh module migrate --dry-run
bash packages/roam.sh module migrate
bash packages/roam.sh module list
bash packages/roam.sh check --build
bash packages/roam.sh switch
```

预览不写文件。第二条命令备份并更新本机选配，只有最后一条激活。重开终端后可直接用 `roam`。如要直接采用较小的通用开发环境，保留原来的显式模块名并放弃原基础环境中的专项工具，请将前两条命令都加上 `--keep-selection`。此选项也会接受新版 `media` 的较小范围。

| 旧环境 | 常规迁移的处理 |
|---|---|
| 全部旧机器 | 补齐 `science cpp rust go writing`，保留 ROOT、Lean、扩展构建工具、Go、Rust、Typst 与 Pandoc |
| 未选 `agents` 或 `media` | 分别补齐 `agents-cli` 或 `media-cli`，保留原有命令行工具 |
| 已选 `media` | 保留 `media`，再加 `creative engineering`，保留绘图、录屏和 CAD 等工具 |
| 已选 `office` | 保留原办公应用。旧版未提供可执行 TeX 环境，按需另选 `latex` |
| 其他显式模块 | 原样保留。只有原先选过 `android` 的机器才会继续安装它 |

原文件备份在 `${XDG_STATE_HOME:-$HOME/.local/state}/nix-roam/backups/`，命令会打印具体位置。备份位于检出外。原先没有文件时只新建选配。迁移会保留其他字段并写入 `"layout": "scenarios-v1"`。同一文件再次迁移会跳过，不会重新启用后来主动关闭的工具。未知模块、错误架构、损坏的文件和符号链接会阻止迁移。

Home Manager 在写入前检查上一代。检测到含 `roam` 的旧世代且新配置未确认迁移时，会停止激活并提示迁移，直接用 `home-manager switch` 也适用。请使用包含本机选配的 `path:./.`。新机没有旧世代，重新安装系统或更换家目录后需自己确认是否要恢复旧工具。

若要撤销未激活的迁移，先另存当前选配，再把备份复制回原位置。原先没有文件时移走新文件。如果已经激活，先用 [roam rollback](roam.md#世代管理) 选择原世代，再恢复对应的选配和仓库版本。回滚世代本身不会还原 Git 检出或选配文件。
