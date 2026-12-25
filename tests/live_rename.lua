-- Tests lua/live_rename.lua and lua/refactor.lua of the Neovim config with the real language servers, by typing in a real Neovim.
--
--   nvim -l tests/live_rename.lua            every language at the same time
--   nvim -l tests/live_rename.lua rust       one of them
--
-- It needs the config to be set up on this machine (the language servers come from Mason).

local PROJECTS = {
  rust = {
    files = {
      ["Cargo.toml"] = '[package]\nname = "x"\nversion = "0.1.0"\nedition = "2021"\n',
      ["src/main.rs"] = [[
mod util;

struct Point {
    left: i32,
}

fn main() -> std::io::Result<()> {
    let dirs = std::fs::read_dir(".")?;
    for dir in dirs {
        let file = dir?;
        println!("{file:?} {}", file.file_name().to_string_lossy());
    }
    let left = util::helper(1);
    let p = Point { left };
    let total = left + p.left;
    println!("{left} {total}");
    Ok(())
}
]],
      ["src/util.rs"] = "pub fn helper(count: i32) -> i32 {\n    count + 1\n}\n",
    },
    open = "src/main.rs",
  },
  ts = {
    files = {
      ["package.json"] = '{"name":"x"}',
      ["tsconfig.json"] = '{"compilerOptions":{"strict":true,"module":"esnext","moduleResolution":"bundler","jsx":"preserve"},"include":["src"]}',
      ["src/a.ts"] = [[
import { total } from "./b";

export function area(width: number, height: number) {
  const size = width * height;
  const box = { size, width };
  return total(size) + box.size;
}

export function read(props: { data: number; error: number }) {
  const { data } = props;
  return data + data;
}

export function mix(first: number) {
  const second = 2;
  return first + second;
}
export const twice = (n: number, m = n) => n + n + m; export const größe = twice(1) + twice(2);
export const doppelt = größe + größe;
]],
      ["src/c.tsx"] = 'export function Card(props: { items: string[] }) {\n  return <p title="x">{props.items.length}</p>;\n}\n',
      ["src/b.ts"] = "export function total(amount: number) {\n  return amount + amount;\n}\n",
    },
    open = "src/a.ts",
  },
  go = {
    files = {
      ["go.mod"] = "module x\n\ngo 1.22\n",
      ["main.go"] = [[
package main

import "fmt"

// helper adds one.
func helper(count int) int {
	return count + 1
}

func main() {
	file := helper(1)
	if file > 1 {
		fmt.Println(file, helper(file))
	}
}
]],
      ["other.go"] = "package main\n\nfunc other() int { return helper(2) }\n",
    },
    open = "main.go",
  },
  lua = {
    files = {
      [".luarc.json"] = "{}",
      ["a.lua"] = "local function helper(count)\n  return count + 1\nend\nlocal file = helper(1)\nprint(file, helper(file))\n",
    },
    open = "a.lua",
  },
}

local CASES = {
  rust = {
    { "extract a variable and name it", at = { 15, "left + p" }, keys = { "v12l", "<Space>rv", "both", "<Esc>" }, wait = 700,
      now = { "    let both = left + p.left;\n    let total = both;" }, undo = 2 },
    { "extract a variable, typing without a pause", at = { 15, "left + p" }, fast = "v12l rvboth<Esc>", wait = 1500,
      now = { "    let both = left + p.left;\n    let total = both;" }, undo = 2 },
    { "extract a variable and keep its name", at = { 15, "left + p" }, keys = { "v12l", "<Space>rv", "<Esc>" }, wait = 700,
      now = { "    let var_name = left + p.left;\n    let total = var_name;" }, undo = 1 },
    { "extract a function and name it", at = { 13, "util::" }, keys = { "v14l", "<Space>rf", "begin", "<Esc>" }, wait = 700,
      now = { "let left = begin();", "fn begin() -> i32 {\n    util::helper(1)" }, undo = 2 },
    { "inline a variable", at = { 14, "p =" }, keys = { "<Space>ri" }, wait = 2500,
      now = { "let total = left + Point { left }.left;" }, undo = 1 },
    { "no inline when a text uses it, because Rust leaves that", at = { 13, "left" }, keys = { "<Space>ri" }, wait = 700,
      now = { "let left = util::helper(1);", 'println!("{left} {total}");' }, says = "`left` is used inside a text" },
    { "no inline of a macro", at = { 16, "println" }, keys = { "<Space>ri" }, wait = 700,
      now = { 'println!("{left} {total}");' }, says = "No variable to inline here" },
    { "typing after ciw follows, also inside a string", at = { 10, "file" }, keys = { "ciw", "en", "try", "<Esc>" },
      during = { [2] = { 'println!("{en:?} {}", en.file_name' } },
      now = { "let entry = dir?;", 'println!("{entry:?} {}", entry.file_name()' }, undo = true },
    { "fast typing", at = { 10, "file" }, fast = "ciwentry<Esc>",
      now = { "let entry = dir?;", 'println!("{entry:?} {}", entry.file_name()' }, undo = true },
    { "adding to a name", at = { 10, "e = dir" }, keys = { "a", "_name", "<Esc>" },
      now = { "let file_name = dir?;", "{file_name:?} {}\", file_name.file_name()" }, undo = true },
    { "caw takes the space too", at = { 10, "file" }, keys = { "caw", "entry", "<Esc>" },
      now = { "let entry= dir?;", "{entry:?} {}\", entry.file_name()" }, undo = true },
    { "caw with the space typed", at = { 10, "file" }, keys = { "caw", "entry ", "<Esc>" },
      now = { "let entry = dir?;", "{entry:?} {}\", entry.file_name()" }, undo = true },
    { "caw at a use is only that use", at = { 15, "left + p" }, keys = { "caw", "dirs", "<Esc>" },
      now = { "let total = dirs+ p.left", "let left = util", "Point { left }" } },
    { "daw is not a rename", at = { 10, "file" }, keys = { "daw" },
      now = { "let = dir?;", "{file:?} {}\", file.file_name()" } },
    { "a use is only that use", at = { 11, "file.file" }, keys = { "ciw", "dirs", "<Esc>" },
      now = { "let file = dir?;", '"{file:?} {}", dirs.file_name()' } },
    { "putting mut in front changes nothing else", at = { 13, "left" }, keys = { "i", "mu", "t ", "<Esc>" },
      now = { "let mut left = util", "Point { left }", "{left} {total}" } },
    { "a type after the name changes nothing else", at = { 13, "t = util" }, keys = { "a", ": ", "i32", "<Esc>" },
      now = { "let left: i32 = util", "Point { left }", "{left} {total}" } },
    { "mut and a new name", at = { 13, "left" }, keys = { "ciw", "mut ", "side", "<Esc>" },
      now = { "let mut side = util", "Point { left: side }", "let total = side + p.left", "{side} {total}" }, undo = true },
    { "a field leaves the variable of the same name alone", at = { 4, "left" }, keys = { "ciw", "x", "<Esc>" },
      now = { "    x: i32", "let left = util", "Point { x: left }", "left + p.x" }, undo = true },
    { "emptied and left: the rest stays", at = { 10, "file" }, keys = { "ciw", "<Esc>" },
      now = { "let  = dir?;", "{file:?} {}\", file.file_name()" } },
    { "the key, at a use", at = { 11, "file.file" }, keys = { " lr", "entry", "<CR>" },
      now = { "let entry = dir?;", "{entry:?} {}\", entry.file_name()" }, undo = true, lines = 0 },
    { "the key, called off", at = { 11, "file.file" }, keys = { " lr", "entry", "<C-c>" },
      now = { "let file = dir?;", "{file:?} {}\", file.file_name()" } },
    { "the key, then Esc at once", at = { 11, "file.file" }, keys = { " lr", "<Esc>" },
      now = { "let file = dir?;", "{file:?} {}\", file.file_name()" } },
    { "the key, in shorthand", at = { 14, "left" }, keys = { " lr", "side", "<CR>" },
      now = { "let side = util", "Point { left: side }", "side + p.left" }, undo = true },
    { "undo and x are not renames", at = { 10, "file" }, keys = { "x", "u", "xx", "" },
      now = { "let le = dir?;", "{file:?} {}\", file.file_name()" } },
    { "a new line with a new variable", at = { 10, "file" }, keys = { "olet entry = 1;<CR>let entry = entry;", "<Esc>" },
      now = { "let entry = 1;", "let entry = entry;", "let file = dir?;" } },
    { "a name that is taken gets a warning", at = { 15, "total" }, keys = { "ciw", "left", "<Esc>" },
      now = { "let left = left + p.left", "{left} {left}" }, says = "already in use on line" },
    { "a function in another file", open = "src/util.rs", at = { 1, "helper" }, keys = { "ciw", "assist", "<Esc>" },
      now = { "pub fn assist(count" }, other = { ["src/main.rs"] = "util::assist(1)" }, says = "1 other file" },
    { "dot repeats only the edit", at = { 10, "file" }, keys = { "ciw", "entry", "<Esc>", "3j^w", "." },
      now = { "let entry = dir?;", "let entry = util", "Point { left }", "{left} {total}" } },
    { "changing a selection", at = { 10, "file" }, keys = { "viwc", "entry", "<Esc>" },
      now = { "let entry = dir?;", "{entry:?} {}\", entry.file_name()" }, undo = true },
    { "backspace over the name", at = { 10, "e = dir" }, keys = { "a", "<BS><BS>", "nd", "<Esc>" },
      now = { "let find = dir?;", "{find:?} {}\", find.file_name()" }, undo = true },
    { "moving to another line ends it", at = { 10, "file" }, keys = { "ciw", "entry", "<C-e>", "<Down>", "x", "<Esc>" },
      now = { "let entry = dir?;", "entry.file_name()" } },
  },
  ts = {
    { "extract a variable and name it", at = { 4, "width" }, keys = { "v13l", "<Space>rv", "surface", "<Esc>" }, wait = 700,
      now = { "  const surface = width * height;\n  const size = surface;" }, undo = 2 },
    { "extract a function, choose where, and name it", at = { 4, "width" },
      keys = { "v13l", "<Space>rf", "<CR>", "measure", "<Esc>" }, wait = 700,
      now = { "const size = measure();", "function measure() {" }, undo = 2 },
    { "inline a variable", at = { 4, "size" }, keys = { "<Space>ri" }, wait = 700,
      now = { "const box = { size: width * height, width };" }, undo = 1 },
    { "extract from JSX", open = "src/c.tsx", at = { 2, "props" }, keys = { "v17l", "<Space>rv", "count", "<Esc>" }, wait = 700,
      now = { '  const count = props.items.length;\n  return <p title="x">{count}</p>;' }, undo = 2 },
    { "half an expression", at = { 4, "size" }, keys = { "v8l", "<Space>rv" }, wait = 700,
      now = { "const size = width * height;" }, says = "Nothing to extract here" },
    { "no variable to inline", at = { 6, "return" }, keys = { "<Space>ri" }, wait = 700,
      now = { "return total(size) + box.size;" }, says = "No variable to inline here" },
    { "shorthand keeps its field", at = { 4, "size" }, keys = { "ciw", "area2", "<Esc>" },
      now = { "const area2 = width", "{ size: area2, width }", "total(area2) + box.size" }, undo = true },
    { "fast typing", at = { 4, "size" }, fast = "ciwarea2<Esc>",
      now = { "const area2 = width", "{ size: area2, width }", "total(area2) + box.size" }, undo = true },
    { "a parameter", at = { 3, "width" }, keys = { "ciw", "w", "<Esc>" },
      now = { "area(w: number", "size = w * height", "{ size, width: w }" }, undo = true },
    { "caw that took the space before", at = { 3, "height" }, keys = { "caw", "tall", "<Esc>" },
      now = { "(width: number,tall: number)", "size = width * tall" }, undo = true },
    { "picking another field is not a rename", at = { 10, "data" }, keys = { "ciw", "error", "<Esc>" },
      now = { "const { error } = props", "return data + data" } },
    { "several on the same line", at = { 18, "n: number" }, keys = { "ciw", "long", "er", "<Esc>" },
      now = { "(longer: number, m = longer) => longer + longer + m; export const größe" }, undo = true },
    { "a name with accents", at = { 18, "größe" }, keys = { "ciw", "höhe", "<Esc>" },
      now = { "export const höhe = twice(1)", "doppelt = höhe + höhe" }, undo = true },
    { "accepting a completion as the name", at = { 4, "size" }, keys = { "ciw", "heig", "<C-n>", "<C-y>", "<Esc>" },
      now = { "const height = width", "{ size: height, width }", "total(height)" }, undo = true, says = "on line 3" },
    { "an import is not a declaration", at = { 1, "total" }, keys = { "ciw", "sum", "<Esc>" },
      now = { "import { sum }", "return total(size)" } },
    { "a name that is taken gets a warning", at = { 15, "second" }, keys = { "ciw", "first", "<Esc>" },
      now = { "const first = 2", "return first + first" }, says = "already in use on line 14" },
    { "a function in another file, and undo everywhere", open = "src/b.ts", at = { 1, "total" },
      keys = { "ciw", "sum", "<Esc>", ":LiveRename undo<CR>" },
      now = { "function total(" }, other = { ["src/a.ts"] = "return total(size)" }, says = "Undone in 2 files" },
    { "off with the toggle", at = { 4, "size" }, keys = { ":LiveRename toggle<CR>", "ciw", "s", "<Esc>", ":LiveRename toggle<CR>" },
      now = { "const s = width", "{ size, width }" } },
  },
  go = {
    { "extract a variable and name it", at = { 13, "helper" }, keys = { "v11l", "<Space>rv", "again", "<Esc>" }, wait = 700,
      now = { "\t\tagain := helper(file)\n\t\tfmt.Println(file, again)" }, undo = 2 },
    { "extract a line into a function and name it", at = { 11, "file" }, keys = { "V", "<Space>rf", "begin", "<Esc>" }, wait = 700,
      now = { "\tfile := begin()\n", "func begin() int {\n\tfile := helper(1)\n\treturn file" }, undo = 2 },
    { "inline a use", at = { 12, "file" }, keys = { "<Space>ri" }, wait = 700, now = { "if helper(1) > 1 {" }, undo = 1 },
    { "inline goes per use", at = { 11, "file" }, keys = { "<Space>ri" }, wait = 700,
      now = { "file := helper(1)" }, says = "put the cursor on a use" },
    { "a variable", at = { 11, "file" }, keys = { "ciw", "entry", "<Esc>" },
      now = { "entry := helper(1)", "if entry > 1", "Println(entry, helper(entry))" }, undo = true },
    { "a function: its comment and the other file too", at = { 6, "helper" }, keys = { "ciw", "assist", "<Esc>" },
      now = { "// assist adds one", "func assist(", "file := assist(1)" },
      other = { ["other.go"] = "return assist(2)" }, says = "1 other file" },
    { "a recorded macro types only what it says", at = { 11, "file" }, keys = { "qqciwentry<Esc>q", "u", "@q" },
      now = { "entry := helper(1)", "if file > 1" } },
  },
  lua = {
    { "a server without refactorings", at = { 4, "helper(1)" }, keys = { "v8l", "<Space>rv" }, wait = 700,
      now = { "local file = helper(1)\n" }, says = "Nothing to extract here" },
    { "a variable", at = { 4, "file" }, keys = { "ciw", "entry", "<Esc>" },
      now = { "local entry = helper(1)", "print(entry, helper(entry))" }, undo = true },
    { "typing faster than the server answers", at = { 4, "file" }, fast = "ciwentry<Esc>",
      now = { "local entry = helper(1)", "print(entry, helper(entry))" }, undo = true },
  },
}

local function run(lang, part, parts)
  local project, failed = PROJECTS[lang], 0
  local dir = vim.fn.tempname()
  for name, text in pairs(project.files) do
    vim.fn.mkdir(vim.fs.dirname(dir .. "/" .. name), "p")
    vim.fn.writefile(vim.split(text, "\n"), dir .. "/" .. name, "b")
  end
  dir = vim.uv.fs_realpath(dir)
  vim.system({ "git", "init", "-q" }, { cwd = dir }):wait()
  local nvim = vim.fn.jobstart({ vim.v.progpath, "--embed", "--headless", project.open }, { cwd = dir, rpc = true })
  local function lua(code, ...) return vim.rpcrequest(nvim, "nvim_exec_lua", code, { ... }) end
  local function text(name)
    return table.concat(lua("return vim.api.nvim_buf_get_lines(vim.fn.bufadd(...), 0, -1, false)", dir .. "/" .. name), "\n")
  end
  lua [[
    SAID = {}
    local echo = vim.api.nvim_echo
    vim.api.nvim_echo = function(c, ...) SAID[#SAID + 1] = c[1] and c[1][1] or "" return echo(c, ...) end
  ]]
  vim.wait(1000)
  lua 'vim.api.nvim_exec_autocmds("UIEnter", {})' -- loads what waits for a screen, like the picker
  vim.wait(3000)
  local ready = vim.wait(40000, function()
    return lua [[
      for _, c in ipairs(vim.lsp.get_clients { bufnr = 0, method = "textDocument/rename" }) do
        local r = c:request_sync("textDocument/documentSymbol", { textDocument = vim.lsp.util.make_text_document_params() }, 1000)
        if r and r.result and #r.result > 0 and vim.tbl_isempty(c.progress.pending or {}) then return true end
      end
      return false
    ]]
  end, 300)
  vim.wait(1500)
  lua "vim.v.errmsg = ''"
  if not ready then print(lang .. ": the language server did not start") failed = 1 end

  local cases = {}
  for i, case in ipairs(ready and CASES[lang] or {}) do
    if i % parts == part then cases[#cases + 1] = case end
  end
  for _, case in ipairs(cases) do
    local open = case.open or project.open
    local problems = {}
    local function check(have, want, what)
      if not have:find(want, 1, true) then problems[#problems + 1] = ("%s: no `%s`"):format(what, want) end
    end
    lua([[
      local open, row, needle = ...
      vim.cmd.stopinsert()
      for _, b in ipairs(vim.api.nvim_list_bufs()) do
        if vim.bo[b].buftype == "" and vim.bo[b].modified then vim.api.nvim_buf_call(b, function() vim.cmd "silent edit!" end) end
      end
      vim.cmd("silent edit " .. open)
      local line = vim.api.nvim_buf_get_lines(0, row - 1, row, false)[1]
      vim.api.nvim_win_set_cursor(0, { row, line:find(needle, 1, true) - 1 })
      SAID = {}
      vim.notify = function(m) SAID[#SAID + 1] = m end
    ]], open, case.at[1], case.at[2])
    vim.wait(700) -- the server reads the text again
    local count = #vim.split(text(open), "\n")
    for key in (case.fast or ""):gsub("<Esc>", "\27"):gmatch "." do
      vim.rpcrequest(nvim, "nvim_input", key)
      vim.wait(12)
    end
    if case.fast then vim.wait(case.wait or 500) end
    for i, keys in ipairs(case.keys or {}) do
      vim.rpcrequest(nvim, "nvim_input", keys)
      vim.wait(case.wait or 350)
      for _, want in ipairs(case.during and case.during[i] or {}) do
        check(text(open), want, "while typing")
      end
    end
    vim.wait(300)
    local after = text(open)
    for _, want in ipairs(case.now) do
      check(after, want, "after")
    end
    if case.lines and #vim.split(after, "\n") ~= count + case.lines then problems[#problems + 1] = "the number of lines changed" end
    for name, want in pairs(case.other or {}) do
      check(text(name), want, name)
    end
    if case.says then check(table.concat(lua "return SAID", "\n"), case.says, "message") end
    if case.undo then
      vim.rpcrequest(nvim, "nvim_input", ("u"):rep(case.undo == true and 1 or case.undo))
      vim.wait(300)
      if text(open) .. "\n" ~= project.files[open] and text(open) ~= project.files[open] then problems[#problems + 1] = "undo did not bring everything back:\n" .. text(open) end
    end
    local left = lua [[
      local marks = #vim.api.nvim_buf_get_extmarks(0, vim.api.nvim_create_namespace "live_rename", 0, -1, {})
      local held = false
      for _, c in ipairs(vim.lsp.get_clients()) do
        held = held or debug.getinfo(c.rpc.notify, "S").source:find("live_rename", 1, true) ~= nil
      end
      return { marks = marks, held = held, mode = vim.api.nvim_get_mode().mode, err = vim.v.errmsg }
    ]]
    if left.marks > 0 then problems[#problems + 1] = "marks were left behind" end
    if left.held then problems[#problems + 1] = "the server is still held" end
    if left.mode ~= "n" then problems[#problems + 1] = "mode is " .. left.mode end
    if left.err ~= "" then
      problems[#problems + 1] = "error: " .. left.err
      lua "vim.v.errmsg = ''"
    end
    print(("%s  %s: %s"):format(#problems == 0 and "ok  " or "FAIL", lang, case[1]))
    if #problems > 0 then
      failed = failed + 1
      print("        " .. table.concat(problems, "\n        ") .. "\n" .. after:gsub("\n", "\n        | ") .. "\n        said: " .. vim.inspect(lua "return SAID") .. "\n        messages: " .. lua "return vim.fn.execute 'messages'")
    end
  end
  -- Without autocmds, or AstroNvim saves this as your last session and SmartMotion adds it to its history.
  vim.rpcnotify(nvim, "nvim_command", "noautocmd qa!")
  if vim.fn.jobwait({ nvim }, 5000)[1] == -1 then vim.fn.jobstop(nvim) end
  vim.fn.delete(dir, "rf")
  return failed
end

--- Newer versions of rust-analyzer choose a name themselves, which can be the name of the variable next to it.
local function names_are_found()
  package.path = vim.fs.dirname(vim.fs.dirname(vim.fs.abspath(arg[0]))) .. "/stow/nvim/.config/nvim/lua/?.lua;" .. package.path
  local find, ok = require("refactor").find_new_name, true
  local function check(what, before, after, declared, is_call, row, col)
    local r, c = find(before, after, declared, is_call)
    local good = r == row and c == col
    ok = ok and good
    print(("%s  names: %s%s"):format(good and "ok  " or "FAIL", what, good and "" or (" (%s, %s)"):format(r, c)))
  end
  local fn = { "fn%s+([%w_]+)" }
  check("a function named like the variable", { "let left = a + 1;", "}" }, { "let left = left(a);", "}", "", "fn left(a: i32) -> i32 {" }, fn, true, 0, 11)
  check("a variable named like a field", { "foo(p.len());" }, { "let len = p.len();", "foo(len);" }, { "let%s+([%w_]+)" }, false, 0, 4)
  check("nothing new", { "a" }, { "b" }, fn, true, nil, nil)
  return ok
end

if arg[1] then os.exit(run(arg[1], tonumber(arg[2]) or 0, tonumber(arg[3]) or 1) == 0 and 0 or 1) end
local jobs = {}
for lang in vim.spairs(PROJECTS) do
  local parts = math.ceil(#CASES[lang] / 7) -- a Neovim for each seven cases
  for part = 0, parts - 1 do
    jobs[lang .. part] = vim.system({ vim.v.progpath, "-l", arg[0], lang, tostring(part), tostring(parts) }, { text = true })
  end
end
local failed = not names_are_found()
for _, job in vim.spairs(jobs) do
  local r = job:wait()
  io.write(r.stdout, r.stderr)
  failed = failed or r.code ~= 0
end
os.exit(failed and 1 or 0)
