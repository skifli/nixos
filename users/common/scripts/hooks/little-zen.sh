#!/usr/bin/env bash

# Little Zen placement hook.
#
# URL-bar-only Little Zen is a 680px popup whose height changes as results load;
# centre it once on the workspace where the user invoked the global shortcut
# (when it first opens), then leave its position alone while the user types.
# Niri anchors resized floating windows to their stored top-left fraction, so
# calling centre-window on every layout change would make the popup jump up and
# down as suggestions load/shrink.
#
# Page-mode Little Zen is a separate window opened by Zen
# (zen.little-window.urlbar-opens-new-window). Place it bottom-right on that
# same workspace and restore the caller's focus/workspace when the Little Zen
# window(s) close.

declare -gA LITTLE_ZEN_URLBAR=()
declare -gA LITTLE_ZEN_PAGE=()
declare -gA LITTLE_ZEN_PAGE_TS=()

LZ_CALLER_FILE="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/niri-little-zen-caller.json"
LZ_CONTEXT_LOADED=0
LZ_CALLER_WINDOW_ID=""
LZ_CALLER_WORKSPACE_ID=""
LZ_CALLER_WORKSPACE_IDX=""
LZ_CALLER_WORKSPACE_NAME=""
LZ_CALLER_OUTPUT=""

niri_socket_path() {
    if [[ -n "${NIRI_SOCKET:-}" && -S "$NIRI_SOCKET" ]]; then
        printf '%s\n' "$NIRI_SOCKET"
        return 0
    fi

    local candidate
    for candidate in "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"/niri.*.sock; do
        if [[ -S "$candidate" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}

# Niri's CLI cannot express a workspace Id reference; send the raw IPC request.
little_zen_raw_action() {
    local payload="$1"
    local sock reply
    sock=$(niri_socket_path) || return 1
    reply=$(printf '%s\n' "$payload" | timeout 2 nc -U "$sock" 2>/dev/null | head -n 1) || return 1
    [[ "$reply" == '{"Ok":'* ]]
}

little_zen_load_caller() {
    [[ "$LZ_CONTEXT_LOADED" -eq 1 ]] && return 0
    LZ_CONTEXT_LOADED=1
    [[ -f "$LZ_CALLER_FILE" ]] || return 0

    local -a fields
    mapfile -t fields < <(
        jq -r '
            [
                (.window_id // "" | tostring),
                (.workspace_id // "" | tostring),
                (.workspace_idx // "" | tostring),
                (.workspace_name // ""),
                (.output // "")
            ] | .[]
        ' "$LZ_CALLER_FILE" 2>/dev/null
    ) || return 0

    LZ_CALLER_WINDOW_ID="${fields[0]:-}"
    LZ_CALLER_WORKSPACE_ID="${fields[1]:-}"
    LZ_CALLER_WORKSPACE_IDX="${fields[2]:-}"
    LZ_CALLER_WORKSPACE_NAME="${fields[3]:-}"
    LZ_CALLER_OUTPUT="${fields[4]:-}"
}

little_zen_resolve_workspace_id() {
    local workspaces_json id=""
    workspaces_json=$(niri msg --json workspaces 2>/dev/null) || return 0

    if [[ -n "$LZ_CALLER_WORKSPACE_ID" ]]; then
        id=$(jq -r --argjson id "$LZ_CALLER_WORKSPACE_ID" '
            first(.[] | select(.id == $id)) | .id // empty
        ' <<< "$workspaces_json" 2>/dev/null) || id=""
    fi

    if [[ -z "$id" && -n "$LZ_CALLER_WORKSPACE_NAME" ]]; then
        id=$(jq -r --arg name "$LZ_CALLER_WORKSPACE_NAME" '
            first(.[] | select((.name // "") | ascii_downcase == ($name | ascii_downcase))) | .id // empty
        ' <<< "$workspaces_json" 2>/dev/null) || id=""
    fi

    if [[ -z "$id" && -n "$LZ_CALLER_OUTPUT" && -n "$LZ_CALLER_WORKSPACE_IDX" ]]; then
        id=$(jq -r --arg out "$LZ_CALLER_OUTPUT" --argjson idx "$LZ_CALLER_WORKSPACE_IDX" '
            first(.[] | select(.output == $out and .idx == $idx)) | .id // empty
        ' <<< "$workspaces_json" 2>/dev/null) || id=""
    fi

    if [[ -z "$id" && -n "$LZ_CALLER_OUTPUT" ]]; then
        id=$(jq -r --arg out "$LZ_CALLER_OUTPUT" '
            first(.[] | select(.output == $out and .is_active == true)) | .id // empty
        ' <<< "$workspaces_json" 2>/dev/null) || id=""
        if [[ -z "$id" ]]; then
            id=$(jq -r --arg out "$LZ_CALLER_OUTPUT" '
                first(.[] | select(.output == $out)) | .id // empty
            ' <<< "$workspaces_json" 2>/dev/null) || id=""
        fi
    fi

    [[ -n "$id" ]] && printf '%s\n' "$id"
}

little_zen_move_to_caller_workspace() {
    local id="$1"
    local current_ws="$2"
    local target payload

    [[ "$LZ_CONTEXT_LOADED" -eq 1 ]] || return 0
    target=$(little_zen_resolve_workspace_id) || true
    [[ -n "$target" ]] || return 0
    [[ "$current_ws" == "$target" ]] && return 0

    # Keep focus on the window while moving it: moving the focused URL-bar
    # popup with focus:false hands focus back to the main Zen window, which
    # blurs the URL bar and makes Zen close the popup.
    payload=$(jq -cn --argjson wid "$id" --argjson ws "$target" '
        {Action:{MoveWindowToWorkspace:{window_id:$wid,reference:{Id:$ws},focus:true}}}
    ' 2>/dev/null) || return 0
    little_zen_raw_action "$payload" || true
}

little_zen_center() {
    local id="$1"
    niri msg action center-window --id "$id" >/dev/null 2>&1 || true
}

little_zen_focus_window() {
    local id="$1"
    niri msg action focus-window --id "$id" >/dev/null 2>&1 || true
}

# Place a floating page-mode Little Zen window 16px from the bottom-right of
# its workspace's working area. MoveFloatingWindow's fixed coordinates are
# relative to the working area, so derive that height from a tiling window on
# the output (falling back to the output's logical height).
little_zen_place_bottom_right() {
    local id="$1"
    local windows_json workspaces_json outputs_json
    local ws_id output out_w out_h tile_w tile_h work_h x y

    windows_json=$(niri msg --json windows 2>/dev/null) || return 1
    workspaces_json=$(niri msg --json workspaces 2>/dev/null) || return 1
    outputs_json=$(niri msg --json outputs 2>/dev/null) || return 1

    local -a win_fields
    mapfile -t win_fields < <(
        jq -r --argjson id "$id" '
            first(.[] | select(.id == $id))
            | select(.workspace_id != null)
            | [
                (.workspace_id | tostring),
                ((.layout.tile_size[0] // .layout.window_size[0] // 0) | tostring),
                ((.layout.tile_size[1] // .layout.window_size[1] // 0) | tostring)
            ] | .[]
        ' <<< "$windows_json" 2>/dev/null
    ) || return 1
    ws_id="${win_fields[0]:-}"
    tile_w="${win_fields[1]:-0}"
    tile_h="${win_fields[2]:-0}"
    [[ -n "$ws_id" ]] || return 1

    output=$(jq -r --argjson id "$ws_id" '
        first(.[] | select(.id == $id)) | .output // empty
    ' <<< "$workspaces_json" 2>/dev/null) || return 1
    [[ -n "$output" ]] || return 1

    local -a out_fields
    mapfile -t out_fields < <(
        jq -r --arg out "$output" '
            .[$out].logical // empty | [(.width | tostring), (.height | tostring)] | .[]
        ' <<< "$outputs_json" 2>/dev/null
    ) || return 1
    out_w="${out_fields[0]:-}"
    out_h="${out_fields[1]:-}"
    [[ -n "$out_w" && -n "$out_h" ]] || return 1

    work_h=$(jq -nr \
        --argjson windows "$windows_json" \
        --argjson workspaces "$workspaces_json" \
        --arg out "$output" \
        --argjson fallback "$out_h" '
        [ $workspaces[] | select(.output == $out) | .id ] as $wsids
        | [
            $windows[]
            | select((.is_floating // false) == false)
            | select(.workspace_id as $wid | ($wsids | index($wid)) != null)
            | (.layout.tile_size[1] // 0)
        ]
        | max
        | if . != null and . > 0 then . else $fallback end
    ' 2>/dev/null) || work_h="$out_h"
    [[ -n "$work_h" ]] || work_h="$out_h"

    x=$(jq -nr --argjson W "$out_w" --argjson tw "$tile_w" '
        ([$W - $tw - 16, 0] | max) | floor
    ' 2>/dev/null) || x=0
    y=$(jq -nr --argjson H "$work_h" --argjson th "$tile_h" '
        ([$H - $th - 16, 0] | max) | floor
    ' 2>/dev/null) || y=0

    niri msg action move-floating-window --id "$id" -x "$x" -y "$y" >/dev/null 2>&1 || true
}

little_zen_restore_focus() {
    local wid="$LZ_CALLER_WINDOW_ID"
    local windows_json target payload

    if [[ -n "$wid" ]]; then
        windows_json=$(niri msg --json windows 2>/dev/null) || windows_json="[]"
        if jq -e --argjson id "$wid" 'any(.[]; .id == $id)' <<< "$windows_json" >/dev/null 2>&1; then
            little_zen_focus_window "$wid"
            return 0
        fi
    fi

    target=$(little_zen_resolve_workspace_id) || true
    if [[ -n "$target" ]]; then
        payload=$(jq -cn --argjson id "$target" '
            {Action:{FocusWorkspace:{reference:{Id:$id}}}}
        ' 2>/dev/null) || payload=""
        if [[ -n "$payload" ]] && little_zen_raw_action "$payload"; then
            return 0
        fi
        if [[ -n "$LZ_CALLER_WORKSPACE_NAME" ]]; then
            niri msg action focus-workspace "$LZ_CALLER_WORKSPACE_NAME" >/dev/null 2>&1 && return 0 || true
        fi
    fi

    if [[ -n "$LZ_CALLER_OUTPUT" ]]; then
        niri msg action focus-monitor "$LZ_CALLER_OUTPUT" >/dev/null 2>&1 || true
    fi
}

little_zen_finish_session() {
    if [[ "$LZ_CONTEXT_LOADED" -eq 1 ]]; then
        little_zen_restore_focus || true
    fi
    rm -f "$LZ_CALLER_FILE" 2>/dev/null || true
    LZ_CONTEXT_LOADED=0
    LZ_CALLER_WINDOW_ID=""
    LZ_CALLER_WORKSPACE_ID=""
    LZ_CALLER_WORKSPACE_IDX=""
    LZ_CALLER_WORKSPACE_NAME=""
    LZ_CALLER_OUTPUT=""
}

# Returns "urlbar" or "page" for a Little Zen window, or non-zero otherwise.
little_zen_classify() {
    local id="$1"
    local app="${2,,}"
    local title_lc="${3,,}"
    local width="$4"

    [[ "$app" == "zen-beta" ]] || return 1
    [[ "$title_lc" =~ little[[:space:]]zen$ ]] || return 1

    if [[ "$title_lc" == "little zen" ]] && (( width <= 760 )); then
        # A second small "Little Zen" window while the URL-bar popup is already
        # tracked is the page-mode window (possibly remembering a small size).
        if (( ${#LITTLE_ZEN_URLBAR[@]} > 0 )) && [[ -z "${LITTLE_ZEN_URLBAR[$id]+x}" ]]; then
            printf 'page\n'
        else
            printf 'urlbar\n'
        fi
    else
        printf 'page\n'
    fi
}

little_zen_open_urlbar() {
    local id="$1"
    local current_ws="$2"
    little_zen_load_caller
    little_zen_move_to_caller_workspace "$id" "$current_ws"
    little_zen_center "$id"
    little_zen_focus_window "$id"
}

little_zen_open_page() {
    local id="$1"
    local current_ws="$2"
    little_zen_load_caller
    little_zen_move_to_caller_workspace "$id" "$current_ws"
    little_zen_place_bottom_right "$id"
    little_zen_focus_window "$id"
}

little_zen_handle_opened_or_changed() {
    local raw_json="$1"
    local id app title width workspace_id kind now

    # Almost all window events belong to other apps; avoid forking jq for them.
    [[ "${raw_json,,}" == *'"app_id":"zen-beta"'* ]] || return 0

    local -a fields
    mapfile -t fields < <(
        jq -r '
            .WindowOpenedOrChanged.window
            | [
                (.id // "" | tostring),
                (.app_id // ""),
                (.title // ""),
                (.layout.window_size[0] // 0 | tostring),
                (.workspace_id // "" | tostring)
            ] | .[]
        ' <<< "$raw_json" 2>/dev/null
    ) || return 0

    id="${fields[0]:-}"
    app="${fields[1]:-}"
    title="${fields[2]:-}"
    width="${fields[3]:-0}"
    workspace_id="${fields[4]:-}"
    [[ -n "$id" ]] || return 0

    kind=$(little_zen_classify "$id" "$app" "$title" "$width") || {
        # If a tracked URL-bar window changes into something else, drop it.
        # Keep page-mode windows tracked through transient title updates.
        unset 'LITTLE_ZEN_URLBAR[$id]' 2>/dev/null || true
        return 0
    }

    if [[ "$kind" == "urlbar" ]]; then
        if [[ -z "${LITTLE_ZEN_URLBAR[$id]+x}" ]]; then
            unset 'LITTLE_ZEN_PAGE[$id]' 'LITTLE_ZEN_PAGE_TS[$id]' 2>/dev/null || true
            LITTLE_ZEN_URLBAR["$id"]=1
            little_zen_open_urlbar "$id" "$workspace_id"
        else
            # Existing URL-bar-only window changed (e.g. title/width update).
            # Keep its current position; it is only centred once when opening.
            unset 'LITTLE_ZEN_PAGE[$id]' 'LITTLE_ZEN_PAGE_TS[$id]' 2>/dev/null || true
        fi
    else
        if [[ -z "${LITTLE_ZEN_PAGE[$id]+x}" ]]; then
            unset 'LITTLE_ZEN_URLBAR[$id]' 2>/dev/null || true
            LITTLE_ZEN_PAGE["$id"]=1
            printf -v now '%(%s)T' -1
            LITTLE_ZEN_PAGE_TS["$id"]="$now"
            little_zen_open_page "$id" "$workspace_id"
        fi
    fi
}

little_zen_handle_layouts_changed() {
    local raw_json="$1"
    local changed_id now ts

    # Skip jq entirely while no Little Zen window is tracked.
    if (( ${#LITTLE_ZEN_URLBAR[@]} == 0 && ${#LITTLE_ZEN_PAGE[@]} == 0 )); then
        return 0
    fi

    while IFS= read -r changed_id; do
        [[ -n "$changed_id" ]] || continue
        if [[ -n "${LITTLE_ZEN_URLBAR[$changed_id]+x}" ]]; then
            # Resizing as the user types must not re-centre the popup.
            continue
        elif [[ -n "${LITTLE_ZEN_PAGE[$changed_id]+x}" ]]; then
            # Niri sends the final size shortly after mapping; correct the
            # bottom-right placement during that initial settling window only.
            printf -v now '%(%s)T' -1
            ts="${LITTLE_ZEN_PAGE_TS[$changed_id]:-0}"
            if (( now - ts <= 2 )); then
                little_zen_place_bottom_right "$changed_id"
            fi
        fi
    done < <(
        jq -r '.WindowLayoutsChanged.changes[]? | .[0]' <<< "$raw_json" 2>/dev/null
    )
}

little_zen_handle_closed() {
    local raw_json="$1"
    local closed_id="$2"
    local tracked=0

    if [[ -z "$closed_id" ]]; then
        closed_id=$(jq -r '.WindowClosed.id // empty' <<< "$raw_json" 2>/dev/null) || return 0
    fi
    [[ -n "$closed_id" ]] || return 0

    if [[ -n "${LITTLE_ZEN_URLBAR[$closed_id]+x}" ]]; then
        unset 'LITTLE_ZEN_URLBAR[$closed_id]'
        tracked=1
    elif [[ -n "${LITTLE_ZEN_PAGE[$closed_id]+x}" ]]; then
        unset 'LITTLE_ZEN_PAGE[$closed_id]'
        unset 'LITTLE_ZEN_PAGE_TS[$closed_id]'
        tracked=1
    fi

    if [[ "$tracked" -eq 1 ]] && (( ${#LITTLE_ZEN_URLBAR[@]} == 0 && ${#LITTLE_ZEN_PAGE[@]} == 0 )); then
        little_zen_finish_session
    fi
}

little_zen_hook() {
    local event="$1"
    local id="$2"
    local urgent="$3"
    local raw_json="$4"

    case "$event" in
        WindowOpenedOrChanged)
            little_zen_handle_opened_or_changed "$raw_json"
            ;;
        WindowLayoutsChanged)
            little_zen_handle_layouts_changed "$raw_json"
            ;;
        WindowClosed)
            little_zen_handle_closed "$raw_json" "$id"
            ;;
    esac
}

NIRI_HOOKS+=("little_zen_hook")
