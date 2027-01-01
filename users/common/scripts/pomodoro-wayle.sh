#!/usr/bin/env bash
# Wayle pomodoro module - outputs current state for polling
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
[[ -d "$STATE_DIR" ]] || mkdir -p "$STATE_DIR"
STATE_CHANGED=0
[[ -s "$STATE_FILE" ]] || STATE_CHANGED=1

FOCUS_SECONDS=1500  # 25 min
BREAK_SECONDS=300   # 5 min
ICON="$HOME/.local/share/misc/Anki-icon.svg"
printf -v NOW '%(%s)T' -1

# Defaults, then load the state file if it has content. An empty or partial
# state file must not trip `set -u`; otherwise the script exits with no output
# and Wayle hides the module.
PHASE="idle"      # idle, focus, break
REMAINING=0
ROUND=0
START_TIME=0
PAUSED=0
TOTAL_DURATION=0
UPDATED_AT=0

if [[ -s "$STATE_FILE" ]]; then
    source "$STATE_FILE" || true
fi

# Sanitize loaded values
case "$PHASE" in
    idle|focus|break) ;;
    *) PHASE="idle" ;;
esac
[[ "$REMAINING" =~ ^[0-9]+$ ]] || REMAINING=0
[[ "$ROUND" =~ ^[0-9]+$ ]] || ROUND=0
[[ "$START_TIME" =~ ^[0-9]+$ ]] || START_TIME=0
[[ "$PAUSED" =~ ^[01]$ ]] || PAUSED=0
[[ "$TOTAL_DURATION" =~ ^[0-9]+$ ]] || TOTAL_DURATION=0
[[ "$UPDATED_AT" =~ ^[0-9]+$ ]] || UPDATED_AT=0

if [[ "$PHASE" == "idle" ]]; then
    REMAINING=0
    TOTAL_DURATION=0
    START_TIME=0
    PAUSED=0
fi

notify_pomodoro() {
    local urgency="$1" title="$2" body="$3"
    if [[ "$urgency" == "critical" ]]; then
        notify-send -e -a "pomodoro" -i "$ICON" -u critical -t 0 "$title" "$body"
    else
        notify-send -e -a "pomodoro" -i "$ICON" -u "$urgency" "$title" "$body"
    fi
}

set_dnd() {
    local target="$1" current
    current=$(wayle notify status 2>/dev/null | grep -i "Do Not Disturb" | grep -i "enabled" || true)
    if [[ "$target" == "on" && -z "$current" ]]; then
        wayle notify dnd 2>/dev/null || true
    elif [[ "$target" == "off" && -n "$current" ]]; then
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

# Handle actions from wayle clicks and niri keybindings
ACTION="${1:-}"
if [[ -n "$ACTION" ]]; then
    STATE_CHANGED=1
fi
case "$ACTION" in
    start-pause)
        if [[ "$PHASE" == "idle" ]]; then
            start_focus
        elif [[ "$PHASE" == "focus" || "$PHASE" == "break" ]]; then
            if [[ "$PAUSED" == "1" ]]; then
                resume_timer
            else
                pause_timer
            fi
        fi
        ;;
    pause)
        if [[ "$PHASE" != "idle" && "$PAUSED" == "0" ]]; then
            pause_timer
        fi
        ;;
    unpause)
        if [[ "$PHASE" != "idle" && "$PAUSED" == "1" ]]; then
            resume_timer
        fi
        ;;
    start-break)
        if [[ "$PHASE" == "idle" || "$PHASE" == "focus" ]]; then
            start_break
        fi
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

# Update remaining time if running
if [[ "$PHASE" == "focus" || "$PHASE" == "break" ]] && [[ "$PAUSED" == "0" ]]; then
    ELAPSED=$(( NOW - START_TIME ))
    REMAINING=$(( TOTAL_DURATION - ELAPSED ))
    if (( REMAINING <= 0 )); then
        REMAINING=0
        if [[ "$PHASE" == "focus" ]]; then
            # Focus complete -> break
            PHASE="break"
            REMAINING=$BREAK_SECONDS
            TOTAL_DURATION=$BREAK_SECONDS
            START_TIME=$NOW
            STATE_CHANGED=1
            set_dnd "off"
            notify_pomodoro critical "Focus complete" "Round $ROUND finished. Time for a 5-minute break."
        else
            # Break complete -> next focus or idle
            STATE_CHANGED=1
            end_break critical "Break ended"
        fi
    fi
fi

# Keep the state file fresh for focus-gate-host, which treats files older than
# 10s as stale. While focus is running, five-second refreshes are enough; idle
# and paused polls avoid rewriting the file at all.
if [[ "$PHASE" == "focus" && "$PAUSED" == "0" ]] && (( NOW - UPDATED_AT >= 5 )); then
    STATE_CHANGED=1
fi

if (( STATE_CHANGED )); then
    printf 'PHASE="%s"\nREMAINING=%d\nROUND=%d\nSTART_TIME=%d\nPAUSED=%d\nTOTAL_DURATION=%d\nUPDATED_AT=%d\n' \
        "$PHASE" "$REMAINING" "$ROUND" "$START_TIME" "$PAUSED" "$TOTAL_DURATION" "$NOW" > "$STATE_FILE"
fi

# Output for wayle - compact: just emoji when idle, short when active
case "$PHASE" in
    idle)
        echo "🍅"
        ;;
    focus)
        MIN=$(( REMAINING / 60 ))
        SEC=$(( REMAINING % 60 ))
        if [[ $PAUSED -eq 1 ]]; then
            printf "⏸️ %d:%02d" "$MIN" "$SEC"
        else
            printf "🍅 %d:%02d" "$MIN" "$SEC"
        fi
        ;;
    break)
        MIN=$(( REMAINING / 60 ))
        SEC=$(( REMAINING % 60 ))
        if [[ $PAUSED -eq 1 ]]; then
            printf "⏸️ %d:%02d" "$MIN" "$SEC"
        else
            printf "☕ %d:%02d" "$MIN" "$SEC"
        fi
        ;;
esac
