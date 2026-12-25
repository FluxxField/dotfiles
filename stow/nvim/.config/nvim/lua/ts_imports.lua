-- Adds missing imports and removes unused ones in TypeScript and JavaScript files, after a save.
--
-- The file is saved right away, and this works in the background, because in a large project TypeScript needs
-- seconds to answer. It also answers from the last errors it has reported, so a name typed just before the save
-- is not known yet. That is why this runs once after the save, and again when TypeScript reports new errors
-- (see vtsls in lua/plugins/astrolsp.lua).
--
-- When there is something to change, the file is formatted and saved again. If you type something in the
-- meantime this stops, and the next save tries again.

local M = {}

local ACTIONS = { "source.addMissingImports.ts", "source.removeUnusedImports" }
local MAX_RUNS = 6 -- for one save
local MAX_MS = 60000 -- after this, new errors have nothing to do with the save

---@class TsImportsSave
---@field tick integer the state of the buffer that was saved. Any other change ends this.
---@field time integer
---@field runs integer

---The last save of each buffer
---@type table<integer, TsImportsSave>
local saves = {}

---@param bufnr integer
---@param save TsImportsSave
local function is_current(bufnr, save)
  return saves[bufnr] == save
    and vim.api.nvim_buf_is_valid(bufnr)
    and vim.api.nvim_buf_get_changedtick(bufnr) == save.tick
end

---@param client vim.lsp.Client
---@param bufnr integer
---@param kind string
---@param done fun(edit?: lsp.WorkspaceEdit) not called if the server reports an error
local function find_edit(client, bufnr, kind, done)
  client:request("textDocument/codeAction", {
    textDocument = vim.lsp.util.make_text_document_params(bufnr),
    range = {
      start = { line = 0, character = 0 },
      ["end"] = { line = vim.api.nvim_buf_line_count(bufnr), character = 0 },
    },
    context = { only = { kind }, diagnostics = {}, triggerKind = 1 },
  }, function(err, actions)
    if err then return end
    local action = (actions or {})[1]
    if not action or action.edit then return done(action and action.edit) end
    client:request("codeAction/resolve", action, function(resolve_err, resolved)
      if not resolve_err then done(resolved and resolved.edit) end
    end, bufnr)
  end, bufnr)
end

---@param bufnr integer
---@param save TsImportsSave
local function run(bufnr, save)
  local client = vim.lsp.get_clients({ bufnr = bufnr, name = "vtsls" })[1]
  if not client or save.runs >= MAX_RUNS then return end
  save.runs = save.runs + 1
  local this_run = save.runs
  local changed = false

  local function step(index)
    if ACTIONS[index] then
      find_edit(client, bufnr, ACTIONS[index], function(edit)
        -- Only the newest run may change the file. The edits of an older one can be for a text that the newer
        -- run has already changed, and applying them would destroy it.
        if save.runs ~= this_run or not is_current(bufnr, save) then return end
        if edit then vim.lsp.util.apply_workspace_edit(edit, client.offset_encoding) end
        local tick = vim.api.nvim_buf_get_changedtick(bufnr)
        changed = changed or tick ~= save.tick
        save.tick = tick
        step(index + 1)
      end)
    elseif changed then
      require("conform").format { bufnr = bufnr, timeout_ms = 1000, lsp_format = "never" }
      vim.api.nvim_buf_call(bufnr, function() vim.cmd "silent noautocmd update" end)
      save.tick = vim.api.nvim_buf_get_changedtick(bufnr)
    end
  end
  step(1)
end

---@param bufnr integer
function M.on_save(bufnr)
  saves[bufnr] = { tick = vim.api.nvim_buf_get_changedtick(bufnr), time = vim.uv.now(), runs = 0 }
  run(bufnr, saves[bufnr])
end

---@param bufnr integer
function M.on_new_errors(bufnr)
  local save = saves[bufnr]
  if not save then return end
  if not is_current(bufnr, save) or vim.uv.now() - save.time > MAX_MS then
    saves[bufnr] = nil
    return
  end
  run(bufnr, save)
end

return M
