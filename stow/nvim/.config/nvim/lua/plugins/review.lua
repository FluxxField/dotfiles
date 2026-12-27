-- See what a branch changed, side by side. It keeps itself up to date while an agent edits the files.
--
-- Inside the view: `]f` `[f` next and previous file, `]c` `[c` next and previous change, `t` one column or
-- two, `gf` open the real file, `g?` all keys, `q` close.
--
-- `<Leader>gm` stays in the normal files: the marks beside the line numbers, and `]g` `[g`, then cover
-- everything the branch changed instead of only what is not committed yet.
-- While it is on, `<Leader>gs` stages nothing and `<Leader>gr` goes back to before the branch.

--- The branch this one was started from: of the usual ones, the one with the fewest commits in between.
---@param root string
---@return string?
local function base_branch(root)
  local best, fewest
  for _, name in ipairs { "origin/dev", "origin/develop", "origin/main", "origin/master", "main", "master" } do
    local result = vim.system({ "git", "rev-list", "--count", name .. "..HEAD" }, { cwd = root, text = true }):wait()
    local count = result.code == 0 and tonumber(result.stdout)
    if count and (not fewest or count < fewest) then
      best, fewest = name, count
    end
  end
  return best
end

---@param root string
local function review_branch(root)
  local base = base_branch(root)
  if not base then
    vim.notify("Found no dev or main branch to compare with", vim.log.levels.WARN)
    return
  end
  vim.notify("Comparing with " .. base)
  -- The three dots leave out what others added to that branch later. Uncommitted changes are included.
  vim.cmd.CodeDiff { "-C", vim.fn.fnameescape(root), base .. "..." }
end

local marking_branch = false

---@param root string
local function toggle_branch_marks(root)
  local gitsigns = require "gitsigns"
  if marking_branch then
    marking_branch = false
    gitsigns.reset_base(true)
    vim.notify "Marking uncommitted changes"
    return
  end
  local base = base_branch(root)
  local start = base and vim.system({ "git", "merge-base", base, "HEAD" }, { cwd = root, text = true }):wait()
  if not start or start.code ~= 0 then
    vim.notify("Found no dev or main branch to compare with", vim.log.levels.WARN)
    return
  end
  marking_branch = true
  gitsigns.change_base(vim.trim(start.stdout), true)
  vim.notify("Marking everything since " .. base .. ". Turn this off before you stage or reset a change.")
end

--- Do it in the project of the file you are in (lua/project.lua).
---@param fn fun(root: string)
local function in_project(fn)
  return function() require("project").pick(fn) end
end

--- Neovim saves the open files when it closes. The view is not a file, so it has to be gone by then.
local function close_views_before_saving()
  if vim.v.exiting == vim.NIL then return end
  for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
    local is_view = vim.iter(vim.api.nvim_tabpage_list_wins(tab)):any(function(window)
      local buffer = vim.api.nvim_win_get_buf(window)
      return vim.startswith(vim.bo[buffer].filetype, "codediff-")
    end)
    if is_view and #vim.api.nvim_list_tabpages() > 1 then
      vim.cmd.tabclose { vim.api.nvim_tabpage_get_number(tab), bang = true }
    end
  end
end

---@type LazySpec
return {
  "esmuellert/codediff.nvim",
  opts = {
    explorer = {
      view_mode = "tree",
      file_filter = { ignore = { ".git/**", ".jj/**", "**/__pycache__/**" } },
    },
    keymaps = {
      view = { toggle_explorer = "<Leader>e", focus_explorer = "<Leader>o" }, -- the same keys as the file tree
    },
  },
  specs = {
    {
      "stevearc/resession.nvim",
      opts = function() require("resession").add_hook("pre_save", close_views_before_saving) end,
    },
    {
      "AstroNvim/astrocore",
      ---@type AstroCoreOpts
      opts = {
        mappings = {
          n = {
            ["<Leader>gv"] = { in_project(review_branch), desc = "View everything this branch changed" },
            ["<Leader>gm"] = { in_project(toggle_branch_marks), desc = "Mark the whole branch (on/off)" },
            ["<Leader>gV"] = {
              in_project(function(root) vim.cmd.CodeDiff { "-C", vim.fn.fnameescape(root) } end),
              desc = "View uncommitted changes",
            },
            ["<Leader>gH"] = { "<Cmd>CodeDiff history %<CR>", desc = "View the history of this file" },
          },
        },
      },
    },
  },
}
