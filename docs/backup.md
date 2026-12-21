# 配置备份与旧安装接管

`roam backup` 保存本机用户配置及选配状态，适合在升级、迁移或修改配置前运行。备份保存在同一台机器的私有状态目录。请另行安排磁盘故障时可用的异机备份。已有备份时请先[预览恢复计划](#从备份恢复配置)。需要解除当前用户的管理时，请先[预览安全卸载](uninstall.md)。

## 已有安装

如果以前用过 nix-roam，建议在更新选配或切换世代前，在新版检出根目录使用源码入口。旧版 `roam` 可能没有 backup 命令。

```bash
bash packages/roam.sh backup --adopt --dry-run
bash packages/roam.sh backup --adopt
bash packages/roam.sh backup --verify
```

先看预览，核对账号、家目录和候选文件，再执行第二行。脚本从 Home Manager 的 `gcroots/current-home` 识别实际激活的世代，要求该世代提供 `roam`。接管记录标为 `adopted`，安装前状态为未知。原来的同目录备份和选配迁移备份都会保留。

| 标记 | 含义 |
|---|---|
| `home` | 固定检查的登录、Git、SSH、Nix 和 shell 配置 |
| `repo` | 当前检出的 `flake.lock` 和本机 `local.<架构>.json` |
| `managed` | 从所用世代的 `home-files` 清单发现的其他受管配置 |
| `candidate` | 固定配置旁的 `.bak-年月日-时分秒` 或 `.backup`，原始归属待核对 |
| `migration` | 旧版 `backups/local.<架构>.json.*` 中匹配的普通文件 |

当前路径缺失只表示采集时不存在。候选文件的日期、名称都不能单独证明它是安装前原件。重复接管只校验已有记录。普通快照也可以在接管前创建。接管不会写入选配、补充模块或激活世代。[旧版模块迁移](bootstrap.md#旧版-linux-迁移)仍需单独完成。

## 新机首次安装

使用 `bash bootstrap/bootstrap.sh`。通过用户、安装条件检查后，[引导脚本](../bootstrap/linux.sh) 在安装 Nix、配置缓存和输入新 token 之前，使用 [lifecycle.sh](../packages/roam/lifecycle.sh) 暂存下列文件的状态。

- `~/.bashrc`、`~/.bash_profile`、`~/.bash_login`、`~/.profile`、`~/.zprofile`、`~/.zshrc` 和 `~/.config/fish/config.fish`
- `~/.gitconfig`、`~/.config/git/config`、`~/.ssh/config` 和 `~/.config/nix/nix.conf`
- 依赖锁和本机选配文件，包括原本没有选配文件的情况

构建成功后，[backup.sh](../packages/roam/backup.sh) 使用构建产物的 jq 生成清单。此时才知道本次 Home Manager 具体管理哪些配置，因此其他受管的 `.config` 文件记录的是**首次激活前**的状态。脚本只遍历世代的文件树，再按相对路径查看对应的用户文件。目录本身只记录类型和权限。额外路径限制为常规文件名，跳过 Nix 配置子目录、敏感名称与重复项。

校验通过后发布一次 `baseline`。原来的同目录备份、失败恢复和 Home Manager 冲突处理仍生效。激活成功后写入 `installation.json`，保留首次激活世代、先前世代、清单摘要及 zsh、fish 加载段标记。重复引导不会刷新基线。检测到已有 nix-roam 时不会自动把现状认作原始环境，请走旧安装接管。

## 手动快照

| 命令 | 行为 | 位置 |
|---|---|---|
| `roam backup --dry-run` | 列出采集范围和文件类型，不写入状态 | 仓库根 |
| `roam backup` | 创建独立快照，不自动清理旧快照 | 仓库根 |
| `roam backup --list` | 逐行显示编号、类型、时间和条目数 | 任意目录 |
| `roam backup --verify` | 验证所有清单、文件和安装记录引用 | 任意目录 |
| `roam backup --verify baseline` | 只验证基线，也可用列表中的快照编号 | 任意目录 |

备份写入、引导、恢复、卸载、选配写入、切换、回滚、依赖更新、实际 GC、`prune` 实际删除和 SSHFS 启动共用[写入锁](host-safety.md#写入锁与故障恢复)。直接调用 Home Manager、旧版工具或手工编辑不会遵守这把锁。请避开其他配置编辑、切换或清理操作，快照没有文件系统级的原子性。采集期间发现激活世代改变时会停止发布。

## 快照保留与清理

先在任意目录用 `roam prune --snapshots --list` 查看各份快照的编号、用途、占用及保留原因。旧版命令没有此选项时，在新版检出根运行 `bash packages/roam.sh prune --snapshots --list`。需要本机已有 jq，无需先迁移、接管或切换。预览会校验备份内容，快照多时可能需要等待。

| 用途 | 清单字段 `purpose` | 仅考虑严格超过 | 每类至少保留 |
|---|---|---:|---:|
| 手动备份 | `manual` | 90 天 | 10 份 |
| 恢复前安全快照 | `pre-restore` | 180 天 | 5 份 |
| 卸载前安全快照 | `pre-uninstall` | 365 天 | 3 份 |

清单沿用版本 1 和 `kind=snapshot`，新建时在计算摘要前写入可选的 `purpose`。`backup --list` 和 `restore --list` 沿用原来的四列。旧清单无需改写。旧版安全快照可以从事务记录识别，无法确定用途的快照显示为 `unknown` 并保留。

**先保护引用，再按类别保留。** 当前及归档基线、所有接管快照、安装记录引用、恢复的来源和安全快照、卸载的安全快照都受保护。恢复即使已完成或取消，记录仍会保护两份引用。卸载完成、重装归档后也继续保护。单独[清理已归档的恢复记录](roam.md#恢复记录与迁移备份)后，只解除该记录对恢复来源和恢复前快照的引用。下次显式清理快照时，才会对已无引用的快照按用途重新计算保留份数和期限。失去用途线索的旧清单继续按未知用途保护。

受保护对象不占最低份数。其余快照按清单的 `created` 从新到旧排序，同一秒按编号倒序。时间按当前本地时区解释，每天 24 小时，恰好到期或时间在未来的快照保留。例如有 12 份超过 90 天的手动快照，其中一份被恢复记录引用，默认会保留它和其余快照中最新的 10 份，仅最旧的一份进入候选。

```bash
roam prune --snapshots --list
roam prune --snapshots --dry-run
roam prune --snapshots --older-than 180d --keep 15 --dry-run
```

核对预览后，执行 `roam prune --snapshots` 并确认可按默认策略永久删除。使用自定义策略时保留预览所用的 `--older-than`、`--keep` 参数，只去掉 `--dry-run`。两个选项分别覆盖三类快照的期限和份数。输入结束、回车或否定回答会取消。自动化可用 `--yes` 跳过确认，所有保护仍生效。`--snapshots` 不能与其他清理类别混用。遇到校验失败或中断时，按[快照删除保护](host-safety.md#快照删除保护)核对。

## 从备份恢复配置

`roam restore` 读取 5.4A 的版本 1 清单，包括基线、普通快照和旧机接管快照。已安装的命令较旧时，在新版检出根用 `bash packages/roam.sh restore`。下面以基线为例。旧机接管没有基线，请用列表第一列的实际编号替换 `baseline`。

```bash
roam restore --list
roam restore baseline --dry-run
roam restore baseline
```

列表可在仓库外查看。其他操作需在仓库根执行。预览不创建锁、快照或配置。实际执行会先显示计划，请核对目标和内容来源，再输入 `y` 确认。回车或输入结束都会取消。`--yes` 仅跳过确认，不扩大覆盖范围。

| 目标状态 | 恢复行为 |
|---|---|
| 备份中有普通文件，当前缺失 | 补齐固定清单内的文件和必要父目录，保留原文件权限 |
| 目标内容和权限都相同 | 跳过。重复执行没有新任务时不创建安全快照 |
| 现有普通文件内容或权限不同 | 默认保留并报告冲突。只允许用 `--replace` 逐个点名 |
| Home Manager 正在托管，或备份属于 `managed` | 不直接写入，即使托管链接丢失也不补写普通文件 |
| 备份原本缺失、是目录、链接、排除项或历史候选 | 不删除现有文件，不重建链接，不自动采用候选 |
| 目标为符号链接、硬链接、其他用户的文件或检测到敏感字段 | 禁止替换。父目录为符号链接会停止恢复 |

固定清单见[新机首次安装](#新机首次安装)。仓库中只恢复本机 `local.<架构>.json`，`flake.lock` 和 Git 版本仅供对照。设置文件按原字节恢复，不自动合并用户改动或加载段。选配必须符合当前模块注册表、架构和布局规则。缺失时可以恢复旧版未标记选配，但不能用它替换已经迁移的选配。

### 明确替换已有文件

例如，要把 x86_64 机器的选配恢复为某份快照，可将 `id` 设为列表中的实际编号。ARM64 将文件名改为 `local.aarch64-linux.json`。

```bash
roam restore "$id" --dry-run --replace local.x86_64-linux.json
roam restore "$id" --replace local.x86_64-linux.json
roam check
```

`--replace` 后使用相对名字，例如 `.profile` 或 `.ssh/config`，可以重复指定。**这项授权会替换文件的全部内容，计划中其他缺失的文件也会一同补齐。** 参数不匹配或目标不允许替换时，整个计划会在写入前停止。实际执行后若有未解决冲突，安全项目仍会完成，退出码为 2。预览中显示冲突本身不会使预览失败。

恢复不会运行 Nix 构建、切换世代、执行备份中的程序或清理文件。恢复选配后自行核对 `roam check` 的结果，再决定是否 `roam switch`。需要旧版托管配置时，先用 [roam rollback --list](roam.md#世代管理) 对照世代。找不到旧世代时可核对仓库提交、锁文件和选配后重建。恢复基线不卸载 Home Manager。

### 安全快照与中断续做

确认后，在首次写入前创建并校验一份普通安全快照，终端会显示编号。计划绑定检出路径、用户、架构、激活世代以及来源和安全快照摘要。文件写入使用目标同目录的临时文件，校验后再更名。每完成一项就记录进度。整个计划跨多个文件，中断时已完成的修改会保留。

```bash
roam restore --resume --dry-run
roam restore --resume
```

在原检出继续。脚本重新验证两份备份、恢复记录和目标，跳过已完成的项。若某个文件在中断后被改动，续做会停止。需要放弃剩余步骤时运行 `roam restore --cancel --dry-run` 和 `roam restore --cancel`。取消会保留已经写入的文件及恢复前快照。需要找回被替换的普通文件，可预览安全快照并逐项点名替换。安全快照中原本缺失的路径不会被自动删除。

未完成的计划位于 `transactions/restore.pending`。完成或取消后，记录保留在同目录的 `restore-complete.*` 或 `restore-cancelled.*` 下。未完成时先续做或取消，再进行引导、备份写入、选配修改、切换或回滚。发生校验错误时保留现场，不要直接修改计划或重算摘要。

## 存放与检查

默认目录为 `${XDG_STATE_HOME:-$HOME/.local/state}/nix-roam`。备份必须位于检出和 Nix store 之外。新建私有目录权限为 0700，备份文件为 0600。已有日志、旧备份的权限不变。用 [`roam prune --list`](roam.md#历史数据与日志清理) 查看占用。日志、快照、已归档的恢复记录和选配迁移备份分别显式清理。始终保留安装记录、基线、卸载归档与未完成事务。不要把整个目录提交到 Git 或复制到会由 `path:./.` 打包的仓库中。

```text
installation.json
baseline/
  manifest.json
  manifest.sha256
  files/
snapshots/<时间.随机编号>/
  manifest.json
  manifest.sha256
  files/
transactions/
backups/
```

清单记录格式版本、UID、家目录、架构、时间、可获取的 Git 提交、世代路径和原文件权限。普通文件按编号保存内容。符号链接只保存目标字符串，悬空链接也保留。条目中的 `blob` 对应 `files/<编号>`。快照不会复制整个 store、项目、SSH 私钥目录、挂载目录、缓存、应用数据或专用的 GitHub token 文件。世代路径不构成 GC 根，旧世代回收后可能需要重新构建。

含常见私钥头、`access-tokens`、GitHub 或 npm 令牌赋值、密码字段或内嵌认证信息的 HTTP URL 等[敏感特征](host-safety.md#凭据与-nix-输入)的文件标为 `excluded`，不复制内容。其他配置中仍可能含有凭据，备份没有加密。校验使用 SHA-256，检查当前用户、架构、家目录、清单结构、文件权限和内容。读取备份内容时只使用数字编号。校验可发现损坏，不能证明同一账号下被整体替换的备份可信。

## 初始暂存收尾

首次引导先采集固定路径，再在构建成功后把这部分记录和本次世代托管的其他配置一起发布为 `baseline/`。发布和移除 `transactions/initial/` 分步执行。若在中间停止，基线和部分暂存可能同时存在。

1. 用 `bash packages/roam.sh doctor --safety` 查看状态。已有 jq 时可用 `bash packages/roam.sh backup --verify` 校验。不必先激活新版本。
2. 如果提示初始暂存待收尾，先核对日志和残留锁，确认要继续安装后，在原检出运行 `bash bootstrap/bootstrap.sh`。正式引导还会配置和激活环境。`--check`、诊断和备份校验只读。
3. 引导持锁核对正式基线、已有安装记录以及暂存的索引、摘要和剩余编号文件。索引根据版本 1 基线中的原始固定条目还原。原件由首次采集决定，重试不会按当前家目录重建基线。已清掉的暂存文件无需补回。
4. 检查通过后只移除核对过的初始副本、索引、摘要和空目录。出现未知文件、链接、权限异常、内容不符，或尚有副本但缺失索引或摘要时停止。先保留原件和暂存，核对日志和独立备份，勿直接移除整个目录。

已完成或已取消的恢复在归档步骤中断时，`restore.pending` 仍可能存在。重新预览后，按原选择执行 `roam restore --resume` 或 `roam restore --cancel`。若只留下空目录，按[事务状态](host-safety.md#中断后的事务判断)判断，无需手动创建 `record/`。

## 中断与排障

- 安装器或构建失败时，保留 `transactions/initial`。重试会先核对最初的内容和身份。不要用当前配置替换原始记录。
- 首次激活失败后可能已有基线但尚无安装记录。排查[激活冲突](troubleshooting.md#第-7-步失败)后重新引导。若只有登录自检失败，成功激活的世代和安装记录都会保留。
- 进程被强制终止可能留下 `transactions/writer.lock`。先确认没有正在进行的引导、备份、恢复、卸载、选配写入、切换、回滚、依赖更新、GC 或挂载启动，再用 `rmdir` 移除这个空锁目录。保留其他暂存数据，损坏的原始记录需要人工检查。
- 发现符号链接父目录、权限异常或特殊文件时先核实路径。不要直接删除原文件、重算摘要或给命令加 sudo。

## 验证方法

`bash tests/run-all.sh` 已包含 [备份用例](../tests/roam-backup.sh)、[恢复和故障注入](../tests/roam-restore.sh)、[卸载与续做](../tests/roam-uninstall.sh)、[宿主安全检查](../tests/host-safety.sh) 和模拟引导。均在临时目录执行。新增的[宿主文件变化审计、权限和凭据检查](host-safety.md#如何验证)也在同一入口运行。

`bash tests/lifecycle.sh` 在匹配当前账号和家目录的 Git HEAD 副本中测试真实首次激活、重复安装、手动快照、受保护路径拒绝、配置恢复、重复恢复、切换、卸载、重装和再次卸载。会核对原始内容、后续修改、独立软件和历史基线。需要普通 Linux 用户、位于 `/home` 下的家目录、Bubblewrap 用户命名空间、限额 tmpfs 和临时 overlay 支持、来自 store 的 Nix 及[所需的本地缓存](host-safety.md#隔离生命周期测试)。该测试断网运行，宿主文件系统只读，HOME 与 Nix 写入隔离。环境不支持时会失败退出，不会回退到真实家目录激活。
