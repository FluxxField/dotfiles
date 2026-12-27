-- Work on several branches at once, each in its own folder (a git worktree) and its own zellij tab.
-- See lua/worktrees.lua. `wt` in a terminal does the same as `<Leader>gw`.

--- In a project with worktrees, choosing a branch opens its worktree. A plain checkout would change the files
--- under everything that works in this folder.
---@param dir string
local function branches(dir)
  local worktrees = require "worktrees"
  local repo = worktrees.repo(dir)
  if not repo or #repo.trees < 2 then return require("snacks").picker.git_branches { cwd = dir } end
  require("snacks").picker.git_branches {
    cwd = dir,
    title = "Open a branch in its worktree",
    confirm = function(picker, item)
      picker:close()
      local name = item and item.branch
      if not name then return end
      name = name:gsub("^remotes/", ""):gsub("^origin/", "")
      vim.schedule(function() worktrees.open_branch(dir, name) end)
    end,
  }
end

---@type LazySpec
return {
  "AstroNvim/astrocore",
  ---@param opts AstroCoreOpts
  opts = function(_, opts)
    local wanted = vim.g.worktree_open -- set by `wt`: a branch, or "" for the list
    if wanted then vim.g.worktree_list_only = true end

    opts.commands.Worktrees = {
      function(args)
        require("project").pick(function(root)
          if args.args == "" then return require("worktree_list").show(root) end
          require("worktrees").open_branch(root, args.args, args.bang)
        end)
      end,
      nargs = "?",
      bang = true,
      desc = "List the worktrees, or open the one of a branch (! in this Neovim)",
      complete = function(typed)
        local root = require("project").of()
        if not root then return {} end
        local out = vim
          .system({ "git", "for-each-ref", "--format=%(refname:lstrip=2)", "refs/heads" }, { cwd = root, text = true })
          :wait()
        return vim.tbl_filter(
          function(name) return vim.startswith(name, typed) end,
          vim.split(out.stdout, "\n", { trimempty = true })
        )
      end,
    }
    opts.mappings.n["<Leader>gw"] = { "<Cmd>Worktrees<CR>", desc = "Worktrees: open, make or remove" }
    opts.mappings.n["<Leader>gb"] = { function() require("project").pick(branches) end, desc = "Git branches" }

    local warned = {}
    opts.autocmds.worktrees = {
      {
        event = "VimEnter",
        desc = "Finish what `wt` or the worktree list started this Neovim for",
        callback = function()
          vim.schedule(function()
            if wanted then
              return require("project").pick(function(root)
                if wanted == "" then return require("worktree_list").show(root) end
                require("worktrees").open_branch(root, wanted)
              end)
            end
            if not vim.g.worktree_setup then return end
            local cwd = vim.uv.cwd() --[[@as string]]
            local repo = require("worktrees").repo(cwd)
            if repo then require("worktrees").setup(repo.main, cwd) end
          end)
        end,
      },
      {
        event = "OptionSet",
        pattern = "modified",
        desc = "Say so once when you change the main copy, or a folder Claude works in",
        callback = function(args)
          local buf = args.buf > 0 and args.buf or vim.api.nvim_get_current_buf()
          local file = vim.api.nvim_buf_get_name(buf)
          if not vim.bo[buf].modified or vim.bo[buf].buftype ~= "" or not vim.startswith(file, "/") then return end
          local root = vim.fs.root(file, ".git")
          if not root or warned[root] then return end
          warned[root] = true
          vim.schedule(function()
            local text = require("worktrees").warning(file)
            if text then vim.notify(text, vim.log.levels.WARN, { title = "Worktrees" }) end
          end)
        end,
      },
    }
  end,
}
