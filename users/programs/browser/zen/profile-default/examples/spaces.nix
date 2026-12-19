# Zen Spaces with custom gradient themes
# Spaces are workspaces for organizing tabs across different contexts.
# ⚠ Only if using spaces or spacesForce: close Zen before home-manager switch
# (activation script decompresses zen-sessions.jsonlz4, modifies with jq, recompresses)
#
# Space IDs are derived from attribute names; renaming one re-creates it and
# can lose its tabs. spacesForce removes undeclared old spaces.
let
  containers = import ./containers.nix;
in
{
  Personal = {
    icon = "🏠";
    position = 1;
    container = containers.Personal.id;
  };

  Work = {
    icon = "💼";
    position = 2;
    container = containers.Work.id;
  };

  Research = {
    icon = "🔬";
    position = 3;
    container = containers.Research.id;
  };
}
