#!/usr/bin/env bash

# Defaults
TERMINAL="${TERMINAL:-ghostty}"
SHELL_BIN="$SHELL"
HOSTNAME="$(hostname)"
POST_ACTION="shell"
REBUILD_ACTION="switch"

while [[ $# -gt 0 ]]; do
  case "$1" in
    -b|--boot)
      REBUILD_ACTION="boot"
      shift
      ;;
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

NH_REBUILD_COMMAND="nh os ${REBUILD_ACTION} path:. --diff full --accept-flake-config -H $HOSTNAME"
CHECK_BASE_BOOT_AFTER_SWITCH=false
if [[ "$REBUILD_ACTION" == "boot" ]]; then
  NH_REBUILD_COMMAND="nh os boot path:. --no-specialisation --diff full --accept-flake-config -H $HOSTNAME"
elif [[ "$REBUILD_ACTION" == "switch" ]]; then
  CHECK_BASE_BOOT_AFTER_SWITCH=true
fi

notify-send -e -a nixOS \
  -i "$HOME/.local/share/misc/nix-snowflake-rainbow.svg" \
  -u low -t 3500 \
  'nixOS Rebuild' "Initing nixOS-rebuild ${REBUILD_ACTION}"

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

  # Retry transient fetch/substitute failures, matching the CI Xilo build
  # script's retry behaviour. Do not use --fallback locally: retry the caches
  # rather than silently building missing packages from source.
  #
  # Read only the new portion of the outer script(1) log for each attempt.
  # Piping nh through tee would hide the TTY from nix-output-monitor and make
  # it dump repeated trace boxes instead of redrawing them in place.
  nh_log_file='$rebuild_log'
  is_transient_network_failure() {
    # Lix colourises tokens in internal-JSON messages (for example the status
    # code inside \"HTTP error 502\"), so strip ANSI CSI sequences before matching.
    tail -c +\$((\$1 + 1)) \"\$nh_log_file\" 2>/dev/null |
      sed -E \$'s/\\x1b\\[[0-9;?]*[A-Za-z]//g' |
      grep -Eiq \\
      'HTTP (error|status code):?[[:space:]]*(408|425|429|500|502|503|504|52[0-9]|530)|HTTP/[0-9.]+[[:space:]]+(408|425|429|500|502|503|504|52[0-9]|530)|curl: \\((6|7|18|28|35|52|55|56|92)\\)|curl error code=(6|7|18|28|35|52|55|56|92)|HTTP error 200|failure when receiving data from the peer|API rate limit exceeded|temporary failure in name resolution|could not resolve host|name or service not known|connection timed out|operation timed out|connection reset by peer|network is unreachable|no route to host|connection refused|TLS handshake timeout|SSL connect error|unexpected EOF|unexpected end of file|premature EOF|stream error in the HTTP/2 framing layer|HTTP/2 stream [0-9]+ reset|INTERNAL_ERROR'
  }

  nh_status=1
  build_attempts=5
  for ((attempt = 1; attempt <= build_attempts; attempt++)); do
    nh_log_offset=\$(stat -c %s \"\$nh_log_file\" 2>/dev/null || echo 0)
    echo \"Rebuild attempt \$attempt/\$build_attempts...\"
    ${NH_REBUILD_COMMAND}
    nh_status=\$?
    if [[ \$nh_status -eq 0 && ${CHECK_BASE_BOOT_AFTER_SWITCH} == true && \"\$(readlink -f /run/current-system)\" != \"\$(readlink -f /nix/var/nix/profiles/system)\" ]]; then
      # A switch from dark keeps dark active; reset only Limine's default to
      # the light base system without activating it.
      nh os boot path:. --no-specialisation --diff full --accept-flake-config -H $HOSTNAME
      nh_status=\$?
    fi

    if [[ \$nh_status -eq 0 ]]; then
      break
    fi
    # Give script(1) a moment to flush the final PTY output to its log.
    sleep 0.2
    if ! is_transient_network_failure \"\$nh_log_offset\"; then
      echo \"Rebuild failed with no recognised transient network error; not retrying.\"
      break
    fi
    if [[ \$attempt -eq \$build_attempts ]]; then
      echo \"Rebuild failed after \$attempt attempts.\"
      break
    fi
    delay=\$((15 * (2 ** (attempt - 1))))
    (( delay > 120 )) && delay=120
    echo \"Transient fetch/substitute failure (attempt \$attempt/\$build_attempts); retrying in \${delay}s...\"
    sleep \"\$delay\"
  done

  kill \$sudo_keepalive_pid 2>/dev/null || true
  wait \$sudo_keepalive_pid 2>/dev/null || true
  exit \$nh_status
"
printf '%s\n' "$workflow_cmd" > "$workflow_script"

wrapper_cmd="
  start_time=\$(date +%s.%N)
  script -q -e -f -c \"$SHELL_BIN -i -c 'source $workflow_script'\" \"$rebuild_log\"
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
    echo \"[\$log_date] [$HOSTNAME] ${REBUILD_ACTION} execution time: \$duration seconds\" >> '$HOME/Documents/custom-scripts/nixos_rebuild.log'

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
