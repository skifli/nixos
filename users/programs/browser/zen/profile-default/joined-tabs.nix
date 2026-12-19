# Joined tabs create Zen split-view groups.
# Reference the final pin option IDs so Zen can derive them from their paths.
{ profileConfig }:
let
  pins = profileConfig.pins;

  mkJoinedTabs = builtins.mapAttrs (
    _: spec: {
      inherit (spec) id gridType;
      tabs = map (pinName: pins.${pinName}.id) spec.tabs;
    }
  );
in
mkJoinedTabs { }
