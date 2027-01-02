#!/usr/bin/env python3
"""Bottom-edge touch gestures for the fydetabduo touchscreen.

A quick swipe up from the bottom edge toggles the niri overview.  Holding
after the swipe opens the Vicinae launcher.  The daemon reads the active
touchscreen (the stylus-arbitration clone when that service is running)
without grabbing it, so ordinary touch input keeps working.

The orientation argument is the lisgd orientation (0-3), not the raw niri
transform.  It is used to map the logical bottom edge and the logical "up"
direction onto the panel's physical portrait coordinates.
"""

from __future__ import annotations

import argparse
import os
import select
import signal
import subprocess
import sys
import time
from dataclasses import dataclass
from typing import Optional

from evdev import InputDevice, ecodes

running = True


def request_stop(*_args: object) -> None:
    global running
    running = False


def on_child_exit(*_args: object) -> None:
    # Handler only exists so SIGCHLD writes to the wakeup pipe; children are
    # reaped by BottomEdgeGestures.reap() after select returns.
    return


@dataclass
class Touch:
    tracking_id: int
    start_x: int
    start_y: int
    x: int
    y: int
    is_new: bool = True


@dataclass
class Gesture:
    touch: Touch
    armed_at: Optional[float] = None
    triggered: bool = False


class BottomEdgeGestures:
    def __init__(
        self,
        device: InputDevice,
        orientation: int,
        edge_px: int,
        swipe_px: int,
        hold_s: float,
        niri: str,
        launcher: str,
    ) -> None:
        self.device = device
        self.orientation = orientation
        self.edge_px = edge_px
        self.swipe_px = swipe_px
        self.hold_s = hold_s
        self.niri = niri
        self.launcher = launcher

        try:
            self.width = device.absinfo(ecodes.ABS_MT_POSITION_X).max + 1
            self.height = device.absinfo(ecodes.ABS_MT_POSITION_Y).max + 1
        except (OSError, KeyError):
            self.width = 1600
            self.height = 2560

        self.slots: dict[int, Touch] = {}
        self.pending: dict[int, tuple[int, int]] = {}
        self.current_slot = 0
        self.gesture: Optional[Gesture] = None
        self.children: list[subprocess.Popen] = []

    def in_edge(self, x: int, y: int) -> bool:
        if self.orientation == 0:
            return y >= self.height - self.edge_px
        if self.orientation == 1:
            return x <= self.edge_px
        if self.orientation == 2:
            return y <= self.edge_px
        return x >= self.width - self.edge_px

    def progress(self, touch: Touch) -> int:
        if self.orientation == 0:
            return touch.start_y - touch.y
        if self.orientation == 1:
            return touch.x - touch.start_x
        if self.orientation == 2:
            return touch.y - touch.start_y
        return touch.start_x - touch.x

    def perpendicular(self, touch: Touch) -> int:
        if self.orientation in (0, 2):
            return abs(touch.x - touch.start_x)
        return abs(touch.y - touch.start_y)

    def handle_event(self, event) -> None:
        if event.type == ecodes.EV_ABS:
            if event.code == ecodes.ABS_MT_SLOT:
                self.current_slot = event.value
            elif event.code == ecodes.ABS_MT_TRACKING_ID:
                if event.value < 0:
                    touch = self.slots.get(self.current_slot)
                    if touch is not None:
                        # A fast flick can report its final position and the
                        # tracking-id release in the same frame, so arm the
                        # gesture before dropping the slot.
                        self.update_gesture(touch)
                    self.slots.pop(self.current_slot, None)
                    self.pending.pop(self.current_slot, None)
                else:
                    start_x, start_y = self.pending.pop(self.current_slot, (-1, -1))
                    self.slots[self.current_slot] = Touch(
                        tracking_id=event.value,
                        start_x=start_x,
                        start_y=start_y,
                        x=start_x,
                        y=start_y,
                    )
            elif event.code == ecodes.ABS_MT_POSITION_X:
                touch = self.slots.get(self.current_slot)
                if touch is None:
                    _, y = self.pending.get(self.current_slot, (-1, -1))
                    self.pending[self.current_slot] = (event.value, y)
                else:
                    touch.x = event.value
                    if touch.start_x < 0:
                        touch.start_x = event.value
            elif event.code == ecodes.ABS_MT_POSITION_Y:
                touch = self.slots.get(self.current_slot)
                if touch is None:
                    x, _ = self.pending.get(self.current_slot, (-1, -1))
                    self.pending[self.current_slot] = (x, event.value)
                else:
                    touch.y = event.value
                    if touch.start_y < 0:
                        touch.start_y = event.value
        elif event.type == ecodes.EV_SYN:
            if event.code == ecodes.SYN_DROPPED:
                self.slots.clear()
                self.pending.clear()
                self.gesture = None
            elif event.code == ecodes.SYN_REPORT:
                self.on_frame()

    def on_frame(self) -> None:
        if not self.slots:
            self.on_touch_up()
            return

        active = [
            touch
            for touch in self.slots.values()
            if touch.start_x >= 0 and touch.start_y >= 0
        ]

        if len(active) != 1:
            self.gesture = None
            for touch in active:
                touch.is_new = False
            return

        touch = active[0]

        if touch.is_new:
            touch.is_new = False
            self.gesture = (
                Gesture(touch=touch)
                if self.in_edge(touch.start_x, touch.start_y)
                else None
            )
            return

        self.update_gesture(touch)

    def update_gesture(self, touch: Touch) -> None:
        gesture = self.gesture
        if gesture is None or gesture.triggered:
            return

        if gesture.touch is not touch:
            self.gesture = None
            return

        progress = self.progress(touch)
        perpendicular = self.perpendicular(touch)

        if progress < 0 or perpendicular > max(progress * 1.5, self.swipe_px):
            self.gesture = None
            return

        if progress >= self.swipe_px:
            if gesture.armed_at is None:
                gesture.armed_at = time.monotonic()
        elif gesture.armed_at is not None and progress < self.swipe_px - 40:
            self.gesture = None

    def on_touch_up(self) -> None:
        gesture = self.gesture
        if (
            gesture is not None
            and gesture.armed_at is not None
            and not gesture.triggered
        ):
            self.run(self.niri, "msg", "action", "toggle-overview")
        self.gesture = None

    def check_hold(self) -> None:
        gesture = self.gesture
        if gesture is None or gesture.armed_at is None or gesture.triggered:
            return

        if time.monotonic() - gesture.armed_at >= self.hold_s:
            gesture.triggered = True
            self.run(self.launcher, "toggle")

    def reap(self) -> None:
        self.children = [child for child in self.children if child.poll() is None]

    def run(self, *args: str) -> None:
        try:
            child = subprocess.Popen(
                args,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            self.children.append(child)
        except OSError as error:
            print(
                f"touch-gestures: failed to run {' '.join(args)}: {error}",
                file=sys.stderr,
                flush=True,
            )


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", required=True)
    parser.add_argument("--orientation", type=int, choices=(0, 1, 2, 3), required=True)
    parser.add_argument("--niri", default="niri")
    parser.add_argument("--launcher", default="vicinae")
    parser.add_argument("--edge-px", type=int, default=90)
    parser.add_argument("--swipe-px", type=int, default=150)
    parser.add_argument("--hold-ms", type=int, default=450)
    return parser.parse_args()


def main() -> int:
    args = parse_args()

    signal.signal(signal.SIGTERM, request_stop)
    signal.signal(signal.SIGINT, request_stop)
    signal.signal(signal.SIGCHLD, on_child_exit)

    try:
        device = InputDevice(args.device)
    except OSError as error:
        print(
            f"touch-gestures: cannot open {args.device}: {error}",
            file=sys.stderr,
            flush=True,
        )
        return 1

    gestures = BottomEdgeGestures(
        device=device,
        orientation=args.orientation,
        edge_px=args.edge_px,
        swipe_px=args.swipe_px,
        hold_s=args.hold_ms / 1000.0,
        niri=args.niri,
        launcher=args.launcher,
    )

    print(
        f"touch-gestures: listening on {device.name} ({device.path}), "
        f"orientation={args.orientation}",
        flush=True,
    )

    wake_r: Optional[int] = None
    wake_w: Optional[int] = None
    old_wakeup: Optional[int] = None
    try:
        wake_r, wake_w = os.pipe()
        os.set_blocking(wake_r, False)
        os.set_blocking(wake_w, False)
        old_wakeup = signal.set_wakeup_fd(wake_w)

        while running:
            timeout: Optional[float] = None
            gesture = gestures.gesture
            if (
                gesture is not None
                and gesture.armed_at is not None
                and not gesture.triggered
            ):
                timeout = max(
                    0.0,
                    gestures.hold_s - (time.monotonic() - gesture.armed_at),
                )

            # Block until input, a signal (stop/child exit), or the hold timer
            # actually becomes due instead of polling every 50 ms.
            ready, _, _ = select.select([device, wake_r], [], [], timeout)
            if wake_r in ready:
                try:
                    while os.read(wake_r, 64):
                        pass
                except BlockingIOError:
                    pass
            if not running:
                break
            if device in ready:
                for event in device.read():
                    gestures.handle_event(event)
            gestures.check_hold()
            gestures.reap()
    except OSError as error:
        if running:
            print(
                f"touch-gestures: input error: {error}",
                file=sys.stderr,
                flush=True,
            )
        return 1
    finally:
        if old_wakeup is not None:
            signal.set_wakeup_fd(old_wakeup)
        if wake_r is not None:
            os.close(wake_r)
        if wake_w is not None:
            os.close(wake_w)
        device.close()

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
