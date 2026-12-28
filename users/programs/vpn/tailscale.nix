{
  config,
  pkgs,
  userVars,
  ...
}:
let
  taildropSend = pkgs.writeShellApplication {
    name = "taildrop-send";
    runtimeInputs = [
      config.services.tailscale.package
      pkgs.kdePackages.kdialog
    ];
    text = ''
      if [ "$#" -eq 0 ]; then
        exit 0
      fi

      if ! targets="$(tailscale file cp --targets)"; then
        kdialog --title "Taildrop" --error "Could not list Taildrop peers. Is Tailscale running?"
        exit 1
      fi

      menu=()
      while IFS=$'\t' read -r ip host status; do
        : "$ip"
        [ -n "$host" ] || continue
        label="$host"
        if [ -n "$status" ]; then
          label="$host ($status)"
        fi
        menu+=("$host" "$label")
      done <<< "$targets"

      if [ "''${#menu[@]}" -eq 0 ]; then
        kdialog --title "Taildrop" --error "No Taildrop peers found."
        exit 1
      fi

      if ! peer="$(kdialog --title "Send via Taildrop" --menu "Send to which peer?" "''${menu[@]}")"; then
        exit 0
      fi

      if ! output="$(tailscale file cp "$@" "''${peer}:" 2>&1)"; then
        kdialog --title "Taildrop failed" --error "$output"
        exit 1
      fi

      kdialog --title "Taildrop" --passivepopup "Sent $# file(s) to $peer." 5
    '';
  };
in
{
  environment.systemPackages = with pkgs; [ ktailctl ];

  services.tailscale = {
    enable = true;

    useRoutingFeatures = "client";
  };

  networking.nftables.enable = true;

  networking.firewall = {
    enable = true;

    # Fix firewall issues
    checkReversePath = "loose";

    # Always allow traffic from your Tailscale network
    trustedInterfaces = [ "tailscale0" ];

    # Allow the Tailscale UDP port through the firewall
    allowedUDPPorts = [ config.services.tailscale.port ];
  };

  # Force tailscaled to use nftables (needed for clean nftables-only systems)
  # This avoids the "iptables-compat" translation layer issues.
  systemd.services.tailscaled.serviceConfig.Environment = [
    "TS_DEBUG_FIREWALL_MODE=nftables"
  ];

  # `tailscale set --operator` only lives in tailscaled's runtime state, so
  # re-apply it at boot. This lets ktailctl talk to tailscaled without root.
  systemd.services.tailscale-operator = {
    description = "Set Tailscale operator to ${userVars.username}";
    wantedBy = [ "multi-user.target" ];
    wants = [ "tailscaled.service" ];
    after = [ "tailscaled.service" ];

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = pkgs.writeShellScript "tailscale-set-operator" ''
        for _ in $(${pkgs.coreutils}/bin/seq 1 60); do
          ${config.services.tailscale.package}/bin/tailscale set --operator=${userVars.username} && exit 0
          ${pkgs.coreutils}/bin/sleep 1
        done
        exit 1
      '';
    };
  };

  # Prevent systemd from waiting for network online
  systemd.network.wait-online.enable = false;
  boot.initrd.systemd.network.wait-online.enable = false;

  systemd.services.tailscale-taildrop = {
    description = "Receive Taildrop files into Downloads";
    wantedBy = [ "multi-user.target" ];
    wants = [ "tailscaled.service" ];
    after = [
      "tailscaled.service"
      "local-fs.target"
    ];
    unitConfig = {
      RequiresMountsFor = [ "/home/${userVars.username}" ];
    };
    serviceConfig = {
      Type = "simple";
      Group = "users";
      UMask = "0002";
      ExecStartPre = [
        "${pkgs.coreutils}/bin/mkdir -p /home/${userVars.username}/Downloads/Taildrop"
        "${pkgs.coreutils}/bin/chown ${userVars.username}:users /home/${userVars.username}/Downloads/Taildrop"
        "${pkgs.coreutils}/bin/chmod 2775 /home/${userVars.username}/Downloads/Taildrop"
      ];
      ExecStart = "${config.services.tailscale.package}/bin/tailscale file get --loop --conflict=rename /home/${userVars.username}/Downloads/Taildrop";
      Restart = "on-failure";
      RestartSec = "30s";
    };
  };

  home-manager.users.${userVars.username} = { lib, ... }: {
    home.file.".local/share/kio/servicemenus/taildrop-send.desktop" = {
      text = ''
        [Desktop Entry]
        Type=Service
        ServiceTypes=KonqPopupMenu/Plugin
        MimeType=all/allfiles;
        Actions=taildropSend;

        [Desktop Action taildropSend]
        Name=Send via Taildrop...
        Icon=network-wired
        Exec=${taildropSend}/bin/taildrop-send %F
      '';
      executable = true;
    };

    systemd.user.services.ktailctl = {
      Unit = {
        Description = "KTailctl system tray applet";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Service = {
        Type = "simple";
        ExecStart = "${pkgs.ktailctl}/bin/ktailctl";
        Restart = "on-failure";
        RestartSec = "2s";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

    home.activation.setKTailctlConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
            TARGET_FILE="$HOME/.config/KTailctlrc"
            mkdir -p "$(dirname "$TARGET_FILE")"

            if [ ! -f "$TARGET_FILE" ]; then
              cat << 'EOF' > "$TARGET_FILE"
      [Interface]
      peerFilter=
      startMinimized=true
      EOF
            elif ! ${pkgs.gnugrep}/bin/grep -q '^startMinimized=' "$TARGET_FILE"; then
              printf '%s\\n' 'startMinimized=true' >> "$TARGET_FILE"
            else
              ${pkgs.gnused}/bin/sed -i 's/^startMinimized=.*/startMinimized=true/' "$TARGET_FILE"
            fi

            # KTailctl reads this file only at startup.
            systemctl --user try-restart ktailctl.service 2>/dev/null || true
    '';
  };

  # Tailscale online target. NOT added into the boot sequence chain: on
  # networks where Tailscale is blocked/reachable-late/doesn't work, the
  # wait service would otherwise block multi-user/graphical.target for up
  # to 60s and delay niri. Units that do need Tailscale should instead
  # declare `after = ["tailscale-online.target"]` / `wants` it themselves
  # instead of relying on it being part of boot.
  systemd.targets.tailscale-online = {
    description = "Tailscale network online";
    wants = [ "tailscaled.service" ];
    after = [ "tailscaled.service" ];
  };

  # Wait for the tailscale0 interface to exist and have an IP
  systemd.services.tailscale-online-wait = {
    description = "Wait for Tailscale Interface";
    before = [ "tailscale-online.target" ];
    wantedBy = [ "tailscale-online.target" ];
    after = [ "tailscaled.service" ];

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # Checks every second up to 60s for the tailscale0 interface to get an IP address
      ExecStart = "${pkgs.bash}/bin/bash -c 'for i in {1..60}; do if ${pkgs.iproute2}/bin/ip addr show dev tailscale0 2>/dev/null | grep -q \"inet \"; then exit 0; fi; sleep 1; done; echo \"Tailscale timed out\"; exit 1'";
    };
  };
}
