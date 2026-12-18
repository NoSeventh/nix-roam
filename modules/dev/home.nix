{ pkgs, pkgs-stable, ... }:
{
  home.packages = with pkgs; [
    # 编辑器
    zed-editor
    warp-terminal
    pkgs-stable.neovide
    # Nixvim owns vi and vim in the baseline. Preserve classic Vim and its tools.
    (runCommand "vim-classic" { vim = pkgs-stable.vim; } ''
      mkdir -p "$out/bin"
      ln -s "$vim/share" "$out/share"
      # Link into Vim's original bin directory so relative links like vimdiff still resolve.
      ln -s "$vim"/bin/* "$out/bin/"
      unlink "$out/bin/vi"
      mv "$out/bin/vim" "$out/bin/vim-classic"
    '')
    pkgs-stable.emacs

    # Git 工具
    gitui

    # 其他开发工具
    pkgs-stable.rstudio
    pkgs-stable.biome
  ];
}
