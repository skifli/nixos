({ pkgs, ... }: {
  nixpkgs.overlays = [
    (import ./overlays/lix-packages.nix)
  ];

  # Use lib.mkForce to prevent infinite recursion / option conflicts
  nix.package = pkgs.lib.mkForce pkgs.lixPackageSets.stable.lix;
})
