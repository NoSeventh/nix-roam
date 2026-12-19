{ pkgs-stable, ... }:
{
  home.packages = [
    pkgs-stable.autoconf
    pkgs-stable.automake
    pkgs-stable.libtool
    pkgs-stable.m4
    pkgs-stable.bison
    pkgs-stable.flex
    pkgs-stable.gettext
    pkgs-stable.valgrind
  ];
}
