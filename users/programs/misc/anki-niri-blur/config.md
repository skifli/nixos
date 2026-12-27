# Anki Niri Blur

Makes Anki's main window translucent so Niri can blur behind it. The actual
blur is enabled by the matching Niri `window-rule`.

- `light_theme` / `dark_theme.opacity`: background opacity from `0` (fully
  clear) to `1` (fully opaque). This shares the repo's `userVars.opacity`
  values.
- `light_theme` / `dark_theme.color` (optional): `#rrggbb` background colour
  override. Defaults to Anki's own light/dark canvas colour.

This add-on is packaged declaratively in `users/programs/misc/anki.nix`; edit
the config there rather than through Anki's add-on config dialog.
