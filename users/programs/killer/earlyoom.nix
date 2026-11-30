{ userVars, ... }: {
  services.earlyoom = {
    enable = true;
    freeMemKillThreshold = 5; # Kill when <5% memory left
    freeMemThreshold = 10; # Request graceful shutdown when <10% memory left
    freeSwapKillThreshold = 15; # Kill when <15% swap left
    freeSwapThreshold = 20; # Request graceful shutdown when <20% memory left
    enableNotifications = true;
    extraArgs =
      let
        nonEmpty = builtins.filter (p: p != null && p != "");

        inherit (userVars.programs) browsers;

        wrapEach = patterns: map (p: "(${p})") patterns;

        prefer = wrapEach (nonEmpty browsers);

        avoid = wrapEach (nonEmpty [
          "sshd"
          "systemd"
          "systemd-logind"
          "systemd-udevd"
          "greetd"
          "labwc"
          "regreet"
          # The session D-Bus daemon. NixOS uses dbus-broker (its launcher's
          # comm is truncated to "dbus-broker-lau"), and losing it breaks most
          # of the session; it does not come back on its own.
          "dbus-broker.*"
          # Audio. These hold the ALSA/Pulse devices, so killing any of them
          # drops all sound and typically leaves the session without audio
          # until relogin.
          "pipewire"
          "pipewire-pulse"
          "wireplumber"
          # userVars.programs.bar
          userVars.programs.compositor
          userVars.programs.display-server
          userVars.programs.desktop-shell
          userVars.programs.idler
          userVars.programs.login-manager
          # userVars.programs.notifications
          # userVars.programs.osd
          userVars.programs.prompt
          userVars.programs.terminal
          userVars.programs.terminal-shell
        ]);

        mkRegex = pats: "^(" + builtins.concatStringsSep "|" pats + ")$";
      in
      (
        if prefer == [ ] then
          [ ]
        else
          [
            "--prefer"
            (mkRegex prefer)
          ]
      )
      ++ (
        if avoid == [ ] then
          [ ]
        else
          [
            "--avoid"
            (mkRegex avoid)
          ]
      );
  };

  systemd.oomd.enable = false; # To disable conflicts with earlyoom
}
