{ pkgs, ... }:
{
  home.packages = with pkgs; [
    opencode
    pi-coding-agent
    codegraph
    rtk
    python3Packages.huggingface-hub
  ];
}
