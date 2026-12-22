# Zen 1.27.1b only skips explicitly unloaded tabs when another loaded tab
# remains, so closing the last loaded tab in a space wakes an unloaded tab.
# Patch `getTabsToExclude` in browser/omni.ja so unloaded tabs (explicit
# unloads, low-memory discards, and lazy session-restore tabs) are skipped
# when picking the next tab on close, falling back to Zen's hidden empty tab.
#
# TODO: Remove when upstream ships a fix that also covers pending tabs (see
# zen-browser/desktop#17316).
{ inputs, system }:
_final: prev:
let
  zenUnwrapped = inputs.zen-browser.packages.${system}.beta-unwrapped;
  patchScript = prev.writeText "zen-skip-unloaded-on-close.py" (
    builtins.readFile ./zen-skip-unloaded-on-close.py
  );
in
{
  zen-beta-unwrapped = zenUnwrapped.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      ${prev.python3}/bin/python3 ${patchScript} "$out"/lib/zen-bin-*/browser/omni.ja
    '';
  });
}
