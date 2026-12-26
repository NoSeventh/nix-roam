# nix-roam

用独立 Nix + Home Manager 在 **Linux 桌面和 WSL2** 上复用个人开发环境。默认提供通用开发环境，科研、专项开发、办公和桌面集成按需选装。发行版负责驱动、桌面会话和系统服务。

[新机安装](#新机安装) · [按场景选装](#按工作场景选装) · [更新和故障恢复](#日常维护) · [仓库验证](#维护与验证)

## 新机安装

**每台新机器运行一次 `bash bootstrap/bootstrap.sh`。引导成功即完成首次激活。** 旧安装升级请先看[接管与迁移](#旧安装接管与迁移)。

以下命令用 Git 克隆。已有完整仓库时可直接用 Bash 运行脚本。全新安装 Nix 还需 curl 和系统基础工具，详见[宿主要求与命令来源](docs/portability.md)。用日常登录账号在 Linux 家目录下操作，WSL2 也一样。脚本按本机架构选择 `x86_64-linux` 或 `aarch64-linux`。

```bash
git clone https://gitee.com/qihaoxu/nix-roam.git ~/nix-roam
cd ~/nix-roam
```

确认 [meta.json](meta.json) 的 `username` 与 `id -un` 一致，家目录默认为 `/home/<用户名>`。如果家目录位置不同，在同一文件显式设置 `homeDirectory`。默认账号是 `xuqihao`，换账号需修改 `username`。另请核对 [Git 身份和远程账号](home/personal.nix)，并为已有配置保留一份独立备份。

```bash
bash bootstrap/bootstrap.sh --check
```

在仓库根运行的预检只读。WSL2 建议把检出和状态目录都放在发行版自己的 Linux 文件系统。请将密钥、令牌和项目的 `.env` 放在仓库外，`path:./.` 会包含 Git 忽略的文件。预检通过后，核对写入条件，再开始正式安装。 [宿主修改范围](docs/host-safety.md#宿主修改范围) · [文件系统与保护边界](docs/host-safety.md#文件系统与保护边界)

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
| 开发 Rust、Go 或 Node.js 项目 | `roam module enable rust`、`go` 或 `node` |
| 编译 LaTeX 文档 | `roam module enable latex` |
| 编辑办公文档、填写表单 | `roam module enable office` |
| 在命令行使用 AI 工具 | `roam module enable agents-cli` |
| 配置中文输入法和图形终端 | `roam module enable input-method terminals` |

`roam module disable <模块名>` 取消选择，下次切换生效。选配保存在 Git 忽略的 `local.<架构>.json` 中，同架构的不同机器请各用一份检出。首次启用输入法或终端前请备份已有配置，选配调整后按日常流程验证并切换。 [选择模块与宿主要求](docs/modules.md) · [更新和切换](#更新和切换)

## 日常维护

在任意目录运行 `roam --help` 查看命令分组和可在仓库外使用的操作。在检出根运行 `bash packages/roam.sh --help` 查看当前源码的帮助。

### 更新和切换

在仓库根用 `git pull --ff-only` 获取仓库更新，或用 `roam module list` 核对本机选配。准备应用改动时依次运行以下命令。

```bash
roam check --build
roam switch
roam status
```

构建通过后再用 `roam switch` 写入本机配置，随后核对当前世代与检出是否匹配。更新依赖时，例如执行 `roam update nixpkgs-stable home-manager`，先审查 `flake.lock` 差异，验证受影响目标后单独提交。保留上一个可用世代，待新配置验证后再考虑清理。 [切换与验证](docs/roam.md#切换与验证) · [仓库验证](#维护与验证)

### 旧安装接管与迁移

在新版检出根用 `bash packages/roam.sh backup --adopt --dry-run` 核对是否需要接管，再按备份指南保存配置。若从旧版模块布局升级，即使没有选配文件，也先用 `bash packages/roam.sh module migrate --dry-run` 核对，按迁移指南完成后再切换。 [旧安装接管](docs/backup.md#已有安装) · [旧版 Linux 迁移](docs/bootstrap.md#旧版-linux-迁移)

### 诊断与恢复

操作失败或中断时，先在原检出根用 `bash packages/roam.sh doctor --safety` 只读检查安装、备份和事务。当前 profile 已装新版时，也可在仓库外运行 `roam doctor --safety`。看到写入锁时，先核对原命令是否仍在运行。 [中断后的事务判断](docs/host-safety.md#中断后的事务判断)

| 情况 | 先做什么 | 后续操作 |
|---|---|---|
| 切换失败或状态异常 | 在仓库根查 `roam status` 和切换日志。用 `roam rollback --list` 查看可用世代 | 核对目标后用 `roam rollback` 切换世代。 [排障与日志](docs/troubleshooting.md) |
| 配置丢失或恢复中断 | `roam restore --list` 可在任意目录执行。在仓库根用 `roam restore <编号> --dry-run` 或 `roam restore --resume --dry-run` 预览 | 确认来源和冲突后再恢复，默认保留用户已有改动。 [恢复规则](docs/backup.md#从备份恢复配置) |
| 准备卸载或卸载中断 | 在原检出根用 `bash packages/roam.sh uninstall --dry-run`。已中断则加 `--resume`，即使 profile 中已没有 `roam` 也可从源码预览 | 确认恢复来源和保留项后再卸载或续做。 [卸载与重装](docs/uninstall.md) |
| 准备清理 | 用 `roam prune --list` 查看历史数据，或用 `roam gc --dry-run` 预览世代清理 | 按命令手册选择清理范围。删除世代会影响回滚。 [历史数据清理](docs/roam.md#历史数据与日志清理) · [世代管理](docs/roam.md#世代管理) |

备份校验、工具来源对照、发行版命令和运行闭包大小也可从命令手册查到。 [roam 命令手册](docs/roam.md)

## 维护与验证

在仓库根运行提交前的完整验收。

```bash
bash tests/run-all.sh
nix flake check
```

开发时可用 `bash tests/run-all.sh --group <分组>` 检查相关模块，用 `--timings` 查看耗时。提交前仍运行完整套件。 [测试分组](docs/host-safety.md#运行与分组)

| 改动 | 完整验收外需要核对的内容 |
|---|---|
| 输入、软件包、Home Manager 配置 | 显式求值两个默认 Linux 输出，构建受影响的本机配置。默认配置用 `.#`，包含被 Git 忽略的本机选配时用 `path:./.`。构建使用 `nix build --no-link`，激活由 `roam switch` 完成。 [维护规则](AGENTS.md#install-operate-and-validate) |
| 模块注册表、选配规则或模块组合 | 用 `bash tests/linux-matrix.sh --build` 检查 Git HEAD 快照中的无效选配、单模块与全开组合。 [模块注册表](docs/modules.md) |
| 引导、激活、恢复、卸载或宿主写入边界 | 按指南准备本地缓存，在断网沙箱运行 `bash tests/lifecycle.sh`。用待验收的 Git HEAD，区分模拟回归和真实隔离激活的结果。 [隔离生命周期测试](docs/host-safety.md#隔离生命周期测试) |

CI 求值两个架构的默认输出，在 x86_64 构建默认配置和全模块组合。本地验证结果按日期记录提交、宿主、求值、构建、激活及未覆盖的场景。 [验证记录](docs/VALIDATION.md)

原 NixOS、NixOS-WSL 和 macOS 配置归档于 `archive/multi-platform`（`d4e6df9`）。本地有完整历史时可用 `git show d4e6df9:README.md` 查阅。主线引导不支持 NixOS 或 WSL1。

[Gitee 主仓库](https://gitee.com/qihaoxu/nix-roam) · [GitHub 镜像](https://github.com/NoSeventh/nix-roam) · [同步和推送钩子](.github/SYNC.md) · [许可证](LICENSE)
