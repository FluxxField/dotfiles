-- Tools that no language pack in lua/community.lua installs
local tools = { "biome", "prettierd", "markdownlint", "stylelint", "sqlls", "rust-analyzer" }
if vim.fn.executable "firefox" == 1 then table.insert(tools, "firefox-debug-adapter") end

---@type LazySpec
return {
  "WhoIsSethDaniel/mason-tool-installer.nvim",
  opts = {
    ensure_installed = tools,
  },
}
