{ pkgs-stable, ... }:
{
  home.packages = [
    pkgs-stable.freecad
    pkgs-stable.librecad
    pkgs-stable.qcad
    pkgs-stable.openscad
    pkgs-stable.qgis
  ];
}
