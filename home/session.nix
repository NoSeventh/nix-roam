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

  # 非 bash 登录 shell 的会话环境兜底：
  # 不启用 programs.zsh / programs.fish、不接管 rc 文件，只在每次激活时幂等地追加带守卫的
  # 加载段（不改其余内容；不需要时删掉该段即可退出）。bash 登录链（.profile/.bash_profile）
  # 由 HM 自管，不经过这里。
  # zsh 与 fish 均按「实际使用」门控：登录 shell 是它、或其 rc 文件已存在才追加 ——
  # 不为没用到的 shell 凭空创建文件，bash-only 机器激活后不留痕。
  # zsh 可直接 source POSIX 语法的 hm-session-vars.sh；fish 不行 —— 装了 bass 则完整加载，
  # 否则仅把 nix profile 加入 PATH（保证工具可用；完整变量需 bash/zsh 或安装 bass）。
  home.activation.loadHMVarsInZsh = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    zsh_in_use=0
    case "''${SHELL:-}" in
      *zsh) zsh_in_use=1 ;;
      *) [ -f "$HOME/.zshrc" ] && zsh_in_use=1 ;;
    esac
    if [ "$zsh_in_use" = "1" ] && [ ! -L "$HOME/.zshrc" ] && ! grep -qF 'hm-session-vars.sh' "$HOME/.zshrc" 2>/dev/null; then
      if printf '\n# >>> nix-roam session >>>\nif [ -f "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh" ]; then\n  . "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh"\nfi\n# <<< nix-roam session <<<\n' >> "$HOME/.zshrc" 2>/dev/null; then
        echo "  ~/.zshrc: 已追加 Home Manager 会话环境加载（其余内容未改动）"
      else
        echo "  警告：无法写入 ~/.zshrc，zsh 会话将缺少 HM 环境变量" >&2
      fi
    fi
  '';

  # fish（门控条件同上：登录 shell 是 fish，或 config.fish 已存在）。
  home.activation.loadHMVarsInFish = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    FISH_CONFIG="$HOME/.config/fish/config.fish"
    fish_in_use=0
    case "''${SHELL:-}" in
      *fish) fish_in_use=1 ;;
      *) [ -f "$FISH_CONFIG" ] && fish_in_use=1 ;;
    esac
    if [ "$fish_in_use" = "1" ] && [ ! -L "$FISH_CONFIG" ] && ! grep -qF 'hm-session-vars.sh' "$FISH_CONFIG" 2>/dev/null; then
      mkdir -p "$(dirname "$FISH_CONFIG")"
      if printf '\n# >>> nix-roam session >>>\nif type -q bass\n  bass source $HOME/.nix-profile/etc/profile.d/hm-session-vars.sh\nelse\n  fish_add_path -g $HOME/.nix-profile/bin\nend\n# <<< nix-roam session <<<\n' >> "$FISH_CONFIG" 2>/dev/null; then
        echo "  $FISH_CONFIG: 已追加 Home Manager 会话环境加载（bass 缺失时仅加 PATH）"
      else
        echo "  警告：无法写入 $FISH_CONFIG，fish 会话将缺少 HM 环境" >&2
      fi
    fi
  '';
}
