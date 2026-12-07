-- mochi.nvim: reactive UI toolkit. A Rust layout engine draws elements with
-- CSS-like props into a buffer; signals re-render only what changed.
--
-- lazy.nvim runs the plugin's own build.lua, which downloads the prebuilt
-- engine for this release (or falls back to `cargo build --release`).
-- `:checkhealth mochi` reports whether the engine is actually there.
--
-- Loaded for the start screen in lua/ui/dashboard.lua, which needs it before
-- any file is opened -- hence `lazy = false` rather than a `cmd` trigger.
return {
    {
        "kawre/mochi.nvim",
        version = "*",
        lazy = false,
        priority = 1000,
    },
}
