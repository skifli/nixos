#!/usr/bin/env python3
"""Native messaging bridge from Focus Gate to the Wayle pomodoro state."""

import json
import os
import struct
import sys
import time

STALE_AFTER_SECONDS = 10
MAX_MESSAGE_BYTES = 1024 * 1024


def read_exact(stream, length):
    chunks = []
    remaining = length
    while remaining > 0:
        chunk = stream.read(remaining)
        if not chunk:
            return None
        chunks.append(chunk)
        remaining -= len(chunk)
    return b"".join(chunks)


def read_message(stream):
    header = read_exact(stream, 4)
    if header is None:
        return None
    (length,) = struct.unpack("=I", header)
    if length > MAX_MESSAGE_BYTES:
        return None
    payload = read_exact(stream, length)
    if payload is None:
        return None
    try:
        return json.loads(payload.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        return {}


def send_message(stream, message):
    payload = json.dumps(message, separators=(",", ":")).encode("utf-8")
    stream.write(struct.pack("=I", len(payload)))
    stream.write(payload)
    stream.flush()


def parse_int(value, default=0):
    try:
        return int(float(value))
    except (TypeError, ValueError):
        return default


def read_pomodoro_state():
    state_home = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
    path = os.path.join(state_home, "pomodoro", "state")
    try:
        file_stat = os.stat(path)
        with open(path, "r", encoding="utf-8") as handle:
            content = handle.read(4096)
    except OSError:
        return {}

    if time.time() - file_stat.st_mtime > STALE_AFTER_SECONDS:
        return {}

    values = {}
    for line in content.splitlines():
        if "=" not in line:
            continue
        key, raw_value = line.split("=", 1)
        value = raw_value.strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
            value = value[1:-1]
        values[key.strip()] = value
    return values


def focus_status():
    state = read_pomodoro_state()
    phase = state.get("PHASE", "idle")
    paused = parse_int(state.get("PAUSED", "0"), 1)
    start_time = parse_int(state.get("START_TIME", "0"))
    total_duration = parse_int(state.get("TOTAL_DURATION", "0"))
    now = int(time.time())

    active = False
    remaining = 0
    if (
        phase == "focus"
        and paused == 0
        and start_time > 0
        and total_duration > 0
        and now - start_time < total_duration
    ):
        active = True
        remaining = max(0, total_duration - (now - start_time))

    return {
        "type": "focus-status",
        "active": active,
        "remainingSeconds": remaining,
        "phase": phase,
        "paused": bool(paused),
    }


def main():
    stdin = sys.stdin.buffer
    stdout = sys.stdout.buffer
    while True:
        message = read_message(stdin)
        if message is None:
            break
        try:
            response = focus_status()
        except Exception:
            response = {
                "type": "focus-status",
                "active": False,
                "remainingSeconds": 0,
                "phase": "unknown",
                "paused": False,
            }
        try:
            send_message(stdout, response)
        except (BrokenPipeError, OSError):
            break


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, BrokenPipeError):
        pass
