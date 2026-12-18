# User-level cache settings shared with bootstrap/linux.sh through meta.json.
{ lib, pkgs, ... }:

let
  meta = builtins.fromJSON (builtins.readFile ../meta.json);
in
{
  # HM 断言：生成 nix.conf 时必须指定 nix.package
  nix.package = pkgs.nix;

  nix.settings = {
    # bootstrap/linux.sh 曾把这一行写进用户级 nix.conf；HM 接管后需要保留。
    experimental-features = lib.mkForce [
      "nix-command"
      "flakes"
    ];

    # 受限公钥由 bootstrap 在 daemon 或单用户 Nix 配置中设置。
    substituters = lib.mkForce (lib.splitString " " meta.substituters);

    connect-timeout = 5;
    fallback = true;
  };
}
