---@type LazySpec
return {
  "peer.nvim",
  event = { "VeryLazy" },
  -- `nvim -c "Peer pair"` runs before VeryLazy.
  cmd = "Peer",
  dir = "~/github/peer.nvim",
  -- Not on GitHub: a new machine starts without it (scripts/copy-private.sh brings it).
  enabled = vim.uv.fs_stat(vim.fn.expand "~/github/peer.nvim") ~= nil,
  opts = {},
}
