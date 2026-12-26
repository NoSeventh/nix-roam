{
  description = "Home Manager for Linux desktops and WSL2";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    nixpkgs-stable.url = "github:nixos/nixpkgs/nixos-26.11";

    # zen-browser = {
    #   url = "github:youwen5/zen-browser-flake";
    #   inputs.nixpkgs.follows = "nixpkgs";
    # };

    # quickshell = {
    #   url = "git+https://git.outfoxxed.me/quickshell/quickshell";
    #   inputs.nixpkgs.follows = "nixpkgs";
    # };

    # dms = {
    #   url = "github:AvengeMedia/DankMaterialShell";
    #   inputs.nixpkgs.follows = "nixpkgs";
    # };

    # noctalia = {
    #   url = "github:noctalia-dev/noctalia-shell";
    #   inputs.nixpkgs.follows = "nixpkgs";
    # };

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };

    # --- NixVim (声明式 Neovim 配置) ---
    nixvim = {
      url = "github:nix-community/nixvim/nixos-26.11";
    };

  };

  outputs =
    { self
    , nixpkgs
    , nixpkgs-stable
    , home-manager
    , ...
    }@inputs:
    let
      meta = builtins.fromJSON (builtins.readFile ./meta.json);
      inherit (meta) username;
      homeDirectory =
        let
          path = meta.homeDirectory or "/home/${username}";
        in
        if builtins.match "(/[a-zA-Z0-9_@.+-]+)+" path != null
          && builtins.all (part: part != "." && part != "..") (nixpkgs-stable.lib.splitString "/" path)
        then path
        else throw "meta.json homeDirectory 必须是无空格的绝对家目录";

      # Keep existing Home Manager defaults independent of the channel version.
      stateVersion = "26.11";
      nixpkgsConfig = {
        allowUnfree = true;
        # Android SDK 许可证预接受（androidenv 组装预置 SDK，见 modules/android/sdk.nix）。
        # 纯 license 旗标、无版本号可漂移：不使用 androidenv 的输出求值不受影响。
        android_sdk.accept_license = true;
      };

      # 按 system 实例化 unstable 与 stable
      pkgsFor = system: {
        unstable = import nixpkgs { inherit system; config = nixpkgsConfig; };
        stable = import nixpkgs-stable { inherit system; config = nixpkgsConfig; };
      };

      mkHome = system:
        let
          channels = pkgsFor system;
        in
        home-manager.lib.homeManagerConfiguration {
          pkgs = channels.stable;
          extraSpecialArgs = {
            inherit inputs;
            pkgs-stable = channels.stable;
            pkgs-unstable = channels.unstable;
            hostKey = system;
          };
          modules = [
            ./home/default.nix
            {
              home = {
                inherit username stateVersion homeDirectory;
              };
            }
          ];
        };

      checksFor = system: import ./lib/checks.nix {
        inherit self;
        pkgs = (pkgsFor system).stable;
      };
    in
    {
      homeConfigurations.x86_64-linux = mkHome "x86_64-linux";
      homeConfigurations.aarch64-linux = mkHome "aarch64-linux";

      formatter.x86_64-linux = (pkgsFor "x86_64-linux").stable.nixpkgs-fmt;
      formatter.aarch64-linux = (pkgsFor "aarch64-linux").stable.nixpkgs-fmt;

      checks.x86_64-linux = checksFor "x86_64-linux";
      checks.aarch64-linux = checksFor "aarch64-linux";
    };
}
