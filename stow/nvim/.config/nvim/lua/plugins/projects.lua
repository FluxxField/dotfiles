-- The git keys of AstroNvim use the folder Neovim was opened in. These use the project of the file you are in, so
-- they also work after `nvim .` in a folder full of projects. See lua/project.lua.

---@param name string a git picker of Snacks
local function picker(name)
  return function()
    require("project").pick(function(root) require("snacks").picker[name] { cwd = root } end)
  end
end

local function lazygit()
  require("project").pick(
    function(root)
      require("astrocore").toggle_term_cmd { cmd = "lazygit --path " .. vim.fn.shellescape(root), direction = "float" }
    end
  )
end

---@type LazySpec
return {
  "AstroNvim/astrocore",
  ---@param opts AstroCoreOpts
  opts = function(_, opts)
    local n = opts.mappings.n
    n["<Leader>gc"] = { picker "git_log", desc = "Git commits (repository)" }
    n["<Leader>gt"] = { picker "git_status", desc = "Git status" }
    n["<Leader>gT"] = { picker "git_stash", desc = "Git stash" }
    if vim.fn.executable "lazygit" == 1 then
      n["<Leader>gg"] = { lazygit, desc = "ToggleTerm lazygit" }
      n["<Leader>tl"] = { lazygit, desc = "ToggleTerm lazygit" }
    end
  end,
}
