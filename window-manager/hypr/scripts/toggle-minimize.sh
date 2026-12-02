#!/bin/bash
#
# SUPER + SHIFT + A -- stash the focused window away, and bring it back, on one
# key.
#
# Semantics, a stack per workspace:
#   * stash one window per press until the workspace is empty
#   * then restore one per press, most recent first, until the stack is empty
# PHASE remembers which workspaces are on the way back, so a restored window is
# not stashed again by the very next press.
#
# The scoping is the load-bearing part. Every stashed window is recorded
# together with the workspace it was hidden *from*, and a press only ever looks
# at the entries belonging to the workspace you are standing on. So the key can
# never reach into what you stashed on workspace 3 while you are on workspace 1
# -- and, just as importantly, can never yank your focus over to workspace 3 to
# hand it back, which is what the old global oldest-first stack did.
#
# Windows all live on the one `special:minimized` workspace regardless; that is
# just where Hyprland parks them, and it is never shown. The per-workspace
# behaviour comes from the state file, not from the compositor.

# ---------------------------------------------------------------------------
# SUBCOMMANDS
#
#   (none) | toggle    the stack described above, what SUPER + SHIFT + A runs.
#   stash [address]    always hide. Never restores, whatever is on the stack.
#                      The next toggle press then restores, as the minimize
#                      button's notification promises.
#   restore            always restore. Never hides.
#
# `stash` exists for the yellow dot in the window-control cluster
# (~/.config/quickshell/modules/windowcontrols/WindowControls.qml). A minimize
# BUTTON must minimize: routing it through the toggle meant that clicking it on
# a workspace that already had something stashed un-minimized that other window
# instead, which is indistinguishable from the button being broken.
#
# The optional address makes `stash` explicit about its target rather than
# trusting focus. The cluster only ever appears on the focused window, so the
# two agree -- but "agree in every case I thought of" is not the same as "cannot
# disagree", and the cost of being exact here is one selector.
# ---------------------------------------------------------------------------

set -u

mode="${1:-toggle}"
target_address="${2:-}"

case "$mode" in
toggle | stash | restore) ;;
*)
    printf 'Usage: %s [toggle|stash [address]|restore]\n' "$0" >&2
    exit 2
    ;;
esac

STATE="$HOME/.cache/hyprland-minimized-windows"
mkdir -p "$(dirname "$STATE")"
PHASE="$HOME/.cache/hyprland-minimized-phase"
touch "$STATE" "$PHASE"

# One press at a time: mashing the key must not run two copies over the state.
exec 9>"$STATE.lock"
flock -w 5 9 || exit 0

restoring() { grep -qxF -- "$current_ws" "$PHASE"; }
set_restoring() { restoring || printf '%s\n' "$current_ws" >>"$PHASE"; }
clear_restoring() {
    local kept
    kept=$(grep -vxF -- "$current_ws" "$PHASE")
    printf '%s' "${kept:+$kept
}" >"$PHASE"
}

# The *real* workspace of the focused monitor. Deliberately not the focused
# window's workspace: while a scratchpad is showing, that would be
# "special:scratch", and the stash has no business being keyed to a scratchpad.
current_ws=$(hyprctl monitors -j | jq -r 'first(.[] | select(.focused)) | .activeWorkspace.name')
if [ -z "$current_ws" ] || [ "$current_ws" = "null" ]; then
    exit 0
fi

# Drop entries whose window was closed -- or pulled back out some other way --
# while it was stashed, so a dead address can never shadow a live one further
# down the stack.
clients=$(hyprctl clients -j)
live=$(jq -r '.[] | select(.workspace.name == "special:minimized") | .address' <<<"$clients")
pruned=$(mktemp)
while IFS='|' read -r address ws_name; do
    [ -z "$address" ] && continue
    if printf '%s\n' "$live" | grep -qxF "$address"; then
        printf '%s|%s\n' "$address" "$ws_name" >>"$pruned"
    fi
done <"$STATE"
mv "$pruned" "$STATE"

# The most recently stashed window belonging to this workspace, by line number.
# awk rather than grep so the workspace name is compared as a whole field --
# a named workspace is free to contain regex metacharacters.
line=$(awk -F'|' -v ws="$current_ws" '$2 == ws { n = NR } END { if (n) print n }' "$STATE")

# What a toggle press would stash: the focused window if it is on this
# workspace, else the most recently focused one that is. Pinned windows are on
# every workspace, so they never count.
candidate=$(jq -r --arg ws "$current_ws" '
    [.[] | select(.workspace.name == $ws and .mapped and (.hidden | not) and (.pinned | not))]
    | sort_by(.focusHistoryID) | first | .address // empty' <<<"$clients")

# Which half of the stack a toggle press is.
action="$mode"
if [ "$mode" = "toggle" ]; then
    if [ -z "$line" ]; then
        clear_restoring
        action=stash
    elif [ -z "$candidate" ] || restoring; then
        set_restoring
        action=restore
    else
        action=stash
    fi
fi

# ---------------------------------------------------------------------------
# Restore the top of this workspace's stack
# ---------------------------------------------------------------------------
if [ -n "$line" ] && [ "$action" = "restore" ]; then
    address=$(sed -n "${line}p" "$STATE" | cut -d'|' -f1)

    # Workspace selector: numbers stay bare, named ones need the name: prefix.
    if [[ "$current_ws" =~ ^[0-9]+$ ]]; then
        target="$current_ws"
    else
        target="\"name:$current_ws\""
    fi

    # Focus the hidden window, pull it back, and re-focus it there -- as ONE
    # strictly ordered Lua chunk, so separate IPC connections cannot interleave.
    hyprctl eval "
local w = hl.get_window(\"address:$address\")
if w == nil then return end
hl.dispatch(hl.dsp.focus({ window = w }))
hl.dispatch(hl.dsp.window.move({ workspace = $target }))
hl.dispatch(hl.dsp.focus({ window = w }))
for _, monitor in ipairs(hl.get_monitors()) do
    local shown = monitor.active_special_workspace
    if shown ~= nil and shown.name == \"special:minimized\" then
        monitor:set_special_workspace(nil)
    end
end
" >/dev/null

    sed -i "${line}d" "$STATE"
    # Stack empty: the next press starts stashing again.
    awk -F'|' -v ws="$current_ws" '$2 == ws { f = 1 } END { exit !f }' "$STATE" || clear_restoring
    exit 0
fi

# ---------------------------------------------------------------------------
# Stash a window
# ---------------------------------------------------------------------------

# `restore` asked for a restore and there was nothing to restore. Falling
# through to the stash branch here would hide the focused window instead, which
# is the opposite of what was asked.
if [ "$mode" = "restore" ]; then
    exit 0
fi

if [ -n "$target_address" ]; then
    window=$(hyprctl clients -j | jq -c --arg a "$target_address" 'first(.[] | select(.address == $a)) // empty')
    # The address was handed to us by another process; by the time we look, the
    # window may already be gone. Silently doing nothing is right -- there is no
    # user action left to serve.
    [ -z "$window" ] && exit 0
else
    window=$(hyprctl activewindow -j)
    # Stashing can leave focus nowhere, on another monitor's window, or on the
    # window just hidden (special:minimized). Keep working through THIS
    # workspace instead -- but a focused scratchpad is left to the special:*
    # check below, which ignores the press.
    if [ "$mode" = "toggle" ]; then
        case "$(jq -r '.workspace.name // ""' <<<"$window")" in
        special:minimized) use_candidate=1 ;;
        special:*) use_candidate=0 ;;
        *) use_candidate=1 ;;
        esac
        if [ "$use_candidate" = 1 ]; then
            [ -z "$candidate" ] && exit 0
            window=$(jq -c --arg a "$candidate" 'first(.[] | select(.address == $a))' <<<"$clients")
        fi
    fi
fi

address=$(echo "$window" | jq -r '.address')
ws_name=$(echo "$window" | jq -r '.workspace.name')

# Nothing focused.
if [ "$address" = "0x0" ] || [ "$address" = "null" ] || [ -z "$address" ]; then
    exit 0
fi

# Never stash a scratchpad window, or one already stashed. Those have their own
# toggle keys, and hiding them here would strand them outside it.
case "$ws_name" in
special:*) exit 0 ;;
esac

echo "$address|$ws_name" >>"$STATE"
if [ "$mode" = "stash" ]; then
    set_restoring
fi

# Unfullscreen (if needed) and hide the focused window in ONE atomic, strictly
# ordered Lua chunk, so IPC can never reorder the steps. Remaining tiled
# windows reflow automatically.
#
# The trailing loop is what actually makes this a *stash* rather than a move.
# Dropping a window onto a special workspace makes that workspace VISIBLE, and
# `silent` does not prevent it -- silent only stops focus from following. A
# shown special workspace then overlays every workspace you switch to, so the
# window you just stashed would hover over workspaces 2, 3, 4... until something
# toggled it off. Clearing it per-monitor puts it back out of sight; the window
# stays parked there, it is just no longer on screen.
#
# monitor:set_special_workspace(nil) rather than the toggle_special dispatcher
# because the dispatcher only ever acts on the FOCUSED monitor, and on a
# two-monitor setup the stash can surface on the other one.
# nil, not "": as of Hyprland 0.57 the empty string names the unnamed special
# workspace and SHOWS it, an empty overlay that swallowed the next press.
# The window is selected by address rather than by hl.get_active_window(), so an
# explicit `stash <address>` cannot hide whatever happens to be focused at the
# moment the chunk runs. The focus dispatch in front of it is what makes the
# fullscreen-unset and the move -- both of which act on the ACTIVE window and
# take no selector -- apply to the right one.
hyprctl eval "
local w = hl.get_window(\"address:$address\")
if w == nil then return end
hl.dispatch(hl.dsp.focus({ window = w }))
if w.fullscreen ~= 0 then
    hl.dispatch(hl.dsp.window.fullscreen({ mode = \"fullscreen\", action = \"unset\" }))
end
hl.dispatch(hl.dsp.window.move({ workspace = \"special:minimized\", silent = true }))
for _, monitor in ipairs(hl.get_monitors()) do
    local shown = monitor.active_special_workspace
    if shown ~= nil and shown.name == \"special:minimized\" then
        monitor:set_special_workspace(nil)
    end
end
" >/dev/null
