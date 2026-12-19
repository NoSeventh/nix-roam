# roam 操作与排障

[roam.sh](../packages/roam.sh) 显式加载 [命令文件](../packages/roam/)。[roam.nix](../packages/roam.nix) 将命令目录固定到 Nix store，和 Bash 补全一起安装。`jq`、`nh` 等由 CLI 列表提供，Home Manager 命令由引导脚本安装。切换前可直接执行 `bash packages/roam.sh <命令>` 使用检出中的版本。

[core.sh](../packages/roam/core.sh) 统一校验架构、目标和日志路径。[switch.sh](../packages/roam/switch.sh) 负责登录用户检查与切换。[diagnostics.sh](../packages/roam/diagnostics.sh) 提供 `info`、`status`、`doctor`，后两者分别读取一次世代列表，再用[同一套比较逻辑](../packages/roam/generations.sh)核对当前配置。

在仓库根运行 `bash tests/roam-functions.sh` 可执行全部 roam 命令测试。各组也能独立运行，例如 `bash tests/roam-modules.sh` 和 `bash tests/roam-generations.sh`。

## 切换与验证

`roam info` 显示发行版、内核、WSL、架构和工具状态。在仓库根还会解析当前用户名。`roam switch` 校验 `id -un` 与 `meta.json`，再调用以下命令，ARM64 会使用 `aarch64-linux`。

```bash
nh home switch --diff always --configuration x86_64-linux path:./.
```

`--configuration` 显式指定输出，`path:./.` 保留 [本地选配](modules.md)。若缺少 nh，可先用 `home-manager switch --flake path:./.#x86_64-linux`。`switch` 的额外参数传给 nh。

- `roam check` 默认求值本机输出。`roam check x86_64-linux aarch64-linux` 并行求值、按输入顺序报告，全部完成后返回汇总状态。`--build` 串行执行 `nix build --no-link`，跨架构构建需要对应的构建环境。
- `roam status` 将检出求值所得的激活路径与 `home-manager generations` 的当前及历史路径比较。检出匹配历史世代时，可能做过回滚或回退过代码。若 Home Manager 已登记新世代，但 `$XDG_STATE_HOME/home-manager/gcroots/current-home`（默认在 `~/.local/state` 下） 仍指向上一代，会报告激活记录不一致。此时 `doctor` 返回失败，请核对上次切换日志，按需完成[旧版迁移](bootstrap.md#旧版-linux-迁移)再切换。
- `roam doctor` 额外检查[命令来源](portability.md#命令由谁提供)、用户名、磁盘空间、世代数量和镜像响应。找不到必需命令会失败，用户或项目覆盖命令只提醒。检查失败时返回非零。
- `roam doctor --offline` 跳过镜像探测，漂移比较使用 `nix eval --offline`。本机需已有锁定的 flake 输入，否则求值可能失败。
- `roam flake --all` 在本地读锁文件。`roam update` 调用 `nix flake update` 并显示差异。可点名多个输入，交互回车、非交互 EOF 和 `--all` 都会选择全部输入。更新后单独验证、提交和切换。

默认日志目录为 `${XDG_STATE_HOME:-$HOME/.local/state}/nix-roam`，切换、体检、回滚和挂载操作各自记录日志。

## 安装体积

在 Git 检出根运行 `roam size`，比较同架构 `.#` 默认配置和 `path:./.` 本机配置。命令离线求值，使用 `nix path-info` 读取已构建的激活包。缺少依赖缓存或产物时会失败，不会自动构建或激活。以 x86_64 为例，可先运行以下命令。

```bash
nix build --no-link .#homeConfigurations.x86_64-linux.activationPackage
roam check --build
roam size --top
```

每个闭包内共享的 store 路径只统计一次。显示的是运行依赖的 NAR 体积，实际下载量、磁盘占用和清理后可释放空间都可能不同。`--top` 额外列出本机最大的十个单独路径，大小包含该路径自身的数据。若要知道关闭某项工具能减少多少依赖，需比较两套构建结果。`roam module migrate` 用法见[旧版迁移](bootstrap.md#旧版-linux-迁移)。

## 世代管理

`roam rollback --list` 列出世代，`roam rollback 21` 激活指定世代。省略编号时选择上一条内容不同的世代。执行前默认确认，`--yes` 跳过确认。重新激活可能生成新的世代号，不会自动修改 Git 检出和本机选配。

`roam gc --dry-run` 预览命令。默认只清理用户的旧世代与无引用路径，保留期限为 14 天。`--older-than 30d` 修改期限，`--all` 删除所有非当前世代。显式加 `--system` 才在用户清理后通过 sudo 清理 root 环境。删除的世代不能直接回滚，仍被其他 GC 根引用的路径会保留。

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

启动时加锁防止重复挂载，严格检查主机密钥，最多等待约 15 秒确认成功。失败时检查日志目录的 `mnt.log` 和 `mnt-start-*.log`。`status` 用 `findmnt --nocanonicalize --types fuse.sshfs` 查询挂载表，不访问远端路径，未挂载时退出码为 1。

## pre-push：验证推送快照

`git config core.hooksPath .githooks` 可启用 [pre-push](../.githooks/pre-push)。它读取 Git 提供的待推送 SHA，将 annotated tag 解析为提交并去重。对于新增分支、无法比较的远端 SHA、涉及求值输入或未知路径的变化，使用锁定 SHA 的 `git+file` 引用并行求值两个 Linux 默认输出。全部待检快照检查完才返回失败。仅涉及已知非输入、删除或空差异时跳过。

工作树、索引、当前 HEAD 和本机选配均不会覆盖待推送的快照。单次跳过可用 `git push --no-verify`。另见 [同步说明](../.github/SYNC.md)。
