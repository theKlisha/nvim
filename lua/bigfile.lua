-- Filetype "bigfile" keeps tree-sitter, LSP and ftplugins off; each of them
-- processes the whole buffer.
local threshold = 100 * 1024 * 1024
local head_size = 64 * 1024
local max_line = 32 * 1024

local group = vim.api.nvim_create_augroup("bigfile", { clear = true })

local function read_head(path)
	local f = io.open(path, "rb")
	if not f then
		return ""
	end
	local head = f:read(head_size) or ""
	f:close()
	return head
end

-- Counts the cut-off last line too, so a short license comment followed by a
-- minified line is still caught
local function longest_line(s)
	local longest, start = 0, 1
	while true do
		local nl = s:find("\n", start, true)
		longest = math.max(longest, (nl or #s + 1) - start)
		if not nl then
			return longest
		end
		start = nl + 1
	end
end

-- Scans the whole file, ~0.25 s per GB
local function has_bare_lf(path)
	local f = io.open(path, "rb")
	if not f then
		return false
	end
	local prev
	while true do
		local chunk = f:read(4 * 1024 * 1024)
		if not chunk then
			break
		end
		local pos = chunk:find("\n", 1, true)
		while pos do
			if (pos > 1 and chunk:byte(pos - 1) or prev) ~= 13 then
				f:close()
				return true
			end
			pos = chunk:find("\n", pos + 1, true)
		end
		prev = chunk:byte(-1)
	end
	f:close()
	return false
end

-- The user's 'fileformats', saved only before the first override: several big
-- files can be read before the scheduled restore runs
local saved_fileformats

vim.api.nvim_create_autocmd("BufReadPre", {
	group = group,
	callback = function(ev)
		local stat = vim.uv.fs_stat(ev.match)
		if not stat or stat.size <= head_size then
			return
		end
		local head = read_head(ev.match)
		if stat.size <= threshold and longest_line(head) < max_line then
			return
		end
		vim.b[ev.buf].bigfile = true
		-- With 'undofile' set, reading hashes the whole file (~2 s per GB)
		vim.bo[ev.buf].undofile = false
		-- vim-sleuth regex-scans the first and last lines for modelines and the
		-- first 1024 lines for indentation (5 s per 100 MB line). It skips the
		-- modeline scan only when 'modeline' is off locally.
		vim.bo[ev.buf].modeline = false
		vim.b[ev.buf].sleuth_automatic = 0
		-- mini.cursorword's match highlight scans whole lines; 'synmaxcol' does
		-- not limit it
		vim.b[ev.buf].minicursorword_disable = true

		-- With 'fileformats' "unix,dos", a CRLF file containing one bare LF is
		-- read as dos, then read again as unix, which took 80 s for 15 M lines.
		-- Without a line ending in the head there are too few lines for the
		-- second read to matter.
		local nl = head:find("\n", 1, true)
		if not nl then
			return
		end
		-- dos would add a CR to bare-LF lines on write
		local dos = head:sub(nl - 1, nl - 1) == "\r" and not has_bare_lf(ev.match)
		saved_fileformats = saved_fileformats or vim.o.fileformats
		vim.o.fileformats = dos and "dos" or "unix"
		-- Runs after the read, also when an error aborts it
		vim.schedule(function()
			if saved_fileformats then
				vim.o.fileformats = saved_fileformats
				saved_fileformats = nil
			end
		end)
	end,
})

vim.api.nvim_create_autocmd("BufWinEnter", {
	group = group,
	-- Setting 'syntax' must trigger the Syntax event that loads the syntax file
	nested = true,
	callback = function(ev)
		if not vim.b[ev.buf].bigfile then
			return
		end
		-- 'indent' scans the whole buffer on the first jump to the end
		vim.opt_local.foldmethod = "manual"

		-- Regex syntax only processes the lines being drawn, so its cost does not
		-- grow with the file size
		local syntax = vim.b[ev.buf].bigfile_syntax
		if syntax and vim.bo[ev.buf].syntax ~= syntax then
			vim.bo[ev.buf].syntax = syntax
			-- Some syntax files (c, java, javascript, nix, ...) set "sync
			-- fromstart", which rescans from line 1 on every jump
			vim.cmd("syntax sync minlines=50 maxlines=200")
		end
	end,
})

-- Exact file name matches (Makefile, Dockerfile, ...) win over
-- vim.filetype.add() patterns, so only the matcher itself sees every file.
local match = vim.filetype.match
---@diagnostic disable-next-line: duplicate-set-field
vim.filetype.match = function(args)
	local buf = args.buf
	if buf and vim.b[buf].bigfile then
		-- By name only: content checks would scan the huge lines
		local ft, on_detect = match({ filename = args.filename or vim.api.nvim_buf_get_name(buf) })
		-- Sets variables the syntax files read (b:is_bash, ...)
		if on_detect then
			on_detect(buf)
		end
		vim.b[buf].bigfile_syntax = ft
		return "bigfile"
	end
	return match(args)
end
