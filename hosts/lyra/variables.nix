{ pkgs, ... }: rec {
  # Feature toggles
  # disableX = true;

  stateVersion = "25.05";

  # The local Host SSH container reaches Lyra through Podman's bridge network.
  # Pin its address and allow this key from that address for the self-host hop.
  hostSshAuthorizedKeys = [
    "from=\"10.88.0.3/32\",restrict ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINnDcKt4RL6xmTWEMpsobo7qnUzXKYscGCOYuaSUKJ/c openwebui-host-ssh@lyra"
  ];

  optimiseBoot = true;
  optimiseBuilds = true;
  optimiseForHdd = false;

  # nixOS config building-related settings
  buildSettings = {
    maxJobs = "auto";
    cores = 0;
  };

  # Host configuration
  cpuFreqGovernor = "performance";

  # AX200 is a Wi-Fi + Bluetooth combo. Wi-Fi here is 5 GHz-only, so the 2.4 GHz
  # page-scan cost of FastConnectable doesn't apply; ResumeDelay lets Wi-Fi settle
  # after resume before Bluetooth starts reconnecting audio devices.
  bluetooth = {
    fastConnectable = true;
    resumeDelay = 2;
  };

  # ALSA node name of the built-in analogue speakers (muted once per login by
  # users/programs/misc/mute-builtin-speakers.nix).
  builtinSpeakerSink = "alsa_output.pci-0000_00_1f.3.analog-stereo";

  enabledImports = [
    # Host specific modules
    ../../modules/core/audio.nix
    ../../modules/core/bluetooth.nix
    ../../modules/core/boot-common.nix
    ../../modules/core/boot.nix
    ../../modules/core/btrfs.nix
    ../../modules/core/chaotic.nix
    ../../modules/core/fonts.nix
    ../../modules/core/gaming.nix
    ../../modules/core/locale.nix
    ../../modules/core/networking.nix
    ../../modules/core/printing.nix
    ../../modules/core/security.nix
    ../../modules/core/services.nix
    ../../modules/core/share-audio.nix
    ../../modules/core/smartd.nix
    ../../modules/core/snapper.nix
    ../../modules/core/system.nix
    ../../modules/core/users.nix
    ../../modules/core/zram.nix

    ../../modules/hardware/graphics.nix

    ../../modules/programs/clamav.nix
  ];

  # User configuration
  enabledUsers = [ "ami" ];

  # Hardware configuration
  videoDriver = "intel"; # Empty to import none.

  # TODO - FIX: The compositor configuration supports arbitrary outputs.
  # HOWEVER, a bunch of scripts, etc., intentionally assume at least two ordered outputs.
  outputs = {
    "DP-1" = {
      # Omit refresh rate so niri picks the highest available for this
      # resolution.
      mode = "1440x900";
      scale = 1.0;
      # The UGEE panel sits below the 1920px-wide Acer; centre-align it.
      position = {
        x = 240;
        y = 1080;
      };
    };
    "HDMI-A-2" = {
      # Omit refresh rate so niri picks the highest available for this
      # resolution.
      mode = "1920x1080";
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
      open-on-output = "HDMI-A-2";
    };
    "2" = {
      open-on-output = "HDMI-A-2";
    };
    "3" = {
      open-on-output = "HDMI-A-2";
    };
    "4" = {
      open-on-output = "HDMI-A-2";
    };

    "5" = {
      open-on-output = "DP-1";
    };
    "6" = {
      open-on-output = "DP-1";
    };
    "7" = {
      open-on-output = "DP-1";
    };
    "8" = {
      open-on-output = "DP-1";
    };
  };

  devices = [
    # -d nvme: Use NVMe driver
    # -H: Monitor NVMe health status & available spare threshold
    # -W 4,70,80: Report on 4°C delta, warn at 70°C, critical at 80°C
    # -s (S/../.././02): Quick background self-test daily at 2:00 AM
    {
      device = "/dev/nvme0n1";
      options = "-d nvme -H -W 4,70,80 -s (S/../.././02)";
    }

    /*
         TODO - Fix: Add to Pi config as no longer on this device
      # -a: Monitor all standard ATA SMART attributes
      # -o on -S on: Enable background testing & auto-save of attribute data
      # -n standby,q: Never wake up the HDD from sleep/standby to run checks
      # -W 4,50,55: Warn at 50°C, Critical at 55°C
      # -C 197+: Alert immediately on any Current Pending Sectors (failing drive)
      # -U 198+: Alert immediately on any Offline Uncorrectable Sectors (bad sectors)
      # -s (S/../.././03|L/../../6/04): Short test daily at 3:00 AM, Long scan Saturdays at 4:00 AM
      {
        device = "/dev/sda";
        options = "-a -o on -S on -n standby,q -W 4,50,55 -C 197+ -U 198+ -s (S/../.././03|L/../../6/04)";
      }
    */
  ];

  printerDrivers = [
    (pkgs.writeTextDir "share/cups/model/OKI-MC363-PS.ppd" (
      builtins.readFile ./assets/OKI-MC363-PS.ppd
    ))
  ];

  # Default printer is the first printer
  printers = [
    {
      name = "OKI_DATA_CORP_MC363";
      description = "OKI DATA CORP MC363 Multifunction Color Printer";
      location = "Office";
      deviceUri = "usb://OKI%20DATA%20CORP/MC363?serial=AK75045339&interface=1";
      model = "OKI-MC363-PS.ppd";

      ppdOptions = {
        PageSize = "A4";
        Duplex = "DuplexNoTumble"; # Set default 2-sided printing
      };
    }
  ];

  snapper.configs = {
    root = {
      SUBVOLUME = "/";
      FSTYPE = "btrfs";
      ALLOW_USERS = enabledUsers;

      TIMELINE_CREATE = true;
      TIMELINE_CLEANUP = true;

      TIMELINE_LIMIT_HOURLY = 6;
      TIMELINE_LIMIT_DAILY = 7;
      TIMELINE_LIMIT_WEEKLY = 4;
      TIMELINE_LIMIT_MONTHLY = 12; # Long-term recovery, cheaper than yearly
      # One snapshot per year, snapshotted at the yearly cleanup tick rather
      # than left to chance. Cheap on Btrfs and the only timeline level that
      # covers a config change from more than a year ago.
      TIMELINE_LIMIT_YEARLY = 1;
    };

    home = {
      SUBVOLUME = "/home";
      FSTYPE = "btrfs";
      ALLOW_USERS = enabledUsers;

      TIMELINE_CREATE = true;
      TIMELINE_CLEANUP = true;

      TIMELINE_LIMIT_HOURLY = 12; # Keeps 12 hours of active file revisions
      TIMELINE_LIMIT_DAILY = 7; # Keeps daily backups for a week
      TIMELINE_LIMIT_WEEKLY = 4; # Keeps weekly snapshots for a month
      TIMELINE_LIMIT_MONTHLY = 12; # Keeps monthly snapshots for a year
      TIMELINE_LIMIT_YEARLY = 0;
    };
  };

  niri = {
    gestures.hot-corners.off = [ ];
  };

  sessionVariables = {
    GC_INITIAL_HEAP_SIZE = "4G";
  };

  screen-lock-timeout = 5;
  screen-blank-timeout = 10;

  # Localisation
  consoleKeymap = "uk"; # TTY keymap
  keyboardLayout = "gb"; # Keyboard layout

  kbdVariant = ""; # Keyboard variant (can be empty)

  latitude = 51.5;
  longitude = -0.1;

  locale = "en_GB.UTF-8"; # System locale
  locale-simple = "en-GB"; # Simple locale for programs that don't like the full one

  timezone = "Europe/London"; # Your timezone
  location = "London+England";

  declarativeWifi = [
    "psk"
  ];
}
