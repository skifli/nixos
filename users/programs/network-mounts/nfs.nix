{
  config,
  lib,
  pkgs,
  userVars,
  ...
}:
let
  # modules-for-user.nix imports modules directly rather than letting the
  # NixOS module system supply its usual `utils` argument, so load the
  # helper explicitly for escapeSystemdPath.
  utils = import "${pkgs.path}/nixos/lib/utils.nix" {
    inherit config lib pkgs;
  };

  nfsShares = userVars.networkMounts.nfsShares or [ ];

  mkNfsMount =
    share:
    let
      sanitizedServer = builtins.replaceStrings [ " " ] [ "" ] share.server;

      # Escape spaces in the remote path for compatibility (\040)
      escapedPath = builtins.replaceStrings [ " " ] [ "\\040" ] share.remotePath;
    in
    {
      device = "${sanitizedServer}:${escapedPath}";
      fsType = "nfs";
      # A dead NFS server must not D-state the whole desktop:
      # - automount only mounts on first access and makes idle-timeout work
      # - timeo=20 is 2s per retransmission, so soft failures surface in ~6s
      # - keep a finite mount timeout instead of letting mount jobs run forever
      options = [
        "_netdev"
        "nofail"
        "soft"
        "timeo=20"
        "retrans=2"
        "x-systemd.mount-timeout=10s"
      ]
      ++ (
        if share.manual or false then
          [
            "noauto"
            "rw"
          ]
        else
          [
            "auto"
            "x-systemd.after=tailscale-online.target"
            "x-systemd.wants=tailscale-online.target"
            "x-systemd.automount"
            "x-systemd.idle-timeout=600"
          ]
      )
      ++ (share.options or [ ]);
    };
in
{
  # Dolphin's KIO NFS worker uses mount.nfs for user-initiated nfs:// mounts.
  # Nix store files cannot carry setuid bits, so provide the standard runtime
  # wrapper required by mount.nfs for these user mounts.
  security.wrappers."mount.nfs" = {
    source = "${pkgs.nfs-utils}/bin/mount.nfs";
    owner = "root";
    group = "root";
    setuid = true;
  };

  fileSystems = builtins.listToAttrs (
    map (share: {
      name = share.mountPoint;
      value = mkNfsMount share;
    }) nfsShares
  );

  boot.supportedFilesystems = [
    # NFS
    "nfs"
  ];

  services.rpcbind.enable = true; # Needed for NFS
  environment.systemPackages = with pkgs; [ nfs-utils ];

  # Generated mount units in /run/systemd/generator can't be edited directly.
  # LazyUnmount=yes detaches an NFS mount immediately on shutdown instead of
  # waiting for the (possibly unreachable) server like a regular unmount.
  # Keep the mount ordered after rpc-statd so shutdown stops the mount before
  # rpc-statd; otherwise lockd teardown can block umount.nfs.
  systemd.units = builtins.listToAttrs (
    map (share: {
      name = "${utils.escapeSystemdPath share.mountPoint}.mount";
      value = {
        overrideStrategy = "asDropin";
        text = ''
          [Unit]
          After=rpc-statd.service

          [Mount]
          LazyUnmount=yes
        '';
      };
    }) nfsShares
  );
}
