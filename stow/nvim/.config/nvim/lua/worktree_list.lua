-- The worktrees of a project as a list you edit like text, in the way of oil.nvim:
-- add a line to make one, delete a line to remove one, then save. Oil itself can't do this: it does not allow
-- a "/" in a name, and takes a line it can't read for a deleted one.
local worktrees = require "worktrees"

local M = {}

local ns = vim.api.nvim_create_namespace "worktree_list"
local hints = vim.api.nvim_create_namespace "worktree_list_hints"
local BESIDE_NAME = 4

---@class WorktreeListState
---@field dir string
---@field repo WorktreeRepo
---@field shown table<string, Worktree>
---@field marks table<integer, string>
---@field all boolean also show the ones without a branch
---@field rule BranchRule? what the project wants new branches to be called
---@field known table<string, boolean>? the branches that exist
---@field drawn integer goes up with every drawing, so that late answers of an old one are dropped

local states = {} ---@type table<integer, WorktreeListState>
local working = 0

function M.busy() return working > 0 end

---@param text string
---@param level integer?
local function say(text, level) vim.notify(text, level, { title = "Worktrees" }) end

---@param buf integer
local function show_status(buf)
  local state = states[buf]
  local drawn, base, claude = state.drawn, nil, worktrees.claude_roots()
  local rows = vim.tbl_keys(state.marks)
  table.sort(rows)
  local width = 0
  for _, id in ipairs(rows) do
    width = math.max(width, vim.api.nvim_strwidth(state.marks[id]))
  end
  local function work()
    base = base or worktrees.base(state.repo)
    while #rows > 0 do
      local id = table.remove(rows, 1)
      local label = state.marks[id]
      local parts = worktrees.status(state.repo, state.shown[label], base, claude)
      if not vim.api.nvim_buf_is_valid(buf) or states[buf] ~= state or state.drawn ~= drawn then return end
      local at = vim.api.nvim_buf_get_extmark_by_id(buf, ns, id, { details = true })
      if at[1] and not at[3].invalid then
        local chunks = { { (" "):rep(width - vim.api.nvim_strwidth(label) + BESIDE_NAME) } }
        for i, part in ipairs(parts) do
          if i > 1 then chunks[#chunks + 1] = { " · ", "NonText" } end
          chunks[#chunks + 1] = { part.text, part.warn and "DiagnosticWarn" or "Comment" }
        end
        vim.api.nvim_buf_set_extmark(buf, ns, at[1], 0, {
          id = id,
          end_col = at[3].end_col,
          virt_text = chunks,
          virt_text_pos = "eol",
          invalidate = true,
          undo_restore = true,
        })
        -- After a yes/no question the screen can wait for a key before it shows this
        vim.api.nvim__redraw { buf = buf, valid = false, flush = true }
      end
    end
  end
  -- A few at a time: a big project has dozens, and each needs a look at all its files
  for _ = 1, 6 do
    worktrees.async(work)
  end
end

--- Say beside each line you add what it will do, or why the name is not allowed.
---@param buf integer
local function show_hints(buf)
  local state = states[buf]
  if not state or not state.known then return end
  vim.api.nvim_buf_clear_namespace(buf, hints, 0, -1)
  local typing = vim.api.nvim_get_mode().mode:sub(1, 1) == "i"
  local row = typing and vim.api.nvim_win_get_cursor(0)[1]
  for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
    local name = vim.trim(line)
    if name ~= "" and not state.shown[name] then
      local text, group = "new branch", "DiagnosticOk"
      if state.known[name] then
        text = "opens the branch that exists"
      elseif state.rule and not state.rule.allows(name) then
        -- Half a name is not a mistake yet
        text, group = state.rule.help, row == i and "Comment" or "DiagnosticWarn"
      end
      vim.api.nvim_buf_set_extmark(buf, hints, i - 1, 0, {
        virt_text = { { (" "):rep(BESIDE_NAME) .. text, group } },
        virt_text_pos = "eol",
      })
    end
  end
end

---@param buf integer
---@param cursor_on string?
local function draw(buf, cursor_on)
  local state = states[buf]
  local repo = worktrees.repo(state.dir)
  if not repo then return say("Not in a git repository", vim.log.levels.WARN) end
  state.repo, state.shown, state.marks, state.drawn = repo, {}, {}, state.drawn + 1

  local lines, hidden = {}, 0
  for _, tree in ipairs(repo.trees) do
    if tree.main or tree.branch or state.all then
      lines[#lines + 1] = tree.label
      state.shown[tree.label] = tree
    else
      hidden = hidden + 1
    end
  end
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  for i, label in ipairs(lines) do
    -- Follows the line around, so that a changed name is not taken for a deleted and a new one
    local id =
      vim.api.nvim_buf_set_extmark(buf, ns, i - 1, 0, { end_col = #label, invalidate = true, undo_restore = true })
    state.marks[id] = label
  end
  vim.bo[buf].modified = false
  local win = vim.fn.bufwinid(buf)
  if win ~= -1 then
    local help = " %#Title#"
      .. vim.fs.basename(repo.main)
      .. "%#Comment#  Enter opens · new line = new worktree · dd removes · :w saves · q closes"
    if hidden > 0 then help = help .. (" · g. shows %d without a branch"):format(hidden) end
    vim.wo[win][0].winbar = help
    for i, label in ipairs(lines) do
      if label == cursor_on then vim.api.nvim_win_set_cursor(win, { i, 0 }) end
    end
  end
  show_status(buf)
  worktrees.async(function()
    local rule, known = worktrees.rule(repo), worktrees.branches(repo)
    if states[buf] ~= state or state.repo ~= repo then return end
    state.rule, state.known = rule, known
    show_hints(buf)
  end)
end

---@param buf integer
---@return { new: string[], removed: Worktree[] }?
---@return string? problem
local function changes(buf)
  local state = states[buf]
  local lines, seen, new = vim.api.nvim_buf_get_lines(buf, 0, -1, false), {}, {}
  for i, line in ipairs(lines) do
    local name = vim.trim(line)
    if seen[name] then return nil, name .. " is in the list twice" end
    if name ~= "" then
      seen[name] = i
      if not state.shown[name] then new[#new + 1] = name end
    end
  end
  local removed = {}
  for id, label in vim.spairs(state.marks) do
    if not seen[label] then
      local at = vim.api.nvim_buf_get_extmark_by_id(buf, ns, id, { details = true })
      local now = at[1] and not at[3].invalid and vim.trim(lines[at[1] + 1] or "") or ""
      if now ~= "" and not state.shown[now] then
        return nil,
          ("%s became %s. Changing the name of a branch is not done here: u takes it back."):format(label, now)
      end
      removed[#removed + 1] = state.shown[label]
    end
  end
  return { new = new, removed = removed }
end

--- Do what the edited list says, after a yes.
---@param buf integer
---@param done fun(created: Worktree?)?
local function save(buf, done)
  if M.busy() then return say "Still working on the last change" end
  local todo, problem = changes(buf)
  if not todo then
    return say(problem --[[@as string]], vim.log.levels.WARN)
  end
  local state = states[buf]
  local repo = state.repo
  working = working + 1

  local function apply()
    local question, removable = {}, {}
    for _, name in ipairs(todo.new) do
      local bad = worktrees.bad_name(repo, name)
      if bad then return say(bad, vim.log.levels.WARN) end
      question[#question + 1] = "Create " .. name
    end
    for _, tree in ipairs(todo.removed) do
      local reason = worktrees.why_keep(tree)
      if reason then
        say(("Keeping %s: %s"):format(tree.label, reason), vim.log.levels.WARN)
      else
        removable[#removable + 1] = tree
        local line = "Remove " .. tree.label
        local extra = tree.gone and {} or worktrees.also_deletes(repo.main, tree)
        if #extra > 0 then
          local more = #extra > 5 and (" and %d more"):format(#extra - 5) or ""
          line = line .. "\n    also deletes, not in git: " .. table.concat(vim.list_slice(extra, 1, 5), ", ") .. more
        end
        question[#question + 1] = line
      end
    end
    if #question > 0 and vim.fn.confirm(table.concat(question, "\n"), "&Yes\n&No", 2) ~= 1 then return end

    local created
    for _, tree in ipairs(removable) do
      local ok, note = worktrees.remove(repo, tree)
      say(
        ok and ("Removed %s, %s"):format(tree.label, note) or ("Keeping %s: %s"):format(tree.label, note),
        not ok and vim.log.levels.WARN or nil
      )
    end
    for _, name in ipairs(todo.new) do
      say("Making a worktree for " .. name)
      local tree, note = worktrees.create(repo, name)
      say(name .. ": " .. note, not tree and vim.log.levels.ERROR or nil)
      created = tree or created
    end
    if vim.api.nvim_buf_is_valid(buf) then draw(buf, created and created.label) end
    return created
  end

  worktrees.async(function()
    local ok, created = xpcall(apply, debug.traceback)
    working = working - 1
    if not ok then
      return say(created --[[@as string]], vim.log.levels.ERROR)
    end
    if created and done then done(created) end
  end)
end

--- Leave the list. A Neovim that was only started for the list (`wt`) is done then.
---@param buf integer
local function close(buf)
  if vim.g.worktree_list_only then return vim.cmd.qa() end
  if not vim.api.nvim_buf_is_valid(buf) then return end
  local before = vim.fn.bufnr "#"
  if before > 0 and before ~= buf and vim.api.nvim_buf_is_valid(before) then
    vim.cmd.buffer(before)
  else
    vim.cmd.enew()
  end
end

---@param buf integer
---@param here boolean?
local function open(buf, here)
  local name = vim.trim(vim.api.nvim_get_current_line())
  if name == "" then return end
  local function go(tree)
    worktrees.async(function()
      if worktrees.open(states[buf].repo, tree, here) then close(buf) end
    end)
  end
  local tree = states[buf].shown[name]
  if tree then return go(tree) end
  save(buf, go)
end

--- The file tree has the focus after `nvim .`, and does not let anything else into its window.
local function leave_the_tree()
  if vim.bo.filetype ~= "neo-tree" then return end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local kind = vim.bo[vim.api.nvim_win_get_buf(win)].buftype
    if (kind == "" or kind == "acwrite") and vim.api.nvim_win_get_config(win).relative == "" then
      return vim.api.nvim_set_current_win(win)
    end
  end
  vim.cmd "topleft vnew"
end

--- Show the list for the project that `dir` is in.
---@param dir string
function M.show(dir)
  local repo = worktrees.repo(dir)
  if not repo then return say("There is no git project here", vim.log.levels.WARN) end
  leave_the_tree()
  local name = "worktrees://" .. repo.main
  local buf = vim.fn.bufnr("^" .. name .. "$")
  if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) then
    vim.cmd.buffer(buf)
    if not vim.bo[buf].modified then draw(buf) end
    return
  end

  buf = vim.api.nvim_create_buf(false, false)
  vim.api.nvim_buf_set_name(buf, name)
  vim.bo[buf].buftype = "acwrite"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  states[buf] = { dir = repo.main, repo = repo, shown = {}, marks = {}, all = false, drawn = 0 }
  vim.api.nvim_create_autocmd("BufWriteCmd", { buffer = buf, callback = function() save(buf) end })
  vim.api.nvim_create_autocmd("BufWipeout", { buffer = buf, callback = function() states[buf] = nil end })
  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "InsertLeave" }, {
    buffer = buf,
    callback = function() show_hints(buf) end,
  })
  local function map(lhs, desc, fn) vim.keymap.set("n", lhs, fn, { buffer = buf, desc = desc, nowait = true }) end
  map("<CR>", "Open this worktree", function() open(buf) end)
  map("g<CR>", "Open this worktree in this Neovim", function() open(buf, true) end)
  map("q", "Close the list", function() close(buf) end)
  map("g.", "Show or hide the ones without a branch", function()
    if vim.bo[buf].modified then return say "Save or undo your changes first" end
    states[buf].all = not states[buf].all
    draw(buf)
  end)
  vim.cmd.buffer(buf)
  vim.bo[buf].filetype = "worktrees"
  draw(buf)
end

return M
