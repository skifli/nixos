{
  lib,
  pkgs,
  hostVars,
  ...
}:
let
  # DRM fbdev sizes the visible console to the smallest enabled output so one
  # framebuffer can be panned across displays. With displays of different
  # resolutions that leaves the console (and TUI apps such as bootvine) sized to
  # the smaller screen and stuck in one corner of the larger one, even though the
  # virtual framebuffer already spans the larger screen. Expand the visible
  # console to that virtual size before bootvine starts.
  fbconMaxResolution = pkgs.writeShellApplication {
    name = "fbcon-max-resolution";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.fbset
    ];
    text = ''
      shopt -s nullglob

      for sysfs in /sys/class/graphics/fb*; do
        name="''${sysfs##*/}"
        dev="/dev/$name"
        [[ -e "$dev" ]] || continue

        IFS=, read -r virtual_width virtual_height < "$sysfs/virtual_size" || continue

        geometry="$(fbset -fb "$dev" -s || true)"
        if [[ "$geometry" =~ geometry[[:space:]]+([0-9]+)[[:space:]]+([0-9]+)[[:space:]]+([0-9]+)[[:space:]]+([0-9]+) ]]; then
          current_width="''${BASH_REMATCH[1]}"
          current_height="''${BASH_REMATCH[2]}"
          if (( current_width < virtual_width || current_height < virtual_height )); then
            fbset -fb "$dev" -a -xres "$virtual_width" -yres "$virtual_height" >/dev/null || true
          fi
        fi
      done
    '';
  };
in
{
  # Plymouth owns the initrd console, so keep bootvine to stage 2 only.
  services.bootvine.enable = true;
  boot.initrd.systemd.services.bootvine.wantedBy = lib.mkForce [ ];

  # Only Lyra has mixed-resolution displays; leave the single-display tablet's
  # boot path untouched.
  systemd.services.fbcon-max-resolution = lib.mkIf (hostVars.hostname == "lyra") {
    description = "Expand framebuffer consoles to the full virtual framebuffer";
    wantedBy = [ "sysinit.target" ];
    after = [
      "system.slice"
      "systemd-journald.socket"
    ];
    before = [ "bootvine.service" ];
    unitConfig = {
      DefaultDependencies = false;
      ConditionPathExists = "/dev/fb0";
    };
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = lib.getExe fbconMaxResolution;
    };
  };
}
