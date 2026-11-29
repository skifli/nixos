{ pkgs, ... }:
let
  shareAudioRouter = pkgs.writeShellScript "share-audio-router" ''
    exec ${pkgs.python3}/bin/python3 ${./share-audio-router.py} \
      ${pkgs.niri}/bin/niri \
      ${pkgs.pulseaudio}/bin/pactl
  '';
in
{
  # "Share Audio" collects the audio of whatever is being screencast, and
  # "Voice Mix" mixes it with the current default microphone. Point Discord's
  # input at "Monitor of Voice Mix".
  #
  # Do not make either sink the default sink/source: the microphone loopback
  # follows the default source, and the monitor loopback follows the default
  # sink, so making one of these the default would create a feedback loop.
  services.pipewire.extraConfig.pipewire."51-share-audio.conf" = {
    "context.objects" = [
      {
        factory = "adapter";
        args = {
          "factory.name" = "support.null-audio-sink";
          "node.name" = "share_audio";
          "node.description" = "Share Audio";
          "media.class" = "Audio/Sink";
          "object.linger" = true;
          "audio.position" = [
            "FL"
            "FR"
          ];
        };
      }
      {
        factory = "adapter";
        args = {
          "factory.name" = "support.null-audio-sink";
          "node.name" = "voice_mix";
          "node.description" = "Voice Mix";
          "media.class" = "Audio/Sink";
          "object.linger" = true;
          "audio.position" = [
            "FL"
            "FR"
          ];
        };
      }
    ];

    "context.modules" = [
      {
        name = "libpipewire-module-loopback";
        args = {
          "node.description" = "Share Audio -> Voice Mix";
          "capture.props" = {
            "target.object" = "share_audio";
            "stream.capture.sink" = true;
            "node.dont-fallback" = true;
            "node.linger" = true;
          };
          "playback.props" = {
            "target.object" = "voice_mix";
            "node.dont-fallback" = true;
            "node.linger" = true;
          };
        };
      }
      {
        name = "libpipewire-module-loopback";
        args = {
          "node.description" = "Microphone -> Voice Mix";
          "capture.props" = {
            "node.dont-reconnect" = false;
          };
          "playback.props" = {
            "target.object" = "voice_mix";
          };
        };
      }
      {
        name = "libpipewire-module-loopback";
        args = {
          "node.description" = "Share Audio Monitor";
          "capture.props" = {
            "target.object" = "share_audio";
            "stream.capture.sink" = true;
            "node.dont-fallback" = true;
            "node.linger" = true;
          };
          "playback.props" = { };
        };
      }
    ];
  };

  environment.systemPackages = [ pkgs.pulseaudio ];

  systemd.user.services.share-audio-router = {
    description = "Route screencast audio into the Share Audio sink";
    after = [
      "graphical-session.target"
      "pipewire-pulse.service"
    ];
    wants = [ "pipewire-pulse.service" ];
    partOf = [ "graphical-session.target" ];
    wantedBy = [ "graphical-session.target" ];
    serviceConfig = {
      Type = "simple";
      ExecStart = "${shareAudioRouter}";
      Restart = "on-failure";
      RestartSec = "2s";
    };
  };
}
