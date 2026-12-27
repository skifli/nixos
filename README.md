# nixOS - An indubitably splendiferous configuration

![NixOS](https://img.shields.io/badge/NixOS-26.05-blue?logo=nixos) ![Flakes](https://img.shields.io/badge/Flakes-enabled-blue) ![Wayland](https://img.shields.io/badge/Wayland-Niri-purple) [![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

- [nixOS - An indubitably splendiferous configuration](#nixos---an-indubitably-splendiferous-configuration)
  - [Hosts](#hosts)
  - [Users](#users)
  - [Binary cache](#binary-cache)
  - [GitHub workflows](#github-workflows)
  - [Keyboard-centric workflow](#keyboard-centric-workflow)
    - [The navigation layers](#the-navigation-layers)
    - [Kanata usage](#kanata-usage)
    - [Waynav usage](#waynav-usage)
    - [Niri usage](#niri-usage)
    - [Nirius usage](#nirius-usage)
    - [Shell and clipboard scripts](#shell-and-clipboard-scripts)
  - [User configuration and scripts](#user-configuration-and-scripts)
    - [How scripts work across users](#how-scripts-work-across-users)
    - [ami's custom scripts and tools](#amis-custom-scripts-and-tools)
  - [(Some) available program options](#some-available-program-options)
  - [Screenshots](#screenshots)
  - [Inspirations and credits](#inspirations-and-credits)

![Example image of my configuration in use!](assets/cover.png)

> [!WARNING]
> The image above is _very_ out of date. I'll update it when Ghostty blur lands in stable, but be aware a lot of changes have occurred since that picture was taken (whoops!)

A modular NixOS + Home Manager configuration which aims to, among other things, facilitate keyboard-centric navigation (every relevant option has an equivalent mouse control though as I'm also still learning)! It is easily extensible but comes with the following opinionated default setup:

- A Wayland display server running the **niri** scrollable-tiling compositor, with auto-login via **greetd**.
- **Wayle** as the unified desktop shell (handling bar, notifications, and the OSD).
- **Vicinae** as the app launcher (an open-source launcher inspired by Raycast).
- **Ghostty** with **Zsh**, **Starship** prompt, and **Atuin** history.
- **Helix** as a TUI editor and **Zed** as a GUI editor.
- **Yazi** as a TUI and **Dolphin** as a GUI file explorer.
- A fully declarative **Zen Browser** configuration.
- Automatic light/dark theme switching using **Stylix** and **sunwait**.
- Secret encryption via **Agenix**.
- And much, much more...

This is the configuration that started my NixOS journey, and it has stayed with me ever since. Therefore, there may be some anti-patterns, and non idiomatic ways of doing things in my configuration that go against how you should "Nix". However, the configuration has served me well over the more than a year straight that I have used Nix, and considering the fact that it has been the only distro I have not switched back to Windows after using, I am satisfied. Plus, the way I configured it at the start was with modularity in mind, so there is actually barely any technical debt when editing it - thanks past me :3!

## Hosts

| Hostname     | Architecture    | Graphics | Notes                                                                                |
| ------------ | --------------- | -------- | ------------------------------------------------------------------------------------ |
| `lyra`       | `x86_64-linux`  | Intel    | CachyOS kernel.                                                                      |
| `fydetabduo` | `aarch64-linux` | Panthor  | FydeTab Duo, uses [fyde-nix](https://github.com/NixOnFyde/fyde-nix) hardware module. |

## Users

| Username | Description            | Default Shell | Desktop Environment                            |
| -------- | ---------------------- | ------------- | ---------------------------------------------- |
| `ami`    | Mah user               | `zsh`         | Niri + Wayle + Vicinae + Ghostty + Zen Browser |
| `fynix`  | FydeTab Duo user       | `zsh`         | Niri + Wayle + Vicinae + Foot + Zen Browser    |
| `rescue` | In case of kaboom user | `bash`        | Fallback system user so none                   |

## Binary cache [![Build & cache](https://github.com/skifli/nixos/actions/workflows/nix-build.yml/badge.svg)](https://github.com/skifli/nixos/actions/workflows/nix-build.yml)

GitHub Actions builds the `lyra` and `fydetabduo` NixOS configurations and uploads their closures, including light/dark specialisations, to my self-hosted [Xilo](https://github.com/stubbedev/xilo). The workflow also uploads the Anki Seara addon. Lyra uses GitHub's hosted x86_64 runner; FydeTab Duo uses the hosted `ubuntu-24.04-arm` runner.

## GitHub workflows

My configuration also uses some other GitHub Actions located in [`.github/workflows/`](.github/workflows/):

- [`flake-checker.yml`](.github/workflows/flake-checker.yml): Runs weekly checks on `flake.lock` health.
- [`nix-build.yml`](.github/workflows/nix-build.yml): Builds `lyra` and `fydetabduo` (including available light/dark specialisations) and uploads their closures, plus the Anki Seara addon, to Xilo.
- [`nix-maid.yml`](.github/workflows/nix-maid.yml): Runs [`statix`](https://github.com/molybdenumsoftware/statix), [`deadnix`](https://github.com/astro/deadnix), and [`alejandra`](https://github.com/kamadorueda/alejandra) on pushes/PRs, automatically opening a PR with the changes.
- [`update-lockfile.yml`](.github/workflows/update-lockfile.yml): Scheduled weekly run (Sundays at 05:00 UTC) that automatically updates `flake.lock` and opens an automated PR. It then runs [`.github/scripts/config-audit.py`](.github/scripts/config-audit.py) to post an audit of every changed input on the PR and in the job summary, alongside an optional AI summary.
- [`update-nix-sources.yml`](.github/workflows/update-nix-sources.yml): Scheduled weekly run (Sundays at 05:00 UTC) that checks pinned `fetchFromGitHub` sources and opens or updates an automated PR. It uses the shared audit library from [`.github/scripts/config_audit_lib.py`](.github/scripts/config_audit_lib.py).
- [`dependabot.yml`](.github/dependabot.yml): Make sure the GitHub Actions dependencies are up to date, weekly.

## Keyboard-centric workflow

A major goal of this config is being able to control as close as possible to everything from the keyboard without needing to constantly move my hand for the mouse (this is also made harder by the fact I don't have half a finger)!

### The navigation layers

1. **Window & workspace level**: Controlled via [Niri](https://github.com/YaLTeR/niri) (`Mod + H/J/K/L` and arrow keys).
2. **Standard GUI applications without Vim keys**: Controlled via [Kanata](https://github.com/jtroo/kanata) mouse emulation (`Space` held + `E/S/D/F` for movement, `J/K/M` for clicks).
3. **Screen grid**: Controlled via [waynav](https://github.com/kovetskiy/waynav) (`Mod + ;` followed by quadrant keys `Q/W/A/S` and `Space` to click).
4. **Web browser navigation**: Controlled in [Zen Browser](https://zen-browser.app/) via the [Vimium-FF](https://addons.mozilla.org/en-GB/firefox/addon/vimium-ff/) extension (`f`, `F`, `d`, `u`, `gg`, `G`).
5. **Files, shell, and clipboard**: Via [Ghostty](https://ghostty.org/), [Yazi](https://yazi-rs.github.io/), and custom shell commands (`copyl`, `blammo`, `$blammo_in`).
6. **Global search and launching**: Handled via [Vicinae](https://vicinae.com/) (`Mod + D`), [Fuzzel](https://codeberg.org/dnkl/fuzzel), and custom layout scripts.

### Kanata usage

Configured in [`users/programs/keyboard/kanata.nix`](users/programs/keyboard/kanata.nix), with the default / current configuration (which is in [`users/ami/variables.nix`](users/ami/variables.nix)) being in a Lenovo Calliope UK ISO layout:

- **Activating mouse mode**: Tap `Space` to type a normal space. Hold `Space` (longer than 250ms) to activate mouse mode.
- **Toggle lock**: While in mouse mode, pressing `n` toggles mouse mode permanently ON so you don't have to keep holding space. Tap `n` again to unlock.
- **Left hand (movement and modifiers)**:
  - `E` / `S` / `D` / `F`: Move cursor Up / Left / Down / Right (with smooth acceleration).
  - `A`: Hold Shift (for shift-clicking or text selection).
  - `G`: Hold Ctrl (for multi-selection).
  - `Q`: Hold Super / Meta.
  - `T`: Hold Alt.
- **Right hand (clicks, scrolling, zoom)**:
  - `J`: Left click and drag (hold `J` while moving with `E/S/D/F` to drag-select).
  - `K`: Right click.
  - `M`: Middle click.
  - `I` / `O`: Scroll down / Scroll up.
  - `W` / `R`: Scroll left / Scroll right.
  - `L`: Hold for slow precision mode (movement set to 1px micro-steps).
  - `U` / `P`: Zoom in / Zoom out (`Ctrl+=` / `Ctrl+-` macros).

### Waynav usage

Configured in [`users/programs/misc/waynav.nix`](users/programs/misc/waynav.nix).

Press **`Mod + ;`** (Super + Semicolon) to spawn a fullscreen overlay on the focused monitor:

| Key / Keybinding      | Action                         | Description                                                            |
| :-------------------- | :----------------------------- | :--------------------------------------------------------------------- |
| `Mod + ;`             | **Activate waynav**            | Spawns the fullscreen 2 by 2 overlay on the active output.             |
| `Q` / `W`             | **Top-left / Top-right**       | Bisects the current target region into the upper quadrants.            |
| `A` / `S`             | **Bottom-left / Bottom-right** | Bisects the current target region into the lower quadrants.            |
| `G`                   | **3×3 grid mode**              | Splits the active region into a 3 by 3 grid for finer selection.       |
| `H` / `J` / `K` / `L` | **Vim nudge**                  | Micro-adjusts the target region left / down / up / right.              |
| `Space` / `Return`    | **Left click & exit**          | Warps the cursor to the target center, left-clicks, and closes waynav. |
| `D`                   | **Double click & exit**        | Warps and performs a double-click before exiting.                      |
| `R`                   | **Right click & exit**         | Warps and performs a right-click before exiting.                       |
| `M`                   | **Middle click & exit**        | Warps and performs a middle-click (e.g. to open links in new tabs).    |
| `Backspace`           | **History back**               | Reverts the last bisection step.                                       |
| `Escape` / `;`        | **Dismiss**                    | Closes the overlay immediately without clicking or warping.            |

### Niri usage

Configured in [`users/programs/compositor/niri/binds.nix`](users/programs/compositor/niri/binds.nix):

<details>
<summary>Focus and movement</summary>

| Keybinding                        | Action                                                                                          |
| :-------------------------------- | :---------------------------------------------------------------------------------------------- |
| `Mod + H` / `Mod + Left`          | Focus column left                                                                               |
| `Mod + L` / `Mod + Right`         | Focus column right                                                                              |
| `Mod + J` / `Mod + Down`          | Focus window down (in a vertical column)                                                        |
| `Mod + K` / `Mod + Up`            | Focus window up (in a vertical column)                                                          |
| `Mod + Ctrl + J` / `Down`         | Focus workspace down                                                                            |
| `Mod + Ctrl + K` / `Up`           | Focus workspace up                                                                              |
| `Mod + 1` / `Mod + Alt + Up`      | Focus upper monitor (`HDMI-A-2`)                                                                |
| `Mod + 2` / `Mod + Alt + Down`    | Focus lower monitor (`DP-1`)                                                                    |
| `Mod + Shift + 1 .. 8`            | Jump straight to workspace 1 through 8                                                          |
| `Mod + Tab`                       | Smart overview (centers active workspaces)                                                      |
| `Mod + Shift + Tab`               | Standard overview toggle                                                                        |
| `Mod + A`                         | Interactive window switcher menu ([`window-switcher.sh`](users/ami/scripts/window-switcher.sh)) |
| `Alt + Tab` / `Alt + Shift + Tab` | Next / previous recent window                                                                   |
| `Alt + grave`                     | Focus next window on the current monitor                                                        |
| `Mod + Shift + H` / `Left`        | Move column left                                                                                |
| `Mod + Shift + L` / `Right`       | Move column right                                                                               |
| `Mod + Shift + J` / `Down`        | Move window down in column                                                                      |
| `Mod + Shift + K` / `Up`          | Move window up in column                                                                        |
| `Mod + Ctrl + Shift + J` / `Down` | Move column to workspace down                                                                   |
| `Mod + Ctrl + Shift + K` / `Up`   | Move column to workspace up                                                                     |
| `Mod + Shift + Home` / `End`      | Move column to first / last position                                                            |
| `Mod + Comma` / `Mod + Period`    | Consume window into column / Expel window from column                                           |
| `Mod + Alt + Shift + H/J/K/L`     | Nudge floating window 10% in direction                                                          |

</details>

<details>
<summary>Window sizing and column controls</summary>

| Keybinding                    | Action                                                         |
| :---------------------------- | :------------------------------------------------------------- |
| `Mod + W`                     | Toggle tabbed column view (stacks column vertically with tabs) |
| `Mod + Equal` (`+`)           | Increase column width (+10%)                                   |
| `Mod + Minus` (`-`)           | Decrease column width (-10%)                                   |
| `Mod + C`                     | Center column                                                  |
| `Mod + M`                     | Maximize column                                                |
| `Mod + F11`                   | Toggle fullscreen                                              |
| `Mod + Shift + F11`           | Toggle windowed fullscreen                                     |
| `Mod + O`                     | Toggle window floating                                         |
| `Mod + R` / `Mod + Shift + R` | Cycle preset column widths (forward / back)                    |
| `Mod + Ctrl + R` / `Shift`    | Cycle preset window heights (forward / back)                   |

</details>

<details>
<summary>App toggles (through find-or-make.sh)</summary>

The app toggle shortcuts will focus the application if already open, launch it if closed, or switch back to the previous window if the target is already focused (last one as per niri settings):

| Keybinding              | Application                                                                                                |
| :---------------------- | :--------------------------------------------------------------------------------------------------------- |
| `Mod + D`               | Vicinae launcher                                                                                           |
| `Mod + Return`          | Ghostty terminal                                                                                           |
| `Mod + Shift + Return`  | Centered floating terminal ([`floating-term.sh`](users/ami/scripts/floating-term.sh))                      |
| `Mod + ;`               | Grid-based mouse navigator and warper ([`waynav`](users/programs/misc/waynav.nix))                         |
| `Mod + F`               | Dolphin file manager                                                                                       |
| `Mod + Shift + F`       | Yazi file manager                                                                                          |
| `Mod + V`               | Zed editor (`zeditor`)                                                                                     |
| `Mod + E`               | Helix editor (`hx`)                                                                                        |
| `Mod + Shift + Z`       | Zen Browser (`zen-beta`)                                                                                   |
| `Mod + Shift + A`       | Anytype                                                                                                    |
| `Mod + Shift + N`       | Anki                                                                                                       |
| `Mod + Shift + C`       | Ferdium                                                                                                    |
| `Mod + Shift + D`       | TigerVNC viewer                                                                                            |
| `Mod + Shift + Y`       | Affinity suite                                                                                             |
| `Mod + Shift + W`       | Toggle Wayscriber screen annotation overlay ([`wayscriber`](users/programs/misc/wayscriber.nix))           |
| `Mod + Ctrl + W`        | Enter/leave Wayscriber light passthrough mode (click-through annotations)                                  |
| `Mod + Alt + W`         | Toggle Wayscriber light-mode drawing (sticky; hold primary pen barrel button instead for push-to-draw)     |
| `Print`                 | Open LumineCapture screenshot editor ([`lumine-capture`](users/programs/misc/lumine-capture.nix))          |
| `Shift + Print`         | Full-screen screenshot, save + copy to clipboard ([LumineCapture](users/programs/misc/lumine-capture.nix)) |
| `Ctrl + Print`          | Region OCR via LumineCapture, save + copy ([`lumine-capture`](users/programs/misc/lumine-capture.nix))     |
| `Alt + Print`           | Monitor under pointer, save + copy to clipboard ([LumineCapture](users/programs/misc/lumine-capture.nix))  |
| `Mod + Ctrl + D`        | Toggle Do Not Disturb notifications ([`toggle-dnd`](users/common/scripts/toggle-dnd.sh))                   |
| `Mod + Ctrl + L`        | Toggle sleep inhibit                                                                                       |
| `Ctrl + Shift + Escape` | Mission Center (`system-monitor`)                                                                          |
| `Shift + Escape`        | Btop                                                                                                       |
| `Mod + N`               | Todo and reminder manager ([`todo.sh`](users/ami/scripts/todo.sh))                                         |
| `Mod + Q`               | Close focused window                                                                                       |
| `Mod + Shift + Q`       | Force kill current window (`killcurrent`)                                                                  |
| `Mod + Ctrl + Q`        | Interactive click-to-kill window (`killclick`)                                                             |
| `Mod + Alt + K`         | Toggle on-screen keystroke overlay ([`wayshowkey`](users/programs/misc/wayshowkey.nix))                    |

</details>

<details>
<summary>Layout preset scripts</summary>

| Keybinding       | Script                                     | Description                                                                                                                      |
| :--------------- | :----------------------------------------- | :------------------------------------------------------------------------------------------------------------------------------- |
| `Mod + Ctrl + 1` | [`1-niri.sh`](users/ami/scripts/1-niri.sh) | **Default layout**: Zen, Anki, Anytype, Ferdium, and TigerVNC arranged across both monitors.                                     |
| `Mod + Ctrl + 2` | [`2-niri.sh`](users/ami/scripts/2-niri.sh) | **NEA mode**: Evince PDF, Zed editor, SyncTeX daemon, and Zen Browser.                                                           |
| `Mod + Ctrl + 3` | [`3-niri.sh`](users/ami/scripts/3-niri.sh) | **F1iS mode**: Affinity suite, Zen, Anytype, and Ferdium.                                                                        |
| `Mod + Ctrl + 4` | [`4-niri.sh`](users/ami/scripts/4-niri.sh) | **Anki focus mode**: Stashes distraction apps into the scratchpad; places Anki on monitor 1, Zen and Anki Pomodoro on monitor 2. |

</details>

<details>
<summary>Pomodoro timer</summary>

Configured in [`pomodoro-wayle.sh`](users/common/scripts/pomodoro-wayle.sh) and the Wayle module in [`wayle-pomodoro-ci.nix`](users/programs/desktop-shell/wayle-pomodoro-ci.nix). The bar's 🍅 module also supports left-click (start / pause / resume), right-click (skip), and middle-click (reset). Focus rounds mute notifications; breaks and reset unmute them.

| Keybinding               | Action                                                      |
| :----------------------- | :---------------------------------------------------------- |
| `Mod + Ctrl + T`         | Start focus from idle, or pause / resume the timer          |
| `Mod + Ctrl + Shift + P` | Pause the current focus or break timer                      |
| `Mod + Ctrl + Shift + U` | Unpause the current focus or break timer                    |
| `Mod + Ctrl + B`         | Go on a 5-minute break now                                  |
| `Mod + Ctrl + Alt + S`   | Skip the current phase (focus to break, or end break early) |
| `Mod + Ctrl + Alt + R`   | Reset the session to idle and clear the round count         |

</details>

### Touchscreen gestures (fydetabduo)

I use `lisgd` plus a small bottom-edge hold daemon ([`touch-gestures.py`](users/fynix/scripts/touch-gestures.py)), which is kept running by [`touch-gestures-supervisor.sh`](users/fynix/scripts/touch-gestures-supervisor.sh). They follow auto-rotation and automatically switch between the original touchscreen and the stylus-arbitration clone.

| Gesture                                | Action                            |
| :------------------------------------- | :-------------------------------- |
| Swipe up from the bottom edge          | Toggle the overview               |
| Swipe up from the bottom edge and hold | Open the Vicinae launcher         |
| 3-finger swipe up / down               | Focus the workspace below / above |
| 3-finger swipe left / right            | Focus the column right / left     |
| 4-finger swipe up / down               | Open / close the overview         |

The physical keyboard's touchpad keeps niri's built-in gestures: 3-finger vertical switches workspaces, 3-finger horizontal scrolls the view, and 4-finger vertical opens the overview.

### Nirius usage

Configured using [`nirius`](https://sr.ht/~tsdh/nirius/):

| Keybinding        | Action                | Description                                                         |
| :---------------- | :-------------------- | :------------------------------------------------------------------ |
| `Mod + P`         | Toggle scratchpad     | Parks or unparks the focused window into the background scratchpad. |
| `Mod + Shift + P` | Cycle scratchpad      | Cycles through parked scratchpad windows one by one.                |
| `Mod + Ctrl + P`  | Toggle all scratchpad | Shows or hides all scratchpad windows at once.                      |
| `Mod + Alt + P`   | List scratchpad       | Sends a desktop notification listing all parked scratchpad windows. |
| `Mod + T`         | Toggle mark           | Tags/untags the focused window with a mark.                         |
| `Mod + Shift + T` | Focus marked          | Jumps straight to your marked window from anywhere.                 |
| `Mod + Alt + T`   | List marked           | Sends a desktop notification listing all marked windows.            |
| `Mod + Ctrl + F`  | Toggle follow mode    | Makes the focused window follow along when changing workspaces.     |

### Shell and clipboard scripts

Configured in [`users/programs/terminal-shell/zsh/initContent.sh`](users/programs/terminal-shell/zsh/initContent.sh):

- `copyl <file>`: Converts any local path into a `file:///` URI and copies it to the Wayland clipboard using `wl-clipboard`.
- `blammo` and `$blammo_in`: When selecting files in Yazi (`Mod + Shift + F`) and suspending (`Ctrl + Z`) or quitting (`q`), Yazi saves the selected paths into `/tmp/blammo`. The Zsh prompt automatically loads this into `$blammo_in` so you can do things like `copyl $blammo_in`, `ls -la $blammo_in`, or run batch operations on the file selection.
- `safe_reboot`: System shutdown or restart is auto blocked with a notification if a screen recording is active, a NixOS rebuild is running, or urgent windows need attention.

<details>
<summary>Nix and rebuild aliases (nh)</summary>

I use `nh` nearly all the time instead of raw `nixos-rebuild` commands:

`nsw`, `nup`, `nask`, `znsw` and `znup` call the `nh_switch` Zsh helper. It runs `nh os switch` against the active theme so the running specialisation is kept, then resets Limine's default to the light base system with a boot-only install (`--no-specialisation`) if a dark specialisation is active. `nboot` always installs only the light base system for the next boot, without activating it.

| Alias   | Command(s)                                      | Usage                                                  |
| :------ | :---------------------------------------------- | :----------------------------------------------------- |
| `nsw`   | `nh_switch` (`nh os switch` + light boot reset) | Normal switch for daily config changes                 |
| `nup`   | `nh_switch --update`                            | Updates all flake inputs and switches at once          |
| `ntest` | `nh os test`                                    | Temporary switch (back to previous on reboot)          |
| `nboot` | `nh os boot --no-specialisation`                | Build and set the light base as default for next boot  |
| `ndry`  | `nh os switch --dry`                            | Dry run with inbuilt nvd package diff                  |
| `nask`  | `nh_switch --ask`                               | Shows visual package diff and prompts before switching |
| `nvm`   | `nh os build-vm`                                | QEMU sandbox build to test bigger changes              |
| `nfc`   | `nix flake check --no-build`                    | Tests the flake syntax without building                |
| `ncl`   | `nh clean all --keep 5`                         | Garbage collects old generations while keeping 5 safe  |
| `znsw`  | `z nixos && git pull && nh_switch`              | Syncs repo changes and switches                        |
| `znup`  | `z nixos && git pull && nh_switch --update`     | Syncs repo changes, updates flake inputs, and switches |
| `gfu`   | `git commit -m 'feat(flake.lock): update' ...`  | Commit and push for updated lockfiles                  |

</details>

## User configuration and scripts

### How scripts work across users

The configuration handles user scripts in three tiers:

1. **Shared scripts** ([`users/common/scripts/`](users/common/scripts/)): Common scripts used by all users, merged into `~/.local/bin/` using `pkgs.symlinkJoin` in [`users/default.nix`](users/default.nix). Includes `niri-streamer.sh`, `todo.sh`, `schedule.sh`, `task-receiver.sh`, and other workflow tools.
2. **Per-user scripts** ([`users/<user>/scripts/`](users/ami/scripts/)): User-specific scripts, also merged via `pkgs.symlinkJoin`. Ami has `1-4-niri.sh` layout scripts, `anki-pomodoro.sh`, `niri_helpers.sh`, and `startup.sh`. Fynix has only `startup.sh`.
3. **Inlined Nix scripts** ([`userVars.shellScripts`](users/ami/variables.nix)): Declared in each user's `variables.nix` and added to the user profile with `pkgs.writeShellScriptBin` (such as `killclick`, `killcurrent`, `qrscan`, `qrcreate`, and monitor focus helpers).

### ami's custom scripts and tools

The majority of these are bound to Niri keybinds, or are user systemd services:

<details>
<summary>CLI task scripts</summary>

- [`schedule.sh`](users/ami/scripts/schedule.sh): A CLI task scheduler (inspired by [axlefublr](https://github.com/Axlefublr)). You can queue commands from anywhere (`schedule <command>`), edit queued jobs in `$EDITOR`, check status (`schedule ls`), or look at stdout logs (`schedule logs <id>`).
- [`task-receiver.sh`](users/ami/scripts/task-receiver.sh): A background daemon that listens for pending tasks and runs them inside `systemd-run --user --scope` units. It listens to the Niri event stream to track spawned windows (like Ghostty), and if a task exits with an error, it opens a [`fuzzel`](https://codeberg.org/dnkl/fuzzel) dialog to retry, drop, or edit the command via [`vipe`](https://joeyh.name/code/moreutils/).

</details>

<details>
<summary>Niri related scripts</summary>

- [`niri-streamer.sh`](users/ami/scripts/niri-streamer.sh): A background listener for `niri msg --json event-stream`. It dispatches state changes to hooks under [`users/ami/scripts/hooks/`](users/ami/scripts/hooks/).
- [`hooks/urgency.sh`](users/ami/scripts/hooks/urgency.sh): A listener for urgent windows or workspaces that sends notifications through `notify-send`, clearing them once focused.
- [`1-niri.sh`](users/ami/scripts/1-niri.sh), [`2-niri.sh`](users/ami/scripts/2-niri.sh), [`3-niri.sh`](users/ami/scripts/3-niri.sh), [`4-niri.sh`](users/ami/scripts/4-niri.sh): One-key preset window layout scripts. Definitely overengineered :p. They make sure target apps are running, stash unused distraction windows into the [`nirius`](https://sr.ht/~tsdh/nirius/) scratchpad, and move columns across both monitors with proper widths.
- [`floating-term.sh`](users/ami/scripts/floating-term.sh): Spawns a centered floating terminal (Ghostty by default) with preset dimensions.
- [`smart-overview.sh`](users/ami/scripts/smart-overview.sh): An overview toggle script that automatically focuses vertically centered workspaces that are in use per monitor.
- [`window-switcher.sh`](users/ami/scripts/window-switcher.sh): A quick interactive window search and jump menu using [`fuzzel`](https://codeberg.org/dnkl/fuzzel).
- [`cast-picker.sh`](users/ami/scripts/cast-picker.sh): A selector to choose specific windows or entire monitors for the niri Dynamic Cast Target.
- [`colour-picker.sh`](users/ami/scripts/colour-picker.sh) / [`focused-window-info.sh`](users/ami/scripts/focused-window-info.sh) / [`focused-output-info.sh`](users/ami/scripts/focused-output-info.sh): Quick helpers that grab hex codes or window/output properties and send desktop notifications.

</details>

<details>
<summary>General scripts</summary>

- [`emoji-picker.sh`](users/ami/emoji-picker.sh): A simple Fuzzel UI for quickly inserting a selected emoji into any application, using clipboard manipulation.
- [`todo.sh`](users/ami/scripts/todo.sh): A TODO and reminder manager using [`fuzzel`](https://codeberg.org/dnkl/fuzzel). It supports relative and absolute timestamps, on-boot reminders, and overdue tracking. It uses a systemd timer (`--check`) for periodic desktop notifications.
- [`anki-pomodoro.sh`](users/ami/scripts/anki-pomodoro.sh): A 25/5 Pomodoro timer using [`termdown`](https://github.com/trehn/termdown). It automatically toggles DND mode using [`wayle`](https://github.com/wayle-shell/wayle) during focus rounds and un-mutes during breaks.
- [`record.sh`](users/ami/scripts/record.sh): A custom [`gpu-screen-recorder`](https://git.dec05eba.com/gpu-screen-recorder/about/) wrapper with region ([slurp](https://github.com/emersion/slurp)), portal, or monitor capture, and audio options. It includes a post-recording menu to compress with FFmpeg (H.265), copy to clipboard, delete, and / or open the folder.
- [`smart-rebuild.sh`](users/ami/scripts/smart-rebuild.sh): Spawns a floating terminal, pulls git updates, updates submodules, switches the NixOS flake with some custom limits, logs execution time, and can reboot or powers off after.
- [`theme-switcher.sh`](users/ami/scripts/theme-switcher.sh): For when I want to manually switch between light and dark system specialisations using `sudo switch-to-configuration test` so it doesn't clutter the bootloader generations.
- [`autoclicker.sh`](users/ami/scripts/autoclicker.sh): A script that uses [`ydotool`](https://github.com/ReimuNotMoe/ydotool) with preset speed modes (50ms, anti-AFK, 100-click bursts, or custom intervals).
- [`view-clipboard-image.sh`](users/ami/scripts/view-clipboard-image.sh): Quickly opens the copied image or file URI in [`swayimg`](https://github.com/artemsen/swayimg).
- [`rdp.sh`](users/ami/scripts/rdp.sh): Another [`fuzzel`](https://codeberg.org/dnkl/fuzzel) launcher for [TigerVNC](https://tigervnc.org/) VNC connections to remote machines using credentials from [Agenix](https://github.com/ryantm/agenix).

</details>

## (Some) available program options

More are available (that I've added myself to the code but not the below concise list), but these are the main ones. And it is, of course, trivial to add your own.

> [!IMPORTANT]
> Values are the file name without `.nix`.

<details>
<summary>Desktop session</summary>

| Key in `userVars.programs` | Available values | Upstream                                          |
| -------------------------- | ---------------- | ------------------------------------------------- |
| `compositor`               | `niri`           | [niri](https://github.com/YaLTeR/niri)            |
| `desktop-shell`            | `wayle`          | [Wayle](https://github.com/wayle-shell/wayle)     |
| `display-server`           | `wayland`        | [Wayland](https://wayland.freedesktop.org/)       |
| `idler`                    | `swayidle`       | [swayidle](https://github.com/swaywm/swayidle)    |
| `keyboard`                 | `kanata`         | [Kanata](https://github.com/jtroo/kanata)         |
| `killer`                   | `earlyoom`       | [earlyoom](https://github.com/rfjakob/earlyoom)   |
| `launcher`                 | `vicinae`        | [Vicinae](https://vicinae.com/)                   |
| `login-manager`            | `greetd`         | [greetd](https://github.com/kennylevinsen/greetd) |
| `nightlight`               | `sunsetr`        | [sunsetr](https://github.com/tw4144/sunsetr)      |

</details>

<details>
<summary>Apps and tools</summary>

| Key in `userVars.programs` | Available values      | Upstream                                                                            |
| -------------------------- | --------------------- | ----------------------------------------------------------------------------------- |
| `browsers` (list)          | `zen-beta`            | [Zen Browser](https://zen-browser.app/), [BrowserOS](https://browseros.com/)        |
| `editor`                   | `hx`                  | [Helix](https://helix-editor.com/)                                                  |
| `ergonomics`               | `safeeyes`            | [Safe Eyes](https://slgobinath.github.io/SafeEyes/)                                 |
| `explorer-gui`             | `dolphin`, `nemo`     | [Dolphin](https://apps.kde.org/dolphin/), [Nemo](https://github.com/linuxmint/nemo) |
| `explorer-tui`             | `yazi`                | [Yazi](https://yazi-rs.github.io/)                                                  |
| `network-mounts`           | `nfs`                 | NFS remote mount automation                                                         |
| `pager`                    | `ov`                  | [ov](https://noborus.github.io/ov/)                                                 |
| `partition-manager`        | `kde`                 | [KDE Partition Manager](https://apps.kde.org/partitionmanager/)                     |
| `remote-desktop`           | `vnc`, `remmina`      | [TigerVNC](https://tigervnc.org/), [Remmina](https://remmina.org/)                  |
| `screen-recorder`          | `gpu-screen-recorder` | [GPU Screen Recorder](https://git.dec05eba.com/gpu-screen-recorder/about/)          |
| `system-monitor`           | `missioncenter`       | [Mission Center](https://missioncenter.io/)                                         |
| `vpn`                      | `tailscale`           | [Tailscale](https://tailscale.com/)                                                 |

</details>

<details>
<summary>Shell and prompt</summary>

| Key in `userVars.programs` | Available values | Upstream                         |
| -------------------------- | ---------------- | -------------------------------- |
| `terminal`                 | `ghostty`        | [Ghostty](https://ghostty.org/)  |
| `terminal-shell`           | `zsh`            | [Zsh](https://www.zsh.org/)      |
| `prompt`                   | `starship`       | [Starship](https://starship.rs/) |
| `visual`                   | `zeditor`        | [Zed](https://zeditor.dev/)      |

</details>

<details>
<summary>Extra modules (under <code>programs.other</code>)</summary>

These modules are under `users/programs/misc/` and can be enabled by adding their name to the `programs.other` list in `variables.nix`:

- `affinity` - Serif Affinity suite.
- `anki` - Spaced repetition flashcard software with custom add-ons & FSRS.
- `atuin` - Shell history sync and daemon search.
- `aw` - ActivityWatch automated time tracking & watchers.
- `kde-connect` - Device synchronization & clipboard integration.
- `nix-direnv` - Fast per-directory Nix devenvs.
- `nix-index-database` - Fast binary search & comma (`nix-index`) integration.
- `nix-your-shell` - Consistent subshell environments.
- `opentabletdriver` - Open source graphics tablet driver & daemon.
- `rnote` - Sketch & handwritten notes (fynix only).
- `steam` - Steam with Proton-GE & GameMode support.
- `styles` - System-wide base16 theming, GTK/Qt synchronization, & daemon for the auto theme switching!
- `typst` - Fast markup-based typesetting system.
- `waynav` - Wayland-native grid bisector and pointer navigation tool.
- `wayscriber` - ZoomIt-style live screen annotation daemon (toggled with `Mod + Shift + W`).
- `wl-clip-persist` - Persistent clipboard - prevents copied text loss on app close.
- `wayshowkey` - On-screen keystroke, modifier, and mouse click visualizer for Wayland.
- `ydotool` - Wayland-compatible CLI for automated inputs.

</details>

The `dolphin` module also bundles the [Linux File Converter Addon](https://codeberg.org/Lich-Corals/linux-file-converter-addon), adding a "Convert to..." action to Dolphin's right-click menu. Its Python dependencies are packaged (no pip/venv), automatic self-updates are disabled, and the modern UI is built from source so it works on both x86_64 and aarch64.

## Screenshots

TODO: Add screenshots or desktop previews here later :).

## Inspirations and credits

Just wanted to dedicate a section to thank the other amazing FOSS configs, and people, whose work inspired or directly helped parts of this setup 🩷:

- [axlefublr](https://github.com/Axlefublr): For inspiring the task scheduler setup, along with a bunch of shell concepts and ideas for my workflow.
- [MangoCubes](https://github.com/MangoCubes/nix): For inspiring the inlined Nix shell scripts and several neat Niri binding helpers (like `killclick`, `killcurrent`, and `qrscan`).
- [YaLTeR](https://github.com/YaLTeR/niri): For creating Niri, the best compositor I've ever used.
- [BANanaD3V](https://codeberg.org/BANanaD3V/niri-nix) & [sodiboo](https://github.com/sodiboo/niri-flake): For the fantastic Niri flakes.
- [tsdh](https://sr.ht/~tsdh/nirius): For `nirius`, which provides a wide bunch of extremely useful utilities for Niri - definitely saved me a lot of manual scripting!
- [0xc000022070](https://github.com/0xc000022070/zen-browser-flake): For making an incredible `zen-browser-flake`, and happily responding to my various comments and issues.
- [rodrada](https://github.com/rodrada/seara): For making an Anki addon which makes it responsively follow system theme, and even packaging it as a Nix flake :o!
- And many more which I have most definitely forgotten to put here 😅.
