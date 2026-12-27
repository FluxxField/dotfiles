-- Which project do you mean? Neovim is often opened in a folder that only holds projects (`nvim .` one level
-- above them), and that folder is not a git repository itself. So the git keys go by the file you are in,
-- and ask when there is none.
local M = {}

local last ---@type string? the answer to the last question

---@param buf integer
---@return string? path of the file, or of the folder, that this buffer is about
local function path_of(buf)
  local name, kind = vim.api.nvim_buf_get_name(buf), vim.bo[buf].filetype
  if kind == "oil" then return require("oil").get_current_dir(buf) end
  if kind == "worktrees" then return (name:gsub("^worktrees://", "")) end
  if kind == "neo-tree" then
    local ok, state = pcall(function() return require("neo-tree.sources.manager").get_state_for_window() end)
    local node = ok and state and state.tree and state.tree:get_node()
    return node and node.path or nil
  end
  if vim.bo[buf].buftype == "" and vim.startswith(name, "/") then return name end
end

--- The project of a buffer: its file's, or else the one Neovim is in.
---@param buf integer?
---@return string? root
function M.of(buf)
  local path = path_of(buf or vim.api.nvim_get_current_buf())
  return path and vim.fs.root(path, ".git") or vim.fs.root(vim.uv.cwd() --[[@as string]], ".git")
end

--- The projects right inside a folder, the last chosen one first.
---@param folder string
---@return string[] roots
function M.inside(folder)
  local roots = {}
  for name in vim.fs.dir(folder) do
    if vim.uv.fs_stat(vim.fs.joinpath(folder, name, ".git")) then roots[#roots + 1] = vim.fs.joinpath(folder, name) end
  end
  table.sort(roots, function(a, b)
    if (a == last) ~= (b == last) then return a == last end
    return a < b
  end)
  return roots
end

--- Call `fn` with the project you mean. It only asks when the file you are in does not say.
---@param fn fun(root: string)
function M.pick(fn)
  local root = M.of()
  if root then return fn(root) end
  local roots = M.inside(vim.uv.cwd() --[[@as string]])
  if #roots == 0 then return vim.notify("There is no git project here", vim.log.levels.WARN) end
  if #roots == 1 then return fn(roots[1]) end
  vim.ui.select(roots, { prompt = "Which project?", format_item = vim.fs.basename }, function(choice)
    if not choice then return end
    last = choice
    fn(choice)
  end)
end

return M
