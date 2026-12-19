{ inputs, pkgs, pkgs-stable, hostKey, ... }:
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
  home.packages = import ../packages/cli-dev.nix { inherit pkgs pkgs-stable; };
}
