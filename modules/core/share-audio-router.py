#!/usr/bin/env python3
"""Route the audio of whatever niri is screencasting into a virtual sink.

That sink is mixed with the current default microphone into the "Voice Mix"
source, which Discord (or any other app) can use as its microphone.

Usage: share-audio-router.py <niri> <pactl>
"""

from __future__ import annotations

import json
import re
import subprocess
import sys
import threading
import time
from typing import Any

NIRI, PACTL = sys.argv[1:3]

SHARE_SINK = "share_audio"
DEFAULT_SINK = "@DEFAULT_SINK@"

# Browsers run every tab in one process, so the PID cannot tell tabs apart.
BROWSER_APPS = (
    "zen",
    "firefox",
    "librewolf",
    "chromium",
    "chrome",
    "brave",
    "vivaldi",
    "edge",
    "ferdium",
)

# Never capture our own loopbacks.
IGNORED_APPS = {"loopback", "share audio", "voice mix"}

# Discord's voice stream is already going to the headset; sending it back
# would make the other side hear themselves.
DISCORD_STREAM = re.compile(r"^discord\b", re.IGNORECASE)

casts: dict[int, dict[str, Any]] = {}
routed: dict[int, int | None] = {}
wake = threading.Event()
lock = threading.Lock()
last_apply = 0.0


def log(message: str) -> None:
    print(f"share-audio: {message}", file=sys.stderr, flush=True)


def run(*args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(args, capture_output=True, text=True, check=False)


def pactl_json(*args: str) -> Any:
    result = run(PACTL, "-f", "json", *args)
    if result.returncode != 0:
        return None
    try:
        return json.loads(result.stdout or "null")
    except json.JSONDecodeError:
        return None


def sink_inputs() -> list[dict[str, Any]]:
    streams = []
    for item in pactl_json("list", "sink-inputs") or []:
        props = item.get("properties") or {}
        streams.append(
            {
                "index": item.get("index"),
                "sink": item.get("sink"),
                "app": (props.get("application.name") or "").lower(),
                "binary": (props.get("application.process.binary") or "").lower(),
                "pid": str(props.get("application.process.id") or ""),
                "media": props.get("media.name") or "",
                "node": props.get("node.name") or "",
            }
        )
    return streams


def windows() -> dict[int, dict[str, Any]]:
    result = run(NIRI, "msg", "--json", "windows")
    if result.returncode != 0:
        return {}
    try:
        return {window["id"]: window for window in json.loads(result.stdout or "[]")}
    except (json.JSONDecodeError, KeyError, TypeError):
        return {}


def is_browser(app_id: str) -> bool:
    return any(name in app_id for name in BROWSER_APPS)


def matches(
    stream: dict[str, Any], cast: dict[str, Any], wins: dict[int, dict[str, Any]]
) -> bool:
    target = cast.get("target") or {}

    # Never capture our own loopbacks: module-loopback streams have no
    # application.name, so match their node name instead.
    if stream["app"] in IGNORED_APPS or stream["node"].startswith("output.loopback-"):
        return False

    if "Output" in target:
        return not DISCORD_STREAM.match(stream["media"])

    window_id = (target.get("Window") or {}).get("id")
    if window_id is None:
        return False
    window = wins.get(window_id)
    if not window:
        return False

    app_id = (window.get("app_id") or "").lower()
    title = window.get("title") or ""
    media = stream["media"]

    if is_browser(app_id):
        # The window title contains the tab title, which Firefox uses as
        # media.name for that tab's audio stream.
        return bool(media) and media in title

    if stream["pid"] and str(window.get("pid") or "") == stream["pid"]:
        return True
    return bool(app_id) and app_id in (stream["app"], stream["binary"])


def apply() -> None:
    global last_apply
    with lock:
        if time.monotonic() - last_apply < 0.15:
            return
        last_apply = time.monotonic()

        wins = windows()
        active = [cast for cast in casts.values() if cast.get("is_active", True)]
        streams = sink_inputs()

        wanted = {
            stream["index"]: stream
            for stream in streams
            if any(matches(stream, cast, wins) for cast in active)
        }

        for index, stream in wanted.items():
            if index in routed:
                continue
            original = stream["sink"]
            if str(original) == SHARE_SINK:
                routed[index] = None
                continue
            if run(PACTL, "move-sink-input", str(index), SHARE_SINK).returncode == 0:
                routed[index] = original
                log(f"routed sink-input {index} ({stream['media'] or stream['app']})")

        for index in list(routed):
            if index in wanted:
                continue
            original = routed.pop(index)
            target = str(original) if original is not None else DEFAULT_SINK
            if run(PACTL, "move-sink-input", str(index), target).returncode != 0:
                run(PACTL, "move-sink-input", str(index), DEFAULT_SINK)
            log(f"restored sink-input {index}")


def worker() -> None:
    while True:
        wake.wait()
        wake.clear()
        time.sleep(0.15)
        try:
            apply()
        except Exception as error:  # keep the daemon alive
            log(f"apply failed: {error}")


def watch_pactl() -> None:
    while True:
        process = subprocess.Popen(
            [PACTL, "subscribe"], stdout=subprocess.PIPE, text=True, bufsize=1
        )
        assert process.stdout is not None
        for line in process.stdout:
            if "sink-input" in line:
                wake.set()
        log("pactl subscribe ended, reconnecting")
        time.sleep(2)


def watch_niri() -> None:
    while True:
        process = subprocess.Popen(
            [NIRI, "msg", "--json", "event-stream"],
            stdout=subprocess.PIPE,
            text=True,
            bufsize=1,
        )
        assert process.stdout is not None
        for line in process.stdout:
            try:
                event = json.loads(line)
            except json.JSONDecodeError:
                continue
            for kind, data in event.items():
                if kind == "CastStartedOrChanged":
                    cast = data["cast"]
                    casts[cast["stream_id"]] = cast
                elif kind == "CastStopped":
                    casts.pop(data["stream_id"], None)
                elif kind == "CastsChanged":
                    casts.clear()
                    casts.update({cast["stream_id"]: cast for cast in data["casts"]})
                elif kind in ("WindowOpenedOrChanged", "WindowsChanged", "WindowClosed"):
                    # A browser tab switch changes the window title, which is
                    # what we match browser audio against.
                    if any("Window" in (cast.get("target") or {}) for cast in casts.values()):
                        wake.set()
                    continue
                else:
                    continue
                wake.set()
        log("niri event stream ended, reconnecting")
        time.sleep(2)


def main() -> None:
    result = run(NIRI, "msg", "--json", "casts")
    try:
        for cast in json.loads(result.stdout or "[]"):
            casts[cast["stream_id"]] = cast
    except (json.JSONDecodeError, KeyError, TypeError):
        pass

    threading.Thread(target=worker, daemon=True).start()
    threading.Thread(target=watch_pactl, daemon=True).start()
    wake.set()
    watch_niri()


if __name__ == "__main__":
    main()
