# Home Manager implementation of the mnt layer on standalone Linux.
{ config, lib, pkgs, ... }:

let
  mountPoint = "${config.home.homeDirectory}/mnt/juno";
in
{
  home.activation.createMntMountPoint = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    ${pkgs.bash}/bin/bash ${./prepare.bash} ${lib.escapeShellArg mountPoint} ${pkgs.util-linux}/bin/findmnt
  '';

  # sshfs 已在 CLI 基座中，交互式 Bash 启动时检查挂载。
  programs.bash.initExtra = lib.mkAfter ''
    case $- in
      *i*) roam mnt start >/dev/null 2>&1 ;;
    esac
  '';
}
