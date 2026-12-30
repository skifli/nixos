#!/usr/bin/env bash
set -euo pipefail

FONT="${FONT_MONOSPACE:-JetBrainsMono Nerd Font}"
FONT_SIZE="${FONT_SIZE_APPLICATIONS:-11}"
TERMINAL="${1:-${TERMINAL:-ghostty}}"

fuzzel_menu() {
  local prompt="$1" lines="$2" width="$3"
  shift 3
  printf '%s\n' "$@" | fuzzel --dmenu \
    --font="$FONT:size=$FONT_SIZE" \
    --prompt="$prompt" \
    --background-color=1e1e2eff \
    --text-color=cdd6f4ff \
    --input-color=cdd6f4ff \
    --selection-color=585b70ff \
    --selection-text-color=cdd6f4ff \
    --width="$width" \
    --lines="$lines" \
    --horizontal-pad=12 \
    --border-radius=10
}

vault_choice="$(fuzzel_menu 'Private vault: ' 2 22 'Primary vault' 'Secondary vault')"
case "$vault_choice" in
  'Primary vault')
    vault=primary
    mountpoint=/mnt/pifi-private
    ;;
  'Secondary vault')
    vault=secondary
    mountpoint=/mnt/pifi-private-secondary
    ;;
  *|'') exit 0 ;;
esac

if mountpoint -q "$mountpoint"; then
  action=close
  label='Close'
else
  action=open
  label='Open'
fi

exec floating-term.sh -w 55% -h 35% "$TERMINAL" -e "pifi-private-$action" "$vault"
