# kdeconnectd 26.04.3 aborts with "QThread: Destroyed while thread is still
# running" when its sendnotifications D-Bus listener thread stops (KDE bug
# 527975). Backport upstream commit 720de4dfd51df04a656458bfabe91299b34a7223,
# which fixes the thread lifetime and connection ownership.
#
# TODO: Remove when nixpkgs ships a kdeconnect-kde containing the fix.
_final: prev:
let
  sendNotificationsThreadPatch = prev.writeText "kdeconnect-sendnotifications-thread.patch" (
    builtins.readFile ./kdeconnect-sendnotifications-thread.patch
  );
in
{
  kdePackages = prev.kdePackages.overrideScope (
    _kdeFinal: kdePrev: {
      kdeconnect-kde = kdePrev.kdeconnect-kde.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ sendNotificationsThreadPatch ];
      });
    }
  );
}
