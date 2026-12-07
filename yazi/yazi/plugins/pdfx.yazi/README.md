# pdfx.yazi

Every `pdfx` operation, from yazi.

Hover or select one or more PDFs and press the keybinding. A two-level menu
appears — a group, then an operation — and anything the operation needs is
asked for one prompt at a time. A blank answer means "use the default", so most
operations are a key, a key, and Enter.

Operations that only read open in `$PAGER`; operations that write a file report
with a notification, because their whole output is one `wrote …` line. The split
is not listed here on purpose — it comes from `pdfx ops --json` (`reads`, and
`writes_when` naming the flags that turn a listing into a write), so `toc` and
`meta` page their output until you pass `--set`. A hand-written list in this
file is how `toc`, `attachments` and `meta` ended up truncated into a toast.

If an operation refuses because the output already exists, the plugin asks
whether to overwrite and retries.

With several files selected, `merge` and `from` take them all at once and
everything else runs once per file.

## This file does not contain the menu

`pdfx ops --json` prints the operation table — names, groups, labels, menu keys
and which options to prompt for — and the plugin renders whatever it gets. Add
an operation to `~/.local/bin/pdfx` and it appears here with no Lua change, and
the menu can never offer something the backend does not implement.

## Keys

| Key | What |
|-----|------|
| `<C-p>` | the menu |
| `<C-p>` then `i i` | info — pages, size, encryption, permissions, whether it has a text layer |
| `<C-p>` then `v 1` | turn the selected files into PDFs |
| `<C-p>` then `v 2` | turn this PDF into something else |

Direct forms, for a keymap of your own:

```toml
[[mgr.prepend_keymap]]
on   = [ "<C-p>", "x" ]
run  = "plugin pdfx -- info"
desc = "PDF info"
```

`plugin pdfx -- to:png` skips both menus and the format picker.

## Requires

`~/.local/bin/pdfx`, which needs PyMuPDF. Everything else it uses (ghostscript,
mutool, pdfjam, poppler, LibreOffice, pandoc, ocrmypdf) is optional; a missing
one disables only the operations that need it and `pdfx help` says which are
absent.
