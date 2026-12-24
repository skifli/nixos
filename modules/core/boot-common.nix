{ lib, ... }:
{
  # Plymouth owns the initrd console, so keep bootvine to stage 2 only.
  services.bootvine.enable = true;
  boot.initrd.systemd.services.bootvine.wantedBy = lib.mkForce [ ];
}
