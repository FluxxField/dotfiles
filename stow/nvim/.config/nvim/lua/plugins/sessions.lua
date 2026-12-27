-- Reopen the files you had open last time in this folder.
--
-- AstroNvim already saves them when Neovim closes. This loads them again when you start with `nvim` or
-- `nvim .` in the same folder. Every git worktree is its own folder, so every worktree has its own list.
-- `<Leader>S` has the keys to load or delete one by hand.

--- What was Neovim started with? "nothing", "folder" for `nvim .`, or "other" for a file, a command or piped text.
local function started_with()
  local argument = vim.fn.argv(0) --[[@as string]]
  if vim.fn.argc() == 1 and vim.uv.fs_realpath(argument) == vim.uv.fs_realpath "." then return "folder" end
  if vim.fn.argc() > 0 then return "other" end
  for i, arg in ipairs(vim.v.argv) do
    if i > 1 and (arg:sub(1, 1) == "+" or vim.list_contains({ "-c", "-S", "-b", "-", "-q", "-t" }, arg)) then
      return "other"
    end
  end
  return "nothing"
end

--- A file that was deleted, or that only exists on another branch, would come back as an empty tab.
local function forget_missing_files()
  for _, buffer in ipairs(vim.api.nvim_list_bufs()) do
    local name = vim.api.nvim_buf_get_name(buffer)
    if vim.bo[buffer].buflisted and vim.bo[buffer].buftype == "" and name ~= "" and not vim.uv.fs_stat(name) then
      vim.api.nvim_buf_delete(buffer, { force = true })
    end
  end
end

---@type LazySpec
return {
  "AstroNvim/astrocore",
  ---@param opts AstroCoreOpts
  opts = function(_, opts)
    local start = started_with()

    -- `nvim one-file.ts` must not replace the list of a whole project with that one file.
    opts.sessions.autosave.cwd = start ~= "other"

    -- `wt` shows the worktrees first (worktrees.lua)
    if start == "other" or vim.g.worktree_open then return end
    opts.autocmds.reopen_session = {
      {
        event = "VimEnter",
        desc = "Reopen the files that were open last time in this folder",
        nested = true,
        callback = function()
          if #vim.api.nvim_list_uis() == 0 then return end
          local lines = vim.api.nvim_buf_get_lines(0, 0, 2, false)
          if start == "nothing" and (#lines > 1 or lines[1] ~= "") then return end -- piped text

          local folder = vim.uv.cwd() --[[@as string]]
          local saved_name = folder:gsub("[/:]", "_")
          if not vim.list_contains(require("resession").list { dir = "dirsession" }, saved_name) then return end

          if start == "folder" then
            -- The file tree is about to take over the window that shows the folder, and would do it after your
            -- files are back. It leaves the window alone when it is gone.
            local window = vim.api.nvim_get_current_win()
            vim.cmd "new"
            vim.api.nvim_win_close(window, true)
          end

          vim.schedule(function()
            require("resession").load(folder, { dir = "dirsession", silence_errors = true })
            forget_missing_files()
            if start == "folder" then vim.cmd "Neotree focus" end
          end)
        end,
      },
    }
  end,
}
