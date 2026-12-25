{ config, inputs, lib, ... }:
let
  # 配置中使用的变量和函数
  width = 64; # 第二列的宽度, 可自由调整
  labelWidth = 22;
  leftColumnWidth = labelWidth + 4;
  valueMaxWidth = width - 2; # 留出 separator 空格与右边框间距
  esc = builtins.fromJSON ''"\u001b"'';
  line = lib.strings.replicate width "─";
  leftLine = lib.strings.replicate leftColumnWidth "─";
  forward = count: "${esc}[${builtins.toJSON count}C";
  backward = count: "${esc}[${builtins.toJSON count}D";
  padRight = text:
    let
      padding = labelWidth - lib.strings.stringLength text;
    in
    if padding > 0 then text + lib.strings.replicate padding " " else text;
  fitText = maxLen: text:
    if lib.strings.stringLength text <= maxLen then text
    else builtins.substring 0 (maxLen - 3) text + "...";
  mkTop = color: nameColor: name: {
    type = "custom";
    key = "{#${color}}╭${leftLine}┬${line}╮${backward (width + leftColumnWidth - 1)}{#keys}";
    "format" = "{#${nameColor}}${name} ";
  };
  mkEntry = color: name: type: {
    inherit type;
    key = "{#${color}}│ {icon}  ${padRight name}│${forward width}│${backward (width + 1)}{#keys}";
  };
  mkFoot = color: {
    type = "custom";
    key = "{#${color}}╰${leftLine}┴${line}╯";
  };
  selectedModules = config.roam.selectedModules;
  moduleCount = builtins.length selectedModules;
  modulesText =
    if moduleCount == 0 then "default (0 optional)"
    else fitText valueMaxWidth "${toString moduleCount}: ${lib.concatStringsSep ", " selectedModules}";
  releaseOf = input: "${input.lib.trivial.release} ${input.lib.trivial.codeName}";
  releaseText = fitText valueMaxWidth (
    "${releaseOf inputs.nixpkgs} (unstable)  |  "
    + "${releaseOf inputs.nixpkgs-stable} (stable)"
  );
  revOf = input: input.shortRev or "dirty";
  inputsText = fitText valueMaxWidth (
    "nixpkgs:${revOf inputs.nixpkgs}  "
    + "stable:${revOf inputs.nixpkgs-stable}  "
    + "hm:${revOf inputs.home-manager}  "
    + "nixvim:${revOf inputs.nixvim}"
  );
in
{
  programs = {
    fastfetch = {
      enable = true;
      settings = {
        "$schema" = "https://github.com/fastfetch-cli/fastfetch/raw/dev/doc/json_schema.json";
        logo = {
          type = "none";
        };
        display = {
          # 分隔符
          separator = " ";
          size = {
            # 使用 KB/MB/GB
            binaryPrefix = "si";
            # 显示小数位数
            ndigits = 1;
          };
          percent = {
            # 百分比显示模式
            type = 2;
          };
          bar = {
            # 已用部分字符
            char.elapsed = "■";
            # 未用部分字符
            char.total = " ";
          };
        };
        modules = [
          # 系统
          (mkTop "blue" "bright_blue" "System")
          (mkEntry "blue" "Operating System" "os")
          (mkEntry "blue" "Kernel" "kernel")
          (mkEntry "blue" "Packages" "packages")
          (mkEntry "blue" "Locale" "locale")
          (
            mkEntry "blue" "Operating System Age" "disk"
            // {
              keyIcon = "";
              folders = "/";
              format = "{create-time:10} [{days} days]";
            }
          )
          (mkFoot "blue")
          # 硬件
          (mkTop "cyan" "bright_cyan" "Hardware")
          (mkEntry "cyan" "Hostname" "host")
          (mkEntry "cyan" "Chassis" "chassis")
          (mkEntry "cyan" "Processor" "cpu" // { showPeCoreCount = true; })
          (mkEntry "cyan" "Graphics Processor" "gpu")
          (mkEntry "cyan" "Memory" "memory")
          (mkEntry "cyan" "Disk" "disk")
          (mkEntry "cyan" "Swap" "swap")
          (mkEntry "cyan" "Sound" "sound")
          (mkEntry "cyan" "Battery" "battery")
          (mkEntry "cyan" "Power Adapter" "poweradapter")
          (mkEntry "cyan" "Display" "display")
          (mkEntry "cyan" "Brightness" "brightness")
          (mkEntry "cyan" "Bluetooth" "bluetooth")
          (mkEntry "cyan" "Gamepad" "gamepad")
          (mkFoot "cyan")
          # 终端
          (mkTop "yellow" "bright_yellow" "Terminal")
          (mkEntry "yellow" "Shell" "shell")
          (mkEntry "yellow" "Terminal" "terminal")
          (mkEntry "yellow" "Editor" "editor")
          (mkEntry "yellow" "Terminal Theme" "terminaltheme")
          (mkEntry "yellow" "Terminal Font" "terminalfont")
          (mkFoot "yellow")
          # 桌面
          (mkTop "green" "bright_green" "Desktop")
          (mkEntry "green" "Graphics Driver" "gpu" // { format = "{driver}"; })
          (mkEntry "green" "Login Manager" "lm")
          (mkEntry "green" "Desktop Environment" "de")
          (mkEntry "green" "Window Manager" "wm")
          (mkEntry "green" "Desktop Theme" "theme")
          (mkEntry "green" "Window Manager Theme" "wmtheme")
          (mkEntry "green" "Icons" "icons")
          (mkEntry "green" "Cursor" "cursor")
          (mkEntry "green" "Wallpaper" "wallpaper")
          (mkFoot "green")
          # 状态
          (mkTop "magenta" "bright_magenta" "Status")
          (mkEntry "magenta" "Uptime" "uptime")
          (mkEntry "magenta" "Users" "users" // { myselfOnly = true; })
          (mkEntry "magenta" "Media Session" "media")
          (mkEntry "magenta" "Wireless Network" "wifi" // { format = "{ssid}"; })
          (mkEntry "magenta" "Local IP Address" "localip")
          (
            # 内置 publicip 仅支持明文 http 且无回退, 在被劫持/重定向的网络上必然失败;
            # 改用 curl 多级回退兼顾国内外, -m 1 逐级封顶, -f 避免把错误页当成 IP 显示
            mkEntry "magenta" "Public IP Address" "command"
            // {
              keyIcon = "󰩠";
              text = "curl -fs -m 1 http://ip.3322.net || curl -fs -m 1 http://members.3322.org/dyndns/getip || curl -fs -m 1 https://api.ipify.org";
            }
          )
          (
            # IP 地理定位: ipip 中文地名为主 (国内实测最快), ipwho/ipinfo 英文回退
            # jq 取自共享 CLI 列表 (cli-dev.nix, 四个安装位都有); 其 -e 在空输入/无输出时
            # 退出非零, 保证 curl 失败后 || 回退能触发 —— sh 管道无 pipefail, 不能只靠 curl -f
            mkEntry "magenta" "Location" "command"
            // {
              keyIcon = "󰍎";
              text = "curl -fs -m 2 https://myip.ipip.net/json | jq -re '.data.location // [] | map(select(length > 0)) | if length > 0 then join(\" \") else null end' || curl -fs -m 2 https://ipwho.is | jq -re '[.country, .region, .city] | map(select(.!=null)) | join(\" \")' || curl -fs -m 2 https://ipinfo.io/json | jq -re '[.country, .region, .city] | map(select(.!=null)) | join(\" \")'";
            }
          )
          (mkFoot "magenta")
          # Nix（纯本地只读摘要：不触发 nix eval、不探测网络、不访问挂载点）
          (mkTop "#5277c3" "#7ebae4" "Nix")
          (
            mkEntry "#5277c3" "Nix Version" "command"
            // {
              keyIcon = "";
              text = ''
                v=$(nix --version 2>/dev/null) || exit 1
                v=''${v#nix (Nix) }
                if [ -S /nix/var/nix/daemon-socket/socket ]; then m=multi-user; else m=single-user; fi
                printf '%s (%s)\n' "$v" "$m"
              '';
            }
          )
          (
            mkEntry "#5277c3" "Nixpkgs Release" "custom"
            // {
              keyIcon = "";
              format = releaseText;
            }
          )
          (
            mkEntry "#5277c3" "HM Generation" "command"
            // {
              keyIcon = "󰦛";
              text = ''
                state=''${XDG_STATE_HOME:-$HOME/.local/state}
                p=$state/nix/profiles
                [ -L "$p/home-manager" ] || exit 1
                cur=$(readlink "$p/home-manager") || exit 1
                id=''${cur#home-manager-}
                id=''${id%-link}
                d=$(stat -c %y "$p/$cur" 2>/dev/null | cut -c1-16)
                n=0
                for f in "$p"/home-manager-*-link; do [ -L "$f" ] && n=$((n + 1)); done
                extra=""
                g=$state/home-manager/gcroots/current-home
                if [ -L "$g" ]; then
                  a=$(readlink -f "$g" 2>/dev/null)
                  b=$(readlink -f "$p/home-manager" 2>/dev/null)
                  [ "$a" = "$b" ] || extra=", mismatch"
                fi
                printf 'id %s (%s) [%s gens%s]\n' "$id" "$d" "$n" "$extra"
              '';
            }
          )
          (
            mkEntry "#5277c3" "Store Disk" "command"
            // {
              keyIcon = "󰋊";
              text = ''df -Ph /nix 2>/dev/null | awk 'NR==2{printf "%s / %s (%s free, %s)\n", $3, $2, $4, $5}' '';
            }
          )
          (
            mkEntry "#5277c3" "Modules" "custom"
            // {
              keyIcon = "󰏗";
              format = modulesText;
            }
          )
          (
            mkEntry "#5277c3" "Flake Inputs" "custom"
            // {
              keyIcon = "󰊢";
              format = inputsText;
            }
          )
          (mkFoot "#5277c3")
        ];
      };
    };
  };
}
