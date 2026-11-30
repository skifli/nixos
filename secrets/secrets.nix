let
  /*
    Public keys (recipients) that can decrypt secrets.

    How to get a key:
    - For a NixOS host identity (recommended for this repo):
      `sudo cat /etc/ssh/ssh_host_ed25519_key.pub`

      Then paste the `ssh-ed25519 ...` line below.

    Notes:
    - This file contains only public keys; it is safe to commit.
    - Add more recipients if you want multiple machines/users to decrypt.
  */
  # Raspberry Pi / pifi
  # pifi = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOhF6vPHavSoFf/TiQI8fc4rHsplwe7ucGFhX5g/oaMY root@raspberrypi";
  # Desktop / lyra
  lyra = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILLoR4r2C+luZVCcMqfbhKx23YS3MAnZTxgMZzUXoRkl root@lyra";
  fydetabduo = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMU8pSmOB4dBX3JwGcgMCmmxVc/iwewNXH9JofEUA+8G root@fydetabduo";
  oracle-nix = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMSt13XrRV62tm73Tc6NjGM04eQpH9I8gc1lqFMBdrFw root@oracle-nix";

  # Personal key
  ami = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIM00chXNLX0Mdss+qEVuYmoIDVgJNY2AqyGIEgn0Z48I ami@lyra";
  fynix = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPLjuhLizbbD7biJR6CBnal8duh68uFkC5u78uxEa02Z fynix@fydetabduo";

  /*
    all = [
      pifi
      lyra
      ami
    ];
  */

  # The lyra host must be able to decrypt these during activation.
  # ami is included so the personal key can edit/re-encrypt them.
  amiOnLyra = [
    lyra
    ami
  ];

  # The fydetabduo host must be able to decrypt these during activation.
  # fynix is included so the personal key can edit/re-encrypt them.
  fynixOnFydetabduo = [
    fydetabduo
    fynix
  ];

  # Rescue password is only needed on lyra and fydetab, and ami and fynix for administration.
  rescueRecipients = [
    lyra
    fydetabduo

    ami
    fynix
  ];
  /*
    HOW TO USE:
    1. Run commands from the ROOT of this repository (`nixos`); agenix discovers
       `agenix-rules.nix` there, which imports this file.
    2. Add secret entries to `secrets/secrets.nix` FIRST (ahoy).
    3. Register secrets in `modules/core/agenix.nix` SECOND.
    4. THEN create and edit the encrypted files - e.g., `agenix -e secrets/ami/vnc-pis.age`
  */
in
{
  # Per host secrets (filenames match secrets/<host>/<name>.age)
  "secrets/lyra/wifi.env.age".publicKeys = amiOnLyra;
  "secrets/fydetabduo/proxy-prefixes.env.age".publicKeys = fynixOnFydetabduo;
  "secrets/fydetabduo/wifi.env.age".publicKeys = fynixOnFydetabduo;
  "secrets/fydetabduo/xray-proxy.env.age".publicKeys = fynixOnFydetabduo;

  # Per-user secrets (filenames match secrets/<user>/<name>.age)
  "secrets/ami/hashedPasswordFile.age".publicKeys = amiOnLyra;
  "secrets/ami/github-credentials.age".publicKeys = amiOnLyra;
  "secrets/ami/github-pat.age".publicKeys = amiOnLyra;
  "secrets/ami/gh-hosts.yml.age".publicKeys = amiOnLyra;
  "secrets/ami/anki-keyFile.age".publicKeys = amiOnLyra;
  "secrets/ami/anki-usernameFile.age".publicKeys = amiOnLyra;
  "secrets/ami/cachix.dhall.age".publicKeys = amiOnLyra;
  "secrets/ami/oracle-vnc-key.age".publicKeys = amiOnLyra;
  "secrets/ami/vnc-pis.age".publicKeys = amiOnLyra;
  "secrets/ami/ntfy-personal-token.age".publicKeys = amiOnLyra;
  "secrets/ami/wakatime.cfg.age".publicKeys = amiOnLyra;

  "secrets/fynix/hashedPasswordFile.age".publicKeys = fynixOnFydetabduo;
  "secrets/fynix/github-credentials.age".publicKeys = fynixOnFydetabduo;
  "secrets/fynix/github-pat.age".publicKeys = fynixOnFydetabduo;
  "secrets/fynix/gh-hosts.yml.age".publicKeys = fynixOnFydetabduo;
  "secrets/fynix/anki-keyFile.age".publicKeys = fynixOnFydetabduo;
  "secrets/fynix/anki-usernameFile.age".publicKeys = fynixOnFydetabduo;
  "secrets/fynix/cachix.dhall.age".publicKeys = fynixOnFydetabduo;
  "secrets/fynix/ntfy-personal-token.age".publicKeys = fynixOnFydetabduo;
  "secrets/fynix/oracle-vnc-key.age".publicKeys = fynixOnFydetabduo;
  "secrets/fynix/vnc-pis.age".publicKeys = fynixOnFydetabduo;
  "secrets/fynix/wakatime.cfg.age".publicKeys = fynixOnFydetabduo;

  # Misc secrets
  "secrets/rescue/hashedPasswordFile.age".publicKeys = rescueRecipients;

  # Read-only credentials for the Sernix and Oracle.
  # Both desktop hosts use the same encrypted netrc for Nix daemon downloads.
  "secrets/common/xilo-cache-netrc.age".publicKeys = amiOnLyra ++ fynixOnFydetabduo;
  "secrets/common/vnc-oracle.age".publicKeys = amiOnLyra ++ fynixOnFydetabduo;

  # Lyra's SSH gateway key is readable only by Lyra and the admins.
  "secrets/open-terminal-host-ssh-lyra-key.age".publicKeys = [
    lyra
    ami
  ];
  "secrets/open-terminal-host-ssh-lyra-api-key.age".publicKeys = [
    lyra
    oracle-nix
    ami
  ];
  # FydeTab's SSH gateway key is readable only by FydeTab Duo and the admins.
  "secrets/open-terminal-host-ssh-fydetabduo-key.age".publicKeys = [
    fydetabduo
    fynix
    ami
  ];
  # Oracle-nix also needs the gateway's API token for its machine registry.
  "secrets/open-terminal-host-ssh-fydetabduo-api-key.age".publicKeys = [
    fydetabduo
    oracle-nix
    ami
  ];
}
