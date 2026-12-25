{ config, pkgs, pkgs-stable, ... }:
{
  home.packages = [
    pkgs-stable.nodejs
  ];

  # Nix store 中的 Node.js 全局目录只读；仅在启用 node 模块时设置用户前缀，
  # 避免未选此模块却使用 nvm 等版本管理器时因 NPM_CONFIG_PREFIX 报错冲突。
  home.sessionVariables = {
    NPM_CONFIG_PREFIX = "${config.home.homeDirectory}/.npm-global";
  };

  home.file.".npm-global" = {
    source = pkgs.emptyDirectory;
    recursive = true;
  };
}
