{ config, lib, pkgs, ... }:
let
  # Bash 登录文件由 HM 接管后仍需保留单用户 Nix 的 profile 路径。
  managedPaths = [
    "${config.home.homeDirectory}/bin"
    "${config.home.homeDirectory}/.local/bin"
    "${config.home.homeDirectory}/go/bin"
    "${config.home.homeDirectory}/.bun/bin"
    "${config.home.homeDirectory}/.npm-global/bin"
    "${config.home.homeDirectory}/.nix-profile/bin"
    "/nix/var/nix/profiles/default/bin"
  ];

  # /etc/profile 可能重新排过 PATH，继承的 HM 标记也可能让加载器提前返回。
  orderPath = pkgs.writeText "nix-roam-path.bash" (builtins.readFile ./session-path.bash + ''
    nix_roam_order_path ${lib.escapeShellArgs managedPaths}
    unset -f nix_roam_order_path
  '');
in
{
  home.sessionPath = managedPaths;
  programs.bash.profileExtra = ''
    if [ -n "''${BASH_VERSION:-}" ]; then . "${orderPath}"; fi
  '';
  programs.bash.bashrcExtra = ''
    if [[ $- == *i* ]]; then
      . "${config.home.sessionVariablesPackage}/etc/profile.d/hm-session-vars.sh"
      . "${orderPath}"
    fi
  '';
  # 本机交互式扩展口：不托管、不创建、不覆盖，仅在普通可读文件存在时加载。
  # 放在所有托管片段（含环境变量、PATH 排序、别名、补全、mnt 和 starship）之后，
  # 方便 nvm/fnm/conda 或本机临时覆盖使用。
  programs.bash.initExtra = lib.mkOrder 2000 ''
    if [ -n "''${HOME:-}" ] && [ -f "$HOME/.bashrc.local" ] && [ -r "$HOME/.bashrc.local" ]; then
      . "$HOME/.bashrc.local"
    fi
  '';

  # 非 bash 登录 shell 的会话环境兜底：
  # 不启用 programs.zsh / programs.fish、不接管 rc 文件，只在每次激活时幂等地追加带守卫的
  # 加载段（不改其余内容；不需要时删掉该段即可退出）。bash 登录链（.profile/.bash_profile）
  # 由 HM 自管，不经过这里。
  # zsh 与 fish 均按「实际使用」门控：登录 shell 是它、或其 rc 文件已存在才追加 ——
  # 不为没用到的 shell 凭空创建文件，bash-only 机器激活后不留痕。
  # zsh 可直接 source POSIX 语法的 hm-session-vars.sh；fish 不行 —— 装了 bass 则完整加载，
  # 否则仅把 nix profile 加入 PATH（保证工具可用；完整变量需 bash/zsh 或安装 bass）。
  home.activation.loadHMVarsInZsh = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    ${pkgs.bash}/bin/bash ${./session-loader.bash} zsh
  '';

  home.activation.loadHMVarsInFish = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    ${pkgs.bash}/bin/bash ${./session-loader.bash} fish
  '';
}
