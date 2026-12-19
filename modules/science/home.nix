{ pkgs-stable, ... }:
{
  home.packages = [
    pkgs-stable.root
    pkgs-stable.lean4
  ];
}
