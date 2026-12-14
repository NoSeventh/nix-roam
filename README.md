# nix-roam

一套跟着我在不同机器间漫游的 Nix 环境。

`nix-roam` 用同一个 flake 同时维护便携的命令行开发环境和完整的 NixOS 桌面配置。普通 Linux / WSL 使用 standalone Home Manager；NixOS 桌面与 NixOS-WSL 使用系统配置，并共享同一套 CLI 工具与用户配置。

## 支持模式

| 模式 | Flake 输出 | 状态 | 用途 |
|---|---|---|---|
| Linux / WSL（x86_64） | `homeConfigurations.x86_64-linux` | 构建通过；作者的 WSL2 standalone 实机日常在用 | 纯用户级 CLI 环境，不要求宿主机是 NixOS |
| Linux / WSL（aarch64） | `homeConfigurations.aarch64-linux` | 求值通过，未实机构建 | ARM SBC / Asahi 等的纯用户级 CLI 环境 |
| NixOS-WSL | `nixosConfigurations.wsl` | 构建与运行时冒烟通过，本次改动未激活 | 共享基础 CLI，另加 NixOS 专用开发运行时 |
| NixOS | `nixosConfigurations.nixos` | 保留 | x86_64-linux 完整系统、桌面与服务配置 |
| macOS | `homeConfigurations.aarch64-darwin` | 结构就绪、未实测 | aarch64-darwin 纯 CLI 环境 |

> 这是带有用户名、Home 路径、Git 身份和个人 SSH 主机等信息的个人配置。本地用户名在仓库根 `meta.json` 单点定义（`"username": "xuqihao"`），换登录名只改这一行——NixOS 用户创建、`roam switch` 的用户校验与 bootstrap 目标用户守卫都随之联动；standalone 输出按系统命名（`.#x86_64-linux` / `.#aarch64-linux` / `.#aarch64-darwin`），不随用户名变化；`bootstrap/linux.sh`/`darwin.sh` 在目标用户与当前登录用户不符时会先询问是否创建该用户并切换过去继续（交互终端且可 sudo 时；已存在的用户不会被改动），非交互或无 sudo 则直接拒绝；脚本解析不到 username 时也会明确报错而非回落默认值。远程 IHEP/JUNO 账号与 git 身份在 `home/common.nix`，需单独调整。直接复用前，请先搜索 `xuqihao` 并按自己的环境核对。

表中验证状态来自历史记录，不代表当前提交的全部输出已重新构建；具体验证环境（发行版 / 主机）以各条验证记录为准，状态表不钉住易变的发行版名。macOS 仅支持 Apple Silicon（aarch64-darwin），standalone Linux 提供 x86_64 与 aarch64 两个显式输出（NixOS 输出仍为 x86_64-linux）。

详细的历史验证环境与限制见 [`docs/VALIDATION.md`](docs/VALIDATION.md)。

## 主要内容

- Home Manager 管理的 Bash、Git、SSH、Starship、Helix、NixVim、Fastfetch 与 btop 配置
- 跨平台共享的现代 CLI、Git 工具、C/C++、Rust、Go、uv、Typst 与 AI 辅助工具；Node/npm 和 Python 科学计算环境仅在 NixOS 安装
- Linux / WSL 上不依赖 root profile 的便携用户环境
- NixOS 上的 Niri 桌面、GUI 应用、服务与虚拟化配置
- Linux 桌面默认 Fcitx5 + Rime 小鹤双拼；standalone 通过 `roam module enable input-method` 选装后 `roam switch`，注销重登生效（[使用与边界](docs/modules.md#桌面-linux-输入法)）
- 面向中国大陆网络的 Nix binary cache 和 npm 镜像配置
- nixpkgs 使用 `nixos-unstable` 和 `nixos-26.11` 两个分支，Nixvim 独立跟踪 `nixos-26.11`

系统和 Home Manager 的共享 `stateVersion` 为 `26.11`。从旧配置切换前，请先备份有状态服务的数据，核对 [26.11 发行说明](https://nixos.org/manual/nixos/stable/release-notes#sec-release-26.11) 中的默认值变化。更新锁文件不会迁移已有数据。

## 快速开始

### 一键安装（无需克隆）

所有场景共用一条命令 —— `bootstrap/bootstrap.sh` 是统一入口，自动检测环境（macOS / NixOS / NixOS-WSL / 普通 Linux / WSL、x86_64 / aarch64、有无 systemd 与 sudo、登录 shell）并派发到对应引导链路，参数原样透传（三条链路的分支细节见 [`docs/bootstrap.md`](docs/bootstrap.md)）：

```bash
bash <(curl -fsSL https://gitee.com/qihaoxu/nix-roam/raw/master/bootstrap/bootstrap.sh)
```

普通 Linux / WSL 上会自动把仓库取到 `~/nix-roam`（`CLONE_DIR` 环境变量可覆盖；无 git 时退到 Gitee 压缩包）再执行；NixOS 链路需要 root，非 root 运行入口会自动 `sudo` 拾起；standalone Linux 的 flake target 按架构自动选择（x86_64 → `x86_64-linux`，aarch64 → `aarch64-linux`）。有 systemd + sudo 时走多用户 Determinate 安装（镜像信任写 `/etc/nix`）；无 systemd 或无 sudo 时走单用户安装（官方安装器 `--no-daemon`，镜像写用户级 nix.conf；`/nix` 前缀仍需一次性 root 创建——有 sudo 用 sudo，没有则交互输 root 密码走 `su`（用户合法但机器没装 sudo 的最小化发行版/WSL 无需再找管理员），两者都不可用才给出手动命令）。WSL1 不受支持，会明确报错。

`bash <(...)` 的写法保留终端交互（可直接粘贴 GitHub token，sudo/su 的密码提示同理——单用户安装经 `su` 建 `/nix` 依赖这一点）；换成 `curl ... | bash` 也能运行，但会跳过 token 提示。刚导入、默认以 root 进入且连 curl 都没有的 NixOS-WSL：

```bash
nix-env -f '<nixpkgs>' -iA curl && curl -fsSL https://gitee.com/qihaoxu/nix-roam/raw/master/bootstrap/bootstrap.sh -o /tmp/bootstrap.sh && bash /tmp/bootstrap.sh
```

（下载后再运行而不是 `sudo bash <(curl ...)`，是因为 sudo 会关闭继承的文件描述符。）

### 已安装 Nix 和 Home Manager

无需克隆即可激活 Linux / WSL 配置：

```bash
home-manager switch --flake "git+https://gitee.com/qihaoxu/nix-roam.git#x86_64-linux"
```

从本地仓库激活：

```bash
git clone https://gitee.com/qihaoxu/nix-roam.git nix-roam
cd nix-roam
home-manager switch --flake path:./.#x86_64-linux
```

### 全新的 Linux / WSL

一键命令会自动把仓库取到 `~/nix-roam`（`CLONE_DIR` 环境变量可覆盖；无 git 时退到 Gitee 压缩包）再执行；等价的手动流程：

```bash
git clone https://gitee.com/qihaoxu/nix-roam.git ~/nix-roam
bash ~/nix-roam/bootstrap/bootstrap.sh
```

脚本会依次安装 Nix（systemd + sudo → 多用户 Determinate；否则单用户 `--no-daemon`，见一键安装小节）、配置国内缓存（多用户写 `/etc/nix` daemon 信任，单用户写用户级 nix.conf）、可选配置 GitHub token、开启 flakes、备份可能冲突的用户文件、安装 Home Manager，并激活按架构选择的 target（x86_64 → `x86_64-linux`，aarch64 → `aarch64-linux`）。当前登录用户与 `meta.json` 的 username 不一致时，脚本会在动手前询问是否创建该用户（useradd + 交互设密码 + 复制仓库到其家目录，然后以它重跑全程）；root 直跑同样支持且无需 sudo（无 sudo 的机器上会预建 `/nix`、自动走单用户安装）；WSL 下还会询问是否把新用户设为默认登录用户（安全合并写入 `/etc/wsl.conf`，保留 `[boot]` 等既有段落并自动备份原文件）；拒绝或非交互则中止并提示改 `meta.json`。token 保存在仓库外的 `~/.config/nix/github-access-tokens.conf`（0600），用来缓解 Nix 获取 GitHub 输入时的 API 限流，与 Git 推送认证及 `gh auth login` 分开。

脚本会跳过部分已完成步骤；Home Manager 已接管配置后，日常更新直接使用 `home-manager switch`，或 `roam switch`（自动选择当前架构的 target，含用户校验）。激活后打开新登录 shell；原 SSH 配置中需要保留的主机请合并到 `home/common.nix`。实际使用 zsh / fish 时（登录 shell 是它，或对应 rc 文件已存在），激活会幂等追加 HM 会话环境加载段（fish 未装 bass 时仅加 PATH）；bash-only 的机器不会凭空创建这些文件。

### NixOS 全新安装与迁移

`bootstrap/nixos.sh` 覆盖 NixOS 侧两条链路，自动检测模式（`/etc/NIXOS` 存在即 adopt）与 flake 目标（WSL 内核特征 → `.#wsl`，否则 `.#nixos`），也可用子命令强制指定；`--target` 可传任意主机名（见下方「新 NixOS 机器」）。

实体机全新安装：从 NixOS 安装 ISO 启动后，手动分区并把目标盘挂载到 `/mnt`（ESP 挂 `/mnt/boot`，参考命令见脚本头部注释），再以 root 运行：

```bash
curl -fsSL https://gitee.com/qihaoxu/nix-roam/raw/master/bootstrap/nixos.sh -o nixos.sh
bash nixos.sh install
```

脚本会配置国内镜像、可选配置 GitHub token、克隆仓库到 `/mnt/etc/nixos`、按当前磁盘重新生成 `hosts/<target>/hardware-configuration.nix`（默认 target 为 `nixos`，原版备份在同目录）、执行 `nixos-install` 并为 `meta.json` 定义的本地用户设置登录密码；分区与格式化不在脚本职责内。

在已运行的 NixOS 或刚按官方文档导入的 NixOS-WSL 上迁移到本仓库（未克隆仓库时用一键安装小节的对应命令）：

```bash
sudo bash bootstrap/nixos.sh          # 等价于 adopt 子命令
```

迁移链路会整体备份旧的 `/etc/nixos` 再克隆本仓库；若原系统的 `system.stateVersion` 与目标主机求值结果不同，脚本会要求先在主机入口用 `lib.mkForce` 保留原值。两条链路都要求 root，且可安全重复运行。

新 NixOS 机器（第三台起）：在目标机上直接 `sudo bash bootstrap/nixos.sh adopt --target <新主机名>`（实体机全新安装同理加 `install`）。`hosts/<主机名>/` 不存在时，脚本从 `hosts/_template/` 复制出主机目录（自动替换主机名占位符），打印桌面/CLI 两种 flake 输出样例块，等你完成 `variables.nix` 旋钮、GPU profile（`profiles/hardware/`，可不选）和输出块粘贴后校验继续——脚本不自动改 `flake.nix`。约定主机目录名 = `networking.hostName` = flake 输出属性名——flake 内的 `hostnameGuard` 断言与 `roam switch` 切换前预检双重守卫这一约定。`adopt` 已有系统时把原机 `hardware-configuration.nix` 拷进新目录；`install` 链路会自动重新生成。

### NixOS 桌面

NixOS 桌面模式是针对特定机器的个人系统配置，需要配套的 `hardware-configuration.nix`。当前机器的配置位于 `hosts/nixos/` 并纳入版本控制，以保证 Git Flake 可以纯求值和重复构建；其他机器应建立独立的 `hosts/<hostname>/`（从 `hosts/_template/` 模板复制，或用 bootstrap 的 `--target` 脚手架），不要直接复用现有硬件配置。可选软件层（browsers/dev/media/office/proxy/agents/…）按机器经 `roam module` 启停：入库默认集写在主机入口的 `default` 列表（模板默认全集，轻量机删减即可——原 desktop-lite 组合即一份较短的默认列表），本机再改动记在 gitignored 的 `local.<hostname>.json`，见 [`docs/modules.md`](docs/modules.md)。

在已准备好硬件配置的目标机器上：

```bash
sudo nixos-rebuild switch --flake path:./.#nixos
```

### NixOS-WSL

先按 [NixOS-WSL 官方安装说明](https://nix-community.github.io/NixOS-WSL/install.html) 安装 NixOS 发行版，再在其中克隆本仓库并执行：

```bash
sudo nixos-rebuild switch --flake path:./.#wsl
```

刚导入的发行版也可以直接运行 `sudo bash bootstrap/nixos.sh`：脚本会识别 WSL 走 adopt 链路，完成克隆与切换。全新导入的发行版连 curl 都没有，直接用一键安装小节的最后一条命令（先经 `nixpkgs` 通道装 curl，下载后以 root 运行）。

默认用户由 `meta.json` 的 username 定义（当前为 `xuqihao`），主机名为 `wsl`。系统和 Home Manager 一起激活，无需另外运行 `home-manager switch` 或 `bootstrap/linux.sh`。首次接入已有系统时保留该系统原有的 `system.stateVersion`，必要时在主机入口用 `lib.mkForce` 覆盖共享值。

该入口复用 `packages/cli-dev.nix` 和 `home/common.nix`：裸 CLI 工具系统级安装，用户配置由集成的 Home Manager 管理。基础 CLI 与 standalone 对齐，保留清单中的 mpv、C++ ROOT 等工具；此外通过 `profiles/nixos-base.nix` 与 NixOS 桌面共享 Node/npm/pnpm、Python 科学计算环境（含 PyROOT）及 R。WSL 适配使用 NixOS-WSL 模块，不导入实体机硬件配置，也不自动加载桌面模块、数据库、容器服务、Hermes 服务或远程挂载。

普通 Ubuntu/AlmaLinux 等 WSL 发行版仍使用上面的 standalone 入口；只有 NixOS 发行版使用 `.#wsl`。

### macOS（未实机构建验证）

全新 Apple Silicon 机器一键安装（装 Nix → 配镜像 → 配 token → 开 flakes → 备份冲突文件 → 装 HM → 激活）：

```bash
bash <(curl -fsSL https://gitee.com/qihaoxu/nix-roam/raw/master/bootstrap/darwin.sh)
```

与先 `git clone` 到本地再运行 `bash bootstrap/darwin.sh` 等价。

已有 Nix + Home Manager 的机器，在仓库根目录手动激活：

```bash
home-manager switch --flake path:./.#aarch64-darwin
```

这个入口只管理用户 CLI 环境，不管理 macOS 系统服务和 GUI，也不安装 nix-darwin；不要运行 Linux 引导脚本（统一入口 `bootstrap/bootstrap.sh` 会自动派发，无需手动区分）。flake 仅提供 aarch64-darwin 输出，Intel Mac 不受支持。

该配置尊重 macOS 惯用用法：不改默认 shell，也不接管 `~/.zshrc`——首次激活只会向其追加一段幂等的 Home Manager 环境加载（会话变量与 PATH，可整段删除），zsh 的提示符和其余配置保持原生；starship 提示符和 bash 别名只影响 bash 会话；切换入口 `roam` 是 PATH 里的二进制，任意 shell（含原生 zsh）可用，standalone 分支在 macOS 指向 `.#aarch64-darwin`。与 Homebrew 共存时，PATH 中 nix 提供的工具优先于同名 brew 命令。

## 更新与验证

日常操作可用本仓库自带的统一 CLI `roam`（随共享工具列表装进四个安装点，按宿主自动分发；需在仓库检出目录下运行，等价命令见下文各节；机制细节——nh 语义、世代/回滚语义、WSL 陷阱、补全与测试——见 [`docs/roam.md`](docs/roam.md)）：

```bash
roam switch            # 按宿主切换：NixOS → nh os switch --diff always -H <主机名> path:./.，
                       # standalone → nh home switch --diff always --configuration <系统输出> path:./.
                       # （含 meta.json 用户守卫与 NixOS 分支的 hostname 约定预检；两侧同一
                       #   nh 前端，切换后打包差异；path:. 引用让本机模块选配进求值）
roam status            # 漂移检测：检出求值 vs 运行世代（一致/已回滚/漂移），附 git 状态与模块选配
roam doctor            # 只读体检：磁盘/世代/镜像可达/守卫/漂移/失败单元；结果落日志
roam rollback          # 回滚上一内容世代（--list 查看，N 跳转；NixOS 走 nixos-rebuild）
roam gc --dry-run      # 清理旧世代与无引用路径（--older-than/--all/--system；无需检出目录）
roam check             # 求值当前宿主目标（CI 第一层）；--build 时构建（CI 第二层）
roam check wsl nixos   # 显式核对其它输出，可给多个：nixos / wsl / 三个系统名
                       #（跨主机仅求值；多目标并行求值、全部跑完再退出，任一失败 rc=1）
roam module init       # 生成机器本地模块选配 local.<主机键>.json（种子=当前有效选择，零行为变化）
roam module list       # 模块注册表目录 + 本机 on/off（--host <键> 看其它机器）
roam module enable media   # 启用模块（未知名/前端不适用/darwin 白名单外会拒绝；可给多个）
 roam module disable media  # 停用模块（幂等）；改完 roam check 验证、roam switch 生效
roam mnt status          # 查看 IHEP Juno SSHFS 挂载状态（无需仓库目录）
roam mnt start           # NixOS 用 sudo 注册系统级懒加载；standalone Linux 直接后台 SSHFS
                         # macOS 首次启用 mnt 后运行 ~/.config/nix-roam/enable-autofs-mnt
roam update            # nix flake update + flake.lock 差异；提交与切换仍手动完成。
                       # 可选输入：缺省交互列出（回车=全部），roam update nixpkgs nixvim 只更新指定项，--all 跳过交互
roam flake             # 查看 flake.lock 锁定的输入版本（名称/短 rev/日期/ref/来源）；
                       # --all 附上游传递输入；纯本地解析，不求值不触网、使用共享清单中的 jq
roam info              # 只读打印宿主探测结论（NixOS/standalone、架构、用户守卫、目标输出）
```

NixOS 的 `mnt` 在访问 `~/mnt/juno` 时连接 IHEP，空闲五分钟后自动卸载；
`roam mnt status` 不会触发连接。首次使用需完成 SSH 主机信任和非交互密钥认证。
standalone Linux 使用直接 SSHFS，不依赖用户 systemd。机制与排查命令见
[`docs/roam.md`](docs/roam.md#mnt-linux-自动挂载故障与排查)。

`roam` 自带 bash 补全，随包装进四个安装点：子命令（`roam <TAB>`）、`check` 的目标名与 `--build`、`update` 的 flake 输入名（实时读 `flake.lock`）、`module` 的子动作与模块名（实时读 `modules/registry.json`）、`mnt` 的挂载动作、`flake` 与 `gc` 的旗标、`rollback` 的世代号与旗标。bash-completion（≥2.12）按 `XDG_DATA_DIRS` 自动懒加载，无需额外配置；`switch`/`status`/`doctor`/`info` 无自有参数，不做补全。

模块选配说明：可选软件层（browsers/dev/media/office/proxy/agents 等）与 NixOS 桌面同粒度、跨 NixOS/WSL/standalone 前端，由 `roam module` 按机器启停，记录在仓库根 `local.<主机键>.json`（gitignored，只记本机）；基座（CLI 列表、桌面基座、NixOS 系统基座）不可选。远端 `git+https` 装机得到入库默认集，装后 `roam module init` 本地化。机制细节（path: 双视图求值、darwin 白名单、CI 矩阵）见 [`docs/modules.md`](docs/modules.md)。

手动垃圾回收（自动识别 NixOS、普通 Linux / WSL 和 macOS；无需在检出目录）：

```bash
roam gc --dry-run        # 仅预览命令，不执行清理
roam gc                  # 清理超过 14 天的旧世代及无引用的包
roam gc --older-than 30d # 改为保留最近 30 天
roam gc --all            # 清理全部非当前世代，失去这些世代的回滚能力
```

（未安装 roam 的机器等价直跑 `bash packages/roam.sh gc …`，需检出。2026-09-28 起 gc 并入 roam，原独立脚本 `bootstrap/gc.sh` 已删除。）

以普通用户运行即可：NixOS 会先清理用户环境，再通过 sudo 清理系统旧世代；普通 Linux / WSL 和 macOS 默认只清理用户环境，需要清理系统/root 世代（例如 nix-darwin）时加 `--system`。当前环境及其他 GC 根引用的包不会被删除；脚本不刷新引导菜单。NixOS 主机（桌面与 WSL）自 2026-09-26 起由 `profiles/nixos-base.nix` 自带自动 GC（每周清理超两周的系统世代、每日 optimise、每周清理用户世代）；本脚本用于按需手动清理，standalone / macOS 仍仅手动。

更新当前 Linux / WSL 用户环境：

```bash
git pull --ff-only
home-manager switch --flake path:./.#x86_64-linux   # aarch64 机器用 path:./.#aarch64-linux；或直接用 roam switch 自动选择
```

上面的更新使用仓库锁定的依赖版本。需要升级依赖时，运行 `nix flake update`，检查 `flake.lock` 差异并构建验证，再提交锁文件；`nix-channel --update` 不会更新 flake 依赖。

本地命令统一使用 `path:./.`，包含当前检出的 `local.*.json` 选配；裸 `.#` 用于核对入库默认集，远端 Git 安装也使用默认集。

只验证构建、不激活：

```bash
nix build --no-link path:./.#homeConfigurations.x86_64-linux.activationPackage
```

aarch64 输出需在 ARM 实机上构建；x86_64 主机（以及 CI）只做求值验证：

```bash
nix eval --raw path:./.#homeConfigurations.aarch64-linux.activationPackage.drvPath
```

验证 NixOS 系统闭包：

```bash
nix build --no-link path:./.#nixosConfigurations.nixos.config.system.build.toplevel
nix build --no-link path:./.#nixosConfigurations.wsl.config.system.build.toplevel
```

GitHub 侧的 `eval` workflow（`.github/workflows/eval.yml`）验证 Git 视图的默认五输出，并实际构建 x86_64 standalone activation package——求值拦不住的 Home Manager buildEnv 冲突（如 gcc+clang、双 `python3.withPackages`）在这一层才会暴露。最后一步 `nix flake check` 构建仓库自有 checks：`selection-metadata`（五输出选配元信息读取与只读约束）、`shellcheck-scripts`（脚本静态检查）与 `roam-unit-tests`（roam、补全、脚手架、注册表与推送快照测试）。它在 Gitee 同步之后运行，属事后报警；push 前可启用仓库内钩子（`git config core.hooksPath .githooks`）：差异门控通过后，按待推送 commit SHA **并行**求值默认五输出；多 ref 逐个检查、相同 commit 去重，未提交修改与本机选配不能掩盖提交错误。本机选配另外用 `roam check` 核对，见 [同步说明](.github/SYNC.md)。NixOS toplevel 与 aarch64 仍只做求值。按日期的验证记录见 [`docs/VALIDATION.md`](docs/VALIDATION.md)。

## 目录结构

```text
.
├── flake.nix                   # 双模式 flake 输出与两套 nixpkgs 通道（unstable / stable）
├── meta.json                   # 单点数据：本地用户名 + substituters 列表 + cachix 公钥（flake 与 bootstrap 脚本共读）
├── hosts/
│   ├── nixos/                  # 当前 NixOS 主机入口（机器专属设置）与硬件配置
│   ├── wsl/                    # NixOS-WSL 主机入口
│   └── _template/              # 新主机模板（bootstrap 脚手架由此复制）
├── profiles/                   # 显式导入的共享 profiles：基础、桌面基座（desktop）、locale、CLI
├── modules/                    # 模块层：modules/<名>/{nixos,home,packages}.nix 可选层 + registry.json 注册表；modules/desktop/ 桌面基座
├── home/
│   ├── common.nix              # 两种模式共享的纯 CLI Home Manager 配置
│   ├── default.nix             # NixOS Home Manager 入口，包含 GUI 配置
│   ├── nixos-cli.nix           # NixOS CLI 用户配置入口
│   ├── standalone-linux.nix    # 普通 Linux / WSL 入口
│   ├── standalone-darwin.nix   # macOS 入口
│   ├── nixvim/                 # 按功能拆分的 Neovim 配置，由 nixvim.nix 显式导入
│   └── nix-cn.nix              # Nix 镜像/缓存配置（列表与公钥单源于根 meta.json）
├── packages/cli-dev.nix        # 各入口共享的 CLI 软件列表
├── packages/roam/              # roam 命令库，入口为 packages/roam.sh
├── tests/                      # 脚本级测试：roam.sh 单测 + 补全 harness + 脚手架样例块/旧名残留检查（flake checks / CI）
├── .githooks/                  # pre-push 钩子：差异门控 + 五输出求值门槛（core.hooksPath 启用，见 .github/SYNC.md）
├── bootstrap/
│   ├── bootstrap.sh            # 统一入口：自动检测环境（OS / NixOS / 架构 / sudo）派发到下列脚本
│   ├── linux.sh                # 全新普通 Linux / WSL 引导脚本（多用户 / 单用户两种安装模式）
│   ├── darwin.sh               # 全新 macOS（Apple Silicon）引导脚本
│   └── nixos.sh                # NixOS 全新安装 / 迁移引导脚本（install / adopt）
├── dotfiles/                   # Home Manager 引用的原始配置文件
├── docs/                       # 机制与专题页（roam 切换体系 / 国内镜像 / 引导链路）+ VALIDATION 验证记录
├── .github/                    # GitHub 同步工作流与操作说明
└── AGENTS.md                   # 架构决策与维护约定
```

## 配置约定

跨模式共享 CLI 工具维护在 `packages/cli-dev.nix`。它会被安装到以下位置：

- NixOS 桌面 / NixOS-WSL：`environment.systemPackages`，因此 `sudo` 环境也能找到相关命令
- 普通 Linux / WSL：Home Manager 的 `home.packages`
- macOS：Home Manager 的 `home.packages`

Linux CLI 清单包含 bubblewrap（`bwrap`），供需要进程隔离的开发工具使用；macOS 不安装。可选层的共用应用列表放在各自的 `packages.nix`，系统服务仍由 NixOS 端声明。

共享 CLI 清单通过 `python3Packages.huggingface-hub` 提供 Hugging Face 的 `hf` 命令（如 `hf download`、`hf auth login`）。该工具使用自己的 Nix Python 依赖，不会让宿主或项目 Python 自动获得 `import huggingface_hub`；项目需要该库时应在自己的环境中声明。

需要 Home Manager 托管配置文件的 CLI 放在 `home/common.nix`；GUI Home Manager 配置只放在 `home/default.nix`，避免给 WSL 和 macOS 引入桌面依赖。

Node.js（含 npm）、pnpm、Python 科学计算环境（含 PyROOT）和 R 仅由 `profiles/nixos-base.nix` 安装，NixOS 桌面与 WSL 使用完全相同的 stable 包。Python 与 PyROOT 来自同一 Python 包集，Python wrapper 为 rpy2 设置匹配的 `R_HOME`。不要用 pip 修改这套只读环境。

独立的 C++ ROOT 高能物理计算软件与 Python 的 PyROOT 绑定分开配置：`pkgs-stable.root` 保留在 `packages/cli-dev.nix` 的 Linux-only 列表中，普通 Linux、NixOS 桌面及 WSL 均安装，macOS 保持原先不安装的范围。它的内部 Python 依赖不等于安装共享的 Python 科学计算环境。

Standalone Linux/macOS 不再显式安装 Node.js/npm、pnpm、上述 Python 科学计算环境及 R，保留独立的 `uv`；standalone Linux 仍安装 C++ ROOT。编辑器或其他应用仍可能通过 Nix 引入内部 Node/Python 依赖，这不代表它们接管项目运行时。npm 镜像与用户级 prefix 配置仍共享：全局安装目录是 `~/.npm-global`，`~/.npm-global/bin` 加入 PATH；standalone 需要自行安装 Node（例如使用原生包管理器或 fnm）。

### 普通 Linux 的 Python 管理

系统 Python 交给 apt/dnf 等原生包管理器，不替换 `/usr/bin/python3`，不用 `sudo pip` 或 `--break-system-packages`。一般项目推荐 uv 管理 Python 版本、项目 `.venv` 和锁文件；uv 本身可以由本仓库的 Nix 配置提供，项目解释器和依赖不必由 Nix 提供。

```bash
uv python install 3.13
uv init --python 3.13 my-analysis
cd my-analysis
uv add numpy pandas matplotlib uproot
uv add --dev pytest
uv run python -c 'import numpy; print(numpy.__version__)'
# 添加项目测试后，使用 uv run pytest 运行。
```

提交 `pyproject.toml`、`uv.lock` 和 `.python-version`，不提交 `.venv`；其他机器用 `uv sync --locked` 恢复环境。独立命令行工具用 `uv tool install <工具>`。从旧 Nix Python 迁移的虚拟环境应保留依赖清单并重新创建，不能假设旧 `.venv` 已脱离 Nix store。

需要 ROOT、R、复杂 C/C++ 动态库的科研项目可优先考虑 conda-forge + micromamba，或者实验组提供的容器/CVMFS 环境；只读取 ROOT 文件时先考虑 uv + uproot。uv 并不自动解决所有系统库、CUDA 或外部科研软件依赖。上述 uv 下载解释器方案针对普通 Linux，不应直接当作 NixOS 的通用方案；NixOS 项目需要额外依赖时优先使用项目级 `nix develop`。

编辑 Nix 文件后可用 `nix fmt <文件...>` 格式化；它使用仓库已经提供的 `nixpkgs-fmt`。

更完整的架构说明和维护约定见 [`AGENTS.md`](AGENTS.md)。

npm/npx 默认使用 npmmirror，Bash 中可用 `npmr install <pkg>` 临时改用 NJU。默认 registry 环境变量会覆盖项目 `.npmrc`；需要项目自己的源时使用 `--registry=<url>` 或取消 `NPM_CONFIG_REGISTRY`。

## Gitee 与 GitHub 同步

主仓库是 [Gitee](https://gitee.com/qihaoxu/nix-roam)，镜像是 [GitHub](https://github.com/NoSeventh/nix-roam)。Gitee 仓库已更名为 nix-roam，旧名 nixos-niri-noctalia 经 Gitee 改名重定向仍可达——重定向不保证持久（旧名被他人注册即失效），一切新引用一律用新名；既有检出的 remote 若仍指旧名，建议顺手 `git remote set-url origin git@gitee.com:qihaoxu/nix-roam.git`（bootstrap 脚本对旧名 remote 仍能识别，不改也不影响引导）。

从 Gitee 克隆后，日常提交只需推送 Gitee：

```bash
git push origin master
```

GitHub Actions 在每小时第 17、47 分钟自动拉取分支和标签，也可在 [Sync from Gitee](https://github.com/NoSeventh/nix-roam/actions/workflows/sync-from-gitee.yml) 页面点击 **Run workflow** 手动同步。定时任务可能延迟；公开仓库 60 天无活动后需重新启用。

同步不会强制覆盖分叉历史或删除 GitHub 独有分支。修改工作流文件时，需要将同一提交手动推送到两边；普通代码和文档更新由 Actions 同步。详见 [同步说明](.github/SYNC.md)。

远程配置只保存在本机，不随提交同步。若另一台电脑从 Gitee 克隆，需要手动推送 GitHub 时先添加：

```bash
git remote add github git@github.com:NoSeventh/nix-roam.git
```

从 GitHub 克隆时 `origin` 指向 GitHub，推送前先用 `git remote -v` 确认目标。

## 注意事项

- `hosts/<hostname>/hardware-configuration.nix` 是机器专用文件，应与对应主机入口一起提交；只有仓库根目录下误生成的 `/hardware-configuration.nix` 被忽略。
- NixOS 桌面配置中的 Hermes Agent 需要目标机器自行提供 `/etc/hermes/env`。
- 多用户 Nix 安装需要让 daemon 信任自定义 substituter，`bootstrap/linux.sh` 会处理新机器的这项配置；无 systemd / 无 sudo 的机器走单用户安装，镜像直接写用户级 nix.conf，无需 daemon 授权（`/nix` 仍需一次性 root 创建）。WSL1 不受支持，请先升级 WSL2。
- 国内镜像只覆盖官方 Hydra 构建过的东西；缓存列表与公钥单源于仓库根 `meta.json`（Nix 模块与 bootstrap 脚本同读一份，改动只改这一处）。列表末位的社区缓存 `nix-community.cachix.org` 是正确性保险而非提速——`hydraPlatforms = [ ]` 的插件在 lock 更新后可能再出现「任何缓存都没建过的新路径」缺口（2026-09-24 实发过一次，始末与复测结论见 [`docs/mirrors.md`](docs/mirrors.md)）。已经装好的机器可手工补上：

  ```bash
  sudo tee -a /etc/nix/nix.custom.conf >/dev/null <<'EOF'

  extra-substituters = https://nix-community.cachix.org
  extra-trusted-substituters = https://nix-community.cachix.org
  extra-trusted-public-keys = nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs=
  EOF
  ```

  在 HM 把该地址写进用户级 `nix.conf` 之前，可先 `NIX_CONFIG="extra-substituters = https://nix-community.cachix.org" roam switch`，让这一次构建就走社区缓存；NixOS 侧 `switch` 一次即由 `modules/fix-network.nix` 生效。非受信用户自己写的 `trusted-public-keys` 会被忽略（`trusted-users = root`），公钥必须由 root 写进 daemon 配置。
- macOS 输出目前尚未完成真实设备构建验证；`bootstrap/nixos.sh` 的两条链路同样尚未实机验证。aarch64 Linux 输出与单用户安装链路当前也仅求值/桩测验证，未在 ARM 或无 root 机器上实测。

## License

见 [`LICENSE`](LICENSE)。
