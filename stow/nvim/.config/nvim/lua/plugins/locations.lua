-- Move a place in the code between Neovim, Claude and the terminal, written as `src/file.ts:42`.
--
--   <Leader>y   copy the place you are at, or the lines you have selected (src/file.ts:12-30)
--   <Leader>Y   the same with the full path, for a Claude session in another folder
--   nvim src/file.ts:42   open a file at that line. `:e src/file.ts:42` works too.

---@param modifiers string for `expand()`: ":." is relative to the folder Neovim is in, ":p" is the full path
local function copy_location(modifiers)
  local path = vim.fn.expand("%" .. modifiers)
  if path == "" or vim.bo.buftype ~= "" then
    vim.notify("This is not a file", vim.log.levels.WARN)
    return
  end
  local first, last = vim.fn.line "v", vim.fn.line "."
  if first > last then
    first, last = last, first
  end
  local location = path .. ":" .. first .. (last > first and "-" .. last or "")
  vim.fn.setreg("+", location)
  vim.notify("Copied " .. location)
  if vim.fn.mode():match "^[vV\22]" then vim.api.nvim_feedkeys(vim.keycode "<Esc>", "n", false) end
end

--- Split "file.ts:42", "file.ts:42:7" (compilers) or "file.ts:12-30". Nothing when there is no such file.
---@return string? path, integer? line, integer? column
local function parse_location(name)
  local path, line, rest = name:match "^(.-):(%d+)(.*)$"
  if not path or vim.uv.fs_stat(name) or (vim.uv.fs_stat(path) or {}).type ~= "file" then return end
  return path, tonumber(line), tonumber(rest:match "^:(%d+)")
end

local function open_location(args)
  local path, line, column = parse_location(args.match)
  if not path or not line then return end
  vim.cmd.edit { vim.fn.fnameescape(path), mods = { keepalt = true } }
  vim.api.nvim_buf_delete(args.buf, { force = true })
  line = math.max(1, math.min(line, vim.api.nvim_buf_line_count(0)))
  vim.api.nvim_win_set_cursor(0, { line, math.max((column or 1) - 1, 0) })
  vim.cmd "normal! zvzz"
end

---@type LazySpec
return {
  "AstroNvim/astrocore",
  ---@type AstroCoreOpts
  opts = {
    autocmds = {
      open_location = {
        {
          event = "BufNewFile",
          pattern = "*:[0-9]*",
          nested = true, -- so that the real file gets its colors and language server
          desc = "Open file:line at that line",
          callback = open_location,
        },
      },
    },
    mappings = {
      n = {
        ["<Leader>y"] = { function() copy_location ":." end, desc = "Copy file:line" },
        ["<Leader>Y"] = { function() copy_location ":p" end, desc = "Copy /full/path/file:line" },
      },
      x = {
        ["<Leader>y"] = { function() copy_location ":." end, desc = "Copy file:lines" },
        ["<Leader>Y"] = { function() copy_location ":p" end, desc = "Copy /full/path/file:lines" },
      },
    },
  },
}
