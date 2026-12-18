# Only manage graphical terminals when explicitly selected.
{ pkgs-stable, ... }:
{
  home.packages = [ pkgs-stable.kitty pkgs-stable.wezterm ];

  programs.alacritty = {
    enable = true;
    settings = {
      font = {
        size = 12.0;
        bold = { family = "JetBrains Mono"; style = "Heavy"; };
        italic = { family = "JetBrains Mono"; style = "Medium Italic"; };
        bold_italic = { family = "JetBrains Mono"; style = "Heavy Italic"; };
        normal = { family = "JetBrains Mono"; style = "Medium"; };
      };
      window = {
        decorations = "Full";
        dynamic_padding = false;
        opacity = 0.9;
      };
      scrolling = {
        history = 1000;
        multiplier = 5;
      };
      selection = {
        save_to_clipboard = true;
      };
    };
  };

  programs.ghostty = {
    enable = true;
    settings = {
      theme = "TokyoNight";
      background-opacity = "0.9";
    };
  };

  home.file = {
    ".config/kitty" = {
      source = ../../dotfiles/.config/kitty;
      recursive = true;
    };
    ".config/wezterm" = {
      source = ../../dotfiles/.config/wezterm;
      recursive = true;
    };
  };
}
