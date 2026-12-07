-- Opens lua/ui/dashboard.lua. Neovim sources plugin/ by itself, after
-- lua/config/lazy.lua has loaded the plugins, so mochi is there by now.
--
-- snacks.dashboard used to own this screen; it is turned off in
-- lua/plugins/snacks.lua. Two start screens on VimEnter fight over the
-- buffer, so only one of them may be enabled.

vim.api.nvim_create_user_command("Dashboard", function()
    require("ui.dashboard").open()
end, { desc = "Open the start screen" })

--- True when nvim started on one empty buffer with nothing to edit: no file
--- argument, nothing piped in, no session restored.
local function started_empty()
    if vim.fn.argc() > 0 then
        return false
    end
    local buf = vim.api.nvim_get_current_buf()
    return vim.api.nvim_buf_get_name(buf) == ""
        and vim.bo[buf].buftype == ""
        and not vim.bo[buf].modified
        and vim.api.nvim_buf_line_count(buf) == 1
        and vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == ""
end

local function open_if_empty()
    if started_empty() then
        require("ui.dashboard").open()
    end
end

-- This file is sourced before VimEnter on a normal start; the check after it
-- is for a reload by hand (`:source`), which has missed the event.
if vim.v.vim_did_enter == 1 then
    open_if_empty()
else
    vim.api.nvim_create_autocmd("VimEnter", { once = true, callback = open_if_empty })
end
