#!/usr/bin/env bash
# Wayle pomodoro module - one snapshot by default, or a line per update with watch
# State file: ~/.local/state/pomodoro/state
# Actions:
#   start-pause  left-click / Mod+Ctrl+T: start, pause, or resume
#   pause        pause the current focus or break timer
#   unpause      resume a paused focus or break timer
#   start-break  go on a 5-minute break immediately
#   skip         right-click: skip focus to break, or end break early
#   reset        middle-click: reset back to idle

set -euo pipefail

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/pomodoro"
STATE_FILE="$STATE_DIR/state"
WAKE_PIPE="${XDG_RUNTIME_DIR:-$STATE_DIR}/pomodoro-wayle.fifo"
[[ -d "$STATE_DIR" ]] || mkdir -p "$STATE_DIR"

FOCUS_SECONDS=1500  # 25 min
BREAK_SECONDS=300   # 5 min
ICON="$HOME/.local/share/misc/Anki-icon.svg"

load_state() {
    # Reset defaults on every reload, including after an empty/partial file.
    PHASE="idle"
    REMAINING=0
    ROUND=0
    START_TIME=0
    PAUSED=0
    TOTAL_DURATION=0
    UPDATED_AT=0
    if [[ -s "$STATE_FILE" ]]; then
        # shellcheck source=/dev/null
        source "$STATE_FILE" || true
    fi

    [[ "$REMAINING" =~ ^[0-9]+$ ]] || REMAINING=0
    [[ "$ROUND" =~ ^[0-9]+$ ]] || ROUND=0
    [[ "$START_TIME" =~ ^[0-9]+$ ]] || START_TIME=0
    [[ "$PAUSED" =~ ^[01]$ ]] || PAUSED=0
    [[ "$TOTAL_DURATION" =~ ^[0-9]+$ ]] || TOTAL_DURATION=0
    [[ "$UPDATED_AT" =~ ^[0-9]+$ ]] || UPDATED_AT=0

    if [[ "$PHASE" != "focus" && "$PHASE" != "break" ]]; then
        PHASE="idle"
        REMAINING=0
        TOTAL_DURATION=0
        START_TIME=0
        PAUSED=0
    fi
}

notify_pomodoro() {
    local urgency="$1" title="$2" body="$3"
    if [[ "$urgency" == "critical" ]]; then
        notify-send -e -a "pomodoro" -i "$ICON" -u critical -t 0 "$title" "$body" || true
    else
        notify-send -e -a "pomodoro" -i "$ICON" -u "$urgency" "$title" "$body" || true
    fi
}

set_dnd() {
    local target="$1" current
    current=$(wayle notify status 2>/dev/null) || return 0
    if [[ "$target" == "on" && "${current,,}" == *"do not disturb: disabled"* ]] ||
       [[ "$target" == "off" && "${current,,}" == *"do not disturb: enabled"* ]]; then
        wayle notify dnd 2>/dev/null || true
    fi
}

start_focus() {
    PHASE="focus"
    ROUND=$((ROUND + 1))
    REMAINING=$FOCUS_SECONDS
    TOTAL_DURATION=$FOCUS_SECONDS
    START_TIME=$NOW
    PAUSED=0
    notify_pomodoro low "Focus started" "Round $ROUND: 25 minutes. Notifications muted."
    set_dnd "on"
}

start_break() {
    PHASE="break"
    REMAINING=$BREAK_SECONDS
    TOTAL_DURATION=$BREAK_SECONDS
    START_TIME=$NOW
    PAUSED=0
    set_dnd "off"
    notify_pomodoro normal "Break started" "5 minutes break. Notifications unmuted."
}

pause_timer() {
    local elapsed remaining
    elapsed=$((NOW - START_TIME))
    remaining=$((TOTAL_DURATION - elapsed))
    if (( remaining > 0 )); then
        REMAINING=$remaining
        PAUSED=1
    fi
}

resume_timer() {
    # Start a new segment for the saved remaining time so resuming does not
    # reset the countdown and focus-gate-host.py still gets the right duration.
    TOTAL_DURATION=$REMAINING
    START_TIME=$NOW
    PAUSED=0
}

end_break() {
    local urgency="$1" title="$2"
    PHASE="idle"
    REMAINING=0
    TOTAL_DURATION=0
    START_TIME=0
    PAUSED=0
    set_dnd "off"
    if (( ROUND >= 4 )); then
        ROUND=0
        notify_pomodoro "$urgency" "Pomodoro complete" "4 rounds done! Take a long break."
    else
        notify_pomodoro "$urgency" "$title" "Ready for Round $((ROUND + 1))? Click to start."
    fi
}

# Wayle clicks and Niri keybindings also work when the bar isn't running.
handle_action() {
    case "$1" in
        start-pause)
            if [[ "$PHASE" == "idle" ]]; then
                start_focus
            elif (( PAUSED )); then
                resume_timer
            else
                pause_timer
            fi
            ;;
        pause)
            if [[ "$PHASE" != "idle" && "$PAUSED" == "0" ]]; then
                pause_timer
            fi
            ;;
        unpause)
            if (( PAUSED )); then resume_timer; fi
            ;;
        start-break)
            if [[ "$PHASE" != "break" ]]; then start_break; fi
            ;;
        skip)
            if [[ "$PHASE" == "focus" ]]; then
                start_break
            elif [[ "$PHASE" == "break" ]]; then
                end_break low "Break skipped"
            fi
            ;;
        reset)
            PHASE="idle"
            REMAINING=0
            ROUND=0
            START_TIME=0
            PAUSED=0
            TOTAL_DURATION=0
            set_dnd "off"
            notify_pomodoro low "Pomodoro reset" "Ready for new session."
            ;;
    esac
}

# Focus Gate treats state older than 10s as stale. Only active focus needs a
# heartbeat; all other writes correspond to actions or phase changes.
heartbeat_due() {
    [[ "$PHASE" == "focus" ]] && (( ! PAUSED && NOW - UPDATED_AT >= 5 ))
}

sync_state() {
    # Serialise the watcher's transitions/heartbeats with clicks and hotkeys.
    # Release the lock before waiting, and keep ordinary ticks entirely in bash.
    exec 4<"$STATE_DIR"
    flock 4
    NOW=$EPOCHSECONDS
    load_state
    handle_action "$1"
    local changed=0
    if [[ -n "$1" || ! -s "$STATE_FILE" ]]; then changed=1; fi

    if [[ "$PHASE" != "idle" ]] && (( ! PAUSED )); then
        REMAINING=$(( START_TIME + TOTAL_DURATION - NOW ))
        if (( REMAINING <= 0 )); then
            changed=1
            if [[ "$PHASE" == "focus" ]]; then
                PHASE="break"
                REMAINING=$BREAK_SECONDS
                TOTAL_DURATION=$BREAK_SECONDS
                START_TIME=$NOW
                set_dnd "off"
                notify_pomodoro critical "Focus complete" "Round $ROUND finished. Time for a 5-minute break."
            else
                end_break critical "Break ended"
            fi
        fi
    fi

    if (( changed )) || heartbeat_due; then
        UPDATED_AT=$NOW
        printf 'PHASE="%s"\nREMAINING=%d\nROUND=%d\nSTART_TIME=%d\nPAUSED=%d\nTOTAL_DURATION=%d\nUPDATED_AT=%d\n' \
            "$PHASE" "$REMAINING" "$ROUND" "$START_TIME" "$PAUSED" "$TOTAL_DURATION" "$UPDATED_AT" > "$STATE_FILE"
    fi
    exec 4<&-
}

display_timer() {
    local icon="🍅"
    if [[ "$PHASE" == "idle" ]]; then
        printf '%s\n' "$icon"
        return
    fi
    if [[ "$PHASE" == "break" ]]; then icon="☕"; fi
    if (( PAUSED )); then icon="⏸️"; fi
    printf '%s %d:%02d\n' "$icon" "$(( REMAINING / 60 ))" "$(( REMAINING % 60 ))"
}

if [[ "${1:-}" != watch ]]; then
    sync_state "${1:-}" >/dev/null
    # Open read/write so a hotkey never blocks if Wayle has exited.
    if [[ -p "$WAKE_PIPE" ]]; then printf '\n' 1<>"$WAKE_PIPE"; fi
    display_timer
    exit 0
fi

# Subscribe before taking the first snapshot so a simultaneous click isn't lost.
[[ -p "$WAKE_PIPE" ]] || mkfifo -m 600 "$WAKE_PIPE"
exec 3<>"$WAKE_PIPE"
while :; do
    sync_state "" >/dev/null
    display_timer
    if [[ "$PHASE" == "idle" ]] || (( PAUSED )); then
        IFS= read -r -u 3
    else
        while ! IFS= read -r -t 1 -u 3; do
            NOW=$EPOCHSECONDS
            REMAINING=$(( START_TIME + TOTAL_DURATION - NOW ))
            if (( REMAINING <= 0 )) || heartbeat_due; then break; fi
            display_timer
        done
    fi
done
