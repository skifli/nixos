#!/usr/bin/env bash
set -euo pipefail

. "$HOME/.local/bin/shared-state-lib.sh"

TODO_FILE="$HOME/Documents/custom-scripts/todo.json"
FONT="${FONT_MONOSPACE:-JetBrainsMono Nerd Font}"
FONT_SIZE="${FONT_SIZE_APPLICATIONS:-11}"
MODE="${1:-interactive}"

# Mod+N is often pressed repeatedly while the shared NFS state is slow to
# respond. Hold a local lock for the whole interactive session and discard
# duplicate launches instead of letting them queue behind the NFS lock.
if [ "$MODE" = "interactive" ]; then
    RUNTIME_DIR="${XDG_RUNTIME_DIR:-$HOME/.cache}"
    mkdir -p "$RUNTIME_DIR" 2>/dev/null || exit 0
    { exec 7>"$RUNTIME_DIR/todo-interactive-${UID:-$(id -u)}.lock"; } 2>/dev/null || exit 0
    flock -n 7 || exit 0
fi

TARGET_DIR="$(dirname "$TODO_FILE")"
TODO_NFS_HOST="${TODO_NFS_HOST:-pifi}"

nfs_available() {
    nc -z -w 2 "$TODO_NFS_HOST" 2049 >/dev/null 2>&1
}

storage_ready() {
    nfs_available && [ -d "$TARGET_DIR" ]
}

todo_recovery() {
    local recovered
    recovered=$(state_git_nonempty_json_array "$TODO_FILE") && {
        printf '%s\n' "$recovered"
        return 0
    }
    state_json_array "$TODO_FILE"
}

# Only wait for storage if running on startup. Probe once and remember the
# result so timer/startup invocations do not pay for a second NFS probe.
STORAGE_UP=0
if storage_ready; then
    STORAGE_UP=1
elif [ "$MODE" = "--startup" ]; then
    STORAGE_GRACE="${STORAGE_GRACE_SECONDS:-300}"
    STORAGE_WAITED=0

    while [ "$STORAGE_WAITED" -lt "$STORAGE_GRACE" ]; do
        sleep 1
        STORAGE_WAITED=$((STORAGE_WAITED + 1))
        if storage_ready; then
            STORAGE_UP=1
            break
        fi
    done
fi

if [ "$STORAGE_UP" -ne 1 ]; then
    case "$MODE" in
        "--check")
            # Exit because timer will retry in 1 minute
            exit 0
            ;;
        "--startup")
            # Storage didn't show up during startup; exit then without an error
            exit 0
            ;;
        *)
            notify-send -e -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" -u critical -t 5000 "Reminders error" "Storage dir is currently unreachable"
            exit 1
            ;;
    esac
fi

# Serialise todo readers and read/modify/write operations across machines.
# Scheduled invocations skip when the UI is active; interactive invocations
# wait briefly so they never race another editor.
{ exec 8>"$TARGET_DIR/.todo-state.guard"; } 2>/dev/null || exit 0
case "$MODE" in
    "--check"|"--startup") flock -n 8 || exit 0 ;;
    *) flock -w 20 8 || { notify-send -e -a "todos" -u critical "Reminders busy" "Another todo operation is still running"; exit 1; } ;;
esac

# Never create [] over a path that merely appears missing during an NFS
# interruption or stale lookup. Recover backups/history, then use an atomic
# no-clobber link so a concurrent writer always wins.
if [ ! -f "$TODO_FILE" ]; then
    RECOVERED=$(todo_recovery) || RECOVERED=""
    [ -n "$RECOVERED" ] || RECOVERED='[]'
    TMP=$(mktemp "$TARGET_DIR/.todo-init.XXXXXX") || exit 0
    printf '%s\n' "$RECOVERED" > "$TMP"
    target=$(state_real "$TODO_FILE")
    if ! ln "$TMP" "$target" 2>/dev/null; then
        rm -f "$TMP" 2>/dev/null || true
    else
        rm -f "$TMP" 2>/dev/null || true
        state_autocommit "$target"
    fi
fi

# Guards against a partially written/corrupt JSON (e.g., after a Wi-Fi boom).
# If the found file is not a valid array, restore the newest valid backup.
if ! jq -e 'type == "array"' "$TODO_FILE" >/dev/null 2>&1; then
    RECOVERED=$(todo_recovery) || RECOVERED=""

    if [ -n "$RECOVERED" ]; then
        TMP=$(mktemp)
        printf '%s\n' "$RECOVERED" > "$TMP"
        state_commit "$TODO_FILE" "$TMP"
        notify-send -e -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" -u critical -t 5000 "Reminders recovered" "todo.json was corrupt; restored latest valid backup"
    else
        # Nothing valid anywhere; start a clean list rather than crash.
        TMP=$(mktemp)
        printf '%s\n' "[]" > "$TMP"
        state_commit "$TODO_FILE" "$TMP"
        notify-send -e -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" -u critical -t 5000 "Reminders reset" "todo.json was unrecoverable; started with an empty list"
    fi
fi

fuzzel_prompt() {
    local prompt="$1"
    local text_data="${2:-}"
    local min_lines="${3:-0}"
    local initial_search="${4:-}"

    local num_lines=0
    local prompt_len=${#prompt}
    local calculated_width=35

    if [ -n "$text_data" ]; then
        # Calculate height
        num_lines=$(echo "$text_data" | wc -l)
        # if [ "$num_lines" -gt 12 ]; then
        #     num_lines=12
        # fi
        if [ "$num_lines" -lt "$min_lines" ]; then
            num_lines="$min_lines"
        fi

        # Find longest line length
        local longest
        longest=$(echo "$text_data" | wc -L 2>/dev/null || echo "$text_data" | awk '{ if (length > max) { max = length } } END { print max }')

        if [ -n "$longest" ] && [ "$longest" -gt 0 ]; then
            calculated_width=$((longest + prompt_len + 4))
        fi
    else
        num_lines="$min_lines"
        calculated_width=$((prompt_len + 30))
    fi

    if [ -n "$initial_search" ]; then
        local search_len=${#initial_search}
        local search_width=$((prompt_len + search_len + 10))
        if [ "$search_width" -gt "$calculated_width" ]; then
            calculated_width=$search_width
        fi
    fi

    if [ "$calculated_width" -lt 35 ]; then calculated_width=35; fi
    if [ "$calculated_width" -gt 120 ]; then calculated_width=120; fi

    local search_opt=()
    if [ -n "$initial_search" ]; then
        search_opt=("--search=$initial_search")
    fi

    fuzzel --dmenu \
        --minimal-lines \
        "${search_opt[@]}" \
        --font="$FONT:size=$FONT_SIZE" \
        --prompt="$prompt" \
        --background-color=1e1e2eff \
        --text-color=cdd6f4ff \
        --input-color=cdd6f4ff \
        --selection-color=585b70ff \
        --selection-text-color=cdd6f4ff \
        --width="$calculated_width" \
        --lines="$num_lines" \
        --horizontal-pad=12 \
        --border-radius=10
}

if [ "${1:-}" = "--startup" ]; then
    NOW=$(date +%s)
    STARTUP_ITEMS=$(jq -r --argjson now "$NOW" '.[] | select(.done != true) | select(.on_startup == true or (.due_ts != null and .due_ts <= $now)) | "\u2022 " + .text' "$TODO_FILE")

    if [ -n "$STARTUP_ITEMS" ]; then
        notify-send -e -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" -u critical -t 0 "Pending reminders" "$STARTUP_ITEMS"
    fi

    exit 0
fi

repeat_next_due() {
    local previous="$1" interval="$2" previous_date previous_clock next_date next_month last_day day
    previous_date=$(date -d "@$previous" +%F)
    previous_clock=$(date -d "@$previous" +%H:%M:%S)
    case "$interval" in
        daily) next_date=$(date -d "$previous_date + 1 day" +%F) ;;
        weekly) next_date=$(date -d "$previous_date + 7 days" +%F) ;;
        monthly)
            next_month=$(date -d "${previous_date%-*}-01 + 1 month" +%Y-%m)
            last_day=$(date -d "$next_month-01 + 1 month - 1 day" +%d)
            day=$(date -d "@$previous" +%d)
            [ "$day" -gt "$last_day" ] && day="$last_day"
            next_date="$next_month-$day"
            ;;
        *) return 1 ;;
    esac
    date -d "$next_date $previous_clock" +%s
}

if [ "${1:-}" = "--check" ]; then
    NOW=$(date +%s)

    jq -r --argjson now "$NOW" '
        .[]
        | select(.done != true and .due_ts != null and .due_ts <= $now and .notified != true)
        | [.id, .text, (.repeat_interval // "none"), .due_ts]
        | @tsv
    ' "$TODO_FILE" | while IFS=$'\t' read -r id text repeat_interval due_ts; do
        notify-send -e -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" -u critical -t 0 "Reminder due" "$text"
        TMP=$(mktemp)
        if [ "$repeat_interval" != "none" ]; then
            next_due=$(repeat_next_due "$due_ts" "$repeat_interval")
            while [ "$next_due" -le "$NOW" ]; do
                next_due=$(repeat_next_due "$next_due" "$repeat_interval")
            done
            next_due_str=$(date -d "@$next_due" "+%b %d %H:%M")
            jq --arg id "$id" --argjson due_ts "$next_due" --arg due_str "$next_due_str" --argjson notified_ts "$due_ts" \
                'map(if .id == $id then .due_ts = $due_ts | .due_str = $due_str | .notified = false | .last_notified_ts = $notified_ts else . end)' \
                "$TODO_FILE" > "$TMP" && state_commit "$TODO_FILE" "$TMP"
        else
            jq --arg id "$id" 'map(if .id == $id then .notified = true else . end)' "$TODO_FILE" > "$TMP" && state_commit "$TODO_FILE" "$TMP"
        fi
    done

    exit 0
fi

format_ts_str() {
    local ts="$1"
    local cur_yr target_yr
    cur_yr=$(date +%Y)
    target_yr=$(date -d "@$ts" +%Y)

    if [ "$cur_yr" = "$target_yr" ]; then
        date -d "@$ts" "+%b %d %H:%M"
    else
        date -d "@$ts" "+%b %d %Y %H:%M"
    fi
}

parse_time_preset() {
    local choice="$1"
    local sel_lower
    sel_lower=$(echo "$choice" | tr '[:upper:]' '[:lower:]')

    NOW=$(date +%s)
    DUE_TS="null"
    DUE_STR=""
    ON_STARTUP="false"
    REPEAT_INTERVAL="null"
    TIME_PRESET_CANCELLED="false"

    case "$sel_lower" in
        *"1 hour"*)
            DUE_TS=$((NOW + 3600))
            DUE_STR="$(format_ts_str "$DUE_TS")"
            ;;
        *"tonight"*)
            set +e
            DUE_TS=$(date -d "today 20:00" +%s 2>/dev/null)
            set -e
            if [ -z "$DUE_TS" ] || [ "$DUE_TS" -le "$NOW" ]; then
                DUE_TS=$(date -d "tomorrow 20:00" +%s)
            fi
            DUE_STR="$(format_ts_str "$DUE_TS")"
            ;;
        *"startup"*)
            ON_STARTUP="true"
            DUE_STR="Next Startup"
            ;;
        *"morning"*)
            DUE_TS=$(date -d "tomorrow 09:00" +%s)
            DUE_STR="$(format_ts_str "$DUE_TS")"
            ;;
        *"tomorrow"*)
            DUE_TS=$((NOW + 86400))
            DUE_STR="$(format_ts_str "$DUE_TS")"
            ;;
        *"1 week"*)
            DUE_TS=$((NOW + 604800))
            DUE_STR="$(format_ts_str "$DUE_TS")"
            ;;
        *"repeat reminder"*)
            REPEAT_SEL=$(printf 'Daily (same local time)\nWeekly (same weekday and time)\nMonthly (same date and time)' | fuzzel_prompt "Repeat interval: " "Daily (same local time)\nWeekly (same weekday and time)\nMonthly (same date and time)" 3)
            case "$(echo "$REPEAT_SEL" | tr '[:upper:]' '[:lower:]')" in
                *daily*) REPEAT_INTERVAL='"daily"' ;;
                *weekly*) REPEAT_INTERVAL='"weekly"' ;;
                *monthly*) REPEAT_INTERVAL='"monthly"' ;;
                *)
                    REPEAT_INTERVAL="null"
                    TIME_PRESET_CANCELLED="true"
                    return
                    ;;
            esac
            FIRST_EXAMPLE=$(date -d 'tomorrow 09:00' '+%Y-%m-%d %H:%M')
            ABS_INPUT=$(echo "" | fuzzel_prompt "First reminder (e.g., $FIRST_EXAMPLE): " "" 0)
            if [ -n "$ABS_INPUT" ]; then
                set +e
                PARSED_TS=$(date -d "$ABS_INPUT" +%s 2>/dev/null)
                # Accept UK-style DD/MM/YYYY and DD-MM-YYYY too.
                if [ -z "$PARSED_TS" ] && [[ "$ABS_INPUT" =~ ^([0-9]{2})[/-]([0-9]{2})[/-]([0-9]{4})(.*)$ ]]; then
                    PARSED_TS=$(date -d "${BASH_REMATCH[3]}-${BASH_REMATCH[2]}-${BASH_REMATCH[1]}${BASH_REMATCH[4]}" +%s 2>/dev/null)
                fi
                set -e
                if [ -n "$PARSED_TS" ]; then
                    # A daily/weekly/monthly reminder can start in the past;
                    # roll it forward to the next occurrence instead of rejecting.
                    REPEAT_KIND=${REPEAT_INTERVAL//\"/}
                    while [ "$PARSED_TS" -le "$NOW" ]; do
                        NEXT_TS=$(repeat_next_due "$PARSED_TS" "$REPEAT_KIND") || { PARSED_TS=""; break; }
                        PARSED_TS="$NEXT_TS"
                    done
                fi
                if [ -n "$PARSED_TS" ]; then
                    DUE_TS="$PARSED_TS"
                    DUE_STR="$(format_ts_str "$DUE_TS")"
                else
                    DUE_TS="null"
                    REPEAT_INTERVAL="null"
                    notify-send -u critical -t 0 -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" "Invalid date" "Could not parse '$ABS_INPUT'. Try e.g. $FIRST_EXAMPLE."
                    TIME_PRESET_CANCELLED="true"
                fi
            else
                REPEAT_INTERVAL="null"
                TIME_PRESET_CANCELLED="true"
            fi
            ;;
        *"relative"*)
            REL_INPUT=$(echo "" | fuzzel_prompt "Time offset (e.g., 2 hours, 3 days): " "" 0)
            if [ -n "$REL_INPUT" ]; then
                set +e
                PARSED_TS=$(date -d "now + $REL_INPUT" +%s 2>/dev/null)
                set -e
                if [ -n "$PARSED_TS" ]; then
                    DUE_TS="$PARSED_TS"
                    DUE_STR="$(format_ts_str "$DUE_TS")"
                else
                    notify-send -e -u critical -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" "Invalid time" "Could not parse relative time '$REL_INPUT'"
                fi
            fi
            ;;
        *"absolute"*)
            ABS_INPUT=$(echo "" | fuzzel_prompt "Exact time (e.g., 2026-08-25 14:00): " "" 0)
            if [ -n "$ABS_INPUT" ]; then
                set +e
                PARSED_TS=$(date -d "$ABS_INPUT" +%s 2>/dev/null)
                set -e
                if [ -n "$PARSED_TS" ]; then
                    DUE_TS="$PARSED_TS"
                    DUE_STR="$(format_ts_str "$DUE_TS")"
                else
                    notify-send -e -u critical -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" "Invalid date" "Could not parse date '$ABS_INPUT'"
                fi
            fi
            ;;
        *"no reminder"*)
            DUE_TS="null"
            DUE_STR=""
            ;;
        *)
            DUE_TS="null"
            DUE_STR=""
            ;;
    esac
}

NOW=$(date +%s)

ACTIVE_TODOS_JSON=$(jq -c --argjson now "$NOW" '
    [ .[] | select(.done != true) ] |
    (
        (map(select(.due_ts != null and .on_startup != true)) | sort_by(.due_ts)) +
        (map(select(.on_startup == true))) +
        (map(select(.due_ts == null and .on_startup != true)) | sort_by([.id, (.text | ascii_downcase)]))
    ) |
    map({
        id: .id,
        display: (
            (
                if .on_startup == true then
                    "[Boot] "
                elif .due_ts != null then
                    (if .repeat_interval != null then "[Repeat " + (.repeat_interval | ascii_upcase) + ": " else "[" end) +
                    (if .due_ts < $now then "OVERDUE: " else "" end) +
                    .due_str + "] "
                else
                    "[Task] "
                end
            ) + .text
        )
    })
' "$TODO_FILE")

SORTED_ACTIVE_TODOS=$(echo "$ACTIVE_TODOS_JSON" | jq -r '.[].display')

ADD_HEADER="[+ Add New Todo / Reminder]"
HISTORY_FOOTER="[View Completed Tasks / History]"

MENU_TEXT="$ADD_HEADER"
if [ -n "$SORTED_ACTIVE_TODOS" ]; then
    MENU_TEXT="$MENU_TEXT
$SORTED_ACTIVE_TODOS"
fi
MENU_TEXT="$MENU_TEXT
$HISTORY_FOOTER"

SELECTED=$(echo "$MENU_TEXT" | fuzzel_prompt "Todo & Reminders: " "$MENU_TEXT" 3)

[ -z "$SELECTED" ] && exit 0

if [[ "$SELECTED" == *"$ADD_HEADER"* ]]; then
    TODO_TEXT=$(echo "" | fuzzel_prompt "New Task: " "" 0)
    [ -z "$TODO_TEXT" ] && exit 0

    TIME_PRESETS="1. In 1 Hour
2. Tonight (20:00)
3. Next System Startup (Boot)
4. Next Morning (09:00)
5. Tomorrow (Same Time)
6. In 1 Week
7. Repeat Reminder (daily, weekly, or monthly)
8. Custom Relative (e.g., 2 hours, 3 days)
9. Custom Absolute (e.g., 2026-08-25 14:00)
10. No Reminder (Task Only)"

    TIME_SEL=$(echo "$TIME_PRESETS" | fuzzel_prompt "Set Reminder Preset: " "$TIME_PRESETS" 10)
    [ -z "$TIME_SEL" ] && exit 0

    parse_time_preset "$TIME_SEL"
    [ "$TIME_PRESET_CANCELLED" = "true" ] && exit 0

    NEW_ID=$(date +%s%N)
    TMP=$(mktemp)
    jq --arg id "$NEW_ID" \
       --arg text "$TODO_TEXT" \
       --argjson due_ts "$DUE_TS" \
       --arg due_str "$DUE_STR" \
       --argjson on_startup "$ON_STARTUP" \
       --argjson repeat_interval "$REPEAT_INTERVAL" \
       '. += [{"id": $id, "text": $text, "done": false, "due_ts": $due_ts, "due_str": $due_str, "on_startup": $on_startup, "repeat_interval": $repeat_interval, "notified": false, "last_notified_ts": null}]' \
       "$TODO_FILE" > "$TMP" && state_commit "$TODO_FILE" "$TMP"

    if [ "$ON_STARTUP" = "true" ]; then
        notify-send -e -u low -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" "Todo added" "'$TODO_TEXT' (set for next startup)"
    elif [ "$DUE_STR" != "" ]; then
        notify-send -e -u low -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" "Reminder set" "'$TODO_TEXT' (due: $DUE_STR)"
    else
        notify-send -e -u low -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" "Task added" "$TODO_TEXT"
    fi

    exec "$0"

elif [[ "$SELECTED" == *"$HISTORY_FOOTER"* ]]; then
    COMPLETED_ITEMS=$(jq -r '.[] | select(.done == true) | "[Done] " + .text + "  (ID:" + .id + ")"' "$TODO_FILE")

    if [ -z "$COMPLETED_ITEMS" ]; then
        notify-send -e -u low -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" "History empty" "No completed tasks in history."
        exit 0
    fi

    HISTORY_MENU="[Clear All Completed History]
$COMPLETED_ITEMS"

    HIST_SEL=$(echo "$HISTORY_MENU" | fuzzel_prompt "Completed History: " "$HISTORY_MENU" 3)
    [ -z "$HIST_SEL" ] && exit 0

    if [[ "$HIST_SEL" == *"[Clear All Completed History]"* ]]; then
        TMP=$(mktemp)
        jq 'map(select(.done != true))' "$TODO_FILE" > "$TMP" && state_commit "$TODO_FILE" "$TMP"
        notify-send -e -u low -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" "History cleared"
    else
        HIST_ID=$(echo "$HIST_SEL" | sed -n 's/.*(ID:\([0-9]*\))/\1/p')
        [ -z "$HIST_ID" ] && exit 0

        HIST_ACT_MENU="1. Restore to Active Tasks
2. Delete Permanently"
        HIST_ACT_SEL=$(echo "$HIST_ACT_MENU" | fuzzel_prompt "Action: " "$HIST_ACT_MENU" 2)

        case "$(echo "$HIST_ACT_SEL" | tr '[:upper:]' '[:lower:]')" in
            *"restore"*)
                TMP=$(mktemp)
                jq --arg id "$HIST_ID" 'map(if .id == $id then .done = false | .notified = false | .last_notified_ts = null else . end)' "$TODO_FILE" > "$TMP" && state_commit "$TODO_FILE" "$TMP"
                notify-send -e -u low -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" "Task restored"
                ;;
            *"delete"*)
                TMP=$(mktemp)
                jq --arg id "$HIST_ID" 'map(select(.id != $id))' "$TODO_FILE" > "$TMP" && state_commit "$TODO_FILE" "$TMP"
                notify-send -e -u low -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" "Task deleted"
                ;;
        esac
    fi

else
    TODO_ID=$(echo "$ACTIVE_TODOS_JSON" | jq -r --arg sel "$SELECTED" '.[] | select(.display == $sel) | .id' | head -n1)
    [ -z "$TODO_ID" ] && exit 0

    REPEAT_TYPE=$(jq -r --arg id "$TODO_ID" '.[] | select(.id == $id) | (.repeat_interval // "none")' "$TODO_FILE" | head -n1)
    if [ "$REPEAT_TYPE" != "none" ]; then
        ACTION_MENU="1. Mark This Occurrence Done
2. Stop Repeating (move to history)
3. Change Reminder Preset
4. Edit Task Text
5. Delete Permanently"
        ACTION_LINES=5
    else
        ACTION_MENU="1. Mark Completed
2. Change Reminder Preset
3. Edit Task Text
4. Delete Permanently"
        ACTION_LINES=4
    fi
    ACTION_SEL=$(echo "$ACTION_MENU" | fuzzel_prompt "Action: " "$ACTION_MENU" "$ACTION_LINES")

    ACT_LOWER=$(echo "$ACTION_SEL" | tr '[:upper:]' '[:lower:]')
    TODO_TEXT=$(jq -r --arg id "$TODO_ID" '.[] | select(.id == $id) | .text' "$TODO_FILE" | head -n1)

    case "$ACT_LOWER" in
        *"stop"*)
            TMP=$(mktemp)
            jq --arg id "$TODO_ID" 'map(if .id == $id then .done = true | .last_notified_ts = null else . end)' "$TODO_FILE" > "$TMP" && state_commit "$TODO_FILE" "$TMP"
            notify-send -e -u low -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" "Series completed" "$TODO_TEXT"
            ;;
        *"occurrence"*|*"completed"*)
            DUE_TS_CURRENT=$(jq -r --arg id "$TODO_ID" '.[] | select(.id == $id) | .due_ts // empty' "$TODO_FILE" | head -n1)
            LAST_NOTIFIED=$(jq -r --arg id "$TODO_ID" '.[] | select(.id == $id) | .last_notified_ts // empty' "$TODO_FILE" | head -n1)
            if [ "$REPEAT_TYPE" != "none" ] && [ -n "$DUE_TS_CURRENT" ]; then
                NOW=$(date +%s)
                if [ -n "$LAST_NOTIFIED" ]; then
                    # --check already rolled this series past the occurrence
                    # that was notified, so keep the current next due date.
                    NEXT_DUE="$DUE_TS_CURRENT"
                else
                    # Completed early: skip the upcoming occurrence.
                    NEXT_DUE=$(repeat_next_due "$DUE_TS_CURRENT" "$REPEAT_TYPE") || NEXT_DUE=""
                fi
                while [ -n "$NEXT_DUE" ] && [ "$NEXT_DUE" -le "$NOW" ]; do
                    NEXT_DUE=$(repeat_next_due "$NEXT_DUE" "$REPEAT_TYPE") || { NEXT_DUE=""; break; }
                done
                if [ -n "$NEXT_DUE" ]; then
                    NEXT_DUE_STR=$(format_ts_str "$NEXT_DUE")
                    TMP=$(mktemp)
                    jq --arg id "$TODO_ID" --argjson due_ts "$NEXT_DUE" --arg due_str "$NEXT_DUE_STR" \
                        'map(if .id == $id then .done = false | .due_ts = $due_ts | .due_str = $due_str | .notified = false | .last_notified_ts = null else . end)' \
                        "$TODO_FILE" > "$TMP" && state_commit "$TODO_FILE" "$TMP"
                    notify-send -e -u low -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" "Occurrence completed" "$TODO_TEXT (next: $NEXT_DUE_STR)"
                else
                    TMP=$(mktemp)
                    jq --arg id "$TODO_ID" 'map(if .id == $id then .done = true | .last_notified_ts = null else . end)' "$TODO_FILE" > "$TMP" && state_commit "$TODO_FILE" "$TMP"
                    notify-send -e -u low -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" "Task completed" "$TODO_TEXT"
                fi
            else
                TMP=$(mktemp)
                jq --arg id "$TODO_ID" 'map(if .id == $id then .done = true else . end)' "$TODO_FILE" > "$TMP" && state_commit "$TODO_FILE" "$TMP"
                notify-send -e -u low -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" "Task completed" "$TODO_TEXT"
            fi
            ;;
        *"change"*)
            TIME_PRESETS="1. In 1 Hour
2. Tonight (20:00)
3. Next System Startup (Boot)
4. Next Morning (09:00)
5. Tomorrow (Same Time)
6. In 1 Week
7. Repeat Reminder (daily, weekly, or monthly)
8. Custom Relative (e.g., 2 hours, 3 days)
9. Custom Absolute (e.g., 2026-08-25 14:00)
10. Remove Reminder"
            TIME_SEL=$(echo "$TIME_PRESETS" | fuzzel_prompt "New Reminder Preset: " "$TIME_PRESETS" 10)
            [ -z "$TIME_SEL" ] && exit 0

            parse_time_preset "$TIME_SEL"
            [ "$TIME_PRESET_CANCELLED" = "true" ] && exit 0

            TMP=$(mktemp)
            jq --arg id "$TODO_ID" \
               --argjson due_ts "$DUE_TS" \
               --arg due_str "$DUE_STR" \
               --argjson on_startup "$ON_STARTUP" \
               --argjson repeat_interval "$REPEAT_INTERVAL" \
               'map(if .id == $id then .due_ts = $due_ts | .due_str = $due_str | .on_startup = $on_startup | .repeat_interval = $repeat_interval | .notified = false | .last_notified_ts = null else . end)' \
               "$TODO_FILE" > "$TMP" && state_commit "$TODO_FILE" "$TMP"
            notify-send -e -u low -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" "Reminder updated"
            ;;
        *"edit"*)
            OLD_TEXT=$(jq -r --arg id "$TODO_ID" '.[] | select(.id == $id) | .text' "$TODO_FILE")
            NEW_TEXT=$(echo "" | fuzzel_prompt "Edit Task: " "" 0 "$OLD_TEXT")
            if [ -n "$NEW_TEXT" ]; then
                TMP=$(mktemp)
                jq --arg id "$TODO_ID" --arg text "$NEW_TEXT" \
                   'map(if .id == $id then .text = $text else . end)' \
                   "$TODO_FILE" > "$TMP" && state_commit "$TODO_FILE" "$TMP"
                notify-send -e -u low -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" "Task updated"
            fi
            ;;
        *"delete"*)
            TMP=$(mktemp)
            jq --arg id "$TODO_ID" 'map(select(.id != $id))' "$TODO_FILE" > "$TMP" && state_commit "$TODO_FILE" "$TMP"
            notify-send -e -u low -a "todos" -i "$HOME/.local/share/misc/niri-icon.svg" "Task deleted"
            ;;
        *)
            exit 0
            ;;
    esac
fi
