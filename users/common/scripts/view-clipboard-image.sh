#!/usr/bin/env bash
set -euo pipefail

TMP_IMG=$(mktemp --suffix=.png)
trap 'rm -f "$TMP_IMG"' EXIT

if wl-paste -t image/png > "$TMP_IMG" 2>/dev/null; then
    swayimg -e '
      swayimg.viewer.default_scale = "fit"
      swayimg.viewer.set_window_background(0x00000000)
      local last_width, last_height
      local function resize_window(width, height)
        last_width, last_height = width, height
        swayimg.set_window_size(width, height)
      end
      swayimg.viewer.on_image_change(function()
        local image = swayimg.viewer.get_image()
        if image then
          resize_window(image.width, image.height)
        end
      end)
      -- 5.7 leaves the xdg geometry stale after compositor resizes, which
      -- makes Niri clip the grown window via its clip-to-geometry rule.
      swayimg.on_window_resize(function()
        local size = swayimg.get_window_size()
        if size.width ~= last_width or size.height ~= last_height then
          resize_window(size.width, size.height)
        end
      end)
      -- 5.7 acknowledges a same-size configure without committing, leaving
      -- the committed size in Niri stale and throttling the first drag.
      -- Redraw once after the first frame; the buffer only unlocks on the
      -- frame callback, by which point the configure from Niri has been
      -- acknowledged, so the commit updates the committed size in Niri.
      local synced = false
      swayimg.on_redrawn(function()
        if not synced then
          synced = true
          local size = swayimg.get_window_size()
          resize_window(size.width, size.height)
        end
      end)
    ' "$TMP_IMG"
else
    RAW_URI=$(wl-paste -t text/uri-list 2>/dev/null | sed 's/\r$//' | sed 's#^file://##' || true)

    if [ -n "$RAW_URI" ]; then
        URI=$(printf '%b' "${RAW_URI//%/\\x}")

        if [ -f "$URI" ]; then
            swayimg -e '
              swayimg.viewer.default_scale = "fit"
              swayimg.viewer.set_window_background(0x00000000)
            ' "$URI"
            exit 0
        fi
    fi

    # If everything fails, send a notification
    notify-send -e -a "Clipboard viewer" -i "$HOME/.local/share/misc/niri-icon.svg" -u low "No image" "Clipboard does not contain image data."
fi
