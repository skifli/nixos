{
  lib,
  options,
  pkgs,
  commonHostVars,
  ...
}:
let
  sshDevices = lib.filterAttrs (_: device: device.sshUser != null) commonHostVars.tailscaleDevices;
in
{
  programs.ssh = {
    extraConfig = ''
      VisualHostKey yes
    '';

    # One Host block per Tailscale device, ordered alphabetically by name.
    hosts = lib.listToAttrs (
      lib.imap1 (index: host: {
        name = host;
        value = {
          order = index * 10;
          HostName = sshDevices.${host}.address;
          User = sshDevices.${host}.sshUser;
          HostKeyAlias = host;
        };
      }) (builtins.attrNames sshDevices)
    );
  };

  # Services to start
  services = {
    fstrim.enable = true; # Auto SSD trimming of no longer used blocks
    devmon.enable = true; # For auto mounting USB & more (convenience)
    gvfs.enable = true; # Mounting MTP (Android phones), so in general extending devmon
    libinput.enable = true; # Essential standard input driver
    udisks2.enable = true; # Low-level system daemon that manages disks / storage devices
    upower.enable = true;

    # agenix expects SSH host keys to exist for decryption identities.
    # Enabling openssh ensures host keys are managed on NixOS.
    openssh = {
      enable = lib.mkDefault true;
      openFirewall = false;
    };

    # Auto-nice daemon that should raise priority of user stuff vs. bg sys tasks
    ananicy = {
      enable = true;
      package = pkgs.ananicy-cpp; # Use the rewrite
      rulesProvider = pkgs.ananicy-rules-cachyos; # CachyOS ananicy-cpp rules
    };

    /*
         CAN CAUSE A BUNCH O' PROBLEMS
      # Userspace CPU Scheduler for Improved Latency for Gaming (Hardware Specific)
      scx = {
        enable = true;
        package = pkgs.scx.rustscheds;
        scheduler = "scx_bpfland"; # https://github.com/sched-ext/scx/blob/main/scheds/rust/README.md
      };
    */
  }
  // lib.optionalAttrs (options ? services.scx-loader) {
    # NixOS 26.11 replaced services.scx with services.scx-loader.
    scx-loader = {
      enable = true;
      config.default_sched = "scx_rustland";
    };
  }
  // lib.optionalAttrs (!(options ? services.scx-loader)) {
    # CachyOS sched-ext (pre-26.11 module): defaults to scx_rustland.
    scx.enable = true;
  };

  # Weekly hosts blocklist refresh.
  # Run as root (it updates system hosts) but never hard-fail the system.
  systemd.services.hblock-update = {
    description = "Update hblock hosts blocklist";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
    };
    script = ''
      if ! ${pkgs.hblock}/bin/hblock; then
        echo "hblock update failed; ignoring" >&2
      fi
      exit 0
    '';
  };

  systemd.timers.hblock-update = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "weekly";
      Persistent = true;
      RandomizedDelaySec = "2h";
      Unit = "hblock-update.service";
    };
  };
}
