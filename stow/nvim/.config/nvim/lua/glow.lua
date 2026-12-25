-- Neon for any theme: the theme keeps its own colours, turned up until they glow.
-- <Leader>uG turns it on and off, and it is remembered. Greys, comments and backgrounds stay as they are.

local M = {}

local remembered = vim.fs.joinpath(vim.fn.stdpath "state" --[[@as string]], "glow")

---@param colour integer
---@return number hue 0-360
---@return number saturation 0-1
---@return number lightness 0-1
local function to_hsl(colour)
  local r, g, b = math.floor(colour / 65536) / 255, math.floor(colour / 256) % 256 / 255, colour % 256 / 255
  local high, low = math.max(r, g, b), math.min(r, g, b)
  local light, range = (high + low) / 2, high - low
  if range == 0 then return 0, 0, light end
  local hue
  if high == r then
    hue = (g - b) / range % 6
  elseif high == g then
    hue = (b - r) / range + 2
  else
    hue = (r - g) / range + 4
  end
  return hue * 60, range / (1 - math.abs(2 * light - 1)), light
end

---@param hue number
---@param saturation number
---@param light number
---@return integer
local function from_hsl(hue, saturation, light)
  local reach = saturation * math.min(light, 1 - light)
  local function channel(n)
    local k = (n + hue / 30) % 12
    return math.floor((light - reach * math.max(-1, math.min(k - 3, 9 - k, 1))) * 255 + 0.5)
  end
  return channel(0) * 65536 + channel(8) * 256 + channel(4)
end

--- The same colour, lit up. Colours with almost no hue, such as plain text and comments, come back unchanged.
---@param colour integer
---@param dark boolean
---@return integer
function M.lit(colour, dark)
  local hue, saturation, light = to_hsl(colour)
  local chroma = saturation * (1 - math.abs(2 * light - 1))
  if chroma < 0.16 or (dark and light < 0.35) then return colour end
  if dark then
    light = math.max(math.min(light + 0.04, 0.72), 0.62)
  else
    light = math.min(light, 0.42)
  end
  return from_hsl(hue, math.max(saturation, 0.95), light)
end

--- Light up every colour the theme that is on now has set.
function M.apply()
  local dark = vim.o.background == "dark"
  for name, group in
    pairs(vim.api.nvim_get_hl(0, {}) --[[@as table<string, vim.api.keyset.get_hl_info>]])
  do
    if not group.link and (group.fg or group.sp) then
      local new = vim.deepcopy(group) --[[@as vim.api.keyset.highlight]]
      new.default = nil
      new.fg = group.fg and M.lit(group.fg, dark)
      new.sp = group.sp and M.lit(group.sp, dark)
      if new.fg ~= group.fg or new.sp ~= group.sp then vim.api.nvim_set_hl(0, name, new) end
    end
  end
  -- The colours of terminals, inside Neovim and in kitty (terminal_look.lua). 0, 7, 8 and 15 are black, white and grey.
  for _, index in ipairs { 1, 2, 3, 4, 5, 6, 9, 10, 11, 12, 13, 14 } do
    local set = vim.g["terminal_color_" .. index]
    local colour = type(set) == "string" and vim.api.nvim_get_color_by_name(set) or -1
    if colour >= 0 then vim.g["terminal_color_" .. index] = ("#%06x"):format(M.lit(colour, dark)) end
  end
end

function M.toggle()
  vim.g.glow = not vim.g.glow
  if vim.g.glow then
    vim.fn.writefile({}, remembered)
  else
    vim.fn.delete(remembered)
  end
  -- Loading the theme again brings its own colours back, and lights them up if this is on.
  if vim.g.colors_name then vim.cmd.colorscheme(vim.g.colors_name) end
  vim.notify("Glow " .. (vim.g.glow and "on" or "off"))
end

function M.setup()
  vim.g.glow = vim.uv.fs_stat(remembered) ~= nil
  -- Made before the plugins load, so it runs before what they do when the theme changes.
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("glow", { clear = true }),
    desc = "Light up the theme's colours",
    callback = function()
      if vim.g.glow then M.apply() end
    end,
  })
end

return M
