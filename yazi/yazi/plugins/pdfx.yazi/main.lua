--- @since 26.8.15
--- pdfx.yazi -- every pdfx operation, from yazi, without leaving the file list.
---
--- Press the keybinding on a hovered or selected PDF and a two-level menu
--- appears: a group (Inspect, Pages, Content, Security, Optimize, Convert) and
--- then an operation. Operations that need values ask for them one prompt at a
--- time; a blank answer means "leave it at the default", so the common case is
--- a key, a key and Enter.
---
---   plugin pdfx                  -- the menu
---   plugin pdfx -- info          -- straight to one operation
---   plugin pdfx -- to:png        -- straight to a conversion
---   plugin pdfx -- from          -- turn the selected files into PDFs
---
--- THE MENU IS NOT WRITTEN DOWN HERE.
--- `pdfx ops --json` prints the operation table -- names, groups, labels, menu
--- keys, and which options to ask about -- and this file renders whatever it
--- gets. Adding an operation to ~/.local/bin/pdfx makes it appear here with no
--- change to this file, and the menu can never offer something the backend
--- does not implement. The one thing hard-coded below is the group order
--- fallback, used only if the JSON cannot be read at all.

local GROUP_KEYS = {
	Inspect = "i",
	Pages = "p",
	Content = "c",
	Security = "s",
	Optimize = "o",
	Convert = "v",
}

local GROUP_HINTS = {
	Inspect = "read it: info, text, search, fonts, forms, bookmarks",
	Pages = "merge, split, rotate, crop, n-up, booklet",
	Content = "watermark, stamp, numbers, redact, forms, metadata",
	Security = "encrypt, decrypt",
	Optimize = "compress, grayscale, repair, OCR",
	Convert = "PDF to anything, anything to PDF",
}

-- Keys handed to a group or operation the tables above do not name, so a new
-- one is still reachable rather than silently absent.
local SPARE = "123456789qwertyuasdfghjklzxcvbnmQWERTYUASDFGHJKLZXCVBNM"

local function info(content, level)
	ya.notify { title = "pdfx", content = content, level = level or "info", timeout = 5 }
end

local selected_or_hovered = ya.sync(function()
	local tab, paths = cx.active, {}
	for _, f in pairs(tab.selected) do
		paths[#paths + 1] = tostring(f.url)
	end
	if #paths == 0 and tab.current.hovered then
		paths[1] = tostring(tab.current.hovered.url)
	end
	return paths
end)

local cwd = ya.sync(function() return tostring(cx.active.current.cwd) end)

local function ext_of(path)
	local base = path:match("[^/]+$") or path
	local e = base:match("^.+%.([^.]+)$")
	return e and e:lower() or ""
end

local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

local function last_lines(s, n)
	local lines, out = {}, {}
	for line in tostring(s):gmatch("[^\r\n]+") do lines[#lines + 1] = line end
	for i = math.max(1, #lines - n + 1), #lines do out[#out + 1] = lines[i] end
	return table.concat(out, "\n")
end

--- Read the operation table from the backend. Returns the decoded table, or
--- nil plus a message that already says what to do about it.
local function load_ops()
	local output, err = Command("pdfx"):arg("ops"):arg("--json"):output()
	if not output then
		return nil, "Could not run pdfx: " .. tostring(err)
			.. "\nIs ~/.local/bin on PATH?"
	end
	if not output.status.success then
		return nil, "pdfx ops failed:\n" .. last_lines(output.stderr, 4)
	end
	local ok, decoded = pcall(ya.json_decode, output.stdout)
	if not ok or type(decoded) ~= "table" or not decoded.ops then
		return nil, "pdfx ops --json returned something unreadable"
	end
	return decoded
end

--- Hand out menu keys, preferring the one the backend suggested.
local function keyer()
	local taken, spare = {}, 1
	return function(preferred)
		if preferred and preferred ~= "" and not taken[preferred] then
			taken[preferred] = true
			return preferred
		end
		while spare <= #SPARE do
			local k = SPARE:sub(spare, spare)
			spare = spare + 1
			if not taken[k] then
				taken[k] = true
				return k
			end
		end
	end
end

local function pick_group(table_)
	local claim, cands = keyer(), {}
	local groups = table_.groups or { "Inspect", "Pages", "Content", "Security", "Optimize", "Convert" }
	for _, g in ipairs(groups) do
		local key = claim(GROUP_KEYS[g])
		if key then
			cands[#cands + 1] = {
				on = key,
				desc = string.format("%-9s %s", g, GROUP_HINTS[g] or ""),
				group = g,
			}
		end
	end
	local idx = ya.which { cands = cands }
	return idx and cands[idx].group or nil
end

local function pick_op(table_, group)
	local claim, cands = keyer(), {}
	for _, op in ipairs(table_.ops) do
		if op.group == group then
			local key = claim(op.key)
			if key then
				local desc = string.format("%-12s %s", op.name, op.label)
				if op.note ~= "" then desc = desc .. "  [" .. op.note .. "]" end
				cands[#cands + 1] = { on = key, desc = desc, op = op }
			end
		end
	end
	if #cands == 0 then
		info("No operations in " .. group, "warn")
		return nil
	end
	local idx = ya.which { cands = cands }
	return idx and cands[idx].op or nil
end

--- `pdfx to` needs a target format, and the formats come from the same JSON.
local function pick_target(table_)
	local claim, cands = keyer(), {}
	-- The ones reached for most, in the order they are reached for; everything
	-- else follows in whatever order the backend listed it.
	local first = { "png", "jpg", "txt", "md", "docx", "svg", "html", "csv",
		"pptx", "epub", "webp", "tiff", "ps", "eps", "odt", "odp" }
	local seen, ordered = {}, {}
	for _, t in ipairs(first) do
		if table_.targets[t] then
			ordered[#ordered + 1] = t
			seen[t] = true
		end
	end
	for t in pairs(table_.targets) do
		if not seen[t] then ordered[#ordered + 1] = t end
	end
	for _, t in ipairs(ordered) do
		local key = claim(t:sub(1, 1))
		if key then
			cands[#cands + 1] = {
				on = key,
				desc = string.format(".%-6s %s", t, table_.targets[t]),
				target = t,
			}
		end
	end
	local idx = ya.which { cands = cands }
	return idx and cands[idx].target or nil
end

--- Ask for one option. Returns the answer, or nil if the user escaped, or ""
--- for "leave it alone". The distinction matters: escaping must abort the whole
--- operation rather than silently run it with defaults.
local function ask(prompt, default)
	local title = prompt
	if default and default ~= "" and default ~= "None" then
		title = title .. "  [" .. default .. "]"
	end
	local value, event = ya.input {
		title = title .. ":",
		pos = { "top-center", y = 3, w = 70 },
	}
	if event ~= 1 then
		return nil
	end
	return trim(value)
end

--- Walk an operation's prompts and build the flags to pass.
--- A "flag" option (one that takes no value) is included only if the answer
--- starts with y, so a blank Enter means "no" rather than "yes".
local function gather(op)
	local args = {}
	for _, input in ipairs(op.inputs or {}) do
		local answer = ask(input.prompt, input.default)
		if answer == nil then
			return nil
		end
		if answer ~= "" then
			if input.kind == "flag" then
				if answer:lower():sub(1, 1) == "y" then
					args[#args + 1] = input.flag
				end
			else
				args[#args + 1] = input.flag
				args[#args + 1] = answer
			end
		end
	end
	return args
end

--- An operation that only reads gets a pager, because `pdfx text` on a 300-page
--- document is not a notification. Everything that writes gets a notification,
--- because its whole output is the one "wrote ..." line.
---
--- Which is which comes from `pdfx ops --json` (`reads`, and `writes_when`
--- naming the flags that turn a listing into a write). This used to be a table
--- in this file and it had already drifted: `toc`, `attachments` and `meta` all
--- print by default and were being truncated into a toast.
local function is_read_only(op, args)
	if not op.reads then
		return false
	end
	for _, flag in ipairs(op.writes_when or {}) do
		for _, given in ipairs(args) do
			if given == flag then
				return false
			end
		end
	end
	return true
end

local function shell_quote(s)
	return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

local function run_op(op, paths, extra, positional, forced)
	-- `merge` and `from` take every selected file at once; everything else is
	-- one run per file, so a selection of five is five results rather than an
	-- error about too many arguments.
	local runs = {}
	if op.args == "files" then
		runs[1] = paths
	else
		for _, p in ipairs(paths) do
			-- pdfx takes FILE first and then its positional (the second PDF,
			-- the target format, the regex), before any options.
			runs[#runs + 1] = positional and { p, positional } or { p }
		end
	end

	if is_read_only(op, extra) then
		-- The hovered file only: a pager showing six documents back to back is
		-- not useful, and that is the one the user was looking at.
		local line = { shell_quote("pdfx"), shell_quote(op.name) }
		for _, v in ipairs(runs[1]) do line[#line + 1] = shell_quote(v) end
		for _, v in ipairs(extra) do line[#line + 1] = shell_quote(v) end
		return ya.emit("shell", {
			table.concat(line, " ") .. " 2>&1 | ${PAGER:-less -R}",
			block = true,
		})
	end

	local okcount, lastmsg = 0, ""
	for _, group in ipairs(runs) do
		local cmd = Command("pdfx"):arg(op.name)
		for _, v in ipairs(group) do cmd = cmd:arg(v) end
		for _, v in ipairs(extra) do cmd = cmd:arg(v) end
		local output, err = cmd:env("NO_COLOR", "1"):output()
		if not output then
			return info("Could not run pdfx: " .. tostring(err), "error")
		end
		if not output.status.success then
			local msg = last_lines((output.stdout or "") .. "\n" .. (output.stderr or ""), 6)
			-- pdfx refuses to clobber a file rather than asking. Retry once with
			-- --force if the user says so, so a second run is not a dead end.
			if not forced and msg:find("%-%-force") then
				local answer = ask("That file exists. Overwrite it? (y)", "")
				if answer and answer:lower():sub(1, 1) == "y" then
					extra[#extra + 1] = "--force"
					forced = true
					return run_op(op, paths, extra, positional, true)
				end
				return
			end
			return info(msg ~= "" and msg or (op.name .. " failed"), "error")
		end
		okcount = okcount + 1
		lastmsg = last_lines(output.stdout, 3)
	end
	if okcount > 1 then
		info(("%s: %d files done\n%s"):format(op.name, okcount, lastmsg))
	else
		info(lastmsg ~= "" and lastmsg or (op.name .. " done"))
	end
end

--- Operations that take a second PDF need a path for it, and yazi has no file
--- picker a plugin can call, so it is asked for. A relative answer is resolved
--- against the directory on screen, which is where the file almost always is.
local function ask_second_file(here)
	local answer = ask("Second PDF (relative to this directory)", "")
	if answer == nil or answer == "" then
		if answer == "" then info("That operation needs a second PDF", "warn") end
		return nil
	end
	if not answer:match("^/") and not answer:match("^~") then
		answer = here .. "/" .. answer
	end
	return answer
end

return {
	entry = function(_, job)
		ya.emit("escape", { visual = true })

		local paths = selected_or_hovered()
		if #paths == 0 then
			return info("Nothing hovered or selected", "error")
		end

		local table_, err = load_ops()
		if not table_ then
			return info(err, "error")
		end

		-- Direct mode: `plugin pdfx -- info`, or `plugin pdfx -- to:png`.
		local direct = job.args and (job.args[1] or job.args.op)
		local op, forced_target
		if direct and tostring(direct) ~= "" then
			local name, target = tostring(direct):match("^([^:]+):?(.*)$")
			for _, candidate in ipairs(table_.ops) do
				if candidate.name == name then op = candidate end
			end
			if not op then
				return info("No pdfx operation called " .. tostring(name)
					.. "  (pdfx help lists them)", "error")
			end
			forced_target = target ~= "" and target or nil
		else
			local group = pick_group(table_)
			if not group then return end
			op = pick_op(table_, group)
			if not op then return end
		end

		-- `from` is the one operation whose inputs are not PDFs, and every other
		-- one is refused on a non-PDF rather than being run and failing later.
		if op.name ~= "from" then
			local wrong = {}
			for _, p in ipairs(paths) do
				if ext_of(p) ~= "pdf" then wrong[#wrong + 1] = p:match("[^/]+$") end
			end
			if #wrong > 0 then
				return info(("Not a PDF: %s\nUse `from` to make one, or `plugin pdfx -- from`")
					:format(table.concat(wrong, ", ", 1, math.min(#wrong, 3))), "warn")
			end
		end

		local positional
		if op.args == "file+target" then
			positional = forced_target or pick_target(table_)
			if not positional then return end
		elseif op.args == "file+other" then
			positional = ask_second_file(cwd())
			if not positional then return end
		elseif op.args == "file+pattern" then
			positional = ask("Regex to search for", "")
			if positional == nil then return end
			if positional == "" then return info("Nothing to search for", "warn") end
		end

		local extra = gather(op)
		if extra == nil then return end

		run_op(op, paths, extra, positional)
	end,
}
