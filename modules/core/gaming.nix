_: {
  # System-level optimizations and hardware support for gaming.
  programs.gamemode.enable = true;

  # hardware.steam-hardware.enable = true;

  # Userspace CPU scheduler for improved latency while gaming. Only Lyra
  # imports this module, and its CachyOS kernel enables CONFIG_SCHED_CLASS_EXT;
  # the FydeTab Duo kernel does not.
  services.scx-loader = {
    enable = true;
    config.default_sched = "scx_rustland";
  };
}
