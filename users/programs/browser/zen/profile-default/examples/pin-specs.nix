# Pin specs define individual pin specifications (url, container, workspace, folder, isEssential).
# IDs are derived from the final `pins.<name>` paths; positions come from pin-order.nix.
{ profileConfig }:
let
  containers = import ./containers.nix;
  inherit (profileConfig) spaces;
  positions = import ./positions.nix;
  specs = {
    # Personal Space
    personal_home = {
      url = "https://example.com";
      container = containers.Personal.id;
      workspace = spaces.Personal.id;
      isEssential = true;
    };
    personal_docs = {
      url = "https://docs.example.com";
      container = containers.Personal.id;
      workspace = spaces.Personal.id;
      isEssential = true;
    };

    # Work Space
    work_dashboard = {
      url = "https://dashboard.example.com";
      container = containers.Work.id;
      workspace = spaces.Work.id;
      isEssential = true;
    };
    work_github = {
      url = "https://github.com";
      container = containers.Work.id;
      workspace = spaces.Work.id;
    };
    work_folder_github = {
      url = "https://github.com/example";
      container = containers.Work.id;
      workspace = spaces.Work.id;
      folder = "work_folder";
    };
    work_subfolder_prs = {
      url = "https://github.com/example/pulls";
      container = containers.Work.id;
      workspace = spaces.Work.id;
      folder = "work_subfolder";
    };

    # Research Space
    research_papers = {
      url = "https://scholar.google.com";
      container = containers.Research.id;
      workspace = spaces.Research.id;
    };
    research_folder_arxiv = {
      url = "https://arxiv.org";
      container = containers.Research.id;
      workspace = spaces.Research.id;
      folder = "research_folder";
    };
  };
in
builtins.mapAttrs (name: spec: spec // { position = positions.${name}; }) specs
