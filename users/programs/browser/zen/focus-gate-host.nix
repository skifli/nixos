{ pkgs }:
let
  hostScript = pkgs.writeShellScript "focus-gate-native-host" ''
    exec ${pkgs.python3}/bin/python3 ${./focus-gate-host.py}
  '';
  manifest = pkgs.writeText "focus-gate-native-host.json" (
    builtins.toJSON {
      name = "focus_gate";
      description = "Focus Gate Pomodoro focus-state bridge";
      path = "${hostScript}";
      type = "stdio";
      allowed_extensions = [ "focus-gate@skifli.github.io" ];
    }
  );
in
pkgs.runCommand "focus-gate-native-host" { } ''
  mkdir -p "$out/lib/mozilla/native-messaging-hosts"
  cp ${manifest} "$out/lib/mozilla/native-messaging-hosts/focus_gate.json"
''
