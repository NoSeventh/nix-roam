# nix-roam

用独立 Nix + Home Manager 在 **Linux 桌面和 WSL2** 上复用个人开发环境。默认提供通用开发环境，科研、专项开发、办公和桌面集成按需选装。发行版负责驱动、桌面会话和系统服务。

**已有安装升级时**，可先在新版检出根运行 `bash packages/roam.sh backup --adopt --dry-run`，按[旧安装接管](docs/backup.md#已有安装)核对并保存配置。旧版模块迁移请运行 `bash packages/roam.sh module migrate --dry-run`，核对后按[旧版 Linux 迁移](docs/bootstrap.md#旧版-linux-迁移)操作。没有选配文件的旧机器也需要迁移。新机跳过迁移。

## 新机安装

**每台新机器运行一次 `bash bootstrap/bootstrap.sh`，成功后首次激活就完成了。** 无需再执行 `bash packages/roam.sh switch`。已有旧版 Linux 配置可直接看[迁移步骤](docs/bootstrap.md#旧版-linux-迁移)。

以下命令用 Git 克隆。已有完整仓库时可直接用 Bash 运行脚本。全新安装 Nix 还需 curl 和系统基础工具，详见[宿主要求与命令来源](docs/portability.md)。用日常登录账号在 Linux 家目录下操作，WSL2 也一样。脚本按本机架构选择 `x86_64-linux` 或 `aarch64-linux`。

```bash
git clone https://gitee.com/qihaoxu/nix-roam.git ~/nix-roam
cd ~/nix-roam
bash bootstrap/bootstrap.sh --check
```

预检只读。请将密钥、令牌和项目的 `.env` 放在仓库外，`path:./.` 会包含 Git 忽略的文件。安装前可按[宿主修改范围](docs/host-safety.md#宿主修改范围)核对写入条件和卸载后保留的内容。

WSL2 建议把检出和状态目录都放在发行版自己的 Linux 文件系统。详见[文件系统与保护边界](docs/host-safety.md#文件系统与保护边界)。安装或恢复中断后，先运行 `bash packages/roam.sh doctor --safety`，按[事务状态](docs/host-safety.md#中断后的事务判断)决定如何继续。

确认 [meta.json](meta.json) 的 `username` 与 `id -un` 一致，家目录默认为 `/home/<用户名>`。如果家目录位置不同，在同一文件显式设置 `homeDirectory`。默认账号是 `xuqihao`，换账号需修改 `username`。另请核对 [Git 身份和远程账号](home/personal.nix)，并为已有配置保留一份独立备份。

```bash
bash bootstrap/bootstrap.sh
```

登录用户不匹配时，默认入口会停止。建号、授予管理组权限和修改 WSL 默认用户均需[显式选择](docs/bootstrap.md#管理员选项)。全新安装 Nix 仍可能需要管理员权限。

新机首次引导会自动保存[原始配置基线](docs/backup.md#新机首次安装)。脚本安装缺少的 Nix 和 Home Manager，配置缓存并构建环境。GitHub token 提示可直接回车跳过。构建成功后才备份现有的 Bash、Git、SSH 和 profile 普通文件并激活。完成后**重开终端**，检查原先的 SSH 主机配置是否需要合并。

```bash
cd ~/nix-roam
roam info
roam status
roam doctor --offline
roam module list
```

确认默认账号与个人设置都适用时，也可直接从 Gitee 引导。

```bash
bash <(curl -fsSL https://gitee.com/qihaoxu/nix-roam/raw/master/bootstrap/bootstrap.sh)
```

[安装模式、无 sudo 和旧入口](docs/bootstrap.md) · [安装失败与配置恢复](docs/troubleshooting.md) · [国内缓存和 npm](docs/mirrors.md)

## 按工作场景选装

基础环境包含 Bash、GNU 基础工具、常用压缩工具、Git、OpenSSH、Nixvim、Helix、Starship、Fastfetch，以及 GCC、Make、CMake、Ninja、GDB、pkg-config 和 uv。完整清单见 [CLI 软件包](packages/cli-dev.nix) 和 [工具配置](home/common.nix)。项目专用运行时和 Python 依赖留给项目。

`roam module list` 按用途分组。下表每行都是独立示例，按需选择。没有自动预设，WSL2 和桌面共用同一基础环境。

| 我要做什么 | 在仓库根运行 |
|---|---|
| 物理分析、数学证明和科研写作 | `roam module enable science writing` |
| 使用 Autotools 和 Valgrind | `roam module enable cpp` |
| 开发 Rust 或 Go 项目 | `roam module enable rust` 或 `roam module enable go` |
| 编译 LaTeX 文档 | `roam module enable latex` |
| 编辑办公文档、填写表单 | `roam module enable office` |
| 在命令行使用 AI 工具 | `roam module enable agents-cli` |
| 配置中文输入法和图形终端 | `roam module enable input-method terminals` |

选择完成后先验证再激活。

```bash
roam check --build
roam switch
```

`roam module disable <模块名>` 取消选择，下次切换生效。选配保存在 Git 忽略的 `local.<架构>.json` 中，同架构的不同机器请各用一份检出。首次启用输入法或终端前请备份已有配置。详见[全部场景与宿主要求](docs/modules.md)。

## 日常维护

| 任务 | 在仓库根执行 |
|---|---|
| 取得仓库更新 | `git pull --ff-only` |
| 比较已构建的默认和本机运行闭包 | `roam size`、`roam size --top` |
| 只构建本机配置 | `roam check --build` |
| 应用配置或模块改动 | `roam switch` |
| 对比当前世代、诊断环境 | `roam status`、`roam doctor`，跳过镜像探测用 `roam doctor --offline` |
| [只读检查安装、备份、权限、链接和挂载](docs/host-safety.md#只读安全诊断) | `roam doctor --safety`，旧版可在检出根运行 `bash packages/roam.sh doctor --safety` |
| 对照当前与发行版工具 | `roam doctor --path gcc ssh git` |
| 临时使用宿主命令或 Bash | `roam native gcc --version`、`roam native`，用 `exit` 返回 |
| [预览和恢复配置](docs/backup.md#从备份恢复配置) | `roam restore --list`、`roam restore <编号> --dry-run`、`roam restore <编号>` |
| 查看历史、回到上一份不同的配置 | `roam rollback --list`、`roam rollback` |
| [预览和备份本机配置](docs/backup.md) | `roam backup --dry-run`、`roam backup` |
| [安全卸载，保留 Nix](docs/uninstall.md) | `roam uninstall --dry-run`、`roam uninstall` |
| 查看和校验备份 | `roam backup --list`、`roam backup --verify` |
| [统计历史数据、预览和清理日志](docs/roam.md#历史数据与日志清理) | `roam prune --list` 查看占用，`roam prune` 只读预览，`roam prune --logs` 确认后仅删除过期运行日志 |
| [查看快照用途与保留原因](docs/backup.md#快照保留与清理) | `roam prune --snapshots --list` 查看引用，`roam prune --snapshots --dry-run` 预览，`roam prune --snapshots` 确认后清理 |
| [预览恢复记录和迁移备份清理](docs/roam.md#恢复记录与迁移备份) | `roam prune --transactions --dry-run` 和 `roam prune --migrations --dry-run` 分开运行。`roam doctor --safety` 只读汇总四类候选 |
| 预览清理旧世代 | `roam gc --dry-run` |
| 查阅依赖、更新指定输入 | `roam flake --all`、`roam update nixpkgs nixvim` |

`roam restore` 默认补齐缺失的普通配置，保留已有改动，写入前自动创建安全快照。恢复中断时请先运行 `roam restore --resume --dry-run`。

卸载仅解除当前用户的 nix-roam 管理。仓库、选配、独立软件、历史世代和备份都会保留。卸载中断后可在原检出用 `bash packages/roam.sh uninstall --resume --dry-run` [检查剩余操作](docs/uninstall.md#中断后继续)。

同一用户、同一状态目录下的写入操作互斥。遇到锁冲突先等待原命令结束，再重新预览。中断时请核对[写入锁与故障恢复](docs/host-safety.md#写入锁与故障恢复)。

`roam update` 会改动 `flake.lock`，请检查差异、验证后单独提交。`roam gc` 默认使用 14 天的保留期限，删除的世代无法直接回滚。单用户 Nix 只用普通清理，`--system` 仅供管理员维护的多用户安装使用。列出和校验备份、`native`、`doctor --path`、`doctor --safety`、`info`、`rollback`、`gc`、`prune` 和 `mnt` 可在仓库外使用。详见 [roam 命令手册](docs/roam.md)。

## 维护与验证

```bash
bash tests/run-all.sh
nix flake check
roam check x86_64-linux aarch64-linux
```

开发期间可用 `bash tests/run-all.sh --group <分组>` 只运行相关分组，`--timings` 查看耗时。分组职责与三种验证的区别见[如何验证](docs/host-safety.md#如何验证)。选择性运行不能替代完整回归。

需要验证真实安装、卸载和登录环境时，可按[隔离生命周期测试](docs/host-safety.md#隔离生命周期测试)准备缓存，运行 `bash tests/lifecycle.sh`。

CI 求值两个架构的默认输出并构建 x86_64。`bash tests/linux-matrix.sh --build` 在隔离的 HEAD 快照上逐个求值模块并构建全开组合。更多说明见[维护规则](AGENTS.md)和[验证记录](docs/VALIDATION.md)。

原 NixOS、NixOS-WSL 和 macOS 配置归档于 `archive/multi-platform`（`d4e6df9`）。本地有完整历史时可用 `git show d4e6df9:README.md` 查阅。主线引导不支持 NixOS 或 WSL1。

[Gitee 主仓库](https://gitee.com/qihaoxu/nix-roam) · [GitHub 镜像](https://github.com/NoSeventh/nix-roam) · [同步和推送钩子](.github/SYNC.md) · [许可证](LICENSE)
