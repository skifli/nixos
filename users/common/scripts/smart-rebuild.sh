#!/usr/bin/env bash

# Defaults
TERMINAL="${TERMINAL:-ghostty}"
SHELL_BIN="$SHELL"
HOSTNAME="$(hostname)"
POST_ACTION="shell"

while [[ $# -gt 0 ]]; do
  case "$1" in
    -r|--reboot)
      POST_ACTION="reboot"
      shift
      ;;
    -s|--shutdown|--poweroff)
      POST_ACTION="shutdown"
      shift
      ;;
    -t|--terminal)
      TERMINAL="$2"
      shift 2
      ;;
    -h|--host)
      HOSTNAME="$2"
      shift 2
      ;;
    *)
      shift
      ;;
  esac
done

notify-send -e -a nixOS \
  -i "$HOME/.local/share/misc/nix-snowflake-rainbow.svg" \
  -u low -t 3500 \
  'nixOS Rebuild' 'Initing nixOS-rebuild switch'

rebuild_log=$(mktemp)
workflow_script=$(mktemp)

# Run the privileged workflow inside one PTY so sudo's timestamp from
# `sudo -v`, the keepalive, and nh's activation all share a terminal.
workflow_cmd="
  sudo -v || exit 125
  cd '$HOME/nixos' && sudo chown -R '$USER' .git/
  git pull &&
  git submodule update --init --recursive &&
  git log --oneline ORIG_HEAD..HEAD

  # Keep the sudo timestamp alive only while nh runs, so activation does not
  # prompt after a long build when nobody is at the keyboard.
  (
    while sleep 60; do sudo -n -v || exit; done
  ) &
  sudo_keepalive_pid=\$!

  nh os switch path:. --accept-flake-config -H $HOSTNAME
  nh_status=\$?
  kill \$sudo_keepalive_pid 2>/dev/null || true
  wait \$sudo_keepalive_pid 2>/dev/null || true
  exit \$nh_status
"
printf '%s\n' "$workflow_cmd" > "$workflow_script"

wrapper_cmd="
  start_time=\$(date +%s.%N)
  script -q -e -c \"$SHELL_BIN -i -c 'source $workflow_script'\" \"$rebuild_log\"
  nh_status=\$?

  if [ \$nh_status -eq 125 ]; then
    rm -f '$workflow_script' '$rebuild_log'
    echo 'sudo authentication failed.'
    exit 1
  fi

  if [ \$nh_status -eq 0 ]; then
    rm -f '$workflow_script' '$rebuild_log'
    end_time=\$(date +%s.%N)
    duration=\$(echo \"scale=2; \$end_time - \$start_time\" | bc)
    log_date=\$(date '+%Y-%m-%d %H:%M:%S')
    echo \"[\$log_date] [$HOSTNAME] switch execution time: \$duration seconds\" >> '$HOME/Documents/custom-scripts/nixos_rebuild.log'

    notify-send -e -a nixOS \\
      -i \"\$HOME/.local/share/misc/nix-snowflake-rainbow.svg\" \\
      -u low -t 8000 \\
      'Rebuild complete' \"Took \$duration seconds.\" || true

    pw-play /run/current-system/sw/share/sounds/freedesktop/stereo/complete.oga \\
      >/dev/null 2>&1 || true

    case '$POST_ACTION' in
      reboot)
        echo 'Rebuilding complete. Rebooting in 5 seconds (Ctrl+C to abort)...'
        sleep 5
        systemctl reboot
        ;;
      shutdown)
        echo 'Rebuilding complete. Shutting down in 5 seconds (Ctrl+C to abort)...'
        sleep 5
        systemctl poweroff
        ;;
      *)
        exec '$SHELL_BIN'
        ;;
    esac
  else
    failure_detail=\$(grep -iE 'error|fail|cannot|missing|conflict' '$rebuild_log' 2>/dev/null | tail -n 1)
    [ -n \"\$failure_detail\" ] || failure_detail=\$(tail -n 1 '$rebuild_log' 2>/dev/null)
    failure_detail=\$(printf '%s' \"\$failure_detail\" | tr -d '\r' | sed -E 's/\\x1b\[[0-9;?]*[A-Za-z]//g' | cut -c1-160)
    [ -n \"\$failure_detail\" ] || failure_detail=\"nh exited with status \$nh_status\"

    notify-send -e -a nixOS \\
      -i \"\$HOME/.local/share/misc/nix-snowflake-rainbow.svg\" \\
      -u critical -t 12000 \\
      'Rebuild failed' \"\$failure_detail\" || true

    rm -f '$workflow_script' '$rebuild_log'
    echo 'Rebuild failed - dropping to shell.'
    exec '$SHELL_BIN'
  fi
"

"$HOME/.local/bin/floating-term.sh" "$TERMINAL" -e "$SHELL_BIN" -i -c "$wrapper_cmd"
