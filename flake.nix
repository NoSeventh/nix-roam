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
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs";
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
      username = (builtins.fromJSON (builtins.readFile ./meta.json)).username;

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
          pkgs = channels.unstable;
          extraSpecialArgs = {
            inherit inputs;
            pkgs-stable = channels.stable;
            hostKey = system;
          };
          modules = [
            ./home/default.nix
            {
              home = {
                inherit username stateVersion;
                homeDirectory = "/home/${username}";
              };
            }
          ];
        };

      scriptChecks = pkgs':
        {
          input-method-defaults =
            let
              baseline = (self.homeConfigurations.${pkgs'.stdenv.hostPlatform.system}.extendModules {
                specialArgs.hostKey = "__input-method-check";
              }).config;
              configured = (self.homeConfigurations.${pkgs'.stdenv.hostPlatform.system}.extendModules {
                specialArgs.hostKey = "__input-method-check";
                modules = [ ./modules/input-method/home.nix ];
              }).config;
              rimePatch = c: c.xdg.dataFile."fcitx5/rime/default.custom.yaml".text;
              fcitxProfile = c: c.xdg.configFile."fcitx5/profile".text;
            in
            assert !baseline.i18n.inputMethod.enable;
            assert !(baseline.xdg.dataFile ? "fcitx5/rime/default.custom.yaml");
            assert configured.i18n.inputMethod.enable;
            assert configured.i18n.inputMethod.type == "fcitx5";
            assert !configured.i18n.inputMethod.fcitx5.systemd.enable;
            assert configured.home.sessionVariables.GTK_IM_MODULE == "fcitx";
            assert configured.home.sessionVariables.QT_IM_MODULE == "fcitx";
            assert configured.home.sessionVariables.XMODIFIERS == "@im=fcitx";
            assert pkgs'.lib.hasInfix "DefaultIM=rime" (fcitxProfile configured);
            assert pkgs'.lib.hasInfix "schema: double_pinyin_flypy" (rimePatch configured);
            assert pkgs'.lib.hasInfix "ActiveByDefault=True" configured.xdg.configFile."fcitx5/config".text;
            pkgs'.runCommand "input-method-defaults" { } ''
              test -f ${configured.i18n.inputMethod.package}/share/rime-data/double_pinyin_flypy.schema.yaml
              test -f ${configured.i18n.inputMethod.package}/share/rime-data/rime_ice_suggestion.yaml
              test -f ${configured.i18n.inputMethod.package}/lib/fcitx5/librime.so
              test -f ${configured.xdg.configFile."autostart/org.fcitx.Fcitx5.desktop".source}
              ${configured.i18n.inputMethod.package}/bin/fcitx5 --version
              touch $out
            '';
          # 元信息不一定被 activationPackage 强制求值，需单独覆盖。
          selection-metadata =
            let
              selectionLib = import ./lib/selection.nix;
              names = [ "dev" ];
              metadataModules = [
                selectionLib.metaModule
                { roam.selectedModules = names; }
              ];
              metadata = (pkgs'.lib.evalModules { modules = metadataModules; }).config.roam.selectedModules;
              overridden = builtins.tryEval (
                (pkgs'.lib.evalModules {
                  modules = metadataModules ++ [{ roam.selectedModules = [ "media" ]; }];
                }).config.roam.selectedModules
              );
              outputMetadata = [
                self.homeConfigurations.x86_64-linux.config.roam.selectedModules
                self.homeConfigurations.aarch64-linux.config.roam.selectedModules
              ];
            in
            assert metadata == names;
            assert !overridden.success;
            assert builtins.deepSeq outputMetadata true;
            pkgs'.runCommand "selection-metadata" { } ''
              touch $out
            '';
          shellcheck-scripts = pkgs'.runCommand "shellcheck-scripts"
            {
              nativeBuildInputs = [ pkgs'.shellcheck ];
            } ''
            cd ${self.outPath}
            # packages/roam.sh 另有 writeShellApplication 构建期门，此处重复纳入：
            # nix flake check 单独跑时也能拦住它（双重覆盖，非冗余失误）
            # .githooks/pre-push 无 .sh 后缀，显式列出
            shellcheck packages/roam.sh packages/roam/*.sh packages/roam-completion.bash tests/*.sh bootstrap/*.sh .githooks/pre-push || exit 1
            touch $out
          '';
          roam-unit-tests = pkgs'.runCommand "roam-unit-tests"
            {
              # bashInteractive：沙箱 PATH 上的 bash 是 stdenv 的极简构建（无 progcomp，
              # compgen 不可用）；补全 harness 需要完整 bash（2026-09-28 沙箱实测发现）。
              # git：推送快照测试创建临时真仓库与 annotated tag，不依赖宿主检出状态。
              nativeBuildInputs = [ pkgs'.jq pkgs'.bashInteractive pkgs'.git ];
            } ''
            ROAM_TEST_REPO=${self.outPath} bash ${./tests}/run-all.sh || exit 1
            touch $out
          '';
        };
    in
    {
      homeConfigurations.x86_64-linux = mkHome "x86_64-linux";
      homeConfigurations.aarch64-linux = mkHome "aarch64-linux";

      formatter.x86_64-linux = (pkgsFor "x86_64-linux").unstable.nixpkgs-fmt;
      formatter.aarch64-linux = (pkgsFor "aarch64-linux").unstable.nixpkgs-fmt;

      checks.x86_64-linux = scriptChecks (pkgsFor "x86_64-linux").unstable;
      checks.aarch64-linux = scriptChecks (pkgsFor "aarch64-linux").unstable;
    };
}
