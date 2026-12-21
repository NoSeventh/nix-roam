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

## 只读安全诊断

在任意目录运行 `roam doctor --safety`。旧版命令尚未升级或卸载后已不在 PATH 时，在新版检出根运行 `bash packages/roam.sh doctor --safety`。无需先切换、迁移或接管。

[诊断脚本](../packages/roam/safety.sh)只读检查本机当前账号的状态，不获取写入锁，不写日志，不调用 Nix、Home Manager、Git、sudo 或 SSH，不探测镜像，不执行被检查的程序。它不依赖仓库选配，也不遍历家目录。它会读取备份做完整性校验，备份多时可能耗时。日志与 GitHub token 只查文件属性，报告不包含 rc 内容、profile 私有 URL、挂载源和备份正文。

| 检查 | 如何理解和处理 |
|---|---|
| 实际世代与登记 | 比较 `current-home`、Home Manager 编号登记和 Nix v3 profile 的 `home-manager-path`。正常切换不会要求当前世代等于首次安装世代。发生不一致时先核对切换日志，回到检出运行 `roam status` |
| 托管文件与 shell | 只用当前世代的 `home-files` 清单比对链接，缺失、用户接管或无法安全核对会提醒。检查 zsh、fish 现行及旧版加载段是否完整且唯一。先核对自己的修改，勿直接覆盖 |
| 安装与备份 | 核对账号、架构、家目录、原始世代关系、清单及内容摘要。旧安装可先[预览接管](backup.md#已有安装)。缺少原件时接管无法补出基线。校验失败请用 `roam backup --verify` 定位，保留现场 |
| 事务与锁 | 检查引导暂存、恢复或卸载中断、卸载回执及写入锁。按提示在原检出预览续做。仅凭锁目录无法判定进程已退出，先按[故障恢复](#写入锁与故障恢复)核对 |
| 权限 | 检查状态目录、日志、`mnt.lock` 与可选 GitHub token。历史日志较宽仅提醒。组或其他用户可写的日志、日志链接或不安全的 token 会报错。先确认属主、链接数及文件用途 |
| 挂载 | 只读挂载表，比较默认挂载点和当前自定义位置，区分 SSHFS、其他文件系统和未挂载。挂载存在时请在卸载前单独处理。不会访问挂载点、尝试认证或测试远端可用性 |

只有通过和提醒时退出 **0**，发现失败项时退出 **1**。无安装记录的旧环境、非标准 profile、用户改动、工具缺失导致的跳过都可能只有提醒。缺少 jq 时无法核对 JSON 和加载段，缺少 findmnt 时无法确认挂载。执行期间有写入时结果可能变化，请等操作完成后复查。检查范围限于上述本机用户状态，不验证系统级配置、历史归档、仓库漂移或是否满足全部卸载条件。准备卸载仍需运行 [`roam uninstall --dry-run`](uninstall.md)。

## 宿主修改范围

**安全卸载只解除当前用户的 nix-roam 管理。** 表中 `STATE` 指 `${XDG_STATE_HOME:-$HOME/.local/state}`，`R` 指 `STATE/nix-roam`。使用默认 XDG 路径举例。第三方安装器可能随版本调整文件列表，系统侧以实际安装记录为准。

### 安装与系统设置

| 位置 | 何时、由谁写入 | 安全卸载后 |
|---|---|---|
| 检出目录，远程入口默认 `~/nix-roam` | 远程引导克隆或解压。已有匹配克隆直接复用 | 保留检出和 Git 历史 |
| 宿主账号、家目录、sudo 或 wheel 组 | 仅缺少目标用户且显式 `--create-user` 并交互确认时建号、设置密码和尝试复制检出。加入管理组另需 `--grant-admin` | 保留账号、组及文件 |
| `/etc/wsl.conf` | WSL2 建号另给 `--wsl-default` 时合并默认用户。已有文件先存为同目录 `.bak-时间戳` | 保留配置及备份 |
| `/nix`、store、构建账号、daemon 和系统服务 | 全新安装时按[安装模式](bootstrap.md#安装模式)新装。单用户安装可能提权新建 `/nix`，不接管已有目录。多用户安装器可创建系统账号、服务及 shell 初始化配置 | 保留 Nix、服务及其系统改动 |
| `/etc/nix/nix.conf`、`/etc/nix/nix.custom.conf` | 全新多用户安装或为已有 daemon 指定 `--configure-daemon` 时按需补充 include、缓存信任与公钥。保留原列表，不授予通用可信用户权限 | 保留，修改前请联系管理员 |

### 用户环境与日常操作

下表的“解除链接”仅适用于仍精确指向当前世代的链接。只在[基线](backup.md)有通过校验的普通文件且目标空闲时还原内容和权限。旧版接管快照、原符号链接、被排除的敏感文件和旁边的备份都不自动用作原件。保留用户替换的文件、其他链接和目录。

| 位置 | 何时、由谁写入 | 安全卸载后 |
|---|---|---|
| `~/.nix-profile`、`STATE/nix/profiles/`、`STATE/home-manager/gcroots/current-home` | Nix 安装及引导可能添加独立 Home Manager CLI。激活、切换或回滚登记软件包与世代 | 只移除匹配的 `home-manager-path`、当前 HM 登记与激活指针，保留独立软件及编号世代 |
| `~/.config/nix/nix.conf`、同目录 `github-access-tokens.conf` | 引导按模式补充缓存、flakes、可选 include，交互输入才写独立 token 文件。激活后托管 `nix.conf` | 解除配置链接，保留独立 token 文件。恢复的旧配置可能不再引用它 |
| `~/.bashrc`、`~/.profile`、`~/.bash_profile`、`~/.gitconfig`、`~/.config/git/config`、`~/.ssh/config` | [引导](bootstrap.md#备份与恢复)移走四个冲突原件，HM 另处理冲突并托管 Bash、XDG Git 和 SSH 配置。私钥及 known_hosts 不由此配置接管 | 解除链接，另检查仍缺失的 `.gitconfig`。保留 `.bak-*`、`.backup` 和 `.backup-*` |
| `~/.zshrc`、`~/.config/fish/config.fish` | 激活时为已使用的 shell 追加会话加载段 | 仅移除确认属于本次管理且完整唯一的段，保留原有、重复或修改过的内容 |
| `~/.config/` 下的 nvim、helix、btop、fastfetch、Starship、environment.d 和 systemd/user 等 | HM 激活用户配置与会话环境。实际清单见该世代 `home-files` | 解除链接，保留应用数据。重开终端或重新登录以刷新会话 |
| `~/.npm-global`、PATH 与 npm 环境变量 | 激活准备用户前缀，会话设置命令顺序和 registry。保留可写的 `~/.npmrc` | 保留目录和 npm 自装内容 |
| 终端配置、`~/.config/fcitx5/`、`~/.config/autostart/`、`~/.local/share/fcitx5/rime/` | 仅选配 `terminals` 或 `input-method` 后托管对应配置、用户自启动文件或 Rime 补丁 | 解除链接，保留学习词库等数据，不终止已运行的进程 |
| `~/mnt/juno`、`R/mnt.log`、`R/mnt.lock` | 选配 `mnt` 后激活准备目录，交互 Bash 尝试启动 SSHFS。也可手动启动并指定其他位置 | 有挂载时停止卸载，需单独处理。保留目录、日志和锁文件 |
| `R/installation.json`、`baseline/`、`snapshots/`、`transactions/`、`backups/` 和日志 | 引导、接管、备份、恢复、卸载、迁移及维护命令按需创建。恢复只写[允许的普通文件](backup.md#从备份恢复配置)和匹配选配 | 保留备份、记录与回执，重装时归档上轮安装记录 |
| `R/` 顶层的过期运行日志 | 仅手动执行 [`roam prune --logs`](#日志删除保护) 并授权时删除符合规则的文件 | 卸载保留剩余日志，无法恢复已经删除的日志 |
| 检出中的 `local.<架构>.json`、`flake.lock` | 选配命令、显式迁移或恢复修改前者，依赖更新修改后者 | 均保留 |
| `~/.cache/`、`~/.nix-defexpr/`、`~/.local/share/home-manager/`、store 和历史世代 | Nix、HM 会写入缓存、channel 链接、新闻记录等。单独执行 GC 可删除历史世代和无引用路径，系统清理需额外指定 `--system` | 不自动清理缓存或运行 GC，已回收内容不会恢复 |

引导失败只尝试回放本次移走且原位置仍空的文件。已完成的系统操作、安装器副作用和已经成功的激活可能继续保留。详见[按阶段排障](troubleshooting.md)及[卸载边界](uninstall.md)。

## 凭据与 Nix 输入

**将真实凭据放在检出目录之外。** `path:./.` 会包含 Git 忽略的文件。仓库的 [Git 忽略规则](../.gitignore)只减少意外暂存，不会移除已跟踪的文件或清理历史。

- 引导和通过 `roam` 调用本地 flake 的操作在求值前检查常见凭据文件名，包括 `.env`、`.git-credentials`、`.npmrc`、`.pypirc`、常用 SSH 私钥名以及 `*.key`、`*.pem` 等。命中时请把文件移到仓库外。即使是公开证书，使用这些扩展名也会触发提示。
- 另检查根目录下的 `meta.json`、`flake.lock`、`local.*.json`、`nix.conf` 和 `.git/config` 中的常见敏感字段。远程 URL 中嵌入的认证信息应改由 Git 凭据助手或 SSH 管理。
- [备份](backup.md#存放与检查)会跳过匹配的普通文件内容。常规运行日志过滤识别出的敏感赋值、带认证信息的 HTTP URL 和私钥块。切换日志不保存完整透传参数。请勿通过命令参数传入凭据。

检查依赖已知名称和文本模式。自定义文件、未标记的值、历史 Git 对象、其他挂载里的内容或外部程序输出仍可能带有敏感数据。直接运行 Nix、Home Manager 和旧版命令会绕过仓库的输入检查。分享日志或备份前仍需人工核对。操作期间请避免其他程序同时替换目标路径。

## 日志删除保护

[`roam prune`](roam.md#历史数据与日志清理) 的默认预览和统计均不持锁、不写日志。可删除范围仅限 `R` 顶层六类运行日志。文件名必须是已知前缀、连字符和有效的 `YYYYMMDD-HHMMSS` 时间戳，允许旧版直接接 `.log`，或新版接一个点、8 位字母数字随机串和 `.log`。

- [清理脚本](../packages/roam/prune.sh)检查状态目录路径、属主及权限。拒绝目录链接和状态目录本身或下方的挂载点。只考虑本人拥有、单硬链接、可读写、无特殊权限位、组和其他用户不可写的普通日志。符合条件的旧版 `0644` 日志也参与筛选。跳过的文件不占每类最低保留名额。
- 保留 `mnt.log`、`mnt.lock`、未知文件、安装记录、基线、快照、所有历史事务及选配迁移备份。不会扫描家目录寻找 `.bak-*` 或 `.backup`，也不处理 Nix 世代、store 或自定义 SSHFS 后端目录。
- 确认后复核状态目录，取得共享写入锁，检查未完成事务和首次引导暂存，再比较同一时间基准下的日志计划。复用写入锁时可能创建 `transactions/`。不能取得锁或清单变化时停止，不主动清锁。
- 常规体检和 `mnt stop` 仍可独立写日志。删除前逐个复核名称、类型、权限、设备、inode、大小和时间等属性。使用相对路径逐个解除文件名，遇到变化或错误停止，已删除文件无法恢复。请勿同时手动改动状态目录。检查与删除之间仍有时间间隔，无法阻止同一账号在最后一刻替换文件。中断后先确认写入进程已结束，再运行 `roam prune --dry-run` 重新核对。

## 写入锁与故障恢复

`roam` 和引导脚本用 `${XDG_STATE_HOME:-$HOME/.local/state}/nix-roam/transactions/writer.lock` 互斥。同一账号的多个终端应使用相同的状态目录。

- 引导的安装与激活、备份写入、恢复、卸载、选配写入、切换、回滚、`roam update`、实际 GC、日志删除和 `roam mnt start` 会争用同一把锁。依赖更新选择输入时也持锁。遇到冲突的命令会退出。等原操作完成后重新检查计划。
- 备份和恢复的列表、只读预览、`gc --dry-run`、`mnt status` 和 `mnt stop` 不需要持锁。只读结果可能随着另一进程的修改而变化。直接运行 Nix、Home Manager、旧工具、其他账号的 GC 和手工编辑均不受此锁控制。
- 收到 HUP、INT 或 TERM 时，持锁的 Bash 会尝试通过退出处理释放锁。引导在移动原件后中断时，只把本次备份还原到仍为空的路径。已经完成的安装器、激活或系统操作可能仍会生效。
- 强制终止进程或关闭 WSL 后可能留下空锁目录。请核对其他终端和仍在运行的子进程，确认没有写入操作后才能用 `rmdir` 移除空锁目录。工具不会自动清锁。保留 `restore.pending`、`uninstall.pending` 和其他暂存数据。
- 磁盘写满或只读时，先核对状态目录和目标文件所在的文件系统。未发布的备份不会进入快照列表。释放空间后，有恢复记录时执行 `roam restore --resume --dry-run`，有卸载记录时在原检出执行 `bash packages/roam.sh uninstall --resume --dry-run`。不要在未完成的卸载中清理历史世代。

## 如何验证

`bash tests/run-all.sh` 和 `nix flake check` 均包含以下测试。它们使用临时 HOME、模拟凭据和本地替身。

- [日志清理](../tests/roam-prune.sh)验证新旧命名、日期和份数边界、链接与特殊文件、挂载边界、并发替换、信号和部分删除。审计只允许候选日志消失。
- [只读诊断](../tests/roam-safety.sh)在仓库外模拟 profile、托管链接、备份损坏、残留事务、特殊文件和挂载表，检查退出码、敏感输出及意外调用。
- [文件变化审计](../tests/host-audit.sh)对比操作前后的相对路径、类型、权限、UID、GID、链接数、链接目标和普通文件 SHA-256。只读命令要求无变化，写入命令仅允许列明的路径。测试会主动修改样例文件，验证审计能发现偏差。
- [权限边界](../tests/host-boundaries.sh)覆盖不同 umask、中文和空格状态路径、链接、FIFO、只读文件、shell 加载段及挂载目录。可用状态目录的路径规则与引导对登录家目录的命名限制各自独立。
- [凭据保护](../tests/host-secrets.sh)动态生成标记，检查输入、轮换、模拟更名失败、命令输出、日志、快照、临时 Git 索引和调用 Nix 前的拒绝行为。
- [引导流程](../tests/bootstrap-flow.sh)使用系统命令替身，核对异常配置在提权或调用 Nix 前被拒绝。
- [并发和信号测试](../tests/host-concurrency.sh)用管道同步多个 CLI 进程，检查写入互斥、日志失败、信号处理和残留锁。另在模拟引导、恢复和卸载过程中注入中断和并发请求。

## 隔离生命周期测试

可选的 `bash tests/lifecycle.sh` 在断网 Bubblewrap 中使用 Git HEAD 副本、临时 HOME 和 Nix 写入层。它审计真实引导、只读安全诊断、离线诊断、日志预览和删除、切换、卸载预览与执行，检查模拟凭据未进入 flake 源副本、激活脚本、生成的 Nix 配置或状态目录。运行条件见[隔离测试说明](backup.md#验证方法)。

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
