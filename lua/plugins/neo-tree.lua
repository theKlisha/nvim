-- Neo-tree hijacks directory buffers itself by making the directory the tree
-- root, so netrw and the builtin dir listing (Nvim 0.13+) are disabled and
-- directory buffers are handled below instead.
vim.g.loaded_netrw = 1
vim.g.loaded_netrwPlugin = 1
vim.g.loaded_nvim_dir_plugin = 1

-- Opens the tree rooted at the cwd. The root is passed explicitly every time,
-- because neo-tree otherwise reopens at whatever root it showed last.
--   no dir:            reveal the current file
--   dir inside cwd:    focus dir in the cwd tree
--   dir outside cwd:   dir becomes the root, until the next open_tree()
local function open_tree(dir)
	local cwd = vim.fn.getcwd()
	local args = { source = "filesystem", action = "focus", dir = cwd }
	if not dir then
		args.reveal = true
	elseif vim.fs.relpath(cwd, dir) then
		if dir ~= cwd then
			args.reveal_file = dir
		end
	else
		args.dir = dir
	end
	require("neo-tree.command").execute(args)
end

-- Entering a directory buffer (gf on a dir path, :e <dir>, nvim <dir>) puts the
-- previous buffer back in the window and shows the directory in the tree.
vim.api.nvim_create_autocmd("BufEnter", {
	group = vim.api.nvim_create_augroup("neo_tree_open_dir", { clear = true }),
	callback = function(ev)
		local name = vim.api.nvim_buf_get_name(ev.buf)
		if name == "" or vim.fn.isdirectory(name) == 0 then
			return
		end
		local dir = vim.fs.normalize(vim.fn.fnamemodify(name, ":p"))
		local win = vim.api.nvim_get_current_win()
		local alt = vim.fn.bufnr("#")
		-- Leaves no directory buffer behind in the buffer list
		vim.bo[ev.buf].bufhidden = "wipe"
		-- Deferred so the command that entered the buffer finishes first
		vim.schedule(function()
			if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == ev.buf then
				if alt > 0 and alt ~= ev.buf and vim.api.nvim_buf_is_valid(alt) then
					vim.api.nvim_win_set_buf(win, alt)
				else
					-- No previous buffer, e.g. on nvim <dir>
					vim.api.nvim_win_call(win, vim.cmd.enew)
				end
			end
			open_tree(dir)
		end)
	end,
})

require("which-key").add({
	{ "<leader>e", function() open_tree() end, desc = "Open file tree",       silent = true },
	{ "se",        ":Neotree git_status<cr>", desc = "Open git status tree", silent = true },
})

require("neo-tree").setup(
---@module "neo-tree"
---@type neotree.Config?
	{
		filesystem = {
			-- Changing the tree root never changes the cwd
			bind_to_cwd = false,
			-- Directory buffers are handled by the BufEnter autocmd above
			hijack_netrw_behavior = "disabled",
		},
		window = {
			position = "float",
			popup = {
				border = "rounded",
				size = { width = 0.8, height = 0.9 },
			},
			mappings = {
				-- Space is the leader key
				["<space>"] = "none",
			},
		},
		default_component_configs = {
			container = {
				enable_character_fade = true,
			},
			indent = {
				indent_size = 3,
				padding = 1,
				-- indent guides
				with_markers = true,
				indent_marker = "│",
				last_indent_marker = "└",
				-- expander config, needed for nesting files
				with_expanders = nil, -- if nil and file nesting is enabled, will enable expanders
			},
			icon = {
				default = "",
				folder_closed = "",
				folder_empty = "",
				folder_empty_open = "",
				folder_open = "",
				use_filtered_colors = true,
			},
			name = {
				use_git_status_colors = false,
			},
			modified = {
				enabled = true,
				symbol = "unsaved!",
				highlight = "ErrorMsg",
			},
			git_status = {
				symbols = {
					-- Change type
					added = "+", -- or "✚", but this is redundant info if you use git_status_colors on the name
					modified = "~", -- or "", but this is redundant info if you use git_status_colors on the name
					deleted = "-", -- this can only be used in the git_status source
					renamed = "r", -- this can only be used in the git_status source
					-- Status type
					untracked = "[?]",
					ignored = "[/]",
					unstaged = "[M]",
					staged = "[A]",
					conflict = "[!]",
				},
			},
		},
	}
)
