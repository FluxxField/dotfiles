-- Gives kitty the colours of the theme that is on, so the terminal matches Neovim.
-- zellij and Claude Code use kitty's colours, so they follow. kitty.conf reads the file this writes.
-- The same colours also go to delta, to a Claude Code theme and, under WSL, to a Windows Terminal colour
-- scheme, all called "Neovim" where they need a name.

local M = {}

local state = vim.fn.stdpath "state" --[[@as string]]

--- Where to find each of the 16 colours when the theme does not set them.
local groups = {
  [0] = {},
  { "DiagnosticError", "Error" },
  { "String", "DiagnosticOk" },
  { "DiagnosticWarn", "WarningMsg" },
  { "Function", "Identifier" },
  { "Keyword", "Statement" },
  { "Type", "Special" },
  {},
}

---@param colour integer
local function hex(colour) return ("#%06x"):format(colour) end

---@param colour integer
---@return number 0 is black, 1 is white
local function brightness(colour)
  local r, g, b = math.floor(colour / 65536), math.floor(colour / 256) % 256, colour % 256
  return (0.299 * r + 0.587 * g + 0.114 * b) / 255
end

---@param colour integer
---@param by number
---@return integer
local function darker(colour, by)
  local function channel(size) return math.floor(math.floor(colour / size) % 256 * by) * size end
  return channel(65536) + channel(256) + channel(1)
end

---@param name string
---@return vim.api.keyset.get_hl_info
local function look(name) return vim.api.nvim_get_hl(0, { name = name, link = false }) end

--- The theme's colours as kitty settings, or nil when it leaves the background to the terminal.
---@return string?
function M.colours()
  local normal = look "Normal"
  if not (normal.fg and normal.bg) then return end

  ---@param index integer
  ---@return integer
  local function colour(index)
    local set = vim.g["terminal_color_" .. index]
    local value = type(set) == "string" and vim.api.nvim_get_color_by_name(set) or -1
    if value >= 0 then return value end
    for _, name in ipairs(groups[index % 8]) do
      local fg = look(name).fg
      if fg then return fg end
    end
    return index == 0 and darker(normal.bg, 0.7) or normal.fg
  end

  local palette = {}
  for index = 0, 15 do
    palette[index] = colour(index)
  end
  if vim.o.background == "dark" then
    -- The bars in zellij are black and their quiet text is grey: make those Neovim's status line and comments.
    local bar = look("StatusLine").bg
    local close = bar and bar ~= normal.bg and math.abs(brightness(bar) - brightness(normal.bg)) < 0.1
    palette[0] = close and bar or darker(normal.bg, 0.7)
    palette[8] = look("Comment").fg or palette[8]
  end

  local lines = {
    "# Written by Neovim (lua/terminal_look.lua) each time its theme changes.",
    "background " .. hex(normal.bg),
    "foreground " .. hex(normal.fg),
    "cursor " .. hex(normal.fg),
    "cursor_text_color " .. hex(normal.bg),
    "selection_background " .. hex(look("Visual").bg or palette[8]),
    "selection_foreground none",
    "url_color " .. hex(palette[4]),
    "active_border_color " .. hex(palette[4]),
    "inactive_border_color " .. hex(palette[8]),
    "active_tab_background " .. hex(palette[4]),
    "active_tab_foreground " .. hex(palette[0]),
    "inactive_tab_background " .. hex(palette[0]),
    "inactive_tab_foreground " .. hex(palette[7]),
    "tab_bar_background " .. hex(palette[0]),
  }
  for index = 0, 15 do
    lines[#lines + 1] = "color" .. index .. " " .. hex(palette[index])
  end
  return table.concat(lines, "\n") .. "\n"
end

---@param conf string what M.colours() returned
---@return table<string, string>
local function read(conf)
  local set = {}
  for key, value in conf:gmatch "([%w_]+) (#%x+)" do
    set[key] = value
  end
  return set
end

--- `from` with some of `to` in it, for quiet backgrounds.
---@param from string
---@param to string
---@param much number 0 is all `from`, 1 is all `to`
---@return string
local function mix(from, to, much)
  local out = "#"
  for at = 2, 6, 2 do
    local a, b = tonumber(from:sub(at, at + 1), 16), tonumber(to:sub(at, at + 1), 16)
    out = out .. ("%02x"):format(math.floor(a + (b - a) * much + 0.5))
  end
  return out
end

--- A Windows Terminal scheme, in the form it reads from its Fragments folder.
---@param conf string
---@return string
function M.scheme(conf)
  local set = read(conf)
  local lines = {
    '"name": "Neovim"',
    ('"background": "%s"'):format(set.background),
    ('"foreground": "%s"'):format(set.foreground),
    ('"cursorColor": "%s"'):format(set.cursor),
    ('"selectionBackground": "%s"'):format(set.selection_background),
  }
  for index, name in ipairs { "black", "red", "green", "yellow", "blue", "purple", "cyan", "white" } do
    lines[#lines + 1] = ('"%s": "%s"'):format(name, set["color" .. index - 1])
    lines[#lines + 1] = ('"bright%s": "%s"'):format(name:gsub("^%l", string.upper), set["color" .. index + 7])
  end
  return '{ "schemes": [ {\n  ' .. table.concat(lines, ",\n  ") .. "\n} ] }\n"
end

--- The backgrounds of changed lines in delta. The rest of its look is in ~/.config/git/delta.inc.
---@param conf string
---@return string
function M.delta(conf)
  local set = read(conf)
  local bg, red, green = set.background, set.color1, set.color2
  local lines = {
    "# Written by Neovim (lua/terminal_look.lua) each time its theme changes.",
    "[delta]",
    ("\t%s = true"):format(vim.o.background),
    ('\tminus-style = "syntax %s"'):format(mix(bg, red, 0.16)),
    ('\tminus-emph-style = "syntax %s"'):format(mix(bg, red, 0.38)),
    ('\tplus-style = "syntax %s"'):format(mix(bg, green, 0.16)),
    ('\tplus-emph-style = "syntax %s"'):format(mix(bg, green, 0.38)),
  }
  return table.concat(lines, "\n") .. "\n"
end

--- A Claude Code theme. Names of the colours: https://code.claude.com/docs/en/terminal-config
--- Not on its "ansi" base: that one turns the backgrounds of changed lines grey.
---@param conf string
---@return string
function M.claude(conf)
  local set = read(conf)
  local bg, fg = set.background, set.foreground
  local function c(index) return set["color" .. index] end
  local colours = {
    { "text", fg },
    { "inverseText", bg },
    { "inactive", c(8) },
    { "inactiveShimmer", c(7) },
    { "subtle", mix(bg, c(8), 0.6) },
    { "claude", c(4) },
    { "claudeShimmer", c(12) },
    { "clawd_body", c(4) },
    { "clawd_background", bg },
    { "suggestion", c(4) },
    { "remember", c(4) },
    { "ide", c(4) },
    { "permission", c(6) },
    { "permissionShimmer", c(14) },
    { "planMode", c(6) },
    { "autoAccept", c(5) },
    { "merged", c(5) },
    { "effortUltra", c(5) },
    { "bashBorder", c(13) },
    { "success", c(2) },
    { "error", c(1) },
    { "warning", c(3) },
    { "warningShimmer", c(11) },
    { "fastMode", c(3) },
    { "fastModeShimmer", c(11) },
    { "promptBorder", c(8) },
    { "promptBorderShimmer", c(7) },
    { "diffAdded", mix(bg, c(2), 0.16) },
    { "diffAddedDimmed", mix(bg, c(2), 0.08) },
    { "diffAddedWord", mix(bg, c(2), 0.38) },
    { "diffRemoved", mix(bg, c(1), 0.16) },
    { "diffRemovedDimmed", mix(bg, c(1), 0.08) },
    { "diffRemovedWord", mix(bg, c(1), 0.38) },
    { "userMessageBackground", mix(bg, fg, 0.07) },
    { "userMessageBackgroundHover", mix(bg, fg, 0.12) },
    { "bashMessageBackgroundColor", mix(bg, c(13), 0.1) },
    { "memoryBackgroundColor", mix(bg, c(4), 0.1) },
    { "composerSidebarBackground", c(0) },
    { "selectionBg", set.selection_background },
    { "rate_limit_fill", c(4) },
    { "rate_limit_empty", mix(bg, fg, 0.15) },
    { "briefLabelYou", c(6) },
    { "briefLabelClaude", c(4) },
  }
  local agents = { red = 1, green = 2, yellow = 3, blue = 4, purple = 5, cyan = 6, orange = 11, pink = 13 }
  for name, index in vim.spairs(agents) do
    colours[#colours + 1] = { name .. "_FOR_SUBAGENTS_ONLY", c(index) }
  end
  local lines = {}
  for index, colour in ipairs(colours) do
    lines[index] = ('    "%s": "%s"'):format(colour[1], colour[2])
  end
  return ('{\n  "name": "Neovim",\n  "base": "%s",\n  "overrides": {\n%s\n  }\n}\n'):format(
    vim.o.background,
    table.concat(lines, ",\n")
  )
end

--- Save the colours if they are new, then tell whoever reads them.
---@param path string
---@param tell? fun()
---@param new? string
---@return boolean saved
function M.write(path, tell, new)
  new = new or M.colours()
  if not new or (vim.uv.fs_stat(path) and vim.fn.readblob(path) == new) then return false end
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  if vim.fn.writefile(vim.split(new, "\n"), path, "b") ~= 0 then return false end
  if tell then tell() end
  return true
end

local function reload_kitty()
  if vim.fn.executable "pkill" == 1 then vim.system { "pkill", "-USR1", "-x", "kitty" } end
end

--- Windows Terminal reads its colour schemes again when its settings file gets a new date.
---@param scheme string
---@param users? string where the Windows home folders are
function M.windows_terminal(scheme, users)
  local settings = "/AppData/Local/Packages/Microsoft.WindowsTerminal_8wekyb3d8bbwe/LocalState/settings.json"
  for _, found in ipairs(vim.fn.glob((users or "/mnt/c/Users") .. "/*" .. settings, true, true)) do
    local home = found:sub(1, -#settings - 1)
    local fragment = home .. "/AppData/Local/Microsoft/Windows Terminal/Fragments/Neovim/theme.json"
    M.write(fragment, function() vim.uv.fs_utime(found, os.time(), os.time()) end, scheme)
  end
end

--- Give every program its colours.
---@param to? string folder for the files that are not in another program's own folder
---@param accounts? string where the Claude Code accounts are
---@param users? string
function M.apply(to, accounts, users)
  local conf = M.colours()
  if not conf then return end
  to = to or state
  M.write(vim.fs.joinpath(to, "kitty-colors.conf"), reload_kitty, conf)
  M.write(vim.fs.joinpath(to, "delta.gitconfig"), nil, M.delta(conf))
  accounts = accounts or vim.fs.normalize "~/.claude-accounts"
  for _, settings in ipairs(vim.fn.glob(accounts .. "/*/settings.json", true, true)) do
    M.write(vim.fs.joinpath(vim.fs.dirname(settings), "themes", "neovim.json"), nil, M.claude(conf))
  end
  if vim.fn.has "wsl" == 1 then
    -- The Windows disk is slow: only go there when the colours in our own copy are old.
    local scheme = M.scheme(conf)
    M.write(vim.fs.joinpath(to, "windows-terminal.json"), function() M.windows_terminal(scheme, users) end, scheme)
  end
end

function M.setup()
  -- A Neovim with its own state folder is a test: its theme is not the one you chose
  if state ~= vim.fs.normalize "~/.local/state/nvim" then return end
  local group = vim.api.nvim_create_augroup("terminal_look", { clear = true })
  vim.api.nvim_create_autocmd("ColorSchemePre", {
    group = group,
    desc = "Forget the last theme's terminal colours, not every theme sets its own",
    callback = function()
      for index = 0, 15 do
        vim.g["terminal_color_" .. index] = nil
      end
    end,
  })
  local latest = 0
  vim.api.nvim_create_autocmd({ "ColorScheme", "UIEnter" }, {
    group = group,
    desc = "Give the terminal, delta and Claude Code the theme's colours",
    callback = function()
      latest = latest + 1
      local mine = latest
      -- Themes are flicked through quickly in the picker: wait for the one that stays.
      vim.defer_fn(function()
        if mine == latest and #vim.api.nvim_list_uis() > 0 then M.apply() end
      end, 300)
    end,
  })
end

return M
