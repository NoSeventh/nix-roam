# nix-roam

用独立 Nix + Home Manager 在 **Linux 桌面和 WSL2** 上复用个人开发环境。默认安装命令行工具，图形应用、输入法和远程挂载按机器选装。发行版负责驱动、桌面会话和系统服务。

## 新机安装

**每台新机器运行一次 `bash bootstrap/bootstrap.sh`，成功后首次激活就完成了。** 无需再执行 `bash packages/roam.sh switch`。已有旧版 Linux 配置可直接看[迁移步骤](docs/bootstrap.md#旧版-linux-迁移)。

准备 Bash、Git 和 curl。用日常登录账号在 Linux 家目录下操作，WSL2 也一样。脚本按本机架构选择 `x86_64-linux` 或 `aarch64-linux`。

```bash
git clone https://gitee.com/qihaoxu/nix-roam.git ~/nix-roam
cd ~/nix-roam
bash bootstrap/bootstrap.sh --check
```

预检只读。确认 [meta.json](meta.json) 的 `username` 与 `id -un` 一致，家目录为 `/home/<用户名>`。默认账号是 `xuqihao`，换账号需修改 `username`。另请核对 [Git 身份和 SSH 设置](home/common.nix)，并为已有配置保留一份独立备份。

```bash
bash bootstrap/bootstrap.sh
```

脚本安装缺少的 Nix 和 Home Manager，配置缓存并构建环境。GitHub token 提示可直接回车跳过。构建成功后才备份现有的 Bash、Git、SSH 和 profile 普通文件并激活。完成后**重开终端**，检查原先的 SSH 主机配置是否需要合并。

```bash
cd ~/nix-roam
roam info
roam status
roam module list
```

确认默认账号与个人设置都适用时，也可直接从 Gitee 引导。

```bash
bash <(curl -fsSL https://gitee.com/qihaoxu/nix-roam/raw/master/bootstrap/bootstrap.sh)
```

[安装模式、无 sudo 和旧入口](docs/bootstrap.md) · [安装失败与配置恢复](docs/troubleshooting.md) · [国内缓存和 npm](docs/mirrors.md)

## 按机器选装

基础环境包含 Bash、Git、SSH、Nixvim、Helix、Starship、Fastfetch、GCC、Rust、Go、uv、C++ ROOT 和 Typst 等。参见 [CLI 软件包](packages/cli-dev.nix) 和 [工具配置](home/common.nix)。Node.js、Python 科学计算环境和 R 由项目或发行版提供。

只需要基础环境时可跳过本节。桌面端例如要启用输入法和终端，先备份原配置，再在仓库根运行以下命令。

```bash
roam module enable input-method terminals
roam check --build
roam switch
```

输入法默认使用 Fcitx5 + Rime 雾凇拼音的小鹤双拼，激活后注销重登。`roam module disable terminals` 可取消终端模块，下次切换后生效。其余选项和宿主要求见[全部 10 个模块](docs/modules.md)。

选配只写入 Git 忽略的 `local.<架构>.json`。文件存在时以它为准，缺失时只加载基础环境。同架构的 WSL2 和桌面端请各用一份仓库，以便独立选择。

## 日常维护

| 任务 | 在仓库根执行 |
|---|---|
| 取得仓库更新 | `git pull --ff-only` |
| 只构建本机配置 | `roam check --build` |
| 应用配置或模块改动 | `roam switch` |
| 对比当前世代、诊断环境 | `roam status`、`roam doctor` |
| 查看历史、回到上一份不同的配置 | `roam rollback --list`、`roam rollback` |
| 预览清理旧世代 | `roam gc --dry-run` |
| 查阅依赖、更新指定输入 | `roam flake --all`、`roam update nixpkgs nixvim` |

`roam update` 会改动 `flake.lock`，请检查差异、验证后单独提交。`roam gc` 默认清理超过 14 天的用户世代，删除后无法直接回滚。`info`、`rollback`、`gc` 和 `mnt` 也可在仓库外使用。详见 [roam 命令手册](docs/roam.md)。

## 维护与验证

```bash
bash tests/run-all.sh
nix flake check
roam check x86_64-linux aarch64-linux
```

CI 求值两个架构的默认输出并构建 x86_64。`bash tests/linux-matrix.sh --build` 在隔离的 HEAD 快照上逐个求值模块并构建全开组合。更多说明见[维护规则](AGENTS.md)和[验证记录](docs/VALIDATION.md)。

原 NixOS、NixOS-WSL 和 macOS 配置归档于 `archive/multi-platform`（`d4e6df9`）。本地有完整历史时可用 `git show d4e6df9:README.md` 查阅。主线引导不支持 NixOS 或 WSL1。

[Gitee 主仓库](https://gitee.com/qihaoxu/nix-roam) · [GitHub 镜像](https://github.com/NoSeventh/nix-roam) · [同步和推送钩子](.github/SYNC.md) · [许可证](LICENSE)
