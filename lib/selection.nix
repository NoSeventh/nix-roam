# Git snapshots have no local files. path:./. includes the full machine selection.
let
  registry = builtins.fromJSON (builtins.readFile ../modules/registry.json);
  known = map (m: m.name) registry.modules;
in
{
  forHost = key:
    let
      file = ../local.${key}.json;
      local = if builtins.pathExists file then builtins.fromJSON (builtins.readFile file) else { modules = [ ]; };
      names =
        if (local.layout or "scenarios-v1") != "scenarios-v1" then
          throw "local.${key}.json 的 layout 未知"
        else if (local.host or key) != key then
          throw "local.${key}.json 的 host 与输出 ${key} 不符"
        else if !(builtins.isList local.modules && builtins.all builtins.isString local.modules) then
          throw "local.${key}.json 的 modules 必须是模块名数组"
        else
          local.modules;
      pick = name:
        if builtins.elem name known then
          ../modules/${name}/home.nix
        else
          throw "模块 ${name} 不在注册表 modules/registry.json（roam module list 查看）";
    in
    assert registry.version == 2;
    {
      inherit names;
      migrated = local ? layout;
      files = map pick names;
    };

  metaModule = { lib, ... }: {
    options.roam.selectedModules = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      readOnly = true;
      description = "Linux Home Manager 当前启用的模块";
    };
  };
}
