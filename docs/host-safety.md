# 宿主文件保护与回归测试

## 操作前先检查

在检出根运行 `bash bootstrap/bootstrap.sh --check`。本地预检只读，不调用 Nix、sudo 或下载程序。脚本会核对仓库输入和现有用户 Nix 配置。出现路径、权限或凭据提示时，先检查对应路径的用途，避免直接删除文件、递归修改权限或加 sudo 重试。

| 对象 | 写入边界 |
|---|---|
| 日志 | 新建的状态目录为 `0700`，每次运行用独立的 `0600` 文件。已有状态目录需归本人所有，且组和其他用户无写权限。保留旧目录和历史日志的原权限 |
| SSHFS | 挂载目录只在新建时设置为 `0755`。保留已有目录的内容和权限。固定的 `mnt.lock`、`mnt.log` 只接受本人所有、无其他硬链接的普通文件，使用前收紧到 `0600` |
| 用户 Nix 配置 | 引导跳过链接形式的 `nix.conf`，拒绝经链接父目录或向硬链接、特殊文件、非本人文件追加配置。链接形式的配置需另行确认来源 |
| GitHub token | 单独保存在 `~/.config/nix/github-access-tokens.conf`。只接受本人独占的 `0600` 普通文件。轮换时先写同目录私有临时文件，再更名替换。取消、空输入或失败时原件保留 |
| zsh、fish | 仅在实际使用时追加带标记的加载段。遇到链接、硬链接、特殊文件、其他用户的文件或不可读写的 rc 会保留原件。新建 rc 为 `0600` |
| 系统配置 | 显式修改 WSL 默认用户或配置 daemon 信任时，检查目标及所在目录。已有路径须由 root 管理，禁止组或其他用户写入，不向链接及特殊文件写入。复用 daemon 默认沿用原设置 |

例如，`nix.conf` 和个人模板若是同一文件的两个硬链接，引导会停止。先核对 `stat` 输出中的链接数、权限和属主，再决定是否为这份配置制作独立副本。对已由 Home Manager 接管的链接请保留原有管理方式。

## 凭据与 Nix 输入

**将真实凭据放在检出目录之外。** `path:./.` 会包含 Git 忽略的文件。仓库的 [Git 忽略规则](../.gitignore)只减少意外暂存，不会移除已跟踪的文件或清理历史。

- 引导和通过 `roam` 调用本地 flake 的操作在求值前检查常见凭据文件名，包括 `.env`、`.git-credentials`、`.npmrc`、`.pypirc`、常用 SSH 私钥名以及 `*.key`、`*.pem` 等。命中时请把文件移到仓库外。即使是公开证书，使用这些扩展名也会触发提示。
- 另检查根目录下的 `meta.json`、`flake.lock`、`local.*.json`、`nix.conf` 和 `.git/config` 中的常见敏感字段。远程 URL 中嵌入的认证信息应改由 Git 凭据助手或 SSH 管理。
- [备份](backup.md#存放与检查)会跳过匹配的普通文件内容。常规运行日志过滤识别出的敏感赋值、带认证信息的 HTTP URL 和私钥块。切换日志不保存完整透传参数。请勿通过命令参数传入凭据。

检查依赖已知名称和文本模式。自定义文件、未标记的值、历史 Git 对象、其他挂载里的内容或外部程序输出仍可能带有敏感数据。直接运行 Nix、Home Manager 和旧版命令会绕过仓库的输入检查。分享日志或备份前仍需人工核对。操作期间请避免其他程序同时替换目标路径。

## 写入锁与故障恢复

`roam` 和引导脚本用 `${XDG_STATE_HOME:-$HOME/.local/state}/nix-roam/transactions/writer.lock` 互斥。同一账号的多个终端应使用相同的状态目录。

- 引导的安装与激活、备份写入、恢复、卸载、选配写入、切换、回滚、`roam update`、实际 GC 和 `roam mnt start` 会争用同一把锁。依赖更新选择输入时也持锁。遇到冲突的命令会退出。等原操作完成后重新检查计划。
- 备份和恢复的列表、只读预览、`gc --dry-run`、`mnt status` 和 `mnt stop` 不需要持锁。只读结果可能随着另一进程的修改而变化。直接运行 Nix、Home Manager、旧工具、其他账号的 GC 和手工编辑均不受此锁控制。
- 收到 HUP、INT 或 TERM 时，持锁的 Bash 会尝试通过退出处理释放锁。引导在移动原件后中断时，只把本次备份还原到仍为空的路径。已经完成的安装器、激活或系统操作可能仍会生效。
- 强制终止进程或关闭 WSL 后可能留下空锁目录。请核对其他终端和仍在运行的子进程，确认没有写入操作后才能用 `rmdir` 移除空锁目录。工具不会自动清锁。保留 `restore.pending`、`uninstall.pending` 和其他暂存数据。
- 磁盘写满或只读时，先核对状态目录和目标文件所在的文件系统。未发布的备份不会进入快照列表。释放空间后，有恢复记录时执行 `roam restore --resume --dry-run`，有卸载记录时在原检出执行 `bash packages/roam.sh uninstall --resume --dry-run`。不要在未完成的卸载中清理历史世代。

## 如何验证

`bash tests/run-all.sh` 和 `nix flake check` 均包含以下测试。它们使用临时 HOME、模拟凭据和本地替身。

- [文件变化审计](../tests/host-audit.sh)对比操作前后的相对路径、类型、权限、UID、GID、链接数、链接目标和普通文件 SHA-256。只读命令要求无变化，写入命令仅允许列明的路径。测试会主动修改样例文件，验证审计能发现偏差。
- [权限边界](../tests/host-boundaries.sh)覆盖不同 umask、中文和空格状态路径、链接、FIFO、只读文件、shell 加载段及挂载目录。可用状态目录的路径规则与引导对登录家目录的命名限制各自独立。
- [凭据保护](../tests/host-secrets.sh)动态生成标记，检查输入、轮换、模拟更名失败、命令输出、日志、快照、临时 Git 索引和调用 Nix 前的拒绝行为。
- [引导流程](../tests/bootstrap-flow.sh)使用系统命令替身，核对异常配置在提权或调用 Nix 前被拒绝。
- [并发和信号测试](../tests/host-concurrency.sh)用管道同步多个 CLI 进程，检查写入互斥、日志失败、信号处理和残留锁。另在模拟引导、恢复和卸载过程中注入中断和并发请求。

## 隔离生命周期测试

可选的 `bash tests/lifecycle.sh` 在断网 Bubblewrap 中使用 Git HEAD 副本、临时 HOME 和 Nix 写入层。它审计真实引导、离线诊断、切换、卸载预览与执行，检查模拟凭据未进入 flake 源副本、激活脚本、生成的 Nix 配置或状态目录。运行条件见[隔离测试说明](backup.md#验证方法)。

审计比较操作结束后的状态，不记录创建后又删除的临时文件，也不遍历链接目标或其他文件系统。它只用于隔离测试，不会在日常操作中扫描用户家目录。

请先准备 Git HEAD 锁定的输入、默认环境和测试工具缓存。以下命令适用于 x86_64，ARM64 请把所有 `x86_64-linux` 换成 `aarch64-linux`。准备缓存允许联网，不会切换 profile。测试复用宿主 store 作为只读底层，请等宿主的大型构建或 GC 结束再启动，避免底层路径在测试期间变化。zsh 和 fish 仅供测试使用。

```bash
nix build --no-link .#homeConfigurations.x86_64-linux.activationPackage
nix build --no-link .#homeConfigurations.x86_64-linux.config.programs.home-manager.package
nix build --no-link --inputs-from . \
  'nixpkgs-stable#legacyPackages.x86_64-linux.zsh^out' \
  'nixpkgs-stable#legacyPackages.x86_64-linux.fish^out' \
  'nixpkgs-stable#legacyPackages.x86_64-linux.jq^bin'
bash tests/lifecycle.sh
```

[测试入口](../tests/lifecycle.sh)为每组场景创建独立 HOME 和 Nix 写入层。[场景脚本](../tests/lifecycle-cases.sh)在沙箱内运行，外层需要支持 `--size` 和 `--tmp-overlay` 的 Bubblewrap，环境不满足时会停止。

| 场景 | 检查内容 |
|---|---|
| 存储故障 | 只读目录和两个独立的 1 MiB tmpfs 模拟备份盘与恢复目标盘写满。验证原件、未完成事务和释放空间后的续做 |
| 已有独立 Home Manager | 用锁定输入构建另一套配置。检查卸载保护、单独回滚和回滚后的归属判断 |
| 无安装记录 | 直接激活后接管两次。真实移除 profile 项后让命令返回失败，将 PATH 限定为 `/usr/bin:/bin`，用宿主 Bash 从源码续做 |
| 空白用户配置 | 复用可用的 Nix，检查不为未使用的 shell 创建 rc，卸载后无残留托管文件 |
| 既有用户配置 | 在清空继承变量的登录环境中比较 Bash、zsh 和 fish 安装前后的 PATH、命令来源和原始启动标记。比较 Bash、SSH、Git、Nix 和 fish 配置的内容、权限、属主及链接数，验证重装后保留用户接管的文件、链接和编辑过的加载段 |

无安装记录的场景默认使用当前检出构建的世代。要验证真实旧版，可传入已在本地、可信且与测试账号匹配的完整世代路径，使用 `bash tests/lifecycle.sh --legacy-generation /nix/store/<哈希>-home-manager-generation`。仅在隔离环境中执行其激活脚本。

卸载前后比较的是用户原有的文件、命令和登录行为。保留的历史世代、状态记录、备份和独立软件见[安全卸载](uninstall.md)。这些测试不模拟物理断电，也不覆盖真实提权、远程 SSHFS 或图形桌面会话。
