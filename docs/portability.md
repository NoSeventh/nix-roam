# 在不同 Linux 发行版上使用 nix-roam

目标是让同一架构的 Linux 和 WSL2 用户共用一套命令和配置。仓库只按显式架构、[个人设置](../meta.json)和[选配文件](modules.md)生成 Home Manager 环境。发行版名称用于显示，WSL 检测用于安装提示和平台检查。换发行版无需更换模块组合。

## 新机器需要准备什么

| 阶段 | 由宿主准备 | 仓库负责 |
|---|---|---|
| 本地预检 | Bash、uname、dirname、id、sed、grep、df、date、mkdir、tee、cat、stat、readlink、sha256sum、rmdir、find、mktemp | 检查用户、家目录、平台、工具、现有 Nix 和安装条件 |
| 获取仓库 | 本地已有完整检出即可。远程入口需要 curl 和 CA 证书，下载仓库用 Git 或能解压 gzip 的 tar | 复用已识别的克隆或取得仓库。压缩包没有 Git 历史，无法使用 `git pull` 或 `roam size` |
| 全新安装 Nix | curl、CA 证书、sh 和安装器所需的系统工具。单用户需 tar、xz 解压能力和可写的 `/nix`，需创建目录时由管理员协助。全新多用户安装需 systemd、sudo | 自动选择安装方式，配置缓存，安装缺少的 Home Manager CLI |
| 复用 Nix | 能访问本地 store 的 Nix，支持 flakes 及 `nix profile add`。多用户需 daemon 正常运行 | 正式安装时验证连接。默认沿用已有 daemon 的信任设置，补充设置需显式指定 `--configure-daemon` |
| 日常使用 | 登录账号、系统网络、文件系统、系统服务和提权工具 | Bash 会话、基础命令、开发环境、用户配置与 `roam` |
| 选装 `mnt` | FUSE 内核支持、可读写的 `/dev/fuse`、有权限的 fusermount3 或 fusermount，以及个人 SSH 认证 | 提供 SSHFS、OpenSSH、挂载查询和启动锁，按选配启用自动挂载 |

[首次备份](backup.md#新机首次安装)需要支持 `stat -c` 和 `readlink -n` 的系统工具。本地安装前无需额外安装 Git、jq 或 Python。可选的建号、修改 WSL 默认账号及保存新 token 仍需对应工具，例如建号用 useradd、passwd，写入新 token 用 mktemp、支持 `-T` 的 mv 和 rm。日志和输入检查使用支持文件名后缀的 mktemp、`sed -uE` 及 `find -quit`。安装器的完整依赖和网络情况以实际运行为准。详细步骤见[引导指南](bootstrap.md)。

## 命令由谁提供

[基础软件包](../packages/cli-dev.nix)提供 GNU coreutils、findutils、grep、sed、awk、diffutils、tar、gzip、xz、zip、unzip 和 OpenSSH。从 util-linux 只链接 `findmnt`、`flock` 和 `mountpoint`。系统的 su、sudo、mount、umount 和 FUSE 权限仍由发行版管理。sudo 的 PATH 可能不包含用户命令。

在 [Bash 登录和交互会话](../home/session.nix)中，[排序函数](../home/session-path.bash)将以下路径按顺序放在首个常见系统 bin 或 sbin 目录前。原先排在系统目录前的项目环境路径保留优先级。已有的托管目录会去重。

1. `~/bin`、`~/.local/bin`、`~/go/bin`、`~/.bun/bin`、`~/.npm-global/bin`
2. `~/.nix-profile/bin`
3. `/nix/var/nix/profiles/default/bin`

`~/.bashrc` 保持为本机自由维护的普通文件。激活时在 `~/.config/nix-roam/bashrc` 生成托管 Bash 配置（含上述路径排序、别名、补全、starship 及模块钩子），并在 `~/.bashrc` 末尾幂等追加带标记的守卫加载段，不接管或覆盖原有内容。`~/.profile` 与 `~/.bash_profile` 仍由 Home Manager 托管，确保登录 shell 稳定加载会话变量和路径排序。

若发行版默认 `~/.bashrc` 开头带有非交互提前返回，末尾加载段仅在交互式 Bash 中执行；后续由第三方安装器追加在加载段之后的配置可能覆盖 nix-roam 设置，可按需调整顺序。

zsh 和 fish 沿用[按使用情况追加的加载段](bootstrap.md#激活后)。脚本、容器、sudo 和自行重写 PATH 的 shell 可能有不同的命令来源。可在仓库根对照检查。

```bash
type -a git ssh curl gcc
roam doctor --path git ssh curl gcc
roam native gcc --version
roam doctor --offline
```

临时切回发行版环境可用 [roam native](roam.md#使用发行版工具)。命令被项目环境覆盖时先退出项目环境再检查。缺少 axon-cli、distrobox 或 npm 只影响对应的个人别名；如需全局 npm，可启用 [`node`](modules.md#软件开发) 模块。SSHFS 的本地检查及其限制见 [roam 排障说明](roam.md#sshfs)。

## 如何验证

`bash tests/run-all.sh` 包含最小化 PATH、引导模式、备份恢复和离线诊断测试。单独验证已构建的命令集可在仓库根运行以下命令。ARM64 将架构换成 `aarch64-linux`。

```bash
base=$(nix build --no-link --print-out-paths .#homeConfigurations.x86_64-linux.activationPackage)
bash tests/profile-tools.sh "$base"
```

测试只将激活包的 `home-path/bin` 放入 PATH，在临时目录检查基础工具、锁、`roam info`、锁文件解析和增删选配。它不激活配置。需要真实 Nix 或 Home Manager 的功能另行验证，实际范围见[验证记录](VALIDATION.md)。
