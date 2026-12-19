{ pkgs-stable, ... }:
{
  # scheme-full 是包集合描述，可执行环境由顶层 texliveFull 提供。
  home.packages = [ pkgs-stable.texliveFull ];
}
