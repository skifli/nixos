#!/usr/bin/env python3
"""Defer AnkiMCP's server start until after the main window is open.

The add-on currently constructs its server and starts the background registration
thread inside `profile_did_open`. On slower machines registering every tool and
starting uvicorn competes with Anki's first deck-browser render, delaying the
main window. Replace `_on_profile_opened` so the server starts from a short
single-shot timer instead, while leaving the connection manager/validation setup
synchronous and guarding against the profile closing before the timer fires.
"""

import sys
from pathlib import Path

START = "def _on_profile_opened() -> None:"
END = "\ndef _reset_sync_registry_on_close() -> None:"

NEW_FUNCTION = '''def _on_profile_opened() -> None:
    """Called when Anki profile is loaded - initialize and optionally connect."""
    global _config_manager, _connection_manager

    # Get addon package name for config manager
    # In __init__.py, __name__ is the package name directly (e.g., "ankimcp")
    addon_package = __name__

    _config_manager = ConfigManager(addon_package)
    config = _config_manager.load()

    # Register the API key as a secret so file logging never writes it to disk
    # (OAuth tokens register themselves via CredentialsManager when loaded).
    from .file_log import register_secret
    register_secret(config.http_api_key)

    # Validate config and collect warnings for the user
    warnings: list[str] = []
    warnings.extend(validate_disabled_tools(config.disabled_tools))
    warnings.extend(
        validate_enabled_destructive_tools(config.enabled_destructive_tools)
    )
    warnings.extend(
        validate_enabled_opt_in_tools(config.enabled_opt_in_tools)
    )
    warnings.extend(validate_http_allowlist(config))
    warnings.extend(validate_http_api_key(config))
    warnings.extend(validate_media_download_limits(config))
    tunnel_config_warnings = [
        *validate_tunnel_server_url(config),
        *validate_tunnel_proxy(config),
    ]
    for warning in tunnel_config_warnings:
        print(f"AnkiMCP Server Warning: {warning}")
        get_logger().warning(warning)
    warnings.extend(tunnel_config_warnings)

    _connection_manager = ConnectionManager(config)

    # Always start the background thread (needed for both HTTP and tunnel), but
    # let Anki finish opening the profile and showing the main window first.
    # Registering every tool and starting uvicorn during profile_did_open holds
    # up the window on slower machines and competes with the first render.
    valid, error = config.is_valid()
    if valid:
        manager = _connection_manager
        profile = mw.pm.profile

        def start() -> None:
            # The profile may have closed, or another opened, before the timer.
            if (
                _connection_manager is not manager
                or mw.pm.profile is not profile
                or mw.col is None
            ):
                return
            manager.start()
            print("AnkiMCP Server: Started")
            # The warning dialog is modal (exec()), so it is shown only after start()
            # and from a later event-loop turn: a config warning must never hold the
            # server back, and on a headless Anki nobody is there to dismiss it.
            if warnings:
                mw.progress.single_shot(
                    0, lambda: _show_startup_warnings(warnings), False
                )

        mw.progress.single_shot(500, start, False)
    else:
        print(f"AnkiMCP Server: Start skipped - {error}")
        if warnings:
            mw.progress.single_shot(
                0, lambda: _show_startup_warnings(warnings), False
            )
'''


def main() -> None:
    path = Path(sys.argv[1])
    text = path.read_text(encoding="utf-8")
    start = text.index(START)
    end = text.index(END, start)
    updated = text[:start] + NEW_FUNCTION + text[end:]
    path.chmod(path.stat().st_mode | 0o200)
    path.write_text(updated, encoding="utf-8")


if __name__ == "__main__":
    main()
