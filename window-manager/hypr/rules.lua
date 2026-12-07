-- FRIDAY's chat panel.
--
-- MATCHED ON TITLE, NOT CLASS ALONE. Every Quickshell toplevel on this machine
-- reports class "org.quickshell", so a class-only rule would float anything
-- any Quickshell config ever opens as a window. The title comes from
-- `title: "FRIDAY"` in ~/dev/projects/friday/quickshell/friday/ui/Hud.qml --
-- change one and change the other, or the panel opens tiled into whatever
-- workspace you were working in.
--
-- The desktop shell's own surfaces are layer-shell, not toplevels, so they are
-- not windows and this rule cannot reach them.
hl.window_rule({
    name = "friday-panel",
    match = { class = "^org.quickshell$", title = "^FRIDAY$" },
    float = true,
    center = true,
    size = { 720, 560 },
})

hl.window_rule({
    name = "floating-audio-controls",
    match = { class = "^(pavucontrol|org.pulseaudio.pavucontrol)$" },
    float = true,
    center = true,
})

hl.window_rule({
    name = "floating-network-editor",
    match = { class = "^nm-connection-editor$" },
    float = true,
    center = true,
})

hl.window_rule({
    name = "floating-blueman",
    match = { class = "^(Blueman-manager|blueman-manager)$" },
    float = true,
    center = true,
})

hl.window_rule({
    name = "floating-swaync",
    match = { class = "^swaync-control-center$" },
    float = true,
    center = true,
})

-- The file picker the Command Center opens for `just phone-send`
-- (~/.config/quickshell/modules/commandcenter/CommandRunner.qml). zenity is a
-- plain GTK window with no dialog hint, so without this it TILES into the
-- workspace -- a modal picker shoving the window you were working in aside.
-- Floated and centred, like every other dialog above.
--
-- The class is lowercase "zenity"; matched loosely because GTK4 builds of it
-- report org.gnome.Zenity instead.
hl.window_rule({
    name = "floating-file-picker",
    match = { class = "^([Zz]enity|org%.gnome%.Zenity)$" },
    float = true,
    center = true,
})

hl.window_rule({
    name = "floating-calculator",
    match = { class = "^(org.gnome.Calculator|galculator|qalculate-gtk)$" },
    float = true,
    center = true,
})

-- The screen-share picker, i.e. the dialog xdg-desktop-portal-hyprland shows
-- when an application asks to capture the screen. It is a Qt6 app and it asks
-- for 950x800 of mostly empty space, so the size is pinned here rather than
-- left to the app.
--
-- opacity = 1.0 is the load-bearing one: this is a permission prompt, and
-- reading "which window am I about to share" through a 0.94 window onto a busy
-- wallpaper is exactly the moment not to be guessing. dim_around darkens
-- everything behind it, which both says "modal" and removes the distraction.
-- It is a BOOLEAN here, not a strength -- how dark it goes is the global
-- `decoration.dim_strength` in looknfeel.lua, which is 0.08, so the effect is
-- a hint rather than a blackout. Passing a number here is a config error, and
-- Hyprland reports it on the NEXT reload rather than the one that introduced
-- it, which makes it easy to blame the wrong edit.
--
-- Its looks come from ~/.config/matugen/templates/share-picker.qss via
-- ~/.local/bin/hyprland-share-picker-themed -- see ~/.config/hypr/xdph.conf.
hl.window_rule({
    name = "screen-share-picker",
    match = { class = "^hyprland-share-picker$" },
    float = true,
    center = true,
    size = { 760, 560 },
    opacity = 1.0,
    dim_around = true,
})

hl.window_rule({
    name = "skip-focus-applets",
    match = { class = "^(nm-applet|blueman-applet)$" },
    no_focus = true,
})

hl.window_rule({
    name = "floating-dialogs",
    match = { title = "^(Open|Save|Select|Choose)" },
    float = true,
    center = true,
})

-- Scratchpads (the SUPER+` terminal, SUPER+E yazi, SUPER+Y music, SUPER+SHIFT+H
-- todo) pin themselves to a special workspace and float at a fixed size. All of
-- that is derived from the single registry in scratchpads.lua rather than
-- written out per app here, so a class can never drift between the rule that
-- catches the window and the lookup that decides whether to respawn it.
scratchpads.register_rules()

-- Blur scoping.
--
-- Blur is the compositor's most expensive effect, and it is only ever *visible*
-- through a translucent window. The only translucent windows here are kitty
-- (background_opacity 0.65 in ~/.config/kitty/kitty.conf), so everything else is
-- opted out and the GPU stops blurring behind surfaces you cannot see through.
--
-- This is done as catch-all + exception rather than one clever regex because
-- Hyprland's regex engine does NOT support negative lookahead -- a
-- "^(?!...kitty$).*$" pattern silently matches nothing. A later rule DOES
-- override an earlier one for the same property, so the order of these two
-- matters: the exception has to come second.
hl.window_rule({
    name = "no-blur-by-default",
    match = { class = ".*" },
    no_blur = true,
})

hl.window_rule({
    name = "blur-translucent-terminals",
    -- All three kitty flavours: the ordinary one, plus the two scratchpads.
    match = { class = "^(kitty|com\\.(scratchpad|yazi)\\.kitty)$" },
    no_blur = false,
})

-- Don't let hypridle lock the session while anything is fullscreen.
hl.window_rule({
    name = "no-idle-when-fullscreen",
    match = { class = ".*" },
    idle_inhibit = "fullscreen",
})

hl.window_rule({
    name = "suppress-maximize-events",
    match = { class = ".*" },
    suppress_event = "maximize",
})

hl.window_rule({
    name = "fix-xwayland-drags",
    match = {
        class = "^$",
        title = "^$",
        xwayland = true,
        float = true,
        fullscreen = false,
        pin = false,
    },
    no_focus = true,
})

-- Blur the desktop shell surfaces, so the bar, the launcher and notifications
-- sit on the wallpaper the same way kitty does instead of reading as flat
-- rectangles pasted on top of it.
--
-- Worth knowing: blurring a *fully opaque* layer is invisible and pure wasted
-- work. waybar was already rgba(18,20,24,0.94) and mako is now #121418f0, so
-- both show it; wofi was solid #111719 and had to be given an alpha channel in
-- its stylesheet before this rule meant anything.
--
-- These are small, mostly-static surfaces, and blur.new_optimizations caches
-- them between frames, so the cost is nothing like blurring a live window.
for _, namespace in ipairs({ "waybar", "wofi", "notifications" }) do
    hl.layer_rule({
        name = "blur-" .. namespace,
        match = { namespace = "^" .. namespace .. "$" },
        blur = true,
        -- Only blur behind the actually-translucent pixels; without this the
        -- rounded corners pick up a blurred square halo.
        ignore_alpha = 0.1,
    })
end

-- Quickshell surfaces.
--
-- The desktop shell registers every surface under a "qs-<component>" namespace
-- (see WlrLayershell.namespace in ~/.config/quickshell). Because blur on this
-- system is opt-in -- the no-blur-by-default catch-all above turns it off for
-- everything and each translucent surface is re-enabled by name -- a new
-- Quickshell panel gets NO blur until it is listed here. That is deliberate:
-- it means adding a panel cannot quietly add GPU cost, and it keeps the blur
-- budget something you decide rather than something that accumulates.
--
-- Listed here are the surfaces that are actually translucent. Deliberately
-- ABSENT:
--   qs-visualizer  -- sits on the BOTTOM layer, directly over the wallpaper.
--                     There is nothing behind it to blur, so a rule would be
--                     pure wasted work (the same reasoning as the note above
--                     about blurring behind opaque surfaces).
--   qs-widgets     -- same: bottom layer, over the wallpaper.
--
-- Turning blur off in Settings > Appearance makes the shell paint its surfaces
-- opaque, at which point these rules become no-ops on their own -- Hyprland
-- skips blur where ignore_alpha finds nothing translucent.
for _, component in ipairs({
    "osd",             -- volume / brightness / mic / media indicator
    "control-center",  -- the quick-settings panel
    "network",         -- the Wi-Fi radar (modules/network)
    "drawer",          -- the left-edge drawer (modules/drawer)
    "settings",        -- the full settings window, Commands page included
    "launcher",        -- application launcher
    "dashboard",       -- calendar / system overview
    "media",           -- now-playing dropdown from the bar (modules/media)
    "dock",            -- application dock
    "power",           -- power menu
    "calendar",        -- calendar popup
    "notifications",   -- the notification history panel, SUPER + N
    "toasts",          -- the notification popups (modules/notifications)
}) do
    hl.layer_rule({
        name = "blur-qs-" .. component,
        match = { namespace = "^qs-" .. component .. "$" },
        blur = true,
        ignore_alpha = 0.1,
    })
end

-- Dim the desktop behind the modal shell surfaces, the same way wlogout does
-- below. Separates "a panel I summoned" from "the window I was working in",
-- which matters most for the ones that can change system state.
--
-- Settings is on this list rather than the blur-only one for exactly that
-- reason: its Commands page is the surface from which a browser gets killed, a
-- cache gets deleted and the shell gets restarted, and a confirmation sheet
-- reads very differently depending on whether it looks like part of the window
-- underneath it. (It used to be "command-center" here; that panel is now the
-- first page of this one -- see modules/settings/SettingsWindow.qml.)
--
-- The panel also draws its own animated scrim, which is what fades IN STEP with
-- it -- a static dim_around cannot. Both are wanted: this one covers the gap
-- before the surface is mapped.
-- "tree" is NOT here. The tree launcher has no card: it draws on the bare
-- output, and the only opaque thing in its namespace is the scrim it animates
-- itself. dim_around on top of that double-dims the desktop, and the static
-- half of it snaps rather than fading with the panel.
for _, component in ipairs({ "launcher", "power", "settings" }) do
    hl.layer_rule({
        name = "dim-qs-" .. component,
        match = { namespace = "^qs-" .. component .. "$" },
        dim_around = true,
    })
end

-- wlogout draws on the overlay layer. Blurring it and dimming what's behind
-- separates the menu from the desktop, so a keypress that powers the machine
-- off never reads as part of the window you were just working in.
--
-- The namespace is "gtk-layer-shell", not "wlogout" -- wlogout 1.1.1 never
-- sets one of its own, so it inherits gtk-layer-shell's default. Checked
-- against `hyprctl layers`; nwg-drawer registers under its own name, so this
-- does not catch the launcher.
--
-- (This comment used to sit ~40 lines up, stranded above the waybar blur loop,
-- describing a rule you had to scroll past two other blocks to find.)
hl.layer_rule({
    name = "wlogout-overlay",
    match = { namespace = "^gtk-layer-shell$" },
    blur = true,
    dim_around = true,
})
