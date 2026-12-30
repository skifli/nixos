{
  config,
  hostVars,
  inputs,
  lib,
  options,
  usersVars,
  ...
}:
let
  # Location for encrypted secrets tracked in git.
  # Create these with `agenix -e`.
  secretsDir = ../../secrets;

  cfg = config.age;

  verbosityLevel =
    {
      quiet = 0;
      summary = 1;
      progress = 2;
      detailed = 3;
    }
    .${cfg.verbosity};

  enabledSecrets = lib.filter (secret: secret.enable) (builtins.attrValues cfg.secrets);

  sysusersEnabled =
    options.systemd ? sysusers
    && (
      config.systemd.sysusers.enable || (options.services ? userborn && config.services.userborn.enable)
    );

  # Host SSH identities are unencrypted, so age never needs a terminal here.
  # Use a bounded pool so early-boot decryption and rebuild activation overlap
  # without spawning every age process at once.
  parallelJobs = 4;
  agenixSecretsDir = toString cfg.secretsDir;
  agenixSecretsMountPoint = toString cfg.secretsMountPoint;
  agenixLocale = config.i18n.defaultLocale or "C";
  agenixIdentityPaths = map toString cfg.identityPaths;

  launchSecret =
    secret:
    let
      symlinkFlag = if secret.symlink then "1" else "0";
    in
    ''
      if (( ''${#_agenix_pids[@]} >= _agenix_parallel_jobs )); then
        _agenix_wait_one
      fi
      _agenix_launch_secret ${
        lib.escapeShellArg (toString secret.path)
      } ${lib.escapeShellArg (toString secret.file)} ${lib.escapeShellArg secret.mode} ${
        lib.escapeShellArg secret.name
      } ${symlinkFlag}
    '';

  linkPublishedSecret =
    secret:
    if secret.symlink && secret.path != "${agenixSecretsDir}/${secret.name}" then
      ''
        ln -sfT ${lib.escapeShellArg "${agenixSecretsDir}/${secret.name}"} ${
          lib.escapeShellArg (toString secret.path)
        }
      ''
    else
      "";

  installSecretsParallel = ''
    ${
      lib.optionalString (verbosityLevel >= 1) ''
        echo '[agenix] decrypting secrets...'
      ''
    }
    ${lib.concatMapStringsSep "\n" (path: ''
      if [ ! -f ${lib.escapeShellArg path} ]; then
        echo '[agenix] WARNING: config.age.identityPaths entry ${path} not present!' >&2
      fi
    '') agenixIdentityPaths}
    _agenix_verbosity=${toString verbosityLevel}
    _agenix_parallel_jobs=${toString parallelJobs}
    _agenix_age_bin=${lib.escapeShellArg (toString cfg.ageBin)}
    _agenix_secrets_dir=${lib.escapeShellArg agenixSecretsDir}
    _agenix_secrets_mount_point=${lib.escapeShellArg agenixSecretsMountPoint}
    _agenix_locale=${lib.escapeShellArg agenixLocale}
    _agenix_pids=()
    _agenix_failed=0

    IDENTITIES=()
    for _agenix_identity in ${lib.concatMapStringsSep " " lib.escapeShellArg agenixIdentityPaths}; do
      test -r "$_agenix_identity" || continue
      test -s "$_agenix_identity" || continue
      IDENTITIES+=(-i "$_agenix_identity")
    done
    if [ "''${#IDENTITIES[@]}" -eq 0 ]; then
      echo '[agenix] WARNING: no readable identities found!' >&2
    fi

    _agenix_install_secret() {
      _agenix_target_path="$1"
      _agenix_file="$2"
      _agenix_mode="$3"
      _agenix_name="$4"
      _agenix_symlink="$5"

      if [ "$_agenix_symlink" = 1 ]; then
        _truePath="''${_agenix_secrets_mount_point}/''${_agenix_generation}/''${_agenix_name}"
      else
        _truePath="''${_agenix_target_path}"
      fi
      if (( _agenix_verbosity >= 3 )); then
        echo "decrypting '$_agenix_file' to '$_truePath'..."
      fi
      _agenix_tmp_file="''${_truePath}.tmp"

      mkdir -p "$(dirname "$_truePath")"
      if [ "$_agenix_target_path" != "''${_agenix_secrets_dir}/''${_agenix_name}" ]; then
        mkdir -p "$(dirname "$_agenix_target_path")"
      fi

      umask u=r,g=,o=
      if [ ! -f "$_agenix_file" ]; then
        echo "[agenix] WARNING: encrypted file $_agenix_file does not exist!" >&2
        return 1
      fi
      if [ ! -d "$(dirname "$_agenix_tmp_file")" ]; then
        echo "[agenix] WARNING: $(dirname "$_agenix_tmp_file") does not exist!" >&2
        return 1
      fi
      LANG="$_agenix_locale" "$_agenix_age_bin" --decrypt "''${IDENTITIES[@]}" -o "$_agenix_tmp_file" "$_agenix_file"
      chmod "$_agenix_mode" "$_agenix_tmp_file"
      mv -f "$_agenix_tmp_file" "$_truePath"
    }

    _agenix_launch_secret() {
      (
        set -e
        trap - ERR
        _agenix_install_secret "$@"
      ) &
      _agenix_pids+=("$!")
    }

    _agenix_wait_one() {
      _agenix_pid="''${_agenix_pids[0]}"
      _agenix_pids=("''${_agenix_pids[@]:1}")
      if ! wait "$_agenix_pid"; then
        _agenix_failed=1
      fi
    }

    ${lib.concatMapStringsSep "\n" launchSecret enabledSecrets}

    for _agenix_pid in "''${_agenix_pids[@]}"; do
      if ! wait "$_agenix_pid"; then
        _agenix_failed=1
      fi
    done
    _agenix_pids=()

    if (( _agenix_failed )); then
      echo '[agenix] secret decryption failed; keeping the previous generation' >&2
      rm -rf "''${_agenix_secrets_mount_point}/''${_agenix_generation}"
      _agenix_generation="$(basename "$(readlink "$_agenix_secrets_dir")" || echo 0)"
      _status=1
      _localstatus=1
    else
      _agenix_generation="$(basename "$(readlink "$_agenix_secrets_dir")" || echo 0)"
      (( ++_agenix_generation ))
      ${
        lib.optionalString (verbosityLevel >= 2) ''
          echo "[agenix] symlinking new secrets to ''${_agenix_secrets_dir} (generation ''${_agenix_generation})..."
        ''
      }
      if ln -sfT "''${_agenix_secrets_mount_point}/''${_agenix_generation}" "$_agenix_secrets_dir"; then
        ${lib.concatMapStringsSep "\n" linkPublishedSecret enabledSecrets}
        if (( _agenix_generation > 1 )); then
          ${
            lib.optionalString (verbosityLevel >= 2) ''
              echo "[agenix] removing old secrets (generation $(( _agenix_generation - 1 )))..."
            ''
          }
          rm -rf "''${_agenix_secrets_mount_point}/$(( _agenix_generation - 1 ))"
        fi
      else
        echo '[agenix] failed to publish new secrets generation' >&2
        _status=1
        _localstatus=1
      fi
    fi
  '';

  # Helper for defining a per-host system secret if the encrypted file exists.
  mkHostSecret =
    hostname: name: extra:
    let
      file = secretsDir + "/${hostname}/${name}.age";
    in
    lib.mkIf (builtins.pathExists file) {
      "${hostname}-${name}" = {
        inherit file;
        owner = "root";
        group = "root";
        mode = "0400";
      }
      // extra;
    };

  # Helper for defining a per-user secret if the encrypted file exists.
  mkUserSecret =
    username: name: extra:
    let
      file = secretsDir + "/${username}/${name}.age";
    in
    lib.mkIf (builtins.pathExists file) {
      "${username}-${name}" = {
        inherit file;
        owner = username;
        group = "users";
        mode = "0400";
      }
      // extra;
    };

  # Helper for defining a per-user secret using a shared encrypted file.
  # secretName can preserve an existing agenix ID for shared host-level secrets.
  mkCommonUserSecret =
    username: name:
    extra@{
      secretName ? "${username}-${name}",
      ...
    }:
    let
      file = secretsDir + "/common/${name}.age";
    in
    lib.mkIf (builtins.pathExists file) {
      "${secretName}" = {
        inherit file;
        owner = username;
        group = "users";
        mode = "0400";
      }
      // lib.removeAttrs extra [ "secretName" ];
    };

  mkHostSecrets =
    hostname:
    lib.mkMerge [
      (mkHostSecret hostname "wifi.env" { })
      (mkHostSecret hostname "proxy-prefixes.env" { })
      (mkHostSecret hostname "xray-proxy.env" { })
      (mkCommonUserSecret (builtins.head hostVars.enabledUsers) "xilo-cache-netrc" {
        secretName = "xilo-cache-netrc";
        owner = "root";
        group = "root";
      })
      (mkCommonUserSecret (builtins.head hostVars.enabledUsers) "vnc-oracle" {
        secretName = "vnc-oracle";
      })
    ];

  mkUserSecrets =
    username: _userVars:
    lib.mkMerge [
      (mkUserSecret username "hashedPasswordFile" { })

      # Decrypt directly where apps expect them.
      (mkUserSecret username "github-credentials" {
        path = "/home/${username}/.git-credentials";
      })
      (mkUserSecret username "github-pat" { })
      (mkUserSecret username "anki-keyFile" { })
      (mkUserSecret username "anki-usernameFile" { })
      (mkCommonUserSecret username "agentrouter-api-key" {
        path = "/home/${username}/.local/share/secrets/agentrouter-api-key";
      })

      # --- Remote Desktop / VNC Secrets ---
      (mkUserSecret username "oracle-vnc-key" { })
      (mkUserSecret username "vnc-pis" { })

      # --- Misc ---
      (mkUserSecret username "cachix.dhall" {
        path = "/home/${username}/.config/cachix/cachix.dhall";
        mode = "0600";
      })
      # ntfy alert token
      (mkUserSecret username "ntfy-personal-token" { })
      (mkUserSecret username "wakatime.cfg" {
        path = "/home/${username}/.wakatime.cfg";
        mode = "0600";
      })
    ];

  rescuePasswordSecret =
    lib.mkIf (builtins.pathExists (secretsDir + "/rescue/hashedPasswordFile.age"))
      {
        "rescue-hashedPasswordFile" = {
          file = secretsDir + "/rescue/hashedPasswordFile.age";
          owner = "rescue";
          group = "users";
          mode = "0400";
        };
      };

  mkTmpfilesForUser = username: _userVars: [
    "d /home/${username}/.config 0700 ${username} users -"
    "d /home/${username}/.config/gh 0700 ${username} users -"
    "d /home/${username}/.config/cachix 0700 ${username} users -"
  ];
in
{
  imports = [ inputs.agenix.nixosModules.default ];

  age.secrets = lib.mkMerge (
    (lib.mapAttrsToList mkUserSecrets usersVars)
    ++ [ (mkHostSecrets hostVars.hostname) ]
    ++ [
      (mkHostSecrets hostVars.hostname)
      rescuePasswordSecret
    ]
  );

  system.activationScripts = lib.mkIf (cfg.enable && !sysusersEnabled) {
    agenixInstall.text = lib.mkForce installSecretsParallel;
  };

  systemd.tmpfiles.rules = lib.flatten (lib.mapAttrsToList mkTmpfilesForUser usersVars);
}
