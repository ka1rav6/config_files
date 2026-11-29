-- Oil: edit the filesystem like a buffer. Rename = edit the line, delete =
-- dd, create = type a new line (end it in / for a directory), move = dd then
-- p in another directory. Nothing touches disk until you :w.
--
-- LazyVim's own explorer (<leader>e) is left alone; Oil is for "jump to the
-- folder this file is in and do something" (-), which is what it is best at.

-- Winbar: show the directory being edited (with ~ for $HOME).
function _G.oil_winbar()
    local bufnr = vim.api.nvim_win_get_buf(vim.g.statusline_winid)
    local dir = require("oil").get_current_dir(bufnr)
    if dir then
        return " " .. vim.fn.fnamemodify(dir, ":~")
    end
    -- Non-local adapters (ssh://, s3://) have no local dir; show the buffer name.
    return " " .. vim.api.nvim_buf_get_name(0)
end

local detail = false

return {
    {
        "stevearc/oil.nvim",
        ---@module 'oil'
        ---@type oil.SetupOpts
        opts = {
            default_file_explorer = true, -- `nvim .` / `:e some/dir/` open Oil
            columns = { "icon" },
            win_options = {
                winbar = "%!v:lua.oil_winbar()",
                -- room for oil-git-status's two columns (index + working tree)
                signcolumn = "yes:2",
                -- LazyVim's custom statuscolumn draws one sign per line, which
                -- drops oil-git-status's second (working-tree) column. Use the
                -- native gutter in Oil windows.
                statuscolumn = "",
            },
            -- dd'd files go to the freedesktop trash (~/.local/share/Trash),
            -- so a bad :w is recoverable. g\ shows the trash.
            delete_to_trash = true,
            -- Don't ask for confirmation on plain creates/renames; deletes,
            -- moves and copies still get the confirm popup.
            skip_confirm_for_simple_edits = true,
            -- Pick up files created outside Neovim (a build, git checkout...).
            watch_for_changes = true,
            lsp_file_methods = {
                -- Renaming a file asks the LSP to fix imports; save the buffers
                -- it touched as long as you had no unsaved edits in them.
                autosave_changes = "unmodified",
            },
            constrain_cursor = "name",
            view_options = {
                show_hidden = true, -- dotfiles visible; g. toggles
                natural_order = true, -- file2 before file10
                is_always_hidden = function(name)
                    return name == ".." or name == ".git"
                end,
            },
            keymaps = {
                -- Oil's defaults put splits/refresh on <C-h>/<C-l>/<C-s>, which
                -- clobbers LazyVim's window navigation and save inside Oil.
                ["<C-h>"] = false,
                ["<C-l>"] = false,
                ["<C-s>"] = false,
                ["<C-v>"] = { "actions.select", opts = { vertical = true }, desc = "Open in vertical split" },
                ["<C-x>"] = { "actions.select", opts = { horizontal = true }, desc = "Open in horizontal split" },
                ["gR"] = { "actions.refresh", mode = "n", desc = "Refresh listing" },
                ["q"] = { "actions.close", mode = "n" },
                ["gy"] = { "actions.yank_entry", mode = "n", desc = "Yank full path" },
                ["gd"] = {
                    desc = "Toggle detail view (perms, size, mtime)",
                    callback = function()
                        detail = not detail
                        if detail then
                            require("oil").set_columns({ "icon", "permissions", "size", "mtime" })
                        else
                            require("oil").set_columns({ "icon" })
                        end
                    end,
                },
            },
            float = {
                padding = 4,
                max_width = 0.7,
                max_height = 0.8,
                border = "rounded",
            },
            confirmation = { border = "rounded" },
            progress = { border = "rounded" },
            keymaps_help = { border = "rounded" },
        },
        keys = {
            { "-", "<Cmd>Oil<CR>", desc = "Oil: open parent directory" },
            {
                "<leader>-",
                function()
                    require("oil").toggle_float()
                end,
                desc = "Oil: floating (parent directory)",
            },
            {
                "<leader>_",
                function()
                    require("oil").open(vim.fn.getcwd())
                end,
                desc = "Oil: project root (cwd)",
            },
        },
        dependencies = { { "nvim-mini/mini.icons", opts = {} } },
        -- Must not be lazy-loaded, or `nvim .` opens netrw instead of Oil.
        lazy = false,
    },

    -- Git status markers next to each file in Oil (like `git status -s`).
    {
        "refractalize/oil-git-status.nvim",
        dependencies = { "stevearc/oil.nvim" },
        opts = {
            show_ignored = true,
        },
    },
}
