# Linux 主线验证记录

按日期倒序记录宿主、命令和实际验证范围。求值、构建、激活和真实会话分开记录。历史结果只对应当时的检出。

多系统时期的完整记录可在有提交历史的检出中用 `git show b393582:docs/VALIDATION.md` 查阅。旧版实现见 `d4e6df9`。主线从下方 2026-12-18 的迁移开始。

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
