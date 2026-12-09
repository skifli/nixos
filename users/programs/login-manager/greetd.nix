{
  pkgs,
  userVars,
  ...
}:
{
  services = {
    greetd =
      let
        compositorCommand =
          if userVars.programs.compositor == "niri" then
            "${pkgs.niri}/bin/niri-session"
          else
            "${pkgs.${userVars.programs.compositor}}/bin/${userVars.programs.compositor}";

        # If a previous attempt left the graphical session targets active
        # without a compositor, clear them before retrying. Without this,
        # greetd's retries fail with "A compositor or graphical-session*
        # target is already active!" until the start limit is hit.
        # Only touch the targets when niri is not running, so a live session
        # is never stopped.
        startSession =
          if userVars.programs.compositor == "niri" then
            pkgs.writeShellScript "greetd-start-session" ''
              set -u

              if ! ${pkgs.systemd}/bin/systemctl --user is-active --quiet niri.service 2>/dev/null; then
                for unit in graphical-session.target graphical-session-pre.target; do
                  state=$(${pkgs.systemd}/bin/systemctl --user show -p ActiveState --value "$unit" 2>/dev/null || true)
                  case "$state" in
                    active|activating|reloading|deactivating)
                      ${pkgs.systemd}/bin/systemctl --user start --job-mode=replace-irreversibly niri-shutdown.target 2>/dev/null || true
                      ${pkgs.coreutils}/bin/sleep 1
                      break
                      ;;
                  esac
                done
              fi

              exec ${pkgs.uwsm}/bin/uwsm start ${compositorCommand}
            ''
          else
            "${pkgs.uwsm}/bin/uwsm start ${compositorCommand}";

        session = {
          command = startSession;
          user = userVars.username;
        };
      in
      {
        enable = true;
        settings = {
          default_session = session;
          # initial_session = session;
        };
      };

    # Unlocks the GPG keyring automatically on login
    # security.pam.services.greetd.enableGnomeKeyring = true;

    displayManager.autoLogin.enable = true;
    displayManager.autoLogin.user = userVars.username;
  };
}
