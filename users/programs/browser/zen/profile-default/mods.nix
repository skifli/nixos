# Declarative mod installation through Sine (Linux only)
# Mod IDs are the directory names under https://github.com/sineorg/store/tree/main/mods
# Legacy Zen theme-store UUIDs still work as a fallback.
# Note: Browser must be restarted for changes to take effect.
[
  # Chosen on 11-05-2026, at which point the store showed 7 pages (12 per page, 77 items)
  # Updated with Sine stuff and more on 19-12-2026.

  # I think cus of new updates looks bad "2317fd93-c3ed-4f37-b55a-304c1816819e" # Audio Indicator Enhanced
  "f966100a-4fed-4df5-a082-f001c5bd654e" # Tidy Popup & Extension (Sine)
  # "e51b85e6-cef5-45d4-9fff-6986637974e1" # smaller zen toast popup - commented out because it Moves the toast to the top and sets 30% black text, making e.g., the zoom toast unreadable
  # Bugged out some pages and added not coloured correctly corners "7d577b21-4685-4db2-bb17-d39d08eec199" # Bleeding Corners Fix
  # Caused some graphical issues with favicons "6f11c932-b992-433e-8c80-56a613cc511e" # Left close button
  # "bc25808c-a012-4c0d-ad9a-aa86be616019" # sleek border
  # "cb5efa80-f1e1-43ce-8c0b-fece8462d225" # Container Halo
  "reopen-closed-tabs" # Reopen Closed Tabs Menu (Sine)
  "context-menu-icons" # Context Menu Icons (Sine)
  "zen-tidy-downloads" # Tidy Downloads (Sine)
  "4ab93b88-151c-451b-a1b7-a1e0e28fa7f8" # No Sidebar Scrollbar (Zen Mods)
  # Ghost Tabs is implemented locally in userChrome.nix (not in the Sine store).
]
# sine.enable installs the Sine engine and its autoconfig loader.
# sine.mods is fetched by a post-login user timer, so mods refresh after
# graphical login rather than by Sine's own updater, which is disabled for
# managed mods. Run `systemctl --user start zen-sine-mods-update.service` to
# refresh them during the same session.
#
# A mod ID missing from the Sine store falls back to the vanilla Zen theme
# store. If neither responds, the installed copy is kept and a warning printed.
#
# Mod preference defaults are applied on startup, so a mod renders as its author
# intended without opening about:preferences first. Anything changed later in
# Sine's settings UI overrides them and survives switches.
#
# sine.enable conflicts with the `mods` option (see 05-mods-installation.nix);
# pick one per profile. Note: browser must be restarted for changes to take effect.
