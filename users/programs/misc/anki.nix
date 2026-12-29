{
  commonHostVars,
  config,
  hostVars,
  inputs,
  lib,
  pkgs,
  userVars,
  ...
}:
let
  ankiMcpTailscaleIp = commonHostVars.tailscaleDevices.${hostVars.hostname}.address or null;
  ankiMcpTailscaleEnabled = ankiMcpTailscaleIp != null;

  advanced-review-bottom-bar = pkgs.anki-utils.buildAnkiAddon (finalAttrs: {
    pname = "advanced-review-bottom-bar";
    version = "v3.6.1";
    src = pkgs.fetchFromGitHub {
      owner = "noobj2";
      repo = "Anki-Advanced-Review-Bottombar";
      rev = finalAttrs.version;
      sparseCheckout = [ "" ];
      hash = "sha256-ah51DWf1DbULF580hMj360R5qPh3fHnYM6KGBtJrgh8=";
    };
    sourceRoot = "${finalAttrs.src.name}";
  });

  /*
    anki-connect = pkgs.anki-utils.buildAnkiAddon (finalAttrs: {
      pname = "anki-connect";
      version = "62fc13d107c2b02130e503749e9933495c6456fb";
      src = pkgs.fetchFromSourcehut {
        domain = "sr.ht";
        owner = "~foosoft";
        repo = "anki-connect";
        rev = finalAttrs.version;
        hash = "sha256-9JFyEQ3kfJNHnwkJuUCXhEhbs4jWkTlGy4m53kro5H8=";
      };
      sourceRoot = "${finalAttrs.src.name}/plugin";
    });
  */

  anki-quizlet-importer-extended = pkgs.anki-utils.buildAnkiAddon (finalAttrs: {
    pname = "anki-quizlet-importer-extended";
    version = "v2026.06.08";
    src = pkgs.fetchFromGitHub {
      owner = "sviatoslav-lebediev";
      repo = "anki-quizlet-importer-extended";
      rev = finalAttrs.version;
      sparseCheckout = [ "" ];
      hash = "sha256-f8Y2Tp3Wo41rKhz/YX602xhxvR7xWUOfvjIKuprt/bo=";
    };
    sourceRoot = "${finalAttrs.src.name}";
  });

  /*
    anki-redesign-plus = pkgs.anki-utils.buildAnkiAddon (finalAttrs: {
      pname = "anki-redesign-plus";
      version = "4c7621c";
      src = pkgs.fetchFromGitHub {
        owner = "qais8r";
        repo = "anki-redesign-plus";
        rev = finalAttrs.version;
        sparseCheckout = [""];
        hash = "";
      };
      sourceRoot = "${finalAttrs.src.name}";
    });
  */

  aw-watcher-anki = pkgs.anki-utils.buildAnkiAddon (finalAttrs: {
    pname = "aw-watcher-anki";
    version = "1d83e35";
    src = pkgs.fetchFromGitHub {
      owner = "skifli";
      repo = "aw-watcher-anki";
      rev = finalAttrs.version;
      hash = "sha256-lqYtr4pBvOIiJ49etrgaI2RqQQaEnP/R9kXOA0mlI18=";
    };
    sourceRoot = "${finalAttrs.src.name}/src";
  });

  fsrs4anki-helper = pkgs.anki-utils.buildAnkiAddon (finalAttrs: {
    pname = "fsrs4anki-helper";
    version = "26.12.02";
    src = pkgs.fetchFromGitHub {
      owner = "open-spaced-repetition";
      repo = "fsrs4anki-helper";
      rev = finalAttrs.version;
      hash = "sha256-8Xy+l9//i1aQuc5Wl3kKKk0R3yIA7zOylz6jnetrd6o=";
    };
    sourceRoot = "${finalAttrs.src.name}";
    propagatedBuildInputs = [
      pkgs.python313Packages.aw-client
    ];
    postFixup = ''
      rmdir $out/share/anki/addons/fsrs4anki-helper/python_i18n
      ln -s \
        ${pkgs.python3.pkgs.python-i18n}/${pkgs.python3.sitePackages} \
        $out/share/anki/addons/fsrs4anki-helper/python_i18n
    '';
  });

  memory-forest = pkgs.anki-utils.buildAnkiAddon (finalAttrs: {
    pname = "memory-forest";
    # Fork carries our open PR #23.
    version = "v1.10.0-unstable-2026-12-29";
    src = pkgs.fetchFromGitHub {
      owner = "skifli";
      repo = "memory-forest";
      rev = "ab6bcd705204a1f481352289104dd22c17eb1721";
      hash = "sha256-Ly8yXCdhlE3KCx/CH4mLAKp6ygTjnokcf1qp1ScUKB0=";
    };
    sourceRoot = "${finalAttrs.src.name}";
    nativeBuildInputs = [
      pkgs.esbuild
      pkgs.python3
    ];
    # The source tree omits the release bundle, which makes catalog.py fall
    # back to loading every script separately. Build the same single-file
    # bundle as upstream's dev/package.py.
    postPatch = ''
      mkdir -p .bundle-tmp
      python3 - <<'PY'
      import pathlib
      import subprocess
      import catalog

      web = pathlib.Path("web")
      out = pathlib.Path(".bundle-tmp")
      scripts = [web / name for name in catalog.SCRIPTS]
      subprocess.run(
          [
              "esbuild",
              *(str(path) for path in scripts),
              "--minify",
              "--target=chrome77",
              f"--outbase={web}",
              f"--outdir={out}",
              "--log-level=warning",
          ],
          check=True,
      )
      bundle = "\n".join(
          (out / name).read_text(encoding="utf-8") for name in catalog.SCRIPTS
      )
      (web / catalog.BUNDLE).write_text(bundle, encoding="utf-8")
      PY
      rm -rf .bundle-tmp
    '';
  });

  /*
    onigiri-anki = pkgs.anki-utils.buildAnkiAddon (finalAttrs: {
      pname = "onigiri-anki";
      version = "e8ad970";
      src = pkgs.fetchFromGitHub {
        owner = "thepeacemonk";
        repo = "Onigiri";
        rev = finalAttrs.version;
        sparseCheckout = [""];
        hash = "sha256-Vy/IZo8N8zSMDDNNjchWHAZ9kTcWTHCox4ihYn2/GBE=";
      };
      sourceRoot = "${finalAttrs.src.name}";
    });
  */

  # Seara makes Anki react instantly to D-Bus theme changes, but it only
  # starts listening when the profile opens. At login the auto-theme switch
  # can finish while the profile is still loading, so that signal is missed
  # and Anki keeps the old theme until its own 5-minute poll. Re-apply once
  # the profile is open so the first paint is already correct.
  theme-refresh = pkgs.anki-utils.buildAnkiAddon (_finalAttrs: {
    pname = "theme-refresh";
    version = "1.0";
    src = pkgs.writeTextDir "__init__.py" ''
      from aqt import gui_hooks
      from aqt.qt import QTimer
      from aqt.theme import theme_manager


      def _refresh_theme() -> None:
          # Just enough to let the main window settle; Seara catches any
          # theme change that happens after this point anyway.
          QTimer.singleShot(500, theme_manager.apply_style)


      gui_hooks.profile_did_open.append(_refresh_theme)
    '';
  });

  # Transparent main window/webviews; Niri's Anki window rule supplies blur.
  anki-niri-blur = pkgs.anki-utils.buildAnkiAddon (_finalAttrs: {
    pname = "anki-niri-blur";
    version = "1.0";
    src = ./anki-niri-blur;
  });

  # Home Manager's Anki module replaces pm.save with a no-op and symlinks
  # prefs21.db into the read-only store. FSRS Helper's Anki-RWKV campaign keeps
  # its reminder/consent state in that profile dict, so persist those keys in a
  # writable sidecar. The name sorts before fsrs4anki-helper, ensuring the
  # state is restored before the campaign checks whether to prompt.
  anki-campaign-state = pkgs.anki-utils.buildAnkiAddon (_finalAttrs: {
    pname = "anki-campaign-state";
    version = "1.0";
    src = pkgs.writeTextDir "__init__.py" ''
      import json
      from pathlib import Path

      from aqt import gui_hooks, mw

      PREFIX = "donationCampaign"
      PATH = Path(mw.pm.base) / "campaign-state.json"


      def _read() -> dict:
          try:
              data = json.loads(PATH.read_text(encoding="utf-8"))
          except (OSError, ValueError):
              return {}
          return data if isinstance(data, dict) else {}


      def _save() -> None:
          profile = mw.pm.profile
          name = mw.pm.name
          if profile is None or not name:
              return
          state = {key: value for key, value in profile.items() if key.startswith(PREFIX)}
          data = _read()
          data[name] = state
          try:
              PATH.write_text(json.dumps(data), encoding="utf-8")
          except (OSError, TypeError, ValueError):
              pass


      def _on_open() -> None:
          profile = mw.pm.profile
          if profile is None:
              return
          state = _read().get(mw.pm.name)
          if isinstance(state, dict):
              for key, value in state.items():
                  if isinstance(key, str) and key.startswith(PREFIX):
                      profile[key] = value
          original_save = mw.pm.save

          def save() -> None:
              _save()
              original_save()

          mw.pm.save = save


      gui_hooks.profile_did_open.append(_on_open)
      gui_hooks.profile_will_close.append(_save)
    '';
  });
in
{
  nixpkgs.overlays = [
    inputs.anki-mcp.overlays.default
    (import ../../../overlays/anki-mcp.nix)
  ];

  home-manager.users.${userVars.username} = {
    programs.anki = {
      enable = true;
      # Follow the host locale. Anki expects an underscore tag (en_GB), while
      # hostVars.locale-simple uses a hyphen for programs that want one (en-GB).
      language = lib.replaceStrings [ "-" ] [ "_" ] hostVars.locale-simple;
      addons = with pkgs; [
        inputs.anki-seara.packages."x86_64-linux".default # I :3 you https://github.com/rodrada/seara
        theme-refresh
        anki-campaign-state
        (anki-niri-blur.withConfig {
          config = {
            light_theme.opacity = userVars.opacity.light;
            dark_theme.opacity = userVars.opacity.dark;
          };
        })
        (ankiAddons.anki-mcp-server.withConfig {
          config = {
            http_enabled = true;
            http_host = if ankiMcpTailscaleEnabled then "0.0.0.0" else "127.0.0.1";
            http_port = 3141;
            http_allowed_hosts = lib.optional ankiMcpTailscaleEnabled "${ankiMcpTailscaleIp}:3141";
            defer_startup = true;
          };
        })
        (fsrs4anki-helper.withConfig {
          config = {
            easy_dates = [ ];
            days_to_reschedule = 7;
            auto_reschedule_after_sync = false;
            auto_disperse_after_sync = false;
            auto_disperse_when_review = false;
            auto_disperse_after_reschedule = false;
            mature_ivl = 21;
            reschedule_threshold = 0;
            debug_notify = false;
            fsrs_stats = true;
            display_memory_state = false;
            has_rated = false;
            show_steps_stats = true;
            show_true_retention = true;
            "reschedule-set-due-date" = false;
          };
        })
        # anki-redesign-plus
        ankiAddons.reviewer-refocus-card
        /*
          (anki-connect.withConfig {
            config = {
              webBindAddress = "0.0.0.0";
              webCorsOriginList = [ "*" ];
            };
          })
        */
        aw-watcher-anki
        anki-quizlet-importer-extended # More up to date than their version (which as of writing is 2025.03.13)
        (memory-forest.withConfig {
          config = {
            layout = "one_beside";
            calendar_width = "full";
            calendar_colours = "ready:magenta";
            # Busier days darker in both themes. The add-on default is "lighter",
            # which inverts on dark pages (busier = brighter).
            calendar_busier = "darker";
            calendar_tiles = "contours";
            calendar = "streak";
            environment = "misty_valley";
            weather = "auto";
            time_of_day = "auto";
            landmark = "pagoda";
            city = builtins.head (lib.splitString "+" hostVars.location);
          };
        })
        # onigiri-anki
        (advanced-review-bottom-bar.withConfig {
          config = {
            "  Button Colors" = true;
            "  Speed Focus Add-on" = false;
            "  Rebuild Empty All Add-on" = false;
            "  Direct Config Edit" = false;
            "  Hide Easy if not in Learning" = false;
            "  More Overview Stats" = 0;
            "  Settings Menu Place" = 0;
            "  Skip Method" = 0;
            "  Style Main Screen Buttons" = true;
            " Review_ Active Button Indicator" = 1;
            " Review_ Buttons Style" = 6;
            " Review_ Hover Effect" = 1;
            " Review_ Custom Colors" = false;
            " Review_ Custom Review Button Text Color" = false;
            " Review_ Custom Active Indicator Color" = false;
            " Review_ Bottombar Buttons Style" = 3;
            " Review_ Cursor Style" = 0;
            " Review_ Interval Style" = 0;
            " Review_ Button Transition Time" = 250;
            " Review_ Button Border Radius" = 5;
            " Review_ Wide Button Percent" = 80;
            "Button_   Info Button" = true;
            "Button_   Skip Button" = true;
            "Button_   Show Skipped Button" = true;
            "Button_   Undo Button" = false;
            "Button_   Hide Hard" = true;
            "Button_   Hide Good" = false;
            "Button_   Hide Easy" = true;
            "Button_  Custom Button Sizes" = false;
            "Button_ Shortcut_ Skip Button" = "c";
            "Button_ Shortcut_ Show Skipped Button" = "Alt + c";
            "Button_ Shortcut_ Info Button" = "f4";
            "Button_ Shortcut_ Undo Button" = "NOT_SET";
            "Button_ Position_ Info Button" = "left";
            "Button_ Position_ Skip Button" = "middle left";
            "Button_ Position_ Show Skipped Button" = "middle left";
            "Button_ Position_ Undo Button" = "middle right";
            "Button_ Text Size" = 14;
            "Button_ Font Weight" = 3;
            "Button_ Height_ All Bottombar Buttons" = 40;
            "Button_ Width_ Edit Button" = 150;
            "Button_ Width_ Show Answer Button" = 150;
            "Button_ Width_ Info Button" = 150;
            "Button_ Width_ Skip Button" = 150;
            "Button_ Width_ Show Skipped Button" = 150;
            "Button_ Width_ More Button" = 150;
            "Button_ Width_ Review Buttons" = 150;
            "Button_ Width_ Undo Button" = 150;
            "Button Label_ Study Now" = "Study Now";
            "Button Label_ Edit" = "Edit";
            "Button Label_ Show Answer" = "Show Answer";
            "Button Label_ More" = "More";
            "Button Label_ Info" = "Info";
            "Button Label_ Skip" = "Skip";
            "Button Label_ Show Skipped" = "Show Skipped";
            "Button Label_ Undo" = "Undo Review";
            "Button Label_ Again" = "Again";
            "Button Label_ Hard" = "Hard";
            "Button Label_ Good" = "Good";
            "Button Label_ Easy" = "Easy";
            "Card Info sidebar_ Hide Current Card" = 0;
            "Card Info sidebar_ Number of previous cards to show" = 0;
            "Card Info sidebar_ theme" = 0;
            "Card Info sidebar_ Created" = true;
            "Card Info sidebar_ Edited" = true;
            "Card Info sidebar_ First Review" = true;
            "Card Info sidebar_ Latest Review" = true;
            "Card Info sidebar_ Due" = true;
            "Card Info sidebar_ Interval" = true;
            "Card Info sidebar_ Ease" = true;
            "Card Info sidebar_ Reviews" = true;
            "Card Info sidebar_ Lapses" = true;
            "Card Info Sidebar_ Correct Percent" = true;
            "Card Info Sidebar_ Fastest Review" = true;
            "Card Info Sidebar_ Slowest Review" = true;
            "Card Info sidebar_ Average Time" = true;
            "Card Info sidebar_ Total Time" = true;
            "Card Info sidebar_ Card Type" = true;
            "Card Info sidebar_ Note Type" = true;
            "Card Info sidebar_ Deck" = true;
            "Card Info sidebar_ Tags" = true;
            "Card Info Sidebar_ Note ID" = false;
            "Card Info Sidebar_ Card ID" = false;
            "Card Info sidebar_ Sort Field" = true;
            "Card Info sidebar_ Current Review Count" = true;
            "Card Info sidebar_ Font" = "Fira Code";
            "Card Info sidebar_ number of reviews to show for a card" = 0;
            "Card Info sidebar_ Auto Open" = false;
            "Card Info sidebar_ warning note" = false;
            "Color_  General Text Color" = "#ffffff";
            "Color_ Active Button Indicator" = "#ffffff";
            "Color_ Bottombar Button Text Color" = "#ea4e9c";
            "Color_ Bottombar Button Border Color" = "#3b82f6";
            "Color_ Custom Bottombar Button Text Color" = true;
            "Color_ Custom Bottombar Button Border Color" = true;
            "Color_ Again" = "#BA0C0C";
            "Color_ Again on hover" = "#FF1111";
            "Color_ Hard" = "#BF720F";
            "Color_ Hard on hover" = "#FF9814";
            "Color_ Good" = "#20A11C";
            "Color_ Good on hover" = "#33FF2D";
            "Color_ Easy" = "#188AB8";
            "Color_ Easy on hover" = "#21C0FF";
            "Tooltip" = false;
            "Tooltip Timer" = 500;
            "Tooltip Text Color" = "#f3f3f3";
            "Tooltip Style" = 1;
            "Tooltip Position" = [
              950
              (-950)
            ];
            "Tooltip Offset" = [
              (-800)
              0
            ];
            "ShowAnswer_ Border Color Style" = 0;
            "ShowAnswer_ Ease1" = 200;
            "ShowAnswer_ Ease2" = 250;
            "ShowAnswer_ Ease3" = 300;
            "ShowAnswer_ Ease4" = 350;
            "ShowAnswer_ Ease1 Color" = "#FF1111";
            "ShowAnswer_ Ease2 Color" = "#FF9814";
            "ShowAnswer_ Ease3 Color" = "#33FF2D";
            "ShowAnswer_ Ease4 Color" = "#21C0FF";
          };
        })
      ];
      answerKeys = [
        {
          ease = 1;
          key = "1";
        }
        {
          ease = 2;
          key = "";
        }
        {
          ease = 3;
          key = "3";
        }
        {
          ease = 4;
          key = "";
        }
      ];
      spacebarRatesCard = true;
      style = "anki";
      profiles."User 1".sync = {
        autoSync = true;
        autoSyncMediaMinutes = 60;
        keyFile = config.age.secrets."${userVars.username}-anki-keyFile".path;
        networkTimeout = 5;
        syncMedia = true;
        usernameFile = config.age.secrets."${userVars.username}-anki-usernameFile".path;
      };
      minimalistMode = true;
      theme = "followSystem";
      uiScale = 1.0;
      videoDriver = "opengl";
    };
  };

  networking.firewall = rec {
    allowedUDPPorts = [
      # 3141 # AnkiMCP
      8765 # AnkiConnect
    ];

    allowedTCPPorts = allowedUDPPorts;
  };

  networking.firewall.interfaces.tailscale0.allowedTCPPorts = lib.optionals ankiMcpTailscaleEnabled [
    3141
  ];

  # 1. Make Node.js available (npx comes with it)
  /*
       - I do not use anymore but in case needed
    environment.systemPackages = with pkgs; [nodejs_22];

    systemd.user.services.pdf-reader-mcp = {
      description = "PDF Reader MCP (User)";
      after = ["graphical-session.target"];
      wantedBy = ["graphical-session.target"];

      serviceConfig = {
        Type = "simple";
        Restart = "on-failure";
        Environment = [
          "HOME=%h" # your real home
          "PATH=/run/current-system/sw/bin:/nix/var/nix/profiles/default/bin:/etc/profiles/per-user/%h/bin"
          "MCP_TRANSPORT=http"
          "MCP_HTTP_PORT=42069"
          "MCP_HTTP_HOST=127.0.0.1"
        ];
        ExecStart = "${pkgs.nodejs_22}/bin/npx --yes @sylphx/pdf-reader-mcp";
      };
    };
  */
}
