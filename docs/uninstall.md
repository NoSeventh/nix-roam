# 安全卸载 nix-roam

卸载会停用当前账号的 nix-roam 环境。请先保存工作，保留仓库和当前终端，避免同时编辑配置、切换世代、启动挂载或清理 Nix。使用日常登录账号，在仓库根操作。

## 先看计划

```bash
roam uninstall --dry-run
```

预览只读，列出要解除的链接、可还原的文件、可删除的加载段和需要保留的改动。旧版 `roam` 没有此命令时，用 `bash packages/roam.sh uninstall --dry-run`。以下情况需要先处理。

- **没有安装记录**。旧安装先按[接管说明](backup.md#已有安装)预览、核对并接管。接管只能证明当时的状态。卸载不会把 `.bak-*`、`.backup` 或迁移备份当成原件。请先确认需要的登录、SSH、Git 和 Nix 配置从哪里找回。
- **挂载仍在使用**。先用 `roam mnt status` 查看 SSHFS，关闭使用挂载的进程并离开挂载目录，确认后单独运行 `roam mnt stop`。卸载只读挂载表，检查默认位置和当前自定义位置。遇到其他类型的挂载也会停止，请先核实其来源。
- **世代不一致或已有其他 Home Manager**。用 `roam status` 和 `roam rollback --list` 核对。若安装前有独立世代，卸载会停止。找到对应的历史登记时会提示世代号。确认属于自己且仍可用后，可单独执行 `roam rollback <世代号>`。回滚会运行该世代的激活脚本，需要另行检查其配置、登录文件和 shell 加载段。已回收的世代请从原检出重建。
- **无法确认 profile**。需要当前用户的 `~/.nix-profile` 对应状态目录下的 `nix/profiles/profile`，并使用版本 3 的 `manifest.json`。旧式 `manifest.nix`、不同的 profile 布局或无法精确识别的条目会使卸载停止。请保留现状，先核对安装方式。
- **恢复未完成**。先按[恢复说明](backup.md#安全快照与中断续做)续做或取消。

## 确认执行

```bash
roam uninstall
```

核对计划后输入 `y`，回车或输入结束会取消。自动化可用 `--yes` 省去确认，所有检查仍然生效。使用源码时运行 `bash packages/roam.sh uninstall`。

[卸载命令](../packages/roam/uninstall.sh)核对登录账号、家目录、架构、安装记录、基线或接管快照、实际激活路径、登记世代和软件包来源。确认后取得共享写入锁，创建并校验[安全快照](backup.md#手动快照)，记录计划，再次检查现场。快照沿用常规备份范围，不能替代整机备份。

| 对象 | 处理 |
|---|---|
| 用户 profile | 只移除与当前世代完全匹配的 `home-manager-path`。核对其他条目的摘要，保留 Nix、独立安装的 Home Manager CLI 和其他软件 |
| Home Manager | 解除指向该世代的当前登记和激活链接，保留带编号的历史世代。不会执行通用卸载、垃圾回收或备份中记录的程序 |
| 家目录 | 从该世代的 `home-files` 清单确定目标。只解除仍精确指向该清单的链接，保留已替换的文件、其他链接及所有目录 |
| 安装前的配置 | 对刚解除的链接和引导移走后仍缺失的 `.gitconfig`，只从已验证基线还原普通文件及其权限。遇到已有内容会保留。原件为链接、敏感字段被排除或没有基线时需手动核对 |
| bash、zsh 和 fish | 仅从可安全编辑的普通文件移除单个完整匹配的新版或旧版加载段（`.bashrc` 仅匹配新版标记段，并解除 `~/.config/nix-roam/bashrc` 链接；旧世代的 `.bashrc` 链接仍按链接解除）。保留周围内容、修改过或重复的段、基线中已有的段和硬链接 |
| 系统与用户数据 | 保留 `/etc`、WSL 设置、账号和组、项目、凭据、应用数据、缓存、仓库、选配、锁文件、日志和备份 |

## 中断后继续

卸载涉及多个路径，不能一次提交全部修改。中断后即使已找不到 `roam`，也可以在**原检出**用宿主 Bash 续做。先重开终端或在当前 Bash 执行 `hash -r`，再运行以下命令。

```bash
bash packages/roam.sh uninstall --resume --dry-run
bash packages/roam.sh uninstall --resume
```

预览检查原计划和剩余操作。续做从仍有编号登记的本地世代取工具，核对原安装记录、快照摘要和其余 profile 条目，只处理原计划中仍符合条件的目标。已经写入的文件和用户新改动会保留。若校验失败，请保留记录和现场，先检查报错所指的文件或世代。不要直接删除事务、重算校验和、运行 GC 或用 sudo 重试。

状态根为 `${XDG_STATE_HOME:-$HOME/.local/state}/nix-roam`。存在 `transactions/uninstall.pending` 时，[共享锁](host-safety.md#写入锁与故障恢复)会阻止引导、备份写入、恢复、选配写入、切换、回滚、依赖更新、实际 GC、`prune` 实际删除和挂载启动。仍可查看挂载状态、停止挂载或预览 GC。直接调用 Nix、Home Manager 或旧版工具无法遵守这套保护。强制结束后如遗留空锁目录，先按[中断与排障](backup.md#中断与排障)检查。

## 完成和重装

[快照清理](backup.md#快照保留与清理)会核对未完成计划、卸载回执及历次重装归档。即使超过保留期限，仍保留这些记录引用的安全快照和安装时的基线或接管快照。

[`roam prune --transactions`](roam.md#恢复记录与迁移备份) 只处理已完成或取消的恢复记录。它不会移除 `uninstall.pending`、`uninstalled`、`uninstall-complete.*` 或归档中的基线和安装记录。

完成记录保存在 `transactions/uninstalled`。重复执行源码卸载命令不会另建快照。卸载会检查不加载启动文件的宿主 Bash 和 `nix --version`。为避免运行用户脚本，实际登录环境需在**新终端**核对。旧终端的环境变量和命令缓存可能仍然存在。

```bash
command -v bash
command -v nix
nix --version
```

若还原后的登录配置没有加载 Nix，可在当前会话临时执行 `export PATH="$HOME/.nix-profile/bin:/nix/var/nix/profiles/default/bin:$PATH"`，再按本机安装方式检查登录配置。卸载前原件从未启用 flakes 时，后续 Nix 命令可能需要显式指定实验特性。

需要重装时，检查本机选配后运行 `bash bootstrap/bootstrap.sh`。引导会把上次安装记录和已有基线移入 `transactions/uninstall-complete.<随机值>/record/`，重新采集当下状态作为新基线，保留原有快照和同目录备份。历史基线保存在归档目录，`backup --list` 中的 `baseline` 对应当前这次安装。

重装归档期间若中断，旧安装记录和基线可能已移入 `transactions/uninstalled/`。请保留回执，在原检出用 `bash packages/roam.sh doctor --safety` 核对，然后重新运行引导。引导核对回执并继续归档，已移动的原件不会重复采集。仅复用经核实为空的同类私有归档目录。若仍有 `uninstall.pending/`，先按[中断后继续](#中断后继续)完成卸载。
