-- =============================================================================
-- The start screen, built with mochi.nvim.
-- =============================================================================
-- Replaces snacks.dashboard (turned off in lua/plugins/snacks.lua). Opened by
-- :Dashboard, or on startup by plugin/dashboard.lua when nvim starts with
-- nothing to edit.
--
-- WHAT IS ON IT
--   A gradient "nvim" banner, a context line (project, branch, plugin count
--   and startup time, counting up), then four cards: recent files on keys
--   1-5, actions on letters, zoxide's top directories, and the git state of
--   the cwd. A muted system line at the foot.
--
-- STYLE
--   "Bold" from mochi's design guide: filled surfaces, a single accent, one
--   entrance. Note that filled cards paint over the terminal's transparency
--   (tokyonight runs with `transparent = true` here), which is the trade-off
--   of this style -- `Native` is the one that leaves the background alone.
--
-- COLORS
--   Mochi.util.theme mixes everything from the live colorscheme and redefines
--   it on ColorScheme, so this follows theme-switch the same way
--   lua/config/theme.lua does. No hardcoded hex anywhere.
-- =============================================================================

local M = {}

-- Written by code point so they survive being copied around.
local I = {
    folder = vim.fn.nr2char(0xf07b),
    branch = vim.fn.nr2char(0xf126),
    file = vim.fn.nr2char(0xf15b),
    bolt = vim.fn.nr2char(0xf0e7),
    rocket = vim.fn.nr2char(0xf135),
    term = vim.fn.nr2char(0xf120),
    bar = "▎",
    chev = "›",
    dot = "●",
    check = "✓",
    up = "↑",
    down = "↓",
    sep = "·",
}

local BANNER = {
    "███╗   ██╗██╗   ██╗██╗███╗   ███╗",
    "████╗  ██║██║   ██║██║████╗ ████║",
    "██╔██╗ ██║██║   ██║██║██╔████╔██║",
    "██║╚██╗██║╚██╗ ██╔╝██║██║╚██╔╝██║",
    "██║ ╚████║ ╚████╔╝ ██║██║ ╚═╝ ██║",
    "╚═╝  ╚═══╝  ╚═══╝  ╚═╝╚═╝     ╚═╝",
}

-- Content width of the centred column, and the height each card row needs.
local COLUMN = 84
local ROW1_HEIGHT = 8 -- header + 7 rows
local ROW2_HEIGHT = 5 -- header + 4 rows
-- Below this many usable rows the six-line banner is swapped for a one-liner,
-- which is what keeps the screen inside 80x24.
local BANNER_MIN_ROWS = 26

-- -----------------------------------------------------------------------------
-- Data
-- -----------------------------------------------------------------------------

--- Up to `limit` readable files from the oldfiles list, skipping anything
--- under the plugin directories (every :checkhealth and lazy-lock read shows
--- up there otherwise).
---@param limit integer
---@return string[]
local function recent_files(limit)
    local skip = {
        vim.fn.stdpath("data"),
        vim.fn.stdpath("state"),
        vim.fn.stdpath("cache"),
    }
    local out = {}
    for _, path in ipairs(vim.v.oldfiles or {}) do
        local ignored = false
        for _, dir in ipairs(skip) do
            if vim.startswith(path, dir) then
                ignored = true
                break
            end
        end
        if not ignored and vim.fn.filereadable(path) == 1 then
            out[#out + 1] = path
            if #out >= limit then
                break
            end
        end
    end
    return out
end

--- The git roots above the recent files, nearest first. The fallback for
--- `projects` when zoxide is not on PATH.
---@param limit integer
---@return string[]
local function recent_roots(limit)
    local seen, out = {}, {}
    local home = vim.fn.expand("~")
    for _, path in ipairs(recent_files(60)) do
        local git = vim.fs.find(".git", { path = vim.fs.dirname(path), upward = true, limit = 1 })[1]
        local root = git and vim.fs.dirname(git)
        if root and root ~= home and not seen[root] then
            seen[root] = true
            out[#out + 1] = root
            if #out >= limit then
                break
            end
        end
    end
    return out
end

--- `## main...origin/main [ahead 2]` plus one line per changed file, as
--- `git status --porcelain=v1 --branch` prints it.
---@param stdout string
local function parse_status(stdout)
    local st = { staged = 0, modified = 0, untracked = 0, conflicts = 0, ahead = 0, behind = 0 }
    for _, line in ipairs(vim.split(stdout, "\n", { plain = true })) do
        if vim.startswith(line, "## ") then
            -- Three shapes, and the plain one must be matched last: a fresh
            -- repository reads "## No commits yet on master", which the
            -- general pattern below would read as the branch "No".
            local fresh = line:match("^## No commits yet on (%S+)")
            if fresh then
                st.branch = fresh
            elseif line:match("^## HEAD") then
                st.branch = "detached"
            else
                -- Stop at the first ".", so "main...origin/main" is "main".
                st.branch = line:match("^## ([^%.%s]+)")
            end
            st.ahead = tonumber(line:match("ahead (%d+)")) or 0
            st.behind = tonumber(line:match("behind (%d+)")) or 0
        elseif #line >= 3 then
            local x, y = line:sub(1, 1), line:sub(2, 2)
            if x == "?" then
                st.untracked = st.untracked + 1
            elseif x == "U" or y == "U" or (x == "A" and y == "A") or (x == "D" and y == "D") then
                st.conflicts = st.conflicts + 1
            else
                -- A file can be both: staged hunks and newer edits on top.
                if x ~= " " then
                    st.staged = st.staged + 1
                end
                if y ~= " " then
                    st.modified = st.modified + 1
                end
            end
        end
    end
    return st
end

---@return string one muted line: distro, kernel, memory, uptime
local function system_line()
    local uname = vim.uv.os_uname()
    local parts = {}

    local f = io.open("/etc/os-release", "r")
    if f then
        local pretty = f:read("a"):match('PRETTY_NAME="([^"]+)"')
        f:close()
        if pretty then
            parts[#parts + 1] = pretty
        end
    end
    parts[#parts + 1] = uname.sysname .. " " .. uname.release

    local total = vim.uv.get_total_memory()
    if total and total > 0 then
        local used = total - (vim.uv.get_free_memory() or 0)
        parts[#parts + 1] = ("%.1f/%.0f GiB"):format(used / 2 ^ 30, total / 2 ^ 30)
    end

    local up = math.floor((vim.uv.uptime() or 0) / 60)
    parts[#parts + 1] = up >= 60 and ("up %dh %dm"):format(up / 60, up % 60) or ("up %dm"):format(up)

    return table.concat(parts, "  " .. I.sep .. "  ")
end

-- -----------------------------------------------------------------------------
-- The screen
-- -----------------------------------------------------------------------------

--- Open the dashboard. Returns the window, so a caller can close it.
function M.open()
    local m = require("mochi")

    -- Mochi<name>.<role> for the shared roles with our accent, plus these.
    -- Redefined on ColorScheme by theme(), so a theme switch repaints it.
    local p = Mochi.util.theme("Dash", function(pal)
        local groups = {
            Card = { bg = pal.surface },
            CardTitle = { fg = pal.accent, bg = pal.surface, bold = true },
            CardLabel = { fg = pal.muted, bg = pal.surface },
            CardText = { fg = pal.text, bg = pal.surface },
            CardFaint = { fg = pal.faint, bg = pal.surface },
            -- The hovered row: raised across its full width, accent bar at
            -- the left edge, the key turning into a filled chip.
            Row = { bg = pal.raised },
            RowText = { fg = pal.text, bg = pal.raised, bold = true },
            RowBar = { fg = pal.accent, bg = pal.raised },
            RowHint = { fg = pal.muted, bg = pal.raised },
            Chip = { fg = pal.base, bg = pal.accent, bold = true },
            Key = { fg = pal.accent, bg = pal.surface },
            Num = { fg = pal.text, bold = true },
            Unit = { fg = pal.muted },
            Ok = { fg = pal.ok, bg = pal.surface },
            Warn = { fg = pal.warn, bg = pal.surface },
            Err = { fg = pal.err, bg = pal.surface },
            Info = { fg = pal.info, bg = pal.surface },
        }
        -- The banner, blended from the accent at the top to the ok colour at
        -- the bottom: one group per line.
        for i = 1, #BANNER do
            groups["Grad" .. i] = {
                fg = Mochi.util.blend(pal.ok, pal.accent, (i - 1) / (#BANNER - 1)),
                bold = true,
            }
        end
        return groups
    end)

    local win = Mochi.window({
        position = "float",
        width = 0,
        height = 0,
        border = "none",
        minimal = true,
        enter = true,
        backdrop = false,
    })
    -- snap: the cursor sits on buttons only, so headings and hints are
    -- skipped and <CR> presses whatever it is on.
    local view = Mochi.view(win, { hide_cursor = true, snap = true })

    local jobs = {}

    local closed = false
    local function close()
        if closed then
            return
        end
        closed = true
        -- Kill the git/zoxide jobs here rather than in m.on_cleanup: open()
        -- runs outside any reactive owner, so on_cleanup would have nothing
        -- to attach to.
        for _, job in ipairs(jobs) do
            pcall(function()
                job:kill(15)
            end)
        end
        view:destroy()
        win:close()
    end
    -- Catches :q and :close as well as the mapping below.
    win:on("WinClosed", close, { win = true })

    --- Shut the dashboard, then do the thing. Pickers and :edit must not run
    --- with the dashboard's own buffer still current.
    ---@param fn function
    local function act(fn)
        return function()
            close()
            vim.schedule(fn)
        end
    end

    -- --- git, asynchronously ------------------------------------------------
    local git = m.signal(nil) ---@type table|nil
    local git_loading = m.signal(true)
    local subject = m.signal(nil) ---@type string|nil

    local function spawn(cmd, on_done)
        local ok, job = pcall(vim.system, cmd, { text = true }, vim.schedule_wrap(on_done))
        if ok then
            jobs[#jobs + 1] = job
        else
            on_done({ code = 1 })
        end
    end

    spawn({ "git", "status", "--porcelain=v1", "--branch" }, function(res)
        git(res.code == 0 and parse_status(res.stdout or "") or nil)
        git_loading(false)
    end)
    spawn({ "git", "log", "-1", "--format=%s" }, function(res)
        if res.code == 0 then
            subject(vim.trim(res.stdout or ""))
        end
    end)

    -- --- projects, asynchronously -------------------------------------------
    -- zoxide is this config's `cd` (see ~/.zshrc), so its ranking is a better
    -- "projects" list than anything nvim knows. Falls back to the git roots
    -- above the recent files when zoxide is not installed.
    local projects = m.signal({})
    local home = vim.fn.expand("~")
    spawn({ "zoxide", "query", "-l" }, function(res)
        local out = {}
        if res.code == 0 then
            local cwd = vim.uv.cwd()
            for _, dir in ipairs(vim.split(res.stdout or "", "\n", { plain = true })) do
                if dir ~= "" and dir ~= home and dir ~= cwd and vim.fn.isdirectory(dir) == 1 then
                    out[#out + 1] = dir
                    if #out >= 4 then
                        break
                    end
                end
            end
        end
        projects(#out > 0 and out or recent_roots(4))
    end)

    -- --- pieces -------------------------------------------------------------

    local function shorten(path)
        return (path:gsub("^" .. vim.pesc(home), "~"))
    end

    --- A row that opens something: raised and labelled while hovered.
    --- `text` is what the row is (kept whole), `sub` the context after it
    --- (truncated first, since it is the part you can lose).
    ---@param opts { text: string|fun():string, sub?: string, key?: string, hint?: string, icon?: string, run: function }
    local function Row(opts)
        local hovered = m.signal(false)
        if opts.key then
            win:map("n", opts.key, opts.run)
        end
        return m.button({
            width = "full",
            on_press = opts.run,
            on_hover = hovered,
            style = function()
                return hovered() and "MochiDash.Row" or "MochiDash.Card"
            end,
            m.flex({
                m.inline({
                    function()
                        return hovered() and I.bar or " "
                    end,
                    style = function()
                        return hovered() and "MochiDash.RowBar" or nil
                    end,
                }),
                m.inline((opts.icon or I.file) .. " ", function()
                    return hovered() and "MochiDash.RowBar" or "MochiDash.CardFaint"
                end),
                -- The name keeps its width; nowrap stops it wrapping the row
                -- in two.
                m.block({
                    opts.text,
                    white_space = "nowrap",
                    overflow_x = "hidden",
                    text_overflow = "…",
                    style = function()
                        return hovered() and "MochiDash.RowText" or "MochiDash.CardText"
                    end,
                }),
                -- grow+basis gives the context whatever the row has left, so
                -- it is the part that loses characters, not the name.
                m.block({
                    opts.sub and ("  " .. opts.sub) or "",
                    grow = 1,
                    basis = 0,
                    white_space = "nowrap",
                    overflow_x = "hidden",
                    text_overflow = "…",
                    style = function()
                        return hovered() and "MochiDash.RowHint" or "MochiDash.CardFaint"
                    end,
                }),
                m.inline(function()
                    return hovered() and (" " .. I.chev .. " " .. (opts.hint or "open") .. " ") or ""
                end, "MochiDash.RowHint"),
                -- The key is plain text until the row is hovered, so filled
                -- chips on neighbouring rows never run together into a bar.
                m.inline({
                    opts.key and (" " .. opts.key .. " ") or "",
                    style = function()
                        return hovered() and "MochiDash.Chip" or "MochiDash.Key"
                    end,
                }),
            }),
        })
    end

    --- A filled card: a header row, then whatever it is given.
    ---@param opts { icon: string, title: string, right?: any, height: integer, children: any }
    local function Card(opts)
        return m.block({
            style = "MochiDash.Card",
            height = opts.height,
            padding = { 0, 1 },
            min_width = 0,
            overflow_x = "hidden",
            overflow_y = "hidden",
            m.flex({
                justify = "between",
                m.inline(opts.icon .. "  " .. opts.title, "MochiDash.CardTitle"),
                m.inline(opts.right or "", "MochiDash.CardLabel"),
            }),
            opts.children,
        })
    end

    --- One muted line in a card that has nothing to show. No top padding, so
    --- it sits on the same row as the first row of the card beside it.
    local function Empty(text)
        return m.block({ text, style = "MochiDash.CardFaint" })
    end

    -- --- the banner ---------------------------------------------------------
    -- One centring flex per line, around an m.inline. A block child fills the
    -- row whatever width it is given, so `justify = "center"` has nothing
    -- left to move and the banner comes out flush left; an inline child
    -- keeps its own width and does centre.
    local banner_lines = {}
    for i, line in ipairs(BANNER) do
        banner_lines[i] = m.flex({
            justify = "center",
            width = "full",
            m.inline(line, "MochiDash.Grad" .. i),
        })
    end

    local banner = m.show(function()
        return view:rows() >= BANNER_MIN_ROWS
    end, m.block({
        banner_lines,
        padding_bottom = 1,
    }), m.flex({
        -- The one-line stand-in for a short window.
        justify = "center",
        width = "full",
        padding_bottom = 1,
        m.inline(I.rocket .. "  n v i m", "MochiDash.Grad1"),
    }))

    -- --- the context line ---------------------------------------------------
    -- lazy's startuptime is still 0 during VimEnter, so read the stats a
    -- moment later and let the numbers run up to them.
    local Context = m.component(function()
        local plugins = m.animated(0, { duration = 700, easing = "out_cubic" })
        local ms = m.animated(0, { duration = 700, easing = "out_cubic" })

        vim.defer_fn(function()
            local ok, lazy = pcall(require, "lazy")
            if ok then
                local stats = lazy.stats()
                plugins(stats.loaded or 0)
                ms(math.floor((stats.startuptime or 0) + 0.5))
            end
        end, 150)

        local cwd = vim.fn.fnamemodify(vim.uv.cwd() or "", ":t")

        return m.flex({
            justify = "between",
            padding_bottom = 1,
            m.inline({
                m.inline(I.folder .. "  ", "MochiDash.Accent"),
                m.inline(cwd ~= "" and cwd or "no project", "MochiStrong"),
                m.inline(function()
                    local st = git()
                    return st and st.branch and ("   " .. I.branch .. "  " .. st.branch) or ""
                end, "MochiMuted"),
            }),
            m.inline({
                white_space = "nowrap",
                m.inline(I.bolt .. " ", "MochiDash.Accent"),
                m.inline(function()
                    return tostring(math.floor(plugins() + 0.5))
                end, "MochiDash.Num"),
                m.inline(" plugins in ", "MochiDash.Unit"),
                m.inline(function()
                    return tostring(math.floor(ms() + 0.5))
                end, "MochiDash.Num"),
                m.inline("ms", "MochiDash.Unit"),
            }),
        })
    end)

    -- --- recent files -------------------------------------------------------
    local files = recent_files(7)
    local recent_rows = {}
    for i, path in ipairs(files) do
        -- pathshorten turns ~/college/sem3/tries_os/endsem into ~/c/s/t/endsem:
        -- it keeps the leaf directory, which is what tells two rows apart,
        -- and the name beside it is never cut.
        local dir = vim.fn.pathshorten(shorten(vim.fs.dirname(path)))
        recent_rows[i] = Row({
            text = vim.fs.basename(path),
            sub = dir ~= "." and dir or nil,
            key = i <= 9 and tostring(i) or nil,
            icon = I.file,
            run = act(function()
                vim.cmd.edit(vim.fn.fnameescape(path))
            end),
        })
    end

    local recent_card = Card({
        icon = I.file,
        title = "Recent",
        right = #files > 0 and ("1-" .. math.min(#files, 9)) or nil,
        height = ROW1_HEIGHT,
        children = #recent_rows > 0 and recent_rows or Empty("no files yet"),
    })

    -- --- actions ------------------------------------------------------------
    local actions = {
        {
            key = "f",
            label = "Find file",
            run = function()
                Snacks.picker.files()
            end,
        },
        {
            key = "g",
            label = "Find text",
            run = function()
                Snacks.picker.grep()
            end,
        },
        {
            key = "r",
            label = "Recent files",
            run = function()
                Snacks.picker.recent()
            end,
        },
        {
            key = "s",
            label = "Restore session",
            run = function()
                require("persistence").load()
            end,
        },
        {
            key = "e",
            label = "File browser",
            run = function()
                vim.cmd.Oil()
            end,
        },
        {
            key = "n",
            label = "New file",
            run = function()
                vim.cmd("enew | startinsert")
            end,
        },
        {
            key = "L",
            label = "Lazy",
            run = function()
                vim.cmd.Lazy()
            end,
        },
    }

    local action_rows = {}
    for i, a in ipairs(actions) do
        action_rows[i] = Row({
            text = a.label,
            key = a.key,
            icon = I.chev,
            hint = "run",
            run = act(a.run),
        })
    end

    local actions_card = Card({
        icon = I.bolt,
        title = "Actions",
        height = ROW1_HEIGHT,
        children = action_rows,
    })

    -- --- projects -----------------------------------------------------------
    local projects_card = Card({
        icon = I.folder,
        title = "Projects",
        height = ROW2_HEIGHT,
        children = m.block(function()
            local dirs = projects()
            if #dirs == 0 then
                return Empty("nothing in zoxide yet")
            end
            local rows = {}
            for i, dir in ipairs(dirs) do
                rows[i] = Row({
                    text = shorten(dir),
                    icon = I.folder,
                    hint = "cd",
                    run = act(function()
                        vim.cmd.cd(vim.fn.fnameescape(dir))
                        M.open()
                    end),
                })
            end
            return rows
        end),
    })

    -- --- git ----------------------------------------------------------------
    local git_card = Card({
        icon = I.branch,
        title = "Git",
        right = function()
            local st = git()
            if not st then
                return ""
            end
            local out = {}
            if st.ahead > 0 then
                out[#out + 1] = I.up .. st.ahead
            end
            if st.behind > 0 then
                out[#out + 1] = I.down .. st.behind
            end
            return table.concat(out, " ")
        end,
        height = ROW2_HEIGHT,
        children = m.show(git_loading, m.flex({
            m.loader({ name = "dots", style = "MochiDash.CardLabel" }),
            m.inline(" reading the index", "MochiDash.CardFaint"),
        }), m.block(function()
            local st = git()
            if not st then
                return Empty("not a git repository")
            end
            local rows = {}
            local function state(n, label, hl)
                if n > 0 then
                    rows[#rows + 1] = m.flex({
                        m.inline(I.dot .. " ", hl),
                        m.inline(tostring(n) .. " ", "MochiDash.CardText"),
                        m.inline(label, "MochiDash.CardLabel"),
                    })
                end
            end
            state(st.conflicts, "conflicted", "MochiDash.Err")
            state(st.staged, "staged", "MochiDash.Ok")
            state(st.modified, "modified", "MochiDash.Warn")
            state(st.untracked, "untracked", "MochiDash.Info")
            if #rows == 0 then
                rows[1] = m.flex({
                    m.inline(I.check .. " ", "MochiDash.Ok"),
                    m.inline("clean", "MochiDash.CardText"),
                })
            end
            rows[#rows + 1] = m.block({
                function()
                    return subject() and (I.sep .. " " .. subject()) or ""
                end,
                white_space = "nowrap",
                overflow_x = "hidden",
                text_overflow = "…",
                style = "MochiDash.CardFaint",
            })
            return rows
        end)),
    })

    -- --- the column ---------------------------------------------------------
    view:render(m.flex({
        direction = "column",
        justify = "center",
        align = "center",
        height = function()
            return view:rows()
        end,
        m.block({
            width = function()
                return math.min(COLUMN, view:columns() - 4)
            end,
            min_width = 0,
            banner,
            Context(),
            m.grid({
                columns = { "1fr", "1fr" },
                gap = { 0, 2 },
                recent_card,
                actions_card,
            }),
            m.grid({
                columns = { "1fr", "1fr" },
                gap = { 0, 2 },
                padding_top = 1,
                projects_card,
                git_card,
            }),
            m.block({
                system_line(),
                style = "MochiFaint",
                padding_top = 1,
                white_space = "nowrap",
                overflow_x = "hidden",
                text_overflow = "…",
            }),
        }),
    }))

    win:map("n", "q", close)
    -- q closes the dashboard, as in every plugin; quitting nvim gets Q.
    win:map("n", "Q", function()
        vim.cmd("qa")
    end)

    return win
end

return M
