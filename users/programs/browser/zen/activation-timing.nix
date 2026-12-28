{
  config,
  lib,
  pkgs,
  ...
}:
let
  # Home Manager runs these fragments during boot activation. Move them to a
  # post-login user service so boot does not wait for profile updates and the
  # fragments still run before the graphical session starts Zen Browser. The
  # network-dependent Sine mods update stays on its post-login timer.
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

  zenProfileUpdateScript = pkgs.writeShellScript "zen-browser-profile-update" ''
    export PATH="${lib.makeBinPath [ pkgs.coreutils ]}:$PATH"
    VERBOSE_ECHO=echo
    ${lib.concatMapStringsSep "\n" (fragment: fragment.text) unguardedFragments}
    ${lib.optionalString (guardedFragments != [ ]) ''
      if ${lib.getExe pkgs.lsof} "${zenLockFile}" >/dev/null 2>&1; then
        echo "zen-browser: Zen Browser appears to be running; skipped: ${skippedSubjects}."
        echo "zen-browser: Close Zen Browser and restart the session to apply those changes."
      else
        ${lib.concatMapStringsSep "\n" (fragment: fragment.text) guardedFragments}
      fi
    ''}
  '';
in
{
  # Profile fragments are applied by zen-browser-profile-update.service; keep
  # an empty activation entry so the existing DAG ordering remains valid.
  home.activation.zen-browser-default = lib.mkForce (
    lib.hm.dag.entryAfter [
      "writeBoundary"
    ] "# Zen Browser profile fragments are applied by zen-browser-profile-update.service.\n"
  );

  systemd.user = {
    services = {
      zen-browser-profile-update = {
        Unit = {
          Description = "Apply Zen Browser profile updates";
          PartOf = [ "graphical-session-pre.target" ];
          Before = [ "graphical-session-pre.target" ];
        };
        Service = {
          Type = "oneshot";
          ExecStart = zenProfileUpdateScript;
        };
        Install.WantedBy = [ "graphical-session-pre.target" ];
      };
    }
    // lib.optionalAttrs (sineModsFragment != null) {
      zen-sine-mods-update = {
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
    };

    timers = lib.optionalAttrs (sineModsFragment != null) {
      # Tie the timer to the graphical session so it runs after login rather
      # than blocking boot, and does not start from an SSH-only user manager.
      zen-sine-mods-update = {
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
  };
}
