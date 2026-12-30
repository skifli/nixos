{
  hostname,
  inputs,
  hostVars,
  lib,
  pkgs,
  ...
}:
let
  primaryUser = builtins.head hostVars.enabledUsers;
  tabletLock = "${pkgs.swaylock}/bin/swaylock -f -i /home/${primaryUser}/.local/share/wallpaper-blurred";
  display = status: "${pkgs.niri}/bin/niri msg action power-${status}-monitors";
in
{
  _module.args = { inherit hostname; };

  # Allow the fixed netcheck command without a password; its UDP probes use
  # the direct outbound rule in the sing-box TUN configuration.
  security.sudo.extraRules = [
    {
      users = [ primaryUser ];
      commands = [
        {
          command = "/run/current-system/sw/bin/tailscale netcheck";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];

  imports = [
    ../common/default.nix

    # All hardware features
    inputs.fyde-nix.nixosModules.fydetabduo-hardware

    # Upstream ReGreet configuration (its greeter compositor is separate
    # from the Niri session selected after authentication).
    inputs.fyde-nix.nixosModules.desktop

    # Shell sub-modules: power management + fydetab-update package.
    inputs.fyde-nix.nixosModules.shell
  ];

  # The old local tuigreet module granted this group; retain GPU access for
  # the upstream ReGreet compositor after removing that module.
  users.users.greeter.extraGroups = [ "video" ];

  # fyde-nix's greeter runs under Labwc, separate from the Niri desktop.
  # Keep the greeter in landscape without changing Niri's own output/rotation
  # management.
  environment.etc."xdg/kanshi/greeter-config".text = lib.mkForce ''
    profile {
      output DSI-1 transform 270
    }
  '';

  # ReGreet requests the Papirus theme by name; install its icons in the
  # system profile so the greeter can resolve them before user login.
  environment.systemPackages = [ pkgs.papirus-icon-theme ];

  # Skip the username/session picker and sign in as the last used account and
  # session. fyde-nix seeds both in /var/lib/regreet/state.toml, but ReGreet
  # still shows the selection screen unless this is set.
  services.displayManager.regreet.settings.skip_selection = true;

  hardware.fydetabduo = {
    enable = true;

    # Configure ReGreet's first-boot account and desktop selection through
    # fyde-nix's supported options.
    greeter = {
      defaultUser = primaryUser;
      defaultSession = "Niri (UWSM)";
    };

    sensors.autoRotate = false; # Replaced by niri-specific rotation daemon (see below)
    tabletMode.enable = true;
    modem.enable = false; # Avoids ModemManager probing delay
    npu.enable = true;

    # Cap charging at 90%, resuming below 85%
    battery.chargeLimit = 90;
    battery.rechargeAt = 85;

    installer-tools.enable = true;

    shell = {
      enable = false;

      audio.enable = true;
      packages.enable = false; # Cherry-picked in host-packages.nix instead
      power = {
        enable = true; # Needed because shell.enable = false disables it

        # The keyboard's lock key locks the session by default. Change to
        # "suspend" to suspend, or "ignore" to leave the key to your own
        # compositor.
        keyboardSleepKeyAction = "ignore";

        autoProfile = {
          enable = true;
          forcePerformanceOnAC = true;
        };
      };
    };
  };

  # The soundcore V20i is unreliable with AAC and sounds/lags better with
  # SBC-XQ. Restricting the codec list also prevents WirePlumber from
  # going back to AAC on reconnect.
  services.pipewire.wireplumber.extraConfig."90-bluetooth-codecs" = {
    "monitor.bluez.properties" = {
      "bluez5.codecs" = [
        "sbc_xq"
        "sbc"
      ];
    };
  };

  # fyde-nix's swayidle uses wlopm, which needs
  # wlr-output-power-management-v1. Niri does not implement that protocol,
  # so `wlopm --off '*'` fails and the DSI panel never turns off.
  home-manager.users.${primaryUser}.services.swayidle = pkgs.lib.mkForce {
    enable = true;
    systemdTargets = [ "graphical-session.target" ];

    timeouts = [
      {
        timeout = hostVars.screen-lock-timeout * 60;
        command = tabletLock;
      }
      {
        timeout = hostVars.screen-blank-timeout * 60;
        command = display "off";
        resumeCommand = display "on";
      }
    ];

    events = {
      lock = tabletLock;

      before-sleep = "${tabletLock}; ${display "off"}";
      after-resume = display "on";
    };
  };

  # Do NOT import modules/core/boot.nix - for the following reason:
  # that module also selects Lyra's kernel and bootloader configuration.
  boot.loader.fydetabduo.enable = true;

  # NFS mounts over tailscale (with hard/timeo=600) leave processes D-state
  # when suspend closes the tunnel; systemd-sleep then waits a full ~60s
  # freeze placed on user.slice before suspending. They aren't needed when
  # suspended so allow an instant suspend.
  systemd.services.systemd-suspend.environment.SYSTEMD_SLEEP_FREEZE_USER_SESSIONS = "0";
  systemd.services.systemd-hybrid-sleep.environment.SYSTEMD_SLEEP_FREEZE_USER_SESSIONS = "0";

  # HERE BEGINS STUFF FROM FYDE-NIX WE HAD TO COPY OVER DUE TO NOT USING ALL THEIR FILES ETC

  hardware.graphics.enable = true;

  systemd.services."serial-getty@ttyFIQ0".enable = false;

  systemd.sockets.dbus.wantedBy = [ "sockets.target" ];

  networking = {
    networkmanager.wifi = {
      macAddress = "permanent";
      scanRandMacAddress = false;
    };
  };

  services.openssh.enable = true; # Use Tailscale instead! But needed for Agenix...

  systemd.tmpfiles.rules = [
    "d /home/${primaryUser}/.cache 0755 ${primaryUser} users -"
    # These files carry state only for the current boot. Clear them before
    # Home Manager and the graphical session start.
    "r /home/${primaryUser}/.local/state/systemd-inhibit-bag.pid - - - -"
    "r /home/${primaryUser}/.local/state/niri-rotate-sleep-inhibit - - - -"
    # Manual overrides are boot toggles: auto-rotate defaults back on after a
    # reboot, so this is cleared with the other per-boot rotation state. It only
    # has to outlive a theme switch within a session.
    "r /home/${primaryUser}/.local/state/niri-rotate-disabled - - - -"
    # Both niri include files are re-derived at login (Home Manager re-links the
    # fallback, the daemon re-seeds the live one).
    "r /home/${primaryUser}/.config/niri/input-override.kdl - - - -"
    "r /home/${primaryUser}/.config/niri/input-override-live.kdl - - - -"
    "d /tmp/.X11-unix 1777 root root -"
  ];

  # Needed by niri-rotate daemon (monitor-sensor) for auto-rotation.
  environment.etc."polkit-1/rules.d/50-iio-sensor-proxy.rules".text = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "net.hadess.SensorProxy.claim-sensor" &&
          subject.isInGroup("wheel")) {
        return polkit.Result.YES;
      }
    });
  '';

  systemd.services.fydetab-opengl-link = {
    description = "Ensure /run/opengl-driver points at Mesa";
    wantedBy = [ "graphical.target" ];
    before = [ "greetd.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = pkgs.writeShellScript "fydetab-opengl-link" ''
        ln -sfn ${pkgs.mesa} /run/opengl-driver
      '';
    };
  };

  environment.sessionVariables = {
    __EGL_VENDOR_LIBRARY_DIRS = "/run/opengl-driver/share/glvnd/egl_vendor.d";
    # GTK4 dmabuf textures render black on Mesa panfrost
    GDK_DISABLE = "dmabuf";
  };

  # Re-trigger udev for input devices before greetd starts so logind
  # assigns the touchscreen/stylus to the greeter session immediately
  systemd.services.fydetab-input-trigger = {
    description = "Re-trigger udev for input devices before greeter";
    wantedBy = [ "greetd.service" ];
    before = [ "greetd.service" ];
    after = [ "systemd-udevd.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.systemd}/bin/udevadm trigger --subsystem-match=input";
      ExecStartPost = "${pkgs.systemd}/bin/udevadm settle";
    };
  };

  systemd.services.accounts-daemon.after = [ "systemd-logind.service" ];

  # Bound persistent journal storage. At recent logging rates this retains
  # roughly two weeks, and 64M files keep rotation chunks modest for eMMC.
  services.journald.settings.Journal = {
    SystemMaxUse = "1G";
    SystemMaxFileSize = "64M";
  };
}
