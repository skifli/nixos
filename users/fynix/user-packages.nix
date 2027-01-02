{
  inputs,
  hostVars,
  lib,
  userVars,
  pkgs,
  pkgsUnstable,
  ...
}:
let
  # Mirrors fyde-nix's wayle-wait-socket; kept here because ExecStartPre below
  # has to replace it wholesale (see comment there).
  waitForWaylandSocket = pkgs.writeShellScript "wayle-wait-socket" ''
    socket="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/''${WAYLAND_DISPLAY:-wayland-0}"
    for _ in $(seq 1 200); do
      if [ -S "$socket" ]; then
        # Socket file exists; give the compositor a bit to start
        # listening before wayle connects.
        sleep 0.2
        exit 0
      fi
      sleep 0.1
    done
    echo "wayle: wayland socket $socket not available after 20s" >&2
    exit 1
  '';

  shell-preload = pkgs.writeShellScript "shell-preload" ''
    set -u
    zsh_bin="$1"

    ${pkgs.coreutils}/bin/dd if="$zsh_bin" of=/dev/null bs=1M status=none 2>/dev/null

    for lib in $(${pkgs.glibc.bin}/bin/ldd "$zsh_bin" 2>/dev/null | ${pkgs.gawk}/bin/awk '/=>/ && /nix\/store/ {print $3}'); do
      [ -f "$lib" ] && ${pkgs.coreutils}/bin/dd if="$lib" of=/dev/null bs=1M status=none 2>/dev/null
    done
  '';

  stylusTouchPython = pkgs.python3.withPackages (pythonPackages: [ pythonPackages.evdev ]);
in
{
  # Stable symlink for the arbitration daemon's uinput clone so the gesture
  # supervisor can find it without scanning every input device each tick.
  services.udev.extraRules = ''
    KERNEL=="event*", SUBSYSTEM=="input", ATTRS{name}=="himax-touchscreen-arbitrated", SYMLINK+="input/himax-touchscreen-arbitrated"
  '';

  home-manager.sharedModules = [
    inputs.fyde-nix.homeManagerModules.wayle
    inputs.fyde-nix.homeManagerModules.swayidle
  ];

  home-manager.users.${userVars.username} = {
    # Older fyde-nix inputs only support one-shot status commands.
    imports = [
      (
        { options, ... }:
        {
          fydetabShell.wayle.autoRotate =
            if options.fydetabShell.wayle.autoRotate ? watchCommand then
              { watchCommand = userVars.wayleWatch "user niri-rotate.service"; }
            else
              {
                statusCommand = ''systemctl --user is-active --quiet niri-rotate && printf '{"state":"On"}' || printf '{"state":"Off"}' '';
              };
        }
      )
    ];

    services.wayle.settings = {
      # We use custom one cus Niri mhm
      wallpaper.engine-enabled = lib.mkForce false;

      bar.scale = lib.mkForce 0.75;

      modules.niri-workspaces = {
        min-workspace-count = 9;
        hide-trailing-empty = false;
        workspace-padding = 0.6;
      };

      modules.custom = lib.mkAfter (
        [
          {
            id = "stylus-touch";
            mode = "watch";
            restart-policy = "on-exit";
            command = userVars.wayleWatch "user stylus-touch-arbitration.service";
            left-click = ''
              if systemctl --user is-active --quiet stylus-touch-arbitration.service; then
                systemctl --user stop stylus-touch-arbitration.service
                notify-send -a wayle -u low -t 2500 "Stylus touch" "Touch arbitration disabled"
              else
                systemctl --user start stylus-touch-arbitration.service
                notify-send -a wayle -u low -t 2500 "Stylus touch" "Touch arbitration enabled"
              fi
            '';
            format = "{{ state }}";
            icon-name = "input-tablet-symbolic";
            icon-color = "fg-default";
            label-color = "fg-default";
          }
          {
            id = "xray-proxy";
            mode = "watch";
            restart-policy = "on-exit";
            command = userVars.wayleWatch "system xray-proxy.service";
            left-click = ''
              OVERRIDE="$HOME/.config/xray-proxy/override"
              mkdir -p "$(dirname "$OVERRIDE")"

              if systemctl is-active xray-proxy.service >/dev/null 2>&1; then
                printf 'off\n' > "$OVERRIDE"
                sudo systemctl stop xray-proxy.service
                notify-send -a nixOS -i /home/${userVars.username}/.local/share/misc/nix-snowflake-rainbow.svg -u low -t 2500 "Xray proxy" "Proxy disabled (manual override)"
              else
                printf 'on\n' > "$OVERRIDE"
                sudo systemctl start xray-proxy.service
                notify-send -a nixOS -i /home/${userVars.username}/.local/share/misc/nix-snowflake-rainbow.svg -u low -t 2500 "Xray proxy" "Proxy enabled (manual override)"
              fi
            '';
            right-click = ''
              rm -f "$HOME/.config/xray-proxy/override"
              sudo systemctl start xray-proxy-ensure.service
              notify-send -a nixOS -i /home/${userVars.username}/.local/share/misc/nix-snowflake-rainbow.svg -u low -t 2500 "Xray proxy" "Proxy back to auto (SSID)"
            '';
            format = "{{ state }}";
            icon-name = "network-vpn-symbolic";
            icon-color = "fg-default";
            label-color = "fg-default";
          }
        ]
        ++ import ../programs/desktop-shell/wayle-pomodoro-ci.nix
      );
    };

    fydetabShell.wayle = {
      # Again custom one cus Niri
      autoRotate = {
        toggleCommand = ''
          if [ -e "$HOME/.local/state/niri-rotate-sleep-inhibit" ]; then
            systemctl --user stop niri-rotate
            notify-send -a niri -i "/home/${userVars.username}/.local/share/misc/niri-icon.svg" -u low -t 2500 "Auto-rotate" "Paused while sleep is inhibited"
          elif systemctl --user is-active niri-rotate >/dev/null 2>&1; then
            systemctl --user stop niri-rotate
            # Record the explicit OFF: niri-rotate.service uses this file, so
            # a Home Manager switch from a theme change (or anything else that
            # tries to start the unit) cannot just bring auto-rotation back.
            touch "$HOME/.local/state/niri-rotate-disabled"
            notify-send -a niri -i "/home/${userVars.username}/.local/share/misc/niri-icon.svg" -u low -t 2500 "Auto-rotate" "Auto-rotate disabling..."
          else
            rm -f "$HOME/.local/state/niri-rotate-disabled"
            systemctl --user start niri-rotate
            notify-send -a niri -i "/home/${userVars.username}/.local/share/misc/niri-icon.svg" -u low -t 2500 "Auto-rotate" "Auto-rotate enabling..."
          fi
        '';
      };

      bar = {
        left = [
          "dashboard"
          "clock"
          "niri-workspaces"
          "custom-auto-rotate"
          "custom-tablet-mode"
          "custom-stylus-touch" # New!
          "custom-xray-proxy"
          "systray"
        ];
        # The option default is dropped as soon as any definition exists, so
        # repeat fyde-nix's default modules before appending ours.
        right = [
          "volume"
          "microphone"
          "brightness"
          "network"
          "bluetooth"
          "custom-pomodoro"
          "custom-ci_status"
          "battery"
          "notifications"
        ];
      };
    };

    # Delay Wayle's start until the Wayland socket exists and the settings
    # portal is serving GTK font settings, replacing fyde-nix's socket-only
    # ExecStartPre (its scalar definition cannot merge with a list here).
    # Ordering After= the portal would recreate a graphical-session cycle.
    systemd.user.services.wayle.Service.ExecStartPre = lib.mkForce [
      "${waitForWaylandSocket}"
      "${userVars.wayleWaitForSettingsPortal}"
    ];

    # Bag mode pauses all idle handling (including lock and display blanking),
    # not only system suspend. It restores the prior auto-rotation state when
    # disabled.
    systemd.user.services.bag-sleep-inhibit = lib.mkIf (hostVars.hostname == "fydetabduo") {
      Unit = {
        Description = "Keep the tablet awake and suppress idle handling while in a bag";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Service = {
        Type = "simple";
        ExecStartPre = pkgs.writeShellScript "bag-sleep-inhibit-start" ''
          set -eu
          state_dir="$HOME/.local/state"
          rotate_state="$state_dir/niri-rotate-sleep-inhibit"
          idler_state="$state_dir/swayidle-sleep-inhibit"
          mkdir -p "$state_dir"
          if systemctl --user is-active --quiet niri-rotate.service; then
            printf 'active\n' > "$rotate_state"
            systemctl --user stop niri-rotate.service
          else
            printf 'inactive\n' > "$rotate_state"
          fi
          if systemctl --user is-active --quiet swayidle.service; then
            printf 'active\n' > "$idler_state"
          else
            printf 'inactive\n' > "$idler_state"
          fi
          systemctl --user stop swayidle.service || true
        '';
        ExecStart = "${pkgs.systemd}/bin/systemd-inhibit --what=sleep:handle-lid-switch --mode=block --why=Keep tablet awake in bag ${pkgs.coreutils}/bin/sleep infinity";
        ExecStopPost = pkgs.writeShellScript "bag-sleep-inhibit-stop" ''
          state_dir="$HOME/.local/state"
          rotate_state="$state_dir/niri-rotate-sleep-inhibit"
          idler_state="$state_dir/swayidle-sleep-inhibit"
          if [ "$(cat "$idler_state" 2>/dev/null || true)" = active ] && systemctl --user is-active --quiet graphical-session.target; then
            systemctl --user start swayidle.service || true
          fi
          if [ "$(cat "$rotate_state" 2>/dev/null || true)" = active ] && systemctl --user is-active --quiet graphical-session.target; then
            systemctl --user start niri-rotate.service || true
          fi
          rm -f "$rotate_state" "$idler_state"
        '';
      };
    };

    # New!
    systemd.user.services.stylus-touch-arbitration = {
      Unit = {
        Description = "Suppress touchscreen input while the stylus is in proximity or grace period";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Service = {
        Type = "simple";
        Environment = "STYLUS_TOUCH_GRACE_SECONDS=3";
        ExecStart = "${stylusTouchPython}/bin/python ${./scripts/stylus-touch-arbitration.py}";
        Restart = "on-failure";
        RestartSec = 2;
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

    # Touchscreen gestures. lisgd handles the 3/4-finger gestures and the
    # small Python daemon handles the bottom-edge swipe/hold. The supervisor
    # follows the active touch device (stylus arbitration on/off) and the
    # output transform (auto-rotate).
    systemd.user.services.touch-gestures = {
      Unit = {
        Description = "Touchscreen gestures for the fydetabduo tablet";
        PartOf = [ "graphical-session.target" ];
        After = [
          "graphical-session.target"
          "stylus-touch-arbitration.service"
        ];
      };
      Service = {
        Type = "simple";
        Environment = [
          "PATH=${
            pkgs.lib.makeBinPath [
              pkgs.bash
              pkgs.coreutils
              pkgs.gawk
              pkgs.jq
              pkgs.lisgd
              pkgs.niri
            ]
          }:/run/current-system/sw/bin:/etc/profiles/per-user/${userVars.username}/bin"
          "TOUCH_GESTURES_PY=${stylusTouchPython}/bin/python"
          "TOUCH_GESTURES_LISGD=${pkgs.lisgd}/bin/lisgd"
          "TOUCH_GESTURES_NIRI=${pkgs.niri}/bin/niri"
          "TOUCH_GESTURES_JQ=${pkgs.jq}/bin/jq"
          "TOUCH_GESTURES_SCRIPT=${./scripts/touch-gestures.py}"
        ];
        ExecStart = "${pkgs.bash}/bin/bash ${./scripts/touch-gestures-supervisor.sh}";
        Restart = "on-failure";
        RestartSec = 2;
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

    # Include an input override file that the rotation daemon updates
    # with the correct tablet calibration-matrix for the current orientation.
    # (touch needs no calibration: niri transforms touch with the output itself)
    #
    # TWO files, deliberately:
    #
    # * `input-override.kdl` is owned by Home Manager and is only a boot-time
    #   fallback, so the stylus is right before the rotation daemon has run.
    # * `input-override-live.kdl` is owned *entirely* by the rotation daemon.
    #
    # Home Manager must NOT own the live file. Its activation `link` script
    # renames a non-symlink target to `<name>.hm-backup` before it re-links, so
    # every theme switch (which runs a full Home Manager activation) used to
    # move the daemon's calibration matrix aside and replace it with this static
    # default. niri's config watcher polls every 500 ms and loads the config the
    # instant the main config symlink is re-pointed, so it regularly caught that
    # window with the include missing - and a missing *non-optional* include is
    # a trigger for a big ah error popup in niri. Therefore, it is where the
    # `niri validate` errors came from.
    #
    # Both includes are therefore `optional=true`, which niri downgrades to a
    # warning, so where one is absent it can never fail the whole config.
    #
    # Order matters: niri merges `input` as it parses (positional includes) and a
    # later value overrides an earlier one, so the live calibration is listed
    # last and will override whenever it is present.
    wayland.windowManager.niri.extraConfig = ''
      include optional=true "input-override.kdl"
      include optional=true "input-override-live.kdl"
    '';

    # Boot-time fallback calibration (Home Manager owned, never written to).
    # `normal` is niri's transform value for the sensor's landscape reading.
    #
    # NOTE: the tablet section deliberately omits `map-to-output`. niri applies
    # aspect-ratio correction for some reasons to tablets that are mapped to an
    # output, which stretches the stylus Y axis ~1.5x on this portrait-panel
    # digitiser (himax-stylus 60x154mm vs DSI-1 0.625 inverted aspect). Without
    # map-to-output, keep_ratio is disabled and the calibration matrix does
    # the rotation itself, so the stylus tracks the output 1:1 in all orientations.
    # touch uses NO calibration-matrix: niri already transforms touch with the
    # output (unlike tablets), which is gud.
    xdg.configFile."niri/input-override.kdl" = {
      text = ''
        input {
          tablet {
            calibration-matrix 0.0 1.0 0.0 -1.0 0.0 1.0;
          }
        }
      '';
    };

    # The DSI panel is natively portrait (touch X:0-1599, Y:0-2559) but driven
    # landscape. niri's touch option applies the output transform itself (so touch
    # needs no calibration), but tablets do NOT follow the transform, so this
    # daemon reads monitor-sensor (accelerometer), rotates the niri output, and
    # writes the matching tablet calibration-matrix to
    # ~/.config/niri/input-override-live.kdl (a file Home Manager does not own).
    systemd.user.services.niri-rotate = {
      Unit = {
        Description = "niri-native auto-rotation daemon";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
        # So a theme switch does not restart the service.
        X-SwitchMethod = "keep-old";
        # Explicit off file for the user (Wayle bar module).
        ConditionPathExists = [ "!/home/${userVars.username}/.local/state/niri-rotate-disabled" ];
      };
      Service = {
        Type = "simple";
        Restart = "on-failure";
        RestartSec = "2";
        Environment = "PATH=${
          pkgs.lib.makeBinPath [
            pkgs.coreutils
            pkgs.gnugrep
            pkgs.niri
            pkgs.jq
            pkgs.iio-sensor-proxy
          ]
        }:/run/current-system/sw/bin:/etc/profiles/per-user/${userVars.username}/bin";
        ExecStart = pkgs.writeShellScript "niri-rotate" ''
                              set -euo pipefail

                              MONITOR_SENSOR="${pkgs.iio-sensor-proxy}/bin/monitor-sensor"

                              # Find the niri socket (PID changes on restart)
                              find_niri_socket() {
                                for f in "$XDG_RUNTIME_DIR"/niri.wayland-*.sock; do
                                  [ -S "$f" ] && { NIRI_SOCKET="$f"; export NIRI_SOCKET; return 0; }
                                done
                                return 1
                              }

                              find_niri_socket || { echo "niri-rotate: no niri socket found"; exit 1; }

                              # Magic numbers
                              get_transform() {
                                case "$1" in
                                  *normal*)   echo 90 ;;
                                  *left-up*)  echo 180 ;;
                                  *right-up*) echo normal ;;
                                  *bottom-up*) echo 270 ;;
                                  *)          return 1 ;;
                                esac
                              }

                              # niri's tablet logic (compute_tablet_position):
                              #   - with  map-to-output: applies output transform
                              #     AND its own aspect-ratio correction, which
                              #     over-stretches this stylus Y axis ~1.5x.
                              #   - without map-to-output: Transform::Normal + no
                              #     aspect correction (keep_ratio=false), so the
                              #     calibration matrix on its own maps the physical
                              #     portrait digitiser to the logical output.
                              # We therefore key the matrix to the SAME orientation
                              # that get_transform chooses for the output transform.
                              # Matrices use normalised [0,1] touch coords:
                              #   new_x = a*x + b*y + c,  new_y = d*x + e*y + f
                              get_calibration() {
                                  # linked to niri transform values returned by get_transform
                                  # (sensor "right-up"->normal, "normal"->90, "left-up"->180, "bottom-up"->270)
                                  # matrices validated live on the fydetab stylus (himax-stylus)
                                  case "$1" in
                                    normal) echo "0.0 1.0 0.0 -1.0 0.0 1.0" ;;  # sensor right-up (landscape)
                                    90)     echo "1.0 0.0 0.0 0.0 1.0 0.0" ;;  # sensor normal
                                    180)    echo "0.0 -1.0 1.0 1.0 0.0 0.0" ;;  # sensor left-up
                                    270)    echo "-1.0 0.0 1.0 0.0 -1.0 1.0" ;;  # sensor bottom-up
                                  *) return 1 ;;
                                esac
                              }

                              # Live calibration file. Owned by this daemon only -
                              # Home Manager deliberately does not manage it, so an
                              # activation can never move it aside and leave niri
                              # with a missing include (see extraConfig above).
                              LIVE_OVERRIDE="$HOME/.config/niri/input-override-live.kdl"
                              ROTATE_STATE_DIR="''${XDG_STATE_HOME:-$HOME/.local/state}/niri-rotate"
                              ROTATE_STATE_FILE="$ROTATE_STATE_DIR/transform"
                              mkdir -p "$ROTATE_STATE_DIR"

                              set_transform_state() {
                                local tmp="$ROTATE_STATE_FILE.tmp"
                                printf '%s\n' "$1" > "$tmp"
                                mv -f "$tmp" "$ROTATE_STATE_FILE"
                              }

                              write_input_override() {
                                local matrix="$1"
                                local tmp
                                tmp="$LIVE_OVERRIDE.tmp"
                                cat > "$tmp" <<OVERRIDE
          input {
            tablet {
              calibration-matrix ''${matrix};
            }
          }
          OVERRIDE
                                # Atomic replace: niri's config watcher polls every
                                # 500 ms, so an in-place rewrite could be read
                                # half-written.
                                mv -f "$tmp" "$LIVE_OVERRIDE"
                              }

                              apply_orientation() {
                                local orientation="$1"
                                local transform matrix

                                transform=$(get_transform "$orientation") || return 0
                                matrix=$(get_calibration "$transform") || return 0
                                write_input_override "$matrix"

                                if niri msg output DSI-1 transform "$transform" 2>/dev/null; then
                                  set_transform_state "$transform"
                                fi
                                niri msg action load-config-file 2>/dev/null || true

                                # awww renders the wallpaper once for the landscape
                                # output; after a transform change it then keeps the
                                # old size and look stretched, so re-request it and
                                # it crops to the new (rotated) output geometry.
                                "${pkgs.awww}/bin/awww" img "$HOME/.local/share/wallpaper" 2>/dev/null || true
                                "${pkgs.awww}/bin/awww" img --namespace overview "$HOME/.local/share/wallpaper-blurred" 2>/dev/null || true

                                echo "niri-rotate: orientation=$orientation transform=$transform matrix=$matrix"
                              }

                              LAST_ORIENTATION=""

                              # Seed the live override if it is missing (first boot, or
                              # after systemd-tmpfiles cleared it), using the landscape
                              # default that the Home Manager fallback also uses.
                              if [ ! -e "$LIVE_OVERRIDE" ]; then
                                write_input_override "$(get_calibration normal)"
                              fi

                              # Seed the transform state read by touch-gestures-supervisor
                              # with niri's actual current transform (output transforms are
                              # runtime state and reset when niri restarts).
                              CURRENT_TRANSFORM=$(niri msg --json outputs 2>/dev/null | "${pkgs.jq}/bin/jq" -r '."DSI-1".logical.transform // empty' || true)
                              if [ -n "$CURRENT_TRANSFORM" ]; then
                                set_transform_state "$CURRENT_TRANSFORM"
                              fi

                              echo "niri-rotate: starting monitor-sensor (socket=$NIRI_SOCKET)..."

                              # monitor-sensor block-buffers its stdout when piped
                              # (GLib only line-buffers on a TTY); tdbuf forces
                              # line-buffering to show.
                              #
                              # iio-sensor-proxy's orientation is only meaningful
                              # while the device is upright: flat/face-down/face-up
                              # states report arbitrary values that would rotate the
                              # screen wrongly. We therefore ignore orientation
                              # unless the tilt is upright, and re-apply the last
                              # upright orientation when the device is stood back up.
                              stdbuf -oL $MONITOR_SENSOR --accel 2>/dev/null | while IFS= read -r line; do
                                if echo "$line" | grep -qi 'Tilt changed:'; then
                                  the_tilt=$(echo "$line" | grep -ioP 'Tilt changed:\s*\K[a-z-]+' || true)

                                  case "$the_tilt" in
                                    face-down|face-up|flat) upright=0 ;;
                                    *)                      upright=1 ;;
                                  esac
                                  if [ "$upright" != "''${upright_prev:-}" ]; then
                                    upright_prev=$upright

                                    if [ "$upright" = "1" ] && [ -n "$LAST_ORIENTATION" ]; then
                                      echo "niri-rotate: tilt=$the_tilt, resync orientation=$LAST_ORIENTATION"
                                      apply_orientation "$LAST_ORIENTATION"
                                    fi
                                  fi
                                  continue
                                fi

                                orientation=$(echo "$line" | grep -ioP 'orientation changed(?:\s*to)?:\s*\K[a-z-]+' || true)

                                if [ -z "$orientation" ]; then
                                  continue
                                fi

                                if [ "''${upright_prev:-1}" = "1" ]; then
                                  LAST_ORIENTATION=$orientation
                                  apply_orientation "$orientation"
                                else
                                  echo "niri-rotate: ignoring orientation=$orientation (device not upright)"
                                fi
                              done

                              echo "niri-rotate: monitor-sensor exited, restarting..."
                              exit 1
        '';
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

    # Launch startup apps via a user service rather than niri's
    # spawn-sh-at-startup. At boot, niri reads its config before a slow
    # first-login home-manager activation has rewritten it, so it often starts
    # with a stale config and the startup apps never spawn. A user service
    # forced after the graphical session properly runs once niri is up.
    systemd.user.services.apps-startup = {
      Unit = {
        Description = "Launch ${userVars.username} startup applications";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
        X-SwitchMethod = "keep-old";
      };
      Service = {
        Type = "oneshot";
        RemainAfterExit = true;
        Environment = "PATH=${
          pkgs.lib.makeBinPath [
            pkgs.bash
            pkgs.jq
            pkgs.niri
            pkgs.libnotify
            pkgsUnstable.nirius
            pkgs.libsecret
            pkgs.systemd
          ]
        }:/run/current-system/sw/bin:/etc/profiles/per-user/${userVars.username}/bin";
        ExecStart = "${pkgs.bash}/bin/bash /home/${userVars.username}/.local/bin/startup.sh";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

    systemd.user.services.shell-preload = {
      Unit = {
        Description = "Warm shell page cache";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Service = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${shell-preload} /etc/profiles/per-user/${userVars.username}/bin/zsh";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
  };
}
