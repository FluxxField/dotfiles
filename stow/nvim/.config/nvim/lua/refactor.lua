-- Refactoring keys: extract what is selected, and give it a name right away.
--
--   <Leader>rv   (selection) put it in a variable      <Leader>rf   (selection) put it in a function
--   <Leader>ri   put the value of the variable under the cursor where it is used, and remove the variable
--
-- The language server does the work, so it depends on the language what there is. Rust, TypeScript and Go have all
-- three. After an extract the new name is selected and lua/live_rename.lua changes it in all places as you type;
-- Esc keeps the name it got. The naming is an undo step of its own.

local M = {}

local TITLE = { title = "Refactor" }

---@class Refactoring
---@field kind string what to ask the server for
---@field match fun(action: lsp.CodeAction): boolean?
---@field declared string[]? how the new name is declared in the text that was added
---@field none string what to say when there is nothing

---@type table<string, Refactoring>
local KINDS = {
  variable = {
    kind = "refactor.extract",
    match = function(a)
      return a.title == "Extract into variable" -- Rust
        or a.kind == "refactor.extract.variable" -- Go
        or a.kind == "refactor.extract.constant" -- TypeScript
    end,
    declared = { "let%s+([%w_]+)", "([%w_]+)%s*:=", "const%s+([%w_]+)" },
    none = "Nothing to extract here: select a whole expression",
  },
  ["function"] = {
    kind = "refactor.extract",
    match = function(a)
      return a.title == "Extract into function" -- Rust
        or a.kind == "refactor.extract.function" -- Go, TypeScript
        or a.kind == "refactor.extract.method" -- Go
    end,
    declared = { "fn%s+([%w_]+)", "func%s+([%w_]+)%(", "func%s+%b()%s*([%w_]+)%(" },
    none = "Nothing to extract here: select a whole expression, or whole lines",
  },
  inline = {
    kind = "refactor", -- asked for "refactor.inline", TypeScript has nothing
    match = function(a) return a.title:find "^Inline variable" ~= nil end, -- and not a macro or a call
    none = "No variable to inline here",
  },
}

local stop_waiting ---@type fun(ok: boolean)? while keys are kept back

--- The new name is there after a moment, a second at worst. A name that is typed before that must not run as
--- commands, so keep the keys and type them again when the name is selected.
local function wait_for_name()
  if stop_waiting then stop_waiting(false) end
  local keys, id = {}, vim.api.nvim_create_namespace ""
  local function stop(ok)
    if stop_waiting ~= stop then return end
    stop_waiting = nil
    vim.on_key(nil, id)
    if ok and #keys > 0 then vim.api.nvim_feedkeys(table.concat(keys), "t", false) end
  end
  stop_waiting = stop
  vim.on_key(function(_, typed)
    if not typed or typed == "" then return end
    if typed == "\3" then
      vim.schedule(function() stop(false) end)
    else
      keys[#keys + 1] = typed
    end
    return ""
  end, id)
  vim.defer_fn(function() stop(false) end, 5000)
end

local function no_name()
  if stop_waiting then stop_waiting(false) end
end

--- For when it ends here.
local function say(text)
  no_name()
  vim.notify(text, vim.log.levels.INFO, TITLE)
end

--- Rename what is at this place, as you type.
---@param row integer 0-based
---@param col integer in bytes
local function name_it(buf, row, col)
  -- Later, because the server hears of a change on the next turn of the event loop.
  vim.schedule(function()
    if vim.api.nvim_get_current_buf() ~= buf or vim.api.nvim_get_mode().mode ~= "n" then return no_name() end
    vim.api.nvim_win_set_cursor(0, { row + 1, col })
    require("live_rename").start(stop_waiting)
  end)
end

--- TypeScript says itself where the new name is. (nvim-vtsls has this too, but it fails on Neovim 0.13.)
---@param command lsp.Command
function M.on_vtsls_rename(command, ctx)
  local place = command.arguments and command.arguments[1]
  if not place then return end
  local buf, pos = vim.uri_to_bufnr(place[1]), place[2]
  local line = vim.api.nvim_buf_get_lines(buf, pos.line, pos.line + 1, false)[1]
  local client = vim.lsp.get_client_by_id(ctx.client_id)
  if not line or not client then return end
  name_it(buf, pos.line, vim.str_byteindex(line, client.offset_encoding, pos.character, false))
end

--- Where the new name is in the changed lines: where the variable is declared, or where the function is called. Rust
--- can name a function after what it is for, as in `let left = left();`, so the name alone is not enough.
---@param before string[]
---@param after string[]
---@param declared string[]
---@param is_call boolean
---@return integer? row, integer? col both 0-based
function M.find_new_name(before, after, declared, is_call)
  local hunks =
    vim.text.diff(table.concat(before, "\n") .. "\n", table.concat(after, "\n") .. "\n", { result_type = "indices" })
  local rows = {}
  for _, h in
    ipairs(hunks --[[@as integer[][] ]])
  do
    for row = h[3], h[3] + h[4] - 1 do
      rows[#rows + 1] = row
    end
  end
  for _, pattern in ipairs(declared) do
    for _, row in ipairs(rows) do
      -- `()` gives the column
      local col, name = after[row]:match("%f[%w_]" .. pattern:gsub("%(%[", "()(["))
      if name and not is_call then return row - 1, col - 1 end
      for _, r in ipairs(name and rows or {}) do
        local call = after[r]:find("%f[%w_]" .. name .. "%(")
        if call then return r - 1, call - 1 end
      end
    end
  end
end

--- Rust removes the variable, but not from a text like `"{count}"`, which then no longer compiles.
---@param client vim.lsp.Client
---@param params lsp.TextDocumentPositionParams the cursor
---@param edit lsp.WorkspaceEdit
---@param go fun(blocked: string?) with the name when it would break
local function check_texts(client, buf, params, edit, go)
  if client.name ~= "rust-analyzer" then return go() end
  client:request("textDocument/documentHighlight", params, function(_, places)
    local removed, in_text = false, nil
    local edits = edit.changes and edit.changes[params.textDocument.uri] or {}
    for _, change in ipairs(edit.documentChanges or {}) do
      if change.textDocument and change.textDocument.uri == params.textDocument.uri then
        edits = vim.list_extend(vim.deepcopy(edits), change.edits)
      end
    end
    for _, place in ipairs(places or {}) do
      local range = vim.range.lsp(buf, place.range, client.offset_encoding)
      local row, from, to = place.range.start.line, range[2], range[4]
      local line = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
      local node = vim.treesitter.get_node { bufnr = buf, pos = { row, from }, ignore_injections = true }
      if node and node:type():find "string" then
        in_text = line:sub(from + 1, to)
      elseif line:sub(1, from):find "%f[%w_]let%s+$" or line:sub(1, from):find "%f[%w_]let%s+mut%s+$" then
        for _, e in ipairs(edits) do
          local a, b, at = e.range.start, e.range["end"], place.range.start
          local starts = a.line < at.line or (a.line == at.line and a.character <= at.character)
          local ends = b.line > at.line or (b.line == at.line and b.character > at.character)
          removed = removed or (starts and ends)
        end
      end
    end
    go(removed and in_text or nil)
  end, buf)
end

---@param client vim.lsp.Client
---@param action lsp.CodeAction
---@param what Refactoring
local function apply(client, buf, action, what, params)
  if what.declared and not stop_waiting then wait_for_name() end
  local before = vim.api.nvim_buf_get_lines(buf, 0, -1, true)
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  local function name_new()
    if not what.declared or client.name == "vtsls" then return end
    local after = vim.api.nvim_buf_get_lines(buf, 0, -1, true)
    local row, col = M.find_new_name(before, after, what.declared, what == KINDS["function"])
    if not row or not col then return no_name() end
    name_it(buf, row, col)
  end
  local function run(full)
    if full.edit then vim.lsp.util.apply_workspace_edit(full.edit, client.offset_encoding) end
    if not full.command then return name_new() end
    client:exec_cmd(full.command, { bufnr = buf }, function(err)
      if err then return say(err.message) end
      name_new()
    end)
  end
  local function check(full)
    if vim.api.nvim_buf_get_changedtick(buf) ~= tick then
      return say "The text changed in the meantime, so nothing was done"
    end
    if full.disabled then return say(full.disabled.reason) end
    if client.name == "vtsls" and not full.edit then return say(what.none) end -- it offers what it cannot do
    if what ~= KINDS.inline or not full.edit then return run(full) end
    check_texts(
      client,
      buf,
      { textDocument = params.textDocument, position = params.range.start },
      full.edit,
      function(name)
        if name then
          return say(
            ("`%s` is used inside a text (`{%s}`), and Rust would leave it there. Nothing was changed."):format(
              name,
              name
            )
          )
        end
        run(full)
      end
    )
  end
  if action.edit or not action.data or not client:supports_method("codeAction/resolve", buf) then
    return check(action)
  end
  client:request("codeAction/resolve", action, function(err, full)
    if err then return say(err.message) end
    check(full or action)
  end, buf)
end

--- The selection without the spaces around it, or the cursor.
---@return integer[] from, integer[] to rows from 1, columns from 0; the last column is in it
local function chosen()
  local mode = vim.api.nvim_get_mode().mode
  local cursor = vim.api.nvim_win_get_cursor(0)
  if not mode:match "^[vV\22]" then return cursor, cursor end
  local a, b = vim.fn.getpos "v", vim.fn.getpos "."
  if a[2] > b[2] or (a[2] == b[2] and a[3] > b[3]) then
    a, b = b, a
  end
  vim.cmd.normal { "\27", bang = true }
  local lines = vim.api.nvim_buf_get_lines(0, a[2] - 1, b[2], true)
  local from, to = { a[2], a[3] - 1 }, { b[2], b[3] - 1 }
  if mode == "V" then
    from[2], to[2] = 0, #lines[#lines]
  end
  while #lines > 1 and not lines[1]:find("%S", from[2] + 1) do
    table.remove(lines, 1)
    from = { from[1] + 1, 0 }
  end
  while #lines > 1 and not lines[#lines]:sub(1, to[2] + 1):find "%S" do
    table.remove(lines)
    to = { to[1] - 1, #lines[#lines] }
  end
  from[2] = (lines[1]:find("%S", from[2] + 1) or from[2] + 1) - 1
  to[2] = math.max(#lines[#lines]:sub(1, to[2] + 1):gsub("%s+$", "") - 1, 0)
  return from, to
end

---@param name "variable"|"function"|"inline"
function M.run(name)
  local what = KINDS[name]
  local buf = vim.api.nvim_get_current_buf()
  local from, to = chosen()
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  local clients = vim.lsp.get_clients { bufnr = buf, method = "textDocument/codeAction" }
  local found, waiting, problem = {}, #clients, nil
  if what.declared then wait_for_name() end
  local function finish()
    if vim.api.nvim_get_current_buf() ~= buf or vim.api.nvim_buf_get_changedtick(buf) ~= tick then return no_name() end
    if #found == 0 and problem then return say(problem) end
    if #found == 0 then
      local go = name == "inline" and vim.bo[buf].filetype == "go"
      return say(go and "Go inlines one use at a time: put the cursor on a use of the variable" or what.none)
    end
    -- A variable goes in the nearest scope. For a function it is worth asking: inside the component, or outside it?
    if #found == 1 or name ~= "function" then
      return apply(found[1].client, buf, found[1].action, what, found[1].params)
    end
    no_name() -- the next keys are for the menu
    vim.ui.select(found, {
      prompt = "Where to?",
      format_item = function(item) return item.action.title end,
    }, function(item)
      if item then vim.schedule(function() apply(item.client, buf, item.action, what, item.params) end) end
    end)
  end
  if waiting == 0 then return finish() end
  for _, client in ipairs(clients) do
    local params = vim.lsp.util.make_given_range_params(from, to, buf, client.offset_encoding)
    if name == "inline" then params.range["end"] = params.range.start end
    params.context = { diagnostics = {}, only = { what.kind }, triggerKind = 1 }
    client:request("textDocument/codeAction", params, function(err, result)
      problem = problem or err and ("%s: %s"):format(client.name, err.message)
      for _, action in ipairs(result or {}) do
        -- "Extract constant" instead of "Extract to constant in ...": TypeScript has no place for it.
        local nowhere = client.name == "vtsls" and action.title:find "^Extract %l+$"
        if not action.disabled and not nowhere and what.match(action) then
          found[#found + 1] = { client = client, action = action, params = params }
        end
      end
      waiting = waiting - 1
      if waiting == 0 then finish() end
    end, buf)
  end
end

return M
