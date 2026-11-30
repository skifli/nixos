# Workaround until nixpkgs fixes the tantivy-go archive: Go rejects
# LLVM LTO sections in anytype-heart's cgo static library.
#
# Remove when https://github.com/NixOS/nixpkgs/issues/595725 is fixed!
_final: prev: {
  anytype-heart = prev.anytype-heart.overrideAttrs (old: {
    nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ prev.binutils ];
    preBuild = (old.preBuild or "") + ''
      for lib in deps/libs/*/libtantivy_go.a; do
        chmod u+w "$lib"
        objcopy \
          --remove-section=.llvmbc \
          --remove-section=.llvmcmd \
          "$lib"
      done
    '';
  });
}
