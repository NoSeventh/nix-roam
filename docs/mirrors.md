# 国内镜像和缓存

[meta.json](../meta.json) 中的 `substituters` 和 `nixCommunityCachixKey` 是缓存地址与公钥的唯一配置源。`bootstrap/linux.sh` 在安装前用 sed 提取字段，请保持每项为一行扁平字符串。[nix.sh](../bootstrap/nix.sh) 使用这些字段配置缓存。Home Manager 使用 `fromJSON`，`roam doctor` 使用 jq。

## 二进制缓存

镜像列表依次包含南京大学、清华、中科大、上海交大、官方缓存和 nix-community Cachix。CERNET / MirrorZ 的帮助与索引页不能直接用作缓存。二进制缓存提供已有的 store 路径，flake 输入仍需访问上游源码。插件更新后可能没有现成缓存，排查步骤见[下载和构建](troubleshooting.md#下载和构建)。

[home/nix-cn.nix](../home/nix-cn.nix) 设置 `nix-command`、`flakes`、缓存列表、`connect-timeout = 5` 和 `fallback = true`。

- 多用户模式在 `/etc/nix/nix.custom.conf` 配置 `trusted-substituters` 和 `extra-trusted-public-keys`，由 `/etc/nix/nix.conf` 包含。已有管理员镜像列表时，用 `extra-trusted-substituters` 追加。复用已有 daemon 时默认保留原设置。显式传 `--configure-daemon` 才会尝试补充，无法提权时沿用原设置。修改后核对 daemon 是否已重新加载配置。无需赋予用户全局信任。
- 单用户模式没有 daemon。引导阶段在用户 `nix.conf` 写入镜像和额外公钥，并通过 `NIX_CONFIG` 供当前安装会话使用。Home Manager 管理的通用配置不声明受限公钥。若单用户安装接管配置后需要持久保留额外公钥，请核对实际生效的信任配置。
- 已安装机器调整缓存时需单独检查旧的 daemon 设置和公钥。重复引导会识别已写入的列表、公钥和包含指令。`roam doctor` 的 HTTP 探测只表示服务器有响应，不能保证特定软件包已缓存或签名可用。

GitHub API token 仅通过 `!include` 引入仓库外的文件，见 [引导说明](bootstrap.md)。不要把凭据放入检出目录，包括被 Git 忽略的文件。

## npm

[home/common.nix](../home/common.nix) 设置 `NPM_CONFIG_REGISTRY` 为 npmmirror，`npmr install <pkg>` 临时使用南京大学源。`~/.npm-global/bin` 保留在 PATH 中；`NPM_CONFIG_PREFIX` 与 `~/.npm-global` 准备仅在启用可选模块 [`node`](modules.md#软件开发) 时生效，避免与 `nvm` 等外部版本管理器冲突。未启用 `node` 且使用发行版 Node 时，如需免 `sudo` 全局安装可自行在 `~/.npmrc` 设置 `prefix`。项目需要自己的源时使用 `--registry=<url>` 或 `unset NPM_CONFIG_REGISTRY`。这些会话变量不托管 `.npmrc`，也不配置 `sudo npm`。
