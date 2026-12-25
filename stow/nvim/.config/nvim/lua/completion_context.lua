-- Decides what the completion menu shows from where the cursor is. Used by plugins/blink.lua.
--
-- Treesitter says which place this is, the language server says what exists there:
--   value    call arguments, {jsx expressions}   what is near, best type match first
--   fields   object and struct literals, props   the fields or props
--   declare  parameters of a new function        no snippets or words from the file
--   markup   between JSX tags                    everything, and the only place for emmet
--   code     anywhere else                       everything, once something is typed
--
-- "Near" is what this file declares or imports. Globals and names that need a new import
-- come in while typing, below the near ones, so nothing is ever out of reach.
local M = {}

local MAX_NEAR = 15 -- for servers that sort by fit but do not mark what is near
local RANK_WAIT_MS = 150 -- the menu waits at most this long for the types
local FAR, FITS = -4, 4 -- score changes

local filetypes = {
  typescript = true,
  typescriptreact = true,
  javascript = true,
  javascriptreact = true,
  go = true,
  rust = true,
}
local servers = { vtsls = true, tsc = true, gopls = true, ["rust-analyzer"] = true, rust_analyzer = true }

-- The first of these above the cursor decides the place.
local places = {
  arguments = "value",
  argument_list = "value",
  jsx_expression = "value",
  object = "fields",
  object_pattern = "fields",
  field_initializer_list = "fields",
  literal_value = "fields",
  jsx_self_closing_element = "fields",
  jsx_opening_element = "fields",
  formal_parameters = "declare",
  parameter_list = "declare",
  parameters = "declare",
  jsx_element = "markup",
  jsx_fragment = "markup",
  statement_block = "code",
  class_body = "code",
  block = "code",
}

---@return string? place nil when this file is not handled here
---@return TSNode? node
function M.place()
  if not filetypes[vim.bo.filetype] or vim.api.nvim_get_mode().mode:sub(1, 1) == "c" then return end
  local ok, parser = pcall(vim.treesitter.get_parser, 0, nil, { error = false })
  if not ok or not parser then return end
  local cursor = vim.api.nvim_win_get_cursor(0)
  local row, col = cursor[1] - 1, cursor[2]
  parser:parse { row, row + 1 }

  local node = vim.treesitter.get_node { pos = { row, col } }
  while node do
    local place = places[node:type()]
    if place then
      local start_row, start_col = node:start()
      local inside = start_row < row or start_col < col
      -- on the tag name itself: still markup, not props
      local name = place == "fields" and node:field("name")[1]
      if name then
        local name_row, name_col = name:end_()
        if name_row == row and name_col >= col then return "markup", node end
      end
      if inside then return place, node end
    end
    node = node:parent()
  end
  return "code"
end

---@return string typed the word before the cursor
---@return boolean member whether it follows a `.` or `::`
local function word_before_cursor()
  local before = vim.api.nvim_get_current_line():sub(1, vim.api.nvim_win_get_cursor(0)[2])
  local typed = before:match "[%w_$]*$"
  return typed, before:sub(1, #before - #typed):match "[%.:]$" ~= nil
end

--- For `should_show_items` of the snippets and buffer sources.
function M.free_text()
  local place = M.place()
  if place == nil then return true end
  local typed, member = word_before_cursor()
  return (place == "code" or place == "markup") and typed ~= "" and not member
end

local function is_near(item)
  -- vtsls marks it: 11 is this file, 15 globals and keywords, 16 needs an import
  return (item.sortText or "") < "15"
end

--- The near items, or nil when this server does not say.
local function near_items(items, client_name)
  if client_name == "vtsls" then return vim.tbl_filter(is_near, items) end
  local sorted = vim.list_slice(items)
  table.sort(sorted, function(a, b) return (a.sortText or a.label) < (b.sortText or b.label) end)
  return vim.list_slice(sorted, 1, MAX_NEAR)
end

---@param items table[]
---@param place string
local function filter(items, place)
  local typed, member = word_before_cursor()
  local by_client, out = {}, {}
  for _, item in ipairs(items) do
    local name = item.client_name or ""
    if servers[name] and not member and place ~= "declare" then
      by_client[name] = by_client[name] or {}
      table.insert(by_client[name], item)
    else
      out[#out + 1] = item
    end
  end

  for name, list in pairs(by_client) do
    local near = near_items(list, name)
    local only_near = typed == ""
    if #typed == 1 and (place == "value" or place == "fields") then
      only_near = vim.iter(near):any(function(item) return item.label:sub(1, 1):lower() == typed:lower() end)
    end
    if only_near and #near > 0 then
      vim.list_extend(out, near)
    else
      if name == "vtsls" then
        for _, item in ipairs(list) do
          if not is_near(item) and not item.moved_down then
            item.moved_down = true
            item.score_offset = (item.score_offset or 0) + FAR
          end
        end
      end
      vim.list_extend(out, list)
    end
  end
  return out
end

--- `number | undefined` -> { number = true, undefined = true }
local function type_parts(text)
  local parts = {}
  for part in vim.gsplit(text, "|", { plain = true }) do
    part = vim.trim(part)
    parts[part] = true
    -- a constant has its value as its type
    if part:match "^%-?[%d%.]+$" then parts.number = true end
    if part:match [[^".*"$]] then parts.string = true end
    if part == "true" or part == "false" then parts.boolean = true end
  end
  return parts
end

---@param want string type of the parameter
---@param detail string e.g. `const total: 3`, `(parameter) limit: number`, `function run(…): void`
local function fits(want, detail)
  detail = detail:gsub("^%(alias%)%s*", "")
  if detail:match "^function " then return want:find("=>", 1, true) ~= nil end
  local have = detail:match "^[^:]-:%s*(.+)$"
  if not have then return false end
  if have:find("=>", 1, true) then return want:find("=>", 1, true) ~= nil end
  local wanted = type_parts(want)
  for part in pairs(type_parts(have)) do
    if part ~= "undefined" and part ~= "null" and wanted[part] then return true end
  end
  return false
end

--- vtsls does not sort by type, so ask for the parameter's type and the types of the near items,
--- and move the ones that fit up. Only changes the order. Always calls `done` once.
local function rank_by_type(items, done)
  local client = vim.lsp.get_clients({ bufnr = 0, name = "vtsls" })[1]
  local near = vim.tbl_filter(function(item) return item.client_name == "vtsls" and is_near(item) end, items)
  if not client or #near == 0 or #near > 60 then return done() end

  local finished = false
  local function finish()
    if finished then return end
    finished = true
    done()
  end
  vim.defer_fn(finish, RANK_WAIT_MS)

  local params = vim.lsp.util.make_position_params(0, client.offset_encoding)
  client:request("textDocument/signatureHelp", params, function(_, help)
    if finished then return end
    local signature = help and help.signatures and help.signatures[(help.activeSignature or 0) + 1]
    local parameters = signature and signature.parameters or {}
    local parameter = parameters[(signature and signature.activeParameter or help and help.activeParameter or 0) + 1]
    local label = parameter and parameter.label
    if type(label) == "table" then label = signature.label:sub(label[1] + 1, label[2]) end
    local want = label and label:match "^[^:]-:%s*(.+)$"
    if not want or want == "any" or want == "unknown" then return finish() end
    if label:match "^%.%.%." then want = want:gsub("%[%]$", "") end

    local to_lsp = require("blink.cmp.sources.lib.utils").blink_item_to_lsp_item
    local waiting = #near
    for _, item in ipairs(near) do
      client:request("completionItem/resolve", to_lsp(item), function(_, resolved)
        if finished then return end
        if resolved and resolved.detail and fits(want, resolved.detail) then
          item.score_offset = (item.score_offset or 0) + FITS
        end
        waiting = waiting - 1
        if waiting == 0 then finish() end
      end)
    end
  end)
end

local function in_string()
  local cursor = vim.api.nvim_win_get_cursor(0)
  local ok, node = pcall(vim.treesitter.get_node, { pos = { cursor[1] - 1, math.max(0, cursor[2] - 1) } })
  return ok and node ~= nil and node:type():find("string", 1, true) ~= nil
end

--- Like the `lsp` source itself, but asks only the servers that have something to say here. The menu
--- waits for all of them, and Tailwind does not answer at all while it is loading a project.
local function ask_servers(source, context, place, callback)
  local async = require "blink.cmp.lib.async"
  local completion = require "blink.cmp.sources.lsp.completion"
  local string_here = in_string()
  local tasks = {}
  for _, client in ipairs(vim.lsp.get_clients { bufnr = 0, method = "textDocument/completion" }) do
    local skip = client.name:match "^emmet" and place ~= "markup" or client.name == "tailwindcss" and not string_here
    if not skip then tasks[#tasks + 1] = completion.get_completion_for_client(context, client, source.opts) end
  end
  local all = async.task.all(tasks):map(function(responses)
    local items = {}
    for _, response in ipairs(responses) do
      vim.list_extend(items, response.items)
    end
    callback(items)
  end)
  return function() all:cancel() end
end

local ranked_context -- the menu this was last done for; items are kept while typing in it

--- Override for the `lsp` source of blink.cmp.
function M.get_completions(source, context, callback)
  -- Servers answer a space with (almost) nothing, and that answer would be reused for the word
  -- typed after it. Ask as if the menu was opened by hand instead.
  if context.trigger.character == " " then
    context = setmetatable({ trigger = { kind = "manual", initial_kind = "manual" } }, { __index = context })
  end

  local place, node = M.place()
  if not place then return source:get_completions(context, callback) end

  local in_call = place == "value" and node ~= nil and node:type() == "arguments"
  local _, member = word_before_cursor()
  return ask_servers(source, context, place, function(items)
    local function done()
      callback {
        -- filter again after every key; the servers are not asked again
        is_incomplete_forward = true,
        is_incomplete_backward = true,
        items = filter(items, place),
      }
    end
    if in_call and not member and ranked_context ~= context.id then
      ranked_context = context.id
      rank_by_type(items, done)
    else
      done()
    end
  end)
end

--- Override for the `lsp` source of blink.cmp: which characters open the menu.
--- Emmet and Tailwind ask for `)`, `:`, `-`, `>` and more. In plain code nobody has an answer to
--- those and the menu would only close, so theirs count between tags and in strings only.
function M.get_trigger_characters(source)
  if not filetypes[vim.bo.filetype] then return source:get_trigger_characters() end
  if M.place() == "markup" or in_string() then return source:get_trigger_characters() end
  local characters = { " " }
  for _, client in ipairs(vim.lsp.get_clients { bufnr = 0, method = "textDocument/completion" }) do
    if servers[client.name] then
      vim.list_extend(characters, client.server_capabilities.completionProvider.triggerCharacters or {})
    end
  end
  return characters
end

--- Open the menu without typing: on entering insert mode and after an opening bracket.
--- blink.cmp has settings for both, but `a` and `A` move the cursor right after insert mode
--- starts, which closes its menu again, and it does not see brackets that autopairs adds.
function M.setup()
  local function open()
    if vim.api.nvim_get_mode().mode ~= "i" or vim.fn.reg_executing() ~= "" then return end
    -- not blink's own show(): that does nothing while an old menu is still closing
    local trigger = require "blink.cmp.completion.trigger"
    local cursor = vim.api.nvim_win_get_cursor(0)
    local current = trigger.context
    if current and current.trigger.kind ~= "prefetch" and vim.deep_equal(current.cursor, cursor) then return end
    trigger.show { force = true, trigger_kind = "manual" }
  end

  local group = vim.api.nvim_create_augroup("completion_context", { clear = true })
  vim.api.nvim_create_autocmd("InsertEnter", {
    group = group,
    desc = "Open the completion menu",
    callback = function() vim.schedule(open) end,
  })
  vim.api.nvim_create_autocmd("TextChangedI", {
    group = group,
    desc = "Open the completion menu after an opening bracket",
    callback = function()
      local col = vim.api.nvim_win_get_cursor(0)[2]
      local character = vim.api.nvim_get_current_line():sub(col, col)
      if character ~= "(" and character ~= "{" then return end
      local place = M.place()
      if place == "value" or place == "fields" or (place == "code" and character == "(") then vim.schedule(open) end
    end,
  })
end

return M
