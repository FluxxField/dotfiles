-- Shows what is wrong with a commit message while you write it, instead of after you saved it.
--
-- There are no rules here. It hands the message so far to the project's own commit-msg hook, the one git runs when
-- you save, and shows what that says. So it can't disagree with git, and a project without that hook stays quiet.
local M = {}

local ns = vim.api.nvim_create_namespace "commit_message"
local WAIT = 300 -- ms without typing

--- The folder a commit is made in, from the message file git opened.
---@param file string
---@return string?
local function worktree(file)
  local git_dir = vim.fs.dirname(file)
  local link = io.open(git_dir .. "/gitdir", "r") -- only a linked worktree has it
  if link then
    local path = link:read "*l"
    link:close()
    return path and vim.fs.dirname(path)
  end
  return vim.fs.basename(git_dir) == ".git" and vim.fs.dirname(git_dir) or nil
end

--- What a hook printed, as problems. Handles commitlint, and `commit-msg: ...` lines of a script.
---@param output string
---@param lines string[] the message
---@return vim.Diagnostic.Set[]
function M.problems(output, lines)
  local first, longest = 1, nil
  for i, line in ipairs(lines) do
    if line:find "%S" and not line:find "^#" then
      first = i
      break
    end
  end
  for i = first + 1, #lines do
    if lines[i]:find ">8" then break end
    if not lines[i]:find "^#" and (not longest or #lines[i] > #lines[longest]) then longest = i end
  end

  local out, marked, named = {}, output:find "✖" ~= nil, ("\n" .. output):find "\ncommit%-msg: " ~= nil
  for line in vim.gsplit(output:gsub("\27%[[%d;]*m", ""), "\n") do
    local text = vim.trim(line)
    if marked then
      text = text:match "^✖%s+(.*)$" or ""
      if text:find "^found %d+ problem" then text = "" end
    end
    if named and not vim.startswith(text, "commit-msg: ") then text = "" end -- an example, or advice
    text = text:gsub("^commit%-msg: ", "")
    if text ~= "" and not text:find "^husky %- " then
      local rule = text:match "%[([%w-]+)%]$" or ""
      local at = tonumber(text:match "^line (%d+)")
        or (rule:find "^body%-" or rule:find "^footer%-") and longest
        or first
      at = math.min(at, #lines)
      out[#out + 1] = {
        lnum = at - 1,
        col = 0,
        end_col = #lines[at],
        severity = vim.diagnostic.severity.ERROR,
        source = "commit message",
        message = vim.trim((text:gsub("%s*%[[%w-]+%]$", ""))),
      }
    end
  end
  return out
end

--- Check the message in `buf` now.
---@param buf integer
---@param done fun()?
function M.check(buf, done)
  done = done or function() end
  local folder = worktree(vim.api.nvim_buf_get_name(buf))
  if not folder then return done() end
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local written = vim.iter(lines):any(function(line) return line:find "%S" and not line:find "^#" end)
  if not written then
    vim.diagnostic.reset(ns, buf)
    return done()
  end
  local copy = vim.fn.tempname() -- a hook may change the file it gets
  vim.fn.writefile(lines, copy)
  vim.system(
    { "git", "hook", "run", "--ignore-missing", "commit-msg", "--", copy },
    { cwd = folder, text = true, timeout = 15000 },
    vim.schedule_wrap(function(result)
      vim.fn.delete(copy)
      if vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_get_changedtick(buf) == tick then
        local failed = result.code ~= 0 and result.signal == 0
        vim.diagnostic.set(ns, buf, failed and M.problems(result.stdout .. "\n" .. result.stderr, lines) or {})
      end
      done()
    end)
  )
end

--- Keep checking while you write. One check at a time: commitlint takes about a second.
---@param buf integer
function M.attach(buf)
  if vim.b[buf].commit_message then return end
  vim.b[buf].commit_message = true
  vim.diagnostic.config({ update_in_insert = true }, ns)
  local timer, busy, again = assert(vim.uv.new_timer()), false, false
  local function check()
    if not vim.api.nvim_buf_is_valid(buf) then return end
    if busy then
      again = true
      return
    end
    busy = true
    M.check(buf, function()
      busy = false
      if again then
        again = false
        check()
      end
    end)
  end
  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
    buffer = buf,
    desc = "Check the commit message",
    callback = function() timer:start(WAIT, 0, vim.schedule_wrap(check)) end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", { buffer = buf, callback = function() timer:close() end })
  check()
end

return M
