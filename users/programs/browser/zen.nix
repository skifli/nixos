{
  hostVars,
  inputs,
  pkgs,
  userVars,
  ...
}:
let
  primaryBrowser = builtins.elemAt userVars.programs.browsers 0;
  isAarch64Linux = pkgs.stdenv.hostPlatform.system == "aarch64-linux";
  focusGateHost = import ./zen/focus-gate-host.nix { inherit pkgs; };

  widevineGmpPath =
    pkgs.runCommand "widevine-gmp"
      {
        nativeBuildInputs = [ pkgs.patchelf ];
      }
      ''
        gmp="$out/gmp-widevinecdm/system-installed"
        mkdir -p "$gmp"

        cp "${pkgs.widevine-cdm}/share/google/chrome/WidevineCdm/_platform_specific/linux_arm64/libwidevinecdm.so" "$gmp/libwidevinecdm.so"
        chmod u+w "$gmp/libwidevinecdm.so"

        patchelf --set-rpath "${pkgs.nspr}/lib" "$gmp/libwidevinecdm.so"
        ln -s "${pkgs.widevine-cdm}/share/google/chrome/WidevineCdm/manifest.json" "$gmp/manifest.json"
      '';
in
{
  # Breaks stuff now apparently - https://github.com/0xc000022070/zen-browser-flake#missing-configuration-after-update
  # environment.variables.MOZ_LEGACY_PROFILES = 1; # Workaround for https://github.com/0xc000022070/zen-browser-flake/issues/63;

  nixpkgs.overlays = [
    (import ../../../overlays/zen-skip-unloaded-on-close.nix {
      inherit inputs;
      system = pkgs.stdenv.hostPlatform.system;
    })
  ];

  home-manager = {
    sharedModules = [ inputs.zen-browser.homeModules.beta ];

    users.${userVars.username} = { config, ... }: {
      imports = [ ./zen/activation-timing.nix ];

      home.packages = with pkgs; [
        kdePackages.kdialog
        speechd
      ];

      programs.zen-browser = {
        enable = true;

        # Set environment variables for the Zen Browser launcher (Linux only).
        # Useful for theming/rendering workarounds, e.g., forcing a readable GTK theme
        # under Wayland. See https://github.com/0xc000022070/zen-browser-flake/issues/290
        env =
          { }
          // pkgs.lib.optionalAttrs isAarch64Linux {
            MOZ_GMP_PATH = "${widevineGmpPath}/gmp-widevinecdm/system-installed";
          };

        # Native messaging hosts for browser-application communication
        # Reference: https://developer.mozilla.org/en-US/docs/Mozilla/Add-ons/WebExtensions/Native_messaging
        # Option 1: Via Home Manager
        # Source: https://github.com/0xc000022070/zen-browser-flake/blob/main/examples/14-native-messaging.nix
        nativeMessagingHosts = [
          pkgs.firefoxpwa
          focusGateHost
          # Vicinae browser-link; `enableFirefoxIntegration` only wires programs.firefox.
          inputs.vicinae.packages.${pkgs.stdenv.hostPlatform.system}.default
        ];

        # Auto sets up mimes etc https://github.com/0xc000022070/zen-browser-flake/blob/42f41abcef13dc81c85407b57aa1fd1bde46e46c/hm-module/default-browser.nix#L33
        setAsDefaultBrowser = primaryBrowser == "zen-beta" || primaryBrowser == "zen";
        enablePrivateDesktopEntry = true;

        policies = import ./zen/policies.nix { inherit hostVars pkgs; };
        languagePacks = [ hostVars.locale-simple ];

        # Overlay patches browser/omni.ja so closing the last loaded tab in a
        # space does not wake an unloaded tab. Passing unwrappedPackage skips
        # the module's own `.override` call, so mirror its policy and private
        # desktop entry overrides here.
        unwrappedPackage = pkgs.zen-beta-unwrapped.override {
          inherit (config.programs.zen-browser) policies enablePrivateDesktopEntry;
        };

        profiles.default = import ./zen/profile-default.nix {
          inherit hostVars inputs pkgs;
          profileConfig = config.programs.zen-browser.profiles.default;
        };
      };
    };
  };
}
