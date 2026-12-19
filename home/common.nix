# Linux CLI defaults. Keep desktop integration in optional modules.
{ config, lib, pkgs, ... }:
let
  inherit (import ./personal.nix) gitUser juno axonUser;
  remote = "${juno.user}@${juno.hostname}";
in
{
  programs.git = {
    enable = true;
    settings.user = gitUser;
  };

  programs.bash = {
    enable = true;
    enableCompletion = true;
    shellAliases = {
      ll = "eza -l --icons";
      lt = "eza -lT --icons";
      la = "eza -la --icons";
      # npm 兜底源（npmmirror 不可用时）：npmr install <pkg>
      npmr = "npm --registry=https://repo.nju.edu.cn/repository/npm/";
      # 轻量 fastfetch：ff 极简列表（无 packages/publicip 等慢模块）；ffn 无配置默认样式（带 logo）
      ff = "fastfetch --structure 'title:os:kernel:uptime:shell:cpu:memory:disk'";
      ffn = "fastfetch -c none";
      axonlogin = "axon-cli login -g wss://portal.axon-ai.cn/g/bes -u ${axonUser}";
      axonnode = "nohup axon-cli node start > axon-node.log 2>&1 &";
      shh = "ssh ${remote}";
      shhfs = "sshfs -o reconnect,ServerAliveInterval=15,ServerAliveCountMax=3 ${remote}:/ ~/mnt/juno/";
      afs = "cd ~/mnt/juno/afs/ihep.ac.cn/users/${builtins.substring 0 1 juno.user}/${juno.user}";
      scratchfs = "cd ~/mnt/juno/scratchfs/juno/${juno.user}";
      scratchfs2 = "cd ~/mnt/juno/scratchfs2/juno/${juno.user}";
      junofs = "cd ~/mnt/juno/junofs/users/${juno.user}";
      workfs = "cd ~/mnt/juno/workfs2/juno/${juno.user}";
      lustrefs = "cd ~/mnt/juno/lustrefs/juno26/users/${juno.user}";
      archbox = "distrobox enter archbox";
      susebox = "distrobox enter susebox";
      fedorabox = "distrobox enter fedorabox";
      kalibox = "distrobox enter kalibox";
      debianbox = "distrobox enter debianbox";
    } // lib.optionalAttrs (builtins.elem "science" config.roam.selectedModules) {
      root = "root -l";
    };
  };

  programs.starship = {
    enable = true;
    settings = {
      add_newline = true;
      aws.disabled = true;
      gcloud.disabled = true;
    };
    presets = [ "gruvbox-rainbow" ];
  };

  programs.helix = {
    enable = true;
    settings = {
      theme = "base16_transparent";
    };
  };

  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    settings.juno = juno;
  };

  home.sessionVariables = {
    NPM_CONFIG_PREFIX = "${config.home.homeDirectory}/.npm-global";
    # 中国大陆加速：默认走 npmmirror（npm / npx 通用）。
    # 环境变量优先级高于项目级 .npmrc；个别项目要用自己的 registry 时：
    #   npm i --registry=<url>   或   unset NPM_CONFIG_REGISTRY
    NPM_CONFIG_REGISTRY = "https://registry.npmmirror.com";
  };

  home.file = {
    ".npm-global" = {
      source = pkgs.emptyDirectory;
      recursive = true;
    };
    ".config/btop" = {
      source = ../dotfiles/.config/btop;
      recursive = true;
    };
  };
}
