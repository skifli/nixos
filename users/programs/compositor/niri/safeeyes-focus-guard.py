#!/usr/bin/env python3
"""Keep SafeEyes break windows tiled on their assigned Niri output."""

from __future__ import annotations

import glob
import json
import os
import re
import socket
import subprocess
import sys
import time
from typing import Any

APP_ID, TITLE_PREFIX, NIRI, OUTPUTS_JSON = sys.argv[1:5]
OUTPUTS = json.loads(OUTPUTS_JSON)
break_window_ids: set[int] = set()


def niri_json(*args: str) -> Any:
    result = subprocess.run(
        [NIRI, "msg", "-j", *args], check=True, capture_output=True, text=True
    )
    return json.loads(result.stdout)


def socket_is_live(path: str) -> bool:
    """Return True if *path* is a socket that accepts connections."""
    if not os.path.exists(path):
        return False
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection:
            connection.settimeout(0.25)
            connection.connect(path)
        return True
    except OSError:
        return False


def find_socket() -> str | None:
    """Return a live niri IPC socket, or None.

    NIRI_SOCKET is normally imported from the user manager environment by the
    niri-nix module (systemd.variables = [ "--all" ], see niri/default.nix).
    That import only captures whatever the manager had when the session started,
    so the variable can be stale or missing if niri restarts its socket. Prefer
    the socket for the current Wayland display, then NIRI_SOCKET, then any
    remaining socket in the runtime directory.
    """
    runtime_dir = os.environ.get("XDG_RUNTIME_DIR")
    wayland_display = os.environ.get("WAYLAND_DISPLAY")
    candidates: list[str] = []

    # Niri appends a per-instance suffix, so glob rather than constructing
    # "niri.$WAYLAND_DISPLAY.sock" exactly.
    if runtime_dir and wayland_display:
        candidates.extend(
            sorted(
                glob.glob(
                    os.path.join(runtime_dir, f"niri.{wayland_display}.*.sock")
                ),
                key=os.path.getmtime,
                reverse=True,
            )
        )

    configured = os.environ.get("NIRI_SOCKET")
    if configured:
        candidates.append(configured)

    if runtime_dir:
        candidates.extend(
            sorted(
                glob.glob(os.path.join(runtime_dir, "niri.wayland-*.sock")),
                key=os.path.getmtime,
                reverse=True,
            )
        )

    for candidate in candidates:
        if socket_is_live(candidate):
            return candidate
    return None


def socket_path(timeout: float = 30.0) -> str:
    """Wait for a niri IPC socket to appear, retrying briefly.

    The service is part of graphical-session.target and restarts with
    Restart = "always", so failing fast would spin into a restart loop every
    2s while niri registers its socket. Wait instead, then let the caller's
    error handling deal with a genuinely absent socket.
    """
    deadline = time.monotonic() + timeout
    while True:
        found = find_socket()
        if found is not None:
            return found
        if time.monotonic() >= deadline:
            raise RuntimeError("no niri IPC socket found in $XDG_RUNTIME_DIR")
        time.sleep(0.25)


def ipc_action(name: str, fields: dict[str, Any]) -> None:
    request = json.dumps({"Action": {name: fields}}).encode() + b"\n"
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection:
        connection.connect(socket_path())
        connection.sendall(request)
        reply = connection.makefile("rb").readline()
    response = json.loads(reply)
    if "Err" in response:
        raise RuntimeError(response["Err"])


def is_break(window: dict[str, Any]) -> bool:
    return window.get("app_id") == APP_ID and str(window.get("title", "")).startswith(
        TITLE_PREFIX
    )


def assigned_output(window: dict[str, Any]) -> str | None:
    title = str(window.get("title", ""))
    if not is_break(window):
        return None
    match = re.match(r"^(\d+)", title[len(TITLE_PREFIX) :])
    if match is None:
        return None
    index = int(match.group(1))
    return OUTPUTS[index] if 0 <= index < len(OUTPUTS) else None


def refresh() -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    return niri_json("windows"), niri_json("workspaces")


def keep_breaks_on_output(output: str, focus_it: bool = False) -> None:
    windows, workspaces = refresh()
    active = next(
        (
            workspace
            for workspace in workspaces
            if workspace.get("output") == output and workspace.get("is_active")
        ),
        None,
    )
    if active is None:
        return

    overlays = [window for window in windows if assigned_output(window) == output]
    for overlay in overlays:
        if overlay.get("workspace_id") != active.get("id"):
            ipc_action(
                "MoveWindowToWorkspace",
                {
                    "window_id": overlay["id"],
                    "reference": {"Id": active["id"]},
                    "focus": False,
                },
            )
        # Keep the break tiled so it cannot be dragged to another output.
        if overlay.get("is_floating"):
            ipc_action("MoveWindowToTiling", {"id": overlay["id"]})

    if focus_it and overlays:
        ipc_action("FocusWindow", {"id": overlays[0]["id"]})
        # Niri has no per-window "not resizable" setting. Restore the break
        # column to full output width whenever it changes, preventing a narrow
        # tiled window from being used to shorten the break.
        subprocess.run(
            [NIRI, "msg", "action", "set-column-width", "100%"],
            check=True,
            capture_output=True,
            text=True,
        )
        # SafeEyes break windows must also stay full-height; otherwise the
        # user can shrink the break vertically while its column stays wide.
        subprocess.run(
            [NIRI, "msg", "action", "set-window-height", "100%"],
            check=True,
            capture_output=True,
            text=True,
        )


def reconcile_active(focus_output: str | None = None) -> None:
    windows, workspaces = refresh()
    if focus_output is None:
        focus_output = next(
            (
                workspace.get("output")
                for workspace in workspaces
                if workspace.get("is_focused")
            ),
            None,
        )

    active_outputs = {
        workspace.get("output")
        for workspace in workspaces
        if workspace.get("is_active")
        and any(
            assigned_output(window) == workspace.get("output") for window in windows
        )
    }
    for output in active_outputs:
        if output is not None:
            keep_breaks_on_output(output, focus_it=output == focus_output)


def handle_event(event: dict[str, Any]) -> None:
    global break_window_ids

    snapshot = event.get("WindowsChanged")
    if snapshot is not None:
        windows = snapshot.get("windows", [])
        break_window_ids = {window["id"] for window in windows if is_break(window)}
        reconcile_active()
        return

    # Niri reports tile resizing separately from WindowOpenedOrChanged. Restore
    # full width as soon as a SafeEyes break's layout changes.
    layouts_changed = event.get("WindowLayoutsChanged")
    if layouts_changed is not None:
        changed_ids = {
            change[0]
            for change in layouts_changed.get("changes", [])
            if isinstance(change, list) and change
        }
        if changed_ids & break_window_ids:
            # Resizing or dragging a break can change the focused output. Put
            # the break back on its assigned output and focus it immediately,
            # even when another window is already on that workspace.
            windows, _ = refresh()
            changed_break = next(
                (
                    window
                    for window in windows
                    if window.get("id") in changed_ids and is_break(window)
                ),
                None,
            )
            output = assigned_output(changed_break) if changed_break else None
            if output is not None:
                keep_breaks_on_output(output, focus_it=True)
            else:
                reconcile_active()
        return

    opened = event.get("WindowOpenedOrChanged", {}).get("window")
    if opened is not None:
        if is_break(opened):
            break_window_ids.add(opened["id"])
            output = assigned_output(opened)
            if output is not None:
                workspaces = niri_json("workspaces")
                active = next(
                    (
                        workspace
                        for workspace in workspaces
                        if workspace.get("output") == output
                        and workspace.get("is_active")
                    ),
                    None,
                )
                keep_breaks_on_output(
                    output,
                    focus_it=bool(active and active.get("is_focused")),
                )
        else:
            break_window_ids.discard(opened.get("id"))
        return

    closed = event.get("WindowClosed")
    if closed is not None:
        break_window_ids.discard(closed.get("id"))
        return

    if not break_window_ids:
        return

    if "WindowFocusChanged" in event:
        windows, workspaces = refresh()
        focused = next((window for window in windows if window.get("is_focused")), None)
        if focused is None or is_break(focused):
            return
        workspace = next(
            (ws for ws in workspaces if ws.get("id") == focused.get("workspace_id")),
            None,
        )
        if workspace is not None:
            keep_breaks_on_output(str(workspace["output"]), focus_it=True)
        return

    activated = event.get("WorkspaceActivated")
    if activated is not None:
        workspace = next(
            (
                ws
                for ws in niri_json("workspaces")
                if ws.get("id") == activated.get("id")
            ),
            None,
        )
        if workspace is not None:
            keep_breaks_on_output(
                str(workspace["output"]), focus_it=bool(activated.get("is_focused"))
            )


def main() -> None:
    global break_window_ids

    # niri's CLI reads NIRI_SOCKET from the environment and has no fallback of
    # its own, so resolve it once before any niri subprocess runs.
    os.environ["NIRI_SOCKET"] = socket_path()

    windows, workspaces = refresh()
    break_window_ids = {window["id"] for window in windows if is_break(window)}
    focused_output = next(
        (
            workspace.get("output")
            for workspace in workspaces
            if workspace.get("is_focused")
        ),
        None,
    )
    reconcile_active(focus_output=focused_output)

    stream = subprocess.Popen(
        [NIRI, "msg", "-j", "event-stream"],
        stdout=subprocess.PIPE,
        text=True,
        bufsize=1,
    )
    assert stream.stdout is not None
    for line in stream.stdout:
        try:
            event = json.loads(line)
            if isinstance(event, dict):
                handle_event(event)
        except (
            json.JSONDecodeError,
            KeyError,
            OSError,
            RuntimeError,
            subprocess.SubprocessError,
        ):
            continue


if __name__ == "__main__":
    main()
