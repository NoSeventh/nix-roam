# nix-roam

在普通 Linux 桌面和 WSL2 上，用独立 Nix + Home Manager 管理同一套个人开发环境。发行版负责驱动、桌面会话和系统服务。两种架构共用 CLI 基础配置，图形应用和远程挂载按机器选装。

| 机器 | Home Manager 输出 | 仓库 CI |
|---|---|---|
| x86_64 Linux / WSL2 | `x86_64-linux` | 默认求值和构建、逐模块求值、全开构建 |
| ARM64 Linux | `aarch64-linux` | 默认求值 |

原 NixOS 桌面、NixOS-WSL 和 macOS 配置归档于 `archive/multi-platform`（`d4e6df9`）。需要查阅旧版时可用 `git show archive/multi-platform:README.md`。主线不再维护这些系统输出。

## 已在用旧版 Linux 配置

保留现有 `local.x86_64-linux.json` 或 `local.aarch64-linux.json`。原有九个模块名和架构输出名都可继续使用。注册表已升到 v2，第一次切换前请在仓库根使用新版脚本，避免旧的 `roam module` 读取新格式出错。

```bash
bash packages/roam.sh module list
bash packages/roam.sh check --build
bash packages/roam.sh switch
```

最后一条才会激活配置。无需重新安装 Nix。切换后重新打开终端，即可直接使用 `roam`。

## 初次安装

这是个人配置。运行前核对 [meta.json](meta.json) 中的 `username`，家目录应为 `/home/<用户名>`。Git 姓名、邮件、SSH 远端账号和个人别名在 [home/common.nix](home/common.nix)，挂载远端在 [mnt.sh](packages/roam/mnt.sh)，需按实际情况调整。

```bash
git clone https://gitee.com/qihaoxu/nix-roam.git ~/nix-roam
cd ~/nix-roam
# 核对用户名和个人配置后执行
bash bootstrap/linux.sh
```

也可使用已有的 `bash bootstrap/bootstrap.sh` 入口。确认仓库默认身份和配置适合本机后，可直接从 Gitee 引导。

```bash
bash <(curl -fsSL https://gitee.com/qihaoxu/nix-roam/raw/master/bootstrap/linux.sh)
```

引导会安装缺少的 Nix、配置缓存、可选写入 GitHub token、启用 flakes、备份冲突文件、安装 Home Manager 并激活。已有的 Bash、Git、SSH 配置可能被接管，请先备份，尤其注意把个人 SSH 主机配置合并回来。多用户和单用户安装、无 sudo 的处理见 [引导说明](docs/bootstrap.md)。不支持 WSL1。

已安装 Nix 和 Home Manager 时，也可直接在仓库根针对本机架构切换，ARM64 请将下方输出名换成 `aarch64-linux`。

```bash
home-manager switch --flake path:./.#x86_64-linux
```

## 按机器选择模块

默认安装 Bash、Git、SSH、Nixvim、Helix、Starship、Fastfetch、GCC、Rust、Go、uv、C++ ROOT、Typst 等。完整列表见 [CLI 工具](packages/cli-dev.nix)。Node.js、Python 科学计算环境和 R 由项目或发行版提供。

```bash
roam module list
roam module enable mnt android
roam check --build
roam switch
```

桌面端可按需启用 `input-method`、`terminals`、`browsers`、`dev`、`media`、`office`、`proxy`、`agents`。下面的命令只增加桌面输入法和终端。

```bash
roam module enable input-method terminals
roam switch
```

`input-method` 提供 Fcitx5 + Rime 雾凇拼音，默认小鹤双拼，激活后注销重登。`terminals` 会管理 Alacritty、Ghostty、Kitty 和 WezTerm 的配置，请先备份同名文件。详见 [模块与宿主要求](docs/modules.md)。

启用 `dev` 后，使用 `vim-classic` 启动经典 Vim。`vi`、`vim` 和 `nvim` 保持使用 Nixvim。

`roam module disable android` 可移除选配。增删模块只会修改 Git 忽略的 `local.<架构>.json`，执行 `roam switch` 后生效。每台机器使用独立检出。同一架构的桌面和 WSL2 如果共享检出，也会共用选配文件。

## 日常维护

在仓库根运行以下命令。`roam info`、`rollback`、`gc` 和 `mnt` 也可以在其他目录使用。

```bash
roam info
roam status
roam doctor
roam check x86_64-linux aarch64-linux
roam check --build
roam switch
roam rollback --list
roam rollback
roam gc --dry-run
roam flake --all
roam update nixpkgs nixvim
```

`roam update` 更新锁文件。请检查差异、验证并提交 `flake.lock`。`roam gc` 默认删除超过 14 天的旧用户世代，已删除世代不能直接回滚。详见 [roam 操作与排障](docs/roam.md) 和 [国内缓存与 npm](docs/mirrors.md)。

## 验证与维护

```bash
bash tests/run-all.sh
nix flake check
nix build --no-link .#homeConfigurations.x86_64-linux.activationPackage
nix build --no-link path:./.#homeConfigurations.x86_64-linux.activationPackage
```

`.#` 用 Git 视图验证默认值，`path:./.` 包含本机选配。构建不激活。`bash tests/linux-matrix.sh` 在临时目录检查当前 HEAD 的逐模块组合，加 `--build` 会构建全部模块并检查四款终端的配置，需要较多磁盘和网络流量。

- [维护规则](AGENTS.md) 和 [按日期记录的验证边界](docs/VALIDATION.md)
- [Gitee 主仓库](https://gitee.com/qihaoxu/nix-roam) · [GitHub 镜像](https://github.com/NoSeventh/nix-roam) · [同步和推送钩子](.github/SYNC.md)
- [许可证](LICENSE)
