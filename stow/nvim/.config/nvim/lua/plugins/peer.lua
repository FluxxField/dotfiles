---@type LazySpec
return {
  "peer.nvim",
  event = { "VeryLazy" },
  dir = "~/github/peer.nvim",
  -- Not on GitHub: a new machine starts without it (scripts/copy-private.sh brings it).
  enabled = vim.uv.fs_stat(vim.fn.expand "~/github/peer.nvim") ~= nil,
  opts = {},
}
