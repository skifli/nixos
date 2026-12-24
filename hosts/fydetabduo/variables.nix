_: rec {
  stateVersion = "26.05";

  optimiseBoot = true;
  optimiseBuilds = true;
  optimiseForHdd = false;

  buildSettings = {
    maxJobs = "auto";
    cores = 0;
  };

  cpuFreqGovernor = "schedutil"; # Set by fyde-nix qol.nix too, but system.nix inherit requires it

  enabledImports = [
    ../../modules/core/audio.nix
    ../../modules/core/bluetooth.nix
    # boot.nix not imported — fyde-nix handles boot for fydetabduo
    ../../modules/core/boot-common.nix
    ../../modules/core/btrfs.nix
    ../../modules/core/fonts.nix
    ../../modules/core/locale.nix
    ../../modules/core/networking.nix
    ../../modules/core/security.nix
    ../../modules/core/services.nix
    ../../modules/core/system.nix
    ../../modules/core/users.nix
    ../../modules/core/zram.nix

    ../../modules/programs/xray-proxy.nix
  ];

  enabledUsers = [ "fynix" ];

  outputs = {
    "DSI-1" = {
      mode = "2560x1600@59.999024";
      scale = 1.0;
      position = {
        x = 0;
        y = 0;
      };
      focus-at-startup = true;
    };
  };

  workspaces = {
    "1" = {
      open-on-output = "DSI-1";
    };
    "2" = {
      open-on-output = "DSI-1";
    };
    "3" = {
      open-on-output = "DSI-1";
    };
    "4" = {
      open-on-output = "DSI-1";
    };
    "5" = {
      open-on-output = "DSI-1";
    };
    "6" = {
      open-on-output = "DSI-1";
    };
    "7" = {
      open-on-output = "DSI-1";
    };
    "8" = {
      open-on-output = "DSI-1";
    };
  };

  niri = {
    gestures = {
      /*
        hot-corners = {
          top-left = [ ];
          };
      */
      hot-corners.off = [ ];
    };

    input = {
      touchpad = {
        # Enable tap-to-click so the trackpad can produce button events. libinput
        # maps 1-, 2- and 3-finger taps to left/right/middle by default
        # (tap-button-map "left-right-middle").
        tap = [ ];

        # The Wayle bar's config module uses a middle click to open its menu,
        # which the touchpad cannot produce with libinput's default software
        # button areas (there is no middle strip on a clickpad under the finger
        # while dragging, and this panel has no separate physical buttons).
        # clickfinger instead derives the button from the finger count, so a
        # three-finger tap becomes a middle click.
        click-method = "clickfinger";

        natural-scroll = [ ];
      };
    };
  };

  # Snapshotting on mah fydetabduo is provided by fyde-nix's fydetab-snapshot
  # (btrfs subvolume snapshot -r / with set-default rollback), not NixOS
  # snapper. The tablet is only a single top-level subvol (subvolid=5), so a
  # snapper config would snapshot the whole disk - tis a lotta data meow.

  sessionVariables = {
  };

  screen-lock-timeout = 15;
  screen-blank-timeout = 20;

  consoleKeymap = "uk";
  keyboardLayout = "gb";
  kbdVariant = "";

  latitude = 51.5;
  longitude = -0.1;

  locale = "en_GB.UTF-8";
  locale-simple = "en-GB";

  timezone = "Europe/London";
  location = "London+England";

  declarativeWifi = [
    "psk"
    {
      type = "psk";
      privacy = true;
    }
    {
      type = "psk";
      privacy = true;
    }
    "eap"
  ];

  # The local Host SSH container reaches Fydetab Duo through Podman's bridge network.
  # Pin its address and allow this key from that address for the self-host hop.
  hostSshAuthorizedKeys = [
    "from=\"10.88.0.4/32\",restrict ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICDYDQVg9UyUEQCRr0ygfi1zaUFAP1qkZVemE5YNRjMM openwebui-host-ssh@fydetabduo"
  ];
}
