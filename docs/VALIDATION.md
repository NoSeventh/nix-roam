# Linux 主线验证记录

按日期倒序记录宿主、命令和实际验证范围。求值、构建、激活和真实会话分开记录。历史结果只对应当时的检出。

多系统时期的完整记录可在有提交历史的检出中用 `git show b393582:docs/VALIDATION.md` 查阅。旧版实现见 `d4e6df9`。主线从下方 2026-12-18 的迁移开始。

## 2026-12-26 将 Home Manager 和默认包集对齐到 26.11

在 Gentoo Linux 2.18、x86_64 WSL2、独立 Nix 2.35.2 上验证。宿主无 `/etc/NIXOS`。

- Home Manager 切到 `release-26.11`（`9119e11`），跟随锁定的 `nixpkgs-stable`（`d33083e`）。默认 `pkgs`、校验和格式化均使用 stable，`lazygit` 暂时使用 `pkgs-unstable`。沿用两份 nixpkgs 与 Nixvim 的原有锁。
- `nix fmt` 和三个改动的 Nix 文件解析通过。x86_64、ARM64 默认激活包求值通过。x86_64 默认配置和本机 8 个已选模块的配置均通过无链接构建及 `tests/profile-tools.sh` 检查。
- 在成品中核对 store 路径，`gh` 2.108.0 和 `nh` 4.5.2 来自 stable，`lazygit` 0.68.0 来自 unstable。临时环境下验证了 `gh auth setup-git`、Lazygit 的交互启动和提交显示，以及 `nh home switch --diff always --configuration x86_64-linux path:./. --dry`。
- `bash tests/run-all.sh` 与 `nix flake check --offline --no-write-lock-file path:./.` 通过，`nix flake check --offline --no-write-lock-file --all-systems --no-build path:./.` 求值通过。
- 在隔离的 Git 快照运行 `bash tests/linux-matrix.sh`，默认选配、拒绝无效选配、21 个单模块和全开组合均通过。单模块与全开组合只做求值。ARM64 也只做求值。本机选配和当前世代链接核对无变化，本轮未执行激活。

## 2026-12-25 在 Fastfetch 中新增 Nix 状态卡片

在 Gentoo Linux 2.18、WSL2 x86_64、独立 Nix 2.35.2 上验证，无 `/etc/NIXOS`。

- 在 [home/fastfetch.nix](../home/fastfetch.nix) 末尾新增 `Nix` 分区（沿用圆角分框风格，使用 Nix 官方配色 `#5277c3` / `#7ebae4`），包含五项本地只读信息：`Nix Version`（版本与 single-user / multi-user）、`HM Generation`（读取 profile 符号链接与 mtime 显示当前世代 ID、激活时间、总世代数及 `current-home` 不一致提醒）、`Store Disk`（`df -Ph /nix` 用量与余量）、`Modules`（求值期注入 `config.roam.selectedModules`，按 `width - 2` 截断防溢出）、`Flake Inputs`（求值期注入核心输入 `shortRev`）。不触发 `nix eval`、不访问网络或挂载点、不写日志。
- 随后在 `Nix Version` 后补充 `Nixpkgs Release` 行（求值期读取 `inputs.nixpkgs.lib.trivial` 与 `inputs.nixpkgs-stable.lib.trivial` 的 `release` 和 `codeName`，当前为 `27.05 Axolotl (unstable)  |  26.11 Zokor (stable)`），补充构建通过（`p30zjy3i9bjn1xs376wxg8g9kxyvgxzh-home-manager-generation`）。
- 验证：`nix fmt home/fastfetch.nix` 通过（0 项重排）；`x86_64-linux` 本机选配与 `aarch64-linux` 默认配置求值通过（`Modules` 分别输出 `8: mnt, science, cpp, rust, go, writing, agents-cli, media-cli` 与 `default (0 optional)`）；生成 JSON 内命令通过 `sh -n` 语法检查；PTY 模拟渲染确认 `Nix` 卡片各行均精确对齐 93 列；`nix build --no-link path:./.#homeConfigurations.x86_64-linux.activationPackage` 构建通过（`w57ww05qw8f0x1qdxmzy82i9acxv048q-home-manager-generation`）；`fastfetch --pipe` 对比实测耗时均为 1075.7 ms（无额外耗时）；`git diff --check` 通过。
- 未激活到真实 `HOME`（执行 `roam switch` 后生效），未做 ARM64 构建；本次仅改动 `home/fastfetch.nix` 与本记录，未重跑 `tests/run-all.sh` / `nix flake check`。

## 2026-12-25 将 `NPM_CONFIG_PREFIX` 与 `~/.npm-global` 迁入可选 `node` 模块

在 Gentoo Linux 2.18、WSL2 x86_64、独立 Nix 上验证，无 `/etc/NIXOS`。

- 将 `NPM_CONFIG_PREFIX` 与 `home.file.".npm-global"` 从 [home/common.nix](../home/common.nix) 迁入 [modules/node/home.nix](../modules/node/home.nix)（并清理 `home/common.nix` 未使用的 `pkgs` 参数），避免未选 `node` 模块却使用 `nvm` 等外部版本管理器时因 `NPM_CONFIG_PREFIX` 冲突报错。保留 `NPM_CONFIG_REGISTRY`、`npmr` 别名和 [home/session.nix](../home/session.nix) PATH 中的 `~/.npm-global/bin`（兼容已有全局命令）。
- 同步更新 [AGENTS.md](../AGENTS.md)、[docs/mirrors.md](mirrors.md)、[docs/host-safety.md](host-safety.md) 和 [docs/modules.md](modules.md)。
- 验证：`nixpkgs-fmt --check home/common.nix modules/node/home.nix` 通过；`x86_64-linux` 与 `aarch64-linux` 默认求值均确认不含 `NPM_CONFIG_PREFIX` 和 `.npm-global`、保留 `NPM_CONFIG_REGISTRY` 和 `~/.npm-global/bin` PATH；临时副本单选 `["node"]` 的 `x86_64-linux` 求值确认恢复 `NPM_CONFIG_PREFIX=/home/xuqihao/.npm-global` 与 `.npm-global`；`x86_64-linux` 本机选配激活包无链接构建通过（核对 `hm-session-vars.sh` 不含 `NPM_CONFIG_PREFIX`、保留 `NPM_CONFIG_REGISTRY`，且 `home-files` 不含 `.npm-global`）；`git diff --check` 通过。
- 未改动真实 `HOME` 或 `~/.bashrc`，未激活，未重跑 `tests/run-all.sh` / `nix flake check`（本次仅移动 Nix 配置与文档，无 Shell 脚本或测试改动），未做 ARM64 构建。

## 2026-12-25 释放 `~/.bashrc` 为自由普通文件（B1 路线）

在 Gentoo Linux 2.18、WSL2 x86_64、独立 Nix 上验证，无 `/etc/NIXOS`。

- [home/session.nix](../home/session.nix) 移除 `~/.bashrc.local` 扩展口，将 `programs.bash` 生成的 `home.file.".bashrc".source` 重定向到 `~/.config/nix-roam/bashrc` 并设 `home.file.".bashrc".enable = lib.mkForce false`（保持 `~/.profile` 与 `~/.bash_profile` 由 HM 托管）。在 `linkGeneration` 之后运行 `home.activation.loadHMVarsInBash`，确保从旧版软链 `.bashrc` 升级时先拆除旧软链再安全创建普通文件。
- [home/session-loader.bash](../home/session-loader.bash) 新增 `bash` 分支（无 `$SHELL` 限制、拒绝软链/硬链接/FIFO、已含 `nix-roam/bashrc` 或标记则跳过，默认在末尾追加带标记守卫段）。同步更新 [bootstrap/linux.sh](../bootstrap/linux.sh)（`DOTFILES` 移出 `~/.bashrc`）、[packages/roam/uninstall.sh](../packages/roam/uninstall.sh)（支持 `.bashrc` 守卫段剥离并向后兼容旧世代软链卸载及缺失续做）、[packages/roam/safety.sh](../packages/roam/safety.sh)、相关测试与文档（[AGENTS.md](../AGENTS.md)、[docs/portability.md](portability.md)、[docs/bootstrap.md](bootstrap.md)、[docs/host-safety.md](host-safety.md)、[docs/uninstall.md](uninstall.md)）。
- 实测中修复三处问题：上游 HM `home.file.".bashrc"` 提供 `.source` 而非 `.text`；`uninstall.sh` 中 `.bashrc` 纳入加载段分支后缺失路径需在非 `plan` 阶段设为 `action=absent` 以支持旧世代中断续做还原；补齐测试中字面量 `$HOME/.config/nix-roam/bashrc` 的 `SC2016` 注释。
- 验证：`nixpkgs-fmt --check home/session.nix` 通过；`x86_64-linux` 与 `aarch64-linux` 均确认 `home.file.".bashrc".enable` 为 `false` 且 `xdg.configFile."nix-roam/bashrc".source` 正确求值；`x86_64-linux` 激活包无链接构建通过（核对 `home-files` 不含 `.bashrc`、含 `.profile`/`.bash_profile`/`.config/nix-roam/bashrc` 且 `loadHMVarsInBash` 排在 `linkGeneration` 之后）；`bash tests/run-all.sh` 全量通过（含 `host-boundaries: 65 passed`、`roam-uninstall: 39 passed`、`roam-safety: 53 passed`、`bootstrap-flow: 67 passed`）；`nix flake check --no-write-lock-file path:./.` 全部通过（`input-method-defaults`、`selection-metadata`、`shellcheck-scripts`、`roam-unit-tests`）。
- 字节级校验确认 `session-loader.bash` 追加的 `bash` 守卫块与 `uninstall.sh` 剥离块逐字节一致。
- 尚未激活到真实 `HOME`，未执行 ARM64 构建；基于 `git archive HEAD` 的隔离生命周期测试 `tests/lifecycle.sh` 与快照矩阵 `tests/linux-matrix.sh` 需在提交后按需运行。

## 2026-12-25 新增 `node` 模块与 `~/.bashrc.local` 扩展口

在 Gentoo Linux 2.18、WSL2 x86_64、独立 Nix 上验证，无 `/etc/NIXOS`。

- 新增可选模块 [modules/node/home.nix](../modules/node/home.nix)（`pkgs-stable.nodejs`，在 `nixos-26.11` 下为 `nodejs-24.22.3`）并在 [modules/registry.json](../modules/registry.json) 登记于「软件开发」分组。在 [home/session.nix](../home/session.nix) 通过 `programs.bash.initExtra = lib.mkOrder 2000` 增加交互式 `~/.bashrc.local` 加载口（检查 `HOME` 非空、普通文件且可读，放在所有托管片段之后）。
- 同步更新 [tests/linux-matrix.sh](../tests/linux-matrix.sh)、[README.md](../README.md)、[docs/modules.md](modules.md)、[docs/mirrors.md](mirrors.md)、[docs/portability.md](portability.md) 与 [docs/host-safety.md](host-safety.md)。
- `bash tests/run-all.sh` 全量通过（含 `module-registry: 64 passed, 0 failed`）。`nix fmt modules/node/home.nix home/session.nix` 无需重排。`nix flake check --offline -L path:./.` 通过（含 `input-method-defaults`、`selection-metadata`、`shellcheck-scripts`、`roam-unit-tests`）。`nix flake check --offline --all-systems --no-build path:./.` 通过。
- 两个默认 Linux 激活包求值通过（均确认 `HOME/.bashrc.local` 位于 `initExtra`，`x86_64-linux` 另有 `.bashrc` 成品核对）。临时副本单选 `["node"]` 的 `x86_64-linux` 激活包通过求值与无链接构建，确认 `node v24.22.3`、`npm 11.19.1`、`npx 11.19.1` 可执行。
- 临时 HOME 下验证生成的 `.bashrc` 在 `~/.bashrc.local` 缺失、普通可读（可注入变量、`PATH`、覆盖别名）、非交互、目录及未设 `HOME` 五种情况下均符合预期。
- 未改动真实 `local.x86_64-linux.json`，未激活，未做 ARM64 构建；`tests/linux-matrix.sh` 基于 `git archive HEAD`，需在提交后再跑快照矩阵。

## 2026-12-25 第六轮 6.6A 与 6.6B 维护入口与隔离验收

在 Gentoo Linux 2.18、WSL2 x86_64、独立 Nix 2.35.2 上验证 `3c5b331`，无 `/etc/NIXOS`。README 集中新机安装、旧版接管与迁移、依赖更新、切换、故障恢复和仓库验证的入口。只提交文档，验收使用的生产代码、软件包和选配逻辑与基线相同。 [维护入口](../README.md#日常维护) · [仓库验证](../README.md#维护与验证)

- `bash tests/run-all.sh` 默认全量运行用时 86.1 秒。`nix flake check --offline -L` 通过，在沙箱内重跑全量脚本。两边均为 29 个脚本、1,123 项，汇总逐项一致。整理维护文档后再次通过 `nix flake check --offline -L`。
- 在分离的 Git 工作树运行 `bash tests/lifecycle.sh --legacy-generation <本机第 23 代的 store 路径>`，使用 Bubblewrap 0.13.1，耗时 137.7 秒。断网沙箱使用 Git HEAD 副本、临时 HOME、宿主只读挂载和独立 Nix 写入层。存储故障、独立 Home Manager、真实旧版接管、空白用户与已有配置五组通过。
- 隔离测试通过首次引导、登录、切换、备份验证、恢复、清理预览和实际删除、卸载及重装。审计核对了用户后续编辑和独立 profile 项的保留、文件修改范围及测试凭据隔离。真实宿主的当前世代、Nix profile 链接、`flake.lock` 与本机选配摘要保持原样。准备时查询 Nix 根，Nix 自动移除了失效的进程临时根登记。 [隔离生命周期测试](host-safety.md#隔离生命周期测试)
- 两个默认 Linux 激活包和 `nix flake check --offline --all-systems --no-build` 求值通过。x86_64 默认与本机选配均通过离线无链接构建和隔离命令检查。文档示例的命令帮助、仓库内链接及锚点、`git diff --check` 通过。

本次 ARM64 验证到求值层。裸机联网安装 Nix、其他发行版、真实桌面及输入法会话、多用户 daemon、实际提权和 WSL 管理设置、共享文件系统、远程 SSHFS、非正常关机及全模块构建仍需在对应条件下验证。 [实机验证清单](host-safety.md#实机验证清单)

## 2026-12-25 第六轮 6.5B 减少安全诊断中的重复校验

Gentoo Linux 2.18、WSL2 x86_64、独立 Nix，无 `/etc/NIXOS`。仅在一次 `doctor --safety` 内复用已成功的完整校验，前后核对元数据，另核对快照总数和安装记录。接管场景中同一文件的 SHA-256 校验从两次降至一次，有写入锁时仍为两次。未增加落盘缓存，未改变实际清理、恢复、卸载或 `backup --verify` 的校验。诊断不取写入锁，并发写入时仍应在写入结束后复查。

[独立基准](host-safety.md)每份快照含一个 4 KiB 文件。先跑新版再跑 `d9f0824`，每档各 3 次，按 0、10、50、100 份排序，旧版中位耗时为 61、712、3,295、6,720 毫秒，新版为 95、645、2,019、3,999 毫秒。为减少运行顺序和机器负载的影响，另用临时脚本在同一组快照上交替两个版本的先后顺序，串行复测。下表为复测中位数，计时不含准备数据。两版退出码均为 0，候选数一致。

| 快照数 | 每版次数 | `d9f0824`（毫秒） | 新版（毫秒） | 候选数 |
|---:|---:|---:|---:|---:|
| 0 | 16 | 90 | 93 | 0 |
| 10 | 8 | 724 | 481 | 0 |
| 50 | 4 | 3,335 | 2,010 | 40 |
| 100 | 4 | 6,575.5 | 4,131.5 | 90 |

- 增加 5 项回归，覆盖校验次数、写入锁、元数据读取报错、异常恢复记录和扫描期间等长改写且还原修改时间。临时副本中分别换回旧实现、去掉写入锁判断、忽略元数据扫描错误、跳过前后比较，4 组均按预期失败。
- `safety` 和 `lifecycle` 分组 12 个脚本通过。`bash tests/run-all.sh` 和 `nix flake check --offline -L` 均通过 29 个脚本、1,123 项。Bash 3.2.57 通过 51 项安全诊断及四档基准。改动脚本语法、ShellCheck、文档链接与锚点及 `git diff --check` 通过。
- 两个 Linux 默认目标求值、`nix flake check --offline --all-systems --no-build`、x86_64 默认及本机选配离线无链接构建和隔离工具检查通过。与 `d9f0824` 比较，`home-files` 一致，命令集合不变，仅 `roam` 链接变化。仓库外临时 HOME 中对照原版、新源码和两套构建，18 个诊断与清理预览场景的退出码、标准输出和标准错误一致，未检测到 HOME 变化。
- `flake.lock` 与本机选配摘要未变。只在临时状态内测试删除。ARM64 仅求值，未激活，未运行完整生命周期或模块构建矩阵。基准反映本机合成数据的耗时，未设置性能门槛。

## 2026-12-25 第六轮 6.5A 安全诊断基准

Gentoo Linux 2.18、WSL2 x86_64、独立 Nix，无 `/etc/NIXOS`。在 `d9f0824` 源码上用[独立基准](../tests/doctor-safety-bench.sh)分别测量 0、10、50、100 份快照，3 次中位数为 92、1,025、3,454、6,951 毫秒。候选数分别为 0、0、40、90。另在隔离的旧版接管场景跟踪单个文件的 SHA-256 校验，该文件在一次诊断中被校验两次。

仅新增可选基准、测试登记和说明。`bash tests/run-all.sh`、`nix flake check --offline -L` 均通过 29 个脚本、1,118 项。基准通过 Bash 3.2.57 语法检查和 ShellCheck，拒绝零次、前导零、非数字和超过上限的次数。未激活、运行真实清理或进行 ARM64 构建。

## 2026-12-21 第六轮 6.4B 清理计划与安全诊断

Gentoo Linux 2.18、WSL2 x86_64、独立 Nix，无 `/etc/NIXOS`。日志、快照和历史记录的计划函数显式接收时间和保留策略。日志文件名规则只在扫描函数内定义。各分支保存自己的计划，报告和锁后复核按参数读取。`dry`、`list`、`yes` 保留在 `cmd_prune` 的作用域内，快照与历史分支共用，生命周期路径仍由 `life_*` 提供。未改变保留算法、锁、引用校验、重新扫描和逐项复核。

- 在原有脚本中新增 3 组检查，覆盖同名变量、策略连续切换、日志与快照报告、恢复记录内的快照期限及锁后复核的时间基准。临时副本中分别换回旧日志和快照实现、锁后重新取时、把恢复记录的 180 天传给手动快照、锁后改变保留份数，5 组均按预期失败。
- `safety` 和 `lifecycle` 分组 12 个脚本通过。`bash tests/run-all.sh` 与 `nix flake check --offline -L` 均通过 29 个脚本、1,118 项。Bash 3.2.57 下日志、快照、历史和安全诊断共 163 项通过。改动脚本语法、ShellCheck、文档链接与锚点和 `git diff --check` 通过。
- 两个 Linux 目标求值、`nix flake check --offline --all-systems --no-build`、x86_64 默认与本机选配的离线无链接构建及隔离工具检查均通过。与 `4be9e31` 相比，`home-files` 一致，命令集合不变，仅 `roam` 链接变化。在仓库外临时 HOME 中对照原版、新源码及两套构建，18 个场景的退出码、标准输出和标准错误一致，涵盖只读预览、无效参数、时钟失败和快照损坏，未检测到 HOME 变化。
- `flake.lock` 与本机选配摘要未变。实际清理仅在临时状态内测试。ARM64 仅求值，未激活或运行完整生命周期、模块构建矩阵。

## 2026-12-21 第六轮 6.4A 共用的宿主探测

Gentoo Linux 2.18、WSL2 x86_64、独立 Nix，无 `/etc/NIXOS`。将 `info` 和 `gc` 共用的 `os_pretty_name` 移入 `core.sh`，收窄 ShellCheck 豁免，清理过时编号。与 `4be9e31` 比较，加载后 `declare -f` 输出的 170 个函数定义逐字节相同。未改变命令分发、加载顺序和内核探测时机。

- `core` 和 `repository` 分组 13 个脚本通过。首次在后台启动全量检查，Bash 继承忽略 SIGINT 的设置，导致引导中断用例返回 1 而非 130。用独立脚本复现后改在前台运行，未改引导或测试。`bash tests/run-all.sh` 和 `nix flake check --offline -L` 均通过 29 个脚本、1,115 项。ShellCheck 通过。Bash 3.2.57 的核心与操作测试共 93 项通过。
- 两架构默认激活包求值及 `nix flake check --offline --all-systems --no-build` 通过。x86_64 默认和本机选配均通过离线无链接构建和隔离工具检查。与 `4be9e31` 构建产物相比，`home-files` 一致，`home-path/bin` 仅 `roam` 链接变化。仓库外 `--help` 和 `info` 与原版输出一致。ARM64 仅求值，未激活或执行完整生命周期、模块构建矩阵。

## 2026-12-21 第六轮 6.2 与 6.3 复核

Gentoo Linux 2.18、WSL2 x86_64、独立 Nix 2.35.2，无 `/etc/NIXOS`。复核 `b9ce7f9` 和 `ac1cdb2`。与 `6026497` 对照，原 28 个脚本分组和顺序保持一致，原有安全场景保留，生产改动限于 `usage()`。帮助补充非交互 EOF 全量更新、基线恢复、GC 删除后果和清理确认提示。未激活、未运行完整生命周期或模块构建矩阵，`flake.lock` 与本机选配摘要未变。

- 在临时副本复现测试库加载时写文件、输出和改变 umask 仍通过，帮助在 HOME 留下文件也未被发现。修复后拒绝加载期命令，逐次审计帮助入口的 HOME、工作目录和状态目录，区分 stdout 与 stderr。另注入调用 Git、错误输出通道、帮助或文档缺命令，均被拦截。禁止桩针对维护命令，正常帮助仍使用 uname、cat 等基础工具。
- 测试副本只在新建目录内写入，命令桩拒绝覆盖旧文件或链接，检测泄密标记时读取异常也会失败。GC 测试把最终链接目标留在临时目录，独立核对链接和目标文件属主。原来通过 Nix profile 的 Bash 启动会误报 2 项，修复后该 Bash 和系统 Bash 各通过 74 项。
- `bash tests/run-all.sh` 与 `nix flake check --offline -L` 均通过，逐脚本对照为 29 个脚本、1,115 项。Bash 3.2.57 通过全部改动脚本的语法检查，以及公共库自测、帮助与补全、GC 所在的命令测试和 7 个迁移脚本共 435 项。ShellCheck、文档链接与锚点、`git diff --check` 通过。
- 两个 Linux 默认输出求值及 `nix flake check --offline --all-systems --no-build` 通过。x86_64 默认和本机选配均经 `nix build --offline --no-link` 构建并通过隔离的 `tests/profile-tools.sh`。与第二批前的产物对比，`home-files` 相同，`home-path/bin` 含隐藏条目分别为 298 / 450 项，仅 `roam` 链接变化。仓库外两套产物的四个帮助入口与源码输出逐字节一致，列出的 8 个子命令帮助可用。ARM64 仅求值。

## 2026-12-21 第六轮 6.3  roam 一级帮助整理与命令一致性检查

Gentoo Linux 2.18、WSL2 x86_64、独立单用户 Nix 2.35.2，无 `/etc/NIXOS`。未激活配置、未改动真实 HOME、软件包、模块选配、`flake.lock`、工作流或钩子。

- 按“日常使用 / 软件与模块 / 备份与恢复 / 环境维护 / 帮助”重组 [core.sh](../packages/roam/core.sh) 中的 `usage()`，保留全部 17 个一级命令及 `help` / `-h` / `--help`，明确标注 `[仓库外可用]`、只读预览与写入边界、`doctor --offline/--safety/--path`、`module migrate`、`gc --system`、`prune` 单类清理、`restore --replace` 和 `uninstall` 保护提示，仅列举实际支持 `--help` 的 8 个子命令。
- 在 [completion-harness.sh](../tests/completion-harness.sh) 增加 20 项帮助无副作用与四处一致性校验（47 → 67 项）：在仓库外隔离目录以禁止桩验证无参数、`help`、`-h`、`--help` 返回 0 且输出一致、不创建状态目录/日志/锁、不调用外部命令，未知命令返回 1 并输出用法；核对 `packages/roam.sh` 分发、实际帮助输出、实际补全与 `docs/roam.md` 均完整覆盖全部 17 个一级命令。
- 核对 [README.md](../README.md) 与 [roam.md](roam.md) 已有结构满足全部入口说明，所有本地 Markdown 链接及锚点校验通过，无多余改动。
- `bash tests/run-all.sh --timings`（`/usr/bin/bash`）通过 29 个脚本共 1,109 项，脚本累计 88.739 秒、墙钟 88.807 秒；`nix flake check path:./.` 全量通过（含 `shellcheck-scripts` 与沙箱内 29 个脚本 / 1,109 项）。
- 两架构默认激活包求值通过（`x86_64-linux` 指向 `d8a9vj9g…drv`，`aarch64-linux` 指向 `xfamw6p3…drv`）。`nix build --no-link` 实构建 `x86_64-linux` 默认（`80syb9nd…`）与本机选配（`bzq5xl7w…`）：对比 `b9ce7f9` 默认产物（`32k4lqap…`），`home-path/bin` 保持 284 / 423 个同名条目且仅 `roam` 链接更新，`home-files` 内容完全一致。在 `/tmp` 执行两套新构建的 `roam --help`，输出与源码入口逐字节一致。ARM64 仅求值，未激活。

## 2026-12-21 第六轮 6.2  测试公共设施精简

Gentoo Linux 2.18、WSL2 x86_64、独立单用户 Nix 2.35.2，无 `/etc/NIXOS`。本次仅修改 `tests/` 与本记录，未改动生产代码、软件包、模块选配、`flake.lock`、工作流或钩子，未激活或修改真实 HOME。

- 新增仅定义函数的公共库 [fixture-helpers.sh](../tests/fixture-helpers.sh)（`fixture_*` 前缀，source 时无文件、环境、工作目录、Shell 选项、umask、trap 与输出副作用，Bash 3.2 兼容，无 `eval`），在 [scheduler.sh](../tests/scheduler.sh) 的 `other_scripts` 登记。
- 复用公共函数精简 7 个测试脚本：[roam-prune.sh](../tests/roam-prune.sh)、[roam-snapshots.sh](../tests/roam-snapshots.sh)、[roam-history.sh](../tests/roam-history.sh)、[roam-safety.sh](../tests/roam-safety.sh)、[roam-uninstall.sh](../tests/roam-uninstall.sh)、[roam-restore.sh](../tests/roam-restore.sh)、[host-audit.sh](../tests/host-audit.sh)。显式保留各测试的 EUID、mountinfo、store、宿主 PATH、中文/空格路径及只读边界差异。
- 新增轻量自测 [fixture-helpers-test.sh](../tests/fixture-helpers-test.sh)（10 项），登记至 [suite.sh](../tests/suite.sh) 与 [scheduler.sh](../tests/scheduler.sh) 的 `repository` 分组。原有 28 个测试脚本顺序、分组与 1,079 项断言全部保留，现为 29 个脚本共 1,089 项。
- 首次 `nix flake check path:./.` 暴露 `fixture_init_repo` 用 `cp` 保留了 `/nix/store` 的只读权限导致 `roam-restore.sh` 写 `flake.lock` 失败；已改为 `cat >` 生成可写副本（`fixture_copy_roam_lib` 无替换分支同步处理）并补只读源回归断言。同时修复自测中 3 条 ShellCheck info 提示。
- `bash tests/run-all.sh --group safety --group lifecycle --group repository --timings` 通过（18 脚本、74.857 秒）。`nix flake check path:./.` 全量通过（含 `shellcheck-scripts` 与沙箱内全部 29 个脚本 / 1,089 项）。独立运行 `fixture-helpers-test.sh`、`roam-prune.sh`、`roam-safety.sh` 及 `bash -n`、`git diff --check` 均通过。
- 注：本机交互 shell 中 `~/.nix-profile/bin/bash` 为指向 `/nix/store` 的符号链接，直接用其运行 `roam-operations.sh` 时，原有 `BAD_PATH="$BASH"` 用例与解析后的 store 路径不匹配；以 `/usr/bin/bash` 运行通过 72 项，Nix 沙箱内亦全过，本次未改动该既有脚本。

## 2026-12-21 第六轮 6.1  调度复核与兼容性修正

Gentoo Linux 2.18、WSL2 x86_64、独立单用户 Nix 2.35.2，无 `/etc/NIXOS`。复核 `20aa511`，从 `1ac9fc4` 的两个入口独立还原原有 27 个脚本及执行顺序，确认只在末尾增加 `scheduler.sh`。本次只修改测试及文档，未激活、变更生产配置或运行集成矩阵。本机选配和 `flake.lock` 摘要不变。

- 模拟清单命令失败，原入口零执行仍报告通过。修复后清单为空、部分输出后失败或加载失败均返回非零。另复现并修复 `CDPATH=.:..` 对相对路径入口的影响。计时中断时继续运行并保留实际失败结果。排序和分组累计用固定时间差及并列样例核对，另保留实测等待断言。
- 用临时编译的 Bash 3.2.57 复现并修复原有 `roam-inputs.sh` 命令替换解析问题，锁文件测试 39 项全过。从仓库外用该版本运行兼容入口及子脚本，15 组共 577 项通过。调度测试在当前 Bash 与 3.2.57 下各通过 110 项。另验证实际 `--group modules --timings` 和重复分组选取，未将同时运行多个测试的耗时作为性能基线。
- `bash tests/run-all.sh` 和 `nix flake check` 通过，两个环境均为 28 个脚本共 1,079 项。原 969 项保留，调度测试从 98 项增至 110 项。通过改动脚本的双版本语法检查、ShellCheck、文档链接与锚点检查及 `git diff --check`。本次 x86_64 检查未执行 ARM64 测试，未运行真实生命周期激活。

## 2026-12-21 第六轮 6.1  回归测试分组与耗时统计

Gentoo Linux 2.18、WSL2 x86_64、独立单用户 Nix 2.35.2，无 `/etc/NIXOS`。宿主只运行离线测试和检查，未激活、卸载、恢复、清理、挂载或提权。生产代码、软件包、模块选配、`flake.lock`、工作流和钩子均未改动，本机选配不变。

- 修改前 `bash tests/run-all.sh` 通过 969 项，27 个脚本，墙钟 86.6 秒。修改后默认入口通过 1067 项，原有 27 个脚本的汇总行与修改前逐行相同，新增[调度回归](../tests/scheduler.sh) 98 项，墙钟 86.7 秒。`--timings` 同样通过，脚本累计 90.901 秒，总耗时 90.942 秒。最慢五项为历史清理 21.8 秒、恢复 11.5 秒、快照清理 10.7 秒、卸载 9.6 秒和模拟引导 9.5 秒。
- `--list` 在仓库根和仓库外经绝对路径的输出一致。`--group lifecycle --group safety --timings` 运行 12 个脚本，69.7 秒通过。`bash tests/roam-functions.sh` 仍按原顺序执行 15 组共 577 项，各脚本汇总与修改前相同。
- 调度回归把三个入口复制到临时目录，以替身代替真实测试，预期清单独立写死。覆盖默认运行的脚本与顺序、六个分组各自的脚本、多分组合并、重复分组、未知分组与选项、`--help` 和 `--list` 不运行测试也不产生临时文件、单个与多个失败后继续执行、耗时表逐项结果、最慢五项的降序与上限、耗时取自真实运行、兼容入口、`ROAM_TEST_REPO` 透传和清单完整性。另以 17 种故意破坏确认对应断言会失败。开发中发现并修正了 `set -u` 下只声明不赋值的数组、Bash 3.2 无法解析命令替换内 `case` 模式，以及假设 `ROAM_TEST_REPO` 未设置的三处问题。
- 从 GNU 官方镜像和清华镜像下载 `bash-3.2.57`，两者摘要一致，在本机临时目录编译后运行：入口、清单、调度和调度回归在 Bash 3.2 下通过 98 项，兼容入口按原顺序执行全部 15 组。既有 [roam-inputs.sh](../tests/roam-inputs.sh) 在 Bash 3.2 下有 1 项不通过，原因是双引号内命令替换里的 `case` 模式无法解析，属原有测试的问题，本轮未改动。
- `nix flake check` 通过，Nix 沙箱中的 `roam-unit-tests` 以 `ROAM_TEST_REPO` 指向 store 副本重跑同一份 1067 项。ShellCheck 0.11.0 取自锁定的 nixpkgs 输入，覆盖 `tests/*.sh` 在内的全部脚本。Bash 语法、文档本地链接与锚点、命令示例和 `git diff --check` 通过。未运行隔离生命周期测试和模块矩阵，本轮没有改动生产代码；未评估并行执行。

## 2026-12-21 第五轮 5.9A 至 5.9E  引导收尾、归档重试和宿主安全边界

Gentoo Linux 2.18、WSL2 x86_64、独立单用户 Nix 2.35.2，无 `/etc/NIXOS`。宿主仅做只读检查，新构建的两套命令在仓库外均报告 0 项失败和 3 项提醒，分别涉及历史日志或锁权限、旧安装无记录和过期日志。未接管、激活、清理真实数据、操作挂载或提权。仍为 Home Manager 第 23 代，`flake.lock` 与本机选配摘要不变。

- `bash tests/run-all.sh` 通过 969 项。模拟引导 67 项、恢复 53 项、卸载 39 项、只读安全诊断 46 项、历史清理 44 项。验证发布基线后分步中断、已有安装记录、不同内容的索引和编号文件、链接、隐藏项、空目录和不可复用的归档。完成、取消恢复或重装时在归档移动之前注入故障，重试后保留原件、后续编辑和引用。未知残留不自动清除。
- 在独立临时目录中，分别用 `4862237` 和 `76074e0` 的真实采集和发布函数，在移除部分初始副本后模拟失败。用本版诊断、重新引导的基线处理函数和备份校验检查兼容性。基线清单逐字节不变，用户后改的文件未回退，原件仍在，初始暂存清空，清理锁可再次取得。
- 暂存代码的隔离 Git 快照通过 `bash tests/lifecycle.sh --legacy-generation <第 23 代路径>`。断网 Bubblewrap、独立 HOME 和临时 Nix 写入层中通过存储故障、独立 Home Manager、旧版接管、空白用户和已有配置五组场景。安装后的命令复用恢复与重装的同类私有空归档，验证快照引用、旧基线、卸载、重装与再次卸载。
- 两架构默认激活包和全部 checks 求值通过。x86_64 默认及本机八模块实构建与受限 PATH 检查通过。对比 `76074e0`，托管文件内容及链接相同，非隐藏 bin 条目仍为 284 和 423，仅 `roam` 链接指向新产物。ARM64 只求值。真实桌面、管理员和多用户 daemon、共享文件系统、远程挂载及物理断电留作[实机验证](host-safety.md#实机验证清单)，本次未重建全模块组合。
- 首次 flake 测试中，Nix 沙箱的多调用 Coreutils 依赖 `rm` 原名。已修正测试替身并断言四个故障点逐一命中。单独沙箱引导测试、全套重跑、`nix flake check` 和 `nix flake check --offline --all-systems --no-build` 均通过。另通过本地引导预检、20 项真实 Nix 推送快照测试、Bash 语法、ShellCheck、文档链接和差异检查。

第五轮在此收尾。可按[中断后的事务判断](host-safety.md#中断后的事务判断)排查残留。诊断只读，未知数据、未发布的事务和残留锁都不会被自动回收。

## 2026-12-21 第五轮 5.7 第三批  恢复记录、迁移备份清理与安全诊断

Gentoo Linux 2.18、WSL2 x86_64、独立单用户 Nix 2.35.2，无 `/etc/NIXOS`。真实环境仅做只读诊断和预览。源码及仓库外的两套新构建均报告 43 份候选日志，合计 7,032,832 B。快照、恢复记录和迁移备份均无候选，已有的一份迁移备份受最低份数保护。诊断 0 项失败，提醒旧日志或锁权限、旧安装缺少安装记录及过期日志。未清理真实文件、激活、操作挂载或提权。仍为第 23 代，本机选配和 `flake.lock` 摘要不变。

- `bash tests/run-all.sh` 通过 948 项，其中[历史清理](../tests/roam-history.sh) 39 项，文件审计 28 项。覆盖完成与取消分组、两架构、恰好到期、交互期间替换、写入锁、特殊文件、损坏的计划和引用、未知条目、只读汇总及中断后的引用保护。删除最后一条引用后快照仍在，其他记录的引用仍有效。
- 暂存代码的独立 Git 快照通过 `bash tests/lifecycle.sh --legacy-generation <第 23 代路径>`。断网 Bubblewrap、隔离 HOME 和 Nix 写入层内，存储故障、独立 Home Manager、旧版接管、空白和已有配置五组通过。用安装后的命令预览并删除两类过期样本，审计实际变动，复核保留的引用和备份后继续切换、卸载、重装与再次卸载。
- 另在临时检出和 HOME 中，用新构建的 `roam module migrate --keep-selection` 为两个架构各生成 4 份副本，模拟超过 180 天。诊断与清理均识别两份候选，实际各留 3 份，两个架构选配的摘要不变。
- 两架构默认激活包及全部 checks 求值通过。x86_64 默认和本机八模块实构建、受限 PATH 测试通过。对比 `96a6490`，托管文件内容、链接和除 `roam` 外的命令链接保持一致，非隐藏 bin 条目仍为 284 和 423。ARM64 仅求值。未测试真实断电、多用户 daemon、其他发行版、SSHFS 连接、图形会话或全模块组合构建。
- 首次 flake 测试中，沙箱缺少 findmnt 导致诊断额外提醒。已在历史测试中使用固定挂载表隔离 SSHFS 探测，保留提醒数和内容断言。重跑 `bash tests/run-all.sh`、`nix flake check` 和 `nix flake check --offline --all-systems --no-build` 均通过。真实 Nix 推送快照测试 20 项、Bash 语法、ShellCheck、文档链接与差异检查通过。参见[清理范围](roam.md#恢复记录与迁移备份)和[中断处理](host-safety.md#恢复记录与迁移备份删除保护)。

## 2026-12-21 第五轮 5.7B 和 5.7C  快照用途、保留策略和引用保护

Gentoo Linux 2.18、WSL2 x86_64、独立单用户 Nix 2.35.2，无 `/etc/NIXOS`。真实账号只读运行源码和两套构建产物的 `prune --snapshots --list`，当前无快照。未清理真实数据、接管、激活、提权或操作挂载。仍为第 23 代，本机选配及 `flake.lock` 校验和未变。

- `bash tests/run-all.sh` 通过 903 项。快照清理专项 24 项，日志清理 46 项，文件审计 24 项。覆盖三类保留期限与最低份数、旧清单、取消与未完成的恢复、归档基线、缺失或损坏的引用、链接、额外文件、确认后替换目录、失败暂存和重新预览。初测发现已保护的接管快照仍参与期限运算，已改为先跳过保护对象并重新验证。
- 在暂存代码的隔离 Git 快照中运行 `bash tests/lifecycle.sh --legacy-generation <第 23 代路径>`。断网 Bubblewrap、临时 HOME 和 Nix 写入层中通过存储故障、独立 Home Manager、旧版接管、空白与已有配置五组场景。验证已安装命令预览无改动、删除仅影响指定超期快照及其父目录链接数，随后验证备份、恢复来源和安全快照、未完成卸载、完成回执、重装归档与再次卸载。
- 两架构默认激活包与全部 checks 求值通过。x86_64 默认及本机八模块实构建并通过受限 PATH 验证。与 `829585c` 对比，托管文件内容及链接保持一致，非隐藏 bin 条目仍为 284 和 423，仅 `roam` 指向新产物。ARM64 仅求值。未测试真实断电、多用户 daemon、其他发行版、SSHFS 连接、图形会话或全模块组合重建。
- `nix flake check`、`nix flake check --offline --all-systems --no-build`、20 项真实 Nix 推送快照测试、Bash 语法、ShellCheck、文档链接和差异检查通过。详见[保留策略](backup.md#快照保留与清理)和[快照删除保护](host-safety.md#快照删除保护)。

## 2026-12-20 第五轮 5.7A、5.7D 和 5.7E  历史统计、运行日志清理与挂载日志

Gentoo Linux 2.18、WSL2 x86_64、独立单用户 Nix 2.35.2，无 `/etc/NIXOS`。真实账号只做统计和预览。检出源码和仓库外两套新构建的命令均识别到 43 份候选日志，其中切换 20 份、挂载启动 23 份，预计释放 7,032,832 B。未清理真实文件、修改权限、操作挂载、提权或激活。仍使用第 23 代，本机选配和 `flake.lock` 校验和未变。

- `bash tests/run-all.sh` 通过 876 项。清理专项 46 项、挂载 26 项、文件变化审计 22 项、并发 19 项。验证新旧文件名、有效日期和保留边界、中文及空格路径、链接、特殊文件、模拟挂载表、取消和未完成事务。用管道在交互确认前替换同内容同时间的日志，确认计划失效。模拟删除失败、TERM 及部分删除后文件变化，检查锁释放、错误状态和重新执行。已挂载时不产生启动日志，实际启动成功或失败均有日志。
- 在暂存代码的隔离 Git 快照中运行 `bash tests/lifecycle.sh --legacy-generation <第 23 代路径>`。断网 Bubblewrap、临时 HOME 与 Nix 写入层内五组场景通过。已安装的命令统计及预览没有改动，实际清理仅移除过期样例日志。保留 SSHFS 后端文件，备份校验、恢复、卸载和重装通过。
- 两架构默认激活包和全部 checks 求值通过。x86_64 默认及本机八模块构建、受限 PATH 测试通过。对比 `f744f5b`，托管文件内容及链接不变，分别保留 284 和 423 个非隐藏 bin 条目，仅 `roam` 指向新产物。ARM64 仅求值。未测试真实 SSHFS 连接、其他发行版、多用户 daemon、图形会话或全模块组合重建。
- `nix flake check`、`nix flake check --offline --all-systems --no-build`、20 项真实 Nix 推送快照测试、Bash 语法、ShellCheck、文档链接和差异检查通过。保留策略及限制见[日志管理](roam.md#历史数据与日志清理)与[删除保护](host-safety.md#日志删除保护)。

## 2026-12-20 第五轮 5.6 和 5.8  只读安全诊断与宿主修改范围

Gentoo Linux 2.18、WSL2 x86_64、独立单用户 Nix 2.35.2，无 `/etc/NIXOS`。在真实账号分别用检出源码和仓库外的新构建命令运行 `doctor --safety`。当前仍为第 23 代，Home Manager 登记、profile 与 20 个托管链接匹配。0 项失败，2 项提醒。旧安装没有安装记录，另有 183 份历史日志和一个 `mnt.lock` 为 `0644`。从挂载表识别到 SSHFS。未接管、改权限、清锁、激活或操作挂载。本机选配和 `flake.lock` 校验和未变。

- `bash tests/run-all.sh` 通过 820 项。诊断专项 40 项覆盖仓库外执行、禁止调用外部管理命令、特殊文件与链接、备份损坏、记录身份和摘要、事务与锁、加载段、profile 不一致、挂载类型及输出脱敏。文件审计共 19 项，含创建快照前后的只读检查。补全、Bash 语法和 ShellCheck 通过。
- 用暂存代码的隔离 Git 快照运行 `bash tests/lifecycle.sh --legacy-generation <第 23 代路径>`。断网 Bubblewrap、临时 HOME 和 Nix 写入层中通过存储故障、独立 Home Manager、旧版接管、空白环境及已有配置五组场景。验证首次激活后的诊断无写入、模拟凭据不出现在报告、卸载中断后仅用宿主 PATH 可识别续做命令，以及正常卸载后的回执。
- 两架构默认激活包及所有 checks 求值通过。x86_64 默认和本机八模块均构建并通过受限 PATH 检查，含 `doctor --safety`。对比 `66b725f`，托管文件内容一致，非隐藏 bin 条目分别为 284 和 423，仅 `roam` 指向新产物。ARM64 仅求值。未进行真实提权、多用户 daemon 安装、图形会话、远端连接或全模块组合重建。
- `nix flake check`、`nix flake check --offline --all-systems --no-build`、20 项真实 Nix 推送快照测试、文档链接与差异检查通过。对照引导脚本、模块和构建产物核对[宿主修改范围](host-safety.md#宿主修改范围)，列出写入条件及卸载后保留项。

## 2026-12-20 第五轮 5.5D 和 5.5E  并发、中断与卸载前后对照

Gentoo Linux 2.18、WSL2 x86_64、独立单用户 Nix 2.35.2，无 `/etc/NIXOS`。真实账号仍为第 23 代，选配和 `flake.lock` 校验和未变。测试用的 zsh 和 fish 取自锁定的稳定版输入，未添加到日常 profile。没有在真实 HOME 激活、卸载、提权、执行 GC 或连接 SSHFS。

- `bash tests/run-all.sh` 通过 777 项，其中并发 18 项、引导流程 61 项、恢复 51 项、卸载 37 项。用管道暂停写入进程，检验第二个 CLI 无法在切换、依赖更新、清理、挂载启动、选配、备份、恢复和卸载中途写入。向临时进程发送 HUP、INT、TERM 和 KILL，验证本次引导备份恢复、未完成的恢复可以续做、强制终止后保留空锁。模拟日志写入失败，核对返回码。
- `bash tests/lifecycle.sh` 在隔离 Git 快照、断网 Bubblewrap、临时 HOME 和 Nix overlay 中运行。只读目录和两个 1 MiB tmpfs 分别验证备份失败与恢复写满。核对未发布残缺快照，目标原件完整，释放空间后续做成功。独立 Home Manager 场景验证卸载拒绝、单独回滚和原配置保留。
- 验证空白用户配置、无记录安装及本机第 23 代产物的接管。真实移除 profile 项后注入失败，再以 `PATH=/usr/bin:/bin` 从源码续做。以干净环境启动 Bash、zsh 和 fish，对比安装前与卸载后的命令路径、PATH 及原生启动标记。核对原始配置字节、权限、属主、链接数和独立软件，覆盖重装后用户自行替换的普通文件、链接及修改过的加载段。
- 隔离测试与宿主构建并行时曾遇到 Nix 临时构建目录清理失败，发生在移动用户文件之前。分开执行后通过。Bash 语法、ShellCheck、`nix flake check`、两架构默认输出和所有 checks 求值、20 项真实 Nix 推送快照、文档链接与差异检查通过。x86_64 默认与本机八模块均实构建并通过受限 PATH 测试。对比 `f688535` 保留 284、423 个非隐藏 bin 条目，仅 `roam` 指向新产物，托管文件内容一致。ARM64 仅求值。未测试物理断电、真正关闭 WSL、真实多用户 daemon、图形会话或全模块组合重建。

## 2026-12-20 第五轮 5.5A 至 5.5C  宿主文件审计、写入边界与凭据保护

Gentoo Linux 2.18、WSL2 x86_64、独立单用户 Nix 2.35.2，无 `/etc/NIXOS`。真实环境仅运行只读预检和状态检查，未激活、提权、改写 token 或操作真实挂载。第 23 代、本机选配及 `flake.lock` 保持不变。

- `bash tests/run-all.sh` 通过 751 项。新增 17 项文件变化审计、53 项权限和路径检查、19 项模拟凭据检查，引导流程从 53 项增至 58 项。覆盖三种 umask、同秒日志、中文及空格状态目录、硬链接、父目录链接、悬空链接、FIFO、只读路径、异常系统配置及写入失败。验证模拟 token 轮换失败保留原件，标记未出现在测试输出、日志、备份和临时 Git 索引中。
- 在隔离 Git 快照运行 `bash tests/lifecycle.sh`，断网 Bubblewrap 中审计预检、引导、离线诊断、切换、卸载预览、取消和执行。核对 Nix channel 链接与 Home Manager 新闻记录，验证无关文件及模拟凭据保持原状。检查真实 Unix socket 被拒绝写入。检查 flake 源副本、激活产物、生成的 Nix 配置和状态目录，未检出模拟凭据。重装、再次卸载通过。
- 另在隔离 HOME 中两次激活本机八模块产物。已有 `0700` 挂载目录和文件保持原样，新建目录为 `0755`，硬链接形式的 zsh 配置保持不变，fish 仅有一个加载段。未连接远端。
- Bash 语法、ShellCheck、Nix 格式和解析、`nix flake check`、两架构默认输出及全部 checks 求值、20 项真实 Nix 推送快照测试、文档链接及差异检查通过。x86_64 默认与本机八模块均构建并通过受限 PATH 检查。与 `79f6d72` 对比，保留 284、423 个非隐藏 bin 条目，仅 `roam` 指向新产物，托管文件内容一致。ARM64 仅求值。未实测系统级提权、多用户 daemon、其他发行版、真实图形会话和全开模块组合。

## 2026-12-20 第五轮 5.4C 与 5.5 回归  安全卸载与重装

Gentoo Linux 2.18、WSL2 x86_64、独立单用户 Nix 2.35.2，无 `/etc/NIXOS`。真实环境仅核对状态和预览。第 23 代没有安装记录，源码卸载预览按预期停止。未接管、切换、卸载、提权或操作真实挂载，选配与 `flake.lock` 校验和未变。

- `bash tests/run-all.sh` 通过 657 项，含 34 项卸载和 29 项宿主安全检查。模拟挂载占用、先前独立世代、登记和激活不一致、不同 profile 指向同一产物、父目录链接、记录或快照损坏。注入快照发布失败、移除 profile 项前后和解除链接后的中断，验证写入互斥、续做时保留新增改动、重复卸载及历史登记保留。
- 在隔离 Git 快照中运行 `bash tests/lifecycle.sh`。断网 Bubblewrap 仅映射所需宿主目录，使用临时 HOME 与 Nix overlay。真实引导、重复引导、备份、恢复、切换、预览、取消、卸载、重装和第二次卸载通过。两次仅移除 `home-manager-path`，Nix、Home Manager CLI 和另装的测试包均保留。核对 Bash 登录、Nix 配置原文、zsh 后续追加、fish 加载段、模拟私钥、选配、首轮基线归档和重装后新基线。
- 在另一隔离 HOME 激活本机第 23 代的 store 产物。用新版源码接管、预览和卸载，验证旧版 zsh、fish 加载段精确移除，历史候选保持原位，未将候选写回原路径。Nix 与独立软件仍可用。另在真实 profile 移除成功后注入非零退出，确认 `roam` 已离开 profile，再以 `PATH=/usr/bin:/bin` 用宿主 Bash 运行源码预览和续做，成功完成卸载。
- Bash 语法、ShellCheck、`nix flake check`、双架构默认输出和全部 checks 求值、真实 Nix 推送快照 20 项、文档链接和差异检查通过。x86_64 默认与本机八模块均构建并通过受限 PATH 测试。对比 `accbdfb`，保留 284、423 个非隐藏 bin 条目，只有 `roam` 指向新产物，托管文件内容一致。ARM64 仅求值，未验证多用户 daemon、真实桌面会话、实际 SSHFS 卸载或全模块组合构建。

## 2026-12-20 第五轮 5.4B 与 5.5 回归  恢复、冲突与中断续做

Gentoo Linux 2.18、WSL2 x86_64、独立单用户 Nix 2.35.2，无 `/etc/NIXOS`。真实家目录只查询备份列表和世代，未恢复文件、接管或切换，仍为第 23 代。真实选配及 `flake.lock` 校验和保持不变。

- `bash tests/run-all.sh` 通过 622 项，含 49 项恢复和 29 项宿主安全检查。覆盖不同账号、错误架构、清单及内容损坏、越界路径、敏感字段、硬链接、符号链接、托管路径、未知模块和迁移标记。模拟安全快照失败、更名前失败、已更名但尚未记进度、续做前用户更改文件、切换世代及安全快照损坏，核对写入互斥、取消、重复恢复和退出码。
- 在临时用户目录用 `4862237` 构建的旧版命令创建版本 1 快照，再用本轮构建的命令恢复模拟 SSH 配置和本机选配副本。核对文件权限与选配原始内容，并验证来源及安全快照。
- 在隔离 Git 快照运行 `bash tests/lifecycle.sh`。断网 Bubblewrap 隔离 HOME 和 Nix 写入层。真实引导后，恢复拒绝替换 Home Manager 管理的 `.bashrc`。成功补齐缺失的 `.bash_login`，点名替换本地选配。重复执行未多建快照，随后 `roam switch` 和全部备份校验通过。
- 通过 Bash 语法、ShellCheck、`nix flake check`、双架构默认输出与全部 checks 求值、20 项真实 Nix 推送快照测试、文档链接及差异检查。x86_64 默认与本机八模块均实构建并通过受限 PATH 测试。与 `4862237` 相比保留 284、423 个命令，只有 `roam` 指向新产物，托管文件内容一致。ARM64 仅求值，未重建全开桌面组合。未实现卸载。

## 2026-12-20 第五轮 5.4A 与 5.5 基础测试  安装记录和配置备份

Gentoo Linux 2.18、WSL2 x86_64、独立单用户 Nix 2.35.2，无 `/etc/NIXOS`。宿主仅预检和预览接管，发现 3 份同目录历史候选和 1 份迁移备份，未创建真实备份或安装记录。仍使用第 23 代，`flake.lock` 和本机选配校验和未变。

- `bash tests/run-all.sh` 共 557 项通过，含 27 项备份、14 项宿主安全及 53 个引导流程场景。覆盖拒绝符号链接父目录、异常权限、未知架构、路径越界、损坏清单、损坏暂存和写入锁冲突。另通过 20 项真实 Nix 推送快照测试、Bash 语法、ShellCheck、Nix 格式与解析、`nix flake check`、两架构默认激活包与全部 checks 求值、文档链接和差异检查。
- x86_64 默认和本机八模块构建均通过受限 PATH 测试。与 `84ebbaa` 相比，命令数分别保持 284、423，只有 `roam` 的文件指向改变，两组 `home-files` 内容一致。zsh 和 fish 的变动位于激活脚本中。
- 在隔离 Git 快照运行 `bash tests/lifecycle.sh`。断网 Bubblewrap 使用只读宿主、临时 HOME 和 Nix 写入层，复用缓存的单用户 Nix。两入口真实引导和切换成功。基线保留了修改前的用户 `nix.conf`，重复引导保持首次清单，两个 shell 各添加一段加载代码。基线和手动快照均能在仓库外校验，未复制模拟私钥。
- 另在隔离 HOME 激活本机旧版第 23 代的构建产物，搭配模拟历史文件和本机选配副本。接管预览无写入，重复接管只生成一个 `adopted` 快照，保留原件，无虚构基线。ARM64 仅求值。未在真实宿主执行接管、切换、提权或系统修改，未重新构建全开桌面组合。本轮未实现恢复或卸载。

## 2026-12-20 第五轮 5.1 至 5.3  系统清理、宿主工具和建号权限

Gentoo Linux 2.18、WSL2 x86_64、独立单用户 Nix 2.35.2，无 `/etc/NIXOS`。实际宿主保留第 23 代。本机选配和 `flake.lock` 校验和不变。与 `dc8d098` 的相同选配构建对照，默认环境 284 个命令，本机八模块 423 个命令，名称均未增减，只有 `roam` 的文件指向变化。两组 `home-files` 逐项内容一致。

- `bash tests/run-all.sh` 共 515 项通过，含 53 个引导流程场景。另通过 20 项真实 Nix 推送快照测试、Bash 语法、ShellCheck、`nix flake check`、两架构默认输出和全套 checks 求值、文档链接及差异检查。x86_64 默认和本机激活包均构建成功，两个产物均通过受限 PATH 下的 `tests/profile-tools.sh`。
- 本机执行只读引导预检与 GC 预览。普通 GC 预览保留 14 天，单用户 `--system` 在清理前被拒绝。权限校验实际接受宿主 Bash 和 sudo 的路径，拒绝用户 profile 下的清理程序。多用户清理顺序、同名 sudo、可写父目录、用户所有的程序和符号链接通过替身验证。
- 在断网 Bubblewrap 环境隔离 HOME 和 Nix 写入，其余宿主目录只读。复用缓存的单用户 Nix，完成两入口引导、首次激活、重复安装、`roam switch` 及离线诊断。仓库外 `roam doctor --path` 区分了 Nix 的 gcc、ssh 和宿主的 sudo、mount。`roam native` 与单条命令都使用宿主路径，GCC 为 Gentoo 15.3.0。另以替身检查启动文件、项目变量、参数与退出码。
- 全新安装器、提权、建号、管理组、WSL 默认用户和 daemon 配置使用临时目录和替身测试。未在宿主提权、修改账号或系统配置、清理世代或激活新版。ARM64 仅求值，未重建全开桌面组合。

## 2026-12-20 第四轮 4.1 至 4.4  减少命令行环境的发行版依赖

Gentoo Linux 2.18、WSL2 x86_64、独立 Nix 2.35.2，无 `/etc/NIXOS`。与 `dceea9c` 的同一份依赖锁、相同选配对照。宿主运行只读预检，保留第 23 代，`flake.lock` 和本机选配文件校验和未变。

| x86_64 实构建 | 原命令数 | 新命令数 | 运行闭包增量 |
|---|---:|---:|---:|
| Git 默认 | 105 | 284 | 33.9 MiB |
| 本机八个模块 | 244 | 423 | 4.6 MiB |

对比激活包 `home-path/bin` 的名称和文件指向，原有命令全部保留，原命令中只有 `roam` 指向新产物。体积取自 `nix path-info -S` 的 NAR 字节。两个激活包均通过 [profile-tools.sh](../tests/profile-tools.sh)。受限 PATH 下另用 GCC、CMake、Ninja 编译运行 C++，测试 tar.xz 和 ZIP，检查 uv、ROOT、Lean、Rust、Go 和 Typst 版本。

- `bash tests/run-all.sh` 共 471 项通过，含 36 个引导流程场景。真实 Nix 推送快照测试另通过 20 项。通过 Bash 语法、ShellCheck、Nix 格式及解析、`nix flake check`、两架构默认激活包及全部 checks 求值、本地文档链接和差异检查。
- 在断网 Bubblewrap 环境隔离 HOME 和 Nix 写入。用已缓存的单用户 Nix，验证两个本地入口的首次与重复引导、备份、干净 Bash 登录和交互 PATH。另将 `homeDirectory` 改为 `/home/shared/roam-user`，引导前的 PATH 仅放基本命令，未提供 Git、jq、Python 或 mv。验证 zsh 和 fish 原配置保留且加载段只追加一次。含 `..` 的家目录在脚本与 flake 中均被拒绝。
- 在隔离环境激活本机旧世代，再直接切换到未标记选配，验证迁移保护生效、旧工具仍在使用、`roam status` 能发现登记与激活记录不同。对副本执行两次 `module migrate --keep-selection`，核对原文件备份、模块顺序和幂等性。用 `roam switch` 成功切换，`doctor --offline` 报告一致，并提示沙箱缺少 FUSE 设备、卸载程序和主机记录。仅查询已有 SSHFS 挂载表和未挂载路径，未连接远端。
- 隔离 Git 快照运行 `bash tests/linux-matrix.sh`，验证负例、20 个单模块和全开组合。补充世代诊断后再次求值全开激活包。全开构建的预演显示需额外下载 8.5 GiB 并构建 QGIS，未执行全开实构建、TeX 出图或桌面会话测试。ARM64 仅求值。全新 Nix 下载、远程入口、提权和 daemon 权限分支使用替身测试。

## 2026-12-19 第三轮  通用开发环境与场景迁移

Gentoo Linux 2.18、WSL2 x86_64、独立 Nix 2.35.2，无 `/etc/NIXOS`。对照 `c6883b8` 与本机运行的第 23 代，未更新依赖锁。用 `nix path-info -S` 统计运行闭包的 NAR 体积。

| x86_64 配置 | 结果 |
|---|---|
| 新的默认环境 | 构建成功，约 5.37 GiB，原默认约 14.08 GiB。用 GCC、CMake 和 Ninja 编译运行 C++ 示例并检查 uv |
| 旧版无选配机器迁移 | 在副本中构建，保留原 271 个命令 |
| 原有 `mnt + android` | 副本验证后备份并迁移本机选配，实际构建结果与副本相同，约 20.59 GiB，保留原 324 个命令 |
| 20 个模块全开 | 构建成功，约 52.2 GiB，原全开命令全部保留。验证 Vim 和 Nixvim、四种终端配置，用 pdfLaTeX 和 XeLaTeX 分别生成 PDF |

两种迁移产物的托管文件内容与原版本一致，直接引用的包路径仅 `roam` 更新。实测迁移产物中的 ROOT 版本查询、Lean、Rust、Go、Typst 和 adb，以及新版 `roam module list` 和 `roam size --top`。真实选配在测试之外执行一次带备份的迁移，核对备份、重复执行的幂等性和迁移后的校验和。主机没有切换世代。

Bubblewrap 隔离网络、家目录和 Nix 写入。激活旧版后直接切换至新默认配置被写入前的检查拒绝，原工具仍可用。随后成功激活兼容选配，再切换至新默认环境。常规 Flake 检查另覆盖新机、无关世代、旧版与已迁移世代。

19 个 Nix 文件通过格式与解析检查。`bash tests/run-all.sh` 共 439 项通过，真实 Nix 推送快照测试 20 项通过。通过 `nix flake check`、双架构检查求值、脚本语法、本地 Markdown 链接及差异检查。`bash tests/linux-matrix.sh --build` 在隔离 Git 快照完成负例、20 个单模块及全开验证。ARM64 仅求值。未进行真实桌面登录、远端挂载、USB 设备或远端 CI 测试。

## 2026-12-19 第二轮 2.4  拆分安装脚本与整体验证

宿主为 Gentoo Linux 2.18、WSL2 x86_64、独立 Nix 2.35.2，无 `/etc/NIXOS`。辅助脚本仅定义函数，两个远程入口在取得检出后才加载它们。主机只运行只读预检和验证，真实激活限定在隔离家目录。

- `bash tests/run-all.sh` 共 377 项通过，含 20 项引导辅助函数测试和 22 个流程场景。真实 Nix 推送快照测试 20 项通过。通过 Bash 语法、ShellCheck、`nix flake check`、双架构 checks 求值、本地 Markdown 链接与差异检查。
- 在 `1b99aa0` 的隔离 HEAD 快照运行 `bash tests/linux-matrix.sh --build`，错误选配、10 模块逐个求值、x86_64 全开构建、编辑器与四款终端配置检查均通过。此后只改引导、测试和文档。与 `f8eb229` 对照，默认、本机和全开产物的托管文件内容分别相同，命令名称各为 271、324、597 个，均未增减。锁文件、注册表和真实选配校验和未变。
- Bubblewrap 断网环境隔离家目录和 Nix 写入，已有单用户 Nix 与缓存。真实 Home Manager 激活遇到预置备份冲突时保留冲突文件并恢复原 `.bashrc`。排除冲突后通过两入口重复引导，干净 Bash 登录可用，`roam status` 报告一致。未使用的 zsh 和 fish 均未创建 rc 文件，已有文件保留原内容且只追加一次加载段。
- 在临时伪终端用随机测试值验证 token 文件权限是 0600，主配置只写入可选 include，输出不含测试值。远程下载、提权和多用户设置用替身测试。未在裸机上联网安装 Nix、实际建号、修改 WSL 系统设置或测试图形登录与远端挂载。ARM64 仅求值。

## 2026-12-19 第二轮 2.3  整理 roam 和命令测试

Gentoo Linux 2.18、WSL2 x86_64、独立 Nix 2.35.2，无 `/etc/NIXOS`。六组命令测试保留全部 211 项并补充 10 项诊断断言，脚本测试共 371 项通过。`nix flake check --offline`、文档链接和差异检查通过。重新打包所需的构建依赖由在线缓存提供。

对照 `f8eb229` 的 x86_64 默认、本机、全开和 ARM64 默认快照，直接软件包列表只有 `roam` 的 store 路径变化，激活包随之变化。托管文件名、环境、别名、用户、Nix 设置和选配一致。x86_64 默认和本机构建后核对了可执行文件名、托管文件内容、打包命令的帮助和 `info`。全开与 ARM64 在本阶段仅求值，未激活，未连接远端。

## 2026-12-19 第二轮 2.2  分离账号和会话配置

Gentoo Linux 2.18、WSL2 x86_64、独立 Nix 2.35.2，无 `/etc/NIXOS`。在隔离副本中对比 `f8eb229` 与暂存快照的 x86_64 默认、本机 `mnt + android`、10 模块全开及 ARM64 默认配置。四组的 drvPath、输出路径、软件包顺序、托管文件名、会话变量、PATH、Bash 别名与初始化、用户、Nix 设置和选配均相同。构建了 x86_64 默认和本机配置，其余仅求值，未激活。六个 Nix 文件的格式及解析、361 项脚本测试、`nix flake check`、文档链接与差异检查通过。

## 2026-12-19 第二轮 2.1  分离 Flake 检查

Gentoo Linux 2.18、WSL2 x86_64、独立 Nix 2.35.2，无 `/etc/NIXOS`。将四项检查移至 `lib/checks.nix`，同步审计 pre-push 跳过路径的唯一测试引用。Nix 格式与解析、361 项脚本测试、`nix flake check`、本地文档链接与差异检查通过。对比 `f8eb229`，x86_64 默认、本机选配和 ARM64 默认的激活包 drvPath 均未变。两个 x86_64 组合已构建，ARM64 仅求值，未激活。

## 2026-12-19 首次安装、重试与文档整理

宿主为 Gentoo Linux 2.18、WSL2 x86_64、独立 Nix 2.35.2，无 `/etc/NIXOS`。本机只运行只读预检和验证命令，实际激活在隔离环境中完成。软件包、模块、锁文件和本机选配均未修改。

- `bash tests/run-all.sh` 汇总 361 项通过，包含 20 个引导场景。`nix flake check` 通过 x86_64 的四项检查。核对 Markdown 本地链接及锚点、脚本入口和 `git diff --check`。
- x86_64 默认与本机 `mnt + android` 均构建成功，产物仍为 `70jpzmcj…` 和 `f342f420…`。ARM64 默认激活包仅求值到 `cxpdyd0a…drv`。
- 用 Bubblewrap 隔离网络、家目录和可写的 Nix 层，复用已有单用户 Nix 和本地缓存。真实安装锁定的 Home Manager 命令并激活默认配置。干净登录 Bash 能找到 `nix`、`home-manager`、`roam`，`roam module list` 显示 10 个选配均关闭。
- 在另一份临时家目录预置 `nix.conf.backup` 制造激活冲突，确认脚本恢复原 `.bashrc` 并保留旧备份。另存冲突文件后重试和再次引导都通过登录自检。

安装器下载、提权和多用户缓存写入用测试替身覆盖。未在空白发行版上联网安装 Nix，未实际建号、修改系统服务、测试真实图形会话或在 ARM 硬件上激活。

## 2026-12-19 Linux 主线交付复核

宿主为 Gentoo Linux 2.18、WSL2 x86_64、独立 Nix 2.35.2，`/etc/NIXOS` 不存在。复核了本地归档 `archive/multi-platform` 的提交和本机选配，均未变化。

隔离 Git 快照上的 `bash tests/linux-matrix.sh --build` 通过，包括错误选配、10 个模块逐个求值、全开构建、编辑器命令和四款终端的配置检查。随后修正 Ghostty 校验时重新打开标准错误导致重定向日志被截断的问题。在桌面和全开产物上单独复测终端检查，确认保留此前的日志，临时无效的 Ghostty 配置仍能报告错误并返回非零。

全部 Nix 文件解析成功，19 个改动的 Nix 文件通过格式检查。脚本测试 339 项、真实 Nix 推送快照测试 20 项和 `nix flake check` 全部通过。再次离线构建默认与本机 `mnt + android` 的 x86_64 产物，路径与下方记录一致。桌面和全开产物均通过无图形会话的终端配置检查。ARM64 默认输出仅求值。未激活配置，未测试真实桌面登录或 SSHFS 远端连接，未推送。

## 2026-12-18 主线精简为 Linux Nix + Home Manager

宿主为 Gentoo Linux 2.18、WSL2 x86_64、独立 Nix 2.35.2，`/etc/NIXOS` 不存在。原多系统版本完整保存在本地 `archive/multi-platform`（`d4e6df9`）。以下验证均未激活配置，未推送远端。

- `master` 保留两个 Linux Home Manager 输出和 `home.stateVersion = "26.11"`。移除了系统与 Darwin 配置、关联引导和命令分支。移除 Hermes 与 NixOS-WSL 输入后，锁中保留的 7 个节点与归档版的 locked 字段逐项相同。逐项去掉三条原有不安全包例外均未改变当时全开组合的 drvPath，全部移除后重新验证。
- 在解决下述 Vim 冲突前，分别求值归档版与精简版的 x86_64 默认、本机 `mnt + android` 和原有 9 模块全开组合。对比包路径集合、托管文件名、会话变量、PATH、Bash 别名和初始化内容、用户及 Nix 设置。保留全部原有应用，去掉 `mnt` 重复声明的 SSHFS。`roam` 已重建，SDK 包装脚本的注释变化使包装路径和相应会话变量路径变化，实际 SDK 和 `sdkmanager` 仍指向同一位置。
- x86_64 默认与本机配置使用 `nix build --no-link` 构建成功（`70jpzmcj…` 和 `f342f420…`）。对比原默认产物 `276cscfy…` 和原本机产物 `w8l6j78s…`，`home-path/bin` 分别为 271 和 324 个同名条目。`home-files` 的内容差异限于 Fastfetch 删除 macOS 条件以及本机 `.profile` 的会话脚本路径。新旧产物均实测 Neovim 0.12.7，本机 adb 为 37.0.0p1。
- 通过格式与解析检查、`bash tests/run-all.sh` 339 项、`bash tests/prepush-snapshots.sh --real-nix` 20 项、`nix flake check` 四项 x86_64 检查。`nix flake check --all-systems --no-build` 和构建产物中的 `roam check x86_64-linux aarch64-linux` 通过。ARM64 只求值。核对本地文档链接、工作流 YAML 与 shell 语法、`git diff --check`。
- 在隔离 Git 快照运行 `bash tests/linux-matrix.sh`。10 个模块在 x86_64 逐个求值和全开求值成功，空配置与全开配置的输入法、终端、Android 和挂载开关符合预期。错误 host、未知模块、错误 modules 类型均被拒绝。真实 `local.x86_64-linux.json` 与重构前逐字节相同。
- 在隔离副本中构建 x86_64 的 `input-method + terminals`。WezTerm 旧配置在无图形会话的 WSL2 中会因读取配置时枚举 GPU 而崩溃。删除这一行并保留 WebGPU 偏好后重新构建（`vd6p9gq8…`）。`bash tests/terminal-configs.sh <产物路径>` 通过，Alacritty、Ghostty、Kitty 与 WezTerm 均能读取配置，WezTerm 的 Leader 仍为 Alt+Ctrl+Space。默认 CLI 和本机选配都没有启用该模块。
- 全开实际构建暴露出 `dev` 的 Vim 与 Nixvim 同时提供 `bin/vim`。将经典 Vim 的入口改为 `vim-classic`，其余工具链接回原始包，避免 `vimdiff` 等相对链接失效。重新构建 x86_64 的 `dev` 单开（`irvnqzsl…`）与全部 10 模块（`68kh4278…`）均成功。两份产物实测 `vi`、`vim`、`nvim` 为 Neovim 0.12.7，`vim-classic` 和 `vimdiff` 为 Vim 9.2。全开产物也通过四款终端配置检查。缓存下载曾遇到超时、限流和连接中断，通过命令行临时调整镜像顺序、超时和并发完成，未修改持久设置。

未执行真实安装、激活、登录、SSHFS 远端连接或桌面交互测试。没有在 ARM 硬件上构建，未触发远端 CI。
