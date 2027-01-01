{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Lyra's i5-9400 has CPUID 0x906ea. Keep only its microcode record instead of
  # prepending the full ~16.7 MB catalogue for every supported Intel CPU.
  microcodeIntelFiltered = pkgs.microcode-intel.overrideAttrs (old: {
    installPhase =
      lib.replaceStrings
        [ "-w kernel/x86/microcode/GenuineIntel.bin intel-ucode/" ]
        [ "-s 0x906ea -w kernel/x86/microcode/GenuineIntel.bin intel-ucode/" ]
        old.installPhase;
  });

  # btrfs is built into the kernel and root does not run fsck (fstab pass 0).
  # Keep btrfs for emergency recovery and the no-op fsck helper, but drop the
  # unused mkfs/convert/image/tune binaries from the initrd.
  btrfsProgsInitrd = pkgs.runCommand "btrfs-progs-initrd" { } ''
    mkdir -p $out/bin
    ln -s ${pkgs.btrfs-progs}/bin/btrfs $out/bin/btrfs
    ln -s ${pkgs.btrfs-progs}/bin/fsck.btrfs $out/bin/fsck.btrfs
  '';

  # Limine decodes the 4K RGBA source directly; a 1080p RGB PNG is visually
  # identical here (the source is fully opaque) and cuts 7.8 MB down to ~1 MB.
  limineWallpaper =
    pkgs.runCommand "limine-gear-wallpaper"
      {
        nativeBuildInputs = [ pkgs.imagemagick ];
      }
      ''
        mkdir -p $out/share/backgrounds/nixos
        magick ${pkgs.nixos-artwork.wallpapers.gear.gnomeFilePath} \
          -resize '1920x1080!' \
          -alpha off \
          -strip \
          -define png:compression-level=9 \
          -define png:color-type=2 \
          "PNG24:$out/share/backgrounds/nixos/nix-wallpaper-gear-1080p.png"
      '';
in
{
  hardware.cpu.intel.microcodePackage = microcodeIntelFiltered;

  boot = {
    initrd = {
      # Lyra boots from a plain btrfs volume on NVMe; none of these features
      # are used before stage 2.
      services.lvm.enable = false;
      services.bcache.enable = false;
      systemd.tpm2.enable = false;

      # Avoid pulling in legacy SATA/PATA/MMC and HID modules. The hardware
      # configuration already lists the NVMe, USB and optical modules, early
      # i915 is configured separately, and btrfs is built into the kernel.
      includeDefaultModules = false;

      # Bootvine remains enabled for stage 2, but its initrd service is not
      # wanted; suppress only the executable from the initrd.
      systemd.suppressedStorePaths = [
        (lib.getExe config.services.bootvine.package)
      ];

      # Preserve the base stage-1 tooling and replace full btrfs-progs with the
      # slim package above. If initrd LVM/TPM support is re-enabled, its tools
      # must be added back here or this override removed.
      systemd.initrdBin = lib.mkForce [
        pkgs.coreutils
        config.boot.initrd.systemd.package
        config.boot.initrd.systemd.package.kmod
        pkgs.bashInteractive
        btrfsProgsInitrd
      ];
    };

    loader = {
      # Keep the menu hidden normally, but give a one-second window where any
      # key press reveals it as an emergency fallback.
      timeout = lib.mkForce 1;

      limine = {
        extraConfig = "quiet: yes";
        style = {
          wallpapers = lib.mkForce [
            "${limineWallpaper}/share/backgrounds/nixos/nix-wallpaper-gear-1080p.png"
          ];
        };
      };
    };
  };
}
