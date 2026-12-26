# Linux 工作场景与本机选配

[home/default.nix](../home/default.nix) 为两种架构显式导入通用开发环境、会话配置、缓存和用户选择的模块。默认无选配。升级前先阅读[迁移指南](bootstrap.md#旧版-linux-迁移)。

## 科研与写作

| 名称 | 提供的功能 |
|---|---|
| `science` | C++ ROOT、`root -l` 别名、Lean 4 |
| `writing` | Typst、Tinymist、Typstyle、Pandoc |
| `latex` | 完整 TeX Live，含 `pdflatex`、`xelatex` 和 `latexmk` |

一般科研排版可以先选 `writing`。需要编译 LaTeX 时另选 `latex`，该模块使用 `pkgs-stable.texliveFull`，下载和磁盘需求较大。科研计算依赖按项目管理。需要图形化 RStudio 时可选 `dev`。

## 软件开发

| 名称 | 提供的功能 |
|---|---|
| `cpp` | 在基础 GCC、Make、CMake、Ninja、GDB 和 pkg-config 上增加 Autotools、Bison、Flex、gettext、Valgrind 等 |
| `rust` | rustc、Cargo |
| `go` | Go、gopls、Delve、go-tools |
| `node` | Node.js（`pkgs-stable.nodejs`，含 `node`、`npm`、`npx`）及 `~/.npm-global` 全局前缀（与 `nvm` 等外部管理器同时使用会冲突） |
| `android` | adb、fastboot、OpenJDK、Gradle、Android Studio 和[只读 SDK](#android-sdk) |
| `dev` | Zed、Warp、Neovide、Vim、Emacs、gitui、RStudio、Biome |
| `agents-cli` | OpenCode、pi、codegraph、rtk、Hugging Face Hub CLI |
| `agents` | 包含 `agents-cli` 的工具，另有 Codex、cc-switch、agent-browser、deepseek-harness、OpenCode Desktop、Cherry Studio、SillyTavern |

Nixvim 保留原有语言服务。编辑器可用的语言服务和终端中的编译器各自管理。Android 仅在明确选择时启用，项目结束后可用 `roam module disable android` 取消。

## 办公与创作

| 名称 | 提供的功能 |
|---|---|
| `office` | LibreOffice、OnlyOffice、Thunderbird、Calibre、思源笔记、日历、词典和工作沟通 |
| `media-cli` | mpv、FFmpeg、yt-dlp |
| `media` | 包含 `media-cli` 的工具，另有 VLC、音乐客户端、qBittorrent 和哔哩哔哩客户端 |
| `creative` | GIMP、Inkscape、Krita、Pinta、digiKam、darktable、Blender、OBS Studio、FFmpeg |
| `engineering` | FreeCAD、LibreCAD、QCAD、OpenSCAD、QGIS |

`roam module list` 的勾选只表示明确选择。完整模块复用轻量模块的工具，`creative` 和媒体模块共享同一份 FFmpeg 定义。同时选择时由 Home Manager 按文件去重。想从完整媒体环境切到命令行，可先 `roam module enable media-cli`，再 `roam module disable media`，最后统一切换。

## 环境集成

| 名称 | 提供的功能 |
|---|---|
| `input-method` | Fcitx5、Rime、雾凇拼音、小鹤双拼、XDG 自启动 |
| `terminals` | Alacritty、Ghostty、Kitty、WezTerm 和对应配置 |
| `browsers` | 实验浏览器 Servo |
| `proxy` | 代理客户端及命令行工具，系统服务和 TUN 由宿主管理 |
| `mnt` | 创建 Juno 挂载目录，交互式 Bash 启动时尝试 SSHFS。宿主需提供 FUSE，可用 `roam doctor --offline` 检查[本地条件](roam.md#sshfs) |

## 选配文件

`roam module init` 从当前有效选择生成 `local.<架构>.json`，已有文件时拒绝覆盖。首次 `enable` 或 `disable` 也会自动初始化。`--host aarch64-linux` 可在当前检出中编辑另一个架构的文件。指定目标不改变本机 `switch` 的架构。

```json
{
  "host": "x86_64-linux",
  "modules": ["science", "writing"]
}
```

- 文件存在时，`modules` 就是完整选择，`[]` 表示关闭全部可选模块。`updated` 只作记录。可选的 `layout` 字段仅标记已确认的场景迁移，唯一支持值为 `scenarios-v1`。若提供 `host`，必须匹配输出名。未知模块和错误类型会导致求值失败。
- `roam` 使用 `jq`，Nix 使用 `fromJSON`。注册表 [registry.json](../modules/registry.json) 的 v2 格式用 `name` 和 `desc` 描述模块，`group` 只控制列表展示。字段顺序和缩进不影响含义。
- [selection.nix](../lib/selection.nix) 将名字映射为 `modules/<name>/home.nix`，每个文件是完整的 Home Manager 模块。配置中的 `roam.selectedModules` 只读。新增模块时同步登记和补测试。
- 本机文件不随 Git 同步。迁移机器时单独备份选配。`path:./.` 会把检出目录复制进 Nix store，密钥和 token 请放在仓库外。
- `roam module migrate` 生成的旧选配副本可用 [`roam prune --migrations --list`](roam.md#恢复记录与迁移备份) 核对。每个架构默认保留 180 天且至少 3 份。删除只影响状态目录中的过期副本，当前选配和已采集的快照内容不变。

可直接核对默认值和本机选择。

```bash
nix eval --json .#homeConfigurations.x86_64-linux.config.roam.selectedModules
nix eval --json path:./.#homeConfigurations.x86_64-linux.config.roam.selectedModules
```

## 桌面 Linux 输入法

[输入法模块](../modules/input-method/home.nix) 使用 stable 的 Fcitx5 wrapper 和 Rime 插件，通过 `rimeDataPkgs` 加载 `rime-ice`。[默认配置](../modules/input-method/defaults.nix) 设置 `DefaultIM=rime` 和 `ActiveByDefault=True`，只启用 `double_pinyin_flypy`。这是小鹤双拼，不含小鹤音形整套码表。

激活前备份 `~/.config/fcitx5/{config,profile}` 和 `~/.local/share/fcitx5/rime/default.custom.yaml`。学习词典、编译数据与同步目录留给用户。重新登录后可从托盘执行「重新部署」。

宿主会话需要加载 Home Manager 环境变量并支持 XDG Autostart。手动启动合成器时请自行启动 Fcitx5。避免重复运行 IBus、Fcitx5 或其他自启动服务。Wayland 虚拟键盘、原生 GTK/Qt 插件和沙箱应用集成取决于宿主。

## 终端和图形应用

`terminals` 通过 Home Manager 配置 Alacritty 和 Ghostty，递归部署 `~/.config/kitty` 与 `~/.config/wezterm`。字体、图形驱动、桌面会话、快捷键和显示缩放留给宿主。WSL 上运行图形程序需要可用的图形环境。ARM64 默认配置由 CI 求值，各选装应用的架构支持需单独验证。

WezTerm 在启动时自行选择图形设备，读取配置时不枚举 GPU。若本机已经启用 `terminals`，可在仓库根单独验证四款终端的配置。测试使用临时家目录，无需启动桌面会话或激活配置。

```bash
profile=$(nix build --no-link --print-out-paths path:./.#homeConfigurations.x86_64-linux.activationPackage)
bash tests/terminal-configs.sh "$profile"
```

## Android SDK

[SDK 配置](../modules/android/sdk.nix) 预装三代平台及 build-tools，`ANDROID_HOME` 指向只读目录，`sdkmanager` 在 PATH 中。选择此层会使用 Android SDK 许可证预接受设置，包含非自由软件 Android Studio。未包含模拟器、NDK 或系统镜像。

需要额外组件时可使用 `sdkmanager --sdk_root="$HOME/Android/Sdk" "platforms;android-34"`，并在项目中选择可写 SDK。设备访问权限、USB 转发由宿主负责。

## 包集与更新

`dev` 保留经典 Vim，命令名为 `vim-classic`。基础环境的 `vi`、`vim`、`nvim` 继续使用 Nixvim。经典 Vim 的 `vimdiff`、`view` 等工具通过原始包内的链接解析，避免与 Nixvim 的命令重名。

`flake.nix` 用同一份 `nixpkgsConfig` 实例化 stable 和 unstable。Home Manager（`release-26.11`）、默认 `pkgs`、`pkgs-stable`、校验与格式化均使用 `nixpkgs-stable`（`nixos-26.11`）。`gh` 和 `nh` 跟随默认包集，`lazygit` 暂时通过 `pkgs-unstable` 取自 `nixpkgs`（`nixos-unstable`）。Nixvim 自带独立的 nixpkgs 锁。

锁文件更新后应同时验证默认、本机和全开组合，尤其留意软件包改名、二进制文件冲突和被上游标记为不安全的依赖。当前没有不安全依赖例外。只允许添加确认仍需使用且获准的精确版本。以 [验证记录](VALIDATION.md) 保存历史原因。
