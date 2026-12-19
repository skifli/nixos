# Three-layer configuration overview:
#
# 1. policies (top-level, policies.json)
#    DisableAppUpdate, DisablePocket, etc. — enforced, user can't change
#
# 2. policies.Preferences (in policies.json)
#    Locked preference values like browser.startup.homepage — enforced, user can't change
#
# 3. profiles.*.settings (prefs.js)
#    User preferences like zen.* settings — defaults, user can change in browser
#
# Key rules for profiles.*.settings:
# - ALWAYS quote non-Zen keys: "browser.tabs.warnOnClose" = false;
# - Don't use nested notation for browser.*: don't do browser = { tabs.warnOnClose = ... }
# - Zen.* settings work reliably with quoted keys
# - Settings persist to prefs.js; user can override in browser
#
# Troubleshooting settings not persisting: see issue #293
# https://github.com/0xc000022070/zen-browser-flake/issues/293
#
# Source - https://github.com/0xc000022070/zen-browser-flake/blob/main/examples/02b-settings-preferences.nix
{ hostVars, ... }: {
  /**
     *************************************************************************
    * Locale                                                                   *
    **************************************************************************
  */
  "intl.locale.requested" = hostVars.locale-simple; # Browser UI language

  /**
     *************************************************************************
    * Startup, onboarding, "default browser" nags                              *
    **************************************************************************
  */
  "browser.startup.page" = 3; # Restore previous session
  "browser.startup.homepage" = "";
  "browser.startup.firstrunSkipsHomepage" = true;
  "browser.startup.homepage_override.mstone" = "ignore";

  "browser.aboutConfig.showWarning" = false;
  "browser.aboutwelcome.enabled" = false;
  "trailhead.firstrun.didSeeAboutWelcome" = true;

  "browser.shell.checkDefaultBrowser" = false;
  "browser.tabs.firefox-view" = false;

  /**
     *************************************************************************
    * New tab / Activity Stream                                                *
    **************************************************************************
  */
  "browser.newtabpage.activity-stream.enabled" = false;
  "browser.newtabpage.pinned" = "[]"; # string pref (a JSON list), not a bool

  # If Activity Stream is enabled again, these keep it quiet by default.
  "browser.topsites.contile.enabled" = false;
  "browser.newtabpage.activity-stream.feeds.snippets" = false;
  "browser.newtabpage.activity-stream.feeds.topsites" = false;
  "browser.newtabpage.activity-stream.feeds.section.topstories" = false;
  "browser.newtabpage.activity-stream.section.highlights.includePocket" = false;
  "browser.newtabpage.activity-stream.showSponsored" = false;
  "browser.newtabpage.activity-stream.showSponsoredTopSites" = false;
  "browser.newtabpage.activity-stream.improvesearch.topSiteSearchShortcuts.havePinned" = "";
  "browser.newtabpage.activity-stream.improvesearch.topSiteSearchShortcuts.searchEngines" = "";

  /**
     *************************************************************************
    * UI / tabs / URL bar                                                      *
    **************************************************************************
  */
  "browser.ctrlTab.sortByRecentlyUsed" = true;

  "browser.toolbars.bookmarks.visibility" = "never"; # always|never|newtab
  "browser.bookmarks.defaultLocation" = "toolbar";
  "browser.bookmarks.restore_default_bookmarks" = false;

  "browser.urlbar.suggest.history" = false;
  "browser.urlbar.suggest.openpage" = true; # Will then suggest Pins, Essentials, etc!
  "browser.urlbar.suggest.recentsearches" = false;
  "browser.urlbar.suggest.topsites" = false;

  /**
     *************************************************************************
    * Search, recommendations, discovery                                       *
    **************************************************************************
  */
  "browser.search.update" = false;
  "browser.search.suggest.enabled" = false;
  "browser.search.suggest.enabled.private" = false;
  "browser.discovery.enabled" = false;

  "browser.newtabpage.activity-stream.asrouter.userprefs.cfr.addons" = false;
  "browser.newtabpage.activity-stream.asrouter.userprefs.cfr.features" = false;

  /**
     *************************************************************************
    * Extensions                                                                *
    **************************************************************************
  */
  "extensions.update.enabled" = true;
  "extensions.extensions.activeThemeID" = "firefox-compact-light@mozilla.org";

  "extensions.screenshots.disabled" = true;

  "extensions.getAddons.cache.enabled" = false;
  "extensions.getAddons.showPane" = false;
  "extensions.htmlaboutaddons.recommendations.enabled" = false;

  "extensions.ui.sitepermission.hidden" = true;
  "extensions.ui.locale.hidden" = true;
  "extensions.allowPrivateBrowsingByDefault" = true;

  # Stops any potential conflict with Nix/Home Manager installing extensions.
  "extensions.autoDisableScopes" = 0;
  "extensions.enabledScopes" = 15;
  # These locally maintained XPI files are unsigned. Zen honors this preference
  # (unlike official Firefox release builds, which ignore it).
  "xpinstall.signatures.required" = false;

  "extensions.formautofill.available" = "off";
  "extensions.formautofill.addresses.enabled" = false;
  "extensions.formautofill.creditCards.available" = false;
  "extensions.formautofill.creditCards.enabled" = false;
  "extensions.formautofill.heuristics.enabled" = false;

  "extensions.webextensions.restrictedDomains" = "";

  # WebCompat (usually safe to keep enabled)
  "extensions.webcompat.enable_picture_in_picture_overrides" = true;
  "extensions.webcompat.enable_shims" = true;
  "extensions.webcompat.perform_injections" = true;
  "extensions.webcompat.perform_ua_overrides" = true;

  # ARM64 Widevine is sourced from nixpkgs and exposed through MOZ_GMP_PATH in zen.nix.
  "media.eme.enabled" = true;
  "media.gmp-widevinecdm.enabled" = true;
  "media.gmp-widevinecdm.visible" = true;
  "media.gmp-widevinecdm.autoupdate" = false;

  /**
     *************************************************************************
    * Privacy & security                                                       *
    **************************************************************************
  */
  # Do not reveal enabled plugins:
  # https://mail.mozilla.org/pipermail/firefox-dev/2013-November/001186.html
  "plugins.enumerable_names" = "";
  "plugin.state.flash" = 0;

  "dom.security.https_only_mode" = true;
  "dom.security.https_only_mode_ever_enabled" = true;
  "network.socket.ip_addr_any.disabled" = true; # Disallow binding to 0.0.0.0

  "privacy.globalprivacycontrol.enabled" = true;
  "privacy.query_stripping.enabled" = true;
  "privacy.query_stripping.enabled.pbmode" = true;
  "privacy.donottrackheader.enabled" = true;

  "privacy.purge_trackers.enabled" = true;
  "privacy.trackingprotection.enabled" = true;
  "privacy.trackingprotection.fingerprinting.enabled" = true;
  "privacy.trackingprotection.socialtracking.enabled" = true;
  "privacy.trackingprotection.cryptomining.enabled" = true;

  "privacy.resistFingerprinting" = false;
  "privacy.resistFingerprinting.block_mozAddonManager" = true;

  # Popups
  "dom.block_multiple_popups" = true;

  # Clear on shutdown (these are defaults; enable in UI if desired)
  # NOTE: Zen 1.24 / Firefox 128+ migrated to privacy.clearOnShutdown_v2.*.
  # Once privacy.sanitize.clearOnShutdown.hasMigratedToNewPrefs3 is set, the
  # old privacy.clearOnShutdown.* keys are ignored, so only the _v2 keys below
  # have any effect (this is what was wiping cookies/logins on shutdown).
  # The migration flag is set explicitly so a fresh profile cannot run the
  # one-time migration and pull the legacy cookies=true default over these.
  "privacy.sanitize.sanitizeOnShutdown" = true;
  "privacy.sanitize.clearOnShutdown.hasMigratedToNewPrefs3" = true;
  "privacy.clearOnShutdown_v2.cache" = true;
  "privacy.clearOnShutdown_v2.cookiesAndStorage" = false;
  "privacy.clearOnShutdown_v2.browsingHistoryAndDownloads" = false;
  "privacy.clearOnShutdown_v2.formdata" = true;
  "privacy.clearOnShutdown_v2.siteSettings" = false;

  # Login / autofill
  "signon.rememberSignons" = false;
  "browser.formfill.enable" = false;

  /**
     *************************************************************************
    * Telemetry, studies, crash reporting                                      *
    **************************************************************************
  */
  "app.shield.optoutstudies.enabled" = false;
  "experiments.supported" = false;
  "experiments.enabled" = false;
  "experiments.manifest.uri" = "";

  "app.normandy.enabled" = false;
  "app.normandy.api_url" = "";

  "datareporting.healthreport.uploadEnabled" = false;
  "datareporting.healthreport.service.enabled" = false;
  "datareporting.policy.dataSubmissionEnabled" = false;
  "datareporting.policy.dataSubmissionPolicyAcceptedVersion" = 2;

  "toolkit.telemetry.enabled" = false;
  "toolkit.telemetry.unified" = false;
  "toolkit.telemetry.server" = "data:,";
  "toolkit.telemetry.archive.enabled" = false;
  "toolkit.telemetry.newProfilePing.enabled" = false;
  "toolkit.telemetry.shutdownPingSender.enabled" = false;
  "toolkit.telemetry.updatePing.enabled" = false;
  "toolkit.telemetry.bhrPing.enabled" = false;
  "toolkit.telemetry.firstShutdownPing.enabled" = false;
  "toolkit.telemetry.coverage.opt-out" = true;

  "toolkit.coverage.opt-out" = true;
  "toolkit.coverage.endpoint.base" = "";

  "browser.newtabpage.activity-stream.telemetry" = false;
  "browser.ping-centre.telemetry" = false;

  "breakpad.reportURL" = "";
  "browser.tabs.crashReporting.sendReport" = false;
  "browser.crashReports.unsubmittedCheck.autoSubmit2" = false;

  /**
     *************************************************************************
    * Permissions defaults                                                     *
    **************************************************************************
  */
  # 0=always ask (default), 1=allow, 2=block
  "permissions.default.geo" = 0;
  "permissions.default.camera" = 0;
  "permissions.default.microphone" = 0;
  "permissions.default.xr" = 0; # Virtual Reality

  # Enable the page API; ../policies.nix handles the default block and exception.
  "dom.webnotifications.enabled" = true;
  "dom.webnotifications.serviceworker.enabled" = false;

  /**
     *************************************************************************
    * Performance / media                                                      *
    **************************************************************************
  */
  "gfx.webrender.all" = true; # Force enable GPU acceleration
  "widget.dmabuf.force-enabled" = true; # Required in recent Firefoxes - https://github.com/niri-wm/niri/blob/59a10015610bb7d068a82ce1c386fcd8b44f6c52/docs/wiki/Application-Issues.md#zen-browser
  "media.ffmpeg.vaapi.enabled" = true;
  "media.videocontrols.picture-in-picture.video-toggle.enabled" = true;
  "reader.parse-on-load.force-enabled" = true;

  "network.http.http3.enabled" = true;

  /**
     *************************************************************************
    * Zen-specific UI prefs                                                    *
    **************************************************************************
  */
  "layout.css.devPixelsPerPx" = -1;

  "browser.tabs.allow_transparent_browser" = false; # So WEB PAGES (not the sidebar) cannot be transparent!

  "zen.window-sync.enabled" = true; # Decouple from windows and instead couple tabs to spaces

  # Zen Library (new in 1.23; 1.24 keeps only the master switch - the
  # last-tab/history/media sub-prefs no longer exist in 1.24.2b)
  "zen.library.enabled" = true;

  # Not using https://sameerasw.com/zen#intro anymore so now set to false
  "zen.theme.acrylic-urlbar" = true;
  "zen.theme.acrylic-sidebar" = true;
  "widget.transparent-windows" = true;
  # Keep tiled browser corners square instead of following GTK CSD rounding.
  "widget.gtk.rounded-bottom-corners.enabled" = false;
  "zen.theme.gradient.show-custom-colors" = true;

  # "zen.theme.accent-color" = "#FFFFFF"; # Doesn't work?
  "zen.theme.accent-color" = "AccentColor"; # https://github.com/search?q=repo%3Azen-browser%2Fdesktop+%2F(%3F-i)AccentColor%2F&type=code - Does native accent color I do believe
  "zen.theme.border-radius" = 8;
  "zen.theme.content-element-separation" = 0;
  "zen.theme.dark-mode-bias" = 0.3;
  "zen.theme.essentials-favicon-bg" = true;
  "zen.theme.gradient" = true;
  "zen.theme.hide-tab-throbber" = true;
  "zen.theme.styled-status-panel" = false;
  "zen.theme.use-system-colors" = false;
  # Sine replaces Zen Mods; avoid also loading any stale native themes.css.
  "zen.themes.disable-all" = true;

  # New Sine version adds these by default; keep the old Tidy Popup behaviour.
  "mod.forkedtidypopup.usetidyextension" = false;
  "mod.forkedtidypopup.usecenterbookmarkbar" = false;

  # Reopen Closed Tabs Menu: compact searchable list; keep Sync out of the popup.
  "extensions.reopen-closed-tabs.shortcut-key" = "Alt+Shift+T";
  "extensions.reopen-closed-tabs.show-sync-tabs" = false;

  # Context Menu Icons: enable icons with Default (FluentUI) on Zen.
  "svg.context-properties.content.enabled" = true;
  "cmi-Switch-Icon-Package" = 1;
  "cmi-Switch-Gecko-Branch" = 1;

  # Tidy Downloads: rename completed downloads using Google Gemini.
  "extensions.downloads.enable_ai_renaming" = true;
  "extensions.downloads.ai_provider" = "google";
  "extensions.downloads.google_model" = "gemini-3.5-flash-lite";

  "zen.urlbar.behavior" = "float";
  "zen.urlbar.replace-newtab" = true;
  # Zen 1.27b site search: keep Tab as the trigger; Space stays ordinary text.
  "zen.urlbar.site-search.space-key" = false;
  # Zen 1.27b integrations stay available; each service is opted in individually.
  "zen.integrations.enabled" = true;

  "zen.view.drag-window-from-content" = false; # Disable added feature from v1.21.11b - without this Zen will move the window when dragging empty space at the top (which on a tiling compositor like mine is not behaviour I want) - I do not like this feature at all but that's my personal preference! maubg the goat <3.
  "zen.view.compact.animate-sidebar" = false; # Just quicker - me likey
  "zen.view.compact.enable-at-startup" = false; # Now it's usually on my main monitor so tis fine...
  "zen.view.compact.hide-tabbar" = true;
  "zen.view.compact.hide-toolbar" = true;
  "zen.view.compact.toolbar-hide-after-hover.duration" = 250; # Makes it better if I accidentally trigger it compared to the 1000 default (as of 07/08/2026 anyway)
  "zen.view.experimental-no-window-controls" = true;
  "zen.view.hide-window-controls" = true; # https://github.com/zen-browser/desktop/pull/13554
  "zen.view.sidebar-expanded" = true;
  "zen.view.use-single-toolbar" = true;

  "zen.watermark.enabled" = false;
  "zen.welcome-screen.seen" = true;
  "zen.widget.linux.transparency" = true; # ENABLE transparent sidebar
  "zen.workspaces.continue-where-left-off" = true;
  "zen.workspaces.switch-animation-duration" = 0; # THANK YOU https://discord.com/channels/1234768000293535785/1234768002675638364/1552598227314942013
  # Expand a URL-bar-only Little Zen search into a separate page window, so
  # the search popup stays centred while the page window opens bottom-right.
  "zen.little-window.urlbar-opens-new-window" = true;

  # Browser lives on the left monitor, so the sidebar is on the left to match
  # the outer screen edge for easy edge-reveal. The scrollbar stays on the left
  # too, keeping all vertical controls together and leaving the right side clean.
  "zen.tabs.vertical.right-side" = false;
  "theme.floating_history.position" = "left";
  "layout.scrollbar.side" = 3; # 3 = left

  # Misc
  "devtools.toolbox.host" = "right"; # Opposite the sidebar so they don't stack on the left
  "widget.use-xdg-desktop-portal.file-picker" = 1; # Force the use of the XDG desktop portal file picker

  /**
     *************************************************************************
    * Optional ideas (commented out)                                           *
    **************************************************************************
  */
  # UI customization state is a large JSON blob; declare only if you want fully
  # reproducible toolbar layouts.
  # "browser.uiCustomization.state" = builtins.toJSON { };

  # More hardening (can break some sites / make debugging harder):
  # "privacy.firstparty.isolate" = true;
  # "privacy.partition.network_state" = true;
  # "privacy.sanitize.sanitizeOnShutdown" = lockTrue;
  # "browser.sessionstore.privacy_level" = 2;
}
