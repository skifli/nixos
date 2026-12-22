# Wayle 0.7.1 has no per-app DND allowlist. Patch its notification service and
# shell config so `modules.notifications.dnd-allowlist` lets matching app names
# keep showing popups while Do Not Disturb is active. TODO: Remove when Wayle
# ships an upstream DND allowlist.
_final: prev:
let
  waylePatch = prev.writeText "wayle-dnd-allowlist.patch" (
    builtins.readFile ./wayle-dnd-allowlist.patch
  );
  notificationPatch = prev.writeText "wayle-notification-dnd-allowlist.patch" (
    builtins.readFile ./wayle-notification-dnd-allowlist.patch
  );
  updateChecksums = prev.writeText "wayle-notification-update-checksums.py" ''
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
      patch -p1 < ${waylePatch}
      crate=$(echo "$cargoDepsCopy"/*/wayle-notification-0.1.3)
      test -d "$crate"
      patch -p1 -d "$crate" < ${notificationPatch}
      python3 ${updateChecksums} "$crate"
    '';
  });
}
