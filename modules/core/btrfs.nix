_: {
  programs = {
    btrfs-heatmap.enable = true;
    compsize.enable = true;
  };

  services = {
    btrfs.autoScrub = {
      enable = true;
      interval = "monthly";
    };
  };
}
