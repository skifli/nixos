{
  pkgs,
  userVars,
  ...
}:
let
  awWatcherUtilizationSrc = pkgs.fetchFromGitHub {
    owner = "Alwinator";
    repo = "aw-watcher-utilization";
    rev = "d0d701b";
    sha256 = "sha256-8bKMCg6I7+0nOrdOplX4VT417Lti+3PHIn3x8Ik24BU=";
  };

  awWatcherInputSrc = pkgs.fetchFromGitHub {
    owner = "skifli";
    repo = "aw-watcher-input";
    rev = "52015e84d64ea5f9bdfff25a0595751247e5c7a1";
    sha256 = "sha256-4+kOZGpag4RyAyaR13m5BDLR1J8PJqAlirpV21neXiE=";
  };

  awNotifyRs = pkgs.rustPlatform.buildRustPackage {
    pname = "aw-notify-rs";
    version = "0.2.0";

    src = pkgs.fetchFromGitHub {
      owner = "0xbrayo";
      repo = "aw-notify-rs";
      rev = "87e83cca65276b2278e4361db74087764c3ecf2c";
      sha256 = "sha256-NAWAvRNRV4zFQ15nuguwP4GdSFCglMybca7DTVLONlI=";
    };

    cargoHash = "sha256-Mep7ppAQ/nCwHKSsokjY7HKFwDtakmqK8oFoM6HtTT0=";

    doCheck = false; # Otherwise on self-hosted runner there are "Error: failed to find time zone `America/New_York` since there is no time zone database configured" errors but we are just doing this for ourselves so tis fine

    nativeBuildInputs = with pkgs; [
      pkg-config
    ];

    buildInputs = with pkgs; [
      openssl
    ];
  };

  # Override with newer awatcher version (nixpkgs package is outdated at 0.3.1)
  awatcherPkg = pkgs.rustPlatform.buildRustPackage rec {
    pname = "awatcher";
    version = "e93f57b818d9c29952940ebb3e6927958a310166";

    src = pkgs.fetchFromGitHub {
      owner = "skifli";
      repo = "awatcher";
      rev = "${version}";
      hash = "sha256-v3+wwKPrw20jUgxsy1JdBA1T++E4H+iiZ+aUNeOGHEA=";
    };

    nativeBuildInputs = with pkgs; [ pkg-config ];
    buildInputs = with pkgs; [
      openssl
      libxkbcommon
    ];
    doCheck = false;
    cargoHash = "sha256-4s0/fjtnX7YtTICW0mnthmw5Jb7Z+f5kr79H10F3I+8=";

    meta = {
      description = "Activity and idle watchers";
      homepage = "https://github.com/2e3s/awatcher";
      license = pkgs.lib.licenses.mpl20;
      maintainers = [ ];
      mainProgram = "awatcher";
      platforms = pkgs.lib.platforms.linux;
    };
  };

  pyEnv = pkgs.python313.withPackages (
    # Iirc something required Python 3.13 specifically but I may be wrong / that might be Anki's use of python313 instead...
    ps: with ps; [
      aw-client
      aw-core
      psutil

      (ps.buildPythonPackage rec {
        pname = "aw-watcher-netstatus";
        version = "1.0.1";

        src = ps.fetchPypi {
          pname = "aw_watcher_netstatus";
          inherit version;
          sha256 = "sha256-3STAWussghCzqyR9OCYZf8oNi113QCerQJq3GZOwBoc=";
        };

        pyproject = true;

        build-system = with ps; [
          poetry-core
        ];

        propagatedBuildInputs = with ps; [
          aw-client
          aw-core
        ];
      })
    ]
  );
in
{
  environment.systemPackages = with pkgs; [
    evtest
    libinput
  ];

  home-manager.users.${userVars.username} = {
    xdg.configFile."activitywatch/aw-notify/config.toml".text = ''
      hourly_checkins = false
      new_day_greetings = false
      server_monitoring = false

      [[alerts]]
      category = "Programming"
      label = "💻 Programming"
      thresholds_minutes = [30, 60, 120, 180, 240]
      positive = true

      [[alerts]]
      category = "Revision"
      label = "📘 Revision"
      thresholds_minutes = [30, 60, 90, 120]
      positive = true

      [[alerts]]
      category = "Work"
      label = "🧠 Work"
      thresholds_minutes = [60, 120, 180, 240]
      positive = true

      [[alerts]]
      category = "Anki"
      label = "🧠 Anki"
      thresholds_minutes = [15, 30, 60]
      positive = true

      [[alerts]]
      category = "Social Media"
      label = "📱 Social Media"
      thresholds_minutes = [15, 30]
      positive = false

      [[alerts]]
      category = "Platforms"
      label = "📉 Reddit / Instagram"
      thresholds_minutes = [15, 30]
      positive = false

      [[alerts]]
      category = "Chats"
      label = "💬 Discord"
      thresholds_minutes = [20, 40]
      positive = false

      [[alerts]]
      category = "Long Format"
      label = "📺 YouTube"
      thresholds_minutes = [20, 45, 90]
      positive = false

      [[alerts]]
      category = "Games"
      label = "🎮 Games"
      thresholds_minutes = [30, 60, 120]
      positive = false

      [[alerts]]
      category = "All"
      label = "⏱️ Total Activity"
      thresholds_minutes = [360, 480]
      positive = false
    '';

    home.packages = with pkgs; [
      awNotifyRs
      awatcherPkg
      aw-qt
    ];

    systemd = {
      user.services = {
        "awatcher" = {
          Unit = {
            Description = "ActivityWatch unified watcher (awatcher)";
            After = [ "graphical-session.target" ];
          };

          Service = {
            Type = "simple";
            # Keep the delay to stop lagging without blocking default.target;
            # a blocking ExecStartPre makes the whole target wait.
            ExecStart = "${pkgs.writeShellScript "awatcher-start" ''
              trap 'exit 0' INT TERM
              ${pkgs.coreutils}/bin/sleep 60
              exec ${awatcherPkg}/bin/awatcher
            ''}";
            Restart = "always";
            RestartSec = 3;
            # Writes to the ActivityWatch database, so it needs longer than the
            # user manager's 5s DefaultTimeoutStopSec to flush on shutdown.
            TimeoutStopSec = "30s";
            KillSignal = "SIGINT";
          };

          Install = {
            WantedBy = [ "default.target" ];
          };
        };

        "aw-notify" = {
          Unit = {
            Description = "ActivityWatch Notify (Rust)";
            After = [ "graphical-session.target" ];
          };

          Service = {
            Type = "simple";
            ExecStart = "${awNotifyRs}/bin/aw-notify start";
            # aw-notify exits 0 when notifications are disabled, so "always"
            # made systemd restart it every 3s forever.
            Restart = "on-failure";
            RestartSec = 3;
          };

          Install = {
            WantedBy = [ "default.target" ];
          };
        };

        "aw-watcher-input" = {
          Unit = {
            Description = "ActivityWatch Input Watcher";
            After = [ "graphical-session.target" ];
          };

          Service = {
            Type = "simple";
            WorkingDirectory = "${awWatcherInputSrc}/src";

            ExecStart = ''
              ${pyEnv}/bin/python -c "from aw_watcher_input.main import main; main()"
            '';

            Restart = "always";
            RestartSec = 3;
            TimeoutStopSec = "30s";
            KillSignal = "SIGINT";
            # Python exits 1 when interrupted by SIGINT during shutdown.
            SuccessExitStatus = "1";
            Environment = [
              "PATH=${
                pkgs.lib.makeBinPath [
                  pkgs.poetry
                  pkgs.libinput
                  pkgs.evtest
                ]
              }"
            ];
          };

          Install = {
            WantedBy = [ "default.target" ];
          };
        };

        "aw-watcher-netstatus" = {
          Unit = {
            Description = "ActivityWatch Netstatus Watcher";
            After = [ "graphical-session.target" ];
          };

          Service = {
            Type = "simple";
            ExecStart = "${pyEnv}/bin/aw-watcher-netstatus";
            Restart = "always";
            RestartSec = 3;
          };

          Install = {
            WantedBy = [ "default.target" ];
          };
        };

        "aw-watcher-utilization" = {
          Unit = {
            Description = "ActivityWatch Utilization Watcher";
            After = [ "graphical-session.target" ];
          };

          Service = {
            Type = "simple";

            ExecStart =
              let
                script = pkgs.writeShellScript "aw-utilization" ''
                                exec ${pyEnv}/bin/python - <<'EOF'
                  import sys
                  sys.path.insert(0, "${awWatcherUtilizationSrc}")

                  from aw_watcher_utilization.watcher import UtilizationWatcher

                  UtilizationWatcher().run()
                  EOF
                '';
              in
              "${script}";

            Restart = "always";
            RestartSec = 3;
          };

          Install = {
            WantedBy = [ "default.target" ];
          };
        };
      };
    };
  };

  systemd.services.pifi-proxy = {
    description = "Port forward 5600 to pifi via Tailscale";
    after = [
      "network.target"
      "tailscaled.service"
    ];
    wantedBy = [ "multi-user.target" ];

    serviceConfig = {
      ExecStart = "${pkgs.socat}/bin/socat TCP-LISTEN:5600,fork,reuseaddr,bind=127.0.0.1 TCP:pifi:5600";
      Restart = "always";
      RestartSec = "5s";
      # socat exits 143 when SIGTERM ends the forwarder at shutdown.
      SuccessExitStatus = "143";

      DynamicUser = true;
      CapabilityBoundingSet = "";
      ProtectSystem = "strict";
      ProtectHome = true;
      NoNewPrivileges = true;
    };
  };
}
