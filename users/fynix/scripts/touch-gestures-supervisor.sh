#!/usr/bin/env bash
# Keep touchscreen gestures running on the active touch device and the
# current output orientation.
#
# lisgd handles 3- and 4-finger gestures.  touch-gestures.py handles the
# bottom-edge 1-finger swipe/hold gesture.  Both must be restarted when the
# stylus arbitration service switches the active device, or when niri-rotate
# changes the output transform.

set -u

: "${TOUCH_GESTURES_PY:?}"
: "${TOUCH_GESTURES_LISGD:?}"
: "${TOUCH_GESTURES_NIRI:?}"
: "${TOUCH_GESTURES_JQ:?}"
: "${TOUCH_GESTURES_SCRIPT:?}"

ORIGINAL=/dev/input/himax-touchscreen
ARBITRATED=/dev/input/himax-touchscreen-arbitrated
ROTATE_STATE="${XDG_STATE_HOME:-$HOME/.local/state}/niri-rotate/transform"
LAUNCHER=${TOUCH_GESTURES_LAUNCHER:-vicinae}

lisgd_pid=""
hold_pid=""
current_device=""
current_orientation=""
selected_device=""
selected_transform=""
selected_orientation=""

# Use read -t on a private FIFO instead of forking external sleep every
# second in the polling loop.
SLEEP_FIFO="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/touch-gestures-sleep.$$"
if mkfifo -m 600 "$SLEEP_FIFO" 2>/dev/null; then
  exec 3<>"$SLEEP_FIFO"
  rm -f "$SLEEP_FIFO"
  SLEEP_FIFO_READY=1
else
  rm -f "$SLEEP_FIFO" 2>/dev/null || true
  SLEEP_FIFO_READY=0
fi

wait_tick() {
  if [ "$SLEEP_FIFO_READY" -eq 1 ]; then
    read -r -t "${1:-1}" -u 3 _ || true
  else
    sleep "${1:-1}"
  fi
}

log() {
  printf 'touch-gestures: %s\n' "$*" >&2
}

find_niri_socket() {
  if [ -n "${NIRI_SOCKET:-}" ] && [ -S "$NIRI_SOCKET" ]; then
    export NIRI_SOCKET
    return 0
  fi

  for socket in "$XDG_RUNTIME_DIR"/niri.wayland-*.sock; do
    if [ -S "$socket" ]; then
      NIRI_SOCKET=$socket
      export NIRI_SOCKET
      return 0
    fi
  done

  return 1
}

find_arbitrated() {
  if [ -r "$ARBITRATED" ]; then
    selected_device="$ARBITRATED"
    return 0
  fi

  # The uinput clone has no stable /dev/input symlink, so look up its event
  # node by the name the arbitration daemon gives it. Read sysfs with bash
  # builtins instead of forking awk every second.
  local path name event
  for path in /sys/class/input/event*/device/name; do
    [ -r "$path" ] || continue
    name=""
    IFS= read -r name < "$path" || [ -n "$name" ] || continue
    if [ "$name" = "himax-touchscreen-arbitrated" ]; then
      event=${path%/device/name}
      event=/dev/input/${event##*/}
      if [ -r "$event" ]; then
        selected_device="$event"
        return 0
      fi
    fi
  done

  return 1
}

pick_device() {
  if find_arbitrated; then
    return 0
  fi

  if [ -r "$ORIGINAL" ]; then
    selected_device="$ORIGINAL"
    return 0
  fi

  return 1
}

get_transform() {
  # niri-rotate maintains this state file whenever it changes the output
  # transform, so avoid spawning niri + jq every second. Fall back to querying
  # niri if the daemon has not written it yet.
  local value=""
  if [ -r "$ROTATE_STATE" ]; then
    IFS= read -r value < "$ROTATE_STATE" || true
  fi
  if [ -n "$value" ]; then
    selected_transform="$value"
    return 0
  fi

  find_niri_socket || return 1
  value=$(
    "$TOUCH_GESTURES_NIRI" msg --json outputs 2>/dev/null \
      | "$TOUCH_GESTURES_JQ" -r '."DSI-1".logical.transform // empty'
  )
  if [ -n "$value" ]; then
    selected_transform="$value"
    return 0
  fi
  return 1
}

transform_to_orientation() {
  case "$1" in
    normal) selected_orientation=0 ;;
    90) selected_orientation=3 ;;
    180) selected_orientation=2 ;;
    270) selected_orientation=1 ;;
    *)
      log "unknown transform '$1', assuming normal"
      selected_orientation=0
      ;;
  esac
}

stop_children() {
  for pid in "$lisgd_pid" "$hold_pid"; do
    if [ -n "$pid" ]; then
      kill "$pid" 2>/dev/null || true
    fi
  done

  for pid in "$lisgd_pid" "$hold_pid"; do
    if [ -n "$pid" ]; then
      wait "$pid" 2>/dev/null || true
    fi
  done

  lisgd_pid=""
  hold_pid=""
}

start_children() {
  local device=$1
  local orientation=$2

  "$TOUCH_GESTURES_LISGD" \
    -d "$device" \
    -w 1600 -h 2560 \
    -o "$orientation" \
    -t 150 -m 1000 \
    -g "3,DU,*,*,R,$TOUCH_GESTURES_NIRI msg action focus-workspace-down" \
    -g "3,UD,*,*,R,$TOUCH_GESTURES_NIRI msg action focus-workspace-up" \
    -g "3,LR,*,*,R,$TOUCH_GESTURES_NIRI msg action focus-column-left" \
    -g "3,RL,*,*,R,$TOUCH_GESTURES_NIRI msg action focus-column-right" \
    -g "4,DU,*,*,R,$TOUCH_GESTURES_NIRI msg action open-overview" \
    -g "4,UD,*,*,R,$TOUCH_GESTURES_NIRI msg action close-overview" &
  lisgd_pid=$!

  "$TOUCH_GESTURES_PY" "$TOUCH_GESTURES_SCRIPT" \
    --device "$device" \
    --orientation "$orientation" \
    --niri "$TOUCH_GESTURES_NIRI" \
    --launcher "$LAUNCHER" &
  hold_pid=$!
}

on_exit() {
  stop_children
  exit 0
}

trap on_exit TERM INT

while :; do
  if ! pick_device; then
    log "waiting for a touchscreen"
    wait_tick 1
    continue
  fi
  device=$selected_device

  if ! get_transform; then
    log "waiting for niri output transform"
    wait_tick 1
    continue
  fi
  transform=$selected_transform

  transform_to_orientation "$transform"
  orientation=$selected_orientation

  if [ "$device" != "$current_device" ] || [ "$orientation" != "$current_orientation" ]; then
    stop_children
    log "starting on $device (transform=$transform orientation=$orientation)"
    start_children "$device" "$orientation"
    current_device=$device
    current_orientation=$orientation
  elif ! kill -0 "$lisgd_pid" 2>/dev/null || ! kill -0 "$hold_pid" 2>/dev/null; then
    log "a gesture child exited, restarting"
    stop_children
    start_children "$device" "$orientation"
  fi

  wait_tick 1
done
