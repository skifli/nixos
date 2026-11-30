# Expose the stable Lix package set for the CLI tools that follow the Lix input.
_final: prev: {
  inherit (prev.lixPackageSets.stable)
    nixpkgs-review
    nix-eval-jobs
    nix-fast-build
    colmena
    ;
}
