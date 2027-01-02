#!/usr/bin/env bash
set -euo pipefail

# Inspired by axlefublr

STATE_ROOT="$HOME/Documents/custom-scripts"
DATA_DIR="$STATE_ROOT/task-scheduler"
QUEUE_DIR="$DATA_DIR/queue"
LOGS_DIR="$DATA_DIR/logs"

NFS_HOST="pifi"

FONT="${FONT_MONOSPACE:-JetBrainsMono Nerd Font}"
FONT_SIZE="${FONT_SIZE_APPLICATIONS:-11}"

# Cheap liveness probe that does not touch the NFS mount. A stat on a dead
# mount enters uninterruptible sleep, so use a TCP connect with a timeout.
nfs_reachable() {
    nc -z -w 2 "$NFS_HOST" 2049 >/dev/null 2>&1
}

# The state dir is on NFS-backed shared storage. When the NFS is offline
# the symlink dangles, so `mkdir -p` fails with EEXIST and `set -e` would
# crash-loop this service. Idle until the storage is actually available.
until nfs_reachable; do
    echo "Waiting for NFS server $NFS_HOST (shared state unavailable)..."
    sleep 5
done

if [ ! -d "$STATE_ROOT" ]; then
    echo "Waiting for shared state dir $STATE_ROOT..."
    until [ -d "$STATE_ROOT" ]; do
        sleep 5
    done
fi

mkdir -p "$QUEUE_DIR" "$LOGS_DIR"

# At boot the notification daemon may not be up, but it must
# not kill the receiver if this happens.
notify-send -e -a "Task receiver" -i "$HOME/.local/share/misc/nix-snowflake-rainbow.svg" -u low -t 2500 "Task receiver started" "Listening for tasks..." || true
echo "Listening for queued tasks..."
shopt -s nullglob

# Sleep without forking an external sleep process on every idle tick.
SLEEP_FIFO="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/task-receiver-sleep.$$"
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

declare -A DONE_FILES=()
PROBE_INTERVAL=5
LAST_PROBE=""

while true; do
    # Probe NFS periodically rather than every idle second. The mount is
    # soft (short RPC timeouts), so a dead server fails instead of hanging
    # the receiver indefinitely.
    if [ -z "$LAST_PROBE" ] || [ $((SECONDS - LAST_PROBE)) -ge "$PROBE_INTERVAL" ]; then
        LAST_PROBE=$SECONDS
        if ! nfs_reachable; then
            echo "NFS server $NFS_HOST unreachable; pausing task receiver..."
            sleep 10
            LAST_PROBE=""
            continue
        fi
    fi

    TASKS=("$QUEUE_DIR"/*.task)

    # Prune cached entries whose files have gone, then skip files already
    # read with a non-pending status instead of reopening them every tick.
    declare -A CURRENT_TASKS=()
    for f in "${TASKS[@]}"; do
        CURRENT_TASKS["$f"]=1
    done
    for f in "${!DONE_FILES[@]}"; do
        [[ -n "${CURRENT_TASKS[$f]+x}" ]] || unset 'DONE_FILES[$f]'
    done
    unset CURRENT_TASKS

    NEXT_TASK=""
    for f in "${TASKS[@]}"; do
        [[ -n "${DONE_FILES[$f]+x}" ]] && continue
        seen_status=0
        while IFS= read -r line || [[ -n "$line" ]]; do
            case "$line" in
                'STATUS="pending"')
                    NEXT_TASK="$f"
                    break 2
                    ;;
                STATUS=*)
                    seen_status=1
                    ;;
            esac
        done < "$f"
        # Only cache after an explicit status line was read, so a truncated
        # or interrupted read is retried on the next pass.
        if [ "$seen_status" -eq 1 ]; then
            DONE_FILES["$f"]=1
        fi
    done

    if [ -n "$NEXT_TASK" ] && [ -f "$NEXT_TASK" ]; then
        unset ID CWD CMD STATUS
        source "$NEXT_TASK"

        sed -i 's/STATUS="pending"/STATUS="running"/' "$NEXT_TASK"

        notify-send -e -a "Task receiver" -i "$HOME/.local/share/misc/nix-snowflake-rainbow.svg" -u low -t 2500 "Executing task (#$ID)" "$CMD (in $CWD)" || true
        echo -e "\e[1;35m[Executing #$ID]\e[0m $CMD (in $CWD)"

        LOG_FILE="$LOGS_DIR/$ID.log"
        UNIT_NAME="task-scheduler-$ID"

        BEFORE_WIN_IDS=$(niri msg -j windows 2>/dev/null | jq -r '.[].id' 2>/dev/null | tr '\n' ' ')

        EVENT_FIFO=$(mktemp -u)
        mkfifo "$EVENT_FIFO"
        exec 4<> "$EVENT_FIFO"

        niri msg -j event-stream >&4 2>/dev/null &
        STREAM_PID=$!

        FIRST_WORD=$(echo "$CMD" | awk '{print $1}')
        CMD_BASE=$(basename "$FIRST_WORD" .sh)
        CMD_LOWER=$(echo "$CMD_BASE" | tr '[:upper:]' '[:lower:]')

        systemctl --user reset-failed "$UNIT_NAME.scope" 2>/dev/null || true # In case it previously failed and we are rerunning

        systemd-run --user --scope --unit="$UNIT_NAME" \
            bash -c "cd $(printf '%q' "$CWD") && eval $(printf '%q' "$CMD")" > "$LOG_FILE" 2>&1 &

        TRACKED_WIN_ID=""
        GRACE_TICKS=0

        while true; do
            SCOPE_ACTIVE=0
            if systemctl --user is-active --quiet "$UNIT_NAME.scope" 2>/dev/null; then
                SCOPE_ACTIVE=1
            fi

            if read -t 0.1 -u 4 LINE; then
                if [ -n "$LINE" ]; then
                    WIN_JSON=$(echo "$LINE" | jq -c '.WindowOpenedOrChanged.window // empty' 2>/dev/null || true)

                    if [ -n "$WIN_JSON" ]; then
                        EVENT_WIN_ID=$(echo "$WIN_JSON" | jq -r '.id')
                        EVENT_APP_ID=$(echo "$WIN_JSON" | jq -r '.app_id // ""' | tr '[:upper:]' '[:lower:]')
                        EVENT_TITLE=$(echo "$WIN_JSON" | jq -r '.title // ""' | tr '[:upper:]' '[:lower:]')

                        if [ -z "$TRACKED_WIN_ID" ] && ! [[ " $BEFORE_WIN_IDS " =~ " $EVENT_WIN_ID " ]]; then
                            if [[ "$EVENT_APP_ID" == *"ghostty"* ]] || [[ "$EVENT_TITLE" == *"floating-term"* ]] || [[ "$EVENT_TITLE" == *"$CMD_LOWER"* ]] || [[ "$EVENT_APP_ID" == *"$CMD_LOWER"* ]]; then
                                TRACKED_WIN_ID="$EVENT_WIN_ID"
                                echo -e "\e[1;33m[Task #$ID]\e[0m Tracking window ID: $TRACKED_WIN_ID"
                            fi
                        fi
                    fi

                    CLOSED_ID=$(echo "$LINE" | jq -r '.WindowClosed.id // empty' 2>/dev/null || true)
                    if [ -n "$TRACKED_WIN_ID" ] && [ "$CLOSED_ID" = "$TRACKED_WIN_ID" ]; then
                        break
                    fi
                fi
            fi

            # If systemd scope ended and no window has been detected yet, wait up to 1.5s grace period
            if [ "$SCOPE_ACTIVE" -eq 0 ] && [ -z "$TRACKED_WIN_ID" ]; then
                ((GRACE_TICKS++)) || true
                if [ "$GRACE_TICKS" -ge 15 ]; then
                    break
                fi
            fi
        done

        kill "$STREAM_PID" 2>/dev/null || true
        exec 4>&-
        rm -f "$EVENT_FIFO"

        EXIT_CODE=$(systemctl --user show "$UNIT_NAME.scope" --property=ExecMainStatus --value 2>/dev/null || echo 0)
        [ -z "$EXIT_CODE" ] && EXIT_CODE=0

        # If a floating terminal window was successfully tracked and closed by the user, mark as success
        if [ -n "$TRACKED_WIN_ID" ]; then
            EXIT_CODE=0
        fi

        if [ "$EXIT_CODE" -eq 0 ]; then
            sed -i 's/STATUS="running"/STATUS="completed"/' "$NEXT_TASK"
            echo -e "\e[1;32m[Success #$ID]\e[0m $CMD"
            notify-send -e -a "Task receiver" -i "$HOME/.local/share/misc/nix-snowflake-rainbow.svg" -u low -t 3000 "Task completed (#$ID)" "$CMD" || true
        else
            echo -e "\e[1;31m[Failed #$ID]\e[0m $CMD"
            notify-send -e -a "Task receiver" -i "$HOME/.local/share/misc/nix-snowflake-rainbow.svg" -u critical -t 0 "Task failed (#$ID)" "$CMD" || true

            WIN_ID=$(niri msg -j focused-window 2>/dev/null | jq -r '.id // empty' || true)
            [ -n "$WIN_ID" ] && niri msg action set-window-urgent --id "$WIN_ID" 2>/dev/null || true

            CHOICES="1. Retry task
2. Edit command
3. Mark failed / skip"
            PROMPT="Task #$ID Failed: "
            MAX_LEN=$(echo "$CHOICES" | wc -L)
            CALC_WIDTH=$(( ${#PROMPT} + MAX_LEN + 4 ))

            ACTION=$(echo "$CHOICES" | fuzzel --dmenu \
                --font="$FONT:size=$FONT_SIZE" \
                --prompt="$PROMPT" \
                --background-color=1e1e2eff \
                --text-color=cdd6f4ff \
                --width="$CALC_WIDTH" \
                --lines=3 \
                --border-radius=10 || echo "skip")

            case "${ACTION,,}" in
                *retry*)
                    sed -i 's/STATUS="running"/STATUS="pending"/' "$NEXT_TASK"
                    sed -i 's/STATUS="failed"/STATUS="pending"/' "$NEXT_TASK"
                    continue
                    ;;
                *edit*)
                    NEW_CMD=$(echo "$CMD" | vipe)
                    if [ -n "$NEW_CMD" ]; then
                        ESCAPED_NEW_CMD=$(printf '%s\n' "$NEW_CMD" | sed -e 's/[\/&]/\\&/g')
                        sed -i "s/^CMD=\".*\"/CMD=\"$ESCAPED_NEW_CMD\"/" "$NEXT_TASK"
                        sed -i 's/STATUS="running"/STATUS="pending"/' "$NEXT_TASK"
                        sed -i 's/STATUS="failed"/STATUS="pending"/' "$NEXT_TASK"
                        continue
                    else
                        sed -i 's/STATUS="running"/STATUS="failed"/' "$NEXT_TASK"
                    fi
                    ;;
                *)
                    sed -i 's/STATUS="running"/STATUS="failed"/' "$NEXT_TASK"
                    ;;
            esac
        fi
        echo -e "\n"
    else
        wait_tick 1
    fi
done
