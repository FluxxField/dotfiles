-- Errors under the code: one line each, and the full text while the cursor is on that line.
-- Warnings and hints show only while the cursor is on their line. <Leader>uV turns all of it off and on.
--
-- Neovim draws the lines itself (`virtual_lines`); this only decides what it gets to draw.

local M = {}

local HOOK = 6 -- the width of "└──── "
local ROOM = 60 -- columns of text to make room for when the code is far to the right
local WIDEST = 100

local drawn = {} ---@type table<integer, string> what each buffer was last drawn for

--- The window a buffer is read in, unless a side by side diff has it: extra lines would push its two sides apart.
---@param buf integer
---@return integer?
local function window_of(buf)
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    if vim.wo[win].diff or vim.wo[win].scrollbind then return end
  end
  local win = vim.api.nvim_get_current_win()
  if vim.api.nvim_win_get_buf(win) == buf then return win end
  win = vim.fn.bufwinid(buf)
  return win ~= -1 and win or nil
end

--- Peer's explanation of an error stands in for it.
---@param buf integer
---@param row integer
local function explained(buf, row)
  local peer = package.loaded["peer.notes"]
  return peer ~= nil and peer.explained(buf, row)
end

--- What the drawing depends on, apart from the errors themselves.
---@param buf integer
local function state_of(buf)
  local win = window_of(buf)
  if not win then return { key = "" } end
  local row = vim.api.nvim_win_get_cursor(win)[1] - 1
  local width = vim.api.nvim_win_get_width(win) - vim.fn.getwininfo(win)[1].textoff
  local here = #vim.diagnostic.get(buf, { lnum = row }) > 0
  local key = ("%d %s %s"):format(width, here and row or "-", here and explained(buf, row))
  return { win = win, row = row, width = width, key = key }
end

--- Break one line of a message between words. What follows the first line keeps its indent.
---@param text string
---@param width integer
---@return string[]
local function wrap(text, width)
  local indent = text:match "^%s*"
  if #indent > width / 2 then indent = "" end
  local out, line = {}, nil
  for word in text:gmatch "%S+" do
    if line and vim.api.nvim_strwidth(line .. " " .. word) <= width then
      line = line .. " " .. word
    else
      if line then out[#out + 1] = line end
      line = indent .. word
      while vim.api.nvim_strwidth(line) > width do
        local fits = vim.fn.strcharlen(line)
        while fits > 1 and vim.api.nvim_strwidth(vim.fn.strcharpart(line, 0, fits)) > width do
          fits = fits - 1
        end
        out[#out + 1] = vim.fn.strcharpart(line, 0, fits)
        line = vim.fn.strcharpart(line, fits)
      end
    end
  end
  if line and line ~= "" then out[#out + 1] = line end
  return out
end

--- Where Neovim hangs the line for a byte column (from 0): under the last cell of a tab.
---@param win integer
---@param row integer
---@param col integer
local function screen_col(win, row, col) return math.max(vim.fn.virtcol({ row + 1, col + 1 }, false, win) - 1, 0) end

--- What Neovim should draw for these diagnostics.
---@param buf integer
---@param diagnostics vim.Diagnostic[]
---@return vim.Diagnostic[]
function M.lines(buf, diagnostics)
  local at = state_of(buf)
  drawn[buf] = at.key
  if not at.win then return {} end
  local out = {}
  for _, d in ipairs(diagnostics) do
    local open = d.lnum == at.row
    local wanted = open or d.severity == vim.diagnostic.severity.ERROR
    if wanted and not explained(buf, d.lnum) then
      local col = d.col
      local shown = screen_col(at.win, d.lnum, col)
      local left = math.max(at.width - HOOK - ROOM, 0)
      if shown > left then
        col = math.max(vim.fn.virtcol2col(at.win, d.lnum + 1, left + 1) - 1, 0)
        shown = screen_col(at.win, d.lnum, col)
      end
      local width = math.max(math.min(at.width - shown - HOOK - 1, WIDEST), 10)
      local text = {}
      if open then
        for _, line in ipairs(vim.split(d.message, "\n")) do
          vim.list_extend(text, wrap(line, width))
        end
        if d.code and #text > 0 then
          vim.list_extend(text, wrap(("%s %s"):format(d.source or "code", d.code), width))
        end
      else
        local first, rest = vim.trim(d.message):match "^([^\n]*)(.*)$"
        local parts = wrap(first, width - 2)
        text[1] = (parts[1] or "") .. ((#parts > 1 or rest:find "%S") and " …" or "")
      end
      out[#out + 1] = vim.tbl_extend("force", d, {
        col = col,
        end_lnum = d.lnum, -- under the line where it starts, not where it ends
        message = table.concat(text, "\n"),
      })
    end
  end
  return out
end

--- Draw again if the cursor went to or left a line with errors, or the window changed.
---@param buf integer
---@param force? boolean
function M.refresh(buf, force)
  if not vim.api.nvim_buf_is_loaded(buf) or not vim.diagnostic.config().virtual_lines then return end
  if not vim.diagnostic.is_enabled { bufnr = buf } or #vim.diagnostic.get(buf) == 0 then return end
  if force or drawn[buf] ~= state_of(buf).key then vim.diagnostic.show(nil, buf) end
end

function M.setup()
  local builtin = vim.diagnostic.handlers.virtual_lines
  vim.diagnostic.handlers.virtual_lines = {
    show = function(ns, buf, diagnostics, opts)
      opts = vim.tbl_extend("force", opts or {}, {
        virtual_lines = { format = function(d) return d.message end, overflow = "trunc" },
      })
      builtin.show(ns, buf, M.lines(buf, diagnostics), opts)
    end,
    hide = builtin.hide,
  }

  local group = vim.api.nvim_create_augroup("error_lines", { clear = true })
  local timer = assert(vim.uv.new_timer())
  -- A short wait, so that running down a file does not open and close every error on the way.
  vim.api.nvim_create_autocmd({ "CursorMoved", "InsertLeave", "BufEnter" }, {
    group = group,
    desc = "Open the errors of this line, close the others",
    callback = function()
      timer:start(
        120,
        0,
        vim.schedule_wrap(function()
          if vim.api.nvim_get_mode().mode:sub(1, 1) ~= "i" then M.refresh(vim.api.nvim_get_current_buf()) end
        end)
      )
    end,
  })
  local function all_visible(force)
    local seen = {}
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local buf = vim.api.nvim_win_get_buf(win)
      if not seen[buf] then M.refresh(buf, force) end
      seen[buf] = true
    end
  end
  vim.api.nvim_create_autocmd({ "WinResized", "BufWinEnter", "WinEnter", "TabEnter" }, {
    group = group,
    desc = "Fit the error lines to the window",
    callback = vim.schedule_wrap(function() all_visible() end),
  })
  vim.api.nvim_create_autocmd("OptionSet", {
    group = group,
    pattern = { "diff", "scrollbind" },
    desc = "No error lines in a side by side diff",
    callback = vim.schedule_wrap(function() all_visible() end),
  })
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "PeerExplained",
    desc = "Leave out the errors peer has explained",
    callback = vim.schedule_wrap(function() all_visible(true) end),
  })
  vim.api.nvim_create_autocmd("BufWipeout", { group = group, callback = function(args) drawn[args.buf] = nil end })
end

return M
