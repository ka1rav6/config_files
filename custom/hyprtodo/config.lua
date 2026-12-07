-- HyprTodo user configuration
-- This file is loaded on every launch. It is safe to edit while HyprTodo is closed.
-- The Lua environment is sandboxed: filesystem, process, and module APIs are unavailable.

-- Each category becomes a dashboard panel.
-- The id is stable and is used when tasks refer to the category.
-- name is the visible label; icon and color are optional panel decorations.
category("college", { name = "College", icon = "󰂺", color = "#d29922" })
category("clubs", { name = "Clubs", icon = "󰋽", color = "#a371f7" })
category("today", { name = "Today", icon = "󰃭", color = "#58a6ff" })
category("general", { name = "General", icon = "󰇰", color = "#8b949e" })

-- Number of category columns shown in the dashboard. Allowed range: 1-6.
columns(2)

preferences({
    -- Hyprland workspace name used when associating new tasks with a workspace.
    workspace = "todo",

    theme = {
        -- Take every colour from the active desktop theme: the nine-colour
        -- palette in ~/.config/hyprtodo/theme.json, which theme-switch rewrites
        -- on every `just theme <name>`. An open window repaints when it changes,
        -- so hyprtodo follows the rest of the desktop with no restart.
        --
        -- The colours below used to pin the GitHub-style palette here. They are
        -- commented out rather than deleted because this file is the last layer
        -- and still wins over the palette, so leaving even one of them set would
        -- make the toggle look broken. Put one back to override just that colour.
        --
        -- The toggle is also in Settings -> Appearance ("Follow system theme"),
        -- which is the normal way to turn it off; this file beats that switch,
        -- so delete this line rather than fighting the UI.
        follow_system = true,

        -- background = "#0d1117",
        -- panel_bg = "#161b22",
        -- foreground = "#c9d1d9",
        -- muted = "#8b949e",
        -- accent = "#58a6ff",
        -- border = "#30363d",

        -- control_bg, control_hover, control_border and control_primary were
        -- also set here. Nothing in the app reads those four keys -- grep the
        -- source -- so they were dropped rather than commented out.
    },

    -- These are the configurable keybinding values currently exposed by the app.
    keybindings = {
        complete = "c",
        edit = "e",
        undo = "u",
        help = "H",
    },
})
