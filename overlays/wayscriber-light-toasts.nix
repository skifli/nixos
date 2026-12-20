# Wayscriber 0.9.21 hardcodes toasts for light-mode state changes and provides
# no config option to disable or reposition them. Remove only those three
# toasts, leaving unsupported-feature warnings and other feedback intact.
# Revisit when upstream exposes a config option.
_final: prev: {
  wayscriber = prev.wayscriber.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./wayscriber-light-toasts.patch ];
  });
}
