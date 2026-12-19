# Wayle 0.7.1 depends on wayle-systray 0.1.3, whose StatusNotifierWatcher
# records registrations only by their exact service string. Startup orphan
# discovery registers an app by its unique connection name (`:1.x`) while the
# app itself registers the same icon by a well-known SNI name (or object-path
# form), leaving two entries for one connection in the tray. Track the owning
# connection and object path and deduplicate on those, as upstream PR
# wayle-rs/wayle-services#34 does. TODO: Remove when Wayle ships the fix.
_final: prev:
let
  patch = prev.writeText "wayle-systray-dedupe.patch" (
    builtins.readFile ./wayle-systray-dedupe.patch
  );
  updateChecksums = prev.writeText "wayle-systray-update-checksums.py" ''
    import hashlib
    import json
    import pathlib
    import sys

    crate = pathlib.Path(sys.argv[1])
    checksum_path = crate / ".cargo-checksum.json"
    data = json.loads(checksum_path.read_text())
    files = {}
    for path in sorted(crate.rglob("*")):
        if path.is_file() and path.name != ".cargo-checksum.json":
            relative = path.relative_to(crate).as_posix()
            files[relative] = hashlib.sha256(path.read_bytes()).hexdigest()
    data["files"] = files
    checksum_path.write_text(json.dumps(data, separators=(",", ":")))
  '';
in
{
  wayle = prev.wayle.overrideAttrs (old: {
    nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ prev.python3 ];
    postPatch = (old.postPatch or "") + ''
      crate=$(echo "$cargoDepsCopy"/*/wayle-systray-0.1.3)
      test -d "$crate"
      patch -p1 -d "$crate" < ${patch}
      python3 ${updateChecksums} "$crate"
    '';
  });
}
