# Wayle 0.7.1's wayle-sysinfo 0.1.2 eagerly builds a sysinfo::Disks list when
# its polling task starts. sysinfo statvfs()es every /proc/mounts entry,
# including systemd autofs mount points, so starting Wayle triggers every NFS
# automount at login and can hit the 30s mount timeout when a server is down.
# Initialise disks only when a widget actually subscribes, and make sysinfo skip
# autofs mount points so even the dashboard cannot trigger NFS mounts.
#
# TODO: Remove when Wayle/sysinfo ship both fixes upstream.
_final: prev:
let
  sysinfoPatch = prev.writeText "wayle-sysinfo-lazy-disks.patch" (
    builtins.readFile ./wayle-sysinfo-lazy-disks.patch
  );
  diskPatch = prev.writeText "sysinfo-ignore-autofs.patch" (
    builtins.readFile ./sysinfo-ignore-autofs.patch
  );
  updateChecksums = prev.writeText "wayle-sysinfo-update-checksums.py" ''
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
      sysinfo_crate=$(echo "$cargoDepsCopy"/*/wayle-sysinfo-0.1.2)
      test -d "$sysinfo_crate"
      patch -p1 -d "$sysinfo_crate" < ${sysinfoPatch}
      python3 ${updateChecksums} "$sysinfo_crate"

      disk_crate=$(echo "$cargoDepsCopy"/*/sysinfo-0.33.1)
      test -d "$disk_crate"
      patch -p1 -d "$disk_crate" < ${diskPatch}
      python3 ${updateChecksums} "$disk_crate"
    '';
  });
}
