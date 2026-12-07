local home = os.getenv("HOME")
local mod = mainMod
local tui = kitty .. " -e "

local function toggle_named_workspace(name, command)
    return function()
        local current = hl.get_active_workspace()
        local target = hl.get_workspace(name)

        if current.name == name then
            local previous = hl.get_last_workspace()
            if previous then
                hl.dispatch(hl.dsp.focus({ workspace = previous.name }))
            end
            return
        end

        if command and (not target or target.is_empty) then
            hl.dispatch(hl.dsp.exec_cmd(command, { workspace = "name:" .. name }))
        end

        hl.dispatch(hl.dsp.focus({ workspace = "name:" .. name }))
    end
end

-- Session and window controls.
hl.bind(mod .. " + RETURN", hl.dsp.exec_cmd(terminal))
hl.bind(mod .. " + Q", hl.dsp.window.close())
hl.bind("ALT + F4", hl.dsp.window.close())
-- Power menu. The shell's own PowerMenu (modules/power/PowerMenu.qml) was
-- built, registered a `power` IPC target and even had a blur layer rule in
-- rules.lua -- and nothing was ever bound to it, so it was dead code while
-- this key still opened wlogout. It is the primary now, with wlogout as the
-- fallback.
--
-- The `||` is exact, not hopeful: `quickshell ipc call` exits 255 when no
-- shell is reachable, which is precisely the case the fallback is for. (It
-- exits 0 for an unknown TARGET, so this idiom would NOT catch a typo in the
-- target name -- `power` is verified present in `quickshell ipc show`.)
hl.bind(
    mod .. " + M",
    hl.dsp.exec_cmd(
        "quickshell ipc call power toggle >/dev/null 2>&1 || exec " .. home .. "/.config/waybar/scripts/power-menu.sh"
    )
)
-- Lock lives on ESCAPE, not SHIFT+L. SUPER+L is focus-right, so the old bind
-- was one slipped finger away from locking the session mid-thought.
-- Caps Lock sends Escape here (caps:swapescape), so SUPER + CapsLock locks too.
-- Routed through a script rather than calling a locker directly: it picks the
-- Quickshell lock screen when that is enabled in Settings AND the shell proves
-- it actually locked, and falls back to hyprlock on anything else. hypridle
-- still calls hyprlock directly for idle and sleep, so the automatic path never
-- depends on the shell being alive.
hl.bind(mod .. " + ESCAPE", hl.dsp.exec_cmd(home .. "/.local/bin/lock-session"))
hl.bind(mod .. " + F", hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }))
-- Maximize: fills the monitor but keeps gaps, borders and the bar visible.
hl.bind(mod .. " + SHIFT + F", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))
-- Throw the focused window at the next monitor (wraps, so it round-trips).
hl.bind(mod .. " + SHIFT + M", hl.dsp.window.move({ monitor = "+1" }))
hl.bind(mod .. " + SHIFT + SPACE", hl.dsp.window.float({ action = "toggle" }))
-- The complement to SUPER + SHIFT + left-drag: put the focused window back in the
-- layout. Deliberately idempotent ("tile this") rather than another toggle --
-- SUPER + SHIFT + SPACE above is already the toggle, and a key you can press
-- twice without undoing yourself is the one you want on the way out of a pile of
-- floating windows. T was free: SUPER + W then T is the tmux workspace (a
-- different leader) and SUPER + SHIFT + T is themes.
-- SUPER + ALT + T is the scratchpad-aware version of this key -- see the
-- scratchpad block further down.
hl.bind(mod .. " + T", windows.tile)
hl.bind(mod .. " + SHIFT + C", hl.dsp.window.center())

-- Focus windows. hjkl covers all four directions; the arrows only cover up and
-- down, because LEFT and RIGHT now slide between workspaces (see below).
--
-- These carry the pointer onto the window they focus, instead of letting
-- Hyprland do it. cursor:no_warps is on (the long version is in
-- looknfeel.lua) because the dock and the bar both need a focus change NOT to
-- drag the pointer off what you are clicking -- but that setting is global,
-- so it also killed the warp here, where moving the pointer to the window you
-- just focused IS the point. Hyprland has no per-source switch, so the binds
-- that want the warp ask for it themselves.
local function focus_warp(direction)
    return function()
        local before = hl.get_active_window()
        hl.dispatch(hl.dsp.focus({ direction = direction }))

        local w = hl.get_active_window()
        -- Nothing in that direction: focus did not move, so neither should
        -- the pointer. Without this, L at the rightmost window would yank the
        -- cursor to the middle of the window you are already on.
        if not w or (before and before.address == w.address) then return end
        if not (w.at and w.size) then return end

        hl.dispatch(hl.dsp.cursor.move({
            x = math.floor(w.at.x + w.size.x / 2),
            y = math.floor(w.at.y + w.size.y / 2),
        }))
    end
end

hl.bind(mod .. " + DOWN", focus_warp("d"))
hl.bind(mod .. " + UP", focus_warp("u"))
hl.bind(mod .. " + H", focus_warp("l"))
hl.bind(mod .. " + J", focus_warp("d"))
hl.bind(mod .. " + K", focus_warp("u"))
hl.bind(mod .. " + L", focus_warp("r"))

-- Move windows on ALT so the cluster stops colliding with the lock bind and
-- the named-workspace toggles; left now has a bind at all.
hl.bind(mod .. " + ALT + H", hl.dsp.window.move({ direction = "l" }))
hl.bind(mod .. " + ALT + J", hl.dsp.window.move({ direction = "d" }))
hl.bind(mod .. " + ALT + K", hl.dsp.window.move({ direction = "u" }))
hl.bind(mod .. " + ALT + L", hl.dsp.window.move({ direction = "r" }))

-- Continuous keyboard resizing.
local function resize(x, y)
    return function()
        hl.dispatch(hl.dsp.window.resize({ x = x, y = y, relative = true }))
    end
end

hl.bind(mod .. " + CTRL + H", resize(-50, 0), { repeating = true })
hl.bind(mod .. " + CTRL + J", resize(0, 50), { repeating = true })
hl.bind(mod .. " + CTRL + K", resize(0, -50), { repeating = true })
hl.bind(mod .. " + CTRL + L", resize(50, 0), { repeating = true })
hl.bind(mod .. " + equal", resize(10, 0), { repeating = true })
hl.bind(mod .. " + minus", resize(-10, 0), { repeating = true })
hl.bind(mod .. " + SHIFT + equal", resize(0, 10), { repeating = true })
hl.bind(mod .. " + SHIFT + minus", resize(0, -10), { repeating = true })

-- Resize mode: tap SUPER+R once, then resize with bare hjkl / arrows until
-- ESCAPE or RETURN.
hl.define_submap("resize", function()
    hl.bind("H", resize(-50, 0), { repeating = true })
    hl.bind("J", resize(0, 50), { repeating = true })
    hl.bind("K", resize(0, -50), { repeating = true })
    hl.bind("L", resize(50, 0), { repeating = true })
    hl.bind("LEFT", resize(-50, 0), { repeating = true })
    hl.bind("DOWN", resize(0, 50), { repeating = true })
    hl.bind("UP", resize(0, -50), { repeating = true })
    hl.bind("RIGHT", resize(50, 0), { repeating = true })
    hl.bind("ESCAPE", hl.dsp.submap("reset"))
    hl.bind("RETURN", hl.dsp.submap("reset"))
end)

hl.bind(mod .. " + R", hl.dsp.submap("resize"))

-- Workspace count, switching, and moving.

-- Switching workspaces carries the pointer too, for the same reason the focus
-- binds above do: no_warps is global and killed the warp here as well.
--
-- Only when the switch actually changed monitor. Within one monitor the
-- pointer is already on the screen you are looking at, and moving it there
-- would be a yank nobody asked for -- the complaint was specifically about
-- the pointer being left behind on the OTHER screen.
local function monitor_centre(m)
    return m.x + m.width / m.scale / 2, m.y + m.height / m.scale / 2
end

local function workspace_warp(target)
    return function()
        local from = hl.get_active_monitor()

        -- Pin a relative target ("e+1") to a concrete workspace BEFORE the
        -- switch. Everything below reads `target` again afterwards, and "e+1"
        -- read from the new workspace is the one AFTER it: 2 -> 3 looked like
        -- a bounced switch to 10 on the other screen, so it was dispatched a
        -- second time from there and wrapped round to 1.
        local target = target
        if type(target) == "string" then
            target = hl.get_workspace(target)
            if not target then return end
        end

        hl.dispatch(hl.dsp.focus({ workspace = target }))

        local to = hl.get_active_monitor()

        -- Focus bounced straight back. Switching to an EMPTY workspace on the
        -- other monitor leaves nothing to focus, so Hyprland falls back to the
        -- last focused window -- which is on the monitor we just left, and that
        -- drags the monitor focus back with it. SUPER + 0 from the external
        -- screen onto an empty workspace 10 on the laptop panel looked like a
        -- dead key: the switch happened and was undone in the same press.
        --
        -- Putting the pointer there first gives the fallback nothing to pull
        -- back to. The workspace's monitor is only readable after the dispatch,
        -- but that is enough -- the first press is also what creates it.
        if from and to and from.id == to.id then
            local ws = hl.get_workspace(target)
            local onto = ws and ws.monitor
            if onto and onto.id ~= from.id then
                local cx, cy = monitor_centre(onto)
                hl.dispatch(hl.dsp.cursor.move({ x = math.floor(cx), y = math.floor(cy) }))
                hl.dispatch(hl.dsp.focus({ workspace = target }))
                to = hl.get_active_monitor()
            end
        end

        if not to or (from and from.id == to.id) then return end

        -- The window check includes its monitor: focusing an empty workspace
        -- can leave the previous window as the active one, and its centre is
        -- back where we just came from.
        local w = hl.get_active_window()
        local x, y
        if w and w.monitor and w.monitor.id == to.id and w.at and w.size then
            x, y = w.at.x + w.size.x / 2, w.at.y + w.size.y / 2
        else
            x, y = monitor_centre(to)
        end

        hl.dispatch(hl.dsp.cursor.move({ x = math.floor(x), y = math.floor(y) }))
    end
end

for workspace = 1, 10 do
    local key = workspace % 10
    hl.bind(mod .. " + " .. key, workspace_warp(workspace))
    hl.bind(mod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = workspace }))
end

hl.bind("SUPER + TAB", function()
    local previous = hl.get_last_workspace()
    if previous then
        workspace_warp(previous)()
    end
end)
-- Scroll UP goes to the NEXT workspace: on workspace 1, wheel up lands on 2.
-- The reverse reads as "the list scrolls past the pointer" and is what
-- Hyprland's own examples do, but it means wheel-up on workspace 1 wraps
-- backwards to 10, which is the opposite of what the numbers in the bar
-- suggest. Keep these two the same way round as the waybar workspaces module
-- ("on-scroll-up" in config.jsonc) -- the two gestures do the same thing and
-- disagreeing about direction is worse than either choice.
hl.bind(mod .. " + mouse_up", workspace_warp("e+1"))
hl.bind(mod .. " + mouse_down", workspace_warp("e-1"))

-- Keyboard equivalent of the 3-finger swipe: same workspaces, same slide.
-- Not marked repeating, so holding the arrow down cannot stack up a queue of
-- switches that outruns the animation.
hl.bind(mod .. " + LEFT", workspace_warp("e-1"))
hl.bind(mod .. " + RIGHT", workspace_warp("e+1"))
-- And carry the focused window along with the slide.
hl.bind(mod .. " + SHIFT + LEFT", hl.dsp.window.move({ workspace = "e-1" }))
hl.bind(mod .. " + SHIFT + RIGHT", hl.dsp.window.move({ workspace = "e+1" }))

-- Close the gaps between occupied workspaces. Docked: the external packs up
-- from 1 and the laptop packs down to 10 (1 4 6 | 8 10 -> 1 2 3 | 9 10); on
-- one screen everything packs up from 1. See scripts/compact-workspaces.sh.
hl.bind(mod .. " + Z", hl.dsp.exec_cmd(home .. "/.config/hypr/scripts/compact-workspaces.sh"))

-- Move and resize windows with the mouse.
--
--   SUPER + left-drag          Hyprland's own drag, unwrapped. A tiled window
--                              STAYS TILED and swaps place in the layout, so
--                              the other windows reflow around it; a floating
--                              window is simply moved. Nothing in this config
--                              sits in front of this gesture.
--   SUPER + SHIFT + left-drag  Pop a tiled window OUT of the layout: shrink it
--                              around the pointer, float it there, and hand it
--                              to the same drag so it keeps following the
--                              mouse. windows.drag() in windows.lua does that,
--                              and Settings > Windows can turn it off, in which
--                              case this key falls through to the plain drag
--                              above.
--   SUPER + right-drag         Resize.
--
-- WHY THE FLOAT GESTURE IS ON SHIFT AND NOT ON THE BARE MODIFIER
--   The two gestures cannot share a key -- one of them has to mean "float this"
--   and the other "swap this". The bare SUPER + drag is the one with the muscle
--   memory behind it, so it keeps the compositor's own meaning; popping a window
--   out of the layout is the deliberate, rarer act, which is what the extra
--   modifier is for. (This is the reverse of how the pair was first wired, where
--   the bare modifier floated and SHIFT swapped.)
--
-- The release bind carries no action of its own. Hyprland ends its own drag on
-- button release without being asked; this only tells the shell the interaction
-- is over, so the window-control cluster stops hiding. `release = true` is the
-- BindOptions flag for that (see HL.BindOptions in /usr/share/hypr/stubs).
--
-- It is paired with windows.drag and nothing else, because that is the only one
-- of these gestures that suspends the cluster in the first place.
--
-- It carries no `mouse = true`, unlike the three around it: Hyprland rejects
-- that combination outright ("hl.bind: mouse is exclusive"). It does not need
-- it either -- `mouse` is for dispatchers that hold the pointer for the length
-- of the drag, and this one only fires once, on the button coming back up.
hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(mod .. " + SHIFT + mouse:272", windows.drag, { mouse = true })
hl.bind(mod .. " + SHIFT + mouse:272", windows.drag_release, { release = true })
hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Cycle windows without leaving the keyboard.
hl.bind("ALT + TAB", hl.dsp.window.cycle_next())

-- Named application workspaces, behind a SUPER + W leader.
--
-- These used to sit on SUPER+SHIFT+{RETURN,N,T,G,R,D} -- six letters of prime
-- real estate for something pressed a handful of times a day. Tapping SUPER+W
-- now arms a one-shot submap; the next key picks the workspace and the submap
-- releases itself immediately, so it never swallows the keystroke after it.
--
-- (The resize submap on SUPER+R is deliberately the opposite: it *stays* armed,
-- because resizing is something you repeat.)
local named_workspaces = {
    -- btop is a TUI, so it needs a terminal to live in -- `exec btop` with no
    -- tty spawns a process that immediately exits, which looked like the
    -- workspace opening empty.
    { key = "T", name = "top", command = tui .. "btop --utf-force" },
    { key = "RETURN", name = "tmux", command = kitty .. " --title=tmux -e tmux new -A -s default" },
    { key = "N", name = "nvim", command = tui .. "nvim" },
    { key = "G", name = "chrome", command = "google-chrome --new-window" },
    { key = "B", name = "brave", command = "brave-browser --new-window" },
    { key = "C", name = "claude", command = "claude-desktop" },
    { key = "D", name = "debug" },
}

-- Wrap an action so it runs and then drops straight back out of the submap.
local function once(action)
    return function()
        action()
        hl.dispatch(hl.dsp.submap("reset"))
    end
end

hl.define_submap("workspaces", function()
    for _, entry in ipairs(named_workspaces) do
        hl.bind(entry.key, once(toggle_named_workspace(entry.name, entry.command)))
    end

    -- Ways out that do nothing else.
    hl.bind("ESCAPE", hl.dsp.submap("reset"))
    hl.bind("Q", hl.dsp.submap("reset"))

    -- Safety net. Without this, a key that means nothing here is passed
    -- straight through to the focused window while the submap stays armed --
    -- so a mistyped letter would land in your editor AND leave the next
    -- keystroke hijacked. catchall makes any other key a silent way out.
    hl.bind("catchall", hl.dsp.submap("reset"))
end)

hl.bind(mod .. " + W", hl.dsp.submap("workspaces"))

-- Scratchpads: apps parked on a hidden special workspace that overlay whatever
-- you are on. Each entry -- its class, command, size and whether it is spawned
-- at login -- is declared in scratchpads.lua; all that is left here is the key.
--
-- SUPER + ` sits where SUPER + ALT + T used to, freeing up the ALT cluster and
-- putting the scratchpad on a key you can hit without leaving the home row.
hl.bind(mod .. " + grave", scratchpads.toggle("terminal"))
hl.bind(mod .. " + Y", scratchpads.toggle("music"))
-- SUPER + O -- WhatsApp Web. O was one of the few free SUPER letters left; W is
-- the workspace submap leader and H/M/C are all taken.
hl.bind(mod .. " + O", scratchpads.toggle("whatsapp"))
hl.bind(mod .. " + SHIFT + H", scratchpads.toggle("todo"))
-- SUPER + ALT + T -- promote the showing scratchpad into the layout: the window
-- stops being a centred overlay on a hidden workspace and becomes an ordinary
-- tile on the workspace you are looking at, and a fresh scratchpad spawns hidden
-- in its place. For the quick thing in the SUPER+` terminal that turned out to
-- be the thing you are now doing, and that you want NEXT to a window rather than
-- on top of it. scratchpads.promote() documents the rest.
--
-- WHY IT IS PAIRED WITH SUPER + T AND NOT WITH SUPER + `
--   It is not about the terminal -- it promotes whichever scratchpad is showing,
--   so hanging it off any one toggle key would be a lie. SUPER + T already means
--   "put the focused window in the layout", which is exactly the half of this
--   that is not scratchpad-specific, and the ALT variant of it was free.
--
-- WHY IT FALLS THROUGH
--   promote() returns false and touches nothing when no scratchpad is showing,
--   so the key still means "put this window in the layout" on an ordinary
--   floating window -- it only additionally leaves a replacement behind when
--   there was a scratchpad to replace. That makes it safe to reach for without
--   first checking what is focused, which is the whole point of a keybind you
--   press mid-thought.
hl.bind(mod .. " + ALT + T", function()
    if not scratchpads.promote() then
        windows.tile()
    end
end)

-- Display layout. X toggles duplicate/extended; CTRL+SHIFT+arrows move the
-- external monitor around the laptop panel (default: to its left).
local display = home .. "/.config/hypr/scripts/display-layout.sh "
hl.bind(mod .. " + SHIFT + X", hl.dsp.exec_cmd(display .. "toggle-mirror"))
hl.bind(mod .. " + CTRL + SHIFT + LEFT", hl.dsp.exec_cmd(display .. "place left"))
hl.bind(mod .. " + CTRL + SHIFT + RIGHT", hl.dsp.exec_cmd(display .. "place right"))
hl.bind(mod .. " + CTRL + SHIFT + UP", hl.dsp.exec_cmd(display .. "place up"))
hl.bind(mod .. " + CTRL + SHIFT + DOWN", hl.dsp.exec_cmd(display .. "place down"))

-- Panel recovery. If the screen is black after a resume but the session is
-- still alive, this re-enables the output -- it is the only thing that does
-- (see the note in hypridle.conf). Worth knowing by feel, since by definition
-- you cannot see the screen when you need it.
hl.bind(mod .. " + SHIFT + R", hl.dsp.exec_cmd("hyprctl reload"))

-- Applications and utilities.
--
-- wofi sat on SUPER + S for years; the tree launcher has that key now and wofi
-- answers here instead. Keep both: wofi is the one that still works when the
-- shell is not running, which is exactly when you need a launcher most.
hl.bind(mod .. " + B", hl.dsp.exec_cmd(launcher))

-- File browsing, three ways.
--
-- The plain SUPER + E is the scratchpad yazi: one long-lived instance on its
-- own special workspace, floating and centred, toggled in and out exactly like
-- the SUPER + ` terminal. It keeps whatever directory you left it in, and it
-- never disturbs the tiling.
hl.bind(mod .. " + E", scratchpads.toggle("files"))
-- ALT + E is the tiled yazi: a fresh, ordinary window that takes a tile, for
-- when you want a file manager *in* the layout rather than over it.
hl.bind(mod .. " + ALT + E", hl.dsp.exec_cmd(fileBrowser))
-- Nautilus keeps the SHIFT variant, for the times a GTK file chooser or a
-- thumbnail grid is genuinely the better tool.
hl.bind(mod .. " + SHIFT + E", hl.dsp.exec_cmd(fileManager))
hl.bind(mod .. " + C", hl.dsp.exec_cmd("google-chrome --new-window"))
-- Claude Code CLI in a tiled kitty window, the same shape as ALT + E's yazi.
-- Run through an interactive zsh rather than `-e claude` directly: the
-- compositor's env has neither ~/.local/bin on PATH nor EDITOR=nvim (both live
-- in ~/.zshrc), and Claude's Ctrl+G opens the prompt in $EDITOR. It starts in
-- $HOME; `cd` into a project and run `claude` there for per-project sessions.
-- (SUPER + W, C is still the desktop app's named workspace.)
hl.bind(mod .. " + ALT + C", hl.dsp.exec_cmd(kitty .. " --title=claude -e zsh -ic claude"))
-- Clipboard history, through the SAME single-instance guard as SUPER + B. The
-- pipeline itself moved into scripts/wofi-launch.sh so that the two wofi modes
-- know about each other -- previously this one could open a second wofi directly
-- on top of the launcher's, since neither knew the other existed.
hl.bind(mod .. " + V", hl.dsp.exec_cmd(home .. "/.config/hypr/scripts/wofi-launch.sh clip"))
hl.bind(mod .. " + SHIFT + V", hl.dsp.exec_cmd("code"))
-- A stack on one key: each press stashes a window from this workspace until
-- none are left, then each press brings one back, newest first, until the
-- stack is empty. Scoped per workspace, so it never reaches across to -- or
-- drags your focus over to -- something you hid somewhere else.
hl.bind(mod .. " + SHIFT + A", hl.dsp.exec_cmd(home .. "/.config/hypr/scripts/toggle-minimize.sh"))
hl.bind(mod .. " + ALT + SPACE", hl.dsp.exec_cmd(home .. "/.config/hypr/scripts/toggle-waybar.sh"))
-- NOTIFICATIONS MOVED DOWN to the Quickshell IPC section at the bottom of this
-- file, because they are a Quickshell panel now and the qs() helper they need
-- is not defined until there. They used to be:
--
--   SUPER + CTRL + N   makoctl restore
--   SUPER + N          terminal -e ~/.local/bin/mako-fzf-history

-- Jcode launch hotkeys.
hl.bind("SUPER + semicolon", hl.dsp.exec_cmd(home .. "/.jcode/hotkey/launch_jcode_0_cmd_semicolon.sh"))
hl.bind("SUPER + apostrophe", hl.dsp.exec_cmd(home .. "/.jcode/hotkey/launch_jcode_1_cmd_quote.sh"))
hl.bind("SUPER + SHIFT + apostrophe", hl.dsp.exec_cmd(home .. "/.jcode/hotkey/launch_jcode_2_cmd_shift_quote.sh"))

-- Hardware, media, and screenshots.
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl set 10%-"), { repeating = true, locked = true })
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("brightnessctl set 10%+"), { repeating = true, locked = true })
hl.bind(
    "XF86AudioLowerVolume",
    hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),
    { repeating = true, locked = true }
)
hl.bind(
    "XF86AudioRaiseVolume",
    hl.dsp.exec_cmd("wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+"),
    { repeating = true, locked = true }
)
hl.bind("XF86AudioMute", hl.dsp.exec_cmd(home .. "/.config/hypr/scripts/mute-output.sh"), { locked = true })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), { locked = true })
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true })
-- Screenshots. screenshot.sh has supported `full` and `full-save` all along;
-- neither had a key until now.
--
--   plain   -> pick a region      SHIFT -> save to ~/Pictures/Screenshots
--   ALT     -> whole screen       (no modifier) -> copy to the clipboard
local screenshot = home .. "/.config/hypr/scripts/screenshot.sh "
hl.bind(mod .. " + P", hl.dsp.exec_cmd(screenshot .. "region"))
hl.bind(mod .. " + SHIFT + P", hl.dsp.exec_cmd(screenshot .. "region-save"))
hl.bind(mod .. " + ALT + P", hl.dsp.exec_cmd(screenshot .. "full"))
hl.bind(mod .. " + ALT + SHIFT + P", hl.dsp.exec_cmd(screenshot .. "full-save"))
-- Kept: the old muscle memory for "save a region".
hl.bind(mod .. " + SHIFT + S", hl.dsp.exec_cmd(screenshot .. "region-save"))

-- Recording, on the same hand as the screenshot and with the same shape: ALT
-- for the moving picture, SHIFT for "the whole screen" rather than a selection.
--
-- One key for start AND stop. The script decides which, because a recording
-- that can only be stopped from somewhere else is a recording that gets killed
-- with pkill -- and a killed wf-recorder writes no container trailer, so the
-- file will not play. See the top of scripts/record.sh.
local record = home .. "/.config/hypr/scripts/record.sh "
hl.bind(mod .. " + ALT + R", hl.dsp.exec_cmd(record .. "toggle"))
hl.bind(mod .. " + ALT + SHIFT + R", hl.dsp.exec_cmd(record .. "toggle-full"))

-- Armed by screenshot.sh for exactly as long as slurp is on screen, so RETURN
-- means "the whole screen" there and nothing anywhere else.
--
-- It has to be the compositor that catches Enter: slurp 1.5.0 reads two keys,
-- Escape and Space, and neither is retargetable. A plain global bind would
-- have to be non-consuming to leave Enter working in every other app, and
-- would then fork a process on every newline typed on this machine.
--
-- No catchall here, unlike the workspaces submap: anything not bound has to
-- fall through to slurp untouched, Space included -- that is slurp's "move the
-- selection instead of resizing it" modifier.
hl.define_submap("screenshot", function()
    hl.bind("RETURN", hl.dsp.exec_cmd(screenshot .. "select-all"))
    hl.bind("KP_Enter", hl.dsp.exec_cmd(screenshot .. "select-all"))
    -- Safety net only -- screenshot.sh resets the submap itself on every exit
    -- path. non_consuming so slurp still receives the Escape and cancels;
    -- without this bind, a screenshot.sh killed hard enough to skip its trap
    -- would strand the session in a submap with no global keybinds at all.
    hl.bind("ESCAPE", hl.dsp.submap("reset"), { non_consuming = true })
end)

-- Eyedropper. hyprpicker was already installed but had never been bound;
-- -a copies straight to the clipboard, -r gives the raw hex with no "#".
hl.bind(mod .. " + I", hl.dsp.exec_cmd("hyprpicker -a"))

-- Window groups (tabs). Stack several windows into one tile and page through
-- them, instead of spending a whole workspace on windows you only glance at.
hl.bind(mod .. " + G", hl.dsp.group.toggle())
hl.bind(mod .. " + ALT + G", hl.dsp.group.lock({ action = "toggle" }))
hl.bind(mod .. " + bracketleft", hl.dsp.group.prev())
hl.bind(mod .. " + bracketright", hl.dsp.group.next())

-- ---------------------------------------------------------------------------
-- Quickshell desktop shell
-- ---------------------------------------------------------------------------
--
-- The interactive UI layer: Control Center, Settings, launcher, dashboard,
-- wallpaper picker, audio visualiser. Config lives in ~/.config/quickshell and
-- the process is started at login by autostart.lua.
--
-- HOW THIS WORKS
--   Keys stay declared here, in the one place keys have always been declared.
--   They do not register themselves from QML -- Quickshell can do that, via
--   Hyprland's global-shortcuts protocol, and it is deliberately not used,
--   because then half the desktop's keybindings would live in a file you would
--   not think to grep.
--
--     key -> this file -> `quickshell ipc call <target> <fn>` -> the UI opens
--
--   List every target and function the running shell exposes with:
--       just qs-ipc          (or: quickshell ipc show)
--
-- IF QUICKSHELL IS NOT RUNNING
--   These binds do nothing at all -- no error window, no hung key. The rest of
--   the session is unaffected, because nothing here is on the path of anything
--   the compositor does. Bring it back with `just qs-restart`.
--
-- WHY NONE OF THE EXISTING BINDS MOVED
--   Every key below was checked against the rest of this file before it was
--   chosen. Deliberate near-misses worth knowing about, so a future edit does
--   not "tidy" them into a collision:
--
--     SUPER + A          Control Center   (SUPER+SHIFT+A is stash/unstash)
--     SUPER + SPACE      workspaces       (SUPER+SHIFT+SPACE floats a window,
--                                          SUPER+ALT+SPACE toggles waybar)
--     SUPER + D          left drawer      (this used to toggle a "desktop"
--                                          special workspace; that bind and
--                                          its workspace are gone. Then it was
--                                          the dashboard, which is now the
--                                          drawer's Home page; the dashboard
--                                          itself is still on the waybar clock)
--     SUPER + SHIFT + W  wallpapers       (SUPER+W is the workspace submap
--                                          leader and is untouched)
--     SUPER + SHIFT + B  visualiser       (chosen over SUPER+SHIFT+V, which is
--                                          already `code`)
--     SUPER + ALT + T    promote scratchpad to a tile (SUPER+T is plain
--                                          "tile this"; SUPER+ALT+E is tiled
--                                          yazi, a different key entirely)
--     SUPER + SHIFT + T  themes           (SUPER+W then T is the tmux
--                                          workspace -- different leader,
--                                          no conflict)
--     SUPER + SHIFT + K  Command Center   (SUPER+K is focus-up and stays
--                                          that way; see the long note at
--                                          the bind itself)
--     SUPER + S          tree launcher    (it has the key wofi used to hold;
--                                          SUPER+R is the resize submap and
--                                          SUPER+SHIFT+R is hyprctl reload,
--                                          so neither of those was free)
--     SUPER + B          wofi             (SUPER+SHIFT+B is the visualiser,
--                                          listed above)
--
--   wofi is not replaced, only moved to SUPER + B: it is the fallback for when
--   the shell is not running, and it is what SUPER+V (cliphist) pipes through.

-- Build the shell command for an IPC call. Going through the binary rather
-- than a socket write keeps this readable and gives the same behaviour whether
-- or not the shell happens to be up.
local function qs(target, fn)
    return "quickshell ipc call " .. target .. " " .. fn
end

hl.bind(mod .. " + A", hl.dsp.exec_cmd(qs("controlcenter", "toggle")))
hl.bind(mod .. " + comma", hl.dsp.exec_cmd(qs("settings", "toggle")))
-- SUPER + SPACE is the workspace carousel, NOT the launcher. The grid
-- launcher (modules/launcher) is left unbound: wofi and the tree launcher are
-- the two that get used. It still exists and still answers
-- `quickshell ipc call launcher toggle` if it is ever wanted back.
hl.bind(mod .. " + SPACE", hl.dsp.exec_cmd(qs("overview", "toggle")))
-- The tree launcher (modules/treelauncher): the same apps and the same ranking
-- as the grid `launcher`, drawn as a trie you walk by typing instead of a
-- filtered column. It takes SUPER + S because that is the key the hands
-- already go to for a launcher; wofi moved to SUPER + B.
hl.bind(mod .. " + S", hl.dsp.exec_cmd(qs("tree", "toggle")))
-- The left drawer: Home (the old dashboard), System, Media, Network, Tools.
-- Also opens by resting the pointer on the left screen edge. `drawer toggle`
-- falls back to the dashboard if the drawer is switched off in Settings.
hl.bind(mod .. " + D", hl.dsp.exec_cmd(qs("drawer", "toggle")))
-- Notification history, on the key it has always been on. It opened a terminal
-- window running fzf over `makoctl history` until Quickshell became the
-- notification daemon; same key, same job, no terminal.
hl.bind(mod .. " + N", hl.dsp.exec_cmd(qs("notifications", "toggle")))
-- Was `makoctl restore`, which brought back the last notification mako had
-- discarded while suppressed. Nothing is discarded now -- everything is in the
-- history panel above -- so the key empties it instead, which is the other
-- thing you want from a pile of notifications.
hl.bind(mod .. " + CTRL + N", hl.dsp.exec_cmd(qs("notifications", "clear")))
hl.bind(mod .. " + SHIFT + W", hl.dsp.exec_cmd(qs("wallpaper", "toggle")))
-- Themes. This was bound to `quickshell ipc call theme toggle` for a target
-- that never existed -- the shell answered "Target not found." and the key did
-- nothing, silently, because `ipc call` still exits 0 in that case. shell.qml
-- now exposes a real `theme` target; it opens Settings on the Appearance page,
-- which is where the theme swatches live (there is no separate theme panel,
-- and inventing one would duplicate ~/.local/bin/theme-switch's job).
hl.bind(mod .. " + SHIFT + T", hl.dsp.exec_cmd(qs("theme", "toggle")))
hl.bind(mod .. " + SHIFT + B", hl.dsp.exec_cmd(qs("visualizer", "toggle")))

-- The Command Center: a GUI for the commands in ~/Justfile and the system CLI.
-- Search it, or click the ⌘ button on waybar.
--
-- IT IS A PAGE OF SETTINGS NOW, NOT A PANEL OF ITS OWN. The `commandcenter`
-- IPC target is unchanged and deliberately kept -- it opens the Settings window
-- on its Commands page, and `commandcenter page|find|run|set` all still work.
-- Pressing this with that page already showing closes the window, so the key is
-- still a toggle; pressing it while Settings is open on another page brings you
-- to Commands instead of closing what you were reading.
--
-- WHY SUPER + SHIFT + K AND NOT SUPER + K
--   SUPER + K is focus-up, one of the four vim-direction binds at the top of
--   this file, and those are the most-pressed keys on the machine. K is still
--   the right letter -- it is the only mnemonic this panel has -- so it moved
--   one modifier across, which is the same move SUPER+SHIFT+W (wallpapers,
--   around the SUPER+W submap) and SUPER+SHIFT+T (themes, around SUPER+W then
--   T) already make.
--
--   SUPER+SHIFT+K was free. The near-misses, checked against every bind in
--   this file before choosing it:
--
--     SUPER + K              focus up          (the four hjkl focus binds)
--     SUPER + ALT + K        move window up
--     SUPER + CTRL + K       resize up
--     K (bare)               resize up, inside the SUPER+R resize submap
--     SUPER + SHIFT + <1-0>  move window to workspace -- digits, not letters
--
--   so nothing with K on it is disturbed, and SHIFT+K was the one combination
--   of the four modifiers that nothing had taken.
hl.bind(mod .. " + SHIFT + K", hl.dsp.exec_cmd(qs("commandcenter", "toggle")))

-- Two small utilities on the function row, where nothing else lives.
--   F1  GNOME Calculator -- the real app, not a prompt
--   F2  the shell's emoji picker (SUPER + F2, or `quickshell ipc call emoji toggle`)
hl.bind(mod .. " + F1", hl.dsp.exec_cmd("gnome-calculator"))
hl.bind(mod .. " + F2", hl.dsp.exec_cmd(qs("emoji", "toggle")))
-- Arrange the desktop widgets: lifts them above your windows so they can be
-- dragged. Click the desktop or press Escape to finish. G for "grid" -- E is
-- the file manager and every other SHIFT combination is already spoken for.
hl.bind(mod .. " + SHIFT + G", hl.dsp.exec_cmd(qs("widgets", "edit")))

-- ---------------------------------------------------------------------------
-- FRIDAY
-- ---------------------------------------------------------------------------
-- The local assistant in ~/dev/projects/friday. Two keys: one opens the panel,
-- one decides whether the microphone is open at all.
--
-- WHY SUPER + ALT + F AND NOT SUPER + ALT + J
--   J was the obvious letter and it is taken: SUPER+ALT+H/J/K/L move the
--   focused window, and losing "move down" from that cluster to free a key for
--   an assistant is a bad trade. Checked before choosing F:
--
--     SUPER + F              fullscreen toggle
--     SUPER + ALT + F        free
--     SUPER + ALT + H/J/K/L  move window
--
--   so F keeps the whole hjkl cluster intact.
--
-- WHY THE PANEL IS NOT `qs(...)`
--   FRIDAY's widget is its own Quickshell instance with its own config path,
--   not part of the desktop shell, so `quickshell ipc call` without -p would
--   talk to the wrong instance. The wrapper sets QML2_IMPORT_PATH and -p; see
--   the comment at the top of scripts/friday-widget.
local friday = home .. "/dev/projects/friday"

-- Open or close the panel. Type a question, or press the microphone to speak.
hl.bind(mod .. " + slash", hl.dsp.exec_cmd(friday .. "/scripts/friday-widget ipc call friday toggle"))

-- Arm or disarm wake-word listening -- "friday, ..." with no keypress. This is
-- the microphone switch: it notifies which state it just moved to, because a
-- bind that silently opens a microphone is not something to guess about.
hl.bind(mod .. " + ALT + F", hl.dsp.exec_cmd(friday .. "/scripts/friday-ears toggle"))
