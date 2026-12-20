{ self, pkgs }:
let
  home = self.homeConfigurations.${pkgs.stdenv.hostPlatform.system};
in
{
  input-method-defaults =
    let
      baseline = (home.extendModules {
        specialArgs.hostKey = "__input-method-check";
      }).config;
      configured = (home.extendModules {
        specialArgs.hostKey = "__input-method-check";
        modules = [ ../modules/input-method/home.nix ];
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
    assert pkgs.lib.hasInfix "DefaultIM=rime" (fcitxProfile configured);
    assert pkgs.lib.hasInfix "schema: double_pinyin_flypy" (rimePatch configured);
    assert pkgs.lib.hasInfix "ActiveByDefault=True" configured.xdg.configFile."fcitx5/config".text;
    pkgs.runCommand "input-method-defaults" { } ''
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
      selectionLib = import ./selection.nix;
      names = [ "dev" ];
      metadataModules = [
        selectionLib.metaModule
        { roam.selectedModules = names; }
      ];
      metadata = (pkgs.lib.evalModules { modules = metadataModules; }).config.roam.selectedModules;
      overridden = builtins.tryEval (
        (pkgs.lib.evalModules {
          modules = metadataModules ++ [{ roam.selectedModules = [ "media" ]; }];
        }).config.roam.selectedModules
      );
      outputMetadata = [
        self.homeConfigurations.x86_64-linux.config.roam.selectedModules
        self.homeConfigurations.aarch64-linux.config.roam.selectedModules
      ];
      # 独立于当前检出的选配，验证 HM 实际生成的迁移检查。
      guard = (home.extendModules {
        specialArgs.hostKey = "__migration-check";
      }).config.home.activation.checkRoamMigration;
    in
    assert metadata == names;
    assert !overridden.success;
    assert builtins.deepSeq outputMetadata true;
    assert builtins.elem "writeBoundary" guard.before;
    pkgs.runCommand "selection-metadata" { } ''
      cat > guard.sh <<'EOF'
      ${guard.data}
      EOF
      unset oldGenPath
      "$BASH" -eu guard.sh
      export oldGenPath="$PWD/previous"
      mkdir -p "$oldGenPath/home-path/bin"
      "$BASH" -eu guard.sh
      touch "$oldGenPath/home-path/bin/roam"
      chmod +x "$oldGenPath/home-path/bin/roam"
      if "$BASH" -eu guard.sh 2>hint; then exit 1; fi
      grep -Fq 'module migrate --dry-run' hint
      touch "$oldGenPath/nix-roam-scenarios-v1"
      "$BASH" -eu guard.sh
      touch $out
    '';

  shellcheck-scripts = pkgs.runCommand "shellcheck-scripts"
    {
      nativeBuildInputs = [ pkgs.shellcheck ];
    } ''
    cd ${self.outPath}
    # packages/roam.sh 另有 writeShellApplication 构建期门，此处重复纳入：
    # nix flake check 单独跑时也能拦住它（双重覆盖，非冗余失误）
    # .githooks/pre-push 无 .sh 后缀，显式列出
    shellcheck home/session-path.bash home/session-loader.bash modules/mnt/prepare.bash packages/roam.sh packages/roam/*.sh packages/roam-completion.bash tests/*.sh bootstrap/*.sh .githooks/pre-push || exit 1
    touch $out
  '';

  roam-unit-tests = pkgs.runCommand "roam-unit-tests"
    {
      # bashInteractive：沙箱 PATH 上的 bash 是 stdenv 的极简构建（无 progcomp，
      # compgen 不可用）；补全 harness 需要完整 bash（2026-09-28 沙箱实测发现）。
      # git：推送快照测试创建临时真仓库与 annotated tag，不依赖宿主检出状态。
      nativeBuildInputs = [ pkgs.jq pkgs.bashInteractive pkgs.git ];
    } ''
    ROAM_TEST_REPO=${self.outPath} bash ${../tests}/run-all.sh || exit 1
    touch $out
  '';
}
