-- Tests lua/worktrees.lua, worktree_list.lua, project.lua and commit_message.lua of the Neovim config on
-- throwaway repositories.
--
--   nvim -l tests/worktrees.lua            everything, at the same time
--   nvim -l tests/worktrees.lua <name>     one test

local HERE = vim.fs.dirname(vim.fs.dirname(vim.fs.abspath(arg[0])))
vim.opt.runtimepath:prepend(HERE .. "/stow/nvim/.config/nvim") -- before the config that is installed

local function sh(dir, ...)
  local r = vim.system({ ... }, { cwd = dir, text = true }):wait()
  assert(r.code == 0, table.concat({ ... }, " ") .. ": " .. r.stderr)
  return vim.trim(r.stdout)
end

local function write(path, text)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local f = assert(io.open(path, "w"))
  f:write(text)
  f:close()
end

local function exists(path) return vim.uv.fs_stat(path) ~= nil end

local function eq(got, want, what)
  if not vim.deep_equal(got, want) then
    error(("%s\n  got:    %s\n  wanted: %s"):format(what or "different", vim.inspect(got), vim.inspect(want)), 2)
  end
end

local function has(text, part)
  if not tostring(text):find(part, 1, true) then
    error(("%s\n  does not contain: %s"):format(vim.inspect(text), part), 2)
  end
end

--- A repository with a remote that has `main`, `dev` (one commit ahead) and `feat/theirs`.
local function project()
  local top = vim.uv.fs_realpath(vim.fn.tempname():match "^(.*)/") .. "/" .. vim.fn.fnamemodify(vim.fn.tempname(), ":t")
  vim.fn.mkdir(top, "p")
  vim.env.HOME = top .. "/home"
  vim.fn.mkdir(vim.env.HOME, "p")
  vim.env.GIT_CONFIG_GLOBAL = top .. "/gitconfig"
  write(top .. "/gitconfig", "[user]\nname=T\nemail=t@t\n[init]\ndefaultBranch=main\n[commit]\ngpgsign=false\n")
  sh(top, "git", "init", "-q", "--bare", "remote.git")
  sh(top, "git", "clone", "-q", "remote.git", "app")
  local app = top .. "/app"
  write(app .. "/.gitignore", ".env*\n!.env.example\nnode_modules\nnotes.txt\n")
  write(app .. "/a.txt", "one\n")
  write(app .. "/.env.example", "KEY=\n")
  sh(app, "git", "add", "-A")
  sh(app, "git", "commit", "-qm", "first")
  sh(app, "git", "push", "-q", "origin", "main")
  for _, b in ipairs { "dev", "feat/theirs" } do
    sh(app, "git", "checkout", "-q", "-b", b, "main")
    write(app .. "/" .. b:gsub("/", "-") .. ".txt", b)
    sh(app, "git", "add", "-A")
    sh(app, "git", "commit", "-qm", b)
    sh(app, "git", "push", "-q", "origin", b)
  end
  sh(app, "git", "checkout", "-q", "main")
  sh(app, "git", "branch", "-qD", "dev", "feat/theirs")
  write(app .. "/.env.local", "KEY=secret\n")
  write(app .. "/.env.bak-1", "old\n")
  return app, top
end

local function names(repo)
  return vim.tbl_map(function(t) return t.label end, repo.trees)
end

local function tree(app, label)
  for _, t in ipairs(require("worktrees").repo(app).trees) do
    if t.label == label then return t end
  end
end

--- Open the list in a real buffer, with the answers and the opening recorded.
local function list(app, answer)
  local ui, wt = require "worktree_list", require "worktrees"
  local seen = { asked = {}, said = {}, opened = {} }
  vim.fn.confirm = function(text)
    table.insert(seen.asked, text)
    return answer or 1
  end
  vim.notify = function(text) table.insert(seen.said, text) end
  wt.open = function(_, t) table.insert(seen.opened, t.label) end
  vim.fn.chdir(app)
  ui.show(app)
  function seen.lines() return vim.api.nvim_buf_get_lines(0, 0, -1, false) end
  function seen.save()
    vim.cmd "silent write"
    assert(vim.wait(15000, function() return not ui.busy() end, 10), "saving never finished")
  end
  function seen.keys(keys) vim.api.nvim_feedkeys(vim.keycode(keys), "mx", false) end
  return seen
end

local T = {}

function T.lists_the_main_copy_first_and_hides_the_ones_without_a_branch()
  local app = project()
  sh(app, "git", "worktree", "add", "-q", "-b", "feat/x", ".worktrees/feat/x", "main")
  sh(app, "git", "worktree", "add", "-q", "--detach", "../loose", "main")
  local repo = require("worktrees").repo(app .. "/.worktrees/feat/x")
  eq(repo.main, app)
  eq(names(repo), { "main", "feat/x", "loose (no branch)" })
  eq(repo.trees[1].main, true)
  eq(repo.trees[3].detached, true)
  eq(require("worktrees").repo(vim.fs.dirname(app)), nil, "outside a repository")
end

function T.the_one_used_last_comes_first()
  local app = project()
  for i, name in ipairs { "a", "b", "c" } do
    sh(app, "git", "worktree", "add", "-q", "-b", name, ".worktrees/" .. name, "main")
    vim.uv.fs_utime(app .. "/.git/worktrees/" .. name .. "/logs/HEAD", 0, ({ 100, 300, 200 })[i])
  end
  eq(names(require("worktrees").repo(app)), { "main", "b", "c", "a" })
end

function T.a_new_branch_starts_at_the_latest_dev_on_the_remote()
  local app, top = project()
  -- Someone pushes to dev after our last fetch
  sh(top, "git", "clone", "-q", "-b", "dev", "remote.git", "other")
  write(top .. "/other/late.txt", "x")
  sh(top .. "/other", "git", "add", "-A")
  sh(top .. "/other", "git", "commit", "-qm", "late")
  sh(top .. "/other", "git", "push", "-q", "origin", "dev")
  local wt = require "worktrees"
  local t, note = wt.create(wt.repo(app), "fix/a")
  eq(note, "started from origin/dev")
  eq(t.path, app .. "/.worktrees/fix/a")
  eq(exists(t.path .. "/late.txt"), true)
  eq(vim.system({ "git", "config", "branch.fix/a.merge" }, { cwd = app }):wait().code, 1, "must not track dev")
  eq(sh(app, "git", "status", "--porcelain"), "", ".worktrees must not show up as new files")
end

function T.a_branch_that_exists_is_checked_out_instead()
  local app = project()
  local wt = require "worktrees"
  local t = wt.create(wt.repo(app), "feat/theirs")
  eq(exists(t.path .. "/feat-theirs.txt"), true)
  eq(sh(t.path, "git", "rev-parse", "--abbrev-ref", "@{u}"), "origin/feat/theirs")
  sh(app, "git", "branch", "mine", "main")
  local mine, note = wt.create(wt.repo(app), "mine")
  eq(sh(mine.path, "git", "branch", "--show-current"), "mine")
  has(note, "existing branch")
end

function T.creating_works_without_a_network_and_without_a_remote()
  local app, top = project()
  vim.fn.rename(top .. "/remote.git", top .. "/gone.git")
  local wt = require "worktrees"
  local t, note = wt.create(wt.repo(app), "fix/offline")
  eq(exists(t.path .. "/dev.txt"), true)
  has(note, "could not reach")
  sh(top, "git", "init", "-q", "solo")
  write(top .. "/solo/a", "a")
  sh(top .. "/solo", "git", "add", "-A")
  sh(top .. "/solo", "git", "commit", "-qm", "a")
  t, note = wt.create(wt.repo(top .. "/solo"), "x")
  eq(exists(t.path .. "/a"), true)
  eq(note, "started from main")
  eq(sh(top .. "/solo", "git", "status", "--porcelain"), "")
end

function T.bad_names_are_refused()
  local app = project()
  local wt = require "worktrees"
  for _, name in ipairs { "two words", "-x", "a..b", "x/", "../up" } do
    local t, err = wt.create(wt.repo(app), name)
    eq(t, nil, name)
    has(err, "not a name git accepts")
  end
end

function T.setup_copies_the_env_file_and_never_overwrites()
  local app = project()
  local wt = require "worktrees"
  local t = wt.create(wt.repo(app), "fix/a")
  eq(wt.copy_env(app, t.path), { ".env.local" })
  eq(exists(t.path .. "/.env.bak-1"), false)
  write(t.path .. "/.env.local", "KEY=mine\n")
  eq(wt.copy_env(app, t.path), {})
  eq(vim.fn.readfile(t.path .. "/.env.local"), { "KEY=mine" })
end

function T.packages_are_only_installed_where_the_main_copy_has_them()
  local app = project()
  local wt = require "worktrees"
  write(app .. "/package-lock.json", "{}")
  sh(app, "git", "add", "-A")
  sh(app, "git", "commit", "-qm", "lock")
  sh(app, "git", "worktree", "add", "-q", "-b", "b", ".worktrees/b", "main")
  local path = app .. "/.worktrees/b"
  eq(wt.install_command(app, path), nil, "never installed in the main copy")
  write(app .. "/node_modules/.package-lock.json", "{}")
  eq(wt.install_command(app, path), { "npm", "ci" })
  vim.fn.mkdir(path .. "/node_modules", "p")
  eq(wt.install_command(app, path), { "npm", "ci" }, "an install that was cut off")
  write(path .. "/node_modules/.package-lock.json", "{}")
  eq(wt.install_command(app, path), nil)
end

function T.removing_refuses_when_something_would_be_lost()
  local app = project()
  local wt = require "worktrees"
  wt.create(wt.repo(app), "fix/a")
  local t = tree(app, "fix/a")
  eq(wt.why_keep(t), nil)
  write(t.path .. "/new.txt", "x")
  has(wt.why_keep(t), "1 file with changes that are not committed")
  local ok, err = wt.remove(wt.repo(app), t)
  eq(ok, nil)
  has(err, "not committed")
  eq(exists(t.path .. "/new.txt"), true)
  has(wt.why_keep(tree(app, "main")), "main copy")
end

function T.removing_keeps_the_branch_unless_it_is_all_in_dev()
  local app = project()
  local wt = require "worktrees"
  wt.create(wt.repo(app), "fix/a")
  wt.create(wt.repo(app), "fix/b")
  local a, b = tree(app, "fix/a"), tree(app, "fix/b")
  write(b.path .. "/work.txt", "x")
  sh(b.path, "git", "add", "-A")
  sh(b.path, "git", "commit", "-qm", "work")
  local _, note = wt.remove(wt.repo(app), a)
  has(note, "branch deleted")
  _, note = wt.remove(wt.repo(app), b)
  has(note, "branch kept")
  eq(exists(b.path), false)
  eq(sh(app, "git", "log", "-1", "--format=%s", "fix/b"), "work")
  eq(vim.system({ "git", "rev-parse", "-q", "--verify", "fix/a" }, { cwd = app }):wait().code, 1)
end

function T.files_git_ignores_are_named_before_they_go()
  local app = project()
  local wt = require "worktrees"
  wt.create(wt.repo(app), "fix/a")
  local t = tree(app, "fix/a")
  wt.copy_env(app, t.path)
  write(t.path .. "/node_modules/x/y", "x")
  eq(wt.also_deletes(app, t), {}, "copies and packages are not worth a word")
  write(t.path .. "/notes.txt", "x")
  write(t.path .. "/.env.local", "KEY=changed\n")
  eq(wt.also_deletes(app, t), { ".env.local", "notes.txt" })
end

function T.a_worktree_whose_folder_is_gone_can_be_removed()
  local app = project()
  local wt = require "worktrees"
  wt.create(wt.repo(app), "fix/a")
  vim.fn.rename(app .. "/.worktrees/fix/a", app .. "/../moved")
  local t = tree(app, "fix/a")
  eq(t.gone, true)
  assert(wt.remove(wt.repo(app), t))
  eq(tree(app, "fix/a"), nil)
end

--- An open Claude Code session as its files describe it. It started somewhere else and moved into `cwd`.
local function claude_in(cwd, pid, kind)
  local home = vim.env.HOME .. "/.claude-accounts/me"
  write(
    home .. "/sessions/" .. pid .. ".json",
    vim.json.encode { pid = pid, sessionId = "s" .. pid, cwd = "/", kind = kind or "interactive" }
  )
  write(
    home .. "/projects/-/s" .. pid .. ".jsonl",
    vim.json.encode { cwd = "/" }
      .. "\n"
      .. vim.json.encode { cwd = cwd }
      .. "\n"
      .. vim.json.encode { type = "x" }
      .. "\n"
  )
end

function T.an_open_claude_session_is_seen_and_protects_its_worktree()
  local app = project()
  local wt = require "worktrees"
  wt.create(wt.repo(app), "fix/a")
  local t = tree(app, "fix/a")
  vim.fn.mkdir(t.path .. "/deep", "p")
  eq(wt.claude_roots(), {})
  claude_in(t.path .. "/deep", 2 ^ 30) -- no such process
  claude_in(t.path, vim.uv.os_getppid(), "print") -- the peer
  eq(wt.claude_roots(), {})
  claude_in(t.path .. "/deep", vim.uv.os_getpid())
  eq(wt.claude_roots(), { [t.path] = true })
  has(wt.why_keep(t), "Claude")
end

function T.another_neovim_protects_its_worktree()
  local app = project()
  local wt = require "worktrees"
  wt.create(wt.repo(app), "fix/a")
  local t = tree(app, "fix/a")
  local other = vim.system({ vim.v.progpath, "--headless", "-u", "NONE", "-i", "NONE" }, { cwd = t.path })
  local seen = vim.wait(5000, function() return wt.why_keep(t) ~= nil end, 20)
  local reason = wt.why_keep(t)
  other:kill "sigterm"
  other:wait()
  eq(seen, true, "not noticed")
  has(reason, "another Neovim")
  eq(wt.why_keep(t), nil)
end

function T.list_shows_branches_and_a_new_line_creates_one()
  local app = project()
  sh(app, "git", "worktree", "add", "-q", "--detach", "../loose", "main")
  local s = list(app)
  eq(s.lines(), { "main" })
  s.keys "ofix/new<Esc>"
  s.save()
  has(s.asked[1], "Create fix/new")
  eq(s.lines(), { "main", "fix/new" })
  eq(vim.bo.modified, false)
  eq(vim.api.nvim_get_current_line(), "fix/new")
  eq(exists(app .. "/.worktrees/fix/new/dev.txt"), true)
  s.keys "g."
  eq(s.lines(), { "main", "fix/new", "loose (no branch)" })
  s.keys "g."
  s.save()
  eq(exists(vim.fs.dirname(app) .. "/loose"), true, "a hidden one is not a deleted one")
end

--- The text shown beside each line
local function beside()
  local out = {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(0, -1, 0, -1, { details = true })) do
    for _, chunk in ipairs(mark[4].virt_text or {}) do
      out[mark[2] + 1] = (out[mark[2] + 1] or "") .. chunk[1]
    end
  end
  return out
end

function T.list_says_how_each_one_is_doing_also_after_saving()
  local app = project()
  local wt = require "worktrees"
  wt.create(wt.repo(app), "fix/a")
  write(app .. "/.worktrees/fix/a/new.txt", "x")
  local s = list(app)
  local function told()
    return vim.wait(3000, function()
      local text = beside()
      return (text[1] or ""):find "main copy" ~= nil and (text[2] or ""):find "1 not committed" ~= nil
    end, 10)
  end
  eq(told(), true, "when it opens")
  s.keys "q"
  s = list(app)
  s.keys "Gdd"
  s.save()
  eq(told(), true, "when you are faster than the first answers")
  s.keys "Gdd"
  s.save()
  eq(s.lines(), { "main", "fix/a" })
  eq(told(), true, "after a removal that was refused")
  s.keys "ggOfix/b<Esc>"
  s.save()
  eq(#s.lines(), 3)
  vim.wait(3000, function() return #beside() == 3 end, 10)
  eq(#beside(), 3, "after a new one")
end

function T.list_removes_on_dd_but_only_after_a_yes()
  local app = project()
  local wt = require "worktrees"
  wt.create(wt.repo(app), "fix/a")
  local s = list(app, 2)
  s.keys "Gdd"
  s.save()
  has(s.asked[1], "Remove fix/a")
  eq(exists(app .. "/.worktrees/fix/a"), true)
  eq(vim.bo.modified, true, "a no keeps the edit")
  s = list(app, 1)
  s.keys "Gdd"
  s.save()
  eq(exists(app .. "/.worktrees/fix/a"), false)
  eq(s.lines(), { "main" })
end

function T.list_keeps_what_has_unsaved_work_and_the_main_copy()
  local app = project()
  local wt = require "worktrees"
  wt.create(wt.repo(app), "fix/a")
  write(app .. "/.worktrees/fix/a/new.txt", "x")
  local s = list(app)
  s.keys "ggdG"
  s.save()
  eq(#s.asked, 0, "nothing left to ask about")
  has(table.concat(s.said, "\n"), "not committed")
  has(table.concat(s.said, "\n"), "main copy")
  eq(s.lines(), { "main", "fix/a" })
end

function T.list_does_not_take_a_changed_name_for_a_removal()
  local app = project()
  local wt = require "worktrees"
  wt.create(wt.repo(app), "fix/a")
  local s = list(app)
  s.keys "GAbc<Esc>"
  s.save()
  eq(#s.asked, 0)
  has(table.concat(s.said, "\n"), "fix/a")
  eq(exists(app .. "/.worktrees/fix/a"), true)
  eq(s.lines(), { "main", "fix/abc" }, "the edit stays, so u takes it back")
end

--- Give the project a rule for branch names, on dev and not in the main copy.
local function with_rule(app, top)
  sh(top, "git", "clone", "-q", "-b", "dev", "remote.git", "ruler")
  write(top .. "/ruler/.branch-name-rule", "# Start with feat/ or fix/\n^(feat|fix)/[a-z0-9]+(-[a-z0-9]+)*$\n")
  sh(top .. "/ruler", "git", "add", "-A")
  sh(top .. "/ruler", "git", "commit", "-qm", "rule")
  sh(top .. "/ruler", "git", "push", "-q", "origin", "dev")
  sh(app, "git", "fetch", "-q")
end

function T.new_branches_follow_the_rule_of_the_project()
  local app, top = project()
  local wt = require "worktrees"
  local repo = assert(wt.repo(app))
  eq(wt.rule(repo), nil)
  eq(wt.bad_name(repo, "Anything_goes"), nil, "no rule, no opinion")
  with_rule(app, top)
  for _, name in ipairs { "feat/a", "fix/two-words-3" } do
    eq(wt.bad_name(repo, name), nil, name)
  end
  for _, name in ipairs { "a", "feat/", "feat/Two", "feat/a_b", "feat/a-", "xfeat/a", "feat/a/b", "FEAT/a" } do
    eq(wt.bad_name(repo, name) ~= nil, true, name)
  end
  has(wt.bad_name(repo, "photos"), "Start with feat/ or fix/")
  sh(app, "git", "branch", "old_name", "main")
  eq(wt.bad_name(repo, "old_name"), nil, "one that exists keeps its name")
  local t, err = wt.create(repo, "photos")
  eq(t, nil)
  has(err, "Start with")
end

function T.a_rule_that_cannot_be_read_is_no_rule()
  local app, top = project()
  local wt = require "worktrees"
  with_rule(app, top)
  write(top .. "/ruler/.branch-name-rule", "# broken\n^(feat\n")
  sh(top .. "/ruler", "git", "commit", "-qam", "broken")
  sh(top .. "/ruler", "git", "push", "-q", "origin", "dev")
  sh(app, "git", "fetch", "-q")
  eq(wt.bad_name(assert(wt.repo(app)), "x"), nil)
end

function T.list_marks_a_bad_name_while_you_type()
  local app, top = project()
  with_rule(app, top)
  sh(app, "git", "branch", "old_name", "main")
  local s = list(app)
  local function told(line, text)
    vim.wait(3000, function() return (beside()[line] or ""):find(text, 1, true) ~= nil end, 10)
    has(beside()[line], text)
  end
  told(1, "main copy")
  s.keys "ophotos<Esc>"
  told(2, "Start with feat/ or fix/")
  s.save()
  eq(#s.asked, 0, "refused before the question")
  has(table.concat(s.said, "\n"), "Start with feat/ or fix/")
  s.keys "ccfeat/photos<Esc>"
  told(2, "new branch")
  s.keys "oold_name<Esc>"
  told(3, "opens the branch that exists")
  s.keys "oFeat/x<Esc>dd"
  vim.cmd "doautocmd <nomodeline> TextChanged" -- Neovim only sends it when it waits for a key
  eq(#beside(), 3)
end

--- A folder that is not a repository, with two projects in it
local function umbrella()
  local app, top = project()
  local folder = top .. "/all"
  vim.fn.mkdir(folder .. "/notes", "p")
  vim.fn.rename(app, folder .. "/web")
  sh(folder, "git", "clone", "-q", top .. "/remote.git", "api")
  vim.fn.chdir(folder)
  return folder
end

function T.the_file_you_are_in_says_which_project()
  local folder = umbrella()
  local p = require "project"
  vim.ui.select = function() error "must not ask" end
  local got
  for _, file in ipairs { "web/a.txt", "api/a.txt" } do
    vim.cmd.edit(folder .. "/" .. file)
    p.pick(function(root) got = root end)
    eq(got, folder .. "/" .. vim.fs.dirname(file))
  end
  sh(folder .. "/web", "git", "worktree", "add", "-q", "-b", "fix/a", ".worktrees/fix/a", "main")
  vim.cmd.edit(folder .. "/web/.worktrees/fix/a/a.txt")
  eq(p.of(), folder .. "/web/.worktrees/fix/a")
end

function T.without_a_file_it_asks_and_remembers()
  local folder = umbrella()
  local p = require "project"
  local asked, got
  vim.ui.select = function(items, opts, choose)
    asked = vim.tbl_map(opts.format_item, items)
    choose(items[2])
  end
  p.pick(function(root) got = root end)
  eq(asked, { "api", "web" })
  eq(got, folder .. "/web")
  p.pick(function() end)
  eq(asked, { "web", "api" }, "the last one first")
  write(folder .. "/README.md", "x")
  vim.cmd.edit(folder .. "/README.md")
  eq(p.of(), nil, "a file between the projects")
  vim.fn.chdir(folder .. "/api")
  eq(p.of(), folder .. "/api")
  vim.fn.chdir(folder .. "/notes")
  local said
  vim.notify = function(text) said = text end
  p.pick(function() error "nothing to pick" end)
  has(said, "no git project")
end

--- The problems shown in a commit message, as { line, text }
local function message(app, file, text)
  local cm = require "commit_message"
  vim.cmd.edit(file)
  local buf = vim.api.nvim_get_current_buf()
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(text, "\n"))
  local done = false
  cm.check(buf, function() done = true end)
  assert(vim.wait(5000, function() return done end, 10), "the check never finished")
  vim.bo[buf].modified = false
  return vim.tbl_map(function(d) return { d.lnum + 1, d.message } end, vim.diagnostic.get(buf))
end

local HOOK = [[#!/bin/sh
echo changed-by-the-hook >>"$1"
[ -f a.txt ] || { echo "commit-msg: not in the worktree"; exit 1; }
grep -q '^feat: ' "$1" && exit 0
echo "commit-msg: start with feat:" >&2
echo "commit-msg: line 3 is too long" >&2
echo "Example: feat: add a photo count" >&2
exit 1
]]

function T.a_commit_message_is_checked_by_the_projects_own_hook()
  local app = project()
  local main, linked = app .. "/.git/COMMIT_EDITMSG", app .. "/.git/worktrees/x/COMMIT_EDITMSG"
  sh(app, "git", "worktree", "add", "-q", "-b", "x", ".worktrees/x", "main")
  eq(message(app, main, "anything"), {}, "no hook, no opinion")
  write(app .. "/.git/hooks/commit-msg", HOOK)
  sh(app, "chmod", "+x", ".git/hooks/commit-msg")
  local wrong = { { 1, "start with feat:" }, { 3, "line 3 is too long" } }
  eq(message(app, main, "oops\n\nbody\n# On branch main"), wrong)
  eq(vim.api.nvim_buf_get_lines(0, -2, -1, false), { "# On branch main" }, "the message itself stays as it is")
  eq(message(app, main, "feat: fine"), {})
  eq(message(app, main, "\n# only comments"), {}, "nothing written yet")
  eq(message(app, linked, "oops\n\nbody"), wrong, "in a worktree")
end

function T.commitlint_answers_become_problems_at_the_right_line()
  local lines = { "", "oops", "", "short", ("x"):rep(120), "# comment" .. ("y"):rep(200) }
  local got = require("commit_message").problems(
    "⧗   input: oops\n✖   subject may not be empty [subject-empty]\n"
      .. "✖   body's lines must not be longer than 100 characters [body-max-line-length]\n"
      .. "\n✖   found 2 problems, 0 warnings\nⓘ   Get help: https://example.com\n\n"
      .. "husky - commit-msg script failed (code 1)\n",
    lines
  )
  eq(vim.tbl_map(function(d) return { d.lnum + 1, d.message } end, got), {
    { 2, "subject may not be empty" },
    { 5, "body's lines must not be longer than 100 characters" },
  })
end

function T.the_list_stays_out_of_the_window_of_the_file_tree()
  local app = project()
  local file = vim.api.nvim_get_current_win()
  vim.cmd "vnew"
  vim.bo.buftype, vim.bo.filetype = "nofile", "neo-tree"
  local side = vim.api.nvim_get_current_win()
  list(app)
  eq(vim.api.nvim_get_current_win(), file)
  vim.cmd "enew"
  vim.api.nvim_set_current_win(side)
  vim.api.nvim_win_close(file, true)
  list(app)
  eq(#vim.api.nvim_tabpage_list_wins(0), 2, "the tree alone: a window beside it")
  eq(vim.bo[vim.api.nvim_win_get_buf(side)].filetype, "neo-tree")
end

function T.enter_opens_and_on_a_new_line_creates_first()
  local app = project()
  local wt = require "worktrees"
  wt.create(wt.repo(app), "fix/a")
  local s = list(app)
  s.keys "G<CR>"
  eq(s.opened, { "fix/a" })
  s = list(app)
  s.keys "ofix/b<Esc><CR>"
  assert(vim.wait(15000, function() return s.opened[1] ~= nil end, 10))
  eq(s.opened, { "fix/b" })
  eq(exists(app .. "/.worktrees/fix/b"), true)
end

function T.the_two_warnings()
  local app = project()
  local wt = require "worktrees"
  eq(wt.warning(app .. "/a.txt"), nil, "a project that does not use worktrees")
  wt.create(wt.repo(app), "fix/a")
  has(wt.warning(app .. "/a.txt"), "main copy")
  local path = app .. "/.worktrees/fix/a"
  eq(wt.warning(path .. "/a.txt"), nil)
  claude_in(path, vim.uv.os_getpid())
  has(wt.warning(path .. "/a.txt"), "Claude")
end

function T.opening_uses_a_zellij_tab_and_goes_back_to_it()
  local app, top = project()
  local wt = require "worktrees"
  wt.create(wt.repo(app), "fix/a")
  write(
    top .. "/bin/zellij",
    '#!/bin/sh\nprintf "%s\\n" "$*" >> ' .. top .. "/log\n[ $2 = query-tab-names ] && cat " .. top .. "/tabs\nexit 0\n"
  )
  sh(top, "chmod", "+x", "bin/zellij")
  write(top .. "/tabs", "other\n")
  vim.env.PATH = top .. "/bin:" .. vim.env.PATH
  vim.env.ZELLIJ = "0"
  vim.notify = function() end
  local repo = wt.repo(app)
  wt.open(repo, tree(app, "fix/a"))
  local log = table.concat(vim.fn.readfile(top .. "/log"), "\n")
  has(log, "new-tab --name fix/a · app --cwd " .. app .. "/.worktrees/fix/a --close-on-exit -- nvim")
  write(top .. "/tabs", "other\nfix/a · app\n")
  wt.open(repo, tree(app, "fix/a"))
  has(table.concat(vim.fn.readfile(top .. "/log"), "\n"), "go-to-tab-name fix/a · app")
end

function T.opening_here_refuses_with_unsaved_files_and_moves_otherwise()
  local app = project()
  local wt = require "worktrees"
  wt.create(wt.repo(app), "fix/a")
  vim.env.ZELLIJ = nil
  local said = {}
  vim.notify = function(text) table.insert(said, text) end
  vim.fn.chdir(app)
  vim.cmd.edit "a.txt"
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "changed" })
  local repo = wt.repo(app)
  wt.open(repo, tree(app, "fix/a"))
  eq(vim.uv.cwd(), app)
  has(said[1], "a.txt")
  vim.cmd "silent write"
  wt.open(repo, tree(app, "fix/a"))
  eq(vim.uv.cwd(), app .. "/.worktrees/fix/a")
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.bo[b].buflisted then
      eq(vim.api.nvim_buf_get_name(b):find(app .. "/a.txt", 1, true), nil, "the old file is still open")
    end
  end
  vim.wait(5000, function() return exists(app .. "/.worktrees/fix/a/.env.local") end, 10)
  eq(exists(app .. "/.worktrees/fix/a/.env.local"), true)
end

if arg[1] then
  local ok, err = xpcall(T[arg[1]], debug.traceback)
  if not ok then io.write(err, "\n") end
  os.exit(ok and 0 or 1)
end

local jobs, failed, count = {}, 0, 0
for name in vim.spairs(T) do
  jobs[name] = vim.system({ vim.v.progpath, "-l", arg[0], name }, { text = true, timeout = 40000 })
end
for name, job in vim.spairs(jobs) do
  local r = job:wait()
  count = count + 1
  if r.code ~= 0 then
    failed = failed + 1
    io.write("FAIL  ", name:gsub("_", " "), "\n", r.stdout, r.stderr, "\n")
  end
end
io.write(("%d tests, %d failed\n"):format(count, failed))
os.exit(failed == 0 and 0 or 1)
