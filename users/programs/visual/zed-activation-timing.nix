{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.zed-editor;
  jsonFormat = pkgs.formats.json { };
  json5 = pkgs.python3Packages.toPythonApplication pkgs.python3Packages.json5;

  # Mirror the upstream Zed module's mutable-file merge inputs so the generated
  # service runs the same mkImpureConfigMerger snippets that would otherwise run
  # during Home Manager activation.
  transformedMcpServers = lib.optionalAttrs (cfg.enableMcpIntegration && config.programs.mcp.enable) (
    lib.mapAttrs (
      name: server:
      (lib.optionalAttrs (server.command != null) { args = [ ]; })
      // (lib.hm.mcp.transformMcpServer {
        inherit server;
        extraTransforms = [
          (lib.hm.mcp.wrapEnvFilesCommand { inherit pkgs name; })
        ];
      })
    ) config.programs.mcp.servers
  );
  settingMcpServers = lib.attrByPath [ "context_servers" ] { } cfg.userSettings;
  mergedMcpServers = transformedMcpServers // settingMcpServers;
  mergedSettings =
    cfg.userSettings
    // (lib.optionalAttrs (builtins.length cfg.extensions > 0) {
      auto_install_extensions = lib.genAttrs cfg.extensions (_: true);
    })
    // (lib.optionalAttrs (mergedMcpServers != { }) {
      context_servers = mergedMcpServers;
    });

  mergers = [
    {
      name = "zedSettingsActivation";
      enabled = cfg.mutableUserSettings && mergedSettings != { };
      snippet = lib.hm.generators.mkImpureConfigMerger {
        inherit pkgs;
        format = "json";
        empty = "{}";
        jqOperation = "$dynamic * $static";
        path = "${config.xdg.configHome}/zed/settings.json";
        staticSettings = jsonFormat.generate "zed-user-settings" mergedSettings;
        reader = "${lib.getExe json5} --as-json";
      };
    }
    {
      name = "zedKeymapActivation";
      enabled = cfg.mutableUserKeymaps && cfg.userKeymaps != [ ];
      snippet = lib.hm.generators.mkImpureConfigMerger {
        inherit pkgs;
        format = "json";
        empty = "[]";
        jqOperation = "$dynamic + $static | group_by(.context) | map(reduce .[] as \$item ({}; . * \$item))";
        path = "${config.xdg.configHome}/zed/keymap.json";
        staticSettings = jsonFormat.generate "zed-user-keymaps" cfg.userKeymaps;
        reader = "${lib.getExe json5} --as-json";
      };
    }
    {
      name = "zedTasksActivation";
      enabled = cfg.mutableUserTasks && cfg.userTasks != [ ];
      snippet = lib.hm.generators.mkImpureConfigMerger {
        inherit pkgs;
        format = "json";
        empty = "[]";
        jqOperation = "$dynamic + $static | group_by(.label) | map(reduce .[] as \$item ({}; . * \$item))";
        path = "${config.xdg.configHome}/zed/tasks.json";
        staticSettings = jsonFormat.generate "zed-user-tasks" cfg.userTasks;
        reader = "${lib.getExe json5} --as-json";
      };
    }
    {
      name = "zedDebugActivation";
      enabled = cfg.mutableUserDebug && cfg.userDebug != [ ];
      snippet = lib.hm.generators.mkImpureConfigMerger {
        inherit pkgs;
        format = "json";
        empty = "[]";
        jqOperation = "$dynamic + $static | group_by(.label) | map(reduce .[] as \$item ({}; . * \$item))";
        path = "${config.xdg.configHome}/zed/debug.json";
        staticSettings = jsonFormat.generate "zed-user-debug" cfg.userDebug;
        reader = "${lib.getExe json5} --as-json";
      };
    }
  ];
  activeMergers = builtins.filter (merger: merger.enabled) mergers;

  zedUserConfigUpdate = pkgs.writeShellScript "zed-user-config-update" ''
    set -eu
    export PATH="${
      lib.makeBinPath [
        pkgs.coreutils
        pkgs.diffutils
      ]
    }:''${PATH:-}"

    errorEcho() {
      echo "$*" >&2
    }

    ${lib.concatMapStringsSep "\n" (merger: merger.snippet) activeMergers}
  '';
in
{
  # The merge is moved to a post-login service so Home Manager activation does
  # not block boot. Keep the activation entries as no-ops so existing DAG order
  # remains intact.
  home.activation = lib.mkMerge (
    map (
      merger:
      lib.mkIf merger.enabled {
        ${merger.name} = lib.mkForce (
          lib.hm.dag.entryAfter [
            "linkGeneration"
          ] "# Zed ${merger.name} is applied by zed-user-config-update.service.\n"
        );
      }
    ) mergers
  );

  systemd.user.services = lib.mkIf (activeMergers != [ ]) {
    zed-user-config-update = {
      Unit = {
        Description = "Merge Nix-generated Zed configuration into mutable user files";
        PartOf = [ "graphical-session-pre.target" ];
        Before = [ "graphical-session-pre.target" ];
      };
      Service = {
        Type = "oneshot";
        ExecStart = zedUserConfigUpdate;
      };
      Install.WantedBy = [ "graphical-session-pre.target" ];
    };
  };
}
