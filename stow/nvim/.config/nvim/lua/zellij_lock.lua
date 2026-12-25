-- Zellij's autolock plugin locks zellij while Neovim is focused, so zellij's keys
-- don't steal ours. It goes by the command a pane is running, so it misses a Neovim
-- that something else opened (`git commit` shows up as "git"). This covers those.
local M = {}

--- Does `zellij action list-clients` show someone in this pane?
---@param clients string
---@param pane string
function M.focused(clients, pane)
  for line in vim.gsplit(clients, "\n") do
    if line:match "^%d+%s+(%S+)" == "terminal_" .. pane then return true end
  end
  return false
end

function M.setup()
  local pane = vim.env.ZELLIJ_PANE_ID
  if vim.env.ZELLIJ == nil or pane == nil or vim.fn.executable "zellij" == 0 then return end

  local leaving = false
  -- Zellij also sends "focus gained" to the pane you just left when a new pane opens,
  -- so ask it who has the focus before locking.
  local function lock()
    if #vim.api.nvim_list_uis() == 0 then return end
    vim.system({ "zellij", "action", "list-clients" }, { text = true }, function(out)
      if leaving or not M.focused(out.stdout or "", pane) then return end
      vim.system { "zellij", "action", "switch-mode", "locked" }
    end)
  end

  local group = vim.api.nvim_create_augroup("zellij_lock", { clear = true })
  vim.api.nvim_create_autocmd({ "FocusGained", "VimResume" }, {
    group = group,
    desc = "Lock zellij while Neovim is focused",
    callback = function()
      leaving = false
      lock()
    end,
  })
  vim.api.nvim_create_autocmd("UIEnter", {
    group = group,
    once = true,
    desc = "Lock zellij when Neovim opens",
    callback = function()
      lock()
      -- Autolock looks at a new command 0.3 s after it starts, sees "git" and unlocks. Ask once more after that.
      vim.defer_fn(lock, 700)
    end,
  })
  vim.api.nvim_create_autocmd({ "VimLeave", "VimSuspend" }, {
    group = group,
    desc = "Unlock zellij when Neovim closes",
    callback = function()
      if leaving or #vim.api.nvim_list_uis() == 0 then return end
      leaving = true
      vim.system({ "zellij", "action", "switch-mode", "normal" }):wait(500)
    end,
  })
end

return M
