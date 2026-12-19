#!/usr/bin/env bash
set -euo pipefail

TARGET="${1:-}"

if [ -z "$TARGET" ]; then
    if [[ "$(readlink -f /run/current-system)" == *"-light-"* ]]; then
        TARGET="dark"
    else
        TARGET="light"
    fi

    notify-send -e -a "nixOS" -i "/home/${USER}/.local/share/misc/nix-snowflake-rainbow.svg" -u low -t 5000 "Theme Switcher" "Switching to $TARGET mode..."
fi

# Locate the right switcher from the system profile.
#
# /run/current-system changes when you enter a specialisation, so it
# cannot reliably be used to find the parent/light configuration.
#
# /nix/var/nix/profiles/system always represents the currently selected
# system generation, and its specialisation directory stays the same
# when switching between specialisations.
case "$TARGET" in
    dark)
        SWITCH_BIN="/nix/var/nix/profiles/system/specialisation/dark/bin/switch-to-configuration"
        ;;
    light)
        SWITCH_BIN="/nix/var/nix/profiles/system/bin/switch-to-configuration"
        ;;
    *)
        notify-send -a "nixOS" -i "/home/${USER}/.local/share/misc/nix-snowflake-rainbow.svg" \
            -u normal -t 5000 "Theme Switcher" "Invalid target: $TARGET"
        exit 1
        ;;
esac

# Marker written by a manual theme switch. auto-theme-check leaves the manual
# choice alone while it exists and removes it at the next solar transition.
RUN_UID=$(id -u)
OVERRIDE_MARKER="${XDG_RUNTIME_DIR:-/run/user/$RUN_UID}/nixos-theme-manual-override"
AUTO_SWITCH="${THEME_SWITCH_AUTO:-0}"

if [ -x "$SWITCH_BIN" ]; then
    if [ "$AUTO_SWITCH" != "1" ]; then
        # Record the override before switching so auto-theme-check cannot race
        # in and switch it back while the switch is in progress.
        printf '%s\n' "$TARGET" > "$OVERRIDE_MARKER" 2>/dev/null || true
    fi

    # Note: Changed from 'switch' to 'test' to not add to history to save a buncha clutter
    if ! sudo "$SWITCH_BIN" test; then
        if [ "$AUTO_SWITCH" != "1" ]; then
            rm -f "$OVERRIDE_MARKER" 2>/dev/null || true
        fi
        notify-send -e -a "nixOS" -i "/home/${USER}/.local/share/misc/nix-snowflake-rainbow.svg" -u normal -t 5000 "Theme Switcher" "Failed to switch to $TARGET mode"
        exit 1
    fi

    # Tell existing KDE/Qt applications that kdeglobals' palette changed.
    # KDE apps listen for this standard session-bus notification and can
    # refresh their palettes without being closed and relaunched.
    if command -v dbus-send >/dev/null 2>&1; then
        dbus-send --session --type=signal \
            /KGlobalSettings org.kde.KGlobalSettings.notifyChange \
            int32:0 int32:0 >/dev/null 2>&1 || true
    fi

    # Restart the host portal first. Restarting the KDE backend while the old
    # host portal is still running makes the host reject the new backend with
    # "Connection already associated with an application ID"; the backend then
    # keeps its old palette and serves the file chooser with it.
    # Absolute path because auto-theme-check.service's PATH has no systemctl.
    # try-restart leaves a stopped unit stopped; D-Bus activation starts it with
    # the newly selected theme.
    /run/current-system/sw/bin/systemctl --user try-restart xdg-desktop-portal.service 2>/dev/null || true
    /run/current-system/sw/bin/systemctl --user try-restart plasma-xdg-desktop-portal-kde.service 2>/dev/null || true

    # Wait until the restarted host portal answers Settings.Read. Nudging before
    # it is ready is silently dropped and leaves already-open apps on the old
    # theme until they are relaunched.
    if [ -x /run/current-system/sw/bin/gdbus ]; then
        for _ in {1..30}; do
            /run/current-system/sw/bin/gdbus call --session \
                --dest org.freedesktop.portal.Desktop \
                --object-path /org/freedesktop/portal/desktop \
                --method org.freedesktop.portal.Settings.Read \
                org.freedesktop.appearance color-scheme >/dev/null 2>&1 && break
            sleep 0.1
        done
    fi

    # Restarting the host portal drops the SettingChanged signal for apps that
    # were already running, so they keep the appearance they read at launch.
    # Toggle the setting once to make the new portal emit it again. This is a
    # brief flash, but it avoids restarting Ghostty, Zed and Anytype after a
    # theme switch.
    if [ -x /run/current-system/sw/bin/gsettings ]; then
        if [ "$TARGET" = "dark" ]; then
            /run/current-system/sw/bin/gsettings set org.gnome.desktop.interface color-scheme 'prefer-light' 2>/dev/null || true
            sleep 0.1
            /run/current-system/sw/bin/gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' 2>/dev/null || true
        else
            /run/current-system/sw/bin/gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' 2>/dev/null || true
            sleep 0.1
            /run/current-system/sw/bin/gsettings set org.gnome.desktop.interface color-scheme 'prefer-light' 2>/dev/null || true
        fi
    fi

    # Niri workspace layout refresh transitions
    # niri msg action do-screen-transition -d 1000 2>/dev/null || true
    # Got annoyed at the screen transition being a bit haphazard and yeah...
    notify-send -e -a "nixOS" -i "/home/${USER}/.local/share/misc/nix-snowflake-rainbow.svg" -u low -t 5000 "Theme Switcher" "Switched to $TARGET mode"
else
    notify-send -a "nixOS" -i "/home/${USER}/.local/share/misc/nix-snowflake-rainbow.svg" -u normal -t 5000 "Theme Switcher" "Switcher for $TARGET not found: $SWITCH_BIN"
    exit 1
fi
