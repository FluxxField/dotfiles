-- Git worktrees: one folder for each branch, so two tasks never share files.
--
-- The rules that keep work safe:
--   * nothing here uses --force, so git itself refuses what would lose a change
--   * removing a worktree keeps its branch, unless everything on it is already in the base branch
--   * opening one never changes the branch of the folder you are in
--
-- lua/worktree_list.lua shows them as a list you can edit, lua/plugins/worktrees.lua has the keys.
local M = {}

---@class Worktree
---@field path string
---@field label string its branch, or the folder's name when it has none
---@field branch string?
---@field main boolean? the folder the repository was cloned into
---@field detached boolean?
---@field locked boolean?
---@field gone boolean? the folder was deleted by hand

---@class WorktreeRepo
---@field main string
---@field trees Worktree[]

local ours = setmetatable({}, { __mode = "k" })

--- Run `fn` so that the git commands in it do not freeze the editor.
---@param fn fun()
function M.async(fn)
  local co = coroutine.create(fn)
  ours[co] = true
  local ok, err = coroutine.resume(co)
  if not ok then error(debug.traceback(co, err), 0) end
end

--- Waits inside M.async() without freezing, and simply waits anywhere else.
---@param cmd string[]
---@param opts vim.SystemOpts?
---@return vim.SystemCompleted
local function run(cmd, opts)
  opts = vim.tbl_extend("force", { text = true, env = { GIT_TERMINAL_PROMPT = "0" } }, opts or {})
  local co = coroutine.running()
  if not co or not ours[co] then return vim.system(cmd, opts):wait() end
  vim.system(
    cmd,
    opts,
    vim.schedule_wrap(function(result)
      local ok, err = coroutine.resume(co, result)
      if not ok then vim.notify(debug.traceback(co, err), vim.log.levels.ERROR) end
    end)
  )
  return coroutine.yield()
end

---@param dir string
---@param ... string
---@return string? output nil when the command failed
---@return string error
local function git(dir, ...)
  if not vim.uv.fs_stat(dir) then return nil, dir .. " does not exist" end
  local r = run({ "git", ... }, { cwd = dir })
  return r.code == 0 and vim.trim(r.stdout) or nil, vim.trim(r.stderr or "")
end

---@param dir string
---@param ref string
local function has_ref(dir, ref) return git(dir, "show-ref", "--verify", "--quiet", ref) ~= nil end

---@param path string
---@param folder string
local function inside(path, folder) return path == folder or vim.startswith(path, folder .. "/") end

--- When a commit or checkout last happened in a worktree.
---@param path string
---@return integer
local function last_used(path)
  local file = io.open(path .. "/.git", "r")
  local folder = file and (file:read "*l" or ""):match "^gitdir: (.+)$"
  if file then file:close() end
  local stat = folder and vim.uv.fs_stat(folder .. "/logs/HEAD")
  return stat and stat.mtime.sec or 0
end

--- The repository that `dir` is in, whichever of its worktrees that is.
---@param dir string
---@return WorktreeRepo?
function M.repo(dir)
  local out = git(dir, "worktree", "list", "--porcelain")
  if not out then return end
  local trees = {} ---@type Worktree[]
  for _, block in ipairs(vim.split(out, "\n\n", { trimempty = true })) do
    local tree = {} ---@type Worktree
    for line in vim.gsplit(block, "\n") do
      local key, value = line:match "^(%S+) ?(.*)$"
      if key == "worktree" then tree.path = value end
      if key == "branch" then tree.branch = value:gsub("^refs/heads/", "") end
      if key == "detached" or key == "locked" then tree[key] = true end
      if key == "bare" then tree.detached = true end
    end
    tree.label = tree.branch or (vim.fs.basename(tree.path) .. " (no branch)")
    tree.gone = not vim.uv.fs_stat(tree.path)
    trees[#trees + 1] = tree
  end
  trees[1].main = true
  -- The main copy, then the one you worked in last, and the ones without a branch at the end
  local order = {}
  for i, tree in ipairs(trees) do
    order[tree] = tree.main and math.huge or last_used(tree.path) - (tree.branch and 0 or 1e12) - i / 1000
  end
  table.sort(trees, function(a, b) return order[a] > order[b] end)
  -- Two worktrees without a branch can be in folders with the same name
  local seen = {}
  for _, tree in ipairs(trees) do
    if seen[tree.label] then tree.label = tree.path .. " (no branch)" end
    seen[tree.label] = true
  end
  return { main = trees[1].path, trees = trees }
end

--- What new branches start from, and what "finished" is measured against.
---@param repo WorktreeRepo
---@return string
function M.base(repo)
  if has_ref(repo.main, "refs/remotes/origin/dev") then return "origin/dev" end
  local default = git(repo.main, "symbolic-ref", "--short", "refs/remotes/origin/HEAD")
  if default and has_ref(repo.main, "refs/remotes/" .. default) then return default end
  for _, name in ipairs { "main", "master" } do
    if has_ref(repo.main, "refs/remotes/origin/" .. name) then return "origin/" .. name end
  end
  return repo.trees[1].branch or "HEAD"
end

---@class BranchRule
---@field help string
---@field allows fun(name: string): boolean

--- The project's own rule for the names of new branches: `.branch-name-rule`, which its push check reads too.
--- Read from the base branch, because the main copy can be on an older one.
---@param repo WorktreeRepo
---@return BranchRule?
function M.rule(repo)
  local text = git(repo.main, "show", M.base(repo) .. ":.branch-name-rule")
  local help, pattern
  for line in vim.gsplit(text or "", "\n", { trimempty = true }) do
    if vim.startswith(line, "# ") then
      help = help or line:sub(3)
    else
      pattern = pattern or line
    end
  end
  local ok, regex = pcall(vim.regex, "\\v\\C" .. (pattern or ""))
  if not pattern or not ok then return end
  return {
    help = help or "The name must match " .. pattern,
    allows = function(name) return regex:match_str(name) ~= nil end,
  }
end

--- Every branch that exists here or was seen on the remote.
---@param repo WorktreeRepo
---@return table<string, boolean>
function M.branches(repo)
  local out = {}
  local refs = git(repo.main, "for-each-ref", "--format=%(refname)", "refs/heads", "refs/remotes/origin") or ""
  for ref in vim.gsplit(refs, "\n", { trimempty = true }) do
    out[ref:gsub("^refs/heads/", ""):gsub("^refs/remotes/origin/", "")] = true
  end
  return out
end

--- Why this can't be the name of a branch. The project's rule only counts for a new one.
---@param repo WorktreeRepo
---@param name string
---@return string?
function M.bad_name(repo, name)
  if name:find "^%-" or name:find "%s" or not git(repo.main, "check-ref-format", "--branch", name) then
    return ("%q is not a name git accepts for a branch"):format(name)
  end
  local rule = M.rule(repo)
  if rule and not rule.allows(name) and not M.branches(repo)[name] then
    return ("%s does not follow the branch names of this project. %s"):format(name, rule.help)
  end
end

--- Check out `name` in its own folder. A branch that exists here or on the remote is used as it is, any other
--- name becomes a new branch.
---@param repo WorktreeRepo
---@param name string
---@return Worktree?
---@return string note where it started from, or what went wrong
function M.create(repo, name)
  local bad = M.bad_name(repo, name)
  if bad then return nil, bad end

  local main, offline = repo.main, false
  if git(main, "remote", "get-url", "origin") then
    offline = run({ "git", "fetch", "--quiet", "origin" }, { cwd = main, timeout = 30000 }).code ~= 0
  end

  local path = main .. "/.worktrees/" .. name
  if not git(main, "check-ignore", "--quiet", ".worktrees/x") then
    -- Only on this machine: the project's own .gitignore stays as it is
    local exclude = assert(git(main, "rev-parse", "--path-format=absolute", "--git-path", "info/exclude"))
    vim.fn.mkdir(vim.fs.dirname(exclude), "p")
    vim.fn.writefile({ "/.worktrees" }, exclude, "a")
  end

  local ok, err, note
  if has_ref(main, "refs/heads/" .. name) then
    note = "opened the existing branch"
    ok, err = git(main, "worktree", "add", path, name)
  elseif has_ref(main, "refs/remotes/origin/" .. name) then
    note = "opened the existing branch from GitHub"
    ok, err = git(main, "worktree", "add", "--track", "-b", name, path, "origin/" .. name)
  else
    local base = M.base(repo)
    note = "started from " .. base
    -- Without --no-track a push could go to the base branch
    ok, err = git(main, "worktree", "add", "--no-track", "-b", name, path, base)
  end
  if not ok then return nil, err end
  if offline then note = note .. ", as it was at the last fetch: could not reach the remote" end
  return { path = path, branch = name, label = name }, note
end

--- The env files that git ignores, so a new worktree does not have them.
---@param main string
---@return string[]
local function env_files(main)
  local found = {}
  for name, kind in vim.fs.dir(main) do
    local wanted = kind == "file" and name:find "^%.env" and not name:find "bak"
    if wanted and git(main, "check-ignore", "--quiet", name) then found[#found + 1] = name end
  end
  table.sort(found)
  return found
end

--- Copy the env files that `path` does not have yet.
---@param main string
---@param path string
---@return string[] copied
function M.copy_env(main, path)
  return vim.tbl_filter(
    function(name) return (vim.uv.fs_copyfile(main .. "/" .. name, path .. "/" .. name, { excl = true })) == true end,
    env_files(main)
  )
end

--- How to install the packages, when they are missing. Installing runs scripts of the project, so this is only done
--- when you installed them in the main copy yourself.
---@param main string
---@param path string
---@return string[]?
function M.install_command(main, path)
  -- npm writes this file last, so without it an install was cut off
  local finished = "/node_modules/.package-lock.json"
  if not vim.uv.fs_stat(main .. finished) or vim.uv.fs_stat(path .. finished) then return end
  -- A stray lock file that is not in git says nothing
  if git(path, "ls-files", "package-lock.json") ~= "package-lock.json" then return end
  return { "npm", "ci" }
end

--- Make a worktree ready to run: env files now, packages in the background.
---@param main string
---@param path string
function M.setup(main, path)
  if main == path then return end
  M.async(function()
    local copied = M.copy_env(main, path)
    if #copied > 0 then vim.notify("Copied " .. table.concat(copied, ", ") .. " from the main copy") end
    local cmd = M.install_command(main, path)
    if not cmd then return end
    vim.notify "Installing packages in the background. Errors about missing imports go away when it is done."
    local result = run(cmd, { cwd = path })
    if result.code ~= 0 then
      vim.notify("Installing packages failed:\n" .. vim.trim(result.stderr):sub(-600), vim.log.levels.ERROR)
      return
    end
    vim.notify "Packages are installed"
    for _, client in ipairs(vim.lsp.get_clients()) do
      if client.root_dir and inside(client.root_dir, path) then
        pcall(vim.cmd --[[@as function]], "lsp restart " .. client.name)
      end
    end
  end)
end

--- The folders that open Claude Code sessions are working in, as the top of their worktree. A session that only
--- touches files from a distance (`git -C`) is not seen.
---@return table<string, true>
function M.claude_roots()
  local roots, home = {}, vim.uv.os_homedir()
  for _, file in ipairs(vim.fn.glob(home .. "/.claude-accounts/*/sessions/*.json", true, true)) do
    local ok, session = pcall(function() return vim.json.decode(table.concat(vim.fn.readfile(file), "\n")) end)
    -- "interactive" leaves out the peer's own Claude
    if ok and session.kind == "interactive" and session.pid and vim.uv.kill(session.pid, 0) == 0 then
      local cwd = session.cwd
      -- It started in `cwd`, and each line of its transcript says where it was by then
      local account = vim.fs.dirname(vim.fs.dirname(file))
      local transcript = vim.fn.glob(("%s/projects/*/%s.jsonl"):format(account, session.sessionId), true, true)[1]
      local handle = transcript and io.open(transcript, "r")
      if handle then
        local size = handle:seek "end"
        handle:seek("set", math.max(0, size - 262144))
        for found in handle:read("*a"):gmatch '"cwd":"([^"]+)"' do
          cwd = found
        end
        handle:close()
      end
      local root = cwd and vim.fs.root(cwd, ".git")
      if root then roots[root] = true end
    end
  end
  return roots
end

---@param count integer
---@param one string
---@param many string
local function counted(count, one, many) return ("%d %s"):format(count, count == 1 and one or many) end

---@param tree Worktree
---@return integer
local function uncommitted(tree)
  local out = git(tree.path, "status", "--porcelain")
  -- When git can't tell, act as if there is something
  return out and #vim.split(out, "\n", { trimempty = true }) or 1
end

--- Files of `tree` that are open here with changes that are not saved.
---@param folder string
---@return string[]
local function unsaved(folder)
  local names = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local name = vim.api.nvim_buf_get_name(buf)
    if vim.bo[buf].modified and vim.bo[buf].buftype == "" and name ~= "" and inside(name, folder) then
      names[#names + 1] = vim.fs.basename(name)
    end
  end
  return names
end

--- Is a Neovim open in this folder, in another tab? Only Linux can tell.
---@param folder string
local function other_neovim(folder)
  for pid in vim.fs.dir "/proc" do
    if pid:find "^%d+$" and tonumber(pid) ~= vim.uv.os_getpid() then
      local comm = io.open("/proc/" .. pid .. "/comm")
      local name = comm and comm:read "*l"
      if comm then comm:close() end
      local cwd = name == "nvim" and vim.uv.fs_readlink("/proc/" .. pid .. "/cwd")
      if cwd and inside(cwd, folder) then return true end
    end
  end
  return false
end

--- Why this worktree should not be removed, or nil when it can go.
---@param tree Worktree
---@return string?
function M.why_keep(tree)
  if tree.main then return "this is the main copy, the others depend on it" end
  if tree.locked then return "it is locked (git worktree unlock)" end
  if tree.gone then return end
  if
    inside(vim.uv.cwd() --[[@as string]], tree.path)
  then
    return "you are in it"
  end
  if #unsaved(tree.path) > 0 then return "you have files open in it that are not saved" end
  if other_neovim(tree.path) then return "another Neovim is open in it" end
  if M.claude_roots()[tree.path] then return "a Claude Code session is open in it" end
  local count = uncommitted(tree)
  if count > 0 then return counted(count, "file", "files") .. " with changes that are not committed" end
end

--- Things that can be made again
local DISPOSABLE = {
  "node_modules",
  "dist",
  "build",
  "target",
  "out",
  "coverage",
  "tmp",
  "bin",
  "__pycache__",
  "%.next",
  "%.vite",
  "%.turbo",
  "%.cache",
  "%.husky",
  "%.eslintcache",
  ".*%.tsbuildinfo",
  ".*%.log",
  "%.DS_Store",
}

--- Files git ignores that would be deleted along with the worktree, and exist nowhere else.
---@param main string
---@param tree Worktree
---@return string[]
function M.also_deletes(main, tree)
  local out = git(tree.path, "status", "--porcelain", "--ignored=matching", "--untracked-files=normal")
  local found = {}
  for line in vim.gsplit(out or "", "\n") do
    local name = line:match "^!! (.-)/?$"
    local base = name and vim.fs.basename(name)
    local boring = not name
      or vim.iter(DISPOSABLE):any(function(pattern) return base:find("^" .. pattern .. "$") ~= nil end)
      or name:find "^%.husky/"
    if not boring and base:find "^%.env" then
      local function read(dir)
        local file = io.open(dir .. "/" .. name, "rb")
        local text = file and file:read "*a"
        if file then file:close() end
        return text
      end
      boring = read(tree.path) == read(main)
    end
    if not boring then found[#found + 1] = name end
  end
  table.sort(found)
  return found
end

---@param repo WorktreeRepo
---@param tree Worktree
---@return true?
---@return string note what happened to the branch, or why it was kept
function M.remove(repo, tree)
  local reason = M.why_keep(tree)
  if reason then return nil, reason end
  local ok, err = git(repo.main, "worktree", "remove", tree.path)
  if not ok then return nil, err end
  if not tree.branch then return true, "" end
  local base = M.base(repo)
  if not git(repo.main, "merge-base", "--is-ancestor", "refs/heads/" .. tree.branch, base) then
    return true, "branch kept"
  end
  -- `branch -d` compares with the branch this one follows. Without that, it goes by what the main copy is on.
  if base:find "^origin/" then git(repo.main, "branch", "--set-upstream-to=" .. base, tree.branch) end
  if git(repo.main, "branch", "-d", tree.branch) then return true, "branch deleted, it is all in " .. base end
  return true, "branch kept"
end

--- What to know about a worktree at a glance.
---@param repo WorktreeRepo
---@param tree Worktree
---@param base string
---@param claude table<string, true>
---@return { text: string, warn: boolean? }[]
function M.status(repo, tree, base, claude)
  if tree.gone then return { { text = "its folder is gone", warn = true } } end
  local parts = {}
  local function add(text, warn) parts[#parts + 1] = { text = text, warn = warn } end
  if
    vim.fs.root(vim.uv.cwd() --[[@as string]], ".git") == tree.path
  then
    add "you are here"
  end
  if claude[tree.path] then add("Claude is open here", true) end
  if tree.main then add "main copy" end
  local count = uncommitted(tree)
  if count > 0 then add(count .. " not committed", true) end
  if not tree.main then
    local local_only = tonumber(git(tree.path, "rev-list", "--count", "HEAD", "--not", "--remotes") or "") or 0
    if local_only > 0 and git(repo.main, "remote") ~= "" then add(local_only .. " not pushed", true) end
    if count == 0 and git(tree.path, "merge-base", "--is-ancestor", "HEAD", base) then
      add("nothing that is not in " .. base)
    end
  end
  local when = git(tree.path, "log", "-1", "--format=%cr")
  if when then add(when) end
  return parts
end

--- Something to know before changing `file`: it is in the main copy, or Claude works in the same folder.
---@param file string
---@return string?
function M.warning(file)
  local root = vim.fs.root(file, ".git")
  if not root then return end
  if M.claude_roots()[root] then
    return "Claude is open in this folder too.\nIf it writes code as well, one of you needs\nanother worktree: <Leader>gw"
  end
  if vim.fn.isdirectory(root .. "/.git") == 0 then return end
  for name in vim.fs.dir(root .. "/.git/worktrees") do
    local head = io.open(("%s/.git/worktrees/%s/HEAD"):format(root, name))
    local on_branch = head and head:read "*l" or ""
    if head then head:close() end
    if vim.startswith(on_branch, "ref:") then
      return "This is the main copy, not a worktree.\n<Leader>gw opens or makes one."
    end
  end
end

--- Close what is open and carry on in `path`, with the files you had open there last time.
---@param repo WorktreeRepo
---@param tree Worktree
local function open_here(repo, tree)
  local names = unsaved ""
  if #names > 0 then
    vim.notify("Save these first: " .. table.concat(names, ", "), vim.log.levels.WARN)
    return
  end
  local has_sessions, sessions = pcall(require, "resession")
  local where = { dir = "dirsession", notify = false }
  local open = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.bo[buf].buftype == "" or vim.bo[buf].filetype == "worktrees" then open[#open + 1] = buf end
  end
  local had_files = vim
    .iter(open)
    :any(function(buf) return vim.bo[buf].buflisted and vim.api.nvim_buf_get_name(buf) ~= "" end)
  if has_sessions and had_files then sessions.save(vim.uv.cwd(), where) end

  for _, client in ipairs(vim.lsp.get_clients()) do
    client:stop()
  end
  vim.cmd "silent! only"
  vim.cmd.enew()
  for _, buf in ipairs(open) do
    if vim.api.nvim_buf_is_valid(buf) and buf ~= vim.api.nvim_get_current_buf() then
      vim.api.nvim_buf_delete(buf, {})
    end
  end
  vim.api.nvim_set_current_dir(tree.path)

  local saved = tree.path:gsub("[/:]", "_")
  if has_sessions and vim.list_contains(sessions.list { dir = "dirsession" }, saved) then
    sessions.load(tree.path, { dir = "dirsession", silence_errors = true })
  end
  vim.g.worktree_list_only = false
  vim.notify("Now in " .. tree.label)
  M.setup(repo.main, tree.path)
end

--- Work in this worktree: in its own zellij tab, or in this Neovim outside zellij or with `here`.
---@param repo WorktreeRepo
---@param tree Worktree
---@param here boolean?
---@return boolean? elsewhere it is open in another tab now
function M.open(repo, tree, here)
  if tree.gone then
    vim.notify("The folder of " .. tree.label .. " is gone", vim.log.levels.WARN)
    return
  end
  if
    vim.fs.root(vim.uv.cwd() --[[@as string]], ".git") == tree.path
  then
    vim.notify("You are already in " .. tree.label)
    return
  end
  if here or not vim.env.ZELLIJ then return open_here(repo, tree) end

  local name = tree.label .. " · " .. vim.fs.basename(repo.main)
  local function zellij(...) return run { "zellij", "action", ... } end
  if vim.list_contains(vim.split(zellij("query-tab-names").stdout or "", "\n"), name) then
    return zellij("go-to-tab-name", name).code == 0
  end
  local tab = zellij(
    "new-tab",
    "--name",
    name,
    "--cwd",
    tree.path,
    "--close-on-exit",
    "--",
    "nvim",
    "--cmd",
    "let g:worktree_setup = 1"
  )
  if tab.code ~= 0 then
    vim.notify("Zellij could not open a tab: " .. vim.trim(tab.stderr or ""), vim.log.levels.ERROR)
  end
  return tab.code == 0
end

--- Open the worktree of `name`, and make it first when there is none.
---@param dir string
---@param name string
---@param here boolean?
function M.open_branch(dir, name, here)
  M.async(function()
    local repo = M.repo(dir)
    if not repo then return vim.notify("There is no git project here", vim.log.levels.WARN) end
    local tree = vim.iter(repo.trees):find(function(t) return t.branch == name end)
    if not tree then
      local note
      vim.notify("Making a worktree for " .. name)
      tree, note = M.create(repo, name)
      if not tree then return vim.notify(note, vim.log.levels.ERROR) end
      vim.notify(name .. ": " .. note)
    end
    -- `wt` started this Neovim only for this
    if M.open(repo, tree, here) and vim.g.worktree_list_only then vim.cmd.qa() end
  end)
end

return M
