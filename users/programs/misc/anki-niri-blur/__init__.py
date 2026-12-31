"""Make Anki's main window translucent so Niri can blur behind it.

Niri's window rule enables the actual blur; this add-on keeps the main
window and its three main webviews transparent, with a configurable
background colour/opacity. Dialogs, the editor and the previewer are left
opaque.
"""

import sys
import traceback

from anki.hooks import wrap
from aqt import gui_hooks, mw
from aqt.qt import QColor, QPalette, Qt
from aqt.theme import theme_manager
from aqt.webview import AnkiWebView, AnkiWebViewKind

try:
    from aqt.colors import CANVAS as _ANKI_CANVAS
except Exception:
    _ANKI_CANVAS = {}

_MAIN_VIEW_ATTRS = ("toolbarWeb", "web", "bottomWeb")
_MAIN_KINDS = frozenset(
    {
        AnkiWebViewKind.MAIN,
        AnkiWebViewKind.TOP_TOOLBAR,
        AnkiWebViewKind.BOTTOM_TOOLBAR,
    }
)
_FALLBACK_COLORS = {False: "#f5f5f5", True: "#2c2c2c"}
_FALLBACK_OPACITIES = {False: 0.7, True: 0.85}


def _view_kind(view):
    kind = getattr(view, "kind", None)
    if kind is None:
        kind = getattr(view, "_kind", None)
    return kind


def _is_main_kind(kind) -> bool:
    return kind in _MAIN_KINDS


def _parse_hex_color(value):
    if not isinstance(value, str) or len(value) != 7 or value[0] != "#":
        return None
    try:
        return tuple(int(value[i : i + 2], 16) for i in (1, 3, 5))
    except ValueError:
        return None


def _default_color(dark: bool):
    key = "dark" if dark else "light"
    rgb = _parse_hex_color(_ANKI_CANVAS.get(key)) if isinstance(_ANKI_CANVAS, dict) else None
    return rgb or _parse_hex_color(_FALLBACK_COLORS[dark])


def _theme_color(dark: bool):
    fallback_opacity = _FALLBACK_OPACITIES[dark]
    key = "dark_theme" if dark else "light_theme"
    try:
        config = mw.addonManager.getConfig(__name__) or {}
        theme = config.get(key) or {}
    except Exception:
        theme = {}

    rgb = _parse_hex_color(theme.get("color")) or _default_color(dark)
    r, g, b = rgb

    try:
        opacity = float(theme.get("opacity", fallback_opacity))
    except (TypeError, ValueError):
        opacity = fallback_opacity
    opacity = max(0.0, min(1.0, opacity))
    return r, g, b, opacity


def _theme_rgba(dark: bool) -> str:
    r, g, b, opacity = _theme_color(dark)
    return f"rgba({r}, {g}, {b}, {opacity:g})"


def _theme_qcolor(dark: bool) -> QColor:
    r, g, b, opacity = _theme_color(dark)
    return QColor(r, g, b, round(opacity * 255))


def _overlay_css() -> str:
    # Keep the web content transparent and let native widgets behind the main
    # webviews paint the tint. Painting the tint inside Chromium duplicates the
    # root background and makes the webviews nearly opaque.
    return """
:root, :root.night-mode {
    /* Anki's bundled CSS changes color-scheme to dark with the night class.
       QtWebEngine then paints an opaque dark canvas on live theme changes,
       ignoring the transparent root/page backgrounds. Stay on the light
       scheme so the canvas remains transparent; Anki's own colour variables
       still supply the dark theme palette. */
    color-scheme: light !important;
    --canvas: transparent !important;
    --canvas-elevated: transparent !important;
    --canvas-glass: transparent !important;
    --canvas-inset: transparent !important;
    --canvas-overlay: transparent !important;
}
html, body, .card {
    background-color: transparent !important;
}
"""


def _make_page_transparent(view) -> None:
    page = view.page()
    if page is not None:
        page.setBackgroundColor(QColor(0, 0, 0, 0))


def _prepare_view(view) -> None:
    view.setAttribute(Qt.WidgetAttribute.WA_TranslucentBackground, True)
    view.setAutoFillBackground(False)
    view.setStyleSheet("background: transparent;")
    _make_page_transparent(view)


def _main_views():
    for attr in _MAIN_VIEW_ATTRS:
        view = getattr(mw, attr, None)
        if view is not None:
            yield view


def _style_native_tint() -> None:
    dark = theme_manager.night_mode
    tint = _theme_rgba(dark)
    menubar = getattr(getattr(mw, "form", None), "menubar", None)
    if menubar is not None:
        # Anki's global stylesheet gives QMenuBar no background. Without a tint
        # it shows the blurred backdrop directly, leaving menu text hard to
        # read over dark wallpapers, so paint the same tint behind it.
        menubar.setStyleSheet(f"QMenuBar#menubar {{ background-color: {tint}; }}")

    central = getattr(getattr(mw, "form", None), "centralwidget", None)
    if central is not None:
        # Paint behind the transparent webviews so the window gets one native
        # semi-transparent tint layer instead of a duplicated CSS background.
        central.setAutoFillBackground(True)
        central.setBackgroundRole(QPalette.ColorRole.Window)
        palette = central.palette()
        palette.setColor(QPalette.ColorRole.Window, _theme_qcolor(dark))
        central.setPalette(palette)


def _refresh_main_views() -> None:
    # Runs after upstream's webview theme handlers, which reset the page
    # background to the opaque canvas colour.
    _style_native_tint()
    for view in _main_views():
        if _is_main_kind(_view_kind(view)):
            _make_page_transparent(view)


def _after_theme_did_change(view, *args, **kwargs) -> None:
    if _is_main_kind(_view_kind(view)):
        _make_page_transparent(view)


def _after_webview_init(view, *args, **kwargs) -> None:
    if _is_main_kind(_view_kind(view)):
        _prepare_view(view)


def _around_standard_css(view, _old):
    css = _old(view)
    if _is_main_kind(_view_kind(view)):
        css += _overlay_css()
    return css


def _init() -> None:
    mw.setAttribute(Qt.WidgetAttribute.WA_TranslucentBackground, True)
    mw.setAutoFillBackground(False)
    _style_native_tint()

    # The three main webviews already exist when add-ons load.
    for view in _main_views():
        if _is_main_kind(_view_kind(view)):
            _prepare_view(view)

    AnkiWebView.__init__ = wrap(AnkiWebView.__init__, _after_webview_init, "after")
    AnkiWebView.on_theme_did_change = wrap(
        AnkiWebView.on_theme_did_change, _after_theme_did_change, "after"
    )
    AnkiWebView.standard_css = wrap(
        AnkiWebView.standard_css, _around_standard_css, "around"
    )
    gui_hooks.theme_did_change.append(_refresh_main_views)

    # The main webviews captured AnkiWebView.on_theme_did_change before we
    # wrapped it, and a failing hook aborts the remaining theme hooks. Run the
    # refresh after the whole hook dispatch so it always comes last.
    theme_hook = gui_hooks.theme_did_change
    original_theme_hook_call = type(theme_hook).__call__

    def _call_theme_hooks(hook_self):
        try:
            return original_theme_hook_call(hook_self)
        finally:
            if hook_self is theme_hook:
                _refresh_main_views()

    type(theme_hook).__call__ = _call_theme_hooks


try:
    _init()
except Exception:
    # Leave Anki usable if an internal API changes; log for diagnosis.
    traceback.print_exc(file=sys.stdout)
