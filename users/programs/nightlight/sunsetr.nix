{
  hostVars,
  pkgs,
  userVars,
  ...
}:
{
  home-manager.users.${userVars.username} =
    { lib, ... }:
    let
      lat = toString hostVars.latitude;
      lon = toString hostVars.longitude;
    in
    {
      home.packages = [ pkgs.sunsetr ];

      systemd.user.services.sunsetr = {
        Unit = {
          Description = "Sunsetr daemon";
          PartOf = [ "graphical-session.target" ];
          After = [ "graphical-session.target" ];
        };
        Service = {
          Type = "simple";
          ExecStart = "${pkgs.sunsetr}/bin/sunsetr";
          Restart = "on-failure";
          RestartSec = "2s";
        };
        Install.WantedBy = [ "graphical-session.target" ];
      };

      home.activation.setSunsetrCoordinates = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        TARGET_FILE="$HOME/.config/sunsetr/sunsetr.toml"
        mkdir -p "$(dirname "$TARGET_FILE")"

        if [ ! -f "$TARGET_FILE" ]; then
          cat <<'EOF' > "$TARGET_FILE"
        latitude = ${lat}
        longitude = ${lon}
        EOF
        else
          CURRENT_LAT=$(grep -E '^latitude[[:space:]]*=' "$TARGET_FILE" | head -n1 || true)
          CURRENT_LON=$(grep -E '^longitude[[:space:]]*=' "$TARGET_FILE" | head -n1 || true)
          WANT_LAT="latitude = ${lat}"
          WANT_LON="longitude = ${lon}"

          if [ "$CURRENT_LAT" != "$WANT_LAT" ] || [ "$CURRENT_LON" != "$WANT_LON" ]; then
            if [ -n "$CURRENT_LAT" ]; then
              sed -i "s/^latitude.*/$WANT_LAT/" "$TARGET_FILE"
            else
              [ -z "$(tail -c 1 "$TARGET_FILE")" ] || printf '\n' >> "$TARGET_FILE"
              printf '%s\n' "$WANT_LAT" >> "$TARGET_FILE"
            fi
            if [ -n "$CURRENT_LON" ]; then
              sed -i "s/^longitude.*/$WANT_LON/" "$TARGET_FILE"
            else
              [ -z "$(tail -c 1 "$TARGET_FILE")" ] || printf '\n' >> "$TARGET_FILE"
              printf '%s\n' "$WANT_LON" >> "$TARGET_FILE"
            fi
            ${pkgs.systemd}/bin/systemctl --user try-restart sunsetr.service || true
          fi
        fi
      '';
    };
}
