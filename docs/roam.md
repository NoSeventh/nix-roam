# roam 操作与排障

[roam.sh](../packages/roam.sh) 显式加载 [命令文件](../packages/roam/)。[roam.nix](../packages/roam.nix) 将命令目录固定到 Nix store，和 Bash 补全一起安装。`jq`、`nh` 等由 CLI 列表提供，Home Manager 命令由引导脚本安装。切换前可直接执行 `bash packages/roam.sh <命令>` 使用检出中的版本。

[core.sh](../packages/roam/core.sh) 统一探测发行版名称（供 `info` 和 `gc` 共用），并校验架构、目标和日志路径。[switch.sh](../packages/roam/switch.sh) 负责登录用户检查与切换。[diagnostics.sh](../packages/roam/diagnostics.sh) 提供 `info`、`status`、`doctor`，其中 `status` 和常规体检分别读取一次世代列表，再用[同一套比较逻辑](../packages/roam/generations.sh)核对当前配置。

`roam --help` 按使用场景列出命令，并标明哪些操作可在仓库外执行。仅对帮助末尾列出的子命令使用 `--help`。例如 `roam switch --help` 会进入切换流程并把参数传给 nh。

在仓库根运行 `bash tests/roam-functions.sh` 可执行全部 roam 命令回归脚本。完整回归（含帮助、补全和宿主安全）用 `bash tests/run-all.sh`。各组也能独立运行，例如 `bash tests/roam-modules.sh` 和 `bash tests/roam-generations.sh`。按分组选择、查看耗时及其与完整回归的关系见[如何验证](host-safety.md#如何验证)。

## 切换与验证

`roam info` 显示发行版、内核、WSL、架构和工具状态。在仓库根还会解析当前用户名。`roam switch` 校验 `id -un` 与 `meta.json`，再调用以下命令，ARM64 会使用 `aarch64-linux`。

```bash
nh home switch --diff always --configuration x86_64-linux path:./.
```

`--configuration` 显式指定输出，`path:./.` 保留 [本地选配](modules.md)。若缺少 nh，可先用 `home-manager switch --flake path:./.#x86_64-linux`。`switch` 的额外参数传给 nh。

- `roam check` 默认求值本机输出。`roam check x86_64-linux aarch64-linux` 并行求值、按输入顺序报告，全部完成后返回汇总状态。`--build` 串行执行 `nix build --no-link`，跨架构构建需要对应的构建环境。
- `roam status` 将检出求值所得的激活路径与 `home-manager generations` 的当前及历史路径比较。检出匹配历史世代时，可能做过回滚或回退过代码。若 Home Manager 已登记新世代，但 `$XDG_STATE_HOME/home-manager/gcroots/current-home`（默认在 `~/.local/state` 下） 仍指向上一代，会报告激活记录不一致。此时 `doctor` 返回失败，请核对上次切换日志，按需完成[旧版迁移](bootstrap.md#旧版-linux-迁移)再切换。
- `roam doctor` 额外检查[命令来源](portability.md#命令由谁提供)、用户名、磁盘空间、世代数量和镜像响应。找不到必需命令会失败，用户或项目覆盖命令只提醒。检查失败时返回非零。
- [`roam doctor --safety`](host-safety.md#只读安全诊断) 可在仓库外检查本机安装、备份、事务、日志和 token 权限、激活登记、托管链接、加载段及挂载表，并按默认策略统计四类历史清理候选。只读、离线、无日志，不执行 Nix。提醒返回 0，出现失败项返回 1。与 `--offline`、`--path` 分开使用。
- `roam doctor --offline` 跳过镜像探测，漂移比较使用 `nix eval --offline`。本机需已有锁定的 flake 输入，否则求值可能失败。
- `roam flake --all` 在本地读锁文件。`roam update` 调用 `nix flake update` 并显示差异。可点名多个输入，交互回车、非交互 EOF 和 `--all` 都会选择全部输入。更新后单独验证、提交和切换。

默认日志目录为 `${XDG_STATE_HOME:-$HOME/.local/state}/nix-roam`，切换、常规体检（含 `--offline`）、回滚和挂载启停会记录日志。已挂载时重复启动会静默返回。新运行日志默认 `0600`，文件名包含时间和随机后缀。详见[宿主文件保护](host-safety.md)。

切换、回滚、依赖更新、实际 GC、`prune` 实际删除和挂载启动都受[共享写入锁](host-safety.md#写入锁与故障恢复)保护。切换、回滚和挂载操作中，如果底层命令成功但日志管道失败，`roam` 提示原命令退出码并返回 74。先核对世代或挂载状态，再决定是否需要重试。命令自身出错时保留原退出码。

## 配置备份

在检出根用 `roam backup --dry-run` 预览，再用 `roam backup` 保存快照。首次接管旧机器请先阅读[备份与接管说明](backup.md)。`roam backup --list` 和 `roam backup --verify` 可在仓库外运行。备份不激活配置，世代回滚仍使用 `roam rollback`。

## 恢复配置

`roam restore --list` 可在任意目录列出可用备份。使用 `roam restore <编号> --dry-run` 预览，确认后运行 `roam restore <编号>`。已有改动默认保留，实际执行后仍有冲突返回 2。需要替换、继续中断的恢复或取消时，请看[恢复规则](backup.md#从备份恢复配置)。Home Manager 托管的文件仍由世代管理。

## 安全卸载

在仓库根运行 `roam uninstall --dry-run`，确认恢复来源和保留项后执行 `roam uninstall`。旧机器需要先核对安装记录。卸载保留 Nix 和独立软件，完成后 `roam` 会从 profile 消失。中断时在原检出运行 `bash packages/roam.sh uninstall --resume --dry-run`。详见[卸载与重装](uninstall.md)。

## 使用发行版工具

以下命令可以在任意目录执行，直接从检出使用时把 `roam` 换成 `bash packages/roam.sh`。

```bash
roam doctor --path gcc ssh git
roam native gcc --version
roam native git status
roam native
# 完成维护后
exit
```

- `roam doctor --path` 列出用户 profile 的命令，对比当前 PATH 和宿主目录中的可执行文件。也可指定多个名字，包括只在宿主存在的命令。输出区分 Nix、Nix 覆盖宿主、宿主、其他路径和缺失。它只查路径，不运行被检查的命令，不写日志，不访问镜像。当前交互 shell 的别名和函数请用 `type -a` 另查。
- [native.sh](../packages/roam/native.sh) 将子进程的 PATH 限定为 `/usr/sbin:/usr/bin:/sbin:/bin`，清除继承的项目工具链、Nix 和 npm 等环境变量，保留家目录、身份、终端、语言和部分会话连接变量。无参数或指定 `bash` 时使用宿主 Bash 的 `--noprofile --norc`。运行单条命令时传入命令名及其参数，找不到时返回 127，其他情况透传退出码。
- 子进程与当前用户共用工作目录、文件、权限和网络。Git 仍能读取个人配置，程序也可以主动加载配置或另启登录 shell。此功能只切换命令搜索路径和子进程环境，不能用来隔离不可信程序。

## 安装体积

在 Git 检出根运行 `roam size`，比较同架构 `.#` 默认配置和 `path:./.` 本机配置。命令离线求值，使用 `nix path-info` 读取已构建的激活包。缺少依赖缓存或产物时会失败，不会自动构建或激活。以 x86_64 为例，可先运行以下命令。

```bash
nix build --no-link .#homeConfigurations.x86_64-linux.activationPackage
roam check --build
roam size --top
```

每个闭包内共享的 store 路径只统计一次。显示的是运行依赖的 NAR 体积，实际下载量、磁盘占用和清理后可释放空间都可能不同。`--top` 额外列出本机最大的十个单独路径，大小包含该路径自身的数据。若要知道关闭某项工具能减少多少依赖，需比较两套构建结果。`roam module migrate` 用法见[旧版迁移](bootstrap.md#旧版-linux-迁移)。

## 历史数据与日志清理

在任意目录运行。旧版命令尚未更新时，在新版检出根用 `bash packages/roam.sh prune` 加同样的参数。查看和清理均不调用 Nix、sudo 或网络。只使用本机状态目录，依赖 Linux 的 `/proc/self/mountinfo` 和 CLI 环境已有的 GNU 工具。

| 命令 | 行为 |
|---|---|
| `roam prune --list` | 汇总基线、快照、事务、迁移备份和日志的数量及磁盘占用。加 `--logs` 只统计日志 |
| `roam prune` 或 `roam prune --dry-run` | 列出候选日志的文件名、分类统计和预计释放空间。只读，不创建状态目录或日志 |
| `roam prune --logs --older-than 60d --keep 10 --dry-run` | 预览每类至少保留最新 10 份、只考虑超过 60 天的日志 |
| [`roam prune --snapshots --list`](backup.md#快照保留与清理) | 校验快照和引用，逐份显示用途和保留原因。用 `roam prune --snapshots --dry-run` 预览候选 |
| `roam prune --transactions --list` | 分别列出已完成和已取消的恢复记录及保留原因。用 `--dry-run` 替换 `--list` 只看候选 |
| `roam prune --migrations --dry-run` | 预览过期的模块迁移备份。用 `--list` 替换 `--dry-run` 查看每份的保留原因 |
| `roam prune --logs` | 按默认策略列出计划，确认后永久删除候选日志。回车、否定回答或输入结束均取消 |

`prune` 和 `doctor --safety` 共用日志、快照和历史记录的清理计划。每次调用只读取一次当前时间，显式传入保留天数和最低份数。未指定的参数由各类别按自己的默认值处理。实际清理时，确认后在写入锁内按同一时间和策略重新扫描，计划有变化就停止。删除前仍逐项复核。

**每次清理只能显式指定一种类别。** 无参数仍只预览日志。除日志外，三类清理都需要 jq。去掉示例中的 `--dry-run` 可按自定义策略执行。自动化可给实际清理加 `--yes` 跳过交互确认，仍会输出并复核计划。不可把 `--yes` 与统计或预览混用。没有定时任务，安装、切换、备份和 `roam gc` 都不会自动运行此命令。

| 日志类别 | 仅清理早于此期限的文件 | 每类至少保留 |
|---|---:|---:|
| 引导 `linux`、回滚 `rollback` | 90 天 | 3 份 |
| `switch`、`doctor`、`mnt-start`、`mnt-stop` | 30 天 | 5 份 |

按**最后修改时间**计算，每天 24 小时。各类分别按时间从新到旧排序，同一时间按文件名倒序。先保留最新的指定份数，再从剩余文件中挑选严格超过期限的日志。恰好在分界时间或未来的文件保留。`--older-than Nd` 和 `--keep N` 可单独覆盖各类默认值，N 为 1 到 99999 的十进制整数。

统计中的基线按有无计数，其他历史目录按直接子项计数，包含未完成记录。空间按已分配磁盘块估算，可能受共享文件、压缩或打开的文件影响。常规统计和日志清理均不读取清单与正文，备份完整性请另用 `roam backup --verify`。遇到锁冲突、未完成事务或日志变化，按[删除保护](host-safety.md#日志删除保护)核对后重新预览。

### 恢复记录与迁移备份

| 选项 | 分组与计时依据 | 默认保留 |
|---|---|---|
| `--transactions` | `restore-complete.*`、`restore-cancelled.*` 分开统计，按归档外层目录修改时间 | 每组 180 天且至少 5 份 |
| `--migrations` | `backups/local.<架构>.json.<随机串>` 按 x86_64-linux 和 aarch64-linux 分开统计，按备份文件修改时间 | 每组 180 天且至少 3 份 |

同样先保留每组最新的份数，再判断是否严格超期。两种清理均支持 `--older-than Nd` 和 `--keep N`。例如只读检查时可以运行以下命令。

```bash
roam doctor --safety
roam prune --transactions --dry-run
roam prune --migrations --older-than 365d --keep 5 --dry-run
```

核对后，单独运行 `roam prune --transactions` 或 `roam prune --migrations --older-than 365d --keep 5` 并确认。**恢复记录删除后会失去该次操作的历史和引用，快照本身仍在。** 若要腾出快照空间，再运行 `roam prune --snapshots --list` 核对剩余引用和保留原因。尚有其他引用的快照继续受保护。卸载记录、初始基线、当前选配、用户文件旁的备份和未完成的事务始终不在这两类候选内。

`doctor --safety` 只报告按默认策略计算的候选数与合计空间。有候选仅提醒，发现清理暂存或无法核对时先看[保护与中断处理](host-safety.md#恢复记录与迁移备份删除保护)。所有清理都需要单独发起。

## 世代管理

`roam rollback --list` 列出世代，`roam rollback 21` 激活指定世代。省略编号时选择上一条内容不同的世代。执行前默认确认，`--yes` 跳过确认。重新激活可能生成新的世代号，不会自动修改 Git 检出和本机选配。

使用普通账号运行 `roam gc --dry-run` 预览命令。`roam gc` 默认以当前用户权限清理，保留期限为 14 天。`--older-than 30d` 修改期限，`--all` 删除可清理的所有非当前世代。底层 `nix-collect-garbage` 可能涉及多个可访问的 profile，详见 [Nix 的清理范围](https://nix.dev/manual/nix/2.35/command-ref/nix-collect-garbage.html)。删除的世代不能直接回滚，仍被 GC 根引用的路径会保留。

**单用户 Nix 请省略 `--system`。** 多用户安装可先用 `roam gc --system --dry-run`。脚本要求标准 daemon socket 存在，检查 store、daemon socket 目录、宿主 sudo 和系统清理程序的所有权与路径权限，包括符号链接途经的目录。系统程序从 `/nix/var/nix/profiles/default/bin`、`/usr/bin`、`/bin` 依次选择。仅接受 root 管理的路径，允许多用户 store 常见的 1775 权限。自定义安装路径未通过检查时请由管理员单独维护。

校验失败时，预览也会返回非零，不执行任何清理。校验通过后，实际运行先清理用户环境，成功后再用 sudo 执行已校验的系统程序。预览不会验证 sudo 授权，第二步失败时第一步已删除的世代不会恢复。

## SSHFS

### mnt Linux 自动挂载故障与排查

启用 `mnt` 后，激活会创建 `~/mnt/juno`，交互式 Bash 启动时尝试 `roam mnt start`。CLI 提供 SSHFS、OpenSSH、findmnt、flock 和 mountpoint。宿主负责 FUSE 和 fusermount3 或 fusermount。WSL2 也使用直接挂载，无需 systemd。

本机选配含 `mnt` 时，`roam doctor` 会检查工具、`/dev/fuse` 读写权限、卸载命令，以及用户 `~/.ssh/known_hosts` 中是否有目标主机。它只用 `ssh-keygen -F` 查本地记录，不连接远端，不访问挂载目录。自定义主机别名、端口、系统主机表或其他密钥文件可能触发提醒。此检查不能确认密钥认证或实际挂载权限。

新机器先用 `ssh xuqihao@lxlogin.ihep.ac.cn` 核对主机指纹并配置公钥认证。若私钥加密，确保当前会话可访问已解锁的 ssh-agent。排查时可运行：

```bash
ssh-keygen -F lxlogin.ihep.ac.cn
ssh -o BatchMode=yes -o ConnectTimeout=8 xuqihao@lxlogin.ihep.ac.cn true
roam mnt start
roam mnt status
roam mnt stop
```

[挂载目录准备脚本](../modules/mnt/prepare.bash)仅为新目录设置 `0755`，不修改原有目录权限。取得共享写入锁后先读挂载表，已存在 SSHFS 时不再创建启动日志。实际启动和验证期间持有共享写入锁，另用 `flock` 防止重复挂载。启动后释放两把锁。连接严格检查主机密钥，最多等待约 15 秒确认成功。失败时检查日志目录的 `mnt.log` 和 `mnt-start-*.log`。`status` 用 `findmnt --nocanonicalize --types fuse.sshfs` 查询挂载表，不访问远端路径，未挂载时退出码为 1。

## pre-push：验证推送快照

`git config core.hooksPath .githooks` 可启用 [pre-push](../.githooks/pre-push)。它读取 Git 提供的待推送 SHA，将 annotated tag 解析为提交并去重。对于新增分支、无法比较的远端 SHA、涉及求值输入或未知路径的变化，使用锁定 SHA 的 `git+file` 引用并行求值两个 Linux 默认输出。全部待检快照检查完才返回失败。仅涉及已知非输入、删除或空差异时跳过。

工作树、索引、当前 HEAD 和本机选配均不会覆盖待推送的快照。单次跳过可用 `git push --no-verify`。另见 [同步说明](../.github/SYNC.md)。
