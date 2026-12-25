-- Run tests from the editor. The keys start with <Leader>T.
-- Go, Rust and Jest come from their language packs, Vitest is added here.

--- Whether the package a file belongs to uses Vitest.
--- The adapter also looks at the root of the repo, and would take the Jest tests of an app in there.
local function uses_vitest(path)
  local package = vim.fs.find("package.json", { path = vim.fs.dirname(path), upward = true })[1]
  while package do
    local file = io.open(package)
    local text = file and file:read "*a" or ""
    if file then file:close() end
    if text:find '"vitest"' then return true end
    if text:find '"jest"' then return false end
    package = vim.fs.find("package.json", { path = vim.fs.dirname(vim.fs.dirname(package)), upward = true })[1]
  end
  return false
end

local function is_test_name(path) return path:find "%.test%.[jt]sx?$" ~= nil or path:find "%.spec%.[jt]sx?$" ~= nil end

--- Neotest reads test files in a second Neovim without plugins, which does not know that a `.tsx` file is read with
--- the `tsx` parser. Without this, "No tests found" is all you get there.
local function teach_reader_tsx()
  local subprocess = require "neotest.lib.subprocess"
  local init = subprocess.init
  subprocess.init = function()
    init()
    if not subprocess.enabled() then return end
    subprocess.call("vim.treesitter.language.register", { "tsx", { "typescriptreact" } })
    subprocess.call("vim.treesitter.language.register", { "javascript", { "javascriptreact" } })
  end
end

--- The build tag of the Go test in the current window, such as `integration`
local function go_tags()
  for _, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, 20, false)) do
    local tag = line:match "^//go:build%s+([%w_]+)%s*$"
    if tag then return { "-tags=" .. tag } end
  end
  return {}
end

--- The files that could be the other half of this one: its tests, or what it tests.
---@return string[] candidates the first one is what a new test file is called
local function other_half(path)
  local folder, name = vim.fs.dirname(path), vim.fs.basename(path)
  local stem = name:match "^(.*)_test%.go$"
  if stem then
    -- `lots_integration_test.go` tests `lots.go` when there is no `lots_integration.go`
    local wanted = folder .. "/" .. stem .. ".go"
    while stem and not vim.uv.fs_stat(folder .. "/" .. stem .. ".go") do
      stem = stem:match "^(.+)_[^_]*$"
    end
    return { stem and folder .. "/" .. stem .. ".go" or wanted }
  end
  stem = name:match "^(.*)%.go$"
  if stem then
    return vim.list_extend(
      { folder .. "/" .. stem .. "_test.go" },
      vim.fn.glob(folder .. "/" .. stem .. "_*_test.go", true, true)
    )
  end

  local extension = name:match "%.([cm]?[jt]sx?)$"
  if not extension then return {} end
  local found = {}
  local function add(where, base)
    -- the test of a `.ts` file can be `.tsx`, and the other way around
    for _, ending in ipairs { extension, (extension:gsub("x$", "")), extension:gsub("x$", "") .. "x" } do
      local candidate = where .. "/" .. base .. "." .. ending
      if not vim.list_contains(found, candidate) then table.insert(found, candidate) end
    end
  end
  stem = name:sub(1, -#extension - 2)
  local tested = stem:match "^(.*)%.test$" or stem:match "^(.*)%.spec$"
  if tested then
    add(folder, tested)
    if vim.fs.basename(folder) == "__tests__" then add(vim.fs.dirname(folder), tested) end
  else
    for _, kind in ipairs { ".test", ".spec" } do
      add(folder, stem .. kind)
      add(folder .. "/__tests__", stem .. kind)
    end
  end
  return found
end

local function switch_to_other_half()
  local candidates = other_half(vim.api.nvim_buf_get_name(0))
  local existing = vim.tbl_filter(function(path) return vim.uv.fs_stat(path) ~= nil end, candidates)
  if #existing > 1 then
    vim.ui.select(existing, { prompt = "Which one?", format_item = vim.fs.basename }, function(choice)
      if choice then vim.cmd.edit(vim.fn.fnameescape(choice)) end
    end)
  elseif existing[1] then
    vim.cmd.edit(vim.fn.fnameescape(existing[1]))
  elseif candidates[1] then
    vim.notify("There is no " .. vim.fn.fnamemodify(candidates[1], ":."), vim.log.levels.WARN)
  else
    vim.notify("Only knows Go, TypeScript and JavaScript files", vim.log.levels.WARN)
  end
end

---@type LazySpec
return {
  {
    "nvim-neotest/neotest",
    dependencies = { { "marilari88/neotest-vitest", config = function() end } },
    opts = function(_, opts)
      teach_reader_tsx()
      -- Read test files when they are opened, not the whole project at once: some have thousands
      opts.discovery = { enabled = false }
      opts.adapters = opts.adapters or {}
      table.insert(
        opts.adapters,
        require "neotest-vitest" {
          is_test_file = function(path) return is_test_name(path) and uses_vitest(path) end,
        }
      )
    end,
  },
  {
    "fredrikaverpil/neotest-golang",
    config = function() end, -- the Go pack passes these options on
    opts = {
      go_list_args = go_tags,
      -- without `-race`, which makes every build much slower
      go_test_args = function() return vim.list_extend({ "-v", "-count=1" }, go_tags()) end,
    },
  },
  {
    "nvim-neotest/neotest-jest",
    opts = {
      -- the folder of the app, because Jest looks for its settings where it starts
      cwd = function(path) return vim.fs.root(path, "package.json") end,
      -- its own search now and then fails with "must not be called in a fast event context"
      jestConfigFile = function(path)
        local names = {}
        for _, extension in ipairs { "ts", "js", "mjs", "cjs", "json" } do
          table.insert(names, "jest.config." .. extension)
        end
        return vim.fs.find(names, { path = vim.fs.dirname(path), upward = true })[1]
      end,
    },
  },
  {
    "AstroNvim/astrocore",
    opts = function(_, opts)
      -- These need the whole project to be read first, see `discovery`
      opts.mappings.n["<Leader>Tp"] = false
      opts.mappings.n["<Leader>TWp"] = false

      opts.mappings.n["<Leader>Tl"] = { function() require("neotest").run.run_last() end, desc = "Run last test again" }
      opts.mappings.n["<Leader>Ta"] = { switch_to_other_half, desc = "Go to the test of this file, or back" }
    end,
  },
  -- Only needed by old Neovim versions, and it changes when CursorHold happens
  { "antoinemadec/FixCursorHold.nvim", enabled = false },
}
