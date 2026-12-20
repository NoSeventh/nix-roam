# 配置备份与旧安装接管

`roam backup` 保存本机用户配置及选配状态，适合在升级、迁移或修改配置前运行。备份保存在同一台机器的私有状态目录。请另行安排磁盘故障时可用的异机备份。当前版本提供记录、预览、备份和校验。恢复与卸载命令尚未实现。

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

备份与引导共用写入锁。请避开其他配置编辑、切换或清理操作，快照没有文件系统级的原子性。采集期间发现激活世代改变时会停止发布。

## 存放与检查

默认目录为 `${XDG_STATE_HOME:-$HOME/.local/state}/nix-roam`。备份必须位于检出和 Nix store 之外。新建私有目录权限为 0700，备份文件为 0600。已有日志、旧备份的权限不变。不要把整个目录提交到 Git 或复制到会由 `path:./.` 打包的仓库中。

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

含常见私钥头、`access-tokens`、`GH_TOKEN` 或 `GITHUB_TOKEN` 赋值的文件标为 `excluded`，不复制内容。其他配置中仍可能含有凭据，备份没有加密。校验使用 SHA-256，检查当前用户、架构、家目录、清单结构、文件权限和内容。读取备份内容时只使用数字编号。校验可发现损坏，不能证明同一账号下被整体替换的备份可信。

## 中断与排障

- 安装器或构建失败时，保留 `transactions/initial`。重试会先核对最初的内容和身份。不要用当前配置替换原始记录。
- 首次激活失败后可能已有基线但尚无安装记录。排查[激活冲突](troubleshooting.md#第-7-步失败)后重新引导。若只有登录自检失败，成功激活的世代和安装记录都会保留。
- 进程被强制终止可能留下 `transactions/writer.lock`。先确认没有正在进行的引导或备份，再用 `rmdir` 移除这个空锁目录。保留其他暂存数据，损坏的原始记录需要人工检查。
- 发现符号链接父目录、权限异常或特殊文件时先核实路径。不要直接删除原文件、重算摘要或给命令加 sudo。

## 验证方法

`bash tests/run-all.sh` 已包含 [备份用例](../tests/roam-backup.sh)、[宿主安全检查](../tests/host-safety.sh) 和模拟引导。均在临时目录执行。

`bash tests/lifecycle.sh` 在匹配当前账号和家目录的 Git HEAD 副本中测试真实首次激活、重复安装、手动快照、切换和校验。需要普通 Linux 用户、位于 `/home` 下的家目录、Bubblewrap 用户命名空间和临时 overlay 支持、来自 store 的 Nix 及已缓存的输入和默认环境依赖。该测试断网运行，宿主文件系统只读，HOME 与 Nix 写入隔离。环境不支持时会失败退出，不会回退到真实家目录激活。
