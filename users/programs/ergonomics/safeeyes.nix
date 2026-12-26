{
  pkgs,
  userVars,
  ...
}:
{
  home-manager.users.${userVars.username} = {
    home.packages = with pkgs; [
      (safeeyes.overridePythonAttrs (oldAttrs: {
        # The following are for some reason defined in the https://github.com file as optional-dependencies but not actual dependencies, no idea why as optional-dependencies is not as far as I am aware reference further (at least in that file), but anyway. Maybe I don't understand how optional-dependencies should work
        dependencies = (oldAttrs.dependencies or [ ]) ++ [
          python3Packages.croniter # Needed for Health Statistics
          python3Packages.pywayland # Needed for Smart Pause
        ];
        propagatedBuildInputs = (oldAttrs.propagatedBuildInputs or [ ]) ++ [
          pkgs.python3Packages.croniter
          pkgs.python3Packages.pywayland
        ]; # Depending on the nixpkgs channel version overriding by just dependencies may not propagate so do both
        postPatch = (oldAttrs.postPatch or "") + ''
          # pywayland 0.4.19 exposes protocol classes directly from the
          # protocol.wayland package, not from per-interface submodules.
          substituteInPlace safeeyes/plugins/smartpause/ext_idle_notify.py \
            --replace-fail \
              'from pywayland.protocol.wayland.wl_seat import WlSeat' \
              'from pywayland.protocol.wayland import WlSeat'

          # Niri sizes break windows through its window rules and the focus
          # guard. A runtime fullscreen request makes Niri interpolate the
          # window alpha towards 1.0, overriding the configured break opacity.
          substituteInPlace safeeyes/ui/break_screen.py \
            --replace-fail \
              '            window.fullscreen_on_monitor(monitor)' \
              '            # Niri uses its own rules and focus guard to size break windows;
            # requesting fullscreen here would override their opacity.
            if "niri" not in os.environ.get("XDG_CURRENT_DESKTOP", "").lower():
                window.fullscreen_on_monitor(monitor)'
        '';
      }))
    ];

    # SafeEyes JSON Configuration
    xdg.configFile."safeeyes/safeeyes.json" = {
      text = ''
          {
            "allow_postpone": true,
            "long_break_duration": 60,
            "long_break_interval": 60,
            "long_breaks": [
                {
                    "name": "Walk for a while"
                },
                {
                    "name": "Lean back at your seat and relax"
                },
                {
                    "name": "Have a drink"
                }
            ],
            "meta": {
                "config_version": "6.0.4"
            },
            "persist_state": false,
            "plugins": [
                {
                    "enabled": true,
                    "id": "donotdisturb",
                    "settings": {
                        "skip_break_windows": "",
                        "take_break_windows": "",
                        "unfullscreen": true,
                        "while_on_battery": false
                    },
                    "version": "0.0.2"
                },
                {
                    "enabled": true,
                    "id": "notification",
                    "version": "0.0.1"
                },
                {
                    "enabled": true,
                    "id": "audiblealert",
                    "settings": {
                        "post_break_alert": true,
                        "pre_break_alert": true,
                        "volume": 100
                    },
                    "version": "0.0.4"
                },
                {
                    "enabled": true,
                    "id": "trayicon",
                    "settings": {
                        "allow_disabling": true,
                        "disable_options": [
                            {
                                "time": 30,
                                "unit": "minute"
                            },
                            {
                                "time": 1,
                                "unit": "hour"
                            },
                            {
                                "time": 2,
                                "unit": "hour"
                            },
                            {
                                "time": 3,
                                "unit": "hour"
                            }
                        ],
                        "show_long_time_in_tray": false,
                        "show_time_in_tray": false
                    },
                    "version": "0.0.3"
                },
                {
                    "enabled": true,
                    "id": "smartpause",
                    "settings": {
                        "idle_time": 5.0,
                        "postpone_if_active": false
                    },
                    "version": "0.0.3"
                },
                {
                    "enabled": false,
                    "id": "screensaver",
                    "settings": {
                        "command": "",
                        "min_seconds": 3.0
                    },
                    "version": "0.0.2"
                },
                {
                    "enabled": true,
                    "id": "healthstats",
                    "settings": {
                        "statistics_reset_cron": "0 0 * * *"
                    },
                    "version": "0.0.3"
                },
                {
                    "enabled": false,
                    "id": "mediacontrol",
                    "version": "0.0.1"
                },
                {
                    "enabled": false,
                    "id": "limitconsecutiveskipping",
                    "settings": {
                        "number_of_allowed_skips_in_a_row": 2.0
                    },
                    "version": "0.0.1"
                }
            ],
            "postpone_duration": 5,
            "postpone_unit": "minutes",
            "pre_break_warning_time": 30,
            "random_order": true,
            "short_break_duration": 15,
            "short_break_interval": 15,
            "short_breaks": [
                {
                    "name": "Gently close your eyes"
                },
                {
                    "name": "Roll your eyes a few times to each side"
                },
                {
                    "name": "Rotate your eyes in clockwise direction"
                },
                {
                    "name": "Rotate your eyes in counterclockwise direction"
                },
                {
                    "name": "Blink your eyes"
                },
                {
                    "name": "Focus on a point in the far distance"
                }
            ],
            "shortcut_disable_time": 2,
            "shortcut_postpone": 65,
            "shortcut_skip": 9,
            "strict_break": false
        }
      '';
    };
  };
}
