{
  hostVars,
  inputs,
  pkgs,
  profileConfig,
  ...
}:
let
  settings = import ./profile-default/settings.nix { inherit hostVars; };
  bookmarks = import ./profile-default/bookmarks.nix;
  search = import ./profile-default/search.nix { inherit pkgs; };
  containers = import ./profile-default/hidden/containers.nix;
  pins = import ./profile-default/hidden/pins.nix { inherit profileConfig; };
  liveFolders = import ./profile-default/hidden/live-folders.nix { inherit profileConfig; };
  joinedTabs = import ./profile-default/joined-tabs.nix { inherit profileConfig; };
  presets = import ./profile-default/presets.nix;
  spaces = import ./profile-default/hidden/spaces.nix;
  spaceRouting = import ./profile-default/hidden/space-routing.nix;

  keyboardShortcutsSpec = import ./profile-default/keyboard-shortcuts.nix;
  extraConfig = import ./profile-default/extra-config.nix { inherit inputs; };

  profileId = 0;
  profileName = "default";
in
{
  id = profileId;
  name = profileName;
  isDefault = true;

  containersForce = true; # Delete containers not declared in ./hidden/containers.nix

  pinsForce = true;
  pinsForceAction = "remove"; # Delete undeclared pinned or essential tabs from the session.

  spacesForce = true; # Delete spaces not declared in ./hidden/spaces.nix

  inherit
    settings
    bookmarks
    search
    containers
    pins
    joinedTabs
    presets
    spaces
    spaceRouting
    liveFolders
    ;

  inherit (keyboardShortcutsSpec) keyboardShortcuts;

  sine = {
    enable = true;
    mods = import ./profile-default/mods.nix;
  };

  inherit extraConfig;
  userChrome = import ./profile-default/userChrome.nix;
}
