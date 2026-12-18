{ pkgs-stable, ... }:
let
  sdk = import ./sdk.nix { inherit pkgs-stable; };
in
{
  home.sessionVariables.ANDROID_HOME = "${sdk}/share/android-sdk";
  home.packages = [
    # 设备调试：adb / fastboot
    pkgs-stable.android-tools

    # 命令行构建：JDK 21 + Gradle（AGP 8.x 需 JDK 17+；项目自带 gradlew 亦可用）
    pkgs-stable.openjdk
    pkgs-stable.gradle

    # IDE（GUI，standalone 经 WSLg 显示；闭包 ~2GB）
    pkgs-stable.android-studio

    sdk
  ];
}
