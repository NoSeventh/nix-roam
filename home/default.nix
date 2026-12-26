{ inputs, lib, pkgs, pkgs-stable, pkgs-unstable, hostKey, ... }:
let
  selection = import ../lib/selection.nix;
  selected = selection.forHost hostKey;
in
{
  imports = [
    ./common.nix
    ./session.nix
    inputs.nixvim.homeModules.nixvim
    ./nixvim.nix
    ./fastfetch.nix
    ./nix-cn.nix
    selection.metaModule
  ] ++ selected.files;

  roam.selectedModules = selected.names;
  home.packages = import ../packages/cli-dev.nix { inherit pkgs pkgs-stable pkgs-unstable; };

  # 老版 roam 和直接 home-manager switch 都会经过 HM 的写入边界。
  # 标记留在世代内，首次安装不创建选配文件，也不写入用户目录。
  home.extraBuilderCommands = ''
    touch "$out/nix-roam-scenarios-v1"
  '';
  home.activation.checkRoamMigration = lib.hm.dag.entryBefore [ "writeBoundary" ] (
    lib.optionalString (!selected.migrated) ''
      if [[ -n "''${oldGenPath:-}" && -x "$oldGenPath/home-path/bin/roam" &&
            ! -e "$oldGenPath/nix-roam-scenarios-v1" ]]; then
        echo "旧版 nix-roam 的基础工具已移至场景模块。请先在新版仓库根运行以下命令再切换。" >&2
        echo "bash packages/roam.sh module migrate --dry-run" >&2
        echo "bash packages/roam.sh module migrate" >&2
        exit 1
      fi
    ''
  );
}
