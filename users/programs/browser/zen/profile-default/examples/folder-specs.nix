# --------------------------------------------------------------------------
# Folder specs use attribute-path IDs and hierarchy; positions come from pin-order.nix.
# --------------------------------------------------------------------------
{ profileConfig }:
let
  containers = import ./containers.nix;
  inherit (profileConfig) spaces;
  positions = import ./positions.nix;
  specs = {
    work_folder = {
      workspace = spaces.Work.id;
      container = containers.Work.id;
    };
    work_subfolder = {
      parent = "work_folder";
      workspace = spaces.Work.id;
      container = containers.Work.id;
    };
    research_folder = {
      workspace = spaces.Research.id;
      container = containers.Research.id;
    };
  };
in
builtins.mapAttrs (name: spec: spec // { position = positions.${name}; }) specs
