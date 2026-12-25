-- Rename while you type.
--
--   Edit a name where it is declared (`let file = ...`, a parameter, a function, a field) and every use of it
--   follows, here as you type and in other files when you leave insert mode. Anywhere else an edit is only that
--   edit, because `foo(a)` to `foo(b)` mostly means another variable. There, <Leader>lr renames in the same way.
--
-- How it knows what to change: when the edit starts, the language server is asked for the whole rename, with a
-- placeholder as the new name. The answer is every edit there is to make, also the odd ones (`{ size }` becomes
-- `{ size: area }`), and what you type is filled in for the placeholder. So nothing here guesses by name.
--
-- The question is about the text before the edit, and the server must not hear of the edit until it has answered.
-- `hold` keeps back what Neovim sends it for that moment.

local M = {}

local HOLD_MS = 300 -- the longest that the server is kept waiting for the text
local ANSWER_MS = 5000 -- a server that is still loading the project can take longer
local MANY_FILES = 10 -- ask before renaming in more files than this without being told to

local ns = vim.api.nvim_create_namespace "live_rename"
local ident = "[%w_$\128-\255]"
-- Words that can come before a name where it is declared: `let mut file`, `readonly size`.
local modifiers = {}
for word in ("mut ref pub async static const let var readonly type local function"):gmatch "%S+" do
  modifiers[word] = true
end

M.auto = true

---@class LiveRenameEdit
---@field old string the text it replaces
---@field template string the new text, with the placeholder in it
---@field mark integer?
---@field own string? on the name being typed: what that name becomes, with the placeholder in it

---@class LiveRename
---@field buf integer
---@field client vim.lsp.Client
---@field name string the old name
---@field placeholder string
---@field row integer where the name was, in the text before the edit
---@field from integer
---@field to integer
---@field lines string[] the text before the edit
---@field splices integer[][] what changed since then, until there are marks
---@field loading boolean? the server did not know the whole project yet
---@field asked boolean? started with the key, so it is a rename wherever the cursor is
---@field own integer? the mark of the name being typed
---@field edits LiveRenameEdit[]? in this file
---@field others table<string, lsp.TextEdit[]>? in other files
---@field shown string? the name that the other places have now
---@field inserted boolean? insert mode was entered
---@field done boolean? the typing is over
---@field final string?
---@field release fun()?
---@field restore_keys fun()?
---@field restore_undo fun()?

local current ---@type LiveRename?
local shadows = {} ---@type table<integer, string[]> the text of each buffer before the change that is reported
local seen = {} ---@type table<integer, { used: boolean, tick: integer }> whether this stretch of typing was looked at
local block_left = 0 -- when visual block mode ended
local typed = "" -- the last key that was pressed
local last ---@type table<integer, integer>? the buffers of the last rename, and their state after it

-- ── Text ────────────────────────────────────────────────────────────────────────────────────────────────────────

--- The name that touches a stretch of a line.
---@return integer? from 0-based
---@return integer? to exclusive
local function name_at(line, from, to)
  while from > 0 and line:sub(from, from):match(ident) do
    from = from - 1
  end
  while to < #line and line:sub(to + 1, to + 1):match(ident) do
    to = to + 1
  end
  local name = line:sub(from + 1, to)
  if name:match("^" .. ident .. "+$") and not name:match "^%d" then return from, to end
end

--- The name in what was typed; nil while there is none yet, as in "" or "mut ".
---@param text string
---@return string?
local function typed_name(text)
  while true do
    local word, rest = text:match("^[&*%s]*(" .. ident .. "+)(.*)$")
    if not word or word:match "^%d" then return end
    if not modifiers[word] then return word end
    text = rest
  end
end

--- A new name that no server can mistake for the old one: some compare the two letter by letter and send only what
--- differs. Go exports names by their first letter, so its case stays the same.
local function placeholder_for(name)
  local upper = name:match "^%u" ~= nil
  for c in ("qxzjkvwybgfphmucldrnsaeiot"):gmatch "." do
    if not name:lower():find(c, 1, true) then return (upper and c:upper() or c):rep(9) end
  end
end

--- Where a position in the old text is after a change. `right`: text put in at the position comes before it.
---@param s integer[] row, column, then the end of the old and of the new text, both relative to the start
local function shift(row, col, s, right)
  local srow, scol = s[1], s[2]
  local erow, ecol = srow + s[3], s[3] == 0 and scol + s[4] or s[4]
  local nrow, ncol = srow + s[5], s[5] == 0 and scol + s[6] or s[6]
  if row < srow or (row == srow and col < scol) then return row, col end
  if row == srow and col == scol and not (right and s[3] == 0 and s[4] == 0) then return row, col end
  if row < erow or (row == erow and col < ecol) then
    if right then return nrow, ncol end
    return srow, scol
  end
  if row == erow then return nrow, col - ecol + ncol end
  return row + nrow - erow, col
end

local function now_at(r, row, col, right)
  for _, s in ipairs(r.splices) do
    row, col = shift(row, col, s, right)
  end
  return row, col
end

---@return integer[]? row, column, end row, end column
local function mark_range(buf, id)
  local m = vim.api.nvim_buf_get_extmark_by_id(buf, ns, id, { details = true })
  if m[1] then return { m[1], m[2], m[3].end_row, m[3].end_col } end
end

local function text_of(buf, id)
  local at = mark_range(buf, id)
  if not at or at[1] ~= at[3] then return end
  return vim.api.nvim_buf_get_text(buf, at[1], at[2], at[3], at[4], {})[1], at
end

-- ── The server ──────────────────────────────────────────────────────────────────────────────────────────────────

--- Keep back everything that is sent to a server, in order, until the returned function is called.
---@param client vim.lsp.Client
---@return fun() release
local function hold(client)
  local rpc = client.rpc
  local notify, request = rpc.notify, rpc.request
  local queue, fake, held = {}, 0, true
  rpc.notify = function(...)
    local args = vim.F.pack_len(...)
    queue[#queue + 1] = function() notify(vim.F.unpack_len(args)) end
    return true
  end
  rpc.request = function(method, params, callback, on_reply)
    fake = fake - 1
    local id = fake
    queue[#queue + 1] = function()
      request(
        method,
        params,
        function(err, result) callback(err, result, id) end,
        on_reply and function() on_reply(id) end
      )
    end
    return true, id
  end
  local function release()
    if not held then return end
    held = false
    rpc.notify, rpc.request = notify, request
    for _, send in ipairs(queue) do
      send()
    end
  end
  vim.defer_fn(release, HOLD_MS)
  return release, request
end

local function utf_col(client, line, col) return vim.str_utfindex(line, client.offset_encoding, col, false) end
local function byte_col(client, line, col) return vim.str_byteindex(line, client.offset_encoding, col, false) end

---@param r LiveRename
local function params_of(r, extra)
  return vim.tbl_extend("force", {
    textDocument = { uri = vim.uri_from_bufnr(r.buf) },
    position = { line = r.row, character = utf_col(r.client, r.lines[r.row + 1], r.from) },
  }, extra or {})
end

--- Whether one of the places a name is declared at is the name itself.
---@param r LiveRename
local function declared_here(r, result)
  if not result then return false end
  local uri = vim.uri_from_bufnr(r.buf)
  for _, l in ipairs(vim.islist(result) and result or { result }) do
    local range = l.targetSelectionRange or l.range
    if (l.targetUri or l.uri) == uri and range.start.line == r.row then
      local line = r.lines[r.row + 1]
      if byte_col(r.client, line, range.start.character) == r.from then return true end
    end
  end
  return false
end

--- Read the server's rename. Nil when it is not one that can be typed into: a file would be renamed too, or it does
--- not fit the text (it answered about another version of it).
---@param r LiveRename
---@param result lsp.WorkspaceEdit?
---@return table[]? edits in this file, with their place in the old text
---@return table<string, lsp.TextEdit[]>? others
local function read_plan(r, result)
  if not result then return end
  local by_uri = {}
  for uri, edits in pairs(result.changes or {}) do
    by_uri[uri] = vim.list_extend(by_uri[uri] or {}, edits)
  end
  for _, change in ipairs(result.documentChanges or {}) do
    if change.kind then return end
    local uri = change.textDocument.uri
    by_uri[uri] = vim.list_extend(by_uri[uri] or {}, change.edits)
  end

  local mine, others, own = {}, {}, nil
  local this = vim.uri_from_bufnr(r.buf)
  for uri, edits in pairs(by_uri) do
    for _, e in ipairs(edits) do
      if not e.newText:find(r.placeholder, 1, true) then return end
    end
    if uri ~= this then
      others[uri] = edits
    else
      for _, e in ipairs(edits) do
        local row, line = e.range.start.line, r.lines[e.range.start.line + 1]
        if not line or e.range["end"].line ~= row then return end
        local from = byte_col(r.client, line, e.range.start.character)
        local to = byte_col(r.client, line, e.range["end"].character)
        local old = line:sub(from + 1, to)
        if old ~= "" and not old:find(r.name, 1, true) then return end
        local edit = { row = row, from = from, to = to, old = old, template = e.newText }
        if row == r.row and from <= r.to and to >= r.from then
          -- `left` in `Point { left }` can become `left: new` by putting text next to it.
          if own or from < r.from or to > r.to then return end
          own = edit
          edit.own = r.name:sub(1, from - r.from) .. e.newText .. r.name:sub(to - r.from + 1)
        end
        mine[#mine + 1] = edit
      end
    end
  end
  if own then return mine, others end
end

-- ── Showing it ──────────────────────────────────────────────────────────────────────────────────────────────────

local function fill(r, template, name)
  return (template:gsub(r.placeholder, function() return name end))
end

--- Put a name in all the other places in this file; nil puts back what was there.
---@param r LiveRename
---@param name string?
local function show(r, name)
  if name == r.name then name = nil end
  if r.shown == name then return end
  r.shown = name
  for _, e in ipairs(r.edits) do
    if not e.own then
      local new = name and fill(r, e.template, name) or e.old
      local text, at = text_of(r.buf, e.mark)
      if text and at and text ~= new then
        pcall(vim.cmd.undojoin) -- one undo with the typing
        vim.api.nvim_buf_set_text(r.buf, at[1], at[2], at[3], at[4], { new })
      end
    end
  end
end

local function stop(r)
  if r.release then r.release() end
  if r.restore_undo then r.restore_undo() end
  if r.restore_keys then r.restore_keys() end
  if vim.api.nvim_buf_is_valid(r.buf) then vim.api.nvim_buf_clear_namespace(r.buf, ns, 0, -1) end
  if current == r then current = nil end
end

--- A line where the new name was in use already, close enough to get mixed up.
---@param r LiveRename
---@param name string
---@return integer? 1-based
local function in_use(r, name)
  local ok, parser = pcall(vim.treesitter.get_parser, r.buf, nil, { error = false })
  if not ok or not parser then return end
  local tree = (parser:parse() or {})[1]
  if not tree then return end
  local renamed, first, final = {}, nil, nil
  for _, e in ipairs(r.edits) do
    local at = mark_range(r.buf, e.mark)
    if at then
      renamed[#renamed + 1] = at
      if not first or at[1] < first[1] or (at[1] == first[1] and at[2] < first[2]) then first = at end
      if not final or at[3] > final[3] or (at[3] == final[3] and at[4] > final[4]) then final = at end
    end
  end
  if not first then return end
  local scope = tree:root():descendant_for_range(first[1], first[2], final[3], final[4])
  while scope and scope:parent() and not scope:type():find "function" and not scope:type():find "method" do
    scope = scope:parent() -- the parameters count too
  end
  local found
  local function walk(node)
    if found then return end
    if node:named_child_count() > 0 then
      for child in node:iter_children() do
        walk(child)
      end
    elseif node:type():find "identifier" and not node:type():find "^property" and not node:type():find "^field" then
      if vim.treesitter.get_node_text(node, r.buf) == name then
        local row, col = node:range()
        for _, at in ipairs(renamed) do
          if row == at[1] and col >= at[2] and col <= at[4] then return end
        end
        found = row + 1
      end
    end
  end
  if scope then walk(scope) end
  return found
end

local function plural(n, word) return ("%d %s%s"):format(n, word, n == 1 and "" or "s") end

---@param r LiveRename
---@param name string
local function rename_others(r, name)
  local files, places, changes = 0, 0, {}
  for uri, edits in pairs(r.others) do
    files, places = files + 1, places + #edits
    changes[uri] = vim.tbl_map(function(e) return { range = e.range, newText = fill(r, e.newText, name) } end, edits)
  end
  local function report(extra, level)
    local text = ("%s → %s: %s here%s"):format(r.name, name, plural(#r.edits, "place"), extra)
    local line = in_use(r, name)
    if line then
      text = ("%s\n`%s` was already in use on line %d. Check that the two do not get mixed up."):format(
        text,
        name,
        line
      )
      level = vim.log.levels.WARN
    end
    if r.loading then
      text = ("%s\n%s was still loading the project, so other files can still have `%s`."):format(
        text,
        r.client.name,
        r.name
      )
      level = vim.log.levels.WARN
    end
    if level then
      vim.notify(text, level, { title = "Rename" })
    else
      vim.api.nvim_echo({ { text } }, false, {})
    end
  end
  last = { [r.buf] = vim.api.nvim_buf_get_changedtick(r.buf) }
  if files == 0 then return report "" end
  local function apply()
    vim.lsp.util.apply_workspace_edit({ changes = changes }, r.client.offset_encoding)
    for uri in pairs(changes) do
      local buf = vim.uri_to_bufnr(uri)
      last[buf] = vim.api.nvim_buf_get_changedtick(buf)
    end
    report(
      (", %s in %s. Not saved yet: `:wa` saves all, `:LiveRename undo` takes it back everywhere."):format(
        plural(places, "place"),
        plural(files, "other file")
      ),
      vim.log.levels.INFO
    )
  end
  if r.asked or files <= MANY_FILES then return apply() end
  vim.ui.select({ "Yes", "No, only here" }, {
    prompt = ("Rename %s to %s in %d other files too?"):format(r.name, name, files),
  }, function(_, choice)
    if choice == 1 then
      apply()
    else
      report ""
    end
  end)
end

--- The typing is over.
---@param r LiveRename
local function finish(r)
  r.done = true
  if not r.own then return end -- typed so fast that it has not begun
  if not r.final then
    local text = text_of(r.buf, r.own)
    r.final = text and typed_name(text) or nil
  end
  if not r.edits then return end -- the answer is still coming
  local name = r.final
  show(r, name)
  if name and name ~= r.name then
    for _, e in ipairs(r.edits) do
      -- `{ size }` renamed with the key: the name itself needs more than the new name.
      if e.own and e.own ~= r.placeholder then
        local text, at = text_of(r.buf, r.own)
        if text == name and at then
          pcall(vim.cmd.undojoin)
          vim.api.nvim_buf_set_text(r.buf, at[1], at[2], at[3], at[4], { fill(r, e.own, name) })
        end
      end
    end
    rename_others(r, name)
  end
  stop(r)
end

---@param r LiveRename
local function set_mark(r, row, from, end_row, to, hl)
  return vim.api.nvim_buf_set_extmark(r.buf, ns, row, from, {
    end_row = end_row,
    end_col = to,
    right_gravity = false,
    end_right_gravity = true,
    hl_group = hl,
  })
end

--- Mark the name being typed, wherever it is by now.
---@param r LiveRename
local function mark_own(r)
  local row, from = now_at(r, r.row, r.from, false)
  local end_row, to = now_at(r, r.row, r.to, true)
  if row ~= end_row or to < from then return false end
  local ok, id = pcall(set_mark, r, row, from, row, to)
  r.own = ok and id or nil
  return ok
end

--- The server's answer is in: mark all the places.
---@param r LiveRename
---@return boolean
local function place(r, result)
  local edits, others = read_plan(r, result)
  if not edits or (#edits == 1 and next(others) == nil and not r.loading) then return false end
  for _, e in ipairs(edits) do
    if e.own then
      if not r.asked and e.own ~= r.placeholder then return false end -- `const { data } = ...`: another field
      e.mark = r.own
    else
      local row, from = now_at(r, e.row, e.from, false)
      local end_row, to = now_at(r, e.row, e.to, false)
      local ok, text = pcall(vim.api.nvim_buf_get_text, r.buf, row, from, end_row, to, {})
      if not ok or text[1] ~= e.old then return false end -- it was changed in the meantime
      e.mark = set_mark(r, row, from, end_row, to, "LiveRename")
    end
  end
  r.edits, r.others = edits, others
  -- Accepting a completion is its own undo step in blink. The other places have the name from its preview by then,
  -- so that undo would change the name and not them.
  local ok, blink = pcall(require, "blink.cmp.config")
  if ok and blink.completion.accept.create_undo_point then
    blink.completion.accept.create_undo_point = false
    r.restore_undo = function()
      r.restore_undo = nil
      blink.completion.accept.create_undo_point = true
    end
  end
  return true
end

---@param r LiveRename
local function follow(r)
  if not r.edits or r.done then return end
  local text = text_of(r.buf, r.own)
  if text then
    show(r, typed_name(text))
  else
    finish(r) -- it became more than one line
  end
end

-- ── Starting ────────────────────────────────────────────────────────────────────────────────────────────────────

--- Whether a server has not read the whole project yet. It answers all the same, with the places it knows so far:
--- TypeScript found 1 of 11 for the first 15 seconds in a large project.
---@param client vim.lsp.Client
local function is_loading(client)
  for _, title in pairs(client.progress.pending or {}) do
    title = tostring(title):lower()
    for _, word in ipairs {
      "initializing",
      "analyzing",
      "loading",
      "indexing",
      "fetching",
      "building",
      "setting up",
      "scan",
    } do
      if title:find(word, 1, true) then return true end
    end
  end
  return false
end

local function rename_client(buf)
  for _, c in ipairs(vim.lsp.get_clients { bufnr = buf, method = "textDocument/rename" }) do
    if c:supports_method("textDocument/definition", buf) then return c end
  end
end

local function in_snippet(buf)
  if vim.snippet.active() then return true end
  local luasnip = package.loaded["luasnip.session"]
  return luasnip ~= nil and luasnip.current_nodes ~= nil and luasnip.current_nodes[buf] ~= nil
end

--- A name is being changed: find out whether it is declared here, and what goes with it.
---@param r LiveRename
---@param request function sends right away, past `hold`
local function look_up(r, request)
  r.loading = is_loading(r.client)
  vim.defer_fn(function()
    if current ~= r or r.edits then return end
    local name = r.own and vim.api.nvim_buf_is_loaded(r.buf) and typed_name(text_of(r.buf, r.own) or "")
    stop(r)
    if not name or name == r.name then return end
    local text = "%s did not answer in time (is it still loading?), so only this `%s` was changed. "
      .. "To rename the others too: undo, and try again."
    vim.notify(text:format(r.client.name, r.name), vim.log.levels.WARN, { title = "Rename" })
  end, ANSWER_MS)
  local function answer(fn)
    return vim.schedule_wrap(function(err, result)
      if current ~= r then return end
      if err or not vim.api.nvim_buf_is_loaded(r.buf) or not fn(result) then stop(r) end
    end)
  end
  request(
    "textDocument/definition",
    params_of(r),
    answer(function(definition)
      if not declared_here(r, definition) then return false end
      request(
        "textDocument/rename",
        params_of(r, { newName = r.placeholder }),
        answer(function(result)
          r.release()
          if not place(r, result) then return false end
          if r.done then
            -- Only if the name is still what it was when the typing ended.
            if typed_name(text_of(r.buf, r.own) or "") ~= r.final then return false end
            finish(r)
          else
            follow(r)
          end
          return true
        end)
      )
      return true
    end)
  )
end

--- The first change of a stretch of typing, as Neovim reports it, before the language server hears of it.
local function on_first_change(buf, row, from, to, splice)
  local lines = shadows[buf]
  local line = lines[row + 1]
  if not line then return end
  -- `caw` also takes the space after the name, or the one before it.
  local gone = line:sub(from + 1, to)
  if gone:match "%S" then
    from, to = from + #gone:match "^%s*", to - #gone:match "%s*$"
  end
  local start, stop_at = name_at(line, from, to)
  if not start or not stop_at then return end
  local client = rename_client(buf)
  local name = line:sub(start + 1, stop_at)
  local placeholder = placeholder_for(name)
  if not client or not placeholder or modifiers[name] then return end
  ---@type LiveRename
  local r = {
    buf = buf,
    client = client,
    name = name,
    placeholder = placeholder,
    row = row,
    from = start,
    to = stop_at,
    lines = vim.list_slice(lines),
    splices = { splice },
  }
  local request
  r.release, request = hold(client)
  current = r

  local function begin(tries)
    if current ~= r then return end
    if not r.inserted and vim.api.nvim_get_mode().mode:sub(1, 1) ~= "i" then
      -- `x`, undo, a formatter. A motion plugin can take a moment to get to insert mode.
      if tries > 0 then
        return vim.defer_fn(function() begin(tries - 1) end, 10)
      end
      seen[buf].used = false
      return stop(r)
    end
    local here = vim.api.nvim_get_current_buf() == buf and vim.api.nvim_win_get_cursor(0)[1] - 1 == row
    if not (here or r.done) or in_snippet(buf) or vim.uv.now() - block_left < 100 or not mark_own(r) then
      return stop(r)
    end
    if r.done then finish(r) end
    look_up(r, request)
  end
  vim.schedule(function() begin(3) end)
end

local function on_bytes(_, buf, tick, row, col, _, old_row, old_col, _, new_row, new_col)
  local splice = { row, col, old_row, old_col, new_row, new_col }
  if current then
    if current.buf == buf and not current.edits then table.insert(current.splices, splice) end
    seen[buf].tick = tick
    return
  end
  local s = seen[buf]
  s.tick = tick
  -- What a macro or `.` types is only what it typed the first time.
  if s.used or not M.auto or vim.fn.reg_executing() ~= "" or typed == "." then return end
  s.used = true
  if old_row == 0 and new_row == 0 and vim.api.nvim_get_current_buf() == buf then
    on_first_change(buf, row, col, col + old_col, splice)
  end
  if not current then
    vim.schedule(function()
      if vim.api.nvim_get_mode().mode:sub(1, 1) ~= "i" then s.used = false end
    end)
  end
end

---@param buf integer
local function attach(buf)
  if shadows[buf] or vim.bo[buf].buftype ~= "" or vim.b[buf].large_buf then return end
  local function read() shadows[buf] = vim.api.nvim_buf_get_lines(buf, 0, -1, true) end
  read()
  seen[buf] = { used = false, tick = 0 }
  vim.api.nvim_buf_attach(buf, false, {
    on_bytes = on_bytes,
    -- Neovim reports the bytes first, so the shadow is still the old text there.
    on_lines = function(_, _, _, first, last_old, last_new)
      local new = vim.api.nvim_buf_get_lines(buf, first, last_new, true)
      local lines = shadows[buf]
      if last_new == last_old then
        for i, l in ipairs(new) do
          lines[first + i] = l
        end
      else
        local out = vim.list_slice(lines, 1, first)
        vim.list_extend(out, new)
        shadows[buf] = vim.list_extend(out, lines, last_old + 1)
      end
    end,
    on_reload = function()
      read()
      if current and current.buf == buf then vim.schedule_wrap(stop)(current) end
    end,
    on_detach = function()
      shadows[buf], seen[buf] = nil, nil
      if current and current.buf == buf then current = nil end
    end,
  })
end

--- Enter ends a rename that was started with the key, and Ctrl-C calls it off.
---@param r LiveRename
local function session_keys(r)
  local saved = {}
  local function map(lhs, fn)
    local old = vim.api.nvim_buf_call(r.buf, function() return vim.fn.maparg(lhs, "i", false, true) end)
    saved[lhs] = old.buffer == 1 and old or false
    vim.keymap.set("i", lhs, fn, { buffer = r.buf, expr = true, replace_keycodes = true })
  end
  map("<CR>", function() return "<Esc>" end)
  map("<C-c>", function()
    r.cancelled = true
    return "<Esc>"
  end)
  r.restore_keys = function()
    r.restore_keys = nil
    if not vim.api.nvim_buf_is_valid(r.buf) then return end
    for lhs, old in pairs(saved) do
      pcall(vim.keymap.del, "i", lhs, { buffer = r.buf })
      if old then vim.api.nvim_buf_call(r.buf, function() vim.fn.mapset("i", false, old) end) end
    end
  end
end

--- Rename what is under the cursor, wherever it is used.
---@param ready fun(ok: boolean)? called when the name is selected, or when it will not be
function M.start(ready)
  ready = ready or function() end
  local buf = vim.api.nvim_get_current_buf()
  local pos = vim.api.nvim_win_get_cursor(0)
  local line = vim.api.nvim_get_current_line()
  local client = rename_client(buf)
  local under = line:sub(pos[2] + 1, pos[2] + 1):match(ident)
  local from, to = nil, nil
  if under then
    from, to = name_at(line, pos[2], pos[2])
  end
  if current then stop(current) end
  if not client or not from or not to then
    ready(false)
    if #vim.lsp.get_clients { bufnr = buf, method = "textDocument/rename" } > 0 then return M.fallback() end
    return vim.notify("No language server here can rename", vim.log.levels.INFO, { title = "Rename" })
  end
  attach(buf)
  local name = line:sub(from + 1, to)
  ---@type LiveRename
  local r = {
    buf = buf,
    client = client,
    name = name,
    placeholder = assert(placeholder_for(name)),
    row = pos[1] - 1,
    from = from,
    to = to,
    lines = vim.api.nvim_buf_get_lines(buf, 0, -1, true),
    splices = {},
    asked = true,
  }
  current = r
  r.loading = is_loading(client)
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  client:request("textDocument/rename", params_of(r, { newName = r.placeholder }), function(err, result)
    if current ~= r then return ready(false) end
    if
      vim.api.nvim_get_current_buf() ~= buf
      or vim.api.nvim_buf_get_changedtick(buf) ~= tick
      or vim.api.nvim_get_mode().mode ~= "n"
    then
      stop(r)
      return ready(false)
    end
    if err or not result then
      stop(r)
      ready(false)
      local why = err and err.message or "nothing to rename here"
      return vim.notify(why, vim.log.levels.INFO, { title = "Rename" })
    end
    if not mark_own(r) or not place(r, result) then
      -- One place only, or something this cannot show, like a file that is renamed too.
      stop(r)
      ready(false)
      return M.fallback()
    end
    session_keys(r)
    vim.api.nvim_win_set_cursor(0, { r.row + 1, from })
    local more = vim.fn.strchars(name) - 1
    -- Selected as in other editors: typing replaces it, and an arrow key or Esc keeps it.
    vim.api.nvim_feedkeys(vim.keycode("v" .. (more > 0 and more .. "l" or "") .. "<C-g>"), "n", false)
    ready(true)
  end, buf)
end

--- For the renames that cannot be typed in place.
function M.fallback() vim.lsp.buf.rename() end

--- Take the last rename back in every file it changed, unless a file was changed again since.
function M.undo()
  if not last then return vim.notify("There is no rename to undo", vim.log.levels.INFO, { title = "Rename" }) end
  local undone, changed = 0, {}
  for buf, tick in pairs(last) do
    if vim.api.nvim_buf_is_loaded(buf) and vim.api.nvim_buf_get_changedtick(buf) == tick then
      vim.api.nvim_buf_call(buf, function() vim.cmd "silent undo" end)
      undone = undone + 1
    else
      changed[#changed + 1] = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ":.")
    end
  end
  last = nil
  local text = ("Undone in %s"):format(plural(undone, "file"))
  if #changed > 0 then text = text .. ". Changed since, so left alone: " .. table.concat(changed, ", ") end
  vim.notify(text, #changed > 0 and vim.log.levels.WARN or vim.log.levels.INFO, { title = "Rename" })
end

function M.toggle()
  M.auto = not M.auto
  vim.notify(
    M.auto and "Editing a name where it is declared renames it everywhere" or "Only <Leader>lr renames",
    vim.log.levels.INFO,
    { title = "Rename" }
  )
end

function M.setup()
  vim.api.nvim_set_hl(0, "LiveRename", { default = true, link = "LspReferenceWrite" })
  local group = vim.api.nvim_create_augroup("live_rename", { clear = true })
  local function on(event, callback, pattern)
    vim.api.nvim_create_autocmd(event, { group = group, pattern = pattern, callback = callback })
  end
  on("LspAttach", function(args)
    if rename_client(args.buf) then attach(args.buf) end
  end)
  on({ "TextChangedI", "TextChangedP" }, function(args)
    if current and current.buf == args.buf then follow(current) end
  end)
  on("CursorMovedI", function(args)
    local s = seen[args.buf]
    if not s then return end
    if current then
      -- Gone from the name: that rename is over, the typing is not.
      local at = current.buf == args.buf and current.own and mark_range(args.buf, current.own)
      local pos = vim.api.nvim_win_get_cursor(0)
      if at and (pos[1] - 1 < at[1] or pos[1] - 1 > at[3]) then finish(current) end
    elseif s.tick ~= vim.api.nvim_buf_get_changedtick(args.buf) then
      s.tick = vim.api.nvim_buf_get_changedtick(args.buf)
    else
      s.used = false -- moved without typing, so what comes next is a new edit
    end
  end)
  vim.on_key(function(_, key)
    if key and key ~= "" then typed = key end
  end, ns)
  on("ModeChanged", function() block_left = vim.uv.now() end, "\22:*")
  on("ModeChanged", function(args)
    local s = seen[args.buf]
    local r = current
    local from, to = vim.v.event.old_mode:sub(1, 1), vim.v.event.new_mode:sub(1, 1)
    if to == "i" and r then r.inserted = true end
    if to == "i" or not (from == "i" or from == "s") or vim.v.event.new_mode:sub(1, 2) == "ni" then return end
    if s and from == "i" then s.used = false end
    if not r or r.buf ~= args.buf then return end
    if r.cancelled and r.edits then
      show(r, nil)
      local text, at = text_of(r.buf, r.own)
      if text and at and text ~= r.name then
        pcall(vim.cmd.undojoin)
        vim.api.nvim_buf_set_text(r.buf, at[1], at[2], at[3], at[4], { r.name })
      end
      stop(r)
    else
      finish(r)
    end
  end)
  vim.api.nvim_create_user_command("LiveRename", function(c)
    local run = { undo = M.undo, toggle = M.toggle }
    if run[c.args] then
      run[c.args]()
    else
      M.start()
    end
  end, { nargs = "?", complete = function() return { "undo", "toggle" } end, desc = "Rename as you type" })
end

return M
