{
  config,
  lib,
  pkgs,
  ...
}:
let
  # Upstream runs the network-dependent Sine mods update in the normal Home
  # Manager activation. Keep the other Zen fragments there (with their
  # browser-running lock check), but move the Sine update to a post-login user
  # timer so boot does not wait for store requests.
  zenProfile = "default";
  zenFragments = lib.attrByPath [ zenProfile ] [ ] config.programs.zen-browser.activationFragments;
  isSineModsFragment = fragment: lib.hasInfix "zen-sine-mods" fragment.text;
  sineModsFragment = lib.findFirst isSineModsFragment null zenFragments;
  keptFragments = lib.sort (a: b: a.priority < b.priority) (
    builtins.filter (fragment: !isSineModsFragment fragment) zenFragments
  );
  unguardedFragments = builtins.filter (fragment: !fragment.requiresLock) keptFragments;
  guardedFragments = builtins.filter (fragment: fragment.requiresLock) keptFragments;
  skippedSubjects = lib.concatStringsSep ", " (
    lib.unique (
      builtins.filter (subject: subject != null) (map (fragment: fragment.skipSubject) guardedFragments)
    )
  );
  zenLockFile = "${config.programs.zen-browser.profilesPath}/${
    config.programs.zen-browser.profiles.${zenProfile}.path
  }/.parentlock";
in
{
  # Mirror the upstream activation fragment runner without the Sine fragment,
  # preserving fragment order, browser-lock guarding and skip messages.
  home.activation.zen-browser-default = lib.mkForce (
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      ${lib.concatMapStringsSep "\n" (fragment: fragment.text) unguardedFragments}
      ${lib.optionalString (guardedFragments != [ ]) ''
        if ${lib.getExe pkgs.lsof} "${zenLockFile}" >/dev/null 2>&1; then
          echo "zen-browser: Zen Browser appears to be running; skipped: ${skippedSubjects}."
          echo "zen-browser: Close Zen Browser and rebuild to apply those changes."
        else
          ${lib.concatMapStringsSep "\n" (fragment: fragment.text) guardedFragments}
        fi
      ''}
    ''
  );

  systemd = lib.optionalAttrs (sineModsFragment != null) {
    user.services.zen-sine-mods-update = {
      Unit = {
        Description = "Update Zen Browser Sine mods";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Service = {
        Type = "oneshot";
        ExecStart = "${pkgs.writeShellScript "zen-sine-mods-update-service" ''
          VERBOSE_ECHO=echo
          ${sineModsFragment.text}
        ''}";
      };
    };

    # Tie the timer to the graphical session so it runs after login rather
    # than blocking boot, and does not start from an SSH-only user manager.
    user.timers.zen-sine-mods-update = {
      Unit = {
        Description = "Timer for updating Zen Browser Sine mods";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Timer = {
        OnActiveSec = "15s";
        AccuracySec = "5s";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
  };
}
