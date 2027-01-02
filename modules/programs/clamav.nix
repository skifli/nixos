{ pkgs, ... }: {
  # Keep the CLI/ClamTk for occasional manual scans only; the background
  # daemon, scanner timer and database updater are intentionally disabled.
  environment.systemPackages = with pkgs; [
    clamav
    clamtk
  ];
}
