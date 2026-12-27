{
  commonHostVars,
  inputs,
  pkgs,
  system,
  userVars,
  ...
}:
let
  wayshowkeyPkg = inputs.wayshowkey.packages.${pkgs.stdenv.hostPlatform.system}.default;
in
{
  imports = [ inputs.wayshowkey.nixosModules.${system}.default ];

  # Enable setuid wrapper for wayshowkey (required to read /dev/input events)
  programs.wayshowkey = {
    enable = true;
    package = wayshowkeyPkg;
  };

  home-manager.users.${userVars.username} = {
    # Provide a toggle helper script in PATH
    home.packages = [
      (pkgs.writeShellScriptBin "toggle-wayshowkey" ''
        if ${pkgs.procps}/bin/pgrep -x wayshowkey >/dev/null; then
            ${pkgs.procps}/bin/pkill -x wayshowkey
            ${pkgs.libnotify}/bin/notify-send -e -a wayshowkey -i "/home/${userVars.username}/.local/share/misc/keycap-asterisk-svgrepo-com.svg" -u low -t 1500 "Keystroke overlay" "Stopped wayshowkey"
        else
            /run/wrappers/bin/wayshowkey \
                -a bottom \
                -a right \
                -m 40 \
                -F '${commonHostVars.fonts.sansSerif.name} Bold 22' \
                -t 1200 \
                -l 650 \
                -M &
            ${pkgs.libnotify}/bin/notify-send -e -a wayshowkey -i "/home/${userVars.username}/.local/share/misc/keycap-asterisk-svgrepo-com.svg" -u low -t 1500 "Keystroke overlay" "Started wayshowkey"
        fi
      '')
    ];
  };
}
