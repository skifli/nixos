#!/usr/bin/env bash

TERMINAL="${TERMINAL:-ghostty}"

ICON_ARGS=()
if [[ -f "${NIRI_ICON_PATH:-}" ]]; then
    ICON_ARGS=(-i "$NIRI_ICON_PATH")
fi

clear_notification() {
    local type="$1"
    local id="$2"
    local file="$NIRI_STATE_DIR/${type}_${id}"

    if [[ -f "$file" ]]; then
        local notif_id=""
        IFS= read -r notif_id < "$file" 2>/dev/null || true
        if [[ -n "$notif_id" ]]; then
            # 1 to get it out the way ASAP but 0 means only close upon user interaction
            notify-send -r "$notif_id" -e -a "niri" "${ICON_ARGS[@]}" -u low -t 1 \
                "Urgent alert resolved" "Attention resolved." 2>/dev/null || true
        fi
        rm -f "$file"
    fi
}

urgency_hook() {
    local event="$1"
    local id="$2"
    local urgent="$3"
    local raw_json="$4"

    case "$event" in
        WindowUrgencyChanged|WindowFocusChanged) ;;
        *) return ;;
    esac

    # Skip urgent notifications for the first 120s after session start
    # so startup apps can finish loading without causing spam
    local startup_file="$NIRI_STATE_DIR/.session_start"
    if [[ ! -f "$startup_file" ]]; then
        return
    fi
    local now session_start=""
    printf -v now '%(%s)T' -1
    IFS= read -r session_start < "$startup_file" 2>/dev/null || true
    [[ "$session_start" =~ ^[0-9]+$ ]] || session_start=0
    if (( now - session_start < 120 )); then
        return
    fi

    case "$event" in
        WindowUrgencyChanged)
            if [[ "$urgent" == "true" ]]; then
                printf '%(%s)T\n' -1 > "$NIRI_STATE_DIR/last_win"

                IFS=$'\t' read -r app title <<< "$(niri_get_window_info "$id")"
                app="${app:-Application}"
                title="${title:-ID $id}"

                if [[ ! -f "$NIRI_STATE_DIR/win_${id}" && ! "${app,,}" =~ ${TERMINAL,,} ]]; then
                    local notif_id
                    notif_id=$(notify-send -p -e -a "niri" "${ICON_ARGS[@]}" -u critical -t 0 "Urgent window" "$app: $title" 2>/dev/null || true)
                    if [[ -n "$notif_id" ]]; then
                        printf '%s\n' "$notif_id" > "$NIRI_STATE_DIR/win_${id}"
                    fi
                fi
            else
                clear_notification "win" "$id"
            fi
            ;;

# No me gusta...
#        WorkspaceUrgencyChanged)
#            if [[ "$urgent" == "true" ]]; then
#                local win_ts
#                win_ts=$(cat "$NIRI_STATE_DIR/last_win" 2>/dev/null || echo 0)
#
#                (
#                    sleep 0.15
#                    local latest_win_ts now
#                    latest_win_ts=$(cat "$NIRI_STATE_DIR/last_win" 2>/dev/null || echo 0)
#                    now=$(date +%s)
#
#                    if [[ "$latest_win_ts" -eq "$win_ts" ]] && (( (now - latest_win_ts) > 1 )) && [[ ! -f "$NIRI_STATE_DIR/ws_${id}" ]]; then
#                        local notif_id
#                        notif_id=$(notify-send -p -e -a "niri" "${ICON_ARGS[@]}" -u critical -t 0 "Urgent workspace" "Workspace $id has urgent windows." 2>/dev/null || true)
#                        if [[ -n "$notif_id" ]]; then
#                            echo "$notif_id" > "$NIRI_STATE_DIR/ws_${id}"
#                        fi
#                    fi
#                ) &
#            else
#                clear_notification "ws" "$id"
#            fi
#            ;;

        WindowFocusChanged)
            if [[ -n "$id" ]]; then
                clear_notification "win" "$id"
            fi
            ;;
    esac
}

# Register hook function with the streamer
NIRI_HOOKS+=("urgency_hook")
