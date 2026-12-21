# 安装和首次使用排障

在仓库根运行 `bash bootstrap/bootstrap.sh --check`。正式引导通过参数和元数据检查后，终端会打印本次日志路径。默认在 `~/.local/state/nix-roam/`，自定义 `XDG_STATE_HOME` 时随之改变。

```bash
ls -lt "${XDG_STATE_HOME:-$HOME/.local/state}"/nix-roam/linux-*.log
```

先看失败前最后一个 `N/7` 标记。预检和获取仓库阶段没有安装日志，请看终端输出。分享日志前隐去个人信息。

已有安装或上次操作中断时，可在检出根运行 `bash packages/roam.sh doctor --safety`。它按[只读安全诊断](host-safety.md#只读安全诊断)检查当前账号的安装记录、备份、事务、权限和托管状态。看到写入锁时先等正在运行的命令结束，避免并发修复。

## 卸载中断或重装

先用 `bash packages/roam.sh doctor --safety` 区分未完成卸载、重装归档和初始暂存。参考[中断后的事务判断](host-safety.md#中断后的事务判断)。空归档目录可以保留，不要手动删除有内容的事务目录。

当前 Bash 找不到已缓存的旧命令时先用 `hash -r`。请保留原检出和历史世代，在仓库根运行 `bash packages/roam.sh uninstall --resume --dry-run`。参见[中断后继续](uninstall.md#中断后继续)和[完成和重装](uninstall.md#完成和重装)。未完成的卸载会阻止重新引导。

## 旧版升级

出现 `checkRoamMigration` 提示时，先从仓库根执行 `bash packages/roam.sh module migrate --dry-run`，按[迁移步骤](bootstrap.md#旧版-linux-迁移)确认选配。旧版命令可能没有 `migrate` 或 `size`。迁移后仍被拦截时请检查工作目录、架构和 `layout`，切换必须使用 `path:./.` 才能读到本机文件。

找不到 `root`、`lean`、`cargo`、`go`、`typst` 或 `xelatex` 时，核对[场景模块](modules.md)。仅选 `office` 不安装 TeX Live，需要时显式启用 `latex`。

## 启动和权限

| 现象 | 建议 |
|---|---|
| 登录用户不符 | 对比 `id -un`、`echo "$HOME"` 和 [meta.json](../meta.json)。在目标用户的登录环境运行，避免给整条命令加 sudo。 |
| 已有同名目录 | 检查 `~/nix-roam`。已有完整源码时从目录内重试，或换一个空闲的 `CLONE_DIR`。 |
| WSL1 被拒绝 | Windows 侧用 `wsl -l -v` 确认版本，转换为 WSL2 后再试。 |
| `/nix` 非空或归属不明 | 保留目录内容和权限，检查是否已有 Nix，参考[安装模式](bootstrap.md#安装模式)。 |
| 检测到已有 store 或无法连接 | 检查 `command -v nix` 和 `nix --extra-experimental-features nix-command store info`。请恢复已有安装或联系管理员启动 daemon，保留 store 属主。见[宿主要求](portability.md)。 |
| 第 1 步提示没有 systemd、sudo 或 `/nix` 写权限 | 检查[安装模式](bootstrap.md#安装模式)。已有 Nix 时先重开登录终端确认 `command -v nix`，再决定是否需要安装器。 |
| 选配丢失或出现未知模块 | 用 `roam module list` 核对当前检出和架构。检查 `local.<架构>.json` 的 `host` 和完整 `modules` 数组。普通 `.#` 求值看不到 Git 忽略的文件，本机选配使用 `path:./.`。 |

## 备份异常

遇到暂存校验失败、目录权限异常或写入锁残留时，先保留原始文件和状态目录，按[中断与排障](backup.md#中断与排障)检查。旧机器没有基线时可预览接管，缺失的原件无法自动推断。

若提示有未完成的恢复，回到发起恢复的检出，执行 `roam restore --resume --dry-run`。核对计划后用 `roam restore --resume` 继续，或用 `roam restore --cancel` 放弃剩余步骤。已写入的项目会保留，详见[安全快照与中断续做](backup.md#安全快照与中断续做)。

## 宿主命令和清理

怀疑工具版本混用时，用 `roam doctor --path gcc ssh tar` 查看来源，再用 `roam native gcc --version` 对照。若 `roam gc --system` 拒绝执行，请先核对是否为单用户安装。单用户使用 `roam gc --dry-run`，多用户请管理员检查[系统清理条件](roam.md#世代管理)。避免给整条 `roam` 命令加 sudo。

## 下载和构建

- GitHub API 限流时，可在交互引导第 3 步输入 token。已有值直接回车。不要把 token 写进命令、仓库或日志。连接超时、DNS 和证书问题需另查网络。
- 二进制缓存和 flake 源码分开下载。先核对失败 URL，已安装 `roam` 时可用 `roam doctor` 检查缓存响应。多用户模式还需确认 daemon 已加载信任设置。见[镜像说明](mirrors.md)。
- 第 5、6 步失败时，脚本尚未移动 Bash、Git、SSH 和 profile 文件。检查 `df -h /nix`、网络和报错中的依赖。修复后重跑本地引导即可，无需先更新 `flake.lock`。

若只想复现构建，可在 flakes 已启用后运行以下命令。ARM64 将输出名改为 `aarch64-linux`。

```bash
nix build --no-link --no-update-lock-file path:./.#homeConfigurations.x86_64-linux.activationPackage
```

## 第 7 步失败

1. 查看日志中的 `已恢复`、`未覆盖` 和 Home Manager 报出的具体路径。用 `ls -la` 核对该路径、`.bak-时间戳` 和 `.backup`。已有的 `.backup` 可能阻止新一次备份，确认内容后将旧备份另存再重试。
2. 若原位置有新文件或符号链接，保留两份并手动比较。不要向指向 Nix store 的链接直接写入。SSH 主机条目可合并到 [programs.ssh](../home/common.nix)，Juno 账号可在 [personal.nix](../home/personal.nix) 修改，私钥留在仓库外。
3. 用 `home-manager generations` 确认是否已有新世代。尚未完成首次激活时，在处理冲突后重跑 `bash bootstrap/bootstrap.sh`。已有可用的旧世代时，可用 [roam rollback --list](roam.md#世代管理) 查看回滚选项。排障期间先保留旧世代。

## 激活成功后找不到命令

重开终端。若问题仍在，先在 Bash 中确认 profile 和登录环境。

```bash
ls -l ~/.nix-profile/bin/{nix,home-manager,roam}
export PATH="$HOME/.nix-profile/bin:$PATH"
bash -lc 'command -v nix home-manager roam'
```

多用户安装的 `nix` 也可能由系统 profile 提供。如果 Bash 能找到命令而 zsh 或 fish 找不到，检查[会话加载](bootstrap.md#激活后)。输入法、图形程序或 SSHFS 单独出错时，请分别查阅[模块的宿主要求](modules.md)和[远程挂载排查](roam.md#sshfs)。
