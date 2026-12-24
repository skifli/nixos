_: {
  security = {
    rtkit.enable = true; # Real-time scheduling priority on demand
    polkit = {
      enable = true; # System for managing privileges
      enablePkexecWrapper = true; # Preserve pkexec; 26.11 made this opt-in
    };
  };
}
