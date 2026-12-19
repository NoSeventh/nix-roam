{ pkgs, ... }:
{
  imports = [ ../agents-cli/home.nix ];
  home.packages = with pkgs; [
    # AI Agent 工具
    cc-switch
    agent-browser
    codex
    deepseek-harness
    opencode-desktop

    # AI 聊天客户端
    cherry-studio
    sillytavern
  ];
}
