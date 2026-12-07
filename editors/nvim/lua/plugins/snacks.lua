-- The start screen is lua/ui/dashboard.lua (mochi.nvim) now, so snacks'
-- own dashboard is off. Everything else snacks provides -- the picker, the
-- explorer, lazygit, the terminal, notifier, scope, statuscolumn -- is
-- untouched.
--
-- To go back: delete this file (or flip `enabled` to true) and remove
-- plugin/dashboard.lua, which is what opens the mochi one on startup.
-- lua/plugins/dashboard.lua holds the old snacks dashboard config and takes
-- effect again as soon as this is reverted.
return {
    {
        "folke/snacks.nvim",
        opts = {
            dashboard = { enabled = false },
        },
    },
}
