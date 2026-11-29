-- Shows the keys you press in a floating window (bottom-right), handy for
-- demos / recordings. Off by default; toggle with :Screenkey or <leader>uk.
return {
    "NStefan002/screenkey.nvim",
    cmd = "Screenkey",
    keys = {
        { "<leader>uk", "<Cmd>Screenkey toggle<CR>", desc = "Toggle Screenkey (show keypresses)" },
    },
    opts = {
        clear_after = 3, -- seconds of inactivity before the window clears
    },
}
