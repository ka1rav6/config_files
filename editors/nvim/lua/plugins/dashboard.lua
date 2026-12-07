-- =============================================================================
-- snacks.dashboard -- the start screen.
-- =============================================================================
-- LazyVim already enables snacks' dashboard, so this file only overrides it.
-- The pieces that are not stock:
--
--   GRADIENT HEADER
--     The ASCII banner is rendered one line at a time, each with its own
--     highlight group, interpolating between the colours of `String` and
--     `Function`. Those are read from the live colorscheme, which means the
--     banner follows theme-switch (lua/config/theme.lua overrides `green`,
--     and `String` is green in tokyonight) without knowing anything about it.
--     No hardcoded hex, nothing to update when the palette changes.
--
--   TWO PANES
--     Left is identity + actions, right is context (what you were doing, where
--     you were doing it, and what git thinks of it). `pane_gap` is the gutter.
--
--   fastfetch
--     Cached by snacks for `ttl` seconds, so it does not fork on every start.
--     `--logo none` because the ASCII banner is already the logo, and the
--     explicit `--structure` keeps every line under the 60-column pane.
-- =============================================================================

-- Swap this for any other ANSI-Shadow / figlet output; the gradient adapts to
-- however many lines it has.
local banner = [[
██╗  ██╗ █████╗ ██╗██████╗  █████╗ ██╗   ██╗
██║ ██╔╝██╔══██╗██║██╔══██╗██╔══██╗██║   ██║
█████╔╝ ███████║██║██████╔╝███████║██║   ██║
██╔═██╗ ██╔══██║██║██╔══██╗██╔══██║╚██╗ ██╔╝
██║  ██╗██║  ██║██║██║  ██║██║  ██║ ╚████╔╝
╚═╝  ╚═╝╚═╝  ╚═╝╚═╝╚═╝  ╚═╝╚═╝  ╚═╝  ╚═══╝ ]]

local GRADIENT_FROM = "Function" -- top line  (blue in tokyonight)
local GRADIENT_TO = "String" -- bottom line (house accent a1)
local HL = "DashboardGradient"

--- Foreground of a highlight group as {r, g, b}, following links.
---@param group string
---@param fallback integer[]
---@return integer[]
local function fg(group, fallback)
    local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = group, link = false })
    if not ok or type(hl) ~= "table" or type(hl.fg) ~= "number" then
        return fallback
    end
    local n = hl.fg
    return { math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256 }
end

--- Define HL1..HLn, blending GRADIENT_FROM into GRADIENT_TO.
---@param n integer number of lines in the banner
local function gradient(n)
    local a = fg(GRADIENT_FROM, { 122, 162, 247 })
    local b = fg(GRADIENT_TO, { 158, 206, 106 })
    for i = 1, n do
        -- A single-line banner has no slope to walk; t = 0 keeps it at `from`
        -- instead of dividing by zero.
        local t = n > 1 and (i - 1) / (n - 1) or 0
        vim.api.nvim_set_hl(0, HL .. i, {
            fg = string.format(
                "#%02x%02x%02x",
                math.floor(a[1] + (b[1] - a[1]) * t + 0.5),
                math.floor(a[2] + (b[2] - a[2]) * t + 0.5),
                math.floor(a[3] + (b[3] - a[3]) * t + 0.5)
            ),
            bold = true,
        })
    end
end

--- The banner, as one dashboard section per line, each with its own highlight.
--- A function, not a table: the groups have to be rebuilt against whatever
--- colorscheme is active when the dashboard is actually drawn.
---
--- One item per line rather than one item holding six newline-separated texts.
--- snacks splits a text on "\n" and keeps filling the *current* row, so six
--- texts each ending in a newline share rows pairwise -- and a row holding one
--- text is centred down a different code path than a row holding two, which
--- left the first line of the banner offset from the rest. One line per item
--- means every row is built the same way.
---
--- `align` is one of the properties snacks inherits from a parent item, so
--- setting it once on the container covers every line.
local function header()
    local lines = vim.split(banner, "\n", { plain = true })
    gradient(#lines)

    -- Lines are centred individually, so pad them all to the widest one to
    -- keep the block rectangular. strwidth, not #, because these are
    -- multi-byte box-drawing glyphs.
    local width = 0
    for _, line in ipairs(lines) do
        width = math.max(width, vim.api.nvim_strwidth(line))
    end

    local out = { align = "center" }
    for i, line in ipairs(lines) do
        local pad = string.rep(" ", width - vim.api.nvim_strwidth(line))
        out[i] = {
            text = { { line .. pad, hl = HL .. i } },
            -- Padding belongs on the last line: the container itself draws no
            -- row, so padding set there would be dropped.
            padding = i == #lines and 1 or nil,
        }
    end
    return out
end

return {
    {
        "folke/snacks.nvim",
        opts = {
            dashboard = {
                width = 60,
                pane_gap = 6,

                preset = {
                    -- stylua: ignore
                    keys = {
                        { icon = " ", key = "f", desc = "Find File",       action = ":lua Snacks.dashboard.pick('files')" },
                        { icon = " ", key = "g", desc = "Find Text",       action = ":lua Snacks.dashboard.pick('live_grep')" },
                        { icon = " ", key = "r", desc = "Recent Files",    action = ":lua Snacks.dashboard.pick('oldfiles')" },
                        { icon = " ", key = "s", desc = "Restore Session", section = "session" },
                        { icon = " ", key = "-", desc = "File Browser",    action = ":Oil" },
                        { icon = " ", key = "n", desc = "New File",        action = ":ene | startinsert" },
                        { icon = "󰊢 ", key = "G", desc = "Lazygit",         action = function() Snacks.lazygit() end },
                        { icon = " ", key = "c", desc = "Config",          action = ":lua Snacks.dashboard.pick('files', { cwd = vim.fn.stdpath('config') })" },
                        { icon = "󰒲 ", key = "L", desc = "Lazy",            action = ":Lazy" },
                        { icon = " ", key = "q", desc = "Quit",            action = ":qa" },
                    },
                },

                sections = {
                    header,
                    {
                        -- Date and nvim version, dimmed, under the banner.
                        align = "center",
                        padding = 1,
                        text = {
                            {
                                -- Not tostring(vim.version()): on a release
                                -- build that prints "0.12.2+v0.12.2".
                                ("%s  ·  nvim %d.%d.%d"):format(
                                    os.date("%A, %d %B"),
                                    vim.version().major,
                                    vim.version().minor,
                                    vim.version().patch
                                ),
                                hl = "SnacksDashboardDesc",
                            },
                        },
                    },
                    { section = "keys", gap = 1, padding = 1 },
                    { section = "startup" },

                    {
                        pane = 2,
                        section = "terminal",
                        cmd = "fastfetch --logo none --structure "
                            .. "OS:Kernel:WM:Shell:Terminal:CPU:Memory:Uptime",
                        height = 9,
                        padding = 1,
                        ttl = 60,
                        indent = 2,
                    },
                    {
                        pane = 2,
                        icon = " ",
                        title = "Recent Files",
                        section = "recent_files",
                        limit = 6,
                        indent = 2,
                        padding = 1,
                    },
                    {
                        pane = 2,
                        icon = " ",
                        title = "Projects",
                        section = "projects",
                        limit = 5,
                        indent = 2,
                        padding = 1,
                    },
                    {
                        pane = 2,
                        icon = " ",
                        title = "Git Status",
                        section = "terminal",
                        -- Snacks.git.get_root() is nil outside a repository, in
                        -- which case `git status` would print an error into the
                        -- pane. Hide the whole section instead.
                        enabled = function()
                            return Snacks.git.get_root() ~= nil
                        end,
                        cmd = "git --no-pager status --short --branch --renames",
                        height = 6,
                        ttl = 0, -- never cached: it is stale the moment you edit
                        indent = 3,
                        padding = 1,
                    },
                },
            },
        },
    },
}
