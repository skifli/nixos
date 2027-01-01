{
  commonHostVars,
  lib,
  pkgs,
  protectedCloseApps ? [ ],
  terminal ? "ghostty",
  username,
  ...
}:
let
  programs = {
    compositor = "niri";
    desktop-shell = "wayle";
    display-server = "wayland";
    killer = "earlyoom";
    login-manager = "";

    browsers = [
      "zen-beta"
    ];
    editor = "hx";
    explorer-tui = "yazi";
    explorer-gui = "dolphin";
    idler = "swayidle";
    keyboard = "kanata";
    launcher = "vicinae";
    network-mounts = "nfs";
    nightlight = "sunsetr";
    pager = "ov";
    partition-manager = "kde";
    prompt = "starship";
    remote-desktop = "vnc";
    screen-recorder = "gpu-screen-recorder";
    system-monitor = "missioncenter";
    inherit terminal;
    terminal-shell = "zsh";
    visual = "zeditor";
    vpn = "tailscale";

    other = [
      "anki"
      "atuin"
      "aw"
      "default-bluetooth-sink"
      "fuzzel"
      "kde-connect"
      "lumine-capture"
      "nix-direnv"
      "nix-index-database"
      "nix-your-shell"
      "ntfy-notifications"
      "phone-control"
      "opencode"
      "styles"
      "typst"
      "waynav"
      "wayscriber"
      "wl-clip-persist"
      "wayshowkey"
      "ydotool"
    ];
  };

  protectedCloseGuard = lib.concatMapStringsSep "\n" (app: ''
    if [ "$app_id" = ${lib.escapeShellArg app.appId} ]${
      lib.optionalString (
        app ? breakWindowTitlePrefix
      ) " && [[ \"$title\" == ${lib.escapeShellArg app.breakWindowTitlePrefix}* ]]"
    }; then
      ${pkgs.libnotify}/bin/notify-send -e -t 5000 -a ${lib.escapeShellArg app.name} -i "$HOME/.local/share/misc/${app.icon}" -u low ${lib.escapeShellArg "${app.name} is still active"} ${lib.escapeShellArg app.message}
      exit 0
    fi
  '') protectedCloseApps;
  protectedCloseCheck = lib.optionalString (protectedCloseApps != [ ]) ''
    app_id=$(printf '%s' "$focused" | ${pkgs.jq}/bin/jq -r '.app_id // empty')
    title=$(printf '%s' "$focused" | ${pkgs.jq}/bin/jq -r '.title // empty')
    ${protectedCloseGuard}
  '';

  # Apply per-output wallpaper crops when present, falling back to the shared
  # wallpaper links. Retries while awww-daemon starts and discovers outputs.
  awwwApply = pkgs.writeShellScript "awww-apply-wallpapers" ''
    set -u
    namespace="$1"

    query=(${pkgs.awww}/bin/awww query -j)
    if [[ "$namespace" == overview ]]; then
      query+=("--namespace" "overview")
    fi

    for _ in {1..50}; do
      count=0
      ok=1
      while IFS= read -r out; do
        [[ -n "$out" ]] || continue
        count=$((count + 1))
        if [[ "$namespace" == overview ]]; then
          img="$HOME/.local/share/wallpaper-blurred-$out"
          [[ -f "$img" ]] || img="$HOME/.local/share/wallpaper-blurred"
          ${pkgs.awww}/bin/awww img --namespace overview -o "$out" "$img" 2>/dev/null || ok=0
        else
          img="$HOME/.local/share/wallpaper-$out"
          [[ -f "$img" ]] || img="$HOME/.local/share/wallpaper"
          ${pkgs.awww}/bin/awww img -o "$out" "$img" 2>/dev/null || ok=0
        fi
      done < <("''${query[@]}" 2>/dev/null | ${pkgs.jq}/bin/jq -r '.[][].name' 2>/dev/null)
      if (( count > 0 && ok == 1 )); then
        exit 0
      fi
      sleep 0.1
    done
    exit 0
  '';
in
{
  inherit programs protectedCloseApps;

  # Generate a common wallpaper's blurred counterpart with this
  # command from the repo root:
  #   magick users/common/assets/wallpapers/{x} -blur 0x20 users/common/assets/wallpapers/{x}-blurred
  wallpaper = "ENCORE.jpg";

  # NFS-backed shared state: todo.json, task-scheduler, etc.
  # Both hosts see the same list since it's shared across users too.
  sharedStateDir = "/mnt/pifi-data/remote-storage/custom-scripts";

  networkMounts = {
    nfsShares = [
      {
        mountPoint = "/mnt/pifi";
        server = "pifi";
        remotePath = "/home/pili";
      }
      {
        mountPoint = "/mnt/pifi-data";
        server = "pifi";
        remotePath = "/data";
      }
      {
        mountPoint = "/mnt/pifi-media";
        server = "pifi";
        remotePath = "/media";
      }
      {
        mountPoint = "/mnt/pistor";
        server = "pistor";
        remotePath = "/home/castor";
        # Pistor's Wi-Fi upload path did best with 256 KiB RPCs and
        # nconnect=4; attribute/time caching cuts metadata round trips.
        options = [
          "rsize=262144"
          "wsize=262144"
          "nconnect=4"
          "actimeo=30"
          "noatime"
        ];
      }
      {
        mountPoint = "/mnt/pistor-archive";
        server = "pistor";
        remotePath = "/archive";
        options = [
          "rsize=262144"
          "wsize=262144"
          "nconnect=4"
          "actimeo=30"
          "noatime"
        ];
      }
      {
        # Manually mounted and unmounted by pifi-private-open/close.
        mountPoint = "/mnt/pifi-private";
        server = "pifi";
        remotePath = "/private";
        manual = true;
      }
      {
        # Manually mounted and unmounted by pifi-private-open/close.
        mountPoint = "/mnt/pifi-private-secondary";
        server = "pifi";
        remotePath = "/private-secondary";
        manual = true;
      }
    ];
  };

  niri = {
    binds = {
      "Mod+Alt+Shift+P" = {
        _props = {
          hotkey-overlay-title = "Open or close a Pifi private vault";
        };
        spawn = [
          "pifi-private-menu"
          terminal
        ];
      };
      "Mod+Shift+O" = {
        _props = {
          hotkey-overlay-title = "Control phone";
          allow-inhibiting = false;
        };
        spawn = [ "phone-control" ];
      };
      "Mod+Alt+Shift+T" = {
        _props = {
          hotkey-overlay-title = "Open Little Zen";
        };
        spawn = [ "zen-little-window" ];
      };
    };

    window-rules = [
      # Open maximised train
      {
        match._props.title._raw = ''r#"(?i)anytype"#'';
        open-maximized = true;
      }
      {
        match._props.app-id._raw = ''r#"(?i)ferdium"#'';
        open-maximized = true;
      }
      {
        match._props.app-id._raw = ''r#"(?i)org\.gnome\.Evince"#'';
        open-maximized = true;
      }
      {
        match._props.app-id._raw = ''r#"(?i)com\.wayle\.settings"#'';
        open-maximized = true;
      }
      # Blur comes from ze add-on
      {
        match._props.app-id._raw = ''r#"(?i)anki"#'';
        open-maximized = true;
        background-effect.blur = true;
      }
      {
        # Maximise (in here and not users/programs/compositor/niri/window-rules.nix due to it being zeditor in the file path but that not matching the app-id)
        match._props.app-id._raw = ''r#"(?i)dev\.zed\.Zed"#'';
        open-maximized = true;
      }
      {
        # TigerVNC's title changes between connections; its app ID is stable.
        match._props.app-id._raw = ''r#"(?i)^Vncviewer$"#'';
        open-maximized = true;
        open-focused = true;

        # Properties that apply once upon window opening.
        default-column-width = {
          proportion = 1.0;
        };
        default-window-height = {
          proportion = 1.0;
        };
      }
      {
        # Keep the scrcpy phone-control window compact and out of the main layout.
        match._props = {
          app-id._raw = ''r#"(?i)^\.scrcpy-wrapped$"#'';
          title._raw = ''r#"^Phone$"#'';
        };
        open-floating = true;
        default-window-height = {
          proportion = 0.75;
        };
      }

      # Other
      {
        match._props.app-id._raw = ''r#"(?i)anki"#'';
        match._props.title._raw = ''r#"(?i)Study Deck"#'';
        open-floating = true;
        default-column-width = {
          proportion = 0.65;
        };
        default-window-height = {
          proportion = 0.65;
        };
      }
      {
        # Zen Settings: floating and centred, a little smaller than a
        # maximised browser window. Match only the standalone Settings window
        # (title "Settings"); the main browser tab "Settings — Zen Browser"
        # must stay tiled, otherwise Niri clips and rounds the full window.
        match._props = {
          app-id._raw = ''r#"(?i)zen-beta"#'';
          title._raw = ''r#"(?i)^(zen-beta:\s*)?Settings$"#'';
        };
        open-floating = true;
        open-focused = true;
        open-maximized = false;
        clip-to-geometry = true;
        geometry-corner-radius = 10;
        default-column-width = {
          proportion = 0.55;
        };
        default-window-height = {
          proportion = 0.75;
        };
      }
      {
        # Vicinae Settings: floating and centred like Zen Settings. Match only
        # the standalone "Vicinae Settings" window, not the main launcher.
        match._props = {
          app-id._raw = ''r#"(?i)^vicinae$"#'';
          title._raw = ''r#"(?i)^Vicinae Settings$"#'';
        };
        open-floating = true;
        open-focused = true;
        open-maximized = false;
        clip-to-geometry = true;
        geometry-corner-radius = 10;
        default-column-width = {
          proportion = 0.55;
        };
        default-window-height = {
          proportion = 0.75;
        };
      }
      {
        # Little Zen matches this rule at initial map (both the URL-bar-only
        # popup and the page-mode window start with a title ending in
        # "Little Zen"). Open page-mode bottom-right; the little-zen hook moves
        # both onto the caller's workspace, centres the URL-bar-only popup and
        # keeps the page-mode window bottom-right on that workspace.
        match._props = {
          app-id._raw = ''r#"(?i)zen-beta"#'';
          title._raw = ''r#"(?i)Little Zen$"#'';
        };
        open-floating = true;
        open-focused = true;
        open-maximized = false;
        # prefer-no-csd makes Niri tell windows they are tiled. GTK then waits
        # for a compositor configure before applying a content-driven resize,
        # which Niri does not send when Little Zen's min/max size hints change
        # (Zen issue #16878). Keep this floating popup out of the tiled state.
        tiled-state = false;
        clip-to-geometry = true;
        geometry-corner-radius = 10;
        default-column-width = { };
        default-window-height = { };
      }
    ];
  };

  git = {
    enabled = true;
    name = "skifli";
    email = "121291719+skifli@users.noreply.github.com";
  };

  scroll-cooldown-ms = 80;

  # App names whose notifications still pop up during Do Not Disturb.
  # Safe Eyes uses "safeeyes" as its libnotify app name for pre-break warnings.
  dndAllowlist = [ "safeeyes" ];

  zsh = {
    shellGlobalAliases = {
      G = "| grep";
      UUID = "$(uuidgen | tr -d \\n)";
    };
  };

  kdeConnectExcluded = [
    "lenovo-a2016a40"
  ];

  # Shared translucency for terminal backgrounds/terminal UIs and Niri windows.
  # The light theme needs a lower alpha because its white background looks much
  # more opaque than the dark theme's near-black background at the same value.
  opacity = {
    light = 0.7;
    dark = 0.85;
  };

  # Wayle supervises the child of sh -c. Replace that shell so a config reload
  # also closes the watcher's socket/file descriptors.
  wayleWatch =
    let
      lua = pkgs.luajit.withPackages (ps: [
        ps.lgi
        ps.lua-cjson
        ps.luasocket
      ]);
      typelibs = "${lib.getLib pkgs.glib}/lib/girepository-1.0";
      watcher = ../programs/desktop-shell/wayle-watch.lua;
    in
    args: "GI_TYPELIB_PATH=${typelibs} exec ${lib.getExe lua} ${watcher} ${args}";

  # Wait for the settings portal to publish GTK's base font before Wayle starts.
  # GTK's base font (the portal's org.gnome.desktop.interface font-name) sets
  # the root rem size Wayle's CSS is built on; Wayle's general.font-sans only
  # changes the widget font family, not this size basis. Without this wait, a
  # portal start race leaves GTK4 on its 11pt fallback instead of the configured
  # size, making every Wayle rem-based size drift.
  wayleWaitForSettingsPortal = pkgs.writeShellScript "wayle-wait-for-settings-portal" ''
    set -u

    expected=${lib.escapeShellArg "${commonHostVars.fonts.sansSerif.name} ${toString commonHostVars.fonts.sizes.applications}"}
    gdbus=${lib.getExe' pkgs.glib "gdbus"}
    grep=${lib.getExe' pkgs.gnugrep "grep"}
    sleep=${lib.getExe' pkgs.coreutils "sleep"}
    timeout=${lib.getExe' pkgs.coreutils "timeout"}

    for _ in {1..30}; do
      if "$timeout" 0.25 "$gdbus" call --session \
          --dest org.freedesktop.portal.Desktop \
          --object-path /org/freedesktop/portal/desktop \
          --method org.freedesktop.portal.Settings.Read \
          org.gnome.desktop.interface font-name 2>/dev/null \
          | "$grep" -Fq -- "$expected"; then
        exit 0
      fi
      "$sleep" 0.1
    done

    echo "wayle: settings portal did not report GTK font '$expected'; starting anyway" >&2
  '';

  stylixTargetsWhitelist = with programs; [
    "helix"
    "zed"
    explorer-tui
    launcher
    prompt

    "lazygit"
    "btop"
    "mpv"
    "fzf"
    "bat"
    "vivid"
    "swaylock"
    "nixos-icons"
  ];

  sessionVariables = {
    # Restrict CI status scans to these organisations (comma-separated).
    # Unset would scan all orgs the account belongs to.
    CI_STATUS_ORGS = "exeme-project,warp-racing,NixOnFyde,STOGS-CSS,encore-sr";

    # All CI notifications are muted for these automation workflows
    # (comma-separated, read by ci-status-wayle.sh), including starts.
    CI_STATUS_MUTE_WORKFLOWS = lib.concatStringsSep "," [
      "Dependabot Updates"
      "Mark stale issues and pull requests"
      "Dependency Graph"
      "Dependency Review"
      "Copilot cloud agent"
      "pages-build-deployment"
      "Deploy static content to Pages"
      "Nix sources: check GitHub releases"
      "Scorecard supply-chain security"
      "CodeQL"
    ];
  };

  systemdServices = {
    todo-checker = {
      Unit = {
        Description = "Check for due todo reminders";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
        X-SwitchMethod = "keep-old";
      };

      Service = {
        Type = "oneshot";
        ExecStart = "/home/${username}/.local/bin/todo.sh --check";
      };
    };

    todo-startup = {
      Unit = {
        Description = "Check and show startup todo reminders";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
        X-SwitchMethod = "keep-old";
      };
      Service = {
        Type = "oneshot";
        RemainAfterExit = true;
        Environment = "STORAGE_GRACE_SECONDS=30";
        ExecStart = "/home/${username}/.local/bin/todo.sh --startup";
        ExecStartPre = "${pkgs.coreutils}/bin/sleep 10";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

    niri-streamer = {
      Unit = {
        Description = "Niri event streamer";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Service = {
        Type = "simple";
        ExecStart = "/home/${username}/.local/bin/niri-streamer.sh";
        Restart = "always";
        RestartSec = "2s";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

    task-receiver = {
      Unit = {
        Description = "Task scheduler receiver daemon";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Service = {
        Type = "simple";
        ExecStart = "/home/${username}/.local/bin/task-receiver.sh";
        Restart = "always";
        RestartSec = "2s";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

    # Systemd services managing the main and overview wallpaper daemons
    awww-main = {
      Unit = {
        Description = "awww wallpaper daemon (default namespace)";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Service = {
        Type = "simple";
        ExecStart = "${pkgs.awww}/bin/awww-daemon";
        ExecStartPost = "${awwwApply} main";
        Restart = "on-failure";
        RestartSec = "2s";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

    awww-overview = {
      Unit = {
        Description = "awww wallpaper daemon (overview blurred namespace)";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Service = {
        Type = "simple";
        ExecStart = "${pkgs.awww}/bin/awww-daemon --namespace overview";
        ExecStartPost = "${awwwApply} overview";
        Restart = "on-failure";
        RestartSec = "2s";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

    # Minimal GNOME settings daemon plugins for GTK3 live theme reload.
    # gsd-color watches the portal/dconf for color-scheme changes and
    # broadcasts them; gsd-xsettings exports XSETTINGS (Net/ThemeName, etc.)
    # so GTK3 apps pick up the new theme without restart.
    gsd-color = {
      Unit = {
        Description = "GNOME Settings Daemon - Color plugin";
        PartOf = [ "graphical-session.target" ];
        After = [
          "graphical-session.target"
          "xdg-desktop-portal.service"
        ];
        Wants = [ "xdg-desktop-portal.service" ];
      };
      Service = {
        Type = "simple";
        ExecStart = "${pkgs.gnome-settings-daemon}/libexec/gsd-color";
        Restart = "on-failure";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

    # gsd-xsettings disabled: crashes on Wayland (SEGV + "only one xsettings manager").
    # KDE already runs its own xsettings manager. gsd-color is sufficient for
    # GTK3 theme propagation on Wayland via the portal/dconf.
    # gsd-xsettings = {
    #   Unit = {
    #     Description = "GNOME Settings Daemon - XSettings plugin";
    #     After = [ "xdg-desktop-portal.service" ];
    #     Wants = [ "xdg-desktop-portal.service" ];
    #   };
    #   Service = {
    #     Type = "simple";
    #     ExecStart = "${pkgs.gnome-settings-daemon}/libexec/gsd-xsettings";
    #     Restart = "on-failure";
    #   };
    #   Install.WantedBy = [ "graphical-session.target" ];
    # };
  };

  systemdTimers = {
    todo-checker = {
      Unit = {
        Description = "Timer for todo reminder checker";
        X-SwitchMethod = "keep-old";
      };
      Timer = {
        OnBootSec = "1m";
        OnUnitActiveSec = "1m";
      };
      Install.WantedBy = [ "timers.target" ];
    };
  };

  historyBlockers = {
    exact = [
      "cd"
      "cd .."
      "cd -"
      "cd ~"
      ".."
      "..."
      "pwd"
      "popd"
      "dirs"
      "z"
      "zi"

      "ls"
      "l"
      "ll"
      "la"
      "eza"
      "tree"

      "c"
      "clear"
      "cls"
      "reset"
      "exit"
      "logout"
      "q"
      "fg"
      "bg"
      "jobs"

      "top"
      "htop"
      "btop"
      "iotop"
      "fastfetch"
      "neofetch"
      "uptime"
      "date"
      "cal"
      "whoami"
      "hostname"
      "uname -a"

      "git status"
      "git s"
      "gs"
      "git diff"
      "git d"
      "gd"
      "git branch"
      "git branch -a"
      "git log --oneline"
      "git log"
      "gl"
      "git stash list"

      "y"
      "f"
      "rgr"
      "blammo"
      "zngp"
      "zngs"
      "zngu"
      "nhdry"
      "nhtest"
      "nhdiff"
      "ov"
    ];

    prefixes = [
      "copyl"
      "secret-tool"
      "agenix"
      "gh auth"
      "bw"
      "pass"
      "ssh-add"
      "which"
      "where"
      "type"
      "man"
      "tldr"
      "less"
      "more"
      "pushd"
      "ov"
      "eza"
    ];

    sensitiveKeywords = [
      "TOKEN"
      "KEY"
      "SECRET"
      "PAT"
      "PASSWORD"
      "AUTH"
    ];
  };

  shellScripts = {
    "close-window-safely" = ''
      focused=$(niri msg -j focused-window 2>/dev/null || true)
      ${protectedCloseCheck}
      niri msg action close-window
    '';
    "killclick" = ''
      picked=$(niri msg pick-window 2>/dev/null || true)
      pid=$(printf '%s\n' "$picked" | ${pkgs.gnused}/bin/sed -n 's/.*PID: *\([0-9][0-9]*\).*/\1/p' | ${pkgs.coreutils}/bin/tail -n 1)
      [ -n "$pid" ] || exit 0
      case "$pid" in *[!0-9]*) exit 0 ;; esac
      ${lib.optionalString (protectedCloseApps != [ ]) ''
        focused=$(niri msg -j windows | ${pkgs.jq}/bin/jq -c --argjson pid "$pid" '[.[] | select(.pid == $pid)][0] // {}')
        ${protectedCloseCheck}
      ''}
      kill -9 "$pid"
    '';
    "killcurrent" = ''
      focused=$(niri msg -j focused-window 2>/dev/null || true)
      pid=$(printf '%s' "$focused" | ${pkgs.jq}/bin/jq -r '.pid // empty')
      ${protectedCloseCheck}
      [ -n "$pid" ] || exit 0
      case "$pid" in *[!0-9]*) exit 0 ;; esac
      kill -9 "$pid"
    '';
    "qrscan" = ''
      selected_area=$(${pkgs.slurp}/bin/slurp)

      if [ -n "$selected_area" ]; then
        if ${pkgs.grim}/bin/grim -g "$selected_area" - | ${pkgs.zbar}/bin/zbarimg --raw - > /tmp/qr_result.txt 2>/dev/null; then
          ${pkgs.wl-clipboard}/bin/wl-copy < /tmp/qr_result.txt
          ${pkgs.libnotify}/bin/notify-send -e -a ZBar -i "$HOME/.local/share/misc/zbar.200.png" -u low -t 2500 -e "QR Code Captured" "$(cat /tmp/qr_result.txt)"
        else
          ${pkgs.libnotify}/bin/notify-send -e -a ZBar  -i "$HOME/.local/share/misc/zbar.200.png" -u normal -t 2500 -e "QR Code Failed" "No valid QR code found in selection."
        fi

        rm -f /tmp/qr_result.txt
      fi
    '';
    "qrcreate" = ''
      input=$(${pkgs.fuzzel}/bin/fuzzel --dmenu --lines=0 --width=40 \
        --font="${commonHostVars.fonts.sansSerif.name}:size=14" \
        --prompt="QR Code Data: " \
        --background-color=1e1e2eff \
        --text-color=cdd6f4ff \
        --input-color=cdd6f4ff \
        --horizontal-pad=12 \
        --border-radius=10)

      [ -n "$input" ] && ${pkgs.qrencode}/bin/qrencode -o - "$input" | ${pkgs.wl-clipboard}/bin/wl-copy -t image/png && ${pkgs.libnotify}/bin/notify-send -a "QR Gen" -u low -t 2000 "QR Code Generated" "Image copied to clipboard"
    '';

    "copyl" = builtins.readFile ./scripts/copyl.sh;
    "pifi-private-open" = builtins.readFile ./scripts/pifi-private-open.sh;
    "pifi-private-close" = builtins.readFile ./scripts/pifi-private-close.sh;
    "pifi-private-menu" = builtins.readFile ./scripts/pifi-private-menu.sh;
    "schedule" = builtins.readFile ./scripts/schedule.sh;
    "smart-rebuild" = builtins.readFile ./scripts/smart-rebuild.sh;
    "toggle-dnd" = builtins.readFile ./scripts/toggle-dnd.sh;

    "is-workspace-focused" =
      "niri msg focused-output | grep -q \"$1\" && niri msg workspaces | grep -A 10 \"$1\" | grep \"^\\s*\\*\" | grep -q \" $2 \"";
    "zen-little-window" = ''
      CALLER_CONTEXT="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/niri-little-zen-caller.json"

      find_zen_window() {
        niri msg --json windows 2>/dev/null | ${pkgs.jq}/bin/jq -r '
          [.[]
           | select(((.app_id // "") | ascii_downcase) == "zen-beta")
           | select(((.title // "") | test("little zen$"; "i")) | not)
           | select(((.title // "") | test("^(zen-beta: )?settings$"; "i")) | not)
           | select(.is_focused == true)]
          + [.[]
             | select(((.app_id // "") | ascii_downcase) == "zen-beta")
             | select(((.title // "") | test("little zen$"; "i")) | not)
             | select(((.title // "") | test("^(zen-beta: )?settings$"; "i")) | not)]
          | .[0].id // empty
        '
      }

      capture_caller_context() {
        local windows workspaces
        windows=$(niri msg --json windows 2>/dev/null) || windows="[]"
        workspaces=$(niri msg --json workspaces 2>/dev/null) || workspaces="[]"
        ${pkgs.jq}/bin/jq -cn --argjson windows "$windows" --argjson workspaces "$workspaces" '
          ([$windows[] | select(.is_focused == true)][0]) as $focused
          | ([$workspaces[] | select(.id == ($focused.workspace_id // null))][0]
             // [$workspaces[] | select(.is_focused == true)][0]
             // [$workspaces[] | select(.is_active == true)][0]) as $ws
          | {
              window_id: ($focused.id // null),
              workspace_id: ($ws.id // null),
              workspace_idx: ($ws.idx // null),
              workspace_name: ($ws.name // null),
              output: ($ws.output // null)
            }
        ' 2>/dev/null
      }

      caller_json=$(capture_caller_context)

      window_id=$(find_zen_window)
      if [ -z "$window_id" ]; then
        niri msg action spawn -- zen-beta
        for _ in $(${pkgs.coreutils}/bin/seq 1 100); do
          ${pkgs.coreutils}/bin/sleep 0.1
          window_id=$(find_zen_window)
          [ -n "$window_id" ] && break
        done
      fi

      if [ -n "$window_id" ]; then
        if [ -n "$caller_json" ]; then
          tmp_context="$CALLER_CONTEXT.tmp.$$"
          printf '%s\n' "$caller_json" > "$tmp_context" &&
            ${pkgs.coreutils}/bin/mv -f "$tmp_context" "$CALLER_CONTEXT"
        fi
        niri msg action focus-window --id "$window_id"
        ${pkgs.coreutils}/bin/sleep 0.2
        if ! ${pkgs.wtype}/bin/wtype -M alt -k l -m alt; then
          ${pkgs.coreutils}/bin/rm -f "$CALLER_CONTEXT" 2>/dev/null || true
          exit 1
        fi
      fi
    '';
  };
}
