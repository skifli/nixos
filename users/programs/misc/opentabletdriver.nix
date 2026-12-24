{
  hostVars,
  lib,
  pkgs,
  pkgsUnstable,
  userVars,
  ...
}:
let
  parseMode =
    mode:
    let
      resolution = builtins.head (lib.splitString "@" mode);
      parts = lib.splitString "x" resolution;
    in
    {
      width = lib.toInt (builtins.elemAt parts 0);
      height = lib.toInt (builtins.elemAt parts 1);
    };

  # hostVars.outputs stores Niri logical coordinates: the mode is physical, so
  # divide by the output scale to match the layout size reported by OTD.
  outputGeometry = lib.mapAttrs (
    _: output:
    let
      mode = parseMode output.mode;
      scale = output.scale or 1.0;
      width = mode.width * 1.0 / scale;
      height = mode.height * 1.0 / scale;
    in
    {
      inherit width height;
      centerX = output.position.x + width / 2;
      centerY = output.position.y + height / 2;
    }
  ) hostVars.outputs;

  # orderedOutputs puts the focus-at-startup output first (the upper Acer on
  # lyra). Default the tablet to it, then cycle the other outputs first so the
  # first pen-button press switches away from the primary monitor and the
  # cycle eventually returns to it.
  primaryOutput = builtins.elemAt hostVars.orderedOutputs 0;
  primary = outputGeometry.${primaryOutput};
  cycleOutputs = (builtins.tail hostVars.orderedOutputs) ++ [ primaryOutput ];

  formatNumber =
    value:
    let
      rendered = builtins.toJSON value;
    in
    if lib.hasSuffix ".0" rendered then lib.removeSuffix ".0" rendered else rendered;

  joinValues = values: lib.concatMapStringsSep "," formatNumber values;

  # Monitor Toggle samples are relative to the default display:
  # offset = target centre - primary centre;
  # multiplier = target logical size / primary logical size.
  cycleOffsetX = map (name: outputGeometry.${name}.centerX - primary.centerX) cycleOutputs;
  cycleOffsetY = map (name: outputGeometry.${name}.centerY - primary.centerY) cycleOutputs;
  cycleWidthMultiplier = map (name: outputGeometry.${name}.width / primary.width) cycleOutputs;
  cycleHeightMultiplier = map (name: outputGeometry.${name}.height / primary.height) cycleOutputs;

  monitorToggleMetadata = {
    Name = "Monitor Toggle";
    Owner = "Kuuuube";
    Description = "Bindings for switching between monitors.";
    PluginVersion = "0.0.4.0";
    SupportedDriverVersion = "0.6.3.0";
    MaxSupportedDriverVersion = null;
    RepositoryUrl = "https://github.com/Kuuuube/Monitor_Toggle";
    DownloadUrl = "https://github.com/Kuuuube/Monitor_Toggle/releases/download/0.0.4/0.0.4_release_monitor_toggle.zip";
    CompressionFormat = "zip";
    SHA256 = "dd88e055e56dd8f938b90820e5277dbb8c0698d2656e9450bb9a811b33134bba";
    WikiUrl = "https://github.com/Kuuuube/Monitor_Toggle/blob/main/README.md";
    LicenseIdentifier = "GPL-3.0-only";
  };

  monitorToggleArchive = pkgs.fetchurl {
    url = monitorToggleMetadata.DownloadUrl;
    hash = "sha256-3YjgVeVt2Pk4uQgg5Sd9u4wGmNJlbpRQu5qBGzMTS7o=";
  };

  eraseButtonMetadata = {
    Name = "Erase Button";
    Owner = "clarence112";
    Description = "Bind a button to erase, for pens that are single-ended.";
    PluginVersion = "1.0.0";
    SupportedDriverVersion = "0.6.6.2";
    MaxSupportedDriverVersion = null;
    RepositoryUrl = "https://github.com/clarence112/OTD-Eraser-Button-Plugin";
    DownloadUrl = "https://github.com/clarence112/OTD-Eraser-Button-Plugin/releases/download/1.0.0/erase-button-0.6.6.2-1.0.0.zip";
    CompressionFormat = "zip";
    SHA256 = "4edf29da1e067e57dd9b7381f64bb92da5873189ab7931b40bc0f2d74ce5fef6";
    WikiUrl = null;
    LicenseIdentifier = "GPL-3.0-only";
  };

  eraseButtonArchive = pkgs.fetchurl {
    url = eraseButtonMetadata.DownloadUrl;
    hash = "sha256-Tt8p2h4Gflfdm3OB9ku5LaWHMYmreTG0C8Dy10zl/vY=";
  };

  # OTD's plugin loader only needs the assemblies in each plugin directory; keep
  # metadata.json alongside them so the GUI's plugin manager can identify them.
  monitorTogglePlugin = pkgs.runCommandLocal "opentabletdriver-plugin-monitor-toggle" { } ''
    mkdir -p "$out"
    ${pkgs.unzip}/bin/unzip -q -j ${monitorToggleArchive} monitor_toggle.dll -d "$out"
    cp ${pkgs.writeText "monitor-toggle-metadata.json" (builtins.toJSON monitorToggleMetadata)} "$out/metadata.json"
  '';

  eraseButtonPlugin = pkgs.runCommandLocal "opentabletdriver-plugin-erase-button" { } ''
    mkdir -p "$out"
    ${pkgs.unzip}/bin/unzip -q -j ${eraseButtonArchive} erase_button.dll -d "$out"
    cp ${pkgs.writeText "erase-button-metadata.json" (builtins.toJSON eraseButtonMetadata)} "$out/metadata.json"
  '';

  # Hold-to-draw in Wayscriber's light passthrough mode. OTD calls Press while
  # the primary pen barrel button is held, which removes the overlay's empty
  # input region, and Release afterwards, restoring click-through.
  wayscriberLightMetadata = {
    Name = "Wayscriber Light Draw";
    Owner = "ami";
    Description = "Bind a button to hold-to-draw in Wayscriber light passthrough mode.";
    PluginVersion = "1.0.0.0";
    SupportedDriverVersion = "0.6.7.0";
    MaxSupportedDriverVersion = null;
    RepositoryUrl = null;
    DownloadUrl = null;
    CompressionFormat = null;
    SHA256 = null;
    WikiUrl = null;
    LicenseIdentifier = "MIT";
  };

  wayscriberLightSource = pkgs.writeText "WayscriberLightBinding.cs" ''
    using System;
    using System.Diagnostics;
    using OpenTabletDriver.Plugin;
    using OpenTabletDriver.Plugin.Attributes;
    using OpenTabletDriver.Plugin.Tablet;

    namespace wayscriber_light;

    [PluginName("Wayscriber Light Draw")]
    public sealed class WayscriberLightBinding : IStateBinding
    {
        private const string Wayscriber = "${lib.getExe pkgsUnstable.wayscriber}";

        public void Press(TabletReference tablet, IDeviceReport report)
        {
            Run("--light-draw-on");
        }

        public void Release(TabletReference tablet, IDeviceReport report)
        {
            Run("--light-draw-off");
        }

        private static void Run(string argument)
        {
            try
            {
                var startInfo = new ProcessStartInfo(Wayscriber)
                {
                    UseShellExecute = false,
                    CreateNoWindow = true,
                };
                startInfo.ArgumentList.Add(argument);

                using var process = Process.Start(startInfo);
            }
            catch (Exception exception)
            {
                Log.Exception(exception);
            }
        }
    }
  '';

  wayscriberLightProject = pkgs.writeText "wayscriber_light.csproj" ''
    <Project Sdk="Microsoft.NET.Sdk">
      <PropertyGroup>
        <TargetFramework>net10.0</TargetFramework>
        <Nullable>enable</Nullable>
        <ImplicitUsings>enable</ImplicitUsings>
        <AssemblyName>wayscriber_light</AssemblyName>
        <RootNamespace>wayscriber_light</RootNamespace>
      </PropertyGroup>
      <ItemGroup>
        <Reference Include="OpenTabletDriver.Plugin">
          <HintPath>${pkgs.opentabletdriver}/lib/OpenTabletDriver/OpenTabletDriver.Plugin.dll</HintPath>
          <Private>false</Private>
        </Reference>
      </ItemGroup>
    </Project>
  '';

  wayscriberLightPlugin = pkgs.stdenvNoCC.mkDerivation {
    pname = "opentabletdriver-plugin-wayscriber-light";
    version = "1.0.0";
    dontUnpack = true;
    dontConfigureNuget = true;
    dontStrip = true;
    nativeBuildInputs = [ pkgs.dotnet-sdk_10 ];
    buildPhase = ''
      runHook preBuild
      cp ${wayscriberLightSource} WayscriberLightBinding.cs
      cp ${wayscriberLightProject} wayscriber_light.csproj
      export HOME="$TMPDIR"
      export DOTNET_CLI_HOME="$TMPDIR"
      dotnet build wayscriber_light.csproj -c Release -o out --nologo \
        -p:RestoreIgnoreFailedSources=true \
        -p:NuGetAudit=false \
        -p:ContinuousIntegrationBuild=true \
        -p:Deterministic=true \
        -nodeReuse:false
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      install -Dm755 out/wayscriber_light.dll "$out/wayscriber_light.dll"
      install -Dm644 ${pkgs.writeText "wayscriber-light-metadata.json" (builtins.toJSON wayscriberLightMetadata)} "$out/metadata.json"
      runHook postInstall
    '';
  };

  monitorToggleBinding = {
    Path = "monitor_toggle.monitor_toggle_binding";
    Settings = [
      {
        Property = "mode";
        Value = "Cycle";
      }
      {
        Property = "offset_x";
        Value = joinValues cycleOffsetX;
      }
      {
        Property = "offset_y";
        Value = joinValues cycleOffsetY;
      }
      {
        Property = "width_multiplier";
        Value = joinValues cycleWidthMultiplier;
      }
      {
        Property = "height_multiplier";
        Value = joinValues cycleHeightMultiplier;
      }
    ];
    Enable = true;
  };

  # Settings are derived from the host's monitor declarations in
  # hosts/<hostname>/variables.nix; changing output modes, scales or positions
  # updates the tablet mapping and express-key cycle automatically.
  settings = {
    Revision = "0.6.7";
    Profiles = [
      {
        Tablet = userVars.tablet.name;
        OutputMode = {
          Path = "OpenTabletDriver.Desktop.Output.AbsoluteMode";
          Settings = [ ];
          Enable = true;
        };
        Filters = [
          {
            Path = "BetterCalibrator.BetterCalibrator";
            Settings = [
              {
                Property = "ConfigString";
                Value = "";
              }
            ];
            Enable = false;
          }
          {
            Path = "erase_button.erase_button";
            Settings = [ ];
            Enable = true;
          }
          {
            Path = "monitor_toggle.monitor_toggle";
            Settings = [ ];
            Enable = true;
          }
        ];
        AbsoluteModeSettings = {
          Display = {
            Width = primary.width;
            Height = primary.height;
            X = primary.centerX;
            Y = primary.centerY;
            Rotation = 0.0;
          };
          Tablet = {
            Width = userVars.tablet.width;
            Height = userVars.tablet.height;
            X = userVars.tablet.width / 2;
            Y = userVars.tablet.height / 2;
            Rotation = 0.0;
          };
          EnableClipping = true;
          EnableAreaLimiting = false;
          LockAspectRatio = false;
        };
        RelativeModeSettings = {
          XSensitivity = 10.0;
          YSensitivity = 10.0;
          RelativeRotation = 0.0;
          RelativeResetDelay = "00:00:00.1000000";
        };
        Bindings = {
          TipActivationThreshold = 5.0;
          TipButton = {
            Path = "OpenTabletDriver.Desktop.Binding.AdaptiveBinding";
            Settings = [
              {
                Property = "Binding";
                Value = "Tip";
              }
            ];
            Enable = true;
          };
          EraserActivationThreshold = 1.0;
          EraserButton = {
            Path = "OpenTabletDriver.Desktop.Binding.AdaptiveBinding";
            Settings = [
              {
                Property = "Binding";
                Value = "Eraser";
              }
            ];
            Enable = true;
          };
          PenButtons = [
            {
              Path = "wayscriber_light.WayscriberLightBinding";
              Settings = [ ];
              Enable = true;
            }
            {
              Path = "erase_button.erase_button";
              Settings = [ ];
              Enable = true;
            }
          ];
          AuxButtons = [
            {
              Path = "OpenTabletDriver.Desktop.Binding.MouseScrollBinding";
              Settings = [
                {
                  Property = "Amount";
                  Value = 120;
                }
                {
                  Property = "Interval";
                  Value = 300;
                }
                {
                  Property = "Direction";
                  Value = "Vertical";
                }
              ];
              Enable = true;
            }
            {
              Path = "OpenTabletDriver.Desktop.Binding.MouseScrollBinding";
              Settings = [
                {
                  Property = "Direction";
                  Value = "Vertical";
                }
                {
                  Property = "Interval";
                  Value = 300;
                }
                {
                  Property = "Amount";
                  Value = -120;
                }
              ];
              Enable = true;
            }
            null
            null
            monitorToggleBinding
            null
            null
            null
            null
            null
          ];
          MouseButtons = [ ];
          MouseScrollUp = null;
          MouseScrollDown = null;
          WheelBindings = [ ];
          DisablePressure = false;
          DisableTilt = false;
          EnableDragBindings = false;
        };
      }
    ];
    LockUsableAreaDisplay = true;
    LockUsableAreaTablet = true;
    Tools = [ ];
  };
in
{
  home-manager.users.${userVars.username} = {
    home.packages = with pkgs; [
      opentabletdriver
    ];

    # Declarative OTD profile and plugins.
    xdg.configFile = {
      "OpenTabletDriver/settings.json".text = builtins.toJSON settings;
      "OpenTabletDriver/Plugins/Monitor Toggle".source = monitorTogglePlugin;
      "OpenTabletDriver/Plugins/Erase Button".source = eraseButtonPlugin;
      "OpenTabletDriver/Plugins/Wayscriber Light Draw".source = wayscriberLightPlugin;
    };
  };

  # Enable OpenTabletDriver
  hardware.opentabletdriver.enable = true;

  systemd.user.services.opentabletdriver = {
    after = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
  };
  # Till https://github.com/OpenTabletDriver/OpenTabletDriver/issues/4885 is resolved

  # Required by OpenTabletDriver
  hardware.uinput.enable = true;
  boot.kernelModules = [ "uinput" ];
}
