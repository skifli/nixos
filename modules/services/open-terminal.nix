{
  commonHostVars,
  hostVars,
  hostname,
  lib,
  pkgs,
  usersVars,
  ...
}:
let
  projectDirectory = "/var/lib/open-terminal-projects";
  credentialDirectory = "/var/lib/open-terminal-git-credentials";
  hostSshEnabled = builtins.elem hostname [
    "lyra"
    "fydetabduo"
  ];
  hostSshKeySecretName = "open-terminal-host-ssh-${hostname}-key";
  hostSshApiKeySecretName = "open-terminal-host-ssh-${hostname}-api-key";
  hostSshStateDirectory = "/var/lib/open-terminal-host-ssh";
  hostSshEnvironmentFile = "${hostSshStateDirectory}/open-terminal.env";
  hostSshTargets = [
    "oracle-nix"
    "lyra"
    "fydetabduo"
    "pifi"
    "pistor"
  ];
  hostSshConfig = pkgs.writeText "open-terminal-host-ssh-config" ''
    ${lib.concatMapStringsSep "\n" (target: ''
      Host ${target}
        HostName ${commonHostVars.tailscaleDevices.${target}.address}
        User openwebui
        IdentitiesOnly yes
        IdentityFile /run/secrets/openwebui-host-ssh-key
        HostKeyAlias ${target}
        UserKnownHostsFile /home/user/.ssh/known_hosts
        GlobalKnownHostsFile /dev/null
        StrictHostKeyChecking yes
        BatchMode yes
        ConnectTimeout 5
    '') hostSshTargets}
  '';
  hostSshKnownHosts = pkgs.writeText "open-terminal-host-ssh-known-hosts" ''
    oracle-nix ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMSt13XrRV62tm73Tc6NjGM04eQpH9I8gc1lqFMBdrFw
    lyra ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILLoR4r2C+luZVCcMqfbhKx23YS3MAnZTxgMZzUXoRkl
    fydetabduo ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMU8pSmOB4dBX3JwGcgMCmmxVc/iwewNXH9JofEUA+8G
    pifi ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHCihsHCfPeiCYYxiJHdy7dKmHD66TffiqgPjNF4pp5H
    pistor ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIK5GOL09pHF875dErOS/kS65laXq/jxvBrNi/Hhr9lmG
  '';
  hostSshConfigDirectory = pkgs.runCommand "open-terminal-host-ssh-config" { } ''
    mkdir -p "$out"
    cp ${hostSshConfig} "$out/config"
    cp ${hostSshKnownHosts} "$out/known_hosts"
  '';
  device =
    {
      lyra = {
        imageDigest = "sha256:9c7f03281e8f83ff708ed26a10394631e91d5568910cb2a6c92d91857e219371";
      };
      fydetabduo = {
        imageDigest = "sha256:cbd5340508cfd08c5940621e390bcdae0aee49c23ae9a11754e5e0349e211b66";
      };
    }
    .${hostname} or null;
  openTerminalImageTag = "0.18.0-nix-${
    builtins.substring 0 12 (
      builtins.hashString "sha256" (
        builtins.readFile ./open-terminal-image/Dockerfile + device.imageDigest
      )
    )
  }";
  terminalUsername = builtins.head hostVars.enabledUsers;
  gitIdentity = usersVars.${terminalUsername}.git;
  gitConfigDirectory = pkgs.writeTextDir "gitconfig/open-terminal.conf" ''
    [user]
      name = ${gitIdentity.name}
      email = ${gitIdentity.email}

    # Keep submodule URLs in the shared live checkout in the HTTPS form from
    # .gitmodules. Rewrite only the transport inside this container, where the
    # read-only deploy key is available through the SSH alias below.
    [url "git@github-zen-profile-default:skifli/zen-profile-default.git"]
      insteadOf = https://github.com/skifli/zen-profile-default
      insteadOf = https://github.com/skifli/zen-profile-default.git
  '';
  gitIdentityConfigDirectory = pkgs.writeTextDir "gitconfig/user.conf" ''
    [user]
      name = ${gitIdentity.name}
      email = ${gitIdentity.email}
  '';
  nixosSource =
    {
      lyra = "/home/ami/nixos";
      fydetabduo = "/home/fynix/nixos";
    }
    .${hostname} or null;
  zenProfileSubmodulePath = "users/programs/browser/zen/profile-default/hidden";
  zenProfileContainerPath = "/projects/nixos/${zenProfileSubmodulePath}";
  zenProfileWorkspacePath = "${projectDirectory}/zen-profile-default";
  tailscaleAddress = commonHostVars.tailscaleDevices.${hostname}.address;
  terminalContext = ''
    This Open Terminal session runs in a container connected to ${hostname}. Its shell hostname describes the container, not necessarily the physical device. Verify the target before host-specific work.
    ${
      if hostname == "lyra" then
        "Lyra is the desktop workstation. /projects/nixos is the live local checkout at /home/ami/nixos for the public skifli/nixos repository."
      else
        "FydeTab Duo is the tablet. /projects/nixos is the live local checkout at /home/fynix/nixos for the public skifli/nixos repository; its hardware base comes from NixOnFyde/fyde-nix."
    }
    /projects/zen-profile-default is a symlink to the hidden Zen profile Git submodule inside /projects/nixos. Editing it changes the same submodule in ~/nixos; inspect both the parent repository and submodule status separately.
    Inspect the target directory and git status before editing, and preserve unrelated changes. Never read or print secret files, keys, tokens, or passwords. Do not commit, push, rebuild, restart, or deploy unless the user explicitly asks.
  '';
  githubSshConfig = pkgs.writeText "open-terminal-github-ssh-config" ''
    Host github-sernix
      HostName github.com
      User git
      IdentitiesOnly yes
      IdentityFile /run/secrets/github/sernix
      HostKeyAlias github.com
      UserKnownHostsFile /run/secrets/github/known_hosts
      GlobalKnownHostsFile /dev/null
      StrictHostKeyChecking yes
      BatchMode yes
    Host github-oracle-vps
      HostName github.com
      User git
      IdentitiesOnly yes
      IdentityFile /run/secrets/github/oracle-vps
      HostKeyAlias github.com
      UserKnownHostsFile /run/secrets/github/known_hosts
      GlobalKnownHostsFile /dev/null
      StrictHostKeyChecking yes
      BatchMode yes
    Host github-zen-profile-default
      HostName github.com
      User git
      IdentitiesOnly yes
      IdentityFile /run/secrets/github/zen-profile-default
      HostKeyAlias github.com
      UserKnownHostsFile /run/secrets/github/known_hosts
      GlobalKnownHostsFile /dev/null
      StrictHostKeyChecking yes
      BatchMode yes
  '';
  githubKnownHosts = pkgs.writeText "open-terminal-github-known-hosts" ''
    github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl
  '';
  prepareGitCredentials = pkgs.writeShellScript "prepare-open-terminal-git-credentials" ''
    set -euo pipefail
    ${pkgs.coreutils}/bin/install -d -o 1000 -g 1000 -m 0700 ${credentialDirectory}
    for key in sernix oracle-vps zen-profile-default; do
      file=${credentialDirectory}/$key
      if [ ! -s "$file" ]; then
        echo "Required read-only GitHub deploy key is missing: $file" >&2
        exit 1
      fi
      ${pkgs.coreutils}/bin/chown 1000:1000 "$file"
      ${pkgs.coreutils}/bin/chmod 0400 "$file"
    done
    ${pkgs.coreutils}/bin/install -o 1000 -g 1000 -m 0600 ${githubSshConfig} ${credentialDirectory}/config
    ${pkgs.coreutils}/bin/install -o 1000 -g 1000 -m 0600 ${githubKnownHosts} ${credentialDirectory}/known_hosts
  '';
  prepareWorkspace = pkgs.writeShellScript "prepare-open-terminal-workspace" ''
    set -euo pipefail
    ${pkgs.coreutils}/bin/install -d -o 1000 -g 1000 -m 0750 ${projectDirectory}
    submodule_source=${nixosSource}/${zenProfileSubmodulePath}
    workspace_alias=${zenProfileWorkspacePath}
    container_target=${zenProfileContainerPath}
    if [ ! -d "$submodule_source" ]; then
      echo "The live Zen profile submodule is missing: $submodule_source" >&2
      exit 1
    fi
    if [ -L "$workspace_alias" ]; then
      if [ "$(${pkgs.coreutils}/bin/readlink "$workspace_alias")" != "$container_target" ]; then
        echo "The Zen profile workspace alias points somewhere unexpected: $workspace_alias" >&2
        exit 1
      fi
    elif [ -e "$workspace_alias" ]; then
      echo "Refusing to replace an existing Zen profile workspace directory: $workspace_alias" >&2
      exit 1
    else
      # Keep Git's relative .git pointer valid by resolving through the mounted
      # NixOS checkout instead of bind-mounting the nested submodule elsewhere.
      ${pkgs.coreutils}/bin/ln -s "$container_target" "$workspace_alias"
    fi
  '';
  prepareOpenTerminalImage = pkgs.writeShellScript "prepare-open-terminal-nix-tools-image" ''
    set -euo pipefail
    export PATH="${pkgs.buildah}/bin:${pkgs.podman}/bin:$PATH"
    image=local/open-terminal:${openTerminalImageTag}
    if ! ${pkgs.podman}/bin/podman image inspect "$image" >/dev/null 2>&1; then
      ${pkgs.podman}/bin/podman build \
        --build-arg "OPEN_TERMINAL_BASE_IMAGE=ghcr.io/open-webui/open-terminal:0.18.0@${device.imageDigest}" \
        --tag "$image" \
        --file ${./open-terminal-image/Dockerfile} \
        ${./open-terminal-image}
    fi
  '';
  prepareOpenTerminal = pkgs.writeShellScript "prepare-open-terminal" ''
    set -euo pipefail
    ${pkgs.coreutils}/bin/install -d -m 0700 /var/lib/open-terminal
    if ! ${pkgs.coreutils}/bin/test -s /var/lib/open-terminal/api-key; then
      umask 077
      ${pkgs.openssl}/bin/openssl rand -hex 32 > /var/lib/open-terminal/api-key
    fi
    ${pkgs.coreutils}/bin/chmod 0600 /var/lib/open-terminal/api-key
    printf 'OPEN_TERMINAL_API_KEY=%s\n' "$(${pkgs.coreutils}/bin/cat /var/lib/open-terminal/api-key)" > /var/lib/open-terminal/open-terminal.env
    ${pkgs.coreutils}/bin/chmod 0600 /var/lib/open-terminal/open-terminal.env
  '';
  waitForTailscale = pkgs.writeShellScript "wait-for-open-terminal-tailscale" ''
    set -euo pipefail
    for attempt in $(${pkgs.coreutils}/bin/seq 1 120); do
      if ${pkgs.tailscale}/bin/tailscale ip -4 2>/dev/null | ${pkgs.gnugrep}/bin/grep -Fxq ${tailscaleAddress}; then
        exit 0
      fi
      ${pkgs.coreutils}/bin/sleep 1
    done
    echo "Tailscale address ${tailscaleAddress} did not become available" >&2
    exit 1
  '';
  # The upstream OCI module generates ExecStop from preStop. Podman can return
  # 125 from `podman stop` when tearing down an already-stopping container's
  # network namespace at shutdown, which would mark the unit failed even though
  # the container stopped. Ignore only that cleanup status; real failures still
  # fail the unit.
  podmanStopToleratingCleanupError =
    cidFile:
    lib.mkForce ''
      if podman stop --ignore --cidfile=${cidFile}; then
        :
      else
        status=$?
        if [ "$status" -ne 125 ]; then
          exit "$status"
        fi
        echo "podman stop returned 125 during shutdown cleanup; continuing" >&2
      fi
    '';
in
{
  config = lib.mkIf (device != null) {
    age.secrets.${hostSshKeySecretName} = lib.mkIf hostSshEnabled {
      file = ../../secrets/open-terminal-host-ssh-${hostname}-key.age;
      owner = "1000";
      group = "1000";
      mode = "0400";
    };
    age.secrets.${hostSshApiKeySecretName} = lib.mkIf hostSshEnabled {
      file = ../../secrets/open-terminal-host-ssh-${hostname}-api-key.age;
      owner = "root";
      group = "root";
      mode = "0400";
    };

    virtualisation.podman.enable = true;
    virtualisation.oci-containers.backend = "podman";
    networking.firewall.interfaces.tailscale0.allowedTCPPorts = lib.mkIf hostSshEnabled [ 8001 ];
    virtualisation.oci-containers.containers.open-terminal = {
      # Started by a timer so container startup does not hold up boot targets.
      autoStart = false;
      image = "local/open-terminal:${openTerminalImageTag}";
      ports = [ "${tailscaleAddress}:8000:8000" ];
      environment = {
        OPEN_TERMINAL_CORS_ALLOWED_ORIGINS = "https://oracle-nix.tail1b960.ts.net:9443";
        GIT_CONFIG_GLOBAL = "/run/open-terminal-git-identity/user.conf";
        GIT_CONFIG_SYSTEM = "/run/open-terminal-gitconfig/open-terminal.conf";
        GIT_CONFIG_COUNT = "1";
        GIT_CONFIG_KEY_0 = "credential.helper";
        GIT_CONFIG_VALUE_0 = "";
        GIT_SSH_COMMAND = "ssh -F /run/secrets/github/config";
        GIT_TERMINAL_PROMPT = "1";
        OPEN_TERMINAL_START_DIR = "/projects";
        OPEN_TERMINAL_FILE_BROWSER_ROOT = "/projects";
        OPEN_TERMINAL_FILE_BROWSER = "true";
        OPEN_TERMINAL_COMMAND_TIMEOUT = "5";
        OPEN_TERMINAL_INFO = terminalContext;
      };
      environmentFiles = [ "/var/lib/open-terminal/open-terminal.env" ];
      volumes = [
        "open-terminal-data:/home/user"
        "${projectDirectory}:/projects"
        "${nixosSource}:/projects/nixos"
        "${credentialDirectory}:/run/secrets/github:ro"
        "${gitConfigDirectory}/gitconfig:/run/open-terminal-gitconfig:ro"
        "${gitIdentityConfigDirectory}/gitconfig:/run/open-terminal-git-identity:ro"
      ];
      extraOptions = [
        "--init"
        "--security-opt=no-new-privileges:true"
      ]
      ++
        lib.optionals
          (builtins.elem hostname [
            "lyra"
            "fydetabduo"
          ])
          [
            # Reserve a different address from the Host SSH container's restricted
            # source IP, so Podman cannot allocate the same address dynamically.
            "--ip=10.88.0.2"
          ];
    };

    virtualisation.oci-containers.containers.open-terminal-host-ssh = lib.mkIf hostSshEnabled {
      # Started by a timer so container startup does not hold up boot targets.
      autoStart = false;
      image = "local/open-terminal:${openTerminalImageTag}";
      ports = [ "${tailscaleAddress}:8001:8000" ];
      environment = {
        OPEN_TERMINAL_CORS_ALLOWED_ORIGINS = "https://oracle-nix.tail1b960.ts.net:9443";
        GIT_CONFIG_GLOBAL = "/run/open-terminal-git-identity/user.conf";
        OPEN_TERMINAL_FILE_BROWSER = "true";
        OPEN_TERMINAL_INFO = ''
          This is the Host SSH terminal for ${hostname}. It shares this backend's /projects workspace and connects as the unprivileged `openwebui` account. Target aliases are `oracle-nix`, `lyra`, `fydetabduo`, `pifi`, and `pistor`; commands run only on the named target. Local commands, file reads, and other tools run inside this container and follow the chat's normal permission mode; selecting this backend alone must not trigger approval. The central Open WebUI risk reviewer checks direct SSH commands: requested read-only checks and clearly requested reversible edits in the named project checkout may run automatically. Sudo, secrets, destructive or production changes, service changes, builds, deployment, reboots, unclear scope, and reviewer failures pause for my approval. Browser notifications are sent only for those pending approvals. The UI adds a concise `Review hint` when my approval is needed; rely on it and do not add a separate assistant preface that repeats the target, command, or effect. Use `run_command` with a direct SSH command and a remote command; avoid interactive SSH and shell wrappers so the approval gate can identify it. After success, use the result and do not repeat the same SSH command in this response. The target accounts have no sudo or trusted Nix access. Never read, print, or expose SSH-key or API-key secret files.
        '';
        OPEN_TERMINAL_EXECUTE_TIMEOUT = "5";
        OPEN_TERMINAL_START_DIR = "/projects";
        OPEN_TERMINAL_FILE_BROWSER_ROOT = "/projects";
      };
      environmentFiles = [ hostSshEnvironmentFile ];
      volumes = [
        "open-terminal-host-ssh-data:/home/user"
        "${projectDirectory}:/projects"
        "${nixosSource}:/projects/nixos"
        "${gitIdentityConfigDirectory}/gitconfig:/run/open-terminal-git-identity:ro"
        "${hostSshConfigDirectory}:/home/user/.ssh:ro"
        "/run/agenix/${hostSshKeySecretName}:/run/secrets/openwebui-host-ssh-key:ro"
      ];
      extraOptions = [
        "--init"
        "--security-opt=no-new-privileges:true"
      ]
      ++ lib.optionals (hostname == "lyra") [ "--ip=10.88.0.3" ]
      ++ lib.optionals (hostname == "fydetabduo") [ "--ip=10.88.0.4" ];
    };

    systemd.timers.podman-open-terminal = {
      description = "Start Open Terminal shortly after boot";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "15s";
        Unit = "podman-open-terminal.service";
      };
    };

    systemd.timers.podman-open-terminal-host-ssh = lib.mkIf hostSshEnabled {
      description = "Start Open Terminal host SSH shortly after boot";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "20s";
        Unit = "podman-open-terminal-host-ssh.service";
      };
    };

    systemd.services.open-terminal-host-ssh-secrets = lib.mkIf hostSshEnabled {
      description = "Prepare the approval-gated Open Terminal host SSH API key";
      before = [ "podman-open-terminal-host-ssh.service" ];
      requiredBy = [ "podman-open-terminal-host-ssh.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        StateDirectory = "open-terminal-host-ssh";
        StateDirectoryMode = "0700";
      };
      script = ''
        set -euo pipefail
        printf 'OPEN_TERMINAL_API_KEY=%s\nOPEN_TERMINAL_START_DIR=/projects\nOPEN_TERMINAL_FILE_BROWSER_ROOT=/projects\nOPEN_TERMINAL_EXECUTE_TIMEOUT=5\n' \
          "$(</run/agenix/${hostSshApiKeySecretName})" > ${hostSshEnvironmentFile}
        ${pkgs.coreutils}/bin/chmod 0600 ${hostSshEnvironmentFile}
      '';
    };

    systemd.services.podman-open-terminal-host-ssh = lib.mkIf hostSshEnabled {
      wants = [
        "tailscaled.service"
        "podman-open-terminal.service"
      ];
      after = [
        "tailscaled.service"
        "podman-open-terminal.service"
        "open-terminal-host-ssh-secrets.service"
      ];
      requires = [
        "podman-open-terminal.service"
        "open-terminal-host-ssh-secrets.service"
      ];
      # The container process exits 143 after ExecStop at shutdown.
      serviceConfig.SuccessExitStatus = "143";
      preStop = podmanStopToleratingCleanupError "/run/open-terminal-host-ssh/ctr-id";
    };

    systemd.services.podman-open-terminal = {
      requires = [ "tailscaled.service" ];
      after = [ "tailscaled.service" ];
      preStop = podmanStopToleratingCleanupError "/run/open-terminal/ctr-id";
      serviceConfig = {
        # The container process exits 143 after ExecStop at shutdown.
        SuccessExitStatus = "143";
        ExecStartPre = lib.mkBefore [
          "+${prepareOpenTerminal}"
          "+${prepareGitCredentials}"
          "+${prepareWorkspace}"
          "+${prepareOpenTerminalImage}"
          "+${waitForTailscale}"
        ];
      };
    };
  };
}
