# The pinned nixpkgs ships ReGreet 0.3.0, which does not understand
# `skip_selection`. Use the 0.5.0 build from the already-tracked unstable
# input. An overlay is needed because fyde-nix's Labwc greeter autostart
# references pkgs.regreet directly instead of programs.regreet.package.
{ inputs }:
_final: prev: {
  regreet = inputs.nixpkgs-unstable.legacyPackages.${prev.stdenv.hostPlatform.system}.regreet;
}
