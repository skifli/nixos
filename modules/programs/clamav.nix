{ lib, pkgs, ... }: {
  environment.systemPackages = with pkgs; [
    clamav
    clamtk
  ];

  services.clamav = {
    daemon.enable = true;
    updater.enable = true;
    scanner.enable = true;
  };

  # Start clamd from the existing database instead of making boot wait for
  # freshclam to reach the network. The hourly timer still updates it, with a
  # catch-up run shortly after boot.
  systemd.services.clamav-daemon = {
    wants = lib.mkForce [ ];
    after = lib.mkForce [ ];
  };
  systemd.timers.clamav-freshclam.timerConfig.OnBootSec = "2min";
}
