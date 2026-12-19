# Pinned tabs with groups, folders, and container assignment
# Pins can be organized in folders and assigned to specific containers/spaces.
# IDs are derived from the final `pins.<name>` attribute paths.
#
# ⚠ Only if using pins or pinsForce: close Zen before home-manager switch
# (activation script needs exclusive access to modify zen-sessions.jsonlz4)
{ profileConfig }:
let
  pinSpecs = import ./pin-specs.nix { inherit profileConfig; };
  folderSpecs = import ./folder-specs.nix { inherit profileConfig; };
  profilePins = profileConfig.pins;

  folderIds = {
    work_folder = profilePins."Work Folder".id;
    work_subfolder = profilePins."Work Subfolder".id;
    research_folder = profilePins."Research Folder".id;
  };

  mkFolder =
    spec:
    {
      inherit (spec)
        position
        workspace
        container
        ;
      isGroup = true;
      isFolderCollapsed = true;
      editedTitle = true;
    }
    // (if spec ? parent then { folderParentId = folderIds.${spec.parent}; } else { });

  folderObjects = builtins.mapAttrs (_: mkFolder) folderSpecs;

  mkPin =
    spec:
    {
      inherit (spec)
        position
        url
        container
        workspace
        ;
    }
    // (if spec ? folder then { folderParentId = folderIds.${spec.folder}; } else { })
    // (if spec ? isEssential then { inherit (spec) isEssential; } else { });

  pinObjects = builtins.mapAttrs (_: mkPin) pinSpecs;
in
{
  # Folders
  "Work Folder" = folderObjects.work_folder;
  "Work Subfolder" = folderObjects.work_subfolder;
  "Research Folder" = folderObjects.research_folder;

  # Pins
  "Personal Home" = pinObjects.personal_home;
  "Personal Docs" = pinObjects.personal_docs;
  "Work Dashboard" = pinObjects.work_dashboard;
  "Work GitHub" = pinObjects.work_github;
  "Work Folder GitHub" = pinObjects.work_folder_github;
  "Work Subfolder PRs" = pinObjects.work_subfolder_prs;
  "Research Papers" = pinObjects.research_papers;
  "Research Folder arXiv" = pinObjects.research_folder_arxiv;
}
