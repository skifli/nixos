# Small CSS fixes that replace archived Zen store mods and keep a few
# usability workarounds without overriding Zen's own colours or transparency.
''
  /* Little Zen
     Keep the URL-bar-only strip and window backgrounds rounded to match
     Niri's 10px floating-window radius. */
  #main-window[zen-little-window] :is(body, #zen-main-app-wrapper, #zen-browser-background, #zen-toolbar-background) {
      border-radius: 10px !important;
  }

  #main-window[zen-little-window-urlbar-only] #urlbar > .urlbar-background {
      border-radius: 10px !important;
  }

  /* Keep URL-bar-only's fractional-height strip from showing a dark hairline. */
  :root[zen-little-window-urlbar-only] :is(body, #zen-main-app-wrapper) {
      background: light-dark(rgb(255, 255, 255), rgb(26, 26, 26)) !important;
  }

  /* Zen's non-reversed Little Zen rule sets `padding-inline: 6px 0`, leaving
     the URL bar flush with the right edge in page mode. Keep URL-bar-only
     full-width geometry untouched. */
  :root[zen-little-window]:not([zen-little-window-urlbar-only]) #nav-bar {
      box-sizing: border-box !important;
      padding-inline: var(--zen-space-6, 6px) !important;
  }

  /* Let Little Zen's URL-bar-only window follow its results height on
     Linux/Niri instead of pinning it with max-height (Zen issue #16878). */
  @media (-moz-platform: linux) {
      #main-window[zen-little-window][zen-little-window-urlbar-only][windowtype="navigator:browser"]:not([popup-window]) {
          max-height: none !important;
      }
  }

  /* Fix Little Zen page-mode dark rectangle and corner bleeding (Zen 1.27b + Niri):
     Niri clips the window to 10px rounded corners (clip-to-geometry), but the
     semi-transparent gradient (alpha 0.465) over transparent window background
     shows dark when focused (compositor uses black) and light when unfocused.
     Give the toolbar wrapper and window root an opaque background matching the
     toolbar colour so the gradient composites correctly and clipped corners blend. */
  :root[zen-little-window]:not([zen-little-window-urlbar-only]) {
      background: light-dark(rgb(246, 246, 248), rgb(28, 28, 30)) !important;
  }

  :root[zen-little-window]:not([zen-little-window-urlbar-only]) #zen-appcontent-navbar-wrapper {
      background: light-dark(rgb(246, 246, 248), rgb(28, 28, 30)) !important;
      border-radius: 10px 10px 0 0 !important;
  }

  /* Little Zen ignores the accent-derived text colour: it can come from the
     near-white/dark blank-window palette, which left the search popup text
     barely legible on its URL-bar surface. Use high-contrast neutral text and
     a readable selected suggestion row. */
  :root[zen-little-window] {
      --toolbox-textcolor: light-dark(rgba(20, 20, 20, 0.94), rgba(245, 245, 245, 0.94)) !important;
      --zen-urlbar-view-url-color: light-dark(#3a3a3a, #c6c6c6) !important;
  }

  :root[zen-little-window] .urlbarView-row[selected] {
      background-color: light-dark(rgba(0, 0, 0, 0.12), #4b4b4b) !important;
  }

  :root[zen-little-window] .urlbarView-row[selected] :is(
      .urlbarView-title,
      .urlbarView-url,
      .urlbarView-action,
      .urlbarView-title-separator
  ),
  :root[zen-little-window] .urlbarView-row[selected] .urlbarView-title-separator::before {
      color: light-dark(rgb(20, 20, 20), #fff) !important;
  }

  /* Replaces "No pinned tab reset btn" (legacy Zen store mod). */
  #tabbrowser-tabs .tabbrowser-tab[pinned]:not([zen-essential]):hover .tab-reset-button,
  #tabbrowser-tabs .tabbrowser-tab[pinned][visuallyselected]:not([zen-essential]) .tab-reset-button {
      display: none !important;
  }

  /* Replaces "Back Fwd Always Hidden" (legacy Zen store mod). */
  :root:not([customizing]) #zen-sidebar-top-buttons-separator,
  :root:not([customizing]) #back-button,
  :root:not([customizing]) #forward-button {
      display: none !important;
  }

  /* Ghost Tabs: fade unloaded tabs and folders while keeping their colour.
     Equivalent to the mod with opacity 50, saturation 100, and B&W off.
     Light mode needs a little more opacity to stay readable. */
  :root {
      --zen-ghost-tabs-opacity: 0.5;
  }

  :root[zen-should-be-dark-mode="false"] {
      --zen-ghost-tabs-opacity: 0.72;
  }

  @media -moz-pref("zen.view.window.scheme", 1) {
      :root:not([zen-should-be-dark-mode="true"]) {
          --zen-ghost-tabs-opacity: 0.72;
      }
  }

  @media -moz-pref("zen.view.window.scheme", 2) and (prefers-color-scheme: light) {
      :root:not([zen-should-be-dark-mode="true"]) {
          --zen-ghost-tabs-opacity: 0.72;
      }
  }

  .tabbrowser-tab[pending="true"] {
      opacity: var(--zen-ghost-tabs-opacity);
  }

  zen-folder:not(:has(.tab-label-container-editing)):not(
          :has(.tabbrowser-tab:not([pending="true"]))
      )
      :is(.tab-group-label, .tab-label-container, .tab-group-folder-icon) {
      opacity: var(--zen-ghost-tabs-opacity);
  }

  /* The main Zen window is tiled flush against the screen, so Firefox's GTK
     CSD corner radius should not round it on Wayland. Floating Settings and
     Little Zen are clipped to 10px by Niri; keep Little Zen's inner radius. */
  :root[customtitlebar][sizemode="normal"]:not([tiled]):not([zen-little-window])
      :is(body, #zen-main-app-wrapper, #zen-browser-background) {
      border-radius: 0 !important;
  }

  /* Floating Statusbar (CSS from qumeqa/floating-statusbar, folded in so we
     do not depend on the archived mod). */
  #statuspanel {
      margin: 10px !important;
  }

  #statuspanel-label {
      border-radius: 100px !important;
      padding: 6px 12px !important;
      border: none !important;
      background: var(--arrowpanel-background) !important;
  }

  /* Floating bottom-centre find bar (replaces the Better Find Bar Sine mod).
     Layout and a near-opaque neutral surface so the panel stays legible over
     page content; controls and textbox keep Zen's native colours. */
  findbar {
      position: fixed !important;
      bottom: 15px !important;
      left: 50% !important;
      transform: translateX(-50%);
      width: 90% !important;
      max-width: 800px !important;
      height: auto !important;
      margin: 0 !important;
      padding-block: 6px !important;
      overflow: visible !important;
      border-radius: var(--zen-border-radius, 8px) !important;
      background-color: light-dark(rgba(246, 246, 248, 0.96), rgba(28, 28, 30, 0.96)) !important;
      color: light-dark(#1c1c1c, rgba(255, 255, 255, 0.92)) !important;
      border: 1px solid var(--chrome-content-separator-color, rgba(128, 128, 128, 0.25)) !important;
      box-shadow: 0 5px 10px rgba(0, 0, 0, 0.5) !important;
      transition: transform 0.35s ease !important;
  }

  findbar .findbar-container {
      flex-wrap: wrap;
      height: auto !important;
      row-gap: 10px;
      overflow-x: auto !important;
  }

  findbar .findbar-container > :first-child {
      width: 100% !important;
  }

  findbar .findbar-container .findbar-textbox {
      flex-grow: 1;
  }

  findbar[hidden] {
      transform: translateX(-50%) translateY(150px);
  }

  @starting-style {
      findbar {
          transform: translateX(-50%) translateY(150px);
      }
  }

  /* Keep Zen toasts (zoom level etc.) away from the screen edges, except in
     Little Zen where they keep Zen's native placement below the toolbar.
     Zen's accent gradient is dark in both schemes, but light mode inherited
     dark text; force a high-contrast white foreground and readable controls. */
  :root:not([zen-little-window]) #zen-toast-container {
      top: 12px !important;
      transform: none !important;
  }

  :root[zen-little-window] #zen-toast-container {
      top: calc(var(--zen-toolbar-height) + 8px) !important;
      transform: none !important;
  }

  #zen-toast-container .zen-toast {
      color: #fff !important;
  }

  #zen-toast-container .zen-toast .description {
      opacity: 0.9 !important;
  }

  #zen-toast-container .zen-toast label span {
      color: #fff !important;
      background: rgba(0, 0, 0, 0.28) !important;
  }

  #zen-toast-container .zen-toast button {
      color: #fff !important;
      background: rgba(0, 0, 0, 0.22) !important;
      border-top-color: rgba(255, 255, 255, 0.16) !important;
      outline-color: rgba(255, 255, 255, 0.08) !important;
  }

  #zen-toast-container .zen-toast button .button-icon {
      opacity: 1 !important;
  }

  :root:not([zen-right-side="true"]) #zen-toast-container {
      right: 12px !important;
      left: auto !important;
  }

  :root[zen-right-side="true"] #zen-toast-container {
      left: 12px !important;
      right: auto !important;
  }
''
